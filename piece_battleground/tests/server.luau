-- Tests of the server side, with the real modules:  lune run tests/server
local roblox = require("@lune/roblox")
local process = require("@lune/process")
local Mock = require("./server_mock")

local Vector3, Enum = roblox.Vector3, roblox.Enum
local data = Mock.data
local only = process.args[1] -- part of the name of the scenarios to run; all of them without it
local done, failed = 0, 0
local random = { seed = 12345 }
function random.next() -- repeatable
	random.seed = (random.seed * 1103515245 + 12345) % 2147483648
	return random.seed / 2147483648
end

local function equal(got, expected, what)
	if got ~= expected then
		error(`{what}: {tostring(got)} instead of {tostring(expected)}`, 2)
	end
end
local function near(got, expected, margin, what)
	if math.abs(got - expected) > margin then
		error(`{what}: {got} instead of {expected} (+/- {margin})`, 2)
	end
end

local function look(position, facing)
	local right = facing:Cross(Vector3.yAxis).Unit
	return roblox.CFrame.fromMatrix(position, right, Vector3.yAxis, -facing)
end

-- A running server whose end is always checked: nothing may be left behind.
local function scenario(name, options, body)
	if only and not string.find(name, only, 1, true) then
		return
	end
	local began = os.clock()
	local ok, problem = pcall(function()
		local world = Mock.world(options)
		world.startMain()
		local base = world.connections()
		local remotes = world.replicated.Transformation.Remotes
		local Config = world.require("Config")
		local service, gauges, combat = world.require("TransformationService"), world.require("GaugeService"), world.require("CombatState")
		local saved = {} -- character -> snapshot
		local t = { world = world, service = service, gauges = gauges, combat = combat, damage = world.require("DamageService"), Config = Config }
		function t.watch(character)
			saved[character] = Mock.snapshot(character)
			return character
		end
		function t.join(playerName, position, upgraded)
			local player = world.join(playerName, position, upgraded)
			t.watch(player.Character)
			return player
		end
		function t.full(playerName, position, upgraded)
			local player = t.join(playerName, position, upgraded)
			gauges.set(player, 528)
			return player
		end
		function t.unwatch(character)
			saved[character] = nil
		end
		function t.press(player, ...)
			if select("#", ...) == 0 then
				remotes.Request.OnServerEvent:Fire(player, "Transform")
			else
				remotes.Request.OnServerEvent:Fire(player, ...)
			end
		end
		function t.state(player)
			local state = player:GetAttribute("TransformState")
			equal(service.state(player), state, "attribute and service agree")
			return state
		end
		function t.notices(player)
			local list = {}
			for _, message in data[remotes.Notice].sent or {} do
				if message.player == player then
					table.insert(list, message[1])
				end
			end
			return list
		end
		function t.click(player)
			remotes.Request.OnServerEvent:Fire(player, "Strike")
		end
		function t.impacts(player) -- what this client was told about blows
			local list = {}
			for _, message in data[remotes.Impact].sent or {} do
				if message.player == player then
					table.insert(list, { from = message[1], index = message[2], at = message[3], target = message[4] })
				end
			end
			return list
		end
		function t.attack(player, ...) -- asks for Kong Gun, or for anything else
			remotes.Request.OnServerEvent:Fire(player, "Attack", if select("#", ...) == 0 then "KongGun" else ...)
		end
		function t.bursts(player) -- what this client was told about special attacks
			local list = {}
			for _, message in data[remotes.AttackImpact].sent or {} do
				if message.player == player then
					table.insert(list, { from = message[1], id = message[2], at = message[3], way = message[4], target = message[5] })
				end
			end
			return list
		end
		function t.held(character)
			return character:GetAttribute("Immobilized") == true
		end
		function t.fallen(character)
			return character:GetAttribute("Ragdolled") == true
		end
		function t.place(character) -- the middle of the root
			return character.HumanoidRootPart.Position
		end
		function t.move(character, position) -- as the script that brings lost swimmers back does, with nobody asked
			character.HumanoidRootPart.AssemblyLinearVelocity = Vector3.zero
			character:PivotTo(roblox.CFrame.new(position))
		end
		function t.stand(character, position, facing) -- upright, still, looking this way
			character.HumanoidRootPart.AssemblyLinearVelocity = Vector3.zero
			character:PivotTo(look(position, facing or -Vector3.zAxis))
		end
		function t.fighters(places) -- { name = { position, facing } }: transformed far from each other, then put there
			local list, count = {}, 0
			for playerName in places do
				count += 1
				list[playerName] = t.full(playerName, Vector3.new(0, 3, 2000 + 500 * count))
				t.press(list[playerName])
			end
			world.run(9.05)
			for playerName, place in places do
				equal(t.state(list[playerName]), "Transformed", "ready")
				t.stand(list[playerName].Character, place[1], place[2])
			end
			return list
		end
		function t.check(character) -- exactly its first values
			local now, before = Mock.snapshot(character), saved[character]
			for i = 1, math.max(#now, #before) do
				equal(now[i], before[i], `value of {character.Name} not restored`)
			end
		end
		function t.restored() -- every living character of the scenario
			for character in saved do
				if character.Parent and character.Humanoid.Health > 0 then
					t.check(character)
				end
			end
		end
		body(t)
		world.run(3) -- the last ragdolls end
		for _, player in world.players:GetPlayers() do
			service.cancel(player)
		end
		t.restored()
		for character in saved do -- a dead body must not stay frozen either
			if character.Parent then
				equal(character.HumanoidRootPart.Anchored and not character:GetAttribute("StartsAnchored"), false, "corpse unlocked")
				equal(t.held(character) or t.fallen(character), false, "corpse without state")
			end
		end
		for _, player in world.players:GetPlayers() do
			world.leave(player)
		end
		world.run(5)
		equal(world.connections(), base, "connections left")
		for _, module in {
			"GaugeService", "CombatState", "TransformationService", "Commands", "StrikeService", "AttackService", "Blows", "ToolService", "Mannequins",
		} do
			for tableName, content in world.require(module).inner do
				equal(next(content), nil, `table {module}.{tableName} not empty`)
			end
		end
		for _, tool in world.clones do
			equal(data[tool].destroyed, true, `copy of {tool.Name} left`)
		end
		equal(#world.warnings, options.warnings or 0, `warnings ({world.warnings[1]})`)
	end)
	done += 1
	if not ok then
		failed += 1
	end
	print((if ok then "ok      " else "FAILED  ") .. name .. string.format(" (%.1f s)", os.clock() - began) .. (if ok then "" else "\n        " .. tostring(problem)))
end

scenario("full run: 9 s exactly, lock, one damage, shockwave, knockback, stand up", {}, function(t)
	local world = t.world
	local hero = t.full("Hero", Vector3.new(0, 3, 0))
	local close, far = t.join("Close", Vector3.new(5, 3, 0)), t.join("Far", Vector3.new(0, 3, -34))
	local out = t.join("Out", Vector3.new(36, 3, 0))
	local dummy = t.watch(world.dummy(Vector3.new(-20, 3, 0)))
	world.run(0.5)
	data[close.Character].walk = Vector3.new(16, 0, 0)
	local sword = Mock.new("Tool")
	sword.Parent = close.Character
	local start = world.now
	t.press(hero)
	equal(hero:GetAttribute("TransformStart"), start, "start is the server time")
	local heroAt = hero.Character.HumanoidRootPart.Position
	local freedAt, completeAt = {}, nil
	local speed = {}
	world.run(9.5, function()
		local at = world.now - start
		if at < 7.9 and at > 0.1 then
			equal(t.held(close.Character) and t.held(far.Character) and t.held(dummy), true, "enemies locked")
			equal(close.Character:FindFirstChild("Tool"), nil, "tool put away")
			equal(close.Character.HumanoidRootPart.Anchored, true, "enemy anchored")
			equal(close.Character.Humanoid.JumpPower + close.Character.Humanoid.WalkSpeed, 0, "no walk, no jump")
			if at > 4 and at < 4.02 then
				sword.Parent = close.Character -- tries to take it again
			end
		end
		for name, character in { close = close.Character, far = far.Character, dummy = dummy } do
			if not freedAt[name] and at > 1 and not t.held(character) then
				freedAt[name] = at
				speed[name] = character.HumanoidRootPart.AssemblyLinearVelocity
				equal(data[character.HumanoidRootPart].owner, "server", "the server owns the thrown body")
				equal(t.fallen(character), true, "ragdolled when released")
			end
		end
		if not completeAt and t.state(hero) == "Transformed" then
			completeAt = at
		elseif not completeAt then
			equal(hero.Character.HumanoidRootPart.Position, heroAt, "the fighter does not move")
		end
	end)
	near(completeAt, 9, 1 / 60 + 1e-6, "duration")
	-- Timeline.shock(t) = 1 - (9 - t)^1.6 from 8 s on
	for name, distance in { close = 5, far = 34, dummy = 20 } do
		near(freedAt[name], 9 - (1 - distance / 35) ^ (1 / 1.6), 2 / 60, `release of {name}`)
	end
	near(speed.close.X, 75, 1, "knockback outward")
	near(speed.close.Y, 38, 4, "knockback upward")
	near(speed.far.Z, -75, 1, "knockback outward (far)")
	equal(close.Character.HumanoidRootPart.Position.X > 15, true, "really thrown")
	equal(t.held(out.Character), false, "36 studs is too far")
	equal(out.Character.Humanoid.Health, 100, "no damage outside")
	for _, character in { close.Character, far.Character, dummy } do
		equal(character.Humanoid.Health, 95, "damage once")
	end
	equal(hero.Character.Humanoid.Health, 100, "no damage to oneself")
	equal(t.held(hero.Character), false, "the fighter is free")
	equal(t.combat.canAct(hero.Character), true, "attacks allowed")
	equal(t.combat.canAct(close.Character), false, "no attack from the ground")
	world.run(2.3)
	equal(data[close.Character.HumanoidRootPart].owner, close, "physics given back to the player")
	equal(data[dummy.HumanoidRootPart].owner, "auto", "dummy back to automatic ownership")
	local frame = close.Character.HumanoidRootPart.CFrame
	near(frame.UpVector.Y, 1, 1e-4, "stands upright")
	near(frame.LookVector.Z, -1, 1e-4, "same heading")
	near(close.Character.HumanoidRootPart.Position.Y, 3, 1e-3, "feet on the ground")
	t.restored()
end)

scenario("upgraded avatars (AnimationConstraint) and anchored dummy", {}, function(t)
	local hero = t.full("Hero", Vector3.new(0, 3, 0), true)
	local enemy = t.join("Enemy", Vector3.new(6, 3, 6), true)
	local statue = t.world.dummy(Vector3.new(-9, 3, 0), true)
	statue:SetAttribute("StartsAnchored", true)
	t.watch(statue)
	t.press(hero)
	local sockets, loose = 0, 0
	t.world.run(9.3, function()
		if t.fallen(enemy.Character) and sockets == 0 then
			for _, item in enemy.Character:GetDescendants() do
				if item:IsA("BallSocketConstraint") and item.Enabled then
					sockets += 1
				elseif item:IsA("AnimationConstraint") and not item.Enabled then
					loose += 1
				end
			end
		end
	end)
	equal(sockets, 13, "one active socket per loose joint")
	equal(loose, 13, "15 joints, root and neck stay stiff")
	equal(statue.HumanoidRootPart.Anchored, false, "the statue flies too")
	t.world.run(2.5)
	equal(statue.HumanoidRootPart.Anchored, true, "and is anchored again")
	t.restored()
end)

scenario("enemy walking in, leaving blocked, protected, dead, team mate", {}, function(t)
	local world = t.world
	local red = Mock.new("Team")
	local hero = t.full("Hero", Vector3.new(0, 3, 0))
	local mate, rival = t.join("Mate", Vector3.new(4, 3, 0)), t.join("Rival", Vector3.new(-4, 3, 0))
	local neutral = t.join("Neutral", Vector3.new(0, 3, 4))
	hero.Team, hero.Neutral, mate.Team, mate.Neutral = red, false, red, false
	rival.Team, rival.Neutral = Mock.new("Team"), false
	neutral.Team = nil
	local walker = t.join("Walker", Vector3.new(60, 3, 0))
	data[walker.Character].walk = Vector3.new(-16, 0, 0) -- reaches 35 studs after 1.56 s
	local safe = t.join("Safe", Vector3.new(0, 3, 9))
	local shield = Mock.new("ForceField")
	shield.Parent = safe.Character
	local dead = t.join("Dead", Vector3.new(0, 3, 12))
	dead.Character.Humanoid.Health = 0
	local merchant = Mock.character("Merchant", Vector3.new(3, 3, 3))
	merchant.Parent = world.workspace
	t.watch(merchant)
	local start = world.now
	t.press(hero)
	local caughtAt, safeAt
	world.run(8, function()
		local at = world.now - start
		if not caughtAt and t.held(walker.Character) then
			caughtAt = at
		end
		if at > 3 and shield.Parent then
			equal(t.held(safe.Character), false, "spawn protection respected")
			equal(safe.Character.Humanoid.Health, 100, "no damage under protection")
			shield:Destroy()
		end
		if not safeAt and t.held(safe.Character) then
			safeAt = at
		end
		if at > 0.1 then
			equal(t.held(mate.Character) or t.held(merchant) or t.held(dead.Character), false, "mate, merchant and dead left alone")
			equal(t.held(rival.Character) and t.held(neutral.Character), true, "other team and no team are caught")
		end
	end)
	near(caughtAt, 1.5625 + 0.1, 0.13, "walker caught at the next scan")
	near(safeAt, 3.1, 0.14, "caught once the protection is gone")
	equal(mate.Character.Humanoid.Health, 100, "team mate unhurt")
	equal(walker.Character.Humanoid.Health, 95, "walker hurt once")
	world.run(4)
	t.restored()
end)

scenario("240 interruptions at random times, seven causes", {}, function(t)
	local world = t.world
	local enemies = {}
	for i = 1, 3 do
		enemies[i] = t.join("Enemy" .. i, Vector3.new(8 * i, 3, i), i == 2)
	end
	local dummy = t.watch(world.dummy(Vector3.new(0, 3, 15)))
	local heroCount = 0
	for round = 1, 240 do
		heroCount += 1
		for i, enemy in enemies do
			enemy.Character:PivotTo(roblox.CFrame.new(8 * i, 3, i))
			enemy.Character.Humanoid.Health = 100
		end
		dummy.Humanoid.Health = 100
		dummy:PivotTo(roblox.CFrame.new(0, 3, 15))
		local hero = t.full("Hero" .. heroCount, Vector3.new(0, 3, 0), round % 2 == 0)
		t.press(hero)
		equal(t.state(hero), "Transforming", "started")
		local at = random.next() * 9.6
		world.run(at)
		local cause = round % 7
		local character = hero.Character
		local knocked = 0
		for _, enemy in enemies do
			knocked += if t.fallen(enemy.Character) then 1 else 0
		end
		if cause == 0 then
			t.service.cancel(hero, "Interrompu.")
		elseif cause == 1 then
			character.Humanoid.Health = 0 -- death or reset
		elseif cause == 2 then
			world.leave(hero)
		elseif cause == 3 then
			world.spawn(hero, Vector3.new(90, 3, 0)) -- respawn without dying
		elseif cause == 4 then
			character:Destroy() -- thrown into the void
		elseif cause == 5 then
			character.HumanoidRootPart:Destroy()
		else
			hero.Character = nil -- removed without any event; the body no longer belongs to him
			t.unwatch(character)
		end
		world.step(1 / 60)
		for _, enemy in enemies do
			equal(t.held(enemy.Character), false, `cause {cause} at {at}: enemy free at once`)
			if at < 8 then
				equal(t.fallen(enemy.Character), false, "no knockback when interrupted")
			end
			knocked -= if t.fallen(enemy.Character) then 1 else 0
		end
		equal(knocked, 0, "nobody else thrown by the interruption")
		if cause ~= 2 then
			equal(t.state(hero), "Normal", `cause {cause}: back to normal`)
			equal(hero:GetAttribute("TransformStart"), nil, "start removed")
			near(t.gauges.get(hero), 528 - 60 * 1.6, 1e-6, "the gauge pays the minimum, and only that")
			if cause ~= 5 and character.Parent and character.Humanoid.Health > 0 then
				equal(character.HumanoidRootPart.Anchored, false, "fighter free")
			end
			if hero.Character and not hero.Character:FindFirstChild("HumanoidRootPart") then
				world.spawn(hero, Vector3.new(90, 3, 0))
			end
			world.leave(hero)
		end
		if character.Parent then
			character:Destroy()
		end
		if at > 8 then
			world.run(2.4)
		end
		t.restored()
	end
end)

-- Timeline.shock(t) = 1 - (9 - t)^1.6: when the wave passes somebody at this distance.
local function waveAt(distance)
	return 9 - (1 - distance / 35) ^ (1 / 1.6)
end

scenario("two overlapping transformations: each shockwave throws, the enemy never walks away in between", {}, function(t)
	local world = t.world
	local one, two = t.full("One", Vector3.new(0, 3, 0)), t.full("Two", Vector3.new(60, 3, 0))
	local between = t.join("Between", Vector3.new(30, 3, 0)).Character
	local start = world.now
	t.press(one)
	world.run(6)
	t.press(two)
	equal(between.Humanoid.Health, 95, "first aura")
	world.run(0.1)
	equal(between.Humanoid.Health, 90, "second aura hurts once as well")
	local free, longestFree, thrownAt, heldAgain = 0, 0, nil, nil
	world.run(8.85, function() -- until the second one is over, 15 s after the start
		local at = world.now - start
		if t.fallen(between) and not thrownAt then
			thrownAt = at
			equal(between.HumanoidRootPart.AssemblyLinearVelocity.X > 0, true, "away from the first")
		end
		if thrownAt and not heldAgain and t.held(between) then
			heldAgain = at
		end
		free = if t.combat.canAct(between) then free + 1 / 60 else 0
		longestFree = math.max(longestFree, free)
	end)
	near(thrownAt, waveAt(30), 2 / 60, "the first shockwave throws him although the second aura holds him")
	near(heldAgain, thrownAt + 2.2, 0.25, "the second one takes him again as soon as he stands")
	equal(longestFree <= 0.25, true, `free for {longestFree} s in the middle of the second transformation`)
	world.run(0.1)
	equal(t.state(two), "Transformed", "second one done")
	equal(t.fallen(between), true, "thrown by the second shockwave too")
	equal(between.Humanoid.Health, 90, "hurt once by each, no more")
	world.run(2.5)
	equal(t.combat.canAct(between), true, "and free afterwards")
end)

scenario("overlap, each order of release, and cancellation of one holder", {}, function(t)
	local world = t.world
	local one, two = t.full("One", Vector3.new(0, 3, 0)), t.full("Two", Vector3.new(40, 3, 0))
	local between = t.join("Between", Vector3.new(20, 3, 0))
	t.press(one)
	world.run(0.5)
	t.press(two)
	world.run(3)
	t.service.cancel(one)
	equal(t.held(between.Character), true, "the other token still holds")
	t.service.cancel(two)
	equal(t.held(between.Character), false, "last token gone")
	t.restored()
	t.gauges.set(one, 528)
	t.gauges.set(two, 528)
	world.run(0.5)
	local start = world.now
	t.press(one)
	world.run(0.5)
	t.press(two)
	local thrown, upAt, lastSpeed = {}, nil, 0
	world.run(12, function()
		local speed = between.Character.HumanoidRootPart.AssemblyLinearVelocity.Y
		if speed > lastSpeed + 10 then
			table.insert(thrown, world.now - start)
		end
		lastSpeed = speed
		if #thrown > 0 and not upAt and not t.fallen(between.Character) then
			upAt = world.now - start
		end
	end)
	near(thrown[1], waveAt(20), 2 / 60, "thrown by the first wave")
	equal(#thrown, 2, "and by the second one while he is still flying")
	near(upAt, thrown[2] + 2.2, 3 / 60, "which keeps him down longer")
	equal(between.Character.Humanoid.Health, 80, "two auras, twice")
end)

scenario("two fighters transform next to each other", {}, function(t)
	local world = t.world
	local one, two = t.full("One", Vector3.new(0, 3, 0)), t.full("Two", Vector3.new(10, 3, 0))
	t.press(one)
	t.press(two) -- same frame: not caught yet
	equal(t.state(two), "Transforming", "both start")
	world.run(9.1)
	equal(t.state(one), "Transformed", "one")
	equal(t.state(two), "Transformed", "two")
	equal(one.Character.Humanoid.Health + two.Character.Humanoid.Health, 190, "each hurts the other once")
	world.run(3)
	t.restored()
	t.press(one) -- ends early
	equal(t.state(one), "Normal", "toggle ends the transformation")
	t.gauges.set(one, 528)
	world.run(0.3)
	t.press(one)
	world.run(1)
	equal(t.held(two.Character), true, "a transformed enemy is caught as well")
	world.run(0.3)
	t.press(two)
	equal(t.state(two), "Normal", "he may still end his own transformation")
	equal(t.held(two.Character), true, "but stays locked")
	t.gauges.set(two, 528)
	world.run(0.3)
	t.press(two)
	equal(t.state(two), "Normal", "no start while immobilized")
	equal(string.find(t.notices(two)[#t.notices(two)], "immobilisé") ~= nil, true, "told why")
end)

scenario("gauge: 330 s from full to empty, attribute every 0.2 s, automatic end", {}, function(t)
	local world = t.world
	local hero = t.full("Hero", Vector3.new(0, 3, 0))
	t.press(hero)
	world.run(8.9)
	equal(t.gauges.get(hero), 528, "no drain during the 9 s")
	world.run(0.2)
	local start = hero:GetAttribute("TransformStart")
	local writes, lowest, endAt = data[hero].writes, math.huge, nil
	world.run(330.5, function()
		lowest = math.min(lowest, t.gauges.get(hero), hero:GetAttribute("TransformGauge"))
		if not endAt and t.state(hero) == "Normal" then
			endAt = world.now - start
		end
	end)
	near(endAt, 339, 2 / 60, "9 s + 330 s")
	equal(lowest, 0, "never negative")
	equal(hero:GetAttribute("TransformGauge"), 0, "clients see the empty gauge")
	equal(data[hero].writes - writes <= 330.5 / 0.2 + 4, true, "not more than five updates per second")
	t.press(hero)
	equal(t.state(hero), "Normal", "empty: refused")
	equal(string.find(t.notices(hero)[#t.notices(hero)], "0 %%") ~= nil, true, "told why")
	t.gauges.set(hero, 527.9)
	world.run(0.3)
	t.press(hero)
	equal(t.state(hero), "Normal", "almost full: refused")
	equal(string.find(t.notices(hero)[#t.notices(hero)], "99 %%") ~= nil, true, "99 %")
	t.gauges.add(hero, 1000)
	equal(t.gauges.get(hero), 528, "never above the maximum")
end)

scenario("regeneration rules", {}, function(t)
	local world = t.world
	local a, b = t.join("A", Vector3.new(0, 3, 0)), t.join("B", Vector3.new(8, 3, 0))
	local dummy = t.watch(world.dummy(Vector3.new(0, 3, 8)))
	local one = 528 * 0.002
	local function hit(attacker, target, amount, extra)
		world.run(0.3)
		local info = { attacker = attacker, target = target, amount = amount, kind = "Test" }
		for key, value in extra or {} do
			info[key] = value
		end
		return t.damage.deal(info)
	end
	local function expect(ga, gb, what)
		near(t.gauges.get(a), ga * one, 1e-9, what .. " (attacker)")
		near(t.gauges.get(b), gb * one, 1e-9, what .. " (victim)")
	end
	equal(hit(a, b.Character, 3), true, "plain hit")
	expect(1, 1, "each side gains once")
	equal(t.damage.deal({ attacker = a, target = b.Character, amount = 3, kind = "Test" }), true, "second hit at once still hurts")
	expect(1, 1, "pair cooldown")
	equal(b.Character.Humanoid.Health, 94, "both hits counted")
	hit(a, b.Character, 1, { givesGauge = false })
	expect(1, 1, "damage over time")
	equal(hit(a, a.Character, 5), false, "self damage refused")
	equal(hit(a, b.Character, 0), false, "zero")
	equal(hit(a, b.Character, -5), false, "negative")
	equal(hit(a, b.Character, 0 / 0), false, "NaN")
	equal(hit(a, b.Character, math.huge), false, "infinite")
	expect(1, 1, "nothing from empty hits")
	local shield = Mock.new("ForceField")
	shield.Parent = b.Character
	equal(hit(a, b.Character, 5), false, "blocked by the spawn protection")
	shield:Destroy()
	equal(hit(nil, b.Character, 5), true, "the map may hurt")
	expect(1, 1, "without author nobody gains")
	hit(a, dummy, 5)
	expect(2, 1, "a dummy gives to the attacker")
	world.walls[1] = { x = 4 }
	equal(hit(a, b.Character, 5, { from = a.Character.HumanoidRootPart.Position }), false, "wall")
	equal(t.damage.clearLine(Vector3.new(0, 3, 0), Vector3.new(0, 3, 8)), true, "clear line")
	equal(t.damage.clearLine(Vector3.new(0, 3, 0), Vector3.new(8, 3, 0)), false, "blocked line")
	world.walls[1] = nil
	equal(hit(a, b.Character, 5, { from = a.Character.HumanoidRootPart.Position }), true, "no wall")
	expect(3, 2, "after the wall")
	local team = Mock.new("Team")
	a.Team, a.Neutral, b.Team, b.Neutral = team, false, team, false
	equal(hit(a, b.Character, 5), false, "team mate")
	expect(3, 2, "team damage")
	a.Team, a.Neutral, b.Team, b.Neutral = nil, true, nil, true
	t.gauges.set(a, 528)
	t.press(a)
	t.gauges.set(a, 400)
	hit(b, a.Character, 1)
	near(t.gauges.get(a), 400, 1e-9, "frozen during the transformation")
	world.run(9)
	t.gauges.set(a, 400)
	t.damage.deal({ attacker = b, target = a.Character, amount = 1, kind = "Test" })
	near(t.gauges.get(a), 400 + one, 1e-9, "counts once transformed")
	equal(hit(a, dummy, 1000), true, "kill")
	equal(hit(a, dummy, 10), false, "dead target")
end)

scenario("refusals: dead, ragdolled, no character; dying ends it; gauge kept", {}, function(t)
	local world = t.world
	local hero = t.full("Hero", Vector3.new(0, 3, 0))
	t.combat.ragdoll(hero.Character, 1, Vector3.new(0, 20, 50))
	t.press(hero)
	equal(t.state(hero), "Normal", "on the ground")
	world.run(1.2)
	t.press(hero)
	equal(t.state(hero), "Transforming", "up again")
	equal(t.combat.ragdoll(hero.Character, 1, Vector3.new(50, 0, 0)), false, "cannot be thrown meanwhile")
	world.run(0.3)
	t.press(hero)
	equal(t.notices(hero)[#t.notices(hero)], "Transformation déjà en cours.", "already")
	world.run(20)
	near(t.gauges.get(hero), 528 - 11.3 * 1.6, 0.1, "11.3 s used")
	hero.Character.Humanoid.Health = 0
	world.run(0.1)
	equal(t.state(hero), "Normal", "death ends it")
	local left = 528 - 60 * 1.6
	near(t.gauges.get(hero), left, 1e-6, "the rest of the minimum is paid, the gauge survives the death")
	world.run(0.3)
	t.press(hero)
	equal(t.notices(hero)[#t.notices(hero)], "Impossible : tu es K.O.", "dead")
	hero.Character = nil
	world.run(0.3)
	t.press(hero)
	equal(t.notices(hero)[#t.notices(hero)], "Ton personnage n'est pas prêt.", "no character")
	t.watch(world.spawn(hero, Vector3.new(0, 3, 0)))
	near(t.gauges.get(hero), left, 1e-6, "and after the respawn")
	t.gauges.set(hero, 528)
	world.run(0.3)
	t.press(hero)
	world.run(9 + 100)
	t.press(hero)
	equal(t.state(hero), "Normal", "ended by himself")
	near(t.gauges.get(hero), 528 - 100 * 1.6, 0.1, "nothing more to pay after the minimum")
end)

scenario("no free aura: interrupted just before the end, or ended just after it", {}, function(t)
	local world = t.world
	local hero, foe = t.full("Hero", Vector3.new(0, 3, 0)), t.join("Foe", Vector3.new(10, 3, 0))
	local locked = 0
	for _ = 1, 5 do -- he resets his character at 7.9 s, comes back 5 s later and asks again
		world.run(0.3)
		t.press(hero)
		world.run(7.9, function()
			locked += if t.held(foe.Character) then 1 / 60 else 0
		end)
		hero.Character.Humanoid.Health = 0
		world.run(5)
		t.watch(world.spawn(hero, Vector3.new(0, 3, 0)))
	end
	equal(locked < 8, true, `one aura, not five: locked for {locked} s`)
	t.gauges.set(hero, 528)
	world.run(0.3)
	t.press(hero)
	world.run(9.1)
	t.press(hero)
	for _ = 1, 40 do -- ten seconds of hits at the highest rate that counts
		t.damage.deal({ attacker = hero, target = foe.Character, amount = 1, kind = "Test" })
		world.run(0.26)
	end
	t.press(hero)
	equal(t.state(hero), "Normal", "cannot start again after a few hits")
end)

scenario("remote spam and wrong arguments", {}, function(t)
	local world = t.world
	local hero, other = t.full("Hero", Vector3.new(0, 3, 0)), t.join("Other", Vector3.new(90, 3, 0))
	for _, junk in { 12, true, {}, "transform", "", Vector3.zero, string.rep("x", 100000) } do
		t.press(hero, junk)
		world.run(0.3)
	end
	t.press(hero, nil)
	equal(t.state(hero), "Normal", "junk ignored")
	equal(#t.notices(hero), 0, "junk not even answered")
	world.run(0.3)
	for _ = 1, 200 do -- 100 calls per frame, for two frames
		t.press(hero)
	end
	equal(t.state(hero), "Transforming", "the first one counts")
	world.step(1 / 60)
	for _ = 1, 200 do
		t.press(hero)
		t.press(other)
	end
	equal(#t.notices(hero), 0, "no flood of answers")
	equal(#t.notices(other), 1, "the limit is per player")
	world.run(10, function()
		t.press(hero)
	end)
	equal(#t.notices(hero) <= 10 / 0.25 + 1, true, "at most four calls per second get through")
	local ghost = Mock.new("Player")
	t.press(ghost)
	equal(t.service.state(ghost), "Normal", "a player already gone is ignored")
end)

scenario("chaos: 6 players and 2 dummies, 5 minutes of random events", {}, function(t)
	local world = t.world
	local crowd, names = {}, 0
	local function place()
		return Vector3.new(random.next() * 90, 3, random.next() * 90)
	end
	local function newcomer()
		names += 1
		return t.full("P" .. names, place(), names % 2 == 0)
	end
	for i = 1, 6 do
		crowd[i] = newcomer()
	end
	for _ = 1, 2 do
		local dummy = t.watch(world.dummy(place()))
		dummy.Humanoid.MaxHealth, dummy.Humanoid.Health = 1e6, 1e6
		t.watch(dummy)
	end
	local locks = t.combat.inner.locks
	local heldAt, transformed, thrown = {}, 0, 0
	for tick = 1, 300 * 60 do
		if random.next() < 0.05 then
			local i = math.floor(random.next() * 6) + 1
			local player, dice = crowd[i], random.next()
			local character = player.Character
			if dice < 0.55 then
				t.gauges.set(player, 528)
				t.press(player)
			elseif dice < 0.65 then
				data[character].walk = (place() - character.HumanoidRootPart.Position).Unit * 16
			elseif dice < 0.72 then
				character.Humanoid.Health = 0
			elseif dice < 0.8 then
				t.unwatch(character)
				t.watch(world.spawn(player, place(), random.next() < 0.5))
			elseif dice < 0.84 then
				t.unwatch(character)
				world.leave(player)
				crowd[i] = newcomer()
			elseif dice < 0.9 then
				t.service.cancel(player)
			elseif dice < 0.95 then
				character:PivotTo(roblox.CFrame.new(place()))
			else
				t.combat.ragdoll(character, random.next() * 3, Vector3.new(40, 20, 0))
			end
		end
		world.step(1 / 60)
		for _, model in world.workspace:GetChildren() do
			local held, fallen = t.held(model), t.fallen(model)
			equal(held and fallen, false, "never locked and thrown at once")
			equal(model.HumanoidRootPart.Anchored, held, "anchored exactly while locked")
			if held then
				heldAt[model] = heldAt[model] or t.place(model)
				equal((t.place(model) - heldAt[model]).Magnitude < 1, true, "a locked character stays where it is")
				for token in locks[model].tokens do -- the sessions are the tokens: nobody is held by one that is over
					equal(t.service.inner.sessions[token.player], token, "held by a living session")
					equal(token.state, "Transforming", "and only during its 9 s")
				end
			else
				heldAt[model] = nil
			end
			if model.Humanoid.Health <= 0 then
				equal(held or fallen, false, "the dead are let go")
			elseif tick % 30 == 0 and not held and not fallen then
				t.check(model)
			end
			thrown += if fallen then 1 else 0
		end
		for _, player in crowd do
			transformed += if player:GetAttribute("TransformState") == "Transformed" then 1 else 0
		end
	end
	equal(transformed > 1000 and thrown > 1000, true, "the chaos really did something")
end)

scenario("script error in the middle: one session ends, the others go on", { warnings = 1 }, function(t)
	local world = t.world
	local one, two = t.full("One", Vector3.new(0, 3, 0)), t.full("Two", Vector3.new(300, 3, 0))
	local enemy = t.join("Enemy", Vector3.new(5, 3, 0))
	t.press(one)
	t.press(two)
	world.run(2)
	local deal = t.damage.deal
	t.damage.deal = function()
		error("broken on purpose")
	end
	local late = t.join("Late", Vector3.new(-5, 3, 0))
	world.run(0.5)
	t.damage.deal = deal
	equal(t.state(one), "Normal", "closed by the error")
	equal(t.held(enemy.Character) or t.held(late.Character), false, "nobody trapped")
	equal(t.state(two), "Transforming", "the other continues")
	world.run(7)
	equal(t.state(two), "Transformed", "and finishes")
end)

scenario("watchdog: a forgotten lock opens by itself", {}, function(t)
	local world = t.world
	local a = t.join("A", Vector3.new(0, 3, 0))
	t.combat.immobilize(a.Character, "lost", t.Config.Aura.MaxLock)
	world.run(9.9)
	equal(t.held(a.Character), true, "held")
	world.run(0.2)
	equal(t.held(a.Character), false, "free")
	t.restored()
	t.combat.immobilize(a.Character, "short", 1)
	t.combat.immobilize(a.Character, "long", 2)
	world.run(1.1)
	equal(t.held(a.Character), true, "the longer one")
	world.run(1)
	equal(t.held(a.Character), false, "both gone")
	t.combat.ragdoll(a.Character, 5)
	t.combat.immobilize(a.Character, "x", 1)
	equal(t.fallen(a.Character), false, "a lock ends the ragdoll first")
	t.combat.release(a.Character, "unknown")
	equal(t.held(a.Character), true, "an unknown token opens nothing")
	t.combat.release(a.Character, "x")
	t.restored()
end)

scenario("the body of a thrown enemy: limbs collide, root does not", {}, function(t)
	local world = t.world
	for _, isUpgraded in { false, true } do
		local character = t.join("Foe" .. tostring(isUpgraded), Vector3.new(0, 3, 0), isUpgraded).Character
		local box = Mock.new("Part") -- added by the avatar settings when they ask for a single collider
		box.Name, box.CanCollide, box.Parent = "CollisionPart", true, character
		t.watch(character)
		t.combat.ragdoll(character, 2, Vector3.new(75, 38, 0))
		world.run(0.1) -- meanwhile the humanoid enters PlatformStanding and writes its own collisions
		for _, part in character:GetChildren() do
			if part:IsA("BasePart") then
				equal(part.CanCollide, part.Name ~= "HumanoidRootPart" and part ~= box, `{part.Name} collides`)
			end
		end
		local apart = {} -- what may never touch the root, which fills the torso
		for _, item in character:GetDescendants() do
			if item:IsA("NoCollisionConstraint") and item.Part0.Name == "HumanoidRootPart" then
				apart[item.Part1.Name] = true
			end
		end
		for _, part in character:GetChildren() do
			if part:IsA("BasePart") and part.Name ~= "HumanoidRootPart" and part ~= box then
				equal(apart[part.Name], true, `the root and {part.Name} ignore each other`)
			end
		end
		world.run(2.1)
		equal(t.fallen(character), false, "up again")
		t.restored()
	end
end)

scenario("SeaReturn moves a locked enemy, then the fighter", {}, function(t)
	local world = t.world
	local hero, foe = t.full("Hero", Vector3.new(0, 3, 0)), t.join("Foe", Vector3.new(10, 3, 0))
	local atSpawn = t.join("AtSpawn", Vector3.new(400, 3, 0))
	t.press(hero)
	world.run(5)
	t.move(foe.Character, Vector3.new(402, 7, 0))
	world.run(1)
	near((t.place(foe.Character) - Vector3.new(10, 3, 0)).Magnitude, 0, 1e-3, "the enemy is put back")
	world.run(0.4, function() -- again and again, so that the search for enemies falls in between
		t.move(hero.Character, Vector3.new(402, 7, 0))
	end)
	world.run(0.6)
	near((t.place(hero.Character) - Vector3.new(0, 3, 0)).Magnitude, 0, 1e-3, "the fighter as well")
	equal(t.held(atSpawn.Character), false, "nobody caught at the spawn")
	equal(atSpawn.Character.Humanoid.Health, 100, "nor hurt")
	world.run(2.1)
	equal(t.fallen(foe.Character), true, "the shockwave still throws him")
	world.run(3)
	t.move(foe.Character, Vector3.new(402, 3, 0))
	world.run(1)
	equal(t.place(foe.Character).X, 402, "free, he can be moved again")
end)

scenario("enemies who come into the circle during the last second", {}, function(t)
	local world = t.world
	local hero, foe = t.full("Hero", Vector3.new(0, 3, 0)), t.join("Foe", Vector3.new(37, 3, 0))
	local late, last = t.join("Late", Vector3.new(0, 3, 50)), t.join("Last", Vector3.new(0, 3, -50))
	local inside = t.join("Inside", Vector3.new(-50, 3, 0))
	t.press(hero)
	world.run(8.02)
	data[foe.Character].walk = Vector3.new(-16, 0, 0)
	world.run(0.45)
	equal(t.held(foe.Character), true, "held at the edge until the shockwave arrives")
	t.move(inside.Character, Vector3.new(-5, 3, 0))
	world.run(0.25)
	equal(t.fallen(inside.Character), true, "thrown at once: the shockwave is already past him")
	t.combat.ragdoll(late.Character, 3) -- already on the ground because of something else
	t.move(late.Character, Vector3.new(0, 3, 12))
	world.run(0.25)
	t.move(last.Character, Vector3.new(0, 3, -12)) -- at the very end
	world.run(0.1)
	data[foe.Character].walk = nil
	for _, player in { foe, inside, late, last } do
		equal(player.Character.Humanoid.Health, 95, `{player.Name} is hurt once`)
		equal(t.fallen(player.Character), true, `{player.Name} is thrown`)
		equal(player.Character.HumanoidRootPart.AssemblyLinearVelocity.Magnitude > 40, true, `{player.Name} flies`)
	end
	equal(t.state(hero), "Transformed", "done")
	world.run(4)
	for _, player in { foe, inside, late, last } do
		equal(player.Character.Humanoid.Health, 95, `{player.Name} is not hurt again`)
	end
end)

scenario("a body whose position is not a number", {}, function(t)
	local world = t.world
	local cheater, hero = t.full("Cheater", Vector3.new(0, 3, 0)), t.full("Hero", Vector3.new(500, 3, 0))
	local foe = t.join("Foe", Vector3.new(510, 3, 0))
	local nan = 0 / 0
	t.unwatch(cheater.Character)
	cheater.Character.HumanoidRootPart.CFrame = roblox.CFrame.new(nan, nan, nan)
	t.press(cheater)
	equal(t.state(cheater), "Normal", "cannot start")
	t.press(hero)
	world.run(9.1)
	equal(cheater.Character.Humanoid.Health, 100, "nor be caught from everywhere")
	equal(foe.Character.Humanoid.Health, 95, "the others are")
	equal(t.combat.ragdoll(cheater.Character, 1, Vector3.one), false, "nor thrown")
end)

scenario("where one may start: jump, edge, cliff, sea", {}, function(t)
	local world = t.world
	local function try(name, position, floors, water)
		world.floors, world.water = floors or {}, water
		local player = t.full(name, position)
		t.press(player)
		local y, state, notices = t.place(player.Character).Y, t.state(player), t.notices(player)
		t.service.cancel(player)
		world.leave(player)
		return y, state, notices[#notices]
	end
	local y, state, notice = try("Falling", Vector3.new(0, 25, 0))
	equal(state, "Normal", "too high above the ground")
	equal(notice, "Impossible en plein vol : pose-toi d'abord.", "told why")
	equal(y, 25, "left alone")
	y, state = try("Roof", Vector3.new(0, 25, 0), { { from = -5, to = 5, y = 22 } })
	equal(state, "Transforming", "on a roof")
	equal(y, 25, "stays there")
	y, state = try("Edge", Vector3.new(5.8, 13, 0), { { from = -5, to = 5, y = 10 } })
	equal(state, "Transforming", "on the edge of a low roof")
	equal(y, 13, "not sent to the ground beside it")
	y, state = try("Fence", Vector3.new(0, 3, 0), { { from = 0.5, to = 0.8, y = 2.9 } })
	equal(y, 3, "beside a low fence: not lifted on top of it")
	y, state = try("Stairs", Vector3.new(0, 7, 0), { { from = 0.5, to = 5, y = 1 } })
	equal(y, 3, "one step beside him is not an edge")
	y, state = try("HighEdge", Vector3.new(5.8, 47, 0), { { from = -5, to = 5, y = 44 } })
	equal(state, "Transforming", "on the edge of a cliff")
	y, state = try("Diver", Vector3.new(0, 15, 0), nil, 8)
	equal(state, "Normal", "in the air just above the sea, although the bottom is near")
	y, state = try("Swimmer", Vector3.new(0, 9, 0), nil, 8)
	equal(state, "Transforming", "swimming")
	equal(y, 9, "at the surface")
	y, state = try("UnderPier", Vector3.new(0, 9, 0), { { from = -5, to = 5, y = 14 } }, 8)
	equal(state, "Transforming", "swimming under a pier")
	equal(y, 9, "not sent to the bottom")
	y, state = try("Pier", Vector3.new(0, 19, 0), { { from = -5, to = 5, y = 14 } }, 8)
	equal(state, "Transforming", "jumping on a pier")
	equal(y, 17, "put back on it, above the sea")
	world.floors, world.water = {}, nil
end)

scenario("start in the middle of a jump, long server freeze", {}, function(t)
	local world = t.world
	local hero, enemy = t.full("Hero", Vector3.new(0, 9, 0)), t.join("Enemy", Vector3.new(20, 3, 0))
	t.press(hero)
	near(hero.Character.HumanoidRootPart.Position.Y, 3, 1e-4, "put on the ground")
	world.run(0.1)
	t.move(hero.Character, Vector3.new(3, 9, 0)) -- a last message of his client, which did not know yet
	world.run(6.9)
	near((t.place(hero.Character) - Vector3.new(0, 3, 0)).Magnitude, 0, 1e-3, "and stays there")
	world.step(4) -- the server hangs for 4 s
	equal(t.state(hero), "Transformed", "complete")
	equal(t.held(enemy.Character), false, "enemy free")
	near(t.gauges.get(hero), 528 - 2 * 1.6, 1e-6, "drain counted from the 9th second")
	world.water = 11
	local swimmer = t.full("Swimmer", Vector3.new(200, 10, 0))
	t.press(swimmer)
	equal(swimmer.Character.HumanoidRootPart.Position.Y, 10, "a swimmer is not sent to the bottom")
end)

scenario("commands: owner", { creatorId = 101 }, function(t)
	local world = t.world
	local owner, guest = t.join("Owner", Vector3.new(0, 3, 0)), t.join("Guest", Vector3.new(90, 3, 0))
	guest.Chatted:Fire("!trans")
	equal(t.gauges.get(guest), 0, "guest refused")
	owner.Chatted:Fire("hello !trans")
	equal(t.gauges.get(owner), 0, "only the exact text")
	owner.Chatted:Fire("!dummy")
	equal(#world.workspace:GetChildren(), 2, "no dummy outside Studio")
	owner.Chatted:Fire("  !TRANS ")
	equal(t.gauges.get(owner), 528, "filled")
	world.run(0.3)
	equal(owner:GetAttribute("TransformGauge"), 528, "and sent")
end)

scenario("commands: group", { creatorId = 5, creatorType = Enum.CreatorType.Group }, function(t)
	local guest, owner = t.join("Guest", Vector3.new(0, 3, 0)), t.join("Owner", Vector3.new(0, 3, 50))
	owner.UserId = 77
	guest.Chatted:Fire("!trans")
	owner.Chatted:Fire("!trans")
	equal(t.gauges.get(guest), 0, "member refused")
	equal(t.gauges.get(owner), 528, "owner of the group")
end)

scenario("commands: dummies in Studio", { studio = true }, function(t)
	local world = t.world
	local me = t.join("Me", Vector3.new(0, 3, 0))
	for i = 1, 7 do
		world.run(1.1)
		if i == 2 then
			world.walls[1] = { x = 1000 }
		end
		me.Chatted:Fire("!dummy")
	end
	local dummies = {}
	for _, model in world.workspace:GetChildren() do
		if model.Name == "Mannequin" then
			table.insert(dummies, t.watch(model))
		end
	end
	equal(#dummies, 5, "five at most")
	equal(#t.notices(me), 2, "told twice")
	near((dummies[1].HumanoidRootPart.Position - Vector3.new(0, 3, -12)).Magnitude, 0, 0.01, "12 studs in front, on the ground")
	near(dummies[1].HumanoidRootPart.CFrame.LookVector.Z, 1, 1e-4, "facing the speaker")
	me.Chatted:Fire("!trans")
	world.run(1.1)
	me.Chatted:Fire("!trans")
	t.press(me)
	world.run(1)
	equal(t.held(dummies[1]), true, "a dummy is a target")
	world.run(9)
	equal(dummies[1].Humanoid.Health, 95, "and gets hurt")
	for _, model in dummies do
		t.damage.deal({ attacker = me, target = model, amount = 500, kind = "Test" })
	end
	world.run(5)
	equal(#world.workspace:GetChildren(), 1, "dead dummies are removed and do not come back")
	me.Chatted:Fire("!dummy")
	equal(#world.workspace:GetChildren(), 2, "room for a new one")
	for _, model in world.workspace:GetChildren() do
		if model.Name == "Mannequin" then
			model.Humanoid.Health = 0
		end
	end
	world.run(5)
end)

-- Mannequins with endless health ------------------------------------------------------------------------------------------------

local function spawnPoint(t, position, facing) -- position: of the ground under it
	local point = Mock.new("SpawnLocation")
	point.CFrame = look(position + Vector3.new(0, 0.5, 0), facing or -Vector3.zAxis)
	point.Parent = t.world.workspace
	return point
end
local function mannequins(t)
	local list = {}
	for _, model in t.world.workspace:GetChildren() do
		if model.Name == "Mannequin" then
			table.insert(list, model)
		end
	end
	return list
end

scenario("mannequin: one where the players are, in front of the spawn point, gone with them", {}, function(t)
	local world = t.world
	local points = { spawnPoint(t, Vector3.zero), spawnPoint(t, Vector3.new(2000, 0, 0)), spawnPoint(t, Vector3.new(4000, 0, 0)) }
	world.run(1.5)
	equal(#mannequins(t), 0, "nobody, none")
	local me, other = t.join("Me", Vector3.new(0, 3, 0)), t.join("Other", Vector3.new(2100, 3, 0))
	world.run(1.1)
	local list = mannequins(t)
	equal(#list, 2, "one for each place where somebody is")
	local first = if t.place(list[1]).X < 1000 then list[1] else list[2]
	near((t.place(first) - Vector3.new(0, 3, -22)).Magnitude, 0, 0.01, "22 studs ahead, on the ground")
	near(first.HumanoidRootPart.CFrame.LookVector.Z, 1, 1e-4, "facing the spawn point")
	equal(first.Panneau.Nom.Text, "Mannequin : vie infinie", "its name")
	t.move(other.Character, Vector3.new(4010, 3, 0))
	world.run(1.1)
	list = mannequins(t)
	equal(#list, 2, "still two")
	near(math.max(t.place(list[1]).X, t.place(list[2]).X), 4000, 0.01, "the second one has followed him")
	t.move(other.Character, Vector3.new(4000, 3, 290))
	world.run(1.1)
	equal(#mannequins(t), 2, "not removed at the first step outside")
	first:Destroy()
	world.run(1.1)
	equal(#mannequins(t), 2, "a deleted one is built again")
	points[1]:Destroy()
	world.run(1.1)
	equal(#mannequins(t), 1, "no spawn point, no mannequin")
	equal(me.Character.Humanoid.Health, 100, "harmless")
end)

scenario("mannequin: free and dry place only", {}, function(t)
	local world = t.world
	world.walls[1] = { x = 12 } -- a wall to the east
	spawnPoint(t, Vector3.zero, Vector3.xAxis)
	t.join("Me", Vector3.new(0, 3, 0))
	world.run(1.1)
	local at = t.place(mannequins(t)[1])
	equal(at.X < 11, true, "on this side of the wall")
	near(Vector3.new(at.X, 0, at.Z).Magnitude, 22, 0.01, "at the same distance")
	mannequins(t)[1]:Destroy()
	world.water = 2
	spawnPoint(t, Vector3.new(1000, 0, 0))
	t.join("Diver", Vector3.new(1000, 3, 0))
	world.run(2.2)
	for _, model in mannequins(t) do
		equal(t.place(model).X < 500, true, "none in the sea")
	end
end)

scenario("mannequin: every hit hurts and shows, none kills", {}, function(t)
	local world = t.world
	spawnPoint(t, Vector3.zero)
	local me = t.join("Me", Vector3.new(0, 3, 0))
	world.run(1.1)
	local body = mannequins(t)[1]
	local sign = body.Panneau
	for _, amount in { 5, 5, 9, 30, 999999, 0.5 } do
		equal(t.damage.deal({ attacker = me, target = body, amount = amount, kind = "Test" }), true, "it takes the hit")
		world.run(0.1)
		equal(body.Humanoid.Health, body.Humanoid.MaxHealth, "and is whole again")
		equal(sign.Coup.Text, `-{amount}`, "the hit is written")
	end
	equal(sign.Total.Text, "1000048.5 en 6 coups", "and the sum")
	equal(t.gauges.get(me) > 0, true, "the gauge goes up as with anybody")
	world.run(3.1)
	equal(sign.Coup.Text .. sign.Total.Text, "", "erased after 3 s")
	t.damage.deal({ attacker = me, target = body, amount = 5, kind = "Test" })
	world.run(0.1)
	equal(sign.Coup.Text .. sign.Total.Text, "-5", "a new series")
	equal(body.Parent, world.workspace, "the same one")
end)

scenario("mannequin: the real attacks, thrown, then back at its place", {}, function(t)
	local world = t.world
	spawnPoint(t, Vector3.zero)
	local me = t.full("Me", Vector3.new(0, 3, 0))
	t.press(me)
	world.run(9.05)
	local body, home = mannequins(t)[1], Vector3.new(0, 3, -22)
	equal((t.place(body) - home).Magnitude > 10, true, "thrown by the shockwave")
	world.run(6)
	near((t.place(body) - home).Magnitude, 0, 0.05, "then back at its place")
	for round = 1, 2 do
		t.stand(me.Character, Vector3.new(0, 3, -10), -Vector3.zAxis)
		local far, fell = 0, false
		t.attack(me)
		world.run(1, function()
			far = math.max(far, (t.place(body) - home).Magnitude)
			fell = fell or t.fallen(body)
		end)
		equal(far > 15, true, "thrown far")
		equal(fell, true, "on the ground")
		equal(body.Panneau.Coup.Text, `-{t.Config.Attacks.KongGun.Damage}`, "the damage is written")
		world.run(6)
		near((t.place(body) - home).Magnitude, 0, 0.05, `back at its place, {round}`)
		equal(t.fallen(body) or t.held(body), false, "standing and free")
	end
	body:PivotTo(roblox.CFrame.new(0, -500, 0))
	world.step(1 / 60)
	near((t.place(body) - home).Magnitude, 0, 0.5, "never lost under the map")
end)

scenario("mannequin: Roblox cannot build it", { warnings = 1 }, function(t)
	t.world.noModels = true
	spawnPoint(t, Vector3.zero)
	t.join("Me", Vector3.new(0, 3, 0))
	t.world.run(10)
	equal(#mannequins(t), 0, "one warning, no flood, and the rest goes on")
end)

-- Basic attack ------------------------------------------------------------------------------------------------------------

local NORTH, EAST = Vector3.new(0, 0, -1), Vector3.new(1, 0, 0)
local ORIGIN = Vector3.new(0, 3, 0)

-- Runs while the button of this player is held: one click per frame, like the fastest client. Returns the hits that were
-- started, { index, at }, at counted from now.
local function hammer(t, player, seconds, each)
	local began, hits, last = t.world.now, {}, nil
	local function look_()
		local start = player.Character and player.Character:GetAttribute("StrikeStart")
		if start and start ~= last then
			last = start
			table.insert(hits, { index = player.Character:GetAttribute("StrikeIndex"), at = start - began })
		end
	end
	t.click(player)
	look_()
	t.world.run(seconds, function()
		if not each or each(t.world.now - began) ~= false then
			t.click(player)
		end
		look_()
	end)
	return hits
end

local function order(hits)
	local list = {}
	for _, hit in hits do
		table.insert(list, hit.index)
	end
	return table.concat(list, " ")
end

scenario("strike: 1-2-3-4, then again after the rest; damage, hold without a gap, throw, messages, gauge", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local foe = t.join("Foe", Vector3.new(0, 3, -6))
	t.gauges.set(hero, 300)
	local hurtAt, health, thrownAt, freeBetween = {}, 100, nil, 0
	local foeBody = foe.Character
	local hits = hammer(t, hero, 2.5, function(at)
		if foeBody.Humanoid.Health < health then
			health = foeBody.Humanoid.Health
			table.insert(hurtAt, { at = at, health = health })
		end
		if t.fallen(foeBody) and not thrownAt then
			thrownAt = at
			local speed = foeBody.HumanoidRootPart.AssemblyLinearVelocity
			near(speed.Z, -70, 1, "thrown away from the attacker")
			near(speed.Y, 30, 4, "and upward")
			near(speed.X, 0, 1e-3, "straight")
			equal(data[foeBody.HumanoidRootPart].owner, "server", "by the server")
		end
		if #hurtAt > 0 and not thrownAt and not t.held(foeBody) then
			freeBetween += 1
		end
	end)
	equal(order(hits), "1 2 3 4 1", "order")
	for i, at in { 0, 0.43, 0.86, 1.29, 1.29 + 0.72 + 0.35 } do
		near(hits[i].at, at, 1e-6, `start of hit {i}`)
	end
	equal(#hurtAt, 4, "four blows, the fifth finds nobody")
	for i, expected in { { 0.17, 95 }, { 0.6, 90 }, { 1.03, 85 }, { 1.59, 76 } } do
		near(hurtAt[i].at, expected[1], 1 / 60 + 1e-6, `moment of blow {i}`)
		equal(hurtAt[i].health, expected[2], `damage of blow {i}`)
	end
	equal(freeBetween, 0, "held from the first blow to the last")
	near(thrownAt, 1.59, 1 / 60 + 1e-6, "thrown by the last one")
	for _, player in { hero, foe } do
		local told = t.impacts(player)
		equal(#told, 4, `{player.Name} is told about each blow`)
		for i, message in told do
			equal(message.from, hero.UserId, "who")
			equal(message.index, i, "which")
			equal(message.target, foeBody, "whom")
			near((message.at - Vector3.new(0, 3, -5)).Magnitude, 0, 1e-3, "where: on his side of the enemy")
		end
	end
	local regen = 4 * 528 * 0.002
	near(t.gauges.get(hero), 300 + regen - 2.5 * 1.6, 0.05, "each blow gives back a little gauge")
	near(t.gauges.get(foe), regen, 1e-9, "to the victim too")
	world.run(1.5)
	equal(hero.Character:GetAttribute("StrikeIndex"), nil, "nothing left on the attacker once the series is over")
	equal(hero.Character:GetAttribute("StrikeStart"), nil, "nor the time")
	t.restored()
end)

scenario("strike: early, kept and late clicks", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local strikes = world.require("StrikeService")
	local began = world.now
	local function at(moment)
		world.run(began + moment - world.now)
	end
	local function now()
		local start = hero.Character:GetAttribute("StrikeStart")
		return hero.Character:GetAttribute("StrikeIndex"), if start then start - began else nil
	end
	local function is(index, start, what)
		local i, s = now()
		equal(i, index, what)
		near(s, start, 1e-6, what)
	end
	equal(strikes.request(hero), true, "first click")
	at(0.1)
	equal(strikes.request(hero), false, "much too early: lost")
	at(0.5)
	is(1, 0, "so nothing follows")
	equal(strikes.request(hero), true, "late, but in time")
	is(2, 0.5, "goes on with the second")
	at(0.5 + 0.19)
	equal(strikes.request(hero), true, "0.24 s before the end: kept")
	equal(strikes.request(hero), true, "twice")
	at(0.5 + 0.42)
	is(2, 0.5, "not before the end")
	at(0.95)
	is(3, 0.93, "started exactly at the end")
	at(0.93 + 0.43 + 0.02)
	is(3, 0.93, "one click is kept, not two")
	at(0.93 + 0.43 + 0.49)
	strikes.request(hero)
	is(4, 1.85, "end of the window")
	at(1.85 + 0.72 + 0.05)
	equal(strikes.request(hero), false, "rest after the last one: lost")
	at(1.85 + 0.72 + 0.12)
	equal(strikes.request(hero), true, "kept for the end of the rest")
	at(1.85 + 0.72 + 0.37)
	is(1, 1.85 + 0.72 + 0.35, "new series")
	local second = world.now
	at(second - began + 0.43 + 0.55)
	equal(now(), nil, "the series is over")
	strikes.request(hero)
	equal(now(), 1, "too late: starts with the first again")
end)

scenario("strike: refused to anybody who is not a free, standing, transformed fighter", {}, function(t)
	local world = t.world
	local strikes = world.require("StrikeService")
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local foe = t.full("Foe", Vector3.new(0, 3, -5))
	local plain = t.full("Plain", Vector3.new(0, 3, -7))
	local body = hero.Character
	local function refused(player, what)
		equal(strikes.request(player), false, what)
		t.click(player)
		world.run(0.5)
		equal(player.Character and player.Character:GetAttribute("StrikeStart"), nil, what)
	end
	refused(plain, "not transformed")
	t.press(plain)
	world.run(0.2)
	refused(plain, "in the middle of his 9 seconds")
	t.service.cancel(plain)
	t.stand(hero.Character, ORIGIN)
	world.run(3)
	t.stand(foe.Character, Vector3.new(0, 3, -5))
	foe.Character.Humanoid.Health = 100
	body.Humanoid.Sit = true
	refused(hero, "sitting")
	body.Humanoid.Sit = false
	t.combat.immobilize(body, "test", 0.6)
	refused(hero, "locked")
	world.run(0.3)
	t.combat.ragdoll(body, 0.6)
	refused(hero, "on the ground")
	world.run(0.3)
	equal(foe.Character.Humanoid.Health, 100, "nobody was hurt")
	equal(strikes.request(hero), true, "free again")
	world.run(2)
	local ghost = Mock.new("Player")
	t.click(ghost)
	body.Humanoid.Health = 0
	refused(hero, "dead")
	hero.Character = nil
	refused(hero, "without a body")
end)

scenario("strike: flood, junk, fast fingers; the two requests do not block each other", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local foe = t.join("Foe", Vector3.new(0, 3, -5))
	local strikes = world.require("StrikeService")
	local request, count = strikes.request, 0
	strikes.request = function(player)
		count += 1
		return request(player)
	end
	local remote = world.replicated.Transformation.Remotes.Request.OnServerEvent
	for _, junk in { 12, true, {}, "strike", "", Vector3.zero, string.rep("Strike", 20000) } do
		remote:Fire(hero, junk)
		world.run(0.1)
	end
	remote:Fire(hero)
	equal(count, 0, "junk is not a click")
	local lost = foe.Character.Humanoid.Health
	local hits = hammer(t, hero, 2, function()
		for _ = 1, 100 do
			remote:Fire(hero, "Strike", { 1 / 0 }, hero, 9)
		end
	end)
	equal(count <= 2 / 0.04 + 1, true, `flood: {count} clicks looked at in 2 s`)
	equal(order(hits), "1 2 3 4", "and not one hit more")
	equal(lost - foe.Character.Humanoid.Health, 24, "nor more damage")
	world.run(2)
	hits = {}
	local last
	for i = 1, 40 do -- 16 clicks per second, out of step with the hits
		t.click(hero)
		world.run(1 / 16)
		local start = hero.Character:GetAttribute("StrikeStart")
		if start ~= last then
			last = start
			table.insert(hits, { index = hero.Character:GetAttribute("StrikeIndex") })
		end
	end
	equal(order(hits), "1 2 3 4 1", "fast fingers lose nothing: 2.5 s")
	strikes.request = request
	for _ = 1, 50 do
		t.click(hero)
	end
	t.press(hero)
	equal(t.state(hero), "Normal", "he can still end his transformation")
	t.gauges.set(hero, 528)
	for _ = 1, 50 do
		t.click(hero)
	end
	world.run(0.3)
	t.press(hero)
	equal(t.state(hero), "Transforming", "and start the next one")
end)

scenario("strike: reach of the box, behind, sides, above, speed", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local foe = world.dummy(Vector3.new(0, 3, 900), true)
	local root = hero.Character.HumanoidRootPart
	root.Anchored = true -- keeps the speed given below
	local function isHit(x, y, z, facing, speed)
		t.stand(hero.Character, ORIGIN, facing)
		t.stand(foe, ORIGIN + Vector3.new(x, y, z))
		root.AssemblyLinearVelocity = speed or Vector3.zero
		foe.Humanoid.Health = 100
		t.click(hero)
		equal(hero.Character:GetAttribute("StrikeIndex"), 1, "first hit")
		world.run(1)
		return foe.Humanoid.Health < 100
	end
	equal(isHit(0, 0, -11.4), true, "11 studs and half a body")
	equal(isHit(0, 0, -11.6), false, "too far")
	equal(isHit(0, 0, 2), false, "behind")
	equal(isHit(0, 0, 0), true, "in the same place")
	equal(isHit(5.9, 0, -5), true, "on the right")
	equal(isHit(-5.9, 0, -5), true, "on the left")
	equal(isHit(6.1, 0, -5), false, "beside the box")
	equal(isHit(0, 5.4, -5), true, "jumping")
	equal(isHit(0, 5.6, -5), false, "flying over")
	equal(isHit(11, 0, 0, EAST), true, "the box turns with him")
	equal(isHit(0, 0, -8, EAST), false, "and leaves the north")
	equal(isHit(0, 0, 11, -NORTH), true, "south")
	equal(isHit(0, 0, -12.9, NORTH, NORTH * 16), true, "running: 1.6 studs more")
	equal(isHit(0, 0, -13.2, NORTH, NORTH * 16), false, "not more")
	equal(isHit(0, 0, 1, NORTH, NORTH * 16), false, "the near side does not move")
	equal(isHit(0, 0, -2, NORTH, NORTH * 42), true, "no hole in front of him")
	equal(isHit(0, 0, -11.4, NORTH, NORTH * -16), true, "going back takes nothing away")
	equal(isHit(0, 0, -16.4, NORTH, NORTH * 1e30), true, "an absurd speed gives 5 studs")
	equal(isHit(0, 0, -16.6, NORTH, NORTH * 1e30), false, "never more")
	equal(isHit(0, 0, -11.6, NORTH, Vector3.one * (0 / 0)), false, "nor does a speed that is not a number")
	local hat = Mock.new("Model") -- an accessory: a part that is not directly in the body
	local brim = Mock.new("Part")
	brim.Size, brim.Parent, hat.Parent = Vector3.new(20, 1, 20), hat, foe
	brim.CFrame = roblox.CFrame.new(0, 3, -12)
	equal(isHit(0, 0, -14), false, "a huge hat does not make the body larger")
	root.Anchored = false
	foe:Destroy()
end)

scenario("strike: walls, low obstacles", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN, EAST } }).Hero
	local near_, far = t.join("Near", Vector3.new(4, 3, 0)), t.join("Far", Vector3.new(9, 3, 0))
	world.walls[1] = { x = 6 }
	t.click(hero)
	world.run(0.3)
	equal(near_.Character.Humanoid.Health, 95, "in front of the wall")
	equal(far.Character.Humanoid.Health, 100, "behind it")
	equal(t.held(far.Character), false, "not held either")
	equal(#t.impacts(hero), 1, "one message")
	world.run(2)
	world.walls[1] = { x = 6, top = 3.5 } -- a crate higher than his middle, lower than the chest of the fighter
	t.click(hero)
	world.run(0.3)
	equal(far.Character.Humanoid.Health, 95, "over a low obstacle")
	world.run(2)
	world.walls[1] = { x = 6, top = 5.5 }
	t.click(hero)
	world.run(0.3)
	equal(far.Character.Humanoid.Health, 95, "a higher one protects")
	equal(near_.Character.Humanoid.Health, 85, "the others are still hit")
end)

scenario("strike: team, protection, merchant, dead, dummy; the eight nearest", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local red = Mock.new("Team")
	local mate, rival = t.join("Mate", Vector3.new(1, 3, -4)), t.join("Rival", Vector3.new(-1, 3, -4))
	local safe, dead = t.join("Safe", Vector3.new(2, 3, -4)), t.join("Dead", Vector3.new(-2, 3, -4))
	hero.Team, hero.Neutral, mate.Team, mate.Neutral = red, false, red, false
	rival.Team, rival.Neutral = Mock.new("Team"), false
	local shield = Mock.new("ForceField")
	shield.Parent = safe.Character
	dead.Character.Humanoid.Health = 0
	local merchant = t.watch(Mock.character("Merchant", Vector3.new(0, 3, -5)))
	merchant.Parent = world.workspace
	local dummy = t.watch(world.dummy(Vector3.new(0, 3, -3)))
	t.click(hero)
	world.run(0.3)
	for character, expected in { [mate.Character] = 100, [safe.Character] = 100, [merchant] = 100, [rival.Character] = 95, [dummy] = 95 } do
		equal(character.Humanoid.Health, expected, character.Name)
		equal(t.held(character), expected < 100, `{character.Name} held`)
	end
	equal(hero.Character.Humanoid.Health, 100, "himself")
	equal(#t.impacts(hero), 2, "one message for each one hurt")
	shield:Destroy()
	world.run(0.7) -- a held body cannot be moved
	for _, model in { mate.Character, rival.Character, safe.Character, dummy, merchant } do
		t.stand(model, Vector3.new(300, 3, 0))
	end
	world.run(3)
	local row = {}
	for i = 1, 11 do
		row[i] = t.watch(world.dummy(Vector3.new(0, 3, -11.4 + i)))
	end
	t.click(hero)
	world.run(0.3)
	for i, model in row do
		equal(model.Humanoid.Health, if i >= 4 then 95 else 100, `number {12 - i} from him`)
	end
end)

scenario("strike: who hears about it", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local foe = t.join("Foe", Vector3.new(0, 3, -6))
	local near_, far = t.join("Near", Vector3.new(0, 3, -304)), t.join("Far", Vector3.new(0, 3, -306))
	local nobody = t.join("Nobody", Vector3.new(0, 3, 30))
	t.unwatch(nobody.Character)
	nobody.Character:Destroy()
	nobody.Character = nil
	t.click(hero)
	world.run(0.3)
	equal(#t.impacts(hero) + #t.impacts(foe) + #t.impacts(near_), 3, "those within 300 studs")
	equal(#t.impacts(far) + #t.impacts(nobody), 0, "not the others")
end)

scenario("strike: FreeTime after the last hit, whoever attacks", {}, function(t)
	local world = t.world
	local list = t.fighters({ One = { ORIGIN }, Two = { Vector3.new(300, 3, 0) } })
	local one, two = list.One, list.Two
	local foe = t.join("Foe", Vector3.new(0, 3, -6)).Character
	local thrownAt
	hammer(t, one, 1.65, function()
		thrownAt = thrownAt or (if t.fallen(foe) then world.now else nil)
	end)
	foe.Humanoid.Health = 100
	world.run(thrownAt + 1.25 - world.now)
	equal(t.combat.canAct(foe), true, "up again")
	t.stand(foe, Vector3.new(300, 3, -6))
	t.click(two) -- lands 1.42 s after the throw
	world.run(0.2)
	equal(foe.Humanoid.Health, 95, "hurt all the same")
	equal(t.held(foe), false, "but not held")
	hammer(t, two, 0.43)
	equal(foe.Humanoid.Health, 90, "second blow")
	equal(t.held(foe), true, "held again after 1.5 s")
	world.run(3)
	-- The last hits of two attackers, one after the other: only the first one throws.
	foe.Humanoid.Health = 1000
	t.stand(two.Character, Vector3.new(0, 3, -20), -NORTH) -- out of reach of each other
	t.stand(foe, Vector3.new(0, 3, -10))
	local throws, longest, downSince = {}, 0, nil
	t.click(one)
	local began = world.now
	world.run(5, function()
		t.stand(foe, Vector3.new(0, 3, -10)) -- as if he could not fly away: the worst corner
		t.click(one)
		if world.now - began > 0.6 then
			t.click(two)
		end
		if t.fallen(foe) and not downSince then
			table.insert(throws, world.now)
			downSince = world.now
		elseif not t.fallen(foe) then
			downSince = nil
		end
		longest = math.max(longest, if downSince then world.now - downSince else 0)
	end)
	equal(#throws >= 2, true, "thrown again and again")
	for i = 2, #throws do
		equal(throws[i] - throws[i - 1] >= 1.5, true, "but not within 1.5 s")
	end
	equal(#t.impacts(two) > 6, true, "the other one does strike")
	near(longest, 1.2, 2 / 60, "and never longer on the ground than one throw lasts")
end)

scenario("strike: nobody is held for more than two seconds by hits that follow each other", {}, function(t)
	local world = t.world
	local list = t.fighters({ One = { ORIGIN }, Two = { Vector3.new(0, 3, -12), -NORTH } })
	local foe = t.watch(world.dummy(Vector3.new(0, 3, -6)))
	foe.Humanoid.Health = 10000
	-- Both stop before their last hit, which would let him go, and take turns.
	local heldFor, longest, freeFor, pauses, count = 0, 0, 0, {}, 0
	local began = world.now
	world.run(20, function()
		for name, player in list do
			local isLate = name == "Two" and world.now - began < 0.9 -- one fills the pauses of the other
			if player.Character:GetAttribute("StrikeIndex") ~= 3 and not isLate then
				t.click(player)
			end
		end
		if t.held(foe) then
			if heldFor == 0 and count > 0 then
				table.insert(pauses, freeFor)
			end
			count += if heldFor == 0 then 1 else 0
			heldFor, freeFor = heldFor + 1 / 60, 0
		else
			heldFor, freeFor = 0, freeFor + 1 / 60
		end
		longest = math.max(longest, heldFor)
	end)
	equal(t.fallen(foe), false, "never thrown")
	near(longest, 2, 3 / 60, "longest hold")
	equal(#pauses >= 4, true, "held several times")
	for _, pause in pauses do
		equal(pause >= 1.5 - 2 / 60, true, `then left alone: {pause} s`)
	end
	equal(t.combat.inner.locks[foe] == nil or t.combat.isHeldBy(foe, "Strike"), true, "one single token")
end)

scenario("strike: two attackers, one dies, one leaves: the hold of the other goes on, then opens in time", {}, function(t)
	local world = t.world
	local list = t.fighters({ One = { ORIGIN }, Two = { Vector3.new(0, 3, -12), -NORTH }, Three = { Vector3.new(6, 3, -6), -EAST } })
	local foe = t.join("Foe", Vector3.new(0, 3, -6)).Character
	t.click(list.One)
	world.run(0.3)
	t.click(list.Two)
	world.run(0.1)
	t.click(list.Three)
	world.run(0.25)
	equal(foe.Humanoid.Health, 85, "three blows")
	local first = world.now - 0.65 + 0.17
	list.One.Character.Humanoid.Health = 0
	world.leave(list.Three)
	local opened
	world.run(1.2, function()
		opened = opened or (if not t.held(foe) then world.now else nil)
	end)
	near(opened, first + 0.4 + 0.6, 2 / 60, "0.6 s after the last blow, not before and not later")
	equal(foe.HumanoidRootPart.Anchored, false, "free")
end)

scenario("strike: under the lock of an aura, thrown by its shockwave, and a fighter in his 9 seconds", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local aura = t.full("Aura", Vector3.new(0, 3, -44))
	local foe = t.join("Foe", Vector3.new(0, 3, -10)).Character -- 34 studs from the aura, which does not reach the hero
	local began = world.now
	t.press(aura)
	world.run(0.5)
	equal(t.held(foe), true, "locked by the aura")
	hammer(t, hero, 1.7)
	equal(foe.Humanoid.Health, 95 - 24, "hurt by the four blows")
	equal(t.fallen(foe), false, "the last one does not take him out of the aura")
	world.run(1)
	equal(t.held(foe), true, "still locked once the holds are over")
	near((t.place(foe) - Vector3.new(0, 3, -10)).Magnitude, 0, 1e-3, "in his place")
	world.run(began + 8.5 - world.now)
	t.click(hero)
	world.run(began + 9.02 - world.now)
	equal(t.fallen(foe), true, "the shockwave throws him although a blow holds him")
	world.run(3)
	-- The aura is interrupted while a blow holds him: he is free as soon as the blow lets go.
	t.service.cancel(aura)
	t.gauges.set(aura, 528)
	t.stand(aura.Character, Vector3.new(0, 3, -44))
	t.stand(foe, Vector3.new(0, 3, -10))
	world.run(0.5)
	t.press(aura)
	world.run(0.5)
	t.click(hero)
	world.run(0.2)
	t.service.cancel(aura)
	equal(t.held(foe), true, "the blow still holds")
	world.run(0.62)
	equal(t.held(foe), false, "and opens")
	world.run(1)
	-- He attacks somebody who is transforming.
	t.gauges.set(aura, 528)
	t.stand(foe, Vector3.new(300, 3, 0))
	t.stand(aura.Character, Vector3.new(0, 3, -6))
	hero.Character.Humanoid.Health, aura.Character.Humanoid.Health = 100, 100
	t.press(aura)
	began = world.now
	t.service.inner.sessions[aura].caught[hero.Character] = false -- already passed by: this aura leaves him alone
	hammer(t, hero, 1.7)
	equal(aura.Character.Humanoid.Health, 76, "he can be hurt")
	equal(t.fallen(aura.Character), false, "but stands firm")
	equal(t.state(aura), "Transforming", "and goes on")
	world.run(began + 8.7 - world.now)
	t.click(hero) -- lands 0.13 s before the end
	world.run(began + 9.02 - world.now)
	equal(aura.Character.Humanoid.Health, 71, "hurt")
	equal(t.state(aura), "Transformed", "done after 9 s")
	equal(t.combat.canAct(aura.Character), true, "and free at once")
end)

scenario("strike: an enemy on the ground, an enemy in the air", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local foe = t.join("Foe", Vector3.new(0, 3, -6)).Character
	t.combat.ragdoll(foe, 1.5)
	world.run(0.1)
	local hits = hammer(t, hero, 1.2)
	equal(order(hits), "1 2 3", "three hits")
	equal(foe.Humanoid.Health, 85, "hurt on the ground")
	equal(t.fallen(foe) and not t.held(foe), true, "but not picked up")
	t.combat.ragdoll(foe, 1.5)
	world.run(0.5)
	equal(t.fallen(foe), true, "thrown while he lies there")
	equal(foe.HumanoidRootPart.Position.Z < -12, true, "far")
	world.run(3)
	t.restored()
	t.stand(foe, Vector3.new(0, 8.4, -6)) -- in the middle of a jump
	t.click(hero)
	local height
	world.run(0.75, function()
		if t.held(foe) then
			height = height or t.place(foe).Y
			equal(t.place(foe).Y, height, "hangs in the air")
		end
	end)
	equal(height ~= nil and height > 5, true, `held in the air, at {height}`)
	world.run(2)
	equal(t.held(foe), false, "let go")
	near(t.place(foe).Y, 3, 1e-3, "and back on the ground")
	t.restored()
end)

scenario("strike: stopped between the start and the blow", {}, function(t)
	local world = t.world
	for cause, stop in {
		death = function(hero)
			hero.Character.Humanoid.Health = 0
		end,
		leaving = function(hero)
			world.leave(hero)
		end,
		respawn = function(hero)
			t.watch(world.spawn(hero, Vector3.new(0, 3, 50)))
		end,
		["end of the transformation"] = function(hero)
			t.service.cancel(hero)
		end,
		["empty gauge"] = function(hero)
			t.gauges.set(hero, 0)
		end,
		lock = function(hero)
			t.combat.immobilize(hero.Character, "test", 0.3)
		end,
		ragdoll = function(hero)
			t.combat.ragdoll(hero.Character, 0.3)
		end,
		seat = function(hero)
			hero.Character.Humanoid.Sit = true
			world.run(0.05)
			hero.Character.Humanoid.Sit = false
		end,
		void = function(hero)
			hero.Character:Destroy()
		end,
	} do
		local hero = t.fighters({ [cause] = { ORIGIN } })[cause]
		local foe = t.join("Foe of " .. cause, Vector3.new(0, 3, -6))
		local body = hero.Character
		t.click(hero)
		world.run(0.1)
		equal(body:GetAttribute("StrikeIndex"), 1, cause)
		stop(hero)
		world.step(1 / 60)
		equal(body:GetAttribute("StrikeIndex"), nil, `{cause}: no hit any more`)
		equal(body:GetAttribute("StrikeStart"), nil, `{cause}: no hit any more`)
		world.run(0.4)
		equal(foe.Character.Humanoid.Health, 100, `{cause}: the blow is lost`)
		equal(#t.impacts(foe), 0, `{cause}: nobody is told`)
		if hero.Parent and t.state(hero) == "Transformed" then
			t.click(hero)
			equal(body:GetAttribute("StrikeIndex"), 1, `{cause}: then the series starts again`)
			world.run(0.3)
			equal(foe.Character.Humanoid.Health, 95, `{cause}: as usual`)
		end
		if hero.Parent then
			world.leave(hero)
		end
		world.leave(foe)
	end
end)

scenario("strike: being stopped does not shorten the rest", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local hits = hammer(t, hero, 1.3)
	equal(order(hits), "1 2 3 4", "last hit just started")
	local began = world.now - 1.3 + 1.29
	hero.Character.Humanoid.Sit = true
	world.run(0.05)
	hero.Character.Humanoid.Sit = false
	local startedAt
	world.run(1.2, function()
		t.click(hero)
		startedAt = startedAt or hero.Character:GetAttribute("StrikeStart")
	end)
	near(startedAt - began, 0.72 + 0.35, 1e-3, "the next series waits as long as without it")
end)

scenario("strike: an enemy who comes in late, or goes in time", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local inTime, late, gone = t.join("InTime", Vector3.new(0, 3, -40)), t.join("Late", Vector3.new(0, 3, -40)), t.join("Gone", Vector3.new(0, 3, -5))
	t.click(hero)
	world.run(0.15)
	t.stand(inTime.Character, Vector3.new(0, 3, -6))
	t.stand(gone.Character, Vector3.new(0, 3, -40))
	world.run(0.05)
	t.stand(late.Character, Vector3.new(0, 3, -6))
	world.run(0.2)
	equal(inTime.Character.Humanoid.Health, 95, "there at the moment of the blow")
	equal(gone.Character.Humanoid.Health, 100, "dodged")
	equal(late.Character.Humanoid.Health, 100, "a blow lasts one instant")
	t.click(hero)
	world.run(0.3)
	equal(late.Character.Humanoid.Health, 95, "the next one finds him")
end)

scenario("strike: two fighters against each other", {}, function(t)
	local world = t.world
	local list = t.fighters({ One = { ORIGIN }, Two = { Vector3.new(0, 3, -6), -NORTH } })
	local one, two = list.One.Character, list.Two.Character
	t.click(list.Two)
	world.now += 0.001
	t.click(list.One)
	world.run(0.3)
	equal(one.Humanoid.Health, 95, "the first click wins, even in the same step")
	equal(two.Humanoid.Health, 100, "the other blow is stopped")
	equal(one:GetAttribute("StrikeStart"), nil, "and his series with it")
	equal(t.held(one), true, "held")
	t.press(list.One)
	equal(t.state(list.One), "Normal", "he may end his transformation while he is held")
	world.run(1)
	equal(t.combat.canAct(one), true, "and is free afterwards")
end)

scenario("strike: the server hangs in the middle of a hit", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local foe = t.join("Foe", Vector3.new(0, 3, -6)).Character
	t.click(hero)
	world.run(0.1)
	world.step(4)
	equal(foe.Humanoid.Health, 95, "the blow lands late, once")
	world.run(0.5)
	equal(foe.Humanoid.Health, 95, "once")
	world.run(1)
	t.click(hero)
	world.run(0.3)
	t.click(hero) -- kept
	world.step(4)
	equal(hero.Character:GetAttribute("StrikeIndex"), 2, "the kept click still counts")
	near(hero.Character:GetAttribute("StrikeStart"), world.now, 0.1 + 1e-6, "from now, not from seconds ago")
	-- the remotes of a late frame are read before its step: a click must not take the place of a blow that is still due
	world.run(2)
	foe.Humanoid.Health = 100
	t.stand(foe, Vector3.new(0, 3, -6))
	t.click(hero)
	world.run(0.1)
	world.now += 0.5
	t.click(hero)
	world.step(1 / 60)
	equal(foe.Humanoid.Health, 95, "the blow of the hit before lands first")
	equal(hero.Character:GetAttribute("StrikeIndex"), 2, "then the next hit starts")
	world.run(0.3)
	equal(foe.Humanoid.Health, 90, "and lands in its turn")
end)

scenario("strike: an error in one blow does not stop the others", { warnings = 1 }, function(t)
	local world = t.world
	local list = t.fighters({ One = { ORIGIN }, Two = { Vector3.new(300, 3, 0) } })
	local first, second = t.join("First", Vector3.new(0, 3, -6)).Character, t.join("Second", Vector3.new(300, 3, -6)).Character
	local deal = t.damage.deal
	t.damage.deal = function(hit)
		if hit.target == first then
			error("broken on purpose")
		end
		return deal(hit)
	end
	t.click(list.One)
	t.click(list.Two)
	world.run(0.3)
	t.damage.deal = deal
	equal(second.Humanoid.Health, 95, "the other blow lands")
	equal(t.held(first), false, "nobody trapped")
	world.run(0.2)
	t.click(list.One)
	world.run(0.3)
	equal(first.Humanoid.Health, 95, "and the next one of the same player")
end)

scenario("strike: chaos, 6 fighters and 2 dummies, 4 minutes of blows, auras, deaths and departures", {}, function(t)
	local world = t.world
	local crowd, count = {}, 0
	local function place()
		return Vector3.new(random.next() * 60, 3, random.next() * 60)
	end
	local function newcomer()
		count += 1
		return t.full("F" .. count, place(), count % 2 == 0)
	end
	for i = 1, 6 do
		crowd[i] = newcomer()
	end
	for _ = 1, 2 do
		local dummy = world.dummy(place())
		dummy.Humanoid.MaxHealth, dummy.Humanoid.Health = 1e6, 1e6
		t.watch(dummy)
	end
	local locks = t.combat.inner.locks
	local onlyHits, lastIndex, started, holds, throws = {}, {}, 0, 0, 0
	for tick = 1, 240 * 60 do
		for _, player in crowd do -- nearly everybody hammers his button, turned to somebody
			if random.next() < 0.3 then
				t.click(player)
			end
			if random.next() < 0.02 and t.combat.canAct(player.Character) then
				local aim = crowd[math.floor(random.next() * 6) + 1].Character
				local way = aim.HumanoidRootPart.Position - player.Character.HumanoidRootPart.Position
				way = Vector3.new(way.X, 0, way.Z)
				if way.Magnitude > 1 then
					t.stand(player.Character, player.Character.HumanoidRootPart.Position, way.Unit)
					data[player.Character].walk = way.Unit * 16
				end
			end
		end
		if random.next() < 0.03 then
			local i = math.floor(random.next() * 6) + 1
			local player, dice = crowd[i], random.next()
			local character = player.Character
			if dice < 0.3 then
				if t.state(player) == "Normal" then
					t.gauges.set(player, 528)
					t.press(player)
				end
			elseif dice < 0.31 then
				t.unwatch(character)
				t.watch(world.spawn(player, place(), random.next() < 0.5))
			elseif dice < 0.32 then
				t.unwatch(character)
				world.leave(player)
				crowd[i] = newcomer()
			elseif dice < 0.34 then
				t.service.cancel(player)
			elseif dice < 0.5 then
				t.stand(character, place())
			elseif character.Humanoid.Health > 0 then
				character.Humanoid.Health = 100
			end
		end
		world.step(1 / 60)
		for _, model in world.workspace:GetChildren() do
			local held, fallen = t.held(model), t.fallen(model)
			equal(held and fallen, false, "never locked and thrown at once")
			equal(model.HumanoidRootPart.Anchored, held, "anchored exactly while locked")
			local byHit, byAura = false, false
			for token in if held then locks[model].tokens else {} do
				if token == "Strike" then
					byHit = true
				else
					byAura = true
					equal(t.service.inner.sessions[token.player], token, "held by a living session")
				end
			end
			onlyHits[model] = if byHit and not byAura then (onlyHits[model] or 0) + 1 / 60 else 0
			equal(onlyHits[model] <= 2 + 2 / 60, true, `held by hits for {onlyHits[model]} s`)
			holds += if byHit then 1 else 0
			throws += if fallen then 1 else 0
			if model.Humanoid.Health <= 0 then
				equal(held or fallen or model:GetAttribute("StrikeStart") ~= nil, false, "the dead are let go and do not strike")
			elseif tick % 20 == 0 and not held and not fallen and not model:GetAttribute("StrikeStart") then
				t.check(model)
			end
		end
		for _, player in crowd do
			local character = player.Character
			local start, index = character:GetAttribute("StrikeStart"), character:GetAttribute("StrikeIndex")
			equal(start == nil, index == nil, "both or none")
			if start then
				equal(t.state(player) == "Transformed" and t.combat.canAct(character), true, "only free fighters strike")
				local last = lastIndex[character]
				if not last or last.start ~= start then
					started += 1
					equal(index == 1 or (last ~= nil and index == last.index + 1), true, "in order")
					if last then
						equal(start - last.start >= (if last.index == 4 then 1.07 else 0.43) - 1e-6, true, "not faster than the rhythm")
					end
					lastIndex[character] = { start = start, index = index }
				end
			end
			if character.Humanoid.Health <= 0 and random.next() < 0.02 then
				t.unwatch(character)
				t.watch(world.spawn(player, place(), random.next() < 0.5))
			end
		end
	end
	equal(started > 500 and holds > 1000 and throws > 1000, true, `the chaos really did something: {started} hits, {holds}, {throws}`)
end)

-- Special attacks ---------------------------------------------------------------------------------------------------------

local function running(character) -- id and start of the attack that the server shows
	return character:GetAttribute("AttackName"), character:GetAttribute("AttackStart")
end

local function tools(player) -- names of the tools in the bag and in the hand, in order
	local list = {}
	for _, place in { player:FindFirstChildOfClass("Backpack") or false, player.Character or false } do
		for _, item in if place then place:GetChildren() else {} do
			if item:IsA("Tool") then
				table.insert(list, item.Name)
			end
		end
	end
	return table.concat(list, ",")
end

scenario("kong gun: one blow at 0.72 s, straight ahead, thrown far, messages, 1.25 s, 6 s of cooldown, gauge", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local foe = t.join("Foe", Vector3.new(4, 3, -12)) -- to the right of him: the blow goes straight, not toward him
	local service, body, victim = world.require("AttackService"), hero.Character, foe.Character
	t.gauges.set(hero, 300)
	local writes = {}
	Mock.onAttribute = function(item, name)
		if item == body or name == "Ready_KongGun" then
			table.insert(writes, name)
		end
	end
	local start = world.now
	t.attack(hero)
	Mock.onAttribute = nil
	equal(table.concat(writes, " "), "Ready_KongGun AttackName AttackStart", "the time of the start is written last")
	local id, at = running(body)
	equal(id, "KongGun", "name")
	equal(at, start, "server time")
	equal(hero:GetAttribute("Ready_KongGun"), start + 6, "cooldown from the start")
	equal(service.isBusy(hero), true, "busy")
	equal(service.isBusy(foe), false, "only him")
	local hurtAt, downAt, upAt, freeAt, height = nil, nil, nil, nil, 0
	world.run(3.2, function()
		local age = world.now - start
		if not hurtAt and victim.Humanoid.Health < 100 then
			hurtAt = age
			equal(victim.Humanoid.Health, 70, "damage")
			local speed = victim.HumanoidRootPart.AssemblyLinearVelocity
			near(speed.X, 0, 1e-3, "not outward: straight ahead of the attacker")
			near(speed.Z, -t.Config.Attacks.KongGun.Throw, 1, "strong")
			near(speed.Y, t.Config.Attacks.KongGun.Lift, 4, "and upward")
			equal(data[victim.HumanoidRootPart].owner, "server", "by the server")
		end
		height = math.max(height, t.place(victim).Y)
		downAt = downAt or (if t.fallen(victim) then age else nil)
		upAt = upAt or (if downAt and not t.fallen(victim) then age else nil)
		freeAt = freeAt or (if not running(body) then age else nil)
		equal(running(body) == nil, service.isBusy(hero) == false, "attribute and service agree")
	end)
	near(hurtAt, 0.72, 1 / 60 + 1e-6, "moment of the blow")
	equal(downAt, hurtAt, "thrown by it")
	near(upAt - downAt, 2, 1 / 60 + 1e-6, "on the ground")
	near(freeAt, 1.25, 1 / 60 + 1e-6, "length")
	equal(body:GetAttribute("AttackStart"), nil, "both are removed")
	equal(t.place(victim).Z < -45 and height > 5, true, `far: {t.place(victim)}`)
	near(t.place(victim).X, 4, 0.01, "in a straight line")
	equal(victim.Humanoid.Health, 70, "once")
	for _, player in { hero, foe } do
		local told = t.bursts(player)
		equal(#told, 1, `{player.Name} is told once`)
		equal(told[1].from, hero.UserId, "who")
		equal(told[1].id, "KongGun", "what")
		equal(told[1].target, victim, "whom")
		near((told[1].way - NORTH).Magnitude, 0, 1e-6, "which way")
		near((told[1].at - Vector3.new(4, 3, -11)).Magnitude, 0, 1e-3, "where: the side of the enemy that is hit")
		equal(#t.impacts(player), 0, "not as a basic hit")
	end
	near(t.gauges.get(hero), 300 + 528 * 0.002 - 3.2 * 1.6, 0.05, "costs nothing, gives back as any blow")
	near(t.gauges.get(foe), 528 * 0.002, 1e-9, "to the victim too")
	world.run(start + 5.95 - world.now)
	t.attack(hero)
	equal(running(body), nil, "not ready yet")
	world.run(start + 6.06 - world.now)
	t.attack(hero)
	equal(running(body), "KongGun", "ready")
	equal(hero:GetAttribute("Ready_KongGun"), world.now + 6, "and again")
	world.run(1.3)
	t.restored()
end)

scenario("kong gun: where he looks and where everybody stands when the blow comes, not when it was asked", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local north, east = t.join("North", Vector3.new(0, 3, -10)).Character, t.join("East", Vector3.new(40, 3, 0)).Character
	t.attack(hero)
	world.run(0.6)
	t.stand(hero.Character, Vector3.new(10, 3, 0), EAST)
	t.stand(east, Vector3.new(26, 3, 3))
	world.run(0.13)
	equal(north.Humanoid.Health, 100, "he turned away")
	equal(east.Humanoid.Health, 70, "he looks at this one")
	local speed = east.HumanoidRootPart.AssemblyLinearVelocity
	near(speed.X, t.Config.Attacks.KongGun.Throw, 1, "thrown to the east")
	near(speed.Z, 0, 1e-3, "straight")
	near((t.bursts(hero)[1].way - EAST).Magnitude, 0, 1e-6, "and told so")
	world.run(6)
	t.stand(hero.Character, ORIGIN)
	hero.Character:PivotTo(roblox.CFrame.fromMatrix(ORIGIN, EAST, NORTH, Vector3.new(0, -1, 0))) -- looks straight up
	hero.Character.HumanoidRootPart.Anchored = true
	t.attack(hero)
	world.run(1.3)
	equal(north.Humanoid.Health, 100, "no direction, no blow")
	hero.Character.HumanoidRootPart.Anchored = false
	t.stand(hero.Character, ORIGIN)
end)

scenario("kong gun: reach of the box", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local foe = world.dummy(Vector3.new(0, 3, 900), true)
	local root = hero.Character.HumanoidRootPart
	root.Anchored = true
	local function isHit(x, y, z, facing, speed)
		t.stand(hero.Character, ORIGIN, facing)
		t.stand(foe, ORIGIN + Vector3.new(x, y, z))
		root.AssemblyLinearVelocity = speed or Vector3.zero
		foe.Humanoid.Health = 100
		t.attack(hero)
		equal(running(hero.Character), "KongGun", "started")
		world.run(6.1)
		return foe.Humanoid.Health < 100
	end
	local depth = t.Config.Attacks.KongGun.Box.Z
	equal(depth - t.Config.Attacks.KongGun.Gap <= 5, true, "hardly further than the fist goes")
	equal(isHit(0, 0, -depth - 0.4), true, "the whole box and half a body")
	equal(isHit(0, 0, -depth - 0.6), false, "too far")
	equal(isHit(0, 0, -depth - 0.6, NORTH, NORTH * 1000), false, "a speed adds nothing")
	equal(isHit(0, 0, 2), false, "behind")
	equal(isHit(0, 0, -0.5), true, "against him")
	equal(isHit(5.4, 0, -depth + 1), true, "on the right")
	equal(isHit(-5.4, 0, -depth + 1), true, "on the left")
	equal(isHit(5.6, 0, -10), false, "beside the box")
	equal(isHit(0, 5.9, -10), true, "jumping")
	equal(isHit(0, 6.1, -10), false, "flying over")
	equal(isHit(depth, 0, 0, EAST), true, "the box turns with him")
	root.Anchored = false
	foe:Destroy()
end)

scenario("kong gun: the nearest enemy only; team, protection, merchant, dead", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local red = Mock.new("Team")
	local mate, rival = t.join("Mate", Vector3.new(1, 3, -4)).Character, t.join("Rival", Vector3.new(-1, 3, -9)).Character
	local safe, dead = t.join("Safe", Vector3.new(2, 3, -4)).Character, t.join("Dead", Vector3.new(-2, 3, -4)).Character
	hero.Team, hero.Neutral = red, false
	for _, player in world.players:GetPlayers() do
		if player.Name == "Mate" then
			player.Team, player.Neutral = red, false
		elseif player.Name == "Rival" then
			player.Team, player.Neutral = Mock.new("Team"), false
		end
	end
	local shield = Mock.new("ForceField")
	shield.Parent = safe
	dead.Humanoid.Health = 0
	local merchant = t.watch(Mock.character("Merchant", Vector3.new(0, 3, -5)))
	merchant.Parent = world.workspace
	local dummies = {}
	for i = 1, 3 do
		dummies[i] = t.watch(world.dummy(Vector3.new(i - 2, 3, -10 - i)))
	end
	t.attack(hero)
	world.run(1.3)
	for model, expected in { [mate] = 100, [safe] = 100, [merchant] = 100, [rival] = 70, [dummies[1]] = 100, [dummies[2]] = 100, [dummies[3]] = 100 } do
		equal(model.Humanoid.Health, expected, model.Name)
		equal(t.fallen(model), expected < 100, `{model.Name} thrown`)
	end
	equal(hero.Character.Humanoid.Health, 100, "himself")
	equal(#t.bursts(hero), 1, "one message")
	equal(t.bursts(hero)[1].target, rival, "about the nearest")
	shield:Destroy()
	world.run(5)
	t.attack(hero)
	world.run(1)
	equal(safe.Humanoid.Health, 70, "the protection is gone: now he is the nearest")
	equal(dummies[1].Humanoid.Health, 100, "and the only one")
end)

scenario("kong gun: walls", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN, EAST } }).Hero
	local foe = world.dummy(Vector3.new(0, 3, 900), true)
	-- What one blow does when the enemy stands at this distance (nil: nowhere near) behind, before or without walls.
	local function blow(distance, ...)
		world.walls = { ... }
		t.stand(hero.Character, ORIGIN, EAST)
		t.stand(foe, if distance then Vector3.new(distance, 3, 0) else Vector3.new(0, 3, 900))
		foe.Humanoid.Health = 100
		local before = #t.bursts(hero)
		t.attack(hero)
		world.run(6.1)
		local told = t.bursts(hero)
		equal(#told - before <= 1, true, "never two messages")
		return foe.Humanoid.Health < 100, told[before + 1]
	end
	local isHurt, told = blow(nil)
	equal(told, nil, "nobody and nothing: silence")
	isHurt, told = blow(nil, { x = 14 })
	equal(told.target, nil, "a wall alone: no target")
	equal(told.id, "KongGun", "what")
	equal(told.from, hero.UserId, "who")
	near((told.way - EAST).Magnitude, 0, 1e-6, "which way")
	near(told.at.X, 14, 1e-6, "on the wall")
	near(told.at.Z, 0, 1e-6, "straight ahead")
	isHurt, told = blow(nil, { x = 20.5 })
	equal(told, nil, "a wall behind the end of the box")
	isHurt, told = blow(nil, { x = 16 }, { x = 9, top = 4 })
	near(told.at.X, 9, 1e-6, "the nearest of two: a crate before the wall")
	isHurt, told = blow(10, { x = 6 })
	equal(isHurt, false, "no damage through a wall")
	equal(told.target, nil, "the wall is hit")
	near(told.at.X, 6, 1e-6, "there")
	isHurt, told = blow(6, { x = 10 })
	equal(isHurt, true, "an enemy before the wall")
	equal(told.target, foe, "one message, about him")
	isHurt, told = blow(10, { x = 6, top = 3.5 })
	equal(isHurt, true, "over a low obstacle")
	isHurt, told = blow(10, { x = 6, top = 5.5 })
	equal(isHurt, false, "not over a higher one")
	isHurt, told = blow(nil, { x = 12, left = 1, right = 3 }) -- a post beside the axis
	equal(told ~= nil and told.at.X == 12 and told.at.Z == 1, true, "the fist meets its edge")
	isHurt, told = blow(nil, { x = 12, left = 3, right = 4 })
	equal(told, nil, "a post that the fist passes by")
	isHurt, told = blow(nil, { x = 12, normal = Vector3.new(-0.5, 0.86, 0) })
	equal(told, nil, "the slope of a hill is not a wall")
	isHurt, told = blow(nil, { x = 12, normal = Vector3.new(-0.8, 0.6, 0) })
	equal(told ~= nil, true, "a steep bank is")
	world.walls = {}
	foe:Destroy()
end)

scenario("kong gun: refused to anybody who is not a free, standing, transformed fighter, and free of charge", {}, function(t)
	local world = t.world
	local service = world.require("AttackService")
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local foe = t.full("Foe", Vector3.new(0, 3, -5))
	local plain = t.full("Plain", Vector3.new(0, 3, -7))
	local body = hero.Character
	local function refused(player, what)
		equal(service.request(player, "KongGun"), false, what)
		t.attack(player)
		equal(player.Character and running(player.Character), nil, what)
		equal(player:GetAttribute("Ready_KongGun"), nil, `{what}: no cooldown`)
		world.run(0.12)
	end
	refused(plain, "not transformed")
	t.press(plain)
	world.run(0.2)
	refused(plain, "in the middle of his 9 seconds")
	world.run(0.8)
	t.service.cancel(plain)
	t.stand(body, ORIGIN)
	world.run(3)
	foe.Character.Humanoid.Health = 100
	t.stand(foe.Character, Vector3.new(0, 3, -5))
	body.Humanoid.Sit = true
	refused(hero, "sitting")
	body.Humanoid.Sit = false
	t.combat.immobilize(body, "test", 0.6)
	refused(hero, "locked")
	world.run(0.6)
	t.combat.ragdoll(body, 0.6)
	refused(hero, "on the ground")
	world.run(0.6)
	body.Humanoid.Health = 0
	refused(hero, "dead")
	hero.Character = nil
	refused(hero, "without a body")
	refused(Mock.new("Player"), "unknown player")
	world.run(1)
	equal(foe.Character.Humanoid.Health, 100, "nobody was hurt")
end)

scenario("kong gun: wrong ids, of every kind", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local service = world.require("AttackService")
	local remote = world.replicated.Transformation.Remotes.Request.OnServerEvent
	local trap = setmetatable({}, { __index = function() error("read") end, __tostring = function() error("read") end })
	local junk = {
		12, 0 / 0, 1 / 0, true, {}, { "KongGun" }, { KongGun = true }, trap, Vector3.zero, Enum.KeyCode.G, hero, hero.Character, print,
		"", " KongGun", "KongGun ", "KongGun\0", "kongGun", "Kong Gun", "Name", "Cooldown", "__index", "__metatable", "1", string.rep("KongGun", 30000),
	}
	for i, id in junk do
		equal(service.request(hero, id), false, `number {i}`)
		remote:Fire(hero, "Attack", id)
		world.run(0.11)
	end
	equal(service.request(hero, nil), false, "nothing")
	remote:Fire(hero, "Attack")
	world.run(0.11)
	for _, action in { "attack", "KongGun", "Attack\0", { "Attack" }, 7 } do
		remote:Fire(hero, action, "KongGun")
		world.run(0.11)
	end
	equal(running(hero.Character), nil, "nothing started")
	equal(service.isBusy(hero), false, "nothing runs")
	equal(next(service.inner.readyAt), nil, "nothing was written")
	equal(hero:GetAttribute("Ready_KongGun"), nil, "no cooldown either")
	remote:Fire(hero, "Attack", "KongGun", Vector3.new(0, 3, -500), t.Config, 1e9) -- what follows the id is not read
	equal(running(hero.Character), "KongGun", "the real one")
end)

scenario("kong gun: flood; a limit of its own; the other requests go on", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local foe = world.dummy(Vector3.new(0, 3, -8), true)
	foe.Humanoid.MaxHealth, foe.Humanoid.Health = 1000, 1000
	local service = world.require("AttackService")
	local request, asked, started, lastStart = service.request, 0, 0, nil
	service.request = function(player, id)
		asked += 1
		return request(player, id)
	end
	local frame = 0
	world.run(20, function()
		frame += 1
		for i = 1, 60 do
			t.attack(hero, if (i + frame // 7) % 2 == 0 then "KongGun" else "Other" .. i) -- changes its id each time
		end
		local _, start = running(hero.Character)
		if start and start ~= lastStart then
			equal(lastStart == nil or start - lastStart >= 6 - 1e-6, true, "never before the cooldown")
			started, lastStart = started + 1, start
		end
		t.stand(foe, Vector3.new(0, 3, -8))
	end)
	equal(asked <= 20 / 0.1 + 1, true, `{asked} requests looked at in 20 s`)
	equal(asked > 100, true, "but they are")
	equal(started >= 2 and started <= 4, true, `{started} attacks`)
	equal(1000 - foe.Humanoid.Health, started * 30, "one blow each")
	service.request = request
	world.run(3)
	for _ = 1, 50 do
		t.attack(hero, "Other")
	end
	t.click(hero)
	equal(hero.Character:GetAttribute("StrikeIndex"), 1, "the basic attack is not blocked by this flood")
	world.run(7)
	for _ = 1, 50 do
		t.click(hero)
	end
	world.run(0.5)
	for _ = 1, 50 do
		t.click(hero)
		t.press(hero, "Nothing")
	end
	world.run(0.3)
	t.attack(hero)
	equal(running(hero.Character), "KongGun", "nor this one by the clicks")
	world.run(0.3)
	t.press(hero)
	equal(t.state(hero), "Normal", "he may end his transformation in the middle")
	equal(running(hero.Character), "KongGun", "until the next step")
	world.step(1 / 60)
	equal(running(hero.Character), nil, "the attack ends with it")
	foe:Destroy()
end)

scenario("kong gun: a body that is carried away before the blow", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local foe = world.dummy(Vector3.new(0, 3, 900), true)
	local function after(moment, places, target)
		world.walls = {}
		t.stand(hero.Character, ORIGIN, EAST)
		t.stand(foe, target)
		foe.Humanoid.Health = 100
		local before = #t.bursts(hero)
		t.attack(hero)
		equal(running(hero.Character), "KongGun", "started")
		world.run(moment)
		for _, place in places do
			hero.Character:PivotTo(look(place, EAST))
			if #places > 1 then
				world.run(0.05)
			end
		end
		world.walls = { { x = target.X + 3 } }
		world.run(0.75 - moment - (if #places > 1 then 0.05 * #places else 0))
		local told = #t.bursts(hero) - before
		t.move(hero.Character, ORIGIN)
		world.run(6.1)
		return foe.Humanoid.Health < 100, told
	end
	local isHurt, told = after(0.65, { ORIGIN + EAST * 18 }, ORIGIN + EAST * 30)
	equal(isHurt, true, "the spring of a fair client: 18 studs")
	isHurt = after(0.65, { ORIGIN + EAST * 33.5 }, ORIGIN + EAST * 40)
	equal(isHurt, true, "33.5 studs: still accepted")
	isHurt, told = after(0.65, { ORIGIN + EAST * 34.5 }, ORIGIN + EAST * 41)
	equal(isHurt, false, "34.5 studs: refused")
	equal(told, 0, "and nobody is told, not even about the wall")
	isHurt, told = after(0.65, { ORIGIN + EAST * 900 }, ORIGIN + EAST * 908)
	equal(isHurt or told > 0, false, "the other end of the island")
	isHurt, told = after(0.65, { ORIGIN + Vector3.new(0, 60, 0) }, ORIGIN + Vector3.new(8, 60, 0))
	equal(isHurt or told > 0, false, "up in the air counts too")
	isHurt = after(0.2, { ORIGIN + EAST * 500, ORIGIN }, ORIGIN + EAST * 8)
	equal(isHurt, true, "only the moment of the blow counts")
	for _, broken in { Vector3.one * (0 / 0), Vector3.one * (1 / 0) } do
		t.stand(hero.Character, ORIGIN, EAST)
		t.stand(foe, ORIGIN + EAST * 8)
		foe.Humanoid.Health = 100
		t.attack(hero)
		world.run(0.65)
		for _, part in hero.Character:GetChildren() do
			if part:IsA("BasePart") then
				part.CFrame = roblox.CFrame.new(broken)
			end
		end
		world.run(0.2)
		equal(running(hero.Character), nil, "not a place: stopped")
		for _, part in hero.Character:GetChildren() do
			if part:IsA("BasePart") then
				part.CFrame = roblox.CFrame.new(ORIGIN)
			end
		end
		world.run(6.1)
		equal(foe.Humanoid.Health, 100, "and harmless")
	end
	world.walls = {}
	foe:Destroy()
end)

scenario("kong gun: stopped before the blow, or after it", {}, function(t)
	local world = t.world
	local service = world.require("AttackService")
	for cause, stop in {
		death = function(hero)
			hero.Character.Humanoid.Health = 0
		end,
		leaving = function(hero)
			world.leave(hero)
		end,
		respawn = function(hero)
			t.watch(world.spawn(hero, Vector3.new(0, 3, 50)))
		end,
		["end of the transformation"] = function(hero)
			t.service.cancel(hero)
		end,
		["empty gauge"] = function(hero)
			t.gauges.set(hero, 0)
		end,
		lock = function(hero)
			t.combat.immobilize(hero.Character, "test", 0.1)
		end,
		ragdoll = function(hero)
			t.combat.ragdoll(hero.Character, 0.1)
		end,
		seat = function(hero)
			hero.Character.Humanoid.Sit = true
			world.step(1 / 60)
			hero.Character.Humanoid.Sit = false
		end,
		void = function(hero)
			hero.Character:Destroy()
		end,
	} do
		for _, moment in { 0.05, 0.6, 0.9 } do
			local hero = t.fighters({ [cause] = { ORIGIN } })[cause]
			local foe = t.join("Foe of " .. cause, Vector3.new(0, 3, -9))
			local body = hero.Character
			local start = world.now
			t.attack(hero)
			equal(running(body), "KongGun", cause)
			world.run(moment)
			stop(hero)
			world.step(1 / 60)
			local what = `{cause} at {moment}`
			equal(running(body), nil, `{what}: over`)
			equal(body:GetAttribute("AttackStart"), nil, `{what}: over`)
			equal(service.isBusy(hero), false, `{what}: over`)
			world.run(1)
			equal(foe.Character.Humanoid.Health, if moment < 0.72 then 100 else 70, `{what}: a blow that had not landed is lost`)
			equal(#t.bursts(foe), if moment < 0.72 then 0 else 1, `{what}: and nobody is told`)
			if hero.Parent then
				equal(hero:GetAttribute("Ready_KongGun"), start + 6, `{what}: it costs its cooldown all the same`)
				if t.state(hero) == "Transformed" then
					t.attack(hero)
					equal(running(body), nil, `{what}: not yet`)
					world.run(start + 6.01 - world.now)
					t.attack(hero)
					equal(running(body), "KongGun", `{what}: then as before`)
				end
				world.leave(hero)
			end
			world.leave(foe)
		end
	end
end)

scenario("kong gun: dying does not give the cooldown back, a new player has none", {}, function(t)
	local world = t.world
	local rules = t.Config.Attacks.KongGun
	local cooldown = rules.Cooldown
	rules.Cooldown = 30 -- longer than a new transformation
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local start = world.now
	t.attack(hero)
	world.run(1)
	t.watch(world.spawn(hero, ORIGIN))
	t.gauges.set(hero, 528)
	t.press(hero)
	world.run(9.1)
	equal(t.state(hero), "Transformed", "again")
	t.attack(hero)
	equal(running(hero.Character), nil, "still waiting")
	world.run(start + 30.01 - world.now)
	t.attack(hero)
	equal(running(hero.Character), "KongGun", "after 30 s")
	world.leave(hero)
	local again = t.fighters({ Hero = { ORIGIN } }).Hero
	t.attack(again)
	equal(running(again.Character), "KongGun", "nothing kept from somebody who left")
	rules.Cooldown = cooldown
end)

scenario("kong gun and basic attack: a hit goes on with it, no hit during it, a click kept for its end", {}, function(t)
	local world = t.world
	local service, strikes = world.require("AttackService"), world.require("StrikeService")
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local foe = world.dummy(Vector3.new(0, 3, -9), true)
	local body = hero.Character
	local function ready()
		world.run(7)
		foe.Humanoid.Health = 100
		t.stand(foe, Vector3.new(0, 3, -9))
	end
	-- after the blow of the hit: at once
	t.click(hero)
	world.run(0.25)
	t.click(hero) -- kept for the second hit
	equal(foe.Humanoid.Health, 95, "first hit")
	local start = world.now
	t.attack(hero)
	equal(running(body), "KongGun", "goes on with it")
	equal(body:GetAttribute("AttackStart") or 0, start, "at once")
	equal(body:GetAttribute("StrikeStart") or body:GetAttribute("StrikeIndex"), nil, "the series is over")
	world.run(0.3)
	equal(body:GetAttribute("StrikeIndex"), nil, "the kept click is forgotten")
	equal(strikes.request(hero), false, "no hit meanwhile")
	world.run(start + 0.98 - world.now)
	equal(foe.Humanoid.Health, 65, "only the attack struck")
	equal(strikes.request(hero), false, "0.27 s before the end: lost")
	world.run(start + 1.02 - world.now)
	equal(strikes.request(hero), true, "0.23 s before the end: kept")
	equal(body:GetAttribute("StrikeIndex"), nil, "but not before the end")
	world.run(start + 1.27 - world.now)
	equal(body:GetAttribute("StrikeIndex"), 1, "a new series")
	near(body:GetAttribute("StrikeStart"), start + 1.25, 1e-6, "exactly at the end")
	-- before the blow of the hit: that one lands first
	ready()
	t.click(hero)
	start = world.now
	world.run(0.05)
	equal(service.request(hero, "KongGun"), true, "accepted")
	equal(running(body), nil, "waits for the blow")
	equal(hero:GetAttribute("Ready_KongGun") < world.now, true, "not paid yet")
	equal(service.isBusy(hero), true, "busy already")
	equal(service.request(hero, "KongGun"), false, "once")
	equal(strikes.request(hero), false, "no other hit in between")
	world.run(0.2)
	equal(foe.Humanoid.Health, 95, "the blow of the hit")
	equal(running(body), "KongGun", "then the attack")
	near(body:GetAttribute("AttackStart"), start + 0.17, 2 / 60 + 1e-6, "right after it")
	equal(hero:GetAttribute("Ready_KongGun"), body:GetAttribute("AttackStart") + 6, "paid from there")
	equal(body:GetAttribute("StrikeIndex"), nil, "no hit any more")
	world.run(0.75)
	equal(foe.Humanoid.Health, 65, "and its blow")
	-- a late frame: the blow of the hit is due when the request is read
	ready()
	t.click(hero)
	world.run(0.1)
	world.now += 2
	t.click(hero)
	t.attack(hero)
	world.step(1 / 60)
	equal(foe.Humanoid.Health, 95, "it is not erased")
	world.step(1 / 60)
	equal(running(body), "KongGun", "and the attack follows")
	near(body:GetAttribute("AttackStart"), world.now, 2 / 60 + 1e-6, "from now")
	world.run(0.75)
	equal(foe.Humanoid.Health, 65, "one hit, one attack")
	-- stopped while it waits
	ready()
	t.click(hero)
	world.run(0.05)
	t.attack(hero)
	t.combat.immobilize(body, "test", 0.3)
	world.run(1.5)
	equal(running(body), nil, "never started")
	equal(foe.Humanoid.Health, 100, "nothing landed")
	equal(hero:GetAttribute("Ready_KongGun") < world.now, true, "and nothing to pay")
	t.attack(hero)
	equal(running(body), "KongGun", "it can be asked again")
	-- interrupted: the basic attack is not free sooner
	world.run(0.3)
	start = body:GetAttribute("AttackStart")
	t.combat.immobilize(body, "test", 0.1)
	world.run(0.2)
	equal(t.combat.canAct(body), true, "free")
	equal(strikes.request(hero), false, "but a hit has to wait")
	world.run(start + 1.26 - world.now)
	equal(strikes.request(hero), true, "until the attack would have been over")
	foe:Destroy()
end)

scenario("kong gun: the server hangs", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local foe = t.join("Foe", Vector3.new(0, 3, -9)).Character
	t.attack(hero)
	world.run(0.3)
	world.step(4)
	equal(foe.Humanoid.Health, 70, "the blow lands late")
	equal(t.fallen(foe), true, "and throws")
	equal(running(hero.Character), nil, "over in the same step")
	world.run(1)
	equal(foe.Humanoid.Health, 70, "once")
	world.run(6)
	t.stand(foe, Vector3.new(0, 3, -9))
	foe.Humanoid.Health = 100
	t.attack(hero)
	world.run(0.3)
	world.now += 7 -- the cooldown is over too; the requests of a late frame are read before its step
	t.attack(hero)
	world.step(1 / 60)
	equal(foe.Humanoid.Health, 70, "a new request does not take the place of the blow that is due")
	world.run(6)
	t.stand(foe, Vector3.new(0, 3, -9))
	foe.Humanoid.Health = 100
	t.attack(hero)
	world.run(0.3)
	t.combat.immobilize(hero.Character, "test", 9)
	world.step(4)
	equal(foe.Humanoid.Health, 100, "locked before the long frame: lost")
	t.combat.release(hero.Character, "test")
end)

scenario("kong gun: several attackers", {}, function(t)
	local world = t.world
	local list = t.fighters({ One = { ORIGIN }, Two = { Vector3.new(0, 3, -24), -NORTH }, Three = { Vector3.new(12, 3, -12), -EAST } })
	local hurt = t.join("Foe", Vector3.new(0, 3, -12))
	local foe = hurt.Character
	t.attack(list.Three)
	world.now += 0.001
	t.attack(list.One)
	t.attack(list.Two)
	world.run(0.74)
	equal(foe.Humanoid.Health, 10, "each one hurts him")
	local speed = foe.HumanoidRootPart.AssemblyLinearVelocity
	near(speed.X, -t.Config.Attacks.KongGun.Throw, 15, "thrown by the first")
	near(speed.Z, 0, 1e-3, "only by him")
	equal(#t.bursts(hurt), 3, "three blows told")
	for _, message in t.bursts(hurt) do
		equal(message.target, foe, "about him")
	end
	world.run(8)
	-- against each other: the faster one wins, even when both are due in the same step
	t.stand(foe, Vector3.new(300, 3, 0))
	t.stand(list.One.Character, ORIGIN)
	t.stand(list.Two.Character, Vector3.new(0, 3, -9), -NORTH)
	t.attack(list.Two)
	world.now += 0.001
	t.attack(list.One)
	world.run(0.74)
	equal(list.One.Character.Humanoid.Health, 70, "the first request wins")
	equal(list.Two.Character.Humanoid.Health, 100, "the other blow is stopped")
	equal(running(list.One.Character), nil, "and his attack with it")
	equal(running(list.Two.Character), "KongGun", "the winner goes on")
	world.run(8)
	-- a basic hit stops an attack that has not struck yet
	list.One.Character.Humanoid.Health = 100
	t.stand(list.One.Character, ORIGIN)
	t.stand(list.Two.Character, Vector3.new(0, 3, -9), -NORTH)
	t.attack(list.One)
	world.run(0.3)
	t.click(list.Two)
	world.run(1)
	equal(running(list.One.Character), nil, "stopped by a basic hit")
	equal(list.Two.Character.Humanoid.Health, 100, "nothing landed")
end)

scenario("kong gun: nobody is locked for ever, whoever attacks and with what", {}, function(t)
	local world = t.world
	local rules = t.Config.Attacks.KongGun
	local cooldown = rules.Cooldown
	rules.Cooldown = 1.3 -- as if a crowd took turns
	local places = {
		One = { ORIGIN }, Two = { Vector3.new(0, 3, -18), -NORTH }, Three = { Vector3.new(9, 3, -9), -EAST }, Four = { Vector3.new(-9, 3, -9), EAST },
	}
	local list = t.fighters(places)
	-- each one stays out of reach of the others' boxes only because they are of the same team
	local red = Mock.new("Team")
	for _, player in list do
		player.Team, player.Neutral = red, false
	end
	local foe = world.dummy(Vector3.new(0, 3, -9))
	foe.Humanoid.MaxHealth, foe.Humanoid.Health = 1e9, 1e9
	t.watch(foe)
	local throws, downSince, upSince, longestDown, longestStuck, stuck = {}, nil, nil, 0, 0, 0
	local shortestPause = math.huge
	local wasFree = true
	world.run(60, function()
		for name, player in list do
			if name == "One" or name == "Two" then
				t.attack(player)
			else
				t.click(player)
			end
			t.stand(player.Character, places[name][1], places[name][2])
		end
		if not t.held(foe) then
			t.stand(foe, Vector3.new(0, 3, -9)) -- the worst corner: he cannot even fly away
		end
		if t.fallen(foe) then
			if not downSince then
				table.insert(throws, world.now)
				downSince = world.now
			end
			longestDown = math.max(longestDown, world.now - downSince)
		else
			downSince = nil
		end
		local isFree = t.combat.canAct(foe)
		stuck = if isFree then 0 else stuck + 1 / 60
		longestStuck = math.max(longestStuck, stuck)
		if isFree and not wasFree then
			upSince = world.now
		elseif wasFree and not isFree and upSince then
			shortestPause = math.min(shortestPause, world.now - upSince)
		end
		wasFree = isFree
	end)
	equal(#throws >= 8, true, `thrown {#throws} times`)
	near(longestDown, 2, 2 / 60, "never longer on the ground than one throw lasts")
	equal(longestStuck <= 2 + 2 + 3 / 60, true, `held, then thrown: {longestStuck} s at the very most`)
	equal(shortestPause >= 0.3 - 2 / 60, true, `always a pause on his feet: {shortestPause} s`)
	rules.Cooldown = cooldown
	-- Thrown by Kong Gun: 1.5 s on his feet before any hold or throw, wherever the series of the other one falls.
	for offset = -1.5, 0.6, 0.3 do -- start of his series, from the blow of Kong Gun
		for _, isWhole in { true, false } do -- with or without its last hit
			for _, player in list do
				t.gauges.set(player, 528)
			end
			world.run(8)
			foe.Humanoid.Health = 1000
			local blowAt = world.now + 2.5
			local thrownAt, caughtAt, hits
			world.run(10, function()
				t.stand(list.One.Character, ORIGIN)
				t.stand(list.Two.Character, Vector3.new(0, 3, -18), -NORTH)
				if not t.held(foe) then
					t.stand(foe, Vector3.new(0, 3, -9))
				end
				if world.now >= blowAt - rules.At and world.now < blowAt then
					t.attack(list.One)
				end
				if world.now >= blowAt + offset and (isWhole or list.Two.Character:GetAttribute("StrikeIndex") ~= 3) then
					t.click(list.Two)
				end
				if not thrownAt and foe.Humanoid.Health <= 970 and t.fallen(foe) then
					thrownAt, hits = world.now, #t.impacts(list.Two)
				end
				local since = if thrownAt then world.now - thrownAt else 0
				if not caughtAt and (t.held(foe) or (since > 2.1 and t.fallen(foe))) and thrownAt then
					caughtAt = since
				end
			end)
			local what = `series at {offset}, {if isWhole then "whole" else "without its last hit"}`
			near(thrownAt, blowAt, 3 / 60, `{what}: thrown by Kong Gun`)
			equal(#t.impacts(list.Two) - hits > 3, true, `{what}: hurt all the same`)
			equal(caughtAt ~= nil, true, `{what}: in the end it starts again`)
			equal(caughtAt >= 3.5 - 1e-6, true, `{what}: neither held nor thrown before 3.5 s: {caughtAt}`)
		end
	end
end)

scenario("kong gun after the last basic hit of somebody else: hurt, not thrown again while FreeTime runs", {}, function(t)
	local world = t.world
	local list = t.fighters({ One = { ORIGIN }, Two = { Vector3.new(0, 3, -30), -NORTH } })
	local foe = world.dummy(Vector3.new(0, 3, -9))
	foe.Humanoid.Health = 1000
	t.watch(foe)
	local thrownAt, speeds = nil, {}
	local began = world.now
	t.click(list.One)
	world.run(3, function()
		t.click(list.One)
		if not thrownAt and t.fallen(foe) then
			thrownAt = world.now
			t.stand(list.One.Character, Vector3.new(300, 3, 0))
			t.attack(list.Two) -- lands 0.72 s later
			t.stand(list.Two.Character, Vector3.new(0, 3, -30), -NORTH)
		end
		if thrownAt and world.now - thrownAt < 1.15 then
			t.stand(foe, Vector3.new(0, 3, -15))
			equal(t.fallen(foe), true, "lies there")
		elseif thrownAt and world.now - thrownAt < 1.3 and world.now - thrownAt > 1.22 then
			equal(t.fallen(foe), false, "up after 1.2 s: this blow added nothing")
		end
	end)
	near(foe.Humanoid.Health, 1000 - 24 - 30, 1e-6, "hurt by both")
	equal(#t.bursts(list.Two), 1, "and it is told")
end)

scenario("kong gun: under the lock of an aura, and a fighter in his own 9 seconds", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local aura = t.full("Aura", Vector3.new(0, 3, -44))
	local foe = t.join("Foe", Vector3.new(0, 3, -12)).Character
	local began = world.now
	t.press(aura)
	world.run(0.5)
	equal(t.held(foe), true, "locked by the aura")
	local place = t.place(foe)
	t.attack(hero)
	world.run(1)
	equal(foe.Humanoid.Health, 65, "hurt")
	equal(t.held(foe) and not t.fallen(foe), true, "still locked")
	near((t.place(foe) - place).Magnitude, 0, 1e-3, "in his place")
	world.run(began + 9.05 - world.now)
	equal(t.fallen(foe), true, "thrown by the shockwave")
	world.run(3)
	t.service.cancel(aura)
	t.gauges.set(aura, 528)
	t.stand(foe, Vector3.new(300, 3, 0))
	t.stand(aura.Character, Vector3.new(0, 3, -9))
	t.stand(hero.Character, ORIGIN)
	hero.Character.Humanoid.Health, aura.Character.Humanoid.Health = 100, 100
	began = world.now
	t.press(aura)
	t.service.inner.sessions[aura].caught[hero.Character] = false -- already passed by: this aura leaves him alone
	t.attack(hero)
	world.run(1.3)
	equal(aura.Character.Humanoid.Health, 70, "he can be hurt")
	equal(t.fallen(aura.Character), false, "but stands firm")
	equal(t.state(aura), "Transforming", "and goes on")
	equal(t.bursts(hero)[2].target, aura.Character, "the blow is told")
	world.run(began + 9.02 - world.now)
	equal(t.state(aura), "Transformed", "done after 9 s")
	equal(t.combat.canAct(aura.Character), true, "free at once")
end)

scenario("kong gun: who hears about it", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local foe = t.join("Foe", Vector3.new(0, 3, -10))
	local near_, far = t.join("Near", Vector3.new(0, 3, -308)), t.join("Far", Vector3.new(0, 3, -310.5))
	t.attack(hero)
	world.run(1.3)
	equal(#t.bursts(hero) + #t.bursts(foe) + #t.bursts(near_), 3, "those within 300 studs")
	equal(#t.bursts(far), 0, "not the others")
end)

scenario("kong gun: an error in one blow does not stop the others", { warnings = 1 }, function(t)
	local world = t.world
	local list = t.fighters({ One = { ORIGIN }, Two = { Vector3.new(300, 3, 0) } })
	local first, second = t.join("First", Vector3.new(0, 3, -6)).Character, t.join("Second", Vector3.new(300, 3, -6)).Character
	local deal = t.damage.deal
	t.damage.deal = function(hit)
		if hit.target == first then
			error("broken on purpose")
		end
		return deal(hit)
	end
	t.attack(list.One)
	t.attack(list.Two)
	world.run(1.3)
	t.damage.deal = deal
	equal(second.Humanoid.Health, 70, "the other blow lands")
	equal(running(list.One.Character), nil, "his own attack ends as usual")
	world.run(5)
	t.attack(list.One)
	world.run(0.75)
	equal(first.Humanoid.Health, 70, "and the next one lands")
end)

scenario("special attacks: another row in the two tables is enough", {}, function(t)
	local world = t.world
	local service = world.require("AttackService")
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local struck, start = {}, nil
	t.Config.Attacks.Test = { Name = "Test", Order = 2, Cooldown = 3, Length = 1, MaxTravel = 10 }
	t.attack(hero, "Test")
	equal(running(hero.Character), nil, "rules without a move: refused, without an error")
	service.moves.Test = {
		times = { 0.2, 0.25, 0.8 },
		strike = function(player, body, now, tell)
			table.insert(struck, now - start)
			tell(body.root.Position, NORTH)
		end,
	}
	world.run(0.2)
	start = world.now
	t.attack(hero, "Test")
	equal(running(hero.Character), "Test", "its own name")
	equal(hero:GetAttribute("Ready_Test"), start + 3, "its own cooldown")
	world.run(0.15)
	t.attack(hero)
	equal(running(hero.Character), "Test", "one attack at a time")
	world.run(1)
	for i, at in { 0.2, 0.25, 0.8 } do
		near(struck[i], at, 1 / 60 + 1e-6, `blow {i}`)
	end
	equal(#struck, 3, "each once")
	equal(t.bursts(hero)[3].id, "Test", "told under its name")
	t.attack(hero)
	equal(running(hero.Character), "KongGun", "the other one has its own cooldown")
	world.run(1.3)
	t.attack(hero, "Test")
	equal(running(hero.Character), nil, "not ready")
	world.run(start + 3.01 - world.now)
	start = world.now
	t.attack(hero, "Test")
	equal(running(hero.Character), "Test", "ready")
	struck = {}
	world.step(0.5)
	equal(#struck, 2, "a long frame gives the blows that are due, no more")
	service.moves.Gone = service.moves.Test
	t.Config.Attacks.Test, service.moves.Test = nil, nil
	world.run(1)
	t.attack(hero, "Gone")
	equal(running(hero.Character), nil, "a move without rules: refused too")
end)

-- Tools -----------------------------------------------------------------------------------------------------------------------

scenario("tools: in the bag once the 9 seconds are over, in order, once", {}, function(t)
	local world = t.world
	local place = world.replicated.Transformation.Tools
	equal(place:FindFirstChild("Kong Gun") ~= nil, true, "the tool exists under the name of the attack")
	t.Config.Attacks.Last = { Name = "A last one", Order = 9 }
	t.Config.Attacks.First = { Name = "Z first one", Order = 0 }
	for _, name in { "B unknown", "A last one", "A unknown", "Z first one" } do
		local tool = Mock.new("Tool")
		tool.Name, tool.Parent = name, place
	end
	local script = Mock.new("Folder")
	script.Parent = place -- not a tool
	local hero, other = t.full("Hero", Vector3.new(0, 3, 0)), t.join("Other", Vector3.new(300, 3, 0))
	local bag = hero.Backpack
	local own = Mock.new("Tool")
	own.Name, own.Parent = "Own", bag
	equal(tools(hero), "Own", "nothing before")
	t.press(hero)
	world.run(8.9, function()
		equal(tools(hero), "Own", "nor during the 9 seconds")
	end)
	world.run(0.15)
	local all = "Own,Z first one,Kong Gun,A last one,A unknown,B unknown"
	equal(t.state(hero), "Transformed", "over")
	equal(tools(hero), all, "after what he had, in order, the unknown ones last")
	world.run(5)
	equal(tools(hero), all, "once")
	equal(tools(other), "", "nobody else")
	equal(#place:GetChildren(), 6, "the models stay")
	equal(bag["Kong Gun"] ~= place["Kong Gun"], true, "copies")
	t.press(hero)
	equal(tools(hero), "Own", "taken back at once, his own stays")
	t.gauges.set(hero, 528)
	world.run(1)
	t.press(hero)
	world.run(9.1)
	equal(tools(hero), all, "again, without a double")
	own:Destroy()
end)

scenario("tools: nothing left, whatever ends the transformation and wherever they are", {}, function(t)
	local world = t.world
	local thief = t.join("Thief", Vector3.new(300, 3, 0))
	local places = {
		bag = function() end,
		hand = function(tool, hero)
			tool.Parent = hero.Character
		end,
		ground = function(tool)
			tool.Parent = world.workspace
		end,
		["bag of somebody else"] = function(tool)
			tool.Parent = thief.Backpack
		end,
		["hand of somebody else"] = function(tool)
			tool.Parent = thief.Character
		end,
		nowhere = function(tool)
			tool.Parent = nil
		end,
		destroyed = function(tool)
			tool:Destroy()
		end,
	}
	local ends = {
		press = function(hero)
			t.press(hero)
		end,
		["empty gauge"] = function(hero)
			t.gauges.set(hero, 0)
		end,
		death = function(hero)
			hero.Character.Humanoid.Health = 0
		end,
		respawn = function(hero)
			t.watch(world.spawn(hero, ORIGIN))
		end,
		leaving = function(hero)
			world.leave(hero)
		end,
		void = function(hero)
			hero.Character:Destroy()
		end,
	}
	for where, put in places do
		for why, stop in ends do
			local hero = t.fighters({ [why] = { ORIGIN } })[why]
			local tool = hero.Backpack["Kong Gun"]
			put(tool, hero)
			world.run(0.3)
			stop(hero)
			world.step(1 / 60)
			local what = `{where}, {why}`
			equal(data[tool].destroyed, true, what)
			equal(tools(hero) .. tools(thief), "", what)
			for _, item in world.workspace:GetDescendants() do
				equal(item:IsA("Tool"), false, what)
			end
			if hero.Parent then
				world.leave(hero)
			end
		end
	end
end)

scenario("tools: a lock puts them back in the bag; the attack needs none in the hand", {}, function(t)
	local world = t.world
	local hero = t.fighters({ Hero = { ORIGIN } }).Hero
	local tool = hero.Backpack["Kong Gun"]
	tool.Parent = hero.Character
	t.combat.immobilize(hero.Character, "test", 0.5)
	world.run(0.1)
	equal(tool.Parent, hero.Backpack, "in the bag")
	tool.Parent = hero.Character -- his client takes it again, and asks
	t.attack(hero)
	equal(running(hero.Character), nil, "locked: refused, tool or not")
	world.run(0.6)
	t.attack(hero)
	equal(running(hero.Character), "KongGun", "free: accepted, the tool is only a button")
	world.run(1.3)
	t.restored()
end)

scenario("tools: without the folder, or without a bag", { warnings = 1 }, function(t)
	local world = t.world
	local hero = t.full("Hero", Vector3.new(0, 3, 0))
	hero.Backpack:Destroy()
	t.press(hero)
	world.run(9.1)
	equal(t.state(hero), "Transformed", "no bag: transformed all the same")
	t.press(hero)
	world.replicated.Transformation.Tools:Destroy()
	for i = 1, 2 do
		local other = t.full("Other" .. i, Vector3.new(300 * i, 3, 0))
		t.press(other)
		world.run(9.1)
		equal(t.state(other), "Transformed", "no folder: transformed all the same, one warning in all")
		t.attack(other)
		equal(running(other.Character), "KongGun", "and the attack works")
	end
end)

scenario("remotes: made again if somebody removed them", { noRemotes = true }, function(t)
	for _, name in { "Request", "Notice", "Impact", "AttackImpact" } do
		equal(t.world.replicated.Transformation.Remotes[name]:IsA("RemoteEvent"), true, name)
	end
end)

scenario("special attacks: chaos, 6 fighters and 2 dummies, 4 minutes of everything", {}, function(t)
	local world = t.world
	local crowd, count = {}, 0
	local service = world.require("AttackService")
	local function place()
		return Vector3.new(random.next() * 50, 3, random.next() * 50)
	end
	local function newcomer()
		count += 1
		return t.full("F" .. count, place(), count % 2 == 0)
	end
	for i = 1, 6 do
		crowd[i] = newcomer()
	end
	for _ = 1, 2 do
		local dummy = world.dummy(place())
		dummy.Humanoid.MaxHealth, dummy.Humanoid.Health = 1e6, 1e6
		t.watch(dummy)
	end
	world.walls = { { x = 25, left = 10, right = 20 } }
	local lastStart, lastBody, started, struck, walls = {}, {}, 0, 0, 0
	local junk = { 1, true, {}, "Other", "", 0 / 0 }
	for tick = 1, 240 * 60 do
		for _, player in crowd do
			if random.next() < 0.2 then
				t.click(player)
			end
			if random.next() < 0.1 then
				t.attack(player)
			end
			if random.next() < 0.03 then
				t.attack(player, junk[math.floor(random.next() * #junk) + 1])
			end
			local tool = player:FindFirstChildOfClass("Backpack"):FindFirstChildOfClass("Tool")
			if tool and random.next() < 0.02 then
				tool.Parent = if random.next() < 0.5 then player.Character else world.workspace
			end
			if random.next() < 0.03 and t.combat.canAct(player.Character) then
				local aim = crowd[math.floor(random.next() * 6) + 1].Character
				local way = aim.HumanoidRootPart.Position - player.Character.HumanoidRootPart.Position
				way = Vector3.new(way.X, 0, way.Z)
				if way.Magnitude > 1 then
					t.stand(player.Character, player.Character.HumanoidRootPart.Position, way.Unit)
					data[player.Character].walk = way.Unit * 16
				end
			end
		end
		if random.next() < 0.03 then
			local i = math.floor(random.next() * 6) + 1
			local player, dice = crowd[i], random.next()
			local character = player.Character
			if dice < 0.3 then
				if t.state(player) == "Normal" then
					t.gauges.set(player, 528)
					t.press(player)
				end
			elseif dice < 0.31 then
				t.unwatch(character)
				t.watch(world.spawn(player, place(), random.next() < 0.5))
			elseif dice < 0.32 then
				t.unwatch(character)
				world.leave(player)
				crowd[i] = newcomer()
			elseif dice < 0.34 then
				t.service.cancel(player)
			elseif dice < 0.5 then
				t.stand(character, place())
			elseif character.Humanoid.Health > 0 then
				character.Humanoid.Health = 100
			end
		end
		world.step(1 / 60)
		for _, player in crowd do
			local character = player.Character
			local id, start = running(character)
			equal(id == nil, start == nil, "both or none")
			if start then
				equal(t.state(player) == "Transformed" and t.combat.canAct(character), true, "only free fighters attack")
				equal(character:GetAttribute("StrikeStart"), nil, "one thing at a time")
				equal(service.isBusy(player), true, "busy")
				equal(world.now - start < 1.25 + 1 / 60, true, "not longer than it lasts")
				if lastStart[player] ~= start then
					equal(start - (lastStart[player] or -math.huge) >= 6 - 1e-6, true, "cooldown")
					lastStart[player], started = start, started + 1
				end
			end
			if t.state(player) == "Transformed" then
				equal(#world.require("ToolService").inner.given[player], 1, "his tool")
			else
				equal(tools(player), "", "no tool without the transformation")
			end
			if character.Humanoid.Health <= 0 and random.next() < 0.02 then
				t.unwatch(character)
				t.watch(world.spawn(player, place(), random.next() < 0.5))
			end
		end
		for _, model in world.workspace:GetChildren() do
			if not model:IsA("Model") then
				continue
			end
			local held, fallen = t.held(model), t.fallen(model)
			equal(held and fallen, false, "never locked and thrown at once")
			equal(model.HumanoidRootPart.Anchored, held, "anchored exactly while locked")
			if tick % 20 == 0 and model.Humanoid.Health > 0 and not held and not fallen then
				if not model:GetAttribute("StrikeStart") and not running(model) and not model:FindFirstChildOfClass("Tool") then
					t.check(model)
				end
			end
		end
	end
	for _, message in data[world.replicated.Transformation.Remotes.AttackImpact].sent do
		equal(message[6], message[5] ~= nil, "an enemy or a wall is said apart")
		struck += if message[5] then 1 else 0
		walls += if message[5] then 0 else 1
	end
	for _, player in world.players:GetPlayers() do -- what he holds is not one of his first values
		t.service.cancel(player)
	end
	equal(started > 60 and struck > 60 and walls > 5, true, `the chaos really did something: {started} attacks, {struck} hits, {walls} walls`)
end)

print(`{done - failed} of {done} scenarios passed`)
if failed > 0 then
	process.exit(1)
end
