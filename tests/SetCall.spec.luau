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
	return `{flag}|{seed}|{Tune.get("Set.MaxSpeed")}|{Tune.get("Set.MaxSpeedLevel")}|{Tune.get(
		"Set.MaxSpeedMid"
	)}|{Tune.get("Set.LiftMid")}|{Tune.get("Set.Lift")}|{Tune.get("Set.BoxUp")}|{Tune.get(
		"Set.BoxSize.Height"
	)}|{Tune.get("Set.BoxSize.Depth")}|{Tune.get("Spike.MaxSpeed")}|{Tune.get("BallFeel.Spike.Spin")}|{Tune.get(
		"BallFeel.Spike.Drag"
	)}|{Tune.get("Jump.FloatTime")}|{Tune.get("Jump.FloatGravityCut")}|{Tune.get("Jump.RunFloatGravityCut")}|{Tune.get(
		"Spike.ChargeTime"
	)}|{Tune.get("Set.ChargeTime")}|{Tune.get("Receive.ChargeTime")}`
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
	local at = Trajectory.positionAt(set, info.at + TouchMath.setTempoTime(info.tempo)) -- T-140: ball time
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
local function assignRow(flag: number, seed: number)
	asBotHitter(function()
		Tune.withOverrides({ ["Bot.SetByTempo"] = flag }, function()
			local worlds = capture(flag, seed)
			expect.truthy(#worlds >= 3, `set worlds captured ({#worlds})`)
			local rows, asCalled, fellBack, none, worst, owns = 0, 0, 0, 0, 0, 0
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
							if i.tempo == tempo then
								asCalled += 1
								expect.equal(i.note, nil, "no note as called")
							else
								fellBack += 1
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
					"    flag %d: %d calls, %d as called, %d fall-backs, %d no set, worst miss %.4f studs; caller owns the set %d",
					flag,
					rows,
					asCalled,
					fellBack,
					none,
					worst,
					owns
				)
			)
			expect.truthy(owns < rows, `the caller owns only a few ({owns} vs {rows} rows)`)
			expect.truthy(asCalled >= rows / 2, `most calls are set as called ({asCalled} / {rows})`)
			expect.truthy(fellBack >= 1, `some calls fall back ({fellBack})`)
		end)
	end)
end

return function(test)
	-- T-234: scenes found on the charge times before T-234 (0.4 / 0.35 s); live twins on 0.57 s owed (tests/ChargePre234)
	test = require("./ChargePre234")(test, {
		"assign (Bot.SetByTempo 1): the bot setter sets the called tempo (or the first feasible fall-back) to the called spot within 0.5 studs (live ball)",
	})
	-- T-226: rows replaying scenes / log cases / MatchSim counts found on the spike before T-226 (tests/SpikePre226)
	test = require("./SpikePre226")(test, {
		"assign (Bot.SetByTempo 1): the bot setter sets the called tempo (or the first feasible fall-back) to the called spot within 0.5 studs",
	})
	-- T-235: the flag-1 pinned row's seed-8402 calls were captured on the jump float before T-235 too (tests/JumpPre235)
	test = require("./JumpPre235")(test, {
		"assign (Bot.SetByTempo 1): the bot setter sets the called tempo (or the first feasible fall-back) to the called spot within 0.5 studs",
	})
	-- T-242: scenes found on the ball before T-242 (one set speed above level, one receive apex); live twins with T-234's re-pin pass (tests/SetPre242)
	test = require("./SetPre242")(test, {
		"assign (Bot.SetByTempo 1): the bot setter sets the called tempo (or the first feasible fall-back) to the called spot within 0.5 studs (live ball)",
	})
	-- T-225: the flag-0 row keeps the set before T-225 (box + speeds; its captured scenes were built on it)
	test = require("./SetT155")(test, {
		"assign (Bot.SetByTempo 0): the bot setter sets the called tempo (or the first feasible fall-back) to the called spot within 0.5 studs",
		"T-229 mutation: SetCall.order without fall-backs fails the flag-0 assign row (pinned)",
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
	test(
		`assign (Bot.SetByTempo 1): the bot setter sets the called tempo (or the first feasible fall-back) to the called spot within {SPOT_EPS} studs (live ball)`,
		function()
			assignRow(1, 8403)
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
	-- T-229 part 2 mutant: the same no-fall-back SetCall.order on the flag-0 row, pinned scene and live twin.
	for _, which in { "pinned", "live ball" } do
		test(
			`T-229 mutation: SetCall.order without fall-backs fails the flag-0 assign row ({which})`,
			function()
				local order = SetCall.order
				SetCall.order = function(tempo: string): { string }
					return { tempo }
				end
				local ok = pcall(assignRow, 0, if which == "live ball" then 8400 else 8402)
				SetCall.order = order
				expect.equal(ok, false, "the flag-0 assign row fails with no fall-back tempo")
			end,
			{ slow = true }
		)
	end
	-- T-229 mutant: SetCall.order without fall-backs (only the called tempo) -> no call falls back, the twin fails.
	test(
		"T-229 mutation: SetCall.order without fall-backs fails the flag-1 assign row (live ball)",
		function()
			local order = SetCall.order
			SetCall.order = function(tempo: string): { string }
				return { tempo }
			end
			local ok = pcall(assignRow, 1, 8403)
			SetCall.order = order
			expect.equal(ok, false, "the flag-1 assign row fails with no fall-back tempo")
		end,
		{ slow = true }
	)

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
