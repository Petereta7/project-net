--!strict
-- T-190: coder-loop watchdog. One per computer; started detached by the launchers (tools/start.ps1, tools/start-b.ps1)
-- through tools/coder-watchdog.ps1 (Windows) or tools/coder-watchdog.sh. The decisions are tests/Watchdog (pure,
-- table-tested); this file only reads the world and acts.
--
--   lune run tools/coder_watchdog run [opts]    every --tick s (120): each lane with a heartbeat on this computer ->
--                                               restart / kill a stuck claude / alert (see tests/Watchdog)
--   lune run tools/coder_watchdog once [opts]   one tick, then exit (add --dry to only print the decisions)
--   lune run tools/coder_watchdog sig <file>    the failure signature of one error iteration's output (the loops call it)
-- opts: --dry (decide + log, do nothing)  --tick <s>  --stale <s>  --stuck <s>  --loop-args "<args>" (the last four
-- for dry runs only; --loop-args is added to every restart, e.g. "-DryRun -FakeClaude 600 -Beat .cache/heartbeat-C")
--
-- Lanes: the clones next to this one (<parent>/project-net, -b, -c) and this clone; a lane is watched only where its
-- `.cache/heartbeat-<lane>` exists (a lane never started on this computer is never started by the watchdog).
-- Log: logs/coder-watchdog.log (git-ignored). Memory (restart times, alerts): .cache/coder-watchdog.json.
-- One watchdog per clone: .cache/coder-watchdog.lock holds the time of its last tick; a second one exits while it is fresh.
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local task = require("@lune/task")
local LaneHost = require("../tests/LaneHost")
local RojoHeal = require("../tests/RojoHeal")
local Watchdog = require("../tests/Watchdog")

local WINDOWS = process.os == "windows"
local SEP = if WINDOWS then "\\" else "/"
local LOG = "logs/coder-watchdog.log"
local LOCK = ".cache/coder-watchdog.lock"
local MEMORY = ".cache/coder-watchdog.json"
local FETCH_EVERY = 10 * 60

local function readFile(path: string): string?
	local ok, content = pcall(fs.readFile, path)
	return if ok then content else nil
end

local function exec(program: string, args: { string }, cwd: string?): (boolean, string)
	local ok, res = pcall(process.exec, program, args, if cwd then { cwd = cwd } else nil)
	if not ok then
		return false, tostring(res)
	end
	return res.ok, res.stdout .. res.stderr
end

local function stamp(): string
	return os.date("%Y-%m-%d %H:%M:%S") :: string
end

local function log(line: string)
	local text = `[{stamp()}] {line}`
	print(text)
	pcall(fs.writeDir, "logs")
	local old = readFile(LOG) or ""
	pcall(fs.writeFile, LOG, old .. text .. "\n")
end

local args = process.args
local mode = args[1]

if mode == "sig" then
	print(Watchdog.failureSig(if args[2] then readFile(args[2]) else nil))
	process.exit(0)
end
if mode ~= "run" and mode ~= "once" then
	print(
		"usage: lune run tools/coder_watchdog run|once [--dry] [--tick s] [--stale s] [--stuck s] | sig <file>"
	)
	process.exit(2)
end

local dry = false
local tick = Watchdog.TickSeconds
local loopArgs: { string } = {}
do
	local i = 2
	while i <= #args do
		local a = args[i]
		local v = tonumber(args[i + 1] or "")
		if a == "--dry" then
			dry = true
		elseif a == "--tick" and v then
			tick = v
			i += 1
		elseif a == "--stale" and v then
			Watchdog.Stale = v
			i += 1
		elseif a == "--stuck" and v then
			Watchdog.StuckCall = v
			i += 1
		elseif a == "--loop-args" and args[i + 1] then
			for w in string.gmatch(args[i + 1], "%S+") do
				table.insert(loopArgs, w)
			end
			i += 1
		else
			print(`coder_watchdog: unknown option {a}`)
			process.exit(2)
		end
		i += 1
	end
end

-- Single instance per clone (Lune has no own-PID call, so the lock is a fresh tick time).
if mode == "run" then
	local t = tonumber(string.match(readFile(LOCK) or "", "%d+") or "")
	if t and os.time() - t < 2 * tick + 30 then
		print(
			`coder_watchdog: another watchdog ticked {os.time() - t} s ago ({LOCK}) - not starting a second one.`
		)
		process.exit(0)
	end
end

local computer = process.env.COMPUTERNAME
if computer == nil or computer == "" then
	local ok, out = exec("hostname", {})
	computer = if ok then (string.gsub(out, "%s+", "")) else ""
end

-- Candidate clones: this one and its siblings.
local here = process.cwd
if string.sub(here, -1) == SEP then
	here = string.sub(here, 1, -2)
end
local parent = string.match(here, "^(.*)[/\\][^/\\]+$") or here
local dirs = { here }
for _, name in { "project-net", "project-net-b", "project-net-c" } do
	local d = parent .. SEP .. name
	if d ~= here and fs.isDir(d) then
		table.insert(dirs, d)
	end
end

local function laneDir(lane: string): (string?, Watchdog.Beat?)
	local bestDir, best = nil, nil
	for _, d in dirs do
		local b = Watchdog.parseBeat(readFile(`{d}{SEP}.cache{SEP}heartbeat-{lane}`))
		if b and (best == nil or b.time > best.time) then
			bestDir, best = d, b
		end
	end
	return bestDir, best
end

local function pidAlive(pid: number?): boolean
	if pid == nil then
		return false
	end
	if WINDOWS then
		local _, out = exec("tasklist", { "/FI", `PID eq {pid}`, "/FO", "CSV", "/NH" })
		return RojoHeal.keepaliveAlive(out, pid) -- a PowerShell process with that PID
	end
	local ok = exec("kill", { "-0", tostring(pid) })
	return ok
end

local function killTree(pid: number?)
	if pid == nil then
		return
	end
	if WINDOWS then
		exec("taskkill", { "/PID", tostring(pid), "/T", "/F" })
	else
		exec("pkill", { "-TERM", "-P", tostring(pid) })
		exec("kill", { "-TERM", tostring(pid) })
	end
end

local lastFetch: { [string]: number } = {}
local function movedTo(dir: string, lane: string): string?
	if (lastFetch[dir] or 0) + FETCH_EVERY <= os.time() then
		lastFetch[dir] = os.time()
		exec("git", { "-C", dir, "fetch", "-q", "origin" })
	end
	local ok, text = exec("git", { "-C", dir, "show", `origin/main:coord/hosts/{lane}` })
	if not ok then
		return nil
	end
	local d = LaneHost.decide(text, computer or "")
	return if d.move then d.other else nil
end

local function stopFile(dir: string): boolean
	return fs.isFile(`{dir}{SEP}coord{SEP}STOP`)
end

local function psQuote(s: string): string
	return "'" .. string.gsub(s, "'", "''") .. "'"
end

local function restart(dir: string, lane: string): boolean
	if WINDOWS then
		local script = `{dir}\\tools\\coder-loop.ps1`
		local extra = ""
		for _, w in loopArgs do
			extra ..= "," .. psQuote(w)
		end
		local cmd =
			`Start-Process powershell -WorkingDirectory {psQuote(dir)} -ArgumentList @('-NoProfile','-ExecutionPolicy','Bypass','-File',{psQuote(
				'"' .. script .. '"'
			)},'-Lane','{lane}'{extra})`
		local ok, out = exec("powershell", { "-NoProfile", "-Command", cmd })
		if not ok then
			log(`  restart failed: {out}`)
		end
		return ok
	end
	local ok, out = exec("sh", {
		"-c",
		`cd '{dir}' && LANE={lane} nohup ./tools/coder-loop.sh {table.concat(loopArgs, " ")} > /dev/null 2>&1 &`,
	})
	if not ok then
		log(`  restart failed: {out}`)
	end
	return ok
end

local function toast(message: string)
	if process.env.NET_WATCHDOG_NO_TOAST == "1" then -- dry runs on the human's PC: log instead of a dialog
		log("  (toast suppressed by NET_WATCHDOG_NO_TOAST)")
		return
	end
	if WINDOWS then
		-- double quotes would end the nested -Command argument of the MessageBox fallback
		local m = psQuote((string.gsub(message, '"', "'")))
		local cmd = "if (Get-Module -ListAvailable -Name BurntToast) { Import-Module BurntToast; "
			.. `New-BurntToastNotification -Text 'Project NET watchdog', {m} `
			.. "} elseif (Get-Command msg.exe -ErrorAction SilentlyContinue) { "
			.. `msg.exe * /TIME:0 {m} `
			.. "} "
			.. "else { Start-Process powershell -WindowStyle Hidden -ArgumentList @('-NoProfile','-Command',"
			.. psQuote(
				`Add-Type -AssemblyName System.Windows.Forms; [void][System.Windows.Forms.MessageBox]::Show({m}, 'Project NET watchdog')`
			)
			.. ") }"
		exec("powershell", { "-NoProfile", "-Command", cmd })
	else
		if not exec("notify-send", { "Project NET watchdog", message }) then
			exec(
				"osascript",
				{ "-e", `display notification "{(string.gsub(message, '"', "'"))}" with title "Project NET"` }
			)
		end
	end
end

-- The HUMAN.md line: committed and pushed only from a clean clone that has nothing unpushed and no claude running in
-- it; built on origin/main's HUMAN.md, 3 tries; a failed push undoes the local commit (the clone is left as found).
local function humanLine(dir: string, lane: string, busy: boolean, message: string)
	local line = Watchdog.humanLine(message, `{stamp()} local`)
	if busy then
		log(`  HUMAN.md line not committed (claude is running in {dir}); toast only`)
		return
	end
	for attempt = 1, 3 do
		local _, status = exec("git", { "-C", dir, "status", "--porcelain" })
		exec("git", { "-C", dir, "fetch", "-q", "origin" })
		local _, ahead = exec("git", { "-C", dir, "rev-list", "--count", "origin/main..HEAD" })
		local _, branch = exec("git", { "-C", dir, "rev-parse", "--abbrev-ref", "HEAD" })
		if
			string.match(status, "%S")
			or tonumber(string.match(ahead, "%d+") or "") ~= 0
			or not string.match(branch, "^main%s*$")
		then
			log(
				`  HUMAN.md line not committed ({dir} is not clean on main with nothing unpushed); toast only`
			)
			return
		end
		exec("git", { "-C", dir, "merge", "-q", "--ff-only", "origin/main" })
		local path = `{dir}{SEP}coord{SEP}HUMAN.md`
		fs.writeFile(path, Watchdog.insertHumanLine(readFile(path) or "", line))
		local ok = exec("git", {
			"-C",
			dir,
			"commit",
			"-q",
			"-m",
			`T-190 watchdog: Coder {lane} needs the human`,
			"--",
			"coord/HUMAN.md",
		})
		if ok and exec("git", { "-C", dir, "push", "-q", "origin", "HEAD:main" }) then
			log(`  HUMAN.md line pushed from {dir}`)
			return
		end
		if ok then
			exec("git", { "-C", dir, "reset", "-q", "--keep", "HEAD~1" }) -- only our own commit; --keep never drops other edits
		else
			exec("git", { "-C", dir, "checkout", "-q", "--", "coord/HUMAN.md" })
		end
		log(`  HUMAN.md push attempt {attempt} failed`)
		task.wait(5 * attempt)
	end
end

type Saved = { [string]: Watchdog.Memory }
local memory: Saved = {}
do
	local text = readFile(MEMORY)
	local ok, decoded = pcall(serde.decode, "json", text or "")
	if text and ok and type(decoded) == "table" then
		memory = decoded :: any
	end
	for _, lane in Watchdog.LANES do
		local m = memory[lane]
		if type(m) ~= "table" then
			memory[lane] = Watchdog.newMemory()
		else
			m.restarts = m.restarts or {}
			m.alertedAt = m.alertedAt or {}
		end
	end
end

local lastReason: { [string]: string } = {}

local function tickOnce()
	local now = os.time()
	for _, lane in Watchdog.LANES do
		local dir, beat = laneDir(lane)
		local input: Watchdog.Input = {
			now = now,
			beat = beat,
			loopAlive = beat ~= nil and pidAlive(beat.pid),
			stop = dir ~= nil and stopFile(dir),
			movedTo = if dir then movedTo(dir, lane) else nil,
		}
		local mem = memory[lane]
		local d = Watchdog.decide(lane, input, mem)
		if #d.actions > 0 or lastReason[lane] ~= d.reason then
			log(
				`lane {lane}: {d.reason}{if dir and beat then ` ({dir}, pid {beat.pid}, {beat.state})` else ""}`
			)
		end
		lastReason[lane] = d.reason
		for _, a in d.actions do
			if dry then
				log(`  (dry) would {a.kind}{if a.message then ": " .. a.message else ""}`)
			elseif a.kind == "kill_claude" then
				log(`  killing the stuck claude call (job PID {a.killJob})`)
				killTree(a.killJob)
			elseif a.kind == "restart" and dir and beat then
				if a.killLoop then
					log(`  killing the stale loop (PID {beat.pid})`)
					killTree(beat.pid)
				end
				if a.killJob and pidAlive(a.killJob) then
					log(`  killing its leftover claude job (PID {a.killJob})`)
					killTree(a.killJob)
				end
				log(`  restarting Coder {lane} in {dir} (restart {#mem.restarts + 1} this hour)`)
				restart(dir, lane)
			elseif a.kind == "alert" and a.message then
				log(`  ALERT: {a.message}`)
				toast(a.message)
				if dir then
					humanLine(
						dir,
						lane,
						beat ~= nil and beat.state == "run" and (input.loopAlive or pidAlive(beat.jobPid)),
						a.message
					)
				end
			end
		end
		if not dry then
			Watchdog.remember(mem, d, beat, now)
		end
	end
	if not dry then
		pcall(fs.writeDir, ".cache")
		pcall(fs.writeFile, MEMORY, serde.encode("json", memory, true))
	end
end

if mode == "once" then
	tickOnce()
	process.exit(0)
end

log(
	`coder_watchdog: watching {table.concat(dirs, ", ")} every {tick} s on {computer}{if dry
		then " (dry)"
		else ""}`
)
while true do
	pcall(fs.writeDir, ".cache")
	pcall(fs.writeFile, LOCK, tostring(os.time()))
	local ok, err = pcall(tickOnce)
	if not ok then
		log(`tick failed: {err}`)
	end
	task.wait(tick)
end
