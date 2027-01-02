--!strict
-- Kong Gun, server side: one straight blow. The nearest enemy of the box is hurt and sent far away, straight ahead of the
-- attacker. When nobody is there, the fist may still meet a wall.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local Blows = require(script.Parent.Parent.Blows)
local DamageService = require(script.Parent.Parent.DamageService)

local KongGun = {}

local rules = Config.Attacks.KongGun
local KIND = "KongGun"

KongGun.times = { rules.At }

-- tell: something was touched at this place by a blow that goes this way.
function KongGun.strike(player: Player, body: Blows.Body, now: number, tell: (at: Vector3, way: Vector3, target: Model?) -> ())
	local way = Blows.forward(body.root)
	if not way then
		return
	end
	local count = 0
	for _, enemy in Blows.enemiesInBox(player, body, rules.Box) do
		if count >= rules.MaxTargets then
			break
		end
		local wasDealt = DamageService.deal({
			attacker = player,
			target = enemy.model,
			amount = rules.Damage,
			kind = KIND,
			from = Blows.originOf(body.root, enemy.root),
		})
		if not wasDealt then
			continue
		end
		count += 1
		local at = enemy.root.Position - way * Blows.CONTACT
		if not Blows.standsFirm(enemy.model) then
			local velocity = way * rules.Throw + Vector3.yAxis * rules.Lift
			Blows.throw(enemy.model, velocity, rules.RagdollTime, now, rules.Respite)
		end
		tell(at, way, enemy.model)
	end
	local wall = if count == 0 then Blows.wallAhead(body.root, way, rules.Box) else nil
	if wall then
		tell(wall, way)
	end
end

return KongGun
