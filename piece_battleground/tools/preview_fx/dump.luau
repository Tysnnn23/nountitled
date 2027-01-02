-- Plays the real effects with the real body outside Roblox and writes what is visible at some instants (see preview.sh).
--   lune run tools/preview_fx/dump.luau <out.json> <times, e.g. "1.1 3.5 8.2 r1 10"> [quality] [camera x,y,z]       r0.2 = 0.2 s after the revert
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Body = require("../preview/mock")
local World = require("../../tests/fx_mock")
local Vector3, CFrame = roblox.Vector3, roblox.CFrame

local out, list, quality = process.args[1], process.args[2] or "1.1 3.5 6 8.3", tonumber(process.args[3]) or 3
local eye = {}
for n in string.gmatch(process.args[4] or "-7,9,-27", "[^,]+") do
	table.insert(eye, tonumber(n))
end
local skeleton = process.env.FIGHTER_SKELETON or "/tmp/claude-0/s/791550625914/scratchpad/work/assets/skeleton.json"
local Rig = Body.load("src/ReplicatedStorage/Transformation")("Rig")
local model, info = Body.fighter(skeleton, { joints = true })
local avatar = Body.character(CFrame.new(0, 3, 0))
local rig = assert(Rig.new(model, avatar), table.concat(Body.warnings, "\n"))

local world = World.world({ seed = tonumber(process.env.SEED or "5") })
if not process.env.BARE then
	world.import(false)
end
world.camera.CFrame = CFrame.lookAt(Vector3.new(eye[1], eye[2], eye[3]), Vector3.new(0, 5, 0))
local fx = world.Fx.new({ character = world.character, root = world.root, rig = nil, isLocal = true, quality = quality })

local frames = {}
local function write(label)
	local frame = world.dump()
	local clear = {}
	for _, part in rig.parts do
		clear[part.Name] = part.Transparency
	end
	frame.label, frame.bones, frame.clear, frame.seen, frame.at = label, Body.matrices(rig.model, info), clear, rig.present, { 0, 0, 0 }
	table.insert(frames, frame)
end
local dt, t, revert = 1 / 60, 0, nil
for word in string.gmatch(list, "%S+") do
	local wanted = tonumber((string.gsub(word, "r", "")))
	if string.sub(word, 1, 1) == "r" then
		if not revert then
			revert = 0
			fx:Revert(CFrame.new(0, 3, 0))
		end
		while revert < wanted do
			revert += dt
			world.step(dt)
			world.heartbeat(dt)
		end
	else
		while t < wanted do
			t += dt
			if t >= 1 and t - dt < 1 then
				fx:SetRig(rig)
			end
			if t < 9 then
				rig:Transformation(t, dt)
				fx:Transformation(t, dt)
			else
				rig:Transformed(dt, { speed = 0, forward = 0, right = 0, vertical = 0, grounded = true })
				fx:Transformed(dt)
			end
			world.step(dt)
		end
	end
	write(word)
end
fs.writeFile(out, serde.encode("json", { frames = frames }))
