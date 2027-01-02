--!strict
-- What exists only once transformed: the scarf of smoke, the air around him, the cuts of his fists and the blows that land. Made at the first
-- frame after the nine seconds.
local Breeze = require(script.Parent.Breeze)
local Hit = require(script.Parent.Hit)
local Kit = require(script.Parent.Kit)
local Scarf = require(script.Parent.Scarf)
local Slash = require(script.Parent.Slash)

local Rest = {}
Rest.__index = Rest

type Fields = { kit: Kit.Kit, place: (string) -> Vector3, root: BasePart, scarf: Scarf.Scarf, breeze: Breeze.Breeze, slash: Slash.Slash, hit: Hit.Hit, tail: () -> Vector3, tailAge: number, begun: (string) -> (), hips: () -> Vector3 }
export type Rest = typeof(setmetatable({} :: Fields, Rest))

local SLIDE = 0.45 -- seconds: the slide of a blow and the end of its speed
local TAIL = 0.12 -- seconds: how long the puffs of a run leave the same place of the scarf

function Rest.new(kit: Kit.Kit, place: (string) -> Vector3, root: BasePart): Rest
	local scarf, breeze = Scarf.new(kit, place), Breeze.new(kit)
	local function hips(): Vector3
		return place("Chest") - Vector3.yAxis * 2.2
	end
	return setmetatable({
		kit = kit,
		place = place,
		root = root,
		scarf = scarf,
		breeze = breeze,
		slash = Slash.new(kit),
		hit = Hit.new(kit),
		tail = hips,
		tailAge = math.huge,
		begun = function(fist: string)
			breeze:Strike(place(if fist == "RightFist" then "RightShoulder" else "LeftShoulder"), hips(), if fist == "RightFist" then 1 else -1)
		end,
		hips = hips,
	} :: Fields, Rest)
end

function Rest.Strike(self: Rest, index: number, age: number)
	self.slash:Start(index, age)
	self.breeze:Hold(SLIDE)
end

function Rest.Impact(self: Rest, at: Vector3, index: number)
	local way = (at - self.root.Position) * Vector3.new(1, 0, 1)
	self.hit:Land(at, index, if way.Magnitude > 0.5 then way.Unit else self.root.CFrame.LookVector)
end

-- seen: 1, then down to 0 when the avatar comes back.
function Rest.Step(self: Rest, dt: number, seen: number, eye: Vector3, right: Vector3)
	self.scarf:Step(dt, seen, 1, eye, right)
	self.tailAge += dt
	if self.tailAge > TAIL then
		self.tailAge = 0
		local random = self.kit.random
		self.tail = self.scarf:Pick(if random:NextNumber() < 0.5 then 1 else -1, random:NextNumber() < 0.7)
	end
	self.breeze:Step(dt, seen, self.root.AssemblyLinearVelocity, self.hips, self.tail, eye, right)
	self.slash:Step(dt, self.place, self.root.Position, eye, self.begun)
	self.hit:Step(dt)
end

-- A place of the smoke, for the curls that leave it.
function Rest.Pick(self: Rest, side: number): () -> Vector3
	return self.scarf:Pick(side, false)
end

-- The eye went too far.
function Rest.Clear(self: Rest)
	self.scarf:Clear()
	self.breeze:Clear()
	self.slash:Clear()
	self.hit:Clear()
end

return Rest
