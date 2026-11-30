--!strict
-- ServeService (T-048, GDD 3.10): who holds the serve ball, the toss, and serve faults.
--
-- Holding: GiveBall(player) clears the ball (BallService:Clear) and sets the character attribute NetServeHold = true;
-- every client draws a cosmetic ball at that character's TouchMath.serveCarryPoint while it is true (BallRenderer).
-- The holder may walk freely. TakeBall(player) ends it (practice mode change, player leaving).
-- R-059: there is one ball, so GiveBall takes it from every other holder first (ServeHold.give); ClearAll() is the
-- reset BotService calls on a mode change and at the start of every Bots rally; a bot leaving (Actors.BotRemoving)
-- drops its hold, its toss stamp and the live toss if it was theirs, like PlayerRemoving does for a Player.
--
-- Toss: Net.ServeToss { kind = "Floater", clientTime, root } (Types.ServeTossPayload, untrusted). Checks: this player
-- holds the ball, is grounded (R-033 Fix 2, TouchMath.serveTossGrounded: the Humanoid state is grounded or a downward ray
-- finds a floor within hip + half + Serve.TossGroundSlack; FloorMaterial is not used, it is stale both ways), at most
-- 2 tosses / s. R-064 Pass: a toss that fails the ground check is re-checked every Heartbeat for up to
-- Serve.TossLandBuffer (TouchMath.serveTossGroundRetry; the client's touchdown-frame root is still ~0.7 above rest
-- and the server state can lag a frame), then refused; the log says "grounded=<how> after <ms> ms". Then NetServeHold = false and BallService:SetTrajectory with kind "Toss", toucher = the server.
-- R-043: the toss is built from the client's `root` when TouchService's resolver trusts it (position within
-- RootTrustDistance and facing within Serve.TossFacingTrust of the history sample at the rewound clientTime), else
-- from that sample (log "[NET] Serve toss root: <reason>"), at standing height (TouchMath.serveTossOrigin: floor hit
-- + hip + half; the server root's Y without a ray hit): p0 = TouchMath.serveHoldPoint, v0 =
-- TouchMath.floaterTossVelocity (Toss feel, T-080 drifts into the hand). Log "[NET] Serve toss Floater by <name>
-- p0=(...) v0=(...) grounded=state|ray".
-- Only the server may then hit it (TouchService, kind "Serve").
-- T-049 jump serve: { kind = "Jump" } (RMB), same checks; trajectory kind "JumpToss" (Toss feel), v0 =
-- TouchMath.jumpToss(p0, root facing): apex at Serve.JumpTossApexY, Serve.JumpTossForward ahead. Only the server may
-- then hit it, with a Spike / Feint in the air (TouchService; foot fault from the last grounded root X).
--
-- Faults: TouchService calls Fault(player, "foot_fault", x) on a serve hit from inside the court: log
-- "[NET] Serve fault: foot_fault (x = ...)" and the toss drops straight down where it is (BallSim.dropAt, kind Toss,
-- no toucher, so nobody can touch it); a fault received at / past the toss's landTime skips the drop (R-122, BallSim.faultDrop). A toss that lands untouched (no accepted serve hit) logs
-- "[NET] Serve fault: missed_toss". Either way the ball lands and BallService.Landed fires (PracticeService resets
-- after Practice.Interval).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local BallSim = require(ReplicatedStorage.Shared.BallSim)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Net = require(ReplicatedStorage.Shared.Net)
local ReplayStore = require(ReplicatedStorage.Shared.ReplayStore)
local ServeHold = require(ReplicatedStorage.Shared.ServeHold)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local Tune = require(ReplicatedStorage.Shared.Tune)
local BallService = require(script.Parent.BallService)
local PlayerStateService = require(script.Parent.PlayerStateService)
local RoleService = require(script.Parent.RoleService)
local RootReportService = require(script.Parent.RootReportService)
local Actors = require(script.Parent.Parent.Actor)

type Actor = Actors.Actor

local HOLD_ATTRIBUTE = "NetServeHold"
local TOSS_MIN_INTERVAL = 0.5 -- s, rate limit: 2 tosses / s (anti-spam, not a gameplay value)

local ServeService = {}

-- Who holds, the toss rate-limit stamps, and the toss in the air (whose it is and whether it already ended in a
-- fault, foot fault drop).
local state: ServeHold.State<Actor> = ServeHold.new()

local function now(): number
	return GameClock.now()
end

local function setAttribute(player: Actor, value: boolean)
	local character = Actors.character(player)
	if character then
		character:SetAttribute(HOLD_ATTRIBUTE, value)
	end
end

-- R-033 Fix 2 (+ R-064: the ray from the client's reported root): the server's root if `player` may toss now (TouchMath.serveTossGrounded), the standing root Y (floor
-- hit + hip + half, or the root's own Y without a hit) and which check passed. nil if not grounded / no character.
local function groundedRoot(player: Actor): (BasePart?, number, string?)
	local character = Actors.character(player)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not character or not humanoid or not root or not root:IsA("BasePart") or humanoid.Health <= 0 then
		return nil, 0, nil
	end
	local hip, half = humanoid.HipHeight, root.Size.Y / 2
	local bot = Actors.asBot(player)
	local exclude = Actors.characters()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	params.RespectCanCollide = true
	local slack = Tune.get("Serve.TossGroundSlack")
	-- R-064: the ray starts at the client's own root now when it has a fresh report (the server's copy is ~0.23 s
	-- behind, still up in the air at the client's touchdown); a bot's or a player's without one at the server root.
	local reported = if bot then nil else RootReportService:RootAt(player, now())
	local origin = if reported then reported.Position else root.Position
	local hit = Workspace:Raycast(origin, Vector3.new(0, -(hip + half + slack), 0), params)
	local gap = if hit then origin.Y - hit.Position.Y else nil
	local ok, how = TouchMath.serveTossGrounded(
		-- T-082: a bot's body is kinematic (anchored root): its own airborne flag stands in for the Humanoid state.
		if bot then not bot.airborne else PlayerStateService:IsGroundedState(humanoid:GetState()),
		gap,
		hip,
		half,
		slack
	)
	if not ok then
		return nil, 0, nil
	end
	local standY = if hit then hit.Position.Y + hip + half else origin.Y
	return root, standY, how
end

-- R-043: TouchService's toss root check (set in its Init; ServeService can't require it, TouchService requires us).
type TossRootResolver = (player: Actor, claimed: CFrame?, clientTime: number?) -> (CFrame?, string?)
local resolveTossRoot: TossRootResolver? = nil

function ServeService:SetTossRootResolver(fn: TossRootResolver)
	resolveTossRoot = fn
end

local function finite(x: number): boolean
	return x == x and math.abs(x) ~= math.huge
end

-- Give `player` the serve ball (clears the ball in play).
-- R-059: every other holder loses it (one ball).
function ServeService:GiveBall(player: Actor)
	BallService:Clear()
	for _, other in ServeHold.give(state, player) do
		setAttribute(other, false)
	end
	setAttribute(player, true)
end

-- `player` no longer holds the serve ball (no-op if they don't).
function ServeService:TakeBall(player: Actor)
	if ServeHold.take(state, player) then
		setAttribute(player, false)
	end
end

-- R-059: reset (BotService mode change / Bots rally start): nobody holds, no live toss, no toss stamps.
function ServeService:ClearAll()
	for _, a in ServeHold.clearAll(state) do
		setAttribute(a, false)
	end
end

function ServeService:IsHolding(player: Actor): boolean
	return state.holding[player] == true
end

-- TouchService: a serve hit by `player` was accepted (the toss is no longer a missed toss).
function ServeService:OnServeHit(player: Actor)
	local l = state.live
	if l and l.player == player then
		state.live = nil
	end
end

-- TouchService: `player`'s serve hit was a fault (`reason`, root x for the log). The toss drops where it is.
function ServeService:Fault(player: Actor, reason: string, x: number)
	print(string.format("[NET] Serve fault: %s (x = %.2f, %s)", reason, x, Actors.name(player)))
	local l = state.live
	if l and l.player == player then
		l.faulted = true
	end
	-- R-122: a fault received at / past the toss's landing (judged at the rewound time) leaves the toss alone; its own
	-- landing finishes it (l.faulted already suppresses missed_toss).
	local traj, landTime = BallService:GetLiveTrajectory()
	local drop = if traj then BallSim.faultDrop(traj, landTime, now()) else nil
	if drop then
		BallService:SetTrajectory(drop, "Toss")
	end
end

-- R-064 Pass: players whose toss is waiting for the ground check (TouchMath.serveTossGroundRetry).
local groundWaiting: { [Actor]: boolean } = {}

-- `waitStart`: set on a re-check (the time of the first, failed ground check). Server-only: never reachable from the
-- remote (R-091), so the remote and HandleToss go through 2-argument calls.
local function onToss(player: Actor, payload: unknown, waitStart: number?)
	if type(payload) ~= "table" then
		return
	end
	if waitStart == nil and groundWaiting[player] then
		return -- a toss is already waiting for the ground check
	end
	local kind = (payload :: { [any]: unknown }).kind
	if kind ~= "Floater" and kind ~= "Jump" then
		return
	end
	if not state.holding[player] then
		return
	end
	local asPlayer = Actors.asPlayer(player)
	if asPlayer and asPlayer:GetAttribute(ReplayStore.ATTRIBUTE) == true then
		print(`[NET] Serve toss refused: {Actors.name(player)} in a replay`) -- T-086
		return
	end
	if RoleService:Refuse(asPlayer, "ServeToss") then
		return -- T-118: a spectator serves nothing
	end
	local t = now()
	local last = state.lastToss[player]
	if last and t - last < TOSS_MIN_INTERVAL then
		return
	end
	local root, standY, how = groundedRoot(player)
	if not root then
		local started = waitStart or t
		if TouchMath.serveTossGroundRetry(started, t, Tune.get("Serve.TossLandBuffer")) then
			groundWaiting[player] = true
			RunService.Heartbeat:Once(function()
				groundWaiting[player] = nil
				onToss(player, payload, started)
			end)
			return
		end
		print(`[NET] Serve toss refused: {Actors.name(player)} not grounded`)
		return
	end
	if waitStart then
		how = string.format("%s after %.0f ms", how or "?", (t - waitStart) * 1000)
	end
	-- R-043: the client's root (untrusted: type, finite, then the resolver's distance / facing check).
	local p = payload :: { [any]: unknown }
	local claimed: CFrame? = nil
	if typeof(p.root) == "CFrame" then
		local c = p.root :: CFrame
		local pos, look = c.Position, c.LookVector
		if finite(pos.X) and finite(pos.Y) and finite(pos.Z) and finite(look.X) and finite(look.Z) then
			claimed = c
		end
	end
	local clientTime: number? = if type(p.clientTime) == "number" and finite(p.clientTime :: number)
		then p.clientTime :: number
		else nil
	local based = root.CFrame
	local resolver = resolveTossRoot
	if resolver then
		local resolved, reason = resolver(player, claimed, clientTime)
		if resolved then
			based = resolved
		end
		if reason then
			print(`[NET] Serve toss root: {reason} ({Actors.name(player)}), using the server's sample`)
		end
	end
	state.lastToss[player] = t
	ServeService:TakeBall(player)
	local origin = TouchMath.serveTossOrigin(based, standY)
	local p0 = TouchMath.serveHoldPoint(origin)
	local jump = kind == "Jump"
	local v0 = if jump
		then TouchMath.jumpToss(p0, origin.LookVector)
		else TouchMath.floaterTossVelocity(origin)
	local g, k = BallSim.feelFor("Toss")
	state.live = { player = player, faulted = false }
	print(
		string.format(
			"[NET] Serve toss %s by %s p0=(%.2f, %.2f, %.2f) v0=(%.3f, %.3f, %.3f) grounded=%s",
			kind,
			Actors.name(player),
			p0.X,
			p0.Y,
			p0.Z,
			v0.X,
			v0.Y,
			v0.Z,
			how or "?"
		)
	)
	BallService:SetTrajectory(
		Trajectory.new(p0, v0, t, nil, g, k),
		if jump then "JumpToss" else "Toss",
		Actors.userId(player)
	)
end

-- T-082: a bot's ServeToss message, delivered by BotService after its virtual latency (R-044); the client path.
function ServeService:HandleToss(player: Actor, payload: unknown)
	onToss(player, payload)
end

function ServeService:Init() end

function ServeService:Start()
	-- R-091: OnServerEvent passes every argument the client sent; only (player, payload) may reach onToss, whose
	-- `waitStart` is the server's own ground re-check.
	Net.ServeToss().OnServerEvent:Connect(function(player: Player, payload: unknown)
		onToss(player, payload)
	end)
	BallService.Landed.Event:Connect(function()
		local l = state.live
		state.live = nil
		if l and not l.faulted then
			print(`[NET] Serve fault: missed_toss ({Actors.name(l.player)})`)
		end
	end)
	Players.PlayerAdded:Connect(function(player: Player)
		player.CharacterAdded:Connect(function()
			if state.holding[player] then
				setAttribute(player, true)
			end
		end)
	end)
	for _, player in Players:GetPlayers() do
		player.CharacterAdded:Connect(function()
			if state.holding[player] then
				setAttribute(player, true)
			end
		end)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		ServeHold.remove(state, player)
	end)
	-- R-059: bots aren't Players, so PlayerRemoving never fires for them (their keys leaked across respawns).
	Actors.BotRemoving:Connect(function(bot: Actors.Bot)
		if ServeHold.remove(state, bot) then
			setAttribute(bot, false)
		end
	end)
end

return ServeService
