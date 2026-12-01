--!strict
-- ReplayService (T-086 spec 3, GDD 3.14): records every practice / Bots round frame by frame as the server saw it
-- (ReplayTrack), keeps them for this session and sends one to the player who asks. Only the viewer sees a replay.
-- The logic is pure and Lune-tested: ReplayRecorder (one round) and ReplayStore (store / eviction / transfers / rate
-- limit / validators); this file is the Roblox glue.
--
-- What and when (Config.Replay.Enabled, practice on):
--   * a round starts at the serve / launch: BotService.startRally and PracticeService.launch call BeginRound (the same
--     boundary as RecorderService's `rally` line; BotService puts the returned roundId on that line). A round still
--     recording is finished first.
--   * it ends Config.Replay.TailSeconds (real time) after BallService.Landed, or when a mode change cuts it (Cut), or
--     at Config.Replay.MaxRoundSeconds (truncated).
--   * actors: every Player with a character and every registered bot at the start (fixed for the round).
--   * per frame (Sample): each actor's HumanoidRootPart CFrame + airborne (bots: Bot.airborne; players: FloorMaterial
--     Air) + dive (DiveMath.busy on NetDiveAt), and the server ball (BallService:GetPosition) as the check track.
--     Sample runs at the END of BotService's Heartbeat handler (BotService calls it), so the bots' bodies have moved
--     this frame; one call site, so the order doesn't depend on Heartbeat connection order.
--   * events: Net* attribute changes on each actor's holder (Player / bot rig) and character, every
--     Net.BallTrajectory payload (BallService.Broadcast), touches (BallService.Changed), freeze / unfreeze / pick
--     (TechniqueService), score (BotService Point), present / despawn (ReplayRecorder).
--   Budget: os.clock around Sample; the per-round average / max goes in the "[NET] Replay round" line.
--
-- Rig templates: ReplicatedStorage.ReplayRigs/<actorKey> ("p<UserId>" / "bot<n>"), built the first time an actor
-- appears: bots = a clone of the bot rig, players = Players:CreateHumanoidModelFromDescription of the character's
-- applied (T-062 normalised) description, on the server (the description APIs can't build a rig on a client). Every
-- part anchored, CanCollide / CanQuery / CanTouch false, no scripts. A template is destroyed when no stored round
-- (and not the live one) uses it.
--
-- Remotes (every handler: rate limit Config.Replay.RequestsPerSecond per player, type checks, anything else ignored):
--   ReplayList  C→S anything → S→C { rounds = { Header } } (oldest first)
--   ReplayFetch C→S { roundId } (an integer that is stored) → S→C chunks { roundId, index, count, data: buffer },
--               Config.Replay.ChunkBytes each, paced at Config.Replay.SendBytesPerSecond, in frame order; one fetch
--               in flight per player (a second one is ignored until it ends); a round being sent is not evicted
--   ReplayState C→S { open: boolean } → Player attribute NetInReplay (true / nil); closing cancels the fetch
-- While NetInReplay is set: TouchService rejects the player's touches ("in_replay"), ServeService ignores their tosses,
-- and in Bots mode BotService holds the next serve while every player is in a replay (ReplayService:HoldServe).
-- Exits clear the flag: respawn (CharacterAdded), leave, a practice / bots mode change (ClearAll).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local DiveMath = require(ReplicatedStorage.Shared.DiveMath)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Net = require(ReplicatedStorage.Shared.Net)
local ReplayRecorder = require(ReplicatedStorage.Shared.ReplayRecorder)
local ReplayStore = require(ReplicatedStorage.Shared.ReplayStore)
local ReplayTrack = require(ReplicatedStorage.Shared.ReplayTrack)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local BallService = require(script.Parent.BallService)
local OwnerService = require(script.Parent.OwnerService)
local Actors = require(script.Parent.Parent.Actor)

type Actor = Actors.Actor

local RIGS_FOLDER = "ReplayRigs"

type Live = {
	actor: Actor,
	key: string,
	index: number,
	gone: boolean, -- left / despawned mid-round: no samples from that frame on
	connections: { RBXScriptConnection },
}

local ReplayService = {}

local store: ReplayStore.Store = ReplayStore.new({
	maxRounds = Config.Replay.MaxRounds,
	maxBytes = Config.Replay.MaxBytes,
	chunkBytes = Config.Replay.ChunkBytes,
	sendBytesPerSecond = Config.Replay.SendBytesPerSecond,
	requestsPerSecond = Config.Replay.RequestsPerSecond,
})
local rec: ReplayRecorder.Recorder? = nil
local live: { Live } = {}
local byUserId: { [number]: number } = {} -- UserId -> actor index in the live round
local nextRoundId = 0
local rigs: Folder? = nil
local lastPump: number? = nil
local sampleTotal, sampleMax, sampleCount = 0, 0, 0
-- Studio-only debug tap (T-087 row 2): while armed, each Sample logs the frame index, game time, ball and roots exactly as
-- recorded (BotService's order, the real GameClock), and each touch logs its frame index and game time. Bounded.
local TAP_MAX = 6000
local tap: { any }? = nil
local listRemote: RemoteEvent
local fetchRemote: RemoteEvent

local function enabled(): boolean
	return Config.Replay.Enabled == true and Config.Practice.Enabled == true
end

local function keyOf(a: Actor): string
	local id = Actors.userId(a)
	return if Actors.isBot(a) then `bot{math.abs(id)}` else `p{id}`
end

-- T-131 slice 2b: the court side the humans play on (BotService -> SetHumanTeam: side A in practice and in set 1, side
-- B after a Bots match's set swap).
local humanTeam = "A"

local function teamOf(a: Actor): string
	local bot = Actors.asBot(a)
	if bot then
		return bot.team
	end
	return humanTeam
end

-- Where an actor's Net* gameplay attributes live (Actor.setAttribute): the Player, or the bot's rig.
local function holderOf(a: Actor): Instance?
	local bot = Actors.asBot(a)
	if bot then
		return bot.Character
	end
	return a :: Player
end

-- Rig templates --------------------------------------------------------------------------------------------------

local function rigFolder(): Folder
	local f = rigs
	if f and f.Parent then
		return f
	end
	local existing = ReplicatedStorage:FindFirstChild(RIGS_FOLDER)
	local folder: Folder
	if existing and existing:IsA("Folder") then
		folder = existing
	else
		folder = Instance.new("Folder")
		folder.Name = RIGS_FOLDER
		folder.Parent = ReplicatedStorage
	end
	rigs = folder
	return folder
end

-- No collisions, no queries, no touches, no scripts, anchored: a template only ever gets posed by T-087's client.
local function inert(model: Model)
	for _, d in model:GetDescendants() do
		if d:IsA("BaseScript") or d:IsA("ModuleScript") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
end

local function liveUses(name: string): boolean
	for _, l in live do
		if l.key == name then
			return true
		end
	end
	return false
end

-- A template is kept while the live round or any stored round refers to it.
local function templateInUse(name: string): boolean
	return liveUses(name) or store:usesTemplate(name)
end

local function ensureTemplate(a: Actor, key: string)
	local folder = rigFolder()
	if folder:FindFirstChild(key) then
		return
	end
	local character = Actors.character(a)
	if not character then
		return
	end
	if Actors.isBot(a) then
		local was = character.Archivable
		character.Archivable = true
		local copy = character:Clone()
		character.Archivable = was
		if copy then
			copy.Name = key
			inert(copy)
			copy.Parent = folder
		end
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	-- (CreateHumanoidModelFromDescription yields: build in its own task; the template appears when it is done)
	task.spawn(function()
		local ok, model = pcall(function()
			local desc = humanoid:GetAppliedDescription()
			return Players:CreateHumanoidModelFromDescription(desc, Enum.HumanoidRigType.R15)
		end)
		if not ok or typeof(model) ~= "Instance" or not model:IsA("Model") then
			warn(`[NET] Replay: could not build the rig template {key}: {model}`)
			return
		end
		local m = model :: Model
		-- After the yield: another build may have finished first, or the player left and every round using the key was
		-- evicted (destroyTemplates ran while there was nothing to free). Either way, don't parent an orphan.
		if folder:FindFirstChild(key) or not templateInUse(key) then
			m:Destroy()
			return
		end
		m.Name = key
		inert(m)
		m.Parent = folder
	end)
end

local function destroyTemplates(names: { string })
	local folder = rigs
	if not folder then
		return
	end
	for _, name in names do
		if not templateInUse(name) then
			local t = folder:FindFirstChild(name)
			if t then
				t:Destroy()
			end
		end
	end
end

-- Recording -------------------------------------------------------------------------------------------------------

local function seedAttributes(r: ReplayRecorder.Recorder, index: number, inst: Instance, holder: string)
	for name, value in inst:GetAttributes() do
		if string.sub(name, 1, 3) == "Net" then
			r:attr(index, holder, name, value)
		end
	end
end

local function watch(l: Live, inst: Instance, holder: string)
	table.insert(
		l.connections,
		inst.AttributeChanged:Connect(function(name: string)
			local r = rec
			if r and string.sub(name, 1, 3) == "Net" then
				r:attr(l.index, holder, name, inst:GetAttribute(name))
			end
		end)
	)
end

local function watchCharacter(l: Live, character: Model)
	local r = rec
	if r then
		seedAttributes(r, l.index, character, "character")
	end
	watch(l, character, "character")
end

local function disconnectLive()
	for _, l in live do
		for _, c in l.connections do
			c:Disconnect()
		end
	end
	table.clear(live)
	table.clear(byUserId)
end

local function finishRound(override: ReplayRecorder.Result?)
	local r = rec
	if not r then
		return
	end
	rec = nil
	local templates = r:templates()
	disconnectLive()
	if r:frameCount() == 0 then
		return
	end
	local data, header = r:finish(override)
	local evicted, freed = store:add(header, data, templates)
	destroyTemplates(freed)
	print(
		string.format(
			"[NET] Replay round %d stored: %s, %d frames, %.1f s, %d bytes%s; sampler avg %.3f ms max %.3f ms; %d stored (%d bytes)%s",
			header.roundId,
			tostring(header.ending),
			header.frameCount or 0,
			header.duration or 0,
			buffer.len(data),
			if header.truncated then " (truncated)" else "",
			if sampleCount > 0 then sampleTotal / sampleCount * 1000 else 0,
			sampleMax * 1000,
			#store.rounds,
			store.totalBytes,
			if #evicted > 0 then `, evicted {table.concat(evicted, ",")}` else ""
		)
	)
end

-- A new round (the serve / a practice launch). Returns its roundId, or nil when replays are off.
function ReplayService:BeginRound(info: { mode: string, scoreBefore: { A: number, B: number }? }): number?
	if not enabled() then
		return nil
	end
	finishRound({ ending = if rec and not rec:ended() then "cut" else nil })
	nextRoundId += 1
	local actors: { Actor } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(actors, p)
		end
	end
	for _, b in Actors.bots() do
		if b.Character then
			table.insert(actors, b)
		end
	end
	local entries: { ReplayTrack.Actor } = {}
	for i, a in actors do
		if i > 255 then
			break -- (u8 actor index in events)
		end
		local key = keyOf(a)
		ensureTemplate(a, key)
		table.insert(entries, {
			key = key,
			name = Actors.name(a),
			team = teamOf(a),
			isBot = Actors.isBot(a),
			rigTemplate = key,
		})
		table.insert(live, { actor = a, key = key, index = i, gone = false, connections = {} })
		byUserId[Actors.userId(a)] = i
	end
	local r = ReplayRecorder.new({
		roundId = nextRoundId,
		mode = info.mode,
		scoreBefore = info.scoreBefore or { A = 0, B = 0 },
		actors = entries,
		maxSeconds = Tune.get("Replay.MaxRoundSeconds"),
		tailSeconds = Tune.get("Replay.TailSeconds"),
	})
	rec = r
	sampleTotal, sampleMax, sampleCount = 0, 0, 0
	for _, l in live do
		local holder = holderOf(l.actor)
		local character = Actors.character(l.actor)
		if holder and holder ~= character then
			seedAttributes(r, l.index, holder, "holder")
			watch(l, holder, "holder")
		end
		if character then
			watchCharacter(l, character)
		end
		local player = Actors.asPlayer(l.actor)
		if player then
			table.insert(
				l.connections,
				player.CharacterAdded:Connect(function(newCharacter: Model)
					watchCharacter(l, newCharacter)
				end)
			)
		end
	end
	return nextRoundId
end

-- A mode change ends the round being recorded (ending "cut" unless it already landed).
function ReplayService:Cut()
	finishRound({ ending = if rec and not rec:ended() then "cut" else nil })
end

-- BotService: the point decided (score after, winner, reason). Also a `score` event for the timeline.
function ReplayService:Point(result: { scoreAfter: { A: number, B: number }, winner: string, ending: string })
	local r = rec
	if not r then
		return
	end
	r:result(result)
	r:event({
		kind = "score",
		name = result.winner,
		data = ReplayTrack.encodeData({
			A = result.scoreAfter.A,
			B = result.scoreAfter.B,
			reason = result.ending,
		}),
	})
	r:landed(GameClock.realNow(), result.ending) -- (a point without a Landed, e.g. a rule fault decided later)
end

-- TechniqueService: Stillpoint freeze / unfreeze payloads (exactly as fired) and the pick cell.
function ReplayService:Freeze(payload: Types.FreezePayload)
	local r = rec
	if r then
		local idx = byUserId[payload.hitterId]
		r:event({
			kind = if payload.active then "freeze" else "unfreeze",
			actor = idx,
			data = ReplayTrack.encodeData(payload),
		})
	end
end

function ReplayService:Pick(a: Actor, target: Vector3)
	local r = rec
	if r then
		r:event({ kind = "pick", actor = byUserId[Actors.userId(a)], value = target })
	end
end

local function rootOf(a: Actor): BasePart?
	local character = Actors.character(a)
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function airborne(a: Actor): boolean
	local bot = Actors.asBot(a)
	if bot then
		return bot.airborne
	end
	local character = Actors.character(a)
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.FloorMaterial == Enum.Material.Air
end

local function diving(a: Actor, g: number): boolean
	local holder = holderOf(a)
	local at = holder and holder:GetAttribute("NetDiveAt")
	return type(at) == "number" and DiveMath.busy(g, at)
end

local function pump(real: number)
	local prev = lastPump or real
	lastPump = real
	local sends, _, freed = store:pump(real - prev)
	for _, s in sends do
		local player = s.key :: Player
		if player.Parent then
			fetchRemote:FireClient(
				player,
				{ roundId = s.roundId, index = s.index, count = s.count, data = s.data }
			)
		end
	end
	destroyTemplates(freed)
end

-- One frame. Called by BotService at the end of its Heartbeat handler (after the bots' bodies move).
function ReplayService:Sample()
	if not enabled() then
		return
	end
	local real = GameClock.realNow()
	pump(real)
	local r = rec
	if not r then
		return
	end
	local t0 = os.clock()
	local g = GameClock.now()
	local samples: { [number]: ReplayTrack.Sample? } = {}
	for _, l in live do
		local root = if l.gone then nil else rootOf(l.actor)
		if root then
			samples[l.index] = { cf = root.CFrame, airborne = airborne(l.actor), dive = diving(l.actor, g) }
		end
	end
	local ballPos = BallService:GetPosition()
	r:frame(real, g, samples, ballPos)
	local t = tap
	if t and #t < TAP_MAX then
		local roots: { [string]: Vector3 } = {}
		for _, l in live do
			local s = samples[l.index]
			if s then
				roots[l.key] = s.cf.Position
			end
		end
		table.insert(t, {
			what = "frame",
			roundId = r.roundId,
			k = r:frameCount(),
			gameT = g,
			ball = ballPos,
			roots = roots,
		})
	end
	local dt = os.clock() - t0
	sampleTotal += dt
	sampleCount += 1
	sampleMax = math.max(sampleMax, dt)
	if r:due(real) then
		finishRound(nil)
	end
end

-- BotService: hold the next serve? True while every player in the server has their replay menu open.
function ReplayService:HoldServe(): boolean
	local flags: { boolean } = {}
	for _, p in Players:GetPlayers() do
		table.insert(flags, p:GetAttribute(ReplayStore.ATTRIBUTE) == true)
	end
	return ReplayStore.holdServe(flags)
end

local function setInReplay(player: Player, open: boolean)
	player:SetAttribute(ReplayStore.ATTRIBUTE, if open then true else nil)
	if not open then
		local _, freed = store:cancel(player)
		destroyTemplates(freed)
	end
end

-- A practice / bots mode change: everyone leaves the replay menu (the flag; T-087's client closes on it).
function ReplayService:ClearAll()
	for _, p in Players:GetPlayers() do
		if p:GetAttribute(ReplayStore.ATTRIBUTE) ~= nil then
			setInReplay(p, false)
		end
	end
end

function ReplayService:GetStore(): ReplayStore.Store
	return store
end

-- Remote handlers (exposed for the debug bridge) ------------------------------------------------------------------

local function onList(player: Player, _payload: unknown): string
	if not store:allow(player, GameClock.realNow()) then
		return "rate"
	end
	listRemote:FireClient(player, { rounds = store:list() })
	return "ok"
end

local function onFetch(player: Player, payload: unknown): string
	if not store:allow(player, GameClock.realNow()) then
		return "rate"
	end
	local id = ReplayStore.validFetch(payload)
	if not id then
		return "ignored"
	end
	local refused = store:fetch(player, id)
	if refused then
		print(`[NET] Replay fetch {id} by {player.Name} ignored: {refused}`)
		return refused
	end
	return "ok"
end

local function onState(player: Player, payload: unknown): string
	if not store:allow(player, GameClock.realNow()) then
		return "rate"
	end
	local open = ReplayStore.validState(payload)
	if open == nil then
		return "ignored"
	end
	setInReplay(player, open)
	return "ok"
end

-- T-131 slice 2b: BotService names the court side the humans play on ("A" | "B") at every side swap / mode change.
function ReplayService:SetHumanTeam(team: string)
	humanTeam = if team == "B" then "B" else "A"
end

function ReplayService:Init() end

function ReplayService:Start()
	listRemote = Net.ReplayList()
	fetchRemote = Net.ReplayFetch()
	local stateRemote = Net.ReplayState()
	listRemote.OnServerEvent:Connect(function(player: Player, payload: unknown)
		if not OwnerService:IsOwner(player) then
			OwnerService:Reject(player, "ReplayList") -- T-118: owner only
			return
		end
		onList(player, payload)
	end)
	fetchRemote.OnServerEvent:Connect(function(player: Player, payload: unknown)
		if not OwnerService:IsOwner(player) then
			OwnerService:Reject(player, "ReplayFetch") -- T-118: owner only
			return
		end
		onFetch(player, payload)
	end)
	stateRemote.OnServerEvent:Connect(function(player: Player, payload: unknown)
		onState(player, payload)
	end)
	BallService.Broadcast:Connect(function(payload: Types.BallTrajectoryPayload?)
		local r = rec
		if r then
			r:event({ kind = "trajectory", data = ReplayTrack.encodeData(payload) })
		end
	end)
	BallService.Changed:Connect(function(kind: Types.TouchKind, toucher: number?, _serve: boolean)
		local r = rec
		if r then
			local traj = BallService:GetTrajectory()
			r:event({
				kind = "touch",
				actor = if toucher then byUserId[toucher] else nil,
				name = kind,
				value = if traj then traj.p0 else nil,
			})
			local t = tap
			if t and #t < TAP_MAX then
				table.insert(t, {
					what = "touch",
					roundId = r.roundId,
					k = r:frameCount(),
					gameT = GameClock.now(),
					kind = kind,
				})
			end
		end
	end)
	BallService.Landed.Event:Connect(function(_pos: Vector3, _isIn: boolean, _side: string, reason: string)
		local r = rec
		if r then
			r:landed(GameClock.realNow(), reason)
		end
	end)
	local function onPlayer(player: Player)
		player.CharacterAdded:Connect(function()
			if player:GetAttribute(ReplayStore.ATTRIBUTE) ~= nil then
				setInReplay(player, false) -- respawn leaves the replay menu
			end
		end)
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, p in Players:GetPlayers() do
		onPlayer(p)
	end
	local function markGone(a: Actor)
		for _, l in live do
			if l.actor == a then
				l.gone = true
			end
		end
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		markGone(player)
		local _, freed = store:forget(player)
		destroyTemplates(freed)
	end)
	Actors.BotRemoving:Connect(markGone)
	if RunService:IsStudio() then
		local debugFolder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
		debugFolder.Name = "NetDebug"
		debugFolder.Parent = ServerStorage
		-- ServerStorage.NetDebug.ReplayDebug (BindableFunction (op, ...) -> any), Studio only:
		--   "list"                 -> the stored headers
		--   "list" / "fetch" / "state" with (userId, payload) -> the handler's result, as that player sending it
		--   "cut"                  -> finishes the round being recorded
		--   "tap" / "untap"        -> arm / disarm the frame + touch tap; "tapped" -> its log (and clears it)
		local fn = Instance.new("BindableFunction")
		fn.Name = "ReplayDebug"
		fn.OnInvoke = function(op: string, userId: number?, payload: any): any
			if op == "cut" then
				ReplayService:Cut()
				return #store.rounds
			elseif op == "tap" then
				tap = {}
				return true
			elseif op == "untap" then
				tap = nil
				return true
			elseif op == "tapped" then
				local out = tap or {}
				if tap then
					tap = {}
				end
				return out
			end
			local player = if userId then Players:GetPlayerByUserId(userId) else nil
			if op == "list" and not player then
				return store:list()
			end
			if not player then
				error("ReplayDebug: unknown player")
			end
			if op == "list" then
				return onList(player, payload)
			elseif op == "fetch" then
				return onFetch(player, payload)
			elseif op == "state" then
				return onState(player, payload)
			end
			error(`ReplayDebug: unknown op {op}`)
		end
		fn.Parent = debugFolder
	end
end

return ReplayService
