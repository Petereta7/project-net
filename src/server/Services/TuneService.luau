--!strict
-- TuneService (T-031): authority for the live tuning overrides (shared/Tune, allowlist shared/TuneList).
--
-- Net.TuneRequest (client -> server, Types.TuneRequestPayload) is dropped unless
-- Tune.canEdit(RunService:IsStudio(), Config.Debug.AllowLiveTuning, creators[player]), the payload is a
-- table whose fields have the right types ({ path: string, value: number } or { reset: string }, path listed in
-- TuneList, value finite; reset = a listed path or "all"), and the player sent at most RATE_LIMIT requests in the
-- current 1 s window (the rest are dropped). Valid requests go through Tune.set / reset / resetAll (which clamp), and
-- every change is broadcast as the full snapshot on Net.TuneState; each joining player gets the snapshot too. Clients
-- only Tune.applySnapshot what arrives here, so client prediction and the server always use the same numbers.
-- Changes are logged: [NET] Tune Spike.MaxSpeed = 100 (was 140) by Name
--
-- Creator cache (R-011): creators[player] = PlaceOwner.isCreator(player), filled once per player in a task.spawn from
-- PlayerAdded (it yields for group-owned places) and only when AllowLiveTuning is on outside Studio. Until it is
-- filled the player counts as not the creator; onRequest never yields.
--
-- Session end (T-034): game:BindToClose prints Tune.exportReport() (header + one "[NET] TUNE path = v -- was d" print
-- per override; nothing when there are none) so a tuning session survives Studio Stop in the Output / MCP console.
-- The callback never yields. Workflow: the human pastes that block into coord/HUMAN.md with "apply tuning"; the
-- Architect turns it into a tuning task. The Coder never copies overrides into Config on its own.
--
-- Debug bridge (Studio, and engine-test tasks: DebugGate; see BallService for why): ServerStorage.NetDebug.TuneDebug is
-- a BindableFunction (path: string, value?: number, reset?: true) -> number: the server's live Tune.get(path) (MCP
-- execute_luau runs in another VM with its own Tune). T-114 part 2: with `value` it first sets the override (Tune.set,
-- clamped to the TuneList range; the engine scenarios inject Bot.VirtualLatency this way); with reset = true it clears it.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local DebugGate = require(script.Parent.Parent.DebugGate)
local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local OwnerService = require(script.Parent.OwnerService)
local PlaceOwner = require(ReplicatedStorage.Shared.PlaceOwner)
local Tune = require(ReplicatedStorage.Shared.Tune)

local RATE_LIMIT = 20 -- requests per player per second (T-031)

local TuneService = {}

type Window = { start: number, count: number }
local windows: { [Player]: Window } = {}
local creators: { [Player]: boolean } = {}

local function canEdit(player: Player): boolean
	return Tune.canEdit(
		RunService:IsStudio(),
		Config.Debug.AllowLiveTuning,
		creators[player] == true,
		OwnerService:IsOwner(player)
	)
end

local function cacheCreator(player: Player)
	if RunService:IsStudio() or not Config.Debug.AllowLiveTuning then
		return
	end
	task.spawn(function()
		local isCreator = PlaceOwner.isCreator(player)
		if player.Parent == Players then
			creators[player] = isCreator
		end
	end)
end

local function allowRate(player: Player): boolean
	local t = os.clock()
	local w = windows[player]
	if not w or t - w.start >= 1 then
		windows[player] = { start = t, count = 1 }
		return true
	end
	if w.count >= RATE_LIMIT then
		return false
	end
	w.count += 1
	return true
end

local function isFiniteNumber(v: unknown): boolean
	return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

local function onRequest(player: Player, payload: unknown)
	if not OwnerService:IsOwner(player) then
		OwnerService:Reject(player, "TuneRequest") -- T-118: owner only
		return
	end
	if not canEdit(player) or not allowRate(player) or type(payload) ~= "table" then
		return
	end
	local p = payload :: { [any]: unknown }
	local reset = p.reset
	if reset ~= nil then
		if reset == "all" then
			Tune.resetAll()
			print(`[NET] Tune reset all by {player.Name}`)
		elseif Tune.isListed(reset) then
			Tune.reset(reset :: string)
			print(`[NET] Tune reset {reset} by {player.Name}`)
		end
		return
	end
	local path, value = p.path, p.value
	if not Tune.isListed(path) or not isFiniteNumber(value) then
		return
	end
	local before = Tune.get(path :: string)
	local ok, stored = Tune.set(path, value)
	if ok then
		print(
			string.format(
				"[NET] Tune %s = %.4g (was %.4g) by %s",
				path :: string,
				stored :: number,
				before,
				player.Name
			)
		)
	end
end

function TuneService:Init() end

function TuneService:Start()
	local stateRemote = Net.TuneState()
	Net.TuneRequest().OnServerEvent:Connect(onRequest)
	Tune.Changed:Connect(function()
		stateRemote:FireAllClients(Tune.snapshot())
	end)
	local function onPlayerAdded(player: Player)
		cacheCreator(player)
		stateRemote:FireClient(player, Tune.snapshot())
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		windows[player] = nil
		creators[player] = nil
	end)
	game:BindToClose(function()
		for _, line in Tune.exportReport() do
			print(line)
		end
	end)

	if DebugGate.on() then -- Studio, or an engine-test task (T-114 part 2)
		local folder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
		folder.Name = "NetDebug"
		folder.Parent = ServerStorage
		local debug = Instance.new("BindableFunction")
		debug.Name = "TuneDebug"
		debug.OnInvoke = function(path: unknown, value: unknown, reset: unknown): number
			assert(Tune.isListed(path), "TuneDebug(path: TuneList path, value?: number | reset = true)")
			if reset == true then
				Tune.reset(path :: string)
			elseif value ~= nil then
				local ok = Tune.set(path, value) -- clamped to the TuneList range, as a creator's TuneRequest
				assert(ok, `TuneDebug: {tostring(path)} = {tostring(value)} refused`)
			end
			return Tune.get(path :: string)
		end
		debug.Parent = folder
	end
end

return TuneService
