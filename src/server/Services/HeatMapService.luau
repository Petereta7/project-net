--!strict
-- HeatMapService (T-099 part 2, server): each team's "where we get scored on" map, sent only to that team's players.
--
-- It taps RecorderService (every header / event, recording or not) into one HeatMapFeed book: per team, the map of
-- this match (since the last Bots-mode start) and of the session (since the server started). A point is read the way
-- tools/heatmap reads a MatchLog (HeatMapFeed is shared).
--
-- Net.HeatMap:
--   S -> C  HeatMapFeed.Payload (team, cell, rows, cols, match, session), FireClient to each player on that team only,
--           never FireAllClients: after each point the conceding team, at a match start both teams (empty match maps).
--   C -> S  a request (any payload; its content is never read): the requester gets its own team's map, if it has
--           one. The team comes from BotService:TeamOfPlayer (the server's table), so a spoofed `team` field can't
--           read the other team's map, and a spectator / a player outside the match gets nothing. Requests closer
--           than Config.Net.HeatMapRequestInterval are dropped.
-- Bots are never recipients (they are not Players). The client view is lane A's half (T-099 part 2 client).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BotService = require(script.Parent.BotService)
local Config = require(ReplicatedStorage.Shared.Config)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local HeatMapFeed = require(ReplicatedStorage.Shared.HeatMapFeed)
local Net = require(ReplicatedStorage.Shared.Net)
local RecorderService = require(script.Parent.RecorderService)

local HeatMapService = {}

local book = HeatMapFeed.newBook(Config.Net.HeatMapCell)
local lastRequest: { [Player]: number } = {}

local function teamOf(player: Player): string?
	return BotService:TeamOfPlayer(player)
end

local function push(team: string)
	local to = HeatMapFeed.recipients(Players:GetPlayers(), teamOf, team)
	if #to == 0 then
		return
	end
	local payload = HeatMapFeed.payload(book, team)
	local remote = Net.HeatMap()
	for _, player in to do
		remote:FireClient(player, payload)
	end
end

local function onRequest(player: Player, _payload: unknown)
	local real = GameClock.realNow()
	local last = lastRequest[player]
	if last and real - last < Config.Net.HeatMapRequestInterval then
		return
	end
	lastRequest[player] = real
	local team = teamOf(player)
	if team then
		Net.HeatMap():FireClient(player, HeatMapFeed.payload(book, team))
	end
end

-- The book, for the Studio checks / a future debug bridge (read-only use).
function HeatMapService:GetBook(): HeatMapFeed.Book
	return book
end

function HeatMapService:Init() end

function HeatMapService:Start()
	RecorderService:Tap(function(fields: { [string]: any })
		for _, team in HeatMapFeed.feed(book, fields) do
			push(team)
		end
	end)
	Net.HeatMap().OnServerEvent:Connect(onRequest)
	Players.PlayerRemoving:Connect(function(player: Player)
		lastRequest[player] = nil
	end)
end

return HeatMapService
