-- A tiny stand-in for the parts of the Roblox API that the body of the fighter uses, so that the real files run in lune.
-- mock.load(folder, more) gives the modules, with `more` in their globals; mock.fighter(skeleton, options) builds the model as the importer could deliver it.
-- The rule that matters most is the one of Roblox: a mesh follows the bones it holds, or those of the parts it is joined to. mock.frozen
-- lists the meshes that follow nothing.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Vector3, CFrame = roblox.Vector3, roblox.CFrame

local mock = { Vector3 = Vector3, CFrame = CFrame, warnings = {}, locked = {} } -- locked: properties that nobody may write

local KINDS = { -- class -> what it also is
	MeshPart = { "BasePart", "PVInstance" }, Part = { "BasePart", "PVInstance" }, Model = { "PVInstance" }, Bone = { "Attachment" },
	Folder = {}, SurfaceAppearance = {}, Motor6D = { "JointInstance" }, Weld = { "JointInstance" }, AnimationConstraint = { "Constraint" }, Script = { "LuaSourceContainer" },
}
local BORN = { -- class -> what a new one holds
	Bone = { CFrame = CFrame.new(), Transform = CFrame.new() },
	Weld = { C0 = CFrame.new(), C1 = CFrame.new() },
	Motor6D = { C0 = CFrame.new(), C1 = CFrame.new(), Transform = CFrame.new() },
	MeshPart = { CFrame = CFrame.new(), Size = Vector3.new(1, 1, 1), Transparency = 0, LocalTransparencyModifier = 0, Anchored = false, DoubleSided = false, MeshContent = roblox.Content.none, TextureContent = roblox.Content.none },
	SurfaceAppearance = { ColorMapContent = roblox.Content.none },
	Part = { CFrame = CFrame.new(), Size = Vector3.new(2, 1, 4), Transparency = 0, LocalTransparencyModifier = 0, Anchored = false },
}
local Instance = {}
local function inWorld(item): boolean
	local top = item
	while rawget(top, "_parent") do
		top = rawget(top, "_parent")
	end
	return top == mock.workspace
end
-- Moving a part moves what is joined to it, once it is in the world. Two anchored parts are never joined.
local function carry(part, seen)
	seen[part] = true
	for _, joint in rawget(part, "_joints") or {} do
		local first, second = joint.Part0, joint.Part1
		local other = if first == part then second else first
		if inWorld(joint) and other and not seen[other] and inWorld(other) and not (first.Anchored and second.Anchored) then
			local place = joint.C0 * (rawget(joint, "Transform") or CFrame.new()) * joint.C1:Inverse()
			rawset(other, "CFrame", part.CFrame * (if first == part then place else place:Inverse()))
			carry(other, seen)
		end
	end
end
local meta = {
	__index = function(self, key)
		if key == "Parent" then
			return rawget(self, "_parent")
		elseif key == "Position" and rawget(self, "CFrame") then
			return self.CFrame.Position
		elseif key == "WorldCFrame" then -- without the Transform, as in the engine
			local parent = self.Parent
			return (if parent:IsA("Bone") then parent.WorldCFrame elseif parent:IsA("BasePart") then parent.CFrame else CFrame.new()) * self.CFrame
		end
		return Instance[key] or rawget(self, "_children") and Instance.FindFirstChild(self, key)
	end,
	__newindex = function(self, key, value)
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
		elseif mock.locked[key] then
			error(`The current thread cannot write '{key}' (lacking capability Plugin)`, 2)
		end
		rawset(self, key, value)
		if key == "CFrame" and rawget(self, "_joints") and inWorld(self) then
			carry(self, {})
		elseif (key == "Part0" or key == "Part1") and value then
			rawset(value, "_joints", rawget(value, "_joints") or {})
			table.insert(rawget(value, "_joints"), self)
		end
	end,
}

function mock.new(class: string, props)
	local self = setmetatable({ ClassName = class, Name = class, _children = {}, _attributes = {} }, meta)
	for key, value in BORN[class] or {} do
		rawset(self, key, value)
	end
	for key, value in props or {} do
		self[key] = value
	end
	return self
end
function Instance.IsA(self, class)
	return self.ClassName == class or class == "Instance" or table.find(KINDS[self.ClassName] or {}, class) ~= nil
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
function Instance.FindFirstChild(self, name, deep)
	for _, child in if deep then self:GetDescendants() else self._children do
		if rawget(child, "Name") == name then
			return child
		end
	end
	return nil
end
function Instance.FindFirstChildOfClass(self, class)
	for _, child in self._children do
		if child.ClassName == class then
			return child
		end
	end
	return nil
end
function Instance.FindFirstChildWhichIsA(self, class, deep)
	for _, child in if deep then self:GetDescendants() else self._children do
		if child:IsA(class) then
			return child
		end
	end
	return nil
end
function Instance.FindFirstAncestorWhichIsA(self, class)
	local parent = self.Parent
	while parent and not parent:IsA(class) do
		parent = parent.Parent
	end
	return parent
end
function Instance.Destroy(self)
	for _, child in self:GetChildren() do
		child:Destroy()
	end
	self.Parent = nil
	rawset(self, "_destroyed", true)
end
function Instance.Clone(self)
	local map = {}
	local function copy(item, parent)
		local twin = setmetatable({ _children = {}, _attributes = table.clone(item._attributes) }, meta)
		for key, value in item do
			if key ~= "_children" and key ~= "_parent" and key ~= "_attributes" and key ~= "_joints" then
				rawset(twin, key, value)
			end
		end
		map[item] = twin
		if parent then
			twin.Parent = parent
		end
		for _, child in item._children do
			copy(child, twin)
		end
		return twin
	end
	local twin = copy(self, nil)
	for _, item in map do -- a joint between two copied parts links the copies
		for _, key in { "Part0", "Part1" } do
			local part = rawget(item, key)
			if part then
				item[key] = map[part] or part
			end
		end
	end
	return twin
end
function Instance.GetAttribute(self, name)
	return self._attributes[name]
end
function Instance.SetAttribute(self, name, value)
	self._attributes[name] = value
end
function Instance.GetScale(self)
	return rawget(self, "_scale") or 1
end
mock.scaled = 0
function Instance.ScaleTo(self, scale) -- as the engine does: sizes, places around the pivot, joints, places of the bones
	local k = scale / self:GetScale()
	rawset(self, "_scale", scale)
	mock.scaled += 1
	local pivot
	for _, item in self:GetDescendants() do
		if item:IsA("BasePart") then
			pivot = pivot or item.CFrame.Position
			rawset(item, "CFrame", item.CFrame.Rotation + (pivot + (item.CFrame.Position - pivot) * k))
			item.Size *= k
		elseif item:IsA("JointInstance") then
			item.C0 = item.C0.Rotation + item.C0.Position * k
			item.C1 = item.C1.Rotation + item.C1.Position * k
		elseif item:IsA("Bone") then
			item.CFrame = item.CFrame.Rotation + item.CFrame.Position * k
		end
	end
end

mock.workspace = mock.new("Workspace", { Name = "Workspace", CurrentCamera = mock.new("Camera", { CFrame = CFrame.new(0, 5, 20) }) })
mock.storage = mock.new("ReplicatedStorage", { Name = "ReplicatedStorage" })
mock.now = 0
mock.workspace.GetServerTimeNow = function()
	return mock.now
end
local function signal()
	local list = {}
	return {
		Fire = function(_, ...)
			for _, f in table.clone(list) do
				f(...)
			end
		end,
		Connect = function(_, f)
			table.insert(list, f)
			return { Disconnect = function()
				table.remove(list, table.find(list, f))
			end }
		end,
	}
end
mock.run = { PreSimulation = signal(), PreRender = signal(), Heartbeat = signal(), IsRunning = function() return false end }

function mock.load(folder: string, more)
	local loaded = {}
	local services = { Workspace = mock.workspace, RunService = mock.run, ReplicatedStorage = mock.storage, ChangeHistoryService = {} }
	local env
	local function place(path: string) -- a script or a folder of the sources: its Parent, and what it holds by name
		return setmetatable({ path = path }, { __index = function(_, key)
			return place(if key == "Parent" then path:match("^(.*)/[^/]*$") or "" elseif path == "" then key else `{path}/{key}`)
		end })
	end
	local function module(item)
		local name: string = if type(item) == "string" then item else item.path
		if loaded[name] == nil then
			local own = table.clone(env)
			own.script = place(name)
			loaded[name] = luau.load(fs.readFile(`{folder}/{name}.luau`), { debugName = name, environment = own })()
		end
		return loaded[name]
	end
	env = {
		Vector3 = Vector3, CFrame = CFrame, Color3 = roblox.Color3, Enum = roblox.Enum, Instance = { new = mock.new }, workspace = mock.workspace, require = module,
		game = { GetService = function(_, name) return services[name] end },
		warn = function(...) table.insert(mock.warnings, table.concat({ ... }, " ")) end,
	}
	for key, value in more or {} do
		env[key] = value
	end
	return module
end

mock.MESHES = { "Body_Torso", "Face", "Eyes", "Teeth", "Tongue", "Hair", "Arm_R_Transformed", "Arm_L_Transformed", "Leg_R_Transformed", "Leg_L_Transformed", "Jacket", "Sash", "Shorts", "Fur_Cuffs", "Rope_Necklace", "Straw_Hat", "Straw_Hat_Band", "Ink_Body", "Ink_Limbs", "Ink_Clothes", "Arm_R_Bare", "Arm_L_Bare", "Leg_R_Bare", "Leg_L_Bare", "Torso_Bare" }

-- options: turn (CFrame: where the importer puts the model), scale, axes (name -> rest rotation of the bone), without (meshes left out),
-- bones: "root" (one set for all, in a RootPart that replaces the first bone, as reported for files with several meshes), "each" (one set
-- per mesh) or "first" (one set for all, in the first mesh). The meshes are always joined to the part that came first, by Motor6Ds.
-- Returns the model and `bind`, which turns a dump of the bones into the matrices that move the vertices of the file.
function mock.fighter(path: string, options)
	local o = options or {}
	local data = serde.decode("json", fs.readFile(path))
	local turn, scale, bones = o.turn or CFrame.new(), o.scale or 1, o.bones or "root"
	local axes = o.axes or function() return CFrame.new() end
	local model = mock.new("Model", { Name = "fighter_rig" })
	local world = {} -- rest frame of each bone at the import
	for name, bone in data.bones do -- file: x left, y up, z forward; we look along -Z
		world[name] = turn * (axes(name) + Vector3.new(-bone.head[1], bone.head[2], -bone.head[3]) * scale)
	end
	local order, done = {}, {}
	local function visit(name)
		if not done[name] then
			done[name] = true
			if data.bones[name].parent then
				visit(data.bones[name].parent)
			end
			table.insert(order, name)
		end
	end
	local names = {}
	for name in data.bones do table.insert(names, name) end
	table.sort(names)
	for _, name in names do visit(name) end
	local function fill(part)
		local made = {}
		for _, bone in order do
			local parent = data.bones[bone].parent
			if bones ~= "root" or parent then
				local holder = made[parent] or part
				made[bone] = mock.new("Bone", { Name = bone, CFrame = (if holder == part then part.CFrame else world[parent]):Inverse() * world[bone], Parent = holder })
			end
		end
	end
	local first
	local function add(part)
		if first then
			mock.new("Motor6D", { Name = part.Name, C0 = first.CFrame:Inverse() * part.CFrame, Part0 = first, Part1 = part, Parent = part })
		end
		if bones == "each" and part.ClassName == "MeshPart" or not first then
			fill(part)
		end
		first = first or part
	end
	if bones == "root" then
		add(mock.new("Part", { Name = "RootPart", CFrame = turn, Size = Vector3.new(2, 2, 1), Parent = model }))
	end
	for i, name in mock.MESHES do
		if not (o.without and table.find(o.without, name)) then
			local place, size = turn * CFrame.new(0.1 * i * scale, 3 * scale, 0) * CFrame.Angles(0, 0.2 * i, 0), Vector3.one
			if name == "Ink_Body" then -- it wraps the whole body: the real box of the file
				local low, high = data.min, data.max
				place = turn * CFrame.new(-(low[1] + high[1]) / 2 * scale, (low[2] + high[2]) / 2 * scale, -(low[3] + high[3]) / 2 * scale)
				size = Vector3.new(table.unpack(data.size))
			end
			add(mock.new("MeshPart", { Name = name, CFrame = place, Size = size * scale, HasSkinnedMesh = true, Parent = model }))
		end
	end
	mock.new("Animator", { Parent = mock.new("AnimationController", { Parent = model }) })
	local bind = {}
	for name, rest in world do
		bind[name] = rest:Inverse() * turn
	end
	return model, { bind = bind, scale = scale, order = order }
end

-- The meshes that would stay in their rest pose: no bone inside, and no link to a part that holds some. Official rule of the skinning:
-- bones "found as children of that part, or children of other parts in the same Model that are connected to the part directly or
-- indirectly" by joints; and a joint between two anchored parts is not active.
function mock.frozen(model): { string }
	local frozen = {}
	local function search(part, seen): boolean
		seen[part] = true
		if part:FindFirstChildOfClass("Bone") then
			return true
		end
		for _, joint in rawget(part, "_joints") or {} do
			local other = if joint.Part0 == part then joint.Part1 else joint.Part0
			if other and not seen[other] and inWorld(joint) and inWorld(other) and not (part.Anchored and other.Anchored)
				and other:FindFirstAncestorWhichIsA("Model") == part:FindFirstAncestorWhichIsA("Model") and search(other, seen) then
				return true
			end
		end
		return false
	end
	for _, part in model:GetDescendants() do
		if part.ClassName == "MeshPart" and not search(part, {}) then
			table.insert(frozen, part.Name)
		end
	end
	return frozen
end

function mock.character(at, hip)
	local character = mock.new("Model", { Name = "Player" })
	mock.new("Part", { Name = "HumanoidRootPart", Size = Vector3.new(2, 2, 1), CFrame = at or CFrame.new(0, 3, 0), Parent = character })
	mock.new("Humanoid", { HipHeight = hip or 2, RigType = roblox.Enum.HumanoidRigType.R15, Parent = character })
	return character
end

-- The standard blocky R15 body: part, size, parent, C0, C1.
local R15 = {
	{ "LowerTorso", { 2, 0.4, 1 }, "HumanoidRootPart", { 0, -1, 0 }, { 0, -0.2, 0 } }, { "UpperTorso", { 2, 1.6, 1 }, "LowerTorso", { 0, 0.2, 0 }, { 0, -0.8, 0 } }, { "Head", { 1.2, 1.2, 1.2 }, "UpperTorso", { 0, 0.8, 0 }, { 0, -0.5, 0 } },
	{ "RightUpperArm", { 1, 1.169, 1 }, "UpperTorso", { 1, 0.563, 0 }, { -0.5, 0.394, 0 } }, { "RightLowerArm", { 1, 1.052, 1 }, "RightUpperArm", { 0, -0.334, 0 }, { 0, 0.259, 0 } }, { "RightHand", { 1, 0.3, 1 }, "RightLowerArm", { 0, -0.501, 0 }, { 0, 0.125, 0 } },
	{ "LeftUpperArm", { 1, 1.169, 1 }, "UpperTorso", { -1, 0.563, 0 }, { 0.5, 0.394, 0 } }, { "LeftLowerArm", { 1, 1.052, 1 }, "LeftUpperArm", { 0, -0.334, 0 }, { 0, 0.259, 0 } }, { "LeftHand", { 1, 0.3, 1 }, "LeftLowerArm", { 0, -0.501, 0 }, { 0, 0.125, 0 } },
	{ "RightUpperLeg", { 1, 1.217, 1 }, "LowerTorso", { 0.5, -0.2, 0 }, { 0, 0.421, 0 } }, { "RightLowerLeg", { 1, 1.193, 1 }, "RightUpperLeg", { 0, -0.401, 0 }, { 0, 0.379, 0 } }, { "RightFoot", { 1, 0.3, 1 }, "RightLowerLeg", { 0, -0.547, 0 }, { 0, 0.101, 0 } },
	{ "LeftUpperLeg", { 1, 1.217, 1 }, "LowerTorso", { -0.5, -0.2, 0 }, { 0, 0.421, 0 } }, { "LeftLowerLeg", { 1, 1.193, 1 }, "LeftUpperLeg", { 0, -0.401, 0 }, { 0, 0.379, 0 } }, { "LeftFoot", { 1, 0.3, 1 }, "LeftLowerLeg", { 0, -0.547, 0 }, { 0, 0.101, 0 } },
}
-- kind: "Motor6D" or "AnimationConstraint". Returns the character and a function giving the place of every part from its joints.
function mock.avatar(kind, at)
	local character = mock.character(at)
	local joints = {}
	for _, row in R15 do
		local part = mock.new("MeshPart", { Name = row[1], Size = Vector3.new(table.unpack(row[2])), CFrame = CFrame.new(), Parent = character })
		local parent = character:FindFirstChild(row[3])
		local c0, c1 = CFrame.new(table.unpack(row[4])), CFrame.new(table.unpack(row[5]))
		local joint
		if kind == "AnimationConstraint" then
			joint = mock.new(kind, { Name = row[1], Transform = CFrame.new(), Attachment0 = mock.new("Attachment", { CFrame = c0, Parent = parent }), Attachment1 = mock.new("Attachment", { CFrame = c1, Parent = part }), Parent = part })
		else
			joint = mock.new("Motor6D", { Name = row[1], Transform = CFrame.new(), C0 = c0, C1 = c1, Part0 = parent, Part1 = part, Parent = part })
		end
		table.insert(joints, { part = part, parent = parent, c0 = c0, c1 = c1, joint = joint })
	end
	return character, function()
		local out = {}
		for _, item in joints do
			item.part.CFrame = item.parent.CFrame * item.c0 * item.joint.Transform * item.c1:Inverse()
			out[item.part.Name] = item.part
		end
		return out
	end
end

function mock.boneWorld(bone)
	local parent = bone.Parent
	return (if parent:IsA("Bone") then mock.boneWorld(parent) else parent.CFrame) * bone.CFrame * bone.Transform
end

-- Matrices (12 numbers, rows) that bring a vertex of the file (our axes, feet on 0) to its place in the world.
function mock.matrices(model, info, into)
	local out = into or {}
	local seen = {}
	local k = model:GetScale() * info.scale
	for _, item in model:GetDescendants() do
		if item:IsA("Bone") and not seen[item.Name] then
			seen[item.Name] = true
			local bind = info.bind[item.Name]
			local now = mock.boneWorld(item)
			local m = now * (bind.Rotation + bind.Position * model:GetScale())
			local x, y, z, p = m.XVector, m.YVector, m.ZVector, m.Position
			out[item.Name] = { x.X * k, y.X * k, z.X * k, p.X, x.Y * k, y.Y * k, z.Y * k, p.Y, x.Z * k, y.Z * k, z.Z * k, p.Z }
		end
	end
	return out
end

return mock
