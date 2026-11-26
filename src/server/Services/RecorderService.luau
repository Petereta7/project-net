--!strict
-- R-055 / T-084 spec 3: RecorderService — the Studio side of MatchLog v1. While practice Bots mode runs it records the
-- server's truth as the headless recorder (tests/MatchRecord) does, with the same event names and fields, so
-- tools/match_stats reads a Studio log unchanged:
--   header   (one per Bots-mode start: version, sha "studio", configHash, fps 0 = Heartbeat, teamSize, teams, rig)
--   rally    {n, serving, server}                         BotService.startRally
--   decision {bot, action, params}                        BotService (every applied task, take-offs, presses)
--   touch    {who, team, kind, serve, contact, v0, power, accepted = true}   every BallService.Changed touch
--   touch    {who, team, kind, accepted = false, reason}  every TouchService rejection (bots and humans)
--   freeze / unfreeze {bot, team, contact} / {bot, event}  TechniqueService
--   land     {pos, result, side}                          BallService.Landed
--   point    {team, reason, serving, score, sets}         BotService.onLanded
--   rotation {team, server}                               BotService.onLanded (side-out)
-- Every event gets `frame` (server Heartbeat count since the header) and `t` (GameClock game time).
-- No DataStore, no network traffic; Studio only and only with Config.Debug.RecordMatches.
--
-- Debug bridge (Studio only): ServerStorage.NetDebug.RecorderDump (BindableFunction (op?) -> any):
--   ()  / "dump"   -> the whole log as text (MatchLog.join: one JSON line per event, header first)
--   "count"        -> number of lines held
--   "clear"        -> drops every line (the next Bots-mode start writes a new header)
-- Coder A saves the dump to .cache/matchlogs/studio-<time>.jsonl via MCP and runs tools/match_stats on it.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local MatchLog = require(ReplicatedStorage.Shared.MatchLog)

local MAX_LINES = 200000 -- a runaway session stops recording instead of eating server memory

local RecorderService = {}

local lines: { string } = {}
local active = false
local frame = 0
local full = false
local teamResolver: ((userId: number?) -> string?)? = nil

local function enabled(): boolean
	return Config.Debug.RecordMatches == true and RunService:IsStudio()
end

function RecorderService:IsRecording(): boolean
	return active
end

-- BotService: who plays for which team (rejections and freezes only carry a UserId).
function RecorderService:SetTeamResolver(fn: (userId: number?) -> string?)
	teamResolver = fn
end

function RecorderService:TeamOf(userId: number?): string?
	local fn = teamResolver
	return if fn then fn(userId) else nil
end

-- A new match (Bots mode on): one header line, then events until Stop. A running match is closed first.
function RecorderService:Begin(header: { [string]: any })
	if not enabled() then
		return
	end
	local h = table.clone(header)
	h.ev = "header"
	h.version = MatchLog.VERSION
	h.sha = h.sha or "studio"
	h.configHash = MatchLog.configHash(Config)
	h.fps = 0 -- variable: Heartbeat frames
	h.rig = h.rig or "T062"
	frame = 0
	active = true
	if #lines < MAX_LINES then
		table.insert(lines, MatchLog.encode(h))
	end
end

function RecorderService:Stop()
	active = false
end

-- One event (frame + game time added). No-op unless a match is recording.
function RecorderService:Emit(ev: string, fields: { [string]: any })
	if not active then
		return
	end
	if #lines >= MAX_LINES then
		if not full then
			full = true
			warn(`[NET] Recorder full ({MAX_LINES} lines), recording stops; dump + "clear" to continue`)
		end
		return
	end
	fields.ev = ev
	fields.frame = frame
	fields.t = GameClock.now()
	table.insert(lines, MatchLog.encode(fields))
end

function RecorderService:Dump(): string
	return MatchLog.join(lines)
end

function RecorderService:Init() end

function RecorderService:Start()
	RunService.Heartbeat:Connect(function()
		if active then
			frame += 1
		end
	end)
	if RunService:IsStudio() then
		local debugFolder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
		debugFolder.Name = "NetDebug"
		debugFolder.Parent = ServerStorage
		local fn = Instance.new("BindableFunction")
		fn.Name = "RecorderDump"
		fn.OnInvoke = function(op: string?): any
			if op == nil or op == "dump" then
				return RecorderService:Dump()
			elseif op == "count" then
				return #lines
			elseif op == "clear" then
				table.clear(lines)
				full = false
				active = false
				return 0
			end
			error(`RecorderDump: unknown op {op}`)
		end
		fn.Parent = debugFolder
	end
end

return RecorderService
