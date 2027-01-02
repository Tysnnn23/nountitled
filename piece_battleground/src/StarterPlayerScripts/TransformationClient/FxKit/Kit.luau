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

export type Source = { emitter: ParticleEmitter, life: number, debt: number }
type Fields = {
	folder: Folder,
	hub: Part, -- carries every attachment
	random: Random,
	quality: number,
	share: number, -- of the particles and of the number of things
	thin: number, -- 1 near, 0.5 far
	clock: number,
	live: number,
	ends: { [number]: number }, -- particles that die in each tenth of a second
	cap: number,
	isGone: boolean,
}
export type Kit = typeof(setmetatable({} :: Fields, Kit))

local ROOT = "TransformationFx"
local STEP = 0.1
local SHARE = { 0.25, 0.5, 1 }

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

function Kit.new(name: string, quality: number): Kit
	local root = Workspace:FindFirstChild(ROOT)
	if not root then
		local made = Instance.new("Folder")
		made.Name = ROOT
		made.Parent = Workspace
		root = made
	end
	local folder = Instance.new("Folder")
	folder.Name = name
	folder.Parent = root
	local hub = Instance.new("Part")
	hub.Name = "Hub"
	hub.Anchored, hub.CanCollide, hub.CanTouch, hub.CanQuery, hub.CastShadow = true, false, false, false, false
	hub.Size = Vector3.one
	hub.Transparency = 1
	hub.Parent = folder
	local level = math.clamp(math.floor(quality), 1, 3)
	local self: Kit = setmetatable({
		folder = folder,
		hub = hub,
		random = Random.new(),
		quality = level,
		share = SHARE[level],
		thin = 1,
		clock = 0,
		live = 0,
		ends = {},
		cap = Config.Effects.LiveParticles[level],
		isGone = false,
	} :: Fields, Kit)
	return self
end

function Kit.Pick(self: Kit, low: number, medium: number, high: number): number
	return if self.quality == 1 then low elseif self.quality == 2 then medium else high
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
			elseif key ~= "Picture" and key ~= "Plain" then
				(emitter :: any)[key] = value
			end
		end
	end
	set(style)
	if not picture.isOwn then
		set(style.Plain)
	elseif picture.isSheet then
		emitter.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
		emitter.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	end
	emitter.Parent = spot
	return { emitter = emitter, life = emitter.Lifetime.Max, debt = 0 }
end

function Kit.Emit(self: Kit, source: Source, count: number)
	local n = math.min(math.floor(count), self.cap - self.live)
	if n <= 0 or self.isGone or self.thin == 0 then
		return
	end
	source.emitter:Emit(n)
	self.live += n
	local slot = math.ceil((self.clock + source.life) / STEP) + 1
	self.ends[slot] = (self.ends[slot] or 0) + n
end

-- A burst written for quality 3; never less than one.
function Kit.Burst(self: Kit, source: Source, count: number)
	self:Emit(source, math.max(1, math.round(count * self.share * self.thin)))
end

-- A steady flow, in particles per second at quality 3.
function Kit.Flow(self: Kit, source: Source, rate: number, dt: number)
	source.debt = math.min(source.debt + rate * self.share * self.thin * dt, 6)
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

function Kit.Step(self: Kit, dt: number)
	local from = math.floor(self.clock / STEP) + 1
	self.clock += dt
	for slot = from, math.floor(self.clock / STEP) do
		local n = self.ends[slot]
		if n then
			self.live -= n
			self.ends[slot] = nil
		end
	end
end

-- Too far: everything that is already in the air disappears too.
function Kit.Hide(self: Kit)
	self.thin = 0
	for _, item in self.folder:GetDescendants() do
		if item:IsA("ParticleEmitter") then
			item:Clear()
		elseif item:IsA("Beam") then
			item.Enabled = false
		elseif item:IsA("BasePart") or item:IsA("Decal") then
			item.Transparency = 1
		elseif item:IsA("Highlight") or item:IsA("PointLight") then
			item.Enabled = false
		end
	end
	self.live = 0
	table.clear(self.ends)
end

function Kit.Destroy(self: Kit)
	if self.isGone then
		return
	end
	self.isGone = true
	local root = self.folder.Parent
	self.folder:Destroy()
	if root and #root:GetChildren() == 0 then
		root:Destroy()
	end
end

return Kit
