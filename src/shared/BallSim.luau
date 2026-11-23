--!strict
-- Ball collision planning (T-006, T-010, ARCHITECTURE 3.6, GDD 3.1 / 3.13). Pure: no Instance / `game` access.
--
-- Given a Trajectory, works out analytically what happens next:
--   * the floor: the ball's bottom touches it, i.e. the centre reaches Court.FLOOR_Y + radius. In/out is judged
--     at the landing position's X/Z (the point under the centre).
--   * the net plane (X = 0), first crossing before landing:
--       - |z| > Court.halfWidth() - radius (touches an antenna or passes outside it) -> antenna fault
--       - else y < net top -> net hit (bounce)
--       - else y < net top + radius -> tape (T-014): the ball grazes the tape and continues over, slowed
--       - else clean crossing
-- BallService calls `plan` once per trajectory and then only compares times on Heartbeat.

local Config = require("./Config")
local Court = require("./Court")
local Trajectory = require("./Trajectory")

type Trajectory = Trajectory.Trajectory

export type FaultReason = "Antenna"

export type Plan = {
	landTime: number,
	landPos: Vector3, -- ball centre at landing (Y = Court.FLOOR_Y + radius)
	netTime: number?, -- set if the ball hits the net before landing
	netPos: Vector3?,
	tapeTime: number?, -- set if the ball grazes the net tape before landing (T-014)
	tapePos: Vector3?,
	faultTime: number?, -- set if the ball commits a fault (rally ends here) before landing
	faultPos: Vector3?,
	faultReason: FaultReason?,
}

local BallSim = {}

function BallSim.radius(): number
	return Config.Ball.Diameter / 2
end

-- Height of the ball centre when it rests on / touches the floor.
function BallSim.floorContactY(): number
	return Court.FLOOR_Y + BallSim.radius()
end

-- Half of the net's extent along Z (net overhangs the sidelines by Config.Court.NetOverhang).
function BallSim.netHalfWidth(): number
	return Court.halfWidth() + Config.Court.NetOverhang
end

-- Largest |z| of the ball centre at the net plane that still counts as inside the crossing space
-- (the antennas stand on the sidelines; the ball must not touch them).
function BallSim.crossingHalfWidth(): number
	return Court.halfWidth() - BallSim.radius()
end

function BallSim.plan(traj: Trajectory): Plan
	local landTime, landPos = Trajectory.landing(traj, BallSim.floorContactY())
	local plan: Plan = { landTime = landTime, landPos = landPos }

	local crossTime = Trajectory.planeCrossTime(traj, "X", 0, landTime)
	if crossTime and crossTime < landTime then
		local pos = Trajectory.positionAt(traj, crossTime)
		if math.abs(pos.Z) > BallSim.crossingHalfWidth() then
			plan.faultTime = crossTime
			plan.faultPos = pos
			plan.faultReason = "Antenna"
		elseif pos.Y < Court.netTopY() then
			plan.netTime = crossTime
			plan.netPos = pos
		elseif pos.Y < Court.netTopY() + BallSim.radius() then
			plan.tapeTime = crossTime
			plan.tapePos = pos
		end
	end
	return plan
end

-- New trajectory starting at the net hit: X velocity reflected and scaled by `damping`
-- (default Config.Ball.NetDamping), Y/Z velocity kept. Curves are dropped (their velocity at the hit is
-- folded into v0). p0.X is snapped to exactly 0 so the new path never re-reports the net plane.
function BallSim.netBounce(traj: Trajectory, t: number, damping: number?): Trajectory
	local k = damping or Config.Ball.NetDamping
	local pos = Trajectory.positionAt(traj, t)
	local vel = Trajectory.velocityAt(traj, t)
	return Trajectory.new(
		Vector3.new(0, pos.Y, pos.Z),
		Vector3.new(-vel.X * k, vel.Y, vel.Z),
		t,
		nil,
		traj.gravity
	)
end

-- New trajectory after grazing the net tape (T-014): the ball continues over the net (same X direction) with
-- horizontal velocity x `damping` (default Config.Ball.TapeDamping) and vertical velocity max(vy, 0) x damping,
-- so it pops up slightly or dies over the net. Curves are dropped; p0.X is snapped to exactly 0 so the new
-- path never re-reports the net plane.
function BallSim.tapeDeflect(traj: Trajectory, t: number, damping: number?): Trajectory
	local k = damping or Config.Ball.TapeDamping
	local pos = Trajectory.positionAt(traj, t)
	local vel = Trajectory.velocityAt(traj, t)
	return Trajectory.new(
		Vector3.new(0, pos.Y, pos.Z),
		Vector3.new(vel.X * k, math.max(vel.Y, 0) * k, vel.Z * k),
		t,
		nil,
		traj.gravity
	)
end

-- New trajectory after a fault: the ball stops where it is at `t` and drops straight down (no curves,
-- zero velocity). Used for antenna faults; it has no net crossing, so its plan only contains the landing.
function BallSim.dropAt(traj: Trajectory, t: number): Trajectory
	return Trajectory.new(Trajectory.positionAt(traj, t), Vector3.zero, t, nil, traj.gravity)
end

-- Launch velocity so a ball leaving p0 passes through `target` exactly `flightTime` seconds later (no curves).
-- v0 = (target - p0) / T + (0, g T / 2, 0). `gravity` defaults to Config.Ball.Gravity. Used by the practice
-- machine (T-013) and anything else that aims at a point.
function BallSim.solveLaunch(p0: Vector3, target: Vector3, flightTime: number, gravity: number?): Vector3
	assert(flightTime > 0, "BallSim.solveLaunch: flightTime must be > 0")
	local g = gravity or Config.Ball.Gravity
	return (target - p0) / flightTime + Vector3.new(0, g * flightTime / 2, 0)
end

return BallSim
