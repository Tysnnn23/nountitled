--!strict
-- Every sound of the fighter. They all lie in one file, Config.Sound.Clips says where; each call makes its own Sound that
-- plays one region of it and is always destroyed: at its end, or when its time is over, whatever happens to the file.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)

local Settings = Config.Sound
local Volumes = Settings.Volumes

local Sounds = {}
Sounds.__index = Sounds

type Fields = { sound: Sound?, holder: Instance?, volume: number, links: { RBXScriptConnection } }
export type Playing = typeof(setmetatable({} :: Fields, Sounds))

local GRACE = 0.2 -- seconds: a short sound that is not ready by then is dropped, it would come too late
local MARGIN = 0.3 -- seconds left to a sound after the end of its region before it is taken away
local MIN_LENGTH = 0.05 -- nothing worth hearing is shorter

local short: { Playing } = {} -- the short ones that are alive, oldest first
local copy: Sound? = nil
local lastRing = 0
local warned: { [string]: boolean } = {}

local function warnOnce(text: string)
	if not warned[text] then
		warned[text] = true
		warn("[Transformation] " .. text)
	end
end

local function soundId(): string?
	if Settings.FileId == 0 then
		warnOnce("Aucun son : importez fighter_sounds.ogg puis mettez son identifiant dans Config.Sound.FileId.")
		return nil
	end
	return ("rbxassetid://%d"):format(Settings.FileId)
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
	copy = sound
	return sound
end

local function make(name: string, id: string, parent: Instance, volume: number, holder: Instance?): Playing
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = id
	sound.Volume = Settings.Volume * volume
	sound.RollOffMode = Enum.RollOffMode.InverseTapered
	sound.RollOffMinDistance = Settings.RollOffMin
	sound.RollOffMaxDistance = Settings.RollOffMax
	sound.PlaybackRegionsEnabled = true
	sound.Parent = parent
	return setmetatable({ sound = sound, holder = holder, volume = volume, links = {} } :: Fields, Sounds)
end

-- Plays a clip of the file, without its first `late` seconds. The region itself starts later: TimePosition would be counted from
-- the start of the file, and its effect on a region is not documented.
local function start(self: Playing, name: string, late: number, speed: number)
	local sound = self.sound
	if not sound then
		return
	end
	local clip = Settings.Clips[name]
	local from, to = clip[1] + late, clip[2]
	if sound.TimeLength > 0 and sound.TimeLength < to - MIN_LENGTH then
		warnOnce("Le son de Config.Sound.FileId est plus court que prévu : mettez l'identifiant de fighter_sounds.ogg.")
		self:Destroy()
		return
	end
	if to - from < MIN_LENGTH then
		self:Destroy()
		return
	end
	table.insert(self.links, sound.Ended:Connect(function()
		self:Destroy()
	end))
	sound.PlaybackSpeed = speed
	sound.PlaybackRegion = NumberRange.new(from, to)
	sound:Play()
	task.delay((to - from) / speed + MARGIN, self.Destroy, self)
end

-- Plays a clip that goes with a movement, at its true speed, t seconds after its beginning. nil when there is nothing to play.
local function follow(soundName: string, clipName: string, root: BasePart, t: number, volume: number): Playing?
	local id = soundId()
	local clip = Settings.Clips[clipName]
	local left = clip[2] - clip[1] - t
	if not id or left < MIN_LENGTH then
		return nil
	end
	local self = make(soundName, id, root, volume)
	local sound = self.sound :: Sound
	if sound.IsLoaded then
		start(self, clipName, t, 1)
		return self
	end
	local origin = os.clock() - t
	table.insert(self.links, sound.Loaded:Once(function() -- the file arrives after the start: it begins where it should be by now
		start(self, clipName, os.clock() - origin, 1)
	end))
	task.delay(left, function()
		if not sound.Playing then -- it never came
			self:Destroy()
		end
	end)
	return self
end

-- t: seconds since the start of the transformation. nil when there is nothing to play.
function Sounds.play(root: BasePart, t: number): Playing?
	return follow("TransformationSound", "Scene", root, t, Volumes.Scene)
end

-- Short sounds --------------------------------------------------------------------------------------------------------------

local function isHeard(at: Vector3): boolean
	local camera = Workspace.CurrentCamera
	return camera == nil or (camera.CFrame.Position - at).Magnitude <= Settings.RollOffMax
end

local function makeRoom()
	while #short >= Settings.MostAtOnce do
		short[1]:Destroy()
	end
end

-- One sound that starts now or not at all.
local function shoot(name: string, parent: Instance, volume: number, holder: Instance?)
	local id = soundId()
	local isReady = copy == nil or copy.Parent == nil or copy.IsLoaded -- while the file is on its way, no sound is even made
	if not id or not isReady or volume <= 0 then
		if holder then
			holder:Destroy()
		end
		return
	end
	makeRoom()
	local self = make(name, id, parent, volume, holder)
	table.insert(short, self)
	local sound = self.sound :: Sound
	local speed = 1 + (math.random() * 2 - 1) * Settings.Vary
	if sound.IsLoaded then
		start(self, name, 0, speed)
		return
	end
	local isStarted = false
	table.insert(self.links, sound.Loaded:Once(function()
		isStarted = true
		start(self, name, 0, speed)
	end))
	task.delay(GRACE, function()
		if not isStarted then
			self:Destroy()
		end
	end)
end

-- The steel ring of his toes on the ground, once transformed. power: 0 to 1.
function Sounds.bounce(root: BasePart, power: number)
	if not isHeard(root.Position) then
		return
	end
	local rings = Settings.Steel
	local step = if #rings > 1 then math.random(1, #rings - 1) else 0
	lastRing = (lastRing + step) % #rings
	shoot(rings[lastRing + 1], root, Volumes.Steel * math.clamp(power, 0, 1))
end

-- The fist goes through the air. index: number of the hit, 1 to 4.
function Sounds.strike(root: BasePart, index: number)
	if isHeard(root.Position) then
		shoot(Settings.Swings[math.clamp(index, 1, #Settings.Swings)], root, Volumes.Swing)
	end
end

-- A sound that stays where it was made.
local function shootAt(at: Vector3, name: string, volume: number)
	if not isHeard(at) or Settings.FileId == 0 then
		return
	end
	local spot = Instance.new("Attachment") -- the terrain stands at the origin: its axes are those of the world
	spot.Name = "TransformationImpact"
	spot.Position = at
	spot.Parent = Workspace.Terrain
	shoot(name, spot, volume, spot)
end

-- The hit has landed on somebody, at that place.
function Sounds.impact(at: Vector3, index: number)
	local last = #Settings.Blows
	shootAt(at, Settings.Blows[math.clamp(index, 1, last)], if index >= last then Volumes.LastBlow else Volumes.Blow)
end

-- A special attack, `age` seconds after its start: the arm that sinks, the spring, the flight and the swing are one clip. Whoever
-- interrupts it takes the sound down with Fade, then Destroy. nil when there is nothing to hear.
function Sounds.attack(root: BasePart, id: string, age: number): Playing?
	local names = Settings.Attacks[id]
	if not names or not isHeard(root.Position) then
		return nil
	end
	local self = follow(names.Body, names.Body, root, math.max(age, 0), Volumes.Attack)
	if self and self.sound then
		makeRoom()
		table.insert(short, self)
	end
	return self
end

-- A special attack has landed at that place: on somebody, or on a wall.
function Sounds.attackImpact(at: Vector3, id: string, isHit: boolean)
	local names = Settings.Attacks[id]
	if names then
		shootAt(at, if isHit then names.Blow else names.Wall, if isHit then Volumes.AttackBlow else Volumes.AttackWall)
	end
end

-- One sound ------------------------------------------------------------------------------------------------------------------

-- 1 = full volume, 0 = silent: a cancelled sound goes down instead of clicking.
function Sounds.Fade(self: Playing, level: number)
	if self.sound then
		self.sound.Volume = Settings.Volume * self.volume * math.clamp(level, 0, 1)
	end
end

function Sounds.Destroy(self: Playing)
	for _, link in self.links do
		link:Disconnect()
	end
	table.clear(self.links)
	local index = table.find(short, self)
	if index then
		table.remove(short, index)
	end
	local sound, holder = self.sound, self.holder
	self.sound, self.holder = nil, nil
	if sound then
		sound:Stop()
		sound:Destroy()
	end
	if holder then
		holder:Destroy()
	end
end

return Sounds
