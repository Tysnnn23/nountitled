--!strict
-- The transformation gauge: a strip of ink with a seal that carries the key, filled from deep red to gold. On touch
-- screens it moves to the top and a round button with a fist appears above the jump button; once transformed, a second
-- one, to hit, beside it. Only UI objects, no image.
-- Sizes are in pixels of a 720p window; UIScale adapts them. The screen insets keep it clear of notches and top bar.
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(Shared.Config)
local GaugeMath = require(Shared.GaugeMath)
local Input = require(script.Parent.Input)

local Hud = {}
Hud.__index = Hud

type Mode = "Filling" | "Ready" | "Transforming" | "Transformed"
type Look = { mode: Mode, gauge: number, t: number, key: string, hit: number? } -- hit: start of the last one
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

local INK, INK_SOFT = Color3.fromRGB(19, 15, 24), Color3.fromRGB(44, 33, 44)
local GOLD, PALE, BRONZE = Color3.fromRGB(240, 181, 70), Color3.fromRGB(255, 236, 196), Color3.fromRGB(122, 76, 30)
local DEEP, RED, FLAME = Color3.fromRGB(92, 13, 24), Color3.fromRGB(186, 32, 38), Color3.fromRGB(236, 98, 40)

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

local function make(class: string, parent: Instance?, properties: { [string]: any }): any
	local item = Instance.new(class) :: any
	if item:IsA("GuiObject") then
		item.BorderSizePixel = 0
	end
	for name, value in properties do
		item[name] = value
	end
	item.Parent = parent
	return item
end

local function round(parent: Instance, radius: UDim)
	make("UICorner", parent, { CornerRadius = radius })
end

local function stroke(parent: Instance, color: Color3, thickness: number, transparency: number): UIStroke
	return make("UIStroke", parent, {
		Color = color,
		Thickness = thickness,
		Transparency = transparency,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

local function colors(...: any): ColorSequence -- time, color, time, color...
	local flat, keys = { ... }, {}
	for i = 1, #flat, 2 do
		table.insert(keys, ColorSequenceKeypoint.new(flat[i], flat[i + 1]))
	end
	return ColorSequence.new(keys)
end

local function clear(...: number): NumberSequence -- time, transparency...
	local flat, keys = { ... }, {}
	for i = 1, #flat, 2 do
		table.insert(keys, NumberSequenceKeypoint.new(flat[i], flat[i + 1]))
	end
	return NumberSequence.new(keys)
end

local function text(parent: Instance, name: string, size: number, color: Color3, align: Enum.TextXAlignment): TextLabel
	local label = make("TextLabel", parent, {
		Name = name,
		BackgroundTransparency = 1,
		Font = Enum.Font.Oswald,
		TextSize = size,
		TextColor3 = color,
		TextXAlignment = align,
		TextYAlignment = Enum.TextYAlignment.Center,
		Text = "",
	})
	make("UIStroke", label, { Color = INK, Thickness = 1.5, Transparency = 0.25 })
	return label
end

-- A closed fist seen from the front, in a square of `size` pixels.
local function fist(parent: Instance, size: number, color: Color3): Frame
	local u = size / 30
	local box = make("Frame", parent, {
		Name = "Fist",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(size, size),
		BackgroundTransparency = 1,
	})
	local function bone(x: number, y: number, width: number, height: number, radius: number, z: number)
		local part = make("Frame", box, {
			Position = UDim2.fromOffset(x * u, y * u),
			Size = UDim2.fromOffset(width * u, height * u),
			BackgroundColor3 = color,
			ZIndex = z,
		})
		round(part, UDim.new(0, radius * u))
		stroke(part, INK, 1.4 * u, 0)
	end
	bone(4, 15, 22, 12, 4, 1)
	for i = 0, 3 do
		bone(2 + i * 6.6, if i == 0 or i == 3 then 5.5 else 4, 6.2, 13, 2.8, 2)
	end
	bone(8, 15.5, 15, 6.4, 3, 3)
	return box
end

local function buildSeal(panel: Frame): (Frame, UIStroke, TextLabel, Frame)
	local seal = make("Frame", panel, {
		Name = "Seal",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(31, 31),
		Size = UDim2.fromOffset(37, 37),
		Rotation = 45,
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 4,
	})
	round(seal, UDim.new(0, 6))
	make("UIGradient", seal, { Color = colors(0, RED, 1, DEEP), Rotation = 45 })
	local glow = stroke(seal, GOLD, 2.5, 0)
	local inner = make("Frame", seal, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -9, 1, -9),
		BackgroundTransparency = 1,
		ZIndex = 4,
	})
	round(inner, UDim.new(0, 3))
	stroke(inner, PALE, 1, 0.65)
	local key = text(panel, "Key", 22, PALE, Enum.TextXAlignment.Center)
	key.AnchorPoint = Vector2.new(0.5, 0.5)
	key.Position = UDim2.fromOffset(31, 30)
	key.Size = UDim2.fromOffset(40, 30)
	key.ZIndex = 6
	local holder = make("Frame", panel, {
		Name = "SealFist",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(31, 31),
		Size = UDim2.fromOffset(26, 26),
		BackgroundTransparency = 1,
		ZIndex = 6,
	})
	fist(holder, 24, PALE)
	return seal, glow, key, holder
end

local function buildBar(panel: Frame): (Frame, Frame, Frame, UIGradient, UIStroke)
	local track = make("Frame", panel, {
		Name = "Track",
		Position = UDim2.fromOffset(BAR_X, BAR_Y),
		Size = UDim2.fromOffset(BAR_WIDTH, BAR_HEIGHT),
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 2,
	})
	round(track, UDim.new(0, 4))
	make("UIGradient", track, { Color = colors(0, INK, 1, INK_SOFT), Rotation = 90 })
	local rim = stroke(track, Color3.new(1, 1, 1), 2, 0)
	make("UIGradient", rim, { Color = colors(0, GOLD, 0.35, BRONZE, 0.7, GOLD, 1, BRONZE) })
	local haloBox = make("Frame", track, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, 8, 1, 8),
		BackgroundTransparency = 1,
	})
	round(haloBox, UDim.new(0, 7))
	local halo = stroke(haloBox, GOLD, 3, 1)

	local ghost = make("Frame", track, {
		Name = "Ghost",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = PALE,
		BackgroundTransparency = 0.45,
		ZIndex = 2,
	})
	round(ghost, UDim.new(0, 4))
	local fill = make("Frame", track, { -- a window on a paint as long as the bar: the colors stay in place
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		ZIndex = 3,
	})
	local paint = make("Frame", fill, {
		Name = "Paint",
		Size = UDim2.fromOffset(BAR_WIDTH, BAR_HEIGHT),
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 3,
	})
	round(paint, UDim.new(0, 4))
	make("UIGradient", paint, { Color = colors(0, DEEP, 0.35, RED, 0.75, FLAME, 1, GOLD) })
	local gloss = make("Frame", paint, {
		Name = "Gloss",
		Position = UDim2.fromOffset(3, 2),
		Size = UDim2.new(1, -6, 0, 4),
		BackgroundColor3 = PALE,
		BackgroundTransparency = 0.72,
		ZIndex = 4,
	})
	round(gloss, UDim.new(1, 0))
	local sweep = make("Frame", paint, {
		Name = "Sweep",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = PALE,
		ZIndex = 4,
	})
	round(sweep, UDim.new(0, 4))
	local shine = make("UIGradient", sweep, {
		Transparency = clear(0, 1, 0.42, 1, 0.5, 0.45, 0.58, 1, 1, 1),
		Rotation = 20,
		Offset = Vector2.new(-1, 0),
	})
	local edge = make("Frame", track, {
		Name = "Edge",
		AnchorPoint = Vector2.new(1, 0),
		Size = UDim2.new(0, 3, 1, 0),
		BackgroundColor3 = PALE,
		ZIndex = 4,
	})
	for i = 1, 3 do -- quarters
		make("Frame", track, {
			Name = "Mark",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(i / 4, 0),
			Size = UDim2.new(0, 2, 1, 0),
			BackgroundColor3 = INK,
			BackgroundTransparency = 0.35,
			ZIndex = 5,
		})
	end
	return ghost, fill, edge, shine, halo
end

local function buildPanel(gui: ScreenGui): (Frame, UIScale)
	local panel = make("Frame", gui, { Name = "Gauge", Size = UDim2.fromOffset(WIDTH, HEIGHT), BackgroundTransparency = 1 })
	local scale = make("UIScale", panel, {})
	local wash = make("Frame", panel, { -- ink wash, so that the text reads on sand, sea and sky
		Name = "Wash",
		Position = UDim2.fromOffset(20, 3),
		Size = UDim2.new(1, 0, 1, -6),
		BackgroundColor3 = INK,
		ZIndex = 0,
	})
	round(wash, UDim.new(0, 8))
	make("UIGradient", wash, { Transparency = clear(0, 0.2, 0.55, 0.35, 0.86, 0.6, 1, 1) })
	local rule = make("Frame", panel, {
		Name = "Rule",
		Position = UDim2.fromOffset(BAR_X, BAR_Y + BAR_HEIGHT + 6),
		Size = UDim2.fromOffset(BAR_WIDTH, 1),
		BackgroundColor3 = GOLD,
		ZIndex = 2,
	})
	make("UIGradient", rule, { Transparency = clear(0, 0.1, 0.6, 0.6, 1, 1) })
	local cap = make("Frame", panel, {
		Name = "Cap",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(BAR_X + BAR_WIDTH, BAR_Y + BAR_HEIGHT / 2),
		Size = UDim2.fromOffset(11, 11),
		Rotation = 45,
		BackgroundColor3 = GOLD,
		ZIndex = 6,
	})
	stroke(cap, INK, 2, 0)
	return panel, scale
end

local function buildButton(gui: ScreenGui, name: string): (TextButton, UIScale, UIGradient, UIStroke)
	local button = make("TextButton", gui, {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(66, 66),
		BackgroundColor3 = Color3.new(1, 1, 1),
		AutoButtonColor = false,
		Text = "",
		Visible = false,
	})
	round(button, UDim.new(1, 0))
	local scale = make("UIScale", button, {})
	local level = make("UIGradient", button, { Rotation = -90 }) -- fills from the bottom
	stroke(button, GOLD, 2.5, 0)
	local inner = make("Frame", button, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -9, 1, -9),
		BackgroundTransparency = 1,
	})
	round(inner, UDim.new(1, 0))
	stroke(inner, PALE, 1, 0.7)
	local outer = make("Frame", button, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, 10, 1, 10),
		BackgroundTransparency = 1,
	})
	round(outer, UDim.new(1, 0))
	return button, scale, level, stroke(outer, GOLD, 3, 1)
end

-- A fist that flies to the right, on the red of a full gauge.
local function buildStrike(gui: ScreenGui): (TextButton, UIScale, UIStroke)
	local button, scale, paint, halo = buildButton(gui, "StrikeButton")
	paint.Color = colors(0, DEEP, 0.5, RED, 1, FLAME)
	for i, streak in { { 9, 14 }, { 5, 18 }, { 10, 12 } } do -- left end, length
		local line = make("Frame", button, {
			Name = "Streak",
			Position = UDim2.fromOffset(streak[1], 14 + i * 8.5),
			Size = UDim2.fromOffset(streak[2], 3),
			BackgroundColor3 = PALE,
		})
		round(line, UDim.new(1, 0))
		make("UIGradient", line, { Transparency = clear(0, 1, 1, 0) })
	end
	fist(button, 34, PALE).Position = UDim2.new(0.5, 8, 0.5, 0)
	return button, scale, halo
end

local function buildToast(panel: Frame): (Frame, TextLabel, { { item: any, property: string, rest: number } })
	local toast = make("Frame", panel, {
		Name = "Notice",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 0, -12),
		Size = UDim2.fromOffset(0, 34),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = INK,
		BackgroundTransparency = 0.12,
		Visible = false,
		ZIndex = 8,
	})
	round(toast, UDim.new(0, 6))
	local rim = stroke(toast, BRONZE, 1.5, 0)
	make("UIPadding", toast, { PaddingLeft = UDim.new(0, 18), PaddingRight = UDim.new(0, 18) })
	local label = text(toast, "Text", 19, PALE, Enum.TextXAlignment.Center)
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

-- onPress: the transformation is asked for; onStrike: a finger is on the button that hits, until this input ends.
function Hud.new(parent: Instance, onPress: () -> boolean, onStrike: ((InputObject) -> boolean)?): Hud
	local gui = make("ScreenGui", nil, {
		Name = "TransformationHud",
		ResetOnSpawn = false,
		DisplayOrder = 5,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets, -- the same frame as the jump button and the thumbstick
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	})
	local panel, scale = buildPanel(gui)
	local ghost, fill, edge, shine, halo = buildBar(panel)
	local seal, sealGlow, key, sealFist = buildSeal(panel)
	local label = text(panel, "Label", 18, PALE, Enum.TextXAlignment.Left)
	label.Position, label.Size, label.ZIndex = UDim2.fromOffset(BAR_X + 4, 3), UDim2.fromOffset(250, 22), 5
	local value = text(panel, "Value", 19, GOLD, Enum.TextXAlignment.Right)
	value.Position, value.Size, value.ZIndex = UDim2.fromOffset(BAR_X + BAR_WIDTH - 126, 3), UDim2.fromOffset(116, 22), 5
	local toast, toastText, toastBits = buildToast(panel)
	local button, buttonScale, buttonLevel, buttonHalo = buildButton(gui, "TransformButton")
	fist(button, 34, PALE)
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
		local isPress = input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1
		if isPress and input.UserInputState == Enum.UserInputState.Begin then -- not a finger that slides over it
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
		parts.toast.AnchorPoint = Vector2.new(0.5, 0)
		parts.toast.Position = UDim2.new(0.5, 0, 1, 10)
	else
		parts.panel.AnchorPoint = Vector2.new(0.5, 1)
		parts.panel.Position = UDim2.new(0.5, 0, 1, -HOTBAR)
		parts.scale.Scale = math.min(math.clamp(fit, 0.75, 1.3), (screen.X - 24) / WIDTH)
		parts.toast.AnchorPoint = Vector2.new(0.5, 1)
		parts.toast.Position = UDim2.new(0.5, 0, 0, -12)
	end
end

-- Every frame ------------------------------------------------------------------------------------------------------------------

local function write(label: TextLabel, value: string)
	if label.Text ~= value then
		label.Text = value
	end
end

local function approach(from: number, to: number, speed: number, dt: number): number
	local value = from + (to - from) * (1 - math.exp(-speed * dt))
	return if math.abs(to - value) < 5e-4 then to else value
end

-- Color of the round button: full up to the level, ink above it.
local function levelColors(level: number): ColorSequence
	if level <= 0.01 then
		return colors(0, INK, 1, INK_SOFT)
	elseif level >= 0.99 then
		return colors(0, DEEP, 0.5, RED, 1, FLAME)
	end
	return colors(0, DEEP, level * 0.98, RED, level, INK, 1, INK_SOFT)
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

	write(parts.label, Hud.labelText(look))
	write(parts.value, Hud.numberText(look.gauge))
	local isShort = #look.key > 0 and #look.key <= 2 -- fits in the seal; a longer name is in the label
	write(parts.key, if isShort then look.key else "")
	parts.sealFist.Visible = not isShort

	local wave = 0.5 - 0.5 * math.cos(self.clock * 2 * math.pi * PULSE)
	local isLow = look.mode == "Transformed" and GaugeMath.secondsLeft(look.gauge) <= 30
	local isLit = look.mode == "Ready" or look.mode == "Transforming"
	parts.label.TextColor3 = if isLow then PALE:Lerp(FLAME, wave) elseif isLit then PALE:Lerp(GOLD, wave) else PALE
	parts.halo.Color = if isLow then FLAME else GOLD
	parts.halo.Transparency = if isLit or isLow then 0.85 - 0.5 * wave else 1
	parts.sealGlow.Color = if isLit then GOLD:Lerp(PALE, wave) else GOLD
	parts.shine.Offset = Vector2.new(if isLit then (self.clock * 0.55) % 2 - 1 else -1, 0)
	parts.buttonHalo.Transparency = if look.mode == "Ready" then 0.8 - 0.55 * wave else 1

	local level = math.floor(self.fill * 100 + 0.5) / 100
	if level ~= self.level then
		self.level = level
		parts.buttonLevel.Color = levelColors(level)
	end
	stepStrike(self, dt, look)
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
}

function Hud.hintText(input: Enum.PreferredInput): string
	if input == Enum.PreferredInput.Touch then
		return "Touche l'écran : frapper"
	elseif input == Enum.PreferredInput.Gamepad then
		return ("%s : frapper"):format(KEY_NAMES[Config.Keys.GamepadStrike] or Config.Keys.GamepadStrike.Name)
	end
	return "Clic gauche : frapper"
end

local function lookOf(player: Player, key: string): Look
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
	return { mode = mode, gauge = amount, t = t, key = key, hit = hit }
end

function Hud.start()
	local player = Players.LocalPlayer
	local hud = Hud.new(player:WaitForChild("PlayerGui"), Input.request, Input.press)
	local isHinted = false
	Input.notify = function(message: string)
		hud:Notice(message)
	end
	local function keyName(input: Enum.PreferredInput): string
		if input == Enum.PreferredInput.Touch then
			return ""
		end
		local key = if input == Enum.PreferredInput.Gamepad then Config.Keys.GamepadTransform else Config.Keys.Transform
		return KEY_NAMES[key] or key.Name
	end
	RunService.PreRender:Connect(function(dt)
		local input = UserInputService.PreferredInput
		hud:Layout(hud.parts.gui.AbsoluteSize, UserInputService.TouchEnabled and input == Enum.PreferredInput.Touch)
		local look = lookOf(player, keyName(input))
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
