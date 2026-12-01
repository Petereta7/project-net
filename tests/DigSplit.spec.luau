--!strict
-- A-126 item 1 (tests/DigSplit): the 8 attack-quality buckets (hit y x full-charge jump), the attack-plan window, totals
-- equal to MatchRecord.summarise's, and the paired match-clustered bootstrap with A-126 item 2's rule.

local DigSplit = require("./DigSplit")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")

local frame = 0
local function touch(kind: string, team: string, who: number, t: number, y: number?, serve: boolean?): any
	frame += 10
	return {
		ev = "touch",
		accepted = true,
		kind = kind,
		team = team,
		who = who,
		frame = frame,
		t = t,
		serve = serve == true,
		contact = { 0, y or 10, 0 },
		v0 = { 3, 4, 0 }, -- |v0| = 5
	}
end

local function plan(bot: number, t: number, charge: number): any
	return { ev = "decision", action = "attack", bot = bot, t = t, params = { jumpCharge = charge } }
end

-- A rally from a list of events; `winner` wins it.
local function rally(t0: number, body: { any }, winner: string): { any }
	local ev: { any } = { { ev = "rally", t = t0 }, touch("Serve", "A", 1, t0, 8, true) }
	for _, e in body do
		table.insert(ev, e)
	end
	table.insert(ev, { ev = "point", team = winner, reason = "In", t = t0 + 5 })
	return ev
end

local function log(seed: number, rallies: { { any } }): { any }
	local out: { any } = { { ev = "header", seed = seed } }
	for _, r in rallies do
		for _, e in r do
			table.insert(out, e)
		end
	end
	return out
end

-- A synthetic match: `n` attacks in bucket b, `d` of them dug.
local function cellMatch(seed: number, b: number, n: number, d: number): DigSplit.Match
	local cells = {}
	for k = 1, 8 do
		cells[k] = { n = 0, digs = 0, kills = 0, blocks = 0, speed = 0, noPlan = 0 }
	end
	cells[b] = { n = n, digs = d, kills = n - d, blocks = 0, speed = 100 * n, noPlan = 0 }
	return { seed = seed, cells = cells, attacks = {} }
end

return function(test)
	test("bucket: hit y cuts 16.5 / 18 / 19 (lower edge inclusive) x full; names", function()
		expect.equal(DigSplit.bucket(16.49, false), 1)
		expect.equal(DigSplit.bucket(16.5, false), 2)
		expect.equal(DigSplit.bucket(17.99, false), 2)
		expect.equal(DigSplit.bucket(18, false), 3)
		expect.equal(DigSplit.bucket(18.99, false), 3)
		expect.equal(DigSplit.bucket(19, false), 4)
		expect.equal(DigSplit.bucket(25, false), 4)
		expect.equal(DigSplit.bucket(10, true), 5)
		expect.equal(DigSplit.bucket(19, true), 8)
		expect.equal(DigSplit.name(1), "y < 16.5 not full")
		expect.equal(DigSplit.name(7), "18-19 full")
		expect.equal(DigSplit.name(8), "y >= 19 full")
	end)

	test(
		"window: a plan at / after the possession's first touch counts, a stale one doesn't; outcomes + speed",
		function()
			local m = DigSplit.addEvents(log(7, {
				-- planned full at the pass (setter-call rule), spiked at 19.2, dug: bucket 8, dug
				rally(0, {
					touch("Receive", "B", 103, 1),
					plan(102, 1.1, 1),
					touch("Set", "B", 101, 1.8),
					touch("Spike", "B", 102, 2.5, 19.2),
					touch("Dive", "A", 3, 2.8),
					touch("Set", "A", 1, 3.5),
				}, "A"),
				-- only a stale plan (before the pass) and a half charge after it: not full, planned
				rally(10, {
					plan(102, 10.5, 1),
					touch("Receive", "B", 103, 11),
					plan(102, 11.2, 0.5),
					touch("Set", "B", 101, 11.8),
					touch("Spike", "B", 102, 12.5, 18.4),
				}, "B"),
				-- a stale full plan only: not full, no plan; a block touch
				rally(20, {
					plan(104, 20.5, 1),
					touch("Receive", "B", 103, 21),
					touch("Set", "B", 101, 21.8),
					touch("Spike", "B", 104, 22.5, 16.0),
					touch("Block", "A", 2, 22.6),
				}, "A"),
				-- an overpass attack: the window starts at the other team's touch before it
				rally(30, {
					touch("Receive", "B", 103, 31),
					plan(2, 31.05, 1),
					touch("Spike", "A", 2, 31.5, 17.0),
				}, "A"),
			}))
			expect.equal(m.seed, 7)
			expect.equal(m.cells[8].n, 1)
			expect.equal(m.cells[8].digs, 1)
			expect.equal(m.cells[3].n, 1)
			expect.equal(m.cells[3].kills, 1)
			expect.equal(m.cells[3].noPlan, 0)
			expect.equal(m.cells[1].n, 1)
			expect.equal(m.cells[1].noPlan, 1)
			expect.equal(m.cells[1].blocks, 1)
			expect.equal(m.cells[6].n, 1) -- 16.5-18 full
			expect.equal(m.cells[6].kills, 1)
			local n, speed = 0, 0
			for _, c in m.cells do
				n += c.n
				speed += c.speed
			end
			expect.equal(n, 4) -- the serve is not an attack
			expect.near(speed, 20, 1e-9)
		end
	)

	test(
		"totals equal MatchRecord.summarise's attacks / kills / digs / block touches on the same log",
		function()
			local l = log(1, {
				rally(0, {
					touch("Receive", "B", 103, 1),
					touch("Set", "B", 101, 1.8),
					touch("Spike", "B", 102, 2.5, 19.2),
					touch("Dive", "A", 3, 2.8),
					touch("Set", "A", 1, 3.5),
					touch("Spike", "A", 2, 4, 17),
				}, "A"),
				rally(10, {
					touch("Receive", "B", 103, 11),
					touch("Spike", "B", 101, 11.8, 15),
					touch("Block", "A", 2, 11.9),
				}, "A"),
				rally(20, { touch("Receive", "B", 103, 21), touch("Set", "B", 101, 21.8) }, "A"),
			})
			local m = DigSplit.addEvents(l)
			local c = MatchRecord.summarise({ l }).counts
			local s = DigSplit.sum({ m }, 1)
			local n, digs, kills, blocks = 0, 0, 0, 0
			for b = 1, 8 do
				s = DigSplit.sum({ m }, b)
				n += s.n
				digs += s.digs
				kills += s.kills
				blocks += s.blocks
			end
			expect.equal(n, c.attacks)
			expect.equal(digs, c.digs)
			expect.equal(kills, c.kills)
			expect.equal(blocks, c.blockTouches)
			expect.equal(n, 3)
		end
	)

	test(
		"compare: a 10-point dig drop with n >= 200 fails, a 1-point one passes, a small bucket is not judged",
		function()
			local off, on = {}, {}
			for s = 1, 40 do
				table.insert(off, cellMatch(s, 8, 10, 4)) -- 40 % dig, 400 attacks
				table.insert(on, cellMatch(s, 8, 10, 3)) -- 30 %
			end
			local r = DigSplit.compare(off, on, 2)
			local row = r.rows[8]
			expect.truthy(row.judged)
			expect.near(row.diff, -10, 1e-9)
			expect.near(row.lo, -10, 1e-9) -- every match has the same rates: a zero-width CI
			expect.near(row.hi, -10, 1e-9)
			expect.truthy(row.fails and not r.pass)
			expect.equal(r.seeds, 40)
			-- a mixed 1-point drop: varied per-match rates, CI around -1, not below -2
			off, on = {}, {}
			for s = 1, 60 do
				table.insert(off, cellMatch(s, 3, 10, 3 + s % 3))
				table.insert(on, cellMatch(s, 3, 10, 3 + s % 3 - (if s % 10 == 0 then 1 else 0)))
			end
			r = DigSplit.compare(off, on, 2)
			row = r.rows[3]
			expect.near(row.diff, -1, 1e-9)
			expect.truthy(row.lo <= row.diff and row.diff <= row.hi, "the estimate is inside its CI")
			expect.truthy(row.hi > -2 and row.lo < 0)
			expect.truthy(row.judged and not row.fails and r.pass)
			-- the same arms, the same CI (fixed-seed LCG)
			local again = DigSplit.compare(off, on, 2).rows[3]
			expect.equal(again.lo, row.lo)
			expect.equal(again.hi, row.hi)
			-- 190 attacks in one arm: a 30-point drop is reported, not judged
			off, on = {}, {}
			for s = 1, 19 do
				table.insert(off, cellMatch(s, 5, 10, 6))
				table.insert(on, cellMatch(s, 5, 20, 6))
			end
			r = DigSplit.compare(off, on, 2)
			expect.truthy(not r.rows[5].judged and not r.rows[5].fails and r.pass)
			expect.near(r.rows[5].diff, -30, 1e-9)
			expect.truthy(r.rows[1].diff ~= r.rows[1].diff, "an empty bucket's diff is nan")
		end
	)

	test(
		"attacks + regroup: KillTable's set labels per attack; regrouped cells sum the chosen attacks",
		function()
			local l = log(3, {
				rally(0, {
					touch("Receive", "B", 103, 1),
					{ ev = "setplan", team = "B", setter = 101, option = "outside" },
					touch("Set", "B", 101, 1.8),
					touch("Spike", "B", 102, 2.5, 19.2),
					touch("Dive", "A", 3, 2.8),
					touch("Set", "A", 1, 3.5),
					touch("Spike", "A", 2, 4, 17),
				}, "B"),
				rally(10, { touch("Receive", "B", 103, 11), touch("Spike", "B", 101, 11.8, 15) }, "B"),
			})
			-- labels are keyed by the Set touch's frame: record B's setcontact right after its Set, as the recorder does
			for k, e in l do
				if e.ev == "touch" and e.kind == "Set" and e.team == "B" then
					table.insert(
						l,
						k + 1,
						{ ev = "setcontact", team = "B", setter = 101, frame = e.frame, tempo = "Medium" }
					)
					break
				end
			end
			local m = DigSplit.addEvents(l)
			expect.equal(#m.attacks, 3)
			expect.equal(m.attacks[1].option, "outside x Medium")
			expect.truthy(m.attacks[1].dug and m.attacks[1].bucket == 4)
			expect.equal(m.attacks[2].option, "unlabelled set") -- A's own set, no setcontact
			expect.equal(m.attacks[3].option, "no set")
			expect.near(m.attacks[3].speed, 5, 1e-9)
			-- a plan by another setter (104) doesn't label 101's Set: "none", as KillTable
			local l2 = log(4, {
				rally(0, {
					touch("Receive", "B", 103, 1),
					{ ev = "setplan", team = "B", setter = 104, option = "pipe" },
					touch("Set", "B", 101, 1.8),
					touch("Spike", "B", 102, 2.5, 18.5),
				}, "B"),
			})
			for k, e in l2 do
				if e.ev == "touch" and e.kind == "Set" then
					table.insert(
						l2,
						k + 1,
						{ ev = "setcontact", team = "B", setter = 101, frame = e.frame, tempo = "High" }
					)
					break
				end
			end
			expect.equal(DigSplit.addEvents(l2).attacks[1].option, "none x High")
			local keys = { "no set", "outside x Medium" }
			local g = DigSplit.regroup({ m }, function(a)
				return if a.option ~= "unlabelled set" then a.option else nil
			end, keys)
			expect.equal(#g[1].cells, 2)
			expect.equal(g[1].cells[1].n, 1)
			expect.equal(g[1].cells[2].n, 1)
			expect.equal(g[1].cells[2].digs, 1)
			expect.equal(g[1].seed, 3)
			local r = DigSplit.compare(g, g, 2, 50)
			expect.equal(#r.rows, 2)
			expect.truthy(string.find(DigSplit.report(r, 2, keys)[3], "outside x Medium", 1, true) ~= nil)
		end
	)

	test("compare: arms pair by seed, not by order; seeds in one arm only are dropped and counted", function()
		local off = { cellMatch(1, 2, 100, 50), cellMatch(2, 2, 100, 10), cellMatch(3, 2, 100, 0) }
		local on = { cellMatch(4, 2, 100, 0), cellMatch(2, 2, 100, 10), cellMatch(1, 2, 100, 50) }
		local r = DigSplit.compare(off, on, 2, 200)
		expect.equal(r.seeds, 2)
		expect.equal(r.unpaired, 2)
		expect.near(r.rows[2].diff, 0, 1e-9)
		expect.near(r.rows[2].lo, 0, 1e-9) -- paired: each resample takes both arms' same seeds
		expect.near(r.rows[2].hi, 0, 1e-9)
		local lines = DigSplit.report(r, 2)
		expect.truthy(string.find(lines[#lines], "PASS", 1, true) ~= nil)
		expect.truthy(string.find(lines[2], "not judged", 1, true) ~= nil) -- bucket 1, empty
		expect.truthy(string.find(lines[3], "pass", 1, true) ~= nil) -- bucket 2, n 200 each
	end)
end
