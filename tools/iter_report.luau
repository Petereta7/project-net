--!strict
-- T-125: per lane per day from logs/iterations-<lane>.jsonl: iterations, median duration, median turns,
-- WORKED / IDLE / other counts, cost when claude reports it.
--   lune run tools/iter_report [--utc-offset <hours>] [files...]   (default: every logs/iterations-*.jsonl, PST days)
local fs = require("@lune/fs")
local process = require("@lune/process")
local IterLog = require("../tests/IterLog")

local offset = -8
local files = {}
local i = 1
while i <= #process.args do
	local a = process.args[i]
	if a == "--utc-offset" then
		offset = tonumber(process.args[i + 1]) or offset
		i += 2
	else
		table.insert(files, a)
		i += 1
	end
end
if #files == 0 and fs.isDir("logs") then
	for _, name in fs.readDir("logs") do
		if string.match(name, "^iterations%-.+%.jsonl$") then
			table.insert(files, `logs/{name}`)
		end
	end
	table.sort(files)
end
local records = {}
for _, f in files do
	if fs.isFile(f) then
		for _, r in IterLog.parseLines(fs.readFile(f)) do
			table.insert(records, r)
		end
	end
end
print(IterLog.formatReport(IterLog.summarize(records, offset)))
