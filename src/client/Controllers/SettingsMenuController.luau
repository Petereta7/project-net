--!strict
-- SettingsMenuController (T-041): the settings menu (our own look; numbers / colours in Config.UI.Settings).
--
-- * Open / close: action Menu (M), the round gear button (top-right, below the Roblox top bar) or the x button.
--   While open: InputController:SetMenuOpen(true, "Settings") (cursor free; touch / jump / dive ignored).
--   Open = fade (CanvasGroup) + UIScale OpenScale -> 1, TweenTime Quad Out; close is the reverse.
--   UIScale = clamp(viewport height / ReferenceHeight, ScaleMin, ScaleMax), kept current on resize.
-- * Tabs (left sidebar): Controls / Camera / Graphics. Selected tab = accent bar + bright text.
--   - Controls: one row per SettingsSchema.ControlsRows action (Actions.Labels) with a keycap; a disabled
--     "Move - W A S D (fixed for now)" row. Click a keycap -> "Press a key..." (pulsing) -> the next key / mouse button
--     (InputController:CaptureNext) is the binding; Esc or clicking the keycap again cancels; names outside the
--     SettingsSchema allowlist are refused with a toast. Conflict -> SettingsSchema.rebind swaps the two actions and a
--     toast "Swapped with Dive" shows. Everything goes through ClientSettings.set("Bindings"), which InputController
--     applies live and SettingsSyncController saves.
--   - Camera (T-042): Shift lock (pill toggle, mirrors Left Ctrl), Mouse sensitivity / Field of view / Start zoom
--     (sliders: click or drag the track, value snapped to the Config.Settings.Ranges step), Invert Y.
--   - Graphics (T-042): Shadows, Post effects, Ball shadow, Landing marker, Hitbox visuals, Touch readout (practice), Receive timing ring (T-201),
--     FPS counter (pill toggles) + a note that Roblox's Graphics Quality lives in the Roblox menu.
--   - Every option is a ClientSettings key: set -> applied live by its reader + saved (SettingsSyncController); the
--     widgets follow ClientSettings.Changed (server load, Ctrl toggle, reset).
--   - "Reset tab" restores the open tab's defaults.
-- * Built once; rows brighten on hover (tween). No per-frame Instance creation.
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.SettingsDebug BindableFunction (command, a, b):
-- ("open") -> is open; ("toggle"); ("tab", name); ("keycap", action) -> keycap text; ("capture", action) clicks that
-- keycap; ("rebind", action, inputName) -> the toast text shown (or ""); ("reset") resets the open tab;
-- ("set", key, value) -> ClientSettings.set as the widgets do (slider values snapped), returns the stored value.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Actions = require(ReplicatedStorage.Shared.Actions)
local Config = require(ReplicatedStorage.Shared.Config)
local SettingsSchema = require(ReplicatedStorage.Shared.SettingsSchema)
local ClientSettings = require(script.Parent.Parent.ClientSettings)
local Toast = require(script.Parent.Parent.Toast)
local InputController = require(script.Parent.InputController)

local UI = Config.UI.Settings
local BODY = Enum.Font.Gotham
local BOLD = Enum.Font.GothamBold
local TABS = { "Controls", "Camera", "Graphics" }
local HEADER = 56 -- px: title bar height inside the panel
local FOOTER = 52 -- px: footer (Reset tab) height
local PAD = 16 -- px: inner padding

local function rgb(c: { R: number, G: number, B: number }): Color3
	return Color3.fromRGB(c.R, c.G, c.B)
end

local ACCENT = rgb(UI.AccentColour)
local TEXT = rgb(UI.TextColour)
local SECONDARY = rgb(UI.SecondaryColour)
local WHITE = Color3.new(1, 1, 1)

local SettingsMenuController = {}

type Row = { action: Actions.Action, keycap: TextButton }

local panel: CanvasGroup? = nil
local scale: UIScale? = nil
local open = false
local openSerial = 0
local currentTab = "Controls"
local tabButtons: { [string]: { button: TextButton, bar: Frame } } = {}
local pages: { [string]: ScrollingFrame } = {}
local keyRows: { Row } = {}
local capturing: Row? = nil
local pulse: Tween? = nil
local lastToast = ""
-- T-042: setting key -> the widget's "show this value" function.
local widgets: { [string]: (any) -> () } = {}
local dragging: ((number) -> ())? = nil -- slider being dragged: screen x -> value

local CAMERA_KEYS =
	{ "ShiftLock", "MouseSensitivity", "InvertY", "FieldOfView", "StartZoom", "ScreenEffects" }
local GRAPHICS_KEYS = {
	"Shadows",
	"PostEffects",
	"BallShadow",
	"LandingMarker",
	"HitboxVisuals",
	"TouchReadout",
	"FpsCounter",
	"ContactEffect",
	"ImpactEffects",
	"FlashEffects",
	"ReduceFlashing", -- T-189 part C
	"SoundVolume",
	"EffectsVolume", -- T-189 part C
	"CrowdVolume", -- T-189 part C
	"UIVolume", -- T-189 part C
	"TouchCallouts",
	"ReceiveRing",
	"HeatMapBetweenRallies",
}

local function make(className: string, props: { [string]: any }, parent: Instance?): any
	local inst = Instance.new(className) :: any
	for k, v in props do
		inst[k] = v
	end
	if parent then
		inst.Parent = parent
	end
	return inst
end

local function corner(parent: Instance, radius: number)
	make("UICorner", { CornerRadius = UDim.new(0, radius) }, parent)
end

local function stroke(parent: Instance, transparency: number)
	make("UIStroke", {
		Color = rgb(UI.StrokeColour),
		Transparency = transparency,
		Thickness = UI.StrokeThickness,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

local function tween(inst: Instance, time: number, props: { [string]: any }): Tween
	local t =
		TweenService:Create(inst, TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), props)
	t:Play()
	return t
end

local function toast(text: string)
	lastToast = text
	Toast.show(text)
end

local function baseScale(): number
	local camera = Workspace.CurrentCamera
	local height = if camera then camera.ViewportSize.Y else UI.ReferenceHeight
	return math.clamp(height / UI.ReferenceHeight, UI.ScaleMin, UI.ScaleMax)
end

-- A settings row: rounded strip that brightens on hover, label on the left. Returns the row frame.
local function row(page: Instance, order: number, label: string, enabled: boolean): Frame
	local frame = make("Frame", {
		Name = `Row_{label}`,
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, UI.RowHeight),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = UI.RowTransparency,
		BorderSizePixel = 0,
	}, page) :: Frame
	corner(frame, UI.SmallCorner)
	make("TextLabel", {
		Name = "Label",
		Text = label,
		Font = BODY,
		TextSize = UI.BodySize,
		TextColor3 = if enabled then TEXT else SECONDARY,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(14, 0),
		Size = UDim2.new(1, -140, 1, 0),
	}, frame)
	if enabled then
		frame.MouseEnter:Connect(function()
			tween(frame, UI.HoverTime, { BackgroundTransparency = UI.RowHoverTransparency })
		end)
		frame.MouseLeave:Connect(function()
			tween(frame, UI.HoverTime, { BackgroundTransparency = UI.RowTransparency })
		end)
	end
	return frame
end

-- Pill toggle (ToggleWidth x ToggleHeight, knob slides). Returns a setter for the shown state.
local function toggle(parent: Instance, onClick: () -> ()): (boolean) -> ()
	local track = make("TextButton", {
		Name = "Toggle",
		Text = "",
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(UI.ToggleWidth, UI.ToggleHeight),
		BackgroundColor3 = rgb(UI.OffColour),
		BorderSizePixel = 0,
	}, parent) :: TextButton
	corner(track, UI.ToggleHeight)
	local knobSize = UI.ToggleHeight - 2 * UI.KnobInset
	local knob = make("Frame", {
		Name = "Knob",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, UI.KnobInset, 0.5, 0),
		Size = UDim2.fromOffset(knobSize, knobSize),
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
	}, track) :: Frame
	corner(knob, knobSize)
	track.Activated:Connect(onClick)
	return function(on: boolean)
		local x = if on then UI.ToggleWidth - UI.KnobInset - knobSize else UI.KnobInset
		tween(knob, UI.KnobTime, { Position = UDim2.new(0, x, 0.5, 0) })
		tween(track, UI.KnobTime, { BackgroundColor3 = if on then ACCENT else rgb(UI.OffColour) })
	end
end

local function formatValue(value: number, step: number?): string
	if step and step < 1 then
		return string.format("%.2f", value)
	end
	return tostring(math.floor(value + 0.5))
end

-- T-042 slider: track + accent fill + knob + value label at the right of the row. Click or drag the track.
-- Returns a setter for the shown value.
local function slider(parent: Instance, key: string): (number) -> ()
	local range: SettingsSchema.Range = (Config.Settings.Ranges :: any)[key]
	local holder = make("Frame", {
		Name = "Slider",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -14, 0.5, 0),
		Size = UDim2.fromOffset(UI.SliderWidth, UI.RowHeight),
		BackgroundTransparency = 1,
	}, parent) :: Frame
	local value = make("TextLabel", {
		Name = "Value",
		Font = BOLD,
		TextSize = UI.SmallSize,
		TextColor3 = TEXT,
		TextXAlignment = Enum.TextXAlignment.Right,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.new(0, UI.ValueWidth, 1, 0),
	}, holder) :: TextLabel
	-- The hit area is taller than the thin track so it is easy to grab.
	local hit = make("TextButton", {
		Name = "Track",
		Text = "",
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, -(UI.ValueWidth + 12), 0, UI.SliderKnob + 6),
		BackgroundTransparency = 1,
	}, holder) :: TextButton
	local track = make("Frame", {
		Name = "Line",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0, UI.SliderTrackHeight),
		BackgroundColor3 = rgb(UI.OffColour),
		BorderSizePixel = 0,
	}, hit) :: Frame
	corner(track, UI.SliderTrackHeight)
	local fill = make("Frame", {
		Name = "Fill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = ACCENT,
		BorderSizePixel = 0,
	}, track) :: Frame
	corner(fill, UI.SliderTrackHeight)
	local knob = make("Frame", {
		Name = "Knob",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(UI.SliderKnob, UI.SliderKnob),
		BackgroundColor3 = WHITE,
		BorderSizePixel = 0,
	}, track) :: Frame
	corner(knob, UI.SliderKnob)

	local function fromScreenX(x: number)
		local width = track.AbsoluteSize.X
		if width <= 0 then
			return
		end
		local alpha = math.clamp((x - track.AbsolutePosition.X) / width, 0, 1)
		ClientSettings.set(key, SettingsSchema.snap(range.min + alpha * (range.max - range.min), range))
	end
	hit.InputBegan:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			dragging = fromScreenX
			fromScreenX(input.Position.X)
		end
	end)

	return function(v: number)
		local alpha = (v - range.min) / (range.max - range.min)
		fill.Size = UDim2.fromScale(alpha, 1)
		knob.Position = UDim2.fromScale(alpha, 0.5)
		value.Text = formatValue(v, range.step)
	end
end

local function keycapText(action: Actions.Action): string
	local names = ClientSettings.bindings()[action]
	if not names or #names == 0 then
		return "-"
	end
	local parts = {}
	for _, name in names do
		table.insert(parts, SettingsSchema.displayName(name))
	end
	return table.concat(parts, " / ")
end

local function stopPulse()
	if pulse then
		pulse:Cancel()
		pulse = nil
	end
end

local function refreshKeycaps()
	for _, r in keyRows do
		if r ~= capturing then
			r.keycap.Text = keycapText(r.action)
			r.keycap.TextTransparency = 0
			r.keycap.TextColor3 = TEXT
		end
	end
end

local function labelOf(action: string): string
	return (Actions.Labels :: any)[action] or action
end

-- Applies one rebind (shared by the capture path and the debug bridge). Returns the toast text ("" for none).
local function rebind(action: Actions.Action, name: string): string
	lastToast = ""
	if not SettingsSchema.isInputName(name) then
		toast(`Can't bind {SettingsSchema.displayName(name)}`)
		return lastToast
	end
	local bindings, other = SettingsSchema.rebind(ClientSettings.bindings(), action, name)
	ClientSettings.set("Bindings", bindings)
	if other then
		toast(`Swapped with {labelOf(other)}`)
	end
	return lastToast
end

local function endCapture()
	stopPulse()
	capturing = nil
	refreshKeycaps()
end

-- Stops a pending key capture (also before its deferred CaptureNext has run).
local function cancelCapture()
	InputController:CancelCapture()
	endCapture()
end

local function startCapture(r: Row)
	if capturing == r then
		cancelCapture()
		return
	end
	cancelCapture()
	capturing = r
	r.keycap.Text = "Press a key..."
	r.keycap.TextColor3 = ACCENT
	stopPulse()
	local t = TweenService:Create(
		r.keycap,
		TweenInfo.new(UI.PulseTime, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ TextTransparency = 0.6 }
	)
	t:Play()
	pulse = t
	-- Wait a frame so the click that started the capture is not taken as the binding.
	task.defer(function()
		if capturing ~= r then
			return
		end
		InputController:CaptureNext(function(binding)
			if capturing ~= r then
				return
			end
			endCapture()
			if binding then
				rebind(r.action, binding.Name)
			end
		end)
	end)
end

local function keycap(parent: Instance, action: Actions.Action): TextButton
	local button = make("TextButton", {
		Name = "Keycap",
		Text = keycapText(action),
		Font = BOLD,
		TextSize = UI.SmallSize,
		TextColor3 = TEXT,
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = UDim2.fromOffset(118, UI.RowHeight - 12),
		BackgroundColor3 = rgb(UI.KeycapColour),
		BorderSizePixel = 0,
	}, parent) :: TextButton
	corner(button, UI.SmallCorner)
	stroke(button, UI.StrokeTransparency - 0.1)
	return button
end

local function page(name: string, parent: Instance): ScrollingFrame
	local scroll = make("ScrollingFrame", {
		Name = name,
		Size = UDim2.fromScale(1, 1),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = SECONDARY,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
	}, parent) :: ScrollingFrame
	make("UIListLayout", {
		Padding = UDim.new(0, UI.RowGap),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, scroll)
	make("UIPadding", { PaddingRight = UDim.new(0, 8) }, scroll)
	return scroll
end

local function note(parent: Instance, order: number, text: string)
	make("TextLabel", {
		LayoutOrder = order,
		Text = text,
		Font = BODY,
		TextSize = UI.SmallSize,
		TextColor3 = SECONDARY,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 28),
	}, parent)
end

local function selectTab(name: string)
	currentTab = name
	for tab, parts in tabButtons do
		local selected = tab == name
		tween(parts.button, UI.HoverTime, { TextColor3 = if selected then TEXT else SECONDARY })
		parts.bar.Visible = selected
		pages[tab].Visible = selected
	end
	cancelCapture()
end

local function resetTab()
	if currentTab == "Controls" then
		cancelCapture()
		ClientSettings.set("Bindings", SettingsSchema.defaultBindings())
		toast("Controls reset")
	else
		local defaults: { [string]: any } = Config.Settings.Defaults :: any
		local keys: { string } = if currentTab == "Camera" then CAMERA_KEYS else GRAPHICS_KEYS
		for _, key in keys do
			ClientSettings.set(key, defaults[key])
		end
		toast(`{currentTab} reset`)
	end
end

local function setOpen(value: boolean)
	local p, s = panel, scale
	if value == open or not p or not s then
		return
	end
	open = value
	openSerial += 1
	local mine = openSerial
	local base = baseScale()
	if value then
		p.Visible = true
		p.GroupTransparency = 1
		s.Scale = base * UI.OpenScale
		tween(p, UI.TweenTime, { GroupTransparency = 0 })
		tween(s, UI.TweenTime, { Scale = base })
	else
		cancelCapture()
		dragging = nil
		tween(p, UI.TweenTime, { GroupTransparency = 1 })
		tween(s, UI.TweenTime, { Scale = base * UI.OpenScale }).Completed:Connect(function()
			if openSerial == mine then
				p.Visible = false
			end
		end)
	end
	InputController:SetMenuOpen(value, "Settings")
end

local function buildControls(parent: Instance)
	local controls = page("Controls", parent)
	pages.Controls = controls
	local move = row(controls, 0, "Move", false)
	make("TextLabel", {
		Text = "W A S D (fixed for now)",
		Font = BODY,
		TextSize = UI.SmallSize,
		TextColor3 = SECONDARY,
		TextXAlignment = Enum.TextXAlignment.Right,
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -14, 0, 0),
		Size = UDim2.new(0, 200, 1, 0),
	}, move)
	for i, name in SettingsSchema.ControlsRows do
		local action: Actions.Action = name :: any
		local frame = row(controls, i, labelOf(action), true)
		local r: Row = { action = action, keycap = keycap(frame, action) }
		r.keycap.Activated:Connect(function()
			startCapture(r)
		end)
		table.insert(keyRows, r)
	end
end

-- T-042: a row with a pill toggle bound to a boolean ClientSettings key.
local function toggleRow(parent: Instance, order: number, label: string, key: string)
	local frame = row(parent, order, label, true)
	local set = toggle(frame, function()
		ClientSettings.set(key, not ClientSettings.get(key))
	end)
	widgets[key] = function(v: any)
		set(v == true)
	end
	set(ClientSettings.get(key) == true)
end

-- T-042: a row with a slider bound to a numeric ClientSettings key (range in Config.Settings.Ranges).
local function sliderRow(parent: Instance, order: number, label: string, key: string)
	local frame = row(parent, order, label, true)
	local set = slider(frame, key)
	widgets[key] = set
	set(ClientSettings.get(key))
end

local function buildCamera(parent: Instance)
	local camera = page("Camera", parent)
	pages.Camera = camera
	toggleRow(camera, 1, "Shift lock (Left Ctrl)", "ShiftLock")
	sliderRow(camera, 2, "Mouse sensitivity", "MouseSensitivity")
	toggleRow(camera, 3, "Invert Y", "InvertY")
	sliderRow(camera, 4, "Field of view", "FieldOfView")
	sliderRow(camera, 5, "Start zoom", "StartZoom")
	sliderRow(camera, 6, "Screen effects (%)", "ScreenEffects") -- T-189 part C: kick, shake, FOV punch (was T-162's on/off)
end

local function buildGraphics(parent: Instance)
	local graphics = page("Graphics", parent)
	pages.Graphics = graphics
	toggleRow(graphics, 1, "Shadows", "Shadows")
	toggleRow(graphics, 2, "Post effects", "PostEffects")
	toggleRow(graphics, 3, "Ball shadow", "BallShadow")
	toggleRow(graphics, 4, "Landing marker", "LandingMarker")
	toggleRow(graphics, 5, "Hitbox visuals", "HitboxVisuals")
	toggleRow(graphics, 6, "Touch readout (practice)", "TouchReadout")
	toggleRow(graphics, 7, "FPS counter", "FpsCounter")
	toggleRow(graphics, 8, "Contact puff", "ContactEffect") -- T-043
	sliderRow(graphics, 9, "Master volume", "SoundVolume") -- T-043 (T-189 part C: every sound)
	toggleRow(graphics, 10, "Team heat map between rallies", "HeatMapBetweenRallies") -- T-099 part 2
	toggleRow(graphics, 11, "Timing / miss callouts", "TouchCallouts") -- T-187 item 7
	toggleRow(graphics, 12, "Spike effects", "ImpactEffects") -- T-194
	toggleRow(graphics, 13, "Hit flashes", "FlashEffects") -- T-194 (T-188 / T-189: renamed)
	toggleRow(graphics, 14, "Reduce flashing", "ReduceFlashing") -- T-189 part C (FlashGate: the stricter limit)
	toggleRow(graphics, 15, "Receive timing ring", "ReceiveRing") -- T-201 (Assist; default ON)
	note(graphics, 16, "Audio") -- T-189 part C
	sliderRow(graphics, 17, "Effects volume", "EffectsVolume") -- T-189 part C
	sliderRow(graphics, 18, "Crowd volume", "CrowdVolume") -- T-189 part C
	sliderRow(graphics, 19, "UI volume", "UIVolume") -- T-189 part C
	note(graphics, 20, "Roblox's own Graphics Quality is in the Roblox menu (Esc -> Settings).")
end

local function build()
	local screen = make("ScreenGui", {
		Name = "NetSettings",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		DisplayOrder = 15,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, Players.LocalPlayer:WaitForChild("PlayerGui")) :: ScreenGui

	local gear = make("TextButton", {
		Name = "Gear",
		Text = "⚙",
		Font = BOLD,
		TextSize = UI.GearSize - 12,
		TextColor3 = TEXT,
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -UI.GearMargin, 0, UI.GearMargin),
		Size = UDim2.fromOffset(UI.GearSize, UI.GearSize),
		BackgroundColor3 = rgb(UI.BackColour),
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
	}, screen) :: TextButton
	corner(gear, UI.GearSize)
	stroke(gear, UI.StrokeTransparency)
	gear.MouseEnter:Connect(function()
		tween(gear, UI.HoverTime, { TextColor3 = ACCENT })
	end)
	gear.MouseLeave:Connect(function()
		tween(gear, UI.HoverTime, { TextColor3 = TEXT })
	end)
	gear.Activated:Connect(function()
		setOpen(not open)
	end)

	local p = make("CanvasGroup", {
		Name = "Panel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(UI.Width, UI.Height),
		BackgroundColor3 = rgb(UI.BackColour),
		BackgroundTransparency = UI.BackTransparency,
		BorderSizePixel = 0,
		Visible = false,
	}, screen) :: CanvasGroup
	panel = p
	corner(p, UI.CornerRadius)
	stroke(p, UI.StrokeTransparency)
	scale = make("UIScale", { Scale = baseScale() }, p)

	-- Title bar
	make("TextLabel", {
		Name = "Title",
		Text = "Settings",
		Font = BOLD,
		TextSize = UI.TitleSize,
		TextColor3 = TEXT,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(PAD + 4, 0),
		Size = UDim2.fromOffset(UI.SidebarWidth, HEADER),
	}, p)
	local close = make("TextButton", {
		Name = "Close",
		Text = "×",
		Font = BOLD,
		TextSize = UI.TitleSize,
		TextColor3 = SECONDARY,
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -PAD + 4, 0, 12),
		Size = UDim2.fromOffset(32, 32),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = 1,
	}, p) :: TextButton
	corner(close, UI.SmallCorner)
	close.MouseEnter:Connect(function()
		tween(close, UI.HoverTime, { TextColor3 = TEXT, BackgroundTransparency = UI.RowHoverTransparency })
	end)
	close.MouseLeave:Connect(function()
		tween(close, UI.HoverTime, { TextColor3 = SECONDARY, BackgroundTransparency = 1 })
	end)
	close.Activated:Connect(function()
		setOpen(false)
	end)

	-- Sidebar
	local sidebar = make("Frame", {
		Name = "Sidebar",
		Position = UDim2.fromOffset(PAD - 4, HEADER),
		Size = UDim2.new(0, UI.SidebarWidth - PAD, 1, -(HEADER + PAD)),
		BackgroundTransparency = 1,
	}, p) :: Frame
	make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, sidebar)
	for i, name in TABS do
		local button = make("TextButton", {
			Name = name,
			LayoutOrder = i,
			Text = name,
			Font = BOLD,
			TextSize = UI.HeadingSize,
			TextColor3 = SECONDARY,
			TextXAlignment = Enum.TextXAlignment.Left,
			AutoButtonColor = false,
			BackgroundColor3 = WHITE,
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, UI.RowHeight),
		}, sidebar) :: TextButton
		corner(button, UI.SmallCorner)
		make("UIPadding", { PaddingLeft = UDim.new(0, 18) }, button)
		local bar = make("Frame", {
			Name = "Accent",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, -14, 0.5, 0),
			Size = UDim2.new(0, 3, 0.55, 0),
			BackgroundColor3 = ACCENT,
			BorderSizePixel = 0,
			Visible = false,
		}, button) :: Frame
		corner(bar, 2)
		button.MouseEnter:Connect(function()
			tween(button, UI.HoverTime, { BackgroundTransparency = UI.RowTransparency })
		end)
		button.MouseLeave:Connect(function()
			tween(button, UI.HoverTime, { BackgroundTransparency = 1 })
		end)
		button.Activated:Connect(function()
			selectTab(name)
		end)
		tabButtons[name] = { button = button, bar = bar }
	end

	-- Divider + content
	make("Frame", {
		Name = "Divider",
		Position = UDim2.fromOffset(UI.SidebarWidth, HEADER),
		Size = UDim2.new(0, 1, 1, -(HEADER + PAD)),
		BackgroundColor3 = WHITE,
		BackgroundTransparency = UI.StrokeTransparency,
		BorderSizePixel = 0,
	}, p)
	local content = make("Frame", {
		Name = "Content",
		Position = UDim2.fromOffset(UI.SidebarWidth + PAD, HEADER),
		Size = UDim2.new(1, -(UI.SidebarWidth + 2 * PAD), 1, -(HEADER + FOOTER)),
		BackgroundTransparency = 1,
	}, p) :: Frame
	buildControls(content)
	buildCamera(content)
	buildGraphics(content)

	local reset = make("TextButton", {
		Name = "ResetTab",
		Text = "Reset tab",
		Font = BOLD,
		TextSize = UI.SmallSize,
		TextColor3 = ACCENT,
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -PAD, 1, -12),
		Size = UDim2.fromOffset(110, 30),
		BackgroundColor3 = ACCENT,
		BackgroundTransparency = 0.88,
		BorderSizePixel = 0,
	}, p) :: TextButton
	corner(reset, UI.SmallCorner)
	reset.MouseEnter:Connect(function()
		tween(reset, UI.HoverTime, { BackgroundTransparency = 0.78 })
	end)
	reset.MouseLeave:Connect(function()
		tween(reset, UI.HoverTime, { BackgroundTransparency = 0.88 })
	end)
	reset.Activated:Connect(resetTab)

	selectTab("Controls")
end

local function buildDebugBridge()
	local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
	folder.Name = "NetDebugClient"
	folder.Parent = ReplicatedStorage
	local debug = Instance.new("BindableFunction")
	debug.Name = "SettingsDebug"
	debug.OnInvoke = function(command: unknown, a: unknown, b: unknown): any
		if command == "open" then
			return open
		elseif command == "toggle" then
			setOpen(not open)
			return open
		elseif command == "tab" and type(a) == "string" and pages[a] then
			selectTab(a)
			return currentTab
		elseif command == "keycap" or command == "capture" then
			for _, r in keyRows do
				if r.action == a then
					if command == "capture" then
						startCapture(r)
					end
					return r.keycap.Text
				end
			end
		elseif command == "rebind" and SettingsSchema.isBindable(a) and type(b) == "string" then
			return rebind(a :: Actions.Action, b)
		elseif command == "reset" then
			resetTab()
			return currentTab
		elseif command == "set" and type(a) == "string" and widgets[a] then
			local range = (Config.Settings.Ranges :: any)[a]
			ClientSettings.set(a, if range and type(b) == "number" then SettingsSchema.snap(b, range) else b)
			return ClientSettings.get(a)
		end
		error(
			'SettingsDebug("open"|"toggle"|"tab",name|"keycap",action|"capture",action|"rebind",action,input|"reset"|"set",key,value)'
		)
	end
	debug.Parent = folder
end

function SettingsMenuController:Init() end

function SettingsMenuController:Start()
	build()
	InputController.Changed:Connect(function(action, isDown)
		if action == "Menu" and isDown then
			setOpen(not open)
		end
	end)
	ClientSettings.Changed:Connect(function(key: string, value: any)
		if key == "Bindings" then
			refreshKeycaps()
		elseif widgets[key] then
			widgets[key](value)
		end
	end)
	-- T-042: a slider drag follows the mouse until the button is released.
	UserInputService.InputChanged:Connect(function(input: InputObject)
		local drag = dragging
		local kind = input.UserInputType
		if
			drag
			and (kind == Enum.UserInputType.MouseMovement or kind == Enum.UserInputType.Touch)
			and not InputController:IsInputLocked()
		then
			drag(input.Position.X)
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		local kind = input.UserInputType
		if kind == Enum.UserInputType.MouseButton1 or kind == Enum.UserInputType.Touch then
			dragging = nil
		end
	end)
	local camera = Workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(function()
			local s = scale
			if s and open then
				s.Scale = baseScale()
			end
		end)
	end
	if RunService:IsStudio() then
		buildDebugBridge()
	end
end

return SettingsMenuController
