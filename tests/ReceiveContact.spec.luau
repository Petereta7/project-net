--!strict
-- T-202 part 1 (Coder A): the receive-contact maths (shared/ReceiveContact; RECEIVE_CONTACT.md §4.2). Pure, not wired
-- yet (part 2 = BodyAnimator: zone keys, platform IK on the forearms, contact key on time, recoil after the IK). Client
-- presentation only: the hash doesn't move.
-- Rows:
--   1. the sweet spot is BallPhysicsEditor.RootOffset.Receive's point (Forward ahead, Up above) and turns with the root;
--   2. predict: straight / lob / spiked balls at 30 / 60 / 144 fps frame starts: tc within 1 ms of the true closest
--      approach (a dense brute force), pc on the path; an earlier box-skin entry wins, a later one doesn't; a ball that
--      never comes within PredictRadius gives nil;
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
--  13. cheat: eased in over CheatFrames; a gap within CheatMax is closed fully on the contact frame (<= 0.1 left); a
--      bigger one is capped at CheatMax with the vertical part first;
--  14. decay after the touch: the sideways part gone in SideFrames frames, the along-path part x AlongDecay a frame.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m1) budget takes the hips before the lunge: row 4 fails.
--   (m2) spring without the speed cap: row 3 fails.
--   (m3) ikWeight holds only to tc (no frame): row 8 fails.
--   (m4) forearmPoint on the wrists (proximal ignored): row 12 fails.
--   (m5) cheat without the vertical preference (uniform scale): row 13 fails.
--   (m6) platform without the body-side clamp: row 11 fails.
--   (m7) the dig bias tipping down: row 11 fails.
--   (m8) predict ignores the entry time: row 2 fails.

local Config = require("../src/shared/Config") :: any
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

	test(
		"row 2: predict finds the closest approach (30 / 60 / 144), the entry wins only when earlier",
		function()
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
					expect.near(late.tc, bestT, 1e-3, `{ball.name} @ {fps}: a later entry doesn't`)
				end
			end
			local far = pathThrough(sweet + Vector3.new(0, 0, 9), Vector3.new(-40, -2, 0))
			expect.equal(
				ReceiveContact.predict(far, T0, sweet, P),
				nil,
				"a ball 9 studs to the side: no contact"
			)
		end
	)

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
		"row 13: the ball cheat eases in, closes a small gap on the contact frame, caps vertical-first",
		function()
			local small = Vector3.new(0.1, 0.3, -0.2)
			expect.vecNear(ReceiveContact.cheat(small, 0, P), Vector3.zero, 1e-12, "frame 0: nothing")
			expect.vecNear(ReceiveContact.cheat(small, 1, P), small / 3, 1e-6, "eased 1 / 3")
			expect.vecNear(ReceiveContact.cheat(small, 2, P), small * 2 / 3, 1e-6, "eased 2 / 3")
			local onContact = ReceiveContact.cheat(small, P.CheatFrames, P)
			expect.truthy((small - onContact).Magnitude <= 0.1, "the contact frame: <= 0.1 gap left")
			local tall = ReceiveContact.cheat(Vector3.new(0, 1, 0), 3, P)
			expect.vecNear(tall, Vector3.new(0, P.CheatMax, 0), 1e-6, "a 1-stud vertical gap: 0.5 up")
			local mixed = ReceiveContact.cheat(Vector3.new(0.6, 0.4, 0), 3, P)
			expect.near(mixed.Magnitude, P.CheatMax, 1e-6, "capped at CheatMax")
			expect.near(mixed.Y, 0.4, 1e-6, "the vertical part first, whole")
			expect.near(mixed.X, math.sqrt(P.CheatMax ^ 2 - 0.16), 1e-6, "the rest sideways")
			for _, g in { Vector3.new(3, 0, 0), Vector3.new(-2, -2, 1), Vector3.new(0, -7, 0) } do
				for f = 0, 5 do
					expect.truthy(
						ReceiveContact.cheat(g, f, P).Magnitude <= P.CheatMax + 1e-6,
						"never past CheatMax"
					)
				end
			end
		end
	)

	test("row 14: the cheat after the touch", function()
		local along = Vector3.new(0, 1, 0)
		local off = Vector3.new(0.3, 0.4, 0)
		expect.vecNear(ReceiveContact.decay(off, along, 0, P), off, 1e-6, "frame 0: unchanged")
		local d3 = ReceiveContact.decay(off, along, P.SideFrames, P)
		expect.near(d3.X, 0, 1e-6, "the sideways part gone in SideFrames")
		expect.near(d3.Y, 0.4 * P.AlongDecay ^ P.SideFrames, 1e-6, "the along part x AlongDecay a frame")
		local d1 = ReceiveContact.decay(off, along, 1, P)
		expect.near(d1.Y, 0.4 * 0.85, 1e-6, "0.85 after one frame")
		expect.truthy(P.SideFrames >= 2 and P.SideFrames <= 3, "gone in 2-3 frames")
	end)
end
