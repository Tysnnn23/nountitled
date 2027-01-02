--!strict
-- From the raw velocity of a root part to the calm values the fighter's body reads. Pure, the same for every player.
local Motion = {}

export type Motion = { speed: number, forward: number, right: number, vertical: number, grounded: boolean }
export type Filter = { forward: number, right: number, vertical: number, air: number, out: Motion }

local RUN_DELAY, FALL_DELAY = 0.09, 0.05 -- seconds to follow about two thirds of a change
local STILL = 0.15 -- studs/s under which the character stands still
local FASTEST = 400 -- a teleport is not a speed
local COYOTE = 0.08 -- seconds without ground before the body starts to fall: steps and gaps stay a run
local LEAVING = 20 -- studs/s upward: a jump, seen at once

function Motion.new(): Filter
	return {
		forward = 0,
		right = 0,
		vertical = 0,
		air = 0,
		out = { speed = 0, forward = 0, right = 0, vertical = 0, grounded = true },
	}
end

-- velocity: studs/s in the character's own axes (right +X, up +Y, forward -Z). The returned table is reused.
function Motion.step(filter: Filter, velocity: Vector3, onGround: boolean, dt: number): Motion
	local out = filter.out
	local size = velocity.Magnitude
	if dt <= 0 or size ~= size then -- NaN
		return out
	end
	if size > FASTEST then
		velocity *= FASTEST / size
	end
	local run, fall = 1 - math.exp(-dt / RUN_DELAY), 1 - math.exp(-dt / FALL_DELAY)
	filter.forward += (-velocity.Z - filter.forward) * run
	filter.right += (velocity.X - filter.right) * run
	filter.vertical += (velocity.Y - filter.vertical) * fall

	if velocity.Y > LEAVING then
		filter.air = math.max(filter.air, COYOTE)
	elseif onGround then
		filter.air = 0
	else
		filter.air += dt
	end
	local speed = math.sqrt(filter.forward ^ 2 + filter.right ^ 2)
	local moves = speed > STILL
	out.speed = if moves then speed else 0
	out.forward = if moves then filter.forward else 0
	out.right = if moves then filter.right else 0
	out.vertical = filter.vertical
	out.grounded = filter.air < COYOTE
	return out
end

return Motion
