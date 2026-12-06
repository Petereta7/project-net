--!strict
-- OwnerMenuController (T-118 part A, T-122 part 2, GDD 2b): the owner's button and the tabbed owner window. Pure side:
-- shared/OwnerMenuModel (state, search, status lines, toasts) and shared/OwnerWindowLayout (every rectangle).
--
-- * Who sees it: only the owner, i.e. while LocalPlayer.UserId == Workspace.NetOwnerUserId (the server decides and sets
--   it: OwnerService). No key opens it. Everyone else has no button, and the server refuses their owner requests anyway
--   (owner_only).
-- * The "Owner" button (top-left, under the Roblox buttons) toggles one draggable window: a title bar "Owner" with a
--   close button (drag by the title; the window stays on screen), dark translucent, one accent colour, rounded corners,
--   an 8 px grid, one UIScale by viewport (OwnerWindowLayout.scale), a short open / close tween. A sidebar (or a tab
--   row on a narrow screen) with 4 tabs, one tab's content at a time:
--   1. People: a search box (display name or @username), one row per player (display name + @username, the owner
--      marked) with a Player / Spectator toggle -> OwnerCommand { kind = "role", userId, role }; a count line
--      ("3 players · 1 spectating"). Live on join / leave / NetRole.
--      T-224 (replaces T-132's role lock): under each row a court picker drawn like the human's sketch ("net" over
--      1 2 3, then 4 5 6) and a None button -> OwnerCommand { kind = "spotlock", userId, spot } ("none" for None); the
--      server's NetSpotLock is highlighted, live on its change. A spot another player holds is refused here with a toast
--      (and by the server). Spot 6 (the serving spot) shows its tooltip as a toast on hover. The lock holds for the
--      server's lifetime (rejoins too); AutoPositions puts the player on his spot at every rally start.
--   2. Match: Bots (Off / Dummies / 1 / 3 / 6: Net.PracticeDummies) and Drills (Net.PracticeCommand) as segmented rows,
--      the server's values (Workspace NetPracticeOpponents / NetPracticeMode) highlighted; a status line.
--   3. Tools: Tuning, Hitbox editor, Ball physics (T-135), Heat map, Replay tiles; the camera tools close the window.
--   4. Report (T-120 part A, unchanged): an optional note box (<= 80 characters) and the "Bug!" button -> OwnerCommand
--      { kind = "mark", note? }. At most one press per Roles.MarkInterval (the server refuses a closer one too). The
--      server's { kind = "marked", recorded } reply toasts "Marked — the next report starts here" (or that the match
--      isn't recorded) and the note box clears. R-120: a press inside the cooldown sends nothing and toasts "Not marked —
--      too soon after the last mark"; the server's refusal ({ recorded = false, reason = "rate_limited" }) toasts the
--      same, keeps the note and clears the client cooldown. The last mark's text is also shown under the button.
-- * Every click answers with a toast: "Sent — …", then "Done — …" when the server's attribute holds the value, or
--   "Refused — the server kept …" after Roles.MenuAnswerTimeout; a client-side refusal says why (OwnerMenuModel).
-- * The window remembers its last tab, search text and dragged position for the session. While it is open the cursor is
--   free and the touch actions are off (InputController menu mode "Owner"). Esc (not while typing, ChatFocus; not under
--   the test input lock) or the close / Owner button closes it; it also closes when this player stops being the owner.
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.OwnerMenuDebug BindableFunction (command, a, b):
--   ("state") -> { visible, open, people = { { userId, name, role, isOwner, lock } }, opponents, drill, remote, lastToast,
--                  tab, search, shown, count, status, form, scale, position = { x, y }, size = { x, y }, lastMark }
--   ("open") / ("close") -> open
--   ("tab", name) -> selected (bad name: false) ; ("search", text) -> rows shown
--   ("role", userId, role) -> sent (the People toggle's handler)
--   ("spotlock", userId, lock) -> sent (T-224: a court-picker button's handler; lock "1" .. "6" | "none")
--   ("opponents", mode) / ("drill", mode) / ("tool", name) -> sent / done (the buttons' handlers)
--   ("mark", note?) -> sent (the Bug! button's handler; false while the cooldown runs)
-- The harness drives the menu only through this bridge while the test input lock is on (the lock banner swallows clicks).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local OwnerMenuModel = require(ReplicatedStorage.Shared.OwnerMenuModel)
local OwnerWindowLayout = require(ReplicatedStorage.Shared.OwnerWindowLayout)
local PracticeMath = require(ReplicatedStorage.Shared.PracticeMath)
local ChatFocus = require(script.Parent.Parent.ChatFocus)
local Toast = require(script.Parent.Parent.Toast)
local HeatMapController = require(script.Parent.HeatMapController)
local BallPhysicsController = require(script.Parent.BallPhysicsController)
local HitboxEditorController = require(script.Parent.HitboxEditorController)
local InputController = require(script.Parent.InputController)
local PracticeController = require(script.Parent.PracticeController)
local ReplayController = require(script.Parent.ReplayController)
local TuneMenuController = require(script.Parent.TuneMenuController)

type Item = OwnerWindowLayout.Item
type Rect = OwnerWindowLayout.Rect

local MENU_OWNER = "Owner"

-- Look (px / colours). The rectangles are OwnerWindowLayout's.
local BUTTON_POS = UDim2.fromOffset(8, 8)
local BUTTON_SIZE = UDim2.fromOffset(84, 32)
local RADIUS = 8
local TWEEN_TIME = 0.12 -- s, open / close
local TWEEN_FROM = 0.94 -- the window grows from this fraction of its scale
local COLOR_WINDOW = Color3.fromRGB(20, 22, 28)
local COLOR_BAR = Color3.fromRGB(28, 31, 39)
local COLOR_BUTTON = Color3.fromRGB(44, 48, 58)
local COLOR_ACCENT = Color3.fromRGB(64, 140, 255)
local COLOR_SPECTATOR = Color3.fromRGB(196, 140, 48)
local COLOR_DANGER = Color3.fromRGB(176, 52, 52)
local COLOR_TEXT = Color3.new(1, 1, 1)
local COLOR_DIM = Color3.fromRGB(160, 166, 178)

local OwnerMenuController = {}

local player = Players.LocalPlayer
local session = OwnerMenuModel.session()
local screen: ScreenGui? = nil
local ownerButton: TextButton? = nil
local window: Frame? = nil
local windowScale: UIScale? = nil
local layout: OwnerWindowLayout.Layout? = nil
local pages: { [string]: Frame } = {}
local tabButtons: { [string]: TextButton } = {}
local peopleList: ScrollingFrame? = nil
local countLabel: TextLabel? = nil
local statusLabel: TextLabel? = nil
local markLabel: TextLabel? = nil
local opponentButtons: { [string]: TextButton } = {}
local drillButtons: { [string]: TextButton } = {}
local open = false
local roleConnections: { [Player]: { RBXScriptConnection } } = {}
local noteBox: TextBox? = nil
local lastMark: number? = nil -- real time of the last Bug! press that was sent
local lastToast: string? = nil
local lastMarkText: string? = nil
local tween: Tween? = nil
local drag: { mouse: Vector2, x: number, y: number }? = nil

type Waiting = { pending: OwnerMenuModel.Pending, read: () -> unknown }
local waiting: { [string]: Waiting } = {}

local function isOwner(): boolean
	return OwnerMenuModel.isOwner(player.UserId, Workspace:GetAttribute(OwnerMenuModel.OWNER_ATTRIBUTE))
end

local function make<T>(className: string, props: { [string]: any }, parent: Instance?): T
	local inst = Instance.new(className :: any)
	for k, v in props do
		(inst :: any)[k] = v
	end
	inst.Parent = parent
	return inst :: any
end

local function corner(parent: Instance, radius: number?)
	make("UICorner", { CornerRadius = UDim.new(0, radius or 6) }, parent)
end

local function place(inst: GuiObject, r: Rect)
	inst.Position = UDim2.fromOffset(r.x, r.y)
	inst.Size = UDim2.fromOffset(r.w, r.h)
end

local function itemRect(items: { Item }, name: string): Rect
	for _, item in items do
		if item.name == name then
			return item.rect
		end
	end
	error(`OwnerWindowLayout has no item {name}`)
end

-- Every button: a hover outline (on top of AutoButtonColor's press shade).
local function button(text: string, size: UDim2, parent: Instance, onClick: () -> ()): TextButton
	local b: TextButton = make("TextButton", {
		Text = text,
		Size = size,
		BackgroundColor3 = COLOR_BUTTON,
		BorderSizePixel = 0,
		TextColor3 = COLOR_TEXT,
		Font = Enum.Font.GothamMedium,
		TextSize = 14,
		AutoButtonColor = true,
	}, parent)
	corner(b)
	local stroke: UIStroke = make("UIStroke", {
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = COLOR_ACCENT,
		Thickness = 1,
		Transparency = 1,
	}, b)
	b.MouseEnter:Connect(function()
		stroke.Transparency = 0.2
	end)
	b.MouseLeave:Connect(function()
		stroke.Transparency = 1
	end)
	b.Activated:Connect(onClick)
	return b
end

local function label(text: string, parent: Instance, props: { [string]: any }?): TextLabel
	local l: TextLabel = make("TextLabel", {
		Text = text,
		BackgroundTransparency = 1,
		TextColor3 = COLOR_DIM,
		Font = Enum.Font.Gotham,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, parent)
	local extra: { [string]: any } = props or {}
	for k, v in extra do
		(l :: any)[k] = v
	end
	return l
end

-- Feedback ----------------------------------------------------------------------------------------------------------

local function showToast(text: string)
	lastToast = text
	Toast.show(text)
end

local function setMarkLine(text: string)
	lastMarkText = text
	local l = markLabel
	if l then
		l.Text = text
	end
end

-- Settle one sent click: "Done — …" once the server's value holds it, "Refused — the server kept …" at the timeout.
local function check(key: string, entry: Waiting?)
	local w = waiting[key]
	if not w or (entry and w ~= entry) then
		return
	end
	local verdict, text =
		OwnerMenuModel.settle(w.pending, w.read(), GameClock.realNow(), Config.Roles.MenuAnswerTimeout)
	if verdict and text then
		waiting[key] = nil
		showToast(text)
	end
end

local function track(key: string, pending: OwnerMenuModel.Pending, read: () -> unknown)
	local entry: Waiting = { pending = pending, read = read }
	waiting[key] = entry
	local verdict = OwnerMenuModel.settle(pending, read(), pending.sentAt, Config.Roles.MenuAnswerTimeout)
	if verdict then
		check(key, entry) -- already the server's value: "Done" at once
		return
	end
	showToast(OwnerMenuModel.sentText(pending.kind, pending.want, pending.name))
	task.delay(Config.Roles.MenuAnswerTimeout, check, key, entry)
end

-- Handlers (the buttons and the debug bridge share them) -------------------------------------------------------------

local function commandRemote(): RemoteEvent?
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = folder and folder:FindFirstChild(OwnerMenuModel.COMMAND_REMOTE)
	return if remote and remote:IsA("RemoteEvent") then remote else nil
end

-- A People toggle: OwnerCommand { kind = "role", userId, role }, then the toast follows the target's NetRole.
local function sendRole(userId: unknown, role: unknown): boolean
	if not isOwner() then
		showToast(OwnerMenuModel.refusedText("not_owner"))
		return false
	end
	local payload = OwnerMenuModel.roleCommand(userId, role)
	if not payload then
		showToast(OwnerMenuModel.refusedText("bad_choice"))
		return false
	end
	local target = Players:GetPlayerByUserId(payload.userId)
	if not target then
		showToast(OwnerMenuModel.refusedText("no_player"))
		return false
	end
	local remote = commandRemote()
	if not remote then
		showToast(OwnerMenuModel.refusedText("no_remote"))
		return false
	end
	remote:FireServer(payload)
	local pending = OwnerMenuModel.pending("role", payload.role, GameClock.realNow(), target.DisplayName)
	track(`role:{payload.userId}`, pending, function(): unknown
		return target:GetAttribute(OwnerMenuModel.ROLE_ATTRIBUTE)
	end)
	return true
end

-- A Match segment: the explicit value to PracticeController, then the toast follows the server's attribute.
-- T-224: every player's spot lock as People rows (for the one-player-per-spot check).
local function lockRows(): { OwnerMenuModel.PersonRow }
	local list: { OwnerMenuModel.PersonIn } = {}
	for _, p in Players:GetPlayers() do
		table.insert(list, {
			userId = p.UserId,
			name = p.DisplayName,
			role = nil,
			lock = p:GetAttribute(OwnerMenuModel.LOCK_ATTRIBUTE),
		})
	end
	return OwnerMenuModel.people(list, nil)
end

-- T-224: a court-picker button: OwnerCommand { kind = "spotlock", userId, spot }, then the toast follows NetSpotLock.
-- A spot another player holds is refused here (the server refuses it too).
local function sendLock(userId: unknown, lock: unknown): boolean
	if not isOwner() then
		showToast(OwnerMenuModel.refusedText("not_owner"))
		return false
	end
	local payload = OwnerMenuModel.lockCommand(userId, lock)
	if not payload then
		showToast(OwnerMenuModel.refusedText("bad_choice"))
		return false
	end
	local target = Players:GetPlayerByUserId(payload.userId)
	if not target then
		showToast(OwnerMenuModel.refusedText("no_player"))
		return false
	end
	local want = OwnerMenuModel.lockOf(payload.spot)
	local holder = OwnerMenuModel.spotHolder(lockRows(), payload.userId, want)
	if holder then
		showToast(OwnerMenuModel.spotTakenText(want, holder.name))
		return false
	end
	local remote = commandRemote()
	if not remote then
		showToast(OwnerMenuModel.refusedText("no_remote"))
		return false
	end
	remote:FireServer(payload)
	local pending = OwnerMenuModel.pending("spotlock", want, GameClock.realNow(), target.DisplayName)
	track(`spotlock:{payload.userId}`, pending, function(): unknown
		return target:GetAttribute(OwnerMenuModel.LOCK_ATTRIBUTE)
	end)
	return true
end

local function sendPractice(kind: "opponents" | "drill", value: unknown): boolean
	if not isOwner() then
		showToast(OwnerMenuModel.refusedText("not_owner"))
		return false
	end
	local list = if kind == "opponents" then OwnerMenuModel.OPPONENTS else OwnerMenuModel.DRILLS
	if not OwnerMenuModel.isChoice(list, value) then
		showToast(OwnerMenuModel.refusedText("bad_choice"))
		return false
	end
	local ok = if kind == "opponents"
		then PracticeController:SetOpponents(value)
		else PracticeController:SetDrill(value)
	if not ok then
		showToast(OwnerMenuModel.refusedText("unavailable"))
		return false
	end
	track(kind, OwnerMenuModel.pending(kind, value :: string, GameClock.realNow()), function(): unknown
		return if kind == "opponents"
			then PracticeController:ServerOpponents()
			else PracticeController:ServerMode()
	end)
	return true
end

-- T-120 part A: the Bug! button. Sends { kind = "mark", note? } unless the cooldown runs or the remote is missing.
-- R-120: a press inside the cooldown sends nothing but says so (the note stays for the next press).
local function sendMark(text: unknown): boolean
	local now = GameClock.realNow()
	local remote = commandRemote()
	if not remote or not isOwner() then
		showToast(OwnerMenuModel.refusedText(if remote then "not_owner" else "no_remote"))
		return false
	end
	if not OwnerMenuModel.markReady(lastMark, now, Config.Roles.MarkInterval) then
		setMarkLine(OwnerMenuModel.MARK_TOO_SOON)
		showToast(OwnerMenuModel.MARK_TOO_SOON)
		return false
	end
	lastMark = now
	remote:FireServer(OwnerMenuModel.markCommand(text))
	showToast("Sent — Bug! mark")
	return true
end

local function onReply(reply: unknown)
	local text, keepNote = OwnerMenuModel.markReplyText(reply)
	if not text then
		return
	end
	setMarkLine(text)
	showToast(text)
	if keepNote then
		lastMark = nil -- R-120: the server refused it, so nothing was marked: the next press goes to the server
	end
	local box = noteBox
	if box and not keepNote then
		box.Text = ""
	end
end

-- Window ------------------------------------------------------------------------------------------------------------

local function viewport(): Vector2
	local s = screen
	local size = if s then s.AbsoluteSize else Vector2.zero
	if size.X <= 0 or size.Y <= 0 then
		local camera = Workspace.CurrentCamera
		size = if camera then camera.ViewportSize else Vector2.new(1280, 720)
	end
	return size
end

-- Put the window at the session's position (centred when never dragged), kept on screen.
local function placeWindow()
	local w, l = window, layout
	if not w or not l then
		return
	end
	local vp = viewport()
	local ww, wh = l.width * l.scale, l.height * l.scale
	local x, y = OwnerWindowLayout.place(session.position, ww, wh, vp.X, vp.Y)
	w.Position = UDim2.fromOffset(x + ww / 2, y + wh / 2) -- AnchorPoint 0.5: the open tween grows from the centre
end

local function windowTopLeft(): (number, number)
	local w, l = window, layout
	if not w or not l then
		return 0, 0
	end
	return w.Position.X.Offset - l.width * l.scale / 2, w.Position.Y.Offset - l.height * l.scale / 2
end

local function playTween(to: number, after: (() -> ())?)
	local s = windowScale
	if not s then
		return
	end
	local old = tween
	if old then
		old:Cancel()
	end
	local t =
		TweenService:Create(s, TweenInfo.new(TWEEN_TIME, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Scale = to,
		})
	tween = t
	if after then
		t.Completed:Connect(function(state: Enum.PlaybackState)
			if state == Enum.PlaybackState.Completed then
				after()
			end
		end)
	end
	t:Play()
end

local function setOpen(value: boolean)
	value = value and isOwner()
	if value == open then
		return
	end
	open = value
	local w, s, l = window, windowScale, layout
	if w and s and l then
		if value then
			placeWindow()
			w.Visible = true
			s.Scale = l.scale * TWEEN_FROM
			playTween(l.scale, nil)
		else
			drag = nil
			playTween(l.scale * TWEEN_FROM, function()
				if not open then
					w.Visible = false
				end
			end)
		end
	end
	InputController:SetMenuOpen(value, MENU_OWNER)
end

local function useTool(name: unknown): boolean
	if not OwnerMenuModel.isChoice(OwnerMenuModel.TOOLS, name) then
		showToast(OwnerMenuModel.toolText(name, false, nil))
		return false
	end
	if OwnerMenuModel.CAMERA_TOOLS[name :: string] then
		setOpen(false) -- the editor / the replay take the camera and the mouse
	end
	local ok: boolean, after: unknown = false, nil
	if name == "Tuning" then
		ok = TuneMenuController:Toggle()
		after = TuneMenuController:IsOpen()
	elseif name == "HitboxEditor" then
		if BallPhysicsController:IsOpen() then
			BallPhysicsController:Toggle() -- one camera tool at a time
		end
		ok = HitboxEditorController:Toggle()
		after = HitboxEditorController:IsOpen()
	elseif name == "BallPhysics" then
		if HitboxEditorController:IsOpen() then
			HitboxEditorController:Toggle() -- one camera tool at a time
		end
		ok = BallPhysicsController:Toggle()
		after = BallPhysicsController:IsOpen()
	elseif name == "HeatMap" then
		after = HeatMapController:Cycle()
		ok = true
	elseif name == "Replay" then
		ReplayController:Toggle()
		ok = true
		after = ReplayController:GetState() ~= "closed"
	end
	showToast(OwnerMenuModel.toolText(name, ok, after))
	return ok
end

-- Rendering ----------------------------------------------------------------------------------------------------------

local function peopleRows(): { OwnerMenuModel.PersonRow }
	local list: { OwnerMenuModel.PersonIn } = {}
	for _, p in Players:GetPlayers() do
		table.insert(list, {
			userId = p.UserId,
			name = p.DisplayName,
			username = p.Name,
			role = p:GetAttribute(OwnerMenuModel.ROLE_ATTRIBUTE),
			lock = p:GetAttribute(OwnerMenuModel.LOCK_ATTRIBUTE),
		})
	end
	return OwnerMenuModel.people(list, Workspace:GetAttribute(OwnerMenuModel.OWNER_ATTRIBUTE))
end

local function renderPeople()
	local list = peopleList
	if not list then
		return
	end
	for _, child in list:GetChildren() do
		if child:IsA("Frame") then
			child:Destroy()
		end
	end
	local all = peopleRows()
	local shown = OwnerMenuModel.filterPeople(all, session.search)
	local count = countLabel
	if count then
		count.Text = OwnerMenuModel.countLine(all, #shown)
	end
	local hasRemote = commandRemote() ~= nil
	local l = layout
	local items = OwnerWindowLayout.personRow(if l then l.content.w else list.Size.X.Offset)
	for i, row in shown do
		local line: Frame = make("Frame", {
			Name = tostring(row.userId),
			Size = UDim2.new(1, 0, 0, OwnerWindowLayout.ROW_HEIGHT),
			BackgroundColor3 = COLOR_BAR,
			BackgroundTransparency = 0.3,
			BorderSizePixel = 0,
			LayoutOrder = i,
		}, list)
		corner(line)
		local you = if row.userId == player.UserId then " (you)" else ""
		place(
			label(row.name .. you, line, {
				Name = "DisplayName",
				TextColor3 = COLOR_TEXT,
				Font = Enum.Font.GothamMedium,
				RichText = false,
			}),
			itemRect(items, "Name")
		)
		local handle = if row.username then `@{row.username}` else ""
		place(
			label(if row.isOwner then `{handle}  ·  OWNER` else handle, line, {
				Name = "Username",
				TextSize = 12,
				TextColor3 = if row.isOwner then COLOR_ACCENT else COLOR_DIM,
			}),
			itemRect(items, "Username")
		)
		for _, role in { "Player", "Spectator" } do
			local active = row.role == role
			local half = button(role, UDim2.fromOffset(0, 0), line, function()
				sendRole(row.userId, role)
			end)
			half.Name = role
			place(half, itemRect(items, role))
			half.TextSize = 13
			half.BackgroundColor3 = if not active
				then COLOR_BUTTON
				elseif role == "Spectator" then COLOR_SPECTATOR
				else COLOR_ACCENT
			half.Active = hasRemote
			half.AutoButtonColor = hasRemote
		end
		-- T-224: the court picker ("net" over 1 2 3, then 4 5 6) and None
		place(
			label("Spot lock", line, {
				Name = "SpotLabel",
				TextSize = 12,
				TextColor3 = COLOR_DIM,
			}),
			itemRect(items, "SpotLabel")
		)
		place(
			label("6 serves", line, {
				Name = "SpotHint",
				TextSize = 11,
				TextColor3 = COLOR_DIM,
			}),
			itemRect(items, "SpotHint")
		)
		place(
			label("net", line, {
				Name = "NetLabel",
				TextSize = 11,
				TextColor3 = COLOR_TEXT,
				TextXAlignment = Enum.TextXAlignment.Center,
				BackgroundColor3 = COLOR_BUTTON,
				BackgroundTransparency = 0.2,
			}),
			itemRect(items, "NetLabel")
		)
		for k, choice in OwnerMenuModel.SPOTS do
			local seg = button(choice.label, UDim2.fromOffset(0, 0), line, function()
				sendLock(row.userId, choice.value)
			end)
			local itemName = if choice.value == "none" then "SpotNone" else `Spot{k}`
			seg.Name = itemName
			place(seg, itemRect(items, itemName))
			seg.TextSize = 13
			seg.BackgroundColor3 = if row.lock == choice.value then COLOR_ACCENT else COLOR_BUTTON
			seg.Active = hasRemote
			seg.AutoButtonColor = hasRemote
			if choice.value == "6" then
				seg.MouseEnter:Connect(function()
					showToast(OwnerMenuModel.SPOT6_TIP)
				end)
			end
		end
	end
end

local function renderPractice()
	local opponents = PracticeController:ServerOpponents()
	for _, seg in OwnerMenuModel.segments(OwnerMenuModel.OPPONENTS, opponents) do
		local b = opponentButtons[seg.value]
		if b then
			b.BackgroundColor3 = if seg.active then COLOR_ACCENT else COLOR_BUTTON
		end
	end
	local mode = PracticeController:ServerMode()
	for _, seg in OwnerMenuModel.segments(OwnerMenuModel.DRILLS, mode) do
		local b = drillButtons[seg.value]
		if b then
			b.BackgroundColor3 = if seg.active then COLOR_ACCENT else COLOR_BUTTON
		end
	end
	local status = statusLabel
	if status then
		status.Text = OwnerMenuModel.matchStatus(opponents, mode)
	end
	check("opponents", nil)
	check("drill", nil)
end

local function renderTabs()
	for name, page in pages do
		page.Visible = name == session.tab
	end
	for name, b in tabButtons do
		local active = name == session.tab
		b.BackgroundColor3 = if active then COLOR_ACCENT else COLOR_BUTTON
		b.BackgroundTransparency = if active then 0 else 0.4
	end
end

local function selectTab(tab: unknown): boolean
	if not OwnerMenuModel.selectTab(session, tab) then
		return false
	end
	renderTabs()
	return true
end

local function applyOwner()
	local b = ownerButton
	local owner = isOwner()
	if b then
		b.Visible = owner
	end
	if not owner then
		setOpen(false)
	end
	renderPeople()
end

local function buildPeople(page: Frame, items: { Item })
	local search: TextBox = make("TextBox", {
		Name = "Search",
		BackgroundColor3 = COLOR_BUTTON,
		BorderSizePixel = 0,
		ClearTextOnFocus = false,
		PlaceholderText = "Search name or @username",
		PlaceholderColor3 = COLOR_DIM,
		Text = session.search,
		TextColor3 = COLOR_TEXT,
		Font = Enum.Font.Gotham,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, page)
	place(search, itemRect(items, "Search"))
	corner(search)
	make("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, search)
	search:GetPropertyChangedSignal("Text"):Connect(function()
		session.search = search.Text
		renderPeople()
	end)
	local count = label("", page, { Name = "Count", TextSize = 13 })
	place(count, itemRect(items, "Count"))
	countLabel = count
	local list: ScrollingFrame = make("ScrollingFrame", {
		Name = "People",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = OwnerWindowLayout.SCROLLBAR,
		ScrollBarImageColor3 = COLOR_DIM,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	}, page)
	place(list, itemRect(items, "List"))
	make("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, list)
	peopleList = list
end

local function segmentRow(
	page: Frame,
	items: { Item },
	prefix: string,
	list: { OwnerMenuModel.Choice },
	into: { [string]: TextButton },
	onClick: (string) -> ()
)
	for i, c in list do
		local b = button(c.label, UDim2.fromOffset(0, 0), page, function()
			onClick(c.value)
		end)
		b.Name = c.value
		b.TextSize = 13
		place(b, itemRect(items, `{prefix}{i}`))
		into[c.value] = b
	end
end

local function buildMatch(page: Frame, items: { Item })
	place(label("BOTS", page, { Font = Enum.Font.GothamBold, TextSize = 12 }), itemRect(items, "BotsLabel"))
	place(
		label("DRILLS", page, { Font = Enum.Font.GothamBold, TextSize = 12 }),
		itemRect(items, "DrillsLabel")
	)
	table.clear(opponentButtons)
	table.clear(drillButtons)
	if Config.Practice.Enabled then
		segmentRow(page, items, "Bots", OwnerMenuModel.OPPONENTS, opponentButtons, function(value: string)
			sendPractice("opponents", value)
		end)
		segmentRow(page, items, "Drills", OwnerMenuModel.DRILLS, drillButtons, function(value: string)
			sendPractice("drill", value)
		end)
	end
	local status = label("", page, { Name = "Status", TextColor3 = COLOR_TEXT })
	place(status, itemRect(items, "Status"))
	statusLabel = status
end

local function buildTools(page: Frame, items: { Item })
	for i, c in OwnerMenuModel.TOOLS do
		local tile = button("", UDim2.fromOffset(0, 0), page, function()
			useTool(c.value)
		end)
		tile.Name = c.value
		place(tile, itemRect(items, `Tool{i}`))
		local w = tile.Size.X.Offset
		place(
			label(c.label, tile, { TextColor3 = COLOR_TEXT, Font = Enum.Font.GothamBold, TextSize = 16 }),
			{ x = 12, y = 12, w = w - 24, h = 24 }
		)
		place(
			label(OwnerMenuModel.TOOL_INFO[c.value] or "", tile, {
				TextSize = 12,
				TextWrapped = true,
				TextTruncate = Enum.TextTruncate.None,
				TextYAlignment = Enum.TextYAlignment.Top,
			}),
			{ x = 12, y = 44, w = w - 24, h = 40 }
		)
	end
end

local function buildReport(page: Frame, items: { Item })
	place(
		label("NOTE (optional, up to 80 characters)", page, { Font = Enum.Font.GothamBold, TextSize = 12 }),
		itemRect(items, "NoteLabel")
	)
	local box: TextBox = make("TextBox", {
		Name = "Note",
		BackgroundColor3 = COLOR_BUTTON,
		BorderSizePixel = 0,
		ClearTextOnFocus = false,
		PlaceholderText = "What went wrong? (optional)",
		PlaceholderColor3 = COLOR_DIM,
		Text = if noteBox then (noteBox :: TextBox).Text else "",
		TextColor3 = COLOR_TEXT,
		Font = Enum.Font.Gotham,
		TextSize = 14,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, page)
	place(box, itemRect(items, "Note"))
	corner(box)
	make("UIPadding", { PaddingLeft = UDim.new(0, 10), PaddingRight = UDim.new(0, 10) }, box)
	box:GetPropertyChangedSignal("Text"):Connect(function()
		local cut = OwnerMenuModel.markCommand(box.Text).note -- keep the box within what the server takes
		if utf8.len(box.Text) ~= nil and (utf8.len(box.Text) :: number) > OwnerMenuModel.MARK_NOTE_MAX then
			box.Text = cut or ""
		end
	end)
	noteBox = box
	local bug = button("Bug!", UDim2.fromOffset(0, 0), page, function()
		sendMark(box.Text)
	end)
	bug.Name = "BugButton"
	place(bug, itemRect(items, "Bug"))
	bug.BackgroundColor3 = COLOR_DANGER
	local line = label(lastMarkText or "No mark yet this session", page, {
		Name = "LastMark",
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		TextYAlignment = Enum.TextYAlignment.Top,
	})
	place(line, itemRect(items, "LastMark"))
	markLabel = line
end

-- (Re)build the window for this viewport. Kept across a rebuild: tab, search, position, note text, open.
local function buildWindow()
	local s = screen
	if not s then
		return
	end
	local old = window
	local vp = viewport()
	local l = OwnerWindowLayout.compute(vp.X, vp.Y)
	layout = l
	local w: Frame = make("Frame", {
		Name = "Window",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(l.width, l.height),
		BackgroundColor3 = COLOR_WINDOW,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		Active = true, -- clicks on the window's background don't fall through to the game
		Visible = open,
	}, s)
	corner(w, RADIUS)
	make("UIStroke", { Color = COLOR_BUTTON, Thickness = 1, Transparency = 0.2 }, w)
	local sc: UIScale = make("UIScale", { Scale = l.scale }, w)
	windowScale = sc

	local bar: Frame = make("Frame", {
		Name = "TitleBar",
		Size = UDim2.new(1, 0, 0, OwnerWindowLayout.TITLE_HEIGHT),
		BackgroundColor3 = COLOR_BAR,
		BorderSizePixel = 0,
		Active = true,
	}, w)
	corner(bar, RADIUS)
	place(
		label(OwnerMenuModel.TITLE, bar, {
			Name = "Title",
			TextColor3 = COLOR_TEXT,
			Font = Enum.Font.GothamBold,
			TextSize = 16,
		}),
		itemRect(l.frame, "Title")
	)
	local close = button("×", UDim2.fromOffset(0, 0), bar, function()
		setOpen(false)
	end)
	close.Name = "Close"
	close.BackgroundTransparency = 1
	place(close, itemRect(l.frame, "Close"))
	bar.InputBegan:Connect(function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			local x, y = windowTopLeft()
			drag = { mouse = Vector2.new(input.Position.X, input.Position.Y), x = x, y = y }
		end
	end)

	table.clear(tabButtons)
	for _, info in OwnerMenuModel.TABS do
		local b = button(`{info.glyph}   {info.label}`, UDim2.fromOffset(0, 0), w, function()
			selectTab(info.value)
		end)
		b.Name = `Tab{info.value}`
		b.TextXAlignment = if l.form == "wide" then Enum.TextXAlignment.Left else Enum.TextXAlignment.Center
		if l.form == "wide" then
			make("UIPadding", { PaddingLeft = UDim.new(0, 12) }, b)
		end
		place(b, itemRect(l.frame, `Tab{info.value}`))
		tabButtons[info.value] = b
	end

	table.clear(pages)
	for _, info in OwnerMenuModel.TABS do
		local page: Frame = make("Frame", {
			Name = info.value,
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
		}, w)
		pages[info.value] = page
		local items = l.tabs[info.value]
		if info.value == "People" then
			buildPeople(page, items)
		elseif info.value == "Match" then
			buildMatch(page, items)
		elseif info.value == "Tools" then
			buildTools(page, items)
		else
			buildReport(page, items)
		end
	end

	if old then
		old:Destroy()
	end
	window = w
	placeWindow()
	renderTabs()
	renderPeople()
	renderPractice()
end

-- A viewport change: a new form rebuilds the window, otherwise only its scale and place follow.
local function onViewport()
	local l = layout
	local vp = viewport()
	if not l or OwnerWindowLayout.form(vp.X) ~= l.form then
		buildWindow()
		return
	end
	l.scale = OwnerWindowLayout.scale(vp.X, vp.Y, l.form)
	local sc = windowScale
	if sc then
		local t = tween
		if t then
			t:Cancel()
		end
		sc.Scale = l.scale
	end
	placeWindow()
end

local function build()
	local s: ScreenGui = make("ScreenGui", {
		Name = "NetOwnerMenu",
		ResetOnSpawn = false,
		DisplayOrder = 60,
	}, nil)
	screen = s
	local b = button("Owner", BUTTON_SIZE, s, function()
		setOpen(not open)
	end)
	b.Name = "OwnerButton"
	b.Position = BUTTON_POS
	b.BackgroundColor3 = COLOR_WINDOW
	b.Visible = false
	ownerButton = b
	s.Parent = player:WaitForChild("PlayerGui")
	buildWindow()
	s:GetPropertyChangedSignal("AbsoluteSize"):Connect(onViewport)
end

local function onDragMove(input: InputObject)
	local d, l = drag, layout
	if not d or not l or not open then
		return
	end
	if
		input.UserInputType ~= Enum.UserInputType.MouseMovement
		and input.UserInputType ~= Enum.UserInputType.Touch
	then
		return
	end
	local vp = viewport()
	local x, y = OwnerWindowLayout.place(
		{ x = d.x + input.Position.X - d.mouse.X, y = d.y + input.Position.Y - d.mouse.Y },
		l.width * l.scale,
		l.height * l.scale,
		vp.X,
		vp.Y
	)
	session.position = { x = x, y = y }
	placeWindow()
end

local function watchRole(p: Player)
	if roleConnections[p] then
		return
	end
	roleConnections[p] = {
		p:GetAttributeChangedSignal(OwnerMenuModel.ROLE_ATTRIBUTE):Connect(function()
			renderPeople()
			check(`role:{p.UserId}`, nil)
		end),
		p:GetAttributeChangedSignal(OwnerMenuModel.LOCK_ATTRIBUTE):Connect(function() -- T-224
			renderPeople()
			check(`spotlock:{p.UserId}`, nil)
		end),
	}
end

local function bridge()
	local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
	folder.Name = "NetDebugClient"
	folder.Parent = ReplicatedStorage
	local fn = Instance.new("BindableFunction")
	fn.Name = "OwnerMenuDebug"
	fn.OnInvoke = function(command: unknown, a: unknown, b: unknown): any
		if command == "open" then
			setOpen(true)
			return open
		elseif command == "close" then
			setOpen(false)
			return open
		elseif command == "tab" then
			return selectTab(a)
		elseif command == "search" then
			session.search = if type(a) == "string" then a else ""
			local box = (pages.People and pages.People:FindFirstChild("Search")) :: TextBox?
			if box then
				box.Text = session.search
			end
			renderPeople()
			return #OwnerMenuModel.filterPeople(peopleRows(), session.search)
		elseif command == "role" then
			return sendRole(a, b)
		elseif command == "spotlock" then
			return sendLock(a, b)
		elseif command == "opponents" then
			return sendPractice("opponents", a)
		elseif command == "drill" then
			return sendPractice("drill", a)
		elseif command == "tool" then
			return useTool(a)
		elseif command == "mark" then
			return sendMark(a)
		elseif command == "state" then
			local all = peopleRows()
			local people = {}
			for _, row in all do
				table.insert(people, {
					userId = row.userId,
					name = row.name,
					role = row.role,
					isOwner = row.isOwner,
					lock = row.lock,
				})
			end
			local shown = OwnerMenuModel.filterPeople(all, session.search)
			local ob = ownerButton
			local l = layout
			local x, y = windowTopLeft()
			local opponents =
				PracticeMath.asOpponents(Workspace:GetAttribute(PracticeMath.OPPONENTS_ATTRIBUTE))
			local drill = PracticeMath.asMode(Workspace:GetAttribute(PracticeMath.MODE_ATTRIBUTE))
			return {
				visible = ob ~= nil and ob.Visible,
				open = open,
				people = people,
				opponents = opponents,
				drill = drill,
				remote = commandRemote() ~= nil,
				lastToast = lastToast,
				lastMark = lastMarkText,
				tab = session.tab,
				search = session.search,
				shown = #shown,
				count = OwnerMenuModel.countLine(all, #shown),
				status = OwnerMenuModel.matchStatus(opponents, drill),
				form = l and l.form,
				scale = l and l.scale,
				position = { x = x, y = y },
				size = l and { x = l.width * l.scale, y = l.height * l.scale },
			}
		end
		error(
			'OwnerMenuDebug("state" | "open" | "close" | "tab", name | "search", text | "role", userId, role | "spotlock", userId, lock | "opponents", m | "drill", m | "tool", name | "mark", note?)'
		)
	end
	fn.Parent = folder
end

function OwnerMenuController:IsOpen(): boolean
	return open
end

function OwnerMenuController:Init() end

function OwnerMenuController:Start()
	build()
	Workspace:GetAttributeChangedSignal(OwnerMenuModel.OWNER_ATTRIBUTE):Connect(applyOwner)
	Workspace:GetAttributeChangedSignal(PracticeMath.OPPONENTS_ATTRIBUTE):Connect(renderPractice)
	Workspace:GetAttributeChangedSignal(PracticeMath.MODE_ATTRIBUTE):Connect(renderPractice)
	for _, p in Players:GetPlayers() do
		watchRole(p)
	end
	Players.PlayerAdded:Connect(function(p: Player)
		watchRole(p)
		renderPeople()
	end)
	Players.PlayerRemoving:Connect(function(p: Player)
		local list = roleConnections[p]
		if list then
			for _, c in list do
				c:Disconnect()
			end
			roleConnections[p] = nil
		end
		task.defer(renderPeople)
	end)
	-- The OwnerCommand remote may appear after Start (part B creates it at server boot); re-render the switches then.
	task.spawn(function()
		local folder = ReplicatedStorage:WaitForChild("Remotes", 30)
		if folder then
			folder.ChildAdded:Connect(function(child: Instance)
				if child.Name == OwnerMenuModel.COMMAND_REMOTE then
					renderPeople()
				end
			end)
			-- T-120 part A: the server's answer to a Bug! mark
			local remote = folder:WaitForChild(OwnerMenuModel.COMMAND_REMOTE, 30)
			if remote and remote:IsA("RemoteEvent") then
				remote.OnClientEvent:Connect(onReply)
			end
		end
	end)
	UserInputService.InputBegan:Connect(function(input: InputObject)
		if
			input.KeyCode == Enum.KeyCode.Escape
			and OwnerMenuModel.escCloses(open, InputController:IsInputLocked(), ChatFocus.typing())
		then
			setOpen(false)
		end
	end)
	UserInputService.InputChanged:Connect(onDragMove)
	UserInputService.InputEnded:Connect(function(input: InputObject)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
		then
			drag = nil
		end
	end)
	applyOwner()
	renderPractice()
	if RunService:IsStudio() then
		bridge()
	end
end

return OwnerMenuController
