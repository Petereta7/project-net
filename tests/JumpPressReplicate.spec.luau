--!strict
-- T-253 part B (remote press speed): others draw a jump's float from its press speed, not from the take-off edge.
-- Since slice 5 / the player's charge slowdown, a charged running jump leaves the floor at ~29 % of the sprint, so the
-- old remote estimate (the flat speed at the take-off edge) read a full sprinting jump as a standing one: the wrong
-- float cut, the wrong predicted touchdown. Now:
--   * the client sends the press speed with the jump's jumpCharge (Net.ActionState.jumpPressSpeed); a bot sends the
--     press speed its planner used (BotBrain.pressSpeed);
--   * the server validates it (JumpMath.validPressSpeed: a wrong type / NaN / inf drops the message, a number is
--     clamped to 0 .. Movement.SprintSpeed) and shows it as the character's NetJumpPress, cleared on landing;
--   * BodyAnimator's remote take-off reads it (JumpMath.remoteTakeoff), falling back to the estimate until it arrives;
--     jumpFloat re-reads it, so a message that lands after the take-off edge still fixes the float.
-- No sim effect (an attribute only BodyAnimator reads): hash unchanged.
-- Mutants by hand (each fails a row): remoteTakeoff ignoring the attribute; validPressSpeed without the clamp;
-- validPressSpeed accepting NaN; the server never clearing the attribute; BodyAnimator's startTakeoff on the flat speed.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local JumpMath = require("../src/shared/JumpMath")
local expect = require("./expect")

local J = Config.Jump
local SPRINT = Config.Movement.SprintSpeed
local THRESHOLD = J.RunSpeedThreshold
local DIV = J.RunBonusDivisor
local FPS_SET = { 30, 60, 144 }
local G = 196.2 -- the jump's gravity (workspace), as tests/JumpDrain

local function src(path: string): string
	return (string.gsub(fs.readFile(path), "\r", ""))
end

local function has(text: string, pin: string)
	expect.truthy(string.find(text, pin, 1, true) ~= nil, pin)
end

-- the float window / cut of a jump with speed bonus `bonus` (BodyAnimator's jumpFloat, the owner's floatCut)
local function float(bonus: number): (number, number)
	return JumpMath.floatForBonus(
		bonus,
		J.FloatTime,
		G,
		J.FloatGravityCut,
		J.RunFloatGravityCut,
		J.RunMaxHeight - J.MaxHeight
	)
end

return function(test)
	test(
		"validPressSpeed: absent passes, wrong type / NaN / inf drops, numbers clamp to 0 .. the sprint",
		function()
			local ok, v = JumpMath.validPressSpeed(nil, SPRINT)
			expect.equal(ok, true)
			expect.equal(v, nil)
			for _, bad in { "24", true, {}, 0 / 0, math.huge, -math.huge } :: { any } do
				ok, v = JumpMath.validPressSpeed(bad, SPRINT)
				expect.equal(ok, false, "dropped: " .. tostring(bad))
				expect.equal(v, nil)
			end
			local rows = {
				{ 0, 0 },
				{ 7.17, 7.17 },
				{ SPRINT, SPRINT },
				{ -3, 0 },
				{ SPRINT + 0.01, SPRINT },
				{ 500, SPRINT },
			}
			for _, r in rows do
				ok, v = JumpMath.validPressSpeed(r[1], SPRINT)
				expect.equal(ok, true)
				expect.near(v :: number, r[2], 1e-12, `press {r[1]}`)
			end
			-- a forged speed buys at most the sprint's bonus (24.4 / 15 = 1.627)
			local _, forged = JumpMath.validPressSpeed(1e6, SPRINT)
			expect.near(JumpMath.speedBonus(forged :: number, DIV), SPRINT / DIV, 1e-12)
		end
	)

	test(
		"remoteTakeoff: the replicated press speed wins; absent / NaN / inf -> the take-off edge's estimate",
		function()
			-- a full sprinting jump: pressed at the sprint, the slowdown leaves it at ~29 % at the take-off edge
			local edge = SPRINT * JumpMath.chargeSlow(J.ChargeTime, J.ChargeSlowPerFrame)
			expect.truthy(edge < THRESHOLD, `edge {edge} reads standing`)
			local run, bonus = JumpMath.remoteTakeoff(SPRINT, edge, THRESHOLD, DIV)
			expect.equal(run, true)
			expect.near(bonus, SPRINT / DIV, 1e-12)
			for _, absent in { nil, 0 / 0, math.huge, "24.4" } :: { any } do
				run, bonus = JumpMath.remoteTakeoff(absent, edge, THRESHOLD, DIV)
				expect.equal(run, false, "fallback " .. tostring(absent))
				expect.near(bonus, edge / DIV, 1e-12)
			end
			-- a standing press while drifting at the edge: the press (0) wins over the drift
			run, bonus = JumpMath.remoteTakeoff(0, 3, THRESHOLD, DIV)
			expect.equal(run, false)
			expect.equal(bonus, 0)
			-- the threshold edge
			expect.equal((JumpMath.remoteTakeoff(THRESHOLD, 0, THRESHOLD, DIV)), true)
			expect.equal((JumpMath.remoteTakeoff(THRESHOLD - 1e-6, 0, THRESHOLD, DIV)), false)
		end
	)

	test(
		"the remote float of a charged jump equals the owner's (was: the standing float on a full sprint jump)",
		function()
			-- the owner's float (CharacterController.floatCut: its press speed) vs the remote's at every press speed
			for _, press in { 0, 8, 16, SPRINT } do
				for _, fps in FPS_SET do
					for _, hold in { 1 / fps, J.ChargeTime, J.ChargeTime + J.DrainTime * 0.5 } do
						local edge = press * JumpMath.chargeSlow(hold, J.ChargeSlowPerFrame)
						local ownW, ownCut = float(JumpMath.speedBonus(press, DIV))
						local _, remoteBonus = JumpMath.remoteTakeoff(press, edge, THRESHOLD, DIV)
						local w, cut = float(remoteBonus)
						expect.near(w, ownW, 1e-12, `window press {press} hold {hold}`)
						expect.near(cut, ownCut, 1e-12, `cut press {press} hold {hold}`)
					end
				end
			end
			-- the size of the fix (report): a full sprint jump drawn on the old estimate
			local edge = SPRINT * JumpMath.chargeSlow(J.ChargeTime, J.ChargeSlowPerFrame)
			local _, oldCut = float(JumpMath.speedBonus(edge, DIV))
			local _, newCut = float(SPRINT / DIV)
			expect.truthy(math.abs(oldCut - newCut) > 1e-3, `old cut {oldCut} vs {newCut}`)
		end
	)

	test(
		"wiring (source): client sends, server validates / shows / clears, bots send, BodyAnimator reads",
		function()
			local cc = src("src/client/Controllers/CharacterController.luau")
			has(cc, "send(sentSprinting, sentRecharging, sentStance, charge, nil, nil, pressSpeed)")
			has(cc, "\t\tjumpPressSpeed = jumpPressSpeed,\n")
			local ps = src("src/server/Services/PlayerStateService.luau")
			has(
				ps,
				'local pressOk, pressSpeed = JumpMath.validPressSpeed(p.jumpPressSpeed, Tune.get("Movement.SprintSpeed"))\n\tif not pressOk then\n\t\treturn'
			)
			has(ps, 'character:SetAttribute("NetJumpPress", pressSpeed)')
			-- cleared in the grounded branch, before its return
			local grounded = string.match(ps, "if GROUNDED_STATES%[new%] then(.-)\n\t\treturn\n")
			expect.truthy(grounded ~= nil, "grounded branch")
			has(grounded :: string, 'character:SetAttribute("NetJumpPress", nil)')
			-- set only inside the jumpCharge branch (a spectator / dead message has jumpCharge nil'd first)
			local charged = string.match(ps, 'if type%(jumpCharge%) == "number" then(.-)\n\tend\n')
			expect.truthy(charged ~= nil, "jumpCharge branch")
			has(charged :: string, 'character:SetAttribute("NetJumpPress", pressSpeed)')
			local bot = src("src/server/Services/BotService.luau")
			has(bot, "jumpPressSpeed = BotBrain.pressSpeed(info.running)")
			local ba = src("src/client/Controllers/BodyAnimator.luau")
			has(
				ba,
				'st.takeoffRun, st.takeoffBonus = JumpMath.remoteTakeoff(\n\t\t\tst.source:getAttribute("NetJumpPress"),\n\t\t\tflat,'
			)
			has(
				ba,
				'local press = st.source:getAttribute("NetJumpPress")\n\t\tif type(press) == "number" then'
			)
			expect.equal(
				string.find(ba, "st.takeoffBonus = JumpMath.speedBonus(flat", 1, true),
				nil,
				"no flat-only estimate left"
			)
			local types = src("src/shared/Types.luau")
			has(types, "\tjumpPressSpeed: number?,\n")
		end
	)
end
