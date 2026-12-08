--!strict
-- T-119: `check_all --host` (tests/CheckHost): argument parsing, the tar list, the remote step 4 script (worktree per
-- run, shared lock among checks, busy exit, fingerprints around test_all), the verdict on the remote output (pass /
-- fail with the failing test names / fallback), the pass-file rule, and the sweep side of the lock (SimSweep defers to a
-- waiting check).

local CheckHost = require("./CheckHost")
local CommitGuard = require("./CommitGuard")
local SimSweep = require("./SimSweep")
local SimVm = require("./SimVm")
local expect = require("./expect")

local FP = "ab12cd34ef56"
local OTHER = "ffff0000eeee"

local function has(s: string, needle: string): boolean
	return string.find(s, needle, 1, true) ~= nil
end

local function at(s: string, needle: string): number
	local i = string.find(s, needle, 1, true)
	assert(i, `missing: {needle}`)
	return i
end

-- a remote run's ssh output (ssh banner + test_all block + result lines)
local function remoteOut(fp: string?, fpAfter: string?, code: number?, body: string?): string
	local lines = { "Warning: Permanently added 'compute.123' (ED25519) to the list of known hosts." }
	if fp then
		table.insert(lines, `CHECKHOST fingerprint {fp}`)
	end
	table.insert(lines, body or "test_all: PASS  1890 passed = the plain count")
	if fpAfter then
		table.insert(lines, `CHECKHOST fingerprint-after {fpAfter}`)
	end
	if code then
		table.insert(lines, `CHECKHOST exit {code}`)
	end
	return table.concat(lines, "\r\n") .. "\r\n"
end

return function(test)
	test("R-234: check_all runs the coord selftest when the hooks or the coord lint change", function()
		for _, p in
			{
				".claude/settings.json",
				"tools/githooks/lane-event.sh",
				"tools/githooks/claude-coord-lint.sh",
				"tools/coord_lint.py",
				"tools/test_coord_lint.py",
				"tools\\githooks\\pre-commit",
				".claude/settings.json\r",
			}
		do
			expect.truthy(CheckHost.selftestNeeded({ "src/shared/Config.luau", p }))
		end
		for _, p in
			{
				"src/shared/Config.luau",
				"tools/check_all.luau",
				".claude/settings.local.json",
				"x/.claude/settings.json",
				"tools/coord_lint.pyc",
				"coord/coder/STATUS-C.md",
			}
		do
			expect.truthy(not CheckHost.selftestNeeded({ p }))
		end
		expect.truthy(not CheckHost.selftestNeeded({}))
	end)

	test("T-119 parseArgs: none / --host / --host=<vm>; anything else is refused", function()
		local o = CheckHost.parseArgs({})
		assert(o)
		expect.equal(o.host, false)
		local h = CheckHost.parseArgs({ "--host" })
		assert(h)
		expect.equal(h.host, true)
		expect.equal(h.vm, nil)
		local v = CheckHost.parseArgs({ "--host=net-sim-2" })
		assert(v)
		expect.equal(v.host, true)
		expect.equal(v.vm, "net-sim-2")
		local bad, err = CheckHost.parseArgs({ "--fast" })
		expect.equal(bad, nil)
		expect.truthy(err ~= nil and has(err :: string, "--fast"))
		expect.equal((CheckHost.parseArgs({ "--host=" })), nil)
	end)

	test("T-119 tarList: sorted guarded paths; a tracked file deleted on disk can't be sent", function()
		local list = CheckHost.tarList({
			{ path = "tools/check_all.luau", content = "x" },
			{ path = "src/shared/Config.luau", content = "" }, -- empty is a file, not a deletion
			{ path = "default.project.json", content = "{}" },
		})
		expect.equal(list, "default.project.json\nsrc/shared/Config.luau\ntools/check_all.luau\n")
		local none, why = CheckHost.tarList({
			{ path = "src/a.luau", content = "x" },
			{ path = "src/gone.luau", content = nil },
		})
		expect.equal(none, nil)
		expect.truthy(why ~= nil and has(why :: string, "src/gone.luau"))
		expect.equal((CheckHost.tarList({ { path = "src/a b.luau", content = "x" } })), nil)
	end)

	test(
		"T-119 remoteScript: own worktree at the base, guarded files replaced by the tar, fingerprints around test_all",
		function()
			local id = "check-abc123def-1700000000000-4242"
			local s = CheckHost.remoteScript("abc123def", id, `sweep-{id}.tgz`)
			local main = SimVm.REMOTE_DIR
			expect.truthy(has(s, `RUN={SimVm.RUN_DIR}/{id}`))
			expect.truthy(has(s, `git -C {main} worktree add -q --detach "$RUN" abc123def`))
			expect.truthy(has(s, `worktree remove --force "$RUN"`))
			expect.truthy(has(s, "trap cleanup EXIT"))
			expect.truthy(not has(s, "checkout"))
			-- the base's guarded files (not *.md) go before the tar lands, then the index follows the disk
			local rmAt = at(s, "| grep -zvi '\\.md$' | xargs -0 -r rm -f")
			for _, d in CommitGuard.GUARDED_DIRS do
				expect.truthy(has(s, ` {d} `))
			end
			expect.truthy(has(s, `'{CommitGuard.GUARDED_ROOT_PATHSPEC}'`))
			local tarAt = at(s, `tar xzf /tmp/sweep-{id}.tgz -C "$RUN" || exit 7`)
			local addAt = at(s, "git add -A")
			expect.truthy(rmAt < tarAt and tarAt < addAt)
			-- fingerprint before and after test_all, then the exit line; test_all's code is the script's
			local fpAt = at(s, 'echo "CHECKHOST fingerprint $(lune run tools/guard_fingerprint)"')
			local testAt = at(s, "\nlune run tools/test_all\n")
			local afterAt = at(s, 'echo "CHECKHOST fingerprint-after $(lune run tools/guard_fingerprint)"')
			local exitAt = at(s, 'echo "CHECKHOST exit $code"')
			expect.truthy(addAt < fpAt and fpAt < testAt and testAt < afterAt and afterAt < exitAt)
			expect.truthy(has(s, "\nexit $code\n"))
			expect.throws(function()
				CheckHost.remoteScript("HEAD; true", id, "t.tgz")
			end)
			expect.throws(function()
				CheckHost.remoteScript("abc123def", "id; reboot", "t.tgz")
			end)
			expect.throws(function()
				CheckHost.remoteScript("abc123def", id, "t.tgz && rm -rf ~")
			end)
		end
	)

	test(
		"T-119 lock: checks share it with each other, wait at most 60 s, and flag themselves so sweeps yield",
		function()
			local s = CheckHost.remoteScript("abc123def", "check-a-1-1", "sweep-check-a-1-1.tgz")
			-- the lease (PID) and the wait flag come before the lock; the flag goes once the lock is held
			local leaseAt = at(s, 'echo "$$" > "$LEASE"')
			local waitAt = at(s, 'echo "$$" > "$WAIT"')
			local lockAt = at(s, "flock -s -n 9")
			local timedAt = at(s, `flock -s -w {CheckHost.LOCK_WAIT_S} 9`)
			local unflagAt = at(s, '\nrm -f "$WAIT"\n')
			local fetchAt = at(s, "fetch -q origin")
			expect.truthy(leaseAt < waitAt and waitAt < lockAt and lockAt < timedAt and timedAt < unflagAt)
			expect.truthy(unflagAt < fetchAt)
			expect.truthy(has(s, `WAIT={SimVm.CHECK_WAIT_PREFIX}check-a-1-1`))
			expect.truthy(has(s, `echo "CHECKHOST busy"; exit {CheckHost.BUSY_EXIT}`))
			expect.truthy(has(s, `exec 9>{SimVm.LEASE_DIR}/.sweep.lock`))
			-- never the exclusive form: two coders' checks run side by side
			expect.truthy(not string.find(s, "flock %-n 9"))
			expect.truthy(not string.find(s, "flock 9"))
			-- the cleanup drops the flag too (a check killed while waiting doesn't hold sweeps back)
			local cleanup = string.sub(s, at(s, "cleanup() {"), at(s, "trap cleanup EXIT"))
			expect.truthy(has(cleanup, 'rm -f "$WAIT"'))
			-- two checks at once: separate worktrees, flags and leases
			local s2 = CheckHost.remoteScript("abc123def", "check-b-2-2", "sweep-check-b-2-2.tgz")
			expect.truthy(has(s2, `RUN={SimVm.RUN_DIR}/check-b-2-2`))
			expect.truthy(has(s2, `LEASE={SimVm.LEASE_DIR}/check-b-2-2`))
			expect.truthy(not has(s2, "check-a-1-1"))
			-- the flag is a dot file: the ctl `release` listing (leases/*) never counts it as a lease
			local flagName = string.match(SimVm.CHECK_WAIT_PREFIX, "[^/]+$") :: string
			expect.equal(string.sub(flagName, 1, 1), ".")
			expect.equal(string.match(SimVm.CHECK_WAIT_PREFIX, "^(.*)/[^/]+$"), SimVm.LEASE_DIR)
		end
	)

	test(
		"T-119 sweep side: a queued sweep takes the lock exclusively and lets a live waiting check go first",
		function()
			local o = assert((SimSweep.parseArgs({ "--matches", "4" })))
			local s = SimSweep.remoteScript("abc123f", o, "x", "t.tgz", nil, "abc123f-1-1")
			expect.truthy(has(s, `for w in {SimVm.CHECK_WAIT_PREFIX}*; do`))
			expect.truthy(has(s, 'kill -0 "$p" 2>/dev/null; then return 0; fi'))
			expect.truthy(has(s, '    rm -f "$w"')) -- a dead check's flag is cleared, so it can't block sweeps
			local ifAt = at(s, "if checkWaiting || ! flock -n 9; then")
			local loopAt = at(s, "while checkWaiting || ! flock -n 9; do sleep 2; done")
			expect.truthy(ifAt < loopAt and loopAt < at(s, "fetch -q origin"))
			expect.truthy(not has(s, "flock -s"))
			-- the old blocking form would queue a sweep ahead of a check that arrives later
			expect.truthy(not has(s, "flock 9;"))
		end
	)

	test("T-119 parseRemote: result lines among ssh noise and test output", function()
		local r = CheckHost.parseRemote(remoteOut(FP, FP, 0))
		expect.equal(r.fp, FP)
		expect.equal(r.fpAfter, FP)
		expect.equal(r.exit, 0)
		expect.equal(r.busy, false)
		local b = CheckHost.parseRemote("check_all: waiting for a sweep (VM-wide lock)\nCHECKHOST busy\n")
		expect.equal(b.busy, true)
		expect.equal(b.exit, nil)
		-- a test that prints a look-alike in the middle of a line is not a result line
		local n = CheckHost.parseRemote("  log: CHECKHOST exit 0\n")
		expect.equal(n.exit, nil)
	end)

	test(
		"T-119 verdict: pass only on the local fingerprint; mismatch fails with no pass; failures carry names",
		function()
			-- pass
			local p = CheckHost.verdict(remoteOut(FP, FP, 0), FP)
			expect.equal(p.kind, "pass")
			-- the VM tested another tree: fail, nothing written (even though its tests passed)
			local m = CheckHost.verdict(remoteOut(OTHER, OTHER, 0), FP)
			expect.equal(m.kind, "fail")
			expect.truthy(has(m.reason, "fingerprint mismatch"))
			-- the remote tree changed during its own run
			expect.equal(CheckHost.verdict(remoteOut(FP, OTHER, 0), FP).kind, "fail")
			-- no fingerprint line at all but an exit line
			expect.equal(CheckHost.verdict(remoteOut(nil, nil, 0), FP).kind, "fail")
			-- a remote failure fails check_all with the failing test names
			local body = table.concat({
				"  fast        60.1 s  exit 1  1838 passed, 2 failed, 53 not run (172 spec files)",
				"test_all: FAIL",
				"  - fast: exit 1",
				"",
				"[fast] Failures:",
				"  - tests/CheckHost.spec.luau > T-119 verdict: boom: expected 1, got 2",
				"  - tests/Foo.spec.luau > row two: x",
				"  - tests/Bar.spec.luau: failed to load: syntax",
				"  - tests/Foo.spec.luau > row two: x",
			}, "\n")
			local f = CheckHost.verdict(remoteOut(FP, FP, 1, body), FP)
			expect.equal(f.kind, "fail")
			expect.equal(#f.failing, 3)
			expect.equal(f.failing[1], "tests/CheckHost.spec.luau > T-119 verdict")
			expect.equal(f.failing[2], "tests/Foo.spec.luau > row two")
			expect.equal(f.failing[3], "tests/Bar.spec.luau")
			expect.truthy(has(f.reason, "exit 1"))
		end
	)

	test("T-119 verdict: busy > 60 s, cut off or unreachable -> the local step 4", function()
		local busy = CheckHost.verdict("check_all: waiting for a sweep (VM-wide lock)\nCHECKHOST busy\n", FP)
		expect.equal(busy.kind, "fallback")
		expect.truthy(has(busy.reason, tostring(CheckHost.LOCK_WAIT_S)))
		-- ssh dropped mid-run: fingerprint seen, no exit line
		expect.equal(CheckHost.verdict(remoteOut(FP, nil, nil), FP).kind, "fallback")
		-- unreachable: only an ssh error
		local u = CheckHost.verdict("ssh: connect to host 10.0.0.2 port 22: Connection timed out\r\n", FP)
		expect.equal(u.kind, "fallback")
		expect.equal(#u.failing, 0)
	end)

	test(
		"T-119 mayWritePass: an edit while the remote run is out refuses the pass; a remote tree must match",
		function()
			expect.equal(CheckHost.mayWritePass(FP, FP, nil), true) -- local step 4 (or fallback)
			expect.equal(CheckHost.mayWritePass(FP, FP, FP), true)
			expect.equal(CheckHost.mayWritePass(FP, OTHER, FP), false) -- edited during the run
			expect.equal(CheckHost.mayWritePass(FP, nil, FP), false) -- ls-files failed at the end
			expect.equal(CheckHost.mayWritePass(FP, FP, OTHER), false)
			-- and the commit guard then refuses the commit: the pass on file is the old tree, the tree is the new one
			local d = CommitGuard.decide({
				command = 'git commit -m "x"',
				changed = { "src/shared/Config.luau" },
				current = OTHER,
				pass = FP,
			})
			expect.equal(d.allow, false)
		end
	)

	test("T-119 a check never starts a stopped VM (the local step 4 is faster than a boot)", function()
		local calls = {}
		local r: SimVm.Runner = {
			gcloud = function(args: { string }): (boolean, string)
				table.insert(calls, args[2] .. " " .. args[3])
				if args[3] == "describe" then
					return true, "TERMINATED\n"
				end
				return true, ""
			end,
			wait = function(_s: number) end,
			now = function(): number
				return 0
			end,
			log = function(_l: string) end,
		}
		local why = SimVm.withVm(r, "vm", "z", false, false, function(_ctx): string
			return "ran"
		end, function(reason: string): string
			return reason
		end)
		expect.truthy(has(why, "TERMINATED"))
		for _, c in calls do
			expect.truthy(c ~= "instances start" and c ~= "instances stop")
		end
	end)

	test(
		"T-123 part 2: --full parses; an affected run sends its selection by quoted heredoc to test_all --select",
		function()
			local f = CheckHost.parseArgs({ "--full" })
			assert(f)
			expect.equal(f.full, true)
			expect.equal(f.host, false)
			local fh = CheckHost.parseArgs({ "--host", "--full" })
			assert(fh)
			expect.equal(fh.full and fh.host, true)
			expect.equal((CheckHost.parseArgs({}) :: CheckHost.Options).full, false)
			local id = "check-abc123def-1700000000000-4242"
			local lines =
				{ "CheckHost.spec.luau", "MatchSim.spec.luau > same seed -> same match (reproducible)" }
			local s = CheckHost.remoteScript("abc123def", id, `sweep-{id}.tgz`, lines)
			local heredocAt = at(
				s,
				`cat > .cache/select.txt <<'{CheckHost.SELECT_EOF}'\n{table.concat(lines, "\n")}\n{CheckHost.SELECT_EOF}\n`
			)
			local fpAt = at(s, 'echo "CHECKHOST fingerprint $(lune run tools/guard_fingerprint)"')
			local testAt = at(s, "\nlune run tools/test_all --select .cache/select.txt\n")
			local afterAt = at(s, 'echo "CHECKHOST fingerprint-after')
			expect.truthy(fpAt < heredocAt and heredocAt < testAt and testAt < afterAt)
			-- no selection = the whole suite, as before
			local full = CheckHost.remoteScript("abc123def", id, `sweep-{id}.tgz`)
			expect.truthy(not has(full, "--select") and not has(full, CheckHost.SELECT_EOF))
			-- a line that would end the heredoc early, or carry a newline, is refused
			expect.throws(function()
				CheckHost.remoteScript("abc123def", id, "t.tgz", { CheckHost.SELECT_EOF })
			end)
			expect.throws(function()
				CheckHost.remoteScript("abc123def", id, "t.tgz", { "A.spec.luau\nrm -rf ~" })
			end)
		end
	)
end
