--!strict
-- A-150 step 2 (Bot.Ape calibration): the planner's predicted value of an attack next to its real outcome, binned by
-- the attack's contact distance from the net (|X|, the net plane is X = 0) and contact height (Y), from MatchLog
-- events of Bot.Ape 1 runs (A-150 step 1: `setplan` carries setValue / apeValue / apeBlockers ...).
--   ape  an attack ApeTable.classify calls "ape" whose plan is the team's last `setplan` between the first touch and
--        the spike with `ape` = the attacker: predicted = that plan's apeValue (and its spike quality / blockers)
--   set  an attack off our own Set whose plan is the team's last `setplan` (with setValue) between the touch before
--        the Set and the Set: predicted = that plan's setValue (the best set's value, the one the ape had to beat)
-- Attacks with no such plan count as `unmatched` (flag 0 logs have none).
-- The outcome is MatchRecord.attackOutcome (kill / dug / block touch), the rule summarise / KillTable / ApeTable use.
local ApeTable = require("./ApeTable")
local MatchRecord = require("./MatchRecord")

local ApeCalib = {}

-- Mutation hook (tests only): match an ape to the team's last plan whatever bot it named.
ApeCalib._anyPlanForTests = false

ApeCalib.DIST = { 0, 3, 6, 9, 12 } -- |contact X| bin lower bounds (studs from the net)
ApeCalib.HEIGHT = { 0, 17, 18.5, 20, 21.5 } -- contact Y bin lower bounds
ApeCalib.VALUE = { -math.huge, 0.2, 0.5, 0.8, 0.95 } -- predicted value bin lower bounds

export type Cell = {
	n: number,
	kills: number,
	digs: number,
	blockTouches: number,
	value: number, -- sum of predicted values
	quality: number, -- sum of planned spike quality (apes)
	blockers: number, -- sum of blockers the plan charged (apes)
	planMiss: number, -- sum of |planned contact - real contact| (apes)
}

export type Table = {
	-- [kind]["d<i>h<j>"] (distance x height), [kind]["v<i>"] (by predicted value), [kind]["all"]
	cells: { [string]: { [string]: Cell } },
	unmatched: { [string]: number },
	looked: number, -- setplans with apeLooked (flag 1 plans that ran the ape search)
	withApe: number, -- ... of which had an ape candidate
	taken: number, -- ... of which took it
}

local function newCell(): Cell
	return { n = 0, kills = 0, digs = 0, blockTouches = 0, value = 0, quality = 0, blockers = 0, planMiss = 0 }
end

function ApeCalib.new(): Table
	return {
		cells = { ape = {}, set = {} },
		unmatched = { ape = 0, set = 0 },
		looked = 0,
		withApe = 0,
		taken = 0,
	}
end

-- The bin (1-based) of `x` among lower bounds `edges`.
function ApeCalib.bin(edges: { number }, x: number): number
	local b = 1
	for i, lo in edges do
		if x >= lo then
			b = i
		end
	end
	return b
end

local function cellOf(t: Table, kind: string, key: string): Cell
	local c = t.cells[kind][key]
	if c == nil then
		c = newCell()
		t.cells[kind][key] = c
	end
	return c
end

local function addTo(c: Cell, out: MatchRecord.AttackOutcome, plan: any, kind: string, contact: { number })
	c.n += 1
	c.kills += if out.kill then 1 else 0
	c.digs += if out.dug then 1 else 0
	c.blockTouches += if out.blockTouch then 1 else 0
	if kind == "ape" then
		c.value += tonumber(plan.apeValue) or 0
		c.quality += tonumber(plan.apeQuality) or 0
		c.blockers += tonumber(plan.apeBlockers) or 0
		local pc = plan.apeContact
		if type(pc) == "table" then
			local dx, dy, dz = pc[1] - contact[1], pc[2] - contact[2], pc[3] - contact[3]
			c.planMiss += math.sqrt(dx * dx + dy * dy + dz * dz)
		end
	else
		c.value += tonumber(plan.setValue) or 0
	end
end

-- The last plan of `team` in `plans` (each { idx, e }) with from < idx < to that `ok` accepts.
local function lastPlan(plans: { any }, team: string, from: number, to: number, ok: (any) -> boolean): any?
	for k = #plans, 1, -1 do
		local p = plans[k]
		if p.idx < to and p.idx > from and p.e.team == team and ok(p.e) then
			return p.e
		end
	end
	return nil
end

local function plannedSet(e: any): boolean
	return e.setValue ~= nil and e.ape == nil
end

-- The plan behind the attack at touches[i] of class `kind` (ApeTable.classify), from `plans` (setplans, each
-- { idx = its event index, e = the event }; every touch carries `_idx`), nil = none:
--   ape  the team's last plan between the first touch and the spike that took this attacker's ape (with its apeValue)
--   set  the team's last plan between the touch before the Set and the Set that `setOk` accepts (default: one with a
--        setValue that took no ape, the Bot.Ape 1 fields; T-158 passes its own test for flag 0 logs)
-- T-158 reuses this rule (tests/AttackCalib), so both tables match an attack to the same plan.
function ApeCalib.planFor(
	touches: { any },
	i: number,
	kind: string,
	plans: { any },
	setOk: ((any) -> boolean)?
): any?
	local tch = touches[i]
	if kind == "ape" then
		local who = tch.who
		return lastPlan(plans, tch.team, touches[i - 1]._idx, tch._idx, function(e)
			return (ApeCalib._anyPlanForTests or e.ape == who) and e.apeValue ~= nil
		end)
	elseif kind == "set" then
		local before = touches[i - 2]
		local from = if before and before.team == tch.team then before._idx else 0
		return lastPlan(plans, tch.team, from, touches[i - 1]._idx, setOk or plannedSet)
	end
	return nil
end

-- One rally: `touches` (accepted, each with `_idx` = its event index), `plans` (setplans with apeLooked), the winner.
local function addRally(t: Table, touches: { any }, plans: { any }, winner: string)
	for i, tch in touches do
		if tch.kind == "Spike" and not tch.serve and type(tch.contact) == "table" then
			local kind = ApeTable.classify(touches, i)
			local plan: any? = ApeCalib.planFor(touches, i, kind, plans)
			if kind == "ape" or kind == "set" then
				if plan == nil then
					t.unmatched[kind] += 1
				else
					local out = MatchRecord.attackOutcome(touches, i, winner)
					local x, y = math.abs(tch.contact[1]), tch.contact[2]
					local d, h = ApeCalib.bin(ApeCalib.DIST, x), ApeCalib.bin(ApeCalib.HEIGHT, y)
					local v = tonumber(if kind == "ape" then plan.apeValue else plan.setValue) or 0
					addTo(cellOf(t, kind, `d{d}h{h}`), out, plan, kind, tch.contact)
					addTo(cellOf(t, kind, `d{d}`), out, plan, kind, tch.contact)
					addTo(cellOf(t, kind, `h{h}`), out, plan, kind, tch.contact)
					addTo(cellOf(t, kind, `v{ApeCalib.bin(ApeCalib.VALUE, v)}`), out, plan, kind, tch.contact)
					addTo(cellOf(t, kind, "all"), out, plan, kind, tch.contact)
				end
			end
		end
	end
end

-- Adds one match's decoded events to `t`.
function ApeCalib.addEvents(t: Table, events: { any })
	local touches: { any }? = nil
	local plans: { any } = {}
	for idx, e in events do
		if e.ev == "rally" then
			touches, plans = {}, {}
		elseif e.ev == "setplan" and e.apeLooked then
			t.looked += 1
			t.withApe += if e.apeValue ~= nil then 1 else 0
			t.taken += if e.ape ~= nil then 1 else 0
			table.insert(plans, { idx = idx, e = e })
		elseif e.ev == "touch" and e.accepted and touches then
			local copy = table.clone(e)
			copy._idx = idx
			table.insert(touches, copy)
		elseif e.ev == "point" and touches then
			addRally(t, touches, plans, e.team)
			touches = nil
		end
	end
end

local function pct(a: number, b: number): string
	return if b > 0 then string.format("%5.1f", 100 * a / b) else "    -"
end

local function range(edges: { number }, b: number, fmt: string): string
	local lo, hi = edges[b], edges[b + 1]
	local los = if lo == -math.huge then "" else string.format(fmt, lo)
	return if hi then `{los}-{string.format(fmt, hi)}` else `>={los}`
end

-- Text lines: per class the distance x height cells, the distance and height margins and the value bins; each line
-- n, kill / dug / block touch % and the mean predicted value (apes: also mean spike quality, blockers charged and
-- the planned-vs-real contact miss).
function ApeCalib.report(t: Table): { string }
	local lines = {
		string.format(
			"ape search ran on %d set plans; an ape candidate on %d; taken on %d",
			t.looked,
			t.withApe,
			t.taken
		),
		string.format("unmatched attacks (no plan): ape %d, set %d", t.unmatched.ape, t.unmatched.set),
	}
	local head = string.format(
		"%-5s %-22s %6s %6s %6s %6s %7s %6s %6s %6s",
		"class",
		"bin",
		"n",
		"kill",
		"dug",
		"block",
		"pred v",
		"q",
		"blk",
		"miss"
	)
	local function line(kind: string, name: string, c: Cell?)
		if c == nil or c.n == 0 then
			return
		end
		local n = c.n
		local ape = kind == "ape"
		table.insert(
			lines,
			string.format(
				"%-5s %-22s %6d %6s %6s %6s %7.3f %6s %6s %6s",
				kind,
				name,
				n,
				pct(c.kills, n),
				pct(c.digs, n),
				pct(c.blockTouches, n),
				c.value / n,
				if ape then string.format("%.3f", c.quality / n) else "-",
				if ape then string.format("%.2f", c.blockers / n) else "-",
				if ape then string.format("%.2f", c.planMiss / n) else "-"
			)
		)
	end
	for _, kind in { "ape", "set" } do
		local cells = t.cells[kind]
		table.insert(lines, "")
		table.insert(lines, `{kind}: by contact distance from the net (d) x contact height (h)`)
		table.insert(lines, head)
		for d = 1, #ApeCalib.DIST do
			for h = 1, #ApeCalib.HEIGHT do
				line(
					kind,
					`d {range(ApeCalib.DIST, d, "%g")} h {range(ApeCalib.HEIGHT, h, "%g")}`,
					cells[`d{d}h{h}`]
				)
			end
		end
		for d = 1, #ApeCalib.DIST do
			line(kind, `d {range(ApeCalib.DIST, d, "%g")} (all h)`, cells[`d{d}`])
		end
		for h = 1, #ApeCalib.HEIGHT do
			line(kind, `h {range(ApeCalib.HEIGHT, h, "%g")} (all d)`, cells[`h{h}`])
		end
		for v = 1, #ApeCalib.VALUE do
			line(kind, `pred v {range(ApeCalib.VALUE, v, "%g")}`, cells[`v{v}`])
		end
		line(kind, "all", cells.all)
	end
	return lines
end

return ApeCalib
