--!strict
-- The tools of the special attacks, in the inventory bar for as long as the player is transformed. They hold no power: the
-- server only listens to the remote, whoever has the tool and wherever it is.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local folder = ReplicatedStorage:WaitForChild("Transformation")
local Config = require(folder.Config)

local ToolService = {}

local FOLDER = "Tools"

local given: { [Player]: { Tool } } = {} -- the copies themselves: they are found again wherever they were put
local hasWarned = false

local function orderOf(tool: Tool): number
	for _, rules in Config.Attacks :: { [string]: { Name: string, Order: number } } do
		if rules.Name == tool.Name then
			return rules.Order
		end
	end
	return math.huge
end

-- The models of the tools, in the order of the bar.
local function models(): { Tool }
	local list: { Tool } = {}
	local place = folder:FindFirstChild(FOLDER)
	if not place then
		if not hasWarned then
			hasWarned = true
			warn(`Il manque ReplicatedStorage.Transformation.{FOLDER} : les attaques n'apparaissent pas dans l'inventaire.`)
		end
		return list
	end
	for _, item in place:GetChildren() do
		if item:IsA("Tool") then
			table.insert(list, item)
		end
	end
	table.sort(list, function(a: Tool, b: Tool): boolean
		local first, second = orderOf(a), orderOf(b)
		return if first == second then a.Name < b.Name else first < second
	end)
	return list
end

-- Takes back every copy of this player: in the bag, in the hand, or anywhere else.
function ToolService.take(player: Player)
	local copies = given[player]
	given[player] = nil
	for _, tool in copies or {} do
		tool:Destroy()
	end
end

function ToolService.give(player: Player)
	ToolService.take(player)
	local bag = player:FindFirstChildOfClass("Backpack")
	if not bag then
		return
	end
	local copies: { Tool } = {}
	given[player] = copies
	for _, model in models() do
		local tool = model:Clone()
		table.insert(copies, tool)
		tool.Parent = bag
	end
end

return ToolService
