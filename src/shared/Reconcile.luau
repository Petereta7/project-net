--!strict
-- Reconcile (T-017): pure helpers for blending the drawn ball from one trajectory to another (client prediction ->
-- server answer, or back to the old path on a rejected touch). No Instance / `game` access (unit-tested in Lune).
--
-- Both trajectories are evaluated at the same (current) time every frame and the drawn position moves from the
-- first to the second with weight smoothstep(elapsed / duration), so the blend follows both moving paths and ends
-- exactly on the target with zero relative velocity.

local Reconcile = {}

-- s: a server t0 vs our clientTime that count as the same instant (BallRenderer's pending branch)
Reconcile.SAME_TIME_EPSILON = 1e-6

-- R-243: while our touch's prediction is pending (pressed at `startAt`), whether a trajectory payload that is not
-- our answer leaves the prediction drawn (true) or is taken as "another touch won" (false). Kept: a path older than
-- our touch (a broadcast in transit), and an `undoable` net / tape / antenna event (T-268 T2: our touch from before
-- it may undo it on the server; a reject or the timeout blends to it, as the newest authoritative path). Our answer
-- is always taken. `undoable` is untrusted: anything but `true` is false.
function Reconcile.keepPrediction(
	isOurAnswer: boolean,
	t0: number,
	startAt: number,
	undoable: boolean?
): boolean
	return not isOurAnswer and (t0 < startAt - Reconcile.SAME_TIME_EPSILON or undoable == true)
end

-- Classic smoothstep 3x^2 - 2x^3 on x clamped to 0..1.
-- R-035: where a cancelled prediction (rejected / timed out) goes. With a server path (`authoritative`) the drawn
-- ball blends back to it; without one (a predicted serve toss: the server cleared the ball while it was held) the
-- prediction is hidden, so no ghost toss stays drawn, and the held ball shows again.
function Reconcile.tossCancelTarget(authoritative: boolean): "hide" | "server"
	return if authoritative then "server" else "hide"
end

function Reconcile.smoothstep(x: number): number
	local u = math.clamp(x, 0, 1)
	return u * u * (3 - 2 * u)
end

-- Blend weight of the target after `elapsed` seconds of a `duration`-second blend (duration <= 0 -> 1).
function Reconcile.weight(elapsed: number, duration: number): number
	if duration <= 0 then
		return 1
	end
	return Reconcile.smoothstep(elapsed / duration)
end

-- Drawn position: `from` (where the old path is now) moved toward `to` (where the target path is now).
function Reconcile.blend(from: Vector3, to: Vector3, elapsed: number, duration: number): Vector3
	return from:Lerp(to, Reconcile.weight(elapsed, duration))
end

-- R-072: another actor's touch adopted while the ball is drawn in flight. The drawn ball keeps where it was
-- (`drawnPos`) and from there moves with the new path: drawn(t) = path(t) + offset x (1 - weight), offset = drawnPos -
-- path(start). No snap at the start, exactly on the path (zero relative velocity) after `duration`, and unlike
-- `blend` the old path is not followed any further (it no longer exists past the contact).
function Reconcile.offsetFrom(drawnPos: Vector3, pathAtStart: Vector3): Vector3
	return drawnPos - pathAtStart
end

-- The part of `offset` still drawn after `elapsed` seconds of a `duration`-second catch-up.
function Reconcile.offsetAt(offset: Vector3, elapsed: number, duration: number): Vector3
	return offset * (1 - Reconcile.weight(elapsed, duration))
end

-- R-164 (A-122): an R-072 offset split into its part in the new path's vertical plane (`dir` = its velocity where
-- the drawn ball joins it) and the sideways rest (horizontal, normal to that plane). A corner spike adopted late on an
-- in-reach client starts with the overshoot on the set: in the spike's plane it reads as extra speed / a hitch (as
-- today), sideways it reads as a kink, so the two decay at different rates. A straight spike's overshoot is all in
-- its plane (sideways 0: unchanged). No horizontal motion in `dir` keeps everything in the plane (no split).
function Reconcile.splitOffset(offset: Vector3, dir: Vector3): (Vector3, Vector3)
	local h = Vector3.new(-dir.Z, 0, dir.X)
	local m = h.Magnitude
	if m < 1e-6 or m ~= m then
		return offset, Vector3.zero
	end
	local n = h / m
	local side = n * offset:Dot(n)
	return offset - side, side
end

-- The sideways part still drawn on the `frame`-th drawn frame after the adoption (1 = the first one): linear to 0
-- over `frames` frames (Ball.SideCatchupFrames). frames <= 0 -> gone on the first frame.
function Reconcile.sideAt(side: Vector3, frame: number, frames: number): Vector3
	if frames <= 0 then
		return Vector3.zero
	end
	return side * math.max(0, 1 - frame / frames)
end

-- R-164: the whole drawn offset of a split catch-up: the along part over `duration` (R-072's smoothstep, unchanged),
-- the sideways part over `frames` drawn frames. The drawn clock is not touched: only the position offset.
function Reconcile.splitOffsetAt(
	along: Vector3,
	side: Vector3,
	elapsed: number,
	duration: number,
	frame: number,
	frames: number
): Vector3
	return Reconcile.offsetAt(along, elapsed, duration) + Reconcile.sideAt(side, frame, frames)
end

return Reconcile
