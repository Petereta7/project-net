--!strict
-- A-155 step 2: the Bot.ChargedPeak cause table (tests/CpeakTable). Two --phases sweep folders (or logs) on the same
-- seeds and phases: flag 0 and flag 1. Every "cpeak" pick in the flag-1 logs, paired with the same set in the flag-0
-- log of the same seed x phase (matched by the log's relative path).
-- Usage: lune run tools/cpeak_table <flag0-dir> <flag1-dir> [--min 0.1]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local CpeakTable = require("../tests/CpeakTable")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")

-- every *.jsonl under `path`, keyed by "<phase dir>/<file name>" (worker folders differ between sweeps)
local function collect(path: string, out: { [string]: string }, phase: string)
	if fs.isDir(path) then
		for _, name in fs.readDir(path) do
			local full = path .. "/" .. name
			if fs.isDir(full) then
				collect(full, out, if string.match(name, "^p%d+$") then name else phase)
			elseif string.sub(name, -6) == ".jsonl" then
				out[phase .. "/" .. name] = full
			end
		end
	end
end

local dirs: { string } = {}
local minV = 0.1
local i = 1
while i <= #process.args do
	local a = process.args[i]
	if a == "--min" then
		minV = tonumber(process.args[i + 1]) or -1
		i += 2
	else
		table.insert(dirs, a)
		i += 1
	end
end
if #dirs ~= 2 or minV < 0 then
	print("usage: lune run tools/cpeak_table <flag0-dir> <flag1-dir> [--min 0.1]")
	process.exit(2)
end

local off: { [string]: string } = {}
local on: { [string]: string } = {}
collect(dirs[1], off, "")
collect(dirs[2], on, "")
local names = {}
for k in on do
	table.insert(names, k)
end
table.sort(names)
if #names == 0 then
	print(`no *.jsonl logs under {dirs[2]}`)
	process.exit(2)
end

local function events(path: string): { any }
	return MatchRecord.decodeAll(MatchLog.split(fs.readFile(path)))
end

local all: { CpeakTable.Pick } = {}
local unpairedLogs = 0
for _, k in names do
	local picks = CpeakTable.picks(events(on[k]))
	if off[k] then
		CpeakTable.pair(picks, events(off[k]))
	else
		unpairedLogs += 1
	end
	for _, p in picks do
		table.insert(all, p)
	end
end
print(
	`flag 0: {dirs[1]}  flag 1: {dirs[2]}  ({#names} logs, {unpairedLogs} with no flag-0 log; MinBlockValue {minV})`
)
for _, line in CpeakTable.report(all, minV) do
	print(line)
end
