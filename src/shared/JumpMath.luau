--!strict
-- JumpMath (T-036, GDD 3.3): pure jump-float math. No Instance / `game` access (unit-tested in Lune).
--
-- Float: while |vertical speed| < w (the float window) a fraction c (Jump.FloatGravityCut) of gravity g is cancelled,
-- so the character hangs near the apex. To keep the apex at the target height (spike reach and block heights are tuned
-- around Jump.MinHeight / MaxHeight) the launch height handed to the Humanoid is lowered by the extra rise the float adds.
--
-- hw = w² / (2g) is the rise from speed w to 0 at full gravity; inside the window the reduced gravity g(1 − c) makes that
-- hw / (1 − c), i.e. hw · c / (1 − c) more (floatExtraHeight). Expected (g 196.2, w 12, c 0.5): extra 0.36697, launch
-- 6.633 / 2.633 for apex 7 / 3, air time 0.642 / 0.450 s.
--
-- T-038: the float is tuned as a time T (Jump.FloatTime): inside the window the character decelerates at g(1 − c), so it
-- spends 2w / (g(1 − c)) there (up and down). windowFromTime inverts that: w = T · g · (1 − c) / 2
-- (T 0.245, g 196.2, c 0.5 -> w 12.01725; T-047 default T 0.49 -> w 24.0345).

local JumpMath = {}

-- c is a fraction of gravity: keep it in [0, MAX_CUT] so 1 − c never reaches 0.
local MAX_CUT = 0.99

local function clampCut(c: number): number
	return math.clamp(c, 0, MAX_CUT)
end

-- T-038: the speed window w whose float (up and down through the apex) lasts `T` seconds.
function JumpMath.windowFromTime(T: number, g: number, c: number): number
	return math.max(T, 0) * math.max(g, 0) * (1 - clampCut(c)) / 2
end

-- T-241: the float of a standing or a running jump. The human's hangs (standing full 1.000 s, running full 1.100 s) need
-- two cuts (one shared float locks running / standing at sqrt of the apex ratio), so a running jump (JumpMath.isRunning
-- at take-off) uses `runCut` for its whole flight and every other jump `cut`; the window is FloatTime `T` with that cut.
-- Returns (window w, cut c). `running` nil = standing.
function JumpMath.floatOf(
	running: boolean?,
	T: number,
	g: number,
	cut: number,
	runCut: number
): (number, number)
	local c = if running then runCut else cut
	return JumpMath.windowFromTime(T, g, c), c
end

-- T-241: the { g, w, c, rw, rc } gravity params (StillpointMath.Gravity) of both jump kinds: w / c standing, rw / rc
-- running.
function JumpMath.gravityOf(
	T: number,
	g: number,
	cut: number,
	runCut: number
): { g: number, w: number, c: number, rw: number, rc: number }
	local w, c = JumpMath.floatOf(false, T, g, cut, runCut)
	local rw, rc = JumpMath.floatOf(true, T, g, cut, runCut)
	return { g = g, w = w, c = c, rw = rw, rc = rc }
end

-- Extra rise (studs) the float adds to a launch faster than the window.
function JumpMath.floatExtraHeight(g: number, w: number, c: number): number
	c = clampCut(c)
	if g <= 0 or w <= 0 or c <= 0 then
		return 0
	end
	return w * w / (2 * g) * c / (1 - c)
end

-- Launch height (the Humanoid JumpHeight, i.e. v0 = √(2g·h)) whose floated apex is `target`.
function JumpMath.launchHeight(target: number, g: number, w: number, c: number): number
	c = clampCut(c)
	if g <= 0 or w <= 0 or c <= 0 then
		return target
	end
	local hw = w * w / (2 * g)
	if target > hw / (1 - c) then
		return target - JumpMath.floatExtraHeight(g, w, c)
	end
	-- The whole jump is inside the window: apex = v0² / (2g(1 − c)).
	return target * (1 - c)
end

-- Air time (seconds, flat ground) of a floated jump whose apex is `target`.
function JumpMath.airTime(target: number, g: number, w: number, c: number): number
	if g <= 0 then
		return 0
	end
	c = clampCut(c)
	local v0 = math.sqrt(2 * g * math.max(JumpMath.launchHeight(target, g, w, c), 0))
	local up
	if v0 > w then
		up = (v0 - w) / g + w / (g * (1 - c))
	else
		up = v0 / (g * (1 - c))
	end
	return 2 * up
end

-- R-012 (A-027): the float force is on only once the jump has really launched (a step saw vy > LAUNCH_VY after
-- release). Before launch the root is still grounded at vy ~ 0, which would otherwise turn the force on for the
-- launch frame and add ~0.35 studs to the apex.
JumpMath.LAUNCH_VY = 1

-- R-015 (A-029): the float force is decided once per frame, so a frame where vy crosses into or out of the window would
-- get all or nothing of the cut (apex 6.54 at 30 fps, 6.93 at 60). floatFraction is the part of the coming frame (dt)
-- that vy spends inside the window, so the impulse over the frame matches the continuous float at any frame rate.
--   vy ≥ w (rising toward the window): the time to reach w at full gravity is (vy − w)/g; the rest of the frame floats.
--   −w < vy < w (inside): the time to leave at −w under reduced gravity g(1 − c) is (vy + w)/(g(1 − c)).
--   vy ≤ −w: 0.
function JumpMath.floatFraction(vy: number, w: number, g: number, c: number, dt: number): number
	if w <= 0 then
		return 0
	end
	if g <= 0 or dt <= 0 then
		return if math.abs(vy) < w then 1 else 0
	end
	c = clampCut(c)
	if vy >= w then
		return math.max(0, 1 - ((vy - w) / g) / dt)
	elseif vy > -w then
		return math.min(1, ((vy + w) / (g * (1 - c))) / dt)
	end
	return 0
end

-- R-015 addendum: the R-012 gate keeps the force off in the launch frame, and a tap jump (v0 24.49 vs w 24.03) is
-- already inside the window there. On the step where the launch is first seen, catch that frame up once:
-- vy + g·dt is about the launch speed one frame earlier. Up to 2 (the force cap min(c·fraction, 0.99) applies after).
function JumpMath.launchFloatFraction(vy: number, w: number, g: number, c: number, dt: number): number
	return math.min(
		2,
		JumpMath.floatFraction(vy, w, g, c, dt)
			+ JumpMath.floatFraction(vy + math.max(g, 0) * math.max(dt, 0), w, g, c, dt)
	)
end

-- R-025 (A-038): the Humanoid's launch step adds energy over JumpHeight (energy-equivalent launch +0.61 studs sprinting,
-- +0.27 standing). On the first airborne step of our own jump, cap vy at the speed a launch of height L from y0 would
-- have at height y: √(max(v0² − 2g·(y − y0), 0)) with v0² = 2gL. Never boosts (a jump that hit something keeps its
-- lower speed); above the launch's apex the result is 0.
function JumpMath.launchCorrection(y: number, y0: number, vy: number, L: number, g: number): number
	if g <= 0 or L <= 0 then
		return vy
	end
	local target = math.sqrt(math.max(2 * g * L - 2 * g * (y - y0), 0))
	return math.min(vy, target)
end

-- T-235: vertical speed of the floated launch of height L (v0 = √(2gL)) after rising `dy` studs: full gravity above
-- the window, g(1 − c) inside it. 0 above that launch's floated apex.
function JumpMath.floatedSpeedAt(L: number, dy: number, g: number, w: number, c: number): number
	if g <= 0 or L <= 0 then
		return 0
	end
	c = clampCut(c)
	w = math.max(w, 0)
	local v0sq = 2 * g * L
	dy = math.max(dy, 0)
	if v0sq > w * w then
		local above = v0sq - 2 * g * dy
		if above >= w * w then
			return math.sqrt(above)
		end
		-- the rest of the rise past the window's edge is floated
		local dyEdge = (v0sq - w * w) / (2 * g)
		return math.sqrt(math.max(w * w - 2 * g * (1 - c) * (dy - dyEdge), 0))
	end
	return math.sqrt(math.max(v0sq - 2 * g * (1 - c) * dy, 0))
end

-- T-235: the first airborne step's vy. With FloatTime 1.085 every jump floats from take-off, so the R-012 gate (no
-- force in the launch frame) costs g·c·dt of speed and, after launchFloatFraction's catch-up, g·c·dt² of apex (0.106
-- studs at 30 fps). Put vy on the floated path at this height instead (floatedSpeedAt): trims the Humanoid's launch
-- excess (R-025) and restores at most what the gated frame took (1.5 · g·c·dt; a jump that hit something keeps its
-- lower speed). The step that uses it floats with floatFraction (the catch-up is already in the speed).
-- A-264: `step` (optional, the physics step h; nil / 0 = the continuous path, as before) adds stepApexBoost on top of
-- the floated speed, so the stepped apex lands on the continuous one; the gate widens by the same boost.
function JumpMath.floatedLaunchCorrection(
	y: number,
	y0: number,
	vy: number,
	L: number,
	g: number,
	w: number,
	c: number,
	dt: number,
	step: number?
): number
	if g <= 0 or L <= 0 then
		return vy
	end
	local target = JumpMath.floatedSpeedAt(L, y - y0, g, w, c)
	local boost = 0
	if target > 0 then
		boost = JumpMath.stepApexBoost(target, g, w, c, step or 0)
		target += boost
	end
	if target <= vy then
		return target
	end
	local gate = 1.5 * g * clampCut(c) * math.max(dt, 0) + boost
	return if target - vy <= gate then target else vy
end

-- A-264 (Studio readout 7:3x PM PST Dec 8, Coder A): Roblox steps the root semi-implicitly (v, then y with the new v)
-- at a fixed physics step h (1/240: a 60 fps frame climbed 2·a·h² = 0.0036 less than the exact path on every frame of
-- the rise), so a rise from speed v tops out v·h/2 under the continuous apex whatever the gravity profile (0.105 for
-- the standing full jump: live 12.895 for 13.000). Raising v by a·h/2 (a = the deceleration at v: g(1 − c) inside the
-- float window, g above it) raises the continuous apex by v·h/2 and so cancels it; it also gives back the h of air
-- time the stepping takes off (stepped air = 2v/a − h). Returns that speed (studs/s); 0 for h <= 0.
function JumpMath.stepApexBoost(v: number, g: number, w: number, c: number, h: number): number
	if h <= 0 or g <= 0 then
		return 0
	end
	local a = if math.abs(v) < w then g * (1 - clampCut(c)) else g
	return a * h / 2
end

-- R-015: the fraction of gravity the float force cancels this frame (c · fraction, capped at MAX_CUT).
function JumpMath.floatCancel(c: number, fraction: number): number
	return math.min(clampCut(c) * math.max(fraction, 0), MAX_CUT)
end

-- T-061: standing and running jump heights (Config.Jump). Running = sprinting at take-off, decided at release.
export type Heights = {
	MinHeight: number,
	MaxHeight: number,
	RunMinHeight: number,
	RunMaxHeight: number,
}

-- T-061: is a take-off at horizontal root speed `speed` (studs/s) a running jump? Binary, like SPIKED's.
function JumpMath.isRunning(speed: number, threshold: number): boolean
	return speed >= threshold
end

-- T-061: apex target (studs) for charge 0..1, lerped Min -> Max within the standing or the running pair.
function JumpMath.targetHeight(charge: number, running: boolean, heights: Heights): number
	local lo = if running then heights.RunMinHeight else heights.MinHeight
	local hi = if running then heights.RunMaxHeight else heights.MaxHeight
	return lo + (hi - lo) * math.clamp(charge, 0, 1)
end

-- T-061: the Humanoid JumpHeight for charge / running (targetHeight lowered by the float's extra rise).
function JumpMath.chargedLaunchHeight(
	charge: number,
	running: boolean,
	heights: Heights,
	g: number,
	w: number,
	c: number
): number
	return JumpMath.launchHeight(JumpMath.targetHeight(charge, running, heights), g, w, c)
end

-- T-253 part B (SPIKED client dump): the charge (0..1) of a jump held `heldFor` seconds, and whether the hold is
-- cancelled. Fills linearly over `chargeTime`, stays full `fullHold`, then drains in closed form (frame-rate exact):
-- c(t) = -1 + sqrt(4 - 3 t / D), t = time since the drain began, D = `drainTime` (c(0) = 1, c(D) = 0; slow at full,
-- 2x near empty). Reaching 0 while held cancels: returns (0, true) from t >= D on. `drainTime` <= 0 = no drain.
function JumpMath.chargeAt(
	heldFor: number,
	chargeTime: number,
	fullHold: number,
	drainTime: number
): (number, boolean)
	local held = math.max(heldFor, 0)
	if chargeTime > 0 and held < chargeTime then
		return held / chargeTime, false
	end
	local t = held - math.max(chargeTime, 0) - math.max(fullHold, 0)
	if t <= 0 or drainTime <= 0 then
		return 1, false
	end
	if t >= drainTime then
		return 0, true
	end
	return -1 + math.sqrt(4 - 3 * t / drainTime), false
end

-- T-253 part B: seconds after the drain begins at which the charge falls to `level` (0..1), the inverse of chargeAt's
-- drain: t = D (4 - (1 + level)^2) / 3. level 0 -> D (the cancel), FullZone 0.825 -> 0.0558 s at D 0.25.
function JumpMath.drainTimeTo(level: number, drainTime: number): number
	local l = math.clamp(level, 0, 1)
	return math.max(drainTime, 0) * (4 - (1 + l) * (1 + l)) / 3
end

-- T-253 part B (+ the 12:2x AM full-zone amendment): the charge's height bonus (studs above MinHeight): `meterBonus`
-- x c below `fullZone`, `full` (MaxHeight - MinHeight) from `fullZone` up (SPIKED: a bonus >= 5.5 snaps to 6).
function JumpMath.chargeBonus(charge: number, meterBonus: number, fullZone: number, full: number): number
	local c = math.clamp(charge, 0, 1)
	if c >= fullZone then
		return full
	end
	return math.min(meterBonus * c, full)
end

-- T-253 part B: the running bonus (studs) of a press at horizontal root speed `vPress`: vPress / `divisor`.
function JumpMath.speedBonus(vPress: number, divisor: number): number
	if divisor <= 0 then
		return 0
	end
	return math.max(vPress, 0) / divisor
end

-- T-253 part B (remote press speed): a jumpPressSpeed field from Net.ActionState (untrusted). (false) = a wrong type, NaN
-- or +-inf: the whole message is dropped (ARCHITECTURE 5); (true, nil) = absent; (true, v) = clamped to 0 .. `cap` (the
-- sprint: an honest press is never faster, so the clamp only cuts a forged one down to the sprint's bonus).
function JumpMath.validPressSpeed(v: unknown, cap: number): (boolean, number?)
	if v == nil then
		return true, nil
	end
	if type(v) ~= "number" or v ~= v or math.abs(v) == math.huge then
		return false, nil
	end
	return true, math.clamp(v, 0, math.max(cap, 0))
end

-- T-253 part B (remote press speed): another character's take-off as BodyAnimator draws it: (running, speed bonus).
-- `pressAttr` = its replicated press speed (the NetJumpPress attribute, set by the server from the jump's message and
-- cleared on landing); a finite number wins. Otherwise (the message not here yet, an old replay) the estimate from
-- the flat speed at the take-off edge, as before (low on a charged running jump: the charge slowdown has cut it).
function JumpMath.remoteTakeoff(
	pressAttr: unknown,
	flatSpeed: number,
	runThreshold: number,
	divisor: number
): (boolean, number)
	local v = flatSpeed
	if type(pressAttr) == "number" and pressAttr == pressAttr and math.abs(pressAttr) ~= math.huge then
		v = pressAttr
	end
	return JumpMath.isRunning(v, runThreshold), JumpMath.speedBonus(v, divisor)
end

-- T-253 part B: the Jump config keys the height and the float read (a Config.Jump table fits).
export type Jump253 = {
	MinHeight: number,
	MaxHeight: number,
	RunMaxHeight: number,
	MeterBonus: number,
	FullZone: number,
	RunBonusDivisor: number,
}

-- T-253 part B: apex target (studs) of a jump released at `charge` after a press at horizontal speed `vPress`:
-- MinHeight + chargeBonus + speedBonus. Replaces targetHeight's standing / running pairs for the height. `bonusCap`
-- (optional) caps the charge bonus (Stamina.jumpSpend's bonus used: short of stamina, at most JumpShortBonusCap).
function JumpMath.heightFor(charge: number, vPress: number, j: Jump253, bonusCap: number?): number
	local bonus = JumpMath.chargeBonus(charge, j.MeterBonus, j.FullZone, j.MaxHeight - j.MinHeight)
	if bonusCap then
		bonus = math.min(bonus, math.max(bonusCap, 0))
	end
	return j.MinHeight + bonus + JumpMath.speedBonus(vPress, j.RunBonusDivisor)
end

-- T-253 part B: the float of a jump whose running bonus is `bonus` studs. The cut is linear in the bonus through
-- T-241's two knots, `cut` at 0 (standing full 1.000 s) and `runCut` at `knot` (RunMaxHeight - MaxHeight = 1.8: the
-- full jump with that bonus is 14.8, 1.100 s), continued past `knot` the same way and clamped to [0, 0.99]; the window
-- is FloatTime `T` with that cut. Returns (window w, cut c).
function JumpMath.floatForBonus(
	bonus: number,
	T: number,
	g: number,
	cut: number,
	runCut: number,
	knot: number
): (number, number)
	local f = if knot > 0 then math.max(bonus, 0) / knot else 0
	local c = clampCut(cut + (runCut - cut) * f)
	return JumpMath.windowFromTime(T, g, c), c
end

-- T-253 part B: the move speed cap's factor `t` seconds after a jump press while the charge is held:
-- (1 - perFrame)^(60 t), frame-rate free (0.06 -> 29 % left at 0.33 s). 1 before the press.
function JumpMath.chargeSlow(t: number, perFrame: number): number
	if t <= 0 then
		return 1
	end
	return (1 - math.clamp(perFrame, 0, 1)) ^ (60 * t)
end

-- T-253 part B: is a jump press at `t` locked out by the last real jump, released at `lastJumpAt`? Locked over
-- [lastJumpAt, lastJumpAt + lockout). A cancelled hold never sets `lastJumpAt` (it unlocks at once). nil -> false.
function JumpMath.lockedOut(t: number, lastJumpAt: number?, lockout: number): boolean
	if not lastJumpAt then
		return false
	end
	return t < lastJumpAt + lockout
end

-- T-253 part B (server): is a take-off the server sees at `t` refused by the lockout of the last take-off it accepted
-- (`lastSeen`, nil = none)? The server sees both take-offs late by the replication delay, which varies, so it allows
-- `slack` (Net.MaxRewind) under `lockout`: refused over [lastSeen, lastSeen + lockout - slack).
function JumpMath.takeoffRefused(t: number, lastSeen: number?, lockout: number, slack: number): boolean
	return JumpMath.lockedOut(t, lastSeen, lockout - math.max(slack, 0))
end

-- R-233: seconds left until the Humanoid's grounded flag flips, counted one frame early: the flag flips while the root is
-- still `lift` studs above its take-off height (Config.Anim.ToeClearLift, measured), and the next frame it shows may be the
-- grounded one, so the last airborne frame reads <= 0 (minus `dt`, this frame's length). `h`, `vy`, `g`, `w`, `c` as
-- timeToLand. Never negative.
function JumpMath.flagLandIn(
	h: number,
	vy: number,
	g: number,
	w: number,
	c: number,
	lift: number,
	dt: number
): number
	return math.max(JumpMath.timeToLand(h - lift, vy, g, w, c) - math.max(dt, 0), 0)
end

-- R-034: seconds until the root is back at its take-off height, `h` studs below it now, rising at `vy`: gravity g outside
-- the float window and g·(1 − c) inside it (−w < vy < w), solved phase by phase. 0 when it is already at / below that
-- height and not rising, or when it never climbs back to it.
function JumpMath.timeToLand(h: number, vy: number, g: number, w: number, c: number): number
	if (h <= 0 and vy <= 0) or g <= 0 then
		return 0
	end
	c = clampCut(c)
	w = math.max(w, 0)
	local t = 0
	-- Phases in order: above the window (vy >= w, a = g), inside it (a = g(1 − c)), below it (vy <= −w, a = g, no end).
	local phases = {
		{ a = g, vEnd = w, active = vy >= w },
		{ a = g * (1 - c), vEnd = -w, active = vy > -w },
		{ a = g, vEnd = -math.huge, active = true },
	}
	for _, ph in phases do
		if ph.active then
			local a = ph.a
			local dur = if ph.vEnd == -math.huge then math.huge else math.max((vy - ph.vEnd) / a, 0)
			local disc = vy * vy + 2 * a * h
			if disc >= 0 then
				-- h + vy·τ − a·τ²/2 = 0: the later root is the crossing on the way down.
				local tau = (vy + math.sqrt(disc)) / a
				if tau >= 0 and tau <= dur then
					return t + tau
				end
			end
			if dur == math.huge then
				return 0 -- below the take-off height for good
			end
			h += vy * dur - a * dur * dur / 2
			vy = ph.vEnd
			t += dur
		end
	end
	return 0
end

-- R-042: vertical rise (studs, negative = below) after `dt` seconds of a root rising at `vy` under the floated jump's
-- gravity: g outside the float window, g·(1 − c) inside it (−w < vy < w), phase by phase (as timeToLand).
function JumpMath.riseAfter(vy: number, dt: number, g: number, w: number, c: number): number
	if dt <= 0 then
		return 0
	end
	if g <= 0 then
		return vy * dt
	end
	c = clampCut(c)
	w = math.max(w, 0)
	local y, left = 0, dt
	while left > 0 do
		local a, dur
		if vy > w then
			a, dur = g, (vy - w) / g
		elseif vy > -w then
			a = g * (1 - c)
			dur = (vy + w) / a
		else
			a, dur = g, math.huge
		end
		local step = math.min(left, dur)
		y += vy * step - a * step * step / 2
		vy -= a * step
		left -= step
		if step <= 0 then
			break -- (can't happen: every phase above lasts > 0 s)
		end
	end
	return y
end

-- R-048: vertical speed after `dt` seconds of a root rising at `vy` under the floated jump's gravity (the phases of
-- riseAfter), so riseAfter(vy, a) + riseAfter(vyAfter(vy, a), b) = riseAfter(vy, a + b). A bot's body model gives
-- the freeze its exact velocity this way.
function JumpMath.vyAfter(vy: number, dt: number, g: number, w: number, c: number): number
	if dt <= 0 then
		return vy
	end
	if g <= 0 then
		return vy
	end
	c = clampCut(c)
	w = math.max(w, 0)
	local left = dt
	while left > 0 do
		local a, dur
		if vy > w then
			a, dur = g, (vy - w) / g
		elseif vy > -w then
			a = g * (1 - c)
			dur = (vy + w) / a
		else
			a, dur = g, math.huge
		end
		local step = math.min(left, dur)
		vy -= a * step
		left -= step
		if step <= 0 then
			break
		end
	end
	return vy
end

-- R-042: where an airborne root released at `pos` with velocity `vel` is `dt` seconds later: horizontal speed kept,
-- vertical by riseAfter, never below `floorY` (its standing root height: it lands there; a root already lower stays).
function JumpMath.rootAt(
	pos: Vector3,
	vel: Vector3,
	dt: number,
	g: number,
	w: number,
	c: number,
	floorY: number?
): Vector3
	local y = pos.Y + JumpMath.riseAfter(vel.Y, dt, g, w, c)
	if floorY then
		y = math.max(y, math.min(pos.Y, floorY))
	end
	return Vector3.new(pos.X + vel.X * dt, y, pos.Z + vel.Z * dt)
end

-- T-104 (part 0, measured in Studio on the stock Humanoid): the horizontal carry of a jump. The take-off speed `hvel`
-- is kept until `hold` s after take-off (the move input is released, plus the one frame it takes to act); from then
-- on the velocity steers to 0 at a constant `accel` (studs/s², linear, not exponential). Released at take-off at
-- sprint speed 24.4: stops in ~0.19 s after ~2.5 studs (measured 0.17-0.20 s, 2.4 studs). `hold` nil (or `accel`
-- <= 0) = the input is held the whole flight: hvel is kept. Returns (flat offset from the take-off root, flat
-- velocity) `tau` s after take-off.
function JumpMath.carry(hvel: Vector3, tau: number, hold: number?, accel: number?): (Vector3, Vector3)
	local h = Vector3.new(hvel.X, 0, hvel.Z)
	tau = math.max(tau, 0)
	if hold == nil or accel == nil or accel <= 0 then
		return h * tau, h
	end
	local hold0 = math.max(hold, 0)
	if tau <= hold0 then
		return h * tau, h
	end
	local speed = h.Magnitude
	if speed <= 1e-9 then
		return Vector3.zero, Vector3.zero
	end
	local dir = h / speed
	local stopIn = speed / accel
	local d = math.min(tau - hold0, stopIn)
	local dist = speed * hold0 + speed * d - accel * d * d / 2
	local now = math.max(speed - accel * (tau - hold0), 0)
	return dir * dist, dir * now
end

-- T-104 part 2 (part 0's measured air control, steered): a flight's flat velocity starts at `hvel` and from each
-- segment's `at` (s after take-off, ascending; the input's one-frame delay already in it) steers toward that segment's
-- `target` at a constant `accel` (studs/s²): v <- v + clamp(target - v, accel x dt), the move along the straight line to
-- the target in velocity space, then the target is held. Returns (flat offset from the take-off root, flat velocity)
-- `tau` s after take-off. No segments = hvel kept (carry with no hold).
export type Steer = { at: number, target: Vector3 }

function JumpMath.steer(hvel: Vector3, tau: number, segs: { Steer }, accel: number): (Vector3, Vector3)
	tau = math.max(tau, 0)
	local v = Vector3.new(hvel.X, 0, hvel.Z)
	local off = Vector3.zero
	local t = 0
	local target: Vector3? = nil
	local i = 1
	while t < tau do
		local nextAt = if segs[i] then math.max(segs[i].at, t) else math.huge
		local untilT = math.min(nextAt, tau)
		local span = untilT - t
		if span > 0 then
			if target == nil then
				off += v * span
			else
				local d = target - v
				local gap = d.Magnitude
				if gap <= 1e-9 or accel <= 0 then
					off += v * span
				else
					local dir = d / gap
					local t1 = math.min(span, gap / accel)
					off += v * t1 + dir * (accel * t1 * t1 / 2)
					v = if t1 >= gap / accel then target else v + dir * (accel * t1)
					off += v * (span - t1)
				end
			end
		end
		t = untilT
		if t >= nextAt and segs[i] then
			target = Vector3.new(segs[i].target.X, 0, segs[i].target.Z)
			i += 1
		end
	end
	return off, v
end

-- T-104: the whole carry (studs) of a take-off at `speed` released `hold` s after take-off (see carry).
function JumpMath.carryTotal(speed: number, hold: number, accel: number): number
	speed = math.max(speed, 0)
	if accel <= 0 then
		return math.huge
	end
	return speed * math.max(hold, 0) + speed * speed / (2 * accel)
end

return JumpMath
