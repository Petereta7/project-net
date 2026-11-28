--!strict
-- T-084: record headless 6v6 bot matches as MatchLog files (JSON Lines).
-- Usage: lune run tools/match_record <out dir> [matches=1] [seed0=1] [length=set|<rallies>] [fps=60] [difficulty=1]
--        [team=6] [practice=0] [phase=<s>] [aimcommit=<s>] [stillpoint=<p>]
-- T-090 part 7: "phase=<s>" (e.g. phase=0.016667, half a 1/30 s step) shifts the hitters' planAttack tc grid.
-- A-054: "aimcommit=<s>" overrides Bot.AimCommit (the hitter's aim commit before contact; 0 = aim at the contact).
-- T-094: "stillpoint=<p>" overrides the bots' Stillpoint choice per attack (0 = never: parity with a Studio run where the
-- bots don't use it; 1 = whenever it is off cooldown).
-- R-066: "phaseboth=1" makes the defence's prediction of the other team's hitter use the same phase (diagnosis: without
-- it, phase=<s> also breaks the blockers' exact foresight of the hitter's planned contact).
-- Writes <out dir>/match-<seed>-<fps>.jsonl per match; a match that hits an invariant still writes its log (last
-- event `invariant_fail`) and the tool exits 1 at the end.
local roblox = require("@lune/roblox") :: any
local fs = require("@lune/fs")
local process = require("@lune/process")
local globals = getfenv()
for _, name in { "Vector3", "Vector2", "CFrame", "Color3", "Enum", "NumberRange" } do
	globals[name] = roblox[name]
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")

local args = process.args
local dir = args[1] or ".cache/matchlogs"
local matches = tonumber(args[2]) or 1
local seed0 = tonumber(args[3]) or 1
local length: number | string = if args[4] == nil or args[4] == "set"
	then "set"
	else tonumber(args[4]) :: number
local fps = tonumber(args[5]) or 60
local difficulty = tonumber(args[6]) or 1
local teamSize = tonumber(args[7]) or 6
local practice = args[8] == "1"
local gridPhase: number? = nil
local aimCommit: number? = nil
local stillpointChance: number? = nil
local phaseBoth: boolean? = nil
for _, a in args do
	if a == "phaseboth=1" then
		phaseBoth = true
	end
	local v = tonumber(string.match(a, "^phase=([%d.]+)$") or "")
	if v then
		gridPhase = v
	end
	local c = tonumber(string.match(a, "^aimcommit=([%d.]+)$") or "")
	if c then
		aimCommit = c
	end
	local p = tonumber(string.match(a, "^stillpoint=([%d.]+)$") or "")
	if p then
		stillpointChance = math.clamp(p, 0, 1)
	end
end

local sha = "unknown"
local git = process.exec("git", { "rev-parse", "--short", "HEAD" })
if git.ok then
	sha = (string.gsub(git.stdout, "%s+", ""))
end
fs.writeDir(dir)
local failed = 0
for i = 1, matches do
	local seed = seed0 + i - 1
	local t0 = os.clock()
	local rec = MatchRecord.record({
		fps = fps,
		teamSize = teamSize,
		seed = seed,
		practice = practice,
		difficulty = difficulty,
		gridPhase = gridPhase,
		phaseBoth = phaseBoth,
		aimCommit = aimCommit,
		stillpointChance = stillpointChance,
	}, length, sha)
	local path = `{dir}/match-{seed}-{fps}.jsonl`
	fs.writeFile(path, MatchLog.join(rec.lines))
	print(
		string.format(
			"%s  %d events  %d rallies  sets A %d B %d  (%.1f s)%s",
			path,
			#rec.lines,
			rec.sim.rallyNo,
			rec.sim.sets.A,
			rec.sim.sets.B,
			os.clock() - t0,
			if rec.err then "  INVARIANT: " .. string.sub(rec.err, 1, 300) else ""
		)
	)
	if rec.err then
		failed += 1
	end
end
if failed > 0 then
	process.exit(1)
end
