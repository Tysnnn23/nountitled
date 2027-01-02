--!strict
-- Starts the server side of the transformation and of its attacks: remotes, players coming and going, and the clock of
-- each service.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local folder = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(folder.Config)
local AttackService = require(script.Parent.AttackService)
local Blows = require(script.Parent.Blows)
local CombatState = require(script.Parent.CombatState)
local Commands = require(script.Parent.Commands)
local GaugeService = require(script.Parent.GaugeService)
local Mannequins = require(script.Parent.Mannequins)
local StrikeService = require(script.Parent.StrikeService)
local ToolService = require(script.Parent.ToolService)
local TransformationService = require(script.Parent.TransformationService)

-- The remotes are part of the place; they are only created here if someone removed them.
local function remote(name: string): RemoteEvent
	local remotes: Instance? = folder:FindFirstChild("Remotes")
	if not remotes then
		local created = Instance.new("Folder")
		created.Name = "Remotes"
		created.Parent = folder
		remotes = created
	end
	local found = (remotes :: Instance):FindFirstChild(name)
	if found and found:IsA("RemoteEvent") then
		return found
	end
	local event = Instance.new("RemoteEvent")
	event.Name = name
	event.Parent = remotes
	return event
end

local request, notice = remote(Config.Remotes.Request), remote(Config.Remotes.Notice)
local impact, attackImpact = remote(Config.Remotes.Impact), remote(Config.Remotes.AttackImpact)
local links: { [Player]: { RBXScriptConnection } } = {}

local function notify(player: Player, text: string)
	if links[player] then
		notice:FireClient(player, text)
	end
end
TransformationService.notify = notify
Commands.notify = notify
StrikeService.tell = function(to: Player, attackerId: number, index: number, at: Vector3, target: Model)
	if links[to] then
		impact:FireClient(to, attackerId, index, at, target)
	end
end
AttackService.tell = function(to: Player, attackerId: number, id: string, at: Vector3, way: Vector3, target: Model?)
	if links[to] then
		attackImpact:FireClient(to, attackerId, id, at, way, target, target ~= nil)
	end
end
TransformationService.changed = function(player: Player, state: TransformationService.State)
	if state == "Transformed" then
		ToolService.give(player)
	else
		ToolService.take(player)
	end
end

local function onCharacterRemoving(player: Player, character: Model)
	TransformationService.cancel(player)
	AttackService.stop(player)
	StrikeService.forget(player)
	CombatState.forget(character)
end

local function onPlayerAdded(player: Player)
	if links[player] then
		return
	end
	links[player] = {
		player.Chatted:Connect(function(message: string)
			Commands.onChat(player, message)
		end),
		player.CharacterRemoving:Connect(function(character: Model)
			onCharacterRemoving(player, character)
		end),
	}
	GaugeService.track(player)
	TransformationService.track(player)
end

local function onPlayerRemoving(player: Player)
	local connections = links[player]
	links[player] = nil
	for _, connection in connections or {} do
		connection:Disconnect()
	end
	TransformationService.forget(player)
	AttackService.forget(player)
	StrikeService.forget(player)
	if player.Character then
		CombatState.forget(player.Character)
	end
	GaugeService.forget(player)
	Commands.forget(player)
end

Players.PlayerAdded:Connect(onPlayerAdded)
Players.PlayerRemoving:Connect(onPlayerRemoving)
for _, player in Players:GetPlayers() do
	onPlayerAdded(player)
end

-- Each request has its own limit: a fast series of clicks does not use up the one of the transformation.
request.OnServerEvent:Connect(function(player: Player, action: unknown, id: unknown)
	if action == "Strike" then
		StrikeService.onRequest(player)
	elseif action == "Attack" then
		AttackService.onRequest(player, id)
	else
		TransformationService.onRequest(player, action)
	end
end)

-- One connection each: an error in one service cannot stop the others, above all not the watchdog of the locks.
for _, service in { TransformationService, CombatState, GaugeService, StrikeService, AttackService, Blows, Mannequins } do
	RunService.Heartbeat:Connect(function()
		service.step(Workspace:GetServerTimeNow())
	end)
end
