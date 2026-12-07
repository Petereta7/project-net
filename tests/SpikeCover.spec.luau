--!strict
-- R-110: with the limits off, a defender the hitter's take-off read sent elsewhere (a T-090 commit or pre-dive)
-- re-commits on the real spike. The spike's replan already re-reads the real path with no delay; what failed
-- (tools/ce_split, 60 x set) was the planner's dive: diveTask aims one dive (70 % of the lunge at the descent through
-- 1.6), which on a fast spike has to start before `now`, so no bot owned a ball the audit's reach model (and a shorter
-- lunge) reaches. Bot.AttackCoverWindow 1 lets an attack ball (Spike / Feint) use R-108's dive window too.
-- The scenes: six log cases (seeds 8500-8502 on 743bc63, reachable committed_elsewhere, audit slack 0.010-0.112 s;
-- the sharp cross from the pin that lands near the middle of the court is most of them). The defence stands where it
-- stood at the spike frame (tools/match_replay --stop; the airborne hitter / blocker out of play), `committed` = the
-- defenders that held a commit / pre-dive toward another read cell there. Rows:
--   * switch on: each case is played by a dive of a committed defender (the read missed; it re-commits);
--   * switch 0 (the old hash): every case goes unowned (the audit's not_assigned in a drill: no task before the
--     spike), as in the logs;
--   * mutation: BotBrain.windowDive stubbed out -> unowned again;
--   * BotBrain.coverWindow: which touch kinds search the window, per switch.

local BotBrain = require("../src/shared/BotBrain")
local MatchLog = require("../src/shared/MatchLog")
local MatchSim = require("./MatchSim")
local Tune = require("../src/shared/Tune")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local V = Vector3.new
local OUT_A = V(-50, 3, 25)
local OUT_B = V(50, 3, 25)

type LogCase = {
	name: string,
	hitter: number,
	defending: string,
	place: { [number]: Vector3 },
	committed: { number },
	contact: Vector3,
	v0: Vector3,
}

-- stylua: ignore
local LOG_CASES: { LogCase } = {
	{
		name = "8500-1295 (sharp cross, slack 0.010)",
		hitter = 5,
		defending = "B",
		place = { [1] = V(-12.1, 3, -10.8), [2] = V(-13.4, 3, -18.6), [3] = V(-8.4, 3, -14.2), [4] = V(-23.4, 3, 8.2), [5] = OUT_A, [6] = V(-32.0, 3, -28.5), [101] = V(48.0, 3, 29.0), [102] = V(38.2, 3, 7.5), [103] = V(37.2, 3, -20.2), [104] = OUT_B, [105] = V(14.5, 3, -12.9), [106] = V(10.8, 3, 11.8) },
		committed = { 105, 106 },
		contact = V(-7.13, 16.886, -25.03),
		v0 = V(73.72, -53.362, 106.385),
	},
	{
		name = "8500-15465 (slack 0.104)",
		hitter = 2,
		defending = "B",
		place = { [1] = V(-11.8, 3, -7.3), [2] = OUT_A, [3] = V(-9.1, 3, -13.6), [4] = V(-32.0, 3, -28.5), [5] = V(-14.1, 3, -16.2), [6] = V(-37.5, 3, 9.2), [101] = V(38.3, 3, -18.9), [102] = OUT_B, [103] = V(14.2, 3, -10.3), [104] = V(9.3, 3, 12.9), [105] = V(48.0, 3, 29.0), [106] = V(40.5, 3, 7.2) },
		committed = { 103, 104 },
		contact = V(-7.039, 19.153, -20.685),
		v0 = V(87.925, -81.289, 20.96),
	},
	{
		name = "8501-12717 (slack 0.112)",
		hitter = 5,
		defending = "B",
		place = { [1] = V(-8.3, 3, -10.9), [2] = V(-14.0, 3, -17.1), [3] = V(-43.7, 3, -11.8), [4] = V(-36.6, 3, 1.3), [5] = OUT_A, [6] = V(-18.1, 3, -10.5), [101] = V(6.4, 3, -5.6), [102] = V(4.0, 3, 20.0), [103] = V(42.0, 3, 22.0), [104] = V(52.0, 3, -0.0), [105] = V(42.0, 3, -22.0), [106] = OUT_B },
		committed = { 101 },
		contact = V(-7.098, 18.735, -22.179),
		v0 = V(81.32, -70.86, 45.801),
	},
	{
		name = "8502-4408 (slack 0.024)",
		hitter = 104,
		defending = "A",
		place = { [1] = V(-9.7, 3, -6.5), [2] = V(-48.0, 3, -29.0), [3] = V(-42.6, 3, -9.8), [4] = V(-26.0, 3, 19.7), [5] = V(-7.2, 3, -11.9), [6] = OUT_A, [101] = V(18.0, 3, 5.0), [102] = V(9.0, 3, 11.0), [103] = V(32.0, 3, 19.0), [104] = OUT_B, [105] = V(9.0, 3, -1.0), [106] = V(13.1, 3, -19.6) },
		committed = { 1, 4 },
		contact = V(11.536, 19.379, 5.049),
		v0 = V(-104.821, -59.469, 29.915),
	},
	{
		name = "8500-5989 (sharp cross, pre-dive, slack 0.013)",
		hitter = 2,
		defending = "B",
		place = { [1] = V(-12.6, 3, -11.8), [2] = OUT_A, [3] = V(-10.6, 3, -24.6), [4] = V(-32.0, 3, -28.5), [5] = V(-10.9, 3, -16.5), [6] = V(-37.5, 3, 7.2), [101] = V(35.4, 3, -25.7), [102] = OUT_B, [103] = V(14.6, 3, -12.9), [104] = V(10.8, 3, 12.8), [105] = V(48.0, 3, 29.0), [106] = V(38.4, 3, 7.4) },
		committed = { 103, 104 },
		contact = V(-7.393, 17.214, -25.103),
		v0 = V(74.175, -53.988, 105.752),
	},
	{
		name = "8501-4485 (sharp cross, pre-dive, slack 0.013)",
		hitter = 4,
		defending = "B",
		place = { [1] = V(-8.9, 3, 18.5), [2] = V(-18.9, 3, 12.0), [3] = V(-32.0, 3, 11.3), [4] = OUT_A, [5] = V(-26.8, 3, 4.8), [6] = V(-9.4, 3, 15.7), [101] = OUT_B, [102] = V(41.0, 3, 25.4), [103] = V(37.9, 3, -7.0), [104] = V(48.0, 3, -29.0), [105] = V(11.0, 3, -11.8), [106] = V(14.7, 3, 13.1) },
		committed = { 102, 105, 106 },
		contact = V(-7.17, 17.031, 25.337),
		v0 = V(73.255, -53.241, -106.767),
	},
}

-- Plays one case from the spike; returns "played" + the touch kind + the player, or the audit's miss reason
-- ("unreachable" when the audit says nobody could) + its detail.
local function play(c: LogCase): (string, string, number?)
	local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = 110, record = true, crn = true })
	MatchSim.drill(sim, {
		key = 110,
		serving = c.defending,
		place = c.place,
		lead = {
			{
				bot = c.hitter,
				kind = "Spike",
				rule = "Spike",
				contact = c.contact,
				v0 = c.v0,
				feel = "Spike",
			},
		},
		stop = function(s)
			return s.rally.possession == c.defending and s.rally.touches >= 1
		end,
	})
	local result, detail = "none", ""
	for _, line in sim.events do
		local e = MatchLog.decode(line) :: any
		if e.ev == "touch" and e.accepted and e.team == c.defending and e.frame > 0 then
			return "played", e.kind, e.who
		elseif e.ev == "miss" and e.team == c.defending then
			result = if e.reachable then e.reason else "unreachable"
			detail = `{e.reason} slack {string.format("%.3f", e.slack)} bot {e.bot}`
		end
	end
	return result, detail, nil
end

-- T-141: the three sharp-cross cases missed by 0.010 - 0.013 s in the logs; the bigger ball's hitboxes (radius 0.9375,
-- +0.1875 reach) let a plain receive (no dive window) play them now. The other three stay unowned.
local function sharpCross(c: LogCase): boolean
	return string.find(c.name, "sharp cross", 1, true) ~= nil
end

local function unowned(label: string)
	local receives = 0
	for _, c in LOG_CASES do
		local r, d = play(c)
		if sharpCross(c) then
			expect.equal(r, "played", `{label} {c.name}: {d}`)
			expect.equal(d, "Receive", `{label} {c.name}: a plain receive, never the window dive`)
			receives += 1
		else
			expect.equal(r, "not_assigned", `{label} {c.name}: {d}`)
		end
	end
	expect.equal(receives, 3, `{label}: the three sharp-cross cases`)
end

-- T-229 (live ball): each case's placement and contact with the spike TouchMath.buildSpikeTo builds on today's Config
-- (c266769b) to a landing found by a scan (Dec 6): every landing on the defending half (|x| 4 .. 58, z -28 .. 28, step
-- 4) x power 1 / 0.8 / 0.6, kept where all three R-110 properties hold together (played by a committed defender's Dive
-- at the default; not_assigned at AttackCoverWindow 0 + DiveSearch 0; not_assigned with windowDive stubbed out +
-- DiveSearch 0). Cells kept per case (of 3 powers): 35 / 50 / 42 / 26 / 40 / 48; the band is a narrow slack ring, so no
-- step-4 full-power cell is interior on all 4 sides except case 3's. Twin = the full-power cell with the most kept
-- neighbours (of 8). On today's spike each twin is a window dive (the pinned rows' T-141 plain receive of the sharp
-- crosses is the old ball's; the twins assert the R-110 property itself). Mutants: the third twin row is the pinned
-- mutation (windowDive stubbed out); BotBrain.coverWindow always true (the switch ignored) fails the switch-0 row,
-- pinned and live (T-229, by hand).
-- stylua: ignore
local LIVE: { [string]: { land: Vector3, power: number, who: number } } = {
	["8500-1295 (sharp cross, slack 0.010)"] = { land = V(28, 0, -16), power = 1, who = 105 }, -- 4 of 8 neighbours
	["8500-15465 (slack 0.104)"] = { land = V(24, 0, 8), power = 1, who = 104 }, -- 5
	["8501-12717 (slack 0.112)"] = { land = V(24, 0, 0), power = 1, who = 101 }, -- 8
	["8502-4408 (slack 0.024)"] = { land = V(-32, 0, 4), power = 1, who = 1 }, -- 3
	["8500-5989 (sharp cross, pre-dive, slack 0.013)"] = { land = V(24, 0, 8), power = 1, who = 103 }, -- 5
	["8501-4485 (sharp cross, pre-dive, slack 0.013)"] = { land = V(24, 0, -4), power = 1, who = 105 }, -- 4
}

local function liveCases(): { LogCase }
	local out = {}
	for _, c in LOG_CASES do
		local l = LIVE[c.name]
		local side = if c.contact.X < 0 then -1 else 1
		local traj = TouchMath.buildSpikeTo(c.contact, l.land, l.power, side, 0)
		assert(traj, `{c.name}: buildSpikeTo to {l.land}`)
		local cc = table.clone(c)
		cc.v0 = traj.v0
		table.insert(out, cc)
	end
	return out
end

local function liveUnowned(label: string)
	for _, c in liveCases() do
		local r, d = play(c)
		expect.equal(r, "not_assigned", `{label} {c.name} (live ball): {d}`)
	end
end

return function(test)
	-- T-226: rows replaying scenes / log cases / MatchSim counts found on the spike before T-226 (tests/SpikePre226)
	test = require("./SpikePre226")(test, {
		"R-110: the log cases are played by a committed defender's dive (it re-commits on the real spike)",
		"R-110: Bot.AttackCoverWindow 0 (the old hash) = the log cases go unowned, as in the logs (T-141: the sharp crosses are received)",
		"R-110 mutation: without the window dive the log cases go unowned again (T-141: the sharp crosses are received)",
	})
	test = require("./BallTime1")(test, {
		"R-110: Bot.AttackCoverWindow 0 (the old hash) = the log cases go unowned, as in the logs (T-141: the sharp crosses are received)",
		"R-110 mutation: without the window dive the log cases go unowned again (T-141: the sharp crosses are received)",
	})
	-- R-184 (T-155 one ball, off tests/OldBall): at the default TimeScale 0.85 five cases are played by a committed
	-- defender's window dive (not_assigned at switch 0), and 8500-1295's sharp cross by a plain receive of committed
	-- defender 106, which plays it at switch 0 too (the window has no part in it; T-141's bigger ball, as below).
	test(
		"R-110: the log cases are played by a committed defender's dive (it re-commits on the real spike)",
		function()
			expect.equal(Tune.get("Bot.AttackCoverWindow"), 1, "on by default")
			local received = { ["8500-1295 (sharp cross, slack 0.010)"] = true }
			for _, c in LOG_CASES do
				local r, d, who = play(c)
				expect.equal(r, "played", `{c.name}: {d}`)
				if received[c.name] then
					-- A-188 (Bot.CallPrevOwner 1, the default): defender 105, which owned the ball before the spike's
					-- re-plan, keeps it and digs it with a dive; the plain receive by 106 below is CallPrevOwner 0.
					expect.equal(d, "Dive", `{c.name}: the old owner keeps it (CallPrevOwner 1)`)
					local rp, dp, whop = Tune.withOverrides({ ["Bot.CallPrevOwner"] = 0 }, play, c)
					expect.equal(rp, "played", `{c.name} at CallPrevOwner 0: {dp}`)
					expect.equal(dp, "Receive", `{c.name}: a plain receive on the one ball (CallPrevOwner 0)`)
					local r0, d0, who0 = Tune.withOverrides(
						{ ["Bot.AttackCoverWindow"] = 0, ["Bot.CallPrevOwner"] = 0 },
						play,
						c
					)
					expect.equal(r0, "played", `{c.name} at switch 0: {d0}`)
					expect.equal(d0, "Receive", `{c.name} at switch 0`)
					expect.equal(who0, whop, `{c.name}: the same receiver at switch 0`)
				else
					expect.equal(d, "Dive", `{c.name}: no run makes it`)
				end
				expect.truthy(
					table.find(c.committed, who :: number) ~= nil,
					`{c.name}: played by {who}, not a committed defender`
				)
			end
		end
	)

	test(
		"R-110: Bot.AttackCoverWindow 0 (the old hash) = the log cases go unowned, as in the logs (T-141: the sharp crosses are received)",
		function()
			local ok, err = pcall(function()
				-- A-187: on the old dive path (DiveSearch 0); the search dives these without the window
				Tune.withOverrides({ ["Bot.AttackCoverWindow"] = 0, ["Bot.DiveSearch"] = 0 }, function()
					unowned("switch 0")
				end)
			end)
			assert(ok, err)
		end
	)

	test(
		"R-110 mutation: without the window dive the log cases go unowned again (T-141: the sharp crosses are received)",
		function()
			local real = BotBrain.windowDive
			BotBrain.windowDive = function(): BotBrain.Task?
				return nil
			end
			local ok, err = pcall(function()
				Tune.withOverrides({ ["Bot.DiveSearch"] = 0 }, function() -- A-187: the windowDive path
					unowned("mutation")
				end)
			end)
			BotBrain.windowDive = real
			assert(ok, err)
		end
	)

	test(
		"R-110: the log cases are played by a committed defender's dive (it re-commits on the real spike) (live ball)",
		function()
			expect.equal(Tune.get("Bot.AttackCoverWindow"), 1, "on by default")
			for _, c in liveCases() do
				local r, d, who = play(c)
				expect.equal(r, "played", `{c.name}: {d}`)
				expect.equal(d, "Dive", `{c.name}: no run makes it`)
				expect.truthy(
					table.find(c.committed, who :: number) ~= nil,
					`{c.name}: played by {who}, not a committed defender`
				)
				expect.equal(who, LIVE[c.name].who, `{c.name}: the scan's diver`)
			end
		end
	)

	test(
		"R-110: Bot.AttackCoverWindow 0 (the old hash) = the log cases go unowned, as in the logs (live ball)",
		function()
			Tune.withOverrides(
				{ ["Bot.AttackCoverWindow"] = 0, ["Bot.DiveSearch"] = 0 },
				liveUnowned,
				"switch 0"
			)
		end
	)

	test("R-110 mutation: without the window dive the log cases go unowned again (live ball)", function()
		local real = BotBrain.windowDive
		BotBrain.windowDive = function(): BotBrain.Task?
			return nil
		end
		local ok, err = pcall(Tune.withOverrides, { ["Bot.DiveSearch"] = 0 }, liveUnowned, "mutation")
		BotBrain.windowDive = real
		assert(ok, err)
	end)

	test(
		"R-110: BotBrain.coverWindow: Spike / Feint by Bot.AttackCoverWindow, Block by Bot.BlockCoverWindow",
		function()
			for _, k in { "Spike", "Feint", "Block" } do
				expect.equal(BotBrain.coverWindow(k), true, k)
			end
			for _, k in { "Receive", "Set", "Serve", "Dive" } do
				expect.equal(BotBrain.coverWindow(k), false, k)
			end
			expect.equal(BotBrain.coverWindow(nil), false, "nil")
			Tune.withOverrides({ ["Bot.AttackCoverWindow"] = 0 }, function()
				expect.equal(BotBrain.coverWindow("Spike"), false, "Spike, switch 0")
				expect.equal(BotBrain.coverWindow("Feint"), false, "Feint, switch 0")
				expect.equal(BotBrain.coverWindow("Block"), true, "Block keeps its own switch")
			end)
			Tune.withOverrides({ ["Bot.BlockCoverWindow"] = 0 }, function()
				expect.equal(BotBrain.coverWindow("Block"), false, "Block, its switch 0")
				expect.equal(BotBrain.coverWindow("Spike"), true, "Spike keeps its own switch")
			end)
		end
	)
end
