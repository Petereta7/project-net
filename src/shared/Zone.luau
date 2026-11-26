--!strict
-- The Zone (T-008, GDD 3.11). Pure: no Instance / `game` access. Times are absolute seconds (server clock).
--
-- +PointsPerTouch per ball touch (capped at MaxPoints). When full and not already active, `activate` drains
-- the meter to 0 and makes the Zone active for `Duration` seconds (active while now < activeUntil).
-- Touches during an active Zone earn nothing (GDD 3.11, A-006 / R-002).
--
-- Config is injectable for tests: `Zone.new(cfg?)` stores the table on the state. T-038: without one, the Duration
-- comes from Tune.get("Zone.Duration") at activation (live tuning menu).

local Config = require("./Config")
local Tune = require("./Tune")

export type ZoneConfig = {
	PointsPerTouch: number,
	MaxPoints: number,
	Duration: number,
	PowerMultiplier: number,
	HitboxMultiplier: number,
	StaminaCostMultiplier: number,
}

export type State = {
	points: number,
	activeUntil: number?,
	config: ZoneConfig,
	tuned: boolean, -- T-038: config is the Config default -> Duration read through Tune.get
}

export type Multipliers = {
	power: number,
	hitbox: number,
	staminaCost: number,
}

local INACTIVE: Multipliers = table.freeze({ power = 1, hitbox = 1, staminaCost = 1 })

local Zone = {}

function Zone.new(cfg: ZoneConfig?): State
	return { points = 0, activeUntil = nil, config = cfg or (Config.Zone :: any), tuned = cfg == nil }
end

function Zone.isActive(z: State, now: number): boolean
	local untilTime = z.activeUntil
	return untilTime ~= nil and now < untilTime
end

-- R-041 / R-037: is a Zone that ends at `untilTime` (0 = inactive) active at time `t`? For a replicated end time (the
-- NetZoneUntil character attribute) where the full State isn't available.
function Zone.activeAt(untilTime: number, t: number): boolean
	return untilTime > 0 and t < untilTime
end

function Zone.addTouch(z: State, now: number)
	if Zone.isActive(z, now) then
		return
	end
	z.points = math.min(z.config.MaxPoints, z.points + z.config.PointsPerTouch)
end

function Zone.canActivate(z: State, now: number): boolean
	return z.points >= z.config.MaxPoints and not Zone.isActive(z, now)
end

-- Returns false (no change) if the Zone can't be activated.
function Zone.activate(z: State, now: number): boolean
	if not Zone.canActivate(z, now) then
		return false
	end
	z.points = 0
	z.activeUntil = now + (if z.tuned then Tune.get("Zone.Duration") else z.config.Duration)
	return true
end

function Zone.multipliers(z: State, now: number): Multipliers
	if not Zone.isActive(z, now) then
		return INACTIVE
	end
	local c = z.config
	return { power = c.PowerMultiplier, hitbox = c.HitboxMultiplier, staminaCost = c.StaminaCostMultiplier }
end

return Zone
