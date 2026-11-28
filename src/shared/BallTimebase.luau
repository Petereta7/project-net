--!strict
-- BallTimebase (R-072 follow-up, A-064): how far behind real time the client draws the ball. Pure (no Instance /
-- `game` access), unit-tested in Lune.
--
-- Another actor's touch (a bot or another player) reaches this client `lateness` = arrival - contact seconds after the
-- contact (Bot.VirtualLatency + replication at lag 0, ~0.1 s; more at higher lag). Drawn on the real clock, the ball has
-- already flown past the toucher's hands by then and has to catch up onto the new path (R-072: 3-47 stud catch-ups).
-- Instead the ball is drawn `delay` seconds behind (clock = now - delay) after a remote touch, so it turns at the drawn
-- contact with nothing to catch up. The delay is kept under a `limit` that keeps every touchable ball on the real clock:
--
--   * `ahead(...)` = the earliest time from now at which the (real-clock) path could be within `near` studs of a local
--     root closing on it at `closeSpeed` (|path(now + s) - root| - near <= closeSpeed x s); 0 when it is in reach now,
--     math.huge with no local character (spectating) or when it can't get there within the horizon;
--   * `behindFree(...)` = how far back from now the path stays out of reach (the drawn ball is somewhere on that
--     stretch): a ball that just flew past the player can't be drawn back inside its reach;
--   * limit = min(rate x ahead, behindFree). While the prediction holds, `ahead` falls at 1 s/s, so the drawn clock runs
--     at <= 1 + rate as the delay is removed (spread over the approach, not one burst);
--   * at adoption: delay = min(lateness, maxDelay, limit): never more than the lateness, so the drawn clock is never
--     before the new path's t0;
--   * every frame: delay = min(delay, limit), and below min(target, limit) it grows back by at most `grow` s/s
--     (target = the last remote touch's capped lateness: what the next remote touch will need), so after the ball was
--     near the local player the next remote toucher still sees it turn at its hands. The drawn clock runs at
--     >= 1 - grow (it never goes back);
--   * within `near` (every hitbox reach, checked in BallTimebase.spec) the limit is 0, so every ball the local player
--     can touch is drawn on the real clock: local hit tests and the entry times they send are exactly as before. If the
--     player closes faster than `closeSpeed` (a dive), the delay drops faster (a jump of at most the delay), never late;
--   * the local player's own predicted touch resets the delay to 0 (it is drawn where the player hit it, at once).

local BallTimebase = {}

-- The cap of a remote touch adopted `lateness` seconds after its contact (clamped to 0..maxDelay; non-finite -> 0).
function BallTimebase.cap(lateness: number, maxDelay: number): number
	if lateness ~= lateness or lateness == math.huge then
		return 0
	end
	return math.clamp(lateness, 0, math.max(maxDelay, 0))
end

-- Seconds until the path could be within `near` of `root` (closing at `closeSpeed`), sampling `posAt(s)` = the path's
-- real-clock position s seconds from now at `step` up to `horizon` seconds (beyond it -> math.huge: the caller never
-- needs more than maxDelay / rate). nil root -> math.huge. A NaN position counts as in reach (no delay).
function BallTimebase.ahead(
	posAt: (s: number) -> Vector3,
	root: Vector3?,
	near: number,
	closeSpeed: number,
	horizon: number,
	step: number
): number
	if root == nil then
		return math.huge
	end
	local s = 0
	while s <= horizon + 1e-9 do
		local gap = (posAt(s) - root).Magnitude - near
		if gap ~= gap or gap <= closeSpeed * s then
			return s
		end
		s += step
	end
	return math.huge
end

-- How far back (0..maxBack s) the path stays out of `near` of `root`: posAt(-x) is sampled at x = step, 2 step, ...,
-- maxBack; the first in-reach sample ends it (at the sample before). nil root -> maxBack. Now itself (x = 0) is
-- `ahead`'s job.
function BallTimebase.behindFree(
	posAt: (s: number) -> Vector3,
	root: Vector3?,
	near: number,
	maxBack: number,
	step: number
): number
	if root == nil or maxBack <= 0 then
		return math.max(maxBack, 0)
	end
	local ok = 0
	local x = step
	while true do
		local at = math.min(x, maxBack)
		local gap = (posAt(-at) - root).Magnitude - near
		if gap ~= gap or gap <= 0 then
			return ok
		end
		ok = at
		if at >= maxBack then
			return ok
		end
		x += step
	end
end

-- The most the delay may be this frame.
function BallTimebase.limit(ahead: number, rate: number, behindFree: number): number
	return math.max(0, math.min(rate * ahead, behindFree))
end

-- The delay to draw a newly adopted remote touch with.
function BallTimebase.adopt(lateness: number, limit: number, maxDelay: number): number
	return math.max(0, math.min(BallTimebase.cap(lateness, maxDelay), limit))
end

-- The delay for this frame, `dt` seconds after the last: above `limit` it drops to it; below min(target, limit) it
-- grows by at most grow x dt. Never negative.
function BallTimebase.step(delay: number, limit: number, target: number, grow: number, dt: number): number
	limit = math.max(0, limit)
	if delay >= limit then
		return limit
	end
	local want = math.min(target, limit)
	if delay < want then
		return math.min(want, delay + math.max(grow * dt, 0))
	end
	return math.max(0, delay)
end

return BallTimebase
