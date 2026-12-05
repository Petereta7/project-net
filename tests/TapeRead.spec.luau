--!strict
-- R-104: bots play a ball that deflects off the tape. Before the tape the receiving team reads the arc past it
-- (BotBrain.readEnd, Bot.TapeRead 1), so a defender moves to the ball; the tape's new path replans from the tape time;
-- the missed-ball audit follows the post-tape path (MissTracker.retape) instead of skipping it.
-- The ball is A's Studio row (R-097 / X-010): a Feint-feel ball from (-2, 13, z) solved to land at (0.5, 0.75, z) in
-- 1.0 s crosses x = 0 at y 11.00 (a tape) and drops onto x 0.57 about 0.48 s later.
local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local MissTracker = require("../src/shared/MissTracker")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local MatchSim = require("./MatchSim")
local expect = require("./expect")

-- T-116: rows whose scenarios were built for the old human-like limits run with them on file (Bot.HumanLimits 1;
-- perfect bots have more time, so these hand-made situations no longer arise at the defaults).
local function humanLimits(fn: () -> ()): () -> ()
	return function()
		Tune.withOverrides({ ["Bot.HumanLimits"] = 1 }, fn)
	end
end

local DEFENDER = 102 -- a side B bot (B = +X), placed at (2, z + dz)

local function feint(z: number): (Vector3, Vector3)
	local g, k = BallSim.feelFor("Feint")
	local p0 = Vector3.new(-2, 13, z)
	return p0, BallSim.solveLaunch(p0, Vector3.new(0.5, 0.75, z), 1.0, g, k)
end

local function withTapeRead<T>(v: number, fn: () -> T): T
	local was = Tune.get("Bot.TapeRead")
	Tune.set("Bot.TapeRead", v)
	local ok, res = pcall(fn)
	Tune.set("Bot.TapeRead", was)
	if not ok then
		error(res, 0)
	end
	return res
end

type Run = {
	received: string?, -- "Receive by <id> (B)" when side B played the ball after the tape
	after: string?, -- A-187: the first touch after the feint, "<Kind> by <id> (<team>)" (the run doesn't stop on it)
	tapeAt: number?,
	taskAfter: { [string]: any }?, -- the defender's task after the first replan following the tape
	stats: { [string]: number },
}

-- Plays the tape feint at `z` with the defender at (2, z + dz); stops at the first side B touch or the point.
local function run(z: number, dz: number, record: boolean?, away: { number }?): Run
	local sim =
		MatchSim.new({ fps = 60, teamSize = 6, seed = 7, crn = true, stillpointChance = 0, record = record })
	local y = sim.byId[DEFENDER].pos.Y
	local p0, v0 = feint(z)
	local out: Run = { stats = {} }
	MatchSim.drill(sim, {
		key = 1,
		serving = "A",
		place = (function()
			local place = { [1] = Vector3.new(-2, y, z), [DEFENDER] = Vector3.new(2, y, z + dz) }
			for i, id in away or {} do -- T-141: bots moved out of the scene (the deep back corner, a row apart)
				place[id] = Vector3.new(50, y, 25 - 6 * i)
			end
			return place
		end)(),
		lead = { { bot = 1, kind = "Feint", rule = "Spike", contact = p0, v0 = v0, feel = "Feint" } },
		stop = function(s: MatchSim.Sim): boolean
			local ball = s.ball
			if out.tapeAt == nil and ball and ball.traj.t0 > 0 then
				out.tapeAt = ball.traj.t0 -- the tape's frame (the planners run at the start of the next one)
			elseif out.tapeAt and out.taskAfter == nil then
				local t = s.byId[DEFENDER].task
				out.taskAfter = if t then table.clone(t :: any) else {}
			end
			for _, line in s.log do
				if out.after == nil and not string.find(line, "Feint by 1 (A)", 1, true) then
					out.after = string.match(line, "(%a+ by %d+ %(%a%))")
				end
				local who = string.match(line, "Receive by (%d+) %(B%)")
				if who then
					out.received = who
					return true
				end
			end
			return false
		end,
	})
	for k, v in sim.stats do
		out.stats[k] = v
	end
	return out
end

return function(test)
	test = require("./BallTime1")(test, {
		"readEnd: no tape = planEnd; a tape ball reads on to its landing; TapeRead 0 = the tape",
		"tape feint at z -9 / 0 / 9: the side B defender plays the post-tape ball",
		"replan: the defender's task after the tape targets the post-tape path",
		"audit: an unplayed tape ball is audited on the post-tape path (not skipped)",
	})
	test("readEnd: no tape = planEnd; a tape ball reads on to its landing; TapeRead 0 = the tape", function()
		local g, k = BallSim.feelFor("Feint")
		local clear = Trajectory.new(
			Vector3.new(-2, 13, 0),
			BallSim.solveLaunch(Vector3.new(-2, 13, 0), Vector3.new(0.5, 0.75, 0), 1.2, g, k),
			0,
			nil,
			g,
			k
		)
		local cp = BallSim.plan(clear)
		expect.equal(cp.tapeTime, nil)
		expect.equal(BotBrain.readEnd(cp), BotBrain.planEnd(cp))
		local p0, v0 = feint(0)
		local tp = BallSim.plan(Trajectory.new(p0, v0, 0, nil, g, k))
		local tape = tp.tapeTime :: number
		expect.truthy(tape ~= nil, "the 1.0 s feint grazes the tape")
		expect.near(tape, 0.775, 0.01)
		expect.equal(BotBrain.planEnd(tp), tape)
		expect.equal(BotBrain.readEnd(tp), tp.landTime)
		expect.truthy(tp.landTime > tape, "the arc lands after the tape")
		withTapeRead(0, function()
			expect.equal(BotBrain.readEnd(tp), tape)
			return nil
		end)
	end)

	test("tape feint at z -9 / 0 / 9: the side B defender plays the post-tape ball", function()
		for _, z in { -9, 0, 9 } do
			for _, dz in { -1.5, 1.5 } do
				local r = run(z, dz)
				expect.truthy(r.tapeAt ~= nil, `z {z} dz {dz}: the ball hit the tape`)
				expect.equal(r.received, tostring(DEFENDER), `z {z} dz {dz}: played by the defender`)
			end
		end
	end)

	test("replan: the defender's task after the tape targets the post-tape path", function()
		local r = run(-9, 1.5)
		local tape = r.tapeAt :: number
		local p0, v0 = feint(-9)
		local g, k = BallSim.feelFor("Feint")
		local pre = Trajectory.new(p0, v0, 0, nil, g, k)
		local post = BallSim.plan(BallSim.tapeDeflect(pre, tape))
		local t = r.taskAfter :: { [string]: any }
		expect.truthy(t ~= nil, "a task on the frame after the tape")
		expect.equal(t.kind, "receive")
		-- the press is timed on the slowed post-tape drop (lands ~0.48 s after the tape), after the tape + reaction
		expect.truthy(
			t.pressAt > tape + BotBrain.reaction(1),
			`press {t.pressAt} after the tape {tape} + reaction`
		)
		expect.truthy(
			t.pressAt < post.landTime,
			`press {t.pressAt} before the post-tape landing {post.landTime}`
		)
		expect.truthy(
			t.pressAt > BallSim.plan(pre).landTime,
			"later than the uninterrupted arc's landing (a new plan)"
		)
	end)

	test(
		"mutation: TapeRead 0 (the read stops at the tape) and the z -9 ball isn't played",
		humanLimits(function()
			withTapeRead(0, function()
				-- A-146: with Bot.ThreatRead 1 the block re-planned on the feint's take-off brings bot 101 to the net,
				-- and it plays the drop; the defender 102 still doesn't. The no-one-plays-it scene pins ThreatRead 0.
				local r1 = run(-9, 1.5)
				expect.truthy(r1.received ~= tostring(DEFENDER), "ThreatRead 1: not the defender")
				local r = Tune.withOverrides({ ["Bot.ThreatRead"] = 0 }, function()
					return run(-9, 1.5)
				end)
				expect.equal(r.received, nil)
				return nil
			end)
		end)
	)

	test(
		"audit: an unplayed tape ball is audited on the post-tape path (not skipped)",
		humanLimits(function()
			withTapeRead(0, function()
				-- R-110: unplayed needs no spike dive window either (a short lunge plays this post-tape drop)
				-- T-141: with the bigger ball (radius 0.9375) bot 101 receives this drop; the row needs it unplayed, so
				-- 101 stands in the deep corner (the defender 102 alone, as in A's X-010 scene)
				-- A-187: and no dive search (Bot.DiveSearch 0): with it, side B's bot 104 dives the post-tape drop (checked
				-- below), so it is no longer an unplayed tape ball
				local r = Tune.withOverrides(
					{ ["Bot.AttackCoverWindow"] = 0, ["Bot.DiveSearch"] = 0 },
					function()
						return run(-9, 1.5, true, { 101 })
					end
				)
				local searched = Tune.withOverrides({ ["Bot.AttackCoverWindow"] = 0 }, function()
					return run(-9, 1.5, true, { 101 })
				end)
				expect.truthy(
					string.match(searched.after or "", "^Dive by %d+ %(B%)") ~= nil,
					`A-187: a side B bot dives the post-tape drop ({searched.after})`
				)
				expect.equal(r.after, nil, "the old path: nobody touches it")
				expect.equal(r.received, nil, "unplayed")
				expect.equal(r.stats.missAuditTape, 1)
				expect.equal(r.stats.missAuditSkipped, nil)
				-- X-010: the post-tape drop is reachable from (2, z +- 1.5)
				expect.equal(r.stats.missReachable, 1)
				return nil
			end)
		end)
	)

	test("retape: version and defenders move to the post-tape path; a pick flight is left alone", function()
		local defs = { { id = 1, pos = Vector3.new(2, 3, 0), speed = 20, delay = 0.12 } }
		local a = MissTracker.start("v1", "B", 9, "Feint", defs, {}, 0)
		local later = {
			{ id = 1, pos = Vector3.new(3, 3, 1), speed = 20, delay = 0.12 },
			{ id = 2, pos = Vector3.new(5, 3, 0), speed = 20, delay = 0.12 },
		}
		MissTracker.retape(a, "v2", later)
		expect.equal(a.version, "v2")
		expect.equal(a.defenders, later)
		expect.truthy(a.tasks[2] ~= nil and a.presses[2] ~= nil, "a new defender gets task / press lists")
		local p = MissTracker.start("v1", "B", 9, "Stillpoint", defs, {}, 0)
		MissTracker.retape(p, "v2", later)
		expect.equal(p.version, "v1")
	end)
end
