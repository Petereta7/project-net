--!strict
-- HUDMath (T-025): pure helpers behind HUDController's stamina / charge / Zone bars.

local Config = require("./Config")
local Tune = require("./Tune")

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

-- T-187 item 9: the stamina bar's shown fraction. A spend (target below what is shown) drops at once, on the frame the
-- predicted stamina falls (the ghost segment marks what was lost); only regen (target above) eases, like ease().
function HUDMath.staminaShown(shown: number, target: number, dt: number, rate: number): number
	if target <= shown then
		return target
	end
	return HUDMath.ease(shown, target, dt, rate)
end

-- Which charge the charge bar shows. `jump` is the jump charge while the jump key is held (nil otherwise);
-- `actionKind` / `actionCharge` come from ActionController:GetCharge ("Receive" | "Spike" | "Feint" | "Set" | nil).
-- Priority: Spike/Feint > Receive > Set > Jump.
function HUDMath.pickCharge(jump: number?, actionKind: string?, actionCharge: number): (string?, number)
	if actionKind == "Spike" or actionKind == "Feint" then
		return actionKind, actionCharge
	end
	if actionKind == "Receive" then
		return "Receive", actionCharge
	end
	if actionKind == "Set" then -- T-096 part 2: F / R held
		return "Set", actionCharge
	end
	if actionKind == "Toss" then -- T-134: LMB held with the practice ball
		return "Toss", actionCharge
	end
	if jump ~= nil then
		return "Jump", jump
	end
	return nil, 0
end

-- T-187 item 4: the charge to show: the running one (pickCharge), else an armed release's (the bar stays up at the
-- released charge until the touch fires or whiffs).
function HUDMath.pickChargeOrArmed(
	jump: number?,
	actionKind: string?,
	actionCharge: number,
	armedKind: string?,
	armedCharge: number
): (string?, number)
	local label, fraction = HUDMath.pickCharge(jump, actionKind, actionCharge)
	if label == nil and armedKind ~= nil then
		return armedKind, armedCharge
	end
	return label, fraction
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
		return math.clamp(1 - activeElapsed / Tune.get("Zone.Duration"), 0, 1)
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

-- T-027: the Zone can be activated (meter full, not already running) — same rule as Zone.canActivate.
function HUDMath.zoneReady(points: number, active: boolean): boolean
	return not active and points >= Config.Zone.MaxPoints
end

-- T-027: whole seconds left on a running Zone (`activeElapsed` s since it started), rounded up, never below 0.
function HUDMath.zoneSecondsLeft(activeElapsed: number): number
	return math.max(0, math.ceil(Tune.get("Zone.Duration") - activeElapsed))
end

-- T-027: text next to the Zone bar: seconds left while active ("12s"), else the rounded points.
function HUDMath.zoneLabel(points: number, active: boolean, activeElapsed: number): string
	if active then
		return `{HUDMath.zoneSecondsLeft(activeElapsed)}s`
	end
	return tostring(math.floor(points + 0.5))
end

-- T-027: is the "weak touch" flash on? `lastWeakAt` = os.clock of the last touch weakened by exhaustion (nil = never).
function HUDMath.flashOn(lastWeakAt: number?, now: number, flashTime: number): boolean
	return lastWeakAt ~= nil and now >= lastWeakAt and now - lastWeakAt < flashTime
end

-- T-027: a charge at (or within float noise of) 1 counts as full.
function HUDMath.chargeFull(fraction: number): boolean
	return fraction >= 1 - 1e-6
end

-- R-174: the top-centre lines (score, set banner, practice, spectator hint) in screen pixels (top-left x, y, width, height) for a viewport of viewW px wide. The
-- HUD and practice ScreenGuis carry no UIScale, so `scale` is 1 there; it is a parameter so a row can check a scaled screen.
export type Rect = { x: number, y: number, w: number, h: number }
export type TopRects = { Score: Rect, Banner: Rect, Practice: Rect, Spectator: Rect }

local function centred(viewW: number, scale: number, y: number, w: number, h: number): Rect
	return { x = viewW / 2 - w * scale / 2, y = y * scale, w = w * scale, h = h * scale }
end

function HUDMath.bannerTop(): number
	local hud = Config.HUD
	return hud.ScoreTop + hud.ScoreHeight + hud.BannerGap
end

function HUDMath.topRects(viewW: number, scale: number): TopRects
	local hud = Config.HUD
	return {
		Score = centred(viewW, scale, hud.ScoreTop, hud.ScoreWidth, hud.ScoreHeight),
		Banner = centred(viewW, scale, HUDMath.bannerTop(), hud.ScoreWidth, hud.BannerHeight),
		Practice = centred(viewW, scale, hud.PracticeTop, hud.PracticeWidth, hud.PracticeHeight),
		Spectator = centred(viewW, scale, hud.SpectatorTop, hud.SpectatorWidth, hud.SpectatorHeight),
	}
end

-- True when the two rects share any area (touching edges is not an overlap).
function HUDMath.overlaps(a: Rect, b: Rect): boolean
	return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

return HUDMath
