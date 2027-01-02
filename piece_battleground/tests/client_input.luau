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

local isOn, switches = true, 0
local controls = {
	Enable = function()
		isOn = true
		switches += 1
	end,
	Disable = function()
		isOn = false
		switches += 1
	end,
}
local client = Mock.client({
	PlayerModule = { -- required by our script like the real one
		GetControls = function()
			return controls
		end,
	},
})
local me = client.player
Mock.make("ModuleScript", "PlayerModule", me.PlayerScripts)
local Input = client.module("Input")
local quiet = Mock.connections
Input.start()
local body = client.character(me)
local humanoid = body.Humanoid
local key = client.binds.TransformationRequest

-- requests
check(Input.request() and #client.requests == 1 and client.requests[1][1] == "Transform", "one request")
check(not Input.request(), "cooldown")
client.frame(1)
key("", Enum.UserInputState.Begin)
key("", Enum.UserInputState.End)
check(#client.requests == 2, "the key sends one request per press")

-- locked by an enemy with a tool in the hand; the server takes the tool first
local sword = Mock.make("Tool", "Sword", body)
client.frame(0.1)
humanoid:UnequipTools()
body:SetAttribute("Immobilized", true)
check(not isOn and not client.bag and client.binds.TransformationLock ~= nil, "controls, bag and jump are off at once")
check(humanoid:GetStateEnabled(States.Jumping) == false, "no jump")
client.frame(1)
check(not Input.request() and #client.requests == 2, "no request while locked")
sword.Parent = body
check(sword.Parent == me.Backpack, "a tool cannot be taken")
body:SetAttribute("Immobilized", nil)
check(isOn and client.bag and client.binds.TransformationLock == nil and humanoid:GetStateEnabled(States.Jumping), "all given back")
check(sword.Parent == body, "the tool is back in the hand")
check(switches == 2, "controls switched once each way")

-- then ragdolled, straight after the lock
body:SetAttribute("Immobilized", true)
client.frame(0.1)
body:SetAttribute("Immobilized", nil)
body:SetAttribute("Ragdolled", true)
check(not isOn and humanoid:GetState() == States.Physics, "ragdoll: physics state")
humanoid:ChangeState(States.Running)
client.frame(0.1)
check(humanoid:GetState() == States.Physics, "kept in physics")
body:SetAttribute("Ragdolled", nil)
check(isOn and humanoid:GetState() == States.GettingUp, "gets up")

-- death and respawn while locked
body:SetAttribute("Immobilized", true)
humanoid.Health = 0
client.frame(0.1)
body:Destroy()
me.Character = nil
client.frame(0.1)
check(isOn and client.bag, "nothing stays locked without a body")
body = client.character(me)
humanoid = body.Humanoid
client.frame(0.1)
check(isOn and humanoid:GetStateEnabled(States.Jumping), "a new body is free")

-- own transformation: the tool that asked for it is put away and stays there
local tool = Mock.make("Tool", "Transformation", body)
client.frame(1)
me:SetAttribute("TransformStart", client.now)
me:SetAttribute("TransformState", "Transforming")
check(not isOn and tool.Parent == me.Backpack, "locked during the 9 s, tool put away")
client.frame(9)
me:SetAttribute("TransformState", "Transformed")
check(isOn and tool.Parent == me.Backpack, "free at 9 s, the tool stays in the bag")
client.frame(1)
check(Input.request(), "ends it early")
me:SetAttribute("TransformState", "Transforming")
client.frame(3)
check(isOn, "a state that the server forgot does not hold the player")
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
	check(isOn == not Input.isLocked() and client.bag == isOn, "controls follow the state")
	check(body.Humanoid:GetStateEnabled(States.Jumping) == isOn, "jump follows the state")
end
Input.stop()
body:Destroy()
check(isOn and client.bag and next(client.binds) == nil and Mock.connections == quiet, `nothing left: {Mock.connections - quiet}`)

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
