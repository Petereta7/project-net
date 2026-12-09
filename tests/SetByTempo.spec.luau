--!strict
-- T-096 part 3 slice 1 (human 8:20 PM: "sets are based on tempo not distance or speed"): with Bot.SetByTempo 1 a 6v6
-- bot set picks (hitter, tempo) together and sends the player's own charged set (look x charge, TouchMath.buildSet
-- with setCharge) through the hitter's contact point at the tempo's flight time. A tempo that can't reach falls back
-- to the next slower one or another hitter; never a shorter set.
--   * BotTeam.tempoOrder: middle quick -> medium; pins medium -> high (only high after a bad pass); pipe medium -> high;
--   * BotBrain.tempoLaunch: a round trip through buildSet passes the target at the flight time; out of reach -> nil;
--   * BotTeam.chooseSet over (hitter, tempo) options: fewer blockers win, a slower tempo when the faster one isn't
--     ready, a bad pass still forbids the middle;
--   * MatchSim (flag 1): every tempo set is sent charged and its ball passes its planned target at the tempo's time,
--     at its real touch power (R-148: BotBrain.setPower; a tired team and a fast-Zone team too);
--     flag 0 sends no tempo set (the legacy path, default hashes unchanged).

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local MatchLog = require("../src/shared/MatchLog")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local Zone = require("../src/shared/Zone")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")

local T0 = 1000
-- Lune's Vector3 is float32: positions rebuilt from a trajectory carry ~1e-5 of rounding.
local POS_EPS = 0.05

local function same(a: { string }, b: { string }, what: string)
	expect.equal(#a, #b, what .. " length")
	for i = 1, #a do
		expect.equal(a[i], b[i], `{what} [{i}]`)
	end
end

-- A live ball that is at `contact` at T0 + 0.5, then the set from it at that instant with `plan`'s look + charge.
local function setWith(contact: Vector3, plan: BotBrain.TempoPlan, power: number?): Trajectory.Trajectory
	local g, k = BallSim.feelFor("Receive")
	local start = contact + Vector3.new(-3, 6, 0)
	local old = Trajectory.new(start, BallSim.solveLaunch(start, contact, 0.5, g, k), T0, nil, g, k)
	return TouchMath.buildSet(old, T0 + 0.5, Vector3.xAxis, plan.look, false, power or 1, plan.charge)
end

local function events(lines: { string }): { any }
	local out = {}
	for _, line in lines do
		table.insert(out, MatchLog.decode(line))
	end
	return out
end

local function vec(v: any): Vector3
	if typeof(v) == "Vector3" then
		return v
	end
	return Vector3.new(v[1], v[2], v[3])
end

-- T-229 part 2: live twins of the SetT155 reach rows. Today's set (T-225, ≈ 86-95 studs/s) reaches every pin from the
-- setter target at power 1 (the outside at Quick too), so the out-of-reach / capped / slide situations come from an
-- exhausted setter (Stamina.ExhaustedPowerMultiplier 0.7) on a low set contact. Scan (setter target X / Z, contact y
-- 3.0..7.0 step 0.1, power 0.7): the A-116 reach table's pattern (opposite Quick and outside Quick out of reach, the
-- outside at Medium / High capped between setHitY and the full hand - 1, the rest at the full hand) and the pin slide's
-- (outside Medium / High slide to the full hand; PinSlideMax 0 keeps the capped plan) hold at y 3.0..5.3, none above
-- 5.4; A-108 (a)'s at every y. 4.0 is interior (the standing set box's lower half: centre 3 + BoxUp 2.3, height 4.9).
-- T-236 part B: the full-power Quick (its own flight) reaches farther than the fixed tempos: from (6, 6.5, -4) at setHitY
-- the last Quick z is 78 (1-stud scan); 84 is 6 studs past it (Medium nil from 54, High from 67).
local OUT_OF_REACH_LIVE_Z = 84
local LIVE_SET_Y = 4.0
local function livePower(): number
	return Config.Stamina.ExhaustedPowerMultiplier
end

-- T-229 mutant: the set planner "sets it short" (setLaunchFor gives the look straight at the target at charge 1 where
-- the real one says out of reach, the bug "never a shorter set" guards). `body(live)` runs a row on its pinned or live
-- scene; the mutant rows expect it to fail. Names: `T-229 mutation: a short set instead of nil fails <what> (<which>)`.
local function shortSetMutants(test: any, what: string, body: (boolean) -> ())
	for _, which in { "pinned", "live ball" } do
		test(`T-229 mutation: a short set instead of nil fails {what} ({which})`, function()
			local was = TouchMath.setLaunchFor;
			(TouchMath :: any).setLaunchFor = function(contact: Vector3, target: Vector3, ...: any)
				local look, charge = was(contact, target, ...)
				if look then
					return look, charge
				end
				return (target - contact).Unit, 1
			end
			local ok = pcall(body, which == "live ball");
			(TouchMath :: any).setLaunchFor = was
			expect.truthy(not ok, "the short-set mutant is caught")
		end)
	end
end

return function(test)
	-- T-263 (Spike / Set / Receive.ChargeTime 0.57 -> 0.45): scenes found on the 0.57 s charge (tests/ChargePre263); live
	-- twins on 0.45 s owed. Applied first, so the older pins win where they overlap.
	test = require("./ChargePre263")(test, {
		"R-148 MatchSim, Bot.SetByTempo 1, tired team A (stamina 0, no regen) vs a fast Zone team B: every tempo set passes its target at its real power (live box)",
	})
	-- T-253 B slice 4 (A-254): scenes found on the threat read before A-254 (tests/ReadPre254: Bot.ReadTiming 0, every
	-- read at Bot.ReadCharge). T-253 B report slice 5: its live twin is the existing `(live box)` row (seed 8442, no pin;
	-- 825e222e: 15 tempo sets, 1 in the Zone, 10 tired team-A; its power-1 mutant fails it), the same r148Row body.
	test = require("./ReadPre254")(test, {
		"R-148 MatchSim, Bot.SetByTempo 1, tired team A (stamina 0, no regen) vs a fast Zone team B: every tempo set passes its target at its real power (live ball)",
	})
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"R-148 MatchSim, Bot.SetByTempo 1, tired team A (stamina 0, no regen) vs a fast Zone team B: every tempo set passes its target at its real power (live ball)",
		-- slice 7: its mutant too (unpinned, 8492 has no Zone set, so the row fails with or without the bug: vacuous)
		"T-229 mutation: sets planned at power 1 fail the R-148 MatchSim row (live ball)",
	})
	-- T-227: scenes built on the pre-T-227 pass (ArcHeight 16, 52.9 / 16.3); the taller fitted pass changes the play
	-- (set options, timing, seeds), not the logic these rows check (tests/ReceivePre227)
	test = require("./ReceivePre227")(test, {
		"R-148 MatchSim, Bot.SetByTempo 1, tired team A (stamina 0, no regen) vs a fast Zone team B: every tempo set passes its target at its real power",
		"T-229 mutation: sets planned at power 1 fail the R-148 MatchSim row (pinned)",
	})
	test = require("./BallTime1")(test, {
		"tempoLaunch round trip: the player's set with the solved look + charge passes the target at the tempo",
		"A-108 (a) at MaxSpeed 63.5 (T-155 one ball; was 56): from the setter target the opposite pin is reachable at every tempo of its order; the outside at Medium and High, never Quick",
		"T-096 part 3 step 3 maxSet (A-109 capped fall-back): the least-speed flight in [TempoQuick, TempoHigh] on a 0.01 grid; never faster than MaxSpeed x power; through the point when it can, charge 1 and short when it can't",
		"R-148 tempoLaunch at the real power: an exhausted setter's plan round-trips at 0.7; reachable at 1 not at 0.7 -> nil",
		"MatchSim, Bot.SetByTempo 1: tempo sets are sent charged and pass their target at the tempo's time at their real power",
		"R-148 MatchSim, Bot.SetByTempo 1, tired team A (stamina 0, no regen) vs a fast Zone team B: every tempo set passes its target at its real power",
		"T-229 mutation: sets planned at power 1 fail the R-148 MatchSim row (pinned)",
		"T-229 mutation: a short set instead of nil fails the A-108 (a) row (pinned)",
		"T-229 mutation: maxSet planned at power 1 fails the maxSet row (pinned)",
	})
	-- T-225: the reach-geometry rows keep the T-155 set (Lift 0, 63.5): their out-of-reach / slide / Max cases
	test = require("./SetT155")(test, {
		"tempoLaunch: out of reach -> nil (never a shorter set); a far spot is a faster set, not a shorter one",
		"A-108 (a) at MaxSpeed 63.5 (T-155 one ball; was 56): from the setter target the opposite pin is reachable at every tempo of its order; the outside at Medium and High, never Quick",
		"A-116 step 2 tempo reach table at MaxSpeed 63.5 (T-155; was 56): from the setter target, the full-spike hand at every option x tempo the set reaches; the outside pin at Medium and High capped",
		"T-096 part 3 step 3 pinSlideTarget (A-108 (b) / A-109): a pin the tempo can't reach at the full hand slides toward the setter in 0.5 steps to the first point that does (<= Bot.PinSlideMax); middle / pipe never slide",
		"T-096 part 3 step 3 maxSet (A-109 capped fall-back): the least-speed flight in [TempoQuick, TempoHigh] on a 0.01 grid; never faster than MaxSpeed x power; through the point when it can, charge 1 and short when it can't",
		"R-148 MatchSim, Bot.SetByTempo 1, tired team A (stamina 0, no regen) vs a fast Zone team B: every tempo set passes its target at its real power",
		"T-229 mutation: sets planned at power 1 fail the R-148 MatchSim row (pinned)",
		"T-229 mutation: a short set instead of nil fails the A-108 (a) row (pinned)",
		"T-229 mutation: maxSet planned at power 1 fails the maxSet row (pinned)",
		"T-229 mutation: a short set instead of nil fails the out-of-reach row (pinned)",
		"T-229 mutation: a short set instead of nil fails the A-116 reach table row (pinned)",
		"T-229 mutation: pins never slide fails the pinSlideTarget row (pinned)",
	})
	test(
		"tempoOrder: middle quick then medium; pins medium then high, only high after a bad pass; pipe medium",
		function()
			local good, bad = 0, Config.Bot.PassQualityRadius + 1
			same(BotTeam.tempoOrder("middle", good), { "Quick", "Medium" }, "middle")
			same(BotTeam.tempoOrder("outside", good), { "Medium", "High" }, "outside")
			same(BotTeam.tempoOrder("opposite", good), { "Medium", "High" }, "opposite")
			same(BotTeam.tempoOrder("pipe", good), { "Medium", "High" }, "pipe")
			same(BotTeam.tempoOrder("outside", bad), { "High" }, "outside, bad pass")
			same(BotTeam.tempoOrder("opposite", math.huge), { "High" }, "opposite, out of system")
			-- every name is a real TUNE, slower down the list
			for _, opt in { "middle", "outside", "opposite", "pipe" } do
				local last = 0
				for _, tempo in BotTeam.tempoOrder(opt, good) do
					local t = Tune.get("Set.Tempo" .. tempo)
					expect.truthy(t > last, `{opt}: {tempo} slower than the one before`)
					last = t
				end
			end
		end
	)

	test(
		"tempoLaunch round trip: the player's set with the solved look + charge passes the target at the tempo",
		function()
			local contact = Vector3.new(6, 6.5, -4)
			local hitY = BotBrain.setHitY()
			local rows = 0
			for _, dz in { 2, 4.5, 8, 12 } do
				for _, dx in { 0, 4, 8 } do
					for _, tempo in { "Quick", "Medium", "High" } do
						local target = Vector3.new(contact.X + dx, hitY, contact.Z + dz)
						local plan = BotBrain.tempoLaunch(contact, target, tempo)
						-- T-236 part B: a Quick is the full-power flattest set (setLookAtCharge at charge 1), its flight
						-- its own; Medium / High the tempo's flight through setLaunchFor
						local quick = tempo == "Quick"
						local look, charge, flight
						if quick then
							look, flight = TouchMath.setLookAtCharge(contact, target, 1)
							charge = 1
						else
							look, charge =
								TouchMath.setLaunchFor(contact, target, Tune.get("Set.Tempo" .. tempo))
							flight = Tune.get("Set.Tempo" .. tempo)
						end
						expect.equal(
							plan ~= nil,
							look ~= nil,
							`{tempo} dz {dz} dx {dx}: nil exactly when the solver is`
						)
						if plan then
							rows += 1
							expect.equal(plan.tempo, tempo)
							expect.near(plan.flight, flight :: number, 1e-12)
							expect.near(plan.charge, charge :: number, 1e-12)
							if quick then
								expect.truthy(
									(plan.look - (look :: Vector3)).Magnitude < 1e-9,
									"the solver's flattest look"
								)
								expect.truthy(
									plan.flight < Tune.get("Set.TempoQuick"),
									`faster than the old fixed Quick ({plan.flight})`
								)
							end
							expect.truthy(plan.charge >= 0 and plan.charge <= 1, "charge in 0..1")
							expect.truthy(plan.target == target, "target kept")
							local traj = setWith(contact, plan)
							local at = Trajectory.positionAt(traj, T0 + 0.5 + plan.flight)
							expect.truthy(
								(at - target).Magnitude < POS_EPS,
								`{tempo} dz {dz} dx {dx}: off by {(at - target).Magnitude}`
							)
						end
					end
				end
			end
			expect.truthy(rows >= 12, `enough reachable rows ({rows})`)
		end
	)

	-- T-229: the row is a function of the far spot's z; pinned 56 (60 studs: out of reach of the T-155 set), live
	-- OUT_OF_REACH_LIVE_Z (scan on today's set from (6, 6.5, -4) along z at setHitY, 1-stud steps: Quick nil from z 30,
	-- Medium from 54, High from 67; 72 is 5 studs past the last tempo's reach)
	local function outOfReachRow(farZ: number)
		do
			local contact = Vector3.new(6, 6.5, -4)
			local hitY = BotBrain.setHitY()
			-- far away: no tempo reaches it with Set.MaxSpeed
			for _, tempo in { "Quick", "Medium", "High" } do
				expect.equal(BotBrain.tempoLaunch(contact, Vector3.new(6, hitY, farZ), tempo), nil, tempo)
			end
			local near =
				BotBrain.tempoLaunch(contact, Vector3.new(6, hitY, 0), "Medium") :: BotBrain.TempoPlan
			local far =
				BotBrain.tempoLaunch(contact, Vector3.new(6, hitY, 10), "Medium") :: BotBrain.TempoPlan
			expect.truthy(near ~= nil and far ~= nil, "both reachable")
			expect.truthy(far.charge > near.charge, "the far one is charged harder")
			expect.truthy(far.look.Y < near.look.Y, "and flatter")
			expect.near(far.flight, near.flight, 1e-12)
		end
	end
	local OUT_OF_REACH_ROW =
		"tempoLaunch: out of reach -> nil (never a shorter set); a far spot is a faster set, not a shorter one"
	test(OUT_OF_REACH_ROW, function()
		outOfReachRow(56)
	end)
	test(`{OUT_OF_REACH_ROW} (live ball)`, function()
		outOfReachRow(OUT_OF_REACH_LIVE_Z)
	end)
	shortSetMutants(test, "the out-of-reach row", function(live: boolean)
		outOfReachRow(if live then OUT_OF_REACH_LIVE_Z else 56)
	end)

	-- T-229: the row is a function of its scene (contact y, the setter's power); the pinned row keeps the T-155 set's
	-- scene (y 6.5, power 1) and its teeth (the old 56 / 1.3 s); the twin runs an exhausted setter on today's set
	-- (LIVE_SET_Y, livePower(): the scan above), where its teeth are "power 1 reaches the outside at Quick".
	local function a108Row(cy: number, power: number, pinned: boolean)
		do
			local hitY = BotBrain.setHitY()
			expect.truthy(
				Tune.get("Set.TempoMedium") < Tune.get("Set.TempoHigh"),
				"medium < high (a high is the slower set)"
			)
			for _, side in { 1, -1 } do
				local s = BotTeam.setterTarget(side)
				local contact = Vector3.new(s.X, cy, s.Z)
				local function target(opt: string): Vector3
					local p = BotTeam.attackPoint(side, opt, s.Z)
					return Vector3.new(p.X, hitY, p.Z)
				end
				local oppTarget, outTarget = target("opposite"), target("outside")
				local function onTarget(plan: BotBrain.TempoPlan, at: Vector3, what: string)
					local pos = Trajectory.positionAt(setWith(contact, plan, power), T0 + 0.5 + plan.flight)
					expect.truthy((pos - at).Magnitude < POS_EPS, `side {side} {what}: on target`)
				end
				-- every tempo the opposite may use, after a good pass and after a bad one (High only)
				for _, passError in { 0, math.huge } do
					for _, tempo in BotTeam.tempoOrder("opposite", passError) do
						local plan = BotBrain.tempoLaunch(contact, oppTarget, tempo, power)
						expect.truthy(plan ~= nil, `side {side} opposite {tempo}: reachable at power {power}`)
						if plan then
							onTarget(plan, oppTarget, `opposite {tempo}`)
						end
					end
				end
				-- the outside pin (31.5 studs): High reaches it with no slide; Medium too since T-155 (63.5 reaches 62.4 at
				-- High, and any MaxSpeed that does also reaches Medium at the set hand); Quick never at its old fixed flight
				local medium0 = BotBrain.tempoLaunch(contact, outTarget, "Medium", power)
				local high = BotBrain.tempoLaunch(contact, outTarget, "High", power)
				expect.truthy(
					high ~= nil,
					`side {side} outside High: reachable at power {power} with no slide`
				)
				if high then
					onTarget(high, outTarget, "outside High")
					local speed = TouchMath.setSpeed(high.charge, TouchMath.pitchDegrees(high.look)) -- T-225: the look's full speed
					print(
						string.format(
							"    [fit] side %d y %.1f power %.2f outside at High %.2f s: %.2f of full speed %.1f",
							side,
							cy,
							power,
							high.flight,
							speed,
							TouchMath.setFullSpeed(TouchMath.pitchDegrees(high.look))
						)
					)
					if pinned then
						expect.truthy(
							speed > 56,
							"more than the old MaxSpeed: 63.5 is what makes it reachable on one ball"
						)
					end
				end
				-- T-236 part B: the Quick is a full-power set with its own flight, so it reaches the outside too (on target,
				-- charge 1); the bots never offer a pin a Quick (BotTeam.tempoOrder), a human may call one
				local quick = BotBrain.tempoLaunch(contact, outTarget, "Quick", power)
				expect.truthy(quick ~= nil, `side {side} outside Quick: a full-power Quick reaches it`)
				if quick then
					expect.near(quick.charge, 1, 1e-12, "the Quick at charge 1")
					onTarget(quick, outTarget, "outside Quick")
					expect.truthy(
						quick.flight < (medium0 :: BotBrain.TempoPlan).flight,
						"faster than the Medium"
					)
				end
				-- A-108 (a)'s out-of-reach case kept: no set reaches the outside at the old fixed Quick flight
				expect.equal(
					TouchMath.setLaunchFor(contact, outTarget, TouchMath.setTempoTime("Quick"), power),
					nil,
					`side {side} outside at the fixed Quick flight`
				)
				local medium = BotBrain.tempoLaunch(contact, outTarget, "Medium", power)
				expect.truthy(medium ~= nil, `side {side} outside Medium: reachable at power {power} (T-155)`)
				if medium then
					onTarget(medium, outTarget, "outside Medium")
				end
				if pinned then
					-- teeth: the old 1.3 s high still can't reach the outside at 56 (why A-108 (a) stays)
					expect.equal(
						TouchMath.setLaunchFor(contact, outTarget, 1.3),
						nil,
						`side {side}: 1.3 s can't reach the outside`
					)
					-- teeth: at the old MaxSpeed 56 on the one-ball feel no tempo reaches the outside
					Tune.withOverrides(
						{ ["Set.MaxSpeed"] = 56, ["Set.MaxSpeedMid"] = 56, ["Set.LiftMid"] = 0 },
						function()
							for _, tempo in { "Quick", "Medium", "High" } do
								expect.equal(
									BotBrain.tempoLaunch(contact, outTarget, tempo),
									nil,
									`side {side} MaxSpeed 56 outside {tempo}`
								)
							end
						end
					)
				else
					-- teeth (live): the exhaustion is what puts the outside Quick out of reach; a fresh setter reaches it
					expect.truthy(
						BotBrain.tempoLaunch(contact, outTarget, "Quick", 1) ~= nil,
						`side {side}: power 1 reaches the outside at Quick on today's set`
					)
				end
			end
		end
	end
	local A108_ROW =
		"A-108 (a) at MaxSpeed 63.5 (T-155 one ball; was 56): from the setter target the opposite pin is reachable at every tempo of its order; the outside at Medium and High, never Quick"
	test(A108_ROW, function()
		a108Row(6.5, 1, true)
	end)
	test(`{A108_ROW} (live ball)`, function()
		a108Row(LIVE_SET_Y, livePower(), false)
	end)
	shortSetMutants(test, "the A-108 (a) row", function(live: boolean)
		if live then
			a108Row(LIVE_SET_Y, livePower(), false)
		else
			a108Row(6.5, 1, true)
		end
	end)

	test(
		"A-116 step 2: fullHitY is the full spike's hand from Config (18.87 today), above setHitY",
		function()
			local full = BotBrain.fullHitY()
			-- A-116's hand-solved number (g 196.2, FloatTime 0.49, cut 0.5, Spike.ChargeTime 0.4) was 18.79; T-235 (FloatTime
			-- 1.085, cut 0.487) 18.41; T-234 (Spike.ChargeTime 0.57 s: the hand past the standing apex, in the float) 18.81;
			-- T-241 (standing cut 0.469929: apex 13 at 0.500 s, the hand 0.255 below it at 0.57 s) 18.75; T-263
			-- (Spike.ChargeTime 0.45 s: the hand on the rising branch, 0.130 below the 0.500 s apex) 18.87
			expect.near(full, 18.87, 0.01, "full-spike hand")
			expect.truthy(full > BotBrain.setHitY() + 3, "well above the half-charge hand")
			expect.near(
				full,
				BotBrain.STANDING_Y
					+ Config.Spike.HandUp
					+ BotBrain.rise(BotBrain.launchVy(1, false), Config.Spike.ChargeTime),
				1e-12,
				"computed from Config through BotBrain"
			)
			-- teeth: it follows the spike charge time (a shorter hold meets the ball earlier on the rise: lower)
			Tune.withOverrides({ ["Spike.ChargeTime"] = 0.2 }, function()
				expect.truthy(BotBrain.fullHitY() < full - 0.5, "follows Spike.ChargeTime")
			end)
		end
	)

	test(
		"A-116 step 2 tempoTarget: the full-spike hand where the set reaches it, else the set's reach - Ball.Diameter / 2; never below setHitY, never an option today's height lacks",
		function()
			local lowY, fullY = BotBrain.setHitY(), BotBrain.fullHitY()
			local r = Config.Ball.Diameter / 2
			local rows, full, cappedRows = 0, 0, 0
			for _, cz in { -4, 0 } do
				local contact = Vector3.new(6, 6.5, cz)
				for _, dz in { 2, 4.5, 8, 12, 18, 24, 28, 31, 34, 40 } do
					for _, dx in { 0, 4 } do
						local point = Vector3.new(contact.X + dx, 0, contact.Z + dz)
						for _, tempo in { "Quick", "Medium", "High" } do
							for _, power in { 1, Config.Stamina.ExhaustedPowerMultiplier } do
								local function reach(h: number): boolean
									return BotBrain.tempoLaunch(
										contact,
										Vector3.new(point.X, h, point.Z),
										tempo,
										power
									) ~= nil
								end
								local plan = BotBrain.tempoTarget(contact, point, tempo, power)
								local what = `cz {cz} dz {dz} dx {dx} {tempo} p {power}`
								-- the option set is exactly today's: reachable at setHitY <=> a target
								expect.equal(
									plan ~= nil,
									reach(lowY),
									`{what}: an option exactly when today's height has one`
								)
								if plan then
									rows += 1
									local y = plan.target.Y
									expect.truthy(
										plan.target.X == point.X and plan.target.Z == point.Z,
										`{what}: the hitter's point`
									)
									expect.truthy(
										y >= lowY - 1e-3 and y <= fullY + 1e-3,
										`{what}: height {y}`
									)
									-- the solved set passes it at the tempo at that power
									local traj = setWith(contact, plan, power)
									local at = Trajectory.positionAt(traj, T0 + 0.5 + plan.flight)
									expect.truthy((at - plan.target).Magnitude < POS_EPS, `{what}: on target`)
									if math.abs(y - fullY) < 1e-3 then -- float32 Vector3
										full += 1
									else
										-- capped only when the full hand is out of reach; then reach - radius, tight to the bisection
										expect.truthy(
											not reach(fullY),
											`{what}: capped only when the full hand is out of reach`
										)
										if y > lowY + 1e-3 then
											cappedRows += 1
											expect.truthy(
												reach(y + r - 1e-3),
												`{what}: the reach is above y + radius`
											)
											expect.truthy(not reach(y + r + 1e-3), `{what}: and not more`)
										end
									end
								end
							end
						end
					end
				end
			end
			expect.truthy(full >= 20, `targets at the full-spike hand ({full})`)
			expect.truthy(cappedRows >= 3, `targets capped by the set's reach ({cappedRows})`)
			print(`    {rows} reachable: full-spike hand {full}, capped {cappedRows}`)
		end
	)

	-- T-229: a function of its scene (contact y, power); pinned y 6.5 at power 1 on the T-155 set, live LIVE_SET_Y at
	-- livePower() on today's (the scan at the top of this file)
	local function reachTableRow(cy: number, power: number)
		do
			local fullY = BotBrain.fullHitY()
			for _, side in { 1, -1 } do
				local s = BotTeam.setterTarget(side)
				local contact = Vector3.new(s.X, cy, s.Z)
				for _, opt in { "middle", "opposite", "pipe", "outside" } do
					local point = BotTeam.attackPoint(side, opt, s.Z)
					for _, tempo in { "Quick", "Medium", "High" } do
						local plan = BotBrain.tempoTarget(contact, point, tempo, power)
						local line = if plan
							then string.format(
								"hand %.2f, %.2f of full speed %.1f",
								plan.target.Y,
								TouchMath.setSpeed(plan.charge, TouchMath.pitchDegrees(plan.look)),
								TouchMath.setFullSpeed(TouchMath.pitchDegrees(plan.look))
							)
							else "out of reach"
						if side == 1 then
							print(string.format(
								"    [fit] %-8s %-6s %.2f s: %s",
								opt,
								tempo,
								if plan then plan.flight else Tune.get("Set.Tempo" .. tempo), -- T-236: a Quick's own flight
								line
							))
						end
						if tempo == "Quick" then
							-- T-236 part B: a full-power Quick with its own flight reaches the full hand at every option
							expect.truthy(plan ~= nil, `side {side} {opt} Quick reachable`)
							local q = plan :: BotBrain.TempoPlan
							-- (the outside on the low tired contact is capped, the rest at the full hand)
							expect.truthy(
								q.target.Y <= fullY + 1e-3 and q.target.Y > BotBrain.setHitY(),
								`side {side} {opt} Quick at or capped under the full hand ({q.target.Y})`
							)
							if opt ~= "outside" then
								expect.near(
									q.target.Y,
									fullY,
									1e-3,
									`side {side} {opt} Quick at the full hand`
								)
							end
							expect.near(q.charge, 1, 1e-12, `side {side} {opt} Quick at charge 1`)
						elseif opt == "outside" then
							expect.truthy(plan ~= nil, `side {side} outside {tempo} reachable`)
							local y = (plan :: BotBrain.TempoPlan).target.Y
							expect.truthy(
								y < fullY - 1 and y > BotBrain.setHitY(),
								`side {side} outside {tempo} capped ({y})`
							)
						else
							expect.truthy(plan ~= nil, `side {side} {opt} {tempo} reachable`)
							expect.near(
								(plan :: BotBrain.TempoPlan).target.Y,
								fullY,
								1e-3,
								`side {side} {opt} {tempo} at the full hand`
							)
						end
					end
				end
			end
		end
	end
	local REACH_TABLE_ROW =
		"A-116 step 2 tempo reach table at MaxSpeed 63.5 (T-155; was 56): from the setter target, the full-spike hand at every option x tempo the set reaches; the outside pin at Medium and High capped"
	test(REACH_TABLE_ROW, function()
		reachTableRow(6.5, 1)
	end)
	test(`{REACH_TABLE_ROW} (live ball)`, function()
		reachTableRow(LIVE_SET_Y, livePower())
	end)
	shortSetMutants(test, "the A-116 reach table row", function(live: boolean)
		reachTableRow(if live then LIVE_SET_Y else 6.5, if live then livePower() else 1)
	end)

	-- T-229: a function of its scene: the contact heights / powers of the slide sweep, and the setter-target case
	-- (y endY at endPower) where the outside slides at Medium and High. Pinned: { 6.5, 12 } x { 1, 0.85 }, the case at
	-- y 6.5 power 1 on the T-155 set; live: LIVE_SET_Y joins the heights and livePower() the powers, the case at
	-- LIVE_SET_Y / livePower() on today's set (the scan at the top of this file).
	local function pinSlideRow(cys: { number }, powers: { number }, endY: number, endPower: number)
		do
			local fullY = BotBrain.fullHitY()
			local step = BotBrain.PIN_SLIDE_STEP
			expect.equal(Config.Bot.PinSlideMax, 8)
			local slides = 0
			for _, side in { 1, -1 } do
				local s = BotTeam.setterTarget(side)
				for _, dz in { 0, -3, 3 } do
					for _, cy in cys do
						local contact = Vector3.new(s.X, cy, s.Z + dz)
						for _, opt in { "middle", "opposite", "pipe", "outside" } do
							local pin = BotTeam.attackPoint(side, opt, contact.Z)
							local toward = if contact.Z >= pin.Z then 1 else -1
							for _, tempo in { "Quick", "Medium", "High" } do
								for _, power in powers do
									local what = `side {side} dz {dz} y {cy} {opt} {tempo} power {power}`
									local base = BotBrain.tempoTarget(contact, pin, tempo, power)
									local plan, slide =
										BotBrain.pinSlideTarget(contact, pin, tempo, power, opt)
									local baseFull = base ~= nil
										and (base :: BotBrain.TempoPlan).target.Y >= fullY - 1e-6
									if opt == "middle" or opt == "pipe" or baseFull then
										-- no slide: exactly the unslid plan
										expect.equal(slide, 0, what .. " slide")
										expect.equal(plan == nil, base == nil, what .. " same option")
										if plan and base then
											expect.near((plan.target - base.target).Magnitude, 0, 1e-9, what)
										end
										continue
									end
									-- every slid point short of the chosen one misses the full hand
									local limit = if slide > 0
										then slide - step / 2
										else Config.Bot.PinSlideMax
									for i = 1, math.floor(limit / step + 1e-9) do
										local z = pin.Z + toward * i * step
										if math.abs(z - pin.Z) <= math.abs(contact.Z - pin.Z) then
											expect.equal(
												BotBrain.tempoLaunch(
													contact,
													Vector3.new(pin.X, fullY, z),
													tempo,
													power
												),
												nil,
												`{what}: slide {i * step} reaches the full hand but was not taken`
											)
										end
									end
									if slide == 0 then
										-- no slid point reaches: the pin's own capped plan, or still nothing
										expect.equal(plan == nil, base == nil, what .. " unslid option")
										continue
									end
									slides += 1
									local p = plan :: BotBrain.TempoPlan
									-- along the net toward the setter, whole steps, within the cap and short of the setter
									expect.truthy(
										slide > 0 and slide <= Config.Bot.PinSlideMax + 1e-9,
										`{what} slide {slide}`
									)
									expect.near(
										slide / step,
										math.floor(slide / step + 0.5),
										1e-9,
										what .. " whole steps"
									)
									expect.near(p.target.X, pin.X, 1e-6, what .. " same net distance")
									expect.near(
										p.target.Z,
										pin.Z + toward * slide,
										1e-4,
										what .. " slid toward the setter"
									)
									expect.truthy(
										math.abs(p.target.Z - contact.Z) < math.abs(pin.Z - contact.Z),
										what .. " closer to the setter"
									)
									if p.target.Y < fullY - 1e-6 then
										-- capped after a slide only when the pin itself was out of reach
										expect.equal(
											base,
											nil,
											what .. " capped slide only when the pin is out of reach"
										)
										expect.truthy(
											p.target.Y >= BotBrain.setHitY() - 1e-6,
											what .. " capped >= setHitY"
										)
									end
									-- the player's set with that look + charge passes the slid point at the tempo
									local set = setWith(contact, p, power)
									local miss = (Trajectory.positionAt(set, T0 + 0.5 + p.flight) - p.target).Magnitude
									expect.truthy(miss < POS_EPS, `{what}: slid set misses by {miss}`)
								end
							end
						end
					end
				end
			end
			-- from the setter target (y endY) at endPower the outside pin slides at Medium and High to the full hand
			for _, side in { 1, -1 } do
				local s = BotTeam.setterTarget(side)
				local contact = Vector3.new(s.X, endY, s.Z)
				local pin = BotTeam.attackPoint(side, "outside", s.Z)
				for _, tempo in { "Medium", "High" } do
					local plan, slide = BotBrain.pinSlideTarget(contact, pin, tempo, endPower, "outside")
					expect.truthy(plan ~= nil and slide > 0, `side {side} outside {tempo} slides`)
					expect.near(
						(plan :: BotBrain.TempoPlan).target.Y,
						fullY,
						1e-6,
						`side {side} outside {tempo} full hand`
					)
					if side == 1 then
						print(
							string.format(
								"    [fit] outside %-6s from the setter target (y %.1f, power %.2f): slide %.1f studs, full hand",
								tempo,
								endY,
								endPower,
								slide
							)
						)
					end
				end
				-- PinSlideMax 0 = no slide (the capped High and, since T-155, the capped Medium)
				Tune.withOverrides({ ["Bot.PinSlideMax"] = 0 }, function()
					local high, sh = BotBrain.pinSlideTarget(contact, pin, "High", endPower, "outside")
					local base = BotBrain.tempoTarget(contact, pin, "High", endPower)
					expect.equal(sh, 0)
					expect.near(
						(high :: BotBrain.TempoPlan).target.Y,
						(base :: BotBrain.TempoPlan).target.Y,
						1e-9
					)
					local med, sm = BotBrain.pinSlideTarget(contact, pin, "Medium", endPower, "outside")
					local baseMed = BotBrain.tempoTarget(contact, pin, "Medium", endPower)
					expect.equal(sm, 0)
					expect.truthy(
						med ~= nil and baseMed ~= nil,
						"PinSlideMax 0: outside Medium capped, not slid"
					)
					expect.near(
						(med :: BotBrain.TempoPlan).target.Y,
						(baseMed :: BotBrain.TempoPlan).target.Y,
						1e-9
					)
				end)
			end
			print(`    {slides} slid pin plans`)
			expect.truthy(slides > 0, "slides happen")
		end
	end
	local PIN_SLIDE_ROW =
		"T-096 part 3 step 3 pinSlideTarget (A-108 (b) / A-109): a pin the tempo can't reach at the full hand slides toward the setter in 0.5 steps to the first point that does (<= Bot.PinSlideMax); middle / pipe never slide"
	local function pinSlideScene(live: boolean)
		if live then
			pinSlideRow({ LIVE_SET_Y, 6.5, 12 }, { 1, 0.85, livePower() }, LIVE_SET_Y, livePower())
		else
			pinSlideRow({ 6.5, 12 }, { 1, 0.85 }, 6.5, 1)
		end
	end
	test(PIN_SLIDE_ROW, function()
		pinSlideScene(false)
	end)
	test(`{PIN_SLIDE_ROW} (live ball)`, function()
		pinSlideScene(true)
	end)
	-- T-229 mutant: pins never slide (A-108 (b) not built: the pin's own capped plan, slide 0)
	for _, which in { "pinned", "live ball" } do
		test(`T-229 mutation: pins never slide fails the pinSlideTarget row ({which})`, function()
			local was = BotBrain.pinSlideTarget
			BotBrain.pinSlideTarget = function(
				contact: Vector3,
				point: Vector3,
				tempo: string,
				power: number?,
				_option: string
			)
				return BotBrain.tempoTarget(contact, point, tempo, power), 0
			end
			local ok = pcall(pinSlideScene, which == "live ball")
			BotBrain.pinSlideTarget = was
			expect.truthy(not ok, "the never-slide mutant is caught")
		end)
	end

	-- T-229: a function of the setter's z offsets from the setter target (powers 1 and 0.7 both). Pinned { 0, -6, 6 } on
	-- the T-155 set; on today's set every one of those is "through" at 0.7, so the live scene adds the setter 12 studs
	-- off the setter target (MAX_SET_LIVE_DZ). Scan (contact y 6.5, dz -30..30 step 2, power 0.7, both sides, ball-time
	-- speeds): no short for |dz| <= 6; from |dz| 8 the outside set away from the setter falls short (57.1 needed vs 56.5),
	-- the opposite from 16; at 12 the outside needs 59.5 vs 56.5 (10 and 14 short too): a tired setter pulled off the
	-- net's middle setting the far pin falls short at full charge.
	local function maxSetRow(dzs: { number })
		do
			local g, k = BallSim.feelFor("Set")
			-- T-229: the flight grid in ball time (maxSet's own: bounds and step / TimeScale; 1 under the pinned row's BallTime1)
			local ts = BallSim.timeScale()
			local lo, hi = Config.Set.TempoQuick / ts, Config.Set.TempoHigh / ts
			local gridStep = BotBrain.MAX_SET_GRID / ts
			local short, through = 0, 0
			local function flatLen(v: Vector3): number
				return Vector3.new(v.X, 0, v.Z).Magnitude
			end
			for _, side in { 1, -1 } do
				local s = BotTeam.setterTarget(side)
				for _, dz in dzs do
					local contact = Vector3.new(s.X, 6.5, s.Z + dz)
					for _, opt in { "middle", "opposite", "pipe", "outside" } do
						local point = BotTeam.attackPoint(side, opt, contact.Z)
						for _, power in { 1, 0.7 } do
							local what = `side {side} dz {dz} {opt} power {power}`
							local plan = BotBrain.maxSet(contact, point, power) :: BotBrain.TempoPlan
							expect.truthy(plan ~= nil, what)
							expect.equal(plan.tempo, "Max")
							expect.truthy(
								plan.flight >= lo - 1e-9 and plan.flight <= hi + 1e-9,
								what .. " flight"
							)
							expect.near(
								plan.target.Y,
								BotBrain.setHitY(),
								1e-4,
								what .. " at the hitting height"
							)
							expect.truthy(plan.charge >= 0 and plan.charge <= 1, what .. " charge")
							-- the least speed on the grid: no neighbour needs less
							local target = plan.target
							local need = BallSim.solveLaunch(contact, target, plan.flight, g, k).Magnitude
							for _, df in { -gridStep, gridStep } do
								local f = plan.flight + df
								if f >= lo - 1e-9 and f <= hi + 1e-9 then
									local m = BallSim.solveLaunch(contact, target, f, g, k).Magnitude
									expect.truthy(
										m >= need - 1e-6,
										`{what}: flight {f} needs less ({m} < {need})`
									)
								end
							end
							local set = setWith(contact, plan, power)
							-- T-225: the bound is the plan look's full speed (Tune: SetT155 pins this row); T-229: in ball time
							local full = TouchMath.setFullSpeed(TouchMath.pitchDegrees(plan.look)) * ts
							expect.truthy(
								set.v0.Magnitude <= full * power + 1e-4,
								`{what}: speed {set.v0.Magnitude}`
							)
							local at = Trajectory.positionAt(set, T0 + 0.5 + plan.flight)
							if need <= full * power then
								through += 1
								local miss = (at - target).Magnitude
								expect.truthy(miss < POS_EPS, `{what}: reachable Max set misses by {miss}`)
							else
								short += 1
								expect.near(plan.charge, 1, 1e-9, what .. " full charge when out of reach")
								expect.truthy(
									flatLen(at - contact) < flatLen(target - contact),
									what .. " short of the point"
								)
							end
						end
					end
				end
			end
			print(`    Max sets: {through} through the point, {short} short at full charge`)
			expect.truthy(through > 0 and short > 0, "both kinds")
		end
	end
	local MAX_SET_ROW =
		"T-096 part 3 step 3 maxSet (A-109 capped fall-back): the least-speed flight in [TempoQuick, TempoHigh] on a 0.01 grid; never faster than MaxSpeed x power; through the point when it can, charge 1 and short when it can't"
	local MAX_SET_LIVE_DZ = { 0, -6, 6, -12, 12 }
	test(MAX_SET_ROW, function()
		maxSetRow({ 0, -6, 6 })
	end)
	test(`{MAX_SET_ROW} (live ball)`, function()
		maxSetRow(MAX_SET_LIVE_DZ)
	end)
	-- T-229 mutant: maxSet charges for power 1 whatever the setter's power (R-148's bug on the capped fall-back)
	for _, which in { "pinned", "live ball" } do
		test(`T-229 mutation: maxSet planned at power 1 fails the maxSet row ({which})`, function()
			local was = BotBrain.maxSet
			BotBrain.maxSet = function(contact: Vector3, point: Vector3, _power: number?): BotBrain.TempoPlan?
				return was(contact, point, 1)
			end
			local ok = pcall(maxSetRow, if which == "live ball" then MAX_SET_LIVE_DZ else { 0, -6, 6 })
			BotBrain.maxSet = was
			expect.truthy(not ok, "the power-1 mutant is caught")
		end)
	end

	test(
		"A-116 step 2 setMeetTime: a set whose apex is below the hitting height is met at its own peak (apex - radius), not a made-up t + 1",
		function()
			local g, k = BallSim.feelFor("Set")
			local fullY = BotBrain.fullHitY()
			local lowY = BotBrain.setHitY()
			local r = Config.Ball.Diameter / 2
			local rows = 0
			for _, vy in { 14, 18, 22, 26, 30, 40 } do
				-- a low quick from 6.5: its apex stays under the full-spike hand
				local traj = Trajectory.new(Vector3.new(0, 6.5, 0), Vector3.new(0, vy, 20), T0, nil, g, k)
				local ta = Trajectory.apexTime(traj)
				local apexY = Trajectory.positionAt(traj, ta).Y
				if apexY < fullY then
					rows += 1
					local t = BotBrain.setMeetTime(traj, fullY)
					expect.truthy(
						t >= ta and t < ta + 0.3,
						`vy {vy}: met just after its apex ({t - ta} s), not t + 1`
					)
					expect.near(
						Trajectory.positionAt(traj, t).Y,
						apexY - r,
						1e-3,
						`vy {vy}: at apex - radius`
					)
				end
				-- a set that reaches the height: the plain descending time
				if apexY >= lowY then
					expect.equal(
						BotBrain.setMeetTime(traj, lowY),
						Trajectory.timeAtHeight(traj, lowY),
						`vy {vy}: reaches setHitY`
					)
				end
			end
			expect.truthy(rows >= 3, `low sets ({rows})`)
			-- a set with no rise at all (aimed down) still gets a real time
			local down = Trajectory.new(Vector3.new(0, 10, 0), Vector3.new(0, -5, 20), T0, nil, g, k)
			local t = BotBrain.setMeetTime(down, fullY)
			expect.truthy(t >= T0 and t < T0 + 0.5, `aimed down: {t - T0} s`)
		end
	)

	test(
		"R-148 setPower: the setter's real touch power (exhausted, Zone, a Zone that ends before the contact)",
		function()
			local cost = Config.Stamina.SetCost
			local function v(stamina: number, zoneUntil: number?): BotBrain.BotView
				return {
					id = 1,
					team = "A",
					side = -1,
					pos = Vector3.zero,
					facing = Vector3.xAxis,
					airborne = false,
					busy = false,
					stamina = stamina,
					role = "setter",
					slot = 1,
					zoneUntil = zoneUntil,
				}
			end
			local ex = Config.Stamina.ExhaustedPowerMultiplier
			local zp = Config.Zone.PowerMultiplier
			expect.equal(BotBrain.setPower(v(100), T0), 1, "fresh")
			expect.equal(BotBrain.setPower(v(cost), T0), 1, "exactly enough")
			expect.equal(BotBrain.setPower(v(cost - 0.01), T0), ex, "short -> exhausted")
			expect.near(BotBrain.setPower(v(100, T0 + 2), T0 + 1), zp, 1e-12, "Zone at the contact")
			expect.equal(BotBrain.setPower(v(100, T0 + 1), T0 + 1), 1, "Zone over at the contact (t < until)")
			expect.equal(BotBrain.setPower(v(100, 0), T0), 1, "zoneUntil 0 = none")
			-- the Zone's cost cut: stamina between the Zone cost and the full cost is still full power in the Zone
			local zoneCost = cost * Config.Zone.StaminaCostMultiplier
			if zoneCost < cost then
				expect.near(BotBrain.setPower(v(zoneCost, T0 + 2), T0), zp, 1e-12, "Zone cost covered")
				expect.equal(BotBrain.setPower(v(zoneCost, nil), T0), ex, "same stamina, no Zone")
			end
			-- every value is TouchMath.predictTouchPower's (the guess a client makes)
			for _, st in { 0, cost - 1, cost, 50 } do
				for _, zu in { nil, T0 + 5 } do
					expect.equal(
						BotBrain.setPower(v(st, zu), T0),
						TouchMath.predictTouchPower(st, cost, zu ~= nil),
						`stamina {st} zone {zu}`
					)
				end
			end
		end
	)

	test(
		"R-148 tempoLaunch at the real power: an exhausted setter's plan round-trips at 0.7; reachable at 1 not at 0.7 -> nil",
		function()
			local contact = Vector3.new(6, 6.5, -4)
			local hitY = BotBrain.setHitY()
			local ex = Config.Stamina.ExhaustedPowerMultiplier
			local zp = Config.Zone.PowerMultiplier
			local rows, lost = 0, 0
			for _, dz in { 2, 4.5, 8, 12, 18, 24, 36, 44, 52 } do
				-- T-236 part B: a Quick is charge 1 at every power (another look, not a scaled charge): QuickLaunch.spec
				for _, tempo in { "Medium", "High" } do
					local target = Vector3.new(contact.X + 4, hitY, contact.Z + dz)
					local full = BotBrain.tempoLaunch(contact, target, tempo)
					for _, power in { ex, zp } do
						local plan = BotBrain.tempoLaunch(contact, target, tempo, power)
						local look =
							TouchMath.setLaunchFor(contact, target, Tune.get("Set.Tempo" .. tempo), power)
						expect.equal(
							plan ~= nil,
							look ~= nil,
							`{tempo} dz {dz} p {power}: nil exactly when setLaunchFor is`
						)
						if plan then
							rows += 1
							-- built at that power, it passes the target at the tempo's time
							local at =
								Trajectory.positionAt(setWith(contact, plan, power), T0 + 0.5 + plan.flight)
							expect.truthy(
								(at - target).Magnitude < POS_EPS,
								`{tempo} dz {dz} p {power}: off by {(at - target).Magnitude}`
							)
							if full then
								-- same look, the charge scaled so charge speed x power is the same launch speed
								expect.truthy((plan.look - full.look).Magnitude < 1e-4, "same look")
								expect.near(
									TouchMath.setSpeed(plan.charge, TouchMath.pitchDegrees(plan.look)) * power,
									TouchMath.setSpeed(full.charge, TouchMath.pitchDegrees(full.look)),
									1e-3,
									"same launch speed"
								)
								if power > 1 then
									expect.truthy(plan.charge <= full.charge, "a Zone setter charges less")
								end
							end
						elseif full and power < 1 then
							lost += 1
							-- the full-power plan built at 0.7 falls short of the hitter's point (the bug R-148 fixes)
							local at =
								Trajectory.positionAt(setWith(contact, full, power), T0 + 0.5 + full.flight)
							expect.truthy((at - target).Magnitude > 1, "the full-power plan at 0.7 misses")
						end
					end
				end
			end
			expect.truthy(rows >= 12, `enough reachable rows ({rows})`)
			expect.truthy(lost >= 1, `some targets reachable at 1 but not at {ex} ({lost})`)
		end
	)

	test(
		"chooseSet over (hitter, tempo): fewer blockers win, the slower tempo when the faster isn't ready",
		function()
			local good = 0
			-- the same outside hitter at two tempos: the medium gives the block less time (1 blocker vs 2)
			local best = BotTeam.chooseSet({
				{ option = "outside", hitter = 4, ready = true, blockers = 1, tempo = "Medium" },
				{ option = "outside", hitter = 4, ready = true, blockers = 2, tempo = "High" },
			}, good)
			expect.equal((best :: any).tempo, "Medium")
			-- the medium isn't ready (the hitter needs the time): the high
			best = BotTeam.chooseSet({
				{ option = "outside", hitter = 4, ready = false, blockers = 1, tempo = "Medium" },
				{ option = "outside", hitter = 4, ready = true, blockers = 2, tempo = "High" },
			}, good)
			expect.equal((best :: any).tempo, "High")
			-- a quick middle with no block beats a medium outside with one
			best = BotTeam.chooseSet({
				{ option = "middle", hitter = 3, ready = true, blockers = 0, tempo = "Quick" },
				{ option = "outside", hitter = 4, ready = true, blockers = 1, tempo = "Medium" },
			}, good)
			expect.equal((best :: any).option, "middle")
			-- a bad pass still forbids the middle at any tempo
			best = BotTeam.chooseSet({
				{ option = "middle", hitter = 3, ready = true, blockers = 0, tempo = "Quick" },
				{ option = "middle", hitter = 3, ready = true, blockers = 0, tempo = "Medium" },
				{ option = "opposite", hitter = 2, ready = true, blockers = 2, tempo = "High" },
			}, Config.Bot.PassQualityRadius + 1)
			expect.equal((best :: any).option, "opposite")
		end
	)

	test(
		"MatchSim, Bot.SetByTempo 1: tempo sets are sent charged and pass their target at the tempo's time at their real power",
		function()
			local rec
			Tune.withOverrides({ ["Bot.SetByTempo"] = 1 }, function()
				rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = 8402, difficulty = 1 }, 12, "t")
			end)
			expect.equal(rec.err, nil)
			local g, k = BallSim.feelFor("Set")
			local pending: any = nil
			local tempoSets, checked, weak, strong = 0, 0, 0, 0
			local atFull, capped = 0, 0 -- A-116 step 2: target heights
			local legacy = 0 -- T-096 part 3 step 3 (A-109): sets with no tempo plan
			local lowY, fullY = BotBrain.setHitY(), BotBrain.fullHitY()
			local byTempo: { [string]: number } = {}
			for _, e in events(rec.lines) do
				if e.ev == "setcontact" then
					pending = e
				elseif e.ev == "touch" and e.kind == "Set" and e.accepted then
					local c = pending
					pending = nil
					expect.truthy(c ~= nil and c.setter == e.who, "a setcontact before every bot Set")
					if c.tempo then
						tempoSets += 1
						byTempo[c.tempo] = (byTempo[c.tempo] or 0) + 1
						expect.truthy(type(c.setCharge) == "number", "a tempo set carries its charge")
						local flight = c.setFlight :: number
						if c.tempo == "Quick" then
							-- T-236 part B: a Quick is a full-power set with its own (shorter) flight
							expect.near(c.setCharge, 1, 1e-9, "a Quick at charge 1")
							expect.truthy(
								flight > 0 and flight < Tune.get("Set.TempoQuick"),
								`a Quick's flight {flight}`
							)
						elseif c.tempo ~= "Max" then
							expect.near(
								flight,
								Tune.get("Set.Tempo" .. c.tempo),
								1e-9,
								"a tempo set's flight"
							)
						end
						local v0 = vec(e.v0)
						-- sent charged: the speed is setSpeed(charge) x power, power <= 1
						-- T-225: the full speed of the look that launched it (the lift inverted from the launch)
						local ratio = v0.Magnitude
							/ TouchMath.setSpeed(
								c.setCharge,
								TouchMath.setLookPitch(TouchMath.pitchDegrees(v0))
							)
						expect.truthy(
							ratio <= Config.Zone.PowerMultiplier + 1e-4 and ratio > 0.3,
							`charged speed ratio {ratio}`
						)
						-- R-148: at its real power (exhausted / Zone included), the ball passes the planned contact point at the
						-- tempo's time (BotBrain.setContact plans the set from where it really fires: the box entry, or the press)
						checked += 1
						if ratio < 0.999 then
							weak += 1
						elseif ratio > 1.001 then
							strong += 1
						end
						local traj = Trajectory.new(vec(e.contact), v0, 0, nil, g, k)
						local miss = (Trajectory.positionAt(traj, flight) - vec(c.setTarget)).Magnitude
						-- A-109: a "Max" set at charge 1 falls short, as a player's would; any other set passes its target
						if c.tempo ~= "Max" or c.setCharge < 1 - 1e-9 then
							expect.truthy(
								miss < POS_EPS,
								`{c.tempo} set at power {ratio} misses its target by {miss}`
							)
						end
						-- A-116 step 2: aimed at the full spike's hand, or capped by the set's reach (never below setHitY)
						local ty = vec(c.setTarget).Y
						expect.truthy(
							ty >= lowY - 1e-3 and ty <= fullY + 1e-3,
							`{c.tempo} target height {ty} outside [{lowY}, {fullY}]`
						)
						if math.abs(ty - fullY) < 1e-3 then
							atFull += 1
						else
							capped += 1
						end
					else
						legacy += 1
					end
				end
			end
			expect.truthy(tempoSets > 0, "tempo sets happen")
			expect.equal(checked, tempoSets, "every tempo set checked at its real power")
			expect.truthy(atFull > 0, "tempo sets aimed at the full spike's hand")
			-- T-096 part 3 step 3 (A-109): with the flag on no 6v6 bot set is the uncapped legacy set
			expect.equal(legacy, 0, "no legacy set with Bot.SetByTempo 1")
			print(
				`    tempo sets {tempoSets} (quick {byTempo.Quick or 0}, medium {byTempo.Medium or 0}, high {byTempo.High or 0}, max {byTempo.Max or 0}), legacy {legacy}, {weak} exhausted, {strong} in the Zone; target at the full-spike hand {atFull}, capped {capped}`
			)
		end,
		{ slow = true }
	)

	-- T-229: a function of the seed; pinned 8403 on the T-155 set (+ the pre-T-227 pass, TimeScale 1), live R148_LIVE_SEED
	-- on today's Config. Scan (seeds 8400-8519, 12 rallies each, today's Config): Zone tempo sets on 67 seeds, tired team-A
	-- tempo sets on every one, but **no tired Max set on any** (no live scene for that half: an exhausted setter's 0.7 x
	-- today's ≈ 86-95 full set reaches some tempo from every contact the match gives it; the capped fall-back is checked
	-- on the live set by the maxSet row's twin, MAX_SET_LIVE_DZ). So the twin asserts the R-148 property (every tempo set
	-- passes its target at its real power, with Zone sets and tired team-A tempo sets in the log) and not the Max counts.
	-- 8499: 17 tempo sets, 3 in the Zone. T-235 (whole-jump float): 8499 logs 0 Zone tempo sets. Re-scan 8490-8509 (row
	-- passes and the power-1 mutant fails): 8490, 8495, 8498, 8500, 8503, 8505; 8490: 11 tempo sets, 1 in the Zone, 8 tired.
	-- T-234 re-pin pass (today's Config: charge 0.57, the T-241 jump, the T-242 set / receive; hash 1cb2ec23): 8490 logs 0
	-- Zone tempo sets. Re-scan 8480-8519 (row passes and the power-1 mutant fails): 8484, 8492, 8495, 8498, 8509, 8510 (the
	-- other 34: 0 Zone tempo sets); 8492: 15 tempo sets, 1 in the Zone, 10 tired.
	local R148_LIVE_SEED = 8492
	-- T-244 batch report, slice 7 (the human's receive box, the 0.33 s jump charge, the 0.85 s buffers; hash bfbf7249): 8492
	-- logs 0 Zone tempo sets on today's box, so the (live ball) row and its mutant keep the HitPre244 pin. Re-scan 8400-8489
	-- + 8490-8493 (12 rallies, today's Config, Dec 8): a Zone tempo set on 17 of 94 (2 on 8442, 8468, 8484; 1 on the other
	-- 14), tired team-A tempo sets on all, 0 legacy sets, 0 misses, 0 Max over speed. The twin takes 8442: 14 tempo sets, 2 in
	-- the Zone, 9 tired; the power-1 mutant there: 24 tempo sets, 17 miss their target.
	local R148_LIVE_BOX_SEED = 8442
	local function r148Row(seed: number, live: boolean)
		do
			-- Team A's setters are always exhausted (power 0.7) unless they start a set with SetCost left; team B's Zone fills in
			-- two touches (power 1.15). Planned at 1 (R-148's bug), the Zone sets go long and the tired ones short.
			local function mutate(sim: any)
				for _, b in sim.bots do
					if b.team == "A" then
						local c = table.clone(b.stamina.config)
						c.RegenPerSecond = 0
						c.RechargePerSecond = 0
						b.stamina.config = c
						b.stamina.value = 0
					else
						local z = table.clone(Config.Zone)
						z.PointsPerTouch = 50
						b.zone = Zone.new(z)
					end
				end
			end
			local rec
			Tune.withOverrides({ ["Bot.SetByTempo"] = 1 }, function()
				rec = MatchRecord.record(
					{ fps = 60, teamSize = 6, seed = seed, difficulty = 1 },
					12,
					"t",
					mutate
				)
			end)
			expect.equal(rec.err, nil)
			local g, k = BallSim.feelFor("Set")
			local pending: any = nil
			local tempoSets, strong, tiredLegacy, tiredMax, tiredTempo = 0, 0, 0, 0, 0
			local optionMax = 0 -- A-109: Max sets chooseSet made for its best-valued option (the setplan names it)
			local lastPlan: { [string]: any } = {}
			for _, e in events(rec.lines) do
				if e.ev == "setplan" then
					lastPlan[e.team] = e
				elseif e.ev == "setcontact" then
					pending = e
				elseif e.ev == "touch" and e.kind == "Set" and e.accepted then
					local c = pending
					pending = nil
					if c and c.tempo then
						tempoSets += 1
						local v0 = vec(e.v0)
						-- T-225: the full speed of the look that launched it (the lift inverted from the launch)
						-- T-229: in ball time (x TimeScale: 1 under the pinned row's BallTime1), so the ratio is the touch power
						local ratio = v0.Magnitude
							/ (
								TouchMath.setSpeed(
									c.setCharge,
									TouchMath.setLookPitch(TouchMath.pitchDegrees(v0))
								) * BallSim.timeScale()
							)
						if ratio > 1.001 then
							strong += 1
						elseif c.team == "A" and c.tempo ~= "Max" and ratio < 0.999 then
							tiredTempo += 1 -- T-229: an exhausted team-A setter's tempo set (planned at its real power)
						end
						local traj = Trajectory.new(vec(e.contact), v0, 0, nil, g, k)
						local flight = c.setFlight :: number
						local miss = (Trajectory.positionAt(traj, flight) - vec(c.setTarget)).Magnitude
						if c.tempo == "Max" then
							-- A-109: never faster than the player's set at that power
							expect.truthy(
								v0.Magnitude <= Config.Set.MaxSpeed * BallSim.timeScale() * ratio + 1e-6
									and c.setCharge <= 1,
								`team {c.team} Max set speed {v0.Magnitude}`
							)
							if c.team == "A" then
								tiredMax += 1
							end
							local plan = lastPlan[c.team]
							if plan and plan.setter == c.setter and plan.tempo == "Max" and plan.option then
								-- no option of that plan had a set value (ready, and not a middle off a bad pass: BotTeam.setValue),
								-- and the set goes to the named option's own net distance
								optionMax += 1
								local bad = (tonumber(plan.passError) or -1) < 0
									or plan.passError > Config.Bot.PassQualityRadius
								for _, o in plan.options or {} do
									expect.truthy(
										(tonumber(o.slack) or -1) < 0 or (bad and o.option == "middle"),
										`team {c.team} Max set with a ready option {o.option} x {o.tempo}`
									)
								end
								local side = BotBrain.sideSign(c.team)
								local pin = BotTeam.attackPoint(side, plan.option, vec(e.contact).Z)
								expect.near(
									vec(c.setTarget).X,
									pin.X,
									1e-3,
									"Max set at its option's net distance"
								)
							end
						end
						if c.tempo ~= "Max" or c.setCharge < 1 - 1e-9 then
							expect.truthy(
								miss < POS_EPS,
								`team {c.team} {c.tempo} set at power {ratio} misses its target by {miss}`
							)
						end
					elseif c and c.team == "A" then
						tiredLegacy += 1
					end
				end
			end
			expect.truthy(strong >= 1, `Zone tempo sets happen ({strong})`)
			expect.equal(tiredLegacy, 0, "no tired team-A legacy set with the flag on")
			if live then
				expect.truthy(tiredTempo >= 1, `tired team-A tempo sets happen ({tiredTempo})`)
				print(
					`    tempo sets {tempoSets}, {strong} in the Zone, {tiredTempo} tired team-A tempo sets, {tiredMax} tired Max sets, {tiredLegacy} legacy`
				)
				return
			end
			-- T-096 part 3 step 3 (A-109): a tired setter with no reachable tempo makes the capped "Max" set, not the
			-- uncapped legacy one
			expect.truthy(
				tiredMax >= 1,
				`a tired setter with no reachable tempo makes a Max set ({tiredMax})`
			)
			expect.truthy(
				optionMax >= 1,
				`chooseSet's Max fall-back for its best-valued option ({optionMax})`
			)
			print(
				`    tempo sets {tempoSets}, {strong} in the Zone, {tiredMax} tired team-A Max sets with no reachable tempo ({optionMax} for a named option), {tiredLegacy} legacy`
			)
		end
	end
	local R148_ROW =
		"R-148 MatchSim, Bot.SetByTempo 1, tired team A (stamina 0, no regen) vs a fast Zone team B: every tempo set passes its target at its real power"
	test(R148_ROW, function()
		r148Row(8403, false)
	end, { slow = true })
	test(`{R148_ROW} (live ball)`, function()
		r148Row(R148_LIVE_SEED, true)
	end, { slow = true })
	test(`{R148_ROW} (live box)`, function()
		r148Row(R148_LIVE_BOX_SEED, true)
	end, { slow = true })
	-- T-229 mutant: R-148's bug, every set planned at power 1 (BotBrain.setPower ignores stamina and Zone)
	local r148Seeds = { pinned = 8403, ["live ball"] = R148_LIVE_SEED, ["live box"] = R148_LIVE_BOX_SEED }
	for _, which in { "pinned", "live ball", "live box" } do
		test(`T-229 mutation: sets planned at power 1 fail the R-148 MatchSim row ({which})`, function()
			local was = BotBrain.setPower
			BotBrain.setPower = function(_setter: BotBrain.BotView, _tc: number): number
				return 1
			end
			local live = which ~= "pinned"
			local ok = pcall(r148Row, r148Seeds[which], live)
			BotBrain.setPower = was
			expect.truthy(not ok, "the power-1 mutant is caught")
		end, { slow = true })
	end

	test("MatchSim, Bot.SetByTempo 0 (default): no set carries a tempo or a charge", function()
		expect.equal(Tune.get("Bot.SetByTempo"), 0)
		local rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = 8402, difficulty = 1 }, 6, "t")
		expect.equal(rec.err, nil)
		local sets = 0
		for _, e in events(rec.lines) do
			if e.ev == "setcontact" then
				sets += 1
				expect.equal(e.tempo, nil)
				expect.equal(e.setCharge, nil)
			end
		end
		expect.truthy(sets > 0, "sets happen")
	end, { slow = true })
end
