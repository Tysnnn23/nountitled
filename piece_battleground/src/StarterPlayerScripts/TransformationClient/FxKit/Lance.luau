--!strict
-- The mark of an arm that shoots out: a white blade along the whole way of the forearm, from where it was folded, with a crimson then a black edge
-- on both sides, all of it pointed. It lies behind the arm as the eye sees it, so the arm stays whole in front of it. It ends from its tail while the
-- fist stands still. An eye that looks along the arm has the whole blade in front of the fist: for that one it is thinner and lasts an instant.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Timeline = require(ReplicatedStorage:WaitForChild("Transformation").Timeline)
local Kit = require(script.Parent.Kit)

local Lance = {}
Lance.__index = Lance

-- One beam each: a spindle that bows out. across: studs from the middle, where it bows most. width: studs at its belly. tail, lead: studs before the start and after the fist.
type Lane = { across: number, width: number, tail: number, lead: number, color: string, glow: number }
type Fields = { kit: Kit.Kit, beams: { Beam }, from: Vector3, age: number }
export type Lance = typeof(setmetatable({} :: Fields, Lance))

local smooth = Timeline.smooth
local STAY, LIFE = 0.05, 0.2 -- seconds: whole, then while it ends
local DEEP = 1.1 -- studs behind the arm
local BRIEF = { 0.05, 0.085 } -- seconds: for who looks along the arm
local NEAR = 13 -- studs: closer to the eye than this, it is thinner, so that it does not fill the screen of the player

local LANES: { Lane } = {
	{ across = 0, width = 6.4, tail = 0, lead = 3.6, color = "Smoke", glow = 0.3 },
	{ across = 1.8, width = 2, tail = 0.4, lead = 2.2, color = "Crimson", glow = 0.1 },
	{ across = -1.75, width = 1.8, tail = -0.6, lead = 2.6, color = "Crimson", glow = 0.1 },
	{ across = 2.45, width = 1.9, tail = -0.1, lead = 1.6, color = "Ink", glow = 0 },
	{ across = -2.4, width = 2.1, tail = 0.3, lead = 1.5, color = "Ink", glow = 0 },
}

function Lance.new(kit: Kit.Kit): Lance
	local beams: { Beam } = {}
	for i, lane in LANES do
		local beam = kit:Beam("Shard")
		beam.Color, beam.Segments = Kit.tints[lane.color], if lane.across == 0 then 1 else 10
		beam.LightEmission, beam.LightInfluence, beam.Brightness = lane.glow, 0, if lane.glow > 0 then 1.5 else 1
		beams[i] = beam
	end
	return setmetatable({ kit = kit, beams = beams, from = Vector3.zero, age = math.huge } :: Fields, Lance)
end

-- from: where it starts, at the elbow when the fist left. age: seconds since then.
function Lance.Start(self: Lance, from: Vector3, age: number)
	self.from, self.age = from, age
end

local function hide(self: Lance)
	for _, beam in self.beams do
		self.kit:Fade(beam, 1)
	end
end

-- X along this way, for the curve of a beam.
local function along(at: Vector3, way: Vector3): CFrame
	local x = way.Unit
	local z = x:Cross(if math.abs(x.Y) < 0.95 then Vector3.yAxis else Vector3.zAxis).Unit
	return CFrame.fromMatrix(at, x, z:Cross(x), z)
end

function Lance.Step(self: Lance, dt: number, fist: Vector3, eye: Vector3, seen: number)
	if self.age >= STAY + LIFE then
		return
	end
	self.age += dt
	local gone = math.max(self.age - STAY, 0) / LIFE
	local way = fist - self.from
	local long = way.Magnitude
	if gone >= 1 or long < 1 then
		hide(self)
		return
	end
	local ahead = way / long
	local look = self.from:Lerp(fist, 0.6) - eye
	local across = ahead:Cross(look)
	across = if across.Magnitude > 0.01 then across.Unit else Vector3.yAxis
	local behind = look.Unit * DEEP
	local thin = math.clamp(look.Magnitude / NEAR, 0.45, 1) * (1 - 0.7 * smooth(0.1, 1, gone)) * smooth(0, 6, long)
	local open = smooth(0.25, 0.7, ahead:Cross(look.Unit).Magnitude) -- 0: seen along, 1: seen from the side
	local shown = seen * math.max(open, 1 - smooth(BRIEF[1], BRIEF[2], self.age))
	thin *= 0.6 + 0.4 * open
	local fly = 1 - (1 - math.min(self.age / 0.12, 1)) ^ 2
	for i, lane in LANES do
		local beam = self.beams[i]
		local head = long + lane.lead * fly
		local tail = -lane.tail + (head + lane.tail) * gone ^ 1.4
		local reach = (head - tail) / 3
		local out = across * (lane.across * thin)
		local a, b = self.from + behind + ahead * tail + out * 0.35, self.from + behind + ahead * head + out * 0.25
		local first, last = out * 0.95 + ahead * reach, ahead * reach - out * 1.05 -- a third of the way: the curve bows by three quarters of them
		local p, q = beam.Attachment0 :: Attachment, beam.Attachment1 :: Attachment
		p.WorldCFrame, q.WorldCFrame = along(a, first), along(b, last)
		beam.CurveSize0, beam.CurveSize1 = first.Magnitude, last.Magnitude
		beam.Width0, beam.Width1 = lane.width * thin, lane.width * thin
		self.kit:Fade(beam, 1 - (1 - smooth(0.75, 1, gone)) * shown)
	end
end

function Lance.Clear(self: Lance)
	self.age = math.huge
	hide(self)
end

return Lance
