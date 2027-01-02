--!strict
-- What the fighter does, without knowing how: every pose is a small set of readable parameters, which Rig.luau turns into bones.
-- Space: right +X, up +Y, forward -Z, origin on the ground under the player, one unit = one stud at the final size.
-- Angles in degrees: (lean forward, turn to the left, tilt to the right). Limbs are directions, feet are places on the ground.
local Config = require(script.Parent.Config)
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
	RArm = v(0.74, -0.24, -0.58),
	RFore = v(0.1, -0.12, -1),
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
	{ 1.35, Root = v(0, 2.95, 0.3), Chest = v(30, 20, -6), Head = v(32, 6, 8), RArm = v(0.64, -0.72, 0.3), RFore = v(-0.12, 0.12, -0.98), RShoulder = v(0, 0.2, 0.05) },
	{ 1.75, Root = v(0, 3, 0.25), Hips = v(12, 6, -2), Chest = v(20, 26, -2), Head = v(20, -2, 10), LArm = v(-0.62, 0.05, -0.8), Bite = v(1, 2.1, 0) },
	-- lets go, gasps: the air leaves the arm for the chest
	{ 2.05, Root = v(0, 3.3, 0.15), Hips = v(4, 2, 0), Chest = v(-6, 12, 2), Head = v(-34, 4, -4), RArm = v(0.74, -0.6, 0.35), RFore = v(0.3, 0.3, -0.9),
		LArm = v(-0.86, -0.05, -0.4), LFore = v(0.1, -0.5, -0.86), Bite = v(0, 2.1, 0), LShoulder = v(-0.1, 0.1, 0.1) },
	{ 2.35, Root = v(0, 3.42, 0.1), Hips = v(-4, 0, 1), Chest = v(-14, 4, 2), Head = v(-26, -4, -2), LArm = v(-0.84, -0.45, 0.15), LFore = v(-0.05, 0.05, -1), RShoulder = v(0.1, 0.25, 0.1), Torso = v(1.02, -0.12, 1.06) },
	-- then the legs: pushed upwards, feet sliding apart
	{ 2.7, Root = v(0, 3.3, 0.1), Hips = v(6, -4, 0), Chest = v(4, -6, -3), Head = v(6, -8, 4), RArm = v(0.72, -0.66, 0.1), RFore = v(0.15, -0.1, -0.98), RFoot = v(1.1, 0, 0.75), RSole = v(6, -24, 0), LFoot = v(-1.15, 0, -0.35), LSole = v(0, 22, 0), Torso = v(1, 0, 1) },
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
	{ 5.1, Root = v(0, 2.85, 0.12), Hips = v(12, 0, 0), Chest = v(16, 0, 0), Head = v(8, 0, 0), RArm = v(0.8, -0.56, 0.2), RFore = v(0.3, -0.7, -0.65), LArm = v(-0.8, -0.5, 0.2), LFore = v(-0.05, -0.6, -0.8), RKnee = v(0.9, 0, -0.7), LKnee = v(-0.95, 0, -0.65) },
	{ 5.4, Root = v(0, 2.92, 0), Hips = v(2, -2, 2), Chest = v(-4, -4, 4), Head = v(-6, -2, 4), RArm = v(0.86, -0.3, -0.1), RFore = v(0.35, -0.4, -0.85), LArm = v(-0.88, 0.02, 0.15), LFore = v(0.05, -0.4, -0.9) },
	{ 5.72, Hips = v(6, 2, 0), Chest = v(4, 4, 0), Head = v(2, 0, 2), RFoot = v(0.95, 0, 0), RSole = v(26, -14, 0), LFoot = v(-1, 0, 0), LSole = v(26, 18, 0) },
	{ 5.88, Chest = v(12, 6, -3), Head = v(4, -2, 0) },
	{ 6.2, Hips = v(4, -4, 2), Chest = v(0, -6, 4), Head = v(-4, 2, -2), RArm = v(0.84, -0.28, -0.25), RFore = v(0.25, -0.25, -0.93), LArm = v(-0.86, 0.2, 0.15), LFore = v(0.25, -0.42, -0.86) },
	{ 6.44, Hips = v(8, -2, 0), Chest = v(4, 2, 2), Head = v(4, 0, 0) },
	{ 6.6, Chest = v(12, -4, 2), Head = v(4, 0, 2) },
	-- last big one: both arms open in the air, and come down to the hips with the landing
	{ 6.96, Root = v(0, 2.92, 0), Hips = v(2, -4, 1), Chest = v(-6, -6, 3), Head = v(-6, 2, 2), RArm = v(0.9, 0.05, 0.22), RFore = v(0.42, 0.1, -0.88), RShoulder = v(0, 0.1, 0.1), LArm = v(-0.84, 0.3, 0.3), LFore = v(-0.05, 0.1, -0.95) },
	{ 7.16, Hips = v(6, -2, 0), Chest = v(6, -2, 1), Head = v(4, 0, 0), RArm = v(0.88, -0.12, 0.3), LArm = v(-0.82, 0.05, 0.42), RKnee = v(0.9, 0, -0.75), LKnee = v(-0.95, 0, -0.65), RFoot = v(1, 0, 0), LFoot = v(-1.05, 0, 0.1), Torso = v(1, 0, 1), Fists = v(1, 1, 0) },
	-- the charge: crouched, fists at the hips, elbows drawn back, the chest fills up and the eyes never leave the enemy
	{ 7.42, Root = v(0, 2.74, 0.15), Hips = v(14, 0, 0), Chest = v(20, 0, 0), Head = v(6, 0, 0), RArm = v(0.68, -0.6, 0.42), RFore = v(0.02, -0.4, -0.92), RShoulder = v(0, 0, 0.05), LArm = v(-0.5, -0.62, 0.6), LFore = v(0.05, -0.2, -0.98), LShoulder = v(0.05, 0, 0.05), RSole = v(12, -16, 0), LSole = v(14, 19, 0) },
	{ 7.9, Root = v(0, 2.56, 0.22), Hips = v(18, 0, 0), Chest = v(26, 0, 0), Head = v(10, 0, 0), RArm = v(0.66, -0.56, 0.52), RFore = v(0, -0.34, -0.94), RShoulder = v(0, 0.1, 0.15), LArm = v(-0.46, -0.56, 0.7), LFore = v(0.05, -0.16, -0.98), LShoulder = v(0.05, 0.1, 0.1), Torso = v(1.05, -0.06, 1.07) },
	{ 7.97, Root = v(0, 2.46, 0.25), Chest = v(31, 0, 0), Head = v(18, 0, 0), RArm = v(0.66, -0.54, 0.56), RFore = v(0, -0.36, -0.93), LArm = v(-0.46, -0.54, 0.74), LFore = v(0.05, -0.2, -0.97), RSole = v(4, -18, 0), LSole = v(4, 20, 0), Fists = v(0.96, 0.96, 0) },
	-- the shockwave leaves: everything opens at once, and holds
	{ 8.09, Root = v(0, 3.28, -0.25), Hips = v(-12, 0, 0), Chest = v(-28, 0, 0), Head = v(-50, 0, 0), RShoulder = v(0.2, 0.25, 0.2), LShoulder = v(-0.15, 0.25, 0.2), RSole = v(22, -24, 0), LSole = v(24, 26, 0), Torso = v(1.1, -0.16, 1.14), Fists = v(1.14, 1.14, 0), Arms = v(1.08, 1.08, 0), RFoot = v(1.25, 0, 0.05), LFoot = v(-1.3, 0, 0.15) },
	{ 8.12, RArm = v(0.82, -0.44, 0.46), RFore = v(0.78, 0.4, 0.12), LArm = v(-0.76, -0.46, 0.4), LFore = v(-0.55, 0.74, 0.02) },
	{ 8.18, Root = v(0, 3.04, -0.2), Chest = v(-24, 0, 0), Head = v(-46, 0, 0), RSole = v(0, -26, 0), LSole = v(0, 28, 0) },
	{ 8.44, Root = v(0, 3, -0.18), Hips = v(-9, 0, 0), Chest = v(-25, 2, 1), Head = v(-48, 2, 2), RArm = v(0.84, -0.38, 0.5), RFore = v(0.72, 0.54, 0.14), LArm = v(-0.79, -0.4, 0.42), LFore = v(-0.48, 0.82, 0.05), RSole = v(0, -26, 0), LSole = v(0, 28, 0), Torso = v(1.06, -0.08, 1.1), Fists = v(1.06, 1.06, 0), Arms = v(1.04, 1.04, 0) },
	-- and falls back into the stance with all its weight, the arms a beat later
	{ 8.6, Root = v(0, 2.8, 0.1), Hips = v(12, 0, 2), Chest = v(18, 4, 2), Head = v(8, 0, 2), RShoulder = v(0.1, 0, 0), LShoulder = v(0, 0, 0), Torso = v(1, 0, 1), Fists = v(1, 1, 0), Arms = v(1, 1, 0) },
	{ 8.69, RArm = v(0.84, -0.42, -0.1), RFore = v(0.3, -0.35, -0.9), LArm = v(-0.88, 0.05, 0.25), LFore = v(0.15, -0.35, -0.9) },
	{ 8.9, Root = STANCE.Root, Hips = STANCE.Hips, Chest = STANCE.Chest, Head = STANCE.Head, RArm = STANCE.RArm, RFore = STANCE.RFore, RShoulder = STANCE.RShoulder, LArm = STANCE.LArm, LFore = STANCE.LFore, RSole = STANCE.RSole, LSole = STANCE.LSole, RFoot = STANCE.RFoot, LFoot = STANCE.LFoot },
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

-- ------------------------------------------------------------------ the bounce: a heavy body made of rubber
-- In the air it obeys its weight; on the ground the legs are a spring that takes the speed of the fall and gives it back.
local APEX, FALL = 0.46, 2.3 -- share of a flight spent going up; the higher, the more the fall accelerates
local STRETCH, REACH = 0.36, 0.26 -- how much longer than in the stance the legs are when they push, and when they touch
local BOTTOM = 0.36 -- share of a contact spent going down

local function curve(x: number, from: number, leaving: number, to: number, arriving: number): number -- with its slopes at both ends
	local x2, x3 = x * x, x * x * x
	return from * (2 * x3 - 3 * x2 + 1) + leaving * (x3 - 2 * x2 + x) + to * (3 * x2 - 2 * x3) + arriving * (x3 - x2)
end
local function leapSpeed(height: number, long: number): number
	return 2 * height / (APEX * long)
end
local function fallSpeed(height: number, long: number): number
	return FALL * height / ((1 - APEX) * long)
end

-- Legs longer (up on the toes) or shorter (knees out, heels down, trunk folding) than in the stance, by so many studs.
local function bend(pose: Pose, length: number)
	local down, up = math.max(-length, 0), math.max(length, 0)
	pose.Root += v(0, length, 0.15 * down)
	pose.Hips += v(14 * down, 0, 0)
	pose.Chest += v(18 * down - 10 * up, 0, 0)
	pose.Head -= v(12 * down - 8 * up, 0, 0)
	pose.Torso -= v(0.12, 0.25, 0.1) * up
	pose.RSole = v(pose.RSole.X * (1 - down) + 60 * up, pose.RSole.Y, pose.RSole.Z)
	pose.LSole = v(pose.LSole.X * (1 - 0.8 * down) + 52 * up, pose.LSole.Y, pose.LSole.Z)
end

-- In the air, x from 0 to 1: a quick rise, legs folded at the top, a fall that accelerates with the legs reaching for the ground.
local function flight(pose: Pose, x: number, height: number)
	local fold = sin(pi * x) ^ 2 * min1(height)
	local rise = height * (if x < APEX then 1 - (1 - x / APEX) ^ 2 else 1 - ((x - APEX) / (1 - APEX)) ^ FALL)
	local length = STRETCH * (1 - smooth(0, 0.45, x)) + REACH * smooth(0.55, 1, x) - 0.08 * fold
	pose.Air = v(0, rise + STRETCH + (REACH - STRETCH) * x - length, 0) -- the weight follows `rise`, the legs fold up to it and reach down from it
	bend(pose, length)
	pose.RFoot += v(-0.12, 0.18, 0.1) * fold
	pose.LFoot += v(0.14, 0.1, 0.16) * fold
	pose.RSole += v(14 * fold, 0, 0)
	pose.LSole += v(18 * fold, 0, 0)
end

-- On the ground, x from 0 (touch) to 1, in `long` seconds. fall: speed of the landing, 0 for a body that just bends its knees.
-- leap: speed it leaves with, 0 to stay there.
local function contact(pose: Pose, x: number, long: number, depth: number, fall: number, leap: number)
	local length
	if x < BOTTOM then
		local from = REACH * min1(fall / 3)
		length = curve(x / BOTTOM, from, -min(fall * long * BOTTOM, 3 * (from + depth)), -depth, 0)
	else
		local to = STRETCH * min1(leap / 3)
		length = curve((x - BOTTOM) / (1 - BOTTOM), -depth, 0, to, min(leap * long * (1 - BOTTOM), 3 * (to + depth)))
	end
	bend(pose, length)
	-- the flesh spreads a beat after the touch
	local flesh = depth * smooth(0.08, 0.42, x) * (1 - smooth(0.5, 0.95, x)) * (if fall > 0 then 1 else 0.5)
	pose.Torso += v(0.24, 0.3, 0.2) * flesh
	pose.Arms += v(0.12, 0.1, 0) * flesh
	pose.Legs += v(0.22, 0.22, 0) * flesh
end

-- Bounces of the 9 seconds: { leaves the ground, lands, height }. Close ones are linked by one contact.
local HOPS = { { 5.3, 5.72, 0.6 }, { 6.02, 6.44, 0.85 }, { 6.74, 7.16, 1 }, { 8.7, 9, 0.35 } }
local LINKED, GATHER, SETTLE = 0.35, 0.28, 0.5 -- seconds: longest contact between two bounces, knees bent before one alone, and after

local function hopping(pose: Pose, t: number)
	for i, hop in HOPS do
		local off, on, height = hop[1], hop[2], hop[3]
		local before, after = HOPS[i - 1], HOPS[i + 1]
		local leap, fall = leapSpeed(height, on - off), fallSpeed(height, on - off)
		if t >= off and t < on then
			flight(pose, (t - off) / (on - off), height)
		elseif t < off and t >= off - GATHER and not (before and off - before[2] < LINKED) then
			contact(pose, 1 - (off - t) / GATHER, GATHER, 0.45, 0, leap)
		elseif t >= on and after and after[1] - on < LINKED then
			if t < after[1] then
				local long = after[1] - on
				contact(pose, (t - on) / long, long, 0.28 + 0.25 * height, fall, leapSpeed(after[3], after[2] - after[1]))
			end
		elseif t >= on and t < on + SETTLE then
			contact(pose, (t - on) / SETTLE, SETTLE, 0.28 + 0.25 * height, fall, 0)
		end
	end
end

function Poses.beat(t: number): number -- number of landings before t; the last one belongs to Poses.idle
	local count = 0
	for _, hop in HOPS do
		if t > hop[2] then
			count += 1
		end
	end
	return count
end

-- Trembling of a muscle at its limit: two beats that never repeat together.
local function shake(t: number, seed: number): number
	return sin(t * 71 + seed * 2.3) * 0.6 + sin(t * 47.3 + seed * 5.1) * 0.5
end
local function tension(t: number): number
	return smooth(1, 1.15, t) * (1 - smooth(1.9, 2.1, t)) * 1.1 + smooth(2.3, 2.6, t) * (1 - smooth(2.9, 3.1, t)) * 0.5 + smooth(3.35, 3.6, t) * (1 - smooth(4.6, 4.9, t)) * 0.9 + smooth(7.35, 7.92, t) * (1 - smooth(7.96, 8.02, t)) * 1.3 + smooth(8.05, 8.12, t) * (1 - smooth(8.38, 8.5, t)) * 1.4
end

local ENDING = Poses.new()
function Poses.transformation(t: number, into: Pose)
	for _, name in NAMES do
		local track = NINE[name]
		into[name] = if track then read(track, t) else STANCE[name]
	end
	hopping(into, t)
	Poses.tremble(into, t, tension(t))
	if t > 8.7 then -- already the bounce that goes on for ever: nothing changes at 9 s
		Poses.idle((t - Timeline.DURATION) / Config.Animation.IdlePeriod, ENDING)
		Poses.mix(into, ENDING, smooth(8.7, 8.95, t), into)
	end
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
local CONTACT = 0.46 -- share of a bounce spent on the ground
local HOP = 0.5 -- height of a bounce

local function vary(beat: number, seed: number): number -- -1 to 1, its own value for each bounce
	return sin(floor(beat) * 12.9898 + seed * 4.1414) * 43758.5453 % 2 - 1
end
local function drift(beat: number, seed: number): number -- the same, going smoothly from one bounce to the next
	local a = vary(beat, seed)
	return a + (vary(beat + 1, seed) - a) * smooth(0, 1, beat % 1)
end
local function hopHeight(beat: number): number
	return HOP * (1 + 0.14 * vary(beat, 1))
end

-- The bounce of the last shot. beat counts the landings (not an integer in between). The weight changes side each time, never by the
-- same amount; arms and belly follow on their own springs (Rig.luau).
function Poses.idle(beat: number, into: Pose)
	Poses.copy(STANCE, into)
	local x = beat % 1
	local period = Config.Animation.IdlePeriod
	local ground, air = CONTACT * period, (1 - CONTACT) * period
	local sway = sin(beat * pi) * (1 + 0.35 * drift(beat, 2)) + 0.3 * drift(beat, 3)
	local breath = sin(beat * 2 * pi - 1.1)
	into.Root += v(0.09 * sway, 0, 0)
	into.Hips += v(0, 3 * sway, 1.5 * sway)
	into.Chest += v(1.5 * drift(beat, 4), 4 * sway, 2 * sin(beat * pi + 0.7) + drift(beat, 5))
	into.Head += v(-1.5 * breath, -3 * sway + 2 * drift(beat, 6), -1.5 * sway)
	into.RArm += v(0.03 * sway, 0.06 * breath, 0)
	into.RFore += v(0.05 * sway, -0.04 * breath, 0)
	into.LArm += v(0, 0.05 * sin(beat * 2 * pi - 1.9), 0.05 * sway)
	into.LFore += v(-0.06 * sway, 0.05 * breath, 0)
	local odd = floor(beat) % 2 == 0
	local late
	if x < CONTACT then
		local on = x / CONTACT
		contact(into, on, ground, 0.56, fallSpeed(hopHeight(beat - 1), air), leapSpeed(hopHeight(beat), air))
		late = 1 - smooth(0, 0.3, on)
	else
		flight(into, (x - CONTACT) / (1 - CONTACT), hopHeight(beat))
		late = smooth(0.8, 1, x)
		odd = not odd -- already the next landing
	end
	-- one foot touches just before the other, each in turn
	if odd then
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
		contact(pose, x, Poses.LANDING, 0.3 + 0.4 * force, 9 * force, leapSpeed(HOP, (1 - CONTACT) * Config.Animation.IdlePeriod) * still)
		local lift = force * sin(pi * x)
		pose.RArm += v(0, 0.25 * lift, 0)
		pose.LArm += v(0, 0.2 * lift, 0)
	end
end

return Poses
