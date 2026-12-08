--!strict
-- T-253 part B slice 2 (the player's own jump wired to the slice 1 rules; bots and the sim stay on the old rules until
-- slice 3, so the default hash doesn't move here). Every time row at 30 / 60 / 144 fps, -3 .. +3 frames (rule 3).
--   * InputLogic.jumpPress: a press inside Jump.Lockout of the last real jump's release does nothing (no charge, no
--     pending); outside it charges if it may, else pends.
--   * The hold as CharacterController steps it (a model of its order: each frame the drained-to-empty check ends the
--     hold; a release between frames re-checks chargeNow): a release before the cancel frame jumps, at / after it no
--     jump; the slowdown factor is the plain cap (1) on the first frame after a release or a cancel.
--   * JumpMath.heightFor's bonus cap (short of stamina): a full sprint jump at 10 stamina is 7 + 1 + 24.4 / 15.
--   * Stamina.spendForJumpBonus / jumpTopUp (server): 9 + bonus, Zone x, short -> all of it; a late jumpCharge pays the
--     rest of the re-priced jump, never negative.
--   * JumpMath.takeoffRefused (server): refused over [last, last + Lockout - Net.MaxRewind).
--   * Wiring pins (source): the client and the server call the helpers above.
-- Mutants by hand (each fails a row): jumpPress ignoring the lockout, heightFor ignoring the cap, jumpTopUp without
-- the paid stamina in the budget, takeoffRefused without the slack, the cancel keeping jumpPending, releaseJump without
-- its drained check.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local InputLogic = require("../src/shared/InputLogic")
local JumpMath = require("../src/shared/JumpMath")
local Stamina = require("../src/shared/Stamina")
local expect = require("./expect")

local FPS_SET = { 30, 60, 144 }
local J = Config.Jump
local SPRINT = 24.4

local function src(path: string): string
	return (string.gsub(fs.readFile(path), "\r", ""))
end

local function chargeAt(held: number): (number, boolean)
	return JumpMath.chargeAt(held, J.ChargeTime, J.FullHold, J.DrainTime)
end

local function keys(): JumpMath.Jump253
	return {
		MinHeight = J.MinHeight,
		MaxHeight = J.MaxHeight,
		RunMaxHeight = J.RunMaxHeight,
		MeterBonus = J.MeterBonus,
		FullZone = J.FullZone,
		RunBonusDivisor = J.RunBonusDivisor,
	}
end

-- CharacterController's hold, frame by frame: the press at t = 0, frames at k dt; each frame's update ends the hold if
-- chargeNow says cancelled; a release right after frame `releaseFrame` (nil = never) runs releaseJump, which re-checks
-- chargeNow. Returns (jumped, the released charge, the frame the hold ended, the slow factor per frame 1..n).
local function hold(
	fps: number,
	releaseFrame: number?,
	frames: number
): (boolean, number, number?, { number })
	local dt = 1 / fps
	local charging = true
	local pending = false
	local jumped, charge = false, 0
	local endedAt: number? = nil
	local slow = {}
	for k = 1, frames do
		local now = k * dt
		if charging then
			local _, cancelled = chargeAt(now)
			if cancelled then
				charging = false
				pending = false
				endedAt = k
			end
		end
		slow[k] = if charging then JumpMath.chargeSlow(now, J.ChargeSlowPerFrame) else 1
		if releaseFrame == k and charging then
			charging = false
			endedAt = k
			local c, cancelled = chargeAt(now + dt * 0.5) -- the release lands between frames
			if not cancelled then
				jumped, charge = true, c
			end
		end
	end
	expect.equal(pending, false)
	return jumped, charge, endedAt, slow
end

local function cancelFrame(fps: number): number
	local dt = 1 / fps
	for k = 1, fps * 5 do
		local _, cancelled = chargeAt(k * dt)
		if cancelled then
			return k
		end
	end
	return -1
end

return function(test)
	test("jumpPress table: the lockout ignores first, else charge / pending", function()
		local rows: { { any } } = {
			{ true, false, "charge" },
			{ false, false, "pending" },
			{ true, true, "ignore" },
			{ false, true, "ignore" },
		}
		for _, r in rows do
			expect.equal(InputLogic.jumpPress(r[1], r[2]), r[3], `mayCharge {r[1]} locked {r[2]}`)
		end
	end)

	test(
		"lockout edge: a press -3 .. +3 frames around Jump.Lockout after a release, 30 / 60 / 144",
		function()
			local releasedAt = 100
			for _, fps in FPS_SET do
				for k = -3, 3 do
					local t = releasedAt + J.Lockout + k / fps
					local press = InputLogic.jumpPress(true, JumpMath.lockedOut(t, releasedAt, J.Lockout))
					expect.equal(press, if k < 0 then "ignore" else "charge", `{fps} fps, {k} frames`)
				end
				-- a cancelled hold never sets the release: the next press is free at once
				expect.equal(
					InputLogic.jumpPress(true, JumpMath.lockedOut(releasedAt + 1 / fps, nil, J.Lockout)),
					"charge"
				)
			end
		end
	)

	test(
		"the hold: a release -3 .. -1 frames before the cancel frame jumps, 0 .. +3 doesn't; 30 / 60 / 144",
		function()
			for _, fps in FPS_SET do
				local cf = cancelFrame(fps)
				expect.truthy(cf > 0, `{fps}: cancels`)
				for k = -3, 3 do
					local jumped, charge, endedAt = hold(fps, cf + k, cf + 10)
					if k < 0 then
						-- the release lands half a frame later: still inside the drain unless that half frame reaches D
						local _, cancelledThen = chargeAt((cf + k) / fps + 0.5 / fps)
						expect.equal(jumped, not cancelledThen, `{fps} fps, {k}`)
						if jumped then
							expect.truthy(
								charge > 0 and charge < 1,
								`{fps} fps, {k}: drained charge {charge}`
							)
						end
						expect.equal(endedAt, cf + k)
					else
						expect.equal(jumped, false, `{fps} fps, {k}: cancelled first`)
						expect.equal(endedAt, cf, `{fps} fps, {k}: ended on the cancel frame`)
					end
				end
				-- held forever: cancelled on the frame the drain reaches 0 (0.33 + 0.25 s, +-1 frame)
				local _, _, endedAt = hold(fps, nil, cf + 10)
				expect.near(
					(endedAt :: number) / fps,
					J.ChargeTime + J.FullHold + J.DrainTime,
					1 / fps + 1e-9
				)
			end
		end
	)

	test(
		"slowdown exits: the plain cap the first frame after a release or a cancel; 30 / 60 / 144",
		function()
			for _, fps in FPS_SET do
				local cf = cancelFrame(fps)
				local rf = math.floor(J.ChargeTime * fps)
				local _, _, _, slowR = hold(fps, rf, rf + 5)
				expect.truthy(slowR[rf] < 1, `{fps}: slowed while held`)
				expect.near(slowR[rf], JumpMath.chargeSlow(rf / fps, J.ChargeSlowPerFrame), 1e-12)
				for k = rf + 1, rf + 5 do
					expect.equal(slowR[k], 1, `{fps}: released, frame {k}`)
				end
				local _, _, _, slowC = hold(fps, nil, cf + 5)
				expect.truthy(slowC[cf - 1] < 1, `{fps}: slowed the frame before the cancel`)
				for k = cf, cf + 5 do
					expect.equal(slowC[k], 1, `{fps}: cancelled, frame {k}`)
				end
			end
		end
	)

	test("heightFor's bonus cap: short of stamina a full sprint jump is 7 + 1 + 24.4 / 15", function()
		local j = keys()
		expect.near(JumpMath.heightFor(1, SPRINT, j), 13 + SPRINT / 15, 1e-9, "no cap")
		expect.near(JumpMath.heightFor(1, SPRINT, j, 1), 8 + SPRINT / 15, 1e-9, "cap 1")
		expect.near(JumpMath.heightFor(1, SPRINT, j, 10), 13 + SPRINT / 15, 1e-9, "a cap above the bonus")
		expect.near(JumpMath.heightFor(0.1, 0, j, 1), 7 + J.MeterBonus * 0.1, 1e-9, "a bonus under the cap")
		expect.near(JumpMath.heightFor(1, 0, j, -1), 7, 1e-9, "a negative cap is 0")
		-- the client's release: bonus from the charge, the cap from jumpSpend on the predicted stamina
		local bonus = JumpMath.chargeBonus(1, J.MeterBonus, J.FullZone, J.MaxHeight - J.MinHeight)
		local spent, used =
			Stamina.jumpSpend(10, bonus, Config.Stamina.JumpBaseCost, Config.Stamina.JumpShortBonusCap)
		expect.equal(spent, 10)
		expect.near(JumpMath.heightFor(1, SPRINT, j, used), 8 + SPRINT / 15, 1e-9, "10 stamina: 9.627")
		local spentFull, usedFull = Stamina.jumpSpend(100, bonus, Config.Stamina.JumpBaseCost, 1)
		expect.near(spentFull, 15, 1e-9)
		expect.near(JumpMath.heightFor(1, SPRINT, j, usedFull), 14.6267, 1e-4, "100 stamina: 14.627")
	end)

	test(
		"server spendForJumpBonus: 9 + bonus, Zone x 0.5, short -> 0 and the bonus capped; counts as spending",
		function()
			local s = Stamina.new(0)
			s.value = 100
			local spent, used = Stamina.spendForJumpBonus(s, 6, 5)
			expect.near(spent, 15, 1e-9)
			expect.equal(used, 6)
			expect.near(s.value, 85, 1e-9)
			expect.equal(s.lastSpendTime, 5)
			spent, used = Stamina.spendForJumpBonus(s, 6, 6, 0.5)
			expect.near(spent, 7.5, 1e-9, "Zone")
			expect.near(s.value, 77.5, 1e-9)
			s.value = 10
			spent, used = Stamina.spendForJumpBonus(s, 6, 7)
			expect.equal(spent, 10)
			expect.equal(used, 1, "short: the bonus capped")
			expect.equal(s.value, 0)
			spent, used = Stamina.spendForJumpBonus(s, 0, 8)
			expect.equal(spent, 0, "at 0 the jump still happens, nothing to pay")
			expect.equal(used, 0)
			expect.equal(s.lastSpendTime, 8)
		end
	)

	test("server jumpTopUp: the late jumpCharge pays the rest of the re-priced jump", function()
		local s = Stamina.new(0)
		-- 100 stamina, paid 9 at charge 0 (91 left), then the charge-1 message: 6 more
		s.value = 91
		expect.near(Stamina.jumpTopUp(s, 9, 6), 6, 1e-9, "full: 15 in total")
		-- 12 stamina, paid 9 (3 left): re-priced on 12 -> short, all 12 -> 3 more
		s.value = 3
		expect.near(Stamina.jumpTopUp(s, 9, 6), 3, 1e-9, "short: all of it")
		-- 9 stamina, paid 9 (0 left): nothing more
		s.value = 0
		expect.equal(Stamina.jumpTopUp(s, 9, 6), 0)
		-- 5 stamina, paid 5 (short at charge 0): nothing more, never negative
		expect.equal(Stamina.jumpTopUp(s, 5, 6), 0)
		-- Zone 0.5: paid 4.5, 50 left -> (9 + 6) x 0.5 - 4.5 = 3
		s.value = 50
		expect.near(Stamina.jumpTopUp(s, 4.5, 6, 0.5), 3, 1e-9, "Zone")
		-- the same as paying the whole jump at once
		local whole = Stamina.new(0)
		whole.value = 12
		local spentAtOnce = Stamina.spendForJumpBonus(whole, 6, 1)
		expect.near(
			spentAtOnce,
			9 + Stamina.jumpTopUp({ value = 3, lastSpendTime = 0, config = whole.config }, 9, 6),
			1e-9
		)
	end)

	test("server takeoffRefused: [last, last + Lockout - MaxRewind), -3 .. +3 frames; nil free", function()
		local last = 50
		local edge = J.Lockout - Config.Net.MaxRewind
		for _, fps in FPS_SET do
			for k = -3, 3 do
				local t = last + edge + k / fps
				expect.equal(
					JumpMath.takeoffRefused(t, last, J.Lockout, Config.Net.MaxRewind),
					k < 0,
					`{fps} fps, {k}`
				)
			end
		end
		expect.equal(JumpMath.takeoffRefused(last, nil, J.Lockout, Config.Net.MaxRewind), false)
		expect.equal(
			JumpMath.takeoffRefused(last, last, J.Lockout, Config.Net.MaxRewind),
			true,
			"the same instant"
		)
		-- an honest client's jumps 1 s apart arrive with up to MaxRewind of different delay: never refused
		expect.equal(
			JumpMath.takeoffRefused(last + 1 - Config.Net.MaxRewind, last, J.Lockout, Config.Net.MaxRewind),
			false
		)
	end)

	test(
		"wiring (source): client press / hold / release / slowdown, BodyAnimator float, server pay + refusal",
		function()
			local cc = src("src/client/Controllers/CharacterController.luau")
			local pins = {
				'JumpMath.lockedOut(GameClock.localNow(), lastJumpAt, Tune.get("Jump.Lockout")) -- T-253 part B',
				"jumpPending = false -- T-253 part B: inside the lockout a press does nothing (no buffer)",
				"\t\tif cancelled then\n\t\t\t-- T-253 part B: the hold drained to empty",
				'\t\t\tcharging = false\n\t\t\tjumpPending = false\n\t\t\tprint("[NET] Jump cancelled',
				"\tlocal charge, cancelled = chargeNow()\n\tif cancelled then\n\t\treturn",
				'h.WalkSpeed *= JumpMath.chargeSlow(\n\t\t\tGameClock.localNow() - chargeStart,\n\t\t\tTune.get("Jump.ChargeSlowPerFrame")',
				"JumpMath.heightFor(charge, pressSpeed, keys, bonusUsed)",
				"lastJumpAt = GameClock.localNow() -- T-253 part B",
				"lastJumpSpeedBonus = JumpMath.speedBonus(pressSpeed, keys.RunBonusDivisor)",
			}
			for _, p in pins do
				expect.truthy(string.find(cc, p, 1, true) ~= nil, p)
			end
			expect.equal(
				string.find(cc, "chargedLaunchHeight", 1, true),
				nil,
				"no old standing / running heights"
			)
			expect.equal(string.find(cc, "affordableJumpCharge", 1, true), nil, "no T-012 charge cap")
			-- the lockout clock is set only in releaseJump, after the drained check
			local _, setCount = string.gsub(cc, "lastJumpAt = ", "")
			expect.equal(setCount, 1, "one writer of lastJumpAt")
			local ba = src("src/client/Controllers/BodyAnimator.luau")
			expect.truthy(
				string.find(ba, "st.takeoffBonus = CharacterController:GetLastJumpSpeedBonus()", 1, true)
					~= nil
			)
			expect.truthy(string.find(ba, "local w, cut = jumpFloat(st)", 1, true) ~= nil)
			local ps = src("src/server/Services/PlayerStateService.luau")
			expect.truthy(
				string.find(
					ps,
					'JumpMath.takeoffRefused(t, state.lastJumpSeen, Tune.get("Jump.Lockout"), Config.Net.MaxRewind)',
					1,
					true
				) ~= nil
			)
			expect.truthy(
				string.find(ps, "Stamina.spendForJumpBonus(state.stamina, chargeBonus(charge)", 1, true)
					~= nil
			)
			expect.truthy(
				string.find(
					ps,
					"Stamina.jumpTopUp(\n\t\t\t\tstate.stamina,\n\t\t\t\tstate.paidSpent,",
					1,
					true
				) ~= nil
			)
			expect.equal(
				string.find(ps, "spendForJump(", 1, true),
				nil,
				"the server no longer pays the T-012 way"
			)
		end
	)
end
