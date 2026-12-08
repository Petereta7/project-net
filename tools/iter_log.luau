--!strict
-- T-125: the IO side of tests/IterLog for tools/coder-loop.ps1 / .sh. Run from the clone's root.
--   lune run tools/iter_log record <lane> <output file> <start unix s> <end unix s> <head before> <head after>
-- Appends one line to logs/iterations-<lane>.jsonl and prints the text the loop logs and scans for LOOP_RESULT
-- (claude's `.result`, or the raw output when it isn't JSON). The loops fall back to the raw output when this tool
-- prints nothing, so a broken tool never changes a LOOP_RESULT.
-- T-240 part 2: <output file> is the iteration's stream file (logs/stream-<lane>-<iter>.jsonl); the record keeps its path
-- and the claim the iteration made (the CLAIMS-<lane>.md lines added between the two heads).
local fs = require("@lune/fs")
local process = require("@lune/process")
local IterLog = require("../tests/IterLog")

local cmd, lane, outFile = process.args[1], process.args[2], process.args[3]
if cmd ~= "record" or not lane or not outFile then
	print(
		"usage: lune run tools/iter_log record <lane> <output file> <start> <end> <head before> <head after>"
	)
	process.exit(2)
end
local output = if fs.isFile(outFile :: string) then fs.readFile(outFile :: string) else ""
local before, after = process.args[6], process.args[7]
local claim: string? = nil
if before and after and before ~= "" and after ~= "" and before ~= after then
	local ok, r = pcall(process.exec, "git", { "diff", before, after, "--", `coord/coder/CLAIMS-{lane}.md` })
	if ok and r.ok then
		claim = IterLog.claimOf(r.stdout)
	end
end
local rec = IterLog.record({
	lane = lane :: string,
	start = tonumber(process.args[4]),
	finish = tonumber(process.args[5]),
	headBefore = process.args[6],
	headAfter = process.args[7],
	output = output,
	claim = claim,
	stream = if string.find(outFile :: string, "stream-", 1, true) then outFile else nil,
})
pcall(function()
	if not fs.isDir("logs") then
		fs.writeDir("logs")
	end
	local path = `logs/iterations-{lane}.jsonl`
	local old = if fs.isFile(path) then fs.readFile(path) else ""
	if old ~= "" and string.sub(old, -1) ~= "\n" then
		old ..= "\n"
	end
	fs.writeFile(path, old .. IterLog.encode(rec) .. "\n")
end)
print(IterLog.text(output))
