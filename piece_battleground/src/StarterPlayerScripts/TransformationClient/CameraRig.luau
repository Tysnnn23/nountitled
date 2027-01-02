--!strict
-- The camera of the 9 seconds. The player's own camera keeps running underneath, always in its normal mode: each frame
-- its frame is put back before the camera scripts run (Undo), then bent towards the shot of the moment (Update). When
-- the weight is 0 what is shown IS the player's camera, so there is nothing to restore and no way to stay stuck.
-- The player attribute "CameraEffects" = false, the reduced motion setting or a headset turn the shots and shakes off.
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local Timeline = require(ReplicatedStorage:WaitForChild("Transformation").Timeline)
local World = require(script.Parent.World)

local CameraRig = {}
CameraRig.__index = CameraRig

-- weight: 0 = player's camera, 1 = shot. front: 0 = side of the player's camera, 1 = facing the fighter.
-- height: aimed point, from the feet. pitch: degrees, + seen from above. fov: added to the player's. tremor: 0..1.
export type Shot = {
	weight: number,
	front: number,
	height: number,
	distance: number,
	pitch: number,
	roll: number,
	fov: number,
	tremor: number,
}
export type Scene = { root: BasePart, humanoid: Humanoid, t: number }
type Lift = { humanoid: Humanoid, base: Vector3, level: number }
type Fields = {
	player: Player,
	camera: Camera?, -- the one bent during this frame
	plain: CFrame,
	plainFov: number,
	scene: Scene?, -- kept a moment after the end, while the shot fades
	feet: CFrame,
	presence: number, -- 0..1: how much of the sequence is allowed in, for late starts and cancels
	side: number,
	yaw: number, -- of the player's camera around the character, without jumps
	squeeze: number, -- studs taken off the distance because of a wall
	kick: number,
	kickAge: number,
	clock: number,
	distance: number,
	lift: Lift?,
}
export type CameraRig = typeof(setmetatable({} :: Fields, CameraRig))

local smooth = Timeline.smooth
local OPTION = "CameraEffects"
local HAND_BACK = 8.92 -- the player's own camera is fully back
local FRONT = math.pi - math.rad(32) -- the shot is taken from three quarters, on the side where the camera already is
local ENTER, LEAVE = 0.6, 0.5 -- seconds, late start and cancel
local BALL = 0.45 -- radius swept to stay out of the walls
local LIFT_START, LIFT_END = 6, 8.2

-- Curves through key points: the slope at each key never makes the value overshoot its neighbours.
type Track = { times: { number }, values: { number }, slopes: { number } }
local function track(...: number): Track
	local flat = { ... }
	local times, values, slopes = {}, {}, {}
	for i = 1, #flat, 2 do
		table.insert(times, flat[i])
		table.insert(values, flat[i + 1])
	end
	local function rise(i: number): number
		return (values[i + 1] - values[i]) / (times[i + 1] - times[i])
	end
	for i = 1, #times do
		local before, after = if i > 1 then rise(i - 1) else 0, if i < #times then rise(i) else 0
		slopes[i] = if before * after > 0 then 2 * before * after / (before + after) else 0
	end
	return { times = times, values = values, slopes = slopes }
end

local function read(curve: Track, t: number): number
	local times, values, slopes = curve.times, curve.values, curve.slopes
	if t <= times[1] then
		return values[1]
	end
	for i = 1, #times - 1 do
		if t < times[i + 1] then
			local span = times[i + 1] - times[i]
			local x = (t - times[i]) / span
			local x2, x3 = x * x, x * x * x
			return (2 * x3 - 3 * x2 + 1) * values[i]
				+ (x3 - 2 * x2 + x) * span * slopes[i]
				+ (3 * x2 - 2 * x3) * values[i + 1]
				+ (x3 - x2) * span * slopes[i + 1]
		end
	end
	return values[#values]
end

-- 0-3 slow push-in and orbit; 3-5 low and close on the fists; 5-7 back to see the bounces; 7-8 settles; 8 the shockwave.
local TRACKS = {
	front = track(0, 0, 1, 0.1, 3, 0.72, 4.2, 1, 5.1, 1, 7, 0.78, 8, 0.62, 9, 0.62),
	height = track(0, 3.2, 1, 3.5, 3, 4.1, 4.3, 3.8, 5.1, 4, 6.3, 5.2, 9, 5.4),
	distance = track(0, 11.5, 1, 10.6, 3, 9.6, 4.3, 8.4, 5.1, 8.6, 6.3, 13.5, 7, 14.5, 8, 13, 8.25, 16, 9, 16),
	pitch = track(0, 9, 1, 6, 3, -2, 4.3, -12, 5.1, -10, 6.5, 2, 7.2, 5, 9, 7),
	roll = track(0, 0, 3, 1.5, 4.5, 3, 6.2, -1, 7.5, 0, 9, 0),
	fov = track(0, 0, 1, -2, 3, -7, 4.3, -11, 5.1, -9, 6.4, 0, 7.96, -4, 8.13, 15, 8.45, 7, HAND_BACK, 0, 9, 0),
}

function CameraRig.shot(t: number): Shot
	return {
		weight = smooth(0, 0.95, t) * (1 - smooth(8.08, HAND_BACK, t)),
		front = read(TRACKS.front, t),
		height = read(TRACKS.height, t),
		distance = read(TRACKS.distance, t),
		pitch = read(TRACKS.pitch, t),
		roll = read(TRACKS.roll, t),
		fov = read(TRACKS.fov, t),
		tremor = CameraRig.tremor(t),
	}
end

-- How much the ground shakes, 0..1. Also felt by the players around.
function CameraRig.tremor(t: number): number
	local push = 0.08 * smooth(1, 1.3, t) * (1 - smooth(2.6, 3.2, t)) + 0.2 * Timeline.pressure(t) * (1 - smooth(8, 8.9, t))
	local shock = smooth(7.99, 8.06, t) * (1 - smooth(8.1, 8.9, t)) ^ 2
	return math.clamp(push + 0.8 * shock, 0, 1)
end

-- Share of a shake felt at a distance, for the players around.
function CameraRig.falloff(distance: number): number
	return 0.45 * (1 - smooth(15, 110, distance)) ^ 2
end

local function yawOf(look: Vector3): number
	return math.atan2(-look.X, -look.Z)
end

local function turn(from: number, to: number): number -- shortest way, in radians
	return (to - from + math.pi) % (2 * math.pi) - math.pi
end

-- The player's camera bent towards the shot. feet looks along the character's facing; yaw is the unwrapped angle of the
-- player's camera around it. Returns the exact frame of the player's camera when weight is 0.
function CameraRig.blend(plain: CFrame, focus: Vector3, feet: CFrame, yaw: number, side: number, shot: Shot, weight: number, room: ((Vector3, Vector3, number) -> number)?): (CFrame, number)
	if weight <= 0 then
		return plain, (focus - plain.Position).Magnitude
	end
	local look = plain.LookVector
	local facing = yawOf(feet.LookVector)
	local pitch = math.asin(math.clamp(look.Y, -1, 1))
	local zoom = (focus - plain.Position).Magnitude
	local straight = CFrame.fromOrientation(pitch, facing + yaw, 0)
	local twist = straight:Inverse() * plain.Rotation -- what the player's camera has besides yaw and pitch
	local slide = straight:PointToObjectSpace(plain.Position - focus + look * zoom)

	local yaw2 = yaw + (side * FRONT - yaw) * shot.front * weight
	local pitch2 = pitch + (-math.rad(shot.pitch) - pitch) * weight
	local zoom2 = zoom + (shot.distance - zoom) * weight
	local aim = focus:Lerp(feet.Position + Vector3.new(0, shot.height, 0), weight)
	local turned = CFrame.fromOrientation(pitch2, facing + yaw2, math.rad(shot.roll) * side * weight)
	local back = -turned.LookVector
	if room then
		zoom2 = math.min(zoom2, room(aim, back, zoom2))
	end
	local rest = twist:Lerp(CFrame.identity, weight) + slide * (1 - weight)
	return CFrame.new(aim + back * zoom2) * turned * rest, zoom2
end

function CameraRig.new(player: Player): CameraRig
	return setmetatable({
		player = player,
		camera = nil,
		plain = CFrame.identity,
		plainFov = 70,
		scene = nil,
		feet = CFrame.identity,
		presence = 0,
		side = 1,
		yaw = 0,
		squeeze = 0,
		kick = 0,
		kickAge = math.huge,
		clock = 0,
		distance = math.huge,
		lift = nil,
	} :: Fields, CameraRig)
end

-- Before the camera scripts of this frame: they must read their own frame, not the bent one.
function CameraRig.Undo(self: CameraRig)
	local camera = self.camera
	self.camera = nil
	if camera then
		camera.CFrame = self.plain
		camera.FieldOfView = self.plainFov
	end
end

-- A landing of the bounce. power 1 = the local fighter.
function CameraRig.Kick(self: CameraRig, power: number)
	self.kick, self.kickAge = power, 0
end

-- Distance between the eye and what it looks at, for the fading of the body in first person.
function CameraRig.Distance(self: CameraRig): number
	return self.distance
end

local function isAllowed(self: CameraRig): boolean
	return self.player:GetAttribute(OPTION) ~= false and not GuiService.ReducedMotionEnabled and not UserInputService.VREnabled
end

-- The camera looks higher once the fighter is there; the original offset comes back exactly.
local function stepLift(self: CameraRig, dt: number, humanoid: Humanoid?, t: number)
	local lift = self.lift
	if lift and lift.humanoid ~= humanoid and (humanoid or not lift.humanoid.Parent) then
		lift.humanoid.CameraOffset = lift.base
		lift, self.lift = nil, nil
	end
	if not lift then
		if not humanoid or t < LIFT_START then
			return
		end
		lift = { humanoid = humanoid, base = humanoid.CameraOffset, level = 0 }
		self.lift = lift
	end
	local current = lift :: Lift
	local goal = if humanoid then smooth(LIFT_START, LIFT_END, t) else 0
	local fastest = dt / (if humanoid then 0.8 else Config.Look.RevertTime) -- also for who arrives in the middle
	current.level += math.clamp(goal - current.level, -fastest, fastest)
	if current.level <= 0 and not humanoid then
		current.humanoid.CameraOffset = current.base
		self.lift = nil
	else
		local rise = Config.Look.CameraHeight * smooth(0, 1, current.level)
		current.humanoid.CameraOffset = current.base + Vector3.new(0, rise, 0)
	end
end

-- Follows the sequence of the local player, and says how much of it may be shown.
local function stepPresence(self: CameraRig, dt: number, scene: Scene?, camera: Camera)
	local subject = camera.CameraSubject
	local isPlayersView = camera.CameraType ~= Enum.CameraType.Scriptable -- else another script is filming
		and (not scene or not subject or not scene.root.Parent or subject:IsDescendantOf(scene.root.Parent))
	if scene and scene.t < HAND_BACK and isPlayersView and isAllowed(self) then
		local root = scene.root
		local isNew = self.scene == nil or self.scene.root ~= root
		local flat = Vector3.new(root.CFrame.LookVector.X, 0, root.CFrame.LookVector.Z)
		if flat.Magnitude > 0.05 then
			local feet = root.Position - Vector3.new(0, World.legLength(scene.humanoid, root), 0)
			self.feet = CFrame.lookAt(feet, feet + flat.Unit)
		end
		if isNew then
			self.yaw = turn(yawOf(self.feet.LookVector), yawOf(camera.CFrame.LookVector))
			self.side = if self.yaw >= 0 then 1 else -1
			self.presence = if scene.t < 0.35 then 1 else 0
			self.squeeze = 0
		end
		self.scene = { root = root, humanoid = scene.humanoid, t = scene.t }
		self.presence = math.min(self.presence + dt / ENTER, 1)
	elseif self.scene then
		self.presence -= dt / LEAVE
		local isFinished = scene ~= nil and scene.t >= HAND_BACK
		if self.presence <= 0 or isFinished or not self.scene.root.Parent or not isPlayersView then
			self.presence, self.scene = 0, nil
		end
	end
end

local function noise(self: CameraRig, seed: number, speed: number): number
	return math.clamp(2 * math.noise(self.clock * speed, seed, 0.37), -1, 1)
end

-- After the camera scripts. scene: the local player's own transformation, humanoid: as long as he has the body of the
-- fighter; felt: shake coming from the other players, 0..1.
function CameraRig.Update(self: CameraRig, dt: number, scene: Scene?, humanoid: Humanoid?, t: number, felt: number)
	local camera = Workspace.CurrentCamera
	stepLift(self, dt, humanoid, t)
	if not camera then
		return
	end
	self.clock += dt
	self.kickAge += dt
	stepPresence(self, dt, scene, camera)

	local plain, fov, focus = camera.CFrame, camera.FieldOfView, camera.Focus.Position
	local frame, extraFov, shake = plain, 0, felt
	self.distance = (focus - plain.Position).Magnitude
	local shown = self.scene
	if shown then
		local shot = CameraRig.shot(shown.t)
		local presence = smooth(0, 1, self.presence)
		local wide = camera.ViewportSize
		if wide.X > 0 and wide.X < wide.Y * 1.2 then
			shot.distance *= wide.Y * 1.2 / wide.X -- the fighter is wide: a narrow screen needs more room
		end
		self.yaw += turn(self.yaw, yawOf(plain.LookVector) - yawOf(self.feet.LookVector))
		frame, self.distance = CameraRig.blend(plain, focus, self.feet, self.yaw, self.side, shot, shot.weight * presence, function(from, direction, length)
			-- In at once, out gently.
			local need = length + 0.3 - World.clear(from, direction, length + 0.3, BALL)
			self.squeeze = math.max(need, self.squeeze + (need - self.squeeze) * (1 - math.exp(-5 * dt)))
			-- At the very end the path joins the player's camera, which has its own rule for walls.
			return math.max(length - self.squeeze * smooth(0, 0.2, shot.weight * presence), 0.5)
		end)
		extraFov = shot.fov * presence
		shake = math.max(shake, shot.tremor * presence)
	elseif not isAllowed(self) then
		shake = 0
	end

	local bump = 0
	if self.kickAge < 1 and isAllowed(self) then
		bump = self.kick * math.exp(-8 * self.kickAge) * math.sin(21 * self.kickAge)
	end
	if shake > 0.002 or math.abs(bump) > 0.002 then
		frame *= CFrame.new(0.16 * shake * noise(self, 1, 11), 0.16 * shake * noise(self, 2, 12) - 0.3 * bump, 0)
			* CFrame.fromOrientation(
				math.rad(0.9 * shake * noise(self, 3, 9) - 0.5 * bump),
				math.rad(0.8 * shake * noise(self, 4, 8)),
				math.rad(0.9 * shake * noise(self, 5, 7))
			)
		extraFov += 1.5 * bump
	end
	if frame ~= plain or extraFov ~= 0 then
		self.camera, self.plain, self.plainFov = camera, plain, fov
		camera.CFrame = frame
		camera.FieldOfView = math.clamp(fov + extraFov, 20, 110)
	end
end

-- Gives everything back at once.
function CameraRig.Destroy(self: CameraRig)
	self:Undo()
	self.scene, self.presence = nil, 0
	local lift = self.lift
	self.lift = nil
	if lift then
		lift.humanoid.CameraOffset = lift.base
	end
end

return CameraRig
