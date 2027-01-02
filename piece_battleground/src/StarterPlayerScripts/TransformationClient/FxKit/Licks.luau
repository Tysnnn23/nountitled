--!strict
-- Long licks of smoke and wind. Each one is a Beam that runs along a Bezier curve: the head shoots out, the tail follows and is drawn in.
-- The curve hangs on a moving place of the body. It is drawn facing the eye, like the smoke of a drawn film, but its depth is real:
-- it starts behind the limb and ends in front of it, so the limb hides one half and the smoke covers the other.
local Kit = require(script.Parent.Kit)
local Textures = require(script.Parent.Textures)
local Config = require(game:GetService("ReplicatedStorage"):WaitForChild("Transformation").Config)

local Licks = {}
Licks.__index = Licks

-- Control points in studs for the final body: X outward from the body, Y up, Z toward the eye.
export type Path = { Vector3 }
export type Lick = {
	picture: string,
	width: number,
	life: number,
	path: Path,
	flat: boolean?, -- lies in the world instead of facing the eye: wind around the body
}
type Live = {
	beam: Beam,
	lick: Lick?,
	place: () -> Vector3,
	side: number,
	flip: number, -- which side of the picture is outward; 0 = not known yet
	yaw: number,
	scale: number,
	life: number,
	age: number,
	turn: number, -- radians per second, flat licks only
	strength: number,
}
type Fields = { kit: Kit.Kit, list: { Live } }
export type Licks = typeof(setmetatable({} :: Fields, Licks))

local v = Vector3.new
-- Composed after the last shots of the reference: loops around the fists, fat rising heads over the shoulders, curls at the hips.
Licks.Fist = { -- turns around the fist from below
	{ picture = "RibbonA", width = 4.4, life = 1.5, path = { v(-1.8, -2.4, -1.3), v(3.9, -3.6, -0.6), v(4.9, 3.8, 0.9), v(-0.8, 3.3, 1.5) } },
	{ picture = "RibbonB", width = 3.5, life = 1.3, path = { v(2.4, -2.2, -1.4), v(-3, -2.2, 1.6), v(-2.6, 3.4, 1.9), v(2.6, 3.9, 0.4) } },
	{ picture = "Whip", width = 1.1, life = 1, path = { v(-2.4, -1.5, 1.7), v(-1.2, 2.9, 2.3), v(2.7, 2.9, 1.5), v(2.8, -1, -0.7) } },
} :: { Lick }
Licks.Shoulder = { -- rises and opens above the head
	{ picture = "RibbonA", width = 5.2, life = 1.7, path = { v(-0.6, -1.4, -1.5), v(3, 0.4, -1.1), v(0.1, 4.4, 0.2), v(2.7, 6.6, 0.7) } },
	{ picture = "RibbonB", width = 4.6, life = 1.6, path = { v(0.6, -0.6, -1.3), v(-1.5, 2.6, -1), v(2.9, 3.3, 0.4), v(0.3, 6.8, 0.3) } },
	{ picture = "RibbonA", width = 3.6, life = 1.3, path = { v(-1, -1, 1.1), v(1.8, -2, 1.9), v(3.9, 1.6, 0.8), v(1.5, 3.3, -0.7) } },
} :: { Lick }
Licks.Body = { -- from the back and the hips
	{ picture = "RibbonB", width = 3.6, life = 1.4, path = { v(0.3, -3.6, 1.9), v(3.7, -4.8, 1.4), v(5.8, -1.3, 0.2), v(3.7, 0.6, -0.9) } },
	{ picture = "RibbonA", width = 4.2, life = 1.6, path = { v(-3, -3.2, -2.3), v(0.4, -2.6, -2.7), v(5.2, 0.4, -1.7), v(4, 4.3, -0.7) } },
	{ picture = "Whip", width = 1.2, life = 1.1, path = { v(1.4, -4.4, 1.6), v(-1.6, -2, 2.6), v(-1.2, 1, 2.4), v(1.6, 3, 1.4) } },
} :: { Lick }
Licks.Elbow = { -- closes around the arm
	{ picture = "RibbonB", width = 2.7, life = 1.2, path = { v(-1.5, -1.7, -1.5), v(1.9, -2.5, 1.3), v(2.1, 1.9, 2.3), v(-1.6, 2.4, -0.8) } },
} :: { Lick }
Licks.Wisp = { -- thin, at the bitten arm
	{ picture = "Whip", width = 0.9, life = 0.8, path = { v(-0.4, -0.6, 0.6), v(1.4, 0.2, 0.9), v(0, 2, 0.8), v(1.2, 3.2, 0.3) } },
	{ picture = "Whip", width = 0.8, life = 0.7, path = { v(0.3, -0.5, 0.7), v(-1.3, 0.4, 1), v(0.2, 1.6, 0.8), v(-0.9, 2.7, 0.4) } },
} :: { Lick }
Licks.Inward = { -- drawn in from the air, toward the chest
	{ picture = "RibbonA", width = 3.8, life = 0.75, path = { v(8.6, 4.2, -2), v(4.6, 6.6, 0.4), v(1, 4.2, 2.2), v(0.4, 0.6, 2) } },
	{ picture = "RibbonB", width = 3.4, life = 0.7, path = { v(9, -1.9, -1.4), v(6.6, 1.2, 1), v(3, -1.6, 2.4), v(0.6, -0.4, 2.2) } },
	{ picture = "Whip", width = 1.3, life = 0.6, path = { v(5.4, 8, 1), v(1.2, 7.4, 1.8), v(2.2, 3, 2.4), v(0.2, 0.8, 2.2) } },
} :: { Lick }
Licks.Wind = { -- arcs of fast air around the whole body; X and Z lie flat here
	{ picture = "Wind", width = 2.2, life = 0.55, path = { v(6.2, 0.5, 0), v(6.2, 1.2, 3.6), v(3.4, 2, 6), v(0, 2.6, 6) }, flat = true },
	{ picture = "Wind", width = 1.6, life = 0.5, path = { v(4.6, 4.2, 0), v(4.6, 4.8, 2.6), v(2.6, 5.8, 4.6), v(0, 6.6, 4.4) }, flat = true },
	{ picture = "Wind", width = 2.6, life = 0.6, path = { v(7.8, 1.6, 0), v(7.8, 1.3, 4.4), v(4.2, 1.2, 7.4), v(0, 1.4, 7.4) }, flat = true },
} :: { Lick }

local smooth = function(a: number, b: number, t: number): number
	local x = math.clamp((t - a) / (b - a), 0, 1)
	return x * x * (3 - 2 * x)
end

function Licks.new(kit: Kit.Kit, count: number, color: Color3?): Licks
	local list: { Live } = {}
	for i = 1, count do
		list[i] = {
			beam = kit:Beam("RibbonA", color),
			lick = nil,
			place = function()
				return Vector3.zero
			end,
			side = 1,
			flip = 0,
			yaw = 0,
			scale = 1,
			life = 1,
			age = 0,
			turn = 0,
			strength = 1,
		}
	end
	local self: Licks = setmetatable({ kit = kit, list = list } :: Fields, Licks)
	return self
end

function Licks.Busy(self: Licks): number
	local n = 0
	for _, live in self.list do
		if live.lick then
			n += 1
		end
	end
	return n
end

-- side: +1 when outward is the right of the fighter, -1 for the left. false when every beam is in use.
function Licks.Throw(self: Licks, choices: { Lick }, place: () -> Vector3, side: number, scale: number, strength: number): boolean
	for _, live in self.list do
		if not live.lick then
			local random = self.kit.random
			local lick = choices[random:NextInteger(1, #choices)]
			live.lick, live.place, live.side = lick, place, side
			live.scale = scale * random:NextNumber(0.88, 1.14)
			live.life = lick.life * random:NextNumber(0.88, 1.15)
			live.age, live.flip = 0, 0
			live.yaw = random:NextNumber(0, 2 * math.pi)
			live.turn = -random:NextNumber(4.2, 6)
			live.strength = strength
			live.beam.Texture = Textures.get(lick.picture).id
			return true
		end
	end
	return false
end

local function between(path: Path, a: number, b: number, c: number): Vector3 -- blossom of the curve: any piece of it is again a Bezier
	local p, q, r = path[1]:Lerp(path[2], a), path[2]:Lerp(path[3], a), path[3]:Lerp(path[4], a)
	return p:Lerp(q, b):Lerp(q:Lerp(r, b), c)
end

local function along(at: Vector3, way: Vector3): CFrame
	local x = if way.Magnitude > 1e-4 then way.Unit else Vector3.xAxis
	local z = x:Cross(if math.abs(x.Y) < 0.95 then Vector3.yAxis else Vector3.zAxis).Unit
	return CFrame.fromMatrix(at, x, z:Cross(x), z)
end

-- facing: the right of the fighter, to know on which side of the picture each arm is.
function Licks.Step(self: Licks, dt: number, eye: Vector3, facing: Vector3)
	for _, live in self.list do
		local lick = live.lick
		if not lick then
			continue
		end
		live.age += dt
		local x = live.age / live.life
		local beam = live.beam
		if x >= 1 then
			live.lick = nil
			self.kit:Fade(beam, 1)
			continue
		end
		local origin = live.place()
		local out: Vector3, near: Vector3
		if lick.flat then
			live.yaw += live.turn * dt
			out = Vector3.new(math.cos(live.yaw), 0, math.sin(live.yaw))
			near = Vector3.new(-out.Z, 0, out.X)
		else
			local toEye = (eye - origin) * Vector3.new(1, 0, 1)
			near = if toEye.Magnitude > 0.05 then toEye.Unit else Vector3.zAxis
			out = Vector3.yAxis:Cross(near) -- the right of the picture
			local lean = out:Dot(facing) * live.side
			if live.flip == 0 or lean * live.flip < -0.35 then -- chosen once, changed only when the eye has really gone around
				live.flip = if lean < 0 then -1 else 1
			end
			out *= live.flip
		end
		local head = 1 - (1 - math.min(x / 0.55, 1)) ^ 2.4
		local tail = 0.86 * smooth(0.4, 1, x)
		local p0, p1, p2, p3 = between(lick.path, tail, tail, tail), between(lick.path, tail, tail, head), between(lick.path, tail, head, head), between(lick.path, head, head, head)
		local function world(p: Vector3): Vector3
			return origin + (out * p.X + Vector3.yAxis * p.Y + near * p.Z) * live.scale
		end
		local a, b, c, d = world(p0), world(p1), world(p2), world(p3)
		local first, last = beam.Attachment0 :: Attachment, beam.Attachment1 :: Attachment
		if not Config.Effects.BeamTopFirst then
			a, b, c, d = d, c, b, a
		end
		first.WorldCFrame = along(a, b - a)
		last.WorldCFrame = along(d, d - c)
		beam.CurveSize0, beam.CurveSize1 = (b - a).Magnitude, (d - c).Magnitude
		local width = lick.width * live.scale * (0.3 + 0.7 * head) * (1 - 0.5 * smooth(0.55, 1, x))
		beam.Width0, beam.Width1 = width, width
		self.kit:Fade(beam, 1 - live.strength * smooth(0, 0.08, x) * (1 - smooth(0.76, 1, x)))
	end
end

function Licks.Clear(self: Licks)
	for _, live in self.list do
		live.lick = nil
		self.kit:Fade(live.beam, 1)
	end
end

return Licks
