--!strict
-- T-168.1: the pose-to-pose run (shared/RunCycle) from the human's clip (docs/research/RUN_CYCLE_CLIP.md). Rows on the
-- T062 rig (tests/RigFK): one cycle = 0.533 s ± 1 frame at SprintSpeed, the rate follows ground speed (clamped), step B
-- mirrors step A, frame-rate independence at 30 / 60 / 144, no sole below the floor (and one on it: the run skims), the
-- keys sit inside §8, every keyed joint drifts > 5°/s through the hold (rule 4), the snap lasts one clip frame and
-- nothing pops between samples, RunCycle.T062 = RigFK's rig, and the parameters are live (Tune).
-- Mutations (each seen failing, then reverted; hand-run 2026-12-03):
--   (m1) RunCycle.advance with rate 1 (`dt / p.stepTime`): row 2 "cycle at 12.2 studs/s" fails (0.534, not 1.068).
--   (m2) RunCycle.pose without the mirror on step 1 (`pose = k`): rows 3 and 8 fail.
--   (m3) RunCycle.drop without the foot terms (reach = leg x cos a + sole): row 5 fails (a sole below the floor in
--        the snap).
--   (m4) RunCycle.drop without the lean (a = hip pitch only): row 5 fails.
--   (m5) RunCycle.pose's transition from the un-mirrored End on step 0 (no `from = PoseMath.mirror(from)`): rows 3
--        and 8 ("no pop": the joints jump at the step switch) fail.

local Config = require("../src/shared/Config")
local PoseMath = require("../src/shared/PoseMath")
local RigBalance = require("./RigBalance")
local RigFK = require("./RigFK")
local RunCycle = require("../src/shared/RunCycle")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local SPRINT = Config.Movement.SprintSpeed :: number
local G = RunCycle.T062
local FRAME = 1 / 60

local function withParams(over: { [string]: number }, fn: (RunCycle.Params) -> ())
	Tune.withOverrides(over, function()
		fn(RunCycle.params())
	end)
end

-- Plays `seconds` at `fps` and `speed`; returns the real times at which the phase wrapped past a step boundary.
local function switches(fps: number, speed: number, seconds: number, p: RunCycle.Params): { number }
	local out: { number } = {}
	local phase, t = 0, 0
	local dt = 1 / fps
	while t < seconds - 1e-9 do
		local before = math.floor(phase)
		phase = RunCycle.advance(phase, speed, dt, p)
		t += dt
		if math.floor(phase) ~= before then
			table.insert(out, t)
		end
	end
	return out
end

local function jointDiff(a: PoseMath.JointPose?, b: PoseMath.JointPose?): number
	local x: any, y: any = a or {}, b or {}
	local d = math.max(
		math.abs((x.pitch or 0) - (y.pitch or 0)),
		math.abs((x.yaw or 0) - (y.yaw or 0)),
		math.abs((x.roll or 0) - (y.roll or 0))
	)
	local ox: Vector3, oy: Vector3 = x.offset or Vector3.zero, y.offset or Vector3.zero
	return math.max(d, (ox - oy).Magnitude)
end

local function poseDiff(a: PoseMath.Pose, b: PoseMath.Pose): (number, string)
	local worst, at = 0, ""
	for _, name in PoseMath.Joints do
		local d = jointDiff(a[name], b[name])
		if d > worst then
			worst, at = d, name
		end
	end
	return worst, at
end

return function(test)
	test(
		"T-168.1 row 1: one cycle = 0.533 s ± 1 frame at SprintSpeed (24.4), played at 60 fps too",
		function()
			local p = RunCycle.defaults()
			expect.near(SPRINT, 24.4, 1e-9)
			expect.near(RunCycle.cycleTime(SPRINT, p), 0.533, FRAME, "cycle time")
			local s = switches(60, SPRINT, 3, p)
			for i = 3, #s do
				expect.near(s[i] - s[i - 2], 0.533, FRAME + 1e-9, `played cycle {i}`)
			end
		end
	)

	test("T-168.1 row 2: the rate follows ground speed, clamped to MinRate .. MaxRate", function()
		local p = RunCycle.defaults()
		expect.near(RunCycle.rate(SPRINT, p), 1, 1e-12)
		expect.near(RunCycle.rate(SPRINT * 0.8, p), 0.8, 1e-12)
		expect.near(RunCycle.rate(SPRINT * 0.5, p), p.minRate, 1e-12)
		expect.near(RunCycle.rate(1, p), p.minRate, 1e-12, "a crawl clamps to MinRate")
		expect.near(RunCycle.rate(SPRINT * 3, p), p.maxRate, 1e-12, "a dash clamps to MaxRate")
		local s = switches(60, SPRINT * 0.5, 4, p)
		expect.truthy(#s >= 3, "steps at half speed")
		expect.near(s[3] - s[1], 2 * p.stepTime / p.minRate, FRAME + 1e-9, "cycle at 12.2 studs/s (played)")
	end)

	test(
		"T-168.1 row 3: step B is step A mirrored (Left <-> Right, trunk yaw / roll / offset X flip)",
		function()
			for _, stepped in { 1, 0 } do
				withParams({ ["Anim.Run.Stepped"] = stepped }, function(p)
					for i = 0, 99 do
						local ph = i / 100
						local a = PoseMath.mirror(RunCycle.pose(ph, p, G))
						local b = RunCycle.pose(ph + 1, p, G)
						local d, at = poseDiff(a, b)
						expect.truthy(d < 1e-9, `stepped {stepped} phase {ph}: {at} differs by {d}`)
					end
				end)
			end
		end
	)

	test(
		"T-168.1 row 4: frame-rate independent (30 / 60 / 144 fps: same phase, same pose, switches within a frame)",
		function()
			local p = RunCycle.defaults()
			local function playTo(fps: number, seconds: number, speed: (number) -> number): number
				local phase = 0
				local n = math.floor(seconds * fps + 0.5)
				for f = 0, n - 1 do
					phase = RunCycle.advance(phase, speed(f / fps), 1 / fps, p)
				end
				return phase
			end
			for _, seconds in { 0.5, 7 / 6, 2.5 } do -- whole frames at 30, 60 and 144 fps
				local ref = playTo(30, seconds, function()
					return SPRINT
				end)
				for _, fps in { 60, 144 } do
					local ph = playTo(fps, seconds, function()
						return SPRINT
					end)
					expect.near(ph, ref, 1e-9, `{fps} fps phase at {seconds} s`)
					local d = poseDiff(RunCycle.pose(ph, p, G), RunCycle.pose(ref, p, G))
					expect.truthy(d < 1e-6, `{fps} fps pose at {seconds} s differs by {d}`)
				end
			end
			local s30, s60, s144 =
				switches(30, SPRINT, 2, p), switches(60, SPRINT, 2, p), switches(144, SPRINT, 2, p)
			expect.equal(#s60, #s30)
			expect.equal(#s144, #s30)
			for i = 1, #s30 do
				expect.near(s30[i], i * p.stepTime, 1 / 30 + 1e-9, `30 fps switch {i}`)
				expect.near(s60[i], i * p.stepTime, 1 / 60 + 1e-9, `60 fps switch {i}`)
				expect.near(s144[i], i * p.stepTime, 1 / 144 + 1e-9, `144 fps switch {i}`)
			end
		end
	)

	test(
		"T-168.1 row 5: no sole below the floor, and the lowest sole on it (the run skims), stepped and smooth",
		function()
			for _, stepped in { 1, 0 } do
				withParams({ ["Anim.Run.Stepped"] = stepped }, function(p)
					for i = 0, 599 do
						local ph = i * 2 / 600
						local rig = RigFK.fk(RunCycle.pose(ph, p, G), false, "T062")
						local sole = RigBalance.soleY(rig)
						expect.truthy(
							sole >= -1e-4,
							`stepped {stepped} phase {ph}: sole {sole} below the floor`
						)
						expect.truthy(
							sole <= 1e-4,
							`stepped {stepped} phase {ph}: lowest sole {sole} off the floor`
						)
					end
				end)
			end
			withParams({ ["Anim.Run.Lift"] = 0.1 }, function(p)
				local rig = RigFK.fk(RunCycle.pose(0.5, p, G), false, "T062")
				expect.near(RigBalance.soleY(rig), 0.1, 1e-4, "Lift 0.1")
			end)
		end
	)

	test("T-168.1 row 6: the keys sit inside §8 (nothing clamped), both steps; limbs straight", function()
		local p = RunCycle.defaults()
		for _, k in { p.start, p.finish } do
			local pose = RunCycle.keyPose(k)
			for _, side in { pose, PoseMath.mirror(pose) } do
				local _, clamped = PoseMath.clampPose(side)
				expect.equal(#clamped, 0, `clamped: {table.concat(clamped, ", ")}`)
				for _, hinge in { "LeftElbow", "RightElbow", "LeftKnee", "RightKnee" } do
					expect.equal((side[hinge] :: any).pitch, 0, hinge)
				end
			end
		end
	end)

	test(
		"T-168.1 row 7: every keyed joint drifts > 5°/s through the hold (rule 4: no frozen joint)",
		function()
			local p = RunCycle.defaults()
			local hold = p.stepTime * (1 - p.snapShare)
			for _, field in RunCycle.KEY_FIELDS do
				local d = math.abs((p.finish :: any)[field] - (p.start :: any)[field])
				expect.truthy(d / hold > 5, `{field} drifts {d / hold} deg/s`)
			end
			-- sampled: between two 60 fps frames inside a hold every keyed joint moves
			local a, b = RunCycle.pose(0.4, p, G), RunCycle.pose(0.4 + FRAME / p.stepTime, p, G)
			for _, name in { "Root", "Waist", "Neck", "LeftHip", "RightHip", "LeftShoulder", "RightShoulder" } do
				expect.truthy(jointDiff(a[name], b[name]) > 5 * FRAME, `{name} still between frames`)
			end
		end
	)

	test(
		"T-168.1 row 8: the snap lasts one clip frame (1/30 s); smooth is longer; nothing pops between samples",
		function()
			local p = RunCycle.defaults()
			expect.truthy(p.stepped, "default Stepped 1")
			expect.near(p.stepTime * RunCycle.transitionShare(p), 1 / 30, 1e-3, "snap length")
			expect.truthy(
				RunCycle.inTransition(1.01, p) and not RunCycle.inTransition(1.2, p),
				"in / out of the snap"
			)
			withParams({ ["Anim.Run.Stepped"] = 0 }, function(q)
				expect.truthy(
					RunCycle.transitionShare(q) > 3 * RunCycle.transitionShare(p),
					"smooth transition longer"
				)
			end)
			-- 20000 samples per cycle (27 µs apart): the fastest snap joint moves ~110° in 1/30 s, ~0.1° per sample.
			for _, stepped in { 1, 0 } do
				withParams({ ["Anim.Run.Stepped"] = stepped }, function(q)
					local prev = RunCycle.pose(0, q, G)
					local n = 20000
					for i = 1, n do
						local cur = RunCycle.pose(i * 2 / n, q, G)
						local d, at = poseDiff(prev, cur)
						expect.truthy(d < 1, `stepped {stepped} sample {i}: {at} jumps {d}`)
						prev = cur
					end
				end)
			end
		end
	)

	test("T-168.1 row 9: RunCycle.T062 is RigFK's T062 leg and foot", function()
		local leg = RigFK.leg("T062")
		local _, a1 = RigFK.joint("RightAnkle", "T062")
		local foot = RigFK.size("RightFoot", "T062")
		expect.near(G.leg, leg.thigh + leg.shin, 1e-4, "hip -> ankle")
		expect.near(G.sole, a1.Y + foot.Y / 2, 1e-4, "ankle -> sole")
		expect.near(G.halfFoot, foot.Z / 2, 1e-4, "half foot")
	end)

	test("T-168.1 row 10: the parameters are live Tune values (every path listed in TuneList)", function()
		local p = RunCycle.params()
		expect.near(p.stepTime, Config.Anim.Run.StepTime :: number, 1e-12)
		withParams({ ["Anim.Run.StepTime"] = 0.3, ["Anim.Run.Start.FrontHip"] = 70 }, function(q)
			expect.near(q.stepTime, 0.3, 1e-12)
			expect.near(q.start.FrontHip, 70, 1e-12)
		end)
	end)
end
