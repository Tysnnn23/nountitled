--!strict
-- The ways to ask for the transformation (key, gamepad, touch button, inventory tool) all end in Input.request(), those
-- to hit (click, tap, gamepad, touch button) in Input.strike(), and those of a special attack (tool chosen in the
-- inventory bar, gamepad, touch button) in Input.attack(): the player sees what he does at once, then the answer of the
-- server corrects it (see Series for the hits, Special for the attacks).
-- Also what the local player may do with his own character: while he is locked, ragdolled or transforming, jump and
-- tools are off and his animation stands still; everything is given back as it was afterwards. The server decides and
-- enforces: it is the one that holds the body. The default control scripts are left alone on purpose: switched off and
-- on, they forget the keys and the thumb that are still down, and the player would stand still after his release.
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local Dash = require(script.Parent.Dash)
local Lunge = require(script.Parent.Lunge)
local Series = require(script.Parent.Series)
local Special = require(script.Parent.Special)

local Input = {}

Input.ToolName = "Transformation"

-- Called with a short French text for the local player. Set by Hud.
Input.notify = function(_text: string) end
-- Called when an attack is asked for too soon, with the seconds left. Set by Hud.
Input.tooSoon = function(_id: string, _left: number) end

type Lock = {
	humanoid: Humanoid?,
	couldJump: boolean,
	hadBag: boolean,
	tool: Tool?,
	speeds: { [AnimationTrack]: number }, -- of the animations held still
	link: RBXScriptConnection?,
}
type Hold = { input: InputObject, isButton: boolean } -- what keeps the hits going
type Touch = { input: InputObject, at: Vector3, time: number }

local ACTION, STRIKE, ATTACK = "TransformationRequest", "TransformationStrike", "TransformationAttack"
local TAP_TIME, TAP_MOVE = 0.3, 14 -- seconds and pixels: more is a finger that turns the camera
local COOLDOWN = 0.35 -- seconds between two presses that count
local JUST_HELD = 0.6 -- a tool put away by the server this long before the lock was still in the hand
local LIMP = { -- states in which the humanoid leaves the body alone
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.PlatformStanding] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Dead] = true,
}

local names = Config.Attributes
local player = Players.LocalPlayer
local lastPress = -math.huge
local askedToEnd = -math.huge -- first of the two presses that end the transformation
local lock: Lock? = nil
local limp: Humanoid? = nil
local lastTool: Tool? = nil
local lastToolTime = -math.huge
local links: { RBXScriptConnection } = {}
local bodyLinks: { RBXScriptConnection } = {}
local series = Series.new()
local striker: Model? = nil -- the body of this series
local answered: any = nil -- StrikeStart as it was last read
local hold: Hold? = nil
local touch: Touch? = nil
local special = Special.new()
local wish: string? = nil -- an attack that waits for the blow of the running hit
local attackAnswered: any = nil -- AttackStart as it was last read

local function flag(name: string): boolean
	local character = player.Character
	return character ~= nil and character:GetAttribute(name) == true
end

local function isTransforming(): boolean
	local start = player:GetAttribute(names.Start)
	local isStale = typeof(start) == "number" -- never held by a state that the server forgot to end
		and Workspace:GetServerTimeNow() - start > Config.Transformation.Duration + 2
	return player:GetAttribute(names.State) == "Transforming" and not isStale
end

function Input.isLocked(): boolean
	return flag(names.Immobilized) or flag(names.Ragdolled) or isTransforming()
end

-- The button that starts also ends, and one press by accident would throw minutes of transformation away: nothing
-- happens just after the 9 seconds, then it takes two presses. True when the press can go to the server.
local function isMeant(now: number): boolean
	if player:GetAttribute(names.State) ~= "Transformed" then
		return true
	end
	local start = player:GetAttribute(names.Start)
	local rules = Config.Requests
	if typeof(start) == "number" and Workspace:GetServerTimeNow() - start < Config.Transformation.Duration + rules.EndGrace then
		return false
	end
	if now - askedToEnd <= rules.EndConfirm then
		askedToEnd = -math.huge
		return true
	end
	askedToEnd = now
	Input.notify("Encore une fois pour arrêter la transformation.")
	return false
end

local function send(action: string, id: string?): boolean
	local remote = Shared.Remotes:FindFirstChild(Config.Remotes.Request)
	if not remote or not remote:IsA("RemoteEvent") then
		return false
	end
	if id then
		remote:FireServer(action, id)
	else
		remote:FireServer(action)
	end
	return true
end

-- Asks the server; it alone knows if the gauge is full, and answers with a notice when it is not.
function Input.request(): boolean
	local now = os.clock()
	if now - lastPress < COOLDOWN or Input.isLocked() then
		return false
	end
	lastPress = now
	return isMeant(now) and send("Transform")
end

-- The body that may hit or attack now; the server has the same rules.
local function strikingBody(): (Humanoid?, BasePart?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") or humanoid.Health <= 0 or humanoid.Sit or humanoid.SeatPart then
		return nil, nil
	end
	if player:GetAttribute(names.State) ~= "Transformed" or Input.isLocked() then
		return nil, nil
	end
	return humanoid, root
end

-- Basic attack ------------------------------------------------------------------------------------------------------------

local function holdsTool(): boolean
	local character = player.Character
	return character ~= nil and character:FindFirstChildOfClass("Tool") ~= nil
end

-- Starts the next hit as soon as one is wanted and may start: shown, pushed forward and sent in the same instant.
local function follow(humanoid: Humanoid, root: BasePart)
	local now = Workspace:GetServerTimeNow()
	if wish or now < special.free then
		return -- a special attack runs, or comes first
	end
	local isHeld = hold ~= nil and (hold.isButton or not holdsTool())
	if series:Next(now, isHeld) then
		Lunge.start(humanoid, root, series.index)
		send("Strike")
	end
end

local function strike(isButton: boolean): boolean
	local humanoid, root = strikingBody()
	local now = Workspace:GetServerTimeNow()
	if not humanoid or not root or (not isButton and holdsTool()) then
		return false
	elseif wish or now < special.free - Config.Strike.Buffer or not series:Ask(now) then
		return false
	end
	follow(humanoid, root)
	return true
end

-- One click in the world. True when it counts: a hit starts now, or right after the one that runs. A tool in the hand
-- has its own click, and ours ends the transformation: one click never does both.
function Input.strike(): boolean
	return strike(false)
end

-- The round button, as long as this finger stays down. It is not a click: a tool in the hand does not hear it.
function Input.press(input: InputObject): boolean
	hold = { input = input, isButton = true }
	return strike(true)
end

-- The last hit of the local player, number and server time of its start; 0 when there is none.
function Input.hit(): (number, number)
	return series.index, series.start
end

-- What the server has written about the hits of this body since the last frame.
local function readAnswer(character: Model)
	local start = character:GetAttribute(names.StrikeStart)
	if start == answered then
		return
	end
	answered = start
	local index = character:GetAttribute(names.StrikeIndex)
	if typeof(start) == "number" and typeof(index) == "number" then
		series:Confirm(index, start, Workspace:GetServerTimeNow())
	else
		series:Confirm(nil, nil, Workspace:GetServerTimeNow())
	end
end

-- Special attacks ---------------------------------------------------------------------------------------------------------

local function readyTime(id: string): any
	return player:GetAttribute(names.ReadyPrefix .. id)
end

-- Seconds before an attack can be used again, 0 when it is ready.
function Input.cooldown(id: string): number
	return special:Left(id, Workspace:GetServerTimeNow(), readyTime(id))
end

-- The attack that the local player sees himself do, and the server time of its start; nil when none runs.
function Input.attacking(): (string?, number)
	return if special:Now(Workspace:GetServerTimeNow()) then special.id else nil, special.start
end

-- What runs or waits is over. keepsSpeed: see Dash.stop.
local function dropAttack(keepsSpeed: boolean)
	wish = nil
	special:Stop(Workspace:GetServerTimeNow())
	Dash.stop(keepsSpeed)
end

-- Starts the attack that is wanted, once no blow of a hit is still to come: shown, moved and sent in the same instant.
local function grant(humanoid: Humanoid, root: BasePart)
	local id, now = wish, Workspace:GetServerTimeNow()
	if not id or now < series:BlowAt() then
		return
	end
	wish = nil
	special:Begin(id, now)
	series:Cut()
	Lunge.stop()
	Dash.start(humanoid, root, Special.rules[id], now, now)
	send("Attack", id)
end

-- True when it counts: the attack starts now, or right after the blow of the hit that runs.
function Input.attack(id: string): boolean
	local humanoid, root = strikingBody()
	if not Special.rules[id] or not humanoid or not root or wish or special:Now(Workspace:GetServerTimeNow()) then
		return false
	end
	local left = Input.cooldown(id)
	if left > 0 then
		Input.tooSoon(id, left)
		return false
	end
	wish = id
	grant(humanoid, root)
	return true
end

-- The tools that are only a button: nothing to hold.
local function isOurs(tool: Instance): boolean
	if tool.Name == Input.ToolName then
		return true
	end
	for _, rules in Special.rules do
		if rules.Name == tool.Name then
			return true
		end
	end
	return false
end

-- The tool of an attack has done its work: the hand is free, and the next click is the basic attack again.
function Input.use(id: string): boolean
	local isStarted = Input.attack(id)
	task.defer(function() -- not while the engine is still putting it in the hand
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		local held = character and character:FindFirstChildOfClass("Tool")
		local rules = Special.rules[id]
		if humanoid and held and rules and held.Name == rules.Name then
			humanoid:UnequipTools()
		end
	end)
	return isStarted
end

-- The tool of an attack has come into the hand. Chosen with a number key, a click or a finger, it is wanted: the attack
-- starts. With a gamepad the shoulder buttons go through the bar one tool after the other, and each one comes into the
-- hand on the way: it waits there for its trigger, as any tool, and Config.Keys.GamepadAttack needs no tool at all.
function Input.choose(id: string): boolean
	local name = UserInputService:GetLastInputType().Name
	if name:sub(1, 7) == "Gamepad" then
		return false
	end
	return Input.use(id)
end

-- What the server has written about the attack of this body since the last frame.
local function readAttack(character: Model)
	local start = character:GetAttribute(names.AttackStart)
	if start == attackAnswered then
		return
	end
	attackAnswered = start
	local id, now = character:GetAttribute(names.AttackName), Workspace:GetServerTimeNow()
	local change: Special.Change?
	if typeof(start) == "number" and typeof(id) == "string" then
		change = special:Confirm(id, start, now)
	else
		change = special:Confirm(nil, nil, now)
	end
	if change == "Stopped" then
		Dash.stop(Input.isLocked())
	elseif change == "Moved" then
		Dash.move(special.start, now)
	elseif change == "Started" then
		local humanoid, root = strikingBody()
		local rules = special:Now(now)
		if humanoid and root and rules then
			wish = nil
			series:Cut()
			Lunge.stop()
			Dash.start(humanoid, root, rules, special.start, now)
		end
	end
end

-- Every frame, after the controls and with the player's own camera in place.
function Input.stepStrike()
	local character = player.Character
	if character ~= striker or player:GetAttribute(names.State) ~= "Transformed" then
		if series.index ~= 0 or character ~= striker then
			series = Series.new()
		end
		dropAttack(Input.isLocked())
		if character ~= striker then
			special.free = -math.huge -- a new body has nothing to finish
		end
		striker = character
		answered = if character then character:GetAttribute(names.StrikeStart) else nil
		attackAnswered = if character then character:GetAttribute(names.AttackStart) else nil
		return
	end
	if character then
		readAnswer(character)
		readAttack(character)
	end
	local humanoid, root = strikingBody()
	if humanoid and root then
		if special:Refused(Workspace:GetServerTimeNow(), player:GetNetworkPing()) then
			Dash.stop(false)
		end
		grant(humanoid, root)
		follow(humanoid, root)
	else
		series.isKept = false
		dropAttack(Input.isLocked())
	end
	local camera = Workspace.CurrentCamera
	if camera then
		Lunge.aim(camera.CFrame.LookVector)
		Dash.aim(camera.CFrame.LookVector)
	end
end

local function letGo()
	hold, touch = nil, nil
end

local function pull(input: InputObject) -- a click that may become a long one
	if not holdsTool() then
		hold = { input = input, isButton = false }
		Input.strike()
	end
end

local function onInputBegan(input: InputObject, isProcessed: boolean)
	if isProcessed then
		return
	end
	if input.UserInputType == Enum.UserInputType.Touch then
		touch = { input = input, at = input.Position, time = os.clock() }
	elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
		pull(input)
	end
end

-- Bound, not read with the other inputs: the default controls give the trigger to the tools, and the engine then calls it processed.
local function onTrigger(_: string, state: Enum.UserInputState, input: InputObject): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		pull(input)
	elseif state == Enum.UserInputState.Cancel then
		letGo()
	end
	return Enum.ContextActionResult.Pass
end

local function isSame(a: InputObject, b: InputObject): boolean
	if a.UserInputType == Enum.UserInputType.Touch then
		return a == b -- several fingers
	end
	return a.UserInputType == b.UserInputType and a.KeyCode == b.KeyCode
end

local function onInputEnded(input: InputObject)
	if hold and isSame(hold.input, input) then
		hold = nil
	end
	local finger = touch
	if finger and finger.input == input then
		touch = nil
		if os.clock() - finger.time < TAP_TIME and (input.Position - finger.at).Magnitude < TAP_MOVE then
			Input.strike()
		end
	end
end

local function onPad(_: string, state: Enum.UserInputState): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin and Special.ids[1] then
		Input.attack(Special.ids[1])
	end
	return Enum.ContextActionResult.Pass
end

-- Lock --------------------------------------------------------------------------------------------------------------------

local function bag(isOn: boolean?): boolean -- the inventory bar; reads its state, and sets it when asked
	local ok, was = pcall(StarterGui.GetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Backpack)
	if isOn ~= nil then
		pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Backpack, isOn)
	end
	return not ok or was
end

-- An anchored humanoid does not always say that it stopped: its walk would go on in place, footsteps included.
local function holdStill(character: Model, humanoid: Humanoid): { [AnimationTrack]: number }
	local root = character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") and flag(names.Immobilized) then -- a ragdoll keeps its speed
		root.AssemblyLinearVelocity = Vector3.zero
	end
	local speeds = {}
	local animator = humanoid:FindFirstChildOfClass("Animator")
	for _, track in if animator then animator:GetPlayingAnimationTracks() else {} do
		speeds[track] = track.Speed
		track:AdjustSpeed(0)
	end
	return speeds
end

local function enterLock()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local held = character and character:FindFirstChildOfClass("Tool")
	if not held and os.clock() - lastToolTime < JUST_HELD then
		held = lastTool
	end
	local new: Lock = { humanoid = humanoid, couldJump = true, hadBag = bag(false), tool = held, speeds = {}, link = nil }
	lock = new
	if not humanoid or not character then
		return
	end
	new.couldJump = humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	humanoid:UnequipTools()
	new.speeds = holdStill(character, humanoid)
	new.link = character.ChildAdded:Connect(function(child)
		if child:IsA("Tool") then
			task.defer(function()
				if lock == new and humanoid.Health > 0 then
					humanoid:UnequipTools()
				end
			end)
		end
	end)
end

local function leaveLock()
	local old = lock
	lock = nil
	if not old then
		return
	end
	if old.link then
		old.link:Disconnect()
	end
	if old.hadBag then
		bag(true)
	end
	local humanoid, tool = old.humanoid, old.tool
	if not humanoid then
		return
	end
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, old.couldJump)
	if humanoid.Parent == nil or humanoid.Parent ~= player.Character then
		return -- a body that is gone
	end
	for track, speed in old.speeds do
		if track.IsPlaying then
			track:AdjustSpeed(speed)
		end
	end
	-- What was in the hand comes back, except our own tools: they have done their work, and taking one may start an attack.
	if tool and not isOurs(tool) and humanoid.Health > 0 and tool.Parent == player:FindFirstChildOfClass("Backpack") then
		humanoid:EquipTool(tool)
	end
end

local function stepLimp()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local wanted = if humanoid and humanoid.Health > 0 and flag(names.Ragdolled) then humanoid else nil
	local old = limp
	if old and old ~= wanted then
		limp = nil
		if old.Parent and old.Health > 0 then
			old:ChangeState(Enum.HumanoidStateType.GettingUp)
		end
	end
	if wanted then
		limp = wanted
		if not LIMP[wanted:GetState()] then
			wanted:ChangeState(Enum.HumanoidStateType.Physics)
		end
	end
end

-- Compares what should be with what is: every frame, and at once when an attribute changes. Runs between the control
-- scripts and the physics, so that what they ask for while locked is taken back before it has any effect.
function Input.step()
	local humanoid = if player.Character then player.Character:FindFirstChildOfClass("Humanoid") else nil
	local isLocked = Input.isLocked()
	if lock and (not isLocked or lock.humanoid ~= humanoid) then
		leaveLock() -- a new body is locked again below if it has to be
	end
	if isLocked and not lock then
		enterLock()
	end
	if isLocked and humanoid then
		humanoid:Move(Vector3.zero)
		humanoid.Jump = false
	end
	if isLocked then
		dropAttack(true)
	end
	stepLimp()
end

local function beforePhysics(dt: number)
	Input.step()
	if Input.isLocked() then
		Lunge.stop()
	end
	Lunge.step(dt)
	Dash.step(dt, Workspace:GetServerTimeNow())
end

-- Connections ---------------------------------------------------------------------------------------------------------------

local function clear(list: { RBXScriptConnection })
	for _, link in list do
		link:Disconnect()
	end
	table.clear(list)
end

local function followBody(character: Model)
	clear(bodyLinks)
	for _, name in { names.Immobilized, names.Ragdolled } do
		table.insert(bodyLinks, character:GetAttributeChangedSignal(name):Connect(Input.step))
	end
	table.insert(bodyLinks, character.ChildRemoved:Connect(function(child)
		if child:IsA("Tool") and not lock then
			lastTool, lastToolTime = child, os.clock()
		end
	end))
	Input.step()
end

local function onAction(_: string, state: Enum.UserInputState): Enum.ContextActionResult
	if state == Enum.UserInputState.Begin then
		Input.request()
	end
	return Enum.ContextActionResult.Pass
end

function Input.start()
	ContextActionService:BindAction(ACTION, onAction, false, Config.Keys.Transform, Config.Keys.GamepadTransform)
	ContextActionService:BindAction(STRIKE, onTrigger, false, Config.Keys.GamepadStrike)
	ContextActionService:BindAction(ATTACK, onPad, false, Config.Keys.GamepadAttack)
	table.insert(links, player:GetAttributeChangedSignal(names.State):Connect(Input.step))
	table.insert(links, player.CharacterAdded:Connect(followBody))
	table.insert(links, RunService.PreSimulation:Connect(beforePhysics))
	table.insert(links, UserInputService.InputBegan:Connect(onInputBegan))
	table.insert(links, UserInputService.InputEnded:Connect(onInputEnded))
	table.insert(links, UserInputService.WindowFocusReleased:Connect(letGo))
	RunService:BindToRenderStep(STRIKE, Enum.RenderPriority.Input.Value + 1, Input.stepStrike)
	if player.Character then
		followBody(player.Character)
	end
end

function Input.stop()
	ContextActionService:UnbindAction(ACTION)
	ContextActionService:UnbindAction(STRIKE)
	ContextActionService:UnbindAction(ATTACK)
	RunService:UnbindFromRenderStep(STRIKE)
	letGo()
	Lunge.stop()
	dropAttack(true)
	clear(links)
	clear(bodyLinks)
	leaveLock()
end

return Input
