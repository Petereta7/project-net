--!strict
-- MatchFlow (T-131 slice 2a): the live server's match flow (BotService) around Rules' match format: which pause comes
-- after a point, who serves next, the banner, the scoreboard attributes and line, the owner "setscore" debug.

local Config = require("../src/shared/Config")
local MatchFlow = require("../src/shared/MatchFlow")
local Rules = require("../src/shared/Rules")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")
local fs = require("@lune/fs")

local DELAYS: MatchFlow.Delays = { point = 2, set = 5, match = 10 }

-- Plays `sides` ("A" / "B" per rally, the winner's court side); returns the last outcome.
local function play(m: Rules.Match, sides: string, liveSwap: boolean): MatchFlow.Outcome
	local last: MatchFlow.Outcome? = nil
	for i = 1, #sides do
		last = MatchFlow.point(m, string.sub(sides, i, i) :: any, liveSwap)
	end
	return last :: MatchFlow.Outcome
end

return function(test)
	test("T-131 2a: a mid-set point -> point pause, the rally winner serves, no banner", function()
		local m = MatchFlow.new("B")
		local o = MatchFlow.point(m, "A", false)
		expect.equal(o.team, "A")
		expect.equal(o.pause, "point")
		expect.equal(o.nextServing, "A")
		expect.equal(o.banner, nil)
		expect.equal(o.swap, false)
		expect.equal(MatchFlow.delay(o, DELAYS), 2)
		o = MatchFlow.point(m, "B", false)
		expect.equal(o.nextServing, "B")
		expect.equal(m.score.A, 1)
		expect.equal(m.score.B, 1)
	end)

	test(
		"T-131 2a: set 1 at 24-24 -> 25-24 plays on -> 26-24: set pause, banner, set 2's first server, sides stay",
		function()
			local m = MatchFlow.new("B")
			play(m, string.rep("AB", 24), false)
			local o = MatchFlow.point(m, "A", false)
			expect.equal(o.pause, "point", "25-24 plays on")
			o = MatchFlow.point(m, "A", false)
			expect.equal(o.pause, "set")
			expect.equal(o.point.setWinner, "A")
			expect.equal(o.banner, "Set 1 — Team 1")
			expect.equal(MatchFlow.delay(o, DELAYS), 2 + 5, "A-119 (1): the point pause, then the SetBreak")
			expect.equal(o.swap, false, "slice 2a: no physical swap")
			expect.equal(m.swapped, false, "slice 2a: team = side for the whole match")
			expect.equal(m.set, 2)
			expect.equal(m.sets.A, 1)
			expect.equal(m.score.A, 0)
			-- B served first in set 1 -> A serves first in set 2 (Q-075), on side A
			expect.equal(o.nextServing, "A")
			expect.equal(MatchFlow.sideScore(m).A, 0)
		end
	)

	test("T-131 2a: with liveSwap the set swaps and the next server is named by its new side", function()
		local m = MatchFlow.new("B")
		local o = play(m, string.rep("A", 25), true)
		expect.equal(o.pause, "set")
		expect.equal(o.swap, true)
		expect.equal(m.swapped, true)
		-- team A serves first in set 2 and plays on side B now
		expect.equal(o.nextServing, "B")
		-- a rally won on side B is a point for team A
		local p = MatchFlow.point(m, "B", true)
		expect.equal(p.team, "A")
		expect.equal(MatchFlow.sideScore(m).B, 1)
		expect.equal(MatchFlow.sideScore(m).A, 0)
	end)

	test(
		"T-131 2a: 2-1 match: set 3 to 15 served by the team that received first in set 1; match pause + banner",
		function()
			local m = MatchFlow.new("B")
			play(m, string.rep("A", 25), false)
			local o = play(m, string.rep("B", 25), false)
			expect.equal(o.banner, "Set 2 — Team 2")
			expect.equal(m.set, 3)
			expect.equal(o.nextServing, "A", "set 3: the team that didn't serve first in set 1")
			play(m, string.rep("AB", 14), false)
			o = MatchFlow.point(m, "B", false)
			expect.equal(o.pause, "point", "15-14 plays on")
			o = MatchFlow.point(m, "B", false)
			expect.equal(o.pause, "match")
			expect.equal(o.point.matchWinner, "B")
			expect.equal(o.banner, "Team 2 wins the match 2-1")
			expect.equal(MatchFlow.delay(o, DELAYS), 10)
			expect.equal(o.nextServing, "B", "the next match: no toss given -> set 1's toss again")
			expect.equal(m.winner, "B")
			expect.equal(m.sets.B, 2)
			-- A-119 (4): a point after the end never reaches Rules.matchPoint: the caller gates on canScore
			expect.equal(MatchFlow.canScore(m), false)
			expect.equal((pcall(MatchFlow.point, m, "A", false)), false, "ungated it would assert")
			expect.equal(MatchFlow.canScore(MatchFlow.new("A")), true)
		end
	)

	test("T-131 2a: 2-0 match: no third set; the next match's first server = the fresh toss", function()
		for _, toss in { "A", "B" } do
			local m = MatchFlow.new("A")
			play(m, string.rep("A", 25), false)
			play(m, string.rep("A", 24), false)
			local o = MatchFlow.point(m, "A", false, nil, toss :: any)
			expect.equal(o.pause, "match")
			expect.equal(o.banner, "Team 1 wins the match 2-0")
			expect.equal(m.set, 2)
			expect.equal(o.nextServing, toss, `toss {toss}`)
		end
		-- the toss is only read at the match end
		local m = MatchFlow.new("A")
		expect.equal(MatchFlow.point(m, "B", false, nil, "A").nextServing, "B")
	end)

	test("T-131 2a: scoreboard attributes and line (no match = hidden; malformed = 0 / hidden)", function()
		local A = MatchFlow.ATTR
		local none = MatchFlow.attributes(nil)
		expect.equal(none[A.Set], 0)
		expect.equal(none[A.Banner], "")
		expect.equal(
			MatchFlow.scoreLine(function(k)
				return none[k]
			end),
			nil
		)
		local m = MatchFlow.new("B")
		play(m, string.rep("A", 25) .. "AAABB", false)
		local attrs = MatchFlow.attributes(m, "Set 1 — Team 1")
		expect.equal(attrs[A.Set], 2)
		expect.equal(attrs[A.PointsA], 3)
		expect.equal(attrs[A.PointsB], 2)
		expect.equal(attrs[A.SetsA], 1)
		expect.equal(attrs[A.SetsB], 0)
		expect.equal(attrs[A.Banner], "Set 1 — Team 1")
		local line = MatchFlow.scoreLine(function(k)
			return attrs[k]
		end)
		expect.equal(line, "Set 2   Team 1  3  (1)  —  (0)  2  Team 2")
		expect.equal(
			MatchFlow.scoreLine(function(k)
				return if k == A.Set then "2" else nil
			end),
			nil
		)
		expect.equal(
			MatchFlow.scoreLine(function(k)
				return if k == A.Set then 1 else "x"
			end),
			"Set 1   Team 1  0  (0)  —  (0)  0  Team 2"
		)
		-- every attribute the server writes has a value of the right type
		for _, key in A do
			expect.truthy(attrs[key] ~= nil, key)
		end
	end)

	test("T-131 2a: owner setscore: 24-23 then one point ends the set; refusals", function()
		local m = MatchFlow.new("B")
		local ok, why = MatchFlow.setScore(m, 24, 23, 0, 0, false)
		expect.truthy(ok, why)
		local o = MatchFlow.point(m, "A", false)
		expect.equal(o.pause, "set")
		expect.equal(o.banner, "Set 1 — Team 1")
		-- sets 1-1 -> the deciding set to 15
		ok = MatchFlow.setScore(m, 14, 13, 1, 1, false)
		expect.truthy(ok)
		expect.equal(m.set, 3)
		o = MatchFlow.point(m, "B", false)
		expect.equal(o.pause, "point", "14-14 in set 3")
		o = MatchFlow.point(m, "B", false)
		expect.equal(o.pause, "point", "15-14 in set 3")
		o = MatchFlow.point(m, "B", false)
		expect.equal(o.pause, "match", "16-14 in set 3")
		-- a finished match can be jumped back into
		ok = MatchFlow.setScore(m, 0, 0, 0, 0, false)
		expect.truthy(ok)
		expect.equal(m.winner, nil)
		expect.equal(m.set, 1)
		-- liveSwap: set 2 is played swapped
		ok = MatchFlow.setScore(m, 3, 4, 1, 0, true)
		expect.truthy(ok)
		expect.equal(m.swapped, true)
		local refused: { { any } } = {
			{ 25, 23, 0, 0 }, -- already a won set
			{ 15, 13, 1, 1 }, -- set 3 is to 15
			{ -1, 0, 0, 0 },
			{ 1.5, 0, 0, 0 },
			{ 100, 0, 0, 0 },
			{ "24", 23, 0, 0 },
			{ 0, 0, 2, 0 }, -- 2 sets = the match is over
			{ 0, 0, nil, 0 },
		}
		for _, r in refused do
			local before = table.clone(m.score)
			local good, reason = MatchFlow.setScore(m, r[1], r[2], r[3], r[4], false)
			expect.equal(good, false, `{r[1]}-{r[2]} sets {r[3]}-{r[4]}`)
			expect.truthy(type(reason) == "string")
			expect.equal(m.score.A, before.A, "a refusal leaves the match unchanged")
		end
	end)

	test(
		"R-181: setscore only in the point pause: a live rally / pending serve is refused, the pause allows it",
		function()
			-- matchOn, nextServeAt -> allowed
			local cases: { { any } } = {
				{ true, nil, false }, -- a rally is live or its serve is pending
				{ true, 12.5, true }, -- the point / set / match pause: a serve is armed
				{ true, 0, true },
				{ false, nil, true }, -- no match running
				{ false, 3, true },
			}
			for _, c in cases do
				local ok, why = MatchFlow.setScoreAllowed(c[1], c[2])
				expect.equal(ok, c[3], `matchOn {c[1]} nextServeAt {c[2]}`)
				if ok then
					expect.equal(why, nil)
				else
					expect.equal(why, "setscore: only in the point pause (between rallies)")
				end
			end
			-- BotService: the gate runs first in the setscore branch, before anything changes (score, sides, rally), and
			-- the refusal returns false with a print instead of an assert
			local bot = (string.gsub(fs.readFile("src/server/Services/BotService.luau"), "%-%-[^\n]*", ""))
			local branch = string.find(bot, 'op == "setscore" then', 1, true)
			expect.truthy(branch ~= nil, "the setscore branch")
			local nextBranch = string.find(bot, 'op == "rally" then', branch :: number, true) :: number
			local body = string.sub(bot, branch :: number, nextBranch)
			local gate =
				string.find(body, "MatchFlow.setScoreAllowed(state.matchOn, state.nextServeAt)", 1, true)
			expect.truthy(gate ~= nil, "the branch asks MatchFlow.setScoreAllowed")
			local refuse = string.find(
				body,
				"if not allowed then%s+print%(`%[NET%] BotDebug {refusal}`%)%s+return false%s+end"
			)
			expect.truthy(refuse ~= nil, "a refusal prints and returns false")
			for _, change in
				{ "MatchFlow.setScore(", "applySides()", "Rules.newRally(", "publishMatch()", "score =" }
			do
				local at = string.find(body, change, 1, true)
				expect.truthy(at ~= nil and at > (refuse :: number), `{change} only after the gate`)
			end
		end
	)

	test("T-131 2a: the pauses are TuneList values (Match group)", function()
		local paths = {}
		for _, e in TuneList.Entries do
			paths[e.path] = e.group
		end
		expect.equal(paths["Rules.SetBreak"], "Match")
		expect.equal(paths["Rules.MatchEndDuration"], "Match")
		expect.equal(Tune.get("Rules.MatchEndDuration"), Config.Rules.MatchEndDuration)
	end)

	-- Mutation: a flow that forgets to undo Rules.matchPoint's swap (no physical swap) scores set 2's rallies won on
	-- side A for team B. The real flow keeps team = side.
	test("T-131 2a: mutation: an un-undone swap scores side A's rally for team B (caught)", function()
		local m = MatchFlow.new("B")
		play(m, string.rep("A", 25), false)
		expect.equal(MatchFlow.point(m, "A", false).team, "A")
		local bad = MatchFlow.new("B")
		for _ = 1, 25 do
			Rules.matchPoint(bad, Rules.teamOn(bad, "A")) -- the mutant: Rules alone, no undo
		end
		expect.equal(Rules.teamOn(bad, "A"), "B", "the mutant scores side A's rally for the wrong team")
	end)
end
