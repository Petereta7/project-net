--!strict
-- T-236 part B (human 2:12 AM PST Dec 7: "a quick should always be a full power set if the bot setting is not able to
-- reach full power it should be as much charge as it can possibly achieve in that instance, im noticing that a lot of
-- the quicks im getting arent as fast"): every Quick, called or chosen, human or bot hitter, is BotBrain.quickLaunch =
-- the set at charge 1 (at the touch power) whose look is the flattest through the hitter's point
-- (TouchMath.setLookAtCharge, part C); its flight is an output, not Set.TempoQuick. When an accept rule refuses charge 1
-- (humanSet: T-238's net guard), the highest charge it passes. The called hitter meets it at its point.
-- Rows: charge 1 + the solver's flattest look + the round trip through buildSet at power 0.7 / 0.85 / 1; no earlier root
-- (an independent scan: the flattest); out of reach at charge 1 -> nil and no lower charge reaches it either (why the
-- lower charges aren't tried); the accept rule's highest passing charge (quickLaunch and humanSet's wiring); a MatchSim
-- at Bot.SetByTempo 1: every bot Quick at charge 1, faster than the old one, spiked by its team at its point.
-- Mutants (in-spec): the fixed-flight Quick (BotBrain._fixedQuickForTests) fails the charge-1 rows and the MatchSim row;
-- the lofted root (a setLookAtCharge returning the later root) fails the flattest row.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local MatchLog = require("../src/shared/MatchLog")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")

local T0 = 100
local POS_EPS = 0.05
local POWERS = { 0.7, 0.85, 1 }
local SIDE = BotBrain.sideSign("A")

-- contacts around the setter target (standing low / standing / a jump set's height)
local function contacts(): { Vector3 }
	local s = BotTeam.setterTarget(SIDE)
	local out = {}
	for _, up in { 3.5, 6, 9 } do
		table.insert(out, Vector3.new(s.X, BotBrain.STANDING_Y + up, s.Z))
	end
	return out
end

-- hitter points: every option's net point at the full hand, plus a few lateral offsets of the middle
local function targets(contact: Vector3): { Vector3 }
	local out = {}
	for _, opt in { "middle", "opposite", "outside", "pipe" } do
		local p = BotTeam.attackPoint(SIDE, opt, contact.Z)
		table.insert(out, Vector3.new(p.X, BotBrain.fullHitY(), p.Z))
	end
	local m = BotTeam.attackPoint(SIDE, "middle", contact.Z)
	for _, dz in { -6, -3, 3, 6 } do
		table.insert(out, Vector3.new(m.X, BotBrain.fullHitY(), m.Z + dz))
	end
	return out
end

-- the server's set from a ball at `contact` with the plan's look + charge at `power`
local function built(contact: Vector3, plan: BotBrain.TempoPlan, power: number): Trajectory.Trajectory
	local old = Trajectory.new(contact, Vector3.new(0, -10, 0), T0)
	return TouchMath.buildSet(old, T0, plan.look, plan.look, false, power, plan.charge)
end

-- independent of both solvers: the speed excess at flight T (solveLaunch + setLookFor + buildSet's speed)
local function excessAt(contact: Vector3, target: Vector3, charge: number, power: number, t: number): number?
	local g, k = BallSim.feelFor("Set")
	local v0 = BallSim.solveLaunch(contact, target, t, g, k)
	local look = TouchMath.setLookFor(v0.Unit)
	if look == nil then
		return nil
	end
	return v0.Magnitude - BallSim.ballSpeed(TouchMath.setSpeed(charge, TouchMath.pitchDegrees(look))) * power
end

local function chargeOneRows(): number
	local rows = 0
	for _, contact in contacts() do
		for _, target in targets(contact) do
			for _, power in POWERS do
				local plan = BotBrain.tempoLaunch(contact, target, "Quick", power)
				local look, flight = TouchMath.setLookAtCharge(contact, target, 1, power)
				expect.equal(plan ~= nil, look ~= nil, "nil exactly when charge 1 has no look")
				if plan then
					rows += 1
					expect.equal(plan.tempo, "Quick")
					expect.near(plan.charge, 1, 1e-12, "charge 1")
					expect.truthy(
						(plan.look - (look :: Vector3)).Magnitude < 1e-9,
						"the solver's flattest look"
					)
					expect.near(
						plan.flight,
						flight :: number,
						1e-12,
						"the flight is the solver's (an output)"
					)
					local at = Trajectory.positionAt(built(contact, plan, power), T0 + plan.flight)
					expect.truthy(
						(at - target).Magnitude < POS_EPS,
						`round trip at power {power}: off by {(at - target).Magnitude}`
					)
				end
			end
		end
	end
	return rows
end

-- the plan's flight is the first root: every flight before it needs more speed than the set has at that look
local function flattestRows(): number
	local rows = 0
	for _, contact in contacts() do
		for _, target in targets(contact) do
			local plan = BotBrain.tempoLaunch(contact, target, "Quick", 1)
			if plan then
				rows += 1
				local t = 0.002
				while t < plan.flight - 0.004 do
					local f = excessAt(contact, target, 1, 1, t)
					expect.truthy(f == nil or f > 0, `an earlier root at {t} s (plan {plan.flight} s)`)
					t += 0.002
				end
			end
		end
	end
	return rows
end

-- the later (lofted) root of setLookAtCharge's excess: the mutant solver
local function loftedSolver(
	contact: Vector3,
	target: Vector3,
	charge: number,
	power: number?
): (Vector3?, number?)
	local p = power or 1
	local _, first = TouchMath.setLookAtCharge(contact, target, charge, p)
	if first == nil then
		return nil, nil
	end
	local prev = excessAt(contact, target, charge, p, first + 0.01)
	local t = first + 0.01
	while t < 8 do
		local nt = t + 0.01
		local f = excessAt(contact, target, charge, p, nt)
		if prev ~= nil and f ~= nil and (prev > 0) ~= (f > 0) then
			local g, k = BallSim.feelFor("Set")
			local v0 = BallSim.solveLaunch(contact, target, nt, g, k)
			return TouchMath.setLookFor(v0.Unit), nt
		end
		prev, t = f, nt
	end
	return nil, nil
end

local function quickMatch(seed: number): { [string]: number }
	local rec
	Tune.withOverrides({ ["Bot.SetByTempo"] = 1 }, function()
		rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = seed, difficulty = 1 }, 10, "t")
	end)
	expect.equal(rec.err, nil)
	local evs = {}
	for _, l in rec.lines do
		table.insert(evs, MatchLog.decode(l))
	end
	local n = { quick = 0, low = 0, slowFlight = 0, spiked = 0, atPoint = 0, worst = 0 }
	for i, e in evs do
		if e.ev == "setcontact" and e.tempo == "Quick" then
			n.quick += 1
			if e.setCharge < 1 - 1e-9 then
				n.low += 1
			end
			if e.setFlight >= Tune.get("Set.TempoQuick") then
				n.slowFlight += 1
			end
			local tSet: number? = nil
			for j = i + 1, #evs do
				local x = evs[j]
				if x.ev == "touch" and x.accepted then
					if tSet == nil then
						if x.kind ~= "Set" then
							break
						end
						tSet = x.t
					else
						if x.kind == "Spike" and x.team == e.team then
							n.spiked += 1
							local d = x.t - ((tSet :: number) + e.setFlight)
							n.worst = math.max(n.worst, math.abs(d))
							-- met at the point: from one frame before it to one grid step + two frames after it
							if d >= -1 / 60 - 1e-6 and d <= BotBrain.ATTACK_STEP + 2 / 60 + 1e-6 then
								n.atPoint += 1
							end
						end
						break
					end
				end
			end
		end
	end
	return n
end

return function(test)
	test(
		"T-236 part B: every Quick is charge 1 at the solver's flattest look; it round-trips at power 0.7 / 0.85 / 1",
		function()
			local rows = chargeOneRows()
			print(`    {rows} reachable (contact, point, power) rows`)
			expect.truthy(rows >= 60, `rows ({rows})`)
			-- the middle Quick from the setter target is much faster than the old fixed one
			for _, contact in contacts() do
				local m = BotTeam.attackPoint(SIDE, "middle", contact.Z)
				local plan = BotBrain.tempoLaunch(
					contact,
					Vector3.new(m.X, BotBrain.fullHitY(), m.Z),
					"Quick",
					1
				) :: BotBrain.TempoPlan
				print(
					string.format(
						"    middle Quick from y %.1f: flight %.3f s (old %.3f s), look pitch %.1f deg",
						contact.Y,
						plan.flight,
						TouchMath.setTempoTime("Quick"),
						TouchMath.pitchDegrees(plan.look)
					)
				)
				expect.truthy(plan.flight < TouchMath.setTempoTime("Quick") / 2, "the middle Quick is fast")
			end
		end
	)

	test("T-236 mutation: the fixed-flight Quick fails the charge-1 row", function()
		BotBrain._fixedQuickForTests = true
		local ok = pcall(chargeOneRows)
		BotBrain._fixedQuickForTests = false
		expect.equal(ok, false, "the old tempo charge is caught")
	end)

	test(
		"T-236 part B: the Quick is the flattest set (no earlier flight passes the point at charge 1)",
		function()
			local rows = flattestRows()
			print(`    {rows} points scanned at 0.002 s`)
			expect.truthy(rows >= 20, `rows ({rows})`)
		end
	)

	test("T-236 mutation: the lofted root fails the flattest row", function()
		local was = TouchMath.setLookAtCharge;
		(TouchMath :: any).setLookAtCharge = loftedSolver
		local ok = pcall(flattestRows);
		(TouchMath :: any).setLookAtCharge = was
		expect.equal(ok, false, "the lofted Quick is caught")
	end)

	test("T-236 part B: out of reach at charge 1 -> nil, and no lower charge reaches it either", function()
		local rows, nearRows = 0, 0
		for _, contact in contacts() do
			for _, yaw in { 0, 40, 90, 140 } do
				local dir = Vector3.new(math.cos(math.rad(yaw)) * SIDE, 0, math.sin(math.rad(yaw)))
				-- the last reachable distance along `dir` at the full hand (1-stud scan), then just past it
				local last = 0
				for d = 2, 140 do
					local tgt = Vector3.new(contact.X, BotBrain.fullHitY(), contact.Z) + dir * d
					if BotBrain.quickLaunch(contact, tgt, 1) then
						last = d
					end
				end
				if last == 0 or last >= 140 then
					continue
				end
				nearRows += 1
				local near = Vector3.new(contact.X, BotBrain.fullHitY(), contact.Z) + dir * last
				expect.truthy(BotBrain.quickLaunch(contact, near, 1) ~= nil, "found just inside the reach")
				for _, extra in { 1, 4, 15 } do
					local far = Vector3.new(contact.X, BotBrain.fullHitY(), contact.Z) + dir * (last + extra)
					rows += 1
					expect.equal(BotBrain.quickLaunch(contact, far, 1), nil, "nil past the reach")
					for c = 0.05, 0.951, 0.05 do
						local look = TouchMath.setLookAtCharge(contact, far, c, 1)
						expect.equal(
							look,
							nil,
							`charge {c} reaches what charge 1 can't ({last + extra} studs)`
						)
					end
				end
			end
		end
		print(`    {nearRows} directions, {rows} points past the charge-1 reach: no lower charge reaches any`)
		expect.truthy(rows >= 12, `rows ({rows})`)
	end)

	test(
		"T-236 part B: an accept rule refusing charge 1 gets the highest charge it passes (to 0.05 / 2^8)",
		function()
			local contact = contacts()[2]
			local m = BotTeam.attackPoint(SIDE, "middle", contact.Z)
			local target = Vector3.new(m.X, BotBrain.fullHitY(), m.Z + 3)
			local res = 0.05 / 2 ^ BotBrain.QUICK_CHARGE_BISECT
			for _, cap in { 0.97, 0.63, 0.31 } do
				local plan = BotBrain.quickLaunch(contact, target, 0.85, function(p)
					return p.charge <= cap
				end)
				expect.truthy(plan ~= nil, `cap {cap}: a plan`)
				local q = plan :: BotBrain.TempoPlan
				expect.truthy(
					q.charge <= cap + 1e-12 and q.charge > cap - res - 1e-9,
					`cap {cap}: charge {q.charge}`
				)
				local at = Trajectory.positionAt(built(contact, q, 0.85), T0 + q.flight)
				expect.truthy((at - target).Magnitude < POS_EPS, `cap {cap}: passes the point`)
				expect.truthy(
					q.flight > (BotBrain.quickLaunch(contact, target, 0.85) :: BotBrain.TempoPlan).flight,
					"slower than charge 1"
				)
			end
			expect.equal(
				BotBrain.quickLaunch(contact, target, 0.85, function()
					return false
				end),
				nil,
				"nothing passes: nil (the next tempo)"
			)
			expect.equal(
				BotBrain.quickLaunch(contact, target, 0.85, function(p)
					return p.charge < 0.04
				end),
				nil,
				"only under the lowest step passes: nil"
			)
		end
	)

	test(
		"T-236 part B: humanSet's Quick is charge 1, else the highest charge T-238's guard passes",
		function()
			local s = BotTeam.setterTarget(SIDE)
			local contact = Vector3.new(s.X, BotBrain.STANDING_Y + 6, s.Z)
			local start = contact + Vector3.new(SIDE * 20, 6, 6)
			local g, k = BallSim.feelFor("Receive")
			local pass = Trajectory.new(start, BallSim.solveLaunch(start, contact, 0.9, g, k), T0, nil, g, k)
			local at = T0 + 0.9
			local rows = 0
			for _, z in { -20, -8, 0, 8, 20 } do
				local plan, depth = BotBrain.humanSet(pass, at, contact, z, "Quick", 1, SIDE, 4)
				expect.truthy(plan ~= nil, `z {z}: a Quick`)
				local q = plan :: BotBrain.TempoPlan
				rows += 1
				expect.near(q.charge, 1, 1e-12, `z {z}: charge 1`)
				expect.near(depth :: number, BotBrain.humanNetDistance(), 1e-9, "tight")
				-- a guard that refuses every set over 0.8 charge (a stand-in: today's guard passes charge 1 here)
				local was, wasSet = BotBrain.setOverBeforePoint, BotBrain.calledSet
				local lastCharge = 1
				BotBrain.calledSet = function(
					traj: Trajectory.Trajectory,
					pl: BotBrain.TempoPlan
				): Trajectory.Trajectory?
					lastCharge = pl.charge
					return wasSet(traj, pl)
				end
				BotBrain.setOverBeforePoint = function(
					path: Trajectory.Trajectory,
					side: number,
					tPoint: number
				): boolean
					return lastCharge > 0.8 + 1e-9 or was(path, side, tPoint)
				end
				local ok, capped = pcall(BotBrain.humanSet, pass, at, contact, z, "Quick", 1, SIDE, 4)
				BotBrain.setOverBeforePoint, BotBrain.calledSet = was, wasSet
				expect.truthy(ok, tostring(capped))
				expect.truthy(capped ~= nil, `z {z}: a capped Quick`)
				local c = capped :: BotBrain.TempoPlan
				expect.truthy(
					c.charge <= 0.8 + 1e-12
						and c.charge > 0.8 - 0.05 / 2 ^ BotBrain.QUICK_CHARGE_BISECT - 1e-9,
					`z {z}: the highest charge under the guard ({c.charge})`
				)
				local top =
					Trajectory.positionAt(BotBrain.calledSet(pass, c) :: Trajectory.Trajectory, at + c.flight)
				expect.near(top.Y, BotBrain.humanHitY(), 1e-3, "still at the top of his hitbox")
			end
			expect.truthy(rows >= 5, `rows ({rows})`)
		end
	)

	test(
		"T-236 part B MatchSim (Bot.SetByTempo 1, seed 8500): every bot Quick is charge 1, faster than the old one, spiked by its team at its point",
		function()
			local n = quickMatch(8500)
			print(
				string.format(
					"    %d Quicks: %d under charge 1, %d at the old flight or slower; %d spiked by the team, %d at the point (worst %.3f s)",
					n.quick,
					n.low,
					n.slowFlight,
					n.spiked,
					n.atPoint,
					n.worst
				)
			)
			expect.truthy(n.quick >= 5, `Quicks ({n.quick})`)
			expect.equal(n.low, 0, "every Quick at charge 1")
			expect.equal(n.slowFlight, 0, "every Quick faster than Set.TempoQuick")
			expect.equal(n.spiked, n.quick, "every Quick spiked by its team")
			expect.equal(n.atPoint, n.quick, "at its point")
		end,
		{ slow = true }
	)

	test("T-236 mutation: the fixed-flight Quick fails the MatchSim row", function()
		BotBrain._fixedQuickForTests = true
		local ok, n = pcall(quickMatch, 8500)
		BotBrain._fixedQuickForTests = false
		expect.truthy(ok, tostring(n))
		local m = n :: { [string]: number }
		print(`    fixed-flight Quick: {m.quick} Quicks, {m.low} under charge 1`)
		expect.truthy(m.quick < 5 or m.low > 0, "the mutant fails the row")
	end, { slow = true })
end
