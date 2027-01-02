--[[ INSTALLATION DU PERSONNAGE  (Roblox Studio, barre de commandes : Affichage > Barre de commandes)
  1. Importe Perso_R15.fbx.
  2. Sélectionne le modèle importé dans l'Explorateur.
  3. Colle tout ce script dans la barre de commandes, puis Entrée.
Le script ne supprime rien : il range les accessoires, et ajoute les attaches standard. ]]
local JOUEUR = false -- true : en fait aussi le personnage de tous les joueurs (StarterCharacter)

local RELATIF = {--@REL@--}
local ATTACHES = {--@ATT@--}

local Selection = game:GetService("Selection")
local perso
for _, m in Selection:Get() do
	if m:FindFirstChild("UpperTorso", true) then perso = m end
end
assert(perso, "Sélectionne d'abord le modèle importé (Perso_R15).")
local function piece(n) return perso:FindFirstChild(n, true) end

-- accessoires : ils suivent le corps sans gêner les collisions ni les hitbox
local function accrocher(p, hote, nom)
	p.Anchored, p.CanCollide, p.CanTouch, p.CanQuery, p.Massless = false, false, false, false, true
	if #p:GetJoints() == 0 then
		p.CFrame = hote.CFrame * CFrame.new(RELATIF[nom])
		local w = Instance.new("WeldConstraint")
		w.Part0, w.Part1, w.Parent = hote, p, p
	end
end
for nom, hote in {Cheveux = "Head", Chapeau = "UpperTorso", Echarpe = "LowerTorso", Vapeur = "UpperTorso"} do
	local p = piece(nom)
	if p then accrocher(p, piece(hote), nom) end
end

-- attaches standard (outils, chapeaux et accessoires Roblox)
for _, a in ATTACHES do
	local p = piece(a[1])
	if p and not p:FindFirstChild(a[2]) then
		local x = Instance.new("Attachment")
		x.Name, x.Position = a[2], a[3]
		if a[4] then x.Orientation = a[4] end
		x.Parent = p
	end
end

local h = perso:FindFirstChildOfClass("Humanoid")
if h then h.RigType = Enum.HumanoidRigType.R15 else warn("Pas de Humanoid : réimporte avec Rig Type = R15.") end
if JOUEUR then
	local c = perso:Clone()
	c.Name, c.Parent = "StarterCharacter", game:GetService("StarterPlayer")
end
print("Personnage installé :", perso:GetFullName())
