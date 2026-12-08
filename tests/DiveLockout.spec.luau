--!strict
-- T-253 part C (SPIKED client dump, human 11:5x PM PST Dec 7): two recovery rules.
--   * Stamina.RechargePerSecond 34.5 -> 60 (SPIKED: +1 a 60 fps frame): holding V refills 0 -> 100 in 1.667 s, the
--     server tick (Stamina.tick) and the client prediction (Stamina.predict) alike, at 30 / 60 / 144 fps.
--   * Dive.Lockout 2 s from the last accepted dive's start (SPIKED: 1 s of motion + 1 s): DiveMath.lockedOut. A press
--     inside it does nothing (InputLogic.diveDecision -> "none", no air queue; tryDive re-checks a queued press), the
--     server refuses a start inside it with Net.ActionRejected reason "lockout" (nothing spent), and a bot's
--     diveAllowed asks the same rule. Rows at 1.99 / 2.01 s and +-1..3 frames around the edge at 30 / 60 / 144.
-- Mutants (each must fail a row): the old busy-only rule (1.15 s), a lockout measured from the dive's end, a client
-- that ignores the lockout, a server that only ignores (no refusal), the old 34.5 recharge.

local Config = require("../src/shared/Config")
local DiveMath = require("../src/shared/DiveMath")
local InputLogic = require("../src/shared/InputLogic")
local Stamina = require("../src/shared/Stamina")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")
local fs = require("@lune/fs")

local FPS_SET = { 30, 60, 144 }

-- server: ticks at `fps` from empty while holding V; the time it first reaches Max
local function serverFillTime(fps: number, cfg: Stamina.StaminaConfig): number
	local s = Stamina.new(0, cfg)
	s.value = 0
	s.lastSpendTime = 0
	local dt = 1 / fps
	local i = 0
	while s.value < cfg.Max - 1e-9 and i < fps * 30 do
		i += 1
		Stamina.tick(s, dt, i * dt, true)
	end
	return i * dt
end

-- the press decision the client makes (CharacterController's Q handler + tryDive), grounded, not diving
local function pressDives(t: number, lastAt: number?): boolean
	return InputLogic.diveDecision(true, false, false, DiveMath.lockedOut(t, lastAt)) == "now"
end

-- mutants of DiveMath.lockedOut
local function busyOnly(t: number, lastAt: number?): boolean
	return DiveMath.busy(t, lastAt)
end
local function fromEnd(t: number, lastAt: number?): boolean
	if not lastAt then
		return false
	end
	return t < lastAt + Config.Dive.Duration + Config.Dive.Recovery + Config.Dive.Lockout
end

return function(test)
	test("T-253 part C: Config RechargePerSecond 60, Dive.Lockout 2 (TuneList)", function()
		expect.near(Config.Stamina.RechargePerSecond, 60, 1e-12, "V recharge 60 /s (was 34.5)")
		expect.near(Config.Dive.Lockout, 2, 1e-12, "Dive.Lockout 2 s")
		expect.near(Tune.get("Dive.Lockout"), 2, 1e-12, "listed in TuneList (Tune.get reads it)")
		expect.truthy(
			Config.Dive.Lockout >= Config.Dive.Duration + Config.Dive.Recovery,
			"the lockout outlasts the dive itself"
		)
	end)

	test(
		"T-253 part C: V-hold refills 0 -> 100 in 1.667 s at 30 / 60 / 144 (server tick = client predict)",
		function()
			local cfg = Stamina.tunedConfig()
			for _, fps in FPS_SET do
				local t = serverFillTime(fps, cfg)
				expect.near(t, 100 / 60, 1 / fps + 1e-9, `{fps} fps: full within a frame of 1.667 s`)
				local justBefore =
					Stamina.predict(0, "recharge", 0, 100 / 60 - 1 / fps, cfg.RegenDelay, 0, cfg)
				expect.truthy(justBefore < cfg.Max, `{fps} fps: not full a frame early ({justBefore})`)
				local at = Stamina.predict(0, "recharge", 0, 100 / 60, cfg.RegenDelay, 0, cfg)
				expect.near(at, cfg.Max, 1e-6, `{fps} fps: client predicts full at 1.667 s`)
			end
			-- mutant: the old 34.5 recharge takes 2.9 s
			local old = table.clone(cfg)
			old.RechargePerSecond = 34.5
			expect.truthy(serverFillTime(60, old) > 2.5, "mutant 34.5 fails the 1.667 s row")
		end
	)

	test(
		"T-253 part C: a dive press at 1.99 s is ignored, at 2.01 s dives (30 / 60 / 144 frame edges)",
		function()
			local last = 10
			expect.equal(pressDives(last + 1.99, last), false, "1.99 s: nothing")
			expect.equal(pressDives(last + 2.01, last), true, "2.01 s: dives")
			expect.equal(pressDives(last + 1.0, last), false, "inside the dive's own recovery span")
			expect.equal(pressDives(last + 2.0, last), true, "exactly 2 s: allowed (half-open)")
			expect.equal(pressDives(last - 0.05, last), false, "a claim older than the accepted dive: locked")
			expect.equal(pressDives(5, nil), true, "no dive yet")
			for _, fps in FPS_SET do
				local f = 1 / fps
				for k = 1, 3 do
					expect.equal(pressDives(last + 2 - k * f, last), false, `{fps} fps: -{k} frames`)
					expect.equal(pressDives(last + 2 + k * f, last), true, `{fps} fps: +{k} frames`)
				end
			end
			-- the air press is not queued inside the lockout either
			expect.equal(
				InputLogic.diveDecision(false, false, false, DiveMath.lockedOut(last + 1.5, last)),
				"none"
			)
			expect.equal(
				InputLogic.diveDecision(false, false, false, DiveMath.lockedOut(last + 2.5, last)),
				"queue"
			)
		end
	)

	test(
		"T-253 part C: a tuned lockout below the dive never lets a dive start inside a running one",
		function()
			Tune.withOverrides({ ["Dive.Lockout"] = 0 }, function()
				local busyEnd = Config.Dive.Duration + Config.Dive.Recovery
				expect.equal(DiveMath.lockedOut(busyEnd - 0.01, 0), true, "still running")
				expect.equal(DiveMath.lockedOut(busyEnd + 0.01, 0), false, "after the dive")
			end)
			Tune.withOverrides({ ["Dive.Lockout"] = 3 }, function()
				expect.equal(DiveMath.lockedOut(2.99, 0), true, "live-tuned 3 s")
				expect.equal(DiveMath.lockedOut(3.01, 0), false)
			end)
		end
	)

	test(
		"T-253 part C mutants: busy-only, from-the-end and a client ignoring the lockout fail the rows",
		function()
			local last = 10
			expect.equal(
				busyOnly(last + 1.99, last),
				false,
				"busy-only lets 1.99 through (the row says locked)"
			)
			expect.equal(DiveMath.lockedOut(last + 1.99, last), true)
			expect.equal(
				fromEnd(last + 2.01, last),
				true,
				"from-the-end still locks 2.01 (the row says free)"
			)
			expect.equal(DiveMath.lockedOut(last + 2.01, last), false)
			expect.equal(
				InputLogic.diveDecision(true, false, false, nil),
				"now",
				"a client that never passes the lockout dives at 1.99"
			)
		end
	)

	test(
		"T-253 part C: the server refuses with reason 'lockout'; the client, the bot and the refusal wiring",
		function()
			local server = fs.readFile("src/server/Services/PlayerStateService.luau")
			local startDive = string.match(server, "local function startDive%(.-\nend\n") or ""
			expect.truthy(
				string.find(startDive, "DiveMath.lockedOut(at, state.diveAt)", 1, true) ~= nil,
				"server asks lockedOut"
			)
			expect.truthy(
				string.find(startDive, 'reason = "lockout"', 1, true) ~= nil,
				"refusal reason lockout"
			)
			expect.truthy(
				string.find(startDive, "DiveMath.busy(", 1, true) == nil,
				"mutant: the old ignore-while-busy rule is gone"
			)
			local lockAt = string.find(startDive, "lockedOut", 1, true) or math.huge
			local spendAt = string.find(startDive, "spendWithAllowance", 1, true) or 0
			expect.truthy(lockAt < spendAt, "the lockout is judged before any stamina is spent")
			local lockBlock = string.sub(startDive, lockAt, spendAt)
			expect.truthy(
				string.find(lockBlock, "fireClient(player, rejectedRemote", 1, true) ~= nil,
				"refused, not ignored"
			)

			local client = fs.readFile("src/client/Controllers/CharacterController.luau")
			local tryDive = string.match(client, "local function tryDive%(.-\nend\n") or ""
			expect.truthy(
				string.find(tryDive, "DiveMath.lockedOut(GameClock.now(), lastDiveAt)", 1, true) ~= nil,
				"tryDive re-checks (a queued press)"
			)
			expect.truthy(
				string.find(tryDive, "lastDiveAt = diveAt", 1, true) ~= nil,
				"a dive start sets lastDiveAt"
			)
			expect.truthy(
				string.find(
					client,
					"DiveMath.lockedOut(GameClock.now(), lastDiveAt) -- T-253 part C",
					1,
					true
				) ~= nil,
				"the Q press passes the lockout to diveDecision"
			)
			local refusal = string.match(client, "local function onActionRejected%(.-\nend\n") or ""
			expect.truthy(
				string.find(refusal, "lastDiveAt = prevDiveAt", 1, true) ~= nil,
				"a refused dive gives the lockout back"
			)

			local bot = fs.readFile("src/server/Services/BotService.luau")
			expect.truthy(
				string.find(bot, "not DiveMath.lockedOut(g, (PlayerStateService:GetDive(b.bot)))", 1, true)
					~= nil,
				"a bot's diveAllowed asks the same rule"
			)
			-- the refusal payload passes the client's matcher (any reason)
			expect.equal(DiveMath.isRefusalOf({ kind = "Dive", reason = "lockout", at = 12.5 }, 12.5), true)
		end
	)
end
