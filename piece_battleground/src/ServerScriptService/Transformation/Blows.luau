--!strict
-- What every attack of a transformed fighter has in common: who may strike, whom a box touches, where the walls are, who
-- hears about it, and what a blow may do to somebody without locking him for ever. The attacks differ by their rules in
-- Config; the memory of who was held or thrown, and when, is the same for all of them and for every attacker.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local CombatState = require(script.Parent.CombatState)
local DamageService = require(script.Parent.DamageService)
local TransformationService = require(script.Parent.TransformationService)

local Blows = {}

export type Body = { character: Model, root: BasePart }
export type Enemy = { model: Model, root: BasePart, distance: number }
type Victim = {
	held: number, -- seconds for which he was held in all, since he was last left alone for FreeTime
	heldUntil: number,
	holdFrom: number, -- he cannot be held before
	throwFrom: number, -- nor thrown before
}

Blows.CONTACT = 1 -- studs from the middle of an avatar to the side of it that is hit

local rules = Config.Strike
-- One token for all the attackers. A hold can then only be made longer by somebody else, never opened by him, and
-- nothing is left to release when the attacker dies or leaves: CombatState opens it at its time.
local HOLD = "Strike"
local FIST = 4 -- studs: width of what a fist can meet on its way
local FLOOR = 0.7 -- upward part of the normal of a surface: from there on it is ground, not a wall

local victims: { [Model]: Victim } = {}

-- Who strikes ------------------------------------------------------------------------------------------------------------

function Blows.rootOf(model: Model): BasePart?
	local root = model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- The body of a player who may strike at this moment: transformed, alive, free, and not in a seat.
function Blows.bodyOf(player: Player): Body?
	local character = player.Character
	if not character or TransformationService.state(player) ~= "Transformed" or not CombatState.canAct(character) then
		return nil
	end
	local humanoid, root = character:FindFirstChildOfClass("Humanoid"), Blows.rootOf(character)
	if not humanoid or not root or humanoid.Sit or humanoid.SeatPart then
		return nil
	end
	return { character = character, root = root }
end

-- Where he faces, along the ground; nil when he looks straight up or down.
function Blows.forward(root: BasePart): Vector3?
	local look = root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	return if flat.Magnitude > 0.05 then flat.Unit else nil
end

-- Whom a blow touches ----------------------------------------------------------------------------------------------------

-- Every enemy in this box, the nearest first. The box lies flat in front of his middle; `lead` makes it longer.
function Blows.enemiesInBox(player: Player, body: Body, box: Vector3, lead: number?): { Enemy }
	local found: { Enemy } = {}
	local root, forward = body.root, Blows.forward(body.root)
	if not forward then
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
	local size = box + Vector3.zAxis * (lead or 0)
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
		local other = Blows.rootOf(model)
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
function Blows.originOf(root: BasePart, target: BasePart): Vector3
	local middle = root.Position
	local chest = middle + Vector3.yAxis * rules.Chest
	if not DamageService.clearLine(middle, target.Position) and DamageService.clearLine(middle, chest) then
		return chest
	end
	return middle
end

-- Where a blow that goes straight ahead meets a wall inside this box; nil when nothing stands there. Two rays, at the
-- middle and at the chest, then the whole fist: for what it meets beside them, a post or the edge of a wall.
function Blows.wallAhead(root: BasePart, forward: Vector3, box: Vector3): Vector3?
	local middle, reach = root.Position, forward * box.Z
	local chest = middle + Vector3.yAxis * rules.Chest
	local nearest: RaycastResult? = nil
	for _, from in if DamageService.clearLine(middle, chest) then { middle, chest } else { middle } do
		local wall = DamageService.firstWall(from, from + reach)
		if wall and wall.Normal.Y < FLOOR and (not nearest or wall.Distance < nearest.Distance) then
			nearest = wall
		end
	end
	if not nearest then
		local from = (middle + chest) / 2
		local wall = DamageService.firstWall(from, from + reach, Vector3.new(FIST, rules.Chest + 1, 0.2))
		nearest = if wall and wall.Normal.Y < FLOOR then wall else nil
	end
	return if nearest then nearest.Position else nil
end

-- The players near enough to see and hear something that happens here.
function Blows.around(at: Vector3): { Player }
	local list: { Player } = {}
	for _, player in Players:GetPlayers() do
		local root = player.Character and Blows.rootOf(player.Character)
		if root and (root.Position - at).Magnitude <= rules.HearDistance then
			table.insert(list, player)
		end
	end
	return list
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

-- A fighter in the middle of his own 9 seconds can be hurt, but he is neither held nor thrown.
function Blows.standsFirm(target: Model): boolean
	local player = Players:GetPlayerFromCharacter(target)
	return player ~= nil and TransformationService.state(player) == "Transforming"
end

-- Stops somebody in his place for Hold seconds. Who lies on the ground or still flies is hurt but not picked up. In the
-- air he hangs for a moment, then falls. Under the lock of an aura this one is only added, and the aura keeps him.
function Blows.hold(target: Model, now: number)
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

-- Sends somebody flying; he lies for `down` seconds. Somebody thrown a moment ago is not thrown again, or two attackers
-- could keep him down for ever. The lock of an aura is stronger: CombatState refuses, and its shockwave will throw him.
-- `respite`: seconds on his feet before he can be held or thrown again. Without it, FreeTime after the blow.
function Blows.throw(target: Model, velocity: Vector3, down: number, now: number, respite: number?)
	local victim = victimOf(target)
	victim.held, victim.heldUntil, victim.holdFrom = 0, now, math.max(victim.throwFrom, now + rules.FreeTime)
	CombatState.release(target, HOLD)
	if now < victim.throwFrom or not CombatState.ragdoll(target, down, velocity) then
		return
	end
	victim.throwFrom = now + (if respite then down + respite else rules.FreeTime)
	victim.holdFrom = math.max(victim.holdFrom, victim.throwFrom)
end

-- Every frame: forgets those who can be held and thrown again.
function Blows.step(now: number)
	for target, victim in victims do
		if now >= math.max(victim.heldUntil + rules.FreeTime, victim.holdFrom, victim.throwFrom) then
			victims[target] = nil
		end
	end
end

return Blows
