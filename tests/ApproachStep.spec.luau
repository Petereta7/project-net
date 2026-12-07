--!strict
-- T-211 part A slice 1 (docs/research/library/technique-audit/attack_serve.md S1 a / b / c): the approach charge is a
-- timed step-close and the jump charge's feet no longer skate in a frozen dip. FK on the T062 rig (tests/RigFK, root at
-- the origin facing -Z, feet on Y 0), the JumpCharge target as BodyAnimator.holdTarget builds it (Dip x depth + Approach
-- + Lift x PoseMath.approachStepWeight, the §10.4 heel plant for HeelPlantTime, then footPlant). Client pose only: the
-- charge time, jump, root speed and ball are unchanged (default_hash unchanged). Rows:
--   1. S1 c, the approach flag reads the velocity along the facing: forward >= ApproachSpeed is an approach; backward,
--      sideways and a 45 deg diagonal under 12 along the facing are not; mutant: the speed-only flag fails;
--   2. S1 b, the step-close timeline at 30 / 60 / 144: the left foot is in the air at the charge start (the run's swing
--      leg), the right sole on the floor every frame, the left sole back in S3's plant band (-0.1 .. 0.08, 0.8 .. 1.2
--      ahead) from PlantTime on; no joint past 720 deg/s (the T-214 guard as a rate, A-229) on any frame of a full
--      charge, the ankles included (the heel plant now eases out over HeelRelease, right foot only); PoseGuard clean
--      every frame; mutants: no lift (foot never in the air), PlantTime 0.05 (knee > 720 deg/s), HeelRelease 0 (the
--      pre-T-211 one-frame ankle snap, 4530 deg/s at 144);
--   3. S1 a, the shuffle runs on a non-approach JumpCharge (PoseMath.shuffleHoldOn) and not on an approach one; a
--      backpedal in the full dip keeps a planted foot on its floor point (<= 0.01) and passes PoseGuard; mutant:
--      the pre-T-211 table (no JumpCharge) never shuffles the charge.

local Config = require("../src/shared/Config") :: any
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local RigBalance = require("./RigBalance")
local RigFK = require("./RigFK")
local expect = require("./expect")

type Pose = PoseMath.Pose

local ANIM = Config.Anim
local POSES = ANIM.Poses
local STEP = ANIM.ApproachStep
local CHARGE_TIME = Config.Jump.ChargeTime
local RATE_MAX = 720
-- BodyAnimator's SHUFFLE_HOLDS after T-211 (and before, for the mutant)
local HOLDS =
	{ Ready = true, BlockReady = true, Stance = true, SetReady = true, ServeHold = true, JumpCharge = true }
local OLD_HOLDS = { Ready = true, BlockReady = true, Stance = true, SetReady = true, ServeHold = true }

local function fmt(x: number): string
	return string.format("%.2f", x)
end

local DIP = PoseMath.expand(POSES.Dip)
local APPROACH = PoseMath.expand(POSES.Approach)
local LIFT = PoseMath.expand(STEP.Lift)

-- The approach JumpCharge target `t` s into the charge, as BodyAnimator draws it (holdTarget + the heel plant / footPlant).
local function chargePose(t: number, plantTime: number, lift: Pose, heelRelease: number): Pose
	local charge = math.clamp(t / CHARGE_TIME, 0, 1)
	local depth = ANIM.DipMinScale + (1 - ANIM.DipMinScale) * charge
	local pose = PoseMath.addRaw(PoseMath.dipPose(DIP, depth), APPROACH)
	local w = PoseMath.approachStepWeight(t, plantTime)
	if w > 0 then
		pose = PoseMath.addRaw(pose, PoseMath.scale(lift, w))
	end
	local stepClose = next(lift) ~= nil
	local release = if stepClose then heelRelease else 0
	if t < ANIM.HeelPlantTime + release then
		return PoseMath.approachHeelPlant(
			pose,
			ANIM.HeelPlantAnkle,
			stepClose,
			PoseMath.heelPlantWeight(t, ANIM.HeelPlantTime, release)
		)
	end
	return PoseMath.footPlant(pose)
end

local function soleOf(rig: any, foot: string): number
	return RigBalance.soleY({ LeftFoot = rig[foot], RightFoot = rig[foot] } :: any)
end

type Run = {
	fails: { string },
	leftStart: number, -- left sole at t 0
	worstRate: number,
	worstJoint: string,
	worstAt: number,
	worstAnkleRate: number, -- the ankles' own worst (the heel plant's release)
	heelSole: number, -- the right sole during the heel plant (pre-existing, reported apart)
}

local function timeline(fps: number, plantTime: number, lift: Pose, heelRelease: number): Run
	local dt = 1 / fps
	local out: Run = {
		fails = {},
		leftStart = 0,
		worstRate = 0,
		worstJoint = "",
		worstAt = 0,
		worstAnkleRate = 0,
		heelSole = math.huge,
	}
	local prev: Pose? = nil
	local frames = math.ceil(CHARGE_TIME * fps)
	for i = 0, frames do
		local t = i * dt
		local raw = chargePose(t, plantTime, lift, heelRelease)
		local pose = PoseMath.clampPose(raw)
		local rig = RigFK.fk(pose, nil, RigBalance.RIG, nil, nil, true)
		local left, right = soleOf(rig, "LeftFoot"), soleOf(rig, "RightFoot")
		if i == 0 then
			out.leftStart = left
		end
		if t < ANIM.HeelPlantTime + heelRelease then
			-- §10.4's heel plant (+25 for HeelPlantTime, pre-existing, then the release): the toes-up foot's heel corner is
			-- below the floor (the root does not rise for it). Printed, not a bar here.
			out.heelSole = math.min(out.heelSole, right)
		elseif right < -0.1 or right > 0.08 then
			table.insert(out.fails, `{fps} fps t {fmt(t)}: right sole {fmt(right)} (-0.1 .. 0.08)`)
		end
		if t >= plantTime - 1e-9 then
			if left < -0.1 or left > 0.08 then
				table.insert(
					out.fails,
					`{fps} fps t {fmt(t)}: left sole {fmt(left)} after the plant (-0.1 .. 0.08)`
				)
			end
			local lead = rig.RightFoot.cf.Position.Z - rig.LeftFoot.cf.Position.Z
			if lead < 0.8 or lead > 1.2 then
				table.insert(out.fails, `{fps} fps t {fmt(t)}: left foot {fmt(lead)} ahead (0.8 .. 1.2)`)
			end
		end
		local g = PoseGuard.check(rig)
		if #g > 0 then
			table.insert(out.fails, `{fps} fps t {fmt(t)}: PoseGuard {table.concat(g, ", ")}`)
		end
		if prev then
			for _, name in PoseMath.Joints do
				if prev[name] ~= nil or pose[name] ~= nil then
					local rate = PoseGuard.jointStep(name, prev[name], pose[name]) / dt
					if name == "LeftAnkle" or name == "RightAnkle" then
						out.worstAnkleRate = math.max(out.worstAnkleRate, rate)
					end
					if rate > out.worstRate then
						out.worstRate, out.worstJoint, out.worstAt = rate, name, t
					end
				end
			end
		end
		prev = pose
	end
	if out.worstRate > RATE_MAX then
		table.insert(
			out.fails,
			`{fps} fps: {out.worstJoint} {fmt(out.worstRate)} deg/s at t {fmt(out.worstAt)} (<= {RATE_MAX})`
		)
	end
	return out
end

return function(test)
	test("T-211 S1 c: the approach flag reads the velocity along the facing", function()
		local look = Vector3.new(0, 0, -1)
		local speed = ANIM.ApproachSpeed
		local diag = Vector3.new(1, 0, -1).Unit
		local rows: { { any } } = {
			{ "forward sprint 24.4", Vector3.new(0, 0, -24.4), true },
			{ "forward walk 16", Vector3.new(0, 0, -16), true },
			{ "forward just under", Vector3.new(0, 0, -(speed - 0.01)), false },
			{ "forward at the bar", Vector3.new(0, 0, -speed), true },
			{ "backward sprint", Vector3.new(0, 0, 24.4), false },
			{ "sideways sprint right", Vector3.new(24.4, 0, 0), false },
			{ "sideways sprint left", Vector3.new(-24.4, 0, 0), false },
			{ "45 deg walk (11.3 along)", diag * 16, false },
			{ "45 deg sprint (17.3 along)", diag * 24.4, true },
			{ "standing", Vector3.zero, false },
			{ "falling only", Vector3.new(0, -30, 0), false },
		}
		local speedOnlyWrong = 0
		for _, r in rows do
			expect.equal(PoseMath.approachFlag(r[2], look, speed), r[3], r[1])
			local flat = Vector3.new(r[2].X, 0, r[2].Z).Magnitude
			if (flat >= speed) ~= r[3] then
				speedOnlyWrong += 1
			end
		end
		-- the facing turns with the root (a tilted look vector reads its flat part)
		expect.equal(PoseMath.approachFlag(Vector3.new(16, 0, 0), Vector3.new(0.9, 0.3, 0).Unit, speed), true)
		expect.equal(
			PoseMath.approachFlag(Vector3.new(16, 0, 0), Vector3.new(0, 1, 0), speed),
			false,
			"straight up"
		)
		-- mutant: the pre-T-211 speed-only flag gets the backward / sideways / 45 deg walk rows wrong
		expect.equal(speedOnlyWrong, 4, "speed-only flag mutant")
	end)

	test("T-211 S1 b: the step-close weight is linear 1 -> 0 over PlantTime, 0 after, off at 0", function()
		local p = STEP.PlantTime
		expect.near(PoseMath.approachStepWeight(0, p), 1, 1e-9)
		expect.near(PoseMath.approachStepWeight(p / 2, p), 0.5, 1e-9)
		expect.near(PoseMath.approachStepWeight(p, p), 0, 1e-9)
		expect.near(PoseMath.approachStepWeight(1, p), 0, 1e-9)
		expect.near(PoseMath.approachStepWeight(-0.01, p), 1, 1e-9)
		expect.near(PoseMath.approachStepWeight(0, 0), 0, 1e-9)
		expect.near(STEP.PlantTime, 0.12, 1e-9, "audit S1 b: the left foot down at t 0.12")
	end)

	test(
		"T-211 S1 b: the step-close timeline at 30 / 60 / 144 (left foot in the air, then S3's plant, <= 720 deg/s)",
		function()
			for _, fps in { 30, 60, 144 } do
				local r = timeline(fps, STEP.PlantTime, LIFT, STEP.HeelRelease)
				expect.equal(#r.fails, 0, table.concat(r.fails, "; "))
				expect.truthy(
					r.leftStart >= 0.4,
					`{fps} fps: left sole {fmt(r.leftStart)} at the charge start (>= 0.4, in the air)`
				)
				print(
					`[T-211 S1 b] {fps} fps: left sole {fmt(r.leftStart)} at t 0 -> planted from {STEP.PlantTime} s; worst {r.worstJoint} {fmt(
						r.worstRate
					)} deg/s at t {fmt(r.worstAt)}; ankles {fmt(r.worstAnkleRate)} deg/s (heel release); right sole {fmt(
						r.heelSole
					)} during the heel plant (pre-existing)`
				)
			end
			-- mutants: no lift (the frozen plant from frame 1) / a too-short plant (the knee past the guard)
			local none = timeline(60, STEP.PlantTime, {}, 0)
			expect.truthy(
				none.leftStart < 0.1,
				`no-lift mutant: left sole {fmt(none.leftStart)} should be on the floor`
			)
			local fast = timeline(60, 0.05, LIFT, STEP.HeelRelease)
			expect.truthy(
				fast.worstRate > RATE_MAX,
				`PlantTime 0.05 mutant: {fmt(fast.worstRate)} deg/s should break 720`
			)
			-- the pre-T-211 heel plant's one-frame release
			local snap = timeline(144, STEP.PlantTime, LIFT, 0)
			expect.truthy(
				snap.worstAnkleRate > RATE_MAX,
				`HeelRelease 0 mutant: ankles {fmt(snap.worstAnkleRate)} deg/s should break 720`
			)
			print(
				`[T-211 S1 b] mutants @60: no lift sole {fmt(none.leftStart)}, PlantTime 0.05 {fmt(
					fast.worstRate
				)} deg/s; HeelRelease 0 @144 ankles {fmt(snap.worstAnkleRate)} deg/s`
			)
		end
	)

	test(
		"T-211 S1 a: the jump charge shuffles unless it is an approach; a backpedal in the dip keeps its foot",
		function()
			expect.equal(PoseMath.shuffleHoldOn(HOLDS, "JumpCharge", false), true)
			expect.equal(PoseMath.shuffleHoldOn(HOLDS, "JumpCharge", true), false)
			expect.equal(PoseMath.shuffleHoldOn(HOLDS, "Ready", true), true, "approach only gates JumpCharge")
			expect.equal(PoseMath.shuffleHoldOn(HOLDS, "Airborne", false), false)
			expect.equal(
				PoseMath.shuffleHoldOn(OLD_HOLDS, "JumpCharge", false),
				false,
				"mutant: the pre-T-211 table"
			)

			-- a backpedal at walk speed (16) in the full dip, 60 fps: planted feet stay on their floor point, PoseGuard clean
			local SHUFFLE = Config.Anim.Shuffle
			local leg = RigFK.leg(RigBalance.RIG)
			local hold = PoseMath.footPlant(PoseMath.dipPose(DIP, 1))
			local width = PoseMath.footSpacing(hold, leg.hipHalf, leg.thigh, leg.shin)
			local holdFeet = PoseMath.holdFeet(hold, leg.hipHalf, leg.thigh, leg.shin)
			local reach = { hold = hold, thigh = leg.thigh, shin = leg.shin, weight = 1 }
			local feet, phase = nil, 0
			local anchor: { [string]: Vector2? } = {}
			local worst, planted, guards = 0, 0, {}
			local speed, dt = 16, 1 / 60
			local root = Vector2.zero -- the shuffle's ground frame (X forward, Y right)
			for _ = 1, 90 do
				local step = speed * dt
				phase = PoseMath.shufflePhase(phase, speed, dt, SHUFFLE.CycleLength)
				root += Vector2.new(-step, 0) -- backward
				feet =
					PoseMath.shuffleFeetStep(feet, phase, -1, 0, -step, 0, 0, width, SHUFFLE, reach, holdFeet)
				for _, side in { "Left", "Right" } do
					local f = (feet :: any)[side]
					local world = root + (holdFeet :: any)[side] + f.pos
					local at = anchor[side]
					if f.stance and at then
						worst = math.max(worst, (world - at).Magnitude)
						planted += 1
					end
					anchor[side] = if f.stance then (at or world) else nil
				end
				local pose = PoseMath.addRaw(
					hold,
					PoseMath.shuffle(hold, feet :: any, phase, 0, 1, leg.thigh, leg.shin, SHUFFLE)
				)
				local g = PoseGuard.check((RigFK.fk(pose, nil, RigBalance.RIG)))
				if #g > 0 then
					table.insert(guards, table.concat(g, ", "))
				end
			end
			expect.truthy(planted >= 20, `planted frames {planted}`)
			expect.truthy(worst <= 0.01, `backpedal in the full dip: planted drift {fmt(worst)} (<= 0.01)`)
			expect.equal(#guards, 0, table.concat(guards, "; "))
			print(
				`[T-211 S1 a] backpedal 16 in the full dip: planted drift {string.format("%.4f", worst)} over {planted} frames`
			)
		end
	)
end
