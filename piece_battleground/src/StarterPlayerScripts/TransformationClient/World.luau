--!strict
-- The world without the players: what the camera must not cross and what holds a character up.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local World = {}

local REFRESH = 0.5
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true
params.IgnoreWater = true
local sea = RaycastParams.new()
sea.FilterType = Enum.RaycastFilterType.Include
sea.IgnoreWater = false
local SKY = 30 -- studs above a swimmer: a ray that starts inside the water does not see it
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

-- There is something to stand on under this point, from `up` studs above it to `down` studs below.
function World.hasGround(at: Vector3, up: number, down: number): boolean
	local depth = up + down
	return World.clear(at + Vector3.yAxis * up, -Vector3.yAxis, depth, 0.3) < depth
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
