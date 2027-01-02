--!strict
-- Looks at the replicated state of every player each frame and keeps one View for each of those who are not normal.
-- Nothing is listened to: a character that arrives late, streams in or out, dies, respawns or leaves is just a
-- different answer to "who should be shown now", so no order of events can leave something behind.
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local Timeline = require(Shared.Timeline)

local CameraRig = require(script.Parent.CameraRig)
local Input = require(script.Parent.Input)
local Sounds = require(script.Parent.Sounds)
local Special = require(script.Parent.Special)
local View = require(script.Parent.View)

local Controller = {}

local UNDO, STEP = "TransformationCameraUndo", "TransformationStep"
local LAST = #Config.Strike.Hits
local TOUCH = 0.5 -- the toes touch the ground for an instant: half of the strongest bump
local SAME_BLOW = 0.1 -- seconds: one blow that lands on several enemies is heard once
local names = Config.Attributes
local player = Players.LocalPlayer
local settings = UserSettings():GetService("UserGameSettings") :: UserGameSettings

type Watched = { view: View.View, landed: number? }
local shown: { [Player]: Watched } = {}
local camera = CameraRig.new(player)
local stock: Sound? = nil
local links: { RBXScriptConnection } = {}
local heard: { [number]: number } = {} -- user id of the attacker -> when his last blow was heard

local function quality(): number -- 1 low, 2 medium, 3 high; same rule as the island ambience
	local forced = player:GetAttribute("VfxQ")
	if typeof(forced) == "number" then
		return math.clamp(math.floor(forced), 1, 3)
	end
	local saved = settings.SavedQualityLevel.Value -- 0 is Automatic: the real level is hidden from scripts
	if saved == 0 then
		return if UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then 1 else 3
	end
	return if saved <= 3 then 1 elseif saved <= 7 then 2 else 3
end

-- The body that a transformed player has in the world right now, if any.
local function subjectOf(who: Player): View.Subject?
	local state = who:GetAttribute(names.State)
	if state ~= "Transforming" and state ~= "Transformed" then
		return nil
	end
	local character = who.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not character or not humanoid or not root or not root:IsA("BasePart") or not root:IsDescendantOf(Workspace) then
		return nil
	end
	local stamp = who:GetAttribute(names.Start)
	local start = if typeof(stamp) == "number" then stamp else -math.huge
	if start == -math.huge and state == "Transforming" then
		return nil -- its start is still on its way
	end
	return { player = who, character = character, humanoid = humanoid, root = root, start = start, isLocal = who == player }
end

local function drop(who: Player)
	local watched = shown[who]
	shown[who] = nil
	if watched then
		watched.view:Destroy()
	end
end

local function follow(who: Player, now: number)
	local watched = shown[who]
	local subject = subjectOf(who)
	if watched then
		local view = watched.view
		local old = view.subject
		if view.isOver then
			drop(who)
		elseif who.Character ~= old.character or not old.root:IsDescendantOf(Workspace) then
			drop(who) -- respawned, or streamed out
		elseif not subject then
			view:Revert()
		elseif view.revert or subject.start ~= old.start then
			drop(who) -- a new transformation
		end
	end
	if subject and not shown[who] then
		shown[who] = { view = View.new(subject, quality(), now - subject.start), landed = nil }
	end
end

-- The local player sees the hits that he asks for, before the server answers; the others are read from their character.
local function followHit(view: View.View)
	local index: any, start: any
	if view.subject.isLocal then
		index, start = Input.hit()
	else
		local character = view.subject.character
		index, start = character:GetAttribute(names.StrikeIndex), character:GetAttribute(names.StrikeStart)
	end
	if typeof(index) == "number" and typeof(start) == "number" then
		view:Hit(index, start)
	end
end

-- The same for the special attacks, except that they can also stop.
local function followAttack(view: View.View)
	local id: any, start: any
	if view.subject.isLocal then
		id, start = Input.attacking()
	else
		local character = view.subject.character
		id, start = character:GetAttribute(names.AttackName), character:GetAttribute(names.AttackStart)
	end
	if typeof(id) == "string" and typeof(start) == "number" then
		view:Attack(id, start)
	else
		view:Attack(nil, 0)
	end
end

local function isNews(attackerId: number): boolean -- one blow on several enemies is heard once
	local now = os.clock()
	if now - (heard[attackerId] or -math.huge) <= SAME_BLOW then
		return false
	end
	heard[attackerId] = now
	return true
end

-- The server says that a blow has really hurt somebody.
local function onImpact(attackerId: unknown, index: unknown, at: unknown, target: unknown)
	if typeof(attackerId) ~= "number" or typeof(index) ~= "number" or typeof(at) ~= "Vector3" then
		return
	end
	for who, watched in shown do
		if who.UserId == attackerId then
			watched.view:Impact(at, index)
		end
	end
	if isNews(attackerId) then
		View.attempt("son", Sounds.impact, at, index)
	end
	if attackerId == player.UserId or (target ~= nil and target == player.Character) then
		camera:Kick(if index == LAST then Config.Look.LastHitKick else Config.Look.HitKick)
	end
end

-- The blow of a special attack has touched an enemy, or a wall when there is no target.
-- isStruck: an enemy, even when his body arrives here as nil: not loaded so far away, or already removed.
local function onAttackImpact(attackerId: unknown, id: unknown, at: unknown, way: unknown, target: unknown, isStruck: unknown)
	if typeof(attackerId) ~= "number" or typeof(id) ~= "string" or typeof(at) ~= "Vector3" or typeof(way) ~= "Vector3" then
		return
	end
	local rules, isHit = Special.rules[id], target ~= nil or isStruck == true
	if not rules then
		return
	end
	for who, watched in shown do
		if who.UserId == attackerId then
			watched.view:AttackImpact(id, at, way, isHit)
		end
	end
	if isNews(attackerId) then
		View.attempt("son", Sounds.attackImpact, at, id, isHit)
	end
	if isHit and (attackerId == player.UserId or target == player.Character) then
		camera:Kick(rules.HitKick)
	end
end

local function followAll(now: number)
	local present = {}
	for _, who in Players:GetPlayers() do
		present[who] = true
		follow(who, now)
	end
	for who in shown do
		if not present[who] then
			drop(who)
		end
	end
end

-- Landings during the 9 seconds: felt by their owner, and a little by the players close to him. Once transformed he
-- touches the ground for ever, and the camera stays still.
local function feelLanding(watched: Watched, power: number)
	local rig = watched.view.rig
	local landed = if rig then rig.landed else nil
	local before = watched.landed
	if before and landed and landed > before and power > 0.02 then
		camera:Kick(power)
	end
	watched.landed = landed
end

-- What the camera has to know of the attack that the local player makes.
local function ownAttack(now: number): CameraRig.Attack?
	local id, start = Input.attacking()
	local rules = if id then Special.rules[id] else nil
	return if rules then { age = now - start, launch = rules.Launch, look = rules.Camera } else nil
end

local function step(dt: number)
	local now = Workspace:GetServerTimeNow()
	followAll(now)
	local eye = if Workspace.CurrentCamera then Workspace.CurrentCamera.CFrame.Position else Vector3.zero
	local zoom = camera:Distance()
	local due: { [Player]: number } = {}
	local felt = 0
	for who, watched in shown do
		local view = watched.view
		local t = now - view.subject.start
		local wait = view:Due(dt, eye)
		if wait then
			due[who] = wait
			followHit(view)
			followAttack(view)
			view:UpdateBody(t, wait, zoom)
		end
		if t < Timeline.DURATION and not view.revert then
			local isLocal = view.subject.isLocal
			local share = if isLocal then 1 else CameraRig.falloff((view.subject.root.Position - eye).Magnitude)
			feelLanding(watched, if t < Timeline.SHOCK then share * TOUCH else 0) -- the last one dies out before the hand-back
			if not isLocal then
				felt = math.max(felt, share * CameraRig.tremor(t))
			end
		end
	end

	local own: Watched? = shown[player]
	local view = if own then own.view else nil
	if view and not view.revert and not view.isOver then
		local subject = view.subject
		local t = now - subject.start
		camera:Update(dt, { root = subject.root, humanoid = subject.humanoid, t = t }, if view.rig then subject.humanoid else nil, t, felt, ownAttack(now))
	else
		camera:Update(dt, nil, nil, 0, felt, nil)
	end

	for who, wait in due do
		local last = shown[who].view
		if not last.isOver then
			last:UpdateFx(now - last.subject.start, wait)
		end
	end
end

-- Meshes, pictures and sound in memory before the first transformation, so that nothing pops in or starts late.
local function preload()
	local wanted: { Instance } = {}
	stock = Sounds.stock()
	if stock then
		table.insert(wanted, stock)
	end
	for _, name in { Config.FighterName, Config.FxAssetsName } do
		local item = Shared:WaitForChild(name, 20)
		if item then
			table.insert(wanted, item)
		end
	end
	if #wanted > 0 then
		ContentProvider:PreloadAsync(wanted)
	end
end

function Controller.start()
	RunService:BindToRenderStep(UNDO, Enum.RenderPriority.Input.Value - 1, function()
		camera:Undo()
	end)
	table.insert(links, RunService.PreSimulation:Connect(function()
		camera:Show(false)
	end))
	table.insert(links, RunService.PostSimulation:Connect(function()
		camera:Show(true)
	end))
	RunService:BindToRenderStep(STEP, Enum.RenderPriority.Camera.Value + 1, step)
	for name, callback in { [Config.Remotes.Impact] = onImpact, [Config.Remotes.AttackImpact] = onAttackImpact } do
		task.spawn(function()
			local remote = Shared:WaitForChild("Remotes"):WaitForChild(name)
			if remote:IsA("RemoteEvent") then
				table.insert(links, remote.OnClientEvent:Connect(callback))
			end
		end)
	end
	task.spawn(preload)
end

-- Removes every trace: for tests and for a script that would be stopped.
function Controller.stop()
	RunService:UnbindFromRenderStep(UNDO)
	RunService:UnbindFromRenderStep(STEP)
	for _, link in links do
		link:Disconnect()
	end
	table.clear(links)
	table.clear(heard)
	for who in shown do
		drop(who)
	end
	if stock then
		stock:Destroy()
	end
	camera:Destroy()
end

return Controller
