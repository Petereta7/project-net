--!strict
-- T-113: every pre-commit check from CLAUDE.md, in order, then the commit guard's pass file.
--   (T-191: after analyze, tools/skill_sync: the .claude/skills copies match docs/skills byte for byte, tests/SkillSync.)
--   1. stylua --check src tests   2. selene src   2b. tools/compile_gate (T-138: every src module compiles with Lune
--      and has 10 top-level locals of headroom under Luau's 200-local limit, A-129)   3. tools/analyze.sh (luau-lsp, as CI)
--   4. lune run tools/test_all --cache <plan> (T-123 part 2 + amendment): the whole suite in parallel, minus the tests
--      the shared content-hash result cache vouches for (tests/TestCache: same inputs, passed before, in any clone) and
--      the never-recorded tests the change can't reach (tests/TestImpact); the smoke set always runs. --full = the
--      whole suite, no cache. --host keeps part 2's selection (the VM has no cache).   5. rojo build
-- Steps 1-3 and 5 always read every file. CI runs the whole suite on every push; a red main is the blocker of the
-- coder whose commit turned it red.
-- It stops at the first failing check. On a full pass it writes .cache/checks/pass = the guarded tree's fingerprint
-- (tests/CommitGuard), taken before the checks and re-taken after: if a guarded file changed while the checks ran,
-- nothing is written. The PreToolUse hook (tools/hook_commit_guard) then allows `git commit` until guarded code
-- changes again (any edit, or a rebase that brings in other code). Each check's result line is printed so STATUS can
-- quote them; full logs go to .cache/checks/<step>.log.
-- T-160: before the steps it prints `[check_all] default hash: <recorded> -> <now>` (tests/DefaultHash via `tools/default_hash --check`:
-- the record in tools/default_hash.txt vs the sim baseline cache, no sim run; WARN when they differ or this tree is unmeasured) and
-- the flag ledger line (tests/FlagLedger; WARN above 4 undecided flags, on malformed / missing tags). Warnings only:
-- they are repeated next to the result and never fail the check. T-175: then the coord size line (tests/ReadDiet; WARN
-- when the TASKS header > 20 KB, REVIEWS > 30 KB or STATE > 15 KB), also a warning only.
--
-- Usage (repo root): lune run tools/check_all [--full] [--host[=<vm>]]
--   --full  T-123 part 2: step 4 runs the whole suite with no cache (before a release, after a big rebase, or when
--           asked). Without it step 4 prints `[check_all] affected: <k> of <n> specs (<reason>)` (the specs whose
--           never-recorded tests run) and uses the cache; the pass file records the mode. The commit guard accepts
--           either pass for the same fingerprint.
--   --host  T-119: step 4 (test_all) runs on the sim VM in .simhost (tests/CheckHost) while steps 1-3 and 5 run here;
--           the pass needs the VM's fingerprint = this one. No .simhost / VM not running / lock busy > 60 s / cut off
--           -> step 4 runs here instead (said in the output). It never starts a stopped VM.
local fs = require("@lune/fs")
local process = require("@lune/process")
local task = require("@lune/task")
local DateTime = require("@lune/datetime")
local CheckHost = require("../tests/CheckHost")
local CommitGuard = require("../tests/CommitGuard")
local SimVm = require("../tests/SimVm")
local deps = require("./GuardDeps")
local ImpactIO = require("./ImpactIO")
local TestImpact = require("../tests/TestImpact")
local TestCache = require("../tests/TestCache")
local FlagLedger = require("../tests/FlagLedger")
local ReadDiet = require("../tests/ReadDiet")

local opts, argErr = CheckHost.parseArgs(process.args)
if opts == nil then
	print(`check_all: {argErr}`)
	print("usage: lune run tools/check_all [--full] [--host[=<vm>]]   (it always runs every check)")
	process.exit(2)
end
assert(opts, "check_all: options parsed")

local LOG_DIR = ".cache/checks"
fs.writeDir(LOG_DIR)

local function nowSecs(): number
	return DateTime.now().unixTimestampMillis / 1000
end

-- Git Bash on Windows, not WSL's System32 bash (which may come first on a native PATH).
local function bashPath(): string
	if process.os == "windows" then
		for _, p in { "C:/Program Files/Git/bin/bash.exe", "C:/Program Files (x86)/Git/bin/bash.exe" } do
			if fs.isFile(p) then
				return p
			end
		end
	end
	return "bash"
end

local function lastLines(text: string, n: number): string
	local lines = {}
	for _, l in string.split(text, "\n") do
		local t = (string.gsub(l, "%s+$", ""))
		if t ~= "" then
			table.insert(lines, t)
		end
	end
	local from = math.max(1, #lines - n + 1)
	return table.concat(lines, " | ", from)
end

type Step = { name: string, program: string, args: { string }, lines: number }
local STEPS: { Step } = {
	{ name = "stylua", program = "stylua", args = { "--check", "src", "tests" }, lines = 3 },
	{ name = "selene", program = "selene", args = { "src" }, lines = 3 },
	{ name = "compile_gate", program = "lune", args = { "run", "tools/compile_gate" }, lines = 3 },
	{ name = "analyze", program = bashPath(), args = { "tools/analyze.sh" }, lines = 2 },
	{ name = "skill_sync", program = "lune", args = { "run", "tools/skill_sync" }, lines = 2 },
	{ name = "test_all", program = "lune", args = { "run", "tools/test_all" }, lines = 0 },
	{
		name = "rojo",
		program = "rojo",
		args = { "build", "default.project.json", "-o", "build.rbxl" },
		lines = 1,
	},
}

-- R-234: CI's `selftest` job (tools/test_coord_lint.py) before rojo, when the change (vs origin/main, committed or not,
-- plus untracked files) touches the hooks or the coord lint (CheckHost.selftestNeeded). It was not run before, so a hook
-- command the R-196 row rejects passed check_all and turned CI red (c567a26).
do
	local changed: { string } = {}
	for _, args in
		{ { "diff", "--name-only", "origin/main" }, { "ls-files", "--others", "--exclude-standard" } }
	do
		local ok, res = pcall(process.exec, "git", args)
		if ok and res.ok then
			for _, l in string.split(res.stdout, "\n") do
				table.insert(changed, l)
			end
		end
	end
	if opts.full or CheckHost.selftestNeeded(changed) then
		local python: string? = nil
		for _, p in { "python3", "python" } do
			local ok, res = pcall(process.exec, p, { "--version" })
			if ok and res.ok then
				python = p
				break
			end
		end
		if python then
			table.insert(
				STEPS,
				#STEPS,
				{
					name = "coord_selftest",
					program = python,
					args = { "tools/test_coord_lint.py" },
					lines = 1,
				}
			)
			print(
				`[check_all] coord selftest: on ({if opts.full then "--full" else "hooks / coord lint changed"})`
			)
		else
			print("[check_all] WARN coord selftest: no python3 / python on PATH, skipped (CI runs it)")
		end
	end
end

-- T-123 part 2: step 4's selection (nil lines = the whole suite)
local SELECT_FILE = `{LOG_DIR}/select.txt`
local PLAN_FILE = `{LOG_DIR}/plan.txt`
local cached = false
local selection: TestImpact.Selection? = nil
local selectLines: { string }? = nil
if opts.full then
	print("[check_all] full: --full (the whole suite)")
else
	local sel, graph = ImpactIO.selectWithGraph()
	selection = sel
	print(TestImpact.summary(sel))
	if graph and not opts.host then
		fs.writeFile(PLAN_FILE, TestCache.encodePlan(TestImpact.cachePlan(graph, sel)))
		cached = true
		for _, step in STEPS do
			if step.name == "test_all" then
				step.args = { "run", "tools/test_all", "--cache", PLAN_FILE }
			end
		end
		print(
			`[check_all] result cache: {TestCache.dir(process.env, process.os) or "(no dir: off)"} (tests/TestCache)`
		)
	elseif not sel.full then
		selectLines = sel.lines
		fs.writeFile(SELECT_FILE, table.concat(sel.lines, "\n") .. "\n")
		for _, step in STEPS do
			if step.name == "test_all" then
				step.args = { "run", "tools/test_all", "--select", SELECT_FILE }
			end
		end
	end
end
local modeNote = if cached and selection
	then `cache + affected {if selection.full then "full" else `{#selection.specs} of {selection.total} specs`}`
	elseif selectLines and selection then `affected {#selection.specs} of {selection.total} specs`
	else "full suite"

-- T-160 items 1 + 2 (O2 stale-hash gate, A2 flag ledger): warnings only, never a failed check. Printed here and the
-- WARN lines again at the end, next to the result.
local gateWarnings: { string } = {}
local function gateLines(lines: { string }, warn: boolean)
	for _, l in lines do
		print(l)
		if warn and string.find(l, "WARN", 1, true) then
			table.insert(gateWarnings, l)
		end
	end
end
do
	-- a subprocess: Config (in the sim's closure) needs tests/Loader's Roblox types, which check_all doesn't boot
	local ok, res = pcall(process.exec, "lune", { "run", "tools/default_hash", "--check" })
	local out = if ok then string.gsub(res.stdout, "%s+$", "") else ""
	if ok and (res.code == 0 or res.code == 3) and out ~= "" then
		gateLines(string.split(out, "\n"), res.code == 3)
	else
		local why = if ok then lastLines(res.stdout .. res.stderr, 2) else tostring(res)
		print(`[check_all] default hash: gate error ({why}); tell Coder C (tests/DefaultHash)`)
	end
end
do
	local ok, lines, warn = pcall(function(): ({ string }, boolean)
		return FlagLedger.checkLines(FlagLedger.parse(fs.readFile(FlagLedger.CONFIG)))
	end)
	if ok then
		gateLines(lines, warn)
	else
		print(`[check_all] flags: ledger error ({lines}); tell Coder C (tests/FlagLedger)`)
	end
end
do
	-- T-175 (plan U3): the Architect's hot files the coders read every iteration; WARN above 20 / 30 / 15 KB
	local ok, lines, warn = pcall(function(): ({ string }, boolean)
		local function size(path: string): number
			return if fs.isFile(path) then #fs.readFile(path) else 0
		end
		local tasks = if fs.isFile("coord/architect/TASKS.md")
			then fs.readFile("coord/architect/TASKS.md")
			else ""
		return ReadDiet.sizeLines({
			tasksHeader = #ReadDiet.tasksHeader(tasks),
			reviews = size("coord/architect/REVIEWS.md"),
			state = size("coord/architect/STATE.md"),
		})
	end)
	if ok then
		gateLines(lines, warn)
	else
		print(`[check_all] coord sizes: error ({lines}); tell Coder C (tests/ReadDiet)`)
	end
end

local files = CommitGuard.guardedFiles(deps)
if files == nil then
	print("check_all: `git ls-files` failed; run from the repo root")
	process.exit(1)
end
assert(files, "check_all: file list")
-- the same files the tar carries (--host), so the fingerprint is exactly the tree step 4 tests
local before = CommitGuard.fingerprint(files, deps.hash)

local function git(args: { string }): string?
	local ok, res = pcall(process.exec, "git", args)
	if not ok or not res.ok then
		return nil
	end
	return (string.gsub(res.stdout, "%s+$", ""))
end

-- gcloud on Windows is a .cmd shim; a missing gcloud is a failed call, not an error.
local GCLOUD = if process.os == "windows" then "gcloud.cmd" else "gcloud"
local function gcloud(args: { string }): (boolean, string)
	local ok, res = pcall(process.exec, GCLOUD, args)
	if not ok then
		return false, tostring(res)
	end
	return res.ok, res.stdout .. res.stderr
end

type HostResult = { verdict: CheckHost.Verdict, out: string, secs: number }

-- T-119: step 4 on the VM. Always returns (a fallback verdict on any trouble before the remote run reports).
local function remoteStep4(fileList: { CommitGuard.File }, localFp: string): HostResult
	local t0 = nowSecs()
	local function fallback(reason: string): HostResult
		return {
			verdict = { kind = "fallback", reason = reason, failing = {} },
			out = "",
			secs = nowSecs() - t0,
		}
	end
	if not fs.isFile(".simhost") then
		return fallback("no .simhost file (SIM_HOST=, SIM_ZONE=)")
	end
	local cfg = SimVm.parseSimhost(fs.readFile(".simhost"))
	local host = opts.vm or cfg.SIM_HOST
	local zone = cfg.SIM_ZONE
	if not host or not zone then
		return fallback(".simhost needs SIM_HOST and SIM_ZONE")
	end
	local list, why = CheckHost.tarList(fileList)
	if list == nil then
		return fallback(why or "the tree can't be sent")
	end
	git({ "fetch", "-q", "origin" })
	local base = git({ "merge-base", "HEAD", "origin/main" })
	if base == nil or not string.match(base, "^%x+$") then
		return fallback("no merge-base with origin/main")
	end
	local runId = `check-{string.sub(base, 1, 9)}-{math.floor(nowSecs() * 1000)}-{math.random(1000, 9999)}`
	local dir = `{LOG_DIR}/host`
	fs.writeDir(dir)
	local listPath = `{dir}/{runId}.list`
	local tar = `sweep-{runId}.tgz` -- the ctl `release` also cleans /tmp/sweep-*<runId>*
	local tarPath = `{dir}/{tar}`
	local scriptName = `sweep-{runId}.sh`
	local scriptPath = `{dir}/{scriptName}`
	fs.writeFile(listPath, list)
	local okTar, tarRes = pcall(process.exec, "tar", { "-czf", tarPath, "-T", listPath })
	if not okTar or not tarRes.ok then
		return fallback(`tar failed: {if okTar then tarRes.stderr else tostring(tarRes)}`)
	end
	fs.writeFile(scriptPath, CheckHost.remoteScript(base, runId, tar, selectLines))
	local ctlPath = `{dir}/ctl-{runId}.sh`
	fs.writeFile(ctlPath, SimVm.ctlScript(runId))
	local runner: SimVm.Runner = {
		gcloud = gcloud,
		wait = function(s: number)
			task.wait(s)
		end,
		now = function(): number
			return nowSecs() * 1000
		end,
		log = function(line: string)
			print(`[check_all] {line}`)
		end,
		ctl = function(action: string): (boolean, string)
			local remote = `/tmp/sweep-ctl-{runId}.sh`
			local up, upMsg =
				gcloud({ "compute", "scp", ctlPath, `{host}:{remote}`, "--zone", zone, "--quiet" })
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
		end,
	}
	local okRun, res = pcall(function(): HostResult
		-- allowStart false: a boot is slower than the local suite, so a stopped VM means the local step 4
		return SimVm.withVm(runner, host, zone, false, false, function(_ctx): HostResult
			for _, f in { tarPath, scriptPath } do
				local name = string.match(f, "[^/]+$") :: string
				local up, upMsg =
					gcloud({ "compute", "scp", f, `{host}:/tmp/{name}`, "--zone", zone, "--quiet" })
				if not up then
					return fallback(`upload failed: {lastLines(upMsg, 2)}`)
				end
			end
			local _, out = gcloud({
				"compute",
				"ssh",
				host,
				"--zone",
				zone,
				"--quiet",
				"--command",
				`sudo -iu sim bash /tmp/{scriptName}; rc=$?; rm -f /tmp/{tar} /tmp/{scriptName}; exit $rc`,
			})
			return { verdict = CheckHost.verdict(out, localFp), out = out, secs = nowSecs() - t0 }
		end, function(reason: string): HostResult
			return fallback(reason)
		end)
	end)
	if not okRun then
		return fallback(`remote error: {res}`)
	end
	return res :: HostResult
end

-- the test_all block of the remote output (between the two fingerprint lines)
local function remoteTestAllBlock(out: string): string
	local lines = {}
	local inside = false
	for line in string.gmatch(out, "[^\r\n]+") do
		if string.match(line, `^{CheckHost.MARK} fingerprint%-after`) then
			inside = false
		elseif string.match(line, `^{CheckHost.MARK} fingerprint `) then
			inside = true
		elseif inside then
			table.insert(lines, line)
		end
	end
	return table.concat(lines, "\n")
end

local t0 = nowSecs()
local host: HostResult? = nil
local hostRunning = false
if opts.host then
	hostRunning = true
	print("[check_all] --host: step 4 (test_all) starts on the sim VM while steps 1-3 and 5 run here")
	task.spawn(function()
		host = remoteStep4(files, before)
		hostRunning = false
	end)
end

local function waitHost()
	while hostRunning do
		task.wait(0.5)
	end
end

local function fail(name: string, code: number)
	print(`[check_all] FAIL at {name} (exit {code}); log {LOG_DIR}/{name}.log. No pass written.`)
	if hostRunning then
		-- let the remote run finish so it releases its VM lease (and the last one out stops the VM)
		print("[check_all] waiting for the remote step 4 to release the VM")
		waitHost()
	end
	process.exit(1)
end

local function runStep(s: Step)
	local start = nowSecs()
	local ok, res = pcall(process.exec, s.program, s.args)
	local secs = nowSecs() - start
	local out = if ok then res.stdout .. res.stderr else tostring(res)
	local code = if ok then res.code else -1
	fs.writeFile(`{LOG_DIR}/{s.name}.log`, `$ {s.program} {table.concat(s.args, " ")}\n{out}\nexit {code}\n`)
	local passed = ok and res.ok
	if s.lines == 0 then
		-- test_all prints its own per-process summary block: quote it whole
		print(`[check_all] {s.name} ({string.format("%.0f", secs)} s):`)
		print(out)
	else
		local line = lastLines(out, s.lines)
		print(
			`[check_all] {s.name} {if passed then "ok" else "FAIL"} ({string.format("%.1f", secs)} s): {if line
					== ""
				then "(no output)"
				else line}`
		)
	end
	if not passed then
		fail(s.name, code)
	end
end

local testAll: Step? = nil
for _, s in STEPS do
	if opts.host and s.name == "test_all" then
		testAll = s -- after the local steps, once the VM answers
	else
		runStep(s)
	end
end

local remoteFp: string? = nil
local stepFour = "local"
if testAll then
	waitHost()
	local h = host :: HostResult
	local v = h.verdict
	if v.kind == "fallback" then
		print(`[check_all] --host fell back to the local step 4: {v.reason}`)
		runStep(testAll)
		stepFour = `local (fallback: {v.reason})`
	else
		print(
			`[check_all] test_all on the VM ({string.format("%.0f", h.secs)} s, from the start of the check):`
		)
		print(remoteTestAllBlock(h.out))
		if v.kind == "fail" then
			fs.writeFile(`{LOG_DIR}/test_all.log`, h.out)
			print(`[check_all] FAIL at test_all (remote): {v.reason}`)
			for _, name in v.failing do
				print(`  - {name}`)
			end
			print(`[check_all] remote output in {LOG_DIR}/test_all.log. No pass written.`)
			process.exit(1)
		end
		remoteFp = CheckHost.parseRemote(h.out).fp
		stepFour = `VM ({string.format("%.0f", h.secs)} s)`
	end
end

local after = CommitGuard.currentFingerprint(deps)
if not CheckHost.mayWritePass(before, after, remoteFp) then
	print("[check_all] guarded files changed while the checks ran: no pass written; run it again")
	process.exit(1)
end
assert(after, "check_all: git status after the run")
local _, head = deps.exec("git", { "rev-parse", "--short", "HEAD" })
fs.writeFile(
	CommitGuard.PASS_FILE,
	`{after}\n# all checks passed {DateTime.now():toIsoDate()} on HEAD {(string.gsub(head, "%s+", ""))} ({string.format(
		"%.0f",
		nowSecs() - t0
	)} s; step 4 {stepFour})\n# mode: {modeNote}\n{if selectLines
		then "# specs: " .. table.concat(selectLines, " | ") .. "\n"
		else ""}`
)
for _, l in gateWarnings do
	print(l)
end
print(
	`[check_all] PASS: all {#STEPS} checks ({string.format("%.0f", nowSecs() - t0)} s; step 4 {stepFour}; {modeNote}); fingerprint {string.sub(
		after,
		1,
		12
	)} written to {CommitGuard.PASS_FILE}`
)
