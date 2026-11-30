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
-- (TouchMath.netBlockLean: -1 / 1, nil upright), which every other client draws (BodyAnimator, the visualizer, replays).
-- R-088: a dropped report, the fall-back, a stale newest report (past limits.fresh) and CharacterRemoving clear it.
-- Each returns nil when the player has no fresh report, and the caller uses the server's own root. Bots never report
-- (their roots are server truth).
--
-- The trust check needs the server's own history (TouchService records it), injected with SetServerHistory.
-- Exits: a respawn (CharacterAdded) and a server teleport (Reset, PracticeService.giveServe) clear the reports; leaving
-- drops the state. Reports are dropped while the game clock is frozen (TouchService records nothing then either).
-- A player that falls back to the server root (Config.Net.RootReportMaxFails bad reports in a row) is logged once.
--
-- Debug bridge (Studio only, R-064 Studio Pass): ServerStorage.NetDebug.RootReportDebug (BindableFunction (op, player?, t?)):
--   "rootAt", player, t   the stamped root at game time t (CFrame?) — what sampleAt reads for that player
--   "stats", player       { received, accepted, dropped, fails, fallbacks, reports, newest } (received counts every
--                         RootReport that reached the server, so reports / s = Δreceived / Δt)

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local HistoryStamp = require(ReplicatedStorage.Shared.HistoryStamp)
local Net = require(ReplicatedStorage.Shared.Net)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)

local RootReportService = {}

type ServerHistory = (player: Player, fromTime: number) -> { Vector3 }

local states: { [Player]: HistoryStamp.State } = {}
local loggedFallback: { [Player]: boolean } = {}
local received: { [Player]: number } = {} -- debug bridge: every report that reached onReport
local accepted: { [Player]: number } = {}
local serverHistory: ServerHistory? = nil

local function limits(): HistoryStamp.Limits
	return HistoryStamp.limits(Workspace.Gravity)
end

-- TouchService: the server's own root positions of `player` since `fromTime`.
function RootReportService:SetServerHistory(fn: ServerHistory)
	serverHistory = fn
end

-- The reported root of `actor` at game time t, or nil (no fresh report, a bot, or a fallback).
function RootReportService:RootAt(actor: any, t: number): CFrame?
	local state = states[actor]
	return if state then HistoryStamp.rootAt(state, t, limits()) else nil
end

-- The newest report of `actor` carried to game time t: (position, velocity), or nil.
function RootReportService:Latest(actor: any, t: number): (Vector3?, Vector3?)
	local state = states[actor]
	if not state then
		return nil, nil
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

-- R-087: the reported block lean side (-1 / 0 / 1) of `actor` at game time t (HistoryStamp.leanAt), nil = none.
function RootReportService:LeanAt(actor: any, t: number): number?
	local state = states[actor]
	return if state then HistoryStamp.leanAt(state, t, limits()) else nil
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

-- Forget `player`'s reports (the server moved the character).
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
		return
	end
	local clientTime, root, flags = HistoryStamp.parse(payload)
	if not clientTime or not root then
		state.dropped += 1
		showLean(player, false, nil)
		return
	end
	local positions = history(player, math.min(clientTime, now) - l.maxRewind)
	local reason, fellBack = HistoryStamp.offer(state, clientTime, root, now, positions, l, flags)
	if reason == nil then
		accepted[player] = (accepted[player] or 0) + 1
	end
	if reason == nil or TouchMath.leanDropClears(reason) then
		showLean(player, reason == nil, flags)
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
	RunService.Heartbeat:Connect(clearStaleLeans)
end

function RootReportService:Start()
	Players.PlayerAdded:Connect(addPlayer)
	Players.PlayerRemoving:Connect(function(player: Player)
		states[player] = nil
		loggedFallback[player] = nil
		received[player], accepted[player] = nil, nil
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
					fails = if state then state.fails else 0,
					fallbacks = if state then state.fallbacks else 0,
					reports = if state then #state.reports else 0,
					newest = if state and #state.reports > 0 then state.reports[#state.reports].time else nil,
				}
			end
			error(`RootReportDebug: unknown op {op}`)
		end
		fn.Parent = folder
	end
end

return RootReportService
