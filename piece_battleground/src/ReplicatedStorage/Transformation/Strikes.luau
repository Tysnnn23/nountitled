--!strict
-- The four hits of the basic attack, as poses laid over whatever the body does: pure, no state. Same parameters as Poses.luau.
-- The trunk turns first and throws the giant arm around it. At the blow the fist crosses in front of him at full speed; 0.04 s later the
-- arm has come to the other side, at its full length, well outside the body: that is what the player sees, always from behind. It stays
-- there for an instant, the other arm drawn back, then opens into the guard that is the wind-up of the next hit: right, left, right, and
-- a whole turn of the body for the last one.
--
-- Times of the keys: 0 = start, 1 = the blow (Config.Strike.Hits[i].At), 2 = the next hit may start (Length), 3 = back to the pose
-- that was there. The arms are given in the axes of the trunk and turn with it, feet and knees in the axes of the hips.
-- Air and Root are added to the body, which keeps its own bounce; height of a foot: 0 = as low as in the stance.
-- At full length the arm stretches (RShoulder carries its root away from the trunk) and its fist swells, while the other fist, which is
-- nearer to the camera, shrinks a little: otherwise it would steal the picture.
local Config = require(script.Parent.Config)
local Poses = require(script.Parent.Poses)
local Timeline = require(script.Parent.Timeline)

local Strikes = {}

local v = Vector3.new
local sin, cos, rad, max = math.sin, math.cos, math.rad, math.max
local smooth = Timeline.smooth
local read = Poses.read

local ENTER = 0.08 -- seconds to go into the hit: the time Rig.luau gives to the hit before it to melt away, along the same curve
local LEGS = 0.85 -- share of the legs taken by a hit; the rest goes on with the hovering, the run or the jump

-- A direction for a limb: degrees to the left of straight ahead (below 0: to the right), degrees above the horizontal.
local function way(left: number, up: number): Vector3
	local a, e = rad(left), rad(up)
	return v(-sin(a) * cos(e), sin(e), -cos(a) * cos(e))
end

local HITS = {
	-- 1: right, flat: from behind the shoulder, across the front, to the left
	Poses.tracks({
		{ 0, Air = v(0, 0.1, 0), Root = v(0, -0.1, 0.15), Hips = v(12, -24, 0), Chest = v(14, -42, -4), Head = v(6, -8, 0),
			RArm = way(-120, 18), RFore = way(-42, 6), RShoulder = v(0, 0.1, 0.1), LArm = way(104, -8), LFore = way(34, 8), LShoulder = v(0, 0, 0),
			RFoot = v(0.6, 0, 0.7), RSole = v(50, -10, 0), RKnee = v(0.6, 0, -1), LFoot = v(-0.6, 0.5, -0.4), LSole = v(40, 10, 0), LKnee = v(-0.6, 0, -1),
			Torso = v(1, 0, 1), Arms = v(1, 1, 0), Fists = v(1, 1, 0) },
		{ 0.46, Root = v(0, -0.15, 0.25), Hips = v(12, -44, 0), Chest = v(15, -68, -6), RArm = way(-124, 24), RFore = way(-38, 11), LArm = way(112, -14), LFore = way(36, 12), Arms = v(1.14, 1, 0), Fists = v(1.05, 1, 0) },
		{ 0.8, Hips = v(10, 2, 0), Chest = v(16, -18, 0), Head = v(6, 4, 0), RArm = way(-84, 12), RFore = way(-62, 4), LArm = way(158, -30), LFore = way(48, 38), Arms = v(1, 1, 0) },
		{ 1, Air = v(0, 0.5, 0), Root = v(0, 0.25, -0.5), Hips = v(8, 40, 0), Chest = v(18, 48, 4), Head = v(6, 16, 2),
			RArm = way(-34, 4), RFore = way(-26, 2), RShoulder = v(0.15, 0, -0.5), LArm = way(164, -32), LFore = way(138, 58),
			RFoot = v(0.3, -1, 0.7), RSole = v(80, -6, 0), RKnee = v(0.35, -0.2, -1), LFoot = v(-0.45, 1.45, -0.9), LSole = v(48, 8, 0), LKnee = v(-0.5, 0.3, -1),
			Arms = v(0.94, 1, 0), Fists = v(1.3, 0.92, 0) },
		{ 1.16, Root = v(-0.35, 0.3, -0.6), Hips = v(8, 72, 0), Chest = v(20, 94, 6), Head = v(6, 34, 2), RArm = way(-7, -5), RFore = way(-5, -6), RShoulder = v(0.45, 0, -1.65), LArm = way(152, -42), LFore = way(100, 70), Arms = v(0.95, 1, 0), Fists = v(1.36, 0.88, 0) },
		{ 1.5, Root = v(-0.4, 0.28, -0.55), Hips = v(8, 76, 0), Chest = v(20, 99, 6), Head = v(6, 40, 2), RArm = way(-9, -5), RFore = way(-6, -6), RShoulder = v(0.45, 0, -1.55), LArm = way(150, -38), LFore = way(92, 68), Fists = v(1.32, 0.9, 0) },
		{ 1.78, Hips = v(6, 88, 0), Chest = v(8, 118, 2), RArm = way(-30, -2), RFore = way(40, 20), RShoulder = v(0, 0, -0.2), LArm = way(132, -8), LFore = way(50, 52), Arms = v(1, 1, 0) },
		{ 2, Air = v(0, 0.4, 0), Root = v(0, 0.05, -0.3), Hips = v(4, 92, 0), Chest = v(2, 126, -2), Head = v(4, 54, 0), RArm = way(-38, 2), RFore = way(70, 34), LArm = way(122, 10), LFore = way(64, 46),
			RFoot = v(0.35, -0.8, 0.5), RSole = v(74, -6, 0), LFoot = v(-0.5, 0.95, -1.1), Fists = v(1, 1, 0) },
	}),
	-- 2: left, over the top, down to the right
	Poses.tracks({
		{ 0, Air = v(0, 0.4, 0), Root = v(0, 0.05, -0.1), Hips = v(4, 88, 0), Chest = v(0, 122, -4), Head = v(4, 54, 0),
			RArm = way(-36, 0), RFore = way(60, 34), RShoulder = v(0, 0, 0), LArm = way(124, 26), LFore = way(50, 44), LShoulder = v(0, 0.1, 0),
			RFoot = v(0.4, -0.4, 0.5), RSole = v(66, -6, 0), RKnee = v(0.4, 0, -1), LFoot = v(-0.5, 0.8, -0.8), LSole = v(40, 8, 0), LKnee = v(-0.4, 0, -1),
			Torso = v(1, 0, 1), Arms = v(1, 1, 0), Fists = v(1, 1, 0) },
		{ 0.46, Root = v(0, 0, 0.1), Hips = v(5, 94, 0), Chest = v(-2, 126, -8), LArm = way(122, 50), LFore = way(0, 22), Arms = v(1, 1.14, 0) },
		{ 0.8, Hips = v(12, 12, 0), Chest = v(20, 36, 4), Head = v(6, 10, 0), LArm = way(70, 44), LFore = way(34, 14), RArm = way(-110, -6), RFore = way(-20, 40), Arms = v(1, 1, 0) },
		{ 1, Air = v(0, 0.5, 0), Root = v(0, 0.2, -0.5), Hips = v(14, -38, 0), Chest = v(30, -44, -6), Head = v(6, -14, -2),
			LArm = way(40, 2), LFore = way(32, -2), LShoulder = v(-0.1, 0, -0.3), RArm = way(-140, 24), RFore = way(-30, 50), RShoulder = v(0, 0.2, 0),
			LFoot = v(-0.3, -1, 0.7), LSole = v(80, 6, 0), LKnee = v(-0.35, -0.2, -1), RFoot = v(0.45, 1.45, -0.9), RSole = v(48, -8, 0), RKnee = v(0.5, 0.3, -1),
			Arms = v(1, 0.94, 0), Fists = v(1, 1.24, 0) },
		{ 1.16, Root = v(0.35, 0.25, -0.6), Hips = v(14, -70, 0), Chest = v(32, -88, -6), Head = v(6, -34, -2), LArm = way(10, -24), LFore = way(8, -26), LShoulder = v(-0.1, 0, -0.4), RArm = way(-150, 40), RFore = way(-20, 44), RShoulder = v(0, 0.35, 0), Arms = v(1, 0.9, 0), Fists = v(1, 1.26, 0) },
		{ 1.5, Root = v(0.4, 0.22, -0.55), Hips = v(14, -74, 0), Chest = v(31, -93, -6), Head = v(6, -40, -2), LArm = way(10, -24), LFore = way(7, -26), LShoulder = v(-0.1, 0, -0.35), RArm = way(-148, 40), RFore = way(-22, 44), Fists = v(1, 1.22, 0) },
		{ 1.78, Hips = v(10, -84, 0), Chest = v(24, -110, -2), LArm = way(26, -14), LFore = way(-6, 40), LShoulder = v(0, 0, -0.1), RArm = way(-128, 14), RFore = way(-54, 20), RShoulder = v(0, 0.1, 0) },
		{ 2, Air = v(0, 0.35, 0), Root = v(0, -0.1, -0.3), Hips = v(8, -88, 0), Chest = v(20, -118, 2), Head = v(4, -54, 0), LArm = way(36, -10), LFore = way(-36, 56), RArm = way(-124, -4), RFore = way(-60, 4),
			LFoot = v(-0.35, -0.8, 0.5), LSole = v(74, 6, 0), RFoot = v(0.5, 0.95, -1.1), Arms = v(1, 1, 0), Fists = v(1, 1, 0) },
	}),
	-- 3: right again, from low and wide, rising to the left
	Poses.tracks({
		{ 0, Air = v(0, 0.3, 0), Root = v(0, -0.15, -0.1), Hips = v(10, -86, 0), Chest = v(22, -116, 4), Head = v(4, -54, 0),
			RArm = way(-124, -20), RFore = way(-66, -16), RShoulder = v(0, -0.1, 0.1), LArm = way(42, -12), LFore = way(-36, 52), LShoulder = v(0, 0, 0),
			RFoot = v(0.5, 0.6, -0.6), RSole = v(40, -8, 0), RKnee = v(0.4, 0, -1), LFoot = v(-0.4, -0.4, 0.5), LSole = v(66, 6, 0), LKnee = v(-0.4, 0, -1),
			Torso = v(1, 0, 1), Arms = v(1, 1, 0), Fists = v(1, 1, 0) },
		{ 0.46, Root = v(0, -0.3, 0.1), Hips = v(12, -90, 0), Chest = v(26, -118, 8), RArm = way(-122, -26), RFore = way(-78, -24), LArm = way(70, -14), LFore = way(-10, 44), Arms = v(1.16, 1, 0), Fists = v(1.08, 1, 0) },
		{ 0.8, Air = v(0, 0.7, 0), Hips = v(8, -10, 0), Chest = v(16, -32, 4), Head = v(4, -8, 0), RArm = way(-78, -22), RFore = way(-68, -20), LArm = way(156, -34), LFore = way(44, 30), Arms = v(1, 1, 0) },
		{ 1, Air = v(0, 0.85, 0), Root = v(0, 0.4, -0.5), Hips = v(-4, 38, 0), Chest = v(-2, 46, -6), Head = v(-4, 16, -2),
			RArm = way(-32, 7), RFore = way(-24, 10), RShoulder = v(0.15, 0.2, -0.5), LArm = way(164, -38), LFore = way(138, 56),
			RFoot = v(0.3, -1.2, 0.5), RSole = v(82, -6, 0), RKnee = v(0.35, -0.2, -1), LFoot = v(-0.45, 1.6, -0.9), LSole = v(48, 8, 0), LKnee = v(-0.5, 0.3, -1),
			Arms = v(0.94, 1, 0), Fists = v(1.32, 0.92, 0) },
		{ 1.16, Root = v(-0.5, 0.45, -0.55), Hips = v(-4, 72, 0), Chest = v(-6, 94, -6), Head = v(-6, 38, 0), RArm = way(-9, 17), RFore = way(-7, 19), RShoulder = v(0.45, 0.45, -1.65), LArm = way(152, -48), LFore = way(100, 66), Arms = v(0.95, 1, 0), Fists = v(1.4, 0.88, 0) },
		{ 1.5, Root = v(-0.55, 0.42, -0.5), Hips = v(-4, 76, 0), Chest = v(-7, 99, -6), Head = v(-6, 42, 0), RArm = way(-11, 18), RFore = way(-8, 20), RShoulder = v(0.45, 0.45, -1.55), LArm = way(150, -44), LFore = way(92, 64), Fists = v(1.36, 0.9, 0) },
		{ 1.78, Hips = v(0, 86, 0), Chest = v(-4, 112, -2), RArm = way(-28, 16), RFore = way(44, 36), RShoulder = v(0, 0.1, -0.2), LArm = way(130, -14), LFore = way(50, 34), Arms = v(1, 1, 0) },
		{ 2, Air = v(0, 0.6, 0), Root = v(0, 0.05, -0.3), Hips = v(4, 90, 0), Chest = v(2, 120, 0), Head = v(4, 54, 0), RArm = way(-34, 14), RFore = way(64, 38), LArm = way(124, -8), LFore = way(58, 32),
			RFoot = v(0.35, -0.8, 0.4), LFoot = v(-0.5, 0.9, -0.9), Fists = v(1, 1, 0) },
	}),
	-- 4: goes on turning the same way, folded on itself, stops for an instant with the giant arm raised above and behind his head, then
	-- brings it down in front of him with his whole weight
	Poses.tracks({
		{ 0, Air = v(0, 0.6, 0), Root = v(0, 0, -0.1), Hips = v(6, 90, 0), Chest = v(6, 120, 0), Head = v(6, 58, 0),
			RArm = way(-34, 14), RFore = way(60, 38), RShoulder = v(0, 0, 0), LArm = way(122, -6), LFore = way(50, 30), LShoulder = v(0, 0, 0),
			RFoot = v(0.4, 0.3, 0.3), RSole = v(55, -6, 0), RKnee = v(0.5, 0, -1), LFoot = v(-0.45, 0.8, -0.4), LSole = v(40, 8, 0), LKnee = v(-0.5, 0, -1),
			Torso = v(1, 0, 1), Arms = v(1, 1, 0), Fists = v(1, 1, 0) },
		{ 0.28, Root = v(0, -0.15, 0), Hips = v(14, 190, 0), Chest = v(22, 196, 4), Head = v(14, 170, 0), RArm = way(-60, 20), RFore = way(10, 50), LArm = way(74, -20), LFore = way(-10, 10), RFoot = v(0.5, 1, -0.3), LFoot = v(-0.5, 1.1, -0.4) },
		{ 0.52, Air = v(0, 0.5, 0), Root = v(0, -0.2, 0.25), Hips = v(4, 306, 0), Chest = v(-4, 294, 0), Head = v(0, 336, 0), RArm = way(-130, 56), RFore = way(-60, 22), RShoulder = v(0, 0.3, 0.2), LArm = way(104, -32), LFore = way(92, -26), Arms = v(1.2, 1, 0), Fists = v(1.3, 1, 0) },
		{ 0.72, Root = v(0, -0.2, 0.4), Hips = v(2, 312, 0), Chest = v(-10, 290, -2), Head = v(-2, 342, 0), RArm = way(-136, 60), RFore = way(-58, 18), LArm = way(108, -36), LFore = way(100, -32), RFoot = v(0.5, -0.5, 0.3), LFoot = v(-0.5, 1, -0.9), Arms = v(1.3, 1, 0), Fists = v(1.5, 1, 0), Torso = v(1.05, 0, 1.07) },
		{ 0.9, Hips = v(10, 372, 0), Chest = v(12, 346, 2), RArm = way(-60, 52), RFore = way(-34, 40), RShoulder = v(0.1, 0.3, -0.1), LArm = way(150, -40), LFore = way(90, -20) },
		{ 1, Air = v(0, 0.8, 0), Root = v(0, 0.2, -1.3), Hips = v(18, 398, 10), Chest = v(30, 402, 14), Head = v(6, 366, 2),
			RArm = way(-26, 6), RFore = way(-20, 0), RShoulder = v(0.2, 0.1, -0.75), LArm = way(170, -20), LFore = way(140, 10),
			RFoot = v(-0.2, -0.4, 1.6), RSole = v(84, -6, 0), RKnee = v(0.4, -0.4, -1), LFoot = v(-0.9, 0.7, 0.3), LSole = v(70, 8, 0), LKnee = v(-0.6, -0.2, -1),
			Arms = v(1, 1, 0), Fists = v(1.65, 0.92, 0), Torso = v(0.97, 0, 0.97) },
		{ 1.12, Root = v(-0.3, 0.25, -1.7), Hips = v(20, 424, 16), Chest = v(32, 440, 16), Head = v(4, 388, 2), RArm = way(8, -14), RFore = way(11, -16), RShoulder = v(0.4, 0, -1.8), LArm = way(164, -14), LFore = way(122, 30), Arms = v(0.95, 1, 0), Fists = v(1.75, 0.88, 0) },
		{ 1.36, Root = v(-0.35, 0.2, -1.75), Hips = v(20, 429, 16), Chest = v(32, 445, 17), Head = v(4, 392, 2), RArm = way(5, -15), RFore = way(8, -17), RShoulder = v(0.4, 0, -1.7), LArm = way(160, -12), LFore = way(118, 32), Fists = v(1.66, 0.9, 0) },
		{ 1.7, Hips = v(10, 404, 4), Chest = v(16, 416, 4), Head = v(4, 380, 0), RArm = way(-52, -22), RFore = way(-20, 4), RShoulder = v(0, 0, -0.2), LArm = way(118, -8), LFore = way(74, 44), Arms = v(1, 1, 0), Torso = v(1, 0, 1) },
		{ 2, Air = v(0, 0.3, 0), Root = v(0, 0, -0.4), Hips = v(6, 380, 0), Chest = v(8, 388, 2), Head = v(4, 370, 0), RArm = way(-84, -16), RFore = way(-44, 20), LArm = way(102, -6), LFore = way(54, 36),
			RFoot = v(0.6, -0.5, 0.5), RSole = v(60, -10, 0), RKnee = v(0.6, 0, -1), LFoot = v(-0.6, 0.5, -0.4), LSole = v(45, 12, 0), LKnee = v(-0.6, 0, -1), Arms = v(1, 1, 0), Fists = v(1, 1, 0) },
	}),
}

local SEAT = Poses.Stance.Root.Y
local ANGLES, SIZES = { "Hips", "Chest", "Head" }, { "Torso", "Arms", "Fists" }
local ARMS = { "RArm", "RFore", "RShoulder", "LArm", "LFore", "LShoulder" }
local LIMBS = { { "RFoot", "RSole", "RKnee" }, { "LFoot", "LSole", "LKnee" } }

local function turned(p: Vector3, degrees: number): Vector3 -- around the upright axis, to the left
	local c, s = cos(rad(degrees)), sin(rad(degrees))
	return v(p.X * c + p.Z * s, p.Y, p.Z * c - p.X * s)
end

-- Seconds after the start -> time of the keys
local function beat(age: number, at: number, length: number, settle: number): number
	if age < at then
		return age / at
	elseif age < length then
		return 1 + (age - at) / (length - at)
	end
	return 2 + (age - length) / settle
end

-- Changes the pose in place, `age` seconds after the start of hit 1 to 4. It comes from the pose that is given and goes back to it.
-- The return begins at Length and lasts Config.Strike.Settle; a next hit that starts in the meantime takes the twist over. True once it is over.
function Strikes.apply(index: number, age: number, pose: Poses.Pose): boolean
	local hit, keys = Config.Strike.Hits[index], HITS[index]
	local settle = Config.Strike.Settle
	if not hit or not keys or age >= hit.Length + settle then
		return true
	end
	local share = smooth(0, ENTER, age) * (1 - smooth(hit.Length, hit.Length + settle, age))
	if share <= 0 then
		return false
	end
	local t = beat(age, hit.At, hit.Length, settle)
	local function mixed(name: string, now: Vector3): Vector3
		return now + (read(keys[name], t) - now) * share
	end

	-- trunk and head; the last hit comes back one whole turn further, which is the same place
	local round = if index == #HITS and age > hit.At then v(0, 360, 0) else Vector3.zero
	local facing = pose.Chest.Y
	for _, name in ANGLES do
		local angles = mixed(name, pose[name] + round)
		pose[name] = if angles.Y > 180 then angles - v(0, 360, 0) else angles
	end
	for _, name in SIZES do
		pose[name] = mixed(name, pose[name])
	end
	for _, name in ARMS do
		pose[name] = turned(mixed(name, turned(pose[name], -facing)), pose.Chest.Y)
	end

	-- legs: carried by the hips, still moving with what the body does
	local seat = pose.Root
	local push = read(keys.Root, t) * share
	local low = v(0, seat.Y + push.Y - SEAT, 0)
	local turn = (read(keys.Hips, t).Y - round.Y) * share
	local part = share * LEGS
	pose.Air += read(keys.Air, t) * share
	pose.Root = seat + push
	for _, limb in LIMBS do
		local foot, sole, knee = limb[1], limb[2], limb[3]
		local now = pose[foot] - v(seat.X, 0, seat.Z)
		local goal = read(keys[foot], t) + low
		now += (v(goal.X, max(goal.Y, -pose.Air.Y), goal.Z) - now) * part -- a leg may hang, never through the ground
		pose[foot] = v(pose.Root.X, 0, pose.Root.Z) + turned(now, turn)
		pose[sole] += (read(keys[sole], t) - pose[sole]) * part + v(0, turn, 0)
		pose[knee] = turned(pose[knee] + (read(keys[knee], t) - pose[knee]) * part, turn)
	end
	return false
end

return Strikes
