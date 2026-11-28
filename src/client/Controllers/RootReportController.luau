--!strict
-- RootReportController (R-064, A-055): streams the local character's HumanoidRootPart CFrame to the server
-- (Net.RootReport { clientTime = GameClock.now(), root }), so the server's lag-compensation history holds the body
-- where this client drew it, not Roblox's ~0.23 s-old interpolated copy (Q-020). One report per Heartbeat, at most
-- Config.Net.RootReportRate / s (HistoryStamp.nextSend), plus one at each take-off / touchdown edge (the Humanoid
-- leaving / entering the ground), so the server sees the exact transition. Nothing is sent while the game clock is
-- frozen, without a live character, or twice for the same clientTime. The server validates every report
-- (HistoryStamp: rate, time, RootTrustDistance, plausibility).
-- R-073 (A-058): each report also carries this client's own block flags at that instant, `airborne` (Humanoid Jumping /
-- Freefall, or no floor under it: the server's permissive rule) and `blockHeld` (ActionController:IsBlockHeld, what
-- Net.ActionState.blocking sends), so the server's continuous block resolve reads them on the root's clock. A change
-- of blockHeld sends an edge report too. The server only believes a true it can confirm from its own flags.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local HistoryStamp = require(ReplicatedStorage.Shared.HistoryStamp)
local Net = require(ReplicatedStorage.Shared.Net)
local Types = require(ReplicatedStorage.Shared.Types)
local ActionController = require(script.Parent.ActionController)

local RootReportController = {}

local player = Players.LocalPlayer
local remote: UnreliableRemoteEvent -- R-067
local nextDue: number? = nil
local lastSentTime = -math.huge
local stateConn: RBXScriptConnection? = nil
local lastBlockHeld = false

local function airborneState(state: Enum.HumanoidStateType): boolean
	return state == Enum.HumanoidStateType.Jumping or state == Enum.HumanoidStateType.Freefall
end

local function liveRoot(): (BasePart?, Humanoid?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return nil, nil
	end
	return root, humanoid
end

-- Sends one report now; false if nothing could be sent.
local function send(): boolean
	if GameClock.isFrozen() then
		return false
	end
	local root, humanoid = liveRoot()
	local t = GameClock.now()
	if not root or not humanoid or t <= lastSentTime then
		return false
	end
	lastSentTime = t
	local held = ActionController:IsBlockHeld()
	lastBlockHeld = held
	local payload: Types.RootReportPayload = {
		clientTime = t,
		root = root.CFrame,
		airborne = airborneState(humanoid:GetState()) or humanoid.FloorMaterial == Enum.Material.Air,
		blockHeld = held,
	}
	remote:FireServer(payload)
	return true
end

local function onHeartbeat()
	if ActionController:IsBlockHeld() ~= lastBlockHeld then
		send() -- R-073: the block press / release edge (pacing unchanged)
	end
	local due, newNext = HistoryStamp.nextSend(nextDue, GameClock.localNow(), Config.Net.RootReportRate)
	if due then
		if send() then
			nextDue = newNext
		end
	end
end

local function watch(character: Model)
	if stateConn then
		stateConn:Disconnect()
		stateConn = nil
	end
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return
	end
	stateConn = humanoid.StateChanged:Connect(
		function(old: Enum.HumanoidStateType, new: Enum.HumanoidStateType)
			if airborneState(old) ~= airborneState(new) then
				send() -- the take-off / touchdown edge
			end
		end
	)
end

function RootReportController:Init()
	remote = Net.RootReport()
end

function RootReportController:Start()
	player.CharacterAdded:Connect(watch)
	if player.Character then
		task.spawn(watch, player.Character)
	end
	RunService.Heartbeat:Connect(onHeartbeat)
end

return RootReportController
