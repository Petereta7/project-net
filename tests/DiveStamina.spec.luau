--!strict
-- R-040: a dive near DiveCost while sprinting — the server judges the cost at the press (Stamina.tripAllowance /
-- spendWithAllowance), the client predicts stamina from the payload's game time (Stamina.predict), a refusal cancels
-- the dive (DiveMath.isRefusalOf / endState). Real Config: DiveCost 15, SprintCostPerSecond 12.3, RegenPerSecond 6.1,
-- RechargePerSecond 30, Max 100, Net.MaxRewind 0.25.

local Config = require("../src/shared/Config")
local DiveMath = require("../src/shared/DiveMath")
local Stamina = require("../src/shared/Stamina")
local expect = require("./expect")

local SPRINT = Config.Stamina.SprintCostPerSecond
local COST = Config.Stamina.DiveCost
local MAX_REWIND = Config.Net.MaxRewind

-- The server's dive decision for `value` stamina at receipt `now`, dive claimed at `at`.
local function serverAccepts(value: number, sprinting: boolean, at: number, now: number): (boolean, number)
	local s = Stamina.new(0)
	s.value = value
	local ok = Stamina.spendWithAllowance(
		s,
		COST,
		Stamina.tripAllowance(sprinting, at, now, SPRINT, MAX_REWIND),
		now
	)
	return ok, s.value
end

return function(test)
	test("Stamina.predict: sprint drain, recharge, idle regen before / after the delay, clamps", function()
		local c = Config.Stamina
		local rows: { { any } } = {
			{ "sprint 0.1 s", 50, "sprint", 10, 10.1, -math.huge, 50 - SPRINT * 0.1 },
			{ "sprint clamps at 0", 1, "sprint", 10, 11, -math.huge, 0 },
			{ "recharge 0.1 s", 50, "recharge", 10, 10.1, 0, 50 + c.RechargePerSecond * 0.1 },
			{ "recharge clamps at Max", 99, "recharge", 10, 11, 0, c.Max },
			{ "idle, regen not started yet", 50, "idle", 10, 10.2, 10.3, 50 },
			{ "idle, regen starts inside", 50, "idle", 10, 10.5, 10.3, 50 + c.RegenPerSecond * 0.2 },
			{ "idle, regen running", 50, "idle", 10, 10.5, 0, 50 + c.RegenPerSecond * 0.5 },
			{ "idle clamps at Max", 99.9, "idle", 10, 20, 0, c.Max },
			{ "now before since -> value", 50, "sprint", 10, 9.9, 0, 50 },
			{ "value above Max clamps", 120, "idle", 10, 10, 0, c.Max },
		}
		for _, r in rows do
			local got = Stamina.predict(r[2], r[3], r[4], r[5], r[6], SPRINT)
			expect.near(got, r[7], 1e-9, r[1])
		end
	end)

	test(
		"server allowance (review table): 14.5 sprinting +0.1 s ok, 13.0 refused, 14.9 not sprinting refused",
		function()
			local ok, left = serverAccepts(14.5, true, 100, 100.1)
			expect.equal(ok, true, "14.5 + 1.23 >= 15")
			expect.equal(left, 0, "spent down to 0, never below")
			ok = serverAccepts(13.0, true, 100, 100.1)
			expect.equal(ok, false, "13.0 + 1.23 < 15")
			ok = serverAccepts(14.9, false, 100, 100.1)
			expect.equal(ok, false, "not sprinting: no allowance")
			ok, left = serverAccepts(15, false, 100, 100)
			expect.equal(ok, true, "exactly the cost")
			expect.near(left, 0, 1e-9, "15 - 15")
			ok, left = serverAccepts(40, true, 100, 100.1)
			expect.equal(ok, true, "plenty")
			expect.near(left, 25, 1e-9, "the full cost is spent (the allowance is not a discount)")
		end
	)

	test("tripAllowance is capped at Net.MaxRewind and never negative", function()
		expect.near(
			Stamina.tripAllowance(true, 100, 101, SPRINT, MAX_REWIND),
			SPRINT * MAX_REWIND,
			1e-9,
			"cap"
		)
		expect.equal(Stamina.tripAllowance(true, 100, 99, SPRINT, MAX_REWIND), 0, "claimed in the future")
		expect.equal(Stamina.tripAllowance(false, 100, 100.2, SPRINT, MAX_REWIND), 0, "not sprinting")
		local s = Stamina.new(0)
		s.value = 10
		expect.equal(Stamina.spendWithAllowance(s, 15, -100, 1), false, "negative allowance treated as 0")
		expect.equal(s.value, 10, "a refusal changes nothing")
		expect.equal(s.lastSpendTime, 0, "a refusal is not a spend")
	end)

	test(
		"InputWindows-style row: dive press x stamina crossing DiveCost while sprinting, -3..+3 frames, client = server",
		function()
			-- Server drains continuously from the moment it learns about the sprint (client press at 0, lag L one way).
			-- It sends PlayerState at 10 Hz { stamina rounded to 0.01, at = tick }, arriving L later. The client presses
			-- Dive at frame time p: canAfford(predict(last arrived payload, "sprint", at, p)); the server judges at p + L
			-- with tripAllowance(p, p + L). Clocks synced (GameClock.now on both). The crossing frame is placed 0.4 of a
			-- frame's drain above the cost, so rounding (<= 0.005) never decides a cell.
			for _, fps in { 30, 60, 144 } do
				for _, lag in { 0, 0.05, 0.1, 0.2 } do
					local frame = 1 / fps
					local perFrame = SPRINT * frame
					local crossFrame = math.ceil((2 + lag) * fps) -- well after the first payloads
					local pc = crossFrame * frame
					local s0 = COST + 0.4 * perFrame + SPRINT * (pc - lag) -- S(pc) = COST + 0.4 frame
					local function S(t: number): number
						return math.max(0, s0 - SPRINT * math.max(0, t - lag))
					end
					for o = -3, 3 do
						local p = pc + o * frame
						local tick = math.floor((p - lag) * 10 + 1e-9) / 10 -- last payload that has arrived by p
						local value = math.round(S(tick) / 0.01) * 0.01
						local predicted = Stamina.predict(value, "sprint", tick, p, -math.huge, SPRINT)
						local client = DiveMath.canAfford(predicted, false)
						local server = serverAccepts(S(p + lag), true, p, p + lag)
						local label = string.format(
							"fps %d lag %.2f frame %+d: client %s server %s",
							fps,
							lag,
							o,
							tostring(client),
							tostring(server)
						)
						expect.equal(client, server, label)
						expect.equal(client, o <= 0, label .. " (accepted up to the crossing frame)")
					end
				end
			end
		end
	)

	test(
		"mutation check: predicting from the payload's arrival (not its game time) disagrees at lag 0.1",
		function()
			local fps, lag = 60, 0.1
			local frame = 1 / fps
			local pc = 150 * frame
			local s0 = COST + 0.4 * SPRINT * frame + SPRINT * (pc - lag)
			local disagree = 0
			for o = -3, 3 do
				local p = pc + o * frame
				local tick = math.floor((p - lag) * 10 + 1e-9) / 10
				local value = s0 - SPRINT * (tick - lag)
				local wrong = DiveMath.canAfford(
					Stamina.predict(value, "sprint", tick + lag, p, -math.huge, SPRINT),
					false
				)
				local server = serverAccepts(s0 - SPRINT * p, true, p, p + lag)
				if wrong ~= server then
					disagree += 1
				end
			end
			expect.truthy(
				disagree >= 3,
				"the arrival-time prediction over-estimates by SPRINT x lag (~6 frames at 60 fps)"
			)
		end
	)

	test(
		"mutation check: without the trip allowance the server refuses cells the client accepts at lag 0.1",
		function()
			local fps, lag = 60, 0.1
			local frame = 1 / fps
			local pc = 150 * frame
			local s0 = COST + 0.4 * SPRINT * frame + SPRINT * (pc - lag)
			local disagree = 0
			for o = -3, 3 do
				local p = pc + o * frame
				local s = Stamina.new(0)
				s.value = s0 - SPRINT * p -- S(p + lag)
				local noAllowance = Stamina.spendWithAllowance(s, COST, 0, p + lag)
				local client = (s0 - SPRINT * (p - lag)) >= COST -- the exact stamina at the press
				if noAllowance ~= client then
					disagree += 1
				end
			end
			expect.truthy(
				disagree >= 3,
				"receipt-time judging refuses ~6 frames of presses the client allowed"
			)
		end
	)

	test("DiveMath.isRefusalOf: only a well-formed Dive refusal for this dive", function()
		local rows: { { any } } = {
			{ "match", { kind = "Dive", reason = "stamina", at = 12.5 }, 12.5, true },
			{ "within 1e-6", { kind = "Dive", reason = "stamina", at = 12.5 + 1e-7 }, 12.5, true },
			{ "stale dive", { kind = "Dive", reason = "stamina", at = 11 }, 12.5, false },
			{ "no running dive", { kind = "Dive", reason = "stamina", at = 12.5 }, nil, false },
			{ "other kind", { kind = "Block", reason = "stamina", at = 12.5 }, 12.5, false },
			{ "at missing", { kind = "Dive", reason = "stamina" }, 12.5, false },
			{ "at a string", { kind = "Dive", at = "12.5" }, 12.5, false },
			{ "at NaN", { kind = "Dive", at = 0 / 0 }, 12.5, false },
			{ "not a table", "Dive", 12.5, false },
			{ "nil payload", nil, 12.5, false },
		}
		for _, r in rows do
			expect.equal(DiveMath.isRefusalOf(r[2], r[3]), r[4], r[1])
		end
	end)

	test("DiveMath.endState (cancel = normal end): every flag the dive set is restored", function()
		for _, faces in { false, true } do
			local e = DiveMath.endState(2.1, faces)
			expect.equal(e.HipHeight, 2.1, "HipHeight back to the standing one")
			expect.equal(e.AutoRotate, not faces, "AutoRotate = not FaceCamera")
			expect.equal(e.lungeEnabled, false, "lunge drive off")
			expect.equal(e.diving, false, "not diving (WalkSpeed is re-applied by update)")
		end
	end)
end
