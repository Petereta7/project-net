--!strict
-- R-038 slice 1 (A-110 §1 + §4): the Stillpoint freeze judged at the press. The server freezes at receipt gR, ends the
-- freeze FreezeTime after the press (TechniqueMath.freezeShift), holds the ball where it was at the press and re-issues
-- the live path shifted by d = gR - t (TechniqueMath.shiftTrajectory, BallService:Retime), and a touch read in
-- [t, gR] counts as inside the freeze (FreezeClock lead). Class L: a touch in [t, R] accepted before the technique
-- request makes the technique `stale`.

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local FreezeClock = require("../src/shared/FreezeClock")
local TechniqueMath = require("../src/shared/TechniqueMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local FREEZE = Config.Techniques.Stillpoint.FreezeTime
local MAX_REWIND = Config.Net.MaxRewind

-- A set-like ball with drag and a lateral curve (the shift must keep every term of the path).
local function setBall(t0: number): Trajectory.Trajectory
	local g, k = BallSim.feelFor("Set")
	return Trajectory.new(
		Vector3.new(-6, 9, 2),
		Vector3.new(4, 22, -1.5),
		t0,
		{ { amplitude = Vector3.new(0, 0, 0.6), frequency = 1.3, phase = 0.4 } },
		g,
		k
	)
end

return function(test)
	test(
		"freezeShift: d = gR - t, untilReal = realNow - d + FreezeTime (d 0 / 0.1 / 0.25 / past MaxRewind)",
		function()
			local real = 1000
			for _, row in { { 0, 0 }, { 0.1, 0.1 }, { 0.25, 0.25 }, { 0.4, MAX_REWIND }, { -0.05, 0 } } do
				local lag, want = row[1], row[2]
				local gR = 500
				local d, untilReal = TechniqueMath.freezeShift(gR - lag, gR, real, FREEZE, MAX_REWIND)
				expect.near(d, want, 1e-9, `d for lag {lag}`)
				expect.near(untilReal, real - want + FREEZE, 1e-9, `untilReal for lag {lag}`)
				-- the frozen game span is FreezeTime - d, at least FreezeTime - MaxRewind
				expect.truthy(untilReal - real >= FREEZE - MAX_REWIND - 1e-9, `span for lag {lag}`)
			end
			local d = TechniqueMath.freezeShift(0 / 0, 500, real, FREEZE, MAX_REWIND)
			expect.equal(d, 0, "NaN press time = no shift")
		end
	)

	test(
		"freezeShift: the freeze ends FreezeTime after the press in real time (press-anchored end)",
		function()
			-- No freeze before: game time = real time. Press at real 100.00, received at 100.15.
			local c = FreezeClock.new()
			local press, receipt = 100, 100.15
			local d, untilReal = TechniqueMath.freezeShift(press, receipt, receipt, FREEZE, MAX_REWIND)
			expect.truthy(FreezeClock.begin(c, receipt, untilReal, d), "begin")
			expect.near(untilReal, press + FREEZE, 1e-9, "ends FreezeTime after the press")
			expect.truthy(FreezeClock.isFrozen(c, press + FREEZE - 0.001), "still frozen 1 ms before")
			expect.equal(FreezeClock.isFrozen(c, press + FREEZE), false, "over at press + FreezeTime")
		end
	)

	test("shiftTrajectory: the shifted path is at contactPos at gR, same velocity, landing + d", function()
		local t0 = 50
		local traj = setBall(t0)
		for _, d in { 0.05, 0.1, 0.25 } do
			local t = t0 + 0.4
			local gR = t + d
			local contactPos = Trajectory.positionAt(traj, t)
			local shifted = TechniqueMath.shiftTrajectory(traj, gR - t)
			expect.vecNear(Trajectory.positionAt(shifted, gR), contactPos, 1e-6, `contactPos at gR (d {d})`)
			expect.vecNear(
				Trajectory.velocityAt(shifted, gR),
				Trajectory.velocityAt(traj, t),
				1e-6,
				`velocity at gR (d {d})`
			)
			local floor = BallSim.floorContactY()
			local land0, landPos0 = Trajectory.landing(traj, floor)
			local land1, landPos1 = Trajectory.landing(shifted, floor)
			expect.near(land1, land0 + d, 1e-6, `landing time + d (d {d})`)
			expect.vecNear(landPos1, landPos0, 1e-6, `same landing point (d {d})`)
			-- without the shift the held ball is d past the press
			expect.truthy(
				(Trajectory.positionAt(traj, gR) - contactPos).Magnitude > 2 * d,
				`unshifted path has moved on (d {d})`
			)
		end
		expect.equal(TechniqueMath.shiftTrajectory(traj, 0), traj, "d 0 -> the same table")
	end)

	test(
		"FreezeClock lead: game times in [press, instant] are inside the freeze, before the press are not",
		function()
			local c = FreezeClock.new()
			-- 0.5 s frozen earlier, so game time = real - 0.5 afterwards.
			FreezeClock.begin(c, 10, 10.5)
			FreezeClock.finish(c, 10.5)
			local receipt = 20
			local gR = FreezeClock.shift(c, receipt)
			expect.near(gR, 19.5, 1e-9, "game time at receipt")
			local d = 0.15
			expect.truthy(FreezeClock.begin(c, receipt, receipt - d + FREEZE, d), "begin with lead")
			local pressT = gR - d
			expect.truthy(FreezeClock.insideFreeze(c, pressT), "the press time itself")
			expect.truthy(FreezeClock.insideFreeze(c, pressT + 0.07), "between press and receipt")
			expect.truthy(FreezeClock.insideFreeze(c, gR), "the instant")
			expect.equal(FreezeClock.insideFreeze(c, pressT - 0.01), false, "10 ms before the press")
			FreezeClock.finish(c, receipt + 1)
			expect.equal(FreezeClock.insideFreeze(c, gR + 0.01), false, "after the instant")
			expect.truthy(FreezeClock.insideFreeze(c, 10), "the old freeze's instant")
			expect.equal(
				FreezeClock.insideFreeze(c, 9.99),
				false,
				"the old freeze had no lead: 9.99 is outside"
			)
			local c2 = FreezeClock.new()
			FreezeClock.begin(c2, 5, 6, -1)
			expect.equal(FreezeClock.insideFreeze(c2, 4.9), false, "a negative lead counts as 0")
		end
	)

	test("class L: a touch in [t, R] accepted first makes the technique judged at t stale", function()
		-- The live path starts at 30; a dig by another player at t' = 30.62 was accepted (new path t0 = t', issued at
		-- its receipt 30.70). Our Stillpoint pressed at t = 30.55 arrives after it: judged at t on the new path.
		local t, digT, digIssued = 30.55, 30.62, 30.70
		local landTime = 32
		expect.equal(TouchMath.touchWindowReason(t, digT, landTime, digIssued), "stale", "technique at t")
		expect.equal(TouchMath.touchWindowReason(t, 30, landTime, 30), nil, "without the dig: a legal time")
	end)
end
