--!strict
-- What a special attack does to the body of the local player: he comes to a stop and turns to where the camera looks,
-- then he springs forward, flat, until the blow. Like a lunge: speeds given just before each step of the physics and
-- nothing else, no object and no setting changed, so that the walls stay walls and there is nothing to take back. In the
-- air it is the same: he hangs there, then flies straight.
-- How far he may go is measured before every step: an enemy, a wall or the end of the ground shortens the next one.
local Workspace = game:GetService("Workspace")

local Crowd = require(script.Parent.Crowd)
local Special = require(script.Parent.Special)
local World = require(script.Parent.World)

local Dash = {}

type Run = {
	root: BasePart,
	humanoid: Humanoid,
	rules: Special.Rules,
	start: number, -- server time
	reached: number, -- the part of the attack that is done, in seconds
	pace: number, -- speed along the ground at the start
	rise: number, -- and upward
	aim: Vector3?, -- where the camera looks, along the ground
	way: Vector3?, -- where he springs; does not change any more
	crosses: boolean, -- he springs in the air with nothing under him: the end of the ground does not stop him
}

local STOP = 0.18 -- seconds to come to a stop
local TURN, QUICKEST = 14, math.rad(900) -- share of what is left to turn, per second; never faster than this
local TURN_START = 0.06 -- seconds: he does not turn at full speed from the first frame
local STANDING = {
	[Enum.HumanoidStateType.Running] = true,
	[Enum.HumanoidStateType.RunningNoPhysics] = true,
	[Enum.HumanoidStateType.Landed] = true,
	[Enum.HumanoidStateType.GettingUp] = true,
}
local AIRBORNE = { [Enum.HumanoidStateType.Jumping] = true, [Enum.HumanoidStateType.Freefall] = true }
local WALL = 3 -- studs kept between the middle of the body and a wall
local BODY = { { 0, 0.3 }, { 0, 1.1 }, { 2.2, 0.9 } } -- balls sent ahead to find it: height above the middle, radius. The small one also sees what already touches him
local EDGE = 1.5 -- studs kept before the end of the ground
local STRIDE = 0.75 -- studs between two looks at the ground
local STEP = 4 -- studs: ground that much higher or lower is still a way to go
local BELOW = 12 -- the same under somebody who is in the air

local run: Run? = nil

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

local function enemyRoom(at: Run, way: Vector3): number
	local box = at.rules.Box
	return Crowd.ahead(at.root, way, box.X / 2, box.Y / 2, Crowd.isEnemy) - at.rules.Gap
end

local function wallRoom(at: Run, way: Vector3, reach: number): number
	local room = reach
	for _, ball in BODY do
		local radius = ball[2]
		local length = reach + WALL - radius
		local free = World.clear(at.root.Position + Vector3.yAxis * ball[1], way, length, radius)
		if free < length then
			room = math.min(room, free + radius - WALL)
		end
	end
	return room
end

local function legRoom(at: Run, isInAir: boolean): number
	return World.legLength(at.humanoid, at.root) + (if isInAir then BELOW else STEP)
end

-- As far as the ground goes on under him.
local function groundRoom(at: Run, way: Vector3, reach: number, isInAir: boolean): number
	if at.crosses then
		return reach
	end
	local from, down = at.root.Position, legRoom(at, isInAir)
	local last, ahead, far = 0, 0, reach + EDGE
	while ahead < far do
		ahead = math.min(ahead + STRIDE, far)
		if not World.hasGround(from + way * ahead, STEP, down) then
			return last - EDGE
		end
		last = ahead
	end
	return reach
end

local function turn(at: Run, dt: number)
	local from, to = World.flat(at.root.CFrame.LookVector), at.aim
	if not from or not to then
		return
	end
	local left = math.atan2(from.Z * to.X - from.X * to.Z, from:Dot(to))
	local most = QUICKEST * math.clamp((at.reached + dt) / TURN_START, 0, 1) * dt
	local angle = math.clamp(left * (1 - math.exp(-TURN * dt)), -most, most)
	if math.abs(angle) > 1e-5 then
		local frame = at.root.CFrame
		at.root.CFrame = CFrame.new(frame.Position) * CFrame.Angles(0, angle, 0) * frame.Rotation
	end
end

local function slowed(speed: number, most: number): number
	return math.clamp(speed, -most, most)
end

-- Half of what the gravity adds during the step: he hangs at the same height. On the ground his legs hold him.
local function upward(rise: number, isInAir: boolean, dt: number): number
	return if isInAir then rise + Workspace.Gravity * dt / 2 else rise
end

-- Keeps him from going faster than `pace` along the ground, and `rise` upward or downward when he is in the air.
local function brake(at: Run, pace: number, rise: number, isInAir: boolean, dt: number)
	local velocity = at.root.AssemblyLinearVelocity
	local level = Vector3.new(velocity.X, 0, velocity.Z)
	if level.Magnitude > pace then
		level = if pace > 0 then level.Unit * pace else Vector3.zero
	end
	local up = if isInAir then upward(slowed(velocity.Y, rise), true, dt) else velocity.Y
	at.root.AssemblyLinearVelocity = level + Vector3.yAxis * up
end

-- seconds: how much of this step belongs to the flight.
local function fly(at: Run, seconds: number, isInAir: boolean, dt: number)
	local root = at.root
	local way = at.way or World.flat(root.CFrame.LookVector)
	if not way then
		return
	end
	if not at.way then
		at.way = way
		at.crosses = isInAir and not World.hasGround(root.Position, STEP, legRoom(at, true))
	end
	local reach = at.rules.Dash * seconds
	local room = math.min(enemyRoom(at, way), wallRoom(at, way, reach), groundRoom(at, way, reach, isInAir))
	local speed = math.clamp(room, 0, reach) / dt
	local up = if isInAir then upward(0, true, dt) else root.AssemblyLinearVelocity.Y
	root.AssemblyLinearVelocity = way * speed + Vector3.yAxis * up
end

-- start: server time; an attack that is already under way goes on from there.
function Dash.start(humanoid: Humanoid, root: BasePart, rules: Special.Rules, start: number, now: number)
	local velocity = root.AssemblyLinearVelocity
	run = {
		root = root,
		humanoid = humanoid,
		rules = rules,
		start = start,
		reached = math.max(now - start, 0),
		pace = Vector3.new(velocity.X, 0, velocity.Z).Magnitude,
		rise = math.abs(velocity.Y),
		aim = nil,
		way = nil,
		crosses = false,
	}
end

-- The server started it later: he waits that much longer before he springs.
function Dash.move(start: number, now: number)
	local at = run
	if at and not at.way then
		at.start, at.reached = start, math.max(now - start, 0)
	end
end

-- look: direction of the player's own camera, every frame. He follows it until he springs.
function Dash.aim(look: Vector3)
	local at = run
	if at and not at.way then
		at.aim = World.flat(look) or at.aim
	end
end

-- Before the physics of each frame, after the controls: what they ask for is taken back until he is free.
function Dash.step(dt: number, now: number)
	local at = run
	if not at or dt <= 0 then
		return
	end
	local root, humanoid, rules = at.root, at.humanoid, at.rules
	if humanoid.Health <= 0 or root.Anchored or humanoid.SeatPart ~= nil or root.Parent == nil then
		run = nil
		return
	end
	local from, to = at.reached, math.max(now - at.start + dt, at.reached)
	if from >= rules.At + rules.Stand then
		run = nil -- free
		return
	end
	humanoid:Move(Vector3.zero)
	humanoid.Jump = false
	local state = humanoid:GetState()
	local isInAir = AIRBORNE[state] == true
	if isInAir or STANDING[state] then -- in the water, on a ladder, he only strikes
		if from < rules.Launch then
			turn(at, dt)
		end
		local flight = math.min(math.min(to, rules.At) - math.max(from, rules.Launch), dt)
		if flight > 0 then
			fly(at, flight, isInAir, dt)
		elseif from < rules.Launch then
			local left = 1 - smooth(to / STOP)
			brake(at, at.pace * left, at.rise * left, isInAir, dt)
		else
			brake(at, humanoid.WalkSpeed * (1 - smooth((to - rules.At) / rules.Stand)), 0, isInAir, dt)
		end
	end
	at.reached = to
end

-- keepsSpeed: the server has just thrown him or holds him, and it is the one that decides of his speed.
function Dash.stop(keepsSpeed: boolean)
	local at = run
	run = nil
	if at and at.way and not keepsSpeed and at.root.Parent and not at.root.Anchored then
		brake(at, at.humanoid.WalkSpeed, math.huge, false, 0)
	end
end

return Dash
