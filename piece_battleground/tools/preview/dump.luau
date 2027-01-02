-- Plays the real Rig.luau and Poses.luau outside Roblox and writes the place of every bone for each frame.
--   lune run tools/preview/dump.luau <scene> <out.json> [fps] [import]
-- scene:  transformation | avatar (0 to 1 s) | idle | walk | run | strafe | back | jump | strikes | strikes_run
--         kong_gun (from the idle) | kong_gun_run | kong_gun_hit, kong_gun_hit2 to 4 (after this hit of the basic attack) | kong_gun_stop (interrupted
--         at the blow) | kong_gun_wall11, 9, 7, 5, 3 (so many studs between his middle and a wall, without a dash: he starts against it)
--         stance (the model as it was built, then the pose Poses.Stance) | all        import: plain | turned (what the importer could do to the model)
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
local target: ((t: number) -> { [string]: { number } })? = nil -- somebody to hit: his boxes at this time of the scene
local function write(label: string, t: number?)
	local clear = {}
	for _, part in rig.parts do
		clear[part.Name] = part.Transparency
	end
	local g = rig:Point("Ground").Position
	table.insert(frames, { label = label, at = { g.X, g.Y, g.Z }, bones = mock.matrices(rig.model, info), clear = clear, seen = rig.present, landed = rig.landed, target = if target and t then target(t) else nil })
end

local dt = 1 / fps
local function box(c: CFrame, s: Vector3): { number } -- matrix of a cube of side 1 that becomes this part
	local p, x, y, z = c.Position, c.XVector, c.YVector, c.ZVector
	return { x.X * s.X, y.X * s.Y, z.X * s.Z, p.X, x.Y * s.X, y.Y * s.Y, z.Y * s.Z, p.Y, x.Z * s.X, y.Z * s.Y, z.Z * s.Z, p.Z }
end
-- the first second is played by the avatar: a body of simple boxes
local function avatar(stop: number)
	local player, parts = mock.avatar("Motor6D", root.CFrame)
	local pose = load("AvatarPose").new(player)
	for i = 0, math.floor(stop * fps + 0.5) - 1 do
		pose:Update(i * dt)
		mock.run.PreSimulation:Fire(dt)
		local boxes = {}
		for name, part in parts() do
			boxes[name] = box(part.CFrame, part.Size)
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
			write(string.format("%s %.2f", name, t), t)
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
-- Kong Gun, `before` seconds after the beginning. He stops, then springs, like the real player; at the end of the dash stands somebody
-- who is thrown by the blow.        speed: of the run that it interrupts; hit: it follows this basic hit; stop: interrupted at this age;
-- wall: studs to a wall, instead of the enemy and the dash
local function kongGun(name: string, before: number, speed: number, hit: number?, stop: number?, wall: number?)
	local tuning = Config.Attacks.KongGun
	local dash = if wall then 0 else tuning.Dash
	local stand, parts = mock.avatar("Motor6D", CFrame.new(0, 3, 0) * CFrame.Angles(0, math.pi, 0))
	parts()
	local from: number? = nil
	rig.room = wall or math.huge
	target = if wall then function()
		return { Wall = box(CFrame.new(root.CFrame.X, 5, root.CFrame.Z - wall - 0.1), Vector3.new(14, 10, 0.2)) }
	end else function(t: number)
		local u = if stop and stop < tuning.At then 0 else math.max(t - before - tuning.At, 0)
		local away = (from or root.CFrame.Z) - dash * (tuning.At - tuning.Launch) - tuning.Gap - tuning.Throw * u
		local place = CFrame.new(root.CFrame.X, 3 + math.max(tuning.Lift * u - 98 * u * u, 0), away) * CFrame.Angles(math.min(u * 12, 1.4), 0, 0) * CFrame.new(0, -3, 0)
		local boxes = {}
		for _, part in stand:GetChildren() do
			if part.ClassName == "MeshPart" then
				boxes[part.Name] = box(place * part.CFrame, part.Size)
			end
		end
		return boxes
	end
	local first, started, stopped, struck = #frames, false, false, false
	play(name, before + tuning.Length + tuning.Settle + 0.3, function(t)
		local age = t - before
		if hit and not struck and age >= -Config.Strike.Hits[hit].At - 0.1 then
			struck = true
			rig:Strike(hit, 0)
		end
		if not started and age >= -1e-6 then
			started = true
			rig:Attack("KongGun", age - dt) -- the frame adds its own dt
		end
		if stop and not stopped and age >= stop then
			stopped = true
			rig:StopAttack()
		end
		if age < 0 or stopped then
			return Vector3.new(0, 0, -speed)
		elseif age < tuning.Launch then
			local pace = speed * (1 - math.min(age / 0.18, 1))
			from = root.CFrame.Z - pace * dt
			return Vector3.new(0, 0, -pace)
		elseif age < tuning.At then
			return Vector3.new(0, 0, -dash)
		end
		return Vector3.zero
	end, 2 * PERIOD - 0.5)
	for i = first + 1, #frames do
		local age = (i - first) * dt - before
		if age >= 0 then
			frames[i].label = string.format("%s %+.3f", name, age)
		end
	end
	target = nil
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
	kong_gun = function() kongGun("kong_gun", 0.2, 0) end,
	kong_gun_run = function() kongGun("kong_gun_run", 0.2, 16) end,
	kong_gun_hit = function() kongGun("kong_gun_hit", 0.5, 0, 1) end,
	kong_gun_stop = function() kongGun("kong_gun_stop", 0.1, 0, nil, Config.Attacks.KongGun.At + 0.03) end,
	all = function()
		avatar(1)
		transformation(1, 9)
		play("idle", 3, function() return Vector3.zero end)
		play("walk", 2, function() return Vector3.new(0, 0, -7) end)
		play("run", 2, function() return Vector3.new(0, 0, -16) end)
		play("jump", 1.8, jump)
	end,
}
for hit = 2, 4 do
	local name = "kong_gun_hit" .. hit
	scenes[name] = function() kongGun(name, 0.5, 0, hit) end
end
for _, room in { 11, 9, 7, 5, 3 } do
	local name = "kong_gun_wall" .. room
	scenes[name] = function() kongGun(name, 0.2, 0, nil, nil, room) end
end
assert(scenes[scene], "unknown scene " .. scene)()
fs.writeFile(out, serde.encode("json", { fps = fps, scene = scene, frames = frames }))
print(#frames, "frames", out, if #mock.warnings > 0 then table.concat(mock.warnings, "\n") else "")
