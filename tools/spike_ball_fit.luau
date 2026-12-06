--!strict
-- T-226 (human 9:02 / 9:22 / 9:33 AM PST Dec 6): fits the Spike ball (BallFeel.Spike.Drag / Spin, Spike.MaxSpeed) to
-- the human's two timed full spikes (tests/SpikeBallFit): level from our baseline -> 4 studs behind their baseline in
-- 0.83 s; straight up -> back on the floor in 5.24 s; contact = the full jump's apex hand. Prints the drag scan, the
-- fit, the Spin-0 fit and the live readouts. Usage: lune run tools/spike_ball_fit [Path=value ...] (e.g. the old ball:
-- BallFeel.Spike.Spin=0.45 BallFeel.Spike.Drag=0.65 Spike.MaxSpeed=140).
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local SpikeBallFit = require("../tests/SpikeBallFit")
local Tune = require("../src/shared/Tune")

local overrides: { [string]: number } = {}
for _, a in process.args do
	local k, v = string.match(a, "^([%w%.]+)=(.+)$")
	if k and tonumber(v) then
		overrides[k] = tonumber(v) :: number
	end
end

local function line(label: string, f: SpikeBallFit.Fit)
	print(
		string.format(
			"%s drag %.4f  spin %+.4f  MaxSpeed %.3f  -> straight up %.3f s (want %.2f, %+.3f)",
			label,
			f.drag,
			f.spin,
			f.speed,
			f.upTime,
			SpikeBallFit.TIME_UP,
			f.upTime - SpikeBallFit.TIME_UP
		)
	)
end

Tune.withOverrides(overrides, function()
	local c = SpikeBallFit.contact()
	print(
		string.format(
			"contact y %.4f (apex hand; fullHitY %.4f)  x %.1f  level target x %.1f  TimeScale %.2f  floorContactY %.4f",
			c.Y,
			BotBrain.fullHitY(),
			c.X,
			SpikeBallFit.levelX(),
			BallSim.timeScale(),
			BallSim.floorContactY()
		)
	)
	for i = 0, 12 do
		line("  scan", SpikeBallFit.fitAtDrag(i * 0.1))
	end
	line("FIT     ", SpikeBallFit.fit())
	line("SPIN 0  ", SpikeBallFit.fitSpinZero())
	line("BALL DRAG", SpikeBallFit.fitAtDrag(Config.Ball.Drag)) -- the plain ball's drag, Spin fitted
	print(
		string.format(
			"live Config: Spike.Spin %g  Spike.Drag %g  Spike.MaxSpeed %g  MinSpeed %g",
			Tune.get("BallFeel.Spike.Spin"),
			Tune.get("BallFeel.Spike.Drag"),
			Tune.get("Spike.MaxSpeed"),
			Tune.get("Spike.MinSpeed")
		)
	)
	for _, r in SpikeBallFit.readouts() do
		if r.reason then
			print(string.format("  %-30s refused: %s", r.name, r.reason))
		else
			print(
				string.format(
					"  %-30s lands x %8.3f z %7.3f  t %.3f s  floor speed %.1f",
					r.name,
					r.land.X,
					r.land.Z,
					r.t,
					r.floorSpeed
				)
			)
		end
	end
end)
