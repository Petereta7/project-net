--!strict
-- HUDController (T-025): stamina, charge and Zone bars (GDD 3.2, 3.11). Our own flat placeholder look.
--
-- One ScreenGui "NetHUD" (ResetOnSpawn = false), built once in Start. Every Instance is created up front; the per-frame
-- update only writes Size / Text / BackgroundColor3 / Visible when the value changed. No remotes of its own: it reads
-- the last Net.PlayerState payload, CharacterController:GetJumpCharge and ActionController:GetCharge. Layout numbers in
-- Config.HUD; the maths in HUDMath (tested).
--
-- * Stamina bar (bottom centre): shows the predicted stamina (R-040: CharacterController:GetPredictedStamina, the last
--   payload stepped between payloads) / Stamina.Max; T-187 item 9: a spend drops at once, regen eases (HUD.Smoothing). Red while stamina <
--   Stamina.SpikeCost; T-187 item 7: while red it pulses (TouchCallout.lowPulse, HUD.LowPulseRate). A white "ghost"
--   segment shows stamina spent in the last HUD.GhostTime
--   (HUDMath.ghostTop). Rounded number on the right.
-- * Charge bar (above stamina): visible while a charge runs (Spike/Feint > Receive > Jump), label on the right; stays
--   up HUD.ChargeLinger after the charge ends.
-- * Zone bar (left of stamina): zonePoints / Zone.MaxPoints; while the Zone runs it drains over Zone.Duration from the
--   local clock at which zoneActive flipped true, and snaps back to the server value when it flips false.
-- T-027 extras (client-only, no new remotes):
-- * The stamina bar background flashes red for HUD.WeakFlashTime after this client sent a touch weakened by exhaustion
--   (ActionController:GetLastWeakTouch, from the same stamina the prediction uses).
-- * "RECHARGING" overlay text in the stamina bar while Recharge is held and in effect (CharacterController:IsRecharging).
-- * At full charge the charge fill turns HUD.ChargeFullColour and a white UIStroke outlines the bar.
-- * The Zone label shows the seconds left while active; "T — ZONE READY" shows above the Zone bar when it can be
--   activated (HUDMath.zoneReady).
-- T-131 slice 2a: the scoreboard line (top centre, MatchFlow.scoreLine of the server's Workspace match attributes;
--   hidden while no bots match runs) and the set / match banner under it (MatchFlow.ATTR.Banner).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local HUDMath = require(ReplicatedStorage.Shared.HUDMath)
local MatchFlow = require(ReplicatedStorage.Shared.MatchFlow)
local Net = require(ReplicatedStorage.Shared.Net)
local PressAck = require(ReplicatedStorage.Shared.PressAck)
local TouchCallout = require(ReplicatedStorage.Shared.TouchCallout)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local ActionController = require(script.Parent.ActionController)
local CharacterController = require(script.Parent.CharacterController)

local HUDController = {}

local HUD = Config.HUD
local EPS = 1e-4

local function rgb(c: { R: number, G: number, B: number }): Color3
	return Color3.fromRGB(c.R, c.G, c.B)
end

-- Server state (last PlayerState payload).
local stamina: number = Config.Stamina.Max
local zonePoints = 0
local zoneActive = false
local zoneStartClock = 0

-- Display state.
local shownStamina = 1 -- fraction 0..1
local drops: { HUDMath.Drop } = {} -- recent stamina drops (the ghost covers those within HUD.GhostTime)
local chargeLabel: string? = nil
local chargeFraction = 0
local chargeSeenClock = -math.huge -- os.clock of the last frame a charge ran
local pressFlashAt = -math.huge -- T-187 item 4: clock of the last PressAck (charge-bar flash)

type Bar = { back: Frame, fill: Frame, label: TextLabel }

local staminaBar: Bar
local staminaGhost: Frame
local rechargeText: TextLabel
local chargeStroke: UIStroke
local zoneStatus: TextLabel
local chargeBar: Bar
local zoneBar: Bar
local scoreText: TextLabel
local bannerText: TextLabel

-- Last written values (so unchanged properties are not rewritten every frame).
local written: { [Instance]: { [string]: any } } = {}

local function set(inst: Instance, prop: string, value: any)
	local cache = written[inst]
	if not cache then
		cache = {}
		written[inst] = cache
	end
	local old = cache[prop]
	if old == value then
		return
	end
	if type(value) == "number" and type(old) == "number" and math.abs(value - old) < EPS then
		return
	end
	cache[prop] = value;
	(inst :: any)[prop] = value
end

local function makeBar(parent: Instance, name: string, width: number, height: number, colour: Color3): Bar
	local back = Instance.new("Frame")
	back.Name = name
	back.AnchorPoint = Vector2.new(0.5, 1)
	back.Size = UDim2.fromOffset(width, height)
	back.BackgroundColor3 = rgb(HUD.BackColour)
	back.BackgroundTransparency = HUD.BackTransparency
	back.BorderSizePixel = 0

	local fill = Instance.new("Frame")
	fill.Name = "Fill"
	fill.Size = UDim2.fromScale(1, 1)
	fill.BackgroundColor3 = colour
	fill.BorderSizePixel = 0
	fill.ZIndex = 3
	fill.Parent = back

	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.AnchorPoint = Vector2.new(0, 0.5)
	label.Position = UDim2.new(1, 6, 0.5, 0)
	label.Size = UDim2.fromOffset(HUD.LabelWidth, height + 6)
	label.BackgroundTransparency = 1
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.5
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.Font = Enum.Font.GothamBold
	label.TextSize = math.max(10, height)
	label.Text = ""
	label.Parent = back

	back.Parent = parent
	return { back = back, fill = fill, label = label }
end

-- Fill width as a 0..1 fraction (cached as a number so tiny easing steps below EPS are skipped).
local function writeFill(frame: Frame, fraction: number)
	local cache = written[frame]
	local old = cache and cache.Size
	if type(old) == "number" and math.abs(old - fraction) < EPS then
		return
	end
	if not cache then
		cache = {}
		written[frame] = cache
	end
	cache.Size = fraction
	frame.Size = UDim2.fromScale(fraction, 1)
end

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "NetHUD"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false

	local staminaY = -HUD.BottomOffset
	staminaBar = makeBar(gui, "Stamina", HUD.StaminaWidth, HUD.StaminaHeight, rgb(HUD.StaminaColour))
	staminaBar.back.Position = UDim2.new(0.5, 0, 1, staminaY)

	staminaGhost = Instance.new("Frame")
	staminaGhost.Name = "Ghost"
	staminaGhost.Size = UDim2.fromScale(0, 1)
	staminaGhost.BackgroundColor3 = rgb(HUD.GhostColour)
	staminaGhost.BorderSizePixel = 0
	staminaGhost.ZIndex = 2
	staminaGhost.Visible = false
	staminaGhost.Parent = staminaBar.back

	rechargeText = Instance.new("TextLabel")
	rechargeText.Name = "Recharging"
	rechargeText.Size = UDim2.fromScale(1, 1)
	rechargeText.BackgroundTransparency = 1
	rechargeText.TextColor3 = Color3.new(1, 1, 1)
	rechargeText.TextStrokeTransparency = 0.3
	rechargeText.Font = Enum.Font.GothamBold
	rechargeText.TextSize = HUD.OverlayTextSize
	rechargeText.Text = "RECHARGING"
	rechargeText.ZIndex = 4
	rechargeText.Visible = false
	rechargeText.Parent = staminaBar.back

	chargeBar = makeBar(gui, "Charge", HUD.ChargeWidth, HUD.ChargeHeight, rgb(HUD.ChargeColour))
	chargeBar.back.Position = UDim2.new(0.5, 0, 1, staminaY - HUD.StaminaHeight - HUD.ChargeGap)
	chargeBar.back.Visible = false

	chargeStroke = Instance.new("UIStroke")
	chargeStroke.Name = "FullOutline"
	chargeStroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	chargeStroke.Color = Color3.new(1, 1, 1)
	chargeStroke.Thickness = HUD.ChargeFullStroke
	chargeStroke.Enabled = false
	chargeStroke.Parent = chargeBar.back

	zoneBar = makeBar(gui, "Zone", HUD.ZoneWidth, HUD.ZoneHeight, rgb(HUD.ZoneColour))
	zoneBar.back.AnchorPoint = Vector2.new(1, 1)
	zoneBar.back.Position =
		UDim2.new(0.5, -(HUD.StaminaWidth / 2 + HUD.ZoneGap + HUD.LabelWidth), 1, staminaY)

	zoneStatus = Instance.new("TextLabel")
	zoneStatus.Name = "Status"
	zoneStatus.AnchorPoint = Vector2.new(0.5, 1)
	zoneStatus.Position = UDim2.new(0.5, 0, 0, -2)
	zoneStatus.Size = UDim2.fromOffset(HUD.ZoneStatusWidth, HUD.ZoneStatusHeight)
	zoneStatus.BackgroundTransparency = 1
	zoneStatus.TextColor3 = rgb(HUD.ZoneReadyColour)
	zoneStatus.TextStrokeTransparency = 0.4
	zoneStatus.Font = Enum.Font.GothamBold
	zoneStatus.TextSize = HUD.ZoneStatusHeight - 4
	zoneStatus.Text = "T — ZONE READY"
	zoneStatus.Visible = false
	zoneStatus.Parent = zoneBar.back

	local function topLabel(name: string, y: number, height: number): TextLabel
		local t = Instance.new("TextLabel")
		t.Name = name
		t.AnchorPoint = Vector2.new(0.5, 0)
		t.Position = UDim2.new(0.5, 0, 0, y)
		t.Size = UDim2.fromOffset(HUD.ScoreWidth, height)
		t.BackgroundColor3 = rgb(HUD.BackColour)
		t.BackgroundTransparency = HUD.BackTransparency
		t.BorderSizePixel = 0
		t.TextColor3 = Color3.new(1, 1, 1)
		t.TextStrokeTransparency = 0.5
		t.Font = Enum.Font.GothamBold
		t.TextSize = height - 4
		t.Text = ""
		t.Visible = false
		t.Parent = gui
		return t
	end
	scoreText = topLabel("Score", HUD.ScoreTop, HUD.ScoreHeight)
	bannerText = topLabel("Banner", HUDMath.bannerTop(), HUD.BannerHeight)
	bannerText.BackgroundTransparency = 1

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

local function readAttribute(key: string): any
	return Workspace:GetAttribute(key)
end

local function onPlayerState(payload: Types.PlayerStatePayload)
	local oldFraction = HUDMath.fill(stamina, Config.Stamina.Max)
	local newFraction = HUDMath.fill(payload.stamina, Config.Stamina.Max)
	if newFraction < oldFraction - EPS then
		-- Stamina spent: remember the value before the drop (the ghost reaches up to it for HUD.GhostTime).
		table.insert(drops, { at = GameClock.localNow(), from = oldFraction })
	end
	stamina = payload.stamina
	zonePoints = payload.zonePoints
	if payload.zoneActive and not zoneActive then
		zoneStartClock = GameClock.localNow()
	end
	zoneActive = payload.zoneActive
end

local function update(dt: number)
	local now = GameClock.localNow()

	-- Stamina
	-- R-040: the bar shows the stamina predicted between payloads (the dive's canAfford uses the same figure).
	local predicted = CharacterController:GetPredictedStamina()
	local target = HUDMath.fill(predicted, Config.Stamina.Max)
	shownStamina = HUDMath.staminaShown(shownStamina, target, dt, HUD.Smoothing) -- T-187 item 9: spends drop at once
	writeFill(staminaBar.fill, shownStamina)
	local low = HUDMath.staminaColourState(predicted) == "low"
	-- T-027: the fill is usually red already when a touch is weak, so the flash tints the whole bar background.
	local flash = HUDMath.flashOn(ActionController:GetLastWeakTouch(), now, Tune.get("HUD.WeakFlashTime"))
	set(staminaBar.back, "BackgroundColor3", rgb(if flash then HUD.WeakFlashColour else HUD.BackColour))
	set(staminaBar.back, "BackgroundTransparency", if flash then 0 else HUD.BackTransparency)
	-- T-187 item 7: low stamina pulses the red fill toward HUD.LowPulseColour (TouchCallout.lowPulse)
	local lowFill =
		rgb(HUD.StaminaLowColour):Lerp(rgb(HUD.LowPulseColour), TouchCallout.lowPulse(predicted, now))
	set(staminaBar.fill, "BackgroundColor3", if low then lowFill else rgb(HUD.StaminaColour))
	set(staminaBar.label, "Text", tostring(math.floor(predicted + 0.5)))
	set(rechargeText, "Visible", CharacterController:IsRecharging())

	local ghostTop = HUDMath.ghostTop(drops, now, Tune.get("HUD.GhostTime"))
	local ghostOn = ghostTop ~= nil and ghostTop > target + EPS
	set(staminaGhost, "Visible", ghostOn)
	if ghostOn then
		set(staminaGhost, "Position", UDim2.fromScale(target, 0))
		set(staminaGhost, "Size", UDim2.fromScale((ghostTop :: number) - target, 1))
	end

	-- Charge
	local actionKind, actionCharge = ActionController:GetCharge()
	local armedKind, armedCharge = ActionController:GetArmed() -- T-187 item 4: an armed release keeps the bar up
	local label, fraction = HUDMath.pickChargeOrArmed(
		CharacterController:GetJumpCharge(),
		actionKind,
		actionCharge,
		armedKind,
		armedCharge
	)
	if label then
		chargeLabel = label
		chargeFraction = fraction
		chargeSeenClock = now
	end
	local chargeVisible = chargeLabel ~= nil and now - chargeSeenClock <= Tune.get("HUD.ChargeLinger")
	set(chargeBar.back, "Visible", chargeVisible)
	if chargeVisible then
		writeFill(chargeBar.fill, chargeFraction)
		set(chargeBar.label, "Text", chargeLabel)
		local full = HUDMath.chargeFull(chargeFraction)
		local fill = rgb(if full then HUD.ChargeFullColour else HUD.ChargeColour)
		-- T-187 item 4: the press acknowledgement flash (PressAck.flash), white on the press frame, back to the fill
		local pressFlash = PressAck.flash(now - pressFlashAt, Tune.get("HUD.PressFlashTime"))
		set(
			chargeBar.fill,
			"BackgroundColor3",
			if pressFlash > 0 then fill:Lerp(rgb(HUD.PressFlashColour), pressFlash) else fill
		)
		set(chargeStroke, "Enabled", full)
	end

	-- Zone
	local zoneElapsed = now - zoneStartClock
	writeFill(zoneBar.fill, HUDMath.zoneFill(zonePoints, zoneActive, zoneElapsed))
	set(zoneBar.fill, "BackgroundColor3", rgb(if zoneActive then HUD.ZoneActiveColour else HUD.ZoneColour))
	set(zoneBar.label, "Text", HUDMath.zoneLabel(zonePoints, zoneActive, zoneElapsed))
	set(zoneStatus, "Visible", HUDMath.zoneReady(zonePoints, zoneActive))

	-- Scoreboard (T-131 slice 2a)
	local line = MatchFlow.scoreLine(readAttribute)
	set(scoreText, "Visible", line ~= nil)
	set(scoreText, "Text", line or "")
	local bannerValue = Workspace:GetAttribute(MatchFlow.ATTR.Banner)
	local showBanner = line ~= nil and type(bannerValue) == "string" and bannerValue ~= ""
	set(bannerText, "Visible", showBanner)
	set(bannerText, "Text", if showBanner then bannerValue else "")
end

function HUDController:Init() end

function HUDController:Start()
	build()
	Net.PlayerState().OnClientEvent:Connect(onPlayerState)
	-- T-187 item 4: a committed touch press flashes the charge bar on its own frame, showing the released charge (the
	-- bar is up even for a tap: ChargeLinger counts from here). The serve has no charge: flash only if the bar is up.
	ActionController.PressAck:Connect(function(kind: string, _fired: boolean, charge: number?)
		local now = GameClock.localNow()
		pressFlashAt = now
		if charge then
			chargeLabel, chargeFraction, chargeSeenClock = kind, charge, now
		end
	end)
	RunService.RenderStepped:Connect(PerfProbe.wrap("HUDController.update", update))
end

return HUDController
