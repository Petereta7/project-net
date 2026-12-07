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
--   * T-203 part 2 (A-195 (a) + addendum): `near` may be a function of s, the per-frame own reach at the ball's speed
--     there (`BallTimebase.near`): MaxReach (every local hit test's inflated extent, from Config / Tune) + the ball
--     radius + one 30 fps frame of the ball (|v| / 30 + gravity) + one 30 fps frame of us (SprintSpeed / 30), capped at
--     Ball.RemoteDrawNear (18: never larger than before, so nothing exact before is delayed now). A slower ball gets a
--     smaller near, so a remote receiver ~19+ studs from us sees the ball meet its forearms. Class F: the 1/30 frame is
--     the assumption (as before, the 18 cap included it); below ~22 fps a 150 studs/s ball can step past the margin
--     in one frame, as it could before;
--   * the local player's own predicted touch resets the delay to 0 (it is drawn where the player hit it, at once).

local BallTimebase = {}

-- `near` for ahead / behindFree: a fixed distance, or the distance at s seconds from now (s < 0: behind now).
export type Near = number | (s: number) -> number

local function nearAt(near: Near, s: number): number
	if type(near) == "number" then
		return near
	end
	return (near :: (s: number) -> number)(s)
end

-- T-203 part 2: a dotted-path reader over a Config-shaped table ("Receive.BoxSize.Width" -> number); a missing or
-- non-number value reads 0.
function BallTimebase.configReader(cfg: any): (path: string) -> number
	return function(path: string): number
		local v = cfg
		for key in string.gmatch(path, "[^%.]+") do
			if type(v) ~= "table" then
				return 0
			end
			v = v[key]
		end
		return if type(v) == "number" then v else 0
	end
end

-- T-203 part 2 (A-195 addendum 2): the largest distance from the local root at which any local hit test can take the
-- ball's centre: per kind, |offsets| summed (forward + up / down + side, as BallTimebase.spec always computed it) +
-- the shape's half-diagonal (Box) or radius (Sphere, Shape >= 0.5) x Zone.HitboxMultiplier x
-- Techniques.WideGuardHitboxMultiplier, + TouchMath.touchGrowth ((Ball.Diameter - Ball.TouchRefDiameter) / 2, >= 0).
-- `get` reads a Config / Tune path. Net.HitTolerance is the server's allowance, not a client test: not in it.
function BallTimebase.maxReach(get: (path: string) -> number): number
	local mult = get("Zone.HitboxMultiplier") * get("Techniques.WideGuardHitboxMultiplier")
	local function half(kind: string, a: string, b: string, c: string): number
		local x, y, z = get(`{kind}.{a}`), get(`{kind}.{b}`), get(`{kind}.{c}`)
		return 0.5 * math.sqrt(x * x + y * y + z * z) * mult
	end
	local function offsets(kind: string, upKey: string): number
		return math.abs(get(`{kind}.BoxForward`))
			+ math.abs(get(`{kind}.{upKey}`))
			+ math.abs(get(`{kind}.BoxSide`))
	end
	local function extent(kind: string, offset: number, box: number, radiusKey: string): number
		return offset + (if get(`{kind}.Shape`) >= 0.5 then get(`{kind}.{radiusKey}`) * mult else box)
	end
	local best = math.max(
		extent(
			"Receive",
			offsets("Receive", "BoxUp"),
			half("Receive", "BoxSize.Width", "BoxSize.Thickness", "BoxSize.Length"),
			"Radius"
		),
		extent(
			"Set",
			offsets("Set", "BoxUp"),
			half("Set", "BoxSize.Width", "BoxSize.Height", "BoxSize.Depth"),
			"Radius"
		),
		extent("Block", offsets("Block", "BoxUp"), half("Block", "Width", "Height", "Depth"), "Radius"),
		extent(
			"Dive",
			offsets("Dive", "BoxDown"),
			half("Dive", "BoxSize.Width", "BoxSize.Height", "BoxSize.Length"),
			"Radius"
		),
		extent(
			"Spike",
			math.abs(get("Spike.HandUp"))
				+ math.abs(get("Spike.HandForward"))
				+ math.abs(get("Spike.HandSide")),
			half("Spike", "BoxSize.Width", "BoxSize.Height", "BoxSize.Depth"),
			"HitboxRadius"
		)
	)
	return best + math.max(0, (get("Ball.Diameter") - get("Ball.TouchRefDiameter")) / 2)
end

export type NearParams = {
	reach: number, -- BallTimebase.maxReach
	radius: number, -- the ball's radius (Ball.Diameter / 2)
	gravity: number, -- studs/s^2
	close: number, -- our top speed (Movement.SprintSpeed)
	frame: number, -- the frame the margin covers (1 / 30 s)
	cap: number, -- Ball.RemoteDrawNear: never larger than this
}

-- T-203 part 2 (A-195 (a) + addendum 1): the per-frame own reach for a ball moving at `speed` studs/s: reach + radius
-- + speed x frame + gravity x frame^2 / 2 + close x frame, capped at `cap`. A non-finite / negative speed -> cap.
function BallTimebase.near(speed: number, p: NearParams): number
	if speed ~= speed or speed == math.huge or speed < 0 then
		return p.cap
	end
	local f = p.frame
	return math.min(p.cap, p.reach + p.radius + speed * f + 0.5 * p.gravity * f * f + p.close * f)
end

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
	near: Near,
	closeSpeed: number,
	horizon: number,
	step: number
): number
	if root == nil then
		return math.huge
	end
	local s = 0
	while s <= horizon + 1e-9 do
		local gap = (posAt(s) - root).Magnitude - nearAt(near, s)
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
	near: Near,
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
		local gap = (posAt(-at) - root).Magnitude - nearAt(near, -at)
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

-- T-232 (A-231 (b)): the delay to draw another actor's touch with, when its echo arrives `lateness` s after the contact
-- while the ball is drawn `delay` s behind. Adopting at once (`adopt`: delay -> the lateness) jumps the drawn clock
-- `delay - lateness` forward in one frame, so a drawn ball still short of the contact skips it (Studio, Bots6: up to 5.9
-- studs). Instead, when the drawn clock is at or before the contact (delay >= the lateness) and the whole delay is
-- still allowed (`delay <= limit`: the ball is out of our reach), the delay is kept (`true`): the drawn ball reaches
-- the contact on the old path and turns there; `settle` then takes the delay down to `adopt`'s value. Equal (the drawn
-- clock at the contact on arrival) keeps too: the old adopt held the last drawn point for a frame and cut the corner.
-- Otherwise (near us: `delay > limit`, or the drawn clock already past the contact) it is `adopt`, as before (`false`).
function BallTimebase.echo(
	delay: number,
	lateness: number,
	limit: number,
	maxDelay: number
): (number, boolean)
	local adopted = BallTimebase.adopt(lateness, limit, maxDelay)
	if
		delay == delay
		and lateness == lateness
		and lateness ~= math.huge
		and delay >= lateness
		and delay <= math.max(maxDelay, 0)
		and delay <= limit
	then
		return delay, true
	end
	return adopted, false
end

-- T-232: after a kept echo's turn, the delay comes down to `to` by at most `rate` x dt (the drawn clock runs at
-- <= 1 + rate, as every catch-up). Never below `to` (or 0), never up.
function BallTimebase.settle(delay: number, to: number, rate: number, dt: number): number
	local floor = math.max(to, 0)
	if delay <= floor then
		return delay
	end
	return math.max(floor, delay - math.max(rate * dt, 0))
end

-- R-208 (1): the delay a non-predicted path (bounce, tape, drop, launch, toss) starts with, `lateness` (now - its t0)
-- after it began. While the old ball is still drawn in flight (`flying`) the delay stays (the new path waits behind the
-- drawn one: R-072 follow-up). A resting ball has no continuity to keep: the new path starts on time (the delay drops to
-- its lateness, never below 0), so the dead ball is never drawn at the new path's future landing point.
function BallTimebase.startDelay(delay: number, lateness: number, flying: boolean): number
	if flying then
		return delay
	end
	return BallTimebase.cap(lateness, delay)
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
