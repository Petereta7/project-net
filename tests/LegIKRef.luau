--!strict
-- T-139 step 2 (a) (Coder A): the pre-step-2 PoseMath.legIK (tables per Gauss-Newton step), kept verbatim as the
-- bit-identical reference for the table-free rewrite. `damping` (default 1e-6, the shipped value) exists only so the
-- mutation row can prove the comparison is sensitive.
local PoseMath = require("../src/shared/PoseMath")
local PoseRefLegs = require("./PoseRefLegs") -- A-134: the CFrame legVector this copy was written against

type Range = { min: number, max: number }

local LegIKRef = {}

local function det3(m: { { number } }): number
	return m[1][1] * (m[2][2] * m[3][3] - m[2][3] * m[3][2])
		- m[1][2] * (m[2][1] * m[3][3] - m[2][3] * m[3][1])
		+ m[1][3] * (m[2][1] * m[3][2] - m[2][2] * m[3][1])
end

local function solve3(a: { { number } }, b: { number }): { number }?
	local d = det3(a)
	if math.abs(d) < 1e-12 then
		return nil
	end
	local x = {}
	for col = 1, 3 do
		local m = { table.clone(a[1]), table.clone(a[2]), table.clone(a[3]) }
		for row = 1, 3 do
			m[row][col] = b[row]
		end
		x[col] = det3(m) / d
	end
	return x
end

function LegIKRef.legIK(
	side: string,
	rootRot: CFrame,
	hip: PoseMath.JointPose,
	knee: PoseMath.JointPose,
	thigh: number,
	shin: number,
	target: Vector3,
	damping: number?
): (number, number, number)
	local damp = damping or 1e-6
	local limits = PoseMath.Limits :: any
	local hipLimit, kneeLimit = limits[side .. "Hip"], limits[side .. "Knee"]
	local mins =
		{ (hipLimit.pitch :: Range).min, (hipLimit.roll :: Range).min, (kneeLimit.pitch :: Range).min }
	local maxs =
		{ (hipLimit.pitch :: Range).max, (hipLimit.roll :: Range).max, (kneeLimit.pitch :: Range).max }
	local yaw = hip.yaw
	local base = PoseRefLegs.legVector(side, rootRot, hip, knee, thigh, shin)
	local miss = rootRot:VectorToObjectSpace(target - base)
	local outward = if side == "Left" then -1 else 1
	local gp, gr = PoseMath.lockHip(-miss.Z, miss.X * outward, math.max(base.Magnitude, 0.1))
	local x = {
		math.clamp((hip.pitch or 0) + gp, mins[1], maxs[1]),
		math.clamp((hip.roll or 0) + gr, mins[2], maxs[2]),
		math.clamp(knee.pitch or 0, mins[3], maxs[3]),
	}
	local function at(v: { number }): Vector3
		return PoseRefLegs.legVector(
			side,
			rootRot,
			{ pitch = v[1], roll = v[2], yaw = yaw },
			{ pitch = v[3] },
			thigh,
			shin
		)
	end
	local h = 0.25
	for _ = 1, 8 do
		local p = at(x)
		local res = target - p
		if res.Magnitude < 1e-5 then
			break
		end
		local cols = {}
		for i = 1, 3 do
			local v = table.clone(x)
			v[i] += h
			cols[i] = (at(v) - p) / h
		end
		local jtj = { { 0, 0, 0 }, { 0, 0, 0 }, { 0, 0, 0 } }
		local jtr = { 0, 0, 0 }
		for i = 1, 3 do
			for j = 1, 3 do
				jtj[i][j] = cols[i]:Dot(cols[j]) + (if i == j then damp else 0)
			end
			jtr[i] = cols[i]:Dot(res)
		end
		local dx = solve3(jtj, jtr)
		if not dx then
			break
		end
		for i = 1, 3 do
			x[i] = math.clamp(x[i] + math.clamp(dx[i], -30, 30), mins[i], maxs[i])
		end
	end
	return x[1], x[2], x[3]
end

return LegIKRef
