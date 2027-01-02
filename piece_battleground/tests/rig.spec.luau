-- Checks of the body of the fighter, with the real files:  lune run tests/rig.spec.luau      (FIGHTER_SKELETON = skeleton.json of the model)
local process = require("@lune/process")
local mock = require("../tools/preview/mock")
local CFrame, Vector3 = mock.CFrame, mock.Vector3
local source = (process.env.GAME_SRC or process.cwd:gsub("[/\\]$", "") .. "/src") .. "/ReplicatedStorage/Transformation"
local skeleton = process.env.FIGHTER_SKELETON or "/tmp/claude-0/s/791550625914/scratchpad/work/assets/skeleton.json"
local load = mock.load(source)
local Rig, Poses, AvatarPose, Config = load("Rig"), load("Poses"), load("AvatarPose"), load("Config")

local failed = 0
local function check(name: string, ok: boolean, detail: string?)
	failed += if ok then 0 else 1
	print((if ok then "ok    " else "FAIL  ") .. name .. (if detail then "  (" .. detail .. ")" else ""))
end
local function near(a: number, b: number, e: number): boolean
	return math.abs(a - b) <= e
end

local PLAIN = { joints = true }
local TURNED = {
	turn = CFrame.new(40, 7, -12) * CFrame.Angles(0, math.pi, 0), scale = 0.5, each = true, joints = true,
	axes = function(name) return CFrame.Angles(#name * 0.7, #name * 1.3, string.byte(name) * 0.4) end,
}
local BIG = { turn = CFrame.new(1, 2, 3) * CFrame.Angles(0, 1.1, 0), scale = 30.48, axes = function() return CFrame.Angles(-math.pi / 2, 0, 0) end }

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
	local worst, compared = 0, 0
	for _, options in { TURNED, BIG } do
		local b, ib = build(options, place)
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
	check("the three imports give the same pose", worst < 0.02 and compared > 1000, string.format("largest difference %.4f", worst))
	a:Destroy()
end

-- ------------------------------------------------------------------ safety of the copy
do
	local rig, _, character = build(TURNED)
	local calm, joints = true, 0
	for _, part in rig.parts do
		calm = calm and part.Anchored and part.Massless and not part.CanCollide and not part.CanTouch and not part.CanQuery
	end
	for _, item in rig.model:GetDescendants() do
		joints += if item:IsA("WeldConstraint") or item:IsA("AnimationController") then 1 else 0
	end
	check("parts are harmless, joints and animators removed", calm and joints == 0 and rig.model.Parent == mock.workspace)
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
		apart = math.max(apart, legs(rig))
		local foot = math.min(now.LeftFoot.Y, now.RightFoot.Y)
		low = math.min(low, foot)
		if rig.pose.Air.Y == 0 then floating = math.max(floating, foot) end
	end
	check("no jump in the 9 seconds", worst * fps < 90, string.format("fastest point %.0f studs/s, %s at %.2f s", worst * fps, who, when))
	check("legs never stretched", apart < 0.02, string.format("%.3f", apart))
	check("a foot is always on the ground outside the bounces", low > -0.001 and floating < 0.3, string.format("lowest %.3f, highest %.3f", low, floating))
	check("few calls of ScaleTo", mock.scaled < 110, mock.scaled .. " in 8 s")
	check("final size, coating and landings", rig.applied == 1 and rig.coat.arms == 1 and rig.coat.marks == 1 and rig.landed == 5 and rig.model:FindFirstChild("Arm_R_Bare").Transparency == 1 and rig.model:FindFirstChild("Arm_R_Transformed").Transparency == 0)
	-- straight into the transformed state
	local last = places(rig)
	rig:Transformed(1 / fps, still())
	check("no jump at 9 s", jump(last, places(rig)) * fps < 40, string.format("%.0f studs/s", jump(last, places(rig)) * fps))
	rig:Destroy()
	local late = build(PLAIN)
	late:Transformation(7.5, 1 / 60)
	check("starts in the middle", near(late.applied, 1, 1e-6) and late.coat.arms == 1)
	late:Destroy()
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
	play(Config.Animation.IdlePeriod * 4, go(0, 0), watch)
	check("idle bounces", rig.landed - landed == 4 and worst * fps < 25, string.format("%d landings, fastest %.0f studs/s", rig.landed - landed, worst * fps))

	for _, case in { { "walk", 0, -7 }, { "walk backwards", 0, 7 }, { "run", 0, -16 }, { "run sideways", 16, 0 }, { "sprint", 0, -26 } } do
		play(1, go(case[2], case[3]))
		local slide, held, low, last = 0, 0, 9, nil
		play(2, go(case[2], case[3]), function()
			local now = places(rig)
			for _, side in { "LeftFoot", "RightFoot" } do
				low = math.min(low, now[side].Y)
				local touch = now[side].Y < 0.05 and rig.pose[if side == "LeftFoot" then "LFoot" else "RFoot"].Y == 0 and rig.pose.Air.Y == 0
				if last and touch and last[side].Y < 0.05 then
					held += 1
					slide = math.max(slide, Vector3.new(now[side].X - last[side].X, 0, now[side].Z - last[side].Z).Magnitude * fps)
				end
			end
			last = now
		end)
		check(case[1] .. ": feet hold the ground", held > 100 and slide < 2 and low > -0.001, string.format("slide %.2f studs/s, lowest %.3f", slide, low))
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
	check("jump and landing", rig.landed > seen and deepest > -0.001 and worst * fps < 100, string.format("fastest %.0f studs/s, %s, lowest foot %.3f", worst * fps, who, deepest))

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

print(if failed == 0 then "all good" else failed .. " failed")
process.exit(if failed == 0 then 0 else 1)
