--!strict
-- ReceiveRing (T-201): the receive timing ring's pure half. A thin ring around the incoming ball shrinks to its end size
-- at the moment a receive would grade PERFECT, then fades. Client-only and cosmetic: nothing here changes the ball, a
-- touch or the server (the hash is unchanged). The view is client/Controllers/ReceiveRingController.
--
--   ReceiveRing.mine(startPos, rootPos, toucher, me)  is this ball one the local player may be receiving? It came from
--       the other half (the drawn path starts on the far side of the net from our root) and we did not touch it.
--       Teammates' passes start on our own half, so they never qualify; the perfect-zone test below then keeps it to
--       the player whose own receive box the ball crosses (the one in line to take it).
--   ReceiveRing.window(traj, root, mult, now, landTime)  the first PERFECT run (enter, exit) of the drawn path against
--       our receive box at `root`, looking from now - (MaxWindow + Fade) to now + Lead (the exit is followed past the
--       horizon, up to enter + MaxWindow). PERFECT = TouchCallout.predictGrade("Receive", ...): the server's own grade
--       rule (serverSweepSegment, TouchMath.gradeTouch, Net.HitTolerance). nil = the ball never reaches our perfect
--       zone in that span (not ours, too far out, or already past).
--   ReceiveRing.target(...)  enter + Aim x (exit - enter): the instant the ring closes on.
--   ReceiveRing.look(remaining, lead)  (outer diameter in studs, transparency) for `remaining` = target - now, or nil:
--       hidden while remaining > lead; size = lerp(StartSize, EndSize, 1 - remaining / lead) up to the target; then
--       EndSize while it fades over Fade s; nil after. Time-based, so 30 / 60 / 144 fps sample the same curve.
--       lead = ReceiveRing.leadFor(target, traj.t0): Lead, or the flight before the target when shorter (a spike).
--
-- Rows: tests/ReceiveRing.spec.luau.

local Config = require("./Config")
local Court = require("./Court")
local TouchMath = require("./TouchMath")
local TouchCallout = require("./TouchCallout")
local Trajectory = require("./Trajectory")

local ReceiveRing = {}

local R = Config.HUD.ReceiveRing

-- T-201: the local player may be receiving this path: it starts on the other half from our root and we did not touch
-- it (`toucher` = the path's toucher UserId or nil for a launch, `me` = our UserId).
function ReceiveRing.mine(startPos: Vector3, rootPos: Vector3, toucher: number?, me: number): boolean
	if toucher ~= nil and toucher == me then
		return false
	end
	return Court.sideOf(startPos) ~= Court.sideOf(rootPos)
end

-- T-201: would a receive released at `t` grade PERFECT (the server's rule, client tolerance = the server's)?
function ReceiveRing.perfectAt(traj: Trajectory.Trajectory, root: CFrame, mult: number, t: number): boolean
	return TouchCallout.predictGrade("Receive", traj, t, root, mult) == "perfect"
end

-- A cheap bound for the scan: a ball farther than this from the receive box centre is outside the whole inflated box
-- (its bounding sphere, + 1 stud for the sweep chord), so it can't grade at all; only nearer samples pay for the full
-- grade. Never changes an answer, only skips work (row 3 compares with the unfiltered rule).
local function nearBound(shape: TouchMath.Shape): number
	local inflate = Config.Ball.Diameter / 2 + Config.Net.HitTolerance
	return (shape.size / 2 + Vector3.one * inflate).Magnitude + 1
end

local function sampler(traj: Trajectory.Trajectory, root: CFrame, mult: number): (number) -> boolean
	local shape = TouchMath.hitShape("Receive", root, mult)
	local centre, bound = shape.centre, nearBound(shape)
	return function(t: number): boolean
		if (Trajectory.positionAt(traj, t) - centre).Magnitude > bound then
			return false
		end
		return ReceiveRing.perfectAt(traj, root, mult, t)
	end
end

-- Bisect the edge between `a` (perfect == `fromPerfect`) and `b` (the other) to EdgeTolerance; returns the first
-- instant on the `b` side.
local function edge(perfectAt: (number) -> boolean, a: number, b: number, fromPerfect: boolean): number
	while b - a > R.EdgeTolerance do
		local m = (a + b) / 2
		if perfectAt(m) == fromPerfect then
			a = m
		else
			b = m
		end
	end
	return b
end

-- T-201: the first PERFECT run (enter, exit) between now - (MaxWindow + Fade) and now + Lead (see the header).
-- `landTime` = the drawn path's landing (nil = none): nothing after it is scanned.
function ReceiveRing.window(
	traj: Trajectory.Trajectory,
	root: CFrame,
	mult: number,
	now: number,
	landTime: number?
): (number?, number?)
	local first = math.max(traj.t0, now - (R.MaxWindow + R.Fade))
	local horizon = now + R.Lead
	local stop = if landTime then math.min(landTime, horizon + R.MaxWindow) else horizon + R.MaxWindow
	local step = R.ScanStep
	local perfectAt = sampler(traj, root, mult)
	local enter: number? = nil
	local prev = first
	local t = first
	while t <= stop do
		local perfect = perfectAt(t)
		if enter == nil then
			if perfect then
				enter = if t == first then t else edge(perfectAt, prev, t, false)
			elseif t > horizon then
				return nil, nil
			end
		elseif not perfect then
			return enter, edge(perfectAt, prev, t, true)
		elseif t - (enter :: number) >= R.MaxWindow then
			return enter, t
		end
		prev = t
		t += step
	end
	if enter == nil then
		return nil, nil
	end
	return enter, math.max(prev, enter :: number)
end

-- T-201: the instant the ring closes on (enter + Aim x the perfect window), or nil when there is no window.
function ReceiveRing.target(
	traj: Trajectory.Trajectory,
	root: CFrame,
	mult: number,
	now: number,
	landTime: number?
): number?
	local enter, exit = ReceiveRing.window(traj, root, mult, now, landTime)
	if enter == nil or exit == nil then
		return nil
	end
	return enter + R.Aim * (exit - enter)
end

-- T-201: the ring's (outer diameter in studs, transparency) at `remaining` = target - now, or nil = hidden. `lead` =
-- the shrink time (default Lead; leadFor shortens it for a ball whose whole flight is shorter, so a fast spike's ring
-- still starts full size at the contact).
function ReceiveRing.look(remaining: number, lead: number?): (number?, number)
	local l = math.max(lead or R.Lead, 1e-3)
	if remaining ~= remaining or remaining > l or remaining < -R.Fade then
		return nil, 1
	end
	if remaining >= 0 then
		local k = 1 - remaining / l
		return R.StartSize + (R.EndSize - R.StartSize) * k, R.Transparency
	end
	local f = -remaining / R.Fade
	return R.EndSize, R.Transparency + (1 - R.Transparency) * f
end

-- T-201: the shrink time for a ring closing at `target` on a path that started at `t0`: Lead, or the whole flight
-- before the target when that is shorter.
function ReceiveRing.leadFor(target: number, t0: number): number
	return math.min(R.Lead, math.max(target - t0, 0))
end

-- T-201: the drawn path's start point (for mine).
function ReceiveRing.startOf(traj: Trajectory.Trajectory): Vector3
	return Trajectory.positionAt(traj, traj.t0)
end

return ReceiveRing
