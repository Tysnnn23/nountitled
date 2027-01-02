--!strict
-- Straight lines that shoot out: speed lines of a flight, splinters of light above the ground, the tunnel that goes away with a thrown enemy.
-- Each one is a beam between two places of the world: its head runs, its tail follows, then catches up.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Timeline = require(ReplicatedStorage:WaitForChild("Transformation").Timeline)
local Kit = require(script.Parent.Kit)
local Textures = require(script.Parent.Textures)

local Rays = {}
Rays.__index = Rays

-- wide: studs. foot, tip: share of it at the tail and at the head. clear: transparency at its strongest. glow: how much it adds to what is
-- behind; a dark line adds nothing. rush: 1 = even speed, more = it shoots out, then slows down.
export type Look = { picture: string, color: string, wide: number, foot: number, tip: number, clear: number, glow: number, rush: number }
type Ray = { beam: Beam, look: Look?, at: Vector3, way: Vector3, from: number, to: number, long: number, wide: number, life: number, age: number }
type Fields = { kit: Kit.Kit, list: { Ray }, last: number }
export type Rays = typeof(setmetatable({} :: Fields, Rays))

local smooth = Timeline.smooth
local SLIM = 0.22 -- of its length: a line that has just started is thin too, never a blob
local LENS_FROM, LENS_TO = 3.5, 8 -- studs from the eye: nearer than the first a line is not drawn, farther than the second it is whole

-- Empty: the stock comes with Grow, a few at a time.
function Rays.new(kit: Kit.Kit): Rays
	return setmetatable({ kit = kit, list = {}, last = 0 } :: Fields, Rays)
end

function Rays.Grow(self: Rays, count: number)
	for _ = 1, count do
		local beam = self.kit:Beam("White")
		beam.Segments = 1
		table.insert(self.list, { beam = beam, look = nil, at = Vector3.zero, way = Vector3.yAxis, from = 0, to = 0, long = 1, wide = 1, life = 1, age = 0 })
	end
end

-- at, way: where it starts and where it goes, a unit. Its head runs from `from` to `to` studs on this way; long: studs between head and tail at most.
-- wait: seconds before it starts. Nothing when every beam is in use.
function Rays.Throw(self: Rays, look: Look, at: Vector3, way: Vector3, from: number, to: number, long: number, life: number, wait: number?)
	local list = self.list
	for _ = 1, #list do
		self.last = self.last % #list + 1
		local ray = list[self.last]
		if not ray.look then
			ray.look, ray.at, ray.way, ray.from, ray.to, ray.long, ray.life, ray.age = look, at, way, from, to, long, life, -(wait or 0)
			ray.wide = look.wide * self.kit.random:NextNumber(0.7, 1.3)
			local beam = ray.beam
			beam.Texture, beam.Color = Textures.get(look.picture).id, Kit.tints[look.color]
			beam.LightEmission, beam.LightInfluence, beam.Brightness = look.glow, 0, if look.glow > 0 then 1.5 else 1
			return
		end
	end
end

function Rays.Step(self: Rays, dt: number, eye: Vector3, seen: number)
	for _, ray in self.list do
		local look = ray.look
		if not look then
			continue
		end
		ray.age += dt
		local x = ray.age / ray.life
		if x < 0 then
			continue
		elseif x >= 1 then
			ray.look = nil
			self.kit:Fade(ray.beam, 1)
			continue
		end
		local head = ray.from + (ray.to - ray.from) * (1 - (1 - x) ^ look.rush)
		local tail = math.max(ray.from, head - ray.long * (1 - 0.75 * smooth(0.45, 1, x)))
		local nearest = ray.at + ray.way * math.clamp((eye - ray.at):Dot(ray.way), tail, math.max(head, tail))
		local beam = ray.beam;
		(beam.Attachment0 :: Attachment).WorldPosition = ray.at + ray.way * tail;
		(beam.Attachment1 :: Attachment).WorldPosition = ray.at + ray.way * head
		local wide = math.min(ray.wide, (head - tail) * SLIM)
		beam.Width0, beam.Width1 = wide * look.foot, wide * look.tip
		self.kit:Fade(beam, 1 - (1 - look.clear) * (1 - smooth(0.6, 1, x)) * smooth(LENS_FROM, LENS_TO, (eye - nearest).Magnitude) * seen)
	end
end

function Rays.Clear(self: Rays)
	for _, ray in self.list do
		if ray.look then
			ray.look = nil
			self.kit:Fade(ray.beam, 1)
		end
	end
end

return Rays
