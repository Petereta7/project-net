--!strict
-- BallPhysicsController (T-135 slice 2): the owner's Ball Physics editor window (human 8:05 PM PST Nov 30). Pure sides:
-- shared/BallPhysicsEdit (sliders -> Tune paths, the demo shot, the flight, the line, Export) and
-- shared/BallPhysicsEditorModel (open / close table, camera views, the stand-in's spot, the demo loop, slider maths,
-- the readout, Reset batches).
--
-- * Access: the hitbox editor's rule, Tune.canEdit(IsStudio, Config.Debug.AllowLiveTuning, isOwner) with the owner
--   from Workspace NetOwnerUserId (T-126), re-decided when it changes (a revoke while open exits). The server checks
--   the same rule on every Net.TuneRequest (TuneService), so the window is only a view. Changes apply to everyone in
--   this server only (LIVE_NOTE); Export gives the text for tools/tune_apply.
-- * Enter / exit: Owner menu > Tools > Ball physics (Toggle). Exit with the same tile / Esc / the "Close" button, the
--   character dying, a replay opening, or the owner being revoked. It never opens while the hitbox editor is open.
--   Enter: the root is anchored (velocity zeroed, re-anchored every frame), controls blocked
--   (InputController:BlockControls "BallPhysics"), menu mode "BallPhysics" (gameplay presses dropped), the camera
--   handed to a free camera (CameraController:SetExternal). Exit puts the root back where it stood and undoes each step.
-- * Stand-in: the owner's own character, moved to BallPhysicsEditorModel.rootFor(mode, yaw) (posed hands at the
--   mode's contact, facing the aim) and held in the phase's pose (BodyAnimator:SetEditorPose, as the hitbox editor).
--   It is placed in its own render step after CharacterController's shift-lock faceCamera (Camera + 1), which would
--   otherwise turn it toward the free camera every frame.
-- * Demo: a local ball loops hold -> fly -> rest along BallPhysicsEdit.flight(demoShot(mode, yaw, pitch, charge)); the
--   predicted line (BallPhysicsEdit.path) and a landing marker are redrawn whenever the aim or a Tune value changes.
--   The Receive demo's served ball flies in during the hold.
-- * Panel (right edge): Spike / Set / Receive; View (Baseline / Behind / Side); Aim: Yaw, Pitch, Power (local, no
--   request); the mode's simple sliders (x default; a drag sends BallPhysicsEdit.changes, merged, at most every
--   Config.BallPhysicsEditor.Flush s); the readout; Advanced shows every path of the mode (BallPhysicsEdit.advanced)
--   with -/+ and a value box; Reset mode; Export.
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.BallPhysicsDebug BindableFunction (command, a, b, c):
--   ("toggle") / ("escape") -> open; ("open") -> open; ("mode", m) -> mode; ("aim", yaw, pitch, power?) -> {yaw, pitch,
--   power}; ("view", v) -> view; ("slider", key, value) -> the changes sent; ("sliders") -> {key = value};
--   ("advanced", on) -> on; ("reset") -> requests sent; ("export") -> text; ("flight") -> {landTime, landPos, events,
--   summary}; ("line") -> {points = n, first, last}; ("demo") -> {phase, ball, pose, root, loop}; ("state") -> {open,
--   mode, anchored, external, menuOpen, controlsBlocked}; ("camera") -> the camera CFrame.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local BallPhysicsEdit = require(ReplicatedStorage.Shared.BallPhysicsEdit)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local BallPhysicsEditorModel = require(ReplicatedStorage.Shared.BallPhysicsEditorModel)
local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local OwnerMenuModel = require(ReplicatedStorage.Shared.OwnerMenuModel)
local ReplayCam = require(ReplicatedStorage.Shared.ReplayCam)
local Tune = require(ReplicatedStorage.Shared.Tune)
local BodyAnimator = require(script.Parent.BodyAnimator)
local CameraController = require(script.Parent.CameraController)
local ChatFocus = require(script.Parent.Parent.ChatFocus)
local HitboxEditorController = require(script.Parent.HitboxEditorController)
local InputController = require(script.Parent.InputController)
local ReplayController = require(script.Parent.ReplayController)

type Mode = BallPhysicsEdit.Mode
type View = BallPhysicsEditorModel.View

local BallPhysicsController = {}

local C = Config.BallPhysicsEditor

-- Debug-tool look and feel (not gameplay values).
local WIDTH = 340
local TOP = 120
local ROW = 22
local FONT = Enum.Font.Code
local BACK = Color3.fromRGB(25, 25, 30)
local ROW_BACK = Color3.fromRGB(40, 40, 48)
local CHANGED_BACK = Color3.fromRGB(90, 70, 25)
local HEADER_BACK = Color3.fromRGB(60, 60, 75)
local SELECTED_BACK = Color3.fromRGB(70, 110, 170)
local TEXT = Color3.fromRGB(235, 235, 235)
local DIM = Color3.fromRGB(170, 170, 170)
local NOTE = Color3.fromRGB(255, 170, 40)
local FILL = Color3.fromRGB(90, 150, 230)
local LINE_COLOR = Color3.fromRGB(255, 220, 60)
local LINE_WIDTH = 0.18
local MARKER_IN = Color3.fromRGB(70, 220, 110)
local MARKER_OUT = Color3.fromRGB(230, 70, 70)
local STAND_IN_STEP = "NetBallPhysicsStandIn"
local EXPECT_FOR = 1 -- s a sent value is trusted over Tune while the server's echo is on its way

local player = Players.LocalPlayer
local allowed = false
local open = false
local injecting = false
local mode: Mode = "Spike"
local view: View = "Baseline"
local yaw = 0
local pitchOf: { [string]: number } = {}
local power = C.DefaultCharge
local showAdvanced = false
local cam: ReplayCam.Cam? = nil
local saved: { root: BasePart, anchored: boolean, cframe: CFrame }? = nil
local loopStart = 0

local flight: BallPhysicsEdit.Flight? = nil
local incoming = nil :: any
local linePoints: { { t: number, pos: Vector3 } } = {}
local dirty = true

local pending: { BallPhysicsEditorModel.Request } = {}
local lastFlush = -math.huge
local expected: { [string]: { v: number, at: number } } = {}
local dragging: { kind: string, key: string, bar: Frame }? = nil

local world: Folder? = nil
local ballPart: Part? = nil
local marker: Part? = nil
local segments: { Part } = {}

local gui: ScreenGui? = nil
local modeButtons: { [string]: TextButton } = {}
local viewButton: TextButton? = nil
local advButton: TextButton? = nil
local readout: TextLabel? = nil
local exportBox: TextBox? = nil
type Bar = { key: string, kind: string, bar: Frame, fill: Frame, value: TextLabel }
local bars: { Bar } = {}
local sliderFrame: Frame? = nil
local advFrame: ScrollingFrame? = nil
type Row = { path: string, frame: Frame, box: TextBox, default: TextLabel }
local rows: { Row } = {}

for _, m in BallPhysicsEdit.MODES do
	pitchOf[m] = (C.DefaultPitch :: any)[m]
end

local function fmt(v: number): string
	return string.format("%.4g", v)
end

local function request(payload: { [string]: any })
	Net.TuneRequest():FireServer(payload)
end

local function isChanged(path: string): boolean
	return Tune.get(path) ~= Tune.default(path)
end

-- What a slider reads: the value just sent, until the server's echo has had time to land.
local function liveGet(path: string): number
	local e = expected[path]
	if e and os.clock() - e.at < EXPECT_FOR then
		return e.v
	end
	return Tune.get(path)
end

local function aliveRoot(): BasePart?
	local character = player.Character
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil
	end
	return root
end

local function make<T>(className: string, props: { [string]: any }, parent: Instance?): T
	local inst = Instance.new(className :: any) :: any
	for k, v in props do
		inst[k] = v
	end
	inst.Parent = parent
	return inst :: T
end

local function button(text: string, size: UDim2, parent: Instance, onClick: () -> ()): TextButton
	local b = make("TextButton", {
		Text = text,
		Size = size,
		Font = FONT,
		TextSize = 14,
		TextColor3 = TEXT,
		BackgroundColor3 = HEADER_BACK,
		BorderSizePixel = 0,
		AutoButtonColor = true,
	}, parent) :: TextButton
	b.Activated:Connect(onClick)
	return b
end

local function text(s: string, size: UDim2, parent: Instance, props: { [string]: any }?): TextLabel
	local l = make("TextLabel", {
		Text = s,
		Size = size,
		Font = FONT,
		TextSize = 12,
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
	}, parent) :: TextLabel
	local la = l :: any
	if props then
		for k, v in props do
			la[k] = v
		end
	end
	return l
end

-- 3D -----------------------------------------------------------------------------------------------------------------

local function worldPart(name: string, shape: Enum.PartType, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Shape = shape
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Material = Enum.Material.Neon
	p.Color = color
	p.Parent = world
	return p
end

local function ensureWorld()
	if world and world.Parent then
		return
	end
	local f = Instance.new("Folder")
	f.Name = "NetBallPhysicsEditor"
	f.Parent = Workspace.CurrentCamera -- local only
	world = f
	segments = {}
	local b = worldPart("DemoBall", Enum.PartType.Ball, Color3.fromRGB(250, 250, 250))
	b.Material = Enum.Material.SmoothPlastic
	b.Size = Vector3.one * Config.Ball.Diameter
	ballPart = b
	local m = worldPart("Landing", Enum.PartType.Cylinder, MARKER_IN)
	m.Size = Vector3.new(0.1, 3, 3)
	m.Transparency = 0.3
	marker = m
end

local function drawLine()
	ensureWorld()
	for i = 1, #linePoints - 1 do
		local a, b = linePoints[i].pos, linePoints[i + 1].pos
		local seg = segments[i]
		if not seg then
			seg = worldPart(`Line{i}`, Enum.PartType.Block, LINE_COLOR)
			segments[i] = seg
		end
		local len = (b - a).Magnitude
		seg.Size = Vector3.new(LINE_WIDTH, LINE_WIDTH, math.max(len, 0.01))
		seg.CFrame = if len > 1e-6 then CFrame.lookAt((a + b) / 2, b) else CFrame.new(a)
		seg.Transparency = 0.15
	end
	for i = math.max(#linePoints, 1), #segments do
		segments[i].Transparency = 1
	end
	local f = flight
	local m = marker
	if f and m then
		local s = BallPhysicsEditorModel.summary(f, BallPhysicsEdit.contact(mode))
		m.Color = if s.inCourt then MARKER_IN else MARKER_OUT
		m.CFrame = CFrame.new(f.landPos.X, 0.06, f.landPos.Z) * CFrame.Angles(0, 0, math.rad(90))
	end
end

local function recompute()
	local shot = BallPhysicsEdit.demoShot(mode, yaw, pitchOf[mode], power)
	local f = BallPhysicsEdit.flight(shot)
	flight = f
	incoming = BallPhysicsEditorModel.incoming(mode)
	linePoints = BallPhysicsEdit.path(f)
	dirty = false
	drawLine()
end

-- Panel ---------------------------------------------------------------------------------------------------------------

local function barValue(b: Bar): number
	if b.kind == "aim" then
		if b.key == "Yaw" then
			return yaw
		elseif b.key == "Pitch" then
			return pitchOf[mode]
		end
		return power
	end
	return BallPhysicsEdit.read(mode, liveGet)[b.key] or 1
end

local function barRange(b: Bar): (number, number)
	if b.kind == "aim" then
		if b.key == "Yaw" then
			return -C.YawRange, C.YawRange
		elseif b.key == "Pitch" then
			return -C.PitchDown, C.PitchUp
		end
		return 0, 1
	end
	local s = BallPhysicsEdit.slider(mode, b.key)
	if s then
		return s.min, s.max
	end
	return 0, 1
end

local function refresh()
	for _, b in bars do
		local v = barValue(b)
		local lo, hi = barRange(b)
		b.fill.Size = UDim2.fromScale(BallPhysicsEditorModel.fraction(v, lo, hi), 1)
		if b.kind == "aim" then
			b.value.Text = if b.key == "Power"
				then string.format("%d%%", math.round(v * 100))
				else `{math.round(v)}°`
		else
			b.value.Text = BallPhysicsEditorModel.sliderText(v)
		end
	end
	for _, row in rows do
		local value = Tune.get(row.path)
		local default = Tune.default(row.path) :: number
		local changed = value ~= default
		if not row.box:IsFocused() then
			row.box.Text = fmt(value)
		end
		row.default.Text = if changed then `({fmt(default)})` else ""
		row.frame.BackgroundColor3 = if changed then CHANGED_BACK else ROW_BACK
	end
	for name, b in modeButtons do
		b.BackgroundColor3 = if name == mode then SELECTED_BACK else HEADER_BACK
	end
	if viewButton then
		viewButton.Text = `View: {view}`
	end
	if advButton then
		advButton.Text = if showAdvanced then "Advanced: on" else "Advanced: off"
		advButton.BackgroundColor3 = if showAdvanced then SELECTED_BACK else HEADER_BACK
	end
	if advFrame then
		advFrame.Visible = showAdvanced
	end
	local f = flight
	if readout and f then
		readout.Text = BallPhysicsEditorModel.summary(f, BallPhysicsEdit.contact(mode)).text
	end
	if exportBox and exportBox.Visible then
		local lines = BallPhysicsEdit.exportText(Tune.exportLines())
		exportBox.Text = if #lines > 0 then table.concat(lines, "\n") else "-- no ball physics overrides"
	end
end

local function flush(force: boolean?)
	if #pending == 0 then
		return
	end
	local now = os.clock()
	if force or now - lastFlush >= C.Flush then
		for _, r in pending do
			expected[r.path] = { v = r.value, at = now }
			request({ path = r.path, value = r.value })
		end
		pending = {}
		lastFlush = now
	end
end

local function setSlider(key: string, value: number): { BallPhysicsEdit.Change }
	local changes = BallPhysicsEdit.changes(mode, key, value, liveGet)
	pending = BallPhysicsEditorModel.merge(pending, changes)
	-- the slider reads its new value at once (the server's echo follows)
	local now = os.clock()
	for _, c in changes do
		expected[c.path] = { v = c.value, at = now }
	end
	return changes
end

local function setAim(key: string, value: number)
	if value ~= value then
		return
	end
	if key == "Yaw" then
		yaw = math.clamp(value, -C.YawRange, C.YawRange)
	elseif key == "Pitch" then
		pitchOf[mode] = math.clamp(value, -C.PitchDown, C.PitchUp)
	elseif key == "Power" then
		power = math.clamp(value, 0, 1)
	end
	dirty = true
end

local function barAt(b: Bar, x: number)
	local abs = b.bar.AbsolutePosition.X
	local w = b.bar.AbsoluteSize.X
	local frac = if w > 0 then (x - abs) / w else 0
	local lo, hi = barRange(b)
	local v = BallPhysicsEditorModel.valueAt(frac, lo, hi)
	if b.kind == "aim" then
		setAim(b.key, v)
	else
		setSlider(b.key, v)
	end
	refresh()
end

local function buildBar(
	parent: Instance,
	order: number,
	kind: string,
	key: string,
	label: string,
	hint: string?
)
	local frame = make("Frame", {
		Size = UDim2.new(1, 0, 0, if hint then ROW + 14 else ROW),
		BackgroundColor3 = ROW_BACK,
		BorderSizePixel = 0,
		LayoutOrder = order,
	}, parent) :: Frame
	text(" " .. label, UDim2.fromOffset(120, ROW), frame, { TextColor3 = TEXT, TextSize = 13 })
	if hint then
		text(
			" " .. hint,
			UDim2.new(1, 0, 0, 14),
			frame,
			{ Position = UDim2.fromOffset(0, ROW - 2), TextSize = 11 }
		)
	end
	local bar = make("Frame", {
		Position = UDim2.fromOffset(122, 6),
		Size = UDim2.new(1, -190, 0, ROW - 12),
		BackgroundColor3 = BACK,
		BorderSizePixel = 0,
		Active = true,
	}, frame) :: Frame
	local fill = make("Frame", {
		Size = UDim2.fromScale(0.5, 1),
		BackgroundColor3 = FILL,
		BorderSizePixel = 0,
	}, bar) :: Frame
	local value = text("", UDim2.fromOffset(62, ROW), frame, {
		Position = UDim2.new(1, -64, 0, 0),
		TextColor3 = TEXT,
		TextXAlignment = Enum.TextXAlignment.Right,
	})
	local b: Bar = { key = key, kind = kind, bar = bar, fill = fill, value = value }
	bar.InputBegan:Connect(function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = { kind = kind, key = key, bar = bar }
			barAt(b, input.Position.X)
		end
	end)
	table.insert(bars, b)
	return b
end

local function buildRow(path: string, parent: Instance, order: number)
	local entry = nil
	for _, e in BallPhysicsEdit.advanced(mode) do
		if e.path == path then
			entry = e
		end
	end
	if not entry then
		return
	end
	local frame = make("Frame", {
		Size = UDim2.new(1, -8, 0, ROW),
		BackgroundColor3 = ROW_BACK,
		BorderSizePixel = 0,
		LayoutOrder = order,
	}, parent) :: Frame
	make("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		SortOrder = Enum.SortOrder.LayoutOrder,
		VerticalAlignment = Enum.VerticalAlignment.Center,
		Padding = UDim.new(0, 2),
	}, frame)
	text(" " .. path, UDim2.new(1, -184, 1, 0), frame, {
		TextColor3 = TEXT,
		TextTruncate = Enum.TextTruncate.AtEnd,
		LayoutOrder = 1,
	})
	local step = entry.step
	local function nudge(dir: number)
		local v = Tune.get(path) + dir * step
		request({ path = path, value = math.round(v * 1e6) / 1e6 })
	end
	button("-", UDim2.fromOffset(22, ROW - 2), frame, function()
		nudge(-1)
	end).LayoutOrder = 2
	local box = make("TextBox", {
		Size = UDim2.fromOffset(56, ROW - 2),
		Font = FONT,
		TextSize = 13,
		TextColor3 = TEXT,
		BackgroundColor3 = BACK,
		BorderSizePixel = 0,
		ClearTextOnFocus = false,
		LayoutOrder = 3,
	}, frame) :: TextBox
	box.FocusLost:Connect(function(enterPressed: boolean)
		local n = tonumber(box.Text)
		if enterPressed and n then
			request({ path = path, value = n })
		end
		box.Text = fmt(Tune.get(path))
	end)
	button("+", UDim2.fromOffset(22, ROW - 2), frame, function()
		nudge(1)
	end).LayoutOrder = 4
	local default =
		text("", UDim2.fromOffset(70, ROW), frame, { TextXAlignment = Enum.TextXAlignment.Center })
	default.LayoutOrder = 5
	table.insert(rows, { path = path, frame = frame, box = box, default = default })
end

local function rebuildMode()
	for i = #bars, 1, -1 do
		if bars[i].kind == "slider" then
			(bars[i].bar.Parent :: Instance):Destroy()
			table.remove(bars, i)
		end
	end
	for _, row in rows do
		row.frame:Destroy()
	end
	table.clear(rows)
	local sf = sliderFrame
	if sf then
		for i, s in BallPhysicsEdit.sliders(mode) do
			buildBar(sf, i, "slider", s.key, s.label, s.hint)
		end
	end
	local af = advFrame
	if af then
		for i, e in BallPhysicsEdit.advanced(mode) do
			buildRow(e.path, af, i)
		end
	end
	refresh()
end

local function resetMode(): number
	local batches =
		BallPhysicsEditorModel.resetBatches(BallPhysicsEdit.resetPaths(mode), isChanged, C.ResetBatch)
	local n = 0
	for i, batch in batches do
		n += #batch
		if i == 1 then
			for _, r in batch do
				request(r)
			end
		else
			task.delay(i - 1, function()
				for _, r in batch do
					request(r)
				end
			end)
		end
	end
	return n
end

local function showExport(): string
	local lines = BallPhysicsEdit.exportText(Tune.exportLines())
	local t = if #lines > 0 then table.concat(lines, "\n") else "-- no ball physics overrides"
	print("[NET] Ball physics export:\n" .. t)
	local box = exportBox :: TextBox
	box.Text = t
	box.Visible = true
	return t
end

local enter: () -> ()
local handle: (event: any) -> ()

local function placeStandIn()
	local s = saved
	if s and s.root.Parent then
		local want = BallPhysicsEditorModel.rootFor(mode, yaw)
		if not s.root.Anchored then
			s.root.Anchored = true
		end
		if s.root.CFrame ~= want then
			s.root.CFrame = want
		end
	end
end

local function setMode(m: Mode)
	mode = m
	dirty = true
	loopStart = os.clock()
	if cam then
		cam = BallPhysicsEditorModel.cameraFor(mode, view, C.CameraSpeed)
	end
	rebuildMode()
end

local function setView(v: View)
	view = v
	if cam then
		cam = BallPhysicsEditorModel.cameraFor(mode, view, C.CameraSpeed)
	end
	refresh()
end

local function build(): ScreenGui
	local screen = make("ScreenGui", {
		Name = "NetBallPhysicsEditor",
		ResetOnSpawn = false,
		DisplayOrder = 11,
		Enabled = false,
	}, player:WaitForChild("PlayerGui")) :: ScreenGui
	local root = make("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, TOP),
		Size = UDim2.fromOffset(WIDTH, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = BACK,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
	}, screen) :: Frame
	make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 3) }, root)
	local head = make("Frame", {
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundColor3 = HEADER_BACK,
		BorderSizePixel = 0,
		LayoutOrder = 1,
	}, root) :: Frame
	text(" Ball physics (Esc to exit)", UDim2.new(1, -60, 1, 0), head, { TextColor3 = TEXT, TextSize = 15 })
	button("Close", UDim2.new(0, 56, 1, -2), head, function()
		handle("toggle")
	end).Position =
		UDim2.new(1, -57, 0, 1)
	text(" " .. BallPhysicsEditorModel.LIVE_NOTE, UDim2.new(1, 0, 0, 28), root, {
		TextColor3 = NOTE,
		TextSize = 11,
		TextWrapped = true,
		LayoutOrder = 2,
	})
	text(" RMB look · WASD fly · E/Q up/down · Shift fast · wheel speed", UDim2.new(1, 0, 0, 16), root, {
		TextSize = 11,
		LayoutOrder = 3,
	})
	local modes = make(
		"Frame",
		{ Size = UDim2.new(1, 0, 0, ROW + 2), BackgroundTransparency = 1, LayoutOrder = 4 },
		root
	) :: Frame
	for i, m in BallPhysicsEdit.MODES do
		local b = button(m, UDim2.new(1 / 3, -2, 1, -2), modes, function()
			setMode(m :: Mode)
		end)
		b.Position = UDim2.new((i - 1) / 3, 1, 0, 1)
		modeButtons[m] = b
	end
	local tools = make(
		"Frame",
		{ Size = UDim2.new(1, 0, 0, ROW + 2), BackgroundTransparency = 1, LayoutOrder = 5 },
		root
	) :: Frame
	local vb = button("View: Baseline", UDim2.new(0.5, -2, 1, -2), tools, function()
		setView(BallPhysicsEditorModel.nextView(view))
	end)
	vb.Position = UDim2.fromOffset(0, 1)
	viewButton = vb
	local ab = button("Advanced: off", UDim2.new(0.5, -2, 1, -2), tools, function()
		showAdvanced = not showAdvanced
		refresh()
	end)
	ab.Position = UDim2.new(0.5, 2, 0, 1)
	advButton = ab
	text(
		" AIM (the demo player's look)",
		UDim2.new(1, 0, 0, 16),
		root,
		{ TextColor3 = TEXT, LayoutOrder = 6 }
	)
	local aim = make("Frame", {
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 7,
	}, root) :: Frame
	make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1) }, aim)
	buildBar(aim, 1, "aim", "Yaw", "Left / right")
	buildBar(aim, 2, "aim", "Pitch", "Up / down")
	buildBar(aim, 3, "aim", "Power", "Power")
	text(" BALL (x the normal value)", UDim2.new(1, 0, 0, 16), root, { TextColor3 = TEXT, LayoutOrder = 8 })
	local sf = make("Frame", {
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 9,
	}, root) :: Frame
	make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1) }, sf)
	sliderFrame = sf
	readout = text("", UDim2.new(1, 0, 0, 32), root, {
		TextColor3 = TEXT,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		LayoutOrder = 10,
	})
	local footer = make(
		"Frame",
		{ Size = UDim2.new(1, 0, 0, 26), BackgroundTransparency = 1, LayoutOrder = 11 },
		root
	) :: Frame
	button("Reset mode", UDim2.new(0.5, -2, 1, -2), footer, function()
		resetMode()
	end).Position =
		UDim2.fromOffset(0, 1)
	button("Export", UDim2.new(0.5, -2, 1, -2), footer, function()
		local box = exportBox
		if box and box.Visible then
			box.Visible = false -- a second click hides it
		else
			showExport()
		end
	end).Position =
		UDim2.new(0.5, 2, 0, 1)
	local af = make("ScrollingFrame", {
		Size = UDim2.new(1, 0, 0, 220),
		CanvasSize = UDim2.fromScale(0, 0),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Visible = false,
		LayoutOrder = 12,
	}, root) :: ScrollingFrame
	make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1) }, af)
	advFrame = af
	exportBox = make("TextBox", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -(WIDTH + 20), 0, TOP),
		Size = UDim2.fromOffset(420, 160),
		Font = FONT,
		TextSize = 13,
		TextColor3 = TEXT,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		BackgroundColor3 = BACK,
		BorderSizePixel = 0,
		MultiLine = true,
		ClearTextOnFocus = false,
		TextEditable = false,
		Visible = false,
	}, screen) :: TextBox
	rebuildMode()
	return screen
end

-- Per frame -----------------------------------------------------------------------------------------------------------

local function demoStep()
	if dirty then
		recompute()
		refresh()
	end
	placeStandIn()
	local f = flight
	local b = ballPart
	if f and b then
		local d = BallPhysicsEditorModel.demoAt(mode, f, os.clock() - loopStart, incoming)
		b.CFrame = CFrame.new(d.pos)
		local pose = BallPhysicsEditorModel.poseFor(mode, d.phase)
		if BodyAnimator:GetEditorPose() ~= pose then
			BodyAnimator:SetEditorPose(pose)
		end
	end
	flush()
end

local function cameraStep(camera: Camera, dt: number)
	local c = cam
	if not c then
		return
	end
	demoStep()
	local realInput = not InputController:IsInputLocked() and not ChatFocus.typing()
	local looking = realInput and UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2)
	UserInputService.MouseBehavior = if looking
		then Enum.MouseBehavior.LockCurrentPosition
		else Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = not looking
	if realInput then
		if looking then
			local delta = UserInputService:GetMouseDelta()
			ReplayCam.look(c, delta.X, delta.Y)
		end
		local function axis(pos: Enum.KeyCode, neg: Enum.KeyCode): number
			return (if UserInputService:IsKeyDown(pos) then 1 else 0)
				- (if UserInputService:IsKeyDown(neg) then 1 else 0)
		end
		local move = Vector3.new(
			axis(Enum.KeyCode.D, Enum.KeyCode.A),
			axis(Enum.KeyCode.E, Enum.KeyCode.Q),
			axis(Enum.KeyCode.W, Enum.KeyCode.S)
		)
		ReplayCam.step(
			c,
			move,
			dt,
			ReplayCam.multiplier(UserInputService:IsKeyDown(Enum.KeyCode.LeftShift), false)
		)
	end
	camera.CFrame = ReplayCam.cframe(c)
	camera.Focus = CFrame.new(c.pos + camera.CFrame.LookVector * 10)
end

enter = function()
	local root = aliveRoot()
	if not root then
		return
	end
	gui = gui or build()
	ensureWorld()
	saved = { root = root, anchored = root.Anchored, cframe = root.CFrame }
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	root.Anchored = true
	InputController:BlockControls("BallPhysics", true)
	InputController:SetMenuOpen(true, "BallPhysics")
	cam = BallPhysicsEditorModel.cameraFor(mode, view, C.CameraSpeed)
	CameraController:SetExternal(cameraStep)
	-- after CharacterController's shift-lock faceCamera (Camera + 1), which would turn the stand-in to the camera
	RunService:BindToRenderStep(
		STAND_IN_STEP,
		Enum.RenderPriority.Camera.Value + 2,
		PerfProbe.wrap("BallPhysicsController.placeStandIn", placeStandIn)
	)
	open = true
	dirty = true
	loopStart = os.clock()
	local screen = gui :: ScreenGui
	screen.Enabled = true
	local w = world
	if w then
		w.Parent = Workspace.CurrentCamera
	end
	refresh()
	print(`[NET] Ball physics editor open ({mode})`)
end

local function exit(why: string)
	open = false
	dragging = nil
	flush(true)
	local s = saved
	saved = nil
	if s and s.root.Parent then
		s.root.CFrame = s.cframe
		s.root.Anchored = s.anchored
	end
	RunService:UnbindFromRenderStep(STAND_IN_STEP)
	BodyAnimator:SetEditorPose(nil)
	CameraController:SetExternal(nil)
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true
	InputController:SetMenuOpen(false, "BallPhysics")
	InputController:BlockControls("BallPhysics", false)
	cam = nil
	if gui then
		gui.Enabled = false
	end
	if exportBox then
		exportBox.Visible = false
	end
	if world then
		(world :: Folder).Parent = nil
	end
	print(`[NET] Ball physics editor closed ({why})`)
end

handle = function(event: any)
	local root = aliveRoot()
	local decision = BallPhysicsEditorModel.decide(open, event, {
		canEdit = allowed,
		alive = root ~= nil,
		inReplay = ReplayController:GetState() ~= "closed",
		locked = InputController:IsInputLocked(),
		injected = injecting,
		otherOpen = HitboxEditorController:IsOpen(),
	})
	if decision == "enter" then
		enter()
	elseif decision == "exit" then
		exit(event)
	end
end

local function bridge()
	if not RunService:IsStudio() then
		return
	end
	local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
	folder.Name = "NetDebugClient"
	folder.Parent = ReplicatedStorage
	local fn = Instance.new("BindableFunction")
	fn.Name = "BallPhysicsDebug"
	fn.OnInvoke = function(command: unknown, a: unknown, b: unknown, c: unknown): any
		if command == "toggle" or command == "escape" then
			injecting = true
			local ok, err = pcall(function()
				handle(command)
			end)
			injecting = false
			if not ok then
				error(err)
			end
			return open
		elseif command == "open" then
			return open
		elseif command == "mode" and (a == "Spike" or a == "Set" or a == "Receive") then
			setMode(a :: Mode)
			return mode
		elseif command == "aim" then
			if type(a) == "number" then
				setAim("Yaw", a)
			end
			if type(b) == "number" then
				setAim("Pitch", b)
			end
			if type(c) == "number" then
				setAim("Power", c)
			end
			refresh()
			return { yaw = yaw, pitch = pitchOf[mode], power = power }
		elseif command == "view" and (a == "Baseline" or a == "Behind" or a == "Side") then
			setView(a :: View)
			return view
		elseif command == "slider" and type(a) == "string" and type(b) == "number" then
			local changes = setSlider(a, b)
			flush(true)
			return changes
		elseif command == "sliders" then
			return BallPhysicsEdit.read(mode, liveGet)
		elseif command == "advanced" and type(a) == "boolean" then
			showAdvanced = a
			refresh()
			return showAdvanced
		elseif command == "reset" then
			return resetMode()
		elseif command == "export" then
			return if gui
				then showExport()
				else table.concat(BallPhysicsEdit.exportText(Tune.exportLines()), "\n")
		elseif command == "flight" then
			if dirty or not flight then
				recompute()
			end
			local f = flight :: BallPhysicsEdit.Flight
			return {
				landTime = f.landTime,
				landPos = f.landPos,
				events = f.events,
				summary = BallPhysicsEditorModel.summary(f, BallPhysicsEdit.contact(mode)).text,
			}
		elseif command == "line" then
			local visible = 0
			for _, s in segments do
				if s.Transparency < 1 then
					visible += 1
				end
			end
			return {
				points = #linePoints,
				segments = visible,
				first = if linePoints[1] then linePoints[1].pos else nil,
				last = if #linePoints > 0 then linePoints[#linePoints].pos else nil,
				marker = if marker then (marker :: Part).Position else nil,
			}
		elseif command == "demo" then
			local f = flight
			local d = if f
				then BallPhysicsEditorModel.demoAt(mode, f, os.clock() - loopStart, incoming)
				else nil
			local root = aliveRoot()
			return {
				phase = if d then d.phase else nil,
				ball = if ballPart then (ballPart :: Part).Position else nil,
				pose = BodyAnimator:GetEditorPose(),
				root = if root then root.CFrame else nil,
				want = BallPhysicsEditorModel.rootFor(mode, yaw),
				loop = if d then d.loop else nil,
			}
		elseif command == "state" then
			local root = aliveRoot()
			return {
				open = open,
				mode = mode,
				view = view,
				anchored = if root then root.Anchored else nil,
				external = cam ~= nil,
				menuOpen = InputController:IsMenuOpen(),
				guiEnabled = if gui then gui.Enabled else false,
				world = world ~= nil and world.Parent ~= nil,
			}
		elseif command == "camera" then
			return Workspace.CurrentCamera.CFrame
		end
		error(
			'BallPhysicsDebug("toggle" | "escape" | "open" | "mode", m | "aim", yaw, pitch, power | "view", v | "slider", key, value | "sliders" | "advanced", on | "reset" | "export" | "flight" | "line" | "demo" | "state" | "camera")'
		)
	end
	fn.Parent = folder
end

function BallPhysicsController:IsOpen(): boolean
	return open
end

-- The owner menu's Tools > Ball physics. Returns false when this player can't edit (Tune.canEdit) or another camera
-- tool is open.
function BallPhysicsController:Toggle(): boolean
	if not allowed then
		return false
	end
	if not open and HitboxEditorController:IsOpen() then
		return false
	end
	handle("toggle")
	return true
end

function BallPhysicsController:Init() end

function BallPhysicsController:Start()
	Tune.Changed:Connect(function()
		dirty = true
		if open then
			refresh()
		end
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject)
		if input.KeyCode == Enum.KeyCode.Escape and open and not ChatFocus.typing() then
			handle("escape")
		end
	end)
	UserInputService.InputChanged:Connect(function(input: InputObject, gameProcessed: boolean)
		local d = dragging
		if d and input.UserInputType == Enum.UserInputType.MouseMovement then
			for _, b in bars do
				if b.bar == d.bar then
					barAt(b, input.Position.X)
				end
			end
			return
		end
		local c = cam
		if
			c
			and not gameProcessed
			and input.UserInputType == Enum.UserInputType.MouseWheel
			and not InputController:IsInputLocked()
		then
			ReplayCam.wheel(c, input.Position.Z)
		end
	end)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if dragging and input.UserInputType == Enum.UserInputType.MouseButton1 then
			dragging = nil
			flush(true)
		end
	end)
	player.CharacterRemoving:Connect(function()
		if open then
			handle("died")
		end
	end)
	local function watch(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") then
			humanoid.Died:Connect(function()
				if open then
					handle("died")
				end
			end)
		end
	end
	player.CharacterAdded:Connect(watch)
	if player.Character then
		task.spawn(watch, player.Character)
	end
	RunService.Heartbeat:Connect(PerfProbe.wrap("BallPhysicsController.heartbeat", function()
		if open and ReplayController:GetState() ~= "closed" then
			handle("replay")
		end
	end))

	local bridged = false
	local function decideAccess()
		local isOwner =
			OwnerMenuModel.isOwner(player.UserId, Workspace:GetAttribute(OwnerMenuModel.OWNER_ATTRIBUTE))
		allowed = Tune.canEdit(RunService:IsStudio(), Config.Debug.AllowLiveTuning, isOwner)
		if allowed and not bridged then
			bridged = true
			bridge()
		elseif not allowed and open then
			handle("revoked")
		end
	end
	Workspace:GetAttributeChangedSignal(OwnerMenuModel.OWNER_ATTRIBUTE):Connect(decideAccess)
	decideAccess()
end

return BallPhysicsController
