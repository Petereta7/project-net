--!strict
-- T-136 part 2 (human 9:5x PM PST Nov 30, confirmed): the bot setter honours a player's set call.
--   * SetCall.target: the net-line point at the caller's lateral, clamped to the pins' line, at the tempo's normal
--     depth (Quick = the middle quick's, Medium / High = the pins'), never deep (the caller's own depth is ignored).
--   * SetCall.order / note: the called tempo, then the nearest feasible fall-backs; "Called X → Y" only on a fall-back.
--   * assign on worlds captured from a 6v6 match (difficulty 1), with a call in the world: the bot setter sets the
--     called tempo (or the first feasible fall-back) to the called spot: the set it presses (look + charge, from its
--     planned contact at its planned power, the server's own TouchMath.buildSet) passes the spot within 0.5 studs at
--     the tempo's time, with Bot.SetByTempo 0 (the default game) and 1.
--   * team-private / human setter / no call: the plan is the one without the call (field by field).
--   * BotBrain.trackCall: the target follows the caller sideways (the set passes the new spot within 0.5 studs), the
--     setter's spot / facing / press stay; a spot out of reach keeps the last aim; a task without a call isn't touched.
--   * BotDriver.replanTeam: a call after the pass re-plans only the caller's team on the planned ball; a new ball is
--     replan's (no plan here).

local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local BotTeam = require("../src/shared/BotTeam")
local Court = require("../src/shared/Court")
local Config = require("../src/shared/Config")
local SetCall = require("../src/shared/SetCall")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")

local SPOT_EPS = 0.5 -- T-136 row: "bot setter sets the called tempo to the called spot within 0.5 studs"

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

local function never(_: number): boolean
	return false
end

-- Field-by-field equality of two task maps (Vector3 by value; nested tables skipped).
local function sameTasks(a: { [number]: any }, b: { [number]: any }, what: string)
	for id, t in a do
		local u = b[id]
		expect.truthy(u ~= nil, `{what}: bot {id} has a task in both`)
		for k, x in t do
			if type(x) ~= "table" then
				expect.truthy(x == u[k], `{what}: bot {id} {k} {x} vs {u[k]}`)
			end
		end
	end
	for id in b do
		expect.truthy(a[id] ~= nil, `{what}: bot {id} has a task in both`)
	end
end

-- Worlds captured from one 6v6 match (seed 8402, difficulty 1) at Bot.SetByTempo `flag`: every assign call whose
-- tasks hold a bot's set (touch 2), the world deep-copied before the plan.
type Captured = { team: string, w: BotBrain.World, tasks: { [number]: BotBrain.Task }, setter: number }
-- T-225: keyed by the flag and the live set (a SetT155 row captures on the set before T-225, the others on today's);
-- T-229: and by the seed and the live spike (a SpikePre226 row captures on the spike before T-226, its twin on today's)
-- T-234: and by the charge times (a ChargePre234 row captures on 0.4 / 0.35 s, the others on 0.57 s)
local cache: { [string]: { Captured } } = {}
local function cacheKey(flag: number, seed: number): string
	return `{flag}|{seed}|{BotBrain._fixedQuickForTests}|{Tune.get("Set.MaxSpeed")}|{Tune.get(
		"Set.MaxSpeedLevel"
	)}|{Tune.get("Set.MaxSpeedMid")}|{Tune.get("Set.LiftMid")}|{Tune.get("Set.TopLook")}|{Tune.get(
		"Set.LiftTop"
	)}|{Tune.get("Set.Lift")}|{Tune.get("Set.BoxUp")}|{Tune.get("Set.BoxSize.Height")}|{Tune.get(
		"Set.BoxSize.Depth"
	)}|{Tune.get("Spike.MaxSpeed")}|{Tune.get("BallFeel.Spike.Spin")}|{Tune.get("BallFeel.Spike.Drag")}|{Tune.get(
		"Jump.FloatTime"
	)}|{Tune.get("Jump.FloatGravityCut")}|{Tune.get("Jump.RunFloatGravityCut")}|{Tune.get("Spike.ChargeTime")}|{Tune.get(
		"Set.ChargeTime"
	)}|{Tune.get("Receive.ChargeTime")}`
end
local function capture(flag: number, seed: number?): { Captured }
	local sd = seed or 8402
	local hit = cache[cacheKey(flag, sd)]
	if hit then
		return hit
	end
	local out: { Captured } = {}
	local assign = BotBrain.assign
	BotBrain.assign = function(w: any, team: any, ready: any): any
		local copy = deepCopy(w)
		local tasks = assign(w, team, ready)
		for id, t in tasks do
			if t.kind == "set" and t.pressKind == "Set" then
				table.insert(out, { team = team, w = copy, tasks = deepCopy(tasks), setter = id })
			end
		end
		return tasks
	end :: any
	local ok, err = pcall(function()
		Tune.withOverrides({ ["Bot.SetByTempo"] = flag }, function()
			MatchRecord.record({ fps = 60, teamSize = 6, seed = sd, difficulty = 1 }, 4, "t")
		end)
	end)
	BotBrain.assign = assign
	if not ok then
		error(err, 0)
	end
	cache[cacheKey(flag, sd)] = out
	return out
end

local function mineOf(w: BotBrain.World, team: string): { BotBrain.BotView }
	local out = {}
	for _, b in w.bots do
		if b.team == team then
			table.insert(out, b)
		end
	end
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

-- A copy of captured world `c` where `callerId` is a human calling `tempo` from `pos`.
local function called(c: Captured, callerId: number, pos: Vector3, tempo: string): BotBrain.World
	local w = deepCopy(c.w) :: BotBrain.World
	local v = viewOf(w, callerId)
	v.human = true
	v.pos = pos
	w.call = { caller = callerId, tempo = tempo }
	return w
end

-- The set the setter's task presses (the server's own set from the planned contact at the planned power).
local function pressedSet(w: BotBrain.World, task: BotBrain.Task): Trajectory.Trajectory
	local info = task.call :: SetCall.Info
	local aim = task.aim :: Vector3
	return TouchMath.buildSet(w.traj, info.at, aim, aim, false, info.power, task.setCharge)
end

local function missOf(w: BotBrain.World, task: BotBrain.Task): number
	local info = task.call :: SetCall.Info
	local set = pressedSet(w, task)
	local at = Trajectory.positionAt(set, info.at + (task.setFlight :: number)) -- T-140 / T-236 part B: the plan's own flight
	return (at - (task.setTarget :: Vector3)).Magnitude
end

-- A front-row attacker on the setter's team (the caller; any non-setter would do).
local function callerFor(c: Captured): BotBrain.BotView?
	for _, b in mineOf(c.w, c.team) do
		if b.id ~= c.setter and not b.airborne and not b.busy then
			return b
		end
	end
	return nil
end

local LATERALS = { -30, -14, -6, 0, 6, 14, 30 }

-- T-223: a human hitter's set is tight to the net (tests/HumanSet.spec). These rows pin T-136's call contract at the
-- tempo's own depth (a bot hitter's set), so they run with the human branch off.
local function asBotHitter(fn: () -> ())
	BotBrain._humanSetOffForTests = true
	local ok, err = pcall(fn)
	BotBrain._humanSetOffForTests = false
	if not ok then
		error(err, 0)
	end
end

-- T-136 part 2: the assign row on the set worlds captured from one 6v6 match at `seed` (4 rallies). T-229: the pinned row
-- runs seed 8402 on the spike before T-226; its live-ball twin runs a seed found on today's Config (see the twin).
-- T-236 part B: every called Quick is a full-power set that reaches the spot, so no call falls back ("Called Quick ->
-- Medium" 0; each Quick at charge 1). `fixedQuick` = the world before T-236 (BotBrain._fixedQuickForTests: the Quick a
-- fixed Set.TempoQuick flight), where Quicks still fall back: the rows that exercise SetCall.order's fall-backs run there.
local function assignRow(flag: number, seed: number, fixedQuick: boolean?)
	if fixedQuick then
		BotBrain._fixedQuickForTests = true
		local ok, err = pcall(assignRow, flag, seed)
		BotBrain._fixedQuickForTests = false
		if not ok then
			error(err, 0)
		end
		return
	end
	asBotHitter(function()
		Tune.withOverrides({ ["Bot.SetByTempo"] = flag }, function()
			local worlds = capture(flag, seed)
			expect.truthy(#worlds >= 3, `set worlds captured ({#worlds})`)
			local rows, asCalled, fellBack, none, worst, owns = 0, 0, 0, 0, 0, 0
			local quicks, quickFell, quickLow = 0, 0, 0 -- T-236 part B
			for _, c in worlds do
				local caller = callerFor(c)
				if caller == nil then
					continue
				end
				local side = BotBrain.sideSign(c.team)
				for _, tempo in SetCall.TEMPOS do
					for _, z in LATERALS do
						-- the caller anywhere along the net, standing near it or far back
						for _, depth in { 6, 22 } do
							local pos = Vector3.new(side * depth, BotBrain.STANDING_Y, z)
							local w = called(c, caller.id, pos, tempo)
							local tasks = BotBrain.assign(w, c.team, never)
							local task = tasks[c.setter]
							local mine = tasks[caller.id]
							if mine and mine.kind == "set" then
								-- the human caller moved next to the ball owns touch 2 itself (it is the role setter, or
								-- the cheapest out-of-system bidder): the bots never take a human's ball, nobody sets for it
								owns += 1
								expect.truthy(
									task == nil or task.kind ~= "set",
									"one set owner: the caller, not the bot"
								)
								expect.truthy(
									viewOf(c.w, c.setter).role ~= "setter"
										or viewOf(w, caller.id).role == "setter",
									"the caller owns the set only out of system or as the role setter"
								)
								continue
							end
							expect.truthy(task ~= nil and task.kind == "set", "the setter still sets")
							local info = task.call
							expect.truthy(info ~= nil, "the set task carries the call")
							local i = info :: SetCall.Info
							expect.equal(i.caller, caller.id, "caller")
							expect.equal(i.called, tempo, "called tempo")
							rows += 1
							local target = SetCall.target(side, pos, tempo)
							if task.setCharge == nil or i.note == SetCall.note(tempo, nil) then
								none += 1
								expect.equal(i.note, SetCall.note(tempo, nil), "no set: the note says so")
								-- no tempo reached the spot: none of the order could
								for _, t in SetCall.order(tempo) do
									expect.equal(
										BotBrain.tempoTarget(i.contact, target, t, i.power),
										nil,
										`{tempo} -> no set but {t} reaches`
									)
								end
								continue
							end
							local st = task.setTarget :: Vector3
							expect.truthy(
								math.abs(st.X - target.X) < 1e-9 and math.abs(st.Z - target.Z) < 1e-9,
								`{tempo} z {z}: target {st} vs {target}`
							)
							expect.equal(task.tempo, i.tempo, "the task's tempo is the used one")
							-- the first feasible tempo of the order: every earlier one is out of reach
							for _, t in SetCall.order(tempo) do
								if t == i.tempo then
									break
								end
								expect.equal(
									BotBrain.tempoTarget(i.contact, target, t, i.power),
									nil,
									`{tempo} fell back to {i.tempo} past a reachable {t}`
								)
							end
							if i.tempo == "Quick" then
								quicks += 1
								if (task.setCharge :: number) < 1 - 1e-9 then
									quickLow += 1
								end
							end
							if i.tempo == tempo then
								asCalled += 1
								expect.equal(i.note, nil, "no note as called")
							else
								fellBack += 1
								if tempo == "Quick" then
									quickFell += 1
								end
								expect.equal(i.note, `Called {tempo} → {i.tempo}`, "fall-back note")
							end
							local miss = missOf(w, task)
							worst = math.max(worst, miss)
							expect.truthy(
								miss <= SPOT_EPS,
								`{tempo} z {z} d {depth}: the set misses by {miss}`
							)
							-- the caller is the play's hitter: nobody else on the team has an attack this play
							for id, t in tasks do
								if t.kind == "attack" then
									expect.equal(id, caller.id, "only the caller attacks")
								end
							end
						end
					end
				end
			end
			print(
				string.format(
					"    flag %d%s: %d calls, %d as called, %d fall-backs (%d called Quick), %d no set, worst miss %.4f studs; caller owns the set %d; %d Quicks, %d under charge 1",
					flag,
					if BotBrain._fixedQuickForTests then " (fixed-flight Quick)" else "",
					rows,
					asCalled,
					fellBack,
					quickFell,
					none,
					worst,
					owns,
					quicks,
					quickLow
				)
			)
			expect.truthy(owns < rows, `the caller owns only a few ({owns} vs {rows} rows)`)
			expect.truthy(asCalled >= rows / 2, `most calls are set as called ({asCalled} / {rows})`)
			if BotBrain._fixedQuickForTests then
				expect.truthy(fellBack >= 1, `some calls fall back ({fellBack})`)
			else
				expect.equal(
					quickFell,
					0,
					"T-236: no called Quick falls back (a full-power Quick reaches the spot)"
				)
				expect.truthy(quicks >= 1, `called Quicks set ({quicks})`)
				expect.equal(quickLow, 0, "T-236: every Quick at charge 1 (none capped on these scenes)")
			end
		end)
	end)
end

return function(test)
	-- T-253 B slice 4 (A-254): scenes found on the threat read before A-254 (tests/ReadPre254: Bot.ReadTiming 0, every
	-- read at Bot.ReadCharge); live twin: the `today's read` case of the same seed (T-253 B report slice 5, below)
	test = require("./ReadPre254")(test, {
		"T-236: the fall-back path on the fixed-flight Quick world (Bot.SetByTempo 1, seed 8417, live box)",
	})
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"T-236: the fall-back path on the fixed-flight Quick world (Bot.SetByTempo 0, seed 8400, live ball)",
		"T-236: the fall-back path on the fixed-flight Quick world (Bot.SetByTempo 1, seed 8411, live ball)",
		-- slice 5: their T-229 mutants too (unpinned, the rows fail on 0 fall-backs, so the mutant's failure is vacuous)
		"T-229 mutation: SetCall.order without fall-backs fails the flag-0 assign row (fixed-flight Quick, seed 8400, live ball)",
		"T-229 mutation: SetCall.order without fall-backs fails the flag-1 assign row (fixed-flight Quick, seed 8411, live ball)",
	})
	-- T-226: rows replaying scenes / log cases / MatchSim counts found on the spike before T-226 (tests/SpikePre226)
	test = require("./SpikePre226")(test, {
		"assign (Bot.SetByTempo 1): the bot setter sets the called tempo (or the first feasible fall-back) to the called spot within 0.5 studs",
	})
	-- T-235: the flag-1 pinned row's seed-8402 calls were captured on the jump float before T-235 too (tests/JumpPre235)
	test = require("./JumpPre235")(test, {
		"assign (Bot.SetByTempo 1): the bot setter sets the called tempo (or the first feasible fall-back) to the called spot within 0.5 studs",
	})
	-- T-225: the flag-0 row keeps the set before T-225 (box + speeds; its captured scenes were built on it)
	test = require("./SetT155")(test, {
		"assign (Bot.SetByTempo 0): the bot setter sets the called tempo (or the first feasible fall-back) to the called spot within 0.5 studs",
		"T-229 mutation: SetCall.order without fall-backs fails the flag-0 assign row (pinned)",
		"T-236: the fall-back path on the fixed-flight Quick world (Bot.SetByTempo 0, seed 8402, pinned)",
	})
	test(
		"SetCall.target: the net-line point at the caller's lateral, clamped, the tempo's depth, never deep",
		function()
			local m = Court.halfWidth() - Config.Bot.PinInset
			expect.truthy(math.abs(SetCall.maxLateral() - m) < 1e-9, "the pins' line")
			local F = Config.Bot.Formations
			for _, side in { -1, 1 } do
				for _, tempo in SetCall.TEMPOS do
					local depth = if tempo == "Quick" then F.MiddleNetDistance else F.PinNetDistance
					for _, z in { -60, -m - 0.01, -m, -7.5, 0, 3.25, m, m + 0.01, 60 } do
						for _, x in { side * 1, side * 9, side * 25, side * 40 } do -- near the net .. far back
							local t = SetCall.target(side, Vector3.new(x, 3, z), tempo)
							expect.truthy(
								math.abs(t.X - side * depth) < 1e-9,
								`{side} {tempo} x {x}: depth {t.X}`
							)
							expect.truthy(
								math.abs(t.Z - math.clamp(z, -m, m)) < 1e-9,
								`{side} {tempo} z {z}: {t.Z}`
							)
							expect.truthy(t.X * side > 0, "on the caller's own side")
						end
					end
				end
			end
			expect.truthy(
				SetCall.valid("Quick") and SetCall.valid("Medium") and SetCall.valid("High"),
				"valid"
			)
			for _, bad in { "quick", "", 1, nil, "Pipe" } :: { any } do
				expect.truthy(not SetCall.valid(bad), `invalid {bad}`)
			end
		end
	)

	test("SetCall.order / note: the called tempo first, nearest feasible fall-backs slower first", function()
		local want = {
			Quick = "Quick,Medium,High",
			Medium = "Medium,High,Quick",
			High = "High,Medium,Quick",
		}
		for tempo, list in want do
			expect.equal(table.concat(SetCall.order(tempo), ","), list, tempo)
			expect.equal(SetCall.note(tempo, tempo), nil, `{tempo}: no note when set as called`)
		end
		expect.equal(SetCall.note("Quick", "Medium"), "Called Quick → Medium", "fall-back note")
		expect.equal(SetCall.note("High", nil), "Called High → no set", "no tempo reached")
	end)

	-- Mutation notes (STANDBY sweep, Coder B, Dec 5): 25 line-targeted mutants over src/shared/SetCall.luau vs the specs that
	-- require it (SetCall, SetCallRules): 20 killed, 5 survived. The two rows below kill 3: target's Y from the caller's own
	-- height, and TEMPOS shortened / reordered (the rows above loop over TEMPOS, so a shorter list only shrinks them).
	-- 2 equivalent: order()'s fall-back for an unknown tempo (`or { tempo }` -> `or {}` / `or ORDER.Medium`) is never
	-- reached, because every caller checks SetCall.valid first (BotBrain's call plan, BotService's world call).
	test("mutation: target's Y is the standing root height, whatever the caller's own height", function()
		for _, y in { -2, 0, 3, 7.5, 14 } do -- below the floor .. a jumping caller at its apex
			for _, tempo in SetCall.TEMPOS do
				local t = SetCall.target(1, Vector3.new(9, y, 4), tempo)
				expect.equal(t.Y, BotTeam.STANDING_Y, `{tempo} caller Y {y}`)
			end
		end
	end)

	test("mutation: TEMPOS is exactly Quick, Medium, High; every order is a permutation of it", function()
		expect.equal(table.concat(SetCall.TEMPOS, ","), "Quick,Medium,High", "the three tempos, slowest last")
		for _, tempo in SetCall.TEMPOS do
			expect.truthy(SetCall.valid(tempo), `{tempo} valid`)
			local sorted = table.clone(SetCall.order(tempo))
			table.sort(sorted)
			expect.equal(
				table.concat(sorted, ","),
				"High,Medium,Quick",
				`{tempo}: order holds each tempo once`
			)
		end
	end)

	for _, flag in { 0, 1 } do
		test(
			`assign (Bot.SetByTempo {flag}): the bot setter sets the called tempo (or the first feasible fall-back) to the called spot within {SPOT_EPS} studs`,
			function()
				assignRow(flag, 8402)
			end
		)
	end
	-- T-229 live twin of the flag-1 row: on the T-226 spike seed 8402's 4 rallies bring no call that falls back (168
	-- calls, all as called). Seeds 8400-8415 on today's Config: 8403 (1 fall-back of 297), 8405 (2 of 210) and 8415 (2 of
	-- 174) pass; the rest have 0 fall-backs. Seed 8405: 210 calls, 208 as called, 2 fall-backs, worst miss 0.0001.
	-- T-235 (whole-jump float): 8405 has 0 fall-backs. Re-scan 8400-8419 at flag 1: 8403 and 8413 pass: seed 8403.
	-- T-234 re-pin pass (today's Config: charge 0.57, the T-241 jump, the T-242 set / receive; hash 1cb2ec23): 8403 has 0
	-- fall-backs. Re-scan 8400-8429 at flag 1: 8400, 8401, 8402, 8411, 8414, 8420, 8425 pass (the rest 0 fall-backs); seed
	-- 8411: 252 calls, 248 as called, 4 fall-backs, 0 no set, worst miss 0.0001.
	test(
		`assign (Bot.SetByTempo 1): the bot setter sets the called tempo (or the first feasible fall-back) to the called spot within {SPOT_EPS} studs (live ball)`,
		function()
			assignRow(1, 8411)
		end,
		{ slow = true }
	)
	-- T-229 part 2 live twin of the flag-0 row (pinned to the set before T-225 by SetT155; on today's set seed 8402 brings
	-- 168 calls, all as called). Seeds 8400-8419 at flag 0 on today's Config: 8401 (4 fall-backs of 294), 8403 (2 of 336),
	-- 8411 (2 of 252) and 8412 (2 of 174) pass; the other 16 have 0 fall-backs. Seed 8401: 294 calls, 290 as called,
	-- 4 fall-backs, 0 no set, worst miss 0.0001. T-235 (whole-jump float): 8401 has 0 fall-backs. Re-scan 8400-8419 at
	-- flag 0: 8400, 8404, 8409 and 8411 pass: seed 8400.
	test(
		`assign (Bot.SetByTempo 0): the bot setter sets the called tempo (or the first feasible fall-back) to the called spot within {SPOT_EPS} studs (live ball)`,
		function()
			assignRow(0, 8400)
		end,
		{ slow = true }
	)
	-- T-236 part B: on today's Quick no call falls back, so SetCall.order's fall-backs are exercised on the world before
	-- T-236 (BotBrain._fixedQuickForTests: the Quick a fixed Set.TempoQuick flight; the whole match is recorded that way),
	-- where called Quicks still fall back to Medium (seed 8402 flag 0 on SetT155's set: 10 of 168; 8411 flag 1: 4 of 252;
	-- 8400 flag 0: 2 of 336). The row passes there; it fails there with no fall-back tempo (T-229's mutant) and fails on today's Quick
	-- with the fixed-world expectation (T-236's mutant, below).
	-- T-244 batch report, slice 5: the two live-ball cases (and their T-229 mutants) keep a HitPre244 pin. Unpinned on
	-- bfbf7249 (Dec 8) 8400 (flag 0) and 8411 (flag 1) bring 0 fall-backs, so the row fails and the mutant passes for
	-- nothing. Scan 8400-8429 on the fixed-flight world: flag 0 22 of 30 pass (8400, 8404, 8411, 8421, 8422, 8425,
	-- 8428, 8429 0 fall-backs), flag 1 26 of 30 (8405, 8411, 8414, 8419 0). Twins `live box`: flag 0 seed 8408 (378
	-- calls, 366 as called, 12 fall-backs, all called Quick, worst miss 0.0001) and flag 1 seed 8417 (336 calls, 326 as
	-- called, 10 fall-backs, worst miss 0.0001); each with its T-229 mutant (no fall-back tempo -> the row fails).
	-- T-253 B report slice 5: the flag-1 `live box` case keeps its ReadPre254 pin; its twin `today's read` runs the same
	-- seed on today's read, no pin (825e222e: 252 calls, 248 as called, 4 fall-backs, all called Quick, worst miss
	-- 0.0001), with its own T-229 mutant (no fall-back tempo -> 0 fall-backs, the row fails).
	for _, case in
		{
			{ 0, 8402, "pinned" },
			{ 0, 8400, "live ball" },
			{ 1, 8411, "live ball" },
			{ 0, 8408, "live box" },
			{ 1, 8417, "live box" },
			{ 1, 8417, "today's read" },
		}
	do
		local flag, seed, which = case[1] :: number, case[2] :: number, case[3] :: string
		test(
			`T-236: the fall-back path on the fixed-flight Quick world (Bot.SetByTempo {flag}, seed {seed}, {which})`,
			function()
				assignRow(flag, seed, true)
			end,
			{ slow = true }
		)
		test(
			-- (the pinned case keeps T-229's row name: SetT155 pins it by name)
			if which == "pinned"
				then "T-229 mutation: SetCall.order without fall-backs fails the flag-0 assign row (pinned)"
				else `T-229 mutation: SetCall.order without fall-backs fails the flag-{flag} assign row (fixed-flight Quick, seed {seed}, {which})`,
			function()
				local order = SetCall.order
				SetCall.order = function(tempo: string): { string }
					return { tempo }
				end
				local ok = pcall(assignRow, flag, seed, true)
				SetCall.order = order
				expect.equal(ok, false, `the flag-{flag} assign row fails with no fall-back tempo`)
			end,
			{ slow = true }
		)
	end
	-- T-236 part B mutant: the fixed-flight Quick (charge = what Set.TempoQuick's flight needs) run against today's rows:
	-- called Quicks fall back again, so the T-236 row fails.
	test("T-236 mutation: the fixed-flight Quick fails the assign row (live ball, seed 8411)", function()
		BotBrain._fixedQuickForTests = true
		local ok, err = pcall(function()
			-- today's expectation (no Quick falls back, every Quick at charge 1) on the fixed-flight world
			asBotHitter(function()
				Tune.withOverrides({ ["Bot.SetByTempo"] = 1 }, function()
					local fell, low = 0, 0
					for _, c in capture(1, 8411) do
						local caller = callerFor(c)
						if caller == nil then
							continue
						end
						local side = BotBrain.sideSign(c.team)
						for _, z in LATERALS do
							for _, depth in { 6, 22 } do
								local w = called(
									c,
									caller.id,
									Vector3.new(side * depth, BotBrain.STANDING_Y, z),
									"Quick"
								)
								local task = BotBrain.assign(w, c.team, never)[c.setter]
								if task and task.kind == "set" and task.call then
									if (task.call :: SetCall.Info).tempo ~= "Quick" then
										fell += 1
									elseif (task.setCharge :: number) < 1 - 1e-9 then
										low += 1
									end
								end
							end
						end
					end
					print(
						`    fixed-flight Quick: {fell} called Quicks fall back, {low} Quicks under charge 1`
					)
					expect.equal(fell + low, 0, "the T-236 rule")
				end)
			end)
		end)
		BotBrain._fixedQuickForTests = false
		expect.equal(ok, false, `the mutant fails the T-236 rule ({err})`)
	end, { slow = true })

	test("team-private / human setter / no call: the plan is the one without the call", function()
		local worlds = capture(0)
		local rows = 0
		for _, c in worlds do
			local caller = callerFor(c)
			if caller == nil then
				continue
			end
			-- no call: the captured plan (replayed)
			local w0 = deepCopy(c.w) :: BotBrain.World
			sameTasks(BotBrain.assign(w0, c.team, never), c.tasks, "no call")
			-- a call whose caller isn't on the planning team (the other team's caller id)
			local other: number? = nil
			for _, b in c.w.bots do
				if b.team ~= c.team then
					other = b.id
				end
			end
			local w1 = deepCopy(c.w) :: BotBrain.World
			w1.call = { caller = other :: number, tempo = "Quick" }
			sameTasks(BotBrain.assign(w1, c.team, never), c.tasks, "other team's caller")
			-- a human setter: the marker is his (part 1); the brain plans as without the call
			local w2 = called(c, caller.id, caller.pos, "Medium")
			viewOf(w2, c.setter).human = true
			local ref = deepCopy(c.w) :: BotBrain.World
			viewOf(ref, c.setter).human = true
			viewOf(ref, caller.id).human = true
			sameTasks(BotBrain.assign(w2, c.team, never), BotBrain.assign(ref, c.team, never), "human setter")
			-- the setter calling for itself, a malformed tempo
			local w3 = deepCopy(c.w) :: BotBrain.World
			w3.call = { caller = c.setter, tempo = "High" }
			sameTasks(BotBrain.assign(w3, c.team, never), c.tasks, "the setter's own call")
			local w4 = deepCopy(c.w) :: BotBrain.World
			w4.call = { caller = caller.id, tempo = "Pipe" }
			sameTasks(BotBrain.assign(w4, c.team, never), c.tasks, "malformed tempo")
			rows += 1
		end
		expect.truthy(rows >= 3, `rows ({rows})`)
	end)

	test(
		"trackCall: the set follows the caller sideways until the touch; spot / facing / press stay",
		function()
			asBotHitter(function()
				local worlds = capture(0)
				local rows, kept = 0, 0
				for _, c in worlds do
					local caller = callerFor(c)
					if caller == nil then
						continue
					end
					local side = BotBrain.sideSign(c.team)
					local start = Vector3.new(side * 8, BotBrain.STANDING_Y, 0)
					local w = called(c, caller.id, start, "High")
					local task = BotBrain.assign(w, c.team, never)[c.setter]
					if task.setCharge == nil or (task.call :: SetCall.Info).tempo ~= "High" then
						continue
					end
					local goal, facing, pressAt = task.goal, task.facing, task.pressAt
					expect.truthy(
						not BotBrain.trackCall(task, start + Vector3.new(-side * 9, 0, 0), side),
						"depth only"
					)
					for _, dz in { 2, 5, -4, -9 } do
						local pos = start + Vector3.new(0, 0, dz)
						local before = task.aim
						local moved = BotBrain.trackCall(task, pos, side)
						local target = SetCall.target(side, pos, "High")
						local st = task.setTarget :: Vector3
						if moved then
							rows += 1
							expect.truthy(task.aim ~= before, "re-aimed")
							expect.truthy(
								math.abs(st.Z - target.Z) < 1e-9,
								`tracks z {dz}: {st.Z} vs {target.Z}`
							)
							local miss = missOf(w, task)
							expect.truthy(miss <= SPOT_EPS, `tracked set misses by {miss}`)
						else
							kept += 1
							expect.truthy(task.aim == before, "out of reach: the last aim stays")
							expect.equal(
								BotBrain.tempoTarget(
									(task.call :: SetCall.Info).contact,
									target,
									"High",
									(task.call :: SetCall.Info).power
								),
								nil,
								"kept only when out of reach"
							)
						end
						expect.truthy(
							task.goal == goal and task.facing == facing and task.pressAt == pressAt,
							"stays"
						)
					end
					-- a plain set (no call) is never re-aimed
					local plain = table.clone(task)
					plain.call = nil
					expect.truthy(
						not BotBrain.trackCall(plain, start + Vector3.new(0, 0, 7), side),
						"no call"
					)
				end
				print(string.format("    %d re-aims, %d kept (out of reach)", rows, kept))
				expect.truthy(rows >= 6, `tracked rows ({rows})`)
			end)
		end
	)

	test(
		"BotDriver.replanTeam: the caller's team re-plans on the planned ball; a new ball is replan's",
		function()
			local c = capture(0)[1]
			local caller = callerFor(c) :: BotBrain.BotView
			local key = {}
			local worlds: { string } = {}
			local body: any = {
				pos = Vector3.zero,
				air = nil,
				dive = nil,
				chargeFrom = nil,
				passive = false,
				task = nil,
				stance = false,
			}
			local assigned: { [number]: BotBrain.Task } = {}
			local adapter: any = {
				ball = function()
					return key, "Receive", nil
				end,
				begin = function()
					error("replanTeam never begins a new ball")
				end,
				teams = function()
					return { "B", "A" }
				end,
				team = function(team: string)
					return if team == c.team then { [c.setter] = body } else {}
				end,
				world = function(team: string)
					table.insert(worlds, team)
					return called(c, caller.id, caller.pos, "Medium")
				end,
				level = function()
					return 1
				end,
				ready = never,
				planned = function() end,
				stillpoint = function() end,
				kept = function() end,
				fate = function() end,
				assigned = function(id: number, task: BotBrain.Task)
					assigned[id] = task
				end,
			}
			local st = BotDriver.newPlanState(nil)
			expect.truthy(
				not BotDriver.replanTeam(adapter, st, c.w.now, c.team),
				"not the planned ball: replan's"
			)
			st.key = key
			expect.truthy(BotDriver.replanTeam(adapter, st, c.w.now, c.team), "the planned ball")
			expect.equal(table.concat(worlds, ","), c.team, "only the caller's team planned")
			local t = assigned[c.setter]
			expect.truthy(t ~= nil and t.kind == "set" and t.call ~= nil, "the setter took the called set")
			expect.truthy(body.task == t, "applied to the body")
			expect.truthy(
				not BotDriver.replanTeam(adapter, st, c.w.now, c.team == "A" and "B" or "A"),
				"no body"
			)
		end
	)
end
