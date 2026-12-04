--!strict
-- A-161 (Q-116, test / tool helper, not shipped): the take-off read cause table. One headless set per seed, recorded
-- in process with read-only hooks on the defence's take-off read (BotDriver.takeoffBlock, BotBrain.commitDefence) and
-- on the frames (MatchSim onStep), so every number comes from the same match the summary counts. Per take-off read:
--   * wrong hitter: the read's hitter is not the one who spikes next (R-187's case), and whether the flag-0 pick
--     (BotBrain.attackTakeoff at Bot.TakeoffJumpRead 0, same moment) differs;
--   * the read's contact time vs the real spike contact (signed s), its block crossing vs the real spike's crossing of
--     the net plane (|dZ| studs);
--   * the block at the real crossing: the defending blocker in the air whose box is laterally closest (box gap = |box
--     centre Z - crossing Z| - BotBrain.blockHalfSpan, <= 0 covers) and its box top - the ball's Y there;
--   * the predicted spike speed (takeoffRead's and commitDefence's, from tc - take-off / tc - now) vs the real one;
--   * takeoffBlock's changes: re-times (same block task, new jumpAt), re-assigns (a new block task), back to base, and
--     diggers pulled into the block (a body with no block task before that holds one after);
--   * the commit's diggers: the one whose goal lies nearest the real spike's flat path (the owner), that distance and
--     its planned arrival (goalAt) - the time the ball passes there (negative = early);
--   * the attack's outcome (MatchRecord.attackOutcome: block touch / dug / kill / error).
-- The hooks only read (attackTakeoff / takeoffRead / predictContact are pure), so the match is the plain recording's:
-- tests/ReadCause.spec pins that.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local Config = require("../src/shared/Config")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")

local ReadCause = {}

export type Dig = { id: number, kind: string, goal: Vector3, goalAt: number }

export type Read = {
	t: number,
	team: string,
	hitter: number,
	f0: number?, -- the flag-0 pick at the same moment (nil = none)
	tc: number?,
	contact: Vector3?,
	sp: number?, -- takeoffRead's speed power (0..1 of Spike.MaxSpeed)
	csp: number?, -- commitDefence's speed power
	cross: Vector3?,
	crossAt: number?,
	retime: number,
	reassign: number,
	base: number,
	pulled: number,
	digs: { Dig },
}

export type Spike = {
	t: number,
	hitter: number,
	team: string,
	contact: Vector3,
	speed: number,
	traj: Trajectory.Trajectory,
	cross: Vector3?,
	crossAt: number?,
	boxGap: number?, -- the nearest airborne blocker's lateral box gap at the crossing (nil = nobody in the air on a block)
	boxTop: number?, -- its box top - the ball's Y at the crossing
}

export type Row = {
	read: Read,
	spike: Spike?,
	outcome: MatchRecord.AttackOutcome?,
	ownerDist: number?,
	ownerSlack: number?,
}

export type Arm = {
	name: string,
	rows: { Row },
	summary: MatchRecord.Summary,
	reads: number,
	unpaired: number,
}

-- the time and point where `traj` (from `from`) crosses the net plane X = 0, before it lands; nil = it doesn't
function ReadCause.crossing(traj: Trajectory.Trajectory, from: number): (number?, Vector3?)
	local landT = (Trajectory.landing(traj, BallSim.floorContactY()))
	local t = Trajectory.planeCrossTime(traj, "X", 0, landT - traj.t0)
	if t == nil or t < from - 1e-9 or t > landT then
		return nil, nil
	end
	return t, Trajectory.positionAt(traj, t)
end

-- the time the ball on `traj` passes flat-closest to `goal` (from `from` until it lands) and that distance
function ReadCause.closest(traj: Trajectory.Trajectory, from: number, goal: Vector3): (number, number)
	local landT = (Trajectory.landing(traj, BallSim.floorContactY()))
	local bestT, bestD = from, math.huge
	local t = from
	while t <= landT + 1e-9 do
		local p = Trajectory.positionAt(traj, t)
		local d = Vector3.new(p.X - goal.X, 0, p.Z - goal.Z).Magnitude
		if d < bestD then
			bestT, bestD = t, d
		end
		t += 1 / 120
	end
	return bestT, bestD
end

local function speedPower(tau: number): number
	return TouchMath.spikeSpeed(TouchMath.spikeCharge(tau)) / Tune.get("Spike.MaxSpeed")
end

-- One set (or `length` rallies) on `seed` at Bot.TakeoffJumpRead `flag` with the test-only read shift `shift` (s);
-- `timeOnly` (Q-117): the shift moves only the read's times, not its place. Returns the reads, the spikes, the log lines.
function ReadCause.record(
	seed: number,
	flag: number,
	shift: number,
	length: (number | string)?,
	timeOnly: boolean?,
	extra: { [string]: number }? -- A-165: more Tune overrides for the arm (e.g. Bot.DirectionRead)
): ({ Read }, { Spike }, { string })
	local reads: { Read } = {}
	local spikes: { Spike } = {}
	local origTB = BotDriver.takeoffBlock
	local origCD = BotBrain.commitDefence
	local cur: Read? = nil
	local function newRead(w: BotBrain.World, team: string, hitter: BotBrain.BotView): Read
		local f0 = Tune.withOverrides({ ["Bot.TakeoffJumpRead"] = 0 }, BotBrain.attackTakeoff, w, team)
		local r: Read = {
			t = w.now,
			team = team,
			hitter = hitter.id,
			f0 = if f0 then f0.id else nil,
			retime = 0,
			reassign = 0,
			base = 0,
			pulled = 0,
			digs = {},
		}
		table.insert(reads, r)
		return r
	end
	BotDriver.takeoffBlock = function(w, team, hitter, seen, mine, g, assigned)
		local before: { [number]: { task: any, kind: string?, jumpAt: number? } } = {}
		for id, b in mine do
			local t = b.task
			before[id] = { task = t, kind = if t then t.kind else nil, jumpAt = if t then t.jumpAt else nil }
		end
		local r = newRead(w, team, hitter)
		local pa = BotBrain.takeoffRead(w, team, hitter, seen)
		if pa then
			r.tc, r.contact, r.sp = pa.tc, pa.contact, pa.speedPower
			local bp = if #pa.window > 0
				then BotBrain.blockPlanWindow(pa.window, BotBrain.sideSign(team))
				else nil
			if bp then
				r.cross, r.crossAt = bp.cross, bp.crossAt
			end
		end
		local n = origTB(w, team, hitter, seen, mine, g, assigned)
		for id, b in mine do
			local o = before[id]
			local t = b.task
			if o and t ~= o.task then
				if t and t.kind == "block" then
					r.reassign += 1
					if o.kind ~= "block" then
						r.pulled += 1
					end
				elseif t and t.kind == "base" then
					r.base += 1
				end
			elseif o and t and t.kind == "block" and t.jumpAt ~= o.jumpAt then
				r.retime += 1
			end
		end
		cur = r
		return n
	end
	BotBrain.commitDefence = function(w, team, hitter, blocking)
		local tasks, odds = origCD(w, team, hitter, blocking)
		local r = cur
		if r == nil or r.team ~= team or r.t ~= w.now or r.hitter ~= hitter.id then
			r = newRead(w, team, hitter)
		end
		cur = nil
		local rr = r :: Read
		local tc = BotBrain.predictContact(w.traj, hitter, w.now, BotBrain.planEnd(w.plan))
		if tc then
			rr.csp = speedPower(tc - w.now)
			if rr.tc == nil then
				rr.tc = tc
			end
		end
		for id, task in tasks do
			if task.kind ~= "block" and task.kind ~= "base" and task.goal then
				table.insert(rr.digs, { id = id, kind = task.kind, goal = task.goal, goalAt = task.goalAt })
			end
		end
		return tasks, odds
	end

	local lastTraj: any = nil
	local lastTouch: { who: number, team: string }? = nil
	local pending: { Spike } = {}
	local radius = Config.Ball.Diameter / 2
	local ok, rec = pcall(
		MatchRecord.record,
		{
			fps = 60,
			teamSize = 6,
			seed = seed,
			readShift = shift,
			readShiftTimeOnly = timeOnly,
			tune = (function(): { [string]: number }
				local t: { [string]: number } = if extra then table.clone(extra) else {}
				t["Bot.TakeoffJumpRead"] = flag
				return t
			end)(),
		},
		length or "set",
		"read_cause",
		function(sim: any)
			sim.onStep = function(s: any, _ms: number)
				local ball = s.ball
				-- the spike's free path (a Block resolved on it keeps it as spikePath)
				local traj = if ball and ball.kind == "Spike"
					then ball.traj
					elseif ball then ball.spikePath
					else nil
				if traj and traj ~= lastTraj and lastTouch then
					lastTraj = traj
					local who, team = lastTouch.who, lastTouch.team
					lastTouch = nil -- one spike record per accepted Spike touch
					local ct, cp = ReadCause.crossing(traj, traj.t0)
					local sp: Spike = {
						t = traj.t0,
						hitter = who,
						team = team,
						contact = traj.p0,
						speed = traj.v0.Magnitude,
						traj = traj,
						cross = cp,
						crossAt = ct,
					}
					table.insert(spikes, sp)
					if ct then
						table.insert(pending, sp)
					end
				end
				local i = 1
				while i <= #pending do
					local sp = pending[i]
					if s.game >= (sp.crossAt :: number) - 1e-9 then
						local cp = sp.cross :: Vector3
						for _, b in s.bots do
							if b.team ~= sp.team and b.air and b.air.block then
								local c = BotBrain.blockCentre(b.pos, b.side)
								local gap = math.abs(c.Z - cp.Z) - BotBrain.blockHalfSpan()
								if sp.boxGap == nil or gap < (sp.boxGap :: number) then
									sp.boxGap = gap
									sp.boxTop = b.pos.Y
										+ Tune.get("Block.BoxUp")
										+ Tune.get("Block.Height") / 2
										- (cp.Y - radius)
								end
							end
						end
						table.remove(pending, i)
					else
						i += 1
					end
				end
			end
		end,
		function(line: string, _index: number)
			if
				string.find(line, '"ev":"touch"', 1, true)
				and string.find(line, '"kind":"Spike"', 1, true)
				and string.find(line, '"accepted":true', 1, true)
			then
				local e = MatchLog.decode(line)
				lastTouch = { who = e.who, team = e.team }
			end
		end
	)
	BotDriver.takeoffBlock = origTB
	BotBrain.commitDefence = origCD
	if not ok then
		error(rec, 0)
	end
	local r = rec :: MatchRecord.Recording
	if r.err then
		error(`seed {seed}: {r.err}`, 0)
	end
	return reads, spikes, r.lines
end

-- Pair each read with the next spike by the attacking team (after the read, within 2 s) and that attack's outcome.
function ReadCause.pair(reads: { Read }, spikes: { Spike }, events: { any }): ({ Row }, number)
	-- each accepted Spike touch's outcome, keyed by its contact time
	local outcomes: { { t: number, o: MatchRecord.AttackOutcome } } = {}
	local touches: { any } = {}
	for _, e in events do
		if e.ev == "rally" then
			touches = {}
		elseif e.ev == "touch" and e.accepted then
			table.insert(touches, e)
		elseif e.ev == "point" then
			for i, tch in touches do
				if tch.kind == "Spike" then
					table.insert(outcomes, { t = tch.t, o = MatchRecord.attackOutcome(touches, i, e.team) })
				end
			end
			touches = {}
		end
	end
	local rows: { Row } = {}
	local unpaired = 0
	for _, rd in reads do
		local sp: Spike? = nil
		for _, s in spikes do
			if s.team ~= rd.team and s.t >= rd.t - 1e-6 and s.t <= rd.t + 2 then
				sp = s
				break
			end
		end
		local row: Row = { read = rd, spike = sp }
		if sp then
			for _, o in outcomes do
				if math.abs(o.t - sp.t) < 1 / 120 then
					row.outcome = o.o
					break
				end
			end
			for _, d in rd.digs do
				local t, dist = ReadCause.closest(sp.traj, sp.t, d.goal)
				if row.ownerDist == nil or dist < (row.ownerDist :: number) then
					row.ownerDist, row.ownerSlack = dist, d.goalAt - t
				end
			end
		else
			unpaired += 1
		end
		table.insert(rows, row)
	end
	return rows, unpaired
end

-- One arm over `seeds` (one set each).
function ReadCause.arm(
	name: string,
	seeds: { number },
	flag: number,
	shift: number,
	timeOnly: boolean?,
	extra: { [string]: number }?
): Arm
	local rows: { Row } = {}
	local logs: { { any } } = {}
	local unpaired, reads = 0, 0
	for _, seed in seeds do
		local rs, sps, lines = ReadCause.record(seed, flag, shift, nil, timeOnly, extra)
		local events = MatchRecord.decodeAll(lines)
		table.insert(logs, events)
		local rws, un = ReadCause.pair(rs, sps, events)
		reads += #rs
		unpaired += un
		for _, rw in rws do
			table.insert(rows, rw)
		end
	end
	return {
		name = name,
		rows = rows,
		summary = MatchRecord.summarise(logs),
		reads = reads,
		unpaired = unpaired,
	}
end

local function median(xs: { number }): number?
	if #xs == 0 then
		return nil
	end
	local t = table.clone(xs)
	table.sort(t)
	local n = #t
	return if n % 2 == 1 then t[(n + 1) // 2] else (t[n // 2] + t[n // 2 + 1]) / 2
end

local function mean(xs: { number }): number?
	if #xs == 0 then
		return nil
	end
	local s = 0
	for _, x in xs do
		s += x
	end
	return s / #xs
end

local function fmt(x: number?, f: string): string
	return if x == nil then "-" else string.format(f, x)
end

local function pct(a: number, b: number): string
	return if b == 0 then "-" else string.format("%.1f", 100 * a / b)
end

-- The numbers of one arm, by row label (ReadCause.LABELS order).
function ReadCause.stats(a: Arm): { [string]: string }
	local c = a.summary.counts
	local n = #a.rows
	local wrong, f0diff, paired = 0, 0, 0
	local tcErr, crossDz, gaps, tops, spErr, cspErr, slack, dist = {}, {}, {}, {}, {}, {}, {}, {}
	local covered, blockers, retime, reassign, base, pulled = 0, 0, 0, 0, 0, 0
	local nOut, blockT, dug, kill, err = 0, 0, 0, 0, 0
	local bKill, bDug, nbDug, nbKill = 0, 0, 0, 0 -- split by the block touch
	local lateN, lateDug, earlyN, earlyDug = 0, 0, 0, 0 -- split by the owner digger's planned arrival
	local onPath = 0
	for _, r in a.rows do
		local rd = r.read
		retime += rd.retime
		reassign += rd.reassign
		base += rd.base
		pulled += rd.pulled
		if rd.f0 ~= rd.hitter then
			f0diff += 1
		end
		local sp = r.spike
		if sp then
			paired += 1
			if sp.hitter ~= rd.hitter then
				wrong += 1
			else
				if rd.tc then
					table.insert(tcErr, rd.tc - sp.t)
				end
				if rd.cross and sp.cross then
					table.insert(crossDz, math.abs(rd.cross.Z - sp.cross.Z))
				end
				-- A-164 step 1: in ball units on both sides. The read's speed power is a share of the Config
				-- Spike.MaxSpeed; the spike flies at BallSim.ballSpeed of it (x Ball.TimeScale, TouchMath.buildSpikeTo)
				-- x its stamina power, and sp.speed is that launch speed (traj.v0).
				local max = BallSim.ballSpeed(Tune.get("Spike.MaxSpeed"))
				if rd.sp then
					table.insert(spErr, rd.sp * max - sp.speed)
				end
				if rd.csp then
					table.insert(cspErr, rd.csp * max - sp.speed)
				end
			end
			if sp.boxGap ~= nil then
				blockers += 1
				table.insert(gaps, sp.boxGap :: number)
				table.insert(tops, sp.boxTop :: number)
				if (sp.boxGap :: number) <= 0 and (sp.boxTop :: number) >= 0 then
					covered += 1
				end
			end
			if r.ownerDist ~= nil then
				table.insert(dist, r.ownerDist :: number)
				if (r.ownerDist :: number) <= 3 then
					onPath += 1
					table.insert(slack, r.ownerSlack :: number)
				end
			end
			local o = r.outcome
			if o then
				nOut += 1
				blockT += if o.blockTouch then 1 else 0
				dug += if o.dug then 1 else 0
				kill += if o.kill then 1 else 0
				err += if o.error then 1 else 0
				if o.blockTouch then
					bKill += if o.kill then 1 else 0
					bDug += if o.dug then 1 else 0
				else
					nbKill += if o.kill then 1 else 0
					nbDug += if o.dug then 1 else 0
					if r.ownerSlack ~= nil then
						if (r.ownerSlack :: number) > 0 then
							lateN += 1
							lateDug += if o.dug then 1 else 0
						else
							earlyN += 1
							earlyDug += if o.dug then 1 else 0
						end
					end
				end
			end
		end
	end
	local rallies = c.rallies or 0
	local attacks = c.attacks or 0
	return {
		["sets / rallies"] = `{a.summary.counts.matches or 0} / {rallies}`,
		["side-out %"] = pct(c.sideOuts or 0, rallies),
		["kill % (attacks)"] = pct(c.kills or 0, attacks),
		["dig % (attacks)"] = pct(c.digs or 0, attacks),
		["block touch % (attacks)"] = pct(c.blockTouches or 0, attacks),
		["take-off reads"] = tostring(n),
		["paired with a spike"] = tostring(paired),
		["wrong hitter (read != spiker)"] = `{wrong} ({pct(wrong, paired)} %)`,
		["flag-0 pick differs"] = `{f0diff} ({pct(f0diff, n)} %)`,
		["read tc - real, median s"] = fmt(median(tcErr), "%+.3f"),
		["read tc - real, mean s"] = fmt(mean(tcErr), "%+.3f"),
		["|read cross - real cross| Z, median"] = fmt(median(crossDz), "%.2f"),
		["share |dZ| > half span"] = (function(): string
			local k = 0
			for _, d in crossDz do
				if d > BotBrain.blockHalfSpan() then
					k += 1
				end
			end
			return `{pct(k, #crossDz)} %`
		end)(),
		["blocker in the air at the crossing"] = `{blockers} ({pct(blockers, paired)} %)`,
		["box gap at the crossing, median"] = fmt(median(gaps), "%+.2f"),
		["box top - ball, median"] = fmt(median(tops), "%+.2f"),
		["box covers (gap <= 0, top >= ball)"] = `{covered} ({pct(covered, paired)} %)`,
		["read speed - real, median"] = fmt(median(spErr), "%+.1f"),
		["commit speed - real, median"] = fmt(median(cspErr), "%+.1f"),
		["re-times / read"] = fmt(if n > 0 then retime / n else nil, "%.2f"),
		["re-assigns / read"] = fmt(if n > 0 then reassign / n else nil, "%.2f"),
		["back to base / read"] = fmt(if n > 0 then base / n else nil, "%.2f"),
		["diggers pulled into the block"] = `{pulled} ({fmt(if n > 0 then pulled / n else nil, "%.2f")} / read)`,
		["owner digger dist to the path, median"] = fmt(median(dist), "%.2f"),
		["owner on the path (<= 3)"] = `{onPath} ({pct(onPath, paired)} %)`,
		["owner goalAt - ball there, median s"] = fmt(median(slack), "%+.3f"),
		["owner late (> 0) share"] = (function(): string
			local k = 0
			for _, s in slack do
				if s > 0 then
					k += 1
				end
			end
			return `{pct(k, #slack)} %`
		end)(),
		["read outcome: block touch %"] = pct(blockT, nOut),
		["read outcome: dug %"] = pct(dug, nOut),
		["read outcome: kill %"] = pct(kill, nOut),
		["read outcome: error %"] = pct(err, nOut),
		["block touched: kill %"] = `{pct(bKill, blockT)} (n {blockT})`,
		["block touched: dug %"] = pct(bDug, blockT),
		["no block touch: kill %"] = `{pct(nbKill, nOut - blockT)} (n {nOut - blockT})`,
		["no block touch: dug %"] = pct(nbDug, nOut - blockT),
		["no touch, owner late: dug %"] = `{pct(lateDug, lateN)} (n {lateN})`,
		["no touch, owner early: dug %"] = `{pct(earlyDug, earlyN)} (n {earlyN})`,
	}
end

ReadCause.LABELS = {
	"sets / rallies",
	"side-out %",
	"kill % (attacks)",
	"dig % (attacks)",
	"block touch % (attacks)",
	"take-off reads",
	"paired with a spike",
	"wrong hitter (read != spiker)",
	"flag-0 pick differs",
	"read tc - real, median s",
	"read tc - real, mean s",
	"|read cross - real cross| Z, median",
	"share |dZ| > half span",
	"blocker in the air at the crossing",
	"box gap at the crossing, median",
	"box top - ball, median",
	"box covers (gap <= 0, top >= ball)",
	"read speed - real, median",
	"commit speed - real, median",
	"re-times / read",
	"re-assigns / read",
	"back to base / read",
	"diggers pulled into the block",
	"owner digger dist to the path, median",
	"owner on the path (<= 3)",
	"owner goalAt - ball there, median s",
	"owner late (> 0) share",
	"read outcome: block touch %",
	"read outcome: dug %",
	"read outcome: kill %",
	"read outcome: error %",
	"block touched: kill %",
	"block touched: dug %",
	"no block touch: kill %",
	"no block touch: dug %",
	"no touch, owner late: dug %",
	"no touch, owner early: dug %",
}

-- A table with one column per arm.
function ReadCause.report(arms: { Arm }): { string }
	local list = {}
	for _, a in arms do
		table.insert(list, { name = a.name, stats = ReadCause.stats(a) })
	end
	return ReadCause.reportStats(list)
end

-- Arms as JSON (tools/read_cause --out / --table: one process per arm, the table from their files).
function ReadCause.encodeArm(a: Arm): string
	return MatchLog.encode({ name = a.name, stats = ReadCause.stats(a) })
end

function ReadCause.reportStats(arms: { { name: string, stats: { [string]: string } } }): { string }
	local out = {}
	local head = string.format("%-40s", "")
	for _, a in arms do
		head ..= string.format(" | %-16s", a.name)
	end
	table.insert(out, head)
	for _, label in ReadCause.LABELS do
		local line = string.format("%-40s", label)
		for _, a in arms do
			line ..= string.format(" | %-16s", a.stats[label] or "-")
		end
		table.insert(out, line)
	end
	return out
end

return ReadCause
