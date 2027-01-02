--!strict
-- Chat commands for tests: "!trans" fills the gauge of the speaker, "!dummy" (Studio only) puts a training dummy in
-- front of him. Player.Chatted receives the text from the legacy chat as well as from TextChatService.
local CollectionService = game:GetService("CollectionService")
local GroupService = game:GetService("GroupService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local GaugeService = require(script.Parent.GaugeService)

local Commands = {}

local lastUse: { [Player]: number } = {}
local groupOwner: number? = nil
local dummies: { [Model]: boolean } = {}
local building = 0

-- Sends a short French text to one player. Set by Main.
Commands.notify = function(_player: Player, _text: string) end

local function ownerOfGroup(): number?
	if groupOwner then
		return groupOwner
	end
	local ok, info = pcall(function()
		return GroupService:GetGroupInfoAsync(game.CreatorId)
	end)
	if ok and info and info.Owner then
		groupOwner = info.Owner.Id
	end
	return groupOwner
end

-- The owner of the experience (a user or the owner of a group), the listed users, and everybody in Studio.
local function isAllowed(player: Player): boolean
	if RunService:IsStudio() or table.find(Config.Command.AllowedUserIds, player.UserId) then
		return true
	end
	if game.CreatorType == Enum.CreatorType.Group then
		return ownerOfGroup() == player.UserId
	end
	return game.CreatorId == player.UserId
end

local function fillGauge(player: Player)
	if not isAllowed(player) then
		Commands.notify(player, "Cette commande est réservée au propriétaire du jeu.")
		return
	end
	GaugeService.set(player, Config.Gauge.Max)
	Commands.notify(player, "Jauge de transformation remplie.")
end

local function countDummies(): number
	local count = building
	for model in dummies do
		if model.Parent then
			count += 1
		else
			dummies[model] = nil
		end
	end
	return count
end

-- Standing place in front of the speaker, closer when a wall is in the way, facing him.
local function placeInFront(character: Model, root: BasePart, height: number): CFrame
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	params.RespectCanCollide = true
	params.IgnoreWater = true
	local look = root.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	local forward = if flat.Magnitude > 0.05 then flat.Unit else -Vector3.zAxis
	local distance = Config.Dummy.Distance
	local wall = Workspace:Raycast(root.Position, forward * distance, params)
	if wall then
		distance = math.max(wall.Distance - 2, 0)
	end
	local at = root.Position + forward * distance
	local ground = Workspace:Raycast(at + Vector3.new(0, 2, 0), Vector3.new(0, -40, 0), params)
	if ground then
		at = Vector3.new(at.X, ground.Position.Y + height, at.Z)
	end
	return CFrame.lookAlong(at, -forward)
end

local function newDummy(): Model
	local look = Instance.new("HumanoidDescription")
	local wood, cloth = Color3.fromRGB(205, 170, 125), Color3.fromRGB(120, 80, 55)
	look.HeadColor, look.LeftArmColor, look.RightArmColor = wood, wood, wood
	look.TorsoColor, look.LeftLegColor, look.RightLegColor = cloth, cloth, cloth
	local model = Players:CreateHumanoidModelFromDescriptionAsync(look, Enum.HumanoidRigType.R15)
	look:Destroy()
	return model
end

local function addDummy(player: Player)
	local character = player.Character
	local speaker = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not speaker or not speaker:IsA("BasePart") then
		return
	end
	if countDummies() >= Config.Dummy.Max then
		Commands.notify(player, `Il y a déjà {Config.Dummy.Max} mannequins.`)
		return
	end
	building += 1
	local ok, model = pcall(newDummy)
	building -= 1
	if not ok then
		warn(`Le mannequin n'a pas pu être créé : {model}`)
		Commands.notify(player, "Le mannequin n'a pas pu être créé.")
		return
	end
	local humanoid = model:FindFirstChildOfClass("Humanoid")
	local root = model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		model:Destroy()
		return
	end
	model.Name = "Mannequin"
	humanoid.DisplayName = "Mannequin"
	humanoid.MaxHealth = Config.Dummy.Health
	humanoid.Health = Config.Dummy.Health
	local frame = placeInFront(character, speaker, humanoid.HipHeight + root.Size.Y / 2)
	model:PivotTo(frame * root.CFrame:ToObjectSpace(model:GetPivot()))
	dummies[model] = true
	CollectionService:AddTag(model, Config.Aura.TargetTag)
	humanoid.Died:Once(function()
		task.delay(Config.Dummy.RemoveAfter, function()
			dummies[model] = nil
			model:Destroy()
		end)
	end)
	model.Parent = Workspace
end

function Commands.onChat(player: Player, message: string)
	local text = string.lower(string.match(message, "^%s*(.-)%s*$") or "")
	local isDummy = text == Config.Command.DummyText and RunService:IsStudio()
	if text ~= Config.Command.Text and not isDummy then
		return
	end
	local now = Workspace:GetServerTimeNow()
	if now - (lastUse[player] or -math.huge) < Config.Command.Cooldown then
		return
	end
	lastUse[player] = now
	if isDummy then
		addDummy(player)
	else
		fillGauge(player)
	end
end

function Commands.forget(player: Player)
	lastUse[player] = nil
end

return Commands
