--!strict
-- The name and the health bar of a player shown as the fighter, above the head of the fighter. Roblox draws its own at
-- the head of the hidden avatar, inside the new body: they are switched off on this client for that time and given back
-- at the end. Same rules as the default ones: distances, colour of the team, bar when damaged, hidden behind walls.
local Workspace = game:GetService("Workspace")

local NameTag = {}
NameTag.__index = NameTag

type Fields = {
	humanoid: Humanoid,
	root: BasePart,
	before: Enum.HumanoidDisplayDistanceType,
	gui: BillboardGui,
	label: TextLabel,
	bar: Frame,
	fill: Frame,
}
export type NameTag = typeof(setmetatable({} :: Fields, NameTag))

local ABOVE = 1.9 -- studs from the centre of the head to the bottom of the tag: clears the hair and the hat
local GREEN, YELLOW, RED = Color3.fromRGB(60, 200, 80), Color3.fromRGB(240, 200, 60), Color3.fromRGB(220, 50, 45)

local function make(class: string, name: string, parent: Instance, properties: { [string]: any }): any
	local item = Instance.new(class) :: any
	item.Name = name
	for key, value in properties do
		item[key] = value
	end
	item.Parent = parent
	return item
end

-- nil when this character shows no name at all: nothing to move.
function NameTag.new(player: Player, humanoid: Humanoid, root: BasePart): NameTag?
	local before = humanoid.DisplayDistanceType
	if before == Enum.HumanoidDisplayDistanceType.None then
		return nil
	end
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	local team = player.Team
	local gui: BillboardGui = make("BillboardGui", "FighterName", root, {
		Size = UDim2.fromOffset(260, 32),
		SizeOffset = Vector2.new(0, 0.5), -- stands on its point, whatever the distance
		LightInfluence = 0,
		Enabled = false, -- until the first Update
	})
	local label: TextLabel = make("TextLabel", "Label", gui, {
		Size = UDim2.new(1, 0, 0, 22),
		BackgroundTransparency = 1,
		Font = Enum.Font.SourceSansSemibold,
		TextSize = 20,
		TextColor3 = if team then team.TeamColor.Color else Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.5,
		Text = if humanoid.DisplayName ~= "" then humanoid.DisplayName else player.DisplayName,
	})
	local bar: Frame = make("Frame", "Health", gui, {
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 1),
		Size = UDim2.fromOffset(84, 7),
		BackgroundColor3 = Color3.fromRGB(25, 25, 28),
		BorderSizePixel = 0,
	})
	local fill: Frame = make("Frame", "Fill", bar, {
		Position = UDim2.fromOffset(1, 1),
		BorderSizePixel = 0,
	})
	return setmetatable({
		humanoid = humanoid,
		root = root,
		before = before,
		gui = gui,
		label = label,
		bar = bar,
		fill = fill,
	} :: Fields, NameTag)
end

-- head: centre of the head of the fighter, in the world.
function NameTag.Update(self: NameTag, head: Vector3)
	local humanoid, gui, camera = self.humanoid, self.gui, Workspace.CurrentCamera
	local away = if camera then (camera.CFrame.Position - head).Magnitude else 0
	local share = math.clamp(humanoid.Health / math.max(humanoid.MaxHealth, 1), 0, 1)
	local kind = humanoid.HealthDisplayType
	local isWanted = kind == Enum.HumanoidHealthDisplayType.AlwaysOn
		or (kind == Enum.HumanoidHealthDisplayType.DisplayWhenDamaged and share < 1)
	self.label.Visible = away < humanoid.NameDisplayDistance -- every player has the same distances: those of StarterPlayer
	self.bar.Visible = isWanted and away < humanoid.HealthDisplayDistance
	gui.Enabled = self.label.Visible or self.bar.Visible
	if not gui.Enabled then
		return
	end
	gui.StudsOffsetWorldSpace = head + Vector3.new(0, ABOVE, 0) - self.root.Position
	self.fill.Size = UDim2.new(share, -2 * share, 1, -2)
	self.fill.BackgroundColor3 = if share > 0.5 then YELLOW:Lerp(GREEN, share * 2 - 1) else RED:Lerp(YELLOW, share * 2)
end

function NameTag.Destroy(self: NameTag)
	self.gui:Destroy()
	self.humanoid.DisplayDistanceType = self.before
end

return NameTag
