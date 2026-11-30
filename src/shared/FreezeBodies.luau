--!strict
-- FreezeBodies (R-038 slice 3, A-110 §2 / R-038 fix 3): on a client, the other players' characters blend into the place
-- the server holds them at during a Stillpoint freeze, instead of snapping. Pure (no Instance / `game` access; Lune-tested).
--
-- The server anchors every player's root at the freeze (the hitter at his root at the press, A-110 §1), so on another
-- client each body jumps from where it was drawn to the server's anchor the frame the anchor replicates: the hitter by
-- about d x his speed, everyone by the interpolation delay x speed. FreezeController calls `step` once per frame for
-- each other player's root with what the root reads (`read`) and whether it is anchored:
--   * free (not anchored): the drawn CFrame is remembered; nothing is written; any blend is dropped (the unfreeze, or
--     no freeze at all: characters are only ever anchored by a freeze).
--   * anchored, first frame: blend from the last drawn CFrame to `read` (the server's anchor) over `blendTime` real
--     seconds (Reconcile.weight, smoothstep); closer than Epsilon = no blend.
--   * anchored, later frames: `read` differs from what we wrote last frame = the server moved the anchor (a later
--     packet, or the hitter's anchor after a plain hold) -> retarget from where the body is drawn now.
-- Returns the CFrame to write this frame, or nil (write nothing: the replicated value is what is drawn). The write is
-- local only: an anchored part the server owns keeps a client's local CFrame until the server changes it again.

local Reconcile = require("./Reconcile")

local FreezeBodies = {}

FreezeBodies.Epsilon = 1e-3 -- studs: a target closer than this to the drawn body is the same place (no blend)

export type Blend = {
	from: CFrame,
	to: CFrame,
	startedAt: number,
	written: CFrame?, -- what step returned last (nil once the blend has ended on `to`)
}

export type State = {
	last: { [any]: CFrame }, -- each body's drawn CFrame on its last free frame
	blends: { [any]: Blend }, -- anchored bodies (a blend that has ended has written = nil and is drawn at `to`)
}

function FreezeBodies.new(): State
	return { last = {}, blends = {} }
end

local function far(a: CFrame, b: CFrame): boolean
	if (a.Position - b.Position).Magnitude > FreezeBodies.Epsilon then
		return true
	end
	-- rotation: compare the look and up vectors (a turned body counts as moved)
	return (a.LookVector - b.LookVector).Magnitude > FreezeBodies.Epsilon
		or (a.UpVector - b.UpVector).Magnitude > FreezeBodies.Epsilon
end

-- Where a blend draws the body at real time `at`.
function FreezeBodies.sample(b: Blend, at: number, blendTime: number): CFrame
	local elapsed = at - b.startedAt
	if elapsed >= blendTime then
		return b.to
	end
	return b.from:Lerp(b.to, Reconcile.weight(elapsed, blendTime))
end

-- One body, one frame. See the header. `key` is any stable id (the root part).
function FreezeBodies.step(
	s: State,
	key: any,
	read: CFrame,
	anchored: boolean,
	at: number,
	blendTime: number
): CFrame?
	if not anchored then
		s.last[key] = read
		s.blends[key] = nil
		return nil
	end
	local b = s.blends[key]
	if b == nil then
		local from = s.last[key]
		if not from or not far(from, read) then
			-- drawn where it reads already: an ended blend, so a later server move still blends from here
			s.blends[key] = { from = read, to = read, startedAt = at - blendTime, written = nil }
			return nil
		end
		local nb: Blend = { from = from, to = read, startedAt = at, written = nil }
		s.blends[key] = nb
		b = nb
	else
		local shown = b.written or b.to
		if far(shown, read) then
			-- the server moved the anchor since our last write: blend on from where the body is drawn now
			local nb: Blend = { from = shown, to = read, startedAt = at, written = nil }
			s.blends[key] = nb
			b = nb
		elseif b.written == nil then
			return nil -- ended on `to` and nothing new
		end
	end
	local blend = b
	local drawn = FreezeBodies.sample(blend, at, blendTime)
	if at - blend.startedAt >= blendTime then
		blend.written = nil -- this frame writes `to` exactly; later frames write nothing
	else
		blend.written = drawn
	end
	return drawn
end

-- A body that left (its root removed): forget it.
function FreezeBodies.forget(s: State, key: any)
	s.last[key] = nil
	s.blends[key] = nil
end

return FreezeBodies
