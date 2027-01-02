--!strict
-- The cloud that hides an exchange of bodies: opaque lobes of smoke that swell around the body a little too far, settle, and go on rolling
-- and growing; then each lobe is drawn out into a shred that flies off while the one in the middle lifts like a curtain. Solid shapes, so that
-- the cover is complete whatever the graphics level does to particles; the particles only soften it.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Timeline = require(ReplicatedStorage:WaitForChild("Transformation").Timeline)
local Kit = require(script.Parent.Kit)
local Licks = require(script.Parent.Licks)
local Meshes = require(script.Parent.Meshes)

local Cloud = {}
Cloud.__index = Cloud

type Puff = { shape: Meshes.Shape, offset: Vector3, size: number, delay: number, roll: number }
type Fields = {
	kit: Kit.Kit,
	core: Puff?,
	puffs: { Puff },
	burst: { Kit.Source },
	spots: { Attachment },
	licks: Licks.Licks,
	torn: number, -- shreds already thrown
}
export type Cloud = typeof(setmetatable({} :: Fields, Cloud))

local SWELL = 0.15 -- seconds
local TEAR = 0.45 -- seconds: from the first opening to the last shred of a lobe
local UP = Vector3.yAxis
local TAU = 2 * math.pi
local smooth = Timeline.smooth

function Cloud.new(kit: Kit.Kit): Cloud
	local random = kit.random
	local function puff(name: string, offset: Vector3, size: number, delay: number): Puff?
		local shape = kit:Shape(name, true)
		return if shape then { shape = shape, offset = offset, size = size, delay = delay, roll = random:NextNumber(0.8, 1.5) } else nil
	end
	local puffs: { Puff } = {}
	local around = kit:Pick(3, 5, 7)
	for i = 1, around do
		local angle = i / around * TAU + random:NextNumber(-0.25, 0.25)
		local far = random:NextNumber(3.2, 4.3)
		table.insert(puffs, puff(if i % 2 == 0 then "PuffA" else "PuffB", Vector3.new(math.cos(angle) * far, if i % 2 == 0 then random:NextNumber(1.8, 3.6) else random:NextNumber(-1.6, -0.4), math.sin(angle) * far), random:NextNumber(0.42, 0.66), random:NextNumber(0, 0.03)) :: Puff)
	end
	local burst, spots = {}, {}
	for i = 1, kit:Pick(3, 4, 5) do
		spots[i] = kit:Spot()
		burst[i] = kit:Source(spots[i], "Burst")
	end
	return setmetatable({ kit = kit, core = puff("PuffA", UP, 1.2, 0), puffs = puffs, burst = burst, spots = spots, licks = Licks.new(kit, kit:Pick(4, 6, 8)), torn = 0 } :: Fields, Cloud)
end

-- The soft part: drawn puffs of smoke in front of the lobes.
function Cloud.Burst(self: Cloud, middle: Vector3, count: number)
	self.torn = 0
	for i, source in self.burst do
		local angle = i / #self.burst * TAU
		self.spots[i].WorldCFrame = CFrame.new(middle + Vector3.new(math.cos(angle) * 2.8, (i % 3) * 2 - 1.4, math.sin(angle) * 2.8))
		self.kit:Burst(source, count)
	end
end

-- From 0 to 12 % too large in SWELL seconds, back to 1, then larger and larger, slowly.
local function swell(age: number): number
	return 1.12 * smooth(0, SWELL, age) - 0.12 * smooth(SWELL, 1.8 * SWELL, age) + 0.22 * math.max(age - SWELL, 0)
end

local function place(puff: Puff, at: CFrame, scale: Vector3, clear: number)
	puff.shape.part.Transparency = clear
	if clear < 1 then
		Meshes.place(puff.shape, at, scale:Max(Vector3.one * 0.02))
	end
end

-- age: since the first puff. hold: age at which the cover opens. middle: of the body. eye, right: for the shreds.
-- false when nothing is left of it.
function Cloud.Step(self: Cloud, age: number, hold: number, dt: number, middle: Vector3, eye: Vector3, right: Vector3): boolean
	local open = age - hold
	local toEye = (eye - middle) * Vector3.new(1, 0, 1)
	local near = if toEye.Magnitude > 0.05 then toEye.Unit else Vector3.zAxis
	local across = UP:Cross(near) -- the right of the picture
	local lit = CFrame.lookAt(Vector3.zero, -near) -- the light drawn on the lobes comes from the upper left, and from the eye
	for _, puff in self.puffs do
		local grown = if age > puff.delay then swell(age - puff.delay) else 0
		local torn = smooth(puff.delay * 3, TEAR, open)
		local out = (puff.offset * Vector3.new(1, 0, 1)).Unit
		local side = if out:Dot(across) < 0 then -1 else 1
		local flight = (out - near * math.max(out:Dot(near), 0) + across * (0.2 * side)).Unit
		local at = middle + puff.offset * (grown * (0.9 + 0.35 * math.max(age - SWELL, 0))) + (flight * 8 + UP * 3.4) * torn
		-- its top rolls outward in the picture; torn, it is drawn out into a splinter that flies, never at the eye
		local turn = (CFrame.fromAxisAngle(near, -side * puff.roll * math.min(age, hold)) * lit):Lerp(CFrame.lookAt(Vector3.zero, flight + UP * 0.5), torn)
		local thin = puff.size * grown * (1 - torn) ^ 1.8
		place(puff, CFrame.new(at) * turn, Vector3.new(thin, thin, puff.size * grown * (1 - 0.35 * torn)), if grown <= 0.02 then 1 else smooth(0.55, 1, torn))
	end
	local core = self.core
	if core then
		local grown, lift = swell(age), smooth(0, TEAR * 0.8, open)
		local thin = core.size * grown * (1 - lift) ^ 1.1
		place(core, CFrame.new(middle + UP * (1 + 9 * lift)) * CFrame.fromAxisAngle(near, 0.5 * age) * lit, Vector3.new(thin, core.size * grown * (1 - 0.35 * lift), thin), if lift >= 1 then 1 else smooth(0.5, 1, lift))
	end
	local licks, pieces = self.licks, #Licks.Tear
	while self.torn < #licks.list and open > self.torn * 0.02 - 0.06 and open < TEAR do
		self.torn += 1
		licks:Throw(Licks.Tear, function()
			return middle
		end, if self.torn % 2 == 0 then 1 else -1, 1, 1, (self.torn - 1) // 2 % pieces + 1)
	end
	licks:Step(dt, eye, right, 1)
	return open < TEAR or licks:Busy() > 0
end

function Cloud.Clear(self: Cloud)
	self.licks:Clear()
	for _, puff in self.puffs do
		puff.shape.part.Transparency = 1
	end
	if self.core then
		self.core.shape.part.Transparency = 1
	end
end

return Cloud
