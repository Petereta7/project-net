--!strict
-- GraphicsController (T-042): applies the Graphics tab's client-local settings, live (ClientSettings.Changed).
--
--   * Shadows: Lighting.GlobalShadows. On = the place's own value (read once at start), off = false. A client write to
--     Lighting doesn't replicate, so it only changes this player's view.
--   * PostEffects: a subtle BloomEffect + ColorCorrectionEffect ("NetBloom" / "NetColorCorrection") made once in
--     Lighting with Config.UI.Graphics values; the setting flips their Enabled.
--   * FpsCounter: small top-left label (below the Roblox top bar), updated every Config.UI.Graphics.FpsInterval
--     (frames counted on RenderStepped / elapsed time). Hidden = the ScreenGui disabled, nothing counted.
-- Ball shadow / landing marker / hitbox visuals / touch readout are read by their own controllers at use time.
-- Roblox's Graphics Quality is the player's own (Esc -> Settings); game scripts can't set it, so it isn't here.

local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local ClientSettings = require(script.Parent.Parent.ClientSettings)

local GFX = Config.UI.Graphics
local UI = Config.UI.Settings

local GraphicsController = {}

local placeShadows = true
local bloom: BloomEffect
local colour: ColorCorrectionEffect
local fpsGui: ScreenGui
local fpsLabel: TextLabel
local frames = 0
local elapsed = 0

local function applyShadows()
	Lighting.GlobalShadows = placeShadows and ClientSettings.get("Shadows") == true
end

local function applyPostEffects()
	local on = ClientSettings.get("PostEffects") == true
	bloom.Enabled = on
	colour.Enabled = on
end

local function applyFps()
	local on = ClientSettings.get("FpsCounter") == true
	fpsGui.Enabled = on
	frames, elapsed = 0, 0
end

local function onFrame(dt: number)
	if not fpsGui.Enabled then
		return
	end
	frames += 1
	elapsed += dt
	if elapsed >= GFX.FpsInterval then
		fpsLabel.Text = `{math.floor(frames / elapsed + 0.5)} FPS`
		frames, elapsed = 0, 0
	end
end

local function build()
	bloom = Instance.new("BloomEffect")
	bloom.Name = "NetBloom"
	bloom.Intensity = GFX.BloomIntensity
	bloom.Size = GFX.BloomSize
	bloom.Threshold = GFX.BloomThreshold
	bloom.Parent = Lighting

	colour = Instance.new("ColorCorrectionEffect")
	colour.Name = "NetColorCorrection"
	colour.Brightness = GFX.Brightness
	colour.Contrast = GFX.Contrast
	colour.Saturation = GFX.Saturation
	colour.Parent = Lighting

	fpsGui = Instance.new("ScreenGui")
	fpsGui.Name = "NetFps"
	fpsGui.ResetOnSpawn = false
	fpsGui.IgnoreGuiInset = false
	fpsGui.DisplayOrder = 6
	fpsLabel = Instance.new("TextLabel")
	fpsLabel.Name = "Fps"
	fpsLabel.Text = "-- FPS"
	fpsLabel.Font = Enum.Font.GothamBold
	fpsLabel.TextSize = GFX.FpsTextSize
	fpsLabel.TextColor3 = Color3.fromRGB(UI.TextColour.R, UI.TextColour.G, UI.TextColour.B)
	fpsLabel.TextStrokeTransparency = 0.6
	fpsLabel.TextXAlignment = Enum.TextXAlignment.Left
	fpsLabel.BackgroundTransparency = 1
	fpsLabel.Position = UDim2.fromOffset(8, 4)
	fpsLabel.Size = UDim2.fromOffset(80, GFX.FpsTextSize + 4)
	fpsLabel.Parent = fpsGui
	fpsGui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function GraphicsController:Init() end

function GraphicsController:Start()
	placeShadows = Lighting.GlobalShadows
	build()
	applyShadows()
	applyPostEffects()
	applyFps()
	ClientSettings.Changed:Connect(function(key: string)
		if key == "Shadows" then
			applyShadows()
		elseif key == "PostEffects" then
			applyPostEffects()
		elseif key == "FpsCounter" then
			applyFps()
		end
	end)
	RunService.RenderStepped:Connect(PerfProbe.wrap("GraphicsController.onFrame", onFrame))
end

return GraphicsController
