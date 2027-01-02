--!strict
-- The arm that sinks into itself: thick black rings with a crimson edge pile up behind the fist, one more at each jerk, pressed against each other like
-- an accordion. On the ball that the arm becomes they cover only its front, smaller and smaller towards the fist; the rest of the ball stays smooth.
-- When the arm shoots out they fly open, still as thick, and are gone at once. They are effects: the body is not touched, and without the imported
-- shape there are none.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local Timeline = require(Shared.Timeline)
local Kit = require(script.Parent.Kit)
local Meshes = require(script.Parent.Meshes)

local Folds = {}
Folds.__index = Folds

type Fold = { shape: Meshes.Shape, age: number, turn: CFrame, isShown: boolean } -- age: seconds since it came out; below 0: not yet
type Fields = { kit: Kit.Kit, list: { Fold }, count: number, open: number, melt: number } -- open, melt: seconds; below 0: no
export type Folds = typeof(setmetatable({} :: Fields, Folds))

local smooth = Timeline.smooth
local SIZE = Config.Effects.KongGun.FoldSize
local DRAWN = 1.36 -- studs: radius of a fold as it is drawn
-- Measured on the mesh of the left arm. Studs from the elbow to the middle of the fist: at the first jerk, and when the arm is a ball.
local FREE, SUNK = 2.06, 1.3
-- Studs: from the middle of the fist back to the first fold, and the radius of this one, at the first jerk, then on the ball, where it lies in front of
-- the wrist; the radius of the last fold there, a little less than the ball in its middle.
local WRIST, FRONT = 0.95, -0.5
local THIN, SMALL, LARGE = 1.3, 1.5, 2.25
local STEP = 0.48 -- studs between two folds
local WIDER = 0.3 -- of its radius, that a fold gains between two of them on an arm that is not a ball yet
local OPEN = 0.045 -- seconds to fly open
local SPREAD = 0.1 -- of its radius, that a fold gains then
local MELT = 0.12 -- seconds to sink back into the arm when the attack is interrupted

function Folds.new(kit: Kit.Kit, count: number): Folds
	local list: { Fold } = {}
	for i = 1, if SIZE > 0 then count else 0 do
		local shape = kit:Shape("Fold", true)
		if shape then
			list[i] = { shape = shape, age = -1, turn = CFrame.Angles(0.07 * math.sin(i * 2.3), i * 2.1, 0.06 * math.cos(i * 1.7)), isShown = false }
		end
	end
	return setmetatable({ kit = kit, list = list, count = 0, open = -1, melt = -1 } :: Fields, Folds)
end

local function hide(fold: Fold)
	if fold.isShown then
		fold.isShown = false
		fold.shape.part.Transparency = 1
	end
end

-- One more. isOld: it was there before this player saw the attack, so it does not swell.
function Folds.Add(self: Folds, isOld: boolean)
	self.open, self.melt = -1, -1
	local fold = self.list[self.count + 1]
	if fold then
		self.count += 1
		fold.age = if isOld then 1 else 0
	end
end

-- The blow: they fly open, whatever the length of the arm. In front of a wall it stays short.
function Folds.Open(self: Folds)
	self.open = if self.count > 0 and self.open < 0 then 0 else self.open
end

function Folds.Melt(self: Folds)
	self.melt = if self.count > 0 and self.melt < 0 then 0 else self.melt
end

function Folds.Step(self: Folds, dt: number, shoulder: Vector3, elbow: Vector3, fist: Vector3)
	if self.count == 0 then
		return
	end
	if self.open >= 0 then
		self.open += dt
	end
	if self.melt >= 0 then
		self.melt += dt
	end
	local open, melt = math.max(self.open, 0) / OPEN, math.max(self.melt, 0) / MELT
	if open >= 1 or melt >= 1 then
		self:Clear()
		return
	end
	local arm = fist - elbow
	local long = arm.Magnitude
	local axis = if long > 0.05 then arm / long else (fist - shoulder).Unit
	local frame = Meshes.across(Vector3.zero, axis, 0)
	local sunk = math.clamp((FREE - long) / (FREE - SUNK), 0, 1)
	local flown = 1 - (1 - open) ^ 2
	local first = WRIST + (FRONT - WRIST) * sunk
	local last = math.max(#self.list - 1, 1)
	for i = 1, self.count do
		local fold = self.list[i]
		fold.age += dt
		local born = fold.age
		local swell = if born < 0.09 then 0.72 + 0.44 * smooth(0, 0.06, born) else 1 + 0.16 * (1 - smooth(0.09, 0.2, born))
		local x = (i - 1) / last
		local ball = SMALL + (LARGE - SMALL) * (1 - (1 - x) ^ 1.5) -- a dome: the steps are higher near the fist
		local radius = (THIN + WIDER * (i - 1)) * (1 - sunk) + ball * sunk
		local at = fist - axis * (first + STEP * (i - 1))
		if self.open > 0 then -- each one stays behind on the forearm, the largest at the elbow
			at = at:Lerp(elbow:Lerp(fist, 0.85 - 0.75 * x), flown)
			radius *= 1 + SPREAD * flown
		end
		radius *= swell * (1 - 0.35 * melt) / DRAWN
		local thick = SIZE * (0.84 + 0.1 * x) * (1 - melt)
		fold.isShown = true
		fold.shape.part.Transparency = smooth(0.2, 1, open)
		Meshes.place(fold.shape, frame * fold.turn + at, Vector3.new(radius, math.max(thick, 0.03), radius))
	end
end

function Folds.Clear(self: Folds)
	self.count, self.open, self.melt = 0, -1, -1
	for _, fold in self.list do
		hide(fold)
	end
end

return Folds
