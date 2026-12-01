--!strict
-- T-096 part 3 (A-108 flag rule): attack outcome by set option x tempo, from MatchLog events. Each accepted Spike
-- (not a serve) is labelled by the touch before it: our own Set -> that set's plan option ("outside", "middle", ...,
-- "none" when the 6v6 plan had no option) x its tempo ("legacy" when the set had none: Bot.SetByTempo 0 or a fall-back);
-- anything else (a second-ball attack, an overpass, a dig straight over) -> "no set". The outcome is
-- MatchRecord.attackOutcome, the rule summarise counts, so the rows add up to the sweep's kill / dig numbers.
local MatchRecord = require("./MatchRecord")

local KillTable = {}

export type Row = {
	attacks: number,
	kills: number,
	digs: number,
	blockTouches: number,
	stuffs: number,
	errors: number,
	onCall: number, -- spiked by the hitter the plan called
	power: number, -- sum of the spikes' power (touch.power)
	contactY: number, -- sum of the spikes' contact heights
	slack: number, -- sum of the chosen plan option's slack (s; the hitter's time to spare at the plan)
	slackN: number, -- attacks with a chosen option's slack
	-- the medium-tempo trace (STATUS-B): the hitter's last "attack" decision before its spike, timed from the Set touch
	timedN: number, -- attacks with a Set touch and an attack decision
	planLag: number, -- sum of (attack decision - Set touch), s (< 0: planned before the Set, the setter-call rule)
	lead: number, -- sum of (Spike - Set touch), s
	jumpCharge: number, -- sum of the planned jump charge (0 / 0.5 / 1)
	fullJump: number, -- attacks planned at jump charge 1
	tau: number, -- sum of the planned air time to the contact (contactAt - jumpAt), s
}

export type Table = {
	rows: { [string]: Row },
	total: Row,
	sets: number, -- bot sets with a setcontact label
}

local function newRow(): Row
	return {
		attacks = 0,
		kills = 0,
		digs = 0,
		blockTouches = 0,
		stuffs = 0,
		errors = 0,
		onCall = 0,
		power = 0,
		contactY = 0,
		slack = 0,
		slackN = 0,
		timedN = 0,
		planLag = 0,
		lead = 0,
		jumpCharge = 0,
		fullJump = 0,
		tau = 0,
	}
end

function KillTable.new(): Table
	return { rows = {}, total = newRow(), sets = 0 }
end

-- The timing of one attack: the hitter's attack decision `plan` (its params) seen at `planT`, the Set touch at `setT`.
export type Timing = { planLag: number, lead: number, jumpCharge: number, tau: number }

function KillTable.timing(setT: number, planT: number, params: any, spikeT: number): Timing
	return {
		planLag = planT - setT,
		lead = spikeT - setT,
		jumpCharge = tonumber(params.jumpCharge) or 0,
		tau = (tonumber(params.contactAt) or 0) - (tonumber(params.jumpAt) or 0),
	}
end

local function add(
	r: Row,
	tch: any,
	out: MatchRecord.AttackOutcome,
	onCall: boolean,
	slack: number?,
	timing: Timing?
)
	r.attacks += 1
	r.kills += if out.kill then 1 else 0
	r.digs += if out.dug then 1 else 0
	r.blockTouches += if out.blockTouch then 1 else 0
	r.stuffs += if out.stuff then 1 else 0
	r.errors += if out.error then 1 else 0
	r.onCall += if onCall then 1 else 0
	r.power += tonumber(tch.power) or 0
	r.contactY += if type(tch.contact) == "table" then tonumber(tch.contact[2]) or 0 else 0
	if slack then
		r.slack += slack
		r.slackN += 1
	end
	if timing then
		r.timedN += 1
		r.planLag += timing.planLag
		r.lead += timing.lead
		r.jumpCharge += timing.jumpCharge
		r.fullJump += if timing.jumpCharge >= 1 - 1e-9 then 1 else 0
		r.tau += timing.tau
	end
end

-- The slack of the option the plan chose (same hitter, option and tempo; nil tempo = a legacy option).
function KillTable.chosenSlack(plan: any): number?
	for _, o in plan.options or {} do
		if o.hitter == plan.hitter and o.option == plan.option and o.tempo == plan.tempo then
			return tonumber(o.slack)
		end
	end
	return nil
end

-- Adds one match's decoded events to `t`.
function KillTable.addEvents(t: Table, events: { any })
	local lastPlan: { [string]: any } = {} -- by team
	local labels: { [string]: { key: string, hitter: number?, slack: number? } } = {} -- by "frame:setter" of the Set

	local attackPlan: { [number]: { t: number, params: any } } = {} -- the last attack decision, by bot
	local touches: { any }? = nil
	for _, e in events do
		local ev = e.ev
		if ev == "rally" then
			touches = {}
		elseif ev == "decision" and e.action == "attack" and e.bot then
			attackPlan[e.bot] = { t = tonumber(e.t) or 0, params = e.params or {} }
		elseif ev == "setplan" then
			lastPlan[e.team] = e
		elseif ev == "setcontact" then
			t.sets += 1
			local plan = lastPlan[e.team]
			local mine = plan ~= nil and plan.setter == e.setter
			local option = if mine and plan.option then plan.option else "none"
			labels[`{e.frame}:{e.setter}`] = {
				key = `{option} x {e.tempo or "legacy"}`,
				hitter = if mine then plan.hitter else nil,
				slack = if mine and plan.option then KillTable.chosenSlack(plan) else nil,
			}
		elseif ev == "touch" and e.accepted and touches then
			table.insert(touches, e)
		elseif ev == "point" and touches then
			for i, tch in touches do
				if tch.kind == "Spike" and not tch.serve then
					local prev = touches[i - 1]
					local key, onCall, slack, timing = "no set", false, nil, nil
					if prev and prev.kind == "Set" and prev.team == tch.team then
						local label = labels[`{prev.frame}:{prev.who}`]
						key = if label then label.key else "unlabelled set"
						onCall = label ~= nil and label.hitter == tch.who
						slack = if label then label.slack else nil
						-- only a decision made after the touch before the Set (our pass: the setter-call rule plans the
						-- called attack there, before the Set), else after the Set touch; an older one belongs to an
						-- earlier attack
						local a = attackPlan[tch.who]
						local setT, spikeT = tonumber(prev.t), tonumber(tch.t)
						local pass = touches[i - 2]
						local fromT = if pass and pass.team == prev.team then tonumber(pass.t) else setT
						if a and setT and spikeT and fromT and a.t >= fromT and a.t <= spikeT then
							timing = KillTable.timing(setT, a.t, a.params, spikeT)
						end
					end
					local out = MatchRecord.attackOutcome(touches, i, e.team)
					local row = t.rows[key]
					if not row then
						row = newRow()
						t.rows[key] = row
					end
					add(row, tch, out, onCall, slack, timing)
					add(t.total, tch, out, onCall, slack, timing)
				end
			end
			touches = nil
		end
	end
end

local function pct(a: number, b: number): string
	return if b > 0 then string.format("%5.1f", 100 * a / b) else "    -"
end

local function mean(sum: number, n: number, places: number): string
	return if n > 0 then string.format(`%6.{places}f`, sum / n) else "     -"
end

-- Text lines: one row per label (sorted), then the total; % columns are of that row's attacks.
function KillTable.report(t: Table): { string }
	local keys = {}
	for k in t.rows do
		table.insert(keys, k)
	end
	table.sort(keys)
	local lines = {
		string.format(
			"%-24s %7s %6s %6s %6s %6s %6s %6s %7s %6s %6s %6s %6s %6s %6s %6s %6s",
			"option x tempo",
			"attacks",
			"share",
			"kill",
			"dig",
			"block",
			"stuff",
			"error",
			"on call",
			"power",
			"hit y",
			"slack",
			"plan",
			"lead",
			"jump c",
			"full",
			"tau"
		),
	}
	local function line(name: string, r: Row)
		table.insert(
			lines,
			string.format(
				"%-24s %7d %6s %6s %6s %6s %6s %6s %7s %6.1f %6.2f %6s %6s %6s %6s %6s %6s",
				name,
				r.attacks,
				pct(r.attacks, t.total.attacks),
				pct(r.kills, r.attacks),
				pct(r.digs, r.attacks),
				pct(r.blockTouches, r.attacks),
				pct(r.stuffs, r.attacks),
				pct(r.errors, r.attacks),
				pct(r.onCall, r.attacks),
				r.power / math.max(r.attacks, 1),
				r.contactY / math.max(r.attacks, 1),
				if r.slackN > 0 then string.format("%6.2f", r.slack / r.slackN) else "     -",
				mean(r.planLag, r.timedN, 3),
				mean(r.lead, r.timedN, 3),
				mean(r.jumpCharge, r.timedN, 2),
				pct(r.fullJump, r.timedN),
				mean(r.tau, r.timedN, 3)
			)
		)
	end
	for _, k in keys do
		line(k, t.rows[k])
	end
	line("total", t.total)
	return lines
end

return KillTable
