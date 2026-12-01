--!strict
-- T-123 part 3, the replay check of the stopping rule: runs tests/SeqTest's looks over two FINISHED --phases sweeps
-- (their per seed x phase logs or --metrics-only digests, read with tools/SweepFiles like sim_sweep --against) and
-- prints, per comparison, the look each declared metric would have stopped at and its verdict next to the full run's
-- own verdict (today's plain 95 % CI on every seed: excludes 0 -> differs, inside +-margin -> same). A mismatch is
-- named; T-123 says: keep the full 60 for that decision type.
--
-- Usage: lune run tools/seq_replay [--early-stop <spec>|default] [--seed0 8500] [--matches 60] [--phases 4] [--fps 60]
--        [--look-size 10] <this-dir> <baseline-dir> [<this-dir> <baseline-dir> ...]
-- Each pair is one comparison (this - baseline), as `sim_sweep --phases 4 --against <baseline-dir>` reported it.
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local PhaseSweep = require("../tests/PhaseSweep")
local SeqTest = require("../tests/SeqTest")
local SweepFiles = require("./SweepFiles")

local spec = "default"
local seed0, matches, phases, fps, lookSize = 8500, 60, 4, 60, SeqTest.LOOK_SIZE
local dirs: { string } = {}
local i = 1
local args = process.args
while i <= #args do
	local a = args[i]
	local function num(): number
		i += 1
		local v = tonumber(args[i])
		if v == nil then
			print(`seq_replay: {a} needs a number`)
			process.exit(2)
		end
		return v :: number
	end
	if a == "--early-stop" then
		i += 1
		spec = args[i]
	elseif a == "--seed0" then
		seed0 = num()
	elseif a == "--matches" then
		matches = num()
	elseif a == "--phases" then
		phases = num()
	elseif a == "--fps" then
		fps = num()
	elseif a == "--look-size" then
		lookSize = num()
	else
		table.insert(dirs, a)
	end
	i += 1
end
if #dirs == 0 or #dirs % 2 ~= 0 then
	print("seq_replay: give <this-dir> <baseline-dir> pairs (see the header)")
	process.exit(2)
end
local specs, why = SeqTest.parseSpec(spec)
if specs == nil then
	print(`seq_replay: {why}`)
	process.exit(2)
end
local _, kwhy = SeqTest.looksOf(matches, lookSize)
if kwhy then
	print(`seq_replay: {kwhy}`)
	process.exit(2)
end

local seeds: { number } = {}
for s = seed0, seed0 + matches - 1 do
	table.insert(seeds, s)
end

local function pair(a: { any }, b: { any }, key: string): ({ d: number, se: number, seeds: number }?, string?)
	local diff, dwhy = PhaseSweep.pairedDiff(a, b, key, phases)
	return if diff then { d = diff.d, se = diff.se, seeds = diff.seeds } else nil, dwhy
end

-- The full run's own verdict on every seed: today's plain 95 % CI.
local function fullVerdict(
	d: number,
	se: number,
	df: number,
	margin: number
): (SeqTest.Verdict, number, number)
	local h = SeqTest.t975(df) * se
	local lo, hi = d - h, d + h
	local differs, same = lo > 0 or hi < 0, lo > -margin and hi < margin
	return (if differs and same
		then "differs+same"
		elseif differs then "differs"
		elseif same then "same"
		else "none"),
		lo,
		hi
end

local function pts(v: number, scale: number): string
	return if scale == 100 then string.format("%+.1f", 100 * v) else string.format("%+.3f", v)
end

local totalSets, totalFull, mismatches = 0, 0, 0
print(
	`seq_replay: {#dirs // 2} comparison(s), seeds {seed0}..{seed0 + matches - 1} x {phases} phases, looks of {lookSize}, declared {spec}`
)
for p = 1, #dirs, 2 do
	local this, base = dirs[p], dirs[p + 1]
	local a, awhy = SweepFiles.phaseUnits(this, seeds, fps, phases)
	local b, bwhy = SweepFiles.phaseUnits(base, seeds, fps, phases)
	print(`\n{this}  vs  {base}`)
	if a == nil or b == nil then
		print(`  skipped: {awhy or bwhy}`)
		continue
	end
	local mismatch = PhaseSweep.crnMismatch(a, b)
	if mismatch then
		print(`  skipped: {mismatch}`)
		continue
	end
	local st = SeqTest.replay(a, b, seeds, specs :: { SeqTest.Spec }, lookSize, pair)
	totalSets += st.sets
	totalFull += matches
	print(
		string.format(
			"  rule: %s at look %d of %d (%d of %d sets)",
			if st.look < st.K then "STOPPED" else "ran the distance",
			st.look,
			st.K,
			st.sets,
			matches
		)
	)
	for _, row in st.rows do
		local s = row.spec
		local full = assert(pair(a, b, s.key))
		local fv, flo, fhi = fullVerdict(full.d, full.se, full.seeds - 1, s.ratioMargin)
		local dc = row.decision
		local ev: SeqTest.Verdict = if dc then dc.verdict else "none"
		-- "differs" must agree in direction too; "differs+same" counts as differs and as same.
		local function has(v: SeqTest.Verdict, what: string): boolean
			return v == what or v == "differs+same"
		end
		local agree = (has(ev, "differs") == has(fv, "differs"))
			and (not has(ev, "differs") or ((row.d :: number) > 0) == (full.d > 0))
		if not agree then
			mismatches += 1
		end
		print(
			string.format(
				"  %-22s rule: %-12s look %s  diff %s [%s, %s]   full 60: %-12s diff %s [%s, %s]   %s",
				s.label .. " +-" .. tostring(s.margin),
				ev,
				if row.decidedAt then tostring(row.decidedAt) else "-",
				if row.d then pts(row.d :: number, s.scale) else "?",
				if dc then pts(dc.lo, s.scale) else "?",
				if dc then pts(dc.hi, s.scale) else "?",
				fv,
				pts(full.d, s.scale),
				pts(flo, s.scale),
				pts(fhi, s.scale),
				if agree then "match" else "MISMATCH"
			)
		)
	end
end
print(
	string.format(
		"\nseq_replay: %d of %d sets run (%.0f %%), %d mismatching metric verdict(s)",
		totalSets,
		totalFull,
		if totalFull > 0 then 100 * totalSets / totalFull else 0,
		mismatches
	)
)
process.exit(if mismatches > 0 then 1 else 0)
