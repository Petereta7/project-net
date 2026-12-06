--!strict
-- T-214 pose report (lune run tools/pose_report [fps] [--all-style]): every pose, one-shot frame, dive frame and §9 flight
-- frame the game draws (tests/PoseGuardFrames), forward kinematics on the T062 rig (tests/RigFK), then
--   * GUARD lines: PoseGuard.check per frame (hinge sign / twist, a limb through the torso or head, arm backwards) and a
--     step between consecutive frames over PoseGuard.STEP_MAX that the same timeline clamped to the clinical table does
--     not have (a pop the style range adds); these FAIL the report (exit code 1);
--   * FAST lines (info, Q-154): authored frames already over STEP_MAX under the clinical clamp too (the SPIKED whips,
--     the serve snap, the dive), with the step;
--   * STYLE lines (info): the joint axes past the clinical §8 table (PoseMath.pastClinical): allowed since the human's
--     9:00 PM PST Dec 5 rule, listed so a pose that leans on the style range is visible. Static poses always; frames of a
--     timeline only with --all-style (the first frame past it per segment otherwise).
--   * the worst penetration depth and step per segment, so the margins under the guards are on record.
-- Not part of the game build.

local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end

local process = require("@lune/process")
local PoseGuard = require("../src/shared/PoseGuard")
local PoseGuardFrames = require("../tests/PoseGuardFrames")
local PoseMath = require("../src/shared/PoseMath")
local RigFK = require("../tests/RigFK")

local fps = 60
local allStyle = false
for _, a in process.args do
	if a == "--all-style" then
		allStyle = true
	elseif tonumber(a) then
		fps = tonumber(a) :: number
	end
end

local function styleText(list: { PoseMath.StyleEntry }): string
	local parts = {}
	for _, e in list do
		table.insert(parts, string.format("%s.%s %.1f (§8 %g..%g)", e.joint, e.axis, e.value, e.min, e.max))
	end
	return table.concat(parts, ", ")
end

local segments = PoseGuardFrames.all(fps)
-- the same timelines under the clinical clamp (every reader of PoseMath.Limits: clampPose, slerp's branch pick, lookAt)
PoseMath.Limits = PoseMath.ClinicalLimits
local ok, clinical = pcall(PoseGuardFrames.all, fps)
PoseMath.Limits = PoseMath.StyleLimits
assert(ok, clinical)

local fails, fast = 0, 0
local worstPen, worstPenWhere = 0, ""
local worstStep, worstStepWhere = 0, ""
for si, seg in segments do
	local clin = (clinical :: { PoseGuardFrames.Segment })[si]
	assert(clin.name == seg.name and #clin.frames == #seg.frames, `clinical timeline differs: {seg.name}`)
	local segPen, segPenPair = 0, ""
	local segStep, segStepAt = 0, ""
	local styleShown = false
	local prev: PoseMath.Pose? = nil
	for fi, f in seg.frames do
		local rig = RigFK.fk(f.pose, nil, nil, f.kickHip, nil, true)
		for _, line in PoseGuard.check(rig :: any) do
			fails += 1
			print(string.format("GUARD %s t=%.3f: %s", seg.name, f.t, line))
		end
		local depth, pair = PoseGuard.penetration(rig :: any)
		if depth > segPen then
			segPen, segPenPair = depth, pair
		end
		if prev then
			local s, joint = PoseGuard.maxStep(prev, f.pose)
			if s > segStep then
				segStep, segStepAt = s, string.format("%s t=%.3f", joint, f.t)
			end
			if s > PoseGuard.STEP_MAX then
				local c = PoseGuard.maxStep(clin.frames[fi - 1].pose, clin.frames[fi].pose)
				if PoseGuard.addedPop(s, c) then
					fails += 1
					print(
						string.format(
							"GUARD %s t=%.3f: %s steps %.1f° in one frame (clinical clamp %.1f°)",
							seg.name,
							f.t,
							joint,
							s,
							c
						)
					)
				else
					fast += 1
					print(
						string.format(
							"FAST  %s t=%.3f: %s %.1f° (authored, clinical %.1f°)",
							seg.name,
							f.t,
							joint,
							s,
							c
						)
					)
				end
			end
		end
		prev = f.pose
		if allStyle or not styleShown then
			local cocking = seg.name == "pose: SpikeCocked" or seg.name == "pose: SpikeCocked (mirrored)"
			local style = PoseMath.pastClinical(f.pose, cocking, f.kickHip)
			if #style > 0 then
				styleShown = true
				print(string.format("STYLE %s t=%.3f: %s", seg.name, f.t, styleText(style)))
			end
		end
	end
	print(
		string.format(
			"      %-38s frames %3d  pen %.3f %-22s step %5.1f %s",
			seg.name,
			#seg.frames,
			segPen,
			segPenPair,
			segStep,
			segStepAt
		)
	)
	if segPen > worstPen then
		worstPen, worstPenWhere = segPen, `{seg.name} {segPenPair}`
	end
	if segStep > worstStep then
		worstStep, worstStepWhere = segStep, `{seg.name} {segStepAt}`
	end
end
print(
	string.format(
		"[pose_report] %d fps: worst penetration %.3f (%s), worst step %.1f° (%s)",
		fps,
		worstPen,
		worstPenWhere,
		worstStep,
		worstStepWhere
	)
)
print(
	string.format(
		"[pose_report] %s: %d guard failure(s); %d authored frame(s) over %g° a frame (info)",
		if fails == 0 then "PASS" else "FAIL",
		fails,
		fast,
		PoseGuard.STEP_MAX
	)
)
process.exit(if fails == 0 then 0 else 1)
