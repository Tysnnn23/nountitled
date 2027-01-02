-- Tests of the effects with the real modules:  lune run tests/fx
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local Mock = require("./fx_mock")
local Vector3, CFrame = roblox.Vector3, roblox.CFrame

local passed, failed = 0, 0
local function test(name, body)
	local began = os.clock()
	local ok, note = xpcall(body, function(message)
		return tostring(message) .. "\n" .. debug.traceback()
	end)
	passed += if ok then 1 else 0
	failed += if ok then 0 else 1
	print(`{if ok then "ok  " else "FAIL"} {name}{if note then " : " .. tostring(note) else ""} ({math.floor((os.clock() - began) * 1000)} ms)`)
end

local FLAT = function()
	return 0, false
end
local HILL = function(x, z) -- a slope, a cliff at x = 20, the sea beyond z = 15
	if z > 15 then
		return -4, true
	end
	return if x > 20 then nil else x * 0.25 + 1.2 * math.sin(z * 0.3), false
end

local function start(options, quality)
	local world = Mock.world(options)
	if not options.bare then
		world.import(options.lying)
	end
	local fx = world.Fx.new({ character = world.character, root = world.root, rig = nil, isLocal = true, quality = quality })
	return world, fx
end

-- Plays from `from` to `to`; the rig arrives at the swap, as in View.luau. each(t) runs after every frame.
local function play(world, fx, fps, from, to, each)
	local t, rig = from, nil
	local began = os.clock()
	local frames = 0
	while t <= to do
		local dt = 1 / fps
		if t >= 1 and not rig and not world.noRig then
			rig = world.rig()
			fx:SetRig(rig)
		end
		if rig then
			rig:Play(t)
		end
		if t < 9 then
			fx:Transformation(t, dt)
		else
			fx:Transformed(dt)
		end
		world.step(dt)
		world.heartbeat(dt)
		frames += 1
		if each then
			each(t, rig)
		end
		t += dt
	end
	return rig, (os.clock() - began) / math.max(frames, 1) * 1000
end

local function clean(world)
	assert(world.workspace:FindFirstChild("TransformationFx") == nil, "the folder is still there")
	assert(next(world.listeners) == nil, "a connection is still there")
	world.step(1 / 60)
	assert(#world.particles == 0, `{#world.particles} particles are still there`)
	for _, item in world.workspace:GetDescendants() do
		assert(not item:IsA("ParticleEmitter") and not item:IsA("Beam") and not item:IsA("Highlight"), item.ClassName .. " is still there")
	end
end

local CAP = { 100, 200, 400 }
for _, fps in { 60, 20 } do
	for quality = 1, 3 do
		test(`0 to 12 s at {fps} fps, quality {quality}`, function()
			local world, fx = start({ height = HILL, longest = true }, quality)
			local made = world.created
			local atSwap = 0
			local rays = 0
			local _, cost = play(world, fx, fps, 0, 12, function(t)
				rays = math.max(rays, world.raycasts)
				world.raycasts = 0
				if t >= 1 and t < 1.2 then
					atSwap = math.max(atSwap, #world.particles)
				end
			end)
			assert(world.peak < CAP[quality], `{world.peak} living particles`)
			local extra = world.created - made - 5 - 4 -- the body of the test and the four rims
			assert(extra <= 0, `{extra} instances made while playing`)
			fx:Destroy()
			clean(world)
			return `peak {world.peak} particles, {atSwap} at the swap, {made} instances, at most {rays} rays in a frame, {math.floor(cost * 1000)} us per frame here`
		end)
	end
end

test("the shockwave is where Timeline says", function()
	local world, fx = start({ height = FLAT }, 3)
	local seen = 0
	play(world, fx, 60, 7.5, 9.1, function(t)
		local wanted = world.Timeline.shock(t) * 35
		if t > 8.02 and t < 8.95 then
			local ring = world.workspace:FindFirstChild("Ring", true)
			assert(math.abs(ring.Size.X / 2 - wanted) < 0.02, `ring {ring.Size.X / 2} instead of {wanted}`)
			for _, beam in world.dump().beams do
				if beam.texture == "TEX_Shock" then
					local r = math.sqrt(beam.a[1] ^ 2 + beam.a[3] ^ 2)
					assert(math.abs(r - wanted) < 0.02, `front {r} instead of {wanted}`)
					seen += 1
				elseif beam.texture == "TEX_CrackStrip" then
					assert(math.sqrt(beam.b[1] ^ 2 + beam.b[3] ^ 2) <= wanted + 1.6, "a crack is ahead of the wave")
				end
			end
		end
	end)
	fx:Destroy()
	clean(world)
	assert(seen > 500, "the front was not drawn")
end)

test("the swap is closed from every side from 1 s to 1.35 s", function()
	for quality = 1, 3 do
		for _, bare in { false, true } do
			local world, fx = start({ height = FLAT, bare = bare }, quality)
			play(world, fx, 60, 0, 1.5, function(t)
				if t >= 1 and t <= 1.34 then
					local cover = world.workspace:FindFirstChild("PuffA", true)
					assert(cover.Transparency < 0.02, `transparency {cover.Transparency} at {t}`)
					local size, middle = cover.Size, cover.CFrame.Position
					-- an avatar of 5.6 studs, then the fighter at 0.66: 6.2 studs, both 5 wide
					assert(size.X > 7.5 and size.Z > 7.5 and middle.Y - size.Y / 2 < 0.2 and middle.Y + size.Y / 2 > 6.8, `cover {size} at {middle}`)
				end
			end)
			fx:Destroy()
			clean(world)
		end
	end
end)

test("starts in the middle", function()
	for _, from in { 0.95, 1.1, 2.5, 4.2, 6.6, 7.9, 8.05, 8.6, 8.99, 9.5, 14 } do
		for _, fps in { 60, 20 } do
			local world, fx = start({ height = HILL }, 3)
			local first = 0
			play(world, fx, fps, from, from + 2, function()
				first = if first == 0 then #world.particles + 1 else first
			end)
			assert(first < 120, `{first} particles in the first frame at {from}`)
			fx:Destroy()
			clean(world)
		end
	end
end)

test("destroyed at any time", function()
	for i = 1, 60 do
		local world, fx = start({ height = HILL, seed = i * 977, longest = true }, i % 3 + 1)
		local stop = i / 60 * 12
		play(world, fx, 30, math.max(0, stop - 1.5), stop)
		fx:Destroy()
		fx:Destroy()
		clean(world)
		fx:Transformation(5, 0.1)
		fx:Transformed(0.1)
		clean(world)
	end
end)

test("revert cleans itself, and can be cut short", function()
	for _, at in { 0.5, 3, 6, 8.4, 9.5, 20 } do
		for _, cut in { false, true } do
			local world, fx = start({ height = HILL }, 3)
			local rig = play(world, fx, 60, math.max(0, at - 1), at)
			fx:Revert(world.root.CFrame)
			if rig then
				rig.dead = true
			end
			local peak = 0
			for i = 1, if cut then 20 else 150 do
				world.step(1 / 60)
				world.heartbeat(1 / 60)
				local cover = world.workspace:FindFirstChild("PuffA", true)
				assert(i < 8 or i > 24 or cover and cover.Transparency < 0.05 and cover.Size.X > 10, "the exchange of the bodies is seen")
				peak = math.max(peak, #world.particles)
			end
			assert(peak > 10, "no puff")
			if cut then
				fx:Destroy()
			end
			clean(world)
		end
	end
end)

test("nothing beyond 300 studs, and it comes back", function()
	local world, fx = start({ height = FLAT }, 3)
	play(world, fx, 60, 4, 9, function(t)
		local far = t > 5 and t < 7
		world.camera.CFrame = CFrame.new(0, 10, if far then 320 else 25)
		if t > 5.1 and t < 7 then
			local dump = world.dump()
			assert(#dump.particles + #dump.beams + #dump.parts == 0, `{#dump.particles} {#dump.beams} {#dump.parts}`)
		end
	end)
	assert(#world.particles > 20, "nothing came back")
	fx:Destroy()
	clean(world)
end)

test("without any imported asset", function()
	local world, fx = start({ height = HILL, bare = true }, 3)
	play(world, fx, 30, 0, 12)
	assert(#world.warnings == 1, `{#world.warnings} warnings`)
	fx:Destroy()
	clean(world)
end)

test("meshes imported lying down and twice as big", function()
	local world, fx = start({ height = FLAT, lying = true }, 3)
	play(world, fx, 60, 8, 8.5)
	local ring = world.workspace:FindFirstChild("Ring", true)
	local up = ring.CFrame.Rotation * Vector3.zAxis
	assert(up.Y > 0.99 and ring.Size.Z < 1, `{ring.Size}, its thickness looks at {up}`)
	fx:Destroy()
	clean(world)
end)

test("without the body, in the air, over the sea", function()
	local world, fx = start({ height = FLAT }, 2)
	world.noRig = true
	play(world, fx, 30, 0, 11)
	fx:Destroy()
	clean(world)
	for _, ground in { function() return nil end, function() return -1, true end } do
		world, fx = start({ height = ground }, 3)
		play(world, fx, 30, 0, 11)
		fx:Destroy()
		clean(world)
	end
end)

test("two players at once share the folder", function()
	local world, one = start({ height = FLAT }, 3)
	local two = world.Fx.new({ character = world.character, root = world.root, rig = nil, isLocal = false, quality = 1 })
	one:Transformation(0.5, 0.1)
	two:Transformation(0.5, 0.1)
	one:Destroy()
	assert(world.workspace:FindFirstChild("TransformationFx"), "the second lost its effects")
	two:Destroy()
	clean(world)
end)

print(`{passed} passed, {failed} failed`)
process.exit(if failed == 0 then 0 else 1)
