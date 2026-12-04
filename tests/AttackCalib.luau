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
}

export type Table = {
	-- set: "<option>/b<n>/<good|bad>"; ape: "b<n>/q<k>"
	cells: { set: { [string]: Cell }, ape: { [string]: Cell } },
	unmatched: { set: number, ape: number }, -- no plan
	otherHitter: number, -- set attacks binned whose attacker isn't the plan's hitter
	noEntry: number,
}

function AttackCalib.new(): Table
	return { cells = { set = {}, ape = {} }, unmatched = { set = 0, ape = 0 }, otherHitter = 0, noEntry = 0 }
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
	swap: boolean
)
	local c = cells[key]
	if c == nil then
		c = { n = 0, kills = 0, blockTouches = 0, digs = 0, errors = 0, swaps = 0, value = 0 }
		cells[key] = c
	end
	c.n += 1
	c.kills += if out.kill then 1 else 0
	c.blockTouches += if out.blockTouch then 1 else 0
	c.digs += if out.dug then 1 else 0
	c.errors += if out.error then 1 else 0
	c.swaps += if swap then 1 else 0
	c.value += value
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
					local key =
						AttackCalib.apeKey(tonumber(plan.apeBlockers) or 0, tonumber(plan.apeQuality) or 0)
					add(t.cells.ape, key, out, tonumber(plan.apeValue) or 0, false)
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

return AttackCalib
