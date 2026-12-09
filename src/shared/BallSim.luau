--!strict
--!native
-- Ball collision planning (T-006, T-010, ARCHITECTURE 3.6, GDD 3.1 / 3.13). Pure: no Instance / `game` access.
--
-- Given a Trajectory, works out analytically what happens next:
--   * the floor: the ball's bottom touches it, i.e. the centre reaches Court.FLOOR_Y + radius. In/out is judged
--     at the landing position's X/Z (the point under the centre).
--   * the net plane (X = 0), first crossing before landing:
--       - |z| > Court.halfWidth() - radius (touches an antenna or passes outside it) -> antenna fault
--       - else y < net top -> net hit (bounce)
--       - else y < net top + radius -> tape (T-014): the ball grazes the tape and continues over, slowed
--       - else clean crossing
-- BallService calls `plan` once per trajectory and then only compares times on Heartbeat.

local Config = require("./Config")
local Court = require("./Court")
local Trajectory = require("./Trajectory")
local Tune = require("./Tune")
local Types = require("./Types")

type Trajectory = Trajectory.Trajectory

export type FaultReason = "Antenna"

export type Plan = {
	landTime: number,
	landPos: Vector3, -- ball centre at landing (Y = Court.FLOOR_Y + radius)
	netTime: number?, -- set if the ball hits the net before landing
	netPos: Vector3?,
	tapeTime: number?, -- set if the ball grazes the net tape before landing (T-014)
	tapePos: Vector3?,
	faultTime: number?, -- set if the ball commits a fault (rally ends here) before landing
	faultPos: Vector3?,
	faultReason: FaultReason?,
}

local BallSim = {}

function BallSim.radius(): number
	return Config.Ball.Diameter / 2
end

-- Height of the ball centre when it rests on / touches the floor.
function BallSim.floorContactY(): number
	return Court.FLOOR_Y + BallSim.radius()
end

-- T-030: the ground shadow's diameter and transparency for a ball whose centre is `height` studs above
-- floorContactY(). Lerps from the Low values on the floor to the High values at Config.Ball.ShadowFadeHeight.
-- T-154: the High scale is the bigger one (a high ball casts a large, faint circle; small and dark at contact). The five
-- Shadow* values are TuneList entries (the Ball Physics editor's Advanced "Ball shadow" rows), read at use time.
function BallSim.shadow(height: number): (number, number)
	local fade = math.max(Tune.get("Ball.ShadowFadeHeight"), 1e-3)
	local a = math.clamp(height / fade, 0, 1)
	local low, high = Tune.get("Ball.ShadowScaleLow"), Tune.get("Ball.ShadowScaleHigh")
	local tLow, tHigh = Tune.get("Ball.ShadowTransparencyLow"), Tune.get("Ball.ShadowTransparencyHigh")
	return Config.Ball.Diameter * (low + (high - low) * a), tLow + (tHigh - tLow) * a
end

-- Half of the net's extent along Z (net overhangs the sidelines by Config.Court.NetOverhang).
function BallSim.netHalfWidth(): number
	return Court.halfWidth() + Config.Court.NetOverhang
end

-- Largest |z| of the ball centre at the net plane that still counts as inside the crossing space
-- (the antennas stand on the sidelines; the ball must not touch them).
function BallSim.crossingHalfWidth(): number
	return Court.halfWidth() - BallSim.radius()
end

-- R-003: has the landing planned at `landTime` become final at server time `now`? The ball is drawn resting at
-- landTime as before, but the rally only ends Config.Net.LandingGrace later, so a lag-compensated touch whose rewound
-- time is before landTime can still arrive and win. T-268 T3: LandingGrace = MaxRewind (a touch is rewound at most
-- that far, so any request that can still be accepted arrives inside the grace). `grace` overrides it (rows / mutants).
function BallSim.landingFinal(landTime: number, now: number, grace: number?): boolean
	return now >= landTime + (grace or Config.Net.LandingGrace)
end

-- T-268 T2 (PUBLISHED_ONLY_AUDIT): which path is a touch at rewound time `t`, judged at server time `now`, played on?
-- The server's live path is the newest of a chain: a net bounce, a tape deflection or an antenna drop replaces the path
-- at its event time at once (clients draw it), but a lagged client can still have touched the ball before the event.
-- `eventTimes[k]` is the event time that replaced path k + 1 by path k (newest first; path 1 = the live one, a touch or
-- launch ends the chain). Returns k: path k + 1 is chosen over path k while t is before the event that ended it and
-- `now` is still within `grace` (default Net.MaxRewind: a touch is rewound at most that far, so a later request can't
-- reach before the event anyway) of that event. The chosen path ends at eventTimes[k - 1] (a touch at or after it is
-- no_ball on that path).
function BallSim.pathIndexAt(eventTimes: { number }, t: number, now: number, grace: number?): number
	local g = grace or Config.Net.MaxRewind
	local k = 1
	while k <= #eventTimes do
		local ev = eventTimes[k]
		if not (t < ev and now - ev <= g) then
			break
		end
		k += 1
	end
	return k
end

function BallSim.plan(traj: Trajectory): Plan
	local landTime, landPos = Trajectory.landing(traj, BallSim.floorContactY())
	local plan: Plan = { landTime = landTime, landPos = landPos }

	local crossTime = Trajectory.planeCrossTime(traj, "X", 0, landTime)
	if crossTime and crossTime < landTime then
		local pos = Trajectory.positionAt(traj, crossTime)
		if math.abs(pos.Z) > BallSim.crossingHalfWidth() then
			plan.faultTime = crossTime
			plan.faultPos = pos
			plan.faultReason = "Antenna"
		elseif pos.Y < Court.netTopY() then
			plan.netTime = crossTime
			plan.netPos = pos
		elseif pos.Y < Court.netTopY() + BallSim.radius() then
			plan.tapeTime = crossTime
			plan.tapePos = pos
		end
	end
	return plan
end

-- New trajectory starting at the net hit: X velocity reflected and scaled by `damping`
-- (default Config.Ball.NetDamping), Y/Z velocity kept. Curves are dropped (their velocity at the hit is
-- folded into v0). p0.X is snapped to exactly 0 so the new path never re-reports the net plane.
function BallSim.netBounce(traj: Trajectory, t: number, damping: number?): Trajectory
	local k = damping or Config.Ball.NetDamping
	local pos = Trajectory.positionAt(traj, t)
	local vel = Trajectory.velocityAt(traj, t)
	return Trajectory.new(
		Vector3.new(0, pos.Y, pos.Z),
		Vector3.new(-vel.X * k, vel.Y, vel.Z),
		t,
		nil,
		traj.gravity,
		traj.drag
	)
end

-- New trajectory after grazing the net tape (T-014): the ball continues over the net (same X direction) with
-- horizontal velocity x `damping` (default Config.Ball.TapeDamping) and vertical velocity max(vy, 0) x damping,
-- so it pops up slightly or dies over the net. Curves are dropped; p0.X is snapped to exactly 0 so the new
-- path never re-reports the net plane.
function BallSim.tapeDeflect(traj: Trajectory, t: number, damping: number?): Trajectory
	local k = damping or Config.Ball.TapeDamping
	local pos = Trajectory.positionAt(traj, t)
	local vel = Trajectory.velocityAt(traj, t)
	return Trajectory.new(
		Vector3.new(0, pos.Y, pos.Z),
		Vector3.new(vel.X * k, math.max(vel.Y, 0) * k, vel.Z * k),
		t,
		nil,
		traj.gravity,
		traj.drag
	)
end

-- New trajectory after a fault: the ball stops where it is at `t` and drops straight down (no curves,
-- zero velocity). Used for antenna faults; it has no net crossing, so its plan only contains the landing.
-- Gravity and drag are carried over (A-011).
function BallSim.dropAt(traj: Trajectory, t: number): Trajectory
	return Trajectory.new(Trajectory.positionAt(traj, t), Vector3.zero, t, nil, traj.gravity, traj.drag)
end

-- R-122: the drop for a serve fault received at `t` on a toss that lands at `landTime`. A fault judged at a rewound time
-- can arrive after the toss already reached the floor (the toss stays live for Net.LandingGrace): dropping it there
-- would start the drop below the floor contact height and draw the ball buried. Returns nil when `t` >= `landTime`
-- (or no landTime): the caller leaves the toss alone and its own landing finishes it.
function BallSim.faultDrop(traj: Trajectory, landTime: number?, t: number): Trajectory?
	if landTime == nil or t >= landTime then
		return nil
	end
	return BallSim.dropAt(traj, t)
end

-- T-140 (human 7:47 AM Dec 1: "make the ball travel 30 percent slower"): Ball.TimeScale s (TuneList, live). Every
-- ball flight runs at s x the speed along the SAME path: with linear drag, p(t) is unchanged at t / s when launch
-- velocity x s, gravity x s^2 and drag x s. Applied once, here: feelFor returns gravity x s^2 and drag x s; every
-- Config time that is "how long the ball takes" goes through flightTime (/ s) and every Config ball speed through
-- ballSpeed (x s), so a builder that aims at a point in a Config time, or launches at a Config speed, draws the s = 1
-- path, only slower. Characters (jump, run, dive, charge, reaction) are never scaled: players and bots get more time.
function BallSim.timeScale(): number
	local s = Tune.get("Ball.TimeScale")
	assert(s > 0 and s == s and s ~= math.huge, "BallSim: Ball.TimeScale must be a finite number > 0")
	return s
end

-- T-140: a Config ball flight time (seconds at TimeScale 1) in real seconds: `seconds` / s.
function BallSim.flightTime(seconds: number): number
	return seconds / BallSim.timeScale()
end

-- T-140: a Config ball speed (studs/s at TimeScale 1) in real studs/s: `speed` x s.
function BallSim.ballSpeed(speed: number): number
	return speed * BallSim.timeScale()
end

-- Gravity and drag for a touch kind (GDD 3.1b one ball, T-155): gravity = Ball.Gravity x (1 + BallFeel.<kind>.Spin),
-- drag = BallFeel.<kind>.Drag where that override exists (Spike / Serve / Toss), else the one Ball.Drag; T-140: times
-- s^2 and s (Ball.TimeScale). Unknown kinds use BallFeel.Default (Spin 0, Ball.Drag). Live Tune values (T-031).
function BallSim.feelFor(kind: Types.TouchKind?): (number, number)
	local s = BallSim.timeScale()
	local spinPath = if kind then `BallFeel.{kind}.Spin` else nil
	local spin = if spinPath and Tune.isListed(spinPath)
		then Tune.get(spinPath)
		else Config.BallFeel.Default.Spin
	local dragPath = if kind then `BallFeel.{kind}.Drag` else nil
	local drag = if dragPath and Tune.isListed(dragPath) then Tune.get(dragPath) else Tune.get("Ball.Drag")
	return Config.Ball.Gravity * (1 + spin) * s * s, drag * s
end

-- Launch velocity so a ball leaving p0 passes through `target` exactly `flightTime` seconds later (no curves).
-- No drag: v0 = (target - p0) / T + (0, g T / 2, 0). With drag k (T-016): e = (1 - e^(-kT)) / k,
-- v0x = dx / e, v0z = dz / e, v0y = vty + (dy - vty T) / e with vty = -g / k. `gravity` defaults to
-- Config.Ball.Gravity, `drag` to 0. Used by the practice machine (T-013), touches, and anything that aims at a point.
function BallSim.solveLaunch(
	p0: Vector3,
	target: Vector3,
	flightTime: number,
	gravity: number?,
	drag: number?
): Vector3
	assert(flightTime > 0, "BallSim.solveLaunch: flightTime must be > 0")
	local g = gravity or Config.Ball.Gravity
	local k = drag or 0
	local delta = target - p0
	if k < Trajectory.DRAG_EPSILON then
		return delta / flightTime + Vector3.new(0, g * flightTime / 2, 0)
	end
	local e = (1 - math.exp(-k * flightTime)) / k
	local vty = -g / k
	return Vector3.new(delta.X / e, vty + (delta.Y - vty * flightTime) / e, delta.Z / e)
end

-- Initial vertical speed whose apex is `rise` studs above the start (rise >= 0), with gravity g and drag k.
-- No drag: sqrt(2 g rise). With drag the rise is (g / k^2)(u - ln(1 + u)) with u = k vy / g, monotonic in u,
-- solved by bracketing + bisection (relative tolerance 1e-10).
function BallSim.apexLaunchSpeed(rise: number, gravity: number?, drag: number?): number
	local g = gravity or Config.Ball.Gravity
	local k = drag or 0
	if rise <= 0 then
		return 0
	end
	if k < Trajectory.DRAG_EPSILON then
		return math.sqrt(2 * g * rise)
	end
	local function riseOf(u: number): number
		return g / (k * k) * (u - math.log(1 + u))
	end
	local lo, hi = 0, 1
	while riseOf(hi) < rise do
		lo = hi
		hi *= 2
	end
	for _ = 1, 200 do
		local m = (lo + hi) / 2
		if riseOf(m) < rise then
			lo = m
		else
			hi = m
		end
		if hi - lo <= 1e-10 * hi then
			break
		end
	end
	return (lo + hi) / 2 * g / k
end

-- Seconds from launch to the apex for an initial vertical speed vy (> 0): vy / g, or ln(1 + k vy / g) / k.
function BallSim.apexDuration(vy: number, gravity: number?, drag: number?): number
	local g = gravity or Config.Ball.Gravity
	local k = drag or 0
	if vy <= 0 then
		return 0
	end
	if k < Trajectory.DRAG_EPSILON then
		return vy / g
	end
	return math.log(1 + k * vy / g) / k
end

return BallSim
