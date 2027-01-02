-- Requests, lock, ragdoll and basic attack of the local player, texts and layout of the gauge.
-- lune run tests/client_input
local fs = require("@lune/fs")
local luau = require("@lune/luau")
local roblox = require("@lune/roblox")
local Mock = require("./client_mock")
local Enum, Vector2, Vector3, CFrame = Mock.Enum, roblox.Vector2, roblox.Vector3, Mock.CFrame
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

answers = nil
-- With the rules of the real server, far away: the same numbers on both sides -----------------------------------------------
local serverBody = Mock.make("Model", "Moi", client.workspace)
Mock.make("Humanoid", "Humanoid", serverBody)
Mock.make("Part", "HumanoidRootPart", serverBody)
local wire = { up = 0.05, down = 0.05, jitter = 0, state = "Transformed", canAct = true, toServer = {}, toClient = {}, refused = 0, started = {} }
local serverMe = setmetatable({ Character = serverBody, UserId = 1, Name = "Moi" }, { __index = {} })
local Service
do
	local parts = {
		CombatState = { canAct = function()
			return wire.canAct
		end },
		DamageService = {},
		TransformationService = { state = function()
			return wire.state
		end },
	}
	local scope = setmetatable({
		game = { GetService = function(_, name)
			if name == "Players" then
				return { GetPlayers = function()
					return { serverMe }
				end }
			end
			return client.game:GetService(name)
		end },
		script = { Parent = { CombatState = "CombatState", DamageService = "DamageService", TransformationService = "TransformationService" } },
		require = function(what)
			return parts[what] or client.require(what)
		end,
		Enum = Mock.Enum, CFrame = CFrame, Vector3 = Vector3, OverlapParams = { new = function()
			return {}
		end },
		warn = error,
	}, { __index = getfenv and getfenv() or _G })
	local source = fs.readFile("src/ServerScriptService/Transformation/StrikeService.luau")
	Service = luau.load(source, { debugName = "StrikeService", environment = scope, injectGlobals = true })()
end
local function post(box, delay, message) -- in order, like a remote
	local last = box[#box]
	message.at = math.max(client.now + delay + math.random() * wire.jitter, if last then last.at else 0)
	table.insert(box, message)
end
local told = #client.requests
local serverSeen
local function stepWire()
	while told < #client.requests do
		told += 1
		local index, start = Input.hit()
		post(wire.toServer, wire.up, { index = index, start = start })
	end
	while wire.toServer[1] and wire.toServer[1].at <= client.now do
		local message = table.remove(wire.toServer, 1)
		if Service.request(serverMe) then
			wire.last = message
		else
			wire.refused += 1
		end
	end
	Service.step(client.now)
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

for _, case in { { 0.01, 0.01, 0 }, { 0.05, 0.05, 0.03 }, { 0.15, 0.1, 0.08 }, { 0.4, 0.4, 0.1 }, { 0.6, 0.3, 0.15 } } do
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
	check(#wire.started >= 32 and wire.refused == 0 and wrong() == 0, `{what}: {#wire.started} hits, {wire.refused} refused, {wrong()} with another number`)
	check(#log == #client.requests - sentAtFirst + 1 or #log == #client.requests - sentAtFirst, `{what}: nothing is played twice: {#log} shown`)
	for i, hit in log do
		check(hit.index == (i - 1) % 4 + 1, `{what}: the answers never disturb what is shown`)
	end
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

-- death in the middle, and another body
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
me:SetAttribute("TransformState", "Normal")
frame()
check(Input.hit() == 0, "nothing left of it once he is himself again")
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
local fingers = {}
local hud = Hud.new(me.PlayerGui, function()
	presses += 1
	return true
end, function(input)
	table.insert(fingers, input)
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
			for name, other in { jump = jump, transformation = circle(button) } do
				local own = circle(hit)
				local gap = math.sqrt((own[1] - other[1]) ^ 2 + (own[2] - other[2]) ^ 2) - own[3] - other[3]
				check(gap >= 7, `{gap} pixels between the round buttons ({name}) {what}`)
			end
			hud:Update(1 / 60, look("Ready", 528, ""))
		else
			hud:Update(1 / 60, look("Transformed", 400))
			check(not parts.button.Visible and not parts.strike.Visible, "no round button without touch")
		end
	end
end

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
	mate:SetAttribute("TransformState", "Normal")
	run(1)
	mate:SetAttribute("TransformStart", other.now - 12)
	mate:SetAttribute("TransformState", "Transformed")
	run(2)
	check(not notice.Visible, "and only once")
end
print(`client_input: {passed} checks ok`)
