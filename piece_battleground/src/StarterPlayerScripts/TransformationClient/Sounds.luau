--!strict
-- The sound of the 9 seconds, heard from the character. Started in the middle for someone who arrives late.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)

local Sounds = {}
Sounds.__index = Sounds

type Fields = { sound: Sound?, links: { RBXScriptConnection } }
export type Playing = typeof(setmetatable({} :: Fields, Sounds))

local warned = false

local function soundId(): string?
	local id = Config.Sound.TransformationId
	if id ~= 0 then
		return ("rbxassetid://%d"):format(id)
	end
	if not warned then
		warned = true
		warn("[Transformation] Aucun son : importez transformation.ogg puis mettez son identifiant dans Config.Sound.TransformationId.")
	end
	return nil
end

-- A copy that is never played and keeps the file ready, so that the first transformation is heard from its beginning.
function Sounds.stock(): Sound?
	local id = soundId()
	if not id then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.Name = "TransformationSoundReady"
	sound.SoundId = id
	sound.Parent = SoundService
	return sound
end

-- t: seconds since the start of the transformation. nil when there is nothing to play.
function Sounds.play(root: BasePart, t: number): Playing?
	local id = soundId()
	if not id then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.Name = "TransformationSound"
	sound.SoundId = id
	sound.Volume = Config.Sound.Volume
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = Config.Sound.RollOffMin
	sound.RollOffMaxDistance = Config.Sound.RollOffMax
	sound.Parent = root
	local self: Playing = setmetatable({ sound = sound, links = {} } :: Fields, Sounds)

	local origin = os.clock() - t
	local function start() -- the file may arrive after the start: it begins where it should be by now
		local at = math.max(os.clock() - origin, 0)
		if sound.TimeLength > 0 and at >= sound.TimeLength then
			self:Destroy()
			return
		end
		sound.TimePosition = at
		sound:Play()
	end
	table.insert(self.links, sound.Ended:Connect(function()
		self:Destroy()
	end))
	if sound.IsLoaded then
		start()
	else
		table.insert(self.links, sound.Loaded:Once(start))
	end
	return self
end

-- 1 = full volume, 0 = silent: a cancelled sound goes down instead of clicking.
function Sounds.Fade(self: Playing, level: number)
	if self.sound then
		self.sound.Volume = Config.Sound.Volume * math.clamp(level, 0, 1)
	end
end

function Sounds.Destroy(self: Playing)
	for _, link in self.links do
		link:Disconnect()
	end
	table.clear(self.links)
	local sound = self.sound
	self.sound = nil
	if sound then
		sound:Stop()
		sound:Destroy()
	end
end

return Sounds
