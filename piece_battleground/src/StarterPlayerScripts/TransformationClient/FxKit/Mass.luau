--!strict
-- The standing smoke of the body: four long ribbons, no two alike. A tall one climbs around the low fist and breaks above the head, a short
-- quick one rolls behind the raised arm; both lie on a plane just behind the body, whatever the side it is seen from, and never hide the
-- face. Two thin ones pass in front: one winds around the raised arm, one sweeps low across the shins.
-- A ribbon is a chain of beams: the end of one is the start of the next (same place, same direction, same width) and the picture tiles
-- along its length, so that it reads as one length of smoke that never stops flowing upward. Waves run up the chain, which hangs on the
-- body with a small delay, like a cloth.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local Timeline = require(Shared.Timeline)
local Kit = require(script.Parent.Kit)

local Mass = {}
Mass.__index = Mass

-- place: of the body, or ARM. offset: X outward, Y up, Z toward the eye, in studs for the final body. width: of the ribbons that meet there.
-- from: strength of the smoke at which the chain reaches this knot. quality: the lowest one that has this knot.
type Mark = { place: string, offset: Vector3, width: number, from: number, quality: number }
type Knot = { mark: Mark, at: Vector3?, grown: number }
type Stream = { side: number, flow: number, wave: number, isFront: boolean, marks: { Mark } }
type Chain = { stream: Stream, turn: number, knots: { Knot }, beams: { Beam } }
type Fields = { kit: Kit.Kit, place: (string) -> Vector3, chains: { Chain }, clock: number, isShown: boolean }
export type Mass = typeof(setmetatable({} :: Fields, Mass))

local smooth = Timeline.smooth
local UP = Vector3.yAxis
local FOLLOW = 11 -- per second: how fast the knots catch up with the body
local REACH = 0.2 -- of strength: between the first wisp at a knot and its full width
local BEHIND = 1.8 -- studs, from the chest, or the arm of that side when it is farther, to the plane of a tall ribbon
local CLEAR = 1.9 -- studs on the screen between the fist and the ribbon that passes in front of its arm
local LOWEST = 1.2 -- studs above the floor, which would cut the picture with a straight line
local TOP_FIRST = Config.Effects.BeamTopFirst
local OVERLAP = 0.12 -- of the width: two ribbons that meet cover each other a little, so that no gap can open between them

local function at(place: string, x: number, y: number, z: number, width: number, from: number, quality: number?): Mark
	return { place = place, offset = Vector3.new(x, y, z), width = width, from = from, quality = quality or 1 }
end
local ARM = "Arm" -- the upper arm of this side
-- flow: pictures per second that run up the chain. wave: studs that it sways.
local STREAMS: { Stream } = {
	{ side = 1, flow = 0.5, wave = 0.5, isFront = false, marks = { -- tall: hip, low fist, far above the head, then over itself
		at("Chest", 0.6, -2.4, 0, 0.2, 0.46),
		at("RightFist", 0.6, -2.6, 0, 2, 0.41),
		at("RightFist", 2.7, -0.4, 0, 3.2, 0.36, 2),
		at("RightShoulder", 3.6, 1.4, 0, 3.8, 0.12),
		at("Head", 3.4, 2.8, 0, 4.4, 0, 2),
		at("Head", 2.4, 5, 0, 3.6, 0),
		at("Head", 0.8, 6.2, 0, 2.2, 0, 3),
		at("Head", 0.2, 4.9, 0, 0.1, 0),
	} },
	{ side = -1, flow = 0.85, wave = 0.35, isFront = false, marks = { -- short: waist, around the raised elbow, rolls back over the shoulder
		at("Chest", 1, -1.6, 0, 0.2, 0.44),
		at("LeftElbow", 1.2, -2.2, 0, 2, 0.4),
		at("LeftElbow", 2.4, 0.4, 0, 2.8, 0.36, 2),
		at("LeftShoulder", 2, 2.2, 0, 3, 0),
		at("LeftShoulder", 0.6, 3.6, 0, 1.6, 0, 3),
		at("LeftShoulder", -0.3, 2.8, 0, 0.1, 0),
	} },
	{ side = -1, flow = 0.7, wave = 0.25, isFront = true, marks = { -- around the raised arm
		at("LeftShoulder", 0.6, -2.4, -1.4, 0.1, 0.44),
		at(ARM, 0.1, -2, 1.2, 0.9, 0.42),
		at(ARM, -0.3, 0.3, 1.9, 1.3, 0.4),
		at(ARM, 1, 2.3, -0.4, 1.5, 0.38, 2),
		at(ARM, 2.6, 3.4, -2, 1.5, 0.36),
		at(ARM, 3, 5, -2.4, 0.1, 0.34),
	} },
	{ side = 1, flow = 0.6, wave = 0.3, isFront = true, marks = { -- low, from the side of the raised arm across the shins, then out
		at("Ground", -4.6, 2.2, -0.6, 0.1, 0.46),
		at("Ground", -2.6, 1.3, 1.4, 0.8, 0.44),
		at("Ground", 0.2, 1.3, 2.4, 1.1, 0.42, 2),
		at("Ground", 3.6, 1.4, 1.6, 1.6, 0.4),
		at("Ground", 6.6, 2.6, 0, 1.4, 0.38),
		at("Ground", 7.4, 5, -0.6, 0.1, 0.36),
	} },
}

function Mass.new(kit: Kit.Kit, place: (string) -> Vector3): Mass
	local chains: { Chain } = {}
	for _, stream in STREAMS do
		local knots: { Knot }, beams: { Beam } = {}, {}
		for _, mark in stream.marks do
			if mark.quality <= kit.quality then
				table.insert(knots, { mark = mark, at = nil, grown = 0 })
			end
		end
		for i = 1, #knots - 1 do
			local beam = kit:Beam("Trunk")
			beam.TextureSpeed = if TOP_FIRST then stream.flow else -stream.flow
			beams[i] = beam
		end
		table.insert(chains, { stream = stream, turn = stream.side, knots = knots, beams = beams })
	end
	return setmetatable({ kit = kit, place = place, chains = chains, clock = 0, isShown = false } :: Fields, Mass)
end

-- A knot of the smoke that is already there behind the body, for the curls that leave it. Falls back on the shoulder.
function Mass.Pick(self: Mass, side: number): () -> Vector3
	local open: { Knot } = {}
	for _, chain in self.chains do
		if chain.stream.side == side and not chain.stream.isFront then
			for _, knot in chain.knots do
				if knot.grown > 0.5 and knot.at then
					table.insert(open, knot)
				end
			end
		end
	end
	if #open == 0 then
		return function()
			return self.place(if side > 0 then "RightShoulder" else "LeftShoulder")
		end
	end
	local knot = open[self.kit.random:NextInteger(1, #open)]
	return function()
		return knot.at or self.place(knot.mark.place)
	end
end

local function aim(spot: Attachment, place: Vector3, way: Vector3)
	local x = if way.Magnitude > 1e-3 then way.Unit else UP
	local z = x:Cross(if math.abs(x.Y) < 0.95 then UP else Vector3.zAxis).Unit
	spot.WorldCFrame = CFrame.fromMatrix(place, x, z:Cross(x), z)
end

local function drawBeam(self: Mass, chain: Chain, i: number, wide: number, clear: number)
	local knots, beam = chain.knots, chain.beams[i]
	local a, b = knots[i], knots[i + 1]
	local from, to = a.at :: Vector3, b.at :: Vector3
	local before, after = knots[i - 1], knots[i + 2]
	local leave = if before then (to - (before.at :: Vector3)) / 6 else (to - from) / 3
	local enter = if after then ((after.at :: Vector3) - from) / 6 else (to - from) / 3
	if not TOP_FIRST then
		a, b, from, to, leave, enter = b, a, to, from, -enter, -leave
	end
	beam.Width0, beam.Width1 = a.mark.width * a.grown * wide, b.mark.width * b.grown * wide
	aim(beam.Attachment0 :: Attachment, if leave.Magnitude > 1e-3 then from - leave.Unit * (beam.Width0 * OVERLAP) else from, leave)
	aim(beam.Attachment1 :: Attachment, to, enter)
	beam.CurveSize0, beam.CurveSize1 = leave.Magnitude, enter.Magnitude
	self.kit:Fade(beam, clear)
end

-- strength: 0 to 1, how much smoke there is. reach: distance of the smoke from the body, 1 in the normal state. seen: 0 to 1.
-- right: the right of the fighter.
function Mass.Step(self: Mass, dt: number, strength: number, reach: number, seen: number, scale: number, eye: Vector3, right: Vector3)
	if strength <= 0.01 then
		if self.isShown then
			self:Clear()
		end
		return
	end
	self.isShown = true
	self.clock += dt
	local clock, middle = self.clock, self.place("Chest")
	local toEye = (eye - middle) * Vector3.new(1, 0, 1)
	local near = if toEye.Magnitude > 0.05 then toEye.Unit else Vector3.zAxis
	local across = UP:Cross(near) -- the right of the picture
	local follow = 1 - math.exp(-FOLLOW * dt)
	local floor = self.place("Ground").Y + LOWEST * scale
	for _, chain in self.chains do
		local stream, last = chain.stream, #chain.knots
		-- outward is the side of the picture where this arm is; it turns over while the arm points at the eye
		chain.turn += (math.clamp(across:Dot(right) * stream.side * 2.5, -1, 1) - chain.turn) * follow
		local out = across * chain.turn
		local isOut = false
		local arm = if stream.side > 0 then "Right" else "Left"
		local elbow, fist = self.place(arm .. "Elbow"), self.place(arm .. "Fist")
		local plane = math.max((eye - middle):Dot(near), (eye - elbow):Dot(near), (eye - fist):Dot(near)) + BEHIND * scale
		local upper = self.place(arm .. "Shoulder"):Lerp(elbow, 0.6)
		for i, knot in chain.knots do
			local mark = knot.mark
			local pulse = clock * (2 + 2.4 * stream.flow) - i * 1.3 -- the wave travels up the chain
			local loose = stream.wave * (0.5 + 1.3 * i / last)
			local sway = Vector3.new(math.sin(pulse), 0.7 * math.cos(pulse * 0.8 + stream.side), 0) * loose
			local from, far = (if mark.place == ARM then upper else self.place(mark.place)) - eye, 1
			if not stream.isFront then -- onto the plane, at the same place on the screen
				far = math.clamp(plane / math.max(-from:Dot(near), 1), 0.6, 1.8)
			end
			local offset = (mark.offset + sway) * (scale * reach * far * math.min(1, 0.4 + strength)) -- a thin smoke stays closer
			local goal = eye + from * far + out * offset.X + UP * offset.Y + near * offset.Z
			if mark.place == ARM and mark.offset.Z > 0 then -- it makes way for the fist, toward the body
				local beside = goal - fist
				goal -= out * math.max(CLEAR * scale - (beside - near * beside:Dot(near)).Magnitude, 0)
			end
			goal = Vector3.new(goal.X, math.max(goal.Y, floor), goal.Z)
			local known = knot.at
			knot.at = if known and (known - goal).Magnitude < 12 then known:Lerp(goal, follow) else goal
			knot.grown = smooth(mark.from, mark.from + REACH, strength)
			isOut = isOut or knot.grown > 0
		end
		-- the whole chain is switched on and off at once, even where it has no width yet: its pictures must run in step
		for i in chain.beams do
			drawBeam(self, chain, i, scale * (0.72 + 0.36 * strength), if isOut then 1 - 0.95 * math.min(strength * 4, 1) * seen else 1)
		end
	end
end

function Mass.Clear(self: Mass)
	self.isShown = false
	for _, chain in self.chains do
		for _, knot in chain.knots do
			knot.at, knot.grown = nil, 0
		end
		for _, beam in chain.beams do
			self.kit:Fade(beam, 1)
		end
	end
end

return Mass
