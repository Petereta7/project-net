--!strict
-- R-165 (live 0 jump sets in 101 bot sets with Bot.JumpSet 1, sim ~5-7 %): one per-team tally of the bot setter's jump
-- set decision, kept the same way by MatchSim and BotService so the game and the sim report the same numbers.
-- Pure; recording only (no rng, no task change).
--
--   planned     sets a bot setter planned (one per pass: the last plan on a ball wins; a replan of the same ball
--               overwrites its entry, a new ball closes it)
--   inSystem    of those, in system with Bot.JumpSet on (the only plans that look for a jump)
--   candidates  of those, with at least one jump candidate (BotBrain.jumpSetCandidates)
--   picked      of those, where BotBrain.jumpSetPick took a jump
--   executed    bot set contacts made in the air on a jump set task (left the ground before the contact)
--   contacts    every bot set contact; `air` of them airborne (whatever the task: the measurement check)
--   why         per reason, how many candidate charges / picks were turned down (plans on closed balls + the open one):
--               candidates: "time" (no falling crossing of the jumping box), "net", "stamina", "move", "reach";
--               picks: "passOff" (whole pass), "value", "later", "lower", "drift", "higher" (a higher jump passed)
--   lost        R-165 step 3: per outcome, the picked jump sets that did not end in an airborne set (closed balls only):
--               "ground" (the team's set contact came with the jump set task but on the ground), "task" (the set
--               contact came without a jump set task: the jump was replanned away), "none" (no set contact by the
--               team on that ball: another touch, the rally ended). The first set contact after a pick decides it.
--
--   JumpSetTally.new()                                  an empty tally
--   JumpSetTally.plan(t, team, key, inSystem, cands, picked, why)
--                                                       one plan of the set on the ball `key` (any value that changes
--                                                       with every new trajectory; the trajectory table itself)
--   JumpSetTally.contact(t, team, jumpSet, airborne)    a bot set contact
--   JumpSetTally.counts(t, team)                        the numbers above (the open ball included)
--   JumpSetTally.line(t, teams)                         "A planned 12 in 10 cand 3 picked 1 exec 1 air 1/11 | B ..."
--                                                       (+ " (no: ...)" and " (lost: ...)" when not empty)

local JumpSetTally = {}

export type Why = { [string]: number }

type Entry = { key: any, inSystem: boolean, candidates: boolean, picked: boolean, why: Why, outcome: string? }

type TeamTally = {
	open: Entry?,
	planned: number,
	inSystem: number,
	candidates: number,
	picked: number,
	executed: number,
	contacts: number,
	air: number,
	why: Why,
	lost: Why,
}

export type Tally = { teams: { [string]: TeamTally } }

export type Counts = {
	planned: number,
	inSystem: number,
	candidates: number,
	picked: number,
	executed: number,
	contacts: number,
	air: number,
	why: Why,
	lost: Why,
}

function JumpSetTally.new(): Tally
	return { teams = {} }
end

local function teamOf(t: Tally, team: string): TeamTally
	local tt = t.teams[team]
	if not tt then
		tt = {
			open = nil,
			planned = 0,
			inSystem = 0,
			candidates = 0,
			picked = 0,
			executed = 0,
			contacts = 0,
			air = 0,
			why = {},
			lost = {},
		}
		t.teams[team] = tt
	end
	return tt
end

local function addWhy(into: Why, from: Why)
	for k, n in from do
		into[k] = (into[k] or 0) + n
	end
end

local function close(tt: TeamTally)
	local e = tt.open
	if not e then
		return
	end
	tt.open = nil
	tt.planned += 1
	tt.inSystem += if e.inSystem then 1 else 0
	tt.candidates += if e.candidates then 1 else 0
	tt.picked += if e.picked then 1 else 0
	addWhy(tt.why, e.why)
	if e.picked and e.outcome ~= "exec" then
		local o = e.outcome or "none"
		tt.lost[o] = (tt.lost[o] or 0) + 1
	end
end

function JumpSetTally.plan(
	t: Tally,
	team: string,
	key: any,
	inSystem: boolean,
	candidates: number,
	picked: boolean,
	why: Why?
)
	local tt = teamOf(t, team)
	local e = tt.open
	if e and e.key ~= key then
		close(tt)
	end
	-- a replan of the same ball after its set contact keeps the contact's outcome
	local outcome = if e and e.key == key then e.outcome else nil
	tt.open = {
		outcome = outcome,
		key = key,
		inSystem = inSystem,
		candidates = candidates > 0,
		picked = picked,
		why = if why then table.clone(why) else {},
	}
end

function JumpSetTally.contact(t: Tally, team: string, jumpSet: boolean, airborne: boolean)
	local tt = teamOf(t, team)
	tt.contacts += 1
	tt.air += if airborne then 1 else 0
	tt.executed += if jumpSet and airborne then 1 else 0
	local e = tt.open
	if e and e.picked and e.outcome == nil then
		e.outcome = if not jumpSet then "task" elseif airborne then "exec" else "ground"
	end
end

function JumpSetTally.counts(t: Tally, team: string): Counts
	local tt = teamOf(t, team)
	local c: Counts = {
		planned = tt.planned,
		inSystem = tt.inSystem,
		candidates = tt.candidates,
		picked = tt.picked,
		executed = tt.executed,
		contacts = tt.contacts,
		air = tt.air,
		why = table.clone(tt.why),
		lost = table.clone(tt.lost),
	}
	local e = tt.open
	if e then
		c.planned += 1
		c.inSystem += if e.inSystem then 1 else 0
		c.candidates += if e.candidates then 1 else 0
		c.picked += if e.picked then 1 else 0
		addWhy(c.why, e.why)
	end
	return c
end

local function listOf(w: Why): { string }
	local keys: { string } = {}
	for k in w do
		table.insert(keys, k)
	end
	table.sort(keys)
	local out: { string } = {}
	for _, k in keys do
		table.insert(out, `{k} {w[k]}`)
	end
	return out
end

function JumpSetTally.line(t: Tally, teams: { string }): string
	local parts: { string } = {}
	for _, team in teams do
		local c = JumpSetTally.counts(t, team)
		local why, lost = listOf(c.why), listOf(c.lost)
		table.insert(
			parts,
			string.format(
				"%s planned %d in %d cand %d picked %d exec %d air %d/%d%s%s",
				team,
				c.planned,
				c.inSystem,
				c.candidates,
				c.picked,
				c.executed,
				c.air,
				c.contacts,
				if #why > 0 then " (no: " .. table.concat(why, ", ") .. ")" else "",
				if #lost > 0 then " (lost: " .. table.concat(lost, ", ") .. ")" else ""
			)
		)
	end
	return table.concat(parts, " | ")
end

return table.freeze(JumpSetTally)
