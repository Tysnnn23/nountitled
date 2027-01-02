--!strict
--[[
	Installation de la transformation, à lancer UNE FOIS dans la barre de commande de Studio, après les deux Import 3D
	(fighter_rig.fbx et transformation_fx.fbx) :

		require(game.ServerStorage.TransformationSetup)()

	Le script trouve les deux modèles importés dans Workspace, les vérifie, règle leur affichage et les range dans
	ReplicatedStorage.Transformation sous les noms Fighter et FxAssets. Il peut être relancé sans risque et ne touche à rien d'autre.
	Ctrl+Z annule.
]]
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local PAINTED = {
	"Body_Torso", "Head", "Eyes", "Teeth", "Tongue", "Hair", "Arm_R_Transformed", "Arm_L_Transformed", "Leg_R_Transformed",
	"Leg_L_Transformed", "Jacket", "Sash", "Shorts", "Fur_Cuffs", "Rope_Necklace", "Straw_Hat", "Straw_Hat_Band",
}
local BARE = { "Arm_R_Bare", "Arm_L_Bare", "Leg_R_Bare", "Leg_L_Bare", "Torso_Bare" } -- the skin under the dark coating
local INK = { "Ink_Body", "Ink_Limbs", "Ink_Clothes" }
local MAIN_BONES = { -- the game cannot pose the body without these; "Root" is not needed
	"LowerTorso", "UpperTorso", "Head", "LeftUpperArm", "LeftLowerArm", "LeftHand", "RightUpperArm", "RightLowerArm", "RightHand",
	"LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot",
}
local EXTRA_BONES = { "Hat", "JacketBack", "SashTail1", "SashTail2", "SashTail3", "TorsoVolume1", "TorsoVolume2", "TorsoVolume3" }
for _, side in { "Left", "Right" } do
	for i = 1, 3 do
		table.insert(EXTRA_BONES, `{side}ArmVolume{i}`)
		table.insert(EXTRA_BONES, `{side}LegVolume{i}`)
	end
	for i = 1, 4 do
		table.insert(EXTRA_BONES, `{side}Fist{i}`)
	end
end
local FX = {
	"FX_Ring", "FX_Wall", "FX_Pulse", "FX_Lens", "FX_SwirlR", "FX_SwirlL", "FX_PuffA", "FX_PuffB", "FX_RockA", "FX_RockB",
	"TEX_White", "TEX_RibbonA", "TEX_RibbonB", "TEX_Smoke", "TEX_CurlR", "TEX_CurlL", "TEX_Dust", "TEX_Wind", "TEX_Whip",
	"TEX_Shock", "TEX_Crack", "TEX_CrackStrip", "TEX_Glow", "TEX_Ember", "TEX_Flash", "TEX_Ink",
}
local MASK = "TEX_White" -- a white image: the whole part lights itself, so the drawn colours stay flat

local HEIGHT, HEIGHT_MARGIN = 9.4, 1.4 -- studs, rest pose
local STRENGTH = 4 -- the higher, the less the light of the game changes the drawn colours
local TINT = 1 / (STRENGTH + 1) -- keeps the right brightness
local OUTLINE = Color3.fromRGB(22, 13, 16)
-- What Import 3D can add for its own needs. The game drives the bones itself.
local UNWANTED_CLASSES = { "Humanoid", "AnimationController", "Animator", "LuaSourceContainer", "AnimationClip", "AnimationClipProvider" }
local UNWANTED_NAMES = { AnimSaves = true, InitialPoses = true }
local IMPORTER_PARTS = { HumanoidRootPart = true, RootPart = true, Root = true }

export type Report = { ok: boolean, errors: { string }, warnings: { string } }

local known: { [string]: boolean } = {}
for _, list in { PAINTED, BARE, INK } do
	for _, name in list do
		known[name] = true
	end
end

-- "Body_Torso", "Body_Torso.001" and "Body_Torso_001" are the same part.
local function fighterName(name: string): string?
	if known[name] then
		return name
	end
	local short = string.match(name, "^(.-)[%._]%d+$")
	return if short and known[short] then short else nil
end
local function isFxName(name: string): boolean
	local start = string.sub(name, 1, 4)
	return string.sub(start, 1, 3) == "FX_" or start == "TEX_"
end

local report: Report
local function say(text: string)
	print("   " .. text)
end
local function caution(text: string)
	table.insert(report.warnings, text)
	warn("   ATTENTION : " .. text)
end
local function fail(text: string)
	table.insert(report.errors, text)
	warn("   ERREUR : " .. text)
end

local function meshParts(root: Instance): { MeshPart }
	local list = {}
	for _, item in root:GetDescendants() do
		if item:IsA("MeshPart") then
			table.insert(list, item)
		end
	end
	return list
end

-- Climbs from one part to the whole import, and stops before any container that also holds something else.
local function importRoot(part: BasePart, mine: (string) -> boolean): Instance
	local function onlyMine(container: Instance): boolean
		for _, item in container:GetDescendants() do
			if item:IsA("BasePart") and not mine(item.Name) then
				if not IMPORTER_PARTS[item.Name] and item:FindFirstChildWhichIsA("Bone") == nil then
					return false
				end
			end
		end
		return true
	end
	local root: Instance = part
	local parent = root.Parent
	while parent and parent ~= Workspace and (parent:IsA("Model") or parent:IsA("Folder")) and onlyMine(parent) do
		root = parent
		parent = root.Parent
	end
	return root
end

local function isSet(content: Content): boolean
	return content.SourceType ~= Enum.ContentSourceType.None
end
-- An image that only exists on this computer disappears when Studio closes.
local function isUploaded(content: Content): boolean
	if content.SourceType == Enum.ContentSourceType.Opaque then
		return true -- Studio hides the address: nothing to say
	end
	local uri = content.Uri
	return uri ~= nil and (string.find(uri, "^rbxassetid://%d") ~= nil or string.find(uri, "^https?://.*[iI][dD]=%d") ~= nil)
end
local function ownImage(part: MeshPart): Content
	local look = part:FindFirstChildOfClass("SurfaceAppearance")
	if look and isSet(look.ColorMapContent) then
		return look.ColorMapContent
	end
	return part.TextureContent
end

local function neverTouched(part: BasePart)
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Massless = true
end

-- ---------------------------------------------------------------- effects

local function checkFx(folder: Instance): Content?
	local meshes, images, blank, temporary, lost = 0, 0, {}, 0, {}
	for _, part in meshParts(folder) do
		neverTouched(part)
		part.CastShadow = false
		local image = ownImage(part)
		local look = part:FindFirstChildOfClass("SurfaceAppearance")
		if look then -- the effects read and colour the plain texture of the part
			part.TextureContent = image
			look:Destroy()
		end
		if string.sub(part.Name, 1, 4) == "TEX_" then
			images += 1
			if not isSet(image) then
				table.insert(blank, part.Name)
			elseif not isUploaded(image) then
				temporary += 1
			end
		else
			meshes += 1
		end
	end
	say(`{meshes} formes (FX_) et {images} images (TEX_)`)
	for _, name in FX do
		if not folder:FindFirstChild(name, true) then
			table.insert(lost, name)
		end
	end
	if #lost > 0 then
		caution(`absents du fichier importé : {table.concat(lost, ", ")}. Ces effets seront simplifiés.`)
	end
	if meshes == 0 then
		fail("aucune forme FX_ : réimporte transformation_fx.fbx avec « Merge Meshes » décoché.")
	end
	if #blank > 0 then
		fail(`images vides : {table.concat(blank, ", ")}. Réimporte transformation_fx.fbx avec les textures.`)
	end
	if temporary > 0 then
		caution(`{temporary} images ne sont pas encore envoyées sur Roblox : coche « Upload to Roblox » dans la fenêtre d'import, puis recommence.`)
	end
	local carrier = folder:FindFirstChild(MASK, true)
	if carrier and carrier:IsA("MeshPart") and isSet(ownImage(carrier)) then
		return ownImage(carrier)
	end
	fail(`l'image {MASK} manque : les couleurs du combattant ne peuvent pas être mises à plat.`)
	return nil
end

local function installFx(home: Instance, name: string): Content?
	local found: { MeshPart } = {}
	for _, part in meshParts(Workspace) do
		if isFxName(part.Name) then
			table.insert(found, part)
		end
	end
	local folder = home:FindFirstChild(name)
	if #found == 0 then
		if folder then
			say("déjà installés : je revérifie.")
			return checkFx(folder)
		end
		fail("transformation_fx.fbx n'est pas dans Workspace. Importe-le avec Import 3D, puis relance cette commande.")
		return nil
	end
	local fresh = Instance.new("Folder")
	fresh.Name = name
	local shells: { Instance } = {}
	for _, part in found do
		local root = importRoot(part, isFxName)
		if root ~= part and (#shells == 0 or shells[#shells] ~= root) then
			table.insert(shells, root)
		end
	end
	local doubles = 0
	for _, part in found do
		local twin = fresh:FindFirstChild(part.Name)
		if twin then
			doubles += 1 -- the file was imported twice: the last one wins
			twin:Destroy()
		end
		part.Parent = fresh
	end
	for _, shell in shells do
		if not shell:FindFirstChildWhichIsA("BasePart", true) then
			shell:Destroy()
		end
	end
	if folder then
		folder:Destroy()
		say("l'ancienne version a été remplacée.")
	end
	if doubles > 0 then
		say(`{doubles} pièces importées en double : la dernière version a été gardée.`)
	end
	fresh.Parent = home
	return checkFx(fresh)
end

-- ---------------------------------------------------------------- fighter

local function checkBones(model: Model)
	local bones: { [string]: Bone } = {}
	local total = 0
	for _, item in model:GetDescendants() do
		if item:IsA("Bone") and not bones[item.Name] then
			bones[item.Name] = item
			total += 1
		end
	end
	local lost, lostExtra = {}, {}
	for _, name in MAIN_BONES do
		if not bones[name] then
			table.insert(lost, name)
		end
	end
	for _, name in EXTRA_BONES do
		if not bones[name] then
			table.insert(lostExtra, name)
		end
	end
	if total == 0 then
		fail("aucun os : réimporte fighter_rig.fbx avec « Rig Type » sur Custom et « Keep Zero Influence Bones » coché.")
		return
	end
	if #lost > 0 then
		fail(`os manquants : {table.concat(lost, ", ")}. Réimporte fighter_rig.fbx en cochant « Keep Zero Influence Bones ».`)
	end
	if #lostExtra > 0 then
		caution(`os secondaires manquants : {table.concat(lostExtra, ", ")}. Ces parties ne bougeront pas. Réimporte en cochant « Keep Zero Influence Bones ».`)
	end
	if #lost == 0 and #lostExtra == 0 then
		say(`squelette complet : {total} os.`)
	end
	local head, hips, left, right = bones.Head, bones.LowerTorso, bones.LeftUpperArm, bones.RightUpperArm
	if not (head and hips and left and right) then
		return
	end
	local up = (head.WorldCFrame.Position - hips.WorldCFrame.Position).Unit
	local side = (right.WorldCFrame.Position - left.WorldCFrame.Position).Unit
	local forward = up:Cross(side)
	if up.Y < 0.8 then
		caution("le modèle est couché. Réimporte-le avec « World Up » sur Top.")
	else
		local turn = math.round(math.deg(math.atan2(-forward.X, -forward.Z))) -- 0 = faces -Z, the front of a Roblox model
		if math.abs(turn) <= 30 then
			say("il est debout et regarde vers l'avant.")
		else
			say(`il est debout, tourné de {math.abs(turn)}° : le jeu le remet dans le bon sens tout seul.`)
		end
	end
end

local function setLook(model: Model, mask: Content?)
	local parts: { [string]: MeshPart } = {}
	for _, part in meshParts(model) do
		local name = fighterName(part.Name)
		if name and not parts[name] then
			part.Name = name
			parts[name] = part
		end
	end
	local function missing(list: { string }): string?
		local lost = {}
		for _, name in list do
			if not parts[name] then
				table.insert(lost, name)
			end
		end
		return if #lost > 0 then table.concat(lost, ", ") else nil
	end
	local lostBody, lostBare, lostInk = missing(PAINTED), missing(BARE), missing(INK)
	if lostBody then
		fail(`pièces manquantes : {lostBody}. Réimporte fighter_rig.fbx.`)
	else
		say(`les {#PAINTED} pièces du corps sont là.`)
	end
	if lostInk then
		caution(`contour manquant : {lostInk}.`)
	end
	if lostBare then
		caution(`peau nue manquante : {lostBare}. Le noir des bras et des jambes sera là dès le début au lieu d'apparaître.`)
	end

	local blank, temporary, rigid, flat = {}, 0, {}, 0
	for name, part in parts do
		neverTouched(part)
		part.Material = Enum.Material.SmoothPlastic
		part.Reflectance = 0
		if isSet(part.MeshContent) and not isUploaded(part.MeshContent) then
			temporary += 1
		end
		local skinned, yes = pcall(function()
			return part.HasSkinnedMesh
		end)
		if skinned and not yes then
			table.insert(rigid, name)
		end
		local look = part:FindFirstChildOfClass("SurfaceAppearance")
		if table.find(INK, name) then
			-- The outline is a shell turned inside out: one visible side only, and no shadow on the body.
			part.DoubleSided = false
			part.CastShadow = false
			part.Color = OUTLINE
			if look then
				look:Destroy()
			end
			continue
		end
		local image = ownImage(part)
		if not isSet(image) then
			table.insert(blank, name)
			continue
		end
		if not isUploaded(image) then
			temporary += 1
		end
		if mask then
			local flatLook = look or Instance.new("SurfaceAppearance")
			flatLook.ColorMapContent = image
			flatLook.EmissiveMaskContent = mask
			flatLook.EmissiveStrength = STRENGTH
			flatLook.EmissiveTint = Color3.new(1, 1, 1)
			flatLook.Color = Color3.new(TINT, TINT, TINT)
			flatLook.Parent = part
			flat += 1
		end
	end
	if #blank > 0 then
		table.sort(blank)
		fail(`pièces sans dessin : {table.concat(blank, ", ")}. Réimporte fighter_rig.fbx avec les textures.`)
	end
	if #rigid > 0 then
		table.sort(rigid)
		caution(`pièces non reliées aux os : {table.concat(rigid, ", ")}. Réimporte avec le squelette.`)
	end
	if temporary > 0 then
		caution(`{temporary} éléments ne sont pas encore envoyés sur Roblox : coche « Upload to Roblox » dans la fenêtre d'import, puis recommence.`)
	end
	if mask then
		say(`couleurs à plat sur {flat} pièces, contour réglé.`)
	else
		caution("couleurs à plat pas encore réglées : importe transformation_fx.fbx puis relance cette commande.")
	end

	local torso = parts.Body_Torso
	if torso then
		model.PrimaryPart = torso
	end
	local height = model:GetExtentsSize().Y
	if math.abs(height - HEIGHT) <= HEIGHT_MARGIN then
		say(string.format("hauteur : %.1f studs.", height))
	else
		caution(string.format("hauteur : %.1f studs au lieu de %.1f. Réimporte en changeant « Scale Unit » jusqu'à lire environ 8 × 9,5 × 6 dans « File Geometry ».", height, HEIGHT))
	end
end

local function removeExtras(model: Model)
	local extras: { Instance } = {}
	for _, item in model:GetDescendants() do
		if UNWANTED_NAMES[item.Name] and not item:IsA("BasePart") and not item:IsA("Bone") then
			table.insert(extras, item)
			continue
		end
		for _, class in UNWANTED_CLASSES do
			if item:IsA(class :: any) then
				table.insert(extras, item)
				break
			end
		end
	end
	for _, item in extras do
		item:Destroy()
	end
	if #extras > 0 then
		say(`{#extras} éléments inutiles ajoutés par l'import ont été enlevés.`)
	end
	for _, item in model:GetDescendants() do
		if item:IsA("BasePart") and not fighterName(item.Name) then
			neverTouched(item) -- the invisible root some imports create: it can hold the bones, so it stays
			item.CastShadow = false
			item.Transparency = 1
		end
	end
end

local function findFighter(): Instance?
	local best: Instance?, bestCount, copies = nil, 0, 0
	for _, part in meshParts(Workspace) do
		if fighterName(part.Name) ~= "Ink_Body" then
			continue
		end
		local root = importRoot(part, function(name)
			return fighterName(name) ~= nil
		end)
		local count, torso = 0, false
		for _, other in meshParts(root) do
			local name = fighterName(other.Name)
			count += if name then 1 else 0
			torso = torso or name == "Body_Torso"
		end
		if torso then
			copies += 1
			if count >= bestCount then
				best, bestCount = root, count
			end
		end
	end
	if copies > 1 then
		caution(`{copies} combattants dans Workspace : j'ai pris le plus complet (le dernier). Supprime les autres.`)
	end
	return best
end

local function installFighter(home: Instance, name: string, mask: Content?)
	local found = findFighter()
	local old = home:FindFirstChild(name)
	local model: Model
	if found and found:IsA("Model") then
		model = found
	elseif found then
		model = Instance.new("Model")
		for _, child in found:GetChildren() do
			child.Parent = model
		end
		found:Destroy()
	elseif old and old:IsA("Model") then
		say("déjà installé : je revérifie.")
		model = old
	else
		fail("fighter_rig.fbx n'est pas dans Workspace. Importe-le avec Import 3D, puis relance cette commande.")
		return
	end
	removeExtras(model)
	setLook(model, mask)
	checkBones(model)
	if old and old ~= model then
		old:Destroy()
		say("l'ancienne version a été remplacée.")
	end
	model.Name = name
	model.Parent = home
end

-- ---------------------------------------------------------------- run

local function waypoint(name: string)
	-- Only Studio has an undo history; the installation is still valid without it.
	pcall(function()
		ChangeHistoryService:SetWaypoint(name)
	end)
end

return function(): Report
	report = { ok = false, errors = {}, warnings = {} }
	print("=== Installation de la transformation ===")
	if RunService:IsRunning() then
		fail("le jeu est en cours de test. Arrête-le (bouton Stop), puis relance la commande.")
		return report
	end
	local home = ReplicatedStorage:FindFirstChild("Transformation")
	local config = home and home:FindFirstChild("Config")
	if not (home and config and config:IsA("ModuleScript")) then
		fail("le dossier ReplicatedStorage.Transformation manque : ouvre le fichier du jeu fourni, puis recommence.")
		return report
	end
	local names = require(config) :: any

	waypoint("Avant l'installation de la transformation")
	print("1. Les effets")
	local mask = installFx(home, names.FxAssetsName)
	print("2. Le combattant")
	installFighter(home, names.FighterName, mask)
	waypoint("Installation de la transformation")

	report.ok = #report.errors == 0
	if report.ok then
		print(`=== Terminé{if #report.warnings > 0 then `, avec {#report.warnings} point(s) à regarder au-dessus` else ""}. Enregistre (Ctrl+S), lance le jeu, écris !trans dans le chat puis appuie sur G. ===`)
	else
		warn(`=== {#report.errors} problème(s) à régler au-dessus, puis relance la même commande. Rien n'est cassé : Ctrl+Z annule. ===`)
	end
	return report
end
