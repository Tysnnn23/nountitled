--!strict
-- What exists only during the nine seconds: pushes of pressure, red edge of the limbs, release and shockwave, stones and cracks, and
-- the dark energy of Coating. It is thrown away when the last crack is closed: the permanent smoke of a transformed player costs a third of it.
local GuiService = game:GetService("GuiService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local Rig = require(Shared.Rig)
local Timeline = require(Shared.Timeline)
local Coating = require(script.Parent.Coating)
local Debris = require(script.Parent.Debris)
local Ground = require(script.Parent.Ground)
local Kit = require(script.Parent.Kit)
local Licks = require(script.Parent.Licks)
local Meshes = require(script.Parent.Meshes)
local Styles = require(script.Parent.Styles)
local Wave = require(script.Parent.Wave)

local Show = {}
Show.__index = Show

-- A shape that grows once: a band on the ground or the edge of the bubble of air. age < 0: it waits.
type Blow = { shape: Meshes.Shape, age: number, life: number, from: number, to: number, clear: number }
export type Body = { Place: (string) -> Vector3, Right: () -> Vector3, Dust: (number) -> () } -- where the body is, its right, a ring of dust at its feet
type Fields = {
	kit: Kit.Kit,
	ground: Ground.Ground,
	body: Body,
	wind: Licks.Licks,
	windWait: number,
	swell: number, -- growth already answered by a push
	bands: { Blow },
	bubble: { Blow }, -- one, or none
	coating: Coating.Coating,
	outline: BasePart?, -- the contour of the limbs, part of the model
	outlineColor: Color3,
	outlineMaterial: Enum.Material,
	chest: Attachment,
	flash: Kit.Source,
	glow: Kit.Source,
	light: PointLight,
	wave: Wave.Wave,
	debris: Debris.Debris,
	tremble: number, -- 0 to 1, just after a push or a landing
	hasWave: boolean,
}
export type Show = typeof(setmetatable({} :: Fields, Show))

local Effects = Config.Effects
local SWAP, SHOCK, END = Timeline.SWAP, Timeline.SHOCK, Timeline.DURATION
local UP = Vector3.yAxis
local PUSH = 0.17 -- growth of the whole body (3 in total) between two pushes
local CRACKS_CLOSE = 0.45 -- share of Linger after which the cracks start to fade
local smooth = Timeline.smooth
local OUTLINE = "Ink_Limbs"

-- Making -----------------------------------------------------------------------------------------------------------------

local function makeBlows(kit: Kit.Kit, name: string, count: number, color: Color3): { Blow }
	local list: { Blow } = {}
	for i = 1, count do
		local shape = kit:Shape(name, false)
		if shape then
			shape.part.Color = color
			list[i] = { shape = shape, age = 1, life = 0, from = 0, to = 0, clear = 1 }
		end
	end
	return list
end

function Show.new(kit: Kit.Kit, ground: Ground.Ground, body: Body): Show
	local chest = kit:Spot()
	local light = Instance.new("PointLight")
	light.Shadows, light.Enabled = false, false
	light.Color = Kit.colors.Wind
	light.Range = 30
	light.Parent = chest
	return setmetatable({
		kit = kit,
		ground = ground,
		body = body,
		wind = Licks.new(kit, kit:Pick(3, 6, 10), Kit.colors.Wind),
		windWait = 0,
		swell = 0,
		bands = makeBlows(kit, "Pulse", kit:Pick(1, 2, 3), Kit.colors.Wind),
		bubble = makeBlows(kit, "Lens", if Effects.Distortion then 1 else 0, Color3.new(1, 1, 1)),
		coating = Coating.new(kit, body),
		outline = nil,
		outlineColor = Color3.new(),
		outlineMaterial = Enum.Material.SmoothPlastic,
		chest = chest,
		flash = kit:Source(chest, "Flash"),
		glow = kit:Source(chest, "Glow"),
		light = light,
		wave = Wave.new(kit, ground),
		debris = Debris.new(kit, ground),
		tremble = 0,
		hasWave = false,
	} :: Fields, Show)
end

function Show.SetRig(self: Show, rig: Rig.Rig)
	local part = rig.model:FindFirstChild(OUTLINE, true)
	if part and part:IsA("BasePart") then
		self.outline, self.outlineColor, self.outlineMaterial = part, part.Color, part.Material
	end
end

-- Pushes of pressure -------------------------------------------------------------------------------------------------------

local function blow(list: { Blow }, from: number, to: number, life: number, clear: number, wait: number)
	for _, one in list do
		if one.age >= one.life then
			one.age, one.life, one.from, one.to, one.clear = -wait, life, from, to, clear
			return
		end
	end
end

-- A band of pressure that runs over the ground.
function Show.Band(self: Show, from: number, to: number, life: number, wait: number?)
	blow(self.bands, from, to, life, 0.7, wait or 0)
end

local function stepBlows(list: { Blow }, dt: number, hush: number, place: (number) -> (CFrame?, Vector3))
	for _, one in list do
		if one.age >= one.life then
			continue
		end
		one.age += dt
		local x = one.age / one.life
		if x < 0 then
			continue
		end
		local radius = one.from + (one.to - one.from) * (1 - (1 - x) ^ 2)
		local at, size = place(radius)
		one.shape.part.Transparency = if at and x < 1 then 1 - (1 - one.clear) * (1 - x) * hush else 1
		if at then
			Meshes.place(one.shape, at, size)
		end
	end
end

local function push(self: Show, t: number, scale: number)
	local kit, body, random = self.kit, self.body, self.kit.random
	self.tremble = math.max(self.tremble, 0.55 + 0.35 * Timeline.energy(t))
	for i = 1, kit:Pick(2, 4, 6) do
		local side = if i % 2 == 0 then 1 else -1
		local prefix = if side > 0 then "Right" else "Left"
		local name = prefix .. (if i <= 2 then "Shoulder" elseif i <= 4 then "Elbow" else "Fist")
		self.wind:Throw(Licks.Gust, function()
			return body.Place(name)
		end, side, scale * random:NextNumber(0.9, 1.3), 0.9)
	end
	self:Band(2.5, 11, 0.5)
	body.Dust(5)
end

local function stepPushes(self: Show, t: number, scale: number, isFirst: boolean)
	local growth = Timeline.growth(t)
	local swell = growth.chest + growth.arms + growth.legs
	if isFirst then
		self.swell = swell
	elseif swell >= self.swell + PUSH and t >= SWAP and t <= Timeline.STANCE then
		self.swell = swell
		push(self, t, scale)
	end
end

local function stepWind(self: Show, strength: number, scale: number, dt: number)
	self.windWait -= dt
	if strength > 0.05 and self.windWait <= 0 then
		self.windWait = 0.55 / self.kit:Pick(1, 2, 4) / (0.4 + 0.6 * strength)
		self.wind:Throw(Licks.Wind, function()
			return self.body.Place("Ground")
		end, 1, scale, 0.75 * strength)
	end
end

-- The contour of the limbs lights up red, then goes back to its own ink.
local function stepEdge(self: Show, t: number, hush: number)
	local outline = self.outline
	if outline then
		local strength = Effects.RimStrength * smooth(Timeline.COAT_START, Timeline.COAT_START + 0.7, t) * (1 - smooth(SHOCK, END, t)) * (0.86 + 0.14 * math.sin(t * 11)) * hush
		outline.Material = if strength > 0.02 then Enum.Material.Neon else self.outlineMaterial
		outline.Color = self.outlineColor:Lerp(Kit.colors.Crimson, strength)
	end
end

-- 8 s: the release -----------------------------------------------------------------------------------------------------------

local function release(self: Show, scale: number)
	local kit, camera = self.kit, Workspace.CurrentCamera
	local chest = self.body.Place("Chest")
	if camera and not GuiService.ReducedMotionEnabled then
		local away = math.clamp((camera.CFrame.Position - chest).Magnitude, 8, 120)
		local size = 2 * away * math.tan(math.rad(camera.FieldOfView) / 2) * Effects.FlashSize -- the same share of the screen from everywhere
		self.flash.emitter.Size = Styles.seq(0, size * 0.75, 0.35, size, 1, size * 0.9)
		self.glow.emitter.Size = Styles.seq(0, size * 0.8, 0.3, size, 1, size * 1.2)
		kit:Emit(self.glow, 1)
		kit:Emit(self.flash, 1)
	end
	for i = 1, kit:Pick(2, 4, 6) do
		self.wind:Throw(Licks.Ray, function()
			return self.body.Place("Chest")
		end, if i % 2 == 0 then 1 else -1, scale, 1, (i - 1) // 2 + 1)
	end
	self.tremble = 1
	self.debris:Throw()
	blow(self.bubble, 5, 24, 0.26, 0.25, 0)
	self:Band(4, 21, 0.7, 0.2)
end

local function stepShock(self: Show, t: number, scale: number, isFirst: boolean, hush: number, cracks: number, eye: Vector3)
	if t < SHOCK then
		if t > Timeline.STANCE and hush >= 1 then
			self.ground:Prepare(smooth(Timeline.STANCE, SHOCK, t))
		end
		return
	end
	local share = Timeline.shock(t)
	if not self.hasWave and hush >= 1 then
		self.hasWave = true
		self.debris:Crack()
		if isFirst and t > SHOCK + 0.1 then
			self.wave:Skip(share)
		else
			release(self, scale)
		end
	end
	if not self.hasWave then
		return
	end
	local flash = (1 - smooth(SHOCK, SHOCK + 0.4, t)) * hush
	self.light.Enabled = flash > 0.01
	self.light.Brightness = 5 * flash
	if t <= END + 0.2 then
		self.wave:Step(t - SHOCK, hush, eye)
	end
	self.debris:StepCracks(share * Config.Aura.Radius, 1 - (1 - smooth(CRACKS_CLOSE, 1, (t - SHOCK) / Effects.Linger)) * cracks)
end

-- Every frame ------------------------------------------------------------------------------------------------------------------

-- true as long as something is left to show. hush: 1, then down to 0 when the transformation is stopped; cracks: the same, slower.
function Show.Step(self: Show, t: number, dt: number, scale: number, isFirst: boolean, hush: number, cracks: number, eye: Vector3, right: Vector3): boolean
	if t > SHOCK + Effects.Linger + 0.1 then
		return false
	end
	local body = self.body
	local centre = self.ground.centre
	self.kit:Place(body.Place("Ground"))
	self.chest.WorldPosition = body.Place("Chest")
	if isFirst and t < SHOCK then
		self.debris:Scatter()
	end
	self.tremble *= math.exp(-3.2 * dt)
	if hush >= 1 then
		stepPushes(self, t, scale, isFirst)
		stepWind(self, Timeline.wind(t), scale, dt)
	end
	self.coating:Step(t, dt, scale, hush, eye, right)
	stepEdge(self, t, hush)
	stepShock(self, t, scale, isFirst, hush, cracks, eye)
	stepBlows(self.bands, dt, hush, function(radius: number): (CFrame?, Vector3)
		if not centre then
			return nil, Vector3.one
		end
		local at, normal, worst = self.ground:Plane(radius)
		local x = normal:Cross(Vector3.zAxis).Unit
		return if worst > 0.6 then nil else CFrame.fromMatrix(at + UP * 0.12, x, normal, x:Cross(normal)), Vector3.new(radius / 5, 1, radius / 5)
	end)
	stepBlows(self.bubble, dt, hush, function(radius: number): (CFrame?, Vector3)
		local floor = if centre then centre.at else body.Place("Ground")
		local away = (floor - eye) * Vector3.new(1, 0, 1)
		local back = if away.Magnitude > 0.1 then away.Unit else Vector3.zAxis
		return CFrame.lookAt(floor + back * 3 + UP * (radius / 2), floor + back * 4 + UP * (radius / 2)), Vector3.one * (radius / 5) -- an arch behind him, that faces the eye
	end)
	-- they come out of the floor under the cloud of the swap
	local seen = if t > SHOCK + 1.2 then 0 else smooth(SWAP - 0.05, SWAP + 0.2, t) * hush
	self.debris:StepStones(t, dt, seen, self.tremble, Timeline.pressure(t), eye)
	self.wind:Step(dt, eye, right, hush)
	return true
end

-- The eye went too far: what was in the air is forgotten.
function Show.Hide(self: Show)
	self.wind:Clear()
	self.coating:Clear()
	for _, list in { self.bands, self.bubble } do
		for _, one in list do
			one.age = one.life
		end
	end
end

-- The contour gets its ink back: the body can go on without the effects.
function Show.Destroy(self: Show)
	local outline = self.outline
	self.outline = nil
	if outline and outline.Parent then
		outline.Color, outline.Material = self.outlineColor, self.outlineMaterial
	end
	self.kit:Destroy()
end

return Show
