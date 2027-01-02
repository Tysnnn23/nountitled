-- Tests of the effects with the real modules:  lune run tests/fx
-- Only some of them:  lune run tests/fx "the scarf"    or the first third of them, in turn:  lune run tests/fx 1/3
local process = require("@lune/process")
local roblox = require("@lune/roblox")
local Mock = require("./fx_mock")
local Vector3, CFrame = roblox.Vector3, roblox.CFrame

local passed, failed, index = 0, 0, 0
local function test(name, body)
	local wanted = process.args[1] or ""
	local part, parts = string.match(wanted, "^(%d+)/(%d+)$")
	index += 1
	if if part then index % tonumber(parts) ~= tonumber(part) % tonumber(parts) else not string.find(name, wanted, 1, true) then
		return
	end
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

-- Everything of the effects that can be seen, by name: pictures of the beams, names of the particles and of the shapes.
local function seen(world)
	local dump, names = world.dump(), {}
	for _, list in { dump.particles, dump.beams, dump.parts } do
		for _, item in list do
			local name = item.name or item.texture
			names[name] = (names[name] or 0) + 1
		end
	end
	return names, dump
end
local function wave(world) -- the ring of the shockwave: the widest one
	local best = nil
	for _, item in world.workspace:GetDescendants() do
		if item.Name == "Ring" and item:IsA("MeshPart") and item.Transparency < 1 and (not best or item.Size.X > best.Size.X) then
			best = item
		end
	end
	return best
end
local function away(a) -- distance from the axis of the fighter
	return math.sqrt(a[1] ^ 2 + a[3] ^ 2)
end

-- Distance between two places on the screen of an eye, in studs at the depth of the first.
local function apart(eye, a, b)
	local look, from = (a - eye).Unit, b - a
	return (from - look * from:Dot(look)).Magnitude
end
local function cover(world) -- the lobe of the cloud around the body: the largest one
	local best = nil
	for _, item in world.workspace:GetDescendants() do
		if item.Name == "PuffA" and (not best or item.Size.X > best.Size.X) then
			best = item
		end
	end
	return best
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
			local made, before, late, rest = 0, 0, 0, nil
			local atSwap = 0
			local rays = 0
			local _, cost = play(world, fx, fps, 0, 12, function(t)
				if made == 0 then
					made = world.created -- the stock of the nine seconds is there after the first frame
				elseif t >= 9 and not rest then
					rest = world.created -- and the stock of what follows after its first frame
					late = math.max(0, before - made - 6) -- 6: the body of the test
				end
				before = world.created
				rays = math.max(rays, world.raycasts)
				world.raycasts = 0
				if t >= 1 and t < 1.2 then
					atSwap = math.max(atSwap, #world.particles)
				end
			end)
			assert(world.peak < CAP[quality], `{world.peak} living particles`)
			local extra = world.created - rest + late
			assert(extra <= 0, `{extra} instances made while playing`)
			fx:Destroy()
			clean(world)
			return `peak {world.peak} particles, {atSwap} at the swap, {made} then {rest - made} instances, at most {rays} rays in a frame, {math.floor(cost * 1000)} us per frame here`
		end)
	end
end

test("the shockwave is where Timeline says", function()
	local world, fx = start({ height = FLAT }, 3)
	local seen = 0
	play(world, fx, 60, 7.5, 9.1, function(t)
		local wanted = world.Timeline.shock(t) * 35
		if t > 8.02 and t < 8.95 then
			local ring = wave(world)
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

test("the swap swells in sight, is closed from every side from 0.97 s to 1.3 s, then tears", function()
	for quality = 1, 3 do
		for _, bare in { false, true } do
			local world, fx = start({ height = FLAT, bare = bare }, quality)
			local last, growing, largest, shreds = 0, 0, 0, 0
			play(world, fx, 60, 0, 2.6, function(t)
				local lobe = cover(world)
				local wide = if lobe and lobe.Transparency < 0.5 then lobe.Size.X else 0
				if t < 0.97 then
					growing += if wide > 0.3 and wide < 9 then 1 else 0
					assert(wide - last < 4.5, `the cloud grows by {wide - last} studs in one frame at {t}`)
				elseif t <= 1.3 then
					assert(lobe.Transparency < 0.02, `transparency {lobe.Transparency} at {t}`)
					local size, middle = lobe.Size, lobe.CFrame.Position
					-- an avatar of 5.6 studs, then the fighter at 0.66: 6.2 studs, both 5 wide
					assert(size.X > 7.5 and size.Z > 7.5 and middle.Y - size.Y / 2 < 0.2 and middle.Y + size.Y / 2 > 6.8, `cover {size} at {middle}`)
					largest = math.max(largest, size.X)
				elseif t > 1.5 and t < 1.6 then
					local names = seen(world)
					shreds = math.max(shreds, (names.TEX_RibbonA or 0) + (names.TEX_RibbonB or 0))
				elseif t > 2.5 then
					local names = seen(world)
					assert(not (names.PuffA or names.PuffB or names.TEX_RibbonA or names.TEX_RibbonB), "the cloud is still there")
				end
				last = wide
			end)
			assert(growing >= 4, `the cloud is there after {growing} frames`)
			assert(bare or shreds >= 3, `{shreds} shreds`)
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
				local lobe = if i >= 8 and i <= 24 then cover(world) else nil
				assert(i < 8 or i > 24 or lobe and lobe.Transparency < 0.05 and lobe.Size.X > 10, "the exchange of the bodies is seen")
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

local SPOT = Vector3.new(6, 9, 24) -- where the player looks from in the tests below

test("the dust leaves the centre, far from the fighter and never in front of him", function()
	for quality = 1, 3 do
		local world, fx = start({ height = FLAT }, quality)
		world.camera.CFrame = Mock.CFrame.lookAt(SPOT, Vector3.new(0, 5, 0))
		local toEye = (SPOT * Vector3.new(1, 0, 1)).Unit
		local known, front, near = {}, 0, 0
		play(world, fx, 60, 2, 9, function(t)
			for _, p in world.particles do
				local isFront, isFoot = string.sub(p.from.Name, 1, 5) == "Front", string.sub(p.from.Name, 1, 4) == "Dust"
				if known[p] or not (isFront or isFoot) then
					continue
				end
				known[p] = true
				local flat = p.at * Vector3.new(1, 0, 1)
				local angle = math.deg(math.acos(math.clamp(flat.Unit:Dot(toEye), -1, 1)))
				if isFront then
					front += 1
					assert(flat.Magnitude > 11, `dust {flat.Magnitude} studs from the fighter at {t}`)
					assert(angle > 32, `dust between the fighter and the eye ({angle} degrees) at {t}`)
					assert(p.at.Y >= 1, "the dust is half under the floor")
				elseif t > 3.3 and t < 7 then
					near += 1
					assert(angle > 50, `dust in front of the legs ({angle} degrees) at {t}`)
				end
				if t < 7 or isFront then
					assert(p.velocity:Dot(flat) > 0, `dust that goes back to the centre at {t}`)
				end
			end
		end)
		fx:Destroy()
		clean(world)
		assert(front >= ({ 12, 25, 40 })[quality] and near > 3, `only {front} at the front and {near} at the feet`)
	end
end)

test("no glass, no highlight, no glowing ring around the body", function()
	local world, fx = start({ height = FLAT }, 3)
	local bands = 0
	play(world, fx, 30, 0, 12, function(t)
		for _, item in world.workspace:GetDescendants() do
			assert(not item:IsA("Highlight"), "a highlight is drawn over the smoke")
			if item:IsA("MeshPart") and item.Parent ~= nil and item.Transparency < 0.99 and item._data.Material then
				assert(item.Material.Name ~= "Glass", "glass hides every transparent thing behind it")
				if t < 8 and item.Name ~= "Ink_Limbs" then
					assert(item.Material.Name ~= "Neon", `{item.Name} glows at {t}`)
				end
				if item.Name == "Pulse" then
					bands += 1
					assert(item.Transparency >= 0.69 and item.CFrame.Position.Y < 0.5 and item.Size.Y < 0.2, `a pressure ring of {item.Transparency} at {item.CFrame.Position}`)
				end
			end
		end
	end)
	assert(bands > 20, "no pressure on the ground")
	fx:Destroy()
	clean(world)
end)

test("stopped in the middle, nothing stays but the smoke and the cracks", function()
	local stays = { Burst = true, CurlR = true, CurlL = true, Drop = true, PuffA = true, PuffB = true, TEX_CrackStrip = true, Decal = true }
	-- single grains that end by themselves in less than a second, and the shreds of the cloud that gives the avatar back
	local grains = { Ink = true, Ember = true, Dust = true, DustB = true, Front = true, FrontB = true, TEX_RibbonA = true, TEX_RibbonB = true }
	for quality = 1, 3 do
		for _, at in { 2.2, 4.7, 6.4, 8.1, 8.3 } do
			local world, fx = start({ height = FLAT }, quality)
			local rig = play(world, fx, 60, at - 1.5, at)
			fx:Revert(world.root.CFrame)
			rig.dead = true
			for i = 1, 100 do
				world.step(1 / 60)
				world.heartbeat(1 / 60)
				if i == 24 or i == 96 then
					local names, dump = seen(world)
					for name in names do
						assert(stays[name] or (i == 24 and grains[name]), `{name} is still there {i / 60} s after a stop at {at}`)
					end
					assert(not dump.light, "the light stays on")
				end
			end
			fx:Destroy()
			clean(world)
		end
	end
end)

test("the smoke: long ribbons, different on each side, that leave the face and the fists in sight", function()
	for quality = 1, 3 do
		local world, fx = start({ height = FLAT }, quality)
		world.camera.CFrame = Mock.CFrame.lookAt(SPOT, Vector3.new(0, 5, 0))
		local joints, frames, low, wound, uneven = 0, 0, 0, 0, 0
		play(world, fx, 60, 4, 11, function(t, rig)
			local function at(name)
				return rig:Point(name).Position
			end
			local chains = {} -- by speed of the picture: each chain has its own
			for _, item in world.workspace:GetDescendants() do
				if item:IsA("Beam") and item.Texture == "TEX_Trunk" then
					local list = chains[item.TextureSpeed] or {}
					chains[item.TextureSpeed] = list
					table.insert(list, item)
				end
			end
			local near = ((SPOT - at("Chest")) * Vector3.new(1, 0, 1)).Unit
			local depth, count, top, widest = (SPOT - at("Chest")):Dot(near), 0, { [1] = 0, [-1] = 0 }, { [1] = 0, [-1] = 0 }
			local isOn = false
			for speed, chain in chains do
				count += 1
				local last = nil
				for _, beam in chain do
					assert(beam.Enabled == chain[1].Enabled, "two ribbons of a chain do not start together: their pictures would not run in step")
					if not beam.Enabled then
						continue
					end
					isOn = true
					local from, to = beam.Attachment0.WorldPosition, beam.Attachment1.WorldPosition
					if last then
						joints += 1
						assert(math.abs(beam.Width0 - last.Width1) < 0.01 and (from - last.Attachment1.WorldPosition).Magnitude <= beam.Width0 * 0.2 + 0.05, `ribbons that do not meet at {t}`)
					end
					last = beam
					if t < 5.4 or beam.Width1 < 0.3 then
						continue
					end
					assert(to.Y > 1, "smoke cut by the floor")
					if (SPOT - to):Dot(near) > depth then -- behind the body
						local side = if to.X > 0 then 1 else -1
						top[side], widest[side] = math.max(top[side], to.Y), math.max(widest[side], beam.Width1)
					else
						assert(beam.Width1 < 2, `a ribbon {beam.Width1} studs wide in front of the body`)
						assert(apart(SPOT, at("Head"), to) > 1.9 and apart(SPOT, at("LeftFist"), to) > 1.3 and apart(SPOT, at("RightFist"), to) > 1.3, `smoke on the face or on a fist at {t}`)
						low += if to.Y < 3.4 then 1 else 0
						wound += if to.Y > 5 then 1 else 0
					end
				end
			end
			assert(count == 4, `{count} chains`)
			if t > 5.6 and t < 7.8 then
				frames += 1
				uneven += if top[1] > top[-1] + 1 or widest[1] > widest[-1] * 1.2 then 1 else 0
				local names = seen(world)
				local ribbons = (names.TEX_Trunk or 0) + (names.TEX_RibbonA or 0) + (names.TEX_RibbonB or 0)
				assert(ribbons >= ({ 12, 14, 18 })[quality], `{ribbons} ribbons at {t}, quality {quality}`)
			elseif t > 8.25 and t < 8.38 then
				assert(not isOn, `the fighter is still hidden by his smoke at {t}`)
			end
		end)
		assert(joints > 500, `{joints} joints`)
		assert(low > frames and wound > frames * 0.9, `{low} places in front of the legs and {wound} in front of the raised arm, in {frames} frames`)
		assert(uneven > frames * 0.95, `both sides are alike in {frames - uneven} frames out of {frames}`)
		fx:Destroy()
		clean(world)
	end
end)

test("the smoke of the shoulders never stops after the release", function()
	for quality = 1, 3 do
		for seed = 1, 4 do
			local world, fx = start({ height = FLAT, seed = seed * 31 }, quality)
			local last = nil
			play(world, fx, 60, 7, 12, function(t)
				if t < 8.06 then
					return
				end
				local amount, high = 0, 0
				for _, beam in world.dump().beams do
					if beam.texture == "TEX_Trunk" or beam.texture == "TEX_RibbonA" or beam.texture == "TEX_RibbonB" then
						local smoke = beam.alpha * (beam.width[1] + beam.width[2]) / 2
						amount += smoke
						high += if beam.a[2] > 4 then smoke else 0
					end
				end
				for _, part in world.dump().parts do -- the scarf, which takes the place of the ribbons after the nine seconds
					if t > 9 and (part.name == "PuffA" or part.name == "PuffB") then
						high += if part.frame[2] > 4 then part.size[1] * 0.3 else 0
					end
				end
				assert(high > 1, `{high} studs of smoke above the chest at {t}, quality {quality}`)
				assert(not last or t < 8.3 or math.abs(amount - last) < 4, `the smoke jumps from {last} to {amount} at {t}`)
				last = amount
			end)
			fx:Destroy()
			clean(world)
		end
	end
end)

test("dark energy lies along the limbs while they turn dark, then the ink of the contour comes back", function()
	for quality = 1, 3 do
		local world, fx = start({ height = FLAT }, quality)
		world.camera.CFrame = Mock.CFrame.lookAt(SPOT, Vector3.new(0, 5, 0))
		local outline, reddest = nil, 0
		local tongues, along, flames, drops, frames = 0, 0, 0, 0, 0
		play(world, fx, 60, 2, 9.5, function(t, rig)
			local function at(name)
				return rig:Point(name).Position
			end
			outline = rig.model:FindFirstChild("Ink_Limbs")
			reddest = math.max(reddest, outline.Color.R)
			if t < 3.3 or t > 4.3 then
				return
			end
			frames += 1
			local names, dump = seen(world)
			drops += names.Ink or 0
			local between = 0
			for _, part in dump.parts do
				if part.name ~= "SwirlR" and part.name ~= "SwirlL" then
					continue
				end
				tongues += 1
				local frame, size = CFrame.new(table.unpack(part.frame)), part.size
				local place = frame.Position
				assert(size[3] < 0.6 and size[1] < 1.3 and size[2] < 4.6, `a tongue of {size[1]} x {size[2]} x {size[3]}`)
				assert(apart(SPOT, at("Head"), place) > 1.2, `dark energy on the face at {t}`)
				if place.Y < 3 then
					between += if math.abs(place.X) < 1 then 1 else 0
					continue
				end
				local side = if place.X > 0 then "Right" else "Left"
				local fist, elbow, shoulder = at(side .. "Fist"), at(side .. "Elbow"), at(side .. "Shoulder")
				along += math.max(math.abs(frame.YVector:Dot((elbow - fist).Unit)), math.abs(frame.YVector:Dot((shoulder - elbow).Unit)))
			end
			assert(between <= 1, `{between} dark shapes between the legs at {t}`)
			for _, beam in dump.beams do
				flames += if beam.texture == "TEX_Whip" and beam.color[1] < 0.2 then 1 else 0
			end
		end)
		assert(tongues / frames > ({ 5, 9, 14 })[quality], `{tongues / frames} tongues, quality {quality}`)
		assert(along / tongues > 0.6, `the tongues do not follow the arms: {along / tongues}`)
		assert(flames / frames > ({ 1, 2, 3 })[quality] and drops / frames > 2, `{flames / frames} flames and {drops / frames} drops`)
		assert(reddest > 0.6, "the edge of the limbs never turned red")
		assert(outline.Material.Name == "SmoothPlastic" and outline.Color.R < 0.1, "the contour is still red after the transformation")
		fx:Destroy()
		clean(world)
		world, fx = start({ height = FLAT }, quality)
		local rig = play(world, fx, 60, 4, 6)
		assert(rig.model:FindFirstChild("Ink_Limbs").Material.Name == "Neon", "not lit")
		fx:Destroy()
		assert(rig.model:FindFirstChild("Ink_Limbs").Material.Name == "SmoothPlastic", "a stopped transformation leaves a red contour")
	end
end)

test("the shockwave rises outside the body, stays strong until the edge and never hides him", function()
	local world, fx = start({ height = FLAT }, 3)
	world.camera.CFrame = Mock.CFrame.lookAt(SPOT, Vector3.new(0, 5, 0))
	local toEye = (SPOT * Vector3.new(1, 0, 1)).Unit
	local tall, flash, lines, rings = 0, 0, 0, 0
	play(world, fx, 60, 7.5, 9, function(t)
		local share, names, dump = world.Timeline.shock(t), seen(world)
		local radius = share * world.Config.Aura.Radius
		for _, p in dump.particles do
			if p.name == "Flash" or p.name == "Glow" then
				flash += if p.name == "Flash" then 1 else 0
				assert(p.z < -3, `{p.name} is in front of the body`)
				assert(t < 8.3, `{p.name} stays until {t}`)
			end
		end
		local count = 0
		for _, part in dump.parts do
			count += if part.name == "Ring" and part.size[1] > 8.5 then 1 else 0 -- smaller: the toes
		end
		rings = math.max(rings, count)
		for _, beam in dump.beams do
			if beam.texture == "TEX_Shock" and share < 0.88 then
				local high, out = beam.width[1] / 2, Vector3.new(beam.a[1], 0, beam.a[3]).Unit
				tall = math.max(tall, high)
				assert(radius > 6, `the wave is seen at {radius} studs, on the body`)
				assert(radius < 13.2 or beam.alpha > 0.95 and beam.bright > 1.6, `alpha {beam.alpha}, brightness {beam.bright} at {share} of the way`)
				assert(if out:Dot(toEye) > 0.85 then high < 2.4 else out:Dot(toEye) > 0.3 or radius < 13 or high > 3, `{high} studs high at {radius} studs`)
			elseif beam.texture == "TEX_Wind" and not beam.face then
				lines += 1
				assert(beam.a[2] < 0.5 and beam.b[2] < 0.5, "a line of speed is not on the floor")
			end
		end
		assert(radius < 8 or share > 0.85 or names.TEX_Shock, "no wave")
	end)
	assert(tall > 5 and flash > 4 and flash < 14 and rings == 2 and lines > 100, `{tall} studs high, a flash of {flash} frames, {rings} rings, {lines} lines`)
	fx:Destroy()
	clean(world)
end)

test("the stones: few, lifted, never in front of him nor near the lens, then thrown out and up", function()
	for _, spot in { SPOT, Vector3.new(-9, 6, -10), Vector3.new(0, 3, -12), Vector3.new(14, 12, 3) } do
		for quality = 1, 3 do
			local world, fx = start({ height = FLAT, seed = quality * 7 }, quality)
			world.camera.CFrame = Mock.CFrame.lookAt(spot, Vector3.new(0, 5, 0))
			local lifted, thrown, highest, farthest = 0, 0, 0, 0
			play(world, fx, 60, 0, 9.5, function(t)
				local count, up = 0, 0
				for _, part in world.dump().parts do
					if part.name ~= "RockA" and part.name ~= "RockB" then
						continue
					end
					local place = Vector3.new(part.frame[1], part.frame[2], part.frame[3])
					local size = math.max(part.size[1], part.size[2], part.size[3])
					if size < 0.05 or place.Y < -size / 2 then
						continue
					end
					count += 1
					assert((spot - place).Magnitude > 6, `a stone {(spot - place).Magnitude} studs from the lens at {t}`)
					local flat = place * Vector3.new(1, 0, 1)
					local isBefore = (spot - place).Magnitude < spot.Magnitude - 2
					assert(not isBefore or flat.Unit:Dot((spot * Vector3.new(1, 0, 1)).Unit) < 0.64, `a stone between the eye and the fighter at {t}`)
					if t < 8 then
						assert(size < 0.6, `a stone of {size} studs`)
						up += if place.Y > 0.5 then 1 else 0
					else
						thrown = math.max(thrown, count)
						highest, farthest = math.max(highest, place.Y), math.max(farthest, away(part.frame))
					end
				end
				assert(t >= 8 or count <= ({ 3, 5, 7 })[quality], `{count} stones at {t}`)
				if t > 4.3 and t < 4.7 then
					lifted = math.max(lifted, up)
				end
			end)
			assert(lifted >= ({ 1, 2, 3 })[quality], `{lifted} stones are lifted, quality {quality}`)
			assert(thrown >= ({ 2, 4, 7 })[quality] and highest > 5 and farthest > 12, `{thrown} stones thrown, {highest} studs high, {farthest} studs away`)
			fx:Destroy()
			clean(world)
		end
	end
end)

test("cracks do not hang in the air, the wave crosses a crate and leans on a slope", function()
	for _, half in { 2, 7 } do -- a pier
		local world, fx = start({ height = function(x)
			return if math.abs(x) < half then 0 else -12, false
		end }, 3)
		play(world, fx, 60, 7.5, 9)
		local star = world.workspace:FindFirstChild("Cracks", true)
		local isShown = star:FindFirstChildWhichIsA("Decal").Transparency < 1
		assert(if half == 2 then not isShown else isShown and star.Size.X <= 2 * half + 0.8, `cracks of {star.Size.X} studs on a pier of {2 * half}`)
		fx:Destroy()
		clean(world)
	end
	local world, fx = start({ height = function(x, z) -- a crate 8 studs high
		return if math.abs(x - 17) < 4 and math.abs(z) < 4 then 8 else 0, false
	end }, 3)
	play(world, fx, 60, 7.5, 8.95, function()
		for _, beam in world.dump().beams do
			assert(beam.texture ~= "TEX_Shock" or beam.a[2] < 2.6 and beam.b[2] < 2.6, "the wave climbs on a crate")
		end
	end)
	fx:Destroy()
	clean(world)
	world, fx = start({ height = function(x)
		return x * 0.25, false
	end }, 3)
	play(world, fx, 60, 7.5, 8.6)
	local ring = wave(world)
	assert(ring and ring.Transparency < 0.05, "the ring is hidden on a plain slope")
	assert(math.abs(ring.CFrame.YVector:Dot(Vector3.new(-0.25, 1, 0).Unit)) > 0.995, `the ring looks at {ring.CFrame.YVector} on a slope`)
	fx:Destroy()
	clean(world)
end)

test("what the nine seconds need is thrown away after them", function()
	local function count(world)
		return #world.workspace:FindFirstChild("TransformationFx"):GetDescendants()
	end
	local world, fx = start({ height = FLAT }, 3)
	local most = 0
	play(world, fx, 30, 0, 12.7, function()
		most = math.max(most, count(world))
	end)
	local after = count(world)
	assert(after < most * 0.55, `{after} instances out of {most} are kept`)
	fx:Destroy()
	clean(world)
	world, fx = start({ height = FLAT }, 3)
	play(world, fx, 30, 9.5, 10)
	assert(count(world) == after, `{count(world)} instances for a player who is already transformed, instead of {after}`)
	fx:Destroy()
	clean(world)
	return `{most} instances, then {after}`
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

-- Once transformed -----------------------------------------------------------------------------------------------------------

-- A player already transformed: world, fx and a function that runs some seconds. Options of run: fps, speed (studs per second forward),
-- hit (1 to 4) and age (when it is first heard of), body (frames per second of the body alone), each(clock, dt).
local function rested(quality, options)
	local world, fx = start(options or { height = FLAT }, quality)
	world.camera.CFrame = Mock.CFrame.lookAt(Vector3.new(4, 8, 12), Vector3.new(0, 5, 0))
	local rig = world.rig()
	fx:SetRig(rig)
	local t = 9
	local function run(seconds, o)
		local o, clock = o or {}, 0
		local dt = 1 / (o.fps or 60)
		local age = o.age or 0
		if o.hit then
			fx:Strike(o.hit, age)
		elseif o.kong then -- age of a Kong Gun that starts here, or is heard of in its middle
			age = o.kong
			fx:Attack("KongGun", age)
		end
		while clock < seconds do
			clock += dt
			t += dt
			if o.kong then
				local rules = world.Config.Attacks.KongGun
				o.speed = if age >= rules.Launch and age < rules.At then rules.Dash else 0
			end
			world.root.CFrame += Vector3.new(0, 0, -(o.speed or 0) * dt)
			world.root._data.AssemblyLinearVelocity = Vector3.new(0, 0, -(o.speed or 0))
			world.camera.CFrame += Vector3.new(0, 0, -(o.speed or 0) * dt)
			rig:Play(t)
			age += dt
			if o.kong then
				rig:Punch(age)
			elseif o.hit then
				rig:Swing(o.hit, if o.body then math.floor(age * o.body) / o.body else age)
			end
			fx:Transformed(dt)
			world.step(dt)
			if o.each then
				o.each(clock, dt, age)
			end
		end
	end
	return world, fx, run, rig
end
local function blades(world) -- the white beams of the cuts
	local list = {}
	for _, beam in world.dump().beams do
		if beam.texture == "TEX_White" or beam.texture == "" then -- "": without the imported pictures
			table.insert(list, beam)
		end
	end
	return list
end
local function lumps(world)
	local list = {}
	for _, part in world.dump().parts do
		if part.name == "PuffA" or part.name == "PuffB" then
			table.insert(list, { at = Vector3.new(part.frame[1], part.frame[2], part.frame[3]), size = math.min(part.size[1], part.size[2]), long = math.max(part.size[1], part.size[2]) })
		end
	end
	return list
end
local function named(world, name) -- living particles of this name
	local count = 0
	for _, p in world.particles do
		count += if p.from.Name == name then 1 else 0
	end
	return count
end

test("a blow draws one white cut along the way of the fist, the same at 30, 60 and 144 fps, gone in time", function()
	local notes = {}
	for quality = 1, 3 do
		for index = 1, 4 do
			local reach = {}
			for _, fps in { 30, 60, 144 } do
				local world, fx, run = rested(quality)
				run(0.5)
				local hit, life = world.Config.Strike.Hits[index], world.Config.Effects.StreakLife
				local first, last, longest, middle = nil, 0, 0, Vector3.zero
				run(hit.Length, { hit = index, fps = fps, each = function(_, dt, age)
					local list = blades(world)
					if #list == 0 then
						return
					end
					first, last = first or age, age
					local far = 0
					for _, beam in list do
						assert(beam.color[1] > 0.99 and beam.alpha > 0.05, "a cut that is not white")
						assert(math.max(beam.width[1], beam.width[2]) < 2.6, `a blade {beam.width[2]} studs wide`)
						for _, at in { beam.a, beam.b } do
							local place = Vector3.new(at[1], at[2], at[3])
							assert(place.Magnitude < 20, `a cut {place} away from the fighter`)
							assert(place.Y > 1, "a cut in the floor")
							far = math.max(far, away(at))
							middle += if age == first then place * Vector3.new(1, 0, 1) else Vector3.zero -- it starts beside the arm
						end
						longest = math.max(longest, (Vector3.new(beam.a[1], beam.a[2], beam.a[3]) - Vector3.new(beam.b[1], beam.b[2], beam.b[3])).Magnitude)
					end
					reach[fps] = math.max(reach[fps] or 0, far)
				end })
				local side = if world.Config.Effects.StrikeFists[index] == "RightFist" then 1 else -1
				assert(first and first > hit.At - 0.08 and first < hit.At + 1 / fps + 0.001, `hit {index} at {fps} fps: the cut starts at {first}`)
				assert(last < hit.At + life + 2 / fps + 0.02, `hit {index} at {fps} fps: the cut stays until {last}`)
				assert(last - first > 0.12, `hit {index} at {fps} fps: seen for {last - first} s`)
				assert(longest > 5, `hit {index} at {fps} fps: {longest} studs long`)
				assert(middle.X * side > 0, `hit {index} at {fps} fps: the cut is on the wrong side, {middle}`)
				run(0.1)
				assert(#blades(world) == 0, "something stays of the cut")
				fx:Destroy()
				clean(world)
			end
			assert(math.abs(reach[30] - reach[144]) < 3, `hit {index}: {reach[30]} studs at 30 fps, {reach[144]} at 144`)
			notes[index] = math.floor(reach[60] * 10) / 10
		end
	end
	return `reach {table.concat(notes, ", ")} studs`
end)

test("blows in a row, heard of late, cut short, or without a swing", function()
	for quality = 1, 3 do
		local world, fx, run = rested(quality)
		run(1)
		local before = world.created
		for _ = 1, 3 do
			for index = 1, 4 do -- each one interrupts the end of the one before
				local hit = world.Config.Strike.Hits[index]
				local isSeen = false
				run(hit.At + 0.06, { hit = index, each = function()
					isSeen = isSeen or #blades(world) > 0
				end })
				assert(isSeen, `no cut for hit {index} in a series`)
				fx:Impact(world.root.CFrame.Position + Vector3.new(0, 0, -8), index)
			end
		end
		assert(world.created == before, `{world.created - before} instances made by the blows`)
		run(0.8)
		assert(#blades(world) == 0, "a cut stays after the series")
		-- heard of after the blow: nothing to follow any more, and nothing that stays
		for _, age in { 0.3, 0.6, 5 } do
			run(0.5, { hit = 1, age = age })
			assert(#blades(world) == 0, `a cut that stays, first heard of at {age}`)
		end
		-- the fist does not move: no cut
		fx:Strike(2, 0)
		run(0.5, { each = function()
			assert(#blades(world) == 0, "a cut without a swing")
		end })
		-- the body moves 30 times per second, the effects 144 times
		local seen = 0
		run(0.43, { fps = 144, hit = 1, body = 30, each = function()
			seen = math.max(seen, #blades(world))
		end })
		assert(seen >= ({ 7, 10, 13 })[quality], `{seen} blades when the body skips frames`)
		run(0.2)
		assert(#blades(world) == 0, "a cut stays")
		fx:Strike(0, 0)
		fx:Strike(9, 0)
		run(0.2)
		-- stopped at every moment of a blow
		fx:Destroy()
		clean(world)
		for i = 1, 12 do
			local other, effects, go = rested(quality)
			go(0.2)
			go(i * 0.035, { hit = i % 4 + 1 })
			effects:Impact(Vector3.new(0, 3, -8), i % 4 + 1)
			go(0.02)
			effects:Destroy()
			clean(other)
			effects:Strike(1, 0)
			effects:Impact(Vector3.zero, 1)
			clean(other)
		end
	end
end)

test("a blow that lands: short, white, its star behind the enemy; warm for the last hit only", function()
	for quality = 1, 3 do
		for index = 1, 4 do
			local world, fx, run = rested(quality)
			run(1)
			local isLast = world.Config.Strike.Hits[index].Throw ~= nil
			local at = Vector3.new(0, 3, -9)
			fx:Impact(at, index)
			assert(named(world, "Star") > 0 and named(world, "Heart") == 1 and named(world, "Ray") > 2 and named(world, "Fleck") > 0, "a piece is missing")
			local ring, light, star, widest = 0, 0, 0, 0
			run(0.5, { each = function(clock)
				local dump = world.dump()
				for _, p in dump.particles do
					if p.name == "Star" then
						assert(p.z <= -2, "the star hides the enemy")
						star, widest = clock, math.max(widest, p.size)
					elseif p.name == "Heart" then
						assert(clock < 0.12, `the heart hides the enemy until {clock}`)
						assert((p.color[3] < 0.5) == isLast, `hit {index}: heart of colour {p.color[1]}, {p.color[2]}, {p.color[3]}`)
					elseif p.name == "Warmth" then
						assert(isLast and p.z < 0, "a warm light for a first hit")
					elseif p.name == "Fleck" then
						assert(p.color[1] < 0.2, "the sparks are not dark")
					end
					if p.name == "Ray" or p.name == "Fleck" or p.name == "Warmth" then
						assert(clock < 0.4, `{p.name} is still there at {clock}`)
					end
				end
				for _, part in dump.parts do
					if part.name == "Ring" and part.frame[2] > 1 then
						ring = math.max(ring, part.size[1] / 2)
						assert(clock < 0.36, "the ring stays")
					end
				end
				light = math.max(light, dump.light or 0)
			end })
			assert(star < 0.2 and widest > (if isLast then 13 else 8) and widest < 19, `a star of {widest} studs until {star}`)
			assert(ring > (if isLast then 6 else 3) and ring < 8, `a ring of {ring} studs`)
			assert((light > 0) == isLast, `a light of {light} for hit {index}`)
			assert(not world.dump().light, "the light stays on")
			fx:Destroy()
			clean(world)
		end
	end
end)

test("eight enemies at once: each has its star, within the budget, and no flash when the player wants less motion", function()
	for quality = 1, 3 do
		local world, fx, run = rested(quality)
		run(1)
		local before = world.created
		for i = 1, 8 do
			fx:Impact(Vector3.new(i - 4.5, 3, -9), 4)
		end
		run(1 / 60)
		assert(named(world, "Star") >= 8, `{named(world, "Star")} stars for 8 enemies`)
		assert(world.peak < CAP[quality], `{world.peak} living particles`)
		assert(world.created == before, "instances made by the blows")
		run(0.6)
		assert(named(world, "Star") + named(world, "Ray") + named(world, "Fleck") + named(world, "Warmth") == 0, "something stays")
		world.services.GuiService.ReducedMotionEnabled = true
		fx:Impact(Vector3.new(0, 3, -9), 4)
		assert(named(world, "Star") + named(world, "Heart") + named(world, "Warmth") == 0 and named(world, "Ray") > 0, "a flash for who asked for none")
		run(0.1, { each = function()
			assert(not world.dump().light, "a flash of light for who asked for none")
		end })
		fx:Destroy()
		clean(world)
	end
end)

test("the toes: a tiny star and a thin ring at each touch, in the nine seconds and after, and no dust", function()
	for quality = 1, 3 do
		local world, fx = start({ height = FLAT }, quality)
		local touches, known, landed, dust = 0, {}, 0, 0
		local rig = play(world, fx, 60, 4.5, 14, function(t, body)
			for _, p in world.particles do
				if known[p] then
					continue
				end
				known[p] = true
				if p.from.Name == "Tap" then
					touches += 1
					assert(p.at.Y > 0 and p.at.Y < 0.5 and away({ p.at.X, 0, p.at.Z }) < 3, `a star at {p.at}`)
					assert(body.landed == landed + 1, "a star without a touch")
					landed = body.landed
				elseif t > 9.1 and string.sub(p.from.Name, 1, 4) == "Dust" then
					dust += 1
				end
			end
		end)
		assert(touches == rig.landed and touches >= 6, `{touches} stars for {rig.landed} touches`)
		assert(dust == 0, `{dust} grains of dust`)
		fx:Destroy()
		clean(world)
		-- a real fall raises dust
		local other, effects, run, body = rested(quality)
		run(0.5)
		other.root._data.AssemblyLinearVelocity = Vector3.new(0, -70, 0)
		effects:Transformed(1 / 60)
		other.root._data.AssemblyLinearVelocity = Vector3.zero
		body.landed += 1
		effects:Transformed(1 / 60)
		assert(named(other, "Dust") + named(other, "DustB") > 0, "no dust after a fall")
		effects:Destroy()
		clean(other)
	end
end)

test("the scarf: one unbroken loop, always there, that follows a run and leaves the face, the fists and the floor free", function()
	local notes = {}
	for quality = 1, 3 do
		for _, fps in { 30, 60, 144 } do
			for _, speed in { 0, 34 } do
				local world, fx, run, rig = rested(quality)
				run(1.2, { fps = fps, speed = speed }) -- it grows
				local count, farthest, last = 0, 0, nil
				run(2, { fps = fps, speed = speed, each = function(clock, dt)
					local list = lumps(world)
					count = math.max(count, #list)
					assert(#list == count, `{#list} lumps out of {count} at {clock}`)
					local eye, root = world.camera.CFrame.Position, world.root.CFrame.Position
					local head = rig:Point("Head").Position
					for i, one in list do
						local nearest = math.huge
						for j, other in list do
							nearest = if i == j then nearest else math.min(nearest, (one.at - other.at).Magnitude - (one.long + other.long) / 2)
						end
						assert(nearest < 0.3, `a hole of {nearest} studs in the scarf at {clock}, {fps} fps, speed {speed}`)
						assert(one.at.Y - one.size / 2 > 0, `smoke in the floor, at {one.at}`)
						assert(apart(eye, head, one.at) > 1.2 or (eye - one.at).Magnitude > (eye - head).Magnitude, "smoke on the head")
						farthest = math.max(farthest, (one.at - root).Magnitude)
						if last and last[i] then
							assert((one.at - last[i] - Vector3.new(0, 0, -speed * dt)).Magnitude < 24 * dt + 0.1, `a lump jumps at {clock}`)
						end
					end
					last = {}
					for i, one in list do
						last[i] = one.at
					end
				end })
				assert(count >= ({ 16, 22, 30 })[quality], `{count} lumps, quality {quality}`)
				assert(farthest < 11, `a lump {farthest} studs from the fighter at {speed} studs/s`)
				notes[if speed == 0 then 1 else 2] = math.floor(farthest * 10) / 10
				fx:Destroy()
				clean(world)
			end
		end
	end
	return `at most {notes[1]} studs away standing, {notes[2]} running`
end)

test("the wind: lines and torn smoke only when he runs, pale blue and white wisps from time to time", function()
	for quality = 1, 3 do
		local counts = {}
		for _, speed in { 0, 34 } do
			local world, fx, run = rested(quality)
			run(1)
			local torn, frames, seen = 0, 0, { TEX_Wind = 0, blue = 0, wisp = 0 }
			run(4, { speed = speed, each = function()
				frames += 1
				torn += named(world, "Torn")
				for _, beam in world.dump().beams do
					seen.TEX_Wind += if beam.texture == "TEX_Wind" then 1 else 0
					seen.blue += if beam.texture ~= "TEX_Wind" and beam.color[1] < 0.7 then 1 else 0
					seen.wisp += if beam.color[1] > 0.95 then 1 else 0
				end
			end })
			assert(seen.blue > frames * 0.1 and seen.wisp > frames * 0.1, `{seen.blue} pale blue lights and {seen.wisp} wisps in {frames} frames, quality {quality}`)
			assert(world.peak < CAP[quality], `{world.peak} living particles`)
			counts[speed] = { torn / frames, seen.TEX_Wind / frames }
			fx:Destroy()
			clean(world)
		end
		assert(counts[0][1] == 0 and counts[0][2] == 0, "the wind of a run around a fighter who stands")
		local world, fx, run = rested(quality) -- the slide of a blow is not a run
		run(1)
		local function calm()
			assert(named(world, "Torn") == 0, "smoke torn off by the slide of a blow")
		end
		run(0.16, { hit = 4, speed = 26, each = calm })
		run(0.5, { each = calm })
		fx:Destroy()
		clean(world)
		assert(counts[34][1] > 0.8 and counts[34][2] > 0.3, `{counts[34][1]} puffs and {counts[34][2]} lines of wind, quality {quality}`)
	end
end)

test("once transformed: nothing when the camera is far, all of it back after, and a revert in the middle of a blow", function()
	for quality = 1, 3 do
		local world, fx, run, rig = rested(quality)
		run(1.5)
		local near = world.camera.CFrame
		run(0.12, { hit = 1 })
		world.camera.CFrame = CFrame.new(0, 10, 400)
		run(0.5)
		fx:Strike(2, 0)
		fx:Impact(Vector3.new(0, 3, -9), 4)
		run(0.3, { each = function()
			local dump = world.dump()
			assert(#dump.particles + #dump.beams + #dump.parts == 0 and not dump.light, "drawn from too far")
		end })
		world.camera.CFrame = near
		run(0.2)
		assert(#lumps(world) >= 14, `{#lumps(world)} lumps when the camera is back`)
		run(0.18, { hit = 4, age = 0.13 })
		fx:Impact(Vector3.new(0, 3, -9), 4)
		fx:Revert(world.root.CFrame)
		rig.dead = true
		for i = 1, 150 do
			world.step(1 / 60)
			world.heartbeat(1 / 60)
			if i == 60 then
				local names, dump = seen(world)
				assert(#blades(world) == 0 and not names.Ring and not names.Star and not dump.light, "the blow stays after the revert")
				assert(not (names.PuffA or names.PuffB), "the scarf stays after the revert")
			end
		end
		clean(world)
	end
end)

-- Kong Gun -------------------------------------------------------------------------------------------------------------------

local AHEAD = Vector3.new(0, 0, -1)
local FLASHES = { "Nova", "Spikes", "Spring", "Contact", "Clash", "Halo", "Warmth" }
-- Names of what only a Kong Gun shows, whatever its picture. Beams: speed lines and blades are pictures of its own.
local function marks(world)
	local names, dump = seen(world)
	local list = {}
	for _, name in { "Nova", "Spikes", "Spring", "Contact", "Clash", "Halo", "Warmth", "Splinter", "Sliver", "Pull", "PullRed", "Grit", "Fold", "Wall", "Lens", "RockA", "RockB", "TEX_Shard", "TEX_White" } do
		if names[name] then
			table.insert(list, `{names[name]} {name}`)
		end
	end
	return list, names, dump
end
local function spot(item) -- of a particle or of a part
	local at = item.at or item.frame
	return Vector3.new(at[1], at[2], at[3])
end
local function count(list, name)
	local n = 0
	for _, item in list do
		n += if (item.name or item.texture) == name then 1 else 0
	end
	return n
end

test("Kong Gun: each thing at its time, the same at 30, 60 and 144 fps", function()
	for _, fps in { 30, 60, 144 } do
		local world, fx, run, rig = rested(3)
		run(2)
		world.camera.CFrame = Mock.CFrame.lookAt(Vector3.new(16, 6, -2), Vector3.new(0, 4, -4)) -- from the side: all of it is seen
		local rules = world.Config.Attacks.KongGun
		local late, first, last, most = 1 / fps + 1e-3, {}, {}, 0
		local lances, rings = 0, 0
		run(2, { fps = fps, kong = 0, each = function(_, _, age)
			local _, names, dump = marks(world)
			for name in names do
				first[name] = first[name] or age
				last[name] = age
			end
			local folds, before, now = names.Fold or 0, 0, 0
			for _, at in rules.Jerks do
				now += if age >= at then 1 else 0
				before += if age - late >= at then 1 else 0
			end
			if age < rules.At then
				assert(folds >= before and folds <= now, `{fps} fps, {age} s: {folds} folds instead of {now}`)
			end
			most = math.max(most, folds)
			local fist, elbow = rig:Point("LeftFist").Position, rig:Point("LeftElbow").Position
			local list = {}
			for _, part in dump.parts do
				if part.name == "Fold" then -- on the forearm of the left arm, across it, never on the sleeve
					local long, axis = (fist - elbow).Magnitude, (fist - elbow).Unit
					local off = spot(part) - fist
					local back = -off:Dot(axis)
					assert(back > -0.6 and back < math.max(long, 1.4) + 0.2 and (off + axis * back).Magnitude < 0.3, `{age} s: a fold is {back} studs behind the fist, the elbow {long}`)
					local up = Vector3.new(part.frame[5], part.frame[8], part.frame[11])
					assert(math.abs(up:Dot(axis)) > 0.97, "a fold is not across the arm")
					assert(part.size[2] > 0.5, `{age} s: a fold as thin as a blade, {part.size[2]} studs`)
					assert(part.size[1] / 2 < 2.8, `{age} s: a fold of {part.size[1] / 2} studs around the arm`)
					table.insert(list, { back = back, wide = part.size[1] / 2 })
				end
			end
			if age > rules.Launch + 0.1 and age < rules.At - 0.04 then -- a ball: they cover its front only, larger and larger from the fist
				table.sort(list, function(a, b)
					return a.back < b.back
				end)
				for i, fold in list do
					local last = list[i - 1]
					assert(fold.back < 1.2, `{age} s: a fold {fold.back} studs behind the fist, the ball is not smooth there`)
					assert(not last or fold.wide > last.wide + 0.08 and fold.back - last.back > 0.3, `{age} s: the folds are not smaller and smaller towards the fist`)
				end
				assert(#list == 4 and list[1].wide < 1.8 and list[4].wide > 2, "the front of the ball")
			end
			if age >= rules.At + 0.02 and age < rules.At + 0.06 then
				local n, whole = 0, 0
				for _, beam in dump.beams do
					local a, b = Vector3.new(beam.a[1], beam.a[2], beam.a[3]), Vector3.new(beam.b[1], beam.b[2], beam.b[3])
					if beam.texture == "TEX_Shard" and (a - b).Magnitude > 7 and math.min((a - fist).Magnitude, (b - fist).Magnitude) < 5 then
						n += 1
						whole += if beam.color[1] > 0.9 and beam.color[3] > 0.9 then 1 else 0
					end
				end
				lances = math.max(lances, n)
				assert(n == 0 or whole == 1, "the blade has no white heart")
				for _, part in dump.parts do
					local up = Vector3.new(part.frame[5], part.frame[8], part.frame[11])
					if part.name == "Ring" and (spot(part) - fist).Magnitude < 2.5 and math.abs(up:Dot(AHEAD)) > 0.8 then
						rings += 1
					end
				end
			end
		end })
		assert(most == #rules.Jerks, `{most} folds`)
		assert(lances == 5 and rings > 0, `{lances} blades along the way of the fist, {rings} rings across it`)
		local function between(name, a, b, c)
			assert(first[name] and first[name] >= a - 1e-3 and first[name] <= b + late and last[name] <= c + late, `{fps} fps: {name} from {first[name]} to {last[name]} s, wanted from {a}-{b} to {c}`)
		end
		between("Nova", 0, 0, 0.21)
		between("Warmth", 0, 0, 0.36)
		between("Pull", 0.05, 0.12, rules.Launch + 0.16)
		between("Wall", rules.Launch, rules.Launch, rules.Launch + 0.34)
		between("Spring", rules.Launch, rules.Launch, rules.At)
		between("Spikes", rules.Launch, rules.Launch + 0.04, rules.At + 0.26)
		between("Lens", rules.At, rules.At, rules.At + 0.23)
		assert(last.Fold <= rules.At + 0.045 + late, `a fold until {last.Fold} s`)
		assert(not first.Contact and not first.Halo and not first.Grit, "an impact without any blow that lands")
		local left = marks(world)
		assert(#left == 0, `{fps} fps, still there after the attack: {table.concat(left, ", ")}`)
		assert(#lumps(world) >= 20, "the scarf did not come back")
		fx:Destroy()
		clean(world)
	end
end)

test("Kong Gun: within the budget, nothing made after the first one, its stock in small pieces", function()
	local notes = {}
	for quality = 1, 3 do
		for _, fps in { 20, 60 } do
			local world, fx, run = rested(quality, { height = FLAT, longest = true })
			run(2)
			world.peak = 0
			local before, biggest, made, rays = world.created, 0, world.created, 0
			local cost, frames = 0, 0
			local function blowLands(age, dt)
				local at = world.Config.Attacks.KongGun.At
				if age >= at and age - dt < at then
					fx:AttackImpact("KongGun", world.root.Position + AHEAD * (world.Config.Attacks.KongGun.Gap - 1), AHEAD, true)
				end
			end
			run(1.25, { fps = fps, kong = 0, each = function(_, dt, age)
				biggest = math.max(biggest, world.created - made)
				made = world.created
				blowLands(age, dt)
			end })
			local stock = world.created - before
			world.created = 0
			for _ = 1, 3 do
				world.raycasts = 0
				local began = os.clock()
				run(1.25, { fps = fps, kong = 0, each = function(_, dt, age)
					rays = math.max(rays, world.raycasts)
					world.raycasts = 0
					frames += 1
					blowLands(age, dt)
				end })
				cost += os.clock() - began
			end
			assert(world.created == 0, `{world.created} instances made by the next attacks`)
			assert(world.peak <= CAP[quality], `{world.peak} particles`)
			assert(biggest <= 90, `{biggest} instances made in one frame`)
			assert(rays <= 6, `{rays} rays in one frame`)
			if fps == 60 then
				table.insert(notes, `quality {quality}: peak {world.peak} particles, {stock} instances, at most {biggest} in a frame, {math.floor(cost / frames * 1e6)} us per frame here`)
			end
			fx:Destroy()
			clean(world)
		end
	end
	return table.concat(notes, "; ")
end)

-- The drawn stars are open in the middle. What is filled by half or more, read in TEX_Spikes and TEX_Nova: from and to, in shares of the
-- radius, for each of the four drawings; the last two are thin points with air between them.
local FILLED = { [0] = { 0.2, 0.5 }, { 0.3, 0.6 }, { 1, 0 }, { 1, 0 } }
local STARS = { Nova = true, Spikes = true, Spring = true, Contact = true, Clash = true }

local function bend(a, p, q, b, x) -- a place of the curve of a beam
	local y = 1 - x
	return a * (y * y * y) + p * (3 * y * y * x) + q * (3 * y * x * x) + b * (x * x * x)
end

test("Kong Gun: from behind, nothing stays in front of the arm, the head or the legs; no white spikes on the fist when it lands", function()
	local worst, who, white = 0, "", 0
	for case = 1, 12 do
		local quality = if case % 2 == 0 then 3 else 1
		local world, fx, run, rig = rested(quality, { height = FLAT, seed = case * 131 })
		run(1.4 + case * 0.37)
		local since, spikes, moved = {}, 0, Vector3.zero
		local gap = if case % 3 == 0 then 5 else world.Config.Attacks.KongGun.Gap -- studs: of the enemy
		run(world.Config.Attacks.KongGun.Length, { kong = 0, each = function(_, dt, age)
			local at = world.Config.Attacks.KongGun.At
			if age >= at and age - dt < at then
				fx:AttackImpact("KongGun", world.root.Position + AHEAD * (gap - 1), AHEAD, true)
			end
			if case % 4 > 1 then -- the camera of the player goes aside, as in CameraRig.luau; in the others, the one of somebody else stays
				local rules, smooth = world.Config.Attacks.KongGun, world.Timeline.smooth
				local look, back = rules.Camera, rules.Launch + rules.Camera.Stay
				local goal = Vector3.new(look.Aside, look.Up, 0) * (smooth(0, rules.Launch, age) * (1 - smooth(back, back + look.Home, age)))
				world.camera.CFrame *= CFrame.new(goal - moved)
				moved = goal
			end
			local eye, dump = world.camera.CFrame.Position, world.dump()
			for _, name in { "Head", "LeftShoulder", "LeftElbow", "LeftFist", "LeftFoot", "RightFoot" } do
				local place, chest = rig:Point(name).Position, rig:Point("Chest").Position
				if string.find(name, "Foot") and place.Y > 1.5 and place.Z < chest.Z then
					since[name] = 0
					continue -- tucked up in front of his hips: his own body is between them and the eye
				end
				local deep = (place - eye).Magnitude
				local function hides(where, half, toEye, hole) -- half: of its thickness. Hidden: the middle of this part of the body is covered
					local far = (where - eye).Magnitude - toEye
					local off = apart(eye, where, place) * deep / far
					return far < deep - 1.2 and off < half and off >= (hole or 0)
				end
				local veiled, stars = nil, false
				for _, p in dump.particles do
					local filled = if STARS[p.name] then FILLED[p.frame] else { 0, 0.7 }
					if p.alpha > 0.3 and hides(spot(p), p.size / 2 * filled[2], p.z, p.size / 2 * filled[1]) then
						veiled = p.name
					end
				end
				if name == "LeftFist" and age >= at and age < at + 0.15 then -- the whole fist, 9 places of it: half of it is enough
					local covered, right, up = 0, world.camera.CFrame.RightVector, world.camera.CFrame.UpVector
					for i = 0, 8 do
						local angle = i / 8 * 2 * math.pi
						local spotted = if i == 0 then place else place + (right * math.cos(angle) + up * math.sin(angle)) * 1.3
						for _, p in dump.particles do
							local filled, far = STARS[p.name] and FILLED[p.frame], (spot(p) - eye).Magnitude - p.z
							local off = apart(eye, spot(p), spotted) * deep / far
							if filled and p.alpha > 0.3 and far < deep and off >= p.size / 2 * filled[1] and off < p.size / 2 * filled[2] then
								covered += 1
								break
							end
						end
					end
					stars = covered >= 5
				end
				for _, part in dump.parts do
					if (part.name == "PuffA" or part.name == "PuffB") and hides(spot(part), part.size[1] * 0.45, 0) then
						veiled = part.name
					end
				end
				for _, beam in dump.beams do
					local a, b = Vector3.new(beam.a[1], beam.a[2], beam.a[3]), Vector3.new(beam.b[1], beam.b[2], beam.b[3])
					local p = a + Vector3.new(beam.a[4], beam.a[7], beam.a[10]) * beam.curve[1]
					local q = b - Vector3.new(beam.b[4], beam.b[7], beam.b[10]) * beam.curve[2]
					for i = 0, 8 do
						if beam.alpha > 0.3 and math.max(beam.width[1], beam.width[2]) > 0.5 and hides(bend(a, p, q, b, i / 8), (beam.width[1] + (beam.width[2] - beam.width[1]) * i / 8) * 0.3, 0) then
							veiled = beam.texture
						end
					end
				end
				spikes += if stars then 1 else 0
				since[name] = if veiled then (since[name] or 0) + 1 else 0
				if since[name] > worst then
					worst, who = since[name], `{name} by {veiled} at {math.floor(age * 1000)} ms`
				end
			end
		end })
		white = math.max(white, spikes)
		fx:Destroy()
		clean(world)
	end
	assert(worst <= 3, `{worst} frames in a row: {who}`)
	assert(white <= 2, `{white} frames with white spikes on the fist that lands`)
	return `at most {worst} frames in a row: {who}; white spikes on the fist that lands: {white}`
end)

test("Kong Gun: interrupted at any moment, it melts away and the next one is whole", function()
	for quality = 1, 3, 2 do
		for _, at in { 0.02, 0.12, 0.3, 0.47, 0.52, 0.6, 0.7, 0.74, 0.8, 0.95, 1.2 } do
			local world, fx, run = rested(quality)
			run(1.2)
			run(at, { kong = 0 })
			fx:StopAttack()
			fx:StopAttack()
			run(0.15)
			local _, names = marks(world)
			assert(not names.Fold and not names.Nova and not names.Spikes and not names.TEX_Shard and not names.TEX_White and not names.Wall and not names.Lens, `stopped at {at} s: {table.concat(marks(world), ", ")}`)
			run(0.45)
			assert(#marks(world) == 0, `stopped at {at} s: {table.concat(marks(world), ", ")}`)
			run(0.48, { kong = 0 })
			assert(count(world.dump().parts, "Fold") == 4, `the next attack has {count(world.dump().parts, "Fold")} folds`)
			fx:Destroy()
			clean(world)
		end
	end
end)

test("Kong Gun: destroyed, reverted or out of sight at any moment", function()
	for i, at in { 0, 0.03, 0.11, 0.3, 0.5, 0.56, 0.69, 0.74, 0.8, 1, 1.4 } do
		for _, isHit in { true, false } do
			local function attack()
				local world, fx, run, rig = rested(1 + i % 3, { height = FLAT, wall = { z = -24, half = 9, top = 14 } })
				run(0.3)
				fx:Attack("KongGun", 0)
				run(at, { kong = 0 })
				if at > 0.7 then
					fx:AttackImpact("KongGun", Vector3.new(0, 3, -24), AHEAD, isHit)
					run(0.03)
				end
				return world, fx, run, rig
			end
			local world, fx, run = attack()
			fx:Destroy()
			fx:Attack("KongGun", 0)
			fx:AttackImpact("KongGun", Vector3.zero, AHEAD, isHit)
			fx:StopAttack()
			clean(world)

			local rig
			world, fx, run, rig = attack()
			fx:Revert(world.root.CFrame)
			rig.dead = true
			fx:Attack("KongGun", 0)
			for frame = 1, 150 do
				world.step(1 / 60)
				world.heartbeat(1 / 60)
				if frame == 70 then
					assert(#marks(world) == 0, `reverted at {at} s: {table.concat(marks(world), ", ")}`)
				end
			end
			clean(world)

			world, fx, run = attack()
			local near = world.camera.CFrame
			world.camera.CFrame = CFrame.new(0, 10, 400)
			run(0.02)
			fx:Attack("KongGun", 0.1)
			fx:AttackImpact("KongGun", Vector3.new(0, 3, -24), AHEAD, isHit)
			run(0.2, { each = function()
				local dump = world.dump()
				assert(#dump.particles + #dump.beams + #dump.parts == 0, "drawn from too far")
			end })
			world.camera.CFrame = near
			run(0.1)
			assert(#marks(world) == 0, `back in sight: {table.concat(marks(world), ", ")}`)
			fx:Destroy()
			clean(world)
		end
	end
end)

test("Kong Gun: seen from its middle, told twice, by somebody else", function()
	for _, case in { { 0.3, 2 }, { 0.46, 4 }, { 0.65, 4 }, { 0.9, 0 }, { 1.24, 0 }, { 5, 0 }, { -0.05, 0 } } do
		local world, fx, run = rested(2)
		run(1.2)
		run(0.02, { kong = case[1] })
		local _, names = marks(world)
		assert((names.Fold or 0) == case[2], `heard of at {case[1]} s: {names.Fold or 0} folds`)
		assert((names.Nova ~= nil) == (case[1] < 0.1) and not names.Spring, `heard of at {case[1]} s: a burst that is over`)
		run(1.8, { kong = case[1] + 0.02 })
		assert(#marks(world) == 0, table.concat(marks(world), ", "))
		fx:Destroy()
		clean(world)
	end
	local world, fx, run = rested(3)
	run(1.2)
	run(0.3, { kong = 0 })
	local folds = count(world.dump().parts, "Fold")
	local born = #world.particles
	fx:Attack("KongGun", 0.27) -- the server confirms what the player already sees
	run(0.017)
	assert(count(world.dump().parts, "Fold") == folds and count(world.dump().particles, "Nova") == 0 and math.abs(#world.particles - born) < 12, "the same attack began again")
	local two = world.Fx.new({ character = world.character, root = world.root, rig = world.rig(), isLocal = false, quality = 1 })
	two:Transformed(1 / 60)
	two:Attack("KongGun", 0)
	two:Transformed(1 / 60)
	two:Attack("Autre", 0)
	two:AttackImpact("Autre", Vector3.zero, AHEAD, true)
	two:StopAttack()
	two:Destroy()
	assert(count(world.dump().parts, "Fold") == folds, "the attack of one player ended the one of another")
	fx:Destroy()
	clean(world)
end)

test("Kong Gun on an enemy: spikes, a large ring across the way, then a tunnel that goes away with him", function()
	for quality = 1, 3 do
		for _, way in { AHEAD, Vector3.new(1, 0, 0), Vector3.new(0.6, 0, 0.8) } do
			local world, fx, run = rested(quality)
			run(1.5)
			local at = Vector3.new(0, 3, -9)
			fx:AttackImpact("KongGun", at, way * 3, true) -- a length that is not 1 changes nothing
			local far, most, wide, halo, blue, white = 0, 0, 0, 0, 0, 0
			run(0.9, { each = function(clock)
				local _, names, dump = marks(world)
				if clock < 0.03 then
					assert(names.Contact == 1 and names.Clash == 1, "no star around him")
					for _, p in dump.particles do
						if p.name == "Contact" then
							assert((spot(p) - at).Magnitude < 2.5 and p.z < 0, "the star is not behind him")
						end
					end
				end
				if clock > 0.1 then
					assert(not names.Clash, `a flash on him after {clock} s`)
				end
				local n = 0
				for _, beam in dump.beams do
					if beam.texture ~= "TEX_Shard" and beam.texture ~= "TEX_Glow" and beam.texture ~= "TEX_White" then
						continue
					end
					local a, b = Vector3.new(beam.a[1], beam.a[2], beam.a[3]), Vector3.new(beam.b[1], beam.b[2], beam.b[3])
					local head = (b - at):Dot(way)
					if beam.alpha > 0.02 and beam.curve[1] == 0 then -- never beside the one who gave the blow; the curls of his smoke are not straight
						assert((a - at):Dot(way) > 0 and head > 0, `{clock} s: a ray starts {math.min((a - at):Dot(way), head)} studs after the blow`)
					end
					if (b - a).Magnitude > 4 and (b - a).Unit:Dot(way) > 0.9 and head > 0 then
						n += 1
						far = math.max(far, head)
						if beam.color[3] > 0.9 and beam.color[1] < 0.6 then
							blue += 1
						elseif beam.color[1] > 0.8 then
							white += 1
						end
					end
				end
				most = math.max(most, n)
				for _, part in dump.parts do
					local up = Vector3.new(part.frame[5], part.frame[8], part.frame[11])
					if part.name == "Ring" and math.abs(up:Dot(way)) > 0.8 then
						wide = math.max(wide, part.size[1] / 2)
					end
				end
				for _, p in dump.particles do
					if p.name == "Halo" then
						halo = math.max(halo, (spot(p) - at):Dot(way))
					end
				end
				if clock > 0.62 then
					assert(n == 0, `a ray after {clock} s`)
				end
			end })
			assert(far > 30 and far < 42 and halo > 25, `the tunnel goes {far} studs away, its heart {halo}`)
			assert(most >= 8 and blue > 0 and white > 0, `{most} rays`)
			assert(wide > world.Config.Effects.KongGun.RingSize, `a ring of {wide} studs`)
			assert(#marks(world) == 0, table.concat(marks(world), ", "))
			fx:Destroy()
			clean(world)
		end
	end
end)

test("Kong Gun on an enemy: the blow shows where the fist stops, and everything goes away from there", function()
	for _, case in { { 11.5, math.huge }, { 5, math.huge }, { 3, math.huge }, { 5, 8 }, { 12.5, math.huge } } do -- studs to the enemy, to a wall behind him
		for quality = 1, 3 do
			local world, fx, run, rig = rested(quality)
			local rules = world.Config.Attacks.KongGun
			run(1.5)
			rig.room = case[2]
			local stop = nil -- studs from his middle, along the way
			run(1.25, { kong = 0, each = function(_, dt, age)
				local middle = world.root.Position
				if age >= rules.At and age - dt < rules.At then
					fx:AttackImpact("KongGun", middle + AHEAD * (case[1] - 1), AHEAD, true)
					stop = math.max(math.min(rules.Gap, case[2]), case[1])
				elseif stop then
					local _, names, dump = marks(world)
					for _, p in dump.particles do
						if p.name == "Contact" then
							local off = spot(p) - middle
							assert(math.abs(-off.Z - stop) < 1 and math.abs(off.X) < 0.1 and math.abs(off.Y - 0.6) < 0.1, `an enemy at {case[1]} studs: the star is {-off.Z} studs ahead, the fist stops at {stop}`)
						end
					end
					for _, beam in dump.beams do
						if beam.alpha > 0.02 and beam.curve[1] == 0 and (beam.texture == "TEX_Glow" or beam.texture == "TEX_Shard" and beam.color[1] < 0.6 and beam.color[3] > 0.9) then
							local near = math.min(-beam.a[3], -beam.b[3]) + middle.Z
							assert(near > stop - 0.1, `{age} s: a ray of the tunnel {near} studs ahead, the fist stops at {stop}`)
						end
					end
					assert(age > rules.At + 0.05 or names.Contact == 1, "no star")
				end
			end })
			fx:Destroy()
			clean(world)
		end
	end
end)

test("Kong Gun on a wall: a ring that lies on it, dust, cracks and a few stones, no tunnel", function()
	for quality = 1, 3 do
		for _, size in { { 9, 14 }, { 2.6, 14 }, { 0.5, 14 }, { 9, 7 } } do -- wide, narrow, a post, low
			local half, top = size[1], size[2]
			local world, fx, run = rested(quality, { height = FLAT, wall = { z = -10, half = half, top = top } })
			run(1.5)
			fx:AttackImpact("KongGun", Vector3.new(0, 4, -10), AHEAD, false)
			local crack, stones, dust, lies = 0, 0, 0, false
			run(3, { each = function(clock)
				local _, names, dump = marks(world)
				assert(not names.Contact and not names.Halo and not names.TEX_Glow or names.TEX_Glow < 3, "the tunnel of an enemy")
				stones = math.max(stones, (names.RockA or 0) + (names.RockB or 0))
				dust = math.max(dust, names.Grit or 0)
				for _, part in dump.parts do
					local up = Vector3.new(part.frame[5], part.frame[8], part.frame[11])
					if part.name == "Decal" and part.frame[3] < -9 then
						crack = math.max(crack, part.size[1])
						assert(math.abs(up.Z) > 0.99 and math.abs(part.frame[3] + 10) < 0.2, "the cracks are not on the wall")
						assert(part.size[1] / 2 < half + 0.5, `cracks of {part.size[1]} studs on a wall of {half * 2}`)
						assert(part.frame[2] + part.size[1] / 2 < top + 0.5, `cracks of {part.size[1]} studs on a wall {top} high`)
					elseif part.name == "Ring" and math.abs(up.Z) > 0.99 and math.abs(part.frame[3] + 10) < 0.6 then
						lies = true
					end
				end
				if clock > 2.6 then
					assert(crack == 0 or not names.Decal, "the cracks stay")
				end
			end })
			assert(lies and dust >= 2 and stones >= 2 and stones <= 7, `{dust} dust, {stones} stones, ring: {lies}`)
			-- on a large wall they are larger than he is, 9.4 studs tall: seen from behind, they stand around him
			assert(if half > 4 and top > 10 then crack > 14 elseif half > 2 then crack > 3 else crack == 0, `cracks of {crack} studs on a wall of {half * 2}`)
			assert(#marks(world) == 0, table.concat(marks(world), ", "))
			fx:Destroy()
			clean(world)
		end
	end
	local world, fx, run = rested(2) -- the wall is gone since: dust in the air, no cracks
	run(1)
	fx:AttackImpact("KongGun", Vector3.new(0, 4, -10), Vector3.zero, false)
	run(0.2)
	assert(not seen(world).Decal and (seen(world).Grit or 0) > 0, "cracks in the air")
	fx:Destroy()
	clean(world)
end)

test("Kong Gun: no flash for who asked for less motion, its own dust on each floor, no folds without the shape", function()
	local world, fx, run = rested(3)
	run(1.5)
	world.services.GuiService.ReducedMotionEnabled = true
	local folds = 0
	run(1.4, { kong = 0, each = function(_, dt, age)
		if age >= 0.72 and age - dt < 0.72 then
			fx:AttackImpact("KongGun", world.root.Position + AHEAD * 7, AHEAD, true)
		end
		local _, names = marks(world)
		folds = math.max(folds, names.Fold or 0)
		for _, name in FLASHES do
			assert(not names[name], `{name} at {age} s`)
		end
	end })
	assert(folds == 4, "no folds")
	fx:Destroy()
	clean(world)
	for name, ground in { sea = function() return 0, true end, air = function() return nil end, grass = FLAT } do
		world, fx, run = rested(2, { height = ground })
		run(1.2)
		local crest = nil
		run(1.3, { kong = 0, each = function()
			for _, part in world.dump().parts do
				crest = if part.name == "Wall" then part.color else crest
			end
		end })
		if name == "air" then
			assert(not crest, "a crest of dust in the air")
		else
			assert(crest and (crest[3] > 0.95) == (name == "sea"), `{name}: the crest has another colour`)
		end
		fx:Destroy()
		clean(world)
	end
	world, fx, run = rested(3, { height = FLAT, bare = true })
	run(1)
	run(1.3, { kong = 0, each = function(_, dt, age)
		if age >= 0.72 and age - dt < 0.72 then
			fx:AttackImpact("KongGun", world.root.Position + AHEAD * 7, AHEAD, true)
			fx:AttackImpact("KongGun", world.root.Position + AHEAD * 7, AHEAD, false)
		end
		assert(not seen(world).Fold, "folds without their shape")
	end })
	assert(#world.warnings == 1, `{#world.warnings} warnings`)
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
	local ring = wave(world)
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
