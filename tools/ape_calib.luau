--!strict
-- A-150 step 2 (Bot.Ape calibration): the planned value of apes and of set attacks next to their real kill / dug / block,
-- by contact distance from the net x height and by predicted value (tests/ApeCalib; Bot.Ape 1 logs). Each argument is one arm (a sweep folder,
-- every *.jsonl under it incl. phase / worker folders, or one log); each arm prints its own table.
-- Usage: lune run tools/ape_calib <dir-or-log> [more arms...]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local ApeCalib = require("../tests/ApeCalib")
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
	print("usage: lune run tools/ape_calib <dir-or-log> [more arms...]")
	process.exit(2)
end
for _, arm in process.args do
	local paths = {}
	collect(arm, paths)
	if #paths == 0 then
		print(`no *.jsonl logs under {arm}`)
		process.exit(2)
	end
	local t = ApeCalib.new()
	for _, path in paths do
		ApeCalib.addEvents(t, MatchRecord.decodeAll(MatchLog.split(fs.readFile(path))))
	end
	print(`{arm}: {#paths} logs`)
	for _, line in ApeCalib.report(t) do
		print(line)
	end
end
