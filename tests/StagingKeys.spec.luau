--!strict
-- T-183 part C: staging, the pose keys read from our camera and from across the net (MOTION_STAGING_CAMERA §6-§7).
-- FK on the T062 rig (tests/RigFK, root at the origin facing -Z, so our camera looks down -Z from behind and the far
-- opponent looks back up +Z); client pose only (no hitbox, ball or timing changes). Rows:
--   1. SpikeCocked (charge 1, the cocking exception): the left foot hangs >= 1.0 below the pelvis (the legs show below
--      the trunk) while keeping the human's SPIKED-style tuck (T-076: both heels >= 0.6 behind the hips, above the
--      knees, PoseMetrics.spikeFails "cocked"). Knee -80 / -65 / -55: foot 0.81 / 1.02 / 1.13 below the pelvis, left
--      heel 0.638 / 0.610 / < 0.6 behind the hip: -65 is the deepest that keeps the tuck (Q-174). The research's
--      off-arm roll 20 -> 35 is not landed: no roll / pitch both clears the head from behind (forearm centre > 0.57 to
--      the side) and keeps T-076's "off arm straight up" (<= 6 deg, SpikeTwist); roll 35 is 18.6 deg (Q-174);
--   2. BackSetExtend: the head centre sits >= 0.2 behind the upper arms' mid (the head tips behind the shoulder line);
--   3. ReceiveEnd: the pelvis is >= 0.1 above ReceiveContact's and not behind it (>= -0.02; was 0.05 above and 0.06
--      behind): the up-and-forward push, as far forward as Balance allows (see the Config comment);
--   4. DiveContact: the kick foot (right) is >= 1.6 above the pelvis and >= 1.5 above the head-pelvis body line, with
--      nothing clamped (with or without A-068's kick-hip exception: -25 is inside §8's plain -30);
--   every row also runs T-214's guards (PoseGuard.check) on its key;
--   6. mutation rows: the pre-T-183 values fail rows 1-4.
-- Not here: T-183's Block roll 18 (superseded by T-210's roll -10), the remote spike's wind-up start (BodyAnimator
-- wiring, part A) and the six-view captures (part A, Studio).
-- Mutations (hand-run 2026-12-06, each seen failing, then reverted):
--   (m1) row 1's foot bar 1.0 -> 0.8: the old knee -80 passes (mutation row 6 fails).
--   (m2) row 3 compares against ReceiveEnd itself: row 3 fails.

local Config = require("../src/shared/Config") :: any
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local RigFK = require("./RigFK")
local expect = require("./expect")

local POSES = Config.Anim.Poses
local SPIKE = Config.Anim.OneShots.Spike
local FWD = Vector3.new(0, 0, -1)
local f2 = function(x: number): string
	return string.format("%.3f", x)
end

local function with(base: any, over: { [string]: any }): any
	local t = table.clone(base)
	for k, v in over do
		t[k] = v
	end
	return t
end

local function pos(rig: any, part: string): Vector3
	return rig[part].cf.Position
end

-- Row 1
local function cockFails(raw: any): { string }
	local pose =
		PoseMath.spikeChargePose(PoseMath.expand(POSES.Airborne), PoseMath.expand(raw), 1, SPIKE.Slerp)
	local rig, joints = RigFK.fk(pose, true)
	local out = {}
	local drop = pos(rig, "LowerTorso").Y - pos(rig, "LeftFoot").Y
	if drop < 1.0 then
		table.insert(out, `left foot {f2(drop)} below the pelvis (< 1.0: folded into the trunk)`)
	end
	local tw = PoseMetrics.spikeTwist(rig, joints, FWD) :: PoseMetrics.SpikeTwist
	for _, name in PoseMetrics.spikeFails(tw, "cocked", PoseMetrics.measure(rig).stanceWidth) do
		if name ~= "pelvisYaw" then -- T-078's deliberate -38 (SpikeTwist.spec)
			table.insert(out, "tuck: " .. name)
		end
	end
	for _, g in PoseGuard.check(rig) do
		table.insert(out, "guard: " .. g)
	end
	return out
end

-- Row 2
local function backSetFails(raw: any): { string }
	local rig = RigFK.fk(PoseMath.expand(raw))
	local out = {}
	local arms = (pos(rig, "LeftUpperArm") + pos(rig, "RightUpperArm")) / 2
	local behind = pos(rig, "Head").Z - arms.Z
	if behind < 0.2 then
		table.insert(out, `head {f2(behind)} behind the shoulder line (< 0.2)`)
	end
	for _, g in PoseGuard.check(rig) do
		table.insert(out, "guard: " .. g)
	end
	return out
end

-- Row 3
local function receiveEndFails(raw: any, contact: any): { string }
	local rig = RigFK.fk(PoseMath.expand(raw))
	local c = pos(RigFK.fk(PoseMath.expand(contact)), "LowerTorso")
	local p = pos(rig, "LowerTorso")
	local out = {}
	if p.Y - c.Y < 0.1 then
		table.insert(out, `pelvis {f2(p.Y - c.Y)} above ReceiveContact's (< 0.1)`)
	end
	if c.Z - p.Z < -0.02 then
		table.insert(out, `pelvis {f2(c.Z - p.Z)} ahead of ReceiveContact's (< -0.02: behind it)`)
	end
	for _, g in PoseGuard.check(rig) do
		table.insert(out, "guard: " .. g)
	end
	return out
end

-- Row 4
local function diveFails(raw: any, kickHip: string?): { string }
	local pose = PoseMath.expand(raw)
	local out = {}
	local _, clamped = PoseMath.clampPose(pose, false, kickHip)
	for _, c in clamped do
		table.insert(out, "clamped: " .. c)
	end
	local rig = RigFK.fk(pose, false, nil, kickHip)
	local pelvis, head, foot = pos(rig, "LowerTorso"), pos(rig, "Head"), pos(rig, "RightFoot")
	if foot.Y - pelvis.Y < 1.6 then
		table.insert(out, `kick foot {f2(foot.Y - pelvis.Y)} above the pelvis (< 1.6)`)
	end
	-- the body line from the head through the pelvis, read at the foot's depth
	local slope = (pelvis.Y - head.Y) / (pelvis.Z - head.Z)
	local lineY = pelvis.Y + slope * (foot.Z - pelvis.Z)
	if foot.Y - lineY < 1.5 then
		table.insert(out, `kick foot {f2(foot.Y - lineY)} above the body line (< 1.5)`)
	end
	for _, g in PoseGuard.check(rig) do
		table.insert(out, "guard: " .. g)
	end
	return out
end

local function none(list: { string }, what: string)
	expect.equal(#list, 0, `{what}: {table.concat(list, "; ")}`)
end

local function some(list: { string }, what: string)
	expect.truthy(#list > 0, `{what} should fail`)
end

return function(test)
	test("row 1: SpikeCocked's legs show below the trunk, the tuck kept", function()
		none(cockFails(POSES.SpikeCocked), "SpikeCocked")
	end)

	test("row 2: BackSetExtend tips the head behind the shoulder line", function()
		none(backSetFails(POSES.BackSetExtend), "BackSetExtend")
	end)

	test("row 3: ReceiveEnd pushes up and forward from ReceiveContact", function()
		none(receiveEndFails(POSES.ReceiveEnd, POSES.ReceiveContact), "ReceiveEnd")
	end)

	test("row 4: DiveContact's kick rises above the body line, nothing clamped", function()
		none(diveFails(POSES.DiveContact, "RightHip"), "DiveContact")
		-- -25 is inside §8's plain hip range (-30) too, so it holds even outside A-068's window
		none(diveFails(POSES.DiveContact, nil), "DiveContact without the kick exception")
		local PH = Config.Anim.DivePhases
		expect.equal(
			PoseMath.diveKickHip(PH.Contact, 1.2, PH, false),
			"RightHip",
			"the kick hip at DiveContact"
		)
	end)

	test("row 6: the pre-T-183 values fail rows 1-4", function()
		local cock = POSES.SpikeCocked
		some(cockFails(with(cock, { LeftKnee = { pitch = -80 } })), "SpikeCocked LeftKnee -80")
		-- and the research's full -55 breaks the human's tuck (T-076 heel behind the hip): Q-174
		some(cockFails(with(cock, { LeftKnee = { pitch = -55 } })), "SpikeCocked LeftKnee -55")
		some(
			backSetFails(with(POSES.BackSetExtend, { Waist = { pitch = 10 }, Neck = { pitch = 25 } })),
			"BackSetExtend Waist 10 / Neck 25"
		)
		local re = POSES.ReceiveEnd
		some(
			receiveEndFails(
				with(re, { Root = with(re.Root, { offset = Vector3.new(0, -0.08, -0.15) }) }),
				POSES.ReceiveContact
			),
			"ReceiveEnd offset (0, -0.08, -0.15)"
		)
		some(
			diveFails(with(POSES.DiveContact, { RightHip = { pitch = -14.5 } }), "RightHip"),
			"DiveContact -14.5"
		)
	end)
end
