--!strict
-- T-121: which computer runs a Coder lane (coord/hosts/<lane>), and the pure rules the launchers and
-- tools/coder-loop.ps1 follow when a lane moves between the human's PC and laptop. The IO (git, files) is in
-- tools/lane_host.luau; the PowerShell scripts call that tool, so these rules are the ones that actually run.
--
-- Host file: one line, `<COMPUTERNAME> @ <time>`. A missing, empty or garbage file means "any computer".
-- WIP branches: `wip/<lane>-<computer>`, or `wip/<lane>-<computer>-<yyyymmdd-hhmm>[-n]` when that name is taken
-- (never force-push over an old one).

local LaneHost = {}

local function trim(s: string): string
	return (string.gsub(s, "^%s+", ""):gsub("%s+$", ""))
end

-- A Windows computer name: letters, digits, '-' and '_' (NetBIOS names are at most 15 characters; DNS host names
-- can be longer, so allow up to 63). Upper-cased: %COMPUTERNAME% is always upper case.
function LaneHost.normalizeComputer(name: string?): string?
	if type(name) ~= "string" then
		return nil
	end
	local n = trim(name)
	if n == "" or #n > 63 or not string.match(n, "^[%w_%-]+$") then
		return nil
	end
	return string.upper(n)
end

-- The computer a host file names, or nil for "any computer" (missing / empty / garbage).
function LaneHost.parseHost(text: string?): string?
	if type(text) ~= "string" then
		return nil
	end
	local first = string.match(text, "^[^\r\n]*") or ""
	local name = string.match(first, "^([^@]*)") or ""
	return LaneHost.normalizeComputer(name)
end

function LaneHost.hostLine(computer: string, time: string): string
	return `{string.upper(computer)} @ {time}\n`
end

export type Decision = { move: boolean, other: string? }

-- Should the loop on `this` computer leave? Only when the host file names a different, valid computer.
function LaneHost.decide(hostText: string?, this: string): Decision
	local host = LaneHost.parseHost(hostText)
	local me = LaneHost.normalizeComputer(this)
	if host == nil or me == nil or host == me then
		return { move = false }
	end
	return { move = true, other = host }
end

local function stripRemote(ref: string): string
	local r = trim(ref)
	r = string.gsub(r, "^%*%s*", "")
	r = string.gsub(r, "^refs/heads/", "")
	r = string.gsub(r, "^refs/remotes/origin/", "")
	r = string.gsub(r, "^remotes/origin/", "")
	r = string.gsub(r, "^origin/", "")
	return r
end

-- A free WIP branch name for this lane + computer, given every existing local / remote branch name (any form:
-- `wip/x`, `origin/wip/x`, `remotes/origin/wip/x`, `refs/heads/wip/x`). `stamp` is `yyyymmdd-hhmm`.
function LaneHost.wipBranchName(lane: string, computer: string, existing: { string }, stamp: string): string
	local taken: { [string]: boolean } = {}
	for _, ref in existing do
		taken[stripRemote(ref)] = true
	end
	local base = `wip/{string.upper(lane)}-{string.upper(computer)}`
	if not taken[base] then
		return base
	end
	local stamped = `{base}-{stamp}`
	if not taken[stamped] then
		return stamped
	end
	local n = 2
	while taken[`{stamped}-{n}`] do
		n += 1
	end
	return `{stamped}-{n}`
end

-- The computer a WIP branch came from (`wip/<lane>-<computer>[-<yyyymmdd>-<hhmm>[-n]]`), or nil when the branch
-- isn't this lane's. Computer names can hold '-', so only a trailing date stamp is cut off.
function LaneHost.branchComputer(lane: string, ref: string): string?
	local name = stripRemote(ref)
	local prefix = `wip/{string.upper(lane)}-`
	if string.sub(name, 1, #prefix) ~= prefix then
		return nil
	end
	local rest = string.sub(name, #prefix + 1)
	rest = string.gsub(rest, "%-%d%d%d%d%d%d%d%d%-%d%d%d%d%-%d+$", "")
	rest = string.gsub(rest, "%-%d%d%d%d%d%d%d%d%-%d%d%d%d$", "")
	return LaneHost.normalizeComputer(rest)
end

-- The lane's open claim in CLAIMS.md: the item of its last `claimed by <lane>` line, unless a later line releases
-- that item for this lane (`... claim released by <lane>`). nil = nothing open.
function LaneHost.openClaim(claimsText: string, lane: string): string?
	local L = string.upper(lane)
	local item: string? = nil
	for line in string.gmatch(claimsText, "[^\r\n]+") do
		if string.find(line, `claim released by {L}`, 1, true) then
			local released = trim(string.match(line, "^(.-)%s+claim released by") or "")
			if item ~= nil and string.sub(item, 1, #released) == released then
				item = nil
			end
		elseif string.find(line, `claimed by {L} @`, 1, true) then
			local before = string.match(line, "^(.-)%s+claimed by") or ""
			local short = string.match(before, "^(.-)%s+%(") or before
			item = trim(short)
		end
	end
	return item
end

local function wipNote(branch: string?): string
	if branch then
		return `WIP on {branch}`
	end
	return "no WIP"
end

-- The line the leaving loop appends to CLAIMS.md. Both forms hold "Coder <lane> moved to <other>", which the
-- arriving launcher counts (movedCount) to know the old computer has handed over.
function LaneHost.moveLine(lane: string, item: string?, other: string, branch: string?, time: string): string
	local L = string.upper(lane)
	local O = string.upper(other)
	if item then
		return `{item} claim released by {L} (Coder {L} moved to {O}; {wipNote(branch)}) @ {time}`
	end
	return `Coder {L} moved to {O} (no open claim; {wipNote(branch)}) @ {time}`
end

function LaneHost.movedCount(claimsText: string, lane: string, computer: string): number
	local needle = `Coder {string.upper(lane)} moved to {string.upper(computer)}`
	local n = 0
	for line in string.gmatch(claimsText, "[^\r\n]+") do
		-- the name must end there: "moved to PC" must not count "moved to PC2"
		local s, e = string.find(line, needle, 1, true)
		if s and not string.match(string.sub(line, e + 1, e + 1), "[%w_%-]") then
			n += 1
		end
	end
	return n
end

export type Ref = { name: string, sha: string }
export type ApplyPick = { apply: Ref?, reason: string }

-- Which WIP branch the launcher applies: the newest (refs come newest first) of this lane's branches from another
-- computer, only into a clean clone, never one already applied here (`applied` holds the shas applied before).
function LaneHost.pickApply(
	lane: string,
	computer: string,
	clean: boolean,
	refs: { Ref },
	applied: { [string]: boolean }
): ApplyPick
	local me = LaneHost.normalizeComputer(computer)
	local candidate: Ref? = nil
	for _, ref in refs do
		local from = LaneHost.branchComputer(lane, ref.name)
		if from ~= nil and from ~= me then
			candidate = ref
			break
		end
	end
	if candidate == nil then
		return { reason = "no WIP branch from another computer" }
	end
	if applied[candidate.sha] then
		return { reason = `already applied {stripRemote(candidate.name)} @ {string.sub(candidate.sha, 1, 7)}` }
	end
	if not clean then
		return {
			reason = `the clone has uncommitted changes; not applying {stripRemote(candidate.name)} (apply it by hand)`,
		}
	end
	return { apply = candidate, reason = `apply {stripRemote(candidate.name)}` }
end

-- R-118: may the launcher / the leaving loop write a one-line commit to main? `branch` is
-- `git rev-parse --abbrev-ref HEAD` ("HEAD" = detached; the IO side passes "" while a rebase / merge / cherry-pick
-- is half done), `ahead` = `git rev-list --count origin/main..HEAD` after a fetch, `dirty` = uncommitted changes.
--   ok             main, nothing unpushed. Uncommitted files are fine (a resumed WIP in the launcher's clone): the
--                  one-line commit names only its own path and a failed try is undone with `reset --keep`.
--   push_wip_first a clean wip/* branch (a hand-over whose push failed), or main with unpushed commits: push that
--                  work to a wip branch first, then go back to main = origin/main.
--   stop           anything else (detached, mid-rebase, another branch, unpushed commits + uncommitted files):
--                  write nothing to main; the human looks.
export type Preflight = "ok" | "push_wip_first" | "stop"

function LaneHost.preflight(branch: string?, ahead: number?, dirty: boolean): Preflight
	if
		type(branch) ~= "string"
		or branch == ""
		or branch == "HEAD"
		or type(ahead) ~= "number"
		or ahead < 0
	then
		return "stop"
	end
	if branch == "main" then
		if ahead == 0 then
			return "ok"
		end
		return if dirty then "stop" else "push_wip_first"
	end
	if string.sub(branch, 1, 4) == "wip/" then
		return if dirty then "stop" else "push_wip_first"
	end
	return "stop"
end

-- R-118: a generated one-line push counts only when, after a fresh fetch, nothing is left unpushed and origin/main's
-- file holds the line (`git push` answers "Everything up-to-date" with exit 0 from a half-done rebase).
function LaneHost.pushVerified(aheadAfter: number?, lineOnOrigin: boolean): boolean
	return aheadAfter == 0 and lineOnOrigin == true
end

-- Does origin's text hold `line` as a whole line (CRLF or LF)?
function LaneHost.hasLine(text: string?, line: string): boolean
	if type(text) ~= "string" then
		return false
	end
	local want = trim(line)
	if want == "" then
		return false
	end
	for l in string.gmatch(text, "[^\r\n]+") do
		if trim(l) == want then
			return true
		end
	end
	return false
end

-- R-119: paths that look like secrets (the .gitignore patterns, case-insensitive, matched like git does for a
-- pattern without a slash: against any one path component; `secrets/` = any directory of that name).
local SECRET_NAME_PATTERNS = {
	"^%.env$", -- .env
	"^%.env%..+$", -- .env.*
	"roblosecurity", -- *.ROBLOSECURITY*
	"%.pem$", -- *.pem
	"%.key$", -- *.key
	"api.*key", -- *api*key*
}

function LaneHost.isSecretPath(path: string): boolean
	local p = string.lower((string.gsub(trim(path), "\\", "/")))
	local parts = {}
	for part in string.gmatch(p, "[^/]+") do
		table.insert(parts, part)
	end
	for i, part in parts do
		if part == "secrets" and i < #parts then
			return true
		end
		for _, pat in SECRET_NAME_PATTERNS do
			if string.find(part, pat) then
				return true
			end
		end
	end
	return false
end

-- The staged paths Move-LaneAway must not push (it unstages each and prints "not moved (looks like a secret)").
function LaneHost.secretPaths(paths: { string }): { string }
	local hits = {}
	for _, path in paths do
		if trim(path) ~= "" and LaneHost.isSecretPath(path) then
			table.insert(hits, trim(path))
		end
	end
	return hits
end

return LaneHost
