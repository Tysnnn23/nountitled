--!strict
-- The special attacks on the screen, once transformed: for each one a small chip next to the gauge, which says when it is
-- ready, and on touch screens a round button beside the one that hits. Sizes are in the pixels of the gauge.
local GuiService = game:GetService("GuiService")

local Kit = require(script.Parent.HudKit)
local Special = require(script.Parent.Special)

local Chips = {}
Chips.__index = Chips

type Chip = { -- one special attack
	id: string,
	box: Frame,
	home: UDim2, -- its place at rest
	name: TextLabel,
	ready: TextLabel,
	time: TextLabel,
	track: Frame,
	fill: Frame,
	paint: UIGradient,
	glow: UIStroke,
	key: TextLabel,
	fist: Frame,
	button: TextButton,
	buttonScale: UIScale,
	buttonHalo: UIStroke,
	buttonFist: Frame,
	veil: Frame,
	veilLevel: UIGradient,
	buttonTime: TextLabel,
	level: number, -- of the veil, as it was last drawn
	isReady: boolean,
	sinceReady: number, -- seconds
	sinceNo: number, -- since it was asked for too soon
	sincePress: number,
}
type Fields = {
	list: { Chip }, -- by Order
	isTouch: boolean,
	size: number, -- of the round buttons, 1 = 66 pixels
	attack: number?, -- start of the last one that was seen
}
export type Chips = typeof(setmetatable({} :: Fields, Chips))

local WIDTH, HEIGHT, GAP = 148, 46, 8
local TEXT_X, TRACK = 46, 58 -- where the text starts; length of the bar
local BESIDE, ROW, ROW_X = 6, 4, 20 -- pixels kept next to the gauge, under or above it; where a row starts

function Chips.secondsText(left: number): string -- never 0 while there is something to wait for
	return ("%d s"):format(math.ceil(left - 1e-3))
end

-- Building ------------------------------------------------------------------------------------------------------------------

-- What an attack looks like in the gauge: its seal, its name, then PRÊT, or a bar that empties and the seconds left.
local function buildChip(panel: Frame, id: string, name: string): { [string]: any }
	local box = Kit.make("Frame", panel, {
		Name = id,
		Size = UDim2.fromOffset(WIDTH, HEIGHT),
		BackgroundColor3 = Kit.INK,
		Visible = false,
	})
	Kit.round(box, UDim.new(0, 8))
	Kit.make("UIGradient", box, { Transparency = Kit.clear(0, 0.2, 0.7, 0.35, 1, 0.55) })
	local seal = Kit.make("Frame", box, {
		Name = "Seal",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(23, HEIGHT / 2),
		Size = UDim2.fromOffset(26, 26),
		Rotation = 45,
		BackgroundColor3 = Color3.new(1, 1, 1),
		ZIndex = 2,
	})
	Kit.round(seal, UDim.new(0, 5))
	local paint = Kit.make("UIGradient", seal, { Color = Kit.colors(0, Kit.RED, 1, Kit.DEEP), Rotation = 45 })
	local glow = Kit.stroke(seal, Kit.GOLD, 2, 0)
	local mark = Kit.make("Frame", box, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(23, HEIGHT / 2),
		Size = UDim2.fromOffset(20, 20),
		BackgroundTransparency = 1,
		ZIndex = 3,
	})
	local key = Kit.text(box, "Key", 19, Kit.PALE, Enum.TextXAlignment.Center)
	key.AnchorPoint, key.Position = Vector2.new(0.5, 0.5), UDim2.fromOffset(23, HEIGHT / 2)
	key.Size, key.ZIndex = UDim2.fromOffset(30, 24), 4

	local title = Kit.text(box, "Name", 19, Kit.PALE, Enum.TextXAlignment.Left)
	title.Text = name
	title.Position, title.Size, title.ZIndex = UDim2.fromOffset(TEXT_X, 2), UDim2.fromOffset(WIDTH - TEXT_X - 6, 22), 3
	local ready = Kit.text(box, "Ready", 17, Kit.GOLD, Enum.TextXAlignment.Left)
	ready.Text = "PRÊT"
	ready.Position, ready.Size, ready.ZIndex = UDim2.fromOffset(TEXT_X, 23), UDim2.fromOffset(WIDTH - TEXT_X - 6, 20), 3
	local time = Kit.text(box, "Time", 22, Kit.PALE, Enum.TextXAlignment.Right)
	time.Position, time.Size, time.ZIndex = UDim2.fromOffset(WIDTH - 48, 21), UDim2.fromOffset(40, 23), 3

	local track = Kit.make("Frame", box, {
		Name = "Track",
		Position = UDim2.fromOffset(TEXT_X + 1, 29),
		Size = UDim2.fromOffset(TRACK, 9),
		BackgroundColor3 = Kit.INK,
		ZIndex = 2,
	})
	Kit.round(track, UDim.new(0, 3))
	local rim = Kit.stroke(track, Color3.new(1, 1, 1), 1.5, 0)
	Kit.make("UIGradient", rim, { Color = Kit.colors(0, Kit.GOLD, 0.5, Kit.BRONZE, 1, Kit.GOLD) })
	local fill = Kit.make("Frame", track, { Name = "Fill", Size = UDim2.fromScale(0, 1), BackgroundColor3 = Color3.new(1, 1, 1), ZIndex = 3 })
	Kit.round(fill, UDim.new(0, 3))
	Kit.make("UIGradient", fill, { Color = Kit.colors(0, Kit.RED, 1, Kit.FLAME) })
	return { box = box, name = title, ready = ready, time = time, track = track, fill = fill, paint = paint, glow = glow, key = key, fist = Kit.fist(mark, 19, Kit.PALE) }
end

-- The round button of an attack: a black ball with crimson rings, and the fist sunk in the middle. A veil covers it while
-- it is not ready, and goes down with the time left.
local function buildAttack(gui: ScreenGui, id: string): { [string]: any }
	local button, scale, paint, halo = Kit.button(gui, id .. "Button")
	paint.Color = Kit.colors(0, Kit.INK, 1, Kit.INK_SOFT)
	local function disc(name: string, size: number, z: number): Frame
		local item = Kit.make("Frame", button, {
			Name = name,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(size, size),
			BackgroundTransparency = 1,
			ZIndex = z,
		})
		Kit.round(item, UDim.new(1, 0))
		return item
	end
	for i, size in { 54, 45, 36 } do
		Kit.stroke(disc("Ring", size, 1), Kit.RED:Lerp(Kit.FLAME, (i - 1) * 0.2), 2, 0)
	end
	local mark = Kit.fist(button, 25, Kit.PALE)
	mark.ZIndex = 2
	local veil = disc("Veil", 62, 5)
	veil.BackgroundColor3, veil.BackgroundTransparency, veil.Visible = Kit.INK, 0.25, false
	local level = Kit.make("UIGradient", veil, { Rotation = -90 })
	local time = Kit.text(button, "Time", 30, Kit.PALE, Enum.TextXAlignment.Center)
	time.AnchorPoint, time.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.48)
	time.Size, time.ZIndex = UDim2.fromScale(1, 1), 6
	return { button = button, buttonScale = scale, buttonHalo = halo, buttonFist = mark, veil = veil, veilLevel = level, buttonTime = time }
end

-- panel: the gauge; onAttack: a finger is on the button of this attack.
function Chips.new(gui: ScreenGui, panel: Frame, onAttack: ((string) -> boolean)?): Chips
	local list: { Chip } = {}
	for _, id in Special.ids do
		local chip: any = { id = id, home = UDim2.new(), level = -1, isReady = true, sinceReady = math.huge, sinceNo = math.huge, sincePress = math.huge }
		for name, item in buildChip(panel, id, Special.rules[id].Name) do
			chip[name] = item
		end
		for name, item in buildAttack(gui, id) do
			chip[name] = item
		end
		chip.button.InputBegan:Connect(function(input: InputObject)
			if Kit.isPress(input) then
				chip.sincePress = 0
				if onAttack then
					onAttack(id)
				end
			end
		end)
		table.insert(list, chip)
	end
	return setmetatable({ list = list, isTouch = false, size = 1, attack = nil :: number? } :: Fields, Chips)
end

-- Layout --------------------------------------------------------------------------------------------------------------------

-- The chips stand to the right of the gauge, or in a row under it (above it at the bottom of the screen) when the screen is
-- too narrow. width: of the screen, and gauge: its size, both in the pixels of the gauge. Returns the height of that row,
-- 0 when there is none.
function Chips.Place(self: Chips, width: number, gauge: Vector2, isTouch: boolean): number
	self.isTouch = isTouch
	local side = (width - gauge.X) / 2
	local isBeside = side >= BESIDE + #self.list * (WIDTH + GAP)
	for i, chip in self.list do
		local along = (i - 1) * (WIDTH + GAP)
		if isBeside then
			chip.home = UDim2.fromOffset(gauge.X + GAP + BESIDE + along, (gauge.Y - HEIGHT) / 2)
		else
			chip.home = UDim2.fromOffset(ROW_X + along, if isTouch then gauge.Y + ROW else -HEIGHT - ROW)
		end
		chip.box.Position = chip.home
	end
	return if isBeside or #self.list == 0 then 0 else HEIGHT + ROW
end

-- corner: where the first button goes, from the lower right corner of the screen; size: in pixels. The next ones follow to
-- its left.
function Chips.PlaceButtons(self: Chips, corner: Vector2, size: number)
	self.size = size / 66
	for i, chip in self.list do
		chip.button.Position = UDim2.new(1, corner.X - (i - 1) * (size + 10), 1, corner.Y)
	end
end

-- Every frame ------------------------------------------------------------------------------------------------------------------

-- The veil of a round button: closed from the bottom up to this level.
local function veilShape(level: number): NumberSequence
	if level >= 0.995 then
		return NumberSequence.new(0)
	end
	level = math.max(level, 0.005)
	return Kit.clear(0, 0, level - 0.004, 0, level + 0.004, 1, 1, 1)
end

-- One special attack: its chip, and its button on touch screens. Ready it glows for an instant; asked for too soon it
-- shakes, without the shake for who wants less motion.
local function stepChip(self: Chips, chip: Chip, dt: number, left: number, isShown: boolean, pad: string)
	chip.sinceReady += dt
	chip.sinceNo += dt
	chip.sincePress += dt
	local isReady = left <= 0
	if isReady ~= chip.isReady then
		chip.isReady = isReady
		chip.sinceReady = if isReady and isShown then 0 else math.huge
		chip.paint.Color = if isReady then Kit.colors(0, Kit.RED, 1, Kit.DEEP) else Kit.colors(0, Kit.INK_SOFT, 1, Kit.INK)
	end
	chip.box.Visible = isShown
	chip.button.Visible = isShown and self.isTouch
	if not isShown then
		return
	end
	local share = math.clamp(left / Special.rules[chip.id].Cooldown, 0, 1)
	local glow = math.clamp(1 - chip.sinceReady / 0.6, 0, 1)
	local no = math.clamp(1 - chip.sinceNo / 0.4, 0, 1)
	local seconds = if isReady then "" else Chips.secondsText(left)
	chip.ready.Visible, chip.track.Visible = isReady, not isReady
	chip.fill.Size = UDim2.fromScale(share, 1)
	Kit.write(chip.time, seconds)
	chip.time.TextColor3 = Kit.PALE:Lerp(Kit.FLAME, no)
	chip.name.TextTransparency = if isReady then 0 else 0.3
	chip.glow.Color = if isReady then Kit.GOLD:Lerp(Kit.PALE, glow) else Kit.BRONZE
	chip.glow.Thickness = 2 + 2 * glow
	Kit.write(chip.key, pad)
	chip.fist.Visible = pad == ""
	local shake = if no <= 0 or GuiService.ReducedMotionEnabled then 0 else 5 * no * math.sin(chip.sinceNo * 42)
	chip.box.Position = chip.home + UDim2.fromOffset(shake, 0)

	if self.isTouch then
		local press = math.clamp(1 - chip.sincePress / 0.25, 0, 1)
		chip.buttonScale.Scale = self.size * (1 - 0.12 * press) * (1 + 0.08 * glow)
		chip.buttonHalo.Transparency = 1 - 0.75 * math.max(press, glow)
		chip.veil.Visible, chip.buttonFist.Visible = not isReady, isReady -- the seconds take its place
		Kit.write(chip.buttonTime, if isReady then "" else tostring(math.ceil(left - 1e-3)))
		chip.buttonTime.TextColor3 = chip.time.TextColor3
		local level = math.floor(share * 60 + 0.5) / 60
		if level ~= chip.level then
			chip.level = level
			chip.veilLevel.Transparency = veilShape(level)
		end
	end
end

-- left: seconds before each attack is ready, by id; attack: start of the one that runs; pad: its key on a gamepad, or "".
function Chips.Update(self: Chips, dt: number, isShown: boolean, left: { [string]: number }?, attack: number?, pad: string)
	local hasBegun = attack ~= nil and attack ~= self.attack
	self.attack = attack
	for _, chip in self.list do
		if hasBegun then
			chip.sincePress = 0
		end
		stepChip(self, chip, dt, if left then left[chip.id] or 0 else 0, isShown, pad)
	end
end

-- This one was asked for while it is not ready.
function Chips.Refuse(self: Chips, id: string)
	for _, chip in self.list do
		if chip.id == id then
			chip.sinceNo = 0
		end
	end
end

return Chips
