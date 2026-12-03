--!strict
-- BallPhysicsController (T-135 slice 2): the owner's Ball Physics editor window (human 8:05 PM PST Nov 30). Pure sides:
-- shared/BallPhysicsEdit (sliders -> Tune paths, the demo shot, the flight, the line, Export) and
-- shared/BallPhysicsEditorModel (open / close table, camera views, the stand-in's spot, the demo loop, slider maths,
-- the readout, Reset mode's requests).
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
-- * Requests (R-183, human 6:40 PM PST Dec 1: "reset to default stops working ... after a few times"): every TuneRequest
--   goes through shared/TuneSync (merged per path, at most Config.TuneSync.ClientRate / s, each answered by the server;
--   a "rate" refusal is re-sent, other refusals show in the readout; "syncing..." until everything is answered).
--   Sliders / lines read liveGet: the drag queue, else the value TuneSync is sending, else the server's echo (no timer).
--   Reset mode resets what the echo shows changed plus anything on its way, after dropping the drag queue's values.
-- * Handles (T-143 slice 2, human 11:10 AM PST Dec 1: "drag the ball as well and adjust the physics that way"): four
--   spheres in the 3D view (BallPhysicsEditorModel.handles): the ball at the contact (aim: BallPhysicsEdit.aimFromDrag,
--   no Tune change), the landing (solveLanding: yaw + Speed / Distance), the peak (solvePeakAndLanding), the time mark
--   (solveTime: the global ball speed, T-150). Hover highlights; a left drag maps the mouse ray to a
--   target (dragTarget) and solves at most every DragSolveEvery s, the line follows the solve; the values go through
--   the same merged / throttled TuneRequest path as the sliders, and once more on release. Ctrl+Z undoes the last drag
--   (values + demo aim; UndoDepth deep). The simple panel = handles hint, mode / view, readout ("max" when a drag is
--   out of reach), Reset / Export; the aim bars and BALL sliders show with Advanced (sections). Real mouse / keys do
--   nothing under the input lock; the bridge drives drags by world point.
-- * Look height (T-146, human 5:55 PM PST Dec 1): the simple panel always shows a "Look height" bar (the demo look's
--   pitch, -PitchDown..PitchUp, the same value as the white-ball handle and Advanced's Pitch bar), Down / Straight / Up
--   (Config LookPresets) and "Reset to default" (the mode's DefaultPitch). setLook only writes the demo aim: never a
--   Tune path, never a request.
-- * One ball speed (T-150, human 6:40 PM PST Dec 1: "the speed of the ball should be the same across receive, spike and
--   set"): the simple panel always shows "Ball speed" (Ball.TimeScale, BallPhysicsEdit's global BallSpeed slider:
--   affects Spike, Set and Receive) + "Reset ball speed"; Reset mode leaves it. The orange timing handle drives it
--   (solveTime). Each touch's own launch slider is Power (landing handle); the Advanced aim bar "Power" (the demo
--   charge) is labelled "Charge". Receive's Arc slider sets the Arc only (T-155 one ball: a higher arc flies longer;
--   T-150 held the time with the Receive's own Drop, gone with per-touch gravity). "Show other looks" draws the same shot at each Config CompareLooks pitch as a faint
--   line with its own small landing disc (IN / OUT tint) beside the main one (BallPhysicsEditorModel.compareFlights,
--   under the same live layer as the main line). The readout's first line is the look (lookText).
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.BallPhysicsDebug BindableFunction (command, a, b, c):
--   ("toggle") / ("escape") -> open; ("open") -> open; ("mode", m) -> mode; ("aim", yaw, pitch, power?) -> {yaw, pitch,
--   power}; ("view", v) -> view; ("slider", key, value) -> the changes sent; ("sliders") -> {key = value};
--   ("advanced", on) -> on; ("reset") -> requests sent; ("export") -> text; ("flight") -> {landTime, landPos, events,
--   summary}; ("line") -> {points = n, first, last}; ("demo") -> {phase, ball, pose, root, loop}; ("state") -> {open,
--   mode, anchored, external, menuOpen, controlsBlocked}; ("camera") -> the camera CFrame; ("handles") -> {name = pos};
--   ("pick", point) -> the handle a camera ray through `point` picks; ("drag", handle, point, release?) -> one drag
--   step (ray from the camera through `point`, solved now; released unless release == false) -> {reached, values, yaw,
--   pitch, landPos, landTime, apex, undo}; ("undo") -> {requests, depth, yaw, pitch}; T-146: ("look", pitch | "Down" |
--   "Straight" | "Up" | "default") -> {pitch, sent (TuneRequests sent by it), text}; ("compare", on) -> {on, lines =
--   {pitch, landPos, inCourt, points, segments, disc, discColor}}; R-183: ("sync") -> {busy, queued, pending,
--   retries, lastRefusal, sent}; T-150: ("speedreset") -> requests sent (0 / 1).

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
local TuneSync = require(ReplicatedStorage.Shared.TuneSync)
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
local COMPARE_COLOR = Color3.fromRGB(190, 200, 255) -- T-146: the "other looks" lines
local COMPARE_WIDTH = 0.1
local COMPARE_LINE_ALPHA = 0.55 -- transparency: faint beside the main line (0.15)
local COMPARE_DISC = 1.6 -- studs: the other looks' landing discs (the main marker is 3)
local STAND_IN_STEP = "NetBallPhysicsStandIn"
local HANDLE_COLOR: { [string]: Color3 } = {
	ball = Color3.fromRGB(255, 255, 255),
	landing = Color3.fromRGB(70, 220, 110),
	peak = Color3.fromRGB(90, 170, 255),
	time = Color3.fromRGB(255, 140, 60),
}
local HANDLE_HOVER = Color3.fromRGB(255, 80, 220)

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
-- hold (T-150): the Receive Arc bar's flight time at the press (solveArc keeps it through the drag)
local dragging: { kind: string, key: string, bar: Frame, hold: number? }? = nil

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
-- T-143 slice 2: the handles (one table, so the controller stays far under the 200-local limit)
type HandleDrag = {
	name: BallPhysicsEditorModel.HandleName,
	mode: Mode,
	flight: BallPhysicsEdit.Flight, -- the flight and line when the drag began (the time handle reads them)
	line: { { t: number, pos: Vector3 } },
	shot: BallPhysicsEdit.Shot, -- the demo aim before the drag (undo)
	before: { [string]: number }, -- every slider path of the mode before the drag (undo keeps the changed ones)
	target: BallPhysicsEditorModel.Target?,
	solved: boolean, -- the last target has been solved
	lastSolve: number,
}
local H = {
	parts = {} :: { [string]: Part },
	hover = nil :: BallPhysicsEditorModel.HandleName?,
	drag = nil :: HandleDrag?,
	undo = {} :: { BallPhysicsEditorModel.UndoEntry },
	reached = true,
	sections = {} :: { [string]: { GuiObject } }, -- "aim" / "sliders": the frames Advanced shows / hides
	-- T-146
	sent = 0, -- TuneRequests sent so far (the bridge's look rows: a look change sends none)
	sync = TuneSync.new(), -- R-183: every request goes through it (paced, answered, re-sent on a rate refusal)
	pumpScheduled = false,
	compare = false, -- "Show other looks"
	compareButton = nil :: TextButton?,
	compareLines = {} :: { BallPhysicsEditorModel.CompareLine },
	compareParts = {} :: { { segs: { Part }, disc: Part } },
}

for _, m in BallPhysicsEdit.MODES do
	pitchOf[m] = (C.DefaultPitch :: any)[m]
end

local function fmt(v: number): string
	return string.format("%.4g", v)
end

local function sendRequest(payload: { [string]: any })
	Net.TuneRequest():FireServer(payload)
end

-- R-183: send what TuneSync's windows allow now; if some is left, come back when it can go.
local function pumpSync()
	local now = os.clock()
	TuneSync.pump(H.sync, now, sendRequest)
	local wait = TuneSync.nextPumpIn(H.sync, now)
	if wait and not H.pumpScheduled then
		H.pumpScheduled = true
		task.delay(math.max(wait, 1 / 60), function()
			H.pumpScheduled = false
			pumpSync()
		end)
	end
end

local function request(payload: { [string]: any })
	H.sent += 1
	TuneSync.put(H.sync, payload)
	pumpSync()
end

-- The server's echo (Tune is only ever what TuneState sent).
local function isChanged(path: string): boolean
	return Tune.get(path) ~= Tune.default(path)
end

local function queuedValue(path: string): number?
	for _, r in pending do
		if r.path == path then
			return r.value
		end
	end
	return nil
end

-- A value for `path` is waiting in the drag queue, or queued / in flight in TuneSync (R-183).
local function onItsWay(path: string): boolean
	return queuedValue(path) ~= nil or TuneSync.pendingOf(H.sync, path) ~= nil
end

-- What a slider reads (R-183): the drag queue's value, else the one TuneSync is sending (a reset reads the default),
-- else the server's echo. No timer: a value counts until the server has answered it.
local function liveGet(path: string): number
	local q = queuedValue(path)
	if q then
		return q
	end
	local kind, v = TuneSync.pendingOf(H.sync, path)
	if kind == "value" then
		return v :: number
	elseif kind == "reset" then
		return Tune.default(path) :: number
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
	H.compareParts = {}
	local b = worldPart("DemoBall", Enum.PartType.Ball, Color3.fromRGB(250, 250, 250))
	b.Material = Enum.Material.SmoothPlastic
	b.Size = Vector3.one * Config.Ball.Diameter
	ballPart = b
	local m = worldPart("Landing", Enum.PartType.Cylinder, MARKER_IN)
	m.Size = Vector3.new(0.1, 3, 3)
	m.Transparency = 0.3
	marker = m
	H.parts = {}
	for _, name in BallPhysicsEditorModel.HANDLES do
		local h = worldPart(`Handle_{name}`, Enum.PartType.Ball, HANDLE_COLOR[name])
		h.Size = Vector3.one * C.HandleSize
		h.Transparency = 0.35
		H.parts[name] = h
	end
end

-- One drawn polyline: segs[i] spans points i .. i + 1 (made on first use), the rest hidden.
local function drawPath(
	segs: { Part },
	points: { { t: number, pos: Vector3 } },
	name: string,
	color: Color3,
	width: number,
	alpha: number
)
	for i = 1, #points - 1 do
		local a, b = points[i].pos, points[i + 1].pos
		local seg = segs[i]
		if not seg then
			seg = worldPart(`{name}{i}`, Enum.PartType.Block, color)
			segs[i] = seg
		end
		local len = (b - a).Magnitude
		seg.Size = Vector3.new(width, width, math.max(len, 0.01))
		seg.CFrame = if len > 1e-6 then CFrame.lookAt((a + b) / 2, b) else CFrame.new(a)
		seg.Transparency = alpha
	end
	for i = math.max(#points, 1), #segs do
		segs[i].Transparency = 1
	end
end

local function discAt(p: Part, landPos: Vector3, inCourt: boolean)
	p.Color = if inCourt then MARKER_IN else MARKER_OUT
	p.CFrame = CFrame.new(landPos.X, 0.06, landPos.Z) * CFrame.Angles(0, 0, math.rad(90))
end

local function drawLine()
	ensureWorld()
	drawPath(segments, linePoints, "Line", LINE_COLOR, LINE_WIDTH, 0.15)
	local f = flight
	local m = marker
	if f and m then
		discAt(m, f.landPos, BallPhysicsEditorModel.summary(f, BallPhysicsEdit.contact(mode)).inCourt)
	end
end

-- T-146: the "other looks" (H.compareLines), each a faint line + a small landing disc; hidden when off.
local function drawCompare()
	ensureWorld()
	for i, cl in H.compareLines do
		local set = H.compareParts[i]
		if not set then
			local disc = worldPart(`CompareLanding{i}`, Enum.PartType.Cylinder, MARKER_IN)
			disc.Size = Vector3.new(0.08, COMPARE_DISC, COMPARE_DISC)
			set = { segs = {}, disc = disc }
			H.compareParts[i] = set
		end
		drawPath(
			set.segs,
			BallPhysicsEdit.path(cl.flight),
			`Compare{i}_`,
			COMPARE_COLOR,
			COMPARE_WIDTH,
			COMPARE_LINE_ALPHA
		)
		set.disc.Transparency = 0.4
		discAt(set.disc, cl.flight.landPos, cl.inCourt)
	end
	for i = #H.compareLines + 1, #H.compareParts do
		local set = H.compareParts[i]
		drawPath(set.segs, {}, "", COMPARE_COLOR, COMPARE_WIDTH, 1)
		set.disc.Transparency = 1
	end
end

-- The values sent but not yet echoed (liveGet's), as a Tune.withOverrides layer, so the line, the solves and the
-- readout agree with the sliders while the echo is on its way.
local function liveLayer(): { [string]: number }
	local out: { [string]: number } = {}
	local keys = TuneSync.keys(H.sync)
	if table.find(keys, "all") then
		for path in Tune.snapshot() do
			table.insert(keys, path)
		end
	end
	for _, r in pending do
		table.insert(keys, r.path)
	end
	for _, path in keys do
		if path ~= "all" and Tune.isListed(path) then
			out[path] = liveGet(path)
		end
	end
	return out
end

local function withLive<T...>(fn: () -> T...): T...
	local layer = liveLayer()
	if next(layer) == nil then
		return fn()
	end
	local ok = pcall(Tune.withOverrides, layer, function() end)
	if not ok then -- a layer Tune refuses (never expected: values come from BallPhysicsEdit.changes)
		return fn()
	end
	return Tune.withOverrides(layer, fn)
end

local function recompute()
	local f = withLive(function()
		return BallPhysicsEdit.flight(BallPhysicsEdit.demoShot(mode, yaw, pitchOf[mode], power))
	end)
	flight = f
	incoming = withLive(function()
		return BallPhysicsEditorModel.incoming(mode)
	end)
	linePoints = BallPhysicsEdit.path(f)
	H.compareLines = if H.compare
		then withLive(function()
			return BallPhysicsEditorModel.compareFlights(
				mode,
				{ yaw = yaw, pitch = pitchOf[mode], charge = power }
			)
		end)
		else {}
	dirty = false
	drawLine()
	drawCompare()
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
	local sections = BallPhysicsEditorModel.sections(showAdvanced)
	for key, list in H.sections do
		for _, g in list do
			g.Visible = (sections :: any)[key] == true
		end
	end
	local cb = H.compareButton
	if cb then
		cb.Text = if H.compare then "Show other looks: on" else "Show other looks: off"
		cb.BackgroundColor3 = if H.compare then SELECTED_BACK else HEADER_BACK
	end
	local f = flight
	if readout and f then
		local d = H.drag
		-- T-156: the Tap / Full lines + this touch's Spin, and the one ball's gravity, with the live values (as the
		-- line is drawn)
		local touchText, ballText = withLive(function()
			return BallPhysicsEditorModel.chargeText(
				BallPhysicsEditorModel.chargeLines(mode, yaw, pitchOf[mode])
			) .. "\n" .. BallPhysicsEditorModel.spinText(mode),
				BallPhysicsEditorModel.ballText(mode, BallPhysicsEdit.read(mode, liveGet).BallSpeed)
		end)
		readout.Text = BallPhysicsEditorModel.lookText(yaw, pitchOf[mode])
			.. "\n"
			.. touchText
			.. "\n"
			.. ballText
			.. "\n"
			.. BallPhysicsEditorModel.summary(f, BallPhysicsEdit.contact(mode)).text
			.. BallPhysicsEditorModel.dragNote(if d then d.name else nil, H.reached)
			.. BallPhysicsEditorModel.syncNote(TuneSync.busy(H.sync) or #pending > 0, H.sync.lastRefusal)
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
		local out = pending
		pending = {}
		for _, r in out do
			request({ path = r.path, value = r.value })
		end
		lastFlush = now
	end
end

-- T-150 / T-155: the Receive's Arc goes through solveArc (the Arc only since T-155; `hold` is passed but ignored).
local function setSlider(key: string, value: number, hold: number?): { BallPhysicsEdit.Change }
	local changes: { BallPhysicsEdit.Change }
	if mode == "Receive" and key == "Arc" then
		local shot = { yaw = yaw, pitch = pitchOf[mode], charge = power }
		local sol = withLive(function(): BallPhysicsEdit.Solve
			return BallPhysicsEdit.solveArc(mode, shot, value, { get = liveGet, holdTime = hold })
		end)
		changes = sol.changes
		H.reached = sol.reached
		dirty = true
	else
		changes = BallPhysicsEdit.changes(mode, key, value, liveGet)
	end
	pending = BallPhysicsEditorModel.merge(pending, changes) -- liveGet reads it at once (the server's echo follows)
	return changes
end

-- T-146: the look height (the demo look's pitch; the Look bar, the presets, Reset to default, Advanced's Pitch bar).
-- Only the demo aim: never a Tune path, never a request.
local function setLook(value: number)
	pitchOf[mode] = BallPhysicsEditorModel.lookPitch(value, pitchOf[mode])
	dirty = true
end

local function setAim(key: string, value: number)
	if value ~= value then
		return
	end
	if key == "Yaw" then
		yaw = math.clamp(value, -C.YawRange, C.YawRange)
	elseif key == "Pitch" then
		setLook(value)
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
		local d = dragging
		setSlider(b.key, v, if d then d.hold else nil)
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
			local hold: number? = nil
			if mode == "Receive" and key == "Arc" then
				if dirty or not flight then
					recompute()
				end
				local f = flight
				hold = if f then f.landTime - f.segments[1].startTime else nil
			end
			dragging = { kind = kind, key = key, bar = bar, hold = hold }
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
			if not s.global then -- T-150: the global ball speed has its own always-shown bar
				buildBar(sf, i, "slider", s.key, s.label, s.hint)
			end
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

-- R-183: reset what the server's echo shows changed plus anything still on its way, drop the drag queue's values for
-- the mode first (else the next flush would undo the reset), and let TuneSync pace / re-send.
local function resetMode(): number
	local paths = BallPhysicsEdit.resetPaths(mode)
	local reqs = BallPhysicsEditorModel.resetRequests(paths, isChanged, onItsWay)
	pending = BallPhysicsEditorModel.dropPaths(pending, paths)
	for _, r in reqs do
		request(r)
	end
	dirty = true
	refresh()
	return #reqs
end

-- T-150 "Reset ball speed": the one global speed back to its default (Reset mode leaves it); the drag queue's value goes
-- first, as Reset mode's. Returns the requests sent (0 / 1).
local SPEED_PATH = "Ball.TimeScale"

local function resetSpeed(): number
	pending = BallPhysicsEditorModel.dropPaths(pending, { SPEED_PATH })
	local reqs = BallPhysicsEditorModel.resetRequests({ SPEED_PATH }, isChanged, onItsWay)
	for _, r in reqs do
		request(r)
	end
	dirty = true
	refresh()
	return #reqs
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

-- Handles (T-143 slice 2) --------------------------------------------------------------------------------------------

local function curShot(): BallPhysicsEdit.Shot
	return { yaw = yaw, pitch = pitchOf[mode], charge = power }
end

-- Every slider path of the mode as the sliders read it now.
local function sliderSnapshot(m: Mode): { [string]: number }
	local out: { [string]: number } = {}
	for _, sl in BallPhysicsEdit.sliders(m) do
		for _, path in sl.paths do
			out[path] = liveGet(path)
		end
	end
	return out
end

local function applySolve(sol: BallPhysicsEdit.Solve)
	yaw = sol.shot.yaw
	pitchOf[mode] = sol.shot.pitch
	power = sol.shot.charge
	pending = BallPhysicsEditorModel.merge(pending, sol.changes)
	H.reached = sol.reached
	flight = sol.flight
	linePoints = BallPhysicsEdit.path(sol.flight)
	dirty = false
	drawLine()
end

-- Solve the drag's current target (a no-op once solved). The ball handle moves only the demo aim.
local function solveDrag(d: HandleDrag)
	local target = d.target
	if not target or d.solved then
		return
	end
	d.solved = true
	d.lastSolve = os.clock()
	local shot = curShot()
	local opts: BallPhysicsEdit.SolveOpts = { get = liveGet }
	if d.name == "ball" then
		local y, p = BallPhysicsEdit.aimFromDrag(mode, target.point :: Vector3, yaw, pitchOf[mode])
		yaw, pitchOf[mode] = y, p
		H.reached = true
		dirty = true
		return
	end
	local sol = withLive(function(): BallPhysicsEdit.Solve
		if d.name == "landing" then
			return BallPhysicsEdit.solveLanding(mode, shot, target.point :: Vector3, opts)
		elseif d.name == "peak" then
			local along = BallPhysicsEdit.alongDistance(mode, shot.yaw, d.flight.landPos)
			return BallPhysicsEdit.solvePeakAndLanding(mode, shot, along, target.apexY :: number, opts)
		end
		return BallPhysicsEdit.solveTime(mode, shot, target.landTime :: number, opts)
	end)
	applySolve(sol)
end

-- The press ray (origin, dir, the camera's look) seeds the ball handle's grab (ballGrab: a press without a move keeps
-- the aim); the other handles start from the first move.
local function beginHandleDrag(
	name: BallPhysicsEditorModel.HandleName,
	origin: Vector3,
	dir: Vector3,
	look: Vector3
): boolean
	if dirty or not flight then
		recompute()
	end
	local f = flight
	if not f then
		return false
	end
	local shot = curShot()
	H.drag = {
		name = name,
		mode = mode,
		flight = f,
		line = BallPhysicsEdit.path(f, C.TimeLineSamples),
		shot = shot,
		before = sliderSnapshot(mode),
		target = if name == "ball"
			then BallPhysicsEditorModel.ballGrab(mode, shot, origin, dir, look)
			else nil,
		solved = true,
		lastSolve = -math.huge,
	}
	H.reached = true
	return true
end

-- The mouse moved during a drag: a new target, solved at most every DragSolveEvery s (`now` forces it).
local function moveHandleDrag(origin: Vector3, dir: Vector3, look: Vector3, now: boolean?)
	local d = H.drag
	if not d then
		return
	end
	local t = BallPhysicsEditorModel.dragTarget(d.name, mode, d.flight, d.line, origin, dir, look, d.target)
	if not t then
		return
	end
	d.target = t
	d.solved = false
	if now or os.clock() - d.lastSolve >= C.DragSolveEvery then
		solveDrag(d)
	end
	refresh()
end

local function endHandleDrag()
	local d = H.drag
	if not d then
		return
	end
	solveDrag(d)
	H.drag = nil
	flush(true)
	local before: { [string]: number } = {}
	for path, v in d.before do
		if liveGet(path) ~= v then
			before[path] = v
		end
	end
	local s = curShot()
	-- a ball press without a move round-trips the aim to ~1e-6 deg: put it back exactly, no undo entry
	if math.abs(s.yaw - d.shot.yaw) < 1e-4 and math.abs(s.pitch - d.shot.pitch) < 1e-4 then
		yaw, pitchOf[mode] = d.shot.yaw, d.shot.pitch
		s = curShot()
	end
	local moved = s.yaw ~= d.shot.yaw or s.pitch ~= d.shot.pitch or s.charge ~= d.shot.charge
	if next(before) ~= nil or moved then
		H.undo = BallPhysicsEditorModel.undoPush(
			H.undo,
			{ mode = d.mode, shot = d.shot, before = before },
			C.UndoDepth
		)
	end
	refresh()
end

-- T-146 "Reset to default" (R-183 (4)): the mode's DefaultPitch whatever drag state is left: a bar drag stops first, so
-- no later mouse move can write the old pitch back. (A handle drag can't be going on: the mouse is on the button.)
-- Never a request, like every look change.
local function lookReset()
	dragging = nil
	setLook(BallPhysicsEditorModel.defaultPitch(mode))
end

-- Ctrl+Z: put the last drag's values and demo aim back. Returns the requests sent (nil: nothing to undo).
local function undo(): { { [string]: any } }?
	if H.drag then
		endHandleDrag()
	end
	local entry = table.remove(H.undo)
	if not entry then
		return nil
	end
	local reqs = BallPhysicsEditorModel.undoRequests(entry, Tune.default, liveGet)
	local paths: { string } = {}
	for _, r in reqs do
		table.insert(paths, r.path or r.reset)
	end
	pending = BallPhysicsEditorModel.dropPaths(pending, paths) -- R-183: no queued drag value after the undo
	for _, r in reqs do
		request(r)
	end
	yaw = entry.shot.yaw
	pitchOf[entry.mode] = entry.shot.pitch
	power = entry.shot.charge
	H.reached = true
	dirty = true
	refresh()
	return reqs
end

local function drawHandles()
	local f = flight
	if not f then
		return
	end
	local seen: { [string]: boolean } = {}
	local d = H.drag
	for _, h in BallPhysicsEditorModel.handles(mode, f) do
		local part = H.parts[h.name]
		if part then
			seen[h.name] = true
			part.CFrame = CFrame.new(h.pos)
			local hot = (d and d.name == h.name) or (not d and H.hover == h.name)
			part.Color = if hot then HANDLE_HOVER else HANDLE_COLOR[h.name]
			part.Transparency = if hot then 0 else 0.35
		end
	end
	for name, part in H.parts do
		if not seen[name] then
			part.Transparency = 1
		end
	end
end

-- The handle under the real mouse (hover), skipped while the input lock is on, the RMB looks or the mouse is on the panel.
local function hoverStep(camera: Camera)
	local f = flight
	if H.drag or not f or InputController:IsInputLocked() or ChatFocus.typing() then
		return
	end
	if UserInputService:IsMouseButtonPressed(Enum.UserInputType.MouseButton2) then
		H.hover = nil
		return
	end
	local m = UserInputService:GetMouseLocation()
	local ray = camera:ViewportPointToRay(m.X, m.Y)
	H.hover = BallPhysicsEditorModel.pick(BallPhysicsEditorModel.handles(mode, f), ray.Origin, ray.Direction)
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
	endHandleDrag()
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
		" Drag the handles: white ball = aim · green = landing (Power) · blue = peak · orange = timing = ball speed, all touches (drag it from the Side view) · Ctrl+Z undo",
		UDim2.new(1, 0, 0, 40),
		root,
		{ TextColor3 = TEXT, TextSize = 11, TextWrapped = true, LayoutOrder = 6 }
	)
	-- T-150: the one global ball speed, always shown, in every mode
	local speed = make("Frame", {
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 7,
	}, root) :: Frame
	make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1) }, speed)
	local global = BallPhysicsEdit.slider(mode, "BallSpeed") :: BallPhysicsEdit.Slider
	buildBar(speed, 1, "global", global.key, global.label, global.hint)
	local speedTools = make(
		"Frame",
		{ Size = UDim2.new(1, 0, 0, ROW + 2), BackgroundTransparency = 1, LayoutOrder = 2 },
		speed
	) :: Frame
	button("Reset ball speed", UDim2.new(0.5, -2, 1, -2), speedTools, function()
		resetSpeed()
	end).Position =
		UDim2.fromOffset(0, 1)
	-- T-146: the look height, always shown (sections.look)
	local look = make("Frame", {
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 8,
	}, root) :: Frame
	make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1) }, look)
	buildBar(look, 1, "aim", "Pitch", "Look height")
	local presets = make(
		"Frame",
		{ Size = UDim2.new(1, 0, 0, ROW + 2), BackgroundTransparency = 1, LayoutOrder = 2 },
		look
	) :: Frame
	local n = #BallPhysicsEditorModel.LOOK_PRESETS
	for i, name in BallPhysicsEditorModel.LOOK_PRESETS do
		button(name, UDim2.new(1 / n, -2, 1, -2), presets, function()
			setLook(BallPhysicsEditorModel.presetPitch(name) :: number)
			refresh()
		end).Position =
			UDim2.new((i - 1) / n, 1, 0, 1)
	end
	local lookTools = make(
		"Frame",
		{ Size = UDim2.new(1, 0, 0, ROW + 2), BackgroundTransparency = 1, LayoutOrder = 3 },
		look
	) :: Frame
	button("Reset to default", UDim2.new(0.5, -2, 1, -2), lookTools, function()
		lookReset()
		refresh()
	end).Position =
		UDim2.fromOffset(0, 1)
	local cb = button("Show other looks: off", UDim2.new(0.5, -2, 1, -2), lookTools, function()
		H.compare = not H.compare
		dirty = true
		refresh()
	end)
	cb.Position = UDim2.new(0.5, 2, 0, 1)
	H.compareButton = cb
	local aimHead = text(
		" AIM (the demo player's look)",
		UDim2.new(1, 0, 0, 16),
		root,
		{ TextColor3 = TEXT, LayoutOrder = 9 }
	)
	local aim = make("Frame", {
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 10,
	}, root) :: Frame
	make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1) }, aim)
	buildBar(aim, 1, "aim", "Yaw", "Left / right")
	buildBar(aim, 2, "aim", "Pitch", "Up / down")
	buildBar(aim, 3, "aim", "Power", "Charge") -- T-150: "Power" is each touch's launch slider now
	local ballHead = text(
		" The ball (every touch): x the normal value",
		UDim2.new(1, 0, 0, 16),
		root,
		{ TextColor3 = TEXT, LayoutOrder = 11 }
	)
	local sf = make("Frame", {
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 12,
	}, root) :: Frame
	make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1) }, sf)
	sliderFrame = sf
	H.sections = { aim = { aimHead, aim }, sliders = { ballHead, sf }, look = { look } }
	readout = text("", UDim2.new(1, 0, 0, 150), root, { -- T-156: + Tap / Full + Spin + the ball's two lines
		TextColor3 = TEXT,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		LayoutOrder = 13,
	})
	local footer = make(
		"Frame",
		{ Size = UDim2.new(1, 0, 0, 26), BackgroundTransparency = 1, LayoutOrder = 14 },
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
		LayoutOrder = 15,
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
	local hd = H.drag
	if hd and not hd.solved and os.clock() - hd.lastSolve >= C.DragSolveEvery then
		solveDrag(hd) -- the mouse stopped between two solves: catch up on its last target
		refresh()
	end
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
	hoverStep(camera)
	drawHandles()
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
	endHandleDrag()
	H.hover = nil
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
		elseif command == "speedreset" then
			return resetSpeed()
		elseif command == "sync" then
			-- R-183: the request queue's state (Studio rows: everything answered, retries, the last refusal)
			return {
				busy = TuneSync.busy(H.sync) or #pending > 0,
				queued = #H.sync.queue,
				pending = #pending,
				retries = H.sync.retries,
				lastRefusal = H.sync.lastRefusal,
				sent = H.sent,
			}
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
				readout = if readout then readout.Text else nil, -- T-156: the whole panel text (Tap / Full, the ball)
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
		elseif command == "handles" then
			if dirty or not flight then
				recompute()
			end
			local out: { [string]: Vector3 } = {}
			for _, h in BallPhysicsEditorModel.handles(mode, flight :: BallPhysicsEdit.Flight) do
				out[h.name] = h.pos
			end
			return out
		elseif command == "pick" and typeof(a) == "Vector3" then
			-- the handle a mouse ray from the camera through world point `a` picks
			if dirty or not flight then
				recompute()
			end
			local camPos = Workspace.CurrentCamera.CFrame.Position
			return BallPhysicsEditorModel.pick(
				BallPhysicsEditorModel.handles(mode, flight :: BallPhysicsEdit.Flight),
				camPos,
				(a :: Vector3) - camPos
			)
		elseif
			command == "drag"
			and (a == "ball" or a == "landing" or a == "peak" or a == "time")
			and typeof(b) == "Vector3"
		then
			-- a whole drag as the mouse does it: pressed on the handle (a new drag), then the ray from the camera through
			-- world point `b`; released unless c == false
			local camera = Workspace.CurrentCamera
			local camPos = camera.CFrame.Position
			if not H.drag then
				if dirty or not flight then
					recompute()
				end
				local at = b :: Vector3
				for _, h in BallPhysicsEditorModel.handles(mode, flight :: BallPhysicsEdit.Flight) do
					if h.name == a then
						at = h.pos
					end
				end
				beginHandleDrag(
					a :: BallPhysicsEditorModel.HandleName,
					camPos,
					at - camPos,
					camera.CFrame.LookVector
				)
			end
			moveHandleDrag(camPos, (b :: Vector3) - camPos, camera.CFrame.LookVector, true)
			if c ~= false then
				endHandleDrag()
			end
			if dirty or not flight then
				recompute()
			end
			local f = flight :: BallPhysicsEdit.Flight
			return {
				reached = H.reached,
				values = BallPhysicsEdit.read(mode, liveGet),
				yaw = yaw,
				pitch = pitchOf[mode],
				landPos = f.landPos,
				landTime = f.landTime,
				apex = BallPhysicsEdit.peakOf(f),
				undo = #H.undo,
			}
		elseif command == "undo" then
			local reqs = undo()
			return { requests = reqs, depth = #H.undo, yaw = yaw, pitch = pitchOf[mode] }
		elseif command == "look" and (type(a) == "number" or type(a) == "string") then
			-- T-146: what the Look bar / a preset / Reset to default does
			local before = H.sent
			if type(a) == "number" then
				setLook(a)
			elseif a == "default" then
				lookReset()
			else
				local p = BallPhysicsEditorModel.presetPitch(a :: string)
				if p == nil then
					error(`BallPhysicsDebug("look"): unknown preset {a}`)
				end
				setLook(p)
			end
			recompute()
			refresh()
			flush(true)
			return {
				pitch = pitchOf[mode],
				sent = H.sent - before,
				text = BallPhysicsEditorModel.lookText(yaw, pitchOf[mode]),
			}
		elseif command == "compare" and type(a) == "boolean" then
			H.compare = a
			recompute()
			refresh()
			local lines = {}
			for i, cl in H.compareLines do
				local set = H.compareParts[i]
				local visible = 0
				for _, s in set.segs do
					if s.Transparency < 1 then
						visible += 1
					end
				end
				table.insert(lines, {
					pitch = cl.pitch,
					landPos = cl.flight.landPos,
					inCourt = cl.inCourt,
					points = #BallPhysicsEdit.path(cl.flight),
					segments = visible,
					disc = set.disc.Position,
					discColor = set.disc.Color,
				})
			end
			local hidden = 0
			for _, set in H.compareParts do
				for _, s in set.segs do
					if s.Transparency >= 1 then
						hidden += 1
					end
				end
			end
			return { on = H.compare, lines = lines, hiddenSegments = hidden }
		end
		error(
			'BallPhysicsDebug("toggle" | "escape" | "open" | "mode", m | "aim", yaw, pitch, power | "view", v | "slider", key, value | "sliders" | "advanced", on | "reset" | "export" | "flight" | "line" | "demo" | "state" | "camera" | "handles" | "pick", point | "drag", handle, point, release? | "undo" | "look", pitch | preset | "default" | "compare", on)'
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
	-- R-183: the server's answer to each request (TuneSync re-sends rate refusals, keeps other refusals for the readout)
	Net.TuneRequest().OnClientEvent:Connect(function(ack: unknown)
		TuneSync.ack(H.sync, ack, os.clock())
		pumpSync()
		dirty = true
		if open then
			refresh()
		end
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject, gameProcessed: boolean)
		if input.KeyCode == Enum.KeyCode.Escape and open and not ChatFocus.typing() then
			handle("escape")
			return
		end
		-- T-143: real mouse / keys only (the input lock keeps the human's input out of a test; the bridge drives it)
		if not open or not cam or InputController:IsInputLocked() or ChatFocus.typing() then
			return
		end
		if
			input.KeyCode == Enum.KeyCode.Z
			and (
				UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
				or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
			)
		then
			undo()
		elseif
			input.UserInputType == Enum.UserInputType.MouseButton1
			and not gameProcessed
			and not H.drag
		then
			local f = flight
			local camera = Workspace.CurrentCamera
			if f then
				local ray = camera:ScreenPointToRay(input.Position.X, input.Position.Y)
				local name = BallPhysicsEditorModel.pick(
					BallPhysicsEditorModel.handles(mode, f),
					ray.Origin,
					ray.Direction
				)
				if name then
					beginHandleDrag(
						name :: BallPhysicsEditorModel.HandleName,
						ray.Origin,
						ray.Direction,
						camera.CFrame.LookVector
					)
				end
			end
		end
	end)
	UserInputService.InputChanged:Connect(function(input: InputObject, gameProcessed: boolean)
		if H.drag and input.UserInputType == Enum.UserInputType.MouseMovement then
			if InputController:IsInputLocked() then
				return
			end
			local camera = Workspace.CurrentCamera
			local ray = camera:ScreenPointToRay(input.Position.X, input.Position.Y)
			moveHandleDrag(ray.Origin, ray.Direction, camera.CFrame.LookVector)
			return
		end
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
		if H.drag and input.UserInputType == Enum.UserInputType.MouseButton1 then
			endHandleDrag()
			return
		end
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
