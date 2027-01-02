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

-- Picture: name of the image; Color: name of a colour of Config.Effects.Colors. The drawn sheets break up by themselves, so they
-- barely fade; Plain holds what changes when the image is a built-in one.
local SHEET = seq(0, 0, 0.85, 0.05, 1, 0.6)
local THIN = seq(0, 0.18, 0.6, 0.3, 1, 0.85)
local PLAIN = { Transparency = seq(0, 0.45, 0.35, 0.5, 1, 1) }

local BASE: Style = { LightEmission = 0.1, LightInfluence = 0.15, Brightness = 1.06, Transparency = SHEET, Plain = PLAIN, Color = "Smoke" }
local function style(props: Style): Style
	for key, value in BASE do
		if props[key] == nil then
			props[key] = value
		end
	end
	return props
end

-- The light of the drawings comes from the upper left, so the puffs turn only a little.
Styles.Burst = style({ Picture = "Smoke", Lifetime = NumberRange.new(0.75, 1.15), Size = seq(0, 3.4, 0.2, 6.6, 1, 8), Speed = NumberRange.new(3, 9), SpreadAngle = AROUND, Drag = 3, Rotation = NumberRange.new(-24, 24), RotSpeed = NumberRange.new(-12, 12), ZOffset = 1.5 })
Styles.Back = style({ Picture = "Smoke", Lifetime = NumberRange.new(0.9, 1.3), Size = seq(0, 1.3, 0.3, 2.9, 1, 3.8), Speed = NumberRange.new(1, 2.6), SpreadAngle = Vector2.new(50, 50), Acceleration = Vector3.new(0, 2, 0), Drag = 1, Rotation = NumberRange.new(-24, 24), RotSpeed = NumberRange.new(-10, 10), ZOffset = -0.6 })
Styles.CurlR = style({ Picture = "CurlR", Lifetime = NumberRange.new(0.85, 1.25), Size = seq(0, 2.6, 1, 4.8), Speed = NumberRange.new(1, 3), SpreadAngle = Vector2.new(24, 24), Drag = 1, Rotation = NumberRange.new(-26, 18), RotSpeed = NumberRange.new(-16, 16), ZOffset = 0.4 })
Styles.CurlL = style(table.clone(Styles.CurlR))
Styles.CurlL.Picture, Styles.CurlL.Rotation = "CurlL", NumberRange.new(-18, 26)
Styles.Drop = style({ Picture = "Ink", Lifetime = NumberRange.new(0.35, 0.65), Size = seq(0, 0.3, 0.3, 0.36, 1, 0), Speed = NumberRange.new(5, 11), SpreadAngle = Vector2.new(60, 60), Acceleration = Vector3.new(0, -9, 0), Orientation = Orientation.VelocityParallel, Rotation = NumberRange.new(90), Transparency = NumberSequence.new(0), ZOffset = 0.6 })
Styles.Dust = style({ Picture = "Dust", Lifetime = NumberRange.new(0.8, 1.3), Size = seq(0, 1.1, 0.35, 2.7, 1, 3.6), Speed = NumberRange.new(4, 8), SpreadAngle = Vector2.new(20, 14), Acceleration = Vector3.new(0, 1.4, 0), Drag = 2.5, Rotation = NumberRange.new(-20, 20), RotSpeed = NumberRange.new(-14, 14), LightEmission = 0, LightInfluence = 0.35, Brightness = 1, Transparency = THIN, Color = "Dust" })
Styles.Front = style({ Picture = "Dust", Lifetime = NumberRange.new(0.7, 1.05), Size = seq(0, 2.6, 0.3, 5.6, 1, 7.4), Speed = NumberRange.new(10, 19), SpreadAngle = Vector2.new(16, 12), Acceleration = Vector3.new(0, 3, 0), Drag = 3, Rotation = NumberRange.new(-20, 20), RotSpeed = NumberRange.new(-20, 20), LightEmission = 0, LightInfluence = 0.35, Brightness = 1.04, Transparency = THIN, Color = "Dust" })
-- Ink and embers climb with the coating. The body of the ink drop is at the bottom of its picture and leads the way.
Styles.Ink = style({ Picture = "Ink", Lifetime = NumberRange.new(0.45, 0.85), Size = seq(0, 0.2, 0.15, 0.62, 1, 0), Speed = NumberRange.new(4, 9), SpreadAngle = AROUND, Acceleration = Vector3.new(0, 5, 0), Drag = 2, Orientation = Orientation.VelocityParallel, Rotation = NumberRange.new(90), LightEmission = 0, LightInfluence = 0.3, Brightness = 1, Transparency = NumberSequence.new(0), Color = "Ink", Plain = {} })
Styles.Ember = style({ Picture = "Ember", Lifetime = NumberRange.new(0.6, 1.1), Size = seq(0, 0.3, 0.2, 0.62, 1, 0.1), Speed = NumberRange.new(1.5, 5), SpreadAngle = AROUND, Acceleration = Vector3.new(0, 6, 0), Drag = 1.5, Orientation = Orientation.VelocityParallel, Rotation = NumberRange.new(-90), LightEmission = 0.7, LightInfluence = 0, Brightness = 1.6, Transparency = seq(0, 0, 0.7, 0.05, 1, 1), Color = "Smoke", Plain = { Color = ColorSequence.new(Color3.fromRGB(226, 30, 44)) } })
-- The release: one uneven star in front of one glow, gone before the eye settles.
Styles.Flash = style({ Picture = "Flash", Lifetime = NumberRange.new(0.11), Size = seq(0, 0.5, 0.35, 1, 1, 0.85), Speed = NumberRange.new(0), Rotation = NumberRange.new(0, 360), LightEmission = 0.25, LightInfluence = 0, Brightness = 1.5, Transparency = seq(0, 0, 0.55, 0.05, 1, 1), ZOffset = 3, LockedToPart = true })
Styles.Glow = style({ Picture = "Glow", Lifetime = NumberRange.new(0.28), Size = seq(0, 0.7, 0.3, 1.25, 1, 1.45), Speed = NumberRange.new(0), LightEmission = 0.5, LightInfluence = 0, Brightness = 1.1, Transparency = seq(0, 0.25, 1, 1), ZOffset = 2, LockedToPart = true })

return Styles
