-- Plays a film outside Roblox as the local player sees it, and writes every frame and every sound (see film.sh).
--   lune run tools/preview_film/dump.luau <out.json> <transformation|demo|kong> [fps] [from] [to]
-- The real Controller, View, CameraRig, Input, Lunge, Dash, Motion, Sounds, Rig, AvatarPose and Fx run together, in their real order.
-- Three mocks carry them: the client (tests/client_mock), the body (tools/preview/mock) and the effects (tests/fx_mock).
-- What Roblox and the server would do is done here in a simple way: a humanoid that walks and jumps, a server that answers the
-- clicks with the rules of Config.Strike, and dolls that are locked, pushed and thrown.
-- A story made of takes ("kong") is one single game from which pieces are shown; between two of them everybody goes back to his place, unseen.
-- There, the real StrikeService, AttackService, Attacks/KongGun, Blows and DamageService answer, and the attack is chosen with the real tool of the
-- inventory bar. The dolls are moved by this file, from the speed and the time that the server gives (Throw, Lift, RagdollTime of Config).
-- Variables: YAW, PITCH, ZOOM (the player's own camera in the transformation), QUALITY (1 to 3), SEED, PING (seconds, both ways).
local fs = require("@lune/fs")
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local serde = require("@lune/serde")
local Body = require("../preview/mock")
local Client = require("../../tests/client_mock")
local Effects = require("../../tests/fx_mock")
local Stories = require("./stories")

local function setting(name: string, default: number): number
	return tonumber(process.env[name]) or default
end
local out, title, fps = process.args[1], process.args[2], tonumber(process.args[3]) or 30
local story = assert(Stories[title], "unknown film " .. tostring(title))(setting)
local from, to = tonumber(process.args[4]) or 0, math.min(tonumber(process.args[5]) or story.length, story.length)
local Vector3, CFrame, Enum = roblox.Vector3, Client.CFrame, Client.Enum -- its lookAt is the one of Roblox, lune mirrors it
local FEET = 3 -- height of the root part
local GRAVITY, JUMP = 196.2, 53 -- studs/s2, studs/s: 7.2 studs high, as by default
local FLAT = Vector3.new(1, 0, 1)
math.randomseed(setting("SEED", 5)) -- the small differences of pitch of Sounds.luau

-- The three worlds --------------------------------------------------------------------------------------------------------
local skeleton = process.env.FIGHTER_SKELETON or "/tmp/claude-0/s/791550625914/scratchpad/work/assets/skeleton.json"
local load = Body.load("src/ReplicatedStorage/Transformation")
local fighter, info = Body.fighter(skeleton, {})
local contour = fighter:FindFirstChild("Ink_Limbs") -- the effects light it up
contour.Color, contour.Material = roblox.Color3.fromRGB(22, 13, 16), roblox.Enum.Material.SmoothPlastic
local avatar, avatarParts = Body.avatar("Motor6D", CFrame.new(0, FEET, 0))
local stand = Body.character(CFrame.new(0, FEET, 0)) -- what the body follows
local wall = { z = -1e6, half = 0, top = 0, color = roblox.Color3.fromRGB(168, 140, 118) } -- faces +Z
for key, value in story.wall or {} do
	wall[key] = value
end
local world = Effects.world({ seed = setting("SEED", 5), wall = wall })
world.import(false)
rawset(world.workspace.Terrain, "GetMaterialColor", function()
	return roblox.Color3.fromRGB(214, 196, 150) -- sand
end)

local client, body
local lens = nil -- { CFrame, FieldOfView }: films from somewhere else than the eyes of the player, who keeps his own camera
local function look() -- the camera of this instant, for the effects and for the body, which moves less often when it is far
	local eye = lens or client.camera
	world.camera.CFrame, world.camera.FieldOfView = eye.CFrame, eye.FieldOfView
	Body.workspace.CurrentCamera.CFrame = eye.CFrame
end
client = Client.client({
	AvatarPose = { new = function()
		return load("AvatarPose").new(avatar)
	end },
	Rig = { new = function()
		body = assert(load("Rig").new(fighter, stand), table.concat(Body.warnings, "\n"))
		return body
	end },
	Fx = { new = function(context)
		look()
		local fx = world.Fx.new({ character = world.character, root = world.root, rig = nil, isLocal = context.isLocal, quality = context.quality })
		return setmetatable({}, { __index = function(_, name) -- each method, whatever it is called
			return function(_, ...)
				look()
				return fx[name](fx, ...)
			end
		end })
	end },
})
local Config, Timeline = client.module("Config"), client.module("Timeline")
Config.Sound.FileId = 1 -- any: the real module then plays
Client.make("Model", Config.FighterName, client.shared)
local player = client.player
player.UserId = 1
player:SetAttribute("VfxQ", setting("QUALITY", 3))
local character = client.character(player)
local root, humanoid = character.HumanoidRootPart, character.Humanoid
humanoid.CameraOffset = Vector3.zero

-- Every sound that the real module plays: what, when, and then how loud and where at each step -----------------------------------
local now = 0 -- of the film: 0 is its first picture
local made, sounds, ears = {}, {}, {}
local newInstance = Client.Instance.new
Client.Instance.new = function(class: string)
	local item = newInstance(class)
	if class == "Sound" then
		table.insert(made, item)
	end
	return item
end
local function listen() -- once per step
	table.insert(ears, { (lens or client.camera).CFrame:GetComponents() })
	for i = #made, 1, -1 do
		local item = made[i]
		if item.Playing then
			local region = item.PlaybackRegion
			table.insert(sounds, { item = item, name = item.Name, start = now, index = #ears - 1, region = { region.Min, region.Max }, speed = item.PlaybackSpeed,
				near = item.RollOffMinDistance, far = item.RollOffMaxDistance, volumes = {}, places = {} })
			table.remove(made, i)
		end
	end
	for _, sound in sounds do
		local parent = not sound.isOver and sound.item.Parent
		if parent and sound.item.Playing then
			local at = parent.Position -- a part, or an attachment of the terrain, which stands at the origin
			table.insert(sound.volumes, sound.item.Volume)
			table.insert(sound.places, { at.X, at.Y, at.Z })
		else
			sound.isOver = true
		end
	end
end

-- The player's own hands and body --------------------------------------------------------------------------------------------
local function way(degrees: number): Vector3
	return CFrame.Angles(0, math.rad(degrees), 0).LookVector
end
local function around(a: number, b: number): number -- the shortest way, in radians
	return (b - a + math.pi) % (2 * math.pi) - math.pi
end
-- One step of a humanoid. at: { CFrame, velocity }. What is asked is reached in a few hundredths of a second.
local function walk(at, hands, dt: number)
	local frame, velocity = at.frame, at.velocity
	local goal = way(hands.heading) * hands.speed
	local position = frame.Position + velocity * dt
	local isHigh = position.Y > FEET + 1e-3
	velocity += (goal - velocity * FLAT) * (1 - math.exp(-dt / (if isHigh then 0.15 else 0.06)))
	velocity -= Vector3.new(0, GRAVITY * dt, 0)
	if position.Y <= FEET + 1e-3 then
		position, velocity = Vector3.new(position.X, FEET, position.Z), velocity * FLAT
		if hands.jumps then
			velocity += Vector3.new(0, JUMP, 0)
		end
	end
	local facing = math.atan2(-frame.LookVector.X, -frame.LookVector.Z)
	local wanted = if hands.faces then 0 elseif hands.speed > 0.5 then math.rad(hands.heading) else facing
	facing += math.clamp(around(facing, wanted) * (1 - math.exp(-dt / 0.07)), -11 * dt, 11 * dt)
	at.frame, at.velocity = CFrame.new(position) * CFrame.Angles(0, facing, 0), velocity
	return position.Y - FEET
end

local function ownCamera(t: number) -- the default one of Roblox: it looks 1.5 studs above the root part of an R15 body, plus CameraOffset
	local yaw, pitch, zoom = story.view(t)
	local focus = root.Position + Vector3.new(0, 1.5, 0) + humanoid.CameraOffset
	local turned = CFrame.fromOrientation(math.rad(pitch), math.rad(yaw), 0)
	client.focus = CFrame.new(focus)
	client.look = CFrame.new(focus - turned.LookVector * zoom) * turned
end

-- Dolls: avatars as one stiff block -----------------------------------------------------------------------------------------
local dolls = {} -- { at, speed, tilt (radians, backwards), swing, out: where it is pushed to, down: seconds on the ground }
local function addDoll(at: Vector3, out_: Vector3)
	local model = Client.make("Model", "Doll", client.workspace)
	local middle = Client.make("Part", "HumanoidRootPart", model)
	table.insert(client.tagged, model)
	local doll = { model = model, middle = middle, at = at, out = out_, speed = Vector3.zero, tilt = 0, swing = 0, isThrown = false, down = 0 }
	table.insert(dolls, doll)
	return doll
end
local function place(doll, at: Vector3, out_: Vector3) -- on his feet
	doll.at, doll.out, doll.speed, doll.tilt, doll.swing, doll.isThrown, doll.down = at, out_, Vector3.zero, 0, 0, false, 0
end
local function throw(doll, out_: Vector3, flat: number, lift: number, seconds: number)
	doll.out, doll.isThrown, doll.down = out_, true, seconds
	doll.speed = out_ * flat + Vector3.new(0, lift, 0)
end
local function stepDoll(doll, dt: number)
	local isLying = doll.isThrown and doll.down > 0
	if doll.isThrown then
		doll.down -= dt
		doll.tilt = if isLying then math.min(doll.tilt + Config.Ragdoll.Tumble * 1.6 * dt, math.pi / 2) else doll.tilt - 5 * dt
		if doll.tilt <= 0 then
			doll.tilt, doll.swing, doll.isThrown = 0, 0, false
		end
	else -- rocks back at each blow
		doll.swing += (-190 * doll.tilt - 17 * doll.swing) * dt
		doll.tilt += doll.swing * dt
	end
	doll.speed -= Vector3.new(0, GRAVITY * dt, 0)
	doll.at += doll.speed * dt
	local low = 0.5 + (FEET - 0.5) * math.cos(doll.tilt)
	if doll.at.Y < low then
		doll.at = Vector3.new(doll.at.X, low, doll.at.Z)
		doll.speed = doll.speed * FLAT * math.exp(-9 * dt)
	end
	doll.middle.CFrame = CFrame.new(doll.at)
end

-- The transformation: they are locked by the aura, then thrown by the passing wave.
local waiting = {}
for _, place in story.locked or {} do
	local out_ = way(place[2])
	table.insert(waiting, { doll = addDoll(out_ * place[1] + Vector3.new(0, FEET, 0), out_), distance = place[1] })
end
local function passWave(t: number)
	for i = #waiting, 1, -1 do
		if t > Timeline.SHOCK and Timeline.shock(t) * Config.Aura.Radius >= waiting[i].distance then
			throw(waiting[i].doll, waiting[i].doll.out, Config.Aura.Knockback, Config.Aura.Lift, 99)
			table.remove(waiting, i)
		end
	end
end

-- A story in takes: one doll, put in front of him before each one.
local target = nil
if story.takes then
	target = addDoll(story.takes[1].spot, way(0))
	target.life = Client.make("Humanoid", "Humanoid", target.model)
	Client.extend(target.life, { TakeDamage = function(_, amount: number)
		target.life.Health -= amount
		target.swing = 6
	end })
end

-- The demo: they stand where he will be when he starts to hit, which is found by walking there once without anybody looking.
local path = {} -- for the posts
if story.dummies then
	local ghost = { frame = CFrame.new(0, FEET, 0), velocity = Vector3.zero }
	for i = 0, math.floor(story.fightAt * 60) do
		walk(ghost, story.hands(i / 60), 1 / 60)
		if (ghost.frame.Position - (path[#path] or Vector3.new(0, 99, 0))).Magnitude > 2 then
			table.insert(path, ghost.frame.Position)
		end
	end
	local place = CFrame.new(ghost.frame.Position) * CFrame.Angles(0, math.rad(story.aim), 0)
	for _, spot in story.dummies do
		addDoll(place * Vector3.new(spot[2], 0, -spot[1]), place.LookVector)
	end
	for i = 1, 40 do
		table.insert(path, place * Vector3.new(0, 0, -2 * i))
	end
end

-- The server: the answers to the clicks ----------------------------------------------------------------------------------------
local LAG = setting("PING", 0.03) / 2
local mail, read = {}, 0 -- what is on its way
local function post(what: () -> ())
	table.insert(mail, { at = client.now + LAG, what = what })
end
local series = { index = 0, ready = -math.huge, blow = nil, start = 0, isKept = false }
local function begin(start: number)
	local hits = Config.Strike.Hits
	series.index = if start > series.ready + Config.Strike.Window then 1 else series.index % #hits + 1
	local index, hit = series.index, hits[series.index]
	series.start, series.blow, series.isKept = start, start + hit.At, false
	series.ready = start + hit.Length + (if index == #hits then Config.Strike.Rest else 0)
	post(function()
		character:SetAttribute(Config.Attributes.StrikeIndex, index)
		character:SetAttribute(Config.Attributes.StrikeStart, start)
	end)
end
local function blow(index: number)
	local hit, frame = Config.Strike.Hits[index], root.CFrame
	local speed = math.max(root.AssemblyLinearVelocity:Dot(frame.LookVector), 0)
	for _, doll in dolls do
		local place = frame:PointToObjectSpace(doll.at)
		if -place.Z > 0 and -place.Z < hit.Box.Z + math.min(speed * Config.Strike.Lead, Config.Strike.MaxLead) and math.abs(place.X) < hit.Box.X / 2 then
			local out_ = ((doll.at - frame.Position) * FLAT).Unit
			local at = doll.at - out_
			local ahead = (frame.LookVector * 25 + out_).Unit -- they stay in front of him
			post(function()
				Client.fire(client.shared.Remotes.Impact, "OnClientEvent", player.UserId, index, at, doll.model)
				doll.out = ahead
				if hit.Throw then
					throw(doll, ahead, hit.Throw, hit.Lift, hit.RagdollTime)
				else -- kept at arm's length: further when he comes running
					doll.speed = ahead * (12 + 0.36 * 9 * speed)
					doll.swing = 6
				end
			end)
		end
	end
end
local function serve()
	while client.requests[read + 1] do
		read += 1
		assert(client.requests[read][1] == "Strike", "unexpected request")
		post(function()
			if client.now >= series.ready then
				begin(client.now)
			elseif client.now >= series.ready - Config.Strike.Buffer then
				series.isKept = true
			end
		end)
	end
	if series.isKept and client.now >= series.ready then
		begin(client.now)
	end
	if series.blow and client.now >= series.blow then
		series.blow = nil
		blow(series.index)
	end
	for i = #mail, 1, -1 do
		if mail[i].at <= client.now then
			table.remove(mail, i).what()
		end
	end
end

-- The real server, for a story in takes -------------------------------------------------------------------------------------------
local started = {} -- the attacks that it granted: when
local stepServer, takeTool
if story.takes then
	-- The world that it asks: one doll and one wall.
	local function meets(from: Vector3, direction: Vector3, length: number, radius: number): number?
		local facing = -direction.Z
		if facing <= 1e-3 or from.Z <= wall.z then
			return nil
		end
		local distance = (from.Z - wall.z - radius) / facing
		local at = from + direction * distance
		return if distance <= length and math.abs(at.X) < wall.half + radius and at.Y < wall.top + radius then math.max(distance, 0) else nil
	end
	client.walls = meets
	local function against(from: Vector3, way_: Vector3)
		local distance = meets(from, way_.Unit, way_.Magnitude, 0)
		return if distance then { Distance = distance, Position = from + way_.Unit * distance, Normal = Vector3.zAxis } else nil
	end
	local ground = client.workspace.Raycast
	Client.extend(client.workspace, {
		Raycast = function(self, from: Vector3, way_: Vector3, params)
			if way_.X == 0 and way_.Z == 0 then
				return ground(self, from, way_, params)
			end
			return against(from, way_)
		end,
		Blockcast = function(_, from, _, way_: Vector3)
			return against(from.Position, way_)
		end,
		GetPartBoundsInBox = function(_, frame, size: Vector3, params)
			local at = frame:PointToObjectSpace(target.at)
			local isIn = params ~= nil and math.abs(at.X) < size.X / 2 + 1 and math.abs(at.Y) < size.Y / 2 + FEET and math.abs(at.Z) < size.Z / 2 + 0.5
			return if isIn then { target.middle } else {} -- without rules, the client looks for a ladder
		end,
	})
	local tags = client.game:GetService("CollectionService")
	Client.extend(tags, { HasTag = function(_, model)
		return table.find(client.tagged, model) ~= nil
	end })
	local load_ = client.serve({
		CombatState = {
			canAct = function()
				return true
			end,
			isRagdolled = function()
				return target.isThrown
			end,
			immobilize = function() -- he stays where he is
				return true
			end,
			release = function() end,
			ragdoll = function(_, seconds: number, velocity: Vector3)
				local flat = velocity * FLAT
				post(function() -- the player sees it when he sees the blow, not before
					throw(target, flat.Unit, flat.Magnitude, velocity.Y, seconds)
				end)
				return true
			end,
		},
		GaugeService = { onHit = function() end },
		TransformationService = { state = function()
			return player:GetAttribute(Config.Attributes.State)
		end },
	}, client.game:GetService("Players"))
	local Strikes, Attacks, Blows = load_("StrikeService"), load_("AttackService"), load_("Blows")
	Strikes.tell = function(_, ...)
		local message = { ... }
		post(function()
			Client.fire(client.shared.Remotes.Impact, "OnClientEvent", unpack(message))
		end)
	end
	Attacks.tell = function(_, attacker: number, id: string, where: Vector3, way_: Vector3, model)
		print(string.format("blow  %7.3f s  %s at %.1f %.1f %.1f, %.1f studs ahead of him", now, if model then "enemy" else "wall", where.X, where.Y, where.Z, root.Position.Z - where.Z))
		post(function()
			Client.fire(client.shared.Remotes.AttackImpact, "OnClientEvent", attacker, id, where, way_, model)
		end)
	end
	character:GetAttributeChangedSignal(Config.Attributes.AttackStart):Connect(function()
		if character:GetAttribute(Config.Attributes.AttackStart) then
			table.insert(started, now)
		end
	end)
	function stepServer()
		while client.requests[read + 1] do
			read += 1
			local request = client.requests[read]
			post(function()
				if request[1] == "Strike" then
					Strikes.onRequest(player)
				else
					assert(request[1] == "Attack", "unexpected request")
					Attacks.onRequest(player, request[2])
				end
			end)
		end
		for _, service in { Strikes, Attacks, Blows } do
			service.step(client.now)
		end
		for i = #mail, 1, -1 do
			if mail[i].at <= client.now then
				table.remove(mail, i).what()
			end
		end
	end
	takeTool = function()
		local tool = client.player.Backpack:FindFirstChild(Config.Attacks.KongGun.Name) or client.give(Config.Attacks.KongGun.Name)
		client.choose(tool)
	end
end

-- Frames ------------------------------------------------------------------------------------------------------------------
local function rows(c, size) -- 12 numbers, 3 rows
	local p, x, y, z, s = c.Position, c.XVector, c.YVector, c.ZVector, size or Vector3.one
	return { x.X * s.X, y.X * s.Y, z.X * s.Z, p.X, x.Y * s.X, y.Y * s.Y, z.Y * s.Z, p.Y, x.Z * s.X, y.Z * s.Y, z.Z * s.Z, p.Z }
end
local function boxes()
	local all = {}
	for name, part in avatarParts() do
		all[name] = rows(part.CFrame, part.Size)
	end
	return all
end
local shape = boxes() -- standing at the origin, for the dolls
local frames = {}
local function write(t: number)
	local frame = world.dump()
	frame.label = string.format("%.2f", t)
	local eye = lens or client.camera
	frame.camera, frame.fov = { eye.CFrame:GetComponents() }, eye.FieldOfView
	frame.bones, frame.clear, frame.seen, frame.at = {}, {}, false, { root.Position.X, 0, root.Position.Z }
	if body then
		frame.bones, frame.seen = Body.matrices(body.model, info), body.present
		for _, part in body.parts do
			frame.clear[part.Name] = part.Transparency
		end
		local ink = body.model:FindFirstChild("Ink_Limbs").Color
		frame.edge = { ink.R, ink.G, ink.B }
		local ground = body:Point("Ground").Position
		frame.at = { ground.X, ground.Y, ground.Z }
	end
	if character.UpperTorso.LocalTransparencyModifier < 1 then
		frame.boxes = boxes()
	end
	frame.dolls = {}
	for i, doll in dolls do
		local turn = CFrame.fromAxisAngle(Vector3.yAxis:Cross(doll.out), doll.tilt) * CFrame.lookAt(Vector3.zero, -doll.out)
		frame.dolls[i] = rows(CFrame.new(doll.at) * turn * CFrame.new(0, -FEET, 0))
	end
	for _, caption in story.captions do
		local fade = math.min((t - caption[1]) / 0.15, (caption[2] - t) / 0.15, 1)
		if fade > 0 then
			frame.caption = { caption[3], fade }
		end
	end
	table.insert(frames, frame)
end

-- The film ------------------------------------------------------------------------------------------------------------------
-- Every step of the game: its moment, how long it lasts, and the moment of the film when it is one of its pictures. The game runs at
-- 60 frames per second or more, whatever the film shows.
local plan, cuts = {}, {} -- cuts: moment of the film, from and to in the game, pace
if story.takes then
	local moment, film = 0, 0
	local function go(seconds: number, count: number, each: ((number) -> number?)?)
		for i = 0, count - 1 do
			table.insert(plan, { at = moment + seconds * i / count, dt = seconds / count, film = each and each(i) })
		end
		moment += seconds
	end
	for _, take in story.takes do
		local hidden = take.start + take.from - moment
		go(hidden, math.round(hidden * 60))
		local pictures = math.round((take.to - take.from) / take.pace * fps)
		local steps = math.max(math.ceil(60 * take.pace / fps - 1e-6), 1)
		table.insert(cuts, { film = film, from = moment, to = moment + pictures / fps * take.pace, pace = take.pace })
		local first = film
		go(pictures / fps * take.pace, pictures * steps, function(i)
			return if i % steps == 0 then first + i / steps / fps else nil
		end)
		film += pictures / fps
	end
else
	local steps = math.ceil(60 / fps)
	local dt = 1 / (fps * steps)
	for i = -math.ceil(story.before / dt), math.floor(to * fps + 0.5) * steps - steps do
		table.insert(plan, { at = i * dt, dt = dt, film = if i >= 0 and i % steps == 0 then i * dt else nil })
	end
	cuts[1] = { film = from, from = from, to = to, pace = 1 }
end
now = plan[1].at
if story.age > 0 then
	player:SetAttribute(Config.Attributes.Start, client.now + plan[1].dt - story.age)
	player:SetAttribute(Config.Attributes.State, "Transformed")
end
ownCamera(now)
client.module("Controller").start()
client.module("Input").start()
local at = { frame = root.CFrame, velocity = Vector3.zero }
local height = 0
client.run.PreSimulation:Connect(function(step) -- the physics, after everything that the scripts do just before them
	at.frame, at.velocity = root.CFrame, root.AssemblyLinearVelocity
	height = walk(at, story.hands(now), step)
	root.CFrame, root.AssemblyLinearVelocity = at.frame, at.velocity
end)
local button
local nextTake, hasPicked, filming = 1, false, nil
for _, step in plan do
	now = step.at
	local dt = step.dt
	if step.film and step.film >= to - 1e-6 then
		break
	end
	local age = story.age + now
	if story.age == 0 and math.abs(now) < 1e-9 then
		player:SetAttribute(Config.Attributes.Start, client.now + dt)
		player:SetAttribute(Config.Attributes.State, "Transforming")
	elseif age >= Timeline.DURATION then
		player:SetAttribute(Config.Attributes.State, "Transformed")
	end
	local take = story.takes and story.takes[nextTake]
	if take and now >= take.start + take.from - story.settle then -- unseen: everybody at his place, then time to calm down
		nextTake += 1
		root.CFrame, root.AssemblyLinearVelocity = CFrame.new(take.place), Vector3.zero
		place(target, take.spot, way(0))
		target.life.Health = 100
		filming = take
	end
	lens = nil
	if filming and filming.camera then
		local eye, focus, fov = filming.camera(now - filming.start)
		lens = { CFrame = CFrame.lookAt(eye, focus), FieldOfView = fov }
	end
	local hands = story.hands(now)
	humanoid.MoveDirection = way(hands.heading) * hands.speed / humanoid.WalkSpeed
	humanoid.AutoRotate = not hands.faces
	humanoid:ChangeState(if height > 0.3 then Enum.HumanoidStateType.Freefall else Enum.HumanoidStateType.Running)
	client.ground = height < 0.7 -- seen from under the feet
	if hands.clicks and not button then
		button = client.press("MouseButton1")
	elseif button and not hands.clicks then
		client.release(button)
		button = nil
	end
	if hands.picks and not hasPicked then
		takeTool()
	end
	hasPicked = hands.picks == true
	ownCamera(now)
	stand.HumanoidRootPart.CFrame = root.CFrame
	world.root.CFrame, world.root.AssemblyLinearVelocity = root.CFrame, root.AssemblyLinearVelocity
	look()
	client.frame(dt)
	Body.run.PreSimulation:Fire(dt)
	world.step(dt)
	world.heartbeat(dt)
	if stepServer then
		stepServer()
	else
		serve()
	end
	passWave(now)
	for _, doll in dolls do
		stepDoll(doll, dt)
	end
	listen()
	if step.film and step.film >= from - 1e-6 then
		write(step.film)
	end
end
for i, take in story.takes or {} do -- an attack that is refused or late would make a film that shows something else
	local late = started[i] and started[i] - take.start
	assert(now < take.start + 0.2 or late and math.abs(late) < 0.1, `the attack of take {i} did not start in time: {late}`)
end
local warnings = table.concat({ table.concat(Body.warnings, "\n"), table.concat(world.warnings, "\n"), table.concat(client.warnings, "\n") }, "\n")
-- View.luau goes on without a part that broke: a film without its effects or its body would be a lie.
assert(process.env.ANYWAY or not string.find(warnings, "Erreur (", 1, true), warnings)

local heard = {}
for _, sound in sounds do
	sound.item, sound.isOver = nil, nil
	print(string.format("sound %7.3f s  %-20s region %6.2f-%5.2f  volume %.2f  speed %.3f  %d steps", sound.start, sound.name, sound.region[1], sound.region[2], sound.volumes[1] or 0, sound.speed, #sound.volumes))
	table.insert(heard, sound)
end
local times = {} -- of each step that was played, and the end of the last one
for i = 1, #ears do
	times[i], times[i + 1] = plan[i].at, plan[i].at + plan[i].dt
end
local posts = {}
for _, post in story.posts or {} do
	table.insert(posts, post)
end
for i = 1, #path, 7 do -- along his way, on both sides
	local ahead = ((path[math.min(i + 1, #path)] - path[math.max(i - 1, 1)]) * FLAT).Unit
	for _, side in { -1, 1 } do
		local place = path[i] + ahead:Cross(Vector3.yAxis) * side * (17 + 3 * (i % 2))
		local isFree = true
		for _, point in path do
			isFree = isFree and ((point - place) * FLAT).Magnitude > 14
		end
		if isFree then
			table.insert(posts, { place.X, place.Z })
		end
	end
end
fs.writeFile(out, serde.encode("json", { fps = fps, from = from, to = to, doll = shape, shirt = story.shirt, posts = posts, wall = if story.wall then { z = wall.z, half = wall.half, top = wall.top } else nil, frames = frames, sound = { times = times, cuts = cuts, ears = ears, list = heard } }))
print(`{#frames} frames, {#heard} sounds`, (warnings:gsub("^%s+", "")))
