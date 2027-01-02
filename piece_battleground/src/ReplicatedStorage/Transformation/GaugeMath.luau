--!strict
-- Rules of the transformation gauge as pure functions: the server applies them, the HUD only reads them.
local Config = require(script.Parent.Config)

local GaugeMath = {}

local rules = Config.Gauge
local EMPTY = 1e-6 -- rounding errors of thousands of small steps must not add one more frame

function GaugeMath.clamp(gauge: number): number
	if gauge ~= gauge then -- NaN
		return 0
	end
	return math.clamp(gauge, 0, rules.Max)
end

-- Gauge left after dt seconds of transformation.
function GaugeMath.drain(gauge: number, dt: number): number
	local left = GaugeMath.clamp(gauge - rules.DrainPerSecond * math.max(dt, 0))
	return if left > EMPTY then left else 0
end

-- Gauge after one hit dealt or received.
function GaugeMath.regen(gauge: number): number
	return GaugeMath.clamp(gauge + rules.Max * rules.RegenShare)
end

function GaugeMath.canTransform(gauge: number): boolean
	return gauge >= rules.NeededToTransform - EMPTY
end

-- 0..1, for a bar.
function GaugeMath.share(gauge: number): number
	return GaugeMath.clamp(gauge) / rules.Max
end

-- Seconds of transformation left without any new hit.
function GaugeMath.secondsLeft(gauge: number): number
	return GaugeMath.clamp(gauge) / rules.DrainPerSecond
end

return GaugeMath
