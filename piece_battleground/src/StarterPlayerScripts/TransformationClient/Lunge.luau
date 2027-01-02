--!strict
-- What a hit does to the body of the local player: it slides forward for an instant, and turns to where he looks when he
-- presses no direction. Nothing is created and no setting is changed: just before each step of the physics the forward
-- speed is raised to the one of the lunge. The controls, the gravity and the walls go on as usual, and when this stops
-- there is nothing to take back.
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local World = require(script.Parent.World)

local Lunge = {}

type Slide = {
	root: BasePart,
	humanoid: Humanoid,
	speed: number,
	age: number,
	turn: number?, -- radians to go round; nil until the camera has been read
}

local TURN = 0.14 -- seconds
local STANDING = {
	[Enum.HumanoidStateType.Running] = true,
	[Enum.HumanoidStateType.RunningNoPhysics] = true,
	[Enum.HumanoidStateType.Landed] = true,
}
local AIRBORNE = { [Enum.HumanoidStateType.Jumping] = true, [Enum.HumanoidStateType.Freefall] = true }
local EDGE = 1.5 -- studs kept before the end of the ground
local STEP = 4 -- studs: ground that much higher or lower is still a way to go
local JUMP = 9 -- the same under somebody who jumps
local ARM = 5.5 -- studs: he stops this far from an enemy, his fist does the rest
local SIDE = 3.5

local slide: Slide? = nil

local function flat(direction: Vector3): Vector3? -- along the ground; nil when it points straight up or down
	local level = Vector3.new(direction.X, 0, direction.Z)
	return if level.Magnitude > 0.05 then level.Unit else nil
end

-- Somebody stands right in front: going on would only push him.
local function isAtArmsLength(root: BasePart, look: Vector3): boolean
	local function isThere(model: Instance?): boolean
		local other = model and model:FindFirstChild("HumanoidRootPart")
		if not other or other == root or not other:IsA("BasePart") then
			return false
		end
		local away = other.Position - root.Position
		local ahead = away:Dot(look)
		return ahead > 0 and ahead < ARM and math.abs(away.Y) < 2 * ARM and (away - look * ahead - Vector3.yAxis * away.Y).Magnitude < SIDE
	end
	for _, player in Players:GetPlayers() do
		if isThere(player.Character) then
			return true
		end
	end
	for _, model in CollectionService:GetTagged(Config.Aura.TargetTag) do
		if isThere(model) then
			return true
		end
	end
	return false
end

-- There is ground where the slide would end: he never leaves it faster than by walking.
local function hasGround(at: Slide, look: Vector3, reach: number, isInAir: boolean): boolean
	local from = at.root.Position + look * reach + Vector3.yAxis * STEP
	local depth = STEP + World.legLength(at.humanoid, at.root) + (if isInAir then JUMP else STEP)
	return World.clear(from, -Vector3.yAxis, depth, 0.3) < depth
end

local function turned(at: Slide, age: number): number -- radians done at this moment
	local x = math.clamp(age / TURN, 0, 1)
	return (at.turn or 0) * x * x * (3 - 2 * x)
end

-- Forward is where he will look once he has turned.
local function push(at: Slide)
	local root, humanoid = at.root, at.humanoid
	local look = flat(root.CFrame.LookVector)
	if not look then
		return
	end
	look = CFrame.Angles(0, (at.turn or 0) - turned(at, at.age), 0) * look
	local wanted = humanoid.MoveDirection
	if wanted.Magnitude > 0.1 and wanted:Dot(look) < 0.3 then
		return -- he walks elsewhere, or is still turning
	end
	local isInAir = AIRBORNE[humanoid:GetState()] == true
	local speed = if isInAir then math.min(at.speed, humanoid.WalkSpeed) else at.speed
	local velocity = root.AssemblyLinearVelocity
	local missing = speed - velocity:Dot(look)
	local left = Config.Strike.LungeTime - at.age
	if missing <= 0 or not hasGround(at, look, speed * left + EDGE, isInAir) or isAtArmsLength(root, look) then
		return
	end
	root.AssemblyLinearVelocity = velocity + look * missing
end

local function rotate(at: Slide, before: number)
	if at.humanoid.MoveDirection.Magnitude > 0.1 then
		at.turn = 0 -- a direction has just been pressed: the controls turn him
	end
	local angle = turned(at, at.age) - turned(at, before)
	if angle ~= 0 then
		local frame = at.root.CFrame
		at.root.CFrame = CFrame.new(frame.Position) * CFrame.Angles(0, angle, 0) * frame.Rotation
	end
end

function Lunge.start(humanoid: Humanoid, root: BasePart, index: number)
	slide = { root = root, humanoid = humanoid, speed = Config.Strike.Hits[index].Lunge, age = 0, turn = nil }
end

-- look: direction of the player's own camera. Read once, at the start of the hit.
function Lunge.aim(look: Vector3)
	local at = slide
	if not at or at.turn then
		return
	end
	local from, to = flat(at.root.CFrame.LookVector), flat(look)
	at.turn = 0
	if from and to and at.humanoid.AutoRotate and at.humanoid.MoveDirection.Magnitude <= 0.1 then
		at.turn = math.atan2(from.Z * to.X - from.X * to.Z, from:Dot(to))
	end
end

-- Before the physics of each frame.
function Lunge.step(dt: number)
	local at = slide
	if not at then
		return
	end
	local root, humanoid = at.root, at.humanoid
	local state = humanoid:GetState()
	local canMove = humanoid.Health > 0 and not root.Anchored and humanoid.SeatPart == nil and root.Parent ~= nil
	if not canMove or not (STANDING[state] or AIRBORNE[state]) then
		slide = nil
		return
	end
	if at.age < Config.Strike.LungeTime then
		push(at)
	end
	local before = at.age
	at.age += dt
	rotate(at, before)
	if at.age >= math.max(Config.Strike.LungeTime, TURN) then
		slide = nil
	end
end

function Lunge.stop()
	slide = nil
end

return Lunge
