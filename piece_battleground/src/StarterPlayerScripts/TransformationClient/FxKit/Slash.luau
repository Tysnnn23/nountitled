--!strict
-- The white cut that a giant fist leaves in the air: broad blades of light that lie along the way it has really gone, merged in the middle
-- and split into points at both ends, then thin lines that fly on when the fist stops. It is born with the fastest part of the swing and
-- is gone a fifth of a second after it. The way of the fist is read from the body every frame, and rounded between two frames around
-- the chest: a swing seen in two pictures at 30 per second draws the same arc as at 144.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local Timeline = require(Shared.Timeline)
local Kit = require(script.Parent.Kit)

local Slash = {}
Slash.__index = Slash

-- across: place on the height of the fist, -1 to 1. out: studs further than the fist. tail: share of the arc where it starts.
-- lead: studs it flies on. width: studs at its belly. isLine: one thin beam instead of a blade made of two. quality: the lowest that has it.
type Lane = { across: number, out: number, tail: number, lead: number, width: number, isLine: boolean, quality: number }
type Blade = { lane: Lane, beams: { Beam } }
type Sample = { at: Vector3, age: number } -- from the middle of the avatar: the cut moves forward with him
type Cut = {
	blades: { Blade },
	points: { Vector3 }, -- of the arc, closely spaced, then of the line on which it flies on
	reach: { number }, -- studs from the start, for each point
	long: number, -- of the arc
	normal: Vector3, -- of the plane of the swing
	tilt: number, -- studs: the cut starts so much higher than the fist
	isBusy: boolean,
	age: number, -- since the fist stopped; below 0: still moving
	size: number,
}
type Fields = { kit: Kit.Kit, cuts: { Cut }, next: number, index: number, age: number, current: Cut?, way: { Sample } }
export type Slash = typeof(setmetatable({} :: Fields, Slash))

local smooth = Timeline.smooth
local UP = Vector3.yAxis
local FISTS = Config.Effects.StrikeFists
local BEFORE = 0.06 -- seconds before the blow: where the swing starts
local FAST, SLOW = 60, 55 -- studs per second: a blow; a fist that has stopped
local PATIENCE = 0.036 -- seconds without a move of the fist, after which its swing is over
local FLY = 8 -- studs: length of the line after the arc
local LIFE = Config.Effects.StreakLife
local NEAR = 13 -- studs: closer to the camera than this, a blade is thinner, so that it does not fill the screen of the player
local ROOM = 1.5 -- studs from the middle of the fist to the outer blades
local FLARE, TILT = 3.8, 1.9 -- studs: how much wider than the fist the cut starts, as if the arm had been stretched, and how much higher or lower at most

local function lane(across: number, out: number, tail: number, lead: number, width: number, quality: number?, isLine: boolean?): Lane
	return { across = across, out = out, tail = tail, lead = lead, width = width, isLine = isLine == true, quality = quality or 1 }
end
local LANES: { Lane } = {
	lane(0.05, 0.3, 0, 1.6, 1.6),
	lane(0.52, 0.5, 0.07, 3, 1.15),
	lane(-0.55, 0.2, 0.03, 2.4, 1.25),
	lane(1.05, 0.3, 0.16, 4.4, 0.7, 2),
	lane(-1.1, 0.5, 0.2, 5, 0.6, 3),
	lane(0.3, 0.9, 0.3, 7.6, 0.17, 1, true),
	lane(-0.72, 0.9, 0.38, 6.8, 0.15, 2, true),
	lane(1.35, 0.4, 0.26, 6, 0.12, 3, true),
}

local function makeCut(kit: Kit.Kit): Cut
	local blades: { Blade } = {}
	for _, one in LANES do
		if one.quality <= kit.quality then
			local beams: { Beam } = {}
			for i = 1, if one.isLine then 1 else 2 do
				local beam = kit:Beam("White")
				beam.LightEmission, beam.LightInfluence, beam.Brightness = 0.3, 0, 1.5
				beam.Segments = 14
				beams[i] = beam
			end
			table.insert(blades, { lane = one, beams = beams })
		end
	end
	return { blades = blades, points = {}, reach = {}, long = 0, normal = UP, tilt = 0, isBusy = false, age = 0, size = 1 }
end

function Slash.new(kit: Kit.Kit): Slash
	return setmetatable({ kit = kit, cuts = { makeCut(kit), makeCut(kit) }, next = 1, index = 0, age = 0, current = nil, way = {} } :: Fields, Slash)
end

-- Hit 1 to 4, already `age` seconds old. The cut of the hit before it goes on dying.
function Slash.Start(self: Slash, index: number, age: number)
	if Config.Strike.Hits[index] then
		local cut = self.current
		if cut and cut.age < 0 then
			cut.age = 0
		end
		self.index, self.age, self.current = index, age, nil
		table.clear(self.way)
	end
end

-- The way of the fist as a close row of points: a smooth curve through the samples, kept as far from the chest as they are.
local function trace(cut: Cut, way: { Sample }, chest: Vector3)
	local points, reach = cut.points, cut.reach
	table.clear(points)
	table.clear(reach)
	local steps = math.max(2, math.ceil(18 / #way))
	for i = 1, #way - 1 do
		local a, b, c, d = way[math.max(i - 1, 1)].at, way[i].at, way[i + 1].at, way[math.min(i + 2, #way)].at
		local before, after = (b - a).Magnitude, (d - c).Magnitude
		local span = math.max((c - b).Magnitude, 0.01)
		-- the slopes at both ends, for samples that are not evenly spaced
		local leave = if before > 0.01 then ((b - a) / before * span + (c - b) / span * before) * (span / (span + before)) else c - b
		local enter = if after > 0.01 then ((d - c) / after * span + (c - b) / span * after) * (span / (span + after)) else c - b
		for j = if i == 1 then 0 else 1, steps do
			local x = j / steps
			local x2, x3 = x * x, x * x * x
			local p = b * (2 * x3 - 3 * x2 + 1) + leave * (x3 - 2 * x2 + x) + c * (3 * x2 - 2 * x3) + enter * (x3 - x2) - chest
			local far = (b - chest).Magnitude * (1 - x) + (c - chest).Magnitude * x
			table.insert(points, chest + (if p.Magnitude > 0.5 then p.Unit * far else p))
		end
	end
	local first, last = points[1], points[#points]
	local way1 = last - points[#points - 1]
	local turn = (first - chest):Cross(last - chest)
	if turn.Magnitude < 2 then -- a straight punch
		turn = way1:Cross(UP)
		turn = if turn.Magnitude > 0.01 then turn:Cross(way1) else UP
	end
	cut.normal = if turn.Y < 0 then -turn.Unit else turn.Unit
	local sum = 0
	for i, p in points do
		sum += if i > 1 then (p - points[i - 1]).Magnitude else 0
		reach[i] = sum
	end
	cut.long = sum
	cut.tilt = math.clamp(1.6 * (first.Y - last.Y), -TILT, TILT)
	local flight = if way1.Magnitude > 1e-3 then way1.Unit else UP
	for i = 1, 2 do
		table.insert(points, last + flight * (FLY * i / 2))
		reach[#points] = sum + FLY * i / 2
	end
end

local function read(cut: Cut, far: number): Vector3
	local points, reach = cut.points, cut.reach
	local i = 1
	while i < #points - 1 and far > reach[i + 1] do
		i += 1
	end
	return points[i]:Lerp(points[i + 1], math.clamp((far - reach[i]) / math.max(reach[i + 1] - reach[i], 1e-4), 0, 1))
end

local PIECES = 7 -- a blade is measured in so many pieces
local sums = table.create(PIECES + 1, 0)
local function lay(beam: Beam, from: Vector3, leave: Vector3, to: Vector3, enter: Vector3, wide0: number, wide1: number)
	local function aim(at: Vector3, way: Vector3): CFrame
		local z = way:Cross(if math.abs(way.Y) < 0.95 then UP else Vector3.zAxis).Unit
		return CFrame.fromMatrix(at, way, z:Cross(way), z)
	end
	(beam.Attachment0 :: Attachment).WorldCFrame = aim(from, leave);
	(beam.Attachment1 :: Attachment).WorldCFrame = aim(to, enter)
	local third = (to - from).Magnitude / 3
	beam.CurveSize0, beam.CurveSize1 = third, third
	beam.Width0, beam.Width1 = wide0, wide1
end

local function free(self: Slash, cut: Cut)
	cut.isBusy = false
	for _, blade in cut.blades do
		for _, beam in blade.beams do
			self.kit:Fade(beam, 1)
		end
	end
end

local function draw(self: Slash, cut: Cut, middle: Vector3, chest: Vector3, eye: Vector3)
	local gone = math.max(cut.age, 0) / LIFE -- 0 while the fist moves, 1 at the end
	local fly = 1 - (1 - math.min(gone * 1.6, 1)) ^ 2
	local thin = (1 - 0.8 * smooth(0.15, 1, gone)) * cut.size
	local open = smooth(3, 11, cut.long) -- a cut that has just begun is not as wide yet
	local function at(one: Lane, far: number): Vector3
		local p = read(cut, far)
		local x = far / math.max(cut.long, 1)
		local fan = (if x < 1 then 1.35 - 0.6 * x else 0.75 + 0.7 * (x - 1)) * ROOM * cut.size
		local early = math.max(1 - x, 0) ^ 1.4 * open
		local out = (p - chest) - cut.normal * (p - chest):Dot(cut.normal)
		return middle + p + cut.normal * (one.across * fan) + (if out.Magnitude > 0.1 then out.Unit * (one.out + FLARE * early) else Vector3.zero) + UP * (cut.tilt * early)
	end
	local function aimed(one: Lane, far: number): (Vector3, Vector3)
		local way = at(one, far + 0.3) - at(one, math.max(far - 0.3, 0))
		return at(one, far), if way.Magnitude > 1e-3 then way.Unit else Vector3.xAxis
	end
	-- The place that is at this share of the blade as the eye sees it: the part that comes straight at the camera counts for nothing. The
	-- widest point of the blade is put there, otherwise a short end would look cut with scissors.
	local function seenAt(one: Lane, tail: number, head: number, share: number): number
		local before = at(one, tail)
		for i = 1, PIECES do
			local p = at(one, tail + (head - tail) * i / PIECES)
			local look, step = p - eye, p - before
			sums[i + 1] = sums[i] + look:Cross(step).Magnitude / math.max(look:Dot(look), 0.1)
			before = p
		end
		local wanted = share * sums[PIECES + 1]
		for i = 1, PIECES do
			if sums[i + 1] >= wanted then
				return tail + (head - tail) * (i - 1 + (wanted - sums[i]) / math.max(sums[i + 1] - sums[i], 1e-6)) / PIECES
			end
		end
		return head
	end
	for _, blade in cut.blades do
		local one = blade.lane
		local head = cut.long + one.lead * fly
		local tail = one.tail * cut.long
		tail += (head - tail) * math.min(gone, 1) ^ (if one.isLine then 1.2 else 1.5)
		local clear = if head - tail < 0.25 then 1 else smooth(0.8, 1, gone)
		for _, beam in blade.beams do
			self.kit:Fade(beam, clear)
		end
		if clear >= 1 then
			continue
		end
		local from, leave = aimed(one, tail)
		local to, enter = aimed(one, head)
		local belly, through = aimed(one, seenAt(one, tail, head, 0.6 - 0.2 * gone))
		local view = belly - eye
		local away = math.max(view.Magnitude, 0.1)
		-- a band that comes straight at the camera shows its width and no length: a blunt end
		local wide = one.width * thin * math.clamp(away / NEAR, 0.4, 1) * (0.3 + 0.7 * through:Cross(view / away).Magnitude)
		if one.isLine then
			lay(blade.beams[1], from, leave, to, enter, 0, wide)
		else
			lay(blade.beams[1], from, leave, belly, through, 0, wide)
			lay(blade.beams[2], belly, through, to, enter, wide, 0)
		end
	end
end

-- One more sample of the way of the fist; begun is called in the frame in which its cut appears.
local function record(self: Slash, place: (string) -> Vector3, middle: Vector3, chest: Vector3, begun: (string) -> ())
	local hit, way, age = Config.Strike.Hits[self.index], self.way, self.age
	local name = FISTS[self.index]
	local at = place(name) - middle
	local held = way[#way]
	if held and (held.at - at).Magnitude < 0.05 then -- a fist that is still, or a body drawn less often than the effects
		if self.current and self.current.age < 0 and age - held.age > PATIENCE then
			self.current.age = 0
		elseif not self.current then
			held.at, held.age = at, age
		end
		return
	end
	table.insert(way, { at = at, age = age })
	while #way > 2 and way[2].age <= hit.At - BEFORE do -- one from before the swing is enough
		table.remove(way, 1)
	end
	local last, now = way[#way - 1], way[#way]
	if not last or now.age <= last.age or now.age <= hit.At - BEFORE then
		return
	end
	local pace = (now.at - last.at).Magnitude / (now.age - last.age)
	local cut = self.current
	if not cut and pace > FAST and last.age < hit.At then
		cut = self.cuts[self.next]
		self.next = self.next % #self.cuts + 1
		self.current = cut
		free(self, cut)
		cut.isBusy, cut.age, cut.size = true, -1, if hit.Throw then 1.3 else 1
		begun(name)
	end
	if cut and cut.age < 0 then
		if pace > SLOW then
			trace(cut, way, chest)
		else
			cut.age = 0
		end
	end
end

-- place: of the body. middle: of the avatar.
function Slash.Step(self: Slash, dt: number, place: (string) -> Vector3, middle: Vector3, eye: Vector3, begun: (string) -> ())
	local chest = place("Chest") - middle
	local hit = Config.Strike.Hits[self.index]
	if hit then
		self.age += dt
		record(self, place, middle, chest, begun)
		local cut = self.current
		if self.age > hit.Length then
			self.index = 0
			if cut and cut.age < 0 then
				cut.age = 0
			end
		end
	end
	for _, cut in self.cuts do
		if not cut.isBusy then
			continue
		end
		if cut.age >= 0 then
			cut.age += dt
		end
		if cut.age >= LIFE then
			free(self, cut)
		else
			draw(self, cut, middle, chest, eye)
		end
	end
end

function Slash.Clear(self: Slash)
	self.index, self.current = 0, nil
	for _, cut in self.cuts do
		free(self, cut)
	end
end

return Slash
