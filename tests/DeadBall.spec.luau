--!strict
-- DeadBall (T-020): cosmetic bounce & roll after landing.
-- Vector3 components are float32, hence the 1e-4 tolerances.

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local DeadBall = require("../src/shared/DeadBall")
local Tune = require("../src/shared/Tune")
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
		expect.equal(s.impacts, 1, "one floor contact")
		-- the speed at contact (after this step's gravity), not the speed the step started with
		expect.near(s.lastImpactSpeed, vyAtContact, 1e-4, "lastImpactSpeed")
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

	-- Mutation rows (STANDBY, Coder C, Dec 4): a 58-mutant sweep over src/shared/DeadBall.luau, run against DeadBall.spec,
	-- BallSize.spec, FeedbackMath.spec, HeldBallsNetThump.spec and TimeScale.spec (every spec that requires DeadBall; all
	-- fast), left 34 survivors. The rows below kill 27, and the lastImpactSpeed check in the first row kills one more. They
	-- pin what the rows above only touched: the exact edge / net / time arithmetic, the time-scale factors (the rows above
	-- run at TimeScale 1, where s and s^2 vanish), and advanceTo's last sub-step. The 6 left are equivalent:
	--   * the roll branch's `newSpeed <= 0 -> stopped` removed: vel is then horizontal x 0 = zero, and the later
	--     `rolling and vel.Magnitude <= 0` check stops it in the same step;
	--   * `if state.stopped then Vector3.zero else vel` -> `vel`: the ball only stops with a zero vel;
	--   * advanceTo's `now - 1e-9` -> `now`: at most one extra sub-step shorter than 1e-9 s;
	--   * three `<` / `<=` swaps at exact float ties (pos.Y == floorY, rebound == BounceStopSpeed x s, the crossing at
	--     exactly the net top's Y): no test state reaches them, and both sides of each agree in the limit. A fourth
	--     tie, |cross.Z| == netHalfWidth, is reachable (31.5 is float32-exact) and has its own row below.
	local function at(s: number, fn: () -> ())
		Tune.withOverrides({ ["Ball.TimeScale"] = s }, fn)
	end

	test("mutation: run-off edge = court half size + OutMargin - ball radius", function()
		-- kills: edgeX / edgeZ without OutMargin or without the radius
		expect.near(DeadBall.edgeX(), Court.halfLength() + Config.Court.OutMargin - R, 1e-9, "edgeX")
		expect.near(DeadBall.edgeZ(), Court.halfWidth() + Config.Court.OutMargin - R, 1e-9, "edgeZ")
	end)

	test("mutation: airborne step is exact kinematics under gravity x s^2", function()
		-- kills: the position step without -1/2 g dt^2
		at(0.5, function()
			local g = Config.Ball.Gravity * 0.25
			local s = DeadBall.new(Vector3.new(-10, 5, 2), Vector3.new(3, 4, -1), 0)
			DeadBall.step(s, 0.1)
			expect.vecNear(s.pos, Vector3.new(-9.7, 5 + 0.4 - 0.5 * g * 0.01, 1.9), 1e-4, "pos")
			expect.vecNear(s.vel, Vector3.new(3, 4 - g * 0.1, -1), 1e-4, "vel")
			expect.equal(s.impacts, 0, "no floor contact")
		end)
	end)

	test("mutation: a ball rising below the floor contact height is not a floor contact", function()
		-- kills: the contact test without `vel.Y < 0`
		at(1, function()
			local s = DeadBall.new(Vector3.new(-10, FLOOR - 0.5, 0), Vector3.new(0, 20, 0), 0)
			DeadBall.step(s, DeadBall.STEP)
			expect.equal(s.impacts, 0, "impacts")
			expect.equal(s.rolling, false, "rolling")
			expect.equal(s.vel.Y > 0, true, `vy {s.vel.Y}`)
		end)
	end)

	test("mutation: a slow landing rolls with no vertical speed", function()
		-- kills: the roll switch keeping the (small) rebound as vy
		at(1, function()
			local s = DeadBall.new(Vector3.new(-10, FLOOR, 0), Vector3.new(5, -1, 0), 0)
			DeadBall.step(s, DeadBall.STEP)
			expect.equal(s.rolling, true, "rolling")
			expect.equal(s.impacts, 1, "impacts")
			expect.equal(s.vel.Y, 0, "vy")
			expect.near(s.vel.X, 5 * Config.Ball.BounceFriction, 1e-4, "vx")
			expect.near(s.pos.Y, FLOOR, 1e-4, "on the floor")
		end)
	end)

	test("mutation: the bounce / roll switch compares the rebound with BounceStopSpeed x s", function()
		-- kills: BounceStopSpeed not scaled by s. At s 0.5 a 1.5 studs/s rebound is above 2 x 0.5 = 1 (bounces), below 2.
		at(0.5, function()
			local g = Config.Ball.Gravity * 0.25
			local contact = 1.5 / Config.Ball.BounceRestitution
			local s =
				DeadBall.new(Vector3.new(-10, FLOOR, 0), Vector3.new(0, -(contact - g * DeadBall.STEP), 0), 0)
			DeadBall.step(s, DeadBall.STEP)
			expect.equal(s.impacts, 1, "impacts")
			expect.equal(s.rolling, false, "still bouncing")
			expect.near(s.vel.Y, 1.5, 1e-3, "rebound")
		end)
	end)

	test("mutation: rolling slows at RollDeceleration x s^2", function()
		-- kills: the roll deceleration not scaled by s^2 (12 vs 3 studs/s^2 at s 0.5)
		at(0.5, function()
			local a = Config.Ball.RollDeceleration * 0.25
			local s = DeadBall.new(Vector3.new(-20, FLOOR, 0), Vector3.new(-6, 0, 0), 0)
			s.rolling = true
			DeadBall.advanceTo(s, 1)
			expect.equal(s.stopped, false, "still rolling")
			expect.near(s.vel.X, -(6 - a), 1e-3, "vx")
			expect.near(s.pos.X, -20 - (6 - a / 2), 1e-3, "x")
		end)
	end)

	test("mutation: one long rolling step clamps the speed at 0 and keeps the ball on the floor", function()
		-- kills: newSpeed not clamped at 0 (the ball rolls back over the step); the roll keeping its start Y
		at(1, function()
			local s = DeadBall.new(Vector3.new(-20, FLOOR + 0.5, 0), Vector3.new(-4, 0, 0), 0)
			s.rolling = true
			DeadBall.step(s, 0.5) -- 4 - 12 x 0.5 < 0: stops inside the step, average speed 2
			expect.equal(s.stopped, true, "stopped")
			expect.vecNear(s.vel, Vector3.zero, 0, "vel")
			expect.vecNear(s.pos, Vector3.new(-21, FLOOR, 0), 1e-4, "pos")
		end)
	end)

	test("mutation: a net hit mirrors x times NetDamping and keeps vz", function()
		-- kills: the reflected x without NetDamping; the net hit zeroing vz
		at(1, function()
			local g = Config.Ball.Gravity
			local dt = DeadBall.STEP
			local d = Config.Ball.NetDamping
			local s = DeadBall.new(Vector3.new(-0.05, 3, 1), Vector3.new(10, 0, 2), 0)
			DeadBall.step(s, dt)
			local through = -0.05 + 10 * dt
			expect.near(s.pos.X, -through * d, 1e-5, "x")
			expect.near(s.pos.Z, 1 + 2 * dt, 1e-5, "z")
			expect.vecNear(s.vel, Vector3.new(-10 * d, -g * dt, 2), 1e-4, "vel")
		end)
	end)

	test("mutation: the net test uses the crossing point, not the step's start", function()
		-- kills: the crossing fraction replaced by 0. Starts 0.5 under the net top, crosses 0.3 above it.
		at(1, function()
			local top = Court.netTopY()
			local s = DeadBall.new(Vector3.new(-0.5, top - 0.5, 0), Vector3.new(10, 20, 0), 0)
			DeadBall.step(s, 0.1)
			expect.near(s.pos.X, 0.5, 1e-4, "passed over")
			expect.equal(s.vel.X, 10, "vx")
		end)
	end)

	test("mutation: a ball stopping exactly on the net plane is nudged back to its own side", function()
		-- kills: the 0 nudge removed or pointing to the far side. -1 + 2 x 0.5 is 0 exactly (it also bounces).
		at(1, function()
			local s = DeadBall.new(Vector3.new(-1, 3, 0), Vector3.new(2, 0, 0), 0)
			DeadBall.step(s, 0.5)
			expect.near(s.pos.X, -1e-3, 1e-7, "x")
			expect.equal(s.impacts, 1, "bounced on the way")
		end)
	end)

	test("mutation: a ball starting on the net plane leaves it freely", function()
		-- kills: the crossing test without `prev.X ~= 0` (f = 0: the start point counts as a net hit)
		at(1, function()
			local s = DeadBall.new(Vector3.new(0, 3, 0), Vector3.new(-10, 0, 0), 0)
			DeadBall.step(s, DeadBall.STEP)
			expect.near(s.pos.X, -10 * DeadBall.STEP, 1e-5, "x")
			expect.equal(s.vel.X, -10, "vx")
		end)
	end)

	test("mutation: the net's Z span includes its edge", function()
		-- kills: |cross.Z| <= netHalfWidth -> <. A roll along z = netHalfWidth (float32-exact) hits the net.
		at(1, function()
			local s =
				DeadBall.new(Vector3.new(-0.05, FLOOR, BallSim.netHalfWidth()), Vector3.new(10, 0, 0), 0)
			s.rolling = true
			DeadBall.step(s, DeadBall.STEP)
			expect.equal(s.pos.X < 0, true, `x {s.pos.X}`)
			expect.equal(s.vel.X < 0, true, `vx {s.vel.X}`)
		end)
	end)

	test("mutation: the run-off edge clamps its own axis only", function()
		-- kills: the x edge keeping vx or zeroing vz; the z edge not clamping, keeping vz, or using edgeX
		at(1, function()
			local ex, ez = DeadBall.edgeX(), DeadBall.edgeZ()
			local x = DeadBall.new(Vector3.new(ex - 0.01, 3, 1), Vector3.new(30, 0, 5), 0)
			DeadBall.step(x, DeadBall.STEP)
			expect.near(x.pos.X, ex, 1e-4, "x at the edge")
			expect.equal(x.vel.X, 0, "vx")
			expect.equal(x.vel.Z, 5, "vz kept")

			local z = DeadBall.new(Vector3.new(-10, 3, ez - 0.01), Vector3.new(5, 0, 30), 0)
			DeadBall.step(z, DeadBall.STEP)
			expect.near(z.pos.Z, ez, 1e-4, "z at the edge")
			expect.equal(z.vel.Z, 0, "vz")
			expect.equal(z.vel.X, 5, "vx kept")
		end)
	end)

	test("mutation: a roll the edge brings to zero speed stops in that step", function()
		-- kills: the `rolling and vel.Magnitude <= 0 -> stopped` check removed
		at(1, function()
			local s = DeadBall.new(Vector3.new(DeadBall.edgeX() - 0.01, FLOOR, 0), Vector3.new(5, 0, 0), 0)
			s.rolling = true
			DeadBall.step(s, DeadBall.STEP)
			expect.equal(s.stopped, true, "stopped")
		end)
	end)

	test("mutation: a stopped ball's step only moves its clock forward", function()
		-- kills: the stopped early return not advancing time
		local s = DeadBall.new(Vector3.new(-10, FLOOR, 3), Vector3.zero, 2)
		s.stopped = true
		DeadBall.step(s, 0.1)
		expect.near(s.time, 2.1, 1e-12, "time")
		DeadBall.step(s, -1)
		expect.near(s.time, 2.1, 1e-12, "a negative dt adds nothing")
		expect.vecNear(s.pos, Vector3.new(-10, FLOOR, 3), 0, "pos")
	end)

	test("mutation: advanceTo ends exactly at now (short last sub-step; a stop snaps the clock)", function()
		-- kills: the last sub-step a full STEP (overshoots now); a stopped ball breaking out without time = now
		at(1, function()
			local a = DeadBall.new(Vector3.new(-10, 5, 0), Vector3.new(1, 0, 0), 0)
			DeadBall.advanceTo(a, 0.013)
			expect.near(a.time, 0.013, 1e-9, "flying")

			local b = DeadBall.new(Vector3.new(-20, FLOOR, 0), Vector3.new(1, 0, 0), 0)
			b.rolling = true
			DeadBall.advanceTo(b, 2)
			expect.equal(b.stopped, true, "stopped")
			expect.near(b.time, 2, 1e-9, "stopped")
		end)
	end)
end
