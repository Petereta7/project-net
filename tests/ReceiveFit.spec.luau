--!strict
-- T-227 (human 9:21 / 9:28 / 9:33 AM PST Dec 6, GDD 3.4): the receive model fitted to his two timed full receives
-- (tests/ReceiveFit, tools/receive_fit): Receive.LongDistance 83.333 (level from our baseline -> 2 behind their 10-ft
-- line), ShortDistance 18.3 (straight down -> our back middle), one ArcHeight 40.598 for the mean of 2.36 / 2.45 s.
-- The model is unchanged: the apex scales with charge x power only, never with the pitch or the aim ("its in proportion
-- to the power ... the position you are receivng to wont affect anything").
-- Rows: the fit = Config; (L) / (D) through the live buildReceive; apex = lerp over the charge x power; the pitch
-- doesn't move the apex; the bots' receive aiming reads Tune. Mutants: ArcHeight back to 16 -> (L)'s time fails;
-- LongDistance back to 52.9 -> (L)'s distance fails.

local fs = require("@lune/fs")
local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local ReceiveFit = require("./ReceiveFit")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local function readout(name: string): ReceiveFit.Readout
	for _, r in ReceiveFit.readouts() do
		if string.sub(r.name, 1, #name) == name then
			return r
		end
	end
	error(`no readout {name}`)
end

return function(test: any)
	test(
		"T-227: the fit (tools/receive_fit) = Config: LongDistance, ShortDistance exact; ArcHeight for 2.405 s",
		function()
			local long, short = ReceiveFit.fitDistances()
			local arc = ReceiveFit.fitArc()
			print(
				string.format(
					"    fit: LongDistance %.4f, ShortDistance %.4f, ArcHeight %.4f",
					long,
					short,
					arc
				)
			)
			expect.near(Config.Receive.LongDistance, long, 1e-3, "LongDistance = (L)'s flat distance")
			expect.near(Config.Receive.ShortDistance, short, 1e-3, "ShortDistance = (D)'s flat distance")
			expect.near(Config.Receive.ArcHeight, arc, 1e-3, "ArcHeight = the mean-time fit")
			expect.near(
				ReceiveFit.flightAt(Config.Receive.ArcHeight),
				2.405,
				1e-3,
				"flight at the fitted apex"
			)
		end
	)

	test(
		"T-227: (L) a level full receive from our baseline lands 2 behind their 10-ft line in 2.36 +- 0.06 s",
		function()
			local r = readout("(L)")
			print(
				string.format(
					"    (L) x %.3f (want %.3f), %.3f s (his 2.36), apex %.3f",
					r.land.X,
					r.wantX,
					r.t,
					r.apex
				)
			)
			expect.near(r.land.X, r.wantX, ReceiveFit.TOL_X, "(L) distance")
			expect.near(r.land.Z, 0, 1e-4, "(L) straight")
			expect.near(r.t, ReceiveFit.TIME_L, ReceiveFit.TOL_T, "(L) time")
			-- mutant: ArcHeight back to 16 -> a 1.54 s flight
			Tune.withOverrides({ ["Receive.ArcHeight"] = 16 }, function()
				local m = readout("(L)")
				expect.truthy(
					math.abs(m.t - ReceiveFit.TIME_L) > ReceiveFit.TOL_T,
					`ArcHeight 16 caught: {m.t} s`
				)
			end)
			-- mutant: LongDistance back to 52.9 -> lands 30 short
			Tune.withOverrides({ ["Receive.LongDistance"] = 52.9 }, function()
				local m = readout("(L)")
				expect.truthy(
					math.abs(m.land.X - m.wantX) > ReceiveFit.TOL_X,
					`LongDistance 52.9 caught: x {m.land.X}`
				)
			end)
		end
	)

	test(
		"T-227: (D) a full receive looking straight down lands on our back middle in 2.45 +- 0.06 s",
		function()
			local r = readout("(D)")
			print(string.format("    (D) x %.3f (want %.3f), %.3f s (his 2.45)", r.land.X, r.wantX, r.t))
			expect.near(r.land.X, r.wantX, ReceiveFit.TOL_X, "(D) back middle")
			expect.near(r.land.Z, 0, 1e-4, "(D) straight")
			expect.near(r.t, ReceiveFit.TIME_D, ReceiveFit.TOL_T, "(D) time")
			Tune.withOverrides({ ["Receive.ShortDistance"] = 16.3 }, function()
				local m = readout("(D)")
				expect.truthy(
					math.abs(m.land.X - m.wantX) > ReceiveFit.TOL_X,
					`ShortDistance 16.3 caught: x {m.land.X}`
				)
			end)
		end
	)

	test(
		"T-227: the apex scales with charge x power only: a half charge is the lerp, half power halves it",
		function()
			local s = ReceiveFit.scenes()
			local low = Config.Receive.ArcAtZeroCharge
			for _, c in { 0, 0.25, 0.5, 1 } do
				for _, pw in { 0.5, 1 } do
					local want = math.max(
						Config.Receive.MinApex,
						Config.Receive.ArcHeight * (low + (1 - low) * c) * pw
					)
					local apex = ReceiveFit.apexAbove(ReceiveFit.build(s.contact, 0, c, pw), s.contact.Y)
					expect.near(apex, want, 0.01, `charge {c} power {pw}: apex`)
				end
			end
			local half = ReceiveFit.apexAbove(ReceiveFit.build(s.contact, 0, 0.5, 1), s.contact.Y)
			print(string.format("    half-charge apex %.3f (full %.3f)", half, Config.Receive.ArcHeight))
			-- a tap goes much shorter and lower than the full pass
			local tap = ReceiveFit.build(s.contact, 0, 0, 1)
			expect.truthy(
				ReceiveFit.apexAbove(tap, s.contact.Y) < 0.5 * Config.Receive.ArcHeight,
				"a tap is lower"
			)
		end
	)

	test("T-227: the pitch (the aim) doesn't move the apex or the flight time", function()
		local s = ReceiveFit.scenes()
		local ref = ReceiveFit.apexAbove(ReceiveFit.build(s.contact, 0), s.contact.Y)
		local refT = ReceiveFit.flightAt(Config.Receive.ArcHeight)
		for _, pitch in { -90, -60, -30, 0, 20, 45, 90 } do
			local traj = ReceiveFit.build(s.contact, pitch)
			expect.near(ReceiveFit.apexAbove(traj, s.contact.Y), ref, 0.01, `pitch {pitch}: apex`)
			-- the aim moves only the distance
			local _, land = Trajectory.landing(traj, BallSim.floorContactY())
			expect.near(
				land.X - s.contact.X,
				TouchMath.receiveDistance(pitch),
				1e-3,
				`pitch {pitch}: distance`
			)
		end
		expect.near(readout("(D)").t, refT, 1e-3, "straight down flies as long as level")
	end)

	test("T-227: the bots' receive aiming reads Tune (Receive.Short / LongDistance), no literals", function()
		local src = fs.readFile("src/shared/BotBrain.luau")
		local _, n = string.gsub(src, 'Tune%.get%("Receive%.LongDistance"%)', "")
		local _, m = string.gsub(src, 'Tune%.get%("Receive%.ShortDistance"%)', "")
		expect.truthy(n >= 2 and m >= 2, `BotBrain reads the receive distances through Tune ({n}, {m})`)
		expect.truthy(not string.find(src, "52%.9") and not string.find(src, "83%.33"), "no distance literal")
	end)
end
