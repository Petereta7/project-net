--!strict
-- T-208 part A acceptance rows (Coder A, 2026-12-06): A-206's shape rows, PoseGuard on every frame, and the 12° / hip rows
-- (A-204 item 2, A-207 item 2, A-209's flat-ball cases), measured on the receive layer with the rigid platform as
-- BodyAnimator runs it (tests/RigidDrive: frame -> footwork -> body -> tilt -> rigidReceive -> limitPair; Rigid 1 behind
-- the flag), next to today's live path (Rigid 0: the lean + per-hand solvePlatform) on the same balls.
--  66. A-206 rows 1, 3, 4 on every frame of the 13 balls (the 10 Studio balls + side 4.5 / -5.0 / 5.5 at the waist) at
--      30 / 60 / 144: the hand spacing within 0.15 of the sheet's (Stance), the forearms' V carried whole (<= 0.5° vs
--      the layered pose's at full weight), the platform flat on every w >= 0.5 frame (the platform plane = the axis from
--      the elbows' midpoint to the wrists' midpoint and the torso's right: the two forearms' in-plane angles to the axis
--      and their signed elevations out of the plane each agree within 3°, each elevation <= 5°). The row sees what it
--      pins: a 5° pitch on one arm fails row 4 (elevations -2.1 / +2.1); the per-hand solve fails rows 1 + 4.
--      Row 2 (elbows >= 170°, <= 10° bend, from tc - 0.15 through the contact) is printed: the rigid solve carries the
--      hold's elbows (Stance 12°), not the ReceiveContact sheet's 0 (Q-166).
--  67. PoseGuard.check on every frame: the 13 balls and T-214's 72-ball grid (9 sides x 8 heights) at 30 / 60 / 144,
--      Rigid 1 vs Rigid 0: failing frames and balls printed (Q-166; the 0-failure row is 67b, pending).
--  68. the joints' step a frame and the hips' move a frame around the touch, Rigid 1 vs Rigid 0: touch -16 ... -4 on an
--      armed (pre-started) run and touch -2 ... +4, the 13 balls unarmed and armed early, A-209's three flat balls armed
--      at -0.17 / -0.28 and the earlier re-pick (a root step forward) on each, 30 / 60 / 144: printed per case (Q-166; the
--      12° / 0.1-stud rows are 68b, pending).

local ArmReach = require("../src/shared/ArmReach")
local Config = require("../src/shared/Config") :: any
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local ReceiveContact = require("../src/shared/ReceiveContact")
local RigFK = require("./RigFK")
local RigidDrive = require("./RigidDrive")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local ROOT, RIG, T0 = RigidDrive.ROOT, RigidDrive.RIG, RigidDrive.T0
local FPS = { 30, 60, 144 }
local BALLS = {
	{ "left-low", -2.5, -1.2 },
	{ "centre-low", 0, -1.2 },
	{ "right-low", 2.5, -1.2 },
	{ "left-waist", -2.5, 0.2 },
	{ "centre-waist", 0, 0.2 },
	{ "right-waist", 2.5, 0.2 },
	{ "left-high", -2.5, 1.8 },
	{ "centre-high", 0, 1.8 },
	{ "right-high", 2.5, 1.8 },
	{ "wide-right-waist", 3.8, 0.2 },
	{ "wide-right-4.5", 4.5, 0.2 },
	{ "wide-left-5.0", -5.0, 0.2 },
	{ "wide-right-5.5", 5.5, 0.2 },
}

type Shape = { spacing: number, v: number, sym: number, coplanar: number, elbow: number }

-- A-206's shape readings on one pose (the root's frame is ROOT).
local function shapeOf(pose: PoseMath.Pose): Shape
	local torso = ArmReach.torsoFrame(ROOT, pose, RIG)
	local le, lw = ArmReach.jointPos("Left", torso, pose, RIG)
	local re, rw = ArmReach.jointPos("Right", torso, pose, RIG)
	local spacing = (ArmReach.handPos("Left", torso, pose, RIG) - ArmReach.handPos("Right", torso, pose, RIG)).Magnitude
	local fl, fr = (lw - le).Unit, (rw - re).Unit
	local v = math.deg(math.acos(math.clamp(fl:Dot(fr), -1, 1)))
	-- the platform axis (the elbows' midpoint to the wrists' midpoint) and the platform plane (that axis and the torso's
	-- right). Row 4 "flat": symmetric = the two forearms make the same angle with the axis in the plane and neither is
	-- rolled above the other (their signed elevations out of the plane agree, |eL - eR| <= 3); coplanar = each forearm's
	-- elevation <= 5. A 5° pitch on one arm reads elevations -2.1 / +2.1 (4.2 apart): the symmetric bar is the one it fails.
	local axis = ((lw + rw) / 2 - (le + re) / 2).Unit
	local normal = axis:Cross(torso.RightVector)
	local coplanar, sym = 0, 0
	if normal.Magnitude > 1e-9 then
		local u = normal.Unit
		local eL = math.deg(math.asin(math.clamp(fl:Dot(u), -1, 1)))
		local eR = math.deg(math.asin(math.clamp(fr:Dot(u), -1, 1)))
		local function inPlane(f: Vector3): number
			local q = f - u * f:Dot(u)
			return if q.Magnitude > 1e-9 then math.deg(math.acos(math.clamp(q.Unit:Dot(axis), -1, 1))) else 0
		end
		coplanar = math.max(math.abs(eL), math.abs(eR))
		sym = math.max(math.abs(inPlane(fl) - inPlane(fr)), math.abs(eL - eR))
	end
	local el = math.max(
		math.abs(((pose.LeftElbow or {}) :: any).pitch or 0),
		math.abs(((pose.RightElbow or {}) :: any).pitch or 0)
	)
	return { spacing = spacing, v = v, sym = sym, coplanar = coplanar, elbow = el }
end

local function rootOffset(pose: PoseMath.Pose): Vector3
	return ((pose.Root or {}) :: any).offset or Vector3.zero
end

-- The worst joint step between two frames (degrees, this frame's own step) and its joint.
local function stepOf(a: PoseMath.Pose, b: PoseMath.Pose): (number, string)
	return PoseGuard.maxStep(a, b)
end

-- A-209's flat balls (row 56 of ReceiveContact.spec): 20 studs/s through the sweet spot and 1.5 to either side.
local function flatBalls(): { { any } }
	local sweet = ReceiveContact.sweetSpot(ROOT, Config.Anim.ReceiveContact)
	return {
		{ "flat-centre", RigidDrive.pathThrough(sweet, Vector3.new(-20, -3, 0)) },
		{ "flat-left", RigidDrive.pathThrough(sweet + Vector3.new(0, -0.6, -1.5), Vector3.new(-20, -3, 2)) },
		{ "flat-right", RigidDrive.pathThrough(sweet + Vector3.new(0, 0.6, 1.5), Vector3.new(-20, -3, -2)) },
	}
end

type Window = { step: number, stepName: string, hip: number, hipName: string, frames: number }

-- The worst joint step and Root move a frame over the frames k in [k0, k1] from the touch (k = 0 is the touch frame).
local function window(
	frames: { RigidDrive.Frame },
	fps: number,
	k0: number,
	k1: number,
	label: string
): Window
	local out: Window = { step = 0, stepName = "-", hip = 0, hipName = "-", frames = 0 }
	local touch: number? = nil -- the touch time (stamped on the frames from the touch on)
	for _, f in frames do
		touch = touch or f.touch
	end
	for i = 2, #frames do
		local f, last = frames[i], frames[i - 1]
		if touch then
			local k = math.floor((f.t - touch) * fps + 0.5)
			if k >= k0 and k <= k1 then
				out.frames += 1
				local s, j = stepOf(last.pose, f.pose)
				if s > out.step then
					out.step, out.stepName = s, `{label} {j} k{k}`
				end
				local h = (rootOffset(f.pose) - rootOffset(last.pose)).Magnitude
				if h > out.hip then
					out.hip, out.hipName = h, `{label} k{k}`
				end
			end
		end
	end
	return out
end

local function merge(a: Window, b: Window): Window
	return {
		step = math.max(a.step, b.step),
		stepName = if b.step > a.step then b.stepName else a.stepName,
		hip = math.max(a.hip, b.hip),
		hipName = if b.hip > a.hip then b.hipName else a.hipName,
		frames = a.frames + b.frames,
	}
end

-- The 12° / hip cases (row 68): { label, traj, opts } per ball, both paths.
local function cases(): { { any } }
	local out = {}
	local P = Config.Anim.ReceiveContact
	for _, ball in BALLS do
		local traj = RigidDrive.studioPath(ball[2] :: number, ball[3] :: number)
		table.insert(out, { `{ball[1]}`, traj, {} })
		-- armed early (the pre-started run: the press armed 0.4 s before the entry)
		local entry = ReceiveContact.entryTime(traj, T0, ROOT, 1, 2, P.ScanStep)
		if entry then
			table.insert(out, { `{ball[1]} armed`, traj, { armAt = entry - 0.4 } })
		end
	end
	for _, ball in flatBalls() do
		local name, traj = ball[1] :: string, ball[2] :: Trajectory.Trajectory
		local entry = ReceiveContact.entryTime(traj, T0, ROOT, 1, 2, P.ScanStep) :: number
		for _, lead in { 0.17, 0.28 } do
			table.insert(out, { `{name} arm -{lead}`, traj, { armAt = entry - lead } })
		end
		-- the earlier re-pick: the smallest step forward (1.0 / 1.5 / 2.0) that moves the entry >= 0.05 s earlier, at
		-- the earlier entry - 0.15, armed from the start (row 56)
		for _, mag in { 1.0, 1.5, 2.0 } do
			local root2 = ROOT * CFrame.new(0, 0, -mag)
			local e2 = ReceiveContact.entryTime(traj, T0, root2, 1, 2, P.ScanStep)
			if e2 and entry - e2 >= 0.05 then
				table.insert(
					out,
					{ `{name} re-pick -{mag}`, traj, { armAt = T0, root2 = root2, stepAt = e2 - 0.15 } }
				)
				break
			end
		end
	end
	return out
end

return function(test)
	test(
		"row 66 (T-208 part A, A-206): the rigid platform's shape on every frame: spacing, V, flat",
		function()
			local sheet = shapeOf(RigidDrive.STANCE)
			local lines = {}
			local seenPitch, seenPerHand = false, false
			for _, fps in FPS do
				local wSp, wV, wSym, wCop, wEl, n = 0, 0, 0, 0, 0, 0
				local hSp, hSym, hCop = 0, 0, 0
				for _, ball in BALLS do
					local traj = RigidDrive.studioPath(ball[2] :: number, ball[3] :: number)
					local frames = RigidDrive.run(traj, fps)
					for _, f in frames do
						if f.w >= 0.5 then
							n += 1
							local s = shapeOf(f.pose)
							wSp = math.max(wSp, math.abs(s.spacing - sheet.spacing))
							wSym = math.max(wSym, s.sym)
							wCop = math.max(wCop, s.coplanar)
							if f.w >= 1 - 1e-6 then
								wV = math.max(wV, math.abs(s.v - shapeOf(f.layered).v))
							end
							local tc = f.touch or f.tc
							if tc and f.t >= tc - 0.15 - 1e-9 and f.t <= tc + 1e-9 then
								wEl = math.max(wEl, s.elbow)
							end
							-- the row sees a 5° pitch on one arm (A-206 mutant 2)
							if not seenPitch and f.w >= 1 - 1e-6 then
								local q = table.clone(f.pose)
								local ls = (q.LeftShoulder or {}) :: any
								q.LeftShoulder = {
									pitch = (ls.pitch or 0) + 5,
									roll = ls.roll,
									yaw = ls.yaw,
									offset = ls.offset,
								}
								local m = shapeOf(q)
								seenPitch = m.sym > 3 or m.coplanar > 5
							end
						end
					end
					-- the per-hand solve on the same ball (A-206 mutant 1: rows 1 and 4 fail)
					for _, f in RigidDrive.run(traj, fps, { perHand = true }) do
						if f.w >= 0.5 then
							local s = shapeOf(f.pose)
							hSp = math.max(hSp, math.abs(s.spacing - sheet.spacing))
							hSym = math.max(hSym, s.sym)
							hCop = math.max(hCop, s.coplanar)
						end
					end
				end
				expect.truthy(n > 100, `{fps} fps: platform frames measured ({n})`)
				expect.truthy(wSp <= 0.15, `{fps} fps: hand spacing within 0.15 of the sheet ({wSp})`)
				expect.truthy(wV <= 0.5, `{fps} fps: the V carried whole ({wV})`)
				expect.truthy(wSym <= 3, `{fps} fps: forearms symmetric about the platform axis ({wSym})`)
				expect.truthy(wCop <= 5, `{fps} fps: forearms coplanar ({wCop})`)
				if hSp > 0.15 and (hSym > 3 or hCop > 5) then
					seenPerHand = true
				end
				table.insert(
					lines,
					string.format(
						"%3d fps (%d frames at w >= 0.5): spacing drift %.4f (per-hand %.3f), V carried %.3f deg, symmetric (in-plane, elevation) %.2f (per-hand %.1f), coplanar %.2f (per-hand %.1f); elbow bend tc - 0.15 .. tc %.1f deg (row 2's bar 10, Q-166)",
						fps,
						n,
						wSp,
						hSp,
						wV,
						wSym,
						hSym,
						wCop,
						hCop,
						wEl
					)
				)
			end
			expect.truthy(seenPitch, "a 5° pitch on one arm fails row 4")
			expect.truthy(seenPerHand, "the per-hand solve fails rows 1 and 4")
			print(
				string.format("[T-208 A] row 66 (sheet spacing %.3f, V %.1f deg):\n", sheet.spacing, sheet.v)
					.. table.concat(lines, "\n")
			)
		end
	)

	test(
		"row 66b (T-208 part A, A-206 row 2): elbows >= 170 deg from tc - 0.15 through the contact",
		function()
			for _, fps in FPS do
				for _, ball in BALLS do
					local frames =
						RigidDrive.run(RigidDrive.studioPath(ball[2] :: number, ball[3] :: number), fps)
					for _, f in frames do
						local tc = f.touch or f.tc
						if f.w >= 0.5 and tc and f.t >= tc - 0.15 - 1e-9 and f.t <= tc + 1e-9 then
							expect.truthy(shapeOf(f.pose).elbow <= 10, `{ball[1]} @ {fps}: elbow bend <= 10`)
						end
					end
				end
			end
		end,
		{ pending = "T-208 part A, Q-166 item 1 (the rigid solve carries the hold's 12 deg elbows)" }
	)

	test(
		"row 67 (T-208 part A): PoseGuard on every frame, 13 balls + T-214's grid, Rigid 1 vs Rigid 0 (readout)",
		function()
			local grid = {}
			for _, side in { -3, -2.5, -2, -1, 0, 1, 2, 2.5, 3 } do
				for _, y in { -2, -1, -0.5, 0, 0.5, 1, 2, 3 } do
					table.insert(grid, { `grid {side} {y}`, side, y })
				end
			end
			local lines = {}
			local examples = {}
			for _, fps in FPS do
				local parts = {}
				for _, set in { { "13 balls", BALLS }, { "grid", grid } } do
					for _, perHand in { false, true } do
						local badFrames, badBalls, frames = 0, 0, 0
						for _, ball in set[2] do
							local traj = RigidDrive.studioPath(ball[2] :: number, ball[3] :: number)
							local bad = false
							for _, f in RigidDrive.run(traj, fps, { perHand = perHand }) do
								if f.w > 1e-3 or f.bw > 1e-4 then
									frames += 1
									local g = PoseGuard.check(RigFK.fk(f.pose) :: any)
									if #g > 0 then
										badFrames += 1
										if not bad and fps == 60 and not perHand then
											table.insert(
												examples,
												string.format(
													"%s t %.3f w %.2f: %s",
													ball[1],
													f.t - T0,
													f.w,
													table.concat(g, "; ")
												)
											)
										end
										bad = true
									end
								end
							end
							badBalls += if bad then 1 else 0
						end
						expect.truthy(frames > 0, `{set[1]} @ {fps}: frames measured`)
						table.insert(
							parts,
							string.format(
								"%s %s: %d / %d balls, %d / %d frames",
								set[1],
								if perHand then "Rigid 0" else "Rigid 1",
								badBalls,
								#set[2],
								badFrames,
								frames
							)
						)
					end
				end
				table.insert(lines, `{fps} fps: ` .. table.concat(parts, "; "))
			end
			print(
				"[T-208 A] row 67 (PoseGuard failures on layer frames):\n"
					.. table.concat(lines, "\n")
					.. "\n  Rigid 1 @ 60, first failing frame per ball:\n  "
					.. table.concat(examples, "\n  ")
			)
		end,
		{ slow = true }
	)

	test("row 67b (T-208 part A): PoseGuard 0 failures on every layer frame (13 balls + grid)", function()
		for _, fps in FPS do
			for _, ball in BALLS do
				for _, f in RigidDrive.run(RigidDrive.studioPath(ball[2] :: number, ball[3] :: number), fps) do
					expect.equal(#PoseGuard.check(RigFK.fk(f.pose) :: any), 0, `{ball[1]} @ {fps}`)
				end
			end
		end
	end, {
		pending = "T-208 part A, Q-166 item 2 (left-high: the right hand / forearm into the torso, 0.16-0.19)",
	})

	test(
		"row 68 (T-208 part A): the joints' step and the hips' move a frame around the touch, Rigid 1 vs Rigid 0 (readout)",
		function()
			local lines = {}
			local detail = {}
			local all = cases()
			expect.truthy(#all >= 13 + 13 + 6 + 3, `cases built ({#all})`)
			for _, fps in FPS do
				local parts = {}
				for _, perHand in { false, true } do
					local pre: Window = { step = 0, stepName = "-", hip = 0, hipName = "-", frames = 0 }
					local touch = table.clone(pre)
					local touched = 0
					for _, c in all do
						local opts = table.clone(c[3]) :: any
						opts.perHand = perHand
						local frames = RigidDrive.run(c[2], fps, opts)
						local any = false
						for _, f in frames do
							any = any or f.touch ~= nil
						end
						touched += if any then 1 else 0
						local armed = opts.armAt ~= nil
						local kPre = math.ceil(16 * fps / 60)
						if armed then
							pre = merge(pre, window(frames, fps, -kPre, -math.ceil(4 * fps / 60), c[1]))
						end
						local w = window(frames, fps, -math.ceil(2 * fps / 60), math.ceil(4 * fps / 60), c[1])
						touch = merge(touch, w)
						if fps == 60 and not perHand and (w.step > 12 or w.hip > 0.1) then
							table.insert(
								detail,
								string.format(
									"%s: step %.1f (%s), hips %.3f (%s)",
									c[1],
									w.step,
									w.stepName,
									w.hip,
									w.hipName
								)
							)
						end
					end
					expect.equal(touched, #all, `{fps} fps: every case touches`)
					table.insert(
						parts,
						string.format(
							"%s: armed touch -16..-4 (as 1/60 s) step %.1f (%s); touch -2..+4 step %.1f (%s), hips %.3f / frame (%s)",
							if perHand then "Rigid 0" else "Rigid 1",
							pre.step,
							pre.stepName,
							touch.step,
							touch.stepName,
							touch.hip,
							touch.hipName
						)
					)
				end
				table.insert(lines, `{fps} fps: ` .. table.concat(parts, " | "))
			end
			print(
				"[T-208 A] row 68 (joint step a frame / Root move a frame; bars 12 deg, 0.1 stud):\n"
					.. table.concat(lines, "\n")
					.. "\n  Rigid 1 @ 60 over the bars, touch -2..+4:\n  "
					.. table.concat(detail, "\n  ")
			)
		end,
		{ slow = true }
	)

	test(
		"row 68b (T-208 part A, A-204 item 2 / A-207 item 2 / A-209): <= 12 deg a frame, hips <= 0.1 stud a frame",
		function()
			for _, fps in FPS do
				for _, c in cases() do
					local frames = RigidDrive.run(c[2], fps, c[3])
					local w = window(frames, fps, -math.ceil(16 * fps / 60), math.ceil(4 * fps / 60), c[1])
					expect.truthy(w.step <= 12, `{c[1]} @ {fps}: {w.stepName}`)
					local h = window(frames, fps, -math.ceil(2 * fps / 60), math.ceil(4 * fps / 60), c[1])
					expect.truthy(h.hip <= 0.1, `{c[1]} @ {fps}: {h.hipName}`)
				end
			end
		end,
		{
			pending = "T-208 part A, Q-166 item 3 (the rigid hips' kept fraction flips + the legs' drop at the touch)",
		}
	)
end
