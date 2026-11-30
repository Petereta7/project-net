--!strict
-- T-096 part 3 slice 1 (human 8:20 PM: "sets are based on tempo not distance or speed"): with Bot.SetByTempo 1 a 6v6
-- bot set picks (hitter, tempo) together and sends the player's own charged set (look x charge, TouchMath.buildSet
-- with setCharge) through the hitter's contact point at the tempo's flight time. A tempo that can't reach falls back
-- to the next slower one or another hitter; never a shorter set.
--   * BotTeam.tempoOrder: middle quick -> medium; pins medium -> high (only high after a bad pass); pipe medium -> high;
--   * BotBrain.tempoLaunch: a round trip through buildSet passes the target at the flight time; out of reach -> nil;
--   * BotTeam.chooseSet over (hitter, tempo) options: fewer blockers win, a slower tempo when the faster one isn't
--     ready, a bad pass still forbids the middle;
--   * MatchSim (flag 1): every tempo set is sent charged and its ball passes its planned target at the tempo's time;
--     flag 0 sends no tempo set (the legacy path, default hashes unchanged).

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local MatchLog = require("../src/shared/MatchLog")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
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
		"MatchSim, Bot.SetByTempo 1: tempo sets are sent charged and pass their target at the tempo's time",
		function()
			local rec
			Tune.withOverrides({ ["Bot.SetByTempo"] = 1 }, function()
				rec = MatchRecord.record({ fps = 60, teamSize = 6, seed = 8402, difficulty = 1 }, 12, "t")
			end)
			expect.equal(rec.err, nil)
			local g, k = BallSim.feelFor("Set")
			local pending: any = nil
			local tempoSets, checked = 0, 0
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
						expect.truthy(ratio <= 1 + 1e-4 and ratio > 0.3, `charged speed ratio {ratio}`)
						if ratio > 0.999 then
							-- full power: the ball passes the planned contact point at the tempo's time (BotBrain.setContact plans
							-- the set from where it really fires: the box entry, or the press)
							checked += 1
							local traj = Trajectory.new(vec(e.contact), v0, 0, nil, g, k)
							local miss = (Trajectory.positionAt(traj, flight) - vec(c.setTarget)).Magnitude
							expect.truthy(miss < POS_EPS, `{c.tempo} set misses its target by {miss}`)
						end
					end
				end
			end
			expect.truthy(tempoSets > 0, "tempo sets happen")
			expect.truthy(checked > 0, "some at full power")
			print(
				`    tempo sets {tempoSets} (quick {byTempo.Quick or 0}, medium {byTempo.Medium or 0}, high {byTempo.High or 0}), {checked} at full power`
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
