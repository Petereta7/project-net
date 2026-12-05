--!strict
-- R-063 addendum: pass distance from the setter target (median, share <= 8 studs), serve passes and digs, from
-- MatchLog files (a directory reads every *.jsonl under it, worker and phase folders too). See tests/PassDist.
-- Usage: lune run tools/pass_dist <dir-or-log> [more...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local PassDist = require("../tests/PassDist")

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
	print("usage: lune run tools/pass_dist <dir-or-log> [more...]")
	process.exit(2)
end

local all = PassDist.collect({})
for _, path in paths do
	PassDist.merge(all, PassDist.collect(MatchRecord.decodeAll(MatchLog.split(fs.readFile(path)))))
end
print(`{#paths} logs; pass = a possession's touch 1, distance = its touch 2 contact to BotTeam.setterTarget`)
for _, line in PassDist.report(all) do
	print(line)
end
