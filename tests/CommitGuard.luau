--!strict
-- T-113: the pure half of the commit guard. tools/check_all writes `.cache/checks/pass` = the guarded tree's
-- fingerprint after a full pass; the PreToolUse hook (tools/hook_commit_guard, wired in .claude/settings.json) runs
-- this module's `decide` before every Bash / PowerShell tool call and refuses a `git commit` while guarded code differs
-- from the last fully checked tree. tests/CommitGuard.spec.luau holds the rows.
--
-- Guarded = the files the checks read: everything under src/ tests/ tools/ .github/ plus the root tool configs and
-- every root `*.project.json` (R-092), minus *.md. coord/**, docs/** and any *.md never need a check, so a coord / docs-only commit is
-- allowed, except that a changed coord/coder/STATUS-<lane>.md must pass CoordFiles.lintStatus (R-195; statusProblems below).
--
-- The fingerprint is a hash of the guarded working-tree files' paths and exact bytes (tracked + untracked, not
-- ignored). It doesn't depend on HEAD, so committing checked code leaves it unchanged (the STATUS commit right after
-- is still allowed), while any edit (even whitespace) or a rebase that brings in others' code changes it.

local CoordFiles = require("./CoordFiles")

local CommitGuard = {}

CommitGuard.GUARDED_DIRS = { "src", "tests", "tools", ".github" }
CommitGuard.GUARDED_FILES = { "default.project.json", "rokit.toml", "selene.toml", "stylua.toml" }
-- R-092: any Rojo project file at the repo root (default / engine-test / future ones); `:(glob)` keeps `*` from
-- matching a `/`, so only the root is listed.
CommitGuard.GUARDED_ROOT_SUFFIX = ".project.json"
CommitGuard.GUARDED_ROOT_PATHSPEC = ":(glob)*.project.json"
CommitGuard.PASS_FILE = ".cache/checks/pass"
CommitGuard.DENY_MESSAGE = "code changed since the last full check: run `lune run tools/check_all`"

export type File = { path: string, content: string? } -- content nil = listed but missing on disk (deleted)
export type Decision = { allow: boolean, reason: string }
export type Deps = {
	exec: (program: string, args: { string }) -> (boolean, string),
	readFile: (path: string) -> string?,
	hash: (text: string) -> string,
}

-- "./src\\x.luau" / "\"src/x.luau\"" -> "src/x.luau"
function CommitGuard.normPath(p: string): string
	local s = string.gsub(p, "\\", "/")
	s = string.gsub(s, '^"(.*)"$', "%1")
	while string.sub(s, 1, 2) == "./" do
		s = string.sub(s, 3)
	end
	return s
end

function CommitGuard.isGuarded(path: string): boolean
	local p = CommitGuard.normPath(path)
	if string.lower(string.sub(p, -3)) == ".md" then
		return false
	end
	for _, d in CommitGuard.GUARDED_DIRS do
		if string.sub(p, 1, #d + 1) == d .. "/" then
			return true
		end
	end
	for _, f in CommitGuard.GUARDED_FILES do
		if p == f then
			return true
		end
	end
	local suffix = CommitGuard.GUARDED_ROOT_SUFFIX
	if
		not string.find(p, "/", 1, true)
		and #p > #suffix
		and string.lower(string.sub(p, -#suffix)) == suffix
	then
		return true
	end
	return false
end

function CommitGuard.needsCheck(changed: { string }): boolean
	for _, p in changed do
		if CommitGuard.isGuarded(p) then
			return true
		end
	end
	return false
end

-- `git status --porcelain=v1 -z -uall` -> every path it names (both sides of a rename / copy).
function CommitGuard.parseStatus(z: string): { string }
	local out = {}
	local parts = string.split(z, "\0")
	local i = 1
	while i <= #parts do
		local entry = parts[i]
		if #entry >= 4 then
			local xy = string.sub(entry, 1, 2)
			table.insert(out, string.sub(entry, 4))
			if string.find(xy, "[RC]") then
				-- the original path follows as its own NUL-terminated field
				i += 1
				if parts[i] and parts[i] ~= "" then
					table.insert(out, parts[i])
				end
			end
		end
		i += 1
	end
	return out
end

-- The exact bytes that get hashed: sorted by path, each file as path, length and content (a missing file is marked
-- apart from an empty one), so any content change, rename, addition or deletion changes the string.
function CommitGuard.fingerprintInput(files: { File }): string
	local sorted = table.clone(files)
	table.sort(sorted, function(a, b)
		return a.path < b.path
	end)
	local buf = {}
	for _, f in sorted do
		local c = f.content
		if c == nil then
			table.insert(buf, `{f.path}\0deleted\0`)
		else
			table.insert(buf, `{f.path}\0{#c}\0{c}\0`)
		end
	end
	return table.concat(buf)
end

function CommitGuard.fingerprint(files: { File }, hash: (string) -> string): string
	return hash(CommitGuard.fingerprintInput(files))
end

-- The pass file: first line = fingerprint (the rest is a note for humans).
function CommitGuard.parsePass(text: string?): string?
	if text == nil then
		return nil
	end
	local first = string.match(text, "^%s*([%w]+)")
	return first
end

-- Shell splitting, enough for the commands coders type: separators && || ; | & and newlines, quotes kept together.
type Segment = { words: { string }, sepBefore: string }

local function segments(cmd: string): { Segment }
	local segs: { Segment } = {}
	local words: { string } = {}
	local word = ""
	local inWord = false
	local quote: string? = nil
	local sepBefore = ""
	local function endWord()
		if inWord then
			table.insert(words, word)
		end
		word = ""
		inWord = false
	end
	local function endSeg(sep: string)
		endWord()
		if #words > 0 then
			table.insert(segs, { words = words, sepBefore = sepBefore })
		end
		words = {}
		sepBefore = sep
	end
	local i = 1
	local n = #cmd
	while i <= n do
		local c = string.sub(cmd, i, i)
		if quote then
			if c == quote then
				quote = nil
			else
				word ..= c
			end
		elseif c == '"' or c == "'" then
			quote = c
			inWord = true
		elseif c == " " or c == "\t" then
			endWord()
		elseif c == "\n" or c == "\r" or c == ";" or c == "(" or c == ")" or c == "{" or c == "}" then
			endSeg(";")
		elseif c == "&" or c == "|" then
			local two = string.sub(cmd, i, i + 1)
			if two == "&&" or two == "||" then
				endSeg(two)
				i += 1
			else
				endSeg(c)
			end
		else
			word ..= c
			inWord = true
		end
		i += 1
	end
	endSeg("")
	return segs
end

local GIT_OPTS_WITH_VALUE = {
	["-C"] = true,
	["-c"] = true,
	["--git-dir"] = true,
	["--work-tree"] = true,
	["--namespace"] = true,
}

local function isGitWord(w: string): boolean
	local lw = string.lower(CommitGuard.normPath(w))
	return lw == "git" or lw == "git.exe" or string.sub(lw, -4) == "/git" or string.sub(lw, -8) == "/git.exe"
end

-- The git subcommand a segment runs, or nil if it isn't a git call.
local function gitSubcommand(words: { string }): string?
	local i = 1
	-- leading VAR=value assignments
	while words[i] and string.match(words[i], "^[%a_][%w_]*=") do
		i += 1
	end
	if not words[i] or not isGitWord(words[i]) then
		return nil
	end
	i += 1
	while words[i] do
		local w = words[i]
		if GIT_OPTS_WITH_VALUE[w] then
			i += 2
		elseif string.sub(w, 1, 1) == "-" then
			i += 1
		else
			return w
		end
	end
	return nil
end

local function runsCheckAll(words: { string }): boolean
	for _, w in words do
		local p = CommitGuard.normPath(w)
		if p == "tools/check_all" or p == "tools/check_all.luau" then
			return true
		end
	end
	return false
end

-- R-092: the segments that may sit between `check_all` and the commit. The hook runs before the whole command, so
-- it can only trust the chain's shape: anything that could write the tree after the check (a formatter, sed, a
-- generator, `tune_apply`, `cd` into another repo, ...) ends the chain. Staging and read-only git calls stay in it.
local CHAIN_GIT_OK = { add = true, status = true, diff = true, log = true }
local CHAIN_PLAIN_OK = { echo = true }

-- A word that redirects output (`>`, `>>`, `2>`) or a git `--output` option can write a file, even from echo / git log.
local function writesFile(words: { string }): boolean
	for _, w in words do
		if string.find(w, ">", 1, true) or string.sub(w, 1, 8) == "--output" then
			return true
		end
	end
	return false
end

local function stripAssignments(words: { string }): number
	local i = 1
	while words[i] and string.match(words[i], "^[%a_][%w_]*=") do
		i += 1
	end
	return i
end

-- May this segment run between a passed check_all and the commit without ending the chain?
local function chainSafe(words: { string }): boolean
	if writesFile(words) then
		return false
	end
	local sub = gitSubcommand(words)
	if sub ~= nil then
		if CHAIN_GIT_OK[sub] then
			return true
		end
		if sub == "rm" then
			-- only `git rm --cached` (index only); a plain `git rm` deletes files
			for _, w in words do
				if w == "--cached" then
					return true
				end
			end
		end
		return false
	end
	local first = words[stripAssignments(words)]
	return first ~= nil and CHAIN_PLAIN_OK[string.lower(first)] == true
end

export type CommitInfo = { commits: boolean, afterCheckAll: boolean }

-- Does the command run `git commit`? afterCheckAll = every commit in it comes after a `lune run tools/check_all`
-- joined by `&&` only, with nothing but staging / read-only segments in between (R-092), so the commit runs only if
-- the full check passed and wrote the pass file for this very tree.
function CommitGuard.commitInfo(cmd: string): CommitInfo
	local segs = segments(cmd)
	local commits = false
	local allAfterCheck = true
	local checkChain = false -- a check_all earlier in an unbroken && chain of chain-safe segments
	for _, seg in segs do
		if seg.sepBefore ~= "&&" then
			checkChain = false
		end
		local isCommit = gitSubcommand(seg.words) == "commit"
		if runsCheckAll(seg.words) then
			-- `check_all > src/x` would write after the check; such a segment starts no chain
			checkChain = not writesFile(seg.words)
		elseif isCommit then
			commits = true
			if not checkChain then
				allAfterCheck = false
			end
		elseif not chainSafe(seg.words) then
			checkChain = false
		end
	end
	return { commits = commits, afterCheckAll = commits and allAfterCheck }
end

function CommitGuard.isCommitCommand(cmd: string): boolean
	return CommitGuard.commitInfo(cmd).commits
end

export type DecideInput = {
	command: string,
	changed: { string }, -- every path `git status` names (staged, unstaged, untracked)
	current: string?, -- the guarded tree's fingerprint now
	pass: string?, -- the fingerprint in .cache/checks/pass, nil if none
	statusProblems: { string }?, -- R-195: CommitGuard.statusProblems for the changed STATUS files (nil = none)
}

-- R-195: a changed `coord/coder/STATUS-<lane>.md`. STATUS is written after check_all passes and *.md is not guarded,
-- so the fingerprint can't see it; but CoordFiles.spec lints these files in CI's full suite (450d06f: CI red on a
-- heading check_all never saw). The guard lints them itself at commit time, so that row can't fail only in CI.
CommitGuard.STATUS_PATTERN = "^coord/coder/STATUS%-([ABC])%.md$"
CommitGuard.STATUS_DENY = "STATUS lint (tests/CoordFiles.lintStatus, R-195)"

-- Every lint problem in the changed STATUS files, as "<path>: <problem>" ({} = clean; a deleted file has none).
function CommitGuard.statusProblems(changed: { string }, readFile: (path: string) -> string?): { string }
	local out: { string } = {}
	local seen: { [string]: boolean } = {}
	for _, raw in changed do
		local p = CommitGuard.normPath(raw)
		local lane = string.match(p, CommitGuard.STATUS_PATTERN)
		if lane and not seen[p] then
			seen[p] = true
			local text = readFile(p)
			if text ~= nil then
				for _, problem in CoordFiles.lintStatus(text, lane) do
					table.insert(out, `{p}: {problem}`)
				end
			end
		end
	end
	return out
end

function CommitGuard.decide(input: DecideInput): Decision
	local info = CommitGuard.commitInfo(input.command)
	if not info.commits then
		return { allow = true, reason = "not a commit" }
	end
	local sp = input.statusProblems
	if sp ~= nil and #sp > 0 then
		return { allow = false, reason = `{CommitGuard.STATUS_DENY}: {table.concat(sp, "; ")}` }
	end
	if info.afterCheckAll then
		return { allow = true, reason = "the commit runs only after tools/check_all passes" }
	end
	if not CommitGuard.needsCheck(input.changed) then
		return { allow = true, reason = "only coord / docs / *.md changed" }
	end
	if input.current ~= nil and input.pass ~= nil and input.current == input.pass then
		return { allow = true, reason = "the guarded tree is the one the last full check passed" }
	end
	return { allow = false, reason = CommitGuard.DENY_MESSAGE }
end

-- IO through injected deps (real ones in tools/, fakes in the spec).

function CommitGuard.changedPaths(deps: Deps): { string }?
	local ok, out = deps.exec("git", { "status", "--porcelain=v1", "-z", "-uall" })
	if not ok then
		return nil
	end
	return CommitGuard.parseStatus(out)
end

function CommitGuard.guardedFiles(deps: Deps): { File }?
	local spec = { "ls-files", "-z", "--cached", "--others", "--exclude-standard", "--" }
	for _, d in CommitGuard.GUARDED_DIRS do
		table.insert(spec, d)
	end
	for _, f in CommitGuard.GUARDED_FILES do
		table.insert(spec, f)
	end
	table.insert(spec, CommitGuard.GUARDED_ROOT_PATHSPEC)
	local ok, out = deps.exec("git", spec)
	if not ok then
		return nil
	end
	local seen: { [string]: boolean } = {}
	local files: { File } = {}
	for _, p in string.split(out, "\0") do
		if p ~= "" and not seen[p] and CommitGuard.isGuarded(p) then
			seen[p] = true -- ls-files repeats a path with unmerged stages
			table.insert(files, { path = p, content = deps.readFile(p) })
		end
	end
	return files
end

function CommitGuard.currentFingerprint(deps: Deps): string?
	local files = CommitGuard.guardedFiles(deps)
	if files == nil then
		return nil
	end
	return CommitGuard.fingerprint(files, deps.hash)
end

return CommitGuard
