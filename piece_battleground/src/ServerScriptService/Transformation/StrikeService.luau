--!strict
-- The basic attack of a transformed fighter: four hits that follow each other while he keeps clicking. A client only
-- says "click"; who may strike, when each hit starts, whom it touches and what it does are decided here, from the
-- server clock and the server positions.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local CombatState = require(script.Parent.CombatState)
local DamageService = require(script.Parent.DamageService)
local TransformationService = require(script.Parent.TransformationService)

local StrikeService = {}

local rules = Config.Strike
local names = Config.Attributes
local KIND = "Strike"
-- One token for all the attackers. A hold can then only be made longer by somebody else, never opened by him, and
-- nothing is left to release when the attacker dies or leaves: CombatState opens it at its time.
local HOLD = "Strike"
local LATE = 0.1 -- seconds: a kept click that starts later than this after its moment (server freeze) starts now
local CONTACT = 1 -- studs from the middle of an avatar to the side of it that is hit

type Body = { character: Model, root: BasePart }
type Series = {
	character: Model,
	index: number, -- the last hit that was started; 0 when the next one is the first again
	blowAt: number?, -- server time at which it strikes; nil once it has, or when it was interrupted
	readyAt: number, -- when the next hit may start
	isKept: boolean, -- a click is waiting for that moment
}
type Victim = {
	held: number, -- seconds for which he was held in all, since he was last left alone for FreeTime
	heldUntil: number,
	holdFrom: number, -- he cannot be held before
	throwFrom: number, -- nor thrown before
}
type Enemy = { model: Model, root: BasePart, distance: number }

local running: { [Player]: Series } = {}
local victims: { [Model]: Victim } = {}
local lastClick: { [Player]: number } = {}

-- Tells one player that a blow landed. Set by Main.
StrikeService.tell = function(_to: Player, _attackerId: number, _index: number, _at: Vector3, _target: Model) end

local function rootOf(model: Model): BasePart?
	local root = model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- The body of a player who may strike at this moment: transformed, alive, free, and not in a seat.
local function strikingBody(player: Player): Body?
	local character = player.Character
	if not character or TransformationService.state(player) ~= "Transformed" or not CombatState.canAct(character) then
		return nil
	end
	local humanoid, root = character:FindFirstChildOfClass("Humanoid"), rootOf(character)
	if not humanoid or not root or humanoid.Sit or humanoid.SeatPart then
		return nil
	end
	return { character = character, root = root }
end

-- What a blow does ------------------------------------------------------------------------------------------------------

local function victimOf(target: Model): Victim
	local victim = victims[target]
	if not victim then
		victim = { held = 0, heldUntil = -math.huge, holdFrom = -math.huge, throwFrom = -math.huge }
		victims[target] = victim
	end
	return victim
end

-- Hits 1 to 3. Somebody who lies on the ground or still flies is hurt but not picked up. In the air he hangs for a
-- moment, then falls. Under the lock of an aura this one is only added, and the aura keeps him.
local function hold(target: Model, now: number)
	local victim = victimOf(target)
	if now < victim.holdFrom or CombatState.isRagdolled(target) then
		return
	end
	if now - victim.heldUntil >= rules.FreeTime then
		victim.held = 0
	end
	local from = math.max(now, victim.heldUntil)
	local until_ = math.min(now + rules.Hold, from + rules.MaxHold - victim.held)
	if not CombatState.immobilize(target, HOLD, until_ - now) then
		return
	end
	victim.held += until_ - from
	victim.heldUntil = until_
	if victim.held >= rules.MaxHold - 1e-6 then
		victim.held = 0
		victim.holdFrom = until_ + rules.FreeTime
	end
end

-- The last hit. Somebody thrown a moment ago is not thrown again, or two attackers could keep him down for ever. The lock
-- of an aura is stronger: CombatState refuses, and its shockwave will throw him.
local function throw(target: Model, outward: Vector3, hit: { Throw: number?, Lift: number?, RagdollTime: number? }, now: number)
	local victim = victimOf(target)
	victim.held, victim.heldUntil, victim.holdFrom = 0, now, now + rules.FreeTime
	CombatState.release(target, HOLD)
	if now < victim.throwFrom then
		return
	end
	local velocity = outward * (hit.Throw or 0) + Vector3.yAxis * (hit.Lift or 0)
	if CombatState.ragdoll(target, hit.RagdollTime or 0, velocity) then
		victim.throwFrom = now + rules.FreeTime
	end
end

local function isTransforming(target: Model): boolean
	local player = Players:GetPlayerFromCharacter(target)
	return player ~= nil and TransformationService.state(player) == "Transforming"
end

local function tellAround(attacker: Player, index: number, at: Vector3, target: Model)
	for _, player in Players:GetPlayers() do
		local root = player.Character and rootOf(player.Character)
		if root and (root.Position - at).Magnitude <= rules.HearDistance then
			StrikeService.tell(player, attacker.UserId, index, at, target)
		end
	end
end

-- Whom a blow touches ----------------------------------------------------------------------------------------------------

-- Every enemy in the box of this hit, the nearest first. The box lies flat in front of his middle, and grows forward with
-- his speed: on his own screen he is already a little further than here.
local function enemiesInBox(player: Player, body: Body, box: Vector3): { Enemy }
	local found: { Enemy } = {}
	local root, look = body.root, body.root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if not (flat.Magnitude > 0.05) then
		return found
	end
	local waiting: { [Instance]: boolean } = {} -- enemies not found yet: one blow each, whatever the number of parts
	local models: { Instance } = {}
	local function add(model: Model)
		if model ~= body.character and DamageService.canHit(player, model) then
			waiting[model] = true
			table.insert(models, model)
		end
	end
	for _, other in Players:GetPlayers() do
		if other.Character then
			add(other.Character)
		end
	end
	for _, model in CollectionService:GetTagged(Config.Aura.TargetTag) do
		if model:IsA("Model") then
			add(model)
		end
	end
	if #models == 0 then
		return found
	end
	local forward = flat.Unit
	local speed = root.AssemblyLinearVelocity:Dot(forward) -- comes from his client: any number, or none
	local lead = if speed > 0 then math.min(speed * rules.Lead, rules.MaxLead) else 0
	local size = box + Vector3.zAxis * lead
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = models
	local frame = CFrame.lookAlong(root.Position + forward * (size.Z / 2), forward)
	for _, part in Workspace:GetPartBoundsInBox(frame, size, params) do
		local model = part.Parent -- only the body itself: a hat, wings or a sword do not make it larger
		if not model or not waiting[model] or not model:IsA("Model") then
			continue
		end
		waiting[model] = nil
		local other = rootOf(model)
		if other then
			table.insert(found, { model = model, root = other, distance = (other.Position - root.Position).Magnitude })
		end
	end
	table.sort(found, function(a: Enemy, b: Enemy): boolean
		return a.distance < b.distance
	end)
	return found
end

-- Where the blow comes from, for the walls: his middle, or his chest when that passes over what is in the way.
local function originOf(root: BasePart, target: BasePart): Vector3
	local middle = root.Position
	local chest = middle + Vector3.yAxis * rules.Chest
	if not DamageService.clearLine(middle, target.Position) and DamageService.clearLine(middle, chest) then
		return chest
	end
	return middle
end

local function land(player: Player, series: Series, now: number)
	local body, hit = strikingBody(player), rules.Hits[series.index]
	if not body or body.character ~= series.character then -- stopped, perhaps by another blow of this very step
		return
	end
	local count = 0
	for _, enemy in enemiesInBox(player, body, hit.Box) do
		if count >= rules.MaxTargets then
			return
		end
		local wasDealt = DamageService.deal({
			attacker = player,
			target = enemy.model,
			amount = hit.Damage,
			kind = KIND,
			from = originOf(body.root, enemy.root),
		})
		if not wasDealt then
			continue
		end
		count += 1
		local away = enemy.root.Position - body.root.Position
		local flat = Vector3.new(away.X, 0, away.Z)
		local outward = if flat.Magnitude > 0.1 then flat.Unit else body.root.CFrame.LookVector
		local at = enemy.root.Position - outward * CONTACT
		-- A fighter in the middle of his own 9 seconds can be hurt, but he stands firm.
		if not isTransforming(enemy.model) then
			if hit.Throw then
				throw(enemy.model, outward, hit, now)
			else
				hold(enemy.model, now)
			end
		end
		tellAround(player, series.index, at, enemy.model)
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
	local body = strikingBody(player)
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
		local body = strikingBody(player)
		if not body or body.character ~= series.character then
			interrupt(series)
		end
		if series.isKept and now >= series.readyAt then
			begin(series, math.max(series.readyAt, now - LATE))
		elseif now > series.readyAt + rules.Window then
			close(player)
		end
	end
	for target, victim in victims do
		if now >= math.max(victim.heldUntil + rules.FreeTime, victim.holdFrom, victim.throwFrom) then
			victims[target] = nil
		end
	end
end

return StrikeService
