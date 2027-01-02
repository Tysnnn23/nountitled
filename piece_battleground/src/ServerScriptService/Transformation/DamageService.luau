--!strict
-- The single door for damage: every attack asks here, nothing else may lower the health of a fighter.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local GaugeService = require(script.Parent.GaugeService)

local DamageService = {}

export type Hit = {
	attacker: Player?, -- nil: the map itself; such a hit never gives gauge
	target: Model,
	amount: number,
	kind: string, -- name of the attack
	givesGauge: boolean?, -- false for damage over time
	from: Vector3?, -- where the hit comes from; when given, walls stop it
}

local function humanoidOf(model: Model): Humanoid?
	return model:FindFirstChildOfClass("Humanoid")
end

local function sameTeam(a: Player, b: Player): boolean
	return not a.Neutral and not b.Neutral and a.Team ~= nil and a.Team == b.Team
end

-- Players of another team or without a team, and models tagged as targets. Other models (merchants, decor) are not.
function DamageService.isEnemy(attacker: Player?, target: Model): boolean
	local victim = Players:GetPlayerFromCharacter(target)
	if not victim then
		return CollectionService:HasTag(target, Config.Aura.TargetTag)
	end
	return attacker == nil or (victim ~= attacker and not sameTeam(attacker, victim))
end

-- An enemy, alive, in the world and without spawn protection.
function DamageService.canHit(attacker: Player?, target: Model): boolean
	local humanoid = humanoidOf(target)
	if not humanoid or humanoid.Health <= 0 or not target:IsDescendantOf(Workspace) then
		return false
	end
	return DamageService.isEnemy(attacker, target) and target:FindFirstChildOfClass("ForceField") == nil
end

-- True when no solid scenery stands between two points. Characters never count as walls.
function DamageService.clearLine(from: Vector3, to: Vector3, ignore: { Instance }?): boolean
	local skipped: { Instance } = if ignore then table.clone(ignore) else {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(skipped, player.Character)
		end
	end
	for _, model in CollectionService:GetTagged(Config.Aura.TargetTag) do
		table.insert(skipped, model)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = skipped
	params.RespectCanCollide = true
	params.IgnoreWater = true
	return Workspace:Raycast(from, to - from, params) == nil
end

-- Returns true when health was removed.
function DamageService.deal(hit: Hit): boolean
	local target, amount = hit.target, hit.amount
	if not (amount > 0 and amount < math.huge) or not DamageService.canHit(hit.attacker, target) then
		return false
	end
	local humanoid = humanoidOf(target) :: Humanoid
	if hit.from then
		local root = target:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") and not DamageService.clearLine(hit.from, root.Position) then
			return false
		end
	end
	local before = humanoid.Health
	humanoid:TakeDamage(amount)
	local removed = before - math.max(humanoid.Health, 0)
	if removed <= 0 then
		return false
	end
	GaugeService.onHit(hit.attacker, Players:GetPlayerFromCharacter(target), {
		amount = removed,
		target = target,
		givesGauge = hit.givesGauge,
	})
	return true
end

return DamageService
