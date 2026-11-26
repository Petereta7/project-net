--!strict
-- TechniqueMath (T-067, GDD 3.12b): pure rules for technique activation. No Instance / `game` access (loads in Lune).
-- TechniqueService gathers the facts (cooldown, freeze state, TouchService's spike checks) and asks here for the verdict,
-- so the order of the checks and the readout text are testable offline.

local TechniqueMath = {}

export type StillpointFacts = {
	enabled: boolean, -- Config.Techniques.StillpointEnabled
	slot: number, -- requested slot (Stillpoint is slot 1)
	cooldownLeft: number, -- game seconds until ready (<= 0 = ready)
	frozen: boolean, -- a freeze is running
	contactReason: string?, -- TouchService:CheckSpikeContact's rejection (nil = a legal spike contact now)
}

-- First failing check, nil = accept. Order: disabled, wrong_slot, frozen, cooldown, then the spike contact
-- (not_airborne / out_of_range / no_ball / own_touch / ...), so a spam of presses during a freeze reads "frozen".
function TechniqueMath.stillpointReason(f: StillpointFacts): string?
	if not f.enabled then
		return "disabled"
	end
	if f.slot ~= 1 then
		return "wrong_slot"
	end
	if f.frozen then
		return "frozen"
	end
	if f.cooldownLeft > 0 then
		return "cooldown"
	end
	return f.contactReason
end

-- Cooldown to apply after an activation: the practice cooldown while any practice mode is on.
function TechniqueMath.cooldownFor(practiceOn: boolean, cooldown: number, practiceCooldown: number): number
	return if practiceOn then practiceCooldown else cooldown
end

-- Game seconds left until readyAt (0 when ready; nil readyAt = never used).
function TechniqueMath.cooldownLeft(readyAt: number?, now: number): number
	if not readyAt then
		return 0
	end
	return math.max(0, readyAt - now)
end

-- `[NET] Stillpoint <accepted|rejected reason> (cooldown left x.x s)`
function TechniqueMath.readout(result: string, cooldownLeft: number): string
	local verdict = if result == "accepted" then "accepted" else `rejected {result}`
	return string.format("[NET] Stillpoint %s (cooldown left %.1f s)", verdict, cooldownLeft)
end

-- Is a remote request too soon after the previous one (rate limit)? `last` nil = first request.
function TechniqueMath.rateLimited(last: number?, now: number, interval: number): boolean
	return last ~= nil and now - last < interval
end

return TechniqueMath
