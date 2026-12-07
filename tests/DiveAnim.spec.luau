--!strict
-- T-066 (+ R-024 fix 2) / T-106: the dive one-shot sampled as BodyAnimator plays it (tests/DiveSample:
-- PoseMath.sampleSpline through the §10.7c pancake keys with Anim.DiveLags, R15 FK at 60 fps, both reach sides): the
-- spline itself, no stagnant upper-body joint, smoothness, the §10.7c key angles on world segments (tests/DiveAngles),
-- the reach / kick side, floor contact order, chin up, arched back, and the floor limits.
-- Values: lune run tools/dive_fit (timeline) and lune run tools/dive_pancake_fit check (key angles).

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local DiveAngles = require("./DiveAngles")
local DiveSample = require("./DiveSample")
local RigFK = require("./RigFK")
local expect = require("./expect")

local PHASES = Config.Anim.DivePhases

local function reports(): { [boolean]: DiveSample.Report }
	return {
		[false] = DiveSample.report(DiveSample.timeline(false)),
		[true] = DiveSample.report(DiveSample.timeline(true)),
	}
end

-- T-214: run `f` with the clinical §8 table as the clamp (the old exceptions' regression rows), then restore the style range
local function clinical(f: () -> ())
	PoseMath.Limits = PoseMath.ClinicalLimits
	local ok, err = pcall(f)
	PoseMath.Limits = PoseMath.StyleLimits
	assert(ok, err)
end

return function(test)
	test("T-066 sampleSpline: passes through every key, C1 at the keys, holds the ends", function()
		local keys: { PoseMath.Key } = {
			{ t = 0, pose = { Waist = { pitch = 0 } } },
			{ t = 0.1, pose = { Waist = { pitch = 30, roll = 4 } } },
			{ t = 0.25, pose = { Waist = { pitch = 10 } } },
			{ t = 0.4, pose = { Waist = { pitch = -5 } } },
		}
		for _, k in keys do
			local p = PoseMath.sampleSpline(keys, k.t).Waist :: any
			expect.near(p.pitch, (k.pose.Waist :: any).pitch, 1e-9, `on the key at {k.t}`)
		end
		-- a missing axis counts as 0 at that key
		expect.near((PoseMath.sampleSpline(keys, 0.25).Waist :: any).roll, 0, 1e-9)
		-- C1: the slope just before and just after an interior key match (the eased segments stop there)
		local function pitch(t: number): number
			return (PoseMath.sampleSpline(keys, t).Waist :: any).pitch
		end
		local h = 1e-6
		for _, kt in { 0.1, 0.25 } do
			local before = (pitch(kt) - pitch(kt - h)) / h
			local after = (pitch(kt + h) - pitch(kt)) / h
			expect.near(before, after, 0.1, `C1 at {kt}`)
			expect.truthy(math.abs(before) > 1, `moving through {kt}`)
		end
		expect.near(pitch(-1), 0, 1e-9)
		expect.near(pitch(9), -5, 1e-9)
	end)

	test(
		"T-066 splineTime: lag 0 is the shot clock; a lag keeps both ends, runs behind in the middle, never backwards",
		function()
			local keys: { PoseMath.Key } = {}
			for i, t in { 0, 0.1, 0.25, 0.5, 0.62 } do
				keys[i] = { t = t, pose = {} }
			end
			expect.near(PoseMath.splineTime(keys, 0.3, 0), 0.3, 1e-12)
			expect.near(PoseMath.splineTime(keys, 0, 0.02), 0, 1e-12)
			expect.near(PoseMath.splineTime(keys, 0.62, 0.02), 0.62, 1e-12)
			expect.near(PoseMath.splineTime(keys, 0.3, 0.02), 0.28, 1e-9)
			-- capped at a third of the first segment
			expect.near(PoseMath.splineTime(keys, 0.3, 1), 0.3 - 0.1 / 3, 1e-9)
			local last = -1
			for i = 0, 620 do
				local tj = PoseMath.splineTime(keys, i / 1000, 1)
				expect.truthy(tj >= last - 1e-12, `monotonic at {i / 1000}`)
				last = tj
			end
		end
	)

	test(
		"T-066 no stagnant upper-body joint and no velocity jump > 600 deg/s between frames (both sides)",
		function()
			for mirror, rep in reports() do
				for _, name in DiveSample.UPPER do
					-- a joint may pass through 0 deg/s for one frame where it turns around; never two frames in a row
					expect.truthy(
						(rep.stillRun[name] or 0) <= 1,
						`{name} still for {rep.stillRun[name]} frames at {rep.stillRunAt[name]} (mirror {mirror})`
					)
					expect.truthy(
						(rep.maxJump[name] or 0) <= 600,
						`{name} frame jump {rep.maxJump[name]} at {rep.maxJumpAt[name]} (mirror {mirror})`
					)
				end
			end
		end
	)

	test("T-066 Root, Waist and Neck change between every pair of consecutive dive keys", function()
		local keys = PoseMath.diveKeys(DiveSample.TOTAL, PHASES)
		local function pose(name: string): PoseMath.Pose
			return PoseMath.expand(Config.Anim.Poses[if name == "@from" then "Ready" else name])
		end
		for i = 2, #keys do
			local a, b = pose(keys[i - 1].pose), pose(keys[i].pose)
			for _, joint in { "Root", "Waist", "Neck", "RightShoulder", "RightElbow", "RightWrist" } do
				local x, y = a[joint] or {}, b[joint] or {}
				local same = (x.pitch or 0) == (y.pitch or 0)
					and (x.roll or 0) == (y.roll or 0)
					and (x.yaw or 0) == (y.yaw or 0)
				expect.truthy(not same, `{joint} frozen between {keys[i - 1].pose} and {keys[i].pose}`)
			end
		end
	end)

	-- The angles of the dive as played (the spline with its lags) at a key's time, measured on the reach side.
	local function keyAngles(
		mirror: boolean,
		pose: string,
		overrides: { [string]: PoseMath.Pose }?
	): DiveAngles.Angles
		for name, p in overrides or {} do
			DiveSample.overrides[name] = p
		end
		local tl = DiveSample.timeline(mirror)
		for name in overrides or {} do
			DiveSample.overrides[name] = nil
		end
		local at = 0
		for _, k in PoseMath.diveKeys(DiveSample.TOTAL, PHASES) do
			if k.pose == pose then
				at = k.t
			end
		end
		local pose, kickHip = DiveSample.pose(tl, at)
		local _, joints = RigFK.fk(pose, nil, DiveSample.RIG, kickHip)
		return DiveAngles.measure(joints, mirror)
	end

	local function missesAt(
		mirror: boolean,
		pose: string,
		overrides: { [string]: PoseMath.Pose }?
	): { string }
		return DiveAngles.misses(keyAngles(mirror, pose, overrides), DiveAngles.TARGETS[pose])
	end

	test(
		"T-106 §10.7c: every key's world-segment angles within ±12 of the table, both reach sides",
		function()
			for _, mirror in { false, true } do
				for _, pose in DiveAngles.KEYS do
					local m = missesAt(mirror, pose)
					expect.equal(#m, 0, `{pose} (mirror {mirror}): {table.concat(m, ", ")}`)
				end
			end
		end
	)

	test(
		"T-106 mutation: the old two-hand platform at Contact and a swapped kick leg both fail the angle rows",
		function()
			-- the T-066 platform: both arms forward and adducted, hands together under the ball
			local platform = PoseMath.expand(Config.Anim.Poses.DiveContact)
			platform.RightShoulder, platform.LeftShoulder =
				{ pitch = 150, roll = -32 }, { pitch = 150, roll = -32 }
			platform.RightElbow, platform.LeftElbow = { pitch = 25 }, { pitch = 25 }
			expect.truthy(#missesAt(false, "DiveContact", { DiveContact = platform }) > 0, "platform passes")
			-- the legs swapped at every key: the step leg kicks and the kick leg steps
			local swapped: { [string]: PoseMath.Pose } = {}
			for _, name in DiveAngles.KEYS do
				local p = PoseMath.expand(Config.Anim.Poses[name])
				for _, j in { "Hip", "Knee", "Ankle" } do
					p["Left" .. j], p["Right" .. j] = p["Right" .. j], p["Left" .. j]
				end
				swapped[name] = p
			end
			local failed = 0
			for _, name in DiveAngles.KEYS do
				if #missesAt(false, name, swapped) > 0 then
					failed += 1
				end
			end
			expect.truthy(failed >= 5, `swapped kick leg fails only {failed} of {#DiveAngles.KEYS} keys`)
		end
	)

	test(
		"T-106 sides: the reach arm and the kick leg are the ball's side, the step leg the other (both ways)",
		function()
			-- the ball on the right of the dive line (or straight ahead) -> the sheet as written; on the left -> mirrored
			expect.equal(PoseMath.diveReachLeft(Vector3.new(2, 0, -4)), false)
			expect.equal(PoseMath.diveReachLeft(Vector3.new(0, 0, -4)), false)
			expect.equal(PoseMath.diveReachLeft(Vector3.new(-2, 0, -4)), true)
			for _, mirror in { false, true } do
				local reach = if mirror then "Left" else "Right"
				local other = if mirror then "Right" else "Left"
				local tl = DiveSample.timeline(mirror)
				-- at Contact the reach arm is far more overhead than the support arm; at the kick peak the kick thigh is
				-- behind the body and the step thigh isn't
				local contact, contactKick = DiveSample.pose(tl, PHASES.Contact)
				local _, j = RigFK.fk(contact, nil, DiveSample.RIG, contactKick)
				local onReach = DiveAngles.measure(j, mirror)
				local onOther = DiveAngles.measure(j, not mirror)
				expect.truthy(
					onReach.reachShoulder > onOther.reachShoulder + 60,
					`{reach} arm reaches ({onReach.reachShoulder} vs {other} {onOther.reachShoulder})`
				)
				local kickPeak, peakKick = DiveSample.pose(tl, PHASES.KickPeak)
				local _, k = RigFK.fk(kickPeak, nil, DiveSample.RIG, peakKick)
				local peak = DiveAngles.measure(k, mirror)
				expect.truthy(peak.kickHip < -40, `{reach} leg kicks ({peak.kickHip})`)
				expect.truthy(peak.stepHip > -15, `{other} leg steps ({peak.stepHip})`)
			end
		end
	)

	-- T-106: the pancake keeps the kick leg up and the step knee bent, so the wave ends at the stomach (LowerTorso).
	test("T-066 / T-106 floor: hands / forearms first, then chest, then stomach", function()
		for mirror, rep in reports() do
			local ft = rep.firstTouch
			local order = { "hands", "chest", "stomach" }
			for i, part in order do
				expect.truthy(ft[part] ~= nil, `{part} touches the floor (mirror {mirror})`)
				if i > 1 then
					expect.truthy(
						ft[part] > ft[order[i - 1]],
						`{order[i - 1]} {ft[order[i - 1]]} before {part} {ft[part]}`
					)
				end
			end
		end
	end)

	test(
		"R-021 / T-106: nothing below -0.05 the whole dive; the reach hand within 0.15 of the floor from Contact on",
		function()
			for mirror, rep in reports() do
				-- T-212 part C: before the Lunge key the body is still lifting out of the hold it started from, so the
				-- bar there is that hold's own lowest point when it is below -0.05 (the lower Ready's forward shin puts the
				-- 1-stud-deep T062 shin box's back corner at -0.125, as Stance's at -0.13 and SetReady's at -0.18), with
				-- 0.01 of slack: the lift adds no depth. The same for the last segment, the stand-up into the planted Ready
				-- (its own lowest point). Between the two, -0.05 as before.
				local liftBar = math.min(-0.05, rep.fromLow) - 0.01
				expect.truthy(
					rep.minLift >= liftBar,
					`lift-out lowest {rep.minLiftPart} {rep.minLift} at {rep.minLiftAt} < {liftBar} (start hold {rep.fromLow}, mirror {mirror})`
				)
				local settleBar = math.min(-0.05, rep.toLow) - 0.01
				expect.truthy(
					rep.minSettle >= settleBar,
					`stand-up lowest {rep.minSettlePart} {rep.minSettle} at {rep.minSettleAt} < {settleBar} (end hold {rep.toLow}, mirror {mirror})`
				)
				expect.truthy(
					rep.minAfter >= -0.05,
					`lowest {rep.minAfterPart} {rep.minAfter} at {rep.minAfterAt} (mirror {mirror})`
				)
				expect.truthy(
					rep.maxReachHand <= 0.15,
					`reach hand {rep.maxReachHand} above the floor at {rep.maxReachHandAt} (mirror {mirror})`
				)
			end
		end
	)

	test("T-212 part C mutation: a lift-out that sinks below its start hold fails the floor row", function()
		-- the Lunge key 0.3 lower drags the first frames down past the start hold's own -0.125
		local lunge = PoseMath.expand(Config.Anim.Poses.DiveLunge)
		local sunk = table.clone(lunge)
		sunk.Root = table.clone(lunge.Root or {})
		sunk.Root.offset = ((lunge.Root or {}).offset or Vector3.zero) + Vector3.new(0, -0.3, 0)
		DiveSample.overrides.DiveLunge = sunk
		local ok, rep = pcall(DiveSample.report, DiveSample.timeline(false))
		DiveSample.overrides.DiveLunge = nil
		assert(ok, rep)
		local liftBar = math.min(-0.05, rep.fromLow) - 0.01
		expect.truthy(rep.minLift < liftBar, `sunk lift-out {rep.minLift} vs bar {liftBar}`)
		-- and the start hold's own depth is the one the row allows (the lower Ready, not a deeper start)
		expect.truthy(rep.fromLow > -0.15, `start hold {rep.fromLow}`)
	end)

	test(
		"T-066 back arched in the slide (Waist + = extension), chin up from the lunge to the recovery",
		function()
			for mirror, rep in reports() do
				expect.truthy(rep.maxWaist >= 15, `slide arch {rep.maxWaist} (mirror {mirror})`)
			end
			local tl = DiveSample.timeline(false)
			local recoverAt = PoseMath.diveRecoverAt(DiveSample.TOTAL, PHASES)
			for i = math.ceil(PHASES.Lunge * 60), math.floor(recoverAt * 60) do
				local neck = ((DiveSample.pose(tl, i / 60).Neck or {}).pitch or 0) :: number
				expect.truthy(neck >= 40, `Neck {neck} at {i / 60}`)
			end
		end
	)

	test(
		"A-068 diveKickHip: the kick leg only, from KickRise to the recovery start; clampJoint extends that hip only",
		function()
			local total = DiveSample.TOTAL
			local recoverAt = PoseMath.diveRecoverAt(total, PHASES)
			local function at(t: number, mirror: boolean): string?
				return PoseMath.diveKickHip(t, total, PHASES, mirror)
			end
			expect.equal(at(0, false), nil)
			expect.equal(at(PHASES.KickRise - 1e-6, false), nil)
			expect.equal(at(PHASES.KickRise, false), "RightHip")
			expect.equal(at(PHASES.KickPeak, false), "RightHip")
			expect.equal(at(PHASES.KickPeak, true), "LeftHip")
			expect.equal(at(recoverAt - 1e-6, true), "LeftHip")
			expect.equal(at(recoverAt, false), nil)
			expect.equal(at(total, false), nil)
			local deep = { pitch = -70 }
			local ext = PoseMath.DIVE_KICK_HIP_EXT_MAX
			-- T-214: the exception folds into the style range (hip floor -60 <= -55); its rows stay as a regression on the
			-- clinical table, where the exception still does the work
			clinical(function()
				expect.equal(PoseMath.clampJoint("RightHip", deep, nil, "RightHip").pitch, ext)
				expect.equal(PoseMath.clampJoint("RightHip", { pitch = -50 }, nil, "RightHip").pitch, -50)
				expect.equal(PoseMath.clampJoint("LeftHip", deep, nil, "RightHip").pitch, -30) -- the step hip keeps §8
				expect.equal(PoseMath.clampJoint("RightHip", deep).pitch, -30) -- no exception without the flag
				expect.equal(PoseMath.clampJoint("RightKnee", { pitch = -170 }, nil, "RightKnee").pitch, -145) -- hips only
				expect.equal(PoseMath.clampJoint("RightHip", { pitch = 150 }, nil, "RightHip").pitch, 130) -- flexion unchanged
				local pose, clamped =
					PoseMath.clampPose({ RightHip = deep, LeftHip = deep }, false, "LeftHip")
				expect.equal((pose.LeftHip :: any).pitch, ext)
				expect.equal((pose.RightHip :: any).pitch, -30)
				expect.equal(table.concat(clamped, ","), "LeftHip,RightHip")
			end)
			-- the style range: both hips reach -60 with or without the exception (the lower floor wins)
			expect.equal(PoseMath.clampJoint("RightHip", deep, nil, "RightHip").pitch, -60)
			expect.equal(PoseMath.clampJoint("RightHip", deep).pitch, -60)
			expect.equal(PoseMath.clampJoint("RightHip", { pitch = ext }).pitch, ext)
		end
	)

	test(
		"A-068 mutation: without the kick-hip exception KickPeak misses its kick hip (both sides)",
		function()
			for _, mirror in { false, true } do
				expect.equal(
					#missesAt(mirror, "DiveKickPeak"),
					0,
					`KickPeak with the exception (mirror {mirror})`
				)
				-- T-214: a regression on the clinical table (the style range holds the kick unaided, below)
				DiveSample.kickException = false
				local ok, m = pcall(function()
					local out
					clinical(function()
						out = missesAt(mirror, "DiveKickPeak")
					end)
					return out
				end)
				local okStyle, mStyle = pcall(missesAt, mirror, "DiveKickPeak")
				DiveSample.kickException = true
				expect.truthy(ok, tostring(m))
				local text = table.concat(m :: { string }, ", ")
				expect.truthy(
					string.find(text, "kickHip", 1, true) ~= nil,
					`no kickHip miss without it: {text}`
				)
				expect.truthy(okStyle, tostring(mStyle))
				expect.equal(#(mStyle :: { string }), 0, `style range, no exception (mirror {mirror})`)
			end
		end
	)

	-- The kick leg's parts vs the trunk and the other leg, every frame from Slide to the recovery start. Jointed pairs
	-- (kick thigh vs either torso part, the two thighs) overlap at the hip in every pose (the R15 boxes reach past the
	-- joint: standing 0.57 / 0.21 / 0.10, PoseMetrics.legOverlap), so they count from the standing overlap.
	local MESH_DEPTH = 0.05
	local function kickMeshWorst(mirror: boolean, overrides: { [string]: PoseMath.Pose }?): (number, string)
		for name, p in overrides or {} do
			DiveSample.overrides[name] = p
		end
		local tl = DiveSample.timeline(mirror)
		for name in overrides or {} do
			DiveSample.overrides[name] = nil
		end
		local K = if mirror then "Left" else "Right"
		local O = if mirror then "Right" else "Left"
		local others = { "UpperTorso", "LowerTorso", O .. "UpperLeg", O .. "LowerLeg", O .. "Foot" }
		local standing = DiveSample.fk(PoseMath.footPlant(PoseMath.expand(Config.Anim.Poses.Ready)))
		local worst, what = -math.huge, ""
		local from, to = PHASES.Slide, PoseMath.diveRecoverAt(tl.finish, PHASES)
		for i = math.ceil(from * 60), math.floor(to * 60) do
			local t = i / 60
			local rig = DiveSample.fk(DiveSample.pose(tl, t))
			for _, a in { "UpperLeg", "LowerLeg", "Foot" } do
				for _, b in others do
					local jointed = a == "UpperLeg"
						and (b == "UpperTorso" or b == "LowerTorso" or b == O .. "UpperLeg")
					local base = if jointed
						then math.max(PoseMetrics.boxOverlap(standing[K .. a], standing[b]), 0)
						else 0
					local d = PoseMetrics.boxOverlap(rig[K .. a], rig[b]) - base
					if d > worst then
						worst, what = d, string.format("%s%s / %s at %.3f", K, a, b, t)
					end
				end
			end
		end
		return worst, what
	end

	test(
		"A-068 mesh: the high kick leg never goes into the torso or the other leg, Slide to the recovery start",
		function()
			for _, mirror in { false, true } do
				local worst, what = kickMeshWorst(mirror)
				expect.truthy(
					worst <= MESH_DEPTH,
					`{string.format("%.3f", worst)} deep: {what} (mirror {mirror})`
				)
			end
			-- mutation: a scorpion with the knee folded (heel to the back) must fail the row
			local folded = PoseMath.expand(Config.Anim.Poses.DiveKickPeak)
			folded.RightKnee = { pitch = -140 }
			local worst, what = kickMeshWorst(false, { DiveKickPeak = folded })
			expect.truthy(worst > MESH_DEPTH, `folded kick passes ({string.format("%.3f", worst)}: {what})`)
		end
	)

	test(
		"A-068 no pop at the window edges: outside KickRise .. recovery start the kick hip never needs the exception",
		function()
			-- if the spline's kick hip were past §8's -30 on a frame outside the window, the plain clamp would cut it there
			-- and the leg would snap on the frame the window opens or closes
			-- T-214: the clinical floor (-30), where the exception matters; the style floor (-60) holds the whole kick
			local hipMin = (PoseMath.ClinicalLimits.RightHip.pitch :: any).min
			for _, mirror in { false, true } do
				local tl = DiveSample.timeline(mirror)
				local hip = if mirror then "LeftHip" else "RightHip"
				local inside = 0
				for i = 0, math.floor(tl.finish * 60) do
					local t = i / 60
					local raw = ((PoseMath.sampleSpline(tl.keys, t, tl.lags)[hip] or {}) :: any).pitch or 0
					if PoseMath.diveKickHip(t, tl.finish, PHASES, mirror) == nil then
						expect.truthy(
							raw >= hipMin,
							`{hip} {string.format("%.1f", raw)} outside the window at {t} (mirror {mirror})`
						)
					elseif raw < hipMin then
						inside += 1
					end
				end
				expect.truthy(inside > 0, `the exception is never used (mirror {mirror})`)
			end
		end
	)
end
