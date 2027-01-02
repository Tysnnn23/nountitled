-- Life of the views: many random starts, cancels, deaths, respawns, streaming, late joins and leavers, with a body and
-- effects that sometimes break. Then the basic attack as everybody sees it, the blows and the steel sound. At the end nothing is left and every avatar is exactly as before.   lune run tests/client_life
local roblox = require("@lune/roblox")
local Mock = require("./client_mock")
local Vector3, CFrame, Enum = roblox.Vector3, Mock.CFrame, Mock.Enum

local passed = 0
local function check(isTrue, what)
	if not isTrue then
		error("FAILED: " .. what, 2)
	end
	passed += 1
end

math.randomseed(7)
local function chance(share)
	return math.random() < share
end

-- Stand-ins that count what is alive and check how they are called.
local alive = { Rig = 0, Fx = 0, AvatarPose = 0 }
local trouble = 0 -- probability of an error at each call
local calls = { final = 0, revert = 0 }
local told = {} -- hits and sounds, in order: { what, index or power, age, who }
local function tell(what, value, age, who)
	table.insert(told, { what = what, value = value, age = age, who = who })
end
local function heard(what) -- what has been told since the last time, of one kind
	local list = {}
	for _, entry in told do
		if entry.what == what then
			table.insert(list, entry)
		end
	end
	return list
end
local function risk(name)
	if trouble > 0 and chance(trouble) then
		error(name .. " broke on purpose")
	end
end
local function counted(kind)
	alive[kind] += 1
	local self = { isGone = false }
	function self.Destroy()
		check(not self.isGone or kind == "Fx", kind .. " destroyed once")
		if not self.isGone then
			self.isGone = true
			alive[kind] -= 1
		end
	end
	return self
end
local Rig = {}
local last -- the last body made
function Rig.new(template, character)
	check(template.Name == "Fighter" and character:IsA("Model"), "Rig.new arguments")
	risk("Rig.new")
	local self = counted("Rig")
	self.landed, self.alpha, self.last = 0, 1, -1
	last = self
	function self:Transformation(t, dt)
		check(not self.isGone and dt > 0 and t >= 1 and t <= 9 and t >= self.last, `t goes forward in the body: {t}`)
		self.last = t
		self.landed = math.floor(math.max(t - 5, 0) / 0.72)
		risk("Transformation")
	end
	function self:Transformed(dt, motion)
		check(not self.isGone and self.last == 9, "the last state is reached before the idle")
		check(motion.speed == motion.speed and type(motion.grounded) == "boolean", "motion")
		self.grounded, self.speed, self.stands = motion.grounded, motion.speed, true
		risk("Transformed")
	end
	function self:Strike(index, age)
		check(not self.isGone and self.stands, "the body stands before it hits")
		check(index >= 1 and index <= 4 and index % 1 == 0 and age >= 0 and age < 0.75, `hit {index}, {age} s old`)
		tell("body", index, age, character)
		risk("Strike")
	end
	function self:SetVisible(alpha)
		check(alpha >= 0 and alpha <= 1, "alpha")
		self.alpha = alpha
	end
	function self:Point(name)
		return character.HumanoidRootPart.CFrame * CFrame.new(0, if name == "Head" then 4 else 0, -1)
	end
	return self
end
local Fx = {}
function Fx.new(context)
	check(context.root:IsA("BasePart") and context.quality >= 1, "Fx.new arguments")
	risk("Fx.new")
	local self = counted("Fx")
	function self:SetRig(rig)
		check(rig and not rig.isGone, "SetRig with a living body")
		self.rig = rig
	end
	function self:Transformation(t, dt)
		check(not self.isGone and t >= 0 and t <= 9 and dt > 0, "effects time")
		check(not self.rig or not self.rig.isGone, "effects never keep a dead body")
		calls.final += if t == 9 then 1 else 0
		risk("Fx.Transformation")
	end
	function self:Transformed()
		check(not self.isGone and (not self.rig or not self.rig.isGone), "effects never keep a dead body")
		risk("Fx.Transformed")
	end
	function self:Strike(index, age)
		check(not self.isGone and index >= 1 and index <= 4 and age >= 0, "effects of a hit")
		tell("streaks", index, age, context.character)
		risk("Fx.Strike")
	end
	function self:Impact(at, index)
		check(not self.isGone and typeof(at) == "Vector3" and index >= 1, "effects of a blow")
		tell("burst", index, 0, context.character)
		risk("Fx.Impact")
	end
	function self:Revert(at)
		check(typeof(at) == "CFrame", "Revert frame")
		calls.revert += 1
	end
	return self
end
local AvatarPose = {}
function AvatarPose.new()
	risk("AvatarPose.new")
	local self = counted("AvatarPose")
	function self:Update(t)
		check(t >= 0 and t < 1, "pose time")
		risk("AvatarPose.Update")
	end
	return self
end

local client = Mock.client({ Fx = Fx, Rig = Rig, AvatarPose = AvatarPose })
local Config = client.module("Config")
Config.Sound.FileId = 123
local Sounds = client.module("Sounds")
for what, name in { ring = "bounce", swing = "strike", blow = "impact" } do -- the real ones, listened to
	local play = Sounds[name]
	Sounds[name] = function(where, value)
		check(if what == "blow" then typeof(where) == "Vector3" else where:IsA("BasePart"), name .. " at a place")
		check(type(value) == "number" and value > 0, name .. " with a number")
		tell(what, value, 0, if what == "blow" then where else where.Parent)
		risk("Sounds." .. name)
		return play(where, value)
	end
end
local template = Mock.make("Model", "Fighter", client.shared)
local Controller = client.module("Controller")
local Input = client.module("Input")
local quiet = Mock.connections
Controller.start()

local WATCHED = { "LocalTransparencyModifier", "Enabled", "CastShadow", "Transparency" }
local function picture(character) -- everything visible about an avatar
	local lines = {}
	for _, item in character:GetDescendants() do
		if not item:IsA("Sound") then
			for _, property in WATCHED do
				local ok, value = pcall(function()
					return item[property]
				end)
				if ok then
					table.insert(lines, `{item.Name}.{property}={value}`)
				end
			end
		end
	end
	table.insert(lines, tostring(character.Humanoid.CameraOffset))
	table.insert(lines, tostring(character.Humanoid.DisplayDistanceType))
	table.sort(lines)
	return table.concat(lines, "\n")
end
local function isHidden(character)
	return character.Head.LocalTransparencyModifier == 1
end
local function frames(seconds, rate)
	for _ = 1, math.ceil(seconds * (rate or 60)) do
		client.frame(1 / (rate or 60))
	end
end
local function start(who, age)
	who:SetAttribute("TransformStart", client.now - (age or 0))
	who:SetAttribute("TransformState", "Transforming")
end
local function stop(who)
	who:SetAttribute("TransformState", "Normal")
	who:SetAttribute("TransformStart", nil)
end
local function nothingLeft(what)
	check(alive.Rig == 0 and alive.Fx == 0 and alive.AvatarPose == 0, `{what}: {alive.Rig} bodies, {alive.Fx} effects, {alive.AvatarPose} poses left`)
	for _, item in client.game:GetDescendants() do
		check(not item:IsA("Sound") or item.Parent == client.game.SoundService, what .. ": a sound is left")
		check(not item:IsA("BillboardGui"), what .. ": a name is left")
		check(item.Name ~= "TransformationImpact", what .. ": the place of a blow is left")
	end
end

check(#client.preloaded == 2 and client.preloaded[1].SoundId == "rbxassetid://123", "the sound and the model are loaded before they are needed")

-- 1. the normal course, for the local player ------------------------------------------------------------------------------
local me = client.player
local body = client.character(me)
local before = picture(body)
start(me)
frames(0.9)
check(not isHidden(body) and alive.AvatarPose == 1 and alive.Rig == 1, "before the swap: avatar shown, body ready")
local function isPlaying(item)
	return item:IsA("Sound") and item.Playing
end
local playing = 0
for _, item in body.HumanoidRootPart:GetDescendants() do
	playing += if isPlaying(item) then 1 else 0
end
check(playing == 1, "the sound of the scene plays")
frames(0.2)
check(isHidden(body) and alive.AvatarPose == 0, "after the swap: avatar hidden, pose given back")
check(not body.HumanoidRootPart.Glow.Enabled and body.Head.face.LocalTransparencyModifier == 1, "face, lights")
local late = Mock.make("Part", "Handle", Mock.make("Accessory", "Cape", body))
check(late.LocalTransparencyModifier == 1, "a part added later is hidden too")
late.Parent:Destroy()
local steps, other = Mock.make("Sound", "Running", nil, { Volume = 0.65 }), Mock.make("Sound", "Splash", nil, { Volume = 0.65 })
steps.Parent, other.Parent = body.HumanoidRootPart, body.HumanoidRootPart
check(steps.Volume == 0 and other.Volume == 0.65, "the steps of the hidden avatar are not heard")
local sword = Mock.make("Tool", "Sword", me.Backpack)
local blade = Mock.make("Part", "Handle", sword)
sword.Parent = body
check(blade.LocalTransparencyModifier == 1, "a tool in the hand is hidden")
sword.Parent = me.Backpack
check(blade.LocalTransparencyModifier == 0 and blade.CastShadow == true, "a tool put away is as before")
sword:Destroy()
body.Head.LocalTransparencyModifier = 0.5 -- the camera scripts, zooming in
frames(0.05)
check(isHidden(body), "hidden again")
body.Head.LocalTransparencyModifier = 0 -- and out
frames(3)
local bent = (client.camera.CFrame.Position - client.look.Position).Magnitude
check(bent > 3 and client.camera.CameraType == roblox.Enum.CameraType.Custom, "the camera films without changing its type")
frames(5)
check(math.abs(body.Humanoid.CameraOffset.Y - 0.25 - Config.Look.CameraHeight) < 1e-4, "camera raised")
check(calls.final == 1, "effects reached 9 exactly once")
check(body.HumanoidRootPart:FindFirstChild("FighterName") == nil, "nobody sees his own name")
me:SetAttribute("TransformState", "Transformed")

-- released: he walks and turns, and the player turns his own camera, while the one of the shot comes back
local root = body.HumanoidRootPart
local stand, view, focus = root.CFrame, client.look, client.focus
check((client.camera.CFrame.Position - view.Position).Magnitude > 5, "the camera is still on its way at the release")
local previous = client.camera.CFrame - stand.Position
for i = 1, 120 do
	local at = stand.Position + Vector3.new(16 * i / 60, 0, 0)
	root.CFrame = CFrame.new(at) * CFrame.Angles(0, -math.pi / 2 * math.min(i / 8, 1), 0)
	local turned = CFrame.Angles(0, math.rad(i / 2), 0) * CFrame.Angles(math.rad(-15), 0, 0)
	client.focus = CFrame.new(at + Vector3.new(0, 2, 0))
	client.look = client.focus * turned * CFrame.new(0, 0, 12.5)
	client.frame(1 / 60)
	local now = client.camera.CFrame - at
	local moved, rotated = (now.Position - previous.Position).Magnitude * 60, math.deg(math.acos(math.min(now.LookVector:Dot(previous.LookVector), 1))) * 60
	check(i == 1 or moved < 45 and rotated < 140, `follows him without a jump: {moved} studs/s, {rotated} deg/s, {i / 60} s after the release`)
	previous = now
end
check(client.camera.CFrame == client.look and client.camera.FieldOfView == 70, "the player's camera again")
check(client.drift < 1e-5, `the controls, the camera scripts and the physics always find their own frame: {client.drift}`)
root.CFrame, client.look, client.focus = stand, view, focus
frames(18)
check(alive.Rig == 1 and alive.Fx == 1 and isHidden(body), "stays transformed")

-- in the air, in the sea, on a ladder
check(last.grounded, "on the ground")
client.ground = false
frames(0.3)
check(not last.grounded, "in the air")
client.sea = -4 -- below the feet
frames(0.3)
check(not last.grounded, "above the sea is in the air")
client.sea = 4 -- the centre of the body is at 3: under the surface
frames(0.3)
check(last.grounded, "a swimmer does not fall")
client.sea = nil
client.near = { Mock.make("Part", "Wall") }
frames(0.3)
check(not last.grounded, "a wall does not hold")
table.insert(client.near, Mock.make("TrussPart", "Ladder"))
frames(0.3)
check(last.grounded, "a climber does not fall")
client.ground, client.near = true, {}
stop(me)
frames(0.1)
check(calls.revert == 1 and isHidden(body), "the puff first")
frames(0.6)
check(not isHidden(body) and alive.Rig == 0, "the avatar is back")
check(steps.Volume == 0.65, "and its steps")
steps:Destroy()
other:Destroy()
frames(3.5)
nothingLeft("after the end")
check(picture(body) == before, "avatar and camera offset exactly as before")
check(#client.warnings == 0, "no warning: " .. table.concat(client.warnings, "; "))

-- 2. camera option, walls, cancel in the middle -------------------------------------------------------------------------------
me:SetAttribute("CameraEffects", false)
start(me)
for _ = 1, 11 * 60 do
	client.frame(1 / 60)
	check(client.camera.CFrame == client.look and client.camera.FieldOfView == 70, "option: the camera is never touched")
end
stop(me)
frames(4)
me:SetAttribute("CameraEffects", nil)
client.walls = function(from, direction, length) -- a wall at x = 5, a ceiling at y = 12, the ground at y = 0
	local nearest = length
	for _, plane in { { Vector3.xAxis, 5 }, { Vector3.yAxis, 12 }, { -Vector3.yAxis, 0 } } do
		local speed = direction:Dot(plane[1])
		if speed > 1e-6 then
			nearest = math.min(nearest, (plane[2] - from:Dot(plane[1]) - 0.45) / speed)
		end
	end
	return if nearest < length then math.max(nearest, 0) else nil
end
start(me)
for i = 1, 11 * 60 do
	client.frame(1 / 60)
	local at = client.camera.CFrame.Position
	check(at.X < 5 and at.Y < 12 and at.Y > 0, `inside the walls at {i / 60} s: {at}`)
end
client.walls = nil
stop(me)
frames(4)
start(me)
frames(4)
local eye = client.camera.CFrame.Position
stop(me)
for _ = 1, 90 do
	client.frame(1 / 60)
	local now = client.camera.CFrame.Position
	check((now - eye).Magnitude < 1.2, `a cancel never makes the camera jump: {(now - eye).Magnitude}`)
	eye = now
end
check((eye - client.look.Position).Magnitude < 1e-5, "camera back after a cancel")
frames(3)
nothingLeft("after a cancel")
check(picture(body) == before, "avatar as before after a cancel")

-- 3. first person: own body not seen from the inside ----------------------------------------------------------------------------
client.look = CFrame.new(0, 5, 0)
client.focus = CFrame.new(0, 5, -0.5)
start(me, 12)
frames(0.3)
check(alive.Rig == 1 and isHidden(body), "late start")
stop(me)
frames(1)
check(body.Head.LocalTransparencyModifier == 1, "first person: the fade of the camera scripts is given back, not 0")
frames(3)
client.look = CFrame.lookAt(Vector3.new(0, 9, 12), Vector3.new(0, 5, 0))
client.focus = CFrame.new(0, 5, 0)
me.Character:Destroy()
body = client.character(me)
check(picture(body) == before, "a new body is like the first")

-- 4. a missing model ----------------------------------------------------------------------------------------------------------------
template.Parent = nil
start(me)
frames(5)
check(not isHidden(body) and alive.Rig == 0 and alive.Fx == 1, "no model: avatar visible, effects run")
frames(7)
check(#client.warnings == 1 and client.warnings[1]:find("Fighter") ~= nil, "one clear warning")
stop(me)
frames(5)
nothingLeft("without a model")
template.Parent = client.shared
table.clear(client.warnings)

-- a body, then effects, that break in the middle ---------------------------------------------------------------------------------------
start(me)
frames(3)
check(isHidden(body), "hidden by the body")
trouble = 1
frames(0.05)
trouble = 0
frames(1)
check(not isHidden(body) and alive.Rig == 0, "the body broke: the avatar is shown again at once")
frames(7)
check((client.camera.CFrame.Position - client.look.Position).Magnitude < 1e-5, "and the camera still comes back")
stop(me)
frames(5)
nothingLeft("after a broken body")
local sane = Fx.new
Fx.new = function(context)
	local self = sane(context)
	self.Transformation = function()
		error("broken effects")
	end
	return self
end
start(me)
frames(3)
check(isHidden(body) and alive.Rig == 1 and alive.Fx == 0, "the effects broke: the body goes on without them")
Fx.new = sane
stop(me)
frames(5)
nothingLeft("after broken effects")
check(picture(body) == before, "avatar as before after errors")

-- the name and the health of another player, above the fighter instead of inside him ------------------------------------------------------
local Distance, Bar = Enum.HumanoidDisplayDistanceType, Enum.HumanoidHealthDisplayType
local friend = Mock.make("Player", "Ami", client.game.Players, { DisplayName = "Le Brave" })
Mock.make("Backpack", "Backpack", friend)
local theirs = client.character(friend)
local human = theirs.Humanoid
human.DisplayDistanceType, human.HealthDisplayType = Distance.Viewer, Bar.DisplayWhenDamaged
human.NameDisplayDistance, human.HealthDisplayDistance, human.MaxHealth = 100, 50, 100
local asBefore = picture(theirs)
local function tag()
	return theirs.HumanoidRootPart:FindFirstChild("FighterName")
end
start(friend)
frames(0.9)
check(not tag() and human.DisplayDistanceType == Distance.Viewer, "the default name as long as the avatar is there")
frames(1)
check(tag() and tag().Enabled and human.DisplayDistanceType == Distance.None, "one name only, ours")
check(tag().Label.Text == "Le Brave" and tag().Label.Visible and not tag().Health.Visible, "the same name, no bar at full health")
check(tag().StudsOffsetWorldSpace.Y > 5 and math.abs(tag().StudsOffsetWorldSpace.Z + 1) < 1e-5, "above the head of the fighter")
human.Health = 25
frames(0.1)
check(tag().Health.Visible and tag().Health.Fill.Size.X.Scale == 0.25, "a bar when hurt")
theirs.HumanoidRootPart.CFrame = CFrame.new(0, 3, -70)
frames(0.1)
check(tag().Enabled and not tag().Health.Visible, "each at its own distance")
theirs.HumanoidRootPart.CFrame = CFrame.new(0, 3, -150)
frames(0.1)
check(not tag().Enabled, "too far")
theirs.HumanoidRootPart.CFrame = CFrame.new(0, 3, 0)
human.NameDisplayDistance, human.HealthDisplayType = 0, Bar.AlwaysOff
frames(0.1)
check(not tag().Enabled, "a name hidden by the game stays hidden")
human.NameDisplayDistance, human.HealthDisplayType, human.Health = 100, Bar.DisplayWhenDamaged, 100
stop(friend)
frames(0.7)
check(not tag() and picture(theirs) == asBefore, "the default name is back with the avatar")
frames(4)
start(friend, 12)
frames(0.3)
check(tag(), "late joiner")
trouble = 1
frames(0.05)
trouble = 0
check(not tag() and picture(theirs) == asBefore, "the body broke: the default name is back")
stop(friend)
frames(5)
start(friend, 12)
frames(0.3)
human.Health = 0 -- the server ends it
stop(friend)
frames(5)
check(not tag() and picture(theirs) == asBefore, "the default name is back after a death")
human.Health, human.DisplayDistanceType = 100, Distance.None
start(friend, 12)
frames(0.3)
check(isHidden(theirs) and not tag(), "no name at all: nothing to move")
stop(friend)
frames(5)
check(human.DisplayDistanceType == Distance.None, "and still none")
human.DisplayDistanceType = Distance.Viewer
start(friend, 12)
frames(0.3)
theirs:Destroy()
friend:Destroy()
frames(0.1)
nothingLeft("after a player who left")
table.clear(client.warnings)

-- 5. the basic attack ------------------------------------------------------------------------------------------------------------------------
local FRAME = 1 / 60
local function near(a, b, error)
	return math.abs(a - b) <= (error or 1e-6)
end
local function click()
	client.release(client.press("MouseButton1"))
end
local function answer(character, index, start) -- what the server writes
	character:SetAttribute("StrikeIndex", index)
	character:SetAttribute("StrikeStart", start)
end
Input.start()
start(me)
frames(2)
table.clear(told)
last.landed = 0
frames(6.9)
check(#heard("ring") == 0, "during the 9 seconds the steel is in the sound of the scene")
frames(0.2)
me:SetAttribute("TransformState", "Transformed")
frames(3) -- the camera is back
table.clear(told)

-- seen at once; the answer of the server, later, plays nothing
click()
local began = client.now
client.frame(FRAME)
check(#heard("body") == 1 and told[1].value == 1, "the body hits in the frame of the click")
check(#heard("streaks") == 1 and #heard("swing") == 1 and near(heard("body")[1].age, 0), "with its streaks and its sound")
frames(0.2)
answer(body, 1, began + 0.05)
frames(0.3)
check(#heard("body") == 1 and #heard("swing") == 1, "the answer does not play it again")
click()
client.frame(FRAME)
answer(body, 2, client.now)
check(#heard("body") == 2 and heard("body")[2].value == 2, "the second one")
frames(1.5)
body:SetAttribute("StrikeStart", nil) -- the series is over
body:SetAttribute("StrikeIndex", nil)
frames(0.5)
check(#heard("body") == 2 and #heard("streaks") == 2 and #heard("swing") == 2, "nothing more")

-- the steel: full when he hovers, less when he moves, more after a jump, never a rattle; and the camera stays still
table.clear(told)
local function touch(motion)
	last.landed += 1
	client.frame(FRAME)
	check(client.camera.CFrame == client.look, "once transformed a landing does not shake the camera")
	local list = heard("ring")
	table.clear(told)
	return if #list == 1 then list[1].value else nil
end
root = body.HumanoidRootPart
root.AssemblyLinearVelocity = Vector3.zero -- no physics here: the slide of the hits would last
frames(0.5)
local idle = touch()
check(idle and idle >= 0.7 and idle < 1, `hovering: {idle}`)
frames(0.05)
check(touch() == nil, "not twice within 0.15 s")
frames(0.2)
root.AssemblyLinearVelocity = Vector3.new(0, 0, -16)
frames(0.5)
local moving = touch()
check(moving and moving > 0.2 and moving < idle, `moving: {moving}`)
root.AssemblyLinearVelocity = Vector3.zero
client.ground = false
frames(0.7)
client.ground = true
client.frame(FRAME)
check(touch() == 1, "the landing of a real jump")
frames(0.5)
check(near(touch() or 0, idle), "hovering again")
client.ground = false
frames(0.15)
client.ground = true
frames(0.02)
check((touch() or 1) < 1, "a small step is no jump")

-- the slide of a hit is not a run
root.AssemblyLinearVelocity = Vector3.zero
frames(1)
click()
root.AssemblyLinearVelocity = Vector3.new(0, 0, -26)
local quickest = 0
for _ = 1, 10 do
	client.frame(FRAME)
	quickest = math.max(quickest, last.speed)
end
root.AssemblyLinearVelocity = Vector3.zero
for _ = 1, 30 do
	client.frame(FRAME)
	quickest = math.max(quickest, last.speed)
end
check(quickest < 0.5, `the legs do not run during the slide: {quickest}`)
root.AssemblyLinearVelocity = Vector3.new(0, 0, -16)
frames(0.5)
click()
frames(0.1)
check(last.speed > 15, "but he goes on running if he was")
root.AssemblyLinearVelocity = Vector3.zero
frames(3)

-- somebody else
table.clear(told)
local rival = Mock.make("Player", "Rival", client.game.Players, { UserId = 77 })
me.UserId = 11
Mock.make("Backpack", "Backpack", rival)
local his = client.character(rival)
his.HumanoidRootPart.CFrame = CFrame.new(20, 3, 0)
answer(his, 3, client.now - 0.5) -- he was hitting before we came
start(rival, 20)
frames(0.3)
check(#heard("body") == 0 and #heard("swing") == 0, "a hit that is over is not played")
local theirBody = last
answer(his, 2, client.now - 0.12)
client.frame(FRAME)
local seen = heard("body")
check(#seen == 1 and seen[1].value == 2 and seen[1].who == his and near(seen[1].age, 0.12), `at its true age: {seen[1] and seen[1].age}`)
check(near(heard("streaks")[1].age, 0.12) and #heard("swing") == 1, "like the streaks; the sound is not too late")
frames(1)
check(#heard("body") == 1, "once")
answer(his, 4, client.now - 0.4)
client.frame(FRAME)
check(#heard("body") == 2 and near(heard("body")[2].age, 0.4) and #heard("swing") == 1, "a hit almost over: seen from there, not heard")
answer(his, 9, client.now)
his:SetAttribute("StrikeStart", "now")
frames(0.1)
his:SetAttribute("StrikeIndex", nil)
his:SetAttribute("StrikeStart", client.now)
frames(0.1)
check(#heard("body") == 2, "values that mean nothing are ignored")
his.HumanoidRootPart.CFrame = CFrame.new(900, 3, 0)
frames(0.5)
table.clear(told)
answer(his, 1, client.now)
local sentAt = client.now
frames(0.2)
seen = heard("body")
check(#seen == 1 and seen[1].age < 0.1 and #heard("swing") == 0, "far away: drawn less often, not heard")
theirBody.landed += 1
frames(0.2)
check(#heard("ring") == 0, "nor his steel")
his.HumanoidRootPart.CFrame = CFrame.new(20, 3, 0)
frames(0.5)
table.clear(told)

-- streamed out in the middle of a hit, and back before its end, then after it
answer(his, 4, client.now)
frames(0.1)
his.Parent = nil
frames(0.1)
his.Parent = client.workspace
frames(0.1)
seen = heard("body")
check(#seen == 2 and seen[2].age > 0.19 and seen[2].age < 0.26, `back in the middle of the same hit: {#seen}`)
his.Parent = nil
frames(1)
his.Parent = client.workspace
frames(0.2)
check(#heard("body") == 2, "back too late for it")

-- blows that land
local Impact = client.shared.Remotes.Impact
local function blow(...)
	Mock.fire(Impact, "OnClientEvent", ...)
	local most = 0
	for _ = 1, 45 do
		client.frame(FRAME)
		local frame = client.camera.CFrame
		most = math.max(most, (frame.Position - client.look.Position).Magnitude)
	end
	return most
end
frames(1)
table.clear(told)
local own = blow(11, 1, Vector3.new(0, 4, -6), his)
check(#heard("burst") == 1 and heard("burst")[1].who == body and #heard("blow") == 1, "a burst by the effects of the attacker, and its sound")
local strong = blow(11, 4, Vector3.new(0, 4, -6), his)
check(own > 0.02 and own < 0.12 and strong > own and strong < 0.25, `a small bump, more for the last hit: {own}, {strong} studs`)
table.clear(told)
check(near(blow(77, 1, Vector3.new(0, 4, 0), body), own, 0.02) and heard("burst")[1].who == his, "the one who is hit feels it too")
check(blow(77, 4, Vector3.new(50, 4, 0), Mock.make("Model", "Dummy")) == 0, "the others do not")
table.clear(told)
Mock.fire(Impact, "OnClientEvent", 11, 2, Vector3.new(0, 4, -6), his)
Mock.fire(Impact, "OnClientEvent", 11, 2, Vector3.new(2, 4, -6), his)
Mock.fire(Impact, "OnClientEvent", 77, 2, Vector3.new(2, 4, -6), his)
check(#heard("burst") == 3 and #heard("blow") == 2, "one blow on two enemies: two bursts, one sound")
table.clear(told)
blow(12345, 1, Vector3.new(0, 4, 0), his)
check(#heard("burst") == 0 and #heard("blow") == 1, "an attacker who is not there: only the sound")
blow("x", 1, Vector3.zero)
blow(11, nil, Vector3.zero)
blow(11, 1, nil)
blow()
check(#heard("blow") == 1, "values that mean nothing are ignored")
me:SetAttribute("CameraEffects", false)
check(blow(11, 4, Vector3.new(0, 4, -6), his) == 0, "no bump for who does not want any")
me:SetAttribute("CameraEffects", nil)

-- each part may break alone
check(#client.warnings == 0, "no warning so far: " .. table.concat(client.warnings, "; "))
trouble = 1
last = nil
local guarded = Rig.new
Mock.fire(Impact, "OnClientEvent", 11, 2, Vector3.new(0, 4, -6), his)
trouble = 0
check(#client.warnings == 2, `the burst and the sound broke: {#client.warnings} warnings`)
frames(0.5)
table.clear(told)
local broken = { body = true }
Rig.new = function(...)
	local self = guarded(...)
	self.Strike = function()
		error("broken hit")
	end
	return self
end
stop(me)
frames(5)
start(me, 12)
me:SetAttribute("TransformState", "Transformed")
frames(0.3)
click()
frames(0.5)
click()
frames(0.5)
check(#client.warnings == 3 and alive.Rig == 2 and isHidden(body) and #heard("streaks") == 2, "a hit that breaks: the body stays, one warning")
Rig.new = guarded
table.clear(client.warnings)

-- death in the middle of a hit
local held = client.press("MouseButton1")
frames(0.6)
body.Humanoid.Health = 0
stop(me)
table.clear(told)
frames(5)
check(#heard("body") == 0 and not isHidden(body), "no hit after the death")
client.release(held)
body:Destroy()
body = client.character(me)
start(me, 12)
me:SetAttribute("TransformState", "Transformed")
frames(0.3)
click()
client.frame(FRAME)
check(heard("body")[1].value == 1 and heard("body")[1].who == body, "the new body starts with the first hit")
stop(me)
stop(rival)
frames(6)
his:Destroy()
rival:Destroy()
frames(0.1)
nothingLeft("after the hits")
check(picture(body) == before, "avatar as before after the hits")
table.clear(client.warnings)

-- 6. storms -------------------------------------------------------------------------------------------------------------------------
local players = client.game.Players
local others = {}
local function join()
	local who = Mock.make("Player", "Joueur" .. #others, players, { UserId = math.random(100, 1e6) })
	Mock.make("Backpack", "Backpack", who)
	table.insert(others, who)
	return who
end
local pictures = {} -- character -> as it was
local function respawn(who)
	if who.Character then
		pictures[who.Character] = nil
		who.Character:Destroy()
		who.Character = nil
	end
	local fresh = client.character(who)
	fresh.HumanoidRootPart.CFrame = CFrame.new(math.random(-300, 300), 3, math.random(-300, 300))
	pictures[fresh] = picture(fresh)
end
local function storm(seconds, risky)
	trouble = risky
	for _ = 1, seconds * 30 do
		if #others < 8 and chance(0.02) then
			join()
		end
		for index, who in { me, unpack(others) } do
			if chance(0.01) then
				start(who, if chance(0.3) then math.random() * 14 else 0)
			elseif chance(0.004) then
				who:SetAttribute("TransformState", "Transformed")
			elseif chance(0.01) then
				stop(who)
			elseif chance(0.006) then
				respawn(who)
			elseif who.Character and chance(0.006) then -- streamed out, and back in with the same model
				local character = who.Character
				local root = character:FindFirstChild("HumanoidRootPart")
				if root and chance(0.5) then
					root.Parent = nil
					client.frame(1 / 30)
					root.Parent = character
				elseif root then
					character.Parent = nil
					client.frame(1 / 30)
					character.Parent = client.workspace
				end
			elseif who.Character and chance(0.05) then -- hits, blows, landings
				if who == me then
					local input = client.press("MouseButton1", nil, chance(0.1))
					if chance(0.7) then
						client.release(input)
					end
				end
				if chance(0.8) then
					who.Character:SetAttribute("StrikeIndex", math.random(1, 4))
					who.Character:SetAttribute("StrikeStart", client.now - math.random() * 0.6)
				else
					who.Character:SetAttribute("StrikeStart", nil)
				end
				Mock.fire(client.shared.Remotes.Impact, "OnClientEvent", who.UserId, math.random(1, 4), Vector3.new(0, 4, 0), me.Character)
				if last then
					last.landed += 1
				end
			elseif index > 1 and chance(0.003) then
				if who.Character then
					pictures[who.Character] = nil
					who.Character:Destroy()
				end
				who:Destroy()
				table.remove(others, table.find(others, who)) -- not by index: several may leave in the same frame
			end
		end
		client.frame(1 / math.random(20, 90))
	end
	trouble = 0
	for _, who in { me, unpack(others) } do
		stop(who)
	end
	frames(6)
end
pictures[body] = before
for round = 1, 12 do
	storm(25, if round % 2 == 0 then 0.01 else 0)
	nothingLeft(`storm {round}`)
	for character, old in pictures do
		local now = picture(character)
		check(now == old, `storm {round}: an avatar is not as before:\n{old}\n--\n{now}`)
	end
	check(client.camera.CFrame == client.look and client.camera.FieldOfView == 70, `storm {round}: camera`)
end
check(client.drift < 1e-4, "the camera never drifted")

-- 7. stopped in full action -----------------------------------------------------------------------------------------------------------
start(me, 3)
frames(1)
Controller.stop()
Input.stop()
nothingLeft("after stop")
check(client.game.SoundService:FindFirstChild("TransformationSoundReady") == nil, "the spare sound is gone")
check(picture(me.Character) == pictures[me.Character], "avatar as before after stop")
check(next(client.bound) == nil and Mock.connections == quiet, `no connection left: {Mock.connections - quiet}`)
print(`client_life: {passed} checks ok, {#client.warnings} kinds of provoked errors contained`)
