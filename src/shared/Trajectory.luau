--!strict
-- Analytic ball trajectories (T-004, ARCHITECTURE 3, GDD 3.1). Pure: no Instance / `game` access.
--
-- position(t) = p0 + v0*dt + (0, -g*dt^2/2, 0) + Σ amp * (sin(2π f dt + phase) - sin(phase)),   dt = t - t0
--
-- Times passed in and returned are ABSOLUTE (same clock as t0, i.e. workspace:GetServerTimeNow()).
--
-- Curves are LATERAL: their amplitude must have Y == 0 (asserted in `new`). That keeps the vertical motion a
-- pure parabola, so apexTime / timeAtHeight / landing are exact closed-form even with curves. Only
-- planeCrossTime needs numeric root finding when curves are present (see there).
--
-- Gravity: defaults to Config.Ball.Gravity. Tests (or anything else) can inject a different value with the
-- optional `gravity` argument of `new`; it is stored on the trajectory, so every query uses the same g.

local Config = require("./Config")
local Types = require("./Types")

export type Curve = Types.Curve

export type Trajectory = {
	p0: Vector3,
	v0: Vector3,
	t0: number,
	curves: { Curve }?,
	gravity: number,
}

local TWO_PI = 2 * math.pi

-- planeCrossTime numeric search (only used with curves).
local ROOT_TOLERANCE = 1e-4 -- seconds; bisection stops when the bracket is this narrow
local MAX_SAMPLE_STEP = 0.01 -- seconds; coarse scan step (smaller for high-frequency curves)
local SAMPLES_PER_PERIOD = 8 -- scan step <= period / this, so a sign change is not skipped
local DEFAULT_HORIZON = 10 -- seconds after t0 to scan when there is no linear motion along the axis
local START_EPSILON = 1e-6 -- seconds; scanning starts just after t0 so "first t > t0" excludes t0 itself

local Trajectory = {}

local function curveOffset(curves: { Curve }?, dt: number): Vector3
	if not curves then
		return Vector3.zero
	end
	local sum = Vector3.zero
	for _, c in curves do
		sum += c.amplitude * (math.sin(TWO_PI * c.frequency * dt + c.phase) - math.sin(c.phase))
	end
	return sum
end

local function curveVelocity(curves: { Curve }?, dt: number): Vector3
	if not curves then
		return Vector3.zero
	end
	local sum = Vector3.zero
	for _, c in curves do
		local w = TWO_PI * c.frequency
		sum += c.amplitude * (w * math.cos(w * dt + c.phase))
	end
	return sum
end

local function axisOf(v: Vector3, axis: "X" | "Z"): number
	return if axis == "X" then v.X else v.Z
end

function Trajectory.new(
	p0: Vector3,
	v0: Vector3,
	t0: number,
	curves: { Curve }?,
	gravity: number?
): Trajectory
	local g = gravity or Config.Ball.Gravity
	assert(g > 0 and g == g and g ~= math.huge, "Trajectory: gravity must be a finite number > 0")
	if curves then
		for i, c in curves do
			assert(c.amplitude.Y == 0, `Trajectory: curve {i} must be lateral (amplitude.Y == 0)`)
			assert(c.frequency >= 0, `Trajectory: curve {i} frequency must be >= 0`)
		end
		if #curves == 0 then
			curves = nil
		end
	end
	return {
		p0 = p0,
		v0 = v0,
		t0 = t0,
		curves = curves,
		gravity = g,
	}
end

function Trajectory.positionAt(traj: Trajectory, t: number): Vector3
	local dt = t - traj.t0
	local gravityDrop = Vector3.new(0, -0.5 * traj.gravity * dt * dt, 0)
	return traj.p0 + traj.v0 * dt + gravityDrop + curveOffset(traj.curves, dt)
end

function Trajectory.velocityAt(traj: Trajectory, t: number): Vector3
	local dt = t - traj.t0
	return traj.v0 + Vector3.new(0, -traj.gravity * dt, 0) + curveVelocity(traj.curves, dt)
end

-- Absolute time of the highest point; t0 if the ball is not rising at t0.
function Trajectory.apexTime(traj: Trajectory): number
	local vy = traj.v0.Y
	if vy <= 0 then
		return traj.t0
	end
	return traj.t0 + vy / traj.gravity
end

-- Absolute time of the LATER (descending) root of position.Y == y, or nil if the ball never reaches y
-- at or after t0.
function Trajectory.timeAtHeight(traj: Trajectory, y: number): number?
	local g = traj.gravity
	local vy = traj.v0.Y
	-- -g/2 dt^2 + vy dt + (p0.Y - y) = 0  ->  later root dt = (vy + sqrt(vy^2 + 2 g (p0.Y - y))) / g
	local disc = vy * vy + 2 * g * (traj.p0.Y - y)
	if disc < 0 then
		return nil
	end
	local dt = (vy + math.sqrt(disc)) / g
	if dt < 0 then
		return nil
	end
	return traj.t0 + dt
end

-- Time and position where the ball (descending) reaches floorY. If it never reaches floorY (it starts below
-- floorY and never rises to it), returns t0 and p0: the ball is already on/through the floor.
function Trajectory.landing(traj: Trajectory, floorY: number): (number, Vector3)
	local t = Trajectory.timeAtHeight(traj, floorY)
	if not t then
		return traj.t0, traj.p0
	end
	local pos = Trajectory.positionAt(traj, t)
	-- Y is analytic; snap away float noise so callers can compare against floorY exactly.
	return t, Vector3.new(pos.X, floorY, pos.Z)
end

-- First absolute time t > t0 where position.<axis> == value, or nil if it never happens.
--
-- Without curves this is exact (linear motion). With curves it scans forward in steps no longer than
-- 1/8 of the shortest curve period (and at most 0.01 s), then bisects the first sign change down to 1e-4 s.
-- The scan window ends where the linear part alone is farther from the plane than the curves can ever
-- reach (Σ 2|amp|), or `horizon` (absolute time) if given, or t0 + 10 s if there is no linear motion.
-- A tangent touch that does not change sign within one scan step can be missed.
function Trajectory.planeCrossTime(
	traj: Trajectory,
	axis: "X" | "Z",
	value: number,
	horizon: number?
): number?
	local p = axisOf(traj.p0, axis)
	local v = axisOf(traj.v0, axis)
	local curves = traj.curves

	if not curves then
		if v == 0 then
			return nil
		end
		local dt = (value - p) / v
		if dt <= 0 then
			return nil
		end
		return traj.t0 + dt
	end

	local reach = 0 -- max |curve offset| along the axis
	local maxFrequency = 0
	for _, c in curves do
		reach += 2 * math.abs(axisOf(c.amplitude, axis))
		maxFrequency = math.max(maxFrequency, c.frequency)
	end

	local maxDt: number
	if horizon then
		maxDt = horizon - traj.t0
	elseif v ~= 0 then
		maxDt = (math.abs(value - p) + reach) / math.abs(v)
	else
		maxDt = DEFAULT_HORIZON
	end
	if maxDt <= 0 then
		return nil
	end

	local step = MAX_SAMPLE_STEP
	if maxFrequency > 0 then
		step = math.min(step, 1 / (maxFrequency * SAMPLES_PER_PERIOD))
	end

	local function f(dt: number): number
		return p + v * dt + axisOf(curveOffset(curves, dt), axis) - value
	end

	local a = START_EPSILON
	local fa = f(a)
	if fa == 0 then
		return traj.t0 + a
	end
	while a < maxDt do
		local b = math.min(a + step, maxDt)
		local fb = f(b)
		if fb == 0 then
			return traj.t0 + b
		end
		if (fa < 0) ~= (fb < 0) then
			-- bisect [a, b]
			while b - a > ROOT_TOLERANCE do
				local m = (a + b) / 2
				local fm = f(m)
				if (fa < 0) == (fm < 0) then
					a, fa = m, fm
				else
					b = m
				end
			end
			return traj.t0 + (a + b) / 2
		end
		a, fa = b, fb
	end
	return nil
end

return Trajectory
