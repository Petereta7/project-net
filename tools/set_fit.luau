--!strict
-- T-225 (human 9:13 / 9:17 / 9:27 AM PST Dec 6, GDD 3.5): fits the set lift model (TouchMath.setLaunchPitch /
-- setFullSpeed) to the human's three timed full-power sets from SPIKED, with the ball physics unchanged:
--   (A) a full jump set at camera pitch 0 from our baseline lands 2 studs behind their 10-ft line (x = halfLength / 3
--       + 2 past the net) in 1.37 s -> Set.Lift and Set.MaxSpeedLevel, exactly (BallSim.solveLaunch);
--   (B) a full jump set at camera pitch 45 from our baseline lands on their back middle (Match.Spots[6]) in 2.07 s, and
--   (C) a full standing set straight up lands back on the floor in 2.61 s -> Set.MaxSpeed (the straight-up speed).
-- T-242: (B) -> Set.LiftMid + Set.MaxSpeedMid exactly (the LiftFade knot, BallSim.solveLaunch), (C) -> Set.MaxSpeed
-- exactly (bisection); T-225 least-squared one MaxSpeed for both.
-- T-242 refit (9:35 PM Dec 7, one launch for every contact): (D) standing level across 61.0 in 1.167 s -> Set.Lift +
-- Set.MaxSpeedLevel; (C) standing at the max look up (Set.TopLook 80) 26.0 forward in 2.610 s -> Set.LiftTop +
-- Set.MaxSpeed; (B) as before. (A) and the checks are printed, report only (tests/SetFit).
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
	local liftMid, mid = SetFit.fitMid()
	local liftTop, up = SetFit.fitTop()
	print(
		string.format(
			"fit: Set.Lift %.6f  Set.MaxSpeedLevel %.6f  Set.LiftMid %.6f  Set.MaxSpeedMid %.6f  Set.LiftTop %.6f  Set.MaxSpeed %.6f",
			lift,
			level,
			liftMid,
			mid,
			liftTop,
			up
		)
	)
	print(
		string.format(
			"live Config: Lift %g  LiftFade %g  MaxSpeedLevel %g  LiftMid %g  MaxSpeedMid %g  TopLook %g  LiftTop %g  MaxSpeed %g (BotBrain.STANDING_Y %g)",
			Tune.get("Set.Lift"),
			Tune.get("Set.LiftFade"),
			Tune.get("Set.MaxSpeedLevel"),
			Tune.get("Set.LiftMid"),
			Tune.get("Set.MaxSpeedMid"),
			Tune.get("Set.TopLook"),
			Tune.get("Set.LiftTop"),
			Tune.get("Set.MaxSpeed"),
			BotBrain.STANDING_Y
		)
	)
	for _, r in SetFit.readouts() do
		print(
			string.format(
				"  %-40s lands %s %8.4f (want %8.4f, %+.4f)  t %.4f s (want %.3f, %+.4f)",
				r.name,
				if string.find(r.name, "across", 1, true) then "z" else "x",
				SetFit.along(r),
				r.wantX,
				SetFit.along(r) - r.wantX,
				r.t,
				r.wantT,
				r.t - r.wantT
			)
		)
	end
	local _ = Config
end)
