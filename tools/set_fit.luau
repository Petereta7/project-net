--!strict
-- T-225 (human 9:13 / 9:17 / 9:27 AM PST Dec 6, GDD 3.5): fits the set lift model (TouchMath.setLaunchPitch /
-- setFullSpeed) to the human's three timed full-power sets from SPIKED, with the ball physics unchanged:
--   (A) a full jump set at camera pitch 0 from our baseline lands 2 studs behind their 10-ft line (x = halfLength / 3
--       + 2 past the net) in 1.37 s -> Set.Lift and Set.MaxSpeedLevel, exactly (BallSim.solveLaunch);
--   (B) a full jump set at camera pitch 45 from our baseline lands on their back middle (Match.Spots[6]) in 2.07 s, and
--   (C) a full standing set straight up lands back on the floor in 2.61 s -> Set.MaxSpeed (the look >= LiftFade speed):
--       least squares on (B)'s distance error / 0.5 stud and (C)'s time error / 0.05 s.
-- Jump set contact = the full standing jump's root apex (BotBrain.STANDING_Y + the apex rise) + Set.BoxUp (the set box
-- centre); the standing contact = BotBrain.STANDING_Y + Set.BoxUp. Landing = ball centre at BallSim.floorContactY.
-- Prints the fitted numbers and the readouts at the live Config. Usage: lune run tools/set_fit [Path=value ...]
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local SetFit = require("../tests/SetFit")
local Tune = require("../src/shared/Tune")

local overrides: { [string]: number } = {}
for _, a in process.args do
	local k, v = string.match(a, "^([%w%.]+)=(.+)$")
	if k and tonumber(v) then
		overrides[k] = tonumber(v) :: number
	end
end

Tune.withOverrides(overrides, function()
	local s = SetFit.scenes()
	print(
		string.format(
			"halfLength %.3f  TimeScale %.3f  floorContactY %.3f  apex rise %.4f  jump contact %.4f  standing contact %.4f",
			Court.halfLength(),
			BallSim.timeScale(),
			BallSim.floorContactY(),
			s.apexRise,
			s.jumpContact.Y,
			s.standContact.Y
		)
	)
	local lift, level = SetFit.fitLevel()
	local steep = SetFit.fitSteep()
	print(string.format("fit: Set.Lift %.4f  Set.MaxSpeedLevel %.4f  Set.MaxSpeed %.4f", lift, level, steep))
	print(
		string.format(
			"live Config: Lift %g  LiftFade %g  MaxSpeedLevel %g  MaxSpeed %g (BotBrain.STANDING_Y %g)",
			Tune.get("Set.Lift"),
			Tune.get("Set.LiftFade"),
			Tune.get("Set.MaxSpeedLevel"),
			Tune.get("Set.MaxSpeed"),
			BotBrain.STANDING_Y
		)
	)
	for _, r in SetFit.readouts() do
		print(
			string.format(
				"  %-26s lands x %8.3f (want %8.3f, %+.3f)  t %.3f s (want %.2f, %+.3f)",
				r.name,
				r.land.X,
				r.wantX,
				r.land.X - r.wantX,
				r.t,
				r.wantT,
				r.t - r.wantT
			)
		)
	end
	local _ = Config
end)
