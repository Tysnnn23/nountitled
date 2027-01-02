--!strict
-- What happens on the floor: stones that tremble and fly, cracks, the front of the shockwave. Everything follows raycasts, on the
-- parts of the map, the terrain and the sea. Heights are measured once and kept: the fighter stands still while it transforms.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local Kit = require(script.Parent.Kit)
local Meshes = require(script.Parent.Meshes)

local Ground = {}
Ground.__index = Ground

export type Hit = { at: Vector3, normal: Vector3, isWater: boolean, color: Color3? }
type Stone = { shape: Meshes.Shape, size: number, home: Vector3?, far: number, way: Vector3, phase: number, state: "rest" | "fly" | "gone", age: number, push: Vector3, spin: Vector3, at: Vector3 }
type Crack = { beam: Beam, from: Vector3, to: Vector3, near: number, far: number, wide: number, thin: number, isShown: boolean }
type Fields = {
	kit: Kit.Kit,
	params: RaycastParams,
	refreshed: number,
	centre: Hit?,
	heights: { [number]: number | false }, -- false: nothing under this point
	points: number, -- around the front of the shockwave
	ring: { Beam },
	spots: { Attachment },
	walls: { Kit.Source },
	edge: Meshes.Shape?,
	wall: Meshes.Shape?,
	stones: { Stone },
	cracks: { Crack },
	star: Part,
	decal: Decal,
	crackStart: number,
	dusted: number, -- radius up to which the front has raised dust
	isCracked: boolean,
}
export type Ground = typeof(setmetatable({} :: Fields, Ground))

local TAU = 2 * math.pi
local UP = Vector3.yAxis
local RADIUS = Config.Aura.Radius
local RINGS = 7 -- radii at which the ground is measured
local STAR = 17 -- studs, broken ground around the feet

local smooth = function(a: number, b: number, t: number): number
	local x = math.clamp((t - a) / (b - a), 0, 1)
	return x * x * (3 - 2 * x)
end

local function flat(angle: number): Vector3
	return Vector3.new(math.cos(angle), 0, math.sin(angle))
end

-- Turned so that Y is the normal of the ground.
local function laid(at: Vector3, normal: Vector3, turn: number): CFrame
	local x = flat(turn)
	local z = x:Cross(normal)
	z = if z.Magnitude > 1e-3 then z.Unit else Vector3.zAxis
	return CFrame.fromMatrix(at, normal:Cross(z).Unit, normal, z)
end

function Ground.new(kit: Kit.Kit): Ground
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	params.IgnoreWater = false
	local star = Instance.new("Part")
	star.Name = "Cracks"
	star.Anchored, star.CanCollide, star.CanTouch, star.CanQuery, star.CastShadow = true, false, false, false, false
	star.Size = Vector3.new(1, 0.05, 1)
	star.Transparency = 1
	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Top
	decal.Texture = require(script.Parent.Textures).get("Crack").id
	decal.Transparency = 1
	decal.Parent = star
	star.Parent = kit.folder

	local self: Ground = setmetatable({
		kit = kit,
		params = params,
		refreshed = -math.huge,
		centre = nil,
		heights = {},
		points = kit:Pick(10, 16, 24),
		ring = {},
		spots = {},
		walls = {},
		edge = nil,
		wall = nil,
		stones = {},
		cracks = {},
		star = star,
		decal = decal,
		crackStart = 0,
		dusted = 0,
		isCracked = false,
	} :: Fields, Ground)
	for i = 1, self.points do
		local beam = kit:Beam("Shock")
		beam.FaceCamera = false
		beam.Segments = 8
		self.ring[i] = beam
	end
	for i = 1, kit:Pick(5, 9, 14) do
		local spot = kit:Spot()
		self.spots[i] = spot
		self.walls[i] = kit:Source(spot, "Front", Enum.NormalId.Front)
	end
	self.edge = kit:Shape("Ring", false)
	self.wall = kit:Shape("Wall", false)
	for i = 1, kit:Pick(4, 8, 14) do
		local shape = kit:Shape(if i % 2 == 0 then "RockA" else "RockB", false)
		if shape then
			self.stones[i] = { shape = shape, size = 1, home = nil, far = 0, way = Vector3.xAxis, phase = 0, state = "gone", age = 0, push = Vector3.zero, spin = Vector3.zero, at = Vector3.zero }
		end
	end
	for i = 1, kit:Pick(4, 6, 9) * 3 do
		local beam = kit:Beam("CrackStrip", Color3.new(1, 1, 1))
		beam.FaceCamera = false
		beam.Segments = 2
		beam.TextureMode = Enum.TextureMode.Static
		beam.TextureLength = 9
		beam.LightEmission, beam.LightInfluence, beam.Brightness = 0, 1, 1
		self.cracks[i] = { beam = beam, from = Vector3.zero, to = Vector3.zero, near = 0, far = 0, wide = 1, thin = 1, isShown = false }
	end
	return self
end

-- Players, dummies and the effects themselves are not ground.
function Ground.Cast(self: Ground, from: Vector3, depth: number): Hit?
	local now = os.clock()
	if now - self.refreshed > 0.5 then
		self.refreshed = now
		local ignored: { Instance } = CollectionService:GetTagged(Config.Aura.TargetTag)
		for _, player in Players:GetPlayers() do
			if player.Character then
				table.insert(ignored, player.Character)
			end
		end
		table.insert(ignored, self.kit.folder.Parent or self.kit.folder)
		self.params.FilterDescendantsInstances = ignored
	end
	local hit = Workspace:Raycast(from, Vector3.new(0, -depth, 0), self.params)
	if not hit then
		return nil
	end
	local isWater = hit.Material == Enum.Material.Water
	local color: Color3? = nil
	if hit.Instance == Workspace.Terrain then
		if not isWater then
			local ok, own = pcall(Workspace.Terrain.GetMaterialColor, Workspace.Terrain, hit.Material)
			color = if ok then own else nil
		end
	elseif hit.Instance:IsA("BasePart") and hit.Instance.Transparency < 0.5 then -- an invisible collision part has no colour of its own
		color = hit.Instance.Color
	end
	return { at = hit.Position, normal = if isWater then UP else hit.Normal, isWater = isWater, color = color }
end

function Ground.DustColor(_self: Ground, hit: Hit?): Color3
	if hit and hit.isWater then
		return Kit.colors.Water
	end
	local own = hit and hit.color
	return if own then Kit.colors.Dust:Lerp(own, 0.15) else Kit.colors.Dust
end

-- A new place under the feet; what was measured before is forgotten.
function Ground.SetCentre(self: Ground, hit: Hit)
	self.centre = hit
	table.clear(self.heights)
	local color = ColorSequence.new(self:DustColor(hit))
	for _, source in self.walls do
		source.emitter.Color = color
	end
end

-- Height of the ground in one of the directions of the front, between two measured radii.
function Ground.Height(self: Ground, direction: number, radius: number): number?
	local centre = self.centre
	if not centre then
		return nil
	end
	local function measured(ring: number): number | false
		if ring <= 0 then
			return centre.at.Y
		end
		local key = direction * 100 + ring
		local known = self.heights[key]
		if known == nil then
			local inner = measured(ring - 1)
			known = false
			if inner then
				local out = centre.at + flat(direction / self.points * TAU) * (ring / RINGS * RADIUS)
				local hit = self:Cast(Vector3.new(out.X, inner + 9, out.Z), 26)
				known = if hit then hit.at.Y else false
			end
			self.heights[key] = known
		end
		return known :: number | false
	end
	local x = math.clamp(radius / RADIUS * RINGS, 0, RINGS)
	local low, high = measured(math.floor(x)), measured(math.ceil(x))
	return if low and high then low + (high - low) * (x - math.floor(x)) else nil
end

-- A few rays per frame ahead of the shockwave, instead of all of them in its first frame.
function Ground.Prepare(self: Ground, share: number)
	for direction = 0, self.points - 1 do
		if direction / self.points <= share then
			self:Height(direction, share * RADIUS)
		end
	end
end

-- Stones -----------------------------------------------------------------------------------------------------------------

function Ground.ScatterStones(self: Ground)
	local centre, random = self.centre, self.kit.random
	if not centre or centre.isWater then
		return
	end
	local color = Color3.fromRGB(146, 135, 123):Lerp(centre.color or Kit.colors.Dust, 0.2)
	for i, stone in self.stones do
		local way = flat((i + random:NextNumber(-0.35, 0.35)) / #self.stones * TAU)
		local far = random:NextNumber(3.4, 11)
		local hit = self:Cast(centre.at + way * far + UP * 6, 14)
		if hit and not hit.isWater then
			stone.size = random:NextNumber(0.22, 0.58)
			stone.home, stone.at = hit.at, hit.at
			stone.way, stone.far = way, far
			stone.phase = random:NextNumber(0, TAU)
			stone.state, stone.age = "rest", 0
			stone.spin = Vector3.new(random:NextNumber(-1, 1), random:NextNumber(-1, 1), random:NextNumber(-1, 1))
			stone.shape.part.Color = color:Lerp(Color3.new(0, 0, 0), random:NextNumber(0, 0.18))
		end
	end
end

-- tremble: 0 to 1, just after a push or a landing. lift: how much the pressure carries them. front: radius of the shockwave.
function Ground.StepStones(self: Ground, clock: number, dt: number, seen: number, tremble: number, lift: number, front: number)
	for _, stone in self.stones do
		local home = stone.home
		if not home or stone.state == "gone" then
			continue
		end
		stone.age += dt
		local size, angle = stone.size * seen, 0
		if stone.state == "rest" then
			if front >= stone.far then
				local random = self.kit.random
				stone.state, stone.age = "fly", 0
				stone.push = stone.way * random:NextNumber(20, 36) + UP * random:NextNumber(16, 31)
			else
				local hop = tremble * math.abs(math.sin(clock * 21 + stone.phase)) * 0.55
				local float = lift * (0.55 + 0.45 * math.sin(clock * 2.4 + stone.phase)) * (1.6 - stone.size)
				stone.at = home + UP * (size * 0.3 + hop + float)
				angle = (hop * 0.5 + float * 0.35) * math.sin(stone.phase * 3) * 2
			end
		end
		if stone.state == "fly" then
			stone.push -= UP * 78 * dt
			stone.at += stone.push * dt
			angle = stone.age * 7
			size *= 1 - smooth(0.55, 1, stone.age)
			if stone.age >= 1 then
				stone.state = "gone"
				stone.shape.part.Transparency = 1
				continue
			end
		end
		stone.shape.part.Transparency = if size > 0.02 then 0 else 1
		local turn = CFrame.Angles(stone.spin.X * angle + stone.phase, stone.phase * 2, stone.spin.Z * angle)
		Meshes.place(stone.shape, CFrame.new(stone.at) * turn, Vector3.one * math.max(size, 0.02))
	end
end

-- Cracks -----------------------------------------------------------------------------------------------------------------

-- Lines are chosen when the shockwave leaves; they open as its front passes and stop at the water or at a drop.
function Ground.Crack(self: Ground, clock: number)
	self.isCracked, self.crackStart = true, clock
	local centre, random = self.centre, self.kit.random
	for _, crack in self.cracks do
		crack.isShown = false
	end
	if not centre or centre.isWater then
		return
	end
	self.star.CFrame = laid(centre.at + centre.normal * 0.07, centre.normal, random:NextNumber(0, TAU))
	local lines = #self.cracks // 3
	for line = 0, lines - 1 do
		local angle = (line + random:NextNumber(-0.3, 0.3)) / lines * TAU
		local reach = RADIUS * random:NextNumber(0.42, 0.94)
		local near, wide = STAR * 0.3, random:NextNumber(1.5, 2.3)
		local last: Vector3? = nil
		local start = self:Cast(centre.at + flat(angle) * near + UP * 5, 12)
		if start and not start.isWater then
			last = start.at + UP * 0.1
		end
		for piece = 1, 3 do
			local from = last
			if not from then
				break
			end
			angle += random:NextNumber(-0.2, 0.2)
			local far = near + (reach - STAR * 0.3) / 3
			local hit = self:Cast(Vector3.new(centre.at.X, from.Y, centre.at.Z) + flat(angle) * far + UP * 6, 13)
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

function Ground.StepCracks(self: Ground, front: number, linger: number)
	if not self.isCracked then
		return
	end
	local gone = smooth(0.45, 1, linger)
	local centre = self.centre
	local open = math.min(front * 2, STAR)
	if centre and not centre.isWater and open > 0.5 then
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
	if linger >= 1 then
		self.isCracked = false
	end
end

-- Shockwave --------------------------------------------------------------------------------------------------------------

-- share: Timeline.shock, so the drawn front is exactly where the server says the wave is.
function Ground.Wave(self: Ground, share: number)
	local centre = self.centre
	local kit = self.kit
	if not centre or share <= 0 then
		return
	end
	local radius = share * RADIUS
	local fade = smooth(0.62, 1, share)
	local n = self.points
	local width = 1.6 + 3.6 * share
	local bend = 4 / 3 * math.tan(TAU / n / 4) * radius
	local places: { Vector3 | false } = {}
	for i = 0, n - 1 do
		local height = self:Height(i, radius)
		places[i] = if height then Vector3.new(centre.at.X, height + 0.3 + width * 0.26, centre.at.Z) + flat(i / n * TAU) * radius else false
	end
	for i = 0, n - 1 do
		local beam = self.ring[i + 1]
		local a, b = places[i], places[(i + 1) % n]
		if a and b and math.abs(a.Y - b.Y) < 9 and share < 1 then
			for index, at in { a, b } do
				local out = flat((i + index - 1) / n * TAU)
				local spot = (if index == 1 then beam.Attachment0 else beam.Attachment1) :: Attachment
				local x = Vector3.new(-out.Z, 0, out.X) -- along the circle
				local y = (out * 0.86 - UP * 0.5).Unit -- banked, so that it is seen from a low camera too
				spot.WorldCFrame = CFrame.fromMatrix(at, x, y, x:Cross(y))
			end
			beam.CurveSize0, beam.CurveSize1 = bend, bend
			beam.Width0, beam.Width1 = width, width
			kit:Fade(beam, fade)
		else
			kit:Fade(beam, 1)
		end
	end

	local edge, wall = self.edge, self.wall
	local at = CFrame.new(centre.at + UP * 0.6)
	if edge then
		edge.part.Material = Enum.Material.Neon
		edge.part.Color = Kit.colors.Wind
		edge.part.Transparency = if share < 1 then 0.15 + 0.85 * fade else 1
		Meshes.place(edge, at * CFrame.Angles(0, share * 1.9, 0), Vector3.new(radius / 5, 2.6, radius / 5))
	end
	if wall then
		wall.part.Color = self:DustColor(centre):Lerp(Color3.new(1, 1, 1), 0.5)
		wall.part.Transparency = if share < 1 then 0.74 + 0.26 * smooth(0.45, 1, share) else 1
		Meshes.place(wall, at * CFrame.Angles(0, -share * 1.2, 0), Vector3.new(radius * 0.94 / 5, 2.3 - 1.1 * share, radius * 0.94 / 5))
	end

	local pace = kit:Pick(7, 5.6, 4.6)
	while self.dusted + pace <= radius do
		self.dusted += pace
		for i, source in self.walls do
			local place = (i - 1) / #self.walls * n
			local height = self:Height(math.floor(place), self.dusted)
			if height then
				local out = flat((place + (self.dusted // pace % 2) * 0.5) / n * TAU)
				local spot = Vector3.new(centre.at.X, height + 2 + 0.8 * share, centre.at.Z) + out * (self.dusted - 1)
				self.spots[i].WorldCFrame = CFrame.lookAt(spot, spot + out + UP * 0.35)
				kit:Emit(source, 1)
			end
		end
	end
end

-- A wave that is already under way when this player starts to see it.
function Ground.Skip(self: Ground, share: number)
	self.dusted = share * RADIUS
end

return Ground
