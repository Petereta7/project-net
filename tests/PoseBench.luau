--!strict
-- T-139 suspect 1, step 1 (Coder A): an offline bench of the client pose path, i.e. the pure PoseMath work
-- BodyAnimator.stepCharacter does per character per frame. The Studio probe isn't available, so this measures what
-- that work costs (ms, KB) and keeps a digest of every pose it writes. The pooling step (step 2) has to reproduce
-- that digest exactly.
--
-- `stepPure` repeats stepCharacter's PoseMath calls in stepCharacter's order, with the same arguments and the real
-- Config.Anim poses / one-shot defs:
--   hold blend (lerpLayer -> lerpPose; Airborne = flightPose, Stance = add(Stance, StanceCharge), JumpCharge = dipPose
--   + addRaw(Approach)) -> shuffleLegs (footSpacing, shuffleFeetStep, shuffle, addRaw) -> idleBreath (idleBreathLayer,
--   addRaw) -> the one-shot (footPlant of the hold, sampleOneShot = activeKeys + keyLayer (exaggerate) + sampleKeys)
--   -> the additive one-shot (sampleOneShot, addRaw) -> flight drift (flightDrift, addRaw) -> footPlant -> clampPose
--   -> lookAt + the Neck clone -> sprint lean (scale) -> st.output (add(pose, drift, -1)) -> writeJoints (toCFrame per
--   joint, base:Lerp, the lean's toCFrame).
-- It leaves out the Instance side: attribute reads, Motor6D Transform reads and writes, and Studio attributes. The
-- write base is CFrame.identity (BodyAnimator's "identity" mode). `holdTarget`'s branches are picked by a per-character
-- state script, not by NetPose.
--
-- Script: each character cycles through SEGMENTS, starting at its own offset so the 12 characters are spread across
-- every state at once:
--   run (Ready hold, 16 studs/s, shuffle + breath + sprint lean), receive (Stance + Receive), set (SetReady + Set),
--   dip (JumpCharge with approach), spike (airborne flight + Spike, slerped, flight drift), block (airborne Block +
--   BlockPress additive), land (Landing one-shot, grounded), idle (Ready at 0 speed, breath).
--
-- Caveats (quote them with the numbers):
--   * Lune runs on the coder's PC. Vector3 / Vector2 / CFrame are @lune/roblox userdata here, so each one allocates.
--     In Roblox, Vector3 is a native vector and doesn't. KB therefore overstates Roblox's heap growth; the table
--     share is the same.
--   * Heap growth per call is a lower bound (an incremental GC step inside a call shows up as a negative delta).
--   * Tune.get is called the way BodyAnimator calls it, including the interpolated `Anim.OneShots.{name}.Duration` key.
local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local PoseRefT139 = require("./PoseRefT139")
local PoseRefLegs = require("./PoseRefLegs")
local PoseRefCFrame = require("./PoseRefCFrame")
local Tune = require("../src/shared/Tune")

type Pose = PoseMath.Pose
type Layer = { pose: Pose, w: number }
type Shot = {
	name: string,
	def: any,
	start: number,
	from: Layer,
	mirror: boolean?,
	pin: PoseMath.FeetReach?, -- T-181 part 3
}

local ANIM = Config.Anim
local PoseBench = {}

local POSES: { [string]: Pose } = {}
for name, def in (ANIM.Poses :: any) :: { [string]: Pose } do
	POSES[name] = PoseMath.expand(def)
end
local FLIGHT: PoseMath.FlightPoses =
	{ rise = POSES.FlightRise, hang = POSES.Airborne, fall = POSES.FlightFall }
local SPIKE_SLERP: { [string]: boolean }? = (ANIM.OneShots :: any).Spike.Slerp
local EMPTY: PoseMath.JointPose = table.freeze({}) :: any
local NONE: Layer = { pose = {}, w = 0 }
-- R-177: true while `run({ reference = true })` runs the pre-T-139 (b) / (c) chain (no hold memo, the Neck clone back).
local referenceChain = false
local HIP_HALF_WIDTH = 0.5
local THIGH, SHIN = 1.2, 1.3
local GROUNDED = { Ready = true, Stance = true, SetReady = true, JumpCharge = true }
local SHUFFLE = { Ready = true, Stance = true, SetReady = true }
local BREATH_AMP = { Ready = 0.5, Stance = 0.5, SetReady = 0.5 }

export type Segment = {
	name: string,
	len: number, -- seconds
	hold: string, -- Ready / Stance / SetReady / JumpCharge / Airborne / Block
	airborne: boolean,
	speed: number,
	shot: string?, -- a full one-shot started on the segment's first frame
	additive: string?, -- an additive one-shot started on the segment's first frame
}

PoseBench.SEGMENTS = {
	{ name = "run", len = 1.2, hold = "Ready", airborne = false, speed = 16 },
	{ name = "receive", len = 0.9, hold = "Stance", airborne = false, speed = 3, shot = "Receive" },
	{ name = "set", len = 0.8, hold = "SetReady", airborne = false, speed = 1, shot = "Set" },
	{ name = "dip", len = 0.4, hold = "JumpCharge", airborne = false, speed = 12 },
	{ name = "spike", len = 0.9, hold = "Airborne", airborne = true, speed = 6, shot = "Spike" },
	{ name = "land", len = 0.6, hold = "Ready", airborne = false, speed = 2, shot = "Landing" },
	{ name = "block", len = 0.8, hold = "Block", airborne = true, speed = 0, additive = "BlockPress" },
	{ name = "idle", len = 1.0, hold = "Ready", airborne = false, speed = 0 },
} :: { Segment }

export type Char = {
	index: number,
	segment: number,
	segStart: number,
	holdName: string,
	holdFrom: Layer,
	holdMemo: PoseMath.LerpMemo,
	holdSwitch: number,
	hold: Layer,
	output: Layer,
	oneShot: Shot?,
	additive: Shot?,
	shuffleW: number,
	shufflePhase: number,
	shuffleFeet: PoseMath.ShuffleFeet?,
	breathPhase: number,
	breathAmp: number,
	flightAmp: number,
	flightStart: number,
	wasAirborne: boolean,
	lookPitch: number,
	lookYaw: number,
	airStart: number,
}

local function cycleLength(): number
	local total = 0
	for _, s in PoseBench.SEGMENTS do
		total += s.len
	end
	return total
end

function PoseBench.newChar(index: number, count: number): Char
	return {
		index = index,
		segment = 0,
		segStart = -(index - 1) / count * cycleLength(), -- spread the cast across the cycle
		holdName = "None",
		holdFrom = NONE,
		holdMemo = PoseMath.newLerpMemo(),
		holdSwitch = 0,
		hold = NONE,
		output = NONE,
		oneShot = nil,
		additive = nil,
		shuffleW = 0,
		shufflePhase = 0,
		shuffleFeet = nil,
		breathPhase = PoseMath.breathPhaseOffset(tostring(index)),
		breathAmp = 0,
		flightAmp = 0,
		flightStart = 0,
		wasAirborne = false,
		lookPitch = 0,
		lookYaw = 0,
		airStart = 0,
	}
end

-- The segment at time `now` (advances ch.segment / segStart; returns true on the segment's first frame).
local function segmentAt(ch: Char, now: number): (Segment, boolean)
	local segs = PoseBench.SEGMENTS
	if ch.segment == 0 then
		-- place the character in its cycle by the negative start offset
		local t = -ch.segStart
		local i = 1
		while t >= segs[i].len do
			t -= segs[i].len
			i = i % #segs + 1
		end
		ch.segment = i
		ch.segStart = now - t
		return segs[i], true
	end
	local seg = segs[ch.segment]
	if now - ch.segStart >= seg.len then
		ch.segStart += seg.len
		ch.segment = ch.segment % #segs + 1
		return segs[ch.segment], true
	end
	return seg, false
end

local function lerpLayer(a: Layer, b: Layer, k: number, memo: PoseMath.LerpMemo): Layer
	local pa = if a.w <= 0 then b.pose else a.pose
	local pb = if b.w <= 0 then a.pose else b.pose
	local pose = if referenceChain
		then PoseMath.lerpPose(pa, pb, k)
		else PoseMath.lerpPoseMemo(memo, pa, pb, k)
	return { pose = pose, w = a.w + (b.w - a.w) * k }
end

local function keyLayer(key: string, shot: Shot, hold: Layer): Layer
	if key == "@from" then
		return shot.from
	elseif key == "@hold" then
		return hold
	elseif key == "@zero" then
		return { pose = {}, w = 1 }
	end
	local pose = POSES[key]
	local scaled = if shot.def.Exaggerate then shot.def.Exaggerate[key] else nil
	if scaled and pose then
		pose = PoseMath.exaggerate(POSES[scaled.from] or {}, pose, Tune.get(scaled.tune))
	end
	return { pose = pose or {}, w = 1 }
end

local function fastSpeeds(def: any): { [string]: number }?
	local fast = def.FastJoints
	if not fast then
		return nil
	end
	local out: { [string]: number } = {}
	for name, tune in fast do
		out[name] = Tune.get(tune)
	end
	return out
end

local function sampleOneShot(shot: Shot, hold: Layer, now: number): Layer?
	local def = shot.def
	local keys = PoseMath.activeKeys(def.Keys, def.Exaggerate, function(tune: string): number
		return Tune.get(tune)
	end)
	local t = (now - shot.start)
		* def.Duration
		/ math.max(Tune.get(`Anim.OneShots.{shot.name}.Duration`), 1e-3)
	if t >= keys[#keys].t then
		return nil
	end
	local layers: { Layer } = {}
	for i, k in keys do
		layers[i] = keyLayer(k.pose, shot, hold)
	end
	local poseKeys: { PoseMath.Key } = {}
	for i, layer in layers do
		local pose = layer.pose
		if layer.w <= 0 then
			for d = 1, #layers do
				local other = layers[i + d] or layers[i - d]
				if other and other.w > 0 then
					pose = other.pose
					break
				end
			end
		end
		poseKeys[i] = { t = keys[i].t, pose = pose, easing = keys[i].Easing }
	end
	local w = layers[#layers].w
	for i = 2, #keys do
		if t < keys[i].t then
			local u =
				PoseMath.ease(keys[i].Easing or def.Easing, (t - keys[i - 1].t) / (keys[i].t - keys[i - 1].t))
			w = layers[i - 1].w + (layers[i].w - layers[i - 1].w) * u
			break
		end
	end
	local pose = if def.Spline
		then PoseMath.sampleSpline(poseKeys, t, def.Spline)
		else PoseMath.sampleKeys(
			poseKeys,
			t,
			def.Delays,
			def.Easing,
			def.Ends,
			def.Slerp,
			fastSpeeds(def),
			def.FastJointsScaleDelays,
			PoseMath.keyTimeOf(keys, def.FastUntil)
		)
	if shot.pin then
		pose = PoseMath.pinFeet(pose, shot.pin, PoseMath.pinWeight(keys, t, def.Easing)) -- T-181 part 3
	end
	return { pose = pose, w = w }
end

local function holdTarget(seg: Segment, ch: Char, now: number): (string, Layer, boolean)
	if seg.hold == "Airborne" then
		local vy = 20 - 60 * (now - ch.airStart)
		return "Airborne",
			{ pose = PoseMath.flightPose(FLIGHT, vy, Tune.get("Anim.Flight.FullVy")), w = 1 },
			false
	elseif seg.hold == "Stance" then
		return "Stance", { pose = PoseMath.add(POSES.Stance, POSES.StanceCharge, 0.4), w = 1 }, false
	elseif seg.hold == "JumpCharge" then
		local depth = ANIM.DipMinScale + (1 - ANIM.DipMinScale) * 0.6
		return "JumpCharge",
			{ pose = PoseMath.addRaw(PoseMath.dipPose(POSES.Dip, depth), POSES.Approach), w = 1 },
			false
	elseif seg.hold == "Block" then
		return "Block", { pose = POSES.Block, w = 1 }, false
	end
	return seg.hold, { pose = POSES[seg.hold], w = 1 - math.min(seg.speed, 15) / 30 }, false
end

local function shuffleLegs(ch: Char, hold: Layer, holdBase: string, seg: Segment, dt: number): Layer
	local params: PoseMath.ShuffleParams = {
		CycleLength = Tune.get("Anim.Shuffle.CycleLength"),
		StanceFraction = Tune.get("Anim.Shuffle.StanceFraction"),
		SideStanceFraction = Tune.get("Anim.Shuffle.SideStanceFraction"),
		KneeLift = Tune.get("Anim.Shuffle.KneeLift"),
		RootBob = Tune.get("Anim.Shuffle.RootBob"),
	}
	local target = if not seg.airborne and SHUFFLE[holdBase]
		then PoseMath.shuffleWeight(seg.speed, Tune.get("Anim.Shuffle.FadeSpeed"))
		else 0
	ch.shuffleW = if seg.airborne or not GROUNDED[holdBase]
		then 0
		else PoseMath.settle(ch.shuffleW, target, dt, Tune.get("Anim.Shuffle.SettleTime"))
	local drive = PoseMath.shuffleDrive(seg.speed, ch.shuffleW, Tune.get("Anim.Shuffle.FadeSpeed")) -- A-154, as BodyAnimator
	ch.shufflePhase = PoseMath.shufflePhase(ch.shufflePhase, seg.speed * drive, dt, params.CycleLength)
	if ch.shuffleW <= 0 then
		ch.shuffleFeet = nil
		return hold
	end
	local width = PoseMath.footSpacing(hold.pose, HIP_HALF_WIDTH, THIGH, SHIN)
	ch.shuffleFeet = PoseMath.shuffleFeetStep(
		ch.shuffleFeet,
		ch.shufflePhase,
		0.8,
		0.6,
		seg.speed * dt * drive * 0.8,
		seg.speed * dt * drive * 0.6,
		0.002,
		width,
		params,
		{ hold = hold.pose, thigh = THIGH, shin = SHIN, weight = ch.shuffleW }, -- A-139, as BodyAnimator
		PoseMath.holdFeet(hold.pose, HIP_HALF_WIDTH, THIGH, SHIN) -- R-023 fix 1, as BodyAnimator
	)
	local delta = PoseMath.shuffle(
		hold.pose,
		ch.shuffleFeet :: PoseMath.ShuffleFeet,
		ch.shufflePhase,
		0.6,
		ch.shuffleW,
		THIGH,
		SHIN,
		params
	)
	return { pose = PoseMath.addRaw(hold.pose, delta), w = hold.w }
end

local function idleBreath(ch: Char, hold: Layer, holdBase: string, seg: Segment, dt: number): Layer
	local rate =
		PoseMath.idleBreathRate(1, Tune.get("Anim.IdleBreath.Rate"), Tune.get("Anim.IdleBreath.TiredRate"))
	ch.breathPhase = PoseMath.advanceBreathPhase(ch.breathPhase, rate, dt)
	local target = BREATH_AMP[holdBase] or 0
	ch.breathAmp = if seg.airborne
		then 0
		else PoseMath.settle(ch.breathAmp, target, dt, Tune.get("Anim.BlendIn"))
	if ch.breathAmp <= 0 or hold.w <= 0 then
		return hold
	end
	local delta = PoseMath.idleBreathLayer(hold.pose, ch.breathPhase, rate, ch.breathAmp, THIGH, SHIN, {
		Inhale = Tune.get("Anim.IdleBreath.Inhale"),
		WaistLift = Tune.get("Anim.IdleBreath.WaistLift"),
		WaistRise = Tune.get("Anim.IdleBreath.WaistRise"),
		NeckLift = Tune.get("Anim.IdleBreath.NeckLift"),
		Shrug = Tune.get("Anim.IdleBreath.Shrug"),
		LegRise = Tune.get("Anim.IdleBreath.LegRise"),
		ArmFlare = Tune.get("Anim.IdleBreath.ArmFlare"),
		ArmLag = Tune.get("Anim.IdleBreath.ArmLag"),
	})
	return { pose = PoseMath.addRaw(hold.pose, delta), w = hold.w }
end

-- writeJoints' maths with the identity base: the written CFrame per joint.
local function writeJoints(layer: Layer, lean: Pose?, out: { [string]: CFrame })
	for _, name in PoseMath.Joints do
		local addJ = if lean then lean[name] else nil
		if layer.w <= 0 and not addJ then
			out[name] = nil
			continue
		end
		local final = if layer.w > 0
			then CFrame.identity:Lerp(
				PoseMath.toCFrame(name, layer.pose[name] or EMPTY),
				math.clamp(layer.w, 0, 1)
			)
			else CFrame.identity
		if addJ then
			final *= PoseMath.toCFrame(name, addJ)
		end
		out[name] = final
	end
end

-- One character, one frame. `written` receives the joint CFrames.
function PoseBench.stepPure(
	ch: Char,
	now: number,
	dt: number,
	ballPos: Vector3,
	written: { [string]: CFrame }
)
	local seg, first = segmentAt(ch, now)
	local airborne = seg.airborne
	if first then
		if airborne then
			ch.airStart = now
		end
		if seg.shot then
			local def = ANIM.OneShots[seg.shot]
			local shot: Shot = { name = seg.shot, def = def, start = now, from = ch.output }
			-- T-181 part 3: as BodyAnimator.startOneShot, a PinFeet shot from a planted hold pins the ankles
			if def.PinFeet and not airborne and GROUNDED[ch.holdName] then
				shot.pin = PoseMath.feetPin(
					ch.output.pose,
					Tune.get("Anim.FootPin.Reach"),
					HIP_HALF_WIDTH,
					THIGH,
					SHIN
				)
			end
			ch.oneShot = shot
		end
		if seg.additive then
			ch.additive =
				{ name = seg.additive, def = ANIM.OneShots[seg.additive], start = now, from = ch.output }
		end
	end
	local name, target, cocking = holdTarget(seg, ch, now)
	if name ~= ch.holdName then
		ch.holdFrom = ch.hold
		ch.holdSwitch = now
		ch.holdName = name
	end
	local k = PoseMath.ease("QuadOut", (now - ch.holdSwitch) / math.max(Tune.get("Anim.BlendIn"), 1e-3))
	local hold = lerpLayer(ch.holdFrom, target, k, ch.holdMemo)
	hold = shuffleLegs(ch, hold, name, seg, dt)
	hold = idleBreath(ch, hold, name, seg, dt)
	ch.hold = hold

	local out = hold
	local footPlant = not airborne and GROUNDED[name] == true
	local footLevel = false
	local shot = ch.oneShot
	if shot then
		local holdOut = if footPlant then { pose = PoseMath.footPlant(hold.pose), w = hold.w } else hold
		local sampled = sampleOneShot(shot, holdOut, now)
		if sampled then
			out = sampled
			footPlant = not airborne and shot.def.FootPlant == true
			footLevel = not airborne and shot.def.FootPlant == false
			cocking = cocking or shot.def.Cocking == true
		else
			ch.oneShot = nil
		end
	end
	local add = ch.additive
	if add then
		local delta = sampleOneShot(add, hold, now)
		if delta then
			out = { pose = PoseMath.addRaw(out.pose, delta.pose), w = out.w }
		else
			ch.additive = nil
		end
	end

	local pose = out.pose
	if airborne and not ch.wasAirborne then
		ch.flightStart = now
	end
	ch.wasAirborne = airborne
	ch.flightAmp = PoseMath.settle(ch.flightAmp, if airborne then 1 else 0, dt, Tune.get("Anim.Flight.Blend"))
	local drift: Pose? = nil
	if ch.flightAmp > 0 or airborne then
		drift = PoseMath.flightDrift(
			now - ch.flightStart,
			0.3 * ch.index,
			ch.flightAmp,
			if airborne then 1 else ch.flightAmp,
			{
				Amp = Tune.get("Anim.Flight.Amp"),
				Rate = Tune.get("Anim.Flight.Rate"),
				HingeRate = Tune.get("Anim.Flight.HingeRate"),
				HingeMax = Tune.get("Anim.Flight.HingeMax"),
			}
		)
		pose = PoseMath.addRaw(pose, drift :: Pose)
	end
	if footPlant then
		pose = PoseMath.footPlant(pose)
	elseif footLevel then
		pose = PoseMath.footPlant(pose, true)
	end
	pose = PoseMath.clampPose(pose, cocking, nil)

	local neck: PoseMath.JointPose = pose.Neck or EMPTY
	local basePitch, baseYaw = neck.pitch or 0, neck.yaw or 0
	local rootJ: PoseMath.JointPose = pose.Root or EMPTY
	local waistJ: PoseMath.JointPose = pose.Waist or EMPTY
	local wantPitch, wantYaw = PoseMath.lookAt(
		ballPos - Vector3.new(0, 1.5, 0),
		(rootJ.pitch or 0) + (waistJ.pitch or 0),
		(rootJ.yaw or 0) + (waistJ.yaw or 0),
		basePitch,
		baseYaw,
		ANIM.LookWeight
	)
	local alpha = 1 - math.exp(-Tune.get("Anim.LookRate") * dt)
	ch.lookPitch += (wantPitch - ch.lookPitch) * alpha
	ch.lookYaw += (wantYaw - ch.lookYaw) * alpha
	if referenceChain then
		pose = table.clone(pose) -- the pre-(b) Neck clone (the old clampPose could hand back its input)
	end
	pose.Neck = { pitch = ch.lookPitch, yaw = ch.lookYaw, roll = neck.roll }

	local sprintW = if airborne
		then 0
		else PoseMath.sprintWeight(
			seg.speed,
			Tune.get("Movement.WalkSpeed"),
			Tune.get("Movement.SprintSpeed")
		)
	local lean = if sprintW > 0 then PoseMath.scale(POSES.Sprint, sprintW) else nil

	ch.output = { pose = if drift then PoseMath.add(pose, drift, -1) else pose, w = out.w }
	writeJoints({ pose = pose, w = out.w }, lean, written)
end

-- Every written CFrame component summed with a per-joint / per-character weight (order-independent per frame, but a
-- moved value anywhere changes it).
function PoseBench.digestFrame(acc: number, ci: number, written: { [string]: CFrame }): number
	for ji, name in PoseMath.Joints do
		local cf = written[name]
		if cf then
			local c = { cf:GetComponents() }
			for k, v in c do
				acc += v * (ci * 131 + ji * 17 + k)
			end
		end
	end
	return acc
end

export type RunOptions = {
	chars: number,
	frames: number,
	fps: number,
	frameHook: ((frame: number) -> ())?, -- called after each frame (the bench closes its frame tally here)
	keepWritten: boolean?, -- keep every character's written CFrames per frame (the step 2 row compares them)
	-- R-177: run the pre-T-139 (b) / (c) chain: tests/PoseRefT139's clampPose / add / lerpJoint in PoseMath's place,
	-- plain lerpPose for the hold blend, and the Neck clone. The same-process reference for the bit-identical row.
	reference: boolean?,
	-- A-134: run the CFrame leg maths (tests/PoseRefLegs' footPlant / legVector / legIK / footSpacing in PoseMath's place),
	-- the same-process reference for the plain-number legs' tolerance row. Combines with `reference`.
	legsReference: boolean?,
	-- T-139 step 3: run the old CFrame.Angles toCFrame (tests/PoseRefCFrame) in PoseMath's place, the same-process
	-- reference for the one-CFrame toCFrame's tolerance row. Combines with the other two.
	cframeReference: boolean?,
}
export type RunResult = {
	digest: number,
	frameMs: { number },
	frameKb: { number },
	written: { { { [string]: CFrame } } }?, -- [frame][char]
	segments: { [string]: number }, -- character-frames per segment name
	shots: { [string]: number }, -- character-frames with that one-shot (or additive) still running after the step
}

local REFERENCE_SWAPS = { "clampPose", "add", "lerpJoint" }
local LEGS_SWAPS = { "footPlant", "legVector", "legIK", "footSpacing" }

function PoseBench.run(o: RunOptions): RunResult
	if o.cframeReference then
		local pm = PoseMath :: any
		local saved = pm.toCFrame
		pm.toCFrame = PoseRefCFrame.toCFrame
		local inner = table.clone(o)
		inner.cframeReference = nil
		local ok, result = pcall(PoseBench.run, inner)
		pm.toCFrame = saved
		if not ok then
			error(result, 0)
		end
		return result
	end
	if o.legsReference then
		local pm = PoseMath :: any
		local saved: { [string]: any } = {}
		for _, name in LEGS_SWAPS do
			saved[name] = pm[name]
			pm[name] = (PoseRefLegs :: any)[name]
		end
		local inner = table.clone(o)
		inner.legsReference = nil
		local ok, result = pcall(PoseBench.run, inner)
		for name, fn in saved do
			pm[name] = fn
		end
		if not ok then
			error(result, 0)
		end
		return result
	end
	if o.reference and not referenceChain then
		local pm = PoseMath :: any
		local saved: { [string]: any } = {}
		for _, name in REFERENCE_SWAPS do
			saved[name] = pm[name]
			pm[name] = (PoseRefT139 :: any)[name]
		end
		referenceChain = true
		local ok, result = pcall(PoseBench.run, o)
		referenceChain = false
		for name, fn in saved do
			pm[name] = fn
		end
		if not ok then
			error(result, 0)
		end
		return result
	end
	local cast: { Char } = {}
	for i = 1, o.chars do
		cast[i] = PoseBench.newChar(i, o.chars)
	end
	local dt = 1 / o.fps
	local digest = 0
	local frameMs, frameKb = {}, {}
	local all: { { { [string]: CFrame } } }? = if o.keepWritten then {} else nil
	local segments: { [string]: number } = {}
	local shots: { [string]: number } = {}
	for f = 1, o.frames do
		local now = 100 + f * dt
		local ball = Vector3.new(math.sin(f * 0.05) * 8, 6 + math.cos(f * 0.03) * 4, -6)
		local perChar: { { [string]: CFrame } } = {}
		local k0 = gcinfo()
		local t0 = os.clock()
		for i, ch in cast do
			local written = {}
			PoseBench.stepPure(ch, now, dt, ball, written)
			perChar[i] = written
		end
		local ms = (os.clock() - t0) * 1000
		table.insert(frameMs, ms)
		table.insert(frameKb, gcinfo() - k0)
		for i, written in perChar do
			digest = PoseBench.digestFrame(digest, i, written)
			local ch = cast[i]
			local seg = PoseBench.SEGMENTS[ch.segment].name
			segments[seg] = (segments[seg] or 0) + 1
			local full, additive = ch.oneShot, ch.additive
			if full then
				shots[full.name] = (shots[full.name] or 0) + 1
			end
			if additive then
				shots[additive.name] = (shots[additive.name] or 0) + 1
			end
		end
		if all then
			all[f] = perChar
		end
		if o.frameHook then
			o.frameHook(f)
		end
	end
	return {
		digest = digest,
		frameMs = frameMs,
		frameKb = frameKb,
		written = all,
		segments = segments,
		shots = shots,
	}
end

-- The largest |component difference| between two runs' written CFrames (keepWritten), and the first frame / char /
-- joint where they differ (or where one run wrote a joint the other didn't: math.huge). Step 2's bit-identical row.
function PoseBench.maxDiff(
	a: { { { [string]: CFrame } } },
	b: { { { [string]: CFrame } } }
): (number, string?)
	local worst, where = 0, nil :: string?
	assert(#a == #b, "PoseBench.maxDiff: frame counts differ")
	for f, chars in a do
		for c, joints in chars do
			local other = b[f][c]
			for _, name in PoseMath.Joints do
				local x, y = joints[name], other[name]
				local d = 0
				if (x == nil) ~= (y == nil) then
					d = math.huge
				elseif x and y then
					local cx, cy = { x:GetComponents() }, { y:GetComponents() }
					for k = 1, 12 do
						d = math.max(d, math.abs(cx[k] - cy[k]))
					end
				end
				if d > worst then
					worst = d
					where = `frame {f} char {c} {name}`
				end
			end
		end
	end
	return worst, where
end

-- The PoseMath functions the bench wraps (every one stepCharacter's chain reaches).
PoseBench.WRAPPED = {
	"lerpPose",
	"lerpJoint",
	"slerpJoint",
	"addRaw",
	"add",
	"scale",
	"exaggerate",
	"activeKeys",
	"sampleKeys",
	"sampleSpline",
	"footPlant",
	"clampPose",
	"clampJoint",
	"lookAt",
	"flightPose",
	"flightDrift",
	"dipPose",
	"footSpacing",
	"shuffleFeetStep",
	"shuffle",
	"legIK",
	"legVector",
	"idleBreathLayer",
	"feetPin",
	"anklePoints",
	"pinWeight",
	"pinFeet",
	"toCFrame",
	"ease",
}

-- Swap the named PoseMath functions for `wrapper(name, fn)`'s result; returns the undo.
function PoseBench.wrapPoseMath(wrapper: (string, any) -> any): () -> ()
	local saved: { [string]: any } = {}
	local pm = PoseMath :: any
	for _, name in PoseBench.WRAPPED do
		local fn = pm[name]
		assert(type(fn) == "function", `PoseBench: PoseMath.{name} is not a function`)
		saved[name] = fn
		pm[name] = wrapper(name, fn)
	end
	return function()
		for name, fn in saved do
			pm[name] = fn
		end
	end
end

return PoseBench
