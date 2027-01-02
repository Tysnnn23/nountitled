--!strict
-- Kong Gun, as poses laid over whatever the body does: pure, no state. Same parameters as Poses.luau.
-- He turns away and rams his left arm into itself, high behind the head, in jerks, until the fist is flush on a ball; comes down on his
-- toes, pressed like a spring; springs nearly lying, head first, low over the ground, the ball drawn back, then beside the head, its front
-- turned to the enemy. The trunk whips round and the forearm jumps out straight ahead, far longer than it is; the upper arm stays a ball.
-- Then the blow goes on, low, past the enemy, the right arm flies up behind, and he lands on his toes.
--
-- The whole body rolls about its spine while it lies, so nothing here follows the trunk as in Strikes.luau: straight ahead stays straight
-- ahead whatever the trunk does. Arms: directions seen by who stands upright behind him. Root and feet: heights above the ground.
-- Hips and Chest: (how far the spine bends towards the enemy, turn to the left about the spine, tilt to the right), made into the
-- angles of Poses.luau at each frame. LGoal: studs to the right, height, studs ahead.
local Config = require(script.Parent.Parent.Config)
local Poses = require(script.Parent.Parent.Poses)
local Timeline = require(script.Parent.Parent.Timeline)

local KongGun = {}

local v = Vector3.new
local sin, cos, rad, deg = math.sin, math.cos, math.rad, math.deg
local smooth = Timeline.smooth
local read = Poses.read

local TUNING = Config.Attacks.KongGun
local LAUNCH, LAND, LENGTH = TUNING.Launch, TUNING.Land, TUNING.Length
local OVER = LENGTH + TUNING.Settle
local SUNK = v(0.55, 0.13, 0) -- lengths of the upper arm and of the forearm once rammed
local FOLD = 0.035 -- seconds taken by one jerk
local FULL = TUNING.Gap -- studs: how far ahead of his middle the front of the fist goes
local SHORT = 7 -- the same when a wall leaves nothing of the stretch
local NEEDS = { 5.1, 7.6 } -- studs that the arms take ahead of him while he loads, then from the spring to the end: nearer to a wall, he draws back
local HINGE = v(-1, -1, 0) -- axis of the left elbow: across every direction that the loaded arm takes, so that it never rolls

-- A direction for a limb: degrees to the left of straight ahead (below 0: to the right), degrees above the horizontal.
local function way(left: number, up: number): Vector3
	local a, e = rad(left), rad(up)
	return v(-sin(a) * cos(e), sin(e), -cos(a) * cos(e))
end

-- A direction of the trunk, when this one is turned by so many degrees to the left.
local function turned(degrees: number, direction: Vector3): Vector3
	local c, s = cos(rad(degrees)), sin(rad(degrees))
	return v(direction.X * c + direction.Z * s, direction.Y, direction.Z * c - direction.X * s)
end

local HELD = Poses.Held

-- Seconds for Launch = 0.5, At = 0.72, Land = 1.07 and Length = 1.25; they follow these settings.
local KEYS = {
	{ 0, Root = v(0, 3.2, 0.1), Hips = v(16, 8, 0), Chest = v(14, 20, 0), Head = v(8, 0, 0),
		LArm = way(112, 22), LFore = way(40, 46), LShoulder = v(0, 0, 0), LHinge = v(0, 0, 0), RArm = way(-64, -22), RFore = way(10, 10), RShoulder = v(0, 0, 0),
		LFoot = v(-0.7, 1.3, -0.4), LSole = v(40, 10, 0), LKnee = v(-0.6, 0.2, -1), RFoot = v(0.6, 1.5, -0.6), RSole = v(40, -10, 0), RKnee = v(0.6, 0.3, -1),
		LReach = SUNK, LGoal = v(0, 3.72, FULL), Torso = v(1, 0, 1), Arms = v(1, 1, 0), Fists = v(1, 1, 0), Legs = v(1, 1, 0) },
	-- turned away, knees drawn up, the arm goes up behind the head
	{ 0.1, Root = v(0, 3.25, 0.3), Hips = v(10, 34, -6), Chest = v(8, 60, -14), Head = v(4, 24, -4),
		LArm = way(108, 6), LFore = v(-0.65, 0.6, -0.1), LShoulder = v(-0.15, 0, 0.2), LHinge = HINGE, RArm = way(-66, -44), RFore = way(14, -14),
		LFoot = v(-0.9, 1.9, -0.6), LSole = v(52, 34, 0), LKnee = v(-0.8, 0.5, -0.8), RFoot = v(0.3, 2.2, -0.9), RSole = v(52, 20, 0), RKnee = v(0, 0.6, -1) },
	{ 0.24, Root = v(0, 3.2, 0.4), Hips = v(6, 50, -12), Chest = v(4, 86, -24), Head = v(8, 38, -8),
		LArm = way(126, 22), LFore = way(134, 40), LShoulder = v(-0.25, 0, 0.35), RArm = way(-74, -56), RFore = way(-8, -34),
		LFoot = v(-1, 2, -0.5), RFoot = v(0.3, 2.3, -0.9), Arms = v(1, 1.15, 0), Fists = v(1, 1.1, 0) },
	{ 0.36, Root = v(0, 2.8, 0.4), Hips = v(6, 52, -12), Chest = v(4, 94, -26),
		LArm = way(132, 34), LFore = way(138, 46), RArm = way(-76, -52), RFore = way(0, -34), LFoot = v(-1.5, 0.85, 0.2), RFoot = v(1.3, 1, -0.5) },
	-- pressed on his toes, legs wide
	{ 0.45, Root = v(0, 2.08, 0.3), Hips = v(18, 44, -6), Chest = v(18, 92, -22), Head = v(10, 36, -6),
		LArm = way(134, 42), LFore = way(138, 46), LShoulder = v(-0.35, 0.2, 0.45), RArm = way(-78, -40), RFore = way(16, -30),
		LFoot = v(-1.9, 0, 0.5), LSole = v(40, 40, 0), LKnee = v(-0.9, 0.35, -0.5), RFoot = v(1.8, 0, -0.4), RSole = v(40, -20, 0), RKnee = v(0.8, 0.35, -0.7), Legs = v(1.08, 1.08, 0) },
	{ 0.5, Root = v(0, 2.05, 0.1), Hips = v(36, 40, 0), Chest = v(40, 80, -8), Head = v(8, 20, 0), LArm = way(134, 42), LFore = way(134, 44), RArm = way(-70, -34), RFore = way(20, -22),
		LFoot = v(-1.9, 0, 0.7), LSole = v(70, 30, 0), RFoot = v(1.8, 0, 0), RSole = v(70, -20, 0) },
	-- the flight: a low arrow, the ball behind the shoulder, then beside the head, its front turned to the enemy
	{ 0.58, Root = v(0.2, 2.35, 0.9), Hips = v(78, 44, 0), Chest = v(74, 66, 0), Head = v(4, 4, 0),
		LArm = way(110, 50), LFore = way(100, 48), LShoulder = v(-0.3, 0.3, 0.5), RArm = way(-62, -20), RFore = way(24, -4), RShoulder = v(0.1, 0, -0.4),
		LFoot = v(-0.9, 1.7, 4.3), LSole = v(150, 6, 0), LKnee = v(-0.9, -0.3, -0.2), RFoot = v(0.9, 1.3, 4), RSole = v(150, -6, 0), RKnee = v(0.9, -0.3, -0.2), Legs = v(1, 1, 0) },
	{ 0.66, Hips = v(78, 46, 0), Chest = v(74, 72, 0), LArm = way(20, 14), LFore = way(12, 6), LShoulder = v(-0.3, 0.3, 0.6) },
	{ 0.695, Root = v(0.5, 2.35, 0.8), Hips = v(78, 42, 0), Chest = v(74, 66, 0), Head = v(4, 0, 0),
		LArm = way(10, 6), LFore = way(6, 2), LReach = SUNK, RArm = way(-66, -20), RFore = way(20, 0), Arms = v(1, 1.15, 0), Fists = v(1, 1.1, 0) },
	-- the blow: on the axis
	{ 0.745, Root = v(0.3, 2.3, 1.5), Hips = v(80, 20, 0), Chest = v(80, 30, 0), LArm = way(-4, -6), LFore = way(-4, -6), LShoulder = v(-0.9, -0.2, -0.3),
		LReach = v(0.43, 1, 1), LGoal = v(0, 3.72, FULL), RArm = way(-96, -16), RFore = way(-30, -6), Arms = v(1, 0.95, 0), Fists = v(0.9, 1.75, 0) },
	{ 0.785, LGoal = v(0, 3.72, FULL - 0.2) },
	{ 0.825, Hips = v(77, 8, 0), Chest = v(77, 12, 0), LGoal = v(0, 3.72, FULL) },
	{ 0.845, Root = v(0.3, 2.35, 1.3), Hips = v(72, 0, 0), Chest = v(70, -6, 0), Head = v(4, -12, 0),
		LArm = way(-10, -4), LFore = way(-10, -4), LShoulder = v(-0.9, -0.2, -0.4), LReach = v(0.43, 1, 1), LGoal = v(0.1, 3.7, FULL), RArm = way(-112, -8), RFore = way(-124, 26), RShoulder = v(0, 0, 0), Arms = v(1, 0.95, 0), Fists = v(0.88, 1.7, 0),
		LFoot = v(-1, 1.5, 4.5), RFoot = v(0.9, 1.7, 3) },
	{ 0.895, LArm = way(-34, -14), LFore = way(-34, -14), LGoal = v(1.9, 2.8, 10.3), RArm = v(0.5, 0.55, 0.65), RFore = v(0.1, 0.6, 0.8) },
	-- low and past the enemy, the right arm up behind, one leg trailing
	{ 0.95, Root = v(0.1, 2.75, 0.4), Hips = v(44, -60, 0), Chest = v(40, -104, 0), Head = v(8, -50, 0),
		LArm = way(-46, -28), LFore = way(-46, -28), LShoulder = v(0.2, 0, -0.6), LReach = v(0.55, 1.6, 1), LGoal = v(3.1, 1.6, 8.5), RArm = v(-0.35, 0.75, 0.5), RFore = v(-0.75, -0.1, 0.6), Arms = v(1, 0.9, 0), Fists = v(1, 1.35, 0),
		LFoot = v(-1, 1.2, 3), LSole = v(110, -10, 0), LKnee = v(-0.6, 0.1, -1), RFoot = v(0.7, 0.9, 1), RSole = v(70, -20, 0), RKnee = v(0.6, 0.2, -1) },
	-- on his toes, knees bent
	{ 1.07, Root = v(0, 2.45, 0.1), Hips = v(10, -40, 8), Chest = v(24, -88, 0), Head = v(10, -40, 0),
		LArm = way(-50, -26), LFore = way(-60, 0), LShoulder = v(0.1, 0, -0.1), LHinge = HINGE, LReach = v(0.9, 0.95, 0), LGoal = v(5, 2.4, 5), RArm = v(-0.1, 0.55, 0.8), RFore = v(-0.5, 0.1, 0.8), Arms = v(1, 1, 0), Fists = v(1, 1, 0),
		LFoot = v(-1.1, 0, -0.5), LSole = v(44, -10, 0), LKnee = v(-0.8, 1.2, -0.9), RFoot = v(0.9, 0, 0.1), RSole = v(40, -24, 0), RKnee = v(1, 0.9, -0.8) },
	{ 1.11, RFore = v(0.35, 0.25, 0.9) },
	{ 1.16, LArm = way(20, 0), LFore = way(-60, 20), RArm = v(0.6, 0.42, 0.68), RFore = v(0.95, 0.2, 0) },
	{ 1.205, LArm = v(-0.78, 0.33, -0.53), RArm = v(1, 0.05, -0.05), RFore = v(0.72, 0.06, -0.69) },
	{ 1.25, Root = v(0, 3.2, 0.1), Hips = v(16, -18, -2), Chest = v(14, -30, 0), Head = v(12, -14, -4),
		LArm = turned(-20, HELD.LArm), LFore = turned(-20, HELD.LFore), LReach = v(1, 1, 0), LHinge = v(0, 0, 0), RArm = turned(-20, HELD.RArm), RFore = turned(-20, HELD.RFore),
		LFoot = v(-0.8, 1, -0.5), RFoot = v(0.5, 1.1, -0.7) },
}

local WRITTEN = { 0, 0.5, 0.72, 1.07, 1.25 }
local SET = { 0, LAUNCH, TUNING.At, LAND, LENGTH }

local function retime(seconds: number): number
	local i = 2
	while i < #WRITTEN and seconds > WRITTEN[i] do
		i += 1
	end
	return SET[i - 1] + (seconds - WRITTEN[i - 1]) / (WRITTEN[i] - WRITTEN[i - 1]) * (SET[i] - SET[i - 1])
end

for _, key in KEYS :: { any } do
	key[1] = retime(key[1])
end
local TRACKS = Poses.tracks(KEYS :: any)

-- (bend, turn, tilt) about the spine -> (lean, turn, tilt) of Poses.luau: the same attitude of the body.
local function attitude(a: Vector3): Vector3
	local bend, turn, tilt = rad(a.X), rad(a.Y), rad(a.Z)
	local sb, cb, sw, cw, st, ct = sin(bend), cos(bend), sin(turn), cos(turn), sin(tilt), cos(tilt)
	local yaw = deg(math.atan2(sw * ct + cw * sb * st, cw * cb))
	return v(
		deg(math.asin(math.clamp(cw * sb * ct - sw * st, -1, 1))),
		yaw + 360 * math.round((a.Y - yaw) / 360), -- the turn nearest to the one that was written
		deg(math.atan2(cw * st + sw * sb * ct, cb * ct))
	)
end

-- How far the arm has sunk, 0 to 1 and a little over at each jerk; the shock of the jerks through the body.
local function rammed(age: number): (number, number)
	local jerks = TUNING.Jerks
	local sunk, shock = 0, 0
	for i, jerk in jerks do
		local share = (i / #jerks) ^ 0.5 - ((i - 1) / #jerks) ^ 0.5 -- the arm is long: the first one takes half of it
		local after = math.max(age - jerk, 0)
		sunk += share * smooth(jerk - FOLD, jerk, age) * (1 + 0.25 * math.exp(-after / 0.03))
		local u = math.max(age - jerk + FOLD, 0) / FOLD
		shock += u * math.exp(1 - u)
	end
	return sunk, shock * (1 - smooth(LAUNCH - 0.03, LAUNCH, age))
end

-- With a wall `room` studs ahead: the front of the fist stays on it and the arm gets thicker by what it loses in length; nearer than even the
-- loaded arm allows it, the whole body draws back.
local function against(room: number, age: number, pose: Poses.Pose, share: number)
	local lost = math.clamp((FULL - room) / (FULL - SHORT), 0, 1) * share * (smooth(LAUNCH, TUNING.At, age) - smooth(LAND, LENGTH, age))
	pose.LReach *= v(1, 1 - (1 - SUNK.Y) * lost, 1)
	pose.Arms *= v(1, 1 + 0.25 * lost, 1)
	pose.Fists *= v(1, 1 - 0.25 * lost, 1)
	local needs = NEEDS[1] + (NEEDS[2] - NEEDS[1]) * (smooth(LAUNCH - 0.06, LAUNCH + 0.05, age) - smooth(LENGTH - 0.1, LENGTH + 0.05, age))
	local back = v(0, 0, math.max(needs - room, 0) * share)
	pose.Root += back
	pose.RFoot += back
	pose.LFoot += back
end

local TRUNK = { Hips = true, Chest = true }
local LOWER = { Root = true, Hips = true, RFoot = true, RSole = true, RKnee = true, LFoot = true, LSole = true, LKnee = true }

-- True once it is over and the body does what it did before. room: studs from his middle to a wall straight ahead.
function KongGun.apply(age: number, pose: Poses.Pose, room: number?): boolean
	if age >= OVER then
		return true
	end
	local enter = smooth(0, TUNING.Enter, age)
	local upper = enter * (1 - smooth(LENGTH, OVER, age))
	local lower = enter * (1 - smooth(LAND, OVER, age)) -- from the landing on, the legs belong to the bounce again
	local sunk, shock = rammed(age)
	local free = math.max(room or math.huge, 0)
	pose.Air *= 1 - lower
	for name, track in TRACKS do
		local goal = read(track, age)
		if name == "LReach" and age < LAUNCH then
			goal = v(1, 1, 0):Lerp(SUNK, sunk)
		elseif name == "Root" then
			goal -= v(0, 0.12 * shock, 0)
		elseif name == "Chest" or name == "Head" then
			goal += v(5 * shock, 0, 0)
		elseif name == "LGoal" then
			goal = v(goal.X, goal.Y, -math.min(goal.Z, FULL, free))
		end
		if TRUNK[name] then
			goal = attitude(goal)
		end
		pose[name] += (goal - pose[name]) * (if LOWER[name] then lower else upper)
	end
	against(free, age, pose, upper)
	Poses.tremble(pose, age, 1.2 * smooth(0.12, LAUNCH - 0.05, age) * (1 - smooth(LAUNCH - 0.02, LAUNCH + 0.02, age)))
	return false
end

return KongGun
