--!strict
-- HitStop (T-162): the hitter's drawn body holds its contact pose for a few frames on a spike or block contact
-- (ANIMATION_AND_FEEL idea 2: Sakurai's hitlag, Lethal League's hit pause). Pure and cosmetic: BodyAnimator is the only
-- caller. The ball, the sim, the server, the hitboxes and every other body keep running.
--
-- A stop lives on the one-shot it belongs to (OneShot.stop, so replay checkpoints copy it with the shot):
--   at   = the shot's own clock (def seconds, as its keys) when the hitting hand reaches the contact key (contactAt);
--   len  = the hold, real seconds (Anim.HitStopFrames / HitStop.FrameRate: the same length at any frame rate);
--   cut  = real seconds after the shot's start when a touchdown ended the hold early (nil = not cut);
--   wrote = the contact pose has been written (the frames after it keep the joints: BodyAnimator's holdJoints);
--   ground = T-188 part C: the shot started on the floor (a receive, a standing set): no touchdown cuts its hold.
-- The shot's clock is warp(elapsed): it runs to `at`, stands there through the hold, then runs on from `at`, so the
-- follow-through starts exactly where the hold left it (no pop, no skipped keys) and finishes len s later.
--
--     local stop = HitStop.new(HitStop.contactAt(def, speeds), Tune.get("Anim.HitStopFrames"))
--     local action = HitStop.frame(stop, now - shot.start, k, airborne) -- "run" | "write" | "hold"
--     local t = HitStop.warp(now - shot.start, stop, k) * k            -- the shot's clock

local Config = require("./Config")
local PoseMath = require("./PoseMath")

local HitStop = {}

export type Stop = { at: number, len: number, cut: number?, wrote: boolean?, ground: boolean? }
export type Action = "run" | "write" | "hold"

-- Real seconds of a hold of `frames` frames at Anim.HitStop.FrameRate (0 or less = no hold).
function HitStop.length(frames: number): number
	return math.max(frames, 0) / (Config.Anim.HitStop.FrameRate :: number)
end

-- True when one-shot `name` holds on its contact (Anim.HitStop.Shots).
function HitStop.holdsOn(name: string): boolean
	return (Config.Anim.HitStop.Shots :: any)[name] == true
end

-- The shot's clock (def seconds) when its hitting hand reaches the contact key. A shot with FastJoints (the spike's
-- hitting arm) uses the latest of those joints' contact arrivals: PoseMath.fastFinishes when the delays scale (as
-- sampleKeys does), else the joint's own Ends window (speed 1 = jointTime). Any other shot: its contact key (keys[2]).
-- `speeds` = joint -> live speed (BodyAnimator's fastSpeeds), nil = every joint at speed 1.
-- T-186 part C slice 2: a def that names its contact (def.ContactAt, shot clock s: the dive, whose keys[2] is the
-- lunge) holds there.
function HitStop.contactAt(def: any, speeds: { [string]: number }?): number
	if type(def.ContactAt) == "number" then
		return def.ContactAt
	end
	local keys = def.Keys :: { { t: number } }
	local contact = if #keys >= 2 then keys[2].t else keys[1].t
	local fast = def.FastJoints :: { [string]: string }?
	if not fast then
		return contact
	end
	local finishes: { [string]: number } = if speeds and def.FastJointsScaleDelays
		then PoseMath.fastFinishes(def.Delays, def.Ends, speeds, PoseMath.FastTieFrame)
		else {}
	local ends = def.Ends :: { [string]: number }?
	local latest = -math.huge
	for name in fast do
		latest = math.max(latest, finishes[name] or (ends and ends[name]) or contact)
	end
	return latest
end

-- T-186 part C slice 2 (§3): the dive's contact on its shot clock (PoseMath.diveKeys' DiveContact key, the hit
-- window), the ContactAt a dive shot's def carries so its hit-stop holds the pancake, not the lunge.
function HitStop.diveContactAt(phases: PoseMath.DivePhases): number
	return phases.Contact
end

-- T-210 part A: the shot clock one-shot `name` holds at: 0 for an Anim.HitStop.AtTouch shot (the touch frame), else
-- contactAt(def, speeds).
function HitStop.stopAt(name: string, def: any, speeds: { [string]: number }?): number
	if (Config.Anim.HitStop.AtTouch :: any)[name] == true then
		return 0
	end
	return HitStop.contactAt(def, speeds)
end

-- R-227: true when one-shot `name` holds on the touch frame (Anim.HitStop.AtTouch): its release eases (limitJoint).
function HitStop.atTouch(name: string): boolean
	return (Config.Anim.HitStop.AtTouch :: any)[name] == true
end

-- R-227: the most a joint may turn this frame (radians) while the body catches up after an AtTouch hold
-- (Anim.HitStop.ReleaseRate deg/s x dt: the same rate at any frame rate).
function HitStop.releaseStep(dt: number): number
	return math.rad(Config.Anim.HitStop.ReleaseRate :: number) * math.max(dt, 0)
end

local instantRelease = false -- test-only mutation (_instantReleaseForTests): the catch-up in one frame (the old snap)

-- R-227: one joint's drawn transform on a catch-up frame: `live`'s rotation turned at most `maxRad` from `from` (last
-- frame's drawn transform: the held pose on the release frame), `live`'s position kept. Returns it and whether it was
-- capped (false = the joint has caught up).
function HitStop.limitJoint(from: CFrame, live: CFrame, maxRad: number): (CFrame, boolean)
	local _, angle = from:ToObjectSpace(live):ToAxisAngle()
	if instantRelease or angle <= maxRad then
		return live, false
	end
	return CFrame.new(live.Position) * from.Rotation:Lerp(live.Rotation, maxRad / angle), true
end

function HitStop._instantReleaseForTests(on: boolean): boolean
	local was = instantRelease
	instantRelease = on
	return was
end

-- A stop at shot clock `at` for `frames` frames; nil when frames <= 0 (hit-stop off). `ground` (T-188 part C): a shot
-- played from the floor, whose hold no touchdown cuts.
function HitStop.new(at: number, frames: number, ground: boolean?): Stop?
	if frames <= 0 then
		return nil
	end
	return { at = at, len = HitStop.length(frames), ground = if ground then true else nil }
end

-- T-188 part C: a stop's hold set to `frames` (the touch's power x grade, known a moment after the stop was armed). The
-- hold only shrinks or grows before it is written; one already written keeps its length. Returns the stop, or nil when
-- frames <= 0 and nothing was written yet (no hold).
function HitStop.resize(stop: Stop?, frames: number): Stop?
	if stop == nil or stop.wrote then
		return stop
	end
	if frames <= 0 then
		return nil
	end
	stop.len = HitStop.length(frames)
	return stop
end

-- Real elapsed seconds since the shot started -> real seconds of the shot's clock with the hold taken out. `k` = the
-- shot's clock rate (def seconds per real second: speed x def.Duration / tuned Duration), so the hold starts at real
-- at / k. Before the hold: e. During it: at / k. After it: e - the hold (len, or up to the cut).
function HitStop.warp(e: number, stop: Stop?, k: number): number
	if stop == nil then
		return e
	end
	local a = stop.at / math.max(k, 1e-6)
	if e <= a then
		return e
	end
	local stopEnd = a + stop.len
	local cut = stop.cut
	if cut ~= nil then
		stopEnd = math.min(stopEnd, math.max(cut, a))
	end
	if e < stopEnd then
		return a
	end
	return e - (stopEnd - a)
end

-- True while real elapsed `e` is inside the (uncut) hold.
function HitStop.holding(e: number, stop: Stop?, k: number): boolean
	if stop == nil then
		return false
	end
	local a = stop.at / math.max(k, 1e-6)
	return e >= a and e < a + stop.len and (stop.cut == nil or e < (stop.cut :: number))
end

-- This frame's decision for the body: "run" = pose as usual; "write" = the first frame of the hold, pose as usual (the
-- shot samples its contact key) and that pose is the one held; "hold" = keep the joints written then. A touchdown
-- (`airborne` false) inside the hold cuts it here: "run", and the shot runs on from its contact key.
function HitStop.frame(stop: Stop?, e: number, k: number, airborne: boolean): Action
	if stop == nil or not HitStop.holding(e, stop, k) then
		return "run"
	end
	if not airborne and not stop.ground then
		stop.cut = e
		return "run"
	end
	if stop.wrote then
		return "hold"
	end
	stop.wrote = true
	return "write"
end

-- T-187 item 5 (GAMEFEEL_RESPONSIVENESS §3.2): our spike's touch was sent `elapsed` shot-clock seconds into the swing
-- (k = the shot's clock rate, def seconds per live second). The swing jumps ahead so the hitting hand meets the ball
-- `lead` live seconds from now (one frame: the thump, the camera kick and the hit-stop line up with the hand); it never
-- runs backwards, so a swing already at or past the hand's contact keeps its clock. Returns the shot clock to show now
-- and the hit-stop's `at` (the contact, or now when the swing is already past it, as T-162).
function HitStop.contactShift(elapsed: number, contactAt: number, k: number, lead: number): (number, number)
	local shown = math.max(elapsed, contactAt - math.max(lead, 0) * k)
	return shown, math.max(contactAt, elapsed)
end

return HitStop
