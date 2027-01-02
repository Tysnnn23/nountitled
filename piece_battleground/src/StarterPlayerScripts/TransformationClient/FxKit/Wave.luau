--!strict
-- The shockwave of 8 s: a curtain of white air that stands on the ground and runs out to the edge of the aura, a wall of pressed air
-- just behind it, a bright blade at its foot, a second blade that chases it, lines of speed on the floor and the dust it leaves. Its
-- radius is exactly the one the server uses. It rises outside the body and stays low between him and the eye: he is seen all along.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local Timeline = require(Shared.Timeline)
local Ground = require(script.Parent.Ground)
local Kit = require(script.Parent.Kit)
local Meshes = require(script.Parent.Meshes)

local Wave = {}
Wave.__index = Wave

-- A line of speed: place on the circle, in measured directions, and how far ahead of the front it runs (share of its radius).
type Line = { beam: Beam, place: number, lead: number, long: number }
type Fields = {
	kit: Kit.Kit,
	ground: Ground.Ground,
	curtain: { Beam },
	lines: { Line },
	edge: Meshes.Shape?,
	chaser: Meshes.Shape?,
	wall: Meshes.Shape?,
	dust: { Kit.Source },
	spots: { Attachment },
	dusted: number, -- radius up to which the front has raised dust
}
export type Wave = typeof(setmetatable({} :: Fields, Wave))

local TAU = 2 * math.pi
local UP = Vector3.yAxis
local RADIUS = Config.Aura.Radius
local SHOCK = Timeline.SHOCK
local DUST_FROM = 12 -- studs: nearer, the dust would hide the fighter at the moment he must be seen
local OPEN = math.cos(math.rad(35)) -- no dust between him and the eye
local RISE_FROM, RISE_TO = 6, 13 -- studs: the curtain fades in between these two radii
local LOW = 0.3 -- height of the curtain between him and the eye, as a share of the rest
local CHASE = 0.13 -- seconds between the two blades
local LINES_END = 0.62 -- share of the radius where the last line of speed has gone
local BREAK = 0.9 -- share of the radius where the front starts to fall apart
local GAP = 1.5 -- studs: ground more uneven than this would cut the flat shapes
local flat, smooth = Ground.flat, Timeline.smooth

function Wave.new(kit: Kit.Kit, ground: Ground.Ground): Wave
	local curtain: { Beam }, dust: { Kit.Source }, spots: { Attachment } = {}, {}, {}
	for i = 1, ground.points do
		local beam = kit:Beam("Shock")
		beam.FaceCamera = false
		beam.Segments = 14
		beam.LightInfluence, beam.LightEmission, beam.Brightness = 0, 0.25, 2.6 -- over the threshold of the bloom
		curtain[i] = beam
	end
	local lines: { Line } = {}
	local count = kit:Pick(8, 14, 22)
	for i = 1, count do
		local beam = kit:Beam("Wind")
		beam.FaceCamera = false
		beam.Segments = 1
		beam.LightInfluence, beam.LightEmission, beam.Brightness = 0, 0.3, 1.8
		lines[i] = { beam = beam, place = (i + kit.random:NextNumber(-0.35, 0.35)) / count * ground.points, lead = kit.random:NextNumber(0.9, 1.35), long = kit.random:NextNumber(5, 11) }
	end
	for i = 1, kit:Pick(6, 9, 14) do
		spots[i] = kit:Spot()
		dust[i] = kit:Source(spots[i], if i % 2 == 0 then "Front" else "FrontB", Enum.NormalId.Front)
	end
	local edge, chaser, wall = kit:Shape("Ring", false), kit:Shape("Ring", false), kit:Shape("Wall", false)
	for _, blade in { edge, chaser } do
		blade.part.Material, blade.part.Color = Enum.Material.Neon, Kit.colors.Wind
	end
	if wall then
		wall.part.Color = Kit.colors.Wind
	end
	return setmetatable({ kit = kit, ground = ground, curtain = curtain, lines = lines, edge = edge, chaser = chaser, wall = wall, dust = dust, spots = spots, dusted = DUST_FROM } :: Fields, Wave)
end

function Wave.Tint(self: Wave, color: ColorSequence)
	for _, source in self.dust do
		source.emitter.Color = color
	end
end

-- A wave that is already under way when this player starts to see it.
function Wave.Skip(self: Wave, share: number)
	self.dusted = math.max(DUST_FROM, share * RADIUS)
end

-- Height of the ground between two measured directions.
local function level(ground: Ground.Ground, place: number, radius: number): number?
	local low, next = ground:Height(math.floor(place), radius), ground:Height(math.ceil(place), radius)
	return if low and next then low + (next - low) * (place % 1) else nil
end

-- 1 in the direction of the eye, 0 on the sides and behind him.
local function towardEye(out: Vector3, toEye: Vector3): number
	return smooth(0.35, 0.8, out:Dot(toEye))
end

local function drawCurtain(self: Wave, centre: Vector3, radius: number, high: number, clear: number, toEye: Vector3)
	local ground, n = self.ground, self.ground.points
	local bend = 4 / 3 * math.tan(TAU / n / 4) * radius
	local uneven = math.max(3, math.pi * radius / n) -- between two neighbours: a slope of 1 in 2
	for i = 0, n - 1 do
		local beam = self.curtain[i + 1]
		local low, next = ground:Height(i, radius), ground:Height(i + 1, radius)
		if clear >= 1 or not low or not next or math.abs(low - next) > uneven then
			self.kit:Fade(beam, 1)
			continue
		end
		local wide = { 0, 0 } -- twice the height: the middle of the picture is on the floor, one half is above
		for index, height in { low, next } do
			local out = flat((i + index - 1) / n * TAU)
			local spot = (if index == 1 then beam.Attachment0 else beam.Attachment1) :: Attachment
			local x = Vector3.new(-out.Z, 0, out.X) -- along the circle
			local y = (UP + out * 0.3).Unit -- it leans the way it runs
			spot.WorldCFrame = CFrame.fromMatrix(Vector3.new(centre.X, height, centre.Z) + out * radius, x, y, x:Cross(y))
			wide[index] = high * 2 * (1 - (1 - LOW) * towardEye(out, toEye))
		end
		beam.CurveSize0, beam.CurveSize1 = bend, bend
		beam.Width0, beam.Width1 = wide[1], wide[2]
		self.kit:Fade(beam, clear)
	end
end

-- Flat on the floor, they shoot out ahead of the front, then the front catches them.
local function drawLines(self: Wave, centre: Vector3, radius: number, hush: number)
	local ground, n = self.ground, self.ground.points
	local seen = smooth(0.03, 0.1, radius / RADIUS) * (1 - smooth(LINES_END * 0.6, LINES_END, radius / RADIUS)) * hush
	for _, line in self.lines do
		local head = math.min(radius * line.lead + 3, RADIUS)
		local tail = math.max(head - line.long, 2.6)
		local low, high = level(ground, line.place, tail), level(ground, line.place, head)
		if seen < 0.03 or not low or not high or math.abs(high - low) > GAP then
			self.kit:Fade(line.beam, 1)
			continue
		end
		local out = flat(line.place / n * TAU)
		local across = Vector3.new(-out.Z, 0, out.X)
		for index, reach in { tail, head } do
			local spot = (if index == 1 then line.beam.Attachment0 else line.beam.Attachment1) :: Attachment
			spot.WorldCFrame = CFrame.fromMatrix(Vector3.new(centre.X, (if index == 1 then low else high) + 0.15, centre.Z) + out * reach, out, across, out:Cross(across))
		end
		line.beam.Width0, line.beam.Width1 = 0.5, 1.5
		self.kit:Fade(line.beam, 1 - seen)
	end
end

local function raiseDust(self: Wave, centre: Vector3, radius: number, toEye: Vector3)
	local pace, n = self.kit:Pick(7, 5.6, 4.6), self.ground.points
	while self.dusted + pace <= radius do
		self.dusted += pace
		for i, source in self.dust do
			local place = ((i - 1) / #self.dust * n + (self.dusted // pace % 2) * 0.5) % n
			local height, out = level(self.ground, place, self.dusted), flat(place / n * TAU)
			if height and out:Dot(toEye) < OPEN then
				local at = Vector3.new(centre.X, height + 1.5, centre.Z) + out * (self.dusted - 1)
				self.spots[i].WorldCFrame = CFrame.lookAt(at, at + out + UP * 0.12)
				self.kit:Emit(source, 1)
			end
		end
	end
end

local function drawFlat(shape: Meshes.Shape, laid: CFrame, radius: number, high: number, clear: number)
	shape.part.Transparency = clear
	if clear < 1 then
		Meshes.place(shape, laid, Vector3.new(radius / 5, high, radius / 5))
	end
end

-- t: seconds since the release. hush: 1, down to 0 when the transformation is stopped.
function Wave.Step(self: Wave, t: number, hush: number, eye: Vector3)
	local centre, share = self.ground.centre, Timeline.shock(SHOCK + t)
	if not centre or share <= 0 then
		return
	end
	local radius = share * RADIUS
	local toEye = (eye - centre.at) * Vector3.new(1, 0, 1)
	local distance = toEye.Magnitude
	toEye = if distance > 0.1 then toEye.Unit else Vector3.zAxis
	local clear = if share < 1 then 1 - (1 - smooth(BREAK, 1, share)) * hush else 1
	local risen = smooth(RISE_FROM, RISE_TO, radius)
	drawCurtain(self, centre.at, radius, (2.4 + 4.4 * risen) * (1 - 0.3 * share), 1 - (1 - clear) * risen, toEye)
	drawLines(self, centre.at, radius, hush)

	local edge, chaser, wall = self.edge, self.chaser, self.wall
	if edge and chaser and wall then
		local place, normal, worst = self.ground:Plane(radius)
		clear = if worst > GAP then 1 else clear
		local x = normal:Cross(Vector3.zAxis).Unit
		local laid = CFrame.fromMatrix(place + UP * 0.4, x, normal, x:Cross(normal))
		drawFlat(edge, laid * CFrame.Angles(0, share * 1.9, 0), radius, 2.2, clear)
		drawFlat(wall, laid * CFrame.new(0, 1.6, 0) * CFrame.Angles(0, -share * 1.2, 0), radius * 0.93, 2.2 - 0.6 * share, 1 - 0.5 * (1 - clear) * smooth(distance, distance + 5, radius) * (1 - smooth(0.5, 0.95, share))) -- only once it has passed the eye
		local second = Timeline.shock(SHOCK + t - CHASE) * RADIUS * 0.82
		drawFlat(chaser, laid * CFrame.Angles(0, -share * 2.3, 0), second, 1.5, 1 - 0.75 * (1 - clear) * smooth(3, 6, second) * (1 - smooth(0.5, 0.85, share)))
	end
	if hush >= 1 then
		raiseDust(self, centre.at, radius, toEye)
	end
end

return Wave
