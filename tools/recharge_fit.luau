--!strict
-- T-055 offline fit for Config.Anim.Poses.Recharge (lune run tools/recharge_fit). Forward kinematics of the default R15
-- rig (attachment positions dumped from a Play session: every attachment is identity-oriented, so
-- child = parent * CFrame.new(a0) * Transform * CFrame.new(-a1)), the same PoseMath.toCFrame / footPlant / clampPose the
-- game uses, then PoseMetrics.measure + handOnThigh + rechargeFails. Grid-searches the arms for the base pose and the
-- breath compensation, and prints the checks at 12 points of one breath. Not part of the game build (~1 min).
-- T-055 result: Root -20, Waist -30, Neck -10, Hips 50 / roll 15, Knees -25, Shoulders 25 / roll -30, Elbows 25, comp 1 / -13.5.
-- Config nudges the arms to Shoulders 26 / roll -31, Elbows 24 (elbow 1 inside the 155 limit; palms 0.03 into the thigh, not
-- 0.046 - measured live: every frame of two breaths passes, palms 0.11-0.27 above the knee).

local roblox = require("@lune/roblox") :: any
local globals = getfenv()
for _, name in { "Vector3", "CFrame" } do
	globals[name] = roblox[name]
end
local Vector3 = roblox.Vector3
local CFrame = roblox.CFrame

local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")

local V = Vector3.new
-- joint = { parent part, child part, a0 (parent attachment), a1 (child attachment) }
local JOINTS = {
	{ "Root", "HumanoidRootPart", "LowerTorso", V(0, -1.05, 0), V(0, -0.21, 0) },
	{ "Waist", "LowerTorso", "UpperTorso", V(0, 0.21, 0), V(0, -0.84, 0) },
	{ "Neck", "UpperTorso", "Head", V(0, 0.84, 0), V(0, -0.5567, 0) },
	{ "RightShoulder", "UpperTorso", "RightUpperArm", V(1, 0.5912, 0), V(-0.5, 0.414, 0) },
	{ "LeftShoulder", "UpperTorso", "LeftUpperArm", V(-1, 0.5912, 0), V(0.5, 0.414, 0) },
	{ "RightElbow", "RightUpperArm", "RightLowerArm", V(0, -0.3509, 0), V(0, 0.2715, 0) },
	{ "LeftElbow", "LeftUpperArm", "LeftLowerArm", V(0, -0.3508, 0), V(0, 0.2716, 0) },
	{ "RightWrist", "RightLowerArm", "RightHand", V(0, -0.526, 0), V(0, 0.1313, 0) },
	{ "LeftWrist", "LeftLowerArm", "LeftHand", V(0, -0.526, 0), V(0, 0.1313, 0) },
	{ "RightHip", "LowerTorso", "RightUpperLeg", V(0.5, -0.21, 0), V(0, 0.4418, 0) },
	{ "LeftHip", "LowerTorso", "LeftUpperLeg", V(-0.5, -0.21, 0), V(0, 0.4418, 0) },
	{ "RightKnee", "RightUpperLeg", "RightLowerLeg", V(0, -0.421, 0), V(0, 0.3981, 0) },
	{ "LeftKnee", "LeftUpperLeg", "LeftLowerLeg", V(0, -0.4212, 0), V(0, 0.398, 0) },
	{ "RightAnkle", "RightLowerLeg", "RightFoot", V(0, -0.5745, 0), V(0, 0.107, 0) },
	{ "LeftAnkle", "LeftLowerLeg", "LeftFoot", V(0, -0.5745, 0), V(0, 0.107, 0) },
}
local SIZES = {
	HumanoidRootPart = V(2, 2.1, 1),
	LowerTorso = V(2, 0.4201, 1),
	UpperTorso = V(2, 1.68, 1),
	Head = V(1.1364, 1.1428, 1.138),
	RightUpperArm = V(1, 1.2271, 1),
	LeftUpperArm = V(1, 1.2271, 1),
	RightLowerArm = V(1, 1.1045, 1),
	LeftLowerArm = V(1, 1.1045, 1),
	RightHand = V(1, 0.3151, 1),
	LeftHand = V(1, 0.3151, 1),
	RightUpperLeg = V(1, 1.2774, 1),
	LeftUpperLeg = V(1, 1.2774, 1),
	RightLowerLeg = V(1, 1.2528, 1),
	LeftLowerLeg = V(1, 1.2528, 1),
	RightFoot = V(1, 0.315, 1),
	LeftFoot = V(1, 0.315, 1),
}
local HIP_HEIGHT = 2.1

local function fk(pose: PoseMath.Pose): (PoseMetrics.Rig, { [string]: Vector3 })
	pose = PoseMath.clampPose(PoseMath.footPlant(pose))
	local cfs: { [string]: CFrame } = { HumanoidRootPart = CFrame.new(0, HIP_HEIGHT + 1.05, 0) }
	local joints: { [string]: Vector3 } = {}
	for _, j in JOINTS do
		local name, p0, p1, a0, a1 = j[1], j[2], j[3], j[4], j[5]
		local parent = cfs[p0]
		local t = PoseMath.toCFrame(name, pose[name] or {})
		cfs[p1] = parent * CFrame.new(a0) * t * CFrame.new(-a1)
		joints[name] = parent * a0
	end
	local rig: PoseMetrics.Rig = {}
	for name, cf in cfs do
		rig[name] = { cf = cf, size = SIZES[name] }
	end
	return rig, { RightKnee = joints.RightKnee, LeftKnee = joints.LeftKnee }
end

local function evaluate(pose: PoseMath.Pose)
	local rig, joints = fk(pose)
	local m = PoseMetrics.measure(rig)
	local hands = {
		Left = PoseMetrics.handOnThigh(rig, "Left", joints),
		Right = PoseMetrics.handOnThigh(rig, "Right", joints),
	}
	local lowest = math.huge
	for _, n in { "LeftFoot", "RightFoot" } do
		local p = rig[n]
		lowest = math.min(lowest, p.cf.Position.Y - p.size.Y / 2)
	end
	-- sideways offset of each hand from its thigh's centre line (thigh X), for the score only
	local lateral = 0
	for _, side in { "Left", "Right" } do
		lateral += math.abs(rig[side .. "UpperLeg"].cf:PointToObjectSpace(rig[side .. "Hand"].cf.Position).X)
	end
	return m, hands, PoseMetrics.rechargeFails(m, hands), lowest, lateral
end

-- Body: Root pitch rp, Waist = -TRUNK - rp (trunk TRUNK forward), Neck NECK, Hips pitch hp / roll hr, Knees kn, Ankles
-- from footPlant, Root Y offset solved so the lowest foot touches the floor. Arms: Shoulders pitch sp / roll sr, Elbows el.
local TRUNK, NECK = 50, -10
local function build(b: { number }): PoseMath.Pose
	local rp, hp, hr, kn, sp, sr, el = b[1], b[2], b[3], b[4], b[5], b[6], b[7]
	local def: any = {
		Root = { pitch = rp },
		Waist = { pitch = -TRUNK - rp },
		Neck = { pitch = NECK },
		Hips = { pitch = hp, roll = hr },
		Knees = { pitch = kn },
		Shoulders = { pitch = sp, roll = sr },
		Elbows = { pitch = el },
	}
	local pose = PoseMath.expand(def)
	local _, _, _, lowest = evaluate(pose)
	pose.Root = { pitch = rp, offset = V(0, -lowest, 0) }
	return pose
end

-- Score: hands centred on the check windows (above 0.3, gap 0.02) and across the thigh (lateral: at -34 shoulder roll the
-- blocky forearms cross in front of the hips), a penalty per failed check, small ones for shoulder roll / hip roll.
local function score(hands, fails, b: { number }, lateral: number): number
	local s = #fails * 10 + 2 * lateral + math.abs(b[6]) * 0.01 + math.abs(b[3]) * 0.005
	for _, side in { "Left", "Right" } do
		local h = hands[side]
		if not h then
			return math.huge
		end
		s += math.abs(h.above - 0.3) + 2 * math.abs(h.gap - 0.02)
	end
	return s
end

local best, bestB = math.huge, {}
-- (a full sweep Root -10..-20 / Hips 50..85 / roll 0..15 / Knees -25..-35 picked Root -20, Hips 50, Knees -25; this is
-- the narrowed grid around it, with the stance widened so the arms needn't cross)
for _, rp in { -15, -20 } do
	for hp = 50, 65, 5 do
		for hr = 0, 20, 5 do
			for _, kn in { -25, -30 } do
				-- arms on a coarse grid first (feet solve only for the winner of each body)
				for sp = 0, 80, 4 do
					for sr = -30, 10, 4 do
						for el = 5, 25, 5 do
							local b = { rp, hp, hr, kn, sp, sr, el }
							local def: any = {
								Root = { pitch = rp },
								Waist = { pitch = -TRUNK - rp },
								Neck = { pitch = NECK },
								Hips = { pitch = hp, roll = hr },
								Knees = { pitch = kn },
								Shoulders = { pitch = sp, roll = sr },
								Elbows = { pitch = el },
							}
							local _, hands, fails, _, lateral = evaluate(PoseMath.expand(def))
							local sc = score(hands, fails, b, lateral)
							if sc < best then
								best, bestB = sc, b
							end
						end
					end
				end
			end
		end
	end
end
-- refine the arms around the winner (with the floor solve; it moves the whole body, not the hands vs the thighs)
local b0 = table.clone(bestB)
for sp = b0[5] - 4, b0[5] + 4, 1 do
	for sr = b0[6] - 4, b0[6] + 4, 1 do
		for el = math.max(b0[7] - 5, 5), math.min(b0[7] + 5, 25), 1 do
			local b = { b0[1], b0[2], b0[3], b0[4], sp, sr, el }
			local _, hands, fails, _, lateral = evaluate(build(b))
			local sc = score(hands, fails, b, lateral)
			if sc < best then
				best, bestB = sc, b
			end
		end
	end
end
local a = bestB
print(
	string.format(
		"best: Root %d Waist %d Neck %d Hips %d roll %d Knees %d | Shoulders %d roll %d Elbows %d (score %.3f)",
		a[1],
		-TRUNK - a[1],
		NECK,
		a[2],
		a[3],
		a[4],
		a[5],
		a[6],
		a[7],
		best
	)
)
local basePose = build(a)
print(string.format("Root offset Y %.3f", ((basePose.Root :: any).offset :: Vector3).Y))

local function report(label: string, pose: PoseMath.Pose)
	local m, hands, fails, lowest = evaluate(pose)
	local l, r = hands.Left :: any, hands.Right :: any
	print(
		string.format(
			"%-8s trunk %.1f face %.1f elbow %.1f/%.1f knee %.1f/%.1f | L above %.3f gap %.3f front %s | R above %.3f gap %.3f front %s | feet %.3f | %s",
			label,
			m.trunk :: number,
			-(m.headPitch :: number),
			m.Left.elbow :: number,
			m.Right.elbow :: number,
			m.Left.knee :: number,
			m.Right.knee :: number,
			l.above,
			l.gap,
			tostring(l.front),
			r.above,
			r.gap,
			tostring(r.front),
			lowest,
			if #fails == 0 then "PASS" else "FAIL " .. table.concat(fails, ",")
		)
	)
	return fails
end
report("base", basePose)

-- Breath compensation: keep each hand where it is at b = 0 (relative to its thigh) at the inhale peak.
local params =
	{ WaistLift = 4.5, NeckLift = 2, Shrug = 0.08, RootBob = 0.03, ShoulderComp = 0, ElbowComp = 0 }
local _, h0 = evaluate(basePose)
local bestC, bestComp = math.huge, { 0, 0 }
for sc = -15, 15, 0.5 do
	for ec = -15, 15, 0.5 do
		params.ShoulderComp, params.ElbowComp = sc, ec
		local _, h1 = evaluate(PoseMath.breathPose(basePose, 1, params))
		local s = 0
		for _, side in { "Left", "Right" } do
			s += math.abs(h1[side].above - h0[side].above) + 2 * math.abs(h1[side].gap - h0[side].gap)
		end
		if s < bestC then
			bestC, bestComp = s, { sc, ec }
		end
	end
end
params.ShoulderComp, params.ElbowComp = bestComp[1], bestComp[2]
print(string.format("breath comp: shoulder %.1f elbow %.1f (drift %.4f)", bestComp[1], bestComp[2], bestC))
local all = true
for i = 0, 11 do
	local b = PoseMath.breathCurve(i / 12 / 0.7, 0.7, 0.4)
	local fails = report(string.format("b=%.2f", b), PoseMath.breathPose(basePose, b, params))
	all = all and #fails == 0
end
print(if all then "ALL 12 BREATH POINTS PASS" else "SOME BREATH POINTS FAIL")
