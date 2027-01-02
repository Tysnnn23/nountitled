--!strict
-- The 9 seconds, as pure functions of t. The server (release of the enemies), the clients (body, effects, camera)
-- and the offline previews all read the same curves.
local Timeline = {}

Timeline.DURATION = 9
Timeline.SWAP = 1 -- avatar -> fighter
Timeline.COAT_START, Timeline.COAT_END = 3, 5
Timeline.SMOKE_START = 5
Timeline.BOUNCE_START = 5
Timeline.STANCE = 7 -- final proportions between 7 and 8
Timeline.SHOCK = 8 -- the circular shockwave leaves; it reaches the full radius at 9
Timeline.LANDINGS = { 5.42, 6.89, 8.62 } -- the toes touch the ground for an instant; then again every Config.Animation.IdlePeriod, for ever

export type Growth = { chest: number, arms: number, fists: number, legs: number, scale: number }

local function smooth(a: number, b: number, t: number): number
	local x = math.clamp((t - a) / (b - a), 0, 1)
	return x * x * (3 - 2 * x)
end
Timeline.smooth = smooth

-- One muscle swelling: rises from a to b with a small overshoot, then a tremor that dies out.
local function swell(a: number, b: number, t: number, phase: number): number
	local x = smooth(a, b, t)
	local live = smooth(a, a + 0.2, t) * (1 - smooth(b, b + 0.5, t))
	return x + live * 0.045 * math.sin(t * 17 + phase) + 0.07 * math.sin(math.pi * x) * x
end

-- 0 = slim body, 1 = final proportions. Every part has its own rhythm, in two pushes: 1-3 s, then 3-7.4 s.
function Timeline.growth(t: number): Growth
	return {
		chest = 0.55 * swell(1, 2.2, t, 0) + 0.45 * swell(3.6, 5.8, t, 1),
		arms = 0.5 * swell(1.4, 2.7, t, 2) + 0.5 * swell(3.2, 6.2, t, 3),
		fists = 0.35 * swell(1.9, 3, t, 4) + 0.65 * swell(4.4, 7.4, t, 5),
		legs = 0.5 * swell(1.7, 3, t, 6) + 0.5 * swell(3.9, 6, t, 7),
		scale = 0.5 * smooth(1, 3, t) + 0.5 * smooth(3.4, 7, t),
	}
end

-- Dark coating, 0 to 1: fists and arms first, then the legs, then the markings of the chest.
function Timeline.coatArms(t: number): number
	return smooth(3, 4.4, t)
end
function Timeline.coatLegs(t: number): number
	return smooth(3.4, 4.8, t)
end
function Timeline.marks(t: number): number
	return smooth(3.8, 5, t)
end

-- Strength of each effect, 0 to 1.
function Timeline.energy(t: number): number
	return 0.25 * smooth(0.1, 1, t) + 0.25 * smooth(1, 3, t) + 0.3 * smooth(3, 4, t) + 0.2 * smooth(7, 7.8, t)
end
function Timeline.pressure(t: number): number
	return smooth(3, 4.5, t) * (1 - smooth(8.9, 9, t))
end
function Timeline.smoke(t: number): number
	return 0.6 * smooth(5, 5.8, t) + 0.4 * smooth(7, 7.8, t)
end
function Timeline.wind(t: number): number
	return smooth(5, 6, t) * (1 - smooth(8.6, 9, t))
end
function Timeline.bounce(t: number): number -- of the landings: the first hop is small, the last one comes from the height of the release
	return smooth(5, 5.3, t) * (0.6 + 0.4 * smooth(5.5, 8.6, t))
end

-- Radius of the shockwave as a share of the aura radius: 0 before 8 s, 1 at 9 s.
function Timeline.shock(t: number): number
	local x = math.clamp(t - Timeline.SHOCK, 0, 1)
	return 1 - (1 - x) ^ 1.6
end

return Timeline
