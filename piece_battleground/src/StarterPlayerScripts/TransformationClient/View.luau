--!strict
-- Everything one transformed player shows on this client: the posed avatar (0-1 s), the fighter's body, the effects,
-- the sound, the hidden avatar and its name. One object, one Destroy: it can stop at any moment and the avatar is
-- always given back.
-- A failure in the body or in the effects is contained here: the rest goes on, and without a body the avatar is shown.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local AvatarPose = require(Shared.AvatarPose)
local Config = require(Shared.Config)
local Rig = require(Shared.Rig)
local Timeline = require(Shared.Timeline)

local AvatarVisibility = require(script.Parent.AvatarVisibility)
local Fx = require(script.Parent.Fx)
local Motion = require(script.Parent.Motion)
local NameTag = require(script.Parent.NameTag)
local Sounds = require(script.Parent.Sounds)
local World = require(script.Parent.World)

local View = {}
View.__index = View

export type Subject = { player: Player, character: Model, humanoid: Humanoid, root: BasePart, start: number, isLocal: boolean }
type Fields = {
	subject: Subject,
	quality: number,
	time: number,
	debt: number, -- seconds not shown yet, for a distant fighter drawn less often
	isOver: boolean,
	revert: number?, -- seconds since the end
	pose: AvatarPose.AvatarPose?,
	rig: Rig.Rig?,
	rigTried: boolean,
	poseTried: boolean,
	isBodyFinal: boolean,
	fx: Fx.Fx?,
	fxKnowsRig: boolean,
	fxRan: boolean,
	isFxFinal: boolean,
	alpha: number,
	avatar: AvatarVisibility.AvatarVisibility?,
	tag: NameTag.NameTag?, -- for the others only: nobody sees his own name
	sound: Sounds.Playing?,
	filter: Motion.Filter,
}
export type View = typeof(setmetatable({} :: Fields, View))

local DURATION, SWAP = Timeline.DURATION, Timeline.SWAP
local PREPARE = 0.4 -- the body is built before it is shown, so that the swap itself costs nothing
local AFTER = 3 -- seconds left to the last puff after the avatar is back
local AVATAR_BACK = 0.35 -- share of RevertTime: the puff is thick by then

local reported: { [string]: boolean } = {}
local function report(what: string, message: any)
	if not reported[what] then
		reported[what] = true
		warn(("[Transformation] Erreur (%s), la suite continue sans : %s"):format(what, tostring(message)))
	end
end

local function template(): Model?
	local model = Shared:FindFirstChild(Config.FighterName)
	if model and model:IsA("Model") then
		return model
	end
	if game:IsLoaded() and not reported.template then
		reported.template = true
		warn(("[Transformation] Le modèle « %s » est absent de ReplicatedStorage.Transformation : importez le fichier FBX dans Studio (Importer 3D), puis lancez ServerStorage.TransformationSetup. En attendant, l'avatar reste visible."):format(Config.FighterName))
	end
	return nil
end

function View.new(subject: Subject, quality: number, t: number): View
	local self: View = setmetatable({
		subject = subject,
		quality = quality,
		time = t,
		debt = 0,
		isOver = false,
		revert = nil,
		pose = nil,
		rig = nil :: Rig.Rig?,
		rigTried = false,
		poseTried = false,
		isBodyFinal = false,
		fx = nil,
		fxKnowsRig = false,
		fxRan = false,
		isFxFinal = false,
		alpha = 1,
		avatar = nil,
		tag = nil,
		sound = nil,
		filter = Motion.new(),
	} :: Fields, View)
	self:MakeFx()
	if t < DURATION then
		local ok, sound = pcall(Sounds.play, subject.root, math.max(t, 0))
		if ok then
			self.sound = sound
		else
			report("son", sound)
		end
	end
	return self
end

-- Parts of the view -----------------------------------------------------------------------------------------------------

function View.MakeFx(self: View)
	local subject = self.subject
	local ok, fx = pcall(Fx.new, {
		character = subject.character,
		root = subject.root,
		rig = nil :: Rig.Rig?,
		isLocal = subject.isLocal,
		quality = self.quality,
	})
	self.fxKnowsRig, self.fxRan = false, false
	if ok then
		self.fx = fx
	else
		report("effets", fx)
	end
end

function View.DropFx(self: View)
	local fx = self.fx
	self.fx = nil
	if fx then
		local ok, message = pcall(fx.Destroy, fx)
		if not ok then
			report("effets", message)
		end
	end
end

function View.DropPose(self: View)
	local pose = self.pose
	self.pose = nil
	if pose then
		local ok, message = pcall(pose.Destroy, pose)
		if not ok then
			report("pose", message)
		end
	end
end

function View.HideAvatar(self: View)
	local subject = self.subject
	self.avatar = AvatarVisibility.hide(subject.character, subject.isLocal)
	if not subject.isLocal then
		self.tag = NameTag.new(subject.player, subject.humanoid, subject.root)
	end
end

function View.ShowAvatar(self: View)
	local avatar, tag = self.avatar, self.tag
	self.avatar, self.tag = nil, nil
	if avatar then
		avatar:Restore()
	end
	if tag then
		tag:Destroy()
	end
end

function View.DropRig(self: View)
	self:ShowAvatar()
	local rig = self.rig
	self.rig = nil
	if rig then
		local ok, message = pcall(rig.Destroy, rig)
		if not ok then
			report("corps", message)
		end
	end
end

-- The body broke: the avatar takes its place again and the effects start over without it.
function View.LoseRig(self: View, message: any)
	report("corps", message)
	self:DropRig()
	if self.fxKnowsRig then
		self:DropFx()
		self:MakeFx()
	end
end

function View.MakeRig(self: View): Rig.Rig?
	if self.rig or self.rigTried then
		return self.rig
	end
	local model = template()
	if not model then
		return nil -- looked for again next frame: it may still be on its way
	end
	self.rigTried = true
	local ok, rig = pcall(Rig.new, model, self.subject.character)
	if ok then
		self.rig = rig
	else
		report("corps", rig)
	end
	return self.rig
end

-- Every frame ------------------------------------------------------------------------------------------------------------

-- Seconds to show now, or nil when a distant fighter can wait for the next frame.
function View.Due(self: View, dt: number, eye: Vector3): number?
	self.debt += dt
	if not self.subject.isLocal then
		local away = (self.subject.root.Position - eye).Magnitude
		local wait = if away > 500 then 0.1 elseif away > 220 then 0.033 else 0
		if self.debt < wait then
			return nil
		end
	end
	local due = self.debt
	self.debt = 0
	return due
end

function View.Motion(self: View, dt: number): Motion.Motion
	local root, humanoid = self.subject.root, self.subject.humanoid
	local velocity = root.CFrame:VectorToObjectSpace(root.AssemblyLinearVelocity)
	local isHeld = World.holds(root, World.legLength(humanoid, root) + 0.7)
	return Motion.step(self.filter, velocity, isHeld, dt)
end

local function animate(self: View, rig: Rig.Rig, t: number, dt: number)
	if t < DURATION then
		rig:Transformation(t, dt)
		return
	end
	if not self.isBodyFinal then
		self.isBodyFinal = true
		rig:Transformation(DURATION, dt) -- the exact last state, also for who arrives after it
	end
	rig:Transformed(dt, self:Motion(dt))
end

-- zoom: distance from the eye to the fighter of the local player, who must not see his own body from the inside.
local function fade(self: View, rig: Rig.Rig, zoom: number)
	local alpha = if self.subject.isLocal then Timeline.smooth(2.5, 5.5, zoom) else 1
	local revert = self.revert
	if revert then
		alpha *= 1 - Timeline.smooth(0.1, 0.85, revert / Config.Look.RevertTime)
	end
	if math.abs(alpha - self.alpha) > 0.01 or (alpha ~= self.alpha and (alpha == 0 or alpha == 1)) then
		self.alpha = alpha
		rig:SetVisible(alpha)
	end
end

function View.UpdateBody(self: View, t: number, dt: number, zoom: number)
	local revert = self.revert
	if revert then
		self:StepRevert(revert + dt, dt, zoom)
		return
	end
	self.time = t
	if t < SWAP then
		if not self.pose and not self.poseTried then
			self.poseTried = true
			local ok, pose = pcall(AvatarPose.new, self.subject.character)
			if ok then
				self.pose = pose
			else
				report("pose", pose)
			end
		end
		local pose = self.pose
		if pose then
			local ok, message = pcall(pose.Update, pose, math.max(t, 0))
			if not ok then
				report("pose", message)
				self:DropPose()
			end
		end
		if t >= PREPARE then
			self:MakeRig()
		end
		return
	end
	self:DropPose()
	local rig = self:MakeRig()
	if not rig then
		return
	end
	local ok, message = pcall(animate, self, rig, t, dt)
	if ok then
		ok, message = pcall(fade, self, rig, zoom)
	end
	if not ok then
		self:LoseRig(message)
		return
	end
	local avatar = self.avatar
	if not avatar then
		self:HideAvatar()
	elseif self.subject.isLocal then
		avatar:Refresh()
	end
	if self.tag then
		self.tag:Update(rig:Point("Head").Position)
	end
end

local function play(self: View, fx: Fx.Fx, t: number, dt: number)
	local rig = self.rig
	if rig and not self.fxKnowsRig and t >= SWAP then
		self.fxKnowsRig = true
		fx:SetRig(rig)
	end
	if t < DURATION then
		self.fxRan = true
		fx:Transformation(math.max(t, 0), dt)
		return
	end
	if not self.isFxFinal then
		self.isFxFinal = true
		if self.fxRan then
			fx:Transformation(DURATION, dt)
		end
	end
	fx:Transformed(dt)
end

-- After the body and the camera have moved.
function View.UpdateFx(self: View, t: number, dt: number)
	local fx = self.fx
	if fx and not self.revert then
		local ok, message = pcall(play, self, fx, t, dt)
		if not ok then
			report("effets", message)
			self:DropFx()
		end
	end
end

-- The end -----------------------------------------------------------------------------------------------------------------

-- Starts the return of the avatar: a puff, the body fades inside it, the avatar is there when it clears.
function View.Revert(self: View)
	if self.revert then
		return
	end
	self.revert = 0
	self:DropPose()
	local fx = self.fx
	if self.time < SWAP then
		self:Destroy()
	elseif fx then
		local ok, message = pcall(fx.Revert, fx, self.subject.root.CFrame)
		if not ok then
			report("effets", message)
			self:DropFx()
		end
	end
end

function View.StepRevert(self: View, revert: number, dt: number, zoom: number)
	self.revert = revert
	local share = revert / Config.Look.RevertTime
	local sound = self.sound
	if sound then
		sound:Fade(1 - share)
		if share >= 1 then
			sound:Destroy()
			self.sound = nil
		end
	end
	local rig = self.rig
	if rig then
		local ok, message = pcall(animate, self, rig, self.time, dt)
		if ok then
			ok, message = pcall(fade, self, rig, zoom)
		end
		if not ok then
			report("corps", message)
		end
		if share >= 1 or not ok then
			self:DropRig()
		elseif share >= AVATAR_BACK then
			self:ShowAvatar()
		elseif self.avatar and self.subject.isLocal then
			self.avatar:Refresh()
		end
	end
	if revert >= Config.Look.RevertTime + AFTER then
		self:Destroy()
	end
end

-- Everything gone and the avatar as before, at any moment; a second call does nothing.
function View.Destroy(self: View)
	self.isOver = true
	self:DropPose()
	self:DropRig() -- shows the avatar first
	self:DropFx()
	local sound = self.sound
	self.sound = nil
	if sound then
		sound:Destroy()
	end
end

return View
