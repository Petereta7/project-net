--!strict
-- T-113: Claude Code PreToolUse hook (matcher Bash|PowerShell, .claude/settings.json). Reads the hook's JSON on stdin;
-- if the tool call runs `git commit` while guarded code (src / tests / tools / .github / tool configs, not *.md)
-- differs from the tree the last `lune run tools/check_all` passed, it exits 2 with the reason on stderr, which
-- Claude Code turns into a refused tool call. Everything else (not a commit, coord / docs-only changes, a tree that
-- matches .cache/checks/pass, `lune run tools/check_all && git commit`) exits 0 at once. R-195: a commit with a changed
-- coord/coder/STATUS-<lane>.md that fails CoordFiles.lintStatus is refused too (CI's CoordFiles.spec row lints it). The logic is
-- tests/CommitGuard (pure); this file is only the IO.
--
-- Manual use (any shell, from the repo root):  echo '{"tool_input":{"command":"git commit -m x"}}' | lune run tools/hook_commit_guard
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local stdio = require("@lune/stdio")
local CommitGuard = require("../tests/CommitGuard")
local deps = require("./GuardDeps")

local raw = stdio.readToEnd()
local okJson, payload = pcall(serde.decode, "json", raw)
local command = ""
if okJson and type(payload) == "table" and type(payload.tool_input) == "table" then
	local c = payload.tool_input.command
	if type(c) == "string" then
		command = c
	end
end

-- Fast path: most tool calls aren't commits; don't touch git for them.
if not CommitGuard.isCommitCommand(command) then
	process.exit(0)
end

local changed = CommitGuard.changedPaths(deps)
if changed == nil then
	stdio.ewrite(
		"commit guard: `git status` failed, so the guard can't tell what changed; run from the repo root.\n"
	)
	process.exit(2)
end
assert(changed, "commit guard: git status output")

local current: string? = nil
local pass: string? = nil
if CommitGuard.needsCheck(changed) then
	current = CommitGuard.currentFingerprint(deps)
	if fs.isFile(CommitGuard.PASS_FILE) then
		pass = CommitGuard.parsePass(fs.readFile(CommitGuard.PASS_FILE))
	end
end

-- R-195: STATUS files aren't in the fingerprint but CI lints them; lint the changed ones here.
local statusProblems = CommitGuard.statusProblems(changed, deps.readFile)

local d = CommitGuard.decide({
	command = command,
	changed = changed,
	current = current,
	pass = pass,
	statusProblems = statusProblems,
})
if d.allow then
	process.exit(0)
end
stdio.ewrite(`commit guard (T-113): {d.reason}\n`)
process.exit(2)
