--!strict
-- The body of the fighter: a copy of the imported model, posed by code on every client. Poses.luau says what to do, this file turns
-- it into Bone.Transform. All the maths happen in "design space": right +X, up +Y, forward -Z, feet on y = 0, 9.4 units high at rest,
-- whatever turn, size or bone axes the importer chose. A pose is then a rigid move ("skin") from the rest body to the posed body,
-- one per bone name: bones that exist several times (one set in each mesh) all receive the same one.
--
-- One set of bones can serve every mesh, but Roblox only lets a mesh use the bones of another part while the two are joined, inside
-- the same model and the same assembly (two anchored parts are two assemblies). So one part carries all the others with welds: the one
-- that holds the bones, usually the RootPart made by the importer. It alone is anchored, and it is placed from HumanoidRootPart.CFrame
-- once per frame, before rendering: same frame, no lag, and nothing that can ever act on the player.
local Workspace = game:GetService("Workspace")

local Config = require(script.Parent.Config)
local Timeline = require(script.Parent.Timeline)
local Poses = require(script.Parent.Poses)
local Strikes = require(script.Parent.Strikes)
local KongGun = require(script.Parent.Attacks.KongGun)

local Rig = {}
Rig.__index = Rig

export type Motion = { speed: number, forward: number, right: number, vertical: number, grounded: boolean }

local v = Vector3.new
local clamp, max, min, rad = math.clamp, math.max, math.min, math.rad
local smooth = Timeline.smooth

-- ------------------------------------------------------------------ facts about the mesh, in design space
local NEEDED = { "LowerTorso", "UpperTorso", "Head", "RightUpperArm", "RightLowerArm", "RightHand", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperLeg", "RightLowerLeg", "RightFoot", "LeftUpperLeg", "LeftLowerLeg", "LeftFoot" }
local REST_PELVIS_HEIGHT = 2.47831
local REST_SHOULDERS = v(2.62, -1.97, -0.13) -- left shoulder to right shoulder
-- The body was modelled in the middle of a jump: these are the directions its trunk, head and feet have at rest.
local function axes(right: Vector3, back: Vector3): CFrame
	local x = right.Unit
	local y = back:Cross(x).Unit
	return CFrame.fromMatrix(Vector3.zero, x, y, x:Cross(y))
end
local REST_HIPS = axes(v(0.9925, -0.09, 0.02), v(0.0121, 0.3166, 0.9485))
local REST_CHEST = axes(v(0.9972, 0.0663, -0.0348), v(0.0121, 0.3166, 0.9485))
local REST_HEAD = axes(v(0.9428, -0.2773, 0.185), v(-0.0743, 0.3661, 0.9276))
local HEAD_CENTRE = v(0.22, 6.14, -1.58)
local REST_SOLE = {
	Right = axes(v(1, -0.09, -0.03), v(0.065, 0.455, 0.888)),
	Left = axes(v(0.82, 0.55, 0.14), v(-0.365, 0.32, 0.874)),
}
-- What touches the ground, seen from the ankle, foot flat: heel, ball, toes.
local HEEL, BALL, TOES = v(0, -0.26, 0.22), v(0, -0.26, -0.45), v(0, -0.27, -0.74)
local MOUTH = v(0.1, 5.7, -1.86)
local FOREARM = 0.72 -- thickness of the forearm at its final size
local FIST_LENGTH = 0.95 -- wrist to the middle of the fist
local FIST_FRONT = 1.78 -- wrist of the left one to its front, whether the arm goes straight ahead or up to 40 degrees aside
local SHORTEST = 0.08 -- a forearm is never shorter than this share of its length
local SUNK = 0.35 -- an arm this short or shorter, as a share of its length, is completely rammed into itself
local ROUND = 1.6 -- what the upper arm gains in thickness then: a ball
local SLIDE = 0.3 -- the thickest part of its muscles, in the middle, moves towards the shoulder by this share of what it loses
local THINNING = 0.2 -- a stretched arm loses little: twice as long, it is 13 % thinner
local STIFF = 1.3 -- from this length on, it does not lag behind the body any more: it is perfectly straight
local LIFT: { [string]: number } = { Right = 0.0148, Left = 0.9313 } -- how much each shoulder was modelled raised, 0 to 1

local SWINGS = { "RArm", "RFore", "LArm", "LFore" }
local STRIKE_MELT, STOP_MELT = 0.08, 0.2 -- seconds: what is left of the movement before a hit, and of an attack that was interrupted
local FARTHEST, CLOSING = 16, 100 -- studs: a wall further than this is no wall; studs per second: how fast its place can change
local WAITING = 0.3 -- phase of the bounce, 0 to 1, at which it waits while an attack hides it, until it is time to come down

-- The special attacks, by id of Config.Attacks. Seconds after the start: it covers the whole body, his toes are back on the ground.
type Attack = { apply: (age: number, pose: Poses.Pose, room: number?) -> boolean, enter: number, land: number }
local ATTACKS: { [string]: Attack } = {
	KongGun = { apply = KongGun.apply, enter = Config.Attacks.KongGun.Enter, land = Config.Attacks.KongGun.Land },
}

-- ------------------------------------------------------------------ small maths
local function frame(a: Vector3): CFrame -- (lean forward, turn left, tilt right) in degrees
	return CFrame.Angles(0, rad(a.Y), 0) * CFrame.Angles(-rad(a.X), 0, 0) * CFrame.Angles(0, 0, -rad(a.Z))
end

-- The shortest rotation that brings the unit vector a onto the unit vector b.
local function swing(a: Vector3, b: Vector3): CFrame
	local w = 1 + a:Dot(b)
	if w < 1e-4 then
		local side = if math.abs(a.X) < 0.8 then v(1, 0, 0) else v(0, 1, 0)
		return CFrame.fromAxisAngle(a:Cross(side).Unit, math.pi)
	end
	local c = a:Cross(b)
	local k = 1 / math.sqrt(c:Dot(c) + w * w)
	return CFrame.new(0, 0, 0, c.X * k, c.Y * k, c.Z * k, w * k)
end

-- The same as an axis whose length is the angle: it can be taken in part, so that an arm swings round evenly instead of rushing through
-- the middle of its way.
local function arc(a: Vector3, b: Vector3): Vector3
	local across, along = a.Unit:Cross(b.Unit), a.Unit:Dot(b.Unit)
	local s = across.Magnitude
	if s < 1e-4 then
		return if along > 0 then Vector3.zero else a:Cross(if math.abs(a.Unit.X) < 0.8 then v(1, 0, 0) else v(0, 1, 0)).Unit * math.pi
	end
	return across * (math.atan2(s, along) / s)
end
local function swung(a: Vector3, by: Vector3): Vector3
	local angle = by.Magnitude
	return if angle < 1e-5 then a else CFrame.fromAxisAngle(by / angle, angle):VectorToWorldSpace(a)
end

-- Axes of a limb that bends like a hinge: y along the limb, x across.
local function hinge(along: Vector3, across: Vector3): CFrame
	local x = across - along * across:Dot(along)
	x = if x.Magnitude > 1e-4 then x.Unit else along:Cross(v(0.3, 0.2, 0.93)).Unit
	return CFrame.fromMatrix(Vector3.zero, x, along, x:Cross(along))
end

local function about(pivot: Vector3, rotation: CFrame, rest: Vector3): CFrame -- turns the rest body around a joint and carries the joint to pivot
	return CFrame.new(pivot) * rotation * CFrame.new(-rest)
end

-- ------------------------------------------------------------------ overlap: something heavy held by a spring, in world space
type Spring = { place: Vector3?, last: Vector3, velocity: Vector3, offset: Vector3 }
local function spring(): Spring
	return { place = nil, last = Vector3.zero, velocity = Vector3.zero, offset = Vector3.zero }
end
local FASTEST = 32 -- studs per second: a faster body (a long fall) takes its loose parts along, so that they do not whip when it stops
local function follow(s: Spring, anchor: Vector3, frequency: number, damping: number, dt: number, most: number): Vector3 -- most: it is never further away
	local place = s.place
	if not place or (anchor - s.last).Magnitude > 12 then -- first frame, teleport
		s.place, s.last, s.velocity, s.offset = anchor, anchor, Vector3.zero, Vector3.zero
		return Vector3.zero
	end
	if dt > 0 then
		local d, k = 2 * damping * frequency * dt, frequency * frequency * dt
		local moved = anchor - s.last
		if moved.Magnitude > FASTEST * dt then
			local taken = moved * (1 - FASTEST * dt / moved.Magnitude)
			place += taken
			moved -= taken
		end
		s.velocity = (s.velocity - s.offset * k + moved * (d / dt) + moved * k) / (1 + d + k * dt) -- implicit: stable at any frame rate
		local offset = place + s.velocity * dt - anchor
		if offset.Magnitude > most then
			offset = offset.Unit * most
			s.velocity = moved / dt
		end
		s.place, s.last, s.offset = anchor + offset, anchor, offset
	end
	return s.offset
end

-- ------------------------------------------------------------------ reading the import
type Link = { name: string, parent: string?, anchor: Vector3, rest: CFrame, inverse: CFrame, bones: { Bone } } -- bones that share name, parent and rest place; anchor: rest place of the parent
type Ring = { centre: string, names: { string }, middle: Vector3, arms: { Vector3 } }

local RINGS = { -- centre bone -> volume bones
	{ "UpperTorso", "TorsoVolume", 3 },
	{ "RightUpperArm", "RightArmVolume", 3 },
	{ "LeftUpperArm", "LeftArmVolume", 3 },
	{ "RightHand", "RightFist", 4 },
	{ "LeftHand", "LeftFist", 4 },
	{ "RightUpperLeg", "RightLegVolume", 3 },
	{ "LeftUpperLeg", "LeftLegVolume", 3 },
} :: { { any } }

type Coat = { kind: string, painted: BasePart?, bare: BasePart? }
local COATS = { -- kind, painted mesh, its twin in bare skin just below
	{ "arms", "Arm_R_Transformed", "Arm_R_Bare" },
	{ "arms", "Arm_L_Transformed", "Arm_L_Bare" },
	{ "legs", "Leg_R_Transformed", "Leg_R_Bare" },
	{ "legs", "Leg_L_Transformed", "Leg_L_Bare" },
	{ "marks", "Body_Torso", "Torso_Bare" },
}
local isBare: { [string]: boolean } = {}
for _, info in COATS do
	isBare[info[3]] = true
end

local function restWorld(bone: Instance): CFrame? -- rest place in the world, without any Transform
	local parent = bone.Parent
	if not parent then
		return nil
	elseif parent:IsA("BasePart") then
		return parent.CFrame * (bone :: Bone).CFrame
	elseif parent:IsA("Bone") then
		local base = restWorld(parent)
		return if base then base * (bone :: Bone).CFrame else nil
	end
	return (bone :: Bone).CFrame
end

local function near(a: CFrame, b: CFrame): boolean
	return (a.Position - b.Position).Magnitude < 2e-3 and a.XVector:Dot(b.XVector) > 0.99999 and a.YVector:Dot(b.YVector) > 0.99999
end

type Import = { rest: { [string]: Vector3 }, links: { Link }, parts: { BasePart }, base: BasePart, place: CFrame, scale: number } -- base: the part that carries the others, resting at place
local function read(model: Model): (Import?, string?)
	local first: { [string]: CFrame } = {}
	local found: { { bone: Bone, world: CFrame } } = {}
	local parts: { BasePart } = {}
	local held: { [Instance]: number } = {} -- part -> how many bones it holds
	for _, item in model:GetDescendants() do
		if item:IsA("Bone") then
			local world, holder = restWorld(item), item:FindFirstAncestorWhichIsA("BasePart")
			if world and holder then
				table.insert(found, { bone = item, world = world })
				first[item.Name] = first[item.Name] or world
				held[holder] = (held[holder] or 0) + 1
			end
		elseif item:IsA("BasePart") then
			table.insert(parts, item)
		end
	end
	for _, name in NEEDED do
		if not first[name] then
			return nil, name
		end
	end
	local base = parts[1]
	for _, part in parts do
		local more = (held[part] or 0) - (held[base] or 0)
		if more > 0 or (more == 0 and isBare[base.Name]) then -- a bare twin is the last choice: it goes once it is covered
			base = part
		end
	end
	-- upright axis from the root to the pelvis, facing from the shoulders
	local pelvis = first.LowerTorso.Position
	local up = Vector3.yAxis
	if first.Root and (pelvis - first.Root.Position).Magnitude > 1e-3 then
		local axis = (pelvis - first.Root.Position).Unit
		up = if axis.Y > 0.9986 then up else axis
	end
	local across = first.RightUpperArm.Position - first.LeftUpperArm.Position
	local flat = across - up * across:Dot(up)
	if flat.Magnitude < 1e-3 then
		return nil, "RightUpperArm"
	end
	local scale = across.Magnitude / REST_SHOULDERS.Magnitude
	local right = flat.Unit
	local origin = CFrame.fromMatrix(pelvis - up * REST_PELVIS_HEIGHT * scale, right, up, right:Cross(up)) * CFrame.Angles(0, math.atan2(REST_SHOULDERS.Z, REST_SHOULDERS.X), 0)
	local toDesign = origin:Inverse()
	local function design(world: CFrame): CFrame
		local c = toDesign * world
		return c.Rotation + c.Position / scale
	end

	local rest: { [string]: Vector3 } = {}
	local links: { Link } = {}
	for _, item in found do
		local bone, name = item.bone, item.bone.Name
		local place = design(item.world)
		rest[name] = rest[name] or place.Position
		local parent = bone.Parent
		while parent and parent:IsA("Bone") and not table.find(NEEDED, parent.Name) and not rest[parent.Name] do
			parent = parent.Parent
		end
		local above = if parent and parent:IsA("Bone") then parent.Name else nil
		local group: Link? = nil
		for _, link in links do
			if link.name == name and link.parent == above and near(link.rest, place) then
				group = link
				break
			end
		end
		if group then
			table.insert(group.bones, bone)
		else
			table.insert(links, { name = name, parent = above, anchor = if above then rest[above] else Vector3.zero, rest = place, inverse = place:Inverse(), bones = { bone } })
		end
	end
	return { rest = rest, links = links, parts = parts, base = base, place = design(base.CFrame), scale = scale }, nil
end

-- ------------------------------------------------------------------ the body
-- Size of each muscle group before the growth, as a share of the final one. Forearms have no volume bones: thin arms and fists around
-- them would make clubs, so the arms start almost full and swell past their size when the air goes through.
local SLIM = { torso = 0.66, arms = 0.94, fists = 0.56, legs = 0.72 }

export type Rig = typeof(setmetatable(
	{} :: {
		model: Model,
		root: BasePart,
		humanoid: Humanoid?,
		rest: { [string]: Vector3 },
		links: { Link },
		parts: { BasePart },
		base: BasePart, -- carries the other parts
		place: CFrame, -- of the base, at rest
		unit: number, -- ScaleTo value that gives the design size
		size: number, -- current size, 1 = final
		applied: number, -- size the meshes really have
		rings: { [string]: Ring },
		coats: { Coat },
		coat: { [string]: number },
		skin: { [string]: CFrame },
		points: { [string]: Vector3 },
		dirs: { [string]: Vector3 },
		springs: { [string]: Spring },
		grown: { torso: number, rightArm: number, leftArm: number, rightFist: number, leftFist: number, legs: number },
		pose: Poses.Pose, -- what the body shows
		calm: Poses.Pose, -- the same without the running hit or attack
		other: Poses.Pose,
		gap: Poses.Pose,
		gapAge: number,
		strike: number, -- hit that is running, 1 to 4; 0: none
		attack: string, -- special attack that is running, "": none; never together with a hit
		strikeAge: number, -- of the hit or of the attack
		strikeGap: Poses.Pose, -- what the body showed before the hit or the attack began or was stopped, melting away
		strikeGapAge: number,
		strikeGapFrom: number,
		strikeMelt: number, -- seconds it takes
		strikeSwing: boolean, -- the arms swing round meanwhile: an attack is further from what he was doing than a hit
		mode: string,
		beat: number,
		phase: number, -- of the bounce: a whole number at each touch of the ground
		speed: number,
		share: number, -- of the movement in the pose, 0 = he stays where he is
		run: number, -- of the long bounds in the movement
		way: Vector3,
		airTime: number,
		falling: number,
		force: number, -- of the last landing, 0 to 1
		wait: number,
		shown: number,
		present: boolean,
		landed: number,
		ground: CFrame,
		room: number, -- studs from the middle of the body straight ahead to a wall, written from outside before each update; math.huge: none
		wall: number, -- the same as the attack sees it: a wall that appears or goes away is there little by little
		dead: boolean,
	},
	Rig
))

local function facts(rest: { [string]: Vector3 })
	local dirs: { [string]: Vector3 } = {}
	for _, side in { "Right", "Left" } do
		dirs[side .. "Arm"] = (rest[side .. "LowerArm"] - rest[side .. "UpperArm"]).Unit
		dirs[side .. "Fore"] = (rest[side .. "Hand"] - rest[side .. "LowerArm"]).Unit
		dirs[side .. "Thigh"] = (rest[side .. "LowerLeg"] - rest[side .. "UpperLeg"]).Unit
		dirs[side .. "Shin"] = (rest[side .. "Foot"] - rest[side .. "LowerLeg"]).Unit
		dirs[side .. "Knee"] = dirs[side .. "Thigh"]:Cross(dirs[side .. "Shin"]).Unit
	end
	dirs.LeftElbow = dirs.LeftArm:Cross(dirs.LeftFore).Unit
	local rings: { [string]: Ring } = {}
	for _, info in RINGS do
		local centre, prefix, count = info[1] :: string, info[2] :: string, info[3] :: number
		local names, sum = {}, Vector3.zero
		for i = 1, count do
			local place = rest[prefix .. i]
			if place then
				table.insert(names, prefix .. i)
				sum += place
			end
		end
		if #names == count then
			-- three bones: a ring around the limb, which swells from its own middle; four bones: a fist, which swells from the wrist
			local middle = if count == 3 then sum / count else rest[centre]
			local arms = {}
			for i, name in names do
				arms[i] = rest[name] - middle
			end
			rings[prefix] = { centre = centre, names = names, middle = middle, arms = arms }
		end
	end
	return dirs, rings
end

function Rig.new(template: Model, character: Model): Rig?
	local root = character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end
	local model = template:Clone()
	for _, item in model:GetDescendants() do
		if item:IsA("JointInstance") or item:IsA("WeldConstraint") or item:IsA("Constraint") or item:IsA("LuaSourceContainer") or item:IsA("Humanoid") or item:IsA("Animator") then
			item:Destroy() -- an Animator would overwrite the bones; the links between the parts are made again below
		end
	end
	local import, missing = read(model)
	if not import then
		warn(`[Transformation] Le modèle « {template.Name} » n'est pas utilisable : os « {missing} » introuvable. Réimportez le FBX avec son squelette.`)
		model:Destroy()
		return nil
	end
	local seen: Import = import
	local base, look = seen.base, Config.Look
	for _, part in seen.parts do
		part.Anchored = part == base
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = false
		part.Massless = true
		part.LocalTransparencyModifier = 1
		if part ~= base then
			local weld = Instance.new("Weld")
			weld.C0 = base.CFrame:ToObjectSpace(part.CFrame)
			weld.Part0, weld.Part1 = base, part
			weld.Parent = part
		end
		local paint = part:FindFirstChild(look.PaintName)
		if paint and paint:IsA("SurfaceAppearance") then
			paint.EmissiveStrength = look.PaintGlow
			paint.Color = Color3.new(look.PaintTint, look.PaintTint, look.PaintTint)
		end
	end
	local coats: { Coat } = {}
	local function mesh(name: string): BasePart?
		for _, part in seen.parts do
			if part.Name == name then
				return part
			end
		end
		return nil
	end
	for _, info in COATS do
		table.insert(coats, { kind = info[1], painted = mesh(info[2]), bare = mesh(info[3]) })
	end
	local dirs, rings = facts(seen.rest)
	local springs: { [string]: Spring } = {}
	for _, name in { "Belly", "Arms", "Shorts", "Hat", "Lying", "Jacket", "Tail1", "Tail2", "Tail3" } do
		springs[name] = spring()
	end
	local self: Rig = setmetatable({
		model = model,
		root = root,
		humanoid = character:FindFirstChildOfClass("Humanoid"),
		rest = seen.rest,
		links = seen.links,
		parts = seen.parts,
		base = base,
		place = seen.place,
		unit = model:GetScale() / seen.scale,
		size = look.StartScale,
		applied = 0,
		rings = rings,
		coats = coats,
		coat = {},
		skin = {},
		points = {},
		dirs = dirs,
		springs = springs,
		grown = { torso = 1, rightArm = 1, leftArm = 1, rightFist = 1, leftFist = 1, legs = 1 },
		pose = Poses.new(),
		calm = Poses.new(),
		other = Poses.new(),
		gap = Poses.new(),
		gapAge = math.huge,
		strike = 0,
		attack = "",
		strikeAge = 0,
		strikeGap = Poses.new(),
		strikeGapAge = math.huge,
		strikeGapFrom = 0,
		strikeMelt = STRIKE_MELT,
		strikeSwing = false,
		mode = "",
		beat = 0,
		phase = 0.4, -- who is already transformed when we meet him hangs in the air
		speed = 0,
		share = 0,
		run = 0,
		way = v(0, 0, -1),
		airTime = 0,
		falling = 0,
		force = 0,
		wait = 0,
		shown = 1,
		present = false,
		landed = 0,
		ground = CFrame.identity,
		room = math.huge,
		wall = FARTHEST,
		dead = false,
	}, Rig) :: any
	self:_ground()
	Poses.transformation(Timeline.SWAP, self.pose)
	self:_look(Timeline.SWAP)
	self:_resize()
	self:_solve(0)
	self:_apply()
	model.Name = "Fighter_" .. character.Name
	model.Parent = Workspace -- still hidden
	self:_place()
	return self
end

-- ------------------------------------------------------------------ where and how big
function Rig._ground(self: Rig)
	local root, humanoid = self.root, self.humanoid
	local height = if humanoid then humanoid.HipHeight + (if humanoid.RigType == Enum.HumanoidRigType.R6 then 2 else 0) else 2
	self.ground = root.CFrame * CFrame.new(0, -(height + root.Size.Y / 2), 0)
end

-- Model:ScaleTo is the only way to resize skinned meshes together with their bones. It visits every instance and touches every mesh, so
-- it is called in few steps, and never after the growth. In between, _apply spreads the bones to the exact size: nothing jumps.
function Rig._resize(self: Rig)
	local step = math.abs(self.size - self.applied)
	if step == 0 or (step < Config.Look.GrowthStep * self.size and self.size ~= 1) then
		return
	end
	self.applied = self.size
	self.model:ScaleTo(self.size * self.unit)
end

function Rig._place(self: Rig)
	if self.dead then
		return
	end
	local place = self.place
	self.base.CFrame = self.ground * (place.Rotation + place.Position * self.applied) -- the welds bring the others
end

-- ------------------------------------------------------------------ colours and muscles at time t of the 9 seconds
function Rig._fade(self: Rig, kind: string, share: number)
	local steps = Config.Look.CoatSteps
	share = math.floor(share * steps) / steps
	if self.coat[kind] == share then
		return
	end
	self.coat[kind] = share
	for _, coat in self.coats do
		local painted, bare = coat.painted, coat.bare
		if coat.kind ~= kind or not painted or not bare then
			continue -- without its twin a painted mesh stays as it was imported: visible
		end
		painted.Transparency = 1 - share
		if share < 1 then
			continue
		elseif bare == self.base then
			bare.Transparency = 1 -- it holds the bones of everybody
		else -- a skinned mesh left at Transparency 1 can hide the whole body at the edge of the screen
			coat.bare = nil
			table.remove(self.parts, table.find(self.parts, bare))
			bare:Destroy()
		end
	end
end

function Rig._look(self: Rig, t: number)
	local done = t >= Timeline.DURATION
	local growth, grown = Timeline.growth(t), self.grown
	-- the bitten arm takes the air first, and far too much of it; the other arm follows, then everything settles
	local early = Timeline.growth(t + 0.35 * (1 - smooth(2, 3.4, t)))
	local balloon = smooth(1, 1.75, t) * (1 - smooth(1.9, 2.9, t))
	local chest = smooth(1.7, 2.3, t) * (1 - smooth(2.4, 3.2, t))
	local legs = smooth(2.2, 2.7, t) * (1 - smooth(2.8, 3.5, t))
	grown.torso = SLIM.torso + (1 - SLIM.torso) * growth.chest + 0.14 * chest
	grown.rightArm = SLIM.arms + (1 - SLIM.arms) * growth.arms + 0.14 * chest
	grown.leftArm = SLIM.arms + (1 - SLIM.arms) * early.arms + 0.34 * balloon
	grown.rightFist = SLIM.fists + (1 - SLIM.fists) * growth.fists
	grown.leftFist = SLIM.fists + (1 - SLIM.fists) * early.fists + 0.35 * balloon
	grown.legs = SLIM.legs + (1 - SLIM.legs) * growth.legs + 0.16 * legs
	self.size = if done then 1 else Config.Look.StartScale + (1 - Config.Look.StartScale) * growth.scale
	self:_fade("arms", Timeline.coatArms(t))
	self:_fade("legs", Timeline.coatLegs(t))
	self:_fade("marks", Timeline.marks(t))
end

-- ------------------------------------------------------------------ pose -> skin of every bone
local function swollen(ring: Ring?, p: Vector3, width: number, depth: number): Vector3 -- a joint carried by the swelling of the trunk
	if not ring then
		return p
	end
	local axis = REST_CHEST.YVector
	local d = p - ring.middle
	local along = axis * d:Dot(axis)
	local z = REST_CHEST.ZVector * d:Dot(REST_CHEST.ZVector)
	return ring.middle + along + z * depth + (d - along - z) * width
end

function Rig._swell(self: Rig, prefix: string, width: number, depth: number, shift: Vector3)
	local ring = self.rings[prefix]
	if not ring then
		return
	end
	local base = self.skin[ring.centre]
	for i, name in ring.names do
		local arm = ring.arms[i]
		local move
		if width == depth then
			move = arm * (width - 1)
		else
			local z = REST_CHEST.ZVector
			local deep = z * arm:Dot(z)
			move = (arm - deep) * (width - 1) + deep * (depth - 1)
		end
		self.skin[name] = base * CFrame.new(move + shift)
	end
end

function Rig._arm(self: Rig, side: string, chest: CFrame, turn: CFrame, lag: Vector3)
	local rest, skin, dirs, pose, points = self.rest, self.skin, self.dirs, self.pose, self.points
	local right = side == "Right"
	local upper: Vector3 = if right then pose.RArm else pose.LArm
	local fore: Vector3 = if right then pose.RFore else pose.LFore
	local twist: Vector3 = if right then pose.RTwist else pose.LTwist
	local reach: Vector3 = if right then pose.RReach else pose.LReach
	local hold = if right then 0 else clamp(reach.Z, 0, 1)
	lag *= 1 - max(hold, smooth(1, STIFF, max(reach.X, reach.Y)))
	upper = (upper.Unit + lag * 0.5).Unit
	fore = (fore.Unit + lag).Unit
	-- the shoulder goes up with the arm, and stays where it was modelled when the arm is as it was modelled
	local lift = smooth(-0.55, 0.75, turn:VectorToObjectSpace(upper).Y)
	local joint = swollen(self.rings.TorsoVolume, rest[side .. "UpperArm"], self.grown.torso * pose.Torso.X, self.grown.torso * pose.Torso.Z)
	lift -= LIFT[side]
	local natural = if right then v(0.1, 0.95, 0) * lift else v(-0.25, 1, 0.1) * lift
	local shoulder = chest * joint + turn * natural + (if right then pose.RShoulder else pose.LShoulder)

	local bite = pose.Bite.X
	if not right and bite > 0.001 then -- the forearm stays in the mouth: shoulder, elbow and mouth make a triangle, the pose only chooses where the elbow goes
		local mouth = skin.Head * MOUTH + turn * REST_CHEST * v(0, -0.05, -0.55 * FOREARM * self.grown.leftArm)
		local way = mouth - shoulder
		local a, b = (rest.LeftLowerArm - rest.LeftUpperArm).Magnitude, pose.Bite.Y
		local far = clamp(way.Magnitude, a - b + 0.02, a + b - 0.02)
		local along = way.Unit
		local outward = upper - along * upper:Dot(along)
		local near_ = (a * a - b * b + far * far) / (2 * far)
		local elbow = shoulder + along * near_ + outward.Unit * math.sqrt(max(a * a - near_ * near_, 0))
		upper = upper:Lerp((elbow - shoulder).Unit, bite).Unit
		fore = fore:Lerp((mouth - elbow).Unit, bite).Unit
	end

	local name = side .. "UpperArm"
	local a, b = rest[side .. "LowerArm"] - rest[name], rest[side .. "Hand"] - rest[side .. "LowerArm"]
	local grown = self.grown
	local fist = if right then grown.rightFist * pose.Fists.X else grown.leftFist * pose.Fists.Y
	local long = reach.Y
	if hold > 0 then -- the whole arm lies on the line from the shoulder to the goal, and the forearm gives the length
		local goal = pose.LGoal + pose.Air + v(0, 0, FIST_FRONT * fist) - shoulder
		local line = goal.Unit
		upper = upper:Lerp(line, hold).Unit
		local far = max(goal.Magnitude - a.Magnitude * reach.X, SHORTEST * b.Magnitude)
		local way = (fore * (b.Magnitude * long)):Lerp(line * far, hold)
		fore, long = way.Unit, way.Magnitude / b.Magnitude
	end

	local upperTurn: CFrame
	local foreTurn: CFrame
	if right then
		upperTurn = CFrame.fromAxisAngle(upper, rad(twist.X)) * swing(turn * dirs.RightArm, upper) * turn
		foreTurn = CFrame.fromAxisAngle(fore, rad(twist.Y)) * swing(upperTurn * dirs.RightFore, fore) * upperTurn
	else
		local across = upper:Cross(fore) + pose.LHinge
		upperTurn = hinge(upper, across) * hinge(dirs.LeftArm, dirs.LeftElbow):Inverse()
		foreTurn = CFrame.fromAxisAngle(fore, rad(twist.Y)) * hinge(fore, across) * hinge(dirs.LeftFore, dirs.LeftElbow):Inverse()
	end
	local thick = if reach.X < 1 then 1 + ROUND * smooth(1, SUNK, reach.X) else reach.X ^ -THINNING
	thick *= if right then grown.rightArm * pose.Arms.X else grown.leftArm * pose.Arms.Y
	skin[name] = about(shoulder, upperTurn, rest[name])
	local elbow = shoulder + upperTurn * (a * reach.X)
	local low = about(elbow, foreTurn, rest[side .. "LowerArm"])
	local hand = low + foreTurn * (b * (long - 1))
	skin[side .. "LowerArm"], skin[side .. "Hand"] = low, hand
	self:_swell(side .. "ArmVolume", thick, thick, a * ((if reach.X < 1 then SLIDE else 0.5) * (reach.X - 1)))
	self:_swell(side .. "Fist", fist, fist, Vector3.zero)
	points[side .. "Shoulder"] = shoulder
	points[side .. "Elbow"] = elbow
	points[side .. "Fist"] = hand * rest[side .. "Hand"] + fore * (FIST_LENGTH * fist)
end

function Rig._leg(self: Rig, side: string, hips: CFrame, lift: Vector3, lag: Vector3)
	local rest, skin, dirs, pose = self.rest, self.skin, self.dirs, self.pose
	local right = side == "Right"
	local place = (if right then pose.RFoot else pose.LFoot) + lift
	local sole: Vector3 = if right then pose.RSole else pose.LSole
	local knee: Vector3 = (if right then pose.RKnee else pose.LKnee).Unit
	local flat = CFrame.Angles(0, rad(sole.Y), 0) * CFrame.Angles(-rad(sole.X), 0, 0) * CFrame.Angles(0, 0, -rad(sole.Z))
	-- the lowest point of the foot sits exactly on its place
	local ball = flat * BALL
	local low = min(ball.Y, (flat * HEEL).Y, (flat * TOES).Y)
	local ankle = v(place.X - ball.X, place.Y - low, place.Z - ball.Z)

	local hip = hips * rest[side .. "UpperLeg"]
	local a = (rest[side .. "LowerLeg"] - rest[side .. "UpperLeg"]).Magnitude
	local b = (rest[side .. "Foot"] - rest[side .. "LowerLeg"]).Magnitude
	local way = ankle - hip
	local reach = clamp(way.Magnitude, math.abs(a - b) + 0.05, (a + b) * 0.995)
	local along = way.Unit
	ankle = hip + along * reach
	local pole = knee - along * knee:Dot(along)
	pole = if pole.Magnitude > 1e-3 then pole.Unit else along:Cross(v(1, 0, 0)).Unit
	local near_ = (a * a - b * b + reach * reach) / (2 * reach)
	local bend = hip + along * near_ + pole * math.sqrt(max(a * a - near_ * near_, 0))
	local across = pole:Cross(along)
	local name = side .. "UpperLeg"
	skin[name] = about(hip, hinge((bend - hip).Unit, across) * hinge(dirs[side .. "Thigh"], dirs[side .. "Knee"]):Inverse(), rest[name])
	name = side .. "LowerLeg"
	skin[name] = about(bend, hinge((ankle - bend).Unit, across) * hinge(dirs[side .. "Shin"], dirs[side .. "Knee"]):Inverse(), rest[name])
	name = side .. "Foot"
	skin[name] = about(ankle, flat * REST_SOLE[side]:Inverse(), rest[name])
	local thick = self.grown.legs * (if right then pose.Legs.X else pose.Legs.Y)
	self:_swell(side .. "LegVolume", thick, thick, skin[side .. "UpperLeg"]:VectorToObjectSpace(lag))
	self.points[side .. "Foot"] = ankle + flat * BALL
end

local function limited(x: Vector3, most: number): Vector3
	local m = x.Magnitude
	return if m > 1e-4 then x * (most * math.tanh(m / most) / m) else x -- gently: a hard stop would show
end

function Rig._solve(self: Rig, dt: number)
	local rest, skin, pose, points, springs = self.rest, self.skin, self.pose, self.points, self.springs
	local ground, size = self.ground, self.size
	local function lag(name: string, place: Vector3, frequency: number, damping: number, most: number): Vector3 -- in design space
		return limited(ground:VectorToObjectSpace(follow(springs[name], ground * (place * size), frequency, damping, dt, 2 * most)) / size, most)
	end
	local up = pose.Air
	local low = pose.Root.Y + up.Y -- seat and knees never go through the ground, however hard the landing
	if low < 2.25 then
		low = 1.95 + 0.3 * math.exp((low - 2.25) / 0.3)
	end
	low -= up.Y
	local hipsTurn = frame(pose.Hips) * REST_HIPS:Inverse()
	local hips = about(v(pose.Root.X, low, pose.Root.Z) + up, hipsTurn, rest.LowerTorso)
	local turn = frame(pose.Chest) * REST_CHEST:Inverse()
	local chest = about(hips * rest.UpperTorso, turn, rest.UpperTorso)
	skin.LowerTorso, skin.UpperTorso = hips, chest

	-- trunk: volume, belly that keeps falling after the landing
	local ring = self.rings.TorsoVolume
	local width, depth = self.grown.torso * pose.Torso.X, self.grown.torso * pose.Torso.Z
	local middle = chest * (if ring then ring.middle else rest.UpperTorso + v(0, 1.2, 0))
	local belly = lag("Belly", middle, 15, 0.26, 0.5)
	self:_swell("TorsoVolume", width, depth, turn:VectorToObjectSpace(belly + v(0, -pose.Torso.Y, 0)))

	local neck = chest * swollen(ring, rest.Head, width, depth) + belly * 0.35
	local headTurn = frame(pose.Head) * REST_HEAD:Inverse()
	skin.Head = about(neck, headTurn, rest.Head)
	points.Head = skin.Head * HEAD_CENTRE
	points.Chest = middle
	points.Back = middle + turn * (REST_CHEST.ZVector * (1.15 * depth))

	-- hat on its string: stands behind the neck, pushed away when the head goes back, slides down on the back when the chest bends,
	-- and a little with the left shoulder, whose collar carries it
	if rest.Hat then
		local swingBy = lag("Hat", points.Head, 12, 0.3, 0.55)
		local open = (pose.Chest.X - pose.Head.X) / 45 -- above 0: head bent backwards compared with the chest
		local place = v(clamp(open, 0, 1.15), max(smooth(20, 44, pose.Chest.X), 0.34 * (1 - smooth(-0.6, 0.2, pose.LArm.Unit.Y))), 0)
		place += follow(springs.Lying, place, 11, 0.85, dt, 9) -- the string lets it slip, never jump
		local away, lying = place.X, place.Y
		local hang = CFrame.Angles(rad(16 * lying - 8 * away) + swingBy.Z * 0.15 + swingBy.Y * 0.2, 0, -swingBy.X * 0.35)
		local string_ = swollen(ring, v(0.2, 5.75, -0.35), width, depth)
		skin.Hat = about(chest * string_, turn * REST_CHEST * hang * REST_CHEST:Inverse(), v(0.2, 5.75, -0.35))
			+ turn * (REST_CHEST.ZVector * (0.2 * away - 0.4 * lying) - REST_CHEST.YVector * (1.5 * lying))
	end
	if rest.JacketBack then
		local flap = lag("Jacket", middle, 8.5, 0.3, 0.9)
		local out = clamp(flap.Z * 0.5 + flap.Y * 0.55, -0.12, 0.75)
		local pivot = swollen(ring, rest.JacketBack, width, depth)
		skin.JacketBack = about(chest * pivot, turn * REST_CHEST * CFrame.Angles(out, 0, flap.X * 0.25) * REST_CHEST:Inverse(), rest.JacketBack)
	end

	local heavy = lag("Arms", middle, 10.5, 0.34, 0.42) * 0.4 -- a fist this heavy barely dips at each touch
	self:_arm("Right", chest, turn, heavy * 0.75)
	self:_arm("Left", chest, turn, heavy * 0.6)
	local shorts = lag("Shorts", hips * rest.LowerTorso, 13, 0.24, 0.3)
	self:_leg("Right", hips, up, shorts)
	self:_leg("Left", hips, up, shorts)

	-- sash: three links that float at his side as they were modelled, sag a little, and fly up when the body drops
	local places = { rest.SashTail1, rest.SashTail2, rest.SashTail3 }
	if #places == 3 then
		local joint = hips * places[1]
		local before = hipsTurn
		for i = 1, 3 do
			local place = places[i]
			local drift = lag("Tail" .. i, joint, 10 - 1.8 * i, 0.22, 1.5)
			local rests = (if i < 3 then places[i + 1] - place else place - places[2]).Unit
			local way = (hipsTurn * (rests + v(0, -0.3, 0.08)) + drift * (0.55 + 0.2 * i)).Unit
			before = swing(before * rests, way) * before
			local name = "SashTail" .. i
			skin[name] = about(joint, before, place)
			if i < 3 then
				joint = skin[name] * places[i + 1]
			end
		end
	end
end

-- ------------------------------------------------------------------ skin -> Bone.Transform
-- A bone must end up at skin * rest; its parent is at parentSkin * parentRest and the import gives rest = parentRest * bone.CFrame,
-- hence Transform = rest^-1 * parentSkin^-1 * skin * rest. Lengths are then multiplied by the size of the meshes, plus what the growth
-- has added since the last ScaleTo: that much further along the way from the parent to the bone.
function Rig._apply(self: Rig)
	local skin, size = self.skin, self.applied
	local ahead = self.size - size
	for _, link in self.links do
		local mine = skin[link.name]
		if mine then
			local above = if link.parent then skin[link.parent] else nil
			local turn = if above then above:Inverse() * mine else mine
			local move = link.inverse * turn * link.rest
			local way = turn * link.rest.Position - (if above then link.anchor else Vector3.zero)
			move = move.Rotation + (move.Position * size + link.inverse:VectorToWorldSpace(way) * ahead)
			for _, bone in link.bones do
				bone.Transform = move
			end
		end
	end
end

-- ------------------------------------------------------------------ one frame
function Rig._far(self: Rig, dt: number): number? -- time to animate now, or nil when the pose can wait
	local camera = Workspace.CurrentCamera
	self.wait += dt
	if camera and (camera.CFrame.Position - self.root.Position).Magnitude > Config.Animation.FarDistance and self.wait < Config.Animation.FarInterval then
		return nil
	end
	local time = min(self.wait, 0.1)
	self.wait = 0
	return time
end

function Rig._show(self: Rig, present: boolean)
	if self.present == present then
		return
	end
	self.present = present
	self:SetVisible(self.shown)
end

function Rig._finish(self: Rig, dt: number)
	self:_resize()
	self:_solve(dt)
	self:_apply()
end

function Rig.Transformation(self: Rig, t: number, dt: number)
	if self.dead then
		return
	end
	t = clamp(t, 0, Timeline.DURATION)
	self.mode = "Transformation"
	self.strike, self.attack, self.strikeGapAge = 0, "", math.huge
	if t < Timeline.DURATION then
		self.phase, self.force = Poses.phase(t), 0
	end
	self:_ground()
	self:_show(t >= Timeline.SWAP)
	local time = self:_far(dt)
	if time and self.present then
		Poses.transformation(t, self.pose)
		local beat = Poses.beat(t)
		if beat ~= self.beat then
			self.landed += if beat > self.beat then 1 else 0
			self.beat = beat
		end
		self:_look(t)
		self:_finish(time)
	end
	self:_place()
end

-- Remembers the difference between what the body shows and the new movement; it melts away in BlendTime.
function Rig._switch(self: Rig, mode: string)
	if self.mode == mode then
		return
	end
	-- nothing to leave when the body has just appeared, or when the 9 seconds end in the same bounce
	self.gapAge = if self.mode == "" or (self.mode == "Transformation" and mode == "Ground") then math.huge else 0
	Poses.copy(if self.mode == "Transformation" then self.pose else self.calm, self.gap)
	self.mode = mode
end

-- Starts a hit, an attack, or nothing, over whatever the body does. What it shows now melts away in `melt` seconds.
function Rig._begin(self: Rig, strike: number, attack: string, age: number, melt: number)
	self.strike, self.attack, self.strikeAge = strike, attack, age
	self.strikeGapAge, self.strikeGapFrom, self.strikeMelt, self.strikeSwing = 0, 0, melt, strike == 0
	Poses.copy(self.pose, self.strikeGap)
end

-- Hit 1 to 4 of the basic attack, already `age` seconds old. It ends by itself.
function Rig.Strike(self: Rig, index: number, age: number)
	if self.dead or self.mode == "Transformation" or not Config.Strike.Hits[index] then
		return
	end
	self:_begin(index, "", age, STRIKE_MELT)
end

-- Special attack of Config.Attacks, already `age` seconds old. It ends by itself too.
function Rig.Attack(self: Rig, id: string, age: number)
	local attack = ATTACKS[id]
	if self.dead or self.mode == "Transformation" or not attack then
		return
	end
	self:_begin(0, id, age, attack.enter)
end

-- It was interrupted: the body goes back to what it does without it.
function Rig.StopAttack(self: Rig)
	if self.dead or self.attack == "" then
		return
	end
	self:_begin(0, "", math.huge, STOP_MELT)
end

function Rig._strike(self: Rig, dt: number)
	local pose, gap, melt = self.pose, self.strikeGap, self.strikeMelt
	local age = max(self.strikeAge, 0)
	self.wall += clamp(clamp(self.room, 0, FARTHEST) - self.wall, -CLOSING * dt, CLOSING * dt)
	Poses.copy(self.calm, pose)
	if self.strike > 0 and Strikes.apply(self.strike, age, pose) then
		self.strike = 0
	elseif self.attack ~= "" and ATTACKS[self.attack].apply(age, pose, self.wall) then
		self.attack = ""
	end
	if self.strikeGapAge < melt then
		local trunk, limbs = frame(pose.Chest), if self.strikeSwing then SWINGS else {}
		if self.strikeGapAge == 0 then
			local before = frame(gap.Chest)
			for _, name in Poses.Names do
				gap[name] -= pose[name]
			end
			for _, name in { "Hips", "Chest", "Head" } do -- the shortest way round, after a hit that turns him around
				gap[name] -= v(0, 360 * math.round(gap[name].Y / 360), 0)
			end
			for _, name in limbs do
				gap[name] = arc(trunk:VectorToObjectSpace(pose[name]), before:VectorToObjectSpace(gap[name] + pose[name]))
			end
		end
		self.strikeGapAge += dt
		if self.strikeGapFrom == 0 and self.strikeAge < melt then -- a hit that starts now begins from the pose it finds, without a frame of falling back
			self.strikeGapFrom = self.strikeGapAge
		end
		local left = (1 - smooth(0, melt, self.strikeGapAge)) / max(1 - smooth(0, melt, self.strikeGapFrom), 0.1)
		for _, name in Poses.Names do
			if not table.find(limbs, name) then
				pose[name] += gap[name] * left
			end
		end
		for _, name in limbs do -- carried by the trunk, so that they go round it and not through it
			pose[name] = frame(pose.Chest):VectorToWorldSpace(swung(trunk:VectorToObjectSpace(pose[name]), gap[name] * left))
		end
		-- the bounce may come down before the rest has melted: the ground stops the feet
		local calm = self.calm
		local under = min(calm.Air.Y + min(calm.RFoot.Y, calm.LFoot.Y), 0) - (pose.Air.Y + min(pose.RFoot.Y, pose.LFoot.Y))
		pose.Air += v(0, max(under, 0), 0)
	end
end

function Rig.Transformed(self: Rig, dt: number, motion: Motion)
	if self.dead then
		return
	end
	self:_ground()
	self:_show(true)
	self.strikeAge += dt
	local time = self:_far(dt)
	if time then
		self:_move(time, motion)
		self:_strike(time)
		self:_look(Timeline.DURATION)
		self:_finish(time)
	end
	self:_place()
end

function Rig._move(self: Rig, dt: number, motion: Motion)
	local tuning = Config.Animation
	local pose, other = self.calm, self.other
	local flat = v(motion.right, 0, -motion.forward)
	local fast = flat.Magnitude
	self.speed += (fast - self.speed) * (1 - math.exp(-dt * 11))
	local most = dt / tuning.BlendTime
	self.share += clamp(smooth(0.6, 4.5, fast) - self.share, -most, most)
	local speed, walking = self.speed, smooth(0, 1, self.share)
	-- the direction goes through zero when the player turns back: the steps get shorter, then longer on the other side
	if fast > 0.5 then
		self.way = if walking < 0.02 then flat / fast else self.way:Lerp(flat / fast, 1 - math.exp(-dt * 9))
	end

	-- in the air only after a few hundredths of a second, so that stairs do not count
	local touched = false
	if motion.grounded then
		touched = self.airTime > 0.1
		if touched then
			self.force = clamp((self.falling - 30) / 70, 0, 1)
		end
		self.airTime, self.falling = 0, 0
	else
		self.airTime += dt
		self.falling = max(self.falling, -motion.vertical)
	end

	if self.airTime > 0.08 or (not motion.grounded and motion.vertical > 15) then
		self:_switch("Air")
		Poses.air(motion.vertical, self.airTime, flat, pose)
	else
		self:_switch("Ground")
		-- one bounce for the stance and for every movement: it only comes back sooner when he travels
		self.run += clamp(clamp((speed - tuning.WalkSpeed) / (tuning.RunSpeed - tuning.WalkSpeed), 0, 1) - self.run, -most, most)
		local run = smooth(0, 1, self.run)
		local pace = tuning.IdlePeriod + (Poses.pace(speed, run) - tuning.IdlePeriod) * walking
		local before = math.floor(self.phase)
		self.phase = if touched then before + 1 else self.phase + dt / pace -- a landing is a touch like the others
		local attack = ATTACKS[self.attack]
		if attack and not touched and self.strikeAge > attack.enter and self.strikeAge < attack.land then
			self.phase = before + max(1 - (attack.land - self.strikeAge) / pace, WAITING) -- both come down at the same time
		end
		if math.floor(self.phase) > before then
			self.landed += 1
			self.force = if touched then self.force else 0
		end
		if walking < 1 then
			Poses.idle(self.phase, pose, self.force)
		end
		if walking > 0 then
			local moving = if walking < 1 then other else pose
			Poses.move(self.phase, self.way, run, pace, speed, moving, self.force)
			if walking < 1 then
				Poses.mix(pose, other, walking, pose)
			end
		end
	end

	-- what remains of the movement before
	if self.gapAge < tuning.BlendTime then
		if self.gapAge == 0 then
			for _, name in Poses.Names do
				self.gap[name] -= pose[name]
			end
		end
		self.gapAge += dt
		local left = 1 - smooth(0, tuning.BlendTime, self.gapAge)
		for _, name in Poses.Names do
			pose[name] += self.gap[name] * left
		end
	end
end

-- ------------------------------------------------------------------ for the others
function Rig.Point(self: Rig, name: string): CFrame
	local ground = self.ground
	local place = self.points[name]
	return if place and name ~= "Ground" then ground.Rotation + ground * (place * self.size) else ground
end

function Rig.SetVisible(self: Rig, alpha: number)
	self.shown = clamp(alpha, 0, 1)
	local hidden = if self.present then 1 - self.shown else 1
	for _, part in self.parts do
		part.LocalTransparencyModifier = hidden
	end
end

function Rig.Destroy(self: Rig)
	if self.dead then
		return
	end
	self.dead = true
	self.model:Destroy()
end

return Rig
