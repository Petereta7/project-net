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

-- The remote sweep as a bash script (uploaded to /tmp and run as the `sim` user, so nothing goes through cmd / ssh
-- quoting). Checks out the exact commit (detached), installs the tools, runs this same sweep with every vCPU into
-- `remoteOut`, then packs it into /tmp/<tar> (readable by the ssh user, who copies it back with scp). A failed sweep
-- still packs what it made (the caller resumes the rest). The checkout goes back to main on exit, so the boot script's
-- pull keeps working.
function SimSweep.remoteScript(
	sha: string,
	o: Options,
	remoteOut: string,
	tar: string,
	params: string?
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
	return table.concat({
		"#!/bin/bash",
		"# T-095 remote sweep (written by tools/sim_sweep; safe to delete)",
		'export PATH="$HOME/.rokit/bin:$PATH"',
		`cd {SimSweep.REMOTE_DIR} || exit 3`,
		"trap 'git checkout -q main' EXIT",
		"git fetch -q origin || exit 4",
		`git checkout -q --detach {sha} || exit 5`,
		"rokit install --no-trust-check >/dev/null || exit 6",
		`mkdir -p {word(remoteOut)}`,
		table.concat(sweep, " "),
		"code=$?",
		`tar czf /tmp/{word(tar)} -C {word(remoteOut)} . && chmod 644 /tmp/{word(tar)}`,
		"exit $code",
		"",
	}, "\n")
end

-- The VM lifecycle (R-078), with gcloud / waiting / the clock / printing injected so the rows can stub them.
export type Runner = {
	gcloud: ({ string }) -> (boolean, string),
	wait: (number) -> (),
	now: () -> number, -- ms
	log: (string) -> (),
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
			return true
		end
		r.wait(wait)
		wait = math.min(wait * 2, 120)
	end
	return false
end

-- Run `body` with the VM up. `noVm(reason)` runs instead when it isn't RUNNING and may not / could not be started.
-- On EVERY exit (a result, an early return, an error) a VM this call started is stopped (or, with noStop, a loud
-- reminder that it is still running is printed); then the result is returned or the error re-raised.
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
		return body(ctx)
	end)
	if ctx.started then
		if noStop then
			r.log(`sim_sweep: !!! {host} is STILL RUNNING (--no-stop) and billing credits: stop it with`)
			r.log(`sim_sweep: !!!   gcloud compute instances stop {host} --zone {zone}`)
		else
			r.log(`sim_sweep: stopping {host} (this run started it)`)
			r.gcloud({ "compute", "instances", "stop", host, "--zone", zone, "--quiet" })
		end
	end
	if not ok then
		error(result, 0)
	end
	return result :: T
end

return SimSweep
