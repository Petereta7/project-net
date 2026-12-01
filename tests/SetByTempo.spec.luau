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

return function(test)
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
						local look, charge =
							TouchMath.setLaunchFor(contact, target, Tune.get("Set.Tempo" .. tempo))
						expect.equal(
							plan ~= nil,
							look ~= nil,
							`{tempo} dz {dz} dx {dx}: nil exactly when setLaunchFor is`
						)
						if plan then
							rows += 1
							expect.equal(plan.tempo, tempo)
							expect.near(plan.flight, Tune.get("Set.Tempo" .. tempo), 1e-12)
							expect.near(plan.charge, charge :: number, 1e-12)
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

	test(
		"tempoLaunch: out of reach -> nil (never a shorter set); a far spot is a faster set, not a shorter one",
		function()
			local contact = Vector3.new(6, 6.5, -4)
			local hitY = BotBrain.setHitY()
			-- 60 studs away: no tempo reaches it with Set.MaxSpeed
			for _, tempo in { "Quick", "Medium", "High" } do
				expect.equal(BotBrain.tempoLaunch(contact, Vector3.new(6, hitY, 56), tempo), nil, tempo)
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
	)

	test(
		"A-108 (a) at MaxSpeed 56: from the setter target the opposite pin is reachable at every tempo of its order; the outside at High (1.05) only",
		function()
			local hitY = BotBrain.setHitY()
			expect.truthy(
				Tune.get("Set.TempoMedium") < Tune.get("Set.TempoHigh"),
				"medium < high (a high is the slower set)"
			)
			for _, side in { 1, -1 } do
				local s = BotTeam.setterTarget(side)
				local contact = Vector3.new(s.X, 6.5, s.Z)
				local function target(opt: string): Vector3
					local p = BotTeam.attackPoint(side, opt, s.Z)
					return Vector3.new(p.X, hitY, p.Z)
				end
				local oppTarget, outTarget = target("opposite"), target("outside")
				local function onTarget(plan: BotBrain.TempoPlan, at: Vector3, what: string)
					local pos = Trajectory.positionAt(setWith(contact, plan), T0 + 0.5 + plan.flight)
					expect.truthy((pos - at).Magnitude < POS_EPS, `side {side} {what}: on target`)
				end
				-- every tempo the opposite may use, after a good pass and after a bad one (High only)
				for _, passError in { 0, math.huge } do
					for _, tempo in BotTeam.tempoOrder("opposite", passError) do
						local plan = BotBrain.tempoLaunch(contact, oppTarget, tempo)
						expect.truthy(plan ~= nil, `side {side} opposite {tempo}: reachable at power 1`)
						if plan then
							onTarget(plan, oppTarget, `opposite {tempo}`)
						end
					end
				end
				-- the outside pin (31.5 studs): High reaches it with no slide; Quick / Medium don't (it needs >= 0.82 s)
				local high = BotBrain.tempoLaunch(contact, outTarget, "High")
				expect.truthy(high ~= nil, `side {side} outside High: reachable at power 1 with no slide`)
				if high then
					onTarget(high, outTarget, "outside High")
					local speed = TouchMath.setSpeed(high.charge)
					print(
						string.format(
							"    [fit] side %d outside at High %.2f s: %.2f of MaxSpeed %.0f",
							side,
							high.flight,
							speed,
							Config.Set.MaxSpeed
						)
					)
					expect.truthy(speed > 51, "more than the old MaxSpeed: 56 is what makes it reachable")
				end
				for _, tempo in { "Quick", "Medium" } do
					expect.equal(
						BotBrain.tempoLaunch(contact, outTarget, tempo),
						nil,
						`side {side} outside {tempo}`
					)
				end
				-- teeth: the old 1.3 s high still can't reach the outside at 56 (why A-108 (a) stays)
				expect.equal(
					TouchMath.setLaunchFor(contact, outTarget, 1.3),
					nil,
					`side {side}: 1.3 s can't reach the outside`
				)
				-- teeth: at the old MaxSpeed 51 no tempo reaches the outside
				Tune.withOverrides({ ["Set.MaxSpeed"] = 51 }, function()
					for _, tempo in { "Quick", "Medium", "High" } do
						expect.equal(
							BotBrain.tempoLaunch(contact, outTarget, tempo),
							nil,
							`side {side} MaxSpeed 51 outside {tempo}`
						)
					end
				end)
			end
		end
	)

	test(
		"A-116 step 2: fullHitY is the full spike's hand from Config (18.79 today), above setHitY",
		function()
			local full = BotBrain.fullHitY()
			-- A-116's hand-solved number (g 196.2, FloatTime 0.49, cut 0.5, Spike.ChargeTime 0.4)
			expect.near(full, 18.79, 0.01, "full-spike hand")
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

	test(
		"A-116 step 2 tempo reach table at MaxSpeed 56: from the setter target, the full-spike hand at every option x tempo the set reaches; the outside pin at High capped",
		function()
			local fullY = BotBrain.fullHitY()
			for _, side in { 1, -1 } do
				local s = BotTeam.setterTarget(side)
				local contact = Vector3.new(s.X, 6.5, s.Z)
				for _, opt in { "middle", "opposite", "pipe", "outside" } do
					local point = BotTeam.attackPoint(side, opt, s.Z)
					for _, tempo in { "Quick", "Medium", "High" } do
						local plan = BotBrain.tempoTarget(contact, point, tempo)
						local line = if plan
							then string.format(
								"hand %.2f, %.2f of MaxSpeed %.0f",
								plan.target.Y,
								TouchMath.setSpeed(plan.charge),
								Config.Set.MaxSpeed
							)
							else "out of reach"
						if side == 1 then
							print(
								string.format(
									"    [fit] %-8s %-6s %.2f s: %s",
									opt,
									tempo,
									Tune.get("Set.Tempo" .. tempo),
									line
								)
							)
						end
						if opt == "outside" or (opt == "opposite" and tempo == "Quick") then
							if tempo == "High" then
								expect.truthy(plan ~= nil, `side {side} outside High reachable`)
								local y = (plan :: BotBrain.TempoPlan).target.Y
								expect.truthy(
									y < fullY - 1 and y > BotBrain.setHitY(),
									`side {side} outside High capped ({y})`
								)
							else
								expect.equal(plan, nil, `side {side} {opt} {tempo}`)
							end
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
	)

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
			for _, dz in { 2, 4.5, 8, 12, 18, 24 } do
				for _, tempo in { "Quick", "Medium", "High" } do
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
									TouchMath.setSpeed(plan.charge) * power,
									TouchMath.setSpeed(full.charge),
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
						local flight = Tune.get("Set.Tempo" .. c.tempo)
						local v0 = vec(e.v0)
						-- sent charged: the speed is setSpeed(charge) x power, power <= 1
						local ratio = v0.Magnitude / TouchMath.setSpeed(c.setCharge)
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
						expect.truthy(
							miss < POS_EPS,
							`{c.tempo} set at power {ratio} misses its target by {miss}`
						)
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
					end
				end
			end
			expect.truthy(tempoSets > 0, "tempo sets happen")
			expect.equal(checked, tempoSets, "every tempo set checked at its real power")
			expect.truthy(atFull > 0, "tempo sets aimed at the full spike's hand")
			print(
				`    tempo sets {tempoSets} (quick {byTempo.Quick or 0}, medium {byTempo.Medium or 0}, high {byTempo.High or 0}), {weak} exhausted, {strong} in the Zone; target at the full-spike hand {atFull}, capped {capped}`
			)
		end,
		{ slow = true }
	)

	test(
		"R-148 MatchSim, Bot.SetByTempo 1, tired team A (stamina 0, no regen) vs a fast Zone team B: every tempo set passes its target at its real power",
		function()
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
					{ fps = 60, teamSize = 6, seed = 8403, difficulty = 1 },
					12,
					"t",
					mutate
				)
			end)
			expect.equal(rec.err, nil)
			local g, k = BallSim.feelFor("Set")
			local pending: any = nil
			local tempoSets, strong, tiredLegacy = 0, 0, 0
			for _, e in events(rec.lines) do
				if e.ev == "setcontact" then
					pending = e
				elseif e.ev == "touch" and e.kind == "Set" and e.accepted then
					local c = pending
					pending = nil
					if c and c.tempo then
						tempoSets += 1
						local v0 = vec(e.v0)
						local ratio = v0.Magnitude / TouchMath.setSpeed(c.setCharge)
						if ratio > 1.001 then
							strong += 1
						end
						local traj = Trajectory.new(vec(e.contact), v0, 0, nil, g, k)
						local flight = Tune.get("Set.Tempo" .. c.tempo)
						local miss = (Trajectory.positionAt(traj, flight) - vec(c.setTarget)).Magnitude
						expect.truthy(
							miss < POS_EPS,
							`team {c.team} {c.tempo} set at power {ratio} misses its target by {miss}`
						)
					elseif c and c.team == "A" then
						tiredLegacy += 1
					end
				end
			end
			expect.truthy(strong >= 1, `Zone tempo sets happen ({strong})`)
			expect.truthy(
				tiredLegacy >= 1,
				`a tired setter with no reachable tempo falls back ({tiredLegacy})`
			)
			print(
				`    tempo sets {tempoSets}, {strong} in the Zone, {tiredLegacy} tired team-A sets with no reachable tempo`
			)
		end,
		{ slow = true }
	)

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
