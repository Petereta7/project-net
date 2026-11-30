--!strict
-- T-105 / T-119 (tool helper, not shipped): the shared sim VM's lease / lifecycle half, split out of tests/SimSweep so
-- tools/check_all --host can use it without loading the match simulation (Config, bots). tests/SimSweep re-exports
-- every name here; tests/SimSweep.spec and tests/CheckHost.spec cover it.

local SimVm = {}

SimVm.REMOTE_DIR = "/home/sim/project-net" -- the VM layout (TASKS T-095 item 5)

-- .simhost (git-ignored): KEY=value lines.
function SimVm.parseSimhost(text: string): { [string]: string }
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
function SimVm.word(s: string): string
	assert(string.match(s, "^[%w%._/=%-]+$"), `SimVm: unsafe character in remote argument {s}`)
	return s
end

-- T-105 part 2: the VM is shared by every coder's sweeps. Each run has an id (`runId`, a plain word); its lease is
-- LEASE_DIR/<runId>, its git worktree RUN_DIR/<runId> and its remote output RUN_DIR/<runId>.out.
SimVm.LEASE_DIR = "/home/sim/leases"
SimVm.RUN_DIR = "/home/sim/runs"
SimVm.MARKER = "/home/sim/leases/.sweep-started" -- a sweep started this VM (so the last sweep out stops it)
-- T-119: a `check_all --host` run waiting for the VM-wide lock writes <prefix><runId> = its PID; queued sweeps let it
-- go first. A dot file, so the ctl `release` listing (`leases/*`) never counts it as a lease.
SimVm.CHECK_WAIT_PREFIX = "/home/sim/leases/.check-wait-"
-- R-081: a lease with no recorded PID (PID 0: between a run's remote steps, e.g. a retry wait or the scp back) stays live
-- this long after its last write. A local wait longer than this refreshes the lease (`lease` over ssh).
SimVm.LEASE_GAP_S = 15 * 60

-- The remote output folder of a run (outside its worktree, so a retry's --resume still finds the first attempt's logs).
function SimVm.remoteOutOf(runId: string): string
	return `{SimVm.RUN_DIR}/{SimVm.word(runId)}.out`
end

-- The lease control script (run as `sim`: `bash <script> lease|mark|unmark|release`). Lease writes and the release
-- listing take a lock on LEASE_DIR so two runs' releases see each other. `release` drops this run's lease, worktree,
-- output and /tmp files, then prints one `lease <id> <age s> <recorded pid, 0 = none> <pid alive 0|1>` line per OTHER lease, `marker 0|1` and
-- `end` (parsed by SimVm.parseRelease; SimVm.stopDecision decides).
function SimVm.ctlScript(runId: string): string
	local id = SimVm.word(runId)
	local dir = SimVm.LEASE_DIR
	return table.concat({
		"#!/bin/bash",
		"# T-105 sim VM lease control (written by tools/sim_sweep / check_all --host; safe to delete)",
		`mkdir -p {dir} {SimVm.RUN_DIR} || exit 3`,
		`exec 8>{dir}/.lease.lock`,
		"flock 8",
		`LEASE={dir}/{id}`,
		'case "$1" in',
		"  lease)",
		"    # take or refresh (R-081): a running script's PID is kept (just touched); otherwise PID 0 = between steps",
		'    pid=$(head -n 1 "$LEASE" 2>/dev/null)',
		'    if [ -n "$pid" ] && [ "$pid" -gt 0 ] 2>/dev/null && kill -0 "$pid" 2>/dev/null; then touch "$LEASE"; else echo 0 > "$LEASE"; fi ;;',
		`  mark) touch {SimVm.MARKER} ;;`,
		`  unmark) rm -f {SimVm.MARKER} ;;`,
		"  release)",
		'    rm -f "$LEASE"',
		`    rm -rf {SimVm.RUN_DIR}/{id} {SimVm.RUN_DIR}/{id}.out /tmp/sweep-*{id}*`,
		`    git -C {SimVm.REMOTE_DIR} worktree prune >/dev/null 2>&1`,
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
		`    if [ -e {SimVm.MARKER} ]; then echo "marker 1"; else echo "marker 0"; fi`,
		'    echo "end" ;;',
		'  *) echo "usage: lease|mark|unmark|release"; exit 2 ;;',
		"esac",
		"",
	}, "\n")
end

export type Lease = { id: string, age: number, pid: number, alive: boolean } -- pid 0 = none recorded
export type ReleaseInfo = { leases: { Lease }, marker: boolean }

-- The `release` output (ssh noise around it is ignored); nil if it never got to `end` (cut off / failed).
function SimVm.parseRelease(text: string): ReleaseInfo?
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
function SimVm.leaseLive(l: Lease): boolean
	if l.pid ~= 0 then
		return l.alive
	end
	return l.age < SimVm.LEASE_GAP_S
end

-- Stop the VM when this run leaves? Only when no other live lease exists, and only a VM a sweep started (the marker, or
-- this run itself). A VM the human started is never stopped. `info` nil = the VM could not be asked: fall back to
-- R-078 (stop only what this run started, so a dropped ssh can't leave credits burning).
function SimVm.stopDecision(info: ReleaseInfo?, startedByMe: boolean): (boolean, string)
	if info == nil then
		return startedByMe,
			if startedByMe
				then "could not read the leases; this run started it"
				else "could not read the leases"
	end
	for _, l in info.leases do
		if SimVm.leaseLive(l) then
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

function SimVm.vmStatus(r: Runner, host: string, zone: string): string
	local ok, out =
		r.gcloud({ "compute", "instances", "describe", host, "--zone", zone, "--format=value(status)" })
	return if ok then (string.gsub(out, "%s+", "")) else "UNKNOWN"
end

-- Start the VM, retrying with backoff for up to 10 min (Spot capacity can be short); once RUNNING, wait up to 3 min
-- for sshd (RUNNING comes before a login works). Marks ctx.started before the first start command, so a start that
-- succeeds after a failed status poll is still stopped. Returns whether it is RUNNING.
function SimVm.startVm(r: Runner, ctx: VmCtx, host: string, zone: string): boolean
	ctx.started = true
	local t0 = r.now()
	local wait = 10
	while r.now() - t0 < 600000 do
		r.log(`sim_sweep: starting {host}`)
		r.gcloud({ "compute", "instances", "start", host, "--zone", zone, "--quiet" })
		if SimVm.vmStatus(r, host, zone) == "RUNNING" then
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
-- and stops the VM only if SimVm.stopDecision says so (no other live lease, and a sweep started it); with noStop a
-- loud reminder is printed instead. Then the result is returned or the error re-raised.
function SimVm.withVm<T>(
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
		local status = SimVm.vmStatus(r, host, zone)
		if status ~= "RUNNING" then
			if not allowStart then
				return noVm(`{host} is {status} and .simhost does not say allow_start=true`)
			end
			if not SimVm.startVm(r, ctx, host, zone) then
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
			stop, why = SimVm.stopDecision(if okc then SimVm.parseRelease(out) else nil, ctx.started)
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

return SimVm
