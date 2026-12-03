--!strict
-- T-147 step 2: ApeTable (apes vs set attacks by pass quality): the ape / set / other classes, the pass quality behind
-- an attack (Drills.passQuality of the team's first touch), its bins, outcome totals = KillTable's on the same log.

local ApeTable = require("./ApeTable")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local KillTable = require("./KillTable")
local expect = require("./expect")

local frame = 0
local function touch(kind: string, team: string, who: number, contact: { number }?): any
	frame += 10
	return {
		ev = "touch",
		accepted = true,
		kind = kind,
		team = team,
		who = who,
		frame = frame,
		serve = kind == "Serve",
		contact = contact,
		v0 = if contact then { 0, 0, 0 } else nil,
	}
end

-- B's setter target, `off` studs to the side, 10 high: a ball dropped there (v0 0) comes down through set height
-- `off` studs from the target -> pass quality 1 - off / 20.
local function over(off: number): { number }
	local s = BotTeam.setterTarget(BotBrain.sideSign("B"))
	return { s.X, 10, s.Z + off }
end

local function rally(list: { { any } }, winner: string): { any }
	local ev: { any } = { { ev = "rally", serving = "A", t = 0 } }
	for _, a in list do
		table.insert(ev, touch(a[1], a[2], a[3], a[4]))
	end
	table.insert(ev, { ev = "point", team = winner, reason = "In", t = frame })
	return ev
end

local function touchesOf(list: { { any } }): { any }
	local out = {}
	for _, a in list do
		table.insert(out, touch(a[1], a[2], a[3], a[4]))
	end
	return out
end

return function(test)
	test(
		"classify: ape on the second touch, set attack, overpass / third-touch / after-own-block cases",
		function()
			local cases: { { any } } = {
				-- touches, index of the spike, expected class
				{ { { "Serve", "A", 1 }, { "Receive", "B", 103 }, { "Spike", "B", 102 } }, 3, "ape" },
				{
					{
						{ "Serve", "A", 1 },
						{ "Receive", "B", 103 },
						{ "Set", "B", 101 },
						{ "Spike", "B", 102 },
					},
					4,
					"set",
				},
				{ { { "Serve", "A", 1 }, { "Spike", "B", 102 } }, 2, "other" }, -- first-touch spike (overpass)
				{
					{
						{ "Spike", "A", 2 },
						{ "Block", "B", 104 },
						{ "Dive", "B", 105 },
						{ "Spike", "B", 102 },
					},
					4,
					"ape",
				},
				{ { { "Spike", "A", 2 }, { "Block", "B", 104 }, { "Spike", "B", 102 } }, 3, "other" }, -- touch 1 after own block
				{
					{
						{ "Serve", "A", 1 },
						{ "Receive", "B", 103 },
						{ "Receive", "B", 104 },
						{ "Spike", "B", 102 },
					},
					4,
					"other",
				},
				{ { { "Serve", "A", 1 }, { "Set", "B", 101 }, { "Spike", "B", 102 } }, 3, "set" }, -- set as first touch
			}
			for k, c in cases do
				local kind = ApeTable.classify(touchesOf(c[1]), c[2])
				expect.equal(kind, c[3], `case {k}`)
			end
		end
	)

	test("pass quality: the first touch behind an ape or a set attack, binned", function()
		local ts = touchesOf({ { "Serve", "A", 1 }, { "Receive", "B", 103, over(0) }, { "Spike", "B", 102 } })
		local kind, q = ApeTable.classify(ts, 3)
		expect.equal(kind, "ape")
		expect.near(q :: number, 1, 1e-9)
		ts = touchesOf({
			{ "Serve", "A", 1 },
			{ "Receive", "B", 103, over(10) },
			{ "Set", "B", 101 },
			{ "Spike", "B", 102 },
		})
		kind, q = ApeTable.classify(ts, 4)
		expect.equal(kind, "set")
		expect.near(q :: number, 0.5, 1e-6)
		-- the set's own quality never counts (a Set as first touch -> no pass quality)
		ts = touchesOf({ { "Serve", "A", 1 }, { "Set", "B", 101, over(0) }, { "Spike", "B", 102 } })
		kind, q = ApeTable.classify(ts, 3)
		expect.equal(kind, "set")
		expect.equal(q, nil)
		expect.equal(ApeTable.bin(0), 1)
		expect.equal(ApeTable.bin(0.4999), 1)
		expect.equal(ApeTable.bin(0.5), 2)
		expect.equal(ApeTable.bin(0.89), 3)
		expect.equal(ApeTable.bin(0.9), 4)
		expect.equal(ApeTable.bin(1), 4)
	end)

	test("addEvents: per-class outcomes, bins, ape after serve / dig, attacks = KillTable's total", function()
		local log: { any } = { { ev = "header", seed = 1 } }
		local function push(r: { any })
			for _, e in r do
				table.insert(log, e)
			end
		end
		-- ape off a perfect pass, kill
		push(rally({ { "Serve", "A", 1 }, { "Receive", "B", 103, over(0) }, { "Spike", "B", 102 } }, "B"))
		-- ape off a 0.5 pass, stuffed
		push(rally({
			{ "Serve", "A", 1 },
			{ "Receive", "B", 103, over(10) },
			{ "Spike", "B", 102 },
			{ "Block", "A", 2 },
		}, "A"))
		-- ape off a dig of A's attack, error
		push(rally({
			{ "Serve", "B", 101 },
			{ "Receive", "A", 3 },
			{ "Set", "A", 1 },
			{ "Spike", "A", 2 },
			{ "Dive", "B", 105, over(0) },
			{ "Spike", "B", 102 },
		}, "A"))
		-- set attack off a perfect pass, dug
		push(rally({
			{ "Serve", "A", 1 },
			{ "Receive", "B", 103, over(0) },
			{ "Set", "B", 101 },
			{ "Spike", "B", 102 },
			{ "Receive", "A", 3 },
			{ "Set", "A", 1 },
		}, "A"))
		local t = ApeTable.new()
		ApeTable.addEvents(t, log)
		local kt = KillTable.new()
		KillTable.addEvents(kt, log)
		expect.equal(t.attacks, kt.total.attacks)
		expect.equal(t.attacks, 5) -- A's spike in rally 3 is a set attack with no pass quality (A's pass has no contact)
		local ape = t.rows.ape
		expect.equal(ape[0].attacks, 3)
		expect.equal(ape[0].kills, 1)
		expect.equal(ape[0].stuffs, 1)
		expect.equal(ape[0].errors, 1)
		expect.equal(ape[4].attacks, 2) -- q 1: the perfect pass and the dig
		expect.equal(ape[2].attacks, 1) -- q 0.5
		expect.equal(t.apeAfterServe, 2)
		expect.equal(t.apeAfterDig, 1)
		local set = t.rows.set
		expect.equal(set[0].attacks, 2)
		expect.equal(set[4].attacks, 1)
		expect.equal(set[4].digs, 1)
		expect.equal(t.rows.other[0].attacks, 0)
		local lines = ApeTable.report(t)
		expect.truthy(string.find(lines[1], "pass q", 1, true) ~= nil)
		expect.truthy(string.find(lines[#lines], "after a serve receive 2", 1, true) ~= nil)
	end)
end
