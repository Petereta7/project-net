--!strict
-- FreezePredict (R-038 slice 2, A-110 §2 + §3): the Stillpoint hitter's predicted freeze and the frozen ball's hold, as
-- pure decisions (no Instance / `game` access, loads in Lune). FreezeController keeps the State and does what the
-- actions say (GameClock.predictFreeze / cancelPrediction); BallRenderer keeps the Hold.
--
-- Prediction phases:
--   idle       nothing predicted
--   predicted  our press froze the local clock (GameClock.predictFreeze), no answer yet
--   waiting    another player's freeze won the race (their Net.Freeze, or our answer "frozen"): the screen stays gray
--              until their attribute takes the clock over, so there is no gray flicker across the switch
--   confirmed  the server accepted (TechniqueResult "accepted" or our own Net.Freeze), until its attribute takes over
-- Exits (A-110 §3, class D): any other rejection, no answer within Ball.PredictionTimeout (predicted / waiting), the
-- prediction's own until passing (any phase), or a character reset -> "cancel" (ungray, unanchor, restore velocities;
-- the ball goes back to the server's path). The server's attribute landing ends the phase with nothing to undo.

export type Phase = "idle" | "predicted" | "waiting" | "confirmed"

export type State = {
	phase: Phase,
	clientTime: number?, -- the press's clientTime (TechniqueResult echoes it)
	sentAt: number, -- real server time of the press (GameClock.realNow: runs through freezes)
}

-- What the hitter's client knows at the press. All must hold to predict; otherwise the request goes unpredicted.
export type Facts = {
	alive: boolean, -- a live character with a root
	airborne: boolean,
	frozen: boolean, -- GameClock.isFrozen() (or a freeze still shown by the attribute: GameClock.frozenUntil() ~= nil)
	ballInside: boolean, -- the drawn ball is inside the spike sphere x Zone now
	cooldownReady: boolean, -- the last answer's cooldown has run out on the game clock
}

export type Action = "none" | "keep" | "cancel"

local Reconcile = require("./Reconcile")

local FreezePredict = {}

function FreezePredict.new(): State
	return { phase = "idle", clientTime = nil, sentAt = 0 }
end

-- Does the press predict? (The server judges it anyway; a wrong guess costs one gray round trip.)
function FreezePredict.canPredict(f: Facts): boolean
	return f.alive and f.airborne and not f.frozen and f.ballInside and f.cooldownReady
end

-- The press predicted (GameClock.predictFreeze returned true).
function FreezePredict.start(s: State, clientTime: number, sentAt: number)
	s.phase, s.clientTime, s.sentAt = "predicted", clientTime, sentAt
end

local function toIdle(s: State)
	s.phase, s.clientTime = "idle", nil
end

-- Is an activation answer for this prediction? (An answer with no clientTime is taken as ours.)
local function ours(s: State, clientTime: number?): boolean
	return clientTime == nil or clientTime == s.clientTime
end

-- TechniqueResult (activation, not a pick) for the press `clientTime`.
function FreezePredict.onResult(s: State, result: string, clientTime: number?): Action
	if s.phase == "idle" or not ours(s, clientTime) then
		return "none"
	end
	if result == "accepted" then
		s.phase = "confirmed"
		return "keep"
	end
	if s.phase == "confirmed" then
		return "none" -- our own Net.Freeze already confirmed it
	end
	if result == "frozen" then
		s.phase = "waiting" -- another freeze won: stay gray for its attribute
		return "keep"
	end
	toIdle(s)
	return "cancel"
end

-- Net.Freeze { active = true } arrived; `isOurs` = its hitterId is the local player.
function FreezePredict.onFreeze(s: State, isOurs: boolean): Action
	if s.phase == "idle" then
		return "none"
	end
	s.phase = if isOurs then "confirmed" else "waiting"
	return "keep"
end

-- A character reset / respawn / death of ours during the prediction.
function FreezePredict.onReset(s: State): Action
	if s.phase == "idle" then
		return "none"
	end
	toIdle(s)
	return "cancel"
end

-- Every frame. `predictedLive` = GameClock.isPredicted() (false once the server's attribute took the clock over, or it
-- was cancelled), `clock` = real server time (as sentAt), `pastUntil` = real time reached the prediction's until.
function FreezePredict.tick(
	s: State,
	predictedLive: boolean,
	clock: number,
	timeout: number,
	pastUntil: boolean
): Action
	if s.phase == "idle" then
		return "none"
	end
	if not predictedLive then
		toIdle(s) -- the server's freeze holds the clock now (or nothing does): nothing to undo
		return "none"
	end
	if pastUntil then
		toIdle(s)
		return "cancel"
	end
	if s.phase ~= "confirmed" and clock - s.sentAt > timeout then
		toIdle(s)
		return "cancel"
	end
	return "none"
end

-- The ball while frozen (A-110 §2): held at one point, blended to a new one over the reconcile time.
export type Hold = { pos: Vector3, from: Vector3?, startedAt: number }

FreezePredict.HoldEpsilon = 1e-3 -- studs: a new contact point closer than this is the same point (no blend)

function FreezePredict.hold(pos: Vector3): Hold
	return { pos = pos, from = nil, startedAt = 0 }
end

-- Where the held ball is drawn at real time `at`.
function FreezePredict.holdSample(h: Hold, at: number, blendTime: number): Vector3
	local from = h.from
	if not from then
		return h.pos
	end
	local elapsed = at - h.startedAt
	if elapsed >= blendTime then
		return h.pos
	end
	return Reconcile.blend(from, h.pos, elapsed, blendTime)
end

-- R-038 (remote drawDelay): whether the hold draws the ball this frame.
--   frozen         the clock shows the freeze -> held;
--   not sawFrozen  Net.Freeze came before the clock shows it -> held until the freeze ends (`ended`: Net.Freeze inactive);
--   after it       held while the drawn clock (now - drawDelay) is still before `holdAt`, the frozen game instant the hold
--                  stands for. A client drawing the ball drawDelay behind (a remote touch) would otherwise draw the
--                  shifted path at holdAt - drawDelay on the unfreeze: the ball jumps back by drawDelay x speed and
--                  flies through the contact point a second time. With drawDelay 0 (the hitter) nothing changes.
function FreezePredict.holdShown(
	frozen: boolean,
	sawFrozen: boolean,
	ended: boolean,
	drawClock: number,
	holdAt: number?
): boolean
	if frozen then
		return true
	end
	if sawFrozen then
		return holdAt ~= nil and drawClock < holdAt
	end
	return not ended
end

-- R-038 slice 5 (A-112 §1): the hold also waits for the freeze's end path. After the unfreeze (`sawFrozen`, not
-- `frozen`), while no end path of this freeze has arrived (`endSeen`: a pick, or the timeout / "left" drop), the ball
-- stays held, at most `timeout` (Ball.PredictionTimeout) real seconds after the unfreeze (`sinceUnfreeze`); then it is
-- released to the live path as before (the release blend). Otherwise a client drawing at drawDelay 0 draws the live
-- path forward from the contact for one way, then the drop switches in back at the contact point. Combined with
-- holdShown by `or`: slice 4's drawn-clock rule is the other way to keep the hold.
function FreezePredict.awaitsEnd(
	frozen: boolean,
	sawFrozen: boolean,
	endSeen: boolean,
	sinceUnfreeze: number,
	timeout: number
): boolean
	if frozen or not sawFrozen or endSeen then
		return false
	end
	return sinceUnfreeze < timeout -- NaN -> false: released
end

-- R-208 (2): the freeze attribute turned on while a hold exists. A hold that has already seen an unfreeze
-- (`unfrozeAt` ~= nil: it is in its tail, waiting for the end path or drawing behind) meets a new freeze (another
-- Stillpoint): its freeze fields must restart, or unfreeze #2 measures the end-path wait from unfreeze #1 and releases at
-- once. A hold that hasn't unfrozen yet is the same freeze (Net.Freeze came before the attribute).
function FreezePredict.isNewFreeze(hasHold: boolean, unfrozeAt: number?): boolean
	return hasHold and unfrozeAt ~= nil
end

-- R-038 Pass (Studio, lag 0.1): a refused press's predicted freeze is cancelled (Changed(false) after the gray), and no
-- end path ever comes for it: the server never froze. Without this the hold took the cancel for an unfreeze and
-- awaitsEnd kept the drawn ball standing at the press point for the whole PredictionTimeout (1 s), then blended it
-- ~21 studs to the landed ball. `atHold` / `now` = GameClock.cancelCount() when the hold started / now: any cancel
-- since the hold started -> treat the end as seen (released on the drawn clock like before slice 5). Non-numbers -> false.
function FreezePredict.cancelledSince(atHold: unknown, now: unknown): boolean
	return type(atHold) == "number" and type(now) == "number" and now > atHold
end

FreezePredict.EndEpsilon = 1e-3 -- s: an end path starts at the frozen instant (server gameT = the client's holdAt)

-- A-112 §1: is an authoritative path starting at `t0` this freeze's end path? Its first one starting at the frozen
-- instant `holdAt` or later (the pick and the drop both start there; the shifted live path starts before it). No
-- instant (the clock never showed the freeze) -> false.
function FreezePredict.isEndPath(t0: number, holdAt: number?): boolean
	return holdAt ~= nil and t0 >= holdAt - FreezePredict.EndEpsilon
end

-- A-112 §2: the payload's `freezeDrop` field, untrusted shape: only `true` marks the freeze's own drop.
function FreezePredict.isFreezeDrop(v: any): boolean
	return v == true
end

-- A-112 §2: is a path given the R-072 catch-up (drawn from its start, drawDelay = its lateness, capped), instead of
-- the switch at once? Only the freeze's own drop, and only when the drawn clock is already at or past its t0 (a drop
-- starting after the drawn clock waits behind the drawn path, as any path does).
function FreezePredict.catchesUp(freezeDrop: any, drawClock: number, t0: number): boolean
	return FreezePredict.isFreezeDrop(freezeDrop) and drawClock >= t0
end

-- R-038: the drawn-clock time the hold's release measures its offset against. The path's own motion since the held
-- instant `holdAt` over one frame (`natural` = the drawn clock's largest step this frame) is not a jump: the offset is
-- taken at max(holdAt, clock - natural), so an accepted freeze releases with no blend and a clock that jumped (a
-- cancelled prediction, a late pick end) blends all but one frame of it. No instant, or a non-finite step -> clock.
function FreezePredict.releaseRef(clock: number, holdAt: number?, natural: number): number
	if holdAt == nil or not (natural >= 0 and natural < math.huge) then
		return clock
	end
	return math.min(clock, math.max(holdAt, clock - natural))
end

-- The server's contactPos arrived (Net.Freeze): blend from where the ball is drawn now to it, unless it is the same
-- point. Returns the new Hold.
function FreezePredict.retarget(h: Hold, target: Vector3, at: number, blendTime: number): Hold
	local drawnNow = FreezePredict.holdSample(h, at, blendTime)
	if (target - drawnNow).Magnitude <= FreezePredict.HoldEpsilon then
		return { pos = target, from = nil, startedAt = at }
	end
	return { pos = target, from = drawnNow, startedAt = at }
end

return FreezePredict
