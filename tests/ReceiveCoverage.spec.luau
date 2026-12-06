--!strict
-- T-206 (Coder C): tests/ReceiveCoverage (real-contact coverage of the receive layer from match logs).
-- Rows:
--   1. the per-contact maths = tests/ReceiveContact.spec row 27's: its 10 Studio balls at 60 fps, and three of them
--      (left-low, centre-waist, wide-right) at 30 / 144 fps and with the root turned 40 deg: `measure` at row 27's
--      predicted contact gives row 27's gapOn / gapOff (+- 0.01) and the at-tc miss is that miss. The oracle below is
--      row 27's `drive` copied verbatim (its numbers move with lane A's layer, so no frozen values);
--   2. malformed log lines: undecodable, a touch without / with a non-finite contact, a string time, no `who` -> counted
--      reasons, never an error; a rejected touch, a Set and a non-touch line -> "skip"; rootOf refuses a NaN position
--      and a vertical / zero facing;
--   3. the root's facing: the same root-local balls (left / centre / right x low / waist / high) round roots facing
--      +X / +Z / -X / -Z give the same nine zone counts (one each); a ball past the sideways budget is Outside;
--   4. touchTime finds the touch on its incoming path (|dt| <= 1e-4, distance <= 1e-3); stats: nearest-rank p95,
--      median, band shares; the report has the all / kind / zone / notes lines.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m1) rootOf ignores the facing (CFrame.new(pos)): row 3 fails (the zone counts change).
--   (m2) measure on the frame before the nearest one (floor instead of round): row 1 fails.
--   (m3) the "off" gap on the layer's pose (lastPose instead of STANCE): row 1 fails.
--   (m4) touchOf accepts a rejected touch: row 2 fails.
local ArmReach = require("../src/shared/ArmReach")
local Config = require("../src/shared/Config") :: any
local MatchLog = require("../src/shared/MatchLog")
local PoseMath = require("../src/shared/PoseMath")
local ReceiveContact = require("../src/shared/ReceiveContact")
local ReceiveCoverage = require("./ReceiveCoverage")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local P: ReceiveContact.Params = Config.Anim.ReceiveContact
local R = Config.Ball.Diameter / 2
local G = Config.Ball.Gravity
local ROOT = CFrame.lookAt(Vector3.new(-20, 3, 0), Vector3.new(-10, 3, 0))
local T0 = 1000
local STANCE = PoseMath.expand(Config.Anim.Poses.Stance)
local RIG = ArmReach.T062
local SOFT = Config.Anim.Reach.Soft
local LEGS = { hipHalfWidth = 0.5, thigh = 0.863, shin = 0.9725, reach = Config.Anim.FootPin.Reach }

-- row 27's path: launched 18 ahead / 5 up, through root + (side, y, 1.4 ahead) 1 s later
local function studioPath(root: CFrame, side: number, y: number): Trajectory.Trajectory
	local p0 = root * Vector3.new(side / 2, 5, -18)
	local target = root * Vector3.new(side, y, -1.4)
	return Trajectory.new(p0, (target - p0) + Vector3.new(0, G / 2, 0), T0, nil, G, 0)
end

-- tests/ReceiveContact.spec row 27's `drive` (verbatim but for the returns: gapOn, gapOff and the chosen frame's tc)
local function oracle(root: CFrame, traj: Trajectory.Trajectory, fps: number): (number, number, number)
	local dt = 1 / fps
	local base = PoseMath.anklePoints(STANCE, LEGS.hipHalfWidth, LEGS.thigh, LEGS.shin)
	local function gap(pose: PoseMath.Pose, lean: number, f: ReceiveContact.FrameOut, ball: Vector3): number
		local leaned = ArmReach.lean("Receive", root, pose, f.target, RIG, lean, f.w)
		local torso = ArmReach.torsoFrame(root, leaned, RIG)
		local solved = ArmReach.solvePlatform(torso, leaned, f.target, RIG, SOFT, P.Proximal, P.Passes)
		local posed = leaned
		for _, s in ArmReach.Arms.Receive do
			local a = solved[s]
			posed = ArmReach.apply(posed, s, a[1], a[2], a[3], a[4], f.w)
		end
		return (ArmReach.platformPoint(torso, posed, RIG, P.Proximal) - ball).Magnitude
	end
	local st: ReceiveContact.FrameState = {}
	local prev: ReceiveContact.BodyPrev? = nil
	local gapOn, gapOff, tcAt = math.huge, math.huge, 0
	local bestDt = math.huge
	for i = 0, math.floor(1.1 * fps) do
		local t = T0 + i * dt
		local f = ReceiveContact.frame(st, traj, t, dt, root, R, P)
		if f then
			local pose, info = ReceiveContact.body(STANCE, f.b, f.zones, f.bw, LEGS, base, P, prev, dt)
			prev = if info then { shift = info.shift, pose = info.pose } else nil
			if math.abs(t - f.tc) < bestDt and f.w > 1e-3 then
				bestDt = math.abs(t - f.tc)
				local ball = Trajectory.positionAt(traj, t)
				local lr = ReceiveContact.leanReach(P)
				local need = math.clamp(Vector3.new(f.b.spine.X, 0, f.b.spine.Z).Magnitude / lr, 0, 1)
				gapOn = gap(pose, P.MaxLean * need, f, ball)
				gapOff = gap(STANCE, Config.Anim.Reach.Lean, f, ball)
				tcAt = f.tc
			end
		end
	end
	return gapOn, gapOff, tcAt
end

local STUDIO_BALLS = {
	{ "left-low", -2.5, -1.2 },
	{ "centre-low", 0, -1.2 },
	{ "right-low", 2.5, -1.2 },
	{ "left-waist", -2.5, 0.2 },
	{ "centre-waist", 0, 0.2 },
	{ "right-waist", 2.5, 0.2 },
	{ "left-high", -2.5, 1.8 },
	{ "centre-high", 0, 1.8 },
	{ "right-high", 2.5, 1.8 },
	{ "wide-right-waist", 3.8, 0.2 },
}

local function touchLine(fields: { [string]: any }): string
	local e: { [string]: any } = { ev = "touch", accepted = true, kind = "Receive", who = 7, t = 2.5 }
	for k, v in fields do
		e[k] = v
	end
	return MatchLog.encode(e)
end

return function(test)
	test(
		"T-206 row 1: measure at row 27's contact = row 27's gaps (10 balls @ 60; 3 at 30 / 144 / a 40-deg root)",
		function()
			local lines = {}
			-- all 10 at 60 fps; the 40-deg root and 30 / 144 fps on three of them (row 27 itself covers every fps)
			local cases = {}
			for i, ball in STUDIO_BALLS do
				table.insert(cases, { ball, 60, 0 })
				if i == 1 or i == 5 or i == 10 then
					table.insert(cases, { ball, 60, 40 })
					table.insert(cases, { ball, 30, 0 })
					table.insert(cases, { ball, 144, 0 })
				end
			end
			do
				for _, case in cases do
					local ball, fps, yaw = case[1] :: { any }, case[2] :: number, case[3] :: number
					local root = ROOT * CFrame.Angles(0, math.rad(yaw), 0)
					do
						local name, side, y = ball[1] :: string, ball[2] :: number, ball[3] :: number
						local traj = studioPath(root, side, y)
						local on, off, tc = oracle(root, traj, fps)
						expect.truthy(on < math.huge, `{name} @ {fps}/{yaw}: row 27 reached for it`)
						local m = ReceiveCoverage.measure(traj, root, tc, fps)
						expect.truthy(m.reached, `{name} @ {fps}/{yaw}: reached`)
						expect.near(m.gapOn, on, 0.01, `{name} @ {fps}/{yaw}: gap on`)
						expect.near(m.gapOff, off, 0.01, `{name} @ {fps}/{yaw}: gap off`)
						expect.near(
							m.missOn,
							math.abs(on - R),
							0.01,
							`{name} @ {fps}/{yaw}: miss = |gap - R|`
						)
						expect.near(
							m.missAtTc,
							math.abs(on - R),
							0.01,
							`{name} @ {fps}/{yaw}: touched at tc, the at-tc miss is the miss`
						)
						expect.truthy(
							m.missCheat <= m.missOn + 1e-9,
							`{name} @ {fps}/{yaw}: the cheat never widens it`
						)
						expect.truthy(
							m.missCheat >= m.missOn - P.CheatMax - 1e-6,
							`{name} @ {fps}/{yaw}: the cheat closes <= CheatMax`
						)
						if fps == 60 and yaw == 0 then
							table.insert(lines, string.format("%s %.2f -> %.2f", name, off, on))
						end
					end
				end
			end
			print("[ReceiveCoverage] row 27's balls @ 60 (gap off -> on): " .. table.concat(lines, "; "))
		end,
		{ slow = true }
	)

	test("T-206 row 2: malformed log lines are counted, never fatal", function()
		local function why(line: string): string?
			local t, reason = ReceiveCoverage.touchOf(line)
			if t then
				return nil
			end
			return reason
		end
		expect.equal(why("{not json"), "undecodable")
		expect.equal(why(touchLine({})), "contact")
		expect.equal(why(touchLine({ contact = { 1, "x", 3 } })), "contact")
		expect.equal(why(touchLine({ contact = { 1, 2 } })), "contact")
		expect.equal(why(touchLine({ contact = { 1, 2, 3 }, t = "late" })), "t")
		expect.equal(why(touchLine({ contact = { 1, 2, 3 }, who = "seven" })), "who")
		expect.equal(why(touchLine({ contact = { 1, 2, 3 }, accepted = false, reason = "Double" })), "skip")
		expect.equal(why(touchLine({ contact = { 1, 2, 3 }, kind = "Set" })), "skip")
		expect.equal(why(MatchLog.encode({ ev = "snap", t = 1 })), "skip")
		local ok = ReceiveCoverage.touchOf(touchLine({ contact = { 1, 2, 3 }, kind = "Dive" }))
		expect.truthy(
			ok ~= nil and ok.kind == "Dive" and ok.who == 7 and ok.contact == Vector3.new(1, 2, 3),
			"a Dive"
		)
		expect.equal(ReceiveCoverage.rootOf(Vector3.new(0 / 0, 3, 0), Vector3.xAxis), nil, "NaN position")
		expect.equal(ReceiveCoverage.rootOf(Vector3.new(0, 3, 0), Vector3.yAxis), nil, "vertical facing")
		expect.equal(ReceiveCoverage.rootOf(Vector3.new(0, 3, 0), Vector3.zero), nil, "zero facing")
		local r = ReceiveCoverage.rootOf(Vector3.new(0, 3, 0), Vector3.new(2, 1, 0)) :: CFrame
		expect.truthy((r.LookVector - Vector3.xAxis).Magnitude < 1e-6, "the facing is flattened")
	end)

	test(
		"T-206 row 3: zones in the root's own frame: four facings, the same nine counts; Outside past the budget",
		function()
			local rows: { ReceiveCoverage.Row } = {}
			local sideX = { Left = -2.5, Centre = 0, Right = 2.5 }
			local heightY = { Low = P.LowY - P.Up, Waist = P.WaistY - P.Up, High = P.HighY - P.Up }
			local facings = { Vector3.xAxis, Vector3.zAxis, -Vector3.xAxis, -Vector3.zAxis }
			for i, facing in facings do
				-- the balls are placed off the true facing frame (built here), the zones read off rootOf's
				local pos = Vector3.new(i * 7, 3, -i * 3)
				local truth = CFrame.lookAt(pos, pos + facing)
				local root = ReceiveCoverage.rootOf(pos, facing) :: CFrame
				local sweet = ReceiveContact.sweetSpot(truth, P)
				for _, h in ReceiveContact.HEIGHTS do
					for _, s in ReceiveContact.SIDES do
						local ball = sweet + truth:VectorToWorldSpace(Vector3.new(sideX[s], heightY[h], 0))
						local zone = ReceiveCoverage.zoneOf(root, ball)
						table.insert(
							rows,
							{ label = "", kind = "Receive", incoming = "serve", m = { zone = zone } :: any }
						)
					end
				end
				local far = sweet
					+ truth:VectorToWorldSpace(Vector3.new(ReceiveContact.reachTotal(P) + 0.1, 0, 0))
				expect.equal(
					ReceiveCoverage.zoneOf(root, far),
					ReceiveCoverage.OUTSIDE,
					`facing {facing}: past the budget`
				)
			end
			local counts = ReceiveCoverage.zoneCounts(rows)
			for _, h in ReceiveContact.HEIGHTS do
				for _, s in ReceiveContact.SIDES do
					expect.equal(counts[h .. s], #facings, `{h}{s} count`)
				end
			end
		end
	)

	test("T-206 row 4: touchTime on the incoming path; stats and the report", function()
		local traj = studioPath(ROOT, 1, 0.2)
		local tTrue = T0 + 0.83
		local contact = Trajectory.positionAt(traj, tTrue)
		local tt, d = ReceiveCoverage.touchTime(traj, contact, T0 + 0.85)
		expect.near(tt, tTrue, 1e-4, "the touch time")
		expect.truthy(d <= 1e-3, `on the path ({d})`)
		local xs = { 0.1, 0.4, 0.2, 2.0, 0.6, 0.15, 0.9, 1.1, 0.05, 0.3 }
		expect.equal(ReceiveCoverage.percentile(xs, 0.95), 2.0)
		expect.equal(ReceiveCoverage.percentile(xs, 0.5), 0.3)
		expect.near(ReceiveCoverage.median(xs) :: number, 0.35, 1e-9)
		expect.equal(ReceiveCoverage.median({}), nil)
		local s = ReceiveCoverage.stat(xs)
		expect.near(s.within[1], 0.3, 1e-9, "<= 0.15 (0.15 counts)")
		expect.near(s.within[2], 0.6, 1e-9, "<= 0.5")
		expect.near(s.within[3], 0.8, 1e-9, "<= 1.0")
		expect.equal(s.max, 2.0)
		local m = ReceiveCoverage.measure(traj, ROOT, tTrue, 60)
		local lines = ReceiveCoverage.report(
			{ { label = "", kind = "Receive", incoming = "serve", m = m } },
			{ malformed_contact = 2 }
		)
		local text = table.concat(lines, "\n")
		expect.truthy(string.find(text, "\nall ", 1, true) ~= nil, "an all line")
		expect.truthy(string.find(text, "Receive/serve", 1, true) ~= nil, "a kind line")
		expect.truthy(string.find(text, `zone {m.zone} `, 1, true) ~= nil, "its zone line")
		expect.truthy(string.find(text, "zone Outside", 1, true) ~= nil, "the Outside line")
		expect.truthy(string.find(text, "notes: malformed_contact 2", 1, true) ~= nil, "the notes")
	end)
end
