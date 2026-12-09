--!strict
-- FreezeMirror (R-038 slice 2, A-110 §3): the client's game clock across Stillpoint freezes, as pure state so the hand-off
-- and exit rows run offline. GameClock (client side) keeps one Mirror and passes it the real server time / os.clock.
--
-- Two sources hold the clock:
--   * the server's NetFreezeClock attribute (FreezeClock.encode: total of finished freezes, real start of the running
--     one or 0, its real untilT), applied with `apply`;
--   * the hitter's own predicted freeze (`predict`): from the press, game time stands at the press's game time
--     `pressGame` until real `untilReal` (= pressReal + FreezeTime, the server's untilReal per A-110 §1).
-- When the server's freeze lands while predicted, the mirror takes over (the prediction is absorbed, the clock stays
-- held, no Changed): game time moves from pressGame to the server's instant gR then, and nothing that runs on localNow
-- sees it. A prediction can also be cancelled (rejected / timeout / reset).
--
-- localNow (os.clock based, for client-only timers and the animation) stands still from the moment the clock is held
-- (the press for a prediction, the attribute's arrival otherwise) until the running freeze's real until, and resumes
-- with no step: on release, the stall it actually stood still for is added to the total, so |ΔlocalNow| across the
-- hand-off and across the unfreeze frame is the frame's own dt. (Before R-038 the release added the server's frozen
-- duration and the stall was capped at untilT - start, so localNow stood still a one-way trip past untilT: R-138.)
--
-- R-246: the hitter's own pick predicts the release (`predictRelease`): the server's running freeze is shown as ended at
-- the click's real time `releaseAt`, the instant the server will end it at (GameClock.unfreeze(atReal)). Game time
-- resumes from the click (now = real - total - (releaseAt - start)), which is exactly what the server's attribute says
-- once it lands with the freeze finished at that instant (no step; a step of the difference otherwise). A rejected /
-- timed-out pick drops it (`cancelRelease`): the freeze is shown again at the same held game instant. Any attribute
-- whose running start differs (the server finished it, at the click or at its timeout, or a new freeze) clears it.

export type Predicted = { pressGame: number, untilReal: number }

export type Mirror = {
	total: number, -- server: frozen time of finished freezes
	start: number, -- server: real start of the running freeze (0 = none)
	untilT: number, -- server: its real untilT
	predicted: Predicted?,
	releaseAt: number?, -- R-246: the shown server freeze ends at this real time (the hitter's predicted pick)
	localTotal: number, -- os.clock seconds localNow skipped
	localAt: number?, -- os.clock when the clock was held (nil = running)
	localAtReal: number, -- real server time then
}

local FreezeMirror = {}

function FreezeMirror.new(): Mirror
	return {
		total = 0,
		start = 0,
		untilT = 0,
		predicted = nil,
		releaseAt = nil,
		localTotal = 0,
		localAt = nil,
		localAtReal = 0,
	}
end

-- Is the clock held by a source (the attribute shows a running freeze, or a prediction is live)? This is the state
-- GameClock.Changed reports; the time-based end at untilT is isFrozen's.
function FreezeMirror.held(m: Mirror): boolean
	return (m.start > 0 and m.releaseAt == nil) or m.predicted ~= nil
end

-- Real until of what holds the clock (the server's freeze wins over a prediction), nil when nothing holds it.
function FreezeMirror.untilReal(m: Mirror): number?
	if m.start > 0 then
		return if m.releaseAt == nil then m.untilT else nil
	end
	local p = m.predicted
	return if p then p.untilReal else nil
end

-- Is the world frozen at real time `real`?
function FreezeMirror.isFrozen(m: Mirror, real: number): boolean
	if m.start > 0 then
		return real >= m.start and real < math.min(m.untilT, m.releaseAt or math.huge)
	end
	local p = m.predicted
	return p ~= nil and real < p.untilReal
end

-- Game time at real time `real`.
function FreezeMirror.now(m: Mirror, real: number): number
	if m.start > 0 and real >= m.start then
		return real - m.total - (math.min(real, m.untilT, m.releaseAt or math.huge) - m.start)
	end
	local p = m.predicted
	if m.start == 0 and p and real < p.untilReal then
		return p.pressGame
	end
	return real - m.total
end

-- How long localNow stands still at most from localAt (real seconds to the until, never negative).
local function cap(m: Mirror): number
	local u = FreezeMirror.untilReal(m)
	return if u then math.max(0, u - m.localAtReal) else 0
end

-- localNow at os.clock `clock`.
function FreezeMirror.localNow(m: Mirror, clock: number): number
	local at = m.localAt
	if at then
		return clock - m.localTotal - math.min(clock - at, cap(m))
	end
	return clock - m.localTotal
end

-- Release the local stall (adds what it stood still for, so localNow doesn't step).
local function release(m: Mirror, clock: number)
	local at = m.localAt
	if at then
		m.localTotal += math.min(math.max(0, clock - at), cap(m))
		m.localAt = nil
	end
end

-- The attribute arrived (decoded). A running server freeze absorbs a prediction (ours accepted, or another player's
-- freeze that won the race): the clock stays held across the switch and the stall keeps its start at the press.
-- Returns (changed, held): changed = held(m) differs from before (GameClock.Changed).
function FreezeMirror.apply(
	m: Mirror,
	total: number,
	start: number,
	untilT: number,
	real: number,
	clock: number
): (boolean, boolean)
	local was = FreezeMirror.held(m)
	local keepRelease = m.releaseAt ~= nil and start > 0 and start == m.start -- R-246: the same freeze still runs
	local holds = (start > 0 and not keepRelease) or m.predicted ~= nil
	if was and not holds then
		release(m, clock) -- bounded by the until that held it (a pick ends sooner: the stall is clock - at)
	end
	m.total, m.start, m.untilT = total, start, untilT
	if not keepRelease then
		m.releaseAt = nil
	end
	if start > 0 then
		m.predicted = nil
	end
	if holds and m.localAt == nil then
		m.localAt, m.localAtReal = clock, real
	end
	return holds ~= was, holds
end

-- The hitter pressed: hold game time at `pressGame` until real `untilReal`. Refused (false) while the attribute still
-- shows a freeze (also one past its untilT whose end hasn't arrived yet: that press goes unpredicted), while a
-- prediction is live, or when the until isn't ahead. Returns true when the clock became held (Changed(true)).
function FreezeMirror.predict(
	m: Mirror,
	pressGame: number,
	untilReal: number,
	real: number,
	clock: number
): boolean
	if m.start > 0 or m.predicted ~= nil or not (untilReal > real) then
		return false
	end
	m.predicted = { pressGame = pressGame, untilReal = untilReal }
	m.localAt, m.localAtReal = clock, real
	return true
end

-- Drop the prediction (rejected / timeout / reset). Returns true when the clock is no longer held (Changed(false));
-- false when nothing is predicted (never made, or already absorbed by the server's freeze).
function FreezeMirror.cancel(m: Mirror, clock: number): boolean
	if m.predicted == nil then
		return false
	end
	release(m, clock) -- while the prediction's until still bounds the stall
	m.predicted = nil
	return true
end

-- R-246: can the hitter's pick predict the release now? Only while the server's freeze is shown (not a prediction of
-- ours the attribute hasn't confirmed), not already released, and before its until.
function FreezeMirror.canPredictRelease(m: Mirror, real: number): boolean
	return m.start > 0 and m.releaseAt == nil and m.predicted == nil and real < m.untilT
end

-- R-246: the hitter clicked a pick at real `atReal` (clamped into [start, min(real, untilT)]; non-finite -> real): the
-- shown freeze ends there. Returns true when the clock runs again (Changed(false)); false when refused
-- (canPredictRelease).
function FreezeMirror.predictRelease(m: Mirror, atReal: number, real: number, clock: number): boolean
	if not FreezeMirror.canPredictRelease(m, real) then
		return false
	end
	local at = if atReal == atReal and atReal ~= math.huge and atReal ~= -math.huge then atReal else real
	release(m, clock) -- while the server's until still bounds the stall
	m.releaseAt = math.clamp(at, m.start, math.min(real, m.untilT))
	return true
end

-- R-246: drop the predicted release (the pick was rejected / not answered): the freeze is held again at the same game
-- instant (frozen game time never moved). Returns true when the clock is held again (Changed(true)); false when no
-- release is predicted (never made, or the server's attribute already finished the freeze).
function FreezeMirror.cancelRelease(m: Mirror, real: number, clock: number): boolean
	if m.releaseAt == nil or m.start == 0 then
		return false
	end
	m.releaseAt = nil
	m.localAt, m.localAtReal = clock, real
	return true
end

return FreezeMirror
