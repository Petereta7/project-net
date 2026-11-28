--!strict
-- PracticeController (T-013): practice ball machine mode keys + a small on-screen label (top-centre, T-027).
--
-- While Config.Practice.Enabled, pressing a Practice* action (dev bindings 6/7/8/9/0, see shared/Actions) sends
-- Net.PracticeCommand { mode } and shows the chosen mode. The server (PracticeService) validates the mode and runs
-- the machine. T-068 / T-082: key 4 (PracticeDummies) cycles the practice opponents (PracticeMath.nextOpponents: Off ->
-- Dummies -> Bots1 -> Bots3 -> Bots6 -> Off) with Net.PracticeDummies { mode }. R-052: the label renders only the
-- server's values (Workspace attributes NetPracticeMode / NetPracticeOpponents, PracticeMath.label); a key sends a
-- request, the next opponents value is computed from the attribute.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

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

-- R-052: the server's values (Workspace attributes), never a local guess.
local function serverMode(): PracticeMath.Mode
	return PracticeMath.asMode(Workspace:GetAttribute(PracticeMath.MODE_ATTRIBUTE))
end

local function serverOpponents(): PracticeMath.Opponents
	return PracticeMath.asOpponents(Workspace:GetAttribute(PracticeMath.OPPONENTS_ATTRIBUTE))
end

local function render()
	if label then
		local humans = Workspace:GetAttribute(PracticeMath.HUMANS_ATTRIBUTE) -- R-056
		local n = if type(humans) == "number" then humans else nil
		label.Text = `{PracticeMath.label(serverMode(), serverOpponents(), SERVE_HINT, n)}   ({KEY_HINT})`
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
	render()
end

function PracticeController:Init() end

function PracticeController:Start()
	if not Config.Practice.Enabled then
		return
	end
	remote = Net.PracticeCommand()
	createLabel()
	Workspace:GetAttributeChangedSignal(PracticeMath.MODE_ATTRIBUTE):Connect(render)
	Workspace:GetAttributeChangedSignal(PracticeMath.OPPONENTS_ATTRIBUTE):Connect(render)
	Workspace:GetAttributeChangedSignal(PracticeMath.HUMANS_ATTRIBUTE):Connect(render)
	InputController.Changed:Connect(function(action: Actions.Action, isDown: boolean)
		if action == "PracticeDummies" and isDown then
			local dummyPayload: Types.PracticeDummiesPayload =
				{ mode = PracticeMath.nextOpponents(serverOpponents()) }
			Net.PracticeDummies():FireServer(dummyPayload)
			return
		end
		local mode: PracticeMath.Mode? = MODE_BY_ACTION[action]
		if not mode or not isDown then
			return
		end
		local payload: Types.PracticeCommandPayload = { mode = mode }
		remote:FireServer(payload)
	end)
end

return PracticeController
