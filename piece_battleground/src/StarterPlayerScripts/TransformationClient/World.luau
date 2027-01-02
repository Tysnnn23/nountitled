--!strict
-- The world without the players nor the training dummies: what the camera must not cross, what holds a character up and
-- what stops him.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)

local World = {}

World.CHEST = 3.4 -- studs from the ground to the middle of the fist of an attack
World.FIST = 1.2 -- radius of what it can meet on its way
World.CLIMB = math.rad(50) -- steepest slope that somebody runs up: steeper, it is a wall

local REFRESH = 0.5
local GROUND = math.cos(World.CLIMB) - 0.01 -- upward part of the normal of a surface: from there on he walks on it
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true
params.IgnoreWater = true
local sea = RaycastParams.new()
sea.FilterType = Enum.RaycastFilterType.Include
sea.IgnoreWater = false
local SKY = 30 -- studs above a swimmer: a ray that starts inside the water does not see it
local SOLE = 0.3 -- radius of the ball that looks for the ground: a crack between two planks is no hole
local LADDER = Vector3.new(1.5, 3, 2.5) -- box in front of the chest and the knees
local refreshed = -math.huge

local function solid(): RaycastParams -- also refreshes `sea`
	local now = os.clock()
	if now - refreshed > REFRESH then
		refreshed = now
		local characters: { Instance } = {}
		for _, player in Players:GetPlayers() do
			if player.Character then
				table.insert(characters, player.Character)
			end
		end
		for _, model in CollectionService:GetTagged(Config.Aura.TargetTag) do
			table.insert(characters, model)
		end
		params.FilterDescendantsInstances = characters
		sea.FilterDescendantsInstances = { Workspace.Terrain }
	end
	return params
end

-- How far a ball can travel from a point; the whole length when nothing is in the way.
function World.clear(from: Vector3, direction: Vector3, length: number, radius: number): number
	if length < 0.05 then
		return length
	end
	local hit = Workspace:Spherecast(from, radius, direction * length, solid())
	return if hit then math.min(hit.Distance, length) else length
end

-- Studs from a point to the first wall in this direction, math.huge when there is none so near. What can be walked on is
-- no wall. A ray, also for what touches the point already, and a ball for what it misses: a post, the edge of a wall.
function World.wall(from: Vector3, direction: Vector3, length: number, radius: number): number
	if length < 0.05 then
		return math.huge
	end
	local nearest = math.huge
	local function see(hit: RaycastResult?)
		if hit and hit.Normal.Y < GROUND then
			nearest = math.min(nearest, math.max((hit.Position - from):Dot(direction), 0))
		end
	end
	local way = direction * length
	see(Workspace:Raycast(from, way, solid()))
	see(Workspace:Spherecast(from, radius, way, solid()))
	return nearest
end

-- Studs from the middle of somebody straight ahead to the wall that stops his fist, math.huge when there is none.
function World.room(humanoid: Humanoid, root: BasePart, length: number): number
	local way = World.flat(root.CFrame.LookVector)
	local from = root.Position + Vector3.yAxis * (World.CHEST - World.legLength(humanoid, root))
	return if way then World.wall(from, way, length, World.FIST) else math.huge
end

-- Ground under the feet, `length` studs below the centre, or water to swim in, or a ladder to climb: not in the air.
-- Asked to the world and not to the Humanoid, whose state is only sure for the player who owns it.
function World.holds(root: BasePart, length: number): boolean
	local from = root.Position
	if Workspace:Raycast(from, Vector3.new(0, -length, 0), solid()) then
		return true
	end
	local surface = Workspace:Raycast(from + Vector3.new(0, SKY, 0), Vector3.new(0, -SKY - length, 0), sea)
	if surface and surface.Material == Enum.Material.Water then
		return true
	end
	-- By bounds: a ray could pass between the bars.
	for _, part in Workspace:GetPartBoundsInBox(root.CFrame * CFrame.new(0, -0.5, -1.25), LADDER) do
		if part:IsA("TrussPart") then
			return true
		end
	end
	return false
end

-- Height of what there is to stand on under this point, from `up` studs above it to `down` studs below; nil: nothing.
function World.ground(at: Vector3, up: number, down: number): number?
	local depth = up + down
	local free = World.clear(at + Vector3.yAxis * up, -Vector3.yAxis, depth, SOLE)
	return if free < depth then at.Y + up - free - SOLE else nil
end

function World.hasGround(at: Vector3, up: number, down: number): boolean
	return World.ground(at, up, down) ~= nil
end

-- Along the ground; nil when it points straight up or down.
function World.flat(direction: Vector3): Vector3?
	local level = Vector3.new(direction.X, 0, direction.Z)
	return if level.Magnitude > 0.05 then level.Unit else nil
end

-- From the centre of the root part down to the feet.
function World.legLength(humanoid: Humanoid, root: BasePart): number
	local legs = if humanoid.RigType == Enum.HumanoidRigType.R6 then 2 else 0 -- R6: HipHeight leaves them out
	return humanoid.HipHeight + legs + root.Size.Y / 2
end

return World
