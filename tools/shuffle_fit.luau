--!strict
-- R-020 offline check of the shuffle foot lock (lune run tools/shuffle_fit [stance] [side] [T062|Classic] [noreach]). Runs PoseMath.shufflePhase /
-- shuffleFeetStep / shuffle at 60 fps and 9.6 studs/s for each shuffle hold and direction, with the rig's leg (RigFK.leg:
-- thigh = hip -> knee attachment, shin = knee -> ankle), and prints per direction: the worst planted-foot
-- slide over one stance phase (world, horizontal), the ankle height range in stance, the minimum foot spacing vs
-- 0.8 x width and the hip / knee extremes. Not part of the game build.

local roblox = require("@lune/roblox") :: any
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local Vector3 = roblox.Vector3

local Config = require("../src/shared/Config")
local PoseMath = require("../src/shared/PoseMath")
local RigFK = require("../tests/RigFK")

-- T-075: the T062 leg BodyAnimator reads from the rig (hip joints +-0.5); arg 3 "Classic" = the classic leg.
-- A-139: arg 4 "noreach" = no reach check in shuffleFeetStep (the pre-A-139 feet, for before / after).
local RIG = if process.args[3] == "Classic" then "Classic" else nil
local NO_REACH = process.args[4] == "noreach"
local LEG = RigFK.leg(RIG :: any)
local THIGH, SHIN, HIP_HALF = LEG.thigh, LEG.shin, LEG.hipHalf
local S = Config.Anim.Shuffle
local params: PoseMath.ShuffleParams = {
	CycleLength = S.CycleLength,
	StanceFraction = tonumber(process.args[1]) or S.StanceFraction,
	SideStanceFraction = tonumber(process.args[2]) or S.SideStanceFraction,
	KneeLift = S.KneeLift,
	RootBob = S.RootBob,
}

local SPEED, DT = 9.6, 1 / 60
local DIRS = {
	{ "forward", 1, 0 },
	{ "back", -1, 0 },
	{ "right", 0, 1 },
	{ "left", 0, -1 },
	{ "diag", 0.7071, 0.7071 },
	{ "backdiag", -0.7071, -0.7071 },
}

local function ankleWorld(body: Vector3, pose: PoseMath.Pose, side: string): Vector3
	local root = pose.Root or {}
	local rot = PoseMath.toCFrame("Root", root).Rotation
	local hipPos = Vector3.new(if side == "Left" then -HIP_HALF else HIP_HALF, 0, 0)
	local leg =
		PoseMath.legVector(side, rot, pose[side .. "Hip"] or {}, pose[side .. "Knee"] or {}, THIGH, SHIN)
	return body + (root.offset or Vector3.zero) + rot * hipPos + leg
end

local worstAll = 0
for _, holdName in { "Stance", "Ready", "BlockReady", "SetReady" } do
	local hold = PoseMath.expand(Config.Anim.Poses[holdName])
	local width = PoseMath.footSpacing(hold, HIP_HALF, THIGH, SHIN)
	local reach: PoseMath.ShuffleReach? = if NO_REACH
		then nil
		else { hold = hold, thigh = THIGH, shin = SHIN, weight = 1 }
	for _, d in DIRS do
		local fwd, right = d[2], d[3]
		local feet: PoseMath.ShuffleFeet? = nil
		local phase = 0
		local body = Vector3.zero
		local planted: { [string]: Vector3? } = {}
		local worst, minSpace = 0, math.huge
		local yLo, yHi = math.huge, -math.huge
		local hipLo, hipHi, rollLo, rollHi, kneeLo = math.huge, -math.huge, math.huge, -math.huge, math.huge
		local jump, last = 0, {} :: { [string]: Vector3 } -- A-139: the largest drawn-ankle move in one frame (pop check)
		local strikes, early, liftLo = 0, 0, 1 -- A-139: strikes in 2 s (cadence), early lifts, earliest lift / stance share
		for frame = 1, 60 * 3 do
			local step = SPEED * DT
			phase = PoseMath.shufflePhase(phase, SPEED, DT, params.CycleLength)
			-- ground frame X fwd / Y right -> world (-Z forward, +X right), facing -Z
			body += Vector3.new(right * step, 0, -fwd * step)
			feet = PoseMath.shuffleFeetStep(
				feet,
				phase,
				fwd,
				right,
				fwd * step,
				right * step,
				0,
				width,
				params,
				reach
			)
			local delta = PoseMath.shuffle(hold, feet :: any, phase, right, 1, THIGH, SHIN, params)
			local pose = PoseMath.addRaw(hold, delta)
			local a = { Left = ankleWorld(body, pose, "Left"), Right = ankleWorld(body, pose, "Right") }
			if frame > 60 then -- skip the first second (start-up)
				minSpace = math.min(minSpace, PoseMath.footSpacing(pose, HIP_HALF, THIGH, SHIN))
				for _, side in { "Left", "Right" } do
					local f = (feet :: any)[side]
					if last[side] then
						jump = math.max(jump, (a[side] - last[side]).Magnitude)
					end
					last[side] = a[side]
					local hp = pose[side .. "Hip"]
					hipLo, hipHi = math.min(hipLo, hp.pitch), math.max(hipHi, hp.pitch)
					rollLo, rollHi = math.min(rollLo, hp.roll), math.max(rollHi, hp.roll)
					kneeLo = math.min(kneeLo, pose[side .. "Knee"].pitch)
					if f.stance then
						local p = planted[side]
						if not p then
							planted[side] = a[side]
							strikes += 1
						else
							local slide = Vector3.new(a[side].X - p.X, 0, a[side].Z - p.Z).Magnitude
							worst = math.max(worst, slide)
						end
						local dy = a[side].Y - ankleWorld(body, hold, side).Y
						yLo, yHi = math.min(yLo, dy), math.max(yHi, dy)
					else
						if f.lift and planted[side] then
							early += 1
							liftLo = math.min(liftLo, f.lift / PoseMath.shuffleStance(right, params))
						end
						planted[side] = nil
					end
				end
			end
		end
		worstAll = math.max(worstAll, worst)
		print(
			string.format(
				"%-10s %-8s slide %.3f  strikes %d early %d (>= %.2f) jump %.3f  foot dY %+.3f..%+.3f  spacing min %.2f (0.8w %.2f)  hip %.0f..%.0f roll %.0f..%.0f knee>=%.0f",
				holdName,
				d[1],
				worst,
				strikes,
				early,
				liftLo,
				jump,
				yLo,
				yHi,
				minSpace,
				0.8 * width,
				hipLo,
				hipHi,
				rollLo,
				rollHi,
				kneeLo
			)
		)
	end
end
print(
	string.format(
		"worst slide %.3f (stance %.2f side %.2f)",
		worstAll,
		params.StanceFraction,
		params.SideStanceFraction
	)
)
