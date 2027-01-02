-- Pure parts of the client: the camera of the 9 seconds and the smoothing of the movement.    lune run tests/client_curves
local roblox = require("@lune/roblox")
local Mock = require("./client_mock")
local CFrame, Vector3 = Mock.CFrame, roblox.Vector3

local passed = 0
local function check(isTrue, what)
	if not isTrue then
		error("FAILED: " .. what, 2)
	end
	passed += 1
end

local none = { new = function() end }
local client = Mock.client({ Fx = none, Rig = none, AvatarPose = none })
local CameraRig, Motion = client.module("CameraRig"), client.module("Motion")

-- every value of the shot: finite, continuous, and out of the way at both ends
local MOST = { weight = 3, front = 1, height = 3, distance = 20, pitch = 20, roll = 5, fov = 220, tremor = 20 } -- per second
local last = CameraRig.shot(0)
for i = 1, 9 * 240 do
	local shot = CameraRig.shot(i / 240)
	for name, value in shot do
		check(value == value and math.abs(value) < 1e3, name .. " is finite")
		local speed = math.abs(value - last[name]) * 240
		check(speed <= MOST[name], `{name} jumps at {i / 240} s: {speed} per second`)
	end
	check(shot.weight >= 0 and shot.weight <= 1 and shot.tremor >= 0 and shot.tremor <= 1, "0..1")
	last = shot
end
for _, t in { -1, 0, 8.92, 9, 60 } do
	local shot = CameraRig.shot(t)
	check(shot.weight == 0 and math.abs(shot.fov) < 1e-9 and shot.tremor == 0, `the player's camera at {t} s`)
end

-- the whole path for cameras all around the character
local function angle(a, b)
	return math.deg(math.acos(math.clamp(a:Dot(b), -1, 1)))
end
local fastest, quickest, nearest = 0, 0, math.huge
local feet = CFrame.lookAt(Vector3.new(40, 44, -12), Vector3.new(47, 44, -5))
for yaw = -180, 179, 23 do
	for _, view in { { pitch = -12, zoom = 12.5 }, { pitch = -75, zoom = 20 }, { pitch = 10, zoom = 6 }, { pitch = -20, zoom = 0.5 }, { pitch = -25, zoom = 60 } } do
		local focus = feet.Position + Vector3.new(0, 4.5, 0)
		local facing = math.atan2(-feet.LookVector.X, -feet.LookVector.Z)
		local turned = CFrame.fromOrientation(math.rad(view.pitch), facing + math.rad(yaw), 0)
		local plain = CFrame.new(focus - turned.LookVector * view.zoom) * (turned - turned.Position)
		local side = if yaw >= 0 then 1 else -1
		local before = plain
		for i = 0, 9 * 120 do
			local shot = CameraRig.shot(i / 120)
			local frame = CameraRig.blend(plain, focus, feet, math.rad(yaw), side, shot, shot.weight)
			local moved, rotated = (frame.Position - before.Position).Magnitude * 120, angle(frame.LookVector, before.LookVector) * 120
			check(moved == moved and rotated == rotated, "no NaN on the path")
			if view.zoom == 12.5 then
				fastest, quickest = math.max(fastest, moved), math.max(quickest, rotated)
				nearest = math.min(nearest, (frame.Position - (feet.Position + Vector3.new(0, 4, 0))).Magnitude)
				check(frame.Position.Y > feet.Position.Y + 0.8, "above the ground")
			end
			check(moved < 200, `no jump: {moved} studs/s at {i / 120} s, yaw {yaw}, zoom {view.zoom}`)
			before = frame
		end
		check((before.Position - plain.Position).Magnitude < 1e-4 and angle(before.LookVector, plain.LookVector) < 0.05, "handed back at 9 s")
		-- a tiny weight is a tiny change: no step when the sequence begins or ends
		local shot = CameraRig.shot(0.5)
		local near = CameraRig.blend(plain, focus, feet, math.rad(yaw), side, shot, 1e-4)
		check((near.Position - plain.Position).Magnitude < 0.02, "starts from the player's camera")
	end
end
check(quickest < 170, `never spins too fast: {quickest}`)
print(`camera: fastest {fastest // 1} studs/s, {quickest // 1} deg/s, nearest {nearest * 10 // 1 / 10} studs`)
check(CameraRig.falloff(0) <= 0.45 and CameraRig.falloff(200) == 0, "weak shake for the others")

-- movement: same result at any frame rate, no overshoot, safe with bad values
local function run(rate)
	local filter = Motion.new()
	local out
	for _ = 1, rate // 2 do
		out = Motion.step(filter, Vector3.new(0, 0, -16), true, 1 / rate)
	end
	check(out.forward > 15 and out.forward <= 16 and out.speed == out.forward and out.grounded, "runs forward")
	for _ = 1, rate // 10 do
		out = Motion.step(filter, Vector3.new(0, 0, 0), true, 1 / rate)
	end
	return out.forward
end
check(math.abs(run(30) - run(144)) < 0.35, "independent of the frame rate")
local filter = Motion.new()
check(Motion.step(filter, Vector3.new(0 / 0, 0, 0), true, 1 / 60).speed == 0, "NaN is ignored")
local wild = Motion.step(filter, Vector3.new(1e6, 0, 0), true, 1 / 60)
check(wild.speed < 400, "a teleport is not a speed")
filter = Motion.new()
check(Motion.step(filter, Vector3.new(0, 0, -16), false, 1 / 60).grounded, "a small gap is still a run")
check(not Motion.step(filter, Vector3.new(0, 50, 0), true, 1 / 60).grounded, "a jump is seen at once")
check(Motion.step(filter, Vector3.new(3, 0, 0), true, 1 / 60).grounded, "landed")
for _ = 1, 20 do
	Motion.step(filter, Vector3.new(0, -40, 0), false, 1 / 60)
end
check(not filter.out.grounded and filter.out.vertical < -35, "falls")
print(`client_curves: {passed} checks ok`)
