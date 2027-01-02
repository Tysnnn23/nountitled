--!strict
-- The transformation gauge: a strip of ink with a seal that carries the key, filled from deep red to gold. On touch
-- screens it moves to the top and a round button with a fist appears above the jump button; once transformed, a second
-- one, to hit, beside it. Once transformed too, each special attack has a small chip next to the gauge, which says when it
-- is ready, and a round button on touch screens. Only UI objects, no image.
-- Sizes are in pixels of a 720p window; UIScale adapts them. The screen insets keep it clear of notches and top bar.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local GaugeMath = require(Shared.GaugeMath)
local Chips = require(script.Parent.Chips)
local Input = require(script.Parent.Input)
local Kit = require(script.Parent.HudKit)
local Special = require(script.Parent.Special)

local Hud = {}
Hud.__index = Hud

type Mode = "Filling" | "Ready" | "Transforming" | "Transformed"
-- hit: start of the last one; left: seconds before each special attack is ready, by id; attack: start of the one that
-- runs; pad: name of its button on a gamepad.
type Look = { mode: Mode, gauge: number, t: number, key: string, hit: number?, left: { [string]: number }?, attack: number?, pad: string? }
type Parts = {
	gui: ScreenGui,
	panel: Frame,
	scale: UIScale,
	label: TextLabel,
	value: TextLabel,
	ghost: Frame,
	fill: Frame,
	edge: Frame,
	shine: UIGradient,
	halo: UIStroke,
	seal: Frame,
	sealGlow: UIStroke,
	key: TextLabel,
	sealFist: Frame,
	button: TextButton,
	buttonScale: UIScale,
	buttonLevel: UIGradient,
	buttonHalo: UIStroke,
	strike: TextButton,
	strikeScale: UIScale,
	strikeHalo: UIStroke,
	chips: Chips.Chips,
	toast: Frame,
	toastText: TextLabel,
	toastBits: { { item: any, property: string, rest: number } },
}
type Fields = {
	parts: Parts,
	fill: number, -- shown shares, 0..1
	ghost: number,
	clock: number,
	level: number,
	toastAge: number,
	toastTime: number,
	layout: string,
	isTouch: boolean,
	strikeSize: number,
	strikeShown: number, -- 0..1
	strikeAge: number, -- seconds since the button was pressed, or since the last hit
	hit: number?,
}
export type Hud = typeof(setmetatable({} :: Fields, Hud))

local WIDTH, HEIGHT = 440, 58
local BAR_X, BAR_Y, BAR_WIDTH, BAR_HEIGHT = 64, 29, 366, 16
local HOTBAR = 86 -- pixels kept free at the bottom for the inventory bar
local TOAST_TIME = 2.8
local HINT_TIME, HINT_DELAY = 5, 0.8 -- how to hit: shown that long, that long after the shockwave
local PULSE = 0.8 -- per second: slow, never a flash

-- Text --------------------------------------------------------------------------------------------------------------------

function Hud.numberText(gauge: number): string
	return ("%d / %d"):format(math.floor(GaugeMath.clamp(gauge) + 1e-3), Config.Gauge.Max)
end

function Hud.timeText(gauge: number): string -- minutes and seconds left
	local left = math.ceil(GaugeMath.secondsLeft(gauge) - 1e-3)
	return ("%d:%02d"):format(left // 60, left % 60)
end

function Hud.labelText(look: Look): string
	if look.mode == "Transforming" then
		return "TRANSFORMATION EN COURS"
	elseif look.mode == "Transformed" then
		return "TRANSFORMÉ   " .. Hud.timeText(look.gauge)
	elseif look.mode == "Ready" then
		return if look.key == "" then "PRÊT À SE TRANSFORMER" else ("PRÊT   APPUIE SUR %s"):format(look.key)
	end
	return "TRANSFORMATION"
end

-- Building ------------------------------------------------------------------------------------------------------------------

local function buildSeal(panel: Frame): (Frame, UIStroke, TextLabel, Frame)
	local seal = Kit.make("Frame", panel, {
		Name = "Seal",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(31, 31),
		Size = UDim2.fromOffset(37, 37),
		Rotation = 45,
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 4,
	})
	Kit.round(seal, UDim.new(0, 6))
	Kit.make("UIGradient", seal, { Color = Kit.colors(0, Kit.RED, 1, Kit.DEEP), Rotation = 45 })
	local glow = Kit.stroke(seal, Kit.GOLD, 2.5, 0)
	local inner = Kit.make("Frame", seal, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -9, 1, -9),
		BackgroundTransparency = 1,
		ZIndex = 4,
	})
	Kit.round(inner, UDim.new(0, 3))
	Kit.stroke(inner, Kit.PALE, 1, 0.65)
	local key = Kit.text(panel, "Key", 22, Kit.PALE, Enum.TextXAlignment.Center)
	key.AnchorPoint = Vector2.new(0.5, 0.5)
	key.Position = UDim2.fromOffset(31, 30)
	key.Size = UDim2.fromOffset(40, 30)
	key.ZIndex = 6
	local holder = Kit.make("Frame", panel, {
		Name = "SealFist",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(31, 31),
		Size = UDim2.fromOffset(26, 26),
		BackgroundTransparency = 1,
		ZIndex = 6,
	})
	Kit.fist(holder, 24, Kit.PALE)
	return seal, glow, key, holder
end

local function buildBar(panel: Frame): (Frame, Frame, Frame, UIGradient, UIStroke)
	local track = Kit.make("Frame", panel, {
		Name = "Track",
		Position = UDim2.fromOffset(BAR_X, BAR_Y),
		Size = UDim2.fromOffset(BAR_WIDTH, BAR_HEIGHT),
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 2,
	})
	Kit.round(track, UDim.new(0, 4))
	Kit.make("UIGradient", track, { Color = Kit.colors(0, Kit.INK, 1, Kit.INK_SOFT), Rotation = 90 })
	local rim = Kit.stroke(track, Color3.new(1, 1, 1), 2, 0)
	Kit.make("UIGradient", rim, { Color = Kit.colors(0, Kit.GOLD, 0.35, Kit.BRONZE, 0.7, Kit.GOLD, 1, Kit.BRONZE) })
	local haloBox = Kit.make("Frame", track, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, 8, 1, 8),
		BackgroundTransparency = 1,
	})
	Kit.round(haloBox, UDim.new(0, 7))
	local halo = Kit.stroke(haloBox, Kit.GOLD, 3, 1)

	local ghost = Kit.make("Frame", track, {
		Name = "Ghost",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Kit.PALE,
		BackgroundTransparency = 0.45,
		ZIndex = 2,
	})
	Kit.round(ghost, UDim.new(0, 4))
	local fill = Kit.make("Frame", track, { -- a window on a paint as long as the bar: the colors stay in place
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		ZIndex = 3,
	})
	local paint = Kit.make("Frame", fill, {
		Name = "Paint",
		Size = UDim2.fromOffset(BAR_WIDTH, BAR_HEIGHT),
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 3,
	})
	Kit.round(paint, UDim.new(0, 4))
	Kit.make("UIGradient", paint, { Color = Kit.colors(0, Kit.DEEP, 0.35, Kit.RED, 0.75, Kit.FLAME, 1, Kit.GOLD) })
	local gloss = Kit.make("Frame", paint, {
		Name = "Gloss",
		Position = UDim2.fromOffset(3, 2),
		Size = UDim2.new(1, -6, 0, 4),
		BackgroundColor3 = Kit.PALE,
		BackgroundTransparency = 0.72,
		ZIndex = 4,
	})
	Kit.round(gloss, UDim.new(1, 0))
	local sweep = Kit.make("Frame", paint, {
		Name = "Sweep",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Kit.PALE,
		ZIndex = 4,
	})
	Kit.round(sweep, UDim.new(0, 4))
	local shine = Kit.make("UIGradient", sweep, {
		Transparency = Kit.clear(0, 1, 0.42, 1, 0.5, 0.45, 0.58, 1, 1, 1),
		Rotation = 20,
		Offset = Vector2.new(-1, 0),
	})
	local edge = Kit.make("Frame", track, {
		Name = "Edge",
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.new(0, 3, 1, 0),
		BackgroundColor3 = Kit.PALE,
		ZIndex = 4,
	})
	for i = 1, 3 do -- quarters
		Kit.make("Frame", track, {
			Name = "Mark",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(i / 4, 0),
			Size = UDim2.new(0, 2, 1, 0),
			BackgroundColor3 = Kit.INK,
			BackgroundTransparency = 0.35,
			ZIndex = 5,
		})
	end
	return ghost, fill, edge, shine, halo
end

local function buildPanel(gui: ScreenGui): (Frame, UIScale)
	local panel = Kit.make("Frame", gui, { Name = "Gauge", Size = UDim2.fromOffset(WIDTH, HEIGHT), BackgroundTransparency = 1 })
	local scale = Kit.make("UIScale", panel, {})
	local wash = Kit.make("Frame", panel, { -- ink wash, so that the text reads on sand, sea and sky
		Name = "Wash",
		Position = UDim2.fromOffset(20, 3),
		Size = UDim2.new(1, 0, 1, -6),
		BackgroundColor3 = Kit.INK,
		ZIndex = 0,
	})
	Kit.round(wash, UDim.new(0, 8))
	Kit.make("UIGradient", wash, { Transparency = Kit.clear(0, 0.2, 0.55, 0.35, 0.86, 0.6, 1, 1) })
	local rule = Kit.make("Frame", panel, {
		Name = "Rule",
		Position = UDim2.fromOffset(BAR_X, BAR_Y + BAR_HEIGHT + 6),
		Size = UDim2.fromOffset(BAR_WIDTH, 1),
		BackgroundColor3 = Kit.GOLD,
		ZIndex = 2,
	})
	Kit.make("UIGradient", rule, { Transparency = Kit.clear(0, 0.1, 0.6, 0.6, 1, 1) })
	local cap = Kit.make("Frame", panel, {
		Name = "Cap",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(BAR_X + BAR_WIDTH, BAR_Y + BAR_HEIGHT / 2),
		Size = UDim2.fromOffset(11, 11),
		Rotation = 45,
		BackgroundColor3 = Kit.GOLD,
		ZIndex = 6,
	})
	Kit.stroke(cap, Kit.INK, 2, 0)
	return panel, scale
end

-- A fist that flies to the right, on the red of a full gauge.
local function buildStrike(gui: ScreenGui): (TextButton, UIScale, UIStroke)
	local button, scale, paint, halo = Kit.button(gui, "StrikeButton")
	paint.Color = Kit.colors(0, Kit.DEEP, 0.5, Kit.RED, 1, Kit.FLAME)
	for i, streak in { { 9, 14 }, { 5, 18 }, { 10, 12 } } do -- left end, length
		local line = Kit.make("Frame", button, {
			Name = "Streak",
			Position = UDim2.fromOffset(streak[1], 14 + i * 8.5),
			Size = UDim2.fromOffset(streak[2], 3),
			BackgroundColor3 = Kit.PALE,
		})
		Kit.round(line, UDim.new(1, 0))
		Kit.make("UIGradient", line, { Transparency = Kit.clear(0, 1, 1, 0) })
	end
	Kit.fist(button, 34, Kit.PALE).Position = UDim2.new(0.5, 8, 0.5, 0)
	return button, scale, halo
end

local function buildToast(panel: Frame): (Frame, TextLabel, { { item: any, property: string, rest: number } })
	local toast = Kit.make("Frame", panel, {
		Name = "Notice",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0, -12),
		Size = UDim2.fromOffset(0, 34),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = Kit.INK,
		BackgroundTransparency = 0.12,
		Visible = false,
		ZIndex = 8,
	})
	Kit.round(toast, UDim.new(0, 6))
	local rim = Kit.stroke(toast, Kit.BRONZE, 1.5, 0)
	Kit.make("UIPadding", toast, { PaddingLeft = UDim.new(0, 18), PaddingRight = UDim.new(0, 18) })
	local label = Kit.text(toast, "Text", 19, Kit.PALE, Enum.TextXAlignment.Center)
	label.Size = UDim2.new(0, 0, 1, 0)
	label.AutomaticSize = Enum.AutomaticSize.X
	label.ZIndex = 9
	local line = label:FindFirstChildOfClass("UIStroke") :: UIStroke
	return toast, label, {
		{ item = toast, property = "BackgroundTransparency", rest = 0.12 },
		{ item = rim, property = "Transparency", rest = 0 },
		{ item = label, property = "TextTransparency", rest = 0 },
		{ item = line, property = "Transparency", rest = 0.25 },
	}
end

-- onPress: the transformation is asked for; onStrike: a finger is on the button that hits, until this input ends;
-- onAttack: the button of a special attack.
function Hud.new(parent: Instance, onPress: () -> boolean, onStrike: ((InputObject) -> boolean)?, onAttack: ((string) -> boolean)?): Hud
	local gui = Kit.make("ScreenGui", nil, {
		Name = "TransformationHud",
		ResetOnSpawn = false,
		DisplayOrder = 5,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets, -- the same frame as the jump button and the thumbstick
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	local panel, scale = buildPanel(gui)
	local ghost, fill, edge, shine, halo = buildBar(panel)
	local seal, sealGlow, key, sealFist = buildSeal(panel)
	local label = Kit.text(panel, "Label", 18, Kit.PALE, Enum.TextXAlignment.Left)
	label.Position, label.Size, label.ZIndex = UDim2.fromOffset(BAR_X + 4, 3), UDim2.fromOffset(250, 22), 5
	local value = Kit.text(panel, "Value", 19, Kit.GOLD, Enum.TextXAlignment.Right)
	value.Position, value.Size, value.ZIndex = UDim2.fromOffset(BAR_X + BAR_WIDTH - 126, 3), UDim2.fromOffset(116, 22), 5
	local toast, toastText, toastBits = buildToast(panel)
	local button, buttonScale, buttonLevel, buttonHalo = Kit.button(gui, "TransformButton")
	Kit.fist(button, 34, Kit.PALE)
	button.Activated:Connect(function()
		onPress()
	end)
	local strike, strikeScale, strikeHalo = buildStrike(gui)
	local self: Hud = setmetatable({
		parts = {
			gui = gui, panel = panel, scale = scale, label = label, value = value, ghost = ghost, fill = fill,
			edge = edge, shine = shine, halo = halo, seal = seal, sealGlow = sealGlow, key = key, sealFist = sealFist,
			button = button, buttonScale = buttonScale, buttonLevel = buttonLevel, buttonHalo = buttonHalo,
			strike = strike, strikeScale = strikeScale, strikeHalo = strikeHalo,
			chips = Chips.new(gui, panel, onAttack),
			toast = toast, toastText = toastText, toastBits = toastBits,
		},
		fill = 0,
		ghost = 0,
		clock = 0,
		level = -1,
		toastAge = math.huge,
		toastTime = TOAST_TIME,
		layout = "",
		isTouch = false,
		strikeSize = 1,
		strikeShown = 0,
		strikeAge = math.huge,
		hit = nil :: number?,
	} :: Fields, Hud)
	strike.InputBegan:Connect(function(input: InputObject)
		if Kit.isPress(input) then
			self.strikeAge = 0
			if onStrike then
				onStrike(input)
			end
		end
	end)
	gui.Parent = parent
	return self
end

-- Layout --------------------------------------------------------------------------------------------------------------------

-- Same rule as the default touch controls: a small screen has a 70 pixel jump button, a large one 120.
function Hud.Layout(self: Hud, screen: Vector2, isTouch: boolean)
	local name = ("%d %d %s"):format(screen.X, screen.Y, tostring(isTouch))
	if name == self.layout or screen.X < 1 or screen.Y < 1 then
		return
	end
	self.layout, self.isTouch = name, isTouch
	local parts = self.parts
	local isSmall = math.min(screen.X, screen.Y) <= 500
	local fit = math.min(screen.X / 1280, screen.Y / 720)
	parts.button.Visible = isTouch
	if isTouch then
		parts.panel.AnchorPoint = Vector2.new(0.5, 0)
		parts.panel.Position = UDim2.new(0.5, 0, 0, 4)
		parts.scale.Scale = math.min(math.clamp(fit * 1.3, 0.8, 1.1), (screen.X - 24) / WIDTH)
		local jump = if isSmall then 70 else 120
		local centre = Vector2.new(-(jump * 1.5 - 10) + jump / 2, if isSmall then -90 + jump / 2 else -210 + jump / 2)
		local size = if isSmall then 58 else 76
		parts.buttonScale.Scale = size / 66
		parts.button.Position = UDim2.new(1, centre.X, 1, centre.Y - jump / 2 - size / 2 - 20)
		local beside = if isSmall then Vector2.new(-62, -50) else Vector2.new(-122, -20) -- clear of both, and of the inventory bar
		self.strikeSize = (if isSmall then 66 else 96) / 66
		parts.strike.Position = UDim2.new(1, centre.X + beside.X, 1, centre.Y + beside.Y)
		local away = if isSmall then Vector2.new(-46, -60) else Vector2.new(-66, -84) -- up and to the left: the same thumb, a little further
		parts.chips:PlaceButtons(centre + beside + away, if isSmall then 58 else 80)
		local row = parts.chips:Place(screen.X / parts.scale.Scale, Vector2.new(WIDTH, HEIGHT), true)
		parts.toast.AnchorPoint = Vector2.new(0.5, 0)
		parts.toast.Position = UDim2.new(0.5, 0, 1, 10 + row)
	else
		parts.panel.AnchorPoint = Vector2.new(0.5, 1)
		parts.panel.Position = UDim2.new(0.5, 0, 1, -HOTBAR)
		parts.scale.Scale = math.min(math.clamp(fit, 0.75, 1.3), (screen.X - 24) / WIDTH)
		local row = parts.chips:Place(screen.X / parts.scale.Scale, Vector2.new(WIDTH, HEIGHT), false)
		parts.toast.AnchorPoint = Vector2.new(0.5, 1)
		parts.toast.Position = UDim2.new(0.5, 0, 0, -12 - row)
	end
end

-- Every frame ------------------------------------------------------------------------------------------------------------------

local function approach(from: number, to: number, speed: number, dt: number): number
	local value = from + (to - from) * (1 - math.exp(-speed * dt))
	return if math.abs(to - value) < 5e-4 then to else value
end

-- Color of the round button: full up to the level, ink above it.
local function levelColors(level: number): ColorSequence
	if level <= 0.01 then
		return Kit.colors(0, Kit.INK, 1, Kit.INK_SOFT)
	elseif level >= 0.99 then
		return Kit.colors(0, Kit.DEEP, 0.5, Kit.RED, 1, Kit.FLAME)
	end
	return Kit.colors(0, Kit.DEEP, level * 0.98, Kit.RED, level, Kit.INK, 1, Kit.INK_SOFT)
end

local function stepToast(self: Hud, dt: number)
	local parts = self.parts
	self.toastAge += dt
	local age = self.toastAge
	if age > self.toastTime then
		parts.toast.Visible = false
		return
	end
	local solid = math.clamp(age / 0.15, 0, 1) * math.clamp((self.toastTime - age) / 0.45, 0, 1)
	for _, bit in parts.toastBits do
		bit.item[bit.property] = 1 - (1 - bit.rest) * solid
	end
	parts.toast.Visible = true
end

-- The button that hits: there on touch screens as long as he is transformed; it gives way at each hit.
local function stepStrike(self: Hud, dt: number, look: Look)
	local parts = self.parts
	self.strikeAge = if look.hit ~= self.hit then 0 else self.strikeAge + dt
	self.hit = look.hit
	self.strikeShown = if self.isTouch and look.mode == "Transformed" then approach(self.strikeShown, 1, 12, dt) else 0
	parts.strike.Visible = self.strikeShown > 0
	local press = math.clamp(1 - self.strikeAge / 0.25, 0, 1)
	parts.strikeScale.Scale = self.strikeSize * (0.6 + 0.4 * self.strikeShown) * (1 - 0.12 * press)
	parts.strikeHalo.Transparency = 1 - 0.75 * press
end

-- The attack was asked for while it is not ready.
function Hud.TooSoon(self: Hud, id: string, left: number)
	self.parts.chips:Refuse(id)
	self:Notice(("%s : prêt dans %s"):format(Special.rules[id].Name, Chips.secondsText(left)), 1.4)
end

function Hud.Update(self: Hud, dt: number, look: Look)
	local parts = self.parts
	self.clock += dt
	local goal = GaugeMath.share(look.gauge)
	self.fill = approach(self.fill, goal, 7, dt)
	self.ghost = if goal > self.ghost then goal else approach(self.ghost, goal, 2.5, dt) -- leads a gain, trails a loss
	parts.fill.Size = UDim2.fromScale(self.fill, 1)
	parts.ghost.Size = UDim2.fromScale(math.max(self.ghost, self.fill), 1)
	parts.edge.Position = UDim2.fromScale(self.fill, 0)
	parts.edge.Visible = self.fill > 0.01 and self.fill < 0.995

	Kit.write(parts.label, Hud.labelText(look))
	Kit.write(parts.value, Hud.numberText(look.gauge))
	local isShort = #look.key > 0 and #look.key <= 2 -- fits in the seal; a longer name is in the label
	Kit.write(parts.key, if isShort then look.key else "")
	parts.sealFist.Visible = not isShort

	local wave = 0.5 - 0.5 * math.cos(self.clock * 2 * math.pi * PULSE)
	local isLow = look.mode == "Transformed" and GaugeMath.secondsLeft(look.gauge) <= 30
	local isLit = look.mode == "Ready" or look.mode == "Transforming"
	parts.label.TextColor3 = if isLow then Kit.PALE:Lerp(Kit.FLAME, wave) elseif isLit then Kit.PALE:Lerp(Kit.GOLD, wave) else Kit.PALE
	parts.halo.Color = if isLow then Kit.FLAME else Kit.GOLD
	parts.halo.Transparency = if isLit or isLow then 0.85 - 0.5 * wave else 1
	parts.sealGlow.Color = if isLit then Kit.GOLD:Lerp(Kit.PALE, wave) else Kit.GOLD
	parts.shine.Offset = Vector2.new(if isLit then (self.clock * 0.55) % 2 - 1 else -1, 0)
	parts.buttonHalo.Transparency = if look.mode == "Ready" then 0.8 - 0.55 * wave else 1

	local level = math.floor(self.fill * 100 + 0.5) / 100
	if level ~= self.level then
		self.level = level
		parts.buttonLevel.Color = levelColors(level)
	end
	stepStrike(self, dt, look)
	parts.chips:Update(dt, look.mode == "Transformed", look.left, look.attack, look.pad or "")
	stepToast(self, dt)
end

-- A short message above the bar; a new one takes the place of the old one.
function Hud.Notice(self: Hud, message: string, seconds: number?)
	local parts = self.parts
	parts.toastText.Text = message
	self.toastAge = if self.toastAge < self.toastTime - 0.5 then 0.15 else 0
	self.toastTime = seconds or TOAST_TIME
end

function Hud.Destroy(self: Hud)
	self.parts.gui:Destroy()
end

-- Start ------------------------------------------------------------------------------------------------------------------------

local names = Config.Attributes
local KEY_NAMES = { -- the others are shown under their own name
	[Enum.KeyCode.DPadUp] = "CROIX HAUT",
	[Enum.KeyCode.DPadDown] = "CROIX BAS",
	[Enum.KeyCode.DPadLeft] = "CROIX GAUCHE",
	[Enum.KeyCode.DPadRight] = "CROIX DROITE",
	[Enum.KeyCode.ButtonL3] = "L3",
	[Enum.KeyCode.ButtonR3] = "R3",
	[Enum.KeyCode.ButtonL1] = "L1",
	[Enum.KeyCode.ButtonR1] = "R1",
	[Enum.KeyCode.ButtonL2] = "L2",
	[Enum.KeyCode.ButtonR2] = "R2",
	[Enum.KeyCode.ButtonX] = "X",
	[Enum.KeyCode.ButtonY] = "Y",
	[Enum.KeyCode.ButtonB] = "B",
}

function Hud.hintText(input: Enum.PreferredInput): string
	if input == Enum.PreferredInput.Touch then
		return "Touche l'écran : frapper"
	elseif input == Enum.PreferredInput.Gamepad then
		return ("%s : frapper"):format(KEY_NAMES[Config.Keys.GamepadStrike] or Config.Keys.GamepadStrike.Name)
	end
	return "Clic gauche : frapper"
end

local function keyOf(key: Enum.KeyCode): string
	return KEY_NAMES[key] or key.Name
end

local function lookOf(player: Player, key: string, pad: string): Look
	local gauge, state, start = player:GetAttribute(names.Gauge), player:GetAttribute(names.State), player:GetAttribute(names.Start)
	local amount = if typeof(gauge) == "number" then gauge else Config.Gauge.StartValue
	local mode: Mode = "Filling"
	if state == "Transforming" or state == "Transformed" then
		mode = state
	elseif GaugeMath.canTransform(amount) then
		mode = "Ready"
	end
	local t = if typeof(start) == "number" then Workspace:GetServerTimeNow() - start else 0
	local _, hit = Input.hit()
	local attack, attackStart = Input.attacking()
	local left = {}
	for _, id in Special.ids do
		left[id] = Input.cooldown(id)
	end
	return { mode = mode, gauge = amount, t = t, key = key, hit = hit, left = left, attack = if attack then attackStart else nil, pad = pad }
end

function Hud.start()
	local player = Players.LocalPlayer
	local hud = Hud.new(player:WaitForChild("PlayerGui"), Input.request, Input.press, Input.attack)
	local isHinted = false
	Input.notify = function(message: string)
		hud:Notice(message)
	end
	Input.tooSoon = function(id: string, left: number)
		hud:TooSoon(id, left)
	end
	local function keyName(input: Enum.PreferredInput): string
		if input == Enum.PreferredInput.Touch then
			return ""
		end
		local key = if input == Enum.PreferredInput.Gamepad then Config.Keys.GamepadTransform else Config.Keys.Transform
		return keyOf(key)
	end
	RunService.PreRender:Connect(function(dt)
		local input = UserInputService.PreferredInput
		hud:Layout(hud.parts.gui.AbsoluteSize, UserInputService.TouchEnabled and input == Enum.PreferredInput.Touch)
		local look = lookOf(player, keyName(input), if input == Enum.PreferredInput.Gamepad then keyOf(Config.Keys.GamepadAttack) else "")
		if not isHinted and look.mode == "Transformed" and look.t > Config.Transformation.Duration + HINT_DELAY then
			isHinted = true -- once: the first time he is transformed
			hud:Notice(Hud.hintText(input), HINT_TIME)
		end
		hud:Update(dt, look)
	end)
	local remote = Shared:WaitForChild("Remotes"):WaitForChild(Config.Remotes.Notice)
	if remote:IsA("RemoteEvent") then
		remote.OnClientEvent:Connect(function(message: unknown)
			if typeof(message) == "string" and message ~= "" then
				hud:Notice(message)
			end
		end)
	end
end

return Hud
