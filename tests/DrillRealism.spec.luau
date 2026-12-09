--!strict
-- T-108 part 3c (A-087 items 1-2): class-forced drills and the realism guard.
--   * Paired.newcombe vs A-087's hand values (40 / 100 vs 50 / 100 -> [-23.2, +3.7]; 176 / 200 vs 184 / 200 ->
--     [-10.0, +2.0] points) and Wilson edge rows;
--   * DrillRealism.verdicts: a 40 % vs 92 % kill table refuses (with the *Cell variant also at 40 %: comparing the drill
--     to its own cell variant would pass it), 88 % vs 92 % at n 200 / 200 passes, a class with n 60 is unguarded, only
--     the forced runs count (classDenied runs are reported, not compared);
--   * DrillRealism.gate: missing / stale / old-version cache refuses, a "refuse" verdict refuses, "pass" passes, an
--     "unguarded" verdict / tip / a *Cell drill needs the run file's "unguarded" list; BotTune.validate's key;
--   * the drills: GUARDED + UNGUARDED = every attack drill; class drills carry inClass, cell drills don't;
--   * (slow) a class drill whose class is shut plays on and scores (classDenied, not void);
--   * (slow) the guard's mechanics at a small size (4 matches x 4 rallies, n 42): a forced drill run's own events give
--     the same class and outcome through Drills.situations as the drill's result; a verdict per guarded drill with the
--     match n by class; the cache key round-trip.
--   Mutation (checked by hand, STATUS): the verdict compared against the *Cell runs instead of the matches -> the 92 / 40
--   row passes (fails here); classDenied scored as void -> the class-shut row fails.

local BallSim = require("../src/shared/BallSim")
local BotTeam = require("../src/shared/BotTeam")
local BotTune = require("./BotTune")
local DrillRealism = require("./DrillRealism")
local Drills = require("./Drills")
local MatchLog = require("../src/shared/MatchLog")
local MatchSim = require("./MatchSim")
local Paired = require("./Paired")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local function runs(n: number, kills: number, extra: { [string]: any }?): { DrillRealism.Run }
	local out = {}
	for i = 1, n do
		local r: { [string]: any } = { outcome = if i <= kills then "kill" else "dug", forced = true }
		for k, v in extra or {} do
			r[k] = v
		end
		table.insert(out, r :: any)
	end
	return out
end

local function sits(
	shot: string,
	n: number,
	kills: number,
	extra: { [string]: any }?
): { DrillRealism.Situation }
	local out = {}
	for i = 1, n do
		-- (the drill's own situation unless `extra` says otherwise: first ball, a perfect pass, pin rotation 2)
		local sit: { [string]: any } = {
			shot = shot,
			outcome = if i <= kills then "kill" else "dug",
			team = "A",
			firstBall = true,
			pass = 1,
			rotation = 2,
		}
		for k, v in extra or {} do
			sit[k] = v
		end
		table.insert(out, sit :: any)
	end
	return out
end

local function concat(...: { any }): { any }
	local out = {}
	for _, l in { ... } do
		for _, v in l do
			table.insert(out, v)
		end
	end
	return out
end

local function passCache(fp: string, verdict: string?): { [string]: any }
	local v = {}
	for _, name in Drills.GUARDED do
		v[name] = { verdict = verdict or "pass", reason = "row" }
	end
	return { version = DrillRealism.VERSION, fingerprint = fp, verdicts = v }
end

return function(test)
	-- T-253 B slice 5 (Bot.ChargeSlowRun 1): scenes found on the old run-up (a running bot sprinting through its
	-- charge, RUNUP of run-up; tests/RunPreSlow): the slowed run-up takes off earlier and slower and lands shorter,
	-- so these seeds / scenes play differently. Live twin: the `(slowed run-up)` row (T-253 B report slice 3).
	test = require("./RunPreSlow")(test, {
		"realism mechanics at a small size: same classifier both ways, verdict table, cache key",
	})
	-- A-225 (was pinned to ReceivePre227 + BallTime1: no guarded drill had a pin first ball on today's Config): the
	-- class-shut and mechanics rows run the live Config, the drills gated at Drills.SIDE_Z (the first-ball swap).
	test("Paired.newcombe matches A-087's hand values; Wilson edges", function()
		local d, lo, hi = Paired.newcombe(40, 100, 50, 100)
		expect.near(d * 100, -10, 1e-9, "difference")
		expect.near(lo * 100, -23.2, 0.05, "40 / 100 vs 50 / 100 lo")
		expect.near(hi * 100, 3.7, 0.05, "40 / 100 vs 50 / 100 hi")
		local _, lo2, hi2 = Paired.newcombe(176, 200, 184, 200)
		expect.near(lo2 * 100, -10.0, 0.05, "176 / 200 vs 184 / 200 lo")
		expect.near(hi2 * 100, 2.0, 0.05, "176 / 200 vs 184 / 200 hi")
		local l0, u0 = Paired.wilson(0, 50)
		expect.equal(l0, 0, "0 / n: lo 0")
		expect.truthy(u0 > 0 and u0 < 0.1, "0 / 50: hi > 0")
		local l1, u1 = Paired.wilson(50, 50)
		expect.equal(u1, 1, "n / n: hi 1")
		expect.near(l1, 1 - u0, 1e-12, "symmetric")
		expect.truthy(not pcall(Paired.wilson, 3, 2), "x > n refused")
	end)

	test(
		"verdicts: 40 % vs 92 % refuses (cell variant at 40 % too), 88 vs 92 at 200 / 200 passes, n 60 unguarded",
		function()
			-- refuse: the drill's kill rate is 40 %, the matches' 92 %; the *Cell variant also plays 40 %
			local v = DrillRealism.verdicts(sits("pinLine", 200, 184), {
				pinLine = runs(200, 80),
				pinLineCell = runs(200, 80),
			})
			expect.equal(v.pinLine.verdict, "refuse", v.pinLine.reason)
			expect.truthy(string.find(v.pinLine.reason, "kill", 1, true) ~= nil, "the kill row is named")
			expect.near(
				v.pinLine.rows[1].cell :: number,
				0.4,
				1e-12,
				"the cell variant is shown, not compared"
			)
			-- pass: 176 / 200 vs 184 / 200, CI [-10.0, +2.0] reaches +-5
			local p = DrillRealism.verdicts(sits("pinCross", 200, 184), { pinCross = runs(200, 176) })
			expect.equal(p.pinCross.verdict, "pass", p.pinCross.reason)
			expect.near(p.pinCross.rows[1].diff, -4, 1e-9, "point difference")
			-- too rare
			local u = DrillRealism.verdicts(sits("deepCorner", 60, 30), { deepCorner = runs(200, 100) })
			expect.equal(u.deepCorner.verdict, "unguarded", "n 60")
			expect.equal(u.deepCorner.nMatch, 60, "match n")
			-- other classes' situations don't count; no drill runs at all = refuse (with enough situations)
			local mixed =
				DrillRealism.verdicts(concat(sits("pinLine", 150, 100), sits("pinCross", 30, 3)), {})
			expect.equal(mixed.pinLine.nMatch, 150, "pinLine n")
			expect.equal(mixed.pinLine.verdict, "refuse", "no forced runs")
			expect.equal(mixed.pinCross.verdict, "unguarded", "pinCross n 30")
		end
	)

	test(
		"situations: first ball / pass quality / rotation tags on a hand-made stream (A-090 item 1)",
		function()
			local function touch(team: string, kind: string, contact: Vector3, v0: Vector3, serve: boolean?)
				return {
					ev = "touch",
					team = team,
					kind = kind,
					accepted = true,
					serve = serve,
					contact = { contact.X, contact.Y, contact.Z },
					v0 = { v0.X, v0.Y, v0.Z },
				}
			end
			local function pass(team: string, off: number): { [string]: any }
				local side = if team == "A" then -1 else 1
				local from = Vector3.new(side * 40, 5.6, 5)
				local t = BotTeam.setterTarget(side)
				local g, k = BallSim.feelFor("Receive")
				local v0 = BallSim.solveLaunch(from, Vector3.new(t.X, 6, t.Z + off), 1.3, g, k)
				return touch(team, "Receive", from, v0)
			end
			local function spike(team: string): { [string]: any }
				local side = if team == "A" then -1 else 1
				local contact = Vector3.new(side * 7, 16.5, 25)
				local path =
					TouchMath.buildSpikeTo(contact, Drills.shotTarget("pinLine", team, 1, 0.5, 0.5), 1, side)
				return touch(team, "Spike", contact, (path :: any).v0)
			end
			local function serve(team: string): { [string]: any }
				local side = if team == "A" then -1 else 1
				return touch(
					team,
					"Serve",
					Vector3.new(side * 62, 5.25, 0),
					Vector3.new(-side * 60, 30, 0),
					true
				)
			end
			local evs: { any } = {
				-- rally 1: B serves, A (rotation 1) passes well and attacks: first ball; B digs and attacks: not; A digs
				-- and kills it -> side-out, A rotates to 2
				{ ev = "rally", serving = "B" },
				serve("B"),
				pass("A", 0),
				spike("A"),
				pass("B", 0),
				spike("B"),
				pass("A", 0),
				spike("A"),
				{ ev = "point", team = "A" },
				{ ev = "rotation", team = "A", server = 2 },
				-- rally 2: A serves, B (rotation 1) passes 8 studs off (quality 0.6) and attacks; B wins, rotates to 2
				{ ev = "rally", serving = "A" },
				serve("A"),
				pass("B", 8),
				spike("B"),
				{ ev = "point", team = "B" },
				{ ev = "rotation", team = "B", server = 2 },
				-- rally 3: B serves, A (rotation 2, a pin rotation) passes well: the drills' own situation
				{ ev = "rally", serving = "B" },
				serve("B"),
				pass("A", 0.5),
				spike("A"),
				{ ev = "point", team = "A" },
				-- a drill stream's rally: no rotation is logged
				{ ev = "rally", serving = "B", drill = 7 },
				pass("A", 0),
				spike("A"),
				{ ev = "point", team = "A" },
			}
			local got = Drills.situations(evs)
			expect.equal(#got, 6, "six pin attacks")
			local want = {
				{ "A", true, 1, false },
				{ "B", false, nil, false },
				{ "A", false, nil, false },
				{ "B", true, 1, false }, -- a bad pass
				{ "A", true, 2, true },
				{ "A", true, nil, false }, -- a drill stream: first ball, no rotation
			}
			for i, w in want do
				local g = got[i]
				expect.equal(g.shot, "pinLine", `#{i} class`)
				expect.equal(g.team, w[1], `#{i} team`)
				expect.equal(g.firstBall, w[2], `#{i} first ball`)
				expect.equal(g.rotation, w[3], `#{i} rotation`)
				expect.equal(DrillRealism.inSituation(g), w[4], `#{i} the drills' situation`)
				expect.equal(g.pass ~= nil, w[2], `#{i} pass quality iff first ball`)
			end
			expect.truthy((got[1].pass :: number) > 0.95, "a pass to the setter target")
			expect.near(got[4].pass :: number, 1 - 8 / Drills.PASS_SCALE, 0.02, "8 studs off")
			expect.truthy((got[5].pass :: number) >= DrillRealism.PASS_MIN, "0.5 studs off is good")
		end
	)

	test(
		"verdicts compare the filtered situations; the unfiltered table is report only (A-090 item 1)",
		function()
			-- the drill plays 40 % kills; the drills' own situation in the matches plays 40 % too, but every other pin-line
			-- attack (second balls, bad passes, other rotations) is a kill -> the unfiltered table would refuse it
			local situations = concat(
				sits("pinLine", 120, 48),
				sits("pinLine", 100, 100, { firstBall = false, pass = nil, rotation = nil }),
				sits("pinLine", 100, 100, { pass = 0.6 }),
				sits("pinLine", 100, 100, { rotation = 1 })
			)
			local v = DrillRealism.verdicts(situations, { pinLine = runs(200, 80) })
			expect.equal(v.pinLine.verdict, "pass", v.pinLine.reason)
			expect.equal(v.pinLine.nMatch, 120, "filtered n")
			expect.equal(v.pinLine.nMatchAll, 420, "all n")
			expect.near(v.pinLine.rows[1].match, 0.4, 1e-12, "filtered kill rate")
			expect.near(v.pinLine.allRows[1].match, 348 / 420, 1e-12, "unfiltered kill rate (report)")
			expect.truthy(v.pinLine.allRows[1].hi < -5, "the unfiltered table alone would refuse")
			-- under MIN_SITUATIONS filtered = unguarded, however many unfiltered
			local few = DrillRealism.verdicts(
				concat(sits("pinCross", 99, 40), sits("pinCross", 500, 200, { rotation = 4 })),
				{ pinCross = runs(200, 80) }
			)
			expect.equal(few.pinCross.verdict, "unguarded", "99 filtered")
			expect.equal(few.pinCross.nMatch, 99, "filtered n")
			local lines = table.concat(DrillRealism.lines(v), "|")
			expect.truthy(string.find(lines, "filtered kill", 1, true) ~= nil, "filtered table printed")
			expect.truthy(string.find(lines, "all      kill", 1, true) ~= nil, "unfiltered table printed")
		end
	)

	test("verdicts count only the forced runs; classDenied runs are reported", function()
		local list = concat(
			runs(100, 50),
			runs(40, 40, { forced = false, classDenied = true }), -- all kills, must not count
			runs(10, 10, { forced = false, outcome = "void" })
		)
		local v = DrillRealism.verdicts(sits("pinLine", 100, 50), { pinLine = list :: any })
		expect.equal(v.pinLine.nDrill, 100, "forced runs only")
		expect.equal(v.pinLine.denied, 40, "classDenied counted")
		expect.equal(v.pinLine.runs, 150, "every run")
		expect.near(v.pinLine.rows[1].drill, 0.5, 1e-12, "kill rate of the forced runs")
		expect.equal(v.pinLine.verdict, "pass", "50 vs 50")
		expect.truthy(#DrillRealism.lines(v) > 0, "report lines")
	end)

	test(
		"gate: missing / stale / old cache and refuse verdicts refuse; unguarded drills need listing",
		function()
			local fp = "abc123"
			local guarded = { "pinLine", "pinCross" }
			expect.equal(DrillRealism.gate(guarded, {}, passCache(fp), fp), nil, "fresh pass")
			expect.truthy(DrillRealism.gate(guarded, {}, nil, fp) ~= nil, "missing cache")
			expect.truthy(DrillRealism.gate(guarded, {}, passCache("old"), fp) ~= nil, "stale fingerprint")
			expect.truthy(
				DrillRealism.gate(guarded, {}, passCache(fp), nil) ~= nil,
				"no fingerprint (git failed)"
			)
			local old = passCache(fp)
			old.version = DrillRealism.VERSION + 1
			expect.truthy(DrillRealism.gate(guarded, {}, old, fp) ~= nil, "other cache version")
			expect.truthy(
				DrillRealism.gate(guarded, { "pinLine" }, passCache(fp, "refuse"), fp) ~= nil,
				"refuse can't be listed away"
			)
			expect.truthy(
				DrillRealism.gate(guarded, {}, passCache(fp, "unguarded"), fp) ~= nil,
				"too rare, not listed"
			)
			expect.equal(
				DrillRealism.gate(guarded, guarded, passCache(fp, "unguarded"), fp),
				nil,
				"too rare, listed"
			)
			local partial = passCache(fp)
			partial.verdicts.pinCross = nil
			expect.truthy(DrillRealism.gate(guarded, {}, partial, fp) ~= nil, "no verdict for a drill")
			-- statically unguarded: tip and the *Cell drills
			for _, name in { "tip", "pinLineCell", "pinCrossCell", "deepCornerCell" } do
				expect.truthy(DrillRealism.gate({ name }, {}, nil, nil) ~= nil, `{name} unlisted`)
				expect.equal(
					DrillRealism.gate({ name }, { name }, nil, nil),
					nil,
					`{name} listed (no cache needed)`
				)
			end
			-- non-attack drills have no guard
			expect.equal(
				DrillRealism.gate({ "receive", "outOfSystem" }, {}, nil, nil),
				nil,
				"receive / outOfSystem"
			)
		end
	)

	test("BotTune.validate: the unguarded list", function()
		local function run(extra: { [string]: any }): { [string]: any }
			local r: { [string]: any } = {
				name = "t",
				seed = 1,
				params = { "Bot.AimTemperature" },
				drills = { pinLineCell = 1, receive = 1 },
				perDrill = 2,
				heldOut = 2,
				generations = 1,
			}
			for k, v in extra do
				r[k] = v
			end
			return r
		end
		local ok = BotTune.validate(run({}))
		expect.truthy(ok ~= nil and #ok.unguarded == 0, "default empty")
		local listed = BotTune.validate(run({ unguarded = { "pinLineCell" } }))
		expect.truthy(listed ~= nil and listed.unguarded[1] == "pinLineCell", "listed")
		local _, a = BotTune.validate(run({ unguarded = { "pinLine" } }))
		expect.truthy(a ~= nil, "not one of the run's drills")
		local _, b = BotTune.validate(run({ unguarded = { "receive" } }))
		expect.truthy(b ~= nil, "not an attack drill")
		local _, c = BotTune.validate(run({ unguarded = { "pinLineCell", "pinLineCell" } }))
		expect.truthy(c ~= nil, "twice")
		local _, d = BotTune.validate(run({ unguarded = "pinLineCell" }))
		expect.truthy(d ~= nil, "not a list")
	end)

	test(
		"drills: GUARDED + UNGUARDED cover every attack drill; class drills carry inClass, cell drills don't",
		function()
			for name in Drills.ATTACK_SHOTS do
				local g = table.find(Drills.GUARDED, name) ~= nil
				local u = Drills.UNGUARDED[name] ~= nil
				expect.truthy(g ~= u, `{name}: exactly one of guarded / unguarded`)
				expect.truthy(table.find(Drills.LIBRARY, name) ~= nil, `{name} in the library`)
				local spec = Drills.build(name, 3, 1)
				local attack = spec.start.attack :: MatchSim.DrillAttack
				expect.equal(attack.inClass ~= nil, g, `{name} inClass`)
				expect.equal(spec.shot, Drills.CLASS_OF[name], `{name} class`)
			end
			-- the part 3b names keep their keys (the cell names come after the old library)
			expect.equal(Drills.key("deepCorner", 1), 6 * 100000 + 1, "deepCorner key unchanged")
		end
	)

	test("a class drill whose class is shut plays on and scores (classDenied, not void)", function()
		local played = 0
		for index = 1, 6 do
			local spec = Drills.build("pinLine", 5, index)
			local attack = spec.start.attack :: MatchSim.DrillAttack
			attack.inClass = function(_c: Vector3, _v: Vector3): boolean
				return false
			end
			local r = Drills.run(spec)
			if r.classDenied then
				played += 1
				expect.equal(r.forced, false, "not forced")
				expect.truthy(r.outcome ~= "void", `#{index} scored ({r.outcome})`)
				expect.truthy(r.score == r.score, "a real score")
			else
				expect.equal(r.outcome, "void", `#{index}: no side attack = void`)
			end
		end
		expect.truthy(played >= 4, `{played} / 6 class-shut drills played on`)
	end, { slow = true })

	test(
		"A-090 item 2: void counts by reason; defenders-at-contact medians, filtered matches only",
		function()
			local list = concat(
				runs(100, 50, { defence = { 1, 2, 3 } }),
				runs(7, 0, { forced = false, outcome = "void", voidWhy = "pass", defence = { 99 } }),
				runs(2, 0, { forced = false, outcome = "void", voidWhy = "no pass" }),
				runs(3, 0, { forced = false, outcome = "void" })
			)
			local match = concat(
				sits("pinLine", 100, 50, { defence = { 2, 2.5, 3 } }),
				sits("pinLine", 50, 50, { firstBall = false, defence = { 40 } }) -- not the situation: no sample counts
			)
			local v = DrillRealism.verdicts(match, { pinLine = list :: any }).pinLine
			expect.equal(v.voids.pass, 7, "pass voids")
			expect.equal(v.voids["no pass"], 2, "no-pass voids")
			expect.equal(v.voids.situation, 3, "situation voids")
			expect.equal(
				v.defDrill,
				2,
				"drill median over the forced runs' defenders (the void run's 99 left out)"
			)
			expect.equal(
				v.defMatch,
				2.5,
				"match median over the filtered situations (the second balls' 40 left out)"
			)
			expect.equal(v.defOk, true, "0.5 studs apart")
			local far = DrillRealism.verdicts(
				sits("pinLine", 100, 50, { defence = { 4, 4, 4 } }),
				{ pinLine = runs(100, 50, { defence = { 2 } }) :: any }
			).pinLine
			expect.equal(far.defOk, false, "2 studs apart")
			expect.equal(
				DrillRealism.verdicts(sits("pinLine", 100, 50), { pinLine = runs(100, 50) :: any }).pinLine.defOk,
				nil,
				"no samples"
			)
			local text = table.concat(DrillRealism.lines({ pinLine = v }), " | ")
			expect.truthy(
				string.find(text, "void pass 7, no pass 2, situation 3", 1, true) ~= nil,
				"void line"
			)
			expect.truthy(string.find(text, "match median 2.50, drill 2.00", 1, true) ~= nil, "defence line")
			-- Drills.watchDefence: the other team's six bots at the contact, distance to their court position's base
			local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = 1, record = true })
			local samples = Drills.watchDefence(sim)
			local sm = sim :: any
			local moved = nil
			for _, b in sm.bots do
				if b.team == "B" and moved == nil then
					local base = BotTeam.defenceSpot(b.side, BotTeam.courtPosition(b.slot, sm.serverIdx.B, 6))
					b.pos = base + Vector3.new(3, 0, 4) -- 5 studs off its base
					moved = b
				end
			end
			MatchSim.emit(sim, "touch", { team = "A", kind = "Spike", accepted = true, serve = false })
			MatchSim.emit(sim, "touch", { team = "A", kind = "Serve", accepted = true, serve = true })
			MatchSim.emit(sim, "touch", { team = "A", kind = "Set", accepted = true })
			local idx = #sm.events - 2
			local d = samples[idx]
			expect.truthy(d ~= nil and #d == 6, "six defenders at the spike")
			expect.equal(samples[idx + 1], nil, "no sample at a serve")
			expect.equal(samples[idx + 2], nil, "no sample at a set")
			local want = {}
			for _, b in sm.bots do
				if b.team == "B" then
					local base = BotTeam.defenceSpot(b.side, BotTeam.courtPosition(b.slot, sm.serverIdx.B, 6))
					table.insert(want, Vector3.new(b.pos.X - base.X, 0, b.pos.Z - base.Z).Magnitude)
				end
			end
			for i, x in want do
				expect.near((d :: { number })[i], x, 1e-9, `defender {i}`)
			end
			local five = false
			for _, x in d :: { number } do
				five = five or math.abs(x - 5) < 1e-9
			end
			expect.truthy(five, "the moved defender reads 5 studs")
		end
	)

	-- T-253 B report slice 3: the row is a function of its drill size (runs per guarded drill, drill seed 9)
	local function mechanicsRow(perDrill: number)
		-- drill side: a forced run's own events classify the same through Drills.situations
		local drillRuns: { [string]: { DrillRealism.Run } } = {}
		local checked = 0
		for _, name in Drills.GUARDED do
			drillRuns[name] = {}
			for index = 1, perDrill do
				local r = Drills.run(Drills.build(name, 9, index))
				table.insert(
					drillRuns[name],
					{ outcome = r.outcome, forced = r.forced, classDenied = r.classDenied }
				)
				if r.forced and r.outcome ~= "void" then
					local evs = {}
					for _, l in r.events do
						table.insert(evs, MatchLog.decode(l))
					end
					for _, s in Drills.situations(evs) do
						if s.team == "A" then
							expect.equal(s.shot, Drills.CLASS_OF[name], `{name} #{index} class both ways`)
							expect.equal(s.outcome, r.outcome, `{name} #{index} outcome both ways`)
							checked += 1
							break
						end
					end
				end
			end
		end
		expect.truthy(checked >= 30, `{checked} drill runs cross-checked`)
		-- match side: 4 small matches
		local situations: { DrillRealism.Situation } = {}
		for m = 0, 3 do
			for _, s in DrillRealism.matchSituations(20 + m, 4) do
				table.insert(situations, s)
			end
		end
		local v = DrillRealism.verdicts(situations, drillRuns)
		for _, name in Drills.GUARDED do
			local n, all = 0, 0
			for _, s in situations do
				if s.shot == Drills.CLASS_OF[name] then
					all += 1
					if DrillRealism.inSituation(s) then
						n += 1
					end
				end
			end
			expect.equal(v[name].nMatch, n, `{name} filtered match n`)
			expect.equal(v[name].nMatchAll, all, `{name} match n`)
			expect.equal(v[name].verdict, "unguarded", `{name}: too few situations at this size`)
		end
		-- the cache key: the verdicts round-trip through the gate on the same fingerprint only
		local cache = { version = DrillRealism.VERSION, fingerprint = "fp1", verdicts = v }
		expect.equal(
			DrillRealism.gate(Drills.GUARDED, Drills.GUARDED, cache, "fp1"),
			nil,
			"same tree, listed"
		)
		expect.truthy(DrillRealism.gate(Drills.GUARDED, Drills.GUARDED, cache, "fp2") ~= nil, "another tree")
	end
	test("realism mechanics at a small size: same classifier both ways, verdict table, cache key", function()
		mechanicsRow(14)
	end, { slow = true })
	-- T-253 B report slice 3, live twin on the slowed run-up (Bot.ChargeSlowRun 1, hash 825e222e): fewer drill runs are
	-- forced (Result.forced false: the class target is out of the slowed hitter's reach, its own aim is used), so 14
	-- runs per drill no longer reach the 30 cross-checked runs: seed 9 gives 25 of 42 (scan of drill seeds 1-16 at 14
	-- per drill: 25-29 forced, every forced run classifies the same both ways). 20 per drill: 37 of 60 (void 3).
	-- Mutant (by hand, STATUS-B slice 3): Drills.situations with the outcome flipped fails "outcome both ways".
	test(
		"realism mechanics at a small size: same classifier both ways, verdict table, cache key (slowed run-up)",
		function()
			mechanicsRow(20)
		end,
		{ slow = true }
	)
end
