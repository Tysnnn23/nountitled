--!strict
-- The air around the transformed fighter: from time to time a pale blue light beside an arm and a white feather of wind at his waist; when
-- he runs, lines of wind that open around him and close behind, and small puffs torn off the scarf.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local Timeline = require(Shared.Timeline)
local Kit = require(script.Parent.Kit)
local Licks = require(script.Parent.Licks)

local Breeze = {}
Breeze.__index = Breeze

type Fields = { kit: Kit.Kit, licks: Licks.Licks, spot: Attachment, torn: Kit.Source, calm: number, rush: number, side: number, speed: number, hold: number }
export type Breeze = typeof(setmetatable({} :: Fields, Breeze))

local smooth = Timeline.smooth
local UP = Vector3.yAxis
local WALK, RUN = Config.Animation.WalkSpeed, Config.Animation.RunSpeed

function Breeze.new(kit: Kit.Kit): Breeze
	local spot = kit:Spot()
	return setmetatable({ kit = kit, licks = Licks.new(kit, kit:Pick(4, 7, 10)), spot = spot, torn = kit:Source(spot, "Torn"), calm = 0.4, rush = 0, side = 1, speed = 0, hold = 0 } :: Fields, Breeze)
end

-- The attacker slides forward at each blow: that is not a run. seconds: without its wind. isStill: without the lights and feathers of his waist either.
function Breeze.Hold(self: Breeze, seconds: number, isStill: boolean?)
	self.hold = seconds
	if isStill then
		self.calm = seconds
	end
end

-- Around a blow: blue beside the arm that starts, white feathers that stay where he was.
function Breeze.Strike(self: Breeze, shoulder: Vector3, hips: Vector3, side: number)
	local function there(at: Vector3): () -> Vector3
		return function()
			return at
		end
	end
	self.licks:Throw(Licks.Azure, there(shoulder - UP), side, 1.1, 0.8, self.kit.random:NextInteger(1, 2))
	for i = 1, self.kit:Pick(1, 2, 2) do
		self.licks:Throw(Licks.Feather, there(hips), if i == 1 then side else -side, 1, 1)
	end
end

-- velocity: of the player, studs per second. hips: middle of them. waist, tail: places of the scarf on a side, for what leaves it.
function Breeze.Step(self: Breeze, dt: number, seen: number, velocity: Vector3, hips: () -> Vector3, tail: () -> Vector3, eye: Vector3, right: Vector3)
	local kit, licks = self.kit, self.licks
	local flat = velocity * Vector3.new(1, 0, 1)
	self.speed += (flat.Magnitude - self.speed) * (1 - math.exp(-4 * dt))
	local run = smooth(WALK, RUN, self.speed)
	self.calm -= dt
	self.rush -= dt
	self.hold -= dt
	if seen >= 1 and self.calm <= 0 then
		self.calm = kit.random:NextNumber(0.2, 0.45) * kit:Pick(2.5, 1.5, 1)
		self.side = -self.side
		local choices = if kit.random:NextNumber() < 0.45 then Licks.Azure else Licks.Feather
		licks:Throw(choices, hips, self.side, 1.25, if choices == Licks.Azure then 0.7 else 0.95)
	end
	if seen >= 1 and run > 0.15 and flat.Magnitude > 2 and self.hold <= 0 then
		local back = -flat.Unit
		if self.rush <= 0 then
			self.rush = 0.36 / kit:Pick(1, 2, 3) / run
			self.side = -self.side
			licks:Throw(Licks.Stream, hips, self.side, kit.random:NextNumber(0.85, 1.1), 0.5 + 0.45 * run, nil, back)
		end
		self.spot.WorldPosition = tail()
		kit:Flow(self.torn, 16 * run, dt)
	end
	licks:Step(dt, eye, right, seen)
end

function Breeze.Clear(self: Breeze)
	self.licks:Clear()
end

return Breeze
