--!strict
-- T-158 step 1 (attack value vs real outcomes): set attacks by option x blockers charged x pass and apes by blockers x
-- planned spike quality: n, kill / block / dug / error % and the mean planned value (tests/AttackCalib). Each argument
-- is one arm (a sweep folder, every *.jsonl under it incl. phase / worker folders, or one log); each arm prints its own
-- table.
-- Usage: lune run tools/attack_calib <dir-or-log> [more arms...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local AttackCalib = require("../tests/AttackCalib")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")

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
	elseif fs.isFile(path) then
		table.insert(out, path)
	end
end

if #process.args == 0 then
	print("usage: lune run tools/attack_calib <dir-or-log> [more arms...]")
	process.exit(2)
end
for _, arm in process.args do
	local paths = {}
	collect(arm, paths)
	if #paths == 0 then
		print(`no *.jsonl logs under {arm}`)
		process.exit(2)
	end
	local t = AttackCalib.new()
	for _, path in paths do
		AttackCalib.addEvents(t, MatchRecord.decodeAll(MatchLog.split(fs.readFile(path))))
	end
	print(`{arm}: {#paths} logs`)
	for _, line in AttackCalib.report(t) do
		print(line)
	end
end
