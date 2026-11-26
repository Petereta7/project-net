--!strict
-- T-084: replay MatchLog files and check every event (decisions, touches, landings, points, snaps) matches.
-- Usage: lune run tools/match_replay <log.jsonl> [more logs...]   (exit 1 on any mismatch)
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")

local bad = 0
for _, path in process.args do
	local t0 = os.clock()
	local r = MatchRecord.replay(MatchLog.split(fs.readFile(path)))
	if r.ok then
		print(string.format("%s  OK  %d events, 0 mismatches  (%.1f s)", path, r.events, os.clock() - t0))
	else
		bad += 1
		print(`{path}  FAIL ({r.reason}) at line {r.line}`)
		print(`  expected: {string.sub(r.expected or "-", 1, 400)}`)
		print(`  got:      {string.sub(r.got or "-", 1, 400)}`)
	end
end
if bad > 0 then
	process.exit(1)
end
