--!strict
-- ServeService (T-048, GDD 3.10): who holds the serve ball, the toss, and serve faults.
--
-- Holding: GiveBall(player) clears the ball (BallService:Clear) and sets the character attribute NetServeHold = true;
-- every client draws a cosmetic ball at that character's TouchMath.serveCarryPoint while it is true (BallRenderer).
-- The holder may walk freely. TakeBall(player) ends it (practice mode change, player leaving).
--
-- Toss: Net.ServeToss { kind = "Floater" } (Types.ServeTossPayload, untrusted). Checks: this player holds the ball,
-- is grounded (Humanoid state or FloorMaterial says ground), at most 2 tosses / s. Then NetServeHold = false
-- and BallService:SetTrajectory with kind "Toss", toucher = the server: p0 = TouchMath.serveHoldPoint of the server's
-- root, v0 = TouchMath.floaterTossVelocity(root CFrame) (Toss feel, T-080 drifts into the hand). Log "[NET] Serve toss Floater by <name> p0=(...) v0=(...)".
-- Only the server may then hit it (TouchService, kind "Serve").
-- T-049 jump serve: { kind = "Jump" } (RMB), same checks; trajectory kind "JumpToss" (Toss feel), v0 =
-- TouchMath.jumpToss(p0, root facing): apex at Serve.JumpTossApexY, Serve.JumpTossForward ahead. Only the server may
-- then hit it, with a Spike / Feint in the air (TouchService; foot fault from the last grounded root X).
--
-- Faults: TouchService calls Fault(player, "foot_fault", x) on a serve hit from inside the court: log
-- "[NET] Serve fault: foot_fault (x = ...)" and the toss drops straight down where it is (BallSim.dropAt, kind Toss,
-- no toucher, so nobody can touch it). A toss that lands untouched (no accepted serve hit) logs
-- "[NET] Serve fault: missed_toss". Either way the ball lands and BallService.Landed fires (PracticeService resets
-- after Practice.Interval).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BallSim = require(ReplicatedStorage.Shared.BallSim)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Net = require(ReplicatedStorage.Shared.Net)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local BallService = require(script.Parent.BallService)
local PlayerStateService = require(script.Parent.PlayerStateService)

local HOLD_ATTRIBUTE = "NetServeHold"
local TOSS_MIN_INTERVAL = 0.5 -- s, rate limit: 2 tosses / s (anti-spam, not a gameplay value)

-- The toss in the air: whose it is and whether it already ended in a fault (foot fault drop).
type LiveToss = { player: Player, faulted: boolean }

local ServeService = {}

local holding: { [Player]: boolean } = {}
local lastToss: { [Player]: number } = {}
local live: LiveToss? = nil

local function now(): number
	return GameClock.now()
end

local function setAttribute(player: Player, value: boolean)
	local character = player.Character
	if character then
		character:SetAttribute(HOLD_ATTRIBUTE, value)
	end
end

local function groundedRoot(player: Player): BasePart?
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") or humanoid.Health <= 0 then
		return nil
	end
	local grounded = PlayerStateService:IsGroundedState(humanoid:GetState())
		or humanoid.FloorMaterial ~= Enum.Material.Air
	return if grounded then root else nil
end

-- Give `player` the serve ball (clears the ball in play).
function ServeService:GiveBall(player: Player)
	live = nil
	BallService:Clear()
	holding[player] = true
	setAttribute(player, true)
end

-- `player` no longer holds the serve ball (no-op if they don't).
function ServeService:TakeBall(player: Player)
	if holding[player] then
		holding[player] = nil
		setAttribute(player, false)
	end
end

function ServeService:IsHolding(player: Player): boolean
	return holding[player] == true
end

-- TouchService: a serve hit by `player` was accepted (the toss is no longer a missed toss).
function ServeService:OnServeHit(player: Player)
	local l = live
	if l and l.player == player then
		live = nil
	end
end

-- TouchService: `player`'s serve hit was a fault (`reason`, root x for the log). The toss drops where it is.
function ServeService:Fault(player: Player, reason: string, x: number)
	print(string.format("[NET] Serve fault: %s (x = %.2f, %s)", reason, x, player.Name))
	local l = live
	if l and l.player == player then
		l.faulted = true
	end
	local traj = BallService:GetLiveTrajectory()
	if traj then
		BallService:SetTrajectory(BallSim.dropAt(traj, now()), "Toss")
	end
end

local function onToss(player: Player, payload: unknown)
	if type(payload) ~= "table" then
		return
	end
	local kind = (payload :: { [any]: unknown }).kind
	if kind ~= "Floater" and kind ~= "Jump" then
		return
	end
	if not holding[player] then
		return
	end
	local t = now()
	local last = lastToss[player]
	if last and t - last < TOSS_MIN_INTERVAL then
		return
	end
	local root = groundedRoot(player)
	if not root then
		print(`[NET] Serve toss refused: {player.Name} not grounded`)
		return
	end
	lastToss[player] = t
	ServeService:TakeBall(player)
	local p0 = TouchMath.serveHoldPoint(root.CFrame)
	local jump = kind == "Jump"
	local v0 = if jump
		then TouchMath.jumpToss(p0, root.CFrame.LookVector)
		else TouchMath.floaterTossVelocity(root.CFrame)
	local g, k = BallSim.feelFor("Toss")
	live = { player = player, faulted = false }
	print(
		string.format(
			"[NET] Serve toss %s by %s p0=(%.2f, %.2f, %.2f) v0=(%.3f, %.3f, %.3f)",
			kind,
			player.Name,
			p0.X,
			p0.Y,
			p0.Z,
			v0.X,
			v0.Y,
			v0.Z
		)
	)
	BallService:SetTrajectory(
		Trajectory.new(p0, v0, t, nil, g, k),
		if jump then "JumpToss" else "Toss",
		player.UserId
	)
end

function ServeService:Init() end

function ServeService:Start()
	Net.ServeToss().OnServerEvent:Connect(onToss)
	BallService.Landed.Event:Connect(function()
		local l = live
		live = nil
		if l and not l.faulted then
			print(`[NET] Serve fault: missed_toss ({l.player.Name})`)
		end
	end)
	Players.PlayerAdded:Connect(function(player: Player)
		player.CharacterAdded:Connect(function()
			if holding[player] then
				setAttribute(player, true)
			end
		end)
	end)
	for _, player in Players:GetPlayers() do
		player.CharacterAdded:Connect(function()
			if holding[player] then
				setAttribute(player, true)
			end
		end)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		holding[player] = nil
		lastToss[player] = nil
		local l = live
		if l and l.player == player then
			live = nil
		end
	end)
end

return ServeService
