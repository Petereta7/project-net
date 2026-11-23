--!strict
-- Ball collision planning (T-006, ARCHITECTURE 3.6, GDD 3.1). Pure: no Instance / `game` access.
--
-- Given a Trajectory, works out analytically what it hits next:
--   * the floor (Court.FLOOR_Y; the ball centre is the contact point), and
--   * the net: the first crossing of the net plane (X = 0) before landing, if the ball is below the net top
--     and within the net's width at that moment.
-- BallService calls `plan` once per trajectory and then only compares times on Heartbeat.

local Config = require("./Config")
local Court = require("./Court")
local Trajectory = require("./Trajectory")

type Trajectory = Trajectory.Trajectory

export type Plan = {
	landTime: number,
	landPos: Vector3,
	netTime: number?, -- set if the ball hits the net before landing
	netPos: Vector3?,
}

local BallSim = {}

-- Half of the net's extent along Z (net overhangs the sidelines by Config.Court.NetOverhang).
function BallSim.netHalfWidth(): number
	return Court.halfWidth() + Config.Court.NetOverhang
end

function BallSim.plan(traj: Trajectory): Plan
	local landTime, landPos = Trajectory.landing(traj, Court.FLOOR_Y)
	local plan: Plan = { landTime = landTime, landPos = landPos }

	local crossTime = Trajectory.planeCrossTime(traj, "X", 0, landTime)
	if crossTime and crossTime < landTime then
		local pos = Trajectory.positionAt(traj, crossTime)
		if pos.Y < Court.netTopY() and math.abs(pos.Z) <= BallSim.netHalfWidth() then
			plan.netTime = crossTime
			plan.netPos = pos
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

return BallSim
