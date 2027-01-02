-- Plays the real effects with the real body outside Roblox and writes what is visible at some instants (see preview.sh).
--   lune run tools/preview_fx/dump.luau <out.json> <instants> [quality] [camera]
-- instants, in order: "3.5" = seconds since the start; "2:0.16" = 0.16 s after the start of hit 2 of the basic attack (an enemy stands in
-- front and takes the blow); "k0.3" = 0.3 s after the start of a Kong Gun against an enemy, "w0.8" against a wall, "a0.8" against nobody;
-- "k5:0.8", "w5:0.8" = the same when this enemy or this wall is so many studs from him at the start: he then flies less far, or not at all;
-- "r0.2" = 0.2 s after the revert.
-- camera: "player" follows CameraRig.luau from behind the shoulder (default), "left" the same from the other shoulder, or "x,y,z".
-- LOOK = "x,y,z": the place that a fixed camera looks at, from his feet (0,5,0).
-- RUN = studs per second forward once transformed. FPS = 60.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Body = require("../preview/mock")
local World = require("../../tests/fx_mock")
local Vector3, CFrame = roblox.Vector3, World.CFrame

local out, list, quality = process.args[1], process.args[2] or "1.1 3.5 6 8.3", tonumber(process.args[3]) or 3
local view = process.args[4] or "player"
local run, fps = tonumber(process.env.RUN or "0"), tonumber(process.env.FPS or "60")
local skeleton = process.env.FIGHTER_SKELETON or "/tmp/claude-0/s/791550625914/scratchpad/work/assets/skeleton.json"
local Rig = Body.load("src/ReplicatedStorage/Transformation")("Rig")
local model, info = Body.fighter(skeleton, { joints = true })
local avatar = Body.character(CFrame.new(0, 3, 0))
local rig = assert(Rig.new(model, avatar), table.concat(Body.warnings, "\n"))
local contour = rig.model:FindFirstChild("Ink_Limbs", true) -- the effects light it up in red
contour.Color, contour.Material = roblox.Color3.fromRGB(22, 13, 16), roblox.Enum.Material.SmoothPlastic

local wall = { z = -1000, half = 9, top = 14, color = roblox.Color3.fromRGB(168, 140, 118) } -- put in front of him by "w"
local world = World.world({ seed = tonumber(process.env.SEED or "5"), wall = wall })
if not process.env.BARE then
	world.import(false)
end
local fx = world.Fx.new({ character = world.character, root = world.root, rig = nil, isLocal = true, quality = quality })
local hits = world.Config.Strike.Hits

-- The player moves: both bodies, then the camera -----------------------------------------------------------------------------
local place = Vector3.zero
local function walk(step, speed)
	place += Vector3.new(0, 0, -step)
	world.root.CFrame = CFrame.new(place + Vector3.new(0, 3, 0))
	world.root._data.AssemblyLinearVelocity = Vector3.new(0, 0, -speed)
	avatar.HumanoidRootPart.CFrame = world.root.CFrame
end
local shared = { WaitForChild = function()
	return { Config = world.Config, Timeline = world.Timeline }
end }
local CameraRig = luau.load(fs.readFile("src/StarterPlayerScripts/TransformationClient/CameraRig.luau"), { debugName = "CameraRig", environment = {
	Vector3 = Vector3, CFrame = CFrame, Enum = roblox.Enum, script = { Parent = { World = {} } },
	require = function(module)
		return module
	end,
	game = { GetService = function(_, name)
		return if name == "ReplicatedStorage" then shared else {}
	end },
} })()
local fixed = {}
for n in string.gmatch(view, "[^,]+") do
	table.insert(fixed, tonumber(n))
end
local target = {}
for n in string.gmatch(process.env.LOOK or "0,5,0", "[^,]+") do
	table.insert(target, tonumber(n))
end
local kong, rules = nil, world.Config.Attacks.KongGun -- age of the Kong Gun
local function shoot(t)
	local camera = world.camera
	if #fixed == 3 then
		camera.CFrame, camera.FieldOfView = CFrame.lookAt(place + Vector3.new(fixed[1], fixed[2], fixed[3]), place + Vector3.new(target[1], target[2], target[3])), tonumber(process.env.FOV or "45")
		return
	end
	local focus = Vector3.new(0, 4.5 + world.Config.Look.CameraHeight * world.Timeline.smooth(6, 8.2, t), 0)
	local plain = CFrame.lookAt(Vector3.new(if view == "left" then -4 else 4, 8, 12), focus)
	if t > 9 then
		camera.CFrame, camera.FieldOfView = plain + place, 70
		if kong and kong < rules.Length then -- what it does for an attack, without walls
			local attack = { age = kong, launch = rules.Launch, look = rules.Camera }
			local pull, wide = CameraRig.strain(attack)
			camera.CFrame *= CFrame.new(Vector3.new(rules.Camera.Aside, rules.Camera.Up, 0) * CameraRig.aside(attack)) * CFrame.new(0, 0, pull)
			camera.FieldOfView += wide
		end
		return
	end
	local yaw = math.atan2(-plain.LookVector.X, -plain.LookVector.Z)
	local shot = CameraRig.shot(t, 0, math.pi)
	camera.CFrame = CameraRig.blend(plain, focus, CFrame.new(), (CameraRig.near(yaw)), shot, 1)
	camera.FieldOfView = 70 + shot.fov
end

-- The film --------------------------------------------------------------------------------------------------------------------
local frames = {}
local enemy, thrown = nil, nil
local function write(label, isSeen)
	local frame = world.dump()
	local clear = {}
	for _, part in rig.parts do
		clear[part.Name] = part.Transparency
	end
	frame.label, frame.bones, frame.clear, frame.seen, frame.at = label, Body.matrices(rig.model, info), clear, isSeen and rig.present, { 0, 0, 0 }
	frame.places = {}
	for _, name in if isSeen and rig.present then { "LeftShoulder", "LeftElbow", "LeftFist", "Head", "Chest" } else {} do
		local at = rig:Point(name).Position
		frame.places[name] = { at.X, at.Y, at.Z }
	end
	frame.edge = { contour.Color.R, contour.Color.G, contour.Color.B }
	if enemy then -- an avatar: legs, trunk, head
		if enemy == wall then
			table.insert(frame.parts, { name = "Brick", frame = { CFrame.new(place.X, wall.top / 2, wall.z - 1):GetComponents() }, size = { wall.half * 2, wall.top, 2 }, color = { wall.color.R, wall.color.G, wall.color.B }, alpha = 1 })
		end
		for _, box in if enemy == wall then {} else { { 2, 1, 0, 2, 2, 0.25, 0.3, 0.5 }, { 2, 3, 0, 4, 2, 0.75, 0.2, 0.2 }, { 1.2, 4.6, 0, 1.2, 1.2, 0.9, 0.72, 0.5 } } do
			table.insert(frame.parts, { name = "Enemy", frame = { CFrame.new(enemy + Vector3.new(0, box[2], 0)):GetComponents() }, size = { box[4], box[5], 1 }, color = { box[6], box[7], box[8] }, alpha = 1 })
		end
	end
	table.insert(frames, frame)
end
local dt, t, revert, hit, age = 1 / fps, 0, nil, 0, 0
local pace = rules.Dash -- studs per second, of the flight
local function tick()
	t += dt
	local hitting = hits[hit]
	local speed = if t < 9 then 0 elseif kong then (if kong >= rules.Launch and kong < rules.At then pace else 0) elseif hitting and age < world.Config.Strike.LungeTime then hitting.Lunge else run
	walk(speed * dt, speed)
	shoot(t)
	if t >= 1 and t - dt < 1 then
		fx:SetRig(rig)
	end
	if t < 9 then
		rig:Transformation(t, dt)
		fx:Transformation(t, dt)
	else
		rig.room = if enemy == wall then place.Z - wall.z else math.huge
		rig:Transformed(dt, { speed = speed, forward = speed, right = 0, vertical = 0, grounded = true })
		fx:Transformed(dt)
	end
	if hitting then
		if enemy and age < hitting.At and age + dt >= hitting.At then
			fx:Impact(enemy + Vector3.new(0, 3, 0), hit)
		end
		age += dt
	end
	if kong then
		if kong < rules.At and kong + dt >= rules.At then
			local ahead = Vector3.new(0, 0, -1)
			if enemy == wall then
				fx:AttackImpact("KongGun", Vector3.new(place.X, 4, wall.z), ahead, false)
			elseif enemy then
				fx:AttackImpact("KongGun", enemy + Vector3.new(0, 3, 1), ahead, true)
				thrown = ahead * rules.Throw + Vector3.new(0, rules.Lift, 0)
			end
		end
		if thrown then
			enemy += thrown * dt
			thrown -= Vector3.new(0, 196.2 * dt, 0)
			enemy = Vector3.new(enemy.X, math.max(enemy.Y, 0), enemy.Z)
		end
		kong += dt
	end
	world.step(dt)
end
for word in string.gmatch(list, "%S+") do
	local index, late = string.match(word, "^(%d):([%d.]+)$")
	local target, apart, when = string.match(word, "^([kwa])([%d.]-):?([%d.]+)$")
	local wanted = tonumber((string.gsub(word, "r", "")))
	if target then
		if not kong then
			while t < 12.4 do -- the cracks of the nine seconds are gone
				tick()
			end
			kong = 0
			rig:Attack("KongGun", 0)
			fx:Attack("KongGun", 0)
			local flight = rules.At - rules.Launch
			local far = tonumber(apart) or rules.Dash * flight + rules.Gap
			pace = math.clamp((far - rules.Gap) / flight, 0, rules.Dash) -- as Dash.luau
			if target == "k" then
				enemy = place + Vector3.new(0, 0, -far)
			elseif target == "w" then
				wall.z, enemy = place.Z - far, wall
			end
		end
		while kong < tonumber(when) do
			tick()
		end
	elseif index then
		if tonumber(index) ~= hit then
			while t < 10.2 or hit > 0 and age < hits[hit].Length do
				tick()
			end
			hit, age = tonumber(index), 0
			rig:Strike(hit, 0)
			fx:Strike(hit, 0)
			enemy = place + Vector3.new(0, 0, -hits[hit].Lunge * world.Config.Strike.LungeTime - 8)
		end
		while age < tonumber(late) do
			tick()
		end
	elseif string.sub(word, 1, 1) == "r" then
		if not revert then
			revert = 0
			fx:Revert(world.root.CFrame)
		end
		while revert < wanted do
			revert += dt
			shoot(9)
			world.step(dt)
			world.heartbeat(dt)
		end
	else
		while t < wanted do
			tick()
		end
	end
	write(word, not revert or revert < 0.2)
end
fs.writeFile(out, serde.encode("json", { frames = frames }))
