--!strict
-- T-227 (human 9:21 / 9:33 AM PST Dec 6, GDD 3.4): fits the receive model (Receive.LongDistance, ShortDistance,
-- ArcHeight) to the human's two timed full receives from SPIKED (tests/ReceiveFit: (L) level from our baseline lands 2
-- behind their 10-ft line in 2.36 s, (D) straight down lands on our back middle in 2.45 s; T-242: ArcHeight for (L)
-- and ArcHeightSteep for (D), each exact) and prints the readouts at the live Config. Usage: lune run tools/receive_fit [Path=value ...]
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local BallSim = require("../src/shared/BallSim")
local BotTeam = require("../src/shared/BotTeam")
local Court = require("../src/shared/Court")
local ReceiveFit = require("../tests/ReceiveFit")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")

local overrides: { [string]: number } = {}
for _, a in process.args do
	local k, v = string.match(a, "^([%w%.]+)=(.+)$")
	if k and tonumber(v) then
		overrides[k] = tonumber(v) :: number
	end
end

Tune.withOverrides(overrides, function()
	local s = ReceiveFit.scenes()
	print(
		string.format(
			"halfLength %.3f  TimeScale %.3f  floorContactY %.3f  contact y %.4f",
			Court.halfLength(),
			BallSim.timeScale(),
			BallSim.floorContactY(),
			s.contact.Y
		)
	)
	local long, short = ReceiveFit.fitDistances()
	local arcL, arcD = ReceiveFit.fitArcs()
	print(
		string.format(
			"fit: Receive.LongDistance %.4f  Receive.ShortDistance %.4f  Receive.ArcHeight %.6f  Receive.ArcHeightSteep %.6f",
			long,
			short,
			arcL,
			arcD
		)
	)
	print(
		string.format(
			"live Config: LongDistance %g  ShortDistance %g  ArcHeight %g  ArcHeightSteep %g",
			Tune.get("Receive.LongDistance"),
			Tune.get("Receive.ShortDistance"),
			Tune.get("Receive.ArcHeight"),
			Tune.get("Receive.ArcHeightSteep")
		)
	)
	for _, r in ReceiveFit.readouts() do
		print(
			string.format(
				"  %-22s lands x %8.4f (want %8.4f, %+.4f)  t %.4f s (want %.3f, %+.4f)  apex %.3f",
				r.name,
				r.land.X,
				r.wantX,
				r.land.X - r.wantX,
				r.t,
				r.wantT,
				r.t - r.wantT,
				r.apex
			)
		)
	end
	-- the report for the human: a pass from our back middle to the setter's spot at the bots' pitch rule (BotBrain's
	-- pitchFor: past ShortDistance a full charge at the pitch that reaches it; shorter -> straight up at a lower charge),
	-- then the same look at half charge and a tap (charge 0)
	local hl = Court.halfLength()
	local from = Vector3.new(-0.7 * hl, s.contact.Y, 0)
	local setter = BotTeam.setterTarget(-1) -- side -1 = the -X half (ours here)
	local d = Vector3.new(setter.X - from.X, 0, setter.Z - from.Z).Magnitude
	local short, long = Tune.get("Receive.ShortDistance"), Tune.get("Receive.LongDistance")
	local pitch = if d >= short then 90 * (1 - math.clamp((d - short) / (long - short), 0, 1)) else 90
	print(
		string.format(
			"back middle -> setter spot (%.2f, %.2f): %.2f studs, the bots' pitch %.1f deg",
			setter.X,
			setter.Z,
			d,
			pitch
		)
	)
	for _, c in { 1, 0.5, 0 } do
		local traj = ReceiveFit.build(from, pitch, c, 1)
		local t, land = Trajectory.landing(traj, BallSim.floorContactY())
		print(
			string.format(
				"  charge %.1f: lands %.2f studs out in %.3f s, apex %.2f above the contact",
				c,
				(land - Vector3.new(from.X, land.Y, from.Z)).Magnitude,
				t - ReceiveFit.T0,
				ReceiveFit.apexAbove(traj, from.Y)
			)
		)
	end
end)
