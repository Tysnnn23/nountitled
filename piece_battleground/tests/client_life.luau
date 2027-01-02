-- Life of the views: many random starts, cancels, deaths, respawns, streaming, late joins and leavers, with a body and
-- effects that sometimes break. At the end nothing is left and every avatar is exactly as before.   lune run tests/client_life
local roblox = require("@lune/roblox")
local Mock = require("./client_mock")
local Vector3, CFrame = roblox.Vector3, Mock.CFrame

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
function Rig.new(template, character)
	check(template.Name == "Fighter" and character:IsA("Model"), "Rig.new arguments")
	risk("Rig.new")
	local self = counted("Rig")
	self.landed, self.alpha, self.last = 0, 1, -1
	function self:Transformation(t, dt)
		check(not self.isGone and dt > 0 and t >= 1 and t <= 9 and t >= self.last, `t goes forward in the body: {t}`)
		self.last = t
		self.landed = math.floor(math.max(t - 5, 0) / 0.72)
		risk("Transformation")
	end
	function self:Transformed(dt, motion)
		check(not self.isGone and self.last == 9, "the last state is reached before the idle")
		check(motion.speed == motion.speed and type(motion.grounded) == "boolean", "motion")
		risk("Transformed")
	end
	function self:SetVisible(alpha)
		check(alpha >= 0 and alpha <= 1, "alpha")
		self.alpha = alpha
	end
	function self:Point()
		return CFrame.identity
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
Config.Sound.TransformationId = 123
local template = Mock.make("Model", "Fighter", client.shared)
local Controller = client.module("Controller")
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
		check(not item:IsA("Sound"), what .. ": a sound is left")
	end
end

-- 1. the normal course, for the local player ------------------------------------------------------------------------------
local me = client.player
local body = client.character(me)
local before = picture(body)
start(me)
frames(0.9)
check(not isHidden(body) and alive.AvatarPose == 1 and alive.Rig == 1, "before the swap: avatar shown, body ready")
check(body.HumanoidRootPart:FindFirstChild("TransformationSound").Playing, "the sound plays")
frames(0.2)
check(isHidden(body) and alive.AvatarPose == 0, "after the swap: avatar hidden, pose given back")
check(not body.HumanoidRootPart.Glow.Enabled and body.Head.face.LocalTransparencyModifier == 1, "face, lights")
local late = Mock.make("Part", "Handle", Mock.make("Accessory", "Cape", body))
check(late.LocalTransparencyModifier == 1, "a part added later is hidden too")
late.Parent:Destroy()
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
check((client.camera.CFrame.Position - client.look.Position).Magnitude < 1e-5 and client.camera.FieldOfView == 70, "player's camera after 9 s")
check(client.drift < 1e-5, `the camera scripts always read their own frame: {client.drift}`)
check(math.abs(body.Humanoid.CameraOffset.Y - 0.25 - Config.Look.CameraHeight) < 1e-4, "camera raised")
check(calls.final == 1, "effects reached 9 exactly once")
me:SetAttribute("TransformState", "Transformed")
frames(20)
check(alive.Rig == 1 and alive.Fx == 1 and isHidden(body), "stays transformed")
stop(me)
frames(0.1)
check(calls.revert == 1 and isHidden(body), "the puff first")
frames(0.6)
check(not isHidden(body) and alive.Rig == 0, "the avatar is back")
frames(3.5)
nothingLeft("after the end")
check(picture(body) == before, "avatar and camera offset exactly as before")
check(#client.warnings == 0, "no warning: " .. table.concat(client.warnings, "; "))

-- 2. camera option, walls, cancel in the middle -------------------------------------------------------------------------------
me:SetAttribute("CameraEffects", false)
start(me)
for _ = 1, 9 * 60 do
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
for i = 1, 9 * 60 do
	client.frame(1 / 60)
	local at = client.camera.CFrame.Position
	check(at.X < 5 and at.Y < 12 and at.Y > 0, `inside the walls at {i / 60} s: {at}`)
end
client.walls = nil
stop(me)
frames(4)
start(me)
frames(4)
local previous = client.camera.CFrame.Position
stop(me)
for _ = 1, 90 do
	client.frame(1 / 60)
	local now = client.camera.CFrame.Position
	check((now - previous).Magnitude < 2.2, `a cancel never makes the camera jump: {(now - previous).Magnitude}`)
	previous = now
end
check((previous - client.look.Position).Magnitude < 1e-5, "camera back after a cancel")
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
frames(6)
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

-- 5. storms -------------------------------------------------------------------------------------------------------------------------
local players = client.game.Players
local others = {}
local function join()
	local who = Mock.make("Player", "Joueur" .. #others, players)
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
			elseif index > 1 and chance(0.003) then
				if who.Character then
					pictures[who.Character] = nil
					who.Character:Destroy()
				end
				who:Destroy()
				table.remove(others, index - 1)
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

-- 6. stopped in full action -----------------------------------------------------------------------------------------------------------
start(me, 3)
frames(1)
Controller.stop()
nothingLeft("after stop")
check(picture(me.Character) == pictures[me.Character], "avatar as before after stop")
check(next(client.bound) == nil and Mock.connections == quiet, `no connection left: {Mock.connections - quiet}`)
print(`client_life: {passed} checks ok, {#client.warnings} kinds of provoked errors contained`)
