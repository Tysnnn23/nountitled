-- Réglages d'affichage du modèle dans Roblox Studio.
-- 1. Importer fighter_rig.fbx, puis sélectionner le modèle dans l'explorateur.
-- 2. Coller ce script dans la barre de commande et valider.
-- Pour des couleurs à plat comme sur l'aperçu : importer aussi textures/Flat_Light_Mask.png
-- comme image et mettre son identifiant ici. Avec 0, seul le contour est réglé.
local MASK_ID = 0
local STRENGTH = 4 -- plus c'est haut, moins la lumière du jeu change les couleurs
local TINT = 1 / (STRENGTH + 1) -- compense STRENGTH pour garder la bonne luminosité

local model = game:GetService("Selection"):Get()[1]
assert(model, "Sélectionne d'abord le modèle importé")

local outlines, painted = 0, 0
for _, part in ipairs(model:GetDescendants()) do
	if part:IsA("MeshPart") then
		part.Material = Enum.Material.SmoothPlastic
		part.Reflectance = 0
		if string.sub(part.Name, 1, 4) == "Ink_" then
			-- le contour est une coque retournée : une seule face visible, aucune ombre sur le corps
			part.DoubleSided = false
			part.CastShadow = false
			part.Color = Color3.fromRGB(22, 13, 16)
			outlines = outlines + 1
		elseif MASK_ID ~= 0 then
			local look = part:FindFirstChildOfClass("SurfaceAppearance")
			if not look then
				look = Instance.new("SurfaceAppearance")
				look.ColorMapContent = part.TextureContent
				look.Parent = part
			end
			look.EmissiveMaskContent = Content.fromUri("rbxassetid://" .. MASK_ID)
			look.EmissiveStrength = STRENGTH
			look.Color = Color3.new(TINT, TINT, TINT)
			painted = painted + 1
		end
	end
end
print(string.format("Contours réglés : %d / 3, pièces à plat : %d / 17", outlines, painted))
