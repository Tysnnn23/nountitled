--!strict
-- Kong Gun, as poses laid over whatever the body does: pure, no state. Same parameters as Poses.luau.
-- He turns away and rams his right arm into itself, high behind the head, in jerks; comes down on his toes, pressed like a spring; springs
-- nearly lying, head first, low over the ground; the trunk whips round and the arm jumps out straight ahead, longer than it is. Then the
-- blow goes on, low, past the enemy, the other arm flies up behind, and he lands on his toes.
--
-- The whole body rolls about its spine while it lies, so nothing here follows the trunk as in Strikes.luau: straight ahead stays straight
-- ahead whatever the trunk does. Arms: directions seen by who stands upright behind him. Root and feet: heights above the ground.
-- Hips and Chest: (how far the spine bends towards the enemy, turn to the left about the spine, tilt to the right), made into the
-- angles of Poses.luau at each frame.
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
local SUNK = v(0.3, 0.22, 0) -- lengths of the upper arm and of the forearm once rammed
local FOLD = 0.035 -- seconds taken by one jerk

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
	{ 0, Root = v(0, 3.3, 0.1), Hips = v(16, -8, 0), Chest = v(14, -20, 0), Head = v(8, 0, 0),
		RArm = way(-70, 0), RFore = way(-60, 40), RShoulder = v(0, 0, 0), LArm = way(64, -22), LFore = way(-10, 10), LShoulder = v(0, 0, 0),
		RFoot = v(0.7, 1.3, -0.4), RSole = v(40, -10, 0), RKnee = v(0.6, 0.2, -1), LFoot = v(-0.6, 1.5, -0.6), LSole = v(40, 10, 0), LKnee = v(-0.6, 0.3, -1),
		RReach = v(0.3, 0.22, 0), Torso = v(1, 0, 1), Arms = v(1, 1, 0), Fists = v(1, 1, 0), Legs = v(1, 1, 0) },
	-- turned away, knees drawn up, the arm goes up behind the head
	{ 0.1, Root = v(0, 3.55, 0.3), Hips = v(8, -34, 4), Chest = v(2, -60, 8), Head = v(4, -24, 4),
		RArm = way(-118, 30), RFore = v(-0.1, 0.9, 0.5), RShoulder = v(0.15, 0.25, 0.2), LArm = way(66, -44), LFore = way(-14, -14),
		RFoot = v(0.9, 1.9, -0.6), RSole = v(52, -34, 0), RKnee = v(0.8, 0.5, -0.8), LFoot = v(-0.3, 2.2, -0.9), LSole = v(52, -20, 0), LKnee = v(0, 0.6, -1) },
	{ 0.24, Root = v(0, 3.55, 0.4), Hips = v(2, -50, 10), Chest = v(-4, -86, 14), Head = v(8, -38, 8),
		RArm = way(-132, 36), RFore = way(-142, 56), RShoulder = v(0.25, 0.4, 0.35), LArm = way(74, -56), LFore = way(8, -34),
		RFoot = v(1, 2, -0.5), LFoot = v(-0.3, 2.3, -0.9) },
	{ 0.36, Root = v(0, 3, 0.4), Hips = v(4, -52, 10), Chest = v(0, -94, 18),
		RArm = way(-134, 38), RFore = way(-140, 48), LArm = way(76, -52), LFore = way(0, -34), RFoot = v(1.5, 0.85, 0.2), LFoot = v(-1.3, 1, -0.5) },
	-- pressed on his toes, legs wide
	{ 0.45, Root = v(0, 2.08, 0.3), Hips = v(18, -44, 6), Chest = v(18, -92, 18), Head = v(10, -36, 6),
		RArm = way(-134, 42), RFore = way(-138, 46), RShoulder = v(0.35, 0.45, 0.45), LArm = way(78, -40), LFore = way(-16, -30),
		RFoot = v(1.9, 0, 0.5), RSole = v(40, -40, 0), RKnee = v(0.9, 0.35, -0.5), LFoot = v(-1.8, 0, -0.4), LSole = v(40, 20, 0), LKnee = v(-0.8, 0.35, -0.7), Legs = v(1.08, 1.08, 0) },
	{ 0.5, Root = v(0, 2.05, 0.1), Hips = v(36, -40, 0), Chest = v(40, -80, 8), Head = v(8, -20, 0), LArm = way(70, -34), LFore = way(-20, -22),
		RFoot = v(1.9, 0, 0.7), RSole = v(70, -30, 0), LFoot = v(-1.8, 0, 0), LSole = v(70, 20, 0) },
	-- the flight: a low arrow, the ball behind the shoulder
	{ 0.58, Root = v(-0.2, 2.35, 0.9), Hips = v(78, -40, 0), Chest = v(74, -62, 0), Head = v(4, -4, 0),
		RArm = way(-150, 38), RFore = way(-152, 38), RShoulder = v(0.4, 0.3, 0.3), LArm = way(62, -20), LFore = way(-24, -4), LShoulder = v(-0.1, 0, -0.4),
		RFoot = v(0.9, 1.7, 4.3), RSole = v(150, -6, 0), RKnee = v(0.9, -0.3, -0.2), LFoot = v(-0.9, 1.3, 4), LSole = v(150, 6, 0), LKnee = v(-0.9, -0.3, -0.2), Legs = v(1, 1, 0) },
	{ 0.66, Hips = v(78, -38, 0), Chest = v(74, -64, 0), RArm = way(-152, 40), RFore = way(-154, 40), RShoulder = v(0.4, 0.3, 0.4) },
	{ 0.69, Root = v(-0.4, 2.35, 0.8), Hips = v(78, -30, 0), Chest = v(74, -56, 0), Head = v(4, 0, 0),
		RArm = way(-100, 54), RFore = way(-100, 54), RReach = v(0.3, 0.22, 0), LArm = way(66, -20), LFore = way(-20, 0), Arms = v(1, 1, 0), Fists = v(1, 1, 0) },
	-- the blow: over the line of the right shoulder, so that it shows from behind
	{ 0.72, Hips = v(77, -12, 0), Chest = v(73, -24, 0), RArm = way(-10, 20), RFore = way(-10, 20), RShoulder = v(0.7, 0.7, -0.2), RReach = v(0.9, 0.9, 0) },
	{ 0.745, Root = v(-0.9, 2.3, 0.4), Hips = v(75, -6, 0), Chest = v(70, -8, 0), Head = v(4, 6, 0),
		RArm = way(-4, 6), RFore = way(-4, 6), RShoulder = v(1.1, 0.8, -0.8), RReach = v(1.9, 1.9, 0), LArm = way(96, -8), LFore = way(50, 20), Arms = v(1.3, 1, 0), Fists = v(1.95, 0.9, 0) },
	{ 0.785, RReach = v(1.66, 1.66, 0) },
	{ 0.825, RReach = v(1.78, 1.78, 0) },
	{ 0.845, Root = v(-1, 2.35, 0.2), Hips = v(70, 8, 0), Chest = v(65, 16, 0), Head = v(4, 12, 0),
		RArm = way(-4, 5), RFore = way(-4, 5), RShoulder = v(1.1, 0.8, -0.9), RReach = v(1.7, 1.7, 0), LArm = way(112, -8), LFore = way(124, 26), LShoulder = v(0, 0, 0), Arms = v(1.25, 1, 0), Fists = v(1.85, 0.88, 0),
		RFoot = v(1, 1.5, 4.5), LFoot = v(-0.9, 1.7, 3) },
	{ 0.895, RArm = way(32, -10), RFore = way(32, -10), LArm = v(-0.5, 0.55, 0.65), LFore = v(-0.1, 0.6, 0.8) },
	-- low and past the enemy, the left arm up behind, one leg trailing
	{ 0.95, Root = v(-0.1, 2.75, 0), Hips = v(44, 60, 0), Chest = v(40, 104, 0), Head = v(8, 50, 0),
		RArm = way(76, -26), RFore = way(76, -26), RShoulder = v(-0.4, 0, -0.6), RReach = v(1.35, 1.35, 0), LArm = v(0.35, 0.75, 0.5), LFore = v(0.75, -0.1, 0.6), Fists = v(1.25, 0.95, 0),
		RFoot = v(1, 1.2, 3), RSole = v(110, 10, 0), RKnee = v(0.6, 0.1, -1), LFoot = v(-0.7, 0.9, 1), LSole = v(70, 20, 0), LKnee = v(-0.6, 0.2, -1) },
	{ 1.05, RReach = v(0.9, 0.9, 0) },
	-- on his toes, knees bent
	{ 1.07, Root = v(0, 2.45, 0.1), Hips = v(10, 40, -8), Chest = v(24, 88, 0), Head = v(10, 40, 0),
		RArm = way(66, -26), RFore = way(56, -10), RShoulder = v(-0.1, 0, -0.1), LArm = v(0.1, 0.55, 0.8), LFore = v(0.5, 0.1, 0.8), Arms = v(1, 1, 0), Fists = v(1, 1, 0),
		RFoot = v(1.1, 0, -0.5), RSole = v(44, 10, 0), RKnee = v(0.8, 1.2, -0.9), LFoot = v(-0.9, 0, 0.1), LSole = v(40, 24, 0), LKnee = v(-1, 0.9, -0.8) },
	{ 1.13, RReach = v(1.06, 1.06, 0) },
	{ 1.16, LArm = turned(70, v(-0.85, 0.35, 0.3)), LFore = turned(70, v(-0.5, 0.2, -0.8)) },
	{ 1.25, Root = v(0, 3.2, 0.1), Hips = v(16, 18, 2), Chest = v(14, 30, 0), Head = v(12, 14, 4),
		RArm = turned(30, HELD.RArm), RFore = turned(30, HELD.RFore), RReach = v(1, 1, 0), LArm = turned(20, v(-0.8, 0.55, 0)), LFore = turned(20, v(0.35, -0.4, -0.85)),
		RFoot = v(0.8, 1, -0.5), LFoot = v(-0.5, 1.1, -0.7) },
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
		local share = (i / #jerks) ^ 1.3 - ((i - 1) / #jerks) ^ 1.3
		local after = math.max(age - jerk, 0)
		sunk += share * smooth(jerk - FOLD, jerk, age) * (1 + 0.25 * math.exp(-after / 0.03))
		local u = math.max(age - jerk + FOLD, 0) / FOLD
		shock += u * math.exp(1 - u)
	end
	return sunk, shock * (1 - smooth(LAUNCH - 0.03, LAUNCH, age))
end

local TRUNK = { Hips = true, Chest = true }
local LOWER = { Root = true, Hips = true, RFoot = true, RSole = true, RKnee = true, LFoot = true, LSole = true, LKnee = true }

-- True once it is over and the body does what it did before.
function KongGun.apply(age: number, pose: Poses.Pose): boolean
	if age >= OVER then
		return true
	end
	local enter = smooth(0, TUNING.Enter, age)
	local upper = enter * (1 - smooth(LENGTH, OVER, age))
	local lower = enter * (1 - smooth(LAND, OVER, age)) -- from the landing on, the legs belong to the bounce again
	local sunk, shock = rammed(age)
	pose.Air *= 1 - lower
	for name, track in TRACKS do
		local goal = read(track, age)
		if name == "RReach" and age < LAUNCH then
			goal = v(1, 1, 0):Lerp(SUNK, sunk)
		elseif name == "Root" then
			goal -= v(0, 0.12 * shock, 0)
		elseif name == "Chest" or name == "Head" then
			goal += v(5 * shock, 0, 0)
		end
		if TRUNK[name] then
			goal = attitude(goal)
		end
		pose[name] += (goal - pose[name]) * (if LOWER[name] then lower else upper)
	end
	Poses.tremble(pose, age, 1.2 * smooth(0.12, LAUNCH - 0.05, age) * (1 - smooth(LAUNCH - 0.02, LAUNCH + 0.02, age)))
	return false
end

return KongGun
