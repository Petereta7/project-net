--!strict
-- HitboxButtonController (T-221, human 8:33 AM PST Dec 6): a small "Hitboxes: On / Off" button in the bottom-left corner.
-- A press flips the same ClientSettings value as the M menu's Graphics > "Hitbox visuals" row (HUDMath.toggleHitboxes,
-- key HUDMath.HITBOX_SETTING = "HitboxVisuals"; no setting of its own), so the two always agree and SettingsSync saves
-- it. Off only hides the drawing (HitboxVisualizer unparents NetHitboxes); the hitboxes still exist (hit tests are
-- TouchMath, not the parts), and the hitbox editor's focused box still draws as before (T-111).
--
-- * Where: HUDMath.hitboxButtonRect: Margin from the left and bottom edges; lifted above a HUD bar it would overlap (a
--   narrow window) and, on a touch screen, above Roblox's thumbstick. Re-placed when the GUI area changes size.
-- * Hidden while a replay is open (ReplayController state not "closed": the replay list's progress bar sits at the
--   bottom-left).
-- * The click is a GuiButton click, so it reaches InputController as a gameProcessed pointer press and is dropped there
--   (InputGate.dropReason "gui"): pressing the button never fires PrimaryHit. In shift lock the cursor is held in the
--   centre: free it (hold FreeMouse, Left Alt) or turn shift lock off to click. It takes no keys.
-- * Shown to every player: it is their own view only.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Config = require(ReplicatedStorage.Shared.Config)
local HUDMath = require(ReplicatedStorage.Shared.HUDMath)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local ReplayController = require(script.Parent.ReplayController)
local ClientSettings = require(script.Parent.Parent.ClientSettings)

local HitboxButtonController = {}

local B = Config.HUD.HitboxButton

local gui: ScreenGui
local button: TextButton

local function place()
	local size = gui.AbsoluteSize
	if size.X <= 0 or size.Y <= 0 then
		return
	end
	local r = HUDMath.hitboxButtonRect(size.X, size.Y, 1, UserInputService.TouchEnabled)
	button.Position = UDim2.fromOffset(r.x, r.y)
	button.Size = UDim2.fromOffset(r.w, r.h)
end

local function refresh()
	button.Text = HUDMath.hitboxButtonText(ClientSettings.get(HUDMath.HITBOX_SETTING) == true)
end

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "NetHitboxButton"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = false

	button = Instance.new("TextButton")
	button.Name = "HitboxToggle"
	button.Size = UDim2.fromOffset(B.Width, B.Height)
	button.BackgroundColor3 = Color3.fromRGB(25, 25, 30)
	button.BackgroundTransparency = 0.35
	button.BorderSizePixel = 0
	button.AutoButtonColor = true
	button.TextColor3 = Color3.new(1, 1, 1)
	button.Font = Enum.Font.GothamBold
	button.TextSize = B.Height - 14
	button.Parent = gui
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 6)
	corner.Parent = button

	button.Activated:Connect(function()
		HUDMath.toggleHitboxes(ClientSettings)
	end)
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

local function step()
	local show = ReplayController:GetState() == "closed"
	if button.Visible ~= show then
		button.Visible = show
	end
end

function HitboxButtonController:Init() end

function HitboxButtonController:Start()
	build()
	refresh()
	place()
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(place)
	ClientSettings.Changed:Connect(function(key: string)
		if key == HUDMath.HITBOX_SETTING then
			refresh()
		end
	end)
	RunService.Heartbeat:Connect(PerfProbe.wrap("HitboxButtonController.step", step))
end

return HitboxButtonController
