--!strict
-- Hides an avatar on this client only, and gives back exactly what was there. LocalTransparencyModifier is used
-- because it never replicates and leaves the real Transparency alone.
-- An instance that carries the attribute IGNORE, or lies under one, is not part of the avatar and is left visible.
local Workspace = game:GetService("Workspace")

local AvatarVisibility = {}
AvatarVisibility.__index = AvatarVisibility
AvatarVisibility.IGNORE = "TransformationFx"

-- isFirst: `before` was written by the first person fade, and is worth nothing once the camera has moved away.
type Hidden = { property: string, covered: any, before: any, isFirst: boolean, shadow: boolean? }
type Fields = {
	character: Model,
	isLocal: boolean,
	hidden: { [Instance]: Hidden },
	links: { RBXScriptConnection },
}
export type AvatarVisibility = typeof(setmetatable({} :: Fields, AvatarVisibility))

local FADED = { "BasePart", "Decal", "ParticleEmitter", "Trail", "Beam", "Smoke", "Fire", "Sparkles" }
local STEPS = "Running" -- the sound of its steps, that the default scripts of Roblox put in every body: the fighter never walks
local SWITCHED: { [string]: string } =
	{ Light = "Enabled", Highlight = "Enabled", SurfaceGui = "Enabled", ForceField = "Visible" }

-- Property that hides this instance, and the value that does it.
local function cover(item: Instance): (string?, any)
	for _, class in FADED do
		if item:IsA(class) then
			return "LocalTransparencyModifier", 1
		end
	end
	for class, property in SWITCHED do
		if item:IsA(class) then
			return property, false
		end
	end
	if item.Name == STEPS and (item:IsA("Sound") or item:IsA("AudioPlayer")) then
		return "Volume", 0
	end
	return nil, nil
end

local function isForeign(item: Instance, character: Model): boolean
	local at: Instance? = item
	while at and at ~= character do
		if at:GetAttribute(AvatarVisibility.IGNORE) ~= nil then
			return true
		end
		at = at.Parent
	end
	return false
end

-- The default camera scripts fade the local avatar in first person, and only write when the zoom changes: the value
-- they would show now is computed the same way.
local function firstPersonFade(): number
	local camera = Workspace.CurrentCamera
	if not camera then
		return 0
	end
	local zoom = (camera.Focus.Position - camera.CFrame.Position).Magnitude
	if zoom >= 2 then
		return 0
	end
	local fade = 1 - (zoom - 0.5) / 1.5
	return if fade < 0.5 then 0 else math.clamp(math.round(fade * 100) / 100, 0, 1)
end

local function add(self: AvatarVisibility, item: Instance)
	if self.hidden[item] then
		return
	end
	local property, value = cover(item)
	if not property or isForeign(item, self.character) then
		return
	end
	local target = item :: any
	local entry: Hidden =
		{ property = property, covered = value, before = target[property], isFirst = self.isLocal and firstPersonFade() > 0 }
	self.hidden[item] = entry
	target[property] = value
	if item:IsA("BasePart") then
		entry.shadow = item.CastShadow
		item.CastShadow = false
	end
end

local function giveBack(self: AvatarVisibility, item: Instance, entry: Hidden)
	local target = item :: any
	local value = entry.before
	local isBody = item:IsA("BasePart") or item:IsA("Decal")
	if self.isLocal and isBody and not item:FindFirstAncestorOfClass("Tool") then
		local fade = firstPersonFade()
		value = if fade > 0 then fade elseif entry.isFirst then 0 else value
	end
	target[entry.property] = value
	if entry.shadow ~= nil then
		target.CastShadow = entry.shadow
	end
end

function AvatarVisibility.hide(character: Model, isLocal: boolean): AvatarVisibility
	local self: AvatarVisibility = setmetatable({
		character = character,
		isLocal = isLocal,
		hidden = {},
		links = {},
	} :: Fields, AvatarVisibility)
	for _, item in character:GetDescendants() do
		add(self, item)
	end
	table.insert(self.links, character.DescendantAdded:Connect(function(item)
		add(self, item)
	end))
	table.insert(self.links, character.DescendantRemoving:Connect(function(item) -- a tool goes back to the bag visible
		local entry = self.hidden[item]
		if entry then
			self.hidden[item] = nil
			giveBack(self, item, entry)
		end
	end))
	return self
end

-- Every frame for the local player: the camera scripts write the same property in first person.
function AvatarVisibility.Refresh(self: AvatarVisibility)
	for item, entry in self.hidden do
		local target = item :: any
		local value = target[entry.property]
		if value ~= entry.covered then
			entry.before, entry.isFirst = value, self.isLocal and firstPersonFade() > 0
			target[entry.property] = entry.covered
		end
	end
end

function AvatarVisibility.Restore(self: AvatarVisibility)
	for _, link in self.links do
		link:Disconnect()
	end
	table.clear(self.links)
	for item, entry in self.hidden do
		self.hidden[item] = nil
		giveBack(self, item, entry)
	end
end

return AvatarVisibility
