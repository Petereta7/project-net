--!strict
-- T-260 (A-262) sweep report, flag 0 vs flag 1 (Bot.ReceiveAtSweet), same seeds. From two MatchLog folders (every
-- *.jsonl under each; seed from the file name match-<seed>-<fps>.jsonl):
--   * the bots' receive contact height above the root: accepted Receive touches (not serves, not dives), contact.Y -
--     BotBrain.STANDING_Y (a receiving bot stands on the floor, its root at STANDING_Y): median, p10 / p90;
--   * the receive-to-setter-target error (tests/PassDist: a possession's touch 1 -> its touch 2 contact, flat distance
--     to BotTeam.setterTarget; serve passes + digs pooled, and each split): median per arm, and the paired difference
--     of medians (flag 1 - flag 0) with a 95 % CI by a seed-cluster bootstrap (2000 resamples of the 60 seeds, the
--     same draw for both arms, fixed RNG seed 260);
--   * touches per rally (report).
-- Usage: lune run tools/t260_report <flag0-dir> <flag1-dir>
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local BotBrain = require("../src/shared/BotBrain")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local PassDist = require("../tests/PassDist")

type Seed = { heights: { number }, serve: { number }, dig: { number }, rallies: number, touches: number }

local function logs(dir: string, out: { string })
	local names = fs.readDir(dir)
	table.sort(names)
	for _, name in names do
		local full = dir .. "/" .. name
		if fs.isDir(full) then
			logs(full, out)
		elseif string.sub(name, -6) == ".jsonl" then
			table.insert(out, full)
		end
	end
end

local function collect(dir: string): { [number]: Seed }
	local paths: { string } = {}
	logs(dir, paths)
	local out: { [number]: Seed } = {}
	for _, path in paths do
		local seed = tonumber(string.match(path, "match%-(%d+)%-%d+%.jsonl$"))
		assert(seed, `no seed in {path}`)
		local events = MatchRecord.decodeAll(MatchLog.split(fs.readFile(path)))
		local s: Seed = { heights = {}, serve = {}, dig = {}, rallies = 0, touches = 0 }
		for _, e in events do
			if e.ev == "rally" then
				s.rallies += 1
			elseif e.ev == "touch" and e.accepted then
				s.touches += 1
				if e.kind == "Receive" and not e.serve and type(e.contact) == "table" then
					table.insert(s.heights, e.contact[2] - BotBrain.STANDING_Y)
				end
			end
		end
		local split = PassDist.collect(events)
		s.serve, s.dig = split.serve.dists, split.dig.dists
		out[seed :: number] = s
	end
	return out
end

local function median(xs: { number }): number
	local c = table.clone(xs)
	table.sort(c)
	local n = #c
	if n == 0 then
		return 0 / 0
	end
	if n % 2 == 1 then
		return c[(n + 1) // 2]
	end
	return (c[n // 2] + c[n // 2 + 1]) / 2
end

local function quantile(xs: { number }, q: number): number
	local c = table.clone(xs)
	table.sort(c)
	return c[math.clamp(math.floor(q * (#c - 1) + 1.5), 1, #c)]
end

local function pooled(by: { [number]: Seed }, seeds: { number }, field: string): { number }
	local out = {}
	for _, k in seeds do
		local s = by[k] :: any
		for _, x in s[field] do
			table.insert(out, x)
		end
	end
	return out
end

local args = process.args
if #args < 2 then
	print("usage: lune run tools/t260_report <flag0-dir> <flag1-dir>")
	process.exit(2)
end
local a, b = collect(args[1]), collect(args[2])
local seeds: { number } = {}
for k in a do
	assert(b[k], `seed {k} missing from {args[2]}`)
	table.insert(seeds, k)
end
table.sort(seeds)
print(`{#seeds} paired seeds`)

local ha, hb = pooled(a, seeds, "heights"), pooled(b, seeds, "heights")
print(
	string.format(
		"receive contact above the root: flag 0 median %.2f (p10 %.2f, p90 %.2f, n %d) -> flag 1 median %.2f (p10 %.2f, p90 %.2f, n %d)",
		median(ha),
		quantile(ha, 0.1),
		quantile(ha, 0.9),
		#ha,
		median(hb),
		quantile(hb, 0.1),
		quantile(hb, 0.9),
		#hb
	)
)

-- a fixed LCG (no Roblox Random under Lune): the same resamples every run
local state = 260
local function nextInt(n: number): number
	state = (state * 1103515245 + 12345) % 2147483648
	return state % n + 1
end
local function diffCI(fields: { string }): (number, number, number, number, number)
	local function both(by: { [number]: Seed }, ss: { number }): { number }
		local out = {}
		for _, f in fields do
			for _, x in pooled(by, ss, f) do
				table.insert(out, x)
			end
		end
		return out
	end
	local m0, m1 = median(both(a, seeds)), median(both(b, seeds))
	local diffs = {}
	for _ = 1, 2000 do
		local draw = {}
		for _ = 1, #seeds do
			table.insert(draw, seeds[nextInt(#seeds)])
		end
		table.insert(diffs, median(both(b, draw)) - median(both(a, draw)))
	end
	table.sort(diffs)
	return m0, m1, m1 - m0, diffs[51], diffs[1950]
end
for _, row in { { "all", { "serve", "dig" } }, { "serve", { "serve" } }, { "dig", { "dig" } } } do
	local m0, m1, d, lo, hi = diffCI(row[2] :: { string })
	print(
		string.format(
			"pass error to the setter target (%s): median %.3f -> %.3f, diff %+.3f, 95%% CI [%+.3f, %+.3f]",
			row[1] :: string,
			m0,
			m1,
			d,
			lo,
			hi
		)
	)
end
local ra, ta, rb, tb = 0, 0, 0, 0
for _, k in seeds do
	ra += a[k].rallies
	ta += a[k].touches
	rb += b[k].rallies
	tb += b[k].touches
end
print(string.format("touches per rally: %.3f (%d rallies) -> %.3f (%d rallies)", ta / ra, ra, tb / rb, rb))
