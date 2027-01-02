--!strict
-- The basic attack of a transformed fighter: four hits that follow each other while he keeps clicking. A client only
-- says "click"; who may strike, when each hit starts, whom it touches and what it does are decided here, from the
-- server clock and the server positions.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local Blows = require(script.Parent.Blows)
local DamageService = require(script.Parent.DamageService)
local TransformationService = require(script.Parent.TransformationService)

local StrikeService = {}

local rules = Config.Strike
local names = Config.Attributes
local KIND = "Strike"
local LATE = 0.1 -- seconds: a kept click that starts later than this after its moment (server freeze) starts now

type Series = {
	character: Model,
	index: number, -- the last hit that was started; 0 when the next one is the first again
	blowAt: number?, -- server time at which it strikes; nil once it has, or when it was interrupted
	readyAt: number, -- when the next hit may start
	isKept: boolean, -- a click is waiting for that moment
}

local running: { [Player]: Series } = {}
local lastClick: { [Player]: number } = {}

-- Tells one player that a blow landed. Set by Main.
StrikeService.tell = function(_to: Player, _attackerId: number, _index: number, _at: Vector3, _target: Model) end

-- The box grows forward with his speed: on his own screen he is already a little further than here.
local function leadOf(root: BasePart): number
	local forward = Blows.forward(root)
	local speed = if forward then root.AssemblyLinearVelocity:Dot(forward) else 0 -- comes from his client: any number, or none
	return if speed > 0 then math.min(speed * rules.Lead, rules.MaxLead) else 0
end

local function land(player: Player, series: Series, now: number)
	local body, hit = Blows.bodyOf(player), rules.Hits[series.index]
	if not body or body.character ~= series.character then -- stopped, perhaps by another blow of this very step
		return
	end
	local count = 0
	for _, enemy in Blows.enemiesInBox(player, body, hit.Box, leadOf(body.root)) do
		if count >= rules.MaxTargets then
			return
		end
		local wasDealt = DamageService.deal({
			attacker = player,
			target = enemy.model,
			amount = hit.Damage,
			kind = KIND,
			from = Blows.originOf(body.root, enemy.root),
		})
		if not wasDealt then
			continue
		end
		count += 1
		local away = enemy.root.Position - body.root.Position
		local flat = Vector3.new(away.X, 0, away.Z)
		local outward = if flat.Magnitude > 0.1 then flat.Unit else body.root.CFrame.LookVector
		local at = enemy.root.Position - outward * Blows.CONTACT
		if not Blows.standsFirm(enemy.model) then
			if hit.Throw then
				local velocity = outward * hit.Throw + Vector3.yAxis * (hit.Lift or 0)
				Blows.throw(enemy.model, velocity, hit.RagdollTime or 0, now)
			else
				Blows.hold(enemy.model, now)
			end
		end
		for _, listener in Blows.around(at) do
			StrikeService.tell(listener, player.UserId, series.index, at, enemy.model)
		end
	end
end

-- Series ---------------------------------------------------------------------------------------------------------------------

local function begin(series: Series, at: number)
	local index = series.index % #rules.Hits + 1
	local hit = rules.Hits[index]
	series.index, series.isKept = index, false
	series.blowAt = at + hit.At
	series.readyAt = at + hit.Length + (if index == #rules.Hits then rules.Rest else 0)
	series.character:SetAttribute(names.StrikeIndex, index)
	series.character:SetAttribute(names.StrikeStart, at)
end

local function clearAttributes(character: Model)
	character:SetAttribute(names.StrikeStart, nil)
	character:SetAttribute(names.StrikeIndex, nil)
end

-- He was hit, sat down, died or is no longer transformed: the blow that had not landed yet is lost and the series starts
-- again. The time of the next hit stays the same, so that nothing is gained by being stopped.
local function interrupt(series: Series)
	if series.index > 0 then
		clearAttributes(series.character)
	end
	series.index, series.blowAt, series.isKept = 0, nil, false
end

local function close(player: Player)
	local series = running[player]
	if series then
		running[player] = nil
		clearAttributes(series.character)
	end
end

-- The running series of this body, or a new one.
local function seriesOf(player: Player, character: Model, now: number): Series
	local series = running[player]
	if series and series.character == character then
		return series
	end
	close(player)
	local new: Series = { character = character, index = 0, blowAt = nil, readyAt = now, isKept = false }
	running[player] = new
	return new
end

-- One click. Returns true when it counts: a hit starts now, or the click is kept for the end of the running one.
function StrikeService.request(player: Player): boolean
	local body = Blows.bodyOf(player)
	if not body then
		return false
	end
	local now = Workspace:GetServerTimeNow()
	local series = seriesOf(player, body.character, now)
	if now < series.readyAt - rules.Buffer then
		return false
	end
	if now < series.readyAt or series.blowAt then -- after a late frame, the blow of the hit before is still due: it lands first
		series.isKept = true
		return true
	end
	if now > series.readyAt + rules.Window then
		series.index = 0
	end
	begin(series, now)
	return true
end

-- A special attack of `length` seconds follows. The blow that is still to come lands first; then this series is over, and
-- the next one cannot start before the end of the attack. Returns true when the attack may start now.
function StrikeService.giveWay(player: Player, character: Model, length: number, now: number): boolean
	local series = seriesOf(player, character, now)
	series.isKept = false
	series.readyAt = math.max(series.readyAt, (series.blowAt or now) + length)
	if series.blowAt then
		return false
	end
	interrupt(series)
	return true
end

-- Handler of the remote. Only transformed fighters are counted: the clicks of the others cost nothing.
function StrikeService.onRequest(player: Player)
	if TransformationService.state(player) ~= "Transformed" then
		return
	end
	local now = Workspace:GetServerTimeNow()
	if now - (lastClick[player] or -math.huge) < Config.Requests.StrikeInterval then
		return
	end
	lastClick[player] = now
	StrikeService.request(player)
end

-- The character or the player is about to disappear.
function StrikeService.forget(player: Player)
	close(player)
	lastClick[player] = nil
end

type Due = { player: Player, series: Series, at: number }

-- Blows whose moment has come, the earliest first: of two fighters who strike each other, the faster one wins.
local function dueBlows(now: number): { Due }
	local due: { Due } = {}
	for player, series in running do
		if series.blowAt and now >= series.blowAt then
			table.insert(due, { player = player, series = series, at = series.blowAt })
			series.blowAt = nil
		end
	end
	table.sort(due, function(a: Due, b: Due): boolean
		return a.at < b.at
	end)
	return due
end

-- Every frame.
function StrikeService.step(now: number)
	for _, blow in dueBlows(now) do
		local ok, problem = pcall(land, blow.player, blow.series, now)
		if not ok then
			warn(`Coup de {blow.player.Name} interrompu par une erreur : {problem}`)
		end
	end
	for player, series in running do
		local body = Blows.bodyOf(player)
		if not body or body.character ~= series.character then
			interrupt(series)
		end
		if series.isKept and now >= series.readyAt then
			begin(series, math.max(series.readyAt, now - LATE))
		elseif now > series.readyAt + rules.Window then
			close(player)
		end
	end
end

return StrikeService
