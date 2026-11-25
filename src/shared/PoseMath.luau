--!strict
-- PoseMath (T-044): pure maths for the procedural body animations (BodyAnimator writes the result into the R15
-- Motor6D.Transform of every character). No Instance access, so it loads in Lune.
--
-- A pose is a table of R15 joint name -> JointPose { pitch, yaw, roll (degrees), offset (studs, Root only) }.
-- Values use the anatomical sheet convention of docs/ANIMATION_RESEARCH.md §0 / §10:
--   pitch + = forward / up for shoulders, elbows, hips, wrists; knee - = bend; ankle + = toes up; Waist / Root - = lean
--   forward; Neck + = look up.
--   roll + = outward (abduction), yaw + = external rotation, both MIRRORED per side (toCFrame maps the sign per side).
--   Root / Waist / Neck yaw + = turn to the character's left, roll + = tilt to the character's right.
-- Pose definitions in Config.Anim may use the pair names ("Shoulders", "Elbows", ...) for both sides; a side's own
-- name ("LeftHip") overrides the pair value for that side (expand).
--
-- Joint limits (§8): clampJoint / clampPose clamp every axis to the range-of-motion table; hinge joints (elbows,
-- knees) and axes the table does not list are clamped to 0 (they don't move that way). Root has no clamp.
-- Kinetic chain (§9): sampleKeys evaluates each joint on its own clock (t - delay of the joint, or the jointTime warp
-- when the one-shot gives the joint an end time), so one-shots run proximal -> distal (pushes) or distal -> proximal
-- (landings) and land on the §9 windows.
-- Synergy layers (§11): footPlant (rule 1, grounded feet level in pitch and roll; keepPitch = roll only); knees over toes (rule 2) is the Euler order in
-- toCFrame (yaw, then roll, then pitch, so the knee bends in the foot's plane); lookAt (rule 5, head on the ball).

local PoseMath = {}

export type JointPose = {
	pitch: number?,
	yaw: number?,
	roll: number?,
	offset: Vector3?,
}

export type Pose = { [string]: JointPose }

export type Key = { t: number, pose: Pose }

export type Range = { min: number, max: number }
export type Limit = { pitch: Range?, yaw: Range?, roll: Range? }

PoseMath.Joints = table.freeze({
	"Root",
	"Waist",
	"Neck",
	"LeftShoulder",
	"RightShoulder",
	"LeftElbow",
	"RightElbow",
	"LeftWrist",
	"RightWrist",
	"LeftHip",
	"RightHip",
	"LeftKnee",
	"RightKnee",
	"LeftAnkle",
	"RightAnkle",
})

local isJoint: { [string]: boolean } = {}
for _, name in PoseMath.Joints do
	isJoint[name] = true
end

PoseMath.Pairs = table.freeze({
	Shoulders = { "LeftShoulder", "RightShoulder" },
	Elbows = { "LeftElbow", "RightElbow" },
	Wrists = { "LeftWrist", "RightWrist" },
	Hips = { "LeftHip", "RightHip" },
	Knees = { "LeftKnee", "RightKnee" },
	Ankles = { "LeftAnkle", "RightAnkle" },
})

-- Joint -> its pair name ("LeftKnee" -> "Knees"); single joints map to themselves.
local groupOf: { [string]: string } = {}
for _, name in PoseMath.Joints do
	groupOf[name] = name
end
for pair, sides in PoseMath.Pairs :: { [string]: { string } } do
	for _, side in sides do
		groupOf[side] = pair
	end
end

-- §8 game clamps (clinical ROM + 10°), anatomical convention, per joint kind. Missing axis = no motion (0).
local function r(min: number, max: number): Range
	return table.freeze({ min = min, max = max })
end
local SHOULDER: Limit = table.freeze({ pitch = r(-70, 180), roll = r(-40, 180), yaw = r(-80, 100) })
local ELBOW: Limit = table.freeze({ pitch = r(0, 150) })
local WRIST: Limit = table.freeze({ pitch = r(-80, 80), roll = r(-30, 40) })
local HIP: Limit = table.freeze({ pitch = r(-30, 130), roll = r(-30, 50), yaw = r(-55, 55) })
local KNEE: Limit = table.freeze({ pitch = r(-145, 0) })
-- T-046 pass 2: roll +-30 (inversion / eversion, clinically ~35 / ~20) so footPlant can keep an abducted leg's foot level;
-- §8 lists the ankle pitch only, and an axis without a range clamps to 0.
local ANKLE: Limit = table.freeze({ pitch = r(-60, 30), roll = r(-30, 30) })
local limits: { [string]: Limit } = {
	Waist = table.freeze({ pitch = r(-100, 40), roll = r(-40, 40), yaw = r(-40, 40) }),
	Neck = table.freeze({ pitch = r(-55, 55), yaw = r(-90, 90), roll = r(-55, 55) }),
	LeftShoulder = SHOULDER,
	RightShoulder = SHOULDER,
	LeftElbow = ELBOW,
	RightElbow = ELBOW,
	LeftWrist = WRIST,
	RightWrist = WRIST,
	LeftHip = HIP,
	RightHip = HIP,
	LeftKnee = KNEE,
	RightKnee = KNEE,
	LeftAnkle = ANKLE,
	RightAnkle = ANKLE,
}
PoseMath.Limits = table.freeze(limits)
-- §8 exception: spike / serve cocking may rotate the shoulder externally up to this (yaw).
PoseMath.COCKING_SHOULDER_YAW_MAX = 140

-- Is `name` an R15 joint (Motor6D) name this module animates?
function PoseMath.isJoint(name: string): boolean
	return isJoint[name] == true
end

-- The pair group of a joint ("RightElbow" -> "Elbows"), or the joint itself (Waist, Neck, Root).
function PoseMath.groupOf(name: string): string?
	return groupOf[name]
end

-- A pose definition (pair names allowed) -> a pose keyed by R15 joint names only. Pair values are copied to both
-- sides first, then side-specific entries override. Unknown names raise (catches typos in Config).
function PoseMath.expand(def: Pose): Pose
	local out: Pose = {}
	for name, jp in def do
		local sides = (PoseMath.Pairs :: any)[name]
		if sides then
			for _, side in sides do
				if def[side] == nil then
					out[side] = jp
				end
			end
		else
			assert(isJoint[name], `PoseMath: unknown joint {name}`)
			out[name] = jp
		end
	end
	return out
end

local function clampAxis(value: number?, range: Range?): (number?, boolean)
	if value == nil then
		return nil, false
	end
	if not range then
		return 0, value ~= 0
	end
	local c = math.clamp(value, range.min, range.max)
	return c, c ~= value
end

-- Clamp one joint to its §8 range. Returns the clamped joint and whether anything was clamped. `cocking` allows the
-- spike/serve external-rotation exception on the shoulders.
function PoseMath.clampJoint(name: string, jp: JointPose, cocking: boolean?): (JointPose, boolean)
	local limit = PoseMath.Limits[name]
	if not limit then
		return jp, false -- Root: no clamp
	end
	local yawRange = limit.yaw
	if cocking and yawRange and (name == "LeftShoulder" or name == "RightShoulder") then
		yawRange = r(yawRange.min, PoseMath.COCKING_SHOULDER_YAW_MAX)
	end
	local pitch, a = clampAxis(jp.pitch, limit.pitch)
	local yaw, b = clampAxis(jp.yaw, yawRange)
	local roll, c = clampAxis(jp.roll, limit.roll)
	return { pitch = pitch, yaw = yaw, roll = roll, offset = jp.offset }, a or b or c
end

-- Clamp every joint of a pose. Returns the new pose and the list of clamped joint names (for T-046's report).
function PoseMath.clampPose(pose: Pose, cocking: boolean?): (Pose, { string })
	local out: Pose = {}
	local clamped = {}
	for name, jp in pose do
		local c, hit = PoseMath.clampJoint(name, jp, cocking)
		out[name] = c
		if hit then
			table.insert(clamped, name)
		end
	end
	table.sort(clamped)
	return out, clamped
end

local function lerpNumber(a: number?, b: number?, t: number): number?
	if a == nil and b == nil then
		return nil
	end
	local x, y = a or 0, b or 0
	return x + (y - x) * t
end

local function lerpOffset(a: Vector3?, b: Vector3?, t: number): Vector3?
	if a == nil and b == nil then
		return nil
	end
	local x, y = a or Vector3.zero, b or Vector3.zero
	return x:Lerp(y, t)
end

function PoseMath.lerpJoint(a: JointPose?, b: JointPose?, t: number): JointPose
	local x: JointPose = a or {}
	local y: JointPose = b or {}
	return {
		pitch = lerpNumber(x.pitch, y.pitch, t),
		yaw = lerpNumber(x.yaw, y.yaw, t),
		roll = lerpNumber(x.roll, y.roll, t),
		offset = lerpOffset(x.offset, y.offset, t),
	}
end

-- Interpolate two full poses (a joint missing from one side counts as 0 there). t is not clamped (BackOut overshoots).
-- R-018 `slerp`: joints named there rotate along the shortest arc (slerpJoint) instead of straight Euler lerp.
function PoseMath.lerpPose(a: Pose, b: Pose, t: number, slerp: { [string]: boolean }?): Pose
	local out: Pose = {}
	for name, jp in a do
		out[name] = if slerp and slerp[name]
			then PoseMath.slerpJoint(name, jp, b[name], t, true)
			else PoseMath.lerpJoint(jp, b[name], t)
	end
	for name, jp in b do
		if out[name] == nil then
			out[name] = if slerp and slerp[name]
				then PoseMath.slerpJoint(name, nil, jp, t, true)
				else PoseMath.lerpJoint(nil, jp, t)
		end
	end
	return out
end

-- Layer `pose` over `base` with `weight` 0..1: joints `pose` names move toward it, every other joint keeps `base`.
function PoseMath.blend(base: Pose, pose: Pose, weight: number): Pose
	local out: Pose = table.clone(base)
	for name, jp in pose do
		out[name] = PoseMath.lerpJoint(base[name], jp, weight)
	end
	return out
end

-- Additive layer: base + delta x k, joint by joint (missing = 0).
function PoseMath.add(base: Pose, delta: Pose, k: number?): Pose
	return PoseMath.addRaw(base, PoseMath.scale(delta, k or 1))
end

-- base + delta (no weight), joint by joint.
function PoseMath.addRaw(base: Pose, delta: Pose): Pose
	local out: Pose = table.clone(base)
	for name, d in delta do
		local b: JointPose = base[name] or {}
		out[name] = {
			pitch = if b.pitch or d.pitch then (b.pitch or 0) + (d.pitch or 0) else nil,
			yaw = if b.yaw or d.yaw then (b.yaw or 0) + (d.yaw or 0) else nil,
			roll = if b.roll or d.roll then (b.roll or 0) + (d.roll or 0) else nil,
			offset = if b.offset or d.offset
				then (b.offset or Vector3.zero) + (d.offset or Vector3.zero)
				else nil,
		}
	end
	return out
end

-- Every angle and offset x k.
function PoseMath.scale(pose: Pose, k: number): Pose
	return PoseMath.lerpPose({}, pose, k)
end

-- Easing curves, f(0) = 0, f(1) = 1. Input is clamped to 0..1.
PoseMath.Easing = table.freeze({
	Linear = function(t: number): number
		return t
	end,
	QuadIn = function(t: number): number -- T-054: accelerating, like a fall
		return t * t
	end,
	QuadOut = function(t: number): number
		return 1 - (1 - t) * (1 - t)
	end,
	QuadInOut = function(t: number): number
		return if t < 0.5 then 2 * t * t else 1 - 2 * (1 - t) * (1 - t)
	end,
	BackOut = function(t: number): number
		local c1 = 1.70158
		local u = t - 1
		return 1 + (c1 + 1) * u * u * u + c1 * u * u
	end,
}) :: { [string]: (number) -> number }

function PoseMath.ease(name: string?, t: number): number
	local f = PoseMath.Easing[name or "QuadOut"] or PoseMath.Easing.QuadOut
	return f(math.clamp(t, 0, 1))
end

-- Sample one joint along `keys` (sorted by t) at time `t`, eased per segment.
-- `slerp` = rotate this joint along the shortest arc between keys (R-018, PoseMath.slerpJoint).
local function sampleJoint(
	keys: { Key },
	name: string,
	t: number,
	easing: string?,
	slerp: boolean?
): JointPose
	local first = keys[1]
	if t <= first.t then
		return PoseMath.lerpJoint(first.pose[name], first.pose[name], 0)
	end
	for i = 2, #keys do
		local k = keys[i]
		if t < k.t then
			local prev = keys[i - 1]
			local u = PoseMath.ease(easing, (t - prev.t) / (k.t - prev.t))
			if slerp then
				return PoseMath.slerpJoint(name, prev.pose[name], k.pose[name], u, true)
			end
			return PoseMath.lerpJoint(prev.pose[name], k.pose[name], u)
		end
	end
	local last = keys[#keys]
	return PoseMath.lerpJoint(last.pose[name], last.pose[name], 0)
end

-- §9 staggered one-shot: every joint named in any key is sampled at its own time t - delay, where the delay comes from
-- `delays[joint]`, else `delays[pair name]` ("Elbows"), else 0. Keys must be sorted by t.
-- T-046 `ends` (same lookup): the time the joint reaches the first key after the start (keys[2]). A joint with an end
-- runs its first segment over [delay, end] instead of [delay, delay + keys[2].t] and the rest over [end, last key t], so
-- a late-starting joint still lands on the §9 table's end time and every joint finishes together. An end at or before
-- the delay is ignored (plain shift). R-018 `slerp`: joints named there rotate along the shortest arc between keys.
function PoseMath.jointTime(keys: { Key }, t: number, delay: number, finish: number?): number
	if finish == nil or #keys < 2 or finish <= delay then
		return t - delay
	end
	local k1, last = keys[2].t, keys[#keys].t
	if t <= delay then
		return keys[1].t
	elseif t <= finish then
		return keys[1].t + (t - delay) / (finish - delay) * (k1 - keys[1].t)
	elseif finish >= last then
		return last
	end
	return k1 + (t - finish) / (last - finish) * (last - k1)
end

function PoseMath.sampleKeys(
	keys: { Key },
	t: number,
	delays: { [string]: number }?,
	easing: string?,
	ends: { [string]: number }?,
	slerp: { [string]: boolean }?
): Pose
	assert(#keys >= 1, "PoseMath.sampleKeys: no keys")
	local names: { [string]: boolean } = {}
	for _, k in keys do
		for name in k.pose do
			names[name] = true
		end
	end
	local out: Pose = {}
	for name in names do
		local d = 0
		if delays then
			d = delays[name] or delays[groupOf[name] or name] or 0
		end
		local e = if ends then ends[name] or ends[groupOf[name] or name] else nil
		out[name] = sampleJoint(
			keys,
			name,
			PoseMath.jointTime(keys, t, d, e),
			easing,
			slerp ~= nil and slerp[name] == true
		)
	end
	return out
end

-- §11 rule 1: the ankle that keeps a grounded foot level. T-046 pass 2: solved exactly from the leg chain, so hip roll /
-- yaw no longer tip the foot onto its inner edge (measured 4-8 deg in Ready / BlockReady / SetReady with the old
-- pitch-only -(Root + hip + knee)). u = world up in the shin's frame (Root x Hip x Knee rotations; the R15 joint frames
-- have identity orientation); the ankle's pitch-then-roll (toCFrame order, no yaw) brings the foot's up onto u:
-- pitch = atan2(u.Z, u.Y), roll = asin(-u.X) (mirrored per side). With no hip roll / yaw this is the old sum.
-- keepPitch (one-shots that rise onto the toes on purpose, FootPlant = false while grounded): keep the sheet's ankle
-- pitch p and only level the foot sideways: roll = atan(-u.X / (u.Y cos p + u.Z sin p)) (= the full plant's roll when
-- p is the planted pitch).
-- Returns a copy with both ankles set (any sheet ankle yaw is dropped: a planted foot doesn't twist).
function PoseMath.footPlant(pose: Pose, keepPitch: boolean?): Pose
	local out: Pose = table.clone(pose)
	local root = PoseMath.toCFrame("Root", pose.Root or {}).Rotation
	for _, side in { "Left", "Right" } do
		local chain = root
			* PoseMath.toCFrame(side .. "Hip", pose[side .. "Hip"] or {})
			* PoseMath.toCFrame(side .. "Knee", pose[side .. "Knee"] or {})
		local u = chain.Rotation:VectorToObjectSpace(Vector3.new(0, 1, 0))
		local rollSign = if side == "Left" then -1 else 1
		local ankleName = side .. "Ankle"
		local ankle: JointPose = table.clone(pose[ankleName] or {})
		local roll
		if keepPitch then
			local p = math.rad(ankle.pitch or 0)
			roll = math.deg(math.atan2(-u.X, u.Y * math.cos(p) + u.Z * math.sin(p)))
		else
			ankle.pitch = math.deg(math.atan2(u.Z, u.Y))
			roll = math.deg(math.asin(math.clamp(-u.X, -1, 1)))
		end
		roll *= rollSign
		ankle.roll = if math.abs(roll) < 1e-6 then nil else roll
		ankle.yaw = nil
		out[ankleName] = ankle
	end
	return out
end

-- §11 rule 5: Neck pitch / yaw (degrees) that turn the head toward `dir` (target - head, in the character's root
-- space: X right, Y up, -Z forward), given the trunk's own pitch / yaw (Root + Waist, sheet convention: forward lean
-- negative, left turn positive) and the pose's base neck values. `weight` 0..1 blends from the base to the full look.
-- Clamped to §8 (Neck pitch +-55, yaw +-90).
function PoseMath.lookAt(
	dir: Vector3,
	trunkPitch: number,
	trunkYaw: number,
	basePitch: number,
	baseYaw: number,
	weight: number
): (number, number)
	local horizontal = math.sqrt(dir.X * dir.X + dir.Z * dir.Z)
	if dir.Magnitude < 1e-6 then
		return basePitch, baseYaw
	end
	local elevation = math.deg(math.atan2(dir.Y, horizontal))
	local heading = math.deg(math.atan2(-dir.X, -dir.Z)) -- + = target to the left
	local pitch = basePitch + ((elevation - trunkPitch) - basePitch) * weight
	local yaw = baseYaw + ((heading - trunkYaw) - baseYaw) * weight
	local limit = PoseMath.Limits.Neck
	return math.clamp(pitch, (limit.pitch :: Range).min, (limit.pitch :: Range).max),
		math.clamp(yaw, (limit.yaw :: Range).min, (limit.yaw :: Range).max)
end

-- Per-side sign of roll / yaw: the sheet's roll + = outward and yaw + = external rotation are mirrored. In the R15
-- joint frame (identity orientation: X right, Y up, -Z forward) +Z rotation moves a hanging limb to +X (the right),
-- and external rotation of the right limb is a -Y rotation.
local function sideSigns(name: string): (number, number)
	if string.sub(name, 1, 4) == "Left" then
		return -1, 1
	elseif string.sub(name, 1, 5) == "Right" then
		return 1, -1
	end
	return 1, 1 -- Root / Waist / Neck: yaw + = left (+Y), roll used as-is
end

-- Joint value (sheet convention) -> Motor6D.Transform. Rotation order: yaw first, then roll, then pitch (all in the
-- parent joint frame), so a limb twists about its own long axis, then abducts, then flexes.
function PoseMath.toCFrame(name: string, jp: JointPose): CFrame
	local rollSign, yawSign = sideSigns(name)
	local pitch = math.rad(jp.pitch or 0)
	local yaw = math.rad((jp.yaw or 0) * yawSign)
	local roll = math.rad((jp.roll or 0) * rollSign)
	local rotation = CFrame.Angles(pitch, 0, 0) * CFrame.Angles(0, 0, roll) * CFrame.Angles(0, yaw, 0)
	local offset = jp.offset
	if offset then
		return CFrame.new(offset) * rotation
	end
	return rotation
end

local function wrap180(a: number): number
	return (a + 180) % 360 - 180
end

-- How far a (pitch, roll, yaw) triple lies outside joint `name`'s §8 box (0 = inside).
local function violation(name: string, pitch: number, roll: number, yaw: number, cocking: boolean?): number
	local limit = PoseMath.Limits[name]
	if not limit then
		return 0
	end
	local v = 0
	local function axis(x: number, range: Range?, isShoulderYaw: boolean)
		local lo, hi = 0, 0
		if range then
			lo, hi = range.min, range.max
			if isShoulderYaw and cocking then
				hi = PoseMath.COCKING_SHOULDER_YAW_MAX
			end
		end
		if x < lo then
			v += lo - x
		elseif x > hi then
			v += x - hi
		end
	end
	local shoulder = name == "LeftShoulder" or name == "RightShoulder"
	axis(pitch, limit.pitch, false)
	axis(roll, limit.roll, false)
	axis(yaw, limit.yaw, shoulder)
	return v
end

-- R-018: the inverse of toCFrame's rotation (pitch, roll, yaw in the sheet convention, degrees). A rotation has two
-- Euler triples in the yaw-roll-pitch order, (p, r, y) and (p + 180, 180 - r, y + 180); the one inside the §8 box wins
-- (`cocking` = the shoulder external-rotation exception), then the one nearest `ref` (the straight Euler lerp), so the
-- result changes as little as possible when clampPose runs after it. Each value is unwrapped to lie within 180 of ref.
function PoseMath.fromCFrame(name: string, cf: CFrame, ref: JointPose?, cocking: boolean?): JointPose
	local rollSign, yawSign = sideSigns(name)
	local _, _, _, m00, m01, m02, _, m11, _, _, m21, _ = cf:GetComponents()
	local rr = math.deg(math.asin(math.clamp(-m01, -1, 1)))
	local y = math.deg(math.atan2(m02, m00))
	local p = math.deg(math.atan2(m21, m11))
	local base: JointPose = ref or {}
	local best: { number }? = nil
	local bestViolation, bestDistance = math.huge, math.huge
	for _, c in { { p, rr, y }, { p + 180, 180 - rr, y + 180 } } do
		local s = { c[1], c[2] * rollSign, c[3] * yawSign } -- sign^2 = 1: sheet = raw x sign
		local distance = 0
		for i, key in { "pitch", "roll", "yaw" } do
			local rv = (base :: any)[key] or 0
			local d = wrap180(s[i] - rv)
			s[i] = rv + d
			distance += d * d
		end
		local bad = violation(name, s[1], s[2], s[3], cocking)
		if
			bad < bestViolation - 1e-6 or (math.abs(bad - bestViolation) <= 1e-6 and distance < bestDistance)
		then
			best, bestViolation, bestDistance = s, bad, distance
		end
	end
	local b = best :: { number }
	return { pitch = b[1], roll = b[2], yaw = b[3], offset = base.offset }
end

-- R-018: interpolate one joint's rotation along the shortest arc (quaternion slerp via CFrame:Lerp) instead of each
-- Euler angle on its own, decoded back with fromCFrame (in-range branch first). t is clamped to 0..1. Use it where
-- the straight Euler path swings a limb somewhere the end poses never go (spike arm: out-and-back cocking -> whip).
function PoseMath.slerpJoint(
	name: string,
	a: JointPose?,
	b: JointPose?,
	t: number,
	cocking: boolean?
): JointPose
	local u = math.clamp(t, 0, 1)
	local ref = PoseMath.lerpJoint(a, b, u)
	local ca = PoseMath.toCFrame(name, a or {}).Rotation
	local cb = PoseMath.toCFrame(name, b or {}).Rotation
	return PoseMath.fromCFrame(name, ca:Lerp(cb, u), ref, cocking)
end

-- T-045: the same pose for the other side of the body (a left-reach dive from the right-reach sheet). Left* and Right*
-- entries swap (limb roll / yaw are anatomical and already mirrored per side by toCFrame); the trunk joints' yaw and
-- roll (Root / Waist / Neck: + = left / right of the character) flip, and so does a Root offset's X.
function PoseMath.mirror(pose: Pose): Pose
	local out: Pose = {}
	for name, jp in pose do
		if string.sub(name, 1, 4) == "Left" then
			out["Right" .. string.sub(name, 5)] = jp
		elseif string.sub(name, 1, 5) == "Right" then
			out["Left" .. string.sub(name, 6)] = jp
		else
			local offset = jp.offset
			out[name] = {
				pitch = jp.pitch,
				yaw = if jp.yaw then -jp.yaw else nil,
				roll = if jp.roll then -jp.roll else nil,
				offset = if offset then Vector3.new(-offset.X, offset.Y, offset.Z) else nil,
			}
		end
	end
	return out
end

export type PhaseKey = { t: number, pose: string }
export type DivePhases = {
	Lunge: number,
	Flight: number,
	Land: number,
	Slide: number,
	RecoverTime: number,
	HandsUnder: number,
	Push: number,
}

-- T-045 §10.7: the dive timeline as one-shot keys (pose names) for a dive lasting `total` seconds (Dive.Duration +
-- Dive.Recovery). The lunge / flight / hands-land / slide keys sit at fixed times from the start (phases.Lunge,
-- .Flight, .Land, .Land + .Slide); the recovery (hands under the shoulders -> push-up with the knees under -> standing)
-- takes the last phases.RecoverTime. When the dive is too short for both, the recovery starts right after the slide
-- key and the timeline runs past `total` (the hold then hands over from wherever it is). Keys are strictly increasing.
function PoseMath.diveKeys(total: number, phases: DivePhases): { PhaseKey }
	local slideAt = phases.Land + phases.Slide
	local recoverAt = math.max(total - phases.RecoverTime, slideAt + 1e-3)
	return {
		{ t = 0, pose = "@from" },
		{ t = phases.Lunge, pose = "DiveLunge" },
		{ t = phases.Flight, pose = "DiveFlight" },
		{ t = phases.Land, pose = "DiveLand" },
		{ t = slideAt, pose = "DiveSlide" },
		{ t = recoverAt, pose = "DiveSlide" },
		{ t = recoverAt + phases.HandsUnder, pose = "DiveHandsUnder" },
		{ t = recoverAt + phases.Push, pose = "DivePush" },
		{ t = recoverAt + phases.RecoverTime, pose = "Ready" },
	}
end

export type EasedKey = { t: number, pose: Pose, easing: string? }
export type DiveLegs = { Drop: number, BounceTime: number, Bounce: number }

-- T-054: share of DiveLegBounceTime at which the knees reach the rebound peak (quick rebound, slower settle).
PoseMath.DiveLegBouncePeak = 0.4

local LEG_JOINTS = { "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" }

local function legsOf(pose: Pose, bend: number?): Pose
	local out: Pose = {}
	for _, name in LEG_JOINTS do
		local jp: JointPose = pose[name] or {}
		if bend ~= nil and groupOf[name] == "Knees" then
			jp = { pitch = (jp.pitch or 0) - bend, yaw = jp.yaw, roll = jp.roll }
		end
		out[name] = jp
	end
	return out
end

-- T-054 §10.7: the trailing legs slap down after the chest lands. A leg-only track over the dive timeline (`land`,
-- `flat`: the expanded DiveLand / DiveSlide poses): from the land key's legs at phases.Land, falling (QuadIn) onto
-- the flat slide legs legs.Drop later, then one rebound — knees bend legs.Bounce degrees more at DiveLegBouncePeak of
-- legs.BounceTime (QuadOut) and back down by its end (QuadInOut). Keys past the recovery start (where diveKeys hands
-- the legs to DiveHandsUnder) are dropped, so the track never runs into the recovery. Times strictly increase.
function PoseMath.diveLegKeys(
	total: number,
	phases: DivePhases,
	legs: DiveLegs,
	land: Pose,
	flat: Pose
): { EasedKey }
	local recoverAt = PoseMath.diveKeys(total, phases)[6].t
	local downAt = phases.Land + math.max(legs.Drop, 1e-3)
	local bounce = math.max(legs.BounceTime, 2e-3)
	local all: { EasedKey } = {
		{ t = phases.Land, pose = legsOf(land) },
		{ t = downAt, pose = legsOf(flat), easing = "QuadIn" },
		{
			t = downAt + bounce * PoseMath.DiveLegBouncePeak,
			pose = legsOf(flat, legs.Bounce),
			easing = "QuadOut",
		},
		{ t = downAt + bounce, pose = legsOf(flat), easing = "QuadInOut" },
	}
	local out: { EasedKey } = {}
	for _, k in all do
		if k.t <= recoverAt then
			table.insert(out, k)
		end
	end
	return out
end

-- T-054: sample an eased key track (each key carries the easing of the segment that ends on it) at `t`. nil outside
-- [first key, last key) or with fewer than two keys, so the caller keeps its own pose there.
function PoseMath.sampleEased(keys: { EasedKey }, t: number): Pose?
	if #keys < 2 or t < keys[1].t or t >= keys[#keys].t then
		return nil
	end
	for i = 2, #keys do
		local k = keys[i]
		if t < k.t then
			local prev = keys[i - 1]
			local u = PoseMath.ease(k.easing or "Linear", (t - prev.t) / (k.t - prev.t))
			local out: Pose = {}
			for name in k.pose do
				out[name] = PoseMath.lerpJoint(prev.pose[name], k.pose[name], u)
			end
			return out
		end
	end
	return nil
end

-- T-045 §10.7: does the dive reach with the left arm? The ball (`ballLocal`: ball - root in the character's root space,
-- X right) on the left of the dive line -> true; no ball or straight ahead -> false (the sheet's default right arm).
function PoseMath.diveReachLeft(ballLocal: Vector3?): boolean
	return ballLocal ~= nil and ballLocal.X < 0
end

-- T-055 §6 Recharge breathing: how far into the breath (0 = exhaled, 1 = full inhale) `t` seconds into the hold.
-- One breath = 1 / hz s: the inhale takes the first `inhale` fraction of it, eased in-out (sine), peaking at 1 at that
-- fraction; the exhale ("huff") is a quad ease-out from 1 back to 0, fast at its start. Continuous at every wrap (0 at
-- both ends of a cycle).
function PoseMath.breathCurve(t: number, hz: number, inhale: number): number
	local p = (t * hz) % 1
	local f = math.clamp(inhale, 0.01, 0.99)
	if p < f then
		return (1 - math.cos(math.pi * p / f)) / 2
	end
	local q = (p - f) / (1 - f)
	return (1 - q) * (1 - q)
end

export type BreathParams = {
	WaistLift: number,
	NeckLift: number,
	Shrug: number,
	RootBob: number,
	ShoulderComp: number,
	ElbowComp: number,
}

-- T-055: the Recharge pose `pose` (expanded joint names) at breath `b` (0..1, breathCurve): the trunk lifts (Waist +
-- WaistLift x b), the head follows (Neck + NeckLift x b), both shoulders shrug Shrug x b studs up (joint offset), the body
-- rises RootBob x b, and the arms compensate (shoulder pitch + ShoulderComp x b, elbow pitch + ElbowComp x b, fitted in
-- Studio) so the palms stay on the thighs through the whole breath.
function PoseMath.breathPose(pose: Pose, b: number, params: BreathParams): Pose
	local out: Pose = table.clone(pose)
	local function bump(name: string, pitch: number, lift: number)
		local jp: JointPose = pose[name] or {}
		local offset = jp.offset
		if lift ~= 0 then
			offset = (offset or Vector3.zero) + Vector3.new(0, lift, 0)
		end
		out[name] = { pitch = (jp.pitch or 0) + pitch, yaw = jp.yaw, roll = jp.roll, offset = offset }
	end
	bump("Root", 0, params.RootBob * b)
	bump("Waist", params.WaistLift * b, 0)
	bump("Neck", params.NeckLift * b, 0)
	for _, side in { "Left", "Right" } do
		bump(side .. "Shoulder", params.ShoulderComp * b, params.Shrug * b)
		bump(side .. "Elbow", params.ElbowComp * b, 0)
	end
	return out
end

-- T-045 §10.8: sprint lean weight 0..1 from the ground speed: 0 at walk speed or below, 1 at sprint speed or above.
function PoseMath.sprintWeight(speed: number, walk: number, sprint: number): number
	if sprint <= walk then
		return if speed > walk then 1 else 0
	end
	return math.clamp((speed - walk) / (sprint - walk), 0, 1)
end

export type ShuffleParams = {
	HipSwing: number,
	KneeLift: number,
	HipRoll: number,
	RootBob: number,
}

-- T-053: the shuffle cycle's phase (0..1) after moving `speed` studs/s for `dt` s, one cycle per `cycleLength` studs.
function PoseMath.shufflePhase(phase: number, speed: number, dt: number, cycleLength: number): number
	return (phase + speed * dt / math.max(cycleLength, 1e-3)) % 1
end

-- T-053: the shuffle layer's weight 0..1 from the ground speed (0 standing, 1 at `fadeSpeed` and above).
function PoseMath.shuffleWeight(speed: number, fadeSpeed: number): number
	return math.clamp(speed / math.max(fadeSpeed, 1e-3), 0, 1)
end

-- T-053: move `current` toward `target` by at most dt / `time` (a full 1 -> 0 settle takes `time` s, no pop).
function PoseMath.settle(current: number, target: number, dt: number, time: number): number
	local step = dt / math.max(time, 1e-3)
	if target > current then
		return math.min(target, current + step)
	end
	return math.max(target, current - step)
end

-- T-053 §10.1 / §10.2 shuffle steps: the leg delta (hips / knees + Root bob) added to a grounded hold while it moves.
-- `phase` 0..1 = one left + right step pair; `forward` / `right` = the move direction in the character's frame (unit,
-- + = forward / to the character's right); `weight` 0..1 scales everything (0 = an empty delta).
-- Left leg swings around phase 0 (mid-swing, knee lift peak) and strikes at 0.25; the right leg half a cycle later
-- (mid-swing 0.5, strike 0.75). Forward / back: hip pitch = +-HipSwing x sin(2 pi phase), the right leg opposite, so the
-- swing leg reaches HipSwing forward at its strike. Sideways: only the lead leg (the side of the move) rolls out, up to
-- HipRoll at its strike, and relaxes while the trail leg swings in, so the trail never closes past the hold width.
-- Root drops RootBob at each strike (2x the cycle frequency).
function PoseMath.shuffle(
	phase: number,
	forward: number,
	right: number,
	weight: number,
	p: ShuffleParams
): Pose
	if weight <= 0 then
		return {}
	end
	local s = math.sin(2 * math.pi * phase)
	local c = math.cos(2 * math.pi * phase)
	local swing = forward * p.HipSwing * s * weight
	local liftL = -p.KneeLift * math.max(0, c) * weight
	local liftR = -p.KneeLift * math.max(0, -c) * weight
	local rollL = if right < 0 then -right * p.HipRoll * (0.5 + 0.5 * s) * weight else 0
	local rollR = if right > 0 then right * p.HipRoll * (0.5 - 0.5 * s) * weight else 0
	local bob = -p.RootBob * (0.5 - 0.5 * math.cos(4 * math.pi * phase)) * weight
	return {
		LeftHip = { pitch = swing, roll = rollL },
		RightHip = { pitch = -swing, roll = rollR },
		LeftKnee = { pitch = liftL },
		RightKnee = { pitch = liftR },
		Root = { offset = Vector3.new(0, bob, 0) },
	}
end

-- T-053 test aid: the distance between the feet across the body (right foot X - left foot X, root space) for a pose,
-- with the hips `hipHalfWidth` either side of the root and straight segments `thigh` / `shin` long.
function PoseMath.footSpacing(pose: Pose, hipHalfWidth: number, thigh: number, shin: number): number
	local root = PoseMath.toCFrame("Root", pose.Root or {}).Rotation
	local x = {}
	for i, side in { "Left", "Right" } do
		local hip = PoseMath.toCFrame(side .. "Hip", pose[side .. "Hip"] or {}).Rotation
		local knee = PoseMath.toCFrame(side .. "Knee", pose[side .. "Knee"] or {}).Rotation
		local hipPos = Vector3.new(if i == 1 then -hipHalfWidth else hipHalfWidth, 0, 0)
		local foot = hipPos + hip * (Vector3.new(0, -thigh, 0) + knee * Vector3.new(0, -shin, 0))
		x[i] = (root * foot).X
	end
	return x[2] - x[1]
end

-- R-016: the take-off one-shot. A standing jump at the net (nearNet = TouchMath.blockInNetRange at take-off) is a block
-- jump; anything with an approach, or away from the net, is the plain take-off.
function PoseMath.takeoffShot(nearNet: boolean, approach: boolean): string
	return if nearNet and not approach then "BlockTakeoff" else "Takeoff"
end

-- R-019: the upper-body joints a one-shot hands to the hold when its def says the hold wins there
-- (OneShots.<name>.UpperBodyYieldsTo); Root and the legs (Hips / Knees / Ankles) stay with the shot.
-- R-022: a typed local (string keys) before the freeze, so luau-lsp knows the loop key in maskUpperBody is a joint name.
local upperBody: { [string]: boolean } = {
	Waist = true,
	Neck = true,
	LeftShoulder = true,
	RightShoulder = true,
	LeftElbow = true,
	RightElbow = true,
	LeftWrist = true,
	RightWrist = true,
}
PoseMath.UpperBody = table.freeze(upperBody)

-- R-019: does a one-shot whose def has `yieldsTo` (hold name -> true) give its upper body to hold `holdName`?
function PoseMath.yieldsUpperBody(yieldsTo: { [string]: boolean }?, holdName: string): boolean
	return yieldsTo ~= nil and yieldsTo[holdName] == true
end

-- R-019: the one-shot's pose with the upper body taken from the hold (legs and Root from the shot). Missing hold
-- joints stay missing (= rest), exactly as the hold would write them.
function PoseMath.maskUpperBody(shotPose: Pose, holdPose: Pose): Pose
	local out: Pose = {}
	for name, jp in shotPose do
		if not PoseMath.UpperBody[name] then
			out[name] = jp
		end
	end
	for name in PoseMath.UpperBody do
		out[name] = holdPose[name]
	end
	return out
end

-- Replicated hold poses (T-044): the client reports one of these with its ActionState; the server rejects any other.
PoseMath.NetPoses = table.freeze({
	"None",
	"Stance",
	"SetReady",
	"JumpCharge",
	"SpikeCharge",
	"Block",
	"Dive",
	"Recharge",
})

-- Validate an untrusted (pose, charge) from a client: (pose, charge clamped 0..1) or nil.
function PoseMath.validNetPose(pose: unknown, charge: unknown): (string?, number)
	if type(pose) ~= "string" or table.find(PoseMath.NetPoses, pose) == nil then
		return nil, 0
	end
	if type(charge) ~= "number" or charge ~= charge then
		return pose, 0
	end
	return pose, math.clamp(charge, 0, 1)
end

return PoseMath
