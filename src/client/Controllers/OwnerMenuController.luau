--!strict
-- OwnerMenuController (T-118 part A, GDD 2b): the owner's button and menu. Pure side: shared/OwnerMenuModel.
--
-- * Who sees it: only the owner, i.e. while LocalPlayer.UserId == Workspace.NetOwnerUserId (the server decides and sets
--   it: OwnerService; it can change when the Studio owner leaves). No key opens it. Everyone else has no button, and the
--   server refuses their owner requests anyway (owner_only).
-- * One small ScreenGui, top-left under the Roblox buttons: the "Owner" button toggles one panel with three sections:
--   1. People: every player, a Player / Spectator switch each -> OwnerCommand { kind = "role", userId, role }. The list
--      refreshes on join / leave and on every NetRole change.
--   2. Bots and drills: the 5 opponent choices (Net.PracticeDummies) and the 6 drills (Net.PracticeCommand), each an
--      explicit value; the server's current values (Workspace NetPracticeOpponents / NetPracticeMode) are highlighted.
--   3. Tools: Tuning, Hitbox editor, Heat map, Replay: their existing panels (TuneMenuController:Toggle, ...).
--   4. Report (T-120 part A): an optional note box (<= 80 characters) and the "Bug!" button -> OwnerCommand
--      { kind = "mark", note? }: the server writes a `mark` event into the match recording. At most one press per
--      Roles.MarkInterval (the server refuses a closer one too). The server's { kind = "marked", recorded } reply shows
--      the toast "Marked — the next report starts here" (or that the match isn't being recorded); the note box clears.
--      R-120: a press inside the cooldown sends nothing and toasts "Not marked — too soon after the last mark"; the
--      server's refusal ({ recorded = false, reason = "rate_limited" }) toasts the same, keeps the note and clears the
--      client cooldown (nothing was marked, so the next press is sent and the server decides).
-- * While the panel is open the cursor is free and the touch actions are off (InputController menu mode "Owner"). Esc
--   (not while typing, ChatFocus) or the button closes it; it also closes when this player stops being the owner.
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.OwnerMenuDebug BindableFunction (command, a, b):
--   ("state") -> { visible, open, people = { { userId, name, role, isOwner } }, opponents, drill, remote }
--   ("open") / ("close") -> open
--   ("role", userId, role) -> sent (the People switch's handler)
--   ("opponents", mode) / ("drill", mode) / ("tool", name) -> sent / done (the buttons' handlers)
--   ("mark", note?) -> sent (the Bug! button's handler; false while the cooldown runs); ("state").lastToast = the last
--   mark toast text
-- The harness drives the menu only through this bridge while the test input lock is on (the lock banner swallows clicks).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local OwnerMenuModel = require(ReplicatedStorage.Shared.OwnerMenuModel)
local PracticeMath = require(ReplicatedStorage.Shared.PracticeMath)
local ChatFocus = require(script.Parent.Parent.ChatFocus)
local Toast = require(script.Parent.Parent.Toast)
local HeatMapController = require(script.Parent.HeatMapController)
local HitboxEditorController = require(script.Parent.HitboxEditorController)
local InputController = require(script.Parent.InputController)
local PracticeController = require(script.Parent.PracticeController)
local ReplayController = require(script.Parent.ReplayController)
local TuneMenuController = require(script.Parent.TuneMenuController)

local MENU_OWNER = "Owner"

-- Layout (px). Top-left, under the Roblox buttons (the ScreenGui keeps the top-bar inset).
local BUTTON_POS = UDim2.fromOffset(8, 8)
local BUTTON_SIZE = UDim2.fromOffset(84, 28)
local PANEL_POS = UDim2.fromOffset(8, 42)
local PANEL_WIDTH = 320
local ROW_HEIGHT = 26
local CHOICE_HEIGHT = 24
local PAD = 6
local COLOR_PANEL = Color3.fromRGB(24, 26, 32)
local COLOR_BUTTON = Color3.fromRGB(52, 56, 66)
local COLOR_ON = Color3.fromRGB(46, 120, 210)
local COLOR_SPECTATOR = Color3.fromRGB(150, 110, 40)
local COLOR_TEXT = Color3.new(1, 1, 1)
local COLOR_DIM = Color3.fromRGB(170, 175, 185)

local OwnerMenuController = {}

local player = Players.LocalPlayer
local ownerButton: TextButton? = nil
local panel: Frame? = nil
local peopleList: Frame? = nil
local opponentButtons: { [string]: TextButton } = {}
local drillButtons: { [string]: TextButton } = {}
local open = false
local roleConnections: { [Player]: RBXScriptConnection } = {}
local noteBox: TextBox? = nil
local lastMark: number? = nil -- real time of the last Bug! press that was sent
local lastToast: string? = nil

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

local function corner(parent: Instance)
	make("UICorner", { CornerRadius = UDim.new(0, 4) }, parent)
end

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
	b.Activated:Connect(onClick)
	return b
end

local function header(text: string, order: number, parent: Instance)
	make("TextLabel", {
		Text = text,
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundTransparency = 1,
		TextColor3 = COLOR_DIM,
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		LayoutOrder = order,
	}, parent)
end

-- A wrapping row of equal choice buttons.
local function choiceGrid(order: number, parent: Instance, cellWidth: number): Frame
	local frame: Frame = make("Frame", {
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = order,
	}, parent)
	make("UIGridLayout", {
		CellSize = UDim2.fromOffset(cellWidth, CHOICE_HEIGHT),
		CellPadding = UDim2.fromOffset(4, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, frame)
	return frame
end

-- Handlers (the buttons and the debug bridge share them) -------------------------------------------------------------

local function commandRemote(): RemoteEvent?
	local folder = ReplicatedStorage:FindFirstChild("Remotes")
	local remote = folder and folder:FindFirstChild(OwnerMenuModel.COMMAND_REMOTE)
	return if remote and remote:IsA("RemoteEvent") then remote else nil
end

local function sendRole(userId: unknown, role: unknown): boolean
	local payload = OwnerMenuModel.roleCommand(userId, role)
	local remote = commandRemote()
	if not payload or not remote then
		return false
	end
	remote:FireServer(payload)
	return true
end

local function showToast(text: string)
	lastToast = text
	Toast.show(text)
end

-- T-120 part A: the Bug! button. Sends { kind = "mark", note? } unless the cooldown runs or the remote is missing.
-- R-120: a press inside the cooldown sends nothing but says so (the note stays for the next press).
local function sendMark(text: unknown): boolean
	local now = GameClock.realNow()
	local remote = commandRemote()
	if not remote or not isOwner() then
		return false
	end
	if not OwnerMenuModel.markReady(lastMark, now, Config.Roles.MarkInterval) then
		showToast(OwnerMenuModel.MARK_TOO_SOON)
		return false
	end
	lastMark = now
	remote:FireServer(OwnerMenuModel.markCommand(text))
	return true
end

local function onReply(reply: unknown)
	local text, keepNote = OwnerMenuModel.markReplyText(reply)
	if not text then
		return
	end
	showToast(text)
	if keepNote then
		lastMark = nil -- R-120: the server refused it, so nothing was marked: the next press goes to the server
	end
	local box = noteBox
	if box and not keepNote then
		box.Text = ""
	end
end

local function setOpen(value: boolean)
	value = value and isOwner()
	if value == open then
		return
	end
	open = value
	local p = panel
	if p then
		p.Visible = value
	end
	InputController:SetMenuOpen(value, MENU_OWNER)
end

local function useTool(name: unknown): boolean
	if name == "Tuning" then
		return TuneMenuController:Toggle()
	elseif name == "HitboxEditor" then
		setOpen(false) -- the editor takes the camera and the mouse
		return HitboxEditorController:Toggle()
	elseif name == "HeatMap" then
		HeatMapController:Cycle()
		return true
	elseif name == "Replay" then
		setOpen(false) -- the replay takes the camera and the mouse
		ReplayController:Toggle()
		return true
	end
	return false
end

-- Rendering ----------------------------------------------------------------------------------------------------------

local function peopleRows(): { OwnerMenuModel.PersonRow }
	local list: { OwnerMenuModel.PersonIn } = {}
	for _, p in Players:GetPlayers() do
		table.insert(list, {
			userId = p.UserId,
			name = p.DisplayName,
			role = p:GetAttribute(OwnerMenuModel.ROLE_ATTRIBUTE),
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
	local hasRemote = commandRemote() ~= nil
	for i, row in peopleRows() do
		local line: Frame = make("Frame", {
			Name = tostring(row.userId),
			Size = UDim2.new(1, 0, 0, ROW_HEIGHT),
			BackgroundTransparency = 1,
			LayoutOrder = i,
		}, list)
		local you = if row.userId == player.UserId then " (you)" else ""
		make("TextLabel", {
			Text = row.name .. you,
			Size = UDim2.new(1, -110, 1, 0),
			BackgroundTransparency = 1,
			TextColor3 = COLOR_TEXT,
			Font = Enum.Font.Gotham,
			TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextTruncate = Enum.TextTruncate.AtEnd,
		}, line)
		local switch = button(row.label, UDim2.fromOffset(104, ROW_HEIGHT - 4), line, function()
			sendRole(row.userId, row.next)
		end)
		switch.Name = "Role"
		switch.AnchorPoint = Vector2.new(1, 0.5)
		switch.Position = UDim2.fromScale(1, 0.5)
		switch.BackgroundColor3 = if row.role == "Spectator" then COLOR_SPECTATOR else COLOR_ON
		switch.Active = hasRemote
		switch.AutoButtonColor = hasRemote
	end
end

local function renderPractice()
	local opponents = PracticeController:ServerOpponents()
	for value, b in opponentButtons do
		b.BackgroundColor3 = if value == opponents then COLOR_ON else COLOR_BUTTON
	end
	local mode = PracticeController:ServerMode()
	for value, b in drillButtons do
		b.BackgroundColor3 = if value == mode then COLOR_ON else COLOR_BUTTON
	end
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

local function build()
	local screen: ScreenGui = make("ScreenGui", {
		Name = "NetOwnerMenu",
		ResetOnSpawn = false,
		DisplayOrder = 60,
	}, nil)
	local b = button("Owner", BUTTON_SIZE, screen, function()
		setOpen(not open)
	end)
	b.Name = "OwnerButton"
	b.Position = BUTTON_POS
	b.Visible = false
	ownerButton = b

	local p: Frame = make("Frame", {
		Name = "Panel",
		Position = PANEL_POS,
		Size = UDim2.fromOffset(PANEL_WIDTH, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = COLOR_PANEL,
		BackgroundTransparency = 0.08,
		BorderSizePixel = 0,
		Visible = false,
	}, screen)
	corner(p)
	make("UIPadding", {
		PaddingTop = UDim.new(0, PAD),
		PaddingBottom = UDim.new(0, PAD),
		PaddingLeft = UDim.new(0, PAD + 2),
		PaddingRight = UDim.new(0, PAD + 2),
	}, p)
	make("UIListLayout", {
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, p)
	panel = p

	header("People", 1, p)
	local people: Frame = make("Frame", {
		Name = "People",
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		LayoutOrder = 2,
	}, p)
	make("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, people)
	peopleList = people

	if Config.Practice.Enabled then
		header("Bots and drills", 3, p)
		local opp = choiceGrid(4, p, 58)
		opp.Name = "Opponents"
		for i, c in OwnerMenuModel.OPPONENTS do
			local cb = button(c.label, UDim2.fromOffset(58, CHOICE_HEIGHT), opp, function()
				PracticeController:SetOpponents(c.value)
			end)
			cb.Name = c.value
			cb.LayoutOrder = i
			opponentButtons[c.value] = cb
		end
		local drills = choiceGrid(5, p, 48)
		drills.Name = "Drills"
		for i, c in OwnerMenuModel.DRILLS do
			local cb = button(c.label, UDim2.fromOffset(48, CHOICE_HEIGHT), drills, function()
				PracticeController:SetDrill(c.value)
			end)
			cb.Name = c.value
			cb.LayoutOrder = i
			drillButtons[c.value] = cb
		end
	end

	header("Tools", 6, p)
	local tools = choiceGrid(7, p, 74)
	tools.Name = "Tools"
	for i, c in OwnerMenuModel.TOOLS do
		local tb = button(c.label, UDim2.fromOffset(74, CHOICE_HEIGHT), tools, function()
			useTool(c.value)
		end)
		tb.Name = c.value
		tb.LayoutOrder = i
		tb.TextSize = 12
	end

	header("Report", 8, p)
	local report: Frame = make("Frame", {
		Name = "Report",
		Size = UDim2.new(1, 0, 0, CHOICE_HEIGHT),
		BackgroundTransparency = 1,
		LayoutOrder = 9,
	}, p)
	local box: TextBox = make("TextBox", {
		Name = "Note",
		Size = UDim2.new(1, -78, 1, 0),
		BackgroundColor3 = COLOR_BUTTON,
		BorderSizePixel = 0,
		ClearTextOnFocus = false,
		PlaceholderText = "What went wrong? (optional)",
		PlaceholderColor3 = COLOR_DIM,
		Text = "",
		TextColor3 = COLOR_TEXT,
		Font = Enum.Font.Gotham,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	}, report)
	corner(box)
	make("UIPadding", { PaddingLeft = UDim.new(0, 6), PaddingRight = UDim.new(0, 6) }, box)
	box:GetPropertyChangedSignal("Text"):Connect(function()
		local cut = OwnerMenuModel.markCommand(box.Text).note -- keep the box within what the server takes
		if utf8.len(box.Text) ~= nil and (utf8.len(box.Text) :: number) > OwnerMenuModel.MARK_NOTE_MAX then
			box.Text = cut or ""
		end
	end)
	noteBox = box
	local bug = button("Bug!", UDim2.new(0, 72, 1, 0), report, function()
		sendMark(box.Text)
	end)
	bug.Name = "BugButton"
	bug.Position = UDim2.new(1, -72, 0, 0)
	bug.BackgroundColor3 = Color3.fromRGB(170, 50, 50)

	screen.Parent = player:WaitForChild("PlayerGui")
end

local function watchRole(p: Player)
	if roleConnections[p] then
		return
	end
	roleConnections[p] = p:GetAttributeChangedSignal(OwnerMenuModel.ROLE_ATTRIBUTE):Connect(renderPeople)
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
		elseif command == "role" then
			return sendRole(a, b)
		elseif command == "opponents" then
			return PracticeController:SetOpponents(a)
		elseif command == "drill" then
			return PracticeController:SetDrill(a)
		elseif command == "tool" then
			return useTool(a)
		elseif command == "mark" then
			return sendMark(a)
		elseif command == "state" then
			local people = {}
			for _, row in peopleRows() do
				table.insert(
					people,
					{ userId = row.userId, name = row.name, role = row.role, isOwner = row.isOwner }
				)
			end
			local ob = ownerButton
			return {
				visible = ob ~= nil and ob.Visible,
				open = open,
				people = people,
				opponents = PracticeMath.asOpponents(
					Workspace:GetAttribute(PracticeMath.OPPONENTS_ATTRIBUTE)
				),
				drill = PracticeMath.asMode(Workspace:GetAttribute(PracticeMath.MODE_ATTRIBUTE)),
				remote = commandRemote() ~= nil,
				lastToast = lastToast,
			}
		end
		error(
			'OwnerMenuDebug("state" | "open" | "close" | "role", userId, role | "opponents", m | "drill", m | "tool", name | "mark", note?)'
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
		local c = roleConnections[p]
		if c then
			c:Disconnect()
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
			and open
			and not InputController:IsInputLocked()
			and not ChatFocus.typing()
		then
			setOpen(false)
		end
	end)
	applyOwner()
	renderPractice()
	if RunService:IsStudio() then
		bridge()
	end
end

return OwnerMenuController
