--!strict
-- Smoke, ink, embers, wind, stones and shockwave around one transformed player. Every strength comes from Timeline, so the effects,
-- the body and the server agree on each instant. Nothing here decides anything: a player without effects plays the same game.
-- Call order: Transformation from 0 to 9 (any start), then Transformed; Revert once; Destroy at any moment.
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local Rig = require(Shared.Rig)
local Timeline = require(Shared.Timeline)

local FxKit = script.Parent:WaitForChild("FxKit")
local Ground = require(FxKit.Ground)
local Kit = require(FxKit.Kit)
local Licks = require(FxKit.Licks)
local Meshes = require(FxKit.Meshes)
local Styles = require(FxKit.Styles)

local Fx = {}
Fx.__index = Fx

export type Context = { character: Model, root: BasePart, rig: Rig.Rig?, isLocal: boolean, quality: number }

type Pulse = { shape: Meshes.Shape, side: number, age: number, life: number } -- runs from a fist to the chest
type Lens = { shape: Meshes.Shape, age: number, life: number, from: number, to: number, high: number }
type Puff = { shape: Meshes.Shape, offset: Vector3, size: number, delay: number, spin: number }
type Limb = { ink: Kit.Source, ember: Kit.Source, spot: Attachment, side: number, isArm: boolean }
type Fields = {
	character: Model,
	root: BasePart,
	rig: Rig.Rig?,
	kit: Kit.Kit,
	ground: Ground.Ground,
	smoke: Licks.Licks,
	wind: Licks.Licks,
	time: number, -- of the timeline; goes on after 9
	isStarted: boolean,
	isOver: boolean, -- Revert or Destroy was called
	isFar: boolean,
	swell: number, -- growth already answered by a pulse
	pulses: { Pulse },
	lenses: { Lens },
	puffs: { Puff },
	swirls: { Meshes.Shape },
	rims: { Highlight },
	limbs: { Limb },
	chest: Attachment,
	flash: Kit.Source,
	glow: Kit.Source,
	light: PointLight,
	burst: { Kit.Source },
	burstSpots: { Attachment },
	shoulders: { { spot: Attachment, curl: Kit.Source, back: Kit.Source, drop: Kit.Source, side: number } },
	feet: { Kit.Source },
	feetSpots: { Attachment },
	nextFoot: number,
	tremble: number,
	landed: number,
	wait: number, -- before the next lick
	windWait: number,
	hand: number, -- side of the bitten arm, before the swap
	stamp: number, -- time at which the swap was hidden
	isBurst: boolean,
	hasWave: boolean,
	scale: number,
	side: number, -- of the last lick: they alternate
	last: { [string]: Vector3 }?, -- where the body was when it was given back; it may be gone before the puff is
	driver: RBXScriptConnection?,
}
export type Fx = typeof(setmetatable({} :: Fields, Fx))

local Effects = Config.Effects
local SWAP, SHOCK, END = Timeline.SWAP, Timeline.SHOCK, Timeline.DURATION
local BURST = SWAP - Effects.BurstLead
local UP = Vector3.yAxis
local PUSH = 0.17 -- growth of the whole body (3 in total) between two pulses
local TAU = 2 * math.pi
local smooth = Timeline.smooth
local EYE = Vector3.zero

-- Places on the avatar, until the fighter takes over. R6 names second.
local AVATAR: { [string]: { string } } = {
	Chest = { "UpperTorso", "Torso" }, Head = { "Head" },
	LeftShoulder = { "LeftUpperArm", "Left Arm" }, RightShoulder = { "RightUpperArm", "Right Arm" },
	LeftElbow = { "LeftLowerArm", "Left Arm" }, RightElbow = { "RightLowerArm", "Right Arm" },
	LeftFist = { "LeftHand", "Left Arm" }, RightFist = { "RightHand", "Right Arm" },
	LeftFoot = { "LeftFoot", "Left Leg" }, RightFoot = { "RightFoot", "Right Leg" },
}
local RIMMED = { { "Arm_R_Transformed", "arms" }, { "Arm_L_Transformed", "arms" }, { "Leg_R_Transformed", "legs" }, { "Leg_L_Transformed", "legs" } }

local function named(side: number, part: string): string
	return (if side > 0 then "Right" else "Left") .. part
end

local function sidePoint(self: Fx, side: number, part: string): () -> Vector3
	local name = named(side, part)
	return function()
		return self:Place(name)
	end
end

-- Making -----------------------------------------------------------------------------------------------------------------

local function makeLimbs(kit: Kit.Kit): { Limb }
	local limbs: { Limb } = {}
	for _, isArm in { true, false } do
		for _, side in { 1, -1 } do
			local spot = kit:Spot()
			table.insert(limbs, { spot = spot, ink = kit:Source(spot, "Ink"), ember = kit:Source(spot, "Ember"), side = side, isArm = isArm })
		end
	end
	return limbs
end

-- Opaque clouds around the body: they hide the change whatever the graphics level does to particles.
local function makePuffs(kit: Kit.Kit): { Puff }
	local puffs: { Puff } = {}
	local random = kit.random
	local function add(name: string, offset: Vector3, size: number, delay: number)
		local shape = kit:Shape(name, true)
		if shape then
			table.insert(puffs, { shape = shape, offset = offset, size = size, delay = delay, spin = random:NextNumber(0, TAU) })
		end
	end
	add("PuffA", Vector3.new(0, 1, 0), 1.24, 0)
	local around = kit:Pick(2, 3, 5)
	for i = 1, around do
		local angle = i / around * TAU + random:NextNumber(-0.3, 0.3)
		add(if i % 2 == 0 then "PuffA" else "PuffB", Vector3.new(math.cos(angle) * 4, if i % 2 == 0 then 2.6 else -1.4, math.sin(angle) * 4), random:NextNumber(0.5, 0.68), 0.02 * i)
	end
	return puffs
end

function Fx.new(ctx: Context): Fx
	local kit = Kit.new(ctx.character.Name, ctx.quality)
	local chest = kit:Spot()
	local light = Instance.new("PointLight")
	light.Shadows, light.Enabled = false, false
	light.Color = Kit.colors.Wind
	light.Range = 22
	light.Parent = kit.hub
	local self: Fx = setmetatable({
		character = ctx.character,
		root = ctx.root,
		rig = nil,
		kit = kit,
		ground = Ground.new(kit),
		smoke = Licks.new(kit, kit:Pick(3, 6, 10)),
		wind = Licks.new(kit, kit:Pick(1, 2, 4), Kit.colors.Wind),
		time = 0,
		isStarted = false,
		isOver = false,
		isFar = false,
		swell = 0,
		pulses = {},
		lenses = {},
		puffs = makePuffs(kit),
		swirls = {},
		rims = {},
		limbs = makeLimbs(kit),
		chest = chest,
		flash = kit:Source(chest, "Flash"),
		glow = kit:Source(chest, "Glow"),
		light = light,
		burst = {},
		burstSpots = {},
		shoulders = {},
		feet = {},
		feetSpots = {},
		nextFoot = 1,
		tremble = 0,
		landed = 0,
		wait = 0,
		windWait = 0,
		hand = 1,
		stamp = -1,
		isBurst = false,
		hasWave = false,
		scale = Config.Look.StartScale,
		side = 1,
		last = nil,
		driver = nil,
	} :: Fields, Fx)

	for i = 1, kit:Pick(3, 4, 5) do
		self.burstSpots[i] = kit:Spot()
		self.burst[i] = kit:Source(self.burstSpots[i], "Burst")
	end
	for _, side in { 1, -1 } do
		local spot = kit:Spot()
		table.insert(self.shoulders, { spot = spot, side = side, curl = kit:Source(spot, if side > 0 then "CurlR" else "CurlL"), back = kit:Source(spot, "Back"), drop = kit:Source(spot, "Drop") })
	end
	for i = 1, kit:Pick(3, 4, 6) do
		self.feetSpots[i] = kit:Spot()
		self.feet[i] = kit:Source(self.feetSpots[i], "Dust", Enum.NormalId.Front)
	end
	for i = 1, kit:Pick(2, 4, 6) do
		local shape = kit:Shape("Pulse", false)
		if shape then
			shape.part.Material, shape.part.Color = Enum.Material.Neon, Kit.colors.Wind
			self.pulses[i] = { shape = shape, side = 1, age = 1, life = 0 }
		end
	end
	for _, name in if kit.quality > 1 then { "SwirlR", "SwirlL" } else {} do
		local shape = kit:Shape(name, true)
		if shape then
			table.insert(self.swirls, shape)
		end
	end
	if Effects.Distortion then
		for i = 1, kit:Pick(0, 1, 2) do
			local shape = kit:Shape("Lens", false)
			if shape then
				shape.part.Material = Enum.Material.Glass
				self.lenses[i] = { shape = shape, age = 1, life = 0, from = 0, to = 0, high = 0 }
			end
		end
	end
	if ctx.rig then
		self:SetRig(ctx.rig)
	end
	return self
end

function Fx.SetRig(self: Fx, rig: Rig.Rig)
	self.rig = rig
	self.landed = rig.landed
	for _, rim in self.rims do
		rim:Destroy()
	end
	table.clear(self.rims)
	for _, entry in RIMMED do
		local part = rig.model:FindFirstChild(entry[1], true)
		if part and not part:IsA("BasePart") then
			part = part:FindFirstChildWhichIsA("BasePart", true)
		end
		if part then
			local rim = Instance.new("Highlight")
			rim.Name = entry[2]
			rim.DepthMode = Enum.HighlightDepthMode.Occluded
			rim.OutlineColor, rim.FillColor = Kit.colors.Crimson, Kit.colors.Crimson
			rim.OutlineTransparency, rim.FillTransparency = 1, 1
			rim.Enabled = false
			rim.Adornee = part :: BasePart
			rim.Parent = self.kit.folder
			table.insert(self.rims, rim)
		end
	end
end

-- Where things are ---------------------------------------------------------------------------------------------------------

function Fx.Place(self: Fx, name: string): Vector3
	local last = self.last
	if last then
		return last[name] or self.root.Position
	end
	local rig = self.rig
	if rig then
		return rig:Point(name).Position
	end
	for _, part in AVATAR[name] or {} do
		local item = self.character:FindFirstChild(part)
		if item and item:IsA("BasePart") then
			return item.Position
		end
	end
	return self.root.Position
end

-- The floor under the fighter; kept while he stands on the same spot.
local function findGround(self: Fx): Ground.Hit?
	local ground = self.ground
	local at = self.root.Position
	local known = ground.centre
	if known and ((known.at - at) * Vector3.new(1, 0, 1)).Magnitude < 2 and at.Y - known.at.Y < 7 and at.Y > known.at.Y then
		return known
	end
	local hit = ground:Cast(at + UP * 2, 16)
	if hit then
		ground:SetCentre(hit)
		local color = ColorSequence.new(ground:DustColor(hit))
		for _, source in self.feet do
			source.emitter.Color = color
		end
		return hit
	end
	return nil
end

local function aimFeet(self: Fx, hit: Ground.Hit, radius: number, isInward: boolean)
	local turn = self.time * 0.7
	for i, spot in self.feetSpots do
		local angle = i / #self.feetSpots * TAU + turn
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local at = hit.at + out * radius + UP * 1.1
		spot.WorldCFrame = CFrame.lookAt(at, at + (if isInward then -out else out) + UP * (if isInward then 0.5 else 0.25))
	end
end

-- count: for the whole ring, at quality 3
local function dustRing(self: Fx, count: number)
	local kit = self.kit
	for _ = 1, math.max(1, math.round(count * kit.share * kit.thin)) do
		kit:Emit(self.feet[self.nextFoot], 1)
		self.nextFoot = self.nextFoot % #self.feet + 1
	end
end

local function dustFlow(self: Fx, rate: number, dt: number)
	for _, source in self.feet do
		self.kit:Flow(source, rate / #self.feet, dt)
	end
end

-- 0 to 1 s: low energy ---------------------------------------------------------------------------------------------------

local function bitten(self: Fx): number
	local head = self:Place("Head")
	local right, left = (self:Place("RightFist") - head).Magnitude, (self:Place("LeftFist") - head).Magnitude
	if math.abs(right - left) > 0.5 then
		self.hand = if right < left then 1 else -1
	end
	return self.hand
end

local function stepWisps(self: Fx, t: number, dt: number)
	if t >= BURST or t < 0.15 then
		return
	end
	self.wait -= dt
	if self.wait <= 0 then
		self.wait = 0.16 / self.kit.share ^ 0.5
		self.smoke:Throw(Licks.Wisp, sidePoint(self, bitten(self), "Fist"), self.hand, 0.9, 0.5 + 0.5 * t)
	end
end

-- The swap: closed before the avatar leaves, open again after BurstHold ------------------------------------------------------

local function stepBurst(self: Fx, t: number)
	local age = t - BURST
	if age < 0 then
		return
	end
	local kit = self.kit
	local closed = Effects.BurstLead + Effects.BurstHold
	local done = closed + 0.42
	if age > done then
		if self.isBurst then
			self.isBurst = false
			for _, puff in self.puffs do
				puff.shape.part.Transparency = 1
			end
		end
		return
	end
	local middle = self.root.Position
	if not self.isBurst then
		self.isBurst = true
		if age < closed then
			for i, source in self.burst do
				local angle = i / #self.burst * TAU
				self.burstSpots[i].WorldCFrame = CFrame.new(middle + Vector3.new(math.cos(angle) * 2.6, (i % 3) * 2 - 1.4, math.sin(angle) * 2.6))
				kit:Burst(source, 7)
			end
			dustRing(self, 12)
			self.tremble = 1
		end
	end
	local open = smooth(closed, done, age)
	for _, puff in self.puffs do
		local grow = math.clamp((age - puff.delay) / (Effects.BurstLead - puff.delay * 0.5), 0, 1)
		grow = 1 - (1 - grow) ^ 3
		-- the cloud in the middle only grows; the others leave and shrink, so the cover opens like a flower
		local isCentre = puff.delay == 0
		local size = puff.size * grow * (if isCentre then 1 + 0.18 * open else 1.05 - 0.9 * open)
		local offset = puff.offset * ((0.5 + 0.5 * grow) * (1 + 1.5 * open)) + UP * (open * 2.2)
		puff.shape.part.Transparency = if grow <= 0 then 1 elseif isCentre then smooth(0, 0.6, open) else smooth(0.35, 1, open)
		Meshes.place(puff.shape, CFrame.new(middle + offset) * CFrame.Angles(0, puff.spin + age * 0.9, 0), Vector3.one * math.max(size, 0.02))
	end
end

-- 1 to 5 s: pushes of pressure ---------------------------------------------------------------------------------------------

local function sendPulse(self: Fx, side: number)
	for _, pulse in self.pulses do
		if pulse.age >= pulse.life then
			pulse.side, pulse.age, pulse.life = side, 0, self.kit.random:NextNumber(0.36, 0.46)
			return
		end
	end
end

local function sendLens(self: Fx, from: number, to: number, life: number, high: number)
	for _, lens in self.lenses do
		if lens.age >= lens.life then
			lens.age, lens.life, lens.from, lens.to, lens.high = 0, life, from, to, high
			return
		end
	end
end

local function stepPushes(self: Fx, t: number, isFirst: boolean)
	local growth = Timeline.growth(t)
	local swell = growth.chest + growth.arms + growth.legs
	if isFirst then
		self.swell = swell
	end
	if swell < self.swell + PUSH or t < SWAP or t > Timeline.STANCE then
		return
	end
	self.swell = swell
	self.tremble = math.max(self.tremble, 0.55 + 0.35 * Timeline.energy(t))
	sendPulse(self, 1)
	sendPulse(self, -1)
	dustRing(self, 7)
	if t > Timeline.COAT_START then
		sendLens(self, 2, 9, 0.5, 3.6)
		for _, shoulder in self.shoulders do
			self.kit:Burst(shoulder.drop, 3)
		end
	end
end

local function stepPulses(self: Fx, dt: number)
	local thick = (0.55 + 0.35 * Timeline.growth(self.time).arms) * self.scale
	for _, pulse in self.pulses do
		if pulse.age >= pulse.life then
			continue
		end
		pulse.age += dt
		local x = pulse.age / pulse.life
		local part = pulse.shape.part
		if x >= 1 then
			part.Transparency = 1
			continue
		end
		local stops = { self:Place(named(pulse.side, "Fist")), self:Place(named(pulse.side, "Elbow")), self:Place(named(pulse.side, "Shoulder")), self:Place("Chest") }
		local run = math.min((1 - (1 - x) ^ 1.7) * 3, 2.999)
		local leg = math.floor(run)
		local from, to = stops[leg + 1], stops[leg + 2]
		local way = if (to - from).Magnitude > 0.05 then (to - from).Unit else UP
		local chest = smooth(1.7, 2.6, run) -- past the shoulder the ring opens around the trunk
		way = way:Lerp(if way.Y < 0 then -UP else UP, chest)
		way = if way.Magnitude > 0.05 then way.Unit else UP
		local side = way:Cross(if math.abs(way.Y) < 0.95 then UP else Vector3.xAxis).Unit
		local at = CFrame.fromMatrix(from:Lerp(to, run - leg), side, way, side:Cross(way)) * CFrame.Angles(0, x * 3, 0)
		part.Transparency = 0.2 + 0.8 * smooth(0.6, 1, x)
		local wide = thick * (0.8 + 0.25 * math.min(run, 2) + 1.1 * chest)
		Meshes.place(pulse.shape, at, Vector3.new(wide, 1 + 0.5 * x, wide))
	end
end

local function stepLenses(self: Fx, dt: number, floor: Vector3)
	for _, lens in self.lenses do
		if lens.age >= lens.life then
			continue
		end
		lens.age += dt
		local x = lens.age / lens.life
		if x >= 1 then
			lens.shape.part.Transparency = 1
			continue
		end
		local wide = lens.from + (lens.to - lens.from) * (1 - (1 - x) ^ 2)
		lens.shape.part.Transparency = 0.82 + 0.18 * x
		Meshes.place(lens.shape, CFrame.new(floor + UP * (lens.high * self.scale)), Vector3.new(wide / 5, 2.2 * (1 - 0.6 * x), wide / 5))
	end
end

-- 3 to 5 s: the coating climbs -----------------------------------------------------------------------------------------------

local function stepCoating(self: Fx, t: number, dt: number)
	local arms, legs = Timeline.coatArms(t), Timeline.coatLegs(t)
	local kit = self.kit
	local after = Timeline.energy(t) * (1 - smooth(SHOCK, SHOCK + 0.3, t))
	for _, limb in self.limbs do
		local coat = if limb.isArm then arms else legs
		if coat <= 0.01 or t > SHOCK + 0.3 then
			continue
		end
		local at: Vector3
		if limb.isArm then
			local fist, elbow, shoulder = self:Place(named(limb.side, "Fist")), self:Place(named(limb.side, "Elbow")), self:Place(named(limb.side, "Shoulder"))
			at = if coat < 0.5 then fist:Lerp(elbow, coat * 2) elseif coat < 1 then elbow:Lerp(shoulder, coat * 2 - 1) else fist
		else
			local foot = self:Place(named(limb.side, "Foot"))
			at = foot:Lerp(self:Place("Chest") - UP * (2.4 * self.scale), coat * 0.8 % 0.8)
		end
		limb.spot.WorldPosition = at
		local climb = math.sin(math.pi * math.clamp(coat, 0, 1)) -- most of it half way
		kit:Flow(limb.ink, 30 * climb + 2.5 * after * (if coat >= 1 then 1 else 0), dt)
		kit:Flow(limb.ember, 15 * climb + 3.5 * after * (if coat >= 1 then 1 else 0), dt)
	end
	for _, rim in self.rims do
		local strength = Effects.RimStrength * smooth(0, 0.6, if rim.Name == "arms" then arms else legs) * (1 - smooth(SHOCK, END, t)) * (0.86 + 0.14 * math.sin(t * 11))
		rim.Enabled = strength > 0.02
		rim.OutlineTransparency = 1 - strength
		rim.FillTransparency = 1 - 0.1 * strength
	end
end

-- From 5 s on: white smoke ---------------------------------------------------------------------------------------------------

local function throwSmoke(self: Fx)
	local random = self.kit.random
	self.side = -self.side
	local side = self.side
	local roll = random:NextNumber()
	if roll < 0.36 then
		self.smoke:Throw(Licks.Fist, sidePoint(self, side, "Fist"), side, self.scale, 1)
	elseif roll < 0.7 then
		self.smoke:Throw(Licks.Shoulder, sidePoint(self, side, "Shoulder"), side, self.scale, 1)
	elseif roll < 0.88 then
		self.smoke:Throw(Licks.Body, function()
			return self:Place("Chest")
		end, side, self.scale, 1)
	else
		self.smoke:Throw(Licks.Elbow, sidePoint(self, side, "Elbow"), side, self.scale, 1)
	end
end

local function stepSmoke(self: Fx, strength: number, gather: number, dt: number)
	if strength <= 0.01 then
		return
	end
	local kit, smoke = self.kit, self.smoke
	self.wait -= dt
	local slots = #smoke.list
	if self.wait <= 0 and smoke:Busy() < math.max(1, math.round(slots * math.min(0.25 + 0.75 * strength, 1))) then
		-- spaced so that the licks are at every stage of their life at the same time
		self.wait = kit.random:NextNumber(0.7, 1.3) * 1.45 / (slots * (0.25 + 0.75 * strength))
		if gather > 0 and kit.random:NextNumber() < gather then
			smoke:Throw(Licks.Inward, function()
				return self:Place("Chest")
			end, if kit.random:NextNumber() < 0.5 then 1 else -1, 1, 0.95)
		else
			throwSmoke(self)
		end
	end
	for _, shoulder in self.shoulders do
		local out = self.root.CFrame.RightVector * shoulder.side
		local at = self:Place(named(shoulder.side, "Shoulder")) + (out * 0.9 - self.root.CFrame.LookVector * 0.8 + UP * 0.4) * self.scale
		shoulder.spot.WorldCFrame = CFrame.lookAt(at, at + out, UP) * CFrame.Angles(-0.35, 0, 0)
		kit:Flow(shoulder.curl, 4.4 * strength, dt)
		kit:Flow(shoulder.back, 3.4 * strength, dt)
		kit:Flow(shoulder.drop, 5 * strength, dt)
	end
end

local function stepWind(self: Fx, strength: number, dt: number)
	self.windWait -= dt
	if strength > 0.05 and self.windWait <= 0 then
		self.windWait = 0.55 / #self.wind.list / (0.4 + 0.6 * strength)
		self.wind:Throw(Licks.Wind, function()
			return self:Place("Ground")
		end, 1, self.scale, 0.75 * strength)
	end
end

-- Shapes of smoke wound around the forearms, turning.
local function stepSwirls(self: Fx, t: number, strength: number)
	for i, shape in self.swirls do
		local side = if i == 1 then 1 else -1
		local x = (t / 1.15 + i * 0.5) % 1
		local seen = math.min(strength * 1.6, 1) * smooth(0, 0.12, x) * (1 - smooth(0.6, 0.9, x))
		shape.part.Transparency = 1 - seen
		if seen > 0.02 then
			local elbow, fist = self:Place(named(side, "Elbow")), self:Place(named(side, "Fist"))
			local way = if (fist - elbow).Magnitude > 0.05 then (fist - elbow).Unit else UP
			local across = way:Cross(if math.abs(way.Y) < 0.95 then UP else Vector3.xAxis).Unit
			local wide = (0.7 + 0.55 * x) * self.scale
			Meshes.place(shape, CFrame.fromMatrix(elbow:Lerp(fist, 0.25 + 0.6 * x), across, way, across:Cross(way)) * CFrame.Angles(0, side * (x * 5 + i), 0), Vector3.new(wide, (0.4 + 0.35 * x) * self.scale, wide))
		end
	end
end

-- Landings of the bounce, then of the jumps.
local function stepLanding(self: Fx, strength: number, hit: Ground.Hit?)
	local rig = self.rig
	if not rig or rig.landed == self.landed then
		return
	end
	self.landed = rig.landed
	if hit and strength > 0.03 then
		aimFeet(self, hit, 1.5, false)
		dustRing(self, 2 + 10 * strength)
		self.tremble = math.max(self.tremble, strength)
		if strength > 0.3 then
			sendLens(self, 1.5, 7, 0.4, 0.4)
		end
	end
end

-- 8 s: the shockwave -----------------------------------------------------------------------------------------------------------

local function release(self: Fx)
	local kit = self.kit
	local eye = Workspace.CurrentCamera
	local chest = self:Place("Chest")
	self.chest.WorldPosition = chest
	if eye and not GuiService.ReducedMotionEnabled then
		local away = math.clamp((eye.CFrame.Position - chest).Magnitude, 8, 120)
		local size = 2 * away * math.tan(math.rad(eye.FieldOfView) / 2) * Effects.FlashSize -- the same share of the screen from everywhere
		self.flash.emitter.Size = Styles.seq(0, size * 0.5, 0.35, size, 1, size * 0.85)
		self.glow.emitter.Size = Styles.seq(0, size * 0.7, 0.3, size * 1.2, 1, size * 1.4)
		kit:Emit(self.glow, 1)
		kit:Emit(self.flash, 1)
	end
	for _, shoulder in self.shoulders do
		kit:Burst(shoulder.back, 6)
		kit:Burst(shoulder.drop, 10)
	end
	self.tremble = 1
	sendLens(self, 2, 16, 0.55, 3)
	sendLens(self, 2, 24, 0.7, 1)
end

local function stepShock(self: Fx, t: number, isFirst: boolean)
	if t < SHOCK then
		return
	end
	local ground = self.ground
	local share = Timeline.shock(t)
	if not self.hasWave then
		self.hasWave = true
		ground:Crack(t)
		if isFirst and t > SHOCK + 0.1 then
			ground:Skip(share)
		else
			release(self)
		end
	end
	local flash = 1 - smooth(SHOCK, SHOCK + 0.35, t)
	self.light.Enabled = flash > 0.01
	self.light.Brightness = 3 * flash
	if t <= END + 0.2 then
		ground:Wave(share)
	end
	ground:StepCracks(share * Config.Aura.Radius, (t - SHOCK) / Effects.Linger)
end

-- Every frame ------------------------------------------------------------------------------------------------------------------

-- false when the fighter is too far to be drawn.
local function begin(self: Fx, dt: number): boolean
	local camera = Workspace.CurrentCamera
	EYE = if camera then camera.CFrame.Position else self.root.Position + Vector3.new(0, 5, 20)
	local away = (EYE - self.root.Position).Magnitude
	local kit = self.kit
	local isFar = away > Effects.MaxDistance
	if isFar then
		if not self.isFar then
			kit:Hide()
			self.smoke:Clear()
			self.wind:Clear()
		end
	else
		kit.thin = if away > Effects.ThinDistance then 0.5 else 1
	end
	self.isFar = isFar
	if isFar then
		return false
	end
	if (kit.hub.Position - self.root.Position).Magnitude > 20 then
		kit.hub.CFrame = CFrame.new(self.root.Position)
	end
	kit:Step(dt)
	self.tremble *= math.exp(-3.2 * dt)
	return true
end

local function finish(self: Fx, t: number, dt: number, lift: number)
	stepPulses(self, dt)
	local centre = self.ground.centre
	stepLenses(self, dt, if centre then centre.at else self.root.Position - UP * 3)
	local front = if t < SHOCK then 0 elseif t < END + 0.2 then Timeline.shock(t) * Config.Aura.Radius else math.huge
	self.ground:StepStones(t, dt, smooth(0, 0.5, t), self.tremble, lift, front)
	local facing = self.root.CFrame.RightVector
	self.smoke:Step(dt, EYE, facing)
	self.wind:Step(dt, EYE, facing)
end

function Fx.Transformation(self: Fx, t: number, dt: number)
	if self.isOver then
		return
	end
	local isFirst = not self.isStarted
	self.isStarted = true
	self.time = t
	self.scale = if t < SWAP then 0.5 else Config.Look.StartScale + (1 - Config.Look.StartScale) * Timeline.growth(t).scale
	if not begin(self, dt) then
		self.swell = math.huge -- no volley of late pulses when the camera comes back
		return
	elseif self.swell == math.huge then
		isFirst = true
	end
	local hit = findGround(self)
	if isFirst then
		self.ground:ScatterStones()
	end
	local energy, pressure = Timeline.energy(t), Timeline.pressure(t)
	local gather = smooth(Timeline.STANCE, Timeline.STANCE + 0.3, t) * (if t < SHOCK then 1 else 0)
	if hit then
		aimFeet(self, hit, if gather > 0 then 10 else 2.2 + 1.8 * energy, gather > 0)
		dustFlow(self, 16 * energy + 13 * pressure * (1 - smooth(Timeline.COAT_END, Timeline.COAT_END + 1, t)) + 8 * gather, if t < SHOCK then dt else 0)
		if t > Timeline.STANCE then
			self.ground:Prepare(smooth(Timeline.STANCE, SHOCK, t))
		end
	end
	stepWisps(self, t, dt)
	stepBurst(self, t)
	stepPushes(self, t, isFirst)
	stepCoating(self, t, dt)
	stepSmoke(self, Timeline.smoke(t) * (1 - (1 - Effects.RestSmoke) * smooth(SHOCK, END, t)), gather * 0.7, dt)
	stepWind(self, Timeline.wind(t), dt)
	stepSwirls(self, t, Timeline.smoke(t) * (1 - smooth(SHOCK, SHOCK + 0.5, t)))
	stepLanding(self, 0.5 * Timeline.bounce(t), hit)
	stepShock(self, t, isFirst)
	finish(self, t, dt, 0.7 * pressure)
end

function Fx.Transformed(self: Fx, dt: number)
	if self.isOver then
		return
	end
	if not self.isStarted then -- seen for the first time after the nine seconds: no aftermath
		self.isStarted = true
		self.time = END + Effects.Linger
	end
	local t = math.max(self.time, END) + dt
	self.time = t
	self.scale = 1
	if not begin(self, dt) then
		return
	end
	stepSmoke(self, Effects.RestSmoke, 0, dt)
	local rig = self.rig
	if rig and rig.landed ~= self.landed then
		local fall = math.clamp(-self.root.AssemblyLinearVelocity.Y / 60, 0, 1)
		stepLanding(self, math.max(0.12, fall), findGround(self))
	end
	if self.hasWave and t < SHOCK + Effects.Linger + 0.1 then -- cracks and flying stones of the release
		stepShock(self, t, false)
		stepCoating(self, t, dt)
		stepBurst(self, t)
		stepSwirls(self, t, 0)
		end
	finish(self, t, dt, 0)
end

-- The puff that gives the avatar back. It runs on its own and removes everything when its last speck is gone.
function Fx.Revert(self: Fx, at: CFrame)
	if self.isOver then
		return
	end
	self.isOver = true
	local last: { [string]: Vector3 } = { Ground = self:Place("Ground") }
	for name in AVATAR do
		last[name] = self:Place(name)
	end
	self.last, self.rig = last, nil
	local kit = self.kit
	for _, rim in self.rims do
		rim.Enabled = false
	end
	local middle = at.Position
	local camera = Workspace.CurrentCamera
	if self.isFar or not camera or (camera.CFrame.Position - middle).Magnitude > Effects.MaxDistance then
		self:Destroy()
		return
	end
	for i, source in self.burst do
		local angle = i / #self.burst * TAU
		self.burstSpots[i].WorldCFrame = CFrame.new(middle + Vector3.new(math.cos(angle) * 3, (i % 3) * 2.8 - 1.6, math.sin(angle) * 3))
		kit:Burst(source, 5)
	end
	for _, shoulder in self.shoulders do
		shoulder.spot.WorldPosition = middle + UP * 2 + at.RightVector * shoulder.side * 1.5
		kit:Burst(shoulder.curl, 3)
		kit:Burst(shoulder.drop, 8)
	end
	local age = 0
	self.driver = RunService.Heartbeat:Connect(function(dt)
		age += dt
		if age >= Effects.RevertTime or not self.root:IsDescendantOf(game) then
			self:Destroy()
			return
		end
		self.time += dt
		kit:Step(dt)
		local facing = self.root.CFrame.RightVector
		self.smoke:Step(dt, EYE, facing)
		self.wind:Step(dt, EYE, facing)
		local open = smooth(0.6, 1.6, age / Config.Look.RevertTime) -- closed until the body has given its place back
		for _, puff in self.puffs do
			local grow = 1 - (1 - math.min(age / 0.12, 1)) ^ 3
			puff.shape.part.Transparency = smooth(0, 0.8, open)
			Meshes.place(puff.shape, CFrame.new(middle + UP * (1.4 + open * 1.5) + puff.offset * (1.15 + 0.6 * open)) * CFrame.Angles(0, puff.spin + age, 0), Vector3.one * math.max(puff.size * grow * (1.3 - 0.75 * open), 0.02))
		end
		if self.hasWave then
			self.ground:StepCracks(Config.Aura.Radius, (self.time - SHOCK) / Effects.Linger)
		end
	end)
end

function Fx.Destroy(self: Fx)
	self.isOver = true
	local driver = self.driver
	self.driver = nil
	if driver then
		driver:Disconnect()
	end
	self.rig = nil
	self.kit:Destroy()
end

return Fx
