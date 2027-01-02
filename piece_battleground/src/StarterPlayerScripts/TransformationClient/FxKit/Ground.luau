--!strict
-- The floor under the fighter: what it is made of, and its height in every direction. Raycasts on the parts of the map, the terrain
-- and the sea. Heights are measured once and kept: the fighter stands still while it transforms.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local Kit = require(script.Parent.Kit)

local Ground = {}
Ground.__index = Ground

export type Hit = { at: Vector3, normal: Vector3, isWater: boolean, color: Color3? }
type Fields = {
	kit: Kit.Kit,
	params: RaycastParams,
	refreshed: number,
	centre: Hit?,
	heights: { [number]: number | false }, -- false: nothing under this point
	points: number, -- directions in which the ground is measured
}
export type Ground = typeof(setmetatable({} :: Fields, Ground))

local TAU = 2 * math.pi
local UP = Vector3.yAxis
local RADIUS = Config.Aura.Radius
local RINGS = 7 -- radii at which the ground is measured
local STEP = 2.5 -- studs: a higher or lower object between two rings is crossed, not climbed

function Ground.flat(angle: number): Vector3
	return Vector3.new(math.cos(angle), 0, math.sin(angle))
end
local flat = Ground.flat

function Ground.new(kit: Kit.Kit): Ground
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	params.IgnoreWater = false
	return setmetatable({ kit = kit, params = params, refreshed = -math.huge, centre = nil, heights = {}, points = kit:Pick(8, 10, 12) } :: Fields, Ground)
end

-- The first thing of the map on this way. Players, dummies and the effects themselves are not part of it.
function Ground.Ray(self: Ground, from: Vector3, way: Vector3): Hit?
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
	local hit = Workspace:Raycast(from, way, self.params)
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

function Ground.Cast(self: Ground, from: Vector3, depth: number): Hit?
	return self:Ray(from, Vector3.new(0, -depth, 0))
end

function Ground.DustColor(_self: Ground, hit: Hit): Color3
	if hit.isWater then
		return Kit.colors.Water
	end
	local own = hit.color
	return if own then Kit.colors.Dust:Lerp(own, 0.3) else Kit.colors.Dust
end

-- The floor under this point of the body; kept while the fighter stands on the same spot. true when it has just been measured.
function Ground.Find(self: Ground, at: Vector3): (Hit?, boolean)
	local known = self.centre
	if known and ((known.at - at) * Vector3.new(1, 0, 1)).Magnitude < 2 and at.Y - known.at.Y < 7 and at.Y > known.at.Y then
		return known, false
	end
	local hit = self:Cast(at + UP * 2, 16)
	if hit then
		self.centre = hit
		table.clear(self.heights)
	end
	return hit, hit ~= nil
end

-- Height of the ground in one of the measured directions, between two measured radii. nil: nothing under this point.
function Ground.Height(self: Ground, direction: number, radius: number): number?
	local centre = self.centre
	if not centre then
		return nil
	end
	direction %= self.points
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
				known = if not hit then false elseif math.abs(hit.at.Y - inner) > STEP then inner else hit.at.Y
			end
			self.heights[key] = known
		end
		return known :: number | false
	end
	local x = math.clamp(radius / RADIUS * RINGS, 0, RINGS)
	local low, high = measured(math.floor(x)), measured(math.ceil(x))
	return if low and high then low + (high - low) * (x - math.floor(x)) else nil
end

-- The plane through the ground at this distance: its place at the centre, its normal, and how far the ground is from it at most.
function Ground.Plane(self: Ground, radius: number): (Vector3, Vector3, number)
	local centre = (self.centre :: Hit).at
	local sum, slope, n = 0, Vector3.zero, 0
	for i = 0, self.points - 1 do
		local height = self:Height(i, radius)
		if height then
			n += 1
			sum += height
			slope += flat(i / self.points * TAU) * height
		end
	end
	if n < self.points or radius < 0.1 then
		return centre, UP, if n < self.points then math.huge else 0
	end
	local middle = sum / n
	slope *= 2 / n / radius
	local worst = 0
	for i = 0, self.points - 1 do
		worst = math.max(worst, math.abs(self:Height(i, radius) :: number - middle - slope:Dot(flat(i / n * TAU)) * radius))
	end
	return Vector3.new(centre.X, middle, centre.Z), (UP - slope).Unit, worst
end

-- A few rays per frame ahead of the shockwave, instead of all of them in its first frame.
function Ground.Prepare(self: Ground, share: number)
	for direction = 0, self.points - 1 do
		if direction / self.points <= share then
			self:Height(direction, share * RADIUS)
		end
	end
end

return Ground
