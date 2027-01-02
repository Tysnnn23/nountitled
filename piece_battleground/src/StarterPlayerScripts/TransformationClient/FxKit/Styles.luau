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

-- The same growth, this many studs at its end.
function Styles.sized(size: NumberSequence, studs: number): NumberSequence
	local keys, last = {}, size.Keypoints[#size.Keypoints].Value
	for i, key in size.Keypoints do
		keys[i] = NumberSequenceKeypoint.new(key.Time, key.Value / last * studs)
	end
	return NumberSequence.new(keys)
end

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

-- Once transformed. The toes touch the ground: a tiny white star that lies on it, gone before they have left again.
Styles.Tap = style({ Picture = "Flash", Share = { 1, 1, 1 }, Lifetime = NumberRange.new(0.15), Size = seq(0, 1.6, 0.25, 3.4, 1, 2.4), Speed = NumberRange.new(0.02), Orientation = Orientation.VelocityPerpendicular, Rotation = NumberRange.new(0, 360), LightEmission = 0.5, LightInfluence = 0, Brightness = 2.2, Transparency = seq(0, 0, 0.6, 0.1, 1, 1), ZOffset = 0.2 })
Styles.Spark = style({ Picture = "Flash", Share = { 1, 1, 1 }, Lifetime = NumberRange.new(0.11), Size = seq(0, 0.9, 0.3, 1.8, 1, 0.8), Speed = NumberRange.new(0), Rotation = NumberRange.new(0, 360), LightEmission = 0.5, LightInfluence = 0, Brightness = 2.2, Transparency = seq(0, 0, 0.6, 0.1, 1, 1), ZOffset = 0.5 })
-- Small puffs that the wind of a run tears off the scarf: gone before they reach the camera that follows.
Styles.Torn = style({ Picture = "Smoke", Share = { 0.4, 0.7, 1 }, Lifetime = NumberRange.new(0.22, 0.38), Size = seq(0, 1.3, 0.3, 1.9, 1, 0.5), Speed = NumberRange.new(0.5, 2), SpreadAngle = AROUND, Drag = 2, Rotation = NumberRange.new(-24, 24), RotSpeed = NumberRange.new(-30, 30) })
-- A blow that lands. The star stands behind the enemy, who stays a clear silhouette in front of it; only its heart, one instant, is on him.
-- Sizes and colours are those of the first hits; Hit.luau has those of the last one.
Styles.Star = style({ Picture = "Flash", Share = { 1, 1, 1 }, Lifetime = NumberRange.new(0.16), Size = seq(0, 3, 0.25, 8.5, 1, 7), Speed = NumberRange.new(0), Rotation = NumberRange.new(0, 360), LightEmission = 0.4, LightInfluence = 0, Brightness = 2, Transparency = seq(0, 0, 0.55, 0.05, 1, 1), ZOffset = -2.5 })
Styles.Heart = style({ Picture = "Flash", Share = { 1, 1, 1 }, Lifetime = NumberRange.new(0.09), Size = seq(0, 2.6, 0.3, 3.4, 1, 0.6), Speed = NumberRange.new(0), Rotation = NumberRange.new(0, 360), LightEmission = 0.5, LightInfluence = 0, Brightness = 2.2, Transparency = seq(0, 0, 0.7, 0.1, 1, 1), ZOffset = 1.5 })
Styles.Warmth = style({ Picture = "Glow", Share = { 1, 1, 1 }, Lifetime = NumberRange.new(0.34), Size = seq(0, 7, 0.3, 11, 1, 13), Speed = NumberRange.new(0), LightEmission = 0.9, LightInfluence = 0, Brightness = 1.8, Color = "Warm", Transparency = seq(0, 0.1, 0.4, 0.3, 1, 1), ZOffset = -2 })
Styles.Ray = style({ Picture = "Whip", Share = { 0.5, 0.75, 1 }, Lifetime = NumberRange.new(0.14, 0.24), Size = seq(0, 2, 0.3, 4.6, 1, 2), Speed = NumberRange.new(20, 38), SpreadAngle = AROUND, Drag = 5, Orientation = Orientation.VelocityParallel, Rotation = NumberRange.new(-90), LightEmission = 0.4, LightInfluence = 0, Brightness = 1.8, Transparency = seq(0, 0, 0.7, 0.1, 1, 1), ZOffset = -0.5 })
Styles.Fleck = style({ Picture = "Ink", Lifetime = NumberRange.new(0.2, 0.34), Size = seq(0, 0.5, 0.2, 1.1, 1, 0), Speed = NumberRange.new(14, 26), SpreadAngle = AROUND, Acceleration = Vector3.new(0, -20, 0), Drag = 3, Orientation = Orientation.VelocityParallel, Rotation = NumberRange.new(90), Transparency = NumberSequence.new(0), ZOffset = 0.5 }, DARK)

-- The special attack. Drawn stars with an open middle: the fighter stays whole inside them, and they are behind him anyway. Sizes come from Config.
Styles.Nova = style({ Picture = "Nova", Share = { 1, 1, 1 }, Lifetime = NumberRange.new(0.2), Size = seq(0, 17, 0.3, 19, 1, 20), Speed = NumberRange.new(0), Rotation = NumberRange.new(0, 360), LightEmission = 0.4, LightInfluence = 0, Brightness = 2, Transparency = seq(0, 0, 0.9, 0, 1, 1), ZOffset = -4, LockedToPart = true })
Styles.Spikes = style({ Picture = "Spikes", Lifetime = NumberRange.new(0.25), ZOffset = -3.5 }, Styles.Nova)
Styles.Spring = style({ Lifetime = NumberRange.new(0.17), Size = seq(0, 5, 0.3, 10, 1, 12), Rotation = NumberRange.new(-20, 20), ZOffset = -2, LockedToPart = false }, Styles.Nova) -- where he was when he springs
Styles.Contact = style({ Lifetime = NumberRange.new(0.3), ZOffset = -2, LockedToPart = false }, Styles.Spikes)
Styles.Clash = style({ Lifetime = NumberRange.new(0.034), Size = seq(0, 4, 0.5, 6, 1, 6.5), ZOffset = 1.5, LockedToPart = false }, Styles.Nova) -- the only one in front of the enemy and of the fist: two pictures
Styles.Halo = style({ Picture = "Glow", Share = { 1, 1, 1 }, Lifetime = NumberRange.new(0.45), Size = seq(0, 7, 0.3, 14, 1, 20), Speed = NumberRange.new(70), SpreadAngle = Vector2.new(0, 0), LightEmission = 0.7, LightInfluence = 0, Brightness = 1.8, Transparency = seq(0, 0.25, 0.5, 0.35, 1, 1), ZOffset = -4 }) -- white heart of the rays, goes away with the enemy
-- Sharp splinters: black and gold at the start, black and crimson at the blow.
Styles.Splinter = style({ Picture = "Shard", Share = { 0.5, 0.75, 1 }, Lifetime = NumberRange.new(0.16, 0.3), Size = seq(0, 0.8, 0.25, 3, 1, 0.6), Speed = NumberRange.new(26, 52), SpreadAngle = AROUND, Drag = 5, Orientation = Orientation.VelocityParallel, Rotation = NumberRange.new(-90), Transparency = NumberSequence.new(0), ZOffset = -0.6 }, DARK)
Styles.Sliver = style({ Color = "Crimson", LightEmission = 0.2, LightInfluence = 0, Brightness = 1.6, Lifetime = NumberRange.new(0.14, 0.26), Size = seq(0, 0.6, 0.25, 2.3, 1, 0.4), ZOffset = -0.4 }, Styles.Splinter)
-- Drawn to the fist while the arm sinks: they reach it at the end of their life.
Styles.Pull = style({ Picture = "Shard", Share = { 0.4, 0.7, 1 }, Lifetime = NumberRange.new(0.2), Size = seq(0, 0.2, 0.4, 1, 1, 0.25), Speed = NumberRange.new(15, 24), SpreadAngle = Vector2.new(17, 17), Orientation = Orientation.VelocityParallel, Rotation = NumberRange.new(-90), Transparency = NumberSequence.new(0), ZOffset = 0.2 }, DARK)
Styles.PullRed = style({ Color = "Crimson", LightEmission = 0.3, LightInfluence = 0, Brightness = 1.8 }, Styles.Pull)
Styles.Grit = style({ Picture = "Dust", Share = { 0.4, 0.7, 1 }, Lifetime = NumberRange.new(0.5, 0.95), Size = seq(0, 1.6, 0.3, 4, 1, 5.4), Speed = NumberRange.new(8, 20), SpreadAngle = Vector2.new(70, 70), Acceleration = Vector3.new(0, 1, 0), Drag = 4, Transparency = seq(0, 0.2, 0.5, 0.4, 1, 0.95) }, DUST) -- torn off a wall

return Styles
