--!strict
-- The dark energy of the coating, from 3 to 5 s. Thin tongues lie along each limb and climb it from the fist or the foot, each one with its
-- own length and pace; the last third of some of them leaves the limb as a flame. A red light stands behind the limb, drops and embers fly off.
-- Nothing goes around a limb, and little of it is between the legs: both must stay readable.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Timeline = require(Shared.Timeline)
local Kit = require(script.Parent.Kit)
local Licks = require(script.Parent.Licks)
local Meshes = require(script.Parent.Meshes)

local Coating = {}
Coating.__index = Coating

export type Body = { Place: (string) -> Vector3, Right: () -> Vector3 }
-- stops: fist, elbow, shoulder or foot, knee, hip. radius: of the limb, in studs for the final body.
type Limb = { side: number, isArm: boolean, radius: number, spot: Attachment, ink: Kit.Source, ember: Kit.Source, glow: Beam, stops: () -> { Vector3 } }
-- share: place along the limb, 0 = fist or foot, 1 = shoulder or hip. angle: around it, 0 = outward.
type Tongue = { shape: Meshes.Shape, limb: Limb, age: number, life: number, share: number, climb: number, angle: number, long: number, wide: number, leaves: boolean }
type Fields = { kit: Kit.Kit, body: Body, limbs: { Limb }, tongues: { Tongue }, flames: Licks.Licks, wait: number }
export type Coating = typeof(setmetatable({} :: Fields, Coating))

local SHOCK = Timeline.SHOCK
local UP = Vector3.yAxis
local DRAWN = 5 -- studs: length of the tongue as it is drawn
local FACE = 2 -- studs on the screen, for the final body: nothing dark nearer to the head
local smooth = Timeline.smooth

function Coating.new(kit: Kit.Kit, body: Body): Coating
	local limbs: { Limb }, tongues: { Tongue } = {}, {}
	for _, isArm in { true, false } do
		for _, side in { 1, -1 } do
			local prefix = if side > 0 then "Right" else "Left"
			local spot = kit:Spot()
			local glow = kit:Beam("Glow", Kit.colors.Crimson)
			glow.LightEmission, glow.LightInfluence, glow.Brightness = 0.4, 0, 1.6
			local limb: Limb = {
				side = side,
				isArm = isArm,
				radius = if isArm then 0.74 else 0.42,
				spot = spot,
				ink = kit:Source(spot, "Ink"),
				ember = kit:Source(spot, "Ember"),
				glow = glow,
				stops = function()
					if isArm then
						return { body.Place(prefix .. "Fist"), body.Place(prefix .. "Elbow"), body.Place(prefix .. "Shoulder") }
					end
					local foot, chest = body.Place(prefix .. "Foot"), body.Place("Chest")
					local hip = chest - (chest - body.Place("Ground")) * 0.42 + body.Right() * (side * 0.9)
					return { foot, foot:Lerp(hip, 0.5), hip }
				end,
			}
			table.insert(limbs, limb)
			for _ = 1, if isArm then kit:Pick(4, 7, 10) else kit:Pick(1, 2, 3) do
				local shape = kit:Shape(if #tongues % 2 == 0 then "SwirlR" else "SwirlL", false)
				if shape then
					shape.part.Color = Kit.colors.Ink
					table.insert(tongues, { shape = shape, limb = limb, age = 1, life = 1, share = 0, climb = 0, angle = 0, long = 1, wide = 1, leaves = false })
				end
			end
		end
	end
	return setmetatable({ kit = kit, body = body, limbs = limbs, tongues = tongues, flames = Licks.new(kit, kit:Pick(3, 6, 9), Kit.colors.Ink), wait = 0 } :: Fields, Coating)
end

local function along(stops: { Vector3 }, share: number): Vector3
	return if share < 0.5 then stops[1]:Lerp(stops[2], share * 2) else stops[2]:Lerp(stops[3], share * 2 - 1)
end

-- Strength of the energy on a limb, and how far its front has climbed.
local function strength(isArm: boolean, t: number): (number, number)
	local start, stop = if isArm then Timeline.COAT_START else Timeline.COAT_START + 0.4, if isArm then Timeline.COAT_END - 0.6 else Timeline.COAT_END - 0.2
	local coat = if isArm then Timeline.coatArms(t) else Timeline.coatLegs(t)
	return smooth(start - 0.12, start + 0.12, t) * (1 - smooth(stop - 0.1, stop + 0.45, t)), 0.2 + 0.8 * coat ^ 0.8
end

local function restart(self: Coating, tongue: Tongue, front: number)
	local random, limb = self.kit.random, tongue.limb
	tongue.age, tongue.life = 0, random:NextNumber(0.34, 0.62)
	tongue.share = math.max(front * (1 - 0.75 * random:NextNumber() ^ 1.5) - 0.2, 0) -- mostly near the front
	tongue.climb = random:NextNumber(0.16, 0.34)
	-- all around an arm; on the outer side of a leg
	tongue.angle = if limb.isArm then random:NextNumber(0, 2 * math.pi) else random:NextNumber(-0.9, 0.9)
	tongue.long = random:NextNumber(1.6, 4) * (if limb.isArm then 1 else 0.7)
	tongue.wide = random:NextNumber(0.55, 1.05) * (if limb.isArm then 1 else 0.7)
	tongue.leaves = random:NextNumber() < 0.45
end

-- How far a place is from the head on the screen, in studs.
local function aside(self: Coating, at: Vector3, eye: Vector3): number
	local head = self.body.Place("Head")
	local look, from = (head - eye).Unit, at - head
	return (from - look * from:Dot(look)).Magnitude
end

local function stepTongue(self: Coating, tongue: Tongue, energy: number, front: number, scale: number, dt: number, hush: number, eye: Vector3)
	local limb, part = tongue.limb, tongue.shape.part
	tongue.age += dt
	if tongue.age >= tongue.life then
		if energy < 0.3 then
			part.Transparency = 1
			return
		end
		restart(self, tongue, front)
	end
	local x = tongue.age / tongue.life
	local share = tongue.share + tongue.climb * x
	local stops = limb.stops()
	local at, way = along(stops, share), along(stops, math.min(share + 0.12, 1)) - along(stops, math.max(share - 0.12, 0))
	if hush < 0.05 or way.Magnitude < 0.05 or aside(self, at, eye) < FACE * scale then
		part.Transparency = 1
		return
	end
	way = way.Unit
	local out = self.body.Right() * limb.side
	out -= way * out:Dot(way)
	out = if out.Magnitude > 0.1 then out.Unit else way:Cross(UP).Unit
	local normal = out * math.cos(tongue.angle) + way:Cross(out) * math.sin(tongue.angle)
	-- grows from its tail, hugs the limb, then shrinks to a point; or leaves it and rises
	local leave = if tongue.leaves then smooth(0.55, 1, x) else 0
	local size = smooth(0, 0.3, x) * (1 - smooth(0.6, 1, x)) * hush
	local tip = (way + (normal * 0.8 + UP * 0.7) * leave).Unit
	local back = normal - tip * normal:Dot(tip)
	back = if back.Magnitude > 0.05 then back.Unit else tip:Cross(out).Unit
	at += normal * ((limb.radius + 0.9 * leave) * scale) + UP * (0.8 * leave * scale)
	part.Transparency = 0
	Meshes.place(tongue.shape, CFrame.fromMatrix(at, tip:Cross(back), tip, back), Vector3.new(tongue.wide * size, tongue.long * (0.35 + 0.65 * size) / DRAWN, tongue.wide * size) * scale)
end

-- The light behind a limb: pushed away from the eye, so that only what passes its edge is seen.
local function stepGlow(self: Coating, limb: Limb, level: number, t: number, scale: number, eye: Vector3)
	local beam, stops = limb.glow, limb.stops()
	level *= smooth(FACE * scale, 2 * FACE * scale, aside(self, stops[1], eye)) -- not while the fist is at the mouth
	if level < 0.03 then
		self.kit:Fade(beam, 1)
		return
	end
	local back = (stops[2] - eye).Unit * (1.3 * limb.radius * scale)
	local low, high = stops[1] + (stops[1] - stops[2]).Unit * scale, stops[3]
	for index, at in { low, high } do
		local way = if index == 1 then stops[2] - low else high - stops[2]
		local x = if way.Magnitude > 0.05 then way.Unit else UP
		local z = x:Cross(if math.abs(x.Y) < 0.95 then UP else Vector3.zAxis).Unit
		local spot = (if index == 1 then beam.Attachment0 else beam.Attachment1) :: Attachment
		spot.WorldCFrame = CFrame.fromMatrix(at + back, x, z:Cross(x), z)
	end
	local reach = (high - low).Magnitude / 3
	beam.CurveSize0, beam.CurveSize1 = reach, reach
	local wide = limb.radius * scale * (7.6 + 0.7 * math.sin(t * 13 + limb.side))
	beam.Width0, beam.Width1 = wide, wide
	self.kit:Fade(beam, 1 - 0.9 * level)
end

-- hush: 1, down to 0 when the transformation is stopped.
function Coating.Step(self: Coating, t: number, dt: number, scale: number, hush: number, eye: Vector3, right: Vector3)
	local kit, random = self.kit, self.kit.random
	local after = Timeline.energy(t) * smooth(Timeline.COAT_END - 0.5, Timeline.COAT_END, t) * (1 - smooth(SHOCK, SHOCK + 0.1, t))
	local hottest: { Limb } = {}
	for _, limb in self.limbs do
		local energy, front = strength(limb.isArm, t)
		stepGlow(self, limb, (if limb.isArm then energy + 0.35 * after else 0.5 * energy) * hush, t, scale, eye)
		if energy + after < 0.01 or hush < 1 then
			continue
		end
		local share = if energy > 0.01 then 0.8 * front * (1 - random:NextNumber() ^ 2) else 0
		local at = along(limb.stops(), share) + self.body.Right() * (limb.side * limb.radius * scale)
		limb.spot.WorldPosition = at
		local few = if aside(self, at, eye) < 1.5 * FACE * scale then 0 elseif limb.isArm then 1 else 0.4
		kit:Flow(limb.ink, (9 * energy + 2 * after) * few, dt)
		kit:Flow(limb.ember, (10 * energy + 3.5 * after) * few, dt)
		if limb.isArm and energy > 0.3 then
			table.insert(hottest, limb)
		end
	end
	for _, tongue in self.tongues do
		local energy, front = strength(tongue.limb.isArm, t)
		stepTongue(self, tongue, if hush < 1 then 0 else energy, front, scale, dt, hush, eye)
	end
	self.wait -= dt
	if #hottest > 0 and self.wait <= 0 then
		self.wait = kit:Pick(0.16, 0.08, 0.05)
		local limb = hottest[random:NextInteger(1, #hottest)]
		local _, front = strength(true, t)
		local share = random:NextNumber(0, math.min(0.62, 0.75 * front))
		self.flames:Throw(Licks.Flame, function()
			return along(limb.stops(), share)
		end, limb.side, scale, 1)
	end
	self.flames:Step(dt, eye, right, hush)
end

function Coating.Clear(self: Coating)
	self.flames:Clear()
end

return Coating
