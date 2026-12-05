--!strict
-- T-202 part 1 (Coder A): the receive-contact maths (shared/ReceiveContact; RECEIVE_CONTACT.md §4.2). Pure, not wired
-- yet (part 2 = BodyAnimator: zone keys, platform IK on the forearms, contact key on time, recoil after the IK). Client
-- presentation only: the hash doesn't move.
-- Rows:
--   1. the sweet spot is BallPhysicsEditor.RootOffset.Receive's point (Forward ahead, Up above) and turns with the root;
--   2. predict: straight / lob / spiked balls at 30 / 60 / 144 fps frame starts: tc within 1 ms of the true closest
--      approach (a dense brute force), pc on the path; a given box-skin entry wins, earlier or later (R-207), unless it
--      is outside [now, now + Horizon]; a ball that never comes within PredictRadius gives nil;
--   3. the pc spring: a fresh state starts at its goal; a 5-stud step closes without overshoot, never faster than MaxSpeed
--      (movement <= MaxSpeed x dt every frame at 30 / 60 / 144), within 0.4 s; a goal jump > Repick flags a re-pick,
--      <= Repick doesn't; dt 0 holds;
--   4. the reach budget, on >= 405 contact points across the receive box (the box skin at 1x, the ball's radius out,
--      plus a dense interior grid): the layers fill in order (each later one only after the earlier is full), each
--      within its cap, shares + miss = the reach; the cheat never exceeds CheatMax; wherever the budget covers the
--      reach the miss is 0; the coverage is printed;
--   5. zone weights: nine weights in [0, 1] summing to 1 over a grid; WaistCentre alone at the sweet spot height /
--      centre; the four corners alone at the extremes; the right side weight never falls as the side grows;
--   6. zone re-pick blend: `from` at 0, `to` at Inertia, sums 1 between;
--   7. hip rate limit: <= HipSpeed x dt per frame, lands on the goal;
--   8. platform IK weight: 0 until tc - IkLead, full at tc - IkFull and held through tc + one frame (30 / 60 / 144),
--      0 by tc + frame + IkRelease, rising then falling;
--   9. spine lean: <= MaxLean, 0 before tc - LeanLead, by the spine's share;
--  10. step limit: <= FrameCap a frame at 30 / 60 / 144; 6 at 60 fps, 12 in the last LastWindow;
--  11. platform: n bisects -vIn and vOut; within 20 deg of the outgoing path for every receive turn <= 40 deg; a dig tips
--      it up by DigBias; the target sits on the ball's surface; the platform never sits past the ball from the body;
--  12. forearmPoint: Proximal up each forearm from the wrist, midway between the arms (not the hands);
--  13. cheat (R-206, seconds): at 30 / 60 / 144 fps frame starts, on the first frame with t >= tc a 0.3-stud gap has
--      <= 0.1 left; the ease at tc - CheatLead / 2 is 0.5 (+- one frame's share on the frame grid); nothing before
--      tc - CheatLead; a bigger gap is capped at CheatMax with the vertical part first;
--  14. decay after the touch (R-206, seconds): at 30 / 60 / 144 the sideways part is 0 by since = SideTime and the along
--      part at since = 0.1 s is 0.85 ^ 6 (+- 1e-6) at all three;
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m1) budget takes the hips before the lunge: row 4 fails.
--   (m2) spring without the speed cap: row 3 fails.
--   (m3) ikWeight holds only to tc (no frame): row 8 fails.
--   (m4) forearmPoint on the wrists (proximal ignored): row 12 fails.
--   (m5) cheat without the vertical preference (uniform scale): row 13 fails.
--   (m6) platform without the body-side clamp: row 11 fails.
--   (m7) the dig bias tipping down: row 11 fails.
--   (m8) predict ignores the entry time: row 2 fails.
-- T-202 part 2a (the wiring's pure pieces; ArmReach.solvePlatform, ReceiveContact.frame / gate / passDir / limitAngles):
--  15. passDir: unit, along the facing, rising atan(PassRise); gate: 1 within the whole budget, 0 at PredictRadius and
--      past it, never rising with the miss, 0 for NaN / inf;
--  16. limitAngles: every angle within cap of the last frame's, a nil last frame passes the solve through, a held target
--      is reached;
--  17. frame on a drawn path at 30 / 60 / 144 fps: weight 0 before tc - IkLead, 1 from tc - IkFull through tc + one
--      frame, 0 by tc + frame + IkRelease even though the ball passes untouched (the contact is kept, not re-predicted at
--      "now"); the target sits on the smoothed ball's surface (radius along -n); a ball first seen already leaving and a
--      ball past PredictRadius give nil;
--  18. the forearm platform on >= 405 contact points round the sweet spot (a 13 x 9 x 5 grid, Stance pose, T062 rig):
--      wherever the arms can put the platform point on the target (a 6-pass solve's miss <= 0.05) the wired Passes (5) solve
--      lands it within 0.15 stud; the platform point, not the hands, is what lands; coverage is printed;
--  19. on time at 30 / 60 / 144 fps: 27 balls through the reachable grid, driven frame by frame as BodyAnimator does
--      (frame -> solvePlatform warm-started -> limitAngles by stepLimit -> apply at w): on the contact frame the platform
--      point is within 0.15 of the target at weight 1, and no arm angle moved more than FrameCap in a frame;
--  20. the wiring (source): BodyAnimator runs the receive layer from the drawn path at the drawn ball's server time
--      (GetBallTimes), skips it on EvaluationThrottled, solves the platform before applying the arms, keeps the target
--      through the touch, the replay passes no path, and Anim.ReceiveContact.On is listed in TuneList.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m9) solvePlatform aims the hands at the target (no platform offset): rows 18 and 19 fail.
--   (m10) limitAngles uncapped: row 16 fails.
--   (m11) frame re-predicts a passed ball at "now" (no kept contact): row 17 fails.
--   (m12) frame without the reach gate: row 17 fails (the far ball).
--   (m13) BodyAnimator without the EvaluationThrottled skip: row 20 fails.
-- R-207 / R-206 (Coder A):
--  21. a flat ball whose closest approach to the sweet spot lies outside TouchMath's receive box (the server's sweep:
--      receiveSweepFraction, ball radius, no tolerance) and whose box entry comes later: with the entry given, tc = the
--      entry at 30 / 60 / 144 fps frame starts (the pose lands on the touch, not before it).
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m14) predict back to `entryT < tc` (an entry wins only when earlier): rows 2 and 21 fail.
--   (m15) decay reads its argument as a frame count (AlongDecay ^ since, sideways over 3): row 14 fails.
--   (m16) cheat full only at tc + CheatLead (the ease window one lead late): row 13 fails.
--   (m17) cheat without the ease (full from tc - CheatLead): row 13 fails (0.5 midway).

local ArmReach = require("../src/shared/ArmReach")
local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local fs = require("@lune/fs")
local ReceiveContact = require("../src/shared/ReceiveContact")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local P: ReceiveContact.Params = Config.Anim.ReceiveContact
local R = Config.Ball.Diameter / 2
local G = Config.Ball.Gravity
local FPS = { 30, 60, 144 }
local ROOT = CFrame.lookAt(Vector3.new(-20, 3, 0), Vector3.new(-10, 3, 0)) -- side A, facing the net (+X)
local T0 = 1000

local function flatDot(a: Vector3, b: Vector3): number
	local f = Vector3.new(b.X, 0, b.Z).Unit
	return a.X * f.X + a.Z * f.Z
end

local function angle(a: Vector3, b: Vector3): number
	return math.deg(math.acos(math.clamp(a.Unit:Dot(b.Unit), -1, 1)))
end

-- a path that passes through `at` at time T0 + 0.6 with velocity `v` there
local function pathThrough(at: Vector3, v: Vector3): Trajectory.Trajectory
	local dt = 0.6
	local v0 = v + Vector3.new(0, G * dt, 0)
	local p0 = at - v0 * dt + Vector3.new(0, 0.5 * G * dt * dt, 0)
	return Trajectory.new(p0, v0, T0, nil, G, 0)
end

local BALLS = {
	{ name = "straight", v = Vector3.new(-40, -2, 1) },
	{ name = "lob", v = Vector3.new(-15, -20, 3) },
	{ name = "spike", v = Vector3.new(-70, -35, -5) },
}

return function(test)
	test("row 1: the sweet spot is RootOffset.Receive's point and turns with the root", function()
		local ro = Config.BallPhysicsEditor.RootOffset.Receive
		expect.equal(P.Forward, ro.Back, "Forward = RootOffset.Receive.Back")
		expect.equal(P.Up, ro.Down, "Up = RootOffset.Receive.Down")
		expect.vecNear(ReceiveContact.sweetSpot(ROOT, P), Vector3.new(-20 + 1.4, 3.2, 0), 1e-5, "facing +X")
		local turned = ROOT * CFrame.Angles(0, math.rad(90), 0)
		local s = ReceiveContact.sweetSpot(turned, P)
		expect.near((s - Vector3.new(-20, 3.2, 0)).Magnitude, 1.4, 1e-5, "1.4 ahead after a turn")
		expect.near(flatDot(s - turned.Position, turned.LookVector), 1.4, 1e-5, "along the new facing")
	end)

	test("row 2: predict finds the closest approach (30 / 60 / 144), a given entry wins (R-207)", function()
		local sweet = ReceiveContact.sweetSpot(ROOT, P)
		for _, ball in BALLS do
			local traj = pathThrough(sweet + Vector3.new(0, 0.6, 0.3), ball.v)
			-- brute force truth
			local bestT, best = T0, math.huge
			for i = 0, 120000 do
				local t = T0 + i * 1e-5
				local d = (Trajectory.positionAt(traj, t) - sweet).Magnitude
				if d < best then
					bestT, best = t, d
				end
			end
			for _, fps in FPS do
				local now = T0 + math.floor(0.25 * fps) / fps
				local c = ReceiveContact.predict(traj, now, sweet, P)
				expect.truthy(c ~= nil, `{ball.name} @ {fps}: a contact`)
				local cc = c :: ReceiveContact.Contact
				expect.near(cc.tc, bestT, 1e-3, `{ball.name} @ {fps}: tc`)
				expect.near(cc.miss, best, 1e-3, `{ball.name} @ {fps}: miss`)
				expect.vecNear(
					cc.pc,
					Trajectory.positionAt(traj, cc.tc),
					1e-4,
					`{ball.name} @ {fps}: pc on the path`
				)
				local early =
					ReceiveContact.predict(traj, now, sweet, P, bestT - 0.05) :: ReceiveContact.Contact
				expect.near(early.tc, bestT - 0.05, 1e-9, `{ball.name} @ {fps}: an earlier entry wins`)
				local late =
					ReceiveContact.predict(traj, now, sweet, P, bestT + 0.05) :: ReceiveContact.Contact
				expect.near(
					late.tc,
					bestT + 0.05,
					1e-9,
					`{ball.name} @ {fps}: a later entry wins too (R-207)`
				)
				local outside =
					ReceiveContact.predict(traj, now, sweet, P, now + P.Horizon + 0.1) :: ReceiveContact.Contact
				expect.near(
					outside.tc,
					bestT,
					1e-3,
					`{ball.name} @ {fps}: an entry past the horizon is ignored`
				)
				local before =
					ReceiveContact.predict(traj, now, sweet, P, now - 0.01) :: ReceiveContact.Contact
				expect.near(before.tc, bestT, 1e-3, `{ball.name} @ {fps}: an entry before now is ignored`)
			end
		end
		local far = pathThrough(sweet + Vector3.new(0, 0, 9), Vector3.new(-40, -2, 0))
		expect.equal(ReceiveContact.predict(far, T0, sweet, P), nil, "a ball 9 studs to the side: no contact")
	end)

	test("row 3: the pc spring closes without overshoot, under its speed cap; re-pick on a jump", function()
		local start = Vector3.new(0, 0, 0)
		local fresh = ReceiveContact.spring(nil, start, 1 / 60, P)
		expect.vecNear(fresh.pos, start, 0, "fresh at the goal")
		for _, fps in FPS do
			local dt = 1 / fps
			local s = fresh
			local goal = Vector3.new(0, 0, 5) -- far enough that the cap binds (the free spring peaks ~64 studs/s)
			local prevZ, closedAt = 0, nil :: number?
			for f = 1, fps do
				local before = s.pos
				s = ReceiveContact.spring(s, goal, dt, P)
				local moved = (s.pos - before).Magnitude
				expect.truthy(moved <= P.MaxSpeed * dt + 1e-6, `@{fps} frame {f}: moved {moved}`)
				expect.truthy(s.pos.Z <= 5 + 1e-6, `@{fps} frame {f}: no overshoot ({s.pos.Z})`)
				expect.truthy(s.pos.Z >= prevZ - 1e-9, `@{fps} frame {f}: monotone`)
				prevZ = s.pos.Z
				if not closedAt and (goal - s.pos).Magnitude < 0.02 then
					closedAt = f * dt
				end
			end
			expect.truthy(
				closedAt ~= nil and (closedAt :: number) <= 0.4,
				`@{fps}: closed by 0.4 s ({closedAt})`
			)
		end
		local s = ReceiveContact.spring(fresh, Vector3.new(0, 0, 1.4), 1 / 60, P)
		expect.equal(s.repicked, false, "a 1.4-stud goal move: no re-pick")
		s = ReceiveContact.spring(s, Vector3.new(0, 0, 1.4 + 1.6), 1 / 60, P)
		expect.equal(s.repicked, true, "a 1.6-stud goal jump: re-pick")
		local held = ReceiveContact.spring(s, Vector3.new(5, 5, 5), 0, P)
		expect.vecNear(held.pos, s.pos, 0, "dt 0 holds")
	end)

	test("row 4: the reach budget over >= 405 points across the receive box", function()
		local box, size = TouchMath.receiveBox(ROOT, 1)
		local sweet = ReceiveContact.sweetSpot(ROOT, P)
		local points: { Vector3 } = {}
		local h = size / 2 + Vector3.new(R, R, R)
		-- the skin (the ball's centre at the touch of a buffered press / bot): 6 faces x 9 x 9
		local n = 9
		for i = 0, n - 1 do
			for j = 0, n - 1 do
				local a, b = -1 + 2 * i / (n - 1), -1 + 2 * j / (n - 1)
				for _, l in
					{
						Vector3.new(h.X, a * h.Y, b * h.Z),
						Vector3.new(-h.X, a * h.Y, b * h.Z),
						Vector3.new(a * h.X, h.Y, b * h.Z),
						Vector3.new(a * h.X, -h.Y, b * h.Z),
						Vector3.new(a * h.X, b * h.Y, h.Z),
						Vector3.new(a * h.X, b * h.Y, -h.Z),
					}
				do
					table.insert(points, box * l)
				end
			end
		end
		-- the interior (the ball's centre at a well-timed press)
		for i = 0, 8 do
			for j = 0, 2 do
				for k = 0, 8 do
					local l = Vector3.new(-1 + i / 4, -1 + j, -1 + k / 4) * (size / 2)
					table.insert(points, box * l)
				end
			end
		end
		expect.truthy(#points >= 405, `{#points} points`)
		local caps = { P.LungeReach, P.HipShift, ReceiveContact.leanReach(P), P.SlideMax, P.CheatMax }
		local total = 0
		for _, c in caps do
			total += c
		end
		local covered = 0
		for _, pt in points do
			local d = ROOT:VectorToObjectSpace(pt - sweet)
			local b = ReceiveContact.budget(d, P)
			local shares = {
				b.lunge.Magnitude,
				b.hips.Magnitude,
				b.spine.Magnitude,
				b.slide.Magnitude,
				b.cheat.Magnitude,
			}
			local reach = Vector3.new(d.X, 0, d.Z).Magnitude
			local sum = b.miss
			for i, s in shares do
				expect.truthy(s <= caps[i] + 1e-6, `share {i} within its cap at {pt}`)
				if i > 1 and s > 1e-9 then
					expect.near(
						shares[i - 1],
						caps[i - 1],
						1e-6,
						`layer {i} only after layer {i - 1} is full at {pt}`
					)
				end
				sum += s
			end
			expect.near(sum, reach, 1e-5, `shares + miss = reach at {pt}`)
			expect.truthy(b.cheat.Magnitude <= P.CheatMax + 1e-9, "cheat <= CheatMax")
			if reach <= total then
				expect.near(b.miss, 0, 1e-6, `covered: no miss at {pt}`)
			end
			if b.miss <= 1e-6 then
				covered += 1
			end
		end
		print(
			string.format(
				"[ReceiveContact] budget %.2f studs (lunge %.1f + hips %.1f + lean %.2f + slide %.1f + cheat %.1f): %d of %d box points covered (%.0f %%)",
				total,
				caps[1],
				caps[2],
				caps[3],
				caps[4],
				caps[5],
				covered,
				#points,
				100 * covered / #points
			)
		)
	end)

	test("row 5: zone weights partition 1, the right corners at the extremes", function()
		for s = -1.2, 1.2, 0.1 do
			for y = -2.5, 3, 0.25 do
				local w = ReceiveContact.zoneWeights(s, y, P)
				local sum, count = 0, 0
				for _, v in w do
					expect.truthy(v >= -1e-12 and v <= 1 + 1e-12, "weight in [0, 1]")
					sum += v
					count += 1
				end
				expect.equal(count, 9, "nine zones")
				expect.near(sum, 1, 1e-9, `sum at side {s} height {y}`)
			end
		end
		expect.near(
			ReceiveContact.zoneWeights(0, P.WaistY, P).WaistCentre,
			1,
			1e-12,
			"the sweet spot: WaistCentre"
		)
		expect.near(ReceiveContact.zoneWeights(-1, P.LowY, P).LowLeft, 1, 1e-12, "LowLeft")
		expect.near(ReceiveContact.zoneWeights(1, P.LowY - 3, P).LowRight, 1, 1e-12, "LowRight (clamped)")
		expect.near(ReceiveContact.zoneWeights(-2, P.HighY, P).HighLeft, 1, 1e-12, "HighLeft (clamped)")
		expect.near(ReceiveContact.zoneWeights(1, P.HighY + 1, P).HighRight, 1, 1e-12, "HighRight")
		expect.near(ReceiveContact.zoneWeights(0 / 0, 0 / 0, P).WaistCentre, 1, 1e-12, "NaN -> WaistCentre")
		local prev = -1
		for s = -1, 1, 0.05 do
			local w = ReceiveContact.zoneWeights(s, P.WaistY, P)
			expect.truthy(w.WaistRight >= prev - 1e-12, "WaistRight never falls as the side grows")
			prev = w.WaistRight
		end
	end)

	test("row 6: a zone re-pick blends from -> to over Inertia", function()
		local from = ReceiveContact.zoneWeights(-1, P.WaistY, P)
		local to = ReceiveContact.zoneWeights(1, P.HighY, P)
		local a = ReceiveContact.zoneBlend(from, to, 0, P)
		local b = ReceiveContact.zoneBlend(from, to, P.Inertia, P)
		for k, v in from do
			expect.near(a[k], v, 1e-12, `{k} at 0`)
		end
		for k, v in to do
			expect.near(b[k], v, 1e-12, `{k} at Inertia`)
		end
		local mid = ReceiveContact.zoneBlend(from, to, P.Inertia / 2, P)
		local sum = 0
		for _, v in mid do
			sum += v
		end
		expect.near(sum, 1, 1e-9, "sum midway")
		expect.near(mid.WaistLeft, 0.5, 1e-9, "half way at Inertia / 2 (smoothstep)")
	end)

	test("row 7: the hip shift moves at most HipSpeed x dt a frame", function()
		for _, fps in FPS do
			local dt = 1 / fps
			local pos, goal = Vector3.zero, Vector3.new(1, 0, 0)
			for _ = 1, fps do
				local nxt = ReceiveContact.rateLimit(pos, goal, P.HipSpeed, dt)
				expect.truthy((nxt - pos).Magnitude <= P.HipSpeed * dt + 1e-6, `@{fps}`)
				pos = nxt
			end
			expect.vecNear(pos, goal, 1e-6, `@{fps}: lands on the goal`)
		end
	end)

	test("row 8: the platform IK weight: lead, full, held one frame past tc, released", function()
		local tc = T0 + 1
		for _, fps in FPS do
			local frame = 1 / fps
			expect.equal(ReceiveContact.ikWeight(tc - P.IkLead, tc, frame, P), 0, `@{fps}: 0 at tc - IkLead`)
			expect.equal(ReceiveContact.ikWeight(tc - P.IkLead - 0.1, tc, frame, P), 0, `@{fps}: 0 before`)
			expect.near(
				ReceiveContact.ikWeight(tc - P.IkFull, tc, frame, P),
				1,
				1e-9,
				`@{fps}: full at tc - IkFull`
			)
			expect.near(ReceiveContact.ikWeight(tc, tc, frame, P), 1, 1e-9, `@{fps}: full at tc`)
			expect.near(
				ReceiveContact.ikWeight(tc + frame, tc, frame, P),
				1,
				1e-9,
				`@{fps}: full on the frame after`
			)
			expect.truthy(
				ReceiveContact.ikWeight(tc + frame + 0.5 * P.IkRelease, tc, frame, P) < 1,
				`@{fps}: letting go`
			)
			expect.near(
				ReceiveContact.ikWeight(tc + frame + P.IkRelease, tc, frame, P),
				0,
				1e-9,
				`@{fps}: out`
			)
			local prev, peaked = 0, false
			for i = 0, 100 do
				local t = tc - 0.4 + i * 0.008
				local w = ReceiveContact.ikWeight(t, tc, frame, P)
				if w < prev - 1e-12 then
					peaked = true
					expect.truthy(t > tc + frame, `@{fps}: only falls after tc + frame ({t - tc})`)
				elseif peaked then
					expect.truthy(w <= prev + 1e-12, `@{fps}: never rises again`)
				end
				prev = w
			end
		end
	end)

	test("row 9: the spine lean", function()
		local tc = T0 + 1
		local lr = ReceiveContact.leanReach(P)
		expect.near(lr, P.SpineHeight * math.sin(math.rad(P.MaxLean)), 1e-12, "lean reach")
		expect.equal(ReceiveContact.leanDeg(tc - P.LeanLead - 0.01, tc, lr, P), 0, "0 before the lead")
		expect.near(ReceiveContact.leanDeg(tc, tc, lr, P), P.MaxLean, 1e-9, "full share -> MaxLean")
		expect.near(ReceiveContact.leanDeg(tc, tc, lr / 2, P), P.MaxLean / 2, 1e-9, "half share -> half")
		expect.near(ReceiveContact.leanDeg(tc, tc, 9, P), P.MaxLean, 1e-9, "capped")
		expect.equal(ReceiveContact.leanDeg(tc, tc, 0, P), 0, "no share, no lean")
	end)

	test("row 10: the per-frame step limit", function()
		local tc = T0 + 1
		for _, fps in FPS do
			local dt = 1 / fps
			for _, t in { tc - 0.5, tc - 0.05, tc } do
				expect.truthy(ReceiveContact.stepLimit(dt, t, tc, P) <= 12 + 1e-9, `@{fps}: <= 12 a frame`)
			end
		end
		expect.near(ReceiveContact.stepLimit(1 / 60, tc - 0.3, tc, P), 6, 1e-9, "6 a 60-fps frame")
		expect.near(ReceiveContact.stepLimit(1 / 60, tc - 0.05, tc, P), 12, 1e-9, "12 in the last 0.1 s")
		expect.equal(P.FrameCap, 12, "the row's 12 deg a frame")
	end)

	test("row 11: the platform normal and target", function()
		local ball = Vector3.new(-18, 3.5, 0)
		local toBall = Vector3.new(1, 0, 0)
		-- receives: the outgoing path to the setter (up and forward), incoming from the other half
		local count = 0
		for _, vin in
			{
				Vector3.new(-40, -10, 2),
				Vector3.new(-30, -25, 0),
				Vector3.new(-60, -40, 5),
				Vector3.new(-12, -30, 4),
			}
		do
			for _, vout in { Vector3.new(8, 35, 4), Vector3.new(14, 30, -6), Vector3.new(3, 40, 0) } do
				local target, n = ReceiveContact.platform(ball, vin, vout, R, toBall, false, P)
				expect.near(angle(n, vout), angle(n, -vin), 1e-3, "n bisects -vIn and vOut")
				expect.near((target - ball).Magnitude, R, 1e-5, "on the ball's surface")
				expect.vecNear(target, ball - n * R, 1e-5, "below the ball along -n")
				if angle(-vin, vout) <= 40 then
					count += 1
					expect.truthy(
						angle(n, vout) <= 20 + 1e-6,
						`within 20 deg of the outgoing path ({angle(n, vout)})`
					)
				end
				local _, nd = ReceiveContact.platform(ball, vin, vout, R, toBall, true, P)
				expect.near(
					math.deg(math.asin(nd.Y)) - math.deg(math.asin(n.Y)),
					P.DigBias,
					1e-3,
					"a dig tips it up"
				)
			end
		end
		expect.truthy(count >= 3, `{count} receives with a turn <= 40 deg`)
		-- a ball already past the body (coming from behind, out the front): the platform stays on the body's side
		local _, nb = ReceiveContact.platform(
			ball,
			Vector3.new(30, -10, 0),
			Vector3.new(-30, 20, 0),
			R,
			toBall,
			false,
			P
		)
		expect.truthy(nb:Dot(toBall) >= -1e-9, `the normal never points back at the body ({nb})`)
	end)

	test("row 12: the forearm point, not the hands", function()
		local lw, rw = Vector3.new(-0.5, 2, -2), Vector3.new(0.5, 2, -2)
		local le, re = Vector3.new(-0.6, 2.5, -1), Vector3.new(0.6, 2.5, -1)
		local f = ReceiveContact.forearmPoint(lw, rw, le, re, P.Proximal)
		local l = lw + (le - lw).Unit * P.Proximal
		local r = rw + (re - rw).Unit * P.Proximal
		expect.vecNear(f, (l + r) / 2, 1e-6, "midway between the two forearm points")
		expect.truthy((f - (lw + rw) / 2).Magnitude > 0.2, "not on the wrists")
		expect.near(P.Proximal, 0.25, 1e-12, "0.25 stud (7 cm) up the forearm")
	end)

	test(
		"row 13: the ball cheat eases in over CheatLead s, closes a small gap at tc, caps vertical-first (R-206)",
		function()
			local tc = T0 + 0.6
			local small = Vector3.new(0.1, 0.2, -0.2) -- 0.3 studs
			expect.near(P.CheatLead, 0.05, 1e-12, "CheatLead 0.05 s (3 frames at 60)")
			for _, fps in FPS do
				local dt = 1 / fps
				-- frame starts on the fps grid from T0 (as row 2), tc between two of them
				local f0 = math.floor((tc - 0.2 - T0) * fps)
				local first: number? = nil
				for f = f0, f0 + math.ceil(0.4 * fps) do
					local t = T0 + f * dt
					local c = ReceiveContact.cheat(small, t, tc, P)
					if t < tc - P.CheatLead then
						expect.vecNear(c, Vector3.zero, 1e-12, `@{fps}: nothing before tc - CheatLead`)
					end
					if t >= tc and not first then
						first = t
						expect.truthy(
							(small - c).Magnitude <= 0.1,
							`@{fps}: the first frame at / after tc: <= 0.1 left`
						)
					end
				end
				expect.truthy(first ~= nil, `@{fps}: a frame reached tc`)
				-- the ease at tc - CheatLead / 2 is 0.5, within one frame's share on this frame grid
				local mid = tc - P.CheatLead / 2
				local fm = T0 + math.floor((mid - T0) * fps + 0.5) * dt
				local e = ReceiveContact.cheat(small, fm, tc, P).Magnitude / small.Magnitude
				expect.truthy(
					math.abs(e - 0.5) <= dt / P.CheatLead + 1e-9,
					`@{fps}: ease {e} at tc - CheatLead / 2`
				)
			end
			expect.vecNear(
				ReceiveContact.cheat(small, tc - P.CheatLead / 2, tc, P),
				small / 2,
				1e-6,
				"exactly 0.5 midway"
			)
			local tall = ReceiveContact.cheat(Vector3.new(0, 1, 0), tc, tc, P)
			expect.vecNear(tall, Vector3.new(0, P.CheatMax, 0), 1e-6, "a 1-stud vertical gap: 0.5 up")
			local mixed = ReceiveContact.cheat(Vector3.new(0.6, 0.4, 0), tc + 0.01, tc, P)
			expect.near(mixed.Magnitude, P.CheatMax, 1e-6, "capped at CheatMax")
			expect.near(mixed.Y, 0.4, 1e-6, "the vertical part first, whole")
			expect.near(mixed.X, math.sqrt(P.CheatMax ^ 2 - 0.16), 1e-6, "the rest sideways")
			for _, g in { Vector3.new(3, 0, 0), Vector3.new(-2, -2, 1), Vector3.new(0, -7, 0) } do
				for k = -6, 6 do
					expect.truthy(
						ReceiveContact.cheat(g, tc + k * 0.01, tc, P).Magnitude <= P.CheatMax + 1e-6,
						"never past CheatMax"
					)
				end
			end
		end
	)

	test("row 14: the cheat after the touch, in seconds (R-206: the same at 30 / 60 / 144)", function()
		local along = Vector3.new(0, 1, 0)
		local off = Vector3.new(0.3, 0.4, 0)
		expect.vecNear(ReceiveContact.decay(off, along, 0, P), off, 1e-6, "since 0: unchanged")
		expect.near(P.SideTime, 0.05, 1e-12, "SideTime 0.05 s (3 frames at 60)")
		for _, fps in FPS do
			local dt = 1 / fps
			-- frame by frame after the touch, as the wiring will count it
			local reached = false
			for f = 0, math.ceil(0.2 * fps) do
				local since = f * dt
				local d = ReceiveContact.decay(off, along, since, P)
				if since >= P.SideTime - 1e-9 then
					expect.near(d.X, 0, 1e-9, `@{fps}: the sideways part gone by SideTime ({since})`)
					reached = true
				end
			end
			expect.truthy(reached, `@{fps}: frames past SideTime`)
			-- 0.1 s after the touch on this frame grid (an exact frame at 30 / 60; at 144 the nearest is evaluated at 0.1)
			local d = ReceiveContact.decay(off, along, 0.1, P)
			expect.near(d.Y, 0.4 * 0.85 ^ 6, 1e-6, `@{fps}: the along part at 0.1 s = 0.85 ^ 6`)
			local fr = math.floor(0.1 * fps + 0.5)
			local dn = ReceiveContact.decay(off, along, fr * dt, P)
			expect.near(
				dn.Y,
				0.4 * P.AlongDecay ^ (fr * dt * 60),
				1e-6,
				`@{fps}: frame {fr}: along x AlongDecay ^ (s x 60)`
			)
			expect.truthy(
				math.abs(dn.Y - 0.4 * 0.85 ^ 6) <= 0.4 * (1 - 0.85 ^ (60 * dt / 2)) + 1e-6,
				`@{fps}: frame {fr} within half a frame of the 0.1 s value`
			)
		end
		local d1 = ReceiveContact.decay(off, along, 1 / 60, P)
		expect.near(d1.Y, 0.4 * 0.85, 1e-6, "0.85 after one 60-fps frame")
	end)
	test("row 15: the nominal pass and the reach gate", function()
		local d = ReceiveContact.passDir(ROOT, P)
		expect.near(d.Magnitude, 1, 1e-6, "unit")
		expect.near(
			math.deg(math.atan2(d.Y, Vector3.new(d.X, 0, d.Z).Magnitude)),
			math.deg(math.atan(P.PassRise)),
			1e-4,
			"rise"
		)
		expect.truthy(flatDot(d, ROOT.LookVector) > 0, "along the facing")
		local full = ReceiveContact.reachTotal(P)
		expect.near(full, 2.5 + 1.0 + 1.6 * math.sin(math.rad(15)) + 0.4 + 0.5, 1e-6, "the whole budget")
		expect.equal(ReceiveContact.gate(0, P), 1, "0 miss")
		expect.equal(ReceiveContact.gate(full, P), 1, "at the budget")
		expect.equal(ReceiveContact.gate(P.PredictRadius, P), 0, "at PredictRadius")
		expect.equal(ReceiveContact.gate(P.PredictRadius + 3, P), 0, "past it")
		expect.equal(ReceiveContact.gate(0 / 0, P), 0, "NaN")
		expect.equal(ReceiveContact.gate(math.huge, P), 0, "inf")
		local last = 1
		for i = 0, 100 do
			local g = ReceiveContact.gate(full + (P.PredictRadius - full) * i / 100, P)
			expect.truthy(g <= last + 1e-12 and g >= 0, "never rising with the miss")
			last = g
		end
	end)

	test("row 16: limitAngles", function()
		local prev = { 10, -20, 5, 30 }
		local want = { 40, -60, 5.5, 0 }
		local out = ReceiveContact.limitAngles(prev, want, 6)
		for i = 1, 4 do
			expect.truthy(math.abs(out[i] - prev[i]) <= 6 + 1e-9, `angle {i} within the cap`)
		end
		expect.near(out[3], 5.5, 1e-9, "a small step taken whole")
		local free = ReceiveContact.limitAngles(nil, want, 6)
		expect.truthy(free ~= want and free[1] == 40 and free[2] == -60, "no last frame: the solve as is")
		local cur = prev
		for _ = 1, 10 do
			cur = ReceiveContact.limitAngles(cur, want, 6)
		end
		for i = 1, 4 do
			expect.near(cur[i], want[i], 1e-9, `angle {i}: a held target is reached`)
		end
	end)

	test("row 17: frame on a drawn path at 30 / 60 / 144", function()
		local sweet = ReceiveContact.sweetSpot(ROOT, P)
		for _, ball in BALLS do
			local at = sweet + Vector3.new(0, 0.6, 0.5)
			local traj = pathThrough(at, ball.v)
			local truth = ReceiveContact.predict(traj, T0, sweet, P) :: ReceiveContact.Contact
			local tc = truth.tc
			for _, fps in FPS do
				local dt = 1 / fps
				local st: ReceiveContact.FrameState = {}
				local seen = false
				local tcSeen: number? = nil
				for i = 0, math.ceil((0.6 + 0.6) * fps) do
					local t = T0 + i * dt
					local f = ReceiveContact.frame(st, traj, t, dt, ROOT, R, P)
					local w = if f then f.w else 0
					if t < tc - P.IkLead - 1e-9 then
						expect.truthy(w <= 1e-9, `{ball.name} @ {fps}: 0 before tc - IkLead ({t - tc})`)
					elseif t >= tc - P.IkFull + 1e-9 and t <= tc + dt then
						expect.near(
							w,
							1,
							1e-6,
							`{ball.name} @ {fps}: full from tc - IkFull to tc + frame ({t - tc})`
						)
					elseif t >= tc + dt + P.IkRelease - 1e-9 then
						expect.truthy(w <= 1e-6, `{ball.name} @ {fps}: let go after the release ({t - tc})`)
					end
					if f then
						seen = true
						tcSeen = f.tc
						expect.near(
							(f.pc - f.target).Magnitude,
							R,
							1e-6,
							`{ball.name} @ {fps}: on the surface`
						)
						expect.vecNear(f.target, f.pc - f.n * R, 1e-6, `{ball.name} @ {fps}: along -n`)
					end
				end
				expect.truthy(seen, `{ball.name} @ {fps}: a contact`)
				expect.near(tcSeen :: number, tc, 1e-3, `{ball.name} @ {fps}: the kept tc`)
			end
			-- first seen already leaving
			local late: ReceiveContact.FrameState = {}
			expect.equal(
				ReceiveContact.frame(late, traj, tc + 0.05, 1 / 60, ROOT, R, P),
				nil,
				`{ball.name}: leaving`
			)
		end
		-- a ball past the whole budget but inside PredictRadius: gated down; past PredictRadius: nil
		local mid = pathThrough(sweet + Vector3.new(0, 0, 6.2), Vector3.new(-40, -2, 0))
		local st: ReceiveContact.FrameState = {}
		local peak = 0
		for i = 0, 72 do
			local f = ReceiveContact.frame(st, mid, T0 + i / 60, 1 / 60, ROOT, R, P)
			peak = math.max(peak, if f then f.w else 0)
		end
		expect.truthy(peak < 0.5, `6.2 studs to the side: gated (peak {peak})`)
		local far = pathThrough(sweet + Vector3.new(0, 0, 9), Vector3.new(-40, -2, 0))
		expect.equal(ReceiveContact.frame({}, far, T0, 1 / 60, ROOT, R, P), nil, "9 studs: nil")
	end)

	local STANCE = PoseMath.expand(Config.Anim.Poses.Stance)
	local RIG = ArmReach.T062
	local SOFT = Config.Anim.Reach.Soft
	local function grid(): { Vector3 }
		local out = {}
		local sweet = ReceiveContact.sweetSpot(ROOT, P)
		for i = 0, 12 do
			for j = 0, 8 do
				for k = 0, 4 do
					local side = -1.5 + i * 0.25
					local up = -1 + j * 0.25
					local fwd = -0.6 + k * 0.35
					out[#out + 1] = sweet + Vector3.new(fwd, up, side)
				end
			end
		end
		return out
	end
	local TORSO = ArmReach.torsoFrame(ROOT, STANCE, RIG)
	local function posed(solved: { [string]: { number } }, w: number): PoseMath.Pose
		local pose = STANCE
		for _, side in ArmReach.Arms.Receive do
			local a = solved[side]
			pose = ArmReach.apply(pose, side, a[1], a[2], a[3], a[4], w)
		end
		return pose
	end

	test("row 18: the forearm platform lands on >= 405 contact points wherever the arms reach", function()
		local pts = grid()
		expect.truthy(#pts >= 405, `{#pts} points`)
		local covered, landed, handGap = 0, 0, 0
		local reachable: { Vector3 } = {}
		for _, target in pts do
			local _, best = ArmReach.solvePlatform(TORSO, STANCE, target, RIG, SOFT, P.Proximal, 6)
			if best <= 0.05 then
				covered += 1
				table.insert(reachable, target)
				local solved = ArmReach.solvePlatform(TORSO, STANCE, target, RIG, SOFT, P.Proximal, P.Passes)
				local pose = posed(solved, 1)
				local fp = ArmReach.platformPoint(TORSO, pose, RIG, P.Proximal)
				local gap = (fp - target).Magnitude
				expect.truthy(gap <= 0.15, `platform point {gap} from {target}`)
				if gap <= 0.15 then
					landed += 1
				end
				local hands = (
					ArmReach.handPos("Left", TORSO, pose, RIG) + ArmReach.handPos("Right", TORSO, pose, RIG)
				) / 2
				handGap += (hands - target).Magnitude
			end
		end
		print(
			`[ReceiveContact] row 18: the arms put the platform on {covered} of {#pts} grid points; {landed} within 0.15 with {P.Passes} passes`
		)
		expect.truthy(covered >= 40, `the arms alone cover a real patch ({covered})`)
		expect.truthy(
			handGap / covered >= 0.3,
			`the hands sit off the target (mean {handGap / covered}): the forearms land`
		)
	end)

	test("row 19: on the contact frame at 30 / 60 / 144 (frame-driven, step-limited)", function()
		local sweet = ReceiveContact.sweetSpot(ROOT, P)
		local picks: { Vector3 } = {}
		for _, side in { -0.5, 0, 0.5 } do
			for _, up in { -0.5, -0.25, 0 } do
				for _, fwd in { -0.25, 0.1, 0.45 } do
					picks[#picks + 1] = sweet + Vector3.new(fwd, up, side)
				end
			end
		end
		local checked = 0
		for _, fps in FPS do
			local dt = 1 / fps
			for _, aim in picks do
				local _, best = ArmReach.solvePlatform(
					TORSO,
					STANCE,
					aim - Vector3.new(0, R, 0),
					RIG,
					SOFT,
					P.Proximal,
					6
				)
				if best <= 0.05 then
					local traj = pathThrough(aim, Vector3.new(-30, -12, 0))
					local st: ReceiveContact.FrameState = {}
					local prev: { [string]: { number } } = {}
					local tc = (ReceiveContact.predict(traj, T0, sweet, P) :: ReceiveContact.Contact).tc
					local n = math.floor((tc - T0) * fps + 1e-9)
					for i = 0, n do
						local t = T0 + i * dt
						local f = ReceiveContact.frame(st, traj, t, dt, ROOT, R, P)
						if f and f.w > 1e-3 then
							local solved = ArmReach.solvePlatform(
								TORSO,
								STANCE,
								f.target,
								RIG,
								SOFT,
								P.Proximal,
								P.Passes,
								prev
							)
							local cap = ReceiveContact.stepLimit(dt, t, f.tc, P)
							for _, side in ArmReach.Arms.Receive do
								local lim = ReceiveContact.limitAngles(prev[side], solved[side], cap)
								if prev[side] then
									for j = 1, 4 do
										expect.truthy(
											math.abs(lim[j] - prev[side][j]) <= P.FrameCap + 1e-9,
											"<= FrameCap a frame"
										)
									end
								end
								prev[side] = lim
							end
							if i == n then
								expect.near(f.w, 1, 1e-6, `@ {fps}: full weight on the contact frame`)
								local fp = ArmReach.platformPoint(TORSO, posed(prev, f.w), RIG, P.Proximal)
								local gap = (fp - f.target).Magnitude
								expect.truthy(gap <= 0.15, `@ {fps} {aim - sweet}: contact-frame gap {gap}`)
								checked += 1
							end
						end
					end
				end
			end
		end
		expect.truthy(checked >= 30, `{checked} contact frames checked`)
	end)

	test("row 20: the wiring", function()
		local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
		local function has(needle: string, why: string)
			expect.truthy(string.find(src, needle, 1, true) ~= nil, why)
		end
		has("BallRenderer:GetBallTimes()", "the drawn ball's server time")
		has("{ traj = lastTraj, t = drawT }", "the drawn path")
		has("a.EvaluationThrottled", "the throttle skip")
		has("local f = ReceiveContact.frame(", "frame on the drawn path")
		has("path.traj,", "... on the drawn path")
		has("path.t,", "... at the drawn ball's time")
		has("ArmReach.solvePlatform(t, pose, rcTarget", "the platform solve")
		has("ReceiveContact.limitAngles(prev[side], solved[side], cap)", "the step limit")
		has("hit.w0 * ReceiveContact.ikWeight(now, hit.at, dt, rcP)", "held through the touch + one frame")
		has("stepCharacter(rig.st, false, f.gameT, dt, ball, ballVel)", "the replay passes no path")
		local s1 = string.find(src, "ArmReach.solvePlatform(t, pose, rcTarget", 1, true) :: number
		local s2 =
			string.find(src, "pose = ArmReach.apply(pose, side, a[1], a[2], a[3], a[4], w)", 1, true) :: number
		expect.truthy(s1 < s2, "solve, then apply")
		local list = fs.readFile("src/shared/TuneList.luau")
		expect.truthy(string.find(list, '"Anim.ReceiveContact.On"', 1, true) ~= nil, "On listed")
		expect.equal(P.On, 1, "on by default (the human's ask)")
	end)

	test(
		"row 21: a box entry after a closest approach outside the box is the contact (R-207, 30 / 60 / 144)",
		function()
			local sweet = ReceiveContact.sweetSpot(ROOT, P)
			local function inBox(pos: Vector3): boolean
				return TouchMath.receiveSweepFraction(pos, pos, ROOT, 1, 0) ~= nil
			end
			-- the server's sweep: the first instant the ball (radius included) touches the receive box, 0.1 ms steps
			local function entry(traj: Trajectory.Trajectory): number?
				local step = 1e-4
				local prev = Trajectory.positionAt(traj, T0)
				for i = 1, 12000 do
					local t = T0 + i * step
					local pos = Trajectory.positionAt(traj, t)
					local fr = TouchMath.receiveSweepFraction(prev, pos, ROOT, 1, 0)
					if fr then
						return t - step + fr * step
					end
					prev = pos
				end
				return nil
			end
			-- a deterministic search over near-flat balls (35-70 studs/s, -13..20 deg off the facing, 1.2-2.4 studs over the
			-- sweet spot: the box's top face drops toward the front, R-207) for the one whose closest approach is outside the
			-- box and whose entry comes the most after it (>= 0.02 s)
			local found: { traj: Trajectory.Trajectory, entryT: number, closeT: number, what: string }? = nil
			for _, speed in { 35, 45, 57, 70 } do
				for _, yaw in { 5, 13, 20, -13 } do
					for _, dy in { 1.2, 1.6, 2.0, 2.4 } do
						for _, dz in { -0.6, 0, 0.6 } do
							local dir = Vector3.new(-math.cos(math.rad(yaw)), -0.05, math.sin(math.rad(yaw)))
							local traj = pathThrough(sweet + Vector3.new(0, dy, dz), dir.Unit * speed)
							local c = ReceiveContact.predict(traj, T0 + 0.3, sweet, P)
							local e = entry(traj)
							if
								c
								and e
								and e > T0 + 0.3
								and e >= c.tc + 0.02
								and not inBox(Trajectory.positionAt(traj, c.tc))
								and (not found or e - c.tc > found.entryT - found.closeT)
							then
								found = {
									traj = traj,
									entryT = e,
									closeT = c.tc,
									what = `{speed} studs/s, {yaw} deg, {dy} up, {dz} side, closest {string.format(
										"%.2f",
										c.miss
									)}`,
								}
							end
						end
					end
				end
			end
			expect.truthy(
				found ~= nil,
				"a flat ball whose closest approach is outside the box, entering later"
			)
			local f = found :: { traj: Trajectory.Trajectory, entryT: number, closeT: number, what: string }
			print(
				`[ReceiveContact row 21] {f.what}: the closest approach comes {string.format(
					"%.3f",
					f.entryT - f.closeT
				)} s before the box entry`
			)
			for _, fps in FPS do
				local now = T0 + math.floor(0.3 * fps) / fps
				local plain = ReceiveContact.predict(f.traj, now, sweet, P) :: ReceiveContact.Contact
				expect.truthy(
					plain.tc < f.entryT - 0.015,
					`@{fps}: without the entry, tc is the earlier closest approach`
				)
				local c = ReceiveContact.predict(f.traj, now, sweet, P, f.entryT)
				expect.truthy(c ~= nil, `@{fps}: a contact`)
				local cc = c :: ReceiveContact.Contact
				expect.near(cc.tc, f.entryT, 1e-9, `@{fps}: tc = the box entry`)
				expect.vecNear(
					cc.pc,
					Trajectory.positionAt(f.traj, f.entryT),
					1e-6,
					`@{fps}: pc at the entry`
				)
			end
		end
	)
end
