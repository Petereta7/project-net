--!strict
-- A-088 item 2: each attack plan draws its planAttack tc-grid offset from the plan stream (BotBrain.attackGridOffset),
-- uniformly over one grid step, so a contact isn't tied to one frame phase. Bot.AttackGridRandom 0 = no draw.

local fs = require("@lune/fs")
local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotLimits = require("../src/shared/BotLimits")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local STEP = BotBrain.ATTACK_STEP
local STAND = BotBrain.STANDING_Y

local function withFlag(value: number, fn: () -> ())
	local saved = Tune.get("Bot.AttackGridRandom")
	Tune.set("Bot.AttackGridRandom", value)
	local ok, err = pcall(fn)
	Tune.set("Bot.AttackGridRandom", saved)
	if not ok then
		error(err, 0)
	end
end

-- The R-075 guard's outside scene (a 1.4 s set to the +z pin; team A's third touch), as an assign world.
local function world(seed: number, phase: number?): BotBrain.World
	local g, k = BallSim.feelFor("Set")
	local from = Vector3.new(-8, 10, 0)
	local set =
		Trajectory.new(from, BallSim.solveLaunch(from, Vector3.new(-3, STAND, 14), 1.4, g, k), 0, nil, g, k)
	local function v(
		id: number,
		team: string,
		x: number,
		z: number,
		role: string,
		slot: number,
		position: number
	): any
		local side = BotBrain.sideSign(team)
		return {
			id = id,
			team = team,
			side = side,
			pos = Vector3.new(x, STAND, z),
			facing = BotBrain.netFacing(side),
			airborne = false,
			busy = false,
			stamina = 100,
			role = role,
			slot = slot,
			position = position,
		}
	end
	return {
		now = 0,
		dt = 1 / 60,
		traj = set,
		plan = BallSim.plan(set),
		kind = "Set",
		toucher = 1,
		rally = {
			possession = "A",
			touches = 2,
			lastToucher = 1,
			lastWasBlock = false,
			servingTeam = "B",
			serveLive = false,
		},
		bots = {
			v(1, "A", -8, 0, "setter", 1, 3),
			v(2, "A", -9, 13, "outside", 2, 4),
			v(3, "A", -6, -2, "middle", 3, 2),
			v(4, "A", -30, -14, "opposite", 4, 1),
			v(5, "A", -40, 14, "outside", 5, 5),
			v(6, "A", -30, 0, "middle", 6, 6),
			v(11, "B", 3, -14, "outside", 1, 4),
			v(12, "B", 3, 0, "middle", 2, 3),
			v(13, "B", 3, 14, "opposite", 3, 2),
			v(14, "B", 36, 16, "setter", 4, 1),
			v(15, "B", 40, -16, "outside", 5, 5),
			v(16, "B", 44, 0, "middle", 6, 6),
		},
		oneVsOne = false,
		rng = BotBrain.rng(seed),
		difficulty = 1,
		attackPhase = phase,
		prev = {},
	}
end

local function noStillpoint(_id: number): boolean
	return false
end

local function attackOf(tasks: { [number]: BotBrain.Task }): BotBrain.Task?
	for _, t in tasks do
		if t.kind == "attack" then
			return t
		end
	end
	return nil
end

return function(test)
	test(
		"A-088 item 2: the offset = (phase + one plan-stream draw x step) wrapped to one step; off = phase, no draw",
		function()
			withFlag(1, function()
				for _, phase in { 0, STEP / 4, STEP / 2, 3 * STEP / 4, STEP - 1e-9 } do
					for seed = 1, 50 do
						local r, ref = BotBrain.rng(seed), BotBrain.rng(seed)
						local o = BotBrain.attackGridOffset(r, phase)
						local u = BotBrain.next(ref)
						expect.equal(r.state, ref.state, "exactly one draw")
						expect.truthy(o >= 0 and o < STEP, `in [0, step): {o}`)
						expect.near(o, (phase + u * STEP) % STEP, 1e-12)
					end
				end
				local r = BotBrain.rng(7)
				expect.truthy(BotBrain.attackGridOffset(r, nil) < STEP, "nil phase = 0")
			end)
			withFlag(0, function()
				local r = BotBrain.rng(9)
				local before = r.state
				expect.equal(BotBrain.attackGridOffset(r, nil), 0)
				expect.near(BotBrain.attackGridOffset(r, 1 / 120), 1 / 120, 1e-15)
				expect.equal(r.state, before, "no draw when off")
			end)
		end
	)

	test(
		"A-088 item 2: uniform over the step at every phase (quarter bins 25 +- 3 % of 4000 draws, mean step / 2)",
		function()
			withFlag(1, function()
				for _, phase in { 0, STEP / 4, STEP / 2, 3 * STEP / 4 } do
					local r = BotBrain.rng(8500)
					local bins, sum, n = { 0, 0, 0, 0 }, 0, 4000
					for _ = 1, n do
						local o = BotBrain.attackGridOffset(r, phase)
						sum += o
						local b = math.floor(o / STEP * 4) + 1
						bins[b] += 1
					end
					for i, c in bins do
						expect.truthy(math.abs(c / n - 0.25) < 0.03, `phase {phase} bin {i}: {c / n}`)
					end
					expect.truthy(math.abs(sum / n - STEP / 2) < STEP * 0.02, `phase {phase} mean {sum / n}`)
				end
			end)
		end
	)

	test(
		"A-088 item 2: assign's attack plan uses the drawn offset (tc on its grid, recorded); off = the old plan",
		function()
			local distinct: { [string]: boolean } = {}
			withFlag(1, function()
				for i = 1, 20 do
					local seed = i * 104729 + 8500 -- spread seeds (the Lehmer stream's first draw is ~seed x 2e-5)
					local w = world(seed, nil)
					local probe = BotBrain.rng(seed)
					local expected = BotBrain.attackGridOffset(probe, nil)
					local a = attackOf(BotBrain.assign(w, "A", noStillpoint))
					expect.truthy(a ~= nil, `seed {seed}: an attack plan`)
					local task = a :: BotBrain.Task
					expect.near(
						task.gridOffset :: number,
						expected,
						1e-12,
						"the plan's offset = the first plan-stream draw"
					)
					local k = ((task.contactAt :: number) - BotLimits.reaction() - 0.2 - expected) / STEP
					expect.near(k, math.floor(k + 0.5), 1e-6, "tc on the drawn grid")
					distinct[string.format("%.4f", task.contactAt :: number)] = true
				end
			end)
			local n = 0
			for _ in distinct do
				n += 1
			end
			expect.truthy(n >= 5, `the contact moves with the draw ({n} distinct tc over 20 seeds)`)
			withFlag(0, function()
				local a = attackOf(BotBrain.assign(world(1, nil), "A", noStillpoint)) :: BotBrain.Task
				expect.equal(a.gridOffset, nil, "off: nothing recorded")
				local k = ((a.contactAt :: number) - BotLimits.reaction() - 0.2) / STEP
				expect.near(k, math.floor(k + 0.5), 1e-6, "off: the old phase-0 grid")
			end)
		end
	)

	test(
		"A-088 item 2: one call site; the sim and BotService plan through assign and never draw their own",
		function()
			local brain = fs.readFile("src/shared/BotBrain.luau")
			local _, calls = string.gsub(brain, "BotBrain%.attackGridOffset%(", "")
			expect.equal(
				calls,
				2,
				"the definition + one call in BotBrain (assign's gridOffset: the third-touch plan, the setter call)"
			)
			for _, path in { "tests/MatchSim.luau", "src/server/Services/BotService.luau" } do
				local src = fs.readFile(path)
				expect.equal(string.find(src, "attackGridOffset", 1, true), nil, path .. " has no own draw")
				expect.truthy(
					string.find(src, "BotBrain.assign", 1, true) ~= nil,
					path .. " plans through assign"
				)
			end
		end
	)
end
