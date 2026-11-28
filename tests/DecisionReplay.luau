--!strict
-- T-098 spec 5: replay one DecisionParity record (a planner decision the game made in Studio) through the same
-- planner call under Lune, the sim's runtime, and diff the choice. Used by tools/decision_parity and its spec.
--
--   assign: BotBrain.assign(world, team, ready) with the recorded rng state, `prev` and Stillpoint-ready answers
--           -> every task, field by field, and the rng state after.
--   commit: BotBrain.attackTakeoff(world, team) -> the hitter; BotBrain.commitDefence(world, team, hitter, blocking)
--           -> the lane odds, every task the game applied (BotDriver.commitCheck skips busy / passive bodies), and
--           the rng state after.
-- Both: BallSim.plan of the recorded trajectory against the recorded plan (the game builds it in BotService.world).

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local DecisionParity = require("../src/shared/DecisionParity")
local Tune = require("../src/shared/Tune")

local DecisionReplay = {}

export type Result = {
	decision: string,
	team: string,
	kind: string?,
	choices: number, -- tasks compared
	mismatches: { DecisionParity.Mismatch },
	planMismatches: number,
	rngMatch: boolean,
	missingReady: number, -- ready() asked for a body the game never asked about (answered false)
	summary: string, -- the chosen task kinds by id, for the report
}

local function norm(v: any): any
	return DecisionParity.revive(DecisionParity.plain(v))
end

local function prefixed(prefix: string, ms: { DecisionParity.Mismatch }, out: { DecisionParity.Mismatch })
	for _, m in ms do
		table.insert(out, { path = prefix .. m.path, expected = m.expected, got = m.got })
	end
end

local function kinds(tasks: { [number]: any }?): string
	local ids = {}
	for id in tasks or {} do
		table.insert(ids, id)
	end
	table.sort(ids)
	local parts = {}
	for _, id in ids do
		local t = (tasks :: any)[id]
		table.insert(parts, `{id}:{t.kind}{if t.defence then "/" .. t.defence else ""}`)
	end
	return table.concat(parts, " ")
end

function DecisionReplay.run(rec: any): Result
	assert(rec.version == DecisionParity.VERSION, `DecisionReplay: record version {rec.version}`)
	Tune.applySnapshot(rec.tune or {})
	local w = table.clone(rec.world)
	local rng = BotBrain.rng(1)
	rng.state = rec.rng0
	w.rng = rng
	local mismatches: { DecisionParity.Mismatch } = {}
	local planDiff = DecisionParity.diff(w.plan, norm(BallSim.plan(w.traj)))
	prefixed("plan", planDiff, mismatches)
	local missing = 0
	local choices = 0
	local summary = ""
	if rec.decision == "assign" then
		w.prev = rec.prev or {}
		local ready = rec.ready or {}
		local tasks = BotBrain.assign(w, rec.team, function(id: number): boolean
			local v = ready[id]
			if v == nil then
				missing += 1
				return false
			end
			return v
		end)
		prefixed("tasks", DecisionParity.diff(rec.tasks or {}, norm(tasks)), mismatches)
		for _ in rec.tasks or {} do
			choices += 1
		end
		summary = kinds(rec.tasks)
	elseif rec.decision == "commit" then
		local hitter = BotBrain.attackTakeoff(w, rec.team)
		prefixed("hitter", DecisionParity.diff(rec.hitter, norm(hitter)), mismatches)
		if hitter then
			local tasks, odds = BotBrain.commitDefence(w, rec.team, hitter, rec.blocking or {})
			prefixed("odds", DecisionParity.diff(rec.odds, norm(odds)), mismatches)
			local got = norm(tasks)
			for id, t in rec.applied or {} do
				choices += 1
				prefixed(`tasks.{id}`, DecisionParity.diff(t, got[id]), mismatches)
			end
		end
		summary = kinds(rec.applied)
	else
		error(`DecisionReplay: unknown decision {rec.decision}`)
	end
	local rngMatch = rng.state == rec.rng1
	Tune.resetAll()
	return {
		decision = rec.decision,
		team = rec.team,
		kind = w.kind,
		choices = choices,
		mismatches = mismatches,
		planMismatches = #planDiff,
		rngMatch = rngMatch,
		missingReady = missing,
		summary = summary,
	}
end

return DecisionReplay
