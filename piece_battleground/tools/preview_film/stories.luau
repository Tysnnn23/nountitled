-- What happens in each film: what the hands of the player do, where he looks from, and who stands in front of him.
-- Angles in degrees around the fighter: 0 = straight ahead of him at the start (-Z), + = to his left. A camera at 0 stands right behind him.
-- A list of keys { t, a, b... } is read with a soft start and a soft stop between two keys.
local Vector3 = require("@lune/roblox").Vector3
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

-- The Kong Gun, in five takes. The seconds of a take count from the start of its attack. The one of `start` is that of the game, which goes on
-- unseen between two takes: an attack can only be used again Cooldown (6) seconds after the start of the one before.
-- spot: of the doll, 20 studs ahead of `place`. pace: 0.25 = four times slower. camera: films from there (eye, point looked at, field of
-- view), while the player keeps his own camera behind him; without it, it is the one of the player.
local STUDS = 20
local HOME, YARD = Vector3.new(0, 3, 0), Vector3.new(0, 3, 200) -- the wall stands in the yard, behind the camera of the other takes
local WALL = 20 -- studs ahead of him
local AWAY = Vector3.new(380, 3, 380)
local function side(keys: { { number } }, place: Vector3?) -- t, then where the camera looks (height, studs ahead) and where it stands (degrees from behind, towards his right, height, distance), field of view
	return function(t: number): (Vector3, Vector3, number)
		local high, ahead, angle, tall, away, fov = Stories.read(keys, t)
		local focus = (place or HOME) + Vector3.new(0, high - 3, -ahead)
		local eye = focus + Vector3.new(math.sin(math.rad(angle)) * away, tall - high, math.cos(math.rad(angle)) * away)
		return eye, focus, fov
	end
end
local FLANK = side({ -- his left side, where the arm is: he flies to the left of the picture, as in the video
	{ 0.38, 5.2, 2.5, -84, 5.6, 20, 43 },
	{ 0.74, 4.5, 15, -92, 5, 21, 46 },
	{ 0.86, 4.5, 15, -92, 5, 21, 46 },
	{ 1.4, 4.8, 15, -88, 6, 24, 48 },
})
-- The eyes of the player: he looks at the enemy, aims, strikes, and does not touch his camera any more: what it shows of the blow is what CameraRig
-- does by itself. t, yaw, pitch, zoom
local EYES = { { -0.75, 42, -15, 12.5 }, { -0.08, 0, -17, 12.5 } }
local BEHIND = { { 0, 0, -17, 12.5 } } -- he strikes where the camera looks
local function press(t: number)
	return t >= 0 and t < 0.2
end

function Stories.kong(setting)
	local takes = {
		{ start = 4, from = -0.75, to = 2.3, caption = "Kong Gun", eyes = EYES },
		{ start = 10.5, from = -0.35, to = 2, caption = "De côté", camera = FLANK },
		{ start = 17, from = 0.3, to = 1, pace = 0.25, caption = "Ralenti", camera = FLANK },
		{ start = 24.5, from = -1.3, to = 1.8, caption = "Enchaîné après les coups", clicks = -1.05, picks = -0.1, camera = side({
			{ -1, 4.8, 4, -44, 8.5, 19, 50 },
			{ 0.45, 4.8, 7, -50, 8, 19, 50 },
			{ 0.8, 4.6, 12, -54, 7.5, 20, 54 },
			{ 1.8, 4.6, 14, -42, 8, 22, 54 },
		}) },
		{ start = 31, from = -0.35, to = 2, caption = "Contre un mur", place = YARD, spot = AWAY, camera = side({
			{ 0.4, 5, 4, -46, 9, 19, 50 },
			{ 0.74, 4.8, 16, -58, 8, 20, 52 },
			{ 1, 4.8, 16, -58, 8, 20, 52 },
			{ 2, 5, 15, -48, 9, 24, 52 },
		}, YARD) },
	}
	local length, captions = 0, {}
	for _, take in takes do
		take.pace, take.place = take.pace or 1, take.place or HOME
		take.spot = take.spot or take.place - Vector3.zAxis * (if take.clicks then 9 else STUDS)
		local lasts = (take.to - take.from) / take.pace
		table.insert(captions, { length, length + lasts, take.caption })
		length += lasts
	end
	local posts = {}
	for i = 0, 8 do
		table.insert(posts, { 15, 8 - 14 * i }) -- none between him and the cameras that stand on his left
		table.insert(posts, { -34, 1 - 14 * i })
	end
	local function takeAt(t: number)
		for i = #takes, 2, -1 do
			if t >= takes[i].start + takes[i].from - 1 then
				return takes[i]
			end
		end
		return takes[1]
	end
	return {
		length = length,
		age = 60,
		takes = takes,
		settle = 2.6, -- seconds unseen before each take, once everybody is at his place
		wall = { z = YARD.Z - WALL, half = 13, top = 15 },
		posts = posts,
		shirt = { 0.05, 0.55, 0.30 }, -- of the doll: seen from far, and behind the smoke
		hands = function(t: number)
			local take = takeAt(t)
			local since = t - take.start
			local hands = table.clone(STAND)
			hands.clicks = take.clicks ~= nil and since >= take.clicks and since < take.clicks + 0.9 -- held down
			hands.picks = press(since - (take.picks or 0)) -- the tool of the inventory bar
			return hands
		end,
		view = function(t: number)
			local take = takeAt(t)
			local yaw, pitch, zoom = Stories.read(take.eyes or BEHIND, t - take.start)
			return yaw + setting("YAW", 0), pitch + setting("PITCH", 0), zoom + setting("ZOOM", 0)
		end,
		captions = captions,
	}
end

return Stories
