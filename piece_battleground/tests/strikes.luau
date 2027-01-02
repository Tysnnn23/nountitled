-- Checks of the four hits of the basic attack:  lune run tests/strikes.luau      (FIGHTER_SKELETON = skeleton.json of the model)
-- First as pure poses over every movement, then on the real body (Rig.luau) for what depends on its proportions.
local fs = require("@lune/fs")
local process = require("@lune/process")
local mock = require("../tools/preview/mock")
local CFrame, Vector3 = mock.CFrame, mock.Vector3
local source = (process.env.GAME_SRC or process.cwd:gsub("[/\\]$", "") .. "/src") .. "/ReplicatedStorage/Transformation"
local skeleton = process.env.FIGHTER_SKELETON or "/tmp/claude-0/s/791550625914/scratchpad/work/assets/skeleton.json"
local load = mock.load(source)
local Strikes, Poses, Config = load("Strikes"), load("Poses"), load("Config")
local HITS, SETTLE = Config.Strike.Hits, Config.Strike.Settle

local failed = 0
local function check(name: string, ok: boolean, detail: string?)
	failed += if ok then 0 else 1
	print((if ok then "ok    " else "FAIL  ") .. name .. (if detail then "  (" .. detail .. ")" else ""))
end

local TURNING = { Hips = true, Chest = true, Head = true } -- their Y is a heading: 370 is 10
local LIMBS = { "RArm", "RFore", "LArm", "LFore", "RKnee", "LKnee" }
local function gap(name: string, a: Vector3, b: Vector3): number
	local d = a - b
	if TURNING[name] or name == "RSole" or name == "LSole" then
		d -= Vector3.new(0, 360 * math.round(d.Y / 360), 0)
	end
	return d.Magnitude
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

-- what the body can be doing when he hits
local bases = {
	{ "stance", function(into) Poses.copy(Poses.Stance, into) end },
}
for i = 0, 7 do
	table.insert(bases, { "idle " .. i, function(into, t) Poses.idle(3 + i / 8 + t / Config.Animation.IdlePeriod, into) end })
end
for i, flat in { Vector3.new(0, 0, 0), Vector3.new(0, 0, -16), Vector3.new(14, 0, 4) } do
	table.insert(bases, { "jump " .. i, function(into, t) Poses.air(50 - 120 * t, t + 0.05, flat, into) end })
end

-- ------------------------------------------------------------------ comes from the pose that is there, and goes back to it
do
	local worst, who, early, late = 0, "", true, true
	local a, b = Poses.new(), Poses.new()
	for index, hit in HITS do
		for _, base in bases do
			base[2](a, 0); base[2](b, 0)
			for _, age in { 0, 1e-5, hit.Length + SETTLE - 1e-5, hit.Length + SETTLE, hit.Length + SETTLE + 3 } do
				Poses.copy(a, b)
				local over = Strikes.apply(index, age, b)
				early = early and (over == (age >= hit.Length + SETTLE))
				local d, name = furthest(a, b)
				if not (d <= worst) then
					worst, who = d, `{name}, hit {index}, {base[1]}, {age} s`
				end
			end
			for age = 0, hit.Length, 0.01 do
				Poses.copy(a, b)
				late = late and not Strikes.apply(index, age, b)
			end
		end
	end
	check("starts from the pose that is there and ends on it", worst < 1e-3, string.format("largest difference %.6f %s", worst, who))
	check("says when it is over, never before the next hit may start", early and late)
	Poses.copy(Poses.Stance, b)
	check("a hit that does not exist changes nothing", Strikes.apply(0, 0.1, b) and Strikes.apply(#HITS + 1, 0.1, b) and furthest(b, Poses.Stance) == 0)
end

-- ------------------------------------------------------------------ every pose is sound, nothing jumps
do
	local RATE = 480
	local MOST = { Hips = 4200, Chest = 4200, Head = 3600, RSole = 4200, LSole = 4200 } -- degrees per second; studs or shares for the others
	local wrong, jump, sunk, short = nil, nil, 0, 2
	local a, b = Poses.new(), Poses.new()
	for index, hit in HITS do
		for _, base in bases do
			for i = 0, math.ceil((hit.Length + SETTLE) * RATE) do
				local age = i / RATE
				base[2](a, age)
				local right, left = math.min(a.RFoot.Y + a.Air.Y, 0), math.min(a.LFoot.Y + a.Air.Y, 0) -- below 0 only in a jump
				Strikes.apply(index, age, a)
				sunk = math.min(sunk, a.RFoot.Y + a.Air.Y - right, a.LFoot.Y + a.Air.Y - left)
				for _, name in Poses.Names do
					local x = a[name]
					if x ~= x or x.Magnitude > 1000 then
						wrong = `{name} of hit {index} at {age} s over {base[1]}`
					end
					if i > 0 and gap(name, x, b[name]) * RATE > (MOST[name] or 120) then
						jump = jump or string.format("%s of hit %d at %.3f s over %s: %.0f per second", name, index, age, base[1], gap(name, x, b[name]) * RATE)
					end
				end
				for _, name in LIMBS do
					short = math.min(short, a[name].Magnitude)
				end
				Poses.copy(a, b)
			end
		end
	end
	check("no broken number", wrong == nil, wrong)
	check("nothing jumps", jump == nil, jump)
	check("no limb direction goes through zero", short > 0.3, string.format("shortest %.2f", short))
	check("no foot below the ground", sunk > -1e-4, string.format("lowest %.4f", sunk))
end

-- ------------------------------------------------------------------ the twist left by a hit is the wind-up of the next one
do
	local a, b = Poses.new(), Poses.new()
	local worst = 0
	for index = 1, #HITS - 1 do
		Poses.copy(Poses.Stance, a); Poses.copy(Poses.Stance, b)
		Strikes.apply(index, HITS[index].Length, a)
		Strikes.apply(index + 1, 0.08, b)
		if index < #HITS - 1 then -- the last hit is already turning on
			worst = math.max(worst, gap("Chest", a.Chest, b.Chest))
		end
	end
	check("each hit winds up where the one before ends", worst < 16, string.format("%.0f degrees apart", worst))
end

-- ------------------------------------------------------------------ on the real body
if not fs.isFile(skeleton) then
	print("no skeleton.json: the checks on the real body are left out")
else
	local Rig = load("Rig")
	local RATE = 240
	-- a body that is already moving: `phase` of the bounce at which he hits, 0 to 1, standing in the air or running
	local function build(phase: number, pace: number)
		local character = mock.character(CFrame.new(0, 3, 0))
		local root, rig = character.HumanoidRootPart, nil
		rig = Rig.new(mock.fighter(skeleton, {}), character)
		local motion = { speed = pace, forward = pace, right = 0, vertical = 0, grounded = true }
		local function step(dt: number)
			root.CFrame += Vector3.new(0, 0, -pace * dt)
			rig:Transformed(dt, motion)
		end
		for _ = 1, math.round((2 + phase) * Config.Animation.IdlePeriod * 60) do
			step(1 / 60)
		end
		return rig, function() step(1 / RATE) end
	end

	-- how far a point is from the surface of the trunk, an oval column; below 0: inside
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
		local least = 9
		for _, side in { "Right", "Left" } do
			local fist, size = rig.points[side .. "Fist"], if side == "Right" then rig.pose.Fists.X else rig.pose.Fists.Y
			least = math.min(least, outside(rig, fist) - FIST * size, (fist - rig.points.Head).Magnitude - HEAD - FIST * size)
		end
		return least
	end
	-- the shortest way between two segments: how far the forearms are from each other
	local function between(a: Vector3, b: Vector3, c: Vector3, d: Vector3): number
		local least = math.huge
		for i = 0, 10 do
			local p, way = a:Lerp(b, i / 10), d - c
			least = math.min(least, (p - c - way * math.clamp((p - c):Dot(way) / way:Dot(way), 0, 1)).Magnitude)
		end
		return least
	end
	-- degrees from straight ahead, to the left
	local function heading(way: Vector3): number
		return math.deg(math.atan2(-way.X, -way.Z))
	end

	local ENTERED = 0.08 -- seconds after the start: the hit before it, or the stance, has melted away
	local ARRIVED, HELD = 0.05, 0.12 -- seconds after the blow: the arm has come to the other side, and is still there
	local WHEN = { { 0, 0 }, { 0.2, 0 }, { 0.4, 0 }, { 0.6, 0 }, { 0.8, 0 }, { 0.3, 16 } } -- the bounce shakes the arms: never twice the same hit
	local function bend(x: number): number
		return math.deg(math.acos(math.clamp(x, -1, 1)))
	end

	-- Plays the series up to hit `index` and measures this one, until the body is back in its stance.
	local function measure(index: number, phase: number, pace: number)
		local hit = HITS[index]
		local side = Config.Effects.StrikeFists and Config.Effects.StrikeFists[index] or (if index == 2 then "LeftFist" else "RightFist")
		local arm = side:gsub("Fist", "")
		local other = if arm == "Right" then "Left" else "Right"
		local across = if arm == "Right" then 1 else -1 -- the right arm ends on the left, the left one on the right
		local rig, step = build(phase, pace)
		for before = 1, index - 1 do
			rig:Strike(before, 0)
			for _ = 1, math.round(HITS[before].Length * RATE) do
				step()
			end
		end
		rig:Strike(index, 0)
		local last, path, out = rig.points[side], {}, { clear = 9, low = 9, quick = 0, longest = 0, knot = 9 }
		for i = 1, math.round((hit.Length + SETTLE) * RATE) do
			step()
			local p = rig.points
			local fist, shoulder, elbow = p[side], p[arm .. "Shoulder"], p[arm .. "Elbow"]
			local x = {
				fist = fist, speed = (fist - last).Magnitude * RATE,
				bend = bend((elbow - shoulder).Unit:Dot((fist - elbow).Unit)), -- 0: no bend left in the elbow
				reach = (fist - shoulder + rig.pose[arm:sub(1, 1) .. "Shoulder"]).Magnitude, -- from where the shoulder is without any stretch
				turn = across * heading(fist - shoulder), -- degrees from the front; above 0: on the side where the arm ends
				trunk = across * rig.pose.Chest.Y,
				-- as it is seen from behind: how far the fist is out of the trunk
				out = across * (p.Chest.X - fist.X) - 1.95 - FIST * (if arm == "Right" then rig.pose.Fists.X else rig.pose.Fists.Y),
				fists = (fist - p[other .. "Fist"]).Magnitude,
				apart = between(p.RightElbow, p.RightFist, p.LeftElbow, p.LeftFist),
			}
			path[i], last = x, fist
			if x.speed > out.quick then
				out.quick, out.when = x.speed, i
			end
			if i <= math.round(hit.Length * RATE) then
				out.longest = math.max(out.longest, x.reach)
				out.knot = if i >= ENTERED * RATE then math.min(out.knot, x.apart) else out.knot
			end
			out.clear = math.min(out.clear, clearance(rig))
			out.low = math.min(out.low, p.RightFoot.Y, p.LeftFoot.Y)
		end
		rig:Destroy()
		local at = math.round(hit.At * RATE)
		out.blow, out.end_ = path[at], path[at + math.round(ARRIVED * RATE)]
		out.held = table.move(path, at + math.round(ARRIVED * RATE), at + math.round(HELD * RATE), 1, {})
		out.before = (at - out.when) / RATE
		return out
	end

	local blows, ends = {}, {}
	for index, hit in HITS do
		local box = hit.Box
		local seen = {} -- name -> { smallest, largest } over all the ways to start
		local function note(name: string, x: number)
			local pair = seen[name] or { x, x }
			seen[name] = { math.min(pair[1], x), math.max(pair[2], x) }
		end
		for i, when in WHEN do
			local m = measure(index, when[1], when[2])
			if i == 1 then
				blows[index], ends[index] = m.blow.fist, m.end_.fist
			end
			note("x", m.blow.fist.X); note("z", -m.blow.fist.Z); note("blowBend", m.blow.bend); note("blowReach", m.blow.reach / m.longest)
			note("before", m.before); note("quick", m.quick); note("blowSpeed", m.blow.speed / m.quick); note("leads", m.blow.trunk - m.blow.turn)
			for _, x in m.held do
				note("bend", x.bend); note("reach", x.reach / m.longest); note("turn", x.turn); note("moves", (x.fist - m.end_.fist).Magnitude)
				note("out", x.out); note("fists", x.fists); note("apart", x.apart)
			end
			note("knot", m.knot); note("clear", m.clear); note("low", m.low)
		end
		local function least(name: string): number return seen[name][1] end
		local function most(name: string): number return seen[name][2] end
		local function say(what, ok, detail, ...) check(`hit {index}: {what}`, ok, string.format(detail, ...)) end
		say("at the blow the fist crosses right in front of him, inside the box", least("z") > 4 and most("z") < box.Z and math.max(-least("x"), most("x")) < 2, "x %.1f to %.1f, %.1f to %.1f studs ahead", least("x"), most("x"), least("z"), most("z"))
		say("the arm is nearly straight there", most("blowBend") < 20 and least("blowReach") > 0.75, "%.0f degrees of elbow at most, %.0f %% of its length", most("blowBend"), 100 * least("blowReach"))
		say("fastest at the blow or just before", least("before") >= 0 and most("before") <= 0.03 and least("blowSpeed") > 0.45, "%.0f studs/s, %.3f s before at most, then %.0f %% of it at the blow", most("quick"), most("before"), 100 * least("blowSpeed"))
		say("the trunk leads the arm", least("leads") > 10, "%.0f degrees ahead at the blow", least("leads"))
		say("0.05 s later the arm is at full length on the other side", most("bend") < 15 and least("reach") > 0.95 and least("turn") > 60 and most("turn") < 100, "%.0f degrees of elbow at most, %.0f to %.0f degrees from the front", most("bend"), least("turn"), most("turn"))
		say("it stays there, well outside the body seen from behind", most("moves") < 2.5 and least("out") > 1, "moves %.1f studs at most in %.2f s, fist %.1f studs out of the trunk", most("moves"), HELD - ARRIVED, least("out"))
		say("the other arm is drawn back, far from it", least("fists") > 6 and least("apart") > 3, "fists %.1f studs apart, forearms %.1f", least("fists"), least("apart"))
		say("the arms never make a knot", least("knot") > 2, "forearms never closer than %.1f studs", least("knot"))
		say("no fist in the trunk or in the head", least("clear") > -0.35, "%.2f studs", least("clear"))
		say("feet above the ground", least("low") > -0.01, "lowest %.2f", least("low"))
	end
	check("four different blows: across, down, rising, down with all his weight", math.abs(ends[1].Y - blows[1].Y) < 1 and ends[2].Y - blows[2].Y < -2 and ends[3].Y - blows[3].Y > 1 and ends[4].Y - blows[4].Y < -1,
		string.format("heights at the blow and at the end: %.1f %.1f, %.1f %.1f, %.1f %.1f, %.1f %.1f", blows[1].Y, ends[1].Y, blows[2].Y, ends[2].Y, blows[3].Y, ends[3].Y, blows[4].Y, ends[4].Y))
	check("the last one goes the furthest forward of the right fist", blows[4].Z < blows[1].Z and blows[4].Z < blows[3].Z)
end

print(if failed == 0 then "all good" else failed .. " failed")
process.exit(if failed == 0 then 0 else 1)
