-- A tiny stand-in for the parts of the Roblox API that the body of the fighter uses, so that the real files run in lune.
-- mock.load(folder) gives the modules; mock.fighter(skeleton, options) builds the model as the importer could deliver it.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Vector3, CFrame = roblox.Vector3, roblox.CFrame

local mock = { Vector3 = Vector3, CFrame = CFrame, warnings = {} }

local KINDS = { -- class -> what it also is
	MeshPart = { "BasePart", "PVInstance" }, Part = { "BasePart", "PVInstance" }, Model = { "PVInstance" }, Bone = { "Attachment" },
	Motor6D = { "JointInstance" }, Weld = { "JointInstance" }, AnimationConstraint = { "Constraint" },
}
local Instance = {}
local meta = {
	__index = function(self, key)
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
		else
			rawset(self, key, value)
		end
	end,
}
local readParent = meta.__index
meta.__index = function(self, key)
	if key == "Parent" then
		return rawget(self, "_parent")
	elseif key == "Position" and rawget(self, "CFrame") then
		return self.CFrame.Position
	end
	return readParent(self, key)
end

function mock.new(class: string, props)
	local self = setmetatable({ ClassName = class, Name = class, _children = {}, _attributes = {} }, meta)
	if class == "Bone" then
		rawset(self, "CFrame", CFrame.new())
		rawset(self, "Transform", CFrame.new())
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
			if key ~= "_children" and key ~= "_parent" and key ~= "_attributes" then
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
	return copy(self, nil)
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
function Instance.ScaleTo(self, scale) -- as the engine does: sizes, places around the pivot, places of the bones
	local k = scale / self:GetScale()
	rawset(self, "_scale", scale)
	mock.scaled += 1
	local pivot
	for _, item in self:GetDescendants() do
		if item:IsA("BasePart") then
			pivot = pivot or item.CFrame.Position
			item.CFrame = item.CFrame.Rotation + (pivot + (item.CFrame.Position - pivot) * k)
		elseif item:IsA("Bone") then
			item.CFrame = item.CFrame.Rotation + item.CFrame.Position * k
		end
	end
end
function Instance.BulkMoveTo(_, parts, frames)
	for i, part in parts do
		part.CFrame = frames[i]
	end
end

mock.workspace = mock.new("Workspace", { Name = "Workspace", CurrentCamera = mock.new("Camera", { CFrame = CFrame.new(0, 5, 20) }) })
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
mock.run = { PreSimulation = signal(), PreRender = signal(), Heartbeat = signal() }

function mock.load(folder: string)
	local loaded = {}
	local services = { Workspace = mock.workspace, RunService = mock.run }
	local env
	local function module(name: string)
		if loaded[name] == nil then
			local own = table.clone(env)
			own.script = { Parent = setmetatable({}, { __index = function(_, key) return key end }) }
			loaded[name] = luau.load(fs.readFile(`{folder}/{name}.luau`), { debugName = name, environment = own })()
		end
		return loaded[name]
	end
	env = {
		Vector3 = Vector3, CFrame = CFrame, Enum = roblox.Enum, workspace = mock.workspace, require = module,
		game = { GetService = function(_, name) return services[name] end },
		warn = function(...) table.insert(mock.warnings, table.concat({ ... }, " ")) end,
	}
	return module
end

mock.MESHES = { "Body_Torso", "Head", "Eyes", "Teeth", "Tongue", "Hair", "Arm_R_Transformed", "Arm_L_Transformed", "Leg_R_Transformed", "Leg_L_Transformed", "Jacket", "Sash", "Shorts", "Fur_Cuffs", "Rope_Necklace", "Straw_Hat", "Straw_Hat_Band", "Ink_Body", "Ink_Limbs", "Ink_Clothes", "Arm_R_Bare", "Arm_L_Bare", "Leg_R_Bare", "Leg_L_Bare", "Torso_Bare" }

-- options: turn (CFrame: where the importer puts the model), scale, axes (name -> rest rotation of the bone), each (one set of bones per mesh), without (meshes left out), joints
-- Returns the model and `bind`, which turns a dump of the bones into the matrices that move the vertices of the file.
function mock.fighter(path: string, options)
	local o = options or {}
	local data = serde.decode("json", fs.readFile(path))
	local turn, scale = o.turn or CFrame.new(), o.scale or 1
	local axes = o.axes or function() return CFrame.new() end
	local model = mock.new("Model", { Name = "Fighter" })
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
	for i, name in mock.MESHES do
		if not (o.without and table.find(o.without, name)) then
			local part = mock.new("MeshPart", { Name = name, Transparency = 0, CFrame = turn * CFrame.new(0.1 * i * scale, 3 * scale, 0) * CFrame.Angles(0, 0.2 * i, 0), Size = Vector3.new(1, 1, 1), Parent = model })
			if o.joints and i > 1 then
				mock.new("WeldConstraint", { Parent = part })
			end
			if i == 1 or o.each then
				local made = {}
				for _, bone in order do
					local parent = data.bones[bone].parent
					made[bone] = mock.new("Bone", { Name = bone, CFrame = (if parent then world[parent] else part.CFrame):Inverse() * world[bone], Parent = if parent then made[parent] else part })
				end
			end
		end
	end
	if o.joints then
		mock.new("AnimationController", { Parent = model })
	end
	local bind = {}
	for name, rest in world do
		bind[name] = rest:Inverse() * turn
	end
	return model, { bind = bind, scale = scale, order = order }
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
