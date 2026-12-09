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
-- R-087 (T-109): once a lean source is set (SetLeanSource, T-109 part 2's held A / D side while blocking: -1 / 0 / 1),
-- each report also carries `lean`, and a change of side sends an edge report, so the server's server-resolved blocks
-- and feint tops read the side on the root's clock (HistoryStamp.leanAt). No source = no field (upright).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local HistoryStamp = require(ReplicatedStorage.Shared.HistoryStamp)
local Net = require(ReplicatedStorage.Shared.Net)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Types = require(ReplicatedStorage.Shared.Types)
local ActionController = require(script.Parent.ActionController)

local RootReportController = {}

local player = Players.LocalPlayer
local remote: UnreliableRemoteEvent -- R-067
local nextDue: number? = nil
local lastSentTime = -math.huge
local stateConn: RBXScriptConnection? = nil
local lastBlockHeld = false
local leanSource: (() -> number)? = nil
local lastLean = 0

-- R-245: the state half of R-073's airborne rule (TouchMath.airborneState, shared with ActionController's take-off carry).
local function airborneState(state: Enum.HumanoidStateType): boolean
	return TouchMath.airborneState(state.Name, false)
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
	local source = leanSource
	local lean = if source then source() else nil
	lastLean = lean or 0
	local payload: Types.RootReportPayload = {
		clientTime = t,
		root = root.CFrame,
		airborne = TouchMath.airborneState(
			humanoid:GetState().Name,
			humanoid.FloorMaterial == Enum.Material.Air
		),
		blockHeld = held,
		lean = lean,
	}
	remote:FireServer(payload)
	return true
end

local function onHeartbeat()
	local source = leanSource
	if
		ActionController:IsBlockHeld() ~= lastBlockHeld
		or (source ~= nil and math.sign(source()) ~= math.sign(lastLean))
	then
		send() -- R-073: the block press / release edge; R-087: the lean's direction change (T-255 C 3: its sign; pacing unchanged)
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

-- R-087: the held block lean side each report carries (T-109 part 2 wires ActionController / InputController's A / D).
function RootReportController:SetLeanSource(fn: () -> number)
	leanSource = fn
end

function RootReportController:Init()
	remote = Net.RootReport()
end

function RootReportController:Start()
	-- T-109 part 2: the held block lean side (the same side the Block request sends).
	RootReportController:SetLeanSource(function(): number
		return (ActionController:GetBlockLean())
	end)
	player.CharacterAdded:Connect(watch)
	if player.Character then
		task.spawn(watch, player.Character)
	end
	RunService.Heartbeat:Connect(PerfProbe.wrap("RootReportController.onHeartbeat", onHeartbeat))
end

return RootReportController
