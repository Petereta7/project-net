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
-- The phase advances at rate / StepTime per second, rate = clamp(speed / SprintSpeed, MinRate, MaxRate): only the
-- accumulated time matters, so any frame rate gives the same pose at the same time.
-- The Root drops so the lowest sole corner reaches the floor (`drop`), plus Lift; the Root pivot sits level with the
-- hips (RigFK: Root a1 = hip a0 Y), so the lean doesn't move them.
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
	hipExtendMin: number, -- T-168.S1: the run's own hip-extension limit (degrees, -40 .. -30; §8 stops at -30)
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
	return math.clamp(speed / math.max(p.sprintSpeed, 1e-6), p.minRate, p.maxRate)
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

-- Step A's pose for key values `k` (right leg / left arm forward), unclamped, no Root offset.
function RunCycle.keyPose(k: Key): PoseMath.Pose
	return {
		Root = { pitch = k.Lean },
		Waist = { pitch = k.Waist },
		Neck = { pitch = k.Neck },
		RightHip = { pitch = k.FrontHip },
		LeftHip = { pitch = k.BackHip },
		RightKnee = { pitch = 0 },
		LeftKnee = { pitch = 0 },
		RightAnkle = { pitch = k.FrontAnkle },
		LeftAnkle = { pitch = k.BackAnkle },
		LeftShoulder = { pitch = k.FrontShoulder },
		RightShoulder = { pitch = k.BackShoulder, roll = k.BackArmCross },
		LeftElbow = { pitch = 0 },
		RightElbow = { pitch = 0 },
		LeftWrist = { pitch = k.Wrists },
		RightWrist = { pitch = k.Wrists },
	}
end

export type Leg = {
	leg: number, -- hip -> ankle (thigh + shin), studs
	sole: number, -- ankle -> sole, straight down the foot, studs
	halfFoot: number, -- ankle -> toe tip / heel along the foot, studs
}

-- T-062 rig (tests/RigFK T062_JOINTS / T062_SIZES): thigh 0.8501 + shin 0.898, the ankle 0.1019 above the foot's
-- centre (foot 0.3 tall, 1 long); tests/RunCycle.spec checks these against RigFK.
RunCycle.T062 = table.freeze({ leg = 1.7481, sole = 0.2519, halfFoot = 0.5 }) :: Leg

-- Studs the Root drops so the lowest sole corner reaches the floor. A straight leg at world angle a from vertical
-- (hip pitch + Root pitch) puts its ankle leg x cos a below the hips; its foot, at world pitch f = a + ankle pitch,
-- reaches sole x cos f + halfFoot x |sin f| further down (the heel or the toe). Standing (a = f = 0): leg + sole.
function RunCycle.drop(pose: PoseMath.Pose, g: Leg): number
	local lean = (pose.Root and pose.Root.pitch) or 0
	local reach = -math.huge
	for _, side in { "Left", "Right" } do
		local hip, ankle = pose[side .. "Hip"], pose[side .. "Ankle"]
		local a = math.rad(((hip and hip.pitch) or 0) + lean)
		local f = a + math.rad((ankle and ankle.pitch) or 0)
		reach =
			math.max(reach, g.leg * math.cos(a) + g.sole * math.cos(f) + g.halfFoot * math.abs(math.sin(f)))
	end
	return g.leg + g.sole - reach
end

-- T-168.2: the rig's leg for `drop`, from its measured parts: hip -> ankle (thigh + shin), the ankle joint's height
-- above the foot part's centre (`ankleAbove`), the foot part's height and length.
function RunCycle.legOf(
	thigh: number,
	shin: number,
	ankleAbove: number,
	footHeight: number,
	footLength: number
): Leg
	return { leg = thigh + shin, sole = ankleAbove + footHeight / 2, halfFoot = footLength / 2 }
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
-- past -40), so the back leg trails as far as the clip's. `weight` (default 1) scales that extra room: BodyAnimator
-- passes 1 in the Run hold and its runAmp while the hold blends out, so a trailing hip eases back inside §8 instead of
-- popping. Every other joint and axis keeps §8; `cocking` / `kickHip` pass through to PoseMath.clampPose (a hip with
-- the dive's kick exception keeps whichever floor is lower). Returns the pose and the joints clamped, like clampPose.
RunCycle.HIP_EXTEND_FLOOR = -40
local HIP_SECTION8_MIN = (PoseMath.Limits.LeftHip.pitch :: PoseMath.Range).min :: number -- -30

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

-- The pose at `phase`: step A's keys (mirrored for step B), clamped to §8 (hips: clampRun), the Root offset down by
-- drop - Lift.
-- `g` = the rig's leg (RunCycle.T062 offline; BodyAnimator reads its own rig).
function RunCycle.pose(phase: number, p: Params, g: Leg): PoseMath.Pose
	local step, u = RunCycle.stepOf(phase)
	local w = RunCycle.transitionShare(p)
	local pose: PoseMath.Pose
	if u >= w then
		local k = RunCycle.keyPose(lerpKey(p.start, p.finish, (u - w) / (1 - w)))
		pose = if step == 1 then PoseMath.mirror(k) else k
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
	end
	local clamped = RunCycle.clampRun(pose, p.hipExtendMin)
	local root: PoseMath.JointPose = clamped.Root or {}
	clamped.Root = {
		pitch = root.pitch,
		yaw = root.yaw,
		roll = root.roll,
		offset = Vector3.new(0, p.lift - RunCycle.drop(clamped, g), 0),
	}
	return clamped
end

return RunCycle
