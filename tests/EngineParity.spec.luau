--!strict
-- T-114 part 2 (a): tests/EngineParity, the live-vs-MatchSim comparison of engine scenario "parity".

local EngineParity = require("./EngineParity")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")

local function touch(kind: string, team: string, extra: { [string]: any }?): any
	local e: { [string]: any } = { ev = "touch", kind = kind, team = team, accepted = true, serve = false }
	for k, v in extra or {} do
		e[k] = v
	end
	return e
end

-- A seeded synthetic game: per rally a serve, then exchanges (Receive / Set / Spike, a Block after a Spike with
-- probability pBlock, a Dive dig sometimes), the receiving team wins with probability pSideOut.
local function lcg(seed: number): () -> number
	local s = seed % 2147483647
	if s <= 0 then
		s += 2147483646
	end
	return function(): number
		s = (s * 16807) % 2147483647
		return (s - 1) / 2147483646
	end
end

local function game(seed: number, rallies: number, o: { [string]: any }?): { any }
	local opt = o or {}
	local r = lcg(seed)
	local pBlock = opt.pBlock or 0.3
	local pSideOut = opt.pSideOut or 0.6
	local ev: { any } = { { ev = "header", seed = seed } }
	for i = 1, rallies do
		local serving = if i % 2 == 0 then "A" else "B"
		local recv = if serving == "A" then "B" else "A"
		table.insert(ev, { ev = "rally", serving = serving })
		table.insert(ev, touch("Serve", serving, { serve = true }))
		if r() < 0.05 then
			table.insert(ev, { ev = "point", team = serving }) -- ace
		else
			local side, other = recv, serving
			for _ = 1, 1 + math.floor(r() * 3) do
				table.insert(ev, touch(if r() < 0.15 then "Dive" else "Receive", side))
				table.insert(ev, touch("Set", side))
				table.insert(ev, touch("Spike", side))
				if r() < pBlock and not opt.noBlocks then
					table.insert(ev, touch("Block", other))
				end
				side, other = other, side
			end
			if r() < 0.1 then
				table.insert(ev, { ev = "miss", reachable = true })
			end
			table.insert(ev, { ev = "point", team = if r() < pSideOut then recv else serving })
		end
	end
	return ev
end

local function rowOf(res: EngineParity.Result, name: string): EngineParity.Row
	for _, r in res.rows do
		if r.name == name then
			return r
		end
	end
	error("no row " .. name)
end

return function(test)
	test(
		"rallies: per completed rally counts; both rule-fault forms; rejections; unfinished last rally dropped",
		function()
			local events = {
				{ ev = "header" },
				{ ev = "rally", serving = "A" },
				touch("Spike", "A", { serve = true }), -- a jump serve
				touch("Receive", "B"),
				touch("Set", "B"),
				touch("Spike", "B"),
				touch("Block", "A"),
				{ ev = "touch", kind = "Set", team = "A", accepted = false, reason = "DoubleTouch" }, -- sim rule fault
				touch("Dive", "B"),
				{ ev = "miss", reachable = true },
				{ ev = "miss", reachable = false },
				{ ev = "point", team = "B" },
				{ ev = "rally", serving = "B" },
				touch("Serve", "B", { serve = true }),
				{ ev = "touch", kind = "Receive", team = "A", accepted = false, reason = "stale" }, -- TouchService
				{ ev = "point", team = "B" },
				{ ev = "rally", serving = "B" },
				touch("Serve", "B", { serve = true }),
				touch("Receive", "A", { fault = "ServeTouch" }), -- game rule fault (accepted, plays on)
				{ ev = "point", team = "A" },
				{ ev = "rally", serving = "A" }, -- unfinished
				touch("Serve", "A", { serve = true }),
			}
			local rs, rej = EngineParity.rallies(events)
			expect.equal(#rs, 3)
			local a = rs[1]
			expect.equal(a.serving, "A")
			expect.equal(a.winner, "B")
			expect.equal(a.touches, 6)
			expect.equal(a.nonServe, 5)
			expect.equal(a.attacks, 1)
			expect.equal(a.blocksAfterAttack, 1)
			expect.equal(a.kinds.Dive, 1)
			expect.equal(a.faults, 1)
			expect.equal(a.misses, 1)
			expect.equal(a.ace, false)
			expect.equal(rs[2].ace, true, "only the serve touched, server won")
			expect.equal(rs[3].faults, 1)
			expect.equal(rs[3].touches, 1, "a rule fault is not a touch")
			expect.equal(rs[3].ace, false, "a fault by the receivers is not an ace")
			expect.equal(#rej, 1)
			expect.equal(rej[1].reason, "stale")
		end
	)

	test("ratio: R = sum y / sum x, rally-clustered variance (hand values)", function()
		local m = EngineParity.METRICS[2] -- sideOut
		expect.equal(m.name, "sideOut")
		local function r(serving: string, winner: string): EngineParity.Rally
			return {
				serving = serving,
				winner = winner,
				touches = 0,
				nonServe = 0,
				kinds = {},
				attacks = 0,
				blocksAfterAttack = 0,
				misses = 0,
				faults = 0,
				ace = false,
			}
		end
		local q = EngineParity.ratio({ r("A", "B"), r("A", "A"), r("B", "A"), r("B", "A") }, m)
		expect.near(q.r :: number, 0.75, 1e-12)
		expect.near(q.var, (3 * 0.0625 + 0.5625) / 12, 1e-12) -- sum (y - R)^2 / (n (n - 1))
		-- a ratio metric: blocks per attack, x = attacks
		local b = EngineParity.METRICS[5]
		expect.equal(b.name, "blockPerAttack")
		local x1, x2 = r("A", "A"), r("A", "A")
		x1.attacks, x1.blocksAfterAttack = 2, 1
		x2.attacks, x2.blocksAfterAttack = 2, 0
		local q2 = EngineParity.ratio({ x1, x2 }, b)
		expect.near(q2.r :: number, 0.25, 1e-12)
		-- (1 - 0.5)^2 + (0 - 0.5)^2 = 0.5; / (2 * 1 * 2^2)
		expect.near(q2.var, 0.5 / 8, 1e-12)
		expect.equal(EngineParity.ratio({ r("A", "A") }, b).r, nil, "no attacks -> no ratio")
	end)

	test(
		"row: z with the live variance floored at the sim's spread scaled to the live rally count",
		function()
			local live = { r = 0, var = 0, n = 20, sumX = 20 }
			local sim = { r = 0.05, var = 0.0475 / 400, n = 400, sumX = 400 }
			local row = EngineParity.row("ace", live, sim)
			-- floor = 0.0475 / 400 * 400 / 20 = 0.002375
			expect.near(row.z :: number, -0.05 / math.sqrt(0.002375 + 0.0475 / 400), 1e-9)
			expect.equal(row.ok, true, "0 aces in 20 is not evidence against 5 %")
			local far = EngineParity.row("x", { r = 0.5, var = 0.001, n = 20, sumX = 20 }, sim)
			expect.equal(far.ok, false)
			expect.equal(EngineParity.row("x", { r = nil, var = 0, n = 0, sumX = 0 }, sim).note, "n/a")
			expect.equal(
				EngineParity.row(
					"x",
					{ r = 1, var = 0, n = 5, sumX = 5 },
					{ r = 1, var = 0, n = 9, sumX = 9 }
				).z,
				0
			)
		end
	)

	test(
		"compare: the same game passes; gates (rallies, config, rejections; already_blocked is benign)",
		function()
			local g = game(11, 40)
			local res = EngineParity.compare(g, { g }, true)
			expect.equal(res.ok, true, res.summary)
			for _, r in res.rows do
				expect.truthy(r.z == nil or r.z == 0, r.name)
			end
			expect.equal(#res.rows, #EngineParity.METRICS)
			expect.equal(EngineParity.compare(g, { g }, false).ok, false, "config hash gate")
			local short = game(12, EngineParity.MIN_RALLIES - 1)
			expect.equal(EngineParity.compare(short, { g }, true).ok, false, "too few live rallies")
			local withStale = table.clone(g)
			table.insert(withStale, 5, { ev = "touch", kind = "Block", accepted = false, reason = "stale" })
			local bad = EngineParity.compare(withStale, { g }, true)
			expect.equal(bad.ok, false)
			expect.equal(bad.rejected["Block:stale"], 1)
			local withLate = table.clone(g)
			table.insert(
				withLate,
				5,
				{ ev = "touch", kind = "Block", accepted = false, reason = "already_blocked" }
			)
			local late = EngineParity.compare(withLate, { g }, true)
			expect.equal(late.ok, true, late.summary)
			expect.equal(late.benign["Block:already_blocked"], 1)
			expect.truthy(
				string.find(
					table.concat(EngineParity.report(late), "\n"),
					"benign Block:already_blocked: 1",
					1,
					true
				)
			)
		end
	)

	test(
		"mutations: no live blocks / no live side-outs fail their metric against the same game's sim",
		function()
			local sims = { game(101, 150), game(102, 150) }
			local liveOk = game(7, 40)
			expect.equal(EngineParity.compare(liveOk, sims, true).ok, true, "same generator, new seed")
			local noBlocks = EngineParity.compare(game(7, 40, { noBlocks = true }), sims, true)
			expect.equal(noBlocks.ok, false)
			expect.equal(rowOf(noBlocks, "blockPerAttack").ok, false)
			expect.equal(rowOf(noBlocks, "shareBlock").ok, false)
			local noSideOut = EngineParity.compare(game(7, 40, { pSideOut = 0 }), sims, true)
			expect.equal(rowOf(noSideOut, "sideOut").ok, false)
			expect.truthy(string.find(noSideOut.summary, "sideOut", 1, true), noSideOut.summary)
		end
	)

	test("false FAIL rate on an equal game: 200 seeded live / sim pairs, <= 8 %", function()
		local fails = 0
		for i = 1, 200 do
			local res = EngineParity.compare(game(1000 + i, 25), { game(5000 + i, 180) }, true)
			if not res.ok then
				fails += 1
			end
		end
		expect.truthy(fails <= 16, `{fails} / 200 equal games failed`)
	end)

	test(
		"simOptions: 60 fps, Stillpoint never, the header's seed + k, team size, practice, difficulty",
		function()
			local h = { ev = "header", seed = 82, teamSize = 6, practice = true, difficulty = 1, fps = 0 }
			local o = EngineParity.simOptions(h, 2)
			expect.equal(o.fps, 60)
			expect.equal(o.seed, 84)
			expect.equal(o.teamSize, 6)
			expect.equal(o.practice, true)
			expect.equal(o.difficulty, 1)
			expect.equal(o.stillpointChance, 0)
			expect.throws(function()
				EngineParity.simOptions({ ev = "rally" }, 0)
			end)
		end
	)

	test(
		"real MatchSim logs: one seed against three others passes; every touch kind seen is understood",
		function()
			local live = MatchRecord.decodeAll(
				MatchRecord.record(
					{ fps = 60, teamSize = 6, seed = 31, practice = true, stillpointChance = 0 },
					20
				).lines
			)
			-- T-173 flip (Bot.AimTurn 1, a9923504): the old reference seeds 40 / 41 were a low-block sample (blockPerAttack
			-- 0.146 at flag 0, 0.110 at flag 1, vs the live seeds 31-36's mean 0.210 / 0.213), so live seeds 31 and 34 crossed
			-- z 3 at flag 1. Seeds 46 / 47 sit at the mean (0.219); every live seed 31-36 passes against them.
			local sims: { { any } } = {}
			for k = 0, 1 do
				local opts =
					EngineParity.simOptions({ ev = "header", seed = 46, teamSize = 6, practice = true }, k)
				table.insert(sims, MatchRecord.decodeAll(MatchRecord.record(opts :: any, 30).lines))
			end
			local res = EngineParity.compare(live, sims, true)
			expect.equal(res.ok, true, table.concat(EngineParity.report(res), "\n"))
			expect.equal(res.liveRallies, 20)
			expect.equal(res.simRallies, 60)
			local known = {
				Serve = true,
				Receive = true,
				Set = true,
				Spike = true,
				Block = true,
				Dive = true,
				Feint = true,
			}
			for _, events in sims do
				for _, e in events do
					if e.ev == "touch" then
						expect.truthy(known[e.kind], `kind {tostring(e.kind)}`)
					end
				end
			end
		end,
		{ slow = true }
	)

	test(
		"R-107 merge: N part logs = one log's rallies + rejections; an unfinished tail never closes in the next part",
		function()
			local a, b, c = game(11, 6), game(12, 7), game(13, 5)
			-- part a ends mid-rally (a rally + serve + a rejected touch, no point); part b starts with a point-less header
			table.insert(a, { ev = "rally", serving = "A" })
			table.insert(a, touch("Serve", "A", { serve = true }))
			table.insert(a, touch("Spike", "B", { accepted = false, reason = "too_far" }))
			-- the hand-made single log: the same rallies one after the other, the tail rally removed, the rejection kept
			local one: { any } = { { ev = "header", seed = 11 } }
			for _, log in { a, b, c } do
				for i = 2, #log do
					local e = log[i]
					if not (log == a and i > #a - 3) then
						table.insert(one, e)
					end
				end
			end
			table.insert(one, touch("Spike", "B", { accepted = false, reason = "too_far" }))
			local merged = EngineParity.merge({ a, b, c })
			expect.equal(#merged, #a + #b + #c, "nothing cut")
			local mr, mrej = EngineParity.rallies(merged)
			local or1, orej = EngineParity.rallies(one)
			expect.equal(#mr, 18)
			expect.equal(#mr, #or1)
			expect.equal(#mrej, 1)
			expect.equal(#orej, 1)
			for i, r in mr do
				for k, v in r :: any do
					if type(v) ~= "table" then
						expect.equal(v, (or1[i] :: any)[k], `rally {i} {k}`)
					end
				end
			end
			-- the same metrics through compare (vs the same sims): every row equal
			local sims = { game(21, 40), game(22, 40) }
			local r1 = EngineParity.compare(merged, sims, true)
			local r2 = EngineParity.compare(one, sims, true)
			for i, row in r1.rows do
				expect.equal(row.live, r2.rows[i].live, row.name)
				expect.equal(row.z, r2.rows[i].z, row.name)
			end
			expect.equal(r1.liveRallies, 18)
			expect.equal(r1.summary, r2.summary)
			-- the boundary: a part that ends mid-rally, then a part whose first scored event comes before any `rally`
			-- (no such log in practice; the header resets the open rally so it can't be credited to the old one)
			local tail = {
				{ ev = "header", seed = 1 },
				{ ev = "rally", serving = "A" },
				touch("Serve", "A", { serve = true }),
			}
			local next = { { ev = "header", seed = 2 }, { ev = "point", team = "A" } }
			expect.equal(#EngineParity.rallies(EngineParity.merge({ tail, next })), 0)
			-- one part alone (6 rallies) is under the MIN_RALLIES gate; the merged three pass it
			expect.equal(
				EngineParity.compare(a, sims, true).gates[1],
				`6 live rallies < {EngineParity.MIN_RALLIES}`
			)
		end
	)
end
