-- Requests, lock and ragdoll of the local player, texts and layout of the gauge.      lune run tests/client_input
local roblox = require("@lune/roblox")
local Mock = require("./client_mock")
local Enum, Vector2 = Mock.Enum, roblox.Vector2
local States = Enum.HumanoidStateType

local passed = 0
local function check(isTrue, what)
	if not isTrue then
		error("FAILED: " .. what, 2)
	end
	passed += 1
end

-- The default control scripts, as they behave: every frame they write what is asked, and switched off and on again they
-- have forgotten the keys that are still down.
local keys = { isOn = true, walk = 0, jump = false }
local controls = {}
function controls.Enable()
	keys.isOn, keys.walk, keys.jump = true, 0, false
end
function controls.Disable()
	keys.isOn, keys.walk, keys.jump = false, 0, false
end
local client = Mock.client({
	PlayerModule = {
		GetControls = function()
			return controls
		end,
	},
})
local me = client.player
Mock.make("ModuleScript", "PlayerModule", me.PlayerScripts)
local Input = client.module("Input")
client.run:BindToRenderStep("ControlScriptRenderstep", 100, function()
	local humanoid = me.Character and me.Character.Humanoid
	if humanoid and keys.isOn then
		humanoid:Move(roblox.Vector3.new(0, 0, -keys.walk))
		humanoid.Jump = keys.jump
	end
end)
local quiet = Mock.connections
Input.start()
local body = client.character(me)
local humanoid = body.Humanoid
local key = client.binds.TransformationRequest
local notices = {}
Input.notify = function(text)
	table.insert(notices, text)
end
local function isFree() -- what the lock takes away
	return client.bag and body.Humanoid:GetStateEnabled(States.Jumping)
end

-- requests
check(Input.request() and #client.requests == 1 and client.requests[1][1] == "Transform", "one request")
check(not Input.request(), "cooldown")
client.frame(1)
key("", Enum.UserInputState.Begin)
key("", Enum.UserInputState.End)
check(#client.requests == 2, "the key sends one request per press")

-- locked by an enemy while running with a tool in the hand; the server takes the tool first
keys.walk, keys.jump = 1, true -- two keys go down, and stay down
local walk, fading = client.track(0.9), client.track(1)
client.tracks = { walk, fading }
body.HumanoidRootPart.AssemblyLinearVelocity = roblox.Vector3.new(0, 0, -16)
local sword = Mock.make("Tool", "Sword", body)
client.frame(0.1)
humanoid:UnequipTools()
body:SetAttribute("Immobilized", true)
check(not client.bag and humanoid:GetStateEnabled(States.Jumping) == false, "bag and jump are off at once")
check(walk.Speed == 0 and body.HumanoidRootPart.AssemblyLinearVelocity.Magnitude == 0, "no walking in place, no footsteps")
client.frame(1)
check(humanoid.MoveDirection.Magnitude == 0 and not humanoid.Jump, "the keys have no effect")
fading.IsPlaying = false -- over during the lock
check(not Input.request() and #client.requests == 2, "no request while locked")
sword.Parent = body
check(sword.Parent == me.Backpack, "a tool cannot be taken")
body:SetAttribute("Immobilized", nil)
check(isFree(), "all given back")
check(walk.Speed == 0.9 and fading.Speed == 0, "the walk goes on, a finished animation is left alone")
check(sword.Parent == body, "the tool is back in the hand")
client.frame(1 / 60)
check(humanoid.MoveDirection.Z == -1 and humanoid.Jump, "the keys that are still down work at once after the release")

-- then ragdolled, straight after the lock
body:SetAttribute("Immobilized", true)
client.frame(0.1)
body:SetAttribute("Immobilized", nil)
body.HumanoidRootPart.AssemblyLinearVelocity = roblox.Vector3.new(75, 38, 0)
body:SetAttribute("Ragdolled", true)
check(body.HumanoidRootPart.AssemblyLinearVelocity.X == 75, "the knockback is not stopped")
check(not isFree() and humanoid:GetState() == States.Physics, "ragdoll: physics state")
humanoid:ChangeState(States.Running)
client.frame(0.1)
check(humanoid:GetState() == States.Physics, "kept in physics")
body:SetAttribute("Ragdolled", nil)
check(isFree() and humanoid:GetState() == States.GettingUp, "gets up")

-- death and respawn while locked
body:SetAttribute("Immobilized", true)
humanoid.Health = 0
client.frame(0.1)
body:Destroy()
me.Character = nil
client.frame(0.1)
check(client.bag, "nothing stays locked without a body")
body = client.character(me)
humanoid = body.Humanoid
client.frame(0.1)
check(isFree(), "a new body is free")

-- own transformation: the tool that asked for it is put away and stays there
local tool = Mock.make("Tool", "Transformation", body)
client.frame(1)
me:SetAttribute("TransformStart", client.now)
me:SetAttribute("TransformState", "Transforming")
check(not isFree() and tool.Parent == me.Backpack, "locked during the 9 s, tool put away")
client.frame(9)
me:SetAttribute("TransformState", "Transformed")
check(isFree() and tool.Parent == me.Backpack, "free at 9 s, the tool stays in the bag")
local sent = #client.requests
for _ = 1, 4 do -- the button was being hammered when the 9 seconds ended
	key("", Enum.UserInputState.Begin)
	client.frame(0.45)
end
check(#client.requests == sent and #notices == 0, "nothing ends a transformation that has just begun")
client.frame(60)
key("", Enum.UserInputState.Begin)
check(#client.requests == sent and #notices == 1, "one press only warns")
client.frame(5)
key("", Enum.UserInputState.Begin)
check(#client.requests == sent and #notices == 2, "too late for a second press: a new warning")
key("", Enum.UserInputState.Begin)
check(#client.requests == sent, "a double click is one press")
client.frame(0.5)
key("", Enum.UserInputState.Begin)
check(#client.requests == sent + 1, "two presses end it early")
client.frame(0.5)
key("", Enum.UserInputState.Begin)
check(#client.requests == sent + 1, "and the next one starts over")
me:SetAttribute("TransformState", "Transforming")
client.frame(3)
check(isFree(), "a state that the server forgot does not hold the player")
me:SetAttribute("TransformState", "Normal")

-- random order of everything: always consistent, never stuck
math.randomseed(3)
for _ = 1, 4000 do
	local dice = math.random(6)
	if dice == 1 then
		body:SetAttribute("Immobilized", if math.random() < 0.5 then true else nil)
	elseif dice == 2 then
		body:SetAttribute("Ragdolled", if math.random() < 0.5 then true else nil)
	elseif dice == 3 then
		me:SetAttribute("TransformStart", client.now)
		me:SetAttribute("TransformState", if math.random() < 0.3 then "Transforming" else "Normal")
	elseif dice == 4 and math.random() < 0.2 then
		body:Destroy()
		body = client.character(me)
	else
		client.frame(math.random() * 0.3)
	end
	local isLocked = Input.isLocked()
	check(client.bag == not isLocked, "the bag follows the state")
	check(body.Humanoid:GetStateEnabled(States.Jumping) == not isLocked, "jump follows the state")
	check(client.tracks[1].Speed == (if isLocked then 0 else 1), "the animation follows the state")
end
Input.stop()
body:Destroy()
check(client.bag and next(client.binds) == nil and Mock.connections == quiet, `nothing left: {Mock.connections - quiet}`)

-- gauge ---------------------------------------------------------------------------------------------------------------------
local Hud = client.module("Hud")
check(Hud.numberText(528) == "528 / 528" and Hud.numberText(0) == "0 / 528" and Hud.numberText(527.9) == "527 / 528", "numbers")
check(Hud.timeText(528) == "5:30" and Hud.timeText(96) == "1:00" and Hud.timeText(1) == "0:01" and Hud.timeText(0) == "0:00", "time")
local presses = 0
local hud = Hud.new(me.PlayerGui, function()
	presses += 1
	return true
end)
local function look(mode, gauge, pad)
	return { mode = mode, gauge = gauge, t = 0, key = pad or "G" }
end
for _ = 1, 120 do
	hud:Update(1 / 60, look("Ready", 528))
end
check(hud.fill == 1 and hud.parts.label.Text == "PRÊT   APPUIE SUR G", "full and ready")
hud:Update(1 / 60, look("Ready", 528, ""))
check(hud.parts.label.Text == "PRÊT À SE TRANSFORMER" and hud.parts.sealFist.Visible, "touch")
hud:Update(1 / 60, look("Ready", 528, "CROIX HAUT"))
check(hud.parts.label.Text == "PRÊT   APPUIE SUR CROIX HAUT" and hud.parts.key.Text == "" and hud.parts.sealFist.Visible, "gamepad: too long for the seal")
hud:Update(1 / 60, look("Ready", 528))
check(hud.parts.key.Text == "G" and not hud.parts.sealFist.Visible, "the key in the seal")
local shown = 1
for _ = 1, 300 do
	hud:Update(1 / 60, look("Transformed", 100))
	check(hud.fill <= shown and hud.fill >= 100 / 528 - 1e-9, "goes down smoothly")
	shown = hud.fill
end
check(hud.parts.label.Text == "TRANSFORMÉ   1:03", "time left: " .. hud.parts.label.Text)
hud:Notice("La jauge n'est pas pleine (40 %).")
hud:Update(0.3, look("Filling", 100))
check(hud.parts.toast.Visible and hud.parts.toastText.TextTransparency == 0, "notice shown")
hud:Update(3, look("Filling", 100))
check(not hud.parts.toast.Visible, "notice gone")

-- nothing overlaps the controls of Roblox, on any screen
local function box(item, screen, width, height, scale)
	local at, anchor = item.Position, item.AnchorPoint
	local x = at.X.Scale * screen.X + at.X.Offset - anchor.X * width * scale
	local y = at.Y.Scale * screen.Y + at.Y.Offset - anchor.Y * height * scale
	return { x, y, x + width * scale, y + height * scale }
end
local function apart(a, b)
	return a[3] <= b[1] or b[3] <= a[1] or a[4] <= b[2] or b[4] <= a[2]
end
for _, screen in { Vector2.new(1920, 1022), Vector2.new(1280, 662), Vector2.new(800, 542), Vector2.new(3840, 2100), Vector2.new(667, 317), Vector2.new(844, 332), Vector2.new(568, 262), Vector2.new(390, 740), Vector2.new(1180, 762) } do
	for _, isTouch in { false, true } do
		hud:Layout(screen, isTouch)
		local parts = hud.parts
		local bar = box(parts.panel, screen, 440, 58, parts.scale.Scale)
		local what = `{screen} {isTouch}`
		check(bar[1] >= 0 and bar[3] <= screen.X and bar[2] >= 0 and bar[4] <= screen.Y, "gauge on the screen " .. what)
		local hotbar = { screen.X / 2 - 330, screen.Y - 72, screen.X / 2 + 330, screen.Y }
		check(apart(bar, hotbar), "gauge off the inventory bar " .. what)
		if isTouch then
			local isSmall = math.min(screen.X, screen.Y) <= 500
			local size = if isSmall then 70 else 120
			local x, y = screen.X - (size * 1.5 - 10), if isSmall then screen.Y - 90 else screen.Y - 210
			local button = box(parts.button, screen, 66, 66, parts.buttonScale.Scale)
			check(parts.button.Visible and apart(button, { x, y, x + size, y + size }), "button off the jump button " .. what)
			check(apart(button, bar) and button[2] >= 0 and button[3] <= screen.X, "button on the screen " .. what)
		else
			check(not parts.button.Visible, "no round button without touch")
		end
	end
end
print(`client_input: {passed} checks ok`)
