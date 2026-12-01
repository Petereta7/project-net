--!strict
-- A-126 item 1: dig by attack quality, for the Bot.SetByTempo flip. Every accepted Spike (not a serve) of a match goes
-- into one of 8 buckets: its contact hit y (< 16.5, 16.5-18, 18-19, >= 19) x whether the hitter's attack plan was a
-- full-charge jump (the planned jumpCharge = 1 of its last "attack" decision made inside the possession: at or after
-- the attacking team's first touch of it, or the touch before the spike when that was the other team's; KillTable's
-- window, widened from "after a Set" to every spike). An attack with no such decision counts as "not full" (`noPlan`
-- tells how many). Outcomes are MatchRecord.attackOutcome's, so the bucket totals add up to the sweep's dig / kill.
-- Two arms (same seeds) are compared per bucket: flag 1 - flag 0 dig with a 95 % bootstrap CI that resamples whole
-- matches (seeds, paired), 2000 draws, a fixed-seed LCG so the CI reproduces on any runtime.
-- A-130 (Q-085, binding): a third axis, the spike's speed band (|v0| >= SPEED_CUT 135 = at the cap, else below) -> 16
-- buckets, and the judged population is the attacks with **no block touch**: `cells` hold only those. A block-touched
-- attack goes to `blocked` (same 16 buckets, information: block share, dig after a block touch), so cells + blocked
-- still add up to the sweep's totals.
local MatchRecord = require("./MatchRecord")

local DigSplit = {}

DigSplit.Y_CUTS = { 16.5, 18, 19 }
DigSplit.SPEED_CUT = 135 -- A-130: at the cap = |v0| >= 135 (lower edge inclusive)
DigSplit.BUCKETS = 16
DigSplit.DRAWS = 2000
DigSplit.MIN_N = 200 -- A-126 item 2: a bucket is judged only with n >= 200 in both arms

export type Cell = {
	n: number,
	digs: number,
	kills: number,
	blocks: number, -- block touches (the next touch was the other team's Block)
	speed: number, -- sum of |v0|
	noPlan: number, -- attacks with no attack decision in the window (counted as not full)
}

-- One attack, for regrouping (DigSplit.regroup): its bucket, the set before it ("<option> x <tempo>" as KillTable labels
-- it: "legacy" tempo, "none" option, "unlabelled set", or "no set"), its |v0| and outcome.
export type Attack = {
	bucket: number,
	option: string,
	speed: number,
	dug: boolean,
	kill: boolean,
	block: boolean,
	planned: boolean,
	slid: boolean, -- the set's plan slid its pin point toward the setter (setplan slide > 0; T-096 part 3 step 3)
}

-- cells[1..16] = the judged (no block touch) attacks (or 1..#keys after regroup); blocked[1..16] = the block-touched ones
export type Match = { seed: number, cells: { Cell }, attacks: { Attack }, blocked: { Cell }? }

local function newCell(): Cell
	return { n = 0, digs = 0, kills = 0, blocks = 0, speed = 0, noPlan = 0 }
end

-- 1..4 by hit y, +4 when full, +8 at the cap (speed >= SPEED_CUT): 1 = "< 16.5 / not full / below" ...
-- 16 = ">= 19 / full / at the cap". A nil speed is "below".
function DigSplit.bucket(hitY: number, full: boolean, speed: number?): number
	local k = 1
	for _, cut in DigSplit.Y_CUTS do
		if hitY >= cut then
			k += 1
		end
	end
	return k + (if full then 4 else 0) + (if speed and speed >= DigSplit.SPEED_CUT then 8 else 0)
end

local Y_NAMES = { "y < 16.5", "16.5-18", "18-19", "y >= 19" }
function DigSplit.name(b: number): string
	local y = Y_NAMES[(b - 1) % 4 + 1]
	local j = (b - 1) % 8 + 1
	return y
		.. (if j > 4 then " full" else " not full")
		.. (if b > 8 then ` >= {DigSplit.SPEED_CUT}` else ` < {DigSplit.SPEED_CUT}`)
end

-- One match's decoded events -> its 16 judged cells + 16 block-touched cells.
function DigSplit.addEvents(events: { any }): Match
	local cells: { Cell } = {}
	local blocked: { Cell } = {}
	for b = 1, DigSplit.BUCKETS do
		cells[b] = newCell()
		blocked[b] = newCell()
	end
	local seed = 0
	local attacks: { Attack } = {}
	local lastPlan: { [string]: any } = {} -- the last setplan, by team
	local labels: { [string]: string } = {} -- "frame:setter" of a bot Set -> "<option> x <tempo>"
	local slidSet: { [string]: boolean } = {} -- "frame:setter" -> its plan slid the pin point
	local attackPlan: { [number]: { t: number, charge: number } } = {} -- the last attack decision, by bot
	local touches: { any }? = nil
	for _, e in events do
		local ev = e.ev
		if ev == "header" then
			seed = tonumber(e.seed) or 0
		elseif ev == "rally" then
			touches = {}
		elseif ev == "decision" and e.action == "attack" and e.bot then
			local p = e.params or {}
			attackPlan[e.bot] = { t = tonumber(e.t) or 0, charge = tonumber(p.jumpCharge) or 0 }
		elseif ev == "setplan" then
			lastPlan[e.team] = e
		elseif ev == "setcontact" then
			local plan = lastPlan[e.team]
			local option = if plan and plan.setter == e.setter and plan.option then plan.option else "none"
			labels[`{e.frame}:{e.setter}`] = `{option} x {e.tempo or "legacy"}`
			slidSet[`{e.frame}:{e.setter}`] = plan ~= nil
				and plan.setter == e.setter
				and (tonumber(plan.slide) or 0) > 0
		elseif ev == "touch" and e.accepted and touches then
			table.insert(touches, e)
		elseif ev == "point" and touches then
			for i, tch in touches do
				if tch.kind == "Spike" and not tch.serve then
					-- the window: the attacking team's first touch of this possession, else the touch before the spike
					local j = i
					while j > 1 and touches[j - 1].team == tch.team do
						j -= 1
					end
					local from = if j < i then touches[j] else touches[i - 1]
					local fromT = if from then tonumber(from.t) else nil
					local spikeT = tonumber(tch.t)
					local a = attackPlan[tch.who]
					local planned = a ~= nil
						and fromT ~= nil
						and spikeT ~= nil
						and a.t >= fromT
						and a.t <= spikeT
					local full = planned and (a :: any).charge >= 1 - 1e-9
					local y = if type(tch.contact) == "table" then tonumber(tch.contact[2]) or 0 else 0
					local out = MatchRecord.attackOutcome(touches, i, e.team)
					local speed = 0
					local v = tch.v0
					if type(v) == "table" then
						local vx, vy, vz = tonumber(v[1]) or 0, tonumber(v[2]) or 0, tonumber(v[3]) or 0
						speed = math.sqrt(vx * vx + vy * vy + vz * vz)
					end
					local b = DigSplit.bucket(y, full, speed)
					-- A-130 item 3: a block-touched attack is not judged
					local c = if out.blockTouch then blocked[b] else cells[b]
					local prev = touches[i - 1]
					local option = "no set"
					local slid = false
					if prev and prev.kind == "Set" and prev.team == tch.team then
						option = labels[`{prev.frame}:{prev.who}`] or "unlabelled set"
						slid = slidSet[`{prev.frame}:{prev.who}`] == true
					end
					c.n += 1
					c.digs += if out.dug then 1 else 0
					c.kills += if out.kill then 1 else 0
					c.blocks += if out.blockTouch then 1 else 0
					c.speed += speed
					c.noPlan += if planned then 0 else 1
					table.insert(attacks, {
						bucket = b,
						option = option,
						speed = speed,
						dug = out.dug,
						kill = out.kill,
						block = out.blockTouch,
						planned = planned,
						slid = slid,
					})
				end
			end
			touches = nil
		end
	end
	return { seed = seed, cells = cells, attacks = attacks, blocked = blocked }
end

-- The arm's matches with cells[k] = the attacks whose keyOf is keys[k] (nil = left out); for a breakdown of one bucket
-- (by option, by speed band) under the same paired bootstrap.
function DigSplit.regroup(arm: { Match }, keyOf: (Attack) -> string?, keys: { string }): { Match }
	local index: { [string]: number } = {}
	for k, key in keys do
		index[key] = k
	end
	local out: { Match } = {}
	for _, m in arm do
		local cells: { Cell } = {}
		for k = 1, #keys do
			cells[k] = newCell()
		end
		for _, a in m.attacks do
			local key = keyOf(a)
			local k = if key then index[key] else nil
			if k then
				local c = cells[k]
				c.n += 1
				c.digs += if a.dug then 1 else 0
				c.kills += if a.kill then 1 else 0
				c.blocks += if a.block then 1 else 0
				c.speed += a.speed
				c.noPlan += if a.planned then 0 else 1
			end
		end
		table.insert(out, { seed = m.seed, cells = cells, attacks = {} })
	end
	return out
end

-- Sums cell b over the matches (or over the indices in `pick`); `blocked` sums the block-touched cells instead.
local function sum(matches: { Match }, b: number, pick: { number }?, blocked: boolean?): Cell
	local s = newCell()
	local function addOne(m: Match)
		local c = if blocked then (m.blocked :: { Cell })[b] else m.cells[b]
		s.n += c.n
		s.digs += c.digs
		s.kills += c.kills
		s.blocks += c.blocks
		s.speed += c.speed
		s.noPlan += c.noPlan
	end
	if pick then
		for _, k in pick do
			addOne(matches[k])
		end
	else
		for _, m in matches do
			addOne(m)
		end
	end
	return s
end
DigSplit.sum = sum

export type Row = {
	bucket: number,
	off: Cell,
	on: Cell,
	diff: number, -- on dig - off dig, points (nan when either arm has n 0)
	lo: number,
	hi: number,
	judged: boolean, -- n >= MIN_N in both arms
	fails: boolean, -- judged and the CI lies wholly below -margin
}

export type Result = { rows: { Row }, seeds: number, unpaired: number, pass: boolean }

-- Pairs the arms by seed (seeds in only one arm are dropped and counted) and builds the 8 rows; `margin` in points.
function DigSplit.compare(offArm: { Match }, onArm: { Match }, margin: number, draws: number?): Result
	local bySeed: { [number]: Match } = {}
	for _, m in onArm do
		bySeed[m.seed] = m
	end
	local off, on = {}, {}
	local unpaired = 0
	local seen: { [number]: boolean } = {}
	for _, m in offArm do
		local o = bySeed[m.seed]
		if o then
			table.insert(off, m)
			table.insert(on, o)
			seen[m.seed] = true
		else
			unpaired += 1
		end
	end
	for _, m in onArm do
		if not seen[m.seed] then
			unpaired += 1
		end
	end
	local n = #off
	local D = draws or DigSplit.DRAWS
	-- one LCG stream (Numerical Recipes constants) shared by every bucket, so a bucket's draws reuse the same seed picks
	local picks: { { number } } = {}
	local state = 126
	for d = 1, D do
		local p = table.create(n)
		for k = 1, n do
			state = (state * 1664525 + 1013904223) % 4294967296
			p[k] = math.floor(state / 4294967296 * n) + 1 -- the high bits (an LCG's low bits cycle)
		end
		picks[d] = p
	end
	local rows: { Row } = {}
	local pass = true
	local K = if #offArm > 0 then #offArm[1].cells elseif #onArm > 0 then #onArm[1].cells else DigSplit.BUCKETS
	for b = 1, K do
		local so, sn = sum(off, b), sum(on, b)
		local diff = if so.n > 0 and sn.n > 0 then 100 * (sn.digs / sn.n - so.digs / so.n) else 0 / 0
		local ds: { number } = {}
		if n > 0 then
			for d = 1, D do
				local a, c = sum(off, b, picks[d]), sum(on, b, picks[d])
				if a.n > 0 and c.n > 0 then
					table.insert(ds, 100 * (c.digs / c.n - a.digs / a.n))
				end
			end
		end
		table.sort(ds)
		local lo = if #ds > 0 then ds[math.max(1, math.floor(0.025 * #ds + 0.5))] else 0 / 0
		local hi = if #ds > 0 then ds[math.min(#ds, math.floor(0.975 * #ds + 0.5))] else 0 / 0
		local judged = so.n >= DigSplit.MIN_N and sn.n >= DigSplit.MIN_N
		local fails = judged and hi < -margin
		if fails then
			pass = false
		end
		table.insert(
			rows,
			{ bucket = b, off = so, on = sn, diff = diff, lo = lo, hi = hi, judged = judged, fails = fails }
		)
	end
	return { rows = rows, seeds = n, unpaired = unpaired, pass = pass }
end

local function pct(a: number, b: number): string
	return if b > 0 then string.format("%5.1f", 100 * a / b) else "    -"
end

-- `names` labels the rows of a regrouped compare (default: the 16 bucket names).
function DigSplit.report(r: Result, margin: number, names: { string }?): { string }
	local lines = {
		string.format(
			"%-32s | %6s %6s %5s %5s %5s | %6s %6s %5s %5s %5s | %-24s | %s",
			"bucket (hit y, jump, speed)",
			"n 0",
			"speed",
			"dig",
			"kill",
			"block",
			"n 1",
			"speed",
			"dig",
			"kill",
			"block",
			"dig 1 - 0 [95 % CI]",
			"rule"
		),
	}
	local to, tn = newCell(), newCell()
	for _, row in r.rows do
		for _, pair in { { to, row.off }, { tn, row.on } } do
			local acc, c = pair[1], pair[2]
			acc.n += c.n
			acc.digs += c.digs
			acc.kills += c.kills
			acc.blocks += c.blocks
			acc.speed += c.speed
			acc.noPlan += c.noPlan
		end
		local verdict = if not row.judged
			then `n < {DigSplit.MIN_N}: not judged`
			elseif row.fails then `FAIL (CI below -{margin})`
			else "pass"
		table.insert(
			lines,
			string.format(
				"%-32s | %6d %6.1f %5s %5s %5s | %6d %6.1f %5s %5s %5s | %-24s | %s",
				if names then names[row.bucket] else DigSplit.name(row.bucket),
				row.off.n,
				row.off.speed / math.max(row.off.n, 1),
				pct(row.off.digs, row.off.n),
				pct(row.off.kills, row.off.n),
				pct(row.off.blocks, row.off.n),
				row.on.n,
				row.on.speed / math.max(row.on.n, 1),
				pct(row.on.digs, row.on.n),
				pct(row.on.kills, row.on.n),
				pct(row.on.blocks, row.on.n),
				if row.diff == row.diff
					then string.format("%+5.1f [%+5.1f, %+5.1f]", row.diff, row.lo, row.hi)
					else "-",
				verdict
			)
		)
	end
	table.insert(
		lines,
		string.format(
			"%-32s | %6d %6.1f %5s %5s %5s | %6d %6.1f %5s %5s %5s |",
			"total",
			to.n,
			to.speed / math.max(to.n, 1),
			pct(to.digs, to.n),
			pct(to.kills, to.n),
			pct(to.blocks, to.n),
			tn.n,
			tn.speed / math.max(tn.n, 1),
			pct(tn.digs, tn.n),
			pct(tn.kills, tn.n),
			pct(tn.blocks, tn.n)
		)
	)
	table.insert(
		lines,
		`{r.seeds} paired seeds ({r.unpaired} unpaired dropped); no attack plan in the window (counted not full): flag 0 {to.noPlan}, flag 1 {tn.noPlan}`
	)
	table.insert(
		lines,
		`A-130 rule (unblocked attacks; every bucket with n >= {DigSplit.MIN_N} in both arms: the dig CI not wholly below -{margin} pts): {if r.pass
			then "PASS"
			else "FAIL"}`
	)
	return lines
end

-- A-130 item 3 (information, not judged): per bucket, each arm's block-touched attacks (n), block share (block-touched /
-- every attack in the bucket) and dig after a block touch; the last line is the overall block-touch share per arm.
function DigSplit.blockReport(offArm: { Match }, onArm: { Match }): { string }
	local lines = {
		string.format(
			"%-32s | %6s %6s %9s | %6s %6s %9s",
			"block-touched (not judged)",
			"n 0",
			"share",
			"dig after",
			"n 1",
			"share",
			"dig after"
		),
	}
	local totals = { { blocked = 0, all = 0 }, { blocked = 0, all = 0 } }
	for b = 1, DigSplit.BUCKETS do
		local cols: { any } = {}
		for k, arm in { offArm, onArm } do
			local bl, cl = sum(arm, b, nil, true), sum(arm, b)
			totals[k].blocked += bl.n
			totals[k].all += bl.n + cl.n
			table.insert(cols, bl.n)
			table.insert(cols, pct(bl.n, bl.n + cl.n))
			table.insert(cols, pct(bl.digs, bl.n))
		end
		table.insert(
			lines,
			string.format(
				"%-32s | %6d %6s %9s | %6d %6s %9s",
				DigSplit.name(b),
				cols[1],
				cols[2],
				cols[3],
				cols[4],
				cols[5],
				cols[6]
			)
		)
	end
	local t0, t1 = totals[1], totals[2]
	table.insert(
		lines,
		`overall block-touch share: flag 0 {pct(t0.blocked, t0.all)} % ({t0.blocked} / {t0.all}), flag 1 {pct(
			t1.blocked,
			t1.all
		)} % ({t1.blocked} / {t1.all})`
	)
	return lines
end

return DigSplit
