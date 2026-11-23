--!strict
-- Stamina (T-008, GDD 3.2). Pure: no Instance / `game` access. All times are absolute seconds (server clock).
--
-- Costs are spent instantly (`spend`) or continuously (`drain`, e.g. sprint). Passive regen starts
-- `RegenDelay` seconds after the last spend; holding Recharge regenerates faster and ignores the delay.
-- Zone stamina-cost reduction is applied by the caller (PlayerStateService), not here.
--
-- Config is injectable for tests: `Stamina.new(now, cfg?)` stores the table on the state, so every
-- later call on that state uses the same values. `jumpCost(charge, cfg?)` takes it directly.

local Config = require("./Config")

export type StaminaConfig = {
	Max: number,
	JumpCost: number,
	JumpChargeCost: number,
	RegenPerSecond: number,
	RegenDelay: number,
	RechargePerSecond: number,
	ExhaustedPowerMultiplier: number,
}

export type State = {
	value: number,
	lastSpendTime: number,
	config: StaminaConfig,
}

local Stamina = {}

local function default(): StaminaConfig
	return Config.Stamina :: any
end

function Stamina.new(now: number, cfg: StaminaConfig?): State
	local c = cfg or default()
	return { value = c.Max, lastSpendTime = now, config = c }
end

-- Instant cost. Returns false (and changes nothing) if there isn't enough stamina.
function Stamina.spend(s: State, amount: number, now: number): boolean
	if s.value < amount then
		return false
	end
	s.value -= amount
	s.lastSpendTime = now
	return true
end

-- Continuous cost (perSecond * dt). Clamps at 0 and counts as spending (resets the regen delay).
function Stamina.drain(s: State, perSecond: number, dt: number, now: number)
	s.value = math.max(0, s.value - perSecond * dt)
	s.lastSpendTime = now
end

-- Advance regen over the interval (now - dt, now].
function Stamina.tick(s: State, dt: number, now: number, recharging: boolean)
	local c = s.config
	local gain: number
	if recharging then
		gain = c.RechargePerSecond * dt
	else
		local regenStart = s.lastSpendTime + c.RegenDelay
		local effective = math.clamp(now - math.max(now - dt, regenStart), 0, dt)
		gain = c.RegenPerSecond * effective
	end
	s.value = math.min(c.Max, s.value + gain)
end

-- Power multiplier for actions: reduced when exhausted (value exactly 0).
function Stamina.powerMultiplier(s: State): number
	return if s.value <= 0 then s.config.ExhaustedPowerMultiplier else 1
end

-- Jump stamina for a charge in 0..1 (clamped): base + surcharge * charge (GDD 3.3).
function Stamina.jumpCost(charge: number, cfg: StaminaConfig?): number
	local c = cfg or default()
	return c.JumpCost + c.JumpChargeCost * math.clamp(charge, 0, 1)
end

return Stamina
