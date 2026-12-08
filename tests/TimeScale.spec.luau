--!strict
-- T-140 (human 7:47 AM Dec 1: "make the ball travel 30 percent slower"): Ball.TimeScale s. Every touch kind and the
-- toss, built at the default s, draws the s = 1 path point for point at t / s (same landing, flight x 1 / s); tempo
-- heights unchanged; the knob is live (TuneList, owner set / reset round-trip); the ball-physics editor readout shows
-- the slower flight; the dead ball keeps the slower time.

local BallPhysicsEdit = require("../src/shared/BallPhysicsEdit")
local BallPhysicsEditorModel = require("../src/shared/BallPhysicsEditorModel")
local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config") :: any
local DeadBall = require("../src/shared/DeadBall")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

type Trajectory = Trajectory.Trajectory

local S = Config.Ball.TimeScale
local EPS = 0.01 -- studs (the task's bound)
local FLOOR = function()
	return BallSim.floorContactY()
end

local function at(s: number, fn: () -> any): any
	return Tune.withOverrides({ ["Ball.TimeScale"] = s }, fn)
end

-- The incoming ball through `contact` at t = 0 (a served ball from the far side), in the current scale's time.
local function incoming(contact: Vector3, kind: string?): Trajectory
	local g, k = BallSim.feelFor((kind or "Serve") :: any)
	local from = Vector3.new(30, 9, -2)
	local flight = BallSim.flightTime(1.1)
	local v0 = BallSim.solveLaunch(from, contact, flight, g, k)
	local whole = Trajectory.new(from, v0, -flight, nil, g, k)
	return whole
end

-- Build `make()` at s = 1 and at s = S, then compare: p_S(t / S) = p_1(t) at 40 times over the s = 1 flight, the
-- landing point equal, the landing time x 1 / S (both measured from t0, the touch).
local function samePath(what: string, make: () -> Trajectory)
	local a: Trajectory = at(1, make)
	local b: Trajectory = at(S, make)
	local landA, posA = Trajectory.landing(a, FLOOR())
	local landB, posB = Trajectory.landing(b, FLOOR())
	local flightA, flightB = landA - a.t0, landB - b.t0
	expect.truthy(flightA > 0.05, `{what}: a real flight ({flightA})`)
	for i = 0, 40 do
		local t = flightA * i / 40
		local pa = Trajectory.positionAt(a, a.t0 + t)
		local pb = Trajectory.positionAt(b, b.t0 + t / S)
		expect.truthy(
			(pa - pb).Magnitude <= EPS,
			`{what}: at t {t} s the paths differ by {(pa - pb).Magnitude}`
		)
	end
	expect.truthy((posA - posB).Magnitude <= EPS, `{what}: landing {posA} vs {posB}`)
	expect.near(flightB, flightA / S, 1e-3, `{what}: flight x 1 / s`)
end

local CONTACT = Vector3.new(-14, 6.5, 3)
local LOOK = Vector3.new(1, 0, 0.2).Unit

return function(test)
	-- T-226: rows replaying scenes / log cases / MatchSim counts found on the spike before T-226 (tests/SpikePre226)
	test = require("./SpikePre226")(test, {
		"T-140 mutation: speed-only scaling (launch x s, gravity / drag left at s 1) lands short, and samePath's bound catches it",
		"T-229 mutation: feelFor at s 1 fails the speed-only row",
	})
	test(
		"T-140 / T-155: Ball.TimeScale default 0.85 (was 0.7), listed live (TuneList range around 1), owner set / reset round-trips",
		function()
			expect.near(S, 0.85, 1e-12, "default (T-155)")
			local entry: any = nil
			for _, e in TuneList.Entries do
				if e.path == "Ball.TimeScale" then
					entry = e
				end
			end
			expect.truthy(entry, "TuneList entry")
			expect.truthy(entry.min <= 0.7 and entry.max >= 1, "range holds 0.7, 0.85 and 1")
			local ok = Tune.set("Ball.TimeScale", 1)
			expect.truthy(ok, "set 1")
			local g1 = BallSim.feelFor("Spike")
			Tune.reset("Ball.TimeScale")
			local g07 = BallSim.feelFor("Spike")
			expect.near(g07 / g1, S * S, 1e-12, "gravity x s^2 after the reset")
			expect.near(Tune.get("Ball.TimeScale"), S, 1e-12, "reset -> default")
			local _, clamped = Tune.set("Ball.TimeScale", 0)
			Tune.reset("Ball.TimeScale")
			expect.truthy(
				clamped == entry.min,
				`0 clamps to the range's floor ({clamped}); the scale is never <= 0`
			)
		end
	)

	test("T-140: feelFor = gravity x s^2, drag x s for every kind; flightTime / s; ballSpeed x s", function()
		for _, kind in { "Serve", "Receive", "Set", "Spike", "Feint", "Block", "Dive", "Toss" } do
			local g1, k1 = at(1, function()
				return BallSim.feelFor(kind :: any)
			end)
			local gs, ks = BallSim.feelFor(kind :: any)
			expect.near(gs, g1 * S * S, 1e-9, `{kind} gravity`)
			expect.near(ks, k1 * S, 1e-12, `{kind} drag`)
		end
		expect.near(BallSim.flightTime(1.7), 2, 1e-12, "1.7 / 0.85")
		expect.near(BallSim.ballSpeed(100), 85, 1e-12, "100 x 0.85")
	end)

	test(
		"T-140: receive / set (charge + legacy) / spike / feint paths at s 0.7 = s 1 at t / s, same landing",
		function()
			samePath("receive", function()
				return TouchMath.buildReceive(incoming(CONTACT), 0, LOOK, Vector3.new(1, 0.6, 0.2), 0.6, 0, 1)
			end)
			samePath("set (charge)", function()
				return TouchMath.buildSet(incoming(CONTACT), 0, LOOK, Vector3.new(0.4, 1, 0.1), false, 1, 0.7)
			end)
			samePath("set (legacy)", function()
				return TouchMath.buildSet(incoming(CONTACT), 0, LOOK, Vector3.new(0.4, 1, 0.1), false, 1, nil)
			end)
			local hit = Vector3.new(-3, 10.5, 2)
			samePath("spike", function()
				return TouchMath.buildSpike(incoming(hit), 0, Vector3.new(1, -0.35, 0.15), 0.8, 1)
			end)
			samePath("feint", function()
				return TouchMath.buildFeint(incoming(hit), 0, LOOK, Vector3.new(1, 0, -0.3))
			end)
			samePath("spike to a point", function()
				local traj, why =
					TouchMath.buildSpikeTo(Vector3.new(-1.5, 13, 2), Vector3.new(24, 0, -5), 1, -1, 0)
				expect.truthy(traj, `spike to a point: {why}`)
				return traj :: Trajectory
			end)
		end
	)

	-- The speed-only mutation row as a function of its scene (T-229: the pinned row keeps hit (-3, 10.5, 2) aimed -0.35 on
	-- the pre-T-226 spike).
	local function speedOnlyRow(hit: Vector3, aim: Vector3)
		local make = function()
			return TouchMath.buildSpike(incoming(hit), 0, aim, 0.8, 1)
		end
		local a: Trajectory = at(1, make)
		local g1, k1 = at(1, function()
			return BallSim.feelFor("Spike")
		end)
		local mutant = Trajectory.new(a.p0, a.v0 * S, a.t0, nil, g1, k1)
		local _, landA = Trajectory.landing(a, FLOOR())
		local _, landM = Trajectory.landing(mutant, FLOOR())
		local flatA = Vector3.new(landA.X - a.p0.X, 0, landA.Z - a.p0.Z).Magnitude
		local flatM = Vector3.new(landM.X - a.p0.X, 0, landM.Z - a.p0.Z).Magnitude
		expect.truthy(flatM < flatA - 1, `short landing: {flatM} vs {flatA} studs`)
		expect.truthy((landM - landA).Magnitude > EPS, "outside the 0.01 path bound")
		-- the real scaled spike (gravity x s^2, drag x s) lands on the s 1 point
		local b: Trajectory = make()
		local _, landB = Trajectory.landing(b, FLOOR())
		expect.truthy(
			(landB - landA).Magnitude <= EPS,
			`scaled spike lands at the s 1 point ({landB} vs {landA})`
		)
	end
	local PINNED_HIT, PINNED_AIM = Vector3.new(-3, 10.5, 2), Vector3.new(1, -0.35, 0.15)
	-- T-229 live twin. Scan (hit y 10.5 / 13 / 15 / 17 / 19 x aim y -0.35 / -0.25 / -0.15 / -0.1 / -0.05 / 0, 5:15 PM Dec 6): on
	-- the T-226 spike the pinned scene's mutant lands only 0.83 short (under the row's 1-stud margin); every other cell
	-- lands 1.21 .. 16.29 short, the scaled spike on the s 1 point (0.000) everywhere. The twin is a full-jump-height
	-- contact (y 17) aimed -0.25: 3.27 short of 49.69 studs, landing in the court, interior on all sides.
	local LIVE_HIT, LIVE_AIM = Vector3.new(-3, 17, 2), Vector3.new(1, -0.25, 0.15)
	test(
		"T-140 mutation: speed-only scaling (launch x s, gravity / drag left at s 1) lands short, and samePath's bound catches it",
		function()
			speedOnlyRow(PINNED_HIT, PINNED_AIM)
		end
	)
	test(
		"T-140 mutation: speed-only scaling (launch x s, gravity / drag left at s 1) lands short, and samePath's bound catches it (live ball)",
		function()
			speedOnlyRow(LIVE_HIT, LIVE_AIM)
		end
	)
	-- T-229 mutant: feelFor ignores Ball.TimeScale (gravity / drag at s 1 while the launch still scales): the real spike is
	-- the speed-only one, so "the scaled spike lands at the s 1 point" fails on both scenes.
	local function unscaledFeelMutant(hit: Vector3, aim: Vector3)
		local orig = BallSim.feelFor
		BallSim.feelFor = function(kind: any): (number, number)
			return Tune.withOverrides({ ["Ball.TimeScale"] = 1 }, orig, kind)
		end
		local ok = pcall(speedOnlyRow, hit, aim)
		BallSim.feelFor = orig
		expect.equal(ok, false, "the speed-only row fails when feelFor ignores the time scale")
	end
	test("T-229 mutation: feelFor at s 1 fails the speed-only row", function()
		unscaledFeelMutant(PINNED_HIT, PINNED_AIM)
	end)
	test("T-229 mutation: feelFor at s 1 fails the speed-only row (live ball)", function()
		unscaledFeelMutant(LIVE_HIT, LIVE_AIM)
	end)

	test("T-140: block / wipe / dive paths at s 0.7 = s 1 at t / s", function()
		local root = CFrame.lookAt(Vector3.new(1.5, 9, 0), Vector3.new(-5, 9, 0))
		local function spikeIn(): Trajectory
			return TouchMath.buildSpike(incoming(Vector3.new(-3, 10.5, 0)), 0, Vector3.new(1, -0.1, 0), 1, 1)
		end
		local function blockAt(): (Trajectory, number)
			local s = spikeIn()
			local tCross = Trajectory.planeCrossTime(s, "X", 1.0, 5) :: number
			return s, tCross
		end
		samePath("block", function()
			local s, tc = blockAt()
			local out = TouchMath.buildBlock(s, tc, root, 1, 1, "Receive")
			return out
		end)
		samePath("wipe", function()
			local s, tc = blockAt()
			local out = TouchMath.buildBlock(s, tc, root, 1, 1, "Spike")
			return out
		end)
		samePath("dive", function()
			local out = TouchMath.buildDive(incoming(Vector3.new(-20, 1.2, 4)), 0, -1)
			return out
		end)
	end)

	test("T-140: floater / jump toss and the serve off each toss: same path at t / s", function()
		local server = CFrame.lookAt(Vector3.new(-40, 3, 4), Vector3.new(0, 3, 4))
		for _, kind in { "Floater", "Jump" } do
			samePath(`{kind} toss`, function()
				return TouchMath.buildToss(server, nil, kind, 0)
			end)
			samePath(`serve off the {kind} toss`, function()
				local toss = TouchMath.buildToss(server, nil, kind, 0)
				local apex = Trajectory.apexTime(toss)
				return TouchMath.buildServe(toss, apex, LOOK, Vector3.new(1, 0.1, 0), -1, 1)
			end)
		end
	end)

	test("T-140: a net bounce chain (editor flight) lands in the same place, x 1 / s later", function()
		local function low(): Trajectory
			local g, k = BallSim.feelFor("Spike")
			local from = Vector3.new(-6, 6, 0)
			return Trajectory.new(
				from,
				BallSim.solveLaunch(from, Vector3.new(0, 3, 0), BallSim.flightTime(0.3), g, k) * 1.3,
				0,
				nil,
				g,
				k
			)
		end
		local a = at(1, function()
			return BallPhysicsEdit.flight(low())
		end)
		local b = BallPhysicsEdit.flight(low())
		expect.truthy(#a.events > 0 and a.events[1] == b.events[1], "the same net event")
		expect.vecNear(b.landPos, a.landPos, EPS, "same landing")
		expect.near(b.landTime, a.landTime / S, 1e-3, "x 1 / s")
	end)

	test(
		"T-140 (B, planner): BotBrain.tempoLaunch / maxSet plan in ball time: same look + charge as at s 1, flight x 1 / s; mutation: the raw Tempo time",
		function()
			local contact = Vector3.new(-4, 8, 6)
			local planned = 0
			for _, point in { Vector3.new(-3, 10, -10), Vector3.new(-5, 9.5, -24), Vector3.new(-2, 11, 20) } do
				for _, tempo in { "Quick", "Medium", "High" } do
					local p1 = at(1, function()
						return BotBrain.tempoLaunch(contact, point, tempo)
					end)
					local ps = BotBrain.tempoLaunch(contact, point, tempo)
					if p1 == nil then
						expect.truthy(ps == nil, `{tempo}: nil at both`)
					else
						planned += 1
						local a, b = p1 :: any, ps :: any
						expect.vecNear(b.look, a.look, 1e-6, `{tempo}: look`)
						expect.near(b.charge, a.charge, 1e-6, `{tempo}: charge`)
						expect.near(b.flight, a.flight / S, 1e-9, `{tempo}: flight x 1 / s`)
						-- mutation (the code before T-140's planner fix): the raw Config tempo time at s 0.7 asks
						-- for a different launch (a faster, flatter set), or none at all
						local lm, cm = TouchMath.setLaunchFor(contact, point, Tune.get(`Set.Tempo{tempo}`))
						expect.truthy(
							lm == nil
								or ((lm :: Vector3) - a.look).Magnitude > 1e-3
								or math.abs((cm :: number) - a.charge) > 1e-3,
							`{tempo}: the raw tempo time is caught`
						)
					end
				end
				local m1 = at(1, function()
					return BotBrain.maxSet(contact, point, 1)
				end)
				local ms = BotBrain.maxSet(contact, point, 1)
				expect.truthy((m1 == nil) == (ms == nil), "maxSet: nil at both or neither")
				if m1 and ms then
					expect.vecNear(ms.look, m1.look, 1e-6, "maxSet look")
					expect.near(ms.charge, m1.charge, 1e-6, "maxSet charge")
					expect.near(ms.flight, m1.flight / S, 1e-9, "maxSet flight x 1 / s")
				end
			end
			expect.truthy(planned >= 3, `enough tempo plans ({planned})`)
		end
	)

	test("T-140: tempo sets keep their heights: setLaunchFor at Tempo / s = the s 1 look + charge", function()
		local contact = Vector3.new(-4, 8, 6)
		local target = Vector3.new(-3, 10, -10)
		for _, tempo in { "Quick", "Medium", "High" } do
			local l1, c1 = at(1, function()
				return TouchMath.setLaunchFor(contact, target, Tune.get(`Set.Tempo{tempo}`))
			end)
			local ls, cs =
				TouchMath.setLaunchFor(contact, target, BallSim.flightTime(Tune.get(`Set.Tempo{tempo}`)))
			if l1 == nil then
				expect.truthy(ls == nil, `{tempo}: nil at both`)
			else
				expect.vecNear(ls :: Vector3, l1 :: Vector3, 1e-6, `{tempo}: look`)
				expect.near(cs :: number, c1 :: number, 1e-6, `{tempo}: charge`)
				local apex1 = at(1, function()
					local tr =
						TouchMath.buildSet(Trajectory.new(contact, Vector3.zero, 0), 0, l1, l1, false, 1, c1)
					return Trajectory.positionAt(tr, Trajectory.apexTime(tr)).Y
				end)
				local tr =
					TouchMath.buildSet(Trajectory.new(contact, Vector3.zero, 0), 0, ls, ls, false, 1, cs)
				expect.near(
					Trajectory.positionAt(tr, Trajectory.apexTime(tr)).Y,
					apex1,
					1e-5, -- T-242 refit: the apex near y 20 is float32 (one ulp 1.9e-6); was 1e-6
					`{tempo}: apex height`
				)
			end
		end
	end)

	test("T-140 hooks (lane B): setChargeFor inverts buildSet's speed; setTempoTime = Tempo / s", function()
		for _, c in { 0, 0.25, 0.5, 0.9, 1 } do
			local v = BallSim.ballSpeed(TouchMath.setSpeed(c))
			expect.near(TouchMath.setChargeFor(v), c, 1e-9, `charge {c}`)
		end
		expect.near(TouchMath.setChargeFor(0), 0, 0, "below a tap clamps to 0")
		expect.near(TouchMath.setChargeFor(1e6), 1, 0, "above full clamps to 1")
		for _, tempo in { "Quick", "Medium", "High" } do
			expect.near(TouchMath.setTempoTime(tempo), Tune.get(`Set.Tempo{tempo}`) / S, 1e-12, tempo)
		end
		at(1, function()
			expect.near(TouchMath.setChargeFor(TouchMath.setSpeed(0.4)), 0.4, 1e-9, "s 1: the old mapping")
		end)
	end)

	test("T-140: practice machine + dead ball keep the s 1 path at t / s", function()
		local PracticeMath = require("../src/shared/PracticeMath")
		for _, mode in { "Receive", "Set", "Spike", "Block" } do
			samePath(`practice {mode}`, function()
				local n = 0
				local rand = function()
					n += 1
					return ((n * 0.37) % 1)
				end
				local l = PracticeMath.launch(mode :: any, Vector3.new(-12, 3, 2), rand)
				return (l :: any).trajectory or Trajectory.new(l.p0, l.v0, 0, nil, l.gravity, l.drag)
			end)
		end
		local function roll(): (Vector3, number)
			local st =
				DeadBall.new(Vector3.new(-10, BallSim.floorContactY() + 3, 0), Vector3.new(14, -10, 3), 0)
			local t = 0
			while not st.stopped and t < 60 do
				DeadBall.step(st, DeadBall.STEP * 0.25)
				t += DeadBall.STEP * 0.25
			end
			return st.pos, t
		end
		local p1, t1 = at(1, roll)
		local scaled = function()
			local st =
				DeadBall.new(Vector3.new(-10, BallSim.floorContactY() + 3, 0), Vector3.new(14, -10, 3) * S, 0)
			local t = 0
			while not st.stopped and t < 60 do
				DeadBall.step(st, DeadBall.STEP * 0.25 / S)
				t += DeadBall.STEP * 0.25 / S
			end
			return st.pos, t
		end
		local ps, ts = scaled()
		expect.truthy((ps - p1).Magnitude < 0.05, `dead ball rests at the same spot ({ps} vs {p1})`)
		expect.near(ts, t1 / S, 0.05, "dead ball x 1 / s")
	end)

	test(
		"T-140: the ball-physics editor readout shows the slower flight (time x 1 / s, speed x s, same distance)",
		function()
			local function read()
				local traj = BallPhysicsEdit.demoShot("Spike", 0, -15, 1)
				local f = BallPhysicsEdit.flight(traj)
				return BallPhysicsEditorModel.summary(f, BallPhysicsEdit.contact("Spike"))
			end
			local a = at(1, read)
			local b = read()
			expect.near(b.time, a.time / S, 1e-3, "time")
			expect.near(b.speed, a.speed * S, 1e-3, "speed")
			expect.near(b.distance, a.distance, EPS, "distance")
			expect.truthy(b.text ~= a.text, "the text changes")
			expect.near(
				BallPhysicsEditorModel.holdTime("Receive"),
				Config.BallPhysicsEditor.IncomingTime / S,
				1e-9,
				"receive hold = the incoming flight in ball time"
			)
		end
	)
end
