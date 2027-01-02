-- Gear5 : met ou enlève le skin sur un personnage R6.
--   local Gear5 = require(game.ReplicatedStorage.Gear5)
--   Gear5.Mettre(personnage)   Gear5.Visage(personnage, "Rire")   Gear5.Enlever(personnage)      (depuis un script serveur)
local Collection = game:GetService("CollectionService")
local Gear5 = {}

local function cacher(personnage)
	for _, x in personnage:GetDescendants() do
		if (x:IsA("BasePart") or x:IsA("Decal")) and not x:FindFirstAncestor("SkinGear5") and not x:FindFirstAncestorWhichIsA("Tool") and x:GetAttribute("AvantGear5") == nil then
			x:SetAttribute("AvantGear5", x.Transparency)
			x.Transparency = 1
		end
	end
end

function Gear5.Mettre(personnage)
	if personnage:FindFirstChild("SkinGear5") then return personnage.SkinGear5 end
	if not personnage:FindFirstChild("Torso") then
		warn("Gear5 : ce personnage n'est pas en R6.")
		return nil
	end
	local skin = script.Skin:Clone()
	skin.Name = "SkinGear5"
	local echelle = personnage:GetScale()
	if math.abs(echelle - 1) > 0.001 then skin:ScaleTo(echelle) end
	for _, piece in skin:GetChildren() do
		local hote = personnage:FindFirstChild(piece:GetAttribute("Hote"))
		if hote then
			local d = piece:GetAttribute("Decalage")
			local w = Instance.new("Weld")
			w.Name, w.Part0, w.Part1 = "Attache", hote, piece
			w.C0 = CFrame.new(d.Position * echelle) * d.Rotation
			w.Parent = piece
			piece.Anchored = false
		end
	end
	cacher(personnage) -- corps, vêtements, accessoires et visage du joueur
	skin.Parent = personnage
	Collection:AddTag(skin, "Gear5")
	Gear5.Visage(personnage, "Sourire")
	return skin
end

-- "Sourire", "Rire" ou "Choc"
function Gear5.Visage(personnage, nom)
	local skin = personnage:FindFirstChild("SkinGear5")
	if not skin then return end
	for piece, visage in {Tete = "Sourire", Tete_Rire = "Rire", Tete_Choc = "Choc"} do
		local p = skin:FindFirstChild(piece)
		if p then p.Transparency = if visage == nom then 0 else 1 end
	end
end

function Gear5.Enlever(personnage)
	local skin = personnage:FindFirstChild("SkinGear5")
	if skin then skin:Destroy() end
	for _, x in personnage:GetDescendants() do
		local t = x:GetAttribute("AvantGear5")
		if t ~= nil then
			x.Transparency = t
			x:SetAttribute("AvantGear5", nil)
		end
	end
end

return Gear5
