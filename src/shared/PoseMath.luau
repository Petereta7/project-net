--!strict
-- PoseMath (T-044): pure maths for the procedural body animations (BodyAnimator writes the result into the R15
-- Motor6D.Transform of every character). No Instance access, so it loads in Lune.
--
-- A pose is a table of R15 joint name -> JointPose { pitch, yaw, roll (degrees), offset (studs; Root, plus the breath layers' Waist rise and shoulder shrug) }.
-- Values use the anatomical sheet convention of docs/ANIMATION_RESEARCH.md §0 / §10:
--   pitch + = forward / up for shoulders, elbows, hips, wrists; knee - = bend; ankle + = toes up; Waist / Root - = lean
--   forward; Neck + = look up.
--   roll + = outward (abduction), yaw + = external rotation, both MIRRORED per side (toCFrame maps the sign per side).
--   Root / Waist / Neck yaw + = turn to the character's left; roll + = tilt to the character's left (the head moves to the
--   root's -X: Rz on the trunk's +Y; a hanging limb goes the other way, see sideSigns). Measured: tests/HighReceive.spec
--   row sideTilt, tests/PoseMath.spec row "trunk roll sign".
-- Pose definitions in Config.Anim may use the pair names ("Shoulders", "Elbows", ...) for both sides; a side's own
-- name ("LeftHip") overrides the pair value for that side (expand).
--
-- Joint limits (§8, T-214): clampJoint / clampPose clamp every axis to the wide STYLE range (PoseMath.Limits =
-- PoseMath.StyleLimits, roughly the clinical table + 40-60°: the human's 9:00 PM PST Dec 5 rule, limits are a suggestion
-- where they add impact); hinge joints (elbows, knees) bend one way only and axes the table does not list are clamped to 0
-- (they don't move that way). Root has no clamp. The old clinical table stays as PoseMath.ClinicalLimits: a value past it
-- is "style" (PoseMath.pastClinical, info in the pose report); only PoseGuard's geometric guards fail a pose.
-- Kinetic chain (§9): sampleKeys evaluates each joint on its own clock (t - delay of the joint, or the jointTime warp
-- when the one-shot gives the joint an end time), so one-shots run proximal -> distal (pushes) or distal -> proximal
-- (landings) and land on the §9 windows.
-- Synergy layers (§11): footPlant (rule 1, grounded feet level in pitch and roll; keepPitch = roll only); knees over toes (rule 2) is the Euler order in
-- toCFrame (yaw, then roll, then pitch, so the knee bends in the foot's plane); lookAt (rule 5, head on the ball).

local Tune = require("./Tune")

local PoseMath = {}

export type JointPose = {
	pitch: number?,
	yaw: number?,
	roll: number?,
	offset: Vector3?,
}

export type Pose = { [string]: JointPose }

-- T-181 part 2: `easing` (optional) eases the segment that ends on this key instead of the sampler's easing.
export type Key = { t: number, pose: Pose, easing: string? }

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
-- T-214: since the style range below is the clamp, this table only marks values as "style" (PoseMath.pastClinical).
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
local function perJoint(t: { [string]: Limit }): { [string]: Limit }
	local out: { [string]: Limit } = {
		Waist = t.Waist,
		Neck = t.Neck,
	}
	for _, kind in { "Shoulder", "Elbow", "Wrist", "Hip", "Knee", "Ankle" } do
		out["Left" .. kind] = t[kind]
		out["Right" .. kind] = t[kind]
	end
	return table.freeze(out)
end
PoseMath.ClinicalLimits = perJoint({
	Waist = table.freeze({ pitch = r(-100, 40), roll = r(-40, 40), yaw = r(-40, 40) }),
	Neck = table.freeze({ pitch = r(-55, 55), yaw = r(-90, 90), roll = r(-55, 55) }),
	Shoulder = SHOULDER,
	Elbow = ELBOW,
	Wrist = WRIST,
	Hip = HIP,
	Knee = KNEE,
	Ankle = ANKLE,
})
-- T-214 (human 9:00 PM PST Dec 5: "yea the joint limit is mainly a suggestion but for more impact / better game feel go
-- ahead and bypass it, apply this to all animations"): the STYLE range, the clamp for every pose, blend and layer. The
-- Architect's starting range [I] (clinical + ~50°): shoulders pitch -120 .. 220, roll -90 .. 200, yaw -130 .. 160; hips
-- pitch -60 .. 160, roll -60 .. 80, yaw +-90; Waist pitch -130 .. 70, roll / yaw +-80; Neck +-90; wrists +-110 (pitch;
-- the wrist roll, not listed, gets the same +40 as the rest: -70 .. 80); ankles pitch -90 .. 60 (roll, not listed,
-- +-70). Hinges stay one-way and never hyperextend: elbows 0 .. 160, knees -145 .. 0 (the clinical floor, not the
-- Architect's -155: a knee folded past -145 crosses the heels in the dial-1.5 spike tuck, 0.012 at -150 and 0.078 at -155,
-- tests/SpikeFit's leg-overlap row). The weird looks the limits were
-- there to prevent are PoseGuard's geometric checks (hinge sign, limb through the body, arm backwards, <= 12° a frame).
PoseMath.StyleLimits = perJoint({
	Waist = table.freeze({ pitch = r(-130, 70), roll = r(-80, 80), yaw = r(-80, 80) }),
	Neck = table.freeze({ pitch = r(-90, 90), yaw = r(-90, 90), roll = r(-90, 90) }),
	Shoulder = table.freeze({ pitch = r(-120, 220), roll = r(-90, 200), yaw = r(-130, 160) }),
	Elbow = table.freeze({ pitch = r(0, 160) }),
	Wrist = table.freeze({ pitch = r(-110, 110), roll = r(-70, 80) }),
	Hip = table.freeze({ pitch = r(-60, 160), roll = r(-60, 80), yaw = r(-90, 90) }),
	Knee = table.freeze({ pitch = r(-145, 0) }),
	Ankle = table.freeze({ pitch = r(-90, 60), roll = r(-70, 70) }),
})
-- The active clamp (every reader: clampJoint, fromCFrame's branch pick, lookAt's Neck). ArmReach's solver stays on
-- ClinicalLimits until T-208 (see ArmReach.range).
PoseMath.Limits = PoseMath.StyleLimits
-- §8 exception: spike / serve cocking may rotate the shoulder externally up to this (yaw). T-214: inside the style
-- range (160), so it only matters to a caller passing the clinical table; the clamp keeps whichever max is higher.
PoseMath.COCKING_SHOULDER_YAW_MAX = 140
-- A-068 §8 exception: the dive's kick leg may extend the hip down to this (pitch), only from KickRise to the recovery
-- start (PoseMath.diveKickHip), so the scorpion kick can reach the §10.7c clip. T-214: inside the style range (-60).
PoseMath.DIVE_KICK_HIP_EXT_MAX = -55

-- T-139 step 2: per-frame helpers read these instead of building `{}` / `{ "Left", "Right" }` / `side .. "Hip"` per call.
local EMPTY_JOINT: JointPose = table.freeze({}) :: any
local SIDES = table.freeze({ "Left", "Right" })
local SIDE_HIP = table.freeze({ Left = "LeftHip", Right = "RightHip" })
local SIDE_KNEE = table.freeze({ Left = "LeftKnee", Right = "RightKnee" })
local SIDE_ANKLE = table.freeze({ Left = "LeftAnkle", Right = "RightAnkle" })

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

-- T-139 step 2 (b): the §8 exception ranges, built once per (limit range, exception value) instead of once per call.
local cockingRanges: { [Range]: Range } = {}
local kickRanges: { [Range]: Range } = {}
local function cockingYaw(yawRange: Range): Range
	local cached = cockingRanges[yawRange]
	local max = math.max(yawRange.max, PoseMath.COCKING_SHOULDER_YAW_MAX)
	if cached == nil or cached.max ~= max then
		cached = r(yawRange.min, max)
		cockingRanges[yawRange] = cached
	end
	return cached
end
local function kickPitch(pitchRange: Range): Range
	local min = math.min(pitchRange.min, PoseMath.DIVE_KICK_HIP_EXT_MAX)
	local cached = kickRanges[pitchRange]
	if cached == nil or cached.min ~= min then
		cached = r(min, pitchRange.max)
		kickRanges[pitchRange] = cached
	end
	return cached
end

-- Clamp one joint to its §8 range. Returns the clamped joint and whether anything was clamped. `cocking` allows the
-- spike/serve external-rotation exception on the shoulders. `kickHip` (A-068) names the one hip ("LeftHip" /
-- "RightHip") allowed the dive's kick extension (PoseMath.diveKickHip); nil = none.
-- T-139 step 2 (b): a joint the clamp leaves as it is comes back as `jp` itself (poses and joints are never mutated
-- after they are built, so sharing it is safe); a changed one is a new table.
function PoseMath.clampJoint(
	name: string,
	jp: JointPose,
	cocking: boolean?,
	kickHip: string?
): (JointPose, boolean)
	local limit = PoseMath.Limits[name]
	if not limit then
		return jp, false -- Root: no clamp
	end
	local yawRange = limit.yaw
	if cocking and yawRange and (name == "LeftShoulder" or name == "RightShoulder") then
		yawRange = cockingYaw(yawRange)
	end
	local pitchRange = limit.pitch
	if kickHip ~= nil and name == kickHip and pitchRange then
		pitchRange = kickPitch(pitchRange)
	end
	local pitch, a = clampAxis(jp.pitch, pitchRange)
	local yaw, b = clampAxis(jp.yaw, yawRange)
	local roll, c = clampAxis(jp.roll, limit.roll)
	-- R-209 item 3: a joint's slide (offset) is bounded too: its length at Anim.JointOffsetMax (Tune), direction kept.
	local offset = jp.offset
	local d = false
	if offset then
		local maxLen = Tune.get("Anim.JointOffsetMax")
		local len = offset.Magnitude
		if len > maxLen then
			offset = offset * (maxLen / len)
			d = true
		end
	end
	if not (a or b or c or d) then
		return jp, false
	end
	return { pitch = pitch, yaw = yaw, roll = roll, offset = offset }, true
end

local NO_CLAMPS: { string } = table.freeze({})

-- Clamp every joint of a pose. Returns the new pose and the list of clamped joint names (for T-046's report).
-- T-139 step 2 (b): the returned pose is always a new table (a caller may set joints on it); joints the clamp leaves
-- alone are shared with `pose`. The list is a shared frozen empty list when nothing was clamped.
function PoseMath.clampPose(pose: Pose, cocking: boolean?, kickHip: string?): (Pose, { string })
	local out: Pose = {}
	local clamped: { string }? = nil
	for name, jp in pose do
		local c, hit = PoseMath.clampJoint(name, jp, cocking, kickHip)
		out[name] = c
		if hit then
			if clamped == nil then
				clamped = {}
			end
			table.insert(clamped :: { string }, name)
		end
	end
	if clamped == nil then
		return out, NO_CLAMPS
	end
	table.sort(clamped)
	return out, clamped
end

export type StyleEntry = { joint: string, axis: string, value: number, min: number, max: number }

-- T-214: the joint axes of `pose` past the clinical §8 table (PoseMath.ClinicalLimits): "style", info only in the pose
-- report (a pose past it is allowed; PoseGuard's checks are what fail). `cocking` / `kickHip` widen the clinical box as
-- the old exceptions did, so the spike's cocked shoulder and the dive's kick hip are not listed. Sorted by joint, then
-- axis. `min` / `max` = the clinical range the value is past (0 / 0 for an axis the table does not list).
function PoseMath.pastClinical(pose: Pose, cocking: boolean?, kickHip: string?): { StyleEntry }
	local out: { StyleEntry } = {}
	for name, jp in pose do
		local limit = PoseMath.ClinicalLimits[name]
		if limit then
			for _, axis in { "pitch", "roll", "yaw" } do
				local v = (jp :: any)[axis] :: number?
				if v ~= nil then
					local range = (limit :: any)[axis] :: Range?
					local lo, hi = 0, 0
					if range then
						lo, hi = range.min, range.max
					end
					if axis == "yaw" and cocking and (name == "LeftShoulder" or name == "RightShoulder") then
						hi = math.max(hi, PoseMath.COCKING_SHOULDER_YAW_MAX)
					elseif axis == "pitch" and kickHip ~= nil and name == kickHip then
						lo = math.min(lo, PoseMath.DIVE_KICK_HIP_EXT_MAX)
					end
					if v < lo - 1e-9 or v > hi + 1e-9 then
						table.insert(out, { joint = name, axis = axis, value = v, min = lo, max = hi })
					end
				end
			end
		end
	end
	table.sort(out, function(a, b)
		if a.joint ~= b.joint then
			return a.joint < b.joint
		end
		return a.axis < b.axis
	end)
	return out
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
	local x: JointPose = a or EMPTY_JOINT
	local y: JointPose = b or EMPTY_JOINT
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

-- T-139 step 2 (c): a one-entry cache for a lerpPose the caller repeats every frame (BodyAnimator's hold blend: once the
-- blend has finished, the same two poses at k = 1 frame after frame). Poses are never mutated once built, so the same
-- `a`, `b` (by identity) and `t` give the same result; the cached table is handed out again (shared, read-only).
export type LerpMemo = { a: Pose?, b: Pose?, t: number, out: Pose? }
function PoseMath.newLerpMemo(): LerpMemo
	return { a = nil, b = nil, t = 0, out = nil }
end
function PoseMath.lerpPoseMemo(memo: LerpMemo, a: Pose, b: Pose, t: number): Pose
	local cached = memo.out
	if cached ~= nil and memo.a == a and memo.b == b and memo.t == t then
		return cached
	end
	local out = PoseMath.lerpPose(a, b, t)
	memo.a, memo.b, memo.t, memo.out = a, b, t, out
	return out
end

-- A-239 (Q-186): the touchdown ankle flatten's weight, `tLand` s of air left: 0 until `time` s before touchdown, then
-- linear to 1 at touchdown (linear keeps the ankles' rate constant: their swing / `time`). `time` <= 0 = off until landed.
function PoseMath.toeClearWeight(tLand: number, time: number): number
	if time <= 0 then
		return if tLand <= 0 then 1 else 0
	end
	return math.clamp(1 - tLand / time, 0, 1)
end

-- A-239: both ankles turned `w` of the way from the pose's own toward the level foot (PoseMath.footPlant of the same
-- pose), so a pointed foot flattens as the floor comes up; every other joint unchanged. w <= 0 returns `pose` itself.
function PoseMath.toeClear(pose: Pose, w: number): Pose
	if w <= 0 then
		return pose
	end
	local level = PoseMath.footPlant(pose)
	local out: Pose = table.clone(pose)
	for _, side in SIDES do
		local ankle = SIDE_ANKLE[side]
		out[ankle] = PoseMath.lerpJoint(pose[ankle], level[ankle], math.min(w, 1))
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
-- T-139 step 2 (c): one pass, no scaled copy of `delta`. Each value is computed exactly as addRaw(base, scale(delta, k))
-- computes it (scale's `0 + (d - 0) * k`, Vector3.zero:Lerp for offsets, then addRaw's sum), so the result is bit-identical.
function PoseMath.add(base: Pose, delta: Pose, k: number?): Pose
	local t = k or 1
	local ZERO_OFFSET: Vector3 = Vector3.zero -- (lerpOffset's `a or Vector3.zero`)
	local out: Pose = table.clone(base)
	for name, jd in delta do
		local b: JointPose = base[name] or EMPTY_JOINT
		local dp, dy, dr, doff = jd.pitch, jd.yaw, jd.roll, jd.offset
		local sp = if dp == nil then nil else 0 + (dp - 0) * t
		local sy = if dy == nil then nil else 0 + (dy - 0) * t
		local sr = if dr == nil then nil else 0 + (dr - 0) * t
		local so = if doff == nil then nil else ZERO_OFFSET:Lerp(doff, t)
		out[name] = {
			pitch = if b.pitch or sp then (b.pitch or 0) + (sp or 0) else nil,
			yaw = if b.yaw or sy then (b.yaw or 0) + (sy or 0) else nil,
			roll = if b.roll or sr then (b.roll or 0) + (sr or 0) else nil,
			offset = if b.offset or so then (b.offset or Vector3.zero) + (so or Vector3.zero) else nil,
		}
	end
	return out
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

-- T-071 exaggeration dial: `base` + (`pose` - `base`) x k (k 0 = base, 1 = pose, > 1 overshoots; the caller's §8 clamp
-- caps the result).
function PoseMath.exaggerate(base: Pose, pose: Pose, k: number): Pose
	return PoseMath.lerpPose(base, pose, k)
end

-- T-076: a one-shot's named keys (Config OneShots .Keys) without the exaggerated keys whose dial weight is <= 0, so a dial
-- at 0 samples straight from the key before to the key after (no hold on the unscaled copy). `weight(tune)` reads the dial.
-- Returns `keys` itself when nothing is dropped.
-- T-181 part 2: `Easing` (optional) = the segment ending on this key eases with it, not the shot's Easing (Key.easing).
export type NamedKey = { t: number, pose: string, Easing: string? }
function PoseMath.activeKeys(
	keys: { NamedKey },
	exaggerate: { [string]: { from: string, tune: string } }?,
	weight: (string) -> number
): { NamedKey }
	if not exaggerate then
		return keys
	end
	local out: { NamedKey } = {}
	for _, k in keys do
		local scaled = exaggerate[k.pose]
		if not scaled or weight(scaled.tune) > 0 then
			table.insert(out, k)
		end
	end
	return if #out == #keys then keys else out
end

-- R-034: fit a shot's post-contact keys into the air left, so the follow-through ends before touchdown. Keys after
-- `contactT` are remapped t' = contactT + (t − contactT)·s with s = clamp((tLand − m − contactT) / (unfoldT − contactT),
-- minScale, 1); keys at or before contact are untouched. Also returns the dial scale for the shot's exaggerated keys,
-- clamp((tLand − m − contactT) / ((unfoldT − contactT)·minScale), 0, 1): no time left -> no tuck. Returns `keys` itself
-- when s is 1. All times are in the keys' own (untuned) seconds.
function PoseMath.fitKeysToAir(
	keys: { NamedKey },
	contactT: number,
	unfoldT: number,
	tLand: number,
	m: number,
	minScale: number
): ({ NamedKey }, number)
	local span = math.max(unfoldT - contactT, 1e-6)
	local room = tLand - m - contactT
	local s = math.clamp(room / span, math.clamp(minScale, 1e-3, 1), 1)
	local dial = math.clamp(room / (span * math.max(minScale, 1e-3)), 0, 1)
	if s >= 1 then
		return keys, dial
	end
	local out: { NamedKey } = {}
	for i, k in keys do
		out[i] = if k.t > contactT
			then { t = contactT + (k.t - contactT) * s, pose = k.pose, Easing = k.Easing }
			else k
	end
	return out, dial
end

-- R-228: the leg joints (the human's 720 deg/s guard on the spike's way out of the tuck).
local LEG_JOINTS = { "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" }

-- R-228: the most any leg joint axis (pitch / roll / yaw) turns from `a` to `b`, in degrees (expanded poses; a missing
-- axis counts as 0).
function PoseMath.legTurn(a: Pose, b: Pose): number
	local most = 0
	for _, name in LEG_JOINTS do
		local ja, jb = a[name] or {} :: JointPose, b[name] or {} :: JointPose
		most = math.max(
			most,
			math.abs((jb.pitch or 0) - (ja.pitch or 0)),
			math.abs((jb.roll or 0) - (ja.roll or 0)),
			math.abs((jb.yaw or 0) - (ja.yaw or 0))
		)
	end
	return most
end

-- A-246: the most any joint turns from `a` to `b`, in degrees (expanded poses): per joint the larger of its biggest
-- axis turn (legTurn's measure) and its whole rotation (shortest arc between toCFrame's rotations, PoseGuard.jointStep's
-- measure), over every joint, Root's rotation included.
function PoseMath.poseTurn(a: Pose, b: Pose): number
	local most = 0
	for _, name in PoseMath.Joints do
		local ja, jb = a[name], b[name]
		if ja ~= nil or jb ~= nil then
			local pa, pb = ja or {} :: JointPose, jb or {} :: JointPose
			local _, angle = (
				PoseMath.toCFrame(name, pa).Rotation:Inverse() * PoseMath.toCFrame(name, pb).Rotation
			):ToAxisAngle()
			local whole = math.abs(math.deg(angle)) % 360
			most = math.max(
				most,
				if whole > 180 then 360 - whole else whole,
				math.abs((pb.pitch or 0) - (pa.pitch or 0)),
				math.abs((pb.roll or 0) - (pa.roll or 0)),
				math.abs((pb.yaw or 0) - (pa.yaw or 0))
			)
		end
	end
	return most
end

-- R-228: an easing's steepest slope (f' over 0..1, sampled; Linear 1, the quads 2).
function PoseMath.easePeak(name: string?): number
	local n, most, prev = 256, 0, PoseMath.ease(name, 0)
	for i = 1, n do
		local v = PoseMath.ease(name, i / n)
		most = math.max(most, (v - prev) * n)
		prev = v
	end
	return most
end

-- R-228: the spike tuck's two turns at dial k (PoseMath.exaggerate of `scrunch` / `tuckHold` from `action`): tuck
-- peak -> hold end, and hold end -> the unfold pose `follow`. Feeds PoseMath.paceUnfold.
-- A-246 (Q-191): over every joint (PoseMath.poseTurn: arms + Waist + legs), was the legs only (legTurn): the arms turn
-- more than the legs in the same time (the hitting arm runs on the shot's clock after the tuck key, Spike.FastUntil).
-- A-246 `settle` (the poses the "@hold" key after the unfold can draw, e.g. the flight holds): the third turn, `follow` ->
-- the farthest of them (0 without), the settle into the hold that PoseMath.paceUnfold's `names.After` paces.
function PoseMath.tuckTurns(
	action: Pose,
	scrunch: Pose,
	tuckHold: Pose,
	follow: Pose,
	settle: { Pose }?
): (number) -> (number, number, number)
	local after = 0
	if settle then
		for _, p in settle do
			after = math.max(after, PoseMath.poseTurn(follow, p))
		end
	end
	return function(k: number): (number, number, number)
		local peak, hold = PoseMath.exaggerate(action, scrunch, k), PoseMath.exaggerate(action, tuckHold, k)
		return PoseMath.poseTurn(peak, hold), PoseMath.poseTurn(hold, follow), after
	end
end

export type PaceKeys = { Tuck: string, Hold: string, Unfold: string, After: string? }
-- R-228: pace the way out of a fitted tuck so no leg joint turns faster than `rate` deg/s. `keys` are in the def's
-- seconds (`toDef` def seconds per real second) and run tuck peak (`names.Tuck`) -> hold end (`names.Hold`) -> unfold
-- (`names.Unfold`); `turns(k)` gives the leg turns of those two segments at dial k (PoseMath.tuckTurns). A segment of
-- turn A eased with peak slope P needs A·P / rate real seconds. The hold-end key moves earlier (never before the tuck
-- peak + its own segment's need) so the unfold gets its time; when the whole tuck -> unfold span is shorter than both
-- needs, the dial comes down (bisection) until they fit. `easing` = the shot's default (a key's own Easing wins).
-- A-246 `names.After` (the key right after the unfold, the spike's "@hold"): the settle unfold -> After turns `turns`'
-- third value; when its segment is shorter than that needs, the After key (and every key after it) moves later, so the
-- unfold itself keeps its time (R-034 / A-157: unfolded before touchdown); a settle cut by touchdown rides into the
-- Landing one-shot from the drawn pose.
-- Returns the keys (`keys` itself when nothing moves) and the dial factor 0..1 (x `dial`; 1 = unchanged).
function PoseMath.paceUnfold(
	keys: { NamedKey },
	names: PaceKeys,
	turns: (number) -> (number, number, number?),
	dial: number,
	rate: number,
	toDef: number,
	easing: string?
): ({ NamedKey }, number)
	local iT, iH, iU
	for i, k in keys do
		if k.pose == names.Tuck then
			iT = i
		elseif k.pose == names.Hold then
			iH = i
		elseif k.pose == names.Unfold then
			iU = i
		end
	end
	if not iT or not iH or not iU or not (iT < iH and iH < iU) or dial <= 0 or rate <= 0 then
		return keys, 1
	end
	local peakH = PoseMath.easePeak(keys[iH].Easing or easing)
	local peakU = PoseMath.easePeak(keys[iU].Easing or easing)
	local function needs(k: number): (number, number)
		local h, u = turns(k)
		return h * peakH / rate * toDef, u * peakU / rate * toDef
	end
	local tT, tH, tU = keys[iT].t, keys[iH].t, keys[iU].t
	local span = tU - tT
	local k = dial
	local nh, nu = needs(k)
	if nh + nu > span then
		-- A-246: over every joint the need isn't monotonic in the dial (a smaller tuck unfolds the legs less but the arms
		-- more, from SpikeAction), so scan down for the largest dial that fits, then bisect inside that step. None fits:
		-- the dial with the smallest need (the rest rides into the Landing one-shot).
		local steps = 64
		local lo, hi, best, bestNeed = nil :: number?, dial, 0, math.huge
		for i = 0, steps do
			local kk = dial * (1 - i / steps)
			local a, b = needs(kk)
			if a + b <= span then
				lo = kk
				break
			end
			if a + b < bestNeed then
				best, bestNeed = kk, a + b
			end
			hi = kk
		end
		if lo then
			local l = lo :: number
			for _ = 1, 24 do
				local mid = (l + hi) / 2
				local a, b = needs(mid)
				if a + b <= span then
					l = mid
				else
					hi = mid
				end
			end
			k = l
		else
			k = best
		end
		nh, nu = needs(k)
	end
	local holdT = math.max(tT + math.max(nh, 1e-4), math.min(tH, tU - nu))
	local shift = 0
	local iA = iU + 1
	if names.After and keys[iA] and keys[iA].pose == names.After then
		local _, _, a = turns(k)
		local na = (a or 0) * PoseMath.easePeak(keys[iA].Easing or easing) / rate * toDef
		shift = math.max(0, tU + na - keys[iA].t)
	end
	if holdT >= tH and k >= dial and shift <= 0 then
		return keys, 1
	end
	local out: { NamedKey } = table.clone(keys)
	out[iH] = { t = holdT, pose = keys[iH].pose, Easing = keys[iH].Easing }
	if shift > 0 then
		for i = iA, #keys do
			out[i] = { t = keys[i].t + shift, pose = keys[i].pose, Easing = keys[i].Easing }
		end
	end
	return out, k / dial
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
			local u = PoseMath.ease(k.easing or easing, (t - prev.t) / (k.t - prev.t))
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

-- T-077: jointTime for a joint that travels `speed` x faster with the same start. The first window [delay, finish]
-- shrinks to [delay, delay + (finish - delay) / speed]; after it the joint's clock runs x speed from the contact key, so
-- a key at t reaches at contactT + (t - contactT) / speed (the last key at last' = contactT + (last - contactT) / speed,
-- then the joint holds it). The rest of the shot maps linearly over [finish', last'], so speed 1 is jointTime exactly.
-- T-078 `scaleDelay`: the start also divides by the speed (delay' = delay / speed, finish' = delay' + (finish - delay) /
-- speed); `finishAt` overrides finish' (sampleKeys' chain tie-break, PoseMath.fastFinishes). Speed 1 is still jointTime.
-- A-246 `untilT` (a key time after the contact): the speed-up ends there. Once the fast clock reaches `untilT` the joint
-- holds that key until the shot's own clock `t` gets there, then runs on `t` (the whip is the contact, not the
-- recovery: the unfold after it is paced with the rest of the body, PoseMath.paceUnfold).
function PoseMath.jointTimeFast(
	keys: { Key },
	t: number,
	delay: number,
	finish: number?,
	contactT: number,
	speed: number,
	scaleDelay: boolean?,
	finishAt: number?,
	untilT: number?
): number
	if untilT ~= nil then
		local jt = PoseMath.jointTimeFast(keys, t, delay, finish, contactT, speed, scaleDelay, finishAt)
		if jt >= untilT then
			return math.max(untilT, math.min(t, keys[#keys].t))
		end
		return jt
	end
	if finish == nil or #keys < 2 or finish <= delay or speed == 1 then
		return PoseMath.jointTime(keys, t, delay, finish)
	end
	local s = math.max(speed, 1e-3)
	local d = if scaleDelay then delay / s else delay
	local f = finishAt or (d + (finish - delay) / s)
	local k1, last = keys[2].t, keys[#keys].t
	local lastT = contactT + (last - contactT) / s
	if t <= d then
		return keys[1].t
	elseif t <= f then
		return keys[1].t + (t - d) / (f - d) * (k1 - keys[1].t)
	elseif f >= lastT or t >= lastT then
		return last
	end
	return k1 + (t - f) / (lastT - f) * (last - k1)
end

-- T-078: the first-window ends of the `fast` joints when their delays scale (jointTimeFast `scaleDelay`): joint -> end.
-- The joints are a chain in delay order (proximal first: shoulder 0.03 < elbow 0.06 < wrist 0.09); a joint whose end
-- ties or comes before the one above it waits one frame (`frame`) after it, so shoulder <= elbow <= wrist always holds
-- and no two of them land on the same frame. Joints at speed 1 or without an end are left out (jointTime as before).
function PoseMath.fastFinishes(
	delays: { [string]: number }?,
	ends: { [string]: number }?,
	fast: { [string]: number },
	frame: number
): { [string]: number }
	local chain: { { name: string, d: number, f: number } } = {}
	for name, speed in fast do
		local d = if delays then delays[name] or delays[groupOf[name] or name] or 0 else 0
		local e = if ends then ends[name] or ends[groupOf[name] or name] else nil
		if e ~= nil and e > d and speed ~= 1 then
			local s = math.max(speed, 1e-3)
			table.insert(chain, { name = name, d = d, f = d / s + (e - d) / s })
		end
	end
	table.sort(chain, function(a, b)
		if a.d ~= b.d then
			return a.d < b.d
		end
		return a.name < b.name
	end)
	local out: { [string]: number } = {}
	local prev = -math.huge
	for _, j in chain do
		local f = if j.f <= prev + 1e-9 then prev + frame else j.f
		out[j.name] = f
		prev = f
	end
	return out
end

-- T-078: one 60 fps frame, the step of fastFinishes' tie-break.
PoseMath.FastTieFrame = 1 / 60

-- Joint `name`'s own clock at shot time `t` (its delay `d` already looked up), as sampleKeys samples it.
local function jointClock(
	keys: { Key },
	t: number,
	name: string,
	d: number,
	ends: { [string]: number }?,
	fast: { [string]: number }?,
	fastScaleDelays: boolean?,
	finishes: { [string]: number }?,
	fastUntil: number?
): number
	local e = if ends then ends[name] or ends[groupOf[name] or name] else nil
	local speed = if fast then fast[name] else nil
	if speed and #keys >= 2 then
		return PoseMath.jointTimeFast(
			keys,
			t,
			d,
			e,
			keys[2].t,
			speed,
			fastScaleDelays,
			if finishes then finishes[name] else nil,
			fastUntil
		)
	end
	return PoseMath.jointTime(keys, t, d, e)
end

-- A-241 / A-243: joint `name`'s own clock at shot time `t` with sampleKeys' arguments (delays, ends, fast joints): the
-- key time that joint is drawn at, so a check can tell which key segment a joint is in on a frame (PoseGuard.fastAllowed).
function PoseMath.jointClock(
	keys: { Key },
	t: number,
	name: string,
	delays: { [string]: number }?,
	ends: { [string]: number }?,
	fast: { [string]: number }?,
	fastScaleDelays: boolean?,
	fastUntil: number?
): number
	local d = if delays then delays[name] or delays[groupOf[name] or name] or 0 else 0
	local finishes = if fast and fastScaleDelays
		then PoseMath.fastFinishes(delays, ends, fast, PoseMath.FastTieFrame)
		else nil
	return jointClock(keys, t, name, d, ends, fast, fastScaleDelays, finishes, fastUntil)
end

-- A-246: the time of the first key named `pose` (nil when the key isn't active), e.g. a def's FastUntil key.
function PoseMath.keyTimeOf(keys: { NamedKey }, pose: string?): number?
	if pose == nil then
		return nil
	end
	for _, k in keys do
		if k.pose == pose then
			return k.t
		end
	end
	return nil
end

-- T-077 `fast` (joint name -> speed): those joints use jointTimeFast with the contact at keys[2] (the first window's key).
-- T-078 `fastScaleDelays`: their delays divide by the speed too, with fastFinishes' chain order.
-- A-246 `fastUntil`: the key time where the fast joints' speed-up ends (PoseMath.jointTimeFast `untilT`).
function PoseMath.sampleKeys(
	keys: { Key },
	t: number,
	delays: { [string]: number }?,
	easing: string?,
	ends: { [string]: number }?,
	slerp: { [string]: boolean }?,
	fast: { [string]: number }?,
	fastScaleDelays: boolean?,
	fastUntil: number?
): Pose
	assert(#keys >= 1, "PoseMath.sampleKeys: no keys")
	local names: { [string]: boolean } = {}
	for _, k in keys do
		for name in k.pose do
			names[name] = true
		end
	end
	local out: Pose = {}
	local finishes = if fast and fastScaleDelays
		then PoseMath.fastFinishes(delays, ends, fast, PoseMath.FastTieFrame)
		else nil
	for name in names do
		local d = 0
		if delays then
			d = delays[name] or delays[groupOf[name] or name] or 0
		end
		local jt = jointClock(keys, t, name, d, ends, fast, fastScaleDelays, finishes, fastUntil)
		local jp = sampleJoint(keys, name, jt, easing, slerp ~= nil and slerp[name] == true)
		local offsetDelay = if delays and name == "Root" then delays.RootOffset else nil
		if offsetDelay ~= nil then
			-- R-021: the root's offset (hip height) on its own clock, so a delayed trunk pitch doesn't hold the hips
			-- down while the legs already straighten (the feet would go through the floor).
			local oe = if ends then ends.RootOffset else nil
			local moved = sampleJoint(keys, name, PoseMath.jointTime(keys, t, offsetDelay, oe), easing, false)
			jp = { pitch = jp.pitch, yaw = jp.yaw, roll = jp.roll, offset = moved.offset }
		end
		out[name] = jp
	end
	return out
end

-- T-066: smooth sampling for the dive. Each axis of each joint (pitch / roll / yaw, offset X / Y / Z) follows a cubic
-- Hermite curve through the keys with Catmull-Rom tangents (interior key i: (p[i+1] - p[i-1]) / (t[i+1] - t[i-1]);
-- zero at the first and last key), so velocities don't stop at the keys (C1) the way the eased hold-then-move segments
-- do. An axis missing from a key counts as 0 there (nil when no key has it).
local AXES = { "pitch", "roll", "yaw" }

local function hermite(p0: number, p1: number, m0: number, m1: number, h: number, u: number): number
	local u2 = u * u
	local u3 = u2 * u
	return (2 * u3 - 3 * u2 + 1) * p0
		+ (u3 - 2 * u2 + u) * h * m0
		+ (3 * u2 - 2 * u3) * p1
		+ (u3 - u2) * h * m1
end

local function splineValue(times: { number }, values: { number }, t: number): number
	local n = #times
	if t <= times[1] then
		return values[1]
	elseif t >= times[n] then
		return values[n]
	end
	local i = 2
	while times[i] <= t do
		i += 1
	end
	local function tangent(k: number): number
		if k <= 1 or k >= n then
			return 0
		end
		return (values[k + 1] - values[k - 1]) / (times[k + 1] - times[k - 1])
	end
	local h = times[i] - times[i - 1]
	return hermite(values[i - 1], values[i], tangent(i - 1), tangent(i), h, (t - times[i - 1]) / h)
end

-- T-066 §9 lag for the spline: the joint runs `lag` s behind the shot's clock in the middle of the timeline, ramping in
-- over the first segment and out over the last (smoothstep), so every joint still starts at the first key and ends on
-- the last one with the rest of the body, and the clock stays C1 (no velocity jump from the lag). The lag is capped at
-- ramp / 3 so the warped clock never runs below half speed or backwards.
function PoseMath.splineTime(keys: { Key }, t: number, lag: number): number
	local n = #keys
	if lag <= 0 or n < 3 then
		return t
	end
	local t0, t1, tLast, tPrev = keys[1].t, keys[2].t, keys[n].t, keys[n - 1].t
	local rampIn, rampOut = t1 - t0, tLast - tPrev
	local d = math.min(lag, rampIn / 3, rampOut / 3)
	local function smooth(x: number): number
		x = math.clamp(x, 0, 1)
		return x * x * (3 - 2 * x)
	end
	return t - d * smooth((t - t0) / rampIn) * smooth((tLast - t) / rampOut)
end

function PoseMath.sampleSpline(keys: { Key }, t: number, lags: { [string]: number }?): Pose
	assert(#keys >= 1, "PoseMath.sampleSpline: no keys")
	local names: { [string]: boolean } = {}
	for _, k in keys do
		for name in k.pose do
			names[name] = true
		end
	end
	local times: { number } = {}
	for i, k in keys do
		times[i] = k.t
	end
	local out: Pose = {}
	for name in names do
		local lag = if lags then lags[name] or lags[groupOf[name] or name] or 0 else 0
		local tj = PoseMath.splineTime(keys, t, lag)
		local jp: JointPose = {}
		for _, axis in AXES do
			local values: { number } = {}
			local any = false
			for i, k in keys do
				local v = (k.pose[name] or {} :: any)[axis]
				any = any or v ~= nil
				values[i] = v or 0
			end
			if any then
				(jp :: any)[axis] = splineValue(times, values, tj)
			end
		end
		local xs, ys, zs = {}, {}, {}
		local anyOffset = false
		for i, k in keys do
			local o = (k.pose[name] or {} :: JointPose).offset
			anyOffset = anyOffset or o ~= nil
			local v = o or Vector3.zero
			xs[i], ys[i], zs[i] = v.X, v.Y, v.Z
		end
		if anyOffset then
			jp.offset = Vector3.new(
				splineValue(times, xs, tj),
				splineValue(times, ys, tj),
				splineValue(times, zs, tj)
			)
		end
		out[name] = jp
	end
	return out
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

-- A-134: toCFrame's rotation Rx(p) * Rz(roll) * Ry(y) (radians, side signs already applied) as nine plain numbers, row
-- major. The leg maths below runs on these instead of CFrames: on Roblox a CFrame is GC userdata, and legIK / footPlant /
-- footSpacing built ~250 KB of them per client frame at 12 characters (T-139 pose_bench). f64 numbers instead of
-- CFrame's f32, so the results match the CFrame chain closely, not bit for bit: legVector / footSpacing <= 1e-5 stud,
-- footPlant <= 1e-4 deg, a converged legIK <= 0.005 deg (tests/PoseRefLegs; an unconverged legIK, Q-092).
local function rotationOf(
	p: number,
	roll: number,
	y: number
): (number, number, number, number, number, number, number, number, number)
	local cp, sp = math.cos(p), math.sin(p)
	local cr, sr = math.cos(roll), math.sin(roll)
	local cy, sy = math.cos(y), math.sin(y)
	-- Rz(r) * Ry(y): rows (cr cy, -sr, cr sy), (sr cy, cr, sr sy), (-sy, 0, cy); then Rx(p) mixes the last two rows
	local b10, b11, b12 = sr * cy, cr, sr * sy
	return cr * cy,
		-sr,
		cr * sy,
		cp * b10 + sp * sy,
		cp * b11,
		cp * b12 - sp * cy,
		sp * b10 - cp * sy,
		sp * b11,
		sp * b12 + cp * cy
end

-- A-134: a joint's rotation (toCFrame's, without the offset) as nine numbers.
local function jointRotation(
	name: string,
	jp: JointPose
): (number, number, number, number, number, number, number, number, number)
	local rollSign, yawSign = sideSigns(name)
	return rotationOf(
		math.rad(jp.pitch or 0),
		math.rad((jp.roll or 0) * rollSign),
		math.rad((jp.yaw or 0) * yawSign)
	)
end
-- T-180: jointRotation for pure callers that run their own short FK on plain numbers (RunCycle.reach): toCFrame's
-- rotation, row major, side signs applied.
PoseMath.jointRotation = jointRotation

-- A-134: the ankle relative to the hip in the Root's own frame, H * ((0, -thigh, 0) + K * (0, -shin, 0)), for hip
-- angles (hp, hr, hy) and knee angles (kp, kr) in radians with the side signs applied. K * (0, -shin, 0) is -shin x K's
-- middle column (-sin kr, cos kp cos kr, sin kp cos kr); the knee's yaw turns about that axis, so it drops out.
local function legLocal(
	hp: number,
	hr: number,
	hy: number,
	kp: number,
	kr: number,
	thigh: number,
	shin: number
): (number, number, number)
	local ckr = math.cos(kr)
	local sx = shin * math.sin(kr)
	local sy = -thigh - shin * math.cos(kp) * ckr
	local sz = -shin * math.sin(kp) * ckr
	local h00, h01, h02, h10, h11, h12, h20, h21, h22 = rotationOf(hp, hr, hy)
	return h00 * sx + h01 * sy + h02 * sz, h10 * sx + h11 * sy + h12 * sz, h20 * sx + h21 * sy + h22 * sz
end

-- A-134: legLocal for a side's hip / knee JointPoses (degrees, sheet signs).
local function legOf(
	side: string,
	hip: JointPose,
	knee: JointPose,
	thigh: number,
	shin: number
): (number, number, number)
	local hipRoll, hipYaw = sideSigns(SIDE_HIP[side])
	local kneeRoll = sideSigns(SIDE_KNEE[side])
	return legLocal(
		math.rad(hip.pitch or 0),
		math.rad((hip.roll or 0) * hipRoll),
		math.rad((hip.yaw or 0) * hipYaw),
		math.rad(knee.pitch or 0),
		math.rad((knee.roll or 0) * kneeRoll),
		thigh,
		shin
	)
end

-- A-134: M^T v for a nine-number rotation M (into M's own frame, as CFrame:VectorToObjectSpace).
local function intoFrame(
	m00: number,
	m01: number,
	m02: number,
	m10: number,
	m11: number,
	m12: number,
	m20: number,
	m21: number,
	m22: number,
	x: number,
	y: number,
	z: number
): (number, number, number)
	return m00 * x + m10 * y + m20 * z, m01 * x + m11 * y + m21 * z, m02 * x + m12 * y + m22 * z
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
	-- A-134: u = K^T H^T R^T (0, 1, 0) in plain numbers (R^T up = the Root rotation's middle row); no CFrames.
	local out: Pose = table.clone(pose)
	local _, _, _, r10, r11, r12 = jointRotation("Root", pose.Root or EMPTY_JOINT)
	for _, side in SIDES do
		local hipName, kneeName = SIDE_HIP[side], SIDE_KNEE[side]
		local h00, h01, h02, h10, h11, h12, h20, h21, h22 =
			jointRotation(hipName, pose[hipName] or EMPTY_JOINT)
		local vx, vy, vz = intoFrame(h00, h01, h02, h10, h11, h12, h20, h21, h22, r10, r11, r12)
		local k00, k01, k02, k10, k11, k12, k20, k21, k22 =
			jointRotation(kneeName, pose[kneeName] or EMPTY_JOINT)
		local ux, uy, uz = intoFrame(k00, k01, k02, k10, k11, k12, k20, k21, k22, vx, vy, vz)
		local rollSign = if side == "Left" then -1 else 1
		local ankleName = SIDE_ANKLE[side]
		local sheetAnkle = pose[ankleName]
		local ankle: JointPose = if sheetAnkle then table.clone(sheetAnkle) else {}
		local roll
		if keepPitch then
			local p = math.rad(ankle.pitch or 0)
			roll = math.deg(math.atan2(-ux, uy * math.cos(p) + uz * math.sin(p)))
		else
			ankle.pitch = math.deg(math.atan2(uz, uy))
			roll = math.deg(math.asin(math.clamp(-ux, -1, 1)))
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

-- Joint value (sheet convention) -> Motor6D.Transform. Rotation order: yaw first, then roll, then pitch (all in the
-- parent joint frame), so a limb twists about its own long axis, then abducts, then flexes.
-- T-139 suspect 1 step 3: one CFrame built from the nine numbers of jointRotation (A-134's Rx(p) * Rz(roll) * Ry(y)),
-- not three CFrame.Angles and two or three products. On Roblox a CFrame is GC userdata, and this runs ~190 times per
-- client frame at 12 characters (tests/PoseBench). f64 maths then one f32 store, so it matches the old product chain
-- (tests/PoseRefCFrame) to ~1e-7 per component, not bit for bit (tests/PoseBench.spec).
function PoseMath.toCFrame(name: string, jp: JointPose): CFrame
	local r00, r01, r02, r10, r11, r12, r20, r21, r22 = jointRotation(name, jp)
	local offset = jp.offset
	if offset then
		return CFrame.new(offset.X, offset.Y, offset.Z, r00, r01, r02, r10, r11, r12, r20, r21, r22)
	end
	return CFrame.new(0, 0, 0, r00, r01, r02, r10, r11, r12, r20, r21, r22)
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
				hi = math.max(hi, PoseMath.COCKING_SHOULDER_YAW_MAX)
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
-- roll (Root / Waist / Neck: + = left / right of the character) flip, and so does every offset's X (R-209 item 2: limbs too).
function PoseMath.mirror(pose: Pose): Pose
	local out: Pose = {}
	for name, jp in pose do
		local other = if string.sub(name, 1, 4) == "Left"
			then "Right" .. string.sub(name, 5)
			elseif string.sub(name, 1, 5) == "Right" then "Left" .. string.sub(name, 6)
			else nil
		if other ~= nil then
			-- R-209 item 2: a limb's offset is in torso axes (toCFrame adds it as is, no per-side sign), so the other
			-- side's slide flips X ("in" on the right is -X, on the left +X). A joint without one is shared as it is.
			local offset = jp.offset
			out[other] = if offset and offset.X ~= 0
				then {
					pitch = jp.pitch,
					yaw = jp.yaw,
					roll = jp.roll,
					offset = Vector3.new(-offset.X, offset.Y, offset.Z),
				}
				else jp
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

export type PhaseKey = { t: number, pose: string, Easing: string? } -- T-181 part 2: as NamedKey
export type DivePhases = {
	Lunge: number,
	PushOff: number,
	KickRise: number,
	Contact: number,
	ContactHold: number, -- T-186 part C slice 2: the moving hold's key (DiveContactHold), s from the start
	Land: number,
	Slide: number,
	KickPeak: number,
	RecoverTime: number,
	HandsUnder: number,
	Push: number,
}

-- T-106 §10.7c: the pancake-dive timeline as one-shot keys (pose names) for a dive lasting `total` seconds
-- (Dive.Duration + Dive.Recovery). The seven measured keys of the reference sit at fixed times from the start: lunge ->
-- push-off (arms overhead) -> kick rises -> pancake contact (the hit window) -> the contact held (T-186: a moving hold,
-- the reach a little further) -> chest lands -> slide (hips down) -> kick
-- peak; the body drifts slowly to DiveSlideEnd at the recovery start (diveRecoverAt), then hands under the shoulders
-- (+HandsUnder) -> push-up with the knees under (+Push) -> Ready over the last phases.RecoverTime. Every consecutive
-- pair of keys is a different pose (no frozen segment). When the dive is too short for the drift, the recovery starts
-- right after the kick peak and the timeline runs past `total`. Keys are strictly increasing.
function PoseMath.diveRecoverAt(total: number, phases: DivePhases): number
	return math.max(total - phases.RecoverTime, phases.KickPeak + 1e-3)
end

-- A-068: the hip that gets the dive's kick-extension exception (PoseMath.DIVE_KICK_HIP_EXT_MAX) `t` seconds into a
-- dive lasting `total`: the kick leg (the reach side: Right, Left when `mirror`) from KickRise up to the recovery start;
-- nil outside that window. The hips have no spline lag, so the window is on the shot clock itself.
function PoseMath.diveKickHip(t: number, total: number, phases: DivePhases, mirror: boolean): string?
	if t >= phases.KickRise and t < PoseMath.diveRecoverAt(total, phases) then
		return if mirror then "LeftHip" else "RightHip"
	end
	return nil
end

function PoseMath.diveKeys(total: number, phases: DivePhases): { PhaseKey }
	local recoverAt = PoseMath.diveRecoverAt(total, phases)
	return {
		{ t = 0, pose = "@from" },
		{ t = phases.Lunge, pose = "DiveLunge" },
		{ t = phases.PushOff, pose = "DivePushOff" },
		{ t = phases.KickRise, pose = "DiveKickRise" },
		{ t = phases.Contact, pose = "DiveContact" },
		{ t = phases.ContactHold, pose = "DiveContactHold" }, -- T-186: the contact held, still moving (§3)
		{ t = phases.Land, pose = "DiveLand" },
		{ t = phases.Slide, pose = "DiveSlide" },
		{ t = phases.KickPeak, pose = "DiveKickPeak" },
		{ t = recoverAt, pose = "DiveSlideEnd" },
		{ t = recoverAt + phases.HandsUnder, pose = "DiveHandsUnder" },
		{ t = recoverAt + phases.Push, pose = "DivePush" },
		{ t = recoverAt + phases.RecoverTime, pose = "Ready" },
	}
end

-- T-045 / T-106 §10.7c: does the dive reach with the left arm? The ball (`ballLocal`: ball - root in the character's
-- root space, X right) on the left of the dive line -> true; no ball or straight ahead -> false (the sheet's default
-- right reach). The kick leg goes with the reach arm and the step leg is the other one, so the mirrored sheet swaps both.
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

-- T-059 idle breathing (Config.Anim.IdleBreath, read through Tune).
export type IdleBreathParams = {
	Inhale: number,
	WaistLift: number,
	WaistRise: number,
	NeckLift: number,
	Shrug: number,
	LegRise: number,
	ArmFlare: number,
	ArmLag: number,
}

-- T-059: breaths per second at `staminaFraction` (0..1): TiredRate when empty, Rate when full, linear between.
function PoseMath.idleBreathRate(staminaFraction: number, rate: number, tiredRate: number): number
	return tiredRate + (rate - tiredRate) * math.clamp(staminaFraction, 0, 1)
end

-- T-186 §6: the Recharge breath rate (Hz) at `staminaFraction` (0..1): `rate` (Config.Anim.Breath.Rate) when empty,
-- slowing linearly to `fullRate` (Breath.FullRate) when full, so the breathing tells how near full the player is. The
-- same line as idleBreathRate. Advance the phase with advanceBreathPhase so a changing rate never jumps the breath.
function PoseMath.rechargeBreathRate(staminaFraction: number, rate: number, fullRate: number): number
	return PoseMath.idleBreathRate(staminaFraction, fullRate, rate)
end

-- T-059: the breath phase (0..1) after `dt` s at `rate` Hz. Phase-continuous: a rate change only changes how fast
-- the phase moves from here on, never where it is.
function PoseMath.advanceBreathPhase(phase: number, rate: number, dt: number): number
	return (phase + rate * math.max(dt, 0)) % 1
end

-- T-059: a fixed 0..1 start phase per character key (UserId or name), so players standing together don't breathe in
-- sync. A polynomial string hash (exact in doubles: every step stays below 2^31), folded to 0..1.
function PoseMath.breathPhaseOffset(key: string): number
	local h = 7
	for i = 1, #key do
		h = (h * 131 + string.byte(key, i)) % 1000003
	end
	return ((h * 7919) % 10007) / 10007
end

-- T-059 (9:25 PM final spec): the arm flare's phase. Its peak (breathCurve's peak at `inhale`) comes `lag` of a breath
-- after the upper body's rise peak (phase `inhale`), so the arms trail the chest. A share of the cycle, not seconds:
-- the phase is advanced at a rate that follows stamina, and a jump / dive drops stamina up to 15 % in one frame, so a
-- seconds lag (x the current rate) would jump the arms; a share stays phase-continuous at every rate change.
function PoseMath.armFlarePhase(phase: number, lag: number): number
	return (phase - lag) % 1
end

-- T-059 idle breath layer (a delta to add on `hold` with addRaw) at breath `phase` (0..1) and `rate` Hz, scaled by
-- `amp` (1 = the Idle hold, 0.5 = the half layer on Ready / Stance / BlockReady / SetReady; 0 = an empty delta).
-- b = breathCurve(phase): 0 exhaled, 1 at the inhale peak. T-172: the rise comes from the legs. The body stands at the
-- hold's height at the peak and sits LegRise x amp studs lower at the exhale bottom (Root offset -dip x (1 - b)) with
-- both feet planted: each leg is solved with legIK (thigh / shin from the rig) so its ankle stays on the floor point the
-- hold puts it on (footPlant then levels the soles). The Waist offset (+ WaistRise x b studs) is kept as a knob at 0:
-- it opens the R15 waist seam as tall as the rise. The chest lifts (Waist pitch + WaistLift x b), the head stays level (Neck + NeckLift x b), the shoulders shrug
-- Shrug x b studs, and the arms flare out (shoulder roll + ArmFlare x the arm curve, armFlarePhase: ArmLag of a breath
-- after the rise peak). `rate` is not read (the lag is a share of the cycle); kept so every caller passes the live rate.
function PoseMath.idleBreathLayer(
	hold: Pose,
	phase: number,
	_rate: number,
	amp: number,
	thigh: number,
	shin: number,
	p: IdleBreathParams
): Pose
	if amp <= 0 then
		return {}
	end
	local b = PoseMath.breathCurve(phase, 1, p.Inhale)
	local arm = PoseMath.breathCurve(PoseMath.armFlarePhase(phase, p.ArmLag), 1, p.Inhale)
	local dip = p.LegRise * amp * (1 - b)
	local delta: Pose = {
		Root = { offset = Vector3.new(0, -dip, 0) },
		Waist = { pitch = p.WaistLift * amp * b, offset = Vector3.new(0, p.WaistRise * amp * b, 0) },
		Neck = { pitch = p.NeckLift * amp * b },
	}
	for _, side in { "Left", "Right" } do
		delta[side .. "Shoulder"] = {
			roll = p.ArmFlare * amp * arm,
			offset = Vector3.new(0, p.Shrug * amp * b, 0),
		}
	end
	if dip > 1e-6 then
		local rootRot = PoseMath.toCFrame("Root", hold.Root or {}).Rotation
		for _, side in { "Left", "Right" } do
			local hip: JointPose = hold[side .. "Hip"] or {}
			local knee: JointPose = hold[side .. "Knee"] or {}
			local base = PoseMath.legVector(side, rootRot, hip, knee, thigh, shin)
			-- the Root drops by dip, so the ankle rises by dip relative to the hip
			local target = base + Vector3.new(0, dip, 0)
			-- a straight knee has no length gradient (legIK would stall): start the solve from a bend
			local seedHip, seedKnee = hip, knee
			if (knee.pitch or 0) > -10 then
				seedHip = { pitch = (hip.pitch or 0) + 10, roll = hip.roll, yaw = hip.yaw }
				seedKnee = { pitch = -20 }
			end
			local pitch, roll, kneePitch =
				PoseMath.legIK(side, rootRot, seedHip, seedKnee, thigh, shin, target)
			delta[side .. "Hip"] = { pitch = pitch - (hip.pitch or 0), roll = roll - (hip.roll or 0) }
			delta[side .. "Knee"] = { pitch = kneePitch - (knee.pitch or 0) }
		end
	end
	return delta
end

-- T-181 part 2 (MOTION_WEIGHT_BALANCE §3.2): the landing's size from the impact. Config.Anim.LandScale, read through Tune.
export type LandScaleParams = { RefVy: number, Min: number, Max: number, SpikeMul: number }

-- T-181 part 2: the landing key's scale for a touchdown at vertical speed `vy` (studs/s, the last airborne frame's; the
-- sign is ignored): |vy| / RefVy, x SpikeMul when the jump had a spike, clamped to [Min, Max] (a spike at the top
-- speed still stops at Max). A hop lands at Min, a full block jump near 1, a full spike at Max.
function PoseMath.landScale(vy: number, spike: boolean, p: LandScaleParams): number
	local s = math.abs(vy) / math.max(p.RefVy, 1e-3)
	if spike then
		s *= p.SpikeMul
	end
	return math.clamp(s, p.Min, math.max(p.Max, p.Min))
end

-- T-181 part 2: the landing key `pose` (expanded) at scale `s`. Every angle and offset is scaled by s (Root dip, trunk,
-- arms; PoseMath.scale), except the legs: each leg is re-solved with legIK so its ankle sits where the s = 1 key puts it
-- relative to the floor (the Root's s x dip moves the hip; the ankle stays). So a small landing straightens the legs and
-- a big one folds them further, and the soles stay on the floor at every scale (the unscaled key is fitted to the floor,
-- T-181 part 1). The hip's own move with the scaled Root pitch is left out (soles within 0.001 stud of the s = 1 key, 0.4 .. 1.3).
-- `s` = 1 returns `pose` itself.
function PoseMath.landingKey(pose: Pose, s: number, thigh: number, shin: number): Pose
	if math.abs(s - 1) < 1e-6 then
		return pose
	end
	local out = PoseMath.scale(pose, s)
	local rootPose: JointPose = pose.Root or {}
	local dipY = if rootPose.offset then rootPose.offset.Y else 0
	local rot1 = PoseMath.toCFrame("Root", rootPose).Rotation
	local rotS = PoseMath.toCFrame("Root", out.Root or {}).Rotation
	-- the Root sits (s - 1) x dipY higher at scale s, so the ankle moves (1 - s) x dipY relative to the hip
	local rise = Vector3.new(0, (1 - s) * dipY, 0)
	for _, side in SIDES do
		local hipName, kneeName = SIDE_HIP[side], SIDE_KNEE[side]
		local hip: JointPose = pose[hipName] or {}
		local knee: JointPose = pose[kneeName] or {}
		local target = PoseMath.legVector(side, rot1, hip, knee, thigh, shin) + rise
		local pitch, roll, kneePitch = PoseMath.legIK(side, rotS, hip, knee, thigh, shin, target)
		out[hipName] = { pitch = pitch, roll = roll, yaw = hip.yaw }
		out[kneeName] = { pitch = kneePitch, yaw = knee.yaw, roll = knee.roll }
	end
	return out
end

-- T-181 part 3 (MOTION_WEIGHT_BALANCE §3.3): where each ankle is, relative to the Root joint's pivot (HumanoidRootPart
-- frame, X right, Y up, -Z forward), for `pose`. The hips sit `hipHalfWidth` either side of the pivot on the
-- LowerTorso's X axis (R15: the hip attachments and the root attachment share their height), so a Root offset or turn
-- carries them along; the legs hang from there (legVector, straight `thigh` / `shin` segments).
export type FeetPin = { Left: Vector3, Right: Vector3 }
function PoseMath.anklePoints(pose: Pose, hipHalfWidth: number, thigh: number, shin: number): FeetPin
	local rootCF = PoseMath.toCFrame("Root", pose.Root or EMPTY_JOINT)
	local rot = rootCF.Rotation
	local out = {} :: any
	for _, side in SIDES do
		local hipX = if side == "Left" then -hipHalfWidth else hipHalfWidth
		out[side] = rootCF * Vector3.new(hipX, 0, 0)
			+ PoseMath.legVector(
				side,
				rot,
				pose[SIDE_HIP[side]] or EMPTY_JOINT,
				pose[SIDE_KNEE[side]] or EMPTY_JOINT,
				thigh,
				shin
			)
	end
	return out :: FeetPin
end

-- T-181 part 3: the pin a grounded one-shot keeps (pinFeet): each ankle point of `pose` (the pose on screen at the
-- shot's start) and how far each leg may reach: reach x (thigh + shin), or the leg's own hip-to-ankle length at the
-- start when that is longer (a hold standing straighter than `reach` keeps its legs at frame 0: no knee pop). The rig's
-- hip half width and thigh / shin lengths go with it (pinFeet solves on the same rig).
-- T-268 B1: `maxDrop` (optional, studs) caps the Root drop pinFeet may add for this pin (Anim.FootPin.MaxDrop); a pin
-- further off than that leaves the legs reaching short (the feet off the floor) instead of the hips sinking into it.
export type FeetReach = {
	pin: FeetPin,
	Left: number,
	Right: number,
	hipHalfWidth: number,
	thigh: number,
	shin: number,
	maxDrop: number?,
}
function PoseMath.feetPin(
	pose: Pose,
	reach: number,
	hipHalfWidth: number,
	thigh: number,
	shin: number,
	maxDrop: number?
): FeetReach
	local pin = PoseMath.anklePoints(pose, hipHalfWidth, thigh, shin)
	local rootCF = PoseMath.toCFrame("Root", pose.Root or EMPTY_JOINT)
	local len = (thigh + shin) * math.clamp(reach, 0.5, 1)
	local out =
		{ pin = pin, hipHalfWidth = hipHalfWidth, thigh = thigh, shin = shin, maxDrop = maxDrop } :: any
	for _, side in SIDES do
		local hipPos = rootCF * Vector3.new(if side == "Left" then -hipHalfWidth else hipHalfWidth, 0, 0)
		out[side] = math.max(len, ((pin :: any)[side] - hipPos).Magnitude)
	end
	return out :: FeetReach
end

-- T-181 part 3: how much of the foot pin applies at shot time `t` for keys `keys` (the shot's own easing `easing`):
-- 1 until the key before a final "@hold", then it eases to 0 with that last segment's easing, so the legs hand back
-- to the hold's own feet on the shot's last frame (no pop when the shot ends). A shot that doesn't end on "@hold"
-- keeps the pin to its end.
function PoseMath.pinWeight(keys: { NamedKey }, t: number, easing: string?): number
	local n = #keys
	local last = keys[n]
	if n < 2 or last.pose ~= "@hold" then
		return 1
	end
	local t0 = keys[n - 1].t
	if t <= t0 then
		return 1
	end
	if t >= last.t then
		return 0
	end
	return 1 - PoseMath.ease(last.Easing or easing, (t - t0) / math.max(last.t - t0, 1e-6))
end

-- T-181 part 3: `pose` (a sampled grounded one-shot) with each leg re-solved by legIK so its ankle sits at the pinned
-- point (`feet`, feetPin of the pose on screen at the shot's start) blended by `w` (0 = the pose's own ankle, 1 = the pinned
-- point). The Root's offsets and turns stay, so a Root Z offset becomes a real weight shift over still feet instead of
-- sliding both feet along. Planted feet also cap how far the body can rise: when a point is further from its hip than
-- its reach (feetPin: Anim.FootPin.Reach x (thigh + shin), < 1 keeps a knee bend), the Root drops just enough for both legs to
-- reach it. Hip yaw and the knee's yaw / roll are kept; ankles are left to footPlant. w <= 0 returns `pose` itself.
-- T-181 part 4 (A-189 item 2): `release` (optional) = the pose the shot hands back to (its "@hold" key). While w < 1 the
-- target is then lerp(the release pose's ankles, pin, w) instead of the sampled pose's own ankles: those ride the
-- shot's Root shift mid-blend, so a hold whose feet are the pin's slid them up to 0.14 and back (Q-139 item 2). The
-- release pose's ankles are where the legs end, so the feet go straight from the pin to them (not at all when equal).
function PoseMath.pinFeet(pose: Pose, feet: FeetReach, w: number, release: Pose?): Pose
	if w <= 0 then
		return pose
	end
	local hipHalfWidth, thigh, shin = feet.hipHalfWidth, feet.thigh, feet.shin
	local rootJ: JointPose = pose.Root or EMPTY_JOINT
	local rootCF = PoseMath.toCFrame("Root", rootJ)
	local rot = rootCF.Rotation
	local out = table.clone(pose)
	-- the targets (pivot frame) and the Root drop that brings both within their reach
	local pin = feet.pin
	local released = if release and w < 1
		then PoseMath.anklePoints(release, hipHalfWidth, thigh, shin)
		else nil
	local targets = {} :: { [string]: Vector3 }
	local drop = 0
	for _, side in SIDES do
		local hip: JointPose = pose[SIDE_HIP[side]] or EMPTY_JOINT
		local knee: JointPose = pose[SIDE_KNEE[side]] or EMPTY_JOINT
		local hipPos = rootCF * Vector3.new(if side == "Left" then -hipHalfWidth else hipHalfWidth, 0, 0)
		local own = if released
			then (released :: any)[side] :: Vector3
			else hipPos + PoseMath.legVector(side, rot, hip, knee, thigh, shin)
		local target = own:Lerp((pin :: any)[side] :: Vector3, math.min(w, 1))
		targets[side] = target
		local v = target - hipPos
		local flat = v.X * v.X + v.Z * v.Z
		local reachLen = (feet :: any)[side] :: number
		local need = if flat < reachLen * reachLen then -v.Y - math.sqrt(reachLen * reachLen - flat) else -v.Y
		drop = math.max(drop, need)
	end
	local maxDrop = feet.maxDrop
	if maxDrop and maxDrop >= 0 and drop > maxDrop then
		drop = maxDrop -- T-268 B1: never the hips into the floor for a pin out of the legs' reach
	end
	if drop > 1e-6 then
		local offset = rootJ.offset or Vector3.zero
		out.Root = {
			pitch = rootJ.pitch,
			roll = rootJ.roll,
			yaw = rootJ.yaw,
			offset = offset - Vector3.new(0, drop, 0),
		}
		rootCF = rootCF - Vector3.new(0, drop, 0)
	end
	for _, side in SIDES do
		local hipName, kneeName = SIDE_HIP[side], SIDE_KNEE[side]
		local hip: JointPose = pose[hipName] or EMPTY_JOINT
		local knee: JointPose = pose[kneeName] or EMPTY_JOINT
		local hipPos = rootCF * Vector3.new(if side == "Left" then -hipHalfWidth else hipHalfWidth, 0, 0)
		local target = targets[side] - hipPos
		-- a straight knee has no length gradient (legIK would stall): start the solve from a bend
		local seedHip, seedKnee = hip, knee
		if (knee.pitch or 0) > -2 then
			seedHip = { pitch = (hip.pitch or 0) + 10, roll = hip.roll, yaw = hip.yaw }
			seedKnee = { pitch = -20 }
		end
		local pitch, roll, kneePitch = PoseMath.legIK(side, rot, seedHip, seedKnee, thigh, shin, target)
		out[hipName] = { pitch = pitch, roll = roll, yaw = hip.yaw, offset = hip.offset }
		out[kneeName] = { pitch = kneePitch, yaw = knee.yaw, roll = knee.roll, offset = knee.offset }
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

-- T-186 §5: the sprint lean's weight this frame. The raw weight (sprintWeight of the ground `speed`; 0 while `grounded`
-- is false: in the air, on a dive) is reached from last frame's `prev` by PoseMath.settle over `time` s (Anim.BlendIn),
-- so the Humanoid's near-instant speed change on Shift, a landing or a dive's end can't pop the lean in 1-2 frames.
function PoseMath.sprintLeanWeight(
	prev: number,
	speed: number,
	grounded: boolean,
	walk: number,
	sprint: number,
	dt: number,
	time: number
): number
	local target = if grounded then PoseMath.sprintWeight(speed, walk, sprint) else 0
	return PoseMath.settle(prev, target, dt, time)
end

-- R-020: the shuffle layer's tunables (Config.Anim.Shuffle, read through Tune).
export type ShuffleParams = {
	CycleLength: number,
	StanceFraction: number,
	SideStanceFraction: number,
	KneeLift: number,
	RootBob: number,
}

-- R-020: one foot of the shuffle in the character's ground frame, relative to where the hold puts it (X = studs forward,
-- Y = studs to the character's right). `stance` = planted (locked to a world point), `from` = where the swing started.
-- A-139: `u` = the foot's cycle position (phase - strike) % 1 this frame; `lift` = the u its swing started at, set only
-- when the stance ended early at the leg's reach (nil = the normal lift-off at the stance share).
export type ShuffleFoot = { stance: boolean, pos: Vector2, from: Vector2, u: number?, lift: number? }
export type ShuffleFeet = { Left: ShuffleFoot, Right: ShuffleFoot }

-- T-053: the shuffle cycle's phase (0..1) after moving `speed` studs/s for `dt` s, one cycle per `cycleLength` studs.
function PoseMath.shufflePhase(phase: number, speed: number, dt: number, cycleLength: number): number
	return (phase + speed * dt / math.max(cycleLength, 1e-3)) % 1
end

-- T-211 part A (attack_serve.md S1 c): a jump charge is the approach (step-close + plant) only when the ground velocity
-- along the facing is at least `minSpeed`; moving backward or sideways at sprint speed is not an approach (the old
-- flag read the speed alone).
function PoseMath.approachFlag(velocity: Vector3, look: Vector3, minSpeed: number): boolean
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-6 then
		return false
	end
	local u = flat.Unit
	return velocity.X * u.X + velocity.Z * u.Z >= minSpeed
end

-- T-211 part A (S1 b): the step-close's left-leg lift weight `t` s into an approach charge: 1 at the charge start (the
-- left foot still swinging from the run), linear to 0 at `plantTime` (planted), 0 after. plantTime <= 0: 0 (off).
function PoseMath.approachStepWeight(t: number, plantTime: number): number
	if plantTime <= 0 then
		return 0
	end
	return math.clamp(1 - t / plantTime, 0, 1)
end

-- §10.4's last-step heel plant on an approach charge's first HeelPlantTime s: both ankles toes-up by `ankle` (before
-- T-211), or with the step-close on (`stepClose`) only the right one, the foot that just landed: the left is still in the
-- air and keeps footPlant's level foot (the run's swing leg, attack_serve.md S1 b / S4). With the step-close the right
-- foot turns `ankle` x `w` toes-up from footPlant's level foot (PoseMath.heelPlantWeight; before T-211 it snapped ~31 deg
-- in one frame at HeelPlantTime, 4530 deg/s at 144 fps). R-229: with `foot` (the rig's leg + foot: RunCycle.Leg's
-- thigh / shin / sole / halfFoot) the foot pivots on its heel instead of the ankle: the right leg is re-solved (legIK)
-- so the ankle moves up and back by what the turn swings the heel's bottom edge down and forward, and the heel stays on
-- the level foot's floor point. Without it the turn about the ankle sank the heel corner 0.19 below the level sole
-- (and the absolute +25, i.e. +27 from level before R-229, 0.32 / -0.41 on the floor).
export type HeelFoot = { thigh: number, shin: number, sole: number, halfFoot: number }
function PoseMath.approachHeelPlant(
	pose: Pose,
	ankle: number,
	stepClose: boolean,
	w: number?,
	foot: HeelFoot?
): Pose
	if not stepClose then
		local out = table.clone(pose)
		out.RightAnkle = { pitch = ankle }
		out.LeftAnkle = { pitch = ankle }
		return out
	end
	local out = PoseMath.footPlant(pose)
	local k = math.clamp(w or 1, 0, 1)
	local turn = ankle * k
	if foot and math.abs(turn) > 1e-6 then
		local level: JointPose = out.RightAnkle or EMPTY_JOINT
		local hip: JointPose = out.RightHip or EMPTY_JOINT
		local knee: JointPose = out.RightKnee or EMPTY_JOINT
		local rootRot = PoseMath.toCFrame("Root", out.Root or EMPTY_JOINT).Rotation
		local legRot = rootRot
			* PoseMath.toCFrame("RightHip", hip).Rotation
			* PoseMath.toCFrame("RightKnee", knee).Rotation
		-- the heel's bottom edge from the ankle, in the foot's frame (+Z back, the rig's foot is level at footPlant's pitch)
		local heel = Vector3.new(0, -foot.sole, foot.halfFoot)
		local flat = legRot
			* PoseMath.toCFrame("RightAnkle", { pitch = level.pitch, roll = level.roll }).Rotation
		local tilt = { pitch = (level.pitch or 0) + turn, roll = level.roll }
		local up = legRot * PoseMath.toCFrame("RightAnkle", tilt).Rotation
		local move = flat * heel - up * heel
		local target = PoseMath.legVector("Right", rootRot, hip, knee, foot.thigh, foot.shin) + move
		local pitch, roll, kneePitch =
			PoseMath.legIK("Right", rootRot, hip, knee, foot.thigh, foot.shin, target)
		out.RightHip = { pitch = pitch, roll = roll, yaw = hip.yaw }
		out.RightKnee = { pitch = kneePitch, yaw = knee.yaw, roll = knee.roll }
		out = PoseMath.footPlant(out)
	end
	local level: JointPose = out.RightAnkle or {}
	out.RightAnkle = {
		pitch = (level.pitch or 0) + turn,
		roll = level.roll, -- R-229: the level foot's roll kept (dropping it tipped one heel corner 0.1 down)
	}
	return out
end

-- T-211 part A: the heel plant's weight `t` s into an approach charge: 1 for `hold` s, then linear to 0 over `release` s.
function PoseMath.heelPlantWeight(t: number, hold: number, release: number): number
	if t < hold then
		return 1
	end
	if release <= 0 then
		return 0
	end
	return math.clamp(1 - (t - hold) / release, 0, 1)
end

-- T-211 part A (S1 a): does a grounded hold's shuffle-step layer run? `holds` = BodyAnimator's SHUFFLE_HOLDS. The
-- JumpCharge hold shuffles (planted feet lock and re-step instead of skating) except on an approach charge, whose legs
-- belong to the timed step-close.
function PoseMath.shuffleHoldOn(holds: { [string]: boolean }, holdBase: string, approach: boolean): boolean
	if holdBase == "JumpCharge" and approach then
		return false
	end
	return holds[holdBase] == true
end

-- T-053: the shuffle layer's weight 0..1 from the ground speed (0 standing, 1 at `fadeSpeed` and above).
function PoseMath.shuffleWeight(speed: number, fadeSpeed: number): number
	return math.clamp(speed / math.max(fadeSpeed, 1e-3), 0, 1)
end

-- A-154: how many times faster than the body the shuffle's foot machine (shufflePhase / shuffleFeetStep) runs, >= 1.
-- PoseMath.shuffle draws the feet at `weight` x their offsets, so a planted foot moved back by the body's own travel
-- would slide (1 - weight) x that travel below `fadeSpeed` (0.55 stud per stance at 1.6 studs/s). Fed speed / weight
-- instead, the drawn planted foot moves exactly with the floor: a steady walk below fadeSpeed keeps fadeSpeed's cadence
-- with a stride scaled by the weight. Capped at fadeSpeed / speed (never a faster cadence than at fadeSpeed), so a
-- layer just switching on (weight near 0) doesn't spin the cycle; exactly 1 at weight 1 or at / above fadeSpeed.
function PoseMath.shuffleDrive(speed: number, weight: number, fadeSpeed: number): number
	if weight >= 1 or weight <= 0 or speed <= 0 then
		return 1
	end
	return math.max(1, math.min(1 / weight, fadeSpeed / speed))
end

-- T-088: a practice bot's root is anchored and moved by CFrame (BotService), so its AssemblyLinearVelocity reads 0.
-- The client observes it instead: the finite difference of the replicated root position, exponentially smoothed
-- with time constant `tau` (s; frame-rate independent). `dt <= 0` keeps `prevVel`; no previous position, or a move
-- of more than `maxStep` studs in one frame (a teleport / respawn, Net.MaxRootStep), gives zero.
function PoseMath.observedVelocity(
	prevPos: Vector3?,
	pos: Vector3,
	dt: number,
	prevVel: Vector3,
	tau: number,
	maxStep: number
): Vector3
	if dt <= 0 then
		return prevVel
	end
	if prevPos == nil then
		return Vector3.zero
	end
	local d = pos - prevPos
	if d.Magnitude > maxStep then
		return Vector3.zero
	end
	local a = 1 - math.exp(-dt / math.max(tau, 1e-3))
	return prevVel + (d / dt - prevVel) * a
end

-- T-053: move `current` toward `target` by at most dt / `time` (a full 1 -> 0 settle takes `time` s, no pop).
function PoseMath.settle(current: number, target: number, dt: number, time: number): number
	local step = dt / math.max(time, 1e-3)
	if target > current then
		return math.min(target, current + step)
	end
	return math.max(target, current - step)
end

-- R-020: the hip angles (degrees) that put a foot `dFwd` studs forward and `dSide` studs out of a leg `legLen` long
-- hanging straight below the hip: pitch = atan2(dFwd, legLen), roll = atan2(dSide, legLen). legIK starts from it.
function PoseMath.lockHip(dFwd: number, dSide: number, legLen: number): (number, number)
	return math.deg(math.atan2(dFwd, legLen)), math.deg(math.atan2(dSide, legLen))
end

-- R-020: the ankle relative to the hip joint, in the root (HumanoidRootPart) frame, for a leg of straight `thigh` /
-- `shin` segments under Root rotation `rootRot` (X right, Y up, -Z forward).
function PoseMath.legVector(
	side: string,
	rootRot: CFrame,
	hip: JointPose,
	knee: JointPose,
	thigh: number,
	shin: number
): Vector3
	-- A-134: plain-number leg, one Vector3 out (the root rotation read once, no CFrame products)
	local x, y, z = legOf(side, hip, knee, thigh, shin)
	local _, _, _, r00, r01, r02, r10, r11, r12, r20, r21, r22 = rootRot:GetComponents()
	return Vector3.new(r00 * x + r01 * y + r02 * z, r10 * x + r11 * y + r12 * z, r20 * x + r21 * y + r22 * z)
end

-- 3x3 determinant of the rows (a, b, c), (d, e, f), (g, h, i). T-139 step 2 (a): plain numbers, no matrix tables
-- (legIK ran ~30 tables per Gauss-Newton step); the operation order is the old table version's, so results are
-- bit-identical.
local function det3(
	a: number,
	b: number,
	c: number,
	d: number,
	e: number,
	f: number,
	g: number,
	h: number,
	i: number
): number
	return a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
end

local HIP_NAME = { Left = "LeftHip", Right = "RightHip" }
local KNEE_NAME = { Left = "LeftKnee", Right = "RightKnee" }

-- R-020: two-link leg IK. Hip pitch / roll and knee pitch (degrees; the hold's hip yaw is kept) that put the ankle at
-- `target` (relative to the hip, root frame, as legVector). Damped Gauss-Newton from the hold's angles plus the
-- lockHip guess; every step stays inside the §8 hip / knee ranges, so an out-of-reach target ends on the nearest
-- reachable point (leg straight or at a limit).
function PoseMath.legIK(
	side: string,
	rootRot: CFrame,
	hip: JointPose,
	knee: JointPose,
	thigh: number,
	shin: number,
	target: Vector3
): (number, number, number)
	-- T-139 step 2 (a): no tables per call or per step. A-134: no CFrames or Vector3s either: the solve runs in the
	-- Root's own frame (the target turned into it once; a rotation keeps lengths and dot products, so J^T J and J^T r
	-- are the same), on legLocal's plain numbers. A converged solve is within 0.005 deg of the CFrame version; an
	-- unconverged one (8 steps end on a limit / short of the target) is the same quality but not the same point (Q-092).
	local hipName, kneeName = HIP_NAME[side], KNEE_NAME[side]
	local hipLimit, kneeLimit = PoseMath.Limits[hipName], PoseMath.Limits[kneeName]
	local min1, min2, min3 =
		(hipLimit.pitch :: Range).min, (hipLimit.roll :: Range).min, (kneeLimit.pitch :: Range).min
	local max1, max2, max3 =
		(hipLimit.pitch :: Range).max, (hipLimit.roll :: Range).max, (kneeLimit.pitch :: Range).max
	local hipRoll, hipYaw = sideSigns(hipName)
	local yaw = math.rad((hip.yaw or 0) * hipYaw)
	local _, _, _, r00, r01, r02, r10, r11, r12, r20, r21, r22 = rootRot:GetComponents()
	local tx, ty, tz = intoFrame(r00, r01, r02, r10, r11, r12, r20, r21, r22, target.X, target.Y, target.Z)
	local bx, by, bz = legOf(side, hip, knee, thigh, shin)
	local mx, mz = tx - bx, tz - bz
	local outward = if side == "Left" then -1 else 1
	local gp, gr = PoseMath.lockHip(-mz, mx * outward, math.max(math.sqrt(bx * bx + by * by + bz * bz), 0.1))
	local x1 = math.clamp((hip.pitch or 0) + gp, min1, max1)
	local x2 = math.clamp((hip.roll or 0) + gr, min2, max2)
	local x3 = math.clamp(knee.pitch or 0, min3, max3)
	local h = 0.25 -- degrees, finite-difference step
	for _ = 1, 8 do
		local a1, a2, a3 = math.rad(x1), math.rad(x2 * hipRoll), math.rad(x3)
		local px, py, pz = legLocal(a1, a2, yaw, a3, 0, thigh, shin)
		local rx, ry, rz = tx - px, ty - py, tz - pz
		if math.sqrt(rx * rx + ry * ry + rz * rz) < 1e-5 then
			break
		end
		local qx, qy, qz = legLocal(math.rad(x1 + h), a2, yaw, a3, 0, thigh, shin)
		local c1x, c1y, c1z = (qx - px) / h, (qy - py) / h, (qz - pz) / h
		qx, qy, qz = legLocal(a1, math.rad((x2 + h) * hipRoll), yaw, a3, 0, thigh, shin)
		local c2x, c2y, c2z = (qx - px) / h, (qy - py) / h, (qz - pz) / h
		qx, qy, qz = legLocal(a1, a2, yaw, math.rad(x3 + h), 0, thigh, shin)
		local c3x, c3y, c3z = (qx - px) / h, (qy - py) / h, (qz - pz) / h
		-- J^T J (+ 1e-6 on the diagonal; symmetric) and J^T r
		local a11 = c1x * c1x + c1y * c1y + c1z * c1z + 1e-6
		local a22 = c2x * c2x + c2y * c2y + c2z * c2z + 1e-6
		local a33 = c3x * c3x + c3y * c3y + c3z * c3z + 1e-6
		local a12 = c1x * c2x + c1y * c2y + c1z * c2z
		local a13 = c1x * c3x + c1y * c3y + c1z * c3z
		local a23 = c2x * c3x + c2y * c3y + c2z * c3z
		local b1 = c1x * rx + c1y * ry + c1z * rz
		local b2 = c2x * rx + c2y * ry + c2z * rz
		local b3 = c3x * rx + c3y * ry + c3z * rz
		-- 3x3 solve by Cramer; stop when singular
		local d = det3(a11, a12, a13, a12, a22, a23, a13, a23, a33)
		if math.abs(d) < 1e-12 then
			break
		end
		local dx1 = det3(b1, a12, a13, b2, a22, a23, b3, a23, a33) / d
		local dx2 = det3(a11, b1, a13, a12, b2, a23, a13, b3, a33) / d
		local dx3 = det3(a11, a12, b1, a12, a22, b2, a13, a23, b3) / d
		x1 = math.clamp(x1 + math.clamp(dx1, -30, 30), min1, max1)
		x2 = math.clamp(x2 + math.clamp(dx2, -30, 30), min2, max2)
		x3 = math.clamp(x3 + math.clamp(dx3, -30, 30), min3, max3)
	end
	return x1, x2, x3
end

-- R-020: a leg's stance share of the cycle for a move direction (StanceFraction at |right| 0, SideStanceFraction at 1).
-- Below 0.5 both feet are briefly off the floor between steps (a skimming shuffle): each planted foot covers only
-- share x CycleLength of travel, because R15 legs can't reach the half cycle (2 studs) without sliding.
function PoseMath.shuffleStance(right: number, p: ShuffleParams): number
	local a = math.clamp(math.abs(right), 0, 1)
	return p.StanceFraction + (p.SideStanceFraction - p.StanceFraction) * a
end

PoseMath.SHUFFLE_STRIKE = table.freeze({ Left = 0.25, Right = 0.75 })

-- R-020: where a foot strikes (ground frame, relative to the hold's foot; X forward, Y right) for a move direction
-- (forward, right unit). The stance travel is centred on the hold's foot; moving sideways both feet also step out by
-- spread = (travel - 0.2 width) / 2 (+0.02) so the closing foot never comes within 0.8 x `width` of the other.
function PoseMath.shuffleStrike(
	side: string,
	forward: number,
	right: number,
	width: number,
	p: ShuffleParams
): Vector2
	local travel = PoseMath.shuffleStance(right, p) * p.CycleLength
	local spread = math.max(0, (travel - 0.2 * width) / 2 + 0.02) * math.abs(right)
	local outward = if side == "Left" then -1 else 1
	return Vector2.new(forward * travel / 2, right * travel / 2 + outward * spread)
end

local function smoothstep(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

-- R-023 fix 1: where `pose` puts each foot on the floor plane, relative to the Root pivot, in the shuffle's ground frame
-- (X forward, Y right): anklePoints mapped (-z, x). shuffleFeetStep turns a planted foot about the root with it.
export type HoldFeet = { Left: Vector2, Right: Vector2 }
function PoseMath.holdFeet(pose: Pose, hipHalfWidth: number, thigh: number, shin: number): HoldFeet
	local a = PoseMath.anklePoints(pose, hipHalfWidth, thigh, shin)
	return { Left = Vector2.new(-a.Left.Z, a.Left.X), Right = Vector2.new(-a.Right.Z, a.Right.X) }
end

-- R-020: one frame of the shuffle feet. `phase` = the shuffle phase after this frame; (moveFwd, moveRight) = how far
-- the body moved this frame in its own ground frame; `yawDelta` = radians it turned left. A planted foot stays on its
-- world point (moved back by the body's travel, turned against its yaw); a swinging foot eases from its lift-off point
-- to the next strike point. `feet` nil (layer just switched on) = the analytic positions for this phase. The feet never
-- come within 0.8 x `width` across (a swinging foot gives way).
-- A-139: with `reach` (the hold, the leg and the layer weight, as PoseMath.shuffle gets them), a planted foot whose point
-- would need more than SHUFFLE_REACH x (thigh + shin) from its hip (the Root bob included) and is moving away from the hip
-- (a strike just past the reach is coming back in, so it stays planted) lifts into its swing early,
-- from its last in-reach point, instead of legIK straightening the leg and snapping the foot toward the body. The early
-- swing runs to the same next strike, so the cadence is unchanged. nil = no reach check (the pre-A-139 feet).
-- R-023 fix 1: `holdFeet` (PoseMath.holdFeet of the hold) turns a planted foot about the root, not about the hold's foot.
export type ShuffleReach = { hold: Pose, thigh: number, shin: number, weight: number }

PoseMath.SHUFFLE_REACH = 0.98 -- a planted point moving away past this share of the leg lifts early
PoseMath.SHUFFLE_STRIKE_REACH = 1 -- a strike past this share of the leg (a straight leg) is pulled in

-- A-139: a strike point past the straight leg pulled toward the hold's foot: s x pos, the largest s <= 1 with
-- |hip -> point| <= sqrt(limSq) (s = 0 if even the hold's foot is out). (bx, by, bz) = the hold's ankle from its hip in
-- the root frame with this frame's bob, w = the layer weight (PoseMath.shuffle's target = base + (pos.Y, 0, -pos.X) x w).
local function intoReach(pos: Vector2, bx: number, by: number, bz: number, w: number, limSq: number): Vector2
	local vx, vz = pos.Y * w, -pos.X * w
	local tx, tz = bx + vx, bz + vz
	local a = vx * vx + vz * vz
	if a <= 1e-12 or tx * tx + by * by + tz * tz <= limSq then
		return pos
	end
	local b = 2 * (bx * vx + bz * vz)
	local c = bx * bx + by * by + bz * bz - limSq
	local sc = if c >= 0 then 0 else (-b + math.sqrt(b * b - 4 * a * c)) / (2 * a)
	return pos * math.clamp(sc, 0, 1)
end

function PoseMath.shuffleFeetStep(
	feet: ShuffleFeet?,
	phase: number,
	forward: number,
	right: number,
	moveFwd: number,
	moveRight: number,
	yawDelta: number,
	width: number,
	p: ShuffleParams,
	reach: ShuffleReach?,
	holdFeet: HoldFeet?
): ShuffleFeet
	local share = PoseMath.shuffleStance(right, p)
	local dir = Vector2.new(forward, right)
	local cosY, sinY = math.cos(yawDelta), math.sin(yawDelta)
	local maxSq, strikeSq, bob, w = 0, 0, 0, 0
	local r00, r01, r02, r10, r11, r12, r20, r21, r22 = 1, 0, 0, 0, 1, 0, 0, 0, 1
	if reach then
		r00, r01, r02, r10, r11, r12, r20, r21, r22 = jointRotation("Root", reach.hold.Root or EMPTY_JOINT)
		local legLen = reach.thigh + reach.shin
		maxSq = (legLen * PoseMath.SHUFFLE_REACH) ^ 2
		strikeSq = (legLen * PoseMath.SHUFFLE_STRIKE_REACH) ^ 2
		w = reach.weight
		-- the Root bob PoseMath.shuffle applies this frame (the planted foot sits -bob lower relative to the hip)
		bob = -p.RootBob * (0.5 - 0.5 * math.cos(4 * math.pi * phase)) * w
	end
	local out: { [string]: ShuffleFoot } = {}
	for _, side in SIDES do
		local u = (phase - PoseMath.SHUFFLE_STRIKE[side]) % 1
		local strike = PoseMath.shuffleStrike(side, forward, right, width, p)
		local prev: ShuffleFoot? = if feet then (feet :: any)[side] else nil
		-- A-139: the hold's ankle from its hip (root frame, as legVector) with this frame's bob: where pos (0, 0) puts it
		local bx, by, bz = 0, 0, 0
		if reach then
			local lx, ly, lz = legOf(
				side,
				reach.hold[SIDE_HIP[side]] or EMPTY_JOINT,
				reach.hold[SIDE_KNEE[side]] or EMPTY_JOINT,
				reach.thigh,
				reach.shin
			)
			bx = r00 * lx + r01 * ly + r02 * lz
			by = r10 * lx + r11 * ly + r12 * lz - bob
			bz = r20 * lx + r21 * ly + r22 * lz
		end
		-- A-139: a foot that lifted early keeps swinging until its cycle wraps to the next strike
		local early = prev ~= nil and not prev.stance and prev.lift ~= nil and prev.u ~= nil and u >= prev.u
		if u < share and not early then
			local pos: Vector2, from = strike, strike
			if prev and prev.stance then
				-- the body turned left by yawDelta: a world point turns right in the body frame (X fwd, Y right).
				-- R-023 fix 1: it turns about the root, so the hold's own foot offset h turns too:
				-- pos' = R(h + pos) - h - move (h = 0 without holdFeet: the pre-R-023 turn about the hold's foot)
				local q = prev.pos
				local h = if holdFeet then (holdFeet :: any)[side] :: Vector2 else Vector2.zero
				local hq = h + q
				local turned = Vector2.new(hq.X * cosY - hq.Y * sinY, hq.Y * cosY + hq.X * sinY) - h
				pos, from = turned - Vector2.new(moveFwd, moveRight), prev.from
				if reach then
					local tx, tz = bx + pos.Y * w, bz - pos.X * w
					local ox, oz = bx + q.Y * w, bz - q.X * w
					local dSq = tx * tx + by * by + tz * tz
					-- only a point moving away from the hip: a strike just past the reach comes back in (the leg catches up)
					if dSq > maxSq and dSq > ox * ox + by * by + oz * oz then
						-- out of reach: lift now from the last in-reach point; the swing eases from u to the next strike
						out[side] = { stance = false, pos = q, from = q, u = u, lift = u }
						continue
					end
				end
			else
				-- A-139: a strike past the reach plants where the leg can reach (the swing below aims at the same point)
				pos = strike - dir * (u * p.CycleLength)
				if reach then
					pos = intoReach(pos, bx, by, bz, w, strikeSq)
				end
			end
			out[side] = { stance = true, pos = pos, from = from, u = u }
		else
			local from = if prev and not prev.stance
				then prev.from
				elseif prev then prev.pos
				else strike - dir * (share * p.CycleLength)
			local lift = if early then (prev :: ShuffleFoot).lift :: number else share
			local q = (u - lift) / math.max(1 - lift, 1e-3)
			local target = if reach then intoReach(strike, bx, by, bz, w, strikeSq) else strike
			out[side] = {
				stance = false,
				pos = from:Lerp(target, smoothstep(q)),
				from = from,
				u = u,
				lift = if early then lift else nil,
			}
		end
	end
	local lf, rf = out.Left, out.Right
	local overlap = lf.pos.Y - rf.pos.Y - 0.2 * width
	if overlap > 0 then
		if lf.stance == rf.stance then
			lf.pos -= Vector2.new(0, overlap / 2)
			rf.pos += Vector2.new(0, overlap / 2)
		elseif lf.stance then
			rf.pos += Vector2.new(0, overlap)
		else
			lf.pos -= Vector2.new(0, overlap)
		end
	end
	return { Left = lf, Right = rf }
end

-- R-020 §10.1 / §10.2 shuffle steps (replaces T-053's fixed sine): the leg delta (hips / knees + Root bob) that puts the
-- hold's feet at `feet` (scaled by `weight` 0..1; 0 = an empty delta). Each leg is solved with legIK against the hold
-- (thigh / shin from the rig), so a planted foot stays on its floor point while the Root drops RootBob at each strike
-- (2x the cycle frequency); a swinging foot adds KneeLift degrees of knee bend at mid-swing. `right` = the move
-- direction's right component (stance share).
function PoseMath.shuffle(
	hold: Pose,
	feet: ShuffleFeet,
	phase: number,
	right: number,
	weight: number,
	thigh: number,
	shin: number,
	p: ShuffleParams
): Pose
	if weight <= 0 then
		return {}
	end
	local rootRot = PoseMath.toCFrame("Root", hold.Root or EMPTY_JOINT).Rotation
	local bob = -p.RootBob * (0.5 - 0.5 * math.cos(4 * math.pi * phase)) * weight
	local stanceShare = PoseMath.shuffleStance(right, p)
	local delta: Pose = { Root = { offset = Vector3.new(0, bob, 0) } }
	for _, side in SIDES do
		local hipName, kneeName = SIDE_HIP[side], SIDE_KNEE[side]
		local hip: JointPose = hold[hipName] or EMPTY_JOINT
		local knee: JointPose = hold[kneeName] or EMPTY_JOINT
		local foot = (feet :: any)[side] :: ShuffleFoot
		local base = PoseMath.legVector(side, rootRot, hip, knee, thigh, shin)
		-- ground frame (X fwd, Y right) -> root frame (X right, -Z forward); the Root dropping by bob lifts the foot by -bob
		local target = base + Vector3.new(foot.pos.Y * weight, -bob, -foot.pos.X * weight)
		local pitch, roll, kneePitch = PoseMath.legIK(side, rootRot, hip, knee, thigh, shin, target)
		local lift = 0
		if not foot.stance then
			local u = (phase - PoseMath.SHUFFLE_STRIKE[side]) % 1
			local start = foot.lift or stanceShare -- A-139: an early lift's swing starts at its own u
			local q = (u - start) / math.max(1 - start, 1e-3)
			lift = -p.KneeLift * math.sin(math.pi * math.clamp(q, 0, 1)) * weight
		end
		delta[hipName] = { pitch = pitch - (hip.pitch or 0), roll = roll - (hip.roll or 0) }
		delta[kneeName] = { pitch = kneePitch - (knee.pitch or 0) + lift }
	end
	return delta
end

-- T-053 test aid: the distance between the feet across the body (right foot X - left foot X, root space) for a pose,
-- with the hips `hipHalfWidth` either side of the root and straight segments `thigh` / `shin` long.
function PoseMath.footSpacing(pose: Pose, hipHalfWidth: number, thigh: number, shin: number): number
	-- A-134: plain numbers (the Root rotation's top row gives the root-space X), no CFrames
	local r00, r01, r02 = jointRotation("Root", pose.Root or EMPTY_JOINT)
	local leftX, rightX = 0, 0
	for i, side in SIDES do
		local hipName, kneeName = SIDE_HIP[side], SIDE_KNEE[side]
		local x, y, z = legOf(side, pose[hipName] or EMPTY_JOINT, pose[kneeName] or EMPTY_JOINT, thigh, shin)
		local footX = (if i == 1 then -hipHalfWidth else hipHalfWidth) + x
		if i == 1 then
			leftX = r00 * footX + r01 * y + r02 * z
		else
			rightX = r00 * footX + r01 * y + r02 * z
		end
	end
	return rightX - leftX
end

-- T-056: the jump dip at `depth` (Anim.DipMinScale..1): every value x depth except the hip roll / yaw, which stay at the
-- full dip's, so the legs keep their spread from the start of the dip through the take-off (no snap together).
function PoseMath.dipPose(dip: Pose, depth: number): Pose
	local out = PoseMath.scale(dip, depth)
	for _, side in { "LeftHip", "RightHip" } do
		local full = dip[side]
		if full and (full.roll or full.yaw) then
			local j = table.clone(out[side] or {})
			j.roll = full.roll
			j.yaw = full.yaw
			out[side] = j
		end
	end
	return out
end

-- T-058: the pelvis and legs of the spike cocking (Root, hips, knees, ankles). The approach's last step sets them, so the
-- SpikeCharge hold takes them from SpikeCocked at full weight from the first frame (the hold switch's own blend still
-- eases them in); only the trunk, head and arms draw back with the charge.
local spikeLowerBody: { [string]: boolean } = {
	Root = true,
	LeftHip = true,
	RightHip = true,
	LeftKnee = true,
	RightKnee = true,
	LeftAnkle = true,
	RightAnkle = true,
}
PoseMath.SpikeLowerBody = table.freeze(spikeLowerBody)

-- T-078: the SpikeCharge wind-up's weight `age` s after the charge started: how far the upper body has gone from what
-- was on screen at the switch to SpikeCocked. `first` of the way at `blend` (Anim.SpikeCockBlend), then linearly to 1 at
-- `full` (Anim.SpikeWindupTime); 1 after. The first segment is the quadratic a*age + b*age^2 that reaches `first` at
-- `blend` with the linear part's slope, so the weight only rises (every joint goes one way, no turnaround stall) and the
-- hand-over at `blend` has no speed step. With first = 1 (or full <= blend) it is QuadOut over `blend`: the old blend.
function PoseMath.spikeWindupWeight(age: number, blend: number, first: number, full: number): number
	if age <= 0 then
		return 0
	end
	local T = math.max(blend, 1e-3)
	local f = math.clamp(first, 0, 1)
	if full <= T then
		f = 1
	end
	if age >= T then
		if f >= 1 then
			return 1
		end
		return math.min(1, f + (1 - f) * (age - T) / (full - T))
	end
	local rate = if f >= 1 then 0 else (1 - f) / (full - T)
	local b = (rate * T - f) / (T * T)
	local a = rate - 2 * b * T
	if a < 0 then
		return f * age / T -- a slope too steep to meet from 0 without a dip: plain linear to `first`
	end
	return a * age + b * age * age
end

-- T-184 (ANIM_ATTACK §3 SpikeCocked): the hitting arm's joints, which wind up on their own weight (Anim.SpikeWindupFirstArm)
-- so the bow shows by the cock's SpikeCockBlend while the trunk and neck keep building over SpikeWindupTime.
local spikeHittingArm: { [string]: boolean } = {
	RightShoulder = true,
	RightElbow = true,
	RightWrist = true,
}
PoseMath.SpikeHittingArm = table.freeze(spikeHittingArm)

-- T-078: the SpikeCharge hold's pose: the pelvis and legs (SpikeLowerBody) blend from `from` to `cocked` by `lower`
-- (the hold switch's QuadOut over SpikeCockBlend, as before), every other joint by `upper` (spikeWindupWeight);
-- joints in `slerp` along the shortest arc (R-018: the hitting shoulder). T-184: `arm` (optional; nil = `upper`, the
-- T-078 pose) is the hitting arm's (SpikeHittingArm) own weight, spikeWindupWeight with Anim.SpikeWindupFirstArm.
function PoseMath.spikeWindupPose(
	from: Pose,
	cocked: Pose,
	lower: number,
	upper: number,
	slerp: { [string]: boolean }?,
	arm: number?
): Pose
	local out: Pose = {}
	local armK = if arm == nil then upper else arm
	local function one(name: string, a: JointPose?, b: JointPose?)
		local k = if PoseMath.SpikeLowerBody[name]
			then lower
			elseif PoseMath.SpikeHittingArm[name] then armK
			else upper
		out[name] = if slerp and slerp[name]
			then PoseMath.slerpJoint(name, a, b, k, true)
			else PoseMath.lerpJoint(a, b, k)
	end
	for name, jp in from do
		one(name, jp, cocked[name])
	end
	for name, jp in cocked do
		if out[name] == nil then
			one(name, nil, jp)
		end
	end
	return out
end

-- T-058: the SpikeCharge hold at charge `c`: upper body lerp(airborne, cocked, c) (slerping the joints in `slerp`),
-- pelvis and legs at cocked. A Root yaw that already turned on the approach take-off (-20) goes straight on to the
-- cocked -30 instead of back through 0 while the charge is still small.
function PoseMath.spikeChargePose(
	airborne: Pose,
	cocked: Pose,
	c: number,
	slerp: { [string]: boolean }?
): Pose
	local out = PoseMath.lerpPose(airborne, cocked, c, slerp)
	for name in PoseMath.SpikeLowerBody do
		out[name] = cocked[name]
	end
	return out
end

-- T-076 §7: the velocity-driven flight hold. Piecewise linear in the root's vertical speed: `hang` at vy 0, `rise` at
-- vy >= +fullVy, `fall` at vy <= -fullVy. Linear (not eased) on purpose: vy changes at a steady rate in the air, so every
-- joint that differs between the three poses moves at a steady speed through the whole flight, apex included.
export type FlightPoses = { rise: Pose, hang: Pose, fall: Pose }
function PoseMath.flightPose(poses: FlightPoses, vy: number, fullVy: number): Pose
	local x = math.clamp(vy / math.max(fullVy, 1e-3), -1, 1)
	if x >= 0 then
		return PoseMath.lerpPose(poses.hang, poses.rise, x)
	end
	return PoseMath.lerpPose(poses.hang, poses.fall, -x)
end

-- T-076 §8: secondary motion in the air so no joint ever holds still (added on top of everything airborne).
--   Amp (degrees) / Rate (Hz): every joint that can turn on two axes circles them (A·sin, A·cos), so it moves at a
--   constant 2π·Rate·Amp deg/s and never stops at a turnaround; joints are phase-staggered (and the two arms run in
--   opposition) so it reads as breathing / balance, not a wobble. The circle uses axes the flight blend leaves alone
--   (Neck yaw / roll, hip yaw / roll; Root, Waist and the wrists are not in the blend) or, on the shoulders, a blend
--   much faster than it, so the two never cancel into a still frame.
--   HingeRate / HingeMax: elbows and knees (one axis, a sine would stop at every peak) flex steadily instead,
--   HingeRate deg/s from take-off up to HingeMax: the arms soften and the knees start to give before the landing.
-- `t` = s since take-off, `phase` = a per-character offset in cycles, `k` 0..1 = the circles' weight, `hingeK` 0..1 =
-- the flex's weight (1 for the whole flight - the flex starts at 0 by itself, a ramp would stall it - and fading with k
-- after the touchdown).
export type FlightDriftParams = { Amp: number, Rate: number, HingeRate: number, HingeMax: number }
local DRIFT_CIRCLE: { { joint: string, a: string, b: string, phase: number, scale: number } } = {
	{ joint = "Root", a = "pitch", b = "roll", phase = 0, scale = 1 },
	{ joint = "Waist", a = "pitch", b = "roll", phase = 0.1, scale = 1 },
	{ joint = "Neck", a = "yaw", b = "roll", phase = 0.2, scale = 1 },
	{ joint = "LeftShoulder", a = "pitch", b = "roll", phase = 0.3, scale = 1.2 },
	{ joint = "RightShoulder", a = "pitch", b = "roll", phase = 0.8, scale = 1.2 },
	{ joint = "LeftWrist", a = "pitch", b = "roll", phase = 0.45, scale = 1.5 },
	{ joint = "RightWrist", a = "pitch", b = "roll", phase = 0.95, scale = 1.5 },
	{ joint = "LeftHip", a = "yaw", b = "roll", phase = 0.6, scale = 1 },
	{ joint = "RightHip", a = "yaw", b = "roll", phase = 0.1, scale = 1 },
	{ joint = "LeftAnkle", a = "pitch", b = "roll", phase = 0.7, scale = 1 },
	{ joint = "RightAnkle", a = "pitch", b = "roll", phase = 0.2, scale = 1 },
}
local DRIFT_HINGE: { [string]: number } = { LeftElbow = 1, RightElbow = 1, LeftKnee = -1, RightKnee = -1 }
function PoseMath.flightDrift(t: number, phase: number, k: number, hingeK: number, p: FlightDriftParams): Pose
	local out: Pose = {}
	if k <= 0 and hingeK <= 0 then
		return out
	end
	for _, d in DRIFT_CIRCLE do
		local a = 2 * math.pi * (phase + d.phase + p.Rate * t)
		local amp = p.Amp * d.scale * k
		out[d.joint] = { [d.a] = amp * math.sin(a), [d.b] = amp * math.cos(a) } :: any
	end
	local flex = math.min(p.HingeRate * math.max(t, 0), p.HingeMax) * hingeK
	for joint, sign in DRIFT_HINGE do
		out[joint] = { pitch = sign * flex }
	end
	return out
end

-- R-016: the take-off one-shot. A standing jump at the net (nearNet = TouchMath.blockInNetRange at take-off) is a block
-- jump; a standing jump away from the net is the plain take-off. T-058: an approach jump keeps the approach's pelvis turn
-- (Approach Root yaw) through the take-off (ApproachTakeoff), so a spike's cocking turns on from it, not back through 0.
function PoseMath.takeoffShot(nearNet: boolean, approach: boolean): string
	if approach then
		return "ApproachTakeoff"
	end
	return if nearNet then "BlockTakeoff" else "Takeoff"
end

-- R-061: a Block the server resolved for the local player (T-089) had no client request, so no PoseEvent played its
-- BlockPress. Play it from the broadcast, unless a BlockPress already started within `dedupe` s (a client block that
-- raced the server's; nil = none yet). Only for kind "Block" with serverResolved == true and toucher == localUserId.
function PoseMath.ownResolvedBlockPress(
	kind: string?,
	serverResolved: boolean?,
	toucher: number?,
	localUserId: number,
	lastBlockPressAt: number?,
	now: number,
	dedupe: number
): boolean
	if kind ~= "Block" or serverResolved ~= true or toucher ~= localUserId then
		return false
	end
	return lastBlockPressAt == nil or now - lastBlockPressAt >= dedupe
end

-- R-062: the hitter's swing a server-resolved Block payload plays (its `spike` was never broadcast, so no Spike
-- broadcast played it): the spike's kind ("Spike" / "Feint") on the hitter, or nil. For the local hitter, nil when
-- our own Spike / Feint already started within `dedupe` s (it played from our request's PoseEvent; nil = never).
function PoseMath.resolvedSpikeShot(
	spikeKind: string?,
	spikeToucher: number?,
	localUserId: number,
	lastOwnSpikeAt: number?,
	now: number,
	dedupe: number
): string?
	if (spikeKind ~= "Spike" and spikeKind ~= "Feint") or spikeToucher == nil then
		return nil
	end
	if spikeToucher == localUserId and lastOwnSpikeAt ~= nil and now - lastOwnSpikeAt < dedupe then
		return nil
	end
	return spikeKind
end

-- T-070: the serve one-shot another player's broadcast plays (trajectory kind -> one-shot name), nil for other kinds.
-- A floater toss ("Toss") / jump toss ("JumpToss") with a toucher is their toss; "Serve" is their floater contact.
local SERVE_SHOTS = table.freeze({ Toss = "ServeToss", JumpToss = "JumpServeToss", Serve = "Serve" })
function PoseMath.serveShotFor(kind: string): string?
	return SERVE_SHOTS[kind]
end

-- T-070: how far (s) into one-shot `name` to start it so the key at `keyTime` (untuned sheet seconds; `duration` =
-- the sheet Duration, `tuned` = the live tuned Duration) shows now. 0 when there is no such key.
function PoseMath.shotOffset(keyTime: number?, duration: number, tuned: number): number
	if not keyTime or duration <= 0 then
		return 0
	end
	return keyTime * tuned / duration
end

-- R-027: one take-off one-shot per jump. The local player's starts on Humanoid StateChanged -> Jumping (the release
-- frame); the airborne edge (FloorMaterial / replicated state + rising faster than `launchVy`) is the path for remote
-- players and the fallback. `started` = a take-off one-shot already started for the current jump.
function PoseMath.stateTakeoff(started: boolean, airborne: boolean): boolean
	-- a Jumping event while we're already in the air with this jump's take-off running is not a new jump
	return not (started and airborne)
end

-- R-198: the launch threshold for a practice bot's airborne edge. Its NetBotAir only turns true in BotService's
-- take-off hook, and BotLocomotion puts that flag on the drawn root's timeline, so the edge is always a jump: no vy
-- gate (the observed vy of a drawn root that has just started rising can still be under JumpMath.LAUNCH_VY).
PoseMath.BOT_LAUNCH_VY = -math.huge

function PoseMath.edgeTakeoff(started: boolean, vy: number, launchVy: number): boolean
	return not started and vy > launchVy
end

-- R-031 (major): the local Jumping event. `stAirborne` / `jumpShot` are what the animator last processed (PreSimulation),
-- `floorAirborne` is FloorMaterial == Air right now. A Jumping that arrives on the floor before the animator has seen
-- this touchdown settles the landing first (no Landing one-shot: the take-off replaces it) and then starts the take-off.
-- Returns (landedFirst, startTakeoff).
function PoseMath.localJumpEdge(
	stAirborne: boolean,
	jumpShot: boolean,
	floorAirborne: boolean
): (boolean, boolean)
	if stAirborne and not floorAirborne then
		return true, true
	end
	return false, PoseMath.stateTakeoff(jumpShot, stAirborne)
end

-- R-031 (minor): the one-shot for a landing edge seen in PreSimulation. `touchdownAt` is the animator's previous step
-- (the touchdown happened in the physics since then); a take-off one-shot that started after it (strictly: an
-- airborne-edge take-off is stamped with that step's own time) belongs to a jump released on this touchdown, so no
-- Landing overwrites it. Otherwise Landing / BlockLanding after >= landMinAir in the air.
-- `jumpShotAt` is nil when no take-off one-shot is running. Returns (shot, jumpedHere): jumpedHere keeps jumpShot / approach.
function PoseMath.landingShot(
	jumpShotAt: number?,
	touchdownAt: number,
	airSince: number,
	now: number,
	landMinAir: number,
	blockedInAir: boolean
): (string?, boolean)
	if jumpShotAt and jumpShotAt > touchdownAt then
		return nil, true
	end
	if now - airSince >= landMinAir then
		return if blockedInAir then "BlockLanding" else "Landing", false
	end
	return nil, false
end

-- T-184 (the human's pick `spike-landing`, T-192): the one-shot a landing edge plays, given landingShot's answer and
-- whether this jump spiked (BodyAnimator: lastSpikeAt >= the edge's airSince, as LandScale reads it). A plain Landing
-- after a spike becomes the slow-sink SpikeLanding; BlockLanding (a block in this jump wins: the arms are tucked) and nil
-- pass through. Part A wires it at the landing edge; the LandScale key then goes in as scaledKeys.Landing.
function PoseMath.landingShotFor(shot: string?, spiked: boolean): string?
	if shot == "Landing" and spiked then
		return "SpikeLanding"
	end
	return shot
end

-- T-268 B3 (PUBLISHED_ONLY_AUDIT B3): the air an airborne swing's fit may spend on its post-contact keys, live s: the
-- predicted air left less the touch's hit-stop (the shot's clock stands at its contact key for `holdLen` s, so the unfold
-- comes that much later). Never below 0.
function PoseMath.airBudget(tLand: number, holdLen: number?): number
	return math.max(tLand - math.max(holdLen or 0, 0), 0)
end

-- T-268 B3: live s until a running shot reaches key `pose` (nil key or already past it: 0). `keys` = the shot's keys (the
-- fitted ones when fitted), `clock` = its clock now (def s, the hit-stop warped clock x k), `k` = def s per live s.
function PoseMath.keyLeft(keys: { NamedKey }, pose: string, clock: number, k: number): number
	for _, key in keys do
		if key.pose == pose then
			return math.max((key.t - clock) / math.max(k, 1e-6), 0)
		end
	end
	return 0
end

-- T-268 B3: on a touchdown edge, how long the landing one-shot waits so the swing still in the air reaches its unfold key
-- first (the landing edge used to replace it at once, cutting a remote bot's spike before its contact / tuck): `left` =
-- keyLeft to the unfold, capped at `maxWait` (Anim.SpikeLandWaitMax). 0 = land now.
function PoseMath.landingWait(left: number, maxWait: number): number
	if left <= 0 or maxWait <= 0 then
		return 0
	end
	return math.min(left, maxWait)
end

export type LandWaitStep = "wait" | "land" | "drop"

-- T-268 B3: a waiting landing's frame. `airborne` again = a new jump (its own edges take over): drop. The swing it waits
-- for (`swingLive` = that shot is still the body's one-shot) replaced by another shot: drop (never stomp a new touch);
-- the swing over (`shotNone`): land now. Otherwise land on the first frame at or after `untilAt`.
function PoseMath.landWaitStep(
	now: number,
	untilAt: number,
	airborne: boolean,
	swingLive: boolean,
	shotNone: boolean
): LandWaitStep
	if airborne then
		return "drop"
	end
	if not swingLive then
		return if shotNone then "land" else "drop"
	end
	return if now >= untilAt then "land" else "wait"
end

-- R-031: the animator's take-off / landing edge state, one per character. BodyAnimator and tests/AnimEdgeSim drive it
-- through jumpEdgeStep (PreSimulation) and jumpEdgeEvent (local Humanoid Jumping), so the harness runs the real rules.
export type JumpEdge = {
	airborne: boolean, -- the floor state the animator last processed
	airSince: number,
	jumpShot: boolean, -- R-027: a take-off one-shot already started for the current jump
	jumpShotAt: number?, -- when it started
	lastStep: number, -- time of the previous jumpEdgeStep
	blockedInAir: boolean,
}

function PoseMath.newJumpEdge(): JumpEdge
	return {
		airborne = false,
		airSince = 0,
		jumpShot = false,
		jumpShotAt = nil,
		lastStep = 0,
		blockedInAir = false,
	}
end

local function markTakeoff(e: JumpEdge, now: number)
	e.jumpShot = true
	e.jumpShotAt = now
end

-- PreSimulation. Returns (shot, clearApproach): shot is "Takeoff" (the caller picks Takeoff / BlockTakeoff /
-- ApproachTakeoff), "Landing", "BlockLanding" or nil; clearApproach = a landing ended the last jump (R-016).
function PoseMath.jumpEdgeStep(
	e: JumpEdge,
	floorAirborne: boolean,
	now: number,
	vy: number,
	launchVy: number,
	landMinAir: number
): (string?, boolean)
	local shot: string?, clearApproach = nil, false
	if floorAirborne and not e.airborne then
		e.airSince = now
		e.blockedInAir = false
		if PoseMath.edgeTakeoff(e.jumpShot, vy, launchVy) then
			markTakeoff(e, now)
			shot = "Takeoff"
		end
	elseif not floorAirborne and e.airborne then
		local landing, jumpedHere = PoseMath.landingShot(
			if e.jumpShot then e.jumpShotAt else nil,
			e.lastStep,
			e.airSince,
			now,
			landMinAir,
			e.blockedInAir
		)
		shot = landing
		if not jumpedHere then
			e.jumpShot = false
			clearApproach = true
		end
	end
	e.airborne = floorAirborne
	e.lastStep = now
	return shot, clearApproach
end

-- Local Humanoid StateChanged -> Jumping. Returns (startTakeoff, landedFirst); landedFirst = this touchdown was settled
-- here (the caller re-derives the approach flag: the animator never saw this charge's JumpCharge hold).
function PoseMath.jumpEdgeEvent(e: JumpEdge, floorAirborne: boolean, now: number): (boolean, boolean)
	local landedFirst, takeoff = PoseMath.localJumpEdge(e.airborne, e.jumpShot, floorAirborne)
	if landedFirst then
		e.airborne = false
		e.jumpShot = false
	end
	if takeoff then
		markTakeoff(e, now)
	end
	return takeoff, landedFirst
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

-- A-154: the weight a layer writes joint `name` at. A layer with a leg weight `legW` writes Root and the legs at it and
-- the upper body (PoseMath.UpperBody) at `w`; without one, every joint at `w`. The Ready / BlockReady holds fade their
-- look with speed on the upper body but keep the legs at 1, so the shuffle's planted-foot lock reaches the legs whole.
function PoseMath.jointWeight(name: string, w: number, legW: number?): number
	if legW == nil or PoseMath.UpperBody[name] then
		return w
	end
	return legW
end

-- A-250 (Q-195): a landing shot's legs hand over to the locomotion under a run start. Root and the legs (every joint not
-- in PoseMath.UpperBody: the joints `legW` weighs) go from the shot to the hold by `h`; the upper body (trunk above the
-- pelvis, arms, head) keeps the shot's settle. From the handover's first frame the legs stop following the shot's own
-- keys: `frozen` = the legs drawn on that frame at leg weight `w0` (nil: the shot's legs as they are now). The blend is
-- weighted by what each side writes (the frozen legs at (1 - h) w0, the hold's at h x its leg weight), so a hold whose
-- legs are not ours (Roblox's Animate run under "None", weight 0) only fades our weight and the Animator's legs come up
-- underneath, and a hold that fades to 0 mid-way (the switch to "None") changes nothing at that frame. The shot's own
-- legs would jump there: its @hold key borrows the previous key's pose the frame the fading hold's weight reaches 0
-- (sampleOneShot), a pop of up to ~6000 deg/s on plain Landing today (tests/LandRun).
export type LegLayer = { pose: Pose, w: number, legW: number? }
function PoseMath.handLegs(shot: LegLayer, hold: LegLayer, h: number, frozen: Pose?, w0: number?): LegLayer
	local k = math.clamp(h, 0, 1)
	if k <= 0 then
		return shot
	end
	local base = frozen or shot.pose
	local wa = (1 - k) * (w0 or shot.legW or shot.w)
	local wb = k * math.max(hold.legW or hold.w, 0)
	local total = wa + wb
	local share = if total > 1e-9 then wb / total else 1
	local pose: Pose = table.clone(shot.pose)
	for _, name in PoseMath.Joints do
		if not PoseMath.UpperBody[name] and (base[name] or hold.pose[name]) then
			pose[name] = if share > 0
				then PoseMath.lerpJoint(base[name], hold.pose[name], share)
				else base[name]
		end
	end
	return { pose = pose, w = shot.w, legW = total }
end

-- A-250: the largest per-axis angle (degrees) the handover turns a Root / leg joint through, as handLegs blends: toward
-- the hold's pose where its legs are ours, and toward the rest pose where they are not or are fading out (a hold
-- switching to "None": the weight fade turns our legs toward the Animator's, whose run swings about rest). The
-- handover's pace reads it.
function PoseMath.legGap(shot: Pose, hold: LegLayer): number
	local holdW = hold.legW or hold.w
	local worst = 0
	for _, name in PoseMath.Joints do
		if not PoseMath.UpperBody[name] then
			local a: JointPose = shot[name] or EMPTY_JOINT
			for pass = 1, 2 do
				local b: JointPose? = if pass == 1 and holdW > 0
					then hold.pose[name] or EMPTY_JOINT
					elseif pass == 2 and holdW < 1 then EMPTY_JOINT
					else nil
				if b then
					worst = math.max(
						worst,
						math.abs((a.pitch or 0) - (b.pitch or 0)),
						math.abs((a.yaw or 0) - (b.yaw or 0)),
						math.abs((a.roll or 0) - (b.roll or 0))
					)
				end
			end
		end
	end
	return worst
end

-- A-250: the handover weight after `dt`. It starts once the root's ground speed reaches `p.Speed` (a run start after
-- touchdown) and, once started, completes (a stop mid-way hands the legs to the standing hold, which plants them). It
-- rises over `p.Time`, but never faster than `p.Rate` deg/s on the widest leg gap (`gap`, legGap), so the handover adds
-- at most Rate to any leg joint's turn (the human's <= 12 deg a 60 fps frame, with room for the poses' own motion).
export type LandRunParams = { Speed: number, Time: number, Rate: number }
function PoseMath.landRunStep(h: number, speed: number, gap: number, dt: number, p: LandRunParams): number
	if h <= 0 and speed < p.Speed then
		return 0
	end
	if h >= 1 then
		return 1
	end
	local rate = math.min(1 / math.max(p.Time, 1e-3), p.Rate / math.max(gap, 1e-3))
	return math.min(h + math.max(dt, 0) * rate, 1)
end

-- A-250: a handover started and not finished. A landing shot whose time runs out then keeps playing on the hold
-- (its last key) until the legs are handed over: ending it there would drop the partly faded legs in one frame.
function PoseMath.landRunOpen(h: number?): boolean
	return h ~= nil and h > 0 and h < 1
end

-- A-251 (Q-196): a hold whose knees fold past Anim.HeldLand.Knee (a SpikeCharge still held when a tap's air runs out)
-- hands its legs (Hips / Knees / Ankles; Root and the upper body keep the charge) to the plain flight pose before the
-- touchdown, so the A-239 flatten works on a normal leg and Landing starts from an extended one. Without it the flatten
-- turned the folded legs' ankles ~90 deg in its last 3-4 airborne frames (1600-2250 deg/s live).
local HELD_LAND_LEGS = table.freeze({
	"LeftHip",
	"RightHip",
	"LeftKnee",
	"RightKnee",
	"LeftAnkle",
	"RightAnkle",
})
PoseMath.HeldLandLegs = HELD_LAND_LEGS

-- A-251: the most-folded knee's pitch (degrees, the more negative the deeper; 0 if neither is named).
function PoseMath.kneeMin(pose: Pose): number
	local worst = 0
	for _, side in SIDES do
		local knee = pose[SIDE_KNEE[side]]
		if knee and (knee.pitch or 0) < worst then
			worst = knee.pitch or 0
		end
	end
	return worst
end

-- A-251: the largest per-axis angle (degrees) between `pose`'s legs and `target`'s (HeldLandLegs); the blend's pace reads it.
function PoseMath.heldLandGap(pose: Pose, target: Pose): number
	local worst = 0
	for _, name in HELD_LAND_LEGS do
		local a: JointPose = pose[name] or EMPTY_JOINT
		local b: JointPose = target[name] or EMPTY_JOINT
		worst = math.max(
			worst,
			math.abs((a.pitch or 0) - (b.pitch or 0)),
			math.abs((a.yaw or 0) - (b.yaw or 0)),
			math.abs((a.roll or 0) - (b.roll or 0))
		)
	end
	return worst
end

-- A-251: the legs' blend weight after `dt`. It starts on an airborne frame whose drawn knees fold past `p.Knee` once the
-- grounded flag is due (`tLeft`, flagLeft) within the flatten (`clearTime`, Anim.ToeClearTime) + the blend's own time
-- at `p.Rate` (gap / Rate) + `p.Lead`, so the legs are handed over before the flatten turns the ankles; once started it
-- completes, at most `p.Rate` deg/s on the widest leg gap (`gap`, heldLandGap of this frame's unblended legs).
export type HeldLandParams = { Knee: number, Rate: number, Lead: number }
function PoseMath.heldLandStep(
	h: number,
	knee: number,
	tLeft: number,
	clearTime: number,
	gap: number,
	dt: number,
	p: HeldLandParams
): number
	if h >= 1 then
		return 1
	end
	if h <= 0 and (knee > p.Knee or tLeft > clearTime + gap / math.max(p.Rate, 1e-3) + p.Lead) then
		return 0
	end
	return math.min(math.max(h, 0) + math.max(dt, 0) * math.max(p.Rate, 1e-3) / math.max(gap, 1e-3), 1)
end

-- A-251: `pose` with its legs (HeldLandLegs) `h` of the way to `target`'s; every other joint unchanged. h <= 0 = `pose`.
function PoseMath.heldLandLegs(pose: Pose, target: Pose, h: number): Pose
	if h <= 0 then
		return pose
	end
	local out: Pose = table.clone(pose)
	local k = math.min(h, 1)
	for _, name in HELD_LAND_LEGS do
		if pose[name] or target[name] then
			out[name] = PoseMath.lerpJoint(pose[name], target[name], k)
		end
	end
	return out
end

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

-- R-173: should the dive one-shot be (re)built this frame? `holdName` = last frame's hold, `shotAge` = seconds since the
-- running dive shot started (nil = none), `shotFor` = the dive stamp that shot was adopted for (nil = unknown), `stamp` =
-- the dive start seen now (CharacterController's local clock / the NetDiveAt attribute; nil = unknown), `minAge` = the
-- shortest time a dive's start can follow the previous one (Dive.Duration: a new dive can't start during the lunge).
-- Entering the Dive hold always builds a shot (the old holdName rule, the fall-back when no stamp is known). Inside the
-- hold, a stamp that differs from the shot's restarts it, unless the shot is younger than `minAge`: then the stamp only
-- arrived late for this same dive (NetPose and NetDiveAt replicate separately) and the caller just adopts it.
function PoseMath.diveShotStale(
	holdName: string,
	shotAge: number?,
	shotFor: number?,
	stamp: number?,
	minAge: number
): boolean
	if holdName ~= "Dive" or shotAge == nil then
		return true
	end
	return stamp ~= nil and stamp ~= shotFor and shotAge >= minAge
end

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

-- R-024: two CFrames equal within `eps` (position and each axis), as CFrame:FuzzyEq but usable offline.
function PoseMath.cframeNear(a: CFrame, b: CFrame, eps: number): boolean
	return (a.Position - b.Position).Magnitude <= eps
		and (a.XVector - b.XVector).Magnitude <= eps
		and (a.YVector - b.YVector).Magnitude <= eps
		and (a.ZVector - b.ZVector).Magnitude <= eps
end

-- R-024: the base a joint's pose is blended over this frame (BodyAnimator writeJoints). `current` = the joint's
-- Transform now, `written` = what we wrote last frame (nil = nothing), `animBase` = the Animator's value we last saw.
--   "animator": the Animator wrote since our last write (current differs from ours) -> blend over it.
--   "kept": current still equals our write, but our write itself equals the Animator's last value - at the end of a
--           blend-out our output converges on the Animator's pose, so "unchanged" can't tell whether the Animator wrote
--           again. Blend over the Animator's last value (before R-024 this fell through to identity for one frame: the
--           post-dive leg pop).
--   "identity": the Animator did not write this joint; blend over identity so partial weights never feed back (and drop
--               animBase, so a stale Animator value can't come back as "kept" later).
-- Returns (mode, base, animBase to keep).
function PoseMath.transformBase(
	current: CFrame,
	written: CFrame?,
	animBase: CFrame?,
	eps: number
): (string, CFrame, CFrame?)
	if written == nil or not PoseMath.cframeNear(current, written, eps) then
		return "animator", current, current
	end
	if animBase and PoseMath.cframeNear(written, animBase, eps) then
		return "kept", animBase, animBase
	end
	return "identity", CFrame.identity, nil -- the Animator isn't writing this joint: forget its stale value
end

-- R-138: one time base for the procedural animation. The client's GameClock.isFrozen() turns false at the freeze's
-- server untilT, but GameClock.localNow() (the animation clock) stays stopped for one one-way latency longer (it
-- stopped when the freeze attribute arrived). Returns nil = hold every joint this frame (frozen, or the clock has not
-- moved since the last animated frame), else the animation dt = now - lastNow (frameDt on the very first frame), so
-- every layer (one-shots, holds, shuffle, breath, look-at, flight) advances on the same clock.
function PoseMath.animTick(frozen: boolean, now: number, lastNow: number?, frameDt: number): number?
	if frozen then
		return nil
	end
	if lastNow == nil then
		return frameDt
	end
	if now <= lastNow then
		return nil
	end
	return now - lastNow
end

-- R-139: the prediction exit of the local serve toss one-shot (ServeToss / JumpServeToss). The toss pose starts when
-- the toss is sent; ServeService can refuse it silently, and then NetServeHold stays true and the ball stays on the
-- palm. `elapsed` = seconds since the one-shot started (tuned clock), `releaseAt` = the release key on that clock
-- (PoseMath.shotOffset), `grace` = Anim.ServeTossRefuseGrace (one round trip), `stillHolding` = NetServeHold now,
-- `refused` = a refusal message for this toss arrived (R-035: TouchRejected kind Toss / JumpToss). true = end the
-- one-shot now and blend back to the ServeHold hold from what is on screen.
function PoseMath.tossRefusedExit(
	elapsed: number,
	releaseAt: number,
	grace: number,
	stillHolding: boolean,
	refused: boolean?
): boolean
	if refused == true then
		return true
	end
	return stillHolding and elapsed > releaseAt + grace
end

-- R-199: the toss-refusal fallback grace at the client's current round trip. The R-035 TossRefused message ends a
-- refused toss at once; this grace only covers a lost message, so it must not cut an accepted toss whose
-- NetServeHold clear is still in flight: max(base, rtt + margin). `rtt` = round trip in s (nil / negative / NaN = 0).
function PoseMath.tossRefuseGrace(base: number, margin: number, rtt: number?): number
	local trip = if rtt and rtt == rtt and rtt > 0 then rtt else 0
	return math.max(base, trip + margin)
end

-- T-187 item 8 (GAMEFEEL_RESPONSIVENESS §3.6): seconds a new hold takes to blend in. The holds the local player starts
-- with a press (Anim.PlayerHolds: stance, set ready, block, the jump dip) take Anim.PlayerHoldBlendIn (shorter, same
-- QuadOut ease-out), so the press shows at once; other bodies' holds and every other hold keep Anim.BlendIn, the blend
-- back to None keeps Anim.BlendOut, the spike cock its own blend, the dive starts from the current output.
-- `playerHolds` = Config.Anim.PlayerHolds, `tune` = Tune.get.
function PoseMath.holdBlend(
	name: string,
	isLocal: boolean,
	playerHolds: { [string]: boolean },
	tune: (key: string) -> number
): number
	if name == "Dive" then
		return 1e-3
	elseif name == "None" then
		return tune("Anim.BlendOut")
	elseif name == "SpikeCharge" then
		return tune("Anim.SpikeCockBlend")
	elseif isLocal and playerHolds[name] == true then
		return tune("Anim.PlayerHoldBlendIn")
	end
	return tune("Anim.BlendIn")
end

return PoseMath
