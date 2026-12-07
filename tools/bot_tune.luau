--!strict
-- T-108 part 4: CMA-ES bot tuning over drills (tests/BotTune.luau is the pure core; this is files + workers + report).
-- It never edits Config: the output is a champion param file and a report. Adoption is an Architect / human decision.
--
-- Usage:
--   lune run tools/bot_tune <run.json> [--workers N] [--resume] [--generations G]
--       runs the run file's generations (or G: more generations on --resume) into .cache/tune/<name>/:
--         state.json      the whole tuner state after the last finished generation (exact; --resume continues from it)
--         history.txt     one line per generation: best / mean fitness (paired gain vs defaults), defaults' score, out
--         champion.json   the champion ({ path: value }): the best validation fitness of the validated sets (R-102),
--                         with its training fitness, generation and (after a report) the held-out verdict
--         report.txt      the held-out report (champion vs defaults per drill: training / validation / held-out gain,
--                         95 % CI, the verdict "held-out gain CI excludes 0"), the full-match checks and the held-out
--                         full matches (when the run file has `fullMatch`, part 4b) + the run hash
--       A finished run (generations reached) only re-writes the report. Without --resume an existing state is refused.
--       League (part 5, run file `league`): a new run snapshots .cache/tune/league/*.json into its state (a bad file is
--       refused); the full-match checks then play the league too (the report lists the win rate vs each opponent and,
--       on held-out matches, vs each archived champion). After the loop, a champion that passed its last full-match
--       check is archived as .cache/tune/league/<name>.json (its id = the run name).
--   lune run tools/bot_tune --report <name> [--workers N]
--       the held-out report for a saved run.
--   (internal) lune run tools/bot_tune --worker <job.json> <out.json>
--
-- Workers are local Lune processes (default min(10, cores - 1)); each plays a slice of one param set's instances. The
-- split can't change a result (BotTune.jobs / merge; BotTune.spec row). `--host` (the shared VM) is not supported
-- until T-105's live check (PROTOCOL "Third Coder").
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local task = require("@lune/task")
local DateTime = require("@lune/datetime")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local BotParams = require("../tests/BotParams")
local BotTune = require("../tests/BotTune")
local VisibleStateGuard = require("../tests/VisibleStateGuard")
local CommitGuard = require("../tests/CommitGuard")
local DrillRealism = require("../tests/DrillRealism")
local Drills = require("../tests/Drills")
local GuardDeps = require("./GuardDeps")
local Paired = require("../tests/Paired")

local LEAGUE_DIR = ".cache/tune/league"

local function nowMs(): number
	return DateTime.now().unixTimestampMillis
end

local function cores(): number
	local n = tonumber(process.env.NUMBER_OF_PROCESSORS or "")
	if n then
		return n
	end
	local r = process.exec("nproc", {})
	return if r.ok then tonumber((string.gsub(r.stdout, "%s+", ""))) or 2 else 2
end

local function fail(msg: string): never
	print(`bot_tune: {msg}`)
	process.exit(2)
	error(msg)
end

local function readJson(path: string): any
	local ok, v = pcall(function()
		return serde.decode("json", fs.readFile(path))
	end)
	if not ok then
		fail(`can't read {path}: {tostring(v)}`)
	end
	return v
end

local function writeJson(path: string, v: any)
	fs.writeFile(path, serde.encode("json", v, true))
end

-- Worker mode --------------------------------------------------------------------------------------------------------
local argv = process.args
if argv[1] == "--worker" then
	local job = BotTune.decodeNumbers(readJson(argv[2]))
	local e = BotTune.evaluate(job.set, job.instances)
	writeJson(argv[3], BotTune.encodeNumbers(e))
	return
end

-- Options ------------------------------------------------------------------------------------------------------------
local runPath: string? = nil
local reportName: string? = nil
local workersArg: number? = nil
local resume = false
local moreGens: number? = nil
do
	local i = 1
	while i <= #argv do
		local a = argv[i]
		if a == "--workers" then
			workersArg = tonumber(argv[i + 1])
			if not workersArg or workersArg < 1 or workersArg % 1 ~= 0 then
				fail("--workers needs a whole number >= 1")
			end
			i += 1
		elseif a == "--generations" then
			moreGens = tonumber(argv[i + 1])
			if not moreGens or moreGens < 1 or moreGens % 1 ~= 0 then
				fail("--generations needs a whole number >= 1")
			end
			i += 1
		elseif a == "--resume" then
			resume = true
		elseif a == "--report" then
			reportName = argv[i + 1]
			i += 1
		elseif a == "--host" then
			fail("--host is not supported until T-105's live check (local workers only)")
		elseif string.sub(a, 1, 2) == "--" then
			fail(`unknown flag {a}`)
		else
			runPath = a
		end
		i += 1
	end
end
local workers = math.max(1, math.min(workersArg or 10, cores() - 1))

-- Parallel evaluation ------------------------------------------------------------------------------------------------
local tmpCounter = 0
local function evalMany(dir: string): BotTune.EvalMany
	return function(sets, instances)
		local jobs = BotTune.jobs(#sets, #instances, workers)
		local results: { BotTune.Eval } = table.create(#jobs)
		local scratch = `{dir}/jobs`
		fs.writeDir(scratch)
		-- run at most `workers` processes at a time
		local nextJob, running = 1, 0
		local errors: { string } = {}
		local function launch(i: number)
			local j = jobs[i]
			tmpCounter += 1
			local jobPath = `{scratch}/job-{tmpCounter}.json`
			local outPath = `{scratch}/out-{tmpCounter}.json`
			writeJson(
				jobPath,
				BotTune.encodeNumbers({
					set = sets[j.set],
					instances = BotTune.slice(instances, j.from, j.to),
				})
			)
			running += 1
			task.spawn(function()
				local r = process.exec("lune", { "run", "tools/bot_tune", "--worker", jobPath, outPath })
				if r.ok and fs.isFile(outPath) then
					results[i] = BotTune.decodeNumbers(serde.decode("json", fs.readFile(outPath)))
					fs.removeFile(outPath)
				else
					table.insert(
						errors,
						`job {i} (set {j.set}, instances {j.from}-{j.to}) exit {r.code}: {r.stderr}`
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
			fail(`worker failure (not a candidate's invariant):\n{table.concat(errors, "\n")}`)
		end
		return BotTune.merge(#sets, jobs, results)
	end
end

-- One line for a full-match check (part 4b) or a held-out match comparison.
local function checkLine(c: BotTune.CheckRecord): string
	local a, d = c.candidate, c.defaults
	return string.format(
		"point share %+.4f [%+.4f, %+.4f] over %d matches; side-out %.1f vs %.1f %%, kill %.1f vs %.1f %%, dig %.1f vs %.1f %%; rejects %d vs %d, reachable misses %d vs %d%s",
		c.gain.mean,
		c.gain.lo,
		c.gain.hi,
		c.gain.n,
		a.sideOut,
		d.sideOut,
		a.kill,
		d.kill,
		a.dig,
		d.dig,
		c.rejects[1],
		c.rejects[2],
		c.misses[1],
		c.misses[2],
		if c.disqualify then `  BANNED: {c.disqualify}` else ""
	)
end

-- Part 5: one line per league opponent of a check (or a held-out league comparison).
local function leagueLines(
	records: { BotTune.LeagueRecord },
	pooled: Paired.Summary?,
	indent: string
): { string }
	local out = {}
	if #records == 0 then
		table.insert(out, `{indent}league: no opponent (empty archive, no passed champion yet)`)
		return out
	end
	for _, r in records do
		table.insert(
			out,
			string.format(
				"%sleague vs %s: win rate %.1f %% (defaults %.1f %%), point share %.1f vs %.1f %%, gain %+.4f [%+.4f, %+.4f] over %d matches",
				indent,
				r.id,
				r.winRate,
				r.baseWinRate,
				r.candidate.pointShare,
				r.defaults.pointShare,
				r.gain.mean,
				r.gain.lo,
				r.gain.hi,
				r.n
			)
		)
	end
	if pooled then
		table.insert(
			out,
			string.format(
				"%sleague pooled: gain %+.4f [%+.4f, %+.4f] over %d matches",
				indent,
				pooled.mean,
				pooled.lo,
				pooled.hi,
				pooled.n
			)
		)
	end
	return out
end

-- R-102: a validation fitness, or "-" when there is no champion yet.
local function valText(v: number?): string
	if v == nil or v <= -BotTune.DISQUALIFIED then
		return "-"
	end
	return string.format("%+.4f", v)
end

local function signed(v: number?): string
	return if v == nil then "   -   " else string.format("%+.4f", v)
end

-- The state, and the champion file (R-102: its validation and training fitness; after a report, the held-out verdict).
local function save(dir: string, st: BotTune.State, verdict: BotTune.HeldOut?)
	writeJson(`{dir}/state.json.tmp`, BotTune.toData(st))
	fs.move(`{dir}/state.json.tmp`, `{dir}/state.json`, true)
	local champ = st.champion
	if champ then
		writeJson(`{dir}/champion.json`, {
			params = BotTune.encodeNumbers(champ.set),
			fitness = string.format("%.17g", champ.fitness),
			fitnessIs = "validation gain (R-102)",
			trainFitness = if champ.trainFitness then string.format("%.17g", champ.trainFitness) else nil,
			generation = champ.generation,
			heldOutGain = if verdict then string.format("%.17g", verdict.overall) else nil,
			heldOutCI = if verdict
				then { string.format("%.17g", verdict.lo), string.format("%.17g", verdict.hi) }
				else nil,
			heldOutCIExcludes0 = if verdict
				then (if verdict.excludes0 then "yes" else "no")
				else "not run yet (bot_tune --report)",
			guardVacuous = if champ.guardVacuous
				then "yes (preconditions failed in every guard scene, A-089)"
				else "no",
			adoption = BotTune.adoption(champ, verdict),
		})
	end
end

-- Report -------------------------------------------------------------------------------------------------------------
local function writeReport(dir: string, st: BotTune.State)
	local run = st.run
	local lines = {
		`bot_tune report  run {run.name}  seed {run.seed}  generations {st.es.generation}  lambda {st.es.lambda}`,
		`params {table.concat(run.params, ", ")}`,
		`drills {BotParams.encode(run.drills)}  perDrill {run.perDrill}  validate {run.validate} every {run.validateEvery}  heldOut {run.heldOut}  fps {table.concat(
			run.fps,
			"/"
		)}  phases {run.phases}  latency {if run.latency then "on" else "off"}`,
		"",
		"gen  best gain  mean gain  defaults  out  sigma   validated  champion validation",
	}
	for _, h in st.history do
		table.insert(
			lines,
			string.format(
				"%3d  %+9.4f  %+9.4f  %8.4f  %3d  %.4f  %9d  %s",
				h.generation,
				h.best,
				h.mean,
				h.defaults,
				h.disqualified,
				h.sigma,
				h.validated or 0,
				valText(h.championValidation)
			)
		)
	end
	local full = run.fullMatch
	if full then
		table.insert(lines, "")
		table.insert(
			lines,
			`full-match checks (every {full.every} generations, {full.matches} matches of {full.rallies} rallies, champion's team A / B alternating; candidate's team vs the same team at the defaults):`
		)
		if #st.checks == 0 then
			table.insert(lines, "  none yet")
		end
		for _, c in st.checks do
			table.insert(
				lines,
				`  after gen {c.generation} (champion of gen {c.champion.generation}): {checkLine(c)}`
			)
			if c.league then
				for _, l in leagueLines(c.league, c.leagueGain, "    ") do
					table.insert(lines, l)
				end
			end
		end
		local league = run.league
		if league then
			local ids = {}
			for _, e in st.league do
				table.insert(ids, e.id)
			end
			table.insert(
				lines,
				`  league: current champion + {league.sample} sampled of {#st.league} archived ({if #ids
						> 0
					then table.concat(ids, ", ")
					else "none"}), {league.matches} matches each`
			)
		end
	end
	local champ = st.champion
	local verdict: BotTune.HeldOut? = nil
	table.insert(lines, "")
	if not champ then
		table.insert(lines, "no qualified candidate yet")
	else
		local parts = {}
		local lastCheck = st.checks[#st.checks]
		local checked = lastCheck ~= nil
			and lastCheck.disqualify == nil
			and BotParams.encode(lastCheck.champion.set) == BotParams.encode(champ.set)
		for _, p in run.params do
			local def = (BotParams.param(p) :: BotParams.Param).default
			table.insert(parts, string.format("%s %.4g (default %.4g)", p, champ.set[p], def))
		end
		table.insert(
			lines,
			string.format(
				"champion (gen %d, validation gain %+.4f, training gain %s%s): %s",
				champ.generation,
				champ.fitness,
				if champ.trainFitness
					then string.format("%+.4f", champ.trainFitness)
					else "- (the CMA-ES mean)",
				if full == nil
					then ""
					elseif checked then ", passed its full-match check"
					else ", NOT full-match checked yet",
				table.concat(parts, "; ")
			)
		)
		if #st.pool > 0 then
			table.insert(
				lines,
				`  ({#st.pool} pool sets not validated yet; the next validation is every {run.validateEvery} generations)`
			)
		end
		local inst = BotTune.heldOutInstances(run)
		local t0 = nowMs()
		local evals = evalMany(dir)({ champ.set, {} }, inst)
		local base = evals[2]
		if base.invariant then
			table.insert(lines, `the defaults failed on the held-out seeds: {base.invariant}`)
		else
			local h = BotTune.heldOut(run, evals[1], base, inst)
			table.insert(
				lines,
				string.format(
					"held-out (seed %d, %d instances, %.1f s): champion %.4f vs defaults %.4f, weighted gain %+.4f%s",
					run.seed + BotTune.HELD_OUT_SALT,
					#inst,
					(nowMs() - t0) / 1000,
					h.champion,
					h.defaults,
					h.overall,
					if h.disqualify then `  DISQUALIFIED: {h.disqualify}` else ""
				)
			)
			table.insert(
				lines,
				"  drill        training  validation  held-out (n, 95 % CI)   (* = unguarded: no realism guard, A-087)"
			)
			table.insert(
				lines,
				string.format(
					"  (A-225: the attack drills' situation is the first ball from |Z| >= %g, the swap's outside; "
						.. "before it, the pin-only gate voided every guarded drill on the c266769b Config)",
					Drills.SIDE_Z
				)
			)
			for _, name in BotTune.drillNames(run) do
				local s = h.perDrill[name]
				local mark = if table.find(run.unguarded or {}, name) then "*" else " "
				local tg = champ.trainGains and champ.trainGains[name]
				local vg = champ.gains and champ.gains[name]
				if s then
					table.insert(
						lines,
						string.format(
							"  %-11s%s %s   %s     %+.4f (n %d, [%+.4f, %+.4f])",
							name,
							mark,
							signed(tg),
							signed(vg),
							s.mean,
							s.n,
							s.lo,
							s.hi
						)
					)
				else
					table.insert(
						lines,
						string.format(
							"  %-11s%s %s   %s     no held-out instance valid for both",
							name,
							mark,
							signed(tg),
							signed(vg)
						)
					)
				end
			end
			table.insert(
				lines,
				string.format(
					"  held-out gain CI excludes 0: %s (weighted %+.4f, 95 %% CI [%+.4f, %+.4f])%s",
					if h.excludes0 then "yes" else "no",
					h.overall,
					h.lo,
					h.hi,
					if h.excludes0 then "" else "  -> not a candidate for adoption"
				)
			)
			if champ.guardVacuous then
				table.insert(
					lines,
					"  the visible-state guard was vacuous for the champion in every scene (A-089) -> "
						.. BotTune.ADOPTION_VACUOUS
				)
			end
			verdict = h
			table.insert(
				lines,
				string.format(
					"  rejects %d vs %d, reachable misses %d vs %d",
					evals[1].rejects,
					base.rejects,
					evals[1].misses,
					base.misses
				)
			)
		end
		if full and full.heldOut > 0 then
			local minst = BotTune.matchInstances(run, 1, true)
			local t1 = nowMs()
			local mev = evalMany(dir)({ champ.set, {} }, minst)
			if mev[2].invariant then
				table.insert(lines, `the defaults failed a held-out full match: {mev[2].invariant}`)
			else
				local c = BotTune.matchCompare(run, st.es.generation, champ, mev[1], mev[2], minst)
				table.insert(
					lines,
					string.format(
						"held-out full matches (seed %d, %d x %d rallies, %.1f s): %s",
						run.seed + BotTune.MATCH_SALT + BotTune.HELD_OUT_SALT,
						#minst,
						full.rallies,
						(nowMs() - t1) / 1000,
						checkLine(c)
					)
				)
			end
		end
		-- part 5: the champion vs each archived champion of the snapshot, on held-out league matches (report only)
		if full and run.league and full.heldOut > 0 then
			local opponents: { BotTune.LeagueEntry } = {}
			for _, e in st.league do
				if BotParams.encode(e.set) ~= BotParams.encode(champ.set) then
					table.insert(opponents, e)
				end
			end
			if #opponents == 0 then
				table.insert(lines, "held-out league: no archived champion to play")
			else
				local linst = BotTune.leagueInstances(run, 1, opponents, true)
				local t2 = nowMs()
				local lev = evalMany(dir)({ champ.set, {} }, linst)
				if lev[2].invariant then
					table.insert(lines, `the defaults failed a held-out league match: {lev[2].invariant}`)
				else
					local records, pooled = BotTune.leagueCompare(lev[1], lev[2], linst)
					table.insert(
						lines,
						string.format(
							"held-out league (seed %d, %d archived x %d matches, %.1f s)%s:",
							run.seed + BotTune.LEAGUE_SALT + BotTune.HELD_OUT_SALT,
							#opponents,
							full.heldOut,
							(nowMs() - t2) / 1000,
							if lev[1].invariant then `  champion INVARIANT: {lev[1].invariant}` else ""
						)
					)
					for _, l in leagueLines(records, pooled, "  ") do
						table.insert(lines, l)
					end
				end
			end
		end
	end
	table.insert(lines, "")
	table.insert(lines, `run hash {BotTune.hash(st)}`)
	table.insert(lines, BotTune.guardLine(st))
	table.insert(lines, "Config is unchanged: adoption is an Architect / human decision.")
	local text = table.concat(lines, "\n") .. "\n"
	fs.writeFile(`{dir}/report.txt`, text)
	save(dir, st, verdict)
	print(text)
end

-- Main ---------------------------------------------------------------------------------------------------------------
local function dirOf(name: string): string
	return `.cache/tune/{name}`
end

if reportName then
	local dir = dirOf(reportName)
	if not fs.isFile(`{dir}/state.json`) then
		fail(`no saved run at {dir}`)
	end
	writeReport(dir, BotTune.fromData(readJson(`{dir}/state.json`)))
	return
end

if not runPath then
	fail(
		"usage: lune run tools/bot_tune <run.json> [--workers N] [--resume] [--generations G] | --report <name>"
	)
end
local run, why = BotTune.validate(readJson(runPath :: string))
if not run then
	fail(`{runPath}: {why}`)
end
local runFile = run :: BotTune.RunFile
-- A-087: the drills' realism guard (a fresh "pass" for every guarded drill; tip / *Cell / too-rare listed in "unguarded")
do
	local cache = if fs.isFile(DrillRealism.CACHE) then readJson(DrillRealism.CACHE) else nil
	local gateWhy = DrillRealism.gate(
		BotTune.drillNames(runFile),
		runFile.unguarded,
		cache,
		CommitGuard.currentFingerprint(GuardDeps)
	)
	if gateWhy then
		fail(`{runPath}: {gateWhy}`)
	end
end
local dir = dirOf(runFile.name)
local st: BotTune.State
if fs.isFile(`{dir}/state.json`) then
	if not resume then
		fail(`{dir} already has a run; pass --resume to continue it, or rename the run`)
	end
	st = BotTune.fromData(readJson(`{dir}/state.json`))
	if
		serde.encode("json", BotTune.encodeNumbers(st.run))
		~= serde.encode("json", BotTune.encodeNumbers(runFile))
	then
		fail(`{runPath} differs from the run saved in {dir}; a resumed run must use the same run file`)
	end
	print(`bot_tune: resuming {runFile.name} at generation {st.es.generation}`)
else
	-- part 5: the league snapshot (every archived champion; a bad archive file is refused, not skipped)
	local entries: { BotTune.LeagueEntry } = {}
	if runFile.league and fs.isDir(LEAGUE_DIR) then
		local names = fs.readDir(LEAGUE_DIR)
		table.sort(names)
		for _, f in names do
			if string.sub(f, -5) == ".json" then
				local raw = readJson(`{LEAGUE_DIR}/{f}`)
				local t = BotTune.decodeNumbers(raw)
				if type(t) == "table" and type(raw) == "table" then
					t.id = raw.id -- an id of digits stays a string
				end
				local e, entryWhy = BotTune.leagueEntry(t)
				if not e then
					fail(`{LEAGUE_DIR}/{f}: {entryWhy}`)
				end
				local entry = e :: BotTune.LeagueEntry
				if `{entry.id}.json` ~= f then
					fail(`{LEAGUE_DIR}/{f}: its id {entry.id} doesn't match the file name`)
				end
				table.insert(entries, entry)
			end
		end
	end
	fs.writeDir(dir)
	st = BotTune.new(runFile, entries)
	if runFile.league then
		print(`bot_tune: league snapshot {#st.league} archived champions from {LEAGUE_DIR}`)
	end
end
local target = if moreGens then st.es.generation + moreGens else runFile.generations
print(
	`bot_tune: {runFile.name}  {#runFile.params} params  lambda {st.es.lambda}  {#BotTune.trainInstances(
		runFile,
		1
	)} drills / candidate / generation  {workers} workers -> {dir}`
)
-- Q-052: the visible-state (anti-oracle) guard on every candidate and validation member, timed (pure BotBrain, no sim).
-- Q-054: checkInvariance, so a candidate whose params only break the row's precondition (the defence doesn't block this
-- set) is counted vacuous, not disqualified. A-089: two scenes (VisibleStateGuard.SCENES); vacuous = a precondition
-- failed in both, and a vacuous champion is "not a candidate (guard vacuous)".
local guardOf = BotTune.visibleGuard(VisibleStateGuard.checkInvariance)
local guardMs = 0
local function guard(set: BotParams.Set): (string?, boolean?)
	local t = os.clock()
	local guardWhy, vacuous = guardOf(set)
	guardMs += (os.clock() - t) * 1000
	return guardWhy, vacuous
end
while st.es.generation < target do
	local t0 = nowMs()
	local nChecks = #st.checks
	guardMs = 0
	local rec = BotTune.step(st, evalMany(dir), guard)
	save(dir, st)
	local line = string.format(
		"gen %3d  best %+.4f  mean %+.4f  defaults %.4f  out %d  sigma %.4f  validated %d  champion validation %s  %.1f s",
		rec.generation,
		rec.best,
		rec.mean,
		rec.defaults,
		rec.disqualified,
		rec.sigma,
		rec.validated or 0,
		valText(rec.championValidation),
		(nowMs() - t0) / 1000
	) .. string.format(
		"  guard %d / %d out (%d vacuous), %.1f ms / call",
		rec.guardFailed or 0,
		rec.guarded or 0,
		rec.guardVacuous or 0,
		if (rec.guarded or 0) > 0 then guardMs / (rec.guarded :: number) else 0
	)
	print(line)
	for _, r in rec.reasons do
		print(`    out {r}`)
	end
	local c = st.checks[nChecks + 1]
	if c then
		line ..= `\n    full-match check: {checkLine(c)}`
		print(`    full-match check: {checkLine(c)}`)
		if c.league then
			for _, l in leagueLines(c.league, c.leagueGain, "    ") do
				line ..= `\n{l}`
				print(l)
			end
		end
	end
	fs.writeFile(
		`{dir}/history.txt`,
		(if fs.isFile(`{dir}/history.txt`) then fs.readFile(`{dir}/history.txt`) else "") .. line .. "\n"
	)
end
writeReport(dir, st)
-- part 5: archive the champion into the league when it passed its last full-match check
do
	local champ = st.champion
	local last = st.checks[#st.checks]
	if
		runFile.fullMatch
		and champ
		and last
		and last.disqualify == nil
		and BotParams.encode(last.champion.set) == BotParams.encode(champ.set)
	then
		fs.writeDir(LEAGUE_DIR)
		writeJson(`{LEAGUE_DIR}/{runFile.name}.json`, {
			id = runFile.name,
			params = BotTune.encodeNumbers(champ.set),
			generation = champ.generation,
			fitness = string.format("%.17g", champ.fitness),
			runHash = BotTune.hash(st),
		})
		print(`bot_tune: archived the champion as {LEAGUE_DIR}/{runFile.name}.json`)
	elseif runFile.fullMatch then
		print("bot_tune: champion not archived (it hasn't passed a full-match check)")
	end
end
