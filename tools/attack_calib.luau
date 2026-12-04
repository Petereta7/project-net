--!strict
-- T-158 step 1 (attack value vs real outcomes): set attacks by option x blockers charged x pass and apes by blockers x
-- planned spike quality: n, kill / block / dug / error % and the mean planned value (tests/AttackCalib). Each argument
-- is one arm (a sweep folder, every *.jsonl under it incl. phase / worker folders, or one log); each arm prints its own
-- table.
-- T-158 step 2: `--fit <sets> [apes]` prints both tables, then the Bot.AttackCal 1 fit (AttackCalib.fit: KillBase,
-- KillBaseBad, BlockKeep, ApeKill) on the sets arm's set cells and the apes arm's ape cells (default: the sets arm),
-- with each counted cell's residual.
-- T-158 step 2 calibration check: `--cal <rallies> [seed]` records a 6v6 Bot.AttackCal 1 match (seed default 8500, CRN,
-- 60 fps), bins its set attacks by their value into thirds (AttackCalib.tertiles) and says whether kill % falls from a
-- third to the next by more than 3 pt (AttackCalib.killFalls). Exit 1 if it falls.
-- Usage: lune run tools/attack_calib <dir-or-log> [more arms...]
--        lune run tools/attack_calib --fit <sets-dir-or-log> [apes-dir-or-log]
--        lune run tools/attack_calib --cal <rallies> [seed]
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local AttackCalib = require("../tests/AttackCalib")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local Tune = require("../src/shared/Tune")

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

local function load(arm: string): AttackCalib.Table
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
	return t
end

local args = process.args
local rallies = if args[1] == "--cal" then tonumber(args[2]) else nil
if
	#args == 0
	or (args[1] == "--fit" and (#args < 2 or #args > 3))
	or (args[1] == "--cal" and (rallies == nil or #args > 3 or (args[3] and tonumber(args[3]) == nil)))
then
	print("usage: lune run tools/attack_calib <dir-or-log> [more arms...]")
	print("       lune run tools/attack_calib --fit <sets-dir-or-log> [apes-dir-or-log]")
	print("       lune run tools/attack_calib --cal <rallies> [seed]")
	process.exit(2)
end
if args[1] == "--cal" then
	local seed = tonumber(args[3]) or 8500
	local t = AttackCalib.new()
	Tune.withOverrides({ ["Bot.AttackCal"] = 1 }, function()
		local rec =
			MatchRecord.record({ fps = 60, teamSize = 6, seed = seed, crn = true }, rallies :: number, "t")
		if rec.err then
			print(`invariant failure: {rec.err}`)
		end
		AttackCalib.addEvents(t, MatchRecord.decodeAll(rec.lines))
		print(`Bot.AttackCal 1, seed {seed} CRN, {rallies} rallies`)
		for _, line in AttackCalib.report(t) do
			print(line)
		end
	end)
	print("")
	local bins = AttackCalib.tertiles(t.attacks)
	for k, b in bins do
		print(
			string.format(
				"value third %d: n %d, kill %s %%, value %.3f-%.3f",
				k,
				b.n,
				if b.n > 0 then string.format("%.1f", 100 * b.kills / b.n) else "-",
				b.lo,
				b.hi
			)
		)
	end
	local why = AttackCalib.killFalls(bins, 0.03)
	print(if why then "FAIL: " .. why else "PASS: kill % never falls by more than 3 pt")
	process.exit(if why then 1 else 0)
end
if args[1] == "--fit" then
	local sets = load(args[2])
	local apes = if args[3] then load(args[3]) else nil
	print("")
	for _, line in AttackCalib.fitReport(AttackCalib.fit(sets, apes)) do
		print(line)
	end
	return
end
for _, arm in args do
	load(arm)
end
