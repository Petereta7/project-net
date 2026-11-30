--!strict
-- Reconcile (T-017): pure helpers for blending the drawn ball from one trajectory to another (client prediction ->
-- server answer, or back to the old path on a rejected touch). No Instance / `game` access (unit-tested in Lune).
--
-- Both trajectories are evaluated at the same (current) time every frame and the drawn position moves from the
-- first to the second with weight smoothstep(elapsed / duration), so the blend follows both moving paths and ends
-- exactly on the target with zero relative velocity.

local Reconcile = {}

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

return Reconcile
