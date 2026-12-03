--!strict
-- T-084 (test / tool helper, not shipped): record a headless MatchSim match as a MatchLog, replay a log and compare
-- it event by event, and summarise logs (match_stats).
--
-- Replay = re-run the match from its header (seed, fps, team size, difficulty, options) and require every event —
-- decisions, touches (accepted and rejected), freezes, landings, points, rotations and the 30-frame `snap`s of the roots
-- and ball — to be byte-identical. The bots' decisions come from the seeded brain, so the header alone reproduces them;
-- the recorded decisions are checked like every other event (a changed decision is a mismatch at that line).

local Config = require("../src/shared/Config")
local MatchLog = require("../src/shared/MatchLog")
local MatchSim = require("./MatchSim")
local BotBrain = require("../src/shared/BotBrain")
local PerfMinute = require("../src/shared/PerfMinute")
local Tune = require("../src/shared/Tune")

local MatchRecord = {}

MatchRecord.SET_CAP = 200 -- rallies: a "set"-length recording stops here even if the set isn't over
MatchRecord.MATCH_CAP = 500 -- T-131 rallies: a "match"-length recording stops here even if the match isn't over

export type Recording = {
	lines: { string },
	err: string?, -- the invariant violation (the log's last event is then `invariant_fail`)
	sim: MatchSim.Sim,
}

-- `length`: a rally count, "set" (play until one set is won, at most SET_CAP rallies), or "match" (T-131: the match
-- format, MatchSim opts.matchFormat: best of 3 with side swaps, until a team wins it, at most MATCH_CAP rallies).
-- `mutate` (tests): called with the new sim before the first rally.
function MatchRecord.record(
	opts: MatchSim.Options,
	length: number | string,
	sha: string?,
	mutate: ((MatchSim.Sim) -> ())?,
	onEvent: ((line: string, index: number) -> ())?
): Recording
	local o = table.clone(opts)
	o.record = true
	if length == "match" then
		o.matchFormat = true -- T-131 (the header's length says so; a replay sets it the same way)
	end
	-- T-095: `tune` (tools/match_record params=<file>) is applied on top of the current overrides for this match only;
	-- the header keeps the effective (clamped) values so a replay applies the same ones.
	local tuneBefore = Tune.snapshot()
	local tuneUsed: { [string]: number }? = nil
	if o.tune then
		local merged = table.clone(tuneBefore)
		for path, v in o.tune do
			merged[path] = v
		end
		Tune.applySnapshot(merged)
		local applied: { [string]: number } = {}
		for path in o.tune do
			applied[path] = Tune.get(path)
		end
		tuneUsed = applied
	end
	local perf = o.perf == true
	-- A-161: the test-only take-off read shift for this recording (restored below)
	local shiftBefore = BotBrain._readShiftForTests
	local timeOnlyBefore = BotBrain._readShiftTimeOnlyForTests
	BotBrain._readShiftForTests = o.readShift or 0
	BotBrain._readShiftTimeOnlyForTests = o.readShiftTimeOnly == true -- Q-117
	local sim = MatchSim.new(o)
	local teams: { [string]: { any } } = { A = {}, B = {} }
	for _, b in sim.bots do
		table.insert(teams[b.team], { id = b.id, slot = b.slot, role = b.role })
	end
	local header = MatchLog.encode({
		ev = "header",
		version = MatchLog.VERSION,
		sha = sha or "unknown",
		configHash = MatchLog.configHash(Config),
		seed = o.seed,
		fps = o.fps,
		teamSize = o.teamSize,
		length = length,
		practice = o.practice == true,
		difficulty = o.difficulty, -- nil = Config's Bot.Difficulty
		stillpointChance = o.stillpointChance,
		mapBlockSafety = o.mapBlockSafety,
		gridPhase = o.gridPhase,
		aimIgnoresBlock = o.aimIgnoresBlock,
		aimCommit = o.aimCommit,
		ownersMiss = o.ownersMiss,
		latency = o.latency,
		tune = tuneUsed,
		crn = if o.crn then true else nil, -- T-123 part 3 (0a): only when on, so a CRN-off log hashes as before
		seamAudit = if o.seamAudit then true else nil, -- A-124 (a): only when on (the read events carry more)
		blockAudit = if o.blockAudit then true else nil, -- A-141: only when on (a blockaudit line per Block)
		readShift = if o.readShift and o.readShift ~= 0 then o.readShift else nil, -- A-161: only when set (test-only read shift)
		readShiftTimeOnly = if o.readShift and o.readShift ~= 0 and o.readShiftTimeOnly then true else nil, -- Q-117
		perf = if perf then true else nil, -- T-139 part 2: only when on (perf lines carry wall times, not replayable)
		teamParams = o.teamParams, -- A-085: per-team BotParams (tools/match_record teamparams=<file>; nil = none)
		teams = teams,
		rig = "T062",
		snapEvery = MatchSim.SNAP_EVERY,
	})
	if mutate then
		mutate(sim)
	end
	sim.onEvent = onEvent
	if perf then
		-- T-139 part 2: the live recording's `perf` line, once per Recording.PerfSeconds of game time; the server step is
		-- the sim frame's wall time (no clients here, so `players` is empty). Wall times differ run to run: replay
		-- compares perf lines by position only (MatchRecord.replay).
		local tally = PerfMinute.newServer()
		local from = sim.game
		sim.onStep = function(s: MatchSim.Sim, stepMs: number)
			PerfMinute.addStep(tally, stepMs, Config.Recording)
			if s.game - from >= Config.Recording.PerfSeconds then
				MatchSim.emit(
					s,
					"perf",
					PerfMinute.perfEvent(PerfMinute.serverStats(tally), {}, s.game - from)
				)
				from = s.game
			end
		end
	end
	local ok, err = pcall(function()
		if length == "set" then
			while sim.sets.A + sim.sets.B == 0 and sim.rallyNo < MatchRecord.SET_CAP do
				MatchSim.rally(sim)
			end
		elseif length == "match" then
			local m = sim.match :: any
			while m.winner == nil and sim.rallyNo < MatchRecord.MATCH_CAP do
				MatchSim.rally(sim)
			end
		else
			for _ = 1, length :: number do
				MatchSim.rally(sim)
			end
		end
	end)
	BotBrain._readShiftForTests = shiftBefore
	BotBrain._readShiftTimeOnlyForTests = timeOnlyBefore
	if o.tune then
		Tune.applySnapshot(tuneBefore)
	end
	local lines = { header }
	for _, line in sim.events :: { string } do
		table.insert(lines, line)
	end
	return { lines = lines, err = if ok then nil else tostring(err), sim = sim }
end

-- A failing CI match: record it again and write the log to .cache/matchlogs/ (gitignored; CI uploads it as an
-- artifact). Returns the path.
function MatchRecord.saveFailure(opts: MatchSim.Options, length: number | string): string
	local fs = (require :: any)("@lune/fs")
	local rec = MatchRecord.record(opts, length, "ci")
	local dir = ".cache/matchlogs"
	fs.writeDir(dir)
	local path = `{dir}/fail-{opts.seed}-{opts.fps}-{opts.teamSize}.jsonl`
	fs.writeFile(path, MatchLog.join(rec.lines))
	return path
end

-- The options a header describes.
function MatchRecord.optionsOf(header: any): MatchSim.Options
	return {
		fps = header.fps,
		teamSize = header.teamSize,
		seed = header.seed,
		practice = header.practice,
		difficulty = header.difficulty,
		stillpointChance = header.stillpointChance,
		mapBlockSafety = header.mapBlockSafety,
		gridPhase = header.gridPhase,
		aimIgnoresBlock = header.aimIgnoresBlock,
		aimCommit = header.aimCommit,
		ownersMiss = header.ownersMiss,
		latency = header.latency,
		tune = header.tune,
		teamParams = header.teamParams,
		crn = if header.crn == true then true else nil,
		seamAudit = if header.seamAudit == true then true else nil,
		blockAudit = if header.blockAudit == true then true else nil,
		readShift = if type(header.readShift) == "number" then header.readShift else nil,
		readShiftTimeOnly = if header.readShiftTimeOnly == true then true else nil,
		perf = if header.perf == true then true else nil,
	}
end

-- T-139 part 2: a `perf` line carries wall times (different every run), so replay compares it by position only.
local PERF_TAG = '"ev":"perf"'
local function isPerf(line: string?): boolean
	return line ~= nil and string.find(line, PERF_TAG, 1, true) ~= nil
end

function MatchRecord.sameLine(expected: string?, got: string): boolean
	return expected == got or (isPerf(expected) and isPerf(got))
end

-- The lines with every perf line replaced by the bare tag (for MatchLog.firstMismatch).
function MatchRecord.perfBlind(lines: { string }): { string }
	local out = table.create(#lines)
	for i, l in lines do
		out[i] = if isPerf(l) then PERF_TAG else l
	end
	return out
end

export type ReplayResult = {
	ok: boolean,
	reason: string?, -- "mismatch" | "config" | "version" | "header"
	line: number?,
	expected: string?,
	got: string?,
	events: number,
	stopped: boolean?, -- T-094: stopFrame reached (every event before it matched)
	sim: MatchSim.Sim?, -- with stopFrame: the replayed sim at that frame (its rally log, bots, ball)
}

-- `stopFrame` (T-094, tools/match_replay --stop): replay up to the first event at that frame and hand back the sim there.
function MatchRecord.replay(lines: { string }, stopFrame: number?): ReplayResult
	local okHeader, header = pcall(MatchLog.decode, lines[1] or "")
	if not okHeader or type(header) ~= "table" or header.ev ~= "header" then
		return { ok = false, reason = "header", line = 1, events = #lines }
	end
	if header.version ~= MatchLog.VERSION then
		return {
			ok = false,
			reason = "version",
			line = 1,
			expected = tostring(header.version),
			events = #lines,
		}
	end
	local hash = MatchLog.configHash(Config)
	if header.configHash ~= hash then
		-- A different Config replays a different match: say so instead of reporting the first diverging event.
		return {
			ok = false,
			reason = "config",
			line = 1,
			expected = header.configHash,
			got = hash,
			events = #lines,
		}
	end
	-- Stop at the first diverging event (index + 1: the header is line 1) instead of playing the match out.
	local STOP = "MatchRecord.replay: mismatch"
	local STOP_AT = "MatchRecord.replay: stop frame"
	local stoppedAt: number? = nil
	local again = MatchRecord.record(
		MatchRecord.optionsOf(header),
		header.length,
		header.sha,
		nil,
		function(line: string, index: number)
			local frame = if stopFrame then tonumber(string.match(line, '"frame":(%d+)')) else nil
			if stopFrame and frame and frame >= stopFrame then
				stoppedAt = index
				error(STOP_AT, 0)
			end
			if not MatchRecord.sameLine(lines[index + 1], line) then
				error(STOP, 0)
			end
		end
	)
	if stoppedAt then
		return { ok = true, events = stoppedAt - 1, stopped = true, sim = again.sim }
	end
	local line, expected, got =
		MatchLog.firstMismatch(MatchRecord.perfBlind(lines), MatchRecord.perfBlind(again.lines))
	if line then
		return {
			ok = false,
			reason = "mismatch",
			line = line,
			expected = expected,
			got = got,
			events = #lines,
		}
	end
	return { ok = true, events = #lines }
end

-- match_stats -------------------------------------------------------------------------------------------------------

export type Summary = {
	counts: { [string]: number },
	runY: { number }?, -- T-104: contact heights of running attacks
	standY: { number }?, -- T-104: ... of standing ones
	rejected: { { kind: string, reason: string, who: number, frame: number, t: number } },
	-- R-053: one row per contested loser (MatchSim `contest` events): winner vs loser, `gap` = loser.at - winner.at
	-- (clientTime, s; < 0 = the loser touched earlier).
	contests: {
		{
			frame: number,
			who: number,
			kind: string,
			loser: number,
			loserKind: string,
			reason: string,
			sameTeam: boolean,
			gap: number,
		}
	},
	-- R-054 step 1: one row per un-blocked attack with a `digreach` event (slack = flight - tti, s; >= 0 = reachable).
	reach: {
		{
			slack: number,
			slackIdeal: number,
			slackNoReact: number,
			isIn: boolean,
			dug: boolean,
			flight: number,
		}
	},
	-- R-055: the `attack` events (AttackProbe reports + hitter / team / contact).
	probes: { any }?,
	-- T-094: the `miss` events (BotTeam.missAudit per ball that came down untouched on a side, In only), with the
	-- log's seed so each row replays (tools/match_replay <log> --stop <frame>).
	misses: { any }?,
	-- T-123 part 3 (0d): each rally's time in order (counts.rallyTime is their running sum), so tests/MatchMetrics can
	-- merge per-match summaries into the same float sum.
	rallyTimes: { number }?,
}

local function inc(c: { [string]: number }, key: string, n: number?)
	c[key] = (c[key] or 0) + (n or 1)
end

-- Counts from one or more decoded logs (each a list of events). Definitions (per rally, from the accepted touches):
--   attack       an accepted non-serve Spike
--   kill         the attacking team wins, touched no more after that spike, and it wasn't dug
--   attackError  the spike is the rally's last touch and the attacking team loses (out / antenna / net)
--   stuffBlock   the next touch is an opponent's Block, it is the last touch, and the blockers win
--   blockTouch   the next touch is an opponent's Block
--   dig          the opponents play the attack on with a Receive / Dive (after a block touch or not) and touch again
--   ace          only the serve was touched and the serving team won; serveError = the serving team lost before a return
--   stillpoint   a freeze in the rally; stillpointPoint = the freezing team won that rally
-- T-090 part 9b: a block-cover (tip) bot counts as there when its root is within this many flat studs of its spot at the
-- attack's contact.
MatchRecord.TIP_AT = 1.5

export type AttackOutcome = {
	kill: boolean, -- the attacking team won the point, nobody on it touched the ball again, and it wasn't dug
	dug: boolean, -- a defender's Receive / Dive before the attacking team touched it again, and not the last touch
	blockTouch: boolean, -- the next touch was the other team's Block
	stuff: boolean, -- ... and it was the last touch, and the blockers' team won
	error: boolean, -- the attack was the rally's last touch and the attacking team lost
}

-- T-096 part 3: the outcome of the attack at touches[i] in a rally `winner` won (the kill / dig / block / error rules
-- summarise counts; one definition so per-attack tables add up to the sweep's numbers).
function MatchRecord.attackOutcome(touches: { any }, i: number, winner: string): AttackOutcome
	local tch = touches[i]
	local nextT = touches[i + 1]
	local last = #touches
	local attackerAgain = false
	for j = i + 1, last do
		if touches[j].team == tch.team then
			attackerAgain = true
		end
	end
	local blockTouch = nextT ~= nil and nextT.team ~= tch.team and nextT.kind == "Block"
	local dug = false
	for j = i + 1, last do
		local a = touches[j]
		if a.team == tch.team then
			break
		end
		if (a.kind == "Receive" or a.kind == "Dive") and j < last then
			dug = true
			break
		end
	end
	local kill = not attackerAgain and not dug and winner == tch.team
	return {
		kill = kill,
		dug = dug,
		blockTouch = blockTouch,
		stuff = blockTouch and last == i + 1 and winner == nextT.team,
		error = not kill and last == i and winner ~= tch.team,
	}
end

function MatchRecord.summarise(logs: { { any } }): Summary
	local c: { [string]: number } = {}
	local rejected = {}
	local contests = {}
	local reach = {}
	local probes = {}
	local misses = {}
	local runY, standY = {}, {} -- T-104: attack contact heights (Y) by take-off
	local rallyTimes = {}
	for _, events in logs do
		inc(c, "matches")
		local rally: any = nil
		local seed = nil
		local tips: { [number]: { number } } = {}
		for _, e in events do
			local ev = e.ev
			if ev == "header" then
				seed = e.seed
			elseif ev == "miss" then
				inc(c, "audited")
				if e.reachable then
					inc(c, "missReachable")
					inc(c, `miss_{e.reason}`)
				end
				local row = table.clone(e)
				row.seed = seed
				table.insert(misses, row)
			elseif ev == "rally" then
				table.clear(tips)
				rally =
					{ serving = e.serving, start = e.t, touches = {}, freezes = {}, reach = {}, probe = {} }
			elseif ev == "plan" then
				-- R-074: backups per set / receive plan, their press, attackers taken, attackers free per set.
				local k = if e.what == "set" then "Set" else "Receive"
				inc(c, `plans{k}`)
				if e.backup then
					inc(c, `backups{k}`)
					inc(c, `backupPress_{e.press or "none"}`)
					if e.backupAttacker then
						inc(c, `backupAttackers{k}`)
					end
				end
				if k == "Set" then
					inc(c, "freeAttackersSet", e.freeAttackers or 0)
				end
			elseif ev == "read" then
				inc(c, "reads")
			elseif ev == "blockplan" then
				-- T-090 part 9c: the block search's audit per opponents' set.
				inc(c, "blockPlans")
				local went = e.went or 0
				inc(c, if went >= 2 then "blockPlan2" elseif went == 1 then "blockPlan1" else "blockPlan0")
				for _, k in e.kinds or {} do
					inc(c, `blockKind_{k}`)
				end
				if e.noTry then
					inc(c, "blockNoTry")
				end
			elseif ev == "decision" and e.action == "dive" and e.params and e.params.predive then
				inc(c, "preDives")
			elseif ev == "decision" and e.params and e.params.defence == "tip" and e.params.goal then
				-- T-090 part 9b: the block-cover (tip) spot, judged at the next attack's contact (attack.defenders).
				tips[e.bot] = e.params.goal
			elseif ev == "touch" and rally then
				if e.accepted then
					-- T-090: saves by the backup helper / a pre-dive, and our own block covered (the next touch
					-- after our Block is ours).
					if e.task == "backup" then
						inc(c, "backupSaves")
					elseif e.task == "predive" and e.kind == "Dive" then
						inc(c, "preDiveDigs")
					end
					local prev = rally.touches[#rally.touches]
					if prev and prev.kind == "Block" and prev.team == e.team and e.kind ~= "Block" then
						inc(c, "coverSaves")
					end
					-- R-074: set -> attack (the next touch after our Set is our Spike / Feint).
					if e.kind == "Set" then
						inc(c, "sets")
					elseif
						prev
						and prev.kind == "Set"
						and prev.team == e.team
						and (e.kind == "Spike" or e.kind == "Feint")
					then
						inc(c, "setAttacks")
					end
					table.insert(rally.touches, e)
				else
					inc(c, "rejected")
					inc(c, `rejected_{e.kind}_{e.reason}`)
					table.insert(
						rejected,
						{ kind = e.kind, reason = tostring(e.reason), who = e.who, frame = e.frame, t = e.t }
					)
				end
			elseif ev == "digreach" and rally then
				local last = rally.touches[#rally.touches]
				if last and last.who == e.who and last.kind == "Spike" then
					rally.reach[last] = e
				end
			elseif ev == "contest" then
				inc(c, "contests")
				for _, l in e.losers do
					local gap = l.at - e.at
					inc(c, "contestLosers")
					-- A stale loser (never judged first) that touched earlier than the winner = won by a later request.
					if l.reason == "stale" and gap < 0 then
						inc(c, "contestWonLater")
					end
					table.insert(contests, {
						frame = e.frame,
						who = e.who,
						kind = e.kind,
						loser = l.who,
						loserKind = l.kind,
						reason = tostring(l.reason),
						sameTeam = l.team == e.team,
						gap = gap,
					})
				end
			elseif ev == "empty" then
				inc(c, "staminaEmpties") -- T-104
			elseif ev == "attack" then
				-- T-104: running vs standing attacks and their contact heights
				if e.running then
					inc(c, "attacksRunning")
					table.insert(runY, e.contact[2])
				else
					table.insert(standY, e.contact[2])
				end
				-- T-090 part 9c: the probe of the last spike (its blockers in the air at contact).
				local last = rally and rally.touches[#rally.touches]
				if last and last.kind == "Spike" and last.who == e.hitter then
					rally.probe[last] = e
				end
				for _, d in e.defenders or {} do
					local g = tips[d.id]
					if g then
						inc(c, "tipCovers")
						local dx, dz = d.pos[1] - g[1], d.pos[3] - g[3]
						if math.sqrt(dx * dx + dz * dz) <= MatchRecord.TIP_AT then
							inc(c, "tipArrived")
						end
					end
				end
				table.clear(tips)
				-- R-055: per-attack block probe (AttackProbe).
				inc(c, "probes")
				if e.active then
					inc(c, "probeActive")
				end
				if e.seen == "block" then
					inc(c, "probeSeenBlock")
				end
				if e.real ~= nil and e.real <= 0 then
					inc(c, "probeRealTouch")
				end
				if (e.jumpers or 0) > 0 then
					inc(c, "probeJumpers")
				end
				table.insert(probes, e)
			elseif ev == "freeze" and rally then
				table.insert(rally.freezes, e.team)
			elseif ev == "invariant_fail" then
				inc(c, "invariantFails")
			elseif ev == "point" and rally then
				local winner = e.team
				local touches = rally.touches
				inc(c, "rallies")
				inc(c, "rallyTouches", #touches)
				inc(c, "rallyTime", e.t - rally.start)
				table.insert(rallyTimes, e.t - rally.start)
				inc(c, `points_{e.reason}`)
				if winner ~= rally.serving then
					inc(c, "sideOuts")
				end
				local first = touches[1]
				if first and first.serve then
					inc(c, "serves")
					local returned = false
					for i = 2, #touches do
						if touches[i].team ~= rally.serving and touches[i].kind ~= "Block" then
							returned = true
							break
						end
					end
					if #touches == 1 and winner == rally.serving then
						inc(c, "aces")
					elseif not returned and winner ~= rally.serving then
						inc(c, "serveErrors")
					end
				elseif not first then
					inc(c, "serveErrors") -- toss never hit / serve clock / foot fault
				end
				for i, tch in touches do
					if tch.kind == "Spike" and not tch.serve then
						inc(c, "attacks")
						local out = MatchRecord.attackOutcome(touches, i, winner)
						if out.blockTouch then
							inc(c, "blockTouches")
							if out.stuff then
								inc(c, "stuffBlocks")
							end
						end
						local dug = out.dug
						if dug then
							inc(c, "digs")
						end
						-- T-090 part 9c: attacks by blockers in the air at contact, their kills, soft blocks dug.
						local probe = rally.probe[tch]
						local nb = if probe then probe.jumpers or 0 else nil
						local bucket = if nb == nil
							then nil
							elseif nb >= 2 then "2"
							elseif nb == 1 then "1"
							else "0"
						local blockTouch = out.blockTouch
						if bucket then
							inc(c, `attacksB{bucket}`)
						end
						local running = probe ~= nil and probe.running == true -- T-104
						if probe then
							inc(c, if running then "spikesRunning" else "spikesStanding")
						end
						if blockTouch and not out.stuff then
							inc(c, "softBlocks")
							if dug then
								inc(c, "softBlockDigs")
							end
						end
						local r = rally.reach[tch]
						local blocked = out.blockTouch
						if r and not blocked then
							table.insert(reach, {
								slack = r.flight - r.tti,
								slackIdeal = r.flight - r.ttiIdeal,
								slackNoReact = r.flight - r.ttiNoReact,
								isIn = r.isIn,
								dug = dug,
								flight = r.flight,
							})
						end
						if out.kill then
							inc(c, "kills")
							if bucket then
								inc(c, `killsB{bucket}`)
							end
							if probe then
								inc(c, if running then "killsRunning" else "killsStanding")
							end
						elseif out.error then
							inc(c, "attackErrors")
						end
					end
				end
				for _, team in rally.freezes do
					inc(c, "stillpoints")
					if team == winner then
						inc(c, "stillpointPoints")
					end
				end
				rally = nil
			end
		end
	end
	return {
		counts = c,
		rejected = rejected,
		contests = contests,
		reach = reach,
		probes = probes,
		misses = misses,
		runY = runY,
		standY = standY,
		rallyTimes = rallyTimes,
	}
end

local function pct(a: number?, b: number?): string
	if not b or b == 0 then
		return "-"
	end
	return string.format("%.1f %%", 100 * (a or 0) / b)
end

-- The human-readable summary lines.
-- T-090 part 7: bin edges (studs) of the touched-box margin histogram.
MatchRecord.MARGIN_BINS = { -1, -0.6, -0.3, -0.1, -0.03 }

-- Probes whose spike went more than 0.3 studs inside an active block box.
function MatchRecord.wellInside(probes: { any }): number
	local n = 0
	for _, e in probes do
		if type(e.real) == "number" and e.real < -0.3 then
			n += 1
		end
	end
	return n
end

-- T-104: the median of a list (nil if empty).
local function median(xs: { number }?): number?
	if not xs or #xs == 0 then
		return nil
	end
	local t = table.clone(xs)
	table.sort(t)
	local n = #t
	return if n % 2 == 1 then t[(n + 1) // 2] else (t[n // 2] + t[n // 2 + 1]) / 2
end

-- T-104 part 1: running vs standing attacks (share, median contact Y, kill %), stamina empties per match.
function MatchRecord.runLine(s: Summary): string
	local c = s.counts
	local function y(xs: { number }?): string
		local m = median(xs)
		return if m then string.format("%.2f", m) else "-"
	end
	return `running attacks (T-104): {c.attacksRunning or 0} / {c.probes or 0} ({pct(
		c.attacksRunning,
		c.probes
	)})  contact Y median running {y(s.runY)} / standing {y(s.standY)}  kill running {pct(
		c.killsRunning,
		c.spikesRunning
	)} / standing {pct(c.killsStanding, c.spikesStanding)}  stamina empties {c.staminaEmpties or 0} ({string.format(
		"%.2f",
		(c.staminaEmpties or 0) / math.max(c.matches or 0, 1)
	)} / match)`
end

function MatchRecord.report(s: Summary): { string }
	local c = s.counts
	local out = {}
	local rallies = c.rallies or 0
	table.insert(
		out,
		string.format(
			"matches %d  rallies %d  touches/rally %.2f  s/rally %.2f",
			c.matches or 0,
			rallies,
			(c.rallyTouches or 0) / math.max(rallies, 1),
			(c.rallyTime or 0) / math.max(rallies, 1)
		)
	)
	-- T-129 / A-127: MatchSim.MAX_RALLY is a 180 s backstop now, so a runaway rally shows here instead of stopping the run.
	if s.rallyTimes then
		local over30, over60, longest = 0, 0, 0
		for _, t in s.rallyTimes do
			if t > 30 then
				over30 += 1
			end
			if t > 60 then
				over60 += 1
			end
			longest = math.max(longest, t)
		end
		table.insert(
			out,
			string.format("long rallies: > 30 s %d  > 60 s %d  max %.1f s", over30, over60, longest)
		)
	end
	local reasons = {}
	for k, v in c do
		if string.sub(k, 1, 7) == "points_" then
			table.insert(reasons, `{string.sub(k, 8)} {v}`)
		end
	end
	table.sort(reasons)
	table.insert(out, "points by reason: " .. table.concat(reasons, ", "))
	table.insert(out, `side-out {pct(c.sideOuts, rallies)}`)
	table.insert(out, `serve: ace {pct(c.aces, c.serves)}  error {pct(c.serveErrors, rallies)} (of rallies)`)
	table.insert(
		out,
		`attack ({c.attacks or 0}): kill {pct(c.kills, c.attacks)}  error {pct(c.attackErrors, c.attacks)}  stuff-blocked {pct(
			c.stuffBlocks,
			c.attacks
		)}`
	)
	table.insert(
		out,
		`block touch {pct(c.blockTouches, c.attacks)}  dig {pct(c.digs, c.attacks)}  Stillpoint {c.stillpoints or 0} uses -> point {pct(
			c.stillpointPoints,
			c.stillpoints
		)}`
	)
	if (c.probes or 0) > 0 then
		local function median(key: string): string
			local xs = {}
			for _, e in s.probes or {} do
				if type(e[key]) == "number" then
					table.insert(xs, e[key])
				end
			end
			if #xs == 0 then
				return "-"
			end
			table.sort(xs)
			return string.format("%.3f", xs[math.floor((#xs + 1) / 2)])
		end
		table.insert(
			out,
			`block probe ({c.probes}): block active at contact {pct(c.probeActive, c.probes)}  a jumping blocker {pct(
				c.probeJumpers,
				c.probes
			)}  hitter saw block {pct(c.probeSeenBlock, c.probes)}  real box touched {pct(
				c.probeRealTouch,
				c.probes
			)}`
		)
		table.insert(
			out,
			`  nearest blocker (median): take-off - hitter take-off {median("lead")} s  closest {median(
				"closest"
			)} studs at +{median("closestAt")} s  root y {median("closestRootY")}`
		)
		-- T-090 part 7 (A-050): how deep inside an active box the touched spikes went (real <= 0), so knife-edge
		-- blocks show up.
		local edges = MatchRecord.MARGIN_BINS
		local bins = table.create(#edges + 1, 0)
		local touched = 0
		for _, e in s.probes or {} do
			if type(e.real) == "number" and e.real <= 0 then
				touched += 1
				local i = #edges + 1
				for k, edge in edges do
					if e.real < edge then
						i = k
						break
					end
				end
				bins[i] += 1
			end
		end
		if touched > 0 then
			local parts = {}
			for k = 1, #bins do
				local label = if k == 1
					then `< {edges[1]}`
					elseif k > #edges then `{edges[#edges]}..0`
					else `{edges[k - 1]}..{edges[k]}`
				table.insert(parts, `{label}: {bins[k]}`)
			end
			table.insert(
				out,
				`  touched-box margin ({touched}, studs): {table.concat(parts, " | ")}  well inside (< -0.3) {pct(
					MatchRecord.wellInside(s.probes or {}),
					touched
				)}`
			)
		end
	end
	if (c.blockPlans or 0) > 0 then
		table.insert(
			out,
			`block (T-090 part 9c): plans {c.blockPlans} -> 0 / 1 / 2+ blockers {c.blockPlan0 or 0} / {c.blockPlan1 or 0} / {c.blockPlan2 or 0}  kinds plan {c.blockKind_plan or 0} peak {c.blockKind_peak or 0} late {c.blockKind_late or 0}  no-try {pct(
				c.blockNoTry,
				c.blockPlans
			)}`
		)
		table.insert(
			out,
			`  attacks by blockers up at contact 0 / 1 / 2+: {c.attacksB0 or 0} / {c.attacksB1 or 0} / {c.attacksB2 or 0}  kill {pct(
				c.killsB0,
				c.attacksB0
			)} / {pct(c.killsB1, c.attacksB1)} / {pct(c.killsB2, c.attacksB2)}  soft blocks {c.softBlocks or 0} -> dug {pct(
				c.softBlockDigs,
				c.softBlocks
			)}`
		)
	end
	table.insert(
		out,
		`defence (T-090): reads {c.reads or 0}  pre-dives {c.preDives or 0} (dug {c.preDiveDigs or 0})  backup saves {c.backupSaves or 0}  cover saves off our block {c.coverSaves or 0}  tip cover at its spot at contact {c.tipArrived or 0} / {c.tipCovers or 0}`
	)
	table.insert(
		out,
		string.format(
			"backup (R-074): per set %d / %d (attackers %d, free attackers / set %.2f)  per receive %d / %d  presses Set %d Receive %d none %d  saves %d  set -> attack %s",
			c.backupsSet or 0,
			c.plansSet or 0,
			c.backupAttackersSet or 0,
			(c.freeAttackersSet or 0) / math.max(c.plansSet or 0, 1),
			c.backupsReceive or 0,
			c.plansReceive or 0,
			c.backupPress_Set or 0,
			c.backupPress_Receive or 0,
			c.backupPress_none or 0,
			c.backupSaves or 0,
			pct(c.setAttacks, c.sets)
		)
	)
	table.insert(out, MatchRecord.runLine(s))
	table.insert(out, `invariant failures {c.invariantFails or 0}  rejected touches {c.rejected or 0}`)
	local byReason = {}
	for k, v in c do
		if string.sub(k, 1, 9) == "rejected_" then
			table.insert(byReason, `  {string.sub(k, 10)}: {v}`)
		end
	end
	table.sort(byReason)
	for _, line in byReason do
		table.insert(out, line)
	end
	table.insert(
		out,
		string.format(
			"contested touches %d (%.2f / 100 rallies), %d losers, won by a later request %d",
			c.contests or 0,
			100 * (c.contests or 0) / math.max(rallies, 1),
			c.contestLosers or 0,
			c.contestWonLater or 0
		)
	)
	return out
end

-- R-054 step 1: histograms of flight - tti (s; >= 0 = the best defender gets there in time) over the un-blocked attacks
-- that land in court: from where the defenders stood at contact, from the best spot reachable after the set's peak,
-- and that without reaction. Plus the dig rate among the reachable ones.
MatchRecord.REACH_BINS = { -1, -0.5, -0.25, 0, 0.25, 0.5 }

-- T-094: the missed-reachable table (by reason, role and the touch that sent the ball), unreachable shortfalls,
-- and the 10 clearest misses (most slack) with seed / frame.
function MatchRecord.missReport(s: Summary): { string }
	local c = s.counts
	local rows = s.misses or {}
	local out = {}
	local reachable, unreachable = {}, {}
	for _, m in rows do
		table.insert(if m.reachable then reachable else unreachable, m)
	end
	table.insert(
		out,
		string.format(
			"missed balls (T-094): %d balls came down In untouched on a side; reachable %d (%s of %d attacks, %s of those balls)",
			#rows,
			#reachable,
			pct(#reachable, c.attacks),
			c.attacks or 0,
			pct(#reachable, #rows)
		)
	)
	local function tally(key: string, list: { any }): { string }
		local n: { [string]: number } = {}
		local keys = {}
		for _, m in list do
			local k = tostring(m[key])
			if n[k] == nil then
				table.insert(keys, k)
			end
			n[k] = (n[k] or 0) + 1
		end
		table.sort(keys, function(a, b)
			if n[a] ~= n[b] then
				return n[a] > n[b]
			end
			return a < b
		end)
		local parts = {}
		for _, k in keys do
			table.insert(parts, string.format("%s %d (%s)", k, n[k], pct(n[k], #list)))
		end
		return parts
	end
	if #reachable > 0 then
		table.insert(out, "  by reason: " .. table.concat(tally("reason", reachable), ", "))
		local detailed = {}
		for _, m in reachable do
			if m.detail then
				table.insert(detailed, { key = `{m.reason}:{m.detail}` })
			end
		end
		if #detailed > 0 then
			table.insert(out, "  details: " .. table.concat(tally("key", detailed), ", "))
		end
		table.insert(out, "  by role: " .. table.concat(tally("role", reachable), ", "))
		table.insert(out, "  by sending touch: " .. table.concat(tally("kind", reachable), ", "))
	end
	if #unreachable > 0 then
		local short = {}
		for _, m in unreachable do
			if type(m.studs) == "number" then
				table.insert(short, m.studs)
			end
		end
		table.sort(short)
		local function q(f: number): number
			return if #short > 0 then short[math.clamp(math.floor(f * #short) + 1, 1, #short)] else 0
		end
		table.insert(
			out,
			string.format(
				"  unreachable %d: studs short p25 %.1f / median %.1f / p75 %.1f (by sending touch: %s)",
				#unreachable,
				q(0.25),
				q(0.5),
				q(0.75),
				table.concat(tally("kind", unreachable), ", ")
			)
		)
	end
	table.sort(reachable, function(a, b)
		if a.slack ~= b.slack then
			return a.slack > b.slack
		end
		return a.frame < b.frame
	end)
	if #reachable > 0 then
		table.insert(
			out,
			"  clearest 10 (most slack first; replay: tools/match_replay <log> --stop <frame>):"
		)
	end
	for i = 1, math.min(10, #reachable) do
		local m = reachable[i]
		table.insert(
			out,
			string.format(
				"    seed %s frame %d t %.3f: bot %s (%s) %s%s slack %.3f s%s, after %s by %s",
				tostring(m.seed),
				m.frame,
				m.t,
				tostring(m.bot),
				tostring(m.role),
				m.reason,
				if m.detail then ":" .. m.detail else "",
				m.slack,
				if type(m.by) == "number" then string.format(" by %+.3f s", m.by) else "",
				tostring(m.kind),
				tostring(m.hitter)
			)
		)
	end
	return out
end

function MatchRecord.reachReport(s: Summary): { string }
	local rows = {}
	local outCount = 0
	for _, r in s.reach do
		if r.isIn then
			table.insert(rows, r)
		else
			outCount += 1
		end
	end
	local out = {}
	table.insert(
		out,
		string.format(
			"dig reach (R-054): %d un-blocked attacks landing in, %d out; mean flight %.3f s",
			#rows,
			outCount,
			(function()
				local sum = 0
				for _, r in rows do
					sum += r.flight
				end
				return sum / math.max(#rows, 1)
			end)()
		)
	)
	local bins = MatchRecord.REACH_BINS
	local labels = { string.format("< %.2f", bins[1]) }
	for i = 1, #bins - 1 do
		table.insert(labels, string.format("%.2f..%.2f", bins[i], bins[i + 1]))
	end
	table.insert(labels, string.format(">= %.2f", bins[#bins]))
	local function hist(key: string): { number }
		local h = table.create(#bins + 1, 0)
		for _, r in rows do
			local v = (r :: any)[key]
			local k = #bins + 1
			for i, edge in bins do
				if v < edge then
					k = i
					break
				end
			end
			h[k] += 1
		end
		return h
	end
	table.insert(out, "  flight - tti (s):   " .. table.concat(labels, " | "))
	for _, row in
		{ { "at contact", "slack" }, { "ideal spot", "slackIdeal" }, { "ideal, 0 react", "slackNoReact" } }
	do
		local h = hist(row[2])
		local cells = {}
		local reachable = 0
		for _, r in rows do
			if (r :: any)[row[2]] >= 0 then
				reachable += 1
			end
		end
		for _, n in h do
			table.insert(cells, pct(n, #rows))
		end
		table.insert(
			out,
			string.format(
				"  %-15s reachable %s: %s",
				row[1],
				pct(reachable, #rows),
				table.concat(cells, " | ")
			)
		)
	end
	local reachable, dug = 0, 0
	for _, r in rows do
		if r.slack >= 0 then
			reachable += 1
			if r.dug then
				dug += 1
			end
		end
	end
	table.insert(
		out,
		string.format("  dug when reachable at contact: %d / %d (%s)", dug, reachable, pct(dug, reachable))
	)
	return out
end

function MatchRecord.decodeAll(lines: { string }): { any }
	local events = {}
	for _, line in lines do
		table.insert(events, MatchLog.decode(line))
	end
	return events
end

return MatchRecord
