--!strict
-- Around the fighter who gives a Kong Gun, in the order of the video: a burst of gold and black spikes; the folds of the arm, with the air and
-- dark splinters drawn to the fist; the ground that he leaves; the white star and the lines of his flight; then the mark of the arm that shoots out, a
-- ring of air and a star with many points. Only time decides: whoever sees the attack from its middle gets the rest of it, never a late burst.
-- The stock is made at the first attack, a piece at each frame while the arm sinks, and used again by the next ones.
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local Timeline = require(Shared.Timeline)
local Folds = require(script.Parent.Folds)
local Ground = require(script.Parent.Ground)
local Hoops = require(script.Parent.Hoops)
local Kit = require(script.Parent.Kit)
local Lance = require(script.Parent.Lance)
local Licks = require(script.Parent.Licks)
local Meshes = require(script.Parent.Meshes)
local Rays = require(script.Parent.Rays)
local Scarf = require(script.Parent.Scarf)
local Smash = require(script.Parent.Smash)
local Styles = require(script.Parent.Styles)

local KongGun = {}
KongGun.__index = KongGun

-- Place: of a joint of the body. Dust: a ring of dust on the ground around him, its radius in studs and its strength.
-- Room: studs from his middle straight ahead to a wall.
export type Body = { Place: (string) -> Vector3, root: BasePart, ground: Ground.Ground, Dust: (number, number) -> (), Room: () -> number }
type Shell = { shape: Meshes.Shape, at: CFrame, age: number } -- opens once: the crest of dust he leaves, the edge of the bubble of air
type Sources = { nova: Kit.Source, warmth: Kit.Source, gold: Kit.Source, dark: Kit.Source, red: Kit.Source, spikes: Kit.Source, spring: Kit.Source }
type Stock = {
	folds: Folds.Folds,
	rays: Rays.Rays,
	hoops: Hoops.Hoops,
	licks: Licks.Licks,
	chest: Attachment, -- follows him, with the stars that stay around him; it looks away from the eye
	floor: Attachment,
	sources: Sources,
	pulls: { { spot: Attachment, dark: Kit.Source, red: Kit.Source } },
	lance: Lance.Lance?,
	smash: Smash.Smash?,
	crest: Shell?,
	bubble: Shell?,
}
type Fields = {
	kit: Kit.Kit,
	body: Body,
	stock: Stock?,
	unmade: { (Stock) -> () }, -- pieces of the stock that are not made yet
	age: number, -- of the attack; math.huge when none runs
	last: number, -- its age at the frame before
	pullWait: number,
	nextPull: number,
	lickWait: number,
	lineWait: number,
	side: number,
	from: Vector3, -- where the elbow was when the fist left: the forearm was folded in front of it
	hush: number, -- seconds since the attack was interrupted, below 0 when it was not
}
export type KongGun = typeof(setmetatable({} :: Fields, KongGun))

local RULES, TUNING = Config.Attacks.KongGun, Config.Effects.KongGun
local SHOULDER, ELBOW, FIST = "LeftShoulder", "LeftElbow", "LeftFist" -- the arm that strikes
local TAU = 2 * math.pi
local UP = Vector3.yAxis
local smooth = Timeline.smooth
local LATE = 0.1 -- seconds: an event older than this is not shown any more to who comes in the middle
local LEAVE = RULES.At - 0.04 -- the fist starts to move a little before the blow
local READY = RULES.At - 0.14 -- the scarf leaves the way of the arm
local WAKE = RULES.At + 0.1 -- the loop of smoke that he leaves under him
local OVER = RULES.Length + 0.4 -- everything that hangs on him is gone
local MELT = 0.12 -- seconds for what was in the air when he is interrupted
local GATHER = RULES.Launch - 0.06 -- nothing is drawn to the fist after this
local CREST_LIFE, BUBBLE_LIFE = 0.32, 0.22 -- seconds
local LOW = 2 -- the one of Licks.Tail that leaves from his hips: on the side of the loaded arm, the others would pass in front of it
local BEYOND = Vector2.new(95, 95) -- degrees: his splinters leave on the far side of him, never towards the eye
local BUILT, BALL = 2.5, 1.8 -- studs from the shoulder to the elbow: as built, and when the arm is a ball
local CHEST, INSIDE = 0.6, 1 -- studs: from the middle of an enemy up to where the fist lands, and from his side, where the server measures, to his middle
local REACH = 4.3 -- studs: where the splinters that go to the fist come from

local GOLD: Rays.Look = { picture = "Shard", color = "Gold", wide = 1.7, foot = 1, tip = 1, clear = 0, glow = 0.3, rush = 1.8 }
local SMEAR: Rays.Look = { picture = "Shard", color = "Ink", wide = 1.15, foot = 1, tip = 1, clear = 0, glow = 0, rush = 1.8 }
local SPEED: Rays.Look = { picture = "White", color = "Smoke", wide = 0.14, foot = 0.2, tip = 1, clear = 0.05, glow = 0.4, rush = 1.8 }
local SCRATCH: Rays.Look = { picture = "White", color = "Ink", wide = 0.12, foot = 0.3, tip = 1, clear = 0, glow = 0, rush = 1.8 }
local GUSH: Rays.Look = { picture = "Shard", color = "Smoke", wide = 2.6, foot = 1, tip = 1, clear = 0, glow = 0.3, rush = 1.8 }

-- Making -----------------------------------------------------------------------------------------------------------------

local function shell(kit: Kit.Kit, name: string): Shell?
	local shape = kit:Shape(name, false)
	return if shape then { shape = shape, at = CFrame.identity, age = math.huge } else nil
end

local function begin(kit: Kit.Kit): Stock
	local chest, floor = kit:Spot(), kit:Spot()
	local sources: Sources = {
		nova = kit:Source(chest, "Nova"),
		warmth = kit:Source(chest, "Warmth"),
		gold = kit:Source(chest, "Sliver", Enum.NormalId.Front),
		dark = kit:Source(chest, "Splinter", Enum.NormalId.Front),
		red = kit:Source(chest, "Sliver", Enum.NormalId.Front),
		spikes = kit:Source(chest, "Spikes"),
		spring = kit:Source(floor, "Spring"),
	}
	sources.gold.emitter.Color = Kit.tints.Gold
	for _, source in { sources.gold, sources.dark, sources.red } do
		source.emitter.SpreadAngle = BEYOND
	end
	local stock: Stock = {
		folds = Folds.new(kit, #RULES.Jerks),
		rays = Rays.new(kit),
		hoops = Hoops.new(kit),
		licks = Licks.new(kit, kit:Pick(3, 5, 7)),
		chest = chest,
		floor = floor,
		sources = sources,
		pulls = {},
		lance = nil,
		smash = nil,
		crest = nil,
		bubble = nil,
	}
	stock.rays:Grow(kit:Pick(8, 10, 12))
	return stock
end

local function pieces(kit: Kit.Kit, body: Body): { (Stock) -> () }
	local list: { (Stock) -> () } = {
		function(stock)
			for i = 1, 4 do
				local spot = kit:Spot()
				stock.pulls[i] = { spot = spot, dark = kit:Source(spot, "Pull", Enum.NormalId.Front), red = kit:Source(spot, "PullRed", Enum.NormalId.Front) }
			end
			stock.hoops:Grow(kit:Pick(3, 4, 5))
		end,
		function(stock)
			stock.crest = shell(kit, "Wall")
			stock.bubble = if Config.Effects.Distortion then shell(kit, "Lens") else nil
		end,
		function(stock)
			stock.lance = Lance.new(kit)
		end,
		function(stock)
			stock.smash = Smash.new(kit, body.ground, stock.rays, stock.hoops)
		end,
	}
	for _ = 1, kit:Pick(1, 2, 3) do
		table.insert(list, 2, function(stock: Stock)
			stock.rays:Grow(6)
		end)
	end
	return list
end

function KongGun.new(kit: Kit.Kit, body: Body): KongGun
	return setmetatable({
		kit = kit,
		body = body,
		stock = nil,
		unmade = pieces(kit, body),
		age = math.huge,
		last = math.huge,
		pullWait = 0,
		nextPull = 1,
		lickWait = 0,
		lineWait = 0,
		side = 1,
		from = Vector3.zero,
		hush = -1,
	} :: Fields, KongGun)
end

local function getStock(self: KongGun, isWhole: boolean): Stock
	local stock = self.stock or begin(self.kit)
	self.stock = stock
	while isWhole and #self.unmade > 0 do
		(table.remove(self.unmade, 1) :: (Stock) -> ())(stock)
	end
	return stock
end

-- What happens at one moment -----------------------------------------------------------------------------------------------

-- The axes of the picture at this place: its right, its top, and away from the eye.
local function picture(at: Vector3, eye: Vector3): (Vector3, Vector3, Vector3)
	local away = at - eye
	away = if away.Magnitude > 0.1 then away.Unit else Vector3.zAxis
	local right = away:Cross(UP)
	right = if right.Magnitude > 0.05 then right.Unit else Vector3.xAxis
	return right, right:Cross(away), away
end

local function hasFlashes(): boolean
	return not GuiService.ReducedMotionEnabled -- no flash for who asked for none
end

-- Gold and black spikes all around him, behind him for the eye.
local function burst(self: KongGun, stock: Stock, eye: Vector3)
	local kit, random, sources = self.kit, self.kit.random, stock.sources
	local chest = self.body.Place("Chest")
	if hasFlashes() then
		sources.nova.emitter.Color = Kit.tints.Gold
		sources.nova.emitter.Size = Styles.sized(sources.nova.emitter.Size, TUNING.BurstSize)
		kit:Emit(sources.nova, 1)
		kit:Emit(sources.warmth, 1)
	end
	kit:Burst(sources.gold, 9)
	kit:Burst(sources.dark, 9)
	local right, top, away = picture(chest, eye)
	local count = kit:Pick(3, 4, 6)
	local turn = random:NextNumber(0, TAU)
	for i = 1, count do -- each black spike has its gold edge
		local angle = turn + (i + random:NextNumber(-0.3, 0.3)) / count * TAU
		local way = right * math.cos(angle) + top * math.sin(angle)
		local at, to, long = chest + away * 1.6, random:NextNumber(9, 13), random:NextNumber(5, 8)
		stock.rays:Throw(GOLD, at + away * 0.3, way, 2, to + 0.6, long + 1, 0.24)
		stock.rays:Throw(SMEAR, at, way, 2.2, to, long, 0.24)
	end
end

local function jerk(self: KongGun, stock: Stock, index: number, isOld: boolean)
	stock.folds:Add(isOld)
	if isOld then
		return
	end
	local elbow, fist = self.body.Place(ELBOW), self.body.Place(FIST)
	local arm = fist - elbow
	local axis = if arm.Magnitude > 0.05 then arm.Unit else UP
	stock.hoops:Throw(fist - axis * 0.8, axis, 3.4 + 0.3 * index, 1.4 + 0.25 * index, 0.15, 0.35, Kit.colors.Wind)
	if index % 2 == 0 then
		stock.licks:Throw(Licks.Coil, function()
			return self.body.Place(FIST)
		end, 1, 1, 0.95)
	end
end

-- He is gone: a crest of dust that opens on the ground, lines that go up on both sides, white gushes, a star where he was.
local function spring(self: KongGun, stock: Stock, eye: Vector3)
	local kit, random, body, rays = self.kit, self.kit.random, self.body, stock.rays
	local hit = body.ground:Find(body.root.Position)
	local at = if hit then hit.at else body.Place("Ground")
	if hit then
		body.Dust(2.4, 12)
		local crest = stock.crest
		if crest then
			crest.at, crest.age = Meshes.across(hit.at + hit.normal * 0.05, hit.normal, random:NextNumber(0, TAU)), 0
			crest.shape.part.Color = body.ground:DustColor(hit)
		end
	end
	stock.floor.WorldPosition = at + UP * 0.6
	if hasFlashes() then
		kit:Emit(stock.sources.spring, 1)
	end
	local right = picture(at, eye)
	for i = 1, kit:Pick(4, 6, 8) do
		local side = if i % 2 == 0 then 1 else -1
		local foot = at + right * (side * random:NextNumber(1, 2.4)) + Ground.flat(random:NextNumber(0, TAU)) * 0.8
		local way = (UP + right * (side * random:NextNumber(0.1, 0.28))).Unit
		rays:Throw(SCRATCH, foot, way, 0.5, random:NextNumber(8, 12), random:NextNumber(4, 7), 0.2)
	end
	for i = 1, kit:Pick(2, 4, 6) do
		local side = if i % 2 == 0 then 1 else -1
		rays:Throw(GUSH, at + right * (side * random:NextNumber(1.6, 3.4)), (UP + right * (side * random:NextNumber(0.12, 0.5))).Unit, -1, random:NextNumber(5, 9), random:NextNumber(4, 6), 0.2, 0.03 + 0.012 * i)
	end
end

local function star(self: KongGun, stock: Stock, size: number)
	if hasFlashes() then
		local emitter = stock.sources.spikes.emitter
		emitter.Size = Styles.sized(emitter.Size, size)
		self.kit:Emit(stock.sources.spikes, 1)
	end
end

local function back(self: KongGun): Vector3
	return -self.body.root.CFrame.LookVector
end

local function blow(self: KongGun, stock: Stock, eye: Vector3)
	local kit, body = self.kit, self.body
	local elbow, fist = body.Place(ELBOW), body.Place(FIST)
	local way = body.root.CFrame.LookVector
	star(self, stock, TUNING.StarSize)
	kit:Burst(stock.sources.dark, 6)
	kit:Burst(stock.sources.red, 7)
	stock.folds:Open();
	(stock.lance :: Lance.Lance):Start(self.from, self.age - LEAVE)
	stock.hoops:Throw(fist + way * 1.5, way, 1.6, TUNING.RingSize, 0.24, 0.05, Kit.colors.Smoke)
	if kit.quality > 1 then
		stock.hoops:Throw(elbow, way, 1.2, TUNING.RingSize * 0.7, 0.2, 0.3, Kit.colors.Wind)
	end
	local bubble = stock.bubble
	if bubble then
		local floor = body.Place("Ground")
		local away = (floor - eye) * Vector3.new(1, 0, 1)
		away = if away.Magnitude > 0.1 then away.Unit else Vector3.zAxis
		bubble.at, bubble.age = CFrame.lookAt(floor + away * 2, floor + away * 3), 0
	end
end

-- Every frame ------------------------------------------------------------------------------------------------------------

local function gather(self: KongGun, stock: Stock, dt: number)
	local kit, random = self.kit, self.kit.random
	local fist = self.body.Place(FIST)
	local force = smooth(0.06, 0.4, self.age)
	self.pullWait -= dt
	if self.pullWait <= 0 and #stock.pulls > 0 then
		self.pullWait = 0.03
		self.nextPull = self.nextPull % #stock.pulls + 1 -- a source that moves takes along what it has not drawn yet: each one rests a little
		local pull = stock.pulls[self.nextPull]
		local from = fist + random:NextUnitVector() * REACH
		pull.spot.WorldCFrame = CFrame.lookAt(from, fist)
		kit:Burst(pull.dark, 1 + 2 * force)
		kit:Burst(pull.red, 1 + 2 * force)
	end
	self.lickWait -= dt
	if self.lickWait <= 0 then
		self.lickWait = kit:Pick(0.15, 0.1, 0.07)
		self.side = -self.side
		stock.licks:Throw(Licks.Drawn, function()
			return self.body.Place(FIST)
		end, self.side, 0.9, 0.5 + 0.35 * force)
	end
end

local function fly(self: KongGun, stock: Stock, dt: number)
	local kit, random, body = self.kit, self.kit.random, self.body
	self.lineWait -= dt
	while self.lineWait <= 0 do
		self.lineWait += kit:Pick(0.034, 0.022, 0.015)
		local way = back(self)
		local out = Meshes.across(Vector3.zero, way, 0) * Ground.flat(random:NextNumber(0, TAU))
		local at = body.Place("Chest") + out * random:NextNumber(4.5, 12)
		if at.Y > body.Place("Ground").Y + 0.4 then
			stock.rays:Throw(SPEED, at, way, -20, random:NextNumber(-3, 4), random:NextNumber(6, 11), 0.17)
		end
	end
	self.lickWait -= dt
	if self.lickWait <= 0 then
		self.lickWait = kit:Pick(0.1, 0.06, 0.045)
		self.side = -self.side
		stock.licks:Throw(Licks.Tail, function()
			return body.Place("Chest")
		end, self.side, 0.9, 0.95, if self.side < 0 then LOW else nil, back(self))
	end
end

local function stepShells(stock: Stock, dt: number, seen: number)
	local crest, bubble = stock.crest, stock.bubble
	if crest and crest.age < CREST_LIFE then
		crest.age += dt
		local x = crest.age / CREST_LIFE
		local radius = 1.6 + 6.6 * (1 - (1 - math.min(x, 1)) ^ 2.2)
		crest.shape.part.Transparency = if x < 1 then 1 - (1 - smooth(0.45, 1, x)) * seen else 1
		Meshes.place(crest.shape, crest.at, Vector3.new(radius / 5.33, 0.45 + 0.75 * math.sin(math.pi * math.min(x + 0.15, 1)), radius / 5.33))
	end
	if bubble and bubble.age < BUBBLE_LIFE then
		bubble.age += dt
		local x = bubble.age / BUBBLE_LIFE
		local radius = 4 + 5 * (1 - (1 - math.min(x, 1)) ^ 2)
		bubble.shape.part.Transparency = if x < 1 then 1 - 0.7 * (1 - x * x) * seen else 1
		Meshes.place(bubble.shape, bubble.at * CFrame.new(0, radius / 2, 0), Vector3.one * (radius / 5))
	end
end

-- Already `age` seconds old. The same attack told again only corrects the clock.
function KongGun.Start(self: KongGun, age: number)
	age = math.max(age, 0)
	if self.age < OVER and self.hush < 0 and math.abs(self.age - age) < LATE then
		self.age = math.max(self.age, age)
		return
	end
	if self.stock then
		self:_still()
	end
	self.age, self.last, self.hush = age, if age < LATE then -1 else age - LATE, -1
	self.pullWait, self.lickWait, self.lineWait = 0, 0, 0
	self.from = self.body.Place(ELBOW)
	local stock = getStock(self, age > RULES.Launch - 0.15)
	for _, at in RULES.Jerks do
		if at <= self.last and age < RULES.At then
			stock.folds:Add(true)
		end
	end
end

-- He was interrupted: nothing new starts, what hangs on him melts. What already flies with an enemy goes on.
function KongGun.Stop(self: KongGun)
	local stock = self.stock
	if not stock or self.age >= OVER or self.hush >= 0 then
		return
	end
	self.hush = 0
	stock.folds:Melt()
	stock.sources.spikes.emitter:Clear()
	stock.sources.nova.emitter:Clear()
end

function KongGun.Impact(self: KongGun, at: Vector3, way: Vector3, isHit: boolean)
	local unit = if way.Magnitude > 0.1 then way.Unit else -back(self)
	local smash = getStock(self, true).smash :: Smash.Smash
	if isHit then
		-- the fist runs through an enemy who stands nearer than it goes: the blow shows where it stops, never around the arm
		local ahead = (at - self.body.root.Position):Dot(unit)
		local further = if self.age < RULES.Length and ahead > 0 then math.min(RULES.Gap, self.body.Room()) - ahead else 0
		smash:Enemy(at + unit * math.max(further, INSIDE) + UP * CHEST, unit)
	else
		smash:Wall(at, unit)
	end
end

-- The arm is in use: the scarf and its curls keep away from it.
function KongGun.IsBusy(self: KongGun): boolean
	return self.age < RULES.Length and self.hush < 0
end

-- Where it is, for the scarf: thicker where it has become a ball. Just before the blow, where it is about to shoot, so that the way is free in time.
function KongGun.Arm(self: KongGun): Scarf.Limb
	local place = self.body.Place
	local shoulder, elbow, fist = place(SHOULDER), place(ELBOW), place(FIST)
	local ball = 1 + 1.2 * smooth(BUILT, BALL, (elbow - shoulder).Magnitude)
	if self.age > READY and self.age < RULES.At then
		local root = self.body.root
		fist = root.Position + UP * CHEST + root.CFrame.LookVector * (math.min(RULES.Gap, self.body.Room()) - 1.5)
	end
	return {
		{ at = shoulder, half = 1 },
		{ at = shoulder:Lerp(elbow, 0.5), half = ball },
		{ at = elbow, half = ball },
		{ at = elbow:Lerp(fist, 0.5), half = 1.1 },
		{ at = fist, half = 1.4 },
	}
end

local function events(self: KongGun, stock: Stock, eye: Vector3)
	local function passes(at: number): boolean
		return self.last < at and at <= self.age
	end
	if passes(0) then
		burst(self, stock, eye)
	end
	for i, at in RULES.Jerks do
		if passes(at) then
			jerk(self, stock, i, false)
		end
	end
	if passes(RULES.Launch) then
		spring(self, stock, eye)
	end
	if passes(RULES.Launch + 0.03) then
		star(self, stock, TUNING.FlightSize)
	end
	if passes(LEAVE) then
		self.from = self.body.Place(ELBOW)
	end
	if passes(RULES.At) then
		blow(self, stock, eye)
	end
	if passes(WAKE) then
		for i = 1, self.kit:Pick(1, 2, 2) do
			stock.licks:Throw(Licks.Crescent, function()
				return self.body.Place("Chest")
			end, -1, 1, 1, i)
		end
	end
end

-- seen: 1, then down to 0 when the avatar comes back. right: of the fighter.
function KongGun.Step(self: KongGun, dt: number, seen: number, eye: Vector3, right: Vector3)
	local stock = self.stock
	if not stock then
		return
	end
	local body, hush = self.body, 1
	if self.age < OVER then
		self.age += dt
		if self.hush >= 0 then
			self.hush += dt
			hush = math.max(1 - self.hush / MELT, 0)
			if hush == 0 then
				self.age = math.huge
				self:_still()
			end
		else
			getStock(self, self.age > RULES.Launch - 0.15)
			if #self.unmade > 0 then
				(table.remove(self.unmade, 1) :: (Stock) -> ())(stock)
			end
			local chest = body.Place("Chest")
			local _, _, away = picture(chest, eye)
			stock.chest.WorldCFrame = CFrame.lookAt(chest, chest + away)
			events(self, stock, eye)
			if self.age > 0.05 and self.age < GATHER then
				gather(self, stock, dt)
			elseif self.age > RULES.Launch and self.age < RULES.At then
				fly(self, stock, dt)
			end
			self.last = self.age
		end
		stock.folds:Step(dt, body.Place(SHOULDER), body.Place(ELBOW), body.Place(FIST))
		local lance = stock.lance
		if lance then
			lance:Step(dt, body.Place(FIST), eye, seen * hush)
		end
		stock.licks:Step(dt, eye, right, seen * hush)
	end
	local smash = stock.smash
	local air = if smash and smash:IsBusy() then seen else seen * hush
	stepShells(stock, dt, air)
	stock.rays:Step(dt, eye, air)
	stock.hoops:Step(dt, air)
	if smash then
		smash:Step(dt, eye, seen)
	end
end

-- What hangs on him is put away at once; what has landed elsewhere goes on.
function KongGun._still(self: KongGun)
	local stock = self.stock
	if not stock then
		return
	end
	stock.folds:Clear()
	stock.licks:Clear()
	if stock.lance then
		stock.lance:Clear()
	end
	if not stock.smash or not stock.smash:IsBusy() then
		stock.rays:Clear()
		stock.hoops:Clear()
		for _, one in { stock.crest, stock.bubble } :: { Shell? } do
			if one then
				one.age = math.huge
				one.shape.part.Transparency = 1
			end
		end
	end
end

-- The eye went too far: nothing is left, the stock stays.
function KongGun.Clear(self: KongGun)
	local stock = self.stock
	self.age, self.hush = math.huge, -1
	if not stock then
		return
	end
	if stock.smash then
		stock.smash:Clear()
	end
	self:_still()
end

return KongGun
