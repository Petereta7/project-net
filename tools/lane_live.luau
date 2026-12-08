--!strict
-- T-240 part 2: keeps the live lane file `.cache/lane-<lane>.json` (tests/LaneLive) for tools/coder-loop.ps1 / .sh.
--   lune run tools/lane_live start <lane> <iteration id> <stream file> <session id>
--       a new iteration: the hook events file's current size is where this iteration's events start
--   lune run tools/lane_live update <lane> [--final]
--       folds the bytes added to the stream file and the events file since the last fold (--final: the call ended,
--       take an unterminated last line too); prints one line: lines / tool / results / LOOP_RESULT
--   lune run tools/lane_live prune <lane> <keep>
--       deletes all but the newest <keep> logs/stream-<lane>-*.jsonl
-- Observe only (A-236): nothing here stops or signals anything. A failure prints a line and exits 0, so the loop never
-- changes course because of this tool.
local fs = require("@lune/fs")
local process = require("@lune/process")
local LaneLive = require("../tests/LaneLive")

local cmd, lane = process.args[1], process.args[2]
-- <lane>: A / B / C, or "<letter>-dry" for the loops' dry runs (their own files, never the real lane's)
if not cmd or not lane or not (string.match(lane, "^%u$") or string.match(lane, "^%u%-dry$")) then
	print(
		"usage: lune run tools/lane_live start <lane> <iteration> <stream> <session id> | update <lane> [--final] | prune <lane> <keep>"
	)
	process.exit(2)
end
local livePath = `.cache/lane-{lane}.json`
local eventsPath = `.cache/lane-events-{lane}.jsonl`

local function read(path: string): string
	local ok, t = pcall(fs.readFile, path)
	return if ok and type(t) == "string" then t else ""
end

local function save(s: LaneLive.State)
	local ok, err = pcall(function()
		if not fs.isDir(".cache") then
			fs.writeDir(".cache")
		end
		-- write then move: a reader never sees half a file
		local tmp = livePath .. ".tmp"
		fs.writeFile(tmp, LaneLive.encode(s))
		fs.move(tmp, livePath, true)
	end)
	if not ok then
		print(`lane_live: could not write {livePath}: {err}`)
	end
end

local now = os.time()
if cmd == "start" then
	local iter, stream, sid = process.args[3], process.args[4], process.args[5]
	if not iter or not stream then
		print("lane_live: start needs <iteration> <stream>")
		process.exit(0)
	end
	local s = LaneLive.new(lane, iter :: string, stream :: string, eventsPath, sid, now, #read(eventsPath))
	save(s)
	print(`lane_live: {lane} iteration {iter} -> {livePath}`)
elseif cmd == "update" then
	local s = LaneLive.decode(read(livePath))
	if not s then
		print(`lane_live: no live state in {livePath}`)
		process.exit(0)
	end
	local st = s :: LaneLive.State
	local final = process.args[3] == "--final"
	LaneLive.feedStream(st, read(st.stream), now, final)
	LaneLive.feedEvents(st, read(st.events), now, final)
	if final then
		st.final = true
	end
	save(st)
	local l = st.live
	local toolText = if l.tool then `{l.tool.name} {l.tool.input or ""}` else "-"
	print(
		`lane_live: {lane} {st.lines} lines ({st.hookLines} hook) tool {toolText} results {l.results} loop {l.loopResult or "-"}`
	)
elseif cmd == "prune" then
	local keep = tonumber(process.args[3]) or 200
	local ok, names = pcall(fs.readDir, "logs")
	if not ok then
		process.exit(0)
	end
	local mine = {}
	for _, n in names :: { string } do
		if string.match(n, `^stream%-{lane}%-.+%.jsonl$`) then
			table.insert(mine, n)
		end
	end
	table.sort(mine) -- yyyyMMdd-HHmmss: name order = time order
	local removed = 0
	for i = 1, #mine - keep do
		if pcall(fs.removeFile, `logs/{mine[i]}`) then
			removed += 1
		end
	end
	if removed > 0 then
		print(`lane_live: pruned {removed} old stream files`)
	end
else
	print(`lane_live: unknown command {cmd}`)
end
