--!strict
-- T-113: every pre-commit check from CLAUDE.md, in order, then the commit guard's pass file.
--   1. stylua --check src tests   2. selene src   3. tools/analyze.sh (luau-lsp, as CI)
--   4. lune run tools/test_all (the whole suite in parallel; = a plain tests/run)   5. rojo build
-- It stops at the first failing check. On a full pass it writes .cache/checks/pass = the guarded tree's fingerprint
-- (tests/CommitGuard), taken before the checks and re-taken after: if a guarded file changed while the checks ran,
-- nothing is written. The PreToolUse hook (tools/hook_commit_guard) then allows `git commit` until guarded code
-- changes again (any edit, or a rebase that brings in other code). Each check's result line is printed so STATUS can
-- quote them; full logs go to .cache/checks/<step>.log.
--
-- Usage (repo root): lune run tools/check_all
local fs = require("@lune/fs")
local process = require("@lune/process")
local DateTime = require("@lune/datetime")
local CommitGuard = require("../tests/CommitGuard")
local deps = require("./GuardDeps")

if #process.args > 0 then
	print("usage: lune run tools/check_all   (no arguments: it always runs every check)")
	process.exit(2)
end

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
	{ name = "analyze", program = bashPath(), args = { "tools/analyze.sh" }, lines = 2 },
	{ name = "test_all", program = "lune", args = { "run", "tools/test_all" }, lines = 0 },
	{
		name = "rojo",
		program = "rojo",
		args = { "build", "default.project.json", "-o", "build.rbxl" },
		lines = 1,
	},
}

local before = CommitGuard.currentFingerprint(deps)
if before == nil then
	print("check_all: `git ls-files` failed; run from the repo root")
	process.exit(1)
end

local t0 = nowSecs()
for _, s in STEPS do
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
		print(`[check_all] FAIL at {s.name} (exit {code}); log {LOG_DIR}/{s.name}.log. No pass written.`)
		process.exit(1)
	end
end

local after = CommitGuard.currentFingerprint(deps)
if after ~= before then
	print("[check_all] guarded files changed while the checks ran: no pass written; run it again")
	process.exit(1)
end
assert(after)
local _, head = deps.exec("git", { "rev-parse", "--short", "HEAD" })
fs.writeFile(
	CommitGuard.PASS_FILE,
	`{after}\n# all checks passed {DateTime.now():toIsoDate()} on HEAD {(string.gsub(head, "%s+", ""))} ({string.format(
		"%.0f",
		nowSecs() - t0
	)} s)\n`
)
print(
	`[check_all] PASS: all 5 checks ({string.format("%.0f", nowSecs() - t0)} s); fingerprint {string.sub(
		after,
		1,
		12
	)} written to {CommitGuard.PASS_FILE}`
)
