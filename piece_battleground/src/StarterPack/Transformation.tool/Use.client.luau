--!strict
-- The tool has no handle and no logic of its own: a click or a tap while it is held asks for the transformation, like
-- the key and the touch button.
local Players = game:GetService("Players")

local tool = script.Parent :: Tool
local scripts = Players.LocalPlayer:WaitForChild("PlayerScripts")
local Input = require(scripts:WaitForChild("TransformationClient"):WaitForChild("Input") :: ModuleScript) :: any

tool.Activated:Connect(function()
	Input.request()
end)
