--!strict
-- What a character is allowed to do. Two states that never overlap:
--   immobilized: locked by one or several tokens; the old values are saved with the first and restored with the last;
--   ragdolled: the joints hang loose for a few seconds, then the character stands up where it lies.
-- There is no connection and no timer per character: step() looks at the few characters concerned every frame, so
-- nothing can be forgotten when someone dies, leaves or respawns.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)

local CombatState = {}

type Undo = () -> ()
type Lock = {
	humanoid: Humanoid,
	root: BasePart,
	tokens: { [any]: number }, -- token -> time when it stops holding
	since: number,
	limit: number, -- the lock as a whole never lasts longer, even when new tokens keep coming
	undo: { Undo },
}
type Ragdoll = {
	humanoid: Humanoid,
	root: BasePart,
	until_: number,
	undo: { Undo },
	anchors: { Undo }, -- undone last: an anchored part cannot change its network owner
}
type Limits = { cone: number, low: number, high: number }

local locks: { [Model]: Lock } = {}
local ragdolls: { [Model]: Ragdoll } = {}

-- Range of each R15 joint in degrees, by name of the moving part. The X axis of the joints points to the right, so the
-- twist is the forward (+) or backward (-) swing of a limb and the cone is the sideways movement.
local LIMITS: { [string]: Limits } = {
	UpperTorso = { cone = 20, low = -40, high = 20 },
	LeftUpperArm = { cone = 85, low = -60, high = 120 },
	RightUpperArm = { cone = 85, low = -60, high = 120 },
	LeftLowerArm = { cone = 15, low = 0, high = 125 },
	RightLowerArm = { cone = 15, low = 0, high = 125 },
	LeftHand = { cone = 25, low = -20, high = 20 },
	RightHand = { cone = 25, low = -20, high = 20 },
	LeftUpperLeg = { cone = 35, low = -25, high = 85 },
	RightUpperLeg = { cone = 35, low = -25, high = 85 },
	LeftLowerLeg = { cone = 6, low = -120, high = 0 },
	RightLowerLeg = { cone = 6, low = -120, high = 0 },
	LeftFoot = { cone = 12, low = -15, high = 15 },
	RightFoot = { cone = 12, low = -15, high = 15 },
}
local OTHER_LIMITS: Limits = { cone = 45, low = -45, high = 45 }

local function bodyOf(character: Model): (Humanoid?, BasePart?)
	local root = character:FindFirstChild("HumanoidRootPart")
	return character:FindFirstChildOfClass("Humanoid"), if root and root:IsA("BasePart") then root else nil
end

local function isPresent(character: Model, humanoid: Humanoid, root: BasePart): boolean
	return humanoid.Health > 0 and root:IsDescendantOf(character) and character:IsDescendantOf(Workspace)
end

-- Writes a property and remembers how to give the old value back. Undone in reverse order.
local function change(undo: { Undo }, object: Instance, property: string, value: any)
	local target = object :: any
	local old = target[property]
	if old == value then
		return
	end
	target[property] = value
	table.insert(undo, function()
		target[property] = old
	end)
end

local function undoAll(undo: { Undo })
	for i = #undo, 1, -1 do
		undo[i]()
	end
	table.clear(undo)
end

local function bodyParts(character: Model): { BasePart }
	local parts = {}
	for _, child in character:GetChildren() do
		if child:IsA("BasePart") then
			table.insert(parts, child)
		end
	end
	return parts
end

local function setOwner(part: BasePart, owner: Player?)
	if part:CanSetNetworkOwnership() then
		part:SetNetworkOwner(owner)
	end
end

-- The usual owner of a character: its player, or the engine's own choice for a dummy.
local function giveBack(character: Model, root: BasePart)
	if not root:IsDescendantOf(Workspace) or not root:CanSetNetworkOwnership() then
		return
	end
	local player = Players:GetPlayerFromCharacter(character)
	if player then
		root:SetNetworkOwner(player)
	else
		root:SetNetworkOwnershipAuto()
	end
end

-- Immobilization ---------------------------------------------------------------------------------------------------

local function unlock(character: Model, lock: Lock)
	locks[character] = nil -- first, so that an error below could never keep the lock alive
	undoAll(lock.undo)
	character:SetAttribute(Config.Attributes.Immobilized, nil)
	giveBack(character, lock.root)
end

-- Holds the character for this token until release(), at most maxTime seconds. Returns false when it has no body.
function CombatState.immobilize(character: Model, token: any, maxTime: number): boolean
	local humanoid, root = bodyOf(character)
	if not humanoid or not root or not isPresent(character, humanoid, root) then
		return false
	end
	local now = Workspace:GetServerTimeNow()
	local current = locks[character]
	if current then
		current.tokens[token] = now + maxTime
		current.limit = math.max(current.limit, maxTime)
		return true
	end
	CombatState.standUp(character)
	local undo: { Undo } = {}
	locks[character] = {
		humanoid = humanoid,
		root = root,
		tokens = { [token] = now + maxTime },
		since = now,
		limit = maxTime,
		undo = undo,
	}
	if humanoid.SeatPart then
		humanoid.Sit = false
	end
	humanoid:UnequipTools()
	-- An anchored part that keeps a velocity drags what it touches.
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	change(undo, root, "Anchored", true)
	change(undo, humanoid, "WalkSpeed", 0)
	change(undo, humanoid, "JumpPower", 0)
	change(undo, humanoid, "JumpHeight", 0)
	change(undo, humanoid, "AutoRotate", false)
	character:SetAttribute(Config.Attributes.Immobilized, true)
	return true
end

-- The token lets go; the character is free once nobody holds it any more.
function CombatState.release(character: Model, token: any)
	local lock = locks[character]
	if not lock or lock.tokens[token] == nil then
		return
	end
	lock.tokens[token] = nil
	if next(lock.tokens) == nil then
		unlock(character, lock)
	end
end

function CombatState.isHeldBy(character: Model, token: any): boolean
	local lock = locks[character]
	return lock ~= nil and lock.tokens[token] ~= nil
end

local function stepLock(character: Model, lock: Lock, now: number)
	local over = now - lock.since >= lock.limit
	if over or not isPresent(character, lock.humanoid, lock.root) then
		unlock(character, lock)
		return
	end
	for token, expires in lock.tokens do
		if now >= expires then
			CombatState.release(character, token)
		end
	end
	if locks[character] and character:FindFirstChildOfClass("Tool") then
		lock.humanoid:UnequipTools() -- a client can still ask to hold a tool
	end
end

-- Ragdoll ------------------------------------------------------------------------------------------------------------

type Joint = { link: Instance, part0: BasePart, part1: BasePart, attachment0: Attachment?, attachment1: Attachment? }

-- Joints between two parts of the body: Motor6D, or AnimationConstraint on upgraded avatars.
local function jointsOf(character: Model): { Joint }
	local joints: { Joint } = {}
	local function add(link: Instance, part0: Instance?, part1: Instance?, attachment0: Attachment?, attachment1: Attachment?)
		if part0 and part1 and part0:IsA("BasePart") and part1:IsA("BasePart") then
			if part0.Parent == character and part1.Parent == character then
				table.insert(joints, {
					link = link, part0 = part0, part1 = part1, attachment0 = attachment0, attachment1 = attachment1,
				})
			end
		end
	end
	for _, item in character:GetDescendants() do
		if item:IsA("Motor6D") and item.Enabled then
			add(item, item.Part0, item.Part1)
		elseif item:IsA("AnimationConstraint") and item.Enabled and item.Attachment0 and item.Attachment1 then
			local a, b = item.Attachment0, item.Attachment1
			add(item, a.Parent, b.Parent, a, b)
		end
	end
	return joints
end

local function newAttachment(part: BasePart, frame: CFrame, made: { Instance }): Attachment
	local attachment = Instance.new("Attachment")
	attachment.Name = "RagdollAttachment"
	attachment.CFrame = frame
	attachment.Parent = part
	table.insert(made, attachment)
	return attachment
end

local function newSocket(joint: Joint, made: { Instance })
	local motor = joint.link
	local socket = Instance.new("BallSocketConstraint")
	if motor:IsA("Motor6D") then
		socket.Attachment0 = newAttachment(joint.part0, motor.C0, made)
		socket.Attachment1 = newAttachment(joint.part1, motor.C1, made)
	else
		socket.Attachment0 = joint.attachment0
		socket.Attachment1 = joint.attachment1
	end
	local limits = LIMITS[joint.part1.Name] or OTHER_LIMITS
	socket.Name = "RagdollSocket"
	socket.LimitsEnabled = true
	socket.UpperAngle = limits.cone
	socket.TwistLimitsEnabled = true
	socket.TwistLowerAngle = limits.low
	socket.TwistUpperAngle = limits.high
	socket.MaxFrictionTorque = Config.Ragdoll.Friction
	socket.Parent = joint.part1
	table.insert(made, socket)
end

-- Parts joined by a socket collide with each other, unlike parts joined by a motor: neighbours, and neighbours of
-- neighbours (thigh and thigh, hip and ribs), must not. The root does not collide at all.
local function separate(joints: { Joint }, root: BasePart, made: { Instance })
	local around: { [BasePart]: { BasePart } } = {}
	local function link(a: BasePart, b: BasePart)
		around[a] = around[a] or {}
		table.insert(around[a], b)
	end
	local function ignore(a: BasePart, b: BasePart)
		if a == root or b == root then
			return
		end
		local pair = Instance.new("NoCollisionConstraint")
		pair.Name = "RagdollNoCollision"
		pair.Part0, pair.Part1 = a, b
		pair.Parent = a
		table.insert(made, pair)
	end
	for _, joint in joints do
		link(joint.part0, joint.part1)
		link(joint.part1, joint.part0)
		ignore(joint.part0, joint.part1)
	end
	for _, parts in around do
		for i = 1, #parts - 1 do
			for k = i + 1, #parts do
				ignore(parts[i], parts[k])
			end
		end
	end
end

-- Sockets that upgraded avatars may already carry, by pair of parts.
local function ownSocket(character: Model, joint: Joint): BallSocketConstraint?
	for _, item in character:GetDescendants() do
		if not item:IsA("BallSocketConstraint") then
			continue
		end
		local end0, end1 = item.Attachment0, item.Attachment1
		if not end0 or not end1 then
			continue
		end
		local a, b = end0.Parent, end1.Parent
		if (a == joint.part0 and b == joint.part1) or (a == joint.part1 and b == joint.part0) then
			return item
		end
	end
	return nil
end

local function loosen(character: Model, root: BasePart, undo: { Undo })
	local made: { Instance } = {}
	table.insert(undo, function() -- runs once the joints hold again
		for _, item in made do
			item:Destroy()
		end
	end)
	local joints = jointsOf(character)
	for _, joint in joints do
		-- The root follows the hips, so it stays a true position for hitboxes. The neck stays stiff: a humanoid
		-- without its neck joint dies.
		local isRoot = joint.part0 == root or joint.part1 == root
		local isNeck = joint.part1.Name == "Head" or joint.part0.Name == "Head"
		if isRoot or isNeck then
			continue
		end
		local own = ownSocket(character, joint)
		if own then
			change(undo, own, "Enabled", true)
		else
			newSocket(joint, made)
		end
		change(undo, joint.link, "Enabled", false)
	end
	separate(joints, root, made)
end

local function throw(character: Model, root: BasePart, velocity: Vector3)
	for _, part in bodyParts(character) do
		part.AssemblyLinearVelocity = velocity
	end
	local flat = Vector3.new(velocity.X, 0, velocity.Z)
	if flat.Magnitude > 0.1 then
		root.AssemblyAngularVelocity = Vector3.yAxis:Cross(flat.Unit) * Config.Ragdoll.Tumble
	end
end

-- Where the character stands: upright, same heading, feet on the ground if there is some at most `reach` studs below
-- the feet. Second result: how far the root has to move.
local function standingFrame(character: Model, humanoid: Humanoid, root: BasePart, reach: number): (CFrame, number)
	local position, look = root.Position, root.CFrame.LookVector
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	params.RespectCanCollide = true
	params.IgnoreWater = true
	local legs = if humanoid.RigType == Enum.HumanoidRigType.R6 then 2 else 0 -- R6: HipHeight does not count the legs
	local height = humanoid.HipHeight + legs + root.Size.Y / 2
	local hit = Workspace:Raycast(position + Vector3.new(0, 1, 0), Vector3.new(0, -height - 1 - reach, 0), params)
	if hit then
		position = Vector3.new(position.X, hit.Position.Y + height, position.Z)
	end
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.05 then -- lying exactly on the back or on the face
		local up = root.CFrame.UpVector
		flat = Vector3.new(up.X, 0, up.Z)
	end
	local frame = CFrame.lookAlong(position, if flat.Magnitude > 0.05 then flat.Unit else Vector3.zAxis)
	return frame, (position - root.Position).Magnitude
end

local function moveRoot(character: Model, root: BasePart, frame: CFrame)
	character:PivotTo(frame * root.CFrame:ToObjectSpace(character:GetPivot()))
end

-- Brings a jumping character down to the ground just below, so that it is not frozen in the middle of the air.
-- A swimmer stays where he is: the ground below him is the bottom of the sea.
function CombatState.land(character: Model, reach: number)
	local humanoid, root = bodyOf(character)
	if not humanoid or not root then
		return
	end
	local frame, distance = standingFrame(character, humanoid, root, reach)
	if distance < 0.5 then
		return
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	local above = root.Position + Vector3.new(0, 30, 0)
	local hit = Workspace:Raycast(above, frame.Position - above, params)
	if not hit or hit.Material ~= Enum.Material.Water then
		moveRoot(character, root, frame)
	end
end

-- Ends the ragdoll now. Safe to call at any moment, for any character.
function CombatState.standUp(character: Model)
	local ragdoll = ragdolls[character]
	if not ragdoll then
		return
	end
	ragdolls[character] = nil
	local humanoid, root = ragdoll.humanoid, ragdoll.root
	local isStanding = isPresent(character, humanoid, root)
	local frame = if isStanding then standingFrame(character, humanoid, root, 0) else nil
	undoAll(ragdoll.undo)
	character:SetAttribute(Config.Attributes.Ragdolled, nil)
	if frame then
		moveRoot(character, root, frame)
		for _, part in bodyParts(character) do
			part.AssemblyLinearVelocity = Vector3.zero
			part.AssemblyAngularVelocity = Vector3.zero
		end
		humanoid:ChangeState(Enum.HumanoidStateType.GettingUp)
		giveBack(character, root)
	end
	undoAll(ragdoll.anchors)
end

-- Lets the body fall for some seconds, thrown with this velocity. Refused while the character is immobilized, which
-- protects someone who is transforming or still held by another aura.
-- A player simulates the physics of his own character, and velocities set by the server on it are ignored or undone.
-- The server therefore becomes the owner of every limb for the time of the ragdoll: the knockback is the same for
-- everybody and a modified client cannot refuse it.
function CombatState.ragdoll(character: Model, seconds: number, velocity: Vector3?): boolean
	local humanoid, root = bodyOf(character)
	if not humanoid or not root or not isPresent(character, humanoid, root) or locks[character] then
		return false
	end
	local until_ = Workspace:GetServerTimeNow() + seconds
	local current = ragdolls[character]
	if current then
		current.until_ = math.max(current.until_, until_)
	else
		local undo: { Undo } = {}
		local anchors: { Undo } = {}
		ragdolls[character] = { humanoid = humanoid, root = root, until_ = until_, undo = undo, anchors = anchors }
		if humanoid.SeatPart then
			humanoid.Sit = false
		end
		humanoid:UnequipTools()
		change(undo, humanoid, "PlatformStand", true)
		change(undo, humanoid, "AutoRotate", false)
		for _, part in bodyParts(character) do
			change(anchors, part, "Anchored", false)
			change(undo, part, "CanCollide", part ~= root)
		end
		loosen(character, root, undo)
		for _, part in bodyParts(character) do
			setOwner(part, nil)
		end
		character:SetAttribute(Config.Attributes.Ragdolled, true)
	end
	if velocity then
		throw(character, root, velocity)
	end
	return true
end

-- Questions and clock --------------------------------------------------------------------------------------------------

function CombatState.isImmobilized(character: Model): boolean
	return locks[character] ~= nil
end

function CombatState.isRagdolled(character: Model): boolean
	return ragdolls[character] ~= nil
end

-- Alive, free and standing: the condition of every attack.
function CombatState.canAct(character: Model): boolean
	local humanoid, root = bodyOf(character)
	if not humanoid or not root or not isPresent(character, humanoid, root) then
		return false
	end
	return locks[character] == nil and ragdolls[character] == nil
end

-- Frees everything this character is in, for a character that is about to disappear.
function CombatState.forget(character: Model)
	local lock = locks[character]
	if lock then
		unlock(character, lock)
	end
	CombatState.standUp(character)
end

function CombatState.step(now: number)
	for character, lock in locks do
		stepLock(character, lock, now)
	end
	for character, ragdoll in ragdolls do
		if now >= ragdoll.until_ or not isPresent(character, ragdoll.humanoid, ragdoll.root) then
			CombatState.standUp(character)
		end
	end
end

return CombatState
