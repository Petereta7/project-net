--!strict
-- T-098 spec 5: DecisionParity records (exact round trip) and DecisionReplay (a captured planner decision replayed
-- through the same call gives the same choice; a changed input or rng state is caught).

local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local DecisionParity = require("../src/shared/DecisionParity")
local DecisionReplay = require("./DecisionReplay")
local MatchSim = require("./MatchSim")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

-- Capture the sim's planner decisions with the same recorder calls BotService makes in Studio (its PlanAdapter /
-- CheckAdapter hooks wrapped). Cached: a 6v6 at seed 8500, 2 rallies.
local cache: { string }? = nil
local function simRecords(): { string }
	if cache then
		return cache
	end
	local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = 8500, difficulty = 1 })
	local r = DecisionParity.newRecorder(400)
	r.on = true
	local plan = MatchSim.planAdapter(sim)
	local check = MatchSim.checkAdapter(sim)
	local planWorld, ready, planned = plan.world, plan.ready, plan.planned
	plan.world = function(team: string): BotBrain.World
		local w = planWorld(team)
		local prev: { [number]: BotBrain.Task } = {}
		for _, b in sim.bots do
			if b.task then
				prev[b.id] = b.task
			end
		end
		DecisionParity.begin(r, "assign", team, w, Tune.snapshot(), { prev = prev })
		return w
	end
	plan.ready = function(id: number): boolean
		local ok = ready(id)
		DecisionParity.ready(r, id, ok)
		return ok
	end
	plan.planned = function(team: string, w: BotBrain.World, tasks: { [number]: BotBrain.Task })
		planned(team, w, tasks)
		DecisionParity.planned(r, team, tasks, sim.rng.state)
	end
	local checkWorld, read, assigned = check.world, check.read, check.assigned
	check.world = function(team: string): BotBrain.World
		local w = checkWorld(team)
		DecisionParity.begin(r, "commit", team, w, Tune.snapshot(), {})
		return w
	end
	check.read = function(team: string, hitter: BotBrain.BotView, odds: { BotTeam.LaneOdd }?)
		-- A-146: the block views commitDefence saw, after the T-148 take-off re-plan (Bot.ThreatRead 1)
		local blocking: { [number]: BotTeam.BlockView } = {}
		for _, b in sim.bots do
			local task = b.task
			if b.team == team and task and task.kind == "block" then
				blocking[b.id] = BotBrain.blockView(
					task.goal,
					BotBrain.sideSign(team),
					BotBrain.blockTop(task.jumpCharge or 1)
				)
			end
		end
		DecisionParity.read(r, team, hitter, odds, sim.rng.state, blocking)
		read(team, hitter, odds)
	end
	check.assigned = function(id: number, task: BotBrain.Task)
		DecisionParity.assigned(r, id, task)
		assigned(id, task)
	end
	for _ = 1, 2 do
		MatchSim.rally(sim)
	end
	-- the wrapped hooks stay on this sim only (adapters are cached per sim)
	local lines = {}
	for _, rec in r.records do
		table.insert(lines, DecisionParity.encode(rec))
	end
	cache = lines
	return lines
end

local function firstWith(lines: { string }, pred: (any) -> boolean): any
	for _, line in lines do
		local rec = DecisionParity.decode(line)
		if pred(rec) then
			return rec
		end
	end
	error("no record matches")
end

return function(test)
	test(
		"DecisionParity: plain / encode / decode round-trip Vector3 (float32), number keys, nesting exactly",
		function()
			local v = Vector3.new(0.1, -12.345678, 1 / 3)
			local value = {
				pos = v,
				tasks = { [-3] = { kind = "dive", goal = v * 7, diveAt = 1 / 7 }, [12] = { kind = "base" } },
				list = { 1, 2.5, "x", true },
				nested = { a = { b = { c = Vector3.new(1e-7, 1e7, -0) } } },
				fn = function() end,
			}
			local back = DecisionParity.decode(DecisionParity.encode(value))
			expect.equal(#DecisionParity.diff(DecisionParity.revive(DecisionParity.plain(value)), back), 0)
			expect.truthy(back.pos == v, "Vector3 exact")
			expect.equal(back.tasks[-3].diveAt, 1 / 7)
			expect.equal(back.tasks[12].kind, "base")
			expect.equal(back.fn, nil)
			expect.equal(typeof(back.nested.a.b.c), "Vector3")
		end
	)

	test(
		"DecisionParity.diff: a changed Vector3, a changed number and a missing key are each one mismatch",
		function()
			local a = { p = Vector3.new(1, 2, 3), t = 0.5, k = "x", sub = { q = 1 } }
			local b = { p = Vector3.new(1, 2, 3.0001), t = 0.5000001, sub = { q = 1 } }
			local ms = DecisionParity.diff(a, b)
			expect.equal(#ms, 3)
			expect.equal(#DecisionParity.diff(a, a), 0)
			expect.truthy(DecisionParity.maxAbs(ms) > 0, "maxAbs")
		end
	)

	test(
		"DecisionReplay: every captured sim decision (assign + commit) replays to the same choice and rng",
		function()
			local lines = simRecords()
			local assigns, commits, choices = 0, 0, 0
			for i, line in lines do
				local r = DecisionReplay.run(DecisionParity.decode(line))
				if #r.mismatches > 0 then
					local m = r.mismatches[1]
					error(`record {i} ({r.decision}): {m.path} {tostring(m.expected)} vs {tostring(m.got)}`)
				end
				expect.truthy(r.rngMatch, `record {i} rng`)
				expect.equal(r.missingReady, 0)
				if r.decision == "assign" then
					assigns += 1
				else
					commits += 1
				end
				choices += r.choices
			end
			expect.truthy(assigns >= 10, `assign records {assigns}`)
			expect.truthy(commits >= 1, `commit records {commits}`)
			expect.truthy(choices >= 60, `choices {choices}`)
		end
	)

	test(
		"DecisionReplay (mutation): a changed ball, a changed rng state or a changed difficulty is caught",
		function()
			local lines = simRecords()
			-- a receive / set plan on a ball 2 studs / s faster along the net: the ball task's goal moves
			local rec = firstWith(lines, function(x)
				if x.decision ~= "assign" then
					return false
				end
				for _, t in x.tasks do
					if t.kind == "receive" or t.kind == "set" then
						return true
					end
				end
				return false
			end)
			local traj = table.clone(rec.world.traj)
			traj.v0 += Vector3.new(0, 0, 2)
			rec.world.traj = traj
			local taskDiffs = 0
			for _, m in DecisionReplay.run(rec).mismatches do
				if string.sub(m.path, 1, 6) == "tasks." then
					taskDiffs += 1
				end
			end
			expect.truthy(taskDiffs > 0, "changed ball caught in the tasks")

			-- an rng state off by one draw: some record that draws shows it (tasks or rng end state)
			local caught = false
			for _, line in lines do
				local x = DecisionParity.decode(line)
				if x.rng0 ~= x.rng1 then
					x.rng0 = (x.rng0 * 48271) % 2147483647
					local r = DecisionReplay.run(x)
					caught = #r.mismatches > 0 or not r.rngMatch
					break
				end
			end
			expect.truthy(caught, "rng state caught")

			-- a commit with the defence reading a different difficulty
			local c = firstWith(lines, function(x)
				return x.decision == "commit"
			end)
			c.world.difficulty = 0.2
			local r = DecisionReplay.run(c)
			expect.truthy(#r.mismatches > 0 or not r.rngMatch, "difficulty caught")
		end
	)
end
