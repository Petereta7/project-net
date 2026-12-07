--!strict
-- T-161: the hands meet the drawn ball (shared/ArmReach). Rows on the T062 rig (tests/RigFK): the FK matches RigFK's, the
-- hand-to-ball distance at contact shrinks for every contact (sheet pose -> solved), the elbow never over-extends or
-- leaves §8, an out-of-reach ball is reached for and visibly missed, the weight schedule is continuous, the contact
-- prediction ignores a receding / far ball, and BodyAnimator only runs the layer behind Anim.ArmReach.
-- Mutations (each seen failing, then reverted):
--   (m1) row 3 with soft = 1.2 (no soft clamp): the aim goes past Soft x the arm -> "within Soft" fails (a live row).
--   (m2) ArmReach.solve without the per-step math.clamp to lo / hi (the §8 ranges): row 3's elbow range check fails (elbow < 0
--        on targets behind the shoulder). Hand-run 2026-12-03, reverted.
--   (m3) ArmReach.predict without the receding test: row 6 "receding ball -> nil" fails. Hand-run 2026-12-03, reverted.
--   (m4) BodyAnimator's reach layer without the Tune.get("Anim.ArmReach") gate: row 8 fails (source row).
--   (m5) A-172: touchWeight's preContact swapped for the closest-pass predict alone (the T-161 rule): row 9 fails.
--   (m6) A-172: ArmReach.lean stepping up the gradient (+ instead of -): row 11 "the shoulders come toward the ball" fails.
--   (m7) R-209 item 1: ArmReach.shoulderPos ignoring the pose's shoulder offset (the old `torsoCF * a0`): row 12's
--        "shoulderPos = FK upper arm pivot" fails. (m8) ArmReach.solve's reach origin without the pose: row 12's "aim on the
--        offset shoulder's reach sphere" fails (1.72 vs 1.68). Both hand-run 2026-12-06, reverted.
--   (m9) T-208 item 1: solveRigidPlatform returning the per-hand solvePlatform: row 13 "hand spacing kept" fails
--        (Stance (-6, -2, -2)). (m10) the shared step without the §8 range (step = best): row 13 "pitch in §8" fails
--        (Stance (-6, 2, 2) Left). Both hand-run 2026-12-06, reverted.
--   (m11) T-208 item 3: hipsForRigidPlatform without the per-axis cap: row 15 "shift inside the caps" fails.
--   (m12) the hips taking point - target (sign flipped): the never-worse guard rejects every such step, so row 15 "the hips
--        take the sideways reach" fails (Stance (-8, 0, 0): 0 vs -4). Both hand-run 2026-12-06, reverted.
--   (m13) R-211: solveRigidPlatform reporting no skew (0, the guard gone): row 13b "solveRigidPlatform reports the skew"
--        fails. (m14) pivotSkew as |pL - pR| (the along-X part kept): row 13b "pivotSkew" fails (~2.0 vs 0.2).

local fs = require("@lune/fs")

local ArmReach = require("../src/shared/ArmReach")
local Config = require("../src/shared/Config")
local PoseMath = require("../src/shared/PoseMath")
local RigFK = require("./RigFK")
local expect = require("./expect")

local RIG = ArmReach.T062
local REACH = Config.Anim.Reach
local SOFT = REACH.Soft :: number

local function pose(name: string): PoseMath.Pose
	return (PoseMath.clampPose(PoseMath.expand((Config.Anim.Poses :: any)[name]), name == "SpikeAction"))
end

-- deterministic LCG in [0, 1)
local function lcg(seed: number): () -> number
	local s = seed
	return function()
		s = (s * 1103515245 + 12345) % 2147483648
		return s / 2147483648
	end
end

local function withArm(
	p: PoseMath.Pose,
	side: ArmReach.Side,
	a: number,
	b: number,
	y: number,
	c: number
): PoseMath.Pose
	return ArmReach.apply(p, side, a, b, y, c, 1)
end

return function(test)
	test("T-161 row 1: ArmReach's T062 chain = RigFK's T062 (attachments and the hand centre)", function()
		for _, side in { "Left", "Right" } do
			for key, joint in { shoulder = "Shoulder", elbow = "Elbow", wrist = "Wrist" } do
				local a0, a1 = RigFK.joint(side .. joint, "T062")
				local mine = (RIG :: any)[key][side]
				expect.vecNear(mine.a0, a0, 1e-9, `{side}{joint} a0`)
				expect.vecNear(mine.a1, a1, 1e-9, `{side}{joint} a1`)
			end
		end
		local r0, r1 = RigFK.joint("Root", "T062")
		local w0, w1 = RigFK.joint("Waist", "T062")
		expect.vecNear(RIG.root.a0, r0, 1e-9, "Root a0")
		expect.vecNear(RIG.root.a1, r1, 1e-9, "Root a1")
		expect.vecNear(RIG.waist.a0, w0, 1e-9, "Waist a0")
		expect.vecNear(RIG.waist.a1, w1, 1e-9, "Waist a1")
		for _, name in { "SetExtend", "ReceiveContact", "SpikeAction", "Block", "Stance", "SetReady" } do
			local p = pose(name)
			local rig = RigFK.fk(p, name == "SpikeAction", "T062")
			local torso = ArmReach.torsoFrame(RigFK.rootCFrame("T062"), p, RIG)
			expect.vecNear(torso.Position, rig.UpperTorso.cf.Position, 1e-4, `{name} UpperTorso`)
			for _, side in { "Left", "Right" } do
				local hand = ArmReach.handPos(side :: ArmReach.Side, torso, p, RIG)
				expect.vecNear(hand, rig[side .. "Hand"].cf.Position, 1e-4, `{name} {side}Hand`)
			end
		end
	end)

	test(
		"T-161 row 2: hand-to-ball distance at contact shrinks for every contact (sheet pose -> solved, T062)",
		function()
			-- The ball where each contact meets it: around the sheet's own hands (the ball the sheet pose "means": its hands
			-- at their targets), moved by a read error. Before = the sheet hand's distance to its target; after = the solved
			-- hand's. Every ball: never worse. Near (each axis +-0.3 stud): >= 90 % of hands on the aimed point (the ball's
			-- point, pulled in to Soft x the arm when out of reach: the Receive sheet's arms are already straight, so a ball
			-- farther out is reached for and missed). Wide (+-0.9): the mean distance to the ball itself at least halved, or the
			-- rest is reach (§8 limits: a hand past the body's midline needs shoulder roll < -40).
			local contacts: { { mode: ArmReach.Mode, pose: string } } = {
				{ mode = "Set", pose = "SetExtend" },
				{ mode = "Receive", pose = "ReceiveContact" },
				{ mode = "Spike", pose = "SpikeAction" },
				{ mode = "Block", pose = "Block" },
			}
			local rand = lcg(161)
			for _, c in contacts do
				local p = pose(c.pose)
				local torso = ArmReach.torsoFrame(RigFK.rootCFrame("T062"), p, RIG)
				local offsets = (REACH.Offsets :: any)[c.mode]
				local arms = ArmReach.Arms[c.mode]
				local sum = Vector3.zero
				for _, side in arms do
					local hand = ArmReach.handPos(side, torso, p, RIG)
					local t0 = ArmReach.targets(c.mode, Vector3.zero, torso, offsets)[side]
					sum += hand - t0
				end
				local sheetBall = sum / #arms
				for _, spread in { 0.6, 1.8 } do
					local worstBefore, worstAfter, sumBefore, sumAfter, n, met = 0, 0, 0, 0, 0, 0
					for _ = 1, 24 do
						local ball = sheetBall
							+ Vector3.new(rand() - 0.5, rand() - 0.5, rand() - 0.5) * spread
						local targets = ArmReach.targets(c.mode, ball, torso, offsets)
						for _, side in arms do
							local before = (ArmReach.handPos(side, torso, p, RIG) - targets[side]).Magnitude
							local a, b, y, e, aimed = ArmReach.solve(side, torso, p, targets[side], RIG, SOFT)
							local solved = ArmReach.handPos(side, torso, withArm(p, side, a, b, y, e), RIG)
							local after = (solved - targets[side]).Magnitude
							-- T-210: 1e-3, not 1e-6: an out-of-reach ball the sheet arm already points at (Block at
							-- S(159, -10, -10) with the pike) is pulled in to the sheet hand's own reach, and the LM
							-- solve stops 0.0002 short of it; any real "worse" is far larger
							expect.truthy(
								after <= before + 1e-3,
								`{c.mode} {side}: after {after} <= before {before}`
							)
							if (solved - aimed).Magnitude < 0.05 then
								met += 1
							end
							worstBefore, worstAfter =
								math.max(worstBefore, before), math.max(worstAfter, after)
							sumBefore, sumAfter, n = sumBefore + before, sumAfter + after, n + 1
						end
					end
					print(
						string.format(
							"[T-161] %-7s spread %.1f: hand-ball mean %.3f -> %.3f, worst %.3f -> %.3f, on aim (< 0.05) %d / %d",
							c.mode,
							spread,
							sumBefore / n,
							sumAfter / n,
							worstBefore,
							worstAfter,
							met,
							n
						)
					)
					if spread < 1 then
						expect.truthy(
							met >= 0.9 * n,
							`{c.mode} near: >= 90 % of hands on the aimed point ({met} / {n})`
						)
						expect.truthy(
							sumAfter < 0.5 * sumBefore,
							`{c.mode} near: mean distance at least halved`
						)
					else
						expect.truthy(
							sumAfter < 0.5 * sumBefore,
							`{c.mode} wide: mean distance at least halved`
						)
					end
				end
			end
		end
	)

	test("T-161 row 3: no elbow over-extension; every solved angle inside §8 (m1: no soft clamp)", function()
		local rand = lcg(3)
		local base = pose("Stance")
		local torso = ArmReach.torsoFrame(RigFK.rootCFrame("T062"), base, RIG)
		local function check(soft: number): (boolean, number)
			local allBent, minElbow = true, math.huge
			for _ = 1, 200 do
				local side: ArmReach.Side = if rand() < 0.5 then "Left" else "Right"
				local origin = ArmReach.shoulderPos(side, torso, RIG)
				local dir = Vector3.new(rand() - 0.5, rand() - 0.5, rand() - 0.5)
				if dir.Magnitude < 1e-3 then
					continue
				end
				local target = origin + dir.Unit * (0.3 + rand() * 4) -- inside and far outside the 1.6-stud arm
				local a, b, y, e, aimed = ArmReach.solve(side, torso, base, target, RIG, soft)
				local sL, eL = PoseMath.Limits[side .. "Shoulder"], PoseMath.Limits[side .. "Elbow"]
				expect.truthy(e >= eL.pitch.min - 1e-9 and e <= eL.pitch.max + 1e-9, `elbow {e} in §8`)
				expect.truthy(
					a >= sL.pitch.min - 1e-9 and a <= sL.pitch.max + 1e-9,
					`shoulder pitch {a} in §8`
				)
				expect.truthy(b >= sL.roll.min - 1e-9 and b <= sL.roll.max + 1e-9, `shoulder roll {b} in §8`)
				expect.truthy(y >= sL.yaw.min - 1e-9 and y <= sL.yaw.max + 1e-9, `shoulder yaw {y} in §8`)
				-- the aim never asks for more than Soft x the straight-elbow reach (posed wrist), or the sheet's own reach
				local sheet = (ArmReach.handPos(side, torso, base, RIG) - origin).Magnitude
				local limit = math.max(ArmReach.armLength(side, RIG, base[side .. "Wrist"]) * SOFT, sheet)
				if (aimed - origin).Magnitude > limit + 1e-6 then
					allBent = false
				end
				minElbow = math.min(minElbow, e)
			end
			return allBent, minElbow
		end
		local bent, minElbow = check(SOFT)
		expect.truthy(bent, "every aim stays within Soft x the arm's reach")
		expect.truthy(minElbow >= 0, `the elbow never bends backwards (min {minElbow})`)
		-- m1: without the soft clamp (soft 1.2) a far target asks for more than the arm (the row above would fail)
		local bentLoose = check(1.2)
		expect.truthy(not bentLoose, "m1: soft 1.2 aims past Soft x the arm")
	end)

	test("T-161 row 4: an out-of-reach ball is reached toward and visibly missed", function()
		local p = pose("SetReady")
		local torso = ArmReach.torsoFrame(RigFK.rootCFrame("T062"), p, RIG)
		local origin = ArmReach.shoulderPos("Right", torso, RIG)
		local target = origin + Vector3.new(1, 3, -2).Unit * 6
		local a, b, y, e, aimed = ArmReach.solve("Right", torso, p, target, RIG, SOFT)
		local hand = ArmReach.handPos("Right", torso, withArm(p, "Right", a, b, y, e), RIG)
		local sheet = (ArmReach.handPos("Right", torso, p, RIG) - origin).Magnitude
		local reach = math.max(ArmReach.armLength("Right", RIG, p.RightWrist) * SOFT, sheet)
		expect.near((aimed - origin).Magnitude, reach, 1e-6, "aim pulled in to Soft x the arm (posed wrist)")
		expect.truthy((hand - origin).Unit:Dot((target - origin).Unit) > 0.99, "the arm points at the ball")
		expect.truthy((hand - target).Magnitude > 4, "and misses it (honest)")
	end)

	test(
		"T-161 row 5: the weight schedule (lead in, release out, no drop faster than 1 / release)",
		function()
			local lead, release = REACH.Lead :: number, REACH.Release :: number
			expect.near(ArmReach.preWeight(lead, lead), 0, 1e-12, "0 at lead")
			expect.near(ArmReach.preWeight(0, lead), 1, 1e-12, "1 at contact")
			expect.near(ArmReach.preWeight(nil, lead), 0, 1e-12, "no contact ahead")
			local last = -1
			for i = 0, 20 do
				local w = ArmReach.preWeight(lead * (1 - i / 20), lead)
				expect.truthy(w >= last, "rises as the contact nears")
				last = w
			end
			expect.near(ArmReach.postWeight(0.8, 0, release), 0.8, 1e-12, "continuous at the touch")
			expect.near(ArmReach.postWeight(0.8, release, release), 0, 1e-12, "gone after release")
			local w, dt = 1, 1 / 60
			for _ = 1, 3 do
				local nw = ArmReach.stepWeight(w, 0, dt, release)
				expect.near(w - nw, dt / release, 1e-9, "untouched pass lets go at 1 / release")
				w = nw
			end
			expect.near(
				ArmReach.stepWeight(0.2, 0.7, dt, release),
				0.7,
				1e-12,
				"rises at once (already eased)"
			)
		end
	)

	test("T-161 row 6: contact prediction (closest pass ahead; receding / far ball -> nil)", function()
		local center = Vector3.new(0, 5, 0)
		local lead, radius = 0.1, 5
		-- ball 3 studs in front at the same height, coming at 20 studs/s, no gravity: closest at 0.15 s > lead -> lead
		local t, p =
			ArmReach.predict(Vector3.new(0, 5, -3), Vector3.new(0, 0, 20), 0, center, radius, lead, 8)
		expect.near(t :: number, lead, 1e-9, "still approaching at the window's end")
		expect.truthy(p ~= nil, "position given")
		-- passes 1 stud to the side at 0.05 s
		t, p = ArmReach.predict(Vector3.new(1, 5, -1), Vector3.new(0, 0, 20), 0, center, radius, lead, 8)
		expect.near(t :: number, 0.05, 1e-9, "closest pass time")
		expect.vecNear(p :: Vector3, Vector3.new(1, 5, 0), 1e-6, "closest pass point")
		-- m3: receding
		t = ArmReach.predict(Vector3.new(0, 5, 1), Vector3.new(0, 0, 20), 0, center, radius, lead, 8)
		expect.equal(t, nil, "receding -> no contact")
		-- far pass
		t = ArmReach.predict(Vector3.new(8, 5, -1), Vector3.new(0, 0, 20), 0, center, radius, lead, 8)
		expect.equal(t, nil, "8 studs off -> no contact")
		-- gravity bends it: falling ball over the head
		t, p = ArmReach.predict(Vector3.new(0, 8, 0), Vector3.new(0, -10, 0), 58, center, radius, lead, 8)
		expect.near(t :: number, lead, 1e-9, "falling toward the shoulders")
		expect.near((p :: Vector3).Y, 8 - 1 - 0.5 * 58 * 0.01, 1e-5, "gravity term")
	end)

	test(
		"T-161 row 7: apply blends only the arm's shoulder pitch / roll and elbow; modes map holds and shots",
		function()
			local p = pose("SetReady")
			local zero = ArmReach.apply(p, "Right", 99, 33, 44, 77, 0)
			expect.near(zero.RightShoulder.pitch or 0, p.RightShoulder.pitch or 0, 1e-12, "w 0 keeps pitch")
			expect.near(zero.RightElbow.pitch or 0, p.RightElbow.pitch or 0, 1e-12, "w 0 keeps elbow")
			local full = ArmReach.apply(p, "Right", 99, 33, 44, 77, 1)
			expect.near(full.RightShoulder.pitch :: number, 99, 1e-12, "w 1 pitch")
			expect.near(full.RightShoulder.roll :: number, 33, 1e-12, "w 1 roll")
			expect.near(full.RightShoulder.yaw :: number, 44, 1e-12, "w 1 yaw (twist)")
			expect.near(zero.RightShoulder.yaw or 0, p.RightShoulder.yaw or 0, 1e-12, "w 0 keeps yaw")
			expect.near(full.RightElbow.pitch :: number, 77, 1e-12, "w 1 elbow")
			expect.equal(full.LeftShoulder, p.LeftShoulder, "other arm shared")
			expect.equal(full.RightWrist, p.RightWrist, "wrist shared")
			expect.equal(full.Waist, p.Waist, "trunk shared")
			expect.equal(ArmReach.modeForHold("SetReady"), "Set")
			expect.equal(ArmReach.modeForHold("Stance"), "Receive")
			expect.equal(ArmReach.modeForHold("Block"), "Block")
			expect.equal(ArmReach.modeForHold("SpikeCharge"), "Spike")
			expect.equal(ArmReach.modeForHold("Ready"), nil, "Ready / Idle never reach")
			expect.equal(ArmReach.modeForShot("BackSet"), "Set")
			expect.equal(ArmReach.modeForShot("Feint"), "Spike")
			expect.equal(ArmReach.modeForShot("BlockPress"), "Block")
			expect.equal(ArmReach.modeForShot("Takeoff"), nil)
			expect.equal(#ArmReach.Arms.Spike, 1, "the spike reaches with the hitting hand only")
			expect.equal(ArmReach.Arms.Spike[1], "Right")
		end
	)

	test(
		"T-161 row 8: BodyAnimator runs the reach layer only behind Anim.ArmReach (T-192: default 1) (m4)",
		function()
			-- T-192: the human's pick `arm-reach` (11:50 PM Dec 4) flips the layer on, with the A-172 lean at its max 10
			expect.equal(Config.Anim.ArmReach, 1, "on (the human's pick, T-192)")
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			expect.truthy(
				string.find(src, "require(ReplicatedStorage.Shared.ArmReach)", 1, true) ~= nil,
				"requires ArmReach"
			)
			local gate = string.find(src, 'Tune.get("Anim.ArmReach") >= 0.5', 1, true)
			local solve = string.find(src, "ArmReach.solve(", 1, true)
			expect.truthy(gate ~= nil and solve ~= nil, "gate and solve present")
			-- the gate's function holds the only solve call
			local fnStart = string.find(src, "local function armReach(", 1, true)
			expect.truthy(fnStart ~= nil and (fnStart :: number) < (gate :: number), "gate inside armReach")
			expect.truthy((gate :: number) < (solve :: number), "gate before the solve")
			local _, count = string.gsub(src, "ArmReach%.solve%(", "")
			expect.equal(count, 1, "one solve call")
		end
	)
	test(
		"T-161 row 9: a tracked ball (warm start): on aim every frame, few steps, the hand never jumps",
		function()
			local p = pose("SetReady")
			local torso = ArmReach.torsoFrame(RigFK.rootCFrame("T062"), p, RIG)
			local offsets = REACH.Offsets.Set :: any
			-- the ball drops onto the set point above the forehead over 30 frames at 60 Hz, drifting sideways and back
			local start = torso:PointToWorldSpace(Vector3.new(0, 3.4, -1.4))
			local warm: { number }? = nil
			local lastHand: Vector3? = nil
			local warmSteps, coldSteps, frames = 0, 0, 0
			for f = 0, 29 do
				local ball = start + Vector3.new(0.01 * f, -0.02 * f, 0.01 * f)
				local target = ArmReach.targets("Set", ball, torso, offsets).Right
				local a, b, y, e, aimed = ArmReach.solve("Right", torso, p, target, RIG, SOFT, warm)
				local steps = ArmReach._iterationsForTests()
				ArmReach.solve("Right", torso, p, target, RIG, SOFT)
				coldSteps += ArmReach._iterationsForTests()
				if f > 0 then
					warmSteps += steps
					frames += 1
					expect.truthy(steps <= 4, `frame {f}: warm solve in <= 4 steps ({steps})`)
				end
				local hand = ArmReach.handPos("Right", torso, withArm(p, "Right", a, b, y, e), RIG)
				expect.truthy(
					(hand - aimed).Magnitude < 0.01,
					`frame {f}: on aim ({(hand - aimed).Magnitude}, steps {steps}, angles {a} {b} {y} {e})`
				)
				if lastHand then
					expect.truthy(
						(hand - lastHand).Magnitude < 0.1,
						`frame {f}: no jump ({(hand - lastHand).Magnitude})`
					)
				end
				lastHand = hand
				warm = { a, b, y, e }
			end
			print(
				string.format(
					"[T-161] tracking: warm %.1f steps / frame, cold %.1f",
					warmSteps / frames,
					coldSteps / 30
				)
			)
		end
	)

	-- A-172 part 1: the live T-161 table (Q-124: touches at 1.6-5.5 studs from the nearer reaching shoulder, on the ball's way
	-- in). Each row runs BodyAnimator's per-frame decision at 60 fps (preContact on the hold pose's reach spheres, then
	-- stepWeight) on a ball flying in at the row's speed, aimed 1 stud beside the shoulder, from 0.4 s out. At the first
	-- frame the ball is within the row's touch distance the weight must be >= 0.95 for every touch at 2-5 studs. The old
	-- closest-pass rule's weight on the same frame is printed (the Studio cause: ~0.03-0.8).
	local LIVE: { { mode: ArmReach.Mode, hold: string, dist: number, speed: number } } = {
		{ mode = "Set", hold = "SetReady", dist = 1.6, speed = 25 },
		{ mode = "Set", hold = "SetReady", dist = 3.0, speed = 25 },
		{ mode = "Set", hold = "SetReady", dist = 4.3, speed = 25 },
		{ mode = "Spike", hold = "SpikeCocked", dist = 3.3, speed = 35 },
		{ mode = "Spike", hold = "SpikeCocked", dist = 4.8, speed = 35 },
		{ mode = "Receive", hold = "Stance", dist = 2.6, speed = 50 },
		{ mode = "Receive", hold = "Stance", dist = 5.0, speed = 50 },
		{ mode = "Receive", hold = "Stance", dist = 5.5, speed = 50 },
		{ mode = "Block", hold = "Block", dist = 3.6, speed = 60 },
		{ mode = "Set", hold = "SetReady", dist = 5.0, speed = 40 },
	}
	local BALL_R = Config.Ball.Diameter / 2

	-- the weight on the touch frame: `useEntry` false = the T-161 closest-pass rule alone (the m5 mutation's path)
	local function touchWeight(
		row: { mode: ArmReach.Mode, hold: string, dist: number, speed: number },
		useEntry: boolean
	): number
		local p = pose(row.hold)
		local torso = ArmReach.torsoFrame(RigFK.rootCFrame("T062"), p, RIG)
		local side = ArmReach.Arms[row.mode][1]
		local shoulder = ArmReach.shoulderPos(side, torso, RIG)
		local center = (ArmReach.shoulderPos("Left", torso, RIG) + ArmReach.shoulderPos("Right", torso, RIG))
			/ 2
		local spheres = ArmReach.reachSpheres(row.mode, torso, p, RIG, SOFT, BALL_R, REACH.Slack)
		-- in from the front, a little above, aimed 1 stud beside the shoulder (out along the torso's right for that arm)
		local aim = shoulder + torso.RightVector * (if side == "Right" then 1 else -1)
		local from = (torso.LookVector * 1 + Vector3.yAxis * 0.4).Unit
		local vel = -from * row.speed
		local dt = 1 / 60
		local w = 0
		for f = 0, 60 do
			local ball = aim + from * row.speed * 0.4 + vel * (f * dt)
			local tau, at
			if useEntry then
				tau, at = ArmReach.preContact(
					ball,
					vel,
					0,
					spheres,
					center,
					REACH.PredictRadius,
					REACH.Lead,
					REACH.PredictSteps
				)
			else
				tau, at = ArmReach.predict(
					ball,
					vel,
					0,
					center,
					REACH.PredictRadius,
					REACH.Lead,
					REACH.PredictSteps
				)
			end
			local want = if tau and at then ArmReach.preWeight(tau, REACH.Lead) else 0
			w = ArmReach.stepWeight(w, want, dt, REACH.Release)
			if (ball - shoulder).Magnitude <= row.dist then
				return w
			end
		end
		error(`{row.mode} {row.dist}: the ball never came within the touch distance`)
	end

	test(
		"A-172 row 9: the live touch table: weight >= 0.95 at every touch 2-5 studs from the shoulder (m5: closest pass only)",
		function()
			for _, row in LIVE do
				local now = touchWeight(row, true)
				local old = touchWeight(row, false)
				print(
					string.format(
						"[A-172] %-7s touch %.1f studs @ %2d studs/s: weight at the touch %.3f (closest-pass rule %.3f)",
						row.mode,
						row.dist,
						row.speed,
						now,
						old
					)
				)
				if row.dist >= 2 and row.dist <= 5 then
					expect.truthy(now >= 0.95, `{row.mode} touch at {row.dist}: weight {now} >= 0.95`)
				end
				expect.truthy(now >= old - 1e-9, `{row.mode} touch at {row.dist}: never below the old rule`)
			end
		end
	)

	test(
		"A-172 row 10: entry prediction (exact entry time, inside + approaching / receding, fallback)",
		function()
			local spheres = { { center = Vector3.new(0, 5, 0), radius = 4 } }
			local lead = 0.1
			-- straight in at 20 studs/s from 5 studs: enters at 1 stud = 0.05 s (depth is linear on a radial path)
			local t, p =
				ArmReach.predictEntry(Vector3.new(0, 5, -5), Vector3.new(0, 0, 20), 0, spheres, lead, 8)
			expect.near(t :: number, 0.05, 1e-9, "entry time")
			expect.vecNear(p :: Vector3, Vector3.new(0, 5, -4), 1e-6, "entry point")
			-- inside and coming deeper: tau 0 at the ball
			t, p = ArmReach.predictEntry(Vector3.new(0, 5, -3), Vector3.new(0, 0, 20), 0, spheres, lead, 8)
			expect.equal(t, 0, "inside, approaching -> 0")
			expect.vecNear(p :: Vector3, Vector3.new(0, 5, -3), 1e-9, "at the ball")
			-- inside and on its way out: nil
			t = ArmReach.predictEntry(Vector3.new(0, 5, 1), Vector3.new(0, 0, 20), 0, spheres, lead, 8)
			expect.equal(t, nil, "inside, receding -> nil")
			-- too far to enter within lead (needs 0.15 s)
			t = ArmReach.predictEntry(Vector3.new(0, 5, -7), Vector3.new(0, 0, 20), 0, spheres, lead, 8)
			expect.equal(t, nil, "no entry within lead")
			-- the nearer of two spheres wins
			local two = { spheres[1], { center = Vector3.new(0, 5, -2), radius = 1 } }
			t = ArmReach.predictEntry(Vector3.new(0, 5, -5), Vector3.new(0, 0, 20), 0, two, lead, 8)
			expect.near(
				t :: number,
				0.05,
				1e-9,
				"the big sphere is entered first (4 from 0, vs 1 from -2 at 0.1 s)"
			)
			-- preContact: no entry -> the closest-pass rule (T-161 row 6's pass 1 stud to the side, radius 5)
			local small = { { center = Vector3.new(0, 5, 0), radius = 0.2 } }
			t, p = ArmReach.preContact(
				Vector3.new(1, 5, -1),
				Vector3.new(0, 0, 20),
				0,
				small,
				Vector3.new(0, 5, 0),
				5,
				lead,
				8
			)
			expect.near(t :: number, 0.05, 1e-9, "fallback closest pass time")
			expect.vecNear(p :: Vector3, Vector3.new(1, 5, 0), 1e-6, "fallback closest pass point")
			-- the reach sphere = Soft x the straight arm + ball radius + Slack, per reaching arm
			local sp = pose("SetReady")
			local torso = ArmReach.torsoFrame(RigFK.rootCFrame("T062"), sp, RIG)
			local set = ArmReach.reachSpheres("Set", torso, sp, RIG, SOFT, BALL_R, 2.5)
			expect.equal(#set, 2, "both arms for a set")
			local arm = ArmReach.armLength("Left", RIG, sp.LeftWrist)
			expect.near(set[1].radius, arm * SOFT + BALL_R + 2.5, 1e-9, "radius formula")
			expect.vecNear(
				set[1].center,
				ArmReach.shoulderPos("Left", torso, RIG),
				1e-9,
				"centred on the shoulder"
			)
			expect.equal(
				#ArmReach.reachSpheres("Spike", torso, sp, RIG, SOFT, BALL_R, 2.5),
				1,
				"one arm for a spike"
			)
		end
	)

	test(
		"A-172 row 11: the lean knob (T-192: default 10, the human's pick; tips the Waist <= Lean x w toward the ball, inside §8) (m6: sign)",
		function()
			expect.equal(REACH.Lean, 10, "T-192: the human's pick with arm-reach")
			local root = RigFK.rootCFrame("T062")
			for _, c in
				{
					{ "Set", "SetReady" },
					{ "Receive", "Stance" },
					{ "Spike", "SpikeCocked" },
					{ "Block", "Block" },
				}
			do
				local mode, p = c[1] :: ArmReach.Mode, pose(c[2])
				local torso = ArmReach.torsoFrame(root, p, RIG)
				local function mid(q: PoseMath.Pose): Vector3
					local t = ArmReach.torsoFrame(root, q, RIG)
					local sum = Vector3.zero
					for _, side in ArmReach.Arms[mode] do
						sum += ArmReach.shoulderPos(side, t, RIG)
					end
					return sum / #ArmReach.Arms[mode]
				end
				for _, dir in
					{
						torso.LookVector + torso.RightVector,
						torso.LookVector - torso.RightVector,
						-torso.RightVector,
					}
				do
					local ball = mid(p) + dir.Unit * 4 + Vector3.yAxis * 0.5
					expect.equal(
						ArmReach.lean(mode, root, p, ball, RIG, 0, 1),
						p,
						`{mode}: Lean 0 -> the pose itself`
					)
					expect.equal(
						ArmReach.lean(mode, root, p, ball, RIG, 10, 0),
						p,
						`{mode}: w 0 -> the pose itself`
					)
					for _, w in { 0.5, 1 } do
						local q = ArmReach.lean(mode, root, p, ball, RIG, 10, w)
						local w0, w1 = p.Waist or {}, q.Waist :: PoseMath.JointPose
						local dp, dr = (w1.pitch or 0) - (w0.pitch or 0), (w1.roll or 0) - (w0.roll or 0)
						local amount = math.sqrt(dp * dp + dr * dr)
						expect.truthy(amount <= 10 * w + 1e-6, `{mode} w {w}: lean {amount} <= {10 * w}`)
						expect.truthy(amount > 0.5 * w, `{mode} w {w}: it leans ({amount})`)
						expect.truthy(
							(mid(q) - ball).Magnitude < (mid(p) - ball).Magnitude - 0.05,
							`{mode} w {w}: the shoulders come toward the ball`
						)
						expect.near(w1.yaw or 0, w0.yaw or 0, 1e-12, `{mode}: yaw kept`)
						local lim = PoseMath.Limits.Waist
						expect.truthy(
							w1.pitch :: number >= math.min(lim.pitch.min, w0.pitch or 0) - 1e-9,
							`{mode}: pitch in §8`
						)
						expect.truthy(
							w1.pitch :: number <= math.max(lim.pitch.max, w0.pitch or 0) + 1e-9,
							`{mode}: pitch in §8`
						)
						expect.truthy(
							w1.roll :: number >= math.min(lim.roll.min, w0.roll or 0) - 1e-9,
							`{mode}: roll in §8`
						)
						expect.truthy(
							w1.roll :: number <= math.max(lim.roll.max, w0.roll or 0) + 1e-9,
							`{mode}: roll in §8`
						)
						for name, jp in q do
							if name ~= "Waist" then
								expect.equal(jp, p[name], `{mode}: {name} shared`)
							end
						end
					end
				end
			end
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			for _, needle in
				{
					"ArmReach.preContact(",
					"ArmReach.reachSpheres(",
					'Tune.get("Anim.Reach.Slack")',
					'Tune.get("Anim.Reach.Lean")',
					"ArmReach.lean(",
				}
			do
				expect.truthy(string.find(src, needle, 1, true) ~= nil, `BodyAnimator uses {needle}`)
			end
		end
	)
	test(
		"R-209 item 1 row 12: a pose with a shoulder offset: shoulderPos, the reach clamp and the solved hand agree with FK",
		function()
			local OFF = { Left = Vector3.new(-0.15, -0.1, -0.12), Right = Vector3.new(0.15, -0.1, -0.12) }
			for _, name in { "Stance", "ReceiveContact", "SetReady" } do
				local base = pose(name)
				local p = table.clone(base)
				for _, side in { "Left", "Right" } do
					local j = table.clone(p[side .. "Shoulder"] or {})
					j.offset = (OFF :: any)[side]
					p[side .. "Shoulder"] = j
				end
				local torso = ArmReach.torsoFrame(RigFK.rootCFrame("T062"), p, RIG)
				local rig = RigFK.fk(p, false, "T062")
				for _, side in { "Left", "Right" } :: { ArmReach.Side } do
					-- the upper arm's own pivot (its child-side attachment) in the FK = the moved shoulder joint
					local pivot = rig[side .. "UpperArm"].cf * RIG.shoulder[side].a1
					local at = ArmReach.shoulderPos(side, torso, RIG, p)
					expect.vecNear(at, pivot, 0.01, `{name} {side}: shoulderPos = FK upper arm pivot`)
					expect.truthy(
						(at - ArmReach.shoulderPos(side, torso, RIG)).Magnitude > 0.1,
						`{name} {side}: the offset moves the joint`
					)
					-- no offset: with or without the pose is the same point (no behaviour change for today's poses)
					local plainTorso = ArmReach.torsoFrame(RigFK.rootCFrame("T062"), base, RIG)
					expect.vecNear(
						ArmReach.shoulderPos(side, plainTorso, RIG, base),
						ArmReach.shoulderPos(side, plainTorso, RIG),
						1e-9,
						`{name} {side}: no offset -> a0`
					)
					-- an out-of-reach target: the aim sits on the reach sphere around the MOVED shoulder, and the solved hand
					-- (ArmReach's chain) = the FK hand of the solved pose
					local maxReach = math.max(
						ArmReach.armLength(side, RIG, p[side .. "Wrist"]) * SOFT,
						(ArmReach.handPos(side, torso, p, RIG) - at).Magnitude
					)
					local target = at + Vector3.new(if side == "Right" then 1 else -1, 0.5, -2).Unit * 6
					local a, b, y, e, aimed = ArmReach.solve(side, torso, p, target, RIG, SOFT)
					expect.near(
						(aimed - at).Magnitude,
						maxReach,
						0.01,
						`{name} {side}: aim on the offset shoulder's reach sphere`
					)
					local solvedPose = withArm(p, side, a, b, y, e)
					local hand = ArmReach.handPos(side, torso, solvedPose, RIG)
					local fkHand = RigFK.fk(solvedPose, false, "T062")[side .. "Hand"].cf.Position
					expect.vecNear(hand, fkHand, 0.01, `{name} {side}: solved hand = FK hand`)
					expect.truthy((hand - aimed).Magnitude < 0.05, `{name} {side}: the hand reaches the aim`)
				end
				-- the reach spheres centre on the moved shoulders
				local spheres = ArmReach.reachSpheres("Receive", torso, p, RIG, SOFT, 1, 0)
				expect.vecNear(
					spheres[1].center,
					ArmReach.shoulderPos("Left", torso, RIG, p),
					1e-9,
					`{name}: sphere on the moved shoulder`
				)
			end
		end
	)
	test(
		"T-208 item 1 row 13: the rigid platform (one shared shoulder-pitch step): the joined shape is carried whole, the "
			.. "point is the nearest on its circle, never a split arm",
		function()
			local P = Config.Anim.ReceiveContact
			local PROX = P.Proximal :: number
			local function forearm(side: ArmReach.Side, torso: CFrame, p: PoseMath.Pose): Vector3
				local e, w = ArmReach.jointPos(side, torso, p, RIG)
				return (w - e).Unit
			end
			local function shape(torso: CFrame, p: PoseMath.Pose): (number, number)
				local spacing = (ArmReach.handPos("Left", torso, p, RIG) - ArmReach.handPos(
					"Right",
					torso,
					p,
					RIG
				)).Magnitude
				local v = math.deg(
					math.acos(math.clamp(forearm("Left", torso, p):Dot(forearm("Right", torso, p)), -1, 1))
				)
				return spacing, v
			end
			local zoneLeft = pose("Stance")
			zoneLeft.Waist =
				{ pitch = (zoneLeft.Waist or {}).pitch, roll = 30, yaw = (zoneLeft.Waist or {}).yaw }
			local offset = pose("Stance")
			for _, side in { "Left", "Right" } do
				local j = table.clone(offset[side .. "Shoulder"] or {})
				j.offset = Vector3.new(if side == "Right" then -0.13 else 0.13, 0.08, -0.35) -- RIG_SHOULDERS N2: forward, in, up
				offset[side .. "Shoulder"] = j
			end
			local cases: { { name: string, pose: PoseMath.Pose } } = {
				{ name = "Stance", pose = pose("Stance") },
				{ name = "ReceiveContact", pose = pose("ReceiveContact") },
				{ name = "Stance+WaistLeft roll 30", pose = zoneLeft },
				{ name = "Stance+N2 offsets", pose = offset },
			}
			local lim = PoseMath.ClinicalLimits.RightShoulder.pitch
			for _, c in cases do
				local p = c.pose
				local torso = ArmReach.torsoFrame(RigFK.rootCFrame("T062"), p, RIG)
				local p0 = ArmReach.platformPoint(torso, p, RIG, PROX)
				local spacing0, v0 = shape(torso, p)
				local n, onTarget, worstSpacing, worstV, splitOld, reach = 0, 0, 0, 0, 0, 0
				for ix = -6, 6 do
					for iy = -2, 2 do
						for iz = -2, 2 do
							local target = p0
								+ torso.RightVector * (ix * 0.5)
								+ Vector3.yAxis * (iy * 0.5)
								- torso.LookVector * (iz * 0.5)
							local solved, miss, d = ArmReach.solveRigidPlatform(torso, p, target, RIG, PROX)
							local out = p
							for _, side in { "Left", "Right" } :: { ArmReach.Side } do
								local q = solved[side]
								out = ArmReach.apply(out, side, q[1], q[2], q[3], q[4], 1)
							end
							local tag = `{c.name} ({ix}, {iy}, {iz})`
							-- the shape is carried whole: hand spacing, forearms' V, elbows, roll / yaw
							local spacing, v = shape(torso, out)
							worstSpacing = math.max(worstSpacing, math.abs(spacing - spacing0))
							worstV = math.max(worstV, math.abs(v - v0))
							expect.truthy(math.abs(spacing - spacing0) <= 0.01, `{tag}: hand spacing kept`)
							expect.truthy(math.abs(v - v0) <= 0.5, `{tag}: forearms' V kept ({v} vs {v0})`)
							for _, side in { "Left", "Right" } do
								local s0, s1 =
									p[side .. "Shoulder"] or {}, out[side .. "Shoulder"] :: PoseMath.JointPose
								local e0, e1 =
									p[side .. "Elbow"] or {}, out[side .. "Elbow"] :: PoseMath.JointPose
								expect.near(e1.pitch or 0, e0.pitch or 0, 1e-9, `{tag} {side}: elbow kept`)
								expect.near(s1.roll or 0, s0.roll or 0, 1e-9, `{tag} {side}: roll kept`)
								expect.near(s1.yaw or 0, s0.yaw or 0, 1e-9, `{tag} {side}: yaw kept`)
								-- one branch: both arms by the same step, inside §8; never on its three limits at once
								expect.near(
									(s1.pitch or 0) - (s0.pitch or 0),
									d,
									1e-9,
									`{tag} {side}: the shared step`
								)
								expect.truthy(
									s1.pitch :: number >= lim.min - 1e-9
										and s1.pitch :: number <= lim.max + 1e-9,
									`{tag} {side}: pitch in §8`
								)
								local onLimits = 0
								for axis, r in PoseMath.ClinicalLimits[side .. "Shoulder"] :: any do
									local x = (s1 :: any)[axis] or 0
									if math.abs(x - r.min) < 1e-6 or math.abs(x - r.max) < 1e-6 then
										onLimits += 1
									end
								end
								expect.truthy(onLimits < 3, `{tag} {side}: not on its three §8 limits`)
							end
							-- the nearest point of its circle: a 0.5-degree scan of the allowed steps never beats it
							local bestScan = math.huge
							for k = -500, 500 do
								local dd = k * 0.5
								local ok = true
								for _, side in { "Left", "Right" } do
									local pp = ((p[side .. "Shoulder"] or {}) :: any).pitch or 0
									if pp + dd < lim.min or pp + dd > lim.max then
										ok = false
									end
								end
								if ok then
									local q = p
									for _, side in { "Left", "Right" } :: { ArmReach.Side } do
										local s0 = (p[side .. "Shoulder"] or {}) :: any
										local e0 = (p[side .. "Elbow"] or {}) :: any
										q = ArmReach.apply(
											q,
											side,
											(s0.pitch or 0) + dd,
											s0.roll or 0,
											s0.yaw or 0,
											e0.pitch or 0,
											1
										)
									end
									bestScan = math.min(
										bestScan,
										(target - ArmReach.platformPoint(torso, q, RIG, PROX)).Magnitude
									)
								end
							end
							expect.truthy(
								miss <= bestScan + 1e-3,
								`{tag}: nearest on the circle ({miss} vs scan {bestScan})`
							)
							expect.truthy(
								miss <= (target - p0).Magnitude + 1e-5,
								`{tag}: never farther than the sheet ({miss} vs {(target - p0).Magnitude}, step {d})`
							)
							if miss <= 0.15 then
								onTarget += 1
								reach = math.max(reach, math.abs(ix * 0.5))
							end
							-- the per-hand solve it replaces splits the hands on the same target
							local old =
								ArmReach.solvePlatform(torso, p, target, RIG, SOFT, PROX, P.Passes :: number)
							local oq = p
							for _, side in { "Left", "Right" } :: { ArmReach.Side } do
								local q = old[side]
								oq = ArmReach.apply(oq, side, q[1], q[2], q[3], q[4], 1)
							end
							local os = shape(torso, oq)
							splitOld = math.max(splitOld, math.abs(os - spacing0))
							n += 1
						end
					end
				end
				-- a target ON the circle (the sheet point turned by a known allowed step) is met, and the step recovered
				for _, known in { -25, -10, 15, 40 } do
					local axis = torso.RightVector
					local pivot = ArmReach.shoulderPos("Right", torso, RIG, p)
					local target = pivot + CFrame.fromAxisAngle(axis, math.rad(known)) * (p0 - pivot)
					local _, miss, d = ArmReach.solveRigidPlatform(torso, p, target, RIG, PROX)
					expect.truthy(miss <= 1e-3, `{c.name}: on-circle target {known} met ({miss})`)
					expect.near(d, known, 0.01, `{c.name}: step {known} recovered`)
				end
				print(
					string.format(
						"[T-208] %-26s spacing %.3f, forearms' V %.1f deg: %d targets, worst spacing change %.4f, V change %.3f; "
							.. "on target (<= 0.15) %d, widest on-target side %.1f; per-hand solve's worst spacing change %.3f",
						c.name,
						spacing0,
						v0,
						n,
						worstSpacing,
						worstV,
						onTarget,
						reach,
						splitOld
					)
				)
				expect.truthy(
					splitOld > 0.15,
					`{c.name}: the per-hand solve splits the hands (the bug this replaces)`
				)
			end
		end
	)
	test(
		"R-211 row 13b: the rigid step is exact only while both shoulder pivots sit on one torso-X line: pivotSkew reports "
			.. "it, and an asymmetric shoulder offset bends the hand difference by 2 sin(step / 2) x skew",
		function()
			local PROX = Config.Anim.ReceiveContact.Proximal :: number
			local function withOffsets(left: Vector3, right: Vector3): PoseMath.Pose
				local p = pose("Stance")
				for side, off in { Left = left, Right = right } do
					local j = table.clone(p[side .. "Shoulder"] or {})
					j.offset = off
					p[side .. "Shoulder"] = j
				end
				return p
			end
			local function handDiff(torso: CFrame, p: PoseMath.Pose): Vector3
				return ArmReach.handPos("Left", torso, p, RIG) - ArmReach.handPos("Right", torso, p, RIG)
			end
			local zoneLeft = pose("Stance")
			zoneLeft.Waist =
				{ pitch = (zoneLeft.Waist or {}).pitch, roll = 30, yaw = (zoneLeft.Waist or {}).yaw }
			local cases: { { name: string, pose: PoseMath.Pose, skew: number } } = {
				-- the documented limit: one shoulder up 0.1, the other down 0.1 (N3's "shoulder-line tilt by offsets")
				{
					name = "Y +0.1 / -0.1",
					pose = withOffsets(Vector3.new(0, 0.1, 0), Vector3.new(0, -0.1, 0)),
					skew = 0.2,
				},
				{
					name = "Z -0.1 / +0.1",
					pose = withOffsets(Vector3.new(0, 0, -0.1), Vector3.new(0, 0, 0.1)),
					skew = 0.2,
				},
				-- the safe ones: the rest rig, N2's mirror-symmetric protraction / shrug, the trunk's roll
				{ name = "Stance", pose = pose("Stance"), skew = 0 },
				{ name = "ReceiveContact", pose = pose("ReceiveContact"), skew = 0 },
				{
					name = "N2 offsets",
					pose = withOffsets(Vector3.new(0.13, 0.08, -0.35), Vector3.new(-0.13, 0.08, -0.35)),
					skew = 0,
				},
				{ name = "WaistLeft roll 30", pose = zoneLeft, skew = 0 },
			}
			for _, c in cases do
				local p = c.pose
				local torso = ArmReach.torsoFrame(RigFK.rootCFrame("T062"), p, RIG)
				local skew = ArmReach.pivotSkew(torso, p, RIG)
				expect.near(skew, c.skew, 1e-3, `{c.name}: pivotSkew`)
				expect.truthy(
					(skew <= ArmReach.SkewWarn) == (c.skew == 0),
					`{c.name}: SkewWarn splits safe / bent`
				)
				local p0 = ArmReach.platformPoint(torso, p, RIG, PROX)
				local d0 = handDiff(torso, p)
				local axis = torso.RightVector
				local worstErr, worstDrift, worstStep = 0, 0, 0
				for iy = -4, 4 do
					for iz = -4, 4 do
						local target = p0 + Vector3.yAxis * (iy * 0.5) - torso.LookVector * (iz * 0.5)
						local _, _, d, out, reported =
							ArmReach.solveRigidPlatform(torso, p, target, RIG, PROX)
						expect.near(
							reported,
							skew,
							1e-9,
							`{c.name} ({iy}, {iz}): solveRigidPlatform reports the skew`
						)
						-- what a rigid carry would give vs what the per-pivot turn gives
						local carried = CFrame.fromAxisAngle(axis, math.rad(d)) * d0
						local drift = (handDiff(torso, out) - carried).Magnitude
						local want = 2 * math.abs(math.sin(math.rad(d) / 2)) * skew
						expect.near(
							drift,
							want,
							1e-3,
							`{c.name} ({iy}, {iz}) step {d}: drift = 2 sin(step / 2) skew`
						)
						worstErr = math.max(worstErr, math.abs(drift - want))
						if drift > worstDrift then
							worstDrift, worstStep = drift, d
						end
					end
				end
				print(
					string.format(
						"[R-211] %-18s skew %.4f: worst hand-difference drift %.3f at step %.1f deg (|drift - 2 sin(step/2) skew| <= %.1e)",
						c.name,
						skew,
						worstDrift,
						worstStep,
						worstErr
					)
				)
				if c.skew > 0 then
					expect.truthy(
						math.abs(worstStep) >= 40 and worstDrift >= 0.13,
						`{c.name}: the bent case is seen at a real step ({worstDrift} at {worstStep})`
					)
				else
					expect.truthy(worstDrift <= 1e-3, `{c.name}: no drift ({worstDrift})`)
				end
			end
		end
	)
	test(
		"T-208 item 3 row 15: the hips go where the rigid platform needs them (per-axis caps, the shoulders aim first, "
			.. "never worse than the shoulders alone, the shape intact)",
		function()
			local P = Config.Anim.ReceiveContact
			local PROX = P.Proximal :: number
			local root = RigFK.rootCFrame("T062")
			local free = { side = 100, back = 100, fore = 100, down = 100, up = 100 }
			local game = {
				side = P.Travel + P.HipShift,
				back = P.HipBack,
				fore = P.ForeHips,
				down = P.DropMax,
				up = P.HipUp,
			}
			local function spacing(torso: CFrame, p: PoseMath.Pose): number
				return (ArmReach.handPos("Left", torso, p, RIG) - ArmReach.handPos("Right", torso, p, RIG)).Magnitude
			end
			for _, name in { "Stance", "ReceiveContact" } do
				local p = pose(name)
				local torso = ArmReach.torsoFrame(root, p, RIG)
				local p0 = ArmReach.platformPoint(torso, p, RIG, PROX)
				local spacing0 = spacing(torso, p)
				local n, freeHit, gameHit, alone, worstFree = 0, 0, 0, 0, 0
				for ix = -8, 8 do
					for iy = -2, 2 do
						for iz = -2, 2 do
							local target = p0
								+ root.RightVector * (ix * 0.5)
								+ Vector3.yAxis * (iy * 0.5)
								- root.LookVector * (iz * 0.5)
							local tag = `{name} ({ix}, {iy}, {iz})`
							n += 1
							local _, m0 = ArmReach.solveRigidPlatform(torso, p, target, RIG, PROX)
							if m0 <= 0.15 then
								alone += 1
							end
							-- no cap binds: one translation lands the platform exactly
							local _, _, mFree =
								ArmReach.hipsForRigidPlatform(torso, p, target, RIG, PROX, root, free)
							worstFree = math.max(worstFree, mFree)
							if mFree <= 2e-3 then
								freeHit += 1
							end
							-- the game's caps
							local shift, _, miss, _, out =
								ArmReach.hipsForRigidPlatform(torso, p, target, RIG, PROX, root, game)
							if miss <= 0.15 then
								gameHit += 1
							end
							expect.truthy(
								math.abs(shift.X) <= game.side + 1e-5
									and shift.Y >= -game.down - 1e-5
									and shift.Y <= game.up + 1e-5
									and shift.Z >= -game.fore - 1e-5
									and shift.Z <= game.back + 1e-5,
								`{tag}: shift inside the caps ({shift})`
							)
							expect.truthy(
								miss <= m0 + 1e-5,
								`{tag}: never worse than the shoulders alone ({miss} vs {m0})`
							)
							local moved = torso + root.Rotation * shift
							local fk = (target - ArmReach.platformPoint(moved, out, RIG, PROX)).Magnitude
							expect.near(fk, miss, 1e-4, `{tag}: the miss is the FK miss at the shifted torso`)
							expect.near(spacing(moved, out), spacing0, 0.01, `{tag}: hand spacing kept`)
							for _, side in { "Left", "Right" } do
								local e0, e1 =
									p[side .. "Elbow"] or {}, out[side .. "Elbow"] :: PoseMath.JointPose
								expect.near(e1.pitch or 0, e0.pitch or 0, 1e-9, `{tag} {side}: elbow kept`)
							end
							-- the sideways reach is the hips' (the shoulder step turns about the shoulder line only)
							if iy == 0 and iz == 0 then
								expect.near(
									shift.X,
									ix * 0.5,
									0.02,
									`{tag}: the hips take the sideways reach`
								)
							end
						end
					end
				end
				print(
					string.format(
						"[T-208] %s: platform on target (<= 0.15) shoulders alone %d / %d, + hips (game caps) %d / %d; "
							.. "free caps exact %d / %d (worst %.4f)",
						name,
						alone,
						n,
						gameHit,
						n,
						freeHit,
						n,
						worstFree
					)
				)
				expect.equal(freeHit, n, `{name}: with no cap binding every target is met exactly`)
				expect.truthy(gameHit > alone * 10, `{name}: the hips multiply the reach`)
			end
			-- the sweet spot itself: where do the hips go
			for _, name in { "Stance", "ReceiveContact" } do
				local p = pose(name)
				local torso = ArmReach.torsoFrame(root, p, RIG)
				local sweet = root * Vector3.new(0, P.Up, -P.Forward)
				local shift, _, miss, step =
					ArmReach.hipsForRigidPlatform(torso, p, sweet, RIG, PROX, root, game)
				print(
					string.format(
						"[T-208] %s at the sweet spot: hips (%.3f, %.3f, %.3f), shoulder step %+.1f deg, miss %.3f",
						name,
						shift.X,
						shift.Y,
						shift.Z,
						step,
						miss
					)
				)
				expect.truthy(miss <= 0.15, `{name}: the sweet spot is met`)
				-- the addendum's "back, even at the sweet spot" (the target sits 0.67-1.05 from the shoulder)
				expect.truthy(shift.Z > 0.3, `{name}: the hips go back at the sweet spot ({shift.Z})`)
			end
		end
	)
	test(
		"T-208 item 2 (first step) row 14: the sign of today's WaistLeft roll +30: which shoulder it lowers",
		function()
			local base = pose("Stance")
			local zone = Config.Anim.ReceiveContact.ZoneKeys.WaistLeft.Waist.roll :: number
			local tilted = pose("Stance")
			tilted.Waist = { pitch = (base.Waist or {}).pitch, roll = zone, yaw = (base.Waist or {}).yaw }
			local root = RigFK.rootCFrame("T062")
			local t0, t1 = ArmReach.torsoFrame(root, base, RIG), ArmReach.torsoFrame(root, tilted, RIG)
			local dl = ArmReach.shoulderPos("Left", t1, RIG, tilted).Y
				- ArmReach.shoulderPos("Left", t0, RIG, base).Y
			local dr = ArmReach.shoulderPos("Right", t1, RIG, tilted).Y
				- ArmReach.shoulderPos("Right", t0, RIG, base).Y
			print(
				string.format(
					"[T-208] WaistLeft roll %+d: left shoulder %+.3f, right shoulder %+.3f (Y)",
					zone,
					dl,
					dr
				)
			)
			-- found: it LOWERS the ball-side (left) shoulder - the lean toward the ball, not the real tilt (out-of-reach
			-- report §5.1). T-208 item 2 flips it to "ball-side up" with the hips taking the reach (item 3).
			expect.truthy(dl < -0.1 and dr > 0.1, "WaistLeft lowers the left (ball-side) shoulder")
		end
	)
	test(
		"T-208 part A row 16: rigidReceive = hips (capped, rate-limited, scaled by w) over planted feet, then the shared step",
		function()
			local P = Config.Anim.ReceiveContact :: any
			local PROX = P.Proximal :: number
			local root = RigFK.rootCFrame("T062")
			local legs = {
				hipHalfWidth = 0.5,
				thigh = 0.863,
				shin = 0.9725,
				reach = Config.Anim.FootPin.Reach :: number,
			}
			local caps =
				{ side = P.HipShift, back = P.HipBack, fore = P.ForeHips, down = P.DropMax, up = P.HipUp }
			local p = pose("Stance")
			local torso = ArmReach.torsoFrame(root, p, RIG)
			local p0 = ArmReach.platformPoint(torso, p, RIG, PROX)
			local function ankles(q: PoseMath.Pose): any
				return PoseMath.anklePoints(q, legs.hipHalfWidth, legs.thigh, legs.shin)
			end
			-- a zero shift returns the pose itself
			expect.equal(ArmReach.hipsShifted(p, Vector3.zero, legs), p, "zero shift: the pose itself")
			-- a target 0.3 to the right: the hips take it (full weight), the feet stay
			local target = p0 + root.RightVector * 0.3
			local body, solved, info = ArmReach.rigidReceive(root, p, target, RIG, PROX, caps, legs, 1)
			expect.near(info.shift.X, 0.3, 0.02, "the hips take the sideways reach")
			expect.truthy(info.miss <= 0.02, `the platform lands ({info.miss})`)
			local a0, a1 = ankles(p), ankles(body)
			for _, side in { "Left", "Right" } do
				expect.truthy((a1[side] - a0[side]).Magnitude <= 0.03, `{side} ankle stays`)
			end
			expect.near(
				solved.Left[1] - solved.Right[1],
				((p.LeftShoulder or {}).pitch or 0) - ((p.RightShoulder or {}).pitch or 0),
				1e-9,
				"one shared step"
			)
			-- 0.8 over planted feet: the full shift would drop the Root (the legs can't stand under it) and lower the
			-- platform; the kept fraction misses less than the whole shift would, and the total drop stays in caps.down
			local wide = p0 + root.RightVector * 0.8
			local wBody, _, wInfo = ArmReach.rigidReceive(root, p, wide, RIG, PROX, caps, legs, 1)
			local whole = ArmReach.hipsShifted(
				p,
				ArmReach.hipsForRigidPlatform(torso, p, wide, RIG, PROX, root, caps),
				legs
			)
			local _, mWhole =
				ArmReach.solveRigidPlatform(ArmReach.torsoFrame(root, whole, RIG), whole, wide, RIG, PROX)
			print(
				string.format(
					"[T-208 part A] 0.8 sideways over planted feet: kept shift %.2f, miss %.3f (whole shift: miss %.3f)",
					wInfo.shift.X,
					wInfo.miss,
					mWhole
				)
			)
			expect.truthy(wInfo.miss < mWhole - 0.05, "the kept fraction misses less than the whole shift")
			local drop = ((p.Root or {}).offset or Vector3.zero).Y
				- ((wBody.Root or {}).offset or Vector3.zero).Y
			expect.truthy(drop <= caps.down + 1e-4, `total drop {drop} inside caps.down`)
			-- weight scales the hips
			local _, _, half = ArmReach.rigidReceive(root, p, target, RIG, PROX, caps, legs, 0.5)
			expect.near(half.shift.X, info.shift.X * 0.5, 1e-6, "w 0.5: half the shift")
			-- the rate limit: from zero at most maxMove
			local _, _, lim =
				ArmReach.rigidReceive(root, p, target, RIG, PROX, caps, legs, 1, Vector3.zero, 0.2)
			-- A-217 item 3 (b): the final Root offset moves at most maxMove (bisection: within 2^-10 of it)
			local movedR = (lim.root - ((p.Root or {}).offset or Vector3.zero)).Magnitude
			expect.truthy(movedR <= 0.2 + 1e-9 and movedR >= 0.2 - 0.002, `maxMove 0.2 from zero ({movedR})`)
			local _, _, held =
				ArmReach.rigidReceive(root, p, target, RIG, PROX, caps, legs, 1, Vector3.new(0.3, 0, 0), 0)
			expect.near(
				(held.shift - Vector3.new(0.3, 0, 0)).Magnitude,
				0,
				1e-9,
				"maxMove 0 (a throttled frame) holds"
			)
			-- the caps bind
			local far = p0 + root.RightVector * 3
			local _, _, capped = ArmReach.rigidReceive(root, p, far, RIG, PROX, caps, legs, 1)
			expect.truthy(math.abs(capped.shift.X) <= caps.side + 1e-5, "side cap")
			expect.truthy(capped.miss > 1.5, "past the cap the shape stops short (the gap shows)")
			-- NaN weight: nothing moves
			local _, _, nan = ArmReach.rigidReceive(root, p, target, RIG, PROX, caps, legs, 0 / 0)
			expect.near(nan.shift.Magnitude, 0, 1e-9, "NaN weight: no shift")
		end
	)
end
