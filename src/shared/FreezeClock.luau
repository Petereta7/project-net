--!strict
-- FreezeClock (T-067, GDD 3.12b Stillpoint): maps real time to "game time" across world freezes. Pure: no Instance /
-- `game` access, so it loads in Lune.
--
-- Game time = real time minus every frozen interval before it. While a freeze runs, game time stands still at the
-- freeze's start, so anything driven by game time (the ball's trajectory, stamina / Zone / cooldown / rally timers,
-- the lag-compensation history) pauses for the freeze and carries on afterwards without a jump: a trajectory issued
-- before the freeze is evaluated at the same game times, only later in real time.
--
-- A freeze is [start, stop) in real time, never longer than its `untilT` (a freeze whose finish comes late still ends
-- at untilT for the clock, so a late Heartbeat can't stretch it). Only one freeze at a time: begin() refuses a nested
-- freeze ("frozen") and one starting at or before the previous one's stop ("overlap", back-to-back).
--
--     local c = FreezeClock.new()
--     FreezeClock.begin(c, 10, 12)  -- frozen from real 10 until (at most) real 12
--     FreezeClock.shift(c, 11)      --> 10   (game time stands still)
--     FreezeClock.finish(c, 11.5)   --> 1.5  (frozen duration)
--     FreezeClock.shift(c, 13)      --> 11.5
--     FreezeClock.toReal(c, 11.5)   --> 13

export type Freeze = {
	start: number, -- real time the freeze began
	untilT: number, -- real time it ends at the latest
	stop: number?, -- real time it ended (nil while running)
	-- R-038 (A-110 §4): game seconds between the press that started it and its game instant (0 = none). Game times in
	-- [instant - lead, instant] count as inside the freeze (insideFreeze): a request read after the press but before
	-- the freeze reached its client was judged against a path the freeze re-issued.
	lead: number,
}

export type Clock = {
	freezes: { Freeze }, -- in order; only the last may be running
}

local FreezeClock = {}

-- Game times closer than this to a freeze's game instant count as inside it (a frozen client clock returns exactly
-- that instant; float noise from the subtraction stays far below this).
FreezeClock.Epsilon = 1e-6

function FreezeClock.new(): Clock
	return { freezes = {} }
end

-- Real end of a freeze as the clock sees it at real time t: its stop, or (still running) min(t, untilT).
local function endAt(f: Freeze, t: number): number
	if f.stop then
		return f.stop
	end
	return math.clamp(t, f.start, f.untilT)
end

-- The running freeze (begun, not finished), or nil.
function FreezeClock.active(c: Clock): Freeze?
	local last = c.freezes[#c.freezes]
	if last and last.stop == nil then
		return last
	end
	return nil
end

-- Is the world frozen at real time t? (A running freeze past its untilT is over for the clock.)
function FreezeClock.isFrozen(c: Clock, t: number): boolean
	local f = FreezeClock.active(c)
	return f ~= nil and t >= f.start and t < f.untilT
end

-- Start a freeze at real time t lasting until untilT at the latest. Returns (true) or (false, reason):
-- "frozen" (one is running), "overlap" (t at or before the previous freeze's end), "bad_until" (untilT <= t or not finite).
-- R-038: `lead` (default 0, clamped >= 0) = game seconds from the press to the freeze's instant (see Freeze.lead).
function FreezeClock.begin(c: Clock, t: number, untilT: number, lead: number?): (boolean, string?)
	if FreezeClock.active(c) then
		return false, "frozen"
	end
	if not (untilT > t) or untilT == math.huge then
		return false, "bad_until"
	end
	local last = c.freezes[#c.freezes]
	if last and t <= endAt(last, t) then
		return false, "overlap"
	end
	local l = lead or 0
	table.insert(c.freezes, { start = t, untilT = untilT, lead = if l == l and l > 0 then l else 0 })
	return true, nil
end

-- End the running freeze at real time t (clamped into [start, untilT]). Returns its frozen duration, nil if none runs.
function FreezeClock.finish(c: Clock, t: number): number?
	local f = FreezeClock.active(c)
	if not f then
		return nil
	end
	local stop = math.clamp(t, f.start, f.untilT)
	f.stop = stop
	return stop - f.start
end

-- R-246: end the running freeze at real time `atReal` (the Stillpoint pick's click) as seen at real time `now`: a
-- missing / non-finite `atReal` -> now (today's end at receipt); one in the future -> now; one before the freeze's start
-- -> the start (finish's clamp, as is one past untilT). Returns (frozen duration, real stop), (nil, nil) if none runs.
function FreezeClock.finishAt(c: Clock, atReal: number?, now: number): (number?, number?)
	local f = FreezeClock.active(c)
	if not f then
		return nil, nil
	end
	local t = if atReal
			and atReal == atReal
			and atReal ~= math.huge
			and atReal ~= -math.huge
		then math.min(atReal, now)
		else now
	local duration = FreezeClock.finish(c, t)
	return duration, f.stop
end

-- R-246: real start of the running freeze, nil when none runs.
function FreezeClock.startedAt(c: Clock): number?
	local f = FreezeClock.active(c)
	return if f then f.start else nil
end

-- Frozen real time inside [a, b] (a <= b), as the clock sees it at real time b.
function FreezeClock.frozenBetween(c: Clock, a: number, b: number): number
	local total = 0
	for _, f in c.freezes do
		local lo = math.max(a, f.start)
		local hi = math.min(b, endAt(f, b))
		if hi > lo then
			total += hi - lo
		end
	end
	return total
end

-- Total frozen time of finished freezes.
function FreezeClock.totalFinished(c: Clock): number
	local total = 0
	for _, f in c.freezes do
		if f.stop then
			total += f.stop - f.start
		end
	end
	return total
end

-- Real time t -> game time (t minus every frozen interval before it).
-- T-083 (found by the 6v6 bot match): inside a freeze this returns the freeze's game instant exactly
-- (start - frozen time before it). Computing t - (before + (t - start)) instead came out 1 ulp below the instant
-- the frame before the freeze saw, so game time stepped back by 1e-14 s.
function FreezeClock.shift(c: Clock, t: number): number
	local total = 0
	for _, f in c.freezes do
		if f.start < t then
			local stop = endAt(f, t)
			if t <= stop then
				return f.start - total
			end
			total += stop - f.start
		end
	end
	return t - total
end

-- Game time g -> the earliest real time with that game time (a freeze's game instant maps to its start).
function FreezeClock.toReal(c: Clock, g: number): number
	local total = 0
	for _, f in c.freezes do
		local instant = f.start - total -- game time the freeze holds
		if g <= instant then
			break
		end
		total += endAt(f, math.huge) - f.start
	end
	return g + total
end

-- Game time each freeze held (its start in game time), in order.
function FreezeClock.instants(c: Clock): { number }
	local out = {}
	local total = 0
	for _, f in c.freezes do
		table.insert(out, f.start - total)
		total += endAt(f, math.huge) - f.start
	end
	return out
end

-- T-067: is game time g inside a freeze? A frozen clock reads exactly the freeze's instant, so a touch time equal to
-- one (within Epsilon) was taken while frozen and is rejected. R-038: so is a time in [instant - lead, instant] (read
-- between the hitter's press and the freeze's start; the live path was re-issued shifted by the lead).
function FreezeClock.insideFreeze(c: Clock, g: number): boolean
	local instants = FreezeClock.instants(c)
	for i, instant in instants do
		if g < instant + FreezeClock.Epsilon and g > instant - c.freezes[i].lead - FreezeClock.Epsilon then
			return true
		end
	end
	return false
end

-- T-067: the replicated clock state as text "total,start,untilT" with full double precision (GameClock's Workspace
-- attribute). Not a Vector3: its components are float32, ~128 s of precision at server times around 1.8e9.
function FreezeClock.encode(total: number, start: number, untilT: number): string
	return string.format("%.6f,%.6f,%.6f", total, start, untilT)
end

-- Inverse of encode; (nil, nil, nil) for anything malformed.
function FreezeClock.decode(text: unknown): (number?, number?, number?)
	if type(text) ~= "string" then
		return nil, nil, nil
	end
	local a, b, c = string.match(text, "^([^,]+),([^,]+),([^,]+)$")
	return tonumber(a), tonumber(b), tonumber(c)
end

return FreezeClock
