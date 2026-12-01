--!strict
-- AutoPositionController (T-132 slice 2, A-121): the short fade when the server puts this player on its rally-start
-- spot (auto positions 1-6). Net.AutoPosition (server -> this client only, AutoPositions.FadePayload) arrives right after
-- the instant server move; the screen goes black and clears over Match.FadeTime (AutoPositions.fadeTransparency). No
-- input is held: the player may move at once. A malformed payload (AutoPositions.readFade) is ignored.
-- Exits: the fade ends on its own after Match.FadeTime (a new move restarts it); FadeTime 0 = no fade; a respawn keeps
-- the screen (ResetOnSpawn false) and the fade still ends on time.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local AutoPositions = require(ReplicatedStorage.Shared.AutoPositions)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local Net = require(ReplicatedStorage.Shared.Net)
local Tune = require(ReplicatedStorage.Shared.Tune)

local AutoPositionController = {}

local cover: Frame? = nil
local elapsed: number? = nil -- seconds of the running fade (RenderStepped dt: screen time, clears even in a freeze)
local stepConn: RBXScriptConnection? = nil

local function ensureCover(): Frame?
	if cover then
		return cover
	end
	local player = Players.LocalPlayer
	local gui = player and player:FindFirstChildOfClass("PlayerGui")
	if not gui then
		return nil
	end
	local screen = Instance.new("ScreenGui")
	screen.Name = "NetAutoPositionFade"
	screen.ResetOnSpawn = false
	screen.IgnoreGuiInset = true
	screen.DisplayOrder = 30
	local frame = Instance.new("Frame")
	frame.Name = "Cover"
	frame.Size = UDim2.fromScale(1, 1)
	frame.BackgroundColor3 = Color3.new(0, 0, 0)
	frame.BackgroundTransparency = 1
	frame.BorderSizePixel = 0
	frame.Visible = false
	frame.Active = false
	frame.Parent = screen
	screen.Parent = gui
	cover = frame
	return frame
end

local function stop()
	local conn = stepConn
	if conn then
		conn:Disconnect()
	end
	stepConn, elapsed = nil, nil
	if cover then
		cover.Visible = false
		cover.BackgroundTransparency = 1
	end
end

local function step(dt: number)
	local frame, e = cover, elapsed
	if not frame or not e then
		stop()
		return
	end
	e += dt
	elapsed = e
	local alpha = AutoPositions.fadeTransparency(e, Tune.get("Match.FadeTime"))
	frame.BackgroundTransparency = alpha
	if alpha >= 1 then
		stop()
	end
end

local function onMoved(payload: unknown)
	if AutoPositions.readFade(payload) == nil then
		return
	end
	if Tune.get("Match.FadeTime") <= 0 then
		return
	end
	local frame = ensureCover()
	if not frame then
		return
	end
	elapsed = 0
	frame.BackgroundTransparency = 0
	frame.Visible = true
	if not stepConn then
		stepConn = RunService.RenderStepped:Connect(PerfProbe.wrap("AutoPositionController.step", step))
	end
end

function AutoPositionController:Init() end

function AutoPositionController:Start()
	Net.AutoPosition().OnClientEvent:Connect(onMoved)
end

return AutoPositionController
