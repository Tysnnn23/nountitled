-- The sounds of the fighter, without Studio: lune run tests/sounds.luau   (from piece_battleground/)
-- A small mock: Sound instances that know the real property names, a file that loads when the test says so, a clock moved by hand.
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local FILE = "assets/audio/fighter_sounds.ogg"
local database = roblox.getReflectionDatabase()
local count, failed = 0, 0
local function check(isTrue: any, what: string)
	count += 1
	if not isTrue then
		failed += 1
		print("FAILED  " .. what)
	end
end

-- World ------------------------------------------------------------------------------------------------------------------------
local world = { now = 50, timers = {}, warnings = {}, sounds = {}, isLoaded = true, length = 0, loadWait = nil, connections = 0 }

local function signal()
	local links = {}
	local self = {}
	function self.Connect(_, callback)
		local link = { Connected = true }
		function link.Disconnect()
			if link.Connected then
				link.Connected = false
				world.connections -= 1
				links[link] = nil
			end
		end
		links[link] = callback
		world.connections += 1
		return link
	end
	function self.Once(_, callback)
		local link
		link = self:Connect(function()
			link:Disconnect()
			callback()
		end)
		return link
	end
	function self.Fire()
		for link, callback in table.clone(links) do
			if link.Connected then
				callback()
			end
		end
	end
	return self
end

local function delay(seconds, callback, ...)
	table.insert(world.timers, { at = world.now + seconds, callback = callback, args = { ... } })
end

local make
local function hasProperty(class, name)
	while class do
		local info = database:GetClass(class)
		if info.Properties[name] then
			return true
		end
		class = info.Superclass
	end
	return false
end
local meta = {
	__index = function(item, key)
		local own = rawget(item, "own")
		if key == "TimeLength" then
			return if own.IsLoaded then world.length else 0
		end
		return own[key]
	end,
	__newindex = function(item, key, value)
		local own = rawget(item, "own")
		assert(hasProperty(own.ClassName, key), `{key} is not a property of {own.ClassName}`)
		assert(key ~= "Parent" or not own.isGone, "a destroyed instance has no parent")
		own[key] = value
	end,
}
function make(class, name, parent)
	local item = setmetatable({ own = { ClassName = class, Name = name or class, IsLoaded = false, Playing = false, Volume = 0.5, PlaybackSpeed = 1, plays = 0 } }, meta)
	local own = rawget(item, "own")
	own.Parent = parent
	own.Ended, own.Loaded = signal(), signal()
	function own.Destroy()
		own.isGone, own.Parent, own.Playing = true, nil, false
		own.Ended, own.Loaded = signal(), signal()
	end
	function own.Play()
		assert(not own.isGone, "a destroyed sound does not play")
		assert(own.PlaybackRegionsEnabled and own.PlaybackRegion, "only a region of the file is played")
		own.Playing, own.plays, own.startedAt = true, own.plays + 1, world.now
	end
	function own.Stop()
		own.Playing = false
	end
	if class == "Sound" then
		table.insert(world.sounds, item)
		own.IsLoaded = world.isLoaded
		if not world.isLoaded and world.loadWait then
			delay(world.loadWait, function()
				if not own.isGone then
					own.IsLoaded = true
					own.Loaded.Fire()
				end
			end)
		end
	end
	return item
end

-- Time goes by: timers, and the engine that ends a region.
local function pass(seconds, isEndHeard)
	local goal = world.now + seconds
	while world.now < goal - 1e-9 do
		world.now += 0.01
		for _, sound in world.sounds do
			local own = rawget(sound, "own")
			if own.Playing and world.now - own.startedAt >= (own.PlaybackRegion.Max - own.PlaybackRegion.Min) / own.PlaybackSpeed then
				own.Playing = false
				if isEndHeard ~= false then
					own.Ended.Fire()
				end
			end
		end
		for i = #world.timers, 1, -1 do
			local timer = world.timers[i]
			if world.now >= timer.at then
				table.remove(world.timers, i)
				timer.callback(table.unpack(timer.args))
			end
		end
	end
end
local function alive()
	local list = {}
	for _, sound in world.sounds do
		if not sound.isGone and sound.Name ~= "TransformationSoundReady" then
			table.insert(list, sound)
		end
	end
	return list
end

local services = {
	ReplicatedStorage = { WaitForChild = function()
		return { Config = "Config" }
	end },
	SoundService = make("SoundService"),
	Workspace = { Terrain = make("Terrain"), CurrentCamera = { CFrame = roblox.CFrame.new(0, 5, 12) } },
}
local Config
local function load(path, extra)
	local environment = {
		game = { GetService = function(_, name)
			return services[name] or error(name)
		end },
		Instance = { new = function(class)
			return make(class)
		end },
		task = { delay = delay, spawn = function(callback, ...)
			callback(...)
		end },
		os = { clock = function()
			return world.now
		end },
		warn = function(text)
			table.insert(world.warnings, text)
		end,
		require = function()
			return Config
		end,
	}
	for name, value in roblox do
		environment[name] = environment[name] or value
	end
	for name, value in extra or {} do
		environment[name] = value
	end
	return luau.load(fs.readFile(path), { debugName = path, environment = environment, injectGlobals = true })()
end
local function fresh(id)
	Config = load("src/ReplicatedStorage/Transformation/Config.luau")
	Config.Sound.FileId = id
	world.timers, world.warnings, world.sounds, world.isLoaded, world.loadWait, world.length = {}, {}, {}, true, nil, 30
	return load("src/StarterPlayerScripts/TransformationClient/Sounds.luau")
end
local root = make("Part", "HumanoidRootPart")
rawget(root, "own").Position = roblox.Vector3.new(0, 3, 0)
local function near(a, b)
	return math.abs(a - b) < 0.012
end

-- The table and the file -------------------------------------------------------------------------------------------------------
do
	fresh(0)
	local settings = Config.Sound
	local Timeline = load("src/ReplicatedStorage/Transformation/Timeline.luau")
	check(settings.FileId == 0, "no id of somebody is shipped")
	local clips = {}
	for name, clip in settings.Clips do
		check(#clip == 2 and clip[2] > clip[1] and clip[1] >= 0, name .. " has a start and a stop")
		table.insert(clips, { name = name, from = clip[1], to = clip[2] })
	end
	table.sort(clips, function(a, b)
		return a.from < b.from
	end)
	for i = 2, #clips do
		check(clips[i].from - clips[i - 1].to > 0.15, clips[i].name .. " does not touch the one before")
	end
	local scene = settings.Clips.Scene
	check(scene[1] == 0 and scene[2] >= Timeline.DURATION and scene[2] < Timeline.LANDINGS[#Timeline.LANDINGS] + Config.Animation.IdlePeriod, "the scene ends after the 9 seconds and before the next ring")
	local used = { Scene = true }
	for _, list in { settings.Steel, settings.Swings, settings.Blows } do
		for _, name in list do
			used[name] = true
			check(settings.Clips[name], name .. " is in the file")
		end
	end
	for name in settings.Clips do
		check(used[name], name .. " is used")
	end
	check(#settings.Swings == #Config.Strike.Hits and #settings.Blows == #Config.Strike.Hits, "a swing and a blow for each hit")
	if fs.isFile(FILE) then -- an Ogg page carries the number of samples so far: the last one gives the length
		local data = fs.readFile(FILE)
		local rate = string.unpack("<I4", data, (string.find(data, "\1vorbis", 1, true) :: number) + 12)
		local last, from = nil, 1
		while true do
			local at = string.find(data, "OggS", from, true)
			if not at then
				break
			end
			last, from = at, at + 4
		end
		local length = string.unpack("<i8", data, last + 6) / rate
		check(length < 60 and length >= clips[#clips].to and length < clips[#clips].to + 0.5, `the file lasts as long as the table says ({length} s)`)
	else
		check(false, FILE .. " is missing")
	end
end

-- No id yet ---------------------------------------------------------------------------------------------------------------------
do
	local Sounds = fresh(0)
	check(Sounds.stock() == nil and Sounds.play(root, 0) == nil, "nothing without an id")
	Sounds.bounce(root, 1)
	Sounds.strike(root, 1)
	Sounds.impact(roblox.Vector3.zero, 4)
	check(#world.sounds == 0, "no Sound is made without an id")
	check(#world.warnings == 1 and string.find(world.warnings[1], "Aucun son : importez fighter_sounds.ogg puis mettez son identifiant dans Config.Sound.FileId.", 1, true), "one warning, in French")
end

-- The 9 seconds -------------------------------------------------------------------------------------------------------------------
do
	local Sounds = fresh(77)
	local stock = Sounds.stock()
	check(stock.SoundId == "rbxassetid://77" and stock.Parent == services.SoundService and stock.plays == 0, "the copy is ready and silent")
	local playing = Sounds.play(root, 0)
	local sound = alive()[1]
	check(sound.Playing and sound.Parent == root and sound.Name == "TransformationSound" and sound.PlaybackSpeed == 1, "the scene plays at its true speed")
	check(sound.PlaybackRegion.Min == 0 and near(sound.PlaybackRegion.Max, 9.6), "the whole scene")
	check(sound.RollOffMaxDistance == Config.Sound.RollOffMax and sound.RollOffMinDistance == Config.Sound.RollOffMin, "it fades with the distance")
	playing:Fade(0.5)
	check(near(sound.Volume, Config.Sound.Volume * Config.Sound.Volumes.Scene / 2), "half volume")
	pass(3)
	playing:Destroy()
	playing:Destroy()
	check(sound.isGone and #alive() == 0, "stopped at any moment, twice without harm")
	pass(12)

	playing = Sounds.play(root, 4.5)
	sound = alive()[1]
	check(near(sound.PlaybackRegion.Min, 4.5) and near(sound.PlaybackRegion.Max, 9.6), "late: the region starts later")
	pass(5.2)
	check(sound.isGone, "over at the end of the region")
	Sounds.play(root, 2)
	sound = alive()[1]
	pass(7.7, false)
	check(not sound.isGone, "still there without the event")
	pass(0.3, false)
	check(sound.isGone, "the timer removes it when Ended never comes")
	check(Sounds.play(root, 9.58) == nil and #alive() == 0, "nothing left to hear")

	world.isLoaded, world.loadWait = false, 1.5
	Sounds.play(root, 1)
	sound = alive()[1]
	check(not sound.Playing, "waits for its file")
	pass(1.6)
	check(sound.Playing and near(sound.PlaybackRegion.Min, 2.5), "begins where it should be by then")
	pass(8)
	check(#alive() == 0, "and ends with the scene")
	world.loadWait = nil
	Sounds.play(root, 1)
	pass(8.7)
	check(#alive() == 0, "a file that never comes leaves nothing behind")
	check(#world.warnings == 0, "no warning")
end

-- Short sounds -------------------------------------------------------------------------------------------------------------------
do
	local Sounds = fresh(77)
	local settings = Config.Sound
	Sounds.stock()
	local function clipOf(sound)
		for name, clip in settings.Clips do
			if near(sound.PlaybackRegion.Min, clip[1]) and near(sound.PlaybackRegion.Max, clip[2]) then
				return name
			end
		end
		return "?"
	end
	local seen, before, kinds = {}, nil, 0
	for _ = 1, 200 do
		Sounds.bounce(root, 1)
		local sound = alive()[1]
		local name = clipOf(sound)
		check(table.find(settings.Steel, name) and name ~= before, "another ring each time")
		check(math.abs(sound.PlaybackSpeed - 1) <= settings.Vary + 1e-6 and sound.Playing and sound.Parent == root, "a little higher or lower")
		if not seen[name] then
			seen[name] = true
			kinds += 1
		end
		before = name
		pass(1.47)
		check(#alive() == 0, "gone before the next one")
	end
	check(kinds == #settings.Steel, "all the rings are used")
	Sounds.bounce(root, 0.5)
	check(near(alive()[1].Volume, settings.Volume * settings.Volumes.Steel / 2), "power is the volume")
	pass(2)
	Sounds.bounce(root, 0)
	check(#alive() == 0, "no power, no sound")

	for index = 1, 4 do
		Sounds.strike(root, index)
		check(clipOf(alive()[1]) == settings.Swings[index], `swing {index}`)
		pass(2)
		local at = roblox.Vector3.new(index, 2, -6)
		Sounds.impact(at, index)
		local sound = alive()[1]
		local spot = sound.Parent
		check(clipOf(sound) == settings.Blows[index] and spot.ClassName == "Attachment" and spot.Position == at and spot.Parent == services.Workspace.Terrain, `blow {index} is heard where it lands`)
		check(near(sound.Volume, settings.Volumes[if index == 4 then "LastBlow" else "Blow"]), "the last one is louder")
		pass(2, index % 2 == 0)
		check(sound.isGone and spot.isGone, "the blow and its place are removed")
	end
	Sounds.strike(root, 9)
	Sounds.impact(roblox.Vector3.zero, 0)
	check(#alive() == 2, "a number out of the list does not break")
	pass(2)

	for _ = 1, 60 do
		Sounds.strike(root, 1)
		Sounds.impact(roblox.Vector3.zero, 2)
	end
	check(#alive() == settings.MostAtOnce, "never a heap of sounds")
	pass(2)
	check(#alive() == 0 and world.connections == 0, "nothing is left, no connection either")

	Sounds.impact(roblox.Vector3.new(0, 0, settings.RollOffMax + 40), 1)
	rawget(root, "own").Position = roblox.Vector3.new(900, 0, 0)
	Sounds.bounce(root, 1)
	Sounds.strike(root, 1)
	check(#alive() == 0, "too far to be heard: nothing is made")
	rawget(root, "own").Position = roblox.Vector3.zero
end

-- A file that is late, never comes, or is another one ---------------------------------------------------------------------------
do
	local Sounds = fresh(77)
	world.isLoaded = false
	local stock = Sounds.stock()
	local before = #world.sounds
	for _ = 1, 20 do
		Sounds.bounce(root, 1)
		Sounds.impact(roblox.Vector3.zero, 1)
	end
	check(#world.sounds == before, "the file is not there: no silent sound is made")
	rawget(stock, "own").IsLoaded = true
	world.loadWait = 0.05 -- a new Sound may need a moment although the file is in memory
	Sounds.strike(root, 2)
	local sound = alive()[1]
	check(not sound.Playing, "not yet")
	pass(0.1)
	check(sound.Playing and sound.plays == 1, "played as soon as it is ready")
	pass(0.3)
	check(not sound.isGone, "and not cut by the delay given to the others")
	pass(1)
	check(sound.isGone, "then removed")
	world.loadWait = nil
	Sounds.strike(root, 2)
	Sounds.impact(roblox.Vector3.zero, 1)
	pass(0.25)
	check(#alive() == 0 and world.connections == 0, "dropped when it does not come at once")

	world.isLoaded, world.length = true, 9 -- the old file
	local playing = Sounds.play(root, 0)
	Sounds.bounce(root, 1)
	check(playing and #alive() == 0 and #world.warnings == 1, "a file too short: one warning, nothing played")
	pass(12)
	check(#alive() == 0 and world.connections == 0, "nothing is left")
end

print(`sounds: {count} checks, {failed} failed`)
process.exit(if failed == 0 then 0 else 1)
