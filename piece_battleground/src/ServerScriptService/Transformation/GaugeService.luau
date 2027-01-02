--!strict
-- The gauge of every player. The value lives here; clients only receive a copy through an attribute of the Player.
-- It belongs to the player, not to the character: dying keeps it, leaving the server forgets it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local folder = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(folder.Config)
local GaugeMath = require(folder.GaugeMath)

local GaugeService = {}

export type HitInfo = {
	amount: number, -- health really removed
	target: Model?, -- the model that was hit, needed when it is not a player
	givesGauge: boolean?, -- false for damage over time
}
type Gauge = { value: number, sent: number, sentAt: number }

local gauges: { [Player]: Gauge } = {}
-- attacker -> victim -> time of the last hit that gave gauge
local lastHits: { [Player]: { [Instance]: number } } = {}
local nextPurge = 0

function GaugeService.track(player: Player)
	if gauges[player] then
		return
	end
	local value = GaugeMath.clamp(Config.Gauge.StartValue)
	gauges[player] = { value = value, sent = value, sentAt = 0 }
	player:SetAttribute(Config.Attributes.Gauge, value)
end

function GaugeService.forget(player: Player)
	gauges[player] = nil
	lastHits[player] = nil -- as a victim he is forgotten by the next purge
end

function GaugeService.get(player: Player): number
	local gauge = gauges[player]
	return if gauge then gauge.value else 0
end

function GaugeService.set(player: Player, value: number): number
	local gauge = gauges[player]
	if not gauge then
		return 0
	end
	gauge.value = GaugeMath.clamp(value)
	return gauge.value
end

function GaugeService.add(player: Player, amount: number): number
	return GaugeService.set(player, GaugeService.get(player) + amount)
end

-- Uses up dt seconds of transformation; returns what is left.
function GaugeService.drain(player: Player, dt: number): number
	return GaugeService.set(player, GaugeMath.drain(GaugeService.get(player), dt))
end

-- The gauge is frozen during the 9 seconds: the aura hits everybody around for free, it must not pay itself back.
-- Once transformed the hits count again, which is how a good fighter makes the transformation last.
local function regen(player: Player)
	if player:GetAttribute(Config.Attributes.State) ~= "Transforming" then
		GaugeService.set(player, GaugeMath.regen(GaugeService.get(player)))
	end
end

-- Called by DamageService, and only by it, for every hit that removed health: blocked hits and hits between team mates
-- never come here. Damage without an author (falls, traps) and damage over time give nothing.
function GaugeService.onHit(attacker: Player?, victim: Player?, info: HitInfo)
	local target: Instance? = victim or info.target
	if not attacker or not target or attacker == victim then
		return
	end
	if info.givesGauge == false or not (info.amount > 0) then
		return
	end
	local victims = lastHits[attacker]
	if not victims then
		victims = {}
		lastHits[attacker] = victims
	end
	local now = Workspace:GetServerTimeNow()
	local last = victims[target]
	if last and now - last < Config.Gauge.PairCooldown then
		return
	end
	victims[target] = now
	regen(attacker)
	if victim then
		regen(victim)
	end
end

-- Every frame: sends the changed values, at most once per ReplicateEvery, and forgets the old hits.
function GaugeService.step(now: number)
	for player, gauge in gauges do
		if gauge.value ~= gauge.sent and now - gauge.sentAt >= Config.Gauge.ReplicateEvery then
			gauge.sent, gauge.sentAt = gauge.value, now
			player:SetAttribute(Config.Attributes.Gauge, gauge.value)
		end
	end
	if now < nextPurge then
		return
	end
	nextPurge = now + 1
	for attacker, victims in lastHits do
		for victim, at in victims do
			if now - at >= Config.Gauge.PairCooldown then
				victims[victim] = nil
			end
		end
		if next(victims) == nil then
			lastHits[attacker] = nil
		end
	end
end

return GaugeService
