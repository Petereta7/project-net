--!strict
-- TouchReadout (T-029): pure string formatting for the practice/debug touch readout (TouchReadoutController).
-- No Instance / `game` access, so it loads in Lune.

local TouchReadout = {}

export type Accepted = {
	kind: string,
	charge: number,
	power: number,
	timing: number?, -- s the ball entered the hitbox after the release (buffered); nil = it was inside at the release
	speed: number, -- |v0| of the server's answer
	distance: number, -- horizontal distance p0 -> predicted landing
}

-- nil -> "in box"; t >= 0 -> "early <ms> ms" (ball entered after the release, inside the buffer).
function TouchReadout.timingText(timing: number?): string
	if timing == nil then
		return "in box"
	end
	return string.format("early %d ms", math.round(timing * 1000))
end

function TouchReadout.formatAccepted(r: Accepted): string
	return string.format(
		"%s  c%.2f  p%.2f  %s  v%.1f  d%.1f",
		r.kind,
		r.charge,
		r.power,
		TouchReadout.timingText(r.timing),
		r.speed,
		r.distance
	)
end

-- `late`: s since the ball last left the hitbox before the release (within Debug.ReadoutLateWindow), nil = no ball.
function TouchReadout.formatWhiff(kind: string, late: number?): string
	if late == nil then
		return string.format("%s  WHIFF  no ball", kind)
	end
	return string.format("%s  WHIFF  late %d ms", kind, math.round(late * 1000))
end

function TouchReadout.formatRejected(kind: string, reason: string): string
	return string.format("%s  REJECTED  %s", kind, reason)
end

function TouchReadout.formatNoAnswer(kind: string): string
	return string.format("%s  (no server answer)", kind)
end

-- Seconds between the ball last being inside the hitbox (`lastInside`, same clock as `releasedAt`) and the release,
-- if that is within `window`; else nil (counts as "no ball").
function TouchReadout.lateBy(lastInside: number?, releasedAt: number, window: number): number?
	if lastInside == nil or lastInside > releasedAt then
		return nil
	end
	local late = releasedAt - lastInside
	return if late <= window then late else nil
end

return TouchReadout
