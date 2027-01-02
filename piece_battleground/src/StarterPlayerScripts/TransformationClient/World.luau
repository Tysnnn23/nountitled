--!strict
-- The solid world, without the players: what the camera must not cross and what the feet stand on.
local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local World = {}

local REFRESH = 0.5
local params = RaycastParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.RespectCanCollide = true
params.IgnoreWater = true
local refreshed = -math.huge

local function solid(): RaycastParams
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

function World.hasGround(from: Vector3, length: number): boolean
	return Workspace:Raycast(from, Vector3.new(0, -length, 0), solid()) ~= nil
end

-- From the centre of the root part down to the feet.
function World.legLength(humanoid: Humanoid, root: BasePart): number
	local legs = if humanoid.RigType == Enum.HumanoidRigType.R6 then 2 else 0 -- R6: HipHeight leaves them out
	return humanoid.HipHeight + legs + root.Size.Y / 2
end

return World
