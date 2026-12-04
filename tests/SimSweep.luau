--!strict
-- T-095 (tool helper, not shipped): the pure parts of tools/sim_sweep — argument parsing, the seed split over workers,
-- the match_record argv per worker, the merge order / missing seeds, the remote (cloud VM) command lines and the
-- merged report. tools/sim_sweep does the process / file / gcloud work around these; tests/SimSweep.spec covers them.

local MatchLog = require("../src/shared/MatchLog")
local MatchMetrics = require("./MatchMetrics")
local MatchRecord = require("./MatchRecord")
local SimVm = require("./SimVm")
local SeqTest = require("./SeqTest")
local TuneList = require("../src/shared/TuneList")

local SimSweep = {}

-- T-123 part 3 (0a): common random numbers (match_record crn=) for every sweep unless --crn 0. Two arms on the same seed
-- then share the serve / choice draws, which makes their per-seed results correlate and the paired CI narrower.
SimSweep.DEFAULT_CRN = false
SimSweep.DEFAULT_WORKERS = 10 -- human 1:48 PM PST Nov 26: 14 logical processors, chose 10
SimSweep.REMOTE_DIR = SimVm.REMOTE_DIR

export type Options = {
	workers: number?, -- nil = the default (local: min(10, cores - 1); remote: every vCPU)
	matches: number,
	seed0: number,
	length: string, -- "set", "match" (T-131) or a rally count
	fps: number,
	difficulty: number?,
	team: number,
	latency: number?,
	params: string?, -- a JSON file of Tune overrides (match_record params=<file>)
	extra: { string }, -- more match_record key=value args (--arg phase=0.0167, --arg stillpoint=0, ...)
	out: string?, -- nil = .cache/sweeps/<sha>/<tag>
	host: string?, -- "--host" alone = the .simhost SIM_HOST; nil = run on this machine
	resume: boolean, -- only run the seeds that have no log in `out` yet
	noStop: boolean, -- remote: leave a VM this run started running afterwards
	allCores: boolean, -- the VM side of --host: every core is a worker (the VM does nothing else)
	-- T-112:
	shard: { k: number, n: number }?, -- --shard k/N: run only the k-th of N deterministic parts of the seed list
	mergeOnly: boolean, -- --merge-only: run nothing; build the report from the logs already in --out
	gha: string?, -- --gha[=<label>]: run the sweep on GitHub's runners ("" = the default label)
	shards: number, -- --shards N for --gha (1..MAX_SHARDS)
	lane: string?, -- --lane a|b|c for --gha's scratch branch (nil = from the clone folder's name)
	-- A-088 item 1 (tests/PhaseSweep):
	phases: number?, -- --phases N: every seed at the N grid phases k / (N fps), reported as the phase mean
	against: string?, -- --against <dir>: another --phases sweep's --out (same seeds / phases): paired diff + 95 % CI
	same: string?, -- T-123 part 3 (0b): --same <dir>: every seed x phase log must equal that --phases sweep's (smoke check)
	crn: boolean, -- T-123 part 3 (0a): --crn 0|1 (default SimSweep.DEFAULT_CRN); always passed on as an explicit crn=0|1 in `extra`
	noCache: boolean, -- T-123 part 3 (0c): --no-cache: a --phases sweep neither reuses nor registers a cached baseline (tests/SimCache)
	metricsOnly: boolean, -- T-123 part 3 (0d): --metrics-only: match_record metrics=1 (digest files, no logs; tests/MatchMetrics)
	-- T-123 part 3 (the stopping rule, tests/SeqTest):
	earlyStop: string?, -- --early-stop <metric>:<margin>[,...] | default: the declared metrics (checked by SeqTest.parseSpec)
	lookSize: number, -- --look-size N: sets per look of --early-stop / --same (default SeqTest.LOOK_SIZE = 10)
	confirm: boolean, -- T-160 item 6 (N3): --confirm: the disjoint confirmation seed range (seed0 CONFIRM_SEED0) as a phase standard
	skipReport: boolean?, -- internal (sim_sweep's looks): run the matches, write no report (a merge-only pass does it)
}

export type Slice = { worker: number, seed0: number, count: number }

local VALUE_FLAGS = {
	["--workers"] = true,
	["--matches"] = true,
	["--seed0"] = true,
	["--length"] = true,
	["--fps"] = true,
	["--difficulty"] = true,
	["--team"] = true,
	["--latency"] = true,
	["--params"] = true,
	["--arg"] = true,
	["--out"] = true,
	["--shard"] = true,
	["--shards"] = true,
	["--lane"] = true,
	["--phases"] = true,
	["--against"] = true,
	["--crn"] = true,
	["--same"] = true,
	["--early-stop"] = true,
	["--look-size"] = true,
}

-- T-123 part 3 (0b): a "nothing changed" smoke check is 8 seeds x 4 phases unless --matches / --phases say otherwise.
SimSweep.SMOKE_MATCHES = 8
SimSweep.SMOKE_PHASES = 4
-- T-123 part 3: an --early-stop comparison runs at most the 60 x set standard (6 looks of 10) unless --matches says otherwise.
SimSweep.EARLY_STOP_MATCHES = 60
-- T-160 item 6 (N3, handbook 05): tuning runs on seeds 8500..8559; a flip is confirmed on a disjoint range nobody tunes on.
-- `--confirm` = `--seed0 10001`, and a phase standard by default (--phases 4, --matches 60 unless given). Run both arms
-- with it (the --against folder must hold the same seeds).
SimSweep.CONFIRM_SEED0 = 10001
SimSweep.CONFIRM_PHASES = 4

SimSweep.MAX_SHARDS = 20 -- GitHub runs up to 20 jobs of one workflow at once on a free account
SimSweep.DEFAULT_SHARDS = 20

local function positiveInt(v: string?): number?
	local n = tonumber(v or "")
	if n and n >= 1 and n == math.floor(n) then
		return n
	end
	return nil
end

-- Returns (options, nil) or (nil, error message).
function SimSweep.parseArgs(args: { string }): (Options?, string?)
	local o: Options = {
		matches = 100,
		seed0 = 1,
		length = "set",
		fps = 60,
		team = 6,
		extra = {},
		resume = false,
		noStop = false,
		allCores = false,
		mergeOnly = false,
		shards = SimSweep.DEFAULT_SHARDS,
		crn = SimSweep.DEFAULT_CRN,
		noCache = false,
		metricsOnly = false,
		lookSize = SeqTest.LOOK_SIZE,
		confirm = false,
	}
	local crnFlag: boolean? = nil
	local matchesGiven = false
	local seedGiven = false
	local i = 1
	while i <= #args do
		local a = args[i]
		local key, inline = string.match(a, "^(%-%-[%w%-]+)=(.*)$")
		local flag = key or a
		local value: string? = inline
		if VALUE_FLAGS[flag] and value == nil then
			i += 1
			value = args[i]
			if value == nil then
				return nil, `{flag} needs a value`
			end
		end
		if flag == "--workers" then
			o.workers = positiveInt(value)
			if o.workers == nil then
				return nil, "--workers must be a whole number >= 1"
			end
		elseif flag == "--matches" then
			local n = positiveInt(value)
			if n == nil then
				return nil, "--matches must be a whole number >= 1"
			end
			o.matches = n
			matchesGiven = true
		elseif flag == "--seed0" then
			local n = tonumber(value or "")
			if n == nil or n ~= math.floor(n) then
				return nil, "--seed0 must be a whole number"
			end
			o.seed0 = n
			seedGiven = true
		elseif flag == "--length" then
			if value ~= "set" and value ~= "match" and positiveInt(value) == nil then
				return nil, "--length must be 'set', 'match' or a rally count"
			end
			o.length = value :: string
		elseif flag == "--fps" then
			local n = positiveInt(value)
			if n == nil then
				return nil, "--fps must be a whole number >= 1"
			end
			o.fps = n
		elseif flag == "--difficulty" then
			local n = tonumber(value or "")
			if n == nil or n < 0 or n > 1 then
				return nil, "--difficulty must be in 0..1"
			end
			o.difficulty = n
		elseif flag == "--team" then
			local n = positiveInt(value)
			if n == nil or n > 6 then
				return nil, "--team must be 1..6"
			end
			o.team = n
		elseif flag == "--latency" then
			local n = tonumber(value or "")
			if n == nil or n < 0 then
				return nil, "--latency must be a number >= 0 (seconds)"
			end
			o.latency = n
		elseif flag == "--params" then
			o.params = value
		elseif flag == "--arg" then
			if not string.match(value or "", "^%a+=[%w._/-]+$") then -- A-085: a file path too (teamparams=)
				return nil, "--arg must look like name=value (a match_record option)"
			end
			table.insert(o.extra, value :: string)
		elseif flag == "--out" then
			o.out = value
		elseif flag == "--host" then
			-- "--host" alone takes SIM_HOST from .simhost; "--host=<name>" names the VM.
			o.host = if value ~= nil and value ~= "" then value else ""
		elseif flag == "--resume" then
			o.resume = true
		elseif flag == "--confirm" then
			o.confirm = true
		elseif flag == "--no-cache" then
			o.noCache = true
		elseif flag == "--metrics-only" then
			o.metricsOnly = true
		elseif flag == "--no-stop" then
			o.noStop = true
		elseif flag == "--all-cores" then
			o.allCores = true
		elseif flag == "--shard" then
			local k, n = string.match(value or "", "^(%d+)/(%d+)$")
			local kn, nn = tonumber(k or ""), tonumber(n or "")
			if kn == nil or nn == nil or nn < 1 or kn < 1 or kn > nn then
				return nil, "--shard must look like k/N with 1 <= k <= N"
			end
			o.shard = { k = kn, n = nn }
		elseif flag == "--merge-only" then
			o.mergeOnly = true
		elseif flag == "--gha" then
			o.gha = value or ""
			if o.gha ~= "" and not string.match(o.gha :: string, "^[%w%._%-]+$") then
				return nil, "--gha=<label>: letters, digits, '.', '_' and '-' only"
			end
		elseif flag == "--shards" then
			local n = positiveInt(value)
			if n == nil or n > SimSweep.MAX_SHARDS then
				return nil, `--shards must be 1..{SimSweep.MAX_SHARDS}`
			end
			o.shards = n
		elseif flag == "--phases" then
			local n = positiveInt(value)
			if n == nil or n > 8 then
				return nil, "--phases must be 1..8"
			end
			o.phases = n
		elseif flag == "--against" then
			o.against = value
		elseif flag == "--same" then
			o.same = value
		elseif flag == "--early-stop" then
			o.earlyStop = value
		elseif flag == "--look-size" then
			local n = positiveInt(value)
			if n == nil then
				return nil, "--look-size must be a whole number >= 1"
			end
			o.lookSize = n
		elseif flag == "--crn" then
			if value ~= "0" and value ~= "1" then
				return nil, "--crn must be 0 or 1"
			end
			crnFlag = value == "1"
		elseif flag == "--lane" then
			if not string.match(value or "", "^[abc]$") then
				return nil, "--lane must be a, b or c"
			end
			o.lane = value
		else
			return nil, `unknown option {a}`
		end
		i += 1
	end
	-- CRN travels as an explicit match_record crn=0|1 in `extra`, so a remote / GitHub / phase sub-sweep (which re-parses
	-- `extra` as --arg) gets this run's setting, not its own default. --arg crn= and --crn must agree.
	local crnArg: boolean? = nil
	for idx = #o.extra, 1, -1 do
		local v = string.match(o.extra[idx], "^crn=(.*)$")
		if v then
			if v ~= "0" and v ~= "1" then
				return nil, "--arg crn= must be 0 or 1"
			end
			if crnArg ~= nil and crnArg ~= (v == "1") then
				return nil, "two different --arg crn= values"
			end
			crnArg = v == "1"
			table.remove(o.extra, idx)
		end
	end
	if crnArg ~= nil and crnFlag ~= nil and crnArg ~= crnFlag then
		return nil, "--crn and --arg crn= disagree"
	end
	if crnFlag ~= nil then
		o.crn = crnFlag
	elseif crnArg ~= nil then
		o.crn = crnArg
	end
	table.insert(o.extra, if o.crn then "crn=1" else "crn=0")
	if o.gha ~= nil and (o.host ~= nil or o.shard ~= nil or o.mergeOnly or o.resume or o.out ~= nil) then
		return nil,
			"--gha runs the whole sweep on GitHub: no --host / --shard / --merge-only / --resume / --out"
	end
	if o.host ~= nil and (o.shard ~= nil or o.mergeOnly) then
		return nil, "--shard / --merge-only are local (GitHub job) modes: not with --host"
	end
	if o.confirm then
		if seedGiven then
			return nil,
				`--confirm runs the confirmation seed range itself (--seed0 {SimSweep.CONFIRM_SEED0}): drop --seed0`
		end
		if o.same ~= nil then
			return nil, "--confirm is a confirmation of an effect: not with --same (a smoke check)"
		end
		o.seed0 = SimSweep.CONFIRM_SEED0
		if o.phases == nil then
			o.phases = SimSweep.CONFIRM_PHASES
		end
		if not matchesGiven then
			o.matches = SimSweep.EARLY_STOP_MATCHES
		end
	end
	if o.same ~= nil then
		if o.against ~= nil then
			return nil, "--same checks bit-identity, --against compares metrics: pick one"
		end
		if o.phases == nil then
			o.phases = SimSweep.SMOKE_PHASES
		end
		if not matchesGiven then
			o.matches = SimSweep.SMOKE_MATCHES
		end
	end
	if o.phases ~= nil then
		if o.host ~= nil or o.gha ~= nil or o.shard ~= nil or o.mergeOnly then
			return nil, "--phases runs locally: no --host / --gha / --shard / --merge-only"
		end
		for _, e in o.extra do
			if string.match(e, "^phase=") then
				return nil, "--phases sets phase= itself: drop --arg phase="
			end
		end
	end
	if o.against ~= nil and o.phases == nil then
		return nil, "--against compares two --phases sweeps: add --phases"
	end
	if o.earlyStop ~= nil then
		if o.against == nil or o.phases == nil then
			return nil, "--early-stop is a phase-standard comparison: add --phases N --against <dir>"
		end
		local _, why = SeqTest.parseSpec(o.earlyStop :: string)
		if why then
			return nil, why
		end
		if not matchesGiven then
			o.matches = SimSweep.EARLY_STOP_MATCHES
		end
		local _, kwhy = SeqTest.looksOf(o.matches, o.lookSize)
		if kwhy then
			return nil, kwhy
		end
	end
	if o.metricsOnly then
		if o.same ~= nil then
			return nil, "--same compares every event of the logs: not with --metrics-only (it keeps no logs)"
		end
		if o.host ~= nil or o.gha ~= nil or o.shard ~= nil or o.mergeOnly then
			return nil, "--metrics-only runs locally: no --host / --gha / --shard / --merge-only"
		end
		for _, e in o.extra do
			if string.match(e, "^metrics=") then
				return nil, "--metrics-only passes metrics=1 itself: drop --arg metrics="
			end
		end
	end
	for _, e in o.extra do
		if string.match(e, "^metrics=") then
			return nil, "use --metrics-only, not --arg metrics="
		end
	end
	if o.mergeOnly and (o.out == nil or o.shard ~= nil) then
		return nil, "--merge-only needs --out (the folder with every shard's logs) and no --shard"
	end
	return o, nil
end

-- T-123 part 3 (0a): the default --out tag's CRN suffix ("" with CRN off, so an old CRN-off folder keeps its name).
function SimSweep.crnTag(o: Options): string
	return if o.crn then "-crn" else ""
end

-- T-112: the seeds of shard k of n: contiguous slices of the seed list (SimSweep.slices), so the n shards cover every
-- seed exactly once and the split depends only on (seed0, matches, n). A shard past the seed count is empty.
function SimSweep.shardSeeds(seed0: number, matches: number, k: number, n: number): { number }
	assert(n >= 1 and k >= 1 and k <= n, "SimSweep.shardSeeds: need 1 <= k <= n")
	local seeds: { number } = {}
	for _, s in SimSweep.slices(seed0, matches, n) do
		if s.worker == k then
			for j = 0, s.count - 1 do
				table.insert(seeds, s.seed0 + j)
			end
		end
	end
	return seeds
end

-- The seeds this run covers: its shard's, or the whole range.
function SimSweep.seedList(o: Options): { number }
	if o.shard then
		return SimSweep.shardSeeds(o.seed0, o.matches, o.shard.k, o.shard.n)
	end
	local t = {}
	for s = o.seed0, o.seed0 + o.matches - 1 do
		table.insert(t, s)
	end
	return t
end

-- A worker's log folder name: w<k>, or s<shard>w<k> when sharded, so every shard's folders can be unpacked into one
-- merge folder without clashing.
function SimSweep.workerDir(o: Options, w: number): string
	return if o.shard then `s{o.shard.k}w{w}` else `w{w}`
end

-- T-112: an arm's Tune overrides (the `overrides` JSON of the GitHub sweep, or a --params file), checked like
-- T-108's BotParams but over every TuneList path: an unknown path, a non-finite / non-number value, a value outside
-- its TuneList range, or a TuneList pair left out of order is refused. (true, nil) or (false, reason).
local entryOf: { [string]: TuneList.Entry } = {}
for _, e in TuneList.Entries do
	entryOf[e.path] = e
end
function SimSweep.validateOverrides(t: unknown): (boolean, string?)
	if type(t) ~= "table" then
		return false, "overrides must be a JSON object of Tune path -> number"
	end
	for path, v in t :: { [any]: any } do
		local e = if type(path) == "string" then entryOf[path] else nil
		if not e then
			return false, `{tostring(path)} is not a TuneList path`
		end
		if type(v) ~= "number" or v ~= v or v == math.huge or v == -math.huge then
			return false, `{path} = {tostring(v)} is not a finite number`
		end
		if v < e.min or v > e.max then
			return false, `{path} = {v} is outside [{e.min}, {e.max}]`
		end
	end
	local full = t :: { [string]: number }
	for _, pair in TuneList.Pairs do
		local lo = full[pair.low] or TuneList.defaultOf(pair.low)
		local hi = full[pair.high] or TuneList.defaultOf(pair.high)
		if (full[pair.low] or full[pair.high]) and lo and hi and lo > hi then
			return false, `{pair.low} = {lo} > {pair.high} = {hi}`
		end
	end
	return true, nil
end

-- Local workers: the default is min(10, cores - 1) and an explicit --workers is still capped at cores - 1 (the PC must
-- stay responsive). Remote: the VM does nothing else, so every vCPU. Never more workers than matches.
function SimSweep.workerCount(requested: number?, cores: number, matches: number, remote: boolean): number
	local cap = if remote then cores else cores - 1
	local n = requested or (if remote then cores else SimSweep.DEFAULT_WORKERS)
	return math.max(1, math.min(n, cap, matches))
end

-- Contiguous seed slices, sizes differing by at most one, in worker order.
function SimSweep.slices(seed0: number, matches: number, workers: number): { Slice }
	local out: { Slice } = {}
	local base = matches // workers
	local rest = matches % workers
	local seed = seed0
	for w = 1, workers do
		local count = base + (if w <= rest then 1 else 0)
		if count > 0 then
			table.insert(out, { worker = w, seed0 = seed, count = count })
			seed += count
		end
	end
	return out
end

-- With --resume: the seeds still to run, as contiguous runs (each becomes match_record calls with its own seed0).
function SimSweep.missingRuns(
	seeds: { number },
	have: { [number]: boolean }
): { { seed0: number, count: number } }
	local runs: { { seed0: number, count: number } } = {}
	local sorted = table.clone(seeds)
	table.sort(sorted)
	for _, s in sorted do
		if not have[s] then
			local last = runs[#runs]
			if last and last.seed0 + last.count == s then
				last.count += 1
			else
				table.insert(runs, { seed0 = s, count = 1 })
			end
		end
	end
	return runs
end

-- Split runs of seeds over workers: one list of runs per worker, balanced by seed count (used for --resume, where the
-- missing seeds may not be contiguous).
function SimSweep.splitRuns(
	runs: { { seed0: number, count: number } },
	workers: number
): { { { seed0: number, count: number } } }
	local seeds: { number } = {}
	for _, r in runs do
		for k = 0, r.count - 1 do
			table.insert(seeds, r.seed0 + k)
		end
	end
	local per: { { { seed0: number, count: number } } } = {}
	for _, s in SimSweep.slices(1, #seeds, math.max(1, math.min(workers, #seeds))) do
		local mine: { number } = {}
		for k = 0, s.count - 1 do
			table.insert(mine, seeds[s.seed0 + k])
		end
		table.insert(per, SimSweep.missingRuns(mine, {}))
	end
	return per
end

-- The match_record argv for one run of seeds (written into `dir`).
function SimSweep.recordArgs(
	o: Options,
	dir: string,
	seed0: number,
	count: number,
	params: string?
): { string }
	local a = {
		"run",
		"tools/match_record",
		dir,
		tostring(count),
		tostring(seed0),
		o.length,
		tostring(o.fps),
		if o.difficulty then tostring(o.difficulty) else "1",
		tostring(o.team),
		"0",
	}
	if o.latency then
		table.insert(a, `latency={o.latency}`)
	end
	local p = params or o.params
	if p then
		table.insert(a, `params={p}`)
	end
	for _, e in o.extra do
		table.insert(a, e)
	end
	if o.metricsOnly then
		table.insert(a, "metrics=1")
	end
	return a
end

-- The seed of a match log file name (match-<seed>-<fps>.jsonl), or nil.
function SimSweep.seedOf(name: string, fps: number): number?
	local s = string.match(name, "^match%-(%-?%d+)%-" .. fps .. "%.jsonl$")
	return if s then tonumber(s) else nil
end

-- T-123 part 3 (0d): the seed of a match log or a --metrics-only digest file name, and whether it is a log.
function SimSweep.runOf(name: string, fps: number): (number?, boolean)
	local s = SimSweep.seedOf(name, fps)
	if s then
		return s, true
	end
	return MatchMetrics.seedOf(name, fps), false
end

-- Which of the expected seeds have no log (sorted).
function SimSweep.missingSeeds(seed0: number, matches: number, have: { [number]: boolean }): { number }
	local out: { number } = {}
	for s = seed0, seed0 + matches - 1 do
		if not have[s] then
			table.insert(out, s)
		end
	end
	return out
end

-- "1-4, 7, 9-10" for the report.
function SimSweep.rangeText(seeds: { number }): string
	if #seeds == 0 then
		return "none"
	end
	local parts: { string } = {}
	local runs = SimSweep.missingRuns(seeds, {})
	for _, r in runs do
		table.insert(parts, if r.count == 1 then tostring(r.seed0) else `{r.seed0}-{r.seed0 + r.count - 1}`)
	end
	return table.concat(parts, ", ")
end

-- The stats lines (what the hash covers) of a Summary of every match.
function SimSweep.statsLinesOf(total: MatchRecord.Summary): { string }
	local lines: { string } = {}
	for _, line in MatchRecord.report(total) do
		table.insert(lines, line)
	end
	table.insert(lines, "")
	for _, line in MatchRecord.reachReport(total) do
		table.insert(lines, line)
	end
	table.insert(lines, "")
	for _, line in MatchRecord.missReport(total) do
		table.insert(lines, line)
	end
	return lines
end

-- The merged report from every match's events, in seed order (so the report doesn't depend on the worker count).
-- `logs` = { { seed = n, events = decoded events } }. Returns the stats lines (what the hash covers).
function SimSweep.statsLines(logs: { { seed: number, events: { any } } }): { string }
	local sorted = table.clone(logs)
	table.sort(sorted, function(a, b)
		return a.seed < b.seed
	end)
	local all: { { any } } = {}
	for _, l in sorted do
		table.insert(all, l.events)
	end
	return SimSweep.statsLinesOf(MatchRecord.summarise(all))
end

-- T-123 part 3 (0d): the same lines from per-match digests (--metrics-only files, or digests of logs), merged in seed
-- order: identical to statsLines over those matches' logs (tests/MatchMetrics.spec).
function SimSweep.statsLinesFromDigests(digests: { MatchMetrics.Digest }): { string }
	local parts: { MatchRecord.Summary } = {}
	for _, d in MatchMetrics.bySeed(digests) do
		table.insert(parts, d.summary)
	end
	return SimSweep.statsLinesOf(MatchMetrics.mergeSummaries(parts))
end

-- One match's serve -> pass totals (moved to tests/MatchMetrics in T-123 part 3 (0d)).
export type PassTotals = MatchMetrics.PassTotals
SimSweep.passTotals = MatchMetrics.passTotals

-- The serve / pass lines from per-match totals in seed order.
function SimSweep.serveLinesOf(totals: { PassTotals }): { string }
	local sum, n = { A = 0, B = 0 }, { A = 0, B = 0 }
	local floaters, jumps = 0, 0
	for _, p in totals do
		floaters += p.floaters
		jumps += p.jumps
		for team, v in p.sum do
			sum[team] = (sum[team] or 0) + v
			n[team] = (n[team] or 0) + p.n[team]
		end
	end
	local function mean(team: string?): string
		local s0 = if team then sum[team] else sum.A + sum.B
		local n0 = if team then n[team] else n.A + n.B
		return if n0 > 0 then string.format("%.3f", s0 / n0) else "-"
	end
	return {
		"serve / pass (T-102; not in the hash):",
		string.format("  serves: floaters %d, jump serves %d", floaters, jumps),
		string.format(
			"  pass quality (set contact vs setter target): mean %s over %d passes (A %s, B %s)",
			mean(nil),
			n.A + n.B,
			mean("A"),
			mean("B")
		),
	}
end

-- T-102 part 2: the serve / pass lines (printed after the report, NOT in the hash, so older hashes stay comparable).
-- Replays every match's accepted touches through BotServe's serve -> pass tracker (the same one the bots learn from):
-- pass quality = 1 - the set contact's flat distance from the setter target / Bot.ServePassScale, 0 when the pass
-- doesn't reach a second touch.
function SimSweep.serveLines(logs: { { seed: number, events: { any } } }): { string }
	local sorted = table.clone(logs)
	table.sort(sorted, function(a, b)
		return a.seed < b.seed
	end)
	local totals: { PassTotals } = {}
	for _, l in sorted do
		table.insert(totals, MatchMetrics.passTotals(l.events))
	end
	return SimSweep.serveLinesOf(totals)
end

-- T-123 part 3 (0d): the serve / pass lines from digests.
function SimSweep.serveLinesFromDigests(digests: { MatchMetrics.Digest }): { string }
	local totals: { PassTotals } = {}
	for _, d in MatchMetrics.bySeed(digests) do
		table.insert(totals, d.pass)
	end
	return SimSweep.serveLinesOf(totals)
end

-- The determinism fingerprint of a merged report: same seeds + same commit → the same hash at any worker count, on
-- any host.
function SimSweep.reportHash(statsLines: { string }): string
	return MatchLog.hash(table.concat(statsLines, "\n"))
end

-- T-119: the VM lease / lifecycle half lives in tests/SimVm (check_all --host uses it without the simulation).
SimSweep.parseSimhost = SimVm.parseSimhost
SimSweep.LEASE_DIR = SimVm.LEASE_DIR
SimSweep.RUN_DIR = SimVm.RUN_DIR
SimSweep.MARKER = SimVm.MARKER
SimSweep.CHECK_WAIT_PREFIX = SimVm.CHECK_WAIT_PREFIX
SimSweep.LEASE_GAP_S = SimVm.LEASE_GAP_S
SimSweep.remoteOutOf = SimVm.remoteOutOf
SimSweep.ctlScript = SimVm.ctlScript
SimSweep.parseRelease = SimVm.parseRelease
SimSweep.leaseLive = SimVm.leaseLive
SimSweep.stopDecision = SimVm.stopDecision
SimSweep.vmStatus = SimVm.vmStatus
SimSweep.startVm = SimVm.startVm
SimSweep.withVm = SimVm.withVm
export type Lease = SimVm.Lease
export type ReleaseInfo = SimVm.ReleaseInfo
export type Runner = SimVm.Runner
export type VmCtx = SimVm.VmCtx
local word = SimVm.word

-- The remote sweep as a bash script (uploaded to /tmp and run as the `sim` user, so nothing goes through cmd / ssh
-- quoting). T-105 part 2: it refreshes its lease (PID = this script), queues on a VM-wide flock (two sweeps queue
-- instead of each getting half the cores), adds its own detached `git worktree` at the exact commit under RUN_DIR (the
-- main checkout at REMOTE_DIR is only fetched, never moved), installs the tools, runs this same sweep with every vCPU
-- into `remoteOut`, then packs it into /tmp/<tar> (readable by the ssh user, who copies it back with scp). A failed
-- sweep still packs what it made (the caller resumes the rest). On exit the worktree is removed and the lease's PID is
-- cleared (the lease itself stays until the caller's `release`).
function SimSweep.remoteScript(
	sha: string,
	o: Options,
	remoteOut: string,
	tar: string,
	params: string?,
	runId: string
): string
	assert(string.match(sha, "^%x+$"), "SimSweep.remoteScript: sha must be hex")
	local sweep = {
		"lune run tools/sim_sweep",
		`--matches {o.matches}`,
		`--seed0 {o.seed0}`,
		`--length {word(o.length)}`,
		`--fps {o.fps}`,
		`--team {o.team}`,
		`--out {word(remoteOut)}`,
		"--all-cores",
	}
	if o.workers then
		table.insert(sweep, `--workers {o.workers}`)
	end
	if o.difficulty then
		table.insert(sweep, `--difficulty {o.difficulty}`)
	end
	if o.latency then
		table.insert(sweep, `--latency {o.latency}`)
	end
	if params then
		table.insert(sweep, `--params {word(params)}`)
	end
	for _, e in o.extra do
		table.insert(sweep, `--arg {word(e)}`)
	end
	if o.resume then
		table.insert(sweep, "--resume")
	end
	local main = SimSweep.REMOTE_DIR
	local run = `{SimSweep.RUN_DIR}/{word(runId)}`
	return table.concat({
		"#!/bin/bash",
		"# T-095 / T-105 remote sweep (written by tools/sim_sweep; safe to delete)",
		'export PATH="$HOME/.rokit/bin:$PATH"',
		`LEASE={SimSweep.LEASE_DIR}/{word(runId)}`,
		`RUN={run}`,
		`mkdir -p {SimSweep.LEASE_DIR} {SimSweep.RUN_DIR} || exit 3`,
		'echo "$$" > "$LEASE"',
		"cleanup() {",
		"  cd / || true",
		`  git -C {main} worktree remove --force "$RUN" >/dev/null 2>&1`,
		'  rm -rf "$RUN"',
		`  git -C {main} worktree prune >/dev/null 2>&1`,
		'  if [ -e "$LEASE" ]; then echo 0 > "$LEASE"; fi',
		"}",
		"trap cleanup EXIT",
		`exec 9>{SimSweep.LEASE_DIR}/.sweep.lock`,
		-- T-119: a sweep takes the lock exclusively, and while queued it lets a waiting `check_all --host` (a live
		-- CHECK_WAIT file) go first; checks share the lock with each other (tests/CheckHost.remoteScript).
		"checkWaiting() {",
		`  for w in {SimSweep.CHECK_WAIT_PREFIX}*; do`,
		'    [ -f "$w" ] || continue',
		'    p=$(head -n 1 "$w" 2>/dev/null)',
		'    if [ -n "$p" ] && kill -0 "$p" 2>/dev/null; then return 0; fi',
		'    rm -f "$w"',
		"  done",
		"  return 1",
		"}",
		"if checkWaiting || ! flock -n 9; then",
		'  echo "sim_sweep: waiting for another sweep or a check (VM-wide lock)"',
		"  while checkWaiting || ! flock -n 9; do sleep 2; done",
		"fi",
		`git -C {main} fetch -q origin || exit 4`,
		'rm -rf "$RUN"',
		`git -C {main} worktree prune >/dev/null 2>&1`,
		`git -C {main} worktree add -q --detach "$RUN" {sha} || exit 5`,
		'cd "$RUN" || exit 3',
		"rokit install --no-trust-check >/dev/null || exit 6",
		`mkdir -p {word(remoteOut)}`,
		table.concat(sweep, " "),
		"code=$?",
		`tar czf /tmp/{word(tar)} -C {word(remoteOut)} . && chmod 644 /tmp/{word(tar)}`,
		"exit $code",
		"",
	}, "\n")
end

-- T-112 (--gha): the coder's lane from the clone folder (project-net = a, project-net-b = b, project-net-c = c).
function SimSweep.laneOf(cwd: string): string
	local tail = string.match(string.gsub(cwd, "[/\\]+$", ""), "([^/\\]+)$") or ""
	local l = string.match(string.lower(tail), "%-([abc])$")
	return l or "a"
end

-- The scratch branch sweep/<lane>/<short-sha>-<n>: n = one more than the highest n already on origin for this lane +
-- sha (`lsRemote` = `git ls-remote origin refs/heads/sweep/<lane>/<sha>-*` output), so two sweeps never share one.
function SimSweep.ghaBranch(lane: string, sha: string, lsRemote: string): string
	assert(string.match(lane, "^[abc]$") and string.match(sha, "^%x+$"), "SimSweep.ghaBranch: bad lane / sha")
	local top = 0
	local pattern = "refs/heads/sweep/" .. lane .. "/" .. sha .. "%-(%d+)%f[%s%z]"
	for n in string.gmatch(lsRemote, pattern) do
		top = math.max(top, tonumber(n) :: number)
	end
	return `sweep/{lane}/{sha}-{top + 1}`
end

-- The default label of a --gha run: the branch's tail with the lane (c-<sha>-<n>).
function SimSweep.ghaLabel(branch: string): string
	local lane, rest = string.match(branch, "^sweep/([abc])/(.+)$")
	assert(lane and rest, "SimSweep.ghaLabel: not a sweep branch")
	return `{lane}-{rest}`
end

-- The workflow's inputs (.github/workflows/sim-sweep.yml) as `gh workflow run` -f pairs. `overridesJson` = the arm's
-- Tune overrides as compact JSON ("{}" = none). --latency travels as the match_record option latency=<s> in `args`
-- (the report hash covers only the stats lines, so the result is the same as a local --latency run).
function SimSweep.ghaInputs(o: Options, label: string, overridesJson: string): { { string } }
	local args: { string } = {}
	if o.latency then
		table.insert(args, `latency={o.latency}`)
	end
	for _, e in o.extra do
		table.insert(args, e)
	end
	return {
		{ "seed0", tostring(o.seed0) },
		{ "matches", tostring(o.matches) },
		{ "length", o.length },
		{ "fps", tostring(o.fps) },
		{ "team", tostring(o.team) },
		{ "difficulty", if o.difficulty then tostring(o.difficulty) else "" },
		{ "args", table.concat(args, " ") },
		{ "overrides", overridesJson },
		{ "shards", tostring(o.shards) },
		{ "label", label },
	}
end

SimSweep.WORKFLOW = "sim-sweep.yml"

-- The full `gh workflow run` argv for one dispatch.
function SimSweep.ghaDispatchArgs(
	o: Options,
	branch: string,
	label: string,
	overridesJson: string
): { string }
	local a = { "workflow", "run", SimSweep.WORKFLOW, "--ref", branch }
	for _, kv in SimSweep.ghaInputs(o, label, overridesJson) do
		table.insert(a, "-f")
		table.insert(a, `{kv[1]}={kv[2]}`)
	end
	return a
end

return SimSweep
