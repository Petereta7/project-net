--!strict
-- T-214: joint limits are a suggestion (human 9:00 PM PST Dec 5: "yea the joint limit is mainly a suggestion but for more
-- impact / better game feel go ahead and bypass it, apply this to all animations"). Rows:
--   * the clamp is the style range (PoseMath.StyleLimits, the Architect's [I] numbers), the clinical table is kept as is
--     (PoseMath.ClinicalLimits), hinges stay one-way;
--   * pastClinical lists values past §8 as style (cocking / the kick hip widen it as the old exceptions did);
--   * each hard guard (PoseGuard) fails on a deliberately wrong pose and passes the right-looking neighbours;
--   * every pose, one-shot frame, dive frame and §9 flight frame the game draws passes the guards;
--   * the widening adds no pop: style vs clinical timelines at 30 / 60 / 144 fps (PoseGuard.addedPop);
--   * step maths: jointStep / maxStep / addedPop.
-- Mutants (T-214 STATUS): style table = clinical, hinge sign flipped, twist test off, leg tolerance on the arms, arms not
-- tested against the head, armBackwards hang test inverted, addedPop without the growth margin, cocking max not kept,
-- pastClinical without the cocking widening, the elbow's style max at the clinical 150: all killed. Equivalent: the thigh
-- tested against the LowerTorso too (its own root sits 0.16-0.20 inside that box at every hip angle, under PEN_TOL_LEG).

local Config = require("../src/shared/Config") :: any
local PoseGuard = require("../src/shared/PoseGuard")
local PoseGuardFrames = require("./PoseGuardFrames")
local PoseMath = require("../src/shared/PoseMath")
local ReceiveCoverage = require("./ReceiveCoverage")
local RigFK = require("./RigFK")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local function rigOf(pose: PoseMath.Pose, clamp: boolean?): any
	local p = if clamp then (PoseMath.clampPose(pose)) else pose
	return (RigFK.fk(p, nil, nil, nil, nil, true))
end

local function has(lines: { string }, needle: string): boolean
	for _, l in lines do
		if string.find(l, needle, 1, true) then
			return true
		end
	end
	return false
end

return function(test: (string, () -> (), any?) -> ())
	test(
		"T-214 clamp: the style range for every joint, the clinical table unchanged, hinges one-way",
		function()
			local S, C = PoseMath.StyleLimits :: any, PoseMath.ClinicalLimits :: any
			expect.equal(PoseMath.Limits, PoseMath.StyleLimits)
			local function range(t: any, j: string, axis: string): string
				local r = t[j][axis]
				return if r then `{r.min}..{r.max}` else "none"
			end
			local style = {
				Shoulder = { pitch = "-120..220", roll = "-90..200", yaw = "-130..160" },
				Elbow = { pitch = "0..160", roll = "none", yaw = "none" },
				Wrist = { pitch = "-110..110", roll = "-70..80", yaw = "none" },
				Hip = { pitch = "-60..160", roll = "-60..80", yaw = "-90..90" },
				Knee = { pitch = "-145..0", roll = "none", yaw = "none" }, -- not -155: the heels cross (SpikeFit)
				Ankle = { pitch = "-90..60", roll = "-70..70", yaw = "none" },
			}
			local clinical = {
				Shoulder = { pitch = "-70..180", roll = "-40..180", yaw = "-80..100" },
				Elbow = { pitch = "0..150", roll = "none", yaw = "none" },
				Wrist = { pitch = "-80..80", roll = "-30..40", yaw = "none" },
				Hip = { pitch = "-30..130", roll = "-30..50", yaw = "-55..55" },
				Knee = { pitch = "-145..0", roll = "none", yaw = "none" },
				Ankle = { pitch = "-60..30", roll = "-30..30", yaw = "none" },
			}
			for kind, axes in style do
				for _, side in { "Left", "Right" } do
					for axis, want in axes do
						expect.equal(range(S, side .. kind, axis), want, `style {side}{kind}.{axis}`)
						expect.equal(
							range(C, side .. kind, axis),
							clinical[kind][axis],
							`clinical {side}{kind}.{axis}`
						)
					end
				end
			end
			expect.equal(
				range(S, "Waist", "pitch")
					.. " "
					.. range(S, "Waist", "roll")
					.. " "
					.. range(S, "Waist", "yaw"),
				"-130..70 -80..80 -80..80"
			)
			expect.equal(
				range(S, "Neck", "pitch") .. " " .. range(S, "Neck", "roll") .. " " .. range(S, "Neck", "yaw"),
				"-90..90 -90..90 -90..90"
			)
			expect.equal(
				range(C, "Waist", "pitch")
					.. " "
					.. range(C, "Waist", "roll")
					.. " "
					.. range(C, "Waist", "yaw"),
				"-100..40 -40..40 -40..40"
			)
			expect.equal(
				range(C, "Neck", "pitch") .. " " .. range(C, "Neck", "roll") .. " " .. range(C, "Neck", "yaw"),
				"-55..55 -55..55 -90..90"
			)
			expect.equal(S.Root, nil, "Root: no clamp")
			-- hinges: one-way, no twist, no hyperextension
			local e = PoseMath.clampJoint("LeftElbow", { pitch = -20, yaw = 15, roll = 5 })
			expect.equal(e.pitch, 0)
			expect.equal(e.yaw, 0)
			expect.equal(e.roll, 0)
			expect.equal(PoseMath.clampJoint("RightKnee", { pitch = 25 }).pitch, 0)
			-- an over-range value is still clamped (to the style range) and reported
			local out, list = PoseMath.clampPose({ RightHip = { pitch = 175 }, Waist = { roll = 60 } })
			expect.equal(out.RightHip.pitch, 160)
			expect.equal(out.Waist.roll, 60, "past the clinical 40, inside the style 80")
			expect.equal(table.concat(list, ","), "RightHip")
		end
	)

	test("T-214 pastClinical: style entries past §8, sorted; cocking and the kick hip widen it", function()
		local pose = {
			Waist = { roll = 55, pitch = -10 },
			RightShoulder = { roll = -60, yaw = 120 },
			LeftHip = { roll = 65 },
			RightHip = { pitch = -50 },
			LeftElbow = { pitch = 90 },
			Root = { pitch = -88 },
		}
		local function text(list: { PoseMath.StyleEntry }): string
			local parts = {}
			for _, s in list do
				table.insert(parts, `{s.joint}.{s.axis} {s.value} ({s.min}..{s.max})`)
			end
			return table.concat(parts, ", ")
		end
		expect.equal(
			text(PoseMath.pastClinical(pose)),
			"LeftHip.roll 65 (-30..50), RightHip.pitch -50 (-30..130), RightShoulder.roll -60 (-40..180), RightShoulder.yaw 120 (-80..100), Waist.roll 55 (-40..40)"
		)
		expect.equal(
			text(PoseMath.pastClinical(pose, true, "RightHip")),
			"LeftHip.roll 65 (-30..50), RightShoulder.roll -60 (-40..180), Waist.roll 55 (-40..40)"
		)
		expect.equal(#PoseMath.pastClinical({ LeftKnee = { pitch = -90 }, Neck = { pitch = 50 } }), 0)
		-- an axis the clinical table does not list counts from 0
		expect.equal(text(PoseMath.pastClinical({ RightElbow = { yaw = 3 } })), "RightElbow.yaw 3 (0..0)")
	end)

	test(
		"T-214 guards: each fails on a deliberately wrong pose, the right-looking neighbours pass",
		function()
			-- right-looking: rest, a bent elbow, a bent knee, the dip's arms swung back, the set's arms overhead, hands behind
			for _, c in
				{
					{ "rest", {} },
					{ "elbow 90", { RightElbow = { pitch = 90 } } },
					{ "knee -90", { LeftKnee = { pitch = -90 } } },
					{ "dip arm back", { RightShoulder = { pitch = -90 }, RightElbow = { pitch = 40 } } },
					{
						"arm back past §8",
						{ RightShoulder = { pitch = -120 }, RightElbow = { pitch = 60 } },
					},
					{
						"overhead, elbow folded",
						{ RightShoulder = { pitch = 180 }, RightElbow = { pitch = 100 } },
					},
					{ "arm across the chest, raised", { RightShoulder = { roll = -90, pitch = 90 } } },
					{ "knee to the chest", { RightHip = { pitch = 150 }, RightKnee = { pitch = -150 } } },
				} :: { any }
			do
				local lines = PoseGuard.check(rigOf(c[2], true))
				expect.equal(table.concat(lines, "; "), "", c[1])
			end
			-- wrong: built past the clamp (the FK draws them as given), so the guards see what the clamp would stop
			local cases: { { any } } = {
				{ "elbow -40", { RightElbow = { pitch = -40 } }, "RightElbow bends the wrong way" },
				{ "knee +40", { LeftKnee = { pitch = 40 } }, "LeftKnee bends the wrong way" },
				{ "elbow twisted", { RightElbow = { pitch = 60, yaw = 30 } }, "RightElbow twisted" },
				{
					"arm through the chest",
					{ RightShoulder = { roll = -100 } },
					"RightUpperArm/UpperTorso through the body",
				},
				{
					"hand in the head",
					{ RightShoulder = { pitch = 160, roll = -60 }, RightElbow = { pitch = 130 } },
					"/Head through the body",
				},
				{
					"thigh through the chest",
					{ RightHip = { pitch = 180 } },
					"RightUpperLeg/UpperTorso through the body",
				},
				{
					"arm turned round",
					{ RightShoulder = { yaw = 180 }, RightElbow = { pitch = 90 } },
					"Right arm backwards",
				},
			}
			for _, c in cases do
				local lines = PoseGuard.check(rigOf(c[2]))
				expect.truthy(has(lines, c[3]), `{c[1]}: {table.concat(lines, "; ")}`)
			end
			-- inside the style range and still wrong: the guards, not the clamp, stop these
			for _, c in
				{
					{
						"yaw 160, elbow 90 (style max)",
						{ RightShoulder = { yaw = 160 }, RightElbow = { pitch = 90 } },
					},
					{
						"yaw -130, elbow 90 (style min)",
						{ LeftShoulder = { yaw = -130 }, LeftElbow = { pitch = 90 } },
					},
					{ "arm across the chest at shoulder height", { RightShoulder = { roll = -90 } } },
				} :: { any }
			do
				local _, hit = PoseMath.clampPose(c[2])
				expect.equal(#hit, 0, `{c[1]}: inside the style range`)
				expect.truthy(#PoseGuard.check(rigOf(c[2], true)) > 0, `{c[1]}: a guard fails`)
			end
			-- the hanging fold: the same elbow bend reads backwards only when the arm hangs and folds back
			expect.truthy(
				has(
					PoseGuard.armBackwards(
						rigOf({ RightShoulder = { yaw = 160 }, RightElbow = { pitch = 90 } })
					),
					"Right"
				)
			)
			expect.equal(
				#PoseGuard.armBackwards(
					rigOf({ RightShoulder = { yaw = 160, pitch = 120 }, RightElbow = { pitch = 90 } })
				),
				0
			)
			expect.equal(
				#PoseGuard.armBackwards(rigOf({ RightShoulder = { yaw = 160 }, RightElbow = { pitch = 10 } })),
				0
			)
			-- reaching forward-down with the forearm folding back toward the body: backwards too (no hand-behind condition)
			expect.truthy(
				has(
					PoseGuard.armBackwards(
						rigOf({ RightShoulder = { pitch = 50, yaw = 180 }, RightElbow = { pitch = 40 } })
					),
					"Right"
				)
			)
			-- the left arm mirrors (yaw is mirrored per side: + = external on both)
			expect.truthy(
				has(
					PoseGuard.armBackwards(
						rigOf({ LeftShoulder = { yaw = 170 }, LeftElbow = { pitch = 80 } })
					),
					"Left"
				)
			)
		end
	)

	test("T-214 boxDistance: outside / on / inside a box", function()
		local box = { cf = CFrame.new(0, 1, 0), size = Vector3.new(2, 2, 2) }
		expect.near(PoseGuard.boxDistance(box, Vector3.new(0, 1, 0)), -1, 1e-6)
		expect.near(PoseGuard.boxDistance(box, Vector3.new(0.5, 1, 0)), -0.5, 1e-6)
		expect.near(PoseGuard.boxDistance(box, Vector3.new(1, 1, 0)), 0, 1e-6)
		expect.near(PoseGuard.boxDistance(box, Vector3.new(4, 1, 0)), 3, 1e-6)
		expect.near(PoseGuard.boxDistance(box, Vector3.new(4, 6, 0)), 5, 1e-6)
	end)

	test("T-214 step maths: jointStep, maxStep, addedPop", function()
		expect.near(PoseGuard.jointStep("RightShoulder", { pitch = 10 }, { pitch = 23 }), 13, 1e-4)
		expect.near(PoseGuard.jointStep("Waist", { yaw = 179 }, { yaw = -179 }), 2, 1e-4)
		expect.near(PoseGuard.jointStep("LeftKnee", nil, { pitch = -12 }), 12, 1e-4)
		local s, j = PoseGuard.maxStep(
			{ RightElbow = { pitch = 10 }, LeftHip = { pitch = 5 } },
			{ RightElbow = { pitch = 15 }, LeftHip = { pitch = 25 } }
		)
		expect.near(s, 20, 1e-4)
		expect.equal(j, "LeftHip")
		expect.truthy(PoseGuard.addedPop(13, 0), "a new 13° step")
		expect.truthy(not PoseGuard.addedPop(12, 0), "12° is allowed")
		expect.truthy(not PoseGuard.addedPop(20.46, 19.38), "an authored fast frame, 1° faster")
		expect.truthy(PoseGuard.addedPop(30, 20), "half as fast again")
	end)

	test(
		"T-214 every pose, one-shot, dive and §9 flight frame the game draws passes the guards (60 fps)",
		function()
			local frames, worstArm, worstLeg = 0, 0, 0
			for _, seg in PoseGuardFrames.all(60) do
				for _, f in seg.frames do
					frames += 1
					local rig = RigFK.fk(f.pose, nil, nil, f.kickHip, nil, true)
					local lines = PoseGuard.check(rig :: any)
					expect.equal(table.concat(lines, "; "), "", `{seg.name} t={f.t}`)
					worstArm = math.max(worstArm, (PoseGuard.penetration(rig :: any, "arm")))
					worstLeg = math.max(worstLeg, (PoseGuard.penetration(rig :: any, "leg")))
				end
			end
			print(
				string.format(
					"[PoseGuard] %d frames, worst arm %.3f / leg %.3f studs inside the body",
					frames,
					worstArm,
					worstLeg
				)
			)
			expect.truthy(frames > 800, "the frame set is the whole game's")
		end
	)

	test(
		"T-214 the receive layer (body + lean + platform IK) gets no new guard failure from the style range",
		function()
			-- tests/ReceiveCoverage.measure drives the layer as BodyAnimator does (frame -> body -> lean -> solvePlatform) on a
			-- path through root + (side, y, 1.4 ahead) 1 s after launch (ReceiveContact.spec row 27's path); the pose is read at
			-- the touch time. 9 sides x 8 heights at 30 / 60 / 144 fps, under the style clamp and under the clinical one: the
			-- same guard lines on every ball. ArmReach's solver keeps the clinical bounds (with the style bounds 49 of 72 balls
			-- fail at 60 fps, arms through the chest and backwards); the layer's own failures (forearms / upper arms into the
			-- chest or head on 28 of 72 at 60 fps, before T-214 too) are printed for T-208 part C, which rebuilds the solve.
			local G = Config.Ball.Gravity
			local root = CFrame.lookAt(Vector3.new(-20, 3, 0), Vector3.new(-10, 3, 0))
			local T0 = 1000
			local function grid(fps: number): { string }
				local out = {}
				for _, side in { -3, -2.5, -2, -1, 0, 1, 2, 2.5, 3 } do
					for _, y in { -2, -1, -0.5, 0, 0.5, 1, 2, 3 } do
						local p0 = root * Vector3.new(side / 2, 5, -18)
						local target = root * Vector3.new(side, y, -1.4)
						local traj =
							Trajectory.new(p0, (target - p0) + Vector3.new(0, G / 2, 0), T0, nil, G, 0)
						local m = ReceiveCoverage.measure(traj, root, T0 + 1, fps)
						local rig = RigFK.fk(m.posed, nil, nil, nil, nil, true)
						table.insert(out, table.concat(PoseGuard.check(rig :: any), "; "))
					end
				end
				return out
			end
			for _, fps in { 30, 60, 144 } do
				local style = grid(fps)
				PoseMath.Limits = PoseMath.ClinicalLimits
				local ok, clinical = pcall(grid, fps)
				PoseMath.Limits = PoseMath.StyleLimits
				assert(ok, clinical)
				local failing = 0
				for i, lines in style do
					expect.equal(lines, (clinical :: { string })[i], `ball {i} @ {fps}`)
					if lines ~= "" then
						failing += 1
					end
				end
				print(
					`[PoseGuard] receive layer @ {fps}: {failing} of {#style} balls fail a guard, as before T-214 (T-208 part C)`
				)
			end
		end,
		{ slow = true }
	)

	-- A-241 / A-243: the spike's wind-up + tuck exception (PoseGuard.FAST_SEGMENTS). The drawn-spike rate row that uses it
	-- is in tests/SpikeFit.spec (the fitted, paced, fast-arm timeline BodyAnimator draws).
	test("A-243: fastAllowed names only the spike's two segments", function()
		local keys = {
			{ t = 0, pose = "@from" },
			{ t = 0.1, pose = "SpikeAction" },
			{ t = 0.17, pose = "SpikeScrunch" },
			{ t = 0.37, pose = "SpikeTuckHold" },
			{ t = 0.5, pose = "SpikeFollow" },
			{ t = 0.6, pose = "@hold" },
		}
		expect.truthy(PoseGuard.fastAllowed("Spike", keys, 0.02, 0.05), "the wind-up")
		expect.truthy(
			PoseGuard.fastAllowed("Spike", keys, 0.09, 0.12),
			"wind-up -> tuck across the contact key"
		)
		expect.truthy(PoseGuard.fastAllowed("Spike", keys, 0.15, 0.17), "the tuck's end key")
		expect.truthy(not PoseGuard.fastAllowed("Spike", keys, 0.16, 0.19), "into the tuck hold")
		expect.truthy(not PoseGuard.fastAllowed("Spike", keys, 0.4, 0.45), "the unfold (R-228)")
		expect.truthy(not PoseGuard.fastAllowed("Spike", keys, 0.55, 0.58), "to the hold")
		expect.truthy(not PoseGuard.fastAllowed("Feint", keys, 0.02, 0.05), "no other shot")
		expect.truthy(
			not PoseGuard.fastAllowed("Spike", { keys[1], keys[3] }, 0.02, 0.05),
			"keys renamed: no match"
		)
		local n = 0
		for _ in PoseGuard.FAST_SEGMENTS do
			n += 1
		end
		expect.equal(n, 1, "one shot excused")
		expect.equal(#PoseGuard.FAST_SEGMENTS.Spike, 2, "two segments")
	end)

	test("T-214 the style range adds no pop: style vs clinical timelines at 30 / 60 / 144 fps", function()
		for _, fps in { 30, 60, 144 } do
			local style = PoseGuardFrames.all(fps)
			PoseMath.Limits = PoseMath.ClinicalLimits
			local ok, clinical = pcall(PoseGuardFrames.all, fps)
			PoseMath.Limits = PoseMath.StyleLimits
			assert(ok, clinical)
			local fast = 0
			for i, seg in style do
				local clin = (clinical :: any)[i]
				expect.equal(clin.name, seg.name)
				expect.equal(#clin.frames, #seg.frames, seg.name)
				for k = 2, #seg.frames do
					local s = PoseGuard.maxStep(seg.frames[k - 1].pose, seg.frames[k].pose)
					local c = PoseGuard.maxStep(clin.frames[k - 1].pose, clin.frames[k].pose)
					expect.truthy(
						not PoseGuard.addedPop(s, c),
						`{fps} fps {seg.name} frame {k}: {s} vs clinical {c}`
					)
					if s > PoseGuard.STEP_MAX then
						fast += 1
					end
				end
			end
			print(
				`[PoseGuard] {fps} fps: no pop added; {fast} authored frames over {PoseGuard.STEP_MAX}° (info, Q-154)`
			)
		end
	end, { slow = true })
end
