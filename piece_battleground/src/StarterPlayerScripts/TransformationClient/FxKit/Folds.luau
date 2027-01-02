--!strict
-- The arm that sinks into itself: thick black rings with a crimson edge pile up between the elbow and the fist, one more at each jerk, pressed
-- against each other like an accordion. When the arm shoots out they fly open along it, thinner and wider, and are gone. They are effects: the body is
-- not touched, and without the imported shape there are none.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local Timeline = require(Shared.Timeline)
local Kit = require(script.Parent.Kit)
local Meshes = require(script.Parent.Meshes)

local Folds = {}
Folds.__index = Folds

type Fold = { shape: Meshes.Shape, age: number, turn: CFrame, isShown: boolean } -- age: seconds since it came out; below 0: not yet
type Fields = { kit: Kit.Kit, list: { Fold }, count: number, open: number, melt: number }
export type Folds = typeof(setmetatable({} :: Fields, Folds))

local smooth = Timeline.smooth
local SIZE = Config.Effects.KongGun.FoldSize
local DRAWN = 1.36 -- studs: radius of a fold as it is drawn
local FREE, SUNK = 2.1, 1.2 -- studs from the elbow to the middle of the fist: as built, and when the arm is a ball
local WRIST, PRESSED = 1, 0.5 -- studs from the middle of the fist to the first fold, then; the next ones go toward the shoulder
local THIN = 1.42 -- studs: radius of a fold on an arm as built; on the ball they follow its swelling, a third of each comes out of it
local RADII = { 1.96, 2.12, 2, 1.84 }
local STEP = 0.5 -- studs between two folds
local OPEN = 0.13 -- seconds to fly open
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
	local axis = if arm.Magnitude > 0.05 then arm.Unit else (fist - shoulder).Unit
	local frame = Meshes.across(Vector3.zero, axis, 0)
	local sunk = math.clamp((FREE - arm.Magnitude) / (FREE - SUNK), 0, 1)
	local wrist = WRIST + (PRESSED - WRIST) * sunk
	local flown = 1 - (1 - open) ^ 2
	for i = 1, self.count do
		local fold = self.list[i]
		fold.age += dt
		local born = fold.age
		local swell = if born < 0.09 then 0.72 + 0.44 * smooth(0, 0.06, born) else 1 + 0.16 * (1 - smooth(0.09, 0.2, born))
		local at = (fist - axis * (wrist + STEP * (i - 1))):Lerp(shoulder:Lerp(fist, 1 - (i - 0.3) / (self.count + 1)), flown)
		local radius = (THIN + (RADII[math.min(i, #RADII)] - THIN) * sunk) * swell * (1 + 0.6 * flown) * (1 - 0.35 * melt) / DRAWN
		local thick = SIZE * 0.86 * (1 - open) * (1 - melt)
		if not fold.isShown then
			fold.isShown = true
			fold.shape.part.Transparency = 0
		end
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
