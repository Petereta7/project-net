--!strict
-- FreezeBodies (R-038 slice 3, A-110 §2 / R-038 fix 3): on a client, the other players' characters blend into the place
-- the server holds them at during a Stillpoint freeze, instead of snapping. Pure (no Instance / `game` access; Lune-tested).
--
-- The server anchors every player's root at the freeze (the hitter at his root at the press, A-110 §1), so on another
-- client each body jumps from where it was drawn to the server's anchor the frame the anchor replicates: the hitter by
-- about d x his speed, everyone by the interpolation delay x speed. FreezeController calls `step` once per frame for
-- each other player's root with what the root reads (`read`) and whether it is anchored:
--   * free (not anchored): the drawn CFrame is remembered; nothing is written; any blend is dropped (the unfreeze).
--   * anchored, first frame, a freeze seen (`freezeSeen`: the clock is frozen or an active Net.Freeze arrived and its
--     inactive one hasn't): blend from the last drawn CFrame to `read` (the server's anchor) over `blendTime` real
--     seconds (Reconcile.weight, smoothstep); closer than Epsilon = no blend.
--   * anchored, first frame, no freeze seen (R-151): a freeze isn't the only anchor. RoleService parks a spectator
--     anchored by the antenna, a teleport that must pop, not glide. But the freeze signal can land a frame after the
--     Anchored property (class K), so the body is **pending**: drawn at its last drawn CFrame for up to `pendingMax`
--     real seconds (Net.MaxRewind). A freeze seen inside that wait -> the blend from there, starting then. None ->
--     the replicated spot (`to`, kept from the edge frame: our local write hides it) is written once, exactly; never
--     anything in between.
--   * anchored, later frames: `read` differs from what we wrote last frame = the server moved the anchor (a later
--     packet, or the hitter's anchor after a plain hold) -> retarget from where the body is drawn now, inside a freeze;
--     outside one (a re-place of a parked body) -> nothing written, the replicated spot shows.
--   * a body already anchored when a freeze starts (a parked spectator) has no edge: nothing is written.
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
	pendingSince: number?, -- R-151: anchored with no freeze seen yet, since this real time (drawn at `from`)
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

local function ended(at: CFrame, now: number, blendTime: number): Blend
	return { from = at, to = at, startedAt = now - blendTime, written = nil }
end

-- One body, one frame. See the header. `key` is any stable id (the root part). `freezeSeen` / `pendingMax`: R-151.
function FreezeBodies.step(
	s: State,
	key: any,
	read: CFrame,
	anchored: boolean,
	at: number,
	blendTime: number,
	freezeSeen: boolean,
	pendingMax: number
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
			s.blends[key] = ended(read, at, blendTime)
			return nil
		end
		if not freezeSeen then
			-- R-151: anchored without a freeze (yet): held where it was drawn while the signal may still come
			s.blends[key] = { from = from, to = read, startedAt = at, written = from, pendingSince = at }
			return from
		end
		local nb: Blend = { from = from, to = read, startedAt = at, written = nil }
		s.blends[key] = nb
		b = nb
	elseif b.pendingSince ~= nil then
		local held = b.written or b.from
		if far(held, read) then
			b.to = read -- the server moved it during the wait (its change overwrote our local write)
		end
		if freezeSeen then
			-- the freeze arrived after the anchor: slice 3's blend from the last drawn place, starting now
			b.pendingSince = nil
			b.startedAt = at
		elseif at - b.pendingSince <= pendingMax then
			b.written = b.from
			return b.from
		else
			-- no freeze: a teleport (a park). The replicated spot, exactly, once; nothing after
			local to = b.to
			s.blends[key] = ended(to, at, blendTime)
			return to
		end
	else
		local shown = b.written or b.to
		if far(shown, read) then
			if not freezeSeen then
				-- R-151: a move outside a freeze (a parked body re-placed): the replicated spot shows, no glide
				s.blends[key] = ended(read, at, blendTime)
				return nil
			end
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
