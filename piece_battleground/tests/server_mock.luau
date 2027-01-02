-- A very small Roblox server for tests: fake clock, players, characters, collision-free physics. It loads the REAL modules of
-- src/ with these objects as globals. Instances are strict: an unknown member is an error, as in Roblox.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")

local SRC = string.match(debug.info(1, "s"), '^%[?s?t?r?i?n?g?%s?"?(.-)[^/]*$') .. "../src/"
local Vector3, Enum = roblox.Vector3, roblox.Enum
local CFrame = setmetatable({
	lookAlong = function(at, direction) -- written out: lookAt of lune turns z the wrong way
		local look = direction.Unit
		local right = look:Cross(Vector3.yAxis).Unit
		return roblox.CFrame.fromMatrix(at, right, right:Cross(look), -look)
	end,
}, { __index = roblox.CFrame })

local Mock = {}

-- Signals --------------------------------------------------------------------------------------------------------------
local connections = 0 -- alive, in the current world

local function newSignal()
	local signal, slots = {}, {}
	function signal:Connect(fn)
		local link = { Connected = true }
		connections += 1
		function link:Disconnect()
			if link.Connected then
				link.Connected = false
				connections -= 1
				table.remove(slots, table.find(slots, link))
			end
		end
		link.fn = fn
		table.insert(slots, link)
		return link
	end
	function signal:Once(fn)
		local link
		link = signal:Connect(function(...)
			link:Disconnect()
			fn(...)
		end)
		return link
	end
	function signal:Fire(...)
		for _, link in table.clone(slots) do
			if link.Connected then
				link.fn(...)
			end
		end
	end
	function signal:Clear()
		for _, link in table.clone(slots) do
			link:Disconnect()
		end
	end
	return signal
end

-- Instances ------------------------------------------------------------------------------------------------------------
local PARENT_CLASS = { Part = "BasePart", SpawnLocation = "BasePart" }
local IDENTITY, ZERO = roblox.CFrame.new(), Vector3.zero
local DEFAULTS = {
	Part = { Anchored = false, CanCollide = false, CFrame = IDENTITY, Size = Vector3.one, AssemblyLinearVelocity = ZERO, AssemblyAngularVelocity = ZERO },
	Motor6D = { Enabled = true, C0 = IDENTITY, C1 = IDENTITY },
	AnimationConstraint = { Enabled = true },
	BallSocketConstraint = {
		Enabled = true, LimitsEnabled = false, TwistLimitsEnabled = false, UpperAngle = 45, TwistLowerAngle = -45, TwistUpperAngle = 45, MaxFrictionTorque = 0,
	},
	NoCollisionConstraint = { Enabled = true },
	SpawnLocation = { CFrame = IDENTITY, Size = Vector3.new(8, 1, 8) },
	BillboardGui = { Size = 0, StudsOffsetWorldSpace = ZERO, AlwaysOnTop = false, LightInfluence = 1, MaxDistance = math.huge, Adornee = false },
	TextLabel = {
		BackgroundTransparency = 0, Position = 0, Size = 0, Font = Enum.Font.Legacy, TextScaled = false, TextColor3 = 0, TextStrokeColor3 = 0, TextStrokeTransparency = 1, Text = "Label",
	},
	Attachment = { CFrame = IDENTITY },
	Humanoid = {
		Health = 100, MaxHealth = 100, WalkSpeed = 16, JumpPower = 50, JumpHeight = 7.2, UseJumpPower = true, AutoRotate = true, PlatformStand = false,
		Sit = false, HipHeight = 2, DisplayDistanceType = Enum.HumanoidDisplayDistanceType.Viewer, HealthDisplayType = Enum.HumanoidHealthDisplayType.DisplayWhenDamaged, RequiresNeck = true, BreakJointsOnDeath = true, RigType = Enum.HumanoidRigType.R15, DisplayName = "",
	},
	Player = { UserId = 0, Neutral = true },
	HumanoidDescription = { HeadColor = 0, LeftArmColor = 0, RightArmColor = 0, TorsoColor = 0, LeftLegColor = 0, RightLegColor = 0 },
	Workspace = {}, Terrain = {}, Players = {}, Model = {}, Folder = {}, Tool = {}, ForceField = {}, RemoteEvent = {}, ModuleScript = {}, Script = {}, LocalScript = {}, Backpack = {}, Team = {},
}
local OPTIONAL = { -- properties that may be nil
	Motor6D = { Part0 = true, Part1 = true }, BallSocketConstraint = { Attachment0 = true, Attachment1 = true }, AnimationConstraint = { Attachment0 = true, Attachment1 = true },
	NoCollisionConstraint = { Part0 = true, Part1 = true }, Humanoid = { SeatPart = true }, Player = { Character = true, Team = true },
}
local SIGNALS = {
	Humanoid = { "Died" }, Player = { "Chatted", "CharacterRemoving", "CharacterAdded" }, Players = { "PlayerAdded", "PlayerRemoving" }, RemoteEvent = { "OnServerEvent" },
}
local data = setmetatable({}, { __mode = "k" })
local methods = {}
local meta = {}

meta.__index = function(self, key)
	local d = data[self]
	if methods[key] then
		return methods[key]
	end
	if d.signals[key] then
		return d.signals[key]
	end
	if key == "Parent" then
		return d.parent
	end
	if key == "Position" and (d.class == "Part" or d.class == "SpawnLocation") then
		return d.props.CFrame.Position
	end
	if d.props[key] ~= nil then
		return d.props[key]
	end
	for _, child in d.children do
		if child.Name == key then
			return child
		end
	end
	if OPTIONAL[d.class] and OPTIONAL[d.class][key] then
		return nil
	end
	error(`{key} is not a valid member of {d.class} "{d.props.Name}"`, 2)
end
meta.__newindex = function(self, key, value)
	local d = data[self]
	if key == "Parent" then
		if d.destroyed and value then
			error("The Parent property is locked", 2)
		end
		if d.parent then
			local siblings = data[d.parent].children
			table.remove(siblings, table.find(siblings, self))
		end
		d.parent = value
		if value then
			table.insert(data[value].children, self)
		end
		return
	end
	if d.props[key] == nil and not (OPTIONAL[d.class] and OPTIONAL[d.class][key]) then
		error(`{key} is not a valid member of {d.class} "{d.props.Name}"`, 2)
	end
	d.props[key] = value
	if d.class == "Humanoid" then
		if key == "Health" and value <= 0 and not d.dead then
			d.dead = true
			if d.props.BreakJointsOnDeath then
				for _, item in d.parent:GetDescendants() do
					if item:IsA("Motor6D") then
						item:Destroy()
					end
				end
			end
			d.signals.Died:Fire()
		end
	elseif d.class == "Motor6D" and key == "Enabled" and value == false and d.props.Name == "Neck" then
		local humanoid = d.props.Part0.Parent:FindFirstChildOfClass("Humanoid")
		if humanoid and humanoid.RequiresNeck then
			humanoid.Health = 0
		end
	end
end
meta.__tostring = function(self)
	return data[self].props.Name
end

local function new(class)
	local defaults = assert(DEFAULTS[class], "no mock for " .. class)
	local self = setmetatable({}, meta)
	local props = table.clone(defaults)
	props.Name, props.ClassName = class, class
	local signals = {}
	for _, name in SIGNALS[class] or {} do
		signals[name] = newSignal()
	end
	data[self] = { class = class, props = props, children = {}, attributes = {}, signals = signals, tags = {} }
	return self
end
Mock.new = new

function methods:IsA(class)
	local own = data[self].class
	return own == class or PARENT_CLASS[own] == class or class == "Instance"
end
function methods:GetChildren()
	return table.clone(data[self].children)
end
function methods:GetDescendants()
	local all = {}
	for _, child in data[self].children do
		table.insert(all, child)
		for _, deeper in child:GetDescendants() do
			table.insert(all, deeper)
		end
	end
	return all
end
function methods:FindFirstChild(name)
	for _, child in data[self].children do
		if child.Name == name then
			return child
		end
	end
	return nil
end
methods.WaitForChild = function(self, name)
	return assert(self:FindFirstChild(name), "infinite yield on " .. name)
end
function methods:FindFirstChildOfClass(class)
	for _, child in data[self].children do
		if data[child].class == class then
			return child
		end
	end
	return nil
end
function methods:IsDescendantOf(other)
	local at = data[self].parent
	while at do
		if at == other then
			return true
		end
		at = data[at].parent
	end
	return false
end
function methods:Destroy()
	self.Parent = nil
	local d = data[self]
	d.destroyed = true
	for _, signal in d.signals do
		signal:Clear()
	end
	for _, child in table.clone(d.children) do
		child:Destroy()
	end
end
function methods:Clone()
	local d = data[self]
	local copy = new(d.class)
	for key, value in d.props do
		data[copy].props[key] = value
	end
	for name, value in d.attributes do
		data[copy].attributes[name] = value
	end
	for _, child in d.children do
		child:Clone().Parent = copy
	end
	if Mock.onClone then
		Mock.onClone(copy)
	end
	return copy
end
function methods:SetAttribute(name, value)
	local d = data[self]
	d.attributes[name] = value
	d.writes = (d.writes or 0) + 1
	if Mock.onAttribute then
		Mock.onAttribute(self, name, value)
	end
end
function methods:GetAttribute(name)
	return data[self].attributes[name]
end
function methods:GetPivot()
	return self.HumanoidRootPart.CFrame
end
function methods:PivotTo(frame)
	local move = frame * self:GetPivot():Inverse()
	for _, part in data[self].children do
		if part:IsA("BasePart") then
			part.CFrame = move * part.CFrame
		end
	end
end
-- Network ownership: refused while the assembly is anchored, as in Roblox.
function methods:CanSetNetworkOwnership()
	local root = self.Parent and self.Parent:FindFirstChild("HumanoidRootPart")
	return not (self.Anchored or (root and root.Anchored and #root.Parent:GetDescendants() > 0)), ""
end
function methods:SetNetworkOwner(player)
	assert(self:CanSetNetworkOwnership(), "Network Ownership API cannot be called on Anchored parts")
	data[self].owner = player or "server"
end
function methods:SetNetworkOwnershipAuto()
	assert(self:CanSetNetworkOwnership(), "Network Ownership API cannot be called on Anchored parts")
	data[self].owner = "auto"
end
function methods:TakeDamage(amount)
	if not self.Parent:FindFirstChildOfClass("ForceField") then
		self.Health = math.max(self.Health - amount, 0)
	end
end
function methods:ChangeState(state)
	data[self].state = state
end
function methods:UnequipTools()
	for _, child in self.Parent:GetChildren() do
		if child:IsA("Tool") then
			child.Parent = data[self.Parent].player and data[data[self.Parent].player].backpack or nil
		end
	end
end
function methods:FireClient(player, ...)
	local d = data[self]
	d.sent = d.sent or {}
	table.insert(d.sent, { player = player, ... })
end

-- Characters -----------------------------------------------------------------------------------------------------------
local JOINTS = { -- name, parent part, moving part
	{ "Root", "HumanoidRootPart", "LowerTorso" }, { "Waist", "LowerTorso", "UpperTorso" }, { "Neck", "UpperTorso", "Head" },
	{ "LeftShoulder", "UpperTorso", "LeftUpperArm" }, { "LeftElbow", "LeftUpperArm", "LeftLowerArm" }, { "LeftWrist", "LeftLowerArm", "LeftHand" },
	{ "RightShoulder", "UpperTorso", "RightUpperArm" }, { "RightElbow", "RightUpperArm", "RightLowerArm" }, { "RightWrist", "RightLowerArm", "RightHand" },
	{ "LeftHip", "LowerTorso", "LeftUpperLeg" }, { "LeftKnee", "LeftUpperLeg", "LeftLowerLeg" }, { "LeftAnkle", "LeftLowerLeg", "LeftFoot" },
	{ "RightHip", "LowerTorso", "RightUpperLeg" }, { "RightKnee", "RightUpperLeg", "RightLowerLeg" }, { "RightAnkle", "RightLowerLeg", "RightFoot" },
}

-- What a humanoid does to its parts each time it enters a state: the limbs do not collide.
local function isSolid(partName)
	return string.find(partName, "Torso") ~= nil or table.find({ "HumanoidRootPart", "Head", "CollisionPart" }, partName) ~= nil
end

-- upgraded: the newer avatars, AnimationConstraint with sockets already in place on some joints.
function Mock.character(name, position, upgraded)
	local model = new("Model")
	model.Name = name
	local function part(partName)
		local found = model:FindFirstChild(partName)
		if not found then
			found = new("Part")
			found.Name, found.Parent = partName, model
			found.CFrame = CFrame.new(position)
			found.CanCollide = isSolid(partName)
			if partName == "HumanoidRootPart" then
				found.Size = Vector3.new(2, 2, 1)
			end
			data[found].owner = "auto"
		end
		return found
	end
	for i, joint in JOINTS do
		local a, b = part(joint[2]), part(joint[3])
		if upgraded then
			local from, to, motor = new("Attachment"), new("Attachment"), new("AnimationConstraint")
			from.Name, to.Name, motor.Name = joint[1] .. "RigAttachment", joint[1] .. "RigAttachment", joint[1]
			from.Parent, to.Parent, motor.Parent = a, b, b
			motor.Attachment0, motor.Attachment1 = from, to
			if i % 2 == 0 then
				local socket = new("BallSocketConstraint")
				socket.Attachment0, socket.Attachment1, socket.Enabled = from, to, i % 4 == 0
				socket.Parent = b
			end
		else
			local motor = new("Motor6D")
			motor.Name = joint[1]
			motor.Part0, motor.Part1, motor.Parent = a, b, b
		end
	end
	local humanoid = new("Humanoid")
	humanoid.Parent = model
	return model
end

-- Everything that must come back exactly: every property, attribute, child and owner. Places and health move on.
local SKIP = { CFrame = true, AssemblyLinearVelocity = true, AssemblyAngularVelocity = true, Health = true }
function Mock.snapshot(root)
	local lines = {}
	local function write(item, path)
		local d = data[item]
		for key, value in d.props do
			if not SKIP[key] then
				table.insert(lines, `{path}.{key}={tostring(value)}`)
			end
		end
		for key, value in d.attributes do
			table.insert(lines, `{path}@{key}={tostring(value)}`)
		end
		if d.class == "Part" and item.Name == "HumanoidRootPart" then
			table.insert(lines, `{path} owner={tostring(d.owner)}`)
		end
		for i, child in d.children do
			write(child, `{path}/{i}:{child.Name}`)
		end
	end
	write(root, root.Name)
	table.sort(lines)
	return lines
end

-- World ------------------------------------------------------------------------------------------------------------------
local INNER = { -- local tables of the modules, read at the end of each scenario: they must be empty
	GaugeService = "gauges = gauges, lastHits = lastHits", CombatState = "locks = locks, ragdolls = ragdolls",
	TransformationService = "sessions = sessions, lastRequest = lastRequest", Commands = "lastUse = lastUse, dummies = dummies",
	StrikeService = "running = running, lastClick = lastClick", Blows = "victims = victims", ToolService = "given = given", Mannequins = "posts = posts",
	AttackService = "running = running, readyAt = readyAt, lastAsk = lastAsk",
}

-- The real defaults; any other property is an error.
local function newOverlapParams()
	local props = { MaxParts = 0, Tolerance = 0, RespectCanCollide = false, FilterType = Enum.RaycastFilterType.Exclude, FilterDescendantsInstances = {} }
	return setmetatable({}, {
		__index = function(_, key)
			assert(props[key] ~= nil, `{key} is not a valid member of OverlapParams`)
			return props[key]
		end,
		__newindex = function(_, key, value)
			assert(props[key] ~= nil, `{key} is not a valid member of OverlapParams`)
			props[key] = value
		end,
	})
end

function Mock.world(options)
	options = options or {}
	connections = 0
	local world = { now = 1000.25, warnings = {}, walls = {}, floors = {}, delayed = {}, clones = {} }
	Mock.onAttribute = nil
	Mock.onClone = function(copy)
		if copy:IsA("Tool") then
			table.insert(world.clones, copy)
		end
	end
	local workspace, players, replicated = new("Workspace"), new("Players"), new("Folder")
	workspace.Name = "Workspace"
	rawset(workspace, "Terrain", new("Terrain"))
	world.workspace, world.players, world.replicated = workspace, players, replicated
	local heartbeat = newSignal()
	-- The world: terrain at y = 0, flat floors made of parts ({ from, to, y } along x), walls (planes x = wall.x, up to wall.top, from
	-- wall.left to wall.right along z, with any normal), and a sea whose surface is at world.water. A ray that starts under water does not
	-- find the surface. halfWidth, halfHeight: of the plate that is pushed instead of the ray.
	local function cast(from, step, params, halfWidth, halfHeight)
		assert(from.X == from.X and step.X == step.X, "invalid input") -- Blockcast throws for it
		local onlyTerrain = params.FilterType == Enum.RaycastFilterType.Include
		assert(not onlyTerrain or params.FilterDescendantsInstances[1] == workspace.Terrain)
		local best, bestPart, material, normal, touch = 1, nil, Enum.Material.Plastic, Vector3.yAxis, nil
		local function try(k, part, its, facing, at)
			if k >= 0 and k <= best then
				best, bestPart, material, normal, touch = k, part, its, facing or Vector3.yAxis, at
			end
		end
		if step.Y < 0 then
			try((from.Y - 0) / -step.Y, "ground", Enum.Material.Plastic)
			if world.water and not params.IgnoreWater and from.Y > world.water then
				try((from.Y - world.water) / -step.Y, "water", Enum.Material.Water)
			end
		end
		if not onlyTerrain then
			for _, floor in world.floors do
				if step.Y < 0 and from.X + halfWidth >= floor.from and from.X - halfWidth <= floor.to then
					try((from.Y - floor.y) / -step.Y, floor, Enum.Material.Wood)
				end
			end
			for _, wall in world.walls do
				local k = (wall.x - from.X) / step.X
				local at = from + step * k
				local left, right = wall.left or -math.huge, wall.right or math.huge
				local isBeside = at.Z + halfWidth < left or at.Z - halfWidth > right
				if step.X ~= 0 and at.Y - halfHeight <= (wall.top or math.huge) and not isBeside then
					local facing = wall.normal or Vector3.xAxis * -math.sign(step.X)
					local y = math.min(at.Y, wall.top or math.huge)
					try(k, wall, Enum.Material.Plastic, facing, Vector3.new(at.X, y, math.clamp(at.Z, left, right)))
				end
			end
		end
		if not bestPart then
			return nil
		end
		return { Position = touch or from + step * best, Distance = (step * best).Magnitude, Instance = bestPart, Material = material, Normal = normal }
	end
	rawset(workspace, "GetServerTimeNow", function()
		return world.now
	end)
	rawset(workspace, "Raycast", function(_, from, step, params)
		return cast(from, step, params, 0, 0)
	end)
	rawset(workspace, "Blockcast", function(_, frame, size, step, params)
		return cast(frame.Position, step, params, size.X / 2, size.Y / 2)
	end)
	-- Parts whose own box meets this box, seen along the axes of the latter; only what is under the listed instances.
	rawset(workspace, "GetPartBoundsInBox", function(_, frame, size, params)
		assert(frame.X == frame.X and size.Z == size.Z and size.Z < math.huge, "invalid input")
		assert(params.FilterType == Enum.RaycastFilterType.Include and not params.RespectCanCollide)
		local list = {}
		for _, model in params.FilterDescendantsInstances do
			for _, part in model:GetDescendants() do
				if not part:IsA("BasePart") or not part:IsDescendantOf(workspace) then
					continue
				end
				local own = frame:Inverse() * part.CFrame
				local right, up, back, half = own.RightVector, own.UpVector, -own.LookVector, part.Size / 2
				local isIn = true
				for _, axis in { "X", "Y", "Z" } do
					local reach = math.abs(right[axis]) * half.X + math.abs(up[axis]) * half.Y + math.abs(back[axis]) * half.Z
					isIn = isIn and math.abs(own.Position[axis]) <= size[axis] / 2 + reach
				end
				if isIn then
					table.insert(list, part)
				end
			end
		end
		return list
	end)
	rawset(players, "GetPlayers", function()
		local list = {}
		for _, child in players:GetChildren() do
			if child:IsA("Player") then
				table.insert(list, child)
			end
		end
		return list
	end)
	rawset(players, "GetPlayerFromCharacter", function(_, character)
		for _, player in players:GetPlayers() do
			if player.Character == character then
				return player
			end
		end
		return nil
	end)
	rawset(players, "CreateHumanoidModelFromDescriptionAsync", function()
		assert(not world.noModels, "HTTP 500")
		return Mock.character("Rig", Vector3.new(0, 50, 0))
	end)
	local services = {
		Workspace = workspace, Players = players, ReplicatedStorage = replicated,
		RunService = { Heartbeat = heartbeat, IsStudio = function() return options.studio == true end },
		GroupService = { GetGroupInfoAsync = function() return { Owner = { Id = 77 } } end },
		CollectionService = {
			HasTag = function(_, item, tag) return data[item].tags[tag] == true end,
			AddTag = function(_, item, tag) data[item].tags[tag] = true end,
			GetTagged = function(_, tag)
				local list = {}
				for _, item in workspace:GetChildren() do
					if data[item].tags[tag] then
						table.insert(list, item)
					end
				end
				return list
			end,
		},
	}
	world.tag = services.CollectionService.AddTag
	local gameObject = {
		CreatorId = options.creatorId or 1,
		CreatorType = options.creatorType or Enum.CreatorType.User,
		GetService = function(_, name)
			return assert(services[name], name)
		end,
	}

	-- Loader: a folder of src/ becomes instances, require() runs the file once.
	local cache = {}
	local env
	local function run(path, node, probe)
		local source = fs.readFile(path)
		if probe then
			local count
			source, count = string.gsub(source, "\nreturn (%w+)%s*$", "\n%1.inner = { " .. probe .. " }\nreturn %1\n")
			assert(count == 1)
		end
		local globals = table.clone(env)
		globals.script = node
		return luau.load(luau.compile(source, { optimizationLevel = 1 }), { debugName = path, environment = globals })()
	end
	env = {
		game = gameObject, workspace = workspace, Enum = Enum, Vector3 = Vector3, CFrame = CFrame, Color3 = roblox.Color3,
		Instance = { new = new }, RaycastParams = { new = function() return {} end }, OverlapParams = { new = newOverlapParams },
		warn = function(text) table.insert(world.warnings, text) end,
		UDim2 = roblox.UDim2,
		task = {
			delay = function(seconds, fn) table.insert(world.delayed, { at = world.now + seconds, fn = fn }) end,
			spawn = function(fn, ...) fn(...) end,
		},
		require = function(node)
			if not cache[node] then
				cache[node] = { run(data[node].path, node, INNER[node.Name]) }
			end
			return cache[node][1]
		end,
	}
	local KINDS = { { ".client.luau", "LocalScript" }, { ".luau", "ModuleScript" }, { ".remote", "RemoteEvent" } }
	local function fill(parent, path)
		for _, file in fs.readDir(path) do
			if fs.isDir(path .. file) then
				local name = string.match(file, "^(.*)%.tool$")
				local made = new(if name then "Tool" else "Folder")
				made.Name = name or file
				fill(made, path .. file .. "/")
				made.Parent = parent
				continue
			end
			for _, kind in KINDS do
				if string.sub(file, -#kind[1]) == kind[1] and not string.find(file, ".server.luau", 1, true) then
					local made = new(kind[2])
					made.Name, made.Parent = string.sub(file, 1, -#kind[1] - 1), parent
					data[made].path = path .. file
					break
				end
			end
		end
	end
	local function folder(parent, path)
		local made = new("Folder")
		made.Name, made.Parent = "Transformation", parent
		fill(made, path)
		return made
	end
	local server = new("Folder")
	folder(replicated, SRC .. "ReplicatedStorage/Transformation/")
	if options.noRemotes then
		replicated.Transformation.Remotes:Destroy()
	end
	local services_ = folder(server, SRC .. "ServerScriptService/Transformation/")
	function world.require(name)
		local node = services_:FindFirstChild(name) or replicated.Transformation:FindFirstChild(name)
		return env.require(node)
	end
	function world.startMain()
		local main = new("Script")
		main.Name, main.Parent = "Main", services_
		run(SRC .. "ServerScriptService/Transformation/Main.server.luau", main)
	end
	function world.connections()
		return connections
	end

	-- Time: physics first, then the scripts, like the engine. A character owned by its player ignores the velocities set by
	-- the server and walks by itself; one owned by the server flies.
	function world.step(dt)
		world.now += dt
		for _, model in workspace:GetChildren() do
			local root = model:IsA("Model") and model:FindFirstChild("HumanoidRootPart")
			local humanoid = root and model:FindFirstChildOfClass("Humanoid")
			local state = humanoid and (if humanoid.PlatformStand then "PlatformStanding" else "Running")
			if state and data[humanoid].entered ~= state then
				data[humanoid].entered = state
				for _, part in model:GetChildren() do
					if part:IsA("BasePart") then
						part.CanCollide = isSolid(part.Name)
					end
				end
			end
			if not root or root.Anchored then
				continue
			end
			local velocity = root.AssemblyLinearVelocity
			if data[root].owner ~= "server" then
				velocity = data[model].walk or ZERO
				if model.Humanoid.WalkSpeed == 0 then
					velocity = ZERO
				end
			end
			if root.Position.Y > 3 or velocity.Y > 0 then
				velocity -= Vector3.new(0, 196.2 * dt, 0)
			elseif data[root].owner == "server" then
				velocity *= 0.9
			end
			local at = root.Position + velocity * dt
			model:PivotTo(CFrame.new(at.X, math.max(at.Y, 3), at.Z) * root.CFrame.Rotation)
			root.AssemblyLinearVelocity = velocity
		end
		for i = #world.delayed, 1, -1 do
			if world.now >= world.delayed[i].at then
				table.remove(world.delayed, i).fn()
			end
		end
		heartbeat:Fire(dt)
	end
	function world.run(seconds, each)
		local stop = world.now + seconds
		while world.now < stop - 1e-9 do
			world.step(math.min(1 / 60, stop - world.now))
			if each then
				each()
			end
		end
	end

	local nextId = 100
	-- A new body comes with a new, empty bag: what was in the old one is gone.
	local function newBag(player)
		if data[player].backpack then
			data[player].backpack:Destroy()
		end
		local bag = new("Backpack")
		data[player].backpack, bag.Parent = bag, player
	end
	function world.spawn(player, position, upgraded)
		local old = player.Character
		if old then
			player.CharacterRemoving:Fire(old)
			player.Character = nil
			old:Destroy()
			newBag(player)
		end
		local character = Mock.character(player.Name, position, upgraded)
		data[character].player = player
		for _, part in character:GetChildren() do
			if part:IsA("BasePart") then
				data[part].owner = player
			end
		end
		character.Parent = workspace
		player.Character = character
		return character
	end
	function world.join(name, position, upgraded)
		nextId += 1
		local player = new("Player")
		player.Name, player.UserId = name, nextId
		newBag(player)
		player.Parent = players
		players.PlayerAdded:Fire(player)
		world.spawn(player, position or Vector3.new(0, 3, 0), upgraded)
		return player
	end
	function world.leave(player)
		players.PlayerRemoving:Fire(player)
		player.Parent = nil
		local character = player.Character
		if character then
			player.CharacterRemoving:Fire(character)
			character:Destroy()
		end
	end
	function world.dummy(position, anchored)
		local model = Mock.character("Dummy", position)
		model.HumanoidRootPart.Anchored = anchored == true
		model.Parent = workspace
		world.tag(nil, model, "CombatTarget")
		return model
	end
	return world
end

Mock.data = data
return Mock
