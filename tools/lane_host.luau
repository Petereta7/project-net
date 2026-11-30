--!strict
-- T-121: the IO side of tests/LaneHost for the launchers (tools/start.ps1, tools/start-b.ps1) and the loop
-- (tools/coder-loop.ps1). Run from the clone's root. Every command prints one line; the PowerShell side treats a
-- failed run (no output) as "stay" / "do nothing", so a broken tool never stops or moves a loop.
--
--   lune run tools/lane_host check <lane> <computer>         MOVE <other> | STAY   (reads origin/main:coord/hosts/<lane>;
--                                                             run `git fetch` first)
--   lune run tools/lane_host local <lane> <computer>         SAME | ANY | OTHER <name>   (the local coord/hosts/<lane>)
--   lune run tools/lane_host branch <lane> <computer> <stamp>  a free wip/<lane>-<computer>[...] name
--   lune run tools/lane_host move-line <lane> <other> <branch|-> <time>   the CLAIMS.md line for the leaving loop
--   lune run tools/lane_host moved-count <lane> <computer>   how many "Coder <lane> moved to <computer>" lines
--                                                             origin/main's CLAIMS.md holds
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
elseif cmd == "local" then
	need(3)
	local host = LaneHost.parseHost(readFile(`coord/hosts/{string.upper(args[2])}`))
	local me = LaneHost.normalizeComputer(args[3])
	if host == nil then
		print("ANY")
	elseif host == me then
		print("SAME")
	else
		print(`OTHER {host}`)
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
	local claims = readFile("coord/coder/CLAIMS.md") or ""
	local branch = if args[4] == "-" then nil else args[4]
	print(LaneHost.moveLine(args[2], LaneHost.openClaim(claims, args[2]), args[3], branch, args[5]))
elseif cmd == "moved-count" then
	need(3)
	print(
		tostring(
			LaneHost.movedCount(git({ "show", "origin/main:coord/coder/CLAIMS.md" }) or "", args[2], args[3])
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
