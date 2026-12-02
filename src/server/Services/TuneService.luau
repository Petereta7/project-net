--!strict
-- TuneService (T-031): authority for the live tuning overrides (shared/Tune, allowlist shared/TuneList).
--
-- Net.TuneRequest (client -> server, Types.TuneRequestPayload) from anyone but the owner is refused with the
-- `owner_only` log (OwnerService:Reject); the owner's is dropped unless
-- Tune.canEdit(RunService:IsStudio(), Config.Debug.AllowLiveTuning, OwnerService:IsOwner(player)), the payload is a
-- table whose fields have the right types ({ path: string, value: number } or { reset: string }, path listed in
-- TuneList, value finite; reset = a listed path or "all"), and the player sent at most Config.TuneSync.ServerRate
-- requests in the current 1 s window. R-183: nothing is dropped silently any more: TuneAnswer.handle decides, and a
-- request with a `seq` gets Types.TuneAckPayload back on Net.TuneRequest (applied / clamped / refused: owner | disabled |
-- rate | payload | range); the editor's TuneSync re-sends rate refusals. Valid requests go through Tune.set / reset / resetAll (which clamp), and
-- every change is broadcast as the full snapshot on Net.TuneState; each joining player gets the snapshot too. Clients
-- only Tune.applySnapshot what arrives here, so client prediction and the server always use the same numbers.
-- Changes are logged: [NET] Tune Spike.MaxSpeed = 100 (was 140) by Name
--
-- T-126: live access is the owner only (Config.Owner.UserId, T-122), never the place creator or a friend; onRequest never
-- yields. Values are per server: a new server starts from the published Config, and they stay after the owner leaves.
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
local Tune = require(ReplicatedStorage.Shared.Tune)

local TuneAnswer = require(script.Parent.Parent.TuneAnswer)

local TuneService = {}

local windows: { [Player]: TuneAnswer.Window } = {}

local function canEdit(player: Player): boolean
	return Tune.canEdit(RunService:IsStudio(), Config.Debug.AllowLiveTuning, OwnerService:IsOwner(player))
end

-- R-183: every request gets an answer (TuneAnswer.handle) on the same remote, never a silent drop.
local function onRequest(player: Player, payload: unknown)
	local rateOk, firstRefusal = TuneAnswer.allowRate(windows, player, os.clock(), Config.TuneSync.ServerRate)
	local isOwner = true
	if not OwnerService:IsOwner(player) then
		OwnerService:Reject(player, "TuneRequest") -- T-118: owner only (answered "refused: owner", nothing applied)
		if not rateOk then
			return -- a non-owner's flood gets no answers past the window
		end
		isOwner = false
	end
	local ack, line = TuneAnswer.handle(payload, {
		name = player.Name,
		isOwner = isOwner,
		canEdit = isOwner and canEdit(player),
		rateOk = rateOk,
		firstRateRefusal = firstRefusal,
		limit = Config.TuneSync.ServerRate,
		tune = Tune :: any,
	})
	if line then
		print(line)
	end
	if ack then
		Net.TuneRequest():FireClient(player, ack)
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
		stateRemote:FireClient(player, Tune.snapshot())
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		onPlayerAdded(player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		windows[player] = nil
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
