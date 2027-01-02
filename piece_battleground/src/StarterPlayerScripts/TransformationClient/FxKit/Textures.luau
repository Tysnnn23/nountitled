--!strict
-- Name of a picture -> image id. The pictures travel on the small TEX_ planes of transformation_fx.fbx; until they are imported,
-- the images built into Roblox take their place: less drawn, never missing.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)

local Textures = {}

export type Picture = { id: string, isSheet: boolean, isOwn: boolean } -- isSheet: 4 x 4 frames, played once over a life

local PARTICLES = "rbxasset://textures/particles/"
local PUFF, SOFT, STAR, RING = PARTICLES .. "smoke_main.dds", PARTICLES .. "explosion01_implosion_main.dds", PARTICLES .. "sparkles_main.dds", PARTICLES .. "explosion01_shockwave_main.dds"
local BUILT_IN: { [string]: string } = {
	Smoke = PUFF, Dust = PUFF, DustB = PUFF, CurlR = PUFF, CurlL = PUFF,
	Trunk = SOFT, RibbonA = SOFT, RibbonB = SOFT, Whip = SOFT, Wind = SOFT,
	Glow = SOFT, Ink = SOFT, Ember = SOFT, Flash = STAR, Shock = SOFT,
	Crack = RING, CrackStrip = SOFT, White = "", -- a beam without a picture is plain
}
local SHEETS: { [string]: boolean } = { Smoke = true, Dust = true, DustB = true, CurlR = true, CurlL = true }

local found: { [string]: Picture } = {}
local warned = false

local function read(item: Instance): string?
	if item:IsA("Decal") then
		return item.Texture
	elseif item:IsA("MeshPart") and item.TextureID ~= "" then
		return item.TextureID
	end
	local skin = item:FindFirstChildWhichIsA("SurfaceAppearance", true)
	if skin then
		return skin.ColorMap
	end
	local inner = item:FindFirstChildWhichIsA("MeshPart", true) -- the importer may wrap a mesh in a model of the same name
	return if inner then read(inner) else nil
end

function Textures.folder(): Instance?
	local shared = ReplicatedStorage:FindFirstChild("Transformation")
	local assets = shared and shared:FindFirstChild(Config.FxAssetsName)
	if not assets and not warned and game:IsLoaded() then
		warned = true
		warn(`[Transformation] Les effets dessinés sont absents (ReplicatedStorage.Transformation.{Config.FxAssetsName}) : importez transformation_fx.fbx puis lancez ServerStorage.TransformationSetup. En attendant, des images simples les remplacent.`)
	end
	return assets
end

function Textures.get(name: string): Picture
	local known = found[name]
	if known then
		return known
	end
	local assets = Textures.folder()
	local item = assets and assets:FindFirstChild("TEX_" .. name, true)
	local id: string = item and read(item) or ""
	if #id > 0 then
		local picture: Picture = { id = id, isSheet = SHEETS[name] == true, isOwn = true }
		found[name] = picture
		return picture
	end
	return { id = BUILT_IN[name] or SOFT, isSheet = false, isOwn = false }
end

return Textures
