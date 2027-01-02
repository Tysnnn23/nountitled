-- Checks of the body of the fighter, with the real files:  lune run tests/rig.spec.luau      (FIGHTER_SKELETON = skeleton.json of the model)
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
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
		local foot = math.min(now.LeftFoot.Y, now.RightFoot.Y)
		low = math.min(low, foot)
		if rig.pose.Air.Y == 0 then floating = math.max(floating, foot) end
	end
	check("no jump in the 9 seconds", worst * fps < 90, string.format("fastest point %.0f studs/s, %s at %.2f s", worst * fps, who, when))
	check("the bones grow every frame, also between two calls of ScaleTo", loose < 2e-3, string.format("%.4f studs away", loose))
	check("legs never stretched", apart < 0.02, string.format("%.3f", apart))
	check("a foot is always on the ground outside the bounces", low > -0.001 and floating < 0.3, string.format("lowest %.3f, highest %.3f", low, floating))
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
	local shown, open, held, roughest, who, when, hat, handover = 0, 0, 0, 0, "", 0, 0, 0
	while t < 9.5 do
		if t < 9 then
			rig:Transformation(t, 1 / fps)
		else
			if not over then over = true; rig:Transformation(9, 1 / fps) end
			rig:Transformed(1 / fps, still())
		end
		local now = places(rig)
		now.Hat = rig.skin.Hat * rig.rest.Hat
		if t > 7.45 and t < 7.96 then -- fists well under the chin, and apart
			shown += 1
			if now.Head.Y - math.max(now.LeftFist.Y, now.RightFist.Y) > 1.3 and now.RightFist.X > 2.2 and now.LeftFist.X < -2.2 then open += 1 end
		elseif t > 8.1 and t < 8.46 and now.RightFist.X - now.LeftFist.X > 8 and rig.pose.Head.X < -40 and rig.pose.Chest.X < -18 then
			held += 1 / fps
		end
		local speed = {}
		if before then
			for name, place in now do
				speed[name] = (place - before[name]) * fps
				if was and was[name] then
					local step = (speed[name] - was[name]).Magnitude
					if step > roughest then roughest, who, when = step, name, t end
					if name == "Hat" then hat = math.max(hat, step) end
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
	check("no part changes speed at once, not even at the release", roughest < 36 and hat < 20, string.format("%.0f studs/s in a frame, %s at %.2f s; hat %.0f", roughest, who, when, hat))
	check("the 9 seconds end inside the bounce that goes on", handover < 9 and rig.landed == 4, string.format("%.1f studs/s in a frame, %d landings", handover, rig.landed))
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
	local period = Config.Animation.IdlePeriod
	local tops, frames, high, beat = {}, 0, 0, math.floor(rig.phase)
	play(period * 4, go(0, 0), function()
		watch()
		frames += 1
		local bounce = math.floor(rig.phase) - beat
		local weight = rig.pose.Air.Y + rig.pose.Root.Y
		tops[bounce] = math.max(tops[bounce] or 0, weight)
		if weight > 3.55 then high += 1 end
	end)
	check("idle bounces", rig.landed - landed == 4 and worst * fps < 25, string.format("%d landings, fastest %.0f studs/s", rig.landed - landed, worst * fps))
	check("idle: never floats, no bounce like the one before", high / frames < 0.35 and math.abs(tops[1] - tops[2]) > 0.005 and math.abs(tops[2] - tops[3]) > 0.005, string.format("near the top %.2f s of %.2f", high / frames * period, period))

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
	check("jump and landing", rig.landed > seen and deepest > -0.001 and worst * fps < 110, string.format("fastest %.0f studs/s, %s, lowest foot %.3f", worst * fps, who, deepest))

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
