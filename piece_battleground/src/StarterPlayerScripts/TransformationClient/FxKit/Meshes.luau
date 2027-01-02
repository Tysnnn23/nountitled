--!strict
-- The FX_ shapes as ready parts: placed and sized as they were drawn, whatever turn or scale the importer gave them.
-- A missing shape becomes a plain part, or nothing when a plain part would look wrong.
local Textures = require(script.Parent.Textures)

local Meshes = {}

export type Shape = { part: BasePart, size: Vector3, turn: CFrame, isTurned: boolean }

local DRAWN: { [string]: Vector3 } = { -- studs, upright (Y up), from fx_meshes.py
	Ring = Vector3.new(10, 0.26, 10), -- knife edge outside, torn inside
	Wall = Vector3.new(10.68, 1.99, 10.63), -- blast wall, broken crest
	Pulse = Vector3.new(9.95, 0.12, 9.81), -- flat band of pressure on the ground
	Lens = Vector3.new(9.87, 5, 0.06), -- thin bright arch: the edge of the bubble of pressed air
	SwirlR = Vector3.new(1.08, 5, 0.53), -- dark tongue that lies along a limb, tail down, its back bulges toward +Z
	SwirlL = Vector3.new(1.08, 5, 0.53),
	PuffA = Vector3.new(8.6, 8.34, 8.6), -- cloud of round lobes, opaque
	PuffB = Vector3.new(8.53, 7.62, 8.96),
	RockA = Vector3.new(1.48, 1.12, 1.14),
	RockB = Vector3.new(1.55, 1.18, 1.28),
	Fold = Vector3.new(2.76, 0.79, 2.67), -- thick ring of the arm that sinks into itself, its crimson contour included
}
local PLAIN: { [string]: Enum.PartType } = { PuffA = Enum.PartType.Ball, PuffB = Enum.PartType.Ball, RockA = Enum.PartType.Wedge, RockB = Enum.PartType.Block }
local UPRIGHT = CFrame.Angles(-math.pi / 2, 0, 0) -- a mesh that lies with Z up

local function source(name: string): MeshPart?
	local assets = Textures.folder()
	local item = assets and assets:FindFirstChild("FX_" .. name, true)
	if item and not item:IsA("MeshPart") then
		item = item:FindFirstChildWhichIsA("MeshPart", true)
	end
	return if item and item:IsA("MeshPart") then item else nil
end

-- How far a box is from the drawn one, scale apart.
local function misfit(size: Vector3, drawn: Vector3): number
	local a, b = size / math.max(size.Magnitude, 1e-6), drawn / drawn.Magnitude
	return (a - b).Magnitude
end

-- keepPicture: the flat tones of the smoke shapes, the skin of the folds; the others take their colour from the part.
function Meshes.make(name: string, parent: Instance, keepPicture: boolean): Shape?
	local drawn = DRAWN[name]
	local mesh = source(name)
	local part: BasePart
	local isTurned = false
	if mesh then
		local copy = mesh:Clone()
		copy:ClearAllChildren()
		if not keepPicture then
			copy.TextureID = ""
		end
		local lying = Vector3.new(drawn.X, drawn.Z, drawn.Y)
		isTurned = misfit(mesh.Size, lying) < misfit(mesh.Size, drawn) - 0.02
		part = copy
	elseif PLAIN[name] then
		local plain = Instance.new("Part")
		plain.Shape = PLAIN[name]
		part = plain
	else
		return nil
	end
	part.Name = name
	part.Anchored, part.CanCollide, part.CanTouch, part.CanQuery, part.CastShadow = true, false, false, false, false
	part.Massless = true
	part.Material = Enum.Material.SmoothPlastic
	part.Color = Color3.new(1, 1, 1)
	part.Transparency = 1
	part.Parent = parent
	return { part = part, size = drawn, turn = if isTurned then UPRIGHT else CFrame.identity, isTurned = isTurned }
end

-- A place whose Y goes along this direction, a unit: a ring across a way, a mark on a wall. turn: around it, in radians.
function Meshes.across(at: Vector3, axis: Vector3, turn: number): CFrame
	local x = axis:Cross(if math.abs(axis.Y) < 0.95 then Vector3.yAxis else Vector3.zAxis).Unit
	return CFrame.fromMatrix(at, x, axis, x:Cross(axis)) * CFrame.Angles(0, turn, 0)
end

-- scale: times the drawn size, along the upright axes of the shape.
function Meshes.place(shape: Shape, at: CFrame, scale: Vector3)
	local size = shape.size * scale
	shape.part.Size = if shape.isTurned then Vector3.new(size.X, size.Z, size.Y) else size
	shape.part.CFrame = at * shape.turn
end

return Meshes
