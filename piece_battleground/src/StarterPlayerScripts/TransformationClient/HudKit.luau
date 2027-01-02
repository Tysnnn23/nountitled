--!strict
-- The ink and gold look of everything that the players read: colours, and the few shapes it is made of. No image.
local Kit = {}

Kit.INK, Kit.INK_SOFT = Color3.fromRGB(19, 15, 24), Color3.fromRGB(44, 33, 44)
Kit.GOLD, Kit.PALE, Kit.BRONZE = Color3.fromRGB(240, 181, 70), Color3.fromRGB(255, 236, 196), Color3.fromRGB(122, 76, 30)
Kit.DEEP, Kit.RED, Kit.FLAME = Color3.fromRGB(92, 13, 24), Color3.fromRGB(186, 32, 38), Color3.fromRGB(236, 98, 40)

function Kit.make(class: string, parent: Instance?, properties: { [string]: any }): any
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

function Kit.round(parent: Instance, radius: UDim)
	Kit.make("UICorner", parent, { CornerRadius = radius })
end

function Kit.stroke(parent: Instance, color: Color3, thickness: number, transparency: number): UIStroke
	return Kit.make("UIStroke", parent, {
		Color = color,
		Thickness = thickness,
		Transparency = transparency,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

function Kit.colors(...: any): ColorSequence -- time, color, time, color...
	local flat, keys = { ... }, {}
	for i = 1, #flat, 2 do
		table.insert(keys, ColorSequenceKeypoint.new(flat[i], flat[i + 1]))
	end
	return ColorSequence.new(keys)
end

function Kit.clear(...: number): NumberSequence -- time, transparency...
	local flat, keys = { ... }, {}
	for i = 1, #flat, 2 do
		table.insert(keys, NumberSequenceKeypoint.new(flat[i], flat[i + 1]))
	end
	return NumberSequence.new(keys)
end

function Kit.text(parent: Instance, name: string, size: number, color: Color3, align: Enum.TextXAlignment): TextLabel
	local label = Kit.make("TextLabel", parent, {
		Name = name,
		BackgroundTransparency = 1,
		Font = Enum.Font.Oswald,
		TextSize = size,
		TextColor3 = color,
		TextXAlignment = align,
		TextYAlignment = Enum.TextYAlignment.Center,
		Text = "",
	})
	Kit.make("UIStroke", label, { Color = Kit.INK, Thickness = 1.5, Transparency = 0.25 })
	return label
end

-- A closed fist seen from the front, in a square of `size` pixels.
function Kit.fist(parent: Instance, size: number, color: Color3): Frame
	local u = size / 30
	local box = Kit.make("Frame", parent, {
		Name = "Fist",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(size, size),
		BackgroundTransparency = 1,
	})
	local function bone(x: number, y: number, width: number, height: number, radius: number, z: number)
		local part = Kit.make("Frame", box, {
			Position = UDim2.fromOffset(x * u, y * u),
			Size = UDim2.fromOffset(width * u, height * u),
			BackgroundColor3 = color,
			ZIndex = z,
		})
		Kit.round(part, UDim.new(0, radius * u))
		Kit.stroke(part, Kit.INK, 1.4 * u, 0)
	end
	bone(4, 15, 22, 12, 4, 1)
	for i = 0, 3 do
		bone(2 + i * 6.6, if i == 0 or i == 3 then 5.5 else 4, 6.2, 13, 2.8, 2)
	end
	bone(8, 15.5, 15, 6.4, 3, 3)
	return box
end

-- A round button for a thumb, 66 pixels wide. Returns its size, the gradient that paints it and the halo around it.
function Kit.button(gui: ScreenGui, name: string): (TextButton, UIScale, UIGradient, UIStroke)
	local button = Kit.make("TextButton", gui, {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(66, 66),
		BackgroundColor3 = Color3.new(1, 1, 1),
		AutoButtonColor = false,
		Text = "",
		Visible = false,
	})
	Kit.round(button, UDim.new(1, 0))
	local scale = Kit.make("UIScale", button, {})
	local level = Kit.make("UIGradient", button, { Rotation = -90 }) -- fills from the bottom
	Kit.stroke(button, Kit.GOLD, 2.5, 0)
	local inner = Kit.make("Frame", button, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, -9, 1, -9),
		BackgroundTransparency = 1,
	})
	Kit.round(inner, UDim.new(1, 0))
	Kit.stroke(inner, Kit.PALE, 1, 0.7)
	local outer = Kit.make("Frame", button, {
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.new(1, 10, 1, 10),
		BackgroundTransparency = 1,
	})
	Kit.round(outer, UDim.new(1, 0))
	return button, scale, level, Kit.stroke(outer, Kit.GOLD, 3, 1)
end

function Kit.write(label: TextLabel, value: string)
	if label.Text ~= value then
		label.Text = value
	end
end

function Kit.isPress(input: InputObject): boolean -- not a finger that slides over a button
	local isFinger = input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1
	return isFinger and input.UserInputState == Enum.UserInputState.Begin
end

return Kit
