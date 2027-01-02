--!strict
-- The bodies around the local player: who stands in his way when a hit or an attack carries him forward.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)

local Crowd = {}

-- Studs from `root` to the nearest body ahead, in a corridor that is 2 * side wide and 2 * height high, and this body;
-- math.huge when nobody is there. counts: which characters are looked at; all of them when it is not given. level: height
-- of the middle of the corridor so many studs ahead, for one that goes up or down.
function Crowd.ahead(
	root: BasePart,
	look: Vector3,
	side: number,
	height: number,
	counts: ((Model) -> boolean)?,
	level: ((number) -> number)?
): (number, BasePart?)
	local nearest, body = math.huge, nil :: BasePart?
	local function see(model: Model)
		local other = model:FindFirstChild("HumanoidRootPart")
		if not other or other == root or not other:IsA("BasePart") or (counts and not counts(model)) then
			return
		end
		local away = other.Position - root.Position
		local ahead = away:Dot(look)
		if ahead <= 0 or ahead >= nearest or (away - look * ahead - Vector3.yAxis * away.Y).Magnitude >= side then
			return
		end
		if math.abs(other.Position.Y - (if level then level(ahead) else root.Position.Y)) < height then
			nearest, body = ahead, other
		end
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			see(player.Character)
		end
	end
	for _, model in CollectionService:GetTagged(Config.Aura.TargetTag) do
		if model:IsA("Model") then
			see(model)
		end
	end
	return nearest, body
end

-- The rule of the server (DamageService): alive, in the world, of another team or of none, without protection.
function Crowd.isEnemy(model: Model): boolean
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	if not humanoid or humanoid.Health <= 0 or model:FindFirstChildOfClass("ForceField") then
		return false
	end
	local me, other = Players.LocalPlayer, Players:GetPlayerFromCharacter(model)
	if not other then
		return true -- a tagged model
	end
	return other ~= me and (other.Neutral or me.Neutral or other.Team == nil or other.Team ~= me.Team)
end

return Crowd
