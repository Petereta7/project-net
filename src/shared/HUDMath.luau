--!strict
-- HUDMath (T-025): pure helpers behind HUDController's stamina / charge / Zone bars.

local Config = require("./Config")

local HUDMath = {}

-- A stamina drop seen by the HUD: os.clock time and the stamina fraction just before it.
export type Drop = { at: number, from: number }

-- value / max clamped to 0..1; max <= 0 -> 0.
function HUDMath.fill(value: number, max: number): number
	if max <= 0 then
		return 0
	end
	return math.clamp(value / max, 0, 1)
end

-- Exponential ease of `shown` toward `target` over `dt` seconds at `rate` (1/s): frame-rate independent.
function HUDMath.ease(shown: number, target: number, dt: number, rate: number): number
	return shown + (target - shown) * (1 - math.exp(-rate * dt))
end

-- Which charge the charge bar shows. `jump` is the jump charge while the jump key is held (nil otherwise);
-- `actionKind` / `actionCharge` come from ActionController:GetCharge ("Receive" | "Spike" | "Feint" | nil).
-- Priority: Spike/Feint > Receive > Jump.
function HUDMath.pickCharge(jump: number?, actionKind: string?, actionCharge: number): (string?, number)
	if actionKind == "Spike" or actionKind == "Feint" then
		return actionKind, actionCharge
	end
	if actionKind == "Receive" then
		return "Receive", actionCharge
	end
	if jump ~= nil then
		return "Jump", jump
	end
	return nil, 0
end

-- "low" when a full-power spike is no longer affordable (power drops to ExhaustedPowerMultiplier).
function HUDMath.staminaColourState(stamina: number): "normal" | "low"
	if stamina < Config.Stamina.SpikeCost then
		return "low"
	end
	return "normal"
end

-- Zone bar fill: points / MaxPoints, or while the Zone runs the time left (`activeElapsed` s since it started).
function HUDMath.zoneFill(points: number, active: boolean, activeElapsed: number): number
	if active then
		return math.clamp(1 - activeElapsed / Config.Zone.Duration, 0, 1)
	end
	return HUDMath.fill(points, Config.Zone.MaxPoints)
end

-- Top of the stamina "ghost" segment: the highest pre-drop fraction among drops in the last `ghostTime` seconds,
-- or nil when there is none. Drops older than that are removed from `drops` (in place, oldest first).
function HUDMath.ghostTop(drops: { Drop }, now: number, ghostTime: number): number?
	while drops[1] and now - drops[1].at > ghostTime do
		table.remove(drops, 1)
	end
	local top: number? = nil
	for _, d in drops do
		if top == nil or d.from > top then
			top = d.from
		end
	end
	return top
end

return HUDMath
