--!strict
-- What exists only once transformed: the scarf of smoke, the air around him, the cuts of his fists, the blows that land and the special attacks.
-- Made at the first frame after the nine seconds; an attack makes its own stock the first time it is used.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local Breeze = require(script.Parent.Breeze)
local Hit = require(script.Parent.Hit)
local Kit = require(script.Parent.Kit)
local KongGun = require(script.Parent.KongGun)
local Scarf = require(script.Parent.Scarf)
local Slash = require(script.Parent.Slash)

local Rest = {}
Rest.__index = Rest

type Fields = { kit: Kit.Kit, body: KongGun.Body, attacks: { [string]: KongGun.KongGun }, place: (string) -> Vector3, root: BasePart, scarf: Scarf.Scarf, breeze: Breeze.Breeze, slash: Slash.Slash, hit: Hit.Hit, tail: () -> Vector3, tailAge: number, begun: (string) -> (), hips: () -> Vector3 }
export type Rest = typeof(setmetatable({} :: Fields, Rest))

local ATTACKS = { KongGun = KongGun } -- what each special attack looks like, by id of Config.Attacks
local SLIDE = 0.45 -- seconds: the slide of a blow and the end of its speed
local TAIL = 0.12 -- seconds: how long the puffs of a run leave the same place of the scarf

function Rest.new(kit: Kit.Kit, body: KongGun.Body): Rest
	local place = body.Place
	local scarf, breeze = Scarf.new(kit, place), Breeze.new(kit)
	local function hips(): Vector3
		return place("Chest") - Vector3.yAxis * 2.2
	end
	return setmetatable({
		kit = kit,
		body = body,
		attacks = {},
		place = place,
		root = body.root,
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

-- A special attack, already `age` seconds old.
function Rest.Attack(self: Rest, id: string, age: number)
	local look, rules = ATTACKS[id], (Config.Attacks :: { [string]: { Length: number } })[id]
	if not look or not rules then
		return
	end
	local attack = self.attacks[id] or look.new(self.kit, self.body)
	self.attacks[id] = attack
	attack:Start(age)
	self.slash:Clear()
	self.breeze:Hold(rules.Length - age, true)
end

-- It was interrupted.
function Rest.StopAttack(self: Rest)
	if self:IsBusy() then
		self.breeze:Hold(0, true)
	end
	for _, attack in self.attacks do
		attack:Stop()
	end
end

function Rest.AttackImpact(self: Rest, id: string, at: Vector3, way: Vector3, isHit: boolean)
	local look = ATTACKS[id]
	if look then
		local attack = self.attacks[id] or look.new(self.kit, self.body)
		self.attacks[id] = attack
		attack:Impact(at, way, isHit)
	end
end

-- An arm is in the middle of a special attack.
function Rest.IsBusy(self: Rest): boolean
	for _, attack in self.attacks do
		if attack:IsBusy() then
			return true
		end
	end
	return false
end

-- seen: 1, then down to 0 when the avatar comes back.
function Rest.Step(self: Rest, dt: number, seen: number, eye: Vector3, right: Vector3)
	local arm: { Vector3 }? = nil
	if self:IsBusy() then
		local shoulder, elbow, fist = self.place("RightShoulder"), self.place("RightElbow"), self.place("RightFist")
		arm = { shoulder, shoulder:Lerp(elbow, 0.5), elbow, elbow:Lerp(fist, 0.5), fist }
	end
	self.scarf:Step(dt, seen, 1, eye, right, arm)
	self.tailAge += dt
	if self.tailAge > TAIL then
		self.tailAge = 0
		local random = self.kit.random
		self.tail = self.scarf:Pick(if random:NextNumber() < 0.5 then 1 else -1, random:NextNumber() < 0.7)
	end
	self.breeze:Step(dt, seen, self.root.AssemblyLinearVelocity, self.hips, self.tail, eye, right)
	self.slash:Step(dt, self.place, self.root.Position, eye, self.begun)
	self.hit:Step(dt)
	for _, attack in self.attacks do
		attack:Step(dt, seen, eye, right)
	end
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
	for _, attack in self.attacks do
		attack:Clear()
	end
end

return Rest
