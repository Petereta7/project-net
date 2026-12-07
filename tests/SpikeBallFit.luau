--!strict
-- T-226 (human 9:02 / 9:22 / 9:33 AM PST Dec 6): the human's two timed full spikes from SPIKED, the fit of the Spike
-- ball (BallFeel.Spike.Drag, BallFeel.Spike.Spin, Spike.MaxSpeed) to them, and the live readouts through
-- TouchMath.buildSpike. Shared by tests/SpikeBallFit.spec and tools/spike_ball_fit.
--   (1) a charge-1 spike at camera pitch 0, straight down the court from our baseline, lands (ball centre at
--       BallSim.floorContactY) 4 studs behind their baseline (126 studs from the contact) in 0.83 s;
--   (2) the same spike looking straight up comes back to the floor in 5.24 s, x / z unchanged.
-- Contact = a full-charge standing jump's APEX hand ("these were taken at max jump height", 9:22): BotBrain.STANDING_Y
-- + Spike.HandUp + the jump's apex rise (19.0 studs today; BotBrain.fullHitY, the hand 0.4 s up, is 18.41 since T-235, was 18.79), x =
-- -Court.halfLength. Linear drag keeps the vertical motion apart from the horizontal, so the level fall time fixes the
-- gravity for a drag, the distance the speed, and the straight-up time the drag: three equations, three numbers.
local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local SetFit = require("./SetFit")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")

local SpikeBallFit = {}

SpikeBallFit.T0 = 1000
SpikeBallFit.PAST_BASELINE = 4 -- studs behind their baseline (126 from our baseline at halfLength 61)
SpikeBallFit.TIME_LEVEL = 0.83
SpikeBallFit.TIME_UP = 5.24

-- the contact: our baseline, the full jump's apex hand
function SpikeBallFit.contact(): Vector3
	local hl = Court.halfLength()
	return Vector3.new(-hl, BotBrain.STANDING_Y + Tune.get("Spike.HandUp") + SetFit.scenes().apexRise, 0)
end

-- (1)'s landing x: their baseline + PAST_BASELINE
function SpikeBallFit.levelX(): number
	return Court.halfLength() + SpikeBallFit.PAST_BASELINE
end

-- a path from `contact` along `dir` (unit) at Config speed `speed`, Config spin / drag (Ball.TimeScale applied as
-- BallSim.feelFor / ballSpeed do): (landing time, landing point)
local function flight(
	contact: Vector3,
	dir: Vector3,
	speed: number,
	spin: number,
	drag: number
): (number, Vector3)
	local s = BallSim.timeScale()
	local traj =
		Trajectory.new(contact, dir * speed * s, 0, nil, Config.Ball.Gravity * (1 + spin) * s * s, drag * s)
	return Trajectory.landing(traj, BallSim.floorContactY())
end

local function bisect(lo: number, hi: number, f: (number) -> boolean): number
	for _ = 1, 80 do
		local m = (lo + hi) / 2
		if f(m) then
			lo = m
		else
			hi = m
		end
	end
	return (lo + hi) / 2
end

export type Fit = { drag: number, spin: number, speed: number, upTime: number }

-- for a drag: the Spin whose level fall takes TIME_LEVEL, the speed that lands it at levelX, and (2)'s time
function SpikeBallFit.fitAtDrag(drag: number): Fit
	local c = SpikeBallFit.contact()
	local spin = bisect(-0.9, 3, function(m)
		return (flight(c, Vector3.xAxis, 1, m, drag)) > SpikeBallFit.TIME_LEVEL
	end)
	local speed = bisect(10, 1000, function(m)
		local _, p = flight(c, Vector3.xAxis, m, spin, drag)
		return p.X < SpikeBallFit.levelX()
	end)
	local up = flight(c, Vector3.yAxis, speed, spin, drag)
	return { drag = drag, spin = spin, speed = speed, upTime = up }
end

-- all three: (2)'s time falls as the drag grows over 0 .. 1.2 (one root; tools/spike_ball_fit prints the scan)
function SpikeBallFit.fit(): Fit
	local drag = bisect(0, 1.2, function(m)
		return SpikeBallFit.fitAtDrag(m).upTime > SpikeBallFit.TIME_UP
	end)
	return SpikeBallFit.fitAtDrag(drag)
end

-- the closest fit with Spin held at 0: the level time fixes the drag, then the speed; (2)'s time is what it is
function SpikeBallFit.fitSpinZero(): Fit
	local c = SpikeBallFit.contact()
	local drag = bisect(0, 3, function(m) -- more drag = a slower fall
		return (flight(c, Vector3.xAxis, 1, 0, m)) < SpikeBallFit.TIME_LEVEL
	end)
	local speed = bisect(10, 1000, function(m)
		local _, p = flight(c, Vector3.xAxis, m, 0, drag)
		return p.X < SpikeBallFit.levelX()
	end)
	return { drag = drag, spin = 0, speed = speed, upTime = (flight(c, Vector3.yAxis, speed, 0, drag)) }
end

-- a live charge-1, power-1 spike (TouchMath.buildSpike) from `contact` along the camera at `pitchDeg` / `yawDeg`
function SpikeBallFit.build(contact: Vector3, pitchDeg: number, yawDeg: number?): Trajectory.Trajectory
	local p, y = math.rad(pitchDeg), math.rad(yawDeg or 0)
	local aim = Vector3.new(math.cos(p) * math.cos(y), math.sin(p), math.cos(p) * math.sin(y))
	local old = Trajectory.new(contact, Vector3.new(0, -10, 0), SpikeBallFit.T0)
	return TouchMath.buildSpike(old, SpikeBallFit.T0, aim, 1, 1)
end

export type Readout = { name: string, land: Vector3, t: number, floorSpeed: number, reason: string? }

local function readoutOf(name: string, traj: Trajectory.Trajectory?, reason: string?): Readout
	if not traj then
		return { name = name, land = Vector3.zero, t = 0, floorSpeed = 0, reason = reason or "nil" }
	end
	local t, land = Trajectory.landing(traj, BallSim.floorContactY())
	return {
		name = name,
		land = land,
		t = t - traj.t0,
		floorSpeed = Trajectory.velocityAt(traj, t).Magnitude,
	}
end

-- the T-226 report at the live Config: (1), (2), a front-row spike at the net (buildSpikeTo, full power) to their
-- 10-ft line and to the deep corner, a jump serve from just behind our baseline (level and 5 degrees up)
function SpikeBallFit.readouts(): { Readout }
	local hl, hw = Court.halfLength(), Court.halfWidth()
	local c = SpikeBallFit.contact()
	local net = Vector3.new(-1.5, c.Y, 0)
	local fy = BallSim.floorContactY()
	local out = {}
	table.insert(out, readoutOf("(1) baseline, look 0", SpikeBallFit.build(c, 0)))
	table.insert(out, readoutOf("(2) baseline, look 90", SpikeBallFit.build(c, 90)))
	local t10, r10 = TouchMath.buildSpikeTo(net, Vector3.new(hl / 3, fy, 0), 1, -1, SpikeBallFit.T0)
	table.insert(out, readoutOf("(b) net -> their 10-ft line", t10, r10))
	local tc, rc = TouchMath.buildSpikeTo(net, Vector3.new(hl - 1, fy, hw - 1), 1, -1, SpikeBallFit.T0)
	table.insert(out, readoutOf("(b) net -> deep corner", tc, rc))
	local serve = Vector3.new(-hl - 1, c.Y, 0)
	table.insert(out, readoutOf("(c) jump serve, look 0", SpikeBallFit.build(serve, 0)))
	table.insert(out, readoutOf("(c) jump serve, look 5", SpikeBallFit.build(serve, 5)))
	return out
end

return SpikeBallFit
