--!strict
-- PoseGuard (T-214): the hard guards that stay when the §8 joint limits become a suggestion (human 9:00 PM PST Dec 5:
-- "yea the joint limit is mainly a suggestion but for more impact / better game feel go ahead and bypass it, apply this to
-- all animations"; 8:40 PM: "it was mainly so that we didnt make weird animations like the arms being backwards").
-- PoseMath clamps every joint to the wide style range (PoseMath.StyleLimits); these checks run on the FK output (part
-- CFrames, PoseMetrics.Rig), not on angles, and are what fails a pose in the pose report (tools/pose_report):
--   * hinge: an elbow or knee bends one way only (elbow: the forearm toward the upper arm's front; knee: the shin toward
--     the thigh's back) and does not twist about the limb;
--   * through the body: no limb part's centre line (upper arm, forearm, hand, thigh, shin, foot) runs inside the torso
--     (UpperTorso, LowerTorso) or the head box deeper than PEN_TOL_ARM (arms) / PEN_TOL_LEG (legs); the thigh is not
--     tested against the LowerTorso (it pivots on that box's bottom face, so every hip flexion past 90° dips its root in:
--     a rig artefact, not a pose). The leg margin is wider because the human's SPIKED tuck (SpikeTuckHold / SpikeScrunch,
--     T-071) pulls the knees into the chest: the blocky R15 boxes overlap 0.29 there (measured, T-214);
--   * arm backwards: an arm hanging below horizontal (its axis more than BACK_HANG below the torso's horizontal) whose
--     elbow is bent at least BACK_FLEX and folds the forearm backward (the flex direction's torso-back share > BACK_DIR):
--     the elbow points forward while the forearm folds behind it. (No "hand behind the shoulder plane" condition: an arm
--     reaching forward whose forearm folds back toward the body reads just as broken; an arm raised past horizontal
--     folds back naturally, the set / spike cock, and is never flagged.)
--   * step: the largest joint turn between two consecutive frames (maxStep), against STEP_MAX degrees (pops are a weird
--     look too). The report fails a step over STEP_MAX that the clinical clamp did not have (a pop the style range adds);
--     the authored fast frames already over it (the SPIKED whips, the serve snap, the dive) are listed as info (Q-154).
--     The one named exception to STEP_MAX (A-243): FAST_SEGMENTS, the spike's wind-up and its tuck after contact.
-- Pure: no Instance access, loads in Lune (needs the CFrame / Vector3 datatypes).

local PoseMath = require("./PoseMath")

local PoseGuard = {}

export type Part = { cf: CFrame, size: Vector3 }
export type Rig = { [string]: Part }

PoseGuard.STEP_MAX = 12 -- degrees per frame, any joint, any blend
PoseGuard.POP_GROWTH = 1.1 -- a step over STEP_MAX is a pop the style range added when it beats the clinical step x this + 0.5°
PoseGuard.HINGE_TOL = 1 -- degrees a hinge may read the wrong way (float noise)
PoseGuard.TWIST_TOL = 2 -- degrees of twist about a hinge's axis
PoseGuard.PEN_TOL_ARM = 0.15 -- studs an arm part's centre line may run inside the torso / head box (worst today 0.08)
PoseGuard.PEN_TOL_LEG = 0.35 -- studs for a leg part (the SPIKED tuck: 0.29 today, see the header)
PoseGuard.BACK_HANG = 0.3 -- the arm axis' downward share (torso frame) past which it counts as hanging
PoseGuard.BACK_FLEX = 30 -- degrees of elbow flexion before a fold direction counts
PoseGuard.BACK_DIR = 0.5 -- the flex direction's backward share (torso frame) that reads as "backwards"

local SIDES = { "Left", "Right" }
local AXIS_SAMPLES = 9

local function deg(x: number): number
	return math.deg(x)
end

-- The hinge reading of `child` in `parent`'s frame: (flex degrees, + = toward the parent's front (-Z); twist degrees).
local function hingeAngles(parent: CFrame, child: CFrame): (number, number)
	local d = parent:VectorToObjectSpace(-child.UpVector)
	local flex = deg(math.atan2(-d.Z, -d.Y))
	local dot = math.clamp(parent.RightVector:Dot(child.RightVector), -1, 1)
	return flex, deg(math.acos(dot))
end

local HINGES = {
	{ joint = "Elbow", parent = "UpperArm", child = "LowerArm", sign = 1 },
	{ joint = "Knee", parent = "UpperLeg", child = "LowerLeg", sign = -1 },
}

-- Elbow / knee hinge failures, as readable lines ("LeftElbow bends backward 4.2°", "RightKnee twisted 7.0°").
function PoseGuard.hinges(rig: Rig): { string }
	local out: { string } = {}
	for _, side in SIDES do
		for _, h in HINGES do
			local a, b = rig[side .. h.parent], rig[side .. h.child]
			if a and b then
				local flex, twist = hingeAngles(a.cf, b.cf)
				local bend = flex * h.sign -- elbow: forward flex is +; knee: the shin folds back (-)
				local name = side .. h.joint
				if bend < -PoseGuard.HINGE_TOL then
					table.insert(out, `{name} bends the wrong way {string.format("%.1f", -bend)}°`)
				end
				if twist > PoseGuard.TWIST_TOL then
					table.insert(out, `{name} twisted {string.format("%.1f", twist)}°`)
				end
			end
		end
	end
	return out
end

-- Signed distance from world point `p` to the box `part` (studs, negative inside).
function PoseGuard.boxDistance(part: Part, p: Vector3): number
	local l = part.cf:PointToObjectSpace(p)
	local hx, hy, hz = part.size.X / 2, part.size.Y / 2, part.size.Z / 2
	local qx, qy, qz = math.abs(l.X) - hx, math.abs(l.Y) - hy, math.abs(l.Z) - hz
	local ox, oy, oz = math.max(qx, 0), math.max(qy, 0), math.max(qz, 0)
	local outside = math.sqrt(ox * ox + oy * oy + oz * oz)
	return outside + math.min(math.max(qx, qy, qz), 0)
end

-- The limb parts and the body boxes each is tested against.
local LIMBS: { { string } } = {
	{ "arm", "UpperArm", "UpperTorso", "LowerTorso", "Head" },
	{ "arm", "LowerArm", "UpperTorso", "LowerTorso", "Head" },
	{ "arm", "Hand", "UpperTorso", "LowerTorso", "Head" },
	{ "leg", "UpperLeg", "UpperTorso", "Head" },
	{ "leg", "LowerLeg", "UpperTorso", "LowerTorso", "Head" },
	{ "leg", "Foot", "UpperTorso", "LowerTorso", "Head" },
}

-- The deepest a limb part's centre line runs inside a body box (studs, 0 = none) and the pair ("RightHand/Head").
-- `kind` "arm" / "leg" limits it to those parts (nil = both).
function PoseGuard.penetration(rig: Rig, kind: string?): (number, string)
	local worst, pair = 0, ""
	for _, side in SIDES do
		for _, limb in LIMBS do
			local part = rig[side .. limb[2]]
			if part and (kind == nil or kind == limb[1]) then
				local h = part.size.Y / 2
				for i = 3, #limb do
					local body = rig[limb[i]]
					if body then
						for k = 0, AXIS_SAMPLES - 1 do
							local y = h - 2 * h * k / (AXIS_SAMPLES - 1)
							local depth = -PoseGuard.boxDistance(body, part.cf * Vector3.new(0, y, 0))
							if depth > worst then
								worst, pair = depth, `{side}{limb[2]}/{limb[i]}`
							end
						end
					end
				end
			end
		end
	end
	return worst, pair
end

-- "Arm backwards" failures per side (see the header).
function PoseGuard.armBackwards(rig: Rig): { string }
	local out: { string } = {}
	local torso = rig.UpperTorso
	if not torso then
		return out
	end
	for _, side in SIDES do
		local upper, lower = rig[side .. "UpperArm"], rig[side .. "LowerArm"]
		if upper and lower then
			local flex = hingeAngles(upper.cf, lower.cf)
			local down = torso.cf:VectorToObjectSpace(-upper.cf.UpVector)
			local fold = torso.cf:VectorToObjectSpace(upper.cf.LookVector)
			if
				flex >= PoseGuard.BACK_FLEX
				and down.Y < -PoseGuard.BACK_HANG
				and fold.Z > PoseGuard.BACK_DIR
			then
				table.insert(
					out,
					`{side} arm backwards: flex {string.format("%.0f", flex)}°, fold back {string.format(
						"%.2f",
						fold.Z
					)}`
				)
			end
		end
	end
	return out
end

-- Every guard on one FK frame: the failure lines (empty = the pose passes).
function PoseGuard.check(rig: Rig): { string }
	local out = PoseGuard.hinges(rig)
	for _, k in
		{ { kind = "arm", tol = PoseGuard.PEN_TOL_ARM }, { kind = "leg", tol = PoseGuard.PEN_TOL_LEG } }
	do
		local depth, pair = PoseGuard.penetration(rig, k.kind)
		if depth > k.tol then
			table.insert(out, `{pair} through the body {string.format("%.2f", depth)}`)
		end
	end
	for _, line in PoseGuard.armBackwards(rig) do
		table.insert(out, line)
	end
	return out
end

-- The rotation between two values of joint `name` (degrees, shortest arc), as toCFrame draws them.
function PoseGuard.jointStep(name: string, a: PoseMath.JointPose?, b: PoseMath.JointPose?): number
	local ca = PoseMath.toCFrame(name, a or {}).Rotation
	local cb = PoseMath.toCFrame(name, b or {}).Rotation
	local _, angle = (ca:Inverse() * cb):ToAxisAngle()
	local d = math.abs(deg(angle)) % 360
	return if d > 180 then 360 - d else d
end

-- The largest joint step between two consecutive frames' poses and its joint (Root's rotation included).
function PoseGuard.maxStep(a: PoseMath.Pose, b: PoseMath.Pose): (number, string)
	local worst, joint = 0, ""
	for _, name in PoseMath.Joints do
		local ja, jb = a[name], b[name]
		if ja ~= nil or jb ~= nil then
			local s = PoseGuard.jointStep(name, ja, jb)
			if s > worst then
				worst, joint = s, name
			end
		end
	end
	return worst, joint
end

-- A-241 / A-243 (human 5:55 PM PST Dec 7, "Follow the spiked clip"): the ONE named exception to STEP_MAX. The spike's
-- wind-up (@from -> SpikeAction, the contact key) and its tuck after contact (SpikeAction -> SpikeScrunch, T-078's "tucked
-- 2 frames after contact") keep their authored speed (knees 2300-4800 deg/s, Q-188). Nothing else is excused: the spike's
-- way out of the tuck (R-228), its landing, and every other shot keep <= STEP_MAX a 60-fps frame. Shot name -> the
-- excused key segments, each { from key pose, to key pose } as named in that one-shot's Keys (Config).
PoseGuard.FAST_SEGMENTS = table.freeze({
	Spike = table.freeze({
		table.freeze({ "@from", "SpikeAction" }), -- the wind-up
		table.freeze({ "SpikeAction", "SpikeScrunch" }), -- the tuck after contact
	}),
})

-- Whether joint clock times `ja` -> `jb` (PoseMath.jointClock, the key time the joint is drawn at on two consecutive
-- frames) lie inside the excused segments of `shot` (keys: the shot's key list, `pose` names and `t` as played, so a
-- fitted / rescaled timeline works too). Both clocks must sit in one excused segment or in two that share a key.
function PoseGuard.fastAllowed(
	shot: string,
	keys: { { t: number, pose: string } },
	ja: number,
	jb: number
): boolean
	local segs = PoseGuard.FAST_SEGMENTS[shot]
	if segs == nil then
		return false
	end
	local spans: { { number } } = {}
	for _, seg in segs do
		local from, to
		for i = 1, #keys - 1 do
			if keys[i].pose == seg[1] and keys[i + 1].pose == seg[2] then
				from, to = keys[i].t, keys[i + 1].t
				break
			end
		end
		if from ~= nil then
			table.insert(spans, { from, to })
		end
	end
	local function inside(x: number): number?
		for i, s in spans do
			if x >= s[1] - 1e-9 and x <= s[2] + 1e-9 then
				return i
			end
		end
		return nil
	end
	local ia, ib = inside(ja), inside(jb)
	if ia == nil or ib == nil then
		return false
	end
	local a, b = spans[ia], spans[ib]
	return ia == ib or math.abs(a[2] - b[1]) < 1e-9 or math.abs(b[2] - a[1]) < 1e-9
end

-- A step over STEP_MAX that the clinical clamp's same frame did not have (`styleStep` past `clinicalStep` x POP_GROWTH +
-- 0.5°): the widened range made a pop. An authored fast frame (both over STEP_MAX, within the margin) is not one.
function PoseGuard.addedPop(styleStep: number, clinicalStep: number): boolean
	return styleStep > PoseGuard.STEP_MAX and styleStep > clinicalStep * PoseGuard.POP_GROWTH + 0.5
end

return PoseGuard
