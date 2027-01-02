--[[ INSTALLATION DU PERSONNAGE  (Roblox Studio, barre de commandes : Affichage > Barre de commandes)
  1. Importe Perso_R15.fbx.
  2. Sélectionne le modèle importé dans l'Explorateur.
  3. Colle tout ce script dans la barre de commandes, puis Entrée.
Le script ne supprime rien : il range les accessoires, et ajoute les attaches standard. ]]
local JOUEUR = false -- true : en fait aussi le personnage de tous les joueurs (StarterCharacter)

local RELATIF = {Cheveux = Vector3.new(-0.002, 0.319, -0.313), Chapeau = Vector3.new(0.008, 0.026, -0.590), Echarpe = Vector3.new(0.310, -0.791, -0.224), Vapeur = Vector3.new(-0.053, 0.635, -0.266)}
local ATTACHES = {
	{"Head", "FaceCenterAttachment", Vector3.new(-0.000, 0.004, -0.158)},
	{"Head", "FaceFrontAttachment", Vector3.new(-0.000, -0.019, 0.233)},
	{"Head", "HatAttachment", Vector3.new(-0.000, 0.706, -0.215)},
	{"Head", "HairAttachment", Vector3.new(-0.000, 0.614, -0.215)},
	{"UpperTorso", "NeckAttachment", Vector3.new(-0.000, 0.649, 0.073)},
	{"UpperTorso", "LeftCollarAttachment", Vector3.new(0.276, 0.511, 0.039)},
	{"UpperTorso", "RightCollarAttachment", Vector3.new(-0.276, 0.511, 0.039)},
	{"UpperTorso", "BodyBackAttachment", Vector3.new(-0.000, 0.051, -0.283)},
	{"UpperTorso", "BodyFrontAttachment", Vector3.new(-0.000, 0.051, 0.430)},
	{"LowerTorso", "RootAttachment", Vector3.new(-0.014, -0.226, 0.233)},
	{"LowerTorso", "WaistCenterAttachment", Vector3.new(-0.014, 0.004, 0.268)},
	{"LowerTorso", "WaistFrontAttachment", Vector3.new(-0.014, 0.004, 0.670)},
	{"LowerTorso", "WaistBackAttachment", Vector3.new(-0.014, 0.004, -0.112)},
	{"LeftUpperArm", "LeftShoulderAttachment", Vector3.new(-0.098, 0.435, -0.054)},
	{"LeftHand", "LeftGripAttachment", Vector3.new(0.085, -0.053, -0.019), Vector3.new(-90, 0, 0)},
	{"LeftFoot", "LeftFootAttachment", Vector3.new(-0.083, -0.158, -0.243)},
	{"RightUpperArm", "RightShoulderAttachment", Vector3.new(0.101, 0.433, -0.043)},
	{"RightHand", "RightGripAttachment", Vector3.new(-0.084, -0.057, -0.016), Vector3.new(-90, 0, 0)},
	{"RightFoot", "RightFootAttachment", Vector3.new(0.083, -0.158, -0.244)}
}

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
