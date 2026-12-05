--!strict
-- T-174 part 2 (plan U1): the IO side of tests/IdleGate for tools/coder-loop.ps1 / .sh. Costs 0 tokens (git + one
-- GitHub API call at most every 1-5 min).
--   lune run tools/idle_gate mark <lane> [opts]   fetch, record origin/main as the lane's last-seen sha (iteration start)
--   lune run tools/idle_gate poll <lane> [opts]   fetch, print "wake <reason>" or "sleep <reason>" (see tests/IdleGate)
-- opts (dry runs): --repo <dir> (git runs there; default: here)  --state <file> (default .cache/idlegate-<lane>)
--                  --checks-file <json> (stands in for GitHub's check-runs body, checked on every poll)  --no-red
-- Any failure prints a "sleep gate error ..." line and exits 0, so a broken gate never wakes or breaks a loop.
local fs = require("@lune/fs")
local process = require("@lune/process")
local serde = require("@lune/serde")
local IdleGate = require("../tests/IdleGate")

local args = process.args
local cmd, lane = args[1], args[2]
if (cmd ~= "mark" and cmd ~= "poll") or not lane or not string.match(lane, "^%u$") then
	print(
		"usage: lune run tools/idle_gate mark|poll <lane> [--repo dir] [--state file] [--checks-file json] [--no-red]"
	)
	process.exit(2)
end

local opts: { [string]: string } = {}
local flags: { [string]: boolean } = {}
do
	local i = 3
	while i <= #args do
		local a = args[i]
		if a == "--no-red" then
			flags.noRed = true
			i += 1
		elseif string.sub(a, 1, 2) == "--" and args[i + 1] then
			opts[string.sub(a, 3)] = args[i + 1]
			i += 2
		else
			i += 1
		end
	end
end
local repo = opts.repo
local statePath = opts.state or `.cache/idlegate-{lane}`

local function exec(program: string, argv: { string }, cwd: string?): (boolean, string)
	local ok, res = pcall(process.exec, program, argv, if cwd then { cwd = cwd } else nil)
	if not ok then
		return false, tostring(res)
	end
	return res.ok, res.stdout
end

local function git(argv: { string }): (boolean, string)
	return exec("git", argv, repo)
end

local function readState(): IdleGate.State
	local ok, text = pcall(fs.readFile, statePath)
	return IdleGate.parseState(if ok then text else nil)
end

local function writeState(s: IdleGate.State)
	pcall(function()
		local dir = string.match(statePath, "^(.*)[/\\][^/\\]*$")
		if dir and dir ~= "" and not fs.isDir(dir) then
			fs.writeDir(dir)
		end
		fs.writeFile(statePath, IdleGate.formatState(s))
	end)
end

local function fetchHead(): string?
	git({ "fetch", "-q", "origin" })
	local ok, out = git({ "rev-parse", "origin/main" })
	local sha = string.match(out, "^%s*(%x+)%s*$")
	return if ok and sha and #sha >= 7 then sha else nil
end

-- (red?, every): red is nil when the check could not be made.
local function checkRed(head: string): (boolean?, number)
	if opts["checks-file"] then
		local ok, body = pcall(function()
			return serde.decode("json", fs.readFile(opts["checks-file"]))
		end)
		return if ok then IdleGate.isRed(body) else nil, 0
	end
	local path = `commits/{head}/check-runs?per_page=100`
	local okGh, outGh = exec("gh", { "api", `repos/\{owner}/\{repo}/{path}` }, repo)
	if okGh then
		local ok, body = pcall(serde.decode, "json", outGh)
		return if ok then IdleGate.isRed(body) else nil, IdleGate.RedEveryGh
	end
	local okUrl, url = git({ "remote", "get-url", "origin" })
	local slug = if okUrl then IdleGate.repoSlug(url) else nil
	if not slug then
		return nil, IdleGate.RedEveryCurl
	end
	local okC, outC = exec("curl", { "-s", "-f", "-m", "10", `https://api.github.com/repos/{slug}/{path}` })
	if not okC then
		return nil, IdleGate.RedEveryCurl
	end
	local ok, body = pcall(serde.decode, "json", outC)
	return if ok then IdleGate.isRed(body) else nil, IdleGate.RedEveryCurl
end

local state = readState()
local head = fetchHead()

if cmd == "mark" then
	if not head then
		print("gate error: no origin/main (mark kept the old last-seen sha)")
		process.exit(0)
	end
	state.lastSeen = head
	writeState(state)
	print(`marked {string.sub(head :: string, 1, 7)}`)
	process.exit(0)
end

if not head then
	print("sleep gate error: fetch / rev-parse failed")
	process.exit(0)
end
if not state.lastSeen then
	-- No mark yet (first poll after an upgrade): start from here.
	state.lastSeen = head
	writeState(state)
	print("sleep no last-seen sha yet (marked the head)")
	process.exit(0)
end

local changed: string? = nil
if state.lastSeen == head then
	changed = ""
else
	local ok, out = git({ "diff", "--name-only", state.lastSeen :: string, head :: string })
	changed = if ok then out else nil
end

local red: boolean? = nil
local now = os.time()
if not flags.noRed and (opts["checks-file"] ~= nil or IdleGate.redDue(now, state.redNextAt)) then
	local every
	red, every = checkRed(head :: string)
	state.redNextAt = now + every
end

local d = IdleGate.decide({ head = head :: string, changed = changed, red = red, redSeen = state.redSeen })
state.redSeen = d.redSeen
writeState(state)
print(`{if d.wake then "wake" else "sleep"} {d.reason}`)
