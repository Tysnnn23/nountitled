--!strict
-- Thin torn rings of air that stand across a direction: they open at the fist and at the place of a blow, or close on the arm that sinks.
local Workspace = game:GetService("Workspace")

local Kit = require(script.Parent.Kit)
local Meshes = require(script.Parent.Meshes)

local Hoops = {}
Hoops.__index = Hoops

type Hoop = { shape: Meshes.Shape, at: CFrame, drift: Vector3, from: number, to: number, clear: number, age: number, life: number }
type Fields = { kit: Kit.Kit, list: { Hoop } }
export type Hoops = typeof(setmetatable({} :: Fields, Hoops))

local DRAWN = 5 -- studs: radius of the ring as it is drawn
local EDGE = 0.3 -- cosine: seen closer to its edge than this, a ring turns a little toward the eye, otherwise it would be a line

function Hoops.new(kit: Kit.Kit): Hoops
	return setmetatable({ kit = kit, list = {} } :: Fields, Hoops)
end

function Hoops.Grow(self: Hoops, count: number)
	for _ = 1, count do
		local shape = self.kit:Shape("Ring", false)
		if shape then
			table.insert(self.list, { shape = shape, at = CFrame.identity, drift = Vector3.zero, from = 0, to = 0, clear = 0, age = 1, life = 0 })
		end
	end
end

-- axis: unit. from, to: radius in studs at both ends of its life; smaller at the end: it closes. clear: transparency at its strongest.
-- drift: how far it goes during its life, slower and slower. The one that is nearest to its end gives way.
function Hoops.Throw(self: Hoops, at: Vector3, axis: Vector3, from: number, to: number, life: number, clear: number, color: Color3, drift: Vector3?)
	local best: Hoop? = nil
	for _, hoop in self.list do
		best = if not best or hoop.life - hoop.age < best.life - best.age then hoop else best
	end
	if not best then
		return
	end
	local camera = Workspace.CurrentCamera
	local normal = axis
	if camera then
		local look = (camera.CFrame.Position - at).Unit
		normal = if math.abs(look:Dot(axis)) < EDGE then (axis + look * 0.5).Unit else axis
	end
	best.at, best.drift = Meshes.across(at, normal, self.kit.random:NextNumber(0, 6.28)), drift or Vector3.zero
	best.from, best.to, best.life, best.clear, best.age = from, to, life, clear, 0
	best.shape.part.Color = color
end

function Hoops.Step(self: Hoops, dt: number, seen: number)
	for _, hoop in self.list do
		if hoop.age >= hoop.life then
			continue
		end
		hoop.age += dt
		local x = hoop.age / hoop.life
		if x >= 1 then
			hoop.shape.part.Transparency = 1
			continue
		end
		local opens = hoop.to > hoop.from
		local radius = hoop.from + (hoop.to - hoop.from) * (if opens then 1 - (1 - x) ^ 2.6 else x ^ 1.6)
		hoop.shape.part.Transparency = 1 - (1 - hoop.clear) * (if opens then 1 - x ^ 2.5 else math.min(x * 3, 1)) * seen
		Meshes.place(hoop.shape, hoop.at + hoop.drift * (1 - (1 - x) ^ 2), Vector3.new(radius / DRAWN, 1.2, radius / DRAWN))
	end
end

function Hoops.Clear(self: Hoops)
	for _, hoop in self.list do
		hoop.age = hoop.life
		hoop.shape.part.Transparency = 1
	end
end

return Hoops
