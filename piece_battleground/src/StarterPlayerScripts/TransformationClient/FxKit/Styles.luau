--!strict
-- How each kind of particle looks: data only. Smoke stays at its own white (little light from the scene, hardly additive), just under
-- the bloom of the island, so that its flat shadows remain visible in full day. Times in seconds, sizes in studs at the final body size.
local Styles = {}

export type Style = { [string]: any }

local Orientation = Enum.ParticleOrientation
local AROUND = Vector2.new(180, 180)

local function seq(...: number): NumberSequence -- time, value, time, value...
	local v, keys = { ... }, {}
	for i = 1, #v, 2 do
		table.insert(keys, NumberSequenceKeypoint.new(v[i], v[i + 1]))
	end
	return NumberSequence.new(keys)
end
Styles.seq = seq

-- Picture: name of the image; Color: name of a colour of Config.Effects.Colors; Share: how many of them at quality 1, 2 and 3.
-- The drawn sheets break up by themselves, so they barely fade; Plain holds what changes when the image is a built-in one.
local SHEET = seq(0, 0, 0.85, 0.05, 1, 0.6)
local PLAIN = { Transparency = seq(0, 0.45, 0.35, 0.5, 1, 1) }

local BASE: Style = { LightEmission = 0.1, LightInfluence = 0.15, Brightness = 1.06, Transparency = SHEET, Plain = PLAIN, Color = "Smoke", Share = { 0.6, 0.8, 1 } }
local function style(props: Style, base: Style?): Style
	for key, value in base or BASE do
		if props[key] == nil then
			props[key] = value
		end
	end
	return props
end

-- White smoke. The light of the drawings comes from the upper left, so the puffs turn only a little.
Styles.Burst = style({ Picture = "Smoke", Share = { 0.25, 0.5, 1 }, Lifetime = NumberRange.new(0.75, 1.15), Size = seq(0, 3.4, 0.2, 6.6, 1, 8), Speed = NumberRange.new(3, 9), SpreadAngle = AROUND, Drag = 3, Rotation = NumberRange.new(-24, 24), RotSpeed = NumberRange.new(-12, 12), ZOffset = 1.5 })
Styles.CurlR = style({ Picture = "CurlR", Lifetime = NumberRange.new(0.85, 1.35), Size = seq(0, 1.8, 1, 4.4), Speed = NumberRange.new(2, 4.5), SpreadAngle = Vector2.new(20, 20), Acceleration = Vector3.new(0, 4, 0), Drag = 1, Rotation = NumberRange.new(-26, 18), RotSpeed = NumberRange.new(-16, 16), ZOffset = 0.4 })
Styles.CurlL = style({ Picture = "CurlL", Rotation = NumberRange.new(-18, 26) }, Styles.CurlR)
Styles.Drop = style({ Picture = "Ink", Lifetime = NumberRange.new(0.35, 0.65), Size = seq(0, 0.3, 0.3, 0.36, 1, 0), Speed = NumberRange.new(5, 11), SpreadAngle = Vector2.new(60, 60), Acceleration = Vector3.new(0, -9, 0), Orientation = Orientation.VelocityParallel, Rotation = NumberRange.new(90), Transparency = NumberSequence.new(0), ZOffset = 0.6 })

-- Dust: thin veils that stay low. Each one rises by half of its own size at most, so that it never stands on the floor like a ball.
local DUST: Style = { Share = { 0.15, 0.45, 1 }, Rotation = NumberRange.new(-8, 8), RotSpeed = NumberRange.new(-9, 9), LightEmission = 0, LightInfluence = 0.35, Brightness = 1.05, Plain = PLAIN, Color = "Dust" }
Styles.Dust = style({ Picture = "Dust", Lifetime = NumberRange.new(0.7, 1.2), Size = seq(0, 0.9, 0.35, 2, 1, 2.6), Speed = NumberRange.new(3, 7), SpreadAngle = Vector2.new(20, 5), Acceleration = Vector3.new(0, 0.5, 0), Drag = 2.8, Transparency = seq(0, 0.3, 0.5, 0.45, 1, 0.9) }, DUST)
Styles.DustB = style({ Picture = "DustB" }, Styles.Dust)
Styles.Front = style({ Picture = "Dust", Lifetime = NumberRange.new(0.6, 1.15), Size = seq(0, 2.6, 0.3, 5.2, 1, 7), Speed = NumberRange.new(9, 20), SpreadAngle = Vector2.new(16, 8), Acceleration = Vector3.new(0, 1.5, 0), Drag = 3, Transparency = seq(0, 0.35, 0.4, 0.45, 1, 0.92) }, DUST)
Styles.FrontB = style({ Picture = "DustB", Lifetime = NumberRange.new(0.75, 1.3) }, Styles.Front)

-- Dark energy: drops of ink, embers. The body of the ink drop is at the bottom of its picture and leads the way.
local DARK: Style = { Share = { 0.45, 0.7, 1 }, LightEmission = 0, LightInfluence = 0.2, Brightness = 1, Color = "Ink", Plain = {} }
Styles.Ink = style({ Picture = "Ink", Lifetime = NumberRange.new(0.45, 0.85), Size = seq(0, 0.2, 0.15, 0.66, 1, 0), Speed = NumberRange.new(4, 10), SpreadAngle = AROUND, Acceleration = Vector3.new(0, 5, 0), Drag = 2, Orientation = Orientation.VelocityParallel, Rotation = NumberRange.new(90), Transparency = NumberSequence.new(0) }, DARK)
Styles.Ember = style({ Picture = "Ember", Share = { 0.45, 0.7, 1 }, Lifetime = NumberRange.new(0.6, 1.1), Size = seq(0, 0.3, 0.2, 0.7, 1, 0.1), Speed = NumberRange.new(1.5, 5), SpreadAngle = AROUND, Acceleration = Vector3.new(0, 6, 0), Drag = 1.5, Orientation = Orientation.VelocityParallel, Rotation = NumberRange.new(-90), LightEmission = 0.7, LightInfluence = 0, Brightness = 2, Transparency = seq(0, 0, 0.7, 0.05, 1, 1), Plain = { Color = ColorSequence.new(Color3.fromRGB(226, 30, 44)) } })

-- The release: one uneven star and one glow, brighter than the bloom of the island needs (1.6), gone before the eye settles. Both stand
-- behind the body, which stays a clear silhouette in front of them.
Styles.Flash = style({ Picture = "Flash", Share = { 1, 1, 1 }, Lifetime = NumberRange.new(0.17), Size = seq(0, 0.5, 0.35, 1, 1, 0.85), Speed = NumberRange.new(0), Rotation = NumberRange.new(0, 360), LightEmission = 0.4, LightInfluence = 0, Brightness = 3.4, Transparency = seq(0, 0, 0.5, 0.05, 1, 1), ZOffset = -4, LockedToPart = true })
Styles.Glow = style({ Picture = "Glow", Share = { 1, 1, 1 }, Lifetime = NumberRange.new(0.26), Size = seq(0, 0.7, 0.3, 1.25, 1, 1.45), Speed = NumberRange.new(0), LightEmission = 0.6, LightInfluence = 0, Brightness = 1.8, Transparency = seq(0, 0.2, 1, 1), ZOffset = -4.5, LockedToPart = true })

return Styles
