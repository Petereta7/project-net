--!strict
-- Stamina (T-008, GDD 3.2). Pure: no Instance / `game` access. All times are absolute seconds (server clock).
--
-- Costs are spent instantly (`spend`) or continuously (`drain`, e.g. sprint). Passive regen starts
-- `RegenDelay` seconds after the last spend; holding Recharge regenerates faster and ignores the delay.
-- Zone stamina-cost reduction is applied by the caller (PlayerStateService), not here.
--
-- Config is injectable for tests: `Stamina.new(now, cfg?)` stores the table on the state, so every
-- later call on that state uses the same values. `jumpCost(charge, cfg?)` takes it directly.
-- T-038: `Stamina.tunedConfig()` is Config.Stamina with the live-tuned timings (RegenDelay, RegenPerSecond,
-- RechargePerSecond) from Tune.get; PlayerStateService builds it every tick and puts it on each state.

local Config = require("./Config")
local Tune = require("./Tune")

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

-- T-038: Config.Stamina with the TuneList timings read through Tune.get (a new table each call).
function Stamina.tunedConfig(): StaminaConfig
	local c: StaminaConfig = table.clone(default())
	c.RegenDelay = Tune.get("Stamina.RegenDelay")
	c.RegenPerSecond = Tune.get("Stamina.RegenPerSecond")
	c.RechargePerSecond = Tune.get("Stamina.RechargePerSecond")
	return c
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

-- R-217: one server tick of a player's stamina (PlayerStateService.step): a sprint and the service drain spend per
-- second x `mult` (the Zone cost) unless Recharge is on; otherwise regen / Recharge. Returns the sprint flag after the
-- tick: forced off at 0 stamina (the client re-presses Sprint to resume).
function Stamina.stepServer(
	s: State,
	sprinting: boolean,
	recharging: boolean,
	drainPerSecond: number,
	sprintCost: number,
	mult: number,
	dt: number,
	now: number
): boolean
	local perSecond = drainPerSecond + (if sprinting then sprintCost else 0)
	if perSecond > 0 and not recharging then
		Stamina.drain(s, perSecond * mult, dt, now)
		return sprinting and s.value > 0
	end
	Stamina.tick(s, dt, now, recharging)
	return sprinting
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

-- Ball-touch cost (T-012, GDD 3.2): touches are never refused for lack of stamina. Spends min(value, amount) and
-- returns the power multiplier for the touch: 1 if it was paid in full, else ExhaustedPowerMultiplier.
-- Counts as spending (resets the regen delay) even when nothing was left to pay.
function Stamina.spendForTouch(s: State, amount: number, now: number): number
	local paidInFull = s.value >= amount
	s.value = math.max(0, s.value - amount)
	s.lastSpendTime = now
	return if paidInFull then 1 else s.config.ExhaustedPowerMultiplier
end

-- Largest charge in 0..1 whose jumpCost fits in `budget` stamina (T-012); 0 when even the base cost doesn't fit.
-- Callers with a cost multiplier (Zone) pass value / multiplier as the budget.
function Stamina.affordableJumpCharge(budget: number, cfg: StaminaConfig?): number
	local c = cfg or default()
	if c.JumpChargeCost <= 0 then
		return if budget >= c.JumpCost then 1 else 0
	end
	return math.clamp((budget - c.JumpCost) / c.JumpChargeCost, 0, 1)
end

-- Jump cost (T-012, GDD 3.2): the jump always happens. The requested charge is reduced to the largest affordable
-- one; if even the base cost isn't affordable the jump is charge 0 and stamina goes to 0. `costMultiplier`
-- (default 1) scales the cost (Zone). Returns the charge actually used.
function Stamina.spendForJump(s: State, charge: number, now: number, costMultiplier: number?): number
	local mult = costMultiplier or 1
	local used = math.min(math.clamp(charge, 0, 1), Stamina.affordableJumpCharge(s.value / mult, s.config))
	Stamina.spendForTouch(s, Stamina.jumpCost(used, s.config) * mult, now)
	return used
end

-- T-253 part B (+ the 12:2x AM amendment, SPIKED client dump): a jump costs `base` + its charge bonus `bonus` (studs,
-- 0..6 from JumpMath.chargeBonus), times `costMultiplier` (default 1, Zone). Short of it, the jump still happens: the
-- whole `value` is spent (stamina -> 0) and the bonus is capped at `cap`. Returns (stamina spent, bonus used). Pure:
-- a cancelled hold (no take-off) never calls it. Wired in place of spendForJump in the next slice.
function Stamina.jumpSpend(
	value: number,
	bonus: number,
	base: number,
	cap: number,
	costMultiplier: number?
): (number, number)
	local mult = costMultiplier or 1
	local b = math.max(bonus, 0)
	local cost = (base + b) * mult
	if value >= cost - 1e-9 then -- MaxHeight's 13.000000000000039 literal: 15 stamina pays a full jump
		return math.min(cost, math.max(value, 0)), b
	end
	return math.max(value, 0), math.min(b, math.max(cap, 0))
end

-- T-253 part B (server, players and live bots): pay a jump whose charge bonus is `bonus` (JumpMath.chargeBonus) by
-- Stamina.jumpSpend with the state's JumpBaseCost / JumpShortBonusCap (Config.Stamina when the state's config has
-- none). Counts as spending. Returns (stamina spent, bonus used). The offline sim keeps spendForJump until its bots move
-- to the T-253 rules (slice 3, the hash move).
function Stamina.spendForJumpBonus(
	s: State,
	bonus: number,
	now: number,
	costMultiplier: number?
): (number, number)
	local c = s.config :: any
	local d = default() :: any
	local base = c.JumpBaseCost or d.JumpBaseCost
	local cap = c.JumpShortBonusCap or d.JumpShortBonusCap
	local spent, used = Stamina.jumpSpend(s.value, bonus, base, cap, costMultiplier)
	s.value = math.max(0, s.value - spent)
	s.lastSpendTime = now
	return spent, used
end

-- T-253 part B (server): the rest of a jump paid at charge 0 before its jumpCharge arrived (`paid` spent then): the jump
-- re-priced by spendForJumpBonus's rule on the stamina it had (s.value + paid), minus `paid`. Pure (never negative).
function Stamina.jumpTopUp(s: State, paid: number, bonus: number, costMultiplier: number?): number
	local c = s.config :: any
	local d = default() :: any
	local base = c.JumpBaseCost or d.JumpBaseCost
	local cap = c.JumpShortBonusCap or d.JumpShortBonusCap
	local total = Stamina.jumpSpend(s.value + math.max(paid, 0), bonus, base, cap, costMultiplier)
	return math.max(total - math.max(paid, 0), 0)
end

-- R-040 (server): stamina the sprint drained during the dive message's trip, which the dive may still use. The server
-- drains sprint at receipt time, so a dive pressed at `at` (clamped server time) while sprinting was charged
-- sprintPerSecond x (now - at) more than it had at the press. Capped at maxRewind; 0 when not sprinting.
function Stamina.tripAllowance(
	sprinting: boolean,
	at: number,
	now: number,
	sprintPerSecond: number,
	maxRewind: number
): number
	if not sprinting then
		return 0
	end
	return sprintPerSecond * math.clamp(now - at, 0, maxRewind)
end

-- R-040 (server): instant cost judged at the press. Refused (nothing changes) when value + allowance < amount; else
-- the full amount is spent, down to 0 (never below), and it counts as spending.
function Stamina.spendWithAllowance(s: State, amount: number, allowance: number, now: number): boolean
	if s.value + math.max(0, allowance) < amount then
		return false
	end
	s.value = math.max(0, s.value - amount)
	s.lastSpendTime = now
	return true
end

-- R-040 (client): the stamina now, predicted from `value` known at `since` (same clock as `now`).
--   "sprint"   -> value - sprintPerSecond x (now - since)
--   "recharge" -> value + RechargePerSecond x (now - since)
--   "idle"     -> value + RegenPerSecond x the part of (since, now] after `regenFrom` (last spend + RegenDelay)
-- Clamped to 0 .. Max. now <= since -> value (clamped).
export type PredictMode = "sprint" | "recharge" | "idle"
function Stamina.predict(
	value: number,
	mode: PredictMode,
	since: number,
	now: number,
	regenFrom: number,
	sprintPerSecond: number,
	cfg: StaminaConfig?
): number
	local c = cfg or default()
	local dt = math.max(0, now - since)
	local v = value
	if mode == "sprint" then
		v -= sprintPerSecond * dt
	elseif mode == "recharge" then
		v += c.RechargePerSecond * dt
	else
		v += c.RegenPerSecond * math.max(0, now - math.max(since, regenFrom))
	end
	return math.clamp(v, 0, c.Max)
end

-- R-060 (client): our last known spend after a PlayerState payload. Touch spends (and the jump's take-off spend) happen
-- only on the server, so the payload's `lastSpendAt` (game time) moves the regen start; max() keeps a local dive / jump
-- spend the server hasn't seen yet. A missing / non-finite field changes nothing.
function Stamina.rebaseLastSpend(localAt: number, payloadAt: any): number
	if type(payloadAt) == "number" and payloadAt == payloadAt and math.abs(payloadAt) < math.huge then
		return math.max(localAt, payloadAt)
	end
	return localAt
end

-- R-060 (server): does `lastSpendAt` alone make a payload worth sending? While stamina drains continuously (sprint,
-- SetDraining) lastSpendTime moves every tick and the stamina change already sends, so it is ignored then; otherwise
-- every discrete spend (a touch, even one at 0 stamina that leaves the value unchanged) sends one payload.
function Stamina.lastSpendSends(prevAt: number?, nextAt: number?, continuous: boolean): boolean
	return not continuous and prevAt ~= nextAt
end

-- R-134 (client): the sprint lock after a stamina reading (a PlayerState payload, or the predicted value each frame).
-- It is set only while Shift (Sprint) is held at that reading: a 0 reached by a dive or a jump with Shift up must not
-- block the next Shift press. `sprintingThere` = the reading says we were still sprinting (a payload's `sprinting`)
-- -> no new lock. The lock is sticky: only a Sprint release clears it (CharacterController).
function Stamina.sprintLocks(
	locked: boolean,
	stamina: number,
	sprintingThere: boolean,
	sprintHeld: boolean
): boolean
	return locked or (stamina <= 0 and sprintHeld and not sprintingThere)
end

return Stamina
