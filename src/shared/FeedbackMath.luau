--!strict
-- FeedbackMath (T-043): the pure rules behind the contact thump + air puff (ContactFeedback controller). No Instances.
--
--     local volume, pitch = FeedbackMath.touchSound("Spike", ClientSettings.get("SoundVolume")) -- 0.72, 0.85
--     local volume = FeedbackMath.bounceVolume(12, 1)  -- floor bounce at 12 studs/s -> 0.35
--     local played = FeedbackMath.newPlayed()
--     FeedbackMath.remember(played, clientTime)        -- the hitter played its predicted touch
--     FeedbackMath.shouldPlayTouch(payload, localUserId, played) -- false for that touch's server echo
--     FeedbackMath.playOnce(netMemo, netTime, hitPos)  -- R-146: false for the same net hit drawn again
--
-- Touch broadcasts: a BallTrajectory is a player touch when it carries a toucher and the echoed requestTime (the server
-- sets requestTime only for accepted TouchRequests; net bounces, tape deflections, antenna drops, practice / debug
-- launches have none; R-035: a player's serve toss carries one but is never a touch). The hitter's own touch plays at
-- prediction time, so its echo (same toucher + requestTime) is skipped; everyone else's touch plays when the broadcast arrives.

local Config = require("./Config")

local FeedbackMath = {}

export type Played = {
	times: { number }, -- request times already played by the local player, oldest first
}

type SoundSpec = { Volume: number, Pitch: number }

-- Volume (already x master) and pitch of one touch kind's thump. Unknown kinds (e.g. "Toss") -> 0 volume.
--
-- T-189 part 0 (GAMEFEEL_CAMERA_AUDIO_HAPTICS §3): with a `power` the thump is tiered (Config.Feedback.Tiers):
-- - `power` (0..1, the outgoing |v0| / the kind's max speed): a Tiers.Power kind (Spike) is Soft below HeavyPower and
--   rises to Heavy at 1, its pitch falling to HeavySemitones;
-- - `incoming` (studs/s, the ball's speed before the touch): a Tiers.Incoming kind (Receive / Dive) adds the low thud,
--   linear from SoftSpeed to HardSpeed;
-- - `grade` (the T-165 timing grade, toucher only): Tiers.Grade's semitones (a perfect set rings higher);
-- - `jitter` (-1..1, the caller's random draw, e.g. Random:NextNumber(-1, 1)): +- SpreadSemitones on every play, so the
--   same touch never repeats exactly. Clamped, so the spread can never exceed SpreadSemitones.
-- No `power` -> exactly the flat Kinds values (today's callers unchanged).
function FeedbackMath.touchSound(
	kind: string,
	master: number,
	power: number?,
	incoming: number?,
	grade: string?,
	jitter: number?
): (number, number)
	local spec = (Config.Feedback.Kinds :: any)[kind] :: SoundSpec?
	if not spec then
		return 0, 1
	end
	local m = math.clamp(master, 0, 1)
	if power == nil then
		return spec.Volume * m, spec.Pitch
	end
	local tiers = Config.Feedback.Tiers
	local p = math.clamp(power, 0, 1)
	local volume = spec.Volume
	local semis = 0
	local ladder = (tiers.Power :: any)[kind]
	if ladder then
		local heavy = tiers.HeavyPower
		local u = if p > heavy and heavy < 1 then (p - heavy) / (1 - heavy) else 0
		volume = ladder.Soft + (ladder.Heavy - ladder.Soft) * u
		semis += ladder.HeavySemitones * u
	end
	local inc = tiers.Incoming
	if incoming ~= nil and (inc.Kinds :: any)[kind] then
		local u = math.clamp((incoming - inc.SoftSpeed) / (inc.HardSpeed - inc.SoftSpeed), 0, 1)
		semis += inc.HardSemitones * u
		volume *= 10 ^ (inc.HardGainDb * u / 20)
	end
	if grade ~= nil then
		local byGrade = (tiers.Grade :: any)[kind]
		semis += (byGrade and byGrade[grade]) or 0
	end
	local j = jitter or 0
	if j ~= j then
		j = 0 -- NaN: no spread rather than a NaN pitch
	end
	semis += math.clamp(j, -1, 1) * tiers.SpreadSemitones
	return math.clamp(volume, 0, 1) * m, spec.Pitch * 2 ^ (semis / 12)
end

-- T-187 item 4: the soft press tick (PressAck) for a touch kind: the kind's thump x Feedback.PressTickScale (< 1, so
-- always quieter than the thump), pitched up by Feedback.PressTickPitch. Unknown kinds -> 0 volume.
function FeedbackMath.pressTick(kind: string, master: number): (number, number)
	local volume, pitch = FeedbackMath.touchSound(kind, master)
	return volume * Config.Feedback.PressTickScale, pitch * Config.Feedback.PressTickPitch
end

-- Floor-bounce thump volume (x master): 0 at or below Bounce.MinSpeed (studs/s, vertical impact speed), rising
-- linearly to Bounce.MaxVolume at Bounce.FullSpeed and capped there.
function FeedbackMath.bounceVolume(speed: number, master: number): number
	local b = Config.Feedback.Bounce
	if speed <= b.MinSpeed then
		return 0
	end
	local f = math.clamp((speed - b.MinSpeed) / (b.FullSpeed - b.MinSpeed), 0, 1)
	return b.MaxVolume * f * math.clamp(master, 0, 1)
end

-- Puff start / end diameter for a touch kind (Spike x SpikePuffScale).
function FeedbackMath.puffSizes(kind: string): (number, number)
	local f = Config.Feedback
	local scale = if kind == "Spike" then f.SpikePuffScale else 1
	return f.PuffStartSize * scale, f.PuffEndSize * scale
end

-- T-187 item 2: where the puff of a touch at `contact` goes. Behind the ball, never on it: along -vOut (the ball's
-- outgoing velocity) by the ball's radius + the puff's END radius + Feedback.PuffBehindGap, so even the fully grown
-- puff stays clear of the ball at the contact, and the ball only moves away from it. A ball leaving at (almost) no speed
-- has no "behind": then `fallback` (unit, e.g. the camera look = away from the viewer) gives the direction; with no
-- fallback either, straight down.
function FeedbackMath.puffCentre(contact: Vector3, vOut: Vector3?, kind: string, fallback: Vector3?): Vector3
	local _, to = FeedbackMath.puffSizes(kind)
	local gap = Config.Ball.Diameter / 2 + to / 2 + Config.Feedback.PuffBehindGap
	local dir: Vector3
	if vOut and vOut.Magnitude > 1e-3 then
		dir = -vOut.Unit
	elseif fallback and fallback.Magnitude > 1e-3 then
		dir = fallback.Unit
	else
		dir = Vector3.new(0, -1, 0)
	end
	return contact + dir * gap
end

function FeedbackMath.newPlayed(): Played
	return { times = {} }
end

-- Remember a request time the local player already played (keeps the last Config.Feedback.DedupeMemory).
function FeedbackMath.remember(played: Played, requestTime: number)
	table.insert(played.times, requestTime)
	while #played.times > Config.Feedback.DedupeMemory do
		table.remove(played.times, 1)
	end
end

-- Is this BallTrajectory payload a player touch that should play now? Removes a matched request time (each echo
-- is suppressed once).
function FeedbackMath.shouldPlayTouch(
	payload: { toucher: number?, requestTime: number?, kind: string? },
	localUserId: number,
	played: Played
): boolean
	local requestTime = payload.requestTime
	if payload.toucher == nil or requestTime == nil then
		return false -- bounce / tape / drop / launch, not a touch
	end
	if payload.kind == "Toss" or payload.kind == "JumpToss" then
		return false -- R-035: a player's serve toss echoes its press time too, but it is not a contact
	end
	if payload.toucher ~= localUserId then
		return true
	end
	local i = table.find(played.times, requestTime)
	if i then
		table.remove(played.times, i)
		return false
	end
	return true -- our touch that wasn't predicted (no local prediction ran): play it now
end

-- R-146: one sound per physical event. The hitter's predicted path and the server's answer are the same path (shared
-- builder, error 0; the answer's t0 differs by the clamp's skew), so both reach the net / the floor at the same point a
-- few ms apart. `last` is the last such event that played.
export type Event = { at: number, pos: Vector3 }
export type EventMemo = { last: Event? }

-- True when `last` exists and (at, pos) is within maxDt s and maxDist studs of it (the same event drawn twice).
function FeedbackMath.sameEvent(
	last: Event?,
	at: number,
	pos: Vector3,
	maxDt: number,
	maxDist: number
): boolean
	if last == nil then
		return false
	end
	return math.abs(at - last.at) <= maxDt and (pos - last.pos).Magnitude <= maxDist
end

-- Should the event at (at, pos) play? False when it repeats memo.last (Feedback.SameEventTime / SameEventDistance).
-- A played event becomes memo.last; a repeat leaves it as is.
function FeedbackMath.playOnce(memo: EventMemo, at: number, pos: Vector3): boolean
	local f = Config.Feedback
	if FeedbackMath.sameEvent(memo.last, at, pos, f.SameEventTime, f.SameEventDistance) then
		return false
	end
	memo.last = { at = at, pos = pos }
	return true
end

return FeedbackMath
