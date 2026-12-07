--!strict
-- T-227 (human 9:21 / 9:28 / 9:33 AM PST Dec 6, GDD 3.4): the receive model fitted to his two timed full receives
-- (tests/ReceiveFit, tools/receive_fit): Receive.LongDistance 83.333 (level from our baseline -> 2 behind their 10-ft
-- line), ShortDistance 18.3 (straight down -> our back middle). T-227 fitted one ArcHeight 40.598 to the mean of
-- 2.36 / 2.45 s. T-242 (human 9:56 AM PST Dec 7: "The arc depends on power and where u aim dug if I look down and tap
-- receive the ball arcs lower with less power"; NEWER INFORMATION WINS over the Dec 6 reading): the full apex depends on
-- the look's pitch, TouchMath.receiveArc = lerp(ArcHeight 39.057 level, ArcHeightSteep 42.167 straight down, |pitch| /
-- 90), times the charge x power scaling, so each time is exact (+-0.005 s).
-- Rows: the fit = Config; (L) / (D) through the live buildReceive; apex = receiveArc(pitch) x lerp over the charge x
-- power; the pitch moves the apex by the lerp and the distance as before; the bots' receive aiming reads Tune. Mutants:
-- ArcHeight back to 16 -> (L)'s time fails; LongDistance back to 52.9 -> (L)'s distance fails; T-227's one apex for both
-- (40.598) -> both times fail; a pitch-blind apex -> the lerp row fails.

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
		"T-242: the fit (tools/receive_fit) = Config: distances exact; ArcHeight for 2.360 s, ArcHeightSteep for 2.450 s",
		function()
			local long, short = ReceiveFit.fitDistances()
			local arcL, arcD = ReceiveFit.fitArcs()
			print(
				string.format(
					"    fit: LongDistance %.4f, ShortDistance %.4f, ArcHeight %.6f, ArcHeightSteep %.6f",
					long,
					short,
					arcL,
					arcD
				)
			)
			expect.near(Config.Receive.LongDistance, long, 1e-3, "LongDistance = (L)'s flat distance")
			expect.near(Config.Receive.ShortDistance, short, 1e-3, "ShortDistance = (D)'s flat distance")
			expect.near(Config.Receive.ArcHeight, arcL, 1e-5, "ArcHeight = (L)'s apex")
			expect.near(Config.Receive.ArcHeightSteep, arcD, 1e-5, "ArcHeightSteep = (D)'s apex")
			expect.near(ReceiveFit.flightAt(Config.Receive.ArcHeight), 2.36, 1e-4, "flight at the level apex")
			expect.near(
				ReceiveFit.flightAt(Config.Receive.ArcHeightSteep),
				2.45,
				1e-4,
				"flight at the steep apex"
			)
		end
	)

	test("T-242 mutation: T-227's one apex for both receives (40.598) fails both times", function()
		Tune.withOverrides({ ["Receive.ArcHeight"] = 40.598, ["Receive.ArcHeightSteep"] = 40.598 }, function()
			local l, d = readout("(L)"), readout("(D)")
			print(string.format("    one apex: (L) %.4f s, (D) %.4f s", l.t, d.t))
			expect.truthy(math.abs(l.t - ReceiveFit.TIME_L) > ReceiveFit.TOL_T, `(L) caught: {l.t} s`)
			expect.truthy(math.abs(d.t - ReceiveFit.TIME_D) > ReceiveFit.TOL_T, `(D) caught: {d.t} s`)
		end)
	end)

	test(
		"T-242: (L) a level full receive from our baseline lands 2 behind their 10-ft line in 2.360 s (+-0.005)",
		function()
			local r = readout("(L)")
			print(
				string.format(
					"    (L) x %.4f (want %.4f), %.4f s (his 2.36), apex %.3f",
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
		"T-242: (D) a full receive looking straight down lands on our back middle in 2.450 s (+-0.005)",
		function()
			local r = readout("(D)")
			print(
				string.format(
					"    (D) x %.4f (want %.4f), %.4f s (his 2.45), apex %.3f",
					r.land.X,
					r.wantX,
					r.t,
					r.apex
				)
			)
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
		"T-153 / T-242: the apex is receiveArc(pitch) x the charge lerp x power: a half charge is the lerp, half power halves it",
		function()
			local s = ReceiveFit.scenes()
			local low = Config.Receive.ArcAtZeroCharge
			for _, pitch in { 0, -90, -45 } do
				for _, c in { 0, 0.25, 0.5, 1 } do
					for _, pw in { 0.5, 1 } do
						local want = math.max(
							Config.Receive.MinApex,
							TouchMath.receiveArc(pitch) * (low + (1 - low) * c) * pw
						)
						local apex =
							ReceiveFit.apexAbove(ReceiveFit.build(s.contact, pitch, c, pw), s.contact.Y)
						expect.near(apex, want, 0.01, `pitch {pitch} charge {c} power {pw}: apex`)
					end
				end
			end
			-- the human's words: looking down, a tap arcs lower (less power) than the full receive
			local downTap = ReceiveFit.apexAbove(ReceiveFit.build(s.contact, -90, 0, 1), s.contact.Y)
			local downFull = ReceiveFit.apexAbove(ReceiveFit.build(s.contact, -90, 1, 1), s.contact.Y)
			print(string.format("    look down: tap apex %.3f, full apex %.3f", downTap, downFull))
			expect.truthy(downTap < 0.5 * downFull, "look down + tap arcs lower")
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

	test(
		"T-242: the pitch moves the full apex by the |pitch| lerp (ArcHeight -> ArcHeightSteep) and the distance as before",
		function()
			local s = ReceiveFit.scenes()
			local level, steep = Config.Receive.ArcHeight, Config.Receive.ArcHeightSteep
			expect.truthy(steep > level + 1, "straight down arcs higher than level (2.45 > 2.36 s)")
			for _, pitch in { -90, -60, -30, 0, 20, 45, 90 } do
				local traj = ReceiveFit.build(s.contact, pitch)
				local want = level + (steep - level) * math.abs(pitch) / 90
				expect.near(TouchMath.receiveArc(pitch), want, 1e-9, `pitch {pitch}: receiveArc`)
				expect.near(ReceiveFit.apexAbove(traj, s.contact.Y), want, 0.01, `pitch {pitch}: apex`)
				-- the aim moves only the distance
				local _, land = Trajectory.landing(traj, BallSim.floorContactY())
				expect.near(
					land.X - s.contact.X,
					TouchMath.receiveDistance(pitch),
					1e-3,
					`pitch {pitch}: distance`
				)
			end
			expect.near(TouchMath.receiveArc(nil), level, 1e-12, "no pitch = level")
			-- mutant: a pitch-blind apex (receiveApex without the pitch, the T-227 model) -> straight down peaks at the level apex
			local was = TouchMath.receiveApex
			TouchMath.receiveApex = function(charge: number, power: number?, _pitch: number?): number
				return was(charge, power, nil)
			end
			local ok, err = pcall(function()
				local d = ReceiveFit.apexAbove(ReceiveFit.build(s.contact, -90), s.contact.Y)
				expect.truthy(math.abs(d - steep) > 0.5, `pitch-blind apex caught: {d}`)
			end)
			TouchMath.receiveApex = was
			assert(ok, err)
		end
	)

	test("T-227: the bots' receive aiming reads Tune (Receive.Short / LongDistance), no literals", function()
		local src = fs.readFile("src/shared/BotBrain.luau")
		local _, n = string.gsub(src, 'Tune%.get%("Receive%.LongDistance"%)', "")
		local _, m = string.gsub(src, 'Tune%.get%("Receive%.ShortDistance"%)', "")
		expect.truthy(n >= 2 and m >= 2, `BotBrain reads the receive distances through Tune ({n}, {m})`)
		expect.truthy(not string.find(src, "52%.9") and not string.find(src, "83%.33"), "no distance literal")
	end)
end
