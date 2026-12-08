--!strict
-- SetCallController (T-136 part 1): the C call wheel and the teammate call marker. Rules in shared/SetCallRules.
--
--   * Hold CallSet (C, bindable; InputController already drops presses while typing in chat, so it is chat-safe) ->
--     a wheel in thirds opens at the mouse: top-left Quick, top-right Medium, bottom-middle High. The mouse's deltas
--     move a virtual cursor (it works with the mouse locked at the centre); the third under it is lit. T-245: while
--     open, CameraController locks the cursor where it is and hides it (shift lock off; shift lock on keeps its
--     centre lock), so the deltas flow with no button held in the published client too. Release C ->
--     SetCallRules.wheelPick: a third sends Net.SetCall { tempo }; the dead zone sends nothing. A forced release (a menu
--     opened, the test input lock, a freeze) closes the wheel without a call. While the wheel is open the camera
--     doesn't turn (CameraController:HoldTurn).
--   * The server answers the caller's team only: { active } (SetCallRules.parseActive) -> a marker at SetCall.marker:
--     T-230, the disc on the floor under the bot setter's planned point (the depth it picked, re-sent when it
--     re-aims); T-237: while the call waits (no setter plan yet, a human setter, "Called X → no set") the label only,
--     over SetCall.target on our own court at the caller's lateral, re-placed every frame so it tracks him sideways.
--     The call can be made at any moment of a match (no client-side window). The label reads "Name: Quick" (or the bot setter's
--     "Called Quick → Medium"); { cleared } hides it; { refused } (to the caller) -> a toast (SetCallRules.REASON_TEXT).
--
-- Debug bridge (Studio only): ReplicatedStorage.NetDebugClient.SetCallDebug BindableFunction (command, a, b):
--   "open" opens the wheel, "move" (dx, dy) moves the virtual cursor, "release" releases (returns the tempo sent or
--   nil), "state" returns { open, x, y, lit, marker = { text, pos }? }. It drives the same functions as real input.
--   Under the T-107 test input lock real mouse motion never moves the wheel (C itself comes through InputInject).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local CameraController = require(script.Parent.CameraController)
local Config = require(ReplicatedStorage.Shared.Config)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local Court = require(ReplicatedStorage.Shared.Court)
local InputController = require(script.Parent.InputController)
local Net = require(ReplicatedStorage.Shared.Net)
local SetCall = require(ReplicatedStorage.Shared.SetCall)
local SetCallRules = require(ReplicatedStorage.Shared.SetCallRules)
local Toast = require(script.Parent.Parent.Toast)
local Types = require(ReplicatedStorage.Shared.Types)

local C = Config.SetCall
local HOLD_OWNER = "CallWheel"
local THIRDS = { "Quick", "Medium", "High" }
-- each third's label direction (screen, +y down): top-left 150 deg, top-right 30 deg, bottom 270 deg
local LABEL_DIR: { [string]: Vector2 } = {
	Quick = Vector2.new(math.cos(math.rad(150)), -math.sin(math.rad(150))),
	Medium = Vector2.new(math.cos(math.rad(30)), -math.sin(math.rad(30))),
	High = Vector2.new(0, 1),
}
local IDLE = Color3.fromRGB(30, 34, 44)
local LIT = Color3.fromRGB(70, 150, 255)

local player = Players.LocalPlayer

local SetCallController = {}

local gui: ScreenGui? = nil
local wheel: Frame? = nil
local cursorDot: Frame? = nil
local labels: { [string]: TextLabel } = {}
local isOpen = false
local cx, cy = 0, 0 -- the virtual cursor, pixels from the wheel centre (+y down)
local lit: string? = nil

local active: SetCallRules.Active? = nil
local markerPart: Part? = nil
local markerLabel: TextLabel? = nil
local MARKER_ROLL = CFrame.Angles(0, 0, math.rad(90))
local markerCf: CFrame? = nil -- T-139 suspect 10: the marker CFrame last written

-- Wheel ------------------------------------------------------------------------------------------------------------

local function buildWheel()
	local g = Instance.new("ScreenGui")
	g.Name = "NetCallWheel"
	g.ResetOnSpawn = false
	g.IgnoreGuiInset = true
	g.DisplayOrder = 15
	g.Enabled = false
	local r = C.WheelRadius
	local w = Instance.new("Frame")
	w.Name = "Wheel"
	w.AnchorPoint = Vector2.new(0.5, 0.5)
	w.Size = UDim2.fromOffset(r * 2, r * 2)
	w.BackgroundColor3 = IDLE
	w.BackgroundTransparency = 0.45
	w.BorderSizePixel = 0
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = w
	for _, tempo in THIRDS do
		local dir = LABEL_DIR[tempo]
		local l = Instance.new("TextLabel")
		l.Name = tempo
		l.AnchorPoint = Vector2.new(0.5, 0.5)
		l.Position = UDim2.new(0.5, dir.X * r * 0.6, 0.5, dir.Y * r * 0.6)
		l.Size = UDim2.fromOffset(72, 26)
		l.BackgroundColor3 = IDLE
		l.BackgroundTransparency = 0.2
		l.TextColor3 = Color3.new(1, 1, 1)
		l.Font = Enum.Font.GothamBold
		l.TextSize = 16
		l.Text = tempo
		local lc = Instance.new("UICorner")
		lc.CornerRadius = UDim.new(0, 6)
		lc.Parent = l
		l.Parent = w
		labels[tempo] = l
	end
	-- the dead zone ring and the virtual cursor
	local dz = Instance.new("Frame")
	dz.Name = "DeadZone"
	dz.AnchorPoint = Vector2.new(0.5, 0.5)
	dz.Position = UDim2.fromScale(0.5, 0.5)
	dz.Size = UDim2.fromOffset(C.WheelDeadZone * 2, C.WheelDeadZone * 2)
	dz.BackgroundTransparency = 1
	local dzc = Instance.new("UICorner")
	dzc.CornerRadius = UDim.new(0.5, 0)
	dzc.Parent = dz
	local stroke = Instance.new("UIStroke")
	stroke.Color = Color3.new(1, 1, 1)
	stroke.Transparency = 0.5
	stroke.Parent = dz
	dz.Parent = w
	local dot = Instance.new("Frame")
	dot.Name = "Cursor"
	dot.AnchorPoint = Vector2.new(0.5, 0.5)
	dot.Size = UDim2.fromOffset(10, 10)
	dot.BackgroundColor3 = Color3.new(1, 1, 1)
	dot.BorderSizePixel = 0
	local dc = Instance.new("UICorner")
	dc.CornerRadius = UDim.new(0.5, 0)
	dc.Parent = dot
	dot.Parent = w
	w.Parent = g
	g.Parent = player:WaitForChild("PlayerGui")
	gui, wheel, cursorDot = g, w, dot
end

local function drawWheel()
	local dot = cursorDot
	if dot then
		dot.Position = UDim2.new(0.5, cx, 0.5, cy)
	end
	lit = SetCallRules.wheelPick(cx, cy)
	for tempo, l in labels do
		l.BackgroundColor3 = if tempo == lit then LIT else IDLE
	end
end

local function openWheel()
	if isOpen or not gui or not wheel then
		return
	end
	isOpen = true
	cx, cy = 0, 0
	local m = UserInputService:GetMouseLocation()
	wheel.Position = UDim2.fromOffset(m.X, m.Y)
	gui.Enabled = true
	CameraController:HoldTurn(HOLD_OWNER, true)
	drawWheel()
end

-- Close the wheel; `send` = a real release (call the lit third), false = a forced close (no call). Returns the tempo sent.
local function closeWheel(send: boolean): string?
	if not isOpen then
		return nil
	end
	isOpen = false
	if gui then
		gui.Enabled = false
	end
	CameraController:HoldTurn(HOLD_OWNER, false)
	local tempo = if send then SetCallRules.wheelPick(cx, cy) else nil
	if tempo then
		Net.SetCall():FireServer({ tempo = tempo } :: Types.SetCallRequestPayload)
	end
	return tempo
end

local function moveCursor(dx: number, dy: number)
	if not isOpen then
		return
	end
	cx, cy = SetCallRules.wheelMove(cx, cy, dx, dy)
	drawWheel()
end

-- Marker -----------------------------------------------------------------------------------------------------------

local function buildMarker()
	local part = Instance.new("Part")
	part.Name = "NetCallMarker"
	part.Shape = Enum.PartType.Cylinder
	part.Size = Vector3.new(0.2, 3, 3)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.Material = Enum.Material.Neon
	part.Color = LIT
	part.Transparency = 1
	local bb = Instance.new("BillboardGui")
	bb.Name = "Label"
	bb.Size = UDim2.fromOffset(200, 28)
	bb.StudsOffsetWorldSpace = Vector3.new(0, C.MarkerHeight, 0)
	bb.AlwaysOnTop = true
	bb.Enabled = false
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundColor3 = IDLE
	text.BackgroundTransparency = 0.25
	text.TextColor3 = Color3.new(1, 1, 1)
	text.Font = Enum.Font.GothamBold
	text.TextSize = 16
	local tc = Instance.new("UICorner")
	tc.CornerRadius = UDim.new(0, 6)
	tc.Parent = text
	text.Parent = bb
	bb.Parent = part
	part.Parent = Workspace
	markerPart, markerLabel = part, text
	markerCf = nil
end

local function callerRoot(userId: number): BasePart?
	local p = Players:GetPlayerByUserId(userId)
	local c = p and p.Character
	local root = c and c:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function drawMarker()
	local part, text = markerPart, markerLabel
	if not part or not text then
		return
	end
	local a = active
	local root = if a then callerRoot(a.caller) else nil
	local disc, labelAt = nil, nil
	if a then
		disc, labelAt = SetCall.marker(a, if root then root.Position else nil)
	end
	local bb = part:FindFirstChildOfClass("BillboardGui")
	-- T-139 suspect 10: this runs every frame while a call is active; write a property only when it changes
	if not a or not labelAt then
		if part.Transparency ~= 1 then
			part.Transparency = 1
		end
		if bb and bb.Enabled then
			bb.Enabled = false
		end
		return
	end
	-- the disc lies flat on the floor (a cylinder's axis is its X: roll it up); with no disc ("no set") the part stays
	-- at the label's spot, invisible, carrying the label
	local cf = CFrame.new(labelAt.X, Court.FLOOR_Y + 0.15, labelAt.Z) * MARKER_ROLL
	if cf ~= markerCf then -- the last value written (the part stores float32, so it would never compare equal)
		part.CFrame = cf
		markerCf = cf
	end
	local want = if disc then 0.35 else 1
	if math.abs(part.Transparency - want) > 1e-4 then
		part.Transparency = want
	end
	local label = SetCallRules.label(a.name, a.tempo, a.note)
	if text.Text ~= label then
		text.Text = label
	end
	if bb and not bb.Enabled then
		bb.Enabled = true
	end
end

local function onPayload(payload: unknown)
	if type(payload) ~= "table" then
		return
	end
	local p = payload :: Types.SetCallPayload
	if type(p.refused) == "string" then
		Toast.show(SetCallRules.REASON_TEXT[p.refused] or "Call refused")
		return
	end
	local a = SetCallRules.parseActive(p.active)
	if a then
		active = a
	elseif p.cleared ~= nil then
		active = nil
	end
	drawMarker()
end

-- Debug bridge -----------------------------------------------------------------------------------------------------

local function bridge()
	if not RunService:IsStudio() then
		return
	end
	local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
	folder.Name = "NetDebugClient"
	folder.Parent = ReplicatedStorage
	local fn = Instance.new("BindableFunction")
	fn.Name = "SetCallDebug"
	fn.OnInvoke = function(command: unknown, a: unknown, b: unknown): any
		if command == "open" then
			openWheel()
			return isOpen
		elseif command == "move" and type(a) == "number" and type(b) == "number" then
			moveCursor(a, b)
			return lit
		elseif command == "release" then
			return closeWheel(true)
		elseif command == "state" then
			local part = markerPart
			local marker = nil
			local bb = part and part:FindFirstChildOfClass("BillboardGui")
			if active and part and bb and bb.Enabled then
				-- T-230: disc = false when only the label shows ("no set")
				marker = {
					text = markerLabel and markerLabel.Text,
					pos = part.Position,
					disc = part.Transparency < 1,
				}
			end
			return { open = isOpen, x = cx, y = cy, lit = lit, marker = marker }
		end
		return nil
	end
	fn.Parent = folder
end

function SetCallController:Init() end

function SetCallController:Start()
	buildWheel()
	buildMarker()
	InputController.Changed:Connect(function(action: string, down: boolean, tag: InputController.ReleaseTag?)
		if action ~= "CallSet" then
			return
		end
		if down then
			if not InputController:IsMenuOpen() then
				openWheel()
			end
		else
			closeWheel(tag ~= "forced")
		end
	end)
	UserInputService.InputChanged:Connect(function(input: InputObject)
		-- T-107: under the test input lock the real mouse never reaches the wheel (the bridge's "move" does). T-245:
		-- no button gate; the camera captures the mouse while the wheel is open, so deltas flow with no button held.
		local dx, dy =
			SetCallRules.wheelInput(isOpen, InputController:IsInputLocked(), input.UserInputType, input.Delta)
		if dx and dy then
			moveCursor(dx, dy)
		end
	end)
	Net.SetCall().OnClientEvent:Connect(onPayload)
	RunService.RenderStepped:Connect(PerfProbe.wrap("SetCallController.render", function()
		if active then
			drawMarker()
		end
	end))
	bridge()
end

return SetCallController
