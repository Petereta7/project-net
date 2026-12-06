--!strict
-- Trajectory + BallSim with linear air drag (T-016, GDD 3.1b). Gravity and drag injected explicitly.

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local G = 80
local K = 0.35
local T0 = 100

local function dragged(p0: Vector3, v0: Vector3, k: number?, curves: { any }?): Trajectory.Trajectory
	return Trajectory.new(p0, v0, T0, curves, G, k or K)
end

-- Brute force: first sample time (1 ms steps after `from`) where f(t) changes sign; linear interpolation in the step.
local function sampleRoot(from: number, to: number, f: (number) -> number): number?
	local step = 1e-3
	local a = from
	local fa = f(a)
	while a < to do
		local b = a + step
		local fb = f(b)
		if (fa > 0) ~= (fb > 0) then
			return a + step * fa / (fa - fb)
		end
		a, fa = b, fb
	end
	return nil
end

-- Reference: RK4 numeric integration of dv/dt = -g y_hat - k v.
local function integrate(p0: Vector3, v0: Vector3, g: number, k: number, duration: number): Vector3
	local n = 20000
	local h = duration / n
	local p, v = p0, v0
	local function acc(vel: Vector3): Vector3
		return Vector3.new(0, -g, 0) - vel * k
	end
	for _ = 1, n do
		local k1v = acc(v)
		local k1p = v
		local k2v = acc(v + k1v * (h / 2))
		local k2p = v + k1v * (h / 2)
		local k3v = acc(v + k2v * (h / 2))
		local k3p = v + k2v * (h / 2)
		local k4v = acc(v + k3v * h)
		local k4p = v + k3v * h
		p += (k1p + k2p * 2 + k3p * 2 + k4p) * (h / 6)
		v += (k1v + k2v * 2 + k3v * 2 + k4v) * (h / 6)
	end
	return p
end

return function(test)
	test = require("./BallTime1")(test, {
		"feelFor (T-155 one ball): Ball.Gravity x (1 + Spin) per kind, the kind's Drag override else Ball.Drag; Default for unknown",
	})
	test(
		"positionAt with drag k 0.35, g 80: (0,10,0) + (40,10,0) after 0.5 s = (18.3478, 5.1456, 0)",
		function()
			local traj = dragged(Vector3.new(0, 10, 0), Vector3.new(40, 10, 0))
			expect.vecNear(
				Trajectory.positionAt(traj, T0 + 0.5),
				Vector3.new(18.3478, 5.1456, 0),
				1e-3,
				"closed form"
			)
			local numeric = integrate(Vector3.new(0, 10, 0), Vector3.new(40, 10, 0), G, K, 0.5)
			expect.vecNear(
				Trajectory.positionAt(traj, T0 + 0.5),
				numeric,
				1e-4,
				"matches RK4 integration (float32 Vector3)"
			)
		end
	)

	test("velocityAt is the derivative of positionAt; tends to terminal velocity", function()
		local traj = dragged(Vector3.new(1, 10, -2), Vector3.new(40, 25, 7))
		for _, dt in { 0.05, 0.1, 0.7, 1.6 } do
			local h = 1e-2
			local numeric = (
				Trajectory.positionAt(traj, T0 + dt + h) - Trajectory.positionAt(traj, T0 + dt - h)
			) / (2 * h)
			expect.vecNear(Trajectory.velocityAt(traj, T0 + dt), numeric, 2e-3, `dt {dt}`)
		end
		expect.vecNear(Trajectory.velocityAt(traj, T0), Vector3.new(40, 25, 7), 1e-12, "v(t0) = v0")
		expect.vecNear(Trajectory.velocityAt(traj, T0 + 200), Vector3.new(0, -G / K, 0), 1e-6, "terminal")
	end)

	test("k = 1e-9 behaves exactly like k = 0", function()
		local p0, v0 = Vector3.new(-3, 4, 1), Vector3.new(12, 18, -4)
		local a = Trajectory.new(p0, v0, T0, nil, G, 1e-9)
		local b = Trajectory.new(p0, v0, T0, nil, G, 0)
		local c = Trajectory.new(p0, v0, T0, nil, G)
		expect.equal(c.drag, 0, "default drag 0")
		for _, dt in { 0, 0.2, 0.55, 1.3 } do
			expect.equal(
				Trajectory.positionAt(a, T0 + dt),
				Trajectory.positionAt(b, T0 + dt),
				`position {dt}`
			)
			expect.equal(
				Trajectory.velocityAt(a, T0 + dt),
				Trajectory.velocityAt(b, T0 + dt),
				`velocity {dt}`
			)
			expect.equal(Trajectory.positionAt(c, T0 + dt), Trajectory.positionAt(b, T0 + dt), `default {dt}`)
		end
		expect.equal(Trajectory.apexTime(a), Trajectory.apexTime(b), "apex")
		expect.equal(Trajectory.timeAtHeight(a, 0.75), Trajectory.timeAtHeight(b, 0.75), "height")
		expect.equal(Trajectory.planeCrossTime(a, "X", 5), Trajectory.planeCrossTime(b, "X", 5), "plane")
		local v = BallSim.solveLaunch(p0, Vector3.new(6, 0.75, 2), 1.1, G, 1e-9)
		expect.equal(v, BallSim.solveLaunch(p0, Vector3.new(6, 0.75, 2), 1.1, G), "solveLaunch")
	end)

	test("apexTime closed form: vertical velocity is 0 there", function()
		local traj = dragged(Vector3.new(0, 3, 0), Vector3.new(10, 30, 0))
		local apex = Trajectory.apexTime(traj)
		expect.near(apex - T0, math.log(1 + K * 30 / G) / K, 1e-9, "ln(1 + k vy / g) / k")
		expect.near(Trajectory.velocityAt(traj, apex).Y, 0, 1e-4, "vy = 0")
		local falling = dragged(Vector3.new(0, 3, 0), Vector3.new(10, -1, 0))
		expect.equal(Trajectory.apexTime(falling), T0, "not rising -> t0")
	end)

	test("landing and planeCrossTime agree with 1 ms brute-force sampling (< 1e-3 s)", function()
		local cases = {
			{ Vector3.new(0, 10, 0), Vector3.new(40, 10, 0), 0.35 },
			{ Vector3.new(-20, 3, 4), Vector3.new(30, 30, -3), 0.15 },
			{ Vector3.new(-5, 14, 0), Vector3.new(60, -20, 2), 0.35 },
			{ Vector3.new(-12, 2, 0), Vector3.new(20, 40, 0), 2.0 },
		}
		for i, c in cases do
			local traj = dragged(c[1], c[2], c[3])
			local floorY = BallSim.floorContactY()
			local landTime, landPos = Trajectory.landing(traj, floorY)
			local apex = Trajectory.apexTime(traj)
			local sampled = sampleRoot(apex, T0 + 20, function(t)
				return Trajectory.positionAt(traj, t).Y - floorY
			end)
			expect.truthy(sampled ~= nil, `case {i}: sampled landing`)
			expect.near(landTime, sampled :: number, 1e-3, `case {i}: landing time`)
			expect.near(Trajectory.positionAt(traj, landTime).Y, floorY, 1e-3, `case {i}: y at landing`)
			expect.equal(landPos.Y, floorY, `case {i}: snapped`)

			local crossValue = c[1].X + 3
			local cross = Trajectory.planeCrossTime(traj, "X", crossValue)
			local sampledCross = sampleRoot(T0, T0 + 20, function(t)
				return Trajectory.positionAt(traj, t).X - crossValue
			end)
			expect.truthy(cross ~= nil and sampledCross ~= nil, `case {i}: cross found`)
			expect.near(cross :: number, sampledCross :: number, 1e-3, `case {i}: plane cross`)
		end
	end)

	test("planeCrossTime with drag: nil when drag stops the ball short of the plane", function()
		-- horizontal reach is v / k = 40 / 0.35 = 114.3 studs
		local traj = dragged(Vector3.new(0, 1000, 0), Vector3.new(40, 0, 0))
		expect.truthy(Trajectory.planeCrossTime(traj, "X", 114) ~= nil, "just inside the reach")
		expect.equal(Trajectory.planeCrossTime(traj, "X", 115), nil, "beyond the reach")
		expect.equal(Trajectory.planeCrossTime(traj, "X", -1), nil, "behind")
		expect.equal(Trajectory.planeCrossTime(traj, "Z", 1), nil, "no motion on Z")
	end)

	test("timeAtHeight with drag: descending root; nil above the apex", function()
		local traj = dragged(Vector3.new(0, 3, 0), Vector3.new(5, 30, 0))
		local apexY = Trajectory.positionAt(traj, Trajectory.apexTime(traj)).Y
		expect.equal(Trajectory.timeAtHeight(traj, apexY + 0.01), nil, "above the apex")
		local t = Trajectory.timeAtHeight(traj, 3) :: number
		expect.truthy(t > Trajectory.apexTime(traj), "descending root")
		expect.near(Trajectory.positionAt(traj, t).Y, 3, 1e-3, "height reached")
		-- starts below the floor and never rises to it -> landing returns t0/p0
		local under = dragged(Vector3.new(0, 0.2, 0), Vector3.new(5, -1, 0))
		local lt, lp = Trajectory.landing(under, 0.75)
		expect.equal(lt, T0, "landing t0")
		expect.equal(lp, Vector3.new(0, 0.2, 0), "landing p0")
	end)

	test("curves + drag: curves are added on top of the drag motion", function()
		local curves = { { amplitude = Vector3.new(0, 0, 1.5), frequency = 1.2, phase = 0.3 } }
		local plain = dragged(Vector3.new(-10, 6, 0), Vector3.new(30, 12, 0))
		local curved = dragged(Vector3.new(-10, 6, 0), Vector3.new(30, 12, 0), nil, curves)
		local dt = 0.4
		local offset = 1.5 * (math.sin(2 * math.pi * 1.2 * dt + 0.3) - math.sin(0.3))
		expect.vecNear(
			Trajectory.positionAt(curved, T0 + dt),
			Trajectory.positionAt(plain, T0 + dt) + Vector3.new(0, 0, offset),
			1e-9,
			"lateral offset"
		)
		expect.near(
			Trajectory.planeCrossTime(curved, "X", 0) :: number,
			Trajectory.planeCrossTime(plain, "X", 0) :: number,
			1e-3,
			"Z curve doesn't move the X crossing"
		)
	end)

	test("solveLaunch with drag: (24,9,0) -> (-6,0.75,3) in 1.2 s, g 80, k 0.2", function()
		local p0, target = Vector3.new(24, 9, 0), Vector3.new(-6, 0.75, 3)
		local v0 = BallSim.solveLaunch(p0, target, 1.2, 80, 0.2)
		local traj = Trajectory.new(p0, v0, T0, nil, 80, 0.2)
		expect.vecNear(Trajectory.positionAt(traj, T0 + 1.2), target, 1e-4, "hits the target at t0 + 1.2")
	end)

	test("apexLaunchSpeed / apexDuration: apex exactly `rise` above, with and without drag", function()
		for _, k in { 0, 0.1, 0.35, 1.5 } do
			for _, rise in { 0.5, 7.2, 12 } do
				local vy = BallSim.apexLaunchSpeed(rise, G, k)
				local traj = Trajectory.new(Vector3.new(0, 2, 0), Vector3.new(0, vy, 0), T0, nil, G, k)
				local apex = Trajectory.apexTime(traj)
				expect.near(apex - T0, BallSim.apexDuration(vy, G, k), 1e-6, `k {k} rise {rise}: duration`)
				expect.near(Trajectory.positionAt(traj, apex).Y, 2 + rise, 1e-4, `k {k} rise {rise}: apex`)
			end
		end
		expect.near(BallSim.apexLaunchSpeed(12, G, 0), math.sqrt(2 * G * 12), 1e-12, "no drag sqrt(2 g h)")
		expect.equal(BallSim.apexLaunchSpeed(0, G, 0.3), 0, "no rise")
	end)

	test("netBounce, tapeDeflect, dropAt keep gravity and drag (A-011)", function()
		local traj = Trajectory.new(Vector3.new(-10, 6, 0), Vector3.new(30, 6, 0), T0, nil, 112, 0.35)
		for name, next in
			{
				netBounce = BallSim.netBounce(traj, T0 + 0.2),
				tapeDeflect = BallSim.tapeDeflect(traj, T0 + 0.2),
				dropAt = BallSim.dropAt(traj, T0 + 0.2),
			}
		do
			expect.equal(next.gravity, 112, `{name} gravity`)
			expect.equal(next.drag, 0.35, `{name} drag`)
		end
		local bounced = BallSim.netBounce(traj, T0 + 0.2)
		local vel = Trajectory.velocityAt(traj, T0 + 0.2)
		expect.vecNear(
			bounced.v0,
			Vector3.new(-vel.X * Config.Ball.NetDamping, vel.Y, vel.Z),
			1e-9,
			"bounce velocity"
		)
	end)

	test(
		"feelFor (T-155 one ball): Ball.Gravity x (1 + Spin) per kind, the kind's Drag override else Ball.Drag; Default for unknown",
		function()
			for _, kind in { "Serve", "Receive", "Set", "Spike", "Feint", "Block", "Dive" } do
				local feel = (Config.BallFeel :: any)[kind]
				local g, k = BallSim.feelFor(kind :: any)
				expect.near(g, Config.Ball.Gravity * (1 + feel.Spin), 1e-12, `{kind} gravity`)
				expect.equal(k, feel.Drag or Config.Ball.Drag, `{kind} drag`)
			end
			local g, k = BallSim.feelFor(nil)
			expect.equal(g, Config.Ball.Gravity * (1 + Config.BallFeel.Default.Spin), "default gravity")
			expect.equal(k, Config.Ball.Drag, "default drag")
			local spikeG = BallSim.feelFor("Spike")
			-- T-226: the spike's Spin is fitted to his timings (-0.0409): within 5 % of the ball's own gravity
			expect.truthy(
				math.abs(spikeG - Config.Ball.Gravity) < 0.05 * Config.Ball.Gravity,
				"spikes fly at about the ball's gravity (fitted Spin)"
			)
			expect.equal(
				BallSim.feelFor("Set"),
				Config.Ball.Gravity,
				"sets fly with the ball's own gravity (no Spin)"
			)
		end
	)

	test("rejects bad drag", function()
		expect.throws(function()
			Trajectory.new(Vector3.zero, Vector3.zero, 0, nil, G, -0.1)
		end, "negative")
		expect.throws(function()
			Trajectory.new(Vector3.zero, Vector3.zero, 0, nil, G, 0 / 0)
		end, "NaN")
		expect.throws(function()
			Trajectory.new(Vector3.zero, Vector3.zero, 0, nil, G, math.huge)
		end, "inf")
	end)
end
