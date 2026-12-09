--!strict
-- RootReportService (R-064, A-055): receives Net.RootReport { clientTime, root, airborne?, blockHeld? } from each player's client and keeps
-- the accepted reports (HistoryStamp, which has the trust rules). Readers:
--   * TouchService.sampleAt: a human's rewound root (BlockResolve, the R-046 sweeps, the toss root) = RootAt(t);
--   * ServeService.groundedRoot: the toss ground ray starts at RootAt(now);
--   * BotService.commitDefenders (T-090 part 8): Latest(player, g), the newest report carried to the commit time.
--   * TouchService's continuous block resolve (R-073): FlagsAt (the stamped airborne / blockHeld), NewestTime and
--     SafeUntil (how far a human blocker's history is final).
--   * TouchService.sampleAt (R-087): LeanAt, the reported block lean side at t (server-resolved blocks, feint tops).
-- T-109 part 3: each accepted report that carries `lean` also sets the character attribute NetBlockLean
-- (TouchMath.netBlockLean: the lean, a fraction of Block.LeanAngle within +-TouchMath.leanBound, nil / 0 upright;
-- R-235), which every other client draws (BodyAnimator, the visualizer, replays).
-- R-088: a dropped report, the fall-back, a stale newest report (past limits.fresh) and CharacterRemoving clear it.
-- Each returns nil when the player has no fresh report, and the caller uses the server's own root. Bots never report
-- (their roots are server truth).
--
-- The trust check needs the server's own history (TouchService records it), injected with SetServerHistory.
-- R-172 step 2 (A-025's dive allowance): during a dive the server accepted (PlayerStateService:GetDive), a report is
-- also trusted within RootTrustDistance of the lunge path from the dive's start (DiveMath.lungeTrustPoint at
-- min(clientTime, now)); the start = the player's own accepted report at diveAt, else the server's own sample there
-- (injected with SetServerRootAt; HistoryStamp.diveStart). The dive comes from TouchService too (SetDiveOf =
-- PlayerStateService:GetDive; not required here: PlayerStateService -> RoleService -> RootReportService is a cycle).
-- Exits: a respawn (CharacterAdded, Reset) clears the reports; a server placement (Placed, R-175: PracticeService's
-- place, RoleService's park) restarts them at the placed root and drops the old-spot reports uncounted; leaving
-- drops the state. Reports are dropped while the game clock is frozen (TouchService records nothing then either).
-- A player that falls back to the server root (Config.Net.RootReportMaxFails bad reports in a row) is logged once.
-- R-068 #3: so is a player whose one-way delay estimate (HistoryStamp.noteDelay) is past Net.RootReportMaxAge, whose
-- reports are all dropped "too_old" (the server reads its own copy of that player), instead of dropping them silently.
--
-- Debug bridge (Studio only, R-064 Studio Pass): ServerStorage.NetDebug.RootReportDebug (BindableFunction (op, player?, t?)):
--   "rootAt", player, t   the stamped root at game time t (CFrame?) — what sampleAt reads for that player
--   "stats", player       { received, accepted, dropped, dropReasons, fails, fallbacks, reports, newest, delay, maxAge }
--                         (R-068 #3: delay = the one-way delay estimate, maxAge = HistoryStamp.maxAge; received counts
--                         every RootReport that reached the server, so reports / s = Δreceived / Δt; R-172 step 2:
--                         dropReasons = { [reason]: count } incl. "rate" / "malformed")

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local DiveMath = require(ReplicatedStorage.Shared.DiveMath)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local HistoryStamp = require(ReplicatedStorage.Shared.HistoryStamp)
local Net = require(ReplicatedStorage.Shared.Net)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)

local RootReportService = {}

type ServerHistory = (player: Player, fromTime: number) -> { Vector3 }
type ServerRootAt = (player: Player, t: number) -> Vector3?
type DiveOf = (player: Player) -> (number?, Vector3?)

local states: { [Player]: HistoryStamp.State } = {}
local loggedFallback: { [Player]: boolean } = {}
local loggedDelay: { [Player]: boolean } = {} -- R-068 #3
local received: { [Player]: number } = {} -- debug bridge: every report that reached onReport
local accepted: { [Player]: number } = {}
local dropReasons: { [Player]: { [string]: number } } = {} -- R-172 step 2: debug bridge, drops by reason
local serverHistory: ServerHistory? = nil
local serverRootAt: ServerRootAt? = nil
local diveOf: DiveOf? = nil

local function limits(): HistoryStamp.Limits
	return HistoryStamp.limits(Workspace.Gravity)
end

-- TouchService: the server's own root positions of `player` since `fromTime`.
function RootReportService:SetServerHistory(fn: ServerHistory)
	serverHistory = fn
end

-- R-172 step 2, TouchService: the server's own root position of `player` at game time t (its history sample), nil
-- without history. The dive start when the player has no accepted report at diveAt.
function RootReportService:SetServerRootAt(fn: ServerRootAt)
	serverRootAt = fn
end

-- R-172 step 2, TouchService: the player's server-accepted dive (diveAt, validated diveDir) = PlayerStateService:GetDive.
function RootReportService:SetDiveOf(fn: DiveOf)
	diveOf = fn
end

-- The reported root of `actor` at game time t, or nil (no fresh report, a bot, or a fallback).
function RootReportService:RootAt(actor: any, t: number): CFrame?
	local state = states[actor]
	return if state then HistoryStamp.rootAt(state, t, limits()) else nil
end

-- The newest report of `actor` carried to game time t: (position, velocity, the report's own stamp: R-251 item 3), or
-- nil.
function RootReportService:Latest(actor: any, t: number): (Vector3?, Vector3?, number?)
	local state = states[actor]
	if not state then
		return nil, nil, nil
	end
	return HistoryStamp.latest(state, t, limits())
end

-- R-150: the reported root velocity of `actor` at game time t (HistoryStamp.velocityAt, backward from t over
-- Stillpoint.AnchorVelocityWindow), nil = none (a bot, no fresh pair, a fallback).
function RootReportService:VelocityAt(actor: any, t: number): Vector3?
	local state = states[actor]
	if not state then
		return nil
	end
	return HistoryStamp.velocityAt(state, t, limits(), Config.Techniques.Stillpoint.AnchorVelocityWindow)
end

-- R-073: the reported (airborne, blockHeld) flags of `actor` at game time t (HistoryStamp.flagsAt), nil = none.
function RootReportService:FlagsAt(actor: any, t: number): (boolean?, boolean?)
	local state = states[actor]
	if not state then
		return nil, nil
	end
	return HistoryStamp.flagsAt(state, t, limits())
end

-- R-245: the root X of `actor`'s last grounded report at or before game time t (HistoryStamp.groundedXAt), nil = none
-- (a bot, no fresh stream, a fallback). The jump-serve take-off check reads it (TouchMath.takeoffX).
function RootReportService:GroundedXAt(actor: any, t: number): number?
	local state = states[actor]
	return if state then HistoryStamp.groundedXAt(state, t, limits()) else nil
end

-- R-087: the reported block lean side (-1 / 0 / 1) of `actor` at game time t (HistoryStamp.leanAt), nil = none.
function RootReportService:LeanAt(actor: any, t: number): number?
	local state = states[actor]
	return if state then HistoryStamp.leanAt(state, t, limits()) else nil
end

-- T-268 K3: the one-way delay estimate of `actor`'s connection (HistoryStamp.noteDelay, seconds), nil = none yet (a bot,
-- no report received). The Stillpoint pick grace reads it (StillpointMath.pickGrace).
function RootReportService:Delay(actor: any): number?
	local state = states[actor]
	return if state then state.delay else nil
end

-- R-073: the newest accepted report's clientTime of `actor`, nil = none (a bot, no reports, a fallback).
function RootReportService:NewestTime(actor: any): number?
	local state = states[actor]
	return if state then HistoryStamp.newestTime(state) else nil
end

-- R-073: how far `actor`'s stamped history is final over (from, to] (HistoryStamp.safeUntil); `to` without reports.
function RootReportService:SafeUntil(
	actor: any,
	from: number,
	to: number,
	confirmed: (t: number) -> boolean,
	tolerance: number,
	now: number
): number
	local state = states[actor]
	if not state then
		return to
	end
	return HistoryStamp.safeUntil(state, from, to, confirmed, tolerance, now)
end

-- R-175: the server placed `player`'s root at `cframe` at game time `now` (PracticeService's place: auto positions,
-- the side swap, the serve spot; RoleService's park). `from` = the server root before the move. The history restarts
-- at the placed root, and the client's reports from the old spot until its move lands are dropped as "pre_placement",
-- not failures (HistoryStamp.place / prePlacement), so a placement costs no fallback.
function RootReportService:Placed(player: Player, cframe: CFrame, now: number, from: Vector3?)
	local state = states[player]
	if state then
		HistoryStamp.place(state, cframe, now, if from then { from } else {})
	end
end

-- Forget `player`'s reports (a respawn: the new character starts clean).
function RootReportService:Reset(player: Player)
	local state = states[player]
	if state then
		HistoryStamp.reset(state)
	end
end

-- R-088 (exit paths): write the NetBlockLean a report outcome leaves (TouchMath.leanAfterReport). A dropped report
-- (rate, malformed, untrusted / implausible, the fall-back; not a reordered packet, TouchMath.leanDropClears) clears the side, so other clients never draw a side the server
-- no longer judges with.
local function showLean(player: Player, wasAccepted: boolean, flags: HistoryStamp.Flags?)
	local character = player.Character
	if not character then
		return
	end
	local current = TouchMath.historyLean(character:GetAttribute(TouchMath.LEAN_ATTRIBUTE))
	local shown = TouchMath.leanAfterReport(if current ~= 0 then current else nil, wasAccepted, flags)
	if character:GetAttribute(TouchMath.LEAN_ATTRIBUTE) ~= shown then
		character:SetAttribute(TouchMath.LEAN_ATTRIBUTE, shown)
	end
end

-- R-088: once the newest accepted report is past `limits.fresh` (HistoryStamp.leanAt = nil, the rule the server's
-- own judgement uses), the shown side goes too: a player who stops reporting stands upright for everyone.
local function clearStaleLeans()
	if GameClock.isFrozen() then
		return
	end
	local now, l = GameClock.now(), limits()
	for player, state in states do
		local character = player.Character
		if
			character
			and character:GetAttribute(TouchMath.LEAN_ATTRIBUTE) ~= nil
			and HistoryStamp.leanAt(state, now, l) == nil
		then
			character:SetAttribute(TouchMath.LEAN_ATTRIBUTE, nil)
		end
	end
end

local function countDrop(player: Player, reason: string)
	local reasons = dropReasons[player]
	if not reasons then
		reasons = {}
		dropReasons[player] = reasons
	end
	reasons[reason] = (reasons[reason] or 0) + 1
end

-- R-172 step 2: the lunge trust point for a report of `player` at `t` (= min(clientTime, now)), nil outside an accepted
-- dive's window (DiveMath.lungeTrustPoint).
local function lungePointOf(
	player: Player,
	state: HistoryStamp.State,
	t: number,
	l: HistoryStamp.Limits
): Vector3?
	local dive = diveOf
	if not dive then
		return nil
	end
	local diveAt, diveDir = dive(player)
	-- outside the window (or no dive): skip the start lookup (the zero start only asks lungeTrustPoint's window test)
	if
		diveAt == nil
		or diveDir == nil
		or DiveMath.lungeTrustPoint(t, diveAt, diveDir, Vector3.zero) == nil
	then
		return nil
	end
	local fallback = serverRootAt
	local start = HistoryStamp.diveStart(state, diveAt, l, if fallback then fallback(player, diveAt) else nil)
	return DiveMath.lungeTrustPoint(t, diveAt, diveDir, start)
end

local function onReport(player: Player, payload: unknown)
	received[player] = (received[player] or 0) + 1
	local state = states[player]
	local history = serverHistory
	if not state or not history or GameClock.isFrozen() then
		return
	end
	local now = GameClock.now()
	local l = limits()
	if not HistoryStamp.allowRate(state, now, l) then
		state.dropped += 1
		showLean(player, false, nil)
		countDrop(player, "rate")
		return
	end
	local clientTime, root, flags = HistoryStamp.parse(payload)
	if not clientTime or not root then
		state.dropped += 1
		showLean(player, false, nil)
		countDrop(player, "malformed")
		return
	end
	local t = math.min(clientTime, now)
	local positions = history(player, t - l.maxRewind)
	local reason, fellBack = HistoryStamp.offer(
		state,
		clientTime,
		root,
		now,
		positions,
		l,
		flags,
		lungePointOf(player, state, t, l)
	)
	if reason == nil then
		accepted[player] = (accepted[player] or 0) + 1
	else
		countDrop(player, reason)
	end
	if reason == nil or TouchMath.leanDropClears(reason) then
		showLean(player, reason == nil, flags)
	end
	local delay = state.delay
	if delay and delay > l.maxReportAge and not loggedDelay[player] then
		loggedDelay[player] = true
		print(
			string.format(
				"[NET] RootReport: %s one-way delay ~%.2f s is past RootReportMaxAge %.2f s; its reports are dropped as too old (server root used)",
				player.Name,
				delay,
				l.maxReportAge
			)
		)
	end
	if fellBack and not loggedFallback[player] then
		loggedFallback[player] = true
		print(
			string.format(
				"[NET] RootReport: %s fell back to the server root after %d bad reports in a row (%d dropped so far)",
				player.Name,
				l.maxFails,
				state.dropped
			)
		)
	end
end

local function addPlayer(player: Player)
	states[player] = HistoryStamp.new()
	player.CharacterAdded:Connect(function()
		RootReportService:Reset(player)
	end)
	-- R-088: a removed character keeps no side (a new one starts clean anyway).
	player.CharacterRemoving:Connect(function(character: Model)
		character:SetAttribute(TouchMath.LEAN_ATTRIBUTE, nil)
	end)
end

function RootReportService:Init()
	Net.RootReport().OnServerEvent:Connect(onReport)
	RunService.Heartbeat:Connect(PerfProbe.wrap("RootReportService.clearStaleLeans", clearStaleLeans))
end

function RootReportService:Start()
	Players.PlayerAdded:Connect(addPlayer)
	Players.PlayerRemoving:Connect(function(player: Player)
		states[player] = nil
		loggedFallback[player] = nil
		loggedDelay[player] = nil
		received[player], accepted[player], dropReasons[player] = nil, nil, nil
	end)
	for _, player in Players:GetPlayers() do
		if not states[player] then
			addPlayer(player)
		end
	end
	if RunService:IsStudio() then
		local folder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
		folder.Name = "NetDebug"
		folder.Parent = ServerStorage
		local fn = Instance.new("BindableFunction")
		fn.Name = "RootReportDebug"
		fn.OnInvoke = function(op: string, player: Player, t: number?): any
			local state = states[player]
			if op == "rootAt" then
				return RootReportService:RootAt(player, t or GameClock.now())
			elseif op == "leanAt" then -- T-109 part 2: the reported block lean side at t (nil = none / stale)
				return RootReportService:LeanAt(player, t or GameClock.now())
			elseif op == "stats" then
				return {
					received = received[player] or 0,
					accepted = accepted[player] or 0,
					dropped = if state then state.dropped else 0,
					dropReasons = table.clone(dropReasons[player] or {}),
					fails = if state then state.fails else 0,
					fallbacks = if state then state.fallbacks else 0,
					reports = if state then #state.reports else 0,
					newest = if state and #state.reports > 0 then state.reports[#state.reports].time else nil,
					delay = if state then state.delay else nil, -- R-068 #3
					maxAge = if state then HistoryStamp.maxAge(state, limits()) else nil,
				}
			end
			error(`RootReportDebug: unknown op {op}`)
		end
		fn.Parent = folder
	end
end

return RootReportService
