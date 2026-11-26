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
		expect.equal(Rules.matchWinner({ A = 1, B = 1 }, Config.Rules.SetsRanked), nil)
		expect.equal(Rules.matchWinner({ A = 1, B = 0 }, Config.Rules.SetsRanked), nil)
		expect.equal(Rules.matchWinner({ A = 1, B = 2 }, Config.Rules.SetsRanked), "B")
		expect.equal(Rules.matchWinner({ A = 2, B = 0 }, Config.Rules.SetsRanked), "A")
		expect.equal(Rules.matchWinner({ A = 1, B = 0 }, Config.Rules.SetsCasual), "A")
	end)
end
