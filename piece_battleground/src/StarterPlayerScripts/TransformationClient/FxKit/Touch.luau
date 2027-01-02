--!strict
-- The toes graze the ground: a tiny white star that lies under them and a thin ring that opens around it. No dust: he weighs nothing.
local Kit = require(script.Parent.Kit)
local Meshes = require(script.Parent.Meshes)

local Touch = {}
Touch.__index = Touch

type Ring = { shape: Meshes.Shape, at: CFrame, age: number, size: number }
type Fields = { kit: Kit.Kit, spot: Attachment, star: Kit.Source, spark: Kit.Source, rings: { Ring }, next: number }
export type Touch = typeof(setmetatable({} :: Fields, Touch))

local LIFE = 0.3 -- seconds
local RADIUS = 2.9 -- studs, of the ring at the end
local DRAWN = 5 -- studs: radius of the ring as it is drawn

function Touch.new(kit: Kit.Kit): Touch
	local spot = kit:Spot()
	local rings: { Ring } = {}
	for i = 1, kit:Pick(1, 2, 3) do
		local shape = kit:Shape("Ring", false)
		if shape then
			shape.part.Color = Kit.colors.Smoke
			rings[i] = { shape = shape, at = CFrame.identity, age = LIFE, size = 1 }
		end
	end
	return setmetatable({ kit = kit, spot = spot, star = kit:Source(spot, "Tap"), spark = kit:Source(spot, "Spark"), rings = rings, next = 1 } :: Fields, Touch)
end

-- size: 1 for the bounce of the idle, less for a step.
function Touch.Hit(self: Touch, at: Vector3, normal: Vector3, size: number)
	local kit = self.kit
	local x = normal:Cross(Vector3.zAxis).Unit
	local frame = CFrame.fromMatrix(at + normal * 0.12, x, normal, x:Cross(normal))
	self.spot.WorldCFrame = frame
	kit:Emit(self.star, 1)
	kit:Emit(self.spark, 1)
	local ring = self.rings[self.next]
	if ring then
		self.next = self.next % #self.rings + 1
		ring.at, ring.age, ring.size = frame, 0, size
	end
end

function Touch.Step(self: Touch, dt: number)
	for _, ring in self.rings do
		if ring.age >= LIFE then
			continue
		end
		ring.age += dt
		local x = ring.age / LIFE
		if x >= 1 then
			ring.shape.part.Transparency = 1
			continue
		end
		local radius = RADIUS * ring.size * (0.3 + 0.7 * (1 - (1 - x) ^ 2.2))
		ring.shape.part.Transparency = 0.15 + 0.85 * x * x
		Meshes.place(ring.shape, ring.at, Vector3.new(radius / DRAWN, 0.5, radius / DRAWN))
	end
end

function Touch.Clear(self: Touch)
	for _, ring in self.rings do
		ring.age = LIFE
		ring.shape.part.Transparency = 1
	end
end

return Touch
