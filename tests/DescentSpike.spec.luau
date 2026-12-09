--!strict
-- T-234 / A-233 (Bot.DescentSpike): at the human's Spike.ChargeTime 0.57 s every jump's apex comes first (standing full
-- 0.508 s, running full 0.542 s on T-235's float), so a contact on the rising branch / at the apex is never a full spike.
-- With the flag, a full-charge attack scan may meet the ball after the apex, in the float:
--   * contactTau's descent: the falling-branch time whose hand is the ball's need, >= Spike.ChargeTime, or that time
--     itself when the hand is at most APEX_REACH below the ball; every such plan is a full spike, before landing;
--   * the RunRetryFull retry finds its plans again (0 at flag 0, the T-234 regression Q-181 found);
--   * the wait: a chosen plan that is not a full spike becomes the same kind's full-charge plan when that contact is at
--     most Bot.RunTie lower; never when it is lower than that;
--   * the reader reads a waiting hitter at the canonical plan's contact (visible inputs only);
--   * flag 0 = the pre-T-234 choice (stand / run / RunRetryFull, rebuilt here from planAttack).
-- Mutation: BotBrain._noDescentForTests (the descent search never answers) -> the rescue and wait rows fail.

local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y
local SIDE = -1 -- side A attacks toward +X
local FACING = BotBrain.netFacing(SIDE)

-- A set from the setter at (-10, 9, 0) to a point `netX` studs from the net at `z` (RunAttack.spec's scene).
local function setTo(netX: number, z: number): Trajectory.Trajectory
	local from = Vector3.new(-10, 9, 0)
	local old = Trajectory.new(from, Vector3.zero, 0)
	local point = BotTeam.spot(SIDE, netX, z)
	local dir, aim = BotBrain.setAim(from, point, SIDE)
	return TouchMath.buildSet(old, 0, dir, aim, false, 1)
end

local function hitter(pos: Vector3): BotBrain.BotView
	return {
		id = 1,
		team = "A",
		side = SIDE,
		pos = pos,
		facing = FACING,
		airborne = false,
		busy = false,
		stamina = 100,
		role = "outside",
		slot = 4,
		position = 4,
	}
end

-- RunAttack.spec's RunRetryFull rescue grid (z x netX x hitter x).
local GRID = {
	{ -16, -12, -8, -4, 0, 4, 8, 12, 16 },
	{ 2, 3, 4, 5, 6, 7, 8 },
	{ -8, -10, -12, -14, -16, -18 },
}
local function eachSet(fn: (traj: Trajectory.Trajectory, b: BotBrain.BotView, tag: string) -> ())
	for _, z in GRID[1] do
		for _, netX in GRID[2] do
			for _, hx in GRID[3] do
				fn(setTo(netX, z), hitter(Vector3.new(hx, STAND, z)), `z {z} netX {netX} hx {hx}`)
			end
		end
	end
end

local function yAt(traj: Trajectory.Trajectory, p: BotBrain.AttackPlan): number
	return Trajectory.positionAt(traj, p.tc).Y
end

local function flag(v: number, fn: () -> ())
	Tune.withOverrides({ ["Bot.DescentSpike"] = v }, fn)
end

local function noDescent(fn: () -> ())
	BotBrain._noDescentForTests = true
	local ok, err = pcall(fn)
	BotBrain._noDescentForTests = false
	if not ok then
		error(err, 0)
	end
end

-- The jump a plan took (its charge, standing / running): launch speed, apex time, landing time.
local function jumpOf(p: BotBrain.AttackPlan): (number, number, number)
	local vy = BotBrain.launchVy(p.charge, p.running)
	return vy, BotBrain.apexTime(vy, p.running), BotBrain.airTime(vy, p.running) -- T-241: the kind's own float
end

-- The pre-T-234 choice (BotBrain's chooseAttack before the wait), from planAttack at grid offset 0.
local function oldChoice(b: BotBrain.BotView, traj: Trajectory.Trajectory): BotBrain.AttackPlan?
	local stand = BotBrain.planAttack(b, traj, 0, 3, FACING, false, false)
	local run = BotBrain.planAttack(b, traj, 0, 3, FACING, true, false)
	if run == nil then
		return stand
	elseif stand == nil then
		return run
	elseif BotBrain.runBeatsStand(traj, run, stand) then
		return run
	end
	if Tune.get("Bot.RunRetryFull") >= 0.5 and BotBrain.attackQuality(run) < 1 then
		local full = BotBrain.planAttack(b, traj, 0, 3, FACING, true, false, nil, nil, true)
		if full and BotBrain.runBeatsStand(traj, full, stand) then
			return full
		end
	end
	return stand
end

-- RunRetryFull on GRID: (running full-charge plans found, of which after the apex, retry candidates (a running plan
-- that loses to standing and has a full-charge retry), rescues (the retry beats standing and is the hitter's plan)).
-- Every candidate's choice is checked against runBeatsStand: the full spike always passes the quality gate, so the
-- height gate (Bot.RunTie) alone decides.
local function rescueCounts(): (number, number, number, number)
	local found, descent, cands, rescued = 0, 0, 0, 0
	eachSet(function(traj, b, tag)
		local full = BotBrain.planAttack(b, traj, 0, 3, FACING, true, false, nil, nil, true)
		if full then
			found += 1
			local _, ta = jumpOf(full)
			if full.tc - full.jumpAt > ta + 1e-9 then
				descent += 1
			end
		end
		local stand = BotBrain.planAttack(b, traj, 0, 3, FACING, false, false)
		local first = BotBrain.planAttack(b, traj, 0, 3, FACING, true, false)
		if not (stand and first and full) or BotBrain.runBeatsStand(traj, first, stand) then
			return
		end
		cands += 1
		local f, st = full :: BotBrain.AttackPlan, stand :: BotBrain.AttackPlan
		expect.truthy(
			BotBrain.runBeatsStandQ(BotBrain.attackQuality(f), BotBrain.attackQuality(st), 0, 0),
			`{tag}: the full spike passes the quality gate`
		)
		local wins = yAt(traj, f) >= yAt(traj, st) - Tune.get("Bot.RunTie")
		expect.equal(BotBrain.runBeatsStand(traj, f, st), wins, `{tag}: the height gate decides`)
		local got = BotBrain.planAttackChoice(b, traj, 0, 3, FACING) :: BotBrain.AttackPlan
		if wins then
			rescued += 1
			expect.truthy(got.running and got.tc == f.tc, `{tag}: rescued: the retry is the plan`)
		else
			expect.truthy(not got.running, `{tag}: the retry is too low: standing`)
		end
	end)
	return found, descent, cands, rescued
end

return function(test)
	-- T-263 (Spike / Set / Receive.ChargeTime 0.57 -> 0.45): scenes found on the 0.57 s charge (tests/ChargePre263); live
	-- twins on 0.45 s owed. Applied first, so the older pins win where they overlap.
	test = require("./ChargePre263")(test, {
		"T-234: with the flag, full-charge plans meet the ball after the apex: full spike, hand within APEX_REACH, before landing",
		"T-234: RunRetryFull finds its full spike again with the flag (after the apex); 0 at flag 0 and in the mutant",
		"T-234: the wait for the full charge (at most Bot.RunTie lower) and never lower than that",
	})
	test("T-234: Bot.DescentSpike is a 0 / 1 switch, built at 0 (FLAG BUILT)", function()
		expect.equal(Config.Bot.DescentSpike, 0, "default 0 (built, measured; A-108's rule flips it)")
		local seen = false
		for _, e in TuneList.Entries do
			if e.path == "Bot.DescentSpike" then
				seen = true
				expect.equal(e.min, 0, "min")
				expect.equal(e.max, 1, "max")
				expect.equal(e.step, 1, "step")
			end
		end
		expect.truthy(seen, "TuneList Bot.DescentSpike")
	end)

	-- T-263 (human 7:2x PM Dec 8, Spike.ChargeTime 0.57 -> 0.45): the full jump's apex (standing 0.500 s, running
	-- 0.545 s) now comes after the full spike charge, so a full-charge jump meets the ball at a full spike on its rising
	-- branch; the lower jumps (charge 0 both kinds, standing 0.5) still peak first. At T-234's 0.57 s every apex came
	-- first (why the descent was needed); that premise row now runs pinned (tests/ChargePre263), with the DescentSpike
	-- plan rows found on it.
	test("T-263: a full jump's apex comes after the 0.45 s full charge; the low jumps' before it", function()
		local function rows(ct: number): { [string]: boolean }
			local after = {}
			for _, running in { false, true } do
				for _, charge in { 0, 0.5, 1 } do
					local vy = BotBrain.launchVy(charge, running)
					local ta, land = BotBrain.apexTime(vy, running), BotBrain.airTime(vy, running)
					expect.truthy(land > ct, `lands {land} after {ct}: a full spike is in the air`)
					after[`{running} {charge}`] = ta > ct
					print(
						string.format(
							"    %s charge %.1f: apex %.3f s, hand at %.2f s %.3f below the apex, lands %.3f s",
							if running then "running " else "standing",
							charge,
							ta,
							ct,
							BotBrain.rise(vy, ta, running) - BotBrain.rise(vy, ct, running),
							land
						)
					)
				end
			end
			return after
		end
		local ct = Tune.get("Spike.ChargeTime")
		expect.near(ct, 0.45, 1e-12, "T-263: the human's 0.45 s")
		local now = rows(ct)
		for key, want in
			{
				["false 1"] = true,
				["true 1"] = true,
				["false 0"] = false,
				["true 0"] = false,
				["false 0.5"] = false,
			}
		do
			expect.equal(now[key], want, `{key}: apex after the 0.45 s charge`)
		end
		-- mutant: T-234's 0.57 s (every apex first) fails the full-jump rows above
		local old = Tune.withOverrides({ ["Spike.ChargeTime"] = 0.57 }, rows, 0.57)
		expect.truthy(
			not old["false 1"] and not old["true 1"],
			"mutant 0.57 s: the full jumps peak before the charge"
		)
	end)

	test(
		"T-234: with the flag, full-charge plans meet the ball after the apex: full spike, hand within APEX_REACH, before landing",
		function()
			local ct = Tune.get("Spike.ChargeTime")
			local n, after = 0, 0
			flag(1, function()
				eachSet(function(traj, b, tag)
					for _, running in { false, true } do
						local p = BotBrain.planAttack(b, traj, 0, 3, FACING, running, false, nil, nil, true)
						if p then
							n += 1
							local tau = p.tc - p.jumpAt
							local vy, ta, land = jumpOf(p)
							expect.truthy(tau >= ct - 1e-9, `{tag}: tau {tau} >= the charge time`)
							expect.near(BotBrain.attackQuality(p), 1, 1e-9, `{tag}: a full spike`)
							expect.truthy(tau < land, `{tag}: before landing`)
							local need = yAt(traj, p) - Config.Spike.HandUp - STAND
							local gap = need - BotBrain.rise(vy, tau, running)
							expect.truthy(
								gap >= -1e-6 and gap <= BotBrain.APEX_REACH + 1e-6,
								`{tag}: the ball {gap} above the hand (0 .. APEX_REACH)`
							)
							if tau > ta + 1e-9 then
								after += 1
							end
						end
					end
				end)
			end)
			print(string.format("    full-charge plans %d, after the apex %d", n, after))
			expect.truthy(after >= 50, `full-charge plans after the apex ({after} of {n})`)
		end
	)

	test(
		"T-234: RunRetryFull finds its full spike again with the flag (after the apex); 0 at flag 0 and in the mutant",
		function()
			local f0, d0, c0, r0 = 0, 0, 0, 0
			flag(0, function()
				f0, d0, c0, r0 = rescueCounts()
			end)
			local f1, d1, c1, r1 = 0, 0, 0, 0
			flag(1, function()
				f1, d1, c1, r1 = rescueCounts()
			end)
			local fm, dm, cm, rm = 0, 0, 0, 0
			flag(1, function()
				noDescent(function()
					fm, dm, cm, rm = rescueCounts()
				end)
			end)
			print(
				string.format(
					"    running full-charge plans / after the apex / retry candidates / rescues: flag 0 %d / %d / %d / %d, flag 1 %d / %d / %d / %d, mutant %d / %d / %d / %d",
					f0,
					d0,
					c0,
					r0,
					f1,
					d1,
					c1,
					r1,
					fm,
					dm,
					cm,
					rm
				)
			)
			expect.equal(
				f0 + c0 + r0,
				0,
				"flag 0: no running full-charge plan (every apex before 0.57 s), no retry"
			)
			expect.truthy(
				f1 >= 50 and d1 == f1,
				`flag 1: running full-charge plans, all after the apex ({d1} of {f1})`
			)
			-- on this grid the retry's contact is 2.1 .. 5.5 studs under the standing one (a falling set, met later), so at
			-- Bot.RunTie 0.25 none wins: the rows above check the height gate alone decides each candidate
			expect.truthy(c1 >= 20, `flag 1: the retry has a full-charge plan to offer ({c1})`)
			expect.equal(fm + cm + rm, 0, "mutant: no descent, no full-charge plan, no retry")
		end
	)

	test(
		"T-234: the wait for the full charge (at most Bot.RunTie lower) and never lower than that",
		function()
			local waits, kept, n = 0, 0, 0
			local tie = Tune.get("Bot.RunTie")
			flag(1, function()
				eachSet(function(traj, b, tag)
					local old = oldChoice(b, traj)
					local got = BotBrain.planAttackChoice(b, traj, 0, 3, FACING)
					if old == nil then
						expect.equal(got, nil, `{tag}: no plan either way`)
						return
					end
					n += 1
					local g = got :: BotBrain.AttackPlan
					if BotBrain.attackQuality(old) >= 1 - 1e-9 then
						expect.equal(g.tc, old.tc, `{tag}: a full spike already: unchanged`)
						return
					end
					local full =
						BotBrain.planAttack(b, traj, 0, 3, FACING, old.running, false, nil, nil, true)
					if full and yAt(traj, full) >= yAt(traj, old) - tie then
						waits += 1
						expect.equal(g.tc, full.tc, `{tag}: waits for the full charge`)
						expect.equal(g.running, old.running, `{tag}: same kind`)
						expect.near(BotBrain.attackQuality(g), 1, 1e-9, `{tag}: full`)
						expect.truthy(
							yAt(traj, g) >= yAt(traj, old) - tie - 1e-9,
							`{tag}: at most RunTie lower`
						)
					else
						kept += 1
						expect.equal(g.tc, old.tc, `{tag}: the full contact is too low (or none): kept`)
						expect.equal(g.running, old.running, `{tag}: kept kind`)
					end
				end)
			end)
			print(
				string.format("    %d plans: %d wait for the full charge, %d kept (not full)", n, waits, kept)
			)
			expect.truthy(waits >= 5, `some plans wait ({waits})`)
			expect.truthy(kept >= 100, `most full contacts are more than RunTie lower ({kept})`)
			-- mutant: no descent -> no full-charge plan to wait for
			local mWaits = 0
			flag(1, function()
				noDescent(function()
					eachSet(function(traj, b)
						local old = oldChoice(b, traj)
						local got = BotBrain.planAttackChoice(b, traj, 0, 3, FACING)
						if old and got and got.tc ~= old.tc then
							mWaits += 1
						end
					end)
				end)
			end)
			expect.equal(mWaits, 0, "mutant: nothing to wait for")
		end
	)

	test("T-234: flag 0 = the pre-T-234 choice (stand / run / RunRetryFull) on every set", function()
		local n = 0
		flag(0, function()
			eachSet(function(traj, b, tag)
				local old = oldChoice(b, traj)
				local got = BotBrain.planAttackChoice(b, traj, 0, 3, FACING)
				expect.equal(got and got.tc, old and old.tc, `{tag}: tc`)
				expect.equal(got and got.running, old and old.running, `{tag}: running`)
				n += 1
			end)
		end)
		expect.equal(n, #GRID[1] * #GRID[2] * #GRID[3], "every set")
	end)

	test(
		"T-234: the reader reads a waiting hitter at its full-charge contact (visible inputs only)",
		function()
			local n = 0
			flag(1, function()
				eachSet(function(traj, b, tag)
					local kind, full, canon = BotBrain.attackKind(b, traj, 0, 3, FACING)
					if kind and full and canon then
						n += 1
						local tc, at, q, k = BotBrain.readContact(traj, b, 0, 3, FACING)
						expect.equal(tc, canon.tc, `{tag}: read tc = the hitter's full-charge contact`)
						expect.vecNear(
							at :: Vector3,
							Trajectory.positionAt(traj, canon.tc),
							1e-9,
							`{tag}: contact`
						)
						expect.near(q :: number, 1, 1e-9, `{tag}: read as a full spike`)
						expect.equal(k, kind, `{tag}: kind`)
					end
				end)
			end)
			print(string.format("    waiting hitters read: %d", n))
			expect.truthy(n >= 5, `waiting hitters read at their contact ({n})`)
		end
	)
end
