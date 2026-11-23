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
end
