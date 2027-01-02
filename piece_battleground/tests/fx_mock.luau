-- A small world for the real effect modules: instances that refuse unknown properties, rays on a drawn ground, particles that live and
-- die. mock.world(options) -> world; world.dump() gives everything visible, for the offline pictures of tools/preview_fx.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")

local Vector3, Color3, Enum = roblox.Vector3, roblox.Color3, roblox.Enum
-- CFrame.lookAt of lune looks at the mirror image of the target; in Roblox the front (-Z) looks at the target itself.
local CFrame = setmetatable({
	lookAt = function(at, target)
		local look = (target - at).Unit
		return roblox.CFrame.new(at) * roblox.CFrame.fromOrientation(math.asin(look.Y), math.atan2(-look.X, -look.Z), 0)
	end,
}, { __index = roblox.CFrame })
local TOOLS = process.env.TOOLS or "/tmp/claude-0/s/791550625914/scratchpad/tools"
local mock = { CFrame = CFrame }

local classes = {} -- class -> { super, members }
for _, class in serde.decode("json", fs.readFile(TOOLS .. "/api.json")).Classes do
	local members = {}
	for _, member in class.Members do
		if member.MemberType == "Property" then
			members[member.Name] = true
		end
	end
	classes[class.Name] = { super = class.Superclass, members = members }
end
local function inherits(class, wanted)
	while classes[class] do
		if class == wanted then
			return true
		end
		class = classes[class].super
	end
	return false
end
local function hasProperty(class, key)
	while classes[class] do
		if classes[class].members[key] then
			return true
		end
		class = classes[class].super
	end
	return false
end

local DEFAULTS = {
	ParticleEmitter = { Enabled = true, Rate = 20, Lifetime = roblox.NumberRange.new(5, 10), Brightness = 1, Drag = 0, Acceleration = Vector3.zero, Transparency = roblox.NumberSequence.new(0), Size = roblox.NumberSequence.new(1), Speed = roblox.NumberRange.new(5), Rotation = roblox.NumberRange.new(0), RotSpeed = roblox.NumberRange.new(0), SpreadAngle = roblox.Vector2.new(0, 0), Color = roblox.ColorSequence.new(Color3.new(1, 1, 1)), ZOffset = 0 },
	Beam = { Enabled = true, TextureSpeed = 1, TextureLength = 1, CurveSize0 = 0, CurveSize1 = 0, Brightness = 1 }, Part = { Size = Vector3.new(4, 1, 2), CFrame = CFrame.new(), Transparency = 0 }, MeshPart = { Size = Vector3.one, CFrame = CFrame.new(), Transparency = 0, TextureID = "" },
	Attachment = { WorldCFrame = CFrame.new() }, Decal = { Transparency = 0 }, PointLight = { Enabled = true, Brightness = 1 },
}

function mock.world(options)
	local o = options or {}
	local world = { now = 0, created = 0, raycasts = 0, particles = {}, peak = 0, warnings = {}, mode = "", alive = {} }
	local Instance = {}
	local meta = {}
	function meta.__index(self, key)
		if Instance[key] then
			return Instance[key]
		end
		local data = rawget(self, "_data")
		if key == "Parent" then
			return rawget(self, "_parent")
		elseif key == "Position" and data.CFrame then
			return data.CFrame.Position
		elseif key == "WorldPosition" then
			return data.WorldCFrame.Position
		elseif data[key] ~= nil then
			return data[key]
		end
		return Instance.FindFirstChild(self, key)
	end
	function meta.__newindex(self, key, value)
		if rawget(self, "_destroyed") and key ~= "Parent" then
			error(`{self.ClassName} {self.Name}: {key} set after Destroy`, 2)
		end
		if key == "Parent" then
			local old = rawget(self, "_parent")
			if old then
				table.remove(old._children, table.find(old._children, self))
			end
			rawset(self, "_parent", value)
			if value then
				table.insert(value._children, self)
			end
			return
		end
		if key == "WorldPosition" then
			key, value = "WorldCFrame", CFrame.new(value)
		elseif not hasProperty(self.ClassName, key) then
			error(`{self.ClassName} has no property {key}`, 2)
		end
		if typeof(value) == "number" and value ~= value then
			error(`{self.ClassName}.{key} is not a number`, 2)
		elseif (key == "CFrame" or key == "WorldCFrame") and value.Position.X ~= value.Position.X or key == "Size" and typeof(value) == "Vector3" and value.X ~= value.X then
			error(`{self.ClassName}.{key} is not a number`, 2)
		elseif key == "Transparency" and typeof(value) == "number" and (value < -1e-6 or value > 1 + 1e-6) then
			error(`{self.ClassName}.Transparency = {value}`, 2)
		end
		self._data[key] = value
	end

	local function new(class, props)
		assert(classes[class], "unknown class " .. class)
		world.created += 1
		local self = setmetatable({ _data = { ClassName = class, Name = class }, _children = {} }, meta)
		for key, value in DEFAULTS[class] or {} do
			self._data[key] = value
		end
		for key, value in props or {} do
			self[key] = value
		end
		return self
	end
	world.new = new
	function Instance.IsA(self, class)
		return inherits(self.ClassName, class)
	end
	function Instance.GetChildren(self)
		return table.clone(self._children)
	end
	function Instance.GetDescendants(self)
		local out = {}
		local function walk(item)
			for _, child in item._children do
				table.insert(out, child)
				walk(child)
			end
		end
		walk(self)
		return out
	end
	local function first(self, deep, test)
		for _, child in if deep then self:GetDescendants() else self._children do
			if test(child) then
				return child
			end
		end
		return nil
	end
	function Instance.FindFirstChild(self, name, deep)
		return first(self, deep, function(child)
			return child._data.Name == name
		end)
	end
	function Instance.FindFirstChildWhichIsA(self, class, deep)
		return first(self, deep, function(child)
			return child:IsA(class)
		end)
	end
	function Instance.WaitForChild(self, name)
		return Instance.FindFirstChild(self, name) or error(name .. " is missing")
	end
	function Instance.IsDescendantOf(self, other)
		local up = rawget(self, "_parent")
		while up do
			if up == other then
				return true
			end
			up = rawget(up, "_parent")
		end
		return false
	end
	function Instance.ClearAllChildren(self)
		for _, child in self:GetChildren() do
			child:Destroy()
		end
	end
	function Instance.Destroy(self)
		self:ClearAllChildren()
		self.Parent = nil
		rawset(self, "_destroyed", true)
	end
	function Instance.Clone(self)
		local twin = new(self.ClassName)
		for key, value in self._data do
			twin._data[key] = value
		end
		for _, child in self._children do
			child:Clone().Parent = twin
		end
		return twin
	end

	-- particles: enough physics to count them and to draw them
	local chance = o.seed or 7
	local function roll(a, b)
		chance = (chance * 1103515245 + 12345) % 2147483648
		return a + (b - a) * chance / 2147483648
	end
	local DIRECTIONS = { Top = Vector3.yAxis, Front = -Vector3.zAxis, Bottom = -Vector3.yAxis, Back = Vector3.zAxis, Left = -Vector3.xAxis, Right = Vector3.xAxis }
	function Instance.Emit(self, count)
		assert(self:IsA("ParticleEmitter") and count > 0 and count % 1 == 0, "bad Emit")
		local frame = self.Parent.WorldCFrame
		for _ = 1, count do
			local turn = CFrame.Angles(math.rad(roll(-1, 1) * self.SpreadAngle.Y), 0, math.rad(roll(-1, 1) * self.SpreadAngle.X))
			if self.EmissionDirection ~= Enum.NormalId.Top then
				turn = CFrame.Angles(math.rad(roll(-1, 1) * self.SpreadAngle.Y), math.rad(roll(-1, 1) * self.SpreadAngle.X), 0)
			end
			local way = frame.Rotation * (turn * DIRECTIONS[self.EmissionDirection.Name])
			table.insert(world.particles, { from = self, born = world.now, life = if o.longest then self.Lifetime.Max else roll(self.Lifetime.Min, self.Lifetime.Max), at = frame.Position, hung = frame.Position, velocity = way * roll(self.Speed.Min, self.Speed.Max), turn = roll(self.Rotation.Min, self.Rotation.Max), spin = roll(self.RotSpeed.Min, self.RotSpeed.Max) })
		end
	end
	function Instance.Clear(self)
		for i = #world.particles, 1, -1 do
			if world.particles[i].from == self then
				table.remove(world.particles, i)
			end
		end
	end
	function world.step(dt)
		world.now += dt
		for i = #world.particles, 1, -1 do
			local p = world.particles[i]
			if world.now - p.born >= p.life or rawget(p.from, "_destroyed") then
				world.particles[i] = world.particles[#world.particles]
				table.remove(world.particles)
			else
				p.velocity = p.velocity * 2 ^ (-p.from.Drag * dt) + p.from.Acceleration * dt
				p.at += p.velocity * dt
				if p.from._data.LockedToPart then -- goes with the place it came from
					local now = p.from.Parent.WorldCFrame.Position
					p.at += now - p.hung
					p.hung = now
				end
			end
		end
		world.peak = math.max(world.peak, #world.particles)
	end

	-- the island: a slope, a step, the sea
	local terrain = new("Terrain", { Name = "Terrain" })
	function Instance.GetMaterialColor()
		return Color3.fromRGB(106, 127, 63)
	end
	local camera = new("Camera", { FieldOfView = 70, CFrame = CFrame.lookAt(Vector3.new(0, 12, 26), Vector3.new(0, 5, 0)) })
	local workspace = new("Workspace", { Name = "Workspace" })
	workspace._data.CurrentCamera, workspace._data.Terrain, workspace._data.Gravity = camera, terrain, 196.2
	terrain.Parent, camera.Parent = workspace, workspace
	local height = o.height or function()
		return 0, false
	end
	function Instance.Raycast(_, from, way, params)
		world.raycasts += 1
		assert(params.FilterDescendantsInstances, "no filter")
		local wall = o.wall -- { z, half, top, color }: a plane that faces +Z
		if wall and from.Z > wall.z and from.Z + way.Z <= wall.z then
			local at = from + way * ((from.Z - wall.z) / -way.Z)
			if math.abs(at.X) <= wall.half and at.Y <= wall.top and at.Y >= 0 then
				world.brick = world.brick or new("Part", { Name = "Wall", Color = wall.color or Color3.fromRGB(150, 110, 90) })
				return { Position = at, Normal = Vector3.zAxis, Distance = (at - from).Magnitude, Instance = world.brick, Material = Enum.Material.Brick }
			end
		end
		local y, isWater = height(from.X, from.Z)
		if y and y <= from.Y and y >= from.Y + way.Y then
			return { Position = Vector3.new(from.X, y, from.Z), Normal = Vector3.yAxis, Distance = from.Y - y, Instance = terrain, Material = if isWater then Enum.Material.Water else Enum.Material.Grass }
		end
		return nil
	end

	local listeners = {}
	world.listeners = listeners
	local heartbeat = {
		Connect = function(_, f)
			listeners[f] = true
			return { Disconnect = function()
				listeners[f] = nil
			end }
		end,
	}
	function world.heartbeat(dt)
		for f in table.clone(listeners) do
			f(dt)
		end
	end

	local replicated = new("ReplicatedStorage", { Name = "ReplicatedStorage" })
	local shared = new("Folder", { Name = "Transformation" })
	shared.Parent = replicated
	world.shared = shared
	local services = {
		ReplicatedStorage = replicated, Workspace = workspace, RunService = { Heartbeat = heartbeat }, GuiService = { ReducedMotionEnabled = false },
		Players = { GetPlayers = function()
			return {}
		end }, CollectionService = { GetTagged = function()
			return {}
		end },
	}
	world.services = services
	local game = new("DataModel", { Name = "game" })
	replicated.Parent, workspace.Parent = game, game
	function Instance.GetService(_, name)
		return services[name] or error("service " .. name)
	end
	function Instance.IsLoaded()
		return true
	end

	local src = o.src or "src"
	local loaded = {}
	local env
	local function load(script)
		local path = script._data.Name .. ""
		local file = rawget(script, "_file")
		if loaded[file] == nil then
			local own = table.clone(env)
			own.script = script
			loaded[file] = luau.load(fs.readFile(file), { debugName = path, environment = own })()
		end
		return loaded[file]
	end
	local function module(parent, name, file)
		local item = new("ModuleScript", { Name = name })
		rawset(item, "_file", file)
		item.Parent = parent
		return item
	end
	for _, name in { "Config", "Timeline", "Rig", "Poses", "Strikes" } do
		module(shared, name, `{src}/ReplicatedStorage/Transformation/{name}.luau`)
	end
	local attacks = new("Folder", { Name = "Attacks" }) -- Rig.luau reads the poses of the special attacks there
	attacks.Parent = shared
	module(attacks, "KongGun", `{src}/ReplicatedStorage/Transformation/Attacks/KongGun.luau`)
	local client = new("Folder", { Name = "TransformationClient" })
	local home = `{src}/StarterPlayerScripts/TransformationClient`
	local fx = module(client, "Fx", home .. "/Fx.luau")
	local kit = new("Folder", { Name = "FxKit" })
	kit.Parent = client
	for _, file in fs.readDir(home .. "/FxKit") do
		module(kit, string.gsub(file, "%.luau$", ""), home .. "/FxKit/" .. file)
	end
	env = {
		Vector3 = Vector3, Vector2 = roblox.Vector2, CFrame = CFrame, Color3 = Color3, Enum = Enum, NumberRange = roblox.NumberRange, NumberSequence = roblox.NumberSequence,
		NumberSequenceKeypoint = roblox.NumberSequenceKeypoint, ColorSequence = roblox.ColorSequence, ColorSequenceKeypoint = roblox.ColorSequenceKeypoint,
		Instance = { new = new }, RaycastParams = { new = function()
			return {}
		end },
		Random = { new = function()
			return {
				NextNumber = function(_, a, b)
					return roll(a or 0, b or 1)
				end,
				NextUnitVector = function()
					local y, turn = roll(-1, 1), roll(0, 2 * math.pi)
					local flat = math.sqrt(math.max(1 - y * y, 0))
					return Vector3.new(flat * math.cos(turn), y, flat * math.sin(turn))
				end,
				NextInteger = function(_, a, b)
					return math.min(math.floor(roll(a, b + 1)), b)
				end,
			}
		end },
		game = game, require = load, workspace = workspace,
		warn = function(...)
			table.insert(world.warnings, table.concat({ ... }, " "))
		end,
	}
	world.game, world.workspace, world.camera = game, workspace, camera
	world.Fx, world.Timeline, world.Config = load(fx), load(shared.Timeline), load(shared.Config)

	-- what the import leaves in the place. lying: shapes with Z up, as some importers give them
	function world.import(lying)
		local assets = new("Folder", { Name = "FxAssets" })
		for name, size in { Ring = Vector3.new(10, 0.26, 10), Wall = Vector3.new(10.68, 1.99, 10.63), Pulse = Vector3.new(9.95, 0.12, 9.81), Lens = Vector3.new(9.87, 5, 0.06), SwirlR = Vector3.new(1.08, 5, 0.53), SwirlL = Vector3.new(1.08, 5, 0.53), PuffA = Vector3.new(8.6, 8.34, 8.6), PuffB = Vector3.new(8.53, 7.62, 8.96), RockA = Vector3.new(1.48, 1.12, 1.14), RockB = Vector3.new(1.55, 1.18, 1.28), Fold = Vector3.new(2.76, 0.79, 2.67) } do
			new("MeshPart", { Name = "FX_" .. name, Size = if lying then Vector3.new(size.X, size.Z, size.Y) * 2 else size, TextureID = "rbxassetid://9" }).Parent = assets
		end
		for _, name in { "Smoke", "Dust", "DustB", "Trunk", "CurlR", "CurlL", "RibbonA", "RibbonB", "Whip", "Wind", "Glow", "Ink", "Ember", "Crack", "CrackStrip", "Shock", "Flash", "White", "Spikes", "Nova", "Shard" } do
			new("MeshPart", { Name = "TEX_" .. name, TextureID = "TEX_" .. name }).Parent = assets
		end
		assets.Parent = shared
	end

	-- an avatar that stands at the origin and a body with a bounce
	local character = new("Model", { Name = "Joueur" })
	character.Parent = workspace
	local root = new("Part", { Name = "HumanoidRootPart", Size = Vector3.new(2, 2, 1), CFrame = CFrame.new(0, 3, 0) })
	root._data.AssemblyLinearVelocity = Vector3.zero
	root.Parent = character
	for name, at in { Head = Vector3.new(0, 4.6, 0), UpperTorso = Vector3.new(0, 3.2, 0), LeftHand = Vector3.new(-1.5, 2, 0), RightHand = Vector3.new(0.4, 4.2, -1), RightLowerArm = Vector3.new(1.4, 3.6, -0.6), LeftLowerArm = Vector3.new(-1.5, 2.8, 0) } do
		new("Part", { Name = name, CFrame = CFrame.new(at) }).Parent = character
	end
	world.character, world.root = character, root
	local PLACES = { Ground = Vector3.zero, Chest = Vector3.new(0, 5.6, -0.4), Head = Vector3.new(0, 8, -0.3), LeftShoulder = Vector3.new(-2.1, 6.6, 0), RightShoulder = Vector3.new(2.1, 6.6, 0), LeftElbow = Vector3.new(-4, 6.4, -0.6), RightElbow = Vector3.new(4, 5.8, -1.4), LeftFist = Vector3.new(-4.3, 8.6, -1), RightFist = Vector3.new(4.2, 5.4, -4), LeftFoot = Vector3.new(-1.7, 0.4, 0), RightFoot = Vector3.new(1.7, 0.4, 0), Back = Vector3.new(0, 5.6, 1) }
	function world.rig()
		local rig = { landed = 0, model = new("Model", { Name = "Fighter_Joueur" }), places = o.places or PLACES, hop = 0, scale = 1, room = math.huge }
		for _, name in { "Arm_R_Transformed", "Arm_L_Transformed", "Leg_R_Transformed", "Leg_L_Transformed" } do
			new("MeshPart", { Name = name }).Parent = rig.model
		end
		new("MeshPart", { Name = "Ink_Limbs", Color = Color3.fromRGB(22, 13, 16), Material = Enum.Material.SmoothPlastic }).Parent = rig.model
		rig.model.Parent = workspace
		function rig.Point(_, name)
			assert(not rig.dead, "Point after Destroy")
			local y = root.CFrame.Position.Y - 3
			return root.CFrame.Rotation + Vector3.new(root.CFrame.Position.X, y, root.CFrame.Position.Z) + root.CFrame.Rotation * (assert(rig.places[name], name) * rig.scale) + Vector3.new(0, if rig.isLight and string.find(name, "Fist") then 0.7 + 0.36 * rig.hop else rig.hop, 0) -- the giant fists hardly follow a dip
		end
		function rig.Play(_, t) -- hovers, and touches the ground for an instant at each landing of Timeline, then at each IdlePeriod
			rig.scale = 0.66 + 0.34 * world.Timeline.growth(t).scale
			local times, last, next = world.Timeline.LANDINGS, -1, 99
			local count = 0
			for _, at in times do
				if at <= t then
					count, last = count + 1, at
				else
					next = math.min(next, at)
				end
			end
			if next == 99 then
				local period = world.Config.Animation.IdlePeriod
				local more = math.floor((t - last) / period)
				count, last = count + more, last + more * period
				next = last + period
			end
			rig.isLight = t >= 5.3
			rig.hop = if t < 5 then 0 else 1.1 * world.Timeline.smooth(0, 0.38, t - last) * world.Timeline.smooth(0, 0.12, next - t)
			if count ~= (rig.beat or count) then
				rig.landed += 1
			end
			rig.beat = count
			for name in rig.swing or {} do
				rig.places[name] = o.places and o.places[name] or PLACES[name]
			end
			rig.swing = nil
		end
		-- The giant fist goes around the chest in the last 0.07 s before the blow: from behind the shoulder, over the front, to the other side.
		function rig.Swing(_, index, age)
			local at = world.Config.Strike.Hits[index].At
			local name = world.Config.Effects.StrikeFists[index]
			local side = if name == "RightFist" then 1 else -1
			local x = world.Timeline.smooth(at - 0.07, at + 0.005, age)
			local angle = math.rad(-40 + 165 * x) -- 0: outward, 90: in front
			rig.places = table.clone(rig.places)
			rig.places[name] = Vector3.new(side * 6 * math.cos(angle), 7.6 - 1.6 * x, -6.4 * math.sin(angle))
			rig.swing = { [name] = true }
		end
		-- The body of a Kong Gun, `age` seconds after its start: places read on the real one (Attacks/KongGun.luau) at these times.
		local JOINTS = { "RightShoulder", "RightElbow", "RightFist", "Chest", "Head", "LeftShoulder", "LeftElbow", "LeftFist", "LeftFoot", "RightFoot" }
		local PUNCH = {
			{ 0, { 1.2, 6.2, -0.6 }, { 2.1, 5.9, -2 }, { 2.1, 5.9, -4.2 }, { -0.3, 5.1, -0.5 }, { 0.3, 7.2, -1.5 }, { -1.4, 8, -0.4 }, { -3.9, 9.6, 1 }, { -2.2, 8, -0.7 }, { 0.1, 1.4, -1 }, { 0.9, 1.2, -1 } },
			{ 0.05, { 1.1, 5.9, -0.7 }, { 2.2, 5.4, -2 }, { 2.1, 5.5, -4.1 }, { -0.4, 4.9, -0.3 }, { 0.1, 7.1, -1.5 }, { -1.4, 7.7, -0.1 }, { -4, 9.2, 1.2 }, { -2.8, 8.3, -1.3 }, { -0.2, 1.3, -0.9 }, { 0.8, 1.3, -0.9 } },
			{ 0.1, { 0.5, 5.4, -1.2 }, { 1.6, 4.4, -2 }, { 1.3, 4.1, -4 }, { -0.5, 4.6, 0 }, { -0.7, 6.8, -1.3 }, { -1.2, 7.2, 0.7 }, { -3.6, 7.7, 1.5 }, { -4.9, 9.1, 0.7 }, { -0.7, 1.8, -0.7 }, { 0.4, 2, -0.9 } },
			{ 0.2, { -0.5, 5.5, -1.2 }, { 0.5, 4.1, -1.5 }, { 0.6, 3, -3.3 }, { -0.7, 4.7, 0.5 }, { -1.6, 6.7, -0.4 }, { -1.3, 7.5, 1.6 }, { -3.4, 8.2, 2.8 }, { -4.7, 9.6, 3.7 }, { -1, 2.2, -0.6 }, { 0.3, 2.5, -1 } },
			{ 0.3, { -0.8, 5.1, -1.3 }, { 0.1, 3.7, -1.5 }, { 0.3, 2.4, -3.2 }, { -0.7, 4.5, 0.5 }, { -1.9, 6.5, -0.3 }, { -1.4, 7.5, 1.5 }, { -2.9, 8.5, 2.7 }, { -3.8, 9.7, 3.7 }, { -1.2, 1.8, -0.2 }, { 0.8, 1.9, -0.9 } },
			{ 0.4, { -0.7, 4.4, -1.6 }, { 0.4, 3.1, -1.8 }, { 0.1, 2, -3.5 }, { -0.7, 3.9, 0.4 }, { -1.8, 5.9, -0.6 }, { -1.4, 7.1, 1.2 }, { -2.5, 8.3, 2.2 }, { -3.1, 9.4, 3 }, { -1.7, 0.6, 0.3 }, { 1.6, 0.6, -0.5 } },
			{ 0.5, { 0.3, 3.4, -2.9 }, { 1.7, 2.4, -3.3 }, { 0.8, 1.6, -5.1 }, { -0.3, 3.5, -0.7 }, { -0.7, 5, -2.4 }, { -0.4, 6.3, -1 }, { -1.4, 7.4, -0.1 }, { -2.1, 8.3, 0.6 }, { -1.9, 0.3, 0.7 }, { 1.8, 0.3, 0 } },
			{ 0.55, { 1.1, 2.5, -3.1 }, { 2.5, 1.8, -3.8 }, { 1.5, 1.5, -5.7 }, { -0.1, 3.1, -0.8 }, { -0.1, 3.8, -2.9 }, { -0.1, 5.2, -1.8 }, { -1.2, 6.4, -1.1 }, { -2, 7.3, -0.6 }, { -1.2, 1.4, 3.2 }, { 1.2, 1.1, 2.9 } },
			{ 0.667, { 1.4, 2.1, -3 }, { 2.8, 1.5, -3.7 }, { 2, 1.3, -5.7 }, { 0.3, 3, -0.7 }, { 0.3, 3.4, -2.9 }, { 0.6, 5.3, -2.6 }, { 0.1, 5.6, -4.2 }, { -0.1, 5.6, -5.5 }, { -0.9, 1.8, 4.4 }, { 0.9, 1.7, 3.9 } },
			{ 0.7, { 1.5, 2.2, -2.8 }, { 3, 1.6, -3.5 }, { 2.4, 1.5, -5.5 }, { 0.3, 3, -0.7 }, { 0.5, 3.4, -2.9 }, { 0.1, 5.1, -2.9 }, { -0.1, 5.2, -4.7 }, { -0.2, 5.1, -6.2 }, { -0.9, 1.8, 4.5 }, { 0.9, 1.8, 3.9 } },
			{ 0.717, { 1.6, 2.3, -2.4 }, { 3.2, 1.7, -2.8 }, { 3.2, 1.5, -4.9 }, { 0.2, 2.9, -0.5 }, { 0.5, 3.3, -2.7 }, { -0.4, 4.8, -3 }, { -0.4, 4.7, -4.6 }, { -0.2, 4.1, -8.2 }, { -1, 1.8, 4.5 }, { 0.9, 1.8, 3.8 } },
			{ 0.733, { 1.6, 2.3, -1.8 }, { 3.3, 1.8, -1.8 }, { 4, 1.6, -3.7 }, { 0.1, 2.8, -0.2 }, { 0.5, 3.2, -2.4 }, { -1, 4.5, -3 }, { -0.8, 4.3, -4.4 }, { 0.1, 3.6, -9.8 }, { -1, 1.8, 4.5 }, { 0.9, 1.9, 3.7 } },
			{ 0.75, { 1.6, 2.5, -1.4 }, { 3.2, 2, -1.3 }, { 4.3, 1.7, -3 }, { 0, 2.7, -0.1 }, { 0.5, 3.2, -2.3 }, { -1.3, 4.3, -3 }, { -1, 4.1, -4.4 }, { 0.4, 3.6, -10 }, { -1, 1.8, 4.5 }, { 0.9, 1.9, 3.7 } },
			{ 0.8, { 1.6, 2.6, -1.1 }, { 3.1, 2.1, -0.6 }, { 5.1, 2.4, -1 }, { 0, 2.7, -0.1 }, { 0.5, 3.3, -2.2 }, { -1.5, 4.3, -3.1 }, { -1.1, 4.1, -4.4 }, { 0.4, 3.5, -9.8 }, { -1, 1.8, 4.5 }, { 0.9, 2, 3.4 } },
			{ 0.85, { 1.5, 3.7, -0.8 }, { 3, 3.4, -0.1 }, { 4.4, 4.2, 1.1 }, { 0, 3, -0.3 }, { 0.6, 4, -2.1 }, { -2, 4.5, -3.1 }, { -1.5, 4.3, -4.4 }, { 0.8, 3.4, -9.9 }, { -1, 1.7, 4.5 }, { 0.9, 2, 2.9 } },
			{ 0.875, { 1.1, 4.5, -0.6 }, { 2.3, 4.9, 0.5 }, { 3.1, 5.9, 2.1 }, { 0, 3.1, -0.4 }, { 0.5, 4.7, -2 }, { -2, 4.4, -3.2 }, { -1.2, 4.1, -4.4 }, { 1.9, 2.9, -9.3 }, { -1, 1.7, 4.3 }, { 0.9, 1.9, 2.5 } },
			{ 0.9, { 0.3, 5.2, -0.4 }, { 1, 6.2, 0.8 }, { 1, 7.2, 2.5 }, { 0, 3.4, -0.6 }, { 0.4, 5.3, -1.9 }, { -1.3, 4.3, -3.5 }, { -0.4, 3.9, -4.6 }, { 2.9, 2.2, -8.5 }, { -1, 1.6, 4 }, { 0.8, 1.7, 2 } },
			{ 0.95, { -0.8, 5.9, -0.6 }, { -1.4, 7.2, 0.3 }, { -3, 6.8, 1.7 }, { 0, 3.8, -0.9 }, { 0.2, 6, -1.7 }, { -0.2, 4.9, -3.6 }, { 0.9, 3.8, -4.4 }, { 3.9, 0.8, -6.7 }, { -1, 1.5, 3 }, { 0.7, 1.2, 1 } },
			{ 1.05, { -0.6, 6, 0.1 }, { -0.9, 7.1, 1.4 }, { -2.3, 7.3, 3 }, { -0.1, 3.9, -0.7 }, { 0.2, 6.4, -1.4 }, { -0.5, 5.4, -2.4 }, { 1.5, 4.2, -4 }, { 4, 3.9, -5.6 }, { -1.1, 0.3, -0.3 }, { 0.9, 0.2, 0.2 } },
			{ 1.25, { 0.9, 5.9, 0.3 }, { 2.2, 5.6, -0.7 }, { 3, 5.5, -2.7 }, { -0.3, 4.9, -0.4 }, { 0.2, 7, -1 }, { -1.5, 7.7, -0.9 }, { -4.3, 9.3, -0.5 }, { -2.3, 7.6, -1.7 }, { -0.6, 1.2, -0.6 }, { 0.6, 1.2, -0.8 } },
			{ 1.6, { 1.1, 6.2, -0.5 }, { 2, 5.9, -1.9 }, { 1.9, 5.9, -4 }, { -0.4, 5.1, -0.4 }, { 0.2, 7.2, -1.5 }, { -1.6, 8, -0.3 }, { -4, 9.7, 1 }, { -2.6, 8, -0.8 }, { 0.1, 1.3, -1 }, { 0.9, 1.1, -1 } },
		}
		function rig.Punch(_, age)
			local i = 1
			while i < #PUNCH - 1 and age >= PUNCH[i + 1][1] do
				i += 1
			end
			local a, b = PUNCH[i], PUNCH[i + 1]
			local x = math.clamp((age - a[1]) / (b[1] - a[1]), 0, 1)
			rig.places, rig.swing = table.clone(rig.places), {}
			for j, name in JOINTS do
				rig.places[name] = Vector3.new(table.unpack(a[j + 1])):Lerp(Vector3.new(table.unpack(b[j + 1])), x)
				rig.swing[name] = true
			end
			rig.hop, rig.isLight = 0, false -- these places are the real ones, the fists too
		end
		return rig
	end

	function world.dump()
		local out = { time = world.now, camera = { world.camera.CFrame:GetComponents() }, fov = world.camera.FieldOfView, particles = {}, beams = {}, parts = {} }
		local function at(sequence, x)
			local keys = sequence.Keypoints
			for i = 1, #keys - 1 do
				if x <= keys[i + 1].Time then
					return keys[i].Value + (keys[i + 1].Value - keys[i].Value) * (x - keys[i].Time) / math.max(keys[i + 1].Time - keys[i].Time, 1e-6)
				end
			end
			return keys[#keys].Value
		end
		for _, p in world.particles do
			local e, x = p.from, (world.now - p.born) / p.life
			local c = e.Color.Keypoints[1].Value
			local grid = if e._data.FlipbookLayout then tonumber(string.match(e._data.FlipbookLayout.Name, "%d+$")) else 1
			table.insert(out.particles, { name = e.Name, texture = e.Texture, at = { p.at.X, p.at.Y, p.at.Z }, velocity = { p.velocity.X, p.velocity.Y, p.velocity.Z }, size = at(e.Size, x), alpha = 1 - math.clamp(at(e.Transparency, x), 0, 1), turn = p.turn + p.spin * (world.now - p.born), frame = if e._data.FlipbookLayout then math.min(math.floor(x * grid * grid), grid * grid - 1) else -1, grid = grid, color = { c.R, c.G, c.B }, along = e._data.Orientation ~= nil and e._data.Orientation.Name == "VelocityParallel", lies = e._data.Orientation ~= nil and e._data.Orientation.Name == "VelocityPerpendicular", z = e.ZOffset, glow = e.LightEmission, bright = e.Brightness })
		end
		for _, item in workspace:GetDescendants() do
			if item:IsA("Beam") and item.Enabled and item.Width0 + item.Width1 > 0.02 then
				local a, b, c = item.Attachment0.WorldCFrame, item.Attachment1.WorldCFrame, item.Color.Keypoints[1].Value
				table.insert(out.beams, { texture = item.Texture, a = { a:GetComponents() }, b = { b:GetComponents() }, curve = { item.CurveSize0, item.CurveSize1 }, width = { item.Width0, item.Width1 }, alpha = 1 - item.Transparency.Keypoints[1].Value, face = item.FaceCamera, color = { c.R, c.G, c.B }, wrap = item.TextureMode ~= Enum.TextureMode.Stretch and item.TextureLength or 0, slide = item.TextureSpeed * world.now % 1, bright = item.Brightness })
			elseif item.Name == "Ink_Limbs" then
				out.edge = { item.Color.R, item.Color.G, item.Color.B }
			elseif item:IsA("BasePart") and rawget(item, "_parent") ~= character and item.Name ~= "Hub" and item ~= terrain then
				local decal = item:FindFirstChildWhichIsA("Decal")
				if item.Transparency < 0.99 and item._data.Color then
					table.insert(out.parts, { name = item.Name, frame = { item.CFrame:GetComponents() }, size = { item.Size.X, item.Size.Y, item.Size.Z }, alpha = 1 - item.Transparency, color = { item.Color.R, item.Color.G, item.Color.B }, material = item.Material.Name })
				elseif decal and decal.Transparency < 0.99 then
					table.insert(out.parts, { name = "Decal", frame = { item.CFrame:GetComponents() }, size = { item.Size.X, item.Size.Y, item.Size.Z }, alpha = 1 - decal.Transparency, color = { 1, 1, 1 }, texture = decal.Texture, material = "Decal" })
				end
			elseif item:IsA("PointLight") and item.Enabled then
				out.light = item.Brightness
			end
		end
		return out
	end
	return world
end

return mock
