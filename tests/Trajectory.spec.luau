--!strict
-- Trajectory (T-004). Gravity is injected (g = 80) via Trajectory.new's optional argument, not read from Config.

local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local G = 80

local function basic(t0: number?)
	return Trajectory.new(Vector3.new(0, 10, 0), Vector3.new(10, 20, 0), t0 or 0, nil, G)
end

return function(test)
	test("apexTime and apex position", function()
		local traj = basic()
		expect.near(Trajectory.apexTime(traj), 0.25)
		expect.vecNear(Trajectory.positionAt(traj, 0.25), Vector3.new(2.5, 12.5, 0))
	end)

	test("landing at floorY = 0", function()
		local t, pos = Trajectory.landing(basic(), 0)
		expect.near(t, (2 + math.sqrt(20)) / 8)
		expect.near(t, 0.809017, 1e-6)
		expect.vecNear(pos, Vector3.new(8.09017, 0, 0), 1e-5)
	end)

	test("timeAtHeight above apex is nil", function()
		expect.equal(Trajectory.timeAtHeight(basic(), 13), nil)
	end)

	test("timeAtHeight returns the later (descending) root", function()
		-- y = 10 is reached at dt = 0 (rising) and dt = 0.5 (falling)
		expect.near(Trajectory.timeAtHeight(basic(), 10) :: number, 0.5)
	end)

	test("planeCrossTime X = 5", function()
		expect.near(Trajectory.planeCrossTime(basic(), "X", 5) :: number, 0.5)
	end)

	test("planeCrossTime: behind, parallel, and at-start planes are nil", function()
		expect.equal(Trajectory.planeCrossTime(basic(), "X", -1), nil)
		expect.equal(Trajectory.planeCrossTime(basic(), "Z", 3), nil)
		expect.equal(Trajectory.planeCrossTime(basic(), "X", 0), nil) -- first t > t0, not t0 itself
	end)

	test("t0 = 100 shifts every absolute time by +100", function()
		local a, b = basic(0), basic(100)
		expect.near(Trajectory.apexTime(b), Trajectory.apexTime(a) + 100)
		expect.near(Trajectory.timeAtHeight(b, 5) :: number, (Trajectory.timeAtHeight(a, 5) :: number) + 100)
		expect.near(Trajectory.planeCrossTime(b, "X", 5) :: number, 100.5)
		local ta, pa = Trajectory.landing(a, 0)
		local tb, pb = Trajectory.landing(b, 0)
		expect.near(tb, ta + 100)
		expect.vecNear(pb, pa)
		expect.vecNear(Trajectory.positionAt(b, 100.25), Vector3.new(2.5, 12.5, 0))
		expect.vecNear(Trajectory.velocityAt(b, 100.25), Vector3.new(10, 0, 0))
	end)

	test("apexTime is t0 when not rising", function()
		local traj = Trajectory.new(Vector3.new(0, 10, 0), Vector3.new(5, -3, 0), 7, nil, G)
		expect.equal(Trajectory.apexTime(traj), 7)
	end)

	test("velocityAt matches finite difference of positionAt", function()
		local curves = { { amplitude = Vector3.new(1.5, 0, -0.5), frequency = 2, phase = 0.7 } }
		local traj = Trajectory.new(Vector3.new(-3, 4, 1), Vector3.new(12, 18, -4), 2, curves, G)
		for _, t in { 2, 2.13, 2.5, 3.1 } do
			local h = 1e-3 -- Vector3 is float32: a tiny h only measures rounding noise
			local numeric = (Trajectory.positionAt(traj, t + h) - Trajectory.positionAt(traj, t - h))
				/ (2 * h)
			expect.vecNear(Trajectory.velocityAt(traj, t), numeric, 0.05, `t={t}`)
		end
	end)

	test("curve offset is exactly 0 at t0 and matches the formula at dt = 0.25", function()
		local curves = { { amplitude = Vector3.new(0, 0, 2), frequency = 1, phase = 0.3 } }
		local traj = Trajectory.new(Vector3.new(0, 10, 0), Vector3.new(10, 20, 0), 0, curves, G)
		local start = Trajectory.positionAt(traj, 0)
		expect.equal(start.Z, 0)
		expect.vecNear(start, Vector3.new(0, 10, 0), 0)
		local z = Trajectory.positionAt(traj, 0.25).Z
		expect.near(z, 2 * (math.sin(math.pi / 2 + 0.3) - math.sin(0.3)))
	end)

	test("curves do not change vertical queries", function()
		local curves = { { amplitude = Vector3.new(3, 0, 2), frequency = 1.5, phase = 1 } }
		local traj = Trajectory.new(Vector3.new(0, 10, 0), Vector3.new(10, 20, 0), 0, curves, G)
		expect.near(Trajectory.apexTime(traj), 0.25)
		local t, pos = Trajectory.landing(traj, 0)
		expect.near(t, (2 + math.sqrt(20)) / 8)
		expect.equal(pos.Y, 0)
		expect.vecNear(pos, Trajectory.positionAt(traj, t), 1e-9)
	end)

	test("planeCrossTime with curves uses bisection (1e-4 s)", function()
		local curves = { { amplitude = Vector3.new(1, 0, 0), frequency = 1, phase = 0 } }
		local traj = Trajectory.new(Vector3.new(-10, 10, 0), Vector3.new(15, 20, 0), 50, curves, G)
		local t = Trajectory.planeCrossTime(traj, "X", 0) :: number
		expect.truthy(t, "should cross X = 0")
		expect.near(Trajectory.positionAt(traj, t).X, 0, 15 * 1e-4 * 2)
		-- it must be the FIRST crossing: X stays below 0 before t
		for i = 1, 200 do
			local s = 50 + (t - 50) * (i / 201)
			expect.truthy(
				Trajectory.positionAt(traj, s).X < 0,
				`X >= 0 at t={s}, before reported crossing {t}`
			)
		end
	end)

	test("planeCrossTime with curves and no linear motion along the axis", function()
		-- Z = 2 (sin(2π dt) - 0): reaches Z = 1 first at dt = 1/12
		local curves = { { amplitude = Vector3.new(0, 0, 2), frequency = 1, phase = 0 } }
		local traj = Trajectory.new(Vector3.new(0, 10, 0), Vector3.new(10, 20, 0), 0, curves, G)
		expect.near(Trajectory.planeCrossTime(traj, "Z", 1) :: number, 1 / 12, 1e-4)
		expect.equal(Trajectory.planeCrossTime(traj, "Z", 5), nil) -- out of reach
	end)

	test("gravity is injectable and stored on the trajectory", function()
		local traj = Trajectory.new(Vector3.new(0, 0, 0), Vector3.new(0, 20, 0), 0, nil, 40)
		expect.equal(traj.gravity, 40)
		expect.near(Trajectory.apexTime(traj), 0.5)
	end)

	test("rejects bad gravity and vertical curves", function()
		expect.throws(function()
			Trajectory.new(Vector3.zero, Vector3.zero, 0, nil, 0)
		end)
		expect.throws(function()
			Trajectory.new(Vector3.zero, Vector3.zero, 0, nil, 0 / 0)
		end)
		expect.throws(function()
			Trajectory.new(Vector3.zero, Vector3.zero, 0, {
				{ amplitude = Vector3.new(0, 1, 0), frequency = 1, phase = 0 },
			}, G)
		end)
	end)

	-- Mutation rows (STANDBY, Coder C, Dec 5): a hand-written sweep of src/shared/Trajectory.luau against this spec and
	-- TrajectoryDrag.spec left 49 of 98 mutants alive, most of them in planeCrossTime's curve scan, the drag bisection
	-- bracket and the `new` guards. The rows below kill the real ones. Equivalent mutants (no test can tell them apart):
	--   * hasDrag `>=` -> `>` (k exactly DRAG_EPSILON: both paths agree to ~1e-6), dragReach's gate `k < DRAG_EPSILON`
	--     -> `k <= 0` (0 < k < 1e-6 moves a crossing by <= k dt^2 / 2, far inside the 1e-4 s bisection tolerance);
	--   * heightAt's no-drag branch (no 1/2, gravity sign): dead, heightAt is only called with k >= DRAG_EPSILON;
	--   * dropping `g == g` / `k == k` from new's asserts: NaN already fails `g > 0` / `k >= 0`;
	--   * apexTime `vy <= 0` -> `< 0`: vy = 0 gives t0 on both paths;
	--   * timeAtHeightDrag: first step 4 instead of 0.25, `lo` not advanced while bracketing, `> y` -> `>= y` while
	--     bracketing, returning `lo` instead of the midpoint: same root within HEIGHT_TOLERANCE (1e-7 s);
	--   * planeCrossTime: `(beyond - p) * v <= 0` -> `< 0` or no early return (the curves can't reach the plane, so the
	--     scan finds nothing: speed only), no `maxDt <= 0` return (the loop doesn't run), no `fa == 0` / `fb == 0`
	--     returns (f exactly 0 at a sample time; bisection lands within 1e-4 s anyway).
	local function slowPull(sign: number)
		-- along X: x(dt) = sign * (dt + 5 (cos(0.1 pi dt) - 1)): the curve pulls the ball back, so it reaches 3 * sign
		-- only at dt ~12, after the linear part alone is 5 studs (one |amp|) past the plane. Amplitude -5 for sign 1
		-- (so the reach needs math.abs).
		local curves =
			{ { amplitude = Vector3.new(-5 * sign, 0, 0), frequency = 0.05, phase = -math.pi / 2 } }
		return Trajectory.new(Vector3.new(0, 1000, 0), Vector3.new(sign, 0, 0), 0, curves, G)
	end

	-- First sign change of x(t) - value, sampled every 1 ms from t0 (linear interpolation inside the step).
	local function bruteCross(traj, axis: "X" | "Z", value: number, to: number): number?
		local function f(t: number): number
			local p = Trajectory.positionAt(traj, t)
			return (if axis == "X" then p.X else p.Z) - value
		end
		local a = traj.t0 + 1e-3
		local fa = f(a)
		while a < to do
			local b = a + 1e-3
			local fb = f(b)
			if (fa > 0) ~= (fb > 0) then
				return a + 1e-3 * fa / (fa - fb)
			end
			a, fa = b, fb
		end
		return nil
	end

	test(
		"mutation: new rejects infinite gravity and negative curve frequency, accepts frequency 0, drops empty curves",
		function()
			expect.throws(function()
				Trajectory.new(Vector3.zero, Vector3.zero, 0, nil, math.huge)
			end, "inf gravity")
			expect.throws(function()
				Trajectory.new(Vector3.zero, Vector3.zero, 0, {
					{ amplitude = Vector3.new(1, 0, 0), frequency = -1, phase = 0 },
				}, G)
			end, "negative frequency")
			local still = Trajectory.new(Vector3.zero, Vector3.new(1, 0, 0), 0, {
				{ amplitude = Vector3.new(1, 0, 0), frequency = 0, phase = 0.4 },
			}, G)
			expect.vecNear(
				Trajectory.positionAt(still, 2),
				Vector3.new(2, -160, 0),
				1e-4,
				"frequency 0 adds nothing"
			)
			expect.equal(
				Trajectory.new(Vector3.zero, Vector3.zero, 0, {}, G).curves,
				nil,
				"{} is stored as nil"
			)
		end
	)

	test("mutation: timeAtHeight exactly at the apex and exactly at the start height", function()
		-- disc == 0: y is the apex (12.5 at 0.25 s)
		expect.equal(Trajectory.timeAtHeight(basic(), 12.5), 0.25, "apex height")
		-- falling from y: the later root is t0 itself (dt == 0)
		local falling = Trajectory.new(Vector3.new(0, 10, 0), Vector3.new(0, -5, 0), 7, nil, G)
		expect.equal(Trajectory.timeAtHeight(falling, 10), 7, "start height, falling")
		-- below y and falling: the only root is in the past (dt < 0), so nil and landing = (t0, p0)
		local under = Trajectory.new(Vector3.new(0, 0.2, 0), Vector3.new(0, -10, 0), 7, nil, G)
		expect.equal(Trajectory.timeAtHeight(under, 0.25), nil, "past root")
		local lt, lp = Trajectory.landing(under, 0.25)
		expect.equal(lt, 7, "landing t0")
		expect.equal(lp, Vector3.new(0, 0.2, 0), "landing p0")
		-- the same with drag: top == y at the start (apex dt 0) returns t0 exactly
		local dragFall = Trajectory.new(Vector3.new(0, 10, 0), Vector3.new(0, -5, 0), 7, nil, G, 0.35)
		expect.equal(Trajectory.timeAtHeight(dragFall, 10), 7, "drag, start height")
	end)

	test("mutation: timeAtHeight with drag finds a root minutes out (bracket keeps doubling)", function()
		-- terminal speed g / k = 228.6: a 50000-stud fall takes ~221 s
		local traj = Trajectory.new(Vector3.new(0, 50000, 0), Vector3.zero, 0, nil, G, 0.35)
		local t = Trajectory.timeAtHeight(traj, 0) :: number
		expect.truthy(t, "reaches the floor")
		expect.near(t, 50000 / (G / 0.35) + 1 / 0.35, 0.01, "~221.6 s")
		expect.near(Trajectory.positionAt(traj, t).Y, 0, 1e-2)
	end)

	test("mutation: a small drag (0.005) is still drag; drag + curves velocity is the derivative", function()
		local traj = Trajectory.new(Vector3.new(0, 1000, 0), Vector3.new(40, 0, 0), 0, nil, G, 0.005)
		expect.near(Trajectory.positionAt(traj, 5).X, 40 * (1 - math.exp(-0.025)) / 0.005, 1e-3)
		local curves = { { amplitude = Vector3.new(1.5, 0, -0.5), frequency = 2, phase = 0.7 } }
		local curved = Trajectory.new(Vector3.new(-3, 4, 1), Vector3.new(12, 18, -4), 2, curves, G, 0.35)
		for _, t in { 2, 2.13, 2.5, 3.1 } do
			local h = 1e-3
			local numeric = (Trajectory.positionAt(curved, t + h) - Trajectory.positionAt(curved, t - h))
				/ (2 * h)
			expect.vecNear(Trajectory.velocityAt(curved, t), numeric, 0.05, `t={t}`)
		end
	end)

	test(
		"mutation: planeCrossTime without curves: exactly at the drag reach and a NaN plane are nil",
		function()
			-- k 0.5, v 40: reach v / k = 80 exactly (log argument 0)
			local traj = Trajectory.new(Vector3.new(0, 1000, 0), Vector3.new(40, 0, 0), 0, nil, G, 0.5)
			expect.equal(Trajectory.planeCrossTime(traj, "X", 80), nil, "at the reach")
			expect.truthy(Trajectory.planeCrossTime(traj, "X", 79.9), "inside the reach")
			expect.equal(Trajectory.planeCrossTime(traj, "X", 0 / 0), nil, "NaN, drag")
			expect.equal(Trajectory.planeCrossTime(basic(), "X", 0 / 0), nil, "NaN, no drag")
		end
	)

	test(
		"mutation: planeCrossTime scans until the linear part is 2|amp| past the plane, in either direction",
		function()
			for _, sign in { 1, -1 } do
				local traj = slowPull(sign)
				local expected = bruteCross(traj, "X", 3 * sign, 20) :: number
				expect.truthy(expected and expected > 11 and expected < 13, `sign {sign}: reference ~12 s`)
				expect.near(
					Trajectory.planeCrossTime(traj, "X", 3 * sign) :: number,
					expected,
					1e-3,
					`sign {sign}`
				)
			end
		end
	)

	test(
		"mutation: planeCrossTime with curves and drag that stops short of reach + plane scans 10 s",
		function()
			-- k 0.35, v 40: reach 114.3 < 100 + 2 * 8, so the window falls back to DEFAULT_HORIZON; the crossing is at ~4.5 s
			local curves = { { amplitude = Vector3.new(8, 0, 0), frequency = 1, phase = 0 } }
			local traj = Trajectory.new(Vector3.new(0, 1000, 0), Vector3.new(40, 0, 0), 0, curves, G, 0.35)
			local expected = bruteCross(traj, "X", 100, 10) :: number
			expect.truthy(expected and expected > 1, "reference after 1 s")
			expect.near(Trajectory.planeCrossTime(traj, "X", 100) :: number, expected, 1e-3)
		end
	)

	test("mutation: planeCrossTime horizon is absolute; no linear motion scans past 1 s", function()
		-- Z = 2 sin(0.2 pi dt) reaches 1.9 at dt = asin(0.95) / (0.2 pi) ~ 1.995
		local curves = { { amplitude = Vector3.new(0, 0, 2), frequency = 0.1, phase = 0 } }
		local traj = Trajectory.new(Vector3.new(0, 10, 0), Vector3.new(10, 20, 0), 100, curves, G)
		local expected = 100 + math.asin(0.95) / (0.2 * math.pi)
		expect.near(Trajectory.planeCrossTime(traj, "Z", 1.9) :: number, expected, 1e-3, "no horizon")
		expect.near(Trajectory.planeCrossTime(traj, "Z", 1.9, 103) :: number, expected, 1e-3, "horizon 103")
		expect.equal(
			Trajectory.planeCrossTime(traj, "Z", 1.9, 101),
			nil,
			"horizon 101 is before the crossing"
		)
	end)

	test(
		"mutation: planeCrossTime with curves: start plane is not a crossing, an early crossing is found",
		function()
			local wobble = { { amplitude = Vector3.new(1, 0, 0), frequency = 1, phase = 0 } }
			-- x = 10 dt + sin(2 pi dt) only grows: X = 0 is t0 itself, never crossed after it
			local away = Trajectory.new(Vector3.new(0, 10, 0), Vector3.new(10, 0, 0), 0, wobble, G)
			expect.equal(Trajectory.planeCrossTime(away, "X", 0), nil, "start plane")
			-- x = -0.3 + 15 dt + 0.01 sin(2 pi dt) reaches 0 at ~0.02 s
			local small = { { amplitude = Vector3.new(0.01, 0, 0), frequency = 1, phase = 0 } }
			local early = Trajectory.new(Vector3.new(-0.3, 10, 0), Vector3.new(15, 0, 0), 0, small, G)
			local expected = bruteCross(early, "X", 0, 1) :: number
			expect.near(Trajectory.planeCrossTime(early, "X", 0) :: number, expected, 1e-3, "early crossing")
		end
	)

	test(
		"mutation: planeCrossTime scan step catches a narrow peak (<= 0.01 s and <= 1/8 of the fastest curve)",
		function()
			-- 1 Hz, phase 0.2 pi: z peaks at dt 0.15 (+ n); the plane leaves a window of +-0.015 s around each peak,
			-- between the samples of a 0.1 s or 0.125 s grid.
			local slow = { { amplitude = Vector3.new(0, 0, 1), frequency = 1, phase = 0.2 * math.pi } }
			local a = Trajectory.new(Vector3.new(0, 10, 0), Vector3.zero, 0, slow, G)
			local planeA = math.cos(2 * math.pi * 0.015) - math.sin(0.2 * math.pi)
			expect.near(Trajectory.planeCrossTime(a, "Z", planeA) :: number, 0.135, 1e-3, "1 Hz peak")
			-- 20 Hz, phase 0.3 pi: z peaks at dt 0.005 (+ n / 20), window +-0.0035 s: a 0.00625 s grid (1/8 period) sees
			-- it, a 0.01 s grid never does. A second, slower curve listed last must not set the step.
			local fast = {
				{ amplitude = Vector3.new(0, 0, 1), frequency = 20, phase = 0.3 * math.pi },
				{ amplitude = Vector3.new(0, 0, 0), frequency = 1, phase = 0 },
			}
			local b = Trajectory.new(Vector3.new(0, 10, 0), Vector3.zero, 0, fast, G)
			local planeB = math.cos(2 * math.pi * 20 * 0.0035) - math.sin(0.3 * math.pi)
			expect.near(Trajectory.planeCrossTime(b, "Z", planeB) :: number, 0.0015, 1e-4, "20 Hz peak")
		end
	)

	test(
		"mutation: planeCrossTime with curves stops at the horizon and returns the bracket midpoint",
		function()
			-- a frequency-0 curve takes the scan path but adds nothing: x = -10 + 15 dt exactly
			local flat = { { amplitude = Vector3.new(1, 0, 0), frequency = 0, phase = 0 } }
			local traj = Trajectory.new(Vector3.new(-10, 10, 0), Vector3.new(15, 0, 0), 0, flat, G)
			for i = 0, 9 do
				local value = -5 + i * 0.731
				local exact = (value + 10) / 15
				expect.near(
					Trajectory.planeCrossTime(traj, "X", value) :: number,
					exact,
					4e-5,
					`value {value}`
				)
			end
			-- x = -5.07 + 10 dt crosses 0 at 0.507: a horizon at 0.505 ends the scan inside the last 0.01 s step
			local late = Trajectory.new(Vector3.new(-5.07, 10, 0), Vector3.new(10, 0, 0), 0, flat, G)
			expect.equal(Trajectory.planeCrossTime(late, "X", 0, 0.505), nil, "after the horizon")
			expect.near(
				Trajectory.planeCrossTime(late, "X", 0, 0.51) :: number,
				0.507,
				1e-4,
				"before the horizon"
			)
		end
	)
end
