--!strict
-- R-046: hitbox sweeps test the ball's move relative to the body (TouchMath.relativeSegment / bodySegment /
-- serverBodySweep), so a moving player's hit test doesn't depend on the frame rate (class F). The old test swept the
-- world move against the end-of-frame box, off by |v_root| x dt.
--
-- Block cases: a blocker at x -1 facing +X moving straight up or down at 50 studs/s, a ball flying -X at 100 studs/s
-- on a level line. Relative to the body the ball moves on a straight line (both motions are linear), so the relative
-- per-frame test is exact at any rate; the line passes the box top's critical edge 0.3 above (graze miss) or 0.3
-- inside (graze hit) at TC.

local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local ROOT_X = -1
local ROOT_Y0 = 5
local BALL_VX = -100
local TC = 0.51 -- between frame boundaries at 30 / 60 / 144 fps
local R = Config.Ball.Diameter / 2
local B = Config.Block
local TOP = B.BoxUp + B.Height / 2 + R -- the swept (radius-grown) box top above the root

local function rootPos(vy: number, t: number): Vector3
	return Vector3.new(ROOT_X, ROOT_Y0 + vy * t, 0)
end

local function rootCF(vy: number, t: number): CFrame
	local p = rootPos(vy, t)
	return CFrame.lookAt(p, p + Vector3.xAxis)
end

-- The ball's world path for a blocker moving at `vy`: at TC it is `gap` above the swept box top at the box's
-- critical edge (relative x `edgeX`), i.e. where the relative line is lowest over the box.
local function ballPath(vy: number, gap: number, edgeX: number): (number) -> Vector3
	local hw = ROOT_Y0 + vy * TC + TOP + gap
	local xc = ROOT_X + edgeX
	return function(t: number): Vector3
		return Vector3.new(xc + BALL_VX * (t - TC), hw, 0)
	end
end

-- Step frames of `dt` over [0, 1]; the first frame whose block sweep hits -> its entry time (nil = never).
local function firstHit(vy: number, ball: (number) -> Vector3, dt: number, relative: boolean): number?
	local n = math.floor(1 / dt + 0.5)
	for i = 1, n do
		local t0, t1 = (i - 1) * dt, i * dt
		local from, to = ball(t0), ball(t1)
		if relative then
			from, to = TouchMath.relativeSegment(from, to, rootPos(vy, t0), rootPos(vy, t1))
		end
		local f = TouchMath.blockSweepFraction(from, to, rootCF(vy, t1), 1, 0)
		if f then
			return TouchMath.entryTime(t0, t1, f)
		end
	end
	return nil
end

local RATES = { 30, 60, 144 }
-- Relative x of the box's faces (box centre at facing x BoxForward, depth B.Depth), grown by the ball radius.
local BACK_X = B.BoxForward - B.Depth / 2 - R -- the far side for a ball moving -X
local FRONT_X = B.BoxForward + B.Depth / 2 + R

return function(test)
	test("relativeSegment: a still root leaves the move unchanged; nil rootPrev = unchanged", function()
		local from, to = Vector3.new(1, 2, 3), Vector3.new(4, 5, 6)
		local root = Vector3.new(-1, 5, 0)
		local a, b = TouchMath.relativeSegment(from, to, root, root)
		expect.vecNear(a, from, 1e-9, "from")
		expect.vecNear(b, to, 1e-9, "to")
		local c, d = TouchMath.relativeSegment(from, to, nil, root)
		expect.vecNear(c, from, 1e-9, "from (nil prev)")
		expect.vecNear(d, to, 1e-9, "to (nil prev)")
	end)

	test(
		"relativeSegment: root moved +2 Y while the ball is still -> segment -2 Y (from moves up by +2)",
		function()
			local p = Vector3.new(0, 10, 0)
			local a, b = TouchMath.relativeSegment(p, p, Vector3.new(0, 5, 0), Vector3.new(0, 7, 0))
			expect.vecNear(a, Vector3.new(0, 12, 0), 1e-9, "fromRel = from + root displacement")
			expect.vecNear(b, p, 1e-9, "to unchanged")
			expect.vecNear(b - a, Vector3.new(0, -2, 0), 1e-9, "the ball moves -2 Y relative to the body")
		end
	)

	test("bodySegment: each end shifted by its own root, onto the reference root", function()
		local a, b = TouchMath.bodySegment(
			Vector3.new(0, 10, 0),
			Vector3.new(1, 10, 0),
			Vector3.new(0, 4, 0),
			Vector3.new(0, 6, 0),
			Vector3.new(0, 5, 0)
		)
		expect.vecNear(a, Vector3.new(0, 11, 0), 1e-9, "from - rootFrom + rootRef")
		expect.vecNear(b, Vector3.new(1, 9, 0), 1e-9, "to - rootTo + rootRef")
	end)

	test("serverBodySweep: nil roots / a still root = serverSweepSegment", function()
		local traj = Trajectory.new(Vector3.new(0, 20, 0), Vector3.new(-50, 10, 0), 100)
		local f0, t0 = TouchMath.serverSweepSegment(traj, 100.5)
		local f1, t1 = TouchMath.serverBodySweep(traj, 100.5, nil, nil, Vector3.new(3, 5, 0))
		expect.vecNear(f1, f0, 1e-9, "from, nil roots")
		expect.vecNear(t1, t0, 1e-9, "to, nil roots")
		local still = Vector3.new(3, 5, 0)
		local f2, t2 = TouchMath.serverBodySweep(traj, 100.5, still, still, still)
		expect.vecNear(f2, f0, 1e-9, "from, still root")
		expect.vecNear(t2, t0, 1e-9, "to, still root")
		local a, b = TouchMath.serverSweepTimes(traj, 100.5)
		expect.near(a, 100.5 - Config.Net.HitSweepTime, 1e-12, "sweep start")
		expect.near(b, 100.5 + Config.Net.HitSweepTime, 1e-12, "sweep end")
		local c = TouchMath.serverSweepTimes(traj, 100.001)
		expect.near(c, 100, 1e-12, "sweep start clamped to t0")
	end)

	test(
		"rising blocker (+50 studs/s), ball 0.3 over the box top: relative misses at 30 / 60 / 144, old hits at 30",
		function()
			local ball = ballPath(50, 0.3, BACK_X)
			for _, fps in RATES do
				expect.equal(firstHit(50, ball, 1 / fps, true), nil, `relative @ {fps} fps`)
			end
			expect.truthy(firstHit(50, ball, 1 / 30, false) ~= nil, "old test hits @ 30 fps (false graze)")
		end
	)

	test(
		"rising blocker, ball 0.3 into the box top: relative hits at the same time at 30 / 60 / 144",
		function()
			local ball = ballPath(50, -0.3, BACK_X)
			local times = {}
			for _, fps in RATES do
				local t = firstHit(50, ball, 1 / fps, true)
				expect.truthy(t ~= nil, `relative @ {fps} fps`)
				table.insert(times, t :: number)
			end
			-- The line reaches the top 0.3 / 0.5 = 0.6 studs before the far edge: TC - 0.6 / 100.
			for i, t in times do
				expect.near(t, TC - 0.6 / 100, 1e-4, `entry time @ {RATES[i]} fps`)
			end
		end
	)

	test(
		"falling blocker (-50 studs/s), ball 0.3 into the box top: relative hits at 30 / 60 / 144, old misses at 30",
		function()
			local ball = ballPath(-50, -0.3, FRONT_X)
			for _, fps in RATES do
				local t = firstHit(-50, ball, 1 / fps, true)
				expect.truthy(t ~= nil, `relative @ {fps} fps`)
				-- the line enters through the front face 0.3 under the top at TC
				expect.near(t :: number, TC, 1e-4, `entry time @ {fps} fps`)
			end
			expect.equal(firstHit(-50, ball, 1 / 30, false), nil, "old test misses @ 30 fps")
		end
	)

	test(
		"server = client: the client's relative entry time hits serverBodySweep at tolerance 0 (moving root)",
		function()
			for _, case in { { vy = 50, edge = BACK_X }, { vy = -50, edge = FRONT_X } } do
				local ball = ballPath(case.vy, -0.3, case.edge)
				local te = firstHit(case.vy, ball, 1 / 30, true) :: number
				-- A (nearly) straight trajectory through the same world path.
				local traj = Trajectory.new(ball(te), Vector3.new(BALL_VX, 0, 0), te, nil, 1e-9, 0)
				local tFrom, tTo = TouchMath.serverSweepTimes(traj, te)
				local from, to = TouchMath.serverBodySweep(
					traj,
					te,
					rootPos(case.vy, tFrom),
					rootPos(case.vy, tTo),
					rootPos(case.vy, te)
				)
				expect.truthy(
					TouchMath.blockSweepHit(from, to, rootCF(case.vy, te), 1, 0),
					`server body sweep hits, vy {case.vy}`
				)
			end
		end
	)

	test(
		"R-046 Pass: a claimed root ahead of lagged history (still on the ground) leaves the segment where it is",
		function()
			-- Studio: at the touch's client time the server history still had the root grounded (Y 3.00) while the
			-- claimed root was 6.32 into the jump. Only the history root's motion over the sweep may move the segment.
			local traj =
				Trajectory.new(Vector3.new(-6, 9.57, 0), Vector3.new(30, 19.73, 0), 100, nil, 84, 0.2)
			local t = 100.27
			local ground = Vector3.new(2, 3, 0)
			local claimed = CFrame.lookAt(Vector3.new(2, 6.32, 0), Vector3.new(-5, 6.32, 0))
			local w0, w1 = TouchMath.serverSweepSegment(traj, t)
			local f, e = TouchMath.serverBodySweep(traj, t, ground, ground, ground)
			expect.vecNear(f, w0, 1e-9, "from: a still history root = the world segment")
			expect.vecNear(e, w1, 1e-9, "to")
			-- The same history shifted by a lag offset (whole history 3.3 lower than claimed) still moves the segment
			-- by the history's own motion only.
			local hFrom, hAt, hTo = Vector3.new(2, 3.0, 0), Vector3.new(2, 3.5, 0), Vector3.new(2, 4.0, 0)
			local g, h = TouchMath.serverBodySweep(traj, t, hFrom, hTo, hAt)
			expect.vecNear(g, w0 + Vector3.new(0, 0.5, 0), 1e-9, "from moves by -(rootFrom - rootAt)")
			expect.vecNear(h, w1 - Vector3.new(0, 0.5, 0), 1e-9, "to moves by -(rootTo - rootAt)")
			-- A ball grazing the claimed block box top from 0.1 inside is in range on the claimed root at tolerance 0.
			local top = claimed.Position.Y + TOP
			local graze = Trajectory.new(
				Vector3.new(2 - B.BoxForward, top - 0.1, 0) - Vector3.new(30, 0, 0) * 0.1,
				Vector3.new(30, 0, 0),
				t - 0.1,
				nil,
				1e-9,
				0
			)
			local a, b = TouchMath.serverBodySweep(graze, t, ground, ground, ground)
			expect.truthy(
				TouchMath.blockSweepHit(a, b, claimed, 1, 0),
				"graze 0.1 inside hits on the claimed box"
			)
			-- The pre-fix form (claimed root as the reference) moved the ball up by 3.32 and missed even at
			-- HitTolerance.
			local s0, s1 = TouchMath.serverSweepSegment(graze, t)
			local c, d = TouchMath.bodySegment(s0, s1, ground, ground, claimed.Position)
			expect.equal(
				TouchMath.blockSweepHit(c, d, claimed, 1, Config.Net.HitTolerance),
				false,
				"old reference: out of range"
			)
		end
	)

	-- R-051: a teleport between frames must not become a long fake ball move.
	test("R-051: a 30-stud root jump -> world segment, no hit on a box the ball never reached", function()
		local rootPrev = Vector3.new(-15, 5, 0)
		local rootNow = Vector3.new(15, 5, 0)
		local y = 5 + B.BoxUp
		local from, to = Vector3.new(-14, y, 0), Vector3.new(-14.1, y, 0)
		local a, b = TouchMath.relativeSegment(from, to, rootPrev, rootNow)
		expect.vecNear(a, from, 1e-9, "from unchanged")
		expect.vecNear(b, to, 1e-9, "to unchanged")
		local box = CFrame.lookAt(rootNow, rootNow + Vector3.xAxis)
		expect.equal(TouchMath.blockSweepHit(a, b, box, 1, 0), false, "guarded: no hit")
		-- Unguarded, the start would move by +30 and the segment would cross the new box.
		expect.truthy(
			TouchMath.blockSweepHit(from - rootPrev + rootNow, to, box, 1, 0),
			"the unguarded shift would have hit"
		)
	end)

	test("R-051: a legal 2.4-stud move (jump launch at 30 fps) is still body-relative", function()
		local from, to = Vector3.new(0, 10, 0), Vector3.new(-3, 10, 0)
		local rootPrev, rootNow = Vector3.new(0, 5, 0), Vector3.new(0, 7.4, 0)
		local a, b = TouchMath.relativeSegment(from, to, rootPrev, rootNow)
		expect.vecNear(a, Vector3.new(0, 12.4, 0), 1e-9, "from shifted by the root move")
		expect.vecNear(b, to, 1e-9, "to unchanged")
		-- Just over the limit -> world; just under -> relative.
		local over = Vector3.new(0, 5 + Config.Net.MaxRootStep + 0.01, 0)
		local c = TouchMath.relativeSegment(from, to, rootPrev, over)
		expect.vecNear(c, from, 1e-9, "over MaxRootStep: world")
		local under = Vector3.new(0, 5 + Config.Net.MaxRootStep - 0.01, 0)
		local d = TouchMath.relativeSegment(from, to, rootPrev, under)
		expect.vecNear(d, from + Vector3.new(0, Config.Net.MaxRootStep - 0.01, 0), 1e-9, "under: relative")
	end)

	test("R-051: bodySegment / serverBodySweep ignore a history gap (any root pair too far apart)", function()
		local from, to = Vector3.new(1, 2, 3), Vector3.new(4, 5, 6)
		local p, q = Vector3.new(0, 5, 0), Vector3.new(0, 5, 20)
		local a, b = TouchMath.bodySegment(from, to, p, p, q) -- reference far from both ends
		expect.vecNear(a, from, 1e-9, "far reference: from")
		expect.vecNear(b, to, 1e-9, "far reference: to")
		local traj = Trajectory.new(Vector3.new(0, 20, 0), Vector3.new(-50, 10, 0), 100)
		local f0, t0 = TouchMath.serverSweepSegment(traj, 100.5)
		local f1, t1 = TouchMath.serverBodySweep(traj, 100.5, p, q, q)
		expect.vecNear(f1, f0, 1e-9, "server gap: from")
		expect.vecNear(t1, t0, 1e-9, "server gap: to")
	end)
end
