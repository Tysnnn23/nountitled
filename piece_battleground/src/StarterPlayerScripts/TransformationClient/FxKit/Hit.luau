--!strict
-- A blow that lands on an enemy: a white spiky star behind him, a small ring that opens in the direction of the blow, white rays and a few
-- drops of ink. The last hit of a series is larger and has a warm heart. Everything is over in a third of a second.
local Workspace = game:GetService("Workspace")
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local Kit = require(script.Parent.Kit)
local Meshes = require(script.Parent.Meshes)
local Styles = require(script.Parent.Styles)

local Hit = {}
Hit.__index = Hit

type Ring = { shape: Meshes.Shape, at: CFrame, age: number, life: number, size: number }
type Set = { spot: Attachment, star: Kit.Source, heart: Kit.Source, warmth: Kit.Source, ray: Kit.Source, fleck: Kit.Source }
type Look = { star: NumberSequence, heart: NumberSequence, starColor: ColorSequence, rayColor: ColorSequence, ray: NumberSequence, fleck: NumberSequence }
type Fields = { kit: Kit.Kit, sets: { Set }, rings: { Ring }, next: number, nextRing: number, crowd: number, light: PointLight, glow: number }
export type Hit = typeof(setmetatable({} :: Fields, Hit))

local DRAWN = 5 -- studs: radius of the ring as it is drawn
local GLOW = 0.22 -- seconds: the warm light of the last hit
local UP = Vector3.yAxis
local seq = Styles.seq

local white, warm = ColorSequence.new(Kit.colors.Smoke), ColorSequence.new(Kit.colors.Warm)
local burning = ColorSequence.new({ ColorSequenceKeypoint.new(0, Kit.colors.Cream), ColorSequenceKeypoint.new(0.35, Kit.colors.Cream), ColorSequenceKeypoint.new(1, Kit.colors.Warm) })
local FIRST: Look = { star = seq(0, 5, 0.25, 12, 1, 10), heart = seq(0, 3.6, 0.3, 4.6, 1, 0.8), starColor = white, rayColor = white, ray = seq(0, 3, 0.3, 6.5, 1, 3), fleck = seq(0, 0.6, 0.2, 1.3, 1, 0) }
local LAST: Look = { star = seq(0, 8, 0.25, 17, 1, 15), heart = seq(0, 5, 0.35, 9, 1, 3), starColor = white, rayColor = burning, ray = seq(0, 3, 0.3, 7, 1, 4), fleck = seq(0, 1, 0.2, 2.6, 1, 0) }

function Hit.new(kit: Kit.Kit): Hit
	local sets: { Set }, rings: { Ring } = {}, {}
	local few = kit:Pick(2, 3, 4)
	for i = 1, Config.Strike.MaxTargets do -- one blow can hurt them all in the same frame, and a source that moves takes along what it has not drawn yet
		local spot = kit:Spot()
		sets[i] = { spot = spot, star = kit:Source(spot, "Star"), heart = kit:Source(spot, "Heart"), warmth = kit:Source(spot, "Warmth"), ray = kit:Source(spot, "Ray"), fleck = kit:Source(spot, "Fleck") }
		local shape = if i <= few then kit:Shape("Ring", false) else nil
		if shape then
			table.insert(rings, { shape = shape, at = CFrame.identity, age = 1, life = 0, size = 1 })
		end
	end
	local light = Instance.new("PointLight")
	light.Shadows, light.Enabled, light.Range = false, false, 18
	light.Color = Kit.colors.Warm
	light.Parent = kit:Spot()
	return setmetatable({ kit = kit, sets = sets, rings = rings, next = 1, nextRing = 1, crowd = 0, light = light, glow = 0 } :: Fields, Hit)
end

-- way: direction of the blow, level.
function Hit.Land(self: Hit, at: Vector3, index: number, way: Vector3)
	local kit, hit = self.kit, Config.Strike.Hits[index]
	local isLast = hit ~= nil and hit.Throw ~= nil
	local look = if isLast then LAST else FIRST
	self.crowd += 1
	local share = self.crowd ^ -0.7 -- many enemies in one blow: each keeps his star, with fewer rays
	local set = self.sets[self.next]
	self.next = self.next % #self.sets + 1
	set.spot.WorldCFrame = CFrame.new(at)
	set.star.emitter.Size, set.star.emitter.Color = look.star, look.starColor
	set.heart.emitter.Size, set.heart.emitter.Color = look.heart, if isLast then warm else white
	set.ray.emitter.Size, set.ray.emitter.Color = look.ray, look.rayColor
	set.fleck.emitter.Size = look.fleck
	if not GuiService.ReducedMotionEnabled then -- no flash for who asked for none
		kit:Emit(set.star, 2) -- two, turned at random: twice as many points
		kit:Emit(set.heart, 1)
		if isLast then
			kit:Emit(set.warmth, 1);
			(self.light.Parent :: Attachment).WorldPosition = at - way * 1.5
			self.glow = GLOW
		end
	end
	kit:Burst(set.ray, (if isLast then 13 else 9) * share)
	kit:Burst(set.fleck, (if isLast then 8 else 4) * share)
	local ring = self.rings[self.nextRing]
	if ring then
		self.nextRing = self.nextRing % #self.rings + 1
		local camera = Workspace.CurrentCamera
		local normal = if camera and math.abs((camera.CFrame.Position - at).Unit:Dot(way)) < 0.3 then (way + (camera.CFrame.Position - at).Unit * 0.5).Unit else way -- never seen from its edge
		local x = UP:Cross(normal).Unit
		ring.at = CFrame.fromMatrix(at, x, normal, x:Cross(normal))
		ring.age, ring.life, ring.size = 0, if isLast then 0.32 else 0.2, if isLast then 7.5 else 4.2
		ring.shape.part.Color = if isLast then Kit.colors.Cream else Kit.colors.Smoke
	end
end

function Hit.Step(self: Hit, dt: number)
	self.crowd = 0
	for _, ring in self.rings do
		if ring.age >= ring.life then
			continue
		end
		ring.age += dt
		local x = ring.age / ring.life
		if x >= 1 then
			ring.shape.part.Transparency = 1
			continue
		end
		local radius = ring.size * (0.25 + 0.75 * (1 - (1 - x) ^ 2.4))
		ring.shape.part.Transparency = 0.05 + 0.95 * x ^ 2.5
		Meshes.place(ring.shape, ring.at, Vector3.new(radius / DRAWN, 1.2, radius / DRAWN))
	end
	if self.glow > 0 then
		self.glow -= dt
		self.light.Enabled = self.glow > 0
		self.light.Brightness = 5 * math.max(self.glow / GLOW, 0)
	end
end

function Hit.Clear(self: Hit)
	self.glow, self.light.Enabled = 0, false
	for _, ring in self.rings do
		ring.age = ring.life
		ring.shape.part.Transparency = 1
	end
end

return Hit
