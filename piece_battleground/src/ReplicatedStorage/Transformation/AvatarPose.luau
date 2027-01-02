--!strict
-- The first second, on the avatar of the player (R15): it stops, leans, throws its head back and bites its left forearm.
-- The pose is laid over the running animations: the Animator writes the joints just before PreSimulation, we write after it.
-- Works with both kinds of R15 joints: Motor6D and AnimationConstraint (same maths, the attachments play the part of C0 and C1).
local RunService = game:GetService("RunService")

local Timeline = require(script.Parent.Timeline)
local Poses = require(script.Parent.Poses)

local AvatarPose = {}
AvatarPose.__index = AvatarPose

local v = Vector3.new
local rad, max, clamp = math.rad, math.max, math.clamp
local smooth = Timeline.smooth

type Joint = { item: any, c0: CFrame, c1: CFrame, parent: string }
export type AvatarPose = typeof(setmetatable(
	{} :: {
		joints: { [string]: Joint },
		sizes: { [string]: Vector3 },
		wanted: { [string]: CFrame }, -- Transform of each joint
		places: { [string]: CFrame }, -- of each part, seen from the HumanoidRootPart
		share: number,
		leg: number,
		pose: Poses.Pose,
		link: RBXScriptConnection?,
	},
	AvatarPose
))

local function frame(a: Vector3): CFrame -- (lean forward, turn left, tilt right) in degrees
	return CFrame.Angles(0, rad(a.Y), 0) * CFrame.Angles(-rad(a.X), 0, 0) * CFrame.Angles(0, 0, -rad(a.Z))
end

-- Turn of a limb part (hanging along -Y at rest) so that it points along `way` and bends around `across`.
local function limb(way: Vector3, across: Vector3, rest: Vector3): CFrame
	local x = across - way * across:Dot(way)
	x = if x.Magnitude > 1e-3 then x.Unit else way:Cross(v(0.1, 0.2, 0.97)).Unit
	return CFrame.fromMatrix(Vector3.zero, x, way, x:Cross(way)) * CFrame.fromMatrix(Vector3.zero, rest, v(0, -1, 0), rest:Cross(v(0, -1, 0))):Inverse()
end

function AvatarPose.new(character: Model): AvatarPose
	local joints: { [string]: Joint } = {}
	local sizes: { [string]: Vector3 } = {}
	for _, item in character:GetDescendants() do
		if item:IsA("Motor6D") then
			local a, b = item.Part0, item.Part1
			if a and b and b.Parent == character then
				joints[b.Name] = { item = item, c0 = item.C0, c1 = item.C1, parent = a.Name }
			end
		elseif item:IsA("AnimationConstraint") then
			local a, b = item.Attachment0, item.Attachment1
			if a and b and a.Parent and b.Parent and b.Parent.Parent == character then
				joints[b.Parent.Name] = { item = item, c0 = a.CFrame, c1 = b.CFrame, parent = a.Parent.Name }
			end
		elseif item:IsA("BasePart") and item.Parent == character then
			sizes[item.Name] = item.Size
		end
	end
	local knee, ankle = joints.LeftLowerLeg, joints.LeftFoot
	local self: AvatarPose = setmetatable({
		joints = joints,
		sizes = sizes,
		wanted = {},
		places = {},
		share = 0,
		leg = if knee and ankle then (joints.LeftUpperLeg.c1.Position - knee.c0.Position).Magnitude + (knee.c1.Position - ankle.c0.Position).Magnitude else 1.7,
		pose = Poses.new(),
		link = nil,
	}, AvatarPose) :: any
	if joints.UpperTorso and joints.LowerTorso and joints.Head then -- anything else than an R15 body keeps its own animation
		self.link = RunService.PreSimulation:Connect(function()
			self:_write()
		end)
	end
	return self
end

-- Turns a part to `turn` (seen from the HumanoidRootPart) and remembers where that puts it.
function AvatarPose._turn(self: AvatarPose, name: string, turn: CFrame, shift: Vector3?)
	local joint = self.joints[name]
	if not joint then
		return
	end
	local parent = self.places[joint.parent] or CFrame.identity
	local base = parent * joint.c0
	local transform = base.Rotation:Inverse() * turn * joint.c1.Rotation
	if shift then
		transform += base:VectorToObjectSpace(shift)
	end
	self.wanted[name] = transform
	self.places[name] = base * transform * joint.c1:Inverse()
end

-- A limb of two parts whose end must reach a point. `side` chooses where the elbow or the knee goes.
function AvatarPose._reach(self: AvatarPose, upper: string, lower: string, target: Vector3, long: number, side: Vector3, hinge: Vector3, share: number, free: { Vector3 }?)
	local first, second = self.joints[upper], self.joints[lower]
	if not first or not second then
		return
	end
	local joint = (self.places[first.parent] or CFrame.identity) * first.c0.Position
	local bone = second.c0.Position - first.c1.Position
	local a, b = math.abs(bone.Y), long
	local offset = v(bone.X, 0, bone.Z) -- the arm is modelled beside its joint
	local turn = CFrame.identity
	local d1, d2, across = v(0, -1, 0), v(0, -1, 0), hinge
	local shift: Vector3? = nil
	for _ = 1, 4 do
		local start = joint + turn * offset
		local way = target - start
		local far = clamp(way.Magnitude, math.abs(a - b) + 0.03, a + b - 0.01)
		local along = way.Unit
		local out = side - along * side:Dot(along)
		out = if out.Magnitude > 1e-3 then out.Unit else v(0, 0, -1)
		local near = (a * a - b * b + far * far) / (2 * far)
		local corner = start + along * near + out * math.sqrt(max(a * a - near * near, 0))
		d1, d2 = (corner - start).Unit, (start + along * far - corner).Unit
		if free then -- part of the way between the free movement and the exact contact
			d1, d2 = free[1].Unit:Lerp(d1, share).Unit, free[2].Unit:Lerp(d2, share).Unit
		end
		across = d1:Cross(d2)
		across = if across.Magnitude > 1e-3 then across.Unit else turn * hinge
		turn = limb(d1, across, hinge)
		local gap = way.Magnitude - (a + b - 0.01)
		shift = if gap > 0 then along * (math.min(gap, 0.3) * share) else nil -- too short: the shoulder gives a little
	end
	self:_turn(upper, turn, if free then shift else nil)
	self:_turn(lower, limb(d2, across, hinge))
end

function AvatarPose.Update(self: AvatarPose, t: number)
	if not self.link then
		return
	end
	t = clamp(t, 0, Timeline.SWAP)
	self.share = smooth(0, 0.16, t)
	local pose, places, joints, leg = self.pose, self.places, self.joints, self.leg
	for name, track in Poses.Avatar do
		pose[name] = Poses.read(track, t)
	end
	Poses.tremble(pose, t, 0.5 * smooth(0.1, 0.25, t) * (1 - smooth(0.28, 0.4, t)) + 1.1 * smooth(0.7, 0.78, t))
	places.HumanoidRootPart = CFrame.identity
	self:_turn("LowerTorso", frame(pose.Hips), pose.Root * leg)
	self:_turn("UpperTorso", frame(pose.Chest))
	self:_turn("Head", frame(pose.Head))

	local head, thick = self.sizes.Head or v(1.2, 1.2, 1.2), (self.sizes.LeftLowerArm or v(0.6, 1, 0.6)).X
	local mouth = places.Head * v(0, -0.2 * head.Y, -0.46 * head.Z - 0.3 * thick)
	local elbow: Joint?, wrist: Joint? = joints.LeftLowerArm, joints.LeftHand
	local long = if elbow and wrist then math.abs(elbow.c1.Y - wrist.c0.Y) else 0.75
	self:_reach("LeftUpperArm", "LeftLowerArm", mouth, long * pose.Bite.Y, v(-0.75, 0.1, -0.5), v(1, 0, 0), pose.Bite.X, { pose.LArm, pose.LFore })
	local across = pose.RArm:Cross(pose.RFore).Unit
	self:_turn("RightUpperArm", limb(pose.RArm.Unit, across, v(1, 0, 0)))
	self:_turn("RightLowerArm", limb(pose.RFore.Unit, across, v(1, 0, 0)))

	-- feet: where they stand without any pose, plus a step; each one is lifted while it moves
	for _, side in { "Right", "Left" } do
		local right = side == "Right"
		local root: Joint?, hip: Joint? = joints.LowerTorso, joints[side .. "UpperLeg"]
		local knee: Joint?, foot: Joint? = joints[side .. "LowerLeg"], joints[side .. "Foot"]
		if root and hip and knee and foot then
			local long2 = math.abs(knee.c1.Y - foot.c0.Y)
			local rest = root.c0.Position - root.c1.Position + hip.c0.Position - hip.c1.Position + knee.c0.Position - knee.c1.Position + foot.c0.Position
			local step: Vector3 = if right then pose.RFoot else pose.LFoot
			local sole: Vector3 = if right then pose.RSole else pose.LSole
			local lift = math.sin(math.pi * (if right then smooth(0.26, 0.46, t) else smooth(0.36, 0.54, t))) * 0.1
			local heel = math.sin(rad(sole.X)) * (self.sizes[side .. "Foot"] or v(1, 0.3, 1)).Z * 0.35
			local target = rest + v(step.X, step.Y + lift, step.Z) * leg + v(0, heel, 0)
			self:_reach(side .. "UpperLeg", side .. "LowerLeg", target, long2, if right then pose.RKnee else pose.LKnee, v(-1, 0, 0), 1)
			self:_turn(side .. "Foot", frame(sole))
		end
	end
	self.wanted.LeftHand = CFrame.identity
	self.wanted.RightHand = CFrame.identity
end

function AvatarPose._write(self: AvatarPose)
	local share = self.share
	if share <= 0 then
		return
	end
	for name, transform in self.wanted do
		local joint = self.joints[name]
		if joint then
			joint.item.Transform = if share >= 1 then transform else joint.item.Transform:Lerp(transform, share)
		end
	end
end

function AvatarPose.Destroy(self: AvatarPose)
	if not self.link then
		return
	end
	self.link:Disconnect()
	self.link = nil
	for name in self.wanted do -- the Animator takes over at the next frame; a joint it does not animate must not stay bent
		local joint = self.joints[name]
		if joint then
			joint.item.Transform = CFrame.identity
		end
	end
end

return AvatarPose
