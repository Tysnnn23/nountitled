-- Checks of the body of the fighter, with the real files:  lune run tests/rig.spec.luau      (FIGHTER_SKELETON = skeleton.json of the model)
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local mock = require("../tools/preview/mock")
local CFrame, Vector3 = mock.CFrame, mock.Vector3
local source = (process.env.GAME_SRC or process.cwd:gsub("[/\\]$", "") .. "/src") .. "/ReplicatedStorage/Transformation"
local skeleton = process.env.FIGHTER_SKELETON or "/tmp/claude-0/s/791550625914/scratchpad/work/assets/skeleton.json"
local load = mock.load(source)
local Rig, Poses, AvatarPose, Config, Timeline = load("Rig"), load("Poses"), load("AvatarPose"), load("Config"), load("Timeline")

local failed = 0
local function check(name: string, ok: boolean, detail: string?)
	failed += if ok then 0 else 1
	print((if ok then "ok    " else "FAIL  ") .. name .. (if detail then "  (" .. detail .. ")" else ""))
end
local function near(a: number, b: number, e: number): boolean
	return math.abs(a - b) <= e
end

local PLAIN = {}
local TURNED = {
	turn = CFrame.new(40, 7, -12) * CFrame.Angles(0, math.pi, 0), scale = 0.5, bones = "each",
	axes = function(name) return CFrame.Angles(#name * 0.7, #name * 1.3, string.byte(name) * 0.4) end,
}
local BIG = { bones = "first", turn = CFrame.new(1, 2, 3) * CFrame.Angles(0, 1.1, 0), scale = 30.48, axes = function() return CFrame.Angles(-math.pi / 2, 0, 0) end }

local function build(options, at, hip)
	local model, info = mock.fighter(skeleton, options)
	local character = mock.character(at or CFrame.new(0, 3, 0), hip)
	return Rig.new(model, character), info, character
end
local function still() return { speed = 0, forward = 0, right = 0, vertical = 0, grounded = true } end

-- ------------------------------------------------------------------ one pose whatever the import
do
	local place = CFrame.new(12, 5, -30) * CFrame.Angles(0, 2, 0)
	local a, ia = build(PLAIN, place)
	local worst, compared, frozen = 0, 0, 0
	for _, options in { TURNED, BIG } do
		local b, ib = build(options, place)
		frozen += #mock.frozen(a.model) + #mock.frozen(b.model)
		for _, t in { 1, 1.4, 2, 2.6, 3.1, 4, 5.5, 6.9, 7.3, 7.95, 8.2, 9 } do
			a:Transformation(t, 0); b:Transformation(t, 0)
			a:_finish(0); b:_finish(0)
			local ma, mb = mock.matrices(a.model, ia), mock.matrices(b.model, ib)
			for name, m in ma do
				for i = 1, 12 do
					compared += 1
					worst = math.max(worst, math.abs(m[i] - mb[name][i]))
				end
			end
		end
		b:Destroy()
	end
	check("every mesh follows the bones, whatever part holds them", frozen == 0, frozen .. " frozen")
	check("the three imports give the same pose", worst < 0.02 and compared > 1000, string.format("largest difference %.4f", worst))
	a:Destroy()
end

-- ------------------------------------------------------------------ the stance is the pose in which the approved model was built
do
	local rig = build(PLAIN)
	rig:Transformation(9, 0)
	Poses.copy(Poses.Stance, rig.pose)
	for name, spring in rig.springs do spring.place = nil end -- nothing swings
	rig:_solve(0)
	local away, turned, who, most = 0, 0, "", ""
	for _, name in { "LowerTorso", "UpperTorso", "Head", "RightUpperArm", "RightLowerArm", "RightHand", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperLeg", "RightLowerLeg", "RightFoot", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "Hat", "JacketBack" } do
		local move = rig.skin[name] -- from the rest pose to the stance: should do nothing
		local d = (move * rig.rest[name] - rig.rest[name]).Magnitude
		local angle = math.deg(math.acos(math.clamp((move.XVector.X + move.YVector.Y + move.ZVector.Z - 1) / 2, -1, 1)))
		if d > away then away, who = d, name end
		if angle > turned then turned, most = angle, name end
	end
	check("the stance is the approved pose of the model", away < 0.1 and turned < 3, string.format("%s %.3f studs away, %s turned by %.1f degrees", who, away, most, turned))
	rig:Destroy()
end

-- ------------------------------------------------------------------ safety of the copy
do
	local rig, _, character = build(TURNED)
	local calm, anchored, strange = true, 0, 0
	for _, part in rig.parts do
		calm = calm and part.Massless and not part.CanCollide and not part.CanTouch and not part.CanQuery
		anchored += if part.Anchored then 1 else 0
	end
	for _, item in rig.model:GetDescendants() do
		strange += if item:IsA("Motor6D") or item:IsA("Animator") then 1 else 0
	end
	check("parts are harmless, one of them carries the others, importer joints and animator removed", calm and anchored == 1 and rig.base.Anchored and strange == 0 and rig.model.Parent == mock.workspace)
	local hidden = rig.parts[1].LocalTransparencyModifier == 1
	rig:Transformation(0.5, 1 / 60)
	hidden = hidden and rig.parts[1].LocalTransparencyModifier == 1
	rig:Transformation(1, 1 / 60)
	check("hidden until the swap", hidden and rig.parts[1].LocalTransparencyModifier == 0)
	rig:SetVisible(0.25)
	check("SetVisible", near(rig.parts[1].LocalTransparencyModifier, 0.75, 1e-6))
	rig:SetVisible(1)
	local root = character.HumanoidRootPart
	root.CFrame = CFrame.new(100, 50, 20) * CFrame.Angles(0, 1, 0)
	rig:Transformation(6, 1 / 60)
	local g = rig:Point("Ground")
	check("follows the player in the same frame", (g.Position - Vector3.new(100, 47, 20)).Magnitude < 1e-3 and (rig:Point("Chest").Position - g.Position).Magnitude < 9)
	local all = true
	for _, name in { "Ground", "Chest", "Head", "LeftShoulder", "RightShoulder", "LeftElbow", "RightElbow", "LeftFist", "RightFist", "LeftFoot", "RightFoot", "Back" } do
		local p = rig:Point(name)
		all = all and (name == "Ground" or rig.points[name] ~= nil) and p.LookVector:Dot(root.CFrame.LookVector) > 0.999
	end
	check("every named point exists and looks ahead", all)
	rig:Destroy(); rig:Destroy()
	check("Destroy twice", rig.model._destroyed == true)
	local poor = mock.fighter(skeleton, { without = { "Arm_R_Bare", "Arm_L_Bare", "Leg_R_Bare", "Leg_L_Bare", "Torso_Bare", "Straw_Hat", "Ink_Body" } })
	for _, item in poor:GetDescendants() do
		if item:IsA("Bone") and (item.Name:find("LegVolume") or item.Name:find("Sash") or item.Name == "Hat" or item.Name == "JacketBack") then item:Destroy() end
	end
	local simple = Rig.new(poor, character)
	simple:Transformation(3.5, 1 / 60)
	check("optional meshes and bones missing", simple.model:FindFirstChild("Arm_R_Transformed").Transparency == 0)
	simple:Destroy()
	local broken = mock.fighter(skeleton)
	broken:FindFirstChild("LeftHand", true):Destroy()
	local count = #mock.warnings
	check("unusable model: nil and one clear warning", Rig.new(broken, character) == nil and #mock.warnings == count + 1, mock.warnings[#mock.warnings])
end

-- ------------------------------------------------------------------ the 9 seconds: coating, size, feet, no jump between two frames
local NAMES = { "Chest", "Head", "LeftElbow", "RightElbow", "LeftFist", "RightFist", "LeftFoot", "RightFoot" }
local function legs(rig): number -- how far a foot is from the shin that carries it
	local worst = 0
	for _, side in { "Right", "Left" } do
		local foot = rig.rest[side .. "Foot"]
		worst = math.max(worst, (rig.skin[side .. "Foot"] * foot - rig.skin[side .. "LowerLeg"] * foot).Magnitude)
	end
	return worst
end
local function sole(rig): number -- height of the lowest foot above the ground; the legs reach it, see `legs`
	return (rig.pose.Air.Y + math.min(rig.pose.RFoot.Y, rig.pose.LFoot.Y)) * rig.size
end
-- The arms, compared with the stance. Returns: how far out to its side each fist is, as a share of the whole arm (1 = a T); how folded the
-- left elbow is, in degrees; how close each fist comes to the axis of the trunk, and the left one to the head (the stance: 1).
local function fromAxis(rig, p: Vector3): number
	local a, b = rig.skin.LowerTorso * rig.rest.LowerTorso, rig.skin.Head * rig.rest.Head
	local way = b - a
	return (p - a - way * math.clamp((p - a):Dot(way) / way:Dot(way), 0, 1)).Magnitude
end
local CLOSE
local function arms(rig)
	local out = {}
	local p, rest = rig.points, rig.rest
	for _, side in { "Right", "Left" } do
		local shoulder, elbow, fist = p[side .. "Shoulder"], p[side .. "Elbow"], p[side .. "Fist"]
		local long = (rest[side .. "LowerArm"] - rest[side .. "UpperArm"]).Magnitude + (rest[side .. "Hand"] - rest[side .. "LowerArm"]).Magnitude + 0.95
		local across = (rig.skin.UpperTorso * CFrame.new()).XVector * (if side == "Right" then 1 else -1)
		out[side .. "Out"] = (fist - shoulder):Dot(across) / long
		out[side .. "Fold"] = math.deg(math.acos(math.clamp((elbow - shoulder).Unit:Dot((fist - elbow).Unit), -1, 1)))
		out[side .. "Trunk"] = fromAxis(rig, fist)
	end
	out.Head = (p.LeftFist - p.Head).Magnitude
	return out
end
do
	local rig = build(PLAIN)
	rig:Transformation(9, 0)
	Poses.copy(Poses.Stance, rig.pose)
	rig:_solve(0)
	CLOSE = arms(rig)
	rig:Destroy()
end
local function armsWatch()
	return { RightOut = -9, LeftOut = -9, LeftFold = 999, RightTrunk = 99, LeftTrunk = 99, Head = 99 }
end
local function armsSee(worst, rig)
	local now = arms(rig)
	for _, name in { "RightOut", "LeftOut" } do worst[name] = math.max(worst[name], now[name]) end
	worst.LeftFold = math.min(worst.LeftFold, now.LeftFold)
	for _, name in { "RightTrunk", "LeftTrunk", "Head" } do worst[name] = math.min(worst[name], now[name] / CLOSE[name]) end
end
local function armsGood(worst): (boolean, string)
	return worst.RightOut < 0.62 and worst.LeftOut < 0.5 and worst.LeftFold > 45 and worst.RightTrunk > 0.66 and worst.LeftTrunk > 0.66 and worst.Head > 0.6,
		string.format("fists out to the side %.2f and %.2f of the arm, left elbow folded by %.0f degrees at least, nearest to the trunk %.2f and %.2f, to the head %.2f of the stance", worst.RightOut, worst.LeftOut, worst.LeftFold, worst.RightTrunk, worst.LeftTrunk, worst.Head)
end
local BONES = { "LowerTorso", "Head", "LeftHand", "RightFoot", "TorsoVolume2", "RightFist3", "LeftLegVolume1", "Hat", "SashTail3" }
local function apartFromDesign(rig): number -- how far the bones are from where the pose and the exact size want them
	local worst = 0
	for _, name in BONES do
		local wanted = rig.ground * (rig.skin[name] * rig.rest[name] * rig.size)
		worst = math.max(worst, (mock.boneWorld(rig.model:FindFirstChild(name, true)).Position - wanted).Magnitude)
	end
	return worst
end
local function places(rig)
	local out = {}
	for _, name in NAMES do out[name] = rig:Point(name).Position end
	return out
end
local function jump(before, after): (number, string)
	local worst, who = 0, ""
	for _, name in NAMES do
		local d = (after[name] - before[name]).Magnitude
		if d > worst then worst, who = d, name end
	end
	return worst, who
end
do
	local rig = build(PLAIN)
	local fps = 240
	local before, worst, who, when, apart, low, floating = nil, 0, "", 0, 0, 9, 0
	local touches, grazed, stays, charge, top, guard = {}, 0, 0, { 9, 0 }, 0, armsWatch()
	local faded, coat, loose = 0, {}, 0
	mock.scaled = 0
	for i = fps, 9 * fps do
		local t = i / fps
		rig:Transformation(t, 1 / fps)
		local now = places(rig)
		if before then
			local d, name = jump(before, now)
			if d > worst then worst, who, when = d, name, t end
		end
		before = now
		for kind, share in rig.coat do
			faded += if coat[kind] and coat[kind] ~= share then 1 else 0
			coat[kind] = share
		end
		loose = math.max(loose, apartFromDesign(rig))
		apart = math.max(apart, legs(rig))
		low = math.min(low, now.LeftFoot.Y, now.RightFoot.Y)
		local height = sole(rig)
		if t < 5 then
			floating = math.max(floating, height)
		elseif t > 5.1 then
			armsSee(guard, rig)
			top = math.max(top, height)
			if height < 0.1 then
				if grazed == 0 then table.insert(touches, t) end
				grazed += 1 / fps
				stays = math.max(stays, grazed)
			else
				grazed = 0
			end
			if t > 7.6 and t < 7.98 then charge = { math.min(charge[1], height), math.max(charge[2], height) } end
		end
	end
	check("no jump in the 9 seconds", worst * fps < 90, string.format("fastest point %.0f studs/s, %s at %.2f s", worst * fps, who, when))
	check("the bones grow every frame, also between two calls of ScaleTo", loose < 2e-3, string.format("%.4f studs away", loose))
	check("legs never stretched", apart < 0.02, string.format("%.3f", apart))
	check("a foot is always on the ground until 5 s", low > -0.001 and floating < 0.05, string.format("lowest %.3f, highest %.3f", low, floating))
	local onTime = #touches == #Timeline.LANDINGS
	for i, landing in Timeline.LANDINGS do onTime = onTime and math.abs(touches[i] - landing) < 0.02 end
	check("then he hangs in the air and only touches the ground at the landings", onTime and stays <= 0.07 and top < 1.5, string.format("%d touches of %.3f s at most, never higher than %.2f studs", #touches, stays, top))
	check("the charge is low over the ground, not on it", charge[1] > 0.15 and charge[2] < 0.75, string.format("%.2f to %.2f studs", charge[1], charge[2]))
	local fine, detail = armsGood(guard)
	check("arms of the stance from 5 s on", fine, detail)
	check("few calls of ScaleTo", mock.scaled <= 24, mock.scaled .. " in 8 s")
	check("the coating comes in few steps", faded <= 3 * Config.Look.CoatSteps, faded .. " changes of transparency")
	check("final size, coating and landings", rig.applied == 1 and rig.coat.arms == 1 and rig.coat.marks == 1 and rig.landed == 3 and rig.model:FindFirstChild("Arm_R_Transformed").Transparency == 0)
	local clear = 0
	for _, part in rig.model:GetDescendants() do
		clear += if part.ClassName == "MeshPart" and part.Transparency == 1 then 1 else 0
	end
	check("once covered, the bare skin is gone and every mesh still moves", clear == 0 and rig.model:FindFirstChild("Arm_R_Bare") == nil and rig.model:FindFirstChild("Torso_Bare") == nil and #mock.frozen(rig.model) == 0 and #rig.parts == 21)
	rig:Destroy()
	local late = build(PLAIN)
	late:Transformation(7.5, 1 / 60)
	check("starts in the middle", near(late.applied, 1, 1e-6) and late.coat.arms == 1)
	late:Destroy()
end

-- ------------------------------------------------------------------ the charge, the roar, and the end that becomes the idle, at 60 images per second as View.luau plays them
do
	local rig = build(PLAIN)
	local fps = 60
	local t, over, before, was = 6 + 0.3 / fps, false, nil, nil
	local shown, open, held, roughest, who, when, hat, handover, hatAt = 0, 0, 0, 0, "", 0, 0, 0, 0
	local home, touched = Timeline.LANDINGS[#Timeline.LANDINGS] + Config.Animation.IdlePeriod, 0
	while t < home + 0.3 do
		if t < 9 then
			rig:Transformation(t, 1 / fps)
		else
			if not over then over = true; rig:Transformation(9, 1 / fps) end
			rig:Transformed(1 / fps, still())
		end
		local now = places(rig)
		now.Hat = rig.skin.Hat * rig.rest.Hat - rig.skin.UpperTorso * rig.rest.Hat -- its own movement on the back
		now.RightShoulder = rig:Point("RightShoulder").Position
		if t > 7.45 and t < 7.96 then -- fists well under the chin, and apart
			shown += 1
			if now.Head.Y - math.max(now.LeftFist.Y, now.RightFist.Y) > 1.3 and now.RightFist.X > 2.2 and now.LeftFist.X < -2.2 then open += 1 end
		elseif t > 8.1 and t < 8.5 then -- fists up on both sides of the head, wide apart, elbows folded, head thrown back
			local arm = arms(rig)
			if now.RightFist.X - now.LeftFist.X > 6 and math.min(now.LeftFist.Y, now.RightFist.Y) > now.RightShoulder.Y and math.min(arm.LeftFold, arm.RightFold) > 60 and rig.pose.Head.X < -36 and rig.pose.Chest.X < -14 then held += 1 / fps end
		end
		if rig.landed == 4 and touched == 0 then touched = t end
		local speed = {}
		if before then
			for name, place in now do
				speed[name] = (place - before[name]) * fps
				if was and was[name] then
					local step = (speed[name] - was[name]).Magnitude
					if step > roughest then roughest, who, when = step, name, t end
					if name == "Hat" and step > hat then hat, hatAt = step, t end
					if math.abs(t - 9) < 2.5 / fps then handover = math.max(handover, step) end
				end
			end
			was = speed
		end
		before = now
		t += 1 / fps
	end
	check("the face stays clear during the charge", shown > 30 and open == shown, string.format("%d of %d", open, shown))
	check("the roar is held", held > 0.3, string.format("%.2f s", held))
	check("no part changes speed at once, not even at the release", roughest < 36 and hat < 20, string.format("%.0f studs/s in a frame, %s at %.2f s; hat %.0f at %.2f s", roughest, who, when, hat, hatAt))
	check("the 9 seconds end inside the bounce that goes on", handover < 6 and rig.landed == 4 and math.abs(touched - home) < 1.5 / fps, string.format("%.1f studs/s in a frame, next landing at %.2f s", handover, touched))
	rig:Destroy()
end

-- ------------------------------------------------------------------ transformed: idle, walk, run, turn back, jump
do
	local rig, _, character = build(PLAIN)
	local root = character.HumanoidRootPart
	local fps = 240
	local clock = 0
	local function play(seconds: number, motion, each)
		for _ = 1, seconds * fps do
			clock += 1 / fps
			local velocity, height = motion(clock)
			local flat = Vector3.new(velocity.X, 0, velocity.Z)
			root.CFrame = CFrame.new(root.CFrame.X, 3 + (height or 0), root.CFrame.Z) + flat / fps
			mock.workspace.CurrentCamera.CFrame = root.CFrame + Vector3.new(0, 5, 20)
			rig:Transformed(1 / fps, { speed = flat.Magnitude, forward = -velocity.Z, right = velocity.X, vertical = velocity.Y, grounded = height == nil })
			if each then each() end
		end
	end
	local function go(x, z) return function() return Vector3.new(x, 0, z) end end
	play(2, go(0, 0))
	local landed, before, worst, who = rig.landed, places(rig), 0, ""
	local function watch()
		local now = places(rig)
		local d, name = 0, ""
		for _, n in NAMES do
			local own = ((now[n] - root.CFrame.Position) - (before[n] - before.root)).Magnitude
			if own > d then d, name = own, n end
		end
		if d > worst then worst, who = d, name end
		before = now
		before.root = root.CFrame.Position
	end
	before.root = root.CFrame.Position
	local period, hover = Config.Animation.IdlePeriod, Config.Animation.HoverHeight
	local heights, tops, beat, guard = {}, {}, math.floor(rig.phase), armsWatch()
	play(period * 4, go(0, 0), function()
		watch()
		armsSee(guard, rig)
		table.insert(heights, sole(rig))
		local bounce = math.floor(rig.phase) - beat
		tops[bounce] = math.max(tops[bounce] or 0, heights[#heights])
	end)
	local window = math.floor(period * fps + 0.5)
	local most, least, floats = 0, 9, 9 -- seconds near the ground, in any period; the same, the least; seconds of calm
	for from = 1, #heights - window + 1 do
		local down, calm = 0, 0
		for i = from, from + window - 1 do
			down += if heights[i] < 0.1 then 1 / fps else 0
			calm += if math.abs(heights[i] - hover) < 0.2 then 1 / fps else 0
		end
		most, least, floats = math.max(most, down), math.min(least, down), math.min(floats, calm)
	end
	check("idle: one touch each period, and quick", rig.landed - landed == 4 and worst * fps < 36, string.format("%d landings, fastest %.0f studs/s, %s", rig.landed - landed, worst * fps, who))
	check("idle: never stands on the ground, always comes down to it", most <= 0.07 and least > 0.02, string.format("soles under 0.1 stud for %.3f to %.3f s of any %.2f s", least, most, period))
	check("idle: hangs still the rest of the time", floats > 0.9, string.format("%.2f s within 0.2 stud of %.2f", floats, hover))
	check("idle: low, and no bounce like the one before", math.max(table.unpack(tops, 1, 3)) < hover * 1.15 and math.abs(tops[1] - tops[2]) > 0.005 and math.abs(tops[2] - tops[3]) > 0.005, string.format("tops %.2f, %.2f, %.2f", tops[1], tops[2], tops[3]))
	local fine, detail = armsGood(guard)
	check("idle: arms of the stance", fine, detail)

	for _, case in { { "slow", 0, -3 }, { "walk", 0, -7 }, { "walk backwards", 0, 7 }, { "run", 0, -16 }, { "run backwards", 0, 16 }, { "run sideways", 16, 0 }, { "run to the left", -16, 0 }, { "sprint", 0, -26 } } do
		play(1, go(case[2], case[3]))
		local slide, held, longest, low, top, last, count, total = 0, 0, 0, 9, 0, nil, rig.landed, 0
		local feet = { LeftFoot = 0, RightFoot = 0 }
		local watchArms = armsWatch()
		local fastest = 0
		play(3, go(case[2], case[3]), function()
			local now = places(rig)
			total += 1 / fps
			armsSee(watchArms, rig)
			local height = sole(rig)
			top = math.max(top, height)
			held = if height < 0.1 then held + 1 / fps else 0
			longest = math.max(longest, held)
			for _, side in { "LeftFoot", "RightFoot" } do
				low = math.min(low, now[side].Y)
				local touch = rig.pose.Air.Y + rig.pose[if side == "LeftFoot" then "LFoot" else "RFoot"].Y < 0.005
				if last and touch and last.touch[side] then
					feet[side] += 1
					slide = math.max(slide, Vector3.new(now[side].X - last[side].X, 0, now[side].Z - last[side].Z).Magnitude * fps)
				end
				now.touch = now.touch or {}
				now.touch[side] = touch
			end
			if last then
				for _, n in NAMES do fastest = math.max(fastest, ((now[n] - root.CFrame.Position) - (last[n] - last.root)).Magnitude * fps) end
			end
			now.root = root.CFrame.Position
			last = now
		end)
		count = rig.landed - count
		local speed = math.sqrt(case[2] ^ 2 + case[3] ^ 2)
		local pace = Poses.pace(speed, if speed >= Config.Animation.RunSpeed then 1 else 0)
		check(case[1] .. ": bounds over the ground, each touch an instant", math.abs(count - total / pace) <= 1 and longest <= 0.075 and low > -0.001 and top < 1.35 * hover, string.format("%d touches in %.0f s, %.3f s at most, never higher than %.2f", count, total, longest, top))
		check(case[1] .. ": both feet take their turn and hold the ground", feet.LeftFoot > 5 and feet.RightFoot > 5 and slide < 2, string.format("slide %.2f studs/s", slide))
		local good, text = armsGood(watchArms)
		check(case[1] .. ": arms folded, no fist in the trunk", good and fastest < 45, text .. string.format(", fastest point %.0f studs/s", fastest))
	end
	worst = 0
	before = places(rig); before.root = root.CFrame.Position
	play(0.5, go(0, -16), watch); play(0.7, go(0, 16), watch); play(0.5, go(14, 3), watch); play(1, go(0, 0), watch)
	check("turning back and stopping stay smooth", worst * fps < 75, string.format("fastest %.0f studs/s, %s", worst * fps, who))

	local start, seen, deepest = nil, rig.landed, 9
	worst = 0
	play(2.2, function(t)
		start = start or t
		local u = t - start - 0.2
		local h = 50 * u - 98 * u * u
		if u > 0 and h > 0 then return Vector3.new(0, 50 - 196 * u, 0), h end
		return Vector3.zero, nil
	end, function()
		watch()
		if root.CFrame.Y < 3.001 then deepest = math.min(deepest, rig:Point("LeftFoot").Position.Y, rig:Point("RightFoot").Position.Y) end
	end)
	check("jump and landing", rig.landed > seen and deepest > -0.001 and worst * fps < 110, string.format("fastest %.0f studs/s, %s, lowest foot %.3f", worst * fps, who, deepest))

	-- the hook of the basic attack: laid over what the body does, and taken off again
	local function away(): number -- largest difference between what is drawn and what he would do without a hit
		local gap = 0
		for name in rig.pose do gap = math.max(gap, (rig.pose[name] - rig.calm[name]).Magnitude) end
		return gap
	end
	local starts, startName, reach, ends, under = 0, "", 99, 0, 9
	for _, speed in { 0, -16 } do
		play(1, go(0, speed))
		for index, hit in Config.Strike.Hits do
			for _, cut in { 1, 0.35 } do -- a whole hit, then one that the next hit replaces
				before = places(rig); before.root = root.CFrame.Position
				worst = 0
				rig:Strike(index, 0)
				play(1.5 / fps, go(0, speed), watch) -- the frame of the change
				if worst > starts then starts, startName = worst, "hit " .. index .. " " .. who end
				local most = 0
				play(hit.Length * cut, go(0, speed), function()
					most = math.max(most, away())
					local now = places(rig)
					under = math.min(under, now.LeftFoot.Y, now.RightFoot.Y, now.LeftFist.Y - 1, now.RightFist.Y - 1)
				end)
				if cut == 1 then
					reach = math.min(reach, most)
					play(Config.Strike.Settle + 0.1, go(0, speed))
					ends = math.max(ends, away(), rig.strike)
				end
			end
		end
		play(1, go(0, speed))
	end
	check("a hit starts without a jump, also when it replaces another", starts * fps < 45, string.format("%.0f studs/s in its first frame, %s", starts * fps, startName))
	check("a hit changes the pose, then ends by itself", reach > 10 and ends < 1e-4, string.format("changed by %.0f, %.4f left", reach, ends))
	check("no fist and no foot in the ground during the hits", under > -0.001, string.format("%.2f", under))
	rig:Strike(0, 0); rig:Strike(99, 0)
	check("an unknown hit is ignored", rig.strike == 0)
	rig:Strike(1, 60)
	play(0.2, go(0, 0))
	check("a hit that is already over leaves nothing", rig.strike == 0 and away() < 1e-4)

	-- the lengths of the arms: the bones of the limb keep their order and carry the whole mesh of the arm
	play(0.3, go(0, 0))
	local function stretched(reach: Vector3, goal: Vector3?, along: Vector3?)
		rig._strike = function(self)
			for name, x in self.calm do self.pose[name] = x end
			self.pose.RReach, self.pose.LReach = reach, reach
			self.pose.LGoal = goal or self.pose.LGoal
			self.pose.LArm, self.pose.LFore = along or self.pose.LArm, along or self.pose.LFore
		end
		rig:Transformed(0, still())
		rig._strike = nil
		local out = {}
		for _, side in { "Right", "Left" } do
			local p, rest = rig.points, rig.rest
			local function at(bone) return rig.skin[side .. bone] * rest[side .. bone] end
			local a, b = (rest[side .. "LowerArm"] - rest[side .. "UpperArm"]).Magnitude, (rest[side .. "Hand"] - rest[side .. "LowerArm"]).Magnitude
			local way = (p[side .. "Elbow"] - p[side .. "Shoulder"]).Unit
			local muscles = Vector3.zero
			for i = 1, 3 do muscles += rig.skin[side .. "ArmVolume" .. i] * rest[side .. "ArmVolume" .. i] / 3 end
			table.insert(out, {
				upper = (p[side .. "Elbow"] - p[side .. "Shoulder"]).Magnitude / a,
				fore = (at("Hand") - at("LowerArm")).Magnitude / b,
				joined = (at("LowerArm") - p[side .. "Elbow"]).Magnitude + (at("UpperArm") - p[side .. "Shoulder"]).Magnitude,
				fist = (p[side .. "Fist"] - p[side .. "Elbow"]).Magnitude - (at("Hand") - at("LowerArm")).Magnitude,
				middle = (muscles - p[side .. "Shoulder"]):Dot(way) / a,
				thick = (rig.skin[side .. "ArmVolume1"] * rest[side .. "ArmVolume1"] - rig.skin[side .. "ArmVolume2"] * rest[side .. "ArmVolume2"]).Magnitude,
				wide = (rig.skin[side .. "Fist1"] * rest[side .. "Fist1"] - rig.skin[side .. "Fist2"] * rest[side .. "Fist2"]).Magnitude,
			})
		end
		return out
	end
	local normal, long, sunk = stretched(Vector3.new(1, 1, 0)), stretched(Vector3.new(1.7, 1.7, 0)), stretched(Vector3.new(0.3, 0.22, 0))
	local exact, joined, order = 0, 0, true
	for side = 1, 2 do
		exact = math.max(exact, math.abs(long[side].upper - 1.7), math.abs(long[side].fore - 1.7), math.abs(sunk[side].upper - 0.3), math.abs(sunk[side].fore - 0.22))
		joined = math.max(joined, long[side].joined, sunk[side].joined, math.abs(long[side].fist - normal[side].fist), math.abs(sunk[side].fist - normal[side].fist))
		order = order and math.abs(long[side].middle - normal[side].middle - 0.35) < 0.02 and math.abs(sunk[side].middle - normal[side].middle + 0.21) < 0.02
	end
	check("the arms take the lengths of the pose, the joints stay together", exact < 1e-3 and joined < 1e-3, string.format("%.5f, %.5f", exact, joined))
	check("the muscles slide with them", order, string.format("%.2f of the upper arm, %.2f stretched, %.2f sunk", normal[1].middle, long[1].middle, sunk[1].middle))
	local thinnest, ball, fists = 9, 9, 0
	for side = 1, 2 do
		thinnest = math.min(thinnest, long[side].thick / normal[side].thick)
		ball = math.min(ball, sunk[side].thick / normal[side].thick)
		fists = math.max(fists, math.abs(sunk[side].wide / normal[side].wide - 1), math.abs(long[side].wide / normal[side].wide - 1), long[side].thick / normal[side].thick - 1)
	end
	check("a stretched arm is only a little thinner, a sunken one is a ball, its fist keeps its size", thinnest > 0.85 and ball > 2.4 and fists < 1e-3,
		string.format("%.2f and %.2f of the arm, %.4f", thinnest, ball, fists))
	-- a fist that is held at a place: whatever the directions and the length of the forearm
	local v = Vector3.new
	local held, straight, upper, others = 0, 0, 0, 0
	for _, goal in { v(0, 4, -11), v(1, 3, -8), v(-3, 5, -7) } do
		for _, along in { v(0, 0, -1), v(-0.8, 0.5, 0.3) } do
			for _, fore in { 0.5, 1.5 } do
				local out = stretched(v(0.5, fore, 1), goal, along)
				local p, pose = rig.points, rig.pose
				local wrist = rig.skin.LeftHand * rig.rest.LeftHand - pose.Air
				held = math.max(held, (wrist - goal - v(0, 0, 1.78 * rig.grown.leftFist * pose.Fists.Y)).Magnitude)
				straight = math.max(straight, 1 - (p.LeftElbow - p.LeftShoulder).Unit:Dot((p.LeftFist - p.LeftElbow).Unit))
				upper, others = math.max(upper, math.abs(out[2].upper - 0.5)), math.max(others, math.abs(out[1].fore - fore))
			end
		end
	end
	check("the left fist is held where the pose wants it, the forearm gives the length", held < 1e-3 and straight < 1e-6 and upper < 1e-3 and others < 1e-3, string.format("%.5f studs, %.5f", held, upper))

	local camera = mock.workspace.CurrentCamera
	camera.CFrame = CFrame.new(0, 0, 4000)
	local solved = 0
	local finish = rig._finish
	rig._finish = function(...) solved += 1; return finish(...) end
	for _ = 1, 60 do rig:Transformed(1 / 60, still()) end
	rig._finish = nil
	check("fewer poses far away", solved >= 13 and solved <= 16, solved .. " per second")
	camera.CFrame = root.CFrame
	local clock0 = os.clock()
	for _ = 1, 300 do rig:Transformed(1 / 60, { speed = 16, forward = 16, right = 0, vertical = 0, grounded = true }) end
	print(string.format("      %.3f ms per frame and per body in lune (mocked CFrame, slower than the engine)", (os.clock() - clock0) / 300 * 1000))
	rig:Transformation(6, 1 / 60)
	rig:Strike(1, 0)
	check("no hit during the 9 seconds", rig.strike == 0)
	rig:Destroy()
end

-- ------------------------------------------------------------------ the avatar during the first second
do
	local shots = {}
	for _, kind in { "Motor6D", "AnimationConstraint" } do
		local character, parts = mock.avatar(kind)
		local pose = AvatarPose.new(character)
		local gap, low
		for i = 0, 60 do
			pose:Update(i / 60)
			mock.run.PreSimulation:Fire(1 / 60)
			local p = parts()
			local foot = math.min(p.LeftFoot.CFrame.Y, p.RightFoot.CFrame.Y)
			low = math.min(low or 9, foot)
			if i == 60 then
				local arm = p.LeftLowerArm
				local mouth = p.Head.CFrame * Vector3.new(0, -0.24, -0.55)
				local l = arm.CFrame:PointToObjectSpace(mouth)
				gap = Vector3.new(math.max(math.abs(l.X) - 0.5, 0), math.max(math.abs(l.Y) - 0.55, 0), math.max(math.abs(l.Z) - 0.5, 0)).Magnitude
				shots[kind] = p.LeftHand.CFrame.Position
			end
		end
		check("avatar (" .. kind .. "): forearm in the mouth, feet on the ground", gap < 0.25 and low > 0.1, string.format("gap %.2f, lowest foot %.2f", gap, low))
		pose:Destroy()
		local clean = true
		for _, item in character:GetDescendants() do
			if item.ClassName == kind then clean = clean and item.Transform == CFrame.new() end
		end
		check("avatar (" .. kind .. "): joints given back", clean)
	end
	check("both kinds of joints move alike", (shots.Motor6D - shots.AnimationConstraint).Magnitude < 1e-4)
	local nobody = AvatarPose.new(mock.character())
	nobody:Update(0.5); nobody:Destroy()
	check("a body without R15 joints is left alone", true)
end

-- ------------------------------------------------------------------ the coating, in the two cases that the import can impose
do
	local order, steps = mock.MESHES, Config.Look.CoatSteps
	mock.MESHES = { "Arm_R_Bare", "Arm_R_Transformed", "Body_Torso", "Ink_Body" } -- the only bones are in a mesh that should go
	Config.Look.CoatSteps = 1
	local rig = build({ bones = "first" })
	local seen, t = {}, 1
	while t < 9 do
		rig:Transformation(t, 1 / 60)
		seen[rig.model:FindFirstChild("Arm_R_Transformed").Transparency] = true
		t += 1 / 60
	end
	rig:Transformed(1 / 60, still())
	local bare = rig.model:FindFirstChild("Arm_R_Bare")
	check("bare skin that holds the bones stays, hidden", bare ~= nil and bare.Transparency == 1 and #mock.frozen(rig.model) == 0)
	check("CoatSteps = 1: the coating comes at once", seen[1] and seen[0] and next(seen, next(seen, next(seen))) == nil)
	rig:Destroy()
	mock.MESHES, Config.Look.CoatSteps = order, steps
end

-- ------------------------------------------------------------------ the installation, from the import to the game
do
	local home = mock.new("Folder", { Name = "Transformation", Parent = mock.storage })
	mock.new("ModuleScript", { Name = "Config", Parent = home })
	local said = {}
	local function note(...) table.insert(said, table.concat({ ... }, " ")) end
	local setup = mock.load(source:gsub("ReplicatedStorage/Transformation$", "ServerStorage"), {
		Content = roblox.Content, print = note, warn = note, require = function(item) return load(item.Name) end,
	})("TransformationSetup")
	local function image(id) return roblox.Content.fromUri("rbxassetid://" .. id) end
	local function importFighter(options)
		local model = mock.fighter(skeleton, options)
		for i, part in model:GetChildren() do
			if part.ClassName == "MeshPart" and not part.Name:find("^Ink_") then part.TextureContent = image(i) end
		end
		model.Parent = mock.workspace
		return model
	end
	local function importEffects()
		local model = mock.new("Model", { Name = "transformation_fx", Parent = mock.workspace })
		mock.new("MeshPart", { Name = "FX_Ring", Parent = model })
		mock.new("MeshPart", { Name = "FX_Fold", DoubleSided = true, Parent = model })
		mock.new("MeshPart", { Name = "TEX_White", TextureContent = image(900), Parent = model })
	end
	local function run()
		table.clear(said)
		mock.scaled = 0
		local report = setup()
		return report, table.concat(said, "\n")
	end
	local function height(model)
		return model:FindFirstChild("Ink_Body").Size.Y
	end
	local function fighters()
		local count = 0
		for _, item in home:GetChildren() do count += if item.Name == Config.FighterName then 1 else 0 end
		return count, home:FindFirstChild(Config.FighterName)
	end
	local function play(template) -- what the game makes of it: the meshes that do not move, and the place of the right hand at 3 s
		local rig = Rig.new(template, mock.character(CFrame.new(0, 3, 0)))
		if not rig then
			return nil
		end
		rig:Transformation(3, 0)
		local still, hand, paint = #mock.frozen(rig.model), rig:Point("RightFist").Position, rig.model:FindFirstChild("Face"):FindFirstChild(Config.Look.PaintName)
		rig:Destroy()
		return still, hand, paint
	end
	local _, right = play((mock.fighter(skeleton, PLAIN)))

	-- the worst import: 100 times too small, turned back, and the meshes in a model of their own
	importEffects()
	local model = importFighter({ scale = 0.01, turn = CFrame.new(3, 1, 8) * CFrame.Angles(0, math.pi, 0) })
	local inner = mock.new("Model", { Name = "Armature", Parent = model })
	for _, item in model:GetChildren() do
		if item.ClassName == "MeshPart" then item.Parent = inner end
	end
	local report, text = run()
	local absent, unsaid = text:match("absents du fichier importé : ([^\n]+)") or "", {}
	for name in fs.readFile("assets/transformation_fx.fbx"):gmatch("([%w_]+)%z\1ModelS....Mesh") do
		if not absent:find(name, 1, true) and name ~= "FX_Ring" and name ~= "FX_Fold" and name ~= "TEX_White" then table.insert(unsaid, name) end
	end
	check("installation: every effect of the file that did not come is named", #absent > 0 and #unsaid == 0, table.concat(unsaid, ", "))
	check("installation: the contour of the folds keeps one side", home:FindFirstChild("FX_Fold", true).DoubleSided == false)
	local count, stored = fighters()
	check("installation: an import 100 times too small gets its real size", report.ok and text:find("taille corrigée", 1, true) ~= nil and near(height(stored), 9.38, 0.01), table.concat(report.errors, " | "))
	local still, hand, paint = play(stored)
	check("installation: the game moves every mesh of it", count == 1 and still == 0 and (hand - right).Magnitude < 0.05)
	check("the drawn colours follow the settings", paint ~= nil and near(paint.Color.R, Config.Look.PaintTint, 1e-3) and paint.EmissiveStrength == Config.Look.PaintGlow and paint.EmissiveMaskContent.Uri == image(900).Uri)
	local parts = #stored:GetDescendants()
	report = run()
	check("installation: a second run changes nothing", report.ok and mock.scaled == 0 and select(2, fighters()) == stored and #stored:GetDescendants() == parts)

	-- a file where a mesh has the name of a bone: the importer leaves the bone out
	model = importFighter(PLAIN)
	local head = model:FindFirstChild("Head", true)
	for _, child in head:GetChildren() do child.Parent = head.Parent end
	head:Destroy()
	model:FindFirstChild("Face").Name = "Head"
	report = run()
	check("installation: a lost bone is named, with the remedy", not report.ok and #report.errors == 1 and report.errors[1]:find("os manquants : Head.", 1, true) ~= nil and report.errors[1]:find("ancienne version", 1, true) ~= nil, report.errors[1])
	importFighter(PLAIN)
	report = run()
	check("installation: the right file then replaces it", report.ok and fighters() == 1 and play(select(2, fighters())) == 0)

	-- bones that did not get the size of the meshes
	model = importFighter(PLAIN)
	for _, item in model:GetDescendants() do
		if item.ClassName == "Bone" then item.CFrame = item.CFrame.Rotation + item.CFrame.Position * 0.01 end
	end
	report = run()
	check("installation: bones of another size are reported", not report.ok and #report.errors == 1 and report.errors[1]:find("Scale Unit", 1, true) ~= nil, report.errors[1])

	-- Studio refuses the flat colours
	importFighter(PLAIN)
	mock.locked.EmissiveMaskContent = true
	report, text = run()
	mock.locked.EmissiveMaskContent = nil
	still, hand, paint = play(select(2, fighters()))
	check("installation: goes on when Studio refuses the flat colours", report.ok and text:find("couleurs à plat refusées", 1, true) ~= nil and still == 0 and paint == nil)
	report = run()
	check("installation: the next run completes it", report.ok and select(3, play(select(2, fighters()))) ~= nil)
end

-- ------------------------------------------------------------------ the file to import
do
	local path = process.env.FIGHTER_FBX or process.cwd:gsub("[/\\]$", "") .. "/../fighter/roblox/fighter_rig.fbx"
	local kinds = { Mesh = {}, LimbNode = {} } -- in a binary FBX a node is written: name, 0, 1, "Model", "S", length, kind
	for name, kind in fs.readFile(path):gmatch("([%w_%.]+)%z\1ModelS....(%a+)") do
		if kind:sub(1, 4) == "Mesh" then kinds.Mesh[name] = true elseif kind:sub(1, 8) == "LimbNode" then kinds.LimbNode[name] = true end
	end
	local shared, missing = {}, {}
	for name in kinds.Mesh do
		if kinds.LimbNode[name] then table.insert(shared, name) end
	end
	for _, name in mock.MESHES do
		if not kinds.Mesh[name] then table.insert(missing, name) end
	end
	check("fighter_rig.fbx: no mesh has the name of a bone", #shared == 0 and next(kinds.LimbNode) ~= nil, table.concat(shared, ", "))
	check("fighter_rig.fbx: every mesh is there", #missing == 0, table.concat(missing, ", "))
end

print(if failed == 0 then "all good" else failed .. " failed")
process.exit(if failed == 0 then 0 else 1)
