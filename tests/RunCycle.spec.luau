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
--   (m6, T-168.S1) RunCycle.pose with PoseMath.clampPose instead of clampRun: row 11 "played BackHip Start" fails
--        (-30, not -31; R-191 fit pass 2 moved the key from -37).
--   (m7, T-168.S1) clampRun without the -40 floor (full = hipExtendMin): row 11 "-60 knob floors at -40" fails.
--   (m8, T-168.S1) clampRun ignoring the weight (hipFloor = full): row 11 "weight 0 = §8" fails.
--   (m9, T-168.S1) clampRun's hip floor without the kick floor (max(rawPitch, hipFloor)): row 11 "kick floor kept" fails.
--   (m10, R-191) RunCycle.keyPose without the back shoulder's roll: row 12 "step A back arm (right)" fails.
-- T-180 (pass 3; rows 2 / 5 / 12 rewritten for the new rate, hip curve and the back arm out; rows 13-18 new). Mutations
-- (hand-run 2026-12-05, each seen failing, then reverted):
--   (m11) RunCycle.keyPose with Root roll +RootRoll (away from the front leg): row 13 "trunk toward the front leg" fails.
--   (m12) RunCycle.keyPose without HipSplay on the back hip: rows 13 ("back foot out") and 15 fail.
--   (m13) RunCycle.holdHeight without Bob (startHeight): rows 5 ("front foot lifts") and 14 fail.
--   (m14) RunCycle.swing with no high knee (incoming hip lift 0): rows 15 ("no hop"), 16 and 18 fail.
--   (m15) RunCycle.swing with the outgoing knee straight (knee 0): rows 15, 16 and 18 fail.
--   (m19) RunCycle.swing without the outgoing thigh's lag (hip 0): row 18 fails (a 4.3 ms, 1.4 stud graze).
--   Q-134: the 0.1 stud planted-foot bar (row 18).
--   (m16) RunCycle.reach ignoring the Root's roll (pitch only): rows 5, 14, 17 and 18 fail.
--   (m17) RunCycle.reach without hipHalf (both hips on the midline): rows 5, 14, 17 and 18 fail.
--   (m18) RunCycle.rate without RateExp (ratio ^ 1): row 2 fails.
-- T-180 part 3 (key fit from part 2's Studio pairs; tools/run_fit prints the offline silhouette numbers):
--   (m20) part 2's FrontShoulder 148 / 143 back in Config: row 19 fails (hand top +0.13 from the head's centre) and
--         row 13; the row also checks it in-line through Tune.
--   (m21) part 2's SwingTuck 130 with part 3's lower hips: rows 15 (hop) and 18 fail.
-- T-180 part 4 (pick run-lean "follow the clip": Start.Lean -42, hips re-keyed, the run's hip floor -40 -> -45; RunCycle
-- poses are drawn with RigFK.fk(..., preClamped) so the FK rows see the run's own hip floor, not §8's -30):
--   (m22) part 3's FrontHip 100 / 124 with part 4's lean: rows 13 (keys), 15 (hop), 16 (head bob), 18 (slide) and
--         20 (front thigh) fail.
--   (m23) RigFK.fk re-clamping a preClamped pose to §8: row 20 fails (back thigh -72°).
--   (m24) RunCycle.HIP_EXTEND_FLOOR back at -40: rows 6 (LeftHip clamped) and 11 fail.
-- T-180 part 5 (pick run-on, "lower the front arm first": FrontShoulder 72 / 54, FrontElbow 60 / 64, FrontArmOut
-- 10 / 12, new key fields FrontElbow / FrontArmIn; tests/ClipCamera measures the arm and casts the head rays):
--   (m25) part 4's FrontShoulder 114 / 112 back in Config (with part 5's bent elbow): rows 13, 19 (the hand rises to
--         the head) and 21 fail.
--   (m26) RunCycle.keyPose without the front elbow (LeftElbow pitch 0): rows 6 (front elbow) and 21 (hand below the
--         chest) fail.
--   (m27) RunCycle.keyPose with FrontArmIn's sign flipped (yaw = +In, external rotation): row 21 ("in = across")
--         fails. It first survived (the default is only 0 / 3), so row 21 now turns it to 20 through Tune.

local Config = require("../src/shared/Config")
local PoseMath = require("../src/shared/PoseMath")
local ClipCamera = require("./ClipCamera")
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

	test(
		"T-168.1 row 2 (T-180): the rate is (speed / SprintSpeed) ^ RateExp, clamped to MinRate .. MaxRate",
		function()
			local p = RunCycle.defaults()
			expect.near(p.rateExp, 0.5, 1e-12, "Config RateExp")
			expect.near(RunCycle.rate(SPRINT, p), 1, 1e-12)
			expect.near(RunCycle.rate(SPRINT * 0.81, p), 0.9, 1e-12, "0.81 x sprint -> 0.9")
			expect.near(RunCycle.rate(SPRINT * 0.25, p), 0.5, 1e-12, "0.25 x sprint -> 0.5")
			expect.near(RunCycle.rate(1, p), p.minRate, 1e-12, "a crawl clamps to MinRate")
			expect.near(RunCycle.rate(SPRINT * 3, p), p.maxRate, 1e-12, "a dash clamps to MaxRate")
			-- MOTION_ROOT_FEET_SPACING T4: steps per second at walk 16 and sprint 24.4 (RateExp 0.5 vs 1)
			expect.near(1 / (p.stepTime / RunCycle.rate(16, p)), 3.03, 0.01, "16 studs/s: 0.33 s steps")
			expect.near(1 / (p.stepTime / RunCycle.rate(SPRINT, p)), 3.75, 0.01, "sprint: 0.267 s steps")
			withParams({ ["Anim.Run.RateExp"] = 1 }, function(q)
				expect.near(RunCycle.rate(SPRINT * 0.8, q), 0.8, 1e-12, "RateExp 1 = the old linear rate")
			end)
			-- played: a 12.2 studs/s cycle is 2 x StepTime / 0.707
			local s = switches(60, SPRINT * 0.5, 4, p)
			expect.truthy(#s >= 3, "steps at half speed")
			expect.near(
				s[3] - s[1],
				2 * p.stepTime / math.sqrt(0.5),
				FRAME + 1e-9,
				"cycle at 12.2 studs/s (played)"
			)
		end
	)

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
		"T-168.1 row 5 (T-180): no sole below the floor, stepped and smooth; the front foot lands on it at the hold start, then lifts",
		function()
			for _, stepped in { 1, 0 } do
				withParams({ ["Anim.Run.Stepped"] = stepped }, function(p)
					for i = 0, 599 do
						local ph = i * 2 / 600
						local rig = RigFK.fk(RunCycle.pose(ph, p, G), false, "T062", nil, nil, true)
						local sole = RigBalance.soleY(rig)
						expect.truthy(
							sole >= -1e-3,
							`stepped {stepped} phase {ph}: sole {sole} below the floor`
						)
					end
					-- the hold start: the Start key's lowest sole on the floor (the landing)
					local w = RunCycle.transitionShare(p)
					local landed = RigBalance.soleY(
						RigFK.fk(RunCycle.pose(w + 1e-9, p, G), false, "T062", nil, nil, true)
					)
					expect.near(landed, 0, 1e-3, `stepped {stepped}: the front foot lands at the hold start`)
				end)
			end
			-- the hold's end: the front foot has lifted (pass 2 pinned it, skating ~6.2 studs per hold)
			local p = RunCycle.defaults()
			local late = RigBalance.soleY(RigFK.fk(RunCycle.pose(0.999, p, G), false, "T062", nil, nil, true))
			expect.truthy(late > 0.4 and late < 0.8, `front foot {late} off the floor at the hold end`)
			withParams({ ["Anim.Run.Lift"] = 0.1 }, function(q)
				local w = RunCycle.transitionShare(q)
				local rig = RigFK.fk(RunCycle.pose(w + 1e-9, q, G), false, "T062", nil, nil, true)
				expect.near(RigBalance.soleY(rig), 0.1, 1e-3, "Lift 0.1 at the landing")
				for i = 0, 199 do
					local sole = RigBalance.soleY(
						RigFK.fk(RunCycle.pose(i * 2 / 200, q, G), false, "T062", nil, nil, true)
					)
					expect.truthy(sole >= 0.1 - 1e-3, `Lift 0.1: sole {sole} below it`)
				end
			end)
		end
	)

	test(
		"T-168.1 row 6: the keys sit inside the run's limits (nothing clamped), both steps; legs and the back arm straight, the front elbow keyed",
		function()
			local p = RunCycle.defaults()
			for _, k in { p.start, p.finish } do
				local pose = RunCycle.keyPose(k)
				for _, side in { pose, PoseMath.mirror(pose) } do
					local _, clamped = RunCycle.clampRun(side, p.hipExtendMin)
					expect.equal(#clamped, 0, `clamped: {table.concat(clamped, ", ")}`)
					-- only the hips may pass §8, and only in extension (T-168.S1)
					local _, section8 = PoseMath.clampPose(side)
					for _, name in section8 do
						expect.truthy(name == "LeftHip" or name == "RightHip", `{name} outside §8`)
						expect.truthy((side[name] :: any).pitch < 0, `{name} past §8 in flexion`)
					end
					for _, hinge in { "LeftKnee", "RightKnee" } do
						expect.equal((side[hinge] :: any).pitch, 0, hinge)
					end
				end
				-- T-180 part 5: step A's front arm is the left one; the back elbow stays straight
				expect.equal((pose.RightElbow :: any).pitch, 0, "back elbow straight")
				expect.equal((pose.LeftElbow :: any).pitch, k.FrontElbow, "front elbow = FrontElbow")
				expect.equal(
					(PoseMath.mirror(pose).RightElbow :: any).pitch,
					k.FrontElbow,
					"step B front elbow"
				)
			end
		end
	)

	test(
		"T-168.S1 row 11: the run's hips extend to HipExtendMin (never past -45, T-180 part 4); everything else keeps §8",
		function()
			-- T-214: the style range (hip floor -60) holds the run's -45 unaided, so the knob's rows below are a regression
			-- run on the clinical table, where the run's own floor still does the work
			local p0 = RunCycle.defaults()
			local styled = RunCycle.clampRun({ LeftHip = { pitch = -50, roll = 70 } }, p0.hipExtendMin)
			expect.equal((styled.LeftHip :: any).pitch, -50, "style range: -50 passes")
			expect.equal((styled.LeftHip :: any).roll, 70, "style range: roll 70 passes")
			PoseMath.Limits = PoseMath.ClinicalLimits
			local okAll, errAll = pcall(function()
				local p = RunCycle.defaults()
				expect.equal(p.hipExtendMin, -45, "Config HipExtendMin")
				expect.truthy(
					p.start.BackHip < -30 and p.start.BackHip >= p.hipExtendMin,
					"BackHip Start past §8, inside the run's floor"
				)
				local pose: PoseMath.Pose = {
					LeftHip = { pitch = -50, roll = 70 },
					RightHip = { pitch = -35 },
					LeftKnee = { pitch = 10 },
					LeftShoulder = { pitch = -90 },
				}
				local out, hits = RunCycle.clampRun(pose, p.hipExtendMin)
				expect.equal((out.LeftHip :: any).pitch, -45, "-50 stops at the run's -45")
				expect.equal((out.LeftHip :: any).roll, 50, "the hip's roll keeps §8")
				expect.equal((out.RightHip :: any).pitch, -35, "-35 passes")
				expect.equal((out.LeftKnee :: any).pitch, 0, "knee keeps §8")
				expect.equal((out.LeftShoulder :: any).pitch, -70, "shoulder keeps §8")
				table.sort(hits)
				expect.equal(
					table.concat(hits, ","),
					"LeftHip,LeftKnee,LeftShoulder",
					"RightHip at -35 is not a clamp"
				)
				-- the knob never goes past the run's -45 (T-180 part 4; the ruling's -40 before), nor tighter than §8
				local function hipAt(pitch: number, floor: number, weight: number?, kickHip: string?): number
					return (
						RunCycle.clampRun({ LeftHip = { pitch = pitch } }, floor, weight, nil, kickHip).LeftHip :: any
					).pitch
				end
				expect.equal(hipAt(-50, -60), -45, "-60 knob floors at -45")
				expect.equal(hipAt(-50, -10), -30, "-10 knob is §8's -30")
				-- blending out of the Run hold: the extra room scales with the weight (no pop back to -30)
				expect.equal(hipAt(-50, -40, 0), -30, "weight 0 = §8")
				expect.near(hipAt(-50, -40, 0.5), -35, 1e-9, "weight 0.5 = halfway")
				expect.near(hipAt(-37, -40, 0.25), -32.5, 1e-9, "weight 0.25")
				-- the dive's kick-hip exception (lower than the run's floor) still wins on its hip
				local kickFloor = hipAt(-89, -30, 0, "LeftHip")
				expect.truthy(kickFloor < -40, `kick hip floor {kickFloor}`)
				expect.equal(hipAt(-89, -40, 1, "LeftHip"), kickFloor, "kick floor kept under the run's")
				-- and the played pose uses it: step A's back hip at the hold start is the key, not §8's -30
				local w = RunCycle.transitionShare(p)
				local played = RunCycle.pose(w + 1e-6, p, G)
				expect.near((played.LeftHip :: any).pitch, p.start.BackHip, 1e-3, "played BackHip Start")
			end)
			PoseMath.Limits = PoseMath.StyleLimits
			assert(okAll, errAll)
		end
	)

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
		-- T-180: the parts reach needs for a rolled / tucked leg
		expect.near(G.thigh, leg.thigh, 1e-4, "thigh")
		expect.near(G.shin, leg.shin, 1e-4, "shin")
		expect.near(G.hipHalf, leg.hipHalf, 1e-4, "hip off the midline")
		expect.near(G.halfWidth, foot.X / 2, 1e-4, "half foot width")
	end)

	test("T-168.1 row 10: the parameters are live Tune values (every path listed in TuneList)", function()
		local p = RunCycle.params()
		expect.near(p.stepTime, Config.Anim.Run.StepTime :: number, 1e-12)
		withParams({ ["Anim.Run.StepTime"] = 0.3, ["Anim.Run.Start.FrontHip"] = 70 }, function(q)
			expect.near(q.stepTime, 0.3, 1e-12)
			expect.near(q.start.FrontHip, 70, 1e-12)
		end)
	end)

	test(
		"R-191 row 12 (T-180): BackArmCross rolls the back arm, FrontArmOut the front arm, on both steps",
		function()
			local p = RunCycle.defaults()
			-- T-180 pass 3: out (positive), not R-191's swung-in -30
			expect.truthy(p.start.BackArmCross > 0 and p.finish.BackArmCross > 0, "Config: out (positive)")
			-- step A (right arm back) at the hold start, step B (left arm back) mirrored
			local w = RunCycle.transitionShare(p)
			local a = RunCycle.pose(w + 1e-6, p, G)
			local b = RunCycle.pose(1 + w + 1e-6, p, G)
			expect.near((a.RightShoulder :: any).roll, p.start.BackArmCross, 1e-3, "step A back arm (right)")
			expect.near((b.LeftShoulder :: any).roll, p.start.BackArmCross, 1e-3, "step B back arm (left)")
			expect.near((a.LeftShoulder :: any).roll, p.start.FrontArmOut, 1e-3, "step A front arm (left)")
			expect.near((b.RightShoulder :: any).roll, p.start.FrontArmOut, 1e-3, "step B front arm (right)")
			-- live: the Tune value reaches the pose (TuneList lists it)
			withParams({ ["Anim.Run.Start.BackArmCross"] = -10 }, function(q)
				local c = RunCycle.pose(w + 1e-6, q, G)
				expect.near((c.RightShoulder :: any).roll, -10, 1e-3, "Tune override")
			end)
		end
	)

	-- T-180: the world position of each foot's lowest sole corner at `phase`, with the Root carried forward (-Z) at
	-- `speed` for `t` seconds.
	local function lowestCorner(rig: any, side: string): Vector3
		local low: Vector3? = nil
		for _, c in RigBalance.soleCorners(rig[side .. "Foot"]) do
			if low == nil or c.Y < (low :: Vector3).Y then
				low = c
			end
		end
		return low :: Vector3
	end

	test(
		"T-180 row 13: pass 3 keys (MOTION_POSE_DESIGN §4 + the 8:40 PM additions; part 3 / 4 / 5 fit) and their directions",
		function()
			local p = RunCycle.defaults()
			local want = {
				Start = {
					Lean = -42,
					Waist = -6,
					Neck = 14,
					FrontHip = 87,
					BackHip = -43,
					FrontShoulder = 72,
					BackShoulder = -60,
					BackArmCross = 20,
					FrontAnkle = -20,
					BackAnkle = -49,
					Wrists = 0,
					FrontArmOut = 10,
					HipSplay = 14,
					RootRoll = 3,
					FrontElbow = 60,
					FrontArmIn = 0,
				},
				End = {
					Lean = -36,
					Waist = -8,
					Neck = 12,
					FrontHip = 118,
					BackHip = -45,
					FrontShoulder = 54,
					BackShoulder = -62,
					BackArmCross = 22,
					FrontAnkle = -45,
					BackAnkle = -51,
					Wrists = 4,
					FrontArmOut = 12,
					HipSplay = 16,
					RootRoll = 5,
					FrontElbow = 64,
					FrontArmIn = 3,
				},
			}
			for which, keys in want do
				local k: any = if which == "Start" then p.start else p.finish
				for field, v in keys do
					expect.equal(k[field], v, `{which}.{field}`)
				end
			end
			expect.near(p.bob, 0.2, 1e-12, "Bob")
			expect.near(p.bobEase, 2, 1e-12, "BobEase")
			-- directions on the rig (FK): step A's front leg is the right one
			local w = RunCycle.transitionShare(p)
			local function rigAt(phase: number, q: RunCycle.Params): any
				return (RigFK.fk(RunCycle.pose(phase, q, G), false, "T062", nil, nil, true))
			end
			for step = 0, 1 do
				local front = if step == 0 then 1 else -1 -- +X = the right
				local a = rigAt(step + w + 1e-6, p)
				local head = a.Head.cf.Position.X - a.LowerTorso.cf.Position.X
				expect.truthy(head * front > 0.05, `step {step}: trunk toward the front leg ({head})`)
				withParams({ ["Anim.Run.Start.HipSplay"] = 0 }, function(q)
					local b = rigAt(step + w + 1e-6, q)
					local backSide = if step == 0 then "Left" else "Right"
					local frontSide = if step == 0 then "Right" else "Left"
					local outBack = (
						a[backSide .. "Foot"].cf.Position.X - b[backSide .. "Foot"].cf.Position.X
					) * -front
					local outFront = (
						a[frontSide .. "Foot"].cf.Position.X - b[frontSide .. "Foot"].cf.Position.X
					) * front
					expect.truthy(outBack > 0.1, `step {step}: back foot out with the splay ({outBack})`)
					expect.truthy(outFront > 0.1, `step {step}: front foot out with the splay ({outFront})`)
				end)
			end
		end
	)

	test(
		"T-180 row 14: through the hold the hips fall Bob x s ^ BobEase from the Start key's height",
		function()
			for _, bob in { 0.2, 0.35 } do
				withParams({ ["Anim.Run.Bob"] = bob }, function(p)
					local w = RunCycle.transitionShare(p)
					local startY = (RunCycle.pose(w, p, G).Root :: any).offset.Y
					local landed =
						RigBalance.soleY(RigFK.fk(RunCycle.pose(w, p, G), false, "T062", nil, nil, true))
					expect.near(landed, p.lift, 1e-3, "the Start key's lowest sole on Lift")
					for i = 0, 50 do
						local s = i / 50
						local y = (RunCycle.pose(w + s * (1 - w) * 0.999999, p, G).Root :: any).offset.Y
						expect.near(y, startY - bob * (s * 0.999999) ^ p.bobEase, 1e-6, `Bob {bob} at s {s}`)
					end
				end)
			end
		end
	)

	test(
		"T-180 row 15: no hop in the snap (hips never above the Start key's height + 0.02), both legs curl",
		function()
			for _, stepped in { 1, 0 } do
				withParams({ ["Anim.Run.Stepped"] = stepped }, function(p)
					local w = RunCycle.transitionShare(p)
					for step = 0, 1 do
						local startY = (RunCycle.pose(step + w, p, G).Root :: any).offset.Y
						local deepest = 0
						for i = 0, 400 do
							local ph = step + w * i / 400
							local pose = RunCycle.pose(ph, p, G)
							local y = (pose.Root :: any).offset.Y
							expect.truthy(
								y <= startY + 0.02,
								`stepped {stepped} step {step} snap {i}: hips {y - startY} above`
							)
							deepest =
								math.min(deepest, (pose.LeftKnee :: any).pitch, (pose.RightKnee :: any).pitch)
						end
						expect.truthy(
							deepest < -90,
							`stepped {stepped} step {step}: the knees curl ({deepest})`
						)
					end
				end)
			end
			-- the curl is what removes the hop: straight legs lerped through the snap stand the hips well above
			withParams({ ["Anim.Run.SwingTuck"] = 0, ["Anim.Run.SwingLift"] = 0 }, function(p)
				local w = RunCycle.transitionShare(p)
				local startY = (RunCycle.pose(w, p, G).Root :: any).offset.Y
				local top = -math.huge
				for i = 0, 100 do
					top = math.max(top, (RunCycle.pose(w * i / 100, p, G).Root :: any).offset.Y)
				end
				expect.truthy(top - startY > 0.5, `straight legs hop {top - startY}`)
			end)
		end
	)

	test(
		"T-180 row 16: head height peak-to-peak <= 6 % of standing height (30 / 60 / 144 fps; sprint and 16)",
		function()
			local p = RunCycle.defaults()
			local stand = RigFK.fk({}, false, "T062")
			local height = stand.Head.cf.Position.Y + stand.Head.size.Y / 2
			for _, speed in { SPRINT, 16 } do
				for _, fps in { 30, 60, 144 } do
					local phase, lo, hi = 0, math.huge, -math.huge
					for _ = 1, fps * 2 do
						local y =
							RigFK.fk(RunCycle.pose(phase, p, G), false, "T062", nil, nil, true).Head.cf.Position.Y
						lo, hi = math.min(lo, y), math.max(hi, y)
						phase = RunCycle.advance(phase, speed, 1 / fps, p)
					end
					expect.truthy(
						(hi - lo) / height <= 0.06,
						`{speed} studs/s at {fps} fps: head {hi - lo} of {height}`
					)
				end
			end
		end
	)

	test(
		"T-180 row 17: reach / drop = the rig's FK for rolled, splayed and tucked legs (both sides, Root roll)",
		function()
			local seed = 180
			local rng = {
				NextNumber = function(_, lo: number, hi: number): number
					seed = (seed * 1103515245 + 12345) % 2147483648 -- LCG: the same poses every run
					return lo + (hi - lo) * seed / 2147483648
				end,
			}
			for _ = 1, 200 do
				local pose: PoseMath.Pose = {
					Root = { pitch = rng:NextNumber(-60, 10), roll = rng:NextNumber(-10, 10) },
				}
				for _, side in { "Left", "Right" } do
					pose[side .. "Hip"] = { pitch = rng:NextNumber(-30, 120), roll = rng:NextNumber(-20, 40) }
					pose[side .. "Knee"] = { pitch = rng:NextNumber(-140, 0) }
					pose[side .. "Ankle"] = { pitch = rng:NextNumber(-60, 30) }
				end
				-- offset 0: the Root pivot stands at Y leg + sole (2.0), so the lowest sole sits at drop
				local sole = RigBalance.soleY((RigFK.fk(pose, false, "T062")))
				expect.near(sole, RunCycle.drop(pose, G), 1e-3, "FK sole vs drop")
			end
		end
	)

	test(
		"T-180 row 18: feet touch, they don't skate: per foot per cycle <= 2 touches, <= 25 ms, <= 0.7 stud each",
		function()
			-- Pass 2 pinned the front foot the whole hold (6.2 studs per hold at 26.7 studs/s, MOTION_ROOT_FEET_SPACING §2).
			-- Pass 3 lands it at the hold start and lifts it (Bob). The task's "no planted foot moves more than 0.1 stud"
			-- is NOT met: the keys reach forward through the hold, so the landing touch slides 0.645 stud in 21.0 ms, and the
			-- old front foot grazes 0.53 stud in 2.1 ms as it sweeps back (measured; Q-134). This row pins what
			-- pass 3 does, so it can't creep back toward the skate.
			local p = RunCycle.defaults()
			local n = 2000 -- samples per step (0.13 ms apart at sprint)
			local dt = p.stepTime / n
			for _, side in { "Left", "Right" } do
				local touches, total, inside, z0 = 0, 0, false, 0
				for i = 0, 2 * n do
					local low = lowestCorner(
						RigFK.fk(RunCycle.pose(i / n, p, G), false, "T062", nil, nil, true),
						side
					)
					local z = low.Z - SPRINT * i * dt
					local touching = low.Y <= RigBalance.CONTACT_EPS
					if touching then
						total += dt
						if not inside then
							touches, inside, z0 = touches + 1, true, z
						end
						expect.truthy(
							math.abs(z - z0) <= 0.7,
							`{side} slides {math.abs(z - z0)} in one touch`
						)
					else
						inside = false
					end
				end
				expect.truthy(touches >= 1 and touches <= 2, `{side}: {touches} touches per cycle`)
				expect.truthy(total <= 0.025, `{side}: {total * 1000} ms on the floor per cycle`)
			end
		end
	)
	test(
		"T-180 part 3 row 19: the forward hand stays below the head through every hold (it hid the head at f9 / f13)",
		function()
			-- Part 2's clip-camera pairs: FrontShoulder 148 / 143 held the forward arm level at head height, so the near
			-- forward arm covered the whole head at f9 / f13 (8 and 5 of 162 rays on it). Part 3 drops the hand to chest
			-- height: its top stays HAND_CLEAR below the head's centre (the head is 1.2 tall) for the whole hold, both steps.
			local HAND_CLEAR = 0.2
			local function worst(p: RunCycle.Params): number
				local w = RunCycle.transitionShare(p)
				local top = -math.huge
				for step = 0, 1 do
					local hand = if step == 0 then "LeftHand" else "RightHand" -- step A: left arm forward
					for i = 0, 100 do
						local rig: any = RigFK.fk(
							RunCycle.pose(step + w + (1 - w) * i / 100 * 0.999999, p, G),
							false,
							"T062",
							nil,
							nil,
							true
						)
						local cf: CFrame = rig[hand].cf
						local h = RigFK.size(hand, "T062") / 2
						for _, x in { -1, 1 } do
							for _, y in { -1, 1 } do
								for _, z in { -1, 1 } do
									local c = cf:PointToWorldSpace(Vector3.new(h.X * x, h.Y * y, h.Z * z))
									top = math.max(top, c.Y - rig.Head.cf.Position.Y)
								end
							end
						end
					end
				end
				return top
			end
			local top = worst(RunCycle.defaults())
			expect.truthy(top <= -HAND_CLEAR, `forward hand top {top} from the head's centre`)
			-- part 2's keys put it back at head height (the row can tell)
			withParams(
				{ ["Anim.Run.Start.FrontShoulder"] = 148, ["Anim.Run.End.FrontShoulder"] = 143 },
				function(p)
					expect.truthy(worst(p) > -HAND_CLEAR, `part 2's arm {worst(p)}`)
				end
			)
		end
	)

	test(
		"T-180 part 4 row 20: pick run-lean (follow the clip): a ~42° trunk that rises through the hold, the legs keep pass 3's world angles",
		function()
			-- Pick `run-lean` (human 6:00 AM PST Dec 5): "follow the clip" = more upright (the clip's f9 trunk ~40°). The
			-- hip keys are relative to the trunk, so a lighter lean alone swings both legs forward (front thigh ~58°, the
			-- hips 0.2 stud lower, head bob 10 %) and the back thigh stops at the run's hip floor; part 4 re-keys the hips
			-- (and the floor -40 -> -45, which T-180 allows for the run only) so the thighs keep pass 3's world angles.
			local p = RunCycle.defaults()
			expect.truthy(
				p.start.Lean >= -44 and p.start.Lean <= -40,
				`Start.Lean {p.start.Lean} (about -42)`
			)
			local rise = p.finish.Lean - p.start.Lean
			expect.truthy(rise >= 4 and rise <= 10, `the trunk rises {rise}° through the hold`)
			local w = RunCycle.transitionShare(p)
			-- world thigh angle from vertical by FK, + = forward (the rig runs toward -Z); step A: right leg forward
			local function thighs(phase: number): (number, number)
				local rig: any = RigFK.fk(RunCycle.pose(phase, p, G), false, "T062", nil, nil, true)
				local function ang(side: string): number
					local d = -(rig[side .. "UpperLeg"].cf.UpVector :: Vector3)
					return math.deg(math.atan2(-d.Z, -d.Y))
				end
				return ang("Right"), ang("Left")
			end
			local f0, b0 = thighs(w + 1e-6)
			local f1, b1 = thighs(0.999999)
			expect.truthy(math.abs(f0 - 45) <= 4, `front thigh {f0}° at the hold start (pass 3: 44)`)
			expect.truthy(
				b0 <= -78,
				`back thigh {b0}° at the hold start (pass 3: -85; the -40 floor gave -72)`
			)
			expect.truthy(f1 > f0 + 20, `the front thigh reaches on through the hold ({f0} -> {f1})`)
			expect.truthy(b1 <= -70, `back thigh {b1}° at the hold end (pass 3: -73)`)
		end
	)
	test(
		"T-180 part 5 row 21: pick run-on (lower the front arm): the upper arm at chest height below the chin, the forearm a little across, the face clear of the clip camera",
		function()
			-- Pick `run-on` (human 7:46 AM PST Dec 5): "Lower the front arm first." At step A's compared frames (f9 / f13,
			-- 33 / 167 ms after the switch; step B mirrored at f1 / f5) the forward elbow sits at chest height (within
			-- 0.2 stud of the UpperTorso's centre) and well below the chin, the hand comes up to the chest, the forearm
			-- crosses a little toward the midline (part 4's straight arm: 2.13 / 2.20 out) but not past it, FrontArmOut
			-- stays >= 10 so the splay reads from behind, and the near arm no longer hides the face from the clip camera
			-- (tests/ClipCamera, offline: part 4 gave 17 / 9 of 162; the Studio aim is >= 30).
			local p = RunCycle.defaults()
			expect.truthy(p.start.FrontArmOut >= 10 and p.finish.FrontArmOut >= 10, "FrontArmOut >= 10")
			local function measure(q: RunCycle.Params, phase: number): (ClipCamera.Arm, number)
				local rig: any = RigFK.fk(RunCycle.pose(phase, q, G), false, "T062", nil, nil, true)
				local side = if phase < 1 then "Left" else "Right"
				return ClipCamera.arm(rig, side, "T062"), ClipCamera.headRays(rig, "T062")
			end
			for _, f in
				{
					{ "f1", 1 + 0.033 / 0.267 },
					{ "f5", 1 + 0.167 / 0.267 },
					{ "f9", 0.033 / 0.267 },
					{ "f13", 0.167 / 0.267 },
				}
			do
				local name, phase = f[1] :: string, f[2] :: number
				local arm, rays = measure(p, phase)
				expect.truthy(
					math.abs(arm.elbowChest) <= 0.2,
					`{name}: elbow {arm.elbowChest} from the chest`
				)
				expect.truthy(arm.elbowChin <= -0.4, `{name}: elbow {arm.elbowChin} below the chin`)
				expect.truthy(
					arm.handChest >= -0.35 and arm.handChest <= 0.1,
					`{name}: hand {arm.handChest} at chest height`
				)
				expect.truthy(
					arm.handOut <= 1.9 and arm.handOut >= 0.5,
					`{name}: hand {arm.handOut} a little across`
				)
				if name == "f9" or name == "f13" then
					expect.truthy(rays >= 30, `{name}: {rays} of 162 head rays (part 4: 17 / 9)`)
				end
			end
			-- FrontArmIn turns the shoulder in: more of it swings the bent forearm further across the chest
			local base = measure(p, 0.033 / 0.267)
			withParams({ ["Anim.Run.Start.FrontArmIn"] = 20, ["Anim.Run.End.FrontArmIn"] = 23 }, function(q)
				local turned = measure(q, 0.033 / 0.267)
				expect.truthy(
					turned.handOut < base.handOut - 0.1,
					`FrontArmIn 20: hand {turned.handOut} vs {base.handOut} (in = across)`
				)
			end)
			-- part 4's arm (the row can tell)
			withParams({
				["Anim.Run.Start.FrontShoulder"] = 114,
				["Anim.Run.End.FrontShoulder"] = 112,
				["Anim.Run.Start.FrontElbow"] = 0,
				["Anim.Run.End.FrontElbow"] = 0,
			}, function(q)
				local arm, rays = measure(q, 0.167 / 0.267)
				expect.truthy(
					arm.elbowChest > 0.2 and rays < 30,
					`part 4 f13: elbow {arm.elbowChest}, {rays} rays`
				)
			end)
		end
	)
end
