--!strict
-- T-226 (human 9:02 / 9:22 / 9:33 AM PST Dec 6): the Spike ball (BallFeel.Spike.Drag / Spin, Spike.MaxSpeed) fitted
-- to his two timed full spikes from a full jump's apex hand on our baseline (tests/SpikeBallFit, tools/spike_ball_fit):
-- (1) level -> 4 studs behind their baseline (126 studs) in 0.83 s; (2) straight up -> back on the floor in 5.24 s.
-- Rows: the fit = Config; (1) and (2) through the live TouchMath.buildSpike; the Spin-0 fit misses (2) by > 0.08 s (so
-- the negative Spin is the exact one, as the task allows) and TuneList takes it; buildSpikeTo's refusals still hold.
-- Mutants: Spin 0.45 -> (1)'s time fails; MaxSpeed 140 -> (1)'s distance fails; Drag 0.65 -> (2) fails.

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local SpikeBallFit = require("./SpikeBallFit")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local function readout(name: string): SpikeBallFit.Readout
	for _, r in SpikeBallFit.readouts() do
		if string.sub(r.name, 1, #name) == name then
			return r
		end
	end
	error(`no readout {name}`)
end

local function levelMisses(): (boolean, SpikeBallFit.Readout)
	local r = readout("(1)")
	return math.abs(r.land.X - SpikeBallFit.levelX()) > 0.5 or math.abs(r.t - SpikeBallFit.TIME_LEVEL) > 0.01,
		r
end

return function(test)
	test("T-226: the fit (tools/spike_ball_fit) = Config: Spike Drag, Spin, MaxSpeed", function()
		local f = SpikeBallFit.fit()
		print(
			string.format(
				"    contact y %.3f: drag %.4f, spin %+.4f, MaxSpeed %.3f, up %.3f s",
				SpikeBallFit.contact().Y,
				f.drag,
				f.spin,
				f.speed,
				f.upTime
			)
		)
		expect.near(Config.BallFeel.Spike.Drag, f.drag, 5e-4, "BallFeel.Spike.Drag")
		expect.near(Config.BallFeel.Spike.Spin, f.spin, 5e-4, "BallFeel.Spike.Spin")
		expect.near(Config.Spike.MaxSpeed, f.speed, 0.01, "Spike.MaxSpeed")
		expect.near(Config.Spike.MinSpeed, 60, 1e-12, "Spike.MinSpeed unchanged")
	end)

	test("T-226: (1) a level full spike from our baseline lands 4 behind their baseline in 0.83 s", function()
		local missed, r = levelMisses()
		print(string.format("    (1) x %.3f (want %.3f), %.3f s", r.land.X, SpikeBallFit.levelX(), r.t))
		expect.near(r.land.X - SpikeBallFit.contact().X, 126, 0.5, "126 studs from the contact")
		expect.near(r.land.X, Court.halfLength() + 4, 0.5, "4 behind their baseline")
		expect.near(r.land.Z, 0, 1e-4, "straight")
		expect.near(r.t, SpikeBallFit.TIME_LEVEL, 0.01, "0.83 s")
		expect.truthy(not missed, "(1) holds")
		-- mutants: the old Spin (time), the old MaxSpeed (distance)
		Tune.withOverrides({ ["BallFeel.Spike.Spin"] = 0.45 }, function()
			local m, mr = levelMisses()
			expect.truthy(m and math.abs(mr.t - SpikeBallFit.TIME_LEVEL) > 0.01, `Spin 0.45 caught: {mr.t} s`)
		end)
		Tune.withOverrides({ ["Spike.MaxSpeed"] = 140 }, function()
			local m, mr = levelMisses()
			expect.truthy(m, `MaxSpeed 140 caught: x {mr.land.X}`)
		end)
	end)

	test("T-226: (2) a full spike straight up comes back to the floor in 5.24 s, x / z unchanged", function()
		local r = readout("(2)")
		local c = SpikeBallFit.contact()
		print(string.format("    (2) %.3f s", r.t))
		expect.near(r.t, SpikeBallFit.TIME_UP, 0.05, "5.24 s")
		expect.near(r.land.X, c.X, 1e-3, "x unchanged")
		expect.near(r.land.Z, c.Z, 1e-3, "z unchanged")
		Tune.withOverrides({ ["BallFeel.Spike.Drag"] = 0.65 }, function()
			local m = readout("(2)")
			expect.truthy(math.abs(m.t - SpikeBallFit.TIME_UP) > 0.05, `Drag 0.65 caught: {m.t} s`)
		end)
	end)

	test(
		"T-226: with Spin held at 0 the fit misses (2) by > 0.08 s, so the exact (negative) Spin is used",
		function()
			local z = SpikeBallFit.fitSpinZero()
			print(string.format("    Spin 0: drag %.4f, MaxSpeed %.3f, up %.3f s", z.drag, z.speed, z.upTime))
			expect.truthy(math.abs(z.upTime - SpikeBallFit.TIME_UP) > 0.08, `Spin-0 fit's up time {z.upTime}`)
			expect.truthy(Config.BallFeel.Spike.Spin < 0, "the fitted Spin is negative")
			local entry
			for _, e in TuneList.Entries do
				if e.path == "BallFeel.Spike.Spin" then
					entry = e
				end
			end
			assert(entry, "BallFeel.Spike.Spin in TuneList")
			expect.truthy(entry.min <= Config.BallFeel.Spike.Spin, "TuneList takes the fitted Spin")
			expect.truthy(entry.min > -1, "gravity x (1 + Spin) stays > 0 at the TuneList floor")
			local g = BallSim.feelFor("Spike")
			expect.truthy(g > 0, "Spike gravity > 0")
		end
	)

	test(
		"T-226: buildSpikeTo still refuses too_far (low power) and net (a low contact under the tape)",
		function()
			local fy = BallSim.floorContactY()
			local hl, hw = Court.halfLength(), Court.halfWidth()
			local far, why =
				TouchMath.buildSpikeTo(Vector3.new(-hl, 19, 0), Vector3.new(hl - 1, fy, hw - 1), 0.05, -1)
			expect.equal(far, nil, "a 5 % spike from our baseline can't reach their deep corner")
			expect.equal(why, "too_far")
			local low, why2 = TouchMath.buildSpikeTo(Vector3.new(-20, 3, 0), Vector3.new(4, fy, 0), 1, -1)
			expect.equal(low, nil, "a spike from below the tape to just past the net")
			expect.equal(why2, "net")
			local ok = TouchMath.buildSpikeTo(Vector3.new(-1.5, 19, 0), Vector3.new(hl / 3, fy, 0), 1, -1)
			expect.truthy(ok ~= nil, "a front-row spike to their 10-ft line is built")
		end
	)
end
