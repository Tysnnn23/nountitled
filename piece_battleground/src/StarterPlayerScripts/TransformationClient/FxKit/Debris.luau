--!strict
-- What breaks on the floor: a few stones that the pressure lifts and shakes, many more that the release throws out, and the cracks that
-- open as the shockwave passes. No stone is ever between the fighter and the eye.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local Timeline = require(Shared.Timeline)
local Ground = require(script.Parent.Ground)
local Kit = require(script.Parent.Kit)
local Meshes = require(script.Parent.Meshes)
local Textures = require(script.Parent.Textures)

local Debris = {}
Debris.__index = Debris

-- state: "rest" on the ground or above it, "fly" after the release, then "gone". high: how far the pressure lifts it, in studs.
type Stone = { shape: Meshes.Shape, size: number, home: Vector3?, far: number, way: Vector3, high: number, phase: number, state: string, age: number, push: Vector3, spin: Vector3, at: Vector3 }
type Crack = { beam: Beam, from: Vector3, to: Vector3, near: number, far: number, wide: number, thin: number, isShown: boolean }
type Fields = {
	kit: Kit.Kit,
	ground: Ground.Ground,
	stones: { Stone },
	cracks: { Crack },
	star: Part, -- broken ground around the feet
	decal: Decal,
	starSize: number, -- studs; 0 when the floor is too small or too uneven for it
	isCracked: boolean,
}
export type Debris = typeof(setmetatable({} :: Fields, Debris))

local TAU = 2 * math.pi
local UP = Vector3.yAxis
local STAR = 17 -- studs, where the floor is large and flat enough
local STAR_CHECKS = { 3, 5.5, 8.5 }
local LINE_START = 5 -- studs from the centre
local NEAR, FAR = 3, 6.2 -- studs from the centre: where the lifted stones are, always nearer to him than the camera
local LENS_FROM, LENS_TO = 6, 11 -- studs from the eye: nearer than the first a stone is gone, farther than the second it has its full size
local VEIL_FROM, VEIL_TO = 0.3, 0.62 -- cosines of the angle to the eye between which a stone sinks back into the ground
local flat, smooth = Ground.flat, Timeline.smooth

-- Turned so that Y is the normal of the ground.
local function laid(at: Vector3, normal: Vector3, turn: number): CFrame
	local x = flat(turn)
	local z = x:Cross(normal)
	z = if z.Magnitude > 1e-3 then z.Unit else Vector3.zAxis
	return CFrame.fromMatrix(at, normal:Cross(z).Unit, normal, z)
end

function Debris.new(kit: Kit.Kit, ground: Ground.Ground): Debris
	local star = Instance.new("Part")
	star.Name = "Cracks"
	star.Anchored, star.CanCollide, star.CanTouch, star.CanQuery, star.CastShadow = true, false, false, false, false
	star.Size = Vector3.new(1, 0.05, 1)
	star.Transparency = 1
	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Top
	decal.Texture = Textures.get("Crack").id
	decal.Transparency = 1
	decal.Parent = star
	star.Parent = kit.folder

	local stones: { Stone } = {}
	for i = 1, kit:Pick(6, 10, 16) do
		local shape = kit:Shape(if i % 2 == 0 then "RockA" else "RockB", false)
		if shape then
			table.insert(stones, { shape = shape, size = 1, home = nil, far = 0, way = Vector3.xAxis, high = 0, phase = 0, state = "gone", age = 0, push = Vector3.zero, spin = Vector3.zero, at = Vector3.zero })
		end
	end
	local cracks: { Crack } = {}
	for i = 1, kit:Pick(4, 6, 9) * 3 do
		local beam = kit:Beam("CrackStrip", Color3.new(1, 1, 1))
		beam.FaceCamera = false
		beam.Segments = 2
		beam.TextureMode = Enum.TextureMode.Static
		beam.TextureLength = 9
		beam.LightEmission, beam.LightInfluence, beam.Brightness = 0, 1, 1
		cracks[i] = { beam = beam, from = Vector3.zero, to = Vector3.zero, near = 0, far = 0, wide = 1, thin = 1, isShown = false }
	end
	return setmetatable({ kit = kit, ground = ground, stones = stones, cracks = cracks, star = star, decal = decal, starSize = 0, isCracked = false } :: Fields, Debris)
end

-- Stones -----------------------------------------------------------------------------------------------------------------

local function setDown(self: Debris, stone: Stone, angle: number, far: number, size: number, color: Color3)
	local random, centre = self.kit.random, self.ground.centre :: Ground.Hit
	local way = flat(angle)
	local hit = self.ground:Cast(centre.at + way * far + UP * 6, 14)
	if not hit or hit.isWater then
		return
	end
	stone.size, stone.home, stone.at, stone.way, stone.far = size, hit.at, hit.at, way, far
	stone.high = random:NextNumber(0.7, 3.2)
	stone.phase = random:NextNumber(0, TAU)
	stone.state, stone.age = "rest", 0
	stone.spin = Vector3.new(random:NextNumber(-1, 1), random:NextNumber(-1, 1), random:NextNumber(-1, 1))
	stone.shape.part.Color = color:Lerp(Color3.new(0, 0, 0), random:NextNumber(0, 0.18))
end

local function stoneColor(centre: Ground.Hit): Color3
	return Color3.fromRGB(146, 135, 123):Lerp(centre.color or Kit.colors.Dust, 0.35)
end

-- The few stones of the nine seconds, each at its own distance and height.
function Debris.Scatter(self: Debris)
	local random, centre = self.kit.random, self.ground.centre
	if not centre or centre.isWater then
		return
	end
	local few = self.kit:Pick(3, 5, 7)
	for i = 1, math.min(few, #self.stones) do
		setDown(self, self.stones[i], (i + random:NextNumber(-0.4, 0.4)) / few * TAU, random:NextNumber(NEAR, FAR), random:NextNumber(0.16, 0.36), stoneColor(centre))
	end
end

-- The release tears stones out of the floor all around him and throws them out and up; those of Scatter go with them.
function Debris.Throw(self: Debris)
	local random, centre = self.kit.random, self.ground.centre
	if not centre or centre.isWater then
		return
	end
	for i, stone in self.stones do
		if stone.state ~= "rest" then
			setDown(self, stone, i / #self.stones * TAU, random:NextNumber(3, 8), random:NextNumber(0.25, 0.6), stoneColor(centre))
		end
		if stone.home then
			stone.state, stone.age = "fly", 0
			stone.push = stone.way * random:NextNumber(16, 38) + UP * random:NextNumber(20, 44)
		end
	end
end

-- seen: 0 to 1, their size. tremble: 0 to 1, just after a push or a landing. lift: how much the pressure carries them.
function Debris.StepStones(self: Debris, clock: number, dt: number, seen: number, tremble: number, lift: number, eye: Vector3)
	local centre = self.ground.centre
	local toEye = (eye - (if centre then centre.at else eye)) * Vector3.new(1, 0, 1)
	toEye = if toEye.Magnitude > 0.1 then toEye.Unit else Vector3.zAxis
	for _, stone in self.stones do
		local home = stone.home
		if not home or stone.state == "gone" then
			continue
		end
		stone.age += dt
		local size, angle = stone.size * seen, 0
		local veil = smooth(VEIL_FROM, VEIL_TO, stone.way:Dot(toEye))
		if stone.state == "rest" then
			local hop = tremble * math.abs(math.sin(clock * 21 + stone.phase)) * 0.35
			local float = lift * (stone.high + 0.3 * math.sin(clock * 1.7 + stone.phase))
			local shake = lift * 0.05
			stone.at = home + UP * (size * 0.3 + (hop + float) * (1 - veil) - 1.5 * size * veil)
				+ Vector3.new(math.sin(clock * 43 + stone.phase), math.sin(clock * 51 + stone.phase * 2), math.sin(clock * 47 + stone.phase * 3)) * shake
			angle = lift * clock * 0.6 + hop * 0.5
		else
			stone.push -= UP * 78 * dt
			stone.at += stone.push * dt
			angle = stone.age * 7
			size *= (1 - smooth(0.7, 1.15, stone.age)) * (1 - veil)
			if stone.age >= 1.15 then
				stone.state = "gone"
			end
		end
		size *= smooth(LENS_FROM, LENS_TO, (eye - stone.at).Magnitude)
		stone.shape.part.Transparency = if size > 0.02 then 0 else 1
		local turn = CFrame.Angles(stone.spin.X * angle + stone.phase, stone.phase * 2, stone.spin.Z * angle)
		Meshes.place(stone.shape, CFrame.new(stone.at) * turn, Vector3.one * math.max(size, 0.02))
	end
end

-- Cracks -----------------------------------------------------------------------------------------------------------------

-- How large the star can be without hanging in the air or sinking into the floor.
local function starSize(ground: Ground.Ground, centre: Ground.Hit): number
	local size = 0
	for _, radius in STAR_CHECKS do
		for i = 1, 8 do
			local way = flat(i / 8 * TAU) * radius
			local wanted = centre.at.Y - centre.normal:Dot(way) / math.max(centre.normal.Y, 0.2)
			local hit = ground:Cast(Vector3.new(centre.at.X + way.X, wanted + 2, centre.at.Z + way.Z), 4)
			if not hit or hit.isWater or math.abs(hit.at.Y - wanted) > 0.4 then
				return size
			end
		end
		size = math.min(radius * 2, STAR)
	end
	return size
end

-- Lines are chosen when the shockwave leaves; they open as its front passes and stop at the water or at a drop.
function Debris.Crack(self: Debris)
	local ground, random = self.ground, self.kit.random
	local centre = ground.centre
	if not centre or centre.isWater then
		return
	end
	self.isCracked = true
	self.starSize = starSize(ground, centre)
	self.star.CFrame = laid(centre.at + centre.normal * 0.07, centre.normal, random:NextNumber(0, TAU))
	local lines = #self.cracks // 3
	for line = 0, lines - 1 do
		local angle = (line + random:NextNumber(-0.3, 0.3)) / lines * TAU
		local reach = Config.Aura.Radius * random:NextNumber(0.42, 0.94)
		local near, wide = LINE_START, random:NextNumber(1.5, 2.3)
		local last: Vector3? = nil
		local start = ground:Cast(centre.at + flat(angle) * near + UP * 5, 12)
		if start and not start.isWater then
			last = start.at + UP * 0.1
		end
		for piece = 1, 3 do
			local from = last
			if not from then
				break
			end
			angle += random:NextNumber(-0.2, 0.2)
			local far = near + (reach - LINE_START) / 3
			local hit = ground:Cast(Vector3.new(centre.at.X, from.Y, centre.at.Z) + flat(angle) * far + UP * 6, 13)
			if not hit or hit.isWater then
				break
			end
			local crack = self.cracks[line * 3 + piece]
			crack.from, crack.to, crack.near, crack.far = from, hit.at + UP * 0.1, near, far
			crack.wide, crack.thin = wide, if piece == 3 then 0.15 else wide * 0.72
			crack.isShown = true
			last, near, wide = crack.to, far, crack.thin
		end
	end
end

-- front: radius of the shockwave. gone: 0 to 1.
function Debris.StepCracks(self: Debris, front: number, gone: number)
	if not self.isCracked then
		return
	end
	local open = math.min(front * 2, self.starSize)
	if open > 0.5 then
		self.star.Size = Vector3.new(open, 0.05, open)
		self.decal.Transparency = gone
	end
	for _, crack in self.cracks do
		if not crack.isShown or front <= crack.near then
			continue
		end
		local share = math.clamp((front - crack.near) / (crack.far - crack.near), 0.02, 1)
		local beam, way = crack.beam, crack.to - crack.from
		local across = Vector3.new(-way.Z, 0, way.X).Unit
		local x = way.Unit
		local turn = CFrame.fromMatrix(Vector3.zero, x, across, x:Cross(across))
		local first, second = beam.Attachment0 :: Attachment, beam.Attachment1 :: Attachment
		first.WorldCFrame = turn + crack.from
		second.WorldCFrame = turn + crack.from + way * share
		beam.Width0, beam.Width1 = crack.wide, crack.wide + (crack.thin - crack.wide) * share
		self.kit:Fade(beam, gone)
	end
end

return Debris
