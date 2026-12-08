--!strict
-- T-119: the pure half of `lune run tools/check_all --host`. Steps 1-3 and 5 run here as usual; step 4 (tools/test_all,
-- the whole Lune suite) runs on the shared sim VM in .simhost (T-105), on the exact tree this check fingerprinted:
--   * the tree travels as a tar of the guarded files' exact bytes (tests/CommitGuard's list) laid over a detached
--     worktree at `git merge-base HEAD origin/main` (a commit the VM can fetch); guarded files the tar doesn't carry are
--     deleted there first, so the remote guarded tree = the local one;
--   * the VM computes the same fingerprint (tools/guard_fingerprint) before and after test_all; a pass is written only
--     when both equal the local one (CheckHost.verdict) and the local tree didn't change meanwhile (mayWritePass);
--   * checks share the VM-wide lock with each other (each in its own worktree) and sweeps take it exclusively; a check
--     that waits writes a CHECK_WAIT file so queued sweeps let it go first (SimSweep.remoteScript); a check never waits
--     more than LOCK_WAIT_S for the lock, and never starts a stopped VM (a boot is slower than the local suite): both
--     fall back to the local step 4.
local CommitGuard = require("./CommitGuard")
local SimVm = require("./SimVm")

local CheckHost = {}

CheckHost.LOCK_WAIT_S = 60
CheckHost.BUSY_EXIT = 75 -- the remote script's "lock busy > LOCK_WAIT_S" exit code
CheckHost.MARK = "CHECKHOST" -- prefix of the remote script's result lines

export type Options = { host: boolean, vm: string?, full: boolean }

-- `check_all` takes `--full` (T-123 part 2: the whole suite, not the affected specs) and / or `--host` / `--host=<vm>`.
function CheckHost.parseArgs(args: { string }): (Options?, string?)
	local o: Options = { host = false, full = false }
	for _, a in args do
		if a == "--full" then
			o.full = true
		elseif a == "--host" then
			o.host = true
		elseif string.sub(a, 1, 7) == "--host=" then
			o.host = true
			local vm = string.sub(a, 8)
			if vm == "" then
				return nil, "--host= needs a VM name"
			end
			o.vm = vm
		else
			return nil, `unknown argument {a}`
		end
	end
	return o, nil
end

-- The tar's file list (sorted, one path per line), or nil + why when the tree can't be sent as is: a tracked guarded
-- file deleted on disk but not staged is a "deleted" entry in the fingerprint that a tar can't carry.
function CheckHost.tarList(files: { CommitGuard.File }): (string?, string?)
	local paths = {}
	for _, f in files do
		if f.content == nil then
			return nil, `{f.path} is deleted but still tracked (stage the deletion with git rm)`
		end
		if not string.match(f.path, "^[%w%._/%-]+$") then
			return nil, `{f.path} has a character the remote tar list can't carry`
		end
		table.insert(paths, f.path)
	end
	table.sort(paths)
	return table.concat(paths, "\n") .. "\n", nil
end

-- A word for the remote script: plain path / id characters only, so it needs no quoting.
local function word(s: string): string
	assert(string.match(s, "^[%w%._/=%-]+$"), `CheckHost: unsafe character in remote argument {s}`)
	return s
end

-- The guarded pathspecs for `git ls-files` on the VM (the same list CommitGuard.guardedFiles uses), shell-quoted.
local function guardedSpecs(): string
	local parts = {}
	for _, d in CommitGuard.GUARDED_DIRS do
		table.insert(parts, word(d))
	end
	for _, f in CommitGuard.GUARDED_FILES do
		table.insert(parts, word(f))
	end
	table.insert(parts, `'{CommitGuard.GUARDED_ROOT_PATHSPEC}'`)
	return table.concat(parts, " ")
end

-- The remote step 4 as a bash script, run as `sim` (like SimSweep.remoteScript). `tar` sits in /tmp (uploaded by
-- the ssh user). Prints `CHECKHOST fingerprint <fp>`, test_all's own output, `CHECKHOST fingerprint-after <fp>` and
-- `CHECKHOST exit <code>`; `CHECKHOST busy` + exit BUSY_EXIT when the lock stays taken for LOCK_WAIT_S.
-- `select` (T-123 part 2): the `tests/run --select` lines of an affected run, written into the worktree through a
-- quoted heredoc (no expansion) and passed to test_all; nil = the whole suite.
CheckHost.SELECT_EOF = "CHECKHOST_SELECT_EOF"
function CheckHost.remoteScript(base: string, runId: string, tar: string, select: { string }?): string
	assert(string.match(base, "^%x+$"), "CheckHost.remoteScript: base must be a hex sha")
	local selectLines: { string } = {}
	if select then
		table.insert(selectLines, "mkdir -p .cache || exit 3")
		table.insert(selectLines, `cat > .cache/select.txt <<'{CheckHost.SELECT_EOF}'`)
		for _, line in select do
			assert(
				not string.find(line, "[\r\n]") and line ~= CheckHost.SELECT_EOF,
				`CheckHost.remoteScript: a selection line can't be sent: {line}`
			)
			table.insert(selectLines, line)
		end
		table.insert(selectLines, CheckHost.SELECT_EOF)
	end
	local testAll = if select
		then "lune run tools/test_all --select .cache/select.txt"
		else "lune run tools/test_all"
	if #selectLines > 0 then
		testAll = table.concat(selectLines, "\n") .. "\n" .. testAll
	end
	local dir = SimVm.LEASE_DIR
	local main = SimVm.REMOTE_DIR
	local m = CheckHost.MARK
	return table.concat({
		"#!/bin/bash",
		"# T-119 remote check_all step 4 (written by tools/check_all --host; safe to delete)",
		'export PATH="$HOME/.rokit/bin:$PATH"',
		`LEASE={dir}/{word(runId)}`,
		`WAIT={SimVm.CHECK_WAIT_PREFIX}{word(runId)}`,
		`RUN={SimVm.RUN_DIR}/{word(runId)}`,
		`mkdir -p {dir} {SimVm.RUN_DIR} || exit 3`,
		'echo "$$" > "$LEASE"',
		"cleanup() {",
		"  cd / || true",
		'  rm -f "$WAIT"',
		`  git -C {main} worktree remove --force "$RUN" >/dev/null 2>&1`,
		'  rm -rf "$RUN"',
		`  git -C {main} worktree prune >/dev/null 2>&1`,
		'  if [ -e "$LEASE" ]; then echo 0 > "$LEASE"; fi',
		"}",
		"trap cleanup EXIT",
		-- a queued sweep sees this and lets the check go first
		'echo "$$" > "$WAIT"',
		`exec 9>{dir}/.sweep.lock`,
		"if ! flock -s -n 9; then",
		'  echo "check_all: waiting for a sweep (VM-wide lock)"',
		`  if ! flock -s -w {CheckHost.LOCK_WAIT_S} 9; then echo "{m} busy"; exit {CheckHost.BUSY_EXIT}; fi`,
		"fi",
		'rm -f "$WAIT"',
		`git -C {main} fetch -q origin || exit 4`,
		'rm -rf "$RUN"',
		`git -C {main} worktree prune >/dev/null 2>&1`,
		`git -C {main} worktree add -q --detach "$RUN" {base} || exit 5`,
		'cd "$RUN" || exit 3',
		-- the base commit's guarded files go; the tar brings the local ones back (deletions and additions included)
		`git ls-files -z -- {guardedSpecs()} | grep -zvi '\\.md$' | xargs -0 -r rm -f`,
		`tar xzf /tmp/{word(tar)} -C "$RUN" || exit 7`,
		"git add -A >/dev/null 2>&1 || exit 8",
		"rokit install --no-trust-check >/dev/null || exit 6",
		`echo "{m} fingerprint $(lune run tools/guard_fingerprint)"`,
		testAll,
		"code=$?",
		`echo "{m} fingerprint-after $(lune run tools/guard_fingerprint)"`,
		`echo "{m} exit $code"`,
		"exit $code",
		"",
	}, "\n")
end

export type Remote = { busy: boolean, fp: string?, fpAfter: string?, exit: number? }

-- The remote run's result lines (ssh noise and test_all's own output around them are ignored).
function CheckHost.parseRemote(text: string): Remote
	local r: Remote = { busy = false }
	local m = CheckHost.MARK
	for line in string.gmatch(text, "[^\r\n]+") do
		if string.match(line, `^{m} busy%s*$`) then
			r.busy = true
		else
			local fpAfter = string.match(line, `^{m} fingerprint%-after%s+(%x+)%s*$`)
			local fp = string.match(line, `^{m} fingerprint%s+(%x+)%s*$`)
			local code = string.match(line, `^{m} exit%s+(%d+)%s*$`)
			if fpAfter then
				r.fpAfter = fpAfter
			elseif fp then
				r.fp = fp
			elseif code then
				r.exit = tonumber(code)
			end
		end
	end
	return r
end

-- The failing tests in test_all / tests/run output (`  - <file> > <test>: <error>` and load failures), deduplicated, in
-- order.
function CheckHost.failingTests(text: string): { string }
	local out = {}
	local seen: { [string]: boolean } = {}
	for line in string.gmatch(text, "[^\r\n]+") do
		local name = string.match(line, "^%s+%- (%S+%.spec%.luau > .-): ")
			or string.match(line, "^%s+%- (%S+%.spec%.luau): failed to load")
		if name and not seen[name] then
			seen[name] = true
			table.insert(out, name)
		end
	end
	return out
end

export type Verdict = { kind: "pass" | "fail" | "fallback", reason: string, failing: { string } }

-- What the remote step 4 means for this check. `fallback` = run step 4 locally instead (busy, unreachable, cut off);
-- `fail` = the check fails; `pass` = step 4 passed on exactly `localFp`.
function CheckHost.verdict(text: string, localFp: string): Verdict
	local r = CheckHost.parseRemote(text)
	if r.busy then
		return {
			kind = "fallback",
			reason = `the VM-wide lock stayed taken for {CheckHost.LOCK_WAIT_S} s`,
			failing = {},
		}
	end
	if r.exit == nil then
		return { kind = "fallback", reason = "the remote run did not finish (no exit line)", failing = {} }
	end
	if r.fp ~= localFp or r.fpAfter ~= localFp then
		return {
			kind = "fail",
			reason = `fingerprint mismatch: remote {r.fp or "none"} / after {r.fpAfter or "none"}, local {localFp}`,
			failing = {},
		}
	end
	if r.exit ~= 0 then
		local failing = CheckHost.failingTests(text)
		return {
			kind = "fail",
			reason = `remote test_all exit {r.exit} ({#failing} failing test(s))`,
			failing = failing,
		}
	end
	return { kind = "pass", reason = "remote test_all passed on the same fingerprint", failing = {} }
end

-- May check_all write the pass file? The guarded tree must be the one it fingerprinted at the start (no edit while the
-- checks, local or remote, ran), and a remote step 4 must have tested exactly that tree (`remoteFp`, nil = step 4 ran
-- locally).
function CheckHost.mayWritePass(before: string, after: string?, remoteFp: string?): boolean
	if after ~= before then
		return false
	end
	return remoteFp == nil or remoteFp == before
end

-- R-234: the paths whose change makes check_all run CI's `selftest` job (tools/test_coord_lint.py, ~1 min): the Claude
-- Code hooks in .claude/settings.json, the git / Claude hook scripts, and the coord lint with its own tests.
CheckHost.SELFTEST_PATTERNS = {
	"^%.claude/settings%.json$",
	"^tools/githooks/",
	"^tools/coord_lint%.py$",
	"^tools/test_coord_lint%.py$",
}

-- Does a change (`git diff --name-only origin/main` + the untracked files, one path per entry) need the selftest?
function CheckHost.selftestNeeded(paths: { string }): boolean
	for _, raw in paths do
		local p = (string.gsub(string.gsub(raw, "\\", "/"), "%s+$", ""))
		for _, pat in CheckHost.SELFTEST_PATTERNS do
			if string.find(p, pat) then
				return true
			end
		end
	end
	return false
end

return CheckHost
