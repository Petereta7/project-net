--!strict
-- DeadBall (T-020): cosmetic bounce & roll after landing.
-- Vector3 components are float32, hence the 1e-4 tolerances.

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local DeadBall = require("../src/shared/DeadBall")
local expect = require("./expect")

local R = BallSim.radius()
local FLOOR = BallSim.floorContactY()

-- Run until stopped (or `limit` seconds), counting floor contacts with a rebound.
local function simulate(state: DeadBall.State, limit: number): (number, number?)
	local bounces = 0
	local rollStart: number? = nil
	local t = 0
	while not state.stopped and t < limit do
		local wasDown = state.vel.Y < 0
		local wasRolling = state.rolling
		DeadBall.step(state, DeadBall.STEP)
		t += DeadBall.STEP
		if wasDown and state.vel.Y > 0 then
			bounces += 1
		end
		if state.rolling and not wasRolling then
			rollStart = t
		end
	end
	return bounces, rollStart
end

return function(test)
	test = require("./BallTime1")(test, {
		"first floor contact: vy reflected x restitution, horizontal x friction",
		"rolling: decelerates at RollDeceleration, travels v^2 / 2a",
		"dead ball hits the net below its top: vx reflected x NetDamping, stays on its side",
	})
	test("first floor contact: vy reflected x restitution, horizontal x friction", function()
		local s = DeadBall.new(Vector3.new(-10, FLOOR, 0), Vector3.new(10, -40, 5), 0)
		DeadBall.step(s, DeadBall.STEP)
		local vyAtContact = 40 + Config.Ball.Gravity * DeadBall.STEP
		expect.near(s.vel.Y, vyAtContact * Config.Ball.BounceRestitution, 1e-4, "rebound vy")
		expect.near(s.vel.X, 10 * Config.Ball.BounceFriction, 1e-4, "vx")
		expect.near(s.vel.Z, 5 * Config.Ball.BounceFriction, 1e-4, "vz")
		expect.near(s.pos.Y, FLOOR, 1e-4, "on the floor")
		expect.equal(s.rolling, false, "still bouncing")
	end)

	test("landing at 40 studs/s: several visible bounces, then a roll, then it stops", function()
		local s = DeadBall.new(Vector3.new(-10, FLOOR, 0), Vector3.new(8, -40, 0), 0)
		local bounces, rollStart = simulate(s, 20)
		expect.equal(bounces >= 2, true, `bounces {bounces}`)
		expect.equal(rollStart ~= nil, true, "rolled")
		expect.equal(s.stopped, true, "stopped")
		expect.vecNear(s.vel, Vector3.zero, 0, "at rest")
		expect.near(s.pos.Y, FLOOR, 1e-4, "resting on the floor")
		expect.equal(s.pos.X < 0, true, "never crossed the net")
	end)

	test("rolling: decelerates at RollDeceleration, travels v^2 / 2a", function()
		local s = DeadBall.new(Vector3.new(-20, FLOOR, 0), Vector3.new(-12, 0, 0), 0)
		s.rolling = true
		local _, _ = simulate(s, 5)
		local a = Config.Ball.RollDeceleration
		expect.equal(s.stopped, true, "stopped")
		expect.near(s.time, 12 / a, DeadBall.STEP, "stop time")
		expect.near(s.pos.X, -20 - 12 * 12 / (2 * a), 1e-4, "distance")
		expect.near(s.pos.Y, FLOOR, 1e-4, "on the floor")
	end)

	test("rolling spin: +X roll turns about -Z by distance / radius", function()
		local s = DeadBall.new(Vector3.new(-20, FLOOR, 0), Vector3.new(6, 0, 0), 0)
		s.rolling = true
		DeadBall.advanceTo(s, 0.25)
		local dist = s.pos.X + 20
		local axis, angle = s.rotation:ToAxisAngle()
		expect.vecNear(axis, Vector3.new(0, 0, -1), 1e-5, "axis")
		expect.near(angle, dist / R, 1e-4, "angle")
	end)

	test("dead ball hits the net below its top: vx reflected x NetDamping, stays on its side", function()
		local s = DeadBall.new(Vector3.new(-0.05, FLOOR, 0), Vector3.new(10, 0, 0), 0)
		s.rolling = true
		DeadBall.step(s, DeadBall.STEP)
		expect.equal(s.pos.X < 0, true, `x {s.pos.X}`)
		expect.near(
			s.vel.X,
			-(10 - Config.Ball.RollDeceleration * DeadBall.STEP) * Config.Ball.NetDamping,
			1e-4,
			"vx"
		)
	end)

	test("dead ball passes the net plane outside the net's Z span or above the net top", function()
		local z = BallSim.netHalfWidth() + 1
		local s = DeadBall.new(Vector3.new(-0.05, FLOOR, z), Vector3.new(10, 0, 0), 0)
		s.rolling = true
		DeadBall.step(s, DeadBall.STEP)
		expect.equal(s.pos.X > 0, true, "outside the net span")

		local high = DeadBall.new(Vector3.new(-0.05, Config.Court.NetHeight + 2, 0), Vector3.new(10, 0, 0), 0)
		DeadBall.step(high, DeadBall.STEP)
		expect.equal(high.pos.X > 0, true, "above the net top")
	end)

	test("stops at the run-off floor edge", function()
		local ex = DeadBall.edgeX()
		local s = DeadBall.new(Vector3.new(ex - 0.1, FLOOR, 0), Vector3.new(30, 0, 4), 0)
		s.rolling = true
		DeadBall.advanceTo(s, 1)
		expect.near(s.pos.X, ex, 1e-4, "clamped at the edge")
		expect.equal(math.abs(s.pos.Z) <= DeadBall.edgeZ(), true, "z inside")
	end)

	test("advanceTo: one big frame == many small frames (fixed sub-steps)", function()
		local a = DeadBall.new(Vector3.new(-10, FLOOR, 2), Vector3.new(6, -30, -3), 5)
		local b = DeadBall.new(Vector3.new(-10, FLOOR, 2), Vector3.new(6, -30, -3), 5)
		DeadBall.advanceTo(a, 6.5)
		local t = 5
		while t < 6.5 do
			t = math.min(t + DeadBall.STEP * 3, 6.5)
			DeadBall.advanceTo(b, t)
		end
		expect.vecNear(a.pos, b.pos, 1e-4, "pos")
		expect.vecNear(a.vel, b.vel, 1e-4, "vel")
	end)
end
