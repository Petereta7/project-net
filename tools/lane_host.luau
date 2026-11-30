--!strict
-- T-121: the IO side of tests/LaneHost for the launchers (tools/start.ps1, tools/start-b.ps1) and the loop
-- (tools/coder-loop.ps1). Run from the clone's root. Every command prints one line; the PowerShell side treats a
-- failed run (no output) as "stay" / "do nothing", so a broken tool never stops or moves a loop.
--
--   lune run tools/lane_host check <lane> <computer>         MOVE <other> | STAY   (reads origin/main:coord/hosts/<lane>;
--                                                             run `git fetch` first)
--   lune run tools/lane_host origin-host <lane> <computer>   SAME | ANY | OTHER <name>   (origin/main:coord/hosts/<lane>,
--                                                             never the working tree: R-118; run `git fetch` first)
--   lune run tools/lane_host preflight                       OK | PUSH_WIP_FIRST <branch> <ahead> | STOP <reason>   (R-118:
--                                                             may a one-line commit go to main? run `git fetch` first)
--   lune run tools/lane_host verify-line <path>              VERIFIED | NOT <reason>   (R-118: after push + fetch, nothing
--                                                             unpushed and origin/main:<path> holds $NET_LANE_LINE)
--   lune run tools/lane_host secret-paths                    one staged path per line that looks like a secret (R-119)
--   lune run tools/lane_host branch <lane> <computer> <stamp>  a free wip/<lane>-<computer>[...] name
--   lune run tools/lane_host move-line <lane> <other> <branch|-> <time>   the CLAIMS-<lane>.md line for the leaving loop
--   lune run tools/lane_host moved-count <lane> <computer>   how many "Coder <lane> moved to <computer>" lines
--                                                             origin/main's CLAIMS-<lane>.md holds (T-123)
--   lune run tools/lane_host pick-apply <lane> <computer>    APPLY <ref> <sha> | NONE <reason>
--   lune run tools/lane_host mark-applied <lane> <sha>       remembers <sha> in .cache/wip-applied-<lane> (gitignored)
local fs = require("@lune/fs")
local process = require("@lune/process")
local LaneHost = require("../tests/LaneHost")

local function git(args: { string }): string?
	local ok, res = pcall(process.exec, "git", args)
	if not ok or not res.ok then
		return nil
	end
	return res.stdout
end

local function readFile(path: string): string?
	local ok, content = pcall(fs.readFile, path)
	if ok then
		return content
	end
	return nil
end

local function appliedPath(lane: string): string
	return `.cache/wip-applied-{string.upper(lane)}`
end

local args = process.args
local cmd = args[1]

local function need(n: number)
	if #args < n then
		print("usage: see the header of tools/lane_host.luau")
		process.exit(1)
	end
end

if cmd == "check" then
	need(3)
	local text = git({ "show", `origin/main:coord/hosts/{string.upper(args[2])}` }) -- nil when the file is missing
	local d = LaneHost.decide(text, args[3])
	print(if d.move then `MOVE {d.other}` else "STAY")
elseif cmd == "origin-host" then
	need(3)
	local host = LaneHost.parseHost(git({ "show", `origin/main:coord/hosts/{string.upper(args[2])}` }))
	local me = LaneHost.normalizeComputer(args[3])
	if host == nil then
		print("ANY")
	elseif host == me then
		print("SAME")
	else
		print(`OTHER {host}`)
	end
elseif cmd == "preflight" then
	local branch = git({ "rev-parse", "--abbrev-ref", "HEAD" })
	branch = if branch then (string.gsub(branch, "%s+$", "")) else nil
	local gitDir = git({ "rev-parse", "--git-dir" })
	if gitDir then
		local d = (string.gsub(gitDir, "%s+$", ""))
		for _, mid in { "rebase-merge", "rebase-apply", "MERGE_HEAD", "CHERRY_PICK_HEAD", "REVERT_HEAD" } do
			local p = `{d}/{mid}`
			if fs.isDir(p) or fs.isFile(p) then
				branch = "" -- half done: stop
			end
		end
	end
	local aheadText = git({ "rev-list", "--count", "origin/main..HEAD" })
	local ahead = if aheadText then tonumber((string.gsub(aheadText, "%s+$", ""))) else nil
	local status = git({ "status", "--porcelain" })
	local p = LaneHost.preflight(branch, ahead, status ~= nil and string.match(status, "%S") ~= nil)
	if p == "ok" then
		print("OK")
	elseif p == "push_wip_first" then
		print(`PUSH_WIP_FIRST {branch} {ahead}`)
	else
		local why = if branch == nil or ahead == nil
			then "git failed (no branch / origin/main)"
			elseif branch == "" then "a rebase / merge is half done"
			elseif branch == "HEAD" then "detached HEAD"
			elseif
				ahead > 0 or string.sub(branch, 1, 4) == "wip/"
			then `{branch} has uncommitted changes and unpushed work`
			else `on branch {branch}, not main`
		print(`STOP {why}`)
	end
elseif cmd == "verify-line" then
	need(2)
	local line = process.env.NET_LANE_LINE or ""
	local aheadText = git({ "rev-list", "--count", "origin/main..HEAD" })
	local ahead = if aheadText then tonumber((string.gsub(aheadText, "%s+$", ""))) else nil
	local onOrigin = LaneHost.hasLine(git({ "show", `origin/main:{args[2]}` }), line)
	if LaneHost.pushVerified(ahead, onOrigin) then
		print("VERIFIED")
	else
		print(`NOT ahead={ahead or "?"} line-on-origin={onOrigin}`)
	end
elseif cmd == "secret-paths" then
	local out = git({ "-c", "core.quotepath=off", "diff", "--cached", "--name-only", "-z" }) or ""
	local paths = {}
	for path in string.gmatch(out, "[^%z]+") do
		table.insert(paths, path)
	end
	for _, hit in LaneHost.secretPaths(paths) do
		print(hit)
	end
elseif cmd == "branch" then
	need(4)
	local out = git({ "branch", "-a", "--format=%(refname)" }) or ""
	local existing = {}
	for line in string.gmatch(out, "[^\r\n]+") do
		table.insert(existing, line)
	end
	-- the remote may hold names this clone hasn't fetched
	local remote = git({ "ls-remote", "--heads", "origin", "wip/*" }) or ""
	for ref in string.gmatch(remote, "%s(refs/heads/%S+)") do
		table.insert(existing, ref)
	end
	print(LaneHost.wipBranchName(args[2], args[3], existing, args[4]))
elseif cmd == "move-line" then
	need(5)
	local claims = readFile(`coord/coder/CLAIMS-{string.upper(args[2])}.md`) or ""
	local branch = if args[4] == "-" then nil else args[4]
	print(LaneHost.moveLine(args[2], LaneHost.openClaim(claims, args[2]), args[3], branch, args[5]))
elseif cmd == "moved-count" then
	need(3)
	print(
		tostring(
			LaneHost.movedCount(
				git({ "show", `origin/main:coord/coder/CLAIMS-{string.upper(args[2])}.md` }) or "",
				args[2],
				args[3]
			)
		)
	)
elseif cmd == "pick-apply" then
	need(3)
	local status = git({ "status", "--porcelain" })
	if status == nil then
		print("NONE git status failed")
		process.exit(0)
	end
	local refsOut = git({
		"for-each-ref",
		"--sort=-committerdate",
		"--format=%(refname) %(objectname)",
		"refs/remotes/origin/wip/",
	}) or ""
	local refs: { LaneHost.Ref } = {}
	for name, sha in string.gmatch(refsOut, "(%S+) (%x+)") do
		table.insert(refs, { name = name, sha = sha })
	end
	local applied: { [string]: boolean } = {}
	for sha in string.gmatch(readFile(appliedPath(args[2])) or "", "%x+") do
		applied[sha] = true
	end
	local p = LaneHost.pickApply(args[2], args[3], string.match(status, "%S") == nil, refs, applied)
	if p.apply then
		print(`APPLY {p.apply.name} {p.apply.sha}`)
	else
		print(`NONE {p.reason}`)
	end
elseif cmd == "mark-applied" then
	need(3)
	if not fs.isDir(".cache") then
		fs.writeDir(".cache")
	end
	local path = appliedPath(args[2])
	fs.writeFile(path, (readFile(path) or "") .. args[3] .. "\n")
	print("OK")
else
	print("usage: see the header of tools/lane_host.luau")
	process.exit(1)
end
