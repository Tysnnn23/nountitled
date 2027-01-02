-- What happens in each film: what the hands of the player do, where he looks from, and who stands in front of him.
-- Angles in degrees around the fighter: 0 = straight ahead of him at the start (-Z), + = to his left. A camera at 0 stands right behind him.
-- A list of keys { t, a, b... } is read with a soft start and a soft stop between two keys.
local STAND = { heading = 0, speed = 0, faces = false, jumps = false, clicks = false }

local Stories = {}

function Stories.read(keys: { { number } }, t: number): ...number
	local before, after = keys[1], keys[1]
	for _, key in keys do
		if key[1] <= t then
			before = key
		end
		after = key
		if key[1] > t then
			break
		end
	end
	local x = math.clamp((t - before[1]) / math.max(after[1] - before[1], 1e-6), 0, 1)
	x = x * x * (3 - 2 * x)
	local out = {}
	for i = 2, #before do
		out[i - 1] = before[i] + (after[i] - before[i]) * x
	end
	return unpack(out)
end

-- The transformation, seen by the one who asks for it, then the hovering stance. setting(name, default): an environment variable.
function Stories.transformation(setting)
	return {
		length = 13.5, -- 9 s, then three touches of the ground
		age = 0, -- seconds since the start of the transformation, at the first picture
		before = 10 / 60, -- seconds played before the first picture
		hands = function()
			return STAND
		end,
		view = function() -- the player's own camera, under the one of CameraRig.luau: yaw, pitch, zoom
			return setting("YAW", 25), setting("PITCH", -15), setting("ZOOM", 12.5)
		end,
		captions = {},
		-- enemies caught by the aura: distance, angle
		locked = { { 14, 62 }, { 28, 12 } },
	}
end

-- Once transformed: what he does all day.
local SLOW, RUN, SIDE, LEAP, FIGHT, CHASE, CLASH, END = 4.5, 6.7, 10.2, 13.7, 15.5, 17.55, 19.3, 22.3
local AIM = 18 -- a fighter who stands turns to where the player looks when he hits
local MOVES = { -- from, speed, heading (a list of keys when it turns), keeps facing straight ahead
	{ 0, 0, 0 },
	{ SLOW, 7, 0 },
	{ RUN, 16, { { RUN, 0 }, { RUN + 1.1, -34 }, { RUN + 2.6, 24 }, { SIDE - 0.3, 0 } } },
	{ SIDE - 0.25, 0, 0 },
	{ SIDE + 0.1, 16, -90, true },
	{ SIDE + 1.1, 16, 90, true },
	{ SIDE + 2.1, 16, 180, true },
	{ SIDE + 2.9, 0, 0, true },
	{ LEAP - 0.3, 16, 0 }, -- a running jump, 0.54 s in the air
	{ LEAP + 0.85, 0, 0 },
	{ CHASE, 16, AIM },
	{ END - 0.9, 0, 0 },
}
local VIEWS = { -- t, yaw, pitch, zoom
	{ 0, 205, 1, 10.5 },
	{ 2.3, 192, 1, 10 },
	{ SLOW + 0.2, 32, -12, 10 },
	{ RUN, 26, -13, 10 },
	{ RUN + 1.3, 6, -14, 10.5 },
	{ RUN + 2.8, 28, -14, 10.5 },
	{ SIDE + 0.2, 14, -14, 10.5 },
	{ SIDE + 2.9, 16, -13, 10.5 },
	{ LEAP + 0.3, 34, -9, 11.5 },
	{ FIGHT - 0.1, AIM, -18, 10 },
	{ CHASE, AIM, -18, 10 },
	{ CLASH, AIM + 36, -12, 10.5 },
	{ END, AIM + 46, -11, 10 },
}

function Stories.demo(setting)
	return {
		length = END,
		age = 60,
		before = 4.05, -- so that he touches the ground a little after the first second
		hands = function(t: number)
			local move = MOVES[1]
			for _, one in MOVES do
				if one[1] <= t then
					move = one
				end
			end
			local heading = move[3]
			return {
				speed = move[2],
				heading = if type(heading) == "table" then (Stories.read(heading, t)) else heading,
				faces = move[4] == true,
				jumps = t >= LEAP and t < LEAP + 0.1,
				clicks = t >= FIGHT and t < FIGHT + 1.5 or t >= CLASH and t < CLASH + 1.5, -- held down: the series goes on by itself
			}
		end,
		view = function(t: number)
			return Stories.read(VIEWS, t)
		end,
		captions = {
			{ 0.3, SLOW - 0.1, "En attente" },
			{ SLOW, RUN - 0.1, "Déplacement lent" },
			{ RUN, SIDE - 0.2, "Course" },
			{ SIDE, LEAP - 0.4, "Côté / arrière" },
			{ LEAP - 0.2, FIGHT - 0.4, "Saut" },
			{ FIGHT - 0.2, END, "Coups de base : clic gauche" },
		},
		-- training dummies: distance and side, from the place where he starts to hit, in the direction where he will look
		fightAt = FIGHT,
		aim = AIM,
		dummies = { { 7.6, -3 }, { 8.2, 3.2 } },
	}
end

return Stories
