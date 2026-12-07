--!strict
-- T-185 part C (GAMEFEEL_CASE_STUDIES §3.4, Hi-Fi Rush beat interpolation; ANIM_BALL_CONTROL §4 follow-up 1, FIFA's warp
-- to contact): snap a one-shot's contact pose onto the touch. A shot that starts `untilTouch` seconds before the touch
-- (> 0: early, a pre-started drive; <= 0: on or after the touch, e.g. a late press or a remote broadcast) plays its
-- approach, from 0 to its contact key `keyT`, at `rate(...)`: keyT / untilTouch clamped to Anim.ContactSnap
-- MinRate..MaxRate (0.75x..1.33x). After the key the shot runs at 1x, so the follow-through keeps its authored length.
-- Inside the band the contact key is drawn exactly on the touch; outside it the error is `miss(...)` (the grade, not the
-- pose, says the press was off). Pure and client-only: no hitbox, ball, contact time or sim input. BodyAnimator wiring is
-- T-210 part A's (lane A).

local ContactSnap = {}

local function finite(x: number?): boolean
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

-- The approach's playback rate. Bad input (nil / NaN / inf / keyT <= 0 / an inverted band) -> 1 (today's timing).
function ContactSnap.rate(keyT: number, untilTouch: number?, minRate: number, maxRate: number): number
	if not (finite(keyT) and keyT > 0 and finite(minRate) and finite(maxRate)) then
		return 1
	end
	if minRate <= 0 or maxRate < minRate then
		return 1
	end
	if not finite(untilTouch) then
		return 1
	end
	local u = untilTouch :: number
	if u <= 0 then
		return maxRate -- the touch has come (or is now): reach the contact pose as fast as the band allows
	end
	return math.clamp(keyT / u, minRate, maxRate)
end

-- The shot's own clock `elapsed` seconds after it started: `elapsed * rate` up to the contact key (reached at
-- keyT / rate), then 1x from the key on. Continuous at the key; rate 1 is the identity; elapsed < 0 -> 0.
function ContactSnap.shotTime(elapsed: number, keyT: number, rate: number): number
	if elapsed <= 0 then
		return 0
	end
	if not (finite(rate) and rate > 0 and finite(keyT) and keyT > 0) then
		return elapsed
	end
	local reach = keyT / rate
	if elapsed <= reach then
		return elapsed * rate
	end
	return keyT + (elapsed - reach)
end

-- Seconds after the shot's start at which the contact key is drawn.
function ContactSnap.landsAt(keyT: number, rate: number): number
	return keyT / rate
end

-- How far the drawn contact key lands from the touch (s; + = after the touch, - = before, 0 inside the band). A shot
-- that started after its touch (untilTouch < 0) counts the time it was already late.
function ContactSnap.miss(keyT: number, untilTouch: number, rate: number): number
	return keyT / rate - untilTouch
end

-- The first key of a one-shot definition whose pose is `contactPose` (nil if none): its `t` is the shot's keyT.
function ContactSnap.contactKey(def: { Keys: { { t: number, pose: string } } }, contactPose: string): number?
	for _, k in def.Keys do
		if k.pose == contactPose then
			return k.t
		end
	end
	return nil
end

-- Config.Anim.ContactSnap's band for `rate` (MinRate / MaxRate; a missing table is 1..1, off).
function ContactSnap.band(cfg: { MinRate: number?, MaxRate: number? }?): (number, number)
	if cfg == nil then
		return 1, 1
	end
	return cfg.MinRate or 1, cfg.MaxRate or 1
end

return ContactSnap
