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
--   perf     {seconds, server = {n, p50, p99, max}, players = {[userId] = {frames, spikes, worst, mem}}}
--                                                        T-139 part 2: once per Recording.PerfSeconds of real time while
--                                                        a match records (and a part line at Stop): the server Heartbeat
--                                                        step (deltaTime ms) and each player's last client report
--                                                        (PerfMinute; the client sends one per minute on ReplayState)
--   mark     {by, note?}                                  RoleService (T-120 part A: the owner's Bug! button; t is the
--                                                          server's receipt time = the press + one-way latency, fine for
--                                                          the +-10 s report window, R-120)
-- Every event gets `frame` (server Heartbeat count since the header) and `t` (GameClock game time).
-- Studio (or an engine-test task, DebugGate): kept in memory for the NetDebug dump, only with Config.Debug.RecordMatches.
-- T-120 part C (live servers: Config.Recording.Live and not DebugGate.on()): every Bots-mode match is recorded the same
-- way (header sha "live" + job / placeVersion) plus a position `track` (LiveRecording: every player + bot root, facing,
-- state "dive" / "block" / "air" / none, and the ball, sampled at Recording.TrackHz real time, one line per
-- TrackBlockSamples samples), and written to DataStore NetMatchRecordings by LiveWriter: a flush every
-- Recording.FlushSeconds, at the match end (Stop / the next Begin), at a Bug! mark, and in BindToClose (at most
-- CloseBudgetSeconds). One writer coroutine makes every DataStore request (budget-checked, backoff, the oldest chunk
-- dropped past MaxPendingChunks with a `[NET] recording dropped` line); the game loop never yields on it. A server
-- start also runs the 7-day retention sweep in that coroutine while nothing waits to be written. DataStores
-- unavailable (GetDataStore fails): one `[NET] recording: DataStore unavailable` line and nothing is recorded live.
-- facing = degrees about +Y of the root's LookVector, 0 = facing -Z, 90 = facing -X (atan2(-look.X, -look.Z)).
-- T-099 part 2: taps (RecorderService:Tap) get every header and event in every place, recording or not (HeatMapService
-- builds the team heat maps from them). Wants() = someone takes events: the emitters' "only while recording" guards
-- for events a tap needs (BotService's accepted touch) ask it instead of IsRecording.
--
-- Debug bridge (Studio, and engine-test tasks: DebugGate): ServerStorage.NetDebug.RecorderDump (BindableFunction (op?) -> any):
--   ()  / "dump"   -> the whole log as text (MatchLog.join: one JSON line per event, header first)
--   "count"        -> number of lines held
--   "clear"        -> drops every line (the next Bots-mode start writes a new header)
-- Coder A saves the dump to .cache/matchlogs/studio-<time>.jsonl via MCP and runs tools/match_stats on it.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Actors = require(script.Parent.Parent.Actor)
local BallService = require(script.Parent.BallService)
local DebugGate = require(script.Parent.Parent.DebugGate)
local Config = require(ReplicatedStorage.Shared.Config)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local DiveMath = require(ReplicatedStorage.Shared.DiveMath)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local LiveRecording = require(ReplicatedStorage.Shared.LiveRecording)
local LiveWriter = require(ReplicatedStorage.Shared.LiveWriter)
local MatchLog = require(ReplicatedStorage.Shared.MatchLog)
local Net = require(ReplicatedStorage.Shared.Net)
local PerfMinute = require(ReplicatedStorage.Shared.PerfMinute)
local Signal = require(ReplicatedStorage.Shared.Signal)

local R = Config.Recording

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
-- T-120 part C: the live writer (live servers only) and the match's position track
local live: LiveWriter.Writer? = nil
local track: LiveRecording.Track? = nil
local nextSampleAt = 0
local lastFlushAt = 0
local closing = false
-- T-139 part 2: the minute's server steps, the players' last client reports and the rate-limit gate
local perfServer = PerfMinute.newServer()
local perfReports: { [number]: PerfMinute.Report } = {}
local perfGate = PerfMinute.newGate()
local perfFrom = 0 -- real time the current perf line started

local function enabled(): boolean
	return Config.Debug.RecordMatches == true and DebugGate.on() -- T-114 part 2: engine-test tasks record too
end

local function liveOn(): boolean
	local w = live
	return w ~= nil and LiveWriter.active(w)
end

function RecorderService:IsRecording(): boolean
	return active or liveOn()
end

-- T-099 part 2: `fn` gets every header (Begin) and event (Emit, with ev / frame / t set) from now on, recording or
-- not, in Studio and live. It must not change the table. An error in a tap is warned and doesn't stop the emitter.
function RecorderService:Tap(fn: (fields: { [string]: any }) -> ())
	table.insert(taps, fn)
end

-- Does anything take events (recording, or a tap)?
function RecorderService:Wants(): boolean
	return active or liveOn() or #taps > 0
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

-- T-120 part C: the track so far as one `track` line in the live match, and a new track.
local function emitTrack()
	local w, tr = live, track
	if not w or not tr then
		return
	end
	local ev = LiveRecording.trackEvent(tr)
	if ev then
		ev.frame = frame
		ev.t = GameClock.now()
		local t0, t1 = LiveRecording.trackSpan(tr)
		LiveWriter.track(w, MatchLog.encode(ev), t0, t1) -- R-123: the day cap keeps the span a mark asks for
	end
	track = LiveRecording.newTrack(R.TrackHz)
end

-- T-139 part 2: the perf line for the time since perfFrom (nothing if no step was counted), and the next one starts.
local function emitPerf(real: number)
	if perfServer.n > 0 then
		local fields = PerfMinute.perfEvent(PerfMinute.serverStats(perfServer), perfReports, real - perfFrom)
		RecorderService:Emit("perf", fields)
	end
	table.clear(perfReports)
	perfFrom = real
end

local function perfRestart(real: number)
	PerfMinute.serverStats(perfServer) -- drops the old match's steps
	table.clear(perfReports)
	perfFrom = real
end

-- A new match (Bots mode on): one header line, then events until Stop. A running match is closed first.
function RecorderService:Begin(header: { [string]: any })
	local h = table.clone(header)
	h.ev = "header"
	local studio = enabled()
	local w = live
	if not studio and not w then
		tap(h)
		return
	end
	h.version = MatchLog.VERSION
	h.sha = h.sha or (if studio then "studio" else "live")
	h.configHash = MatchLog.configHash(Config)
	h.fps = 0 -- variable: Heartbeat frames
	h.rig = h.rig or "T062"
	if w then
		h.job = game.JobId
		h.placeVersion = game.PlaceVersion
	end
	tap(h)
	frame = 0
	perfRestart(GameClock.realNow())
	if studio then
		active = true
		if #lines < MAX_LINES then
			table.insert(lines, MatchLog.encode(h))
		end
	end
	if w then
		if LiveWriter.active(w) then
			emitTrack() -- the old match's last samples stay in the old match
		end
		LiveWriter.begin(w, MatchLog.encode(h))
		track = LiveRecording.newTrack(R.TrackHz)
		local real = GameClock.realNow()
		nextSampleAt, lastFlushAt = real, real
	end
end

function RecorderService:Stop()
	if active or liveOn() then
		emitPerf(GameClock.realNow()) -- the part minute since the last perf line
	end
	active = false
	local w = live
	if w and LiveWriter.active(w) then
		emitTrack()
		LiveWriter.stop(w)
		track = nil
	end
end

-- One event (frame + game time added). No-op unless a match is recording.
function RecorderService:Emit(ev: string, fields: { [string]: any })
	local w = if liveOn() then live else nil
	if not active and not w and #taps == 0 then
		return
	end
	fields.ev = ev
	fields.frame = frame
	fields.t = GameClock.now()
	tap(fields)
	if w then
		LiveWriter.line(w, MatchLog.encode(fields), ev == "mark") -- R-123: a mark is written even past the cap
	end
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
	if not active and not liveOn() then
		return false
	end
	local fields: { [string]: any } = { by = by, note = note }
	RecorderService:Emit("mark", fields)
	RecorderService.Marked:Fire(fields)
	local w = live
	if w and LiveWriter.active(w) then
		emitTrack()
		LiveWriter.mark(w, fields.t) -- counted in the day index, flushed now (R-123: +- MarkTrackSeconds of track)
	end
	return true
end

function RecorderService:Dump(): string
	return MatchLog.join(lines)
end

-- T-120 part C: one track sample of every player + bot root and the ball ---------------------------------------------

local function actorState(a: Actors.Actor, g: number): string?
	local bot = Actors.asBot(a)
	local holder: Instance? = if bot then bot.Character else a :: Player
	local diveAt = holder and holder:GetAttribute("NetDiveAt")
	if type(diveAt) == "number" and DiveMath.busy(g, diveAt) then
		return "dive"
	end
	if bot then
		return if bot.blockHeld then "block" elseif bot.airborne then "air" else nil
	end
	if holder and holder:GetAttribute("NetBlocking") == true then
		return "block"
	end
	local character = Actors.character(a)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return if humanoid and humanoid.FloorMaterial == Enum.Material.Air then "air" else nil
end

local function sampleTrack(w: LiveWriter.Writer, tr: LiveRecording.Track)
	local g = GameClock.now()
	local actors: { [string]: LiveRecording.ActorSample } = {}
	local function add(a: Actors.Actor)
		local character = Actors.character(a)
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local p, look = root.Position, root.CFrame.LookVector
			actors[tostring(Actors.userId(a))] = {
				x = p.X,
				y = p.Y,
				z = p.Z,
				yaw = math.deg(math.atan2(-look.X, -look.Z)),
				state = actorState(a, g),
			}
		end
	end
	local humans = Players:GetPlayers()
	for _, p in humans do
		add(p)
	end
	for _, b in Actors.bots() do
		add(b)
	end
	local ball = BallService:GetPosition()
	if ball then
		actors.ball = { x = ball.X, y = ball.Y, z = ball.Z, yaw = 0 }
	end
	LiveWriter.players(w, #humans)
	LiveRecording.addSample(tr, frame, g, actors)
end

-- Every Heartbeat: the track sample when due (real time; a long frame skips samples instead of bunching them), a full
-- track block becomes a line, and the periodic flush.
local function liveStep()
	local w, tr = live, track
	if not w or not tr or not LiveWriter.active(w) then
		return
	end
	local real = GameClock.realNow()
	if real >= nextSampleAt then
		nextSampleAt = math.max(nextSampleAt + 1 / R.TrackHz, real)
		sampleTrack(w, tr)
		if LiveRecording.trackSamples(tr) >= R.TrackBlockSamples then
			emitTrack()
		end
	end
	if real - lastFlushAt >= R.FlushSeconds then
		lastFlushAt = real
		emitTrack()
		LiveWriter.flush(w, false)
	end
end

-- The live writer: DataStore glue for LiveWriter, the writer coroutine and the BindToClose flush.
local function startLive()
	if not R.Live or DebugGate.on() then
		return -- Studio / engine-test tasks keep the NetDebug dump only
	end
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(LiveRecording.STORE)
	end)
	if not ok then
		print(`[NET] recording: DataStore unavailable ({result}) - live matches are not recorded`)
		return
	end
	local ds = result :: DataStore
	-- the modern request types (as SettingsService); UpdateAsync reads and writes, so it needs both budgets
	local requestTypes: { [string]: { Enum.DataStoreRequestType } } = {
		write = { Enum.DataStoreRequestType.StandardWrite },
		update = { Enum.DataStoreRequestType.StandardRead, Enum.DataStoreRequestType.StandardWrite },
		list = { Enum.DataStoreRequestType.StandardList },
		remove = { Enum.DataStoreRequestType.StandardRemove },
	}
	local function call(fn: () -> ()): (boolean, string?)
		local okCall, err = pcall(fn :: any) -- (any: luau-lsp reads a no-result fn as no pcall results)
		return okCall, if okCall then nil else tostring(err)
	end
	local w = LiveWriter.new(R, {
		now = GameClock.realNow,
		unix = function(): number
			return os.time()
		end,
		budget = function(kind: LiveWriter.RequestKind): number
			local least = math.huge
			for _, rt in requestTypes[kind] do
				least = math.min(least, DataStoreService:GetRequestBudgetForRequestType(rt))
			end
			return least
		end,
		set = function(key: string, value: string): (boolean, string?)
			return call(function()
				ds:SetAsync(key, value)
			end)
		end,
		update = function(key: string, transform: (old: any) -> any): (boolean, string?)
			return call(function()
				ds:UpdateAsync(key, transform)
			end)
		end,
		listPage = function(prefix: string, cursor: any): (boolean, { string }?, any, string?)
			local keys: { string } = {}
			local pages: DataStoreKeyPages? = cursor
			local okList, err = pcall(function()
				local p = pages
				if p then
					p:AdvanceToNextPageAsync()
				else
					p = ds:ListKeysAsync(prefix, 100)
					pages = p
				end
				for _, k in (p :: DataStoreKeyPages):GetCurrentPage() do
					table.insert(keys, (k :: DataStoreKey).KeyName)
				end
			end)
			if not okList then
				return false, nil, nil, tostring(err)
			end
			local done = pages
			return true, keys, if done and not done.IsFinished then done else nil, nil
		end,
		remove = function(key: string): (boolean, string?)
			return call(function()
				ds:RemoveAsync(key)
			end)
		end,
		log = function(msg: string)
			print(msg)
		end,
	}, game.JobId)
	live = w
	LiveWriter.startSweep(w)
	task.spawn(function() -- the one writer: every DataStore request yields here, never in the game loop
		while true do
			if LiveWriter.pump(w, closing) then
				task.wait()
			else
				task.wait(0.5)
			end
		end
	end)
	game:BindToClose(function()
		closing = true
		if LiveWriter.active(w) then
			emitTrack()
			LiveWriter.stop(w)
			track = nil
		end
		local deadline = GameClock.realNow() + R.CloseBudgetSeconds
		while LiveWriter.pending(w) > 0 and GameClock.realNow() < deadline do
			task.wait(0.1)
		end
		if LiveWriter.pending(w) > 0 then
			print(`[NET] recording dropped {LiveWriter.pending(w)} write(s): server closing`)
		end
	end)
end

function RecorderService:Init() end

function RecorderService:Start()
	startLive()
	RunService.Heartbeat:Connect(PerfProbe.wrap("RecorderService.heartbeat", function(dt: number)
		if active or liveOn() then
			frame += 1
			-- T-139 part 2: the server step, and the perf line once per PerfSeconds of real time
			PerfMinute.addStep(perfServer, dt * 1000, R)
			local real = GameClock.realNow()
			if real - perfFrom >= R.PerfSeconds then
				emitPerf(real)
			end
		end
		liveStep()
	end))
	-- T-139 part 2: each client's once-a-minute perf report rides the reliable ReplayState remote (ReplayService
	-- handles its { open } payload; this listener only takes { perf }). Validated, rate-limited per player; only
	-- while a match records. The player's last report goes into the next perf line.
	Net.ReplayState().OnServerEvent:Connect(function(player: Player, payload: unknown)
		if not (active or liveOn()) then
			return
		end
		local report = PerfMinute.validReport(payload, R)
		if report and PerfMinute.allow(perfGate, player.UserId, GameClock.realNow(), R) then
			perfReports[player.UserId] = report
		end
	end)
	Players.PlayerRemoving:Connect(function(player: Player)
		PerfMinute.forget(perfGate, player.UserId)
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
