--!strict
-- HeatMapController (T-099 part 2, client): the team-private "where we get scored on" panel.
--
-- * Net.HeatMap S -> C: our own team's map (HeatMapService sends it only to that team's players). Every payload goes
--   through HeatMapView.sanitize first; a bad one is dropped with one warn.
-- * The owner menu's Tools > Heat map (HeatMapController:Cycle; T-118: no key) cycles off -> this match -> session -> off. Opening
--   it sends a request (C -> S, empty table: the server picks the team) so a player who joined mid-match, or never got a
--   push, sees the current map. With no team (Bots off, spectating, not joined) the panel says so.
-- * R-112: the map is dropped (the no-team line shows) on the server's no-team answer ({ noTeam = true }) and whenever
--   the NetHeatMapTeam attribute (server-set) moves away from the map's team; a new team's map arrives with its next
--   push (an open panel asks for it at once).
-- * Setting HeatMapBetweenRallies (Graphics tab, default off): a push after a point we conceded opens the panel in
--   "match" mode while it is off; the next serve closes it. A panel the player opened is never closed by a serve.
-- * The panel never takes the mouse or blocks input (it is not a menu): hover a cell for its breakdown while the
--   cursor is free (hold Left Alt, or shift lock off). Without hover the box lists the heaviest cells.
-- * ScreenGui "NetHeatMap" on the right, sized by Config.UI.HeatMap at 1080p (UIScale like the settings menu).
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.HeatMapDebug BindableFunction (command, arg):
--   ("state") -> { mode, auto, team, teamAttr, received, cleared, matchTotal, sessionTotal, cells, shownCells, title,
--                 scopeLine, info }
--   ("cycle") -> presses the action once (as the key would) and returns the new mode
--   ("hover", { row, col }) -> the info lines a hover on that cell shows (nil cell = clear)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local HeatMapView = require(ReplicatedStorage.Shared.HeatMapView)
local Net = require(ReplicatedStorage.Shared.Net)
local ClientSettings = require(script.Parent.Parent.ClientSettings)

local HeatMapController = {}

local UI = Config.UI.HeatMap
local S = Config.UI.Settings
local FONT = Enum.Font.GothamMedium

local mode: HeatMapView.Mode = "off"
local auto = false -- opened by the between-rallies setting (a serve closes it)
local payload: HeatMapView.Payload? = nil
local received = 0
local cleared = 0 -- R-112: maps dropped (no-team answer or a team change)
local warned = false
local hovered: HeatMapView.Cell? = nil

local screen: ScreenGui? = nil
local panel: Frame? = nil
local titleLabel: TextLabel? = nil
local scopeLabel: TextLabel? = nil
local gridFrame: Frame? = nil
local infoLabel: TextLabel? = nil
local scale: UIScale? = nil
local shownCells = 0

local function rgb(c: HeatMapView.RGB): Color3
	return Color3.fromRGB(c.R, c.G, c.B)
end

local function make<T>(className: string, props: { [string]: any }, parent: Instance?): T
	local inst = Instance.new(className :: any) :: any
	for k, v in props do
		inst[k] = v
	end
	inst.Parent = parent
	return inst :: T
end

-- T-118: what to press for the next view (the owner menu's button; there is no key).
local function keyName(): string
	return "Owner menu > Heat map"
end

local function request()
	Net.HeatMap():FireServer({})
end

local function rowsCols(): (number, number)
	local p = payload
	if p then
		return p.rows, p.cols
	end
	return 0, 0
end

local function infoText(): string
	local p = payload
	if p == nil or mode == "off" then
		return ""
	end
	local scope = HeatMapView.scopeOf(p, mode) :: HeatMapView.Scope
	local h = hovered
	local lines = if h
		then HeatMapView.lines(h, scope.total, p.rows, p.cols)
		else HeatMapView.topLines(scope, p.rows, p.cols, UI.TopCells)
	return table.concat(lines, "\n")
end

local function build()
	local gui = make("ScreenGui", {
		Name = "NetHeatMap",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		DisplayOrder = 12,
		Enabled = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, Players.LocalPlayer:WaitForChild("PlayerGui")) :: ScreenGui
	screen = gui
	local frame = make("Frame", {
		Name = "Panel",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -UI.RightOffset, 0, UI.TopOffset),
		BackgroundColor3 = rgb(S.BackColour),
		BackgroundTransparency = S.BackTransparency,
		BorderSizePixel = 0,
		Size = UDim2.fromOffset(300, 300),
	}, gui) :: Frame
	panel = frame
	make("UICorner", { CornerRadius = UDim.new(0, S.CornerRadius) }, frame)
	make("UIStroke", {
		Color = rgb(S.StrokeColour),
		Transparency = S.StrokeTransparency,
		Thickness = S.StrokeThickness,
	}, frame)
	scale = make("UIScale", { Scale = 1 }, frame) :: UIScale
	titleLabel = make("TextLabel", {
		Name = "Title",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(UI.Margin, UI.Margin - 4),
		Size = UDim2.new(1, -2 * UI.Margin, 0, 22),
		Font = Enum.Font.GothamBold,
		TextSize = 17,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = rgb(S.TextColour),
		Text = "",
	}, frame) :: TextLabel
	scopeLabel = make("TextLabel", {
		Name = "Scope",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(UI.Margin, UI.Margin + 18),
		Size = UDim2.new(1, -2 * UI.Margin, 0, 18),
		Font = FONT,
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextColor3 = rgb(S.AccentColour),
		Text = "",
	}, frame) :: TextLabel
	gridFrame = make("Frame", {
		Name = "Grid",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(UI.Margin, UI.Margin + UI.HeaderHeight),
		Size = UDim2.fromOffset(0, 0),
	}, frame) :: Frame
	infoLabel = make("TextLabel", {
		Name = "Info",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -2 * UI.Margin, 0, UI.InfoHeight),
		Font = FONT,
		TextSize = 13,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = rgb(S.SecondaryColour),
		Text = "",
	}, frame) :: TextLabel
end

local function updateScale()
	local s = scale
	local camera = Workspace.CurrentCamera
	if s and camera then
		s.Scale = math.clamp(camera.ViewportSize.Y / S.ReferenceHeight, S.ScaleMin, S.ScaleMax)
	end
end

local function renderInfo()
	local info = infoLabel
	if info then
		info.Text = infoText()
	end
end

local function render()
	local gui, frame, grid, info = screen, panel, gridFrame, infoLabel
	if not (gui and frame and grid and info and titleLabel and scopeLabel) then
		return
	end
	gui.Enabled = mode ~= "off"
	if mode == "off" then
		hovered = nil
		return
	end
	local p = payload
	local title, scopeLine = HeatMapView.title(p, mode, keyName())
	titleLabel.Text = title
	scopeLabel.Text = scopeLine
	for _, child in grid:GetChildren() do
		child:Destroy()
	end
	shownCells = 0
	local rows, cols = rowsCols()
	local cs = UI.CellSize
	local gridW, gridH = cols * cs, UI.NetHeight + rows * cs
	grid.Size = UDim2.fromOffset(gridW, gridH)
	local width = math.max(gridW, 300) + 2 * UI.Margin
	frame.Size = UDim2.fromOffset(width, UI.Margin + UI.HeaderHeight + gridH + 8 + UI.InfoHeight + UI.Margin)
	info.Position = UDim2.fromOffset(UI.Margin, UI.Margin + UI.HeaderHeight + gridH + 8)
	if p == nil then
		info.Text = ""
		return
	end
	local scope = HeatMapView.scopeOf(p, mode) :: HeatMapView.Scope
	local counts, max = HeatMapView.grid(scope, rows, cols)
	local byKey: { [number]: HeatMapView.Cell } = {}
	for _, c in scope.cells do
		byKey[(c.row - 1) * cols + c.col] = c
	end
	make("Frame", {
		Name = "Net",
		BackgroundColor3 = rgb(UI.NetColour),
		BorderSizePixel = 0,
		Size = UDim2.fromOffset(gridW, UI.NetHeight - 2),
	}, grid)
	for r = 1, rows do
		for c = 1, cols do
			local n = counts[r][c]
			local share = HeatMapView.share(n, max)
			local colour = HeatMapView.colour(n, max, UI.LightColour, UI.DarkColour, UI.EmptyColour)
			local cellFrame = make("TextLabel", {
				Name = `Cell_{r}_{c}`,
				BackgroundColor3 = rgb(colour),
				BorderSizePixel = 0,
				Position = UDim2.fromOffset((c - 1) * cs + 1, UI.NetHeight + (r - 1) * cs + 1),
				Size = UDim2.fromOffset(cs - 2, cs - 2),
				Font = Enum.Font.GothamBold,
				TextSize = 14,
				Text = if n > 0 then tostring(math.floor(n + 0.5)) else "",
				TextColor3 = if share > UI.DarkTextAbove
					then Color3.fromRGB(255, 255, 255)
					else Color3.fromRGB(20, 30, 50),
			}, grid) :: TextLabel
			make("UICorner", { CornerRadius = UDim.new(0, 4) }, cellFrame)
			local cell = byKey[(r - 1) * cols + c]
			if cell then
				shownCells += 1
				cellFrame.MouseEnter:Connect(function()
					hovered = cell
					renderInfo()
				end)
				cellFrame.MouseLeave:Connect(function()
					if hovered == cell then
						hovered = nil
						renderInfo()
					end
				end)
			end
		end
	end
	hovered = nil
	renderInfo()
end

local function setMode(m: HeatMapView.Mode, isAuto: boolean)
	local wasOff = mode == "off"
	mode = m
	auto = isAuto and m ~= "off"
	if wasOff and m ~= "off" and not isAuto then
		request()
	end
	render()
end

local function cycle(): HeatMapView.Mode
	-- A key press takes the panel over: an auto panel becomes the player's own (a serve no longer closes it).
	setMode(HeatMapView.nextMode(mode), false)
	return mode
end

local function teamAttr(): unknown
	return Players.LocalPlayer:GetAttribute("NetHeatMapTeam")
end

-- R-112: drop the map (the panel shows the no-team line, or stays off).
local function clearMap()
	if payload then
		cleared += 1
	end
	payload = nil
	render()
end

local function onTeamChanged()
	local team = teamAttr()
	if HeatMapView.forTeam(payload, team) == nil then
		clearMap()
	end
	if team ~= nil and payload == nil and mode ~= "off" then
		request()
	end
end

local function onPayload(raw: unknown)
	if HeatMapView.isNoTeam(raw) then
		clearMap()
		return
	end
	local p = HeatMapView.sanitize(raw)
	if p == nil then
		if not warned then
			warned = true
			warn("[NET] HeatMap: dropped a malformed payload")
		end
		return
	end
	received += 1
	local previous = if payload then (payload :: HeatMapView.Payload).match.total else nil
	payload = p
	if HeatMapView.autoOpens(ClientSettings.get("HeatMapBetweenRallies") == true, mode, previous, p) then
		setMode("match", true)
	else
		render()
	end
end

local function onTrajectory(raw: unknown)
	if auto and type(raw) == "table" and (raw :: any).serve == true then
		setMode("off", false)
	end
end

-- T-118: the owner menu's Tools > Heat map: the next view (off -> this match -> session -> off).
function HeatMapController:Cycle(): HeatMapView.Mode
	return cycle()
end

function HeatMapController:Init() end

function HeatMapController:Start()
	build()
	updateScale()
	local camera = Workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale)
	end
	Net.HeatMap().OnClientEvent:Connect(onPayload)
	Players.LocalPlayer:GetAttributeChangedSignal("NetHeatMapTeam"):Connect(onTeamChanged)
	Net.BallTrajectory().OnClientEvent:Connect(onTrajectory)
	ClientSettings.Changed:Connect(function(key: string)
		if key == "HeatMapBetweenRallies" and ClientSettings.get(key) ~= true and auto then
			setMode("off", false)
		end
	end)

	if RunService:IsStudio() then
		local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
		folder.Name = "NetDebugClient"
		folder.Parent = ReplicatedStorage
		local fn = Instance.new("BindableFunction")
		fn.Name = "HeatMapDebug"
		fn.OnInvoke = function(command: unknown, arg: unknown): any
			if command == "cycle" then
				return cycle()
			elseif command == "hover" then
				hovered = nil
				local p = payload
				if p and mode ~= "off" and type(arg) == "table" then
					local scope = HeatMapView.scopeOf(p, mode) :: HeatMapView.Scope
					for _, c in scope.cells do
						if c.row == (arg :: any).row and c.col == (arg :: any).col then
							hovered = c
						end
					end
				end
				renderInfo()
				return infoText()
			end
			local p = payload
			return {
				mode = mode,
				auto = auto,
				team = if p then p.team else nil,
				teamAttr = teamAttr(),
				received = received,
				cleared = cleared,
				matchTotal = if p then p.match.total else nil,
				sessionTotal = if p then p.session.total else nil,
				cells = if p and mode ~= "off"
					then #(HeatMapView.scopeOf(p, mode) :: HeatMapView.Scope).cells
					else nil,
				shownCells = shownCells,
				title = if titleLabel then titleLabel.Text else nil,
				scopeLine = if scopeLabel then scopeLabel.Text else nil,
				info = infoText(),
			}
		end
		fn.Parent = folder
	end
end

return HeatMapController
