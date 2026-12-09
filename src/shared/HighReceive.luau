--!strict
-- HighReceive (T-213 part C; OVERHEAD_HIGH.md, docs/research/library/overhead-high/report.md §6): the pure half of "high
-- receives use the hands". Client presentation only: the real ball, its path, the receive box and the touch time never
-- change (THE BALL'S REAL MOVEMENT NEVER CHANGES); this only says which arm shape to draw and how far the drawn body
-- steps back. T-213 part A wires it into the receive layer (BodyAnimator / ReceiveContact) with the hand solve.
--
--   HighReceive.select(h, v, prev, p)  the variant for a ball whose centre is `h` studs above the root at the touch,
--       incoming at `v` studs/s: "pass" (soft, hands apart) when h >= HandsY, "dig" (v >= DigSpeed, hands joined) when
--       h >= HardHandsY, else "platform" (the forearms, today's layer / T-208). Hysteresis: a hands pick (`prev` "pass"
--       or "dig") stays hands until h < threshold - Hysteresis; entering needs the threshold itself. Soft / hard is
--       read from `v` alone (the incoming speed of one path doesn't change).
--   HighReceive.canSwitch(tau, p)  a new pick may start blending only while tau (= tc - now) >= Blend + LastWindow, so a
--       blend always ends before the last LastWindow s and the arms are never caught half-way at contact. nil tau (no
--       contact ahead) = yes.
--   HighReceive.step(state, h, v, tau, dt, p)  the per-frame state { pick, from, w }: the first frame takes the pick at
--       w = 1 (the layer's own ZoneLead envelope already fades the whole layer in); later a different pick starts a blend
--       from the current one (w 0 -> 1 over Blend s) when canSwitch allows and no blend is running. Time-based, so 30 /
--       60 / 144 fps switch within one frame of each other.
--   HighReceive.weight(w)  the blend weight to draw (smoothstep of w).
--   HighReceive.backShift(f, ball, head, p)  studs the drawn body steps back (along the root's +Z) for a hands variant:
--       the base BackMax x (1 - f) for 0 <= f <= 1 (f = ball centre ahead of the root), growing to BackBehind for a ball
--       behind the root (f = -1), and more until the ball centre is HeadClear from the head centre (`ball`, `head` in the
--       root's frame, forward = -Z), capped at ClearMax. Second value `rest` = the step the cap left out
--       (max(0, needed - ClearMax), R-215): part A hands it to T-208's footwork (ReceiveContact.footwork's travel, added
--       to the travel it already computes), so the body drawn with s + rest keeps the ball HeadClear from the head.
--   HighReceive.sideShift(x, p)  studs the drawn hips move sideways toward a ball `x` studs to the side ("get behind
--       the ball", report §6.2: hips <= SideMax): x clamped to +-SideMax; T-208's footwork / travel takes the rest.
--   HighReceive.bodyShift(ball, head, p)  both together as one root-frame offset (X sideways, Z back), plus backShift's
--       `rest` as a second value (studs back, for the footwork).
--   HighReceive.sideTilt(x, p)  the Waist roll (degrees) that tilts the trunk toward a ball `x` studs to the side
--       (report (c), R-215): 0 while |x| <= TiltFrom, then linear to TiltMax at |x| >= TiltFull. Sign measured on the
--       T062 rig (tests/HighReceive.spec row "sideTilt"): + Waist roll moves the head to the root's -X, so a ball at +x
--       gets a negative roll. A separate value from bodyShift (a rotation, not a position): the wiring adds it to the key's Waist
--       roll, so both shoulder pivots move together (the R-211 rule: tilt through the trunk, never one arm), and
--       computes the head for bodyShift on the tilted key.
--   HighReceive.rise(h, p)  studs the drawn Root rises (Y, back toward standing) for a very high ball (A-210, Q-159: a
--       passer meets it by extending the legs, overhead-high/report.md reached h +2.58 standing): clamp((h - RiseFrom) /
--       RiseSpan, 0, 1) x RiseMax; 0 for h <= RiseFrom and for a NaN h. Applied to the key BEFORE bodyShift, so the head
--       bodyShift clears (and `rest`) is the risen head. Part A adds it to the Root offset with the shift (a position,
--       faded by the same time-based `weight`, no new blend) and keeps the feet planted (PoseMath.pinFeet on the key's
--       own ankles: FootPin.Reach drops the Root again before a knee locks).
--   HighReceive.offsets(variant, p)  the ArmReach.targets offsets for the variant (nil for "platform").
--
-- T-213 part A (Coder A): the wiring both BodyAnimator and the rows run.
--   HighReceive.headCentre(rootCF, pose, rig)  the Head part's centre for `pose` (the T062 Neck joint on ArmReach's
--       torso frame; equal to tests/RigFK's head, row "part A headCentre").
--   HighReceive.handsPose(variant, push, rootCF, ball, legs, rig, soft, p, starts)  the whole drawn hands pose for a
--       ball centre `ball` (world), exactly part C's FK row: the variant's key (lerped toward its push key
--       OverheadPassPush / OverheadDigEnd by `push` 0..1), sideTilt on the Waist roll, the rise over the key's own
--       planted feet, then the whole body moved by bodyShift + backShift's `rest` (the step `frame` draws: R-215's rest
--       goes to this step, not to ReceiveContact.footwork, which travels sideways only), then both hands solved onto
--       offsets(variant) round the ball (ArmReach.targets "Set" + ArmReach.solve per side, warm-started from `starts`);
--       the push lerps the solved arms toward the push key's.
--   HighReceive.stepFeet(a, b, k, lead, p)  the step's ankle points at blend weight k: the lead foot (the ball's side)
--       walks a -> b over k 0..StepSplit, the trail foot over k (1 - StepSplit)..1, smoothstep, lifted StepLift x sin
--       x min(1, its travel / StepFull). A foot at phase 0 / 1 is exactly a / b (planted).
--   HighReceive.frame(live, input, p)  one frame of the hands layer over `input.pose` (the receive layer's output):
--       steps the pick (`step`; frozen at the touch, a running blend finishes; a contact past ReachSide sideways, +
--       Hysteresis while held, counts as "platform": the forearms' lunge reaches further), the hands share = weight of the hands
--       picks (pass <-> dig blends the two hands poses), the target weight = the receive layer's weight x that share;
--       the drawn weight `k` moves toward it at most Rate x dt / (the largest joint step between the two poses) and
--       HipStep x dt / (their Root offsets' distance), so the blend alone never turns a joint faster than 720 deg/s
--       (12 deg a 60-fps frame) nor moves the Root faster than HipStep. The whole drawn pose is also held to those caps
--       from last frame's drawn pose (the input's own step let through): the push keys turn 80 deg in PushTime 0.06.
--       Grounded, the feet take the step (stepFeet on k; pinFeet + footPlant). With no receive contact the last ball
--       is kept while k eases out; `live` = nil once k is 0 and the drawn pose is one capped step from the input, so a
--       frame with no hands drawn returns `input.pose` itself (bit-identical on every forearm ball).
-- Rows: tests/HighReceive.spec.luau.

local ArmReach = require("./ArmReach")
local Config = require("./Config")
local PoseGuard = require("./PoseGuard")
local PoseMath = require("./PoseMath")
local Tune = require("./Tune")

local HighReceive = {}

export type Variant = "platform" | "pass" | "dig"
export type Offsets = { Side: number, Down: number, Back: number }
export type Params = {
	HandsY: number,
	HardHandsY: number,
	Hysteresis: number,
	DigSpeed: number,
	Blend: number,
	LastWindow: number,
	BackMax: number,
	BackBehind: number,
	HeadClear: number,
	ClearMax: number,
	SideMax: number,
	TiltMax: number,
	TiltFrom: number,
	TiltFull: number,
	RiseFrom: number,
	RiseSpan: number,
	RiseMax: number,
	PushTime: number,
	ReachSide: number,
	LetGo: number,
	FootSpeed: number,
	StepSplit: number,
	StepLift: number,
	StepFull: number,
	HipStep: number,
	PassOffsets: Offsets,
	DigOffsets: Offsets,
}
export type State = { pick: Variant, from: Variant, w: number }

local H = Config.Anim.HighReceive

-- The live params (Tune reads at use time, so a Studio slider applies on the next frame).
function HighReceive.params(): Params
	return {
		HandsY = Tune.get("Anim.HighReceive.HandsY"),
		HardHandsY = Tune.get("Anim.HighReceive.HardHandsY"),
		Hysteresis = Tune.get("Anim.HighReceive.Hysteresis"),
		DigSpeed = Config.Anim.ReceiveContact.DigSpeed,
		Blend = Tune.get("Anim.HighReceive.Blend"),
		LastWindow = Config.Anim.ReceiveContact.LastWindow,
		BackMax = Tune.get("Anim.HighReceive.BackMax"),
		BackBehind = Tune.get("Anim.HighReceive.BackBehind"),
		HeadClear = Tune.get("Anim.HighReceive.HeadClear"),
		ClearMax = Tune.get("Anim.HighReceive.ClearMax"),
		SideMax = Tune.get("Anim.HighReceive.SideMax"),
		TiltMax = Tune.get("Anim.HighReceive.TiltMax"),
		TiltFrom = Tune.get("Anim.HighReceive.TiltFrom"),
		TiltFull = Tune.get("Anim.HighReceive.TiltFull"),
		RiseFrom = Tune.get("Anim.HighReceive.RiseFrom"),
		RiseSpan = Tune.get("Anim.HighReceive.RiseSpan"),
		RiseMax = Tune.get("Anim.HighReceive.RiseMax"),
		PushTime = Tune.get("Anim.HighReceive.PushTime"),
		ReachSide = Tune.get("Anim.HighReceive.ReachSide"),
		LetGo = Tune.get("Anim.HighReceive.LetGo"),
		FootSpeed = Tune.get("Anim.HighReceive.FootSpeed"),
		StepSplit = Tune.get("Anim.HighReceive.StepSplit"),
		StepLift = Tune.get("Anim.HighReceive.StepLift"),
		StepFull = Tune.get("Anim.HighReceive.StepFull"),
		HipStep = Config.Anim.ReceiveContact.HipStep,
		PassOffsets = H.PassOffsets,
		DigOffsets = H.DigOffsets,
	}
end

local function isHands(v: Variant?): boolean
	return v == "pass" or v == "dig"
end

function HighReceive.select(h: number, v: number, prev: Variant?, p: Params): Variant
	local hard = v >= p.DigSpeed
	local threshold = if hard then p.HardHandsY else p.HandsY
	if isHands(prev) then
		threshold -= p.Hysteresis
	end
	if h >= threshold then
		return if hard then "dig" else "pass"
	end
	return "platform"
end

function HighReceive.canSwitch(tau: number?, p: Params): boolean
	return tau == nil or tau >= p.Blend + p.LastWindow - 1e-6 -- 1e-6: frame clocks summed in floats
end

function HighReceive.step(state: State?, h: number, v: number, tau: number?, dt: number, p: Params): State
	if state == nil then
		local pick: Variant = HighReceive.select(h, v, nil, p)
		local first: State = { pick = pick, from = pick, w = 1 }
		return first
	end
	local w = if state.w < 1 then math.min(1, state.w + dt / p.Blend) else 1
	local out: State = { pick = state.pick, from = state.from, w = w }
	if state.w >= 1 then -- no blend running at the start of this frame
		local want: Variant = HighReceive.select(h, v, state.pick, p)
		if want ~= state.pick and HighReceive.canSwitch(tau, p) then
			local from: Variant = state.pick
			local switched: State = { pick = want, from = from, w = math.min(1, dt / p.Blend) }
			out = switched
		end
	end
	return out
end

function HighReceive.weight(w: number): number
	local x = math.clamp(w, 0, 1)
	return x * x * (3 - 2 * x)
end

function HighReceive.backShift(f: number, ball: Vector3, head: Vector3, p: Params): (number, number)
	local base
	if f >= 0 then
		base = p.BackMax * math.clamp(1 - f, 0, 1)
	else
		base = math.min(p.BackMax + (p.BackBehind - p.BackMax) * -f, p.BackBehind)
	end
	-- the head moves back with the body: d(s) = ball - (head + (0, 0, s)), clear when |d.Z - s| >= need, i.e.
	-- s <= d.Z - need (the head still in front of a ball behind it) or s >= d.Z + need; the least such s >= base
	local d = ball - head
	local perp2 = d.X * d.X + d.Y * d.Y
	local r2 = p.HeadClear * p.HeadClear
	local s = base
	if perp2 < r2 then
		local need = math.sqrt(r2 - perp2)
		if s > d.Z - need and s < d.Z + need then
			s = d.Z + need
		end
	end
	return math.min(s, p.ClearMax), math.max(0, s - p.ClearMax)
end

function HighReceive.sideShift(x: number, p: Params): number
	return math.clamp(x, -p.SideMax, p.SideMax)
end

-- The drawn body's whole shift in the root's frame (X sideways toward the ball, Z back): sideShift first, then
-- backShift against the head where the sideways shift has put it. `head` = the head centre for the key, unshifted.
function HighReceive.bodyShift(ball: Vector3, head: Vector3, p: Params): (Vector3, number)
	local sx = HighReceive.sideShift(ball.X, p)
	local back, rest = HighReceive.backShift(-ball.Z, ball, head + Vector3.new(sx, 0, 0), p)
	return Vector3.new(sx, 0, back), rest
end

function HighReceive.sideTilt(x: number, p: Params): number
	local a = math.abs(x)
	if a <= p.TiltFrom then
		return 0
	end
	local span = p.TiltFull - p.TiltFrom
	local k = if span > 1e-9 then math.clamp((a - p.TiltFrom) / span, 0, 1) else 1
	return (if x > 0 then -1 else 1) * p.TiltMax * k -- + Waist roll moves the head to -X (measured, RigFK)
end

function HighReceive.rise(h: number, p: Params): number
	if h ~= h or h <= p.RiseFrom then -- NaN or below the band
		return 0
	end
	local k = if p.RiseSpan > 1e-9 then math.min((h - p.RiseFrom) / p.RiseSpan, 1) else 1
	return k * p.RiseMax
end

function HighReceive.offsets(variant: Variant, p: Params): Offsets?
	if variant == "pass" then
		return p.PassOffsets
	elseif variant == "dig" then
		return p.DigOffsets
	end
	return nil
end

-- T-213 part A ------------------------------------------------------------------------------------------------------

type Pose = PoseMath.Pose
type JointPose = PoseMath.JointPose
export type Legs = { hipHalfWidth: number, thigh: number, shin: number, reach: number }

local POSES = Config.Anim.Poses
local KEYS: { [string]: Pose } = {
	pass = PoseMath.expand(POSES.OverheadPass :: any),
	dig = PoseMath.expand(POSES.OverheadDig :: any),
}
local PUSH_KEYS: { [string]: Pose } = {
	pass = PoseMath.expand(POSES.OverheadPassPush :: any),
	dig = PoseMath.expand(POSES.OverheadDigEnd :: any),
}
local ARM_JOINTS = { "LeftShoulder", "LeftElbow", "LeftWrist", "RightShoulder", "RightElbow", "RightWrist" }
local SIDES = { "Left", "Right" }
-- the T062 Neck (tests/RigFK T062_JOINTS: UpperTorso a0, Head a1)
local NECK_A0, NECK_A1 = Vector3.new(0, 0.8, 0), Vector3.new(0, -0.586, 0)
local EMPTY: JointPose = table.freeze({}) :: any
-- the blend's joint rate (deg/s): PoseGuard.STEP_MAX a 60-fps frame = 720 (T-214 / A-229)
HighReceive.Rate = PoseGuard.STEP_MAX * 60
local mutants: { [string]: boolean } = {} -- test-only (tests/HighReceiveWire.spec): "noStep", "noCap", "noLatch", "kHold"

function HighReceive._mutateForTests(name: string, on: boolean)
	mutants[name] = on
end

function HighReceive.headCentre(rootCF: CFrame, pose: Pose, rig: ArmReach.ArmRig): Vector3
	local torso = ArmReach.torsoFrame(rootCF, pose, rig)
	return (
		torso
		* CFrame.new(NECK_A0)
		* PoseMath.toCFrame("Neck", pose.Neck or EMPTY)
		* CFrame.new(-NECK_A1)
	).Position
end

local function rootOffset(q: Pose): Vector3
	return (q.Root or EMPTY).offset or Vector3.zero
end

-- `q` with the Root offset moved by `s` (root frame): the whole body, feet included
local function shifted(q: Pose, s: Vector3): Pose
	local r: JointPose = q.Root or EMPTY
	local out = table.clone(q)
	out.Root = { pitch = r.pitch, roll = r.roll, yaw = r.yaw, offset = rootOffset(q) + s }
	return out
end

export type Hands = {
	pose: Pose,
	shift: Vector3, -- the drawn body's move (root frame: X sideways, Z back; bodyShift + its `rest`)
	rest: number, -- backShift's step past ClearMax (part of `shift`: the step carries it)
	tilt: number, -- the Waist roll added (deg)
	rise: number, -- the Root rise (studs, after the key's own feet capped it)
	targets: { [string]: Vector3 },
	solve: { [string]: { number } },
}

-- The hands pose for a ball centre `ball` (world), exactly part C's FK row (tests/HighReceive.spec solveBall): the key
-- (toward its push key by `push`), sideTilt on the Waist, the rise over the key's own planted feet, then the body moved
-- by bodyShift + rest (the step HighReceive.frame draws), then both hands onto offsets(variant); the push lerps the
-- solved arms toward the push key's.
function HighReceive.handsPose(
	variant: Variant,
	push: number,
	rootCF: CFrame,
	ball: Vector3,
	legs: Legs,
	rig: ArmReach.ArmRig,
	soft: number,
	p: Params,
	starts: { [string]: { number } }?
): Hands
	local key0 = KEYS[variant] or KEYS.pass
	local pushKey = PUSH_KEYS[variant] or PUSH_KEYS.pass
	local u = math.clamp(push, 0, 1)
	local key: Pose = if u > 0 then PoseMath.lerpPose(key0, pushKey, u) else table.clone(key0) :: Pose
	local rel = rootCF:PointToObjectSpace(ball)
	local tilt = HighReceive.sideTilt(rel.X, p)
	local waist: JointPose = key.Waist or EMPTY
	key.Waist =
		{ pitch = waist.pitch, yaw = waist.yaw, roll = (waist.roll or 0) + tilt, offset = waist.offset }
	local up = HighReceive.rise(rel.Y, p)
	local y0 = rootOffset(key).Y
	if up > 0 then
		-- A-210: the key's own ankles stay; pinFeet drops the Root again before a leg passes FootPin.Reach
		local pin = PoseMath.feetPin(key, legs.reach, legs.hipHalfWidth, legs.thigh, legs.shin)
		key = PoseMath.footPlant(PoseMath.pinFeet(shifted(key, Vector3.new(0, up, 0)), pin, 1))
	end
	local head = HighReceive.headCentre(rootCF, key, rig)
	local shiftV, rest = HighReceive.bodyShift(rel, rootCF:PointToObjectSpace(head), p)
	local shift = shiftV + Vector3.new(0, 0, rest)
	local body = shifted(key, shift)
	local torso = ArmReach.torsoFrame(rootCF, body, rig)
	local targets = ArmReach.targets("Set", ball, torso, HighReceive.offsets(variant, p) :: any)
	local solved = body
	local solve: { [string]: { number } } = {}
	for _, side in SIDES do
		local a, b, y, e =
			ArmReach.solve(side, torso, body, targets[side], rig, soft, starts and starts[side])
		solve[side] = { a, b, y, e }
		solved = ArmReach.apply(solved, side, a, b, y, e, 1)
	end
	if u > 0 then
		for _, name in ARM_JOINTS do
			solved[name] = PoseMath.lerpJoint(solved[name], pushKey[name], u)
		end
	end
	return {
		pose = solved,
		shift = shift,
		rest = rest,
		tilt = tilt,
		rise = rootOffset(key).Y - y0,
		targets = targets,
		solve = solve,
	}
end

-- The step's feet at blend weight `k`: the lead foot (toward the ball's side; the left on a centre ball) walks from
-- its input ankle `a` to the hands pose's `b` over k 0..StepSplit, the trail foot over k (1 - StepSplit)..1, each
-- eased (smoothstep) with a StepLift x sin lift scaled by its own travel / StepFull (a foot that barely moves barely
-- lifts). Planted (phase 0 or 1) = exactly `a` or `b`.
function HighReceive.stepFeet(
	a: { [string]: Vector3 },
	b: { [string]: Vector3 },
	k: number,
	lead: string,
	p: Params
): ({ [string]: Vector3 }, { [string]: number })
	local split = math.clamp(p.StepSplit, 0.5, 1)
	local out: { [string]: Vector3 } = {}
	local phase: { [string]: number } = {}
	for _, side in SIDES do
		local u = if side == lead
			then math.clamp(k / split, 0, 1)
			else math.clamp((k - (1 - split)) / split, 0, 1)
		local d = b[side] - a[side]
		local e = u * u * (3 - 2 * u)
		local lift = p.StepLift
			* math.sin(math.pi * u)
			* math.clamp(d.Magnitude / math.max(p.StepFull, 1e-6), 0, 1)
		out[side] = a[side] + d * e + Vector3.new(0, lift, 0)
		phase[side] = u
	end
	return out, phase
end

export type Live = {
	state: State,
	hands: Variant, -- the last hands variant drawn (the let-go keeps drawing it while k eases out)
	k: number, -- the drawn weight of the hands pose
	v: number,
	ball: Vector3, -- world, the contact's ball centre (kept at the touch / after the contact is gone)
	push: number,
	lead: string, -- the step's lead foot (latched when the hands come in)
	solve: { [string]: { number } },
	drawn: Pose?, -- last frame's drawn pose
	input: Pose?, -- last frame's input pose (the input's own step is allowed through the cap)
	phase: { [string]: number }?, -- last frame's step phase per foot (rows)
	pins: { [string]: Vector3 }?, -- last frame's step ankle points (rows)
	capU: number?, -- rows: nil = the cap didn't bind; >= 0 the share of the k step kept; < 0 a pose lerp (-u)
	landed: { [string]: Vector3 }?, -- each foot's landing spot, latched when its step ends (phase 1) until it steps back (0)
}
export type FrameIn = {
	pose: Pose, -- the receive layer's output this frame
	rootCF: CFrame,
	dt: number,
	w: number, -- the receive layer's weight (0..1)
	ball: Vector3?, -- the receive contact's ball centre (world); nil = no receive contact this frame
	v: number?, -- the incoming speed at the contact (nil: keep the last)
	tau: number?, -- tc - now on the drawn clock (nil: none / touched)
	since: number?, -- seconds since our receive touch (nil: not touched)
	legs: Legs,
	grounded: boolean, -- false in the air: no step (the feet follow the blend)
	rig: ArmReach.ArmRig,
	soft: number,
}

local function isHandsV(v: Variant): boolean
	return v == "pass" or v == "dig"
end

-- the largest fraction u of the way from `a` to `b` whose joints step <= maxDeg and whose Root moves <= maxMove
local function capFrom(a: Pose, b: Pose, maxDeg: number, maxMove: number): number
	local function fits(q: Pose): boolean
		return not (PoseGuard.maxStep(a, q) > maxDeg + 1e-6)
			and not ((rootOffset(q) - rootOffset(a)).Magnitude > maxMove + 1e-6)
	end
	if fits(b) then
		return 1
	end
	local lo, hi = 0, 1
	for _ = 1, 12 do
		local m = (lo + hi) / 2
		if fits(PoseMath.lerpPose(a, b, m)) then
			lo = m
		else
			hi = m
		end
	end
	return lo
end

local LEG_JOINTS: { [string]: boolean } = {
	LeftHip = true,
	LeftKnee = true,
	LeftAnkle = true,
	RightHip = true,
	RightKnee = true,
	RightAnkle = true,
}
-- the largest joint step from `a` to `b`, the leg joints' x legGain
local function blendDiff(a: Pose, b: Pose, legGain: number): number
	local worst = 0
	for _, name in PoseMath.Joints do
		local ja, jb = a[name], b[name]
		if ja ~= nil or jb ~= nil then
			local d = PoseGuard.jointStep(name, ja, jb) * (if LEG_JOINTS[name] then legGain else 1)
			if d > worst then
				worst = d
			end
		end
	end
	return worst
end

local function ankles(q: Pose, legs: Legs): { [string]: Vector3 }
	return PoseMath.anklePoints(q, legs.hipHalfWidth, legs.thigh, legs.shin) :: any
end

function HighReceive.frame(live: Live?, input: FrameIn, p: Params): (Pose, Live?, number)
	local dt = math.max(input.dt, 0)
	local legs = input.legs
	local ball = input.ball
	local nxt: Live
	if ball then
		local rel = input.rootCF:PointToObjectSpace(ball)
		local v = input.v or (if live then live.v else 0)
		local state: State
		-- the reach gate: a contact further sideways than ReachSide (+ Hysteresis once the hands hold it) stays with the
		-- forearm platform, whose lunge reaches further (R-215's cells reach to |x| 2.0)
		local held = live ~= nil and isHandsV(live.state.pick)
		local h = if math.abs(rel.X) <= p.ReachSide + (if held then p.Hysteresis else 0)
			then rel.Y
			else -math.huge
		if live == nil then
			state = HighReceive.step(nil, h, v, input.tau, dt, p)
		elseif input.since ~= nil then
			-- touched: the pick is frozen (a running blend finishes); the ball stays where it met the hands
			local s = live.state
			state =
				{ pick = s.pick, from = s.from, w = if s.w < 1 then math.min(1, s.w + dt / p.Blend) else 1 }
			ball = live.ball
		else
			state = HighReceive.step(live.state, h, v, input.tau, dt, p)
		end
		local hands: Variant = if isHandsV(state.pick)
			then state.pick
			elseif isHandsV(state.from) then state.from
			elseif live then live.hands
			else "pass"
		local push = if input.since then math.clamp(input.since / math.max(p.PushTime, 1e-6), 0, 1) else 0
		local rx = input.rootCF:PointToObjectSpace(ball :: Vector3).X
		nxt = {
			state = state,
			hands = hands,
			k = if live then live.k else 0,
			v = v,
			ball = ball :: Vector3,
			push = math.max(push, if live and input.since then live.push else 0),
			lead = if live and live.k > 1e-6 then live.lead elseif rx > 0 then "Right" else "Left",
			solve = if live then live.solve else {},
			drawn = if live then live.drawn else nil,
			input = if live then live.input else nil,
			phase = nil,
			pins = nil,
			landed = if live then live.landed else nil,
		}
	elseif live then
		nxt = table.clone(live) -- no contact: the last ball while k eases out
	else
		return input.pose, nil, 0
	end
	local s = nxt.state
	local ws = HighReceive.weight(s.w)
	local share = (if isHandsV(s.pick) then ws else 0) + (if isHandsV(s.from) then 1 - ws else 0)
	local want = if input.ball then math.clamp(input.w, 0, 1) * share else 0
	local last = nxt.drawn
	local lastIn = nxt.input
	local inStep = if lastIn then PoseGuard.maxStep(lastIn, input.pose) else 0
	local inMove = if lastIn then (rootOffset(input.pose) - rootOffset(lastIn)).Magnitude else 0
	local maxDeg = math.max(HighReceive.Rate * dt, inStep)
	local maxMove = math.max(p.HipStep * dt, inMove)
	if not (want > 0) and not (nxt.k > 1e-6) then
		-- nothing wanted and the blend is out: the input itself once last frame's drawn pose is within one capped step
		if last == nil or mutants.noCap or capFrom(last, input.pose, maxDeg, maxMove) >= 1 then
			nxt.k, nxt.drawn, nxt.input = 0, nil, nil
			return input.pose, if input.ball then nxt else nil, 0
		end
	end
	local function handsOf(variant: Variant): Hands
		return HighReceive.handsPose(
			variant,
			nxt.push,
			input.rootCF,
			nxt.ball,
			legs,
			input.rig,
			input.soft,
			p,
			nxt.solve
		)
	end
	local hp: Pose
	if isHandsV(s.pick) and isHandsV(s.from) and s.pick ~= s.from and ws < 1 then
		local a, b = handsOf(s.from), handsOf(s.pick)
		hp = PoseMath.lerpPose(a.pose, b.pose, ws)
		nxt.solve = b.solve
	else
		local h = handsOf(nxt.hands)
		hp = h.pose
		nxt.solve = h.solve
	end
	-- the step's ends: the hands pose's ankles, a landed foot where it landed (the hands pose re-solves as the contact
	-- settles and the push moves its legs; it walks back from there when k falls, latched until it is home)
	local stepping = input.grounded and not mutants.noStep
	local split = math.clamp(p.StepSplit, 0.5, 1)
	local starts = if stepping then ankles(input.pose, legs) else nil
	local ends = if stepping then ankles(hp, legs) else nil
	local landed = nxt.landed
	if ends and landed and not mutants.noLatch then
		ends = table.clone(ends)
		for side, at in landed do
			ends[side] = at
		end
	end
	-- the blend's own rate: k moves so that k x (the largest joint step / Root distance between the poses) <= the caps;
	-- stepping, each foot walks over StepSplit of k on a smoothstep (peak slope 1.5 / StepSplit): the legs' part counts
	-- that much, and no foot moves faster than FootSpeed (its travel x 1.5 / StepSplit x dk <= FootSpeed dt)
	local gain = if stepping then 1.5 / split else 1
	local diff = blendDiff(input.pose, hp, gain)
	local dist = (rootOffset(hp) - rootOffset(input.pose)).Magnitude
	local travel = 0
	if starts and ends then
		for _, side in SIDES do
			travel = math.max(travel, (ends[side] - starts[side]).Magnitude)
		end
	end
	local dk = math.min(
		if diff > 1e-6 then HighReceive.Rate * dt / diff else math.huge,
		if dist > 1e-6 then p.HipStep * dt / dist else math.huge,
		if travel > 1e-6 then p.FootSpeed * dt / (travel * gain) else math.huge
	)
	-- the let-go takes at least LetGo s from full (the receive layer's own release is IkRelease 0.2: the step back
	-- would be ~0.1 s a foot)
	local k0 = nxt.k
	local k = k0 + math.clamp(want - k0, -math.min(dk, dt / math.max(p.LetGo, 1e-6)), dk)
	-- the drawn pose at weight kk: the blend, then (grounded) each foot on its step point from the input's ankle to its
	-- end, lead then trail
	local function compose(kk: number): (Pose, { [string]: Vector3 }?, { [string]: number }?)
		local q = if kk > 0 then PoseMath.lerpPose(input.pose, hp, kk) else input.pose
		if starts and ends then
			local pin, phase = HighReceive.stepFeet(starts, ends, kk, nxt.lead, p)
			local feet = PoseMath.feetPin(q, legs.reach, legs.hipHalfWidth, legs.thigh, legs.shin) :: any
			feet.pin = pin
			return PoseMath.footPlant(PoseMath.pinFeet(q, feet, 1)), pin, phase
		end
		return q, nil, nil
	end
	local function fits(q: Pose): boolean
		return not (PoseGuard.maxStep(last :: Pose, q) > maxDeg + 1e-6)
			and not ((rootOffset(q) - rootOffset(last :: Pose)).Magnitude > maxMove + 1e-6)
	end
	local out, pin, phase = compose(k)
	nxt.capU = nil
	if last and not mutants.noCap and not fits(out) then
		-- the whole drawn pose held to the same caps from last frame's drawn pose (the input's own step let through):
		-- first by holding k back (the feet stay on their step), else (k0 itself too far: the push keys turn 80 deg in
		-- PushTime, the clearance re-solve, a turning root re-aiming the hands) by a pose lerp from last frame's toward
		-- this frame's k while k rises and the feet keep its step (Q-207 item 1: k keeps its own rate, so a lagging drawn
		-- pose doesn't stall the blend; the lerp alone holds the caps), else toward k0's
		local q0, pin0, phase0 = compose(k0)
		if fits(q0) then
			local lo, hi = 0, 1
			for _ = 1, 10 do
				local m = (lo + hi) / 2
				if fits((compose(k0 + (k - k0) * m))) then
					lo = m
				else
					hi = m
				end
			end
			k = k0 + (k - k0) * lo
			out, pin, phase = compose(k)
			nxt.capU = lo
		else
			-- a pose lerp from last frame's toward `goal`, then the feet back onto `tp` (their step points) when that still
			-- fits the caps; false when grounded and it doesn't
			local function lerpTo(goal: Pose, tp: { [string]: Vector3 }?): (Pose, number, boolean)
				local u = capFrom(last :: Pose, goal, maxDeg, maxMove)
				local lerped = PoseMath.lerpPose(last :: Pose, goal, u)
				if tp == nil then
					return lerped, u, true
				end
				local feet =
					PoseMath.feetPin(lerped, legs.reach, legs.hipHalfWidth, legs.thigh, legs.shin) :: any
				feet.pin = tp
				local pinned = PoseMath.footPlant(PoseMath.pinFeet(lerped, feet, 1))
				if fits(pinned) then
					return pinned, u, true
				end
				return lerped, u, false
			end
			local u, onStep = 0, false
			if k > k0 and not mutants.kHold then
				-- the rise: toward this frame's k (the feet on k's step points)
				out, u, onStep = lerpTo(out, pin)
			end
			if not onStep then
				-- the let-go, or the feet can't keep k's step this frame: k held at last frame's (the step holds while the
				-- body catches up; "kHold" (test): always, as before Q-207)
				k, pin, phase = k0, pin0, phase0
				out, u = lerpTo(q0, pin0)
			end
			nxt.capU = -u -- rows: a pose lerp (the feet may leave the step)
		end
	end
	nxt.k = k
	if pin and phase then
		local nextLanded: { [string]: Vector3 } = {}
		local any = false
		for side, u in phase do
			-- latched from its landing until it is home again (stepping back starts from where it stands)
			if u >= 1 or (landed ~= nil and (landed :: any)[side] ~= nil and u > 0) then
				nextLanded[side] = (ends :: { [string]: Vector3 })[side]
				any = true
			end
		end
		nxt.landed = if any then nextLanded else nil
		nxt.phase, nxt.pins = phase, pin
	else
		nxt.landed, nxt.phase, nxt.pins = nil, nil, nil -- in the air: no step
	end
	nxt.drawn = out
	nxt.input = input.pose
	return out, nxt, k
end

return HighReceive
