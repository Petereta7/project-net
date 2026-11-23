--!strict
-- DiveMath (T-024, GDD 3.8): pure dive timing, lunge profile and cost. No Instance / `game` access (unit-tested in Lune).
-- The dive hitbox and the pop trajectory live in TouchMath (diveBox / buildDive) next to the other touch kinds.
--
-- Timeline from the dive start (time 0): lunge [0, Duration], recovery (Duration, Duration + Recovery]. The dive box is
-- active over [0, Duration + HitWindowAfter]. Lunge distance along the dive direction: ease-out
-- offset(t) = Distance x (1 - (1 - t / Duration)^2), speed = 2 x Distance / Duration x (1 - t / Duration).

local Config = require("./Config")
local TouchMath = require("./TouchMath")

local DiveMath = {}

-- Distance (studs) along the dive direction `t` seconds after the dive start: 0 at 0, Dive.Distance at Dive.Duration
-- (and after), monotonic.
function DiveMath.lungeOffset(t: number): number
	local d = Config.Dive
	local s = math.clamp(t / d.Duration, 0, 1)
	return d.Distance * (1 - (1 - s) * (1 - s))
end

-- Lunge speed (studs/s, the derivative of lungeOffset) `t` seconds after the dive start; 0 outside the lunge.
function DiveMath.lungeSpeed(t: number): number
	local d = Config.Dive
	if t < 0 or t >= d.Duration then
		return 0
	end
	return 2 * d.Distance / d.Duration * (1 - t / d.Duration)
end

-- Is the dive box active at time `t` for a dive that started at `diveAt` (same clock)? [diveAt, diveAt + Duration +
-- HitWindowAfter]. nil `diveAt` (no dive) -> false.
function DiveMath.inHitWindow(t: number, diveAt: number?): boolean
	if not diveAt then
		return false
	end
	local d = Config.Dive
	return t >= diveAt and t <= diveAt + d.Duration + d.HitWindowAfter
end

-- Is a dive that started at `diveAt` still running (lunge or recovery) at `t`? nil `diveAt` -> false.
function DiveMath.busy(t: number, diveAt: number?): boolean
	if not diveAt then
		return false
	end
	local d = Config.Dive
	return t >= diveAt and t < diveAt + d.Duration + d.Recovery
end

-- Stamina a dive costs: Stamina.DiveCost, x the Zone stamina-cost reduction while the Zone is active.
function DiveMath.cost(zoneActive: boolean): number
	return Config.Stamina.DiveCost * (if zoneActive then Config.Zone.StaminaCostMultiplier else 1)
end

-- Can the client dive with its last known `stamina`? (The server Spends and refuses on its own figures too.)
function DiveMath.canAfford(stamina: number, zoneActive: boolean): boolean
	return stamina >= DiveMath.cost(zoneActive)
end

-- Horizontal unit dive direction: the move direction, else the facing `look`, else +X.
function DiveMath.direction(moveDir: Vector3, look: Vector3): Vector3
	return TouchMath.flatUnit(moveDir) or TouchMath.flatUnit(look) or Vector3.xAxis
end

return DiveMath
