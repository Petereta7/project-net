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

-- A-264 item 2: the jump bar's full state. A release now gives the full jump from `fullZone` (Config.Jump.FullZone) up,
-- on the rise and through the start of the drain: the same `>=` boundary as JumpMath.chargeBonus. Jump bar only (the
-- cursor bars hold at 1 and use chargeFull).
function HUDMath.jumpFull(fraction: number, fullZone: number): boolean
	return fraction >= fullZone
end

-- T-254: a charge bar is up only while its charge is above 0 (shown on the first charging frame, hidden the frame the
-- charge ends: nil = no charge running). No linger.
function HUDMath.chargeBarVisible(charge: number?): boolean
	return charge ~= nil and charge > 0
end

-- T-254: the cursor bar's fill colour, 0..255 RGB: lerp(HUD.ChargeEmptyColour (green), HUD.ChargeFilledColour (red),
-- fill), fill clamped to 0..1, each channel rounded.
function HUDMath.chargeBarColour(fill: number): { R: number, G: number, B: number }
	local t = math.clamp(fill, 0, 1)
	local a, b = Config.HUD.ChargeEmptyColour, Config.HUD.ChargeFilledColour
	local function ch(x: number, y: number): number
		return math.floor(x + (y - x) * t + 0.5)
	end
	return { R = ch(a.R, b.R), G = ch(a.G, b.G), B = ch(a.B, b.B) }
end

-- T-254: which cursor bar a running action charge draws on ("Spike" for a spike or its feint, "Receive", "Set" (F and
-- R), "Toss"), nil for no charge or a charge at 0. The jump is not a cursor bar (it stays fixed).
function HUDMath.cursorBarFor(actionKind: string?, charge: number): string?
	if not HUDMath.chargeBarVisible(charge) then
		return nil
	end
	if actionKind == "Spike" or actionKind == "Feint" then
		return "Spike"
	end
	if actionKind == "Receive" or actionKind == "Set" or actionKind == "Toss" then
		return actionKind
	end
	return nil
end

-- T-254: the cursor bar's anchor (its bottom centre) in pixels of a ScreenGui that ignores the GUI inset, from
-- UserInputService:GetMouseLocation() (which counts from the very top of the window) minus the inset.
function HUDMath.cursorBarAnchor(
	mouseX: number,
	mouseY: number,
	insetX: number,
	insetY: number,
	offset: number
): (number, number)
	return mouseX - insetX, mouseY - insetY - offset
end

-- T-254: Quad InOut easing (Roblox's EasingStyle.Quad, EasingDirection.InOut) of t in 0..1.
function HUDMath.quadInOut(t: number): number
	local x = math.clamp(t, 0, 1)
	if x < 0.5 then
		return 2 * x * x
	end
	local u = -2 * x + 2
	return 1 - u * u / 2
end

-- T-254: the cursor bar's size tween (SPIKED: `duration` s, Quad InOut). Drawn = target + an offset that eases out
-- over `duration`. A running charge's own rise is drawn as is (no lag behind the input); only a jump, a change faster
-- than HUDMath.BAR_JUMP_RATE bars a second (|delta| > elapsed * rate; every charge today is a linear ramp, the fastest
-- 1 / 0.45 s = 2.2 bars/s since T-263, was 1 / 0.57 s), starts a tween from the value shown at that moment.
-- (Restarting a tween on every frame's new target, as SPIKED does, lags a rising charge by 0.043 / 0.075 / 0.16 s at
-- 30 / 60 / 144 fps (measured on the old 0.57 s ramp); this form is the same at any frame rate.) State in place; `reset` (the bar just appeared, or
-- first use) snaps to the target. Returns the fill to draw.
export type BarTween = { offset: number, at: number, last: number?, lastAt: number }

HUDMath.BAR_JUMP_RATE = 10 -- bars/s: a faster change of the target is a jump (4.5x the fastest charge ramp, 1 / 0.45 s)

function HUDMath.newBarTween(): BarTween
	return { offset = 0, at = 0, last = nil, lastAt = 0 }
end

local function residual(tw: BarTween, now: number, duration: number): number
	if duration <= 0 or tw.offset == 0 then
		return 0
	end
	return tw.offset * (1 - HUDMath.quadInOut((now - tw.at) / duration))
end

function HUDMath.tweenBar(tw: BarTween, target: number, now: number, duration: number, reset: boolean): number
	local last = tw.last
	if reset or last == nil then
		tw.offset, tw.at, tw.last, tw.lastAt = 0, now, target, now
		return target
	end
	local delta = target - last
	if duration > 0 and math.abs(delta) > (now - tw.lastAt) * HUDMath.BAR_JUMP_RATE + 1e-9 then
		-- a jump: start from the value drawn now (old target + what is left of the old offset)
		tw.offset = last + residual(tw, now, duration) - target
		tw.at = now
	end
	tw.last, tw.lastAt = target, now
	return math.clamp(target + residual(tw, now, duration), 0, 1)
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

-- T-221: the HUD's bottom bars (HUDController.build, the same numbers) in screen px for a viewW x viewH GUI area. The bars
-- are centred on the screen; each bar's value label sits 6 px right of it (LabelWidth wide, height + 6 tall); the Zone
-- status line sits 2 px above the Zone bar, centred on it. Shown or not, all are counted (the Zone bar and its status
-- come and go with the Zone points).
export type BottomRects = {
	Stamina: Rect,
	StaminaLabel: Rect,
	Charge: Rect,
	ChargeLabel: Rect,
	Zone: Rect,
	ZoneLabel: Rect,
	ZoneStatus: Rect,
}

local function labelOf(bar: Rect, scale: number): Rect
	local hud = Config.HUD
	local h = bar.h + 6 * scale
	return { x = bar.x + bar.w + 6 * scale, y = bar.y + bar.h / 2 - h / 2, w = hud.LabelWidth * scale, h = h }
end

function HUDMath.bottomRects(viewW: number, viewH: number, scale: number): BottomRects
	local hud = Config.HUD
	local cx = viewW / 2
	local staminaBottom = viewH - hud.BottomOffset * scale
	local stamina = {
		x = cx - hud.StaminaWidth * scale / 2,
		y = staminaBottom - hud.StaminaHeight * scale,
		w = hud.StaminaWidth * scale,
		h = hud.StaminaHeight * scale,
	}
	local chargeBottom = staminaBottom - (hud.StaminaHeight + hud.ChargeGap) * scale
	local charge = {
		x = cx - hud.ChargeWidth * scale / 2,
		y = chargeBottom - hud.ChargeHeight * scale,
		w = hud.ChargeWidth * scale,
		h = hud.ChargeHeight * scale,
	}
	local zoneRight = cx - (hud.StaminaWidth / 2 + hud.ZoneGap + hud.LabelWidth) * scale
	local zone = {
		x = zoneRight - hud.ZoneWidth * scale,
		y = staminaBottom - hud.ZoneHeight * scale,
		w = hud.ZoneWidth * scale,
		h = hud.ZoneHeight * scale,
	}
	local status = {
		x = zone.x + zone.w / 2 - hud.ZoneStatusWidth * scale / 2,
		y = zone.y - 2 * scale - hud.ZoneStatusHeight * scale,
		w = hud.ZoneStatusWidth * scale,
		h = hud.ZoneStatusHeight * scale,
	}
	return {
		Stamina = stamina,
		StaminaLabel = labelOf(stamina, scale),
		Charge = charge,
		ChargeLabel = labelOf(charge, scale),
		Zone = zone,
		ZoneLabel = labelOf(zone, scale),
		ZoneStatus = status,
	}
end

-- T-221: where Roblox's touch thumbstick sits (PlayerModule TouchThumbstick: 70 px at (size / 2 - 10, -size - 20) from
-- the bottom-left on a small screen (shorter side <= 500 px), else 120 px at (size / 2, -size * 1.75)). The default
-- dynamic thumbstick starts where the thumb lands in the lower-left area; a GuiButton there takes its own touch (the
-- thumbstick skips gameProcessed touches), so this rect is what the button keeps clear of.
function HUDMath.thumbstickRect(viewW: number, viewH: number): Rect
	local small = math.min(viewW, viewH) <= 500
	local size = if small then 70 else 120
	local x = if small then size / 2 - 10 else size / 2
	local y = viewH + (if small then -size - 20 else -size * 1.75)
	return { x = x, y = y, w = size, h = size }
end

-- T-221: the hitbox toggle button's rect: the bottom-left corner, Margin from the left and bottom edges. When it would
-- overlap a HUD bar (a narrow window) or, on a touch screen, the thumbstick, it moves straight up to Margin above that
-- rect, until nothing overlaps.
function HUDMath.hitboxButtonRect(viewW: number, viewH: number, scale: number, touch: boolean): Rect
	local b = Config.HUD.HitboxButton
	local m = b.Margin * scale
	local w = b.Width * scale
	local h = b.Height * scale
	local avoid: { Rect } = {}
	for _, r in HUDMath.bottomRects(viewW, viewH, scale) :: { [string]: Rect } do
		table.insert(avoid, r)
	end
	if touch then
		table.insert(avoid, HUDMath.thumbstickRect(viewW, viewH))
	end
	local rect = { x = m, y = viewH - m - h, w = w, h = h }
	for _ = 1, #avoid + 1 do
		local moved = false
		for _, r in avoid do
			if HUDMath.overlaps(rect, r) then
				rect.y = r.y - m - h
				moved = true
			end
		end
		if not moved then
			break
		end
	end
	return rect
end

-- T-221: the one setting the button flips: the M menu's "Hitbox visuals" row (SettingsMenuController toggleRow) reads
-- the same key, so the two always agree and SettingsSync saves it.
HUDMath.HITBOX_SETTING = "HitboxVisuals"

export type SettingsLike = { get: (key: string) -> any, set: (key: string, value: any) -> () }

-- T-221: one press of the button: flip HITBOX_SETTING in `settings` (ClientSettings: a player edit, so Edited saves it).
function HUDMath.toggleHitboxes(settings: SettingsLike)
	settings.set(HUDMath.HITBOX_SETTING, settings.get(HUDMath.HITBOX_SETTING) ~= true)
end

function HUDMath.hitboxButtonText(on: boolean): string
	return if on then "Hitboxes: On" else "Hitboxes: Off"
end

return HUDMath
