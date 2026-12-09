--!strict
--!native
-- TouchMath (T-015): pure touch geometry + launch velocities. No Instance / `game` access (unit-tested in Lune).
--
-- Receive (GDD 3.4): the ball leaves the contact point along the player's facing (yaw), rotated by an angular error,
-- in a high soft arc whose apex is Config.Receive.ArcHeight above the contact (T-242: ArcHeightSteep looking straight up / down). Horizontal distance to the floor
-- contact (ball centre at BallSim.floorContactY) = lerp(ShortDistance, LongDistance, 1 - |pitch| / 90)
-- x receiveChargeFactor(charge) x power, where pitch is the camera pitch in degrees (level camera -> long pass, up or
-- down -> short pass). T-033: charge scales the distance (and narrows the error). T-153: charge and power scale the apex
-- too (TouchMath.receiveApex: ArcHeight x lerp(ArcAtZeroCharge, 1, charge) x power, at least Receive.MinApex).
--
-- Set (T-018, GDD 3.5): F sends the ball along the horizontal camera look, R the opposite way (character facing if the
-- camera looks straight up/down). Distance = lerp(Set.ShortDistance, Set.LongDistance, 1 - |pitch| / 90) x power, to a
-- target Set.TargetAboveNet above the net top (a hittable point, not the floor), reached in exactly Set.TravelTime
-- with the Set ball feel (the legacy set: bots, requests without a charge). T-096 part 1b: with a set charge the ball
-- leaves along the full camera look (R mirrors the horizontal part) at lerp(Set.MinSpeed, Set.MaxSpeed, charge) x power;
-- T-225: lifted up to Set.Lift (fading out by a Set.LiftFade look) at a full speed from Set.MaxSpeedLevel (level) to
-- Set.MaxSpeed (TouchMath.setLaunchPitch / setFullSpeed); T-242: knots at the LiftFade look (Set.LiftMid,
-- Set.MaxSpeedMid) and the camera's max look up (Set.TopLook, Set.LiftTop, Set.MaxSpeed), one launch for every contact.
-- Set hitbox (R-007): yaw-only box from the waist to just above the head (TouchMath.setBox).
--
-- Receive hitbox (T-021, R-006): an oriented box, a thin slab at the body centre, front edge low (TouchMath.receiveBox). The
-- hit test sweeps the ball path between two instants (segment vs box, slab method) with the ball radius added to the
-- half-extents, so a fast ball can't skip through between frames (TouchMath.receiveSweepHit).
-- Spike (T-019, GDD 3.6): mid-air, LMB charge 0..1 over Spike.ChargeTime; the ball leaves along the full 3D camera aim at
-- lerp(Spike.MinSpeed, Spike.MaxSpeed, charge) x power. Hitbox: a sphere of Spike.HitboxRadius around the raised hitting
-- hand (TouchMath.spikeHand), ball-centre test, swept like the others.
-- Feint (T-019): RMB during the charge. Lands Feint.MaxLandingDistanceFromNet past the net along the camera yaw, with the
-- smallest flight time (average horizontal speed at most Feint.Speed) whose path clears NetTopY + Feint.NetClearance at
-- the net plane (TouchMath.feintFlightTime).
-- Block (T-023, GDD 3.7): RMB held in the air within Block.MaxNetDistance of the net (TouchMath.blockActive). Hitbox: a
-- yaw-only box above the head (TouchMath.blockBox), ball radius added like the receive. The ball leaves along the
-- horizontal facing pitched Block.DownAngle down (mirrored incoming horizontal if the blocker faces its own court) at
-- |v_in| x ReflectSpeedMultiplier x power; an incoming Spike caught in the top Spike.WipeBandHeight of the box is a
-- wipe instead (deflects on, TouchMath.wipeVelocity). Feints clear active opposing blockers (TouchMath.feintClearY).
-- Dive (T-024, GDD 3.8): a floor-hugging box along the dive direction (TouchMath.diveBox, ball radius added); the ball
-- pops high (apex Dive.PopApexY) toward the diver's own mid-court (TouchMath.buildDive). Timing is in DiveMath.
-- T-022: receiveBox / setBox / spikeHand / blockBox / diveBox return each hitbox's geometry; the hit tests and the client's HitboxVisualizer both
-- use them, so the drawing can't disagree with the real check.
-- T-031: values in shared/TuneList (live tuning menu) are read through Tune.get at use time, never cached.

local BallSim = require("./BallSim")
local Config = require("./Config")
local Court = require("./Court")
local Trajectory = require("./Trajectory")
local Tune = require("./Tune")

local TouchMath = {}

-- Horizontal unit vector of `v`, or nil if `v` has (almost) no horizontal component.
function TouchMath.flatUnit(v: Vector3): Vector3?
	local flat = Vector3.new(v.X, 0, v.Z)
	if flat.Magnitude < 1e-6 then
		return nil
	end
	return flat.Unit
end

-- Pitch of a direction in degrees (-90..90, positive = up). Zero vector -> 0.
function TouchMath.pitchDegrees(dir: Vector3): number
	local m = dir.Magnitude
	if m < 1e-6 then
		return 0
	end
	return math.deg(math.asin(math.clamp(dir.Y / m, -1, 1)))
end

-- Rotate a vector about the world Y axis by `degrees` (positive = counter-clockwise seen from above, i.e. +X -> -Z).
function TouchMath.rotateYaw(v: Vector3, degrees: number): Vector3
	local a = math.rad(degrees)
	local c, s = math.cos(a), math.sin(a)
	return Vector3.new(v.X * c + v.Z * s, v.Y, -v.X * s + v.Z * c)
end

-- Largest angular error (degrees) for a receive at `charge` (0..1): MaxAngularErrorDegrees x (1 - charge).
function TouchMath.receiveMaxErrorDegrees(charge: number): number
	return Tune.get("Receive.MaxAngularErrorDegrees") * (1 - math.clamp(charge, 0, 1))
end

-- Horizontal pass distance for a camera pitch (degrees, clamped to +-90), before the power multiplier.
function TouchMath.receiveDistance(pitchDeg: number): number
	local p = math.abs(math.clamp(pitchDeg, -90, 90))
	local short, long = Tune.get("Receive.ShortDistance"), Tune.get("Receive.LongDistance")
	return short + (long - short) * (1 - p / 90)
end

-- T-234: receive charge (0..1) after holding the bump `heldSeconds` (0 -> 1 over Receive.ChargeTime, clamped).
function TouchMath.receiveCharge(heldSeconds: number): number
	return math.clamp(heldSeconds / Tune.get("Receive.ChargeTime"), 0, 1)
end

-- T-033: fraction of the pass distance at `charge` (clamped 0..1): lerp(Receive.DistanceAtZeroCharge, 1, charge).
function TouchMath.receiveChargeFactor(charge: number): number
	local low = Tune.get("Receive.DistanceAtZeroCharge")
	return low + (1 - low) * math.clamp(charge, 0, 1)
end

-- T-153 (human: "power dictates distance and height"): the receive apex above the contact at `charge` (clamped 0..1)
-- and touch `power` (stamina x Zone, default 1): ArcHeight x lerp(Receive.ArcAtZeroCharge, 1, charge) x power, never
-- below Receive.MinApex. Charge 1, power 1 = ArcHeight exactly (the pass before T-153).
-- T-242 (human 9:56 AM PST Dec 7: "The arc depends on power and where u aim"): the full apex depends on the look's
-- pitch too: receiveArc(pitchDeg) = lerp(Receive.ArcHeight, Receive.ArcHeightSteep, |pitch| / 90) (level -> straight
-- down, the same |pitch| reading as receiveDistance), times the charge x power scaling above. `pitchDeg` nil = level.
function TouchMath.receiveArc(pitchDeg: number?): number
	local level = Tune.get("Receive.ArcHeight")
	if pitchDeg == nil or pitchDeg ~= pitchDeg then
		return level
	end
	local w = math.abs(math.clamp(pitchDeg, -90, 90)) / 90
	return level + (Tune.get("Receive.ArcHeightSteep") - level) * w
end

function TouchMath.receiveApex(charge: number, power: number?, pitchDeg: number?): number
	local low = Tune.get("Receive.ArcAtZeroCharge")
	local f = low + (1 - low) * math.clamp(charge, 0, 1)
	return math.max(Config.Receive.MinApex, TouchMath.receiveArc(pitchDeg) * f * (power or 1))
end

-- Launch velocity of a receive from `contact`. `yawDir` is the facing (made horizontal + unit here), `charge` (0..1)
-- scales the distance by receiveChargeFactor (T-033; the caller also draws `errorDeg`, the yaw error, within
-- +-receiveMaxErrorDegrees(charge)), `g` gravity, `power` the touch power multiplier (stamina x Zone, default 1) which
-- scales the distance and (T-153) the apex, `drag` the air drag k (default 0; the server passes BallSim.feelFor("Receive")).
--
-- T-016: the vertical speed puts the apex exactly receiveApex(charge, power, pitchDeg) (T-153 / T-242; was ArcHeight) above the contact (with drag too), the flight time T is
-- when that vertical motion comes back down to BallSim.floorContactY, and BallSim.solveLaunch aims at the floor point
-- `distance` away along the (rotated) yaw with that T, so the landing is exact under drag.
function TouchMath.receiveVelocity(
	contact: Vector3,
	yawDir: Vector3,
	pitchDeg: number,
	charge: number,
	errorDeg: number,
	g: number,
	power: number?,
	drag: number?
): Vector3
	local k = drag or 0
	local dir = TouchMath.rotateYaw(TouchMath.flatUnit(yawDir) or Vector3.xAxis, errorDeg)
	local distance = TouchMath.receiveDistance(pitchDeg)
		* TouchMath.receiveChargeFactor(charge)
		* (power or 1)
	local floorY = BallSim.floorContactY()
	local vy = BallSim.apexLaunchSpeed(TouchMath.receiveApex(charge, power, pitchDeg), g, k) -- T-242: by the pitch too
	local vertical = Trajectory.new(contact, Vector3.new(0, vy, 0), 0, nil, g, k)
	local landAt = Trajectory.timeAtHeight(vertical, floorY) -- t0 = 0, so this is the flight time
	-- Degenerate (contact below the floor contact height with no rise): aim for just after the apex.
	local flightTime: number = if landAt and landAt > 0 then landAt else BallSim.apexDuration(vy, g, k) + 1e-3
	local target = Vector3.new(contact.X, floorY, contact.Z) + dir * distance
	return BallSim.solveLaunch(contact, target, flightTime, g, k)
end

-- T-017: the receive trajectory for a touch at time `t` on the live trajectory `old`. Shared by the server (the
-- authoritative touch, with the drawn random error) and the hitting client (prediction, error 0), so both build the
-- same path from the same inputs. R-003: the new path starts at the rewound contact p0 = positionAt(old, t), t0 = t.
-- `look` = the hitter's facing (made horizontal), `aim` = camera LookVector (its pitch picks the distance),
-- `charge` = the receive charge 0..1 (T-033: scales the distance; T-153: and the apex), `power` = touch power multiplier (stamina x Zone).
function TouchMath.buildReceive(
	old: Trajectory.Trajectory,
	t: number,
	look: Vector3,
	aim: Vector3,
	charge: number,
	errorDeg: number,
	power: number
): Trajectory.Trajectory
	local contact = Trajectory.positionAt(old, t)
	local g, k = BallSim.feelFor("Receive") -- T-016: per-kind gravity + drag
	local v0 =
		TouchMath.receiveVelocity(contact, look, TouchMath.pitchDegrees(aim), charge, errorDeg, g, power, k)
	return Trajectory.new(contact, v0, t, nil, g, k)
end

-- T-018: horizontal set distance for a camera pitch (degrees, clamped to +-90), before the power multiplier.
function TouchMath.setDistance(pitchDeg: number): number
	local p = math.abs(math.clamp(pitchDeg, -90, 90))
	local short, long = Tune.get("Set.ShortDistance"), Tune.get("Set.LongDistance")
	return short + (long - short) * (1 - p / 90)
end

-- T-018: horizontal unit direction of a set: the horizontal camera look (`aim`), or the character facing (`look`) if
-- the camera looks (almost) straight up or down; reversed for a back set (R).
function TouchMath.setDirection(aim: Vector3, look: Vector3, back: boolean): Vector3
	local dir = TouchMath.flatUnit(aim) or TouchMath.flatUnit(look) or Vector3.xAxis
	return if back then -dir else dir
end

-- T-018: the set target point: `distance` from the contact along `dir` (horizontal), at the net top + TargetAboveNet.
function TouchMath.setTarget(contact: Vector3, dir: Vector3, distance: number): Vector3
	local flat = Vector3.new(contact.X, 0, contact.Z) + dir * distance
	return Vector3.new(flat.X, Court.netTopY() + Tune.get("Set.TargetAboveNet"), flat.Z)
end

-- T-096 part 1: set charge 0..1 after holding F / R for `heldSeconds` (0 -> 1 over Set.ChargeTime, clamped).
function TouchMath.setCharge(heldSeconds: number): number
	return math.clamp(heldSeconds / Tune.get("Set.ChargeTime"), 0, 1)
end

-- T-096 part 1: the untrusted `setCharge` field of a Set request. Returns (ok, charge): absent -> (true, nil) = the
-- legacy set; a finite number -> (true, clamped 0..1); anything else (NaN, +-inf, a non-number) -> (false, nil) = drop.
function TouchMath.parseSetCharge(value: unknown): (boolean, number?)
	if value == nil then
		return true, nil
	end
	if type(value) ~= "number" then
		return false, nil
	end
	local x = value :: number
	if x ~= x or math.abs(x) == math.huge then
		return false, nil
	end
	return true, math.clamp(x, 0, 1)
end

-- T-225 (human 9:13 / 9:17 / 9:27 AM PST Dec 6, GDD 3.5): a set doesn't leave exactly along the look; it rises a little.
-- T-242 (exact human timings, Dec 7): the map is piecewise linear in the look with four knots, level (0), Set.LiftFade
-- (f, the 45° look), Set.TopLook (t, the camera's max look up, Camera.MaxPitch 80) and straight up (90):
--   launch pitch = look + lift(look), lift = Set.Lift below and at level, lerp(Set.Lift, Set.LiftMid, look / f) up to f,
--   lerp(Set.LiftMid, Set.LiftTop, (look - f) / (t - f)) up to t, lerp(Set.LiftTop, 0, (look - t) / (90 - t)) above it
--   (straight up stays straight up; the t..90 part only keeps the map continuous: no camera looks past t);
--   full speed = Set.MaxSpeedLevel below and at level, lerp(MaxSpeedLevel, Set.MaxSpeedMid, look / f) up to f,
--   lerp(MaxSpeedMid, Set.MaxSpeed, (look - f) / (t - f)) up to t, Set.MaxSpeed above it.
-- T-242 refit (9:35 PM Dec 7): one launch for every contact (a jump only raises the contact); the top knot was at 90
-- (TopLook 90, LiftTop 0 = the map before the refit). The lifts are capped (liftParams) so the pitch map stays strictly
-- increasing (setLookPitch inverts it).
local function liftParams(): (number, number, number, number, number)
	local f = math.clamp(Tune.get("Set.LiftFade"), 1e-3, 90)
	local t = math.clamp(Tune.get("Set.TopLook"), f, 90)
	local lift = math.clamp(Tune.get("Set.Lift"), 0, f * 0.95)
	local mid = if 90 - f < 1e-6
		then 0
		else math.clamp(Tune.get("Set.LiftMid"), lift - f * 0.95, (90 - f) * 0.95)
	local top
	if 90 - t < 1e-6 then
		top = 0
	elseif t - f < 1e-6 then
		top = mid
	else
		top = math.clamp(Tune.get("Set.LiftTop"), mid - (t - f) * 0.95, (90 - t) * 0.95)
	end
	return lift, f, mid, t, top
end

-- T-225: the level-side lift's fade (1 = at a level look or below, 0 = at / above Set.LiftFade) for a look `lookPitch`
-- degrees above level. T-242: the weight of the level knot (lift and full speed) against the LiftFade knot.
function TouchMath.setLiftFade(lookPitch: number): number
	if not (lookPitch > 0) then
		return 1
	end
	local _, f = liftParams()
	return math.clamp(1 - lookPitch / f, 0, 1)
end

-- T-242: the weight (0..1) of the upper knot `b` against the lower knot `a` for a look `lookPitch` degrees above level
-- (0 at / below a, 1 at / above b; a step at b when the segment is empty).
local function segWeight(lookPitch: number, a: number, b: number): number
	if b - a < 1e-6 then
		return if lookPitch >= b then 1 else 0
	end
	return math.clamp((lookPitch - a) / (b - a), 0, 1)
end

-- T-225: the launch pitch (degrees) of a set whose look is `lookPitch` degrees above level (T-242: four knots).
function TouchMath.setLaunchPitch(lookPitch: number): number
	local lift, f, mid, t, top = liftParams()
	if lookPitch <= f then
		local w = TouchMath.setLiftFade(lookPitch)
		return lookPitch + mid + (lift - mid) * w
	elseif lookPitch <= t then
		return lookPitch + mid + (top - mid) * segWeight(lookPitch, f, t)
	end
	return lookPitch + top * (1 - segWeight(lookPitch, t, 90))
end

-- T-225: the inverse of setLaunchPitch: the look pitch that launches at `launchPitch` degrees; nil below the map's
-- range (-90 + Lift: steeper down than any look can send it) or above 90.
function TouchMath.setLookPitch(launchPitch: number): number?
	if launchPitch ~= launchPitch or launchPitch > 90 + 1e-9 then
		return nil
	end
	local lift, f, mid, t, top = liftParams()
	local look
	if launchPitch >= t + top then
		-- launch = look + top (90 - look) / (90 - t) on t..90 (slope 1 - top / (90 - t) > 0)
		look = if 90 - t < 1e-6 then 90 else t + (launchPitch - t - top) * (90 - t) / (90 - t - top)
	elseif launchPitch >= f + mid then
		-- launch = look + mid + (top - mid) (look - f) / (t - f) on f..t (slope 1 + (top - mid) / (t - f) > 0)
		look = if t - f < 1e-6 then f else f + (launchPitch - f - mid) * (t - f) / (t - f + top - mid)
	elseif launchPitch >= lift then
		-- launch = lift + look (f + mid - lift) / f on 0..f (slope > 0)
		look = (launchPitch - lift) * f / (f + mid - lift)
	else
		look = launchPitch - lift
	end
	if look < -90 - 1e-9 then
		return nil
	end
	return math.clamp(look, -90, 90)
end

-- T-225: the full-power (charge 1) set speed before power and TimeScale for a look `lookPitch` degrees above level
-- (nil = straight up: Set.MaxSpeed). T-242: four knots (level, LiftFade, TopLook; flat from TopLook to straight up).
function TouchMath.setFullSpeed(lookPitch: number?): number
	local level, midSpeed, steep =
		Tune.get("Set.MaxSpeedLevel"), Tune.get("Set.MaxSpeedMid"), Tune.get("Set.MaxSpeed")
	if lookPitch == nil then
		return steep
	end
	local _, f, _, t = liftParams()
	if lookPitch <= f then
		local w = TouchMath.setLiftFade(lookPitch)
		return midSpeed + (level - midSpeed) * w
	end
	return midSpeed + (steep - midSpeed) * segWeight(lookPitch, f, t)
end

-- T-096 part 1b (GDD 3.5, human 8:12 PM): launch speed of a charged set before power: lerp(Set.MinSpeed, the full
-- speed, charge), charge clamped 0..1. A tap (charge 0) = MinSpeed, never a minimum charge. T-225: the full speed
-- depends on the look's pitch (setFullSpeed; nil = Set.MaxSpeed).
function TouchMath.setSpeed(charge: number, lookPitch: number?): number
	local c = math.clamp(charge, 0, 1)
	local lo, hi = Tune.get("Set.MinSpeed"), TouchMath.setFullSpeed(lookPitch)
	return lo + (hi - lo) * c
end

-- The unit look a charged set reads: `aim` (the camera look, pitch included), or the horizontal `look` (facing) when
-- `aim` is zero / non-finite.
local function setLookUnit(aim: Vector3, look: Vector3): Vector3
	local m = aim.Magnitude
	return if m > 1e-9
			and m == m
			and m ~= math.huge
		then aim / m
		else (TouchMath.flatUnit(look) or Vector3.xAxis)
end

-- T-096 part 1b: the unit launch direction of a charged set: the camera look's yaw, R (back) mirroring the horizontal
-- part. T-225: pitched up by the lift (setLaunchPitch). A zero / non-finite look falls back to the horizontal `look`
-- (facing). No clamping, no binning, no snapping.
function TouchMath.setLaunchDirection(aim: Vector3, look: Vector3, back: boolean): Vector3
	local u = setLookUnit(aim, look)
	local phi = math.rad(TouchMath.setLaunchPitch(TouchMath.pitchDegrees(u)))
	local h = TouchMath.flatUnit(u) or TouchMath.flatUnit(look) or Vector3.xAxis
	if back then
		h = -h
	end
	return h * math.cos(phi) + Vector3.yAxis * math.sin(phi)
end

-- T-225: the unit look (F, no mirror) whose set launches along the unit `dir` (setLookPitch on its pitch, the yaw
-- kept); nil when no look launches that steeply down.
function TouchMath.setLookFor(dir: Vector3): Vector3?
	local look = TouchMath.setLookPitch(TouchMath.pitchDegrees(dir))
	if look == nil then
		return nil
	end
	local h = TouchMath.flatUnit(dir) or Vector3.xAxis
	local r = math.rad(look)
	return h * math.cos(r) + Vector3.yAxis * math.sin(r)
end

-- T-096 part 1b (tempo = timing, human 8:20 PM): the look + charge that send a Set ball from `contact` through `target`
-- exactly `flightTime` s later (Set feel gravity + drag), as a player would input them (F, power `power`, default 1).
-- Returns nil when that needs more than the full speed at that look x power (that tempo can't reach that spot), or
-- less than Set.MinSpeed x power (even a tap is faster). T-225: the look is the inverse of the lift (setLookFor), so
-- buildSet with it launches the solved path, and the bound is that look's full speed. For the bots (T-096 part 3) and
-- the tests; a player's set is never snapped to a tempo.
function TouchMath.setLaunchFor(
	contact: Vector3,
	target: Vector3,
	flightTime: number,
	power: number?
): (Vector3?, number?)
	local p = power or 1
	if not (flightTime > 0) or not (p > 0) then
		return nil, nil
	end
	local g, k = BallSim.feelFor("Set")
	local v0 = BallSim.solveLaunch(contact, target, flightTime, g, k)
	local magnitude = v0.Magnitude
	if magnitude ~= magnitude or magnitude < 1e-9 then
		return nil, nil
	end
	local look = TouchMath.setLookFor(v0 / magnitude)
	if look == nil then
		return nil, nil
	end
	local speed = magnitude / p
	local lo = BallSim.ballSpeed(Tune.get("Set.MinSpeed"))
	local hi = BallSim.ballSpeed(TouchMath.setFullSpeed(TouchMath.pitchDegrees(look))) -- T-140 / T-225
	if speed > hi + 1e-9 or speed < lo - 1e-9 then
		return nil, nil
	end
	local charge = if hi > lo then math.clamp((speed - lo) / (hi - lo), 0, 1) else 0
	return look, charge
end

-- T-236 part C: the flight-time scan of setLookAtCharge (real seconds). The scan stops at the first sign change, so the
-- step only has to be finer than the gap between the flat and the lofted roots; a tangent (the target right at the
-- edge of the reach) narrower than one step can read as out of reach.
local LOOK_AT_T_MIN = 1e-3
local LOOK_AT_T_MAX = 8
local LOOK_AT_STEP = 0.01
local LOOK_AT_BISECT = 60

-- T-236 part C (human 2:12 AM PST Dec 7: "a quick should always be a full power set ... as much charge as it can"):
-- the flattest look (F, no mirror) whose set at `charge` (clamped 0..1) x `power` (default 1) from `contact` passes
-- through `target`, and that set's flight time to `target` in real seconds; nil, nil when no look at that charge
-- reaches it. The inverse of buildSet at a fixed charge: for each flight time T the solved launch (Set feel gravity +
-- drag, BallSim.solveLaunch) has a pitch, setLookPitch gives the look that launches at it (the T-225 lift), and the
-- set's speed at that look is ballSpeed(setSpeed(charge, look)) x power; the roots of |launch(T)| = that speed are the
-- looks that pass the target, and the smallest T is the flattest (the fast set). Scalar math (no float32 Vector3)
-- until the returned look. A target straight above / below the contact (no horizontal distance) returns nil.
function TouchMath.setLookAtCharge(
	contact: Vector3,
	target: Vector3,
	charge: number,
	power: number?
): (Vector3?, number?)
	local p = power or 1
	if not (p > 0) or p == math.huge or charge ~= charge then
		return nil, nil
	end
	local dx, dz = target.X - contact.X, target.Z - contact.Z
	local dist = math.sqrt(dx * dx + dz * dz)
	local rise = target.Y - contact.Y
	if not (dist > 1e-6) or dist == math.huge or rise ~= rise or math.abs(rise) == math.huge then
		return nil, nil
	end
	local c = math.clamp(charge, 0, 1)
	local g, k = BallSim.feelFor("Set")
	local drag = k >= Trajectory.DRAG_EPSILON
	-- the solved launch for flight T: (horizontal speed, vertical speed)
	local function launch(t: number): (number, number)
		if not drag then
			return dist / t, rise / t + g * t / 2
		end
		local e = (1 - math.exp(-k * t)) / k
		local vty = -g / k
		return dist / e, vty + (rise - vty * t) / e
	end
	-- the look pitch for flight T and the speed excess (solved launch speed - the set's speed at that look); nil = no
	-- look launches that steeply down
	local function excess(t: number): (number?, number?)
		local vh, vy = launch(t)
		local look = TouchMath.setLookPitch(math.deg(math.atan2(vy, vh)))
		if look == nil then
			return nil, nil
		end
		local speed = BallSim.ballSpeed(TouchMath.setSpeed(c, look)) * p
		return math.sqrt(vh * vh + vy * vy) - speed, look
	end
	local tLo = LOOK_AT_T_MIN
	local fLo = excess(tLo)
	local t = tLo
	while t < LOOK_AT_T_MAX do
		local tHi = math.min(t + LOOK_AT_STEP, LOOK_AT_T_MAX)
		local fHi = excess(tHi)
		if fLo ~= nil and fHi ~= nil and fLo > 0 and fHi <= 0 then
			local a, b = tLo, tHi
			for _ = 1, LOOK_AT_BISECT do
				local m = (a + b) / 2
				local fm = excess(m)
				if fm ~= nil and fm > 0 then
					a = m
				else
					b = m
				end
			end
			local flight = (a + b) / 2
			local _, look = excess(flight)
			if look ~= nil then
				local r = math.rad(look)
				local h = Vector3.new(dx / dist, 0, dz / dist)
				return h * math.cos(r) + Vector3.yAxis * math.sin(r), flight
			end
		end
		tLo, fLo, t = tHi, fHi, tHi
	end
	return nil, nil
end

-- T-140 hook for the bot planner (lane B): the charge whose set launches at `speed` real studs/s before power (the
-- inverse of buildSet's ballSpeed(setSpeed(charge))), clamped 0..1. T-225: `lookPitch` = the look's pitch in degrees
-- (its full speed; nil = Set.MaxSpeed).
function TouchMath.setChargeFor(speed: number, lookPitch: number?): number
	local lo = BallSim.ballSpeed(Tune.get("Set.MinSpeed"))
	local hi = BallSim.ballSpeed(TouchMath.setFullSpeed(lookPitch))
	return if hi > lo then math.clamp((speed - lo) / (hi - lo), 0, 1) else 1
end

-- T-140 hook for the bot planner (lane B): a set tempo's flight time in real seconds (Set.Tempo<tempo> / TimeScale), so
-- a tempo set keeps its s = 1 shape and height, only slower.
function TouchMath.setTempoTime(tempo: string): number
	return BallSim.flightTime(Tune.get("Set.Tempo" .. tempo))
end

-- T-018: the set trajectory for a touch at time `t` on `old` (shared by the server and the predicting client; sets
-- have no random error). Contact = positionAt(old, t), t0 = t (R-003). `look` = hitter facing (fallback direction),
-- `aim` = camera LookVector, `back` = R, `power` = touch power multiplier.
-- `charge` nil = the legacy set (pitch picks the distance, target Set.TargetAboveNet above the net top in exactly
-- Set.TravelTime; the bots until T-096 part 3, and requests without `setCharge`). T-096 part 1b (GDD 3.5): `charge`
-- 0..1 = the player's set: v0 = setLaunchDirection(aim, look, back) x setSpeed(charge, look pitch) x power (T-225: the
-- lift and the pitch's full speed). Nothing else: no
-- target, no apex table, no tempo; the Set ball physics decides where it goes and how long it takes.
function TouchMath.buildSet(
	old: Trajectory.Trajectory,
	t: number,
	look: Vector3,
	aim: Vector3,
	back: boolean,
	power: number,
	charge: number?
): Trajectory.Trajectory
	local contact = Trajectory.positionAt(old, t)
	local g, k = BallSim.feelFor("Set")
	if charge == nil then
		local dir = TouchMath.setDirection(aim, look, back)
		local distance = TouchMath.setDistance(TouchMath.pitchDegrees(aim)) * power
		local target = TouchMath.setTarget(contact, dir, distance)
		local v0 = BallSim.solveLaunch(contact, target, BallSim.flightTime(Tune.get("Set.TravelTime")), g, k) -- T-140
		return Trajectory.new(contact, v0, t, nil, g, k)
	end
	local v0 = TouchMath.setLaunchDirection(aim, look, back)
		* (
			BallSim.ballSpeed(TouchMath.setSpeed(charge, TouchMath.pitchDegrees(setLookUnit(aim, look))))
			* power
		) -- T-140 / T-225
	return Trajectory.new(contact, v0, t, nil, g, k)
end

-- T-096 part 1b: seconds from the contact until a set comes back down to its contact height, or nil if it never
-- rises (a set aimed level or down). `legacy` = Set.TravelTime. For the server log and the tests.
function TouchMath.setFlightTime(traj: Trajectory.Trajectory, legacy: boolean?): number?
	if legacy then
		return BallSim.flightTime(Tune.get("Set.TravelTime")) -- T-140
	end
	if traj.v0.Y <= 0 then
		return nil
	end
	local back = Trajectory.timeAtHeight(traj, traj.p0.Y)
	if back and back > traj.t0 + 1e-6 then
		return back - traj.t0
	end
	return nil
end

-- R-007: the set hitbox as an oriented box (box CFrame, full size) for a root part CFrame `root`: yaw only, no tilt.
-- Centre = root + facing x Set.BoxForward + up x Set.BoxUp (+ right x Set.BoxSide, T-111); local size = (Width, Height, Depth) x `hitboxMult` (Zone).
-- Covers waist (root height) to just above the head. Shared by the hit tests and the debug visualizer.
function TouchMath.setBox(root: CFrame, hitboxMult: number): (CFrame, Vector3)
	local facing = TouchMath.flatUnit(root.LookVector) or Vector3.xAxis
	local centre = root.Position
		+ facing * Tune.get("Set.BoxForward")
		+ Vector3.yAxis * Tune.get("Set.BoxUp")
		+ facing:Cross(Vector3.yAxis) * Tune.get("Set.BoxSide")
	local size = Vector3.new(
		Tune.get("Set.BoxSize.Width"),
		Tune.get("Set.BoxSize.Height"),
		Tune.get("Set.BoxSize.Depth")
	) * hitboxMult
	return CFrame.new(centre, centre + facing), size
end

-- T-141 / A-140: how much farther the centre-tested Set box and Spike sphere reach than at the size they were tuned at:
-- max(0, (Ball.Diameter - Ball.TouchRefDiameter) / 2). 0 at 1.5 (bit-identical), 0.1875 at 1.875, the same growth the
-- radius-tested touches (receive / block / dive) get.
function TouchMath.touchGrowth(): number
	return math.max(0, (Config.Ball.Diameter - Config.Ball.TouchRefDiameter) / 2)
end

-- R-007: where along the ball centre's move from `from` to `to` (fraction 0..1) it first enters the set box of a root
-- at CFrame `root`, or nil. Half-extents + TouchMath.touchGrowth (T-141) + `tolerance` (server Config.Net.HitTolerance,
-- client 0); the ball centre is tested (not the whole radius), so "waist up" means the ball centre is above the waist
-- (at the tuned ball size). from == to is a point test.
function TouchMath.setSweepFraction(
	from: Vector3,
	to: Vector3,
	root: CFrame,
	hitboxMult: number,
	tolerance: number
): number?
	return TouchMath.segmentHitsShape(
		from,
		to,
		TouchMath.hitShape("Set", root, hitboxMult),
		TouchMath.touchGrowth() + tolerance
	)
end

-- R-007: does the ball centre's move from `from` to `to` touch the set box? (setSweepFraction ~= nil)
function TouchMath.setSweepHit(
	from: Vector3,
	to: Vector3,
	root: CFrame,
	hitboxMult: number,
	tolerance: number
): boolean
	return TouchMath.setSweepFraction(from, to, root, hitboxMult, tolerance) ~= nil
end

-- T-023: the block hitbox as an oriented box (box CFrame, full size) for a root part CFrame `root`: yaw only, hands
-- raised above the head. Centre = root + up x Block.BoxUp + horizontal facing x Block.BoxForward; local size =
-- (Width, Height, Depth) x `hitboxMult` (Zone). Shared by the hit tests and the debug visualizer. T-111: every size and
-- offset is read through Tune.get; + right x Block.BoxSide (the rolled right under a lean, so the whole box rolls).
-- T-109 (GDD 3.7 "Block glide + lean"): `lean` = the body's roll as a fraction of Block.LeanAngle (-1 = full left / A,
-- +1 = full right / D, 0 / nil = upright, the T-023 box bit for bit; T-255 part C item 3: any value in between, the air
-- lean of TouchMath.airLeanTrack; was the instant side -1 / 0 / 1). A lean rolls the whole box about the root's
-- horizontal facing axis, through the root position, by lean x Block.LeanAngle: the box's up tilts toward the held side
-- (up' = up cos a + right sin a, right' = right cos a - up sin a, right = facing x up = the player's right). The facing
-- offset doesn't change. The deflection never reads it (buildBlock).
function TouchMath.blockBox(root: CFrame, hitboxMult: number, lean: number?): (CFrame, Vector3)
	local facing = TouchMath.flatUnit(root.LookVector) or Vector3.xAxis
	local size = Vector3.new(Tune.get("Block.Width"), Tune.get("Block.Height"), Tune.get("Block.Depth"))
		* hitboxMult
	local boxUp, boxForward, boxSide =
		Tune.get("Block.BoxUp"), Tune.get("Block.BoxForward"), Tune.get("Block.BoxSide")
	local right = facing:Cross(Vector3.yAxis)
	if lean == nil or lean == 0 then
		local centre = root.Position + Vector3.yAxis * boxUp + facing * boxForward + right * boxSide
		return CFrame.new(centre, centre + facing), size
	end
	local a = math.rad(Tune.get("Block.LeanAngle")) * lean
	local c, s = math.cos(a), math.sin(a)
	local up = Vector3.yAxis * c + right * s
	local rolledRight = right * c - Vector3.yAxis * s
	local centre = root.Position + up * boxUp + facing * boxForward + rolledRight * boxSide
	return CFrame.fromMatrix(centre, rolledRight, up), size
end

-- T-109: the lean side from the held keys, instantly: A only -> -1, D only -> +1; neither, both or not airborne -> 0.
function TouchMath.blockLeanSide(aHeld: boolean, dHeld: boolean, airborne: boolean): number
	if not airborne or aHeld == dHeld then
		return 0
	end
	return if dHeld then 1 else -1
end

export type LeanKeyEvent = { t: number, key: "A" | "D", down: boolean }

-- T-109: the lean side at time `t` from A / D press / release times (`events`, any order; an event at exactly `t`
-- counts: the lean switches on the press frame and off on the release frame), with `airborne` at t. Pure; the
-- client's frame loop and the rows use it.
function TouchMath.blockLeanAt(events: { LeanKeyEvent }, t: number, airborne: boolean): number
	local held = { A = false, D = false }
	local at = { A = -math.huge, D = -math.huge }
	for _, e in events do
		if e.t <= t and e.t >= at[e.key] then
			at[e.key] = e.t
			held[e.key] = e.down
		end
	end
	return TouchMath.blockLeanSide(held.A, held.D, airborne)
end

-- T-109 part 2 / T-255 part C item 3: the client's air lean state. `side` = the body's roll as a fraction of
-- Block.LeanAngle (within +-airLeanMax 1.2, 0 = upright; was the instant side -1 / 0 / 1); `at` = the game time the current lean
-- direction (its sign) began (nil while upright); `fallFor` = seconds spent falling in this airborne stretch (nil on the
-- ground).
export type LeanState = { side: number, at: number?, fallFor: number? }

-- T-255 part C item 3: the full air lean in lean units (Block.AirLeanAngle / Block.LeanAngle = 30 / 25 = 1.2; 0 when
-- LeanAngle is tuned to 0). Bots still lean by the instant side +-1 (= LeanAngle, T-109) until B moves them.
function TouchMath.airLeanMax(): number
	local unit = Tune.get("Block.LeanAngle")
	if unit <= 0 then
		return 0
	end
	return math.max(0, Tune.get("Block.AirLeanAngle")) / unit
end

-- T-255 part C item 3: while falling, the most the body may be rolled, as a fraction of the full air lean:
-- Block.LeanFallDecay ^ (60 x seconds falling) (SPIKED: the cap x 0.95 each 60 fps frame; frame-rate free). 1 while
-- rising.
function TouchMath.airLeanCap(fallFor: number): number
	if fallFor <= 0 then
		return 1
	end
	return Tune.get("Block.LeanFallDecay") ^ (60 * fallFor)
end

-- T-259 part C (human 6:0x PM Dec 8: "tilting only happens when u are holding block"): the A / D keys the air lean
-- reads this frame: as held while block is held, else neither (so the roll stays where it is and the fall cap squares
-- it; a spike, set or plain jump never rolls).
function TouchMath.airLeanKeys(aHeld: boolean, dHeld: boolean, blockHeld: boolean): (boolean, boolean)
	if not blockHeld then
		return false, false
	end
	return aHeld, dHeld
end

-- T-255 part C item 3 (SPIKED client dump: the air lean; T-259: only while block is held, ActionController passes the
-- keys through airLeanKeys): one frame of the client's lean (ActionController, every frame, before the block sweep). In the air, A only /
-- D only rolls the body toward that side at Block.LeanRate deg/s; neither or both keeps the roll where it is (a key
-- release does not undo it). The roll never passes Block.AirLeanAngle (airLeanMax in lean units), and while `falling` (the root moving down) the
-- cap shrinks (airLeanCap), so the body is squared up by landing. On the ground: upright at once. `dt` = this frame's
-- game seconds; a lean that changes direction (sign) starts `at` = `frameStart` (the previous frame's game time = the
-- start of this frame's hit sweep), so a ball the leaned box meets anywhere in this frame has a contact time >= `at`
-- (blockLeanAtContact). Unchanged state -> the same table back.
function TouchMath.airLeanTrack(
	state: LeanState,
	aHeld: boolean,
	dHeld: boolean,
	airborne: boolean,
	falling: boolean,
	dt: number,
	frameStart: number
): LeanState
	local angle = Tune.get("Block.LeanAngle")
	if not airborne or angle <= 0 then
		if state.side == 0 and state.fallFor == nil then
			return state
		end
		return { side = 0 }
	end
	local step = math.max(dt, 0)
	local fallFor = (state.fallFor or 0) + (if falling then step else 0)
	local cap = TouchMath.airLeanMax() * math.min(1, TouchMath.airLeanCap(fallFor))
	local dir = TouchMath.blockLeanSide(aHeld, dHeld, true)
	local side = math.clamp(state.side + dir * Tune.get("Block.LeanRate") / angle * step, -cap, cap)
	if side == state.side and fallFor == state.fallFor then
		return state
	end
	local at = state.at
	if math.sign(side) ~= math.sign(state.side) then
		at = if side ~= 0 then frameStart else nil
	end
	return { side = side, at = at, fallFor = fallFor }
end

-- T-109 part 2: the whole-body lean as a rotation in the root's own frame (root.CFrame * this = the leaned root): a roll
-- about the root's facing axis (-Z) by lean x Block.LeanAngle, toward the held side, so the leaned root's up vector is
-- exactly the leaned block box's up (blockBox). Upright (0 / nil) = identity. BodyAnimator applies it on the Root joint
-- (pivot = the root position), so the arms stay where they are relative to the torso.
function TouchMath.blockLeanRoll(lean: number?): CFrame
	if lean == nil or lean == 0 then
		return CFrame.identity
	end
	return CFrame.Angles(0, 0, -math.rad(Tune.get("Block.LeanAngle")) * lean)
end

-- T-109 part 2: the lean as a pre-multiplier of the Root joint's Transform, for a joint whose C0 (the root part's rig
-- attachment) is `c0`. Part1 = Part0 x C0 x Transform x C1^-1, so Part0 x R x C0 x T x C1^-1 = Part0 x C0 x
-- (C0^-1 x R x C0) x T x C1^-1: the whole body rolls about the facing axis through the root position, every other joint
-- untouched. Nil when upright. BodyAnimator writes Transform' = this x Transform; tests/RigFK does the same.
function TouchMath.blockLeanRootPre(c0: CFrame, lean: number?): CFrame?
	if lean == nil or lean == 0 then
		return nil
	end
	return c0:Inverse() * TouchMath.blockLeanRoll(lean) * c0
end

-- T-255 part C item 3: the largest |lean| the network may carry: the full air lean (airLeanMax, 1.2), never below the
-- bots' instant side 1.
function TouchMath.leanBound(): number
	return math.max(1, TouchMath.airLeanMax())
end

-- T-255 part C item 3: is `x` a lean the network may carry: a finite number in [-leanBound, leanBound] (lean units of
-- Block.LeanAngle; was exactly -1 / 0 / 1)? HistoryStamp.parse repeats this rule (it can't require TouchMath).
function TouchMath.validLean(x: unknown): boolean
	local bound = TouchMath.leanBound()
	return type(x) == "number" and x >= -bound and x <= bound
end

-- T-109: the untrusted `lean` / `leanAt` fields of a Block request. Returns (ok, lean, leanAt): `lean` absent -> (true,
-- 0, nil) = upright (bots, old clients); a valid lean (TouchMath.validLean: within +-1.2, T-255 part C item 3) -> kept;
-- anything else (NaN, 2, -1.5, "x") -> (false) = drop. `leanAt` (game time the held side began, from the press / release times): absent or finite; a non-zero
-- lean needs it.
function TouchMath.parseBlockLean(lean: unknown, leanAt: unknown): (boolean, number, number?)
	if lean == nil then
		return leanAt == nil, 0, nil
	end
	if not TouchMath.validLean(lean) then
		return false, 0, nil
	end
	local side = lean :: number
	if leanAt == nil then
		return side == 0, side, nil
	end
	if type(leanAt) ~= "number" then
		return false, 0, nil
	end
	local at = leanAt :: number
	if at ~= at or math.abs(at) == math.huge then
		return false, 0, nil
	end
	return true, side, at
end

-- R-087: a lean going into the server's history (a bot's body side, BotService): a valid lean (within +-1.2, T-255 part C
-- item 3; was exactly -1 / 0 / 1) is kept, anything else (nil, NaN, 2, a non-number) is upright (0). Human sides are parsed with the RootReport
-- (HistoryStamp.parse drops a report with a bad one).
function TouchMath.historyLean(side: unknown): number
	if TouchMath.validLean(side) then
		return side :: number
	end
	return 0
end

-- T-109 part 3: the lean everyone else sees. The server writes the character attribute `NetBlockLean` (a human's
-- from each accepted RootReport, a bot's from bot.blockLean); every client's remote path (BodyAnimator's whole-body
-- roll, the visualizer's box) and a replay read it back. Value = the lean (within +-1.2, not 0), or nil when upright, so an
-- upright body leaves no attribute. `airborne` false (the report's own flag) forces upright: a lean only exists in the
-- air. T-255 part C item 3 / T-259: a lean rolls only while block is held but outlives a release, so a released block no longer forces upright (`_blockHeld`
-- is kept for the callers' flags; was: blockHeld false -> nil). Reading an untrusted attribute = TouchMath.historyLean.
TouchMath.LEAN_ATTRIBUTE = "NetBlockLean"
function TouchMath.netBlockLean(side: unknown, _blockHeld: boolean?, airborne: boolean?): number?
	if airborne == false then
		return nil
	end
	local s = TouchMath.historyLean(side)
	return if s ~= 0 then s else nil
end

-- R-088 (client gate): the lean a remote rig / box is drawn with. NetBlockLean (RootReport) may still be set on the
-- frame a rig lands, so a lean is drawn only while the rig is airborne; on the ground it is upright (0). T-255 part C
-- item 3 / T-259: a lean outlives a block release, so the replicated pose no longer gates it (was: NetPose "Block" only).
-- `attr` is untrusted (TouchMath.historyLean).
function TouchMath.remoteLean(attr: unknown, airborne: boolean): number
	if not airborne then
		return 0
	end
	return TouchMath.historyLean(attr)
end

-- R-088 (server exit): the NetBlockLean a RootReport leaves on the character. An accepted report = its own side
-- (TouchMath.netBlockLean; a report without `lean` = `current`, unchanged); a dropped one (rate, malformed, any
-- HistoryStamp.offer reason, the fall-back) = nil, so a rig never keeps a side the server no longer judges with.
function TouchMath.leanAfterReport(
	current: number?,
	accepted: boolean,
	flags: { lean: number?, blockHeld: boolean?, airborne: boolean? }?
): number?
	if not accepted then
		return nil
	end
	if flags == nil or flags.lean == nil then
		return current
	end
	return TouchMath.netBlockLean(flags.lean, flags.blockHeld, flags.airborne)
end

-- R-088: does a HistoryStamp.offer drop reason clear the shown side? A late / early / reordered packet
-- ("future", "too_old", "out_of_order": RootReport is unreliable since R-067) leaves the server's newest report, and
-- so its judgement, unchanged: keep the side (no one-report flicker). Every other reason ("untrusted",
-- "implausible", which also lead to the fall-back) clears it, as do rate / malformed drops (RootReportService).
local KEEP_ON_DROP = table.freeze({ future = true, too_old = true, out_of_order = true })
function TouchMath.leanDropClears(reason: string): boolean
	return KEEP_ON_DROP[reason] == nil
end

-- T-109: the lean the server judges a Block with, at the rewound contact time `t`: the reported side if it was already
-- held at t (leanAt <= t), else upright (a side pressed after the contact can't reach back to it).
function TouchMath.blockLeanAtContact(lean: number, leanAt: number?, t: number): number
	if lean == 0 or leanAt == nil or leanAt > t then
		return 0
	end
	return lean
end

-- T-023: absolute Y of the top of the block box (feint clearance; T-109: the highest corner of a leaned box).
function TouchMath.blockTopY(root: CFrame, hitboxMult: number, lean: number?): number
	if TouchMath.shapeIsSphere("Block") then -- T-111 part 1b
		return TouchMath.shapeTopY(TouchMath.hitShape("Block", root, hitboxMult, lean))
	end
	local box, size = TouchMath.blockBox(root, hitboxMult, lean)
	if lean == nil or lean == 0 then
		return box.Position.Y + size.Y / 2
	end
	return box.Position.Y + math.abs(box.UpVector.Y) * size.Y / 2 + math.abs(box.RightVector.Y) * size.X / 2
end

-- T-023: is a root at `rootPos` close enough to the net plane (X = 0) to block? |X| <= Block.MaxNetDistance.
function TouchMath.blockInNetRange(rootPos: Vector3): boolean
	return math.abs(rootPos.X) <= Config.Block.MaxNetDistance
end

-- T-023: is the block box active? RMB held with block intent (`held`, see ActionController), airborne, in net range.
function TouchMath.blockActive(held: boolean, isAirborne: boolean, rootPos: Vector3): boolean
	return held and isAirborne and TouchMath.blockInNetRange(rootPos)
end

-- T-023 / R-141: one candidate for the feint's blocker clearance, every field read at the contact time t (the rewound
-- root, airborne, the block-held flag stamped at t, the Zone hitbox multiplier, the lean side). nil root = no sample.
export type FeintBlocker = {
	root: CFrame?,
	airborne: boolean,
	heldAtT: boolean,
	hitbox: number,
	lean: number,
}

-- T-023 / R-141: block box tops (absolute Y) of the candidates whose block is active at t (held at t, airborne, in net
-- range) and who stand on the other side from `hitterSide`. Nothing here reads a flag at the request's arrival.
function TouchMath.feintBlockerTops(candidates: { FeintBlocker }, hitterSide: number): { number }
	local tops = {}
	for _, c in candidates do
		local root = c.root
		if
			root
			and TouchMath.blockActive(c.heldAtT, c.airborne, root.Position)
			and TouchMath.blockerSide(root) ~= hitterSide
		then
			table.insert(tops, TouchMath.blockTopY(root, c.hitbox, c.lean))
		end
	end
	return tops
end

-- T-023: the X sign of the blocker's own court (-1 = side A, +1 = side B) for a root CFrame. A root exactly on the net
-- plane belongs to the side its facing points away from.
function TouchMath.blockerSide(root: CFrame): number
	local x = root.Position.X
	if math.abs(x) > 1e-6 then
		return if x < 0 then -1 else 1
	end
	return if root.LookVector.X > 0 then -1 else 1
end

-- T-023: is a ball with velocity `v` coming into the blocker's own court? Only those can be blocked; this also stops a
-- blocked ball (now leaving) from being blocked again by the same hands on the next frame.
function TouchMath.blockIncoming(v: Vector3, root: CFrame): boolean
	return v.X * TouchMath.blockerSide(root) > 0
end

-- T-023: where along the ball's move from `from` to `to` (fraction 0..1) it first touches the block box of a root at
-- CFrame `root`, or nil. Ball radius (Ball.Diameter / 2) + `tolerance` is added to each half-extent (server
-- Config.Net.HitTolerance, client 0). T-109: `lean` = the held side (TouchMath.blockBox; nil = upright).
function TouchMath.blockSweepFraction(
	from: Vector3,
	to: Vector3,
	root: CFrame,
	hitboxMult: number,
	tolerance: number,
	lean: number?
): number?
	local shape = TouchMath.hitShape("Block", root, hitboxMult, lean)
	return TouchMath.segmentHitsShape(from, to, shape, Config.Ball.Diameter / 2 + tolerance)
end

-- T-023: does the ball's move from `from` to `to` touch the block box? (blockSweepFraction ~= nil; T-109 `lean`)
function TouchMath.blockSweepHit(
	from: Vector3,
	to: Vector3,
	root: CFrame,
	hitboxMult: number,
	tolerance: number,
	lean: number?
): boolean
	return TouchMath.blockSweepFraction(from, to, root, hitboxMult, tolerance, lean) ~= nil
end

-- T-023: is the ball centre `contact` in the top Spike.WipeBandHeight of the block box (or above its top, inside the
-- hit test's inflation)?
function TouchMath.blockInWipeBand(contact: Vector3, root: CFrame, hitboxMult: number): boolean
	local shape = TouchMath.hitShape("Block", root, hitboxMult) -- T-111 part 1b: a Sphere's top band = centre.Y + radius
	if shape.sphere then
		return contact.Y - shape.centre.Y >= shape.radius - Config.Spike.WipeBandHeight
	end
	local box, size = shape.cframe, shape.size
	return box:PointToObjectSpace(contact).Y >= size.Y / 2 - Config.Spike.WipeBandHeight
end

-- T-023: velocity of a normal block of an incoming ball `vIn`: direction = normalise(h x cos(a) - up x sin(a)),
-- a = Block.DownAngle, h = the blocker's horizontal facing, or (facing points into the blocker's own court: wrong X
-- sign) the incoming horizontal velocity mirrored across the net plane (straight across if that is zero).
-- Speed = |vIn| x Block.ReflectSpeedMultiplier x `power`.
function TouchMath.blockVelocity(vIn: Vector3, root: CFrame, power: number): Vector3
	local side = TouchMath.blockerSide(root)
	local facing = TouchMath.flatUnit(root.LookVector)
	local h: Vector3
	if facing and facing.X * side < 0 then
		h = facing
	else
		h = TouchMath.flatUnit(Vector3.new(-vIn.X, 0, vIn.Z)) or Vector3.new(-side, 0, 0)
	end
	local a = math.rad(Tune.get("Block.DownAngle"))
	local dir = h * math.cos(a) - Vector3.yAxis * math.sin(a)
	return dir * vIn.Magnitude * Tune.get("Block.ReflectSpeedMultiplier") * power
end

-- T-023: velocity of a wipe (incoming Spike off the top of the hands): horizontal = incoming horizontal x
-- Block.WipeCarry, vy = +|vIn| x Block.WipeLift. Power plays no part (the hitter's ball carries on).
function TouchMath.wipeVelocity(vIn: Vector3): Vector3
	local b = Config.Block
	return Vector3.new(vIn.X * b.WipeCarry, vIn.Magnitude * b.WipeLift, vIn.Z * b.WipeCarry)
end

-- R-252 (GDD 3.6: a wipe "deflects off the block and out of bounds -> point to attacker"): the wipe velocity `v0` from
-- `contact` at time `t` (ball feel g, k), scaled on X / Z only so the ball lands at least Block.WipeOutMargin past the
-- end line or sideline it is heading for. Exact, no search: positionAt moves X / Z by v0 x dragReach(k, dt) and the
-- height never reads them, so the landing time is unchanged and the horizontal reach is linear in the horizontal speed.
-- A wipe that already lands out (or has no horizontal speed) is returned unchanged; the scale is the smallest one that
-- reaches either line + margin (the line the ball crosses first binds).
function TouchMath.wipeOut(contact: Vector3, v0: Vector3, t: number, g: number, k: number): Vector3
	local traj = Trajectory.new(contact, v0, t, nil, g, k)
	local _, land = Trajectory.landing(traj, BallSim.floorContactY())
	local m = Config.Block.WipeOutMargin
	local L, W = Court.halfLength() + m, Court.halfWidth() + m
	if math.abs(land.X) >= L or math.abs(land.Z) >= W then
		return v0
	end
	local dx, dz = land.X - contact.X, land.Z - contact.Z
	if dx * dx + dz * dz < 1e-12 then
		return v0
	end
	local s = math.huge
	if dx ~= 0 then
		local sx = (math.sign(dx) * L - contact.X) / dx
		if sx > 0 then
			s = math.min(s, sx)
		end
	end
	if dz ~= 0 then
		local sz = (math.sign(dz) * W - contact.Z) / dz
		if sz > 0 then
			s = math.min(s, sz)
		end
	end
	if s == math.huge then
		return v0
	end
	return Vector3.new(v0.X * s, v0.Y, v0.Z * s)
end

-- T-023: the block trajectory for a touch at time `t` on `old` (server and predicting client). Contact =
-- positionAt(old, t), t0 = t (R-003), Block ball feel. `incomingKind` = the touch kind of `old` (a Spike can be
-- wiped). Returns the trajectory and whether it was a wipe.
-- T-109: deliberately no `lean` parameter: a leaned block changes where the ball can be touched, never where it goes
-- (GDD 3.7), so the outgoing velocity and the wipe band are judged as an upright block would judge them.
function TouchMath.buildBlock(
	old: Trajectory.Trajectory,
	t: number,
	root: CFrame,
	hitboxMult: number,
	power: number,
	incomingKind: string?
): (Trajectory.Trajectory, boolean)
	local contact = Trajectory.positionAt(old, t)
	local vIn = Trajectory.velocityAt(old, t)
	local g, k = BallSim.feelFor("Block")
	local wipe = incomingKind == "Spike" and TouchMath.blockInWipeBand(contact, root, hitboxMult)
	-- R-252 + GDD 3.6: a wipe always lands out (TouchMath.wipeOut), however slow the spike was.
	local v0 = if wipe
		then TouchMath.wipeOut(contact, TouchMath.wipeVelocity(vIn), t, g, k)
		else TouchMath.blockVelocity(vIn, root, power)
	return Trajectory.new(contact, v0, t, nil, g, k), wipe
end

-- T-024: the dive hitbox as an oriented box (box CFrame, full size) for a root part CFrame `root`: yaw only, hugging
-- the floor along the facing (the dive direction). Centre = root + horizontal facing x Dive.BoxForward - up x
-- Dive.BoxDown (+ right x Dive.BoxSide, T-111); local size = (Width, Height, Length) x `hitboxMult` (Zone). Shared by the hit tests and the visualizer.
function TouchMath.diveBox(root: CFrame, hitboxMult: number): (CFrame, Vector3)
	local facing = TouchMath.flatUnit(root.LookVector) or Vector3.xAxis
	local centre = root.Position
		+ facing * Tune.get("Dive.BoxForward")
		- Vector3.yAxis * Tune.get("Dive.BoxDown")
		+ facing:Cross(Vector3.yAxis) * Tune.get("Dive.BoxSide")
	local size = Vector3.new(
		Tune.get("Dive.BoxSize.Width"),
		Tune.get("Dive.BoxSize.Height"),
		Tune.get("Dive.BoxSize.Length")
	) * hitboxMult
	return CFrame.new(centre, centre + facing), size
end

-- T-024: where along the ball's move from `from` to `to` (fraction 0..1) it first touches the dive box of a root at
-- CFrame `root`, or nil. Ball radius + `tolerance` (server Config.Net.HitTolerance, client 0) added to each half-extent.
function TouchMath.diveSweepFraction(
	from: Vector3,
	to: Vector3,
	root: CFrame,
	hitboxMult: number,
	tolerance: number
): number?
	local shape = TouchMath.hitShape("Dive", root, hitboxMult)
	return TouchMath.segmentHitsShape(from, to, shape, Config.Ball.Diameter / 2 + tolerance)
end

-- T-024: does the ball's move from `from` to `to` touch the dive box? (diveSweepFraction ~= nil)
function TouchMath.diveSweepHit(
	from: Vector3,
	to: Vector3,
	root: CFrame,
	hitboxMult: number,
	tolerance: number
): boolean
	return TouchMath.diveSweepFraction(from, to, root, hitboxMult, tolerance) ~= nil
end

-- T-024: where a dive pop lands: the diver's own side mid-court, (side x Dive.PopTargetX, floor contact Y, contact.Z / 2).
-- `side` = the X sign of the diver's court (-1 = side A, +1 = side B; TouchMath.blockerSide of the diver's root).
function TouchMath.divePopTarget(contact: Vector3, side: number): Vector3
	return Vector3.new(side * Tune.get("Dive.PopTargetX"), BallSim.floorContactY(), contact.Z * 0.5)
end

-- T-024 (GDD 3.8 note): launch velocity of a dive pop from `contact` with gravity g / drag k: vertical speed puts the
-- apex at absolute Y = Dive.PopApexY, the flight time is when that vertical motion comes back down to the floor
-- contact height, and solveLaunch aims at TouchMath.divePopTarget in that time. Returns (velocity, flight time).
-- Power plays no part (a dive is a save).
function TouchMath.diveVelocity(contact: Vector3, side: number, g: number, k: number): (Vector3, number)
	local floorY = BallSim.floorContactY()
	local vy = BallSim.apexLaunchSpeed(Tune.get("Dive.PopApexY") - contact.Y, g, k)
	local vertical = Trajectory.new(contact, Vector3.new(0, vy, 0), 0, nil, g, k)
	local landAt = Trajectory.timeAtHeight(vertical, floorY)
	local flight: number = if landAt and landAt > 0 then landAt else BallSim.apexDuration(vy, g, k) + 1e-3
	return BallSim.solveLaunch(contact, TouchMath.divePopTarget(contact, side), flight, g, k), flight
end

-- T-024: the dive pop trajectory for a touch at time `t` on `old` (server and predicting client; no random error).
-- Contact = positionAt(old, t), t0 = t (R-003), Dive ball feel. Returns the trajectory and its flight time.
function TouchMath.buildDive(
	old: Trajectory.Trajectory,
	t: number,
	side: number
): (Trajectory.Trajectory, number)
	local contact = Trajectory.positionAt(old, t)
	local g, k = BallSim.feelFor("Dive")
	local v0, flight = TouchMath.diveVelocity(contact, side, g, k)
	return Trajectory.new(contact, v0, t, nil, g, k), flight
end

-- T-052: does our own jump's take-off start a spike charge? Only if LMB went down on the ground and is still held
-- (`heldSinceGround`), it wasn't used by a ground action (`consumed`: bump stance / receive charge), and the take-off is
-- our charged jump (`ourJump`; a walk-off / fall never starts one).
function TouchMath.spikeStartFromGround(
	heldSinceGround: boolean,
	consumed: boolean,
	ourJump: boolean
): boolean
	return heldSinceGround and not consumed and ourJump
end

-- T-052: does touching the floor cancel a running spike charge (or whiff an armed release)? Not while airborne. A
-- charge started at take-off (`sinceTakeoff` = s since that take-off, nil for a charge started in the air) is only
-- cancelled once the character has been airborne since (`beenAirborne`) or after `grace` s, so the launch frame (still
-- on the floor) doesn't cancel it.
function TouchMath.spikeLandingCancels(
	airborne: boolean,
	beenAirborne: boolean,
	sinceTakeoff: number?,
	grace: number
): boolean
	if airborne then
		return false
	end
	if beenAirborne or sinceTakeoff == nil then
		return true
	end
	return sinceTakeoff >= grace
end

-- R-029: is a PrimaryHit press (not in stance, not serving) an air press (start the spike charge now) or a ground
-- press (T-052: charge at our take-off, if still held)? Airborne -> "air". On the floor: "air" only inside our own
-- released jump: `releasedAt` = os.clock of our last jump release (nil = none / cleared), not yet `landed` (been
-- airborne since the release and back on the floor) and at most `grace` s after the release (the frames before the
-- root leaves the floor). A walk-off has no release, so it stays "ground" until airborne.
function TouchMath.spikePressKind(
	airborne: boolean,
	releasedAt: number?,
	now: number,
	grace: number,
	landed: boolean
): "air" | "ground"
	if airborne then
		return "air"
	end
	if releasedAt == nil or landed then
		return "ground"
	end
	local since = now - releasedAt
	return if since >= 0 and since <= grace then "air" else "ground"
end

-- T-019: spike charge (0..1) after holding LMB for `heldSeconds`.
function TouchMath.spikeCharge(heldSeconds: number): number
	return math.clamp(heldSeconds / Tune.get("Spike.ChargeTime"), 0, 1)
end

-- T-019: spike launch speed at `charge` (0..1), before power: lerp(Spike.MinSpeed, Spike.MaxSpeed, charge). T-140: the
-- Config speed (TimeScale 1), so `spikeSpeed / Spike.MaxSpeed` stays the charge's share; spikeVelocity applies the scale.
function TouchMath.spikeSpeed(charge: number): number
	local lo, hi = Tune.get("Spike.MinSpeed"), Tune.get("Spike.MaxSpeed")
	return lo + (hi - lo) * math.clamp(charge, 0, 1)
end

-- T-019: spike launch velocity: the full 3D `aim` (normalised; zero -> +X) x spikeSpeed(charge) x `power`.
function TouchMath.spikeVelocity(aim: Vector3, charge: number, power: number): Vector3
	local dir = if aim.Magnitude > 1e-6 then aim.Unit else Vector3.xAxis
	return dir * BallSim.ballSpeed(TouchMath.spikeSpeed(charge)) * power -- T-140
end

-- T-019: the spike trajectory for a touch at time `t` on `old` (server and predicting client; no random error).
-- Contact = positionAt(old, t), t0 = t (R-003), Spike ball feel. Aiming into the net is allowed (net physics handles it).
function TouchMath.buildSpike(
	old: Trajectory.Trajectory,
	t: number,
	aim: Vector3,
	charge: number,
	power: number
): Trajectory.Trajectory
	local contact = Trajectory.positionAt(old, t)
	local g, k = BallSim.feelFor("Spike")
	return Trajectory.new(contact, TouchMath.spikeVelocity(aim, charge, power), t, nil, g, k)
end

local SPIKE_TO_SCAN_STEP = 0.02 -- T-068, s: flight-time scan step of buildSpikeTo
local SPIKE_TO_BISECTIONS = 24 -- T-068 (0.02 s / 2^24 ~ 1e-9 s: far below the 1e-2 landing tolerance)

-- R-166: the flatter flight time from a point to one `(dx, dy, dz)` away at launch speed `speed` (studs/s) with gravity
-- `g` and drag `k`: the shortest T whose launch |BallSim.solveLaunch| (here in scalar maths: the Stillpoint map calls
-- this ~50 times per cell) is at most `speed`. The launch speed falls from +inf (T -> 0) to its minimum and rises
-- again, so that T is where the falling branch first reaches `speed`. Lower bracket: |v0| >= |delta| / T - g T / 2 for
-- any T (drag only adds), so no T below lo = (-speed + sqrt(speed^2 + 2 g |delta|)) / g fits. Not |delta| / speed: on a
-- downward shot gravity supplies part of the drop, and a scan from there could start past the fit and return a launch
-- slower than `speed` (R-166, up to 4.6 %). lo is halved while it is not a strict lower bracket (speed at lo <= speed,
-- only reachable through rounding). Then a scan in `step` s up to `maxT` and `bisections` halvings. nil = no T <= maxT.
-- One rule for TouchMath.buildSpikeTo and BotTeam.gravityDepth.
function TouchMath.flatterFlightTime(
	dx: number,
	dy: number,
	dz: number,
	speed: number,
	g: number,
	k: number,
	maxT: number,
	step: number,
	bisections: number
): number?
	if speed <= 0 then
		return nil
	end
	local dragged = k >= Trajectory.DRAG_EPSILON
	local function speedAt(T: number): number
		local vx, vy, vz
		if dragged then
			local e = (1 - math.exp(-k * T)) / k
			local vty = -g / k
			vx, vy, vz = dx / e, vty + (dy - vty * T) / e, dz / e
		else
			vx, vy, vz = dx / T, dy / T + g * T / 2, dz / T
		end
		return math.sqrt(vx * vx + vy * vy + vz * vz)
	end
	local dist = math.sqrt(dx * dx + dy * dy + dz * dz)
	local lo = if g > 1e-9 then (-speed + math.sqrt(speed * speed + 2 * g * dist)) / g else dist / speed
	while lo > 1e-6 and speedAt(lo) <= speed do
		lo *= 0.5
	end
	local hi: number? = nil
	local T = lo
	while T + step <= maxT + 1e-9 do
		T += step
		if speedAt(T) <= speed then
			hi = T
			break
		end
		lo = T
	end
	if not hi then
		return nil
	end
	local a, b = lo, hi :: number
	for _ = 1, bisections do
		local m = (a + b) / 2
		if speedAt(m) <= speed then
			b = m
		else
			a = m
		end
	end
	return b
end

-- T-068 (Stillpoint pick): the full-power spike from `contact` that lands on `target` (its X / Z; Y = the floor
-- contact height), with the Spike ball feel, at speed Spike.MaxSpeed x `power` (default 1). `side` = the X sign of the
-- hitter's own court (-1 = side A, +1 = side B). Generalises the T-019 spike (which flies along the aim) to a point:
-- the launch is BallSim.solveLaunch(contact, target, T) for the shortest flight T whose launch speed is the full spike
-- speed (the low, direct path: TouchMath.flatterFlightTime, scan in 0.02 s steps up to Techniques.Stillpoint.MaxFlightTime,
-- then bisect; R-166). The path starts at `t0` (default 0).
-- Returns (trajectory, nil, flight time) or (nil, reason): "out" (target not inside the opponent's court), "too_far" (no flight
-- time reaches it at that speed), "antenna" (crosses the net plane outside the crossing space) or "net" (crosses
-- below Court.netTopY() + ball radius + Techniques.Stillpoint.NetClearance: the net or the tape).
function TouchMath.buildSpikeTo(
	contact: Vector3,
	target: Vector3,
	power: number?,
	side: number,
	t0: number?
): (Trajectory.Trajectory?, string?, number?)
	if target.X * side >= 0 or not Court.isIn(target) then
		return nil, "out"
	end
	local floorTarget = Vector3.new(target.X, BallSim.floorContactY(), target.Z)
	local speed = BallSim.ballSpeed(Tune.get("Spike.MaxSpeed")) * (power or 1) -- T-140
	local g, k = BallSim.feelFor("Spike")
	local dx, dy, dz = floorTarget.X - contact.X, floorTarget.Y - contact.Y, floorTarget.Z - contact.Z
	local dragged = k >= Trajectory.DRAG_EPSILON
	local found = TouchMath.flatterFlightTime(
		dx,
		dy,
		dz,
		speed,
		g,
		k,
		BallSim.flightTime(Config.Techniques.Stillpoint.MaxFlightTime), -- T-140: the search grid in ball time
		BallSim.flightTime(SPIKE_TO_SCAN_STEP),
		SPIKE_TO_BISECTIONS
	)
	if not found then
		return nil, "too_far"
	end
	local v0 = BallSim.solveLaunch(contact, floorTarget, found, g, k)
	if contact.X * side >= 0 and math.abs(v0.X) > 1e-9 then
		-- The contact is over the hitter's own side: the path crosses the net plane X = 0 (Trajectory.planeCrossTime /
		-- positionAt, in scalar maths: the map runs this for every cell).
		local dt: number? = nil
		if dragged then
			local arg = 1 - k * (0 - contact.X) / v0.X
			dt = if arg > 0 then -math.log(arg) / k else nil
		else
			dt = (0 - contact.X) / v0.X
		end
		if dt and dt > 0 then
			local y, z
			if dragged then
				local reach = (1 - math.exp(-k * dt)) / k
				local vty = -g / k
				y, z = contact.Y + vty * dt + (v0.Y - vty) * reach, contact.Z + v0.Z * reach
			else
				y, z = contact.Y + v0.Y * dt - 0.5 * g * dt * dt, contact.Z + v0.Z * dt
			end
			if math.abs(z) > BallSim.crossingHalfWidth() then
				return nil, "antenna"
			end
			if y < Court.netTopY() + BallSim.radius() + Config.Techniques.Stillpoint.NetClearance then
				return nil, "net"
			end
		end
	end
	return Trajectory.new(contact, v0, t0 or 0, nil, g, k), nil, found
end

-- T-019: the spike hitbox, a sphere (centre, radius) around the raised hitting hand of a root at CFrame `root`:
-- root + up x Spike.HandUp + horizontal facing x Spike.HandForward (+ right x Spike.HandSide, T-111), radius Spike.HitboxRadius x `hitboxMult` (Zone).
function TouchMath.spikeHand(root: CFrame, hitboxMult: number): (Vector3, number)
	local facing = TouchMath.flatUnit(root.LookVector) or Vector3.xAxis
	return root.Position
		+ Vector3.yAxis * Tune.get("Spike.HandUp")
		+ facing * Tune.get("Spike.HandForward")
		+ facing:Cross(Vector3.yAxis) * Tune.get("Spike.HandSide"),
		Tune.get("Spike.HitboxRadius") * hitboxMult
end

-- T-019: fraction (0..1) along the segment a -> b where it first touches the sphere (`centre`, `radius`), or nil.
-- 0 if a is already inside; a == b is a point test.
function TouchMath.segmentHitsSphere(a: Vector3, b: Vector3, centre: Vector3, radius: number): number?
	local f = a - centre
	local c = f:Dot(f) - radius * radius
	if c <= 0 then
		return 0
	end
	local d = b - a
	local qa = d:Dot(d)
	if qa < 1e-12 then
		return nil
	end
	local qb = 2 * f:Dot(d)
	local disc = qb * qb - 4 * qa * c
	if disc < 0 then
		return nil
	end
	local s = (-qb - math.sqrt(disc)) / (2 * qa)
	if s >= 0 and s <= 1 then
		return s
	end
	return nil
end

-- T-019: where along the ball centre's move from `from` to `to` it first enters the spike sphere of a root at `root`
-- (radius + TouchMath.touchGrowth (T-141) + `tolerance`: server Config.Net.HitTolerance, client 0), or nil.
function TouchMath.spikeSweepFraction(
	from: Vector3,
	to: Vector3,
	root: CFrame,
	hitboxMult: number,
	tolerance: number
): number?
	return TouchMath.segmentHitsShape(
		from,
		to,
		TouchMath.hitShape("Spike", root, hitboxMult),
		TouchMath.touchGrowth() + tolerance
	)
end

-- T-019: does the ball centre's move from `from` to `to` touch the spike sphere? (spikeSweepFraction ~= nil)
function TouchMath.spikeSweepHit(
	from: Vector3,
	to: Vector3,
	root: CFrame,
	hitboxMult: number,
	tolerance: number
): boolean
	return TouchMath.spikeSweepFraction(from, to, root, hitboxMult, tolerance) ~= nil
end

-- T-019: where a feint from `contact` lands: on the other side of the net (the side `contact` is not over; at the net
-- plane itself, the side the aim points to), Feint.MaxLandingDistanceFromNet from the net, along the horizontal camera
-- `aim` (character facing `look` if the camera looks straight up / down). An aim that doesn't point at least
-- Feint.MinAcrossNet across the net goes straight across instead. Y = BallSim.floorContactY().
function TouchMath.feintTarget(contact: Vector3, aim: Vector3, look: Vector3): Vector3
	local f = Config.Feint
	local dir = TouchMath.flatUnit(aim) or TouchMath.flatUnit(look) or Vector3.xAxis
	local across: number
	if math.abs(contact.X) < 1e-6 then
		across = if dir.X < 0 then -1 else 1
	else
		across = if contact.X < 0 then 1 else -1
	end
	if dir.X * across < f.MinAcrossNet then
		dir = Vector3.new(across, 0, 0)
	end
	local landX = across * Tune.get("Feint.MaxLandingDistanceFromNet")
	local s = (landX - contact.X) / dir.X
	return Vector3.new(landX, BallSim.floorContactY(), contact.Z + dir.Z * s)
end

-- T-023: the height a feint must clear where it crosses the net plane: NetTopY + Feint.NetClearance, or the highest
-- active opposing block box top (`blockerTops`, absolute Y) + Feint.BlockerClearance if that is higher.
function TouchMath.feintClearY(blockerTops: { number }?): number
	local f = Config.Feint
	local clearY = Court.netTopY() + f.NetClearance
	local tops: { number } = blockerTops or {}
	for _, top in tops do
		clearY = math.max(clearY, top + f.BlockerClearance)
	end
	return clearY
end

-- T-019: does a ball launched from `contact` with `v0` (gravity g, drag k) clear `clearY` (TouchMath.feintClearY) where
-- it crosses the net plane? A path that never crosses it counts as clearing only if `contact` is already above that.
local function feintClears(contact: Vector3, v0: Vector3, g: number, k: number, clearY: number): boolean
	local traj = Trajectory.new(contact, v0, 0, nil, g, k)
	local tc = Trajectory.planeCrossTime(traj, "X", 0)
	if not tc then
		return contact.Y >= clearY
	end
	return Trajectory.positionAt(traj, tc).Y >= clearY
end

-- T-019: flight time of a feint from `contact` to `target`: the smallest T (searched in 0.01 s steps from
-- max(horizontal distance / Feint.Speed, 0.05), so it is never faster across than Feint.Speed) up to Feint.MaxFlightTime
-- whose solveLaunch path clears the net (T-023: and the active opposing blockers' hands, `blockerTops`);
-- Feint.FallbackFlightTime if none does.
function TouchMath.feintFlightTime(
	contact: Vector3,
	target: Vector3,
	g: number,
	k: number,
	blockerTops: { number }?
): number
	local f = Config.Feint
	local clearY = TouchMath.feintClearY(blockerTops)
	local horizontal = Vector3.new(target.X - contact.X, 0, target.Z - contact.Z).Magnitude
	-- T-140: the whole search grid (start, step, limits) in ball time, so the scan visits the s = 1 flights / s.
	local s = BallSim.timeScale()
	local flight = math.max(horizontal / Tune.get("Feint.Speed"), 0.05) / s
	local i = 0
	local start = flight
	while flight <= f.MaxFlightTime / s + 1e-9 do
		if feintClears(contact, BallSim.solveLaunch(contact, target, flight, g, k), g, k, clearY) then
			return flight
		end
		i += 1
		flight = start + i * 0.01 / s
	end
	return f.FallbackFlightTime / s
end

-- T-019: the feint trajectory for a touch at time `t` on `old` (server and predicting client; no random error, no
-- power scaling: a feint is a placement, not a power shot). `look` = hitter facing, `aim` = camera LookVector.
-- T-023: `blockerTops` = top Y of every active opposing block box (TouchMath.blockTopY); the feint clears them.
function TouchMath.buildFeint(
	old: Trajectory.Trajectory,
	t: number,
	look: Vector3,
	aim: Vector3,
	blockerTops: { number }?
): Trajectory.Trajectory
	local contact = Trajectory.positionAt(old, t)
	local g, k = BallSim.feelFor("Feint")
	local target = TouchMath.feintTarget(contact, aim, look)
	local flight = TouchMath.feintFlightTime(contact, target, g, k, blockerTops)
	return Trajectory.new(contact, BallSim.solveLaunch(contact, target, flight, g, k), t, nil, g, k)
end

-- T-019: is a client-reported root position plausible? True if it is within `maxDistance` (Config.Net.RootTrustDistance)
-- of at least one of the server's recent history positions. The character is client-owned physics, so this is a sanity
-- bound against wild claims, not an exact check.
function TouchMath.rootPlausible(claimed: Vector3, recent: { Vector3 }, maxDistance: number): boolean
	return TouchMath.nearestDistance(claimed, recent) <= maxDistance
end

-- R-010: is a reported root airborne by height? `floorY` is the top of the collidable surface found by a downward ray from
-- the root (nil = nothing below within the ray, i.e. airborne). Standing height above that surface is HipHeight + half
-- the root part height; airborne once the root is more than Config.Net.AirborneHeightMargin above it.
function TouchMath.airborneByHeight(
	rootY: number,
	floorY: number?,
	hipHeight: number,
	rootHalfHeight: number
): boolean
	if floorY == nil then
		return true
	end
	return rootY - floorY > hipHeight + rootHalfHeight + Config.Net.AirborneHeightMargin
end

-- R-010: how far down the airborne ray looks: standing height + margin, plus slack so a root slightly above the margin
-- still finds its floor (beyond this, nil floor = airborne, which is the right answer anyway).
function TouchMath.airborneRayLength(hipHeight: number, rootHalfHeight: number): number
	return hipHeight + rootHalfHeight + Config.Net.AirborneHeightMargin + 1
end

-- A-020: distance from `claimed` to the nearest of `recent` (math.huge if `recent` is empty). Logged per accepted touch
-- as "[NET] root offset" so Config.Net.RootTrustDistance can be tightened with data.
function TouchMath.nearestDistance(claimed: Vector3, recent: { Vector3 }): number
	local best = math.huge
	for _, p in recent do
		best = math.min(best, (p - claimed).Magnitude)
	end
	return best
end

-- T-017: the client's guess of the server's touch power (A-009) from its last PlayerState: 1 if `stamina` covers
-- `baseCost` (x the Zone cost reduction while the Zone is active), else Stamina.ExhaustedPowerMultiplier; then x the
-- Zone power. Mirrors PlayerStateService:SpendForTouch x Zone power; the server's answer replaces it anyway.
function TouchMath.predictTouchPower(stamina: number, baseCost: number, zoneActive: boolean): number
	local power = if TouchMath.touchExhausted(stamina, baseCost, zoneActive)
		then Config.Stamina.ExhaustedPowerMultiplier
		else 1
	return power * (if zoneActive then Config.Zone.PowerMultiplier else 1)
end

-- T-027: is a touch costing `baseCost` weakened by exhaustion (stamina below its cost, Zone cost multiplier applied)?
function TouchMath.touchExhausted(stamina: number, baseCost: number, zoneActive: boolean): boolean
	local cost = baseCost * (if zoneActive then Config.Zone.StaminaCostMultiplier else 1)
	return stamina < cost
end

-- Rewound touch time (ARCHITECTURE 3): the client's claimed time clamped to [now - Config.Net.MaxRewind, now].
function TouchMath.rewindTime(clientTime: number, now: number): number
	-- R-045 / T-079: math.clamp passes NaN through, and a NaN time would poison every later comparison
	-- (history lookups, touch windows). Treat it as "no rewind".
	if clientTime ~= clientTime then
		return now
	end
	return math.clamp(clientTime, now - Config.Net.MaxRewind, now)
end

-- R-086: is a `kind` request by `requester` at (rewound) time `t` a second press on its own touch? True when the live
-- ball is `requester`'s own touch (`liveToucher`) that started at `t0` less than `guard` (default
-- Config.Net.OwnRetouchGuard) ago. Exempt: a Block request, a Serve (own toss), and a live Block / Toss / JumpToss (a
-- touch after your own block is legal; a toss isn't a touch). The server refuses it as own_touch (no AddTouch, no
-- fault); the client drops the press. A later own re-touch still faults DoubleTouch (Rules).
function TouchMath.ownRetouch(
	liveKind: string?,
	liveToucher: number?,
	requester: number,
	kind: string,
	t: number,
	t0: number,
	guard: number?
): boolean
	if kind == "Block" or kind == "Serve" then
		return false
	end
	if liveKind == nil or liveKind == "Block" or liveKind == "Toss" or liveKind == "JumpToss" then
		return false
	end
	if liveToucher == nil or liveToucher ~= requester then
		return false
	end
	local dt = t - t0
	return dt >= 0 and dt < (guard or Config.Net.OwnRetouchGuard)
end

-- R-142: may `userId` activate Stillpoint on the live ball (CheckSpikeContact)? "own_touch" = no; nil = the rules allow
-- it. A JumpToss is never a Stillpoint ball (own jump-serve toss). Otherwise the same player may play the ball again
-- after his own Block, and in 1v1 (GDD 3.13; Rules.applyTouch faults DoubleTouch only outside those cases).
function TouchMath.stillpointOwnReason(
	liveKind: string?,
	liveToucher: number?,
	userId: number,
	oneVsOne: boolean
): string?
	if liveKind == "JumpToss" then
		return "own_touch"
	end
	if liveToucher ~= nil and liveToucher == userId and liveKind ~= "Block" and not oneVsOne then
		return "own_touch"
	end
	return nil
end

-- Can a touch at rewound time `t` hit the live trajectory that started at `t0`, lands at `landTime` and became
-- authoritative at `issuedAt`? nil = yes; "no_ball" = t is at/after the landing; "stale" = the trajectory started
-- at/after t, or (R-004) t is before the server issued it: since R-003 a touch's path starts at the rewound contact
-- (t0 = t1), but no client saw it before the server processed that touch, so a second request with t in
-- (t1, issuedAt) was aimed at the old ball and loses. The first valid request within one trajectory wins.
function TouchMath.touchWindowReason(t: number, t0: number, landTime: number, issuedAt: number): string?
	if t >= landTime then
		return "no_ball"
	end
	if t0 >= t or t < issuedAt then
		return "stale"
	end
	return nil
end

-- T-268 T6 (PUBLISHED_ONLY_AUDIT T6 item 2): the `issuedAt` a touch by `userId` is judged against
-- (touchWindowReason). R-004's "issued at arrival" exists because nobody saw an answered path before the server sent
-- it, but its own requester did: his client predicted it and drew it from its t0 (the request's contact). So for the
-- live path's toucher, while that path is his own requested one (`ownRequest`: a requestTime and not a server-resolved
-- block, which he never requested), the path counts as issued at t0, and a legal own re-touch inside (t0, issuedAt)
-- (after his own Block: TouchMath.ownRetouch lets a block be played again) is not `stale`. Everyone else: unchanged.
function TouchMath.issuedFor(
	issuedAt: number,
	t0: number,
	liveToucher: number?,
	userId: number,
	ownRequest: boolean
): number
	if ownRequest and liveToucher ~= nil and liveToucher == userId then
		return math.min(issuedAt, t0)
	end
	return issuedAt
end

-- T-268 T6 (PUBLISHED_ONLY_AUDIT T6 item 1): the root a touch request sends with its `t` (an entry time interpolated
-- between the drawn frames `fromTime` -> `toTime`, TouchMath.entryTime). The hit test that found `t` ran on the ball's
-- motion relative to the body (R-046: the root moved `rootPrev` -> `rootNow` over the same frames), so the body at `t`
-- is the root moved back by the part of that move after `t`; sending `rootNow` put it up to one frame ahead
-- (0.8 studs sprinting at 30 fps) of the time it is judged at. Orientation stays `rootNow`'s. No previous root /
-- times, an empty frame, a step past Net.MaxRootStep (a teleport: relativeSegment tested the world move then), or `t`
-- at / past `toTime` (an immediate fire, R-130) = `rootNow` unchanged.
function TouchMath.rootAtTime(
	rootNow: CFrame,
	rootPrev: Vector3?,
	fromTime: number?,
	toTime: number?,
	t: number
): CFrame
	if rootPrev == nil or fromTime == nil or toTime == nil or toTime <= fromTime then
		return rootNow
	end
	if (rootNow.Position - rootPrev).Magnitude > Config.Net.MaxRootStep then
		return rootNow
	end
	local alpha = math.clamp((t - fromTime) / (toTime - fromTime), 0, 1)
	if alpha >= 1 then
		return rootNow
	end
	return rootNow - (rootNow.Position - rootPrev) * (1 - alpha)
end

-- R-075 Studio row: the end of a frame's touch sweep [a, g] on a live trajectory that lands at `landTime`: the sweep
-- stops at the landing (during Net.LandingGrace the trajectory is still live, but past landTime the path runs under
-- the floor). nil = nothing left to sweep this frame. BotService; MatchSim clips inline (also at net / tape events).
-- R-095: the start of a frame's touch sweep [gPrev, g] on a live trajectory that started at `t0` and became authoritative
-- at `issuedAt`. A touch before issuedAt is always `stale` (touchWindowReason, R-004), so the sweep never starts before
-- it: a requested trajectory (a spike) goes live on the frame the server processes the request, one trip after its
-- rewound t0, and that frame's gPrev is before issuedAt. A glided blocker whose box already holds the ball then entered
-- at the sweep start (fraction 0) and sent a Block at gPrev, refused stale every time. MatchSim starts the bots'
-- detection at visibleAt (t + latency) for the same reason. BotService.detectAll.
function TouchMath.sweepStart(gPrev: number, t0: number, issuedAt: number): number
	return math.max(gPrev, t0, issuedAt)
end

function TouchMath.sweepEnd(a: number, g: number, landTime: number): number?
	local bt = math.min(g, landTime)
	if bt <= a then
		return nil
	end
	return bt
end

-- T-021: the receive box tilt in degrees, signed: +BoxTiltFromFlat if BoxTiltFrontUp (front edge higher), else minus.
function TouchMath.receiveTiltDegrees(): number
	local tilt = Tune.get("Receive.BoxTiltFromFlat") -- T-111
	return if Config.Receive.BoxTiltFrontUp then tilt else -tilt
end

-- T-021: the receive hitbox as an oriented box (box CFrame, full size) for a root part CFrame `root`. Follows the root's
-- yaw only: centre = root + facing x Receive.BoxForward + up x Receive.BoxUp; the box looks along the horizontal
-- facing, then is rotated `tiltDeg` (default TouchMath.receiveTiltDegrees(); positive = front edge up) about its
-- sideways axis. Local size = (Width, Thickness, Length) x `hitboxMult` (Zone); no latency tolerance. Shared by the hit
-- test and the debug visualizer. T-037: BoxSize is read through Tune.get (live-tunable). T-111: so are the offsets and the
-- tilt, + right x Receive.BoxSide.
function TouchMath.receiveBox(root: CFrame, hitboxMult: number, tiltDeg: number?): (CFrame, Vector3)
	local facing = TouchMath.flatUnit(root.LookVector) or Vector3.xAxis
	local centre = root.Position
		+ facing * Tune.get("Receive.BoxForward")
		+ Vector3.yAxis * Tune.get("Receive.BoxUp")
		+ facing:Cross(Vector3.yAxis) * Tune.get("Receive.BoxSide")
	local tilt = tiltDeg or TouchMath.receiveTiltDegrees()
	local box = CFrame.new(centre, centre + facing) * CFrame.Angles(math.rad(tilt), 0, 0)
	local size = Vector3.new(
		Tune.get("Receive.BoxSize.Width"),
		Tune.get("Receive.BoxSize.Thickness"),
		Tune.get("Receive.BoxSize.Length")
	) * hitboxMult
	return box, size
end

-- One slab of the slab method: narrows [tMin, tMax] to where o + d * s lies within [-h, h]. nil = no overlap.
local function slab(o: number, d: number, h: number, tMin: number, tMax: number): (number?, number?)
	if math.abs(d) < 1e-12 then
		if math.abs(o) > h then
			return nil, nil
		end
		return tMin, tMax
	end
	local s1, s2 = (-h - o) / d, (h - o) / d
	if s1 > s2 then
		s1, s2 = s2, s1
	end
	local lo, hi = math.max(tMin, s1), math.min(tMax, s2)
	if lo > hi then
		return nil, nil
	end
	return lo, hi
end

-- T-021: does the segment a -> b touch the box (CFrame `box`, full size `size`) grown by `inflate` studs on every
-- half-extent? Returns the fraction along the segment (0..1) of the first contact, or nil. a == b is a point test.
function TouchMath.segmentHitsBox(
	a: Vector3,
	b: Vector3,
	box: CFrame,
	size: Vector3,
	inflate: number
): number?
	local la = box:PointToObjectSpace(a)
	local d = box:PointToObjectSpace(b) - la
	local half = size / 2 + Vector3.one * inflate
	local lo, hi = slab(la.X, d.X, half.X, 0, 1)
	if not lo or not hi then
		return nil
	end
	lo, hi = slab(la.Y, d.Y, half.Y, lo, hi)
	if not lo or not hi then
		return nil
	end
	lo, hi = slab(la.Z, d.Z, half.Z, lo, hi)
	return lo
end

-- T-111 part 1b (human 10:14 PM Nov 28): one shape-aware hit test. Every hitbox (Receive / Set / Block / Dive / Spike)
-- is a Box or a Sphere by its discrete `<kind>.Shape` TUNE (0 = Box, 1 = Sphere; defaults: Spike = Sphere, the rest
-- Box). A Box is the kind's oriented box (receiveBox / setBox / blockBox / diveBox / spikeBox: independent width / height
-- / depth, rotated by the receive tilt or the block lean). A Sphere is centred on the same centre (the centre offsets
-- apply to both shapes; a leaned block's sphere follows the rolled offsets) with radius `<kind>.Radius` (the spike's
-- `Spike.HitboxRadius`) x `hitboxMult`, and has no orientation. Every sweep (the *SweepFraction functions, so the
-- server's TouchService / BlockResolve, the client's ActionController, the bots' BotService checks) and the visualizer
-- go through hitShape + segmentHitsShape, so the hit test and the drawn shape can't disagree.
export type HitKind = "Receive" | "Set" | "Block" | "Dive" | "Spike"
export type Shape = {
	sphere: boolean, -- true = Sphere (centre, radius), false = Box (cframe, size)
	cframe: CFrame, -- the Box's CFrame; a Sphere's = CFrame.new(centre) (no orientation)
	size: Vector3, -- the Box's full size; a Sphere's = its bounding cube (2 x radius on every axis)
	centre: Vector3,
	radius: number, -- the Sphere's radius; a Box's = half its largest side (a drawing / editor hint, not hit-tested)
}

TouchMath.HIT_KINDS = table.freeze({ "Receive", "Set", "Block", "Dive", "Spike" } :: { HitKind })

-- Is `kind`'s hitbox a Sphere right now (`<kind>.Shape` rounded: >= 0.5 = Sphere)?
function TouchMath.shapeIsSphere(kind: HitKind): boolean
	return Tune.get(`{kind}.Shape`) >= 0.5
end

-- T-111 part 1b: the spike hitbox as a Box (Shape = 0): yaw-only, centred on spikeHand's centre, size Spike.BoxSize x
-- `hitboxMult` (Width, Height, Depth = right, up, facing).
function TouchMath.spikeBox(root: CFrame, hitboxMult: number): (CFrame, Vector3)
	local facing = TouchMath.flatUnit(root.LookVector) or Vector3.xAxis
	local centre = TouchMath.spikeHand(root, hitboxMult)
	local size = Vector3.new(
		Tune.get("Spike.BoxSize.Width"),
		Tune.get("Spike.BoxSize.Height"),
		Tune.get("Spike.BoxSize.Depth")
	) * hitboxMult
	return CFrame.new(centre, centre + facing), size
end

-- The Box form of `kind` (whatever its Shape): the kind's box function.
local function boxOf(kind: HitKind, root: CFrame, hitboxMult: number, lean: number?): (CFrame, Vector3)
	if kind == "Receive" then
		return TouchMath.receiveBox(root, hitboxMult)
	elseif kind == "Set" then
		return TouchMath.setBox(root, hitboxMult)
	elseif kind == "Block" then
		return TouchMath.blockBox(root, hitboxMult, lean)
	elseif kind == "Dive" then
		return TouchMath.diveBox(root, hitboxMult)
	end
	return TouchMath.spikeBox(root, hitboxMult)
end

local function sphereShape(centre: Vector3, radius: number): Shape
	return {
		sphere = true,
		cframe = CFrame.new(centre),
		size = Vector3.one * (2 * radius),
		centre = centre,
		radius = radius,
	}
end

-- T-111 part 1b: the hitbox of `kind` for a root at CFrame `root` (Zone multiplier `hitboxMult`; `lean` = the block
-- lean side, Block only), as its current Shape. The Box shapes are the box functions' output bit for bit, and the
-- default Spike sphere is spikeHand's, so the default shapes change no hit test.
function TouchMath.hitShape(kind: HitKind, root: CFrame, hitboxMult: number, lean: number?): Shape
	if TouchMath.shapeIsSphere(kind) then
		if kind == "Spike" then
			local centre, radius = TouchMath.spikeHand(root, hitboxMult)
			return sphereShape(centre, radius)
		end
		local box = boxOf(kind, root, hitboxMult, lean)
		return sphereShape(box.Position, Tune.get(`{kind}.Radius`) * hitboxMult)
	end
	local box, size = boxOf(kind, root, hitboxMult, lean)
	return {
		sphere = false,
		cframe = box,
		size = size,
		centre = box.Position,
		radius = math.max(size.X, size.Y, size.Z) / 2,
	}
end

-- T-111 part 1b: where along the segment a -> b (fraction 0..1) it first touches `shape` grown by `inflate` studs
-- (a Box: every half-extent, TouchMath.segmentHitsBox; a Sphere: the radius, exact, TouchMath.segmentHitsSphere), or
-- nil. a == b is a point test.
function TouchMath.segmentHitsShape(a: Vector3, b: Vector3, shape: Shape, inflate: number): number?
	if shape.sphere then
		return TouchMath.segmentHitsSphere(a, b, shape.centre, shape.radius + inflate)
	end
	return TouchMath.segmentHitsBox(a, b, shape.cframe, shape.size, inflate)
end

-- T-111 part 1b: the shape's top (absolute Y): a Sphere's centre + radius; a Box's highest corner.
function TouchMath.shapeTopY(shape: Shape): number
	if shape.sphere then
		return shape.centre.Y + shape.radius
	end
	local cf, size = shape.cframe, shape.size
	return cf.Position.Y
		+ math.abs(cf.RightVector.Y) * size.X / 2
		+ math.abs(cf.UpVector.Y) * size.Y / 2
		+ math.abs(cf.LookVector.Y) * size.Z / 2
end

-- T-021: where along the ball's move from `from` to `to` (fraction 0..1) it first touches the receive box of a root at
-- CFrame `root`, or nil if it doesn't. The ball radius (Ball.Diameter / 2) plus `tolerance` is added to each
-- half-extent (the server passes Config.Net.HitTolerance, the client 0). `hitboxMult` = Zone hitbox multiplier.
function TouchMath.receiveSweepFraction(
	from: Vector3,
	to: Vector3,
	root: CFrame,
	hitboxMult: number,
	tolerance: number
): number?
	local shape = TouchMath.hitShape("Receive", root, hitboxMult)
	return TouchMath.segmentHitsShape(from, to, shape, Config.Ball.Diameter / 2 + tolerance)
end

-- T-021: does the ball's move from `from` to `to` touch the receive box? (receiveSweepFraction ~= nil)
function TouchMath.receiveSweepHit(
	from: Vector3,
	to: Vector3,
	root: CFrame,
	hitboxMult: number,
	tolerance: number
): boolean
	return TouchMath.receiveSweepFraction(from, to, root, hitboxMult, tolerance) ~= nil
end

-- R-006: the ball path segment the server tests for a touch at rewound time `t`: from the position at
-- max(t - Net.HitSweepTime, traj.t0) to the position at t + Net.HitSweepTime. The client sends the interpolated time
-- the ball entered the hitbox (TouchMath.entryTime), so a thin hitbox crossed between two client frames is still hit.
function TouchMath.serverSweepSegment(traj: Trajectory.Trajectory, t: number): (Vector3, Vector3)
	local h = Config.Net.HitSweepTime
	return Trajectory.positionAt(traj, math.max(t - h, traj.t0)), Trajectory.positionAt(traj, t + h)
end

-- R-046: the times at the two ends of serverSweepSegment(traj, t), for looking up the root at each end.
function TouchMath.serverSweepTimes(traj: Trajectory.Trajectory, t: number): (number, number)
	local h = Config.Net.HitSweepTime
	return math.max(t - h, traj.t0), t + h
end

-- R-046: a ball move `from` -> `to` seen from a body that moved too. Each end is shifted by where the root was at
-- that end (`rootFrom`, `rootTo`) relative to the reference root `rootRef` the hitbox is built on, so the sweep tests
-- the ball's motion relative to the body. A moving player's hitbox moves during the frame; testing the world-space
-- move against the end-of-frame box is off by |v_root| x dt (frame-rate dependent). Positions only: rotation is
-- ignored (yaw changes per frame are small).
-- R-051: if any two of the three roots are more than Net.MaxRootStep apart, the root teleported (PivotTo, respawn on
-- the same root, a debug placement, a history gap): the root motion is ignored and the world segment is returned, so
-- a jump of the body never turns into a long fake ball move.
function TouchMath.bodySegment(
	from: Vector3,
	to: Vector3,
	rootFrom: Vector3,
	rootTo: Vector3,
	rootRef: Vector3
): (Vector3, Vector3)
	local maxStep = Config.Net.MaxRootStep
	if
		(rootTo - rootFrom).Magnitude > maxStep
		or (rootRef - rootFrom).Magnitude > maxStep
		or (rootRef - rootTo).Magnitude > maxStep
	then
		return from, to
	end
	return from - rootFrom + rootRef, to - rootTo + rootRef
end

-- R-046: the server form: serverSweepSegment(traj, t) with the body's motion over the sweep taken out, for a hit test on
-- the hitbox of the trusted claimed root (or the rewound sample). `rootFrom` / `rootTo` / `rootAt` = the history roots
-- at serverSweepTimes and at t itself, all on the same (history) clock: each end moves by -(rootEnd - rootAt), the
-- root's motion only. Never pass the claimed root as `rootAt`: the history trails a jumping client's root by the
-- replication delay (R-046 Pass: history 3.00 vs claimed 6.32 at the touch), and the offset between them would move
-- the whole segment by studs (every real jumping block / spike out_of_range). nil ends = no body motion known (the
-- world segment is returned unchanged).
function TouchMath.serverBodySweep(
	traj: Trajectory.Trajectory,
	t: number,
	rootFrom: Vector3?,
	rootTo: Vector3?,
	rootAt: Vector3?
): (Vector3, Vector3)
	local from, to = TouchMath.serverSweepSegment(traj, t)
	if rootFrom == nil or rootTo == nil or rootAt == nil then
		return from, to
	end
	return TouchMath.bodySegment(from, to, rootFrom, rootTo, rootAt)
end

-- T-165 part 1: how well a pressed touch was timed, for feedback only (never changes the ball). Sent to the toucher
-- alone with the server's echo of its touch (BallService: payload.grade on the toucher's copy).
export type TimingGrade = "early" | "good" | "perfect" | "late"
export type GradeKind = "Receive" | "Set" | "Spike"

-- T-165: where the contact instant `t` sits along serverSweepSegment(traj, t), as a fraction 0..1: 0.5, or less when
-- the sweep start is clamped at the path's t0 (a touch right after the last one).
function TouchMath.sweepMid(traj: Trajectory.Trajectory, t: number): number
	local tFrom, tTo = TouchMath.serverSweepTimes(traj, t)
	if tTo <= tFrom then
		return 0
	end
	return (t - tFrom) / (tTo - tFrom)
end

-- T-165: the studs a kind's server hit test grows its shape by (as receiveSweepFraction / setSweepFraction /
-- spikeSweepFraction): the receive box tests the whole ball (radius), Set / Spike test the centre (+ touchGrowth).
local function gradeInflate(kind: GradeKind, tolerance: number): number
	if kind == "Receive" then
		return Config.Ball.Diameter / 2 + tolerance
	end
	return TouchMath.touchGrowth() + tolerance
end

-- T-165: the ball's distance from the shape's centre in units of its (inflated) reach: 0 = the centre, 1 = on the
-- surface. A Box is measured per local axis and the largest wins (1 on every face, corners included); a Sphere by
-- its radius. T-203: `from` (default the shape's centre) moves the zero point (the Receive platform sweet spot); the
-- units stay the shape's inflated half-extents / radius.
function TouchMath.centreDistance(shape: Shape, p: Vector3, inflate: number, from: Vector3?): number
	local origin = from or shape.centre
	if shape.sphere then
		return (p - origin).Magnitude / math.max(shape.radius + inflate, 1e-6)
	end
	local q = shape.cframe:PointToObjectSpace(p) - shape.cframe:PointToObjectSpace(origin)
	local h = shape.size / 2 + Vector3.one * inflate
	return math.max(
		math.abs(q.X) / math.max(h.X, 1e-6),
		math.abs(q.Y) / math.max(h.Y, 1e-6),
		math.abs(q.Z) / math.max(h.Z, 1e-6)
	)
end

-- T-165: the pure grade. `fraction` = where along the sweep the ball first touched the shape (nil = no touch: no
-- grade), `mid` = the contact instant's place on the same sweep (sweepMid), `centre` = centreDistance at the contact
-- instant, `leaving` = the ball moves away from the centre there.
--   early    the ball was still outside the hitbox at the press (fraction > mid), or it is far from the centre and
--            still coming in
--   perfect  centre <= Feedback.Grade.PerfectCentre
--   good     centre <= Feedback.Grade.GoodCentre
--   late     far from the centre and already on its way out
function TouchMath.timingGrade(fraction: number?, mid: number, centre: number, leaving: boolean): TimingGrade?
	if fraction == nil then
		return nil
	end
	if fraction > mid then
		return "early"
	end
	if centre <= Tune.get("Feedback.Grade.PerfectCentre") then
		return "perfect"
	end
	if centre <= Tune.get("Feedback.Grade.GoodCentre") then
		return "good"
	end
	return if leaving then "late" else "early"
end

-- T-203 item 1 (human pick, 10:40 AM PST Dec 5): the receive platform sweet spot (the forearm midpoint), the point a
-- Receive grade is measured from: BallPhysicsEditor.RootOffset.Receive (root = contact - facing x Back - up x Down, so
-- contact = root + facing x Back + up x Down; = ReceiveContact's Forward / Up, the spec pins both). Facing = the root's
-- horizontal look, as the receive box; the Zone multiplier doesn't move it (the forearms don't grow).
function TouchMath.receiveSweetSpot(root: CFrame): Vector3
	local facing = TouchMath.flatUnit(root.LookVector) or Vector3.xAxis
	local off = Config.BallPhysicsEditor.RootOffset.Receive
	return root.Position + facing * off.Back + Vector3.yAxis * off.Down
end

-- T-203: where a kind's grade is centred: the Receive platform sweet spot, else the hitbox's own centre.
function TouchMath.gradeCentre(kind: GradeKind, root: CFrame, shape: Shape): Vector3
	if kind == "Receive" then
		return TouchMath.receiveSweetSpot(root)
	end
	return shape.centre
end

-- T-165: grade a pressed touch the server accepted on the sweep `a` -> `b` (its body-relative serverBodySweep at the
-- contact time; `mid` = sweepMid there) against `kind`'s hitbox of `root` grown by the kind's inflate + `tolerance`
-- (the server passes Net.HitTolerance, so every accepted touch has a fraction). The ball at the contact instant is
-- a:Lerp(b, mid); it is leaving when the sweep's direction points away from the grade centre there (gradeCentre: the
-- Receive platform sweet spot, T-203; the hitbox centre for Set / Spike).
function TouchMath.gradeTouch(
	kind: GradeKind,
	root: CFrame,
	hitboxMult: number,
	a: Vector3,
	b: Vector3,
	mid: number,
	tolerance: number
): TimingGrade?
	local shape = TouchMath.hitShape(kind, root, hitboxMult)
	local inflate = gradeInflate(kind, tolerance)
	local fraction = TouchMath.segmentHitsShape(a, b, shape, inflate)
	local p = a:Lerp(b, mid)
	local centre = TouchMath.gradeCentre(kind, root, shape) -- T-203: Receive = the platform sweet spot
	local leaving = (b - a):Dot(p - centre) > 0
	return TouchMath.timingGrade(fraction, mid, TouchMath.centreDistance(shape, p, inflate, centre), leaving)
end

-- T-188 part C: the public bit behind the perfect marker (FeedbackMath.publicMarker). BallService sets `perfect = true` on
-- every client's copy of a touch's broadcast when this is true (the toucher's grade is perfect and its kind is a
-- Feedback.Impact.Marker kind); the grade itself stays on the toucher's copy only. nil otherwise (payload unchanged).
function TouchMath.publicPerfect(kind: string, grade: TimingGrade?): true?
	if grade == "perfect" and (Config.Feedback.Impact.Marker :: any)[kind] == true then
		return true
	end
	return nil
end

-- T-165: the toucher's copy of a broadcast payload: the same fields plus `grade`. The shared payload (every other
-- client, the replay recorder) is never written.
function TouchMath.withGrade<T>(payload: T, grade: TimingGrade): T
	local copy = table.clone(payload :: any)
	copy.grade = grade
	return copy :: any
end

-- R-046: the client form: the ball's move this frame in the end-of-frame body frame. `rootPrev` = the root position
-- on the previous frame (nil = unknown, e.g. the first frame or a new character: the move is left unchanged),
-- `rootNow` = the root the hitbox is built on. Returns (fromRel, to): only the start moves.
function TouchMath.relativeSegment(
	from: Vector3,
	to: Vector3,
	rootPrev: Vector3?,
	rootNow: Vector3
): (Vector3, Vector3)
	if rootPrev == nil then
		return from, to
	end
	return TouchMath.bodySegment(from, to, rootPrev, rootNow, rootNow)
end

-- R-006: the time the ball entered a hitbox, from the times of the two drawn frames it was swept between and the
-- swept-hit fraction (0 = already inside at the earlier frame).
function TouchMath.entryTime(fromTime: number, toTime: number, fraction: number): number
	return fromTime + (toTime - fromTime) * fraction
end

-- R-008: an entry time interpolated across a trajectory swap can fall before the drawn path existed (the server
-- would answer `stale`); clamp it to the time the client started drawing that path. nil start = no clamp.
function TouchMath.clampEntryTime(entryTime: number, drawnStartTime: number?): number
	if drawnStartTime == nil then
		return entryTime
	end
	return math.max(entryTime, drawnStartTime)
end

-- R-130: the entry time an immediate fire (on the press / release itself: releaseReceive / releaseSet / releaseSpike /
-- tryServe) sends, or nil to arm instead. The release comes from InputEnded, before this frame's render step, so the
-- last drawn move `fromT` -> `toT` (sweep `fraction`, nil = no touch) lies wholly before the release: a ball that left
-- the box on it would fire with a time before the button went up (a one-frame late window that depends on fps).
-- Fire only when the ball is inside at the last drawn point (`insideNow`, a zero-length sweep at `toT`), never earlier
-- than that point: max(entry time, toT). A ball that enters (or crosses) after the release is the armed path's.
function TouchMath.immediateFire(insideNow: boolean, fraction: number?, fromT: number, toT: number): number?
	if not insideNow then
		return nil
	end
	local entry = if fraction then TouchMath.entryTime(fromT, toT, fraction) else toT
	return math.max(entry, toT)
end

-- T-133 receive late grace (players only; PERFECT BOTS) -------------------------------------------------------------
-- A player's receive release that comes up to Receive.LateGrace after the ball left the receive box still receives.

-- T-133: the late grace for this toucher: Receive.LateGrace (Tune, live) for a real player, 0 for a bot.
function TouchMath.receiveLateGrace(isBot: boolean): number
	if isBot then
		return 0
	end
	return math.max(Tune.get("Receive.LateGrace"), 0)
end

-- T-133 (client): the release-time request a late receive sends, or nil. `lastInsideT` = the server time of the last
-- drawn frame whose sweep touched the receive box (nil = none), `releaseT` = the server time of the release. Fires only
-- for a ball that already left (the immediate / armed paths own a ball that is inside or still coming) and only within
-- `grace` of that frame. The request carries `releaseT`: the server finds the contact itself (lateContactTime).
function TouchMath.lateReceiveFire(lastInsideT: number?, releaseT: number, grace: number): number?
	if lastInsideT == nil or grace <= 0 or lastInsideT > releaseT then
		return nil
	end
	if releaseT - lastInsideT > grace + 1e-9 then
		return nil
	end
	return releaseT
end

-- T-133 (server): the latest time tau in [max(t - grace, floor), t) on a Net.LateGraceStep grid (plus the floor itself)
-- where `hits(tau)` (the server sweep at tau against the box) is true, or nil. `t` itself is the normal test the caller
-- already ran; `floor` = TouchMath.lateReceiveFloor (never older than the path or the history).
function TouchMath.lateContactTime(
	t: number,
	floor: number,
	grace: number,
	hits: (number) -> boolean
): number?
	if grace <= 0 then
		return nil
	end
	local lo = math.max(t - grace, floor)
	if lo >= t then
		return nil
	end
	local step = Config.Net.LateGraceStep
	local tau = t - step
	while tau > lo do
		if hits(tau) then
			return tau
		end
		tau -= step
	end
	if hits(lo) then
		return lo
	end
	return nil
end

-- R-169 (A-125): the late-receive hit test at `tau`, shared by the server (TouchService.receive) and the client's
-- prediction point: the server sweep at tau (serverSweepSegment), with the body's motion taken out when `roots` gives
-- the history roots (rootFrom, rootTo at serverSweepTimes(traj, tau), rootAt at the request's t; serverBodySweep, so
-- any nil = the world segment), against the receive box of `root` x `hitboxMult` + Net.HitTolerance. `roots` = nil:
-- no body motion known (the client: the root as it has it at the release).
export type RootsAt = (number) -> (Vector3?, Vector3?, Vector3?)

function TouchMath.lateReceiveHits(
	traj: Trajectory.Trajectory,
	tau: number,
	root: CFrame,
	hitboxMult: number,
	roots: RootsAt?
): boolean
	local a, b
	if roots then
		a, b = TouchMath.serverBodySweep(traj, tau, roots(tau))
	else
		a, b = TouchMath.serverSweepSegment(traj, tau)
	end
	return TouchMath.receiveSweepHit(a, b, root, hitboxMult, Config.Net.HitTolerance)
end

-- R-202: the late receive's scan floor for a request at `t` (the server's clamped rewind time; the client's release),
-- the same expression on both sides: never before the path's t0, never more than Net.MaxRewind behind `t` itself (the
-- grace is the server's own number, so the scan may reach LateGrace past a clamped t: MaxRewind + LateGrace = 0.33 s
-- deep at most, inside Net.HistorySeconds), and, on the server, never where the sweep's first end would read a root
-- older than `historyOldest` (the oldest history sample: no clamped or extrapolated root; that scan just finds nothing
-- -> out_of_range). nil = no history bound (the client).
function TouchMath.lateReceiveFloor(traj: Trajectory.Trajectory, t: number, historyOldest: number?): number
	local floor = math.max(traj.t0, t - Config.Net.MaxRewind)
	if historyOldest and historyOldest > traj.t0 then
		floor = math.max(floor, historyOldest + Config.Net.HitSweepTime)
	end
	return floor
end

-- R-169 (A-125): the late receive's contact time for a request at `t`: lateContactTime on lateReceiveHits (the same
-- grid, box, tolerance and floor rule on both sides), or nil.
function TouchMath.lateReceiveContact(
	traj: Trajectory.Trajectory,
	t: number,
	floor: number,
	grace: number,
	root: CFrame,
	hitboxMult: number,
	roots: RootsAt?
): number?
	return TouchMath.lateContactTime(t, floor, grace, function(tau: number): boolean
		return TouchMath.lateReceiveHits(traj, tau, root, hitboxMult, roots)
	end)
end

-- R-169 (A-125), client: where a late receive's prediction starts. The send decision is unchanged (lateReceiveFire on
-- `lastInsideT`); only the prediction point moves to the contact the server will find: lateReceiveContact on the drawn
-- path `traj` at `releaseT`, floor lateReceiveFloor (R-202: the server's expression), the player's grace, the root at the release.
-- Returns (time, found): found = false when the drawn path gives no tolerant contact (drawn and server paths disagree),
-- then the time is `lastInsideT` (the box exit, the old prediction point).
-- R-171 step 2: the server first runs its ordinary check at the request time (TouchService.receive: the sweep at t
-- against the box + Net.HitTolerance = lateReceiveHits at t); a hit there is the contact (releaseT), no late scan.
function TouchMath.lateReceivePredictAt(
	traj: Trajectory.Trajectory,
	lastInsideT: number,
	releaseT: number,
	root: CFrame,
	hitboxMult: number
): (number, boolean)
	if TouchMath.lateReceiveHits(traj, releaseT, root, hitboxMult) then
		return releaseT, true
	end
	local tau = TouchMath.lateReceiveContact(
		traj,
		releaseT,
		TouchMath.lateReceiveFloor(traj, releaseT),
		TouchMath.receiveLateGrace(false),
		root,
		hitboxMult
	)
	if tau then
		return tau, true
	end
	return lastInsideT, false
end

-- T-048 serve (GDD 3.10) --------------------------------------------------------------------------------------------
-- The held ball is cosmetic until the toss, which starts at serveHoldPoint. The floater toss goes straight up
-- Serve.FloaterTossHeight with the Toss ball feel; the floater is hit inside a sphere on the punching hand (serveHand, T-080) and
-- flies, with the Serve feel and no curve, to a target `depth` past the net along the (yaw-clamped) aim, slow enough
-- to clear the net top by Serve.NetClearance (serveFlightTime). `side` = -1 for a server on side A, +1 on side B.

-- T-048: where the toss starts: root + up x Serve.HoldUp + horizontal facing x Serve.HoldForward (T-070: the held ball is
-- drawn at serveCarryPoint).
function TouchMath.serveHoldPoint(root: CFrame): Vector3
	local s = Config.Serve
	local facing = TouchMath.flatUnit(root.LookVector) or Vector3.xAxis
	return root.Position + Vector3.yAxis * s.HoldUp + facing * s.HoldForward
end

-- T-070: where the held serve ball is drawn (cosmetic): on the left palm of the ServeHold pose, Config.Anim.ServeCarry in
-- the root's space (right, up, back). The toss itself still starts at serveHoldPoint (the toss release pose reaches it).
function TouchMath.serveCarryPoint(root: CFrame): Vector3
	local c = Config.Anim.ServeCarry
	return root:PointToWorldSpace(Vector3.new(c.Right, c.Up, c.Back))
end

-- T-048: the floater toss launch velocity for a server at `root`: apex Serve.FloaterTossHeight above the start
-- (serveHoldPoint, Toss feel). T-080: plus a small horizontal drift so the ball, on the way down, passes through the
-- serve sphere centre (serveHand, on the ServePunch right hand): the descent time to the hand's height (Trajectory.
-- timeAtHeight of the vertical toss; the apex if the hand is above it) and vh = offset / reach (reach = dt without
-- drag, (1 - e^(-k dt)) / k with drag).
function TouchMath.floaterTossVelocity(root: CFrame): Vector3
	local g, k = BallSim.feelFor("Toss")
	local p0 = TouchMath.serveHoldPoint(root)
	local hand = TouchMath.serveHand(root, 1)
	local vy = BallSim.apexLaunchSpeed(Tune.get("Serve.FloaterTossHeight"), g, k)
	local vertical = Trajectory.new(p0, Vector3.new(0, vy, 0), 0, nil, g, k)
	local dt = Trajectory.timeAtHeight(vertical, hand.Y) or Trajectory.apexTime(vertical)
	if dt <= 1e-6 then
		return Vector3.new(0, vy, 0)
	end
	local reach = if k < Trajectory.DRAG_EPSILON then dt else (1 - math.exp(-k * dt)) / k
	local offset = Vector3.new(hand.X - p0.X, 0, hand.Z - p0.Z)
	return offset / reach + Vector3.new(0, vy, 0)
end

-- T-049: the jump-serve toss launch velocity from `p0` for a server facing `facing` (Toss feel g, k): the apex is at
-- world Y Serve.JumpTossApexY, Serve.JumpTossForward ahead of p0 along the horizontal facing. vy = apexLaunchSpeed
-- (no drag: sqrt(2 g (apexY - p0.Y))); vh puts the apex `forward` ahead (no drag: forward / (vy / g); with drag
-- k: forward k / (1 - e^(-k ta)), ta = ln(1 + k vy / g) / k). An apex at or below p0 tosses straight forward-flat (vy 0).
function TouchMath.jumpToss(p0: Vector3, facing: Vector3): Vector3
	local g, k = BallSim.feelFor("Toss")
	local dir = TouchMath.flatUnit(facing) or Vector3.xAxis
	local vy = BallSim.apexLaunchSpeed(Tune.get("Serve.JumpTossApexY") - p0.Y, g, k)
	local forward = Tune.get("Serve.JumpTossForward")
	if vy <= 0 then
		return Vector3.zero
	end
	local vh
	if k < Trajectory.DRAG_EPSILON then
		vh = forward / (vy / g)
	else
		local ta = math.log(1 + k * vy / g) / k
		vh = forward * k / (1 - math.exp(-k * ta))
	end
	return dir * vh + Vector3.yAxis * vy
end

-- T-049: the root X of the last grounded history sample, carried forward: `x` when this sample is grounded (not
-- `airborne`, the same test the spike's airborne check uses), else the previous value (nil = never grounded yet).
function TouchMath.carryGroundedX(previous: number?, x: number, airborne: boolean): number?
	return if airborne then previous else x
end

-- R-245 (R-073's rule, one copy for both sides): is a character airborne, from its Humanoid state's name (`Jumping` /
-- `Freefall`) or a FloorMaterial of Air? The client reads both on the same frame as its root, so the take-off flips on
-- the launch frame (FloorMaterial alone keeps the floor 2-3 frames into the flight). RootReportController's reports
-- and ActionController's lastGroundedX carry both use it. Names, not Enum items, so it loads in Lune.
function TouchMath.airborneState(stateName: string, floorIsAir: boolean): boolean
	return floorIsAir or stateName == "Jumping" or stateName == "Freefall"
end

-- R-245: the root height of a standing character (Court.FLOOR_Y + HipHeight + half the root's height). The server's
-- jump-serve take-off carry (carryTakeoffX) and TechniqueService's freeze floor clamp both read it.
function TouchMath.standingRootY(hip: number, rootHalf: number): number
	return Court.FLOOR_Y + hip + rootHalf
end

local function finiteNumber(x: number): boolean
	return x == x and math.abs(x) ~= math.huge
end

-- R-245: the server history's take-off X, by root HEIGHT, never the Humanoid state (a client-owned character's state
-- replicates without the root's interpolation delay, so it flips ~0.2 s / ~1.2 studs before the interpolated root
-- rises: two channels, no order). The interpolated root's X and Y lag together, so the point where it crosses
-- `standY` + Serve.TakeoffSlack is the real take-off point, only late in time.
--   `pos` at or under the line -> pos.X (grounded); else the previous sample `prevPos` at or under it -> the X where
--   the segment crosses the line (linear: frame-rate independent); else `previous` (the carried value). A non-finite
--   `pos` / `standY` (or a non-finite crossing) -> `previous`. nil = never seen grounded.
function TouchMath.carryTakeoffX(previous: number?, prevPos: Vector3?, pos: Vector3, standY: number): number?
	if not (finiteNumber(pos.X) and finiteNumber(pos.Y) and finiteNumber(standY)) then
		return previous
	end
	local line = standY + Tune.get("Serve.TakeoffSlack")
	if pos.Y <= line then
		return pos.X
	end
	if prevPos and finiteNumber(prevPos.X) and finiteNumber(prevPos.Y) and prevPos.Y <= line then
		local f = (line - prevPos.Y) / (pos.Y - prevPos.Y) -- pos.Y > line >= prevPos.Y: 0 <= f < 1
		local x = prevPos.X + (pos.X - prevPos.X) * f
		return if finiteNumber(x) then x else previous
	end
	return previous
end

-- R-245: the take-off X the jump-serve check judges. `reportX` = the player's own RootReport stream's last grounded X
-- (HistoryStamp.groundedXAt: root and airborne flag from one client instant), `historyX` = the server history's
-- carryTakeoffX. The report is used only within `trust` (Serve.TakeoffTrust) of the history X, so a forged stream
-- can't move a take-off back over the line; otherwise (or no report) the history X. nil history = nil (never grounded).
function TouchMath.takeoffX(reportX: number?, historyX: number?, trust: number): number?
	if historyX == nil then
		return nil
	end
	if reportX ~= nil and finiteNumber(reportX) and math.abs(reportX - historyX) <= trust then
		return reportX
	end
	return historyX
end

-- T-049: the jump-serve foot fault. The spike / feint on a JumpToss is legal only if the server's last grounded root
-- X before the contact (`lastGroundedX`) is behind `side`'s baseline (Court.behindBaseline). Landing inside the court
-- after a legal take-off is fine (the real rule). nil (never seen grounded) is a fault. Returns nil or "foot_fault".
function TouchMath.jumpServeFootFault(lastGroundedX: number?, side: Court.Side): string?
	if lastGroundedX == nil or not Court.behindBaseline(lastGroundedX, side) then
		return "foot_fault"
	end
	return nil
end

-- R-168: the client's copy of the server's serve foot-fault verdict, run before it predicts a serve hit. `tossKind`
-- = the drawn path's kind: "Toss" = the floater hit (TouchService serve: the root X at the hit behind the baseline;
-- the client fires it only on the ground), "JumpToss" = a spike / feint on the jump toss (jumpServeFootFault on the
-- last grounded root X, carried by carryGroundedX). Any other kind is not a serve: nil. `side` = the toss's side
-- (Court.sideOf its p0, as the server). Returns nil or "foot_fault".
function TouchMath.serveFootFault(
	tossKind: string?,
	rootX: number,
	lastGroundedX: number?,
	side: Court.Side
): string?
	if tossKind == "Toss" then
		return if Court.behindBaseline(rootX, side) then nil else "foot_fault"
	elseif tossKind == "JumpToss" then
		return TouchMath.jumpServeFootFault(lastGroundedX, side)
	end
	return nil
end

-- R-245: the client's jump-serve fault prediction. The client draws a foot fault only when its last grounded X is more
-- than `margin` (Serve.FootFaultPredictMargin 0.05, A-280: both sides read the same X since R-245) inside `side`'s
-- baseline; within the margin it predicts the serve and the server's verdict decides (a fault arrives as the usual
-- reject -> cancelPrediction). A wrong "fault" on a legal serve is the worse error (the ball jumps 6-7 studs onto the
-- spike). nil (never seen grounded) is still a fault. Returns nil or "foot_fault".
function TouchMath.predictJumpServeFault(lastGroundedX: number?, side: Court.Side, margin: number): string?
	if lastGroundedX == nil then
		return "foot_fault"
	end
	local outward = if side == "A" then -1 else 1
	return TouchMath.jumpServeFootFault(lastGroundedX + outward * math.max(margin, 0), side)
end

-- R-168: what the client predicts for a serve hit sent at `clientTime` on the drawn toss `old` (landing at
-- `landTime`). "hit" = no foot fault: predict the serve / spike as before. "fault" = the server will fault it
-- (ServeService:Fault): the toss drops from rest where it is at the judged time (`drop`, BallSim.faultDrop at
-- clientTime, the same call the server makes), or `drop` = nil at / past the toss's landing (the server leaves the
-- toss alone). The touch is still sent either way: the server judges.
export type ServePrediction = { kind: "hit" } | { kind: "fault", drop: Trajectory.Trajectory? }
function TouchMath.servePrediction(
	old: Trajectory.Trajectory,
	landTime: number?,
	clientTime: number,
	tossKind: string?,
	rootX: number,
	lastGroundedX: number?
): ServePrediction
	local side: Court.Side = Court.sideOf(old.p0)
	local fault = if tossKind == "JumpToss"
		then TouchMath.predictJumpServeFault(lastGroundedX, side, Tune.get("Serve.FootFaultPredictMargin"))
		else TouchMath.serveFootFault(tossKind, rootX, lastGroundedX, side)
	if fault == nil then
		return { kind = "hit" }
	end
	return { kind = "fault", drop = BallSim.faultDrop(old, landTime, clientTime) }
end

-- T-048: the floater hit sphere (centre, radius) of a root at `root`: root + up x Serve.HandUp + horizontal facing x
-- Serve.HandForward + horizontal right x Serve.HandRight (T-080: on the ServePunch right hand, tests/HitboxBody),
-- radius Serve.HitRadius x `hitboxMult` (Zone).
function TouchMath.serveHand(root: CFrame, hitboxMult: number): (Vector3, number)
	local facing = TouchMath.flatUnit(root.LookVector) or Vector3.xAxis
	local right = facing:Cross(Vector3.yAxis)
	return root.Position
		+ Vector3.yAxis * Tune.get("Serve.HandUp")
		+ facing * Tune.get("Serve.HandForward")
		+ right * Tune.get("Serve.HandRight"),
		Tune.get("Serve.HitRadius") * hitboxMult
end

-- T-048: where along the ball centre's move `from` -> `to` it first enters the serve sphere (radius + `tolerance`), or nil.
function TouchMath.serveSweepFraction(
	from: Vector3,
	to: Vector3,
	root: CFrame,
	hitboxMult: number,
	tolerance: number
): number?
	local centre, radius = TouchMath.serveHand(root, hitboxMult)
	return TouchMath.segmentHitsSphere(from, to, centre, radius + tolerance)
end

-- T-048: does the ball centre's move `from` -> `to` touch the serve sphere?
function TouchMath.serveSweepHit(
	from: Vector3,
	to: Vector3,
	root: CFrame,
	hitboxMult: number,
	tolerance: number
): boolean
	return TouchMath.serveSweepFraction(from, to, root, hitboxMult, tolerance) ~= nil
end

-- A-044: a floater serve is hit only on the falling ball (vy < 0 at the entry time), so a Zone-grown sphere can't be
-- grazed by the rising toss at chest height. Client (press, buffer, visualizer) and server use the same test.
function TouchMath.serveHittable(v: Vector3): boolean
	return v.Y < 0
end

-- A-044: the client's floater hit test on the drawn ball (ActionController press / buffer and HitboxVisualizer, tolerance
-- 0): the swept fraction of the drawn move `from` (at `fromTime`) -> `to` (at `toTime`) into the serve sphere, or nil when
-- it misses or the drawn path `traj` is not falling at the entry time (entryTime). nil `traj` / times = no falling check.
function TouchMath.serveDrawnFraction(
	from: Vector3,
	to: Vector3,
	fromTime: number?,
	toTime: number?,
	traj: Trajectory.Trajectory?,
	root: CFrame,
	hitboxMult: number
): number?
	local fraction = TouchMath.serveSweepFraction(from, to, root, hitboxMult, 0)
	if fraction == nil or traj == nil or fromTime == nil or toTime == nil then
		return fraction
	end
	local v = Trajectory.velocityAt(traj, TouchMath.entryTime(fromTime, toTime, fraction))
	return if TouchMath.serveHittable(v) then fraction else nil
end

-- A-044: the server's floater hit test at rewound time `t` on `traj`: the swept segment (serverSweepSegment) touches
-- the serve sphere (radius + `tolerance`) and the ball is falling at `t` (serveHittable). R-046: `rootFrom` / `rootTo` = the
-- history root positions at the segment's ends (serverSweepTimes) and `rootAt` = the history root at t, for the
-- body-relative sweep (serverBodySweep); nil = a still root.
function TouchMath.serveTouch(
	traj: Trajectory.Trajectory,
	t: number,
	root: CFrame,
	hitboxMult: number,
	tolerance: number,
	rootFrom: Vector3?,
	rootTo: Vector3?,
	rootAt: Vector3?
): boolean
	if not TouchMath.serveHittable(Trajectory.velocityAt(traj, t)) then
		return false
	end
	local from, to = TouchMath.serverBodySweep(traj, t, rootFrom, rootTo, rootAt)
	return TouchMath.serveSweepHit(from, to, root, hitboxMult, tolerance)
end

-- A-045.1: where an armed floater hit fires on the drawn move `from` (at `fromTime`) -> `to` (at `toTime`): the first
-- point that is inside the serve sphere, on the falling ball (serveDrawnFraction) and at most Serve.FireAboveCentre
-- above the sphere centre (the punching hand's height), so the contact is where the hand is, not the sphere's top. A
-- move that starts at or below that height uses its sphere entry (0 when it starts inside: a late press fires at
-- once). nil = not yet (still above the height) or not in the sphere. The press window is unchanged: callers still
-- use serveDrawnFraction for "the ball is in the sphere".
function TouchMath.serveFireFraction(
	from: Vector3,
	to: Vector3,
	fromTime: number?,
	toTime: number?,
	traj: Trajectory.Trajectory?,
	root: CFrame,
	hitboxMult: number
): number?
	local centre = TouchMath.serveHand(root, hitboxMult)
	local fireY = centre.Y + Tune.get("Serve.FireAboveCentre")
	local start = 0
	local q = from
	if from.Y > fireY then
		if to.Y > fireY then
			return nil
		end
		start = (from.Y - fireY) / (from.Y - to.Y)
		q = from:Lerp(to, start)
	end
	local qTime = if fromTime and toTime then TouchMath.entryTime(fromTime, toTime, start) else nil
	local rest = TouchMath.serveDrawnFraction(q, to, qTime, toTime, traj, root, hitboxMult)
	if rest == nil then
		return nil
	end
	return start + (1 - start) * rest
end

-- R-043: the root a serve toss is built from. The client's `claimed` root (the request's, nil = none sent) is trusted
-- when its position is within `trustDistance` of the server's rewound `sample` and its flat facing within `maxAngleDeg`
-- of the sample's; otherwise the sample is used and the reason is "root_mismatch" (position) or "facing_mismatch".
-- Returns (root, reason or nil).
function TouchMath.tossRoot(
	claimed: CFrame?,
	sample: CFrame,
	trustDistance: number,
	maxAngleDeg: number
): (CFrame, string?)
	if claimed == nil then
		return sample, nil
	end
	if (claimed.Position - sample.Position).Magnitude > trustDistance then
		return sample, "root_mismatch"
	end
	local a = TouchMath.flatUnit(claimed.LookVector)
	local b = TouchMath.flatUnit(sample.LookVector)
	if a and b then
		local angle = math.deg(math.acos(math.clamp(a:Dot(b), -1, 1)))
		if angle > maxAngleDeg then
			return sample, "facing_mismatch"
		end
	elseif a ~= b then
		return sample, "facing_mismatch"
	end
	return claimed, nil
end

-- R-033 Fix 2 (X-008): may a serve toss start now? The server's Humanoid state is grounded (`stateGrounded`), or a
-- downward ray from the root hit a floor `gap` studs below the root (nil = no hit) within hip + half + slack. The
-- server's FloorMaterial is not used: it is 0.2-0.5 s stale both on landing and on take-off. Returns (ok, which check
-- passed: "state" | "ray" | nil).
function TouchMath.serveTossGrounded(
	stateGrounded: boolean,
	gap: number?,
	hip: number,
	half: number,
	slack: number
): (boolean, string?)
	if stateGrounded then
		return true, "state"
	end
	if gap ~= nil and gap <= hip + half + slack then
		return true, "ray"
	end
	return false, nil
end

-- R-249: the toss's ground check, the PRESS first, then today's receipt check (never stricter than today). A press
-- sample (`pressGrounded` ~= nil: the player's own report at the toss's tossStart time, its airborne flag and the ray
-- gap from its root) that passes serveTossGrounded -> (true, "press", true). Otherwise (no press sample, or it fails)
-- the receipt check exactly as before: serveTossGrounded(receiptGrounded, receiptGap, ...) -> (ok, how, false). The
-- third value says whose root the standing Y comes from. A jump pressed within one uplink after the toss no longer
-- refuses it: the server's Humanoid state reads Jumping at receipt, but the press was on the ground.
function TouchMath.serveTossGroundedAt(
	pressGrounded: boolean?,
	pressGap: number?,
	receiptGrounded: boolean,
	receiptGap: number?,
	hip: number,
	half: number,
	slack: number
): (boolean, string?, boolean)
	if pressGrounded ~= nil and TouchMath.serveTossGrounded(pressGrounded, pressGap, hip, half, slack) then
		return true, "press", true
	end
	local ok, how = TouchMath.serveTossGrounded(receiptGrounded, receiptGap, hip, half, slack)
	return ok, how, false
end

-- T-268 T5: the receive's ground check: today's server sample, else the PRESS sample (never stricter than today).
-- `serverGrounded` = the server's own history sample at the request's rewound t (the permissive state-or-FloorMaterial
-- flag; it trails a client-owned character's landing by the uplink + interpolation, so a receive pressed on the frames
-- right after a landing was refused `not_grounded`) -> (true, "server") as today. Else `pressAirborne` = the player's
-- own reported airborne flag at t (RootReportService:FlagsAt: the client's TouchMath.airborneState read on the same
-- frame as its root, R-245; permissive across a report pair like the server's samples) == false -> (true, "press").
-- nil (no fresh report, a bot) or true -> (false, nil) = `not_grounded`. The flag alone, as BlockResolve's airborneAt:
-- no height ray (the client's touchdown-frame root can sit ~0.9 above rest, R-064, which a ray margin would refuse).
function TouchMath.receiveGroundedAt(pressAirborne: boolean?, serverGrounded: boolean): (boolean, string?)
	if serverGrounded then
		return true, "server"
	end
	if pressAirborne == false then
		return true, "press"
	end
	return false, nil
end

-- R-064 Pass (R-033 touchdown rows): a toss that fails serveTossGrounded is re-checked on later server frames while
-- t − startedAt ≤ wait (Serve.TossLandBuffer). The client sends a pending toss on its touchdown frame, and its root
-- there is up to ~0.9 studs (more at 30 fps) above rest, while the server's Humanoid state can still be Freefall,
-- so the first check can miss by a frame. Past the wait → refuse.
function TouchMath.serveTossGroundRetry(startedAt: number, t: number, wait: number): boolean
	return t - startedAt <= wait
end

-- R-033 Fix 2: the root a toss is built from, at standing height `standY` (floor hit Y + hip + half; nil = keep the
-- root's Y). X / Z and facing are kept, so the same press makes the same toss whether the server's root is still
-- settling from a hop or not.
function TouchMath.serveTossOrigin(root: CFrame, standY: number?): CFrame
	if standY == nil then
		return root
	end
	return root + Vector3.new(0, standY - root.Position.Y, 0)
end

-- R-035: the standing root Y a toss is built at: the floor hit's Y + hip + half when the downward ray (length hip +
-- half + Serve.TossGroundSlack) hit something, else the root's own Y. ServeService (from the reported root) and the
-- tossing client (its own root) both use it, so the predicted toss starts where the server's does.
function TouchMath.tossStandY(rootY: number, floorHitY: number?, hip: number, half: number): number
	return if floorHitY then floorHitY + hip + half else rootY
end

-- R-035: when a player's toss starts on the server's clock: the press time `clientTime` (untrusted; nil or not
-- finite -> `now`) clamped to [now - maxRewind, now], like a touch's rewound time. The tosser drew its predicted
-- toss from the press, so the server's path is the same path (no correction for one trip of the ball's flight).
function TouchMath.tossStart(clientTime: number?, now: number, maxRewind: number): number
	if clientTime == nil or clientTime ~= clientTime or math.abs(clientTime) == math.huge then
		return now
	end
	return math.clamp(clientTime, now - maxRewind, now)
end

-- R-035: the serve toss path, one builder for the server (ServeService) and the tosser's prediction (ActionController):
-- from `based` (the trusted root) lifted to `standY` (serveTossOrigin), starting at serveHoldPoint at `t0`; v0 =
-- jumpToss along the origin's facing for "Jump", floaterTossVelocity otherwise; the Toss ball feel.
function TouchMath.buildToss(based: CFrame, standY: number?, kind: string, t0: number): Trajectory.Trajectory
	local origin = TouchMath.serveTossOrigin(based, standY)
	local p0 = TouchMath.serveHoldPoint(origin)
	local v0 = if kind == "Jump"
		then TouchMath.jumpToss(p0, origin.LookVector)
		else TouchMath.floaterTossVelocity(origin)
	local g, k = BallSim.feelFor("Toss")
	return Trajectory.new(p0, v0, t0, nil, g, k)
end

-- T-048: the serve's horizontal direction: the flat `aim` (character facing `look` if the aim is vertical), yaw
-- clamped to +-Serve.MaxYawDegrees around straight across (-side x X). An aim pointing back (or exactly sideways)
-- goes straight across.
function TouchMath.serveDirection(aim: Vector3, look: Vector3, side: number): Vector3
	local across = Vector3.new(-side, 0, 0)
	local dir = TouchMath.flatUnit(aim) or TouchMath.flatUnit(look) or across
	local cosA = dir:Dot(across)
	if cosA <= 1e-9 then
		return across
	end
	local yaw = math.atan2(dir.Z, cosA) -- signed angle from `across` toward +Z
	local maxYaw = math.rad(Tune.get("Serve.MaxYawDegrees"))
	yaw = math.clamp(yaw, -maxYaw, maxYaw)
	return Vector3.new(across.X * math.cos(yaw), 0, math.sin(yaw))
end

-- T-048: how far past the net a serve lands: lerp(ShortDepth, LongDepth, 1 - |pitch| / 90) x power.
function TouchMath.serveDepth(pitchDeg: number, power: number): number
	local p = math.abs(math.clamp(pitchDeg, -90, 90))
	local short, long = Tune.get("Serve.ShortDepth"), Tune.get("Serve.LongDepth")
	return (short + (long - short) * (1 - p / 90)) * power
end

-- T-048: the serve's floor target from `contact`: on the serveDirection line at X = -side x serveDepth, Y = floor contact,
-- |Z| <= Court.halfWidth() - Serve.SideMargin (R-026).
function TouchMath.serveTarget(
	contact: Vector3,
	aim: Vector3,
	look: Vector3,
	side: number,
	power: number
): Vector3
	local dir = TouchMath.serveDirection(aim, look, side)
	local x = -side * TouchMath.serveDepth(TouchMath.pitchDegrees(aim), power)
	local s = (x - contact.X) / dir.X
	-- R-026: the yaw clamp alone lets a wide aim at full depth land out / hit an antenna; clamp the landing point's Z
	-- inside the sidelines (MaxYawDegrees stays the outer bound). buildServe solves from the target, so the
	-- direction follows the clamped point.
	local maxZ = Court.halfWidth() - Tune.get("Serve.SideMargin")
	return Vector3.new(x, BallSim.floorContactY(), math.clamp(contact.Z + dir.Z * s, -maxZ, maxZ))
end

-- T-048: height of the solved serve path (contact -> target in `flight` s, gravity g, drag k) where it crosses X = 0;
-- the contact height if it never crosses.
function TouchMath.serveNetCrossingY(
	contact: Vector3,
	target: Vector3,
	flight: number,
	g: number,
	k: number
): number
	local traj = Trajectory.new(contact, BallSim.solveLaunch(contact, target, flight, g, k), 0, nil, g, k)
	local tc = Trajectory.planeCrossTime(traj, "X", 0)
	if not tc then
		return contact.Y
	end
	return Trajectory.positionAt(traj, tc).Y
end

local SERVE_MIN_FLIGHT = 0.3 -- T-048, s: the net-clearance search starts here
local SERVE_BISECTIONS = 40 -- T-048

-- T-048: the serve's flight time and the smallest flight that clears the net, (T, Tclear). Tclear = the smallest T in
-- [0.3, Serve.MaxFlightTime] whose path crosses X = 0 at least Court.netTopY() + Serve.NetClearance high (bisection,
-- 40 iterations; the crossing height grows with T); MaxFlightTime if even that can't clear.
-- T = max(Serve.FloaterFlightTime, Tclear).
function TouchMath.serveFlightTime(contact: Vector3, target: Vector3, g: number, k: number): (number, number)
	local clearY = Court.netTopY() + Tune.get("Serve.NetClearance")
	local lo, hi = BallSim.flightTime(SERVE_MIN_FLIGHT), BallSim.flightTime(Config.Serve.MaxFlightTime) -- T-140
	local tClear: number
	if TouchMath.serveNetCrossingY(contact, target, lo, g, k) >= clearY then
		tClear = lo
	elseif TouchMath.serveNetCrossingY(contact, target, hi, g, k) < clearY then
		tClear = hi
	else
		for _ = 1, SERVE_BISECTIONS do
			local m = (lo + hi) / 2
			if TouchMath.serveNetCrossingY(contact, target, m, g, k) >= clearY then
				hi = m
			else
				lo = m
			end
		end
		tClear = hi
	end
	return math.max(BallSim.flightTime(Tune.get("Serve.FloaterFlightTime")), tClear), tClear -- T-140
end

-- T-048: the floater serve trajectory for a hit at time `t` on the toss `old` (server and predicting client).
-- `look` = server's facing (fallback when the aim is vertical), `aim` = camera LookVector (yaw -> direction, pitch ->
-- depth), `side` = -1 on side A / +1 on side B, `power` scales the depth. Serve ball feel, no curve.
function TouchMath.buildServe(
	old: Trajectory.Trajectory,
	t: number,
	look: Vector3,
	aim: Vector3,
	side: number,
	power: number
): Trajectory.Trajectory
	local contact = Trajectory.positionAt(old, t)
	local g, k = BallSim.feelFor("Serve")
	local target = TouchMath.serveTarget(contact, aim, look, side, power)
	local flight = TouchMath.serveFlightTime(contact, target, g, k)
	return Trajectory.new(contact, BallSim.solveLaunch(contact, target, flight, g, k), t, nil, g, k)
end

-- R-121: the refusals every touch-like request gets before any ball check, in this order: the replay menu is open
-- (T-086), then the world is frozen now or the request's game time was read inside a freeze (T-067). TouchService's
-- TouchRequest handler and the Stillpoint activation check (CheckSpikeContact) both ask here, so the two can't drift
-- apart again. nil = go on to the ball checks. (The T-118 spectator refusal stays at each handler's top, where
-- RoleService logs it under the handler's own remote; TechniqueService refuses a spectator before CheckSpikeContact.)
-- T-268 K5: first of all, a player who is not on the running match's roster yet (joined mid-rally; the rally-start
-- hand-off adds him) touches nothing: "not_on_roster" (TouchMath.offRoster decides the fact).
export type PreFacts = {
	offRoster: boolean?, -- TouchMath.offRoster(...); nil = false
	inReplay: boolean,
	frozen: boolean, -- GameClock.isFrozen()
	insideFreeze: boolean, -- GameClock.insideFreeze(request.clientTime)
}

-- T-268 K5 (PUBLISHED_ONLY_AUDIT K5): is this toucher a player who is off the roster while a match runs? Only a real
-- player (`isPlayer`) can be: bots are always on their team. `matchOn` = a bots match is running (BotService
-- state.matchOn); with no match (practice, dummies, bots off) nobody has a roster and everybody may touch. `team` =
-- BotService:TeamOfPlayer (nil = not on team A's roster).
function TouchMath.offRoster(matchOn: boolean, isPlayer: boolean, team: string?): boolean
	return matchOn and isPlayer and team == nil
end

function TouchMath.preReason(f: PreFacts): string?
	if f.offRoster == true then
		return "not_on_roster"
	end
	if f.inReplay then
		return "in_replay"
	end
	if f.frozen or f.insideFreeze then
		return "frozen"
	end
	return nil
end

-- T-048: may `userId` send a `requestKind` touch on the live ball (`liveKind`, `liveToucher`; nil = no live ball)?
-- nil = yes. A Toss can only be hit by its toucher, and only with a Serve ("toss": anyone else / any other kind).
-- T-049: a JumpToss only by its toucher, and only with a Spike or Feint ("toss" otherwise). A Serve needs a live
-- Toss ("not_toss").
function TouchMath.tossTouchReason(
	liveKind: string?,
	liveToucher: number?,
	userId: number,
	requestKind: string
): string?
	if liveKind == "Toss" then
		if liveToucher == nil or liveToucher ~= userId or requestKind ~= "Serve" then
			return "toss"
		end
		return nil
	end
	if liveKind == "JumpToss" then
		if
			liveToucher == nil
			or liveToucher ~= userId
			or (requestKind ~= "Spike" and requestKind ~= "Feint")
		then
			return "toss"
		end
		return nil
	end
	if requestKind == "Serve" and liveKind ~= nil then
		return "not_toss"
	end
	return nil
end

return TouchMath
