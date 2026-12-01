--!strict
-- A-134 (Coder A): the CFrame leg maths as it was before the plain-number rewrite (PoseMath at 2f6bef7: footPlant,
-- legVector, legIK (step 2 (a)'s table-free Gauss-Newton), footSpacing), copied verbatim except that the calls between
-- them go to this copy. The same-process reference for A-134's tolerance rows (<= 1e-4 deg per output, maxDiff <= 1e-4
-- on the written CFrames): tests/PoseMath.spec and tests/PoseBench run({ legsReference = true }).
local PoseMath = require("../src/shared/PoseMath")
-- T-139 step 3: the CFrame.Angles toCFrame these were written against (PoseMath.toCFrame is one CFrame.new now).
local toCFrame = require("./PoseRefCFrame").toCFrame

type JointPose = PoseMath.JointPose
type Pose = PoseMath.Pose
type Range = PoseMath.Range

local Ref = {}

local EMPTY_JOINT: JointPose = table.freeze({}) :: any
local SIDES = table.freeze({ "Left", "Right" })
local SIDE_HIP = table.freeze({ Left = "LeftHip", Right = "RightHip" })
local SIDE_KNEE = table.freeze({ Left = "LeftKnee", Right = "RightKnee" })
local SIDE_ANKLE = table.freeze({ Left = "LeftAnkle", Right = "RightAnkle" })
local HIP_NAME = { Left = "LeftHip", Right = "RightHip" }
local KNEE_NAME = { Left = "LeftKnee", Right = "RightKnee" }

local function sideSigns(name: string): (number, number)
	if string.sub(name, 1, 4) == "Left" then
		return -1, 1
	elseif string.sub(name, 1, 5) == "Right" then
		return 1, -1
	end
	return 1, 1
end

function Ref.footPlant(pose: Pose, keepPitch: boolean?): Pose
	local out: Pose = table.clone(pose)
	local root = toCFrame("Root", pose.Root or EMPTY_JOINT).Rotation
	for _, side in SIDES do
		local hipName, kneeName = SIDE_HIP[side], SIDE_KNEE[side]
		local chain = root
			* toCFrame(hipName, pose[hipName] or EMPTY_JOINT)
			* toCFrame(kneeName, pose[kneeName] or EMPTY_JOINT)
		local u = chain.Rotation:VectorToObjectSpace(Vector3.new(0, 1, 0))
		local rollSign = if side == "Left" then -1 else 1
		local ankleName = SIDE_ANKLE[side]
		local sheetAnkle = pose[ankleName]
		local ankle: JointPose = if sheetAnkle then table.clone(sheetAnkle) else {}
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

function Ref.legVector(
	side: string,
	rootRot: CFrame,
	hip: JointPose,
	knee: JointPose,
	thigh: number,
	shin: number
): Vector3
	local h = toCFrame(side .. "Hip", hip).Rotation
	local k = toCFrame(side .. "Knee", knee).Rotation
	return rootRot * (h * (Vector3.new(0, -thigh, 0) + k * Vector3.new(0, -shin, 0)))
end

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

local function legAt(
	hipRoll: number,
	hipYaw: number,
	kneeRoll: number,
	kneeYaw: number,
	rootRot: CFrame,
	pitch: number,
	roll: number,
	yaw: number,
	kneePitch: number,
	thigh: number,
	shin: number
): Vector3
	local h = CFrame.Angles(math.rad(pitch), 0, 0)
		* CFrame.Angles(0, 0, math.rad(roll * hipRoll))
		* CFrame.Angles(0, math.rad(yaw * hipYaw), 0)
	local k = CFrame.Angles(math.rad(kneePitch), 0, 0)
		* CFrame.Angles(0, 0, math.rad(0 * kneeRoll))
		* CFrame.Angles(0, math.rad(0 * kneeYaw), 0)
	return rootRot * (h * (Vector3.new(0, -thigh, 0) + k * Vector3.new(0, -shin, 0)))
end

function Ref.legIK(
	side: string,
	rootRot: CFrame,
	hip: JointPose,
	knee: JointPose,
	thigh: number,
	shin: number,
	target: Vector3
): (number, number, number)
	-- T-139 step 2 (a): no tables per call or per step (the angles, limits, Jacobian and Cramer minors are locals);
	-- every value is computed in the old order, so the result is bit-identical (tests/PoseMath.spec legIK row).
	local hipName, kneeName = HIP_NAME[side], KNEE_NAME[side]
	local hipLimit, kneeLimit = PoseMath.Limits[hipName], PoseMath.Limits[kneeName]
	local min1, min2, min3 =
		(hipLimit.pitch :: Range).min, (hipLimit.roll :: Range).min, (kneeLimit.pitch :: Range).min
	local max1, max2, max3 =
		(hipLimit.pitch :: Range).max, (hipLimit.roll :: Range).max, (kneeLimit.pitch :: Range).max
	local hipRoll, hipYaw = sideSigns(hipName)
	local kneeRoll, kneeYaw = sideSigns(kneeName)
	local yaw = hip.yaw or 0
	local base = Ref.legVector(side, rootRot, hip, knee, thigh, shin)
	local miss = rootRot:VectorToObjectSpace(target - base)
	local outward = if side == "Left" then -1 else 1
	local gp, gr = PoseMath.lockHip(-miss.Z, miss.X * outward, math.max(base.Magnitude, 0.1))
	local x1 = math.clamp((hip.pitch or 0) + gp, min1, max1)
	local x2 = math.clamp((hip.roll or 0) + gr, min2, max2)
	local x3 = math.clamp(knee.pitch or 0, min3, max3)
	local h = 0.25 -- degrees, finite-difference step
	for _ = 1, 8 do
		local p = legAt(hipRoll, hipYaw, kneeRoll, kneeYaw, rootRot, x1, x2, yaw, x3, thigh, shin)
		local res = target - p
		if res.Magnitude < 1e-5 then
			break
		end
		local c1 = (legAt(hipRoll, hipYaw, kneeRoll, kneeYaw, rootRot, x1 + h, x2, yaw, x3, thigh, shin) - p)
			/ h
		local c2 = (legAt(hipRoll, hipYaw, kneeRoll, kneeYaw, rootRot, x1, x2 + h, yaw, x3, thigh, shin) - p)
			/ h
		local c3 = (legAt(hipRoll, hipYaw, kneeRoll, kneeYaw, rootRot, x1, x2, yaw, x3 + h, thigh, shin) - p)
			/ h
		-- J^T J (+ 1e-6 on the diagonal; the old version added 0 off it) and J^T r
		local a11, a12, a13 = c1:Dot(c1) + 1e-6, c1:Dot(c2) + 0, c1:Dot(c3) + 0
		local a21, a22, a23 = c2:Dot(c1) + 0, c2:Dot(c2) + 1e-6, c2:Dot(c3) + 0
		local a31, a32, a33 = c3:Dot(c1) + 0, c3:Dot(c2) + 0, c3:Dot(c3) + 1e-6
		local b1, b2, b3 = c1:Dot(res), c2:Dot(res), c3:Dot(res)
		-- 3x3 solve by Cramer; stop when singular
		local d = det3(a11, a12, a13, a21, a22, a23, a31, a32, a33)
		if math.abs(d) < 1e-12 then
			break
		end
		local dx1 = det3(b1, a12, a13, b2, a22, a23, b3, a32, a33) / d
		local dx2 = det3(a11, b1, a13, a21, b2, a23, a31, b3, a33) / d
		local dx3 = det3(a11, a12, b1, a21, a22, b2, a31, a32, b3) / d
		x1 = math.clamp(x1 + math.clamp(dx1, -30, 30), min1, max1)
		x2 = math.clamp(x2 + math.clamp(dx2, -30, 30), min2, max2)
		x3 = math.clamp(x3 + math.clamp(dx3, -30, 30), min3, max3)
	end
	return x1, x2, x3
end

function Ref.footSpacing(pose: Pose, hipHalfWidth: number, thigh: number, shin: number): number
	local root = toCFrame("Root", pose.Root or EMPTY_JOINT).Rotation
	local leftX, rightX = 0, 0
	for i, side in SIDES do
		local hipName, kneeName = SIDE_HIP[side], SIDE_KNEE[side]
		local hip = toCFrame(hipName, pose[hipName] or EMPTY_JOINT).Rotation
		local knee = toCFrame(kneeName, pose[kneeName] or EMPTY_JOINT).Rotation
		local hipPos = Vector3.new(if i == 1 then -hipHalfWidth else hipHalfWidth, 0, 0)
		local foot = hipPos + hip * (Vector3.new(0, -thigh, 0) + knee * Vector3.new(0, -shin, 0))
		if i == 1 then
			leftX = (root * foot).X
		else
			rightX = (root * foot).X
		end
	end
	return rightX - leftX
end

return Ref
