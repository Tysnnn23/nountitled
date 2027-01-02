--!strict
-- The ways to ask for the transformation (key, gamepad, touch button, inventory tool) all end in Input.request(), those
-- to hit (click, tap, gamepad, touch button) in Input.strike(): the player sees his own hit at once, and only the
-- answer of the server can correct the number of the next one (see Series).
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
local Lunge = require(script.Parent.Lunge)
local Series = require(script.Parent.Series)

local Input = {}

Input.ToolName = "Transformation"

-- Called with a short French text for the local player. Set by Hud.
Input.notify = function(_text: string) end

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

local ACTION, STRIKE = "TransformationRequest", "TransformationStrike"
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

local function send(action: string): boolean
	local remote = Shared.Remotes:FindFirstChild(Config.Remotes.Request)
	if not remote or not remote:IsA("RemoteEvent") then
		return false
	end
	remote:FireServer(action)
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

-- Basic attack ------------------------------------------------------------------------------------------------------------

-- The body that may hit now; the server has the same rules.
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

local function holdsTool(): boolean
	local character = player.Character
	return character ~= nil and character:FindFirstChildOfClass("Tool") ~= nil
end

-- Starts the next hit as soon as one is wanted and may start: shown, pushed forward and sent in the same instant.
local function follow(humanoid: Humanoid, root: BasePart)
	local isHeld = hold ~= nil and (hold.isButton or not holdsTool())
	if series:Next(Workspace:GetServerTimeNow(), isHeld) then
		Lunge.start(humanoid, root, series.index)
		send("Strike")
	end
end

local function strike(isButton: boolean): boolean
	local humanoid, root = strikingBody()
	if not humanoid or not root or (not isButton and holdsTool()) or not series:Ask(Workspace:GetServerTimeNow()) then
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

-- Every frame, after the controls and with the player's own camera in place.
function Input.stepStrike()
	local character = player.Character
	if character ~= striker or player:GetAttribute(names.State) ~= "Transformed" then
		if series.index ~= 0 or character ~= striker then
			series = Series.new()
		end
		striker = character
		answered = if character then character:GetAttribute(names.StrikeStart) else nil
		return
	end
	if character then
		readAnswer(character)
	end
	local humanoid, root = strikingBody()
	if humanoid and root then
		follow(humanoid, root)
	else
		series.isKept = false
	end
	local camera = Workspace.CurrentCamera
	if camera then
		Lunge.aim(camera.CFrame.LookVector)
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
	-- What was in the hand comes back, except our own tool: it has done its work.
	if tool and tool.Name ~= Input.ToolName and humanoid.Health > 0 and tool.Parent == player:FindFirstChildOfClass("Backpack") then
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
	stepLimp()
end

local function beforePhysics(dt: number)
	Input.step()
	if Input.isLocked() then
		Lunge.stop()
	end
	Lunge.step(dt)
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
	RunService:UnbindFromRenderStep(STRIKE)
	letGo()
	Lunge.stop()
	clear(links)
	clear(bodyLinks)
	leaveLock()
end

return Input
