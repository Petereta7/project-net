--!strict
-- A-150 step 2: ApeCalib (the planned value of apes / set attacks vs their real outcome, by contact distance from the
-- net x height and by predicted value): plan matching (the ape's own plan, the set's plan before the Set), unmatched
-- attacks (flag 0 logs), bins, outcomes, the planned-vs-real contact miss, the search counts and the report.

local ApeCalib = require("./ApeCalib")
local expect = require("./expect")

local function touch(kind: string, team: string, who: number, contact: { number }?): any
	return {
		ev = "touch",
		accepted = true,
		kind = kind,
		team = team,
		who = who,
		serve = kind == "Serve",
		contact = contact or { 20, 5, 0 },
		v0 = { 0, 0, 0 },
	}
end

-- A setplan of team B (A-150 step 1 fields); `ape` = the taken ape's bot (nil = the set was taken).
local function plan(
	setValue: number?,
	apeBot: number?,
	apeValue: number?,
	ape: number?,
	contact: { number }?
): any
	return {
		ev = "setplan",
		team = "B",
		setter = 101,
		hitter = 102,
		setValue = setValue,
		apeLooked = true,
		apeBot = apeBot,
		apeValue = apeValue,
		apeQuality = if apeValue then 0.9 else nil,
		apeBlockers = if apeValue then 1 else nil,
		apeTc = if apeValue then 3 else nil,
		apeContact = contact,
		ape = ape,
	}
end

local function rally(list: { any }, winner: string): { any }
	local ev: { any } = { { ev = "rally", serving = "A", t = 0 } }
	for _, e in list do
		table.insert(ev, e)
	end
	table.insert(ev, { ev = "point", team = winner, reason = "In", t = 1 })
	return ev
end

local function join(rallies: { { any } }): { any }
	local log: { any } = { { ev = "header", seed = 1 } }
	for _, r in rallies do
		for _, e in r do
			table.insert(log, e)
		end
	end
	return log
end

-- An ape by 102 at (-4, 19, 0) (d 3-6, h 18.5-20) after a plan that first named 104, then took 102's ape.
local function apeRally(): { any }
	return rally({
		touch("Serve", "A", 1),
		touch("Receive", "B", 103),
		plan(0.7, 104, 0.6, nil, { -5, 18, 0 }), -- an earlier plan: 104's ape candidate, not taken
		plan(0.7, 102, 0.85, 102, { -4, 19, 2 }), -- the plan that took 102's ape
		plan(0.7, 104, 0.95, 104, { -5, 18, 0 }), -- a re-plan naming another bot (its ape was not hit)
		touch("Spike", "B", 102, { -4, 19, 0 }),
	}, "B")
end

return function(test)
	test("bins: distance / height / value lower bounds", function()
		expect.equal(ApeCalib.bin(ApeCalib.DIST, 0), 1)
		expect.equal(ApeCalib.bin(ApeCalib.DIST, 2.99), 1)
		expect.equal(ApeCalib.bin(ApeCalib.DIST, 3), 2)
		expect.equal(ApeCalib.bin(ApeCalib.DIST, 11.9), 4)
		expect.equal(ApeCalib.bin(ApeCalib.DIST, 12), 5)
		expect.equal(ApeCalib.bin(ApeCalib.HEIGHT, 16.9), 1)
		expect.equal(ApeCalib.bin(ApeCalib.HEIGHT, 18.5), 3)
		expect.equal(ApeCalib.bin(ApeCalib.HEIGHT, 25), 5)
		expect.equal(ApeCalib.bin(ApeCalib.VALUE, -1), 1)
		expect.equal(ApeCalib.bin(ApeCalib.VALUE, 0.85), 4)
		expect.equal(ApeCalib.bin(ApeCalib.VALUE, 1), 5)
	end)

	test(
		"ape: matched to its own plan (the one that took the attacker's ape), binned, value / quality / miss",
		function()
			local t = ApeCalib.new()
			ApeCalib.addEvents(t, join({ apeRally() }))
			expect.equal(t.looked, 3)
			expect.equal(t.withApe, 3)
			expect.equal(t.taken, 2)
			expect.equal(t.unmatched.ape, 0)
			local c = t.cells.ape.d2h3
			expect.truthy(c ~= nil, "cell d 3-6 x h 18.5-20")
			local cell = c :: ApeCalib.Cell
			expect.equal(cell.n, 1)
			expect.equal(cell.kills, 1)
			expect.near(cell.value, 0.85, 1e-9) -- the taking plan's value, not the re-plan's 0.95 or the earlier 0.6
			expect.near(cell.quality, 0.9, 1e-9)
			expect.near(cell.blockers, 1, 1e-9)
			expect.near(cell.planMiss, 2, 1e-9)
			expect.equal((t.cells.ape.v4 :: ApeCalib.Cell).n, 1)
			expect.equal((t.cells.ape.all :: ApeCalib.Cell).n, 1)
			expect.equal(t.cells.ape.v5, nil)
			-- mutation: any plan of the team -> the re-plan's 0.95 (value bin 5)
			ApeCalib._anyPlanForTests = true
			local m = ApeCalib.new()
			local ok = pcall(ApeCalib.addEvents, m, join({ apeRally() }))
			ApeCalib._anyPlanForTests = false
			expect.truthy(ok)
			expect.truthy(
				m.cells.ape.v5 ~= nil and m.cells.ape.v4 == nil,
				"mutation: the wrong plan is matched"
			)
		end
	)

	test(
		"set attack: the last set plan before the Set; later plans and ape-taking plans don't count",
		function()
			local t = ApeCalib.new()
			ApeCalib.addEvents(
				t,
				join({
					rally({
						touch("Serve", "A", 1),
						touch("Receive", "B", 103),
						plan(0.4, nil, nil, nil),
						plan(0.65, 104, 0.3, nil, { -6, 17, 0 }),
						touch("Set", "B", 101),
						plan(0.1, nil, nil, nil), -- after the Set: not this set's plan
						touch("Spike", "B", 102, { -1, 21, 0 }),
						touch("Receive", "A", 3),
						touch("Set", "A", 1),
					}, "A"),
				})
			)
			local c = t.cells.set.d1h4 :: ApeCalib.Cell
			expect.equal(c.n, 1)
			expect.equal(c.kills, 0)
			expect.equal(c.digs, 1)
			expect.near(c.value, 0.65, 1e-9)
			expect.equal(c.quality, 0) -- apes only
			expect.equal(t.unmatched.set, 0)
			expect.equal(t.cells.ape.all, nil)
			-- a plan that took an ape is not a set plan
			local u = ApeCalib.new()
			ApeCalib.addEvents(
				u,
				join({
					rally({
						touch("Serve", "A", 1),
						touch("Receive", "B", 103),
						plan(0.65, 104, 0.9, 104, { -6, 17, 0 }),
						touch("Set", "B", 101),
						touch("Spike", "B", 102, { -1, 21, 0 }),
					}, "B"),
				})
			)
			expect.equal(u.unmatched.set, 1)
			expect.equal(u.cells.set.all, nil)
		end
	)

	test(
		"flag 0 log (no setplan ape fields): every ape / set attack unmatched, no cells; report lines",
		function()
			local t = ApeCalib.new()
			ApeCalib.addEvents(
				t,
				join({
					rally({
						touch("Serve", "A", 1),
						touch("Receive", "B", 103),
						{ ev = "setplan", team = "B", setter = 101, hitter = 102 },
						touch("Set", "B", 101),
						touch("Spike", "B", 102, { -2, 20, 0 }),
					}, "B"),
					rally({
						touch("Serve", "A", 1),
						touch("Receive", "B", 103),
						touch("Spike", "B", 102, { -3, 19, 0 }),
					}, "B"),
				})
			)
			expect.equal(t.looked, 0)
			expect.equal(t.unmatched.set, 1)
			expect.equal(t.unmatched.ape, 1)
			expect.equal(t.cells.set.all, nil)
			local lines = ApeCalib.report(t)
			expect.truthy(string.find(lines[2], "ape 1, set 1", 1, true) ~= nil)
			local r = ApeCalib.new()
			ApeCalib.addEvents(r, join({ apeRally() }))
			local found = false
			for _, l in ApeCalib.report(r) do
				if string.find(l, "d 3-6 h 18.5-20", 1, true) and string.find(l, "100.0", 1, true) then
					found = true
				end
			end
			expect.truthy(found, "the ape's cell line")
		end
	)
end
