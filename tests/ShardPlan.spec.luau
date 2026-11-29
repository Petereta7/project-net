--!strict
-- A-066 follow-up: the time-balanced shard split (tests/ShardPlan) and the checked-in table (tests/ShardTimes).
-- Rows: every test lands in exactly one shard, the split is deterministic (order-free), it balances a skewed table
-- better than the old every-n-th split, unlisted tests still get a shard, and the `--times` reader / table writer.

local ShardPlan = require("./ShardPlan")
local ShardTimes = require("./ShardTimes") :: { [string]: number }
local expect = require("./expect")

-- A skewed slow tier like the real one: a few long sim rows, many short ones, in file-name order.
local function skewed(): ({ string }, { [string]: number })
	local keys: { string } = {}
	local times: { [string]: number } = {}
	local secs = { 120, 90, 60, 45, 30, 20, 12, 8, 6, 5, 4, 3, 2, 2, 1, 1, 1, 0.5 }
	for i, s in secs do
		local key = ShardPlan.key(string.format("F%02d.spec.luau", i), `row {i}`)
		table.insert(keys, key)
		times[key] = s
	end
	return keys, times
end

local function maxOf(xs: { number }): number
	local m = -math.huge
	for _, x in xs do
		m = math.max(m, x)
	end
	return m
end

-- A seeded shuffle (no math.random state shared with other specs).
local function shuffled(keys: { string }, seed: number): { string }
	local out = table.clone(keys)
	local state = seed
	for i = #out, 2, -1 do
		state = (state * 1103515245 + 12345) % 2147483648
		local j = (state % i) + 1
		out[i], out[j] = out[j], out[i]
	end
	return out
end

return function(test)
	test("every test lands in exactly one shard 1..n, listed or not, for n = 1..5", function()
		local keys, times = skewed()
		-- Three tests the table doesn't know (a new slow row) must still get a shard.
		for i = 1, 3 do
			table.insert(keys, ShardPlan.key("New.spec.luau", `unlisted {i}`))
		end
		for n = 1, 5 do
			local shardOf, loads = ShardPlan.assign(keys, times, n)
			expect.equal(#loads, n)
			local perShard: { number } = table.create(n, 0)
			local seen = 0
			for _, k in keys do
				local s = shardOf[k]
				expect.truthy(s ~= nil and s >= 1 and s <= n, `{k} -> {s} (n {n})`)
				perShard[s :: number] += 1
				seen += 1
			end
			local assigned = 0
			for _ in shardOf do
				assigned += 1
			end
			expect.equal(assigned, #keys) -- nothing extra, nothing dropped
			expect.equal(seen, #keys)
			if n <= #keys then
				for s = 1, n do
					expect.truthy(perShard[s] >= 1, `shard {s}/{n} got no test`)
				end
			end
		end
	end)

	test("the split is deterministic: the same keys in any order give the same shards and loads", function()
		local keys, times = skewed()
		local base, baseLoads = ShardPlan.assign(keys, times, 3)
		for seed = 1, 5 do
			local other, otherLoads = ShardPlan.assign(shuffled(keys, seed), times, 3)
			for _, k in keys do
				expect.equal(other[k], base[k], k)
			end
			for s = 1, 3 do
				expect.equal(otherLoads[s], baseLoads[s])
			end
		end
		-- Equal times tie-break by key, not by input order.
		local tie = { "b", "a", "c", "d" }
		local t = { a = 1, b = 1, c = 1, d = 1 }
		local x = ShardPlan.assign(tie, t, 2)
		local y = ShardPlan.assign({ "d", "c", "b", "a" }, t, 2)
		for _, k in tie do
			expect.equal(x[k], y[k])
		end
		expect.equal(x.a, 1)
		expect.equal(x.b, 2)
	end)

	test("longest-first balances a skewed tier better than the old every-n-th split", function()
		local keys, times = skewed()
		local _, loads = ShardPlan.assign(keys, times, 3)
		local total = 0
		for _, k in keys do
			total += times[k]
		end
		-- The old split: test i (file-name order) went to shard ((i - 1) mod 3) + 1.
		local old = { 0, 0, 0 }
		for i, k in keys do
			old[((i - 1) % 3) + 1] += times[k]
		end
		local new, was = maxOf(loads), maxOf(old)
		expect.truthy(new < was, `balanced max {new} vs every-n-th {was}`)
		-- LPT's bound: within 4/3 of the ideal, and never below the longest single test.
		expect.truthy(new <= math.max(total / 3, 120) * 4 / 3, `max {new}, total {total}`)
		expect.truthy(new >= 120)
		-- The loads add up to the total.
		expect.near(loads[1] + loads[2] + loads[3], total, 1e-9)
	end)

	test("an unlisted test costs the table's median; an empty table costs 1 s", function()
		expect.equal(ShardPlan.defaultCost({}), 1)
		expect.equal(ShardPlan.defaultCost({ a = 1, b = 5, c = 9 }), 5)
		expect.equal(ShardPlan.defaultCost({ a = 1, b = 3, c = 9, d = 100 }), 6)
		local _, loads = ShardPlan.assign({ "x", "y" }, { a = 4 }, 2)
		expect.equal(loads[1], 4)
		expect.equal(loads[2], 4)
	end)

	test("parseTimes reads tests/run --times output; render writes a table that round-trips", function()
		local out = table.concat({
			"",
			"MatchSim.spec.luau",
			"  PASS  60 rallies (seed 3) [slow] (41.27 s)",
			"  PASS  fast row (with parens) (0.01 s)",
			"Crn.spec.luau\r",
			"  PASS  same hash [slow] (12.50 s)\r",
			"  FAIL  broken [slow] (3.00 s)",
			"        some error (1.00 s)",
			"",
			"[tests] 2 spec file(s), 3 passed, 1 failed, tier slow, 60.0 s",
		}, "\n")
		local times, failedLines = ShardPlan.parseTimes(out)
		expect.equal(failedLines, 1)
		expect.equal(times["MatchSim.spec.luau > 60 rallies (seed 3)"], 41.27)
		expect.equal(times["MatchSim.spec.luau > fast row (with parens)"], 0.01)
		expect.equal(times["Crn.spec.luau > same hash"], 12.5)
		expect.equal(times["Crn.spec.luau > broken"], nil)
		local src = ShardPlan.render(times, "note")
		expect.truthy(string.find(src, '["Crn.spec.luau > same hash"] = 12.50,', 1, true) ~= nil, src)
		-- Sorted keys: Crn before MatchSim.
		local crn = string.find(src, "Crn.spec", 1, true) :: number
		local ms = string.find(src, "MatchSim.spec", 1, true) :: number
		expect.truthy(crn < ms)
		local luau = require("@lune/luau")
		local back = luau.load(src)() :: { [string]: number }
		for k, v in times do
			expect.near(back[k], v, 0.005, k)
		end
	end)

	test("the checked-in table: every key names a real spec file, and it balances 3 shards", function()
		local fs = require("@lune/fs")
		local keys: { string } = {}
		local longest, total = 0, 0
		for k, secs in ShardTimes do
			table.insert(keys, k)
			local file = string.match(k, "^(.-%.spec%.luau) > ")
			expect.truthy(file ~= nil and fs.isFile(`tests/{file}`), `stale key "{k}"`)
			longest = math.max(longest, secs)
			total += secs
		end
		expect.truthy(#keys >= 1, "tests/ShardTimes.luau is empty: run `lune run tools/shard_times`")
		local _, loads = ShardPlan.assign(keys, ShardTimes, 3)
		local worst = maxOf(loads)
		expect.truthy(
			worst <= math.max(total / 3 * 1.2, longest),
			`max shard {worst} s vs ideal {total / 3} s (longest test {longest} s)`
		)
	end)
end
