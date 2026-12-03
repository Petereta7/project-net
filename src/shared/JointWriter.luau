--!strict
-- T-159 item 1 (Avatar Joint Upgrade audit): the joint side of BodyAnimator's pose writer, moved out of the client
-- controller so a Lune row can run it on both joint classes. With AJU on (mandatory from 18 Feb 2027; already on in
-- test spike, STATUS-A T-157 joint-class row) every R15 joint is an AnimationConstraint instead of a Motor6D. Both
-- classes carry `Transform` (the animated offset BodyAnimator writes); they differ only in the parent-side frame:
-- a Motor6D's `C0`, an AnimationConstraint's `Attachment0.CFrame`. Everything here goes through `IsA`, so it touches
-- nothing a non-joint has and needs no Instance in tests (duck-typed fakes with IsA / Transform / Parent).

local PoseMath = require("./PoseMath")

local JointWriter = {}

-- The joint classes BodyAnimator animates (both have a writable `Transform`).
JointWriter.Classes = table.freeze({ "Motor6D", "AnimationConstraint" })

local EMPTY: PoseMath.JointPose = table.freeze({})
local motorOnly = false -- test-only mutation (_motorOnlyForTests): the pre-AJU Motor6D-only check

export type Layer = { pose: PoseMath.Pose, w: number, legW: number?, add: PoseMath.Pose?, rootPre: CFrame? }
-- The writer's per-character state (BodyAnimator's CharState carries these three fields).
export type WriteState = {
	joints: { [string]: any },
	written: { [string]: CFrame },
	animBase: { [string]: CFrame? },
}

-- Is `joint` one of the classes the pose writer drives?
function JointWriter.isJoint(joint: any): boolean
	if joint == nil then
		return false
	end
	for _, class in JointWriter.Classes do
		if motorOnly and class ~= "Motor6D" then
			continue
		end
		if joint:IsA(class) then
			return true
		end
	end
	return false
end

-- Every animated R15 joint of `character` by PoseMath joint name (Motor6D or AnimationConstraint, first match by name).
function JointWriter.findJoints(character: any): { [string]: any }
	local joints = {}
	for _, name in PoseMath.Joints do
		local joint = character:FindFirstChild(name, true)
		if JointWriter.isJoint(joint) then
			joints[name] = joint
		end
	end
	return joints
end

-- The joint's parent-side frame: a Motor6D's C0, or an AnimationConstraint's Attachment0 CFrame (the normalized
-- avatar: Attachment1 = Attachment0 x Transform). Nil for anything else or an AnimationConstraint with no Attachment0.
function JointWriter.parentFrame(joint: any): CFrame?
	if joint == nil then
		return nil
	end
	if joint:IsA("Motor6D") then
		return joint.C0
	elseif joint:IsA("AnimationConstraint") then
		local att = joint.Attachment0
		return if att then att.CFrame else nil
	end
	return nil
end

-- Writes `layer` onto every joint in `st.joints` (blending over the Animator's pose, PoseMath.transformBase).
-- `writeEpsilon` = the CFrame.FuzzyEq tolerance for "the joint still holds what we wrote last frame".
-- R-024 Studio trace: when `trace` is given, each joint's PoseMath.transformBase mode is stored in it.
function JointWriter.writeJoints(
	st: WriteState,
	layer: Layer,
	writeEpsilon: number,
	trace: { [string]: string }?
)
	for _, name in PoseMath.Joints do
		local joint = st.joints[name]
		if not joint or not joint.Parent then
			continue
		end
		local written: CFrame? = st.written[name]
		local current: CFrame = joint.Transform
		-- Transform reads back with float noise, so compare fuzzily (an exact ~= kept our own value as the base).
		-- R-024: "kept" = our last write already equals the Animator's pose (end of a blend-out), so keep blending over it.
		local mode, base, animBase = PoseMath.transformBase(current, written, st.animBase[name], writeEpsilon)
		st.animBase[name] = animBase
		if trace then
			trace[name] = mode
		end
		local addJ = if layer.add then layer.add[name] else nil
		local preJ = if name == "Root" then layer.rootPre else nil
		local jw = PoseMath.jointWeight(name, layer.w, layer.legW) -- A-154
		if jw <= 0 and not addJ and not preJ then
			if written then
				if mode == "identity" then
					joint.Transform = CFrame.identity
				end
				st.written[name] = nil
			end
			st.animBase[name] = nil
			continue
		end
		local final = if jw > 0
			then base:Lerp(PoseMath.toCFrame(name, layer.pose[name] or EMPTY), math.clamp(jw, 0, 1))
			else base
		if addJ then
			final *= PoseMath.toCFrame(name, addJ)
		end
		if preJ then
			final = preJ * final
		end
		joint.Transform = final
		st.written[name] = final
	end
end

-- Test-only mutation: accept only Motor6D (the check before the Avatar Joint Upgrade). Returns the old value.
function JointWriter._motorOnlyForTests(on: boolean): boolean
	local was = motorOnly
	motorOnly = on
	return was
end

return table.freeze(JointWriter)
