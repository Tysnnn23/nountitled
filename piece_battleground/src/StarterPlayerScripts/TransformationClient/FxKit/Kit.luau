--!strict
-- The stock of one transformed player: every part, emitter and beam is made once, then reused until Destroy.
-- All particles go through Emit, which counts the living ones: the budget of Config.Effects can never be passed.
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)
local Meshes = require(script.Parent.Meshes)
local Styles = require(script.Parent.Styles)
local Textures = require(script.Parent.Textures)

local Kit = {}
Kit.__index = Kit

export type Source = { emitter: ParticleEmitter, life: number, debt: number, share: number }
type Budget = {
	cap: number,
	live: number,
	clock: number,
	ends: { [number]: number }, -- particles that die in each tenth of a second
	thin: number, -- 1 near, 0.5 far, 0 hidden
}
type Fields = {
	folder: Folder,
	hub: Part, -- carries every attachment
	random: Random,
	quality: number,
	budget: Budget, -- the same one for the branches
	isGone: boolean,
}
export type Kit = typeof(setmetatable({} :: Fields, Kit))

local ROOT = "TransformationFx"
local STEP = 0.1

-- Beams take a NumberSequence for their transparency: made once, for 21 levels.
local LEVELS = 20
local fades: { NumberSequence } = {}
for i = 0, LEVELS do
	fades[i + 1] = NumberSequence.new(i / LEVELS)
end

local colors: { [string]: Color3 } = {}
for name, hex in Config.Effects.Colors :: { [string]: string } do
	colors[name] = Color3.fromHex(hex)
end
Kit.colors = colors
local tints: { [string]: ColorSequence } = {}
for name, color in colors do
	tints[name] = ColorSequence.new(color)
end
Kit.tints = tints

local function make(name: string, parent: Instance, quality: number, budget: Budget): Kit
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = parent
	local hub = Instance.new("Part")
	hub.Name = "Hub"
	hub.Anchored, hub.CanCollide, hub.CanTouch, hub.CanQuery, hub.CastShadow = true, false, false, false, false
	hub.Size = Vector3.one
	hub.Transparency = 1
	hub.Parent = folder
	return setmetatable({ folder = folder, hub = hub, random = Random.new(), quality = quality, budget = budget, isGone = false } :: Fields, Kit)
end

function Kit.new(name: string, quality: number): Kit
	local root = Workspace:FindFirstChild(ROOT)
	if not root then
		local made = Instance.new("Folder")
		made.Name = ROOT
		made.Parent = Workspace
		root = made
	end
	local level = math.clamp(math.floor(quality), 1, 3)
	return make(name, root :: Instance, level, { cap = Config.Effects.LiveParticles[level], live = 0, clock = 0, ends = {}, thin = 1 })
end

-- A part of the stock that can be thrown away before the rest; it draws on the same budget.
function Kit.Branch(self: Kit, name: string): Kit
	return make(name, self.folder, self.quality, self.budget)
end

function Kit.Pick(self: Kit, low: number, medium: number, high: number): number
	return if self.quality == 1 then low elseif self.quality == 2 then medium else high
end

function Kit.Place(self: Kit, at: Vector3)
	if (self.hub.Position - at).Magnitude > 20 then
		self.hub.CFrame = CFrame.new(at)
	end
end

function Kit.Spot(self: Kit): Attachment
	local spot = Instance.new("Attachment")
	spot.Parent = self.hub
	return spot
end

function Kit.Source(self: Kit, spot: Attachment, name: string, direction: Enum.NormalId?): Source
	local style: Styles.Style = (Styles :: any)[name]
	local picture = Textures.get(style.Picture)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = name
	emitter.Enabled = false
	emitter.Rate = 0
	emitter.Texture = picture.id
	emitter.EmissionDirection = direction or Enum.NormalId.Top
	local function set(props: Styles.Style)
		for key, value in props do
			if key == "Color" and typeof(value) == "string" then
				emitter.Color = ColorSequence.new(colors[value])
			elseif key ~= "Picture" and key ~= "Plain" and key ~= "Share" then
				(emitter :: any)[key] = value
			end
		end
	end
	set(style)
	if not picture.isOwn then
		set(style.Plain)
	elseif picture.grid > 1 then
		emitter.FlipbookLayout = if picture.grid == 2 then Enum.ParticleFlipbookLayout.Grid2x2 else Enum.ParticleFlipbookLayout.Grid4x4
		emitter.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	end
	emitter.Parent = spot
	return { emitter = emitter, life = emitter.Lifetime.Max, debt = 0, share = style.Share[self.quality] }
end

function Kit.Emit(self: Kit, source: Source, count: number)
	local budget = self.budget
	local n = math.min(math.floor(count), budget.cap - budget.live)
	if n <= 0 or self.isGone or budget.thin == 0 then
		return
	end
	source.emitter:Emit(n)
	budget.live += n
	local slot = math.ceil((budget.clock + source.life) / STEP) + 1
	budget.ends[slot] = (budget.ends[slot] or 0) + n
end

-- A burst written for quality 3; never less than one.
function Kit.Burst(self: Kit, source: Source, count: number)
	self:Emit(source, math.max(1, math.round(count * source.share * self.budget.thin)))
end

-- A steady flow, in particles per second at quality 3.
function Kit.Flow(self: Kit, source: Source, rate: number, dt: number)
	source.debt = math.min(source.debt + rate * source.share * self.budget.thin * dt, 6)
	if source.debt >= 1 then
		local n = math.floor(source.debt)
		source.debt -= n
		self:Emit(source, n)
	end
end

function Kit.Beam(self: Kit, picture: string, color: Color3?): Beam
	local beam = Instance.new("Beam")
	beam.Attachment0, beam.Attachment1 = self:Spot(), self:Spot()
	beam.Texture = Textures.get(picture).id
	beam.TextureMode = Enum.TextureMode.Stretch
	beam.TextureLength, beam.TextureSpeed = 1, 0
	beam.Color = ColorSequence.new(color or colors.Smoke)
	beam.LightEmission, beam.LightInfluence, beam.Brightness = 0.1, 0.15, 1.06
	beam.Segments = 20
	beam.FaceCamera = true
	beam.Transparency = fades[LEVELS + 1]
	beam.Enabled = false
	beam.Parent = self.hub
	return beam
end

function Kit.Fade(_self: Kit, beam: Beam, transparency: number)
	local sequence = fades[math.clamp(math.round(transparency * LEVELS), 0, LEVELS) + 1]
	if beam.Transparency ~= sequence then
		beam.Transparency = sequence
	end
	beam.Enabled = transparency < 0.98
end

function Kit.Shape(self: Kit, name: string, keepPicture: boolean): Meshes.Shape?
	return Meshes.make(name, self.folder, keepPicture)
end

-- Once per frame, by the owner of the budget.
function Kit.Step(self: Kit, dt: number)
	local budget = self.budget
	local from = math.floor(budget.clock / STEP) + 1
	budget.clock += dt
	for slot = from, math.floor(budget.clock / STEP) do
		local n = budget.ends[slot]
		if n then
			budget.live -= n
			budget.ends[slot] = nil
		end
	end
end

-- Too far: everything that is already in the air disappears too.
function Kit.Hide(self: Kit)
	local budget = self.budget
	budget.thin = 0
	for _, item in self.folder:GetDescendants() do
		if item:IsA("ParticleEmitter") then
			item:Clear()
		elseif item:IsA("Beam") or item:IsA("PointLight") then
			item.Enabled = false
		elseif item:IsA("BasePart") or item:IsA("Decal") then
			item.Transparency = 1
		end
	end
	budget.live = 0
	table.clear(budget.ends)
end

function Kit.Destroy(self: Kit)
	if self.isGone then
		return
	end
	self.isGone = true
	local root = self.folder.Parent
	self.folder:Destroy()
	if root and root.Name == ROOT and #root:GetChildren() == 0 then
		root:Destroy()
	end
end

return Kit
