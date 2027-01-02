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
	tokens: { [any]: number }, -- token -> time when it stops holding, released or not
	frame: CFrame, -- the place where the root is kept
	undo: { Undo },
}
type Ragdoll = {
	humanoid: Humanoid,
	root: BasePart,
	until_: number,
	solid: { [BasePart]: boolean }, -- what collides meanwhile: the limbs, not the root
	undo: { Undo },
	anchors: { Undo }, -- undone last: an anchored part cannot change its network owner
}
type Limits = { cone: number, low: number, high: number }

local DRIFT = 1 -- studs a locked character may be away from its place before it is put back
local EDGE = 2 -- studs between the two sides of an edge; less is only a slope or a step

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

-- Alive, in the world, and at a real place. A modified client could give its own body a position that is not a number,
-- and then no distance is ever too far: such a body can neither transform, nor be locked, nor be thrown.
local function isPresent(character: Model, humanoid: Humanoid, root: BasePart): boolean
	return humanoid.Health > 0
		and root:IsDescendantOf(character)
		and character:IsDescendantOf(Workspace)
		and root.Position.Magnitude < math.huge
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

-- Places ---------------------------------------------------------------------------------------------------------------

-- From the ground to the middle of the root, standing. The HipHeight of R6 does not count the legs.
local function standingHeight(humanoid: Humanoid, root: BasePart): number
	local legs = if humanoid.RigType == Enum.HumanoidRigType.R6 then 2 else 0
	return humanoid.HipHeight + legs + root.Size.Y / 2
end

-- Upright, same heading, with the feet on this ground, or at the same height when there is none.
local function uprightFrame(humanoid: Humanoid, root: BasePart, ground: number?): CFrame
	local position, look = root.Position, root.CFrame.LookVector
	if ground then
		position = Vector3.new(position.X, ground + standingHeight(humanoid, root), position.Z)
	end
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 0.05 then -- lying exactly on the back or on the face
		local up = root.CFrame.UpVector
		flat = Vector3.new(up.X, 0, up.Z)
	end
	return CFrame.lookAlong(position, if flat.Magnitude > 0.05 then flat.Unit else Vector3.zAxis)
end

-- Height of the ground at most `reach` studs below the feet: under the middle of the body, or else the edge on which it
-- stands with one side only.
local function groundBelow(character: Model, humanoid: Humanoid, root: BasePart, reach: number): number?
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { character }
	params.RespectCanCollide = true
	params.IgnoreWater = true
	local height = standingHeight(humanoid, root)
	local middle = Workspace:Raycast(root.Position + Vector3.yAxis, Vector3.new(0, -height - reach - 1, 0), params)
	local ground = if middle then middle.Position.Y else -math.huge
	if ground < root.Position.Y - height - 0.5 then
		local foot = Vector3.new(root.Size.X * 0.9, 0.2, root.Size.Z * 0.9) -- a little less, not to scrape a wall
		local side = Workspace:Blockcast(uprightFrame(humanoid, root, nil), foot, Vector3.new(0, -height - reach, 0), params)
		if side and side.Position.Y > ground + EDGE then
			return side.Position.Y
		end
	end
	return if middle then ground else nil
end

-- Height of the sea at this place, seen from far above: a ray that starts under water does not find the surface.
local function waterLevel(at: Vector3): number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { Workspace.Terrain }
	local hit = Workspace:Raycast(at + Vector3.new(0, 200, 0), Vector3.new(0, -400, 0), params)
	return if hit and hit.Material == Enum.Material.Water then hit.Position.Y else -math.huge
end

local function moveRoot(character: Model, root: BasePart, frame: CFrame)
	character:PivotTo(frame * root.CFrame:ToObjectSpace(character:GetPivot()))
end

-- Brings a jumping character down to the ground at most `reach` studs below the feet, so that it is not frozen in the
-- middle of the air. A swimmer stays where he is. Returns false for somebody higher than that, above ground or sea.
function CombatState.land(character: Model, reach: number): boolean
	local humanoid, root = bodyOf(character)
	if not humanoid or not root or not isPresent(character, humanoid, root) then
		return false
	end
	local feet, water = root.Position.Y - standingHeight(humanoid, root), waterLevel(root.Position)
	if water > feet then
		return true
	end
	local ground = groundBelow(character, humanoid, root, reach)
	if not ground or ground < water then
		return false
	end
	if math.abs(ground - feet) > 0.5 then
		moveRoot(character, root, uprightFrame(humanoid, root, ground))
	end
	return true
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
		return true
	end
	CombatState.standUp(character)
	local undo: { Undo } = {}
	locks[character] = {
		humanoid = humanoid,
		root = root,
		tokens = { [token] = now + maxTime },
		frame = root.CFrame,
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

-- Every token lets go at once.
function CombatState.free(character: Model)
	local lock = locks[character]
	if lock then
		unlock(character, lock)
	end
end

function CombatState.isHeldBy(character: Model, token: any): boolean
	local lock = locks[character]
	return lock ~= nil and lock.tokens[token] ~= nil
end

local function stepLock(character: Model, lock: Lock, now: number)
	if not isPresent(character, lock.humanoid, lock.root) then
		unlock(character, lock)
		return
	end
	for token, expires in lock.tokens do
		if now >= expires then
			CombatState.release(character, token)
		end
	end
	if not locks[character] then
		return
	end
	if character:FindFirstChildOfClass("Tool") then
		lock.humanoid:UnequipTools() -- a client can still ask to hold a tool
	end
	-- Moved all the same: by the script that brings lost swimmers back to a spawn, or by the last message of a client
	-- that did not know yet that it no longer owns the body.
	if (lock.root.Position - lock.frame.Position).Magnitude > DRIFT then
		moveRoot(character, lock.root, lock.frame)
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
-- neighbours (thigh and thigh, hip and ribs), must not. Nor must the root, which fills the torso: it does not collide
-- during the ragdoll, but the humanoid makes it solid again for an instant (see keepSolid).
local function separate(joints: { Joint }, root: BasePart, made: { Instance })
	local around: { [BasePart]: { BasePart } } = {}
	local function link(a: BasePart, b: BasePart)
		around[a] = around[a] or {}
		table.insert(around[a], b)
	end
	local function ignore(a: BasePart, b: BasePart)
		local pair = Instance.new("NoCollisionConstraint")
		pair.Name = "RagdollNoCollision"
		pair.Part0, pair.Part1 = a, b
		pair.Parent = a
		table.insert(made, pair)
	end
	for _, joint in joints do
		link(joint.part0, joint.part1)
		link(joint.part1, joint.part0)
		if joint.part0 ~= root and joint.part1 ~= root then
			ignore(joint.part0, joint.part1)
		end
	end
	for part, parts in around do
		if part ~= root then
			ignore(root, part)
		end
		for i = 1, #parts - 1 do
			for k = i + 1, #parts do
				if parts[i] ~= root and parts[k] ~= root then
					ignore(parts[i], parts[k])
				end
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

local function loosen(character: Model, root: BasePart, joints: { Joint }, undo: { Undo })
	local made: { Instance } = {}
	table.insert(undo, function() -- runs once the joints hold again
		for _, item in made do
			item:Destroy()
		end
	end)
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

-- The humanoid writes the collisions of its parts (head and torso only) each time it enters a state, so also when it
-- notices PlatformStand, one step after ragdoll(): without this the limbs would sink into the ground.
local function keepSolid(ragdoll: Ragdoll)
	for part, isSolid in ragdoll.solid do
		if part.CanCollide ~= isSolid then
			part.CanCollide = isSolid
		end
	end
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

-- Ends the ragdoll now. Safe to call at any moment, for any character.
function CombatState.standUp(character: Model)
	local ragdoll = ragdolls[character]
	if not ragdoll then
		return
	end
	ragdolls[character] = nil
	local humanoid, root = ragdoll.humanoid, ragdoll.root
	local isStanding = isPresent(character, humanoid, root)
	local frame: CFrame? = nil
	if isStanding then
		frame = uprightFrame(humanoid, root, groundBelow(character, humanoid, root, 0))
	end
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
		local solid: { [BasePart]: boolean } = {}
		ragdolls[character] = { humanoid = humanoid, root = root, until_ = until_, solid = solid, undo = undo, anchors = anchors }
		if humanoid.SeatPart then
			humanoid.Sit = false
		end
		humanoid:UnequipTools()
		change(undo, humanoid, "PlatformStand", true)
		change(undo, humanoid, "AutoRotate", false)
		-- Only what a joint moves is solid: the root and the invisible boxes that the avatar settings may add are not.
		local joints = jointsOf(character)
		for _, joint in joints do
			solid[joint.part0], solid[joint.part1] = true, true
		end
		solid[root] = false
		for _, part in bodyParts(character) do
			solid[part] = solid[part] == true
			change(anchors, part, "Anchored", false)
			change(undo, part, "CanCollide", solid[part])
		end
		loosen(character, root, joints, undo)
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
	CombatState.free(character)
	CombatState.standUp(character)
end

function CombatState.step(now: number)
	for character, lock in locks do
		stepLock(character, lock, now)
	end
	for character, ragdoll in ragdolls do
		if now >= ragdoll.until_ or not isPresent(character, ragdoll.humanoid, ragdoll.root) then
			CombatState.standUp(character)
		else
			keepSolid(ragdoll)
		end
	end
end

return CombatState
