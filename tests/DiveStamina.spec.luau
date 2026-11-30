--!strict
-- R-040: a dive near DiveCost while sprinting — the server judges the cost at the press (Stamina.tripAllowance /
-- spendWithAllowance), the client predicts stamina from the payload's game time (Stamina.predict), a refusal cancels
-- the dive (DiveMath.isRefusalOf / endState). Real Config: DiveCost 15, SprintCostPerSecond 12.3, RegenPerSecond 6.1,
-- RechargePerSecond 30, Max 100, Net.MaxRewind 0.25.

local Config = require("../src/shared/Config")
local DiveMath = require("../src/shared/DiveMath")
local Stamina = require("../src/shared/Stamina")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")
local fs = require("@lune/fs")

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

-- R-060 model: the server spends `touch` at t = 0 (idle otherwise, ticked at 60 Hz), sends one payload at `sendAt`
-- (value, at, lastSpendAt); the client re-bases on it like CharacterController.onPlayerState (`rebase` = false models
-- the old code, which kept its own lastSpendAt) and predicts like predictStamina. Returns (client, server) at each `ts`.
local function rebaseModel(
	touch: number,
	sendAt: number,
	ts: { number },
	rebase: boolean
): ({ number }, { number })
	local cfg = Stamina.tunedConfig()
	local s = Stamina.new(-10, cfg)
	s.value = 50
	Stamina.spendForTouch(s, touch, 0)
	local dt = 1 / 600
	local t = 0
	local server: { number } = {}
	local payload: { value: number, at: number, lastSpendAt: number }? = nil
	local client: { number } = {}
	local function advanceTo(target: number)
		while t + dt <= target + 1e-12 do
			t += dt
			Stamina.tick(s, dt, t, false)
		end
	end
	advanceTo(sendAt)
	payload = { value = s.value, at = t, lastSpendAt = s.lastSpendTime }
	for i, target in ts do
		advanceTo(target)
		server[i] = s.value
		local p = payload :: any
		local localLast = -math.huge -- the client spent nothing itself
		local last = if rebase then Stamina.rebaseLastSpend(localLast, p.lastSpendAt) else localLast
		client[i] = Stamina.predict(p.value, "idle", p.at, t, last + cfg.RegenDelay, SPRINT, cfg)
	end
	return client, server
end

-- R-149 model: CharacterController's lastSpendAt / serverLastSpendAt through one event list, in order:
-- { "spend", t } (a local spend), { "dive", t } (claimed dive), { "payload", lastSpendAt } (onPlayerState),
-- { "refuse" } (onActionRejected for the running dive). `keepServer` = false models the R-134 code (no server floor).
local function refusalModel(events: { { any } }, keepServer: boolean): number
	local last, serverLast = -math.huge, -math.huge
	local diveAt, before = nil :: number?, -math.huge
	for _, e in events do
		if e[1] == "spend" then
			last = e[2]
		elseif e[1] == "dive" then
			diveAt, before, last = e[2], last, e[2]
		elseif e[1] == "payload" then
			last = Stamina.rebaseLastSpend(last, e[2])
			serverLast = Stamina.rebaseLastSpend(serverLast, e[2])
		elseif e[1] == "refuse" then
			last = DiveMath.spendAfterRefusal(
				last,
				diveAt :: number,
				before,
				if keepServer then serverLast else -math.huge
			)
			diveAt = nil
		end
	end
	return last
end

local function between(src: string, startMarker: string, endMarker: string): string
	local a = string.find(src, startMarker, 1, true)
	assert(a, `{startMarker} not found`)
	local b = string.find(src, endMarker, a, true)
	assert(b, `{endMarker} not found after {startMarker}`)
	return string.sub(src, a, b)
end

-- R-060 wiring: the server payload carries lastSpendAt and samePayload goes through Stamina.lastSpendSends; the client
-- re-bases in onPlayerState and predicts with the tuned config.
local END = "\nend\n"
local function wiringOk(server: string, client: string): (boolean, string)
	local toPayload = between(server, "local function toPayload", END)
	if not string.find(toPayload, "lastSpendAt = state.stamina.lastSpendTime", 1, true) then
		return false, "toPayload has no lastSpendAt"
	end
	local same = between(server, "local function samePayload", END)
	if not string.find(same, "Stamina.lastSpendSends(a.lastSpendAt, b.lastSpendAt, continuous)", 1, true) then
		return false, "samePayload ignores lastSpendAt"
	end
	local onState = between(client, "local function onPlayerState", END)
	if
		not string.find(
			onState,
			"lastSpendAt = Stamina.rebaseLastSpend(lastSpendAt, payload.lastSpendAt)",
			1,
			true
		)
	then
		return false, "onPlayerState doesn't re-base lastSpendAt"
	end
	local predict = between(client, "predictStamina = function", END)
	if
		not string.find(predict, "Stamina.tunedConfig()", 1, true)
		or not string.find(predict, "\t\tcfg\n\t)", 1, true)
	then
		return false, "predictStamina doesn't pass the tuned config"
	end
	if not string.find(predict, "lastSpendAt + cfg.RegenDelay", 1, true) then
		return false, "regenFrom not from the tuned config"
	end
	return true, "ok"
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

	test(
		"R-060 re-base row: a server touch spend at t = 0 -> client = server at 0.05 / 0.2 / 0.3 / 0.4",
		function()
			local ts = { 0.05, 0.2, 0.3, 0.4 }
			local client, server = rebaseModel(3, 0.05, ts, true)
			for i, t in ts do
				expect.near(client[i], server[i], 1e-6, `t = {t}`)
			end
			expect.near(server[3], 47, 1e-6, "no server regen before RegenDelay 0.3")
			expect.near(server[4], 47 + Config.Stamina.RegenPerSecond * 0.1, 1e-6, "0.1 s of regen at 0.4")
		end
	)

	test("R-060 mutation: without the re-base the t = 0.2 cell is high by RegenPerSecond x 0.15", function()
		local ts = { 0.2 }
		local client, server = rebaseModel(3, 0.05, ts, false)
		expect.near(
			client[1] - server[1],
			Config.Stamina.RegenPerSecond * 0.15,
			1e-6,
			"old client regenerates early"
		)
		expect.truthy(math.abs(client[1] - server[1]) > 1e-3, "the re-base row would fail")
	end)

	test(
		"R-060 Stamina.rebaseLastSpend: max of local / payload, bad payload values change nothing",
		function()
			local rows: { { any } } = {
				{ "local dive newer (dive 1.0, payload 0.5 at 1.05)", 1.0, 0.5, 1.0 },
				{ "server touch newer", 0.5, 1.0, 1.0 },
				{ "equal", 2, 2, 2 },
				{ "no local spend yet", -math.huge, 3, 3 },
				{ "field missing", 1.0, nil, 1.0 },
				{ "NaN", 1.0, 0 / 0, 1.0 },
				{ "+inf", 1.0, math.huge, 1.0 },
				{ "-inf", 1.0, -math.huge, 1.0 },
				{ "string", 1.0, "5", 1.0 },
			}
			for _, r in rows do
				expect.equal(Stamina.rebaseLastSpend(r[2], r[3]), r[4], r[1])
			end
		end
	)

	test("R-060 Stamina.lastSpendSends: discrete spends send, continuous drains don't", function()
		local rows: { { any } } = {
			{ "idle, unchanged", 1, 1, false, false },
			{ "idle, a touch spend (also at 0 stamina)", 1, 2, false, true },
			{ "first payload field", nil, 2, false, true },
			{ "sprinting / draining: moves every tick", 1, 1.0167, true, false },
		}
		for _, r in rows do
			expect.equal(Stamina.lastSpendSends(r[2], r[3], r[4]), r[5], r[1])
		end
	end)

	test(
		"R-060 tuned row: Tune Stamina.RegenPerSecond 12 -> idle 1 s after the delay predicts +12",
		function()
			Tune.withOverrides({ ["Stamina.RegenPerSecond"] = 12 }, function()
				local cfg = Stamina.tunedConfig()
				local got = Stamina.predict(50, "idle", 0, cfg.RegenDelay + 1, cfg.RegenDelay, SPRINT, cfg)
				expect.near(got, 62, 1e-9, "tuned regen")
				local untuned = Stamina.predict(50, "idle", 0, cfg.RegenDelay + 1, cfg.RegenDelay, SPRINT)
				expect.near(
					untuned,
					50 + Config.Stamina.RegenPerSecond,
					1e-9,
					"mutation: no cfg = Config's rate"
				)
				expect.truthy(math.abs(untuned - got) > 1e-3, "the tuned row tells them apart")
			end)
		end
	)

	test(
		"R-060 wiring (source): payload lastSpendAt, samePayload, onPlayerState re-base, tuned predict",
		function()
			local server = fs.readFile("src/server/Services/PlayerStateService.luau")
			local client = fs.readFile("src/client/Controllers/CharacterController.luau")
			local ok, why = wiringOk(server, client)
			expect.equal(ok, true, why)
			local mutants: { { string } } = {
				{ "server", "lastSpendAt = state.stamina.lastSpendTime", "lastSpendAt = nil" },
				{ "server", "Stamina.lastSpendSends(a.lastSpendAt, b.lastSpendAt, continuous)", "false" },
				{ "client", "lastSpendAt = Stamina.rebaseLastSpend(lastSpendAt, payload.lastSpendAt)", "" },
				{
					"client",
					"lastSpendAt + cfg.RegenDelay",
					'lastSpendAt + Tune.get("Stamina.RegenDelay")',
				},
			}
			for _, m in mutants do
				local sv, cl = server, client
				if m[1] == "server" then
					sv = (string.gsub(sv, string.gsub(m[2], "%p", "%%%0"), (string.gsub(m[3], "%%", "%%%%"))))
				else
					cl = (string.gsub(cl, string.gsub(m[2], "%p", "%%%0"), (string.gsub(m[3], "%%", "%%%%"))))
				end
				expect.equal((wiringOk(sv, cl)), false, `mutant caught: {m[2]}`)
			end
		end
	)

	test("R-149 refused dive keeps a server spend the payload already reported", function()
		local rows: { { any } } = {
			-- name, events, expected
			{
				"before 1.0, server spend 1.2 (payload at 1.35), dive at 1.3, refusal at 1.4 -> 1.2",
				{ { "spend", 1.0 }, { "dive", 1.3 }, { "payload", 1.2 }, { "refuse" } },
				1.2,
			},
			{
				"no server spend in between -> before, as R-134",
				{ { "spend", 1.0 }, { "payload", 1.0 }, { "dive", 1.3 }, { "refuse" } },
				1.0,
			},
			{
				"no spend at all, no payload -> -inf",
				{ { "dive", 1.3 }, { "refuse" } },
				-math.huge,
			},
			{
				"a server spend after the dive (1.5) stays 1.5",
				{ { "spend", 1.0 }, { "dive", 1.3 }, { "payload", 1.5 }, { "refuse" } },
				1.5,
			},
			{
				"a local jump spend after the dive (1.45) stays",
				{ { "spend", 1.0 }, { "dive", 1.3 }, { "payload", 1.2 }, { "spend", 1.45 }, { "refuse" } },
				1.45,
			},
			{
				"a bad payload field changes nothing",
				{ { "spend", 1.0 }, { "dive", 1.3 }, { "payload", 0 / 0 }, { "refuse" } },
				1.0,
			},
		}
		for _, r in rows do
			expect.equal(refusalModel(r[2], true), r[3], r[1])
		end
		-- mutation: the R-134 code (no server floor) loses the 1.2 spend
		local old = refusalModel(rows[1][2], false)
		expect.equal(old, 1.0, "mutation: without the max the refusal goes back to 1.0")
		expect.truthy(old ~= rows[1][3], "the first row tells them apart")
	end)

	test("R-149 DiveMath.spendAfterRefusal: server floor table", function()
		local rows: { { any } } = {
			-- name, lastSpendAt, diveAt, before, serverAt, expected
			{ "server spend between before and the dive", 1.3, 1.3, 1.0, 1.2, 1.2 },
			{ "server spend older than before", 1.3, 1.3, 1.0, 0.8, 1.0 },
			{ "no server spend", 1.3, 1.3, 1.0, -math.huge, 1.0 },
			{ "later local spend wins", 1.45, 1.3, 1.0, 1.2, 1.45 },
		}
		for _, r in rows do
			expect.equal(DiveMath.spendAfterRefusal(r[2], r[3], r[4], r[5]), r[6], r[1])
		end
	end)

	test(
		"R-149 wiring (source): serverLastSpendAt re-based in onPlayerState and passed to the refusal",
		function()
			local client = fs.readFile("src/client/Controllers/CharacterController.luau")
			local function ok(cl: string): boolean
				local onState = between(cl, "local function onPlayerState", END)
				local onRej = between(cl, "local function onActionRejected", END)
				return string.find(
					onState,
					"serverLastSpendAt = Stamina.rebaseLastSpend(serverLastSpendAt, payload.lastSpendAt)",
					1,
					true
				) ~= nil and string.find(onRej, "diveSpendBefore, serverLastSpendAt)", 1, true) ~= nil
			end
			expect.equal(ok(client), true, "wired")
			local mutants: { { string } } = {
				{ "serverLastSpendAt = Stamina.rebaseLastSpend(serverLastSpendAt, payload.lastSpendAt)", "" },
				{ "diveSpendBefore, serverLastSpendAt)", "diveSpendBefore, -math.huge)" },
			}
			for _, m in mutants do
				local cl = (
					string.gsub(client, string.gsub(m[1], "%p", "%%%0"), (string.gsub(m[2], "%%", "%%%%")))
				)
				expect.equal(ok(cl), false, `mutant caught: {m[1]}`)
			end
		end
	)
end
