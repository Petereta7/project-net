--!strict
-- T-145: Rojo self-heal (tests/RojoHeal): the sync stamp (make / parse / source / compare) and the watchdog's port +
-- lock decisions over fake `netstat -ano` / `tasklist` output; plus source rows that the stamp file stays git-ignored
-- and the watchdog never stops or restarts a Rojo.

local fs = require("@lune/fs")

local RojoHeal = require("./RojoHeal")
local expect = require("./expect")

local SHA = "9fe73e6a1b2c3d4e5f60718293a4b5c6d7e8f901"
local UTC = "20261201T221500Z"

local NETSTAT = table.concat({
	"",
	"Active Connections",
	"",
	"  Proto  Local Address          Foreign Address        State           PID",
	"  TCP    0.0.0.0:135            0.0.0.0:0              LISTENING       1204",
	"  TCP    127.0.0.1:348720       0.0.0.0:0              LISTENING       999",
	"  TCP    127.0.0.1:51006        127.0.0.1:34872        TIME_WAIT       0",
	"  TCP    127.0.0.1:51007        127.0.0.1:34872        ESTABLISHED     4242",
	"  TCP    127.0.0.1:34872        127.0.0.1:51009        TIME_WAIT       0", -- left behind by a Rojo that just died
	"  UDP    0.0.0.0:34872          *:*                                    77",
}, "\r\n")
local LISTEN = NETSTAT
	.. "\r\n  TCP    127.0.0.1:34872        0.0.0.0:0              LISTENING       35304\r\n"

return function(test)
	test("stamp: make / parse round-trip; bad shapes rejected", function()
		local s = RojoHeal.makeStamp(SHA, UTC)
		expect.equal(s, `{SHA}-{UTC}`)
		local p = RojoHeal.parseStamp(s)
		assert(p)
		expect.equal(p.sha, SHA)
		expect.equal(p.utc, UTC)
		expect.equal(
			RojoHeal.parseStamp(`9FE73E6-{UTC}`) and RojoHeal.parseStamp(`9FE73E6-{UTC}`).sha,
			"9fe73e6",
			"upper hex"
		)
		expect.equal(RojoHeal.parseStamp(`9fe73e-{UTC}`), nil, "6-char sha")
		expect.equal(RojoHeal.parseStamp(`{SHA}a-{UTC}`), nil, "41-char sha")
		expect.equal(RojoHeal.parseStamp(`xyz1234-{UTC}`), nil, "not hex")
		expect.equal(RojoHeal.parseStamp(`{SHA}-2026-12-01`), nil, "wrong time shape")
		expect.equal(RojoHeal.parseStamp(`{SHA}-{UTC} `), nil, "trailing space")
		expect.equal(RojoHeal.parseStamp(""), nil, "empty")
		expect.equal(pcall(RojoHeal.makeStamp, "nothex!", UTC), false, "makeStamp refuses a bad sha")
	end)

	test("stampSource / stampFromSource: round-trip, one return line, junk = nil", function()
		local s = RojoHeal.makeStamp(SHA, UTC)
		local src = RojoHeal.stampSource(s)
		expect.equal(RojoHeal.stampFromSource(src), s)
		expect.equal(select(2, string.gsub(src, "\n", "")), 2, "comment + return, LF endings")
		expect.equal(
			RojoHeal.stampFromSource(string.gsub(src, "\n", "\r\n")),
			s,
			"CRLF (Studio / git autocrlf)"
		)
		expect.equal(RojoHeal.stampFromSource(nil), nil)
		expect.equal(RojoHeal.stampFromSource('return "hello"'), nil, "not a stamp")
		expect.equal(RojoHeal.stampFromSource("return {}"), nil)
	end)

	test("compare: synced only on the same stamp; stale / missing / no_file", function()
		local a = RojoHeal.stampSource(RojoHeal.makeStamp(SHA, UTC))
		local b = RojoHeal.stampSource(RojoHeal.makeStamp(SHA, "20261201T221501Z"))
		local c = RojoHeal.stampSource(RojoHeal.makeStamp("1234567", UTC))
		expect.equal(RojoHeal.compare(a, a), "synced")
		expect.equal(RojoHeal.compare(a, b), "stale", "same sha, a later stamp run")
		expect.equal(RojoHeal.compare(a, c), "stale", "other sha, same time")
		expect.equal(RojoHeal.compare(a, nil), "missing", "Studio has no SyncStamp module")
		expect.equal(RojoHeal.compare(a, "return nil"), "missing", "garbage in Studio")
		expect.equal(RojoHeal.compare(nil, a), "no_file", "sync_stamp not run yet")
	end)

	test("listenerPid: only a TCP LISTENING row on exactly the port", function()
		expect.equal(
			RojoHeal.listenerPid(NETSTAT, RojoHeal.PORT),
			nil,
			"TIME_WAIT / ESTABLISHED / UDP / 348720 don't count"
		)
		expect.equal(RojoHeal.listenerPid(LISTEN, RojoHeal.PORT), 35304)
		expect.equal(RojoHeal.listenerPid(LISTEN, 135), 1204)
		expect.equal(
			RojoHeal.listenerPid("  TCP    [::]:34872    [::]:0    LISTENING    88", 34872),
			88,
			"IPv6"
		)
		expect.equal(RojoHeal.listenerPid("", 34872), nil)
	end)

	test("lockPid / keepaliveAlive: lock text and tasklist CSV", function()
		expect.equal(RojoHeal.lockPid("4120\r\n"), 4120)
		expect.equal(RojoHeal.lockPid(nil), nil)
		expect.equal(RojoHeal.lockPid(""), nil)
		expect.equal(RojoHeal.lockPid("41 20"), nil)
		local ps = '"powershell.exe","4120","Console","1","98,204 K"\r\n'
		expect.equal(RojoHeal.keepaliveAlive(ps, 4120), true)
		expect.equal(RojoHeal.keepaliveAlive('"pwsh.exe","4120","Console","1","1 K"', 4120), true)
		expect.equal(RojoHeal.keepaliveAlive(ps, 4121), false, "other pid")
		expect.equal(
			RojoHeal.keepaliveAlive('"notepad.exe","4120","Console","1","1 K"', 4120),
			false,
			"pid reused by another program"
		)
		expect.equal(
			RojoHeal.keepaliveAlive("INFO: No tasks are running which match the specified criteria.", 4120),
			false
		)
	end)

	test("decide: a listener is kept; no listener -> wait for a live keepalive, else start", function()
		expect.equal(RojoHeal.decide(35304, false), "ok")
		expect.equal(RojoHeal.decide(35304, true), "ok")
		expect.equal(RojoHeal.decide(nil, true), "wait")
		expect.equal(RojoHeal.decide(nil, false), "start")
		-- end to end over the fake tables
		local ps = '"powershell.exe","4120","Console","1","98,204 K"'
		local function run(netstat: string, lock: string?, tasklist: string): string
			local pid = RojoHeal.lockPid(lock)
			local live = pid ~= nil and RojoHeal.keepaliveAlive(tasklist, pid)
			return RojoHeal.decide(RojoHeal.listenerPid(netstat, RojoHeal.PORT), live)
		end
		expect.equal(run(LISTEN, nil, ""), "ok")
		expect.equal(run(NETSTAT, "4120", ps), "wait")
		expect.equal(run(NETSTAT, "4120", ""), "start", "stale lock")
		expect.equal(run(NETSTAT, nil, ps), "start", "no lock")
	end)

	test("source: the stamp file is git-ignored; the watchdog never stops or restarts a Rojo", function()
		local ignore = fs.readFile(".gitignore")
		expect.truthy(
			string.find(ignore, "\n" .. RojoHeal.STAMP_PATH .. "\n", 1, true),
			".gitignore lists the stamp file"
		)
		local wd = fs.readFile("tools/rojo_watchdog.luau")
		expect.truthy(string.find(wd, "rojo-ensure.ps1", 1, true), "starts through rojo-ensure (detached)")
		for _, bad in { "Stop%-Process", "taskkill", "rojo serve", "kill" } do
			expect.equal(string.find(wd, bad), nil, `watchdog must not contain {bad}`)
		end
		local click = fs.readFile("tools/rojo_click.ps1")
		expect.truthy(
			string.find(click, "outside Studio", 1, true),
			"the click refuses points outside Studio's window"
		)
	end)
end
