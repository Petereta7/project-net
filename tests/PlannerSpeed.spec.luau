--!strict
-- R-176 (Coder B): the Set replan's speed-ups are behaviour-neutral. Each fast path is checked against the code it
-- replaced (kept here as the reference): the attack scan's per-scan jump numbers and its contact-time rule (one rise
-- instead of the bisection when the answer would be below minTau), the block box tops per charge, BotTeam.pathMargin
-- (coordinates read once; the optional early stop), and BotBrain.anyOpenCell (the Stillpoint choice without the
-- sorted target list), the read scans' shared step positions and the attack scans' shared ball positions (scanBall),
-- also on every call a real 6v6 match makes. The whole-match check is the --same sweep (STATUS-B).

local BotBrain = require("../src/shared/BotBrain")
local BotLimits = require("../src/shared/BotLimits")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local MatchSim = require("./MatchSim")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y
local hooks = BotBrain._r176ForTests

-- The replaced code: risingTime on BotBrain.rise (window / cut read per call) and the old contactTau.
local function oldRisingTime(vy0: number, need: number, running: boolean?): number?
	local ta = BotBrain.apexTime(vy0, running)
	if need > BotBrain.rise(vy0, ta, running) then
		return nil
	end
	local lo, hi = 0, ta
	for _ = 1, 30 do
		local m = (lo + hi) / 2
		if BotBrain.rise(vy0, m, running) < need then
			lo = m
		else
			hi = m
		end
	end
	return hi
end
local function oldContactTau(
	vy0: number,
	ta: number,
	apexRise: number,
	need: number,
	running: boolean?
): number?
	if math.abs(apexRise - need) <= 1.2 then
		return ta
	end
	return oldRisingTime(vy0, need, running)
end

-- The replaced BotTeam.pathMargin.
local function oldPathMargin(
	traj: Trajectory.Trajectory,
	flight: number,
	defenders: { BotTeam.Defender }
): number
	local n = 6
	local tEnd = traj.t0 + flight
	local tLow = Trajectory.timeAtHeight(traj, BotTeam.INTERCEPT_Y) or tEnd
	tLow = math.clamp(tLow, traj.t0, tEnd)
	local margin = math.huge
	local reach, diveReach, diveTime = BotTeam.reach(), BotTeam.diveReach(), BotTeam.diveTime()
	local diveY = BotTeam.diveY()
	for i = 0, n do
		local t = tLow + (tEnd - tLow) * i / n
		local p = Trajectory.positionAt(traj, t)
		local low = p.Y <= diveY
		for _, d in defenders do
			local dx, dz = d.pos.X - p.X, d.pos.Z - p.Z
			local dist = math.sqrt(dx * dx + dz * dz)
			local need = d.delay + math.max(dist - reach, 0) / d.speed
			if low then
				local dive = d.delay + math.max(dist - diveReach, 0) / d.speed + diveTime
				need = math.min(need, dive)
			end
			margin = math.min(margin, need - (t - traj.t0))
		end
	end
	return margin
end

-- Seeded defender sets on the +X side (a hitter on side -1 spikes there).
local function defenderSets(): { { BotTeam.Defender } }
	local r = BotBrain.rng(176)
	local sets = {}
	for _ = 1, 8 do
		local defs: { BotTeam.Defender } = {}
		for _ = 1, 6 do
			local pos = Vector3.new(BotBrain.range(r, 4, 56), STAND, BotBrain.range(r, -26, 26))
			table.insert(defs, {
				pos = pos,
				speed = BotBrain.range(r, 14, 26),
				delay = BotLimits.reaction() + (if BotBrain.chance(r, 0.3) then 0.4 else 0),
			})
		end
		table.insert(sets, defs)
	end
	return sets
end

local CONTACTS = {
	Vector3.new(-3, 17, 0),
	Vector3.new(-2, 15, -12),
	Vector3.new(-5, 18.5, 14),
	Vector3.new(-1.5, 13, 20),
}

-- About the next double above / below x, for boundary needs (x itself when it is not finite).
local function up(x: number): number
	if x ~= x or math.abs(x) == math.huge then
		return x
	end
	return x + math.max(math.abs(x) * 2.2e-16, 1e-300)
end
local function down(x: number): number
	if x ~= x or math.abs(x) == math.huge then
		return x
	end
	return x - math.max(math.abs(x) * 2.2e-16, 1e-300)
end

return function(test)
	test("attackCtx: the per-scan jump numbers are the per-step calls' own numbers", function()
		for _, running in { false, true } do
			local ctx = hooks.attackCtx(running)
			expect.equal(#ctx.jumps, 3, "three charges")
			for i, charge in { 0, 0.5, 1 } do
				local j = ctx.jumps[i]
				local vy0 = BotBrain.launchVy(charge, running)
				local ta = BotBrain.apexTime(vy0, running)
				expect.equal(j.charge, charge, "charge order 0, 0.5, 1")
				expect.equal(j.vy0, vy0, `vy0 {charge} running {running}`)
				expect.equal(j.ta, ta, "apex time")
				expect.equal(j.apexRise, BotBrain.rise(vy0, ta, running), "apex rise")
			end
			expect.equal(ctx.w, BotBrain.window(running)) -- T-241: the kind's own float
			expect.equal(ctx.c, BotBrain.cut(running))
			expect.equal(ctx.sprint, Tune.get("Movement.SprintSpeed"))
			expect.equal(ctx.chargeTime, Tune.get("Jump.ChargeTime"))
		end
	end)

	test(
		"contactTau: accepts exactly what the old bisection accepted, with the same air time (incl. the minTau edge)",
		function()
			local checked, skipped = 0, 0
			for _, running in { false, true } do
				local w, c = BotBrain.window(running), BotBrain.cut(running) -- T-241: the kind's own float
				for _, charge in { 0, 0.5, 1 } do
					local vy0 = BotBrain.launchVy(charge, running)
					local ta = BotBrain.apexTime(vy0, running)
					local apexRise = BotBrain.rise(vy0, ta, running)
					for _, minTau in { 0.12, Tune.get("Spike.ChargeTime"), ta * 0.5, ta - 1e-7, ta + 0.01 } do
						local needs: { number } = {}
						for k = -20, math.floor(apexRise * 50) + 20 do
							table.insert(needs, k / 50)
						end
						-- the edge: the rise exactly at minTau and around the 1e-6 guard
						for _, d in { -2e-6, -1e-6, -1e-9, 0, 1e-9, 1e-6 } do
							local t = minTau + d
							if t > 0 and t < ta then
								local y = BotBrain.rise(vy0, t, running)
								table.insert(needs, y)
								table.insert(needs, up(y))
								table.insert(needs, down(y))
							end
						end
						for _, need in needs do
							local old = oldContactTau(vy0, ta, apexRise, need, running)
							local new = hooks.contactTau(vy0, ta, apexRise, need, w, c, minTau)
							local oldOk = old ~= nil and old >= minTau
							local newOk = new ~= nil and new >= minTau
							if oldOk ~= newOk then
								error(
									`charge {charge} running {running} minTau {minTau} need {need}: old {old} new {new}`
								)
							end
							if oldOk and old ~= new then
								error(`accepted air time differs: old {old} new {new}`)
							end
							if old ~= nil and new == nil then
								skipped += 1
							end
							checked += 1
						end
					end
				end
			end
			expect.truthy(checked > 5000, `checked {checked}`)
			expect.truthy(skipped > 100, `the skip ran ({skipped} bisections saved)`)
		end
	)

	test(
		"the scans of a 6v6 match find standing and running plans; planQuality agrees with each pick",
		function()
			local planAttack = BotBrain.planAttack
			local found = { stand = 0, run = 0 }
			BotBrain.planAttack = function(
				b,
				traj,
				now,
				untilT,
				facing,
				running,
				serve,
				margin,
				phase,
				fullSpike
			)
				local plan =
					planAttack(b, traj, now, untilT, facing, running, serve, margin, phase, fullSpike)
				if plan and not serve and not fullSpike then
					local p = plan :: any
					found[if running then "run" else "stand"] += 1
					local q =
						BotBrain.planQuality(b, Trajectory.positionAt(traj, p.tc), p.tc, now, facing, running)
					if q ~= BotBrain.attackQuality(p) then
						error(`planQuality {q} vs the scan's pick {BotBrain.attackQuality(p)}`)
					end
				end
				return plan
			end
			local ok, err = pcall(MatchSim.run, { fps = 60, teamSize = 6, seed = 5, practice = true }, 4)
			BotBrain.planAttack = planAttack
			assert(ok, tostring(err))
			expect.truthy(found.stand > 0 and found.run > 0, `stand {found.stand} run {found.run}`)
		end
	)

	test(
		"scanBall: shared positions only for the memo's own trajectory and exact time (no stale path)",
		function()
			local a = Trajectory.new(Vector3.new(-6, 10, 0), Vector3.new(-2, 22, 4), 0)
			local b = Trajectory.new(Vector3.new(-6, 10, 0), Vector3.new(-2, 22, 4.5), 0)
			hooks.setScanMemo(a)
			local ok, err = pcall(function()
				for _, t in { 0.3, 0.3 + 1 / 30, 0.5, 0.5 } do
					expect.equal(hooks.scanBall(a, t), Trajectory.positionAt(a, t), `memo traj t {t}`)
					expect.equal(hooks.scanBall(b, t), Trajectory.positionAt(b, t), `another traj t {t}`)
				end
				expect.truthy(hooks.scanBall(a, 0.5) ~= hooks.scanBall(b, 0.5), "the two paths differ")
			end)
			hooks.setScanMemo(nil)
			assert(ok, tostring(err))
			expect.equal(hooks.scanBall(b, 0.5), Trajectory.positionAt(b, 0.5), "no memo")
		end
	)

	test(
		"readScan with the shared steps of one read = each scan on its own, for every opponent in turn",
		function()
			-- a set on side +1 (the opponents of team A attack from +X toward -X)
			local set = Trajectory.new(Vector3.new(8, 10, -4), Vector3.new(1.5, 22, 3), 0)
			local facing = BotBrain.netFacing(1)
			local r = BotBrain.rng(7)
			local shared = { balls = {}, roots = {} }
			local found = 0
			for i = 1, 8 do
				local o: any = {
					id = i,
					team = "B",
					side = 1,
					role = "outside",
					pos = Vector3.new(BotBrain.range(r, 3, 30), STAND, BotBrain.range(r, -20, 20)),
					stamina = if i % 3 == 0 then 0.5 else 100,
				}
				for _, both in { false, true } do
					local alone = hooks.readScan(set, o, 0, 3, facing, both)
					local withShared =
						hooks.readScan(set, o, 0, 3, facing, both, if both then shared else nil)
					for _, k in { "tRun", "pRun", "tStand", "pStand", "powRun", "powStand" } do
						expect.equal(withShared[k], alone[k], `opponent {i} both {both} {k}`)
					end
					if alone.tRun or alone.tStand then
						found += 1
					end
				end
			end
			expect.truthy(found > 4, `reads found ({found})`)
			-- every shared step holds that step's own ball and root
			local steps = 0
			for k, ball in shared.balls do
				local t = 0 + BotLimits.reaction() + k * BotBrain.READ_STEP
				expect.equal(ball, Trajectory.positionAt(set, t), `ball at step {k}`)
				local root = shared.roots[k]
				if root ~= nil then
					expect.equal(
						root,
						Vector3.new(ball.X, 0, ball.Z) - facing * Config.Spike.HandForward,
						`root at step {k}`
					)
				end
				steps += 1
			end
			expect.truthy(steps > 20, `shared steps {steps}`)
		end
	)

	test(
		"block tops per charge = BotBrain.blockTopAt at every tau (before take-off, in the air, after landing)",
		function()
			for _, charge in { 0, 0.25, 0.5, 1 } do
				local k = hooks.blockTops(charge)
				local vy = BotBrain.launchVy(charge, false)
				local air = BotBrain.airTime(vy)
				local taus = { -0.01, 0, air, up(air), air + 0.01 }
				for i = 1, 60 do
					table.insert(taus, air * i / 61)
				end
				for _, tau in taus do
					expect.equal(
						hooks.blockTopWith(k, tau),
						BotBrain.blockTopAt(charge, tau),
						`charge {charge} tau {tau}`
					)
				end
			end
		end
	)

	test(
		"pathMargin: exact = the old code; with stopBelow, at least stopBelow exactly when the exact margin is",
		function()
			local n = 0
			for _, defs in defenderSets() do
				for _, contact in CONTACTS do
					for _, cell in BotTeam.targetCells(-1) do
						local traj, _, flight = TouchMath.buildSpikeTo(contact, cell, 1, -1, 2)
						if traj and flight then
							local exact = BotTeam.pathMargin(traj, flight, defs)
							expect.equal(exact, oldPathMargin(traj, flight, defs), "exact margin")
							for _, s in { exact, up(exact), down(exact), exact - 0.3, exact + 0.3 } do
								local m = BotTeam.pathMargin(traj, flight, defs, nil, s)
								expect.equal(m >= s, exact >= s, `stopBelow {s} vs exact {exact}`)
								if m >= s then
									expect.equal(m, exact, "not stopped = exact")
								end
							end
							n += 1
						end
					end
				end
			end
			expect.truthy(n > 500, `paths {n}`)
		end
	)

	test("anyOpenCell = (the sorted target list's best margin >= need), at the boundary too", function()
		local n, yes = 0, 0
		for _, defs in defenderSets() do
			for _, contact in CONTACTS do
				for _, power in { 0.6, 1 } do
					local list = BotBrain.targets(contact, power, -1, defs, 1)
					local best = if list[1] then list[1].margin else -math.huge
					for _, need in { best, up(best), down(best), Config.Bot.StillpointMargin, -1, 0.5 } do
						local any = BotBrain.anyOpenCell(contact, power, -1, defs, need, 1)
						expect.equal(any, best >= need, `need {need} best {best}`)
						n += 1
						if any then
							yes += 1
						end
					end
				end
			end
		end
		expect.truthy(yes > 0 and yes < n, `both answers seen ({yes} of {n})`)
	end)

	test("every anyOpenCell call of a 6v6 match answers as the target list would", function()
		local any = BotBrain.anyOpenCell
		local calls, open = 0, 0
		BotBrain.anyOpenCell = function(contact, power, side, defs, need, t0)
			local got = any(contact, power, side, defs, need, t0)
			local list = BotBrain.targets(contact, power, side, defs, t0)
			local best = if list[1] then list[1].margin else -math.huge
			if got ~= (best >= need) then
				error(`match call: anyOpenCell {got}, best {best}, need {need}`)
			end
			calls += 1
			if got then
				open += 1
			end
			return got
		end
		local ok, err = pcall(MatchSim.run, { fps = 60, teamSize = 6, seed = 3, practice = true }, 4)
		BotBrain.anyOpenCell = any
		assert(ok, tostring(err))
		expect.truthy(calls > 0, `the Stillpoint choice ran ({calls} calls, {open} open)`)
	end)

	-- T-139 suspect 3: topTargets(k) is the first k of targets, entry for entry (the same path solve, so every field).
	local function sameTraj(a: Trajectory.Trajectory, b: Trajectory.Trajectory, what: string)
		expect.equal(a.p0, b.p0, `{what} p0`)
		expect.equal(a.v0, b.v0, `{what} v0`)
		expect.equal(a.t0, b.t0, `{what} t0`)
		expect.equal(a.gravity, b.gravity, `{what} gravity`)
		expect.equal(a.drag, b.drag, `{what} drag`)
		expect.equal(a.curves == nil, b.curves == nil, `{what} curves`)
	end
	local function samePrefix(top: { BotBrain.Target }, list: { BotBrain.Target }, k: number, what: string)
		expect.equal(#top, math.min(k, #list), `{what}: length`)
		for i, t in top do
			local r = list[i]
			expect.equal(t.cell, r.cell, `{what}: cell {i}`)
			expect.equal(t.margin, r.margin, `{what}: margin {i}`)
			expect.equal(t.flight, r.flight, `{what}: flight {i}`)
			sameTraj(t.traj, r.traj, `{what}: path {i}`)
		end
	end
	-- Counts TouchMath.buildSpikeTo calls during fn (BotBrain calls it through the module table).
	local function countBuilds(fn: () -> ()): number
		local build = TouchMath.buildSpikeTo
		local n = 0
		TouchMath.buildSpikeTo = function(...)
			n += 1
			return build(...)
		end
		local ok, err = pcall(fn)
		TouchMath.buildSpikeTo = build
		assert(ok, tostring(err))
		return n
	end

	test(
		"topTargets(k) = the first k of targets (cell, path, flight, margin, order) and builds fewer paths",
		function()
			local cases, fullBuilds, topBuilds = 0, 0, 0
			for _, defs in defenderSets() do
				for _, contact in CONTACTS do
					for _, power in { 0.6, 1 } do
						local list
						fullBuilds += countBuilds(function()
							list = BotBrain.targets(contact, power, -1, defs, 1)
						end)
						for _, k in { 0, 1, 2, Config.Bot.AimTop, #list, #list + 5 } do
							local top
							local builds = countBuilds(function()
								top = BotBrain.topTargets(contact, power, -1, defs, k, 1)
							end)
							samePrefix(top, list, k, `k {k} power {power}`)
							if k == Config.Bot.AimTop then
								topBuilds += builds
							end
							cases += 1
						end
					end
				end
			end
			expect.truthy(cases >= 300, `cases {cases}`)
			-- the speed-up is real: the landing bound skips most hopeless cells before their path is built
			expect.truthy(topBuilds < fullBuilds * 0.8, `paths built: top {topBuilds} vs all {fullBuilds}`)
		end
	)

	test("topTargets keeps margin ties at the k-th place in targets' cell X / Z order", function()
		-- no defenders: every margin is math.huge, so the order is cell X then Z alone; a mirrored scene (contact and
		-- defenders on Z = 0) gives equal margins to mirrored cells. Both sides: on side 1 the cells come in falling X, so
		-- a later cell at the k-th margin sorts before an earlier one and must be kept.
		local ties = 0
		for _, side in { -1, 1 } do
			local mirrored: { BotTeam.Defender } = {
				{ pos = Vector3.new(-side * 30, STAND, 0), speed = 20, delay = BotLimits.reaction() },
				{ pos = Vector3.new(-side * 12, STAND, 0), speed = 20, delay = BotLimits.reaction() },
			}
			for _, defs in { {} :: { BotTeam.Defender }, mirrored } do
				for _, power in { 0.6, 1 } do
					local contact = Vector3.new(side * 3, 17, 0)
					local list = BotBrain.targets(contact, power, side, defs, 1)
					for k = 1, math.min(#list, 40) do
						local top = BotBrain.topTargets(contact, power, side, defs, k, 1)
						samePrefix(top, list, k, `tie scene side {side} k {k}`)
						if list[k + 1] and list[k + 1].margin == list[k].margin then
							ties += 1
						end
					end
				end
			end
		end
		expect.truthy(ties >= 40, `k-th place ties seen: {ties}`)
	end)

	test("every topTargets call of a 6v6 match (attackAim, recording on) = the first k of targets", function()
		local top = BotBrain.topTargets
		local calls = 0
		BotBrain.topTargets = function(contact, power, side, defs, k, t0)
			local got = top(contact, power, side, defs, k, t0)
			samePrefix(got, BotBrain.targets(contact, power, side, defs, t0), k, `match call {calls + 1}`)
			calls += 1
			return got
		end
		local ok, err = pcall(MatchSim.run, { fps = 60, teamSize = 6, seed = 3, practice = true }, 4)
		BotBrain.topTargets = top
		assert(ok, tostring(err))
		expect.truthy(calls > 0, `attack aims ran ({calls} calls)`)
	end)
end
