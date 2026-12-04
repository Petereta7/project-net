--!strict
-- T-084: record headless 6v6 bot matches as MatchLog files (JSON Lines).
-- Usage: lune run tools/match_record <out dir> [matches=1] [seed0=1] [length=set|match|<rallies>] [fps=60] [difficulty=1]
--        [team=6] [practice=0] [phase=<s>] [aimcommit=<s>] [stillpoint=<p>] [latency=<s>] [params=<file>]
-- T-090 part 7: "phase=<s>" (e.g. phase=0.016667, half a 1/30 s step) shifts the hitters' planAttack tc grid.
-- A-054: "aimcommit=<s>" overrides Bot.AimCommit (the hitter's aim commit before contact; 0 = aim at the contact).
-- T-094: "stillpoint=<p>" overrides the bots' Stillpoint choice per attack (0 = never: parity with a Studio run where the
-- bots don't use it; 1 = whenever it is off cooldown).
-- R-075: "phaseboth=1" (R-066's diagnosis) is gone: the defence no longer runs the hitter's planner, so phase=<s> only
-- moves the hitter.
-- T-095: "latency=<s>" overrides the spike path's one-way latency to the other bots (MatchSim `latency`; 0 = off);
-- "params=<file>" applies a JSON object of Tune overrides ({"Bot.AimCommit": 0.12, ...}, TuneList paths only) for every
-- match. Both go into the header, so match_replay reproduces them. tools/sim_sweep runs this tool in parallel workers.
-- A-085: "teamparams=<file>" gives each team its own bot params: {"A": {"Bot.ReceiveIntercept": 0}, "B": {}} (BotParams
-- paths only; MatchSim teamParams, T-108 part 3a). Into the header too. Pass it to tools/sim_sweep as --arg teamparams=<file>.
-- T-123 part 3 (0a): "crn=1" turns on MatchSim's common random numbers (T-108 part 2: one rng stream per purpose and
-- team, reseeded per rally), so two arms on the same seed draw the same serves / choices wherever their play agrees.
-- "crn=0" (or no crn=) = the one shared rng: the header then has no crn field, so its logs hash as before 0a.
-- T-123 part 3 (0d): "metrics=1" writes <out dir>/match-<seed>-<fps>.metrics.json (tests/MatchMetrics: the header line +
-- the match's report numbers) instead of the log: what sim_sweep --metrics-only reports from, without the ~1.6 MB log.
-- A match that hits an invariant writes its log too (the one log such a report needs). Re-record any other seed's
-- log without metrics=1 (same seed + options = the same log).
-- A-124 (a): "seamaudit=1" puts the whole take-off read on every defence commit's `read` event (each read-grid cell's
-- mass, shadow flag, receive point and reach mask, each member's spot and claim; BotBrain.auditReadCells) for
-- tools/line_defence's seam cause table. Recording only: every other line is the seamaudit=0 log's. Into the header.
-- A-141: "blockaudit=1" adds a `blockaudit` line after every accepted Block (the contact in the block box's own frame, the
-- upright box height the wipe band reads, wipe or not; MatchSim emitBlockAudit) for tools/block_out's cause table.
-- Recording only: every other line is the blockaudit=0 log's. Into the header.
-- A-161: "readshift=<s>" (e.g. -0.1) adds <s> to the take-off read's seen-jump time (BotBrain._readShiftForTests, test
-- only; it moves play only at Bot.TakeoffJumpRead 1). Into the header (readShift), so match_replay reproduces it.
-- Q-117: "readshifttime=1" makes that shift time-only (the read's contact point and block window stay at the unshifted
-- read; BotBrain._readShiftTimeOnlyForTests). Into the header (readShiftTimeOnly) only with a readshift.
-- T-139 part 2: "perf=1" adds the live recording's `perf` line once per Recording.PerfSeconds of game time (server step =
-- the sim frame's wall ms, p50 / p99 / max; no clients, so no player reports). Wall times differ run to run, so the
-- replay compares perf lines by position only; perf=0 (default) = no perf lines, no header field (hashes as before).
-- Writes <out dir>/match-<seed>-<fps>.jsonl per match; a match that hits an invariant still writes its log (last
-- event `invariant_fail`) and the tool exits 1 at the end.
local fs = require("@lune/fs")
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("../tests/MatchRecord")
local MatchMetrics = require("../tests/MatchMetrics")
local Tune = require("../src/shared/Tune")
local BotParams = require("../tests/BotParams")

local args = process.args
local dir = args[1] or ".cache/matchlogs"
local matches = tonumber(args[2]) or 1
local seed0 = tonumber(args[3]) or 1
local length: number | string = if args[4] == nil or args[4] == "set"
	then "set"
	elseif args[4] == "match" then "match" -- T-131: best of 3 with side swaps
	else tonumber(args[4]) :: number
local fps = tonumber(args[5]) or 60
local difficulty = tonumber(args[6]) or 1
local teamSize = tonumber(args[7]) or 6
local practice = args[8] == "1"
local gridPhase: number? = nil
local aimCommit: number? = nil
local stillpointChance: number? = nil
local latency: number? = nil
local tune: { [string]: number }? = nil
local teamParams: { [string]: { [string]: number } }? = nil
local crn = false
local seamAudit = false
local blockAudit = false
local perf = false
local metricsOnly = false
local readShift: number? = nil
local readShiftTimeOnly = false
for _, a in args do
	if a == "readshifttime=1" then
		readShiftTimeOnly = true
	end
	local rs = string.match(a, "^readshift=(.*)$")
	if rs then
		readShift = tonumber(rs)
		if readShift == nil or readShift ~= readShift or math.abs(readShift) > 1 then
			print(`readshift={rs}: must be a number of seconds in [-1, 1]`)
			process.exit(2)
		end
	end
	local mv = string.match(a, "^metrics=(.*)$")
	if mv then
		if mv ~= "0" and mv ~= "1" then
			print(`metrics={mv}: must be 0 or 1`)
			process.exit(2)
		end
		metricsOnly = mv == "1"
	end
	local sv = string.match(a, "^seamaudit=(.*)$")
	if sv then
		if sv ~= "0" and sv ~= "1" then
			print(`seamaudit={sv}: must be 0 or 1`)
			process.exit(2)
		end
		seamAudit = sv == "1"
	end
	local bv = string.match(a, "^blockaudit=(.*)$")
	if bv then
		if bv ~= "0" and bv ~= "1" then
			print(`blockaudit={bv}: must be 0 or 1`)
			process.exit(2)
		end
		blockAudit = bv == "1"
	end
	local pv = string.match(a, "^perf=(.*)$")
	if pv then
		if pv ~= "0" and pv ~= "1" then
			print(`perf={pv}: must be 0 or 1`)
			process.exit(2)
		end
		perf = pv == "1"
	end
	local cv = string.match(a, "^crn=(.*)$")
	if cv then
		if cv ~= "0" and cv ~= "1" then
			print(`crn={cv}: must be 0 or 1`)
			process.exit(2)
		end
		crn = cv == "1"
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
	local l = tonumber(string.match(a, "^latency=([%d.]+)$") or "")
	if l then
		latency = l
	end
	local tpFile = string.match(a, "^teamparams=(.+)$")
	if tpFile then
		local ok, decoded = pcall(MatchLog.decode, fs.readFile(tpFile))
		if not ok or type(decoded) ~= "table" then
			print(`teamparams={tpFile}: not a JSON object ({decoded})`)
			process.exit(2)
		end
		local tp: { [string]: { [string]: number } } = {}
		for team, set in decoded do
			local valid, why = BotParams.validate(set)
			if (team ~= "A" and team ~= "B") or not valid then
				print(`teamparams={tpFile}: team {team}: {why or "not A / B"}`)
				process.exit(2)
			end
			tp[team] = set
		end
		teamParams = tp
	end
	local file = string.match(a, "^params=(.+)$")
	if file then
		local ok, decoded = pcall(MatchLog.decode, fs.readFile(file))
		if not ok or type(decoded) ~= "table" then
			print(`params={file}: not a JSON object ({decoded})`)
			process.exit(2)
		end
		local t: { [string]: number } = {}
		for path, value in decoded do
			if not Tune.isListed(path) or type(value) ~= "number" then
				print(`params={file}: {path} is not a TuneList path with a number value`)
				process.exit(2)
			end
			t[path] = value
		end
		tune = t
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
		aimCommit = aimCommit,
		stillpointChance = stillpointChance,
		latency = latency,
		tune = tune,
		teamParams = teamParams,
		crn = crn,
		seamAudit = seamAudit,
		blockAudit = blockAudit,
		readShift = readShift,
		readShiftTimeOnly = readShiftTimeOnly,
		perf = perf,
	}, length, sha)
	local path = `{dir}/match-{seed}-{fps}.jsonl`
	if metricsOnly then
		local d = MatchMetrics.digest(MatchRecord.decodeAll(rec.lines))
		local mpath = `{dir}/{MatchMetrics.fileName(seed, fps)}`
		fs.writeFile(mpath, MatchMetrics.encode(rec.lines[1], d))
		if rec.err then
			fs.writeFile(path, MatchLog.join(rec.lines))
		else
			path = mpath
		end
	else
		fs.writeFile(path, MatchLog.join(rec.lines))
	end
	print(string.format(
		"%s  %d events  %d rallies  sets A %d B %d%s  (%.1f s)%s",
		path,
		#rec.lines,
		rec.sim.rallyNo,
		rec.sim.sets.A,
		rec.sim.sets.B,
		-- T-131: by side above; the match by team (named by the set-1 side)
		if rec.sim.match
			then string.format(
				"  match: team A %d team B %d, winner %s",
				rec.sim.match.sets.A,
				rec.sim.match.sets.B,
				tostring(rec.sim.match.winner)
			)
			else "",
		os.clock() - t0,
		if rec.err then "  INVARIANT: " .. string.sub(rec.err, 1, 300) else ""
	))
	if rec.err then
		failed += 1
	end
end
if failed > 0 then
	process.exit(1)
end
