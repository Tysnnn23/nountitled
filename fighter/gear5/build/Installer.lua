--[[ INSTALLER LE SKIN GEAR 5 (Roblox Studio, barre de commandes : Affichage > Barre de commandes)
  1. Importe Gear5_R6.fbx (Rig Type = Custom, Scale Unit = Stud).
  2. Sélectionne le modèle importé dans l'Explorateur.
  3. Colle tout ce script dans la barre de commandes, puis Entrée.
Il crée ReplicatedStorage.Gear5 (le skin et ses fonctions) et ne touche pas au modèle importé. ]]
local POUR_TOUS = false -- true : tous les joueurs R6 portent le skin dès qu'ils apparaissent

local PIECES = {--@PIECES@--}
local CENTRE = {Torso = Vector3.new(0, 3, 0), Head = Vector3.new(0, 4.5, 0), ["Left Arm"] = Vector3.new(-1.5, 3, 0), ["Right Arm"] = Vector3.new(1.5, 3, 0), ["Left Leg"] = Vector3.new(-0.5, 1, 0), ["Right Leg"] = Vector3.new(0.5, 1, 0)}

local Stockage = game:GetService("ReplicatedStorage")
local importe
for _, m in game:GetService("Selection"):Get() do
	if m:FindFirstChild("Chapeau", true) and m:FindFirstChild("BrasG", true) then importe = m end
end
assert(importe, "Sélectionne d'abord le modèle importé (Gear5_R6).")
local function trouver(nom, classe)
	for _, x in importe:GetDescendants() do
		if x.Name == nom and x:IsA(classe) then return x end
	end
	return nil
end

-- repère du personnage, retrouvé d'après la place des pièces : marche quel que soit le sens de l'import
local g, d = trouver("BrasG", "MeshPart"), trouver("BrasD", "MeshPart")
local torse, chapeau = trouver("Torse", "MeshPart"), trouver("Chapeau", "MeshPart")
assert(g and d and torse and chapeau, "Il manque des pièces : réimporte Gear5_R6.fbx en entier.")
-- les axes cherchés sont ceux de la pièce elle-même, à un quart de tour près
local function axe(v)
	local l, best = torse.CFrame:VectorToObjectSpace(v), Vector3.xAxis
	for _, a in {Vector3.xAxis, Vector3.yAxis, Vector3.zAxis} do
		if math.abs(l:Dot(a)) > math.abs(l:Dot(best)) then best = a end
	end
	return torse.CFrame:VectorToWorldSpace(best * math.sign(l:Dot(best)))
end
local droite, haut = axe(d.Position - g.Position), axe(trouver("Tete", "MeshPart").Position - torse.Position)
local arriere = droite:Cross(haut)
assert(arriere:Dot(chapeau.Position - torse.Position) > 0, "Le modèle est arrivé en miroir : réimporte sans changer les axes.")
local taille = (d.Position - g.Position).Magnitude / @ECART@
local repere = CFrame.fromMatrix(torse.Position, droite, haut, arriere) -- origine au centre de la pièce Torse
local origine = repere * CFrame.new(-Vector3.new(@TORSE@) * taille) -- au sol, entre les pieds
if math.abs(taille - 1) > 0.02 then warn(("Échelle de l'import : %.3f, je la corrige."):format(taille)) end

local ancien = Stockage:FindFirstChild("Gear5")
if ancien then ancien.Name = "Gear5_ancien" end
local module = Instance.new("ModuleScript")
module.Name = "Gear5"
module.Source = [==[--@Gear5@--]==]
local skin = Instance.new("Model")
skin.Name = "Skin"
for nom, info in PIECES do
	local p = trouver(nom, "MeshPart")
	if not p then
		warn("Pièce absente : " .. nom)
		continue
	end
	local q = p:Clone()
	for _, x in q:GetDescendants() do
		if x:IsA("Bone") or x:IsA("JointInstance") or x:IsA("WeldConstraint") then x:Destroy() end
	end
	q.Size = p.Size / taille
	q.CanCollide, q.CanTouch, q.CanQuery, q.Massless, q.Anchored = false, false, false, true, true
	local place = origine:ToObjectSpace(p.CFrame)
	place = CFrame.new(place.Position / taille) * place.Rotation -- place de la pièce, pieds à 0
	local decalage = CFrame.new(-CENTRE[info.Hote]) * place
	q.CFrame = place
	q:SetAttribute("Hote", info.Hote)
	q:SetAttribute("Decalage", decalage)
	local faits = {}
	for _, o in info.Os do -- chaque pièce reçoit ses propres os, à leur place d'origine
		local b = Instance.new("Bone")
		b.Name = o[1]
		local source = trouver(o[1], "Bone")
		local c
		if source then
			c = origine:ToObjectSpace(source.WorldCFrame)
			c = CFrame.new(c.Position / taille) * c.Rotation
		else
			c = CFrame.new(CENTRE[info.Hote] + o[3]) * place.Rotation
		end
		local parent = faits[o[2]]
		b.CFrame = (if parent then parent.c else place):ToObjectSpace(c)
		b.Parent = if parent then parent.b else q
		faits[o[1]] = {b = b, c = c}
	end
	q.Parent = skin
end
skin.Parent = module
local souple = Instance.new("Script")
souple.Name, souple.RunContext, souple.Source = "Gear5Souple", Enum.RunContext.Client, [==[--@Gear5Souple@--]==]
souple.Parent = module
module.Parent = Stockage

if POUR_TOUS then
	local s = Instance.new("Script")
	s.Name = "Gear5PourTous"
	s.Source = [==[
local Gear5 = require(game:GetService("ReplicatedStorage"):WaitForChild("Gear5"))
local function joueur(j)
	j.CharacterAppearanceLoaded:Connect(Gear5.Mettre)
	if j.Character and j:HasAppearanceLoaded() then Gear5.Mettre(j.Character) end
end
game:GetService("Players").PlayerAdded:Connect(joueur)
for _, j in game:GetService("Players"):GetPlayers() do joueur(j) end
]==]
	s.Parent = game:GetService("ServerScriptService")
end
print("Skin Gear 5 installé dans ReplicatedStorage.Gear5 :", #skin:GetChildren(), "pièces")
