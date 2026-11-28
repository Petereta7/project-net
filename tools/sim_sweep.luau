--!strict
-- T-095: run many headless matches at once. Splits a seed range over N worker processes (each one
-- `lune run tools/match_record` with its own seed slice and output folder), waits for all, and merges the logs into one
-- match_stats report (+ the T-094 miss table). Same seeds + same commit → the same report hash at any worker count.
--
-- Usage: lune run tools/sim_sweep [--matches 100] [--seed0 1] [--workers N] [--length set|<rallies>] [--fps 60]
--        [--difficulty <0..1>] [--team 6] [--latency <s>] [--params <tune.json>] [--arg name=value ...]
--        [--out <dir>] [--resume] [--host[=<vm>]] [--no-stop]
--   --workers   local default min(10, cores - 1), never more than cores - 1; on the VM every vCPU.
--   --arg       a match_record key=value option (phase=, aimcommit=, stillpoint=), repeatable.
--   --out       default .cache/sweeps/<sha>/s<seed0>-n<matches>-f<fps>-w<workers>; must be empty unless --resume.
--   --resume    run only the seeds with no log in --out yet (after a crashed worker or a dropped VM).
--   --host      run the sweep on the cloud VM in .simhost (SIM_HOST / SIM_ZONE / allow_start; git-ignored):
--               the exact local commit (must be pushed), every vCPU, logs + report copied back over scp into
--               .cache/sweeps/<sha>/<tag>-remote. The VM is shared (T-105): each run uses its own git worktree, sweeps
--               queue on a VM-wide lock, and the last sweep out stops a VM a sweep started (--no-stop keeps it; a VM
--               the human started is never stopped).
-- Writes <out>/w<k>/match-<seed>-<fps>.jsonl, <out>/w<k>.log (worker output) and <out>/report.txt.
-- Exits 1 if a seed is missing or a worker failed (the report names them), 2 on bad arguments.
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local task = require("@lune/task")
local DateTime = require("@lune/datetime")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local SimSweep = require("../tests/SimSweep")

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
	local t = {}
	for s = o.seed0, o.seed0 + o.matches - 1 do
		table.insert(t, s)
	end
	return t
end

-- The local sweep. Returns the exit code.
local function runLocal(o: SimSweep.Options, sha: string, allCores: boolean): number
	local n = SimSweep.workerCount(o.workers, cores(), o.matches, allCores)
	local out = o.out or `.cache/sweeps/{sha}/s{o.seed0}-n{o.matches}-f{o.fps}-w{n}`
	local have: { [number]: boolean } = {}
	for seed in listLogs(out, o.fps) do
		have[seed] = true
	end
	if next(have) ~= nil and not o.resume then
		print(`sim_sweep: {out} already has match logs; pass --resume to finish it, or another --out`)
		return 2
	end
	if testsRunning() then
		print("sim_sweep: WARNING: `lune run tests/run` is running; the sweep will slow it down (rule 6b)")
	end
	local runs = SimSweep.missingRuns(seedsOf(o), have)
	local perWorker = SimSweep.splitRuns(runs, n)
	fs.writeDir(out)
	local t0 = nowMs()
	local failures: { string } = {}
	local pending = #perWorker
	print(`sim_sweep: {sha}  {o.matches} matches from seed {o.seed0} ({#perWorker} workers) -> {out}`)
	for w, mine in perWorker do
		task.spawn(function()
			-- --resume can find an earlier worker folder with the same number: a run's own folder is w<k>[-r<j>].
			local dir = `{out}/w{w}`
			local j = 1
			while fs.isDir(dir) and o.resume do
				j += 1
				dir = `{out}/w{w}-r{j}`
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
	local missing = SimSweep.missingSeeds(o.seed0, o.matches, haveNow)
	local before = o.matches - #SimSweep.missingSeeds(o.seed0, o.matches, have)
	local stats = SimSweep.statsLines(logs)
	local hash = SimSweep.reportHash(stats)
	table.sort(failures)
	local head = {
		`sim_sweep report  sha {sha}  seeds {o.seed0}-{o.seed0 + o.matches - 1}  length {o.length}  fps {o.fps}  team {o.team}`
			.. (if o.difficulty then `  difficulty {o.difficulty}` else "")
			.. (if o.latency then `  latency {o.latency}` else "")
			.. (if o.params then `  params {o.params}` else "")
			.. (if #o.extra > 0 then "  " .. table.concat(o.extra, " ") else ""),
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
	local text = table.concat(head, "\n") .. table.concat(stats, "\n") .. "\n"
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
			local tag = `s{o.seed0}-n{o.matches}-f{o.fps}-w{if o.workers then tostring(o.workers) else "all"}`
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

local o, err = SimSweep.parseArgs(process.args)
if not o then
	print(`sim_sweep: {err}`)
	process.exit(2)
	return
end
local sha = git({ "rev-parse", "--short", "HEAD" }) or "unknown"
if o.host ~= nil then
	process.exit(runRemote(o, sha))
else
	process.exit(runLocal(o, sha, o.allCores))
end
