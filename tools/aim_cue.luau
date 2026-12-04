--!strict
-- T-173 part 2: bot hitters facing vs spike yaw at contact (sign agreement, mean |d|, cue lead) by difficulty,
-- from MatchLog files (a directory reads every *.jsonl under it, worker and phase folders too). See tests/AimCue.
-- Usage: lune run tools/aim_cue <dir-or-log> [more...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local AimCue = require("../tests/AimCue")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")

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
	add(arg)
end
if #paths == 0 then
	print("usage: lune run tools/aim_cue <dir-or-log> [more...]")
	process.exit(2)
end

local recs: { AimCue.Rec } = {}
for _, path in paths do
	for _, rec in AimCue.records(MatchRecord.decodeAll(MatchLog.split(fs.readFile(path)))) do
		table.insert(recs, rec)
	end
end
print(`{#paths} logs, {#recs} bot spikes (sign: |spike yaw| > {AimCue.SIGN_MIN} deg)`)
for _, line in AimCue.report(AimCue.summarise(recs)) do
	print(line)
end
