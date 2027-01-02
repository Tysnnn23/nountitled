-- Life of the views: many random starts, cancels, deaths, respawns, streaming, late joins and leavers, with a body and
-- effects that sometimes break. Then the basic attack and the special ones as everybody sees them, the blows and the steel sound. At the end nothing is left and every avatar is exactly as before.   lune run tests/client_life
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
		check(type(self.room) == "number" and self.room >= 0, "the room in front of him is written before")
		self.grounded, self.speed, self.stands = motion.grounded, motion.speed, true
		risk("Transformed")
	end
	function self:Strike(index, age)
		check(not self.isGone and self.stands, "the body stands before it hits")
		check(index >= 1 and index <= 4 and index % 1 == 0 and age >= 0 and age < 0.75, `hit {index}, {age} s old`)
		tell("body", index, age, character)
		risk("Strike")
	end
	function self:Attack(id, age)
		check(not self.isGone and self.stands, "the body stands before it attacks")
		check(id == "KongGun" and age >= 0 and age < 1.25, `attack {id}, {age} s old`)
		tell("gun body", id, age, character)
		risk("Rig.Attack")
	end
	function self:StopAttack()
		check(not self.isGone, "a living body lets go of it")
		tell("gun body stops", nil, 0, character)
		risk("Rig.StopAttack")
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
	function self:Attack(id, age)
		check(not self.isGone and id == "KongGun" and age >= 0 and age < 1.25, "effects of an attack")
		tell("gun lines", id, age, context.character)
		risk("Fx.Attack")
	end
	function self:StopAttack()
		check(not self.isGone, "living effects let go of it")
		tell("gun lines stop", nil, 0, context.character)
		risk("Fx.StopAttack")
	end
	function self:AttackImpact(id, at, way, isHit)
		check(not self.isGone and id == "KongGun" and typeof(at) == "Vector3" and typeof(way) == "Vector3" and type(isHit) == "boolean", "effects of its blow")
		tell("gun burst", isHit, 0, context.character)
		risk("Fx.AttackImpact")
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
local gunSounds = {} -- each sound of an attack: how loud it was last asked to be, and if it is over
do
	local play, land = Sounds.attack, Sounds.attackImpact
	Sounds.attack = function(root, id, age)
		check(root:IsA("BasePart") and id == "KongGun" and age >= 0 and age < 1.25, "the sound of an attack")
		tell("gun voice", id, age, root.Parent)
		risk("Sounds.attack")
		local sound = play(root, id, age)
		if not sound then
			return nil
		end
		local own = { level = 1, isOver = false }
		table.insert(gunSounds, own)
		return {
			Fade = function(_, level)
				check(not own.isOver and level <= own.level and level >= 0, "it only goes down")
				own.level = level
				sound:Fade(level)
			end,
			Destroy = function()
				own.isOver = true
				sound:Destroy()
			end,
		}
	end
	Sounds.attackImpact = function(at, id, isHit)
		check(typeof(at) == "Vector3" and id == "KongGun" and type(isHit) == "boolean", "the sound of its blow")
		tell("gun blow", isHit, 0, at)
		risk("Sounds.attackImpact")
		return land(at, id, isHit)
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

-- 6. the special attack -----------------------------------------------------------------------------------------------------------------
local GUN = "KongGun"
local gun = Config.Attacks[GUN]
local GunImpact = client.shared.Remotes.AttackImpact
local function gunAnswer(character, start) -- what the server writes; nil: over, or interrupted
	character:SetAttribute("AttackName", if start then GUN else nil)
	character:SetAttribute("AttackStart", start)
end
local function lens() -- how far the camera is from the player's own: studs backward, studs to the right and up, degrees
	local slide = client.look:PointToObjectSpace(client.camera.CFrame.Position)
	return slide.Z, slide * Vector3.new(1, 1, 0), client.camera.FieldOfView - 70
end
local ASIDE = Vector3.new(gun.Camera.Aside, gun.Camera.Up, 0)
local AWAY = gun.Launch + gun.Camera.Stay + gun.Camera.Home -- seconds after which the camera is the player's again
local function gunReady() -- rested, and the server too
	gunAnswer(body, nil)
	root.AssemblyLinearVelocity = Vector3.zero
	frames(gun.Cooldown + 0.5)
	table.clear(told)
	check(client.camera.CFrame == client.look and client.camera.FieldOfView == 70, "the player's own camera at rest")
end

local function begin() -- a healthy body, transformed for a while
	stop(me)
	frames(5)
	start(me, 12)
	me:SetAttribute("TransformState", "Transformed")
	frames(0.3)
end
begin()

-- seen, heard and felt at once; the answer changes nothing
gunReady()
check(Input.attack(GUN), "it starts")
began = client.now
local back, forward, narrow, wide, farthest = 0, 0, 0, 0, 0
local isBack
local aside, sideways, quickestSide = Vector3.zero, 0, 0
quickest = 0
for i = 1, 90 do
	client.frame(FRAME)
	if i == 1 then
		check(#heard("gun body") == 1 and #heard("gun lines") == 1 and #heard("gun voice") == 1, "body, effects and sound in the frame of the key")
		check(near(heard("gun body")[1].age, 0) and near(heard("gun voice")[1].age, FRAME, FRAME), "from their start")
	elseif i == 6 then
		gunAnswer(body, began + 0.05)
	elseif i == 82 then
		gunAnswer(body, nil)
	end
	local age = client.now - began
	local slide, shift, degrees = lens()
	check((client.camera.CFrame.LookVector - client.look.LookVector).Magnitude < 1e-5, "it never turns: he still looks where he aims")
	quickestSide = math.max(quickestSide, (shift - aside).Magnitude)
	aside, sideways = shift, math.max(sideways, shift.Magnitude)
	check(sideways < 1e-4 or (shift - ASIDE * (shift.Magnitude / ASIDE.Magnitude)).Magnitude < 1e-3, "aside and up, straight")
	if age >= gun.At - FRAME and age <= gun.Launch + gun.Camera.Stay then
		check((shift - ASIDE).Magnitude < 1e-3, `out of his back when the blow comes, and as long as the enemy flies: {shift}`)
	end
	if age < gun.Launch then
		check(slide >= 0 and degrees <= 0, `back while he gathers his strength: {slide}, {degrees}`)
	end
	back, forward = math.max(back, slide), math.min(forward, slide)
	narrow, wide = math.min(narrow, degrees), math.max(wide, degrees)
	quickest = math.max(quickest, last.speed)
	if age >= AWAY + 1e-6 then
		isBack = true
		check(client.camera.CFrame == client.look and client.camera.FieldOfView == 70, `exactly the player's camera again {age} s after the start`)
	end
end
check(sideways < ASIDE.Magnitude + 1e-3 and quickestSide < 1.6 * ASIDE.Magnitude / math.min(gun.Launch, gun.Camera.Home) * FRAME, `smoothly: {quickestSide} studs in a frame`)
check(AWAY < gun.Length and ASIDE.Magnitude < 6, "a small move, over before he walks again")
check(near(back, gun.Camera.Back, 0.05) and near(narrow, -gun.Camera.Narrow, 0.1), `back {back} studs, {narrow} degrees`)
check(forward < -gun.Camera.Forward * 0.75 and wide > gun.Camera.Wide * 0.75, `then forward {forward} studs, {wide} degrees`)
check(isBack and #heard("gun body") == 1 and #heard("gun lines") == 1 and #heard("gun voice") == 1, "the answer plays nothing again")
check(#heard("gun body stops") == 0 and #heard("gun lines stop") == 0 and gunSounds[#gunSounds].level == 1, "and its end interrupts nothing")
check(quickest < 1, `the legs do not run during the spring: {quickest}`)

-- interrupted: the body, the effects, the sound and the camera let go of it, smoothly
for _, age in { 0.3, 0.6 } do
	gunReady()
	Input.attack(GUN)
	local started = client.now
	frames(0.1)
	gunAnswer(body, started + 0.05)
	while client.now - started < age - 1e-6 do
		client.frame(FRAME)
	end
	local slideBefore, asideBefore, degreesBefore = lens()
	check(math.abs(slideBefore) > 0.5 and asideBefore.Magnitude > 1, "the camera is away")
	gunAnswer(body, nil)
	client.frame(FRAME)
	local sound = gunSounds[#gunSounds]
	check(#heard("gun body stops") == 1 and #heard("gun lines stop") == 1, "told once to the body and to the effects")
	local previous = slideBefore
	for i = 1, 14 do
		local slide, shift, degrees = lens()
		check(shift.Magnitude <= asideBefore.Magnitude + 1e-6 and (shift - asideBefore).Magnitude < 0.8, `nor aside: {(shift - asideBefore).Magnitude}`)
		asideBefore = shift
		check(math.abs(slide) <= math.abs(previous) + 1e-6 and math.abs(degrees) <= math.abs(degreesBefore) + 1e-6, "the camera only comes back")
		check(math.abs(slide - previous) < 0.8, `without a jump: {slide - previous} studs`)
		previous = slide
		client.frame(FRAME)
		check(i < 8 or sound.isOver, "the sound is gone after a tenth of a second")
	end
	check(sound.level < 0.35 and client.camera.CFrame == client.look and client.camera.FieldOfView == 70, `the sound went down first ({sound.level}), the camera is the player's`)
	frames(1)
	check(#heard("gun body") == 1 and #heard("gun body stops") == 1, "and that is all")
end

-- walls behind him, first person, and who wants none of it
gunReady()
client.walls = function(from, direction, length) -- a wall 0.9 stud behind the player's camera
	local speed = direction:Dot(-client.look.LookVector)
	local free = (0.9 - (from - client.look.Position):Dot(-client.look.LookVector) - 0.45) / math.max(speed, 1e-9)
	return if speed > 1e-6 and free < length then math.max(free, 0) else nil
end
Input.attack(GUN)
back = 0
for _ = 1, 90 do
	client.frame(FRAME)
	back = math.max(back, (lens()))
end
check(back < 0.46, `not through the wall behind him: {back}`)
for _, side in { 1, -1 } do -- a wall beside the camera, 1.5 studs from it, that ends in the middle of the attack
	gunReady()
	local started, out = client.now, client.look.RightVector * side
	client.walls = function(from, direction, length, radius)
		local speed = direction:Dot(out)
		local free = (1.5 - (from - client.look.Position):Dot(out) - radius) / math.max(speed, 1e-9)
		return if client.now - started < 0.7 and speed > 1e-6 and free < length then math.max(free, 0) else nil
	end
	Input.attack(GUN)
	local isBlocked = side * gun.Camera.Aside > 0
	local most, later, shiftBefore = 0, 0, Vector3.zero
	gunAnswer(body, started)
	for _ = 1, 90 do
		client.frame(FRAME)
		local _, shift = lens()
		later = math.max(later, shift.Magnitude)
		if client.now - started < 0.7 then
			most = math.max(most, side * shift.X)
		end
		check((shift - shiftBefore).Magnitude < 0.5, `nor by a jump once it is past: {(shift - shiftBefore).Magnitude}`)
		shiftBefore = shift
	end
	check(most < 1.5 - 0.45 and (not isBlocked or most > 0.3), `not through the wall beside him: {most}`)
	check(later > ASIDE.Magnitude * 0.7, `but aside all the same where there is none, or once it is past: {later}`)
	gunAnswer(body, nil)
end
client.walls = nil
gunReady()
local wasLook, wasFocus = client.look, client.focus
client.look, client.focus = CFrame.new(0, 5, 0), CFrame.new(0, 5, -0.5)
Input.attack(GUN)
gunAnswer(body, client.now)
for _ = 1, 90 do
	client.frame(FRAME)
	check((client.camera.CFrame.Position - client.look.Position).Magnitude < 1e-6, "first person: the eye stays in the head")
end
gunAnswer(body, nil)
gunReady() -- near him, less is enough to see past him
client.look = CFrame.lookAt(client.focus.Position + Vector3.new(0, 1, 4), client.focus.Position)
Input.attack(GUN)
gunAnswer(body, client.now)
sideways = 0
for _ = 1, 90 do
	client.frame(FRAME)
	local _, shift = lens()
	sideways = math.max(sideways, shift.Magnitude)
end
check(near(sideways, ASIDE.Magnitude * math.sqrt(17) / 12.5, 1e-3), `and less aside from near: {sideways}`)
gunAnswer(body, nil)
client.look, client.focus = wasLook, wasFocus
for _, refuse in { function(isOn)
	me:SetAttribute("CameraEffects", if isOn then false else nil)
end, function(isOn)
	client.game.GuiService.ReducedMotionEnabled = isOn
end } do
	gunReady()
	refuse(true)
	Input.attack(GUN)
	for i = 1, 90 do
		client.frame(FRAME)
		check(client.camera.CFrame == client.look and client.camera.FieldOfView == 70, "the camera is never touched")
		if i == 45 then
			Mock.fire(GunImpact, "OnClientEvent", 11, GUN, Vector3.new(0, 4, -6), -Vector3.zAxis, his)
		end
	end
	check(#heard("gun body") == 1 and #heard("gun burst") == 1, "everything else is there")
	refuse(false)
end
gunReady()
Input.attack(GUN)
frames(0.3)
me:SetAttribute("CameraEffects", false)
client.frame(FRAME)
check(client.camera.CFrame == client.look and client.camera.FieldOfView == 70, "switched off in the middle: at once")
me:SetAttribute("CameraEffects", nil)
frames(2)

-- a hit, then the attack once its blow is out: the body goes on from one to the other
gunReady()
click()
client.frame(FRAME)
Input.attack(GUN)
frames(0.05)
check(#heard("body") == 1 and #heard("gun body") == 0, "the blow first")
frames(0.6)
check(#heard("body") == 1 and #heard("gun body") == 1 and heard("gun body")[1].age < 0.02, "then the attack, from its start")
frames(2)

-- somebody else: at its true age, for who arrives in the middle too
gunAnswer(his, client.now - 0.12)
table.clear(told)
client.frame(FRAME)
seen = heard("gun body")
check(#seen == 1 and seen[1].who == his and near(seen[1].age, 0.12), `at its true age: {seen[1] and seen[1].age}`)
check(near(heard("gun lines")[1].age, 0.12) and near(heard("gun voice")[1].age, 0.12, 1.1 * FRAME), "effects and sound too")
check(client.camera.CFrame == client.look and client.camera.FieldOfView == 70, "the camera of the others does not move")
frames(1.2)
gunAnswer(his, nil)
frames(0.3)
check(#heard("gun body") == 1 and #heard("gun body stops") == 0, "once, to its end")
gunAnswer(his, client.now)
frames(0.3)
gunAnswer(his, nil)
client.frame(FRAME)
check(#heard("gun body stops") == 1 and #heard("gun lines stop") == 1, "interrupted in front of us")
frames(0.5)
gunAnswer(his, client.now - 3)
frames(0.2)
his:SetAttribute("AttackName", "Nothing")
his:SetAttribute("AttackStart", client.now)
frames(0.2)
his:SetAttribute("AttackName", GUN)
his:SetAttribute("AttackStart", "now")
frames(0.2)
check(#heard("gun body") == 2 and #heard("gun voice") == 2, "one that is over, and values that mean nothing, are ignored")
gunAnswer(his, nil)
his.HumanoidRootPart.CFrame = CFrame.new(900, 3, 0)
frames(0.5)
table.clear(told)
gunAnswer(his, client.now)
frames(0.3)
check(#heard("gun body") == 1 and heard("gun body")[1].age < 0.11 and #heard("gun voice") == 0, "far away: seen, not heard")
his.HumanoidRootPart.CFrame = CFrame.new(20, 3, 0)
frames(1.5)
gunAnswer(his, client.now)
table.clear(told)
frames(0.2)
his.Parent = nil -- streamed out in the middle, and back
frames(0.2)
his.Parent = client.workspace
frames(0.2)
seen = heard("gun body")
check(#seen == 2 and seen[2].age > 0.38 and seen[2].age < 0.48 and #heard("gun voice") == 2 and heard("gun voice")[2].age > 0.38, `back in the middle of it: {#seen}, {seen[2] and seen[2].age}`)
his.Parent = nil
frames(1.5)
his.Parent = client.workspace
frames(0.3)
check(#heard("gun body") == 2, "back too late for it")
gunAnswer(his, nil)
stop(rival)
frames(5)
gunAnswer(his, client.now - 0.6)
table.clear(told)
start(rival, 20)
frames(0.2)
seen = heard("gun body")
check(#seen == 1 and seen[1].age > 0.6 and seen[1].age < 0.66, `who was not there when it started: {seen[1] and seen[1].age}`)
frames(1)
gunAnswer(his, nil)

-- what stands in front of him, for his fist: for every fighter, as long as his arm may be long, and asked to the world only then
do
	local rays = 0
	local function front(distance, who) -- a wall that far in front of who
		client.walls = function(from, direction, length, radius)
			if math.abs(direction.Y) > 0.01 then
				return nil
			end
			rays += 1
			local look = who.HumanoidRootPart.CFrame.LookVector
			local speed = direction:Dot(look)
			local free = (distance - (from - who.HumanoidRootPart.Position):Dot(look)) / math.max(speed, 1e-9) - radius
			return if speed > 0.5 and free >= 0 and free < length then free else nil
		end
	end
	for _, who in { body, his } do
		if who == body then
			begin() -- `last` is the body made last
			gunReady()
		else
			stop(rival)
			frames(5)
			start(rival, 20)
		end
		frames(1)
		front(9, who)
		rays = 0
		frames(0.3)
		check(rays == 0 and last.room == math.huge, "nothing is asked and nothing stops him without an attack")
		if who == body then
			check(Input.attack(GUN), "it starts")
			gunAnswer(body, client.now)
		else
			gunAnswer(his, client.now)
		end
		local first, least, most = client.now, math.huge, 0
		while client.now - first < gun.Length + gun.Settle - 2 * FRAME do
			client.frame(FRAME)
			if client.now - first > gun.Length then
				gunAnswer(who, nil)
			end
			if client.now - first > 2 * FRAME then
				least, most = math.min(least, last.room), math.max(most, last.room)
			end
		end
		check(near(least, 9, 1e-3) and near(most, 9, 1e-3), `{who.Name}: a wall 9 studs in front of his middle, until the arm is as before: {least} to {most}`)
		frames(0.1)
		check(last.room == math.huge, "then none again")
		client.walls = nil
		client.now += gun.Cooldown
		if who == body then
			Input.attack(GUN)
		end
		gunAnswer(who, client.now)
		frames(0.5)
		check(last.room == math.huge, "no wall")
		gunAnswer(who, nil)
		frames(1)
	end
end

-- up a slope at the speed of the spring: no jump for the body, unless he does leave the ground
begin()
gunReady()
for _, isAttack in { false, true } do
	if isAttack then
		Input.attack(GUN)
		gunAnswer(body, client.now)
	end
	for _ = 1, 20 do
		root.AssemblyLinearVelocity = Vector3.new(0, 45, -65)
		client.frame(FRAME)
	end
	check(last.grounded == isAttack, "on a slope he keeps his feet on the ground during an attack")
end
client.ground = false
frames(0.3)
check(not last.grounded, "in the air he is in the air, attack or not")
client.ground, root.AssemblyLinearVelocity = true, Vector3.zero
gunAnswer(body, nil)
frames(1)

-- its blow
local function gunBlow(...)
	Mock.fire(GunImpact, "OnClientEvent", ...)
	local most = 0
	for _ = 1, 45 do
		client.frame(FRAME)
		most = math.max(most, (client.camera.CFrame.Position - client.look.Position).Magnitude)
	end
	return most
end
gunReady()
local ahead = -Vector3.zAxis
own = gunBlow(11, GUN, Vector3.new(0, 4, -6), ahead, his)
check(heard("gun burst")[1].value == true and heard("gun burst")[1].who == body and heard("gun blow")[1].value == true, "an enemy: effects of the attacker and sound")
check(own > 0.05 and own < 0.3, `a small bump for who gives it: {own} studs`)
check(near(gunBlow(77, GUN, Vector3.new(0, 4, 0), ahead, body), own, 0.02) and heard("gun burst")[2].who == his, "and for who takes it")
check(gunBlow(77, GUN, Vector3.new(50, 4, 0), ahead, Mock.make("Model", "Dummy")) == 0, "not for the others")
table.clear(told)
check(gunBlow(11, GUN, Vector3.new(0, 4, -6), ahead) == 0, "a wall: no bump")
check(heard("gun burst")[1].value == false and heard("gun blow")[1].value == false, "but what a wall does")
table.clear(told)
check(near(gunBlow(11, GUN, Vector3.new(0, 4, -6), ahead, nil, true), own, 0.02) and heard("gun burst")[1].value == true and heard("gun blow")[1].value == true, "an enemy whose body is not loaded here is no wall")
table.clear(told)
Mock.fire(GunImpact, "OnClientEvent", 11, GUN, Vector3.new(0, 4, -6), ahead, his)
Mock.fire(GunImpact, "OnClientEvent", 11, GUN, Vector3.new(2, 4, -6), ahead, his)
check(#heard("gun burst") == 2 and #heard("gun blow") == 1, "two enemies at once are heard once")
table.clear(told)
gunBlow(12345, GUN, Vector3.new(0, 4, 0), ahead, his)
check(#heard("gun burst") == 0 and #heard("gun blow") == 1, "an attacker who is not there: only the sound")
gunBlow("x", GUN, Vector3.zero, ahead)
gunBlow(11, "Nothing", Vector3.zero, ahead)
gunBlow(11, 3, Vector3.zero, ahead)
gunBlow(11, GUN, nil, ahead)
gunBlow(11, GUN, Vector3.zero)
gunBlow()
check(#heard("gun burst") == 0 and #heard("gun blow") == 1, "values that mean nothing are ignored")

-- a part of it that breaks never stops the others
check(#client.warnings == 0, "no warning so far: " .. table.concat(client.warnings, "; "))
local healthy = { rig = last.Attack, fx = Fx.new, voice = Sounds.attack }
local function broke()
	error("broken attack")
end
for _, part in { "gun body", "gun lines", "gun voice" } do
	gunReady()
	table.clear(client.warnings)
	stop(me)
	frames(5)
	if part == "gun body" then
		local new = Rig.new
		Rig.new = function(...)
			local self = new(...)
			self.Attack, self.StopAttack = broke, broke
			return self
		end
		start(me, 12)
		frames(0.3)
		Rig.new = new
	elseif part == "gun lines" then
		Fx.new = function(...)
			local self = healthy.fx(...)
			self.Attack, self.StopAttack, self.AttackImpact = broke, broke, broke
			return self
		end
		start(me, 12)
		frames(0.3)
		Fx.new = healthy.fx
	else
		Sounds.attack = broke
		start(me, 12)
	end
	me:SetAttribute("TransformState", "Transformed")
	frames(0.3)
	table.clear(told)
	local warnings = #client.warnings
	Input.attack(GUN)
	frames(0.3)
	Mock.fire(GunImpact, "OnClientEvent", 11, GUN, Vector3.new(0, 4, -6), ahead, his)
	gunAnswer(body, client.now - 0.3)
	client.frame(FRAME)
	gunAnswer(body, nil)
	frames(1)
	for _, what in { "gun body", "gun lines", "gun voice" } do
		check(#heard(what) == (if what == part then 0 else 1), `{part} broke: {what} {#heard(what)}`)
	end
	check(#client.warnings > warnings or part == "gun voice", "said")
	check(isHidden(body) and alive.Rig == 2 and alive.Fx == 2, "the fighter and his effects are still there")
	check(client.camera.CFrame == client.look and client.camera.FieldOfView == 70, "and the camera is the player's")
	Sounds.attack = healthy.voice
end
table.clear(client.warnings)

-- locked, dead or himself again in the middle
gunReady()
Input.attack(GUN)
frames(0.3)
body:SetAttribute("Immobilized", true)
client.frame(FRAME)
client.frame(FRAME)
check(#heard("gun body stops") == 1 and #heard("gun lines stop") == 1, "an enemy locks him: it stops")
frames(0.3)
check(client.camera.CFrame == client.look and gunSounds[#gunSounds].isOver, "with its camera and its sound")
body:SetAttribute("Immobilized", nil)
gunReady()
Input.attack(GUN)
frames(0.3)
stop(me)
client.frame(FRAME)
check(#heard("gun body stops") == 1, "the end of the transformation stops it")
frames(5)
check(client.camera.CFrame == client.look and client.camera.FieldOfView == 70 and gunSounds[#gunSounds].isOver and not isHidden(body), "nothing of it stays")
begin()
root.AssemblyLinearVelocity = Vector3.zero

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

-- 7. storms -------------------------------------------------------------------------------------------------------------------------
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
			elseif who.Character and chance(0.03) then -- special attacks, their blows, their interruptions
				if who == me then
					Input.attack(GUN)
				end
				if chance(0.7) then
					gunAnswer(who.Character, client.now - math.random() * 1.4)
				else
					gunAnswer(who.Character, nil)
				end
				if chance(0.5) then
					Mock.fire(GunImpact, "OnClientEvent", who.UserId, GUN, Vector3.new(0, 4, 0), ahead, if chance(0.5) then me.Character else nil)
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
	for _, sound in gunSounds do
		check(sound.isOver, `storm {round}: the sound of an attack is left`)
	end
end
check(client.drift < 1e-4, "the camera never drifted")

-- 8. stopped in full action -----------------------------------------------------------------------------------------------------------
start(me, 3)
frames(1)
Controller.stop()
Input.stop()
nothingLeft("after stop")
check(client.game.SoundService:FindFirstChild("TransformationSoundReady") == nil, "the spare sound is gone")
check(picture(me.Character) == pictures[me.Character], "avatar as before after stop")
check(next(client.bound) == nil and Mock.connections == quiet, `no connection left: {Mock.connections - quiet}`)
print(`client_life: {passed} checks ok, {#client.warnings} kinds of provoked errors contained`)
