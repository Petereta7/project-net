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
-- R-035: a Player's toss is predicted by its client (BallRenderer:PredictToss, same builder TouchMath.buildToss), so it
-- starts at the press: t0 = TouchMath.tossStart(clientTime) (clamped to now - Net.MaxRewind .. now), the broadcast echoes
-- requestTime = clientTime (the tosser's "our answer" blend path), and it is issued at t0 (the tosser drew it from
-- there; nobody else may touch a toss). Every refusal of a Player's toss with a finite clientTime answers
-- Net.TouchRejected { kind = "Toss" | "JumpToss", clientTime, reason = toss_waiting | toss_kind | toss_not_holding |
-- toss_replay | toss_spectator | toss_rate | toss_not_grounded } (the client hides the prediction, the held ball comes
-- back and the toss pose ends). Bots keep t0 = receipt and no requestTime (their serve timing is unchanged).
-- T-049 jump serve: { kind = "Jump" } (RMB), same checks; trajectory kind "JumpToss" (Toss feel), v0 =
-- TouchMath.jumpToss(p0, root facing): apex at Serve.JumpTossApexY, Serve.JumpTossForward ahead. Only the server may
-- then hit it, with a Spike / Feint in the air (TouchService; foot fault from the last grounded root X).
--
-- Faults: TouchService calls Fault(player, "foot_fault", x) on a serve hit from inside the court: log
-- "[NET] Serve fault: foot_fault (x = ...)" and the toss drops straight down where it is (BallSim.dropAt at the hit's judged time, R-168: echoing its requestTime; kind Toss,
-- no toucher, so nobody can touch it); a fault received at / past the toss's landTime skips the drop (R-122, BallSim.faultDrop). A toss that lands untouched (no accepted serve hit) logs
-- "[NET] Serve fault: missed_toss". Either way the ball lands and BallService.Landed fires (PracticeService resets
-- after Practice.Interval).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)

local BallSim = require(ReplicatedStorage.Shared.BallSim)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Net = require(ReplicatedStorage.Shared.Net)
local ReplayStore = require(ReplicatedStorage.Shared.ReplayStore)
local ServeHold = require(ReplicatedStorage.Shared.ServeHold)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Tune = require(ReplicatedStorage.Shared.Tune)
local BallService = require(script.Parent.BallService)
local PlayerStateService = require(script.Parent.PlayerStateService)
local RoleService = require(script.Parent.RoleService)
local RootReportService = require(script.Parent.RootReportService)
local Actors = require(script.Parent.Parent.Actor)
local Types = require(ReplicatedStorage.Shared.Types)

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
-- R-249: judged at the PRESS first (`t0`, the toss's tossStart time): the player's own report at t0 and its airborne
-- flag (FlagsAt, the same client instant as the root: R-245's rule; nil -> the Humanoid state); if that fails, today's
-- receipt check (the report at now(), the Humanoid state) unchanged (TouchMath.serveTossGroundedAt). Bots: receipt only.
local function groundedRoot(player: Actor, t0: number): (BasePart?, number, string?)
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
	local function ray(origin: Vector3): (number?, number?)
		local hit = Workspace:Raycast(origin, Vector3.new(0, -(hip + half + slack), 0), params)
		return if hit then origin.Y - hit.Position.Y else nil, if hit then hit.Position.Y else nil
	end
	-- T-082: a bot's body is kinematic (anchored root): its own airborne flag stands in for the Humanoid state.
	local receiptGrounded = if bot
		then not bot.airborne
		else PlayerStateService:IsGroundedState(humanoid:GetState())
	-- R-249: the press sample (Players with a report at t0 only).
	local pressReported = if bot then nil else RootReportService:RootAt(player, t0)
	local pressGrounded: boolean? = nil
	local pressGap, pressHitY = nil, nil
	if pressReported then
		local airborne = RootReportService:FlagsAt(player, t0)
		pressGrounded = if airborne == nil then receiptGrounded else not airborne
		pressGap, pressHitY = ray(pressReported.Position)
	end
	local reported = if bot then nil else RootReportService:RootAt(player, now())
	local origin = if reported then reported.Position else root.Position
	local gap, hitY = ray(origin)
	local ok, how, atPress =
		TouchMath.serveTossGroundedAt(pressGrounded, pressGap, receiptGrounded, gap, hip, half, slack)
	if not ok then
		return nil, 0, nil
	end
	local standY = if atPress and pressReported
		then TouchMath.tossStandY(pressReported.Position.Y, pressHitY, hip, half)
		else TouchMath.tossStandY(origin.Y, hitY, hip, half)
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

-- T-268 K2: `player`'s toss is waiting for the ground re-check (R-214): the serve is under way, the clock waits.
function ServeService:IsTossWaiting(player: Actor): boolean
	return ServeHold.isWaiting(state, player)
end

-- TouchService: a serve hit by `player` was accepted (the toss is no longer a missed toss).
function ServeService:OnServeHit(player: Actor)
	local l = state.live
	if l and l.player == player then
		state.live = nil
	end
end

-- TouchService: `player`'s serve hit was a fault (`reason`, root x for the log). The toss drops where it is.
-- R-168: `at` = the hit's judged (rewound) time and `requestTime` = its raw clientTime: the drop starts from rest at
-- `at` (where the hitter's client predicted it, TouchMath.servePrediction) and echoes requestTime, so the hitter's
-- prediction reconciles as its own answer. Without `at` the drop starts now (and nothing is echoed).
function ServeService:Fault(player: Actor, reason: string, x: number, at: number?, requestTime: number?)
	print(string.format("[NET] Serve fault: %s (x = %.2f, %s)", reason, x, Actors.name(player)))
	local l = state.live
	if l and l.player == player then
		l.faulted = true
	end
	-- R-122: a fault at / past the toss's landing leaves the toss alone (R-168: judged at `at`, the rewound time, as the
	-- client predicts it; a drop from `at` < landTime starts above the floor); its own landing finishes it
	-- (l.faulted already suppresses missed_toss).
	local traj, landTime = BallService:GetLiveTrajectory()
	local dropAt = if at then math.min(at, now()) else now()
	local drop = if traj then BallSim.faultDrop(traj, landTime, dropAt) else nil
	if drop then
		BallService:SetTrajectory(drop, "Toss", nil, if at then requestTime else nil)
	end
end

-- R-064 Pass: a toss waiting for the ground check (TouchMath.serveTossGroundRetry) is ServeHold's `waiting` flag
-- (R-214: remove() clears it when the actor leaves, so the re-check never runs for a departed actor).

-- `waitStart`: set on a re-check (the time of the first, failed ground check). Server-only: never reachable from the
-- remote (R-091), so the remote and HandleToss go through 2-argument calls.
local function onToss(player: Actor, payload: unknown, waitStart: number?)
	if type(payload) ~= "table" then
		return
	end
	local p = payload :: { [any]: unknown }
	local clientTime: number? = if type(p.clientTime) == "number" and finite(p.clientTime :: number)
		then p.clientTime :: number
		else nil
	local asPlayer = Actors.asPlayer(player)
	-- R-035: the tosser's client predicted this toss; tell it why it is refused (Players only, a finite clientTime).
	local function refuse(reason: string)
		if asPlayer and clientTime then
			local answer: Types.TouchRejectedPayload = {
				kind = if p.kind == "Jump" then "JumpToss" else "Toss",
				clientTime = clientTime,
				reason = reason,
			}
			Net.TouchRejected():FireClient(asPlayer, answer)
		end
	end
	if waitStart == nil and ServeHold.isWaiting(state, player) then
		refuse("toss_waiting")
		return -- a toss is already waiting for the ground check
	end
	local kind = p.kind
	if kind ~= "Floater" and kind ~= "Jump" then
		refuse("toss_kind")
		return
	end
	if not state.holding[player] then
		refuse("toss_not_holding")
		return
	end
	if asPlayer and asPlayer:GetAttribute(ReplayStore.ATTRIBUTE) == true then
		print(`[NET] Serve toss refused: {Actors.name(player)} in a replay`) -- T-086
		refuse("toss_replay")
		return
	end
	if RoleService:Refuse(asPlayer, "ServeToss") then
		refuse("toss_spectator")
		return -- T-118: a spectator serves nothing
	end
	local t = now()
	local last = state.lastToss[player]
	if last and t - last < TOSS_MIN_INTERVAL then
		refuse("toss_rate")
		return
	end
	-- R-035: a Player's toss starts at its (clamped) press time, the path its client already draws; a bot's at receipt.
	-- R-249: computed before the ground check, which judges the press first.
	local t0 = if asPlayer then TouchMath.tossStart(clientTime, t, Config.Net.MaxRewind) else t
	local root, standY, how = groundedRoot(player, t0)
	if not root then
		local started = waitStart or t
		if TouchMath.serveTossGroundRetry(started, t, Tune.get("Serve.TossLandBuffer")) then
			ServeHold.wait(state, player)
			RunService.Heartbeat:Once(function()
				if not ServeHold.resume(state, player) then
					return -- R-214: the actor left during the wait
				end
				onToss(player, payload, started)
			end)
			return
		end
		print(`[NET] Serve toss refused: {Actors.name(player)} not grounded`)
		refuse("toss_not_grounded")
		return
	end
	if waitStart then
		how = string.format("%s after %.0f ms", how or "?", (t - waitStart) * 1000)
	end
	-- R-043: the client's root (untrusted: type, finite, then the resolver's distance / facing check).
	local claimed: CFrame? = nil
	if typeof(p.root) == "CFrame" then
		local c = p.root :: CFrame
		local pos, look = c.Position, c.LookVector
		if finite(pos.X) and finite(pos.Y) and finite(pos.Z) and finite(look.X) and finite(look.Z) then
			claimed = c
		end
	end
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
	local jump = kind == "Jump"
	local traj = TouchMath.buildToss(based, standY, kind :: string, t0)
	local p0, v0 = traj.p0, traj.v0
	state.live = { player = player, faulted = false }
	print(
		string.format(
			"[NET] Serve toss %s by %s p0=(%.2f, %.2f, %.2f) v0=(%.3f, %.3f, %.3f) grounded=%s t0=now-%.3f",
			kind,
			Actors.name(player),
			p0.X,
			p0.Y,
			p0.Z,
			v0.X,
			v0.Y,
			v0.Z,
			how or "?",
			t - t0
		)
	)
	-- R-035: echo the press time to the tosser (its prediction's answer); issued at t0 (the tosser saw it from there).
	local requestTime = if asPlayer then clientTime else nil
	BallService:SetTrajectory(
		traj,
		if jump then "JumpToss" else "Toss",
		Actors.userId(player),
		requestTime,
		nil,
		if requestTime then t0 else nil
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
