--!strict
-- T-086 spec 2: ReplayClock — the playback clock of a ReplayTrack. Pure.
--
-- State {k, frac, speed, playing}: the shown moment is between frame k and k + 1 at `frac` (0..1) of the REAL time gap
-- between them. advance(dt) moves along real time (× speed), so a Stillpoint freeze (gameT flat, realT moving) plays at
-- real time: the picture holds as long as it held live. view() returns the frame pair + blend for interpolation (lerp
-- positions, slerp rotations, lerp gameT).
--
-- Rules: paused or stepping → frac = 0, so a stepped / paused frame shows the recorded sample exactly. Both ends clamp;
-- reaching the end stops playback. Speeds come from Config.Replay.Speeds (setSpeed snaps to the nearest one).

local Config = require("./Config")

local ReplayClock = {}

export type Clock = {
	k: number,
	frac: number,
	speed: number,
	playing: boolean,
	realT: { number },
	gameT: { number },
	touches: { number }, -- sorted frame indexes of touch events (timeline markers, next / previous touch)
}

-- `realT` / `gameT`: per-frame times (Track:realTimes() / :gameTimes()); `touches`: Track:touchFrames().
function ReplayClock.new(realT: { number }, gameT: { number }, touches: { number }?): Clock
	assert(#realT == #gameT, "ReplayClock.new: realT / gameT length mismatch")
	return {
		k = if #realT > 0 then 1 else 0,
		frac = 0,
		speed = 1,
		playing = false,
		realT = realT,
		gameT = gameT,
		touches = touches or {},
	}
end

local function count(c: Clock): number
	return #c.realT
end

-- Real time of the shown moment.
function ReplayClock.realNow(c: Clock): number
	local n = count(c)
	if n == 0 then
		return 0
	end
	local k = c.k
	if c.frac <= 0 or k >= n then
		return c.realT[k]
	end
	return c.realT[k] + (c.realT[k + 1] - c.realT[k]) * c.frac
end

-- (k0, k1, alpha, gameT): interpolate frame k0 → k1 by alpha; gameT is the lerped game time.
function ReplayClock.view(c: Clock): (number, number, number, number)
	local n = count(c)
	if n == 0 then
		return 0, 0, 0, 0
	end
	local k = c.k
	if c.frac <= 0 or k >= n then
		return k, k, 0, c.gameT[k]
	end
	local g = c.gameT[k] + (c.gameT[k + 1] - c.gameT[k]) * c.frac
	return k, k + 1, c.frac, g
end

-- Puts the clock at real time t (clamped to the track). keepFrac false → frac = 0 (the frame at or before t).
local function seekReal(c: Clock, t: number, keepFrac: boolean)
	local n = count(c)
	if n == 0 then
		return
	end
	local rt = c.realT
	if t <= rt[1] then
		c.k, c.frac = 1, 0
		return
	end
	if t >= rt[n] then
		c.k, c.frac = n, 0
		return
	end
	local lo, hi = 1, n
	while lo < hi do
		local mid = (lo + hi + 1) // 2
		if rt[mid] <= t then
			lo = mid
		else
			hi = mid - 1
		end
	end
	c.k = lo
	local gap = rt[lo + 1] - rt[lo]
	c.frac = if keepFrac and gap > 0 then math.clamp((t - rt[lo]) / gap, 0, 1) else 0
	if c.frac >= 1 then
		c.k, c.frac = lo + 1, 0
	end
end

function ReplayClock.play(c: Clock)
	if count(c) == 0 then
		return
	end
	if c.k >= count(c) then
		c.k, c.frac = 1, 0 -- play at the end restarts
	end
	c.playing = true
end

function ReplayClock.pause(c: Clock)
	c.playing = false
	c.frac = 0
end

-- Snaps to the nearest Config.Replay.Speeds entry.
function ReplayClock.setSpeed(c: Clock, speed: number)
	local best, bestD = 1, math.huge
	for _, s in Config.Replay.Speeds do
		local d = math.abs(s - speed)
		if d < bestD then
			best, bestD = s, d
		end
	end
	c.speed = best
end

-- Moves the playing clock by dt real seconds × speed. Paused: no change. Reaching the last frame stops playback there.
function ReplayClock.advance(c: Clock, dt: number)
	if not c.playing or count(c) == 0 or dt ~= dt or dt <= 0 then
		return
	end
	local t = ReplayClock.realNow(c) + dt * c.speed
	seekReal(c, t, true)
	if c.k >= count(c) then
		c.k, c.frac, c.playing = count(c), 0, false
	end
end

-- One recorded frame forward / back (pauses; frac = 0).
function ReplayClock.step(c: Clock, dir: number)
	local n = count(c)
	if n == 0 then
		return
	end
	c.playing = false
	local base = c.k
	if dir < 0 and c.frac > 0 then
		base += 1 -- between k and k + 1: one back is k itself
	end
	c.frac = 0
	c.k = math.clamp(base + (if dir < 0 then -1 else 1), 1, n)
end

-- Jump to real time t (the timeline). Paused → the frame at or before t, exactly; playing → the exact moment.
function ReplayClock.scrubToReal(c: Clock, t: number)
	if t ~= t then
		return
	end
	seekReal(c, t, c.playing)
end

-- Next / previous touch marker (frac = 0 on the touch frame). No touch in that direction → no change.
function ReplayClock.toNextTouch(c: Clock)
	for _, k in c.touches do
		if k > c.k then
			c.k, c.frac = math.min(k, count(c)), 0
			return
		end
	end
end

function ReplayClock.toPrevTouch(c: Clock)
	local cur = c.k
	if c.frac > 0 then
		cur += 1 -- between frames: the touch on frame k counts as "before"
	end
	for i = #c.touches, 1, -1 do
		local k = c.touches[i]
		if k < cur then
			c.k, c.frac = math.max(k, 1), 0
			return
		end
	end
end

return ReplayClock
