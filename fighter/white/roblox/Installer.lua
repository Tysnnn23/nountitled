--[[ INSTALLATION DU PERSONNAGE  (Roblox Studio, barre de commandes : Affichage > Barre de commandes)
  1. Importe Perso_R15.fbx (et, si tu veux les 5 autres visages, Perso_Expressions.fbx).
  2. Sélectionne le ou les modèles importés dans l'Explorateur.
  3. Colle tout ce script dans la barre de commandes, puis Entrée.
Le script ne supprime rien : il range les accessoires, ajoute les attaches standard et branche les expressions. ]]
local JOUEUR = false -- true : en fait aussi le personnage de tous les joueurs (StarterCharacter)

local RELATIF = {Chapeau = Vector3.new(0.013, 0.032, -0.584), Echarpe = Vector3.new(0.310, -0.788, -0.224), Vapeur = Vector3.new(-0.051, 0.636, -0.257), Head_Rire = Vector3.new(0.000, -0.046, 0.000), Head_Rage = Vector3.new(0.000, -0.046, 0.000), Head_Surprise = Vector3.new(0.000, -0.046, 0.000), Head_RireYeuxFermes = Vector3.new(0.000, -0.046, 0.000), Head_Malice = Vector3.new(0.000, -0.046, 0.000)}
local ATTACHES = {
	{"Head", "FaceCenterAttachment", Vector3.new(0.000, -0.294, 0.151)},
	{"Head", "FaceFrontAttachment", Vector3.new(0.000, -0.317, 0.542)},
	{"Head", "HatAttachment", Vector3.new(0.000, 0.407, 0.094)},
	{"Head", "HairAttachment", Vector3.new(0.000, 0.315, 0.094)},
	{"UpperTorso", "NeckAttachment", Vector3.new(-0.000, 0.649, 0.081)},
	{"UpperTorso", "LeftCollarAttachment", Vector3.new(0.276, 0.511, 0.046)},
	{"UpperTorso", "RightCollarAttachment", Vector3.new(-0.276, 0.511, 0.046)},
	{"UpperTorso", "BodyBackAttachment", Vector3.new(-0.000, 0.051, -0.276)},
	{"UpperTorso", "BodyFrontAttachment", Vector3.new(-0.000, 0.051, 0.437)},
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
local perso, visages
for _, m in Selection:Get() do
	if m:FindFirstChild("UpperTorso", true) then perso = m elseif m:FindFirstChild("Head_Rire", true) then visages = m end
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
for nom, hote in {Chapeau = "UpperTorso", Echarpe = "LowerTorso", Vapeur = "UpperTorso"} do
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

-- expressions : perso:SetAttribute("Expression", "Rire")   Sourire | Rire | Rage | Surprise | RireYeuxFermes | Malice
if visages then
	local tete = piece("Head")
	for _, p in visages:GetDescendants() do
		if p:IsA("MeshPart") then
			p.Transparency = 1
			p.Parent = perso
			for _, j in p:GetJoints() do j:Destroy() end
			accrocher(p, tete, p.Name)
		end
	end
	perso:SetAttribute("Expression", "Sourire")
	local s = Instance.new("Script")
	s.Name = "Expressions"
	s.Source = [[
local perso = script.Parent
local function maj()
	local e = perso:GetAttribute("Expression") or "Sourire"
	local v = perso:FindFirstChild("Head_" .. e)
	perso.Head.Transparency = v and 1 or 0
	for _, p in perso:GetChildren() do
		if p:IsA("BasePart") and p.Name:sub(1, 5) == "Head_" then p.Transparency = p == v and 0 or 1 end
	end
end
perso:GetAttributeChangedSignal("Expression"):Connect(maj)
maj()
]]
	s.Parent = perso
end

local h = perso:FindFirstChildOfClass("Humanoid")
if h then h.RigType = Enum.HumanoidRigType.R15 else warn("Pas de Humanoid : réimporte avec Rig Type = R15.") end
if JOUEUR then
	local c = perso:Clone()
	c.Name, c.Parent = "StarterCharacter", game:GetService("StarterPlayer")
end
print("Personnage installé :", perso:GetFullName())
