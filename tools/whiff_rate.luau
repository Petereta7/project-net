--!strict
-- T-173 part 1: bot spike whiff rate (tests/WhiffRate) over MatchLog files: each argument is a directory (every
-- *.jsonl under it, recursively) or a log; one line per argument, so a baseline and an arm compare side by side.
-- Usage: lune run tools/whiff_rate <dir-or-log> [more...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local WhiffRate = require("../tests/WhiffRate")

local function collect(path: string, out: { string })
	if fs.isDir(path) then
		local names = fs.readDir(path)
		table.sort(names)
		for _, name in names do
			local full = path .. "/" .. name
			if fs.isDir(full) then
				collect(full, out)
			elseif string.sub(name, -6) == ".jsonl" then
				table.insert(out, full)
			end
		end
	else
		table.insert(out, path)
	end
end

if #process.args == 0 then
	print("usage: lune run tools/whiff_rate <dir-or-log> [more...]")
	process.exit(2)
end
for _, arg in process.args do
	local paths: { string } = {}
	collect(arg, paths)
	local c = WhiffRate.new()
	for _, path in paths do
		WhiffRate.add(c, MatchRecord.decodeAll(MatchLog.split(fs.readFile(path))))
	end
	print(
		string.format(
			"[whiff_rate] %s: %d logs, %d attack Spike presses, %d touched, %d whiffs = %.2f %%",
			arg,
			#paths,
			c.presses,
			c.touched,
			c.whiffs,
			WhiffRate.percent(c)
		)
	)
end
