--!strict
-- The camera of the 9 seconds: it goes round to the face in the first instants, stays there until the shockwave, and
-- comes back slowly, a little after the release. The player's own camera keeps running underneath, always in its normal
-- mode: each frame its frame is put back before the control and camera scripts run (Undo), then bent towards the shot of
-- the moment (Update). When the weights are 0 what is shown IS the player's camera: nothing to restore, no way to stay stuck.
-- A special attack of the local player adds a little to it: back while he gathers his strength, forward when he springs,
-- and some studs aside and up, without turning, until the blow has been seen: right behind him, his own body hides it.
-- The player attribute "CameraEffects" = false, the reduced motion setting or a headset turn the shots and shakes off.
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local Timeline = require(ReplicatedStorage:WaitForChild("Transformation").Timeline)
local Special = require(script.Parent.Special)
local World = require(script.Parent.World)

local CameraRig = {}
CameraRig.__index = CameraRig

-- turn: how much of the way round is done, 0 = the side of the player's camera, 1 = the side of the shot; weight: the same
-- for the rest of the framing. angle: degrees between the camera and straight in front of him, + on the side of his left arm.
-- height: aimed point, from the feet. pitch: degrees, + seen from above. fov: added to the player's. tremor: 0..1.
export type Shot = {
	turn: number,
	weight: number,
	angle: number,
	height: number,
	distance: number,
	pitch: number,
	roll: number,
	fov: number,
	tremor: number,
}
export type Scene = { root: BasePart, humanoid: Humanoid, t: number }
export type Attack = { age: number, launch: number, look: Special.Camera }
type Lift = { humanoid: Humanoid, base: Vector3, level: number }
type Fields = {
	player: Player,
	camera: Camera?, -- the one bent during this frame
	plain: CFrame,
	plainFov: number,
	bent: CFrame,
	bentFov: number,
	scene: Scene?, -- kept a moment after a cancel, while the shot fades
	feet: CFrame, -- looks where he looked while he was held: the walk that follows must not turn the shot
	since: number, -- time of the sequence when this client first saw it
	presence: number, -- 0..1: how much of it is allowed in, for cancels
	yaw: number, -- of the player's camera around the character, without jumps
	sweep: number, -- way round between the two cameras when the return begins, in radians
	squeeze: number, -- studs taken off the distance because of a wall
	kick: number,
	kickAge: number,
	clock: number,
	distance: number,
	lift: Lift?,
	pull: number, -- what the attack adds: studs backward
	wide: number, -- and degrees
	aside: Vector3, -- and studs to the right and up, in the picture, for a camera at FAR from him
	share: number, -- 0..1: how much of them the walls leave
	ease: number, -- seconds left to an attack that was interrupted
}
export type CameraRig = typeof(setmetatable({} :: Fields, CameraRig))

local smooth = Timeline.smooth
local OPTION = "CameraEffects"
local ARRIVE, ENTER = 0.8, 0.7 -- in front of him before the smoke of the swap; shortest way in, for who starts late
local TURN_BACK, WIDE_END, FRAME_BACK = 8.2, 8.6, 9.5 -- it starts to go round again; the wide shot ends; only the way round is left
local CORNER = 37 -- degrees from the front: where the camera arrives, and where it leaves from
local SOFT = 0.2 -- share of a move spent to start, and to stop
local LEAVE = 0.9 -- seconds, cancel
local BALL = 0.45 -- radius swept to stay out of the walls
local LIFT_START, LIFT_END = 6, 8.2
local SPRING = 0.09 -- seconds from the strained camera of an attack to the one that follows its spring
local EASE = 0.2 -- seconds to forget an attack that was interrupted
local FAR = 12.5 -- studs from him: nearer, he hides as much with less, and the camera moves less aside
local OPEN = 3 -- share per second: how fast it goes aside again once a wall is past
local NEAR = 0.3 -- share of the distance to him that the camera may make up at most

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

-- 0 to 1 at a steady speed, with a soft start and a soft end.
local function glide(a: number, b: number, t: number): number
	local x = math.clamp((t - a) / (b - a), 0, 1)
	local rest = math.min(x, 1 - x)
	local share = if rest < SOFT then rest * rest / (2 * SOFT * (1 - SOFT)) else (rest - SOFT / 2) / (1 - SOFT)
	return if x < 0.5 then share else 1 - share
end

-- 1-3 the growth, from slightly below; 3-5 close on the fists and the arms; 5-7 back to see the bounces; 7-8 slow push in
-- from a low angle; 8 back at once for the shockwave.
local TRACKS = {
	angle = track(0, CORNER, 0.8, CORNER, 1.8, 22, 3, 21, 4.2, 28, 5.2, 30, 6.5, 22, 7.2, 25, 7.95, 17, 8.4, CORNER),
	height = track(0, 3.2, 0.8, 3.3, 1.5, 3.7, 3, 4.1, 4.3, 4.2, 5.1, 4.3, 6.3, 5, 7.2, 5, 7.95, 4.9, 8.2, 4.4),
	distance = track(0, 9, 0.75, 7.9, 1.1, 10.8, 1.4, 10.8, 2.2, 9, 3, 8.8, 3.8, 8.5, 4.6, 8.9, 6.3, 12.6, 7, 12.4, 7.97, 9.6, 8.22, 15, 8.6, 16),
	pitch = track(0, 12, 0.8, 12, 1.5, 0, 2.2, -7, 4.3, -11, 5.1, -9, 6.3, -2, 7, -4, 7.95, -13, 8.22, 16, 8.6, 17),
	roll = track(0, 0, 3, -1.5, 4.5, -2.5, 6.2, 1, 7.9, -2, 8.2, 0),
	fov = track(0, 0, 0.8, -4, 3, -7, 4.3, -9, 5.1, -8, 6.4, -2, 7, -2, 7.97, -6, 8.15, 19, 8.6, 17),
}

-- When the player's camera is fully back. sweep: radians to go round; half a turn takes longer than the rest of the framing.
function CameraRig.finish(sweep: number): number
	return math.max(TURN_BACK + sweep / (math.rad(Config.Look.CameraReturn) * (1 - SOFT)), FRAME_BACK)
end

-- since: time at which the camera left the player's; sweep: see finish.
function CameraRig.shot(t: number, since: number, sweep: number): Shot
	local entry = glide(since, math.max(since + ENTER, ARRIVE), t)
	local weight = entry * (1 - smooth(WIDE_END, FRAME_BACK, t))
	return {
		turn = entry * (1 - glide(TURN_BACK, CameraRig.finish(sweep), t)),
		weight = weight,
		angle = read(TRACKS.angle, t),
		height = read(TRACKS.height, t),
		distance = read(TRACKS.distance, t),
		pitch = read(TRACKS.pitch, t),
		roll = read(TRACKS.roll, t),
		fov = read(TRACKS.fov, t) * weight,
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

-- What a special attack adds to the camera of the one who makes it: studs backward and degrees, 0 and 0 in the end.
function CameraRig.strain(attack: Attack): (number, number)
	local age, launch, look = attack.age, attack.launch, attack.look
	local spring = smooth(launch, launch + SPRING, age)
	local held = smooth(0, launch * 0.9, age) * (1 - spring)
	local freed = spring * (1 - smooth(launch + SPRING, launch + look.Return, age))
	return look.Back * held - look.Forward * freed, look.Wide * freed - look.Narrow * held
end

-- How far it is aside and up, 0 to 1: it goes there while he gathers his strength, stays for the blow and comes back.
function CameraRig.aside(attack: Attack): number
	local age, launch, look = attack.age, attack.launch, attack.look
	local back = launch + look.Stay
	return smooth(0, launch, age) * (1 - smooth(back, back + look.Home, age))
end

local function yawOf(look: Vector3): number
	return math.atan2(-look.X, -look.Z)
end

local function turn(from: number, to: number): number -- shortest way, in radians
	return (to - from + math.pi) % (2 * math.pi) - math.pi
end

-- Place of the shot around the character, like yaw: 0 = right behind him.
local function around(angle: number): number
	return math.rad(angle) - math.pi
end

-- The same yaw, counted so that the camera leaves and comes back by the shortest way; and how far that is, in radians.
function CameraRig.near(yaw: number): (number, number)
	local goal = around(CORNER)
	local way = turn(yaw, goal)
	return goal - way, math.abs(way)
end

-- The player's camera bent towards the shot. feet looks along the character's facing; yaw is the unwrapped angle of the
-- player's camera around it. Returns the exact frame of the player's camera when the shot has no weight.
function CameraRig.blend(plain: CFrame, focus: Vector3, feet: CFrame, yaw: number, shot: Shot, presence: number, room: ((Vector3, Vector3, number) -> number)?): (CFrame, number)
	local weight = shot.weight * presence
	local zoom = (focus - plain.Position).Magnitude
	if weight <= 0 and shot.turn * presence <= 0 then
		return plain, zoom
	end
	local look = plain.LookVector
	local facing = yawOf(feet.LookVector)
	local pitch = math.asin(math.clamp(look.Y, -1, 1))
	local straight = CFrame.fromOrientation(pitch, facing + yaw, 0)
	local twist = straight:Inverse() * plain.Rotation -- what the player's camera has besides yaw and pitch
	local slide = straight:PointToObjectSpace(plain.Position - focus + look * zoom)

	local yaw2 = yaw + (around(shot.angle) - yaw) * shot.turn * presence
	local pitch2 = pitch + (-math.rad(shot.pitch) - pitch) * weight
	local zoom2 = zoom + (shot.distance - zoom) * weight
	local aim = focus:Lerp(feet.Position + Vector3.new(0, shot.height, 0), weight)
	local turned = CFrame.fromOrientation(pitch2, facing + yaw2, math.rad(shot.roll) * weight)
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
		bent = CFrame.identity,
		bentFov = 70,
		scene = nil,
		feet = CFrame.identity,
		since = 0,
		presence = 0,
		yaw = 0,
		sweep = 0,
		squeeze = 0,
		kick = 0,
		kickAge = math.huge,
		clock = 0,
		distance = math.huge,
		lift = nil,
		pull = 0,
		wide = 0,
		aside = Vector3.zero,
		share = 1,
		ease = 0,
	} :: Fields, CameraRig)
end

-- Before the scripts of this frame: the controls walk, and the camera turns, from the player's own camera.
function CameraRig.Undo(self: CameraRig)
	self:Show(false)
	self.camera = nil
end

-- Puts one of the two cameras in place. With the mouse locked, the physics turn the character like the camera: during
-- them, it has to be the player's.
function CameraRig.Show(self: CameraRig, isBent: boolean)
	local camera = self.camera
	if camera then
		camera.CFrame = if isBent then self.bent else self.plain
		camera.FieldOfView = if isBent then self.bentFov else self.plainFov
	end
end

-- A short bump: a landing during the 9 seconds, or a blow given or taken. power 1 is the strongest.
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
local function stepScene(self: CameraRig, dt: number, scene: Scene?, camera: Camera)
	local subject = camera.CameraSubject
	local isPlayersView = camera.CameraType ~= Enum.CameraType.Scriptable -- else another script is filming
		and (not scene or not subject or not scene.root.Parent or subject:IsDescendantOf(scene.root.Parent))
	local isWanted = isPlayersView and isAllowed(self)
	local old = self.scene
	if scene and (not old or old.root ~= scene.root) then
		if isWanted and scene.t < TURN_BACK then
			self.since, self.presence, self.squeeze = scene.t, 1, 0
		else
			scene = nil -- too late to begin
		end
	end
	local current = scene or old
	if not current then
		return
	end
	self.scene = current
	local root = current.root
	local look = if scene and scene.t < Timeline.DURATION then root.CFrame.LookVector else self.feet.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.05 then
		flat = self.feet.LookVector
	end
	local feet = root.Position - Vector3.new(0, World.legLength(current.humanoid, root), 0)
	self.feet = CFrame.lookAt(feet, feet + flat)
	self.presence = if scene and isWanted then math.min(self.presence + dt / ENTER, 1) else self.presence - dt / LEAVE
	if self.presence <= 0 or current.t >= CameraRig.finish(self.sweep) or not root.Parent or not isPlayersView then
		self.presence, self.scene = 0, nil
	end
end

-- The attack of the local player, as long as it runs. Interrupted, it fades from where it was.
local function stepAttack(self: CameraRig, dt: number, attack: Attack?, camera: Camera)
	if not isAllowed(self) or camera.CameraType == Enum.CameraType.Scriptable then
		self.pull, self.wide, self.aside, self.ease = 0, 0, Vector3.zero, 0
	elseif attack then
		self.pull, self.wide = CameraRig.strain(attack)
		self.aside = Vector3.new(attack.look.Aside, attack.look.Up, 0) * CameraRig.aside(attack)
		self.ease = EASE
	elseif self.ease > 0 then
		local left = math.max(self.ease - dt, 0)
		self.pull *= left / self.ease
		self.wide *= left / self.ease
		self.aside *= left / self.ease
		self.ease = left
	end
end

-- Studs backward that there is room for, from this frame, whose eye is `zoom` studs away from the fighter.
local function roomFor(pull: number, frame: CFrame, zoom: number): number
	if zoom < 1 then
		return 0 -- first person: the eye stays in the head
	elseif pull > 0 then
		return math.max(World.clear(frame.Position, -frame.LookVector, pull + 0.3, BALL) - 0.3, 0)
	end
	return math.max(pull, -NEAR * zoom)
end

-- The same aside. At once out of a wall, little by little beside it again.
local function asideFor(self: CameraRig, dt: number, frame: CFrame, zoom: number): Vector3
	local wanted = self.aside * math.min(zoom / FAR, 1)
	local length = wanted.Magnitude
	if zoom < 1 or length < 0.01 then
		self.share = 1
		return if zoom < 1 then Vector3.zero else wanted
	end
	local way = frame:VectorToWorldSpace(wanted / length)
	local free = math.clamp((World.clear(frame.Position, way, length + 0.3, BALL) - 0.3) / length, 0, 1)
	self.share = math.min(free, self.share + OPEN * dt)
	return wanted * self.share
end

local function noise(self: CameraRig, seed: number, speed: number): number
	return math.clamp(2 * math.noise(self.clock * speed, seed, 0.37), -1, 1)
end

-- After the camera scripts. scene: the local player's own transformation, humanoid: as long as he has the body of the
-- fighter; felt: shake coming from the other players, 0..1; attack: the special attack that he makes.
function CameraRig.Update(self: CameraRig, dt: number, scene: Scene?, humanoid: Humanoid?, t: number, felt: number, attack: Attack?)
	local camera = Workspace.CurrentCamera
	stepLift(self, dt, humanoid, t)
	if not camera then
		return
	end
	self.clock += dt
	self.kickAge += dt
	stepScene(self, dt, scene, camera)
	stepAttack(self, dt, attack, camera)

	local plain, fov, focus = camera.CFrame, camera.FieldOfView, camera.Focus.Position
	local frame, extraFov, shake = plain, 0, felt
	self.distance = (focus - plain.Position).Magnitude
	local shown = self.scene
	if shown then
		local shot = CameraRig.shot(shown.t, self.since, self.sweep)
		local presence = smooth(0, 1, self.presence)
		local share = shot.turn * presence
		local wide = camera.ViewportSize
		if wide.X > 0 and wide.X < wide.Y * 1.2 then
			shot.distance *= wide.Y * 1.2 / wide.X -- the fighter is wide: a narrow screen needs more room
		end
		local yaw = yawOf(plain.LookVector) - yawOf(self.feet.LookVector)
		if share <= 0 or share >= 1 then -- the way round does not show: free to choose the shortest
			self.yaw, self.sweep = CameraRig.near(yaw)
		else
			self.yaw += turn(self.yaw, yaw)
		end
		frame, self.distance = CameraRig.blend(plain, focus, self.feet, self.yaw, shot, presence, function(from, direction, length)
			-- In at once, out gently.
			local need = length + 0.3 - World.clear(from, direction, length + 0.3, BALL)
			self.squeeze = math.max(need, self.squeeze + (need - self.squeeze) * (1 - math.exp(-5 * dt)))
			-- At the very end the path joins the player's camera, which has its own rule for walls.
			return math.max(length - self.squeeze * smooth(0, 0.2, share), 0.5)
		end)
		extraFov = shot.fov * presence
		shake = math.max(shake, shot.tremor * presence)
	elseif not isAllowed(self) then
		shake = 0
	end

	if self.pull ~= 0 or self.wide ~= 0 or self.aside ~= Vector3.zero then
		frame *= CFrame.new(asideFor(self, dt, frame, self.distance))
		frame *= CFrame.new(0, 0, roomFor(self.pull, frame, self.distance))
		extraFov += self.wide
	end

	local bump = 0
	if self.kickAge < 1 and isAllowed(self) then
		bump = self.kick * math.exp(-8 * self.kickAge) * math.sin(21 * self.kickAge)
	end
	if shake > 0.002 or math.abs(bump) > 0.002 then
		frame *= CFrame.new(0.16 * shake * noise(self, 1, 11), 0.16 * shake * noise(self, 2, 12) - 0.42 * bump, 0)
			* CFrame.fromOrientation(
				math.rad(0.9 * shake * noise(self, 3, 9) - 0.7 * bump),
				math.rad(0.8 * shake * noise(self, 4, 8)),
				math.rad(0.9 * shake * noise(self, 5, 7))
			)
		extraFov += 1.5 * bump
	end
	if frame ~= plain or extraFov ~= 0 then
		self.camera, self.plain, self.plainFov = camera, plain, fov
		self.bent, self.bentFov = frame, math.clamp(fov + extraFov, 20, 110)
		self:Show(true)
	end
end

-- Gives everything back at once.
function CameraRig.Destroy(self: CameraRig)
	self:Undo()
	self.scene, self.presence = nil, 0
	self.pull, self.wide, self.aside, self.ease = 0, 0, Vector3.zero, 0
	local lift = self.lift
	self.lift = nil
	if lift then
		lift.humanoid.CameraOffset = lift.base
	end
end

return CameraRig
