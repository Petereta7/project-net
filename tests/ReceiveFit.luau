--!strict
-- T-227 (human 9:21 / 9:27 / 9:28 / 9:33 AM PST Dec 6, GDD 3.4): the human's two timed full-power receives from SPIKED
-- and the fit of the receive model to them (Receive.LongDistance, Receive.ShortDistance, Receive.ArcHeight). The model
-- scales the apex with charge x power (TouchMath.receiveApex) and, since T-242, the look's pitch; the distance with the pitch.
--   (L) a full standing receive at camera pitch 0 from our baseline lands x = halfLength / 3 + 2 past the net (T-225's
--       (A) spot) in 2.36 s;
--   (D) the same receive looking straight down lands on our back middle (Match.Spots[6], x = -0.7 x halfLength) in 2.45 s.
-- The drag is linear, so the flight time doesn't depend on the distance: T-227 fitted one ArcHeight to the mean time
-- (2.405 s). T-242 (human 9:56 AM PST Dec 7: "The arc depends on power and where u aim"): the apex depends on the
-- look's pitch (TouchMath.receiveArc), so ArcHeight (level) and ArcHeightSteep (straight down) make each time exact. The distances are exact (BallSim.solveLaunch aims at the floor
-- point): LongDistance = (L)'s spot - the contact x, ShortDistance = (D)'s. Contact = a standing pass at the receive box
-- centre (BotBrain.STANDING_Y + Receive.BoxUp) on our baseline; landing = ball centre at BallSim.floorContactY.
-- Shared by tests/ReceiveFit.spec and tools/receive_fit.
local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")

local ReceiveFit = {}

ReceiveFit.T0 = 1000
ReceiveFit.TIME_L = 2.36
ReceiveFit.TIME_D = 2.45
ReceiveFit.TOL_X = 0.05 -- stud (T-242: exact target; was 0.5)
ReceiveFit.TOL_T = 0.005 -- s (T-242: exact target; was 0.06 around T-227's one fit)

export type Scenes = { contact: Vector3, xL: number, xD: number }

function ReceiveFit.scenes(): Scenes
	local hl = Court.halfLength()
	return {
		contact = Vector3.new(-hl, BotBrain.STANDING_Y + Tune.get("Receive.BoxUp"), 0),
		xL = hl / 3 + 2,
		xD = -Config.Match.Spots[6].x * hl,
	}
end

-- (L) and (D) exactly: (Receive.LongDistance, Receive.ShortDistance), the flat distances from the contact
function ReceiveFit.fitDistances(): (number, number)
	local s = ReceiveFit.scenes()
	return s.xL - s.contact.X, s.xD - s.contact.X
end

-- a live receive (TouchMath.buildReceive, error 0, facing +X) from `contact` with the camera at `pitchDeg`
function ReceiveFit.build(
	contact: Vector3,
	pitchDeg: number,
	charge: number?,
	power: number?
): Trajectory.Trajectory
	local p = math.rad(pitchDeg)
	local aim = Vector3.new(math.cos(p), math.sin(p), 0)
	local old = Trajectory.new(contact, Vector3.new(-30, -10, 0), ReceiveFit.T0)
	return TouchMath.buildReceive(old, ReceiveFit.T0, Vector3.xAxis, aim, charge or 1, 0, power or 1)
end

-- the flight time of a full receive from the scene's contact at ArcHeight `arc` (pitch-free: the drag is linear): the
-- vertical motion TouchMath.receiveVelocity times (apexLaunchSpeed, then back down to floorContactY), with no Tune
-- override, so the search isn't held to the editor's ArcHeight range
function ReceiveFit.flightAt(arc: number): number
	local g, k = BallSim.feelFor("Receive")
	local vy = BallSim.apexLaunchSpeed(arc, g, k)
	local vertical = Trajectory.new(ReceiveFit.scenes().contact, Vector3.new(0, vy, 0), 0, nil, g, k)
	return Trajectory.timeAtHeight(vertical, BallSim.floorContactY()) or 0
end

-- the ArcHeight whose full receive from the scene's contact lands `want` s later: bisection over 1..200 studs (the
-- flight time rises with the apex)
function ReceiveFit.arcFor(want: number): number
	local lo, hi = 1, 200
	for _ = 1, 100 do
		local mid = (lo + hi) / 2
		if ReceiveFit.flightAt(mid) < want then
			lo = mid
		else
			hi = mid
		end
	end
	return (lo + hi) / 2
end

-- T-242: each time exactly (the apex by the look's pitch, TouchMath.receiveArc): (Receive.ArcHeight = (L)'s level
-- apex, Receive.ArcHeightSteep = (D)'s straight-down apex)
function ReceiveFit.fitArcs(): (number, number)
	return ReceiveFit.arcFor(ReceiveFit.TIME_L), ReceiveFit.arcFor(ReceiveFit.TIME_D)
end

-- T-227: one ArcHeight for the mean of the two times (kept for the mutant rows only)
function ReceiveFit.fitArc(): number
	return ReceiveFit.arcFor((ReceiveFit.TIME_L + ReceiveFit.TIME_D) / 2)
end

export type Readout = {
	name: string,
	land: Vector3,
	t: number,
	apex: number,
	wantX: number,
	wantT: number,
	traj: Trajectory.Trajectory,
}

-- the apex height above `contact.Y` of a trajectory (sampled at 1 ms; enough for a readout)
function ReceiveFit.apexAbove(traj: Trajectory.Trajectory, contactY: number): number
	local best = -math.huge
	for i = 0, 6000 do
		local y = Trajectory.positionAt(traj, ReceiveFit.T0 + i * 0.001).Y
		if y < best then
			break
		end
		best = y
	end
	return best - contactY
end

-- (L) and (D) through the live receive at the live Config: landing (ball centre at floorContactY), time, apex
function ReceiveFit.readouts(): { Readout }
	local s = ReceiveFit.scenes()
	local out = {}
	local function row(name: string, pitch: number, wantX: number, wantT: number)
		local traj = ReceiveFit.build(s.contact, pitch)
		local t, land = Trajectory.landing(traj, BallSim.floorContactY())
		table.insert(out, {
			name = name,
			land = land,
			t = t - ReceiveFit.T0,
			apex = ReceiveFit.apexAbove(traj, s.contact.Y),
			wantX = wantX,
			wantT = wantT,
			traj = traj,
		})
	end
	row("(L) receive, look 0", 0, s.xL, ReceiveFit.TIME_L)
	row("(D) receive, look -90", -90, s.xD, ReceiveFit.TIME_D)
	return out
end

return ReceiveFit
