--!strict
-- T-108 part 3a (A-073): per-team bot params in MatchSim (opts.teamParams) through BotDriver's optional `scope` hook.
--   * MatchSim.new refuses a team that isn't A / B and any set BotParams.validate refuses (out of range, unknown path);
--   * inTeam layers a team's set, leaves the other team (and a sim without teamParams) on Config;
--   * both teams set to the defaults plays the same event hash as no teamParams (the layer changes no value);
--   * isolation: team A's param only. Every planner / driver / serve call made for team A (BotBrain.assign,
--     commitDefence, blockReread, serveTask, BotDriver.stepBody / commitAim) sees A's value, every call for team B
--     sees the default. Mutation: no scope on the drivers (scopeOf -> nil) or one layer for both teams fails it;
--   * a smoke row: team A's value really changes the match (the hash differs) while the run stays clean.

local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local BotParams = require("./BotParams")
local MatchLog = require("../src/shared/MatchLog")
local MatchSim = require("./MatchSim")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local function opts(seed: number, teamParams: { [string]: { [string]: number } }?): MatchSim.Options
	return {
		fps = 60,
		teamSize = 6,
		seed = seed,
		record = true,
		crn = true,
		teamParams = teamParams,
	}
end

local function hashOf(o: MatchSim.Options, rallies: number): string
	local sim = MatchSim.new(o)
	for _ = 1, rallies do
		MatchSim.rally(sim)
	end
	return MatchLog.hash(MatchLog.join(sim.events :: { string }))
end

-- The probe: the first continuous param that is in no pair and can move off its default (to its max, or its min).
local function probe(): (string, number, number)
	for _, p in BotParams.list() do
		if not p.discrete then
			local v = if p.default < p.max then p.max else p.min
			if v ~= p.default and BotParams.validate({ [p.path] = v }) then
				return p.path, p.default, v
			end
		end
	end
	error("no probe param")
end

-- The block re-read and the defence commit run 6v6 sets; Bot.BlockReaimEvery picks the probe path below.
local PROBE = "Bot.BlockReaimEvery"

return function(test)
	test(
		"MatchSim.new refuses a bad team or a set BotParams refuses; inTeam layers only that team",
		function()
			local path, default, v = probe()
			expect.truthy(not pcall(MatchSim.new, opts(1, { C = { [path] = v } })), "team C refused")
			expect.truthy(
				not pcall(MatchSim.new, opts(1, { A = { ["Bot.Nope"] = 1 } })),
				"unknown path refused"
			)
			expect.truthy(
				not pcall(MatchSim.new, opts(1, { A = { ["Bot.VirtualLatency"] = 0 } })),
				"an excluded path refused"
			)
			local p = BotParams.param(path) :: BotParams.Param
			expect.truthy(
				not pcall(MatchSim.new, opts(1, { B = { [path] = p.max + 1 } })),
				"out of range refused"
			)
			local sim = MatchSim.new(opts(1, { A = { [path] = v } }))
			local function read(): number
				return Tune.get(path)
			end
			expect.equal(MatchSim.inTeam(sim, "A", read), v, "team A sees its value")
			expect.equal(MatchSim.inTeam(sim, "B", read), default, "team B sees the default")
			expect.equal(Tune.get(path), default, "outside: the default")
			local plain = MatchSim.new(opts(1, nil))
			expect.equal(MatchSim.inTeam(plain, "A", read), default, "no teamParams: no layer")
			expect.equal(MatchSim.planAdapter(plain).scope, nil, "no teamParams: the drivers get no scope")
			expect.truthy(MatchSim.planAdapter(sim).scope ~= nil, "teamParams: the drivers get a scope")
		end
	)

	test("both teams at the defaults = the hash with no teamParams", function()
		local defaults = BotParams.defaults()
		local base = hashOf(opts(31, nil), 3)
		expect.equal(hashOf(opts(31, { A = defaults, B = defaults }), 3), base, "the layer changes no value")
	end, { slow = true })

	test("isolation: team A's param reaches every call made for A and none made for B", function()
		local p = BotParams.param(PROBE) :: BotParams.Param
		local v = if p.default < p.max then p.max else p.min
		expect.truthy(v ~= p.default, "the probe moves")
		-- Spy on the planner / driver entry points (looked up through the module tables at call time).
		local seen: { [string]: { [string]: { [number]: number } } } = {}
		local function note(what: string, team: string)
			local byTeam = seen[what] or {}
			seen[what] = byTeam
			local counts = byTeam[team] or {}
			byTeam[team] = counts
			local got = Tune.get(PROBE)
			counts[got] = (counts[got] or 0) + 1
		end
		local function teamOfSide(side: number): string
			return if side == BotBrain.sideSign("A") then "A" else "B"
		end
		local saved = {
			assign = BotBrain.assign,
			commitDefence = BotBrain.commitDefence,
			blockReread = BotBrain.blockReread,
			serveTask = BotBrain.serveTask,
			stepBody = BotDriver.stepBody,
			commitAim = BotDriver.commitAim,
		}
		local b = BotBrain :: any
		local d = BotDriver :: any
		b.assign = function(w, team, ...)
			note("assign", team)
			return saved.assign(w, team, ...)
		end
		b.commitDefence = function(w, team, ...)
			note("commitDefence", team)
			return saved.commitDefence(w, team, ...)
		end
		b.blockReread = function(w, team, ...)
			note("blockReread", team)
			return saved.blockReread(w, team, ...)
		end
		b.serveTask = function(rng, side, ...)
			note("serveTask", teamOfSide(side))
			return saved.serveTask(rng, side, ...)
		end
		d.stepBody = function(body, ...)
			note("stepBody", body.team)
			return saved.stepBody(body, ...)
		end
		d.commitAim = function(body, ...)
			note("commitAim", body.team)
			return saved.commitAim(body, ...)
		end
		local ok, err = pcall(function()
			local sim = MatchSim.new(opts(41, { A = { [PROBE] = v } }))
			for _ = 1, 6 do
				MatchSim.rally(sim)
			end
		end)
		for k, f in saved do
			if k == "stepBody" or k == "commitAim" then
				d[k] = f
			else
				b[k] = f
			end
		end
		if not ok then
			error(err, 0)
		end
		for what in saved do
			local byTeam = seen[what]
			expect.truthy(byTeam ~= nil, `{what} was called`)
			for team, counts in byTeam :: any do
				local want = if team == "A" then v else p.default
				for got, n in counts do
					expect.equal(got, want, `{what} for team {team} ({n} calls) sees {want}`)
				end
			end
			-- Every 6v6 set has both a planning and a defending team; the serve rotates by points.
			if what ~= "serveTask" then
				expect.truthy((byTeam :: any).A and (byTeam :: any).B, `{what} ran for both teams`)
			end
		end
	end, { slow = true })

	test("team A's value changes the match; the run stays clean", function()
		local path, _, v = probe()
		local base = hashOf(opts(51, nil), 3)
		expect.truthy(
			hashOf(opts(51, { A = { ["Bot.AimTemperature"] = 0.5 } }), 3) ~= base,
			"Bot.AimTemperature = 0.5 for A plays differently"
		)
		-- The probe param on its own also runs clean (MatchSim's invariants raise on any violation).
		hashOf(opts(51, { A = { [path] = v } }), 2)
	end, { slow = true })
end
