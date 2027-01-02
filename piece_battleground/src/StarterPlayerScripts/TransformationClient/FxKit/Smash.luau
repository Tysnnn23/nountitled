--!strict
-- What the blow of the Kong Gun leaves where it lands. On an enemy: white spikes around him, a large ring that stands across the way, black and
-- crimson splinters, then a tunnel of blue and white rays that goes away with him. On a wall: a ring that lies on it, dust, a few cracks and stones.
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local Timeline = require(Shared.Timeline)
local Ground = require(script.Parent.Ground)
local Hoops = require(script.Parent.Hoops)
local Kit = require(script.Parent.Kit)
local Meshes = require(script.Parent.Meshes)
local Rays = require(script.Parent.Rays)
local Styles = require(script.Parent.Styles)
local Textures = require(script.Parent.Textures)

local Smash = {}
Smash.__index = Smash

type Stone = { shape: Meshes.Shape, at: Vector3, push: Vector3, spin: Vector3, size: number, age: number }
type Fields = {
	kit: Kit.Kit,
	ground: Ground.Ground,
	rays: Rays.Rays,
	hoops: Hoops.Hoops,
	spot: Attachment, -- turned to where the blow goes
	star: Kit.Source,
	clash: Kit.Source,
	halo: Kit.Source,
	dark: Kit.Source,
	red: Kit.Source,
	grit: Kit.Source,
	crack: Part,
	decal: Decal,
	stones: { Stone },
	age: number, -- seconds since the last blow that landed
	crackAge: number,
	crackSize: number,
}
export type Smash = typeof(setmetatable({} :: Fields, Smash))

local RULES, TUNING = Config.Attacks.KongGun, Config.Effects.KongGun
local TAU = 2 * math.pi
local UP = Vector3.yAxis
local smooth = Timeline.smooth
local STONE_LIFE = 0.9 -- seconds
local OPEN, CLOSE = 0.08, 0.5 -- seconds: the cracks open, then fade
local LENS_FROM, LENS_TO = 5, 10 -- studs from the eye: no stone in the face of the player
local SIZES = { 5, 9, 13, 18 } -- studs: of the cracks, as far as the wall is flat and large enough. He is 9 tall: on a large wall they are seen around him
local SIDES = 8 -- places around them where the wall is measured
local DRIFT = TUNING.TunnelLength / TUNING.TunnelTime -- studs per second

local HAZE: Rays.Look = { picture = "Glow", color = "Deep", wide = 5.5, foot = 1, tip = 0.3, clear = 0, glow = 0.3, rush = 3 }
local BLUE: Rays.Look = { picture = "Shard", color = "Azure", wide = 3.4, foot = 1, tip = 0.3, clear = 0.1, glow = 0.45, rush = 3 }
local PALE: Rays.Look = { picture = "Glow", color = "Wind", wide = 4, foot = 1, tip = 0.3, clear = 0, glow = 0.5, rush = 3 }
local SOFT = { HAZE, BLUE, PALE }
local LINE: Rays.Look = { picture = "White", color = "Smoke", wide = 0.22, foot = 1, tip = 0.3, clear = 0, glow = 0.5, rush = 2.4 }
local BEYOND = 0.5 -- studs: everything starts this far past the front of the fist, which stays whole in front of it
local CONE = Vector2.new(75, 75) -- degrees: the splinters leave with the enemy, never towards the one who gave the blow
local THORN: Rays.Look = { picture = "Shard", color = "Smoke", wide = 1, foot = 1, tip = 1, clear = 0, glow = 0.4, rush = 1.8 }

function Smash.new(kit: Kit.Kit, ground: Ground.Ground, rays: Rays.Rays, hoops: Hoops.Hoops): Smash
	local spot = kit:Spot()
	local crack = Instance.new("Part")
	crack.Name = "Cracks"
	crack.Anchored, crack.CanCollide, crack.CanTouch, crack.CanQuery, crack.CastShadow = true, false, false, false, false
	crack.Size = Vector3.new(1, 0.05, 1)
	crack.Transparency = 1
	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Top
	decal.Texture = Textures.get("Crack").id
	decal.Transparency = 1
	decal.Parent = crack
	crack.Parent = kit.folder
	local stones: { Stone } = {}
	for i = 1, kit:Pick(3, 5, 7) do
		local shape = kit:Shape(if i % 2 == 0 then "RockA" else "RockB", false)
		if shape then
			table.insert(stones, { shape = shape, at = Vector3.zero, push = Vector3.zero, spin = Vector3.zero, size = 0, age = STONE_LIFE })
		end
	end
	local star, clash, halo = kit:Source(spot, "Contact"), kit:Source(spot, "Clash"), kit:Source(spot, "Halo", Enum.NormalId.Front)
	star.emitter.Size = Styles.sized(star.emitter.Size, TUNING.HitStarSize)
	local dark, red = kit:Source(spot, "Splinter", Enum.NormalId.Front), kit:Source(spot, "Sliver", Enum.NormalId.Front)
	dark.emitter.SpreadAngle, red.emitter.SpreadAngle = CONE, CONE
	halo.emitter.Speed, halo.emitter.Lifetime = NumberRange.new(DRIFT), NumberRange.new(TUNING.TunnelTime * 0.9)
	return setmetatable({
		kit = kit,
		ground = ground,
		rays = rays,
		hoops = hoops,
		spot = spot,
		star = star,
		clash = clash,
		halo = halo,
		dark = dark,
		red = red,
		grit = kit:Source(spot, "Grit", Enum.NormalId.Front),
		crack = crack,
		decal = decal,
		stones = stones,
		age = math.huge,
		crackAge = math.huge,
		crackSize = 0,
	} :: Fields, Smash)
end

-- From a place beside the path, this many studs out, to the end of the tunnel.
local function aimed(path: Vector3, out: Vector3, wide: number): Vector3
	return (path * TUNING.TunnelLength - out * (wide * 0.82)).Unit
end

-- at: where the front of the fist stops. way: where the enemy goes, a unit. Nothing of it comes before this place, where the attacker is.
function Smash.Enemy(self: Smash, at: Vector3, way: Vector3)
	local kit, rays, random = self.kit, self.rays, self.kit.random
	self.age = 0
	at += way * BEYOND
	-- the tunnel follows the one who is thrown: where he is half-way through its life
	local path = (way * RULES.Throw + UP * (RULES.Lift - Workspace.Gravity * TUNING.TunnelTime / 4)).Unit
	self.spot.WorldCFrame = CFrame.lookAt(at, at + path, if math.abs(path.Y) < 0.95 then UP else Vector3.zAxis)
	if not GuiService.ReducedMotionEnabled then
		kit:Emit(self.star, 1)
		kit:Emit(self.clash, 1)
		kit:Emit(self.halo, 2)
	end
	kit:Burst(self.dark, 12)
	kit:Burst(self.red, 12)
	self.hoops:Throw(at, way, 2.5, TUNING.HitRingSize, 0.3, 0, Kit.colors.Smoke)
	self.hoops:Throw(at + way * 3, way, 2, TUNING.HitRingSize * 0.75, TUNING.TunnelTime, 0.25, Kit.colors.Azure, path * (TUNING.TunnelLength * 0.7))
	-- the tunnel: soft blue light, then thin white lines by pairs, all around the path he takes. It closes far away, so that from behind the
	-- attacker its lines stand around the one who leaves like the rays of a star
	local across = Meshes.across(Vector3.zero, way, 0) -- they all start from the wall of air that the fist has hit
	local function around(share: number): Vector3 -- 0 to 1: from one side to the other, over the top; the ground would hide the rest
		local out = across * Ground.flat(share * TAU)
		return if out.Y < -0.3 then out * Vector3.new(-1, -1, -1) else out
	end
	local soft, thin = kit:Pick(7, 11, 16), kit:Pick(2, 4, 7)
	for i = 1, soft do
		local out, wide = around((i + random:NextNumber(-0.3, 0.3)) / soft), random:NextNumber(8, 13)
		rays:Throw(SOFT[i % #SOFT + 1], at + out * wide, aimed(path, out, wide), 0, TUNING.TunnelLength * random:NextNumber(0.8, 1), random:NextNumber(26, 36), TUNING.TunnelTime * random:NextNumber(0.8, 1), random:NextNumber(0, 0.02))
	end
	for i = 1, thin do
		local out = around((i + random:NextNumber(-0.4, 0.4)) / thin)
		local side, from, wait = way:Cross(out) * 0.4, random:NextNumber(0, 5), random:NextNumber(0, 0.12)
		local wide, long = random:NextNumber(5, 11), random:NextNumber(7, 13)
		local start, aim = at + out * wide, aimed(path, out, wide)
		for j = 0, 1 do
			rays:Throw(LINE, start + side * j, aim, from + j * 1.5, TUNING.TunnelLength * 0.9, long, TUNING.TunnelTime * 0.7, wait)
		end
	end
end

-- How large the cracks can be without hanging out of the wall. What goes into the floor is hidden by it.
local function flatness(ground: Ground.Ground, at: Vector3, normal: Vector3): number
	local frame, size = Meshes.across(at, normal, 0), 0
	local floor = ground:Cast(at + normal, SIZES[#SIZES] / 2)
	local low = if floor then floor.at.Y else -math.huge
	for _, wanted in SIZES do
		for i = 1, SIDES do
			local from = frame * (Ground.flat(i / SIDES * TAU) * (wanted * 0.4) + UP)
			local hit = if from.Y > low then ground:Ray(from, normal * -1.5) else nil
			if from.Y > low and (not hit or math.abs((hit.at - at):Dot(normal)) > 0.3) then
				return size
			end
		end
		size = wanted
	end
	return size
end

-- at: on the wall. way: of the blow, a unit.
function Smash.Wall(self: Smash, at: Vector3, way: Vector3)
	local kit, random, ground = self.kit, self.kit.random, self.ground
	self.age = 0
	local hit = ground:Ray(at - way * 3, way * 6)
	local place, normal = if hit then hit.at else at, if hit then hit.normal else -way
	local color = if hit then ground:DustColor(hit) else Kit.colors.Dust
	self.grit.emitter.Color = ColorSequence.new(color)
	self.spot.WorldCFrame = CFrame.lookAt(place + normal * 0.4, place + normal, if math.abs(normal.Y) < 0.95 then UP else Vector3.zAxis)
	kit:Burst(self.grit, 14)
	kit:Burst(self.dark, 5)
	self.hoops:Throw(place + normal * 0.3, normal, 1.5, TUNING.HitRingSize * 0.8, 0.3, 0.1, Kit.colors.Smoke)
	local across = Meshes.across(Vector3.zero, normal, 0)
	local few = kit:Pick(5, 7, 9)
	for i = 1, few do -- short white thorns that lie almost on the wall
		local out = across * Ground.flat((i + random:NextNumber(-0.3, 0.3)) / few * TAU)
		self.rays:Throw(THORN, place + normal * 0.5, (out + normal * 0.25).Unit, 1.2, random:NextNumber(5, 8), 4, 0.2)
	end
	self.crackSize = flatness(ground, place, normal)
	self.crackAge = if self.crackSize > 0 then 0 else math.huge
	self.crack.CFrame = Meshes.across(place + normal * 0.06, normal, random:NextNumber(0, TAU))
	for _, stone in self.stones do
		local out = across * Ground.flat(random:NextNumber(0, TAU))
		stone.at, stone.age, stone.size = place + normal * 0.5 + out * random:NextNumber(0.5, 2.5), 0, random:NextNumber(0.35, 0.8)
		stone.push = normal * random:NextNumber(8, 20) + out * random:NextNumber(4, 13) + UP * random:NextNumber(8, 24)
		stone.spin = Vector3.new(random:NextNumber(-9, 9), random:NextNumber(-9, 9), random:NextNumber(-9, 9))
		stone.shape.part.Color = (if hit and hit.color then hit.color else color):Lerp(Color3.new(0, 0, 0), random:NextNumber(0.05, 0.25))
	end
end

-- While the tunnel is in the air.
function Smash.IsBusy(self: Smash): boolean
	return self.age < TUNING.TunnelTime + 0.1
end

function Smash.Step(self: Smash, dt: number, eye: Vector3, seen: number)
	self.age += dt
	for _, stone in self.stones do
		if stone.age >= STONE_LIFE then
			continue
		end
		stone.age += dt
		stone.push -= UP * 78 * dt
		stone.at += stone.push * dt
		local size = stone.size * (1 - smooth(0.6, STONE_LIFE, stone.age)) * smooth(LENS_FROM, LENS_TO, (eye - stone.at).Magnitude) * seen
		stone.shape.part.Transparency = if size > 0.02 then 0 else 1
		local spin = stone.spin * stone.age
		Meshes.place(stone.shape, CFrame.new(stone.at) * CFrame.Angles(spin.X, spin.Y, spin.Z), Vector3.one * math.max(size, 0.02))
	end
	if self.crackAge < TUNING.CrackTime + CLOSE then
		self.crackAge += dt
		local open = self.crackSize * smooth(-0.03, OPEN, self.crackAge)
		self.crack.Size = Vector3.new(open, 0.05, open)
		self.decal.Transparency = 1 - (1 - smooth(TUNING.CrackTime, TUNING.CrackTime + CLOSE, self.crackAge)) * seen
	end
end

function Smash.Clear(self: Smash)
	self.age, self.crackAge = math.huge, math.huge
	self.decal.Transparency = 1
	for _, stone in self.stones do
		stone.age = STONE_LIFE
		stone.shape.part.Transparency = 1
	end
end

return Smash
