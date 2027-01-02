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
local MOST = { turn = 2, weight = 3, angle = 110, height = 4, distance = 35, pitch = 170, roll = 20, fov = 220, tremor = 20 } -- per second
local HALF = math.pi -- the longest way round
local function speed(shot, before, name)
	return math.abs(shot[name] - before[name]) * 240
end
local last = CameraRig.shot(0, 0, HALF)
for i = 1, 11 * 240 do
	local t = i / 240
	local shot = CameraRig.shot(t, 0, HALF)
	for name, value in shot do
		check(value == value and math.abs(value) < 1e3, name .. " is finite")
		check(speed(shot, last, name) <= MOST[name], `{name} jumps at {t} s: {speed(shot, last, name)} per second`)
	end
	check(shot.turn >= 0 and shot.turn <= 1 and shot.weight >= 0 and shot.weight <= 1 and shot.tremor >= 0 and shot.tremor <= 1, "0..1")
	if t >= 0.75 and t <= 8 then
		check(shot.turn > 0.98 and shot.weight > 0.98, `the shot is in place at {t} s`)
	end
	if t >= 1 and t <= 8 then
		check(shot.angle >= 15 and shot.angle <= 40, `in front of him, on the side of his left arm: {shot.angle} at {t} s`)
	end
	if t >= 2 and t <= 7.95 then
		check(shot.pitch < 0 and speed(shot, last, "distance") < 5 and speed(shot, last, "angle") < 30, `from below, and slow, at {t} s`)
	end
	last = shot
end
check(CameraRig.shot(8.3, 0, HALF).distance > 12 and CameraRig.shot(8.6, 0, HALF).weight == 1, "wide for the shockwave")
for _, sweep in { 0, 1, HALF } do
	for _, t in { -1, 0, CameraRig.finish(sweep), 60 } do
		local shot = CameraRig.shot(t, 0, sweep)
		check(shot.turn == 0 and shot.weight == 0 and shot.fov == 0 and shot.tremor == 0, `the player's camera at {t} s`)
	end
end
check(CameraRig.finish(1) == 9.5 and CameraRig.finish(HALF) < 10.8, "back soon after the release")
check(CameraRig.shot(4, 4, HALF).turn == 0 and CameraRig.shot(4.8, 4, HALF).turn == 1, "a late start comes in gently too")

-- the whole path for cameras all around the character
local function angle(a, b)
	return math.deg(math.acos(math.clamp(a:Dot(b), -1, 1)))
end
local fastest, quickest, calmest, nearest = 0, 0, 0, math.huge
local feet = CFrame.lookAt(Vector3.new(40, 44, -12), Vector3.new(47, 44, -5))
for start = -180, 179, 23 do
	for _, view in { { pitch = -12, zoom = 12.5 }, { pitch = -75, zoom = 20 }, { pitch = 10, zoom = 6 }, { pitch = -20, zoom = 0.5 }, { pitch = -25, zoom = 60 } } do
		local focus = feet.Position + Vector3.new(0, 4.5, 0)
		local facing = math.atan2(-feet.LookVector.X, -feet.LookVector.Z)
		local turned = CFrame.fromOrientation(math.rad(view.pitch), facing + math.rad(start), 0)
		local plain = CFrame.new(focus - turned.LookVector * view.zoom) * (turned - turned.Position)
		local yaw, sweep = CameraRig.near(math.rad(start))
		check(sweep <= math.pi and math.abs(math.cos(yaw) - math.cos(math.rad(start))) < 1e-6, "the shortest way round, from the same place")
		local finish = CameraRig.finish(sweep)
		local before = plain
		for i = 0, 11 * 120 do
			local t = i / 120
			local shot = CameraRig.shot(t, 0, sweep)
			local frame = CameraRig.blend(plain, focus, feet, yaw, shot, 1)
			local moved, rotated = (frame.Position - before.Position).Magnitude * 120, angle(frame.LookVector, before.LookVector) * 120
			check(moved == moved and rotated == rotated, "no NaN on the path")
			if view.zoom == 12.5 then
				fastest, quickest = math.max(fastest, moved), math.max(quickest, rotated)
				calmest = if t > 8.6 then math.max(calmest, rotated) else calmest
				nearest = math.min(nearest, (frame.Position - (feet.Position + Vector3.new(0, 4, 0))).Magnitude)
				check(frame.Position.Y > feet.Position.Y + 0.8, "above the ground")
			end
			if t >= 0.75 and t <= 8 then
				local seen = feet:PointToObjectSpace(frame.Position)
				local aside = math.deg(math.atan2(-seen.X, -seen.Z))
				check(aside > 14 and aside < if t < 1 then 48 else 41, `sees his face from the left: {aside} degrees at {t} s`)
			end
			check(moved < 260, `no jump: {moved} studs/s at {t} s, yaw {start}, zoom {view.zoom}`)
			if t >= finish then
				check(frame == plain, "handed back")
			end
			before = frame
		end
		-- a tiny weight is a tiny change: no step when the sequence begins or ends
		local near = CameraRig.blend(plain, focus, feet, yaw, CameraRig.shot(0.5, 0, sweep), 1e-4)
		check((near.Position - plain.Position).Magnitude < 0.02, "starts from the player's camera")
	end
end
check(quickest < 290, `never spins too fast: {quickest}`)
check(calmest < 90, `goes back slowly: {calmest}`)
print(`camera: fastest {fastest // 1} studs/s, {quickest // 1} deg/s, {calmest // 1} on the way back, nearest {nearest * 10 // 1 / 10} studs`)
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
