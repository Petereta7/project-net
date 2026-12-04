--!strict
-- Rules (T-011): required cases from the task, real Config values.

local Config = require("../src/shared/Config")
local Rules = require("../src/shared/Rules")
local expect = require("./expect")

local P1, P2, P3, P4 = 1, 2, 3, 4 -- team A
local Q1, Q2 = 11, 12 -- team B

local function ok(state, id, team, kind, oneVsOne: boolean?)
	local good, fault = Rules.applyTouch(state, id, team, kind, oneVsOne == true)
	expect.equal(fault, nil, `{kind} by {id}`)
	expect.truthy(good, `{kind} by {id}`)
end

-- Serve from B, A receives: possession A, 1 touch.
local function servedToA()
	local s = Rules.newRally("B")
	ok(s, Q1, "B", "Serve")
	ok(s, P1, "A", "Receive")
	return s
end

return function(test)
	test("serve isn't a team touch: possession serving team, touches 0", function()
		local s = Rules.newRally("B")
		ok(s, Q1, "B", "Serve")
		expect.equal(s.possession, "B")
		expect.equal(s.touches, 0)
		expect.equal(s.lastToucher, Q1)
	end)

	test("3 touches OK, 4th faults FourTouches (state unchanged)", function()
		local s = servedToA()
		ok(s, P2, "A", "Set")
		ok(s, P3, "A", "Spike")
		expect.equal(s.touches, Config.Rules.MaxTouches)
		local good, fault = Rules.applyTouch(s, P4, "A", "Receive", false)
		expect.equal(good, false)
		expect.equal(fault, "FourTouches")
		expect.equal(s.touches, 3, "unchanged")
		expect.equal(s.lastToucher, P3, "unchanged")
		expect.equal(Rules.faultWinner("A"), "B")
	end)

	test("block + 3 touches OK; block doesn't count", function()
		local s = servedToA()
		ok(s, P2, "A", "Set")
		ok(s, P3, "A", "Spike")
		ok(s, Q1, "B", "Block")
		expect.equal(s.possession, "B")
		expect.equal(s.touches, 0)
		ok(s, Q2, "B", "Receive")
		ok(s, Q1, "B", "Set")
		ok(s, Q2, "B", "Spike")
		expect.equal(s.touches, 3)
		local good, fault = Rules.applyTouch(s, Q1, "B", "Feint", false)
		expect.equal(good, false)
		expect.equal(fault, "FourTouches")
	end)

	test("same player twice faults DoubleTouch", function()
		local s = servedToA()
		local good, fault = Rules.applyTouch(s, P1, "A", "Set", false)
		expect.equal(good, false)
		expect.equal(fault, "DoubleTouch")
		expect.equal(s.touches, 1, "unchanged")
	end)

	test("same player twice OK after own block (that touch is #1)", function()
		local s = servedToA()
		ok(s, P2, "A", "Spike")
		ok(s, Q1, "B", "Block")
		ok(s, Q1, "B", "Receive")
		expect.equal(s.touches, 1)
		expect.equal(s.lastWasBlock, false)
		local good, fault = Rules.applyTouch(s, Q1, "B", "Set", false)
		expect.equal(good, false, "third in a row after the block touch")
		expect.equal(fault, "DoubleTouch")
	end)

	test("same player twice OK in 1v1, 4 touches still fault", function()
		local s = Rules.newRally("B")
		ok(s, Q1, "B", "Serve")
		ok(s, P1, "A", "Receive", true)
		ok(s, P1, "A", "Set", true)
		ok(s, P1, "A", "Spike", true)
		local good, fault = Rules.applyTouch(s, P1, "A", "Feint", true)
		expect.equal(good, false)
		expect.equal(fault, "FourTouches")
	end)

	test(
		"A-037: server touching own serve again faults ServeTouch (ahead of DoubleTouch), state unchanged",
		function()
			local s = Rules.newRally("A")
			ok(s, P1, "A", "Serve")
			local good, fault = Rules.applyTouch(s, P1, "A", "Set", false)
			expect.equal(good, false)
			expect.equal(fault, "ServeTouch")
			expect.equal(s.serveLive, true, "still live")
			expect.equal(s.lastToucher, P1, "unchanged")
		end
	)

	test("A-037: a teammate touching the serve first faults ServeTouch (blocks and 1v1 too)", function()
		for _, kind in { "Receive", "Set", "Block" } do
			local s = Rules.newRally("A")
			ok(s, P1, "A", "Serve")
			local good, fault = Rules.applyTouch(s, P2, "A", kind :: any, false)
			expect.equal(good, false, kind)
			expect.equal(fault, "ServeTouch", kind)
			expect.equal(s.touches, 0, `{kind}: unchanged`)
		end
		local s = Rules.newRally("A")
		ok(s, P1, "A", "Serve")
		local _, fault = Rules.applyTouch(s, P1, "A", "Receive", true)
		expect.equal(fault, "ServeTouch", "1v1 server")
	end)

	test(
		"A-037: the receiving team's first touch clears serveLive; the serving team plays normally after",
		function()
			local s = Rules.newRally("A")
			ok(s, P1, "A", "Serve")
			expect.equal(s.serveLive, true)
			ok(s, Q1, "B", "Receive")
			expect.equal(s.serveLive, false)
			expect.equal(s.possession, "B")
			expect.equal(s.touches, 1)
			ok(s, Q2, "B", "Spike")
			ok(s, P1, "A", "Receive") -- the server may play the ball once it came back
			expect.equal(s.possession, "A")
			expect.equal(s.touches, 1)
		end
	)

	test("landed IN on side B -> A wins; IN on side A -> B wins", function()
		local s = servedToA()
		expect.equal(Rules.pointWinner(s, "B", true, "In"), "A")
		expect.equal(Rules.pointWinner(s, "A", true, "In"), "B")
	end)

	test("landed OUT after B touched last -> A wins (either side)", function()
		local s = servedToA()
		ok(s, P2, "A", "Spike")
		ok(s, Q1, "B", "Receive")
		expect.equal(Rules.pointWinner(s, "A", false, "Out"), "A")
		expect.equal(Rules.pointWinner(s, "B", false, "Out"), "A")
		expect.equal(Rules.pointWinner(s, "A", true, "Antenna"), "A", "antenna counts as out")
	end)

	test("serve out with no receive touch -> receiving team wins", function()
		local s = Rules.newRally("B")
		ok(s, Q1, "B", "Serve")
		expect.equal(Rules.pointWinner(s, "A", false, "Out"), "A")
		expect.equal(Rules.pointWinner(Rules.newRally("B"), "A", false, "Out"), "A", "no touch at all")
	end)

	test("24-24 -> 25-24 no winner -> 26-24 winner", function()
		local score = Rules.newScore()
		for _ = 1, 24 do
			expect.equal(Rules.addPoint(score, "A"), nil)
			expect.equal(Rules.addPoint(score, "B"), nil)
		end
		expect.equal(Rules.addPoint(score, "A"), nil, "25-24")
		expect.equal(Rules.addPoint(score, "A"), "A", "26-24")
		expect.equal(score.A, 26)
		expect.equal(score.B, 24)
	end)

	test("25-0 wins at 25", function()
		local score = Rules.newScore()
		for i = 1, 24 do
			expect.equal(Rules.addPoint(score, "B"), nil, `point {i}`)
		end
		expect.equal(Rules.addPoint(score, "B"), "B")
	end)

	test("best of 3: 2 sets wins; best of 1: 1 set wins", function()
		local bestOf = 2 * Config.Rules.SetsToWin - 1
		expect.equal(bestOf, 3, "T-131: best of 3")
		expect.equal(Rules.matchWinner({ A = 1, B = 1 }, bestOf), nil)
		expect.equal(Rules.matchWinner({ A = 1, B = 0 }, bestOf), nil)
		expect.equal(Rules.matchWinner({ A = 1, B = 2 }, bestOf), "B")
		expect.equal(Rules.matchWinner({ A = 2, B = 0 }, bestOf), "A")
		expect.equal(Rules.matchWinner({ A = 1, B = 0 }, 1), "A")
	end)

	-- T-131: the match format (25 / 25 / 15, win by 2, first to 2 sets, side swap after every set).
	-- Plays `points` ("A" / "B" per point, teams) into `m`; returns the last point's result.
	local function play(m: Rules.Match, points: string): Rules.MatchPoint?
		local last = nil
		for i = 1, #points do
			last = Rules.matchPoint(m, string.sub(points, i, i) :: any)
		end
		return last
	end

	test("T-131 Config: 25 / 25 / 15, win by 2, first to 2 sets, 5 s break", function()
		expect.equal(Config.Rules.PointsToWinSet, 25)
		expect.equal(Config.Rules.DecidingSetPoints, 15)
		expect.equal(Config.Rules.WinBy, 2)
		expect.equal(Config.Rules.SetsToWin, 2)
		expect.equal(Config.Rules.SetBreak, 5)
		expect.equal(Rules.decidingSet(), 3)
		expect.equal(Rules.setTarget(1), 25)
		expect.equal(Rules.setTarget(2), 25)
		expect.equal(Rules.setTarget(3), 15)
	end)

	test("T-131 set end table: target and win by 2", function()
		-- { own, opp, target, won }
		local rows = {
			{ 24, 23, 25, false },
			{ 25, 23, 25, true },
			{ 25, 24, 25, false },
			{ 26, 24, 25, true },
			{ 30, 29, 25, false },
			{ 31, 29, 25, true },
			{ 14, 13, 15, false },
			{ 15, 13, 15, true },
			{ 15, 14, 15, false },
			{ 16, 14, 15, true },
			{ 15, 0, 25, false },
			{ 15, 0, 15, true },
		}
		for _, r in rows do
			expect.equal(Rules.setWon(r[1], r[2], r[3], 2), r[4], `{r[1]}-{r[2]} to {r[3]}`)
		end
	end)

	test("T-131 set 1: 24-24 -> 25-24 plays on -> 26-24 wins the set, 0-0, set 2, sides swap", function()
		local m = Rules.newMatch("A")
		play(m, string.rep("AB", 24))
		expect.equal(m.score.A, 24)
		expect.equal(m.score.B, 24)
		local p = play(m, "A") :: Rules.MatchPoint
		expect.equal(p.setWinner, nil, "25-24")
		expect.equal(m.set, 1)
		p = play(m, "A") :: Rules.MatchPoint
		expect.equal(p.setWinner, "A", "26-24")
		expect.equal(p.matchWinner, nil)
		expect.truthy(p.swap, "a set ended and another follows: swap")
		expect.equal(p.set, 1, "the point belongs to set 1")
		expect.equal(m.set, 2)
		expect.equal(m.score.A, 0)
		expect.equal(m.score.B, 0)
		expect.equal(m.sets.A, 1)
		expect.equal(m.sets.B, 0)
		expect.truthy(m.swapped)
		expect.equal(Rules.sideOf(m, "A"), "B", "team A plays on side B in set 2")
		expect.equal(Rules.teamOn(m, "A"), "B", "side A holds team B in set 2")
	end)

	test("T-131 a point that doesn't end a set: no swap, no winner", function()
		local m = Rules.newMatch("B")
		local p = play(m, "B") :: Rules.MatchPoint
		expect.equal(p.team, "B")
		expect.equal(p.setWinner, nil)
		expect.equal(p.matchWinner, nil)
		expect.equal(p.swap, false)
		expect.equal(m.swapped, false)
		expect.equal(Rules.sideOf(m, "B"), "B")
	end)

	test("T-131 a 2-0 match: the second set ends the match, no swap after it", function()
		local m = Rules.newMatch("A")
		play(m, string.rep("B", 25))
		expect.equal(m.sets.B, 1)
		expect.truthy(m.swapped)
		local p = play(m, string.rep("B", 25)) :: Rules.MatchPoint
		expect.equal(p.setWinner, "B")
		expect.equal(p.matchWinner, "B", "2-0")
		expect.equal(p.swap, false, "no set follows")
		expect.equal(m.winner, "B")
		expect.equal(m.sets.A, 0)
		expect.equal(m.sets.B, 2)
		expect.equal(m.set, 2, "stays on the last set")
		expect.truthy(m.swapped, "sides stay as the last set ended")
		local okErr = pcall(Rules.matchPoint, m, "A")
		expect.equal(okErr, false, "a point after the match is an error")
	end)

	test("T-131 a 2-1 match: set 3 to 15, 14-14 -> 15-14 plays on -> 16-14 wins", function()
		local m = Rules.newMatch("B")
		play(m, string.rep("A", 25)) -- A 1-0
		play(m, string.rep("B", 25)) -- 1-1
		expect.equal(m.set, 3)
		expect.equal(m.swapped, false, "set 3: back on the set-1 sides (swapped twice)")
		play(m, string.rep("AB", 14))
		local p = play(m, "B") :: Rules.MatchPoint
		expect.equal(p.setWinner, nil, "15-14 in set 3")
		p = play(m, "B") :: Rules.MatchPoint
		expect.equal(p.setWinner, "B", "16-14")
		expect.equal(p.matchWinner, "B", "2-1")
		expect.equal(p.set, 3)
		expect.equal(m.sets.A, 1)
		expect.equal(m.sets.B, 2)
	end)

	test("T-131 set 3 to 15 straight: 15-0 wins (not 25)", function()
		local m = Rules.newMatch("A")
		play(m, string.rep("A", 25))
		play(m, string.rep("B", 25))
		local p = play(m, string.rep("A", 15)) :: Rules.MatchPoint
		expect.equal(p.matchWinner, "A")
		expect.equal(p.set, 3)
	end)

	test(
		"T-131 first server: set 1 the toss, set 2 the other team, set 3 the team that didn't serve first in set 1",
		function()
			for _, first in { "A", "B" } do
				local m = Rules.newMatch(first :: any)
				local other = Rules.other(first :: any)
				expect.equal(Rules.firstServer(m), first, "set 1")
				play(m, string.rep("A", 25))
				expect.equal(Rules.firstServer(m), other, "set 2")
				play(m, string.rep("B", 25))
				expect.equal(Rules.firstServer(m), other, "set 3 (deciding)")
			end
		end
	)

	test("T-131 sides: every set swaps, teamOn and sideOf are inverses", function()
		local m = Rules.newMatch("A")
		for set = 1, 3 do
			expect.equal(m.set, set)
			expect.equal(m.swapped, set == 2, `set {set}`)
			for _, t in { "A", "B" } do
				expect.equal(Rules.teamOn(m, Rules.sideOf(m, t :: any)), t)
				expect.equal(Rules.sideOf(m, Rules.teamOn(m, t :: any)), t)
			end
			if set < 3 then
				play(m, string.rep(if set == 1 then "A" else "B", 25))
			end
		end
	end)

	test("T-131 injected config: a best of 5 to 21, deciding set to 11", function()
		local cfg = { SetsToWin = 3, PointsToWinSet = 21, DecidingSetPoints = 11, WinBy = 2 }
		expect.equal(Rules.decidingSet(cfg), 5)
		expect.equal(Rules.setTarget(4, cfg), 21)
		expect.equal(Rules.setTarget(5, cfg), 11)
		local m = Rules.newMatch("A")
		local function run(team: string, n: number): Rules.MatchPoint
			local last = nil
			for _ = 1, n do
				last = Rules.matchPoint(m, team :: any, cfg)
			end
			return last :: Rules.MatchPoint
		end
		run("A", 2 * 21) -- 2-0 A
		run("B", 2 * 21) -- 2-2
		expect.equal(m.sets.A, 2)
		expect.equal(m.sets.B, 2)
		expect.equal(m.set, 5)
		expect.equal(m.swapped, false, "four swaps")
		local last = run("B", 10)
		expect.equal(last.setWinner, nil, "10-0 in set 5")
		last = run("B", 1)
		expect.equal(last.matchWinner, "B", "11-0 in set 5")
	end)

	-- Mutation rows (STANDBY, Coder C, Dec 4): a 40-mutant sweep over src/shared/Rules.luau, run against every spec that
	-- requires Rules, left 5 survivors. The 4 rows below kill 4 of them (each mutant survived before its row and fails
	-- it now). The 5th is equivalent: the Serve branch's `lastWasBlock = false` -> `true` can't be observed. While
	-- serveLive is set, every serving-team touch faults ServeTouch before DoubleTouch is read, and the first
	-- receiving-team touch rewrites lastWasBlock.
	test("mutation: a second block by the same team doesn't count (block, block, then 3 touches)", function()
		-- kills: applyTouch's same-team count `if isBlock then state.touches else state.touches + 1` -> `state.touches + 1`
		local s = servedToA()
		ok(s, P2, "A", "Set")
		ok(s, P3, "A", "Spike")
		ok(s, Q1, "B", "Block")
		ok(s, Q2, "B", "Block")
		expect.equal(s.touches, 0, "two blockers' contacts: still 0")
		ok(s, Q1, "B", "Receive")
		ok(s, Q2, "B", "Set")
		ok(s, Q1, "B", "Spike")
		expect.equal(s.touches, 3)
	end)

	test(
		"mutation: the second blocker may play the ball next (a same-team block sets lastWasBlock)",
		function()
			-- kills: applyTouch's same-team `state.lastWasBlock = isBlock` -> `false` (Q2's dig would fault DoubleTouch)
			local s = servedToA()
			ok(s, P2, "A", "Set")
			ok(s, P3, "A", "Spike")
			ok(s, Q1, "B", "Block")
			ok(s, Q2, "B", "Block")
			expect.equal(s.lastWasBlock, true)
			ok(s, Q2, "B", "Receive")
			expect.equal(s.touches, 1)
		end
	)

	test("mutation: reason Out / Antenna wins over landedIn = true (the last toucher loses)", function()
		-- kills: pointWinner dropping `reason ~= "Out" and` (it would score as IN on side B -> A)
		local s = servedToA() -- possession A
		expect.equal(Rules.pointWinner(s, "B", true, "Out"), "B")
		expect.equal(Rules.pointWinner(s, "B", true, "Antenna"), "B")
		expect.equal(Rules.pointWinner(s, "B", true, "In"), "A")
		expect.equal(Rules.pointWinner(s, "B", true, nil), "A")
	end)

	test(
		"mutation: a one-set match: set 1 is the deciding set, but the coin toss still serves first",
		function()
			-- kills: firstServer dropping `and m.set > 1` (set 1 would go to the other team)
			local cfg = { SetsToWin = 1, PointsToWinSet = 25, DecidingSetPoints = 15, WinBy = 2 }
			expect.equal(Rules.decidingSet(cfg), 1)
			expect.equal(Rules.setTarget(1, cfg), 15)
			expect.equal(Rules.firstServer(Rules.newMatch("A"), cfg), "A")
			expect.equal(Rules.firstServer(Rules.newMatch("B"), cfg), "B")
		end
	)
end
