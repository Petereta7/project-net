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
							expect.truthy(
								after <= before + 1e-6,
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
		"T-161 row 8: BodyAnimator runs the reach layer only behind Anim.ArmReach (default 0) (m4)",
		function()
			expect.equal(Config.Anim.ArmReach, 0, "off until the Studio captures pass")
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
end
