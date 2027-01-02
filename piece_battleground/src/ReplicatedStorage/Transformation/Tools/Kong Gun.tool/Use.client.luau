--!strict
-- The tool has no handle and no logic of its own: it is the button of an attack in the inventory bar. Choosing it starts
-- the attack, and the hand is free again at once. Only a gamepad keeps it in the hand, until its trigger (see Input).
local Players = game:GetService("Players")

local ATTACK = "KongGun" -- id in Config.Attacks

local tool = script.Parent :: Tool
local scripts = Players.LocalPlayer:WaitForChild("PlayerScripts")
local Input = require(scripts:WaitForChild("TransformationClient"):WaitForChild("Input") :: ModuleScript) :: any

tool.Equipped:Connect(function()
	Input.choose(ATTACK)
end)
tool.Activated:Connect(function()
	Input.use(ATTACK)
end)
