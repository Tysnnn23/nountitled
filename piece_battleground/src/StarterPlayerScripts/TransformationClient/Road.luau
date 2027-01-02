--!strict
-- The way in front of somebody who springs along the ground, looked at once, when he starts: how high it goes, and how
-- far it is open. Studs are counted along the way itself, so that a slope or stairs take him as far as flat ground.
-- What stops him: a wall, the end of the ground, a step or a slope that nobody walks up.
local World = require(script.Parent.World)

local Road = {}

export type Road = {
	from: Vector3, -- the middle of his body at the start
	way: Vector3, -- along the ground
	heights: { number }, -- of his middle, every STRIDE
	along: { number }, -- studs travelled when he is there
	open: number, -- studs that he may travel
}

local STRIDE = 0.5 -- studs between two looks at the ground
local CLIMB = math.tan(World.CLIMB) * STRIDE -- what the ground rises on the steepest slope
local LEDGE = 1.2 -- studs above that slope: still a step; a wall of 2 studs is more
local STEP = 4 -- studs: ground that much lower is still a way to go
local BELOW = 12 -- the same under somebody who is in the air
local HEAD = 1.5 -- the ground is looked for from this far above his middle: not through a ceiling
local SPREAD = 2 -- strides before and after: he goes through the middle of them, so that stairs are a slope
local SETTLE = 6 -- strides to come to his right height above the ground
local EDGE = 1.5 -- studs kept before the end of the ground
local BEND = 0.3 -- studs: less than that is still a straight line
local WALL = 3 -- studs kept between the middle of the body and a wall
local BODY = { { 0, 1.1 }, { 2.2, 0.9 } } -- what the body meets: height above its middle, radius

-- Studs that the body can go along this line before it is too near to a wall that stands on it.
local function bodyRoom(from: Vector3, line: Vector3): number
	local nearest = math.huge
	for _, ball in BODY do
		nearest = math.min(nearest, World.wall(from + Vector3.yAxis * ball[1], line.Unit, line.Magnitude, ball[2]))
	end
	return nearest - WALL
end

-- Height of the ground, or of his feet when he flies above it, every STRIDE; and how far ahead it can be followed.
local function ground(from: Vector3, way: Vector3, leg: number, isInAir: boolean, count: number): ({ number }, number, boolean)
	local down = leg + (if isInAir then BELOW else STEP)
	local under = World.ground(from, HEAD, down)
	local isHeld = under ~= nil or not isInAir -- who springs above nothing crosses it
	local low = if under and not isInAir then under else from.Y - leg
	local feet, open, excess, foot = { low }, math.huge, 0, 1
	for i = 2, count do
		local level = low
		if open == math.huge then
			local spot = from + way * ((i - 1) * STRIDE)
			local found = World.ground(Vector3.new(spot.X, low + leg, spot.Z), HEAD, down)
			if found then
				level = math.max(found, if isInAir then low else low - CLIMB)
				excess = math.max(excess + level - low - CLIMB, 0)
				if excess == 0 then
					foot = i
				elseif excess > LEDGE then
					open, level = (foot - 1) * STRIDE - WALL, feet[foot]
					for k = foot + 1, i - 1 do
						feet[k] = level
					end
				end
			elseif isHeld then
				open = (i - 2) * STRIDE - EDGE
			end
		end
		feet[i], low = level, level -- beyond what stops him: straight on, for the walls that stand there
	end
	return feet, open, under ~= nil
end

local function middle(feet: { number }, i: number): number
	local wide = math.min(SPREAD, i - 1, #feet - i)
	if wide <= 0 then
		return feet[i]
	end
	local sum = -(feet[i - wide] + feet[i + wide]) / 2
	for k = i - wide, i + wide do
		sum += feet[k]
	end
	return sum / (2 * wide)
end

local function spotOf(road: Road, i: number): Vector3
	local spot = road.from + road.way * ((i - 1) * STRIDE)
	return Vector3.new(spot.X, road.heights[i], spot.Z)
end

local function isStraight(heights: { number }, a: number, b: number): boolean
	for i = a + 1, b - 1 do
		if math.abs(heights[a] + (heights[b] - heights[a]) * (i - a) / (b - a) - heights[i]) > BEND then
			return false
		end
	end
	return true
end

-- reach: studs that he may go at most; gap: studs that his fist needs in front of him at the end.
function Road.look(humanoid: Humanoid, root: BasePart, way: Vector3, isInAir: boolean, reach: number, gap: number): Road
	local from, leg = root.Position, World.legLength(humanoid, root)
	local count = math.ceil((reach + gap) / STRIDE) + SPREAD + 1
	local feet, ahead, isUnder = ground(from, way, leg, isInAir, count)
	local off = if isInAir or not isUnder then 0 else math.clamp(from.Y - leg - feet[1], -1, 1)
	local road: Road = { from = from, way = way, heights = {}, along = { 0 }, open = math.huge }
	local heights, along = road.heights, road.along
	for i = 1, count do
		heights[i] = middle(feet, i) + leg + off * math.max(1 - (i - 1) / SETTLE, 0)
		if i > 1 then
			along[i] = along[i - 1] + math.sqrt(STRIDE ^ 2 + (heights[i] - heights[i - 1]) ^ 2)
		end
	end
	local open = if ahead < math.huge then Road.along(road, ahead) else math.huge
	local fist = Vector3.yAxis * (World.CHEST - leg)
	local a = 1
	while a < count and along[a] - gap < math.min(open, reach) do
		local b = a + 1
		while b < count and isStraight(heights, a, b + 1) do
			b += 1
		end
		local spot = spotOf(road, a)
		local line = spotOf(road, b) - spot
		local arm = World.wall(spot + fist, line.Unit, line.Magnitude, World.FIST) - gap
		open = math.min(open, along[a] + math.min(bodyRoom(spot, line), arm))
		a = b
	end
	road.open = open
	return road
end

-- Studs travelled when he is that far ahead of the start, straight.
function Road.along(road: Road, ahead: number): number
	local along, x = road.along, ahead / STRIDE
	local i = math.clamp(math.floor(x) + 1, 1, #along - 1)
	if x <= 0 then
		return ahead
	end
	return along[i] + (along[i + 1] - along[i]) * (x - i + 1)
end

-- Height of his middle there.
function Road.height(road: Road, ahead: number): number
	local heights, x = road.heights, ahead / STRIDE
	local i = math.clamp(math.floor(x) + 1, 1, #heights - 1)
	return heights[i] + (heights[i + 1] - heights[i]) * math.clamp(x - i + 1, 0, 1)
end

-- Where he is once he has travelled so many studs.
function Road.at(road: Road, travelled: number): Vector3
	local along, i = road.along, 1
	while i < #along - 1 and along[i + 1] < travelled do
		i += 1
	end
	local x = (i - 1 + math.max(travelled - along[i], 0) / (along[i + 1] - along[i])) * STRIDE
	local spot = road.from + road.way * x
	return Vector3.new(spot.X, Road.height(road, x), spot.Z)
end

-- What he may still travel of the next `step` studs, from where he really is: for what was not there at the start.
function Road.room(road: Road, at: Vector3, travelled: number, step: number): number
	local line = Road.at(road, travelled + step + WALL) - at
	return if line.Magnitude > 0.05 then math.min(bodyRoom(at, line), step) else step
end

return Road
