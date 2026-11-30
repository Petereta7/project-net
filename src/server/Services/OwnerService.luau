--!strict
-- OwnerService (T-118 part C, GDD §2b): the server's one answer to "is this player the owner?" (shared/OwnerGate).
--
--   OwnerService:IsOwner(player) -> boolean   never yields.
--   OwnerService:Reject(player, remote)       logs `[NET] owner_only <remote> from <name>` (at most once a second per
--                                             player and remote, so a spamming client can't flood the log).
--   Workspace attribute NetOwnerUserId        number, 0 = nobody. Set at boot and whenever the owner changes.
--
-- Who (T-122 part 1): always Config.Owner.UserId (Peter3ta), in Studio and live, and only while that player is in the
-- server (else 0). No first-player, place-creator or group-rank rule (shared/OwnerGate).
--
-- Every server handler of an owner remote (PracticeCommand, PracticeDummies, TuneRequest, HeatMap, ReplayList,
-- ReplayFetch, OwnerCommand) starts with `if not OwnerService:IsOwner(player) then OwnerService:Reject(…) return end`;
-- tests/OwnerLint.spec fails a handler that skips it.
--
-- Debug bridge (DebugGate only: Studio, engine-test tasks; never a live server): ServerStorage.NetDebug.SetOwner, a
-- BindableFunction (userId: number?) -> number. A userId is a stand-in owner for multi-client Studio harnesses (Player1
-- / Player2 aren't Peter3ta); nil / 0 clears it (back to Config.Owner.UserId). Returns the new NetOwnerUserId.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local DebugGate = require(script.Parent.Parent.DebugGate)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local OwnerGate = require(ReplicatedStorage.Shared.OwnerGate)
local Signal = require(ReplicatedStorage.Shared.Signal)

local LOG_INTERVAL = 1 -- s of real time between two owner_only lines for one player and remote

local OwnerService = {}

-- Fires (newOwnerUserId: number) whenever NetOwnerUserId changes.
OwnerService.Changed = Signal.new() :: Signal.Signal<number>

local present: { number } = {} -- user ids in the server
local override: number? = nil
local lastLog: { [Player]: { [string]: number } } = {}

local function ownerUserId(): number
	return OwnerGate.ownerOf(present, Config.Owner.UserId, override)
end

local function publish()
	local id = ownerUserId()
	if workspace:GetAttribute(OwnerGate.ATTRIBUTE) ~= id then
		workspace:SetAttribute(OwnerGate.ATTRIBUTE, id)
		print(`[NET] Owner = {id}`)
		OwnerService.Changed:Fire(id)
	end
end

function OwnerService:IsOwner(player: Player): boolean
	return OwnerGate.isOwner(player.UserId, Config.Owner.UserId, override)
end

function OwnerService:Reject(player: Player, remote: string)
	local now = GameClock.realNow()
	local logs = lastLog[player]
	if not logs then
		logs = {}
		lastLog[player] = logs
	end
	local last = logs[remote]
	if last and now - last < LOG_INTERVAL then
		return
	end
	logs[remote] = now
	print(`[NET] owner_only {remote} from {player.Name}`)
end

-- The owner's user id now (0 = nobody); the same number as Workspace NetOwnerUserId.
function OwnerService:OwnerUserId(): number
	return ownerUserId()
end

local function onAdded(player: Player)
	if not table.find(present, player.UserId) then
		table.insert(present, player.UserId)
	end
	publish()
end

local function onRemoving(player: Player)
	local i = table.find(present, player.UserId)
	if i then
		table.remove(present, i)
	end
	lastLog[player] = nil
	publish()
end

function OwnerService:Init()
	publish()
end

function OwnerService:Start()
	Players.PlayerAdded:Connect(onAdded)
	Players.PlayerRemoving:Connect(onRemoving)
	for _, player in Players:GetPlayers() do
		onAdded(player)
	end
	if DebugGate.on() then
		local folder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
		folder.Name = "NetDebug"
		folder.Parent = ServerStorage
		local bridge = Instance.new("BindableFunction")
		bridge.Name = "SetOwner"
		bridge.OnInvoke = function(userId: unknown): number
			assert(userId == nil or type(userId) == "number", "SetOwner(userId: number?)")
			override = if userId == nil or userId == 0 then nil else userId :: number
			publish()
			return ownerUserId()
		end
		bridge.Parent = folder
	end
end

return OwnerService
