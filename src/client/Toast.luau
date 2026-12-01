--!strict
-- Toast (T-039): a small centred message that fades after a moment ("Shift lock on"). Plain style of our own;
-- T-041's settings menu reuses it. One toast at a time: a new one replaces the current one.
--
--     local Toast = require(script.Parent.Parent.Toast) -- from a Controller
--     Toast.show("Shift lock off")          -- Config.HUD.ToastDuration s
--     Toast.show("Saved", 2)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local Toast = {}

local label: TextLabel? = nil
local serial = 0

local function build(): TextLabel
	local gui = Instance.new("ScreenGui")
	gui.Name = "NetToast"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 70 -- T-122 owner rows: above every panel (owner window 60), so a click's answer is never hidden under it
	local text = Instance.new("TextLabel")
	text.Name = "Message"
	text.AnchorPoint = Vector2.new(0.5, 0.5)
	text.Position = UDim2.fromScale(0.5, 0.62)
	text.AutomaticSize = Enum.AutomaticSize.X
	text.Size = UDim2.fromOffset(0, 30)
	text.BackgroundColor3 = Color3.fromRGB(20, 20, 25)
	text.BackgroundTransparency = 0.25
	text.BorderSizePixel = 0
	text.Font = Enum.Font.GothamMedium
	text.TextSize = 16
	text.TextColor3 = Color3.fromRGB(240, 240, 245)
	text.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = text
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 14)
	padding.PaddingRight = UDim.new(0, 14)
	padding.Parent = text
	text.Parent = gui
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
	return text
end

function Toast.show(message: string, duration: number?)
	local text = label or build()
	label = text
	serial += 1
	local mine = serial
	text.Text = message
	text.Visible = true
	task.delay(duration or Config.HUD.ToastDuration, function()
		if serial == mine then
			text.Visible = false
		end
	end)
end

return Toast
