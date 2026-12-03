--!strict
-- A-155 step 2: tests/CpeakTable (the Bot.ChargedPeak cause table) on hand-made logs: the flag-1 pick's columns
-- (touched, dug, won), the pairing with the same set in the flag-0 log (same rally / frame / team / read hitter), a set
-- with no pair, and the report's classes (unc < MinBlockValue = no-block -> block).
local CpeakTable = require("./CpeakTable")
local expect = require("./expect")

local function touch(kind: string, team: string, who: number): any
	return { ev = "touch", accepted = true, kind = kind, team = team, who = who }
end

return function(test)
	test("A-155: cpeak picks, their flag-1 outcome and the flag-0 pair", function()
		local plan = {
			ev = "blockplan",
			frame = 100,
			team = "B",
			readHitter = 3,
			cpeak = { { id = 102, value = 0.3, unc = 0.05 } },
		}
		local on = {
			{ ev = "rally" },
			touch("Set", "A", 2),
			plan,
			touch("Spike", "A", 3),
			touch("Block", "B", 102),
			touch("Receive", "B", 104),
			{ ev = "point", team = "B" },
			{ ev = "rally" },
			{
				ev = "blockplan",
				frame = 900,
				team = "A",
				readHitter = 103,
				cpeak = { { id = 1, value = 0.2, unc = 0.15 } },
			},
			touch("Spike", "B", 103),
			{ ev = "point", team = "B" },
		}
		local picks = CpeakTable.picks(on)
		expect.equal(#picks, 2)
		local p, q = picks[1], picks[2]
		expect.equal(p.id, 102)
		expect.equal(p.touched, true, "blocked")
		expect.equal(p.dug, true, "a non-Block touch after the spike")
		expect.equal(p.won, true)
		expect.equal(q.touched, false)
		expect.equal(q.dug, false)
		expect.equal(q.won, false)
		local off = {
			{ ev = "rally" },
			touch("Set", "A", 2),
			{ ev = "blockplan", frame = 100, team = "B", readHitter = 3, kinds = {} },
			touch("Spike", "A", 3),
			touch("Dive", "B", 102),
			{ ev = "point", team = "A" },
			{ ev = "rally" },
			{ ev = "blockplan", frame = 901, team = "A", readHitter = 103 }, -- diverged: no pair
		}
		CpeakTable.pair(picks, off)
		expect.equal(p.paired, true)
		expect.equal(p.dig0, true, "the same bot dug at flag 0")
		expect.equal(p.block0, false)
		expect.equal(p.won0, false)
		expect.equal(q.paired, false, "no flag-0 set at that frame")
		local lines = CpeakTable.report(picks, 0.1)
		expect.equal(#lines, 5)
		assert(string.find(lines[3], "^no%-block %-> block%s+|%s+1 |"), lines[3])
		assert(string.find(lines[4], "^upgrade%s+|%s+1 |"), lines[4])
		assert(string.find(lines[5], "%+100%.0 pt$"), lines[5])
	end)
end
