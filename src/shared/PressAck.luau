--!strict
-- PressAck (T-187 item 4, GAMEFEEL_RESPONSIVENESS §3.1): every touch press gets a visible and audible "heard you" on
-- its own frame, even when the outcome comes later (an early release armed for <Kind>.BufferTime, T-179's 0.5 s window).
-- Pure decisions; ActionController fires `PressAck(kind, fired)` on the release frame, BodyAnimator adds the micro-pose,
-- HUDController flashes the charge bar, ContactFeedback plays the tick. Client-only presentation: no sim input, the
-- hash doesn't move.
--
--   * kindOf: which InputLogic effects are a committed touch press (the release that fires or arms the touch).
--   * cues: what plays on the press frame. A press whose touch fires on that frame already has its thump, so the tick
--     plays only for an armed press; the micro-pose and the charge-bar flash play for both.
--   * Spike: a release that fires at once swings at once (as before). A release outside the sphere holds the cocked pose
--     (CharacterController reports "SpikeCharge" while the spike is armed) and swings when the ball enters (the
--     T-187 item 5 contact jump then puts the hand on the ball the next frame), or swings into a whiff when the window
--     expires. A landing whiff drops the hold without a swing (the landing owns the body).
--   * weight: the 2-3 frame "commit" micro-pose envelope, full on the press frame and eased out over Anim.PressAck.Time.
--   * flash: the charge bar's flash, 1 on the press frame, linear to 0 over HUD.PressFlashTime.

local PressAck = {}

export type Kind = "Receive" | "Set" | "Spike" | "Feint" | "Serve"
export type Cues = { tick: boolean, pose: boolean, flash: boolean }

-- The InputLogic / ActionController effect that commits a touch press, and the ack kind; nil = not a touch press
-- (charge starts, tosses, cancels, the feint conversion).
function PressAck.kindOf(effect: string, feint: boolean): Kind?
	if effect == "ReceiveRelease" then
		return "Receive"
	elseif effect == "SetRelease" then
		return "Set"
	elseif effect == "SpikeRelease" then
		return if feint then "Feint" else "Spike"
	elseif effect == "TryServe" then
		return "Serve"
	end
	return nil
end

-- What plays on the press frame. `fired` = the touch was sent on this frame (its thump plays now).
function PressAck.cues(fired: boolean): Cues
	return { tick = not fired, pose = true, flash = true }
end

-- A spike / feint release: swing now when its touch fires on this frame, else hold cocked while it is armed.
function PressAck.spikeOnRelease(fires: boolean): "swing" | "hold"
	return if fires then "swing" else "hold"
end

-- An armed spike's frame outcome -> the pose: the ball entered ("fire") or the window ran out ("expired") swings; a
-- landing ("landed") drops the cocked hold with no swing; otherwise keep holding.
function PressAck.armedSpikePose(outcome: "fire" | "expired" | "landed" | "wait"): "swing" | "drop" | "hold"
	if outcome == "fire" or outcome == "expired" then
		return "swing"
	elseif outcome == "landed" then
		return "drop"
	end
	return "hold"
end

-- The micro-pose weight `elapsed` s after the press: 1 on the press frame, (1 - t / time)^2 down to 0 at `time`.
-- Negative elapsed (a stale clock) counts as the press frame; time <= 0 turns it off.
function PressAck.weight(elapsed: number, time: number): number
	if time <= 0 or elapsed >= time then
		return 0
	end
	local r = 1 - math.max(elapsed, 0) / time
	return r * r
end

-- The charge bar's flash alpha `elapsed` s after the press (1 -> 0, linear); 0 when off or over.
function PressAck.flash(elapsed: number, time: number): number
	if time <= 0 or elapsed >= time then
		return 0
	end
	return 1 - math.max(elapsed, 0) / time
end

return PressAck
