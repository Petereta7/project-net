--!strict
-- T-158 step 1 (attack value vs real outcomes): every set attack and ape next to the plan it came from, binned so a
-- calibrated value (step 2, Bot.AttackCal) can be fitted on the cells.
--   set  an attack off our own Set (ApeTable.classify "set") matched to its setplan with ApeCalib's rule (the team's last
--        setplan between the touch before the Set and the Set; here any plan that took no ape, so flag 0 logs match).
--        Bins: the plan's option (outside / opposite / middle / pipe) x the blockers it charged that option (the
--        chosen entry of `options`: same option / hitter / tempo; 0 / 1 / 2 / 3+) x the pass (good = passError <=
--        Bot.PassQualityRadius; an out-of-system pass, logged as -1, is bad). Value = BotTeam.setValue at that pass.
--        The plan is the pass-time choice: the set goes to that option, but another bot than the plan's hitter may
--        take the attack (a later plan re-assigns it, or a player's call). Those stay in the plan's cell (that is
--        what choosing the option produced; ApeCalib's rule doesn't check the hitter) and count as the cell's
--        `swaps` (and `otherHitter` overall). A plan with no chosen `options` entry (no option was ready, so the setter
--        made the fall-back set; or a "Max" set at Bot.SetByTempo 1) counts as `noEntry` and is not binned.
--   ape  an ape (ApeTable.classify "ape") matched to its own plan (ApeCalib's rule): blockers charged (apeBlockers)
--        x planned spike quality (apeQuality: < 0.5 / 0.5-0.8 / >= 0.8). Value = the plan's apeValue.
-- The outcome is MatchRecord.attackOutcome (kill / dug / block touch / error), the rule summarise / KillTable use.
local ApeCalib = require("./ApeCalib")
local ApeTable = require("./ApeTable")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local MatchRecord = require("./MatchRecord")

local AttackCalib = {}

-- Mutation hook (tests only): match a set attack to the team's FIRST plan of the rally instead of ApeCalib's rule.
AttackCalib._firstPlanForTests = false

AttackCalib.OPTIONS = { "outside", "opposite", "middle", "pipe" }
AttackCalib.MAX_BLOCKERS = 3 -- the top blockers bin is 3+
AttackCalib.QUALITY = { 0, 0.5, 0.8 } -- ape planned spike quality bin lower bounds
AttackCalib.MIN_N = 50 -- cells with fewer attacks don't count (T-158)

export type Cell = {
	n: number,
	kills: number,
	blockTouches: number,
	digs: number,
	errors: number,
	swaps: number, -- set attacks hit by another bot than the plan's hitter
	value: number, -- sum of predicted values
	quality: number, -- apes: sum of planned spike quality (step 2's fit uses the cell mean); sets: 0
}

export type Table = {
	-- set: "<option>/b<n>/<good|bad>"; ape: "b<n>/q<k>"
	cells: { set: { [string]: Cell }, ape: { [string]: Cell } },
	unmatched: { set: number, ape: number }, -- no plan
	otherHitter: number, -- set attacks binned whose attacker isn't the plan's hitter
	noEntry: number,
	attacks: { { value: number, kill: boolean } }, -- every binned set attack in log order (step 2 calibration row)
}

function AttackCalib.new(): Table
	return {
		cells = { set = {}, ape = {} },
		unmatched = { set = 0, ape = 0 },
		otherHitter = 0,
		noEntry = 0,
		attacks = {},
	}
end

-- The blockers bin (0 .. MAX_BLOCKERS) of `n` blockers.
function AttackCalib.blockersBin(n: number): number
	return math.clamp(math.floor(n), 0, AttackCalib.MAX_BLOCKERS)
end

-- Whether a logged passError (-1 = out of system) is a bad pass for the set choice (BotTeam.setValue's rule).
function AttackCalib.badPass(passError: number): boolean
	return passError < 0 or passError > Config.Bot.PassQualityRadius
end

function AttackCalib.setKey(option: string, blockers: number, bad: boolean): string
	return `{option}/b{AttackCalib.blockersBin(blockers)}/{if bad then "bad" else "good"}`
end

function AttackCalib.apeKey(blockers: number, quality: number): string
	return `b{AttackCalib.blockersBin(blockers)}/q{ApeCalib.bin(AttackCalib.QUALITY, quality)}`
end

-- The `options` entry the plan chose (same option, hitter and tempo), nil = none (no option ready, or a "Max" set).
function AttackCalib.chosen(plan: any): any?
	if type(plan.options) ~= "table" then
		return nil
	end
	for _, o in plan.options do
		if o.option == plan.option and o.hitter == plan.hitter and o.tempo == plan.tempo then
			return o
		end
	end
	return nil
end

local function add(
	cells: { [string]: Cell },
	key: string,
	out: MatchRecord.AttackOutcome,
	value: number,
	swap: boolean,
	quality: number?
)
	local c = cells[key]
	if c == nil then
		c = { n = 0, kills = 0, blockTouches = 0, digs = 0, errors = 0, swaps = 0, value = 0, quality = 0 }
		cells[key] = c
	end
	c.n += 1
	c.kills += if out.kill then 1 else 0
	c.blockTouches += if out.blockTouch then 1 else 0
	c.digs += if out.dug then 1 else 0
	c.errors += if out.error then 1 else 0
	c.swaps += if swap then 1 else 0
	c.value += value
	c.quality += quality or 0
end

local function noApe(e: any): boolean
	return e.ape == nil
end

local function setPlan(touches: { any }, i: number, plans: { any }): any?
	if AttackCalib._firstPlanForTests then
		for _, p in plans do
			if p.e.team == touches[i].team and noApe(p.e) then
				return p.e
			end
		end
		return nil
	end
	return ApeCalib.planFor(touches, i, "set", plans, noApe)
end

local function addRally(t: Table, touches: { any }, plans: { any }, winner: string)
	for i, tch in touches do
		if tch.kind == "Spike" and not tch.serve then
			local kind = ApeTable.classify(touches, i)
			if kind == "set" then
				local plan = setPlan(touches, i, plans)
				local entry = if plan then AttackCalib.chosen(plan) else nil
				if plan == nil then
					t.unmatched.set += 1
				elseif entry == nil then
					t.noEntry += 1
				else
					local pe = tonumber(plan.passError) or -1
					local bad = AttackCalib.badPass(pe)
					local value = BotTeam.setValue({
						option = plan.option,
						hitter = plan.hitter,
						ready = true,
						blockers = entry.blockers,
					}, if pe < 0 then math.huge else pe)
					local out = MatchRecord.attackOutcome(touches, i, winner)
					local swap = plan.hitter ~= tch.who
					t.otherHitter += if swap then 1 else 0
					table.insert(t.attacks, { value = value or 0, kill = out.kill })
					add(
						t.cells.set,
						AttackCalib.setKey(plan.option, entry.blockers, bad),
						out,
						value or 0,
						swap
					)
				end
			elseif kind == "ape" then
				local plan = ApeCalib.planFor(touches, i, "ape", plans)
				if plan == nil then
					t.unmatched.ape += 1
				else
					local out = MatchRecord.attackOutcome(touches, i, winner)
					local q = tonumber(plan.apeQuality) or 0
					local key = AttackCalib.apeKey(tonumber(plan.apeBlockers) or 0, q)
					add(t.cells.ape, key, out, tonumber(plan.apeValue) or 0, false, q)
				end
			end
		end
	end
end

-- Adds one match's decoded events to `t`.
function AttackCalib.addEvents(t: Table, events: { any })
	local touches: { any }? = nil
	local plans: { any } = {}
	for idx, e in events do
		if e.ev == "rally" then
			touches, plans = {}, {}
		elseif e.ev == "setplan" then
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

local function line(name: string, c: Cell?): string?
	if c == nil or c.n == 0 then
		return nil
	end
	return string.format(
		"%-22s %6d %6s %6s %6s %6s %6s %7.3f%s",
		name,
		c.n,
		pct(c.kills, c.n),
		pct(c.blockTouches, c.n),
		pct(c.digs, c.n),
		pct(c.errors, c.n),
		pct(c.swaps, c.n),
		c.value / c.n,
		if c.n < AttackCalib.MIN_N then "  (n < 50)" else ""
	)
end

-- Text lines: the match counts, then per set cell (option x blockers x pass) and per ape cell (blockers x quality)
-- n, kill / block touch / dug / error %, swap % (sets: another hitter than planned) and the mean predicted value;
-- cells under MIN_N are marked.
function AttackCalib.report(t: Table): { string }
	local head = string.format(
		"%-22s %6s %6s %6s %6s %6s %6s %7s",
		"cell",
		"n",
		"kill",
		"block",
		"dug",
		"error",
		"swap",
		"value"
	)
	local lines = {
		string.format(
			"set attacks: unmatched (no plan) %d, no option ready (fall-back set) %d; binned ones hit by another bot than the plan's hitter %d",
			t.unmatched.set,
			t.noEntry,
			t.otherHitter
		),
		string.format("apes: unmatched (no plan) %d", t.unmatched.ape),
		"",
		"set: option / blockers charged / pass (good <= Bot.PassQualityRadius)",
		head,
	}
	for _, bad in { false, true } do
		for _, o in AttackCalib.OPTIONS do
			for b = 0, AttackCalib.MAX_BLOCKERS do
				local key = AttackCalib.setKey(o, b, bad)
				local l = line(key, t.cells.set[key])
				if l then
					table.insert(lines, l)
				end
			end
		end
	end
	table.insert(lines, "")
	table.insert(lines, "ape: blockers charged / planned spike quality (q1 < 0.5, q2 0.5-0.8, q3 >= 0.8)")
	table.insert(lines, head)
	for b = 0, AttackCalib.MAX_BLOCKERS do
		for q = 1, #AttackCalib.QUALITY do
			local key = `b{b}/q{q}`
			local l = line(key, t.cells.ape[key])
			if l then
				table.insert(lines, l)
			end
		end
	end
	return lines
end

-- T-158 step 2: the Bot.AttackCal 1 fit -------------------------------------------------------------------------
-- value = predicted kill share: a set = KillBase[option] x BlockKeep[b], an ape = ApeKill x quality x BlockKeep[b]
-- (b = blockers charged, 0 .. 3+; BlockKeep b0 = 1, non-increasing). Least squares weighted by n over the good-pass set
-- cells and the ape cells with n >= MIN_N, by alternating the closed-form bases (BlockKeep fixed) with BlockKeep
-- (bases fixed: each blockers bin's own weighted estimate, then pool-adjacent-violators for "non-increasing", then
-- capped at b0's 1; a bin with no cell copies the bin before). Then, with BlockKeep fixed: KillBaseBad[option] on the
-- bad-pass cells (the middle stays forbidden), and a pipe with no good-pass cell gets its bad-pass base x the good /
-- bad ratio of the pins (outside + opposite) (Q-127 proposal 3).

export type Residual = { key: string, n: number, real: number, fitted: number }
export type Fit = {
	killBase: { [string]: number },
	killBaseBad: { [string]: number }, -- an option missing here had no bad-pass cell with n >= MIN_N
	blockKeep: { number }, -- [b + 1]
	apeKill: number?, -- nil = no ape cell
	pipeFromBad: boolean,
	residuals: { Residual }, -- every counted cell (good, bad, ape), in report order
	iterations: number,
}

AttackCalib.BAD_OPTIONS = { "outside", "opposite", "pipe" } -- the middle is forbidden on a bad pass
AttackCalib.RESIDUAL_FLAG = 0.05 -- a residual above this on ...
AttackCalib.RESIDUAL_FLAG_N = 200 -- ... a cell this big is a missing term (T-158: report, don't add)

type Obs = { key: string, option: string?, b: number, q: number, n: number, k: number }

local function counted(cells: { [string]: Cell }, key: string): Cell?
	local c = cells[key]
	return if c and c.n >= AttackCalib.MIN_N then c else nil
end

-- Weighted pool-adjacent-violators, non-increasing, over xs[i] with weights ws[i] (> 0).
function AttackCalib.pavDown(xs: { number }, ws: { number }): { number }
	local blocks: { { v: number, w: number, len: number } } = {}
	for i, x in xs do
		table.insert(blocks, { v = x, w = ws[i], len = 1 })
		while #blocks >= 2 and blocks[#blocks].v > blocks[#blocks - 1].v do
			local b2 = table.remove(blocks) :: any
			local b1 = blocks[#blocks]
			local w = b1.w + b2.w
			b1.v = (b1.v * b1.w + b2.v * b2.w) / w
			b1.w = w
			b1.len += b2.len
		end
	end
	local out = {}
	for _, b in blocks do
		for _ = 1, b.len do
			table.insert(out, b.v)
		end
	end
	return out
end

-- The fit on `t`'s set cells and `apes`'s ape cells (default `t`).
function AttackCalib.fit(t: Table, apes: Table?): Fit
	local apeCells = (apes or t).cells.ape
	local obs: { Obs } = {}
	for _, o in AttackCalib.OPTIONS do
		for b = 0, AttackCalib.MAX_BLOCKERS do
			local key = AttackCalib.setKey(o, b, false)
			local c = counted(t.cells.set, key)
			if c then
				table.insert(obs, { key = key, option = o, b = b, q = 1, n = c.n, k = c.kills / c.n })
			end
		end
	end
	for b = 0, AttackCalib.MAX_BLOCKERS do
		for qi = 1, #AttackCalib.QUALITY do
			local key = `b{b}/q{qi}`
			local c = counted(apeCells, key)
			if c then
				table.insert(
					obs,
					{ key = key, option = nil, b = b, q = c.quality / c.n, n = c.n, k = c.kills / c.n }
				)
			end
		end
	end
	local bk = {}
	for b = 0, AttackCalib.MAX_BLOCKERS do
		bk[b + 1] = 1
	end
	local base: { [string]: number } = {} -- option -> KillBase, "ape" -> ApeKill
	local iterations = 0
	for iter = 1, 1000 do
		iterations = iter
		local num: { [string]: number }, den: { [string]: number } = {}, {}
		for _, ob in obs do
			local id = ob.option or "ape"
			local m = ob.q * bk[ob.b + 1]
			num[id] = (num[id] or 0) + ob.n * ob.k * m
			den[id] = (den[id] or 0) + ob.n * m * m
		end
		for id, d in den do
			base[id] = if d > 0 then num[id] / d else 0
		end
		local xs, ws, bins = {}, {}, {}
		for b = 1, AttackCalib.MAX_BLOCKERS do
			local nb, db = 0, 0
			for _, ob in obs do
				if ob.b == b then
					local m = base[ob.option or "ape"] * ob.q
					nb += ob.n * ob.k * m
					db += ob.n * m * m
				end
			end
			if db > 0 then
				table.insert(xs, nb / db)
				table.insert(ws, db)
				table.insert(bins, b)
			end
		end
		local fitted = AttackCalib.pavDown(xs, ws)
		local next = { 1 }
		local at = 1
		for b = 1, AttackCalib.MAX_BLOCKERS do
			if bins[at] == b then
				next[b + 1] = math.min(fitted[at], next[b])
				at += 1
			else
				next[b + 1] = next[b]
			end
		end
		local moved = 0
		for i, v in next do
			moved = math.max(moved, math.abs(v - bk[i]))
		end
		bk = next
		if moved < 1e-12 then
			break
		end
	end
	local killBase: { [string]: number } = {}
	for _, o in AttackCalib.OPTIONS do
		killBase[o] = base[o]
	end
	local killBaseBad: { [string]: number } = {}
	for _, o in AttackCalib.BAD_OPTIONS do
		local num, den = 0, 0
		for b = 0, AttackCalib.MAX_BLOCKERS do
			local c = counted(t.cells.set, AttackCalib.setKey(o, b, true))
			if c then
				num += c.kills * bk[b + 1]
				den += c.n * bk[b + 1] * bk[b + 1]
			end
		end
		if den > 0 then
			killBaseBad[o] = num / den
		end
	end
	local pipeFromBad = false
	if killBase.pipe == nil and killBaseBad.pipe then
		local g, bd = 0, 0
		for _, o in { "outside", "opposite" } do
			if killBase[o] and killBaseBad[o] then
				g += killBase[o]
				bd += killBaseBad[o]
			end
		end
		if bd > 0 then
			killBase.pipe = killBaseBad.pipe * g / bd
			pipeFromBad = true
		end
	end
	local residuals: { Residual } = {}
	for _, bad in { false, true } do
		for _, o in AttackCalib.OPTIONS do
			local kb = if bad then killBaseBad[o] else killBase[o]
			for b = 0, AttackCalib.MAX_BLOCKERS do
				local key = AttackCalib.setKey(o, b, bad)
				local c = counted(t.cells.set, key)
				if c and kb then
					table.insert(
						residuals,
						{ key = key, n = c.n, real = c.kills / c.n, fitted = kb * bk[b + 1] }
					)
				end
			end
		end
	end
	for _, ob in obs do
		if ob.option == nil and base.ape then
			table.insert(
				residuals,
				{ key = "ape " .. ob.key, n = ob.n, real = ob.k, fitted = base.ape * ob.q * bk[ob.b + 1] }
			)
		end
	end
	return {
		killBase = killBase,
		killBaseBad = killBaseBad,
		blockKeep = bk,
		apeKill = base.ape,
		pipeFromBad = pipeFromBad,
		residuals = residuals,
		iterations = iterations,
	}
end

-- Whether a residual is flagged (a missing term: report it, don't add it in T-158).
function AttackCalib.flagged(r: Residual): boolean
	return r.n >= AttackCalib.RESIDUAL_FLAG_N and math.abs(r.real - r.fitted) > AttackCalib.RESIDUAL_FLAG
end

-- Text lines for a fit: the numbers to put in Config.Bot, then each counted cell's real / fitted kill and residual.
function AttackCalib.fitReport(f: Fit): { string }
	local function opts(m: { [string]: number }, list: { string }): string
		local parts = {}
		for _, o in list do
			if m[o] then
				table.insert(parts, string.format("%s = %.3f", o, m[o]))
			end
		end
		return "{ " .. table.concat(parts, ", ") .. " }"
	end
	local keep = {}
	for b, v in f.blockKeep do
		table.insert(keep, string.format("b%d = %.3f", b - 1, v))
	end
	local lines = {
		string.format("fit (%d iterations):", f.iterations),
		"  KillBase = " .. opts(f.killBase, AttackCalib.OPTIONS) .. (if f.pipeFromBad
			then "  (pipe: no good-pass cell; bad-pass pipe x pins' good / bad)"
			else ""),
		"  KillBaseBad = " .. opts(f.killBaseBad, AttackCalib.BAD_OPTIONS),
		"  BlockKeep = { " .. table.concat(keep, ", ") .. " }",
		"  ApeKill = " .. (if f.apeKill then string.format("%.3f", f.apeKill) else "- (no ape cell)"),
		"",
		string.format("%-22s %6s %7s %7s %7s", "cell", "n", "real", "fitted", "resid"),
	}
	local flagged = 0
	for _, r in f.residuals do
		local flag = AttackCalib.flagged(r)
		flagged += if flag then 1 else 0
		table.insert(
			lines,
			string.format(
				"%-22s %6d %7.1f %7.1f %+7.1f%s",
				r.key,
				r.n,
				100 * r.real,
				100 * r.fitted,
				100 * (r.real - r.fitted),
				if flag then "  FLAG (> 5 pt on n >= 200)" else ""
			)
		)
	end
	table.insert(lines, string.format("flagged residuals: %d", flagged))
	return lines
end

-- T-158 step 2 calibration row: the binned set attacks sorted by value (ties in log order) cut into thirds; a cut moves
-- up past attacks of the same value, so no value straddles two bins (a bin can then be empty). Bin: n, kills, value range.
export type ValueBin = { n: number, kills: number, lo: number, hi: number }

-- Mutation hook (tests only): bin by the negated value.
AttackCalib._negateForTests = false

function AttackCalib.tertiles(attacks: { { value: number, kill: boolean } }): { ValueBin }
	local sorted = {}
	for i, a in attacks do
		table.insert(
			sorted,
			{ v = if AttackCalib._negateForTests then -a.value else a.value, i = i, kill = a.kill }
		)
	end
	table.sort(sorted, function(a, b)
		if a.v ~= b.v then
			return a.v < b.v
		end
		return a.i < b.i
	end)
	local bins: { ValueBin } = {}
	local at = 1
	for k = 1, 3 do
		local bin = { n = 0, kills = 0, lo = math.huge, hi = -math.huge }
		local cut = math.floor(#sorted * k / 3)
		while at <= #sorted and (at <= cut or k == 3 or (at > 1 and sorted[at].v == sorted[at - 1].v)) do
			local s = sorted[at]
			bin.n += 1
			bin.kills += if s.kill then 1 else 0
			bin.lo = math.min(bin.lo, s.v)
			bin.hi = math.max(bin.hi, s.v)
			at += 1
		end
		bins[k] = bin
	end
	return bins
end

-- nil when the kill % never falls by more than `tol` (a fraction) from one non-empty bin to the next, else why.
function AttackCalib.killFalls(bins: { ValueBin }, tol: number): string?
	local prev: ValueBin? = nil
	for k, b in bins do
		if b.n > 0 then
			if prev and b.kills / b.n < prev.kills / prev.n - tol then
				return string.format(
					"bin %d kills %.1f %% < the bin before's %.1f %% - %.0f pt",
					k,
					100 * b.kills / b.n,
					100 * prev.kills / prev.n,
					100 * tol
				)
			end
			prev = b
		end
	end
	return nil
end

return AttackCalib
