--!strict
-- Reconcile (T-017): pure helpers for blending the drawn ball from one trajectory to another (client prediction ->
-- server answer, or back to the old path on a rejected touch). No Instance / `game` access (unit-tested in Lune).
--
-- Both trajectories are evaluated at the same (current) time every frame and the drawn position moves from the
-- first to the second with weight smoothstep(elapsed / duration), so the blend follows both moving paths and ends
-- exactly on the target with zero relative velocity.

local Reconcile = {}

-- Classic smoothstep 3x^2 - 2x^3 on x clamped to 0..1.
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

return Reconcile
