--!strict
-- T-096 part 3 (A-108 flag rule): attack outcome (kill / dig / block touch / stuff / error) by set option x tempo,
-- from MatchLog files (a directory reads every *.jsonl under it, worker and phase folders too). See tests/KillTable.
-- Usage: lune run tools/kill_table <dir-or-log> [more...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local KillTable = require("../tests/KillTable")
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
	print("usage: lune run tools/kill_table <dir-or-log> [more...]")
	process.exit(2)
end

local t = KillTable.new()
for _, path in paths do
	KillTable.addEvents(t, MatchRecord.decodeAll(MatchLog.split(fs.readFile(path))))
end
print(`{#paths} logs, {t.total.attacks} attacks, {t.sets} labelled bot sets`)
for _, line in KillTable.report(t) do
	print(line)
end
