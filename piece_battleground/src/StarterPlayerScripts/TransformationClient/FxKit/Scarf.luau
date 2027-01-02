--!strict
-- The thick white scarf of smoke that never leaves the transformed fighter: an arch behind and above his head, higher on the right, that
-- comes down along his sides and closes behind his hips. Solid round lumps (the same as the cloud of the swap) flow slowly along one closed
-- curve; the curve hangs on springs, so that it floats up when he drops to the ground, swings around when he turns and streams behind when
-- he runs. The face, the chest and the fists stay free.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local Timeline = require(Shared.Timeline)
local Kit = require(script.Parent.Kit)
local Meshes = require(script.Parent.Meshes)

local Scarf = {}
Scarf.__index = Scarf

-- at: X right, Y up, Z toward the back, in studs for the final body; from the chest, in the axes of the shoulders, or from the hips.
-- size: thickness there. loose: how slowly this place follows, 1 = most.
type Mark = { at: Vector3, isLow: boolean, size: number, loose: number }
type Knot = { mark: Mark, at: Vector3, goal: Vector3, speed: Vector3 }
type Lump = { shape: Meshes.Shape, share: number, size: number, turn: CFrame, phase: number, at: Vector3, thick: number, wide: number, long: number, give: number } -- wide, long: as drawn now. give: 0 to 1, out of the way of an arm
type Fields = { kit: Kit.Kit, place: (string) -> Vector3, knots: { Knot }, lumps: { Lump }, clock: number, grown: number, isKnown: boolean }
export type Limb = { { at: Vector3, half: number } } -- places along an arm, and half of its thickness there, in studs
export type Scarf = typeof(setmetatable({} :: Fields, Scarf))

local smooth = Timeline.smooth
local UP = Vector3.yAxis
local HIPS = 1.25 -- studs from the chest down to the hips
local GROW = 0.8 -- seconds to appear, from the shoulders down
local FLOW = 0.035 -- turns of the scarf per second
local SWAY = 0.22 -- studs
local DAMP = 0.62 -- of the springs: below 1, they go a little too far and come back
local FAR = 1.2 -- studs: no place of the scarf is left further behind
local SNAP = 14 -- studs: he was moved, not running
local LOWEST = 0.35 -- studs between the floor and the smoke
local DRAWN = 8.5 -- studs: diameter of a lump as it is drawn
local CHANGE = 0.03 -- a lump is resized only when its size has changed by this share
local GIVE, QUICK, CALM = 0.9, 50, 20 -- share of its thickness that a lump gives up in front of an arm that attacks; how fast, per second, and how fast it comes back
local COVER = 0.56 -- of its thickness: a lump further than this from the next one is drawn out, so that the scarf never breaks into beads

local function mark(x: number, y: number, z: number, size: number, loose: number, isLow: boolean?): Mark
	return { at = Vector3.new(x, y, z), isLow = isLow == true, size = size, loose = loose }
end
local MARKS: { Mark } = { -- seen from behind, which is how he is seen all day, the hat, the back and the legs stay free
	mark(-2.2, 2.6, 0.7, 1, 0.4), -- behind the left shoulder
	mark(-2.1, 4.6, 0.8, 1.2, 0.7),
	mark(-0.2, 5.9, 0.7, 1.15, 1), -- above the head
	mark(1.9, 5.7, 0.6, 1.2, 1),
	mark(3.4, 5.5, 0.3, 1.35, 1), -- the high hook on the right
	mark(4.1, 3.9, 0.2, 1.1, 0.8),
	mark(2.9, 2.3, 0, 0.85, 0.4),
	mark(1.6, 0.6, -1, 0.6, 0.3), -- in front of the armpit
	mark(2.4, 0.5, -0.3, 0.8, 0.3, true),
	mark(3.5, 0.5, 0.3, 1.2, 0.6, true),
	mark(2.1, 0.5, 1.3, 0.75, 0.7, true),
	mark(0.2, 0.8, 1.5, 0.5, 0.7, true), -- behind the hips, thin: the belt and the legs are seen
	mark(-1.6, 0.6, 1.4, 0.7, 0.7, true),
	mark(-3.3, 0.8, 0.8, 1.25, 0.6, true),
	mark(-3.5, 1.5, 0.3, 1.1, 0.4, true), -- under the left elbow
	mark(-1.9, 0.7, -0.8, 0.6, 0.3),
}

-- Places of the lumps: closer to each other where the scarf is thin. KEYS[i] = share of the way at which mark i is reached.
local KEYS: { number } = {}
local function restAt(i: number): Vector3
	local one = MARKS[(i - 1) % #MARKS + 1]
	return if one.isLow then one.at - UP * HIPS else one.at
end
do
	local sum = 0
	for i = 1, #MARKS do
		KEYS[i] = sum
		sum += (restAt(i + 1) - restAt(i)).Magnitude * 2 / (MARKS[i].size + MARKS[i % #MARKS + 1].size)
	end
	for i in KEYS do
		KEYS[i] /= sum
	end
	KEYS[#MARKS + 1] = 1
end

function Scarf.new(kit: Kit.Kit, place: (string) -> Vector3): Scarf
	local knots: { Knot }, lumps: { Lump } = {}, {}
	for i, one in MARKS do
		knots[i] = { mark = one, at = Vector3.zero, goal = Vector3.zero, speed = Vector3.zero }
	end
	local random = kit.random
	local count = kit:Pick(18, 24, 32)
	for i = 1, count do
		local shape = kit:Shape(if i % 2 == 0 then "PuffA" else "PuffB", true)
		if shape then
			local turn = CFrame.Angles(random:NextNumber(-0.5, 0.5), random:NextNumber(-0.5, 0.5), random:NextNumber(-0.25, 0.25))
			table.insert(lumps, { shape = shape, share = (i - 1) / count, size = random:NextNumber(0.86, 1.18) * (32 / count) ^ 0.35 * Config.Effects.ScarfSize / DRAWN, turn = turn, phase = random:NextNumber(0, 6.28), at = Vector3.zero, thick = 0, wide = 0, long = 0, give = 0 })
		end
	end
	return setmetatable({ kit = kit, place = place, knots = knots, lumps = lumps, clock = 0, grown = 0, isKnown = false } :: Fields, Scarf)
end

-- A spring whose goal moved in a straight line during the frame: the exact movement, the same at 30 and at 144 frames per second.
local function follow(knot: Knot, goal: Vector3, dt: number, pace: number)
	local travel = (goal - knot.goal) / dt
	local late = travel * (2 * DAMP / pace) -- how far behind it stays when the goal goes on like this
	local z, speed = knot.at - knot.goal + late, knot.speed - travel
	local decay, wave = DAMP * pace, pace * math.sqrt(1 - DAMP * DAMP)
	local c, s, e = math.cos(wave * dt), math.sin(wave * dt), math.exp(-decay * dt)
	local b = (speed + z * decay) / wave
	local moved = (z * c + b * s) * e
	knot.speed = (b * wave * c - z * wave * s) * e - moved * decay + travel
	local off = moved - late
	if off.Magnitude > FAR then
		off = off.Unit * FAR
		knot.speed = travel
	end
	knot.at, knot.goal = goal + off, goal
end

-- right: the right of the fighter.
local function stepKnots(self: Scarf, dt: number, scale: number, right: Vector3)
	local place = self.place
	local chest = place("Chest")
	local line = (place("RightShoulder") - place("LeftShoulder")) * Vector3.new(1, 0.5, 1)
	local x = if line.Magnitude > 0.2 then line.Unit else right
	local z = x:Cross(UP).Unit -- the back
	local y = z:Cross(x)
	local low = (right + x * Vector3.new(1, 0, 1)) -- the hips turn half as much as the shoulders
	low = if low.Magnitude > 0.2 then low.Unit else right
	local back = low:Cross(UP)
	local hips = chest - UP * (HIPS * scale)
	local floor = place("Ground").Y + LOWEST
	for i, knot in self.knots do
		local one = knot.mark
		local wave = self.clock * 1.7 - i * 1.1
		local at = (one.at + Vector3.new(math.sin(wave), 0.8 * math.cos(wave * 0.83), 0.5 * math.sin(wave * 0.61)) * (SWAY * (0.5 + one.loose))) * scale
		local goal = if one.isLow then hips + low * at.X + UP * at.Y + back * at.Z else chest + x * at.X + y * at.Y + z * at.Z
		goal = Vector3.new(goal.X, math.max(goal.Y, floor + one.size * scale * 0.5), goal.Z)
		if self.isKnown and (goal - knot.goal).Magnitude < SNAP then
			follow(knot, goal, math.max(dt, 1e-3), 21 - 9 * one.loose)
		else
			knot.at, knot.goal, knot.speed = goal, goal, Vector3.zero
		end
	end
	self.isKnown = true
end

local function spline(a: Vector3, b: Vector3, c: Vector3, d: Vector3, x: number): Vector3
	return b + ((c - a) + ((a * 2 - b * 5 + c * 4 - d) + (b * 3 - a - c * 3 + d) * x) * x) * (0.5 * x)
end

-- Middle and thickness of the scarf at this share of the way around it.
local function read(self: Scarf, share: number): (Vector3, number)
	local i = 1
	while share >= KEYS[i + 1] do
		i += 1
	end
	local knots, n = self.knots, #self.knots
	local x = (share - KEYS[i]) / (KEYS[i + 1] - KEYS[i])
	local b, c = knots[i], knots[i % n + 1]
	return spline(knots[(i - 2) % n + 1].at, b.at, c.at, knots[(i + 1) % n + 1].at, x), b.mark.size + (c.mark.size - b.mark.size) * x
end

local function hide(lump: Lump)
	if lump.wide > 0 then
		lump.wide = 0
		lump.shape.part.Transparency = 1
	end
end

-- How much a lump hides a part of this arm from the eye, 0 to 1.
local function veil(lump: Lump, eye: Vector3, arm: Limb): number
	local look = lump.at - eye
	local far = look.Magnitude
	if far < 0.1 then
		return 1
	end
	look /= far
	local nearest, last: Vector3? = math.huge, nil
	for _, place in arm do
		local to = place.at - eye
		local deep = to:Dot(look)
		if deep <= far - place.half then
			last = nil
			continue
		end
		local at = to * (far / deep) - look * far -- seen on the lump, from its middle
		local span = at - (last or at)
		local long = span:Dot(span)
		local close = at - span * (if long > 0 then math.clamp(at:Dot(span) / long, 0, 1) else 0)
		nearest = math.min(nearest, close.Magnitude - place.half * 0.7)
		last = at
	end
	local edge = lump.thick / 2
	return 1 - smooth(edge, edge + 0.9, nearest)
end

-- seen: 0 to 1, how much of it there is; it swells lump after lump from the shoulders. scale: of the body. arm: the one that attacks; the
-- scarf gets out of its way.
function Scarf.Step(self: Scarf, dt: number, seen: number, scale: number, eye: Vector3, right: Vector3, arm: Limb?)
	self.clock += dt
	self.grown = math.min(self.grown + dt / GROW, 1)
	stepKnots(self, dt, scale, right)
	local toEye = (eye - self.place("Chest")) * Vector3.new(1, 0, 1)
	local near = if toEye.Magnitude > 0.05 then toEye.Unit else Vector3.zAxis
	local lit = CFrame.lookAt(Vector3.zero, -near) -- the light drawn on the lumps comes from the upper left of the picture
	local clear = smooth(2.5, 5.5, (eye - self.place("Head")).Magnitude) -- like the body, when the player looks from his own eyes
	local lumps = self.lumps
	for _, lump in lumps do
		local share = (lump.share + self.clock * FLOW) % 1
		lump.at, lump.thick = read(self, share)
		local late = math.min(math.abs(share - 0.12), 1 - math.abs(share - 0.12)) * 1.1 -- 0.12: above the head
		lump.thick *= scale * (1 + 0.07 * math.sin(self.clock * 1.3 + lump.phase)) * smooth(late, late + 0.45, self.grown) * seen * clear
	end
	for _, lump in lumps do
		if arm or lump.give > 0.01 then
			local wanted = if arm then veil(lump, eye, arm) else 0
			lump.give += (wanted - lump.give) * (1 - math.exp(-(if wanted > lump.give then QUICK else CALM) * dt))
			lump.thick *= 1 - GIVE * lump.give
		end
	end
	local across = UP:Cross(near) -- the right of the picture
	for i, lump in lumps do
		if lump.thick < 0.1 then
			hide(lump)
			continue
		end
		-- drawn out along the scarf, as it lies in the picture; turned so that the light of its drawing still comes from above
		local way = (lumps[i % #lumps + 1].at - lumps[(i - 2) % #lumps + 1].at) / 2
		local x, y = way:Dot(across), way:Dot(UP)
		local stretch = math.clamp(math.sqrt(x * x + y * y) / (COVER * lump.thick), 1, 2.6)
		local lean = math.atan2(-x, y)
		local quarters = math.round(lean / (math.pi / 2))
		lean -= quarters * math.pi / 2
		local wide, long = lump.thick * lump.size / stretch ^ 0.25, lump.thick * lump.size * stretch ^ 0.75
		if quarters % 2 == 1 then
			wide, long = long, wide
		end
		local shape = lump.shape
		local frame = CFrame.new(lump.at) * lit * CFrame.Angles(0, 0, lean) * lump.turn
		if math.abs(wide - lump.wide) > CHANGE * lump.wide or math.abs(long - lump.long) > CHANGE * lump.long then
			if lump.wide == 0 then
				shape.part.Transparency = 0
			end
			lump.wide, lump.long = wide, long
			Meshes.place(shape, frame, Vector3.new(wide, long, wide))
		else
			shape.part.CFrame = frame * shape.turn
		end
	end
end

-- A place of the smoke on this side, for the wisps that leave it; isLow: at the hips.
function Scarf.Pick(self: Scarf, side: number, isLow: boolean): () -> Vector3
	local open: { Knot } = {}
	for _, knot in self.knots do
		if knot.mark.isLow == isLow and knot.mark.at.X * side > 0.5 then
			table.insert(open, knot)
		end
	end
	local knot = open[self.kit.random:NextInteger(1, #open)]
	return function()
		return knot.at
	end
end

-- The eye went too far: it will be there at once when it comes back.
function Scarf.Clear(self: Scarf)
	self.isKnown = false
	for _, lump in self.lumps do
		hide(lump)
	end
end

return Scarf
