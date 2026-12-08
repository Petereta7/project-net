--!strict
-- T-211 part A slice 3 (Q-189): the switch from the run into the approach charge. Live (STATUS-A T-211 part A slice 2)
-- the hold switch from Roblox's run (T-215) to JumpCharge took ~2 frames whatever the run's phase: with the left foot
-- trailing LeftHip 2307-2502 deg/s and the left toe 0.17-0.20 under the floor; in phase RightAnkle / RightHip ~1800.
-- The offline ApproachStep rows start from the charge pose, so they never saw it. Here the writer runs on the T062 rig
-- (fake joints, tests/RigFK frames) with RunCycle's run standing in for the Animator's (it keeps playing under the hold
-- blend, as live), pressed at 8 phases of the run cycle, at 30 / 60 / 144 fps, the JumpCharge target as BodyAnimator
-- draws it (dip x depth + Approach + the step-close lift, the heel plant, footPlant, clampPose), blended in over
-- PlayerHoldBlendIn (QuadOut, k 0 on the switch frame), with JointWriter's legCap (Anim.ApproachStep.CatchUpRate from
-- the DRAWN legs) + swing (the Root rises so each sole stays >= min(rest, the pose's own sole) - SwingClear), ended as
-- BodyAnimator ends it (no leg held back once the blend is done). Rows:
--   1. FloorGuard.raiseTo: the Root rise that brings each leg to its own floor (a leg already over it, or left out of
--      `wants`, asks for nothing), and FloorGuard.lift by it lands the lowest sole on the want;
--   2. the switch at 8 run phases x 30 / 60 / 144: every leg joint <= 720 deg/s from the first frame we draw to
--      +0.30 s (frame 0 is the Animator's run against itself: the hold blend is 0 on the switch frame), each sole >=
--      min(rest, the charge pose's own sole) - SwingClear every frame, the catch-up over by 0.30 s, then the left foot
--      0.8 .. 1.2 ahead of the right (S3's plant) and the Root on the pose's own (no raise left); the Root's vertical speed printed; mutant: today's switch (no
--      legCap / swing) breaks 720 deg/s and sinks a trailing toe.
--   3. R-231: the same switch from three run frames captured live in Studio (LIVE_SWITCH), x 30 / 60 / 144: <= 720 deg/s,
--      no sole under its floor, the catch-up over in the window; mutant: no catch-up breaks 720 on the live frames.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-07):
--   (m1) JointWriter's legCap read from st.written (not st.drawn): row 2's rate fails (the run's first frame uncapped).
--   (m2) the swing want = the rest sole (not min(rest, own)): row 2's end-Root row fails (the dip held 0.07 high).
--   (m3) no Root raise (swing off, legCap on): row 2's soles fail on the trailing phases.
--   (m4, R-231) JointWriter's swing raise x 0: row 3 fails (a live-frame sole 0.09-0.35 under its floor).
-- A-247 (Q-192): the grounded JumpCharge hold now has FloorGuard's charge guard too (chargeW 1, want rest - SwingClear,
-- a Root raise only), as BodyAnimator writes it, so the swing want is rest - SwingClear for both feet (the pose's own
-- sole no longer lowers it) and the Root ends on the guarded pose's (the dip's Root + the guard's raise). The
-- pre-catch-up mutants ("today's switch", the cap without a raise) run without it, as they were (`chargeOn` false).

local Config = require("../src/shared/Config") :: any
local FloorGuard = require("../src/shared/FloorGuard")
local JointWriter = require("../src/shared/JointWriter")
local PoseMath = require("../src/shared/PoseMath")
local RigFK = require("./RigFK")
local RunCycle = require("../src/shared/RunCycle")
local expect = require("./expect")

type Pose = PoseMath.Pose

local ANIM = Config.Anim
local POSES = ANIM.Poses
local STEP = ANIM.ApproachStep
local CHARGE_TIME = Config.Jump.ChargeTime
local RATE_MAX = 720
local G = RunCycle.T062
local LEGS = { "LeftHip", "LeftKnee", "LeftAnkle", "RightHip", "RightKnee", "RightAnkle" }
local DIP = PoseMath.expand(POSES.Dip)
local APPROACH = PoseMath.expand(POSES.Approach)
local LIFT = PoseMath.expand(STEP.Lift)
local FOOT = RunCycle.legOf(G.thigh, G.shin, G.sole - 0.15, 0.3, 2 * G.halfFoot)
local SPEED = 16 -- studs/s, the live sprint (STATUS-A slice 2)
local WINDOW = 0.30 -- s after the press

local function fmt(x: number): string
	return string.format("%.2f", x)
end

local function chain(): FloorGuard.Chain
	local frames: FloorGuard.Frames = {}
	for _, name in PoseMath.Joints do
		local a0, a1 = RigFK.joint(name, "T062")
		frames[name] = { c0 = CFrame.new(a0), c1 = CFrame.new(a1) }
	end
	local half = { Left = RigFK.size("LeftFoot", "T062") / 2, Right = RigFK.size("RightFoot", "T062") / 2 }
	return FloorGuard.chain(frames, half) :: FloorGuard.Chain
end
local CHAIN = chain()

type FakeJoint = { Transform: CFrame, Parent: boolean, IsA: (any, string) -> boolean }
local function fakeRig(): { [string]: FakeJoint }
	local joints = {}
	for _, name in PoseMath.Joints do
		joints[name] = {
			Transform = CFrame.identity,
			Parent = true,
			IsA = function(_, class: string): boolean
				return class == "Motor6D"
			end,
		}
	end
	return joints
end

local function transformsOf(pose: Pose): { [string]: CFrame }
	local t = {}
	for _, name in PoseMath.Joints do
		t[name] = PoseMath.toCFrame(name, pose[name] or {})
	end
	return t
end

-- the approach JumpCharge target `t` s into the charge (BodyAnimator.holdTarget + the heel plant / footPlant + clamp)
local function chargePose(t: number): Pose
	local charge = math.clamp(t / CHARGE_TIME, 0, 1)
	local depth = ANIM.DipMinScale + (1 - ANIM.DipMinScale) * charge
	local pose = PoseMath.addRaw(PoseMath.dipPose(DIP, depth), APPROACH)
	local w = PoseMath.approachStepWeight(t, STEP.PlantTime)
	if w > 0 then
		pose = PoseMath.addRaw(pose, PoseMath.scale(LIFT, w))
	end
	if t < ANIM.HeelPlantTime + STEP.HeelRelease then
		pose = PoseMath.approachHeelPlant(
			pose,
			ANIM.HeelPlantAnkle,
			true,
			PoseMath.heelPlantWeight(t, ANIM.HeelPlantTime, STEP.HeelRelease),
			FOOT
		)
	else
		pose = PoseMath.footPlant(pose)
	end
	return (PoseMath.clampPose(pose))
end

local function angleDeg(a: CFrame, b: CFrame): number
	local _, angle = a:ToObjectSpace(b):ToAxisAngle()
	return math.deg(angle)
end

local function drawnOf(joints: { [string]: FakeJoint }): { [string]: CFrame }
	local t = {}
	for _, name in PoseMath.Joints do
		t[name] = joints[name].Transform
	end
	return t
end

type Result = {
	worstRate: number,
	worstJoint: string,
	worstAt: number,
	leftLow: number, -- lowest left sole - rest over the window
	rightLow: number, -- lowest right sole - rest over the window
	deficit: number, -- worst (want - drawn sole) over both legs and the window (<= 0 = never under its floor)
	rootSpeed: number, -- the Root's worst vertical speed (studs/s), from frame 1
	endRootGap: number, -- |drawn Root - the charge pose's Root| (studs) on the frame the catch-up ended (no raise left)
	pressAhead: number, -- left ankle minus right ankle along the facing (-Z) at the press (the run's phase)
	endAt: number?, -- the catch-up's last held frame (nil = never ended in the window)
	ahead: number, -- the left foot ahead of the right at the window's end
	maxBend: number,
}

local function footAt(t: { [string]: CFrame }, side: string): Vector3
	-- the foot part's centre in the root part's space (FK through the chain's frames)
	local f = CHAIN.frames
	local cf = f.Root.c0 * (t.Root or CFrame.identity) * f.Root.c1:Inverse()
	for _, j in { side .. "Hip", side .. "Knee", side .. "Ankle" } do
		cf = cf * f[j].c0 * (t[j] or CFrame.identity) * f[j].c1:Inverse()
	end
	return cf.Position
end

-- One press at run phase `phase0` (the run steps on from there at SPEED) at `fps`; `fixed` = the Q-189 catch-up on.
-- `swingOn` false = legCap alone (mutant m3).
-- `live` (R-231) = a captured Studio run frame: the Animator's pose held under the hold (a stand-in for Animate's run
-- going on), instead of RunCycle's run from `phase0`.
local function press(
	phase0: number,
	fps: number,
	fixed: boolean,
	swingOn: boolean?,
	live: { [string]: CFrame }?,
	chargeOn: boolean?
): Result
	local capOn = true
	local dt = 1 / fps
	-- the smooth run (not the stepped one's held frames): a stand-in for Animate's run, which has no pops of its own
	local params = RunCycle.defaults()
	params.stepped = false
	local joints = fakeRig()
	local st: JointWriter.WriteState = { joints = joints, written = {}, animBase = {}, drawn = {} }
	local blend = ANIM.PlayerHoldBlendIn
	assert(ANIM.PlayerHolds.JumpCharge, "JumpCharge is a player hold (PlayerHoldBlendIn)")
	local phase = phase0
	local function animate()
		if live then
			for _, name in PoseMath.Joints do
				joints[name].Transform = live[name] or CFrame.identity
			end
			return
		end
		-- the Animator's run this frame (written before PreSimulation, as live)
		for name, cf in transformsOf((PoseMath.clampPose(RunCycle.pose(phase, params, G)))) do
			joints[name].Transform = cf
		end
		phase = RunCycle.stepPhase(phase, true, SPEED, dt, params)
	end
	-- a few run frames first: the writer draws nothing of its own (w 0), the drawn legs are the run's
	for _ = 1, 3 do
		animate()
		JointWriter.writeJoints(st, { pose = {}, w = 0 }, 1e-3)
	end
	local last = drawnOf(joints)
	local r: Result = {
		worstRate = 0,
		worstJoint = "-",
		worstAt = 0,
		leftLow = math.huge,
		rightLow = math.huge,
		deficit = -math.huge,
		rootSpeed = 0,
		endRootGap = math.huge,
		pressAhead = -(footAt(last, "Left") - footAt(last, "Right")).Z,
		endAt = nil,
		ahead = 0,
		maxBend = 0,
	}
	local ease = fixed
	swingOn = swingOn ~= false
	local guardOn = chargeOn ~= false
	local n = math.floor(WINDOW * fps + 0.5)
	for i = 0, n do
		local t = i * dt
		animate()
		local target = chargePose(t)
		local k = PoseMath.ease("QuadOut", t / blend)
		local _, legHeld = JointWriter.writeJoints(st, {
			pose = target,
			w = k,
			floor = CHAIN,
			floorW = 0,
			-- A-247: the grounded charge's floor guard (BodyAnimator: FloorGuard.weight(true, false, 0) = 1)
			chargeW = if guardOn then FloorGuard.weight(true, false, 0) else 0,
			chargeClear = STEP.SwingClear,
			legCap = if ease and capOn then math.rad(STEP.CatchUpRate) * dt else nil,
			swing = if ease and swingOn then { tol = STEP.SwingClear } else nil,
		}, 1e-3)
		local now = drawnOf(joints)
		if ease and not legHeld and k >= 1 then
			ease = false
			r.endAt = t
			-- the guarded pose's Root: the dip's + the charge guard's raise on the pose itself (A-247)
			local own = transformsOf(target)
			local rootWant = if guardOn
				then FloorGuard.lift(CHAIN, own.Root, FloorGuard.raise(CHAIN, own, STEP.SwingClear))
				else own.Root
			r.endRootGap = (now.Root.Position - rootWant.Position).Magnitude
		end
		-- frame 0 is the Animator's run against itself (the hold blend is 0 on the switch frame): ours from frame 1
		for _, name in if i == 0 then {} else LEGS do
			local rate = angleDeg(last[name], now[name]) / dt
			if rate > r.worstRate then
				r.worstRate, r.worstJoint, r.worstAt = rate, name, t
			end
		end
		r.leftLow = math.min(r.leftLow, (FloorGuard.legLowest(CHAIN, "Left", now) :: number) - CHAIN.rest)
		r.rightLow = math.min(r.rightLow, (FloorGuard.legLowest(CHAIN, "Right", now) :: number) - CHAIN.rest)
		local authored = transformsOf(target)
		for _, side in { "Left", "Right" } do
			local want = if guardOn
				then CHAIN.rest - STEP.SwingClear -- A-247: both feet on the charge guard's line
				else math.min(CHAIN.rest, FloorGuard.legLowest(CHAIN, side, authored) :: number)
					- STEP.SwingClear
			r.deficit = math.max(r.deficit, want - (FloorGuard.legLowest(CHAIN, side, now) :: number))
		end
		if i > 0 then
			r.rootSpeed = math.max(r.rootSpeed, math.abs(now.Root.Position.Y - last.Root.Position.Y) / dt)
		end
		last = now
		if i == n then
			r.ahead = -(footAt(now, "Left") - footAt(now, "Right")).Z
		end
	end
	return r
end

local PHASES = { 0, 0.25, 0.5, 0.75, 1, 1.25, 1.5, 1.75 } -- RunCycle's phase: 2 steps a cycle

-- R-231: three live switch frames (Studio Play Solo, test spike, 2026-12-07 22:5x PST, synced 25432d66; 16 studs/s sprint,
-- Jump pressed through InputInject at 0.80 / 0.92 / 1.04 s): each joint's Transform on the last frame Animate's run drew
-- alone (the press frame + 1; our hold draws from the next), read in PostSimulation. {x, y, z, rx, ry, rz} =
-- position + CFrame.Angles. Run phases: the left foot planted (a), the right planted (b), the left swinging forward (c).
local LIVE_SWITCH: { [string]: { [string]: { number } } } = {
	a = {
		Root = { -0.0443, 0.0722, 0.0036, -0.21504, 0.14952, 0.00309 },
		LeftHip = { 0, 0, 0, -0.28161, 0.23296, -0.04116 },
		LeftKnee = { 0, 0, 0, -0.27833, -0.06272, 0.06002 },
		LeftAnkle = { 0, 0, 0, -0.26491, 0.00700, -0.11765 },
		RightHip = { 0, 0, 0, 1.23293, 0.11420, 0.06146 },
		RightKnee = { 0, 0, 0, -1.74735, -0.18601, -0.08241 },
		RightAnkle = { 0, 0, 0, -0.09295, -0.04523, 0.01331 },
	},
	b = {
		Root = { -0.0496, -0.1111, 0.0102, -0.16290, 0.00014, -0.02401 },
		LeftHip = { 0, 0, 0, 0.17903, 0.11008, -0.01292 },
		LeftKnee = { 0, 0, 0, -2.18493, -0.03248, 0.04711 },
		LeftAnkle = { 0, 0, 0, -0.20322, 0.00199, -0.13168 },
		RightHip = { 0, 0, 0, 0.70512, 0.07046, -0.02525 },
		RightKnee = { 0, 0, 0, -0.53863, -0.05557, -0.02790 },
		RightAnkle = { -0.0079, -0.0083, 0.0034, -0.00870, 0.01875, 0.04705 },
	},
	c = {
		Root = { 0.0039, 0.0717, 0.0019, -0.14586, -0.09190, -0.00435 },
		LeftHip = { 0, 0, 0, 1.08078, -0.02789, -0.07860 },
		LeftKnee = { 0, 0, 0, -1.81229, 0.16291, 0.08588 },
		LeftAnkle = { 0, 0, 0, -0.14746, 0.02084, -0.19302 },
		RightHip = { 0, 0, 0, -0.23691, -0.06195, -0.05758 },
		RightKnee = { 0, 0, 0, -0.34256, 0.12255, 0.09901 },
		RightAnkle = { 0, 0, 0, -0.22148, 0.04869, -0.07377 },
	},
}

local function liveFrame(key: string): { [string]: CFrame }
	local t = {}
	for name, v in LIVE_SWITCH[key] do
		t[name] = CFrame.new(v[1], v[2], v[3]) * CFrame.Angles(v[4], v[5], v[6])
	end
	return t
end

return function(test)
	test("T-211 Q-189 row 1: FloorGuard.raiseTo lifts the Root to each leg's own floor", function()
		-- a straight left leg swung back under a dipped Root: the toe under the floor
		local sunk: Pose = {
			Root = { pitch = -10, offset = Vector3.new(0, -0.6, 0) },
			LeftHip = { pitch = -10 },
			LeftKnee = { pitch = -5 },
			RightHip = { pitch = 60 },
			RightKnee = { pitch = -80 },
		}
		local t = transformsOf(sunk)
		local left = (FloorGuard.legLowest(CHAIN, "Left", t) :: number) - CHAIN.rest
		local right = (FloorGuard.legLowest(CHAIN, "Right", t) :: number) - CHAIN.rest
		expect.truthy(left < -0.1, `the test pose sinks the left sole ({fmt(left)})`)
		local wants = { Left = CHAIN.rest - 0.02, Right = CHAIN.rest - 0.02 }
		local e = FloorGuard.raiseTo(CHAIN, t, wants)
		expect.near(e, -0.02 - math.min(left, right), 1e-6, "the rise = the deeper leg's deficit")
		t.Root = FloorGuard.lift(CHAIN, t.Root, e)
		local after = (FloorGuard.lowest(CHAIN, t)) - CHAIN.rest
		expect.near(after, -0.02, 1e-4, "the lowest sole lands on the want")
		-- a leg over its want / left out asks for nothing
		local up = transformsOf({ LeftHip = { pitch = 40 }, LeftKnee = { pitch = -60 } })
		expect.near(FloorGuard.raiseTo(CHAIN, up, wants), 0, 1e-9, "over the floor")
		expect.near(FloorGuard.raiseTo(CHAIN, transformsOf(sunk), {}), 0, 1e-9, "no wants")
		print(
			`[T-211 Q-189 row 1] sunk soles L {fmt(left)} / R {fmt(right)} -> Root +{fmt(e)}, lowest {fmt(
				after
			)}`
		)
	end)

	test("T-211 Q-189 row 2: the run -> approach charge switch at 8 run phases x 30 / 60 / 144", function()
		local fails = {}
		for _, fps in { 30, 60, 144 } do
			for _, ph in PHASES do
				local r = press(ph, fps, true)
				local tag = `{fps} fps phase {ph}`
				if r.worstRate > RATE_MAX + 1e-2 then
					table.insert(
						fails,
						`{tag}: {r.worstJoint} {fmt(r.worstRate)} deg/s at t {fmt(r.worstAt)}`
					)
				end
				if r.deficit > 1e-3 then
					table.insert(fails, `{tag}: a sole {string.format("%.3f", r.deficit)} under its floor`)
				end
				if r.endRootGap > 1e-3 then
					table.insert(
						fails,
						`{tag}: the Root {string.format("%.3f", r.endRootGap)} off the pose's at the end`
					)
				end
				if r.endAt == nil then
					table.insert(fails, `{tag}: the catch-up never ended in {WINDOW} s`)
				end
				if r.ahead < 0.8 or r.ahead > 1.2 then
					table.insert(fails, `{tag}: left foot {fmt(r.ahead)} ahead at {WINDOW} s (0.8 .. 1.2)`)
				end
				if fps == 60 then
					print(
						`[T-211 Q-189 row 2] 60 fps phase {ph}: L ahead at the press {fmt(r.pressAhead)}; worst {r.worstJoint} {fmt(
							r.worstRate
						)} deg/s at t {fmt(r.worstAt)}; soles L {fmt(r.leftLow)} R {fmt(r.rightLow)} (deficit {string.format(
							"%.3f",
							r.deficit
						)}); Root {fmt(r.rootSpeed)} studs/s; caught up at {if r.endAt
							then fmt(r.endAt)
							else "-"} s; L ahead {fmt(r.ahead)}`
					)
				end
			end
		end
		expect.equal(#fails, 0, table.concat(fails, "; "))
		-- mutant: today's switch (no catch-up, no swing lift)
		local worstRate, worstSink, mutRoot = 0, math.huge, 0
		for _, ph in PHASES do
			local m = press(ph, 60, false, nil, nil, false)
			worstRate = math.max(worstRate, m.worstRate)
			worstSink = math.min(worstSink, m.leftLow)
			mutRoot = math.max(mutRoot, m.rootSpeed)
		end
		expect.truthy(worstRate > RATE_MAX, `no-catch-up mutant: {fmt(worstRate)} deg/s should break 720`)
		expect.truthy(
			worstSink < -STEP.SwingClear - 0.05,
			`no-catch-up mutant: left sole {fmt(worstSink)} should sink`
		)
		print(
			`[T-211 Q-189 row 2] mutant @60 (today's switch): worst {fmt(worstRate)} deg/s, left sole {fmt(
				worstSink
			)}, Root {fmt(mutRoot)} studs/s`
		)
		-- m3 as a row: the cap without the Root raise sinks a sole on some phase
		local capOnly = -math.huge
		for _, ph in PHASES do
			capOnly = math.max(capOnly, press(ph, 60, true, false, nil, false).deficit)
		end
		expect.truthy(capOnly > 0.05, `cap-without-raise mutant: a sole {fmt(capOnly)} under its floor`)
		print(
			`[T-211 Q-189 row 2] mutant @60 (cap, no Root raise): worst sole {fmt(capOnly)} under its floor`
		)
	end)

	test("R-231 row 3: the switch from three captured live run frames x 30 / 60 / 144", function()
		local fails = {}
		for _, key in { "a", "b", "c" } do
			for _, fps in { 30, 60, 144 } do
				local r = press(0, fps, true, true, liveFrame(key))
				local tag = `live {key} {fps} fps`
				if r.worstRate > RATE_MAX + 1e-2 then
					table.insert(
						fails,
						`{tag}: {r.worstJoint} {fmt(r.worstRate)} deg/s at t {fmt(r.worstAt)}`
					)
				end
				if r.deficit > 1e-3 then
					table.insert(fails, `{tag}: a sole {string.format("%.3f", r.deficit)} under its floor`)
				end
				if r.endAt == nil then
					table.insert(fails, `{tag}: the catch-up never ended in {WINDOW} s`)
				end
				if fps == 60 then
					print(
						`[R-231 row 3] live {key} 60 fps: worst {r.worstJoint} {fmt(r.worstRate)} deg/s at t {fmt(
							r.worstAt
						)}; soles L {string.format("%.3f", r.leftLow)} R {string.format(
							"%.3f",
							r.rightLow
						)} vs rest (deficit {string.format("%.3f", r.deficit)}); Root {fmt(r.rootSpeed)} studs/s; caught up at {if r.endAt
							then fmt(r.endAt)
							else "-"} s`
					)
				end
			end
		end
		expect.equal(#fails, 0, table.concat(fails, "; "))
		-- mutant: the same live frames with today's switch (no catch-up, no swing lift) break 720 deg/s
		local worst = 0
		for _, key in { "a", "b", "c" } do
			worst = math.max(worst, press(0, 60, false, true, liveFrame(key), false).worstRate)
		end
		expect.truthy(
			worst > RATE_MAX,
			`no-catch-up mutant on the live frames: {fmt(worst)} deg/s should break 720`
		)
		print(`[R-231 row 3] mutant @60 (no catch-up) on the live frames: worst {fmt(worst)} deg/s`)
		-- A-247 mutant: the catch-up on, the charge guard off -> the right sole back at the Dip's own sink (live -0.09)
		local sink = math.huge
		for _, key in { "a", "b", "c" } do
			sink = math.min(sink, press(0, 60, true, true, liveFrame(key), false).rightLow)
		end
		expect.truthy(
			sink < -STEP.SwingClear - 0.05,
			`charge-guard-off mutant on the live frames: right sole {fmt(sink)} should sink`
		)
		print(
			`[R-231 row 3] A-247 mutant @60 (charge guard off) on the live frames: right sole {string.format(
				"%.3f",
				sink
			)}`
		)
	end)
end
