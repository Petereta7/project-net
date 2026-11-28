--!strict
-- T-095 (tool helper, not shipped): the pure parts of tools/sim_sweep — argument parsing, the seed split over workers,
-- the match_record argv per worker, the merge order / missing seeds, the remote (cloud VM) command lines and the
-- merged report. tools/sim_sweep does the process / file / gcloud work around these; tests/SimSweep.spec covers them.

local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")

local SimSweep = {}

SimSweep.DEFAULT_WORKERS = 10 -- human 1:48 PM PST Nov 26: 14 logical processors, chose 10
SimSweep.REMOTE_DIR = "/home/sim/project-net" -- the VM layout (TASKS T-095 item 5)

export type Options = {
	workers: number?, -- nil = the default (local: min(10, cores - 1); remote: every vCPU)
	matches: number,
	seed0: number,
	length: string, -- "set" or a rally count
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
}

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
	}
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
		elseif flag == "--seed0" then
			local n = tonumber(value or "")
			if n == nil or n ~= math.floor(n) then
				return nil, "--seed0 must be a whole number"
			end
			o.seed0 = n
		elseif flag == "--length" then
			if value ~= "set" and positiveInt(value) == nil then
				return nil, "--length must be 'set' or a rally count"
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
			if not string.match(value or "", "^%a+=[%w.]+$") then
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
		elseif flag == "--no-stop" then
			o.noStop = true
		elseif flag == "--all-cores" then
			o.allCores = true
		else
			return nil, `unknown option {a}`
		end
		i += 1
	end
	return o, nil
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
	return a
end

-- The seed of a match log file name (match-<seed>-<fps>.jsonl), or nil.
function SimSweep.seedOf(name: string, fps: number): number?
	local s = string.match(name, "^match%-(%-?%d+)%-" .. fps .. "%.jsonl$")
	return if s then tonumber(s) else nil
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
	local total = MatchRecord.summarise(all)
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

-- The determinism fingerprint of a merged report: same seeds + same commit → the same hash at any worker count, on
-- any host.
function SimSweep.reportHash(statsLines: { string }): string
	return MatchLog.hash(table.concat(statsLines, "\n"))
end

-- .simhost (git-ignored): KEY=value lines.
function SimSweep.parseSimhost(text: string): { [string]: string }
	local t: { [string]: string } = {}
	for line in string.gmatch(text, "[^\r\n]+") do
		local k, v = string.match(line, "^%s*([%w_]+)%s*=%s*(.-)%s*$")
		if k and string.sub(k, 1, 1) ~= "#" then
			t[k] = v
		end
	end
	return t
end

-- A word for the remote bash script: only plain path / number characters, so it needs no quoting.
local function word(s: string): string
	assert(string.match(s, "^[%w%._/=%-]+$"), `SimSweep: unsafe character in remote argument {s}`)
	return s
end

-- T-105 part 2: the VM is shared by every coder's sweeps. Each run has an id (`runId`, a plain word); its lease is
-- LEASE_DIR/<runId>, its git worktree RUN_DIR/<runId> and its remote output RUN_DIR/<runId>.out.
SimSweep.LEASE_DIR = "/home/sim/leases"
SimSweep.RUN_DIR = "/home/sim/runs"
SimSweep.MARKER = "/home/sim/leases/.sweep-started" -- a sweep started this VM (so the last sweep out stops it)
-- R-081: a lease with no recorded PID (PID 0: between a run's remote steps, e.g. a retry wait or the scp back) stays live
-- this long after its last write. A local wait longer than this refreshes the lease (`lease` over ssh).
SimSweep.LEASE_GAP_S = 15 * 60

-- The remote output folder of a run (outside its worktree, so a retry's --resume still finds the first attempt's logs).
function SimSweep.remoteOutOf(runId: string): string
	return `{SimSweep.RUN_DIR}/{word(runId)}.out`
end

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
		'if ! flock -n 9; then echo "sim_sweep: waiting for another sweep (VM-wide lock)"; flock 9; fi',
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

-- The lease control script (run as `sim`: `bash <script> lease|mark|unmark|release`). Lease writes and the release
-- listing take a lock on LEASE_DIR so two runs' releases see each other. `release` drops this run's lease, worktree,
-- output and /tmp files, then prints one `lease <id> <age s> <recorded pid, 0 = none> <pid alive 0|1>` line per OTHER lease, `marker 0|1` and
-- `end` (parsed by SimSweep.parseRelease; SimSweep.stopDecision decides).
function SimSweep.ctlScript(runId: string): string
	local id = word(runId)
	local dir = SimSweep.LEASE_DIR
	return table.concat({
		"#!/bin/bash",
		"# T-105 sim VM lease control (written by tools/sim_sweep; safe to delete)",
		`mkdir -p {dir} {SimSweep.RUN_DIR} || exit 3`,
		`exec 8>{dir}/.lease.lock`,
		"flock 8",
		`LEASE={dir}/{id}`,
		'case "$1" in',
		"  lease)",
		"    # take or refresh (R-081): a running script's PID is kept (just touched); otherwise PID 0 = between steps",
		'    pid=$(head -n 1 "$LEASE" 2>/dev/null)',
		'    if [ -n "$pid" ] && [ "$pid" -gt 0 ] 2>/dev/null && kill -0 "$pid" 2>/dev/null; then touch "$LEASE"; else echo 0 > "$LEASE"; fi ;;',
		`  mark) touch {SimSweep.MARKER} ;;`,
		`  unmark) rm -f {SimSweep.MARKER} ;;`,
		"  release)",
		'    rm -f "$LEASE"',
		`    rm -rf {SimSweep.RUN_DIR}/{id} {SimSweep.RUN_DIR}/{id}.out /tmp/sweep-*{id}*`,
		`    git -C {SimSweep.REMOTE_DIR} worktree prune >/dev/null 2>&1`,
		"    now=$(date +%s)",
		`    for f in {dir}/*; do`,
		'      [ -f "$f" ] || continue',
		'      pid=$(head -n 1 "$f" 2>/dev/null)',
		"      alive=0",
		'      if [ -n "$pid" ] && [ "$pid" -gt 0 ] 2>/dev/null; then',
		'        if kill -0 "$pid" 2>/dev/null; then alive=1; fi',
		"      else",
		"        pid=0",
		"      fi",
		'      echo "lease $(basename "$f") $((now - $(stat -c %Y "$f"))) $pid $alive"',
		"    done",
		`    if [ -e {SimSweep.MARKER} ]; then echo "marker 1"; else echo "marker 0"; fi`,
		'    echo "end" ;;',
		'  *) echo "usage: lease|mark|unmark|release"; exit 2 ;;',
		"esac",
		"",
	}, "\n")
end

export type Lease = { id: string, age: number, pid: number, alive: boolean } -- pid 0 = none recorded
export type ReleaseInfo = { leases: { Lease }, marker: boolean }

-- The `release` output (ssh noise around it is ignored); nil if it never got to `end` (cut off / failed).
function SimSweep.parseRelease(text: string): ReleaseInfo?
	local info: ReleaseInfo = { leases = {}, marker = false }
	local ended = false
	for line in string.gmatch(text, "[^\r\n]+") do
		local id, age, pid, alive = string.match(line, "^lease%s+(%S+)%s+(%-?%d+)%s+(%d+)%s+([01])%s*$")
		if id then
			table.insert(info.leases, {
				id = id,
				age = tonumber(age) :: number,
				pid = tonumber(pid) :: number,
				alive = alive == "1",
			})
		elseif string.match(line, "^marker%s+1%s*$") then
			info.marker = true
		elseif string.match(line, "^end%s*$") then
			ended = true
		end
	end
	return if ended then info else nil
end

-- R-081: a recorded PID decides alone (alive = live at any age; dead = that script died without clearing it, so not
-- live at any age). No PID (between a run's remote steps, when no script runs) = live for LEASE_GAP_S after its last
-- write.
function SimSweep.leaseLive(l: Lease): boolean
	if l.pid ~= 0 then
		return l.alive
	end
	return l.age < SimSweep.LEASE_GAP_S
end

-- Stop the VM when this run leaves? Only when no other live lease exists, and only a VM a sweep started (the marker, or
-- this run itself). A VM the human started is never stopped. `info` nil = the VM could not be asked: fall back to
-- R-078 (stop only what this run started, so a dropped ssh can't leave credits burning).
function SimSweep.stopDecision(info: ReleaseInfo?, startedByMe: boolean): (boolean, string)
	if info == nil then
		return startedByMe,
			if startedByMe
				then "could not read the leases; this run started it"
				else "could not read the leases"
	end
	for _, l in info.leases do
		if SimSweep.leaseLive(l) then
			return false, `another sweep holds a live lease ({l.id})`
		end
	end
	if info.marker or startedByMe then
		return true, "last sweep out, and a sweep started it"
	end
	return false, "it was started by hand"
end

-- The VM lifecycle (R-078), with gcloud / waiting / the clock / printing injected so the rows can stub them.
export type Runner = {
	gcloud: ({ string }) -> (boolean, string),
	wait: (number) -> (),
	now: () -> number, -- ms
	log: (string) -> (),
	-- T-105: run the lease control script on the VM (`lease` / `mark` / `unmark` / `release`); nil = no leases (R-078
	-- behaviour: stop exactly what this run started).
	ctl: ((string) -> (boolean, string))?,
}

export type VmCtx = { started: boolean } -- `started`: this sweep started the VM (so it stops it)

function SimSweep.vmStatus(r: Runner, host: string, zone: string): string
	local ok, out =
		r.gcloud({ "compute", "instances", "describe", host, "--zone", zone, "--format=value(status)" })
	return if ok then (string.gsub(out, "%s+", "")) else "UNKNOWN"
end

-- Start the VM, retrying with backoff for up to 10 min (Spot capacity can be short); once RUNNING, wait up to 3 min
-- for sshd (RUNNING comes before a login works). Marks ctx.started before the first start command, so a start that
-- succeeds after a failed status poll is still stopped. Returns whether it is RUNNING.
function SimSweep.startVm(r: Runner, ctx: VmCtx, host: string, zone: string): boolean
	ctx.started = true
	local t0 = r.now()
	local wait = 10
	while r.now() - t0 < 600000 do
		r.log(`sim_sweep: starting {host}`)
		r.gcloud({ "compute", "instances", "start", host, "--zone", zone, "--quiet" })
		if SimSweep.vmStatus(r, host, zone) == "RUNNING" then
			local t1 = r.now()
			while r.now() - t1 < 180000 do
				if r.gcloud({ "compute", "ssh", host, "--zone", zone, "--quiet", "--command", "true" }) then
					break
				end
				r.wait(10)
			end
			if r.ctl then
				r.ctl("mark") -- a sweep started it: the last sweep out stops it
			end
			return true
		end
		r.wait(wait)
		wait = math.min(wait * 2, 120)
	end
	return false
end

-- Run `body` with the VM up. `noVm(reason)` runs instead when it isn't RUNNING and may not / could not be started.
-- T-105: once the VM is up this run takes a lease; on EVERY exit (a result, an early return, an error) it releases it
-- and stops the VM only if SimSweep.stopDecision says so (no other live lease, and a sweep started it); with noStop a
-- loud reminder is printed instead. Then the result is returned or the error re-raised.
function SimSweep.withVm<T>(
	r: Runner,
	host: string,
	zone: string,
	allowStart: boolean,
	noStop: boolean,
	body: (VmCtx) -> T,
	noVm: (string) -> T
): T
	local ctx: VmCtx = { started = false }
	local up = false
	local ok, result = pcall(function(): T
		local status = SimSweep.vmStatus(r, host, zone)
		if status ~= "RUNNING" then
			if not allowStart then
				return noVm(`{host} is {status} and .simhost does not say allow_start=true`)
			end
			if not SimSweep.startVm(r, ctx, host, zone) then
				return noVm(`{host} did not start in 10 min`)
			end
		end
		up = true
		if r.ctl then
			r.ctl("lease")
		end
		return body(ctx)
	end)
	if up or ctx.started then
		local stop, why
		local ctl = r.ctl
		if up and ctl then
			local okc, out = ctl("release")
			stop, why = SimSweep.stopDecision(if okc then SimSweep.parseRelease(out) else nil, ctx.started)
		else
			stop, why =
				ctx.started, if ctx.started then "this run started it" else "this run did not start it"
		end
		if not stop then
			r.log(`sim_sweep: leaving {host} running: {why}`)
		elseif noStop then
			r.log(`sim_sweep: !!! {host} is STILL RUNNING (--no-stop) and billing credits: stop it with`)
			r.log(`sim_sweep: !!!   gcloud compute instances stop {host} --zone {zone}`)
		else
			if up and ctl then
				ctl("unmark")
			end
			r.log(`sim_sweep: stopping {host} ({why})`)
			r.gcloud({ "compute", "instances", "stop", host, "--zone", zone, "--quiet" })
		end
	end
	if not ok then
		error(result, 0)
	end
	return result :: T
end

return SimSweep
