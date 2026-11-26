--!strict
-- PracticeController (T-013): practice ball machine mode keys + a small on-screen label (top-centre, T-027).
--
-- While Config.Practice.Enabled, pressing a Practice* action (dev bindings 6/7/8/9/0, see shared/Actions) sends
-- Net.PracticeCommand { mode } and shows the chosen mode. The server (PracticeService) validates the mode and runs
-- the machine. T-068 / T-082: key 4 (PracticeDummies) cycles the practice opponents (PracticeMath.nextOpponents: Off ->
-- Dummies -> Bots1 -> Bots3 -> Bots6 -> Off) with Net.PracticeDummies { mode }; the label shows them. Bots mode stops the
-- machine on the server (BotService), so the label shows mode Off + the bots.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Actions = require(ReplicatedStorage.Shared.Actions)
local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local PracticeMath = require(ReplicatedStorage.Shared.PracticeMath)
local Types = require(ReplicatedStorage.Shared.Types)
local InputController = require(script.Parent.InputController)

local MODE_BY_ACTION: { [Actions.Action]: PracticeMath.Mode } = {
	PracticeReceive = "Receive",
	PracticeSet = "Set",
	PracticeSpike = "Spike",
	PracticeBlock = "Block",
	PracticeServe = "Serve", -- T-048
	PracticeOff = "Off",
}

-- Label layout (T-027: top-centre, under the Roblox top bar).
local LABEL_ANCHOR = Vector2.new(0.5, 0)
local LABEL_POSITION = UDim2.new(0.5, 0, 0, 8)
local LABEL_SIZE = UDim2.fromOffset(560, 24)
local LABEL_TEXT_SIZE = 16
local LABEL_TEXT_COLOR = Color3.fromRGB(255, 255, 255)
local LABEL_STROKE_TRANSPARENCY = 0.4
local KEY_HINT = "4 Opponents  5 Serve  6 Receive  7 Set  8 Spike  9 Block  0 Off"
local SERVE_HINT = "LMB toss, LMB hit" -- T-048

local PracticeController = {}

local remote: RemoteEvent
local label: TextLabel? = nil
local currentMode: PracticeMath.Mode = "Off"
local opponents: PracticeMath.Opponents = "Off"

local function show(mode: PracticeMath.Mode)
	currentMode = mode
	if label then
		local extra = if mode == "Serve" then `: {SERVE_HINT}` else ""
		local n = PracticeMath.botCount(opponents)
		local vs = if opponents == "Dummies"
			then " + dummies"
			elseif n > 0 then ` vs {n} bot{if n > 1 then "s" else ""}`
			else ""
		label.Text = `Practice: {mode}{extra}{vs}   ({KEY_HINT})`
	end
end

local function createLabel()
	local gui = Instance.new("ScreenGui")
	gui.Name = "PracticeHUD"
	gui.ResetOnSpawn = false
	local text = Instance.new("TextLabel")
	text.Name = "Mode"
	text.BackgroundTransparency = 1
	text.AnchorPoint = LABEL_ANCHOR
	text.Position = LABEL_POSITION
	text.Size = LABEL_SIZE
	text.Font = Enum.Font.GothamMedium
	text.TextSize = LABEL_TEXT_SIZE
	text.TextColor3 = LABEL_TEXT_COLOR
	text.TextStrokeTransparency = LABEL_STROKE_TRANSPARENCY
	text.TextXAlignment = Enum.TextXAlignment.Center
	text.Parent = gui
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	label = text
	show("Off")
end

function PracticeController:Init() end

function PracticeController:Start()
	if not Config.Practice.Enabled then
		return
	end
	remote = Net.PracticeCommand()
	createLabel()
	InputController.Changed:Connect(function(action: Actions.Action, isDown: boolean)
		if action == "PracticeDummies" and isDown then
			opponents = PracticeMath.nextOpponents(opponents)
			local dummyPayload: Types.PracticeDummiesPayload = { mode = opponents }
			Net.PracticeDummies():FireServer(dummyPayload)
			show(if PracticeMath.botCount(opponents) > 0 then "Off" else currentMode)
			return
		end
		local mode: PracticeMath.Mode? = MODE_BY_ACTION[action]
		if not mode or not isDown then
			return
		end
		local payload: Types.PracticeCommandPayload = { mode = mode }
		remote:FireServer(payload)
		if mode ~= "Off" and PracticeMath.botCount(opponents) > 0 then
			opponents = "Off" -- the server removes the bots when the machine starts (BotService)
		end
		show(mode)
	end)
end

return PracticeController
