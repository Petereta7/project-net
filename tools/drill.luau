--!strict
-- T-108 part 3b: run drills (tests/Drills.luau) and print their outcome rates.
-- Usage:
--   lune run tools/drill [<name> | all] [n=20] [seed=1] [fps=60] [team=A]
--       library drill(s), n instances each: outcome counts / rates, mean score with a 95 % CI, void share, s per drill
--   lune run tools/drill --from-heatmap <heatmap-X.json> [top=5] [per=4] [seed=1] [fps=60]
--       attack drills from tools/heatmap's top cells (the defending team = the map's team)
--   lune run tools/drill realism=<matches> [rallies=25] [n=200] [seed=1] [workers=K]
--       the realism guard (A-087, tests/DrillRealism): each guarded drill's forced runs (n each, + its *Cell variant for
--       reference) vs the same shot class in <matches> full 6v6 matches (CRN, no Stillpoint, seeds seed..seed+matches-1):
--       kill / blocked / dug point differences with Newcombe 95 % CIs, the verdict (pass / refuse / unguarded: too rare)
--       and the classDenied share. Writes the verdicts to .cache/drills/realism.json keyed by the check_all fingerprint
--       (tools/bot_tune reads it); a tree that changed during the run writes nothing. K local Lune workers (default
--       min(10, cores - 1)). 40 matches is the guard's size (deepCorner needs n >= 100).
--   (internal) lune run tools/drill --realism-worker <job.json> <out.json>
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local task = require("@lune/task")
local DateTime = require("@lune/datetime")
local CommitGuard = require("../tests/CommitGuard")
local DrillRealism = require("../tests/DrillRealism")
local Drills = require("../tests/Drills")
local GuardDeps = require("./GuardDeps")
local Paired = require("../tests/Paired")

-- A realism worker: one match's situations, or a slice of one drill's runs.
if process.args[1] == "--realism-worker" then
	local job = serde.decode("json", fs.readFile(process.args[2]))
	local out = if job.kind == "match"
		then DrillRealism.matchSituations(job.seed, job.rallies, job.fps)
		else DrillRealism.drillRuns(job.name, job.seed, job.from, job.to, job.fps)
	fs.writeFile(process.args[3], serde.encode("json", out))
	return
end

local args: { [string]: string } = {}
local positional: { string } = {}
local heatmapPath: string? = nil
local i = 1
while i <= #process.args do
	local a = process.args[i]
	local k, v = string.match(a, "^(%w+)=(.+)$")
	if a == "--from-heatmap" then
		heatmapPath = process.args[i + 1]
		i += 1
	elseif k then
		args[k :: string] = v :: string
	else
		table.insert(positional, a)
	end
	i += 1
end
local function num(key: string, default: number): number
	local v = args[key]
	if v == nil then
		return default
	end
	local n = tonumber(v)
	if n == nil then
		print(`{key}={v} is not a number`)
		process.exit(1)
	end
	return n :: number
end

local seed = num("seed", 1)
local n = num("n", 20)
local fps = num("fps", 60)
local team = args.team or "A"
if team ~= "A" and team ~= "B" then
	print("team must be A or B")
	process.exit(1)
end

type Tally = { counts: { [string]: number }, scores: { number }, total: number, secs: number, denied: number }

local function newTally(): Tally
	return { counts = {}, scores = {}, total = 0, secs = 0, denied = 0 }
end

local function add(t: Tally, r: Drills.Result, secs: number)
	t.counts[r.outcome] = (t.counts[r.outcome] or 0) + 1
	t.total += 1
	if r.classDenied then
		t.denied += 1
	end
	t.secs += secs
	if r.outcome ~= "void" then
		table.insert(t.scores, r.score)
	end
end

local function rate(t: Tally, outcome: string): number?
	local valid = t.total - (t.counts.void or 0)
	if valid <= 0 then
		return nil
	end
	return (t.counts[outcome] or 0) / valid
end

local function line(name: string, t: Tally)
	local parts = {}
	for _, o in Drills.OUTCOMES do
		local c = t.counts[o]
		if c and o ~= "void" then
			table.insert(parts, string.format("%s %d (%.0f %%)", o, c, (rate(t, o) :: number) * 100))
		end
	end
	local score = "-"
	if #t.scores > 0 then
		local s = Paired.summary(t.scores)
		score = string.format("%.3f [%.3f, %.3f]", s.mean, s.lo, s.hi)
	end
	print(
		string.format(
			"%-14s n %d  void %d  classDenied %d  %s  score %s  %.2f s / drill",
			name,
			t.total,
			t.counts.void or 0,
			t.denied,
			table.concat(parts, ", "),
			score,
			t.secs / math.max(t.total, 1)
		)
	)
end

local function runSpecs(name: string, specs: { Drills.Spec }): Tally
	local t = newTally()
	for _, spec in specs do
		local t0 = os.clock()
		local ok, r = pcall(Drills.run, spec, { fps = fps })
		if not ok then
			print(`{name} #{spec.index}: {string.sub(tostring(r), 1, 2000)}`)
			process.exit(1)
		end
		add(t, r :: Drills.Result, os.clock() - t0)
	end
	line(name, t)
	return t
end

local function library(name: string): Tally
	local specs = {}
	for index = 1, n do
		table.insert(specs, Drills.build(name, seed, index, team))
	end
	return runSpecs(name, specs)
end

if heatmapPath then
	local json = serde.decode("json", fs.readFile(heatmapPath))
	local specs = Drills.fromHeatmap(json, seed, num("per", 4), num("top", 5))
	local byName: { [string]: { Drills.Spec } } = {}
	local order = {}
	for _, s in specs do
		if not byName[s.name] then
			byName[s.name] = {}
			table.insert(order, s.name)
		end
		table.insert(byName[s.name], s)
	end
	print(`{#specs} drills from {heatmapPath} (defending team {json.team})`)
	for _, name in order do
		runSpecs(name, byName[name])
	end
	return
end

local matches = args.realism and num("realism", 0) or nil
if matches then
	if matches < 1 or matches % 1 ~= 0 then
		print("realism=<matches> must be a whole number >= 1")
		process.exit(1)
	end
	local rallies = num("rallies", 25)
	local perDrill = if args.n then n else 200
	local cpu = tonumber(process.env.NUMBER_OF_PROCESSORS or "")
	if not cpu then
		local r = process.exec("nproc", {})
		cpu = if r.ok then tonumber((string.gsub(r.stdout, "%s+", ""))) or 2 else 2
	end
	local workers = math.max(1, math.min(num("workers", 10), (cpu :: number) - 1))
	local before = CommitGuard.currentFingerprint(GuardDeps)
	-- jobs: one per match, drills in slices of 25
	local jobs: { { [string]: any } } = {}
	for m = 0, matches - 1 do
		table.insert(jobs, { kind = "match", seed = seed + m, rallies = rallies, fps = fps })
	end
	local names = {}
	for _, g in Drills.GUARDED do
		table.insert(names, g)
		table.insert(names, g .. "Cell")
	end
	for _, name in names do
		for from = 1, perDrill, 25 do
			table.insert(
				jobs,
				{
					kind = "drills",
					name = name,
					seed = seed,
					from = from,
					to = math.min(from + 24, perDrill),
					fps = fps,
				}
			)
		end
	end
	local scratch = ".cache/drills/jobs"
	fs.writeDir(scratch)
	local results: { any } = table.create(#jobs)
	local errors: { string } = {}
	local nextJob, running = 1, 0
	local t0 = DateTime.now().unixTimestampMillis
	local function launch(k: number)
		local jobPath, outPath = `{scratch}/job-{k}.json`, `{scratch}/out-{k}.json`
		fs.writeFile(jobPath, serde.encode("json", jobs[k]))
		running += 1
		task.spawn(function()
			local r = process.exec("lune", { "run", "tools/drill", "--realism-worker", jobPath, outPath })
			if r.ok and fs.isFile(outPath) then
				results[k] = serde.decode("json", fs.readFile(outPath))
				fs.removeFile(outPath)
			else
				table.insert(
					errors,
					`job {k} ({jobs[k].kind}) exit {r.code}: {string.sub(r.stderr, 1, 2000)}`
				)
			end
			fs.removeFile(jobPath)
			running -= 1
		end)
	end
	while nextJob <= #jobs or running > 0 do
		while running < workers and nextJob <= #jobs do
			launch(nextJob)
			nextJob += 1
		end
		task.wait(0.05)
	end
	if #errors > 0 then
		print(table.concat(errors, "\n"))
		process.exit(1)
	end
	local situations: { DrillRealism.Situation } = {}
	local runs: { [string]: { DrillRealism.Run } } = {}
	for k, job in jobs do
		if job.kind == "match" then
			for _, s in results[k] do
				table.insert(situations, s)
			end
		else
			local list = runs[job.name] or {}
			runs[job.name] = list
			for _, r in results[k] do
				table.insert(list, r)
			end
		end
	end
	local verdicts = DrillRealism.verdicts(situations, runs)
	print(
		string.format(
			"realism: %d matches x %d rallies (seeds %d..%d), %d runs per drill, %d jobs on %d workers, %.0f s",
			matches,
			rallies,
			seed,
			seed + matches - 1,
			perDrill,
			#jobs,
			workers,
			(DateTime.now().unixTimestampMillis - t0) / 1000
		)
	)
	for _, l in DrillRealism.lines(verdicts) do
		print(l)
	end
	local after = CommitGuard.currentFingerprint(GuardDeps)
	if before == nil or after ~= before then
		print("guarded files changed during the run (or git failed): no cache written")
		process.exit(1)
	end
	fs.writeFile(
		DrillRealism.CACHE,
		serde.encode("json", {
			version = DrillRealism.VERSION,
			fingerprint = after,
			matches = matches,
			rallies = rallies,
			n = perDrill,
			seed = seed,
			verdicts = verdicts,
		}, true)
	)
	print(`verdicts written to {DrillRealism.CACHE} (fingerprint {string.sub(after :: string, 1, 12)})`)
	return
end

local which = positional[1] or "all"
if which == "all" then
	for _, name in Drills.LIBRARY do
		library(name)
	end
else
	local known = false
	for _, name in Drills.LIBRARY do
		known = known or name == which
	end
	if not known then
		print(`unknown drill {which} (known: {table.concat(Drills.LIBRARY, ", ")})`)
		process.exit(1)
	end
	library(which)
end
