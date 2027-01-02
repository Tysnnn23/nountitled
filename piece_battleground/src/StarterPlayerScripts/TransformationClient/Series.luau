--!strict
-- The series of the basic attack on the side of the player who strikes, ahead of the server. Pure: every time is given.
-- The rules are those of the server (Config.Strike). Each hit sent waits for the one the server really started: when a
-- hit is refused there, or starts the series again, the next one here has the same number as the next one there.
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage:WaitForChild("Transformation").Config)

local Series = {}
Series.__index = Series

type Sent = { index: number, start: number, isCut: boolean? } -- isCut: another attack has ended the series since
type Fields = {
	index: number, -- the last hit shown here, 0 = none
	start: number, -- when it started here, in server time
	isKept: boolean, -- a click waits for the end of the hit
	waiting: { Sent }, -- sent, not confirmed yet
	sureIndex: number, -- the last hit that the server has confirmed, 0 when its series is over
	sureStart: number,
	back: number?, -- seconds that the last answer took to come
	skew: number, -- how much longer the way there is than the way back, the error of the clock included
}
export type Series = typeof(setmetatable({} :: Fields, Series))

local rules = Config.Strike
local EARLY = 0.1 -- seconds: error allowed between the clock of the server and the one of this client
local SAME_NUMBER = 0.1 -- an answer with the number that was expected may be this much further from the expected moment
local PATIENCE = 0.25 -- an answer that is later than usual by more than this will not come: refused
local LEARN = 0.5
local FORGET = 3

function Series.new(): Series
	return setmetatable({
		index = 0,
		start = -math.huge,
		isKept = false,
		waiting = {},
		sureIndex = 0,
		sureStart = -math.huge,
		back = nil :: number?,
		skew = 0,
	} :: Fields, Series)
end

local function readyAfter(index: number, start: number): number -- when another hit may follow
	local hit = rules.Hits[index]
	if not hit then
		return -math.huge
	end
	return start + hit.Length + (if index == #rules.Hits then rules.Rest else 0)
end

local function following(index: number, start: number, at: number): number -- number of a hit that starts at this time
	return if at > readyAfter(index, start) + rules.Window then 1 else index % #rules.Hits + 1
end

local function there(self: Series): number -- seconds for a click to arrive
	return math.max((self.back or 0) + self.skew, 0)
end

-- The last hit of the server as far as this client can tell: the confirmed one, then those on their way.
local function guess(self: Series, now: number): (number, number)
	local index, start, delay = self.sureIndex, self.sureStart, there(self)
	local latest = if self.back then self.back + delay + PATIENCE else FORGET / 2
	for _, sent in self.waiting do
		if now - sent.start < latest and not sent.isCut then
			index, start = following(index, start, sent.start + delay), sent.start + delay
		end
	end
	return index, start
end

local function readyAt(self: Series, now: number): number
	local index, start = guess(self, now)
	if index == self.index then
		return readyAfter(self.index, self.start)
	end
	local shown = rules.Hits[self.index]
	local isOver = if shown then self.start + shown.Length else -math.huge
	return math.max(isOver, readyAfter(index, start) - there(self))
end

-- A click. False when it comes too early to count.
function Series.Ask(self: Series, now: number): boolean
	if now < readyAt(self, now) - rules.Buffer then
		return false
	end
	self.isKept = true
	return true
end

-- Starts the next hit if one is wanted and the last one is over. True when a hit starts now: it has to be sent.
function Series.Next(self: Series, now: number, isHeld: boolean): boolean
	if not (self.isKept or isHeld) or now < readyAt(self, now) then
		return false
	end
	local index, start = guess(self, now)
	self.index, self.start, self.isKept = following(index, start, now + there(self)), now, false
	table.insert(self.waiting, { index = self.index, start = now })
	return true
end

-- When the blow of the last hit is out: another attack may follow it from then on.
function Series.BlowAt(self: Series): number
	local hit = rules.Hits[self.index]
	return if hit then self.start + hit.At else -math.huge
end

-- Another attack begins: this series is over, and the next hit is the first of a new one.
function Series.Cut(self: Series)
	self.index, self.sureIndex, self.isKept = 0, 0, false
	for _, sent in self.waiting do
		sent.isCut = true
	end
end

-- The attributes of the server have changed; nil: its series is over, or was interrupted. Its answer belongs to the hit
-- that was sent as long before it as the answer took to come back. True for a hit that this client did not ask for.
function Series.Confirm(self: Series, index: number?, start: number?, now: number): boolean
	while self.waiting[1] and now - self.waiting[1].start > FORGET do
		table.remove(self.waiting, 1)
	end
	if not index or not start then
		self.sureIndex = 0
		return false
	end
	self.sureIndex, self.sureStart = index, start
	local back = math.clamp(now - start, 0, 1)
	self.back = back
	local only = self.waiting[1]
	if only and #self.waiting == 1 and only.start < start + EARLY then -- no doubt about this one
		self.skew += (math.clamp(start - only.start - back, -0.5, 0.5) - self.skew) * LEARN
	end
	local best, least = 0, math.huge
	for i, sent in self.waiting do
		if sent.start > start + EARLY then
			break
		end
		local gap = math.abs(start - sent.start - there(self)) + (if sent.index == index then 0 else SAME_NUMBER)
		if gap < least then
			best, least = i, gap
		end
	end
	if best > 0 and self.waiting[best].isCut then
		self.sureIndex = 0
	end
	for _ = 1, best do
		table.remove(self.waiting, 1)
	end
	if best > 0 or now - self.start < FORGET then
		return false
	end
	self.index, self.start = index, start
	return true
end

return Series
