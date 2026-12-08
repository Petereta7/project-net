--!strict
-- T-186 part C slice 3 (docs/research/library/ANIM_DEFENSE_ATHLETIC.md §5 sprint, §6 recharge; visual only, client pose):
--   1. Sprint lean keys: Root -4 / Waist -8 / Neck +10 (the lean starts at the Root, rule 5; +20 %, head level).
--   2. The sprint lean's weight is settled (PoseMath.sprintLeanWeight over Anim.BlendIn): a Shift press, a landing at
--      sprint speed and a take-off step the raw weight 0 <-> 1 in one frame; the drawn lean reaches 90 % over >= 4 frames
--      at 60 fps (§5 capture bar), no lean joint moves > 3 deg a frame at 60 fps, the same time to 90 % within one frame
--      at 30 / 60 / 144, and it falls back over the same time (no pop on release / take-off).
--   3. The Recharge breath slows as stamina fills (PoseMath.rechargeBreathRate: Breath.Rate 0.7 Hz empty -> FullRate
--      0.45 full): the line, the clamp, and a 15 s strip from empty stamina at Stamina.RechargePerSecond, the phase
--      advanced (advanceBreathPhase) at 30 / 60 / 144: each breath is no shorter than the one before, the first is
--      near 1 / 0.7 s, the last 1 / 0.45 s, and the phase never jumps.
--   4. The Recharge hold with the §6 values (Neck -16, WaistLift 5.5, Shrug 0.10) passes T-055's palms-on-thighs check
--      (PoseMetrics.rechargeFails, R15 FK on T062 after footPlant) at 25 breath points including the inhale peak, with
--      the face 67 down at the exhale bottom; the contrast: the same breath on the old trunk (Waist -30) fails the trunk
--      window at the peak, which is why the base was refit.
--   5. The RechargeDrop key: 0.06 below Recharge, both ankles where Recharge puts them (legIK) so the soles stay on the
--      floor, the palms still on the front of the thighs (gap >= -0.05, the window's floor; above the knee).
--   6. The RechargeDrop one-shot (Duration 0.2, in TuneList) from Idle / Ready / Stance / Recharge at 30 / 60 / 144:
--      every joint <= 720 deg/s (12 deg a 60 fps frame, T-214), the Root's low point 0.06 below the hold at the 0.13
--      key (from Idle and Recharge, which stand higher), it ends on the hold, and no sole below -0.05 through the shot
--      (or below the plain hold blend it replaces, from Stance: that blend already dips to -0.121, pre-existing).
-- Mutations (each seen failing, then reverted; hand-run 2026-12-07): see the STATUS-B entry for T-186 part C slice 3.

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local RigFK = require("./RigFK")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

type Pose = PoseMath.Pose

local ANIM = Config.Anim
local POSES = ANIM.Poses
local BREATH = ANIM.Breath
local FPS = { 30, 60, 144 }

local function expand(name: string): Pose
	return PoseMath.expand(POSES[name])
end

local function pitchOf(pose: any, joint: string): number
	return ((pose[joint] or {}).pitch or 0) :: number
end

local function jointAngle(name: string, a: Pose, b: Pose): number
	local ca = PoseMath.toCFrame(name, a[name] or {})
	local _, angle = ca:ToObjectSpace(PoseMath.toCFrame(name, b[name] or {})):ToAxisAngle()
	return math.deg(math.abs(angle))
end

-- A one-shot from Config sampled like BodyAnimator.sampleOneShot at full weight (as tests/AttackPass).
local function sampleShot(def: any, from: Pose, hold: Pose, t: number): Pose
	local keys: { PoseMath.Key } = {}
	for i, k in def.Keys do
		keys[i] = {
			t = k.t,
			pose = if k.pose == "@from" then from elseif k.pose == "@hold" then hold else expand(k.pose),
			easing = k.Easing,
		}
	end
	return PoseMath.sampleKeys(keys, t, def.Delays, def.Easing, def.Ends, def.Slerp)
end

local function breathParams(over: { [string]: number }?): PoseMath.BreathParams
	local p: any = {
		WaistLift = BREATH.WaistLift,
		NeckLift = BREATH.NeckLift,
		Shrug = BREATH.Shrug,
		RootBob = BREATH.RootBob,
		ShoulderComp = BREATH.ShoulderComp,
		ElbowComp = BREATH.ElbowComp,
	}
	for k, v in over or {} do
		p[k] = v
	end
	return p
end

-- R15 FK on T062 after footPlant: the metrics, both hands on their thighs, rechargeFails, the lowest sole.
local function measure(pose: Pose): (PoseMetrics.Metrics, any, { string }, number)
	local rig, joints = RigFK.fk(PoseMath.footPlant(pose))
	local m = PoseMetrics.measure(rig)
	local hands = {
		Left = PoseMetrics.handOnThigh(rig, "Left", joints),
		Right = PoseMetrics.handOnThigh(rig, "Right", joints),
	}
	local low = math.huge
	for _, n in { "LeftFoot", "RightFoot" } do
		local part = (rig :: any)[n]
		low = math.min(low, part.cf.Position.Y - part.size.Y / 2)
	end
	return m, hands, PoseMetrics.rechargeFails(m, hands), low
end

-- Row 2: frames from the raw step until the drawn weight is >= 0.9 (rise) or <= 0.1 (fall), and the largest lean joint
-- step a frame (degrees: the weight's change x the key's angle), stepping `stepFn` (PoseMath.sprintLeanWeight by
-- default) at `fps`. `rise`: the speed goes 16 -> sprint speed (grounded), or a landing at sprint speed; else the
-- reverse (release / take-off).
local LEAN_JOINTS = { "Root", "Waist", "Neck" }
local function leanRamp(fps: number, case: string, stepFn: any?): (number, number)
	local step = stepFn or PoseMath.sprintLeanWeight
	local walk, sprint = Config.Movement.WalkSpeed, Config.Movement.SprintSpeed
	local dt = 1 / fps
	local rise = case == "shift" or case == "land"
	local w = if rise then 0 else 1
	local maxAngle = 0
	for _, j in LEAN_JOINTS do
		maxAngle = math.max(maxAngle, math.abs(pitchOf(POSES.Sprint, j)))
	end
	local worstStep = 0
	for f = 1, fps do
		local speed, grounded = sprint, true
		if case == "release" then
			speed = walk
		elseif case == "takeoff" then
			grounded = false
		end
		local nw = step(w, speed, grounded, walk, sprint, dt, ANIM.BlendIn)
		worstStep = math.max(worstStep, math.abs(nw - w) * maxAngle)
		w = nw
		if (rise and w >= 0.9) or (not rise and w <= 0.1) then
			return f, worstStep
		end
	end
	return math.huge, worstStep
end

-- Row 3: a Recharge strip from empty stamina: stamina fills at Stamina.RechargePerSecond (to Max, then holds), the
-- phase advances at rechargeBreathRate(fraction) each frame. Returns each breath's length (s, between phase wraps)
-- and the largest phase step in one frame vs rate x dt.
local function breathStrip(fps: number, seconds: number, rateFn: any?): ({ number }, number)
	local rate = rateFn or PoseMath.rechargeBreathRate
	local max, per = Config.Stamina.Max, Config.Stamina.RechargePerSecond
	local dt = 1 / fps
	local stamina, phase, lastWrap = 0, 0, 0
	local lengths = {}
	local worstJump = 0
	for f = 1, math.floor(seconds * fps) do
		local r = rate(stamina / max, BREATH.Rate, BREATH.FullRate)
		local nextPhase = PoseMath.advanceBreathPhase(phase, r, dt)
		local moved = (nextPhase - phase) % 1
		worstJump = math.max(worstJump, moved - r * dt)
		if nextPhase < phase then
			local t = f * dt
			table.insert(lengths, t - lastWrap)
			lastWrap = t
		end
		phase = nextPhase
		stamina = math.min(max, stamina + per * dt)
	end
	return lengths, worstJump
end

return function(test)
	test(
		"T-186 §5 row 1: the sprint lean starts at the Root, +20 %, head level (Root -4 / Waist -8 / Neck +10)",
		function()
			expect.equal(pitchOf(POSES.Sprint, "Root"), -4, "Root pitch")
			expect.equal(pitchOf(POSES.Sprint, "Waist"), -8, "Waist pitch")
			expect.equal(pitchOf(POSES.Sprint, "Neck"), 10, "Neck pitch")
			-- trunk lean (Root + Waist) 12, +20 % over the old 10; the head turns back the whole trunk lean minus 2 (level)
			expect.near(
				-(pitchOf(POSES.Sprint, "Root") + pitchOf(POSES.Sprint, "Waist")),
				12,
				1e-9,
				"trunk lean"
			)
		end
	)

	test(
		"T-186 §5 row 2: the settled sprint weight: Shift / landing / release / take-off reach 90 % over >= 4 frames at 60 fps, <= 3 deg a frame, the same time at 30 / 60 / 144",
		function()
			for _, case in { "shift", "land", "release", "takeoff" } do
				local times = {}
				for _, fps in FPS do
					local frames, worst = leanRamp(fps, case)
					expect.truthy(frames < math.huge, `{case} @ {fps}: settles within 1 s`)
					if fps == 60 then
						expect.truthy(frames >= 4, `{case} @ 60: 90 % over {frames} frames (>= 4)`)
						expect.truthy(
							worst <= 3 + 1e-9,
							`{case} @ 60: {string.format("%.2f", worst)} deg a frame (<= 3)`
						)
					end
					times[fps] = frames / fps
				end
				for _, fps in FPS do
					expect.truthy(
						math.abs(times[fps] - times[60]) <= 1 / 30 + 1e-9,
						`{case}: {fps} fps {string.format("%.3f", times[fps])} s vs 60 fps {string.format(
							"%.3f",
							times[60]
						)} s`
					)
				end
			end
			-- the raw weight (what BodyAnimator reads today) pops in one frame: the contrast the settle removes
			local raw = function(_prev, speed, grounded, walk, sprint)
				return if grounded then PoseMath.sprintWeight(speed, walk, sprint) else 0
			end
			expect.equal((leanRamp(60, "shift", raw)), 1, "raw weight: one frame (the pop)")
			-- the weight never leaves 0..1, and walking speed asks for no lean
			expect.equal(
				PoseMath.sprintLeanWeight(0, Config.Movement.WalkSpeed, true, 16, 24.4, 1 / 60, 0.12),
				0
			)
			expect.near(
				PoseMath.sprintLeanWeight(0.95, 30, true, 16, 24.4, 1, 0.12),
				1,
				1e-12,
				"clamped at 1"
			)
		end
	)

	test(
		"T-186 §6 row 3: the Recharge breath slows 0.7 -> 0.45 Hz as stamina fills; a 15 s strip at 30 / 60 / 144",
		function()
			expect.near(BREATH.Rate, 0.7, 1e-12, "Breath.Rate (empty)")
			expect.near(BREATH.FullRate, 0.45, 1e-12, "Breath.FullRate (full)")
			expect.truthy(TuneList.defaultOf("Anim.Breath.FullRate") ~= nil, "FullRate in TuneList")
			expect.near(PoseMath.rechargeBreathRate(0, 0.7, 0.45), 0.7, 1e-12, "empty")
			expect.near(PoseMath.rechargeBreathRate(1, 0.7, 0.45), 0.45, 1e-12, "full")
			expect.near(PoseMath.rechargeBreathRate(0.5, 0.7, 0.45), 0.575, 1e-12, "half")
			expect.near(PoseMath.rechargeBreathRate(-1, 0.7, 0.45), 0.7, 1e-12, "clamped below")
			expect.near(PoseMath.rechargeBreathRate(2, 0.7, 0.45), 0.45, 1e-12, "clamped above")
			for _, fps in FPS do
				local lengths, jump = breathStrip(fps, 15)
				expect.truthy(#lengths >= 5, `{fps}: {#lengths} breaths in 15 s`)
				for i = 2, #lengths do
					expect.truthy(
						lengths[i] >= lengths[i - 1] - 1.5 / fps,
						`{fps}: breath {i} {string.format("%.3f", lengths[i])} s >= breath {i - 1} {string.format(
							"%.3f",
							lengths[i - 1]
						)} s`
					)
				end
				-- T-253 part C: V refills 0 -> 100 in 1.667 s now (60 /s, was 34.5: 2.9 s), so the first breath spans
				-- nearly the whole fill (~1.77 s); the tell is "clearly shorter than a full-stamina breath" (was < 1 / 0.6)
				expect.truthy(
					lengths[1] < 1 / BREATH.FullRate - 0.25,
					`{fps}: first breath {string.format("%.3f", lengths[1])} s (fast)`
				)
				expect.near(lengths[#lengths], 1 / 0.45, 1.5 / fps, `{fps}: last breath at FullRate`)
				expect.truthy(jump <= 1e-9, `{fps}: the phase never jumps ({jump})`)
			end
			-- a fixed rate (the hold today) shows nothing: every breath the same length
			local fixed = function(_f, rate)
				return rate
			end
			local lengths = breathStrip(60, 15, fixed)
			expect.near(lengths[#lengths], lengths[1], 1.5 / 60, "fixed rate: no tell")
		end
	)

	test(
		"T-186 §6 row 4: the Recharge hold (Neck -16, WaistLift 5.5, Shrug 0.10) keeps the palms on the thighs at 25 breath points; the old trunk fails the peak",
		function()
			expect.equal(pitchOf(POSES.Recharge, "Neck"), -16, "Neck -16")
			expect.near(BREATH.WaistLift, 5.5, 1e-12, "WaistLift 5.5")
			expect.near(BREATH.Shrug, 0.1, 1e-12, "Shrug 0.10")
			local base = expand("Recharge")
			local m0 = measure(base)
			expect.near(-(m0.headPitch :: number), 67, 0.5, "face down at the exhale bottom")
			for i = 0, 24 do
				local b = i / 24
				local m, hands, fails = measure(PoseMath.breathPose(base, b, breathParams()))
				expect.equal(
					table.concat(fails, ","),
					"",
					string.format(
						"b %.2f: trunk %.1f face %.1f L above %.3f gap %.3f",
						b,
						m.trunk :: number,
						-(m.headPitch :: number),
						hands.Left and hands.Left.above or -1,
						hands.Left and hands.Left.gap or -1
					)
				)
			end
			-- the contrast: the old trunk (Waist -30) under the new breath reads 44.5 at the peak (< 45)
			local old = table.clone(POSES.Recharge)
			old.Waist = { pitch = -30 }
			local _, _, oldFails = measure(PoseMath.breathPose(PoseMath.expand(old), 1, breathParams()))
			expect.truthy(
				table.find(oldFails, "trunk") ~= nil,
				"old trunk + WaistLift 5.5 fails the trunk window"
			)
		end
	)

	test(
		"T-186 §6 row 5: the RechargeDrop key: 0.06 below Recharge, the ankles where Recharge puts them, palms on the thighs",
		function()
			local rec, drop = expand("Recharge"), expand("RechargeDrop")
			local ry = ((rec.Root :: any).offset :: Vector3).Y
			local dy = ((drop.Root :: any).offset :: Vector3).Y
			expect.near(dy - ry, -0.06, 1e-6, "0.06 below the hold")
			local leg = RigFK.leg()
			local rot = PoseMath.toCFrame("Root", rec.Root :: any).Rotation
			for _, side in { "Left", "Right" } do
				local a = PoseMath.legVector(
					side,
					rot,
					(rec :: any)[side .. "Hip"],
					(rec :: any)[side .. "Knee"],
					leg.thigh,
					leg.shin
				)
				local b = PoseMath.legVector(
					side,
					rot,
					(drop :: any)[side .. "Hip"],
					(drop :: any)[side .. "Knee"],
					leg.thigh,
					leg.shin
				)
				-- the hip is 0.06 lower, so the ankle sits 0.06 higher relative to it
				local miss = (b - (a + Vector3.new(0, 0.06, 0))).Magnitude
				expect.truthy(
					miss <= 0.01,
					`{side} ankle off its Recharge point by {string.format("%.4f", miss)}`
				)
			end
			local _, recHands, _, recLow = measure(rec)
			local _, hands, _, low = measure(drop)
			expect.near(low, recLow, 0.01, "soles at the hold's height")
			for _, side in { "Left", "Right" } do
				local h = hands[side]
				expect.truthy(h and h.front, `{side} palm on the front of the thigh`)
				expect.truthy(
					h.gap >= -0.05 and h.gap <= 0.1,
					`{side} gap {string.format("%.3f", h.gap)} in [-0.05, 0.1]`
				)
				expect.truthy(h.above >= 0.05, `{side} above the knee {string.format("%.3f", h.above)}`)
			end
			expect.truthy(recHands.Left ~= nil, "Recharge palms measured")
		end
	)

	test(
		"T-186 §6 row 6: the RechargeDrop shot from Idle / Ready / Stance / Recharge: <= 720 deg/s at 30 / 60 / 144, the 0.06 overshoot at the drop key (0.13), ends on the hold, soles >= -0.05 or the replaced blend",
		function()
			local def = ANIM.OneShots.RechargeDrop
			expect.near(def.Duration, 0.2, 1e-12, "Duration 0.2")
			expect.truthy(
				TuneList.defaultOf("Anim.OneShots.RechargeDrop.Duration") ~= nil,
				"Duration in TuneList"
			)
			local hold = expand("Recharge")
			local holdY = ((hold.Root :: any).offset :: Vector3).Y
			local names: { string } = {}
			for name in expand("RechargeDrop") do
				table.insert(names, name)
			end
			for _, fromName in { "Idle", "Ready", "Stance", "Recharge" } do
				local from = expand(fromName)
				for _, fps in FPS do
					local prev = sampleShot(def, from, hold, 0)
					local worst, worstName = 0, ""
					for f = 1, math.ceil(def.Duration * fps) do
						local pose = sampleShot(def, from, hold, math.min(f / fps, def.Duration))
						for _, name in names do
							local a = jointAngle(name, prev, pose)
							if a > worst then
								worst, worstName = a, name
							end
						end
						prev = pose
					end
					expect.truthy(
						worst <= 720 / fps + 1e-6,
						`{fromName} @ {fps}: {worstName} {string.format("%.2f", worst)} deg a frame (<= {string.format(
							"%.2f",
							720 / fps
						)})`
					)
				end
				-- 240 Hz plus the drop key's own time (both segments are Linear: the low point is a corner): the low
				-- point and the soles
				local lowY, lowT, worstSole, blendSole = math.huge, 0, math.huge, math.huge
				local n = math.floor(def.Duration * 240)
				for i = 0, n + 1 do
					local t = if i > n then def.Keys[2].t else i / 240
					local pose = sampleShot(def, from, hold, t)
					local y = ((pose.Root or {}).offset or Vector3.zero).Y
					if y < lowY then
						lowY, lowT = y, t
					end
					local _, _, _, sole = measure(pose)
					worstSole = math.min(worstSole, sole)
					-- the plain hold blend this shot replaces (@from -> Recharge over the same time)
					local _, _, _, bs = measure(
						PoseMath.sampleKeys(
							{ { t = 0, pose = from }, { t = 1, pose = hold } },
							t / def.Duration
						)
					)
					blendSole = math.min(blendSole, bs)
				end
				-- never lower than the blend it replaces; >= -0.05 wherever that blend was (Stance's Root -0.4 dips the
				-- plain blend's angle interpolation to -0.121 already: pre-existing, STATUS-B note for part A)
				expect.truthy(
					worstSole >= math.min(blendSole, -0.05) - 0.005,
					`{fromName}: lowest sole {string.format("%.3f", worstSole)} (blend {string.format(
						"%.3f",
						blendSole
					)}, bar -0.05)`
				)
				if fromName == "Idle" or fromName == "Recharge" then
					expect.near(lowY, holdY - 0.06, 1e-5, `{fromName}: low point 0.06 below the hold`)
					expect.near(lowT, def.Keys[2].t, 1e-9, `{fromName}: at the drop key`)
				end
				local last = sampleShot(def, from, hold, def.Duration)
				for _, name in names do
					expect.truthy(
						jointAngle(name, last, hold) < 1e-3,
						`{fromName}: ends on the hold ({name})`
					)
				end
			end
		end
	)
end
