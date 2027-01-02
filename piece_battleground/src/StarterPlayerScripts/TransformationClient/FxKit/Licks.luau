--!strict
-- Long licks of smoke and wind, thrown once. Each one is a Beam that runs along a Bezier curve: the head shoots out, the tail follows and is drawn in.
-- The curve hangs on a moving place of the body. It is drawn facing the eye, like the smoke of a drawn film, but its depth is real: what
-- passes behind a limb is hidden by it.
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
	spread: number?, -- the whole curve moves away from its origin: size at the end of its life, 1 at the start
	rise: number?, -- studs: how high it has floated at the end of its life, once it has left the body
	tint: string?, -- colour of Config.Effects.Colors, instead of the one of all the licks of this stock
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
	way: Vector3?, -- where Z points, when the curve does not turn toward the eye: the wind of a run flows backward
}
type Fields = { kit: Kit.Kit, list: { Live }, color: ColorSequence }
export type Licks = typeof(setmetatable({} :: Fields, Licks))

local v = Vector3.new
Licks.Curl = { -- leaves the mass of smoke (Mass.luau), rolls over itself inward and floats away
	{ picture = "RibbonA", width = 3.4, life = 1.3, rise = 3, path = { v(-0.6, -1.6, -0.6), v(1.8, -0.8, -0.4), v(2.6, 1.8, 0), v(0.6, 3.4, 0) } },
	{ picture = "RibbonB", width = 2.5, life = 1.1, rise = 2.2, path = { v(0.2, -1.4, -0.4), v(2, 0, 0), v(1.5, 2.6, 0), v(-0.7, 3.8, -0.4) } },
	{ picture = "RibbonA", width = 2.1, life = 0.95, rise = 3.6, path = { v(0.6, -0.8, -0.2), v(2.2, 0.4, 0), v(1.6, 2.2, 0), v(0.2, 2.6, 0) } },
	{ picture = "Whip", width = 1, life = 0.9, rise = 2, path = { v(-0.4, -1.3, 0.6), v(2.4, -0.8, 0.8), v(2.9, 1.7, 0.4), v(1.2, 3.3, 0) } },
} :: { Lick }
Licks.Column = { -- thrown up by the release, behind the body: 1 to 3 on one side, 4 to 6 on the other
	{ picture = "RibbonA", width = 5.6, life = 1.25, rise = 2, path = { v(0.6, -1, -2.6), v(4.2, 1.6, -2.4), v(3.2, 7, -2), v(5.4, 11.4, -1.6) } },
	{ picture = "RibbonB", width = 3.8, life = 1.05, rise = 3, path = { v(1, 0.4, -2.6), v(2, 3, -2.4), v(0.6, 6.4, -2), v(1.8, 9, -1.6) } },
	{ picture = "RibbonA", width = 3.2, life = 0.9, rise = 1, path = { v(1, -2.4, -2), v(5, -2.6, -2), v(8.4, 0.2, -1.6), v(8.8, 4.4, -1.6) } },
	{ picture = "RibbonA", width = 4, life = 1.1, rise = 3, path = { v(0.8, 0.6, -2.6), v(3, 2.2, -2.4), v(4.4, 4.6, -2), v(3.4, 7.8, -1.6) } },
	{ picture = "RibbonA", width = 3, life = 0.95, rise = 1, path = { v(1, -1.4, -2), v(4.6, -1.8, -2), v(7, 0.6, -1.6), v(7.2, 3, -1.6) } },
	{ picture = "RibbonB", width = 2.4, life = 0.85, rise = 4, path = { v(1.4, 1, -2.4), v(3.6, 3.4, -2), v(1.4, 6.4, -2), v(3.4, 9.4, -1.6) } },
} :: { Lick }
Licks.Tear = { -- the cloud of the swap tears: each piece flies off its own way and thins out
	{ picture = "RibbonA", width = 4.2, life = 0.8, rise = 1.5, path = { v(1.5, 0, 2), v(5, 1, 2.6), v(8.5, 2.4, 1.6), v(11, 5.6, 0) } },
	{ picture = "RibbonA", width = 3.4, life = 0.7, rise = 2.5, path = { v(0.6, 2.4, 1), v(2.6, 6, 1), v(5.6, 8.6, 0), v(6.4, 11.6, -1) } },
	{ picture = "RibbonB", width = 3.2, life = 0.62, path = { v(2, -2.4, 2), v(5.6, -3, 2.4), v(9, -2.6, 1), v(12, -0.8, 0) } },
	{ picture = "RibbonA", width = 3, life = 0.66, rise = 1, path = { v(1.6, 1.4, -2), v(4.6, 3.6, -3), v(8.4, 4.4, -3), v(10.4, 7.4, -3) } },
} :: { Lick }
Licks.Flame = { -- ink that peels off a limb and burns upward
	{ picture = "Whip", width = 1.7, life = 0.42, rise = 0.8, path = { v(-0.3, -0.5, 0.6), v(0.8, 0, 0.6), v(0.6, 1.3, 0.3), v(1.3, 2.3, 0) } },
	{ picture = "Whip", width = 2, life = 0.38, rise = 0.6, path = { v(0.2, -0.4, -0.5), v(1, 0.2, -0.3), v(0.9, 1.1, 0), v(0.4, 2.2, 0) } },
	{ picture = "Whip", width = 1.2, life = 0.34, rise = 1, path = { v(0.1, -0.6, 0.7), v(0.5, 0.3, 0.7), v(1.3, 0.8, 0.4), v(1.2, 1.9, 0) } },
} :: { Lick }
Licks.Wisp = { -- thin, at the bitten arm
	{ picture = "Whip", width = 0.9, life = 0.8, path = { v(-0.4, -0.6, 0.6), v(1.4, 0.2, 0.9), v(0, 2, 0.8), v(1.2, 3.2, 0.3) } },
	{ picture = "Whip", width = 0.8, life = 0.7, path = { v(0.3, -0.5, 0.7), v(-1.3, 0.4, 1), v(0.2, 1.6, 0.8), v(-0.9, 2.7, 0.4) } },
} :: { Lick }
Licks.Inward = { -- drawn in from the air, toward the back: never in front of the face, the chest or the fists
	{ picture = "RibbonA", width = 3.4, life = 0.75, path = { v(8.6, 4.2, -3), v(4.6, 6.6, -2.4), v(2, 4.2, -2), v(0.6, 0.6, -1.6) } },
	{ picture = "RibbonB", width = 2.8, life = 0.7, path = { v(9, -1.9, -2.4), v(6.6, 1.2, -2), v(3.6, -1.6, -1.8), v(0.8, -0.4, -1.6) } },
	{ picture = "Whip", width = 1.3, life = 0.6, path = { v(5.4, 8, -2), v(1.2, 7.4, -2), v(2.2, 3, -2), v(0.4, 0.8, -1.6) } },
} :: { Lick }
Licks.Wind = { -- arcs of fast air around the legs, below the chest and the face; X and Z lie flat here
	{ picture = "Wind", width = 2.2, life = 0.55, path = { v(6.2, 0.5, 0), v(6.2, 1.2, 3.6), v(3.4, 2, 6), v(0, 2.6, 6) }, flat = true },
	{ picture = "Wind", width = 1.6, life = 0.5, path = { v(4.6, 0.4, 0), v(4.6, 0.7, 2.6), v(2.6, 1.2, 4.6), v(0, 2, 4.4) }, flat = true },
	{ picture = "Wind", width = 2.6, life = 0.6, path = { v(7.8, 1.6, 0), v(7.8, 1.3, 4.4), v(4.2, 1.2, 7.4), v(0, 1.4, 7.4) }, flat = true },
} :: { Lick }
Licks.Gust = { -- pressure: short broken arcs that fly off a limb
	{ picture = "Wind", width = 1, life = 0.2, spread = 2.3, path = { v(0.7, -1.5, 0.5), v(1.5, -1, 0.7), v(1.9, -0.2, 0.7), v(1.9, 0.6, 0.5) } },
	{ picture = "Wind", width = 0.8, life = 0.17, spread = 2.6, path = { v(1.7, 0, 0.4), v(1.7, 0.8, 0.6), v(1.2, 1.5, 0.6), v(0.4, 1.9, 0.4) } },
	{ picture = "Wind", width = 0.9, life = 0.22, spread = 2, path = { v(1.5, -0.8, 1), v(1.9, -0.2, 1), v(1.9, 0.5, 0.9), v(1.4, 1.1, 0.8) } },
} :: { Lick }
Licks.Ray = { -- the release: straight lines of air that shoot from the chest
	{ picture = "Wind", width = 2.4, life = 0.34, path = { v(3, 1.4, 0.5), v(7, 3.4, 0.5), v(12, 5.8, 0), v(18, 8.4, 0) } },
	{ picture = "Wind", width = 2, life = 0.3, path = { v(3.4, -0.4, 0.6), v(8, -0.6, 0.6), v(14, -0.6, 0), v(20, -0.4, 0) } },
	{ picture = "Wind", width = 2.2, life = 0.36, path = { v(1.6, 2.8, 0.2), v(3.4, 6.4, 0), v(5.4, 10.6, 0), v(7.4, 15, 0) } },
	{ picture = "Wind", width = 1.8, life = 0.28, path = { v(2.6, 2.4, 0.5), v(5.6, 5.4, 0.3), v(9.4, 9.2, 0), v(13, 13, 0) } },
	{ picture = "Wind", width = 1.8, life = 0.3, path = { v(3, -1.8, 0.8), v(6.4, -3, 0.8), v(10.6, -4, 0.4), v(15, -4.6, 0) } },
} :: { Lick }

-- Once transformed (Breeze.luau). White feathers of air that leave the waist, outward and down, or up along the arm.
Licks.Feather = {
	{ picture = "RibbonB", width = 2.2, life = 0.5, path = { v(1.8, 0.2, 0.8), v(3.1, 0.8, 1.2), v(4.5, 0.6, 1), v(5.4, -0.8, 0.6) } },
	{ picture = "Whip", width = 3, life = 0.45, path = { v(2.2, -0.8, 1), v(3.4, 0.4, 1.4), v(4.4, 1.3, 1), v(5.8, 1.8, 0.6) } },
	{ picture = "RibbonB", width = 1.6, life = 0.5, path = { v(2.6, 2.2, 0.6), v(3.8, 2.4, 0.8), v(4.7, 1.5, 0.8), v(4.8, 0, 0.6) } },
	{ picture = "Whip", width = 2.4, life = 0.4, path = { v(-0.6, 0, 1.9), v(0.8, -0.4, 2.2), v(2.4, -0.2, 2), v(3.6, 0.8, 1.4) } },
} :: { Lick }
Licks.Azure = { -- a soft pale blue light that stands beside an arm or a hip
	{ picture = "Glow", width = 0.9, life = 0.5, rise = 0.4, path = { v(2.2, -1.8, 0), v(2.9, -0.6, 0), v(3.2, 1, 0), v(2.7, 2.8, 0) }, tint = "Azure" },
	{ picture = "Glow", width = 0.7, life = 0.42, rise = 0.8, path = { v(2.6, 0.2, 0), v(3.3, 0.9, 0), v(3.8, 2, 0), v(4, 3.6, 0) }, tint = "Azure" },
	{ picture = "Whip", width = 2.6, life = 0.4, path = { v(2, -2, 0.6), v(3.2, -1.7, 0.8), v(3.9, -0.7, 0.8), v(4, 0.8, 0.6) }, tint = "Azure" },
} :: { Lick }
Licks.Stream = { -- lines of wind along the run: X outward, Y up, Z backward. They open around him and close behind
	{ picture = "Wind", width = 1.6, life = 0.42, path = { v(1, 2.4, -4.6), v(4, 3.4, -1.6), v(4.6, 3.4, 3), v(3.4, 2.6, 8) } },
	{ picture = "Wind", width = 1.3, life = 0.36, path = { v(1.2, -1, -4.4), v(4.4, -1.4, -1.4), v(4.8, -1.6, 2.6), v(3.8, -1.2, 7) } },
	{ picture = "Whip", width = 2.2, life = 0.4, path = { v(0.8, 4, -3.4), v(2.4, 5.8, -0.4), v(2.8, 5.8, 3), v(1.6, 4.6, 7.4) } },
	{ picture = "Wind", width = 1.8, life = 0.38, path = { v(2.4, 0.6, -4.8), v(5.6, 1, -1.8), v(6.2, 1, 2.6), v(5.4, 0.8, 7.6) } },
	{ picture = "Whip", width = 1.8, life = 0.34, path = { v(1.4, 0.8, 1), v(3, 0.2, 2.6), v(3, -0.6, 5), v(1.8, -0.8, 8.4) }, tint = "Azure" },
} :: { Lick }

-- The special attack (KongGun.luau). Air pulled in to the fist from outside: the place is the fist.
Licks.Drawn = {
	{ picture = "Wind", width = 1.5, life = 0.26, path = { v(7.5, 3, -2), v(4.6, 3.4, -1.6), v(2, 1.6, -0.8), v(0.5, 0.2, 0) } },
	{ picture = "Wind", width = 1.3, life = 0.24, path = { v(6.4, -2.6, -2), v(4.2, -3, -1.6), v(1.8, -1.6, -0.8), v(0.4, -0.2, 0) } },
	{ picture = "Wind", width = 1.2, life = 0.22, path = { v(1.8, 7, -2), v(2.6, 4.4, -1.6), v(1.4, 1.8, -0.8), v(0.2, 0.4, 0) } },
	{ picture = "Whip", width = 1.6, life = 0.28, path = { v(6, 5.4, -2.4), v(2.6, 5.6, -2), v(1.9, 2.4, -1), v(0.3, 0.4, 0) } },
} :: { Lick }
Licks.Coil = { -- one white thread of smoke that slides around the folds: behind them for the eye, seen on both sides
	{ picture = "Whip", width = 1.1, life = 0.3, path = { v(-3.8, -1, -0.8), v(-1.4, 1.2, -2), v(1.6, 1.3, -2), v(4, -0.2, -0.6) } },
} :: { Lick }
Licks.Tail = { -- smoke that streams back from his shoulders and hips: X outward, Y up, Z backward
	{ picture = "Whip", width = 1.5, life = 0.2, path = { v(2, 1.8, -1), v(3.4, 2.8, 0.6), v(3.6, 1.8, 2.6), v(3.4, 3, 5) } },
	{ picture = "Whip", width = 1.7, life = 0.2, path = { v(2.2, -0.2, -1), v(3.8, -0.8, 0.6), v(3.8, 0.4, 2.6), v(4.2, -0.4, 5.4) } },
	{ picture = "Shard", width = 1, life = 0.18, path = { v(2.4, 0.8, -1), v(4.2, 0.4, 0.8), v(4, 1.6, 3), v(4.8, 1.2, 5) } },
} :: { Lick }
Licks.Crescent = { -- the loop that the blow leaves under him: a white sickle that faces the eye, below the knees, then a thin one. Thrown on
	-- the side of the arm that has struck: its fist is low on the other side by then, and stays free
	{ picture = "Shard", width = 4.4, life = 0.4, path = { v(-2.9, -3.4, 0.4), v(-0.8, -5, 1), v(4.6, -5.4, 1), v(5.8, -0.2, 0.4) } },
	{ picture = "Whip", width = 2.6, life = 0.34, path = { v(-1.6, -3.9, -0.6), v(1, -5.2, -0.2), v(5.8, -4.6, 0), v(6.8, 0.8, -0.4) } },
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
			way = nil,
		}
	end
	local self: Licks = setmetatable({ kit = kit, list = list, color = ColorSequence.new(color or Kit.colors.Smoke) } :: Fields, Licks)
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

-- side: +1 when outward is the right of the fighter, -1 for the left. which: number of the lick, any when nil.
-- way: see Live. false when every beam is in use.
function Licks.Throw(self: Licks, choices: { Lick }, place: () -> Vector3, side: number, scale: number, strength: number, which: number?, way: Vector3?): boolean
	for _, live in self.list do
		if not live.lick then
			local random = self.kit.random
			local lick = choices[which or random:NextInteger(1, #choices)]
			live.lick, live.place, live.side = lick, place, side
			live.scale = scale * random:NextNumber(0.88, 1.14)
			live.life = lick.life * random:NextNumber(0.88, 1.15)
			live.age, live.flip = 0, 0
			live.yaw = random:NextNumber(0, 2 * math.pi)
			live.turn = -random:NextNumber(4.2, 6)
			live.strength, live.way = strength, way
			live.beam.Color = if lick.tint then Kit.tints[lick.tint] else self.color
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

-- facing: the right of the fighter, to know on which side of the picture each arm is. seen: 0 to 1, for all of them.
function Licks.Step(self: Licks, dt: number, eye: Vector3, facing: Vector3, seen: number)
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
		elseif live.way then
			near = live.way
			out = Vector3.yAxis:Cross(near) * live.side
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
		local size = live.scale * (1 + ((lick.spread or 1) - 1) * head)
		local float = Vector3.yAxis * ((lick.rise or 0) * live.scale * x * x)
		local function world(p: Vector3): Vector3
			return origin + (out * p.X + Vector3.yAxis * p.Y + near * p.Z) * size + float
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
		self.kit:Fade(beam, 1 - live.strength * seen * smooth(0, 0.08, x) * (1 - smooth(0.76, 1, x)))
	end
end

function Licks.Clear(self: Licks)
	for _, live in self.list do
		live.lick = nil
		self.kit:Fade(live.beam, 1)
	end
end

return Licks
