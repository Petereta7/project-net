--!strict
-- ReceiveRingController (T-201): the receive timing ring's view. One pooled, thin ring (a BillboardGui circle outline
-- with a clear centre, T-188's receive orange) around the drawn ball, only on this client and only for a ball we may be
-- receiving (ReceiveRing.mine: it came from the other half and we didn't touch it) whose path crosses our own receive
-- box's PERFECT zone (ReceiveRing.target, the server's grade rule). It shrinks to its end size on the perfect moment and
-- fades (ReceiveRing.look). Client-only and cosmetic: no remotes, nothing sent, the ball and every touch unchanged.
--
-- Hidden: setting ReceiveRing off; no ball in flight (rally end, dead ball, held / tossed serve); a path we touched
-- (our own touch, practice touches included) or one from our own half; while a replay is open (ReplayController state
-- not "closed"); after our whiff, until the drawn path changes; no live character.
-- Timing runs on the drawn clock (BallRenderer:GetBallTimes, the time the drawn ball and our hit tests use).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local ReceiveRing = require(ReplicatedStorage.Shared.ReceiveRing)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local ActionController = require(script.Parent.ActionController)
local BallRenderer = require(script.Parent.BallRenderer)
local ReplayController = require(script.Parent.ReplayController)
local ClientSettings = require(script.Parent.Parent.ClientSettings)

local ReceiveRingController = {}

local R = Config.HUD.ReceiveRing

local anchor: Part
local billboard: BillboardGui
local stroke: UIStroke
local whiffedOn: Trajectory.Trajectory? = nil -- the drawn path our last whiff was on (no ring on it any more)
-- The last found target and what it was found for: reused while the path, the multiplier and our root (within
-- CACHE_MOVE studs / CACHE_TURN of the facing) stay the same, so a player standing to receive pays for one scan. A nil
-- answer is never cached (the window comes into the horizon later).
local CACHE_MOVE = 0.1
local CACHE_TURN = 0.9995
local cached: { traj: Trajectory.Trajectory, root: CFrame, mult: number, target: number }? = nil

local function targetFor(
	traj: Trajectory.Trajectory,
	root: CFrame,
	mult: number,
	now: number,
	landTime: number?
): number?
	local c = cached
	if
		c
		and c.traj == traj
		and c.mult == mult
		and (c.root.Position - root.Position).Magnitude <= CACHE_MOVE
		and c.root.LookVector:Dot(root.LookVector) >= CACHE_TURN
	then
		return c.target
	end
	local target = ReceiveRing.target(traj, root, mult, now, landTime)
	cached = if target then { traj = traj, root = root, mult = mult, target = target } else nil
	return target
end

local function hide()
	billboard.Enabled = false
	anchor.Parent = nil
end

local function liveRoot(): BasePart?
	local character = Players.LocalPlayer.Character
	if not character then
		return nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil
	end
	return root
end

local function render()
	if ClientSettings.get("ReceiveRing") ~= true or ReplayController:GetState() ~= "closed" then
		hide()
		return
	end
	local traj = BallRenderer:GetTrajectory()
	local ballPos = BallRenderer:GetBallPosition()
	local _, drawTime = BallRenderer:GetBallTimes()
	local root = liveRoot()
	if traj == nil or ballPos == nil or drawTime == nil or root == nil or traj == whiffedOn then
		hide()
		return
	end
	local me = Players.LocalPlayer.UserId
	if not ReceiveRing.mine(ReceiveRing.startOf(traj), root.Position, BallRenderer:GetToucher(), me) then
		hide()
		return
	end
	local target =
		targetFor(traj, root.CFrame, ActionController:GetHitboxMult(), drawTime, BallRenderer:GetLandTime())
	if target == nil then
		hide()
		return
	end
	local size, transparency = ReceiveRing.look(target - drawTime, ReceiveRing.leadFor(target, traj.t0))
	if size == nil then
		hide()
		return
	end
	anchor.CFrame = CFrame.new(ballPos)
	anchor.Parent = Workspace
	billboard.Size = UDim2.fromScale(size, size) -- BillboardGui scale = studs
	stroke.Transparency = transparency
	billboard.Enabled = true
end

local function build()
	anchor = Instance.new("Part")
	anchor.Name = "NetReceiveRingAnchor"
	anchor.Anchored = true
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor.Transparency = 1
	anchor.Size = Vector3.one * 0.05

	billboard = Instance.new("BillboardGui")
	billboard.Name = "NetReceiveRing"
	billboard.Adornee = anchor
	billboard.AlwaysOnTop = true -- the centre is clear, so the ball always shows through
	billboard.LightInfluence = 0
	billboard.Size = UDim2.fromScale(R.StartSize, R.StartSize)
	billboard.Enabled = false
	billboard.ResetOnSpawn = false

	local circle = Instance.new("Frame")
	circle.Name = "Ring"
	circle.Size = UDim2.fromScale(1, 1)
	circle.BackgroundTransparency = 1 -- a clear centre: only the stroke draws
	circle.BorderSizePixel = 0
	circle.Parent = billboard

	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0.5, 0)
	corner.Parent = circle

	stroke = Instance.new("UIStroke")
	stroke.Color = Color3.fromRGB(R.Colour.R, R.Colour.G, R.Colour.B)
	stroke.Thickness = R.Stroke
	stroke.Transparency = R.Transparency
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = circle

	billboard.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function ReceiveRingController:Init() end

function ReceiveRingController:Start()
	build()
	ActionController.TouchReport:Connect(function(report: ActionController.TouchReport)
		if report.outcome == "whiff" then
			whiffedOn = BallRenderer:GetTrajectory()
			hide()
		end
	end)
	ClientSettings.Changed:Connect(function(key: string, value: any)
		if key == "ReceiveRing" and value ~= true then
			hide()
		end
	end)
	RunService.RenderStepped:Connect(PerfProbe.wrap("ReceiveRingController.render", render))
end

return ReceiveRingController
