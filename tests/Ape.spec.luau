--!strict
-- T-147 step 1 (human 6:07 PM PST Dec 1: "aping is spiking on second touch rather than waiting for a set"), Bot.Ape.
--   * BotBrain.apeValue / apeWins: the set's own value terms (ApeValue x spike quality - BlockerCost x blockers), the
--     best set discounted by Bot.ApeTouchDiscount for its extra touch, the ape taken only when it beats that by
--     Bot.ApeMargin (exactly at the bar wins, just under loses; no set option = worth 0); mutation: without the discount
--     the borderline ape is lost.
--   * BotBrain.apeWindow (A-148): the first grid time with the ball over our court, within Bot.ApeNetDist of the net and
--     at or above BotBrain.lowestSpikeContactY; a deep pass, a low pass, and a ball on the other side give none.
--     lowestSpikeContactY is the planner's own floor: a hanging ball 0.05 over it has an attack plan, 0.05 under none.
--   * A-148 (Q-103): live-style passes (landing 5-6 studs off the net, as 66 of 95 live passes, played from more than 6
--     studs off the net: a near-net dig already inside the old window is not a pass to the net) are aped in the captured
--     match; every captured ape's contact is within Bot.ApeNetDist and at a reachable height; mutation: the T-147 step 1
--     window (BotBrain._apeOldWindowForTests: opens within 6 studs, any height) plans no ape on those live-style passes.
--   * assign on worlds captured from a 6v6 flag-1 match (seed 8500, CRN, 40 rallies) where a bot aped: Bot.Ape 1 plans the same ape
--     again (a Spike attack task marked `ape`, the others cover); Bot.Ape 0 plans a set and no ape; a large margin is
--     respected (the decision equals apeWins' bar); the same pass moved to land 14 studs off the net (every contact past
--     Bot.ApeNetDist) is set, not aped; a human is never the ape.
--   * No back-row rule: the game's Rules have no back-row attack restriction (any player may attack from anywhere), so
--     apeChoice has no front-row filter; the stamina / charge rules are planAttackChoice's own (unchanged).
--   * The defence reads an ape like any attack: tests/ThreatRead.spec's ape scenes (a scripted touch-2 attack off a tight
--     pass) have a blocker in the air at the contact (T-148); here VisibleStateGuard still passes with Bot.Ape 1.
--   * MatchSim: Bot.Ape 0 never calls apeChoice (flag 0 is the old planner); a flag-1 match apes, the ape spikes are
--     accepted second touches, no invariant failure.
--   * A-150 step 3 (A-152): Bot.ApeMaxBlockers (default 0) - apeChoice drops a pick more blockers can close on than the
--     cap, and takes the next one under it. The captured worlds above are recorded and re-planned with no cap (3, the
--     whole front row), so they keep testing the window / margin / human rules on enough apes; the cap rows re-plan them:
--     at cap 0 every ape (planned task and audit pick) is charged 0 blockers, a world whose uncapped pick had blockers
--     plans no ape or a 0-blocker one, and cap = that pick's blockers gives the same pick back; a default flag-1 match's
--     setplans log no pick over the cap (cap 0, and cap 1 with picks at 1). Mutation: BotBrain._apeNoCapForTests (the pre-step-3 ape) -> both rows red.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local MatchLog = require("../src/shared/MatchLog")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local MatchRecord = require("./MatchRecord")
local VisibleStateGuard = require("./VisibleStateGuard")
local expect = require("./expect")

type Task = BotBrain.Task

local function deepCopy(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in v do
		out[k] = deepCopy(x)
	end
	return setmetatable(out, getmetatable(v))
end

-- A-150 step 3: no cap on the ape's blockers (Bot.ApeMaxBlockers 3 = the whole front row); the captured worlds are
-- recorded and re-planned with it, so the window / margin rows see enough apes (at the default cap 0 a 40-rally match apes
-- only ~1 % of attacks).
local NO_CAP = 3

local function never(_: number): boolean
	return false
end

local function apeOf(tasks: { [number]: Task }): number?
	for id, t in tasks do
		if t.ape then
			return id
		end
	end
	return nil
end

local function hasSet(tasks: { [number]: Task }): boolean
	for _, t in tasks do
		if t.kind == "set" and t.pressKind == "Set" then
			return true
		end
	end
	return false
end

-- Worlds captured from one 6v6 flag-1 match (seed 8500, CRN, 40 rallies): every assign call whose tasks hold an ape, the
-- world deep-copied before the plan. Also the match's recording (one run for the capture and the match row).
type Captured = { team: string, w: BotBrain.World, ape: number }
local captured: { Captured }? = nil
local recording: any = nil
-- T-253 B slice 3: the capture is kept per jump model (a JumpPre253-pinned row swaps BotBrain.launchVy), so a pinned
-- row's old-jump match never feeds an unpinned row
local capturedFor: any = nil
local function capture(): { Captured }
	if captured and capturedFor == BotBrain.launchVy then
		return captured
	end
	capturedFor = BotBrain.launchVy
	local out: { Captured } = {}
	local assign = BotBrain.assign
	BotBrain.assign = function(w: any, team: any, ready: any): any
		local copy = deepCopy(w)
		local tasks = assign(w, team, ready)
		local id = apeOf(tasks)
		if id then
			table.insert(out, { team = team, w = copy, ape = id })
		end
		return tasks
	end :: any
	local ok, err = pcall(function()
		Tune.withOverrides({ ["Bot.Ape"] = 1, ["Bot.ApeMaxBlockers"] = NO_CAP }, function()
			recording = MatchRecord.record({ fps = 60, teamSize = 6, seed = 8500, crn = true }, 40, "t")
		end)
	end)
	BotBrain.assign = assign
	if not ok then
		error(err, 0)
	end
	captured = out
	return out
end

local function viewOf(w: BotBrain.World, id: number): BotBrain.BotView
	for _, b in w.bots do
		if b.id == id then
			return b
		end
	end
	error(`no view {id}`)
end

-- Captured world `c` with its pass moved `dx` studs away from the net (a deeper pass, same shape).
local function deeper(c: Captured, dx: number): BotBrain.World
	local w = deepCopy(c.w) :: BotBrain.World
	local side = viewOf(w, c.ape).side
	local tr = w.traj
	w.traj =
		Trajectory.new(tr.p0 + Vector3.new(side * dx, 0, 0), tr.v0, tr.t0, tr.curves, tr.gravity, tr.drag)
	return w
end

local function plan(c: Captured, w: BotBrain.World, over: { [string]: number }): { [number]: Task }
	local tasks: { [number]: Task } = {}
	local all = table.clone(over)
	if all["Bot.ApeMaxBlockers"] == nil then
		all["Bot.ApeMaxBlockers"] = NO_CAP
	end
	Tune.withOverrides(all, function()
		tasks = BotBrain.assign(deepCopy(w), c.team, never)
	end)
	return tasks
end

-- A pass from (side x 30, y, 0) through (side x land, y, 0) in `T` s (a constant-velocity line at height `y`, default
-- 15: over the lowest spike contact; the window reads the X and the height it passes).
local function line(side: number, land: number, T: number, y: number?): Trajectory.Trajectory
	local h = y or 15
	local p0 = Vector3.new(side * 30, h, 0)
	local v = Vector3.new(side * (land - 30) / T, 0, 0)
	return Trajectory.new(p0, v, 0, nil, 1e-6, 0)
end

-- Where captured world `c`'s pass lands: studs from the net (the ball centre at the floor, BallSim.plan).
local function landOff(c: Captured): number
	return math.abs(BallSim.plan(c.w.traj).landPos.X)
end

return function(test)
	-- T-263 (Spike / Set / Receive.ChargeTime 0.57 -> 0.45): scenes found on the 0.57 s charge (tests/ChargePre263); live
	-- twins on 0.45 s owed. Applied first, so the older pins win where they overlap.
	test = require("./ChargePre263")(test, {
		"A-148: live-style passes (landing 5-6 off the net) are aped; contacts within ApeNetDist; old window: none",
		"A-150 step 3: a flag-1 match logs only apes within the cap (cap 0 and cap 1)",
	})
	-- T-253 B slice 5 (Bot.ChargeSlowRun 1): scenes found on the old run-up (a running bot sprinting through its
	-- charge, RUNUP of run-up; tests/RunPreSlow): the slowed run-up takes off earlier and slower and lands shorter,
	-- so these seeds / scenes play differently. T-253 B report slice 2: twins "<row> (slowed run-up)" below.
	test = require("./RunPreSlow")(test, {
		"A-150 step 3: a flag-1 match logs only apes within the cap (cap 0 and cap 1)",
		"T-147: the defence-visibility guard passes with Bot.Ape 1",
	})
	-- T-253 B slice 4 (A-254): scenes found on the threat read before A-254 (tests/ReadPre254: Bot.ReadTiming 0, every
	-- read at Bot.ReadCharge); live twins: T-253 B's report commit
	test = require("./ReadPre254")(test, {
		"A-150 step 3: a flag-1 match logs only apes within the cap (cap 0 and cap 1)",
	})
	-- T-253 B slice 3: scenes found on the bots' jump before T-253 (tests/JumpPre253: binary run / stand heights,
	-- 8 + 4c stamina, no drain or lockout). T-253 B report slice 4: the A-148 row passes with the pin
	-- lifted; its twin is "(today's jump)" below.
	test = require("./JumpPre253")(test, {
		"A-148: live-style passes (landing 5-6 off the net) are aped; contacts within ApeNetDist; old window: none",
	})
	test("T-147: apeValue uses the set's terms; apeWins = beats the discounted set by the margin", function()
		local value, disc, margin =
			Tune.get("Bot.ApeValue"), Tune.get("Bot.ApeTouchDiscount"), Tune.get("Bot.ApeMargin")
		expect.near(BotBrain.apeValue(1, 0), value, 1e-9)
		expect.near(BotBrain.apeValue(0.8, 2), value * 0.8 - Config.Bot.BlockerCost * 2, 1e-9)
		for _, setV in { 1.2, 1.0, 0.4, -0.2 } do
			local bar = setV - disc + margin
			expect.truthy(BotBrain.apeWins(bar, setV), `at the bar wins (set {setV})`)
			expect.truthy(not BotBrain.apeWins(bar - 1e-6, setV), `just under the bar loses (set {setV})`)
		end
		-- no set option: the fall-back set is worth 0
		expect.truthy(BotBrain.apeWins(margin - disc, nil), "no set: bar = margin - discount")
		expect.truthy(not BotBrain.apeWins(margin - disc - 1e-6, nil), "no set: just under loses")
		-- a full-quality, unblocked ape over an unblocked pin set (SetValue 1.0) wins at the defaults ...
		local pin = Config.Bot.SetValue.outside
		expect.truthy(
			BotBrain.apeWins(BotBrain.apeValue(1, 0), pin),
			"unblocked ape beats an unblocked pin set"
		)
		-- ... and loses to a middle set (1.2), and to a pin set when it has a blocker more
		expect.truthy(
			not BotBrain.apeWins(BotBrain.apeValue(1, 0), Config.Bot.SetValue.middle),
			"middle set kept"
		)
		expect.truthy(
			not BotBrain.apeWins(BotBrain.apeValue(1, 1), pin),
			"a blocked ape loses to an open set"
		)
		-- mutation: without the extra-touch discount the same borderline ape is lost (the discount is what pays it)
		Tune.withOverrides({ ["Bot.ApeTouchDiscount"] = 0 }, function()
			expect.truthy(not BotBrain.apeWins(BotBrain.apeValue(1, 0), pin), "mutation: no discount, no ape")
		end)
	end)

	test(
		"A-148: apeWindow = the first grid time within ApeNetDist of the net on our side, at a reachable height",
		function()
			local dist = Tune.get("Bot.ApeNetDist")
			expect.equal(dist, 12, "A-148 default")
			for _, side in { -1, 1 } do
				local tr = line(side, 1, 1.0)
				local t = BotBrain.apeWindow(tr, 0, 2, side) :: number
				expect.truthy(t ~= nil, `side {side}: a pass to 1 stud off the net has a window`)
				local x = Trajectory.positionAt(tr, t).X
				expect.truthy(
					x * side >= 0 and math.abs(x) <= dist,
					`side {side}: inside at the window ({x})`
				)
				local before = Trajectory.positionAt(tr, t - BotBrain.ATTACK_STEP).X
				expect.truthy(math.abs(before) > dist, `side {side}: outside one step before ({before})`)
				-- a deep pass (stops short at 15 studs): none
				expect.equal(
					BotBrain.apeWindow(line(side, 15, 1.0), 0, 1.0, side),
					nil,
					`side {side}: deep pass`
				)
				-- the other team's ball (over their court the whole time): none
				expect.equal(
					BotBrain.apeWindow(line(-side, 1, 1.0), 0, 1.0, side),
					nil,
					`side {side}: their court`
				)
				-- a low pass (under the lowest spike contact the whole way): none; just over it: the same window as high
				local low = BotBrain.lowestSpikeContactY()
				expect.equal(
					BotBrain.apeWindow(line(side, 1, 1.0, low - 0.05), 0, 2, side),
					nil,
					`side {side}: low`
				)
				expect.near(
					BotBrain.apeWindow(line(side, 1, 1.0, low + 0.05), 0, 2, side) :: number,
					t,
					1e-9,
					`side {side}: just over the floor`
				)
				-- mutation: the T-147 step 1 window opens on the low pass (any height, within 6 studs)
				BotBrain._apeOldWindowForTests = true
				local oldLow = BotBrain.apeWindow(line(side, 1, 1.0, low - 0.05), 0, 2, side)
				BotBrain._apeOldWindowForTests = false
				expect.truthy(oldLow ~= nil, `side {side}: mutation (old window) opens on the low pass`)
			end
			-- a wider window starts earlier
			local tr = line(-1, 1, 1.0)
			local wide: number? = nil
			Tune.withOverrides({ ["Bot.ApeNetDist"] = dist + 4 }, function()
				wide = BotBrain.apeWindow(tr, 0, 2, -1)
			end)
			expect.truthy(
				(wide :: number) < (BotBrain.apeWindow(tr, 0, 2, -1) :: number),
				"wider window is earlier"
			)
		end
	)

	test(
		"A-148: lowestSpikeContactY is the attack planner's floor (a hanging ball 0.05 over: a plan; under: none)",
		function()
			local low = BotBrain.lowestSpikeContactY()
			expect.truthy(low > BotBrain.STANDING_Y + Config.Spike.HandUp, `over the standing hand ({low})`)
			local side = -1
			local facing = BotBrain.netFacing(side)
			local function anyPlan(y: number): boolean
				local ball = Vector3.new(side * 6, y, 0)
				local tr = Trajectory.new(ball, Vector3.zero, 0, nil, 1e-6, 0)
				local b: BotBrain.BotView = {
					id = 1,
					team = "A",
					side = side,
					pos = Vector3.new(side * 6 - facing.X * Config.Spike.HandForward, BotBrain.STANDING_Y, 0),
					facing = facing,
					airborne = false,
					busy = false,
					stamina = 100,
					role = "outside",
					slot = 4,
					position = 4,
				}
				for _, running in { false, true } do
					if BotBrain.planAttack(b, tr, 0, 3, facing, running, false) then
						return true
					end
				end
				return false
			end
			expect.truthy(anyPlan(low + 0.05), "0.05 over the floor: a plan")
			expect.truthy(not anyPlan(low - 0.05), "0.05 under the floor: no plan")
		end
	)

	local A148_ROW =
		"A-148: live-style passes (landing 5-6 off the net) are aped; contacts within ApeNetDist; old window: none"
	local function a148Row()
		local cs = capture()
		local dist = Tune.get("Bot.ApeNetDist")
		local low = BotBrain.lowestSpikeContactY()
		local live, oldNone = 0, 0
		for i, c in cs do
			local on = plan(c, c.w, { ["Bot.Ape"] = 1 })
			local t = on[c.ape]
			if t and t.ape then
				local contact = Trajectory.positionAt(c.w.traj, t.contactAt :: number)
				expect.truthy(math.abs(contact.X) <= dist + 1e-6, `{i}: contact {contact} within {dist}`)
				expect.truthy(contact.Y >= low - 1e-6, `{i}: contact {contact} reachable ({low})`)
			end
			local off = landOff(c)
			-- T-153: a near-net dig (touched within the old 6-stud window, moving along the net) is not a live-style
			-- pass; the old window opens on its touch, so it is left out of the mutation count
			-- A-188 (Bot.CallPrevOwner 1 moved the match): a dig touched 6.05 off the net that lands 5.84 off is the same
			-- near-net dig 0.05 past the edge (it moves 0.2 studs toward the net; the other live-style passes 9+), so a
			-- live-style pass must also travel >= 2 studs toward the net
			local from = math.abs(Trajectory.positionAt(c.w.traj, c.w.now).X)
			if off >= 5 and off <= 6 and from > 6 and from - off >= 2 then
				live += 1
				-- mutation: the T-147 step 1 window plans no ape on a live-style pass
				BotBrain._apeOldWindowForTests = true
				local ok, res = pcall(plan, c, c.w, { ["Bot.Ape"] = 1 })
				BotBrain._apeOldWindowForTests = false
				if not ok then
					error(res, 0)
				end
				if apeOf(res) == nil then
					oldNone += 1
				end
			end
		end
		expect.truthy(live > 0, `live-style passes aped: {live} of {#cs}`)
		expect.equal(oldNone, live, "mutation: the old window apes none of them")
	end
	test(A148_ROW, a148Row, { slow = true })
	-- T-253 B report slice 4: the row on today's jump (no pin; 825e222e, Dec 8): 7 captured apes, 3 live-style passes, all 3
	-- not aped by the old window (pinned: 9 / 4 / 4). Mutant (by hand, Dec 8): the old window for the capture too (a fresh
	-- match at BotBrain._apeOldWindowForTests) fails "live-style passes aped" (0 of 1).
	test(`{A148_ROW} (today's jump)`, a148Row, { slow = true })

	test("T-147: captured apes re-plan the same ape at Bot.Ape 1; Bot.Ape 0 sets", function()
		local cs = capture()
		expect.truthy(#cs > 0, "the flag-1 match aped at least once")
		for i, c in cs do
			if i > 4 then
				break
			end
			local on = plan(c, c.w, { ["Bot.Ape"] = 1 })
			expect.equal(apeOf(on), c.ape, `{i}: same ape bot`)
			local t = on[c.ape]
			expect.equal(t.kind, "attack", `{i}: ape is an attack task`)
			expect.equal(t.pressKind, "Spike", `{i}: ape presses Spike`)
			expect.truthy(not hasSet(on), `{i}: no set planned beside the ape`)
			local off = plan(c, c.w, { ["Bot.Ape"] = 0 })
			expect.equal(apeOf(off), nil, `{i}: Bot.Ape 0 has no ape`)
			expect.truthy(hasSet(off), `{i}: Bot.Ape 0 plans the set`)
		end
	end, { slow = true })

	test(
		"T-147: the margin is respected (the decision is apeWins' bar), a deeper pass and a human never ape",
		function()
			local cs = capture()
			expect.truthy(#cs > 0, "the flag-1 match aped at least once")
			local wins = BotBrain.apeWins
			for i, c in cs do
				if i > 4 then
					break
				end
				-- a large margin: the plan apes exactly when apeWins' bar (with that margin) is met
				local seen: { apeV: number, setV: number? }? = nil
				BotBrain.apeWins = function(apeV: number, setV: number?): boolean
					seen = { apeV = apeV, setV = setV }
					return wins(apeV, setV)
				end
				local ok, err = pcall(function()
					local tasks = plan(c, c.w, { ["Bot.Ape"] = 1, ["Bot.ApeMargin"] = 1 })
					local s = seen :: any
					expect.truthy(s ~= nil, `{i}: apeWins asked`)
					local bar = (s.setV or 0) - Tune.get("Bot.ApeTouchDiscount") + 1
					expect.equal(
						apeOf(tasks) ~= nil,
						s.apeV >= bar,
						`{i}: ape iff value {s.apeV} >= bar {bar}`
					)
				end)
				BotBrain.apeWins = wins
				if not ok then
					error(err, 0)
				end
				-- the same pass moved to land 14 studs off the net (every contact past ApeNetDist 12): no ape, the set is planned
				local deep = plan(c, deeper(c, 14 - landOff(c)), { ["Bot.Ape"] = 1 })
				expect.equal(apeOf(deep), nil, `{i}: deeper pass not aped`)
				-- the ape bot made human: it is never the ape (another bot may be)
				local w = deepCopy(c.w) :: BotBrain.World
				viewOf(w, c.ape).human = true
				local h = plan(c, w, { ["Bot.Ape"] = 1 })
				expect.truthy(apeOf(h) ~= c.ape, `{i}: a human is never the ape`)
			end
		end,
		{ slow = true }
	)

	test("T-147: the defence-visibility guard passes with Bot.Ape 1", function()
		-- at Ball.TimeScale 1, as VisibleStateGuard.spec runs it (its scenes are built on that physics: tests/BallTime1)
		Tune.withOverrides({ ["Bot.Ape"] = 1, ["Ball.TimeScale"] = 1 }, function()
			expect.equal(VisibleStateGuard.check(), nil)
		end)
	end)
	-- T-253 B report slice 2: the row above keeps its RunPreSlow pin (on TimeScale 1 with the slowed run-up the outside
	-- scene stops blocking at d 0, a precondition: tests/VisibleStateGuard.spec's "(slowed run-up)" twins). Its twin runs
	-- the guard with Bot.Ape 1 on today's ball and run-up, where VisibleStateGuard's own twins pass (Dec 8, 825e222e).
	-- Mutant: the same twin with the R-066-class oracle (team B's goalAt reads the hitter's hidden contactAt) must fail.
	test("T-147: the defence-visibility guard passes with Bot.Ape 1 (slowed run-up)", function()
		expect.equal(Tune.get("Bot.ChargeSlowRun"), 1)
		Tune.withOverrides({ ["Bot.Ape"] = 1 }, function()
			expect.equal(VisibleStateGuard.check(), nil)
			local assign = BotBrain.assign
			BotBrain.assign = function(w: any, team: any, ...: any): any
				local tasks = assign(w, team, ...)
				local hidden = w.prev and w.prev[2]
				if team == "B" and hidden and hidden.contactAt then
					for _, t in tasks do
						if t.goalAt then
							t.goalAt += hidden.contactAt * 1e-3
						end
					end
				end
				return tasks
			end :: any
			local ok, why = pcall(VisibleStateGuard.check)
			BotBrain.assign = assign
			expect.truthy(ok and why ~= nil, `the oracle must fail the guard with Bot.Ape 1: {why}`)
		end)
	end)

	test("T-147: Bot.Ape 0 never asks apeChoice (the old planner)", function()
		local calls = 0
		local choice = BotBrain.apeChoice
		BotBrain.apeChoice = function(...: any): any
			calls += 1
			return choice(...)
		end :: any
		local ok, err = pcall(function()
			Tune.withOverrides({ ["Bot.Ape"] = 0 }, function()
				MatchRecord.record({ fps = 60, teamSize = 6, seed = 8500, crn = true }, 4, "t")
			end)
		end)
		BotBrain.apeChoice = choice
		if not ok then
			error(err, 0)
		end
		expect.equal(calls, 0)
	end)

	test("MatchSim: a flag-1 match apes on accepted second touches, no invariant failure", function()
		capture()
		local rec = recording
		expect.equal(rec.err, nil, "no invariant failure")
		-- an accepted Spike whose team's previous accepted touch was its first (a Receive / Dig / Block-less first ball)
		local apes, spikes = 0, 0
		local lastTeam: string? = nil
		local count = 0
		for _, line in rec.lines do
			local e = MatchLog.decode(line)
			if e.ev == "rally" then
				lastTeam, count = nil, 0
			elseif e.ev == "touch" and e.accepted then
				if e.kind == "Block" then
					lastTeam, count = nil, 0 -- a block doesn't count as a team touch
				else
					if e.team == lastTeam then
						count += 1
					else
						lastTeam, count = e.team, 1
					end
					if e.kind == "Spike" then
						spikes += 1
						if count == 2 then
							apes += 1
						end
					end
				end
			end
		end
		print(
			string.format(
				"  [Ape] seed 8500 CRN, 40 rallies, Bot.Ape 1: %d second-touch spikes of %d",
				apes,
				spikes
			)
		)
		expect.truthy(apes > 0, `second-touch spikes {apes} of {spikes}`)
	end, { slow = true })

	test("A-150 step 3: Bot.ApeMaxBlockers caps the blockers an ape is charged (default 0)", function()
		expect.equal(Tune.get("Bot.ApeMaxBlockers"), 0, "A-152 default")
		local cs = capture()
		-- the planned ape task and apeChoice's audited pick for world `c` at cap `cap` (nil = the default)
		local function audited(c: Captured, cap: number?): (number?, { [string]: any })
			local w = deepCopy(c.w) :: BotBrain.World
			local audit: { [string]: any } = {}
			w.setAudit = audit
			local tasks: { [number]: Task } = {}
			local over = { ["Bot.Ape"] = 1, ["Bot.ApeMaxBlockers"] = cap or Tune.get("Bot.ApeMaxBlockers") }
			Tune.withOverrides(over, function()
				tasks = BotBrain.assign(w, c.team, never) -- not plan(): its deep copy would hide the audit
			end)
			return apeOf(tasks), audit
		end
		local blocked, dropped, swapped, kept, capped = 0, 0, 0, 0, 0
		for i, c in cs do
			local _, free = audited(c, NO_CAP)
			local n = free.apeBlockers
			-- at the default cap: an ape planned only off a 0-blocker pick
			local id, a = audited(c, nil)
			if a.apeBot ~= nil then
				capped += 1
				expect.equal(a.apeBlockers, 0, `{i}: cap 0 pick charged 0 blockers`)
			end
			if id ~= nil then
				expect.equal(a.apeBot, id, `{i}: the planned ape is the audited pick`)
			end
			if n ~= nil and n > 0 then
				blocked += 1
				if a.apeBot == nil then
					dropped += 1
				else
					swapped += 1
				end
				-- cap = that pick's blockers: the same pick back
				local _, same = audited(c, n)
				expect.equal(same.apeBot, free.apeBot, `{i}: cap {n} keeps the uncapped pick`)
				expect.equal(same.apeBlockers, n, `{i}: cap {n} pick charged {n}`)
			elseif n == 0 then
				kept += 1
				expect.equal(a.apeBot, free.apeBot, `{i}: a 0-blocker pick stays at cap 0`)
			end
		end
		print(
			string.format(
				"  [Ape] A-150 cap: %d captured worlds, uncapped pick blocked %d (cap 0: %d no pick, %d a 0-blocker one), "
					.. "0-blocker kept %d, cap-0 picks %d",
				#cs,
				blocked,
				dropped,
				swapped,
				kept,
				capped
			)
		)
		expect.truthy(
			blocked > 0,
			"some captured ape picks are charged blockers (the cap has something to drop)"
		)
		-- mutation: the pre-step-3 ape (no cap) keeps a blocked pick at cap 0
		local leaked = 0
		BotBrain._apeNoCapForTests = true
		local ok, err = pcall(function()
			for _, c in cs do
				local _, a = audited(c, 0)
				if a.apeBlockers ~= nil and a.apeBlockers > 0 then
					leaked += 1
				end
			end
		end)
		BotBrain._apeNoCapForTests = false
		if not ok then
			error(err, 0)
		end
		expect.equal(leaked, blocked, "mutation: no cap leaks every blocked pick")
	end, { slow = true })

	local CAP_ROW = "A-150 step 3: a flag-1 match logs only apes within the cap (cap 0 and cap 1)"
	local function capRow(seed: number)
		-- (picks, picks over `cap`, picks at exactly `cap`) logged in `seed` CRN (pinned 8501), 40 rallies, Bot.Ape 1 at `cap`
		-- T-235 (whole-jump float): seed 8500 logs 0 picks at cap 1 now. Scan 8500-8507 (cap 1 picks / at 1; no-cap mutant
		-- over at cap 0): 0/0 45, 3/3 46, 1/1 45, 0/0 43, 1/1 46, 0/0 44, 1/1 45, 1/1 47: seed 8501 (was 8500).
		local function picks(cap: number): (number, number, number)
			local rec: any = nil
			Tune.withOverrides({ ["Bot.Ape"] = 1, ["Bot.ApeMaxBlockers"] = cap }, function()
				rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = seed, crn = true }, 40, "t")
			end)
			expect.equal(rec.err, nil, `cap {cap}: no invariant failure`)
			local n, over, at = 0, 0, 0
			for _, line in rec.lines do
				local e = MatchLog.decode(line)
				if e.ev == "setplan" and e.apeBot ~= nil then
					n += 1
					local b = tonumber(e.apeBlockers) or 0
					if b > cap then
						over += 1
					elseif b == cap then
						at += 1
					end
				end
			end
			print(
				string.format(
					"  [Ape] A-150 cap %d, seed %d CRN, 40 rallies: %d picks, %d over, %d at",
					cap,
					seed,
					n,
					over,
					at
				)
			)
			return n, over, at
		end
		-- the default cap 0: 0-blocker apes are ~1 % of attacks (A-150 table), so this match may log none; none blocked
		local _, over0 = picks(Tune.get("Bot.ApeMaxBlockers"))
		expect.equal(over0, 0, "cap 0: no blocked pick")
		-- cap 1: picks are logged, none over 1, some at 1 (the cap is what keeps the 2-blocker ones out)
		local n1, over1, at1 = picks(1)
		expect.truthy(n1 > 0 and at1 > 0, `cap 1: picks {n1}, at 1: {at1}`)
		expect.equal(over1, 0, "cap 1: none over 1")
		-- mutation: no cap -> blocked picks are logged at cap 0
		BotBrain._apeNoCapForTests = true
		local ok, nM, overM = pcall(picks, 0)
		BotBrain._apeNoCapForTests = false
		if not ok then
			error(nM, 0)
		end
		expect.truthy((overM :: number) > 0, `mutation: no cap logs blocked picks at cap 0 ({overM})`)
	end
	test(CAP_ROW, function()
		capRow(8501)
	end, { slow = true })
	-- T-253 B report slice 2: the row above keeps its RunPreSlow + ReadPre254 pins. Its twin, with no pin (the slowed run-up,
	-- the A-254 read; Dec 8, 825e222e), passes on the same seed: scan 8500-8501 (cap 0 picks / over; cap 1 picks / over / at;
	-- no-cap mutant picks / over at cap 0): 8500 0/0, 2/0/2, 48/48; 8501 1/0, 3/0/2, 60/58. Its mutant is in the row (no cap
	-- logs blocked picks at cap 0).
	test(`{CAP_ROW} (slowed run-up)`, function()
		expect.equal(Tune.get("Bot.ChargeSlowRun"), 1)
		capRow(8501)
	end, { slow = true })
end
