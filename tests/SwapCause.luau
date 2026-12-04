--!strict
-- R-192 (test / tool helper, not shipped): the attack-assignment swap cause table. One headless set per seed, recorded
-- in process with read-only hooks, so every number comes from the same match the log has:
--   * the set plan (the "setplan" log line at the pass: option, planned hitter);
--   * the touch-3 plan on our own Set (BotBrain.assign with kind Set, our possession, 2 touches): every candidate's
--     attack plan (BotBrain.planAttackChoice: contact time tc, take-off, running), the bot the plan gave the attack to
--     (its attack task), and the planned hitter's state at that moment (candidate or not: airborne / busy, its task kind,
--     its distance to the set's contact point);
--   * who really spiked the set (the next accepted Spike touch by our team) and the attack's outcome.
-- The hooks only read, so the match is the plain recording's (tests/PlannedHitter.spec pins that).
local BotBrain = require("../src/shared/BotBrain")
local MatchLog = require("../src/shared/MatchLog")
local MatchRecord = require("./MatchRecord")
local Trajectory = require("../src/shared/Trajectory")

local SwapCause = {}

export type Cand = {
	id: number,
	role: string,
	tc: number?, -- nil = no attack plan on this set
	running: boolean?,
	dist: number, -- flat distance from the bot to the set's contact point (the planned hitter's, else its own)
}

export type Row = {
	team: string,
	t: number, -- the touch-3 plan's time
	option: string?, -- the set plan's option (nil = no plan / no option entry)
	planned: number?, -- the set plan's hitter
	predicted: number?, -- A-178: the set plan's predicted touch-3 attacker (nil at Bot.SetPredictsHitter 0)
	chosen: number?, -- the touch-3 plan's attacker (the candidate it gave the attack task)
	spiker: number?, -- who spiked our set next (nil = no spike)
	plannedTc: number?, -- the planned hitter's tc at the touch-3 plan (nil = not a candidate or no plan)
	chosenTc: number?,
	plannedState: string, -- "cand" | "air" | "busy" | "none" (not on the team / no plan)
	plannedTask: string?, -- its task kind at the touch-3 plan
	plannedDist: number?, -- its flat distance to the chosen contact (or the ball at its own tc)
	chosenDist: number?,
	plannedRole: string?,
	chosenRole: string?,
	cands: { Cand },
	outcome: MatchRecord.AttackOutcome?,
	replans: number, -- later touch-3 plans on the same set that gave the attack to another bot than `chosen`
}

-- One set (or `length` rallies) on `seed` with Tune overrides `tune`. Returns the rows and the log lines.
function SwapCause.record(
	seed: number,
	tune: { [string]: number }?,
	length: (number | string)?
): ({ Row }, { string })
	local rows: { Row } = {}
	local origAssign = BotBrain.assign
	local origPAC = BotBrain.planAttackChoice
	local lastPlan: { [string]: any } = {}
	local cur: Row? = nil -- the touch-3 plan being recorded (inside assign)
	local open: { [string]: Row } = {} -- the team's last touch-3 row waiting for its spike
	local sim: any = nil
	BotBrain.planAttackChoice = function(b, traj, now, untilT, facing, phase)
		local a = origPAC(b, traj, now, untilT, facing, phase)
		local r = cur
		if r then
			local c: Cand = { id = b.id, role = b.role, dist = 0 }
			if a then
				c.tc, c.running = a.tc, a.running
				local p = Trajectory.positionAt(traj, a.tc)
				c.dist = Vector3.new(p.X - b.pos.X, 0, p.Z - b.pos.Z).Magnitude
			end
			table.insert(r.cands, c)
		end
		return a
	end
	BotBrain.assign = function(w, team, ready)
		local touch3 = w.kind == "Set" and w.rally.possession == team and w.rally.touches == 2
		if not touch3 then
			return origAssign(w, team, ready)
		end
		local plan = lastPlan[team]
		local r: Row = {
			team = team,
			t = w.now,
			option = if plan then plan.option else nil,
			planned = if plan then plan.hitter else nil,
			predicted = if plan then plan.predicted else nil,
			plannedState = "none",
			cands = {},
			replans = 0,
		}
		cur = r
		local tasks = origAssign(w, team, ready)
		cur = nil
		-- the attacker: the candidate the plan gave an attack task (the earliest tc when none did, e.g. a kept call)
		local best: Cand? = nil
		for _, c in r.cands do
			local t = tasks[c.id]
			if c.tc and t and t.kind == "attack" then
				best = c
			end
		end
		if best == nil then
			for _, c in r.cands do
				if c.tc and (best == nil or (c.tc :: number) < ((best :: Cand).tc :: number)) then
					best = c
				end
			end
		end
		if best then
			r.chosen, r.chosenTc, r.chosenDist, r.chosenRole = best.id, best.tc, best.dist, best.role
		end
		for _, b in w.bots do
			if b.id == r.planned then
				r.plannedRole = b.role
				r.plannedState = if b.airborne then "air" elseif b.busy then "busy" else "cand"
				local sb = sim and sim.bots
				if sb then
					for _, x in sb do
						if x.id == b.id and x.task then
							r.plannedTask = x.task.kind
						end
					end
				end
				-- its distance to the chosen contact (the set at the chosen tc), else to the ball at the set's end
				local at = r.chosenTc or BotBrain.planEnd(w.plan)
				local p = Trajectory.positionAt(w.traj, at)
				r.plannedDist = Vector3.new(p.X - b.pos.X, 0, p.Z - b.pos.Z).Magnitude
			end
		end
		for _, c in r.cands do
			if c.id == r.planned then
				r.plannedTc = c.tc
			end
		end
		local prev = open[team]
		if
			prev
			and prev.spiker == nil
			and prev.t < w.now
			and prev.planned == r.planned
			and prev.option == r.option
		then
			-- a re-plan of the same set: count it on the first row
			if r.chosen ~= prev.chosen then
				prev.replans += 1
			end
		else
			table.insert(rows, r)
			open[team] = r
		end
		return tasks
	end
	local ok, rec = pcall(
		MatchRecord.record,
		{ fps = 60, teamSize = 6, seed = seed, tune = tune },
		length or "set",
		"swap_cause",
		function(s: any)
			sim = s
		end,
		function(line: string, _index: number)
			if string.find(line, '"ev":"setplan"', 1, true) then
				local e = MatchLog.decode(line)
				lastPlan[e.team] = e
			elseif string.find(line, '"ev":"rally"', 1, true) then
				lastPlan, open = {}, {}
			elseif
				string.find(line, '"ev":"touch"', 1, true)
				and string.find(line, '"accepted":true', 1, true)
			then
				local e = MatchLog.decode(line)
				local r = open[e.team]
				if r and r.spiker == nil then
					if e.kind == "Spike" then
						r.spiker = e.who
					end
					open[e.team] = if e.kind == "Spike" then nil else r
				end
			end
		end
	)
	BotBrain.assign = origAssign
	BotBrain.planAttackChoice = origPAC
	if not ok then
		error(rec, 0)
	end
	local r = rec :: MatchRecord.Recording
	if r.err then
		error(`seed {seed}: {r.err}`, 0)
	end
	return rows, r.lines
end

-- The cause of one row's swap (planned hitter ~= the bot that spiked):
--   "same"       no swap;
--   "noplan"     no set plan / no planned hitter;
--   "air" / "busy"  the planned hitter was airborne / busy at the touch-3 plan (not a candidate);
--   "noreach"    a candidate with no attack plan on the set;
--   "later"      it had a plan, but another candidate's contact was earlier (the touch-3 plan's earliest-tc rule);
--   "after"      the touch-3 plan gave it the attack, but someone else spiked (a later change);
--   "nospike"    nobody spiked the set.
function SwapCause.cause(r: Row): string
	if r.spiker == nil then
		return "nospike"
	elseif r.planned == nil then
		return "noplan"
	elseif r.spiker == r.planned then
		return "same"
	elseif r.plannedState == "air" or r.plannedState == "busy" or r.plannedState == "none" then
		return r.plannedState
	elseif r.plannedTc == nil then
		return "noreach"
	elseif r.chosen ~= r.planned then
		return "later"
	end
	return "after"
end

SwapCause.CAUSES = { "same", "later", "noreach", "air", "busy", "none", "after", "noplan", "nospike" }

local function pct(a: number, b: number): string
	return if b > 0 then string.format("%5.1f", 100 * a / b) else "    -"
end

local function median(xs: { number }): number?
	if #xs == 0 then
		return nil
	end
	local s = table.clone(xs)
	table.sort(s)
	return s[math.floor((#s + 1) / 2)]
end

local function fmt(x: number?): string
	return if x then string.format("%6.2f", x) else "     -"
end

-- Text lines: per option, n set attacks, swap %, and the cause split; then, for the "later" swaps, the median tc gap
-- (planned - chosen), the two bots' distances to the contact, and the roles that took the set.
function SwapCause.report(rows: { Row }): { string }
	local lines = {}
	local options = { "outside", "opposite", "middle", "pipe", "(none)" }
	local head = string.format("%-9s %6s %6s", "option", "n", "swap%")
	for _, c in SwapCause.CAUSES do
		head ..= string.format(" %7s", c)
	end
	table.insert(lines, "touch-3 plans on our own set (cause % of n)")
	table.insert(lines, head)
	local total: { [string]: number } = {}
	local tn, tswap = 0, 0
	for _, o in options do
		local n, swap = 0, 0
		local by: { [string]: number } = {}
		for _, r in rows do
			if (r.option or "(none)") == o then
				local c = SwapCause.cause(r)
				n += 1
				by[c] = (by[c] or 0) + 1
				total[c] = (total[c] or 0) + 1
				if c ~= "same" and c ~= "nospike" and c ~= "noplan" then
					swap += 1
				end
			end
		end
		tn += n
		tswap += swap
		if n > 0 then
			local l = string.format("%-9s %6d %6s", o, n, pct(swap, n))
			for _, c in SwapCause.CAUSES do
				l ..= string.format(" %7s", pct(by[c] or 0, n))
			end
			table.insert(lines, l)
		end
	end
	local l = string.format("%-9s %6d %6s", "all", tn, pct(tswap, tn))
	for _, c in SwapCause.CAUSES do
		l ..= string.format(" %7s", pct(total[c] or 0, tn))
	end
	table.insert(lines, l)
	table.insert(lines, "")
	table.insert(lines, "'later' swaps (the planned hitter could attack, another bot met the set first):")
	table.insert(
		lines,
		string.format(
			"%-9s %6s %8s %8s %8s %8s  %s",
			"option",
			"n",
			"dtc",
			"dPlan",
			"dChosen",
			"replan",
			"taker roles"
		)
	)
	for _, o in options do
		local dtc, dp, dc = {}, {}, {}
		local roles: { [string]: number } = {}
		local n, replans = 0, 0
		for _, r in rows do
			if (r.option or "(none)") == o and SwapCause.cause(r) == "later" then
				n += 1
				table.insert(dtc, (r.plannedTc :: number) - (r.chosenTc :: number))
				table.insert(dp, r.plannedDist or 0)
				table.insert(dc, r.chosenDist or 0)
				local role = r.chosenRole or "?"
				roles[role] = (roles[role] or 0) + 1
				replans += r.replans
			end
		end
		if n > 0 then
			local rs = {}
			for k, v in roles do
				table.insert(rs, `{k} {v}`)
			end
			table.sort(rs)
			table.insert(
				lines,
				string.format(
					"%-9s %6d %8s %8s %8s %8d  %s",
					o,
					n,
					fmt(median(dtc)),
					fmt(median(dp)),
					fmt(median(dc)),
					replans,
					table.concat(rs, ", ")
				)
			)
		end
	end
	table.insert(
		lines,
		"  dtc = planned tc - chosen tc (s, median); dPlan / dChosen = flat distance to the contact (studs, median)"
	)
	return lines
end

return SwapCause
