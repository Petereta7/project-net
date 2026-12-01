--!strict
-- T-139 suspect 1 step 3 (Coder A): PoseMath.toCFrame as it was before the one-CFrame rewrite (PoseMath at 503c10c),
-- copied verbatim. The same-process reference for the tolerance rows in tests/PoseBench.spec and
-- tests/PoseBench run({ cframeReference = true }).
local PoseMath = require("../src/shared/PoseMath")

type JointPose = PoseMath.JointPose

local Ref = {}

local function sideSigns(name: string): (number, number)
	if string.sub(name, 1, 4) == "Left" then
		return -1, 1
	elseif string.sub(name, 1, 5) == "Right" then
		return 1, -1
	end
	return 1, 1
end

function Ref.toCFrame(name: string, jp: JointPose): CFrame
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

return Ref
