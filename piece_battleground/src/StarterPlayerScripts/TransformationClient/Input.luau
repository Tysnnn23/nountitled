--!strict
-- The ways to ask for the transformation (key, gamepad, touch button, inventory tool) all end in Input.request().
-- Also what the local player may do with his own character: while he is locked, ragdolled or transforming, jump and
-- tools are off and his animation stands still; everything is given back as it was afterwards. The server decides and
-- enforces: it is the one that holds the body. The default control scripts are left alone on purpose: switched off and
-- on, they forget the keys and the thumb that are still down, and the player would stand still after his release.
local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)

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

local ACTION = "TransformationRequest"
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

-- Asks the server; it alone knows if the gauge is full, and answers with a notice when it is not.
function Input.request(): boolean
	local now = os.clock()
	if now - lastPress < COOLDOWN or Input.isLocked() then
		return false
	end
	lastPress = now
	if not isMeant(now) then
		return false
	end
	local remote = Shared.Remotes:FindFirstChild(Config.Remotes.Request)
	if not remote or not remote:IsA("RemoteEvent") then
		return false
	end
	remote:FireServer("Transform")
	return true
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
	table.insert(links, player:GetAttributeChangedSignal(names.State):Connect(Input.step))
	table.insert(links, player.CharacterAdded:Connect(followBody))
	table.insert(links, RunService.PreSimulation:Connect(Input.step))
	if player.Character then
		followBody(player.Character)
	end
end

function Input.stop()
	ContextActionService:UnbindAction(ACTION)
	clear(links)
	clear(bodyLinks)
	leaveLock()
end

return Input
