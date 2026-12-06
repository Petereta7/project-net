--!strict
-- T-139 step 2 (b) / (c) reference (Coder A): verbatim copies of PoseMath's clampJoint / clampPose and add (= addRaw over
-- scale = lerpPose({}, delta, k)) as they were before step 2 (b) / (c), so PoseMath.spec can compare the new versions with
-- `==` on every value. Test-only; nothing in src requires it. (Limits / the exception constants are read from PoseMath.)
local PoseMath = require("../src/shared/PoseMath")

type Pose = PoseMath.Pose
type JointPose = PoseMath.JointPose
type Range = { min: number, max: number }

local Ref = {}

local function r(min: number, max: number): Range
	return table.freeze({ min = min, max = max })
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

function Ref.clampJoint(
	name: string,
	jp: JointPose,
	cocking: boolean?,
	kickHip: string?
): (JointPose, boolean)
	local limit = (PoseMath.Limits :: any)[name]
	if not limit then
		return jp, false -- Root: no clamp
	end
	local yawRange = limit.yaw
	if cocking and yawRange and (name == "LeftShoulder" or name == "RightShoulder") then
		-- T-214 (not pre-step-2): the clamp is the style range (yaw max 160), and cocking keeps the higher of the two
		yawRange = r(yawRange.min, math.max(yawRange.max, PoseMath.COCKING_SHOULDER_YAW_MAX))
	end
	local pitchRange = limit.pitch
	if kickHip ~= nil and name == kickHip and pitchRange then
		pitchRange = r(math.min(pitchRange.min, PoseMath.DIVE_KICK_HIP_EXT_MAX), pitchRange.max)
	end
	local pitch, a = clampAxis(jp.pitch, pitchRange)
	local yaw, b = clampAxis(jp.yaw, yawRange)
	local roll, c = clampAxis(jp.roll, limit.roll)
	return { pitch = pitch, yaw = yaw, roll = roll, offset = jp.offset }, a or b or c
end

function Ref.clampPose(pose: Pose, cocking: boolean?, kickHip: string?): (Pose, { string })
	local out: Pose = {}
	local clamped = {}
	for name, jp in pose do
		local c, hit = Ref.clampJoint(name, jp, cocking, kickHip)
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

local function lerpJoint(a: JointPose?, b: JointPose?, t: number): JointPose
	local x: JointPose = a or {}
	local y: JointPose = b or {}
	return {
		pitch = lerpNumber(x.pitch, y.pitch, t),
		yaw = lerpNumber(x.yaw, y.yaw, t),
		roll = lerpNumber(x.roll, y.roll, t),
		offset = lerpOffset(x.offset, y.offset, t),
	}
end

-- lerpPose without the slerp option (scale never passed one)
local function lerpPose(a: Pose, b: Pose, t: number): Pose
	local out: Pose = {}
	for name, jp in a do
		out[name] = lerpJoint(jp, b[name], t)
	end
	for name, jp in b do
		if out[name] == nil then
			out[name] = lerpJoint(nil, jp, t)
		end
	end
	return out
end

local function scale(pose: Pose, k: number): Pose
	return lerpPose({}, pose, k)
end

local function addRaw(base: Pose, delta: Pose): Pose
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

function Ref.add(base: Pose, delta: Pose, k: number?): Pose
	return addRaw(base, scale(delta, k or 1))
end

Ref.lerpPose = lerpPose
Ref.lerpJoint = lerpJoint -- R-177: the pre-(c) lerpJoint (a fresh `{}` per missing side, no frozen EMPTY_JOINT)

return Ref
