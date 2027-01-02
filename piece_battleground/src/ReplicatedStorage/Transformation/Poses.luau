--!strict
-- What the fighter does, without knowing how: every pose is a small set of readable parameters, which Rig.luau turns into bones.
-- Space: right +X, up +Y, forward -Z, origin on the ground under the player, one unit = one stud at the final size.
-- Angles in degrees: (lean forward, turn to the left, tilt to the right). Limbs are directions, feet are places on the ground.
local Config = require(script.Parent.Config)
local Timeline = require(script.Parent.Timeline)

local Poses = {}

local v = Vector3.new
local clamp, min, sin, cos, floor = math.clamp, math.min, math.sin, math.cos, math.floor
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
	RReach: Vector3, -- length of the upper arm, of the forearm; 1 = as built, 0.25 = sunk into the arm, 2 = stretched
	LArm: Vector3,
	LFore: Vector3,
	LTwist: Vector3,
	LShoulder: Vector3,
	LReach: Vector3, -- its third number: how much the left fist is held at LGoal, whatever the directions and the length of the forearm
	LGoal: Vector3, -- a place, like those of the feet: X and Y of the wrist, Z of the front of the fist
	LHinge: Vector3, -- axis of the elbow, added to the one given by its bend: a straight arm has none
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

-- The stance: right fist forward and low in front of him, left elbow raised with the fist beside the head, knees wide open, toes down.
-- It is the pose in which the body was modelled: these numbers are read from its skeleton, and tests/rig.spec.luau compares both.
-- Air is 0 here, toes on the ground; everywhere in the game he hangs above it.
local STANCE: Pose = {
	Air = v(0, 0, 0),
	Root = v(0, 2.478, 0),
	Hips = v(18.47, 0.58, 5.46),
	Chest = v(18.46, 0.73, -4.01),
	Head = v(21.48, -4.58, 17.34),
	RArm = v(0.3107, -0.4565, -0.8337),
	RFore = v(0.3107, -0.4565, -0.8337),
	RTwist = v(0, 0, 0),
	RShoulder = v(0, 0, 0),
	RReach = v(1, 1, 0),
	LArm = v(-0.8235, 0.5419, 0.1679),
	LFore = v(0.6268, -0.6794, -0.3816),
	LTwist = v(0, 0, 0),
	LShoulder = v(0, 0, 0),
	LReach = v(1, 1, 0),
	LGoal = v(0, 5, -4),
	LHinge = v(0, 0, 0),
	RFoot = v(0.888, -0.028, -1.02),
	RSole = v(27.05, 4.35, 5.77),
	RKnee = v(0.4929, 0.4257, -0.7589),
	LFoot = v(0.075, 0.195, -1.012),
	LSole = v(18.7, -22.62, -35.61),
	LKnee = v(-0.4554, 0.2619, -0.8509),
	Torso = v(1, 0, 1),
	Arms = v(1, 1, 0),
	Fists = v(1, 1, 0),
	Legs = v(1, 1, 0),
	Bite = v(0, 1.75, 0),
}
Poses.Stance = STANCE
-- The same, as the last shot shows it: its camera is low and very close, so that the giant fist fills the picture at the height of the
-- chest. Seen from where a player looks, the arm has to be lifted to read the same: fist in front of him, never hanging at the hip.
local HELD: Pose = table.clone(STANCE)
HELD.RArm = v(0.52, -0.2, -0.83)
HELD.RFore = v(0, -0.06, -1)
HELD.LArm = v(-0.76, 0.5, 0.42)
HELD.LFore = v(0.52, -0.6, -0.6)
Poses.Held = HELD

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
local S = HELD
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
	-- gathers for an instant, then leaves the ground for good: from here on he hangs in the air, in his stance
	{ 5.05, Root = S.Root, Hips = v(18, 2, 0), Chest = v(24, 2, 0), Head = v(14, 0, 2), RArm = v(0.66, -0.66, -0.34), RFore = v(0.3, -0.5, -0.81), LArm = v(-0.84, -0.22, 0.3), LFore = v(0.32, -0.45, -0.83), RKnee = v(0.9, 0, -0.7), LKnee = v(-0.95, 0, -0.65), RFoot = v(1, 0, 0.1), RSole = v(14, -16, 0), LFoot = v(-1, 0, -0.1), LSole = v(16, 16, 0), RShoulder = S.RShoulder, LShoulder = S.LShoulder },
	{ 5.36, Hips = S.Hips, Chest = S.Chest, Head = v(12, -2, 6), RArm = S.RArm, RFore = S.RFore, LArm = S.LArm, LFore = S.LFore, RKnee = S.RKnee, LKnee = S.LKnee, RFoot = S.RFoot, LFoot = S.LFoot, RSole = S.RSole, LSole = S.LSole },
	-- the trunk swells and turns a little from side to side, the fists come and go
	{ 5.95, Hips = S.Hips + v(-4, 4, 0), Chest = S.Chest + v(-5, 7, 3), Head = v(13, 1, 10), RArm = v(0.38, -0.5, -0.78), RFore = v(0.24, -0.36, -0.9), LArm = v(-0.85, 0.44, 0.12), LFore = v(0.58, -0.6, -0.5) },
	{ 6.5, Hips = S.Hips + v(0, -4, 0), Chest = S.Chest + v(-1, -7, -2), Head = v(17, -5, 13), RArm = v(0.27, -0.36, -0.89), RFore = v(0.3, -0.4, -0.86), LArm = v(-0.79, 0.58, 0.24), LFore = v(0.6, -0.72, -0.34) },
	{ 7.16, Air = v(0, 0, 0), Root = S.Root, Hips = S.Hips, Chest = S.Chest, Head = v(15, -3, 9), RArm = S.RArm, RFore = S.RFore, LArm = S.LArm, LFore = S.LFore, RKnee = S.RKnee, LKnee = S.LKnee, RFoot = S.RFoot, LFoot = S.LFoot, RSole = S.RSole, LSole = S.LSole, Torso = v(1, 0, 1), Fists = v(1, 1, 0) },
	-- the charge: he folds and sinks close to the ground, fists at the hips, elbows drawn back, the chest fills up, the eyes stay on the enemy
	{ 7.45, Air = v(0, -0.45, 0), Root = v(0, 2.44, 0.1), Hips = v(20, 0, 2), Chest = v(24, 0, -1), Head = v(8, 0, 3), RArm = v(0.68, -0.6, 0.42), RFore = v(0.14, -0.4, -0.91), RShoulder = v(0, 0, 0.05), LArm = v(-0.5, -0.62, 0.6), LFore = v(0.05, -0.2, -0.98), LShoulder = v(0.05, 0, 0.05),
		RKnee = v(0.75, 0.25, -0.75), LKnee = v(-0.75, 0.25, -0.75), RFoot = v(0.72, 0.1, -0.7), LFoot = v(-0.6, 0.12, -0.72), RSole = v(32, -6, 2), LSole = v(34, 6, -6) },
	{ 7.9, Air = v(0, -0.7, 0), Root = v(0, 2.36, 0.15), Hips = v(22, 0, 0), Chest = v(28, 0, 0), Head = v(10, 0, 0), RArm = v(0.66, -0.56, 0.52), RFore = v(0.14, -0.34, -0.93), RShoulder = v(0, 0.1, 0.15), LArm = v(-0.46, -0.56, 0.7), LFore = v(0.05, -0.16, -0.98), LShoulder = v(0.05, 0.1, 0.1), Torso = v(1.05, -0.06, 1.07) },
	{ 7.97, Air = v(0, -0.76, 0), Root = v(0, 2.3, 0.18), Chest = v(32, 0, 0), Head = v(18, 0, 0), RArm = v(0.66, -0.54, 0.56), RFore = v(0.14, -0.36, -0.92), LArm = v(-0.46, -0.54, 0.74), LFore = v(0.05, -0.2, -0.97), Fists = v(0.96, 0.96, 0) },
	-- the shockwave leaves: everything opens at once, elbows out, fists up on both sides of the head, and holds
	{ 8.09, Air = v(0, -0.1, 0), Root = v(0, 3.02, -0.15), Hips = v(-8, 0, 0), Chest = v(-22, 0, 0), Head = v(-46, 0, 0), RShoulder = v(0.25, 0.2, 0.15), LShoulder = v(-0.1, 0.05, 0.15), RSole = v(58, -18, 0), LSole = v(60, 20, 0), Torso = v(1.1, -0.16, 1.14), Fists = v(1.14, 1.14, 0), Arms = v(1.08, 1.08, 0), RFoot = v(1.15, 0.08, 0.15), LFoot = v(-1.15, 0.05, 0.25), RKnee = v(0.8, 0.1, -0.75), LKnee = v(-0.8, 0.1, -0.75) },
	{ 8.13, RArm = v(0.86, -0.34, 0.36), RFore = v(0.18, 0.78, -0.6), LArm = v(-0.8, -0.34, 0.46), LFore = v(0.16, 0.85, -0.5) },
	{ 8.2, Air = v(0, 0.08, 0), Root = v(0, 2.9, -0.12), Chest = v(-18, 0, 0), Head = v(-42, 0, 0) },
	{ 8.42, Air = v(0, 0.02, 0), Root = v(0, 2.86, -0.1), Hips = v(-6, 0, 0), Chest = v(-19, 2, 1), Head = v(-43, 2, 2), RArm = v(0.88, -0.28, 0.36), RFore = v(0.12, 0.86, -0.5), LArm = v(-0.81, -0.28, 0.48), LFore = v(0.2, 0.88, -0.42), RSole = v(56, -18, 0), LSole = v(58, 20, 0), Torso = v(1.06, -0.08, 1.1), Fists = v(1.06, 1.06, 0), Arms = v(1.04, 1.04, 0), RFoot = v(1.1, 0.08, 0.1), LFoot = v(-1.1, 0.05, 0.2), RKnee = v(0.8, 0.1, -0.75), LKnee = v(-0.8, 0.1, -0.75) },
	-- and comes back into the stance with the drop, the arms a beat later
	{ 8.62, Air = v(0, 0, 0), Root = S.Root, RShoulder = S.RShoulder, LShoulder = S.LShoulder, Torso = v(1, 0, 1), Fists = v(1, 1, 0), Arms = v(1, 1, 0), RSole = S.RSole, LSole = S.LSole, RFoot = S.RFoot, LFoot = S.LFoot, RKnee = S.RKnee, LKnee = S.LKnee },
	{ 8.72, Hips = v(16, 0, 3), Chest = v(18, 1, 0), Head = v(10, 0, 4), RArm = v(0.5, -0.5, -0.7), RFore = v(0.3, -0.2, -0.93), LArm = v(-0.86, 0.4, 0.26), LFore = v(0.5, -0.4, -0.7) },
	{ 8.95, Hips = S.Hips, Chest = S.Chest, Head = S.Head, RArm = S.RArm, RFore = S.RFore, LArm = S.LArm, LFore = S.LFore },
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

-- ------------------------------------------------------------------ the bounce: he hangs in the air, drops, touches the ground with the toes, springs back
-- Always the same movement: in the stance, during the 9 seconds and while he travels, where it only comes back sooner and lower.
local DROP, TOUCH = 0.12, 0.036 -- seconds: the fall, and the toes on the ground
local PUSH_SPEED = 11.5 -- how fast he leaves the ground, per stud of height and per second
local SOFT, TURN = 9, 7 -- how the way up calms down: the higher SOFT, the sooner he is still; TURN gives the little overshoot
local FOLD, TRAIL, REACH = 0.2, 0.32, 0.06 -- studs: knees bent by the touch, legs trailing on the way up (per stud of height), toes reaching down
local BOUND = 0.6 -- seconds: when two touches are closer than this, everything above goes faster

local function curve(x: number, from: number, leaving: number, to: number, arriving: number): number -- with its slopes at both ends
	local x2, x3 = x * x, x * x * x
	return from * (2 * x3 - 3 * x2 + 1) + leaving * (x3 - 2 * x2 + x) + to * (3 * x2 - 2 * x3) + arriving * (x3 - x2)
end

-- Legs longer (hanging, toes down) or shorter (knees out) than in the pose, by so many studs.
local function bend(pose: Pose, length: number)
	local down, up = math.max(-length, 0), math.max(length, 0)
	pose.Root += v(0, length, 0.2 * down)
	pose.Hips -= v(10 * up, 0, 0)
	pose.Chest -= v(20 * up, 0, 0)
	pose.Head += v(10 * up, 0, 0)
	pose.Torso -= v(0.12, 0.3, 0.1) * up
	pose.RSole += v(70 * up - 30 * down, 0, 0)
	pose.LSole += v(70 * up - 20 * down, 0, 0)
end

-- since: seconds since the last touch, left: until the next one. height: how high the toes hang. force: 0, or up to 1 after a long fall.
-- Returns how close to the ground he is, 1 = on it.
local function bob(pose: Pose, since: number, left: number, height: number, force: number): number
	local haste = min1((since + left) / BOUND)
	local drop, touch = DROP * haste, TOUCH * haste * (1 + force)
	local fold = FOLD * (1 + force)
	local leave = PUSH_SPEED * height
	local weight, length, near -- weight: height of the body compared with the same pose on the ground
	local fall = 0
	if since < touch then
		local half = touch / 2
		if since < half then
			weight = curve(since / half, REACH, -min(2 * height / DROP * half, 3 * (REACH + fold)), -fold, 0)
		else
			weight = curve(since / half - 1, -fold, 0, REACH, min(leave * half, 3 * (REACH + fold)))
		end
		length, near = weight, 1
	else
		local u = (since - touch) / haste
		local calm = math.exp(-SOFT * u)
		local below = REACH - height
		weight = height + calm * (below * cos(TURN * u) + (leave + SOFT * below) / TURN * sin(TURN * u))
		length = REACH * math.exp(-u / 0.05) + TRAIL * height * (u / 0.12) * math.exp(1 - u / 0.12)
		near = math.exp(-u / 0.05)
		fall = clamp(1 - left / drop, 0, 1)
		if fall > 0 then
			fall *= fall
			weight += (REACH - weight) * fall
			length += (REACH - length) * fall
			near += (1 - near) * fall
		end
	end
	-- the trunk leans with the drop, folds over the touch, opens on the way up
	local s = since / haste
	local lean = 5 + (3 + 6 * force) * smooth(0, 0.07, s) - (15 + 6 * force) * smooth(0.06, 0.26, s) + 7 * smooth(0.26, 0.6, s)
	lean = (lean * (1 - fall) + 5 * fall) * min1(height)
	pose.Chest += v(lean, 0, 0)
	pose.Hips += v(0.6 * lean, 0, 0)
	pose.Head -= v(0.5 * lean, 0, 0)
	pose.Air += v(0, weight - length, 0)
	bend(pose, length)
	-- both feet come to the ground, whatever their place in the air
	pose.RFoot -= v(0, max0(pose.RFoot.Y) * 0.9 * near, 0)
	pose.LFoot -= v(0, max0(pose.LFoot.Y) * 0.9 * near, 0)
	pose.LSole = v(pose.LSole.X, pose.LSole.Y, pose.LSole.Z * (1 - 0.5 * near))
	-- the flesh spreads a beat after the touch
	local flesh = (since / 0.06) * math.exp(1 - since / 0.06) * (0.5 + force) * min1(height)
	pose.Torso += v(0.08, 0.1, 0.07) * flesh
	pose.Arms += v(0.05, 0.04, 0) * flesh
	pose.Legs += v(0.08, 0.08, 0) * flesh
	return near
end

-- During the 9 seconds: pushed off at LIFT, then the landings that everybody knows.
local LANDINGS, LIFT = Timeline.LANDINGS, 5.05
local function hovering(pose: Pose, t: number)
	if t < LIFT then
		bend(pose, -FOLD * smooth(4.85, LIFT, t))
		return
	end
	local period, height = Config.Animation.IdlePeriod, Config.Animation.HoverHeight
	pose.Air *= height / 1.1 -- the keys are written for this height: the charge stays over the ground with any other
	local last, after = LIFT - TOUCH / 2, LANDINGS[1]
	for i, landing in LANDINGS do
		if t >= landing then
			last, after = landing, LANDINGS[i + 1] or landing + period
		end
	end
	bob(pose, t - last, after - t, if last < LANDINGS[1] then 0.7 * height else height, 0)
end

function Poses.beat(t: number): number -- number of landings before t; after the last one they belong to Poses.idle
	local count = 0
	for _, landing in LANDINGS do
		if t > landing then
			count += 1
		end
	end
	return count
end
function Poses.phase(t: number): number -- where the bounce is at time t of the 9 seconds, in the count of Poses.idle: 0 = the last landing
	return (t - LANDINGS[#LANDINGS]) / Config.Animation.IdlePeriod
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
	hovering(into, t)
	Poses.tremble(into, t, tension(t))
	local home = LANDINGS[#LANDINGS]
	if t > home then -- already the bounce that goes on for ever: nothing changes at 9 s
		Poses.idle(Poses.phase(t), ENDING)
		Poses.mix(into, ENDING, smooth(home, 8.97, t), into)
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
-- beat counts the touches of the ground: a whole number at the instant of a touch, 0.5 half way to the next one. One count serves the
-- stance and every movement, so that one can become the other at any moment.
local function vary(beat: number, seed: number): number -- -1 to 1, its own value for each bounce
	return sin(floor(beat) * 12.9898 + seed * 4.1414) * 43758.5453 % 2 - 1
end
local function drift(beat: number, seed: number): number -- the same, going smoothly from one bounce to the next
	local a = vary(beat, seed)
	return a + (vary(beat + 1, seed) - a) * smooth(0, 1, beat % 1)
end

-- Seconds between two touches at this speed: the stance keeps its own, then the bounds follow each other faster.
function Poses.pace(speed: number, run: number): number
	local tuning = Config.Animation
	local bound = (tuning.WalkStride + (tuning.RunStride - tuning.WalkStride) * run) / 2
	return clamp(bound / math.max(speed, 0.01), tuning.ShortestBound, tuning.IdlePeriod)
end

-- He hangs in his stance, nearly still: he breathes, the fists drift, the weight goes from one side to the other.
function Poses.idle(beat: number, into: Pose, force: number?)
	Poses.copy(HELD, into)
	local tuning = Config.Animation
	local period = tuning.IdlePeriod
	local x, time = beat % 1, beat * period
	local sway = drift(beat, 3)
	local breath, slow = sin(time * 2.1), sin(time * 1.3 + 1)
	into.Root += v(0.05 * sway, 0, 0.04 * slow)
	into.Hips += v(0.8 * slow, 2 * sway, 1.2 * sway)
	into.Chest += v(-1.6 * breath, 2.5 * sway, 1.4 * slow)
	into.Head += v(1.2 * breath, 2 * drift(beat, 6) - 1.5 * sway, 1.5 * slow)
	into.Torso += v(0.012, -0.03, 0.02) * breath
	into.RArm += v(0.03 * slow, 0.035 * breath, 0)
	into.RFore += v(0.04 * slow, 0.05 * sin(time * 2.1 - 0.9), 0)
	into.LArm += v(0, 0.025 * breath, 0.04 * slow)
	into.LFore += v(0.05 * sway, 0.04 * sin(time * 2.1 - 0.7), 0.05 * slow)
	into.RFoot += v(0.04 * slow, 0, 0.06 * sin(time * 1.7))
	into.LFoot += v(0.03 * sway, 0, -0.06 * sin(time * 1.7 + 0.6))
	bob(into, x * period, (1 - x) * period, tuning.HoverHeight * (1 + 0.05 * vary(beat, 1)), force or 0)
end

-- One foot while he travels, in studs along the way. c: its own clock, 0 = it touches the ground at `ahead`, `on` = it leaves it, then it
-- trails at `behind`, 2 = it touches again; the other foot touches at 1. ground: how far the ground goes back during 1.
local function foot(c: number, on: number, ground: number, ahead: number, behind: number): number
	if c < on then
		return ahead - ground * c
	elseif c < 0.6 then
		local from = ahead - ground * on
		return curve((c - on) / (0.6 - on), from, -min(ground * (0.6 - on), 2.4 * math.abs(from - behind)), behind, 0)
	elseif c < 1.2 then
		return behind
	end
	return curve((c - 1.2) / 0.8, behind, 0, ahead, -min(ground * 0.8, 1.7 * math.abs(ahead - behind)))
end

-- Travelling: bounds that only graze the ground. way is the direction in the axes of the player, run goes from 0 (drifting slowly, legs
-- hanging) to 1 (long and low, lying into the way, feet trailing behind), pace is the time of one bound. Feet take turns touching, and
-- the fists take turns leading.
function Poses.move(beat: number, way: Vector3, run: number, pace: number, speed: number, into: Pose, force: number?)
	Poses.copy(STANCE, into)
	local tuning = Config.Animation
	local x, even = beat % 1, floor(beat) % 2 == 0 -- even: the right foot has just touched
	local since = x * pace
	local ahead, side = -way.Z, way.X
	local front, rear = max0(ahead), max0(-ahead)
	local slow = 1 - run
	-- +1: the right fist leads; the left foot is then coming forward, as in any run
	local turn = smooth(0.02, 0.62, x)
	local lead = (if even then -1 else 1) * (1 - 2 * turn)
	local share = (0.6 + 0.4 * run) * (1 - 0.55 * rear) * (1 - 0.7 * math.abs(side))

	into.Root = v(-0.1 * side * run, STANCE.Root.Y + 0.1 + 0.32 * run, 0.15 * slow + 0.25 * run * ahead)
	into.Hips = v(16 + 30 * run * front - (4 + 14 * run) * rear, -30 * side * (0.4 + 0.6 * run) * (1 - 2 * rear) - 9 * lead * share, 5 * slow + (4 + 9 * run) * side)
	into.Chest = v(17 + 36 * run * front + 12 * slow * front - (6 + 11 * run) * rear, -14 * side * (1 - 2 * rear) + 15 * lead * share, -3 * slow + (6 + 12 * run) * side)
	into.Head = v(12 + 8 * run * front - 2 * rear, -4 * side + 3 * lead * share, 9 * slow + 4 * side)

	local trail = 0.9 + 0.95 * run -- studs behind the hips
	local reach = 0.6 + 0.25 * run
	local on = TOUCH * min1(pace / BOUND) * (1 + (force or 0)) / pace
	for i = 1, 2 do
		local right = i == 1
		local c = x + (if right == even then 0 else 1)
		local drawn = smooth(on, 0.6, c) * (1 - smooth(1.4, 1.98, c))
		-- sideways both feet trail, and never cross
		local place = v(side * foot(c, on, speed * pace, -0.05, -0.25 - 0.5 * run), 0, way.Z * foot(c, on, speed * pace, reach, -trail))
		local out = (if right then 1 else -1) * (0.62 - 0.1 * run)
		local behind = smooth(on, 0.6, c) * (1 - smooth(1.2, 1.95, c)) -- 1 when it trails
		local height = drawn * (0.22 + 0.5 * run * (0.6 + 0.4 * front))
		local spot = v(out + place.X, height, place.Z - 0.5 * slow - 0.25 * run * (1 - front))
		local sole = v(24 + 14 * slow * drawn + (20 + 40 * front) * run * behind * drawn - 22 * rear * run * drawn, (if right then -6 else 6) - 12 * side * run, 0)
		local knee = v((if right then 0.62 else -0.62) * (1 - 0.35 * run) + 0.3 * side, 0.15 + (0.35 - 0.65 * behind) * run * front + 0.25 * rear, -0.85)
		if right then
			into.RFoot, into.RSole, into.RKnee = spot, sole, knee
		else
			into.LFoot, into.LSole, into.LKnee = spot, sole, knee
		end
	end

	-- the giant arms: one fist goes ahead of him, the other is drawn back beside the chest (right) or beside the head (left), elbows folded
	local r, l = (1 + lead) / 2, (1 - lead) / 2
	local function arm(from: Vector3, to: Vector3, part: number): Vector3
		return from:Lerp(to, part)
	end
	local rArm = arm(v(0.86, -0.36, 0.36), v(0.46, -0.36, -0.81), r)
	local rFore = arm(v(0.28, -0.3, -0.91), v(0.08, -0.04, -0.99), r)
	local lArm = arm(v(-0.82, 0.18, 0.5), v(-0.78, -0.34, -0.52), l)
	local lFore = arm(v(0.34, -0.22, -0.91), v(0.5, 0.14, -0.86), l)
	into.RArm = HELD.RArm:Lerp(rArm, share)
	into.RFore = HELD.RFore:Lerp(rFore, share)
	into.LArm = HELD.LArm:Lerp(lArm, share)
	into.LFore = HELD.LFore:Lerp(lFore, share)
	into.RShoulder = v(0, 0, -0.15 * lead * share)
	into.LShoulder = v(0, 0, 0.15 * lead * share)
	if rear > 0 then -- going back, he keeps his guard up between him and the enemy
		local guard = rear * (0.35 + 0.4 * run)
		into.RArm = into.RArm:Lerp(v(0.5, -0.12, -0.86), guard)
		into.RFore = into.RFore:Lerp(v(-0.12, 0.45, -0.88), guard)
		into.LArm = into.LArm:Lerp(v(-0.8, 0.22, -0.55), guard)
		into.LFore = into.LFore:Lerp(v(0.72, 0.1, -0.68), guard)
	end
	if side ~= 0 then -- sideways, the fist on that side opens the way, the other stays close to him
		local open = math.abs(side) * (0.25 + 0.5 * run)
		if side > 0 then
			into.RArm = into.RArm:Lerp(v(0.52, -0.42, -0.74), open)
			into.RFore = into.RFore:Lerp(v(0.16, -0.06, -0.98), open)
		else
			into.LArm = into.LArm:Lerp(v(-0.93, 0.05, -0.36), open)
			into.LFore = into.LFore:Lerp(v(0.3, 0.1, -0.95), open)
		end
	end
	bob(into, since, (1 - x) * pace, tuning.HoverHeight + (tuning.GlideHeight - tuning.HoverHeight) * (0.35 + 0.65 * run), force or 0)
end

-- Jump and fall, always in the stance: legs stretched by the push, knees drawn up at the top, toes reaching for the ground on the way down.
local RISE: { [string]: Vector3 } = {
	Air = v(0, 0.3, 0), Root = v(0, 2.95, 0), Hips = v(6, 0, 3), Chest = v(4, 0, -2), Head = v(2, -2, 8),
	RArm = v(0.5, -0.74, -0.45), RFore = v(0.24, -0.62, -0.75), LArm = v(-0.9, 0.3, 0.3), LFore = v(0.45, -0.72, -0.52),
	RFoot = v(0.6, 0.1, 0.25), RSole = v(72, -6, 0), RKnee = v(0.5, 0, -0.85), LFoot = v(-0.55, 0.02, 0.45), LSole = v(74, 6, 0), LKnee = v(-0.5, 0, -0.85), Torso = v(0.97, -0.05, 0.97),
}
local TOP: { [string]: Vector3 } = {
	Air = v(0, 0.15, 0), Root = v(0, 2.36, 0), Hips = v(24, 0, 5), Chest = v(26, 2, -4), Head = v(18, -4, 12),
	RFoot = v(0.72, 0.3, -0.75), RSole = v(44, -4, 0), LFoot = v(-0.45, 0.42, -0.6), LSole = v(46, 4, -10),
}
local FALLING: { [string]: Vector3 } = {
	Air = v(0, 0.1, 0), Root = v(0, 2.72, 0), Hips = v(12, 0, 4), Chest = v(20, 2, -3), Head = v(24, -3, 10),
	RArm = v(0.56, -0.16, -0.81), RFore = v(0.26, -0.1, -0.96), LArm = v(-0.78, 0.6, 0.16), LFore = v(0.5, -0.45, -0.74),
	RFoot = v(0.8, 0, -0.55), RSole = v(48, -6, 0), LFoot = v(-0.6, 0.14, -0.3), LSole = v(54, 8, -4), Torso = v(1.02, -0.08, 1.02),
}
function Poses.air(vertical: number, age: number, flat: Vector3, into: Pose)
	local spread = (1 - smooth(0.1, 0.36, age)) * smooth(-10, 20, vertical)
	local drop = smooth(4, 42, -vertical)
	for _, name in NAMES do
		local base = TOP[name] or HELD[name]
		local value = base + ((FALLING[name] or base) - base) * drop
		into[name] = value + ((RISE[name] or value) - value) * spread
	end
	local lean, tilt = clamp(-flat.Z / 16, -1, 1) * 9, clamp(flat.X / 16, -1, 1) * 8
	into.Hips += v(lean, 0, tilt)
	into.Chest += v(lean, 0, tilt)
	local kick = sin(age * 6) * (1 - spread) * 0.08
	into.RFoot += v(0, kick, kick)
	into.LFoot -= v(0, kick, kick)
	into.LFore += v(0, 0.06 * sin(age * 5), 0)
end

return Poses
