--!strict
-- T-210 part C: the set makes a window and the block closes the hole and goes over (technique-audit/set_block.md §2-§8).
-- FK on the T062 rig (tests/RigFK, root at the origin facing -Z) of the Config keys; client pose only (no hitbox, ball
-- or timing changes). Rows:
--   1. the set window: SetReady / SetReadyAir / SetExtend / SetFollow / BackSetExtend hand centres 2.0-2.6 apart (a
--      ball's width, not the old 3.8-4.3 "goalpost"), above the head centre, in front of it (behind it on the back set),
--      elbows and forearm line per key;
--   2. SetReadyAir is not a seated crouch: no Root pitch / offset, thighs straight down, heels behind the hips, feet >= 1.4
--      apart (T-056);
--   3. the block: Block's clear gap between the hands is under the ball (1.875) with daylight left, the forearms lean
--      forward ("over, not up"), the hands ahead of the root; BlockReady's hands a ball's width apart at face height,
--      forearms up;
--   4. every key passes T-214's guards (PoseGuard.check: hinge sign, limbs through the body, arm backwards);
--   5. mutation rows: the pre-T-210 values fail rows 1-3 (Block roll 8, SetReady S(170, 35, 20) E110, SetExtend
--      S(180, 20, 20), BlockReady S(75, 10, 0), the seated air set).
-- Also re-run for this task (unchanged rows): ArmReach (the Set / Block modes still reach), Balance (SetReady / BlockReady
-- margins and COM bars), HitboxBody (Block's hands inside the block box: Q-157), PoseMath's A-139 shuffle rows.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-06):
--   (m1) Block roll -10 -> 8: row 3 (clear gap 2.37).  (m2) SetReady Shoulders back to S(170, 35, 20) E110: row 1.
--   (m3) SetReadyAir Hips pitch 35: row 2.  (m4) BackSetExtend yaw -30 -> 20: row 1 (hands in front of the head).
--   (m5) BlockReady roll -5 -> 10: row 3.  (m6) Block pitch 159 -> 170: row 3 (forearm line under 25 deg).

local Config = require("../src/shared/Config") :: any
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local RigFK = require("./RigFK")
local expect = require("./expect")

type Pose = PoseMath.Pose

local POSES = Config.Anim.Poses
local BALL = 1.875 -- the ball's diameter (set_block.md §1)
local HEAD_HALF = 0.6 -- the T062 head is a 1.2 cube
local HAND_W = RigFK.size("RightHand").X

export type Measure = {
	spacing: number, -- hand centre to hand centre
	clear: number, -- the gap between the hands' inner faces
	up: number, -- hands' mid above the head centre
	ahead: number, -- hands' mid ahead of the head centre (+ = in front)
	aheadRoot: number, -- hands' mid ahead of the root
	fore: number, -- the forearms' line from vertical, degrees (+ = forward)
	elbow: number, -- included elbow angle, degrees (180 = straight)
	guards: { string },
	rig: any,
	joints: { [string]: Vector3 },
}

local function measure(raw: any): Measure
	local p = PoseMath.expand(raw)
	local rig, joints = RigFK.fk(p)
	local head = rig.Head.cf.Position
	local lh, rh = rig.LeftHand.cf.Position, rig.RightHand.cf.Position
	local mid = (lh + rh) / 2
	local fore = 0
	for _, side in { "Left", "Right" } do
		local d = -(rig[side .. "LowerArm"].cf.UpVector :: Vector3)
		fore += math.deg(math.atan2(-d.Z, d.Y)) / 2
	end
	local spacing = (lh - rh).Magnitude
	return {
		spacing = spacing,
		clear = spacing - HAND_W,
		up = mid.Y - head.Y,
		ahead = head.Z - mid.Z,
		aheadRoot = -mid.Z,
		fore = fore,
		elbow = 180 - math.max(p.LeftElbow.pitch or 0, p.RightElbow.pitch or 0),
		guards = PoseGuard.check(rig),
		rig = rig,
		joints = joints,
	}
end

local function with(base: any, over: { [string]: any }): any
	local t = table.clone(base)
	for k, v in over do
		t[k] = v
	end
	return t
end

-- Row 1's bars per set key: { aheadMin, aheadMax, foreMin, foreMax, elbowMin, elbowMax }.
local SET_BARS: { [string]: { number } } = {
	SetReady = { 0.6, 1.2, 10, 45, 115, 135 }, -- in front of the face (its plane is 0.6 ahead), elbows ~125
	SetReadyAir = { 0.5, 1.2, 10, 45, 115, 135 },
	SetExtend = { 0.3, 1.0, 15, 45, 150, 180 }, -- the release goes forward, elbows nearly straight
	SetFollow = { 0.4, 1.2, 25, 50, 170, 180 }, -- toward the target
	BackSetExtend = { -1.0, -0.2, -40, -15, 145, 165 }, -- over the back of the head, the arm line behind vertical
}

local function setFails(name: string, raw: any): { string }
	local m = measure(raw)
	local b = SET_BARS[name]
	local out = {}
	local function bar(ok: boolean, msg: string)
		if not ok then
			table.insert(out, `{name}: {msg}`)
		end
	end
	bar(m.spacing >= 2.0 and m.spacing <= 2.6, `hands {string.format("%.2f", m.spacing)} apart (2.0-2.6)`)
	bar(m.clear < BALL, `clear gap {string.format("%.2f", m.clear)} >= the ball`)
	bar(m.up >= 0.4, `hands {string.format("%.2f", m.up)} above the head centre (>= 0.4)`)
	bar(m.up <= HEAD_HALF + 0.4, `hands {string.format("%.2f", m.up)} above the head centre (<= 1.0)`)
	bar(
		m.ahead >= b[1] and m.ahead <= b[2],
		`hands {string.format("%.2f", m.ahead)} ahead of the head ({b[1]}-{b[2]})`
	)
	bar(m.fore >= b[3] and m.fore <= b[4], `forearms {string.format("%.1f", m.fore)} deg ({b[3]}-{b[4]})`)
	bar(m.elbow >= b[5] and m.elbow <= b[6], `elbows {m.elbow} deg ({b[5]}-{b[6]})`)
	return out
end

local function airFails(raw: any): { string }
	local m = measure(raw)
	local p = PoseMath.expand(raw)
	local out = {}
	local root = p.Root or {}
	if (root.pitch or 0) ~= 0 or (root.offset or Vector3.zero).Magnitude > 0 then
		table.insert(out, "Root pitch / offset (a crouch in the air)")
	end
	for _, side in { "Left", "Right" } do
		local hip = m.joints[side .. "Hip"]
		local knee = m.joints[side .. "Knee"]
		local foot = m.rig[side .. "Foot"].cf.Position
		if hip.Z - knee.Z > 0.15 then
			table.insert(out, `{side} knee {string.format("%.2f", hip.Z - knee.Z)} ahead of the hip (seated)`)
		end
		if foot.Z - hip.Z < 0.4 then
			table.insert(out, `{side} heel {string.format("%.2f", foot.Z - hip.Z)} behind the hip (< 0.4)`)
		end
	end
	local feet = (m.rig.LeftFoot.cf.Position - m.rig.RightFoot.cf.Position).Magnitude
	if feet < 1.4 then
		table.insert(out, `feet {string.format("%.2f", feet)} apart (< 1.4)`)
	end
	return out
end

local function blockFails(raw: any): { string }
	local m = measure(raw)
	local out = {}
	if m.clear >= BALL - 0.3 then
		table.insert(out, `Block clear gap {string.format("%.2f", m.clear)} (a ball fits: < {BALL - 0.3})`)
	end
	if m.clear < 1.0 then
		table.insert(out, `Block clear gap {string.format("%.2f", m.clear)} (no daylight: >= 1.0)`)
	end
	if m.fore < 25 then
		table.insert(out, `Block forearms {string.format("%.1f", m.fore)} deg forward (< 25: up, not over)`)
	end
	if m.aheadRoot < 1.0 then
		table.insert(out, `Block hands {string.format("%.2f", m.aheadRoot)} ahead of the root (< 1.0)`)
	end
	if m.up < 0.4 then
		table.insert(out, `Block hands {string.format("%.2f", m.up)} above the head centre (< 0.4)`)
	end
	return out
end

local function readyFails(raw: any): { string }
	local m = measure(raw)
	local out = {}
	if m.spacing < 1.9 or m.spacing > 2.5 then
		table.insert(out, `BlockReady hands {string.format("%.2f", m.spacing)} apart (1.9-2.5)`)
	end
	if m.up < -0.2 or m.up > 0.5 then
		table.insert(
			out,
			`BlockReady hands {string.format("%.2f", m.up)} vs the head centre (face height -0.2-0.5)`
		)
	end
	if m.ahead < 0.6 then
		table.insert(out, `BlockReady hands {string.format("%.2f", m.ahead)} ahead of the head (< 0.6)`)
	end
	if math.abs(m.fore) > 10 then
		table.insert(out, `BlockReady forearms {string.format("%.1f", m.fore)} deg from vertical (> 10)`)
	end
	return out
end

return function(test)
	test(
		"T-210 set window: hands a ball's width apart, above and in front of the head, elbows and arm line per key",
		function()
			local fails = {}
			for name in SET_BARS do
				for _, f in setFails(name, POSES[name]) do
					table.insert(fails, f)
				end
			end
			expect.equal(#fails, 0, table.concat(fails, "; "))
			-- the air set carries the ground set's arms
			for _, j in { "Shoulders", "Elbows", "Wrists" } do
				for _, axis in { "pitch", "roll", "yaw" } do
					expect.equal(
						POSES.SetReadyAir[j][axis],
						POSES.SetReady[j][axis],
						`SetReadyAir {j}.{axis}`
					)
				end
			end
		end
	)

	test(
		"T-210 SetReadyAir: body straight, legs hang bent back, feet apart (not the seated crouch)",
		function()
			local fails = airFails(POSES.SetReadyAir)
			expect.equal(#fails, 0, table.concat(fails, "; "))
		end
	)

	test("T-210 block: no hole for the ball, over not up; BlockReady hands up at face height", function()
		local fails = blockFails(POSES.Block)
		for _, f in readyFails(POSES.BlockReady) do
			table.insert(fails, f)
		end
		expect.equal(#fails, 0, table.concat(fails, "; "))
	end)

	test("T-210 guards: every set / block key passes T-214's PoseGuard", function()
		for _, name in
			{ "SetReady", "SetReadyAir", "SetExtend", "SetFollow", "BackSetExtend", "BlockReady", "Block" }
		do
			local g = measure(POSES[name]).guards
			expect.equal(#g, 0, `{name}: {table.concat(g, ", ")}`)
		end
	end)

	test("T-210 mutation rows: the pre-T-210 values fail the window / block rows", function()
		local S = function(pitch: number, roll: number, yaw: number)
			return { pitch = pitch, roll = roll, yaw = yaw }
		end
		local oldBlock = with(POSES.Block, { Shoulders = S(159, 8, -10) })
		expect.truthy(#blockFails(oldBlock) > 0, "Block roll 8 should leave a hole")
		local oldPillar = with(POSES.Block, { Root = { pitch = -3 }, Shoulders = S(163, 8, -10) })
		expect.truthy(#blockFails(oldPillar) > 0, "the pre-T-210 Block should fail")
		local oldReady = with(
			POSES.SetReady,
			{ Shoulders = S(170, 35, 20), Elbows = { pitch = 110 }, Wrists = { pitch = -30 } }
		)
		expect.truthy(#setFails("SetReady", oldReady) > 0, "the goalpost SetReady should fail")
		local oldExtend = with(POSES.SetExtend, { Shoulders = S(180, 20, 20), Elbows = { pitch = 15 } })
		expect.truthy(#setFails("SetExtend", oldExtend) > 0, "the old SetExtend should fail")
		local oldFollow = with(POSES.SetFollow, { Shoulders = S(170, 25, 20) })
		expect.truthy(#setFails("SetFollow", oldFollow) > 0, "the old SetFollow should fail")
		local oldBack = with(POSES.BackSetExtend, { Shoulders = S(165, 17.5, 20), Elbows = { pitch = 30 } })
		expect.truthy(#setFails("BackSetExtend", oldBack) > 0, "the old BackSetExtend should fail")
		local oldBlockReady = with(POSES.BlockReady, { Shoulders = S(75, 10, 0) })
		expect.truthy(#readyFails(oldBlockReady) > 0, "the old BlockReady should fail")
		-- the seated air set = the grounded SetReady's legs and Root
		local seated = with(POSES.SetReadyAir, {
			Root = POSES.SetReady.Root,
			LeftHip = POSES.SetReady.LeftHip,
			RightHip = POSES.SetReady.RightHip,
			LeftKnee = POSES.SetReady.LeftKnee,
			RightKnee = POSES.SetReady.RightKnee,
			Ankles = POSES.SetReady.Ankles,
		})
		seated.Hips = nil
		seated.Knees = nil
		expect.truthy(#airFails(seated) > 0, "the grounded legs in the air should fail")
	end)
end
