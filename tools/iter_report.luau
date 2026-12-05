--!strict
-- T-125: per lane per day from logs/iterations-<lane>.jsonl: iterations, median duration, median turns,
-- WORKED / IDLE / other counts, cost when claude reports it.
-- T-174 part 1 (plan U0): `--days N` keeps the last N days and adds the per-lane usage table (input / output /
-- cache read / cache write tokens, cache-read share, tokens per unit, IDLE tokens). The unit is a WORKED iteration
-- unless `--units A=4,B=6` gives a lane's accepted count.
--   lune run tools/iter_report [--utc-offset <hours>] [--days <n>] [--now <unix>] [--units L=n,...] [files...]
--   (default files: every logs/iterations-*.jsonl, PST days; give the old folders' files too, duplicates count once)
local fs = require("@lune/fs")
local process = require("@lune/process")
local IterLog = require("../tests/IterLog")

local offset = -8
local days: number? = nil
local now = os.time()
local units: { [string]: number }? = nil
local files = {}
local i = 1
while i <= #process.args do
	local a = process.args[i]
	if a == "--utc-offset" then
		offset = tonumber(process.args[i + 1]) or offset
		i += 2
	elseif a == "--days" then
		days = tonumber(process.args[i + 1])
		i += 2
	elseif a == "--now" then
		now = tonumber(process.args[i + 1]) or now
		i += 2
	elseif a == "--units" then
		local u: { [string]: number } = {}
		for lane, n in string.gmatch(process.args[i + 1] or "", "([^,=]+)=(%d+)") do
			u[lane] = tonumber(n) :: number
		end
		units = u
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
local since = if days then now - days * 86400 else nil
records = IterLog.window(records, since, nil)
print(IterLog.formatReport(IterLog.summarize(records, offset)))
if days then
	print("")
	print(
		`Last {days} days to {os.date("!%Y-%m-%d %H:%M", math.floor(now + offset * 3600))} (UTC{if offset
				>= 0
			then "+"
			else ""}{offset}):`
	)
	print(IterLog.formatLaneTotals(IterLog.laneTotals(records, units)))
end
