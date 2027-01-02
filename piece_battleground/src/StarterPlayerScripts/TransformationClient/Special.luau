--!strict
-- The special attacks on the side of the player who asks for them, ahead of the server. Pure: every time is given.
-- One at a time. It is shown in the instant it is asked for; then the server says when it really started, or nothing at
-- all: it was refused. When the server takes its answer back before the end, the attack was interrupted.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)

local Special = {}
Special.__index = Special

export type Camera = {
	Back: number,
	Narrow: number,
	Forward: number,
	Wide: number,
	Return: number,
	Aside: number,
	Up: number,
	Stay: number,
	Home: number,
}
export type Rules = {
	Name: string,
	Order: number,
	Cooldown: number,
	Launch: number,
	At: number,
	Length: number,
	Settle: number,
	Dash: number,
	Gap: number,
	Box: Vector3,
	HitKick: number,
	Stand: number,
	Camera: Camera,
}
type Asked = { id: string, at: number, isDropped: boolean } -- isDropped: stopped here before the answer came
type Fields = {
	id: string?, -- the one that is shown now
	start: number, -- when it started here, in server time
	free: number, -- when he may strike again: the end of the attack, even if it was interrupted
	asked: Asked?, -- the last one that was sent, until its answer
	sureStart: number?, -- when it started there; nil: not confirmed, or taken back
	round: number, -- seconds that the last answer took, both ways
	guess: { [string]: number }, -- when each one can be used again, as far as this client can tell
}
export type Special = typeof(setmetatable({} :: Fields, Special))
-- What an answer changes: "Started" one that is not shown here, "Moved" to a later moment, "Stopped" before its end.
export type Change = "Started" | "Moved" | "Stopped"

local EARLY = 0.1 -- seconds: error allowed between the clock of the server and the one of this client
local LATE = 0.2 -- an attack that starts there this much later than the distance explains is shown later here too
local PATIENCE = 0.35 -- an answer that is later than usual by more than this will not come: refused

Special.rules = (Config.Attacks :: any) :: { [string]: Rules }
Special.ids = {} :: { string } -- by Order
for id in Special.rules do
	table.insert(Special.ids, id)
end
table.sort(Special.ids, function(a: string, b: string): boolean
	return Special.rules[a].Order < Special.rules[b].Order
end)

function Special.new(): Special
	return setmetatable({
		id = nil :: string?,
		start = -math.huge,
		free = -math.huge,
		asked = nil :: Asked?,
		sureStart = nil :: number?,
		round = 0,
		guess = {},
	} :: Fields, Special)
end

-- The one that runs at this moment, if any.
function Special.Now(self: Special, now: number): Rules?
	local rules = if self.id then Special.rules[self.id] else nil
	return if rules and now - self.start < rules.Length then rules else nil
end

-- Seconds before it can be used again; ready: what the server has written, if anything.
function Special.Left(self: Special, id: string, now: number, ready: unknown): number
	local known = if typeof(ready) == "number" then ready else -math.huge
	return math.max(known - now, (self.guess[id] or -math.huge) - now, 0)
end

-- Starts now; it has to be sent.
function Special.Begin(self: Special, id: string, now: number)
	local rules = Special.rules[id]
	self.id, self.start, self.sureStart = id, now, nil
	self.asked = { id = id, at = now, isDropped = false }
	self.free, self.guess[id] = now + rules.Length, now + rules.Cooldown
end

-- He cannot go on: locked, thrown, dead, seated, himself again. True when something was running.
function Special.Stop(self: Special, now: number): boolean
	local wasRunning = self:Now(now) ~= nil
	self.id = nil
	if self.asked then
		self.asked.isDropped = true
	end
	return wasRunning
end

-- The attributes of the server have changed; nil: nothing runs there any more.
function Special.Confirm(self: Special, id: string?, start: number?, now: number): Change?
	local rules = if id then Special.rules[id] else nil
	if not id or not start or not rules then
		local sure = self.sureStart
		self.sureStart = nil
		local shown = self:Now(now)
		if not sure or not shown or now >= sure + shown.Length - EARLY then
			return nil
		end
		self.id = nil
		return "Stopped"
	end
	self.guess[id] = start + rules.Cooldown
	self.sureStart = start
	local asked = self.asked
	local isMine = asked ~= nil and asked.id == id and start > asked.at - EARLY
	if asked and asked.id == id then
		self.asked = nil -- even when it is another one that started: this one has to rest now, no other answer will come
	end
	if asked and isMine then
		self.round = math.clamp(now - asked.at, 0, 1)
		if asked.isDropped then
			return nil
		end
		if self.id == id then
			local late = (start - asked.at) - math.max(now - start, 0) -- the way there takes as long as the way back
			if late < LATE or now - self.start > rules.Launch then
				return nil
			end
			self.start += late
			self.free = self.start + rules.Length
			return "Moved"
		end
	end
	if now - start >= rules.Length then
		return nil
	end
	self.id, self.start, self.free = id, start, start + rules.Length -- given up too soon, or not asked for: at its true age
	return "Started"
end

-- Every frame. ping: seconds, there and back. True when the server has refused: what is shown has to stop.
function Special.Refused(self: Special, now: number, ping: number): boolean
	local asked = self.asked
	if not asked or now - asked.at < math.max(ping, self.round) + PATIENCE then
		return false
	end
	self.guess[asked.id] = nil -- nothing started there: no rest is due, even when it was stopped here first
	if asked.isDropped or self.id ~= asked.id then
		return false
	end
	self.id, self.free = nil, -math.huge
	return true
end

return Special
