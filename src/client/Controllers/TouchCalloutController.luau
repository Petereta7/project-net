--!strict
-- TouchCalloutController (T-187 item 7): failure and timing feedback for our own touches, in matches and practice.
-- One short line under the screen centre plus a sound; the newest callout replaces the last. Decisions are pure
-- (shared/TouchCallout); this file only listens and draws. No remotes of its own.
--
--   * ActionController.TouchReport "whiff" -> swish + EARLY / LATE 40 ms / LATE (no text with no ball in play), on the
--     frame the whiff is decided.
--   * ActionController.TouchReport "request" with a predicted grade -> the grade line + blip on the fire frame.
--   * Net.BallTrajectory echo of our request (payload.grade, toucher's copy only) -> the corrected grade when it
--     differs; Net.TouchRejected for our request -> fizzle + the reason (replaces the predicted grade).
-- Setting: TouchCallouts (text and sounds; off = nothing shown or played). Sounds also follow SoundVolume and the
-- replay mute (ContactFeedback). The label is made once in Start and reused.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local FeedbackMath = require(ReplicatedStorage.Shared.FeedbackMath)
local Net = require(ReplicatedStorage.Shared.Net)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local TouchCallout = require(ReplicatedStorage.Shared.TouchCallout)
local Types = require(ReplicatedStorage.Shared.Types)
local ActionController = require(script.Parent.ActionController)
local ContactFeedback = require(script.Parent.ContactFeedback)
local ClientSettings = require(script.Parent.Parent.ClientSettings)

local TouchCalloutController = {}

local HUD = Config.HUD
local C = HUD.Callout

local label: TextLabel
local scale: UIScale
local shownAt = -math.huge -- GameClock.localNow() of the current callout (its life runs from here)
local pending = TouchCallout.newPending()

local function rgb(c: { R: number, G: number, B: number }): Color3
	return Color3.fromRGB(c.R, c.G, c.B)
end

local function enabled(): boolean
	return ClientSettings.get("TouchCallouts") == true
end

-- Show `callout` now (text + sound). The text, if any, replaces the current line and restarts its life.
local function show(callout: TouchCallout.Callout?)
	if callout == nil or not enabled() then
		return
	end
	if callout.sound then
		ContactFeedback:CalloutSound(callout.sound, callout.grade)
	end
	local text = callout.text
	if text == nil then
		return
	end
	label.Text = text
	label.TextColor3 = rgb((C.Colours :: any)[callout.colour])
	shownAt = GameClock.localNow()
	local s, transparency = TouchCallout.look(0)
	scale.Scale = s or 1
	label.TextTransparency = transparency
	label.TextStrokeTransparency = 0.4 + 0.6 * transparency
	label.Visible = true
end

local function render()
	if not label.Visible then
		return
	end
	local s, transparency = TouchCallout.look(GameClock.localNow() - shownAt)
	if s == nil then
		label.Visible = false
		return
	end
	scale.Scale = s
	label.TextTransparency = transparency
	label.TextStrokeTransparency = 0.4 + 0.6 * transparency
end

local mashed: { [number]: boolean? } = {} -- T-188 part C: request times whose press anti-mash capped

local function onReport(report: ActionController.TouchReport)
	if report.outcome == "whiff" then
		show(TouchCallout.whiff(report.late, report.side))
		return
	end
	local clientTime = report.clientTime
	if clientTime == nil then
		return
	end
	TouchCallout.expire(pending, clientTime, Config.Ball.PredictionTimeout)
	TouchCallout.remember(pending, clientTime, report.grade)
	for t in mashed do
		if clientTime - t > Config.Ball.PredictionTimeout then
			mashed[t] = nil -- its echo is lost (as TouchCallout.expire)
		end
	end
	mashed[clientTime] = report.mashed -- T-188 part C: this press's echo is capped too
	if report.grade then
		show(TouchCallout.graded(report.grade))
	end
end

local function onTrajectory(payload: Types.BallTrajectoryPayload?)
	if payload == nil or payload.toucher ~= Players.LocalPlayer.UserId then
		return
	end
	local requestTime = payload.requestTime
	local grade: any = payload.grade
	if requestTime ~= nil then
		-- T-188 part C: a mashed press stays capped at good when the server's grade comes back perfect
		grade = FeedbackMath.mashEcho(grade, mashed[requestTime] == true)
		mashed[requestTime] = nil
	end
	show(TouchCallout.onEcho(pending, requestTime, grade))
end

local function onRejected(payload: Types.TouchRejectedPayload)
	if type(payload) ~= "table" or type(payload.reason) ~= "string" then
		return
	end
	show(TouchCallout.onReject(pending, payload.clientTime, payload.reason))
end

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "NetTouchCallout"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 5

	label = Instance.new("TextLabel")
	label.Name = "Callout"
	label.AnchorPoint = Vector2.new(0.5, 0.5)
	label.Position = UDim2.fromScale(0.5, C.Y)
	label.Size = UDim2.fromOffset(C.Width, C.Height)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.GothamBold
	label.TextSize = C.Height - 6
	label.TextStrokeColor3 = Color3.new(0, 0, 0)
	label.Visible = false
	label.Parent = gui

	scale = Instance.new("UIScale")
	scale.Parent = label

	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function TouchCalloutController:Init() end

function TouchCalloutController:Start()
	build()
	ActionController.TouchReport:Connect(onReport)
	Net.BallTrajectory().OnClientEvent:Connect(onTrajectory)
	Net.TouchRejected().OnClientEvent:Connect(onRejected)
	ClientSettings.Changed:Connect(function(key: string, value: any)
		if key == "TouchCallouts" and value ~= true then
			label.Visible = false
		end
	end)
	RunService.RenderStepped:Connect(PerfProbe.wrap("TouchCalloutController.render", render))
end

return TouchCalloutController
