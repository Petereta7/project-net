--!strict
-- DiveMath (T-024, GDD 3.8): pure dive timing, lunge profile and cost. No Instance / `game` access (unit-tested in Lune).
-- The dive hitbox and the pop trajectory live in TouchMath (diveBox / buildDive) next to the other touch kinds.
--
-- Timeline from the dive start (time 0): lunge [0, Duration], recovery (Duration, Duration + Recovery]. The dive box is
-- active over [0, Duration + HitWindowAfter]. Lunge distance along the dive direction: ease-out
-- offset(t) = Distance x (1 - (1 - t / Duration)^2), speed = 2 x Distance / Duration x (1 - t / Duration).
-- T-038: Duration / Recovery / HitWindowAfter (and Distance) are read through Tune.get at use time (live tuning menu).

local Config = require("./Config")
local TouchMath = require("./TouchMath")
local Tune = require("./Tune")

local DiveMath = {}

-- Distance (studs) along the dive direction `t` seconds after the dive start: 0 at 0, Dive.Distance at Dive.Duration
-- (and after), monotonic.
function DiveMath.lungeOffset(t: number): number
	local s = math.clamp(t / Tune.get("Dive.Duration"), 0, 1)
	return Tune.get("Dive.Distance") * (1 - (1 - s) * (1 - s))
end

-- Lunge speed (studs/s, the derivative of lungeOffset) `t` seconds after the dive start; 0 outside the lunge.
function DiveMath.lungeSpeed(t: number): number
	local duration = Tune.get("Dive.Duration")
	if t < 0 or t >= duration then
		return 0
	end
	return 2 * Tune.get("Dive.Distance") / duration * (1 - t / duration)
end

-- R-190: the client's per-frame lunge drive (studs/s), NOT the derivative: the average speed over the frame to come,
-- (lungeOffset(min(elapsed + dt, Duration)) - lungeOffset(elapsed)) / dt, for 0 <= elapsed < Duration and dt > 0, else 0.
-- CharacterController holds the velocity it sets for the whole next frame, so driving at lungeSpeed (the start-of-frame
-- speed of a falling line) overshoots by about lungeSpeed(0) x dt / 2 (22.0 studs at 60 fps, 23.0 at 30); this sums to
-- lungeOffset exactly at any constant frame rate. The last frame covers only the remainder up to Duration.
function DiveMath.lungeStepSpeed(elapsed: number, dt: number): number
	local duration = Tune.get("Dive.Duration")
	if dt <= 0 or elapsed < 0 or elapsed >= duration then
		return 0
	end
	return (DiveMath.lungeOffset(math.min(elapsed + dt, duration)) - DiveMath.lungeOffset(elapsed)) / dt
end

-- Is the dive box active at time `t` for a dive that started at `diveAt` (same clock)? [diveAt, diveAt + Duration +
-- HitWindowAfter + `extra`]. nil `diveAt` (no dive) -> false. T-133: `extra` = playerExtraWindow(isBot) for a dive's
-- own box (nil = 0: bots, the sim, the diving-set rule and Stillpoint keep the plain window).
function DiveMath.inHitWindow(t: number, diveAt: number?, extra: number?): boolean
	if not diveAt then
		return false
	end
	return t >= diveAt
		and t
			<= diveAt + Tune.get("Dive.Duration") + Tune.get("Dive.HitWindowAfter") + math.max(extra or 0, 0)
end

-- T-133 (players only; PERFECT BOTS): how much longer a dive box stays live at the end of the dive for this toucher:
-- Dive.PlayerExtraWindow (Tune, live) for a real player, 0 for a bot.
function DiveMath.playerExtraWindow(isBot: boolean): number
	if isBot then
		return 0
	end
	return math.max(Tune.get("Dive.PlayerExtraWindow"), 0)
end

-- T-096 part 1b (GDD 3.5 "total freedom"): is a Set at `t` a diving set? Inside the hit window of a dive that started
-- at `diveAt` and hasn't touched the ball yet (`used` false). Such a set replaces the dive's automatic pop.
function DiveMath.divingSet(t: number, diveAt: number?, used: boolean): boolean
	return not used and DiveMath.inHitWindow(t, diveAt)
end

-- Is a dive that started at `diveAt` still running (lunge or recovery) at `t`? nil `diveAt` -> false.
function DiveMath.busy(t: number, diveAt: number?): boolean
	if not diveAt then
		return false
	end
	return t >= diveAt and t < diveAt + Tune.get("Dive.Duration") + Tune.get("Dive.Recovery")
end

-- T-253 part C (SPIKED: 1 s of motion + 1 s): is a new dive at `t` locked out by the last accepted dive, started at
-- `lastAt`? Locked over [lastAt, lastAt + span), span = max(Dive.Lockout, Duration + Recovery) (a tuned lockout below
-- the dive itself never lets a dive start inside a running one, the old `busy` rule). A `t` before `lastAt` (a claim
-- older than the accepted dive) is locked too. nil `lastAt` -> false. The client's press and the server's start both
-- ask this; the server refuses with reason "lockout".
function DiveMath.lockedOut(t: number, lastAt: number?): boolean
	if not lastAt then
		return false
	end
	local span = math.max(Tune.get("Dive.Lockout"), Tune.get("Dive.Duration") + Tune.get("Dive.Recovery"))
	return t < lastAt + span
end

-- R-032: seconds until a dive that started at `diveAt` ends (its recovery), 0 when it isn't running at `t` (nil `diveAt`,
-- before the start, or at / after the end; the same edges as `busy`).
function DiveMath.remaining(t: number, diveAt: number?): number
	if not DiveMath.busy(t, diveAt) then
		return 0
	end
	return (diveAt :: number) + Tune.get("Dive.Duration") + Tune.get("Dive.Recovery") - t
end

-- Stamina a dive costs: Stamina.DiveCost, x the Zone stamina-cost reduction while the Zone is active.
function DiveMath.cost(zoneActive: boolean): number
	return Config.Stamina.DiveCost * (if zoneActive then Config.Zone.StaminaCostMultiplier else 1)
end

-- Can the client dive with its last known `stamina`? (The server Spends and refuses on its own figures too.)
function DiveMath.canAfford(stamina: number, zoneActive: boolean): boolean
	return stamina >= DiveMath.cost(zoneActive)
end

-- A-025: the dive direction a client reported (Net.ActionState `diveDir`), validated: a Vector3 with finite X / Z and a
-- non-zero horizontal part -> its horizontal unit vector; anything else -> nil.
function DiveMath.validDirection(v: unknown): Vector3?
	if typeof(v) ~= "Vector3" then
		return nil
	end
	local d = v :: Vector3
	if d.X ~= d.X or d.Z ~= d.Z or math.abs(d.X) == math.huge or math.abs(d.Z) == math.huge then
		return nil
	end
	return TouchMath.flatUnit(d)
end

-- A-025: where the lunge puts the root `elapsed` seconds after the dive start, starting at `start` along the unit
-- horizontal `dir`: start + dir x lungeOffset(elapsed).
function DiveMath.predictedRoot(start: Vector3, dir: Vector3, elapsed: number): Vector3
	return start + dir * DiveMath.lungeOffset(elapsed)
end

-- R-172 step 2 (A-025 for root reports): the point on the deterministic lunge path of a server-accepted dive that a
-- root report stamped `clientTime` is trusted against: predictedRoot(start, diveDir, clientTime - diveAt) while
-- 0 <= clientTime - diveAt <= Dive.Duration + Net.MaxRewind (lungeOffset holds the lunge's end point after Duration,
-- while the server's trailing copy catches up), else nil (no dive, no direction / start, before the dive or past the
-- window: the normal trust rule alone). `diveAt` / `diveDir` = PlayerStateService:GetDive, `start` = the root at diveAt.
function DiveMath.lungeTrustPoint(
	clientTime: number,
	diveAt: number?,
	diveDir: Vector3?,
	start: Vector3?
): Vector3?
	if diveAt == nil or diveDir == nil or start == nil then
		return nil
	end
	local elapsed = clientTime - diveAt
	if elapsed < 0 or elapsed > Tune.get("Dive.Duration") + Config.Net.MaxRewind then
		return nil
	end
	return DiveMath.predictedRoot(start, diveDir, elapsed)
end

-- R-152: the root height of a player's dive. The client lowers HipHeight to standingHip x Anim.DiveHipHeightScale for
-- the whole dive (CharacterController), so the root sits standingHip x (1 - scale) below its standing height `standY`
-- (3, 2 -> 2.2). The dive box rides this root; the root sampled at diveAt is still the standing one.
function DiveMath.diveRootY(standY: number, standingHip: number): number
	return standY - standingHip * (1 - Config.Anim.DiveHipHeightScale)
end

-- A-025: distance from a claimed root to the predicted lunge position (see predictedRoot).
function DiveMath.lungeRootOffset(claimed: Vector3, start: Vector3, dir: Vector3, elapsed: number): number
	return (claimed - DiveMath.predictedRoot(start, dir, elapsed)).Magnitude
end

-- A-025: is a dive touch's claimed root within `maxDistance` of the predicted lunge position?
function DiveMath.lungeRootPlausible(
	claimed: Vector3,
	start: Vector3,
	dir: Vector3,
	elapsed: number,
	maxDistance: number
): boolean
	return DiveMath.lungeRootOffset(claimed, start, dir, elapsed) <= maxDistance
end

-- R-193 part 2 (A-181): on Humanoid.Died the server owns the dead assembly, which still carries the lunge's flat speed.
-- Keep only the vertical part so the body falls instead of flying on; a non-finite Y (NaN / inf) becomes 0.
function DiveMath.deathVelocity(v: Vector3): Vector3
	local y = v.Y
	if y ~= y or y == math.huge or y == -math.huge then
		y = 0
	end
	return Vector3.new(0, y, 0)
end

-- Horizontal unit dive direction: the move direction, else the facing `look`, else +X.
function DiveMath.direction(moveDir: Vector3, look: Vector3): Vector3
	return TouchMath.flatUnit(moveDir) or TouchMath.flatUnit(look) or Vector3.xAxis
end

-- T-220 (human 8:22 AM Dec 6): the held move keys' press times (nil = up; any one clock, only the order matters).
export type MoveKeysHeld = { Forward: number?, Backward: number?, Left: number?, Right: number? }

-- One axis: +1 / -1 / 0 from its two opposite keys' press times. One held -> that key; both held -> the later press
-- wins; equal times (or a NaN) -> 0.
local function axisOf(plus: number?, minus: number?): number
	if plus and minus then
		if plus > minus then
			return 1
		elseif minus > plus then
			return -1
		end
		return 0
	end
	return if plus then 1 elseif minus then -1 else 0
end

-- T-220: the dive direction from the held move keys, relative to the flat camera look `look`: Forward / Backward along
-- it, Right / Left along its flat right (look x up). Two keys on different axes -> the diagonal (W + A = exactly 45°
-- between forward and left); two opposite keys -> the newer press. Unit length. Nothing held, both axes cancelled, or a
-- look with no finite flat part -> nil (DiveMath.direction then takes MoveDirection, then the facing).
function DiveMath.keyDirection(held: MoveKeysHeld, look: Vector3): Vector3?
	local fwd = axisOf(held.Forward, held.Backward)
	local right = axisOf(held.Right, held.Left)
	if fwd == 0 and right == 0 then
		return nil
	end
	local f = TouchMath.flatUnit(look)
	if not f or f.X ~= f.X or f.Z ~= f.Z then
		return nil
	end
	local r = f:Cross(Vector3.yAxis)
	local sum = f * fwd + r * right
	local out = TouchMath.flatUnit(sum)
	if not out or out.X ~= out.X or out.Z ~= out.Z then
		return nil
	end
	return out
end

-- R-040: is a Net.ActionRejected payload (untrusted shape) the refusal of the local dive that started at `diveAt`
-- (the server echoes the claimed diveAt the client sent)? Malformed, another kind, or a stale dive -> false.
function DiveMath.isRefusalOf(payload: unknown, diveAt: number?): boolean
	if not diveAt or type(payload) ~= "table" then
		return false
	end
	local p = payload :: { [any]: unknown }
	local at = p.at
	if p.kind ~= "Dive" or type(at) ~= "number" or at ~= at then
		return false
	end
	return math.abs((at :: number) - diveAt) <= 1e-6
end

-- R-134: the client's last-spend time after the server refused the dive claimed at `diveAt`. The dive set it to
-- diveAt; the refusal gives back `before` (the value before the dive) so the regen delay isn't predicted from a spend
-- the server never made. A later spend (lastSpendAt > diveAt) stays.
-- R-149: `serverAt` = the last finite `lastSpendAt` the server's payloads reported (-math.huge = none). A server spend
-- between `before` and the dive was absorbed by the dive's max (Stamina.rebaseLastSpend); the refusal must not lose it.
function DiveMath.spendAfterRefusal(
	lastSpendAt: number,
	diveAt: number,
	before: number,
	serverAt: number
): number
	local back = if lastSpendAt <= diveAt then before else lastSpendAt
	return math.max(back, serverAt)
end

export type DiveEndState = { HipHeight: number, AutoRotate: boolean, lungeEnabled: boolean, diving: boolean }

-- T-024 / R-040: what a dive end puts back - the normal end after the recovery and a refused dive's cancel take the
-- same path. HipHeight = the standing one saved at the start, AutoRotate = not FaceCamera, the lunge drive off, not
-- diving. (WalkSpeed is re-applied every frame by CharacterController.update once not diving.)
function DiveMath.endState(savedHipHeight: number, facesCamera: boolean): DiveEndState
	return { HipHeight = savedHipHeight, AutoRotate = not facesCamera, lungeEnabled = false, diving = false }
end

export type DiveSetState = { fired: boolean, setClientTime: number? }
export type SetAnswer = { accepted: boolean, kind: string?, clientTime: unknown }

-- R-128: the server's answer to the local diving set. The client marks the dive used (`fired`) as soon as it sends a
-- diving set and keeps that set's clientTime (`setClientTime`); the server marks the dive touched only on an accepted
-- set (TouchService MarkDiveTouched). So:
--   * a TouchRejected for kind "Set" with that clientTime -> fired false, setClientTime nil: the dive's automatic pop
--     (and a second set) is allowed again inside the hit window (stepDive / divingSet still check the window);
--   * an accepting answer (our BallTrajectory with requestTime = that clientTime) -> stays fired, setClientTime nil;
--   * anything else (another clientTime, no diving set pending, another kind) -> no change.
function DiveMath.afterSetAnswer(state: DiveSetState, answer: SetAnswer): DiveSetState
	local pending = state.setClientTime
	if pending == nil or answer.clientTime ~= pending then
		return { fired = state.fired, setClientTime = pending }
	end
	if answer.accepted then
		return { fired = state.fired, setClientTime = nil }
	end
	if answer.kind ~= "Set" then
		return { fired = state.fired, setClientTime = pending }
	end
	return { fired = false, setClientTime = nil }
end

return DiveMath
