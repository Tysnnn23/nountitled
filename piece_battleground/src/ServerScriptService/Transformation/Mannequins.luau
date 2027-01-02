--!strict
-- Training mannequins with endless health: one in front of each spawn point as long as somebody is around, nothing
-- elsewhere. They take hits like anybody (damage, holds, throws), show the damage above their head, get all their health
-- back at once, and come back to their place. Nothing is listened to: every second the question is "which ones should
-- be there now", so that one that fell out of the world or was deleted is simply built again.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local CombatState = require(script.Parent.CombatState)

local Mannequins = {}

type Body = {
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
	home: CFrame, -- of the root
	hurt: TextLabel,
	sum: TextLabel,
	total: number, -- damage of the series of hits
	hits: number,
	hurtAt: number,
}
type Post = { place: CFrame?, isBuilding: boolean, body: Body? } -- place: on the ground; nil when nothing around is free

local rules = Config.Mannequin
local ANGLES = { 0, 25, -25, 50, -50, 90, -90, 180 } -- degrees from where the spawn point looks: the first free one
local PLATE = Vector3.new(4, 4, 1) -- studs: what has to pass from the spawn point to the mannequin
local EYE, STEP = 3.2, 4 -- height of its middle; ground that much higher or lower than the spawn point is still fine

local posts: { [BasePart]: Post } = {}
local points: { BasePart }? = nil
local lookedAt = -math.huge

local function newLabel(parent: Instance, name: string, y: number, height: number, color: Color3): TextLabel
	local label = Instance.new("TextLabel")
	label.Name = name
	label.BackgroundTransparency = 1
	label.Position, label.Size = UDim2.fromScale(0, y), UDim2.fromScale(1, height)
	label.Font = Enum.Font.Oswald
	label.TextScaled = true
	label.TextColor3, label.TextStrokeColor3, label.TextStrokeTransparency = color, Color3.new(0, 0, 0), 0.2
	label.Text = ""
	label.Parent = parent
	return label
end

local function newSign(model: Model, head: Instance): (TextLabel, TextLabel)
	local sign = Instance.new("BillboardGui")
	sign.Name = "Panneau"
	sign.Size = UDim2.fromScale(9, 4.2) -- studs
	sign.StudsOffsetWorldSpace = Vector3.new(0, 3.6, 0)
	sign.AlwaysOnTop = true
	sign.LightInfluence = 0
	sign.MaxDistance = rules.Near
	local hurt = newLabel(sign, "Coup", 0, 0.48, Color3.fromRGB(255, 92, 72))
	local sum = newLabel(sign, "Total", 0.48, 0.24, Color3.fromRGB(255, 214, 120))
	newLabel(sign, "Nom", 0.74, 0.26, Color3.new(1, 1, 1)).Text = "Mannequin : vie infinie"
	sign.Adornee = head :: any
	sign.Parent = model
	return hurt, sum
end

-- A wooden body without any shop item. Waits for Roblox to build it; an error when it cannot.
function Mannequins.build(health: number): (Model, Humanoid, BasePart)
	local look = Instance.new("HumanoidDescription")
	local wood, cloth = Color3.fromRGB(205, 170, 125), Color3.fromRGB(120, 80, 55)
	look.HeadColor, look.LeftArmColor, look.RightArmColor = wood, wood, wood
	look.TorsoColor, look.LeftLegColor, look.RightLegColor = cloth, cloth, cloth
	local model = Players:CreateHumanoidModelFromDescriptionAsync(look, Enum.HumanoidRigType.R15)
	look:Destroy()
	local humanoid, root = model:FindFirstChildOfClass("Humanoid"), model:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") then
		model:Destroy()
		error("corps incomplet")
	end
	model.Name = "Mannequin"
	humanoid.DisplayName = "Mannequin"
	humanoid.MaxHealth = health
	humanoid.Health = health
	return model, humanoid, root
end

-- Puts its feet on this place, upright.
function Mannequins.stand(model: Model, humanoid: Humanoid, root: BasePart, ground: CFrame): CFrame
	local home = ground + Vector3.yAxis * (humanoid.HipHeight + root.Size.Y / 2)
	model:PivotTo(home * root.CFrame:ToObjectSpace(model:GetPivot()))
	return home
end

local function bodies(): { Instance } -- nobody counts as a wall
	local list: { Instance } = CollectionService:GetTagged(Config.Aura.TargetTag)
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(list, player.Character)
		end
	end
	return list
end

-- Free, flat and dry ground in front of this spawn point, turned towards it.
local function placeBefore(point: BasePart): CFrame?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = bodies()
	params.RespectCanCollide = true
	params.IgnoreWater = false
	local look = point.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	local ahead = if flat.Magnitude > 0.05 then flat.Unit else -Vector3.zAxis
	local eye = point.Position + Vector3.yAxis * (point.Size.Y / 2 + EYE)
	for _, distance in { rules.Distance, rules.Distance * 0.65 } do
		for _, angle in ANGLES do
			local way = CFrame.Angles(0, math.rad(angle), 0) * ahead
			if Workspace:Blockcast(CFrame.lookAlong(eye, way), PLATE, way * (distance + 3), params) then
				continue
			end
			local ground = Workspace:Raycast(eye + way * distance, Vector3.yAxis * -(EYE + STEP), params)
			if ground and ground.Material ~= Enum.Material.Water and ground.Normal.Y > 0.85 then
				return CFrame.lookAlong(ground.Position, -way)
			end
		end
	end
	return nil
end

local function remove(post: Post)
	local body = post.body
	post.body = nil
	if body then
		CombatState.forget(body.model)
		body.model:Destroy()
	end
end

local function add(point: BasePart, post: Post, place: CFrame)
	post.isBuilding = true
	local ok, model, humanoid, root = pcall(Mannequins.build, rules.Health)
	post.isBuilding = false
	if not ok then
		warn(`Le mannequin n'a pas pu être créé : {model}`)
		posts[point] = { place = nil, isBuilding = false, body = nil } -- not asked again until everybody has left
		return
	end
	if posts[point] ~= post then -- everybody left in the meantime
		model:Destroy()
		return
	end
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.HealthDisplayType = Enum.HumanoidHealthDisplayType.AlwaysOff
	local hurt, sum = newSign(model, model:FindFirstChild("Head") or root)
	CollectionService:AddTag(model, Config.Aura.TargetTag)
	local home = Mannequins.stand(model, humanoid, root, place)
	post.body = { model = model, humanoid = humanoid, root = root, home = home, hurt = hurt, sum = sum, total = 0, hits = 0, hurtAt = -math.huge }
	model.Parent = Workspace
end

local function isThere(body: Body): boolean
	return body.model.Parent ~= nil and body.root.Parent ~= nil and body.humanoid.Health > 0
end

local function spawnPoints(): { BasePart }
	if not points then
		local found: { BasePart } = {}
		for _, item in Workspace:GetDescendants() do
			if item:IsA("SpawnLocation") then
				table.insert(found, item)
			end
		end
		points = found
	end
	return points :: { BasePart }
end

local function nearest(point: BasePart): number -- distance of the nearest player
	local best = math.huge
	for _, player in Players:GetPlayers() do
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			best = math.min(best, (root.Position - point.Position).Magnitude)
		end
	end
	return best
end

local function look()
	for _, point in spawnPoints() do
		local post, distance = posts[point], nearest(point)
		if distance > rules.Far or not point:IsDescendantOf(Workspace) then
			if post then
				posts[point] = nil
				remove(post)
			end
			continue
		end
		if not post and distance < rules.Near then
			local made: Post = { place = placeBefore(point), isBuilding = false, body = nil }
			posts[point], post = made, made
		end
		if not post then
			continue
		end
		local body, place = post.body, post.place
		if body and not isThere(body) then
			remove(post)
			body = nil
		end
		if place and not body and not post.isBuilding then
			task.spawn(add, point, post, place)
		end
	end
end

local function show(body: Body, damage: number)
	local function short(value: number): string
		return (string.gsub(string.format("%.1f", value), "%.0$", ""))
	end
	body.hurt.Text = if damage > 0 then `-{short(damage)}` else ""
	body.sum.Text = if body.hits > 1 then `{short(body.total)} en {body.hits} coups` else ""
end

local function care(body: Body, now: number)
	local humanoid, root = body.humanoid, body.root
	local damage = humanoid.MaxHealth - humanoid.Health
	local quiet = now - body.hurtAt
	if damage > 0.01 then
		humanoid.Health = humanoid.MaxHealth
		if quiet > rules.Series then
			body.total, body.hits = 0, 0
		end
		body.total += damage
		body.hits += 1
		body.hurtAt = now
		show(body, damage)
		return
	end
	if body.hits > 0 and quiet > rules.Series then
		body.total, body.hits = 0, 0
		show(body, 0)
	end
	local isLost = root.Position.Y < body.home.Position.Y - rules.Depth
	local isAway = (root.Position - body.home.Position).Magnitude > 2 or root.CFrame.LookVector:Dot(body.home.LookVector) < 0.9
	if isLost or (isAway and quiet > rules.ReturnAfter and CombatState.canAct(body.model)) then
		CombatState.forget(body.model)
		body.model:PivotTo(body.home * root.CFrame:ToObjectSpace(body.model:GetPivot()))
		for _, part in body.model:GetDescendants() do
			if part:IsA("BasePart") then
				part.AssemblyLinearVelocity, part.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
			end
		end
	end
end

function Mannequins.step(now: number)
	if not rules.Enabled then
		return
	end
	if now - lookedAt >= 1 then
		lookedAt = now
		look()
	end
	for _, post in posts do
		if post.body and isThere(post.body) then
			care(post.body, now)
		end
	end
end

return Mannequins
