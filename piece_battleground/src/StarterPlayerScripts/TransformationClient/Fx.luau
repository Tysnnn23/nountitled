--!strict
-- Smoke, dark energy, wind, stones and shockwave around one transformed player. Every strength comes from Timeline, so the effects,
-- the body and the server agree on each instant. Nothing here decides anything: a player without effects plays the same game.
-- Call order: Transformation from 0 to 9 (any start), then Transformed, with Strike, Impact and the attacks at any time; Revert once; Destroy at
-- any moment.
-- What is only needed during the nine seconds lives in Show, made at the first call of Transformation and thrown away after the last crack;
-- what is only needed afterwards lives in Rest, made at the first call of Transformed.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local Rig = require(Shared.Rig)
local Timeline = require(Shared.Timeline)

local FxKit = script.Parent:WaitForChild("FxKit")
local Cloud = require(FxKit.Cloud)
local Ground = require(FxKit.Ground)
local Kit = require(FxKit.Kit)
local Licks = require(FxKit.Licks)
local Mass = require(FxKit.Mass)
local Rest = require(FxKit.Rest)
local Show = require(FxKit.Show)
local Touch = require(FxKit.Touch)

local Fx = {}
Fx.__index = Fx

export type Context = { character: Model, root: BasePart, rig: Rig.Rig?, isLocal: boolean, quality: number }

type Shoulder = { spot: Attachment, curl: Kit.Source, drop: Kit.Source, side: number }
type Foot = { spot: Attachment, source: Kit.Source, isOpen: boolean } -- isOpen: not between the fighter and the eye
type Fields = {
	character: Model,
	root: BasePart,
	rig: Rig.Rig?,
	kit: Kit.Kit,
	ground: Ground.Ground,
	show: Show.Show?,
	rest: Rest.Rest?,
	touch: Touch.Touch,
	mass: Mass.Mass,
	smoke: Licks.Licks,
	time: number, -- of the timeline; goes on after 9
	isStarted: boolean,
	isOver: boolean, -- Revert or Destroy was called
	isFar: boolean,
	cloud: Cloud.Cloud,
	shoulders: { Shoulder },
	feet: { Foot },
	nextFoot: number,
	landed: number,
	wait: number, -- before the next lick
	curls: number, -- 1, then down to 0 while an attack needs the place of those that float around him
	hand: number, -- side of the bitten arm, before the swap
	isCovered: boolean, -- the cloud of the swap is there
	blown: number, -- seconds since the release blew the smoke away
	fall: number, -- speed of the last fall, 1 = 60 studs per second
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
local TAU = 2 * math.pi
local VEIL = 0.5 -- cosine of 60 degrees: no dust that near to the line between the fighter and the eye
local REVERT_HOLD = 0.75 * Config.Look.RevertTime -- closed until the body has given its place back
local HANDOVER = 0.9 -- seconds after the end: the ribbons of the nine seconds have given their place to the scarf
local CURLS = 0.25 -- share of the licks in use afterwards
local FLAT = Vector3.new(1, 0, 1)
local MELT = 0.15 -- seconds: the curls that were there when an attack starts
local HUSH = 0.3 -- seconds: what is left of the nine seconds fades when they are stopped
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

-- Making -----------------------------------------------------------------------------------------------------------------

function Fx.new(ctx: Context): Fx
	local kit = Kit.new(ctx.character.Name, ctx.quality)
	local self: Fx
	local function place(name: string): Vector3
		return self:Place(name)
	end
	self = setmetatable({
		character = ctx.character,
		root = ctx.root,
		rig = nil,
		kit = kit,
		ground = Ground.new(kit),
		show = nil,
		rest = nil,
		touch = Touch.new(kit),
		mass = Mass.new(kit, place),
		smoke = Licks.new(kit, kit:Pick(5, 6, 8)),
		time = 0,
		isStarted = false,
		isOver = false,
		isFar = false,
		cloud = Cloud.new(kit),
		shoulders = {},
		feet = {},
		nextFoot = 1,
		landed = 0,
		wait = 0,
		curls = 1,
		hand = 1,
		isCovered = false,
		blown = math.huge,
		fall = 0,
		scale = Config.Look.StartScale,
		side = 1,
		last = nil,
		driver = nil,
	} :: Fields, Fx)

	for _, side in { 1, -1 } do
		local spot = kit:Spot()
		table.insert(self.shoulders, { spot = spot, side = side, curl = kit:Source(spot, if side > 0 then "CurlR" else "CurlL"), drop = kit:Source(spot, "Drop") })
	end
	for i = 1, kit:Pick(4, 5, 7) do
		local spot = kit:Spot()
		self.feet[i] = { spot = spot, source = kit:Source(spot, if i % 2 == 0 then "Dust" else "DustB", Enum.NormalId.Front), isOpen = true }
	end
	if ctx.rig then
		self:SetRig(ctx.rig)
	end
	return self
end

local dustRing: (self: Fx, count: number) -> ()
local raiseDust: (self: Fx, radius: number, count: number) -> ()

local function makeShow(self: Fx): Show.Show
	local show = Show.new(self.kit:Branch("Show"), self.ground, {
		Place = function(name: string): Vector3
			return self:Place(name)
		end,
		Right = function(): Vector3
			return self.root.CFrame.RightVector
		end,
		Dust = function(count: number)
			dustRing(self, count)
		end,
	})
	if self.rig then
		show:SetRig(self.rig)
	end
	self.show = show
	return show
end

local function makeRest(self: Fx): Rest.Rest
	local rest = Rest.new(self.kit, {
		Place = function(name: string): Vector3
			return self:Place(name)
		end,
		root = self.root,
		ground = self.ground,
		Dust = function(radius: number, count: number)
			raiseDust(self, radius, count)
		end,
		Room = function(): number
			local rig = self.rig
			return if rig then rig.room else math.huge
		end,
	})
	self.rest = rest
	return rest
end

local function dropShow(self: Fx)
	local show = self.show
	self.show = nil
	if show then
		show:Destroy()
	end
end

function Fx.SetRig(self: Fx, rig: Rig.Rig)
	self.rig = rig
	self.landed = rig.landed
	if self.show then
		self.show:SetRig(rig)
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

-- The floor under the fighter; the dust takes its colour.
local function findGround(self: Fx): Ground.Hit?
	local hit, isNew = self.ground:Find(self.root.Position)
	if hit and isNew then
		local color = ColorSequence.new(self.ground:DustColor(hit))
		for _, foot in self.feet do
			foot.source.emitter.Color = color
		end
		if self.show then
			self.show.wave:Tint(color)
		end
	end
	return hit
end

-- Dust at the feet ---------------------------------------------------------------------------------------------------------

local function aimFeet(self: Fx, hit: Ground.Hit, radius: number, isInward: boolean)
	local toEye = (EYE - hit.at) * Vector3.new(1, 0, 1)
	for i, foot in self.feet do
		local out = Ground.flat(i / #self.feet * TAU + self.time * 0.7)
		local at = hit.at + out * radius + UP * 0.7
		foot.isOpen = out:Dot(toEye) < VEIL * toEye.Magnitude
		foot.spot.WorldCFrame = CFrame.lookAt(at, at + (if isInward then -out else out) + UP * (if isInward then 0.35 else 0.06))
	end
end

-- count: for the whole ring, at quality 3
function dustRing(self: Fx, count: number)
	local kit, feet = self.kit, self.feet
	for _ = 1, math.max(1, math.round(count * feet[1].source.share * kit.budget.thin)) do
		for _ = 1, #feet do -- the next one that does not hide the legs
			self.nextFoot = self.nextFoot % #feet + 1
			if feet[self.nextFoot].isOpen then
				kit:Emit(feet[self.nextFoot].source, 1)
				break
			end
		end
	end
end

-- At once, in the colour of the floor that is under him now.
function raiseDust(self: Fx, radius: number, count: number)
	local hit = findGround(self)
	if hit then
		aimFeet(self, hit, radius, false)
		dustRing(self, count)
	end
end

local function dustFlow(self: Fx, rate: number, dt: number)
	for _, foot in self.feet do
		if foot.isOpen then
			self.kit:Flow(foot.source, rate / #self.feet, dt)
		end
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
		self.wait = self.kit:Pick(0.3, 0.22, 0.16)
		local name = if bitten(self) > 0 then "RightFist" else "LeftFist"
		self.smoke:Throw(Licks.Wisp, function()
			return self:Place(name)
		end, self.hand, 0.9, 0.5 + 0.5 * t)
	end
end

-- The swap: closed before the avatar leaves, open again after BurstHold ------------------------------------------------------

local function stepBurst(self: Fx, t: number, dt: number)
	local age, hold = t - BURST, Effects.BurstLead + Effects.BurstHold
	local middle = self.root.Position
	if age >= 0 and age < hold and not self.isCovered then
		self.isCovered = true
		self.cloud:Burst(middle, 7)
		dustRing(self, 10)
		if self.show then
			self.show.tremble = 1
		end
	end
	if not self.isCovered then
		return
	end
	if t >= SWAP and t - dt < SWAP then
		self.smoke:Clear() -- the wisps belonged to the avatar
	end
	if not self.cloud:Step(age, hold, dt, middle, EYE, self.root.CFrame.RightVector) then
		self.isCovered = false
		self.cloud:Clear()
	end
end

-- From 5 s on: white smoke ---------------------------------------------------------------------------------------------------

-- Curls that leave the smoke, roll inward and float away. pick: a place of that smoke. gather: 0 to 1, drawn in instead.
local function throwCurls(self: Fx, strength: number, gather: number, dt: number, pick: (number) -> () -> Vector3)
	local kit, smoke = self.kit, self.smoke
	self.wait -= dt
	local slots = #smoke.list
	if self.wait > 0 or smoke:Busy() >= math.max(1, math.round(slots * strength)) then
		return
	end
	-- spaced so that the licks are at every stage of their life at the same time
	self.wait = kit.random:NextNumber(0.7, 1.3) * 1.1 / (slots * strength)
	self.side = -self.side
	if kit.random:NextNumber() < gather then
		smoke:Throw(Licks.Inward, function()
			return self:Place("Chest")
		end, self.side, 1, 0.95)
	else
		smoke:Throw(Licks.Curl, pick(self.side), self.side, self.scale * (0.6 + 0.4 * strength), 1)
	end
end

-- gather: smoke drawn in just before the release.
local function stepSmoke(self: Fx, strength: number, gather: number, dt: number)
	local kit, mass = self.kit, self.mass
	-- blown away by the release, so that the fighter is seen alone in the middle of the shockwave; the smoke of the shoulders grows again
	-- while the columns of the release are still rising from them
	self.blown += dt
	local leaves = smooth(0, 0.2, self.blown)
	local away = leaves * (1 - smooth(0.4, 0.5, self.blown))
	strength *= 1 - leaves * (1 - smooth(0.4, 0.95, self.blown))
	mass:Step(dt, strength, 1 - 0.3 * gather + 1.3 * away, 1 - away, self.scale, EYE, self.root.CFrame.RightVector)
	if strength <= 0.01 then
		return
	end
	throwCurls(self, strength, gather, dt, function(side: number): () -> Vector3
		return mass:Pick(side)
	end)
	for _, shoulder in self.shoulders do
		local side = self.root.CFrame.RightVector * shoulder.side
		local at = mass:Pick(shoulder.side)() + side * 0.6
		shoulder.spot.WorldCFrame = CFrame.lookAt(at, at + side, UP) * CFrame.Angles(0.35, 0, 0) -- up and a little inward
		kit:Flow(shoulder.curl, (if shoulder.side > 0 then 2.6 else 4) * strength, dt)
		kit:Flow(shoulder.drop, 5 * strength, dt)
	end
end

-- The release throws the smoke away from the body and up, higher on one side than on the other.
local function blowSmoke(self: Fx)
	self.blown = 0
	self.smoke:Clear()
	for _, shoulder in self.shoulders do
		self.kit:Burst(shoulder.drop, 10)
	end
	for i = 1, self.kit:Pick(3, 5, 6) do
		self.smoke:Throw(Licks.Column, function()
			return self:Place("Chest")
		end, if i <= 3 then 1 else -1, 1, 1, i)
	end
end

-- Each time the toes graze the ground: in the bounce, at a step, at the end of a jump. Only a real fall raises dust. fall: 0 to 1.
local function stepLanding(self: Fx, fall: number, size: number, dt: number)
	self.touch:Step(dt)
	local rig = self.rig
	if not rig or rig.landed == self.landed then
		return
	end
	self.landed = rig.landed
	local hit = findGround(self)
	if not hit then
		return
	end
	local left, right = self:Place("LeftFoot"), self:Place("RightFoot")
	local low = if math.abs(left.Y - right.Y) < 0.4 * self.scale then left:Lerp(right, 0.5) elseif left.Y < right.Y then left else right
	self.touch:Hit(Vector3.new(low.X, hit.at.Y, low.Z), hit.normal, size * self.scale)
	if fall > 0.45 then
		aimFeet(self, hit, 2.6, false)
		dustRing(self, 8 * fall)
	end
	if self.show then
		self.show.tremble = math.max(self.show.tremble, 0.35)
	end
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
			self.cloud:Clear()
			self.mass:Clear()
			self.touch:Clear()
			if self.show then
				self.show:Hide()
			end
			if self.rest then
				self.rest:Clear()
			end
		end
	else
		kit.budget.thin = if away > Effects.ThinDistance then 0.5 else 1
	end
	self.isFar = isFar
	if isFar then
		return false
	end
	kit:Place(self.root.Position)
	kit:Step(dt)
	return true
end

function Fx.Transformation(self: Fx, t: number, dt: number)
	if self.isOver then
		return
	end
	local wasFar, isFirst = self.isFar, not self.isStarted
	self.isStarted = true
	self.time = t
	self.scale = if t < SWAP then 0.5 else Config.Look.StartScale + (1 - Config.Look.StartScale) * Timeline.growth(t).scale
	local show = self.show or makeShow(self)
	if not begin(self, dt) then
		return
	end
	isFirst = isFirst or wasFar -- no volley of late pushes when the camera comes back
	local hit = findGround(self)
	local gather = smooth(Timeline.STANCE, Timeline.STANCE + 0.3, t) * (if t < SHOCK then 1 else 0)
	if hit then
		-- thin and far from the feet while the legs are being coated, so that they stay in sight
		local clear = smooth(2.6, 3.2, t)
		aimFeet(self, hit, if gather > 0 then 10 else 2.8 + 2.8 * clear, gather > 0)
		dustFlow(self, 14 * Timeline.energy(t) * (1 - 0.6 * clear) + 8 * gather, if t < SHOCK then dt else 0)
	end
	stepWisps(self, t, dt)
	stepBurst(self, t, dt)
	local hadWave = show.hasWave
	show:Step(t, dt, self.scale, isFirst, 1, 1, EYE, self.root.CFrame.RightVector)
	if show.hasWave and not hadWave and t < SHOCK + 0.5 then
		blowSmoke(self)
	end
	stepSmoke(self, Timeline.smoke(t) * (1 - (1 - Effects.RestSmoke) * smooth(SHOCK + 0.3, END, t)), gather * 0.7, dt)
	stepLanding(self, 0, 1, dt)
	self.smoke:Step(dt, EYE, self.root.CFrame.RightVector, 1)
end

function Fx.Transformed(self: Fx, dt: number)
	if self.isOver then
		return
	end
	self.isStarted = true
	local t = math.max(self.time, END) + dt
	self.time = t
	self.scale = 1
	local rest = self.rest or makeRest(self)
	if not begin(self, dt) then
		return
	end
	stepBurst(self, t, dt) -- removes the cover if the swap was seen from too far to end it
	local velocity = self.root.AssemblyLinearVelocity
	self.fall = math.max(self.fall * math.exp(-6 * dt), -velocity.Y / 60) -- the speed is already 0 in the frame of the landing
	stepLanding(self, math.min(self.fall, 1), if (velocity * FLAT).Magnitude > Config.Animation.WalkSpeed then 0.7 else 1, dt)
	local show, right = self.show, self.root.CFrame.RightVector
	if show and not show:Step(t, dt, 1, false, 1, 1, EYE, right) then
		dropShow(self)
	end
	stepSmoke(self, Effects.RestSmoke * (1 - smooth(END + 0.1, END + HANDOVER, t)), 0, dt) -- the scarf takes its place
	rest:Step(dt, 1, EYE, right)
	if rest:IsBusy() then
		self.curls = math.max(self.curls - dt / MELT, 0)
		if self.curls == 0 then
			self.smoke:Clear()
		end
	else
		self.curls = 1
		if t > END + HANDOVER then
			throwCurls(self, CURLS, 0, dt, function(side: number): () -> Vector3
				return rest:Pick(side)
			end)
		end
	end
	self.smoke:Step(dt, EYE, right, self.curls)
end

-- Hit 1 to 4 of the basic attack, started `age` seconds ago: the white cut of his fist. It follows the body by itself and ends by itself.
function Fx.Strike(self: Fx, index: number, age: number)
	if not self.isOver and not self.isFar then
		(self.rest or makeRest(self)):Strike(index, age)
	end
end

-- One enemy hurt by hit 1 to 4, at this place.
function Fx.Impact(self: Fx, at: Vector3, index: number)
	if not self.isOver and not self.isFar then
		(self.rest or makeRest(self)):Impact(at, index)
	end
end

-- A special attack of Config.Attacks, started `age` seconds ago. It follows the body by itself and ends by itself.
function Fx.Attack(self: Fx, id: string, age: number)
	if not self.isOver and not self.isFar then
		(self.rest or makeRest(self)):Attack(id, age)
	end
end

-- It was interrupted: what hangs on the fighter melts away.
function Fx.StopAttack(self: Fx)
	if self.rest then
		self.rest:StopAttack()
	end
end

-- Its blow has touched an enemy, or only a wall when isHit is false. way: where the blow goes.
function Fx.AttackImpact(self: Fx, id: string, at: Vector3, way: Vector3, isHit: boolean)
	if not self.isOver and not self.isFar then
		(self.rest or makeRest(self)):AttackImpact(id, at, way, isHit)
	end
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
	self:StopAttack()
	self.last, self.rig = last, nil
	local kit = self.kit
	local middle = at.Position
	local camera = Workspace.CurrentCamera
	if self.isFar or not camera or (camera.CFrame.Position - middle).Magnitude > Effects.MaxDistance then
		self:Destroy()
		return
	end
	self.cloud:Burst(middle + UP, 5)
	for _, shoulder in self.shoulders do
		shoulder.spot.WorldPosition = middle + UP * 2 + at.RightVector * shoulder.side * 1.5
		kit:Burst(shoulder.curl, 3)
		kit:Burst(shoulder.drop, 8)
	end
	local strength = if self.time > END + HANDOVER then 0 else Timeline.smoke(self.time) * (if self.time > END then Effects.RestSmoke else 1)
	local age = 0
	self.driver = RunService.Heartbeat:Connect(function(dt)
		age += dt
		if age >= Effects.RevertTime or not self.root:IsDescendantOf(game) then
			self:Destroy()
			return
		end
		self.time += dt
		kit:Step(dt)
		local right = self.root.CFrame.RightVector
		local hush = 1 - smooth(0, HUSH, age)
		self.mass:Step(dt, strength * hush, 1, 1, self.scale, EYE, right)
		self.smoke:Step(dt, EYE, right, hush)
		self.touch:Step(dt)
		if self.rest then
			self.rest:Step(dt, hush, EYE, right)
		end
		local show = self.show
		if show and not show:Step(self.time, dt, self.scale, false, hush, 1 - smooth(0.4, 1, age / Effects.RevertTime), EYE, right) then
			dropShow(self)
		end
		self.cloud:Step(age, REVERT_HOLD, dt, middle + UP, EYE, right)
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
	dropShow(self)
	self.kit:Destroy()
end

return Fx
