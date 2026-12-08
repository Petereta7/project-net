--!strict
-- T-253 part B slice 1 (SPIKED client dump, human 11:5x PM PST Dec 7 + the 12:2x AM amendment): the pure jump rules,
-- before the wiring slice. Every row at 30 / 60 / 144 fps where time is involved.
--   * JumpMath.chargeAt: fill 0.33 s, FullHold 0, drain c(t) = -1 + sqrt(4 - 3 t / D) with D = 0.25; c reaches 0 while
--     held = cancelled.
--   * JumpMath.heightFor: 7 + (c < 0.825 ? 6.667 c : 6) + v_press / 15; the full zone lasts 0.0558 s into the drain.
--   * JumpMath.floatForBonus: T-241's hangs exact at both knots (bonus 0: 1.000 s, bonus 1.8: 1.100 s), monotonic.
--   * JumpMath.chargeSlow: the cap x 0.94^(60 t), the same product at every frame rate.
--   * JumpMath.lockedOut: 1 s from a real jump's release; a cancel never locks.
--   * Stamina.jumpSpend: 9 + bonus; short -> stamina 0 and the bonus capped at 1.
-- Mutants (each must fail a row): a linear drain, lerp(7, 13, c) without the full zone, the standing cut at bonus 1.8,
-- a per-frame slowdown that ignores the frame rate, a cancel that sets the lockout, the old 8 + 4 c cost.

local Config = require("../src/shared/Config")
local JumpMath = require("../src/shared/JumpMath")
local Stamina = require("../src/shared/Stamina")
local expect = require("./expect")

local FPS_SET = { 30, 60, 144 }
local G = 196.2 -- the jump's gravity (workspace), as tests/JumpMath
local J = Config.Jump

local function chargeAt(held: number): (number, boolean)
	return JumpMath.chargeAt(held, J.ChargeTime, J.FullHold, J.DrainTime)
end

-- the hold stepped frame by frame (held time summed like a client's dt, not computed from the frame index)
local function cancelFrame(fps: number): (number, number)
	local dt = 1 / fps
	local held = 0
	local lastCharge = 1
	for i = 1, fps * 5 do
		held += dt
		local c, cancelled = chargeAt(held)
		if cancelled then
			return i, lastCharge
		end
		lastCharge = c
	end
	return -1, lastCharge
end

-- a floated jump stepped at `fps` from launch to touchdown with JumpMath's per-frame motion; the last frame's
-- touchdown is taken inside it (timeToLand)
local function steppedAir(apex: number, w: number, c: number, fps: number): number
	local dt = 1 / fps
	local L = JumpMath.launchHeight(apex, G, w, c)
	local vy = math.sqrt(2 * G * L)
	local h = 0
	local t = 0
	for _ = 1, fps * 5 do
		local nh = h + JumpMath.riseAfter(vy, dt, G, w, c)
		if nh <= 0 and t > 0 then
			return t + JumpMath.timeToLand(h, vy, G, w, c)
		end
		vy = JumpMath.vyAfter(vy, dt, G, w, c)
		h = nh
		t += dt
	end
	return -1
end

local function hangFor(charge: number, bonus: number, fps: number?, cutOverride: number?): number
	local w, c = JumpMath.floatForBonus(
		bonus,
		J.FloatTime,
		G,
		J.FloatGravityCut,
		J.RunFloatGravityCut,
		J.RunMaxHeight - J.MaxHeight
	)
	if cutOverride then
		c = cutOverride
		w = JumpMath.windowFromTime(J.FloatTime, G, c)
	end
	local apex = J.MinHeight
		+ JumpMath.chargeBonus(charge, J.MeterBonus, J.FullZone, J.MaxHeight - J.MinHeight)
		+ bonus
	if fps then
		return steppedAir(apex, w, c, fps)
	end
	return JumpMath.airTime(apex, G, w, c)
end

return function(test)
	test(
		"T-253 B Config: DrainTime 0.25, FullHold 0, MeterBonus 20/3, FullZone 0.825, divisor 15, slow 0.06, lockout 1, cost 9 / cap 1",
		function()
			expect.equal(J.ChargeTime, 0.33)
			expect.equal(J.DrainTime, 0.25)
			expect.equal(J.FullHold, 0)
			expect.near(J.MeterBonus, 10 / 1.5, 1e-12)
			expect.equal(J.FullZone, 0.825)
			expect.near(J.FullZone * J.MeterBonus, 5.5, 1e-12) -- SPIKED's snap point
			expect.equal(J.RunBonusDivisor, 15)
			expect.equal(J.ChargeSlowPerFrame, 0.06)
			expect.equal(J.Lockout, 1)
			expect.equal(Config.Stamina.JumpBaseCost, 9)
			expect.equal(Config.Stamina.JumpShortBonusCap, 1)
		end
	)

	test(
		"T-253 B chargeAt: 0.33 -> 1, + D/2 -> 0.5811, + D - 1 frame jumps, + D cancels (30 / 60 / 144)",
		function()
			local c, x = chargeAt(0.33)
			expect.equal(c, 1)
			expect.equal(x, false)
			c, x = chargeAt(0.33 + 0.125)
			expect.near(c, -1 + math.sqrt(2.5), 1e-12)
			expect.near(c, 0.5811, 1e-4)
			expect.equal(x, false)
			c, x = chargeAt(0.33 + 0.25)
			expect.equal(c, 0)
			expect.equal(x, true)
			for _, fps in FPS_SET do
				local dt = 1 / fps
				-- the fill: 1-3 frames before 0.33 is under 1, 1-3 after is the drain's first steps (under 1, not cancelled)
				for k = 1, 3 do
					local before = chargeAt(0.33 - k * dt)
					expect.truthy(before < 1 and before > 0.5, `fill -{k} frames at {fps}: {before}`)
					local after, cx = chargeAt(0.33 + k * dt)
					expect.truthy(after < 1 and after > 0.6 and not cx, `drain +{k} frames at {fps}: {after}`)
				end
				-- the cancel edge: 1-3 frames before 0.58 jumps with c > 0, 1-3 after is cancelled
				for k = 1, 3 do
					local b, bx = chargeAt(0.58 - k * dt)
					expect.truthy(b > 0 and not bx, `release -{k} frames before empty at {fps}: {b}`)
					local a, ax = chargeAt(0.58 + k * dt)
					expect.truthy(a == 0 and ax, `+{k} frames after empty at {fps}`)
				end
				-- stepped: the cancel lands on the first frame at / after 0.58 s (float sum, so +-1 frame)
				local i, last = cancelFrame(fps)
				expect.truthy(
					math.abs(i - 0.58 * fps) <= 1,
					`cancel frame {i} at {fps} (0.58 s = {0.58 * fps})`
				)
				expect.truthy(last > 0 and last < 0.5, `last held charge before the cancel at {fps}: {last}`)
			end
			-- edges: no drain (D <= 0) stays full; a 0 fill time is full at once; negative hold is 0
			expect.equal((JumpMath.chargeAt(9, 0.33, 0, 0)), 1)
			expect.equal((JumpMath.chargeAt(0, 0, 0, 0.25)), 1)
			expect.equal((JumpMath.chargeAt(-1, 0.33, 0, 0.25)), 0)
			-- FullHold delays the drain
			expect.equal((JumpMath.chargeAt(0.33 + 0.2, 0.33, 0.2, 0.25)), 1)
			expect.near((JumpMath.chargeAt(0.33 + 0.2 + 0.125, 0.33, 0.2, 0.25)), 0.5811, 1e-4)
		end
	)

	test(
		"T-253 B drain shape: rate -1.5 / (D (1 + c)), slow at full and 2x near empty; drainTimeTo inverts it",
		function()
			local D = J.DrainTime
			for _, t in { 0.001, 0.05, 0.125, 0.2, 0.249 } do
				local c = chargeAt(0.33 + t)
				local h = 1e-6
				local c2 = chargeAt(0.33 + t + h)
				expect.near((c2 - c) / h, -1.5 / (D * (1 + c)), 1e-3, `rate at t {t}`)
				expect.near(JumpMath.drainTimeTo(c, D), t, 1e-9, `inverse at t {t}`)
			end
			expect.near(JumpMath.drainTimeTo(0, D), D, 1e-12)
			expect.near(JumpMath.drainTimeTo(1, D), 0, 1e-12)
			expect.near(JumpMath.drainTimeTo(J.FullZone, D), 0.0558, 1e-4)
		end
	)

	test(
		"T-253 B height: c 0.8249 -> 12.4993, 0.825 -> 13, 1 -> 13; walk 16 +1.067, sprint 24.4 full 14.627 / tap 8.627",
		function()
			expect.near(JumpMath.heightFor(0.8249, 0, J), 12.4993, 1e-4)
			expect.near(JumpMath.heightFor(0.825, 0, J), 13, 1e-9)
			expect.near(JumpMath.heightFor(1, 0, J), 13, 1e-9)
			expect.near(JumpMath.heightFor(0, 0, J), 7, 1e-12)
			expect.near(JumpMath.heightFor(0.5, 0, J), 7 + 10 / 3, 1e-9)
			expect.near(JumpMath.heightFor(1, 16, J) - JumpMath.heightFor(1, 0, J), 16 / 15, 1e-9)
			expect.near(JumpMath.heightFor(1, 24.4, J), 14.6267, 1e-4)
			expect.near(JumpMath.heightFor(0, 24.4, J), 8.6267, 1e-4)
			expect.near(JumpMath.heightFor(1, 27, J), 14.8, 1e-9) -- the 1.8 knot's speed
			expect.equal(JumpMath.speedBonus(-5, 15), 0)
			expect.equal(JumpMath.speedBonus(30, 0), 0)
			-- monotonic in the charge, flat in the full zone
			local prev = -1
			for i = 0, 100 do
				local h = JumpMath.heightFor(i / 100, 0, J)
				expect.truthy(h >= prev - 1e-12, `monotonic at c {i / 100}`)
				prev = h
			end
		end
	)

	test(
		"T-253 B the full zone through the drain: 13 until 0.0558 s after it starts, then under (30 / 60 / 144)",
		function()
			local edge = J.ChargeTime + JumpMath.drainTimeTo(J.FullZone, J.DrainTime)
			for _, fps in FPS_SET do
				local dt = 1 / fps
				for k = 1, 3 do
					local hb = JumpMath.heightFor((chargeAt(edge - k * dt)), 0, J)
					expect.near(hb, 13, 1e-9, `full -{k} frames before the zone edge at {fps}`)
					local ha = JumpMath.heightFor((chargeAt(edge + k * dt)), 0, J)
					expect.truthy(ha < 12.5 and ha > 7, `under +{k}: {ha} at {fps}`)
				end
			end
		end
	)

	test(
		"T-253 B float by the running bonus: bonus 0 full 1.000 s, bonus 1.8 full 1.100 s +-0.005 (30 / 60 / 144), monotonic",
		function()
			local knot = J.RunMaxHeight - J.MaxHeight
			expect.near(knot, 1.8, 1e-9)
			expect.near(hangFor(1, 0), 1.000, 1e-5, "standing full (closed form)")
			expect.near(hangFor(1, knot), 1.100, 1e-5, "bonus 1.8 full (closed form)")
			for _, fps in FPS_SET do
				expect.near(hangFor(1, 0, fps), 1.000, 0.005, `standing full at {fps}`)
				expect.near(hangFor(1, knot, fps), 1.100, 0.005, `bonus 1.8 full at {fps}`)
			end
			-- the cut: exactly the T-241 cuts at the knots, continuous and monotonic, continued past 1.8
			local _, c0 =
				JumpMath.floatForBonus(0, J.FloatTime, G, J.FloatGravityCut, J.RunFloatGravityCut, knot)
			local _, c1 =
				JumpMath.floatForBonus(knot, J.FloatTime, G, J.FloatGravityCut, J.RunFloatGravityCut, knot)
			expect.near(c0, J.FloatGravityCut, 1e-12)
			expect.near(c1, J.RunFloatGravityCut, 1e-12)
			local prevCut, prevAir = -1, -1
			for i = 0, 30 do
				local b = i / 10
				local _, c =
					JumpMath.floatForBonus(b, J.FloatTime, G, J.FloatGravityCut, J.RunFloatGravityCut, knot)
				expect.truthy(c > prevCut, `cut rises at bonus {b}`)
				local air = hangFor(1, b)
				expect.truthy(air > prevAir, `full hang rises at bonus {b}: {air}`)
				prevCut, prevAir = c, air
			end
			-- report: sprint 24.4 (bonus 1.627) and T-252's x1.2226 sprint (bonus ~1.99)
			expect.truthy(
				hangFor(1, 24.4 / 15) > 1.0 and hangFor(1, 24.4 / 15) < 1.1,
				"sprint full between the knots"
			)
			expect.truthy(hangFor(1, 1.99) > 1.1, "past the knot keeps rising")
			-- a negative bonus is 0; a 0 knot is the standing cut
			local _, cn = JumpMath.floatForBonus(-3, J.FloatTime, G, 0.4, 0.6, 1.8)
			expect.equal(cn, 0.4)
			local _, ck = JumpMath.floatForBonus(5, J.FloatTime, G, 0.4, 0.6, 0)
			expect.equal(ck, 0.4)
			local _, cc = JumpMath.floatForBonus(1000, J.FloatTime, G, 0.4, 0.6, 1.8)
			expect.equal(cc, 0.99)
		end
	)

	test(
		"T-253 B slowing while charging: x0.94^(60 t), 29 % left at 0.33 s, the same product at 30 / 60 / 144",
		function()
			expect.equal(JumpMath.chargeSlow(0, J.ChargeSlowPerFrame), 1)
			expect.equal(JumpMath.chargeSlow(-1, J.ChargeSlowPerFrame), 1)
			expect.near(JumpMath.chargeSlow(0.33, J.ChargeSlowPerFrame), 0.94 ^ 19.8, 1e-12)
			expect.near(JumpMath.chargeSlow(0.33, J.ChargeSlowPerFrame), 0.2937, 1e-4)
			expect.near(JumpMath.chargeSlow(1 / 60, J.ChargeSlowPerFrame), 0.94, 1e-12)
			for _, fps in FPS_SET do
				local dt = 1 / fps
				local prod = 1
				local t = 0
				for _ = 1, fps do -- one second, frame by frame: the factor between frames multiplies up
					local a = JumpMath.chargeSlow(t, J.ChargeSlowPerFrame)
					t += dt
					prod *= JumpMath.chargeSlow(t, J.ChargeSlowPerFrame) / a
				end
				expect.near(prod, 0.94 ^ 60, 1e-9, `one second at {fps}`)
			end
		end
	)

	test(
		"T-253 B lockout: 1 s from a real jump's release, +-1..3 frames and 0.99 / 1.01 s (30 / 60 / 144); a cancel never locks",
		function()
			local rel = 10
			expect.equal(JumpMath.lockedOut(rel + 0.99, rel, J.Lockout), true)
			expect.equal(JumpMath.lockedOut(rel + 1.01, rel, J.Lockout), false)
			expect.equal(JumpMath.lockedOut(rel + 1, rel, J.Lockout), false)
			expect.equal(JumpMath.lockedOut(rel - 0.5, rel, J.Lockout), true) -- a press older than the jump
			for _, fps in FPS_SET do
				for k = 1, 3 do
					local dt = 1 / fps
					expect.equal(JumpMath.lockedOut(rel + 1 - k * dt, rel, J.Lockout), true, `-{k} at {fps}`)
					expect.equal(JumpMath.lockedOut(rel + 1 + k * dt, rel, J.Lockout), false, `+{k} at {fps}`)
				end
			end
			-- a cancelled hold leaves lastJumpAt as it was: nil -> a press right after is free
			expect.equal(JumpMath.lockedOut(rel, nil, J.Lockout), false)
		end
	)

	test(
		"T-253 B jump stamina 9 + bonus: full 15, tap 9, zone 13 at c 0.9; short -> 0 and the bonus capped at 1",
		function()
			local S = Config.Stamina
			local function bonusOf(c: number): number
				return JumpMath.chargeBonus(c, J.MeterBonus, J.FullZone, J.MaxHeight - J.MinHeight)
			end
			local spent, b = Stamina.jumpSpend(100, bonusOf(1), S.JumpBaseCost, S.JumpShortBonusCap)
			expect.near(spent, 15, 1e-9)
			expect.near(b, 6, 1e-9)
			spent, b = Stamina.jumpSpend(100, bonusOf(0), S.JumpBaseCost, S.JumpShortBonusCap)
			expect.equal(spent, 9)
			expect.equal(b, 0)
			spent, b = Stamina.jumpSpend(15, bonusOf(1), S.JumpBaseCost, S.JumpShortBonusCap)
			expect.near(spent, 15, 1e-9, "exactly enough pays in full")
			expect.near(b, 6, 1e-9)
			-- short: all of it goes, the bonus is 1 (a full charge jumps 8 + the speed bonus)
			spent, b = Stamina.jumpSpend(10, bonusOf(1), S.JumpBaseCost, S.JumpShortBonusCap)
			expect.equal(spent, 10)
			expect.equal(b, 1)
			expect.near(J.MinHeight + b + JumpMath.speedBonus(0, J.RunBonusDivisor), 8, 1e-12)
			spent, b = Stamina.jumpSpend(4, bonusOf(0.1), S.JumpBaseCost, S.JumpShortBonusCap)
			expect.equal(spent, 4)
			expect.near(b, bonusOf(0.1), 1e-12, "a bonus under the cap is kept")
			spent, b = Stamina.jumpSpend(0, bonusOf(1), S.JumpBaseCost, S.JumpShortBonusCap)
			expect.equal(spent, 0)
			expect.equal(b, 1)
			-- Zone's cost multiplier scales the price
			spent, b = Stamina.jumpSpend(100, bonusOf(1), S.JumpBaseCost, S.JumpShortBonusCap, 0.5)
			expect.near(spent, 7.5, 1e-9)
			expect.near(b, 6, 1e-9)
		end
	)

	test(
		"T-253 B mutants: linear drain, no full zone, standing cut at 1.8, per-frame slowdown, cancel locks, old 8 + 4c cost",
		function()
			-- a linear drain (1 - t / D) misses the half-drain row
			local lin = 1 - 0.125 / J.DrainTime
			expect.truthy(math.abs(lin - 0.5811) > 1e-3, "a linear drain would pass")
			-- lerp(7, 13, c) without the full zone: 12.95 at c 0.825, not 13
			local lerp = 7 + 6 * 0.825
			expect.truthy(math.abs(lerp - 13) > 1e-3, "no full zone would pass")
			-- the standing cut on a bonus-1.8 jump: 1.067 s
			local wrong = hangFor(1, 1.8, nil, J.FloatGravityCut)
			expect.truthy(math.abs(wrong - 1.100) > 0.005, `standing cut at 1.8 would pass ({wrong})`)
			-- 0.94 per frame at 30 fps: one second = 0.94^30, not 0.94^60
			expect.truthy(math.abs(0.94 ^ 30 - 0.94 ^ 60) > 1e-3, "a frame-rate-bound slowdown would pass")
			-- a cancel that sets lastJumpAt locks the next press
			expect.equal(JumpMath.lockedOut(10.5, 10, J.Lockout), true)
			-- the old cost: a full jump 12, a tap 8
			local old = Config.Stamina.JumpCost + Config.Stamina.JumpChargeCost
			expect.truthy(math.abs(old - 15) > 1e-3, "the old cost would pass")
		end
	)
end
