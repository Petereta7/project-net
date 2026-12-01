--!strict
-- PracticeController (T-013): the practice ball machine / opponents requests + a small on-screen label (top-centre,
-- T-027).
--
-- T-118: the keys are gone (they fired while typing in chat). The owner menu's "Bots and drills" calls
-- PracticeController:SetDrill(mode) (Net.PracticeCommand { mode }) and :SetOpponents(mode) (Net.PracticeDummies { mode }),
-- always an explicit value (no "next in the cycle"). The server (PracticeService) checks the owner (owner_only) and the
-- value. R-052: the label renders only the server's values (Workspace attributes NetPracticeMode / NetPracticeOpponents,
-- PracticeMath.label).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local PracticeMath = require(ReplicatedStorage.Shared.PracticeMath)
local Types = require(ReplicatedStorage.Shared.Types)

-- Label layout (T-027: top-centre; R-174: below the scoreboard and the set banner, Config.HUD.Practice*).
local LABEL_ANCHOR = Vector2.new(0.5, 0)
local LABEL_POSITION = UDim2.new(0.5, 0, 0, Config.HUD.PracticeTop)
local LABEL_SIZE = UDim2.fromOffset(Config.HUD.PracticeWidth, Config.HUD.PracticeHeight)
local LABEL_TEXT_SIZE = 16
local LABEL_TEXT_COLOR = Color3.fromRGB(255, 255, 255)
local LABEL_STROKE_TRANSPARENCY = 0.4
local SERVE_HINT = "LMB toss, LMB hit" -- T-048

local PracticeController = {}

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
		label.Text = PracticeMath.label(serverMode(), serverOpponents(), SERVE_HINT, n)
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

-- T-118: the owner menu's drill buttons. False when practice is off or the value is unknown (nothing sent).
function PracticeController:SetDrill(mode: unknown): boolean
	if not Config.Practice.Enabled or not PracticeMath.isMode(mode) then
		return false
	end
	local payload: Types.PracticeCommandPayload = { mode = mode :: PracticeMath.Mode }
	Net.PracticeCommand():FireServer(payload)
	return true
end

-- T-118: the owner menu's opponent buttons (explicit mode).
function PracticeController:SetOpponents(mode: unknown): boolean
	if not Config.Practice.Enabled or not PracticeMath.isOpponents(mode) then
		return false
	end
	local payload: Types.PracticeDummiesPayload = { mode = mode :: PracticeMath.Opponents }
	Net.PracticeDummies():FireServer(payload)
	return true
end

function PracticeController:ServerMode(): PracticeMath.Mode
	return serverMode()
end

function PracticeController:ServerOpponents(): PracticeMath.Opponents
	return serverOpponents()
end

function PracticeController:Init() end

function PracticeController:Start()
	if not Config.Practice.Enabled then
		return
	end
	createLabel()
	Workspace:GetAttributeChangedSignal(PracticeMath.MODE_ATTRIBUTE):Connect(render)
	Workspace:GetAttributeChangedSignal(PracticeMath.OPPONENTS_ATTRIBUTE):Connect(render)
	Workspace:GetAttributeChangedSignal(PracticeMath.HUMANS_ATTRIBUTE):Connect(render)
end

return PracticeController
