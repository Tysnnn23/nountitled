--!strict
-- Who is transformed: Normal -> Transforming (9 s) -> Transformed -> Normal. Everything is decided here, from the server
-- clock and the server positions. A session has one exit, close(), which gives back whatever it changed.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local folder = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(folder.Config)
local GaugeMath = require(folder.GaugeMath)
local Timeline = require(folder.Timeline)
local CombatState = require(script.Parent.CombatState)
local DamageService = require(script.Parent.DamageService)
local GaugeService = require(script.Parent.GaugeService)

local TransformationService = {}

export type State = "Normal" | "Transforming" | "Transformed"
type Session = {
	player: Player,
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	center: Vector3, -- where he transforms, fixed: the middle of the circle
	state: State,
	start: number, -- server time
	nextScan: number, -- seconds since the start
	caught: { [Model]: boolean }, -- every enemy hurt by this aura; true while it still waits for the shockwave
	drainedAt: number, -- server time up to which the gauge has been used
}

local sessions: { [Player]: Session } = {} -- the session itself is the token of its locks
local lastRequest: { [Player]: number } = {}

-- Sends a short French text to one player. Set by Main.
TransformationService.notify = function(_player: Player, _text: string) end
-- Called after each change of state, whatever the reason. Set by Main.
TransformationService.changed = function(_player: Player, _state: State) end

local function publish(player: Player, state: State, start: number?)
	if start then
		player:SetAttribute(Config.Attributes.Start, start)
	end
	player:SetAttribute(Config.Attributes.State, state)
	if state == "Normal" then
		player:SetAttribute(Config.Attributes.Start, nil)
	end
	TransformationService.changed(player, state)
end

-- Aura ---------------------------------------------------------------------------------------------------------------

local function rootOf(model: Model): BasePart?
	local root = model:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- An enemy in the circle is hurt once and held until the shockwave. The hold is taken again when another shockwave threw
-- him in the meantime; while he is still flying from it, he is only marked.
local function catch(session: Session, target: Model)
	local waiting = session.caught[target]
	if waiting == false or CombatState.isHeldBy(target, session) or not DamageService.canHit(session.player, target) then
		return
	end
	local root = rootOf(target)
	if not root or (root.Position - session.center).Magnitude > Config.Aura.Radius then
		return
	end
	if not CombatState.isRagdolled(target) and not CombatState.immobilize(target, session, Config.Aura.MaxLock) then
		return
	end
	session.caught[target] = true
	if waiting == nil then
		DamageService.deal({
			attacker = session.player,
			target = target,
			amount = Config.Aura.Damage,
			kind = "Aura",
		})
	end
end

local function scan(session: Session)
	for _, player in Players:GetPlayers() do
		if player ~= session.player and player.Character then
			catch(session, player.Character)
		end
	end
	for _, model in CollectionService:GetTagged(Config.Aura.TargetTag) do
		if model:IsA("Model") and model ~= session.character then
			catch(session, model)
		end
	end
end

local function isTransforming(character: Model): boolean
	local player = Players:GetPlayerFromCharacter(character)
	local session = player and sessions[player]
	return session ~= nil and session.state == "Transforming"
end

-- The shockwave has travelled `reach` studs: whoever it has passed is thrown outward, even out of the hold of another
-- aura, which takes him again where he stands up. Only a fighter in the middle of his own 9 seconds stands firm.
local function shock(session: Session, reach: number)
	for target, waiting in session.caught do
		local root = rootOf(target)
		if not waiting or not root then
			continue
		end
		local away = root.Position - session.center
		if away.Magnitude > reach then
			continue
		end
		session.caught[target] = false
		CombatState.release(target, session)
		if isTransforming(target) then
			continue
		end
		CombatState.free(target)
		local flat = Vector3.new(away.X, 0, away.Z)
		local outward = if flat.Magnitude > 0.1 then flat.Unit else session.root.CFrame.LookVector
		CombatState.ragdoll(
			target,
			Config.Aura.RagdollTime,
			outward * Config.Aura.Knockback + Vector3.yAxis * Config.Aura.Lift
		)
	end
end

-- Session ------------------------------------------------------------------------------------------------------------

-- The only exit, at any moment and for any reason. Enemies still held are freed at once, without knockback. A
-- transformation that used less than MinUse seconds of the gauge pays the difference: the aura is never free.
local function close(session: Session)
	local player = session.player
	if sessions[player] ~= session then
		return
	end
	sessions[player] = nil
	for target in session.caught do
		CombatState.release(target, session)
	end
	CombatState.release(session.character, session)
	local used = math.max(session.drainedAt - session.start - Config.Transformation.Duration, 0)
	GaugeService.drain(player, Config.Transformation.MinUse - used)
	publish(player, "Normal")
end

local function isValid(session: Session): boolean
	if session.player.Character ~= session.character or not session.root:IsDescendantOf(Workspace) then
		return false
	end
	return session.humanoid.Health > 0 or not Config.Transformation.CancelOnDeath
end

local function stepTransforming(session: Session, now: number)
	local t = now - session.start
	local isOver = t >= Config.Transformation.Duration
	if t >= session.nextScan or isOver then
		session.nextScan = t + Config.Aura.ScanEvery
		scan(session) -- also behind the shockwave: who walks in then is caught and thrown in the same step
	end
	if t > Timeline.SHOCK then
		shock(session, Timeline.shock(t) * Config.Aura.Radius)
	end
	if not isOver then
		return
	end
	-- Left over: thrown out of the circle by another shockwave, or moved by another script.
	for target in session.caught do
		CombatState.release(target, session)
	end
	table.clear(session.caught)
	CombatState.release(session.character, session)
	session.state = "Transformed"
	session.drainedAt = session.start + Config.Transformation.Duration
	publish(session.player, "Transformed")
end

local function stepTransformed(session: Session, now: number)
	local dt = now - session.drainedAt
	session.drainedAt = now
	if GaugeService.drain(session.player, dt) <= 0 then
		close(session)
		TransformationService.notify(session.player, "Jauge vide : la transformation prend fin.")
	end
end

local function stepSession(session: Session, now: number)
	if not isValid(session) then
		close(session)
		return
	end
	if session.state == "Transforming" then
		stepTransforming(session, now)
	end
	if session.state == "Transformed" then
		stepTransformed(session, now)
	end
end

type Body = { character: Model, humanoid: Humanoid, root: BasePart }

-- The body of a player who may transform now; otherwise nil and the reason in French.
local function examine(player: Player): (Body?, string)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and rootOf(character)
	if not character or not humanoid or not root or not character:IsDescendantOf(Workspace) then
		return nil, "Ton personnage n'est pas prêt."
	end
	if humanoid.Health <= 0 then
		return nil, "Impossible : tu es K.O."
	end
	if CombatState.isImmobilized(character) then
		return nil, "Impossible : tu es immobilisé."
	end
	if CombatState.isRagdolled(character) then
		return nil, "Impossible : tu es au sol."
	end
	local gauge = GaugeService.get(player)
	if not GaugeMath.canTransform(gauge) then
		local percent = math.floor(gauge / Config.Gauge.NeededToTransform * 100)
		return nil, `La jauge n'est pas pleine ({percent} %).`
	end
	return { character = character, humanoid = humanoid, root = root }, ""
end

local function begin(player: Player): boolean
	local body, refusal = examine(player)
	if not body then
		TransformationService.notify(player, refusal)
		return false
	end
	if not CombatState.land(body.character, Config.Transformation.LandReach) then
		TransformationService.notify(player, "Impossible en plein vol : pose-toi d'abord.")
		return false
	end
	local now = Workspace:GetServerTimeNow()
	local session: Session = {
		player = player,
		character = body.character,
		humanoid = body.humanoid,
		root = body.root,
		center = body.root.Position,
		state = "Transforming",
		start = now,
		nextScan = 0,
		caught = {},
		drainedAt = now,
	}
	sessions[player] = session
	-- The same lock as the enemies, so that two transformations close to each other cannot mix up the saved values.
	CombatState.immobilize(body.character, session, Config.Transformation.Duration + 1)
	publish(player, "Transforming", now)
	return true
end

-- The player asks: start when Normal, end early when Transformed. Returns true when something changed.
function TransformationService.request(player: Player): boolean
	local session = sessions[player]
	if not session then
		return begin(player)
	end
	if session.state == "Transforming" then
		TransformationService.notify(player, "Transformation déjà en cours.")
		return false
	end
	close(session)
	return true
end

-- The server ends a transformation at any moment. `reason`: short French text for the player, nil to stay silent.
function TransformationService.cancel(player: Player, reason: string?): boolean
	local session = sessions[player]
	if not session then
		return false
	end
	close(session)
	if reason then
		TransformationService.notify(player, reason)
	end
	return true
end

function TransformationService.state(player: Player): State
	local session = sessions[player]
	return if session then session.state else "Normal"
end

-- Handler of the remote. Nothing that comes from the client is trusted: one known word, and not too often.
function TransformationService.onRequest(player: Player, action: unknown)
	local now = Workspace:GetServerTimeNow()
	local last = lastRequest[player]
	if not last or now - last < Config.Requests.MinInterval then
		return
	end
	lastRequest[player] = now
	if action == "Transform" then
		TransformationService.request(player)
	end
end

function TransformationService.track(player: Player)
	if lastRequest[player] then
		return
	end
	lastRequest[player] = -math.huge
	publish(player, "Normal")
end

function TransformationService.forget(player: Player)
	TransformationService.cancel(player)
	lastRequest[player] = nil
end

-- Every frame.
function TransformationService.step(now: number)
	for _, session in sessions do
		local ok, problem = pcall(stepSession, session, now)
		if not ok then
			warn(`Transformation de {session.player.Name} interrompue par une erreur : {problem}`)
			close(session)
		end
	end
end

return TransformationService
