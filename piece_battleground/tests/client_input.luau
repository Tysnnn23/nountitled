-- Requests, lock, ragdoll, basic attack and special attacks of the local player, texts and layout of the gauge.
-- lune run tests/client_input
local roblox = require("@lune/roblox")
local Mock = require("./client_mock")
local Enum, Vector2, Vector3, CFrame = Mock.Enum, roblox.Vector2, roblox.Vector3, Mock.CFrame
local States = Enum.HumanoidStateType

math.randomseed(1) -- the same lags at every run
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
local World = client.module("World")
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

-- basic attack ------------------------------------------------------------------------------------------------------------
local Config = client.module("Config")
local rules = Config.Strike
local root = body.HumanoidRootPart
keys.walk, keys.jump = 0, false
local FRAME = 1 / 60
local aim = { move = Vector3.zero } -- the direction that the player presses, in the world
client.run:BindToRenderStep("Walk", 100.5, function()
	if me.Character and aim.move.Magnitude > 0 then
		me.Character.Humanoid:Move(aim.move)
	end
end)
-- The physics, roughly: the humanoid brings the speed to the one that is asked, and turns to where he walks.
local top = 0 -- fastest speed along the ground since it was put to 0
local answers = 0 -- requests answered so far by a server next door; nil: another one answers
local function answer()
	while answers and answers < #client.requests do
		answers += 1
		if client.requests[answers][1] == "Strike" then
			local index = Input.hit()
			body:SetAttribute("StrikeIndex", index)
			body:SetAttribute("StrikeStart", client.now)
		end
	end
end
local function frame(dt)
	client.frame(dt or FRAME)
	answer()
	root, humanoid = body.HumanoidRootPart, body.Humanoid
	local speed = root.AssemblyLinearVelocity
	top = math.max(top, speed.Magnitude)
	root.CFrame += speed * (dt or FRAME)
	local missing = humanoid.MoveDirection * humanoid.WalkSpeed - speed
	local most = 150 * (dt or FRAME)
	root.AssemblyLinearVelocity = if missing.Magnitude <= most then speed + missing else speed + missing.Unit * most
	if humanoid.MoveDirection.Magnitude > 0.1 then
		root.CFrame = CFrame.lookAlong(root.Position, root.CFrame.LookVector:Lerp(humanoid.MoveDirection, 0.35))
	end
end
local function frames(seconds)
	for _ = 1, math.round(seconds / FRAME) do
		frame()
	end
end
answers = #client.requests
local function strikes() -- requests of the basic attack sent so far
	local count = 0
	for _, request in client.requests do
		count += if request[1] == "Strike" then 1 else 0
	end
	return count
end
local function stand(at, look) -- somewhere, at rest, and the series over
	frames(2.5)
	root.CFrame = CFrame.lookAlong(at or Vector3.new(0, 3, 0), look or -Vector3.zAxis)
	root.AssemblyLinearVelocity, top = Vector3.zero, 0
end
local function click(kind, code, isProcessed)
	client.release(client.press(kind or "MouseButton1", code, isProcessed))
end

-- who may hit, and what counts as a click
client.look = CFrame.lookAlong(Vector3.new(0, 9, 12), Vector3.new(0, -0.3, -1))
click()
check(strikes() == 0 and Input.hit() == 0, "nothing as long as he is not transformed")
me:SetAttribute("TransformStart", client.now - 20)
me:SetAttribute("TransformState", "Transformed")
stand()
click("MouseButton1", nil, true)
check(strikes() == 0, "a click on the interface is not a hit")
click()
check(strikes() == 1 and Input.hit() == 1 and select(2, Input.hit()) == client.now, "shown and sent in the instant of the click")
frames(0.1)
click()
check(strikes() == 1 and not Input.strike(), "too early to count")
frames(0.12)
check(Input.strike() and strikes() == 1, "kept, a little before the end")
frames(0.3)
check(strikes() == 2 and Input.hit() == 2, "and played right at the end")
frames(rules.Hits[2].Length + rules.Window - 0.2)
click()
check(Input.hit() == 3, "goes on within the window")
frames(rules.Hits[3].Length + rules.Window + 0.1)
click()
check(Input.hit() == 1, "later, the series starts again")
stand()
local sentBefore = strikes()
click("Gamepad1", "ButtonR2")
check(strikes() == sentBefore + 1, "gamepad")
stand()
local trigger = client.press("Gamepad1", "ButtonR2")
frames(rules.Hits[1].Length + 0.1)
check(Input.hit() == 2, "the trigger held down goes on")
client.release(trigger)
frames(rules.Hits[2].Length + 0.3)
check(Input.hit() == 2, "and stops with it")
sentBefore = strikes() - 1
stand()
click("Gamepad1", "ButtonR1")
click("Keyboard", "E")
check(strikes() == sentBefore + 1, "other buttons do nothing")
local finger = client.press("Touch")
frame()
check(strikes() == sentBefore + 1, "a finger that has just come down may turn the camera")
client.release(finger)
check(strikes() == sentBefore + 2, "a tap is a hit")
stand()
finger = client.press("Touch")
finger.Position = Vector3.new(60, 0, 0)
client.release(finger)
finger = client.press("Touch")
frames(0.5)
client.release(finger)
check(strikes() == sentBefore + 2, "a finger that moves or stays is the camera")

-- hold
local held = client.press("MouseButton1")
local seen, log = nil, {}
local function watch(seconds)
	for _ = 1, math.round(seconds / FRAME) do
		frame()
		local index, start = Input.hit()
		if start ~= seen then
			seen = start
			table.insert(log, { index = index, start = start })
		end
	end
end
watch(4.5)
local pauses = {}
for i, hit in log do
	check(hit.index == (i - 1) % 4 + 1, `held: 1 2 3 4 1...: {i} is {hit.index}`)
	if i > 1 then
		local last = rules.Hits[log[i - 1].index]
		pauses[i] = hit.start - log[i - 1].start - last.Length - (if log[i - 1].index == 4 then rules.Rest else 0)
		check(pauses[i] > -1e-6 and pauses[i] < 1.5 * FRAME, `the rhythm of the server: {pauses[i]}`)
	end
end
check(#log >= 7, "goes on as long as the button is held")
client.release(held)
frames(0.5)
sentBefore = strikes()
frames(1.5)
check(strikes() == sentBefore, "and stops with it")
held = client.press("MouseButton1")
client.game.UserInputService.WindowFocusReleased:Fire()
frames(1.5)
check(strikes() == sentBefore + 1, "a window that loses the focus lets go")
stand()
sentBefore = strikes()
held = client.press("MouseButton1")
frames(0.5)
check(strikes() == sentBefore + 2, "held again")
body:SetAttribute("Immobilized", true)
frames(1)
check(strikes() == sentBefore + 2 and not Input.strike(), "nothing while he is locked")
body:SetAttribute("Immobilized", nil)
client.release(held)
stand()

-- a tool in the hand: its click is its own, and ours ends the transformation
sentBefore = strikes()
local mine = Mock.make("Tool", "Transformation", body)
held = client.press("MouseButton1")
check(not Input.strike() and strikes() == sentBefore, "a click with a tool is only the click of the tool")
mine.Parent = me.Backpack
frames(1)
check(strikes() == sentBefore, "that click does not become a hit once the tool is put away")
client.release(held)
held = client.press("MouseButton1")
frames(0.1)
mine.Parent = body
frames(1)
check(strikes() == sentBefore + 1, "a tool taken while the button is held stops the series")
client.release(held)
stand()
check(Input.press(client.press("Touch", nil, true)) and strikes() == sentBefore + 2, "the round button is not a click")
frames(0.5)
check(strikes() == sentBefore + 3, "and can be held")
client.game.UserInputService.WindowFocusReleased:Fire()
mine:Destroy()
stand()
humanoid.Sit = true
check(not Input.strike(), "not in a seat")
humanoid.Sit = false

-- the slide
local size = #body:GetDescendants()
for index, hit in rules.Hits do
	stand()
	for _ = 1, index do
		root.CFrame, top = CFrame.new(0, 3, 0), 0
		check(Input.strike(), "strike")
		for _ = 1, math.ceil(hit.Length / FRAME) + 1 do
			frame()
		end
	end
	local moved = -root.Position.Z
	local most = hit.Lunge * (rules.LungeTime + FRAME) + 2.5 -- what is left of the speed is braked by the humanoid
	check(top <= hit.Lunge + 1e-3 and moved > hit.Lunge * rules.LungeTime * 0.9 and moved < most, `hit {index}: {moved} studs at {top}`)
	check(math.abs(root.Position.X) < 1e-3 and root.AssemblyLinearVelocity.Magnitude < 1e-6, "straight on, then still")
	check(index ~= 4 or Input.hit() == 4, "the four hits")
	frames(0.5)
end
check(#body:GetDescendants() == size, "nothing was added to the body")
stand()
client.floor = function(_, z)
	return if z > -2.5 then 0 else nil
end
Input.strike()
frames(1)
check(root.Position.Z > -2.5 and top <= 16, `he does not slide off an edge: {root.Position.Z}`)
client.floor = function(_, z) -- a cliff of 40 studs, then steps of 3
	return if z > -2.5 then 0 elseif z > -30 then -40 else 0
end
stand()
Input.strike()
frames(1)
check(root.Position.Z > -2.5, "nor off a cliff")
client.floor = function(_, z)
	return if z > -2.5 then 0 else -3
end
stand()
Input.strike()
frames(1)
check(root.Position.Z < -2.5, "a step is no cliff")
client.floor = function()
	return 0
end
stand()
humanoid:ChangeState(States.Freefall)
for i = 1, 4 do
	Input.strike()
	frames(rules.Hits[i].Length + FRAME)
	check(top <= humanoid.WalkSpeed + 1e-3, "in the air, no faster than a walk")
end
humanoid:ChangeState(States.Swimming)
stand()
Input.strike()
frames(0.3)
check(top == 0, "no slide in the water")
humanoid:ChangeState(States.Running)
stand()
Input.strike()
frames(0.05)
local there = root.Position
body:SetAttribute("Immobilized", true)
frames(0.3)
check((root.Position - there).Magnitude < 1, "a lock stops it")
body:SetAttribute("Immobilized", nil)
frames(0.3)
check((root.Position - there).Magnitude < 1, "and it does not go on afterwards")
stand()
local dummy = Mock.make("Model", "Dummy", client.workspace)
Mock.make("Part", "HumanoidRootPart", dummy, { CFrame = CFrame.new(0, 3, -6) })
client.tagged = { dummy }
Input.strike()
frames(1)
check(-root.Position.Z < 2, `stops at arm's length of an enemy: {-root.Position.Z}`)
client.tagged = {}
dummy:Destroy()

-- where he looks
local function heading() -- degrees, 0 = -Z, 90 = -X
	local look = root.CFrame.LookVector
	return math.deg(math.atan2(-look.X, -look.Z))
end
for _, goal in { 0, 40, -90, 179 } do
	stand()
	client.look = CFrame.Angles(0, math.rad(goal), 0) * CFrame.Angles(math.rad(-20), 0, 0)
	frame()
	Input.strike()
	local last, quickest = heading(), 0
	for _ = 1, 20 do
		frame()
		quickest = math.max(quickest, math.abs((heading() - last + 180) % 360 - 180))
		last = heading()
	end
	check(math.abs((heading() - goal + 180) % 360 - 180) < 0.5, `turned to the camera: {heading()} for {goal}`)
	check(quickest <= math.abs(goal) * 0.2 + 0.01, `smoothly: {quickest} degrees in a frame for {goal}`)
	local away = root.Position * Vector3.new(1, 0, 1)
	local wanted = CFrame.Angles(0, math.rad(goal), 0).LookVector
	check(away.Unit:Dot(wanted) > 0.97, `and forward is that way: {away}`)
end
stand()
client.look = CFrame.Angles(0, math.rad(90), 0)
aim.move = Vector3.new(1, 0, 0)
frame()
held = client.press("MouseButton1")
frames(1)
check(math.abs(heading() + 90) < 1, "a direction that is pressed is stronger than the camera")
check(root.Position.X > 14 and math.abs(root.Position.Z) < 2, `and he goes on walking: {root.Position}`)
client.release(held)
aim.move = Vector3.zero
client.look = CFrame.lookAlong(Vector3.new(0, 9, 12), Vector3.new(0, -0.3, -1))

-- special attacks ------------------------------------------------------------------------------------------------------------
local GUN = "KongGun"
local gun = Config.Attacks[GUN]
local soon = {} -- asked too soon: seconds left
Input.tooSoon = function(id, left)
	check(id == GUN and left > 0, "too soon for what")
	table.insert(soon, left)
end
local isServing = true -- the server next door, for the attacks: answers at once
local servedFrom = #client.requests
client.run:BindToRenderStep("Server", 1e4, function()
	while servedFrom < #client.requests do
		servedFrom += 1
		local request = client.requests[servedFrom]
		if request[1] == "Attack" and isServing then
			check(request[2] == GUN and #request == 2, "the id, and nothing else")
			body:SetAttribute("AttackName", GUN)
			body:SetAttribute("AttackStart", client.now)
			me:SetAttribute("Ready_KongGun", client.now + gun.Cooldown)
		end
	end
	local start = body:GetAttribute("AttackStart")
	if start and client.now >= start + gun.Length then
		body:SetAttribute("AttackStart", nil)
		body:SetAttribute("AttackName", nil)
	end
end)
local function attacks() -- requests sent so far
	local count = 0
	for _, request in client.requests do
		count += if request[1] == "Attack" then 1 else 0
	end
	return count
end
local function rested(at, look) -- ready for a new one
	frames(gun.Cooldown + 0.1)
	stand(at, look)
	table.clear(soon)
end

-- when it starts
me:SetAttribute("TransformState", "Normal")
frame()
check(not Input.attack(GUN) and Input.attacking() == nil and #soon == 0, "nothing as long as he is not transformed")
me:SetAttribute("TransformState", "Transformed")
rested()
local sentAttacks = attacks()
check(not Input.attack("Nothing") and attacks() == sentAttacks, "an attack that does not exist")
check(Input.attack(GUN), "the attack starts")
local shownId, shownStart = Input.attacking()
check(attacks() == sentAttacks + 1 and shownId == GUN and shownStart == client.now, "shown and sent in the same instant")
check(not Input.attack(GUN) and attacks() == sentAttacks + 1 and #soon == 0, "never twice, and no reproach while it runs")
frames(0.6)
check(not Input.attack(GUN) and attacks() == sentAttacks + 1, "nor later")
frames(gun.Length - 0.6 + 0.02)
check(Input.attacking() == nil, "over")
check(not Input.attack(GUN) and #soon == 1 and math.abs(soon[1] - (gun.Cooldown - gun.Length)) < 0.05, `then it has to rest: {soon[1]}`)
check(attacks() == sentAttacks + 1, "and nothing is sent")
frames(gun.Cooldown - gun.Length - 0.1)
check(Input.cooldown(GUN) > 0 and not Input.attack(GUN), "until the end")
frames(0.12)
check(Input.cooldown(GUN) == 0 and Input.attack(GUN), "and again")

-- the basic attack waits for its end
rested()
sentBefore = strikes()
Input.attack(GUN)
held = client.press("MouseButton1")
frames(gun.Length - 0.03)
check(strikes() == sentBefore, "no hit during the attack")
frames(0.06)
check(strikes() == sentBefore + 1 and Input.hit() == 1, "the button that is held down hits right after it, from the first one")
client.release(held)
rested()
sentBefore = strikes()
Input.attack(GUN)
frames(gun.Length - 0.4)
check(not Input.strike(), "a click too early does not count")
frames(0.25)
check(Input.strike() and strikes() == sentBefore, "a click near the end is kept")
frames(0.2)
check(strikes() == sentBefore + 1, "and played at the end")

-- it goes on from a hit, once its blow is out
rested()
for index, hit in { rules.Hits[1], rules.Hits[2] } do
	check(Input.strike() and Input.hit() == index, "a hit")
	if index == 1 then
		frames(hit.Length)
	end
end
local _, hitStart = Input.hit()
frames(0.05)
check(Input.attack(GUN) and Input.attacking() == nil, "wanted during the swing: it waits")
check(not Input.attack(GUN) and not Input.strike(), "only once, and no other hit meanwhile")
while Input.attacking() == nil do
	frame()
end
shownId, shownStart = Input.attacking()
local waited = shownStart - hitStart - rules.Hits[2].At
check(waited > -1e-6 and waited < 1.5 * FRAME, `it starts when the blow is out: {waited}`)
frames(gun.Length + 0.02)
Input.strike()
check(Input.hit() == 1, "the series was over")

-- the tool in the bar
local weapon = client.give("Kong Gun")
check(weapon.RequiresHandle == false and weapon.CanBeDropped == false and weapon.ToolTip:find("Kong Gun") == 1, "the tool")
for _, kind in { "Keyboard", "MouseButton1", "Touch" } do
	rested()
	sentAttacks, sentBefore = attacks(), strikes()
	client.choose(weapon, kind)
	check(attacks() == sentAttacks + 1 and Input.attacking() == GUN, `chosen with {kind}: starts at once`)
	check(weapon.Parent == me.Backpack, "and the hand is free")
	frames(gun.Length + 0.05)
	check(strikes() == sentBefore, "the choice was no hit")
	click()
	check(strikes() == sentBefore + 1, "the click is the basic attack again")
	frames(1)
	client.choose(weapon, kind)
	check(attacks() == sentAttacks + 1 and #soon == 1 and weapon.Parent == me.Backpack, "too soon: said once, and the tool is put away")
end
rested()
local other = Mock.make("Tool", "Sword", body)
client.choose(weapon)
check(Input.attacking() == GUN and weapon.Parent == me.Backpack and other.Parent == me.Backpack, "another tool gives way to it")
other:Destroy()
-- with a gamepad the bar is gone through: each tool passes through the hand
rested()
sentAttacks = attacks()
client.choose(weapon, "Gamepad1")
frames(0.3)
check(attacks() == sentAttacks and weapon.Parent == body, "passing over it with the shoulder buttons fires nothing")
client.choose(weapon, "Gamepad1")
frames(0.3)
check(attacks() == sentAttacks and weapon.Parent == me.Backpack, "nor leaving it")
client.choose(weapon, "Gamepad1")
sentBefore = strikes()
click("Gamepad1", "ButtonR2")
check(attacks() == sentAttacks + 1 and strikes() == sentBefore and weapon.Parent == me.Backpack, "the trigger fires the one in the hand, which is free again")
rested()
click("Gamepad1", "ButtonX")
check(attacks() == sentAttacks + 2 and Input.attacking() == GUN, "its own button needs no tool")
rested()
sentAttacks = attacks()
client.choose(weapon, "Gamepad1")
body:SetAttribute("Immobilized", true)
frames(0.3)
client.lastInput = Enum.UserInputType.Keyboard
body:SetAttribute("Immobilized", nil)
frames(0.3)
check(attacks() == sentAttacks and weapon.Parent == me.Backpack, "a lock that ends does not start an attack by giving the tool back")
body:SetAttribute("Immobilized", true)
client.choose(weapon)
check(attacks() == sentAttacks and not Input.attack(GUN) and #soon == 0, "never while he is locked")
body:SetAttribute("Immobilized", nil)

-- what stops it
local function level(vector)
	return Vector3.new(vector.X, 0, vector.Z)
end
local function isStill() -- and nothing of it goes on afterwards
	local there = root.Position
	frames(0.8)
	return Input.attacking() == nil and level(root.Position - there).Magnitude < 1.5
end
local function endIt(doIt, undo, age, what)
	rested()
	sentBefore = strikes()
	check(Input.attack(GUN), what)
	local first = client.now
	frames(age)
	doIt()
	frame()
	check(Input.attacking() == nil, what .. ": it stops at once")
	undo()
	held = client.press("MouseButton1")
	local there = root.Position
	while client.now - first < gun.Length - 0.02 do
		frame()
	end
	check(Input.attacking() == nil and strikes() == sentBefore and level(root.Position - there).Magnitude < 1.5, what .. ": nor does he move any more")
	while strikes() == sentBefore and client.now - first < 3 do
		frame()
	end
	client.release(held)
	local late = client.now - first - gun.Length
	check(late > -1e-6 and late < 2 * FRAME, `{what}: the next hit waits for the end that the attack would have had, as on the server: {late}`)
end
for _, age in { 0.2, 0.6, 0.9 } do
	endIt(function()
		body:SetAttribute("Immobilized", true)
	end, function()
		body:SetAttribute("Immobilized", nil)
	end, age, `locked after {age} s`)
	endIt(function()
		humanoid.Sit = true
	end, function()
		humanoid.Sit = false
	end, age, `seated after {age} s`)
	endIt(function()
		body:SetAttribute("AttackStart", nil)
		body:SetAttribute("AttackName", nil)
	end, function() end, age, `interrupted by the server after {age} s`)
	check(Input.cooldown(GUN) > 0, "an interrupted attack costs its rest")
end
rested()
Input.attack(GUN)
frames(0.6)
body:SetAttribute("Immobilized", true)
body:SetAttribute("Immobilized", nil)
body.HumanoidRootPart.AssemblyLinearVelocity = Vector3.new(75, 38, 0)
body:SetAttribute("Ragdolled", true)
client.frame(FRAME)
check(body.HumanoidRootPart.AssemblyLinearVelocity == Vector3.new(75, 38, 0), "the speed of who is thrown belongs to the server")
body:SetAttribute("Ragdolled", nil)
humanoid:ChangeState(States.Running)

-- refused: the server says nothing
isServing = false
for _, ping in { 0, 0.3 } do
	client.ping = ping
	rested()
	check(Input.attack(GUN), "asked")
	local first = client.now
	while Input.attacking() do
		frame()
	end
	local waited = client.now - first - ping - 0.35
	check(waited > -1e-6 and waited < 4 * FRAME, `refused, ping {ping}: given up after {client.now - first} s`)
	check(Input.cooldown(GUN) == 0 and isStill(), "nothing is lost, and he stays where he is")
	sentBefore = strikes()
	check(Input.strike() and strikes() == sentBefore + 1, "free at once")
end
client.ping = 0
isServing = true

-- the movement ------------------------------------------------------------------------------------------------------------------
local REACH = gun.Dash * (gun.At - gun.Launch)
local function until_(age, each, dt) -- seconds since the start
	local _, start = Input.attacking()
	while client.now - start < age - 1e-6 do
		frame(dt)
		if each then
			each(client.now - start)
		end
	end
end
local function settings()
	local list = {}
	for _, item in { humanoid, root } do
		for name, value in Mock.values(item) do
			if name ~= "CFrame" and name ~= "AssemblyLinearVelocity" and name ~= "MoveDirection" and name ~= "Jump" then
				table.insert(list, `{name}={value}`)
			end
		end
	end
	table.sort(list)
	return table.concat(list, " ")
end
frames(0.1)
humanoid.Jump = false
local before = settings()
size = #body:GetDescendants()

-- he stops although he keeps running, looks where the camera looks, springs, and walks again
for _, rate in { 20, 30, 60, 144 } do
	local dt = 1 / rate
	rested()
	client.look = CFrame.Angles(0, math.rad(0), 0)
	aim.move = -Vector3.zAxis
	frames(0.5)
	root.CFrame, top = CFrame.new(0, 3, 0), 0
	Input.attack(GUN)
	frame(dt)
	until_(0.25, nil, dt)
	local stopped = root.Position
	check(root.AssemblyLinearVelocity.Magnitude < 1e-3 + 150 * dt and -stopped.Z < 3 and -stopped.Z > 0.2, `{rate} images/s: he comes to a stop in {-stopped.Z} studs`)
	until_(gun.Launch - 2 * dt, nil, dt) -- each frame moves him through the time up to the next one
	check(level(root.Position - stopped).Magnitude < 0.3 + 16 * dt, `and stays there: {level(root.Position - stopped).Magnitude}`)
	local from = root.Position
	until_(gun.At, nil, dt)
	until_(gun.At + 0.02, nil, dt)
	local way = root.Position - from
	check(top <= gun.Dash + 1e-3, `never faster than Dash: {top}`)
	check(math.abs(-way.Z - REACH) < 0.6 and math.abs(way.X) < 1e-3, `{rate} images/s: {-way.Z} studs, {REACH} wanted`)
	until_(gun.At + gun.Stand - 0.02, nil, dt)
	check(-root.Position.Z + from.Z < REACH + 2, `he stands behind his fist: {from.Z - root.Position.Z}`)
	until_(gun.At + gun.Stand + 0.3, nil, dt)
	check(root.AssemblyLinearVelocity.Z < -15, "then he walks again")
	aim.move = Vector3.zero
end
check(#body:GetDescendants() == size and settings() == before, `nothing was added to the body nor changed: {settings()}`)

for _, goal in { 0, 60, -120, 180 } do
	rested()
	client.look = CFrame.Angles(0, math.rad(goal), 0) * CFrame.Angles(math.rad(-20), 0, 0)
	Input.attack(GUN)
	local last, quickest = heading(), 0
	until_(gun.Launch, function()
		quickest = math.max(quickest, math.abs((heading() - last + 180) % 360 - 180))
		last = heading()
	end)
	check(math.abs((heading() - goal + 180) % 360 - 180) < 1, `he faces what the camera looks at: {heading()} for {goal}`)
	check(quickest < 16, `without a jump: {quickest} degrees in a frame`)
	local from = root.Position
	client.look = CFrame.Angles(0, math.rad(goal + 90), 0)
	until_(gun.At)
	local wanted = CFrame.Angles(0, math.rad(goal), 0).LookVector
	check(level(root.Position - from).Unit:Dot(wanted) > 0.999, "and springs that way, whatever the camera does from then on")
end
rested()
client.look = CFrame.identity
Input.attack(GUN)
until_(0.2)
client.look = CFrame.Angles(0, math.rad(-50), 0)
until_(gun.Launch)
check(math.abs(heading() + 50) < 1, "he follows the camera until he springs")
client.look = CFrame.identity

-- what stands in the way
local function spring() -- how far he goes, from -Z: when the arm shoots out, then when he walks again
	rested()
	Input.attack(GUN)
	until_(gun.Launch - 2 * FRAME)
	local from = root.Position
	until_(gun.At - FRAME) -- each frame moves him through the time up to the next one
	local arrived = root.Position
	until_(gun.At + gun.Stand)
	return from.Z - arrived.Z, from.Z - root.Position.Z
end
local function target(x, z, y)
	local model = Mock.make("Model", "Dummy", client.workspace)
	Mock.make("Part", "HumanoidRootPart", model, { CFrame = CFrame.new(x, y or 3, z) })
	Mock.make("Humanoid", "Humanoid", model)
	client.tagged = { model }
	return model
end
local enemy = target(0, -16)
local moved, after = spring()
check(math.abs(moved - (16 - gun.Gap)) < 0.05 and after - moved < 0.45, `an enemy at 16 studs: {moved}, then {after - moved} more`)
check(table.find(client.ignored, enemy) and table.find(client.ignored, body), "nobody is a wall, not even a training dummy")
enemy:Destroy()
enemy = target(2, -6)
check(spring() < 0.1, "close already: he does not move")
enemy.Humanoid.Health = 0
check(math.abs(spring() - REACH) < 1.5, "a body on the ground does not stop him")
enemy:Destroy()
enemy = target(7, -12)
check(math.abs(spring() - REACH) < 1.5, "nor somebody beside his way")
enemy:Destroy()
client.tagged = {}
local mate = Mock.make("Player", "Ami", client.game.Players)
local theirs = client.character(mate)
client.tracks = { client.track(1) }
me.Character = body
theirs.HumanoidRootPart.CFrame = CFrame.new(0, 3, -14)
moved = spring()
check(math.abs(moved - (14 - gun.Gap)) < 0.05, `a player without a team is an enemy: {moved}`)
local team = Mock.make("Team", "Rouge")
for _, who in { me, mate } do
	who.Team, who.Neutral = team, false
end
check(math.abs(spring() - REACH) < 1.5, "a friend is not")
for _, who in { me, mate } do
	who.Team, who.Neutral = nil, true
end
theirs:Destroy()
mate:Destroy()

local function wall(z) -- from -Z
	client.walls = function(from, direction, length, radius)
		local ahead = -direction.Z
		local free = if ahead > 1e-3 then (from.Z - z) / ahead - radius else length
		return if free < length and free >= 0 then free else nil -- a ball that touches it already does not see it
	end
end
wall(-20)
moved, after = spring()
check(math.abs(moved - (20 - gun.Gap)) < 0.05 and after - moved < 0.45, `a wall at 20 studs: the fist lands on it: {moved}, then {after - moved} more`)
for _, near in { 11, 4, 1.4, 0.9, 0.2 } do
	wall(-near)
	moved, after = spring()
	check(after < 0.05, `a wall at {near} studs, nearer than his arm is long: {after}`)
end
client.walls = nil
client.floor = function(_, z)
	return if z > -9 then 0 else nil
end
moved = spring()
check(moved <= 7.6 and moved > 6, `the end of the ground at 9 studs: {moved}`)
client.floor = function(_, z)
	return if z > -9 then 0 else -3
end
check(math.abs(spring() - REACH) < 1.5, "a step is no cliff")

-- The speed of the flight: one spring, then steady, and he is at Gap when the arm shoots out, whatever the enemy does.
local flat = { { -60, 0 }, { 200, 0 } }
local function heightAt(line, x) -- of the ground, x studs towards -Z
	local best = -math.huge
	for i = 2, #line do
		local a, b = line[i - 1], line[i]
		if x >= a[1] and x <= b[1] and b[1] > a[1] then
			best = math.max(best, a[2] + (b[2] - a[2]) * (x - a[1]) / (b[1] - a[1]))
		end
	end
	return best
end
-- line: the ground, in its true shape. how.enemy: where he stands at the spring; how.speed(seconds since the spring): of the enemy, away from
-- us, which the client knows unless how.isHidden; how.held: share of his speed that the legs take back.
local function flight(line, how)
	how = how or {}
	local dt = how.dt or FRAME
	client.now += gun.Cooldown + 3 -- rested, without playing what lies between two of them
	frames(0.1)
	root.AssemblyLinearVelocity = Vector3.zero
	client.outline = line
	root.CFrame = CFrame.new(0, heightAt(line, 0) + 3, 0)
	local model, foe, away, pace
	if how.enemy then
		model, away = target(0, 0), how.enemy
		foe = model.HumanoidRootPart
	end
	local function walk(age, seconds)
		if foe then
			pace = if age > -dt and how.speed then how.speed(age) else 0
			away += pace * seconds
			foe.CFrame = CFrame.new(0, heightAt(line, away) + 3, -away)
			foe.AssemblyLinearVelocity = Vector3.new(0, 0, if how.isHidden then 0 else -pace)
		end
	end
	Input.attack(GUN)
	local _, start = Input.attacking()
	local out = { along = 0, fastest = 0, step = 0, off = 0, speeds = {} }
	local last
	while client.now - start < gun.At + gun.Stand + 0.1 do
		walk(client.now - start + dt - gun.Launch, 0)
		client.frame(dt)
		walk(client.now - start - gun.Launch, dt)
		local age = client.now - start + dt -- where the frame has brought him
		local speed = root.AssemblyLinearVelocity * (1 - (how.held or 0))
		root.CFrame += speed * dt
		if age > gun.Launch + 1e-6 then
			out.along += speed.Magnitude * dt
			out.fastest = math.max(out.fastest, speed.Magnitude)
			out.off = math.max(out.off, math.abs(root.Position.Y - 3 - heightAt(line, -root.Position.Z)))
			if age < gun.At - 1e-6 then
				if age > gun.Launch + dt then -- the flight has begun in the middle of the first step
					out.step = math.max(out.step, if last then math.abs(speed.Magnitude - last) else 0)
					last = speed.Magnitude
					table.insert(out.speeds, last)
				end
			elseif not out.arrived then
				out.arrived, out.far = -root.Position.Z, out.along
				if foe then
					walk(age - gun.Launch, gun.At - age) -- where he was at that very moment
					out.gap = (foe.Position - root.Position).Magnitude
					walk(age - gun.Launch, age - gun.At)
				end
			end
		end
	end
	out.after = -root.Position.Z - out.arrived
	if model then
		model:Destroy()
		client.tagged = {}
	end
	client.outline = nil
	return out
end
local function steady(speed)
	return function()
		return speed
	end
end
for _, dt in { 1 / 20, 1 / 30, 1 / 60, 1 / 144 } do
	local rate = math.round(1 / dt)
	local out = flight(flat, { dt = dt })
	check(math.abs(out.far - REACH) < 0.02 and out.step < 1e-3 and math.abs(out.fastest - gun.Dash) < 1e-3, `{rate} images/s, nobody: {out.far} studs at Dash`)
	for _, case in { { 14, 0 }, { 20, 0 }, { 28, 0 }, { 15, 16 }, { 23, 16 }, { 16, -16 }, { 24, -16 }, { 30, -16 } } do
		out = flight(flat, { dt = dt, enemy = case[1], speed = steady(case[2]) })
		check(math.abs(out.gap - gun.Gap) < 0.1, `{rate} images/s, an enemy at {case[1]} who goes at {case[2]}: {out.gap} studs when the arm shoots out`)
		check(out.step < 0.05 and out.fastest < gun.Dash, `at one speed: {out.step}, {out.fastest}`)
		check(out.after < 0.45, `then he stays there: {out.after}`)
	end
	for _, case in { { 14, 0 }, { 20, 0 }, { 15, 16 }, { 19, 16 }, { 24, -16 } } do
		out = flight(flat, { dt = dt, enemy = case[1], speed = steady(case[2]), held = 0.04 })
		check(math.abs(out.gap - gun.Gap) < 0.1, `{rate} images/s, the legs hold back, {case[1]}, {case[2]}: {out.gap}`)
		out = flight(flat, { dt = dt, enemy = case[1], speed = steady(case[2]), isHidden = true })
		check(math.abs(out.gap - gun.Gap) < 0.2 + math.abs(case[2]) * dt, `{rate} images/s, his speed is not known, {case[1]}, {case[2]}: {out.gap}`) -- seen one frame late
	end
	for _, case in { { 5, 0 }, { 8, 0 }, { 11.4, 0 }, { 12, -16 }, { 8, 12 } } do
		out = flight(flat, { dt = dt, enemy = case[1], speed = steady(case[2]) })
		check(out.arrived == 0 and out.after == 0, `{rate} images/s, near already ({case[1]}, {case[2]}): neither forward nor back: {out.arrived}`)
	end
	out = flight(flat, { dt = dt, enemy = 34, speed = steady(0) })
	check(math.abs(out.far - REACH) < 0.02 and out.step < 1e-3, `too far: never more than Dash: {out.far}`)
	-- he changes his mind in the middle of the flight
	for _, case in { { 20, 0, 16 }, { 20, 16, 0 }, { 24, 16, -16 }, { 20, -16, 16 }, { 13, 0, 16 }, { 11, 0, 16 } } do
		local isAbout = case[2] * case[3] < 0 -- he turns right round
		for _, at in { 0.04, 0.1, 0.14, 0.18 } do
			out = flight(flat, { dt = dt, enemy = case[1], speed = function(age)
				return if age < at then case[2] else case[3]
			end })
			check(math.abs(out.gap - gun.Gap) < (if isAbout and at > 0.14 then 0.6 elseif isAbout then 0.3 else 0.25), `{rate} images/s, {case[1]}: {case[2]} then {case[3]} after {at} s: {out.gap}`)
			check(out.step <= math.max(out.speeds[1], 300 * dt) + 1e-3 and out.step <= 800 * dt + 1e-3, `no step larger than the spring: {out.step}, {out.speeds[1]}`)
		end
	end
end
do -- the enemy falls in the middle of the flight: full speed again, but not at once
	local out = flight(flat, { enemy = 16, speed = function(age)
		if age > 0.08 then
			client.tagged = {}
		end
		return 0
	end })
	check(out.arrived > 8 and out.step <= 800 * FRAME + 1e-3, `nobody any more: {out.arrived} studs, {out.step} studs/s in a step`)
end

-- On a slope and on stairs he goes as far as on flat ground, along his way, and stays on the ground.
local function slope(degrees, from) -- flat, then up or down
	local rise = math.tan(math.rad(degrees))
	return if from then { { -60, 0 }, { from, 0 }, { 200, (200 - from) * rise } } else { { -60, -60 * rise }, { 200, 200 * rise } }
end
local function stairs(up, run, from)
	local line, height = { { -60, 0 }, { from, 0 } }, 0
	for i = 0, 29 do
		local x = from + i * run
		table.insert(line, { x, height + up })
		height += up
		table.insert(line, { x + run, height })
	end
	table.insert(line, { from + 200, height })
	return line
end
for _, dt in { 1 / 30, 1 / 60 } do
	for _, degrees in { 5, 15, 25, 35, 45, 50, -15, -30, -45, -50 } do
		for _, from in { false, 1, 5, 12 } do
			local out = flight(slope(degrees, from or nil), { dt = dt })
			check(math.abs(out.far - REACH) < 0.15 and out.step < 4, `a slope of {degrees} degrees from {from}: {out.far} studs along it`)
			check(out.off < 0.5 and out.fastest <= gun.Dash + 1e-3, `on the ground: {out.off} studs from it`)
		end
	end
	for _, case in { { 1, 2 }, { 0.5, 1 }, { 1, 1 }, { 0.5, 2 }, { 1.5, 2 }, { -1, 2 }, { -1, 1 } } do
		for _, from in { 1, 3.3, 9, -6.5 } do
			local out = flight(stairs(case[1], case[2], from), { dt = dt })
			check(math.abs(out.far - REACH) < 0.15 and out.step < 4, `stairs {case[1]} every {case[2]} from {from}: {out.far} studs along them, steps of {out.step}`)
			check(out.off < math.abs(case[1]) + 0.05, `over the steps, not in them: {out.off}`)
			if case[1] == 1 and case[2] == 2 and from == -6.5 then
				check(math.abs(math.sqrt(out.arrived ^ 2 * 1.25) - REACH) < 0.6, `also as the crow flies: {out.arrived}`)
			end
		end
	end
	for _, degrees in { 52, 60, 75, 89 } do
		local out = flight(slope(degrees, 20), { dt = dt })
		check(out.arrived < 20 and out.arrived > 20 - gun.Gap - 0.1 and out.off < 0.1, `{degrees} degrees is a wall: {out.arrived}`)
	end
	-- low walls: one step is no wall, two studs are
	for _, high in { 0.5, 1, 1.5 } do
		for _, from in { 6.2, 10, 14.9 } do
			local out = flight({ { -60, 0 }, { from, 0 }, { from, high }, { 200, high } }, { dt = dt })
			check(math.abs(out.far - REACH) < 0.15, `a step of {high} at {from}: {out.far}`)
		end
	end
	for _, high in { 2, 2.3, 2.8, 4, 6, 30 } do
		for _, from in { 16.3, 17, 17.8, 19 } do
			for _, wide in { 0.2, 1, 40 } do
				local out = flight({ { -60, 0 }, { from, 0 }, { from, high }, { from + wide, high }, { from + wide, 0 }, { 200, 0 } }, { dt = dt })
				check(out.arrived + out.after <= from - 2.5 and out.off < 0.01, `a wall of {high}, {wide} thick, at {from}: never through it: {out.arrived}`)
				local wanted = if high > World.CHEST then from - gun.Gap else nil
				check(not wanted or math.abs(out.arrived - wanted) < 0.05, `the fist lands on it: {out.arrived}, {wanted} wanted`)
				check(high > 2.1 or out.arrived >= from - 4.1, `he goes as near as his body can: {out.arrived}`)
			end
		end
	end
end
do
	local hill = { { -60, 0 }, { 5, 0 }, { 20, 10 }, { 24, 10 }, { 24, 40 } } -- a house on a hill
	local out = flight(hill)
	local there = math.sqrt(15 ^ 2 + 10 ^ 2) + 5 + 4 - gun.Gap
	check(math.abs(out.far - math.min(there, REACH)) < 0.3 and out.step < 1, `a wall at the top of a slope: {out.far}, {there} wanted`)
	for _, degrees in { 15, 30, -25 } do -- an enemy further up or down, whom the flat box of the blow would not see from the foot of the slope
		out = flight(slope(degrees, 1), { enemy = 20 })
		check(math.abs(out.gap - gun.Gap) < 0.3, `an enemy on a slope of {degrees} degrees: {out.gap}`)
	end
	out = flight(slope(45, 1), { enemy = 14 })
	check(out.gap < gun.Gap and heightAt(slope(45, 1), 14) - heightAt(slope(45, 1), out.arrived) < gun.Box.Y / 2 + 2.5, `a steep slope: near enough for the blow to touch him: {out.gap}`)
end
do -- something comes in his way after the spring: a door, a part that has just been loaded
	rested()
	Input.attack(GUN)
	until_(gun.Launch + 0.05)
	wall(root.Position.Z - 7)
	local z = root.Position.Z - 7
	until_(gun.At + gun.Stand)
	check(root.Position.Z - z > 2.5, `never through it: {root.Position.Z - z}`)
	client.walls = nil
end

-- in the air
local function fly(height)
	rested(Vector3.new(0, 3, 0))
	root.CFrame = CFrame.new(0, height, 0)
	root.AssemblyLinearVelocity = Vector3.new(0, 20, -10)
	humanoid:ChangeState(States.Freefall)
	Input.attack(GUN)
	local _, start = Input.attacking()
	local highest, lowest, from = -math.huge, math.huge, root.Position
	while client.now - start < gun.At + gun.Stand - 0.01 do
		client.frame(FRAME)
		for _ = 1, 4 do -- four steps of the physics
			root.AssemblyLinearVelocity -= Vector3.yAxis * client.workspace.Gravity * FRAME / 4
			root.CFrame += root.AssemblyLinearVelocity * FRAME / 4
		end
		if client.now - start < gun.Launch - FRAME then
			from = root.Position
		end
		if client.now - start > 0.2 then
			highest, lowest = math.max(highest, root.Position.Y), math.min(lowest, root.Position.Y)
		end
	end
	local way = from.Z - root.Position.Z
	client.frame(FRAME)
	client.frame(FRAME)
	humanoid:ChangeState(States.Running)
	return way, highest - lowest
end
client.floor = function()
	return 0
end
local way, drop = fly(10)
check(math.abs(way - REACH) < 1.5 and drop < 1, `in the air he hangs, then flies flat: {way} studs, {drop} up or down`)
client.floor = function(_, z)
	return if z > -9 then 0 else nil
end
way, drop = fly(10)
check(way < 7.6 and way > 3, `above the ground its end stops him too: {way}`)
client.floor = function()
	return nil
end
way = fly(10)
check(math.abs(way - REACH) < 1.5, `above a hole he crosses it: {way}`)
client.floor = function(x, z)
	return if z > -4 and z < -2 then 0 else nil
end
way = fly(10)
check(math.abs(way - REACH) < 1.5, `and no rock on the way holds him back: {way}`)
client.floor = function()
	return 0
end
rested()
humanoid:ChangeState(States.Swimming)
Input.attack(GUN)
top = 0
until_(1)
check(top == 0 and Input.attacking() == GUN, "in the water he strikes without moving")
humanoid:ChangeState(States.Running)
rested()
client.run:UnbindFromRenderStep("Server")
weapon:Destroy()
client.look = CFrame.lookAlong(Vector3.new(0, 9, 12), Vector3.new(0, -0.3, -1))

answers = nil
-- With the rules of the real server, far away: the same numbers on both sides -----------------------------------------------
local serverBody = Mock.make("Model", "Moi", client.workspace)
Mock.make("Humanoid", "Humanoid", serverBody)
Mock.make("Part", "HumanoidRootPart", serverBody)
local wire = { up = 0.05, down = 0.05, jitter = 0, state = "Transformed", canAct = true, toServer = {}, toClient = {}, refused = 0, started = {}, attacks = {} }
local serverMe = { Character = serverBody, UserId = 1, Name = "Moi", ready = nil :: number? }
function serverMe:SetAttribute(name, value) -- of the player; the other attributes are on his body
	check(name == "Ready_KongGun" and self == serverMe, "the only one that an attack writes on the player")
	self.ready = value
end
local serve = client.serve({
	CombatState = { canAct = function()
		return wire.canAct
	end },
	DamageService = { clearLine = function() -- nobody to hurt and no wall: only the times are looked at here
		return true
	end, firstWall = function()
		return nil
	end },
	TransformationService = { state = function()
		return wire.state
	end },
}, {
	GetPlayers = function()
		return { serverMe }
	end,
	GetPlayerFromCharacter = function()
		return nil
	end,
})
local Service, Attacks = serve("StrikeService"), serve("AttackService")
local function post(box, delay, message) -- in order, like a remote
	local last = box[#box]
	message.at = math.max(client.now + delay + math.random() * wire.jitter, if last then last.at else 0)
	table.insert(box, message)
end
local told = #client.requests
local serverSeen, attackSeen
local hadAttack = nil :: number?
local function stepWire()
	while told < #client.requests do
		told += 1
		if client.requests[told][1] == "Attack" then
			post(wire.toServer, wire.up, { id = client.requests[told][2] })
			continue
		end
		local index, start = Input.hit()
		post(wire.toServer, wire.up, { index = index, start = start })
	end
	while wire.toServer[1] and wire.toServer[1].at <= client.now do
		local message = table.remove(wire.toServer, 1)
		if message.id then
			Attacks.onRequest(serverMe, message.id)
		elseif Service.request(serverMe) then
			wire.last = message
		else
			wire.refused += 1
		end
	end
	Service.step(client.now)
	Attacks.step(client.now)
	local attack = serverBody:GetAttribute("AttackStart")
	if attack ~= attackSeen then
		attackSeen = attack
		if attack then
			table.insert(wire.attacks, attack)
		end
		post(wire.toClient, wire.down, { isAttack = true, name = serverBody:GetAttribute("AttackName"), start = attack, ready = serverMe.ready })
	end
	local start = serverBody:GetAttribute("StrikeStart")
	if start ~= serverSeen then
		serverSeen = start
		local index = serverBody:GetAttribute("StrikeIndex")
		if start then
			table.insert(wire.started, { server = index, client = wire.last.index, late = start - wire.last.start })
		end
		post(wire.toClient, wire.down, { index = index, start = start })
	end
	while wire.toClient[1] and wire.toClient[1].at <= client.now do
		local message = table.remove(wire.toClient, 1)
		if message.isAttack then
			hadAttack = message.start or hadAttack
			me:SetAttribute("Ready_KongGun", message.ready)
			body:SetAttribute("AttackName", message.name)
			body:SetAttribute("AttackStart", message.start)
			continue
		end
		body:SetAttribute("StrikeIndex", message.index)
		body:SetAttribute("StrikeStart", message.start)
	end
end
local function play(seconds, each)
	for _ = 1, math.round(seconds / FRAME) do
		frame()
		if each then
			each()
		end
		stepWire()
	end
end
local function fresh(up, down, jitter)
	wire.up, wire.down, wire.jitter = up, down, 0
	client.ping = up + down
	play(2)
	Input.strike() -- the distance is known from the answer
	play(4)
	wire.jitter = jitter
	wire.refused = 0
	table.clear(wire.started)
	table.clear(log)
end
local function wrong(from) -- hits whose number is not the same on both sides
	local count = 0
	for i = from or 1, #wire.started do
		count += if wire.started[i].server ~= wire.started[i].client then 1 else 0
	end
	return count
end

-- The last number: hits that may be lost or counted otherwise. So far away and so uneven, an answer sometimes comes later
-- than anybody would wait for it, and the two sides need a few hits to be in step again. Measured over 90 seeds: 63
-- without any, at most 7 refused and 8 with another number out of 35.
for _, case in { { 0.01, 0.01, 0, 0 }, { 0.05, 0.05, 0.03, 0 }, { 0.15, 0.1, 0.08, 0 }, { 0.4, 0.4, 0.1, 0 }, { 0.6, 0.3, 0.15, 9 } } do
	fresh(case[1], case[2], case[3])
	local shownBefore = log
	table.clear(shownBefore)
	held = client.press("MouseButton1")
	local sentAtFirst = #client.requests
	for _ = 1, 20 * 60 do
		frame()
		stepWire()
		local index, start = Input.hit()
		if start ~= seen then
			seen = start
			table.insert(log, { index = index, start = start })
		end
	end
	client.release(held)
	play(2)
	local what = `ping {case[1] + case[2]} s, jitter {case[3]}`
	check(#wire.started >= 32 - case[4] and wire.refused <= case[4] and wrong() <= case[4], `{what}: {#wire.started} hits, {wire.refused} refused, {wrong()} with another number`)
	check(#log == #client.requests - sentAtFirst + 1 or #log == #client.requests - sentAtFirst, `{what}: nothing is played twice: {#log} shown`)
	local breaks = 0
	for i, hit in log do
		breaks += if hit.index == (if i > 1 then log[i - 1].index % 4 + 1 else 1) then 0 else 1
	end
	check(breaks <= case[4], `{what}: the answers disturb what is shown {breaks} times`)
end

for _, way in { { 0.02, 0.4 }, { 0.4, 0.02 } } do -- the distance changes while he rests
	fresh(way[1], way[1], 0)
	wire.up, wire.down = way[2], way[2]
	held = client.press("MouseButton1")
	play(12)
	client.release(held)
	play(2)
	check(wrong() <= 2 and wrong(6) == 0, `ping from {way[1]} to {way[2]} s: {wrong()} hits with another number, {wrong(6)} after the fifth`)
end

-- clicks at any moment: near the end of the window the two sides may disagree, and they agree again by themselves
local total, bad, longest = 0, 0, 0
for round = 1, 6 do
	fresh(0.05 * (round % 4) + 0.03, 0.06, 0.05)
	local nextClick = 0
	play(40, function()
		nextClick -= FRAME
		if nextClick <= 0 then
			nextClick = 0.12 + math.random() ^ 2 * 1.4
			Input.strike()
		end
	end)
	play(1)
	total += #wire.started
	bad += wrong()
	local row = 0
	for _, hit in wire.started do
		row = if hit.server ~= hit.client then row + 1 else 0
		longest = math.max(longest, row)
	end
end
check(total > 250 and bad / total < 0.04 and longest <= 3, `any rhythm: {bad} of {total} hits with another number, {longest} in a row at most`)

-- the server refuses: what comes after has the number of the server
for _, ping in { 0.05, 0.25 } do
	for length = 1, 3 do
		fresh(ping, ping, 0.02)
		held = client.press("MouseButton1")
		play(1)
		wire.canAct = false -- the client does not know
		play(length * 0.43)
		wire.canAct = true
		local from = #wire.started + 1
		play(6)
		client.release(held)
		play(1)
		local late = 0
		for i = from, #wire.started do
			late = if wire.started[i].server ~= wire.started[i].client then i - from + 1 else late
		end
		check(#wire.started - from > 8 and late <= (if ping < 0.1 then 2 else 4), `refused for {length * 0.43} s, ping {2 * ping}: in step again after {late} hits`)
	end
end

-- a hit that the server starts by itself is shown, once; an old one is not
fresh(0.05, 0.05, 0)
wire.last = { index = 1, start = client.now }
sentBefore = strikes()
Service.request(serverMe)
play(0.3)
check(Input.hit() == 1 and math.abs(client.now - select(2, Input.hit()) - 0.3) < 0.03 and strikes() == sentBefore, "a hit started by the server is seen at its true age")
play(3)

-- the special attack, far away: the one that is shown is the one that the server starts, once
local shown = {} -- start of each attack that the player saw, and how long he saw it
local isGood = true -- never an attack and the swing of a hit together
local function watch()
	local id, start = Input.attacking()
	local last = shown[#shown]
	if id and (not last or last.isOver) then
		table.insert(shown, { start = start, first = start, from = client.now, to = client.now, isOver = false })
	elseif id then
		last.start, last.to = start, client.now
	elseif last then
		last.isOver = true
	end
	local index, hitAt = Input.hit()
	if id and index > 0 and client.now < hitAt + rules.Hits[index].At then
		isGood = false
	end
end
local function freshAttack(up, down, jitter)
	fresh(up, down, jitter)
	play(gun.Cooldown)
	Input.attack(GUN) -- the distance is known from the answer
	play(gun.Cooldown + 1)
	table.clear(shown)
	table.clear(wire.attacks)
	table.clear(soon)
end
for _, case in { { 0, 0, 0 }, { 0.05, 0.05, 0 }, { 0.05, 0.05, 0.04 }, { 0.15, 0.15, 0 }, { 0.15, 0.15, 0.1 }, { 0.25, 0.05, 0.1 } } do
	local what = `attack, ping {case[1] + case[2]} s, jitter {case[3]}`
	freshAttack(case[1], case[2], case[3])
	local asked = {}
	for _ = 1, 25 do
		while Input.cooldown(GUN) > 0 do -- used again in the very instant it is ready here
			play(FRAME, watch)
		end
		check(Input.attack(GUN) and Input.attacking() == GUN, `{what}: shown at once`)
		table.insert(asked, client.now)
		watch()
		for _ = 1, math.random(3, 60) do
			play(FRAME, watch)
			check(not Input.attack(GUN), `{what}: not a second one`)
		end
		play(1.5, watch)
	end
	play(1, watch)
	check(#wire.attacks == 25 and #shown == 25, `{what}: {#wire.attacks} on the server, {#shown} shown, 25 asked`)
	for i, seenHere in shown do
		local late = wire.attacks[i] - asked[i]
		check(late > case[1] - 1e-6 and late < case[1] + case[3] + 2.5 * FRAME, `{what}: {late} s later there`)
		-- On a way there that is much longer than the way back, it cannot be told from a server that starts late: then the
		-- charge lasts that much longer.
		local shift = seenHere.start - asked[i]
		local most = case[1] - case[2] + case[3] + 3 * FRAME
		check(shift == 0 or case[1] - case[2] > 0.1 and shift > 0.2 and shift < most, `{what}: the answer changes nothing of what is shown: {shift} s`)
		check(math.abs(seenHere.to - seenHere.from - gun.Length - shift) < 1.5 * FRAME, `{what}: shown to its end: {seenHere.to - seenHere.from} s`)
	end
	check(math.abs(Input.cooldown(GUN) - math.max(wire.attacks[25] + gun.Cooldown - client.now, 0)) < 1e-6, `{what}: the seconds left are those of the server`)
end

-- everything together, at any rhythm
for _, case in { { 0.02, 0.02, 0 }, { 0.05, 0.05, 0.05 }, { 0.15, 0.15, 0.1 } } do
	local what = `hits and attacks, ping {case[1] + case[2]} s, jitter {case[3]}`
	freshAttack(case[1], case[2], case[3])
	isGood = true
	local pause, granted, sentFrom = 1, 0, attacks()
	held = client.press("MouseButton1")
	play(120, function()
		watch()
		pause -= FRAME
		if pause <= 0 then
			pause = 0.15 + math.random() * 1.6
			granted += if Input.attack(GUN) then 1 else 0
			if math.random() < 0.5 then
				client.release(held)
				held = client.press("MouseButton1")
			end
		end
	end)
	client.release(held)
	play(3, watch)
	local sentHere = attacks() - sentFrom
	check(granted >= 15 and granted == sentHere, `{what}: {granted} granted, {sentHere} sent`)
	check(#wire.attacks == sentHere and #shown == sentHere, `{what}: {sentHere} sent, {#wire.attacks} on the server, {#shown} shown`)
	check(isGood, `{what}: never over the swing of a hit`)
	check(#wire.started > 100 and wire.refused <= #wire.started * 0.05 and wrong() <= #wire.started * 0.05, `{what}: {#wire.started} hits, {wire.refused} refused, {wrong()} with another number`)
end

-- refused there: the client did not know that he was held
for _, ping in { 0, 0.05, 0.15 } do
	freshAttack(ping, ping, 0.02)
	local started = client.now
	wire.canAct = false
	check(Input.attack(GUN), "asked")
	while Input.attacking() and client.now < started + 3 do
		play(FRAME, watch)
	end
	local after = client.now - started - 2 * ping
	check(#wire.attacks == 0 and after > 0.3 and after < 0.48, `refused, ping {2 * ping}: taken back {after} s after the answer should have come`)
	check(Input.cooldown(GUN) == 0, "and it can be asked for again")
	wire.canAct = true
	check(Input.attack(GUN), "at once")
	play(3, watch)
	check(#wire.attacks == 1 and #shown == 2, "this time it runs")
end

-- refused there, and stopped here before the answer could come: he was locked there first
freshAttack(0.05, 0.05, 0)
wire.canAct = false
check(Input.attack(GUN), "asked")
play(0.05, watch)
body:SetAttribute("Immobilized", true)
play(0.6, watch)
check(Input.attacking() == nil and #wire.attacks == 0, "locked on both sides, and it never started there")
body:SetAttribute("Immobilized", nil)
wire.canAct = true
play(FRAME, watch)
check(Input.cooldown(GUN) == 0 and Input.attack(GUN), `no rest is due for an attack that never started: {Input.cooldown(GUN)} s`)
play(3, watch)
check(#wire.attacks == 1 and Input.cooldown(GUN) > 2.5, "and this one costs its rest")

-- interrupted there
for _, ping in { 0.02, 0.15 } do
	for _, age in { 0.3, 0.6, 0.9 } do
		freshAttack(ping, ping, 0)
		local started = client.now
		Input.attack(GUN)
		play(age, watch)
		wire.canAct = false
		while Input.attacking() do
			play(FRAME, watch)
		end
		wire.canAct = true
		local over = client.now - started - math.max(age, ping) - ping
		check(over < 3.5 * FRAME or ping > 0.1 and age > 0.9, `interrupted after {age} s, ping {2 * ping}: stops {over} s after the message could arrive`)
		check(#shown == 1 and Input.cooldown(GUN) > 3, "once, and its rest stays due")
		play(2, watch)
		check(#shown == 1, "and it does not come back")
	end
end

-- started later there: the hit before it arrived late, and its blow came first
freshAttack(0.02, 0.02, 0)
wire.up = 0.3
Input.strike()
play(FRAME, watch)
wire.up = 0.02
play(rules.Hits[1].At, watch)
Input.attack(GUN)
local askedAt = client.now
play(0.4, watch)
local _, movedTo = Input.attacking()
check(#wire.attacks == 1 and wire.attacks[1] - askedAt > 0.22, `the server starts {wire.attacks[1] - askedAt} s later`)
check(movedTo > askedAt + 0.15 and movedTo <= wire.attacks[1] and wire.attacks[1] - movedTo < 0.08, `what is shown waits for it, less the way there: {movedTo - askedAt} s of {wire.attacks[1] - askedAt}`)
play(3, watch)
check(#shown == 1, "without starting again")
-- an answer that comes after it was given up: at its true age, without asking again
freshAttack(0.02, 0.02, 0)
wire.up = 0.55
Input.attack(GUN)
play(0.5, watch)
check(Input.attacking() == nil, "given up")
play(0.15, watch)
check(Input.attacking() == GUN and math.abs(select(2, Input.attacking()) - wire.attacks[1]) < 1e-6 and #wire.attacks == 1, "it did start: shown where it is now")
wire.up = 0.02
play(3, watch)
-- the same, asked for again meanwhile: the server answers the first one, and has nothing to say about the second
freshAttack(0.02, 0.02, 0)
wire.down = 0.55
Input.attack(GUN)
play(0.5, watch)
check(Input.attacking() == nil and Input.attack(GUN), "given up, and asked for again")
wire.down = 0.02
play(0.15, watch)
while client.now < wire.attacks[1] + gun.Length - 2 * FRAME do
	check(Input.attacking() == GUN and select(2, Input.attacking()) == wire.attacks[1], "the one that runs there is shown to its end")
	play(FRAME, watch)
end
play(3, watch)
check(#wire.attacks == 1 and Input.attacking() == nil and Input.cooldown(GUN) > 1, "once, and its rest is due")
-- and one that nobody here asked for
freshAttack(0.05, 0.05, 0)
sentAttacks = attacks()
Attacks.onRequest(serverMe, GUN)
play(0.3, watch)
check(Input.attacking() == GUN and math.abs(client.now - select(2, Input.attacking()) - 0.3) < 0.03 and attacks() == sentAttacks, "an attack started by the server is seen at its true age")
play(7)

-- death in the middle, and another body
check(Input.attack(GUN), "an attack before he dies")
play(0.3)
humanoid.Health = 0
frame()
check(Input.attacking() == nil and not Input.attack(GUN), "the dead do not attack")
humanoid.Health = 100
play(7)
held = client.press("MouseButton1")
play(0.5)
humanoid.Health = 0
sentBefore = strikes()
play(0.5)
check(strikes() == sentBefore and not Input.strike(), "the dead do not hit")
me:SetAttribute("TransformState", "Normal")
body:Destroy()
me.Character = nil
client.frame(FRAME)
client.frame(FRAME)
check(Input.hit() == 0, "the series ends with the body")
body = client.character(me)
humanoid, root = body.Humanoid, body.HumanoidRootPart
frames(1)
check(strikes() == sentBefore and Input.hit() == 0, "and the new one starts with none")
me:SetAttribute("TransformStart", client.now - 9)
me:SetAttribute("TransformState", "Transformed")
frames(0.1)
check(Input.hit() == 1 and strikes() == sentBefore + 1, "the button is still down: he starts at once when he may")
client.release(held)
frames(3)
frames(6)
Input.attack(GUN)
frames(0.3)
check(Input.attacking() == GUN, "an attack in the old body")
body:Destroy()
me.Character = nil
client.frame(FRAME)
body = client.character(me)
humanoid, root = body.Humanoid, body.HumanoidRootPart
frame()
check(Input.attacking() == nil and Input.cooldown(GUN) > 5, "the new one does not go on with it, and its rest stays due")
sentBefore = strikes()
check(Input.strike() and strikes() == sentBefore + 1 and root.Position.Magnitude < 8, "free at once, where he appeared")
frames(7)
Input.attack(GUN)
frames(0.3)
me:SetAttribute("TransformState", "Normal")
frame()
check(Input.hit() == 0 and Input.attacking() == nil and not Input.attack(GUN), "nothing left of it once he is himself again")
serverBody:Destroy()
client.run:UnbindFromRenderStep("Walk")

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
local fingers, pushes = {}, {}
local hud = Hud.new(me.PlayerGui, function()
	presses += 1
	return true
end, function(input)
	table.insert(fingers, input)
	return true
end, function(id)
	table.insert(pushes, id)
	return true
end)
local chip = hud.parts.chips.list[1]
check(#hud.parts.chips.list == 1 and chip.id == GUN and chip.name.Text == "Kong Gun", "one chip for each special attack")
local function look(mode, gauge, pad)
	return { mode = mode, gauge = gauge, t = 0, key = pad or "G" }
end
for _ = 1, 120 do
	hud:Update(1 / 60, look("Ready", 528))
end
check(hud.fill == 1 and hud.parts.label.Text == "PRÊT   APPUIE SUR G", "full and ready")
check(not chip.box.Visible and not chip.button.Visible, "nothing about the attacks before he is transformed")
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
local function inBar(item, bar, width, height, scale) -- something that is placed in the gauge, and as large as it is there
	local at, anchor = item.Position, item.AnchorPoint
	local x = bar[1] + at.X.Scale * (bar[3] - bar[1]) + (at.X.Offset - anchor.X * width) * scale
	local y = bar[2] + at.Y.Scale * (bar[4] - bar[2]) + (at.Y.Offset - anchor.Y * height) * scale
	return { x, y, x + width * scale, y + height * scale }
end
local besides, rows = 0, 0
for _, screen in { Vector2.new(1920, 1022), Vector2.new(1280, 662), Vector2.new(800, 542), Vector2.new(3840, 2100), Vector2.new(667, 317), Vector2.new(844, 332), Vector2.new(568, 262), Vector2.new(390, 740), Vector2.new(1180, 762) } do
	for _, isTouch in { false, true } do
		hud:Layout(screen, isTouch)
		local parts = hud.parts
		local bar = box(parts.panel, screen, 440, 58, parts.scale.Scale)
		local what = `{screen} {isTouch}`
		check(bar[1] >= 0 and bar[3] <= screen.X and bar[2] >= 0 and bar[4] <= screen.Y, "gauge on the screen " .. what)
		local hotbar = { screen.X / 2 - 330, screen.Y - 72, screen.X / 2 + 330, screen.Y }
		check(apart(bar, hotbar), "gauge off the inventory bar " .. what)
		local size = chip.box.Size
		local beside = inBar(chip.box, bar, size.X.Offset, size.Y.Offset, parts.scale.Scale)
		local notice = inBar(parts.toast, bar, 440, parts.toast.Size.Y.Offset, parts.scale.Scale) -- as wide as the longest text
		check(apart(beside, notice) and apart(notice, hotbar), "the notice covers neither " .. what)
		check(apart(beside, bar) and apart(beside, hotbar), "chip off the gauge and the inventory bar " .. what)
		check(beside[1] >= 4 and beside[2] >= 0 and beside[3] <= screen.X - 4 and beside[4] <= screen.Y, `chip on the screen {what}: {table.concat(beside, " ")}`)
		check((beside[4] - beside[2]) >= 34 and 22 * parts.scale.Scale >= 15, `large enough to be read {what}: {beside[4] - beside[2]} pixels`)
		besides += if beside[1] >= bar[3] then 1 else 0
		rows += if beside[1] < bar[3] then 1 else 0
		if isTouch then
			local isSmall = math.min(screen.X, screen.Y) <= 500
			local size = if isSmall then 70 else 120
			local x, y = screen.X - (size * 1.5 - 10), if isSmall then screen.Y - 90 else screen.Y - 210
			local button = box(parts.button, screen, 66, 66, parts.buttonScale.Scale)
			check(parts.button.Visible and apart(button, { x, y, x + size, y + size }), "button off the jump button " .. what)
			check(apart(button, bar) and button[2] >= 0 and button[3] <= screen.X, "button on the screen " .. what)
			check(not parts.strike.Visible, "nothing to hit with before the transformation")
			for _ = 1, 60 do
				hud:Update(1 / 60, look("Transformed", 400, ""))
			end
			check(parts.strike.Visible and math.abs(parts.strikeScale.Scale - hud.strikeSize) < 1e-3, "the button that hits")
			local hit = box(parts.strike, screen, 66, 66, parts.strikeScale.Scale)
			check(apart(hit, bar) and hit[1] >= 0 and hit[2] >= 0 and hit[3] <= screen.X and hit[4] <= hotbar[2] + 1, "off the gauge and the inventory bar " .. what)
			local jump = { x + size / 2, y + size / 2, size / 2 }
			local function circle(at)
				return { (at[1] + at[3]) / 2, (at[2] + at[4]) / 2, (at[3] - at[1]) / 2 }
			end
			check(chip.button.Visible and chip.box.Visible, "the button of the attack, and its chip")
			local gunBox = box(chip.button, screen, 66, 66, chip.buttonScale.Scale)
			check(gunBox[3] - gunBox[1] >= 56, `large enough for a thumb {what}: {gunBox[3] - gunBox[1]}`)
			check(apart(gunBox, bar) and apart(gunBox, beside) and apart(gunBox, hotbar) and gunBox[1] >= 0.45 * screen.X and gunBox[2] >= 0 and gunBox[3] <= screen.X, `the attack off everything else {what}: {table.concat(gunBox, " ")}`)
			check(apart(hit, beside) and apart(button, beside), "the other round buttons off the chip " .. what)
			local rounds = { jump = jump, transformation = circle(button), hit = circle(hit), attack = circle(gunBox) }
			for name, own in rounds do
				for other, its in rounds do
					local gap = math.sqrt((own[1] - its[1]) ^ 2 + (own[2] - its[2]) ^ 2) - own[3] - its[3]
					check(name == other or gap >= 7, `{gap} pixels between the round buttons ({name}, {other}) {what}`)
				end
			end
			hud:Update(1 / 60, look("Ready", 528, ""))
		else
			hud:Update(1 / 60, look("Transformed", 400))
			check(not parts.button.Visible and not parts.strike.Visible and not chip.button.Visible, "no round button without touch")
			check(chip.box.Visible, "but the chip")
		end
	end
end

check(besides > 8 and rows > 1, `both places were seen: {besides} beside the gauge, {rows} in a row`)

-- what a chip says
hud:Layout(Vector2.new(844, 332), true)
local function attackLook(left, attack, pad)
	local new = look("Transformed", 400, pad or "")
	new.left, new.attack, new.pad = { [GUN] = left }, attack, pad
	return new
end
for _ = 1, 30 do
	hud:Update(1 / 60, attackLook(0))
end
check(chip.ready.Visible and chip.ready.Text == "PRÊT" and not chip.track.Visible and chip.time.Text == "" and not chip.veil.Visible and chip.buttonFist.Visible and chip.buttonTime.Text == "", "ready")
local lastSize = 2
for left = gun.Cooldown, 0.05, -0.05 do
	hud:Update(0.05, attackLook(left, 7))
	local part = chip.fill.Size.X.Scale
	check(math.abs(part - left / gun.Cooldown) < 1e-6 and part < lastSize, "the bar empties with the time")
	check(chip.time.Text == `{math.ceil(left - 1e-3)} s` and chip.buttonTime.Text == tostring(math.ceil(left - 1e-3)), `seconds left: {chip.time.Text} for {left}`)
	check(not chip.ready.Visible and chip.track.Visible and chip.veil.Visible and not chip.buttonFist.Visible, "not ready")
	local keys = chip.veilLevel.Transparency.Keypoints
	for i = 2, #keys do
		check(keys[i].Time > keys[i - 1].Time, "a shape that the engine accepts")
	end
	check(keys[1].Time == 0 and keys[#keys].Time == 1, "from one end to the other")
	lastSize = part
end
hud:Update(1 / 60, attackLook(0))
check(chip.ready.Visible and chip.glow.Thickness > 3.5 and chip.buttonHalo.Transparency < 0.3, "it flashes when it is ready again")
for _ = 1, 60 do
	hud:Update(1 / 60, attackLook(0))
end
check(chip.glow.Thickness == 2 and chip.buttonHalo.Transparency == 1, "and only for an instant")
hud:Update(1 / 60, attackLook(0, nil, "X"))
check(chip.key.Text == "X" and not chip.fist.Visible, "its button on a gamepad")
hud:Update(1 / 60, attackLook(0))
check(chip.key.Text == "" and chip.fist.Visible, "a fist otherwise")
hud:Update(1 / 60, attackLook(5, 9))
check(chip.buttonScale.Scale < 0.95 * hud.parts.chips.size, "the button gives way when the attack starts, whatever started it")

-- asked for too soon
for _, isCalm in { false, true } do
	client.game.GuiService.ReducedMotionEnabled = isCalm
	hud:TooSoon(GUN, 2.3)
	local most = 0
	for _ = 1, 20 do
		hud:Update(1 / 60, attackLook(2.3, 9))
		most = math.max(most, math.abs(chip.box.Position.X.Offset - chip.home.X.Offset))
	end
	check(hud.parts.toast.Visible and hud.parts.toastText.Text == "Kong Gun : prêt dans 3 s", hud.parts.toastText.Text)
	check(if isCalm then most == 0 else most > 1 and most <= 5, `it shakes, except for who wants no motion: {most}`)
	for _ = 1, 120 do
		hud:Update(1 / 60, attackLook(2.3, 9))
	end
	check(chip.box.Position == chip.home and not hud.parts.toast.Visible, "and is still again")
end
client.game.GuiService.ReducedMotionEnabled = false
local push = client.press("Touch", nil, true, chip.button)
check(#pushes == 1 and pushes[1] == GUN and #fingers == 0 and presses == 0, "a finger on the button of the attack")
push.UserInputState = Enum.UserInputState.Change
Mock.fire(chip.button, "InputBegan", push)
check(#pushes == 1, "a finger that slides over it does not press it")
hud:Update(1 / 60, look("Filling", 100))
check(not chip.box.Visible and not chip.button.Visible, "gone with the transformation")

-- the button that hits
hud:Layout(Vector2.new(844, 332), true)
for _ = 1, 60 do
	hud:Update(1 / 60, look("Transformed", 400, ""))
end
local down = client.press("Touch", nil, true, hud.parts.strike)
check(#fingers == 1 and fingers[1] == down and presses == 0, "a finger on it")
hud:Update(1 / 60, look("Transformed", 400, ""))
check(hud.parts.strikeScale.Scale < 0.95 * hud.strikeSize, "it gives way")
for _ = 1, 60 do
	hud:Update(1 / 60, look("Transformed", 400, ""))
end
check(hud.parts.strikeScale.Scale > 0.99 * hud.strikeSize, "and comes back")
local again = look("Transformed", 400, "")
again.hit = 5
hud:Update(1 / 60, again)
check(hud.parts.strikeScale.Scale < 0.95 * hud.strikeSize, "once more at each hit while it is held")
down.UserInputState = Enum.UserInputState.Change
Mock.fire(hud.parts.strike, "InputBegan", down)
check(#fingers == 1, "a finger that slides over it does not press it")
hud:Destroy()

-- the real screen: the button ends in Input, and the way to hit is told once
for _, case in { { "KeyboardAndMouse", "Clic gauche : frapper" }, { "Touch", "Touche l'écran : frapper" }, { "Gamepad", "R2 : frapper" } } do
	local other = Mock.client({})
	local service, mate = other.game.UserInputService, other.player
	service.PreferredInput, service.TouchEnabled = case[1], case[1] == "Touch"
	other.character(mate)
	other.module("Input").start()
	other.module("Hud").start()
	local screen = mate.PlayerGui.TransformationHud
	local function run(seconds)
		for _ = 1, seconds * 30 do
			other.frame(1 / 30)
		end
	end
	local notice = screen.Gauge.Notice
	run(1)
	check(not notice.Visible and not screen.StrikeButton.Visible, "nothing to say yet")
	mate:SetAttribute("TransformStart", other.now - 9)
	mate:SetAttribute("TransformState", "Transformed")
	run(1)
	check(notice.Visible and notice.Text.Text == case[2], `how to hit: {notice.Text.Text}`)
	check(screen.StrikeButton.Visible == (case[1] == "Touch"), "a round button on touch screens only")
	check(screen.Gauge.KongGun.Visible and screen.KongGunButton.Visible == (case[1] == "Touch"), "and the attack")
	check(screen.Gauge.KongGun.Key.Text == (if case[1] == "Gamepad" then "X" else ""), "its key on a gamepad")
	if case[1] == "Touch" then
		local input = other.press("Touch", nil, true, screen.StrikeButton)
		check(#other.requests == 1 and other.requests[1][1] == "Strike" and other.module("Input").hit() == 1, "the round button hits")
		run(0.5)
		check(#other.requests == 2, "again while it is held")
		other.release(input)
		run(1)
		check(#other.requests == 2, "until the finger leaves, wherever it is")
	end
	run(5)
	check(not notice.Visible, "a few seconds")
	local before = #other.requests
	local mine = screen.Gauge.KongGun
	local bagged = if case[1] == "KeyboardAndMouse" then other.give("Kong Gun") else nil
	local function useIt()
		if case[1] == "Touch" then
			other.release(other.press("Touch", nil, true, screen.KongGunButton))
		elseif case[1] == "Gamepad" then
			other.release(other.press("Gamepad1", "ButtonX"))
		else
			other.choose(bagged)
		end
	end
	useIt()
	check(#other.requests == before + 1 and other.requests[before + 1][1] == "Attack" and other.requests[before + 1][2] == "KongGun", `the attack, with {case[1]}`)
	mate.Character:SetAttribute("AttackName", "KongGun")
	mate.Character:SetAttribute("AttackStart", other.now)
	mate:SetAttribute("Ready_KongGun", other.now + 6)
	run(2)
	check(mine.Time.Text == "4 s" and mine.Track.Visible, `seconds left: {mine.Time.Text}`)
	useIt()
	run(0.1)
	check(#other.requests == before + 1 and notice.Visible and notice.Text.Text == "Kong Gun : prêt dans 4 s", `said, and not sent: {notice.Text.Text}`)
	mate.Character:SetAttribute("AttackStart", nil)
	mate.Character:SetAttribute("AttackName", nil)
	run(5)
	check(mine.Ready.Visible and not mine.Track.Visible and not notice.Visible, "ready again")
	mate:SetAttribute("TransformState", "Normal")
	run(1)
	mate:SetAttribute("TransformStart", other.now - 12)
	mate:SetAttribute("TransformState", "Transformed")
	run(2)
	check(not notice.Visible, "and only once")
end
print(`client_input: {passed} checks ok`)
