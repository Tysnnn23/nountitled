--[[ INSTALLER LE SKIN GEAR 5 (Roblox Studio, barre de commandes : Affichage > Barre de commandes)
  1. Importe Gear5_R6.fbx (Rig Type = Custom, Scale Unit = Stud).
  2. Sélectionne le modèle importé dans l'Explorateur.
  3. Colle tout ce script dans la barre de commandes, puis Entrée.
Il crée ReplicatedStorage.Gear5 (le skin et ses fonctions) et ne touche pas au modèle importé. ]]
local POUR_TOUS = false -- true : tous les joueurs R6 portent le skin dès qu'ils apparaissent

local PIECES = {
	Torse = {Hote = "Torso", Os = {{"Os_Torse", "", Vector3.new(0.000, 0.000, 0.000)}}},
	Tete = {Hote = "Head", Os = {{"Os_Tete", "", Vector3.new(0.000, -0.500, 0.000)}}},
	BrasG = {Hote = "Left Arm", Os = {{"Os_BrasG", "", Vector3.new(0.000, 0.500, 0.000)}, {"Os_BrasG1", "Os_BrasG", Vector3.new(0.000, 0.100, 0.000)}, {"Os_BrasG2", "Os_BrasG1", Vector3.new(0.000, -0.300, 0.000)}, {"Os_BrasG3", "Os_BrasG2", Vector3.new(0.000, -0.700, 0.000)}}},
	BrasD = {Hote = "Right Arm", Os = {{"Os_BrasD", "", Vector3.new(0.000, 0.500, 0.000)}, {"Os_BrasD1", "Os_BrasD", Vector3.new(0.000, 0.100, 0.000)}, {"Os_BrasD2", "Os_BrasD1", Vector3.new(0.000, -0.300, 0.000)}, {"Os_BrasD3", "Os_BrasD2", Vector3.new(0.000, -0.700, 0.000)}}},
	JambeG = {Hote = "Left Leg", Os = {{"Os_JambeG", "", Vector3.new(0.000, 1.000, 0.000)}, {"Os_JambeG1", "Os_JambeG", Vector3.new(0.000, 0.500, 0.000)}, {"Os_JambeG2", "Os_JambeG1", Vector3.new(0.000, 0.000, 0.000)}, {"Os_JambeG3", "Os_JambeG2", Vector3.new(0.000, -0.500, 0.000)}}},
	JambeD = {Hote = "Right Leg", Os = {{"Os_JambeD", "", Vector3.new(0.000, 1.000, 0.000)}, {"Os_JambeD1", "Os_JambeD", Vector3.new(0.000, 0.500, 0.000)}, {"Os_JambeD2", "Os_JambeD1", Vector3.new(0.000, 0.000, 0.000)}, {"Os_JambeD3", "Os_JambeD2", Vector3.new(0.000, -0.500, 0.000)}}},
	Veste = {Hote = "Torso", Os = {{"Os_Torse", "", Vector3.new(0.000, 0.000, 0.000)}, {"Os_PanG1", "Os_Torse", Vector3.new(-0.950, -0.850, -0.550)}, {"Os_PanG2", "Os_PanG1", Vector3.new(-0.997, -1.200, -0.594)}, {"Os_PanD1", "Os_Torse", Vector3.new(0.950, -0.850, -0.550)}, {"Os_PanD2", "Os_PanD1", Vector3.new(0.997, -1.200, -0.594)}, {"Os_PanDos1", "Os_Torse", Vector3.new(0.000, -0.850, 0.700)}, {"Os_PanDos2", "Os_PanDos1", Vector3.new(0.000, -1.200, 0.756)}}},
	Echarpe = {Hote = "Torso", Os = {{"Os_Torse", "", Vector3.new(0.000, 0.000, 0.000)}, {"Os_Echarpe1", "Os_Torse", Vector3.new(-0.800, -0.880, -0.700)}, {"Os_Echarpe2", "Os_Echarpe1", Vector3.new(-1.080, -1.280, -0.780)}, {"Os_Echarpe3", "Os_Echarpe2", Vector3.new(-1.340, -1.700, -0.660)}, {"Os_Echarpe4", "Os_Echarpe3", Vector3.new(-1.580, -2.080, -0.360)}, {"Os_Echarpe5", "Os_Echarpe4", Vector3.new(-1.840, -2.380, 0.060)}}},
	Chapeau = {Hote = "Torso", Os = {{"Os_Torse", "", Vector3.new(0.000, 0.000, 0.000)}}},
	Nuage = {Hote = "Torso", Os = {{"Os_Torse", "", Vector3.new(0.000, 0.000, 0.000)}, {"Os_NuageG1", "Os_Torse", Vector3.new(-0.550, 1.340, 0.740)}, {"Os_NuageG2", "Os_NuageG1", Vector3.new(-1.050, 1.360, 0.360)}, {"Os_NuageG3", "Os_NuageG2", Vector3.new(-1.420, 1.280, -0.160)}, {"Os_NuageG4", "Os_NuageG3", Vector3.new(-1.860, 1.140, -0.340)}, {"Os_NuageG5", "Os_NuageG4", Vector3.new(-2.340, 1.220, -0.100)}, {"Os_NuageG6", "Os_NuageG5", Vector3.new(-2.660, 1.600, 0.260)}, {"Os_NuageG7", "Os_NuageG6", Vector3.new(-2.600, 2.100, 0.580)}, {"Os_NuageG8", "Os_NuageG7", Vector3.new(-2.840, 2.560, 0.780)}, {"Os_NuageD1", "Os_Torse", Vector3.new(0.550, 1.340, 0.740)}, {"Os_NuageD2", "Os_NuageD1", Vector3.new(1.050, 1.360, 0.360)}, {"Os_NuageD3", "Os_NuageD2", Vector3.new(1.440, 1.260, -0.140)}, {"Os_NuageD4", "Os_NuageD3", Vector3.new(1.900, 1.040, -0.280)}, {"Os_NuageD5", "Os_NuageD4", Vector3.new(2.360, 0.840, -0.020)}, {"Os_NuageD6", "Os_NuageD5", Vector3.new(2.780, 0.920, 0.400)}, {"Os_NuageD7", "Os_NuageD6", Vector3.new(3.020, 1.340, 0.700)}, {"Os_NuageD8", "Os_NuageD7", Vector3.new(3.340, 1.720, 0.820)}}},
	Cheveux = {Hote = "Head", Os = {{"Os_Tete", "", Vector3.new(0.000, -0.500, 0.000)}, {"Os_Cheveux1", "Os_Tete", Vector3.new(0.000, 0.500, 0.050)}, {"Os_Cheveux2", "Os_Cheveux1", Vector3.new(0.000, 1.050, 0.100)}, {"Os_MecheG", "Os_Tete", Vector3.new(-0.550, 0.400, 0.050)}, {"Os_MecheD", "Os_Tete", Vector3.new(0.550, 0.400, 0.050)}, {"Os_MecheDos", "Os_Tete", Vector3.new(0.000, 0.200, 0.550)}}},
	Tete_Rire = {Hote = "Head", Os = {{"Os_Tete", "", Vector3.new(0.000, -0.500, 0.000)}}},
	Tete_Choc = {Hote = "Head", Os = {{"Os_Tete", "", Vector3.new(0.000, -0.500, 0.000)}}}
}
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
local taille = (d.Position - g.Position).Magnitude / 2.9941
local repere = CFrame.fromMatrix(torse.Position, droite, haut, arriere) -- origine au centre de la pièce Torse
local origine = repere * CFrame.new(-Vector3.new(0.0000, 3.0674, -0.0747) * taille) -- au sol, entre les pieds
if math.abs(taille - 1) > 0.02 then warn(("Échelle de l'import : %.3f, je la corrige."):format(taille)) end

local ancien = Stockage:FindFirstChild("Gear5")
if ancien then ancien.Name = "Gear5_ancien" end
local module = Instance.new("ModuleScript")
module.Name = "Gear5"
module.Source = [==[-- Gear5 : met ou enlève le skin sur un personnage R6.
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
]==]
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
souple.Name, souple.RunContext, souple.Source = "Gear5Souple", Enum.RunContext.Client, [==[-- Gear5Souple : côté joueur, fait onduler nuage, cheveux et écharpe, et plie les bras et jambes comme du caoutchouc.
local RunService, Collection = game:GetService("RunService"), game:GetService("CollectionService")
local PORTEE = 120 -- au-delà, en studs, les os ne bougent plus (performances)
local suivis = {}

local function suivre(skin)
	local os = {}
	for _, b in skin:GetDescendants() do
		if b:IsA("Bone") then
			local nom, n = b.Name:match("^Os_(%a+)(%d*)$")
			n = tonumber(n) or 0
			if nom and (n > 0 or nom:match("^Meche")) then
				local piece = b:FindFirstAncestorWhichIsA("BasePart")
				table.insert(os, {b = b, nom = nom, n = math.max(n, 1), piece = piece, membre = nom:match("^Bras") or nom:match("^Jambe")})
			end
		end
	end
	suivis[skin] = {os = os, pliure = {}}
end
for _, s in Collection:GetTagged("Gear5") do suivre(s) end
Collection:GetInstanceAddedSignal("Gear5"):Connect(suivre)
Collection:GetInstanceRemovedSignal("Gear5"):Connect(function(s) suivis[s] = nil end)

RunService.PreSimulation:Connect(function(dt)
	local camera = workspace.CurrentCamera
	local t = os.clock()
	for skin, s in suivis do
		local torse = skin:FindFirstChild("Torse")
		if torse and camera and (torse.Position - camera.CFrame.Position).Magnitude < PORTEE then
			local elan = torse.CFrame:VectorToObjectSpace(torse.AssemblyLinearVelocity)
			local recul = math.clamp(elan.Z / 60, -0.35, 0.35)
			for _, o in s.os do
				if o.membre then
					-- caoutchouc : le bout du membre suit en retard
					local p = s.pliure[o.piece] or {v = Vector3.zero, x = Vector3.zero, a = o.piece.CFrame.UpVector}
					s.pliure[o.piece] = p
					if o.n == 1 then
						local haut = o.piece.CFrame.UpVector
						local cible = o.piece.CFrame:VectorToObjectSpace(haut - p.a) / math.max(dt, 1 / 240) * 0.045
						p.a = haut
						p.v += ((cible - p.x) * 260 - p.v * 15) * math.min(dt, 1 / 30)
						p.x += p.v * math.min(dt, 1 / 30)
					end
					o.b.Transform = CFrame.Angles(math.clamp(-p.x.Z, -0.5, 0.5), 0, math.clamp(p.x.X, -0.5, 0.5))
				elseif o.nom:match("^Nuage") then
					o.b.Transform = CFrame.Angles(0.10 * math.sin(t * 2.1 - o.n * 0.7) + recul * 0.5, 0.06 * math.sin(t * 1.7 - o.n * 0.6), 0.11 * math.sin(t * 2.6 - o.n * 0.8))
				elseif o.nom:match("^Cheveux") or o.nom:match("^Meche") then
					o.b.Transform = CFrame.Angles(0.05 * math.sin(t * 3.1 - o.n) + recul * 0.4, 0, 0.05 * math.sin(t * 2.3 - o.n))
				else -- écharpe et pans de la veste
					o.b.Transform = CFrame.Angles(0.07 * math.sin(t * 2.7 - o.n * 0.8) + recul, 0, 0.07 * math.sin(t * 2.2 - o.n * 0.9))
				end
			end
		end
	end
end)
]==]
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
