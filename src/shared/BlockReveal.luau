--!strict
-- BlockReveal (R-062): how a client draws a Block the server resolved on the hitter's rewound spike path (T-089).
-- Pure (no Instance / `game` access), unit-tested in Lune.
--
-- The spike of a server-resolved block is never broadcast on its own, so until the Block payload arrives every
-- client draws the set flying on past the hitter (often over the net). The Block payload carries the spike
-- (Types.ResolvedSpikePayload). From the frame the payload arrives (`start`, server time) the drawn ball follows a
-- composite path, the spike up to the entry time and the block path after it, played on a rendered clock `tau` that
-- starts behind real time and catches up over `duration`:
--
--   tau(t)    = t - lag x (1 - w),  w = smoothstep((t - start) / duration), lag = start - tau0
--   drawn(t)  = composite(tau(t)) + offset x (1 - w),  offset = drawnPos - composite(tau0)
--
-- * Via the spike (`viaSpike`): the drawn ball has not crossed the net plane yet (it is still on the hitter's side).
--   tau0 = the spike's contact time, so the ball visibly goes contact -> entry on the spike, then off the block.
-- * From past the net: the drawn ball already crossed the net plane. tau0 = the entry, so the ball turns back at the
--   block contact without replaying a spike that would cross the net again.
--
-- At t = start the drawn ball is exactly where it was (no snap). At t >= start + duration it is exactly on the block
-- path at real time (lag and offset are gone, zero relative velocity: smoothstep). tau never runs backwards: it runs
-- at 1 + lag x w' >= 1 (catching up).

local Reconcile = require("./Reconcile")
local Trajectory = require("./Trajectory")
local Types = require("./Types")

type Trajectory = Trajectory.Trajectory

local BlockReveal = {}

export type Spike = {
	traj: Trajectory,
	kind: Types.TouchKind, -- "Spike" or "Feint"
	toucher: number,
	requestTime: number?,
}

export type Reveal = {
	spike: Trajectory,
	entry: number, -- server time of the block contact (the block path's t0)
	start: number, -- server time the reveal started (the payload's arrival frame)
	tau0: number, -- rendered time at `start`
	lag: number, -- start - tau0 (>= 0)
	offset: Vector3, -- drawnPos - composite(tau0), decays to 0
	duration: number,
	viaSpike: boolean,
}

local MAX_CURVES = 8 -- a spike carries at most a couple; more is malformed

local function finite(x: unknown): boolean
	return type(x) == "number" and x == x and math.abs(x) ~= math.huge
end

local function finiteVector(v: unknown): boolean
	if typeof(v) ~= "Vector3" then
		return false
	end
	local u = v :: Vector3
	return finite(u.X) and finite(u.Y) and finite(u.Z)
end

local function validCurves(c: unknown): boolean
	if c == nil then
		return true
	end
	if type(c) ~= "table" then
		return false
	end
	local list = c :: { any }
	if #list > MAX_CURVES then
		return false
	end
	for _, curve in list do
		if
			type(curve) ~= "table"
			or not finiteVector(curve.amplitude)
			or (curve.amplitude :: Vector3).Y ~= 0
			or not finite(curve.frequency)
			or curve.frequency < 0
			or not finite(curve.phase)
		then
			return false
		end
	end
	return true
end

-- The payload's `spike` table as a trajectory + hitter, or nil when it is missing or malformed (then the client draws
-- the block only, as before R-062). Every field is checked: finite numbers / vectors, gravity > 0, drag >= 0, kind
-- Spike / Feint, an integer toucher, lateral curves.
function BlockReveal.spikeFromPayload(spike: unknown): Spike?
	if type(spike) ~= "table" then
		return nil
	end
	local s = spike :: { [string]: any }
	if not finiteVector(s.p0) or not finiteVector(s.v0) or not finite(s.t0) then
		return nil
	end
	if not finite(s.gravity) or s.gravity <= 0 or not finite(s.drag) or s.drag < 0 then
		return nil
	end
	if s.kind ~= "Spike" and s.kind ~= "Feint" then
		return nil
	end
	if not finite(s.toucher) or s.toucher ~= math.floor(s.toucher) then
		return nil
	end
	if s.requestTime ~= nil and not finite(s.requestTime) then
		return nil
	end
	if not validCurves(s.curves) then
		return nil
	end
	return {
		traj = Trajectory.new(s.p0, s.v0, s.t0, s.curves, s.gravity, s.drag),
		kind = s.kind,
		toucher = s.toucher,
		requestTime = s.requestTime,
	}
end

-- Where to start drawing. `drawnPos` = the ball as drawn on the last frame, `spike` / `block` = the two paths (the
-- block's t0 is the entry), `now` = server time, `netX` = the net plane, `duration` = the catch-up time.
function BlockReveal.plan(
	drawnPos: Vector3,
	spike: Trajectory,
	block: Trajectory,
	now: number,
	netX: number,
	duration: number
): Reveal
	local entry = block.t0
	local hitterSide = spike.p0.X - netX
	local drawnSide = drawnPos.X - netX
	-- Not past the net = on the hitter's side of the plane (or on it). A spike that started on the plane itself has
	-- no side: draw from the entry.
	local viaSpike = hitterSide ~= 0 and hitterSide * drawnSide >= 0 and entry > spike.t0
	local tau0 = math.min(if viaSpike then spike.t0 else entry, now)
	local startPos = if tau0 < entry then Trajectory.positionAt(spike, tau0) else block.p0
	return {
		spike = spike,
		entry = entry,
		start = now,
		tau0 = tau0,
		lag = now - tau0,
		offset = drawnPos - startPos,
		duration = duration,
		viaSpike = viaSpike,
	}
end

local function weight(r: Reveal, t: number): number
	return Reconcile.weight(t - r.start, r.duration)
end

-- The rendered time at server time `t` (= t once the reveal is done).
function BlockReveal.renderTime(r: Reveal, t: number): number
	return (BlockReveal.sample(r, t))
end

function BlockReveal.done(r: Reveal, t: number): boolean
	return t - r.start >= r.duration
end

-- The rendered time and the remaining offset at server time `t` (tau = t and offset = 0 once done). The drawn ball
-- = composite(tau) + offset: the spike path while tau < entry, the block path (advanced by the caller) after it.
function BlockReveal.sample(r: Reveal, t: number): (number, Vector3)
	local w = weight(r, t)
	return t - r.lag * (1 - w), r.offset * (1 - w)
end

-- The drawn position at server time `t` and tau. `blockAt(tau)` = the block path's position at rendered time tau (the
-- caller advances it through its own net bounce / landing, like the drawn track).
function BlockReveal.position(r: Reveal, t: number, blockAt: (tau: number) -> Vector3): (Vector3, number)
	local tau, offset = BlockReveal.sample(r, t)
	local base = if tau < r.entry then Trajectory.positionAt(r.spike, tau) else blockAt(tau)
	return base + offset, tau
end

-- Owed-rows Pass (R-061 / R-062 in Studio): is the drawn path already the local player's own block? Then the local
-- block check must not fire again. The reveal draws the stopped spike into our own box (and a wipe's block path points
-- into our court, so TouchMath.blockIncoming says yes): without this the blocker played BlockPress 2-3 times and sent
-- a late Block the server answers with "already blocked". A predicted block (toucher = us) is the same case.
function BlockReveal.isOwnBlock(kind: string?, toucher: number?, localUserId: number): boolean
	return kind == "Block" and toucher ~= nil and toucher == localUserId
end

return BlockReveal
