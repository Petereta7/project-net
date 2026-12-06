--!strict
-- T-206 (Coder C; R-205 item 2): real-contact coverage of the receive layer from match_record logs.
-- Usage: lune run tools/receive_coverage <dir-or-log> [more...] [fps=60]
-- Record the logs first (A-195's measure: 6v6, seeds 1-3, 20 rallies each):
--     lune run tools/match_record .cache/t206 3 1 20 60 1 6
-- Each log is replayed (MatchRecord.record with the header's options; every replayed line must equal the log's, as
-- tools/match_replay checks), and at every accepted Receive / Dive touch line the toucher's root (MatchSim bot pos +
-- facing) and the incoming path (the sim's ball before the touch replaces it) are read. The log line itself gives the
-- contact and time. tests/ReceiveCoverage drives the receive layer on each (row 27's drive) and prints the table.
-- A malformed touch line is counted (notes) and skipped; a log that doesn't replay (config / version / mismatch) is
-- reported and skipped, the tool exits 1 at the end.
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local Config = require("../src/shared/Config") :: any
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local MatchSim = require("../tests/MatchSim")
local ReceiveCoverage = require("../tests/ReceiveCoverage")
local Trajectory = require("../src/shared/Trajectory")

local fps = 60
local paths: { string } = {}
local function add(path: string)
	if fs.isDir(path) then
		local names = fs.readDir(path)
		table.sort(names)
		for _, name in names do
			local full = path .. "/" .. name
			if fs.isDir(full) then
				add(full)
			elseif string.sub(name, -6) == ".jsonl" then
				table.insert(paths, full)
			end
		end
	elseif fs.isFile(path) then
		table.insert(paths, path)
	else
		print(`not found: {path}`)
		process.exit(2)
	end
end
for _, arg in process.args do
	local f = string.match(arg, "^fps=(%d+)$")
	if f then
		fps = tonumber(f) :: number
	else
		add(arg)
	end
end
if #paths == 0 then
	print("usage: lune run tools/receive_coverage <dir-or-log> [more...] [fps=60]")
	process.exit(2)
end

type Captured = {
	touch: ReceiveCoverage.Touch,
	root: CFrame,
	traj: Trajectory.Trajectory,
	incoming: string,
}

local notes: { [string]: number } = {}
local function note(k: string)
	notes[k] = (notes[k] or 0) + 1
end
local failed = false
local captured: { Captured } = {}
local hash = MatchLog.configHash(Config)

for _, path in paths do
	local lines = MatchLog.split(fs.readFile(path))
	local okH, header = pcall(MatchLog.decode, lines[1] or "")
	if not okH or type(header) ~= "table" or header.ev ~= "header" then
		print(`{path}: no header, skipped`)
		failed = true
		continue
	end
	if header.version ~= MatchLog.VERSION or header.configHash ~= hash then
		print(
			`{path}: recorded on config {header.configHash} v{header.version}, this tree {hash}: re-record it`
		)
		failed = true
		continue
	end
	local sim: MatchSim.Sim? = nil
	local mismatch: number? = nil
	local STOP = "receive_coverage: mismatch"
	local ok, err = pcall(function()
		MatchRecord.record(MatchRecord.optionsOf(header), header.length, header.sha, function(s)
			sim = s
		end, function(line: string, index: number)
			local logged = lines[index + 1]
			if not MatchRecord.sameLine(logged, line) then
				mismatch = index + 1
				error(STOP, 0)
			end
			if not string.find(line, '"ev":"touch"', 1, true) then
				return
			end
			local touch, why = ReceiveCoverage.touchOf(logged)
			if not touch then
				if why ~= "skip" then
					note(`malformed_{why}`)
				end
				return
			end
			local s = sim :: MatchSim.Sim
			local bot: any = nil
			for _, b in s.bots do
				if b.id == touch.who then
					bot = b
				end
			end
			local ball = s.ball
			if bot == nil or ball == nil then
				note("no_bot_or_ball")
				return
			end
			local root = ReceiveCoverage.rootOf(bot.pos, bot.facing)
			if root == nil then
				note("malformed_root")
				return
			end
			local incoming = if ball.serve then "serve" else string.lower(tostring(ball.kind))
			table.insert(captured, { touch = touch, root = root, traj = ball.traj, incoming = incoming })
		end)
	end)
	if not ok then
		if mismatch then
			print(`{path}: replay diverges at line {mismatch}: skipped`)
		else
			print(`{path}: replay error {err}: skipped`)
		end
		failed = true
		continue
	end
end

local rows: { ReceiveCoverage.Row } = {}
for _, c in captured do
	local tAt, off = ReceiveCoverage.touchTime(c.traj, c.touch.contact, c.touch.t)
	if off > 0.05 then
		note("contact_off_path") -- the touch's contact isn't on the incoming path (a server-resolved ball)
		continue
	end
	local m = ReceiveCoverage.measure(c.traj, c.root, tAt, fps)
	table.insert(rows, { label = "", kind = c.touch.kind, incoming = c.incoming, m = m })
end

print(`{#paths} logs, {#rows} receive / dive contacts @ {fps} fps`)
for _, line in ReceiveCoverage.report(rows, notes) do
	print(line)
end
if failed then
	process.exit(1)
end
