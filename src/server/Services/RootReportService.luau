--!strict
-- RootReportService (R-064, A-055): receives Net.RootReport { clientTime, root } from each player's client and keeps
-- the accepted reports (HistoryStamp, which has the trust rules). Readers:
--   * TouchService.sampleAt: a human's rewound root (BlockResolve, the R-046 sweeps, the toss root) = RootAt(t);
--   * ServeService.groundedRoot: the toss ground ray starts at RootAt(now);
--   * BotService.commitDefenders (T-090 part 8): Latest(player, g), the newest report carried to the commit time.
-- Each returns nil when the player has no fresh report, and the caller uses the server's own root. Bots never report
-- (their roots are server truth).
--
-- The trust check needs the server's own history (TouchService records it), injected with SetServerHistory.
-- Exits: a respawn (CharacterAdded) and a server teleport (Reset, PracticeService.giveServe) clear the reports; leaving
-- drops the state. Reports are dropped while the game clock is frozen (TouchService records nothing then either).
-- A player that falls back to the server root (Config.Net.RootReportMaxFails bad reports in a row) is logged once.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local GameClock = require(ReplicatedStorage.Shared.GameClock)
local HistoryStamp = require(ReplicatedStorage.Shared.HistoryStamp)
local Net = require(ReplicatedStorage.Shared.Net)

local RootReportService = {}

type ServerHistory = (player: Player, fromTime: number) -> { Vector3 }

local states: { [Player]: HistoryStamp.State } = {}
local loggedFallback: { [Player]: boolean } = {}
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

-- Forget `player`'s reports (the server moved the character).
function RootReportService:Reset(player: Player)
	local state = states[player]
	if state then
		HistoryStamp.reset(state)
	end
end

local function onReport(player: Player, payload: unknown)
	local state = states[player]
	local history = serverHistory
	if not state or not history or GameClock.isFrozen() then
		return
	end
	local now = GameClock.now()
	local l = limits()
	if not HistoryStamp.allowRate(state, now, l) then
		state.dropped += 1
		return
	end
	local clientTime, root = HistoryStamp.parse(payload)
	if not clientTime or not root then
		state.dropped += 1
		return
	end
	local positions = history(player, math.min(clientTime, now) - l.maxRewind)
	local _, fellBack = HistoryStamp.offer(state, clientTime, root, now, positions, l)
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
end

function RootReportService:Init()
	Net.RootReport().OnServerEvent:Connect(onReport)
end

function RootReportService:Start()
	Players.PlayerAdded:Connect(addPlayer)
	Players.PlayerRemoving:Connect(function(player: Player)
		states[player] = nil
		loggedFallback[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		if not states[player] then
			addPlayer(player)
		end
	end
end

return RootReportService
