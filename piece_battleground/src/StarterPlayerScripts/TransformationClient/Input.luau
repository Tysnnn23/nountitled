--!strict
-- The ways to ask for the transformation (key, gamepad, touch button, inventory tool) all end in Input.request().
-- Also what the local player may do with his own character: while he is locked, ragdolled or transforming, moves, jump
-- and tools are off; everything is given back as it was afterwards. The server decides and enforces; this side makes it
-- immediate and keeps the controls from fighting it.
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

type Lock = { humanoid: Humanoid?, couldJump: boolean, hadBag: boolean, tool: Tool?, link: RBXScriptConnection? }
type Controls = { Enable: (Controls) -> (), Disable: (Controls) -> () }

local ACTION, SINK = "TransformationRequest", "TransformationLock"
local COOLDOWN = 0.6 -- seconds between two requests of this client
local JUST_HELD = 0.6 -- a tool put away by the server this long before the lock was still in the hand
local SINK_PRIORITY = Enum.ContextActionPriority.High.Value + 100
local MOVES: { any } = { -- PlayerActions are accepted like keys
	Enum.PlayerActions.CharacterForward,
	Enum.PlayerActions.CharacterBackward,
	Enum.PlayerActions.CharacterLeft,
	Enum.PlayerActions.CharacterRight,
	Enum.PlayerActions.CharacterJump,
}
local LIMP = { -- states in which the humanoid leaves the body alone
	[Enum.HumanoidStateType.Physics] = true,
	[Enum.HumanoidStateType.PlatformStanding] = true,
	[Enum.HumanoidStateType.Ragdoll] = true,
	[Enum.HumanoidStateType.Dead] = true,
}

local names = Config.Attributes
local player = Players.LocalPlayer
local lastRequest = -math.huge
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

-- Asks the server; it alone knows if the gauge is full, and answers with a notice when it is not.
function Input.request(): boolean
	local now = os.clock()
	if now - lastRequest < COOLDOWN or Input.isLocked() then
		return false
	end
	lastRequest = now
	local remote = Shared.Remotes:FindFirstChild(Config.Remotes.Request)
	if not remote or not remote:IsA("RemoteEvent") then
		return false
	end
	remote:FireServer("Transform")
	return true
end

-- Lock --------------------------------------------------------------------------------------------------------------------

local function controls(): Controls?
	local scripts = player:FindFirstChild("PlayerScripts")
	local module = scripts and scripts:FindFirstChild("PlayerModule")
	if not module or not module:IsA("ModuleScript") then
		return nil
	end
	local ok, found = pcall(function()
		return (require(module) :: any):GetControls()
	end)
	return if ok then found else nil
end

local function sink(): Enum.ContextActionResult
	return Enum.ContextActionResult.Sink
end

local function bag(isOn: boolean?): boolean -- the inventory bar; reads its state, and sets it when asked
	local ok, was = pcall(StarterGui.GetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Backpack)
	if isOn ~= nil then
		pcall(StarterGui.SetCoreGuiEnabled, StarterGui, Enum.CoreGuiType.Backpack, isOn)
	end
	return not ok or was
end

local function enterLock()
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local held = character and character:FindFirstChildOfClass("Tool")
	if not held and os.clock() - lastToolTime < JUST_HELD then
		held = lastTool
	end
	local new: Lock = { humanoid = humanoid, couldJump = true, hadBag = bag(false), tool = held, link = nil }
	lock = new
	local control = controls()
	if control then
		control:Disable()
	end
	ContextActionService:BindActionAtPriority(SINK, sink, false, SINK_PRIORITY, unpack(MOVES))
	if not humanoid or not character then
		return
	end
	new.couldJump = humanoid:GetStateEnabled(Enum.HumanoidStateType.Jumping)
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	humanoid.Jump = false
	humanoid:UnequipTools()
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
	ContextActionService:UnbindAction(SINK)
	local control = controls()
	if control then
		control:Enable()
	end
	if old.hadBag then
		bag(true)
	end
	local humanoid, tool = old.humanoid, old.tool
	if not humanoid then
		return
	end
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, old.couldJump)
	-- What was in the hand comes back, except our own tool: one more click would end the transformation.
	local isMine = humanoid.Parent ~= nil and humanoid.Parent == player.Character
	if tool and tool.Name ~= Input.ToolName and isMine and humanoid.Health > 0 and tool.Parent == player:FindFirstChildOfClass("Backpack") then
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

-- Compares what should be with what is: every frame, and at once when an attribute changes.
function Input.step()
	local humanoid = if player.Character then player.Character:FindFirstChildOfClass("Humanoid") else nil
	local isLocked = Input.isLocked()
	if lock and (not isLocked or lock.humanoid ~= humanoid) then
		leaveLock() -- a new body is locked again below if it has to be
	end
	if isLocked and not lock then
		enterLock()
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
	table.insert(links, RunService.Heartbeat:Connect(Input.step))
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
