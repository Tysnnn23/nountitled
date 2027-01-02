-- Checks of Kong Gun on the body:  lune run tests/kong_gun.luau      (FIGHTER_SKELETON = skeleton.json of the model)
-- First as pure poses over every movement, then on the real body (Rig.luau): its times, which arm, where its fist goes and how far with a wall
-- in front of him, and that nothing ever jumps, from whatever he was doing and whenever he is stopped.
local fs = require("@lune/fs")
local process = require("@lune/process")
local mock = require("../tools/preview/mock")
local CFrame, Vector3 = mock.CFrame, mock.Vector3
local source = (process.env.GAME_SRC or process.cwd:gsub("[/\\]$", "") .. "/src") .. "/ReplicatedStorage/Transformation"
local skeleton = process.env.FIGHTER_SKELETON or "/tmp/claude-0/s/791550625914/scratchpad/work/assets/skeleton.json"
local load = mock.load(source)
local KongGun, Poses, Config = load("Attacks/KongGun"), load("Poses"), load("Config")
local TUNING, PERIOD = Config.Attacks.KongGun, Config.Animation.IdlePeriod
local LAUNCH, AT, LENGTH = TUNING.Launch, TUNING.At, TUNING.Length
local OVER = LENGTH + TUNING.Settle

local failed = 0
local function check(name: string, ok: boolean, detail: string?)
	failed += if ok then 0 else 1
	print((if ok then "ok    " else "FAIL  ") .. name .. (if detail then "  (" .. detail .. ")" else ""))
end

local jerks = TUNING.Jerks
check("the times follow each other", jerks[1] > 0 and jerks[#jerks] < LAUNCH and TUNING.Enter < LAUNCH and LAUNCH < AT and AT < TUNING.Land and TUNING.Land < LENGTH)

local TURNING = { Hips = true, Chest = true, Head = true, RSole = true, LSole = true } -- their Y is a heading: 370 is 10
local LIMBS = { "RArm", "RFore", "LArm", "LFore", "RKnee", "LKnee" }
local function gap(name: string, a: Vector3, b: Vector3): number
	local d = a - b
	return (if TURNING[name] then d - Vector3.new(0, 360 * math.round(d.Y / 360), 0) else d).Magnitude
end
local function furthest(a, b): (number, string)
	local most, who = 0, ""
	for _, name in Poses.Names do
		local d = gap(name, a[name], b[name])
		if not (d <= most) then
			most, who = d, name
		end
	end
	return most, who
end

-- what the body can be doing when he attacks
local bases = {
	{ "stance", function(into) Poses.copy(Poses.Stance, into) end },
}
for i = 0, 7 do
	table.insert(bases, { "idle " .. i, function(into, t) Poses.idle(3 + i / 8 + t / PERIOD, into) end })
end
for i, flat in { Vector3.zero, Vector3.new(0, 0, -16), Vector3.new(14, 0, 4) } do
	table.insert(bases, { "jump " .. i, function(into, t) Poses.air(50 - 120 * t, t + 0.05, flat, into) end })
end

-- ------------------------------------------------------------------ pure poses
do
	local RATE = 480
	local MOST = { Hips = 4200, Chest = 5200, Head = 3600, RSole = 4200, LSole = 4200 } -- degrees per second; studs or shares for the others
	local worst, who, early = 0, "", true
	local wrong, jump, sunk, short = nil, nil, 0, 2
	local a, b = Poses.new(), Poses.new()
	for _, base in bases do
		for _, age in { 0, 1e-5, OVER - 1e-5, OVER, OVER + 3 } do
			base[2](a, 0); base[2](b, 0)
			early = early and KongGun.apply(age, b) == (age >= OVER)
			local d, name = furthest(a, b)
			if not (d <= worst) then
				worst, who = d, `{name}, {base[1]}, {age} s`
			end
		end
		for i = 0, math.ceil(OVER * RATE) do
			local age = i / RATE
			base[2](a, age)
			local right, left = math.min(a.RFoot.Y + a.Air.Y, 0), math.min(a.LFoot.Y + a.Air.Y, 0) -- below 0 only in a jump
			KongGun.apply(age, a)
			sunk = math.min(sunk, a.RFoot.Y + a.Air.Y - right, a.LFoot.Y + a.Air.Y - left)
			for _, name in Poses.Names do
				local x = a[name]
				if x ~= x or x.Magnitude > 1000 then
					wrong = `{name} at {age} s over {base[1]}`
				elseif i > 0 and gap(name, x, b[name]) * RATE > (MOST[name] or 120) then
					jump = jump or string.format("%s at %.3f s over %s: %.0f per second", name, age, base[1], gap(name, x, b[name]) * RATE)
				end
			end
			for _, name in LIMBS do
				short = math.min(short, a[name].Magnitude)
			end
			Poses.copy(a, b)
		end
	end
	check("starts from the pose that is there and ends on it", worst < 1e-3, string.format("largest difference %.6f %s", worst, who))
	check("says when it is over", early)
	check("no broken number", wrong == nil, wrong)
	check("nothing jumps", jump == nil, jump)
	check("no limb direction goes through zero", short > 0.25, string.format("shortest %.2f", short))
	check("no foot below the ground", sunk > -1e-4, string.format("lowest %.4f", sunk))

	local function reach(age: number): number
		Poses.copy(Poses.Stance, a)
		KongGun.apply(age, a)
		return (a.LReach.X + a.LReach.Y) / 2
	end
	local each, still = {}, 0
	for i, jerk in jerks do
		local before = reach(jerk - 0.04)
		table.insert(each, before - reach(jerk))
		still = math.max(still, if i == 1 then 1 - before else reach(jerks[i - 1]) - before)
	end
	check("the arm sinks in one clear jerk at each time of Config", math.min(table.unpack(each)) > 0.08 and reach(LAUNCH) < 0.35,
		string.format("%d jerks of %.2f to %.2f of its length, %.2f left", #each, math.min(table.unpack(each)), math.max(table.unpack(each)), reach(LAUNCH)))
	check("between two jerks it does not go on sinking", still < 0.02, string.format("%.3f", still))

	local other = 0
	for i = 0, math.ceil(OVER * RATE) do
		Poses.copy(Poses.Stance, a)
		KongGun.apply(i / RATE, a)
		other = math.max(other, (a.RReach - Poses.Stance.RReach).Magnitude)
	end
	Poses.copy(Poses.Stance, a)
	KongGun.apply(AT + 0.05, a)
	check("the left arm strikes, the right one keeps its length and points elsewhere", other < 1e-3 and -a.LArm.Unit.Z > 0.95 and -a.RArm.Unit.Z < 0.3, string.format("%.4f, %.2f, %.2f", other, -a.LArm.Unit.Z, -a.RArm.Unit.Z))

	-- a wall in front of him: pure too, and continuous in its distance
	local worst2, who2, same = 0, "", 0
	for _, age in { 0.05, 0.3, LAUNCH - 0.02, LAUNCH + 0.04, AT - 0.02, AT + 0.03, AT + 0.1, 0.95, TUNING.Land, LENGTH, LENGTH + 0.1 } do
		for i = 0, 400 do
			Poses.copy(Poses.Stance, a)
			KongGun.apply(age, a, i * 0.05)
			if i > 0 then
				local d, name = furthest(a, b)
				if d > worst2 then
					worst2, who2 = d, string.format("%s at %.2f s, %.2f studs away", name, age, i * 0.05)
				end
			end
			Poses.copy(a, b)
		end
		Poses.copy(Poses.Stance, a)
		KongGun.apply(age, a)
		same = math.max(same, (furthest(a, b)))
	end
	check("a wall a little nearer changes the pose a little", worst2 < 0.06, string.format("%.3f for 0.05 studs, %s", worst2, who2))
	check("a wall far away changes nothing", same < 1e-6)
end

if not fs.isFile(skeleton) then
	print("no skeleton.json: the checks on the real body are left out")
	print(if failed == 0 then "all good" else failed .. " failed")
	process.exit(if failed == 0 then 0 else 1)
end

-- ------------------------------------------------------------------ on the real body
local Rig = load("Rig")
local IDLE_TOP = 10.4 -- studs: top of the left elbow while he waits

type Start = { name: string, phase: number?, pace: number?, rise: number?, hit: number?, hitAge: number? }
-- A body that is already doing something: bouncing at this phase, running, in a jump, or in a basic hit.
local function build(start: Start)
	local character = mock.character(CFrame.new(0, 3, 0))
	local root = character.HumanoidRootPart
	local rig = Rig.new(mock.fighter(skeleton, {}), character)
	local pace, rise = start.pace or 0, start.rise
	local height = 0
	local motion = { speed = pace, forward = pace, right = 0, vertical = 0, grounded = true }
	local function step(dt: number)
		if rise then
			height += rise * dt
			rise -= 196 * dt
			if height <= 0 then
				height, rise = 0, nil
			end
		end
		motion.vertical, motion.grounded = rise or 0, rise == nil
		root.CFrame = CFrame.new(0, 3 + height, root.CFrame.Z - motion.forward * dt)
		rig:Transformed(dt, motion)
	end
	local jumps = rise
	rise = nil
	for _ = 1, math.round((2 + (start.phase or 0.5)) * PERIOD * 60) do
		step(1 / 60)
	end
	if jumps then
		rise = jumps
		for _ = 1, 8 do
			step(1 / 60)
		end
	end
	if start.hit then
		rig:Strike(start.hit, 0)
		for _ = 1, math.round((start.hitAge :: number) * 60) do
			step(1 / 60)
		end
	end
	return rig, step, function() -- he stops to attack
		motion.speed, motion.forward = 0, 0
	end
end

local starts: { Start } = {}
for i = 0, 7 do
	table.insert(starts, { name = "idle " .. i, phase = i / 8 })
end
for i = 0, 3 do
	table.insert(starts, { name = "run " .. i, phase = i / 4, pace = 16 })
end
for _, rise in { 50, 25, 5 } do
	table.insert(starts, { name = "jump " .. rise, rise = rise })
end
for hit, tuning in Config.Strike.Hits do
	for _, age in { 0.05, tuning.At, tuning.At + 0.1, tuning.Length } do
		table.insert(starts, { name = string.format("hit %d at %.2f s", hit, age), hit = hit, hitAge = age })
	end
end

-- Where the bones are, and where a point one stud beside each of them is: a turn on the spot counts too.
local function places(rig)
	local out = {}
	for name, c in rig.skin do
		if not (name:find("Volume") or name:find("Fist") or name:find("Sash") or name:find("Hat")) then -- they only follow
			out[name] = c * rig.rest[name]
			out[name .. " turned"] = c * (rig.rest[name] + Vector3.new(0.6, 0, 0.8))
		end
	end
	out.RightFist, out.LeftFist = rig.points.RightFist, rig.points.LeftFist
	return out
end
local function jump(before, after): (number, string)
	local most, who = 0, ""
	for name, p in after do
		local d = (p - before[name]).Magnitude
		if not (d <= most) then
			most, who = d, name
		end
	end
	return most, who
end
-- how far a point is from the surface of the trunk, an oval column; below 0: inside (the same as in tests/strikes.luau)
local function outside(rig, p: Vector3): number
	local q = rig.skin.UpperTorso:Inverse() * p
	if q.Y > 6.4 or q.Y < 2.4 then
		return 9
	end
	local x, z = q.X - 0.3, q.Z + 0.6
	local r = math.sqrt((x / 1.95) ^ 2 + (z / 1.2) ^ 2)
	return (r - 1) * math.sqrt(x * x + z * z) / math.max(r, 1e-3)
end
local FIST, HEAD = 0.85, 0.75 -- radius
local function clearance(rig): number
	local p = rig.points
	local right, left = FIST * rig.pose.Fists.X, FIST * rig.pose.Fists.Y
	return math.min(outside(rig, p.RightFist) - right, outside(rig, p.LeftFist) - left, (p.RightFist - p.Head).Magnitude - HEAD - right, (p.LeftFist - p.Head).Magnitude - HEAD - left)
end
-- as the player sees it: camera 12.5 studs behind, a little above; studs at the distance of the body
local EYE = Vector3.new(0, 8.4, 12.5)
local function seen(p: Vector3): Vector3
	local d = p - EYE
	local c, s = math.cos(math.rad(14)), math.sin(math.rad(14))
	local deep, high = -d.Z * c - d.Y * s, d.Y * c - d.Z * s
	return Vector3.new(d.X, high, 0) * (12.5 / deep)
end
local function bend(rig): number -- of the left elbow, in degrees
	local p = rig.points
	return math.deg(math.acos(math.clamp((p.LeftElbow - p.LeftShoulder).Unit:Dot((p.LeftFist - p.LeftElbow).Unit), -1, 1)))
end
-- Studs from his middle to the furthest point of the left fist, and of the whole body. The sizes were measured on the mesh: the fist goes 1.78 studs
-- ahead of the wrist, whatever its direction up to 40 degrees aside, and 0.83 ahead of its middle, as the right one; the head 0.95.
local KNUCKLES, ROUND, FACE = 1.78, 0.83, 0.95
local function front(rig): (number, number)
	local p, pose = rig.points, rig.pose
	local size, other = rig.grown.leftFist * pose.Fists.Y, rig.grown.rightFist * pose.Fists.X
	local wrist = p.LeftFist - (p.LeftFist - p.LeftElbow).Unit * (0.95 * size)
	local fist = KNUCKLES * size - wrist.Z
	return fist, math.max(fist, ROUND * other - p.RightFist.Z, FACE - p.Head.Z, -p.LeftElbow.Z, -p.RightElbow.Z)
end
local function ball(rig): number -- thickness of the left upper arm
	local skin, rest = rig.skin, rig.rest
	return (skin.LeftArmVolume1 * rest.LeftArmVolume1 - skin.LeftArmVolume2 * rest.LeftArmVolume2).Magnitude
end

-- ------------------------------------------------------------------ the blow against Config
do
	local RATE = 240
	local rig, step = build(starts[1])
	local UPPER, FORE = (rig.rest.LeftLowerArm - rig.rest.LeftUpperArm).Magnitude, (rig.rest.LeftHand - rig.rest.LeftLowerArm).Magnitude
	local normal, thin = UPPER + FORE, ball(rig)
	local first, last, furthest_, crooked, slope, most = nil, nil, 0, 0, 0, 0
	local aside, lowest, highest, nearest = 0, 9, 0, 99
	local root, fore, thick, loaded = 0, 9, 9, 9
	local inBox, wrong = true, 0
	local ballOut, arrow, blowOut, wristOut, headFirst, beside = 9, 0, 9, 9, 9, 9
	rig:Attack("KongGun", 0)
	for i = 1, math.round(OVER * RATE) do
		step(1 / RATE)
		local age = i / RATE
		local p, pose = rig.points, rig.pose
		local a, b = (p.LeftElbow - p.LeftShoulder).Magnitude, (p.LeftFist - p.LeftElbow).Magnitude
		local size = rig.grown.leftFist * pose.Fists.Y
		b -= 0.95 * size
		wrong = math.max(wrong, math.abs(a - UPPER * pose.LReach.X), if pose.LReach.Z == 0 then math.abs(b - FORE * pose.LReach.Y) else 0)
		local long, far = (a + b) / normal, front(rig)
		if far > TUNING.Gap - 0.5 then
			first, last = first or age, age
		end
		furthest_ = math.max(furthest_, far)
		if age < AT - 0.005 then
			most = math.max(most, if age > 0.3 then long else 0)
		end
		if age > LAUNCH - 0.02 and age < AT - 0.03 then
			loaded = math.min(loaded, ball(rig) / thin)
		end
		if age >= AT + 0.03 and age <= AT + 0.12 then
			local way = p.LeftFist - p.LeftShoulder
			nearest = math.min(nearest, far)
			crooked = math.max(crooked, bend(rig))
			slope = math.max(slope, math.deg(math.atan2(math.abs(way.Y), -way.Z)))
			aside, lowest, highest = math.max(aside, math.abs(p.LeftFist.X)), math.min(lowest, p.LeftFist.Y), math.max(highest, p.LeftFist.Y)
			root, fore, thick = math.max(root, a / UPPER), math.min(fore, b / FORE), math.min(thick, ball(rig) / thin)
			inBox = inBox and far > 4 and far < TUNING.Box.Z
			-- two discs: the end of the fist beyond the ball and beyond the head
			local fist, upper, head = seen(p.LeftFist), seen((p.LeftShoulder + p.LeftElbow) / 2), seen(p.Head)
			local r, at = ROUND * size * 12.5 / (12.5 - p.LeftFist.Z), 12.5 / (12.5 - p.LeftElbow.Z)
			blowOut = math.min(blowOut, (fist - upper).Magnitude + r - 1.7 * at, (fist - head).Magnitude + r - 1.1)
			wristOut = math.min(wristOut, (seen(p.LeftElbow:Lerp(p.LeftFist, 0.6)) - head).Magnitude - 1)
		end
		if age > 0.24 and age < LAUNCH then
			ballOut = math.min(ballOut, seen(p.LeftFist).Y - seen(p.Chest).Y, (seen(p.LeftFist) - seen(p.Chest)).Magnitude - 1.2)
		end
		if age > LAUNCH + 0.1 and age < AT then
			arrow = math.max(arrow, p.Head.Y)
			headFirst = math.min(headFirst, -(p.Head.Z - math.min(p.RightFoot.Z, p.LeftFoot.Z)))
		end
		if age > LAUNCH + 0.16 and age < AT - 0.02 then
			beside = math.min(beside, (p.LeftFist - p.LeftShoulder).Unit:Dot(-Vector3.zAxis))
		end
	end
	check("the arm stays short until the blow", most < 1, string.format("%.2f of its length at most", most))
	check("until then a ball, its front turned to the enemy in the flight", loaded > 1.8 and beside > 0.9, string.format("%.1f times as thick, %.0f degrees away from the front", loaded, math.deg(math.acos(beside))))
	check("then it is at its full length within 0.03 s", first ~= nil and first >= AT - 0.005 and first <= AT + 0.03, string.format("%.3f s after the blow", (first or 9) - AT))
	check("the front of the fist is at Gap, and stays there for 0.1 s", last - first >= 0.1 and last - AT <= 0.17 and nearest > TUNING.Gap - 0.5 and furthest_ < TUNING.Gap + 0.05,
		string.format("%.3f s, %.2f to %.2f studs from his middle", last - first, nearest, furthest_))
	check("the forearm takes the whole stretch, the upper arm stays a ball", root < 0.6 and fore > 1.9 and thick > 1.5, string.format("%.2f and %.2f times their lengths, %.1f times as thick", root, fore, thick))
	check("perfectly straight, nearly level", crooked < 0.5 and slope < 8, string.format("%.2f degrees of elbow, %.1f degrees", crooked, slope))
	check("the fist is on his axis, at the height of the chest of an enemy", aside < 1 and lowest > 3 and highest < 3.8, string.format("%.2f studs aside at most, %.2f to %.2f high", aside, lowest, highest))
	check("the fist is inside the box of the server", inBox)
	check("elbow and fist are where the lengths say", wrong < 2e-3, string.format("%.4f studs", wrong))
	check("seen from behind: the ball above the trunk, the fist and the wrist of the blow past the shoulder and the head", ballOut > 1 and blowOut > 0.7 and wristOut > 0, string.format("%.1f, %.1f and %.1f studs", ballOut, blowOut, wristOut))
	check("the flight is low, head first", arrow < 5 and headFirst > 5, string.format("head %.1f studs high at most, %.1f ahead of his feet", arrow, headFirst))
	step(1 / RATE)
	check("it ended by itself", rig.attack == "" and furthest(rig.pose, rig.calm) < 1e-3)
	rig:Destroy()

	local world = build(starts[1])
	world:Attack("KongGun", AT + 0.05)
	world:Transformed(1 / 60, { speed = 0, forward = 0, right = 0, vertical = 0, grounded = true })
	local a, b = world:Point("LeftShoulder").Position, world:Point("LeftFist").Position
	check("Point gives the same places in the world", math.abs((a - b).Magnitude - (world.points.LeftShoulder - world.points.LeftFist).Magnitude * world.size) < 1e-3)
	world:Destroy()
end

-- ------------------------------------------------------------------ a wall in front of him
do
	local RATE = 120
	local short, deep, where, body, bodyWhere, thicker = 0, 0, "", 0, "", 9
	local free = {}
	for _, room in { math.huge, 11.5, 9, 7, 5, 3 } do
		local rig, step = build(starts[1])
		rig.room = room
		for _ = 1, 20 do
			step(1 / RATE)
		end
		rig:Attack("KongGun", 0)
		for i = 1, math.round(LENGTH * RATE) do
			step(1 / RATE)
			local age = i / RATE
			local fist, all = front(rig)
			if age >= AT + 0.03 and age <= AT + 0.12 then
				short = math.max(short, math.min(room, TUNING.Gap) - fist)
				if room == math.huge then
					free[i] = ball(rig)
				elseif room <= 7 then
					thicker = math.min(thicker, ball(rig) / free[i])
				end
			end
			if age > TUNING.Enter and fist - room > deep then
				deep, where = fist - room, string.format(", %.2f s with %g studs", age, room)
			end
			if age > TUNING.Enter and all - room > body then
				body, bodyWhere = all - room, string.format(", %.2f s with %g studs", age, room)
			end
		end
		rig:Destroy()
	end
	check("the front of the fist is on a wall 11.5, 9, 7, 5 or 3 studs away", short < 0.5, string.format("%.2f studs before it at most", short))
	check("never further in, from the first moment to the last", deep < 0.05 and body < 0.05, string.format("fist %.2f%s; arms and head %.2f%s", deep, where, body, bodyWhere))
	check("the arm between the two is thicker", thicker > 1.15, string.format("%.2f times", thicker))

	-- the wall appears, goes away or comes nearer from one picture to the next
	local FPS, MOST = 60, 290
	local quick, quickWho = 0, ""
	for _, change in { { math.huge, 3 }, { 3, math.huge }, { 11.5, 5 }, { 7, 11.5 }, { 0, math.huge } } do
		for tick = 1, math.round(OVER * FPS), 3 do
			local rig, step = build(starts[1])
			rig.room = change[1]
			for _ = 1, 10 do
				step(1 / FPS)
			end
			rig:Attack("KongGun", 0)
			for _ = 1, tick do
				step(1 / FPS)
			end
			local before = places(rig)
			rig.room = change[2]
			step(1e-4)
			local d, name = jump(before, places(rig))
			if d > 0.03 then
				quick, quickWho = 9999, string.format("%.3f studs at once, %s at %.2f s", d, name, tick / FPS)
			end
			before = places(rig)
			for k = 1, 8 do
				step(1 / FPS)
				local now = places(rig)
				d, name = jump(before, now)
				if d * FPS > quick and math.abs((tick + k) / FPS - AT) > 0.06 then
					quick, quickWho = d * FPS, string.format("%s at %.2f s, %g to %g studs", name, (tick + k) / FPS, change[1], change[2])
				end
				before = now
			end
			rig:Destroy()
		end
	end
	check("no jump when the wall changes from one picture to the next", quick < MOST, string.format("fastest %.0f studs/s outside the blow, %s", quick, quickWho))
end

-- ------------------------------------------------------------------ 30, 60 and 144 pictures per second: continuous, and the same movement
do
	local MOST = { ["144"] = 260, ["60"] = 240, ["30"] = 230 } -- studs per second
	local shots = {}
	for _, fps in { 30, 60, 144 } do
		local rig, step = build(starts[1])
		local worst, who, when, calm, calmWho = 0, "", 0, 0, ""
		rig:Attack("KongGun", 0)
		local before = places(rig)
		for i = 1, math.round((OVER + 0.2) * fps) do
			step(1 / fps)
			local now = places(rig)
			local d, name = jump(before, now)
			if d * fps > worst then
				worst, who, when = d * fps, name, i / fps
			end
			if i / fps < AT - 0.06 or i / fps > AT + 0.06 then
				if d * fps > calm then
					calm, calmWho = d * fps, string.format("%s at %.2f s", name, i / fps)
				end
			end
			before = now
			if math.abs(i * 6 / fps - math.round(i * 6 / fps)) < 1e-6 then
				shots[math.round(i * 6 / fps)] = shots[math.round(i * 6 / fps)] or {}
				table.insert(shots[math.round(i * 6 / fps)], now)
			end
		end
		rig:Destroy()
		check(`{fps} pictures per second: nothing jumps`, worst < MOST[tostring(fps)] and calm < 200 and math.abs(when - AT) < 0.06,
			string.format("fastest %.0f studs/s, %s at %.3f s; outside the blow %.0f, %s", worst, who, when, calm, calmWho))
	end
	local apart, where = 0, ""
	for sixth, three in shots do
		for i = 2, #three do
			local d, name = jump(three[1], three[i])
			if d > apart and sixth / 6 < OVER then
				apart, where = d, string.format("%s at %.2f s", name, sixth / 6)
			end
		end
	end
	check("the same movement at every rate", apart < 0.9, string.format("%.2f studs, %s", apart, where))
end

-- ------------------------------------------------------------------ from whatever he was doing
do
	local began, beganWho, quick, quickWho = 0, "", 0, ""
	local clear, clearWho, low, lowWho, top, landings = 9, "", 9, "", 0, {}
	for _, start in starts do
		local rig, step, stop = build(start)
		local before = places(rig)
		stop()
		rig:Attack("KongGun", 0)
		step(1e-4)
		local d, name = jump(before, places(rig))
		if d > began then
			began, beganWho = d, `{name}, {start.name}`
		end
		local landed, touches = rig.landed, {}
		before = places(rig)
		for i = 1, math.round((OVER + 0.1) * 60) do
			step(1 / 60)
			local age, now = i / 60, places(rig)
			d, name = jump(before, now)
			if d * 60 > quick and math.abs(age - AT) > 0.06 then
				quick, quickWho = d * 60, string.format("%s at %.2f s, %s", name, age, start.name)
			end
			before = now
			if clearance(rig) < clear then
				clear, clearWho = clearance(rig), string.format("%.2f s, %s", age, start.name)
			end
			local foot = math.min(rig.points.RightFoot.Y, rig.points.LeftFoot.Y)
			if foot < low then
				low, lowWho = foot, string.format("%.2f s, %s", age, start.name)
			end
			if age > TUNING.Enter then
				top = math.max(top, rig.points.LeftElbow.Y, rig.points.RightFist.Y, rig.points.LeftFist.Y)
			end
			if rig.landed > landed then
				landed = rig.landed
				table.insert(touches, age)
			end
		end
		rig:Destroy()
		-- a bounce that was touching the ground when he attacked, or the end of a jump, may still be seen
		for i = #touches, 1, -1 do
			if touches[i] <= TUNING.Enter + 1 / 60 or start.rise and touches[i] < LAUNCH or touches[i] > LENGTH then
				table.remove(touches, i)
			end
		end
		if #touches ~= 1 or math.abs(touches[1] - TUNING.Land) > 1.5 / 60 then
			table.insert(landings, start.name .. ": " .. table.concat(touches, " "))
		end
	end
	local what = `{#starts} starts`
	check("no jump when it starts", began < 0.03, string.format("%s: %.4f studs, %s", what, began, beganWho))
	check("nor afterwards", quick < 290, string.format("fastest %.0f studs/s outside the blow, %s", quick, quickWho))
	check("one landing, at the time of Config", #landings == 0, table.concat(landings, "; "))
	check("no fist in the trunk or in the head", clear > 0, string.format("%.2f studs at %s", clear, clearWho))
	check("feet never under the ground", low > -0.01, string.format("lowest %.3f at %s", low, lowWho))
	check("no exaggerated height", top < IDLE_TOP + 0.6, string.format("%.1f studs; %.1f while he waits", top, IDLE_TOP))
end

-- ------------------------------------------------------------------ stopped at any moment, started late, replaced
do
	local began, beganWho, quick, quickWho, left, low, clear = 0, "", 0, "", 0, 9, 9
	for tick = 0, math.floor(OVER * 60), 2 do
		local start = starts[1 + tick % #starts]
		local rig, step, stop = build(start)
		stop()
		rig:Attack("KongGun", 0)
		for _ = 1, tick do
			step(1 / 60)
		end
		local before = places(rig)
		rig:StopAttack()
		step(1e-4)
		local d, name = jump(before, places(rig))
		if d > began then
			began, beganWho = d, string.format("%s, %.2f s", name, tick / 60)
		end
		before = places(rig)
		for _ = 1, 15 do
			step(1 / 60)
			local now = places(rig)
			d, name = jump(before, now)
			if d * 60 > quick then
				quick, quickWho = d * 60, string.format("%s, stopped at %.2f s", name, tick / 60)
			end
			before = now
			low = math.min(low, rig.points.RightFoot.Y, rig.points.LeftFoot.Y)
			clear = math.min(clear, clearance(rig))
		end
		left = math.max(left, if rig.attack == "" then (furthest(rig.pose, rig.calm)) else 99)
		rig:Destroy()
	end
	check("no jump when it is stopped, at any moment", began < 0.03, string.format("%.4f studs, %s", began, beganWho))
	check("nor while the body comes back", quick < 180, string.format("fastest %.0f studs/s, %s", quick, quickWho))
	check("no fist in the body and no foot in the ground meanwhile", low > -0.01 and clear > -0.35, string.format("fist %.2f, lowest foot %.3f", clear, low))
	check("a quarter of a second later nothing is left of it", left < 1e-3, string.format("%.4f", left))

	local began2, apart, apartWho = 0, 0, ""
	for _, late in { 0.05, 0.2, 0.45, 0.6, AT, 0.9 } do
		local one, stepOne = build(starts[1])
		one:Attack("KongGun", 0)
		local two, stepTwo = build(starts[1])
		for _ = 1, math.round(late * 60) do
			stepOne(1 / 60)
			stepTwo(1 / 60)
		end
		local before = places(two)
		two:Attack("KongGun", math.round(late * 60) / 60)
		stepTwo(1e-4)
		began2 = math.max(began2, (jump(before, places(two))))
		for _ = 1, 14 do
			stepOne(1 / 60)
			stepTwo(1 / 60)
		end
		local d, name = furthest(one.pose, two.pose)
		if d > apart and name ~= "Head" then
			apart, apartWho = d, string.format("%s, %.2f s late", name, late)
		end
		one:Destroy()
		two:Destroy()
	end
	check("a late start does not jump and catches up", began2 < 0.03 and apart < 3, string.format("%.4f studs; then %.2f apart, %s", began2, apart, apartWho))

	local rig, step = build(starts[1])
	rig:StopAttack()
	check("StopAttack without an attack does nothing", rig.strikeGapAge == math.huge)
	rig:Attack("Nothing", 0)
	check("an unknown attack is ignored", rig.attack == "" and rig.strikeGapAge == math.huge)
	rig:Attack("KongGun", OVER + 1)
	for _ = 1, 20 do
		step(1 / 60)
	end
	check("an attack that is already over leaves nothing", rig.attack == "" and furthest(rig.pose, rig.calm) < 1e-3)
	rig:Attack("KongGun", 0)
	for _ = 1, math.round(LENGTH * 60) do
		step(1 / 60)
	end
	local before = places(rig)
	rig:Strike(1, 0)
	step(1e-4)
	local d, name = jump(before, places(rig))
	check("a basic hit can follow it at once", rig.attack == "" and rig.strike == 1 and d < 0.03, string.format("%.4f studs, %s", d, name))
	rig:Attack("KongGun", 0)
	rig:Transformation(3, 1 / 60)
	check("nothing of it during the 9 seconds", rig.attack == "")
	rig:Attack("KongGun", 0)
	check("and no attack then", rig.attack == "")
	rig:Destroy()
	rig:Attack("KongGun", 0)
	rig:StopAttack()
	check("a body that is gone is left alone", rig.attack == "")
end

print(if failed == 0 then "all good" else failed .. " failed")
process.exit(if failed == 0 then 0 else 1)
