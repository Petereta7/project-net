--!strict
-- T-159 item 1 (Avatar Joint Upgrade audit): the joint side of BodyAnimator's pose writer, moved out of the client
-- controller so a Lune row can run it on both joint classes. With AJU on (mandatory from 18 Feb 2027; already on in
-- test spike, STATUS-A T-157 joint-class row) every R15 joint is an AnimationConstraint instead of a Motor6D. Both
-- classes carry `Transform` (the animated offset BodyAnimator writes); they differ only in the parent-side frame:
-- a Motor6D's `C0`, an AnimationConstraint's `Attachment0.CFrame`. Everything here goes through `IsA`, so it touches
-- nothing a non-joint has and needs no Instance in tests (duck-typed fakes with IsA / Transform / Parent).

local FloorGuard = require("./FloorGuard")
local HitStop = require("./HitStop")
local PoseMath = require("./PoseMath")

local JointWriter = {}

-- The joint classes BodyAnimator animates (both have a writable `Transform`).
JointWriter.Classes = table.freeze({ "Motor6D", "AnimationConstraint" })

local EMPTY: PoseMath.JointPose = table.freeze({})
local motorOnly = false -- test-only mutation (_motorOnlyForTests): the pre-AJU Motor6D-only check

-- R-191: `floor` / `floorW` = FloorGuard's chain and weight (the Root rises so no drawn sole is under the floor).
-- R-227: `cap` = the most (radians) any joint we write may turn from its last written transform this frame
-- (HitStop.limitJoint: the catch-up after an AtTouch hit-stop); nil = no cap.
-- T-211 part A (Q-189): `legCap` = the most (radians) a leg joint (hips, knees, ankles) may turn this frame from what
-- was DRAWN on it last frame (`st.drawn`: our write before the swing lift, or the Animator's, so a switch from
-- Roblox's run is caught up too); `swing` = with `floor`'s chain, after the caps the Root rises (FloorGuard.lift) so
-- each foot's lowest corner is >= min(the rest sole, the same foot in `pose` at full weight) - tol: the hips sit only
-- as low as the catching-up legs allow, and never higher than the pose itself (the Dip stands its soles under the
-- rest sole by design). nil = off.
-- A-247 (Q-192): `chargeW` = the guard's weight for the grounded JumpCharge hold (FloorGuard.weight), `chargeClear` =
-- how far under the rest sole its soles may sit (Anim.ApproachStep.SwingClear): the Root rises (no joint changes) so
-- each sole is >= rest - chargeClear (the Dip's own Root drop sank both soles 0.09 under the floor top), and the swing
-- want is raised to the same line by chargeW. `chargeTo` (the blend out of the charge) = the next hold's target: the
-- line is then min(rest, that pose's own lowest sole) - chargeClear, so a next hold that sinks its own soles (Stance)
-- is reached without a Root drop on the frame the guard ends.
export type Swing = { tol: number }
export type Layer = {
	pose: PoseMath.Pose,
	w: number,
	legW: number?,
	add: PoseMath.Pose?,
	rootPre: CFrame?,
	floor: FloorGuard.Chain?,
	floorW: number?,
	chargeW: number?,
	chargeClear: number?,
	chargeTo: PoseMath.Pose?,
	cap: number?,
	legCap: number?,
	swing: Swing?,
}
-- The writer's per-character state (BodyAnimator's CharState carries these three fields).
export type WriteState = {
	joints: { [string]: any },
	written: { [string]: CFrame },
	animBase: { [string]: CFrame? },
	drawn: { [string]: CFrame }?, -- T-211 part A: each leg joint as drawn last frame (nil = not tracked)
}

local LEG: { [string]: boolean } = table.freeze({
	LeftHip = true,
	LeftKnee = true,
	LeftAnkle = true,
	RightHip = true,
	RightKnee = true,
	RightAnkle = true,
})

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

-- R-191: the joint's child-side frame: a Motor6D's C1, or an AnimationConstraint's Attachment1 CFrame.
function JointWriter.childFrame(joint: any): CFrame?
	if joint == nil then
		return nil
	end
	if joint:IsA("Motor6D") then
		return joint.C1
	elseif joint:IsA("AnimationConstraint") then
		local att = joint.Attachment1
		return if att then att.CFrame else nil
	end
	return nil
end

-- R-191: every joint's parent / child frames, for FloorGuard.chain (joints missing a frame are left out).
function JointWriter.frames(joints: { [string]: any }): FloorGuard.Frames
	local frames: FloorGuard.Frames = {}
	for name, joint in joints do
		local c0, c1 = JointWriter.parentFrame(joint), JointWriter.childFrame(joint)
		if c0 and c1 then
			frames[name] = { c0 = c0, c1 = c1 }
		end
	end
	return frames
end

-- Writes `layer` onto every joint in `st.joints` (blending over the Animator's pose, PoseMath.transformBase).
-- `writeEpsilon` = the CFrame.FuzzyEq tolerance for "the joint still holds what we wrote last frame".
-- R-024 Studio trace: when `trace` is given, each joint's PoseMath.transformBase mode is stored in it.
-- R-227: returns true when `layer.cap` held back at least one joint this frame (the catch-up isn't done).
-- T-211 part A: the second value is the same for `layer.legCap`.
function JointWriter.writeJoints(
	st: WriteState,
	layer: Layer,
	writeEpsilon: number,
	trace: { [string]: string }?
): (boolean, boolean)
	local cap, legCap = layer.cap, layer.legCap
	local held, legHeld = false, false
	local drawn = st.drawn
	local function limited(name: string, final: CFrame): CFrame
		local out = final
		local from: CFrame? = st.written[name]
		if cap ~= nil and from then
			local c
			out, c = HitStop.limitJoint(from, out, cap)
			held = held or c
		end
		local seen: CFrame? = if drawn then drawn[name] else nil
		if legCap ~= nil and seen and LEG[name] then
			local c
			out, c = HitStop.limitJoint(seen, out, legCap)
			legHeld = legHeld or c
		end
		return out
	end
	-- R-191: with a floor guard the transforms are collected first (the guard needs the whole drawn leg), then written.
	-- T-211 part A: likewise with a swing lift (it needs the capped legs and the Root).
	local runW, chargeW = layer.floorW or 0, layer.chargeW or 0
	local chargeClear = layer.chargeClear or 0
	local guard = if layer.floor and (runW > 0 or chargeW > 0) then layer.floor else nil
	local swing = if layer.floor and layer.swing then layer.swing else nil
	local collect = guard ~= nil or swing ~= nil
	local finals: { [string]: CFrame } = {} -- every leg joint as drawn this frame (the guard's FK input)
	local ours: { [string]: boolean } = {} -- the joints this layer writes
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
			if collect then
				finals[name] = joint.Transform -- drawn as it stands (the Animator's), for the guard's legs
			end
			if drawn and LEG[name] then
				drawn[name] = joint.Transform
			end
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
		if collect then
			finals[name] = final
			ours[name] = true
			continue
		end
		final = limited(name, final)
		joint.Transform = final
		st.written[name] = final
		if drawn and LEG[name] then
			drawn[name] = final
		end
	end
	if not collect then
		return held, legHeld
	end
	if guard and ours.Root then
		local e = FloorGuard.raise(guard, finals) * runW
		if chargeW > 0 then
			local drop = chargeClear
			if layer.chargeTo then
				local to: { [string]: CFrame } = {}
				for name in LEG do
					to[name] = PoseMath.toCFrame(name, layer.chargeTo[name] or EMPTY)
				end
				to.Root = PoseMath.toCFrame("Root", layer.chargeTo.Root or EMPTY)
				drop += math.max(0, guard.rest - FloorGuard.lowest(guard, to))
			end
			e = math.max(e, FloorGuard.raise(guard, finals, drop) * chargeW)
		end
		finals.Root = FloorGuard.lift(guard, finals.Root, e)
	end
	for name in ours do
		finals[name] = limited(name, finals[name])
		if drawn and LEG[name] then
			drawn[name] = finals[name]
		end
	end
	if swing and ours.Root then
		local chain = layer.floor :: FloorGuard.Chain
		local target: { [string]: CFrame } = {}
		for name in LEG do
			target[name] = PoseMath.toCFrame(name, layer.pose[name] or EMPTY)
		end
		target.Root = PoseMath.toCFrame("Root", layer.pose.Root or EMPTY)
		local wants: { [string]: number } = {}
		for _, side in FloorGuard.SIDES do
			local own = FloorGuard.legLowest(chain, side, target) or chain.rest
			local want = math.min(chain.rest, own) - swing.tol
			-- A-247: the charge guard's line (rest - chargeClear), by its weight
			wants[side] = want + chargeW * math.max(0, chain.rest - chargeClear - want)
		end
		finals.Root = FloorGuard.lift(chain, finals.Root, FloorGuard.raiseTo(chain, finals, wants))
	end
	for name in ours do
		local final = finals[name]
		st.joints[name].Transform = final
		st.written[name] = final
	end
	return held, legHeld
end

-- Test-only mutation: accept only Motor6D (the check before the Avatar Joint Upgrade). Returns the old value.
function JointWriter._motorOnlyForTests(on: boolean): boolean
	local was = motorOnly
	motorOnly = on
	return was
end

return table.freeze(JointWriter)
