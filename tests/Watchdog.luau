--!strict
-- T-190: the pure half of the coder-loop watchdog (tools/coder_watchdog, wrappers tools/coder-watchdog.ps1 / .sh).
--
-- Each lane's loop (tools/coder-loop.ps1 / .sh) keeps a heartbeat file `.cache/heartbeat-<lane>` in its own clone,
-- `key=value` lines, rewritten every iteration and every ~30 s of every wait:
--   lane=C  pid=<loop pid>  dir=<clone root>  time=<unix s of the write>
--   state=start | run | sleep | exit     (exit = the loop ended by itself: STOP, Ctrl+C, MaxIter, lane moved)
--   until=<unix s>                       (sleep: the declared end of the wait)
--   claudeStart=<unix s>  jobPid=<pid>   (run: when this claude call started; the PID of the process tree hosting it)
--   failSig=<text>  failRun=<n>          (the last error iteration's failure signature and how many in a row had it)
--
-- Every 2 min the watchdog reads it and decides, per lane (decide below, with an injected clock):
--   none        no heartbeat (lane never ran here), coord/STOP, lane moved to another computer, clean exit, alive
--   kill_claude one claude call running longer than StuckCall (60 min): kill that tree; the loop backs off and goes on
--   restart     loop process gone, or its heartbeat older than Stale (20 min) outside a declared wait: start it again
--               (an alive-but-stale loop is killed first); at most RestartCap (3) per hour per lane
--   alert       the same alertable failure FailAlertRun (5) times in a row, or the restart cap reached: a HUMAN.md line +
--               a toast, once per key per AlertRepeat (6 h); no restart while it holds
-- Usage-limit / rate-limit failures are not alertable: the loop's own backoff already waits them out.

local Watchdog = {}

Watchdog.TickSeconds = 120
Watchdog.Stale = 20 * 60
Watchdog.StuckCall = 60 * 60
Watchdog.RestartCap = 3
Watchdog.RestartWindow = 60 * 60
Watchdog.FailAlertRun = 5
Watchdog.AlertRepeat = 6 * 60 * 60
Watchdog.SigMax = 100

Watchdog.LANES = { "A", "B", "C" }

export type Beat = {
	lane: string?,
	pid: number?,
	dir: string?,
	time: number,
	state: string,
	untilTime: number?,
	claudeStart: number?,
	jobPid: number?,
	failSig: string?,
	failRun: number,
}

local function trim(s: string): string
	return (string.gsub(s, "^%s+", ""):gsub("%s+$", ""))
end

local STATES = { start = true, run = true, sleep = true, exit = true }

-- nil when the text has no valid `time` + `state` (a half-written or foreign file reads as "no heartbeat").
function Watchdog.parseBeat(text: string?): Beat?
	if text == nil then
		return nil
	end
	local kv: { [string]: string } = {}
	for line in string.gmatch(text, "[^\r\n]+") do
		local k, v = string.match(line, "^%s*([%a]+)=(.*)$")
		if k and v then
			kv[k] = trim(v)
		end
	end
	local function num(key: string): number?
		local v = kv[key]
		if v == nil or not string.match(v, "^%d+$") then
			return nil
		end
		return tonumber(v)
	end
	local time = num("time")
	local state = kv.state
	if time == nil or state == nil or not STATES[state] then
		return nil
	end
	local sig = kv.failSig
	return {
		lane = kv.lane,
		pid = num("pid"),
		dir = kv.dir,
		time = time,
		state = state,
		untilTime = num("until"),
		claudeStart = num("claudeStart"),
		jobPid = num("jobPid"),
		failSig = if sig and sig ~= "" then sig else nil,
		failRun = num("failRun") or 0,
	}
end

local NOT_ALERTABLE = { "usage limit", "rate limit", "rate_limit", "overloaded", "max turns", "max_turns" }

-- The failure signature of one error iteration's output: the first line naming an error / login / network problem (or
-- the first non-empty line), lower case, digits -> '#', runs of spaces folded, at most SigMax characters. The same
-- cause gives the same signature across iterations (times, PIDs and counts drop out).
function Watchdog.failureSig(output: string?): string
	local first: string? = nil
	local hit: string? = nil
	local text = string.gsub(output or "", "^\239\187\191", "") -- a UTF-8 BOM (Windows PowerShell 5.1 writes one)
	for line in string.gmatch(text, "[^\r\n]+") do
		local l = string.lower(trim(line))
		if l ~= "" then
			first = first or l
			if
				hit == nil
				and (
					string.find(l, "error", 1, true)
					or string.find(l, "login", 1, true)
					or string.find(l, "log in", 1, true)
					or string.find(l, "auth", 1, true)
					or string.find(l, "limit", 1, true)
					or string.find(l, "not recognized", 1, true)
					or string.find(l, "not found", 1, true)
					or string.find(l, "failed", 1, true)
					or string.find(l, "overloaded", 1, true)
				)
			then
				hit = l
			end
		end
	end
	local s = hit or first
	if s == nil then
		return "empty output"
	end
	s = string.gsub(s, "%d+", "#")
	s = string.gsub(s, "%s+", " ")
	if #s > Watchdog.SigMax then
		s = string.sub(s, 1, Watchdog.SigMax)
	end
	return s
end

-- Usage / rate limits back off inside the loop and clear by themselves; everything else repeating 5 times needs a human.
function Watchdog.alertable(sig: string?): boolean
	if sig == nil or sig == "" then
		return false
	end
	for _, p in NOT_ALERTABLE do
		if string.find(sig, p, 1, true) then
			return false
		end
	end
	return true
end

export type Memory = {
	restarts: { number }, -- unix times of this lane's restarts (pruned to RestartWindow)
	alertedAt: { [string]: number }, -- alert key -> last alert time
	killedClaude: number?, -- claudeStart of the call already killed (killed once)
}

function Watchdog.newMemory(): Memory
	return { restarts = {}, alertedAt = {}, killedClaude = nil }
end

export type Input = {
	now: number,
	beat: Beat?,
	loopAlive: boolean, -- the heartbeat's pid is a live loop process (PowerShell / the shell)
	stop: boolean, -- coord/STOP exists
	movedTo: string?, -- coord/hosts/<lane> names another computer
}

export type Action = {
	kind: "kill_claude" | "restart" | "alert",
	killLoop: boolean?, -- restart: the old loop is alive (stale heartbeat) and must go first
	killJob: number?, -- restart / kill_claude: the claude job tree's PID to kill (if still there)
	key: string?, -- alert: the dedupe key
	message: string?, -- alert: the HUMAN.md / toast text
}

export type Decision = { reason: string, actions: { Action } }

local function recentRestarts(mem: Memory, now: number): number
	local n = 0
	for _, t in mem.restarts do
		if now - t < Watchdog.RestartWindow then
			n += 1
		end
	end
	return n
end

local function mayAlert(mem: Memory, key: string, now: number): boolean
	local last = mem.alertedAt[key]
	return last == nil or now - last >= Watchdog.AlertRepeat
end

-- Is the heartbeat stale? Older than Stale, unless the loop declared a wait that has not ended yet.
function Watchdog.stale(beat: Beat, now: number): boolean
	if beat.state == "sleep" and beat.untilTime ~= nil and now < beat.untilTime then
		return false
	end
	return now - beat.time > Watchdog.Stale
end

-- The decision for one lane on one tick. Pure: `mem` is read only; the caller applies it with Watchdog.remember.
function Watchdog.decide(lane: string, input: Input, mem: Memory): Decision
	local beat = input.beat
	local now = input.now
	if beat == nil then
		return { reason = "no heartbeat (lane not run here)", actions = {} }
	end
	if input.stop then
		return { reason = "coord/STOP", actions = {} }
	end
	if input.movedTo ~= nil then
		return { reason = `lane moved to {input.movedTo}`, actions = {} }
	end
	if beat.state == "exit" and not input.loopAlive then
		return { reason = "loop exited by itself", actions = {} }
	end

	local actions: { Action } = {}
	local failing = beat.failRun >= Watchdog.FailAlertRun and Watchdog.alertable(beat.failSig)
	if failing then
		local key = `fail:{beat.failSig}`
		if mayAlert(mem, key, now) then
			table.insert(actions, {
				kind = "alert",
				key = key,
				message = `Coder {lane}: the same failure {beat.failRun} times in a row: "{beat.failSig}". `
					.. "The watchdog stopped restarting it; fix the cause (e.g. log in again with `claude`), then restart the launcher.",
			})
		end
	end

	local isStale = Watchdog.stale(beat, now)
	if input.loopAlive and not isStale then
		if
			beat.state == "run"
			and beat.claudeStart ~= nil
			and now - beat.claudeStart > Watchdog.StuckCall
			and mem.killedClaude ~= beat.claudeStart
		then
			table.insert(actions, { kind = "kill_claude", killJob = beat.jobPid })
			return {
				reason = `claude call running {math.floor((now - beat.claudeStart) / 60)} min`,
				actions = actions,
			}
		end
		return { reason = if failing then "alive, failing" else "alive", actions = actions }
	end

	local why = if input.loopAlive then "heartbeat stale" else "loop process gone"
	if failing then
		return { reason = `{why}; held: same failure x{beat.failRun}`, actions = actions }
	end
	if recentRestarts(mem, now) >= Watchdog.RestartCap then
		if mayAlert(mem, "cap", now) then
			table.insert(actions, {
				kind = "alert",
				key = "cap",
				message = `Coder {lane}: restarted {Watchdog.RestartCap} times in the last hour and still dying ({why}). `
					.. "The watchdog stopped restarting it; check its window / coord/coder/loop log, then restart the launcher.",
			})
		end
		return { reason = `{why}; held: restart cap`, actions = actions }
	end
	table.insert(actions, {
		kind = "restart",
		killLoop = input.loopAlive,
		killJob = if beat.state == "run" then beat.jobPid else nil,
	})
	return { reason = why, actions = actions }
end

-- Applies the decision's done actions to the memory (restart times, alert times, the killed call).
function Watchdog.remember(mem: Memory, decision: Decision, beat: Beat?, now: number)
	local kept = {}
	for _, t in mem.restarts do
		if now - t < Watchdog.RestartWindow then
			table.insert(kept, t)
		end
	end
	mem.restarts = kept
	for _, a in decision.actions do
		if a.kind == "restart" then
			table.insert(mem.restarts, now)
		elseif a.kind == "alert" and a.key then
			mem.alertedAt[a.key] = now
		elseif a.kind == "kill_claude" and beat then
			mem.killedClaude = beat.claudeStart
		end
	end
end

-- The HUMAN.md line for an alert, under "## Needs human action".
function Watchdog.humanLine(message: string, time: string): string
	return `- [ ] (T-190 / coder watchdog, {time}) {message}`
end

-- `text` (HUMAN.md) with `line` added at the end of the "## Needs human action" section (or the end of the file).
function Watchdog.insertHumanLine(text: string, line: string): string
	local lines = string.split(text, "\n")
	local start: number? = nil
	for i, l in lines do
		if string.match(l, "^## Needs human action") then
			start = i
			break
		end
	end
	if start == nil then
		local sep = if text == "" or string.sub(text, -1) == "\n" then "" else "\n"
		return text .. sep .. line .. "\n"
	end
	local last = start
	for i = start + 1, #lines do
		if string.match(lines[i], "^## ") then
			break
		end
		if lines[i] ~= "" then
			last = i
		end
	end
	table.insert(lines, last + 1, line)
	return table.concat(lines, "\n")
end

return Watchdog
