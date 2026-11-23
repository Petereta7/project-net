--!strict
-- BallRenderer: draws the ball from the server's Trajectory every frame (T-006, ARCHITECTURE 3.2).
--
-- One local, anchored, non-colliding part. Each RenderStepped it is placed at
-- Trajectory.positionAt(traj, workspace:GetServerTimeNow()), clamped to the predicted landing point so a
-- landed ball rests on the floor (the plan's landing point is the ball centre, one radius up). Net bounces, tape
-- deflections and antenna-fault drops are predicted locally (see render).
-- Hidden (parented to nil) while there is no trajectory.
-- With Config.Ball.ShowLandingMarker, a flat disc marks the predicted landing point while the ball is in flight.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local BallSim = require(ReplicatedStorage.Shared.BallSim)
local Config = require(ReplicatedStorage.Shared.Config)
local Court = require(ReplicatedStorage.Shared.Court)
local Net = require(ReplicatedStorage.Shared.Net)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local Types = require(ReplicatedStorage.Shared.Types)

-- Placeholder look (not gameplay values).
local BALL_COLOR = Color3.fromRGB(255, 220, 60)
local MARKER_COLOR = Color3.fromRGB(255, 80, 80)
local MARKER_TRANSPARENCY = 0.4
local MARKER_DIAMETER_SCALE = 1.5 -- marker disc diameter relative to the ball
local MARKER_THICKNESS = 0.05
local MARKER_LIFT = 0.03 -- above the floor/lines so it doesn't z-fight

type Trajectory = Trajectory.Trajectory

local BallRenderer = {}

local ball: Part
local marker: Part
local traj: Trajectory? = nil
local plan: BallSim.Plan? = nil

local function makePart(name: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	return part
end

local function onTrajectory(payload: Types.BallTrajectoryPayload?)
	if payload == nil then
		traj = nil
		plan = nil
		ball.Parent = nil
		marker.Parent = nil
		return
	end
	local newTraj =
		Trajectory.new(payload.p0, payload.v0, payload.t0, payload.curves, payload.gravity, payload.drag)
	traj = newTraj
	plan = BallSim.plan(newTraj)
	ball.Parent = Workspace
end

local inFlight = false

local function render()
	local t, p = traj, plan
	if not t or not p then
		inFlight = false
		return
	end
	local now = Workspace:GetServerTimeNow()
	-- Predict the net bounce locally (same deterministic BallSim as the server) so the ball never visibly
	-- passes through the net while the server's bounce trajectory is in transit. The server's broadcast
	-- replaces this with an identical trajectory.
	local netTime = p.netTime
	if netTime and now >= netTime then
		t = BallSim.netBounce(t, netTime)
		p = BallSim.plan(t)
		traj, plan = t, p
	end
	local tapeTime = p.tapeTime
	if tapeTime and now >= tapeTime then
		t = BallSim.tapeDeflect(t, tapeTime)
		p = BallSim.plan(t)
		traj, plan = t, p
	end
	local faultTime = p.faultTime
	if faultTime and now >= faultTime then
		t = BallSim.dropAt(t, faultTime)
		p = BallSim.plan(t)
		traj, plan = t, p
	end
	inFlight = now < p.landTime
	ball.Position = if inFlight then Trajectory.positionAt(t, now) else p.landPos

	if Config.Ball.ShowLandingMarker and inFlight then
		local floorPoint = Vector3.new(p.landPos.X, Court.FLOOR_Y + MARKER_LIFT, p.landPos.Z)
		marker.CFrame = CFrame.new(floorPoint) * CFrame.Angles(0, 0, math.pi / 2)
		marker.Parent = Workspace
	else
		marker.Parent = nil
	end
end

-- T-015: where the ball is drawn this frame while it is in flight (nil when hidden or landed). Used by
-- ActionController for the client-side hitbox check before sending a TouchRequest.
function BallRenderer:GetBallPosition(): Vector3?
	if not inFlight or ball.Parent == nil then
		return nil
	end
	return ball.Position
end

function BallRenderer:Init()
	ball = makePart("Ball")
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.one * Config.Ball.Diameter
	ball.Color = BALL_COLOR

	marker = makePart("BallLandingMarker")
	marker.Shape = Enum.PartType.Cylinder
	local d = Config.Ball.Diameter * MARKER_DIAMETER_SCALE
	marker.Size = Vector3.new(MARKER_THICKNESS, d, d) -- cylinder axis is X; rotated upright in render()
	marker.Color = MARKER_COLOR
	marker.Transparency = MARKER_TRANSPARENCY
end

function BallRenderer:Start()
	Net.BallTrajectory().OnClientEvent:Connect(onTrajectory)
	RunService.RenderStepped:Connect(render)
end

return BallRenderer
