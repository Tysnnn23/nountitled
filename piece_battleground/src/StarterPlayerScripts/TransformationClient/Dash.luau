--!strict
-- What a special attack does to the body of the local player: he comes to a stop and turns to where the camera looks,
-- then he springs forward, flat, until the blow. Like a lunge: speeds given just before each step of the physics and
-- nothing else, no object and no setting changed, so that the walls stay walls and there is nothing to take back. In the
-- air it is the same: he hangs there, then flies straight.
-- The flight always lasts as long: its speed is the one that brings him, just when the arm shoots out, to the place where
-- the fist lands on an enemy or on a wall, and never more than Dash. It is read again before every step, for an enemy who
-- moves, and then changes little by little. On a slope or on stairs he follows the ground (Road).
local Workspace = game:GetService("Workspace")

local Crowd = require(script.Parent.Crowd)
local Road = require(script.Parent.Road)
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
	road: Road.Road?, -- where he springs; does not change any more
	speed: number, -- of the flight, studs per second
	spring: number, -- the one that it has started with
	slide: number, -- what is left of it once the arm is out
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
local CHANGE = 800 -- studs per second, per second: the speed of the flight never changes faster, nor by more in one step than the spring gave
local LEAST = 300 -- but always as fast as this: a spring of nothing, when the enemy was near, must let him follow
local QUICK = 30 -- studs per second: an enemy who goes faster is not walking, and is not waited for where he would be
local DRIFT = 0.4 -- studs that he still slides behind his fist when something has stopped him
local OVER = 2 -- studs above or below the box of the blow: an avatar whose middle is there is still touched

local run: Run? = nil

local function smooth(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- Studs that he may still travel before the fist lands on an enemy at the end of the flight, in `left` seconds.
-- ahead, travelled: where he is on the road, straight and along it.
local function enemyRoom(at: Run, road: Road.Road, ahead: number, travelled: number, left: number): number
	local box = at.rules.Box
	local further, other = Crowd.ahead(at.root, road.way, box.X / 2, box.Y / 2, Crowd.isEnemy, function(studs: number): number
		return Road.height(road, ahead + studs)
	end)
	if not other then
		return math.huge
	end
	local speed = math.clamp(other.AssemblyLinearVelocity:Dot(road.way), -QUICK, QUICK)
	local there = Road.along(road, ahead + further + speed * left)
	local goal = there - at.rules.Gap
	while goal < there and math.abs(Road.at(road, goal).Y - other.Position.Y) > box.Y / 2 + OVER do
		goal += 0.5 -- on a steep slope the blow, which goes straight ahead, would pass above him or below
	end
	return goal - travelled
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

-- Keeps him from going faster than `most` along the ground, and `rise` upward or downward when he is in the air.
local function brake(at: Run, most: number, rise: number, isInAir: boolean, dt: number)
	local velocity = at.root.AssemblyLinearVelocity
	local speed = math.sqrt(velocity.X ^ 2 + velocity.Z ^ 2)
	local slower = if speed > most then velocity * (most / speed) else velocity -- up or down a slope too
	local up = if isInAir then upward(slowed(velocity.Y, rise), true, dt) else slower.Y
	at.root.AssemblyLinearVelocity = Vector3.new(slower.X, up, slower.Z)
end

-- What the speed of the flight becomes in this step, when it should be `goal`. The first one is the spring itself.
local function pace(at: Run, goal: number, isFirst: boolean, dt: number): number
	if isFirst then
		at.spring, at.speed = goal, goal
		return goal
	end
	local most = math.min(CHANGE * dt, math.max(at.spring, LEAST * dt))
	return at.speed + slowed(goal - at.speed, most)
end

-- seconds: how much of this step belongs to the flight; left: until the arm shoots out.
local function fly(at: Run, seconds: number, left: number, isInAir: boolean, dt: number)
	local root, rules, road = at.root, at.rules, at.road
	local isFirst = road == nil
	if not road then
		local way = World.flat(root.CFrame.LookVector)
		if not way then
			return
		end
		road = Road.look(at.humanoid, root, way, isInAir, rules.Dash * left, rules.Gap)
		at.road = road
	end
	local seen = road :: Road.Road
	local ahead = (root.Position - seen.from):Dot(seen.way)
	local travelled = Road.along(seen, ahead)
	local open = seen.open - travelled
	local room = math.max(math.min(open, enemyRoom(at, seen, ahead, travelled, left)), 0)
	at.speed = pace(at, math.min(room / left, rules.Dash), isFirst, dt)
	at.slide = if room > rules.Dash * left then at.humanoid.WalkSpeed else 2 * DRIFT / rules.Stand
	local step = math.max(math.min(at.speed * seconds, open), 0)
	step = math.max(Road.room(seen, root.Position, travelled, step), 0)
	local goal = Road.at(seen, travelled + step)
	local move = seen.way * ((goal - seen.from):Dot(seen.way) - ahead) + Vector3.yAxis * (goal.Y - root.Position.Y)
	if move.Magnitude > step then
		move = if step > 0 then move.Unit * step else Vector3.zero
	end
	root.AssemblyLinearVelocity = move / dt + Vector3.yAxis * (if isInAir then upward(0, true, dt) else 0)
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
		road = nil,
		speed = 0,
		spring = 0,
		slide = 0,
	}
end

-- The server started it later: he waits that much longer before he springs.
function Dash.move(start: number, now: number)
	local at = run
	if at and not at.road then
		at.start, at.reached = start, math.max(now - start, 0)
	end
end

-- look: direction of the player's own camera, every frame. He follows it until he springs.
function Dash.aim(look: Vector3)
	local at = run
	if at and not at.road then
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
			fly(at, flight, rules.At - math.max(from, rules.Launch), isInAir, dt)
		elseif from < rules.Launch then
			local left = 1 - smooth(to / STOP)
			brake(at, at.pace * left, at.rise * left, isInAir, dt)
		else
			brake(at, at.slide * (1 - smooth((to - rules.At) / rules.Stand)), 0, isInAir, dt)
		end
	end
	at.reached = to
end

-- keepsSpeed: the server has just thrown him or holds him, and it is the one that decides of his speed.
function Dash.stop(keepsSpeed: boolean)
	local at = run
	run = nil
	if at and at.road and not keepsSpeed and at.root.Parent and not at.root.Anchored then
		brake(at, at.humanoid.WalkSpeed, math.huge, false, 0)
	end
end

return Dash
