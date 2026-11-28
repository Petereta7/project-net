--!strict
-- R-066 step 1: per-arm diagnosis of the phase swing (tests/PhaseDiag.luau) from MatchLog directories.
-- Usage: lune run tools/phase_diag <dir> [more dirs...]   (one dir per arm, e.g. `match_record <dir> 20 8500 set 60 1 6 0
--        aimcommit=0.15 phase=0.0166667`; the R-066 arms are in tools/r066_arms.txt, one "<name> <fps> <options...>" per line:
--        cat tools/r066_arms.txt | xargs -P 8 -L 1 sh -c 'lune run tools/match_record .cache/r066/$0 20 8500 set $1 1 6 0 $2 $3 $4')
-- Prints per arm: dig / kill / side-out % (and the per-match range), the missed-reachable reasons (T-094), then the
-- plan-choice histograms (grid k, charge, set -> contact, spike speed) and the execution errors (jump / contact /
-- dive / pre-dive start vs the plan).
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local PhaseDiag = require("../tests/PhaseDiag")

local function pct(n: number?, d: number?): number
	return 100 * (n or 0) / math.max(d or 0, 1)
end

for _, dir in process.args do
	local names = fs.readDir(dir)
	table.sort(names)
	local all = {}
	local diag = PhaseDiag.new()
	local perMatch = { dig = {}, kill = {}, sideOut = {} }
	local header: any = nil
	for _, name in names do
		if string.sub(name, -6) == ".jsonl" then
			local events = MatchRecord.decodeAll(MatchLog.split(fs.readFile(dir .. "/" .. name)))
			header = header or events[1]
			table.insert(all, events)
			PhaseDiag.add(diag, events)
			local c = MatchRecord.summarise({ events }).counts
			table.insert(perMatch.dig, pct(c.digs, c.attacks))
			table.insert(perMatch.kill, pct(c.kills, c.attacks))
			table.insert(perMatch.sideOut, pct(c.sideOuts, c.rallies))
		end
	end
	local c = MatchRecord.summarise(all).counts
	print(
		string.format(
			"== %s  (fps %s, aimCommit %s, phase %s, %d matches, %d rallies, %d attacks)",
			dir,
			tostring(header and header.fps),
			tostring(header and header.aimCommit),
			tostring(header and header.gridPhase),
			#all,
			c.rallies or 0,
			c.attacks or 0
		)
	)
	local function range(xs: { number }): string
		local _, lo, hi = PhaseDiag.stats(xs)
		return string.format("[%.0f..%.0f]", lo or 0, hi or 0)
	end
	print(
		string.format(
			"  dig %.1f %%  %s   kill %.1f %%  %s   side-out %.1f %%  %s   block touch %.1f %%",
			pct(c.digs, c.attacks),
			range(perMatch.dig),
			pct(c.kills, c.attacks),
			range(perMatch.kill),
			pct(c.sideOuts, c.rallies),
			range(perMatch.sideOut),
			pct(c.blockTouches, c.attacks)
		)
	)
	local reasons = {}
	for k, v in c do
		if string.sub(k, 1, 5) == "miss_" then
			table.insert(reasons, { k = string.sub(k, 6), v = v })
		end
	end
	table.sort(reasons, function(a, b)
		return a.v > b.v
	end)
	local parts = {}
	for _, r in reasons do
		table.insert(parts, `{r.k} {r.v}`)
	end
	print(
		string.format(
			"  missed reachable %d (%.1f %% of attacks): %s",
			c.missReachable or 0,
			pct(c.missReachable, c.attacks),
			table.concat(parts, ", ")
		)
	)
	for _, line in PhaseDiag.report(diag) do
		print(line)
	end
end
