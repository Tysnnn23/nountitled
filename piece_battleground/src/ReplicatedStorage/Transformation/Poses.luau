--!strict
-- What the fighter does, without knowing how: every pose is a small set of readable parameters, which Rig.luau turns into bones.
-- Space: right +X, up +Y, forward -Z, origin on the ground under the player, one unit = one stud at the final size.
-- Angles in degrees: (lean forward, turn to the left, tilt to the right). Limbs are directions, feet are places on the ground.
local Timeline = require(script.Parent.Timeline)

local Poses = {}

local v = Vector3.new
local clamp, min, sin, cos, pi, floor = math.clamp, math.min, math.sin, math.cos, math.pi, math.floor
local smooth = Timeline.smooth
local function min1(x: number): number
	return min(x, 1)
end
local function max0(x: number): number
	return clamp(x, 0, 1)
end

export type Pose = {
	Air: Vector3, -- lifts the whole body, feet included
	Root: Vector3, -- pelvis
	Hips: Vector3,
	Chest: Vector3,
	Head: Vector3,
	RArm: Vector3, -- shoulder -> elbow
	RFore: Vector3, -- elbow -> fist
	RTwist: Vector3, -- turn of the upper arm, turn of the forearm
	RShoulder: Vector3, -- added to the natural place of the shoulder
	LArm: Vector3,
	LFore: Vector3,
	LTwist: Vector3,
	LShoulder: Vector3,
	RFoot: Vector3, -- ball of the foot
	RSole: Vector3, -- (heel raised, turn to the left, tilt)
	RKnee: Vector3, -- where the knee points
	LFoot: Vector3,
	LSole: Vector3,
	LKnee: Vector3,
	Torso: Vector3, -- width, drop of the belly, depth; 1, 0, 1 = as built
	Arms: Vector3, -- thickness right, left
	Fists: Vector3,
	Legs: Vector3,
	Bite: Vector3, -- (how much the left forearm is held in the mouth, how far from the elbow)
	[string]: Vector3,
}

-- The stance of the last shot: right fist forward, left arm raised and folded, knees wide open, on the toes.
local STANCE: Pose = {
	Air = v(0, 0, 0),
	Root = v(0, 2.92, 0.1),
	Hips = v(8, -6, 2),
	Chest = v(10, 10, 4),
	Head = v(4, -4, 3),
	RArm = v(0.72, -0.12, -0.62),
	RFore = v(0.05, 0.02, -1),
	RTwist = v(0, 0, 0),
	RShoulder = v(0.1, 0.1, -0.1),
	LArm = v(-0.84, 0.49, 0.2),
	LFore = v(0.38, -0.42, -0.8),
	LTwist = v(0, 0, 0),
	LShoulder = v(0, 0, 0),
	RFoot = v(0.85, 0, -0.15),
	RSole = v(26, -14, 0),
	RKnee = v(0.9, 0, -0.75),
	LFoot = v(-0.95, 0, 0.1),
	LSole = v(30, 18, 0),
	LKnee = v(-0.95, 0, -0.65),
	Torso = v(1, 0, 1),
	Arms = v(1, 1, 0),
	Fists = v(1, 1, 0),
	Legs = v(1, 1, 0),
	Bite = v(0, 1.75, 0),
}
Poses.Stance = STANCE

local NAMES: { string } = {}
for name in STANCE do
	table.insert(NAMES, name)
end
table.sort(NAMES)
Poses.Names = NAMES

function Poses.new(): Pose
	return table.clone(STANCE)
end
function Poses.copy(from: Pose, into: Pose)
	for _, name in NAMES do
		into[name] = from[name]
	end
end
function Poses.mix(a: Pose, b: Pose, share: number, into: Pose)
	for _, name in NAMES do
		into[name] = a[name] + (b[name] - a[name]) * share
	end
end

-- ------------------------------------------------------------------ tracks: each parameter has its own keys, joined by smooth curves
type Key = { [any]: any } -- { time, Name = value, ... }; a parameter that a key does not mention simply passes through
type Track = { times: { number }, values: { Vector3 }, slopes: { Vector3 } }

-- Slope of a key: none at a turning point, otherwise the gentlest of both sides, so that a curve never goes past its keys.
local function slope(before: number, after: number): number
	if before * after <= 0 then
		return 0
	end
	local mean = (before + after) / 2
	local most = 2.6 * math.min(math.abs(before), math.abs(after))
	return clamp(mean, -most, most)
end

local function tracks(keys: { Key }): { [string]: Track }
	local out: { [string]: Track } = {}
	for _, key in keys do
		for name, value in key do
			if type(name) == "string" then
				assert(STANCE[name], name)
				local track = out[name] or { times = {}, values = {}, slopes = {} }
				out[name] = track
				table.insert(track.times, key[1])
				table.insert(track.values, value)
			end
		end
	end
	for _, track in out do
		local times, values = track.times, track.values
		for i, value in values do
			if i == 1 or i == #values then
				track.slopes[i] = Vector3.zero
			else
				local a = (value - values[i - 1]) / (times[i] - times[i - 1])
				local b = (values[i + 1] - value) / (times[i + 1] - times[i])
				track.slopes[i] = v(slope(a.X, b.X), slope(a.Y, b.Y), slope(a.Z, b.Z))
			end
		end
	end
	return out
end

local function read(track: Track, t: number): Vector3
	local times, values = track.times, track.values
	local last = #times
	if t <= times[1] then
		return values[1]
	elseif t >= times[last] then
		return values[last]
	end
	local i = 1
	while times[i + 1] < t do
		i += 1
	end
	local long = times[i + 1] - times[i]
	local x = (t - times[i]) / long
	local x2, x3 = x * x, x * x * x
	return values[i] * (2 * x3 - 3 * x2 + 1) + track.slopes[i] * ((x3 - 2 * x2 + x) * long) + values[i + 1] * (3 * x2 - 2 * x3) + track.slopes[i + 1] * ((x3 - x2) * long)
end

-- ------------------------------------------------------------------ the 9 seconds
Poses.tracks, Poses.read = tracks, read -- AvatarPose.luau uses the same curves
local NINE = tracks({
	-- the avatar has just bitten its left forearm: same pose, slim body
	{ 1, Root = v(0, 3.15, 0.35), Hips = v(14, 8, -2), Chest = v(24, 24, -4), Head = v(26, 2, 6),
		RArm = v(0.55, -0.72, 0.42), RFore = v(0.2, -0.75, -0.62), RTwist = v(0, 0, 0), RShoulder = v(0, 0.1, 0.05),
		LArm = v(-0.5, -0.02, -0.86), LFore = v(0.9, 0.02, 0.42), LTwist = v(0, 0, 0), LShoulder = v(-0.4, 0.1, 0.55),
		RFoot = v(0.95, 0, 1.15), RSole = v(18, -22, 0), RKnee = v(0.55, 0, -0.85),
		LFoot = v(-0.95, 0, -0.85), LSole = v(0, 14, 0), LKnee = v(-0.4, 0, -0.9),
		Torso = v(1, 0, 1), Arms = v(1, 1, 0), Fists = v(1, 1, 0), Legs = v(1, 1, 0), Bite = v(1, 2.1, 0) },
	-- effort: the whole body folds on the arm while the first air goes in
	{ 1.35, Root = v(0, 2.95, 0.3), Chest = v(30, 20, -6), Head = v(32, 6, 8), RArm = v(0.7, -0.6, 0.45), RFore = v(0.25, -0.5, -0.8) },
	{ 1.75, Root = v(0, 3, 0.25), Hips = v(12, 6, -2), Chest = v(20, 26, -2), Head = v(20, -2, 10), LArm = v(-0.62, 0.05, -0.8), Bite = v(1, 2.1, 0) },
	-- lets go, gasps: the air leaves the arm for the chest
	{ 2.05, Root = v(0, 3.3, 0.15), Hips = v(4, 2, 0), Chest = v(-6, 12, 2), Head = v(-34, 4, -4), RArm = v(0.82, -0.45, 0.3), RFore = v(0.5, -0.75, -0.35),
		LArm = v(-0.86, -0.05, -0.4), LFore = v(0.1, -0.5, -0.86), Bite = v(0, 2.1, 0), LShoulder = v(-0.1, 0.1, 0.1) },
	{ 2.35, Root = v(0, 3.42, 0.1), Hips = v(-4, 0, 1), Chest = v(-14, 4, 2), Head = v(-26, -4, -2), LArm = v(-0.88, -0.35, 0.1), LFore = v(0, -0.75, -0.66), RShoulder = v(0.1, 0.25, 0.1), Torso = v(1.02, -0.12, 1.06) },
	-- then the legs: pushed upwards, feet sliding apart
	{ 2.7, Root = v(0, 3.3, 0.1), Hips = v(6, -4, 0), Chest = v(4, -6, -3), Head = v(6, -8, 4), RArm = v(0.78, -0.6, 0.1), RFore = v(0.35, -0.72, -0.6), RFoot = v(1.1, 0, 0.75), RSole = v(6, -24, 0), LFoot = v(-1.15, 0, -0.35), LSole = v(0, 22, 0), Torso = v(1, 0, 1) },
	-- gathers everything before the coating
	{ 3.05, Root = v(0, 2.75, 0.3), Hips = v(20, -2, 0), Chest = v(36, 2, 2), Head = v(40, 4, -4), RArm = v(0.5, -0.78, -0.38), RFore = v(-0.5, 0.3, -0.8), LArm = v(-0.42, -0.8, -0.42), LFore = v(0.62, 0.5, -0.6), RShoulder = v(-0.1, 0.1, -0.2), LShoulder = v(0.1, 0.1, -0.1),
		RKnee = v(0.8, 0, -0.7), LKnee = v(-0.75, 0, -0.75) },
	-- arms thrown open, fists closing, head still low
	{ 3.45, Root = v(0, 2.85, 0.15), Hips = v(8, 0, 0), Chest = v(12, -3, 2), Head = v(34, 0, 0), RArm = v(0.86, -0.5, 0.1), RFore = v(0.3, -0.72, -0.62), LArm = v(-0.82, -0.56, 0.12), LFore = v(0.2, -0.35, -0.9), RShoulder = v(0.1, 0.3, 0), LShoulder = v(0, 0.3, 0), Fists = v(0.9, 0.9, 0) },
	{ 3.8, Root = v(0, 2.72, 0.15), Chest = v(16, 2, -1), Head = v(30, 2, -4), RArm = v(0.82, -0.56, -0.05), RFore = v(0.15, -0.5, -0.85), LArm = v(-0.77, -0.64, 0.05), LFore = v(0.34, -0.2, -0.9), Fists = v(1.06, 1.06, 0) },
	-- the head comes up: the look of the fighter
	{ 4.3, Root = v(0, 2.95, 0.05), Hips = v(4, 0, 0), Chest = v(-4, 0, 1), Head = v(-16, 0, 3), RArm = v(0.9, -0.4, 0.15), RFore = v(0.42, -0.72, -0.55), LArm = v(-0.88, -0.45, 0.18), LFore = v(0.12, -0.4, -0.9), Fists = v(1, 1, 0) },
	{ 4.75, Root = v(0, 2.98, 0.05), Hips = v(4, 0, 0), Chest = v(-2, 3, -1), Head = v(-8, 2, -2), RArm = v(0.88, -0.42, 0.05), LArm = v(-0.88, -0.45, 0.1), RFoot = v(1.05, 0, 0.35), RSole = v(8, -20, 0), LFoot = v(-1.1, 0, -0.1), LSole = v(8, 20, 0) },
	-- first bounce: down to gather, then up
	{ 5.1, Root = v(0, 2.3, 0.15), Hips = v(16, 0, 0), Chest = v(22, 0, 0), Head = v(10, 0, 0), RArm = v(0.8, -0.56, 0.2), RFore = v(0.3, -0.7, -0.65), LArm = v(-0.8, -0.5, 0.2), LFore = v(-0.05, -0.6, -0.8), RKnee = v(0.9, 0, -0.7), LKnee = v(-0.95, 0, -0.65) },
	{ 5.34, Root = v(0, 3.15, 0), Hips = v(2, -2, 2), Chest = v(-4, -4, 4), Head = v(-6, -2, 4), RArm = v(0.86, -0.3, -0.1), RFore = v(0.35, -0.4, -0.85), LArm = v(-0.88, 0.02, 0.15), LFore = v(0.05, -0.4, -0.9) },
	{ 5.72, Root = v(0, 2.9, 0.05), Hips = v(6, 2, 0), Chest = v(6, 4, 0), Head = v(2, 0, 2), RFoot = v(0.95, 0, 0), RSole = v(26, -14, 0), LFoot = v(-1, 0, 0), LSole = v(26, 18, 0) },
	{ 5.95, Chest = v(18, 6, -3), Head = v(8, -2, 0) },
	{ 6.2, Root = v(0, 2.95, 0), Hips = v(4, -4, 2), Chest = v(0, -6, 4), Head = v(-4, 2, -2), RArm = v(0.84, -0.28, -0.25), RFore = v(0.25, -0.25, -0.93), LArm = v(-0.86, 0.2, 0.15), LFore = v(0.25, -0.42, -0.86) },
	{ 6.44, Hips = v(8, -2, 0), Chest = v(8, 2, 2), Head = v(4, 0, 0) },
	-- last big one: the right fist is pulled back in the air, and comes forward with the landing
	{ 6.66, Root = v(0, 2.85, 0.05), Chest = v(16, -8, 2), Head = v(8, 0, 2) },
	{ 6.98, Root = v(0, 2.95, 0.05), Hips = v(4, -14, 2), Chest = v(2, -28, 6), Head = v(-2, 6, 2), RArm = v(0.86, -0.18, 0.42), RFore = v(0.25, -0.05, -0.96), RShoulder = v(0, 0.1, 0.25), LArm = v(-0.72, 0.28, -0.5), LFore = v(0.5, -0.4, -0.72) },
	{ 7.14, Chest = v(8, -18, 4), RArm = v(0.84, -0.14, 0.1) },
	{ 7.28, Root = v(0, 2.9, -0.05), Hips = v(10, 2, 2), Chest = v(14, 22, 2), Head = v(6, -6, 4), RArm = v(0.55, -0.1, -0.84), RFore = v(-0.02, 0.02, -1), RShoulder = v(0.1, 0.1, -0.35), LArm = v(-0.84, 0.52, 0.3), LFore = v(0.42, -0.5, -0.72), RKnee = v(0.9, 0, -0.75), LKnee = v(-0.95, 0, -0.65), RFoot = v(0.85, 0, -0.15), LFoot = v(-0.95, 0, 0.1) },
	{ 7.5, Root = STANCE.Root, Hips = STANCE.Hips, Chest = STANCE.Chest, Head = STANCE.Head, RArm = STANCE.RArm, RFore = STANCE.RFore, RShoulder = STANCE.RShoulder, LArm = STANCE.LArm, LFore = STANCE.LFore, RSole = STANCE.RSole, LSole = STANCE.LSole },
	-- gathers for the roar
	{ 7.7, Chest = v(4, 6, 3), Head = v(0, -2, 2), RArm = v(0.74, -0.1, -0.58), LArm = v(-0.84, 0.46, 0.05) },
	{ 7.96, Root = v(0, 2.45, 0.2), Hips = v(20, 0, 0), Chest = v(38, 2, 0), Head = v(40, 0, 0), RArm = v(0.55, -0.66, -0.5), RFore = v(-0.66, 0.3, -0.7), LArm = v(-0.5, -0.6, -0.62), LFore = v(0.74, 0.55, -0.4), RShoulder = v(-0.1, 0, -0.2), LShoulder = v(0.15, 0, -0.1), RSole = v(4, -18, 0), LSole = v(4, 20, 0), RFoot = v(1, 0, 0), LFoot = v(-1.05, 0, 0.1), Torso = v(0.97, 0.05, 0.97), Fists = v(0.95, 0.95, 0) },
	-- the shockwave leaves
	{ 8.13, Root = v(0, 3.25, -0.1), Hips = v(-6, 0, 0), Chest = v(-20, 0, 0), Head = v(-34, 0, 0), RArm = v(0.93, -0.06, 0.32), RFore = v(0.72, 0.36, -0.55), LArm = v(-0.9, 0.05, 0.35), LFore = v(-0.1, 0.62, -0.72), RShoulder = v(0.15, 0.2, 0.15), LShoulder = v(-0.1, 0.2, 0.15), Torso = v(1.07, -0.1, 1.08), Fists = v(1.08, 1.08, 0), Arms = v(1.04, 1.04, 0) },
	{ 8.5, Root = v(0, 3.12, -0.05), Hips = v(-4, 2, 1), Chest = v(-15, 3, 2), Head = v(-28, 3, 3), RArm = v(0.94, -0.14, 0.24), RFore = v(0.68, 0.12, -0.66), LArm = v(-0.92, 0, 0.28), LFore = v(-0.08, 0.5, -0.8), Torso = v(1.03, 0, 1.04), Fists = v(1, 1, 0), Arms = v(1, 1, 0) },
	-- and back to the stance, already bouncing
	{ 8.74, Root = v(0, 2.7, 0.05), Hips = v(8, 0, 2), Chest = v(12, 6, 2), Head = v(0, 0, 2), RArm = v(0.86, -0.3, -0.1), RFore = v(0.3, -0.1, -0.94), LArm = v(-0.9, 0.25, 0.2), LFore = v(0.3, -0.05, -0.9), RShoulder = v(0.1, 0.1, 0), LShoulder = v(0, 0, 0), RFoot = STANCE.RFoot, LFoot = STANCE.LFoot, RSole = v(20, -14, 0), LSole = v(24, 18, 0), Torso = v(1, 0, 1) },
	{ 9, Root = STANCE.Root, Hips = STANCE.Hips, Chest = STANCE.Chest, Head = STANCE.Head, RArm = STANCE.RArm, RFore = STANCE.RFore, RShoulder = STANCE.RShoulder, LArm = STANCE.LArm, LFore = STANCE.LFore, RSole = STANCE.RSole, LSole = STANCE.LSole },
})

-- The second before: the same movement on the avatar of the player (distances as shares of its leg length).
-- stop and lean, tense, head thrown back while the forearm rises, bite, hold.
Poses.Avatar = tracks({
	{ 0, Root = v(0, -0.02, 0), Hips = v(2, 0, 0), Chest = v(3, 0, 0), Head = v(0, 0, 0), RArm = v(0.16, -1, 0.05), RFore = v(0.05, -1, -0.2), LArm = v(-0.16, -1, 0.05), LFore = v(-0.05, -1, -0.2), RFoot = v(0.04, 0, 0), LFoot = v(-0.04, 0, 0), RSole = v(0, -4, 0), LSole = v(0, 4, 0), RKnee = v(0.25, 0, -1), LKnee = v(-0.25, 0, -1), Bite = v(0, 0.7, 0) },
	{ 0.2, Root = v(0, -0.12, 0.02), Hips = v(12, 2, 0), Chest = v(18, 2, 0), Head = v(16, 0, 0), RArm = v(0.5, -0.84, 0.28), RFore = v(0.2, -0.75, -0.62), LArm = v(-0.5, -0.84, 0.28), LFore = v(-0.2, -0.75, -0.62) },
	{ 0.3, Root = v(0, -0.15, 0.02), Chest = v(20, 4, 0), Head = v(20, 0, 0), LArm = v(-0.52, -0.8, 0.2), LFore = v(0.1, -0.5, -0.85) },
	{ 0.52, Root = v(0, -0.05, 0.05), Hips = v(0, 6, 0), Chest = v(-12, 14, 0), Head = v(-46, 4, 0), RArm = v(0.6, -0.7, 0.45), RFore = v(0.25, -0.75, -0.6), LArm = v(-0.74, -0.34, -0.6), LFore = v(0.86, 0.12, -0.5), Bite = v(0, 0.7, 0), RFoot = v(0.14, 0, 0.3), LFoot = v(-0.12, 0, -0.28), RSole = v(12, -18, 0), LSole = v(0, 12, 0) },
	{ 0.58, Head = v(-46, 4, 0), Chest = v(-10, 16, 0), Bite = v(0.35, 0.7, 0) },
	{ 0.72, Root = v(0, -0.16, 0.06), Hips = v(15, 8, -2), Chest = v(27, 25, -4), Head = v(34, 2, 6), LArm = v(-0.62, 0.08, -0.78), LFore = v(0.9, 0.05, 0.3), Bite = v(1, 0.7, 0), RArm = v(0.55, -0.72, 0.5), RFore = v(0.2, -0.75, -0.62) },
	{ 1, Root = v(0, -0.14, 0.08), Hips = v(14, 8, -2), Chest = v(24, 24, -4), Head = v(27, 2, 6), RArm = v(0.55, -0.72, 0.42), RFore = v(0.2, -0.72, -0.66) },
})

-- Bounces: { leaves the ground, lands, height }.
local HOPS = { { 5.3, 5.72, 0.75 }, { 6.02, 6.44, 1.05 }, { 6.74, 7.16, 1.15 }, { 7.54, 7.88, 0.4 }, { 8.76, 9, 0.3 } }

function Poses.beat(t: number): number -- number of landings so far
	local count = 0
	for _, hop in HOPS do
		if t >= hop[2] then
			count += 1
		end
	end
	return count
end

-- A body of soft matter that lands: goes down fast, comes up slowly. x from 0 (touch) to 1 (leaves again).
local function dip(x: number): number
	return if x <= 0 or x >= 1 then 0 else sin(pi * x ^ 0.72)
end

-- Legs stretched by the push (up on the toes), or reaching for the ground before the touch.
local function push(pose: Pose, share: number)
	pose.Root += v(0, 0.2 * share, 0)
	pose.RSole += v(24 * share, 0, 0)
	pose.LSole += v(20 * share, 0, 0)
	pose.Torso -= v(0.035 * share, 0, 0.03 * share)
end
local function reach(pose: Pose, share: number)
	pose.Root += v(0, 0.1 * share, 0)
end

-- In the air, x from 0 to 1: folded in the middle. hang = 2 for a real fall, more to float at the top.
local function flight(pose: Pose, x: number, height: number, hang: number)
	local strong = min1(height)
	local fold = sin(pi * x) ^ 2 * strong
	pose.Air = v(0, height * (1 - math.abs(2 * x - 1) ^ hang), 0)
	push(pose, (1 - smooth(0, 0.35, x)) * strong)
	reach(pose, smooth(0.7, 1, x) * strong)
	pose.Root -= v(0, 0.06 * fold, 0)
	pose.RFoot += v(-0.12 * fold, 0.24 * fold, 0.1 * fold)
	pose.LFoot += v(0.14 * fold, 0.16 * fold, 0.16 * fold)
	pose.RSole += v(14 * fold, 0, 0)
	pose.LSole += v(18 * fold, 0, 0)
end

-- On the ground, x from 0 (touch) to 1: knees, belly and heels go down.
local function impact(pose: Pose, x: number, depth: number)
	local down = dip(x)
	local first = smooth(0, 0.12, x) * (1 - smooth(0.3, 0.8, x)) -- the flesh spreads just after the touch
	pose.Root -= v(0, down * depth, -0.12 * down * depth)
	pose.Hips += v(8 * down * depth, 0, 0)
	pose.Chest += v(9 * down * depth, 0, 0)
	pose.Head -= v(5 * down * depth, 0, 0)
	pose.Torso += v(0.1 * first * depth, 0.1 * first * depth, 0.08 * first * depth)
	pose.Arms += v(0.06 * first * depth, 0.05 * first * depth, 0)
	pose.Legs += v(0.1 * first * depth, 0.1 * first * depth, 0)
	local heel = down * min1(depth)
	pose.RSole -= v(0.55 * heel * max0(pose.RSole.X / 30) * 30, 0, 0)
	pose.LSole -= v(0.45 * heel * max0(pose.LSole.X / 30) * 30, 0, 0)
	reach(pose, 1 - smooth(0, 0.25, x))
end

-- Trembling of a muscle at its limit: two beats that never repeat together.
local function shake(t: number, seed: number): number
	return sin(t * 71 + seed * 2.3) * 0.6 + sin(t * 47.3 + seed * 5.1) * 0.5
end
local function tension(t: number): number
	return smooth(1, 1.15, t) * (1 - smooth(1.9, 2.1, t)) * 1.1 + smooth(2.3, 2.6, t) * (1 - smooth(2.9, 3.1, t)) * 0.5 + smooth(3.35, 3.6, t) * (1 - smooth(4.6, 4.9, t)) * 0.9 + smooth(7.75, 7.92, t) * (1 - smooth(7.96, 8.02, t)) * 1.2 + smooth(8.05, 8.15, t) * (1 - smooth(8.4, 8.65, t)) * 1.3
end

function Poses.transformation(t: number, into: Pose)
	for _, name in NAMES do
		local track = NINE[name]
		into[name] = if track then read(track, t) else STANCE[name]
	end
	for i, hop in HOPS do
		local off, on, height = hop[1], hop[2], hop[3]
		if t >= off and t < on then
			flight(into, (t - off) / (on - off), height, 2)
		elseif t >= off - 0.12 and t < off then
			push(into, smooth(off - 0.12, off, t) * min1(height))
		elseif t >= on then
			local after = HOPS[i + 1]
			local long = if after then min(after[1] - on, 0.42) else 0.4
			if t < on + long then
				impact(into, (t - on) / long, 0.35 + 0.45 * height)
			end
		end
	end
	Poses.tremble(into, t, tension(t))
end
function Poses.tremble(into: Pose, t: number, force: number)
	if force > 0.01 then
		into.Chest += v(shake(t, 1), shake(t, 2), shake(t, 3)) * (0.9 * force)
		into.Head += v(shake(t, 4), shake(t, 5), shake(t, 6)) * (1.3 * force)
		into.Hips += v(shake(t, 7), 0, shake(t, 8)) * (0.5 * force)
		into.RArm += v(0, shake(t, 9), shake(t, 10)) * (0.014 * force)
		into.RFore += v(shake(t, 11), shake(t, 12), 0) * (0.024 * force)
		into.LArm += v(0, shake(t, 13), shake(t, 14)) * (0.01 * force)
		into.LFore += v(shake(t, 15), shake(t, 16), 0) * (0.02 * force)
	end
end

-- ------------------------------------------------------------------ once transformed
local CONTACT = 0.27 -- share of a bounce spent on the ground
local HOP = 0.62 -- height of a bounce

-- The bounce of the last shot: a quick dip on the toes, a soft push, then a long float. beat counts the landings (not an integer in between).
function Poses.idle(beat: number, into: Pose)
	Poses.copy(STANCE, into)
	local x = beat - floor(beat)
	local odd = if floor(beat) % 2 == 0 then 1 else -1 -- the weight changes side each time
	local wave = sin(beat * pi) -- slow sway, two bounces long
	local breath = sin(beat * 2 * pi - 1.1)
	into.Hips += v(0, 2.5 * wave, 0)
	into.Chest += v(-2 * breath, 3.5 * wave, 1.5 * sin(beat * pi + 0.7))
	into.Head += v(2 * breath, -3 * wave, 1.2 * odd * breath)
	into.RArm += v(0.03 * wave, 0.06 * breath, 0)
	into.RFore += v(0.05 * wave, -0.04 * breath, 0)
	into.LArm += v(0, 0.05 * sin(beat * 2 * pi - 1.9), 0.05 * wave)
	into.LFore += v(-0.06 * wave, 0.05 * breath, 0)
	into.Root += v(0.07 * wave, 0, 0)
	local late
	if x < CONTACT then
		local on = x / CONTACT
		impact(into, on, 0.85)
		push(into, smooth(0.62, 1, on) * HOP)
		late = 1 - smooth(0, 0.3, on)
	else
		flight(into, (x - CONTACT) / (1 - CONTACT), HOP, 2.6)
		late = smooth(0.8, 1, x)
		odd = -odd -- already the next landing
	end
	-- one foot touches just before the other, each in turn
	if odd > 0 then
		into.LFoot += v(0, 0.16 * late, 0)
	else
		into.RFoot += v(0, 0.16 * late, 0)
	end
end

-- Where a foot is during a stride. p = 0 when it touches, `duty` = share of the stride on the ground.
-- Returns: distance along the way (1 = half a step ahead, -1 = behind), height, how much the heel is raised.
local function foot(p: number, duty: number): (number, number, number)
	p -= floor(p)
	if p < duty then
		local x = p / duty
		return 1 - 2 * x, 0, smooth(0.5, 1, x)
	end
	local x = (p - duty) / (1 - duty)
	local m = -2 * (1 - duty) / duty -- leaves and comes back with the speed of the ground
	local x2, x3 = x * x, x * x * x
	local along = -(2 * x3 - 3 * x2 + 1) + m * (x3 - 2 * x2 + x) + (3 * x2 - 2 * x3) + m * (x3 - x2)
	return along, sin(pi * x ^ 0.8), 1 - smooth(0.25, 0.85, x)
end

-- Walk and run. stride counts full cycles (right foot touches at 0, left at 0.5), way is the direction in the axes of the player,
-- run goes from 0 (walk) to 1, length is the distance of one cycle: the feet on the ground never slide.
function Poses.move(stride: number, way: Vector3, run: number, length: number, into: Pose)
	Poses.copy(STANCE, into)
	local duty = 0.6 - 0.25 * run
	local half = length * duty / 2
	local ahead = -way.Z
	local side = way.X
	local cycle = stride * 2 * pi
	local sway = sin(cycle + 0.35) -- +1 when the weight is on the right foot
	local front = 1 - 2 * smooth(0, -0.6, ahead) -- 1, or -1 when walking backwards
	local twist = cos(cycle) * front -- +1 when the right foot is in front
	local step = (stride * 2) % 1 -- 0 at each contact
	local face = clamp(side, -1, 1) * -front * 38 -- the hips turn towards the way, the chest less, the eyes not at all

	-- up and down: the walk rises over the leg, the run falls on it and flies to the next
	local low = cos(2 * pi * (step - 0.12))
	local contact = 2 * duty
	local air = 0
	local squash = 0
	if contact < 1 then
		if step > contact then
			local x = (step - contact) / (1 - contact)
			air = 4 * x * (1 - x) * 0.5 * smooth(0.3, 1, run)
		else
			squash = sin(pi * (step / contact) ^ 0.8) * run
		end
	end
	into.Air = v(0, air, 0)
	into.Root = v(0.2 * sway * (1 - 0.5 * run), 3.32 - 0.14 * run - 0.13 * low * (1 - run) - 0.36 * squash, 0.1 - 0.1 * ahead * run)
	into.Hips = v(6 + 8 * run * ahead, face + 10 * twist, -4 * sway * (1 - 0.4 * run) + 5 * side * run)
	into.Chest = v(10 + 13 * run * ahead + 5 * squash + 2.5 * low * (1 - run), face * 0.45 - (9 + 7 * run) * twist, 4 * sway + 6 * side * run)
	into.Head = v(2 + 4 * run * ahead - 2 * low, face * 0.1 - 2 * twist, -1.5 * sway)
	into.Torso = v(1 + 0.05 * squash, 0.07 * squash, 1 + 0.04 * squash)
	into.Legs = v(1 + 0.06 * squash, 1 + 0.06 * squash, 0)

	local raise = 0.5 + 0.75 * run
	for i = 1, 2 do
		local right = i == 1
		local along, height, heel = foot(stride + (if right then 0 else 0.5), duty)
		local out = (if right then 1 else -1) * (0.62 - 0.12 * run)
		local flat = way * (along * half)
		local back = height * run * smooth(0.4, -0.6, along)
		local place = v(out + flat.X, height * raise + 0.35 * back, flat.Z + 0.05) + way * (0.4 * back) -- the heel comes under the seat, which keeps the knee off the ground
		local sole = v(6 + (34 + 18 * run) * heel * (0.35 + 0.65 * max0(ahead + 0.4)) + 30 * back - 16 * smooth(0.55, 1, along) * (1 - heel) * (1 - 0.6 * run) * max0(ahead), face * 0.8 + (if right then -12 else 12), 0)
		local knee = v((if right then 0.5 else -0.5) + side * 0.35, 0, -1)
		if right then
			into.RFoot, into.RSole, into.RKnee = place, sole, knee
		else
			into.LFoot, into.LSole, into.LKnee = place, sole, knee
		end
	end

	-- heavy arms, opposite to the legs, late by a fraction of a step; elbows bent, more in the run
	local arm = cos(cycle - 0.45)
	local wide = 0.55 + 0.45 * run -- of the swing
	local rb, lb = 0.5 + 0.5 * arm * wide, 0.5 - 0.5 * arm * wide -- how far back each arm is
	into.RArm = v(0.64, -0.5 - 0.12 * (1 - run), -0.5 + 1.05 * rb)
	into.RFore = v(-0.28 + 0.5 * rb, 0.12 - 0.1 * run - 0.6 * rb, -0.85)
	into.LArm = v(-0.66, -0.62 + 0.06 * run, -0.12 + 0.72 * lb)
	into.LFore = v(0.48 - 0.25 * lb, 0.3 - 0.6 * lb, -0.84)
	into.RShoulder = v(0.05, 0.1 + 0.08 * squash, 0.1 * arm)
	into.LShoulder = v(0, 0.08 * squash, -0.1 * arm)
end

-- Jump and fall: stretched by the push, folded at the top, arms up and legs reaching on the way down.
local PUSH: { [string]: Vector3 } = {
	Root = v(0, 3.45, 0), Hips = v(4, -4, 0), Chest = v(2, -6, 2), Head = v(-16, 2, 0),
	RArm = v(0.78, -0.42, 0.5), RFore = v(0.3, -0.7, -0.62), LArm = v(-0.84, -0.3, 0.45), LFore = v(-0.02, -0.5, -0.86),
	RFoot = v(0.55, 0.12, 0.35), RSole = v(66, -8, 0), RKnee = v(0.35, 0, -1), LFoot = v(-0.6, 0.02, 0.75), LSole = v(70, 10, 0), LKnee = v(-0.35, 0, -1), Torso = v(0.95, -0.05, 0.96),
}
local TUCK: { [string]: Vector3 } = {
	Root = v(0, 2.7, 0), Hips = v(14, -8, 2), Chest = v(14, 8, 4), Head = v(6, -4, 3), RFoot = v(0.75, 0.55, 0.25), RSole = v(52, -18, 0), LFoot = v(-0.75, 0.42, 0.45), LSole = v(56, 22, 0),
}
local DROP: { [string]: Vector3 } = {
	Root = v(0, 3.15, 0), Hips = v(8, 2, 0), Chest = v(16, 0, 2), Head = v(20, 0, 0),
	RArm = v(0.86, 0.28, -0.2), RFore = v(0.3, 0.35, -0.88), LArm = v(-0.84, 0.5, 0.05), LFore = v(0.25, 0.1, -0.95),
	RFoot = v(0.85, 0.1, -0.3), RSole = v(30, -12, 0), LFoot = v(-0.9, 0.3, 0.25), LSole = v(40, 16, 0), Torso = v(1.03, -0.1, 1.02),
}
function Poses.air(vertical: number, age: number, flat: Vector3, into: Pose)
	local spread = (1 - smooth(0.08, 0.34, age)) * smooth(-10, 20, vertical)
	local drop = smooth(2, 45, -vertical)
	for _, name in NAMES do
		local base = TUCK[name] or STANCE[name]
		local value = base + ((DROP[name] or base) - base) * drop
		into[name] = value + ((PUSH[name] or value) - value) * spread
	end
	local lean = clamp(-flat.Z / 16, -1, 1) * 8
	into.Hips += v(lean, 0, clamp(flat.X / 16, -1, 1) * 6)
	into.Chest += v(lean, 0, clamp(flat.X / 16, -1, 1) * 6)
	local kick = sin(age * 6) * (1 - spread) * 0.1
	into.RFoot += v(0, kick, kick)
	into.LFoot -= v(0, kick, kick)
end

-- After a fall: a deep squash over whatever the body does, then the push of the next bounce.
Poses.LANDING = 0.5
Poses.RESTART = CONTACT
function Poses.rest(into: Pose)
	Poses.copy(STANCE, into)
end
function Poses.landing(pose: Pose, age: number, force: number, still: number)
	local x = age / Poses.LANDING
	if x < 1 then
		impact(pose, x, 0.5 + 0.9 * force)
		push(pose, smooth(0.62, 1, x) * HOP * still)
		local lift = force * sin(pi * x)
		pose.RArm += v(0, 0.25 * lift, 0)
		pose.LArm += v(0, 0.2 * lift, 0)
	end
end

return Poses
