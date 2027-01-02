-- Plays the whole transformation outside Roblox as the local player sees it, and writes every frame (see film.sh).
--   lune run tools/preview_film/dump.luau <out.json> [fps] [from] [to]
-- The real Controller, View, CameraRig, Rig, AvatarPose and Fx run together, in their real order. Three mocks carry them:
-- the client (tests/client_mock), the body (tools/preview/mock) and the effects (tests/fx_mock).
-- Variables: YAW (the player's own camera around him, 0 = right behind), PITCH, ZOOM, QUALITY (1 to 3), SEED.
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Body = require("../preview/mock")
local Client = require("../../tests/client_mock")
local Effects = require("../../tests/fx_mock")

local out, fps = process.args[1], tonumber(process.args[2]) or 24
local from, to = tonumber(process.args[3]) or 0, tonumber(process.args[4]) or 11.5
local function setting(name: string, default: number): number
	return tonumber(process.env[name]) or default
end
local Vector3, CFrame = roblox.Vector3, Client.CFrame -- its lookAt is the one of Roblox, lune mirrors it
local FEET = 3 -- height of the root part
local GRAVITY = 196.2

-- The three worlds --------------------------------------------------------------------------------------------------------
local skeleton = process.env.FIGHTER_SKELETON or "/tmp/claude-0/s/791550625914/scratchpad/work/assets/skeleton.json"
local load = Body.load("src/ReplicatedStorage/Transformation")
local fighter, info = Body.fighter(skeleton, {})
local contour = fighter:FindFirstChild("Ink_Limbs") -- the effects light it up
contour.Color, contour.Material = roblox.Color3.fromRGB(22, 13, 16), roblox.Enum.Material.SmoothPlastic
local avatar, avatarParts = Body.avatar("Motor6D", CFrame.new(0, FEET, 0))
local world = Effects.world({ seed = setting("SEED", 5) })
world.import(false)
rawset(world.workspace.Terrain, "GetMaterialColor", function()
	return roblox.Color3.fromRGB(214, 196, 150) -- sand
end)

local client, body
local function look() -- the camera of this instant, for the effects
	world.camera.CFrame, world.camera.FieldOfView = client.camera.CFrame, client.camera.FieldOfView
end
client = Client.client({
	AvatarPose = { new = function()
		return load("AvatarPose").new(avatar)
	end },
	Rig = { new = function()
		body = assert(load("Rig").new(fighter, Body.character(CFrame.new(0, FEET, 0))), table.concat(Body.warnings, "\n"))
		return body
	end },
	Fx = { new = function(context)
		look()
		local fx = world.Fx.new({ character = world.character, root = world.root, rig = nil, isLocal = context.isLocal, quality = context.quality })
		local seen = {}
		for _, name in { "Transformation", "Transformed", "Revert", "SetRig", "Destroy" } do
			seen[name] = function(_, ...)
				look()
				return fx[name](fx, ...)
			end
		end
		return seen
	end },
})
local Config, Timeline = client.module("Config"), client.module("Timeline")
Config.Sound.TransformationId = 1 -- any: the real module then says when the sound starts
Client.make("Model", Config.FighterName, client.shared)
client.player:SetAttribute("VfxQ", setting("QUALITY", 3))
local character = client.character(client.player)
local root, humanoid = character.HumanoidRootPart, character.Humanoid
humanoid.CameraOffset = Vector3.zero

-- The default camera of Roblox: it looks 1.5 studs above the root part of an R15 body, plus CameraOffset.
local function ownCamera()
	local focus = root.Position + Vector3.new(0, 1.5, 0) + humanoid.CameraOffset
	local turned = CFrame.fromOrientation(math.rad(setting("PITCH", -15)), math.rad(setting("YAW", 25)), 0)
	client.focus = CFrame.new(focus)
	client.look = CFrame.new(focus - turned.LookVector * setting("ZOOM", 12.5)) * turned
end

-- Enemies: what the server does to them (locked, then thrown by the passing wave), as one stiff block ------------------------
local enemies = {}
for _, place in { { 14, 62 }, { 28, 12 } } do -- studs, degrees around the fighter (0 = in front of him, + = his left)
	local way = CFrame.Angles(0, math.rad(place[2]), 0).LookVector
	table.insert(enemies, { way = way, at = way * place[1] + Vector3.new(0, FEET, 0), speed = Vector3.zero, tilt = 0, distance = place[1], isThrown = false })
end
local function stepEnemy(enemy, t: number, dt: number)
	if not enemy.isThrown then
		if t <= Timeline.SHOCK or Timeline.shock(t) * Config.Aura.Radius < enemy.distance then
			return
		end
		enemy.isThrown = true
		enemy.speed = enemy.way * Config.Aura.Knockback + Vector3.new(0, Config.Aura.Lift, 0)
	end
	enemy.speed -= Vector3.new(0, GRAVITY * dt, 0)
	enemy.at += enemy.speed * dt
	enemy.tilt = math.min(enemy.tilt + Config.Ragdoll.Tumble * dt, math.pi / 2)
	local low = 0.5 + (FEET - 0.5) * math.cos(enemy.tilt)
	if enemy.at.Y < low then
		enemy.at = Vector3.new(enemy.at.X, low, enemy.at.Z)
		enemy.speed = Vector3.new(enemy.speed.X, 0, enemy.speed.Z) * math.exp(-4 * dt)
	end
end

-- Frames ------------------------------------------------------------------------------------------------------------------
local function rows(c, size) -- 12 numbers, 3 rows
	local p, x, y, z, s = c.Position, c.XVector, c.YVector, c.ZVector, size or Vector3.one
	return { x.X * s.X, y.X * s.Y, z.X * s.Z, p.X, x.Y * s.X, y.Y * s.Y, z.Y * s.Z, p.Y, x.Z * s.X, y.Z * s.Y, z.Z * s.Z, p.Z }
end
local function boxes()
	local all = {}
	for name, part in avatarParts() do
		all[name] = rows(part.CFrame, part.Size)
	end
	return all
end
local doll = boxes() -- standing at the origin, for the enemies
local frames = {}
local function write(t: number)
	local frame = world.dump()
	frame.label = string.format("%.2f", t)
	frame.camera, frame.fov = { client.camera.CFrame:GetComponents() }, client.camera.FieldOfView
	frame.bones, frame.clear, frame.seen, frame.at = {}, {}, false, { 0, 0, 0 }
	if body then
		frame.bones, frame.seen = Body.matrices(body.model, info), body.present
		for _, part in body.parts do
			frame.clear[part.Name] = part.Transparency
		end
		local ink = body.model:FindFirstChild("Ink_Limbs").Color
		frame.edge = { ink.R, ink.G, ink.B }
		local ground = body:Point("Ground").Position
		frame.at = { ground.X, ground.Y, ground.Z }
	end
	if character.UpperTorso.LocalTransparencyModifier < 1 then
		frame.boxes = boxes()
	end
	frame.enemies = {}
	for i, enemy in enemies do
		local turn = CFrame.fromAxisAngle(Vector3.yAxis:Cross(enemy.way), enemy.tilt) * CFrame.lookAt(Vector3.zero, -enemy.way)
		frame.enemies[i] = rows(CFrame.new(enemy.at) * turn * CFrame.new(0, -FEET, 0))
	end
	table.insert(frames, frame)
end

ownCamera()
client.module("Controller").start()
for _ = 1, 10 do
	client.frame(1 / 60)
end
local steps = math.ceil(60 / fps) -- the game runs at 60 frames per second or more, whatever the film shows
local dt = 1 / (fps * steps)
local start = client.now + dt
client.player:SetAttribute(Config.Attributes.Start, start)
client.player:SetAttribute(Config.Attributes.State, "Transforming")
local sound
for i = 0, (math.floor(to * fps + 0.5) - 1) * steps do
	local t = i * dt
	if t >= Timeline.DURATION then
		client.player:SetAttribute(Config.Attributes.State, "Transformed")
	end
	ownCamera()
	client.frame(dt)
	Body.run.PreSimulation:Fire(dt)
	world.step(dt)
	world.heartbeat(dt)
	for _, enemy in enemies do
		stepEnemy(enemy, t, dt)
	end
	local playing = root:FindFirstChild("TransformationSound")
	if playing and not sound then
		sound = t - playing.TimePosition
	end
	if i % steps == 0 and t >= from - 1e-6 then
		write(t)
	end
end
local warnings = table.concat({ table.concat(Body.warnings, "\n"), table.concat(world.warnings, "\n"), table.concat(client.warnings, "\n") }, "\n")
-- View.luau goes on without a part that broke: a film without its effects or its body would be a lie.
assert(process.env.ANYWAY or not string.find(warnings, "Erreur (", 1, true), warnings)
fs.writeFile(out, serde.encode("json", { fps = fps, sound = sound, doll = doll, frames = frames }))
print(`{#frames} frames, sound at {sound} s`, (warnings:gsub("^%s+", "")))
