-- A small Roblox client in memory for the tests: instances checked against the real class database, signals, services,
-- a clock moved by hand, and the modules of src/ loaded from their files. Nothing here is shipped.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Mock = {}
local database = roblox.getReflectionDatabase()
local SOURCE = "src/"

-- Signals --------------------------------------------------------------------------------------------------------------
local Signal = {}
Signal.__index = Signal
Mock.connections = 0

function Mock.signal()
	return setmetatable({ links = {} }, Signal)
end
function Signal.Connect(self, callback)
	local link = { Connected = true }
	function link.Disconnect()
		if link.Connected then
			link.Connected = false
			Mock.connections -= 1
			table.remove(self.links, table.find(self.links, link))
		end
	end
	link.callback = callback
	table.insert(self.links, link)
	Mock.connections += 1
	return link
end
function Signal.Once(self, callback)
	local link
	link = self:Connect(function(...)
		link:Disconnect()
		callback(...)
	end)
	return link
end
function Signal.Fire(self, ...)
	for _, link in table.clone(self.links) do
		if link.Connected then
			link.callback(...)
		end
	end
end

-- Instances --------------------------------------------------------------------------------------------------------------
local Instance = {}
local state = setmetatable({}, { __mode = "k" }) -- instance -> hidden fields
local methods = {}
local EVENTS = {
	ChildAdded = true, ChildRemoved = true, DescendantAdded = true, DescendantRemoving = true, Activated = true,
	Ended = true, Loaded = true, CharacterAdded = true, CharacterRemoving = true, PreRender = true, PreSimulation = true, PostSimulation = true,
	OnClientEvent = true, StateChanged = true, Destroying = true, InputBegan = true, InputEnded = true, WindowFocusReleased = true,
	Equipped = true, Unequipped = true,
}
local EXTRA = { -- read-only or engine values that a test may set
	Sound = { IsLoaded = true, TimeLength = 0 },
	BasePart = { AssemblyLinearVelocity = roblox.Vector3.zero, CFrame = roblox.CFrame.identity, LocalTransparencyModifier = 0, Size = roblox.Vector3.new(2, 2, 1) },
	Decal = { LocalTransparencyModifier = 0 },
	ParticleEmitter = { LocalTransparencyModifier = 0 },
	Humanoid = { Health = 100, Jump = false },
	Camera = { ViewportSize = roblox.Vector2.new(1280, 720), CameraSubject = false },
	ScreenGui = { AbsoluteSize = roblox.Vector2.new(1280, 720) },
	GuiService = { ReducedMotionEnabled = false },
	UserInputService = { VREnabled = false, TouchEnabled = false, KeyboardEnabled = true, PreferredInput = false },
	InputObject = { Position = roblox.Vector3.zero, UserInputType = false, KeyCode = roblox.Enum.KeyCode.Unknown, UserInputState = false },
	Players = { LocalPlayer = false },
	Player = { Character = false, Team = false },
}

local function isA(class, wanted)
	while class do
		if class == wanted then
			return true
		end
		local info = database:GetClass(class)
		class = info and info.Superclass
	end
	return false
end

local function known(class, property) -- default value, or an error for a name that does not exist
	local at = class
	while at do
		if EXTRA[at] and EXTRA[at][property] ~= nil then
			return true, EXTRA[at][property] or nil
		end
		local info = database:GetClass(at)
		if info.Properties[property] then
			return true, database:GetClass(class).DefaultProperties[property]
		end
		at = info.Superclass
	end
	return false
end

local function up(item, callback)
	while item do
		callback(state[item])
		item = state[item].parent
	end
end

local function setParent(item, parent)
	local own = state[item]
	if own.parent == parent then
		return
	end
	assert(not own.isDead or parent == nil, "the parent of a destroyed instance is locked")
	local all = item:GetDescendants()
	table.insert(all, 1, item)
	local old = own.parent
	if old then
		for _, moved in all do
			up(old, function(s)
				s.events.DescendantRemoving:Fire(moved)
			end)
		end
		own.parent = nil
		table.remove(state[old].children, table.find(state[old].children, item))
		state[old].events.ChildRemoved:Fire(item)
	end
	own.parent = parent
	if parent then
		table.insert(state[parent].children, item)
		state[parent].events.ChildAdded:Fire(item)
		for _, moved in all do
			up(parent, function(s)
				s.events.DescendantAdded:Fire(moved)
			end)
		end
	end
	if own.ClassName == "Tool" and (old or parent) then -- in the hand, or out of it
		local isInHand = parent and parent:FindFirstChildOfClass("Humanoid") ~= nil
		local wasInHand = old and old:FindFirstChildOfClass("Humanoid") ~= nil
		if isInHand and own.parent == parent then
			own.events.Equipped:Fire()
		elseif wasInHand then
			own.events.Unequipped:Fire()
		end
	end
end

local meta = {
	__index = function(item, key)
		local own = state[item]
		if key == "Parent" then
			return own.parent
		elseif key == "Name" or key == "ClassName" then
			return own[key]
		elseif methods[key] then
			return methods[key]
		elseif own.extra[key] ~= nil then
			return own.extra[key]
		elseif EVENTS[key] then
			return own.events[key]
		elseif own.values[key] ~= nil then
			return own.values[key]
		end
		local isKnown, default = known(own.ClassName, key)
		if isKnown then
			if key == "Position" and isA(own.ClassName, "BasePart") then
				return item.CFrame.Position
			end
			return default
		end
		local child = methods.FindFirstChild(item, key)
		return child or error(`{key} is not a valid member of {own.ClassName} "{own.Name}"`, 2)
	end,
	__newindex = function(item, key, value)
		local own = state[item]
		if key == "Parent" then
			setParent(item, value)
		elseif key == "Name" then
			own.Name = value
		else
			assert(known(own.ClassName, key), `{key} is not a valid member of {own.ClassName}`)
			own.values[key] = value
		end
	end,
	__tostring = function(item)
		return state[item].Name
	end,
}

function Instance.new(class)
	assert(database:GetClass(class), `unknown class {class}`)
	local item = setmetatable({}, meta)
	local events = setmetatable({}, {
		__index = function(all, name)
			all[name] = Mock.signal()
			return all[name]
		end,
	})
	state[item] = { Name = class, ClassName = class, children = {}, values = {}, attributes = {}, events = events, extra = {} }
	return item
end
Mock.Instance = Instance
function Mock.extend(item, members) -- methods of a service, for instance
	for name, member in members do
		state[item].extra[name] = member
	end
	return item
end
function Mock.fire(item, event, ...)
	state[item].events[event]:Fire(...)
end
function Mock.values(item)
	return state[item].values
end

function methods.IsA(item, class)
	return isA(state[item].ClassName, class)
end
function methods.GetChildren(item)
	return table.clone(state[item].children)
end
function methods.GetDescendants(item)
	local all = {}
	local function walk(at)
		for _, child in state[at].children do
			table.insert(all, child)
			walk(child)
		end
	end
	walk(item)
	return all
end
function methods.FindFirstChild(item, name)
	for _, child in state[item].children do
		if state[child].Name == name then
			return child
		end
	end
	return nil
end
function methods.WaitForChild(item, name)
	return methods.FindFirstChild(item, name)
end
function methods.FindFirstChildOfClass(item, class)
	for _, child in state[item].children do
		if state[child].ClassName == class then
			return child
		end
	end
	return nil
end
function methods.FindFirstAncestorOfClass(item, class)
	local at = state[item].parent
	while at and state[at].ClassName ~= class do
		at = state[at].parent
	end
	return at
end
function methods.IsDescendantOf(item, other)
	local at = state[item].parent
	while at do
		if at == other then
			return true
		end
		at = state[at].parent
	end
	return false
end
function methods.GetAttribute(item, name)
	return state[item].attributes[name]
end
function methods.SetAttribute(item, name, value)
	if state[item].attributes[name] ~= value then
		state[item].attributes[name] = value
		state[item].events["@" .. name]:Fire()
	end
end
function methods.GetAttributeChangedSignal(item, name)
	return state[item].events["@" .. name]
end
function methods.Destroy(item)
	local own = state[item]
	if own.isDead then
		return
	end
	for _, child in table.clone(own.children) do
		child:Destroy()
	end
	setParent(item, nil)
	own.isDead = true
	for _, signal in own.events do
		for _, link in table.clone(signal.links) do
			link:Disconnect()
		end
	end
end
function methods.Play(item)
	state[item].values.Playing = true
end
function methods.Stop(item)
	state[item].values.Playing = false
end

function Mock.make(class, name, parent, values)
	local item = Instance.new(class)
	item.Name = name
	for key, value in values or {} do
		item[key] = value
	end
	item.Parent = parent
	return item
end

-- The same object for the same item, as in Roblox, and the enum that the library of lune does not know yet.
Mock.Enum = setmetatable({ PreferredInput = { Touch = "Touch", Gamepad = "Gamepad", KeyboardAndMouse = "KeyboardAndMouse" } }, {
	__index = function(enums, name)
		enums[name] = setmetatable({}, {
			__index = function(items, item)
				items[item] = roblox.Enum[name][item]
				return items[item]
			end,
		})
		return enums[name]
	end,
})

-- CFrame.lookAt of lune 0.10.4 mirrors the Z axis, and lookAlong is missing: both are rebuilt here.
Mock.CFrame = setmetatable({
	lookAlong = function(at, direction)
		local look = direction.Unit
		return roblox.CFrame.new(at) * roblox.CFrame.fromOrientation(math.asin(look.Y), math.atan2(-look.X, -look.Z), 0)
	end,
	lookAt = function(at, target)
		return Mock.CFrame.lookAlong(at, target - at)
	end,
}, { __index = roblox.CFrame })

-- World -------------------------------------------------------------------------------------------------------------------
-- What a ball (radius 0: a ray) meets first along `direction`: { Distance, Position, Normal }. With client.outline, a list of { studs
-- towards -Z, height }, the world is this line, as wide as one wants: slopes, stairs and walls in their true shape.
function Mock.meet(client, from, direction, radius)
	local Vector = roblox.Vector3.new
	local way, length = direction.Unit, direction.Magnitude
	local outline = client.outline
	if not outline then
		if direction.X == 0 and direction.Z == 0 and direction.Y < 0 then -- what is under somebody
			local height = client.ground and client.floor(from.X, from.Z)
			local drop = height and from.Y - height - radius
			return if drop and drop >= 0 and drop <= length then { Distance = drop, Position = Vector(from.X, height, from.Z), Normal = Vector(0, 1, 0) } else nil
		end
		local hit = client.walls and client.walls(from, way, length, radius)
		return hit and { Distance = hit, Position = from + way * (hit + radius), Normal = -way } or nil
	end
	assert(math.abs(way.X) < 1e-4, "an outline is only seen along Z")
	local x, y, dx, dy = -from.Z, from.Y, -way.Z, way.Y
	local best, nx, ny = length, 0, 0
	local function see(distance, normalX, normalY)
		if distance >= 0 and distance < best and normalX * dx + normalY * dy < 0 then
			best, nx, ny = distance, normalX, normalY
		end
	end
	for i = 2, #outline do
		local ax, ay, bx, by = outline[i - 1][1], outline[i - 1][2], outline[i][1], outline[i][2]
		local ex, ey = bx - ax, by - ay
		local size = math.sqrt(ex * ex + ey * ey)
		if size < 1e-9 then
			continue
		end
		ex, ey = ex / size, ey / size
		local share = math.clamp((x - ax) * ex + (y - ay) * ey, 0, size)
		if radius > 0 and math.sqrt((x - ax - ex * share) ^ 2 + (y - ay - ey * share) ^ 2) < radius then
			continue -- a ball that touches it already does not see it
		end
		for side = -1, 1, 2 do
			local ox, oy = -ey * side, ex * side -- outward
			local speed = dx * ox + dy * oy
			if speed < -1e-9 then
				local distance = ((ax + ox * radius - x) * ox + (ay + oy * radius - y) * oy) / speed
				local on = (x + dx * distance - ax) * ex + (y + dy * distance - ay) * ey
				if on >= 0 and on <= size then
					see(distance, ox, oy)
				end
			end
		end
		if radius > 0 then -- its two ends
			for _, point in { outline[i - 1], outline[i] } do
				local px, py = x - point[1], y - point[2]
				local b, c = px * dx + py * dy, px * px + py * py - radius * radius
				local d = b * b - c
				if d >= 0 and c > 0 then
					local distance = -b - math.sqrt(d)
					see(distance, (px + dx * distance) / radius, (py + dy * distance) / radius)
				end
			end
		end
	end
	if best >= length then
		return nil
	end
	local normal = Vector(0, ny, -nx)
	return { Distance = best, Position = from + way * best - normal * radius, Normal = normal, Material = Mock.Enum.Material.Grass }
end

-- client.floor(x, z): height of the ground there, or nil for a hole; flat and at 0 by default.
-- fakes: { ["Rig"] = module table } replace files of src/.
function Mock.client(fakes)
	local client = { now = 1000, bound = {}, warnings = {}, requests = {}, binds = {}, boundKeys = {}, preloaded = {}, later = {}, walls = nil, ground = true, tagged = {},
		floor = function(): number?
			return 0
		end, outline = nil, sea = nil, near = {} }
	local make, extend = Mock.make, Mock.extend
	local game = Instance.new("DataModel")
	local services = {}
	local function service(class, members)
		services[class] = extend(make(class, class, game), members or {})
		return services[class]
	end
	local workspace = extend(make("Workspace", "Workspace", game), {
		GetServerTimeNow = function()
			return client.now
		end,
		Spherecast = function(_, from, radius, direction)
			return Mock.meet(client, from, direction, radius)
		end,
		Raycast = function(_, from, direction, params)
			if params.IgnoreWater then
				client.ignored = params.FilterDescendantsInstances -- who is no wall
				if direction.X ~= 0 or direction.Z ~= 0 or client.outline then
					return Mock.meet(client, from, direction, 0)
				end
				return if client.ground then { Material = Mock.Enum.Material.Grass } else nil
			end
			local sea = client.sea -- height of the surface; not seen by a ray that starts under it
			return if sea and from.Y > sea and from.Y + direction.Y <= sea then { Material = Mock.Enum.Material.Water } else nil
		end,
		GetPartBoundsInBox = function()
			return client.near
		end,
	})
	make("Terrain", "Terrain", workspace)
	services.Workspace = workspace
	client.camera = make("Camera", "Camera", workspace, { CameraType = roblox.Enum.CameraType.Custom, FieldOfView = 70 })
	workspace.CurrentCamera = client.camera

	local players = service("Players", {
		GetPlayers = function(all)
			local list = {}
			for _, child in all:GetChildren() do
				table.insert(list, child)
			end
			return list
		end,
		GetPlayerFromCharacter = function(all, model)
			for _, child in all:GetChildren() do
				if child.Character == model then
					return child
				end
			end
			return nil
		end,
	})
	client.player = make("Player", "Moi", players)
	players.LocalPlayer = client.player
	client.ping = 0
	extend(client.player, {
		GetNetworkPing = function()
			return client.ping
		end,
	})
	make("PlayerGui", "PlayerGui", client.player)
	make("Backpack", "Backpack", client.player)
	make("PlayerScripts", "PlayerScripts", client.player)

	local run = service("RunService", {
		BindToRenderStep = function(_, name, priority, callback)
			client.bound[name] = { priority = priority, callback = callback }
		end,
		UnbindFromRenderStep = function(_, name)
			client.bound[name] = nil
		end,
	})
	service("GuiService")
	client.lastInput = Mock.Enum.UserInputType.Keyboard
	service("UserInputService", {
		GetLastInputType = function()
			return client.lastInput
		end,
	})
	service("SoundService")
	service("CollectionService", {
		GetTagged = function()
			return client.tagged
		end,
	})
	service("ContentProvider", {
		PreloadAsync = function(_, list)
			client.preloaded = list
		end,
	})
	service("ContextActionService", {
		BindAction = function(_, name, callback, _, ...)
			client.binds[name] = callback
			for _, key in { ... } do
				client.boundKeys[key] = name
			end
		end,
		UnbindAction = function(_, name)
			client.binds[name] = nil
			for key, action in client.boundKeys do
				if action == name then
					client.boundKeys[key] = nil
				end
			end
		end,
	})
	client.bag = true
	service("StarterGui", {
		GetCoreGuiEnabled = function()
			return client.bag
		end,
		SetCoreGuiEnabled = function(_, _, isOn)
			client.bag = isOn
		end,
	})

	-- the files of src/ as instances
	local files = {}
	local toolFiles = {} -- name of a tool -> its folder
	local function makeTool(path, name, parent) -- as Rojo and the place builder read its folder
		local tool = make("Tool", name, parent)
		for property, value in serde.decode("json", fs.readFile(path .. "/init.meta.json")).properties do
			tool[property] = value
		end
		return tool
	end
	local function mount(path, parent)
		for _, name in fs.readDir(path) do
			local full = path .. "/" .. name
			if name:match("%.tool$") then
				local tool = makeTool(full, name:sub(1, -6), parent)
				toolFiles[tool.Name] = full
				mount(full, tool)
			elseif fs.isDir(full) then
				mount(full, make("Folder", name, parent))
			elseif name:match("%.luau$") and not name:match("^init%.") then
				local class = if name:match("%.client") then "LocalScript" else "ModuleScript"
				files[make(class, (name:gsub("%.%a+%.luau$", ""):gsub("%.luau$", "")), parent)] = full
			elseif name:match("%.remote$") then
				extend(make("RemoteEvent", (name:gsub("%.remote$", "")), parent), {
					FireServer = function(_, ...)
						table.insert(client.requests, { ... })
					end,
				})
			end
		end
	end
	local storage = service("ReplicatedStorage")
	client.shared = make("Folder", "Transformation", storage)
	mount(SOURCE .. "ReplicatedStorage/Transformation", client.shared)
	client.scripts = make("LocalScript", "TransformationClient", client.player.PlayerScripts)
	mount(SOURCE .. "StarterPlayerScripts/TransformationClient", client.scripts)
	for name in fakes or {} do
		local parent = if name == "Fx" then client.scripts else client.shared
		if not parent:FindFirstChild(name) then
			make("ModuleScript", name, parent)
		end
	end

	extend(game, {
		GetService = function(_, name)
			return services[name] or error(`service {name} is not in the mock`)
		end,
		IsLoaded = function()
			return true
		end,
	})
	local environment = {
		game = game,
		workspace = workspace,
		Instance = Instance,
		UserSettings = function()
			return {
				GetService = function()
					return { SavedQualityLevel = { Value = 0 } }
				end,
			}
		end,
		RaycastParams = {
			new = function()
				return {}
			end,
		},
		os = {
			clock = function()
				return client.now
			end,
		},
		task = {
			spawn = function(callback, ...)
				callback(...)
			end,
			defer = function(callback, ...)
				callback(...)
			end,
			delay = function(seconds, callback, ...)
				table.insert(client.later, { at = client.now + seconds, callback = callback, arguments = { ... } })
			end,
		},
		warn = function(...)
			table.insert(client.warnings, table.concat({ ... }, " "))
		end,
		typeof = function(value)
			return if type(value) == "table" and state[value] then "Instance" else typeof(value)
		end,
	}
	for name, value in roblox do
		if environment[name] == nil then
			environment[name] = value
		end
	end
	environment.Enum, environment.CFrame = Mock.Enum, Mock.CFrame
	local loaded = {}
	function environment.require(module)
		local name = state[module].Name
		if fakes and fakes[name] then
			return fakes[name]
		end
		if loaded[module] == nil then
			local own = setmetatable({ script = module }, { __index = environment })
			local code = fs.readFile(files[module] or error(`no file for {name}`))
			local scope = setmetatable({}, { __index = own })
			for key, value in environment do
				scope[key] = value
			end
			scope.script = module
			loaded[module] = luau.load(code, { debugName = name, environment = scope, injectGlobals = true })()
		end
		return loaded[module]
	end
	client.game, client.workspace, client.run = game, workspace, run

	local function act(input) -- the keys bound with ContextActionService
		local name = client.boundKeys[input.KeyCode]
		if name then
			client.binds[name](name, input.UserInputState, input)
		end
	end

	-- What the server does with a tool: a copy in the bag, whose script then runs.
	function client.give(name)
		local tool = makeTool(assert(toolFiles[name], `no tool {name}`), name, client.player.Backpack)
		mount(toolFiles[name], tool)
		for _, item in tool:GetChildren() do
			if item:IsA("LocalScript") then
				environment.require(item)
			end
		end
		return tool
	end

	-- The inventory bar of Roblox: the same tool again puts it away. kind: what it was chosen with.
	function client.choose(tool, kind)
		client.lastInput = Mock.Enum.UserInputType[kind or "Keyboard"]
		local humanoid = client.player.Character.Humanoid
		local isHeld = tool.Parent == client.player.Character
		humanoid:UnequipTools()
		if not isHeld and client.bag then
			humanoid:EquipTool(tool)
		end
	end

	-- A finger, a button of the mouse or of a gamepad: input = client.press(type, key, isProcessed) ; client.release(input)
	function client.press(kind, code, isProcessed, item)
		local input = make("InputObject", "InputObject", nil, {
			UserInputType = Mock.Enum.UserInputType[kind],
			KeyCode = if code then Mock.Enum.KeyCode[code] else Mock.Enum.KeyCode.Unknown,
			UserInputState = Mock.Enum.UserInputState.Begin,
		})
		client.lastInput = input.UserInputType
		if item then
			state[item].events.InputBegan:Fire(input)
		end
		act(input)
		-- the default controls bind the right trigger to the tools (BindActivate): the engine always calls it processed
		state[services.UserInputService].events.InputBegan:Fire(input, isProcessed == true or item ~= nil or code == "ButtonR2")
		local held = client.player.Character and client.player.Character:FindFirstChildOfClass("Tool")
		if held and not isProcessed and not item and (kind == "MouseButton1" or code == "ButtonR2") then -- the tool in the hand hears it too
			state[held].events.Activated:Fire()
		end
		return input
	end
	function client.release(input)
		input.UserInputState = Mock.Enum.UserInputState.End
		act(input)
		state[services.UserInputService].events.InputEnded:Fire(input, false)
	end
	client.require = environment.require
	function client.module(name)
		return environment.require(client.scripts:FindFirstChild(name) or client.shared:FindFirstChild(name))
	end

	-- The modules of the real server, by name. parts: those that are replaced; players: the service of the same name.
	function client.serve(parts, players)
		local nodes, done = {}, {}
		local function node(path, parent)
			nodes[path] = nodes[path] or setmetatable({ path = path, Parent = parent }, {
				__index = function(self, name)
					return node(path .. "/" .. name, self)
				end,
			})
			return nodes[path]
		end
		local root = node(SOURCE .. "ServerScriptService/Transformation")
		local function load(item)
			if type(item) ~= "table" or not rawget(item, "path") then
				return environment.require(item)
			end
			local name = item.path:match("[^/]+$")
			if parts[name] then
				return parts[name]
			end
			if done[name] == nil then
				local scope = {}
				for key, value in environment do
					scope[key] = value
				end
				scope.script, scope.require, scope.warn = item, load, error
				scope.OverlapParams = { new = function()
					return {}
				end }
				scope.game = { GetService = function(_, service)
					return if service == "Players" then players else game:GetService(service)
				end }
				done[name] = luau.load(fs.readFile(item.path .. ".luau"), { debugName = name, environment = scope, injectGlobals = true })()
			end
			return done[name]
		end
		return function(name)
			return load(root[name])
		end
	end

	-- One frame: undo, the camera scripts of the game, our step. orbit() is the player's own camera.
	client.look = Mock.CFrame.lookAt(roblox.Vector3.new(0, 9, 12), roblox.Vector3.new(0, 5, 0))
	client.focus = roblox.CFrame.new(0, 5, 0)
	client.plain = client.look
	client.camera.CFrame = client.look
	client.drift = 0
	local function readBack() -- the default controls, the default camera and the physics must all find the player's own frame
		client.drift = math.max(client.drift, (client.camera.CFrame.Position - client.plain.Position).Magnitude,
			(client.camera.CFrame.LookVector - client.plain.LookVector).Magnitude, math.abs(client.camera.FieldOfView - 70))
	end
	function client.frame(dt)
		client.now += dt
		for i = #client.later, 1, -1 do -- task.delay
			if client.later[i].at <= client.now then
				local entry = table.remove(client.later, i)
				entry.callback(unpack(entry.arguments))
			end
		end
		local steps = {}
		for _, entry in client.bound do
			table.insert(steps, entry)
		end
		table.insert(steps, { priority = 100, callback = readBack })
		table.insert(steps, {
			priority = 200,
			callback = function()
				readBack()
				client.plain = client.look
				client.camera.CFrame = client.look
				client.camera.Focus = client.focus
			end,
		})
		table.sort(steps, function(a, b)
			return a.priority < b.priority
		end)
		for _, entry in steps do
			entry.callback(dt)
		end
		state[run].events.PreRender:Fire(dt)
		state[run].events.PreSimulation:Fire(dt)
		readBack()
		state[run].events.PostSimulation:Fire(dt)
	end

	-- An animation that plays, like those of the default Animate script.
	function client.track(speed)
		local track = { IsPlaying = true, Speed = speed }
		function track:AdjustSpeed(value)
			self.Speed = value
		end
		return track
	end

	-- An R15 body with an accessory, a face, particles and a light.
	function client.character(who)
		local model = make("Model", who.Name, nil)
		local root = make("Part", "HumanoidRootPart", model, { CFrame = roblox.CFrame.new(0, 3, 0), Transparency = 1 })
		extend(make("Humanoid", "Humanoid", model, { HipHeight = 2, RigType = roblox.Enum.HumanoidRigType.R15, CameraOffset = roblox.Vector3.new(0, 0.25, 0), WalkSpeed = 16, AutoRotate = true, MoveDirection = roblox.Vector3.zero }), {
			states = {},
			GetStateEnabled = function(humanoid, which)
				return humanoid.states[which] ~= false
			end,
			SetStateEnabled = function(humanoid, which, isOn)
				humanoid.states[which] = isOn
			end,
			GetState = function(humanoid)
				return state[humanoid].state or Mock.Enum.HumanoidStateType.Running
			end,
			ChangeState = function(humanoid, to)
				state[humanoid].state = to
			end,
			Move = function(humanoid, direction)
				state[humanoid].values.MoveDirection = direction
			end,
			UnequipTools = function()
				for _, child in model:GetChildren() do
					if child:IsA("Tool") then
						child.Parent = who.Backpack
					end
				end
			end,
			EquipTool = function(_, tool)
				tool.Parent = model
			end,
		})
		client.tracks = { client.track(1) }
		extend(make("Animator", "Animator", model.Humanoid), {
			GetPlayingAnimationTracks = function()
				return client.tracks
			end,
		})
		for _, name in { "Head", "UpperTorso", "LowerTorso", "LeftUpperArm", "RightUpperArm" } do
			make("MeshPart", name, model, { CastShadow = name ~= "Head", LocalTransparencyModifier = if name == "LowerTorso" then 0.25 else 0 })
		end
		make("Decal", "face", model.Head)
		make("ParticleEmitter", "Sparkle", make("Attachment", "Spot", model.UpperTorso))
		make("PointLight", "Glow", root, { Enabled = true })
		make("Part", "Handle", make("Accessory", "Hat", model))
		model.Parent = workspace
		who.Character = model
		state[who].events.CharacterAdded:Fire(model)
		return model
	end
	return client
end

return Mock
