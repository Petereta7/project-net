--!strict
-- HitboxEditorController (T-111 part 2a): the dev-only hitbox editor (human 10:10 PM Nov 28). Pure side: shared/HitboxEditorModel.
--
-- * Access: exactly the live tune menu's rule, Tune.canEdit(IsStudio, Config.Debug.AllowLiveTuning, isOwner) with isOwner =
--   OwnerMenuModel.isOwner(UserId, Workspace NetOwnerUserId) (T-126: the owner only, never the place creator or a friend),
--   re-decided whenever that attribute changes (a revoke while open exits); the server checks the same rule on every
--   Net.TuneRequest (TuneService), so the editor is only a view. A live change applies to everyone in this server only
--   (the panel says so: HitboxEditorModel.LIVE_NOTE); Export gives the text for tools/tune_apply.
-- * Enter / exit: the owner menu's Tools > Hitbox editor (HitboxEditorController:Toggle; T-118: the J key is gone).
--   Exit with the same button / Esc, the character dying / being removed, or a replay opening.
--   HitboxEditorModel.decide is the table. Enter: the root is anchored where it stands (velocity zeroed; re-anchored
--   every frame in case a Stillpoint freeze end un-anchors it), PlayerModule's controls are disabled
--   (InputController:BlockControls "HitboxEditor") and menu mode "HitboxEditor" drops every gameplay press (keeps Menu /
--   FreeMouse), the camera is handed to the free camera (CameraController:SetExternal) and the
--   visualizer draws only the selected box (HitboxVisualizer:SetEditorFocus). Exit undoes each step: the root's own
--   Anchored value comes back, the camera eases back to the live aim camera, controls and gameplay input return.
-- * Free camera (shared/ReplayCam, the replay's): starts front-right of the character looking at its chest
--   (HitboxEditorModel.cameraStart). Hold RMB to look, WASD fly, E / Q up / down, Shift fast, wheel = base speed. Real
--   keys / mouse move it only while the test input lock is off (T-107) and no TextBox has focus.
-- * Panel (right edge): one button per hitbox (Receive, Set, Block, Dive, Spike); the selected one lists its size,
--   offset and extra TUNEs (label, -/+ one step, value box (Enter applies), default while changed). Every change is a
--   Net.TuneRequest through the existing tune path, so the server stays the authority and every client and bot sees
--   it live; rows refresh on Tune.Changed. "Reset box" resets that box's changed paths; Export shows / prints the
--   Hitboxes lines of Tune.exportLines (the text for tools/tune_apply).
-- * Part 2b: drag handles on the selected box (Roblox Handles on a local, invisible adornee part placed exactly on
--   TouchMath's box). "Handles: Resize" = the six faces (HitboxEdit.faceDrag; the Spike sphere's six all drag the one
--   radius); "Handles: Move" = the centre along X / Y / Z (HitboxEdit.moveDrag; the adornee is the yaw frame, so the
--   tilted Receive box moves along flat axes). A drag is a HitboxEdit session from the box at MouseButton1Down; its
--   snapped changes go out as one Net.TuneRequest per changed path at most every FLUSH s (the server allows 20 / s), and
--   the next drag starts from the values just sent even before the server's echo. The number boxes are the rows above.
--   Selecting a box holds the character in that move's pose (HitboxEditorModel.poseFor -> BodyAnimator:SetEditorPose);
--   Dive also lowers the anchored root by the dive's HipHeight drop (HitboxEditorModel.rootRise). Block / Spike have
--   "Apex preview" (root raised by the max-jump apex rise). Exit puts the root back where it stood.
-- * Shape (T-111 part 2b, after C's part 1b): the "Shape: Box / Sphere" button sends HitboxEdit.shapeSwitch's requests
--   (the carried-over radius / cube sides first, `<name>.Shape` last; <= 4 requests). The handles sit on
--   TouchMath.hitShape, so a Sphere shows its bounding cube's six handles that all drag the one radius, and the
--   visualizer draws the ball. A shape that differs from its default shows HitboxEditorModel.botWarning ("bots still
--   plan with the Box") until B's planner reads hitShape.
-- * R-096: endSession() (flush(true), i.e. HitboxEdit.finish's hand-out, then drop the session) runs before a new drag,
--   a mode switch, a box switch, a shape switch and exit, so a quick re-grab inside the FLUSH window never drops the
--   last snapped step.
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.HitboxEditorDebug BindableFunction (command, a, b):
--   ("toggle") / ("escape") -> open (as the harness: works under the input lock); ("open") -> open;
--   ("select", name) -> selected; ("set", path, value) / ("reset", path) -> fires the TuneRequest;
--   ("resetBox") -> number of requests sent; ("export") -> the export text; ("state") -> { open, selected, anchored,
--   controlsBlocked = not PlayerModule enabled?, external = camera handed off, focus };
--   ("drawn", kind) -> { cframe, size } of the local drawn part; ("box", kind) -> { cframe, size } from TouchMath.
--   Part 2b: ("mode", "Resize" | "Move") -> mode; ("apex", bool) -> apex on; ("drag", normalId, distance) -> runs the
--   handles' own begin / drag / release path at once and sends its changes now (returns them as { path, value });
--   ("pose") -> { pose, rise, rootY, baseY }; ("adornee") -> { cframe, size, style, visible }.
--   ("regrab", { face, d }, { face, d }) -> two drags back to back in one frame (the R-096 row) -> { start = the
--   second drag's start values }; ("shape", "Box" | "Sphere") -> the shapeSwitch changes sent; ("warning") -> the bot warning text or "".

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local HitboxEdit = require(ReplicatedStorage.Shared.HitboxEdit)
local HitboxEditorModel = require(ReplicatedStorage.Shared.HitboxEditorModel)
local Net = require(ReplicatedStorage.Shared.Net)
local OwnerMenuModel = require(ReplicatedStorage.Shared.OwnerMenuModel)
local ReplayCam = require(ReplicatedStorage.Shared.ReplayCam)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Tune = require(ReplicatedStorage.Shared.Tune)
local BodyAnimator = require(script.Parent.BodyAnimator)
local CameraController = require(script.Parent.CameraController)
local CharacterController = require(script.Parent.CharacterController)
local HitboxVisualizer = require(script.Parent.HitboxVisualizer)
local ChatFocus = require(script.Parent.Parent.ChatFocus)
local InputController = require(script.Parent.InputController)
local ReplayController = require(script.Parent.ReplayController)

local HitboxEditorController = {}

-- Debug-tool look and feel (not gameplay values).
local WIDTH = 330
local TOP = 140
local ROW = 22
local FONT = Enum.Font.Code
local BACK = Color3.fromRGB(25, 25, 30)
local ROW_BACK = Color3.fromRGB(40, 40, 48)
local CHANGED_BACK = Color3.fromRGB(90, 70, 25)
local HEADER_BACK = Color3.fromRGB(60, 60, 75)
local SELECTED_BACK = Color3.fromRGB(70, 110, 170)
local TEXT = Color3.fromRGB(235, 235, 235)
local DIM = Color3.fromRGB(170, 170, 170)
local CAM_SPEED = 12 -- studs/s; slower than the replay's FreeCamSpeed, the editor works up close
local HOLD_STEP = "NetHitboxEditorHold" -- R-161: the held character's placement, after the shift-lock faceCamera
local RESIZE_COLOR = Color3.fromRGB(255, 170, 40)
local MOVE_COLOR = Color3.fromRGB(60, 160, 255)
local FLUSH = 0.2 -- s between a drag's TuneRequest batches: <= 3 paths each, under TuneService's 20 / s
local EXPECT_FOR = 1 -- s a sent value is trusted over Tune while the server's echo is on its way

local player = Players.LocalPlayer
local allowed = false
local open = false
local selected = "Receive"
local cam: ReplayCam.Cam? = nil
local saved: { root: BasePart, anchored: boolean, cframe: CFrame }? = nil
local mode: HitboxEdit.Mode = "Resize"
local apex = false
local adornee: Part? = nil
local handles: Handles? = nil
local session: HitboxEdit.Session? = nil
local released = false -- the session's mouse button is up; it ends once its last changes are sent
local lastFlush = -math.huge
local expected: { [string]: { v: number, at: number } } = {}
local modeButton: TextButton? = nil
local apexButton: TextButton? = nil
local shapeButton: TextButton? = nil
local warningLabel: TextLabel? = nil
local injecting = false -- the debug bridge's toggle / escape (counts as the harness under the input lock)

local gui: ScreenGui? = nil
local selectButtons: { [string]: TextButton } = {}
type Row = { path: string, frame: Frame, box: TextBox, default: TextLabel }
local rows: { Row } = {}
local rowsFrame: Frame? = nil
local exportBox: TextBox? = nil

local function fmt(v: number): string
	return string.format("%.4g", v)
end

local function request(payload: { [string]: any })
	Net.TuneRequest():FireServer(payload)
end

local function isChanged(path: string): boolean
	return Tune.get(path) ~= Tune.default(path)
end

local function exportText(): string
	local lines = HitboxEditorModel.filterExport(Tune.exportLines())
	return if #lines > 0 then table.concat(lines, "\n") else "-- no hitbox overrides"
end

local function aliveRoot(): (Humanoid?, BasePart?)
	local character = player.Character
	if not character then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil, nil
	end
	return humanoid, root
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

local function refresh()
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
	for name, b in selectButtons do
		b.BackgroundColor3 = if name == selected then SELECTED_BACK else HEADER_BACK
	end
	if modeButton then
		modeButton.Text = `Handles: {mode}`
		modeButton.BackgroundColor3 = if mode == "Resize"
			then RESIZE_COLOR:Lerp(BACK, 0.5)
			else MOVE_COLOR:Lerp(BACK, 0.5)
	end
	if apexButton then
		local can = HitboxEditorModel.apexAllowed(selected)
		apexButton.Text = if can then `Apex preview: {if apex then "on" else "off"}` else "Apex preview: -"
		apexButton.TextColor3 = if can then TEXT else DIM
		apexButton.BackgroundColor3 = if apex then SELECTED_BACK else HEADER_BACK
	end
	local def = HitboxEditorModel.get(selected)
	local shapeValue = if def then Tune.get(def.shape.path) else 0
	if shapeButton then
		shapeButton.Text = `Shape: {if shapeValue >= 0.5 then "Sphere" else "Box"}`
	end
	if warningLabel then
		local w = HitboxEditorModel.botWarning(selected, shapeValue)
		warningLabel.Text = if w then "! " .. w else ""
		warningLabel.Visible = w ~= nil
	end
	local box = exportBox
	if box and box.Visible then
		box.Text = exportText()
	end
end

local function buildRow(path: string, parent: Instance, order: number)
	local entry = HitboxEditorModel.entry(path)
	if not entry then
		return
	end
	local frame = make("Frame", {
		Size = UDim2.new(1, 0, 0, ROW),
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
	make("TextLabel", {
		Text = " " .. entry.label,
		Size = UDim2.new(1, -184, 1, 0),
		Font = FONT,
		TextSize = 13,
		TextColor3 = TEXT,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	}, frame)
	local function nudge(dir: number)
		local v = Tune.get(path) + dir * entry.step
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
	local default = make("TextLabel", {
		Text = "",
		Size = UDim2.fromOffset(70, ROW),
		Font = FONT,
		TextSize = 12,
		TextColor3 = DIM,
		BackgroundTransparency = 1,
		LayoutOrder = 5,
	}, frame) :: TextLabel
	table.insert(rows, { path = path, frame = frame, box = box, default = default })
end

local function rebuildRows()
	local parent = rowsFrame :: Frame
	for _, row in rows do
		row.frame:Destroy()
	end
	table.clear(rows)
	for i, path in HitboxEditorModel.paths(selected) do
		buildRow(path, parent, i)
	end
	refresh()
end

local endSession: () -> ()

local function selectBox(name: string): boolean
	if not HitboxEditorModel.get(name) then
		return false
	end
	endSession() -- R-096: the old box's last step goes out before the switch
	selected = name
	if not HitboxEditorModel.apexAllowed(name) then
		apex = false
	end
	if open then
		HitboxVisualizer:SetEditorFocus(selected)
		BodyAnimator:SetEditorPose(HitboxEditorModel.poseFor(selected))
	end
	if rowsFrame then
		rebuildRows()
	end
	return true
end

local function resetBox(): number
	local reqs = HitboxEditorModel.resetRequests(selected, isChanged)
	for _, payload in reqs do
		request(payload)
	end
	return #reqs
end

local function showExport(): string
	local text = exportText()
	print("[NET] Hitbox export:\n" .. text)
	local box = exportBox :: TextBox
	box.Text = text
	box.Visible = true
	return text
end

-- The value the next drag starts from: what we just sent, until the server's echo has had time to land.
local function startValue(path: string): number
	local e = expected[path]
	if e and os.clock() - e.at < EXPECT_FOR then
		return e.v
	end
	return Tune.get(path)
end

local function rise(): number
	local standing = CharacterController:GetStandingHipHeight() or 0
	return HitboxEditorModel.rootRise(selected, apex, {
		standingHip = standing,
		diveScale = Config.Anim.DiveHipHeightScale,
		maxHeight = Tune.get("Jump.MaxHeight"),
		runMaxHeight = Tune.get("Jump.RunMaxHeight"),
	})
end

-- Where the handles sit: TouchMath's own hit shape (Resize; the editor edits the upright base box, lean 0), or the same
-- centre in the yaw frame (Move, so the tilted Receive box's handles point along the axes moveDrag uses). A Sphere has
-- no orientation, so its bounding cube is turned to the facing for the same reason.
local function handleFrame(root: CFrame): (CFrame, Vector3)
	local facing = TouchMath.flatUnit(root.LookVector) or Vector3.xAxis
	local shape = TouchMath.hitShape(selected :: TouchMath.HitKind, root, 1, 0)
	local cf = shape.cframe
	if shape.sphere or mode == "Move" then
		cf = CFrame.lookAt(shape.centre, shape.centre + facing)
	end
	return cf, shape.size
end

local function sendChanges(changes: { HitboxEdit.Change })
	local now = os.clock()
	for _, ch in changes do
		expected[ch.path] = { v = ch.value, at = now }
		request({ path = ch.path, value = ch.value })
	end
end

local function flush(force: boolean?)
	local s = session
	if not s then
		return
	end
	local now = os.clock()
	if force or now - lastFlush >= FLUSH then
		local changes = HitboxEdit.take(s)
		if #changes > 0 then
			sendChanges(changes)
			lastFlush = now
		end
		if released then
			session = nil
		end
	end
end

-- R-096: end the current drag now. flush(true) hands out its unsent last values (HitboxEdit.take = HitboxEdit.finish)
-- and, with `released`, drops the session. A forced flush right after a due one puts <= 2 x 3 requests within a few
-- ms; still under TuneService's 20 / s window.
endSession = function()
	released = true
	flush(true)
	session = nil
end

local function dragBegin(normalId: string)
	if not open then
		return
	end
	endSession()
	session = HitboxEdit.begin(mode, normalId, HitboxEdit.read(selected, startValue))
	released = false
end

local function dragMove(distance: number)
	local s = session
	if s and not released then
		HitboxEdit.update(s, distance)
	end
end

local function dragRelease()
	released = true -- the next flush sends what's left and ends the session
end

local function setMode(m: HitboxEdit.Mode)
	endSession()
	mode = m
	local h = handles
	if h then
		h.Style = if m == "Resize" then Enum.HandlesStyle.Resize else Enum.HandlesStyle.Movement
		h.Color3 = if m == "Resize" then RESIZE_COLOR else MOVE_COLOR
	end
	refresh()
end

-- T-111 part 2b: switch the selected hitbox to a Sphere / Box (size carried over, centre kept; HitboxEdit.shapeSwitch).
local function setShape(toSphere: boolean): { HitboxEdit.Change }
	endSession()
	local changes = HitboxEdit.shapeSwitch(selected, toSphere, HitboxEdit.read(selected, startValue).values)
	sendChanges(changes)
	return changes
end

local function setApex(on: boolean)
	apex = on and HitboxEditorModel.apexAllowed(selected)
	refresh()
end

-- Every frame while open: keep the root anchored at its preview height and the handles on the box. Runs inside the camera
-- step and again in its own render step at Camera + 2 (R-161), after CharacterController's shift-lock faceCamera
-- (Camera + 1), which would otherwise turn the held character to the free camera.
local function placeHeld()
	local s = saved
	if s and s.root.Parent then
		if not s.root.Anchored then
			s.root.Anchored = true -- a freeze end (FreezeController) un-anchors the root; the editor keeps it put
		end
		local want = s.cframe + Vector3.yAxis * rise()
		if s.root.CFrame ~= want then
			s.root.CFrame = want
		end
		local a = adornee
		if a then
			local cf, size = handleFrame(want)
			a.CFrame = cf
			a.Size = size
		end
	end
end

local function editorStep()
	placeHeld()
	flush() -- send due changes
end

local function buildHandles(screen: ScreenGui)
	local a = Instance.new("Part")
	a.Name = "NetHitboxEditorAdornee"
	a.Anchored = true
	a.CanCollide = false
	a.CanQuery = false
	a.CanTouch = false
	a.CastShadow = false
	a.Transparency = 1
	a.Size = Vector3.one
	a.Parent = Workspace.CurrentCamera -- local only, out of the world tree
	adornee = a
	local h = Instance.new("Handles")
	h.Name = "NetHitboxEditorHandles"
	h.Adornee = a
	h.Visible = false
	h.MouseButton1Down:Connect(function(face: Enum.NormalId)
		dragBegin(face.Name)
	end)
	h.MouseDrag:Connect(function(_face: Enum.NormalId, distance: number)
		dragMove(distance)
	end)
	h.MouseButton1Up:Connect(function()
		dragRelease()
	end)
	h.Parent = screen.Parent -- PlayerGui: a 3D handle adornment, shown while the editor is open
	handles = h
	setMode(mode)
end

local function build(): ScreenGui
	local screen = make("ScreenGui", {
		Name = "NetHitboxEditor",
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
	make("TextLabel", {
		Text = " Hitbox editor (J / Esc to exit)",
		Size = UDim2.new(1, 0, 0, 24),
		Font = FONT,
		TextSize = 15,
		TextColor3 = TEXT,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundColor3 = HEADER_BACK,
		BorderSizePixel = 0,
		LayoutOrder = 1,
	}, root)
	make("TextLabel", {
		Text = " " .. HitboxEditorModel.LIVE_NOTE,
		Size = UDim2.new(1, 0, 0, 28),
		Font = FONT,
		TextSize = 11,
		TextColor3 = RESIZE_COLOR,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	}, root)
	make("TextLabel", {
		Text = " RMB look · WASD fly · E/Q up/down · Shift fast · wheel speed",
		Size = UDim2.new(1, 0, 0, 16),
		Font = FONT,
		TextSize = 11,
		TextColor3 = DIM,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	}, root)
	for i, b in HitboxEditorModel.Boxes do
		local name = b.name
		selectButtons[name] = button(name, UDim2.new(1, 0, 0, ROW), root, function()
			selectBox(name)
		end)
		selectButtons[name].LayoutOrder = 2 + i
	end
	local tools = make("Frame", {
		Size = UDim2.new(1, 0, 0, ROW + 2),
		BackgroundTransparency = 1,
		LayoutOrder = 15,
	}, root) :: Frame
	local mb = button("Handles: Resize", UDim2.new(0.5, -2, 1, -2), tools, function()
		setMode(if mode == "Resize" then "Move" else "Resize")
	end)
	mb.Position = UDim2.fromOffset(0, 1)
	modeButton = mb
	local ab = button("Apex preview: off", UDim2.new(0.5, -2, 1, -2), tools, function()
		setApex(not apex)
	end)
	ab.Position = UDim2.new(0.5, 2, 0, 1)
	apexButton = ab
	local shapeRow = make("Frame", {
		Size = UDim2.new(1, 0, 0, ROW + 2),
		BackgroundTransparency = 1,
		LayoutOrder = 16,
	}, root) :: Frame
	local sb = button("Shape: Box", UDim2.new(0.5, -2, 1, -2), shapeRow, function()
		local def = HitboxEditorModel.get(selected)
		if def then
			setShape(Tune.get(def.shape.path) < 0.5)
		end
	end)
	sb.Position = UDim2.fromOffset(0, 1)
	shapeButton = sb
	warningLabel = make("TextLabel", {
		Text = "",
		Size = UDim2.new(0.5, -2, 1, -2),
		Position = UDim2.new(0.5, 2, 0, 1),
		Font = FONT,
		TextSize = 11,
		TextColor3 = RESIZE_COLOR,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		BackgroundTransparency = 1,
		Visible = false,
	}, shapeRow) :: TextLabel
	local list = make("Frame", {
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 20,
	}, root) :: Frame
	make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1) }, list)
	rowsFrame = list
	local footer = make("Frame", {
		Size = UDim2.new(1, 0, 0, 26),
		BackgroundTransparency = 1,
		LayoutOrder = 30,
	}, root) :: Frame
	button("Reset box", UDim2.new(0.5, -2, 1, -2), footer, function()
		resetBox()
	end).Position =
		UDim2.fromOffset(0, 1)
	button("Export", UDim2.new(0.5, -2, 1, -2), footer, function()
		showExport()
	end).Position =
		UDim2.new(0.5, 2, 0, 1)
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
	rebuildRows()
	buildHandles(screen)
	return screen
end

local function cameraStep(camera: Camera, dt: number)
	local c = cam
	if not c then
		return
	end
	editorStep()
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

local function enter()
	local _, root = aliveRoot()
	if not root then
		return
	end
	gui = gui or build()
	saved = { root = root, anchored = root.Anchored, cframe = root.CFrame }
	root.AssemblyLinearVelocity = Vector3.zero
	root.AssemblyAngularVelocity = Vector3.zero
	root.Anchored = true
	InputController:BlockControls("HitboxEditor", true)
	InputController:SetMenuOpen(true, "HitboxEditor")
	cam = HitboxEditorModel.cameraStart(root.CFrame, CAM_SPEED)
	CameraController:SetExternal(cameraStep)
	RunService:UnbindFromRenderStep(HOLD_STEP)
	RunService:BindToRenderStep(
		HOLD_STEP,
		Enum.RenderPriority.Camera.Value + 2,
		PerfProbe.wrap("HitboxEditorController.placeHeld", placeHeld)
	)
	HitboxVisualizer:SetEditorFocus(selected)
	BodyAnimator:SetEditorPose(HitboxEditorModel.poseFor(selected))
	open = true
	(gui :: ScreenGui).Enabled = true
	if handles then
		(handles :: Handles).Visible = true
	end
	refresh()
	print(`[NET] Hitbox editor open ({selected})`)
end

local function exit(why: string)
	open = false
	local s = saved
	saved = nil
	endSession() -- a drag still in flight sends its last values
	if s and s.root.Parent then
		s.root.CFrame = s.cframe
		s.root.Anchored = s.anchored
	end
	RunService:UnbindFromRenderStep(HOLD_STEP)
	BodyAnimator:SetEditorPose(nil)
	if handles then
		(handles :: Handles).Visible = false
	end
	CameraController:SetExternal(nil)
	UserInputService.MouseBehavior = Enum.MouseBehavior.Default
	UserInputService.MouseIconEnabled = true
	InputController:SetMenuOpen(false, "HitboxEditor")
	InputController:BlockControls("HitboxEditor", false)
	HitboxVisualizer:SetEditorFocus(nil)
	cam = nil
	if gui then
		gui.Enabled = false
	end
	if exportBox then
		exportBox.Visible = false
	end
	print(`[NET] Hitbox editor closed ({why})`)
end

local function handle(event: HitboxEditorModel.Event)
	local _, root = aliveRoot()
	local decision = HitboxEditorModel.decide(open, event, {
		canEdit = allowed,
		alive = root ~= nil,
		inReplay = ReplayController:GetState() ~= "closed",
		locked = InputController:IsInputLocked(),
		injected = injecting,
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
	fn.Name = "HitboxEditorDebug"
	fn.OnInvoke = function(command: unknown, a: unknown, b: unknown): any
		if command == "toggle" or command == "escape" then
			injecting = true
			local ok, err = pcall(function()
				handle(command :: any)
			end)
			injecting = false
			if not ok then
				error(err)
			end
			return open
		elseif command == "open" then
			return open
		elseif command == "select" and type(a) == "string" then
			selectBox(a)
			return selected
		elseif command == "set" and Tune.isListed(a) and type(b) == "number" then
			request({ path = a, value = b })
			return true
		elseif command == "reset" and Tune.isListed(a) then
			request({ reset = a })
			return true
		elseif command == "resetBox" then
			return resetBox()
		elseif command == "export" then
			return if gui then showExport() else exportText()
		elseif command == "state" then
			local s = saved
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			return {
				open = open,
				selected = selected,
				anchored = if root and root:IsA("BasePart") then root.Anchored else nil,
				savedAnchored = if s then s.anchored else nil,
				external = cam ~= nil,
				menuOpen = InputController:IsMenuOpen(),
				mouseBehavior = UserInputService.MouseBehavior.Name,
			}
		elseif command == "mode" and (a == "Resize" or a == "Move") then
			setMode(a :: HitboxEdit.Mode)
			return mode
		elseif command == "apex" and type(a) == "boolean" then
			setApex(a)
			return apex
		elseif command == "regrab" and type(a) == "table" and type(b) == "table" then
			-- R-096 row: drag a[1] by a[2] and release, then at once (same frame, so no due flush ran) grab b[1] and drag
			-- it by b[2]. Returns the second drag's start values (what it read) and its changes.
			local first, second = a :: { any }, b :: { any }
			if type(first[1]) ~= "string" or type(first[2]) ~= "number" then
				return nil
			end
			if type(second[1]) ~= "string" or type(second[2]) ~= "number" then
				return nil
			end
			dragBegin(first[1])
			if not session then
				return nil
			end
			dragMove(first[2])
			dragRelease()
			dragBegin(second[1])
			local s2 = session
			if not s2 then
				return nil
			end
			dragMove(second[2])
			dragRelease()
			local start = table.clone(s2.start.values)
			endSession()
			return { start = start }
		elseif command == "shape" and (a == "Box" or a == "Sphere") then
			return setShape(a == "Sphere")
		elseif command == "warning" then
			local def = HitboxEditorModel.get(selected)
			return if def then HitboxEditorModel.botWarning(selected, Tune.get(def.shape.path)) or "" else ""
		elseif command == "drag" and type(a) == "string" and type(b) == "number" then
			dragBegin(a)
			local s = session
			if not s then
				return nil
			end
			dragMove(b)
			dragRelease()
			local changes = HitboxEdit.take(s)
			sendChanges(changes)
			session = nil
			return changes
		elseif command == "pose" then
			local sv = saved
			return {
				pose = HitboxEditorModel.poseFor(selected),
				held = BodyAnimator:GetEditorPose(),
				rise = rise(),
				rootY = if sv and sv.root.Parent then sv.root.Position.Y else nil,
				baseY = if sv then sv.cframe.Position.Y else nil,
			}
		elseif command == "adornee" then
			local ad, h = adornee, handles
			if not ad or not h then
				return nil
			end
			return { cframe = ad.CFrame, size = ad.Size, style = h.Style.Name, visible = h.Visible }
		elseif (command == "drawn" or command == "box") and type(a) == "string" then
			local _, root = aliveRoot()
			if not root then
				return nil
			end
			if command == "drawn" then
				local hitboxes = Workspace:FindFirstChild("NetHitboxes")
				local part = hitboxes and hitboxes:FindFirstChild(`{player.Name}_{a}Hitbox`)
				if part and part:IsA("BasePart") then
					return { cframe = part.CFrame, size = part.Size }
				end
				return nil
			end
			if not HitboxEditorModel.get(a) then
				return nil
			end
			local shape = TouchMath.hitShape(a :: TouchMath.HitKind, root.CFrame, 1, 0)
			return { cframe = shape.cframe, size = shape.size, sphere = shape.sphere, radius = shape.radius }
		end
		error(
			'HitboxEditorDebug("toggle" | "escape" | "open" | "select", name | "set", path, v | "reset", path | "resetBox" | "export" | "state" | "drawn" | "box", kind | "mode", m | "apex", on | "drag", face, d | "regrab", {face, d}, {face, d} | "shape", "Box" | "Sphere" | "warning" | "pose" | "adornee")'
		)
	end
	fn.Parent = folder
end

function HitboxEditorController:IsOpen(): boolean
	return open
end

-- T-118: the owner menu's Tools > Hitbox editor. Returns false when this player can't edit (Tune.canEdit).
function HitboxEditorController:Toggle(): boolean
	if not allowed then
		return false
	end
	handle("toggle")
	return true
end

function HitboxEditorController:Init() end

function HitboxEditorController:Start()
	Tune.Changed:Connect(refresh)
	UserInputService.InputBegan:Connect(function(input: InputObject)
		if input.KeyCode == Enum.KeyCode.Escape and open and not ChatFocus.typing() then
			handle("escape")
		end
	end)
	UserInputService.InputChanged:Connect(function(input: InputObject, gameProcessed: boolean)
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
	-- R-200: one Died hook at a time, dropped on CharacterRemoving, so an old character that is only parented to nil
	-- isn't kept alive by it.
	local diedConn: RBXScriptConnection? = nil
	local function unhookDied()
		if diedConn then
			diedConn:Disconnect()
			diedConn = nil
		end
	end
	local function hookDied(humanoid: Humanoid)
		unhookDied()
		diedConn = humanoid.Died:Connect(function()
			if open then
				handle("died")
			end
		end)
	end
	player.CharacterRemoving:Connect(function()
		unhookDied()
		if open then
			handle("died")
		end
	end)
	player.CharacterAdded:Connect(function(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10)
		if humanoid and humanoid:IsA("Humanoid") and player.Character == character then
			hookDied(humanoid)
		end
	end)
	local current = player.Character
	if current then
		local humanoid = current:FindFirstChildOfClass("Humanoid")
		if humanoid then
			hookDied(humanoid)
		end
	end
	RunService.Heartbeat:Connect(PerfProbe.wrap("HitboxEditorController.heartbeat", function()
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

return HitboxEditorController
