--!strict
-- RunCycle (T-168.1): the pose-to-pose run from the human's clip (docs/research/RUN_CYCLE_CLIP.md), pure so it runs in
-- Lune. T-168.2: BodyAnimator plays it as the "Run" hold (full weight, over Roblox's Animate run) while `active` says so:
-- Anim.RunCycle 1, grounded, and LocomotionMath's Animate state is "Run" (walk / idle / jump stay as they were).
--
-- Phase p runs over [0, 2): step 0 (A: right leg and left arm forward) on [0, 1), step 1 (B = PoseMath.mirror of A)
-- on [1, 2). Within a step, u = p - step:
--   u < w : the transition, from the previous step's End key to this step's Start key (w = SnapShare, linear, when
--           Stepped is 1: about 1 frame at 30 fps; w = SmoothShare with smoothstep when Stepped is 0);
--   u >= w: the hold, drifting linearly from Start to End (every key joint moves, so no joint stands still).
-- The phase advances at rate / StepTime per second, rate = clamp((speed / SprintSpeed) ^ RateExp, MinRate, MaxRate)
-- (T-180: RateExp < 1 shortens the stride below sprint speed): only the accumulated time matters, so any frame rate
-- gives the same pose at the same time.
-- T-180 hip curve (MOTION_ROOT_FEET_SPACING §4): the Root is no longer pinned so a sole touches every frame. Through
-- the hold the hips sit at the Start key's height (its lowest sole on Lift) minus Bob x s ^ BobEase (s = share of the
-- hold gone), so the front foot lifts after the snap instead of skating; in the snap they lerp from the last hold's
-- end height to the Start key's, while both knees tuck by SwingTuck x sin(pi t) so the swinging feet clear the floor
-- (no +1 stud hop). `drop` stays a floor: no sole ever goes below Lift. The Root pivot sits level with the hips (RigFK:
-- Root a1 = hip a0 Y), so the lean doesn't move them.
--
--     local p = RunCycle.params()                       -- Tune values
--     phase = RunCycle.advance(phase, speed, dt, p)
--     local pose = RunCycle.pose(phase, p, RunCycle.T062) -- clamped to §8, Root offset included

local Config = require("./Config")
local LocomotionMath = require("./LocomotionMath")
local PoseMath = require("./PoseMath")
local Tune = require("./Tune")

local RunCycle = {}

export type Key = {
	Lean: number,
	Waist: number,
	Neck: number,
	FrontHip: number,
	BackHip: number,
	FrontShoulder: number,
	BackShoulder: number,
	BackArmCross: number, -- R-191: the back arm's shoulder roll (- = swung in behind the back, toward the midline)
	FrontAnkle: number,
	BackAnkle: number,
	Wrists: number,
	FrontArmOut: number, -- T-180: the front arm's shoulder roll (+ = out, away from the body)
	HipSplay: number, -- T-180: roll on both hips (+ = out: the legs open sideways, the read from behind)
	RootRoll: number, -- T-180: the trunk's roll toward the front (stance) leg, degrees (+ = toward it)
	FrontElbow: number, -- T-180 part 5: the front elbow's bend (pitch, 0 = straight; §8 0 .. 150)
	FrontArmIn: number, -- T-180 part 5: the front shoulder's yaw (+ = internal rotation: the bent forearm swings across the chest)
}

export type Params = {
	stepped: boolean,
	stepTime: number,
	sprintSpeed: number,
	minRate: number,
	maxRate: number,
	snapShare: number,
	smoothShare: number,
	lift: number,
	hipExtendMin: number, -- T-168.S1: the run's own hip-extension limit (degrees, -45 .. -30 since T-180 part 4; §8 stops at -30)
	rateExp: number, -- T-180: rate = (speed / sprint) ^ rateExp, clamped (1 = the stride stays the same length)
	bob: number, -- T-180: studs the hips fall through a hold
	bobEase: number, -- T-180: the fall's exponent (2 = ease-in, the ballistic fall)
	swingTuck: number, -- T-180: degrees the knees bend at mid-snap (RunCycle.swing)
	swingLift: number, -- T-180: degrees the incoming thigh overshoots at mid-snap (the high knee)
	start: Key,
	finish: Key,
}

RunCycle.KEY_FIELDS = table.freeze({
	"Lean",
	"Waist",
	"Neck",
	"FrontHip",
	"BackHip",
	"FrontShoulder",
	"BackShoulder",
	"BackArmCross",
	"FrontAnkle",
	"BackAnkle",
	"Wrists",
	"FrontArmOut",
	"HipSplay",
	"RootRoll",
	"FrontElbow", -- T-180 part 5
	"FrontArmIn", -- T-180 part 5
})

local function readKey(get: (string) -> number, which: string): Key
	local out: any = {}
	for _, field in RunCycle.KEY_FIELDS do
		out[field] = get(`Anim.Run.{which}.{field}`)
	end
	return out :: Key
end

-- The live parameters (Tune.get, or `get` for tests: path -> number).
function RunCycle.params(get: ((string) -> number)?): Params
	local g: (string) -> number = get or Tune.get
	return {
		stepped = g("Anim.Run.Stepped") >= 0.5,
		stepTime = g("Anim.Run.StepTime"),
		sprintSpeed = g("Movement.SprintSpeed"),
		minRate = g("Anim.Run.MinRate"),
		maxRate = g("Anim.Run.MaxRate"),
		snapShare = g("Anim.Run.SnapShare"),
		smoothShare = g("Anim.Run.SmoothShare"),
		lift = g("Anim.Run.Lift"),
		hipExtendMin = g("Anim.Run.HipExtendMin"),
		rateExp = g("Anim.Run.RateExp"),
		bob = g("Anim.Run.Bob"),
		bobEase = g("Anim.Run.BobEase"),
		swingTuck = g("Anim.Run.SwingTuck"),
		swingLift = g("Anim.Run.SwingLift"),
		start = readKey(g, "Start"),
		finish = readKey(g, "End"),
	}
end

-- The Config defaults (no Tune overrides).
function RunCycle.defaults(): Params
	return RunCycle.params(function(path: string): number
		local node: any = Config
		for part in string.gmatch(path, "[^%.]+") do
			node = node[part]
		end
		return node :: number
	end)
end

-- Cycle rate (x the sprint rate) at ground speed `speed`.
function RunCycle.rate(speed: number, p: Params): number
	local ratio = math.max(speed, 0) / math.max(p.sprintSpeed, 1e-6)
	return math.clamp(ratio ^ math.max(p.rateExp, 1e-3), p.minRate, p.maxRate)
end

-- Seconds per full cycle (two steps) at `speed`.
function RunCycle.cycleTime(speed: number, p: Params): number
	return 2 * p.stepTime / RunCycle.rate(speed, p)
end

-- The phase after `dt` seconds at `speed`, wrapped into [0, 2).
function RunCycle.advance(phase: number, speed: number, dt: number, p: Params): number
	return (phase + math.max(dt, 0) * RunCycle.rate(speed, p) / math.max(p.stepTime, 1e-6)) % 2
end

-- The step (0 = A, 1 = B) and the share of it gone, u in [0, 1).
function RunCycle.stepOf(phase: number): (number, number)
	local p = phase % 2
	local step = if p >= 1 then 1 else 0
	return step, p - step
end

-- Share of a step the transition into it takes.
function RunCycle.transitionShare(p: Params): number
	return math.clamp(if p.stepped then p.snapShare else p.smoothShare, 1e-3, 0.999)
end

-- True during the snap (transition) into a step.
function RunCycle.inTransition(phase: number, p: Params): boolean
	local _, u = RunCycle.stepOf(phase)
	return u < RunCycle.transitionShare(p)
end

local function lerpKey(a: Key, b: Key, t: number): Key
	local out: any = {}
	for _, field in RunCycle.KEY_FIELDS do
		local x, y = (a :: any)[field] :: number, (b :: any)[field] :: number
		out[field] = x + (y - x) * t
	end
	return out :: Key
end

-- Step A's pose for key values `k` (right leg / left arm forward), unclamped, no Root offset. T-180: the trunk rolls
-- toward the front (right) leg (Root roll + tips the top toward -X, the left, so it's -RootRoll), both hips splay out,
-- the front arm rolls out.
function RunCycle.keyPose(k: Key): PoseMath.Pose
	return {
		Root = { pitch = k.Lean, roll = -k.RootRoll },
		Waist = { pitch = k.Waist },
		Neck = { pitch = k.Neck },
		RightHip = { pitch = k.FrontHip, roll = k.HipSplay },
		LeftHip = { pitch = k.BackHip, roll = k.HipSplay },
		RightKnee = { pitch = 0 },
		LeftKnee = { pitch = 0 },
		RightAnkle = { pitch = k.FrontAnkle },
		LeftAnkle = { pitch = k.BackAnkle },
		LeftShoulder = { pitch = k.FrontShoulder, roll = k.FrontArmOut, yaw = -k.FrontArmIn }, -- + In = internal rotation (§8 yaw - = internal)
		RightShoulder = { pitch = k.BackShoulder, roll = k.BackArmCross },
		LeftElbow = { pitch = k.FrontElbow },
		RightElbow = { pitch = 0 },
		LeftWrist = { pitch = k.Wrists },
		RightWrist = { pitch = k.Wrists },
	}
end

export type Leg = {
	leg: number, -- hip -> ankle (thigh + shin), studs
	sole: number, -- ankle -> sole, straight down the foot, studs
	halfFoot: number, -- ankle -> toe tip / heel along the foot, studs
	-- T-180: for the rolled / tucked legs
	thigh: number, -- hip -> knee, studs
	shin: number, -- knee -> ankle, studs
	hipHalf: number, -- the hip joint's distance from the body's midline (Root pivot), studs
	halfWidth: number, -- the foot part's half width, studs
}

-- T-062 rig (tests/RigFK T062_JOINTS / T062_SIZES): thigh 0.8217 (hip a1 0.4208 + knee a0 0.4009) + shin 0.9264 (knee
-- a1 0.3792 + ankle a0 0.5472), the ankle 0.1019 above the foot's centre (foot 0.3 tall, 1 long, 1 wide), hips 0.5
-- off the midline; tests/RunCycle.spec checks these against RigFK.
RunCycle.T062 = table.freeze({
	leg = 1.7481,
	sole = 0.2519,
	halfFoot = 0.5,
	thigh = 0.8217,
	shin = 0.9264,
	hipHalf = 0.5,
	halfWidth = 0.5,
}) :: Leg

local EMPTY_JOINT: PoseMath.JointPose = table.freeze({})

-- T-180: studs one leg's lowest sole corner sits below the Root pivot (hip height), in the Root's parent frame
-- (upright; r1x = the Root rotation's middle row), for that side's hip / knee / ankle JointPoses. The rig's own chain on
-- plain numbers (A-134's reason: no CFrame per call): hip at (+-hipHalf, 0, 0), H, thigh, K, shin, A, then the foot's
-- four sole corners (+-halfWidth, -sole, +-halfFoot).
local function legDepth(
	r10: number,
	r11: number,
	r12: number,
	side: string,
	hip: PoseMath.JointPose,
	knee: PoseMath.JointPose,
	ankle: PoseMath.JointPose,
	g: Leg
): number
	local sx = if side == "Left" then -g.hipHalf else g.hipHalf
	local h00, h01, h02, h10, h11, h12, h20, h21, h22 = PoseMath.jointRotation(side .. "Hip", hip)
	local k00, k01, k02, k10, k11, k12, k20, k21, k22 = PoseMath.jointRotation(side .. "Knee", knee)
	local a00, a01, a02, a10, a11, a12, a20, a21, a22 = PoseMath.jointRotation(side .. "Ankle", ankle)
	-- M = H * K (the shin's frame), N = M * A (the foot's frame)
	local m00, m01, m02 =
		h00 * k00 + h01 * k10 + h02 * k20,
		h00 * k01 + h01 * k11 + h02 * k21,
		h00 * k02 + h01 * k12 + h02 * k22
	local m10, m11, m12 =
		h10 * k00 + h11 * k10 + h12 * k20,
		h10 * k01 + h11 * k11 + h12 * k21,
		h10 * k02 + h11 * k12 + h12 * k22
	local m20, m21, m22 =
		h20 * k00 + h21 * k10 + h22 * k20,
		h20 * k01 + h21 * k11 + h22 * k21,
		h20 * k02 + h21 * k12 + h22 * k22
	local n00, n01, n02 =
		m00 * a00 + m01 * a10 + m02 * a20,
		m00 * a01 + m01 * a11 + m02 * a21,
		m00 * a02 + m01 * a12 + m02 * a22
	local n10, n11, n12 =
		m10 * a00 + m11 * a10 + m12 * a20,
		m10 * a01 + m11 * a11 + m12 * a21,
		m10 * a02 + m11 * a12 + m12 * a22
	local n20, n21, n22 =
		m20 * a00 + m21 * a10 + m22 * a20,
		m20 * a01 + m21 * a11 + m22 * a21,
		m20 * a02 + m21 * a12 + m22 * a22
	-- the ankle in the Root's frame: hip + H (0, -thigh, 0) + M (0, -shin, 0)
	local ax = sx - h01 * g.thigh - m01 * g.shin
	local ay = -h11 * g.thigh - m11 * g.shin
	local az = -h21 * g.thigh - m21 * g.shin
	local deepest = -math.huge
	for _, cx in { -g.halfWidth, g.halfWidth } do
		for _, cz in { -g.halfFoot, g.halfFoot } do
			local x = ax + n00 * cx - n01 * g.sole + n02 * cz
			local y = ay + n10 * cx - n11 * g.sole + n12 * cz
			local z = az + n20 * cx - n21 * g.sole + n22 * cz
			deepest = math.max(deepest, -(r10 * x + r11 * y + r12 * z))
		end
	end
	return deepest
end

-- T-180: studs from the Root pivot (hip height) down to the lowest sole corner of either foot, for `pose`'s Root / hip
-- / knee / ankle rotations (offsets ignored). Standing: leg + sole.
function RunCycle.reach(pose: PoseMath.Pose, g: Leg): number
	local _, _, _, r10, r11, r12 = PoseMath.jointRotation("Root", pose.Root or EMPTY_JOINT)
	local deepest = -math.huge
	for _, side in { "Left", "Right" } do
		deepest = math.max(
			deepest,
			legDepth(
				r10,
				r11,
				r12,
				side,
				pose[side .. "Hip"] or EMPTY_JOINT,
				pose[side .. "Knee"] or EMPTY_JOINT,
				pose[side .. "Ankle"] or EMPTY_JOINT,
				g
			)
		)
	end
	return deepest
end

-- Studs the Root drops so the lowest sole corner reaches the floor: standing reach minus this pose's (T-180: the full
-- chain, so roll, splay and a tucked knee count; before, straight legs in pitch only).
function RunCycle.drop(pose: PoseMath.Pose, g: Leg): number
	return g.leg + g.sole - RunCycle.reach(pose, g)
end

-- T-168.2: the rig's leg for `drop`, from its measured parts: thigh (hip -> knee), shin (knee -> ankle), the ankle
-- joint's height above the foot part's centre (`ankleAbove`), the foot part's height, length and (T-180) width, and
-- the hip joint's distance off the midline (T-180; RunCycle.T062's when not given).
function RunCycle.legOf(
	thigh: number,
	shin: number,
	ankleAbove: number,
	footHeight: number,
	footLength: number,
	footWidth: number?,
	hipHalf: number?
): Leg
	return {
		leg = thigh + shin,
		sole = ankleAbove + footHeight / 2,
		halfFoot = footLength / 2,
		thigh = thigh,
		shin = shin,
		hipHalf = hipHalf or RunCycle.T062.hipHalf,
		halfWidth = (footWidth or 2 * RunCycle.T062.halfWidth) / 2,
	}
end

-- T-168.2: the run cycle replaces Roblox's run this frame: the flag is on (Anim.RunCycle), the character is on the
-- floor, and Animate would show its run (LocomotionMath.state "Run": the walk / run cross-fade's midpoint and up).
function RunCycle.active(on: boolean, speed: number, airborne: boolean, heightScale: number?): boolean
	if not on or airborne then
		return false
	end
	return (LocomotionMath.state(speed, false, 0, heightScale)) == "Run"
end

-- T-168.2: the phase this frame. Entering the run (`wasRunning` false) starts step A at 0 on the first frame; after
-- that the phase advances with ground speed.
function RunCycle.stepPhase(phase: number, wasRunning: boolean, speed: number, dt: number, p: Params): number
	if not wasRunning then
		return 0
	end
	return RunCycle.advance(phase, speed, dt, p)
end

-- T-168.2: the §10.8 sprint lean (an additive on Roblox's run) gives way to the cycle's own lean: its weight x
-- (1 - runAmp), runAmp settling 0 -> 1 as the Run hold blends in (and back out), so neither side pops.
function RunCycle.sprintLeanWeight(sprintW: number, runAmp: number): number
	return sprintW * (1 - math.clamp(runAmp, 0, 1))
end

-- T-168.S1 (Architect ruling 3:39 PM PST Dec 3): the run's hips may extend past §8's -30 down to `hipExtendMin` (never
-- past HIP_EXTEND_FLOOR: -40, then -45 since T-180 part 4), so the back leg trails as far as the clip's. `weight`
-- (default 1) scales that extra room: BodyAnimator passes 1 in the Run hold and its runAmp while the hold blends out,
-- so a trailing hip eases back inside §8 instead of popping. Every other joint and axis keeps §8; `cocking` /
-- `kickHip` pass through to PoseMath.clampPose (a hip with the dive's kick exception keeps whichever floor is lower).
-- Returns the pose and the joints clamped, like clampPose.
RunCycle.HIP_EXTEND_FLOOR = -45
-- T-214: the clinical §8 floor (-30); the clamp itself is the style range now (hip -60), so this only shapes the run's
-- own floor, which the wide clamp already contains.
local HIP_SECTION8_MIN = (PoseMath.ClinicalLimits.LeftHip.pitch :: PoseMath.Range).min :: number -- -30

function RunCycle.clampRun(
	pose: PoseMath.Pose,
	hipExtendMin: number,
	weight: number?,
	cocking: boolean?,
	kickHip: string?
): (PoseMath.Pose, { string })
	local out, clamped = PoseMath.clampPose(pose, cocking, kickHip)
	local full = math.clamp(hipExtendMin, RunCycle.HIP_EXTEND_FLOOR, HIP_SECTION8_MIN)
	local hipFloor = HIP_SECTION8_MIN + (full - HIP_SECTION8_MIN) * math.clamp(weight or 1, 0, 1)
	local hits: { string } = {}
	for _, name in clamped do
		local raw, c = pose[name], out[name]
		local rawPitch, cPitch = raw.pitch or 0, c.pitch or 0
		if (name == "LeftHip" or name == "RightHip") and rawPitch < cPitch then
			-- the hip's extension was stopped: by the lower of its own floor and the run's
			local pitch = math.max(rawPitch, math.min(cPitch, hipFloor))
			out[name] = { pitch = pitch, yaw = c.yaw, roll = c.roll, offset = c.offset }
			if pitch > rawPitch or c.yaw ~= raw.yaw or c.roll ~= raw.roll then
				table.insert(hits, name)
			end
		else
			table.insert(hits, name)
		end
	end
	return out, hits
end

-- T-180: the hips' height (the Root offset's Y) for the hold's key pose `pose`: its lowest sole on Lift.
local function restHeight(pose: PoseMath.Pose, p: Params, g: Leg): number
	return p.lift - RunCycle.drop(pose, g)
end

-- T-180: the clamped key pose (step A) for key values `k`.
local function clampedKey(k: Key, p: Params): PoseMath.Pose
	return (RunCycle.clampRun(RunCycle.keyPose(k), p.hipExtendMin))
end

-- T-180: the hips' height at hold share `s` (0 .. 1), before the floor: the Start key's rest height minus Bob x s ^ BobEase.
function RunCycle.holdHeight(s: number, startHeight: number, p: Params): number
	return startHeight - p.bob * math.clamp(s, 0, 1) ^ math.max(p.bobEase, 1e-3)
end

-- T-180: one leg's curl at snap share `t` (0 .. 1), added to the lerped keys: (hip pitch, knee pitch, ankle pitch).
-- A straight leg can't pass under the hips (leg + foot = standing height), and a forward thigh with a bent knee stands
-- the shin up and reaches lower still, so the two legs curl differently (fitted offline: tests/RunCycle.spec row 15
-- keeps every snap foot under the Start key's hip height, no hop):
--   incoming (this step's front leg, swinging forward): a high knee, the thigh overshoots by SwingLift x sin(pi t)
--     while the knee bends SwingTuck x sin(pi t), so the shin passes vertical only once the thigh is high;
--   outgoing (swinging back): the heel kicks up at once, the knee bends SwingTuck x (1 - (1 - t)^8) x cos(pi t / 2),
--     the toes lift by half the bend, and the thigh lags (0.3 x SwingLift x sin(pi t)) so the foot curls up before it
--     sweeps under the hips (it grazes the floor ~2 ms instead of ~4).
-- Knee flexion is negative pitch; every term is 0 at t = 0 and t = 1, so the keys are met exactly.
function RunCycle.swing(t: number, incoming: boolean, p: Params): (number, number, number)
	local s = math.sin(math.pi * math.clamp(t, 0, 1))
	if incoming then
		return p.swingLift * s, -p.swingTuck * s, 0
	end
	-- a fast rise with a bounded slope (8 x SwingTuck per snap at the start; sin ^ 0.25 was vertical there, a pop)
	local tc = math.clamp(t, 0, 1)
	local knee = -p.swingTuck * (1 - (1 - tc) ^ 8) * math.cos(math.pi * tc / 2)
	return 0.3 * p.swingLift * s, knee, -0.5 * knee
end

-- The pose at `phase`: step A's keys (mirrored for step B), clamped to §8 (hips: clampRun), the Root offset from the
-- T-180 hip curve (holdHeight in the hold, a lerp of the key heights in the snap, never a sole below Lift).
-- `g` = the rig's leg (RunCycle.T062 offline; BodyAnimator reads its own rig).
function RunCycle.pose(phase: number, p: Params, g: Leg): PoseMath.Pose
	local step, u = RunCycle.stepOf(phase)
	local w = RunCycle.transitionShare(p)
	local startHeight = restHeight(clampedKey(p.start, p), p, g)
	local pose: PoseMath.Pose
	local y: number
	if u >= w then
		local s = (u - w) / (1 - w)
		local k = RunCycle.keyPose(lerpKey(p.start, p.finish, s))
		pose = if step == 1 then PoseMath.mirror(k) else k
		y = RunCycle.holdHeight(s, startHeight, p)
	else
		-- the previous step's End (the other side) -> this step's Start
		local t = u / w
		if not p.stepped then
			t = t * t * (3 - 2 * t)
		end
		local from = RunCycle.keyPose(p.finish)
		local to = RunCycle.keyPose(p.start)
		if step == 0 then
			from = PoseMath.mirror(from)
		else
			to = PoseMath.mirror(to)
		end
		pose = PoseMath.lerpPose(from, to, t)
		-- the last hold's end height (its floor included; mirroring doesn't change a height) -> the Start key's
		local endHeight =
			math.max(RunCycle.holdHeight(1, startHeight, p), restHeight(clampedKey(p.finish, p), p, g))
		-- rising early (ease-out): the curled feet clear the floor instead of grazing it through the snap
		y = endHeight + (startHeight - endHeight) * (1 - (1 - t) ^ 5)
		-- both legs pass vertical in the snap, so both curl (RunCycle.swing): no foot digs in under these hips
		local incoming = if step == 0 then "Right" else "Left" -- this step's front leg
		for _, side in { "Left", "Right" } do
			local hipName, ankleName = side .. "Hip", side .. "Ankle"
			local hip: PoseMath.JointPose = pose[hipName] or EMPTY_JOINT
			local ankle: PoseMath.JointPose = pose[ankleName] or EMPTY_JOINT
			local lift, knee, toes = RunCycle.swing(t, side == incoming, p)
			pose[hipName] = { pitch = (hip.pitch or 0) + lift, roll = hip.roll, yaw = hip.yaw }
			pose[side .. "Knee"] = { pitch = knee }
			pose[ankleName] = { pitch = (ankle.pitch or 0) + toes, roll = ankle.roll, yaw = ankle.yaw }
		end
	end
	local clamped = RunCycle.clampRun(pose, p.hipExtendMin)
	y = math.max(y, restHeight(clamped, p, g)) -- the floor: no sole below Lift
	local root: PoseMath.JointPose = clamped.Root or {}
	clamped.Root = {
		pitch = root.pitch,
		yaw = root.yaw,
		roll = root.roll,
		offset = Vector3.new(0, y, 0),
	}
	return clamped
end

return RunCycle
