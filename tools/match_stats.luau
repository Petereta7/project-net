--!strict
-- T-084: the summary the human reads, per match and in total, from MatchLog files.
-- Usage: lune run tools/match_stats <log.jsonl> [more logs...]   (a directory reads every *.jsonl in it)
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")

local paths = {}
for _, arg in process.args do
	if fs.isDir(arg) then
		local names = fs.readDir(arg)
		table.sort(names)
		for _, name in names do
			if string.sub(name, -6) == ".jsonl" then
				table.insert(paths, arg .. "/" .. name)
			end
		end
	else
		table.insert(paths, arg)
	end
end
local all = {}
for _, path in paths do
	local events = MatchRecord.decodeAll(MatchLog.split(fs.readFile(path)))
	table.insert(all, events)
	local s = MatchRecord.summarise({ events })
	local c = s.counts
	local last = nil
	for _, e in events do
		if e.ev == "point" then
			last = e
		end
	end
	print(
		string.format(
			"%s: rallies %d, final %s, kills %d / %d attacks, aces %d / %d serves, rejected %d, invariant fails %d",
			path,
			c.rallies or 0,
			if last then `sets {last.sets.A}-{last.sets.B}, points {last.score.A}-{last.score.B}` else "-",
			c.kills or 0,
			c.attacks or 0,
			c.aces or 0,
			c.serves or 0,
			c.rejected or 0,
			c.invariantFails or 0
		)
	)
end
local total = MatchRecord.summarise(all)
print("\nTOTAL")
for _, line in MatchRecord.report(total) do
	print(line)
end
print("")
for _, line in MatchRecord.reachReport(total) do
	print(line)
end
print("")
for _, line in MatchRecord.missReport(total) do
	print(line)
end
if #total.rejected > 0 then
	print("\nrejected touches (first 40):")
	for i, r in total.rejected do
		if i > 40 then
			break
		end
		print(string.format("  %s %s by %d at frame %d t %.3f", r.kind, r.reason, r.who, r.frame, r.t))
	end
end
if #total.contests > 0 then
	print("\ncontested touches (winner vs loser, gap = loser clientTime - winner clientTime; first 40):")
	for i, r in total.contests do
		if i > 40 then
			break
		end
		print(
			string.format(
				"  frame %d: %d %s won, %d %s lost (%s, %s team) gap %+.4f s",
				r.frame,
				r.who,
				r.kind,
				r.loser,
				r.loserKind,
				r.reason,
				if r.sameTeam then "same" else "other",
				r.gap
			)
		)
	end
end
