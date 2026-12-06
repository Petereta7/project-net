--!strict
-- A-187: the per-team table of crossed runs (teamparams=: each team its own BotParams), from MatchLog files. A directory
-- reads every *.jsonl under it; a path with /p<k>/ is phase k (sim_sweep --phases), else phase 0. Give both halves of a
-- side-swapped arm (A on / B off and A off / B on, same seeds): a team is its params (tests/TeamSplit), so the two
-- halves pool per (seed, phase) and serve order / court side cancel out.
-- Per team: every TeamSplit ratio as phase means, pass medians; with exactly two teams, the paired difference
-- (first - second, the non-default team first) with its 95 % CI clustered by seed (tests/PhaseSweep.pairedDiff).
-- Usage: lune run tools/team_split <dir-or-log> [more...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local PassDist = require("../tests/PassDist")
local PhaseSweep = require("../tests/PhaseSweep")
local TeamSplit = require("../tests/TeamSplit")

local paths: { string } = {}
local function add(path: string)
	if fs.isDir(path) then
		local names = fs.readDir(path)
		table.sort(names)
		for _, name in names do
			local full = path .. "/" .. name
			if fs.isDir(full) then
				add(full)
			elseif string.sub(name, -6) == ".jsonl" then
				table.insert(paths, full)
			end
		end
	elseif fs.isFile(path) then
		table.insert(paths, path)
	else
		print(`not found: {path}`)
		process.exit(2)
	end
end
for _, arg in process.args do
	add(arg)
end
if #paths == 0 then
	print("usage: lune run tools/team_split <dir-or-log> [more...]")
	process.exit(2)
end

-- label -> "seed/phase" -> Tally
local byLabel: { [string]: { [string]: TeamSplit.Tally } } = {}
local total: { [string]: TeamSplit.Tally } = {}
local phases = 1
for _, path in paths do
	local events = MatchRecord.decodeAll(MatchLog.split(fs.readFile(path)))
	local head = events[1]
	local seed = if type(head) == "table" then head.seed else nil
	if type(seed) ~= "number" then
		print(`{path}: no header seed`)
		process.exit(2)
	end
	local phase = tonumber(string.match(string.gsub(path, "\\", "/"), "/p(%d+)/") or "0") or 0
	phases = math.max(phases, phase + 1)
	for label, t in TeamSplit.collect(events) do
		local units = byLabel[label]
		if not units then
			units = {}
			byLabel[label] = units
			total[label] = TeamSplit.newTally()
		end
		local key = `{seed}/{phase}`
		local u = units[key]
		if not u then
			u = TeamSplit.newTally()
			units[key] = u
		end
		TeamSplit.merge(u, t)
		TeamSplit.merge(total[label], t)
	end
end

local labels: { string } = {}
for label in byLabel do
	table.insert(labels, label)
end
table.sort(labels, function(a, b)
	if (a == "default") ~= (b == "default") then
		return b == "default"
	end
	return a < b
end)

local function unitsOf(label: string): { PhaseSweep.Unit }
	local out: { PhaseSweep.Unit } = {}
	for key, t in byLabel[label] do
		local s, p = string.match(key, "^(%-?%d+)/(%d+)$")
		table.insert(out, { seed = tonumber(s) :: number, phase = tonumber(p) :: number, m = t.m })
	end
	return out
end

local function pct(v: number?): string
	return if v then string.format("%5.1f", 100 * v) else "  -  "
end

print(`{#paths} logs, {phases} phase(s); a team = its BotParams (tests/TeamSplit); ratios = phase means, %`)
for _, label in labels do
	local units = unitsOf(label)
	print("")
	print(`team {label} ({#units} seed x phase units)`)
	for _, k in TeamSplit.KEYS do
		local row = PhaseSweep.phaseRow(units, k, phases)
		local per = {}
		for i = 1, phases do
			per[i] = pct(row.perPhase[i])
		end
		local w, n = 0, 0
		for _, u in units do
			w += u.m[k].w
			n += u.m[k].n
		end
		print(
			string.format(
				"  %-9s mean %s  phases %s  (%d / %d)",
				k,
				pct(row.mean),
				table.concat(per, " "),
				w,
				n
			)
		)
	end
	for _, line in PassDist.report(total[label].pass) do
		print(`  {line}`)
	end
	local sets = total[label].m.set.n
	print(
		string.format(
			"  pre-dives %d  per set %.2f  (%d sets)",
			total[label].preDives,
			if sets > 0 then total[label].preDives / sets else 0,
			sets
		)
	)
end
if #labels == 2 then
	local a, b = unitsOf(labels[1]), unitsOf(labels[2])
	print("")
	print(`paired difference ({labels[1]}) - ({labels[2]}), same seed x phase, 95 % CI clustered by seed:`)
	for _, k in TeamSplit.KEYS do
		local d, why = PhaseSweep.pairedDiff(a, b, k, phases)
		if d then
			print(
				string.format(
					"  %-9s %+5.1f pts  95 %% CI [%+5.1f, %+5.1f]%s  (%d seeds)",
					k,
					100 * d.d,
					100 * d.lo,
					100 * d.hi,
					if d.lo > 0 or d.hi < 0 then " *" else "  ",
					d.seeds
				)
			)
		else
			print(`  {k}: {why}`)
		end
	end
	print("  (* = the CI excludes 0)")
end
