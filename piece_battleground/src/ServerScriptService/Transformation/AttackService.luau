--!strict
-- The special attacks of a transformed fighter. A client only gives the id of the one it wants; who may attack, when it
-- starts, where he stands at the moment of each blow and what the blow does are decided here, from the server clock and
-- the server positions. What an attack does to the others is written in its own module: a new attack is one row in
-- Config.Attacks and one row in AttackService.moves.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local Blows = require(script.Parent.Blows)
local KongGun = require(script.Parent.Attacks.KongGun)
local StrikeService = require(script.Parent.StrikeService)
local TransformationService = require(script.Parent.TransformationService)

local AttackService = {}

type Move = {
	times: { number }, -- moments of its blows, in seconds from the start, in order
	strike: (player: Player, body: Blows.Body, now: number, tell: (at: Vector3, way: Vector3, target: Model?) -> ()) -> (),
}
type Rules = { Cooldown: number, Length: number, MaxTravel: number }
type Attack = {
	id: string,
	move: Move,
	rules: Rules,
	character: Model,
	start: number?, -- server time; nil while the blow of a basic hit is still to come
	from: Vector3, -- where he was at that time
	blow: number, -- number of the next blow
}

local names = Config.Attributes

AttackService.moves = { KongGun = KongGun } :: { [string]: Move }

local running: { [Player]: Attack } = {}
local readyAt: { [Player]: { [string]: number } } = {} -- server time from which each attack can be used again
local lastAsk: { [Player]: number } = {}

-- Tells one player what a blow touched: an enemy, or a wall when there is no target. Set by Main.
AttackService.tell = function(_to: Player, _attackerId: number, _id: string, _at: Vector3, _way: Vector3, _target: Model?) end

-- An attack that runs, or waits for the blow of a basic hit to land.
function AttackService.isBusy(player: Player): boolean
	return running[player] ~= nil
end

-- It is over, or interrupted: what had not landed yet is lost.
function AttackService.stop(player: Player)
	local attack = running[player]
	if not attack then
		return
	end
	running[player] = nil
	attack.character:SetAttribute(names.AttackStart, nil)
	attack.character:SetAttribute(names.AttackName, nil)
end

-- Starts as soon as no basic hit has its blow still to come. The cooldown is paid here, whatever happens next.
local function tryBegin(player: Player, attack: Attack, root: BasePart, now: number)
	if not StrikeService.giveWay(player, attack.character, attack.rules.Length, now) then
		return
	end
	attack.start, attack.from = now, root.Position
	local ready = readyAt[player] or {}
	readyAt[player] = ready
	ready[attack.id] = now + attack.rules.Cooldown
	player:SetAttribute(names.ReadyPrefix .. attack.id, ready[attack.id])
	attack.character:SetAttribute(names.AttackName, attack.id)
	attack.character:SetAttribute(names.AttackStart, now)
end

-- Returns true when the attack starts, now or right after the blow of the basic hit that runs.
function AttackService.request(player: Player, id: unknown): boolean
	if type(id) ~= "string" then
		return false
	end
	local move, rules = AttackService.moves[id], (Config.Attacks :: { [string]: Rules })[id]
	local body = Blows.bodyOf(player)
	if not move or not rules or not body or AttackService.isBusy(player) then
		return false
	end
	local now = Workspace:GetServerTimeNow()
	local ready = readyAt[player]
	if ready and now < (ready[id] or -math.huge) then
		return false
	end
	local attack: Attack = {
		id = id,
		move = move,
		rules = rules,
		character = body.character,
		start = nil,
		from = body.root.Position,
		blow = 1,
	}
	running[player] = attack
	tryBegin(player, attack, body.root, now)
	return true
end

-- Handler of the remote. Counted before the id is read: another id each time is no way around it.
function AttackService.onRequest(player: Player, id: unknown)
	if TransformationService.state(player) ~= "Transformed" then
		return
	end
	local now = Workspace:GetServerTimeNow()
	if now - (lastAsk[player] or -math.huge) < Config.Requests.AttackInterval then
		return
	end
	lastAsk[player] = now
	AttackService.request(player, id)
end

-- The player leaves. A new body is not a new player: when only the character goes, stop() is enough.
function AttackService.forget(player: Player)
	AttackService.stop(player)
	readyAt[player] = nil
	lastAsk[player] = nil
end

local function land(player: Player, attack: Attack, now: number)
	local body = Blows.bodyOf(player)
	if not body or body.character ~= attack.character or running[player] ~= attack then
		return -- stopped, perhaps by another blow of this very step
	end
	-- His own client moves his body: it cannot carry the blow to the other end of the island.
	if not ((body.root.Position - attack.from).Magnitude <= attack.rules.MaxTravel) then
		return
	end
	attack.move.strike(player, body, now, function(at: Vector3, way: Vector3, target: Model?)
		for _, listener in Blows.around(at) do
			AttackService.tell(listener, player.UserId, attack.id, at, way, target)
		end
	end)
end

type Due = { player: Player, attack: Attack, at: number }

-- Blows whose moment has come, the earliest first: of two fighters who strike each other, the faster one wins.
local function dueBlows(now: number): { Due }
	local due: { Due } = {}
	for player, attack in running do
		local start, times = attack.start, attack.move.times
		while start and times[attack.blow] and now >= start + times[attack.blow] do
			table.insert(due, { player = player, attack = attack, at = start + times[attack.blow] })
			attack.blow += 1
		end
	end
	table.sort(due, function(a: Due, b: Due): boolean
		return a.at < b.at
	end)
	return due
end

-- Every frame.
function AttackService.step(now: number)
	for _, blow in dueBlows(now) do
		local ok, problem = pcall(land, blow.player, blow.attack, now)
		if not ok then
			warn(`Attaque de {blow.player.Name} interrompue par une erreur : {problem}`)
		end
	end
	for player, attack in running do
		local body = Blows.bodyOf(player)
		if not body or body.character ~= attack.character then
			AttackService.stop(player)
		elseif not attack.start then
			tryBegin(player, attack, body.root, now)
		elseif now >= attack.start + attack.rules.Length then
			AttackService.stop(player)
		end
	end
end

return AttackService
