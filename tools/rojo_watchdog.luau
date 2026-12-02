--!strict
-- T-145: Rojo serve watchdog, safe to run every iteration (tests/RojoHeal.decide):
--   ok    something listens on 127.0.0.1:34872 -> keep it (never stopped or restarted: Studio's plugin would drop)
--   wait  no listener, but the keepalive (tools/rojo-keepalive.ps1, lock logs/rojo-keepalive.lock) is alive -> it brings
--         Rojo back within ~2-4 s; wait up to 10 s and report
--   start no listener, no live keepalive -> tools/rojo-ensure.ps1, which starts the keepalive detached (WMI, outside
--         this shell's job object) and waits for Rojo to answer. One keepalive only (its lock file).
-- Rojo's output and exits go to logs/rojo.log (the keepalive's log). Usage: lune run tools/rojo_watchdog
-- Windows wrapper (Task Scheduler at logon, the human's choice): tools/rojo_watchdog.ps1
local fs = require("@lune/fs")
local process = require("@lune/process")
local task = require("@lune/task")
local RojoHeal = require("../tests/RojoHeal")

local LOCK = "logs/rojo-keepalive.lock"

local function readFile(path: string): string?
	local ok, content = pcall(fs.readFile, path)
	return if ok then content else nil
end

local function out(program: string, args: { string }): string
	local ok, res = pcall(process.exec, program, args)
	return if ok and res.ok then res.stdout else ""
end

local function state(): (RojoHeal.Action, number?, number?)
	local listener = RojoHeal.listenerPid(out("netstat", { "-ano", "-p", "TCP" }), RojoHeal.PORT)
	local lockPid = RojoHeal.lockPid(readFile(LOCK))
	local live = false
	if lockPid ~= nil then
		live = RojoHeal.keepaliveAlive(
			out("tasklist", { "/FI", `PID eq {lockPid}`, "/FO", "CSV", "/NH" }),
			lockPid
		)
	end
	return RojoHeal.decide(listener, live), listener, if live then lockPid else nil
end

local action, listener, keeper = state()
if action == "ok" then
	print(
		`rojo_watchdog: ok - PID {listener} listens on {RojoHeal.PORT}`
			.. (if keeper then ` (keepalive {keeper})` else "")
	)
	process.exit(0)
elseif action == "start" then
	print(`rojo_watchdog: nothing listens and no keepalive - starting it ({RojoHeal.ENSURE_SCRIPT})`)
	local res = process.exec("powershell", {
		"-NoProfile",
		"-ExecutionPolicy",
		"Bypass",
		"-File",
		RojoHeal.ENSURE_SCRIPT,
		"-Port",
		tostring(RojoHeal.PORT),
	})
	print(res.stdout)
	if not res.ok then
		-- R-179: PowerShell reports a bad -File path (and any other failure) on stderr only
		print(`rojo_watchdog: rojo-ensure exited {res.code}: {res.stderr}`)
	end
else
	print(`rojo_watchdog: nothing listens yet, keepalive {keeper} is restarting Rojo - waiting`)
end
for _ = 1, 20 do
	local a, l = state()
	if a == "ok" then
		print(`rojo_watchdog: ok - PID {l} listens on {RojoHeal.PORT}`)
		process.exit(0)
	end
	task.wait(0.5)
end
print(`rojo_watchdog: still nothing on {RojoHeal.PORT} - see logs/rojo.log`)
process.exit(1)
