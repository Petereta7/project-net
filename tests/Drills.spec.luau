--!strict
-- T-108 part 3b: drills (tests/Drills.luau) and MatchSim's drill entry point.
--   * the builder is deterministic: (name, seed, index) gives the same start (leads, places, rotation, forced target);
--     another index or seed differs; a spec run twice plays the same event hash (the drills' CRN key);
--   * the outcome classifier (shared with the full-match situations of the realism guard) on hand-made event lists:
--     kill, a tool off the block, stuff / soft / covered blocks, dug, error, free ball, undecided;
--   * the shot classes: a path built to each class's target box classifies as that class, both pins, both teams;
--   * pass quality and the receive outcomes; Drills.fromHeatmap's targets sit inside their cells;
--   * MatchSim.drill refuses a bad serving team / no lead / a bad rotation;
--   * every library drill plays clean (no invariant failure) and a forced attack lands in its drill's class.
--     Mutation (checked by hand, STATUS): the forced aim ignored in serverSpike fails the class row; a builder
--     drawing from an unseeded rng fails the determinism row.

local BallSim = require("../src/shared/BallSim")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local Drills = require("./Drills")
local MatchSim = require("./MatchSim")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local function touch(team: string, kind: string, extra: { [string]: any }?): { [string]: any }
	local e: { [string]: any } = { ev = "touch", team = team, kind = kind, accepted = true }
	for k, v in extra or {} do
		e[k] = v
	end
	return e
end
local function point(team: string): { [string]: any }
	return { ev = "point", team = team }
end

local function sameStart(a: Drills.Spec, b: Drills.Spec): boolean
	local x, y = a.start, b.start
	if x.key ~= y.key or x.serving ~= y.serving or #x.lead ~= #y.lead then
		return false
	end
	if (x.rotation == nil) ~= (y.rotation == nil) then
		return false
	end
	if x.rotation and y.rotation and (x.rotation.A ~= y.rotation.A or x.rotation.B ~= y.rotation.B) then
		return false
	end
	for i, l in x.lead do
		local m = y.lead[i]
		if l.bot ~= m.bot or l.kind ~= m.kind or l.contact ~= m.contact or l.v0 ~= m.v0 then
			return false
		end
	end
	for id, p in x.place or {} do
		if (y.place or {})[id] ~= p then
			return false
		end
	end
	local pin = Vector3.new(-7, 16.5, -25)
	local ta = x.attack and x.attack.targetFor(pin)
	local tb = y.attack and y.attack.targetFor(pin)
	return ta == tb
end

return function(test)
	-- T-227: scenes built on the pre-T-227 pass (ArcHeight 16, 52.9 / 16.3); the taller fitted pass changes the play
	-- (set options, timing, seeds), not the logic these rows check (tests/ReceivePre227)
	-- T-229 part 2: NO LIVE SCENE for either row. Both need the attacking team's first ball after the serve to be a pin
	-- attack (|contact Z| >= Bot.SealPinZ); on today's Config (no ReceivePre227, no BallTime1) it never is:
	-- pinLine seeds 1-40 x index 1-6 = 240 served drills, 0 played (passes are good, 0.96-0.99; the first attack comes
	-- from |Z| 5-8); pinCross / deepCorner seeds 1-20 x 6: 0 of 120 played each (8 / 3 voided on the pass, the rest no pin attack); with Bot.HumanLimits 1, seeds 11-16 x 4: pinLine /
	-- pinCross / deepCorner 0 valid, tip 0-1, the *Cell drills 1-3, receive / outOfSystem 4 of 4. Full 6v6 matches
	-- (seeds 8500-8509, 12 rallies): 0 of 118 first-ball spikes from a pin (pre-T-227 receive at today's TimeScale: 0 of
	-- 119; TimeScale 1 alone: 0 of 57; both pins together: 58 of 59). So the pins stay and these rows keep checking the
	-- logic on the old scene; why the first ball never goes to a pin today is Q-171 (QUESTIONS.md).
	test = require("./ReceivePre227")(test, {
		"A-090 item 2: served drills play the serve, void a pass under PASS_MIN, sample the defence at contact",
		"every library drill plays clean; a forced attack lands in its class; a run replays its hash",
	})
	test = require("./BallTime1")(test, {
		"A-090 item 2: served drills play the serve, void a pass under PASS_MIN, sample the defence at contact",
		"every library drill plays clean; a forced attack lands in its class; a run replays its hash",
	})
	test("Drills.build is deterministic; another index / seed gives another start", function()
		for _, name in Drills.LIBRARY do
			for index = 1, 4 do
				local a = Drills.build(name, 7, index)
				expect.truthy(sameStart(a, Drills.build(name, 7, index)), `{name} #{index} same start`)
				expect.truthy(
					not sameStart(a, Drills.build(name, 7, index + 1)),
					`{name} #{index} vs #{index + 1}`
				)
				expect.truthy(not sameStart(a, Drills.build(name, 8, index)), `{name} #{index} seed 7 vs 8`)
				expect.equal(a.start.key, Drills.key(name, index), `{name} key`)
				local b = Drills.build(name, 7, index, "B")
				expect.equal(b.attacking, "B", "team B attacks")
				expect.equal(b.start.serving, "A", "the other team served")
			end
		end
		-- keys never collide across drills / indices
		local seen = {}
		for _, name in Drills.LIBRARY do
			for index = 1, 50 do
				local k = Drills.key(name, index)
				expect.truthy(not seen[k], `key {k} unique`)
				seen[k] = true
			end
		end
	end)

	test(
		"lead touches: the pass reaches the setter's target at set height; pin drills use the pin rotations",
		function()
			for index = 1, 12 do
				-- (the *Cell drills keep the constructed lead pass; the guarded drills are served, the row below)
				local spec = Drills.build("pinLineCell", 3, index)
				local lead = spec.start.lead[1]
				expect.equal(lead.kind, "Receive", "a pass")
				expect.truthy(
					spec.start.place and spec.start.place[lead.bot],
					"the passer stands at the contact"
				)
				expect.truthy(
					Drills.passQuality(lead.contact, lead.v0, "Receive", "A") > 0.85,
					"the drill's pass is a good pass"
				)
				local rot = (spec.start.rotation :: any).A
				expect.truthy(
					table.find(Drills.PIN_ROTATIONS, rot) ~= nil,
					`rotation {rot} is a pin rotation`
				)
				local serve = Drills.build("receive", 3, index)
				local s = serve.start.lead[1]
				expect.equal(s.rule, "Serve", "the receive drill's lead is a serve")
				expect.equal(
					s.kind,
					if serve.serve == "jump" then "Spike" else "Serve",
					"jump serve = a Spike path"
				)
			end
		end
	)

	test("attackOutcome: kill, tool, stuff, soft / covered block, dug, error, free, undecided", function()
		local spike = touch("A", "Spike")
		local cases: { { any } } = {
			{ "kill", { spike, point("A") } },
			{ "kill", { spike, touch("B", "Block"), point("A") } }, -- a tool off the block
			{ "blocked", { spike, touch("B", "Block"), point("B") } }, -- a stuff
			{ "blocked", { spike, touch("B", "Block"), touch("B", "Receive") } }, -- soft block, kept
			{ "blocked", { spike, touch("B", "Block"), touch("A", "Receive") } }, -- covered
			{ "dug", { spike, touch("B", "Receive") } },
			{ "dug", { spike, touch("B", "Dive") } },
			{ "error", { spike, point("B") } },
			{ "free", { touch("A", "Receive"), touch("B", "Receive") } },
			{ "free", { touch("A", "Set"), point("A") } },
			{ nil, { spike } },
			{ nil, { spike, touch("B", "Block") } },
		}
		for i, c in cases do
			local evs = c[2]
			expect.equal(Drills.attackOutcome(evs, 1, "A", nil), c[1], `case {i}`)
		end
		-- a refused touch doesn't count; the point after it does
		local refused = touch("B", "Receive")
		refused.accepted = false
		expect.equal(
			Drills.attackOutcome({ spike, refused, point("A") }, 1, "A", nil),
			"kill",
			"refused touch"
		)
		-- a serve is not an attack
		expect.equal(
			Drills.attackOutcome({ touch("A", "Spike", { serve = true }), point("A") }, 1, "A", nil),
			"free",
			"a jump serve ace is not a kill"
		)
		-- `own` = the attack before `from` (the full-match situations)
		expect.equal(
			Drills.attackOutcome({ spike, point("A") }, 2, "A", spike),
			"kill",
			"from after the attack"
		)
	end)

	test(
		"shotOf: a path to each class's target box classifies as that class (both pins, both teams)",
		function()
			for _, team in { "A", "B" } do
				local side = if team == "A" then -1 else 1
				for _, zs in { -1, 1 } do
					local contact = Vector3.new(side * 7, 16.5, zs * 25)
					for _, shot in { "pinLine", "pinCross", "deepCorner", "tip" } do
						for _, uv in { { 0, 0 }, { 0.5, 0.5 }, { 1, 1 }, { 0, 1 }, { 1, 0 } } do
							local target = Drills.shotTarget(shot, team, zs, uv[1], uv[2])
							expect.truthy(Court.isIn(target), `{shot} target in`)
							expect.truthy(target.X * side < 0, `{shot} target across the net`)
							local kind = if shot == "tip" then "Feint" else "Spike"
							local path = TouchMath.buildSpikeTo(contact, target, 1, side)
							local v0 = if path then path.v0 else (target - contact).Unit
							expect.equal(
								Drills.shotOf(contact, v0, kind, side),
								shot,
								`{team} pin {zs} {shot} at {uv[1]},{uv[2]}`
							)
						end
					end
					-- a middle attack is no pin shot
					local mid = Vector3.new(side * 4, 16.5, zs * (Config.Bot.SealPinZ - 1))
					expect.equal(
						Drills.shotOf(mid, Vector3.new(-side * 100, -20, 0), "Spike", side),
						nil,
						"middle"
					)
				end
			end
		end
	)

	test("passQuality and receiveOutcome", function()
		local g, k = BallSim.feelFor("Receive")
		for _, team in { "A", "B" } do
			local side = if team == "A" then -1 else 1
			local s = BotTeam.setterTarget(side)
			local from = Vector3.new(side * 40, 5.6, 10)
			local good = BallSim.solveLaunch(from, Vector3.new(s.X, 6, s.Z), 1.3, g, k)
			expect.near(Drills.passQuality(from, good, "Receive", team), 1, 0.02, `{team} perfect pass`)
			local off = BallSim.solveLaunch(from, Vector3.new(s.X + side * 10, 6, s.Z), 1.3, g, k)
			expect.near(Drills.passQuality(from, off, "Receive", team), 0.5, 0.03, `{team} 10 studs off`)
			local over = BallSim.solveLaunch(from, Vector3.new(-side * 10, 6, 0), 1.3, g, k)
			expect.equal(Drills.passQuality(from, over, "Receive", team), 0, `{team} overpass`)
			expect.equal(
				Drills.passQuality(from, Vector3.new(0, -5, 0), "Receive", team),
				0,
				"never rises to set height"
			)
		end
		local serve = touch("B", "Serve", { serve = true })
		expect.equal(Drills.receiveOutcome({ serve, point("B") }, 2, "A"), "ace", "ace")
		expect.equal(Drills.receiveOutcome({ serve, point("A") }, 2, "A"), "serve_error", "serve error")
		expect.equal(Drills.receiveOutcome({ serve }, 2, "A"), nil, "undecided")
		local o, q = Drills.receiveOutcome({
			serve,
			touch("A", "Receive", { contact = { -40, 5.6, 0 }, v0 = { 1, 1, 1 } }),
		}, 2, "A")
		expect.equal(o, "pass", "a pass")
		expect.truthy(q ~= nil and q >= 0 and q <= 1, "quality in 0..1")
	end)

	test(
		"Drills.fromHeatmap: one drill per top cell x per, targets inside the cell, tip cells feint, pin gate",
		function()
			local json = {
				team = "B",
				cell = 10,
				rows = 6,
				cols = 6,
				top = {
					{ row = 2, col = 1, breakdown = { hitter = "outside left", how = "spike" } },
					{ row = 1, col = 4, breakdown = { hitter = "opposite right", how = "tip" } },
					{ row = 6, col = 6, breakdown = {} },
				},
			}
			local specs = Drills.fromHeatmap(json, 5, 3, 2)
			expect.equal(#specs, 6, "top 2 cells x 3")
			local A_LEFT = Vector3.new(-7, 16.5, -25) -- team A faces +X: its left is -Z
			local A_RIGHT = Vector3.new(-7, 16.5, 25)
			for i, spec in specs do
				expect.equal(spec.attacking, "A", "the other team attacks")
				local cellNo = if i <= 3 then 1 else 2
				local attack = spec.start.attack :: MatchSim.DrillAttack
				expect.equal(attack.feint == true, cellNo == 2, "tip cell feints")
				local good = if cellNo == 1 then A_LEFT else A_RIGHT
				local bad = if cellNo == 1 then A_RIGHT else A_LEFT
				local target = attack.targetFor(good) :: Vector3
				expect.truthy(target ~= nil, "the matching pin gets the target")
				expect.equal(attack.targetFor(bad), nil, "the other pin is void")
				-- B's frame: depth = x, lateral = -z
				local depth, lateral = target.X, -target.Z
				local e = json.top[cellNo]
				expect.truthy(
					depth >= (e.row - 1) * 10 - 1e-9 and depth <= e.row * 10 + 1e-9,
					`depth {depth} in row`
				)
				expect.truthy(
					lateral >= (e.col - 1) * 10 - Court.halfWidth() - 1e-9
						and lateral <= e.col * 10 - Court.halfWidth() + 1e-9,
					`lateral {lateral} in col`
				)
			end
			expect.equal(Drills.pinOf(Vector3.new(0, 0, 25), "A"), "right", "A's right = +Z")
			expect.equal(Drills.pinOf(Vector3.new(0, 0, 25), "B"), "left", "B's left = +Z")
			expect.equal(Drills.pinOf(Vector3.new(0, 0, 3), "B"), "middle", "middle")
		end
	)

	test("MatchSim.drill refuses a bad start", function()
		local spec = Drills.build("pinLineCell", 1, 1)
		local function try(mod: (s: MatchSim.DrillStart) -> ()): boolean
			local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = 1, crn = true })
			local s = table.clone(spec.start)
			mod(s)
			return pcall(MatchSim.drill, sim, s)
		end
		expect.truthy(not try(function(s)
			s.serving = "C"
		end), "serving C")
		expect.truthy(not try(function(s)
			s.lead = {}
		end), "no lead")
		expect.truthy(not try(function(s)
			s.rotation = { A = 7, B = 1 }
		end), "rotation 7")
		expect.truthy(not try(function(s)
			s.serve = true -- a served start with a lead touch
		end), "served + a lead")
		expect.truthy(
			try(function(s)
				s.serve, s.lead = true, {}
			end),
			"served, no lead: fine"
		)
	end)

	test(
		"A-090 item 2: the guarded drills start from a real serve by the defending team; the pass decides void",
		function()
			for _, name in Drills.GUARDED do
				for _, team in { "A", "B" } do
					local spec = Drills.build(name, 4, 1, team)
					expect.truthy(spec.served, `{name} served`)
					expect.truthy(spec.start.serve, `{name} start.serve`)
					expect.equal(#spec.start.lead, 0, `{name} no lead`)
					expect.equal(spec.start.place, nil, `{name} nobody placed`)
					expect.equal(spec.start.serving, if team == "A" then "B" else "A", "the defence serves")
					local rot = (spec.start.rotation :: any)[team]
					expect.truthy(table.find(Drills.PIN_ROTATIONS, rot) ~= nil, `{name} pin rotation {rot}`)
				end
			end
			for _, name in Drills.LIBRARY do
				if not table.find(Drills.GUARDED, name) then
					expect.truthy(not Drills.build(name, 4, 1).served, `{name} not served`)
				end
			end
			-- Drills.locate (pure): a served stream's play starts after the attacking team's first touch, with its quality
			local s = BotTeam.setterTarget(-1)
			local g, k = BallSim.feelFor("Receive")
			local from = Vector3.new(-40, 5.6, 10)
			local good = BallSim.solveLaunch(from, Vector3.new(s.X, 6, s.Z), 1.3, g, k)
			local bad = BallSim.solveLaunch(from, Vector3.new(s.X - 10, 6, s.Z), 1.3, g, k)
			local serve = touch("B", "Serve", { serve = true })
			local function pass(v0: Vector3)
				return touch(
					"A",
					"Receive",
					{ contact = { from.X, from.Y, from.Z }, v0 = { v0.X, v0.Y, v0.Z } }
				)
			end
			local rally = { ev = "rally", serving = "B" }
			local f, q, why = Drills.locate({ rally, serve, pass(good), touch("A", "Set") }, "A", 0, true)
			expect.equal(f, 4, "from after the pass")
			expect.truthy(q and q >= Drills.PASS_MIN, "a good pass")
			expect.equal(why, nil, "not void")
			f, q = Drills.locate({ rally, serve, pass(bad) }, "A", 0, true)
			expect.truthy(f == 4 and q and q < Drills.PASS_MIN, "a bad pass is located (Drills.run voids it)")
			f, q, why = Drills.locate({ rally, serve, point("B") }, "A", 0, true)
			expect.equal(why, "no pass", "an ace")
			f, q, why = Drills.locate({ rally, serve }, "A", 0, true)
			expect.truthy(f == nil and why == nil, "undecided")
			-- a lead drill: after the last lead touch
			f = Drills.locate({ rally, touch("A", "Receive"), touch("A", "Set") }, "A", 1, false)
			expect.equal(f, 3, "lead drill from")
			expect.equal(Drills.median({ 3, 1, 2 }), 2, "median odd")
			expect.equal(Drills.median({ 4, 1, 3, 2 }), 2.5, "median even")
			expect.equal(Drills.median({}), nil, "median empty")
		end
	)

	test(
		"A-090 item 2: served drills play the serve, void a pass under PASS_MIN, sample the defence at contact",
		function()
			local played, voidPass = 0, 0
			for index = 1, 6 do
				local spec = Drills.build("pinLine", 9, index)
				local r = Drills.run(spec)
				local MatchLog = require("../src/shared/MatchLog")
				local firstTouch: any = nil
				for _, l in r.events do
					local e = MatchLog.decode(l)
					if e.ev == "touch" then
						firstTouch = e
						break
					end
				end
				expect.truthy(firstTouch and firstTouch.serve and firstTouch.team == "B", "B served first")
				if r.voidWhy == "pass" then
					voidPass += 1
					expect.truthy((r.pass :: number) < Drills.PASS_MIN, "void pass under PASS_MIN")
					expect.equal(r.outcome, "void", "void")
				elseif r.outcome ~= "void" then
					played += 1
					expect.truthy((r.pass :: number) >= Drills.PASS_MIN, "a played drill had a good pass")
					local d = r.defence :: { number }
					expect.equal(#d, 6, "six defenders sampled at the contact")
					for _, x in d do
						expect.truthy(x >= 0 and x < 80, `distance {x}`)
					end
				end
				if index == 1 then
					expect.equal(Drills.run(spec).hash, r.hash, "a served drill replays its hash")
				end
			end
			expect.truthy(played >= 4, `{played} / 6 played`)
			-- forcing a bad pass: PASS_MIN above every pass voids them all, and stops at the pass
			local keep = Drills.PASS_MIN;
			(Drills :: any).PASS_MIN = 1.01
			local r = Drills.run(Drills.build("pinLine", 9, 1));
			(Drills :: any).PASS_MIN = keep
			expect.equal(r.voidWhy, "pass", "PASS_MIN 1.01 voids")
			expect.equal(r.winner, nil, "stopped at the pass, before the point")
		end,
		{ slow = true }
	)

	test(
		"every library drill plays clean; a forced attack lands in its class; a run replays its hash",
		function()
			-- T-116: the >= 3 / 4 valid count was set for the old human-like limits (perfect bots void more tips)
			Tune.withOverrides({ ["Bot.HumanLimits"] = 1 }, function()
				for _, name in Drills.LIBRARY do
					local valid = 0
					for index = 1, 4 do
						local spec = Drills.build(name, 11, index)
						local r = Drills.run(spec)
						expect.truthy(
							table.find(Drills.OUTCOMES, r.outcome) ~= nil,
							`{name} #{index} outcome {r.outcome}`
						)
						if r.outcome ~= "void" then
							valid += 1
							expect.truthy(r.score >= 0 and r.score <= 1, `{name} score`)
							if Drills.ATTACK_SHOTS[name] and r.classDenied then
								-- A-087: the class was shut, the hitter kept its own aim and the drill scored
								expect.equal(r.forced, false, `{name} #{index} classDenied = not forced`)
							elseif Drills.ATTACK_SHOTS[name] then
								expect.equal(r.forced, true, `{name} #{index} forced`)
								expect.equal(
									r.shot,
									Drills.CLASS_OF[name],
									`{name} #{index} lands in its class`
								)
							end
						end
						if index == 1 then
							expect.equal(Drills.run(spec).hash, r.hash, `{name} replays the same hash`)
						end
					end
					expect.truthy(valid >= 3, `{name}: {valid} / 4 valid drills`)
				end
			end)
		end,
		{ slow = true }
	)

	test("defending-team params at their defaults play the same drill hash as no params", function()
		local BotParams = require("./BotParams")
		for _, name in { "pinLine", "receive" } do
			local spec = Drills.build(name, 2, 1)
			local plain = Drills.run(spec)
			local layered =
				Drills.run(spec, { teamParams = { B = BotParams.defaults(), A = BotParams.defaults() } })
			expect.equal(layered.hash, plain.hash, `{name} defaults = no params`)
		end
	end, { slow = true })
end
