--!strict
-- T-095: run many headless matches at once. Splits a seed range over N worker processes (each one
-- `lune run tools/match_record` with its own seed slice and output folder), waits for all, and merges the logs into one
-- match_stats report (+ the T-094 miss table). Same seeds + same commit → the same report hash at any worker count.
--
-- Usage: lune run tools/sim_sweep [--matches 100] [--seed0 1] [--workers N] [--length set|<rallies>] [--fps 60]
--        [--difficulty <0..1>] [--team 6] [--latency <s>] [--params <tune.json>] [--arg name=value ...]
--        [--out <dir>] [--resume] [--host[=<vm>]] [--no-stop]
--        [--shard k/N] [--merge-only] [--gha[=<label>] [--shards 20] [--lane a|b|c]]
--        [--phases N [--against <dir> | --same <dir>]] [--crn 0|1]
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
local SimSweep = require("../tests/SimSweep")
local PhaseSweep = require("../tests/PhaseSweep")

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

local function listLogs(out: string, fps: number): { [number]: string }
	local found: { [number]: string } = {}
	if not fs.isDir(out) then
		return found
	end
	for _, sub in fs.readDir(out) do
		local dir = out .. "/" .. sub
		if fs.isDir(dir) then
			for _, name in fs.readDir(dir) do
				local seed = SimSweep.seedOf(name, fps)
				if seed then
					found[seed] = dir .. "/" .. name
				end
			end
		end
	end
	return found
end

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
		or `.cache/sweeps/{sha}/s{o.seed0}-n{o.matches}-f{o.fps}-w{n}{shardTag}{SimSweep.crnTag(o)}`
	local have: { [number]: boolean } = {}
	for seed in listLogs(out, o.fps) do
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

	local logs: { { seed: number, events: { any } } } = {}
	local found = listLogs(out, o.fps)
	local haveNow: { [number]: boolean } = {}
	local invariant: { number } = {}
	for _, seed in seedsOf(o) do
		local path = found[seed]
		if path then
			haveNow[seed] = true
			local events = MatchRecord.decodeAll(MatchLog.split(fs.readFile(path)))
			table.insert(logs, { seed = seed, events = events })
			local last = events[#events]
			if last and last.ev == "invariant_fail" then
				table.insert(invariant, seed)
			end
		end
	end
	local missing = missingOf(seeds, haveNow)
	local before = #seeds - #missingOf(seeds, have)
	local stats = SimSweep.statsLines(logs)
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
			#logs - before,
			before
		),
		`missing seeds: {SimSweep.rangeText(missing)}`,
		`invariant fails: {SimSweep.rangeText(invariant)}`,
		`failed workers: {if #failures == 0 then "none" else table.concat(failures, "; ")}`,
		`report hash {hash} (same seeds + same commit = same hash at any worker count / host)`,
		"",
	}
	local text = table.concat(head, "\n")
		.. table.concat(stats, "\n")
		.. "\n\n"
		.. table.concat(SimSweep.serveLines(logs), "\n")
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
	local units: { PhaseSweep.Unit } = {}
	for k = 0, n - 1 do
		local sub = `{dir}/{PhaseSweep.phaseDir(k)}`
		local found = listLogs(sub, o.fps)
		for _, seed in seedsOf(o) do
			local path = found[seed]
			if not path then
				return nil, `{sub} has no log for seed {seed}`
			end
			local events = MatchRecord.decodeAll(MatchLog.split(fs.readFile(path)))
			local head = events[1]
			table.insert(units, {
				seed = seed,
				phase = k,
				m = PhaseSweep.matchMetrics(events),
				crn = type(head) == "table" and head.ev == "header" and head.crn == true,
			})
		end
	end
	return units, nil
end

local function runPhases(o: SimSweep.Options, sha: string): number
	local n = o.phases :: number
	local out = o.out or `.cache/sweeps/{sha}/s{o.seed0}-n{o.matches}-f{o.fps}-ph{n}{SimSweep.crnTag(o)}`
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
					)
					return 2
				end
			end
			sameBase[k + 1] = found
		end
	end
	local worst = 0
	local hashes: { string } = {}
	local sameDiff: PhaseSweep.SameDiff? = nil
	local sameChecked = 0
	local sameNotes: { string } = {}
	local phasesRun = 0
	for k = 0, n - 1 do
		local sub = PhaseSweep.phaseOptions(o, k, n, out)
		print(`sim_sweep: phase {k} of {n} ({PhaseSweep.phaseArg(k, n, o.fps) or "no phase= (identity)"})`)
		local code = runLocal(sub, sha, o.allCores)
		worst = math.max(worst, code)
		phasesRun = k + 1
		local rp = `{sub.out}/report.txt`
		local h = if fs.isFile(rp) then string.match(fs.readFile(rp), "report hash (%w+)") else nil
		table.insert(hashes, h or "?")
		if o.same then
			local mine = listLogs(sub.out :: string, o.fps)
			for _, seed in seedsOf(o) do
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
	local units, why = phaseUnits(out, o, n)
	if not units then
		print(`sim_sweep: no phase summary: {why}`)
		return math.max(worst, 1)
	end
	local base: { PhaseSweep.Unit }? = nil
	if o.against then
		local b, bwhy = phaseUnits(o.against, o, n)
		if not b then
			print(`sim_sweep: no paired difference: --against {bwhy}`)
			worst = math.max(worst, 1)
		end
		base = b
	end
	local text = table.concat(PhaseSweep.report(units, n, o.fps, hashes, base, o.against), "\n") .. "\n"
	fs.writeFile(`{out}/report.txt`, text)
	print(text)
	print(`(phase summary written to {out}/report.txt)`)
	if o.same then
		print(fs.readFile(`{out}/same.txt`))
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
