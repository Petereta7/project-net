--!strict
-- DummyService (T-068, GDD 3.12b): Stillpoint practice dummies, so the coverage map can be tested solo. Practice only
-- (Config.Practice.Enabled).
--
-- Net.PracticeDummies { on } (Types.PracticeDummiesPayload; key 4, PracticeController) spawns / removes them. Workspace.NetDummies holds 6 server-owned
-- R15 rigs (Players:CreateHumanoidModelFromDescription with the Avatar.targetScales body), root anchored, facing the net
-- (-X), on side B:
--   * 1 blocker at (Stillpoint.DummyBlockerX, Stillpoint.DummyBlockerRootY, 0), hanging in the air with its block box
--     over the net top (attribute NetDummyBlock = true: its block box is active);
--   * 5 receivers standing at Stillpoint.DummyReceiverPairs (X, +-Z) and (Stillpoint.DummyBackReceiverX, 0).
-- Clients find them through the folder (StillpointController treats them like opponents: same block / receive boxes).
--
-- The blocker blocks for real: every Heartbeat (not while frozen) the live ball's move since the last frame is swept
-- against its block box (TouchMath.blockSweepFraction, tolerance 0: the dummy is server-owned, no lag), only a Spike / Feint coming into side B
-- (TouchMath.blockIncoming); a hit sets TouchMath.buildBlock at the entry time (power 1), kind Block, no toucher,
-- `[NET] Dummy block ...`. Receivers only stand there (they cover the map; they don't play the ball).
--
-- Debug bridge (Studio only): ServerStorage.NetDebug.DummyDebug (BindableFunction (on: boolean) -> number of dummies).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Avatar = require(ReplicatedStorage.Shared.Avatar)
local Config = require(ReplicatedStorage.Shared.Config)
local Court = require(ReplicatedStorage.Shared.Court)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Net = require(ReplicatedStorage.Shared.Net)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local BallService = require(script.Parent.BallService)

local FOLDER_NAME = "NetDummies"
local BLOCK_ATTRIBUTE = "NetDummyBlock"
local DUMMY_COLOR = Color3.fromRGB(150, 155, 170)
local REQUEST_INTERVAL = 0.5 -- s per player (rate limit)

local DummyService = {}

local folder: Folder? = nil
local blockerRoot: BasePart? = nil
local lastT: number? = nil
local lastRequest: { [Player]: number } = {}

local function makeRig(name: string, root: CFrame, block: boolean, parent: Folder): Model?
	local desc = Instance.new("HumanoidDescription")
	for prop, value in Avatar.targetScales() do
		(desc :: any)[prop] = value
	end
	local ok, model = pcall(function()
		return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
	end)
	if not ok or typeof(model) ~= "Instance" or not model:IsA("Model") then
		warn(`[NET] Dummy: could not build a rig: {model}`)
		return nil
	end
	local rig = model :: Model
	rig.Name = name
	local humanoid = rig:FindFirstChildOfClass("Humanoid")
	local hrp = rig:FindFirstChild("HumanoidRootPart")
	if not humanoid or not hrp or not hrp:IsA("BasePart") then
		rig:Destroy()
		return nil
	end
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid:SetStateEnabled(Enum.HumanoidStateType.Dead, false)
	for _, d in rig:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanTouch = false
			d.Color = DUMMY_COLOR
		end
	end
	hrp.Anchored = true
	rig:SetAttribute(BLOCK_ATTRIBUTE, block)
	-- A standing receiver: root at floor + hip height + half the root (the root CFrame passed in has Y = 0).
	local y = if block then root.Y else Court.FLOOR_Y + humanoid.HipHeight + hrp.Size.Y / 2
	rig:PivotTo(root.Rotation + Vector3.new(root.X, y, root.Z))
	rig.Parent = parent
	return rig
end

local function facingNet(x: number, y: number, z: number): CFrame
	local pos = Vector3.new(x, y, z)
	return CFrame.lookAt(pos, pos - Vector3.xAxis)
end

local function despawn()
	if folder then
		folder:Destroy()
	end
	folder = nil
	blockerRoot = nil
	lastT = nil
end

local function spawnAll(): number
	despawn()
	local f = Instance.new("Folder")
	f.Name = FOLDER_NAME
	f.Parent = Workspace
	folder = f
	local s = Config.Techniques.Stillpoint
	local blocker = makeRig("DummyBlocker", facingNet(s.DummyBlockerX, s.DummyBlockerRootY, 0), true, f)
	if blocker then
		local r = blocker:FindFirstChild("HumanoidRootPart")
		blockerRoot = if r and r:IsA("BasePart") then r else nil
	end
	local n = 0
	for _, p in s.DummyReceiverPairs do
		for _, sign in { 1, -1 } do
			n += 1
			makeRig(`DummyReceiver{n}`, facingNet(p.X, 0, sign * p.Z), false, f)
		end
	end
	makeRig("DummyReceiver5", facingNet(s.DummyBackReceiverX, 0, 0), false, f)
	local count = #f:GetChildren()
	print(string.format("[NET] Practice dummies on (%d)", count))
	return count
end

local function setOn(on: boolean): number
	if not Config.Practice.Enabled then
		return 0
	end
	if on then
		return spawnAll()
	end
	despawn()
	print("[NET] Practice dummies off")
	return 0
end

local function step()
	local root = blockerRoot
	if not root or not root.Parent or GameClock.isFrozen() then
		lastT = nil
		return
	end
	local t = GameClock.now()
	local from = lastT
	lastT = t
	local traj = BallService:GetLiveTrajectory()
	local kind = BallService:GetLiveTouch()
	if not traj or not from or (kind ~= "Spike" and kind ~= "Feint") then
		return
	end
	local start = math.max(from, traj.t0)
	if t <= start then
		return
	end
	local a, b = Trajectory.positionAt(traj, start), Trajectory.positionAt(traj, t)
	local cf = root.CFrame
	local fraction = TouchMath.blockSweepFraction(a, b, cf, 1, 0) -- server-owned: no lag tolerance
	if not fraction then
		return
	end
	local hitT = TouchMath.entryTime(start, t, fraction)
	if not TouchMath.blockIncoming(Trajectory.velocityAt(traj, hitT), cf) then
		return
	end
	local newTraj = TouchMath.buildBlock(traj, hitT, cf, 1, 1, kind)
	local p = newTraj.p0
	print(string.format("[NET] Dummy block of a %s at (%.2f, %.2f, %.2f)", tostring(kind), p.X, p.Y, p.Z))
	BallService:SetTrajectory(newTraj, "Block", nil)
end

-- T-068: are the practice dummies out?
function DummyService:IsOn(): boolean
	return folder ~= nil
end

function DummyService:Init() end

function DummyService:Start()
	if not Config.Practice.Enabled then
		return
	end
	Net.PracticeDummies().OnServerEvent:Connect(function(player: Player, payload: unknown)
		local real = GameClock.realNow()
		local last = lastRequest[player]
		if last and real - last < REQUEST_INTERVAL then
			return
		end
		lastRequest[player] = real
		if type(payload) ~= "table" then
			return
		end
		local on = (payload :: { [any]: unknown }).on
		if type(on) == "boolean" then
			setOn(on)
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		lastRequest[player] = nil
	end)
	RunService.Heartbeat:Connect(step)

	if RunService:IsStudio() then
		local debugFolder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
		debugFolder.Name = "NetDebug"
		debugFolder.Parent = ServerStorage
		local fn = Instance.new("BindableFunction")
		fn.Name = "DummyDebug"
		fn.OnInvoke = function(on: boolean): number
			return setOn(on == true)
		end
		fn.Parent = debugFolder
	end
end

return DummyService
