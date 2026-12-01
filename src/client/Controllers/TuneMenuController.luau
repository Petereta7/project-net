--!strict
-- TuneMenuController (T-031): live tuning menu (right-hand panel) + the client side of the overrides.
--
-- * Always: Net.TuneState snapshots from the server are applied with Tune.applySnapshot (the client never sets a value
--   locally), so prediction (TouchMath / BallSim / DiveMath) and the hitbox visuals use the server's numbers.
-- * The panel is built once Tune.canEdit(RunService:IsStudio(), Config.Debug.AllowLiveTuning, isOwner) holds, with
--   isOwner = OwnerMenuModel.isOwner(UserId, Workspace NetOwnerUserId) (T-126: the owner only, never the place creator;
--   re-checked when that attribute changes; Toggle refuses while it fails). The server checks the same rule on every
--   request (the authority). Live changes apply to everyone in this server only (HitboxEditorModel.LIVE_NOTE in the
--   header). T-118: the owner menu's Tools > Tuning toggles it
--   (TuneMenuController:Toggle; no key since T-118); Esc closes it.
--   While open: InputController:SetMenuOpen(true) (mouse lock released through the FreeMouse path; touch / jump / dive
--   input ignored; movement still works).
-- * ScreenGui "NetTune", built once: collapsible group headers in TuneList.Groups order; per TuneList entry a row with
--   label, -/+ (one step), value TextBox (Enter applies), default (shown while changed, row highlighted) and reset.
--   Footer: Reset all, Export (Tune.exportLines in a selectable multi-line TextBox; Tune.exportReport printed
--   to the Output, one print per line, same format as the server's session-end export).
--   Every change is a Net.TuneRequest; the rows refresh on Tune.Changed (i.e. when the server's snapshot arrives).
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.TuneDebug BindableFunction (command, arg):
-- ("get", path) -> this client's Tune.get(path); ("open") -> whether the panel is open; ("export") -> runs Export and
-- returns the text; ("down", action) -> InputController:IsDown(action) (to show menu-blocked actions stay up).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local HitboxEditorModel = require(ReplicatedStorage.Shared.HitboxEditorModel)
local OwnerMenuModel = require(ReplicatedStorage.Shared.OwnerMenuModel)
local Tune = require(ReplicatedStorage.Shared.Tune)
local TuneList = require(ReplicatedStorage.Shared.TuneList)
local ChatFocus = require(script.Parent.Parent.ChatFocus)
local InputController = require(script.Parent.InputController)

local TuneMenuController = {}

local WIDTH = 400
local TOP = 140 -- below the touch readout (top-right)
local BOTTOM = 90 -- above the HUD bars
local ROW = 22
local FONT = Enum.Font.Code
local BACK = Color3.fromRGB(25, 25, 30)
local ROW_BACK = Color3.fromRGB(40, 40, 48)
local CHANGED_BACK = Color3.fromRGB(90, 70, 25)
local HEADER_BACK = Color3.fromRGB(60, 60, 75)
local TEXT = Color3.fromRGB(235, 235, 235)
local DIM = Color3.fromRGB(170, 170, 170)

type Row = { entry: TuneList.Entry, frame: Frame, box: TextBox, default: TextLabel }

local rows: { Row } = {}
local exportBox: TextBox? = nil
local open = false
local NOTE_HEIGHT = 28 -- T-126: the "live change, this server only" line under the header

local function fmt(v: number): string
	return string.format("%.4g", v)
end

local function request(payload: { [string]: any })
	Net.TuneRequest():FireServer(payload)
end

local function exportText(): string
	local lines = Tune.exportLines()
	return if #lines > 0 then table.concat(lines, "\n") else "-- no overrides"
end

local function refresh()
	for _, row in rows do
		local path = row.entry.path
		local value = Tune.get(path)
		local default = Tune.default(path) :: number
		local changed = value ~= default
		if not row.box:IsFocused() then
			row.box.Text = fmt(value)
		end
		row.default.Text = if changed then `({fmt(default)})` else ""
		row.frame.BackgroundColor3 = if changed then CHANGED_BACK else ROW_BACK
	end
	local box = exportBox
	if box and box.Visible then
		box.Text = exportText() -- keep an open export current (not re-printed)
	end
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

local function buildRow(entry: TuneList.Entry, parent: Instance, order: number)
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
		Size = UDim2.new(1, -228, 1, 0),
		Font = FONT,
		TextSize = 13,
		TextColor3 = TEXT,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
		BackgroundTransparency = 1,
		LayoutOrder = 1,
	}, frame)
	local function nudge(dir: number)
		local v = Tune.get(entry.path) + dir * entry.step
		request({ path = entry.path, value = math.round(v * 1e6) / 1e6 })
	end
	button("-", UDim2.fromOffset(22, ROW - 2), frame, function()
		nudge(-1)
	end).LayoutOrder = 2
	local box = make("TextBox", {
		Size = UDim2.fromOffset(64, ROW - 2),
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
			request({ path = entry.path, value = n })
		end
		box.Text = fmt(Tune.get(entry.path))
	end)
	button("+", UDim2.fromOffset(22, ROW - 2), frame, function()
		nudge(1)
	end).LayoutOrder = 4
	local default = make("TextLabel", {
		Text = "",
		Size = UDim2.fromOffset(64, ROW),
		Font = FONT,
		TextSize = 12,
		TextColor3 = DIM,
		BackgroundTransparency = 1,
		LayoutOrder = 5,
	}, frame) :: TextLabel
	button("rst", UDim2.fromOffset(34, ROW - 2), frame, function()
		request({ reset = entry.path })
	end).LayoutOrder =
		6
	table.insert(rows, { entry = entry, frame = frame, box = box, default = default })
end

local function showExport()
	local text = exportText()
	print("[NET] Tune export:\n" .. text)
	local box = exportBox :: TextBox
	box.Text = text
	box.Visible = true
end

local function build()
	local gui = make("ScreenGui", {
		Name = "NetTune",
		ResetOnSpawn = false,
		DisplayOrder = 10,
		Enabled = false,
	}, Players.LocalPlayer:WaitForChild("PlayerGui")) :: ScreenGui
	local root = make("Frame", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, TOP),
		Size = UDim2.new(0, WIDTH, 1, -(TOP + BOTTOM)),
		BackgroundColor3 = BACK,
		BackgroundTransparency = 0.1,
		BorderSizePixel = 0,
	}, gui) :: Frame
	make("TextLabel", {
		Text = " Live tuning (P / Esc to close)",
		Size = UDim2.new(1, 0, 0, 24),
		Font = Enum.Font.Code,
		TextSize = 15,
		TextColor3 = TEXT,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundColor3 = HEADER_BACK,
		BorderSizePixel = 0,
	}, root)
	make("TextLabel", {
		Text = " " .. HitboxEditorModel.LIVE_NOTE,
		Position = UDim2.fromOffset(0, 26),
		Size = UDim2.new(1, 0, 0, NOTE_HEIGHT),
		Font = Enum.Font.Code,
		TextSize = 11,
		TextColor3 = TEXT,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		BackgroundTransparency = 1,
	}, root)

	local scroll = make("ScrollingFrame", {
		Position = UDim2.fromOffset(0, 26 + NOTE_HEIGHT),
		Size = UDim2.new(1, 0, 1, -(26 + NOTE_HEIGHT + 30)),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}, root) :: ScrollingFrame
	make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }, scroll)

	for gi, group in TuneList.Groups do
		local body = make("Frame", {
			Size = UDim2.new(1, -8, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			LayoutOrder = gi * 2 + 1,
			Visible = false,
		}, scroll) :: Frame
		make("UIListLayout", { SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 1) }, body)
		local header: TextButton
		header = button(`+ {group}`, UDim2.new(1, -8, 0, ROW), scroll, function()
			body.Visible = not body.Visible
			header.Text = `{if body.Visible then "-" else "+"} {group}`
		end)
		header.TextXAlignment = Enum.TextXAlignment.Left
		header.LayoutOrder = gi * 2
		for i, entry in TuneList.Entries do
			if entry.group == group then
				buildRow(entry, body, i)
			end
		end
	end

	local footer = make("Frame", {
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.fromScale(0, 1),
		Size = UDim2.new(1, 0, 0, 28),
		BackgroundTransparency = 1,
	}, root) :: Frame
	button("Reset all", UDim2.new(0.5, -2, 1, -2), footer, function()
		request({ reset = "all" })
	end).Position =
		UDim2.fromOffset(0, 1)
	button("Export", UDim2.new(0.5, -2, 1, -2), footer, showExport).Position = UDim2.new(0.5, 2, 0, 1)

	exportBox = make("TextBox", {
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -(WIDTH + 20), 0, TOP),
		Size = UDim2.fromOffset(420, 200),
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
		TextWrapped = false,
		Visible = false,
	}, gui) :: TextBox

	refresh()
	return gui
end

local gui: ScreenGui? = nil
local allowed = false -- T-126: Tune.canEdit for this client now (the server re-checks every request)

local function setOpen(value: boolean)
	if value == open or not gui then
		return
	end
	open = value
	gui.Enabled = value
	if not value and exportBox then
		exportBox.Visible = false
	end
	InputController:SetMenuOpen(value, "Tune")
end

function TuneMenuController:IsOpen(): boolean
	return open
end

-- T-118: the owner menu's Tools > Tuning. Returns false when this player can't tune (no panel was built).
function TuneMenuController:Toggle(): boolean
	if not gui or not allowed then
		return false
	end
	setOpen(not open)
	return true
end

-- Builds the panel, the toggle input and the Studio debug bridge (only for players allowed to tune).
local function buildPanel()
	gui = build()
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

	if RunService:IsStudio() then
		local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
		folder.Name = "NetDebugClient"
		folder.Parent = ReplicatedStorage
		local debug = Instance.new("BindableFunction")
		debug.Name = "TuneDebug"
		debug.OnInvoke = function(command: unknown, arg: unknown): any
			if command == "get" and Tune.isListed(arg) then
				return Tune.get(arg :: string)
			elseif command == "open" then
				return open
			elseif command == "export" then
				showExport()
				return (exportBox :: TextBox).Text
			elseif command == "down" and type(arg) == "string" then
				return InputController:IsDown(arg :: any)
			end
			error('TuneDebug("get", path) | ("open") | ("export") | ("down", action)')
		end
		debug.Parent = folder
	end
end

function TuneMenuController:Init() end

function TuneMenuController:Start()
	Net.TuneState().OnClientEvent:Connect(function(snapshot: unknown)
		Tune.applySnapshot(snapshot)
	end)
	Tune.Changed:Connect(refresh)

	local function decideAccess()
		local isOwner = OwnerMenuModel.isOwner(
			Players.LocalPlayer.UserId,
			Workspace:GetAttribute(OwnerMenuModel.OWNER_ATTRIBUTE)
		)
		allowed = Tune.canEdit(RunService:IsStudio(), Config.Debug.AllowLiveTuning, isOwner)
		if allowed and not gui then
			buildPanel()
		elseif not allowed and open then
			setOpen(false)
		end
	end
	Workspace:GetAttributeChangedSignal(OwnerMenuModel.OWNER_ATTRIBUTE):Connect(decideAccess)
	decideAccess()
end

return TuneMenuController
