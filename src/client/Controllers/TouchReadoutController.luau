--!strict
-- TouchReadoutController (T-029): practice/debug touch readout (top-right) for the feel tests.
--
-- Built only while Config.Practice.Enabled; otherwise it builds nothing and connects nothing. Shown while the
-- TouchReadout setting is on (T-042 ClientSettings, default Config.Debug.ShowTouchReadout; toggled live). No remotes of its own and no server changes: it listens to ActionController.TouchReport and to the
-- existing Net.BallTrajectory / Net.TouchRejected events.
--
-- * A "request" report waits for its answer: the BallTrajectory whose toucher is the local UserId and whose requestTime
--   equals the request's clientTime (R-005 echo) -> accepted line (speed = |v0|, distance = horizontal p0 -> BallSim.plan
--   landing); a TouchRejected with the same clientTime -> rejected line (red); neither within Ball.PredictionTimeout ->
--   "(no server answer)" line.
-- * A "whiff" report -> whiff line (yellow) at once.
-- Lines: ScreenGui "NetTouchReadout", monospace (Enum.Font.Code), newest on top, the last Debug.ReadoutLines kept. The
-- TextLabels are created once in Start and reused.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BallSim = require(ReplicatedStorage.Shared.BallSim)
local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local TouchReadout = require(ReplicatedStorage.Shared.TouchReadout)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local Types = require(ReplicatedStorage.Shared.Types)
local ActionController = require(script.Parent.ActionController)
local ClientSettings = require(script.Parent.Parent.ClientSettings)

local TouchReadoutController = {}

local ACCEPTED_COLOUR = Color3.fromRGB(255, 255, 255)
local WHIFF_COLOUR = Color3.fromRGB(255, 220, 60)
local REJECTED_COLOUR = Color3.fromRGB(255, 80, 80)
local LINE_HEIGHT = 18
local WIDTH = 420
local MARGIN = 10 -- right edge
local TOP = 40 -- below the practice mode label (top-centre, 8 + 24 px), which narrow screens overlap

type Line = { text: string, colour: Color3 }
type Pending = {
	kind: string,
	charge: number,
	power: number,
	timing: number?,
	clientTime: number,
}

local lines: { Line } = {} -- newest first
local labels: { TextLabel } = {}
local pending: { Pending } = {}

local function render()
	for i, label in labels do
		local line = lines[i]
		if line then
			label.Text = line.text
			label.TextColor3 = line.colour
			label.Visible = true
		else
			label.Visible = false
		end
	end
end

local function push(text: string, colour: Color3)
	table.insert(lines, 1, { text = text, colour = colour })
	while #lines > Config.Debug.ReadoutLines do
		table.remove(lines)
	end
	render()
end

-- Remove and return the pending request sent at `clientTime`, if any.
local function takePending(clientTime: number?): Pending?
	if clientTime == nil then
		return nil
	end
	for i, p in pending do
		if p.clientTime == clientTime then
			table.remove(pending, i)
			return p
		end
	end
	return nil
end

local function onReport(report: ActionController.TouchReport)
	if report.outcome == "whiff" then
		push(TouchReadout.formatWhiff(report.kind, report.late), WHIFF_COLOUR)
		return
	end
	local clientTime = report.clientTime
	if clientTime == nil then
		return
	end
	local p: Pending = {
		kind = report.kind,
		charge = report.charge,
		power = report.power,
		timing = report.timing,
		clientTime = clientTime,
	}
	table.insert(pending, p)
	task.delay(Config.Ball.PredictionTimeout, function()
		local index = table.find(pending, p)
		if index then
			table.remove(pending, index)
			push(TouchReadout.formatNoAnswer(p.kind), REJECTED_COLOUR)
		end
	end)
end

local function onTrajectory(payload: Types.BallTrajectoryPayload?)
	if payload == nil or payload.toucher ~= Players.LocalPlayer.UserId then
		return
	end
	local p = takePending(payload.requestTime)
	if not p then
		return
	end
	local traj =
		Trajectory.new(payload.p0, payload.v0, payload.t0, payload.curves, payload.gravity, payload.drag)
	local landPos = BallSim.plan(traj).landPos
	local offset = landPos - payload.p0
	push(
		TouchReadout.formatAccepted({
			kind = p.kind,
			charge = p.charge,
			power = p.power,
			timing = p.timing,
			speed = payload.v0.Magnitude,
			distance = Vector3.new(offset.X, 0, offset.Z).Magnitude,
		}),
		ACCEPTED_COLOUR
	)
end

local function onRejected(payload: Types.TouchRejectedPayload)
	local p = takePending(payload.clientTime)
	if p then
		push(TouchReadout.formatRejected(p.kind, payload.reason), REJECTED_COLOUR)
	end
end

local function build()
	local gui = Instance.new("ScreenGui")
	gui.Name = "NetTouchReadout"
	gui.ResetOnSpawn = false

	local count = Config.Debug.ReadoutLines
	local frame = Instance.new("Frame")
	frame.Name = "Lines"
	frame.AnchorPoint = Vector2.new(1, 0)
	frame.Position = UDim2.new(1, -MARGIN, 0, TOP)
	frame.Size = UDim2.fromOffset(WIDTH, LINE_HEIGHT * count)
	frame.BackgroundTransparency = 1
	frame.Parent = gui

	for i = 1, count do
		local label = Instance.new("TextLabel")
		label.Name = `Line{i}`
		label.BackgroundTransparency = 1
		label.Position = UDim2.fromOffset(0, (i - 1) * LINE_HEIGHT)
		label.Size = UDim2.new(1, 0, 0, LINE_HEIGHT)
		label.Font = Enum.Font.Code
		label.TextSize = 16
		label.TextXAlignment = Enum.TextXAlignment.Right
		label.TextStrokeTransparency = 0.5
		label.Visible = false
		label.Parent = frame
		labels[i] = label
	end

	gui.Enabled = ClientSettings.get("TouchReadout") == true
	ClientSettings.Changed:Connect(function(key: string, value: any)
		if key == "TouchReadout" then
			gui.Enabled = value == true
		end
	end)
	gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function TouchReadoutController:Init() end

function TouchReadoutController:Start()
	if not Config.Practice.Enabled then
		return
	end
	build()
	ActionController.TouchReport:Connect(onReport)
	Net.BallTrajectory().OnClientEvent:Connect(onTrajectory)
	Net.TouchRejected().OnClientEvent:Connect(onRejected)
end

return TouchReadoutController
