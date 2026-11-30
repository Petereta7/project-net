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
--   mark     {by, note?}                                  RoleService (T-120 part A: the owner's Bug! button; t is the
--                                                          server's receipt time = the press + one-way latency, fine for
--                                                          the +-10 s report window, R-120)
-- Every event gets `frame` (server Heartbeat count since the header) and `t` (GameClock game time).
-- No DataStore, no network traffic; Studio (or an engine-test task, DebugGate) and only with Config.Debug.RecordMatches.
-- T-099 part 2: taps (RecorderService:Tap) get every header and event in every place, recording or not (HeatMapService
-- builds the team heat maps from them). Wants() = someone takes events: the emitters' "only while recording" guards
-- for events a tap needs (BotService's accepted touch) ask it instead of IsRecording.
--
-- Debug bridge (Studio, and engine-test tasks: DebugGate): ServerStorage.NetDebug.RecorderDump (BindableFunction (op?) -> any):
--   ()  / "dump"   -> the whole log as text (MatchLog.join: one JSON line per event, header first)
--   "count"        -> number of lines held
--   "clear"        -> drops every line (the next Bots-mode start writes a new header)
-- Coder A saves the dump to .cache/matchlogs/studio-<time>.jsonl via MCP and runs tools/match_stats on it.

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local DebugGate = require(script.Parent.Parent.DebugGate)
local Config = require(ReplicatedStorage.Shared.Config)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local MatchLog = require(ReplicatedStorage.Shared.MatchLog)
local Signal = require(ReplicatedStorage.Shared.Signal)

local MAX_LINES = 200000 -- a runaway session stops recording instead of eating server memory

local RecorderService = {}

-- T-120 part A: fired after a mark event is recorded, with its fields ({ev = "mark", by, note?, frame, t}). T-120
-- part C's live writer flags the day index from it.
RecorderService.Marked = Signal.new() :: Signal.Signal<{ [string]: any }>

local lines: { string } = {}
local active = false
local frame = 0
local full = false
local teamResolver: ((userId: number?) -> string?)? = nil
local taps: { (fields: { [string]: any }) -> () } = {}

local function enabled(): boolean
	return Config.Debug.RecordMatches == true and DebugGate.on() -- T-114 part 2: engine-test tasks record too
end

function RecorderService:IsRecording(): boolean
	return active
end

-- T-099 part 2: `fn` gets every header (Begin) and event (Emit, with ev / frame / t set) from now on, recording or
-- not, in Studio and live. It must not change the table. An error in a tap is warned and doesn't stop the emitter.
function RecorderService:Tap(fn: (fields: { [string]: any }) -> ())
	table.insert(taps, fn)
end

-- Does anything take events (recording, or a tap)?
function RecorderService:Wants(): boolean
	return active or #taps > 0
end

local function tap(fields: { [string]: any })
	for _, fn in taps do
		local ok, err = pcall(fn :: any, fields) -- (any: luau-lsp reads a no-result fn as no pcall results)
		if not ok then
			warn(`[NET] Recorder tap failed on {tostring(fields.ev)}: {err}`)
		end
	end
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
	local h = table.clone(header)
	h.ev = "header"
	if not enabled() then
		tap(h)
		return
	end
	h.version = MatchLog.VERSION
	h.sha = h.sha or "studio"
	h.configHash = MatchLog.configHash(Config)
	h.fps = 0 -- variable: Heartbeat frames
	h.rig = h.rig or "T062"
	tap(h)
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
	if not active and #taps == 0 then
		return
	end
	fields.ev = ev
	fields.frame = frame
	fields.t = GameClock.now()
	tap(fields)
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
	table.insert(lines, MatchLog.encode(fields))
end

-- T-120 part A: the owner's Bug! mark (RoleService checks owner + rate limit first). Writes a `mark` event {by =
-- UserId, note?} with frame + t and fires Marked. Returns whether a match is recording (false = nothing was saved;
-- the owner's toast says so).
function RecorderService:Mark(by: number, note: string?): boolean
	if not active then
		return false
	end
	local fields: { [string]: any } = { by = by, note = note }
	RecorderService:Emit("mark", fields)
	RecorderService.Marked:Fire(fields)
	return true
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
	if DebugGate.on() then -- Studio, or an engine-test task (T-114 part 2)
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
