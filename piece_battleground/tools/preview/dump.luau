-- Plays the real Rig.luau and Poses.luau outside Roblox and writes the place of every bone for each frame.
--   lune run tools/preview/dump.luau <scene> <out.json> [fps] [import]
-- scene:  transformation | avatar (0 to 1 s) | idle | walk | run | strafe | back | jump | strikes | strikes_run | stance (the model as it was built, then the pose Poses.Stance) | all        import: plain | turned (what the importer could do to the model)
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local process = require("@lune/process")
local mock = require("./mock")
local CFrame, Vector3 = mock.CFrame, mock.Vector3

local scene, out = process.args[1] or "transformation", process.args[2] or "dump.json"
local fps = tonumber(process.args[3]) or 30
local kind = process.args[4] or "plain"
local here = process.cwd:gsub("[/\\]$", "")
local source = (process.env.GAME_SRC or here .. "/src") .. "/ReplicatedStorage/Transformation"
local skeleton = process.env.FIGHTER_SKELETON or "/tmp/claude-0/s/791550625914/scratchpad/work/assets/skeleton.json"

local load = mock.load(source)
local Rig = load("Rig")
local Config = load("Config")
local PERIOD = Config.Animation.IdlePeriod
local imports = {
	plain = {},
	turned = {
		turn = CFrame.new(40, 7, -12) * CFrame.Angles(0, math.pi, 0), scale = 0.5, bones = "each",
		axes = function(name) return CFrame.Angles(#name * 0.7, #name * 1.3, string.byte(name) * 0.4) end,
	},
}
local model, info = mock.fighter(skeleton, imports[kind])
local character = mock.character(CFrame.new(0, 3, 0))
local root = character.HumanoidRootPart
local rig = Rig.new(model, character)
assert(rig, table.concat(mock.warnings, "\n"))
assert(#mock.frozen(rig.model) == 0, "meshes without bones: " .. table.concat(mock.frozen(rig.model), ", "))

local frames = {}
local function write(label: string)
	local clear = {}
	for _, part in rig.parts do
		clear[part.Name] = part.Transparency
	end
	local g = rig:Point("Ground").Position
	table.insert(frames, { label = label, at = { g.X, g.Y, g.Z }, bones = mock.matrices(rig.model, info), clear = clear, seen = rig.present, landed = rig.landed })
end

local dt = 1 / fps
-- the first second is played by the avatar: a body of simple boxes
local function avatar(stop: number)
	local player, parts = mock.avatar("Motor6D", root.CFrame)
	local pose = load("AvatarPose").new(player)
	for i = 0, math.floor(stop * fps + 0.5) - 1 do
		pose:Update(i * dt)
		mock.run.PreSimulation:Fire(dt)
		local boxes = {}
		for name, part in parts() do
			local c = part.CFrame
			local p, x, y, z, s = c.Position, c.XVector, c.YVector, c.ZVector, part.Size
			boxes[name] = { x.X * s.X, y.X * s.Y, z.X * s.Z, p.X, x.Y * s.X, y.Y * s.Y, z.Y * s.Z, p.Y, x.Z * s.X, y.Z * s.Y, z.Z * s.Z, p.Z }
		end
		table.insert(frames, { label = string.format("%.2f s", i * dt), at = { 0, 0, 0 }, bones = {}, clear = {}, seen = false, boxes = boxes, landed = 0 })
	end
	pose:Destroy()
end
local function transformation(from: number, to: number)
	for i = math.floor(from * fps + 0.5), math.floor(to * fps + 0.5) do
		rig:Transformation(i * dt, dt)
		write(string.format("%.2f s", i * dt))
	end
end
-- motion(t) -> velocity in the axes of the player, height above the ground, or nil for the ground
local function play(name: string, seconds: number, motion, skip: number?)
	for i = 1, math.floor((seconds + (skip or 0)) * fps + 0.5) do
		local t = i * dt - (skip or 0)
		local velocity, height = motion(t)
		local flat = Vector3.new(velocity.X, 0, velocity.Z)
		root.CFrame = CFrame.new(root.CFrame.X, 3 + (height or 0), root.CFrame.Z) + flat * dt
		rig:Transformed(dt, { speed = flat.Magnitude, forward = -velocity.Z, right = velocity.X, vertical = velocity.Y, grounded = height == nil })
		if t > 0 then
			write(string.format("%s %.2f", name, t))
		end
	end
end
local function jump(t: number)
	local v0, g, t0 = 50, 120, 0.25
	local u = t - t0
	local h = v0 * u - g * u * u / 2
	if u > 0 and h > 0 then
		return Vector3.new(0, v0 - g * u, 0), h
	end
	return Vector3.zero, nil
end
-- the four hits of the basic attack, one after the other, from `before` seconds on
local function combo(name: string, before: number, after: number, motion, skip: number?)
	local starts, t0 = {}, before
	for i, hit in Config.Strike.Hits do
		starts[i] = t0
		t0 += hit.Length
	end
	local started = 0
	local first = #frames
	play(name, t0 + after, function(t)
		if starts[started + 1] and t >= starts[started + 1] - 1e-6 then
			started += 1
			rig:Strike(started, t - starts[started] - dt) -- the frame adds its own dt
		end
		return motion(t)
	end, skip)
	for i = first + 1, #frames do -- "strikes 2 +0.17": second hit, 0.17 s after its start
		local t = (i - first) * dt
		for k = #starts, 1, -1 do
			if t >= starts[k] - 1e-6 and t < starts[k] + Config.Strike.Hits[k].Length then
				frames[i].label = string.format("%s %d +%.2f", name, k, t - starts[k])
				break
			end
		end
	end
end
local scenes = {
	stance = function()
		local Poses = load("Poses")
		rig:Transformation(9, 0)
		Poses.copy(Poses.Stance, rig.pose)
		rig:_solve(0)
		local posed = table.clone(rig.skin)
		for name in rig.skin do rig.skin[name] = CFrame.new() end
		rig:_apply()
		write("model as built")
		rig.skin = posed
		rig:_apply()
		write("stance")
	end,
	avatar = function() avatar(1) end,
	transformation = function() transformation(1, 9) end,
	idle = function() play("idle", 2 * PERIOD, function() return Vector3.zero end, 2 * PERIOD) end,
	walk = function() play("walk", 1, function() return Vector3.new(0, 0, -7) end, 1) end,
	run = function() play("run", 0.85, function() return Vector3.new(0, 0, -16) end, 1) end,
	strafe = function() play("strafe", 1, function() return Vector3.new(14, 0, -2) end, 1) end,
	back = function() play("back", 1, function() return Vector3.new(0, 0, 8) end, 1) end,
	jump = function() play("jump", 1.6, jump, 1) end,
	strikes = function() combo("strikes", 0.6, 1.2, function() return Vector3.zero end, 2 * PERIOD) end,
	strikes_run = function() combo("strikes_run", 0.4, 0.8, function() return Vector3.new(0, 0, -16) end, 1) end,
	all = function()
		avatar(1)
		transformation(1, 9)
		play("idle", 3, function() return Vector3.zero end)
		play("walk", 2, function() return Vector3.new(0, 0, -7) end)
		play("run", 2, function() return Vector3.new(0, 0, -16) end)
		play("jump", 1.8, jump)
	end,
}
assert(scenes[scene], "unknown scene " .. scene)()
fs.writeFile(out, serde.encode("json", { fps = fps, scene = scene, frames = frames }))
print(#frames, "frames", out, if #mock.warnings > 0 then table.concat(mock.warnings, "\n") else "")
