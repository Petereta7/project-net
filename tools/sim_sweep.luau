--!strict
-- T-095: run many headless matches at once. Splits a seed range over N worker processes (each one
-- `lune run tools/match_record` with its own seed slice and output folder), waits for all, and merges the logs into one
-- match_stats report (+ the T-094 miss table). Same seeds + same commit → the same report hash at any worker count.
--
-- Usage: lune run tools/sim_sweep [--matches 100] [--seed0 1] [--workers N] [--length set|match|<rallies>] [--fps 60]
--        [--difficulty <0..1>] [--team 6] [--latency <s>] [--params <tune.json>] [--arg name=value ...]
--        [--out <dir>] [--resume] [--host[=<vm>]] [--no-stop]
--        [--shard k/N] [--merge-only] [--gha[=<label>] [--shards 20] [--lane a|b|c]]
--        [--phases N [--against <dir> [--early-stop <metric>:<margin>[,...]|default] | --same <dir>] [--no-cache]]
--        [--look-size 10] [--crn 0|1] [--metrics-only] [--confirm]
--   --workers   local default min(10, cores - 1), never more than cores - 1; on the VM every vCPU.
--   --arg       a match_record key=value option (phase=, aimcommit=, stillpoint=, teamparams=<file>), repeatable.
--   --out       default .cache/sweeps/<sha>/s<seed0>-n<matches>-f<fps>-w<workers>; must be empty unless --resume.
--   --resume    run only the seeds with no log in --out yet (after a crashed worker or a dropped VM).
--   --host      run the sweep on the cloud VM in .simhost (SIM_HOST / SIM_ZONE / allow_start; git-ignored):
--               the exact local commit (must be pushed), every vCPU, logs + report copied back over scp into
--               .cache/sweeps/<sha>/<tag>-remote. The VM is shared (T-105): each run uses its own git worktree, sweeps
--               queue on a VM-wide lock, and the last sweep out stops a VM a sweep started (--no-stop keeps it; a VM
--               the human started is never stopped).
--   --shard     T-112: run only shard k of N (contiguous seed slices, SimSweep.shardSeeds); worker folders are
--               s<k>w<j>, so every shard's logs unpack into one folder.
--   --merge-only  run nothing: the report of the logs already in --out (the GitHub merge job). Merging the N shards
--               gives exactly the unsharded report + hash.
--   --gha       T-112: the whole sweep on GitHub's free runners (.github/workflows/sim-sweep.yml, --shards jobs):
--               pushes the working tree (tracked files) to a scratch branch sweep/<lane>/<sha>-<n> (a plain push),
--               dispatches the workflow, watches it, downloads the merged report + logs into
--               .cache/sweeps/<sha>/<tag>-gha, prints the report, deletes the branch. Needs `gh` logged in.
--   --phases    A-088 item 1: run every seed at the N hitter grid phases k / (N fps) (match_record phase=; phase 0
--               passes none, so <out>/p0's hash = the plain sweep's). Each phase is a normal sweep in <out>/p<k> (its
--               own report.txt; --resume works per phase); <out>/report.txt = per-phase + phase-MEAN side-out,
--               first-ball side-out, dig, kill, pass quality and the spread. Local only. Default --out
--               .cache/sweeps/<sha>/s<seed0>-n<matches>-f<fps>-ph<N>. The balance standard: --phases 4.
--   --against   another --phases sweep's --out (same seeds, same N): adds the paired difference (this - that) of
--               every phase mean with its 95 % CI (same seed x phase, clustered by seed; tests/PhaseSweep).
--   --same      T-123 part 3 (0b), the "flag 0 / refactor, nothing changed" smoke check: a --phases sweep (default
--               --matches 8 --phases 4; pass the baseline's --seed0 / --crn / options) whose every seed x phase log
--               must be bit-identical to the same seed x phase log in <dir> (any earlier --phases sweep that holds those
--               seeds, e.g. the 60-seed default-hash run): header (sha / configHash ignored) + every event line
--               (tests/PhaseSweep.sameLog). Checked after each phase; the first phase with a difference stops the run and
--               the report names the first differing set (phase, seed, line). Exit 0 identical, 1 differs, 2 if <dir>
--               lacks a log the run needs (checked before anything runs). Writes <out>/same.txt.
--   baseline cache  T-123 part 3 (0c), every --phases sweep but --same: the sweep's inputs (tools/match_record's
--               require closure + rokit.toml + every phase's match_record argv, params files by content; not the sha,
--               not the worker count) give a key (tests/SimCache). A finished sweep registers its folder under the key
--               in the shared store ($PNET_SIMCACHE, else %LOCALAPPDATA%\ProjectNET\simcache; all three clones). A
--               later sweep with the same key (e.g. the default-hash baseline after an unrelated commit) re-runs one
--               seed x phase, and if it is bit-identical to the cached log, runs nothing else: <out> gets cached.txt
--               (the logs' folder) + the phase summary (--against / --same accept that <out>). A failed check drops
--               the entry and runs in full. Lines start with `[sim cache]`. --no-cache: neither reuse nor register.
--               A --resume run is not registered; an <out> that already has phases is not replaced by a hit.
--   --metrics-only  T-123 part 3 (0d), local runs (plain or --phases, with --against / the cache; not --same): every
--               match writes match-<seed>-<fps>.metrics.json (tests/MatchMetrics: its header + its report numbers)
--               instead of the ~1.6 MB event log; the report, the report hash and the phase summary are the log run's
--               (merged in seed order). A match that hits an invariant still writes its log. The report's head names the
--               match_record command that re-records any other seed's log (deterministic: the same log a full run writes).
--               Digest and log folders mix freely (--against, --resume, the cache: a cached digest sweep is checked by
--               re-running its seed x phase as a digest, header + every number compared).
--   --early-stop  T-123 part 3, the stopping rule (tests/SeqTest) for a phase-standard comparison: with --phases N
--               --against <dir>, declare the metrics and their margins UP FRONT (never after a look), e.g.
--               `--early-stop sideOut:1.5,kill:2,dig:2` (= `default`; names: side-out / first-ball / dig / kill / pass;
--               margins in points, raw for pass). Default --matches 60. The seeds run in looks of --look-size (10)
--               sets, every phase of each, in the full run's seed order, so a stopped run is exactly a prefix of the
--               full one (the --against folder may hold more seeds). After each look, per declared metric, the paired
--               difference (as --against reports it) is tested: looks 1..K-1 against O'Brien-Fleming boundaries for K
--               looks at two-sided 0.05 / (number of declared metrics), as t on seeds - 1 df: the repeated CI
--               excludes 0 -> DIFFERS, lies inside +-margin -> SAME within margin; look K uses the same family's last
--               bound (2.053 for one metric of 6 looks, 2.47 for three), and prints today's plain 95 % CI beside it.
--               A metric keeps its first verdict; the run stops when every declared metric has one.
--               report.txt starts with the verdict block (look, sets, estimate, RCI, every look's lines), then the
--               usual phase summary over the prefix; each p<k>/report.txt covers the prefix too. A run that stops
--               early is not registered in the baseline cache; on a cache hit the looks are evaluated on the cached
--               logs (nothing runs). Quote the declared margins in STATUS.
--   --confirm   T-160 item 6 (N3, handbook 05): the confirmation seed range nobody tunes on: --seed0 10001
--               (SimSweep.CONFIRM_SEED0; --seed0 refused), and by default --phases 4 --matches 60. Run both arms with it
--               before a default flip (the --against folder must hold seeds 10001..). Not with --same.
--   denominators  T-160 item 6 (N4): every phase report prints the ratio denominators (rallies, first-ball receptions,
--               attacks, passes); with --against, both arms' totals and their shift, and a WARN line when one moves > 5 %.
--   --same with more than --look-size seeds runs in looks too: the first look with a differing set stops the run
--               (later looks never start); an identical claim still runs every seed. --look-size: sets per look.
-- Writes <out>/w<k>/match-<seed>-<fps>.jsonl, <out>/w<k>.log (worker output) and <out>/report.txt.
-- Exits 1 if a seed is missing or a worker failed (the report names them), 2 on bad arguments.
local fs = require("@lune/fs")
local process = require("@lune/process")
local task = require("@lune/task")
local DateTime = require("@lune/datetime")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local MatchMetrics = require("../tests/MatchMetrics")
local SimSweep = require("../tests/SimSweep")
local PhaseSweep = require("../tests/PhaseSweep")
local SimCache = require("../tests/SimCache")
local TestCache = require("../tests/TestCache")
local ImpactIO = require("./ImpactIO")
local SweepFiles = require("./SweepFiles")
local SeqTest = require("../tests/SeqTest")
local serde = require("@lune/serde")

local IS_WINDOWS = process.os == "windows"

local function nowMs(): number
	return DateTime.now().unixTimestampMillis
end

local function git(args: { string }): string?
	local r = process.exec("git", args)
	return if r.ok then (string.gsub(r.stdout, "%s+$", "")) else nil
end

local function cores(): number
	local n = tonumber(process.env.NUMBER_OF_PROCESSORS or "")
	if n then
		return n
	end
	local r = process.exec("nproc", {})
	return if r.ok then tonumber((string.gsub(r.stdout, "%s+", ""))) or 2 else 2
end

-- Rule 6b: don't sweep while the test suite runs (it competes for the same cores and its timing rows flake).
local function testsRunning(): boolean
	local r
	if IS_WINDOWS then
		r = process.exec("powershell", {
			"-NoProfile",
			"-Command",
			"Get-CimInstance Win32_Process -Filter \"Name='lune.exe'\" | ForEach-Object { $_.CommandLine }",
		})
	else
		r = process.exec("pgrep", { "-af", "lune" })
	end
	if not r.ok then
		return false
	end
	return string.find(r.stdout, "tests[/\\]run") ~= nil
end

local listLogs = SweepFiles.listLogs
local listRuns = SweepFiles.listRuns
local isLogPath = SweepFiles.isLogPath
local digestOf = SweepFiles.digestOf

local function seedsOf(o: SimSweep.Options): { number }
	return SimSweep.seedList(o)
end

local function missingOf(seeds: { number }, have: { [number]: boolean }): { number }
	local out: { number } = {}
	for _, s in seeds do
		if not have[s] then
			table.insert(out, s)
		end
	end
	return out
end

-- T-112: a --params file must be a JSON object of in-range TuneList values (SimSweep.validateOverrides).
local function checkParams(path: string): string?
	local ok, decoded = pcall(MatchLog.decode, if fs.isFile(path) then fs.readFile(path) else "")
	if not ok then
		return `--params {path}: not JSON`
	end
	local good, why = SimSweep.validateOverrides(decoded)
	return if good then nil else `--params {path}: {why}`
end

-- The local sweep. Returns the exit code.
local function runLocal(o: SimSweep.Options, sha: string, allCores: boolean): number
	if o.params then
		local bad = checkParams(o.params)
		if bad then
			print(`sim_sweep: {bad}`)
			return 2
		end
	end
	local seeds = seedsOf(o)
	local n = SimSweep.workerCount(o.workers, cores(), math.max(1, #seeds), allCores)
	local shardTag = if o.shard then `-k{o.shard.k}of{o.shard.n}` else ""
	local out = o.out
		or `.cache/sweeps/{sha}/s{o.seed0}-n{o.matches}-f{o.fps}-w{n}{shardTag}{SimSweep.crnTag(o)}{if o.metricsOnly
			then "-m"
			else ""}`
	local have: { [number]: boolean } = {}
	for seed in listRuns(out, o.fps) do
		have[seed] = true
	end
	if next(have) ~= nil and not o.resume and not o.mergeOnly then
		print(`sim_sweep: {out} already has match logs; pass --resume to finish it, or another --out`)
		return 2
	end
	if not o.mergeOnly and testsRunning() then
		print("sim_sweep: WARNING: `lune run tests/run` is running; the sweep will slow it down (rule 6b)")
	end
	local runs = if o.mergeOnly then {} else SimSweep.missingRuns(seeds, have)
	local perWorker = if #runs == 0 then {} else SimSweep.splitRuns(runs, n)
	fs.writeDir(out)
	local t0 = nowMs()
	local failures: { string } = {}
	local pending = #perWorker
	print(
		`sim_sweep: {sha}  {#seeds} matches ({SimSweep.rangeText(seeds)}{if o.shard
			then `, shard {o.shard.k}/{o.shard.n}`
			else ""}) ({#perWorker} workers{if o.mergeOnly then ", merge only" else ""}) -> {out}`
	)
	for w, mine in perWorker do
		task.spawn(function()
			-- --resume can find an earlier worker folder with the same number: a run's own folder is w<k>[-r<j>].
			local base = `{out}/{SimSweep.workerDir(o, w)}`
			local dir = base
			local j = 1
			while fs.isDir(dir) and o.resume do
				j += 1
				dir = `{base}-r{j}`
			end
			local logText: { string } = {}
			for _, r in mine do
				local args = SimSweep.recordArgs(o, dir, r.seed0, r.count, nil)
				local res = process.exec("lune", args)
				table.insert(
					logText,
					`$ lune {table.concat(args, " ")}\n{res.stdout}{res.stderr}exit {res.code}\n`
				)
				if not res.ok then
					table.insert(
						failures,
						`worker {w} (seeds {SimSweep.rangeText({ r.seed0, r.seed0 + r.count - 1 })}) exit {res.code}`
					)
				end
			end
			fs.writeFile(`{dir}.log`, table.concat(logText, ""))
			pending -= 1
		end)
	end
	while pending > 0 do
		task.wait(0.2)
	end
	local wall = (nowMs() - t0) / 1000
	if o.skipReport then
		-- T-123 part 3: a look of an --early-stop / --same run: the matches only (no log decoding); the report of the
		-- prefix the run stops at is written once at the end by a merge-only pass.
		local done: { [number]: boolean } = {}
		for seed in listRuns(out, o.fps) do
			done[seed] = true
		end
		local missingNow = missingOf(seeds, done)
		if #missingNow > 0 then
			print(`sim_sweep: missing seeds: {SimSweep.rangeText(missingNow)}`)
		end
		table.sort(failures)
		for _, f in failures do
			print(`sim_sweep: failed {f}`)
		end
		print(string.format("sim_sweep: %d matches in %.1f s (%d workers)", #runs, wall, #perWorker))
		return if #missingNow > 0 or #failures > 0 then 1 else 0
	end

	local logs: { { seed: number, events: { any } } } = {}
	local found = listRuns(out, o.fps)
	local allLogs = true
	for _, seed in seedsOf(o) do
		if found[seed] and not isLogPath(found[seed]) then
			allLogs = false
		end
	end
	local digests: { MatchMetrics.Digest } = {}
	local haveNow: { [number]: boolean } = {}
	local invariant: { number } = {}
	for _, seed in seedsOf(o) do
		local path = found[seed]
		if path and allLogs then
			haveNow[seed] = true
			local events = MatchRecord.decodeAll(MatchLog.split(fs.readFile(path)))
			table.insert(logs, { seed = seed, events = events })
			local last = events[#events]
			if last and last.ev == "invariant_fail" then
				table.insert(invariant, seed)
			end
		elseif path then
			-- T-123 part 3 (0d): digests (and any logs among them, as digests): the same lines, merged in seed order.
			local d, why = digestOf(path)
			if d then
				haveNow[seed] = true
				d.seed = seed
				table.insert(digests, d)
				if d.invariant then
					table.insert(invariant, seed)
				end
			else
				table.insert(failures, `unreadable digest: {why}`)
			end
		end
	end
	local missing = missingOf(seeds, haveNow)
	local before = #seeds - #missingOf(seeds, have)
	local stats = if allLogs then SimSweep.statsLines(logs) else SimSweep.statsLinesFromDigests(digests)
	local serve = if allLogs then SimSweep.serveLines(logs) else SimSweep.serveLinesFromDigests(digests)
	local hash = SimSweep.reportHash(stats)
	table.sort(failures)
	local head = {
		`sim_sweep report  sha {sha}  seeds {o.seed0}-{o.seed0 + o.matches - 1}  length {o.length}  fps {o.fps}  team {o.team}`
			.. (if o.difficulty then `  difficulty {o.difficulty}` else "")
			.. (if o.latency then `  latency {o.latency}` else "")
			.. (if o.params then `  params {o.params}` else "")
			.. (if #o.extra > 0 then "  " .. table.concat(o.extra, " ") else "")
			.. (if o.shard then `  shard {o.shard.k}/{o.shard.n} ({SimSweep.rangeText(seeds)})` else ""),
		string.format(
			"workers %d  wall %.1f s  (%d matches run now, %d from before)",
			#perWorker,
			wall,
			(if allLogs then #logs else #digests) - before,
			before
		),
		`missing seeds: {SimSweep.rangeText(missing)}`,
		`invariant fails: {SimSweep.rangeText(invariant)}`,
		`failed workers: {if #failures == 0 then "none" else table.concat(failures, "; ")}`,
		`report hash {hash} (same seeds + same commit = same hash at any worker count / host)`,
	}
	if not allLogs then
		-- T-123 part 3 (0d): how to get the log of a seed this report names (e.g. a miss-table row to replay).
		local plain = table.clone(o)
		plain.metricsOnly = false
		local example = SimSweep.recordArgs(plain, "<dir>", seeds[1] or o.seed0, 1, nil)
		table.insert(
			head,
			`metrics only (no event logs; invariant fails keep theirs): re-record seed S's log with  lune {table.concat(
				example,
				" "
			)}  (seed S in place of {seeds[1] or o.seed0})`
		)
	end
	table.insert(head, "")
	local text = table.concat(head, "\n")
		.. table.concat(stats, "\n")
		.. "\n\n"
		.. table.concat(serve, "\n")
		.. "\n"
	fs.writeFile(`{out}/report.txt`, text)
	print(text)
	print(`(written to {out}/report.txt)`)
	return if #missing > 0 or #failures > 0 then 1 else 0
end

-- gcloud on Windows is a .cmd shim.
local GCLOUD = if IS_WINDOWS then "gcloud.cmd" else "gcloud"

local function gcloud(args: { string }): (boolean, string)
	local r = process.exec(GCLOUD, args)
	return r.ok, r.stdout .. r.stderr
end

local RUNNER: SimSweep.Runner = {
	gcloud = gcloud,
	wait = function(seconds: number)
		task.wait(seconds)
	end,
	now = nowMs,
	log = print,
}

local function runRemote(o: SimSweep.Options, sha: string): number
	if not fs.isFile(".simhost") then
		print("sim_sweep: --host needs a .simhost file (SIM_HOST=, SIM_ZONE=, allow_start=)")
		return 2
	end
	local cfg = SimSweep.parseSimhost(fs.readFile(".simhost"))
	local host = if o.host ~= nil and o.host ~= "" then o.host else cfg.SIM_HOST
	local zone = cfg.SIM_ZONE
	if not host or not zone then
		print("sim_sweep: .simhost needs SIM_HOST and SIM_ZONE")
		return 2
	end
	local allowStart = cfg.allow_start == "true"
	-- T-105 part 2: this run's id on the shared VM (lease, worktree, remote output, /tmp names).
	local runId = `{sha}-{nowMs()}-{math.random(1000, 9999)}`
	fs.writeDir(`.cache/sweeps/{sha}`)
	local ctlPath = `.cache/sweeps/{sha}/ctl-{runId}.sh`
	fs.writeFile(ctlPath, SimSweep.ctlScript(runId))
	-- Uploaded on every call: a VM restarted mid-run may have lost /tmp.
	local function ctl(action: string): (boolean, string)
		local remote = `/tmp/sweep-ctl-{runId}.sh`
		local up, upMsg = gcloud({ "compute", "scp", ctlPath, `{host}:{remote}`, "--zone", zone, "--quiet" })
		if not up then
			return false, upMsg
		end
		return gcloud({
			"compute",
			"ssh",
			host,
			"--zone",
			zone,
			"--quiet",
			"--command",
			`sudo -iu sim bash {remote} {action}`,
		})
	end
	RUNNER.ctl = ctl
	local full = git({ "rev-parse", "HEAD" }) or ""
	git({ "fetch", "-q", "origin" })
	local remotes = git({ "branch", "-r", "--contains", full })
	if remotes == nil or remotes == "" then
		print(`sim_sweep: {sha} is not pushed; the VM checks out the exact commit, so push it first`)
		return 2
	end
	local dirty = git({ "status", "--porcelain", "--untracked-files=no" })
	if dirty and dirty ~= "" then
		print(
			"sim_sweep: WARNING: uncommitted changes are NOT part of the remote run (it runs the pushed commit)"
		)
	end
	type Done = { remoteOk: boolean, attempts: number, wall: number, localOut: string }
	local done: Done | number = SimSweep.withVm(
		RUNNER,
		host,
		zone,
		allowStart,
		o.noStop,
		function(ctx): Done | number
			local tag =
				`s{o.seed0}-n{o.matches}-f{o.fps}-w{if o.workers then tostring(o.workers) else "all"}{SimSweep.crnTag(
					o
				)}`
			local remoteOut = SimSweep.remoteOutOf(runId)
			local localOut = o.out or `.cache/sweeps/{sha}/{tag}-remote`
			local tar = `sweep-{tag}-{runId}.tgz`
			local scriptName = `sweep-{tag}-{runId}.sh`
			local remoteParams: string? = nil
			if o.params then
				remoteParams = `/tmp/sweep-{tag}-{runId}-params.json`
				local ok, msg =
					gcloud({ "compute", "scp", o.params, `{host}:{remoteParams}`, "--zone", zone, "--quiet" })
				if not ok then
					print(`sim_sweep: could not upload --params: {msg}`)
					return 1
				end
			end
			local t0 = nowMs()
			local attempt = 0
			local remoteOk = false
			local ro = table.clone(o)
			while attempt < 3 and not remoteOk do
				attempt += 1
				local scriptPath = `.cache/sweeps/{sha}/{scriptName}`
				fs.writeFile(scriptPath, SimSweep.remoteScript(full, ro, remoteOut, tar, remoteParams, runId))
				local up, upMsg = gcloud({
					"compute",
					"scp",
					scriptPath,
					`{host}:/tmp/{scriptName}`,
					"--zone",
					zone,
					"--quiet",
				})
				if up then
					print(`sim_sweep: remote attempt {attempt} on {host}`)
					local ok, msg = gcloud({
						"compute",
						"ssh",
						host,
						"--zone",
						zone,
						"--quiet",
						"--command",
						`sudo -iu sim bash /tmp/{scriptName}`,
					})
					print(msg)
					remoteOk = ok
				else
					print(`sim_sweep: upload failed: {upMsg}`)
				end
				if not remoteOk then
					local s = SimSweep.vmStatus(RUNNER, host, zone)
					print(`sim_sweep: remote run failed; {host} is {s}`)
					if s ~= "RUNNING" then
						if not (allowStart and SimSweep.startVm(RUNNER, ctx, host, zone)) then
							break
						end
					else
						task.wait(20) -- e.g. the boot script's own pull holding the git lock
					end
					-- R-081: refresh the lease after the wait (a VM restart can take > LEASE_GAP_S, and a reboot
					-- leaves the dead script's PID in it), so a sweep leaving meanwhile still sees this one.
					ctl("lease")
					ro.resume = true
				end
			end
			local wall = (nowMs() - t0) / 1000
			-- Copy back whatever was packed (a failed run still packs its logs); missing seeds finish locally below.
			fs.writeDir(localOut)
			local localTar = `.cache/sweeps/{sha}/{tar}`
			local got = gcloud({ "compute", "scp", `{host}:/tmp/{tar}`, localTar, "--zone", zone, "--quiet" })
			if got then
				process.exec("tar", { "xzf", localTar, "-C", localOut })
			end
			return { remoteOk = remoteOk, attempts = attempt, wall = wall, localOut = localOut }
		end,
		function(reason: string): Done | number
			print(`sim_sweep: {reason}`)
			return if allowStart then -1 else 2
		end
	)
	if done == -1 then
		print("sim_sweep: no VM; running locally")
		return runLocal(o, sha, false)
	elseif type(done) == "number" then
		return done
	end
	print(string.format("sim_sweep: remote part took %.1f s (%d attempt(s))", done.wall, done.attempts))
	local localOut = done.localOut
	local remoteOk = done.remoteOk
	-- The merge (and any missing seeds) runs here: same commit, so the same report hash as the VM's own report.
	local lo = table.clone(o)
	lo.out = localOut
	lo.resume = true
	lo.host = nil
	if not remoteOk then
		print("sim_sweep: the VM did not finish; running the missing seeds on this machine")
	end
	return runLocal(lo, sha, false)
end

-- T-112: the GitHub CLI. Returns (ok, stdout, stderr); a missing `gh` is (false, "", reason).
local function gh(args: { string }): (boolean, string, string)
	local ok, r = pcall(process.exec, "gh", args)
	if not ok then
		return false, "", tostring(r)
	end
	return r.ok, r.stdout, r.stderr
end

local GH_LOGIN =
	"sim_sweep: --gha needs the GitHub CLI installed and logged in: run `gh auth login` (HUMAN.md)"

local function runGha(o: SimSweep.Options, sha: string): number
	local t0 = nowMs()
	if not (gh({ "auth", "status" })) then
		print(GH_LOGIN)
		return 2
	end
	local overrides = "{}"
	if o.params then
		local bad = checkParams(o.params)
		if bad then
			print(`sim_sweep: {bad}`)
			return 2
		end
		local decoded = MatchLog.decode(fs.readFile(o.params))
		if next(decoded) ~= nil then
			overrides = MatchLog.encode(decoded)
		end
	end
	-- The working tree's tracked files as a commit object (HEAD itself when clean); nothing local changes.
	local head = git({ "rev-parse", "HEAD" }) or ""
	local stash = git({ "stash", "create", "T-112 sim_sweep --gha working tree" })
	local commit = if stash and stash ~= "" then stash else head
	local runSha = string.sub(commit, 1, #sha)
	if commit ~= head then
		print(
			`sim_sweep: the working tree has uncommitted changes; the sweep runs them as {runSha} (not HEAD {sha})`
		)
	end
	local untracked = git({ "ls-files", "--others", "--exclude-standard", "src", "tests", "tools" })
	if untracked and untracked ~= "" then
		print("sim_sweep: WARNING: untracked files are NOT part of the run (git add them): " .. untracked)
	end
	local lane = o.lane or SimSweep.laneOf(process.cwd)
	local ls = git({ "ls-remote", "origin", `refs/heads/sweep/{lane}/{runSha}-*` }) or ""
	local branch = SimSweep.ghaBranch(lane, runSha, ls)
	local label = if o.gha ~= nil and o.gha ~= "" then o.gha else SimSweep.ghaLabel(branch)
	local pushed = process.exec("git", { "push", "-q", "origin", `{commit}:refs/heads/{branch}` })
	if not pushed.ok then
		print(`sim_sweep: could not push {branch}: {pushed.stderr}`)
		return 1
	end
	print(
		`sim_sweep: pushed {runSha} to {branch}; dispatching {SimSweep.WORKFLOW} ({o.shards} shards, label {label})`
	)
	local function body(): number
		local okd, _, errd = gh(SimSweep.ghaDispatchArgs(o, branch, label, overrides))
		if not okd then
			print(`sim_sweep: gh workflow run failed: {errd}`)
			return 1
		end
		-- The dispatch returns before the run exists: poll for it (2 min).
		local runId: string? = nil
		for _ = 1, 40 do
			task.wait(3)
			local okl, out = gh({
				"run",
				"list",
				"--workflow",
				SimSweep.WORKFLOW,
				"--branch",
				branch,
				"--event",
				"workflow_dispatch",
				"--limit",
				"1",
				"--json",
				"databaseId",
				"--jq",
				".[0].databaseId // empty",
			})
			local id = string.match(out, "%d+")
			if okl and id then
				runId = id
				break
			end
		end
		if not runId then
			print(`sim_sweep: no run of {SimSweep.WORKFLOW} appeared on {branch} within 2 min`)
			return 1
		end
		print(`sim_sweep: run {runId}: watching (gh run watch)`)
		local okw = gh({ "run", "watch", runId, "--exit-status", "--interval", "15" })
		local tag = `s{o.seed0}-n{o.matches}-f{o.fps}-x{o.shards}{SimSweep.crnTag(o)}`
		local localOut = `.cache/sweeps/{runSha}/{tag}-gha-{label}`
		fs.writeDir(localOut)
		local okdl, _, errdl = gh({ "run", "download", runId, "-n", `sweep-{label}`, "-D", localOut })
		local wall = (nowMs() - t0) / 1000
		if not okdl then
			print(
				`sim_sweep: run {runId} {if okw then "passed" else "FAILED"}; could not download sweep-{label}: {errdl}`
			)
			return 1
		end
		local report = `{localOut}/report.txt`
		if fs.isFile(report) then
			print(fs.readFile(report))
			print(`(written to {report})`)
		else
			print(`sim_sweep: sweep-{label} has no report.txt`)
		end
		print(
			string.format(
				"sim_sweep: --gha run %s %s, wall %.1f s (dispatch to download)",
				runId,
				if okw then "passed" else "FAILED",
				wall
			)
		)
		return if okw and fs.isFile(report) then 0 else 1
	end
	local ok, code = pcall(body)
	local del = process.exec("git", { "push", "-q", "origin", "--delete", branch })
	if not del.ok then
		print(`sim_sweep: could not delete {branch}: {del.stderr}`)
	end
	if not ok then
		error(code, 0)
	end
	return code
end

-- A-088 item 1: the units (one per seed x phase) of a --phases sweep folder; (units, nil) or (nil, reason).
local function phaseUnits(dir: string, o: SimSweep.Options, n: number): ({ PhaseSweep.Unit }?, string?)
	return SweepFiles.phaseUnits(dir, seedsOf(o), o.fps, n)
end

local function sha256(data: string): string
	return serde.hash("sha256", data)
end

-- T-123 part 3 (0c): a --against / --same folder that is a cache hit's own folder holds a pointer to the logs.
local function resolveLogs(dir: string): string
	local pointer = `{dir}/{SimCache.POINTER}`
	if not fs.isDir(`{dir}/{PhaseSweep.phaseDir(0)}`) and fs.isFile(pointer) then
		local logs = SimCache.pointerDir(fs.readFile(pointer))
		if logs then
			return logs
		end
	end
	return dir
end

-- Every seed of every phase has a log, and every phase its report.
local function completeSweep(dir: string, o: SimSweep.Options, n: number): boolean
	for k = 0, n - 1 do
		local sub = `{dir}/{PhaseSweep.phaseDir(k)}`
		if not fs.isFile(`{sub}/report.txt`) then
			return false
		end
		local found = listRuns(sub, o.fps)
		for _, seed in seedsOf(o) do
			if not found[seed] then
				return false
			end
		end
	end
	return true
end

type CacheRun = { key: string, manifest: { string }, store: string, hit: SimCache.Entry? }

-- T-123 part 3 (0c): the input key of this sweep and, if a finished sweep with the same inputs is registered and one
-- re-run seed x phase matches it bit for bit, that sweep. nil = no cache for this run (the reason is printed).
local function cacheLookup(o: SimSweep.Options, n: number, out: string): CacheRun?
	if o.noCache then
		print("[sim cache] off (--no-cache)")
		return nil
	end
	if o.same then
		return nil -- the smoke check exists to run the code
	end
	local store = SimCache.dir(process.env, process.os)
	if store == nil then
		print("[sim cache] off: no cache folder (set PNET_SIMCACHE)")
		return nil
	end
	local g = ImpactIO.graph()
	if g == nil then
		print("[sim cache] off: git ls-files failed")
		return nil
	end
	local files, dirs, fwhy = SimCache.inputFiles(g)
	if files == nil or dirs == nil then
		print(`[sim cache] off: {fwhy}`)
		return nil
	end
	local hasher = TestCache.hasher(fs, sha256)
	local lines, lwhy = SimCache.inputLines(o, n, function(path: string): string?
		return if fs.isFile(path) then hasher.hashOf("file", path) else nil
	end)
	if lines == nil then
		print(`[sim cache] off: {lwhy}`)
		return nil
	end
	local key, manifest, kwhy = SimCache.key(lines, files, dirs, hasher.hashOf, sha256)
	if key == nil or manifest == nil then
		print(`[sim cache] off: {kwhy}`)
		return nil
	end
	local run: CacheRun = { key = key, manifest = manifest, store = store, hit = nil }
	local short = string.sub(key, 1, 12)
	local entryPath = `{store}/{key}.txt`
	local entry = if fs.isFile(entryPath) then SimCache.decodeEntry(key, fs.readFile(entryPath)) else nil
	if entry == nil then
		print(`[sim cache] inputs {short} ({#files} files): MISS, running (registered when it finishes)`)
		return run
	end
	if o.resume or fs.isDir(`{out}/{PhaseSweep.phaseDir(0)}`) then
		print(
			`[sim cache] inputs {short}: a hit exists ({entry.dir}) but {out} already has phases; running as asked`
		)
		return run
	end
	if not completeSweep(entry.dir, o, n) then
		print(`[sim cache] inputs {short}: entry {entry.dir} is gone or incomplete: dropping it, running`)
		pcall(fs.removeFile, entryPath)
		return run
	end
	-- The check: one seed x phase re-run now must equal the cached log (or, for a --metrics-only sweep, its digest:
	-- header + every report number; T-123 part 3 (0d)).
	local seed, phase = SimCache.pickVerify(key, seedsOf(o), n)
	local vdir = `{out}/verify`
	if fs.isDir(vdir) then
		fs.removeDir(vdir)
	end
	fs.writeDir(vdir)
	local t0 = nowMs()
	local cached = listRuns(`{entry.dir}/{PhaseSweep.phaseDir(phase)}`, o.fps)[seed]
	local vo = PhaseSweep.phaseOptions(o, phase, n, out)
	vo.metricsOnly = cached ~= nil and not isLogPath(cached)
	local argv = SimSweep.recordArgs(vo, vdir, seed, 1, nil)
	local res = process.exec("lune", argv)
	local name = if vo.metricsOnly then MatchMetrics.fileName(seed, o.fps) else `match-{seed}-{o.fps}.jsonl`
	local r: PhaseSweep.SameResult = if res.ok
			and fs.isFile(`{vdir}/{name}`)
			and cached
		then PhaseSweep.sameLog(
			MatchLog.split(fs.readFile(`{vdir}/{name}`)),
			MatchLog.split(fs.readFile(cached))
		)
		else { same = false, why = `the re-run failed (exit {res.code})` }
	local secs = (nowMs() - t0) / 1000
	if not r.same then
		print(
			`[sim cache] inputs {short}: HIT {entry.dir} (sha {entry.sha}) FAILED its check: seed {seed} phase {phase}: {r.why}.`
				.. " The key missed an input: entry dropped, running in full. Tell Coder C (tests/SimCache)."
		)
		pcall(fs.removeFile, entryPath)
		return run
	end
	print(
		string.format(
			"[sim cache] inputs %s: HIT %s (built at sha %s); check: seed %d phase %d re-run bit-identical (%.1f s)",
			short,
			entry.dir,
			entry.sha,
			seed,
			phase,
			secs
		)
	)
	run.hit = entry
	return run
end

local function cacheRegister(c: CacheRun, out: string, o: SimSweep.Options, n: number, sha: string)
	local entry: SimCache.Entry = {
		dir = SimCache.absolute(process.cwd, out),
		sha = sha,
		seeds = SimSweep.rangeText(seedsOf(o)),
		phases = n,
	}
	fs.writeFile(`{out}/inputs.txt`, `key {c.key}\n{table.concat(c.manifest, "\n")}\n`)
	local ok = pcall(function()
		fs.writeDir(c.store)
		local path = `{c.store}/{c.key}.txt`
		local tmp = `{path}.{math.random(1, 2 ^ 30)}.tmp`
		fs.writeFile(tmp, SimCache.encodeEntry(c.key, entry))
		fs.move(tmp, path, true)
	end)
	print(
		if ok
			then `[sim cache] registered inputs {string.sub(c.key, 1, 12)} -> {entry.dir}`
			else `[sim cache] could not write {c.store} (not registered)`
	)
end

local function runPhases(o: SimSweep.Options, sha: string): number
	local n = o.phases :: number
	local out = o.out
		or `.cache/sweeps/{sha}/s{o.seed0}-n{o.matches}-f{o.fps}-ph{n}{SimSweep.crnTag(o)}{if o.metricsOnly
			then "-m"
			else ""}`
	if o.against then
		o.against = resolveLogs(o.against :: string)
	end
	if o.same then
		o.same = resolveLogs(o.same :: string)
	end
	if o.against then
		for k = 0, n - 1 do
			local sub = `{o.against}/{PhaseSweep.phaseDir(k)}`
			if not fs.isDir(sub) then
				print(
					`sim_sweep: --against {o.against} has no {PhaseSweep.phaseDir(k)}/ (run it with --phases {n})`
				)
				return 2
			end
		end
	end
	-- T-123 part 3 (0b): every log the --same check needs, found before anything runs.
	local sameBase: { { [number]: string } } = {}
	if o.same then
		for k = 0, n - 1 do
			local sub = `{o.same}/{PhaseSweep.phaseDir(k)}`
			local found = listLogs(sub, o.fps)
			for _, seed in seedsOf(o) do
				if not found[seed] then
					print(
						`sim_sweep: --same {o.same}: {sub} has no log for seed {seed} (fps {o.fps}); pass the baseline's --seed0 / --phases / --fps`
							.. (
								if listRuns(sub, o.fps)[seed]
									then " (it has a --metrics-only digest: --same needs a baseline with logs)"
									else ""
							)
					)
					return 2
				end
			end
			sameBase[k + 1] = found
		end
	end
	local worst = 0
	local sameDiff: PhaseSweep.SameDiff? = nil
	local sameChecked = 0
	local sameNotes: { string } = {}
	local phasesRun = 0
	local cache = cacheLookup(o, n, out)
	local hit = if cache then cache.hit else nil
	local logs = out -- where the phase folders are (a hit: the cached sweep's)
	if hit then
		logs = hit.dir
		fs.writeDir(out)
		fs.writeFile(`{out}/{SimCache.POINTER}`, SimCache.encodePointer((cache :: CacheRun).key, hit))
	end
	-- T-123 part 3: --early-stop and --same run in looks of o.lookSize sets (every phase of each), in seed order, so a
	-- stopped run is exactly the prefix of the full one. Anything else is one look of every seed (the old run).
	local allSeeds = seedsOf(o)
	local lookSize = if o.earlyStop or o.same then o.lookSize else #allSeeds
	local K = math.max(1, math.ceil(#allSeeds / lookSize))
	local specs = if o.earlyStop then (SeqTest.parseSpec(o.earlyStop :: string)) else nil
	local seq: SeqTest.LookState? = if specs then SeqTest.newState(specs, K) else nil
	local history: { string } = {}
	local lastSets = #allSeeds -- the prefix the run ends with
	local lastLook = K
	for j = 1, K do
		local block, prefix = SeqTest.lookSeeds(allSeeds, lookSize, j)
		lastSets, lastLook = #prefix, j
		for k = 0, if hit then -1 else n - 1 do
			local sub = PhaseSweep.phaseOptions(o, k, n, out)
			sub.matches = #prefix
			if K > 1 then
				sub.resume = o.resume or j > 1
				sub.skipReport = true
			end
			print(
				`sim_sweep: {if K > 1 then `look {j} of {K} (seeds {SimSweep.rangeText(block)}), ` else ""}phase {k} of {n} ({PhaseSweep.phaseArg(
					k,
					n,
					o.fps
				) or "no phase= (identity)"})`
			)
			local code = runLocal(sub, sha, o.allCores)
			worst = math.max(worst, code)
			phasesRun = k + 1
			if o.same then
				local mine = listLogs(sub.out :: string, o.fps)
				for _, seed in block do
					local path = mine[seed]
					local r: PhaseSweep.SameResult = if path
						then PhaseSweep.sameLog(
							MatchLog.split(fs.readFile(path)),
							MatchLog.split(fs.readFile(sameBase[k + 1][seed]))
						)
						else { same = false, why = "no log (the match did not finish)" }
					sameChecked += 1
					if r.note and not table.find(sameNotes, r.note) then
						table.insert(sameNotes, r.note)
					end
					if not r.same then
						sameDiff = { phase = k, seed = seed, why = r.why :: string }
						break
					end
				end
				if sameDiff then
					break
				end
			end
		end
		if sameDiff then
			if K > 1 then
				table.insert(
					sameNotes,
					`run in looks of {lookSize} sets: stopped in look {j} of {K} (seeds {SimSweep.rangeText(
						block
					)}); later looks did not run`
				)
			end
			break
		end
		if seq then
			local po = table.clone(o)
			po.matches = #prefix
			local mine, mwhy = phaseUnits(logs, po, n)
			local theirs, twhy = phaseUnits(o.against :: string, po, n)
			if mine == nil or theirs == nil then
				print(`sim_sweep: --early-stop: look {j}: {mwhy or `--against {twhy}`}`)
				return math.max(worst, 1)
			end
			local mismatch = PhaseSweep.crnMismatch(mine, theirs)
			if mismatch then
				print(`sim_sweep: --early-stop: {mismatch}`)
				return math.max(worst, 1)
			end
			local stopped = SeqTest.evaluate(
				seq,
				j,
				#prefix,
				mine,
				theirs,
				function(
					a: { any },
					b: { any },
					key: string
				): ({ d: number, se: number, seeds: number }?, string?)
					local diff, why = PhaseSweep.pairedDiff(a, b, key, n)
					return if diff then { d = diff.d, se = diff.se, seeds = diff.seeds } else nil, why
				end
			)
			local lines = SeqTest.lookLines(seq)
			print(table.concat(lines, "\n"))
			table.move(lines, 1, #lines, #history + 1, history)
			if stopped then
				break
			end
		end
	end
	local stoppedEarly = lastLook < K
	-- The run's options over the prefix it ends with (all seeds unless it stopped early).
	local ro = table.clone(o)
	ro.matches = lastSets
	if K > 1 and not hit and not sameDiff then
		-- One report per phase over the prefix (the looks wrote none): the plain sweep's report of those seeds.
		for k = 0, n - 1 do
			local sub = PhaseSweep.phaseOptions(ro, k, n, out)
			sub.mergeOnly = true
			sub.skipReport = nil
			worst = math.max(worst, runLocal(sub, sha, o.allCores))
		end
	end
	local hashes: { string } = {}
	for k = 0, n - 1 do
		local rp = `{logs}/{PhaseSweep.phaseDir(k)}/report.txt`
		local h = if fs.isFile(rp) then string.match(fs.readFile(rp), "report hash (%w+)") else nil
		table.insert(hashes, h or "?")
	end
	if o.same then
		local lines = PhaseSweep.sameReport(
			sameDiff,
			sameChecked,
			#seedsOf(o),
			n,
			phasesRun,
			o.same :: string,
			sameNotes
		)
		local text = table.concat(lines, "\n") .. "\n"
		fs.writeFile(`{out}/same.txt`, text)
		if sameDiff then
			print(text)
			print(`(written to {out}/same.txt)`)
			return math.max(worst, 1)
		end
	end
	local units, why = phaseUnits(logs, ro, n)
	if not units then
		print(`sim_sweep: no phase summary: {why}`)
		return math.max(worst, 1)
	end
	local base: { PhaseSweep.Unit }? = nil
	if o.against then
		local b, bwhy = phaseUnits(o.against, ro, n)
		if not b then
			print(`sim_sweep: no paired difference: --against {bwhy}`)
			worst = math.max(worst, 1)
		end
		base = b
	end
	local body = PhaseSweep.report(units, n, o.fps, hashes, base, o.against)
	if seq then
		local head = SeqTest.report(seq, lookSize, n, history)
		if hit and stoppedEarly then
			table.insert(
				head,
				"  (cache hit: the phase hashes below are the full cached sweep's; the table is the prefix)"
			)
		end
		table.insert(head, "")
		table.move(body, 1, #body, #head + 1, head)
		body = head
	end
	local text = table.concat(body, "\n") .. "\n"
	fs.writeFile(`{out}/report.txt`, text)
	print(text)
	print(`(phase summary written to {out}/report.txt)`)
	if o.same then
		print(fs.readFile(`{out}/same.txt`))
	end
	if hit then
		print(`(cache hit: the logs are in {logs}; --against / --same accept {out} too)`)
	elseif cache and worst == 0 then
		if o.resume then
			print("[sim cache] not registered: a --resume run may mix logs from older code")
		elseif stoppedEarly then
			print("[sim cache] not registered: the run stopped early (not every seed ran)")
		else
			cacheRegister(cache, out, o, n, sha)
		end
	end
	return worst
end

local o, err = SimSweep.parseArgs(process.args)
if not o then
	print(`sim_sweep: {err}`)
	process.exit(2)
	return
end
local sha = git({ "rev-parse", "--short", "HEAD" }) or "unknown"
if o.phases ~= nil then
	process.exit(runPhases(o, sha))
elseif o.gha ~= nil then
	process.exit(runGha(o, sha))
elseif o.host ~= nil then
	process.exit(runRemote(o, sha))
else
	process.exit(runLocal(o, sha, o.allCores))
end
