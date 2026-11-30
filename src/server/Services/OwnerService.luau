--!strict
-- OwnerService (T-118 part C, GDD §2b): the server's one answer to "is this player the owner?" (shared/OwnerGate).
--
--   OwnerService:IsOwner(player) -> boolean   never yields.
--   OwnerService:Reject(player, remote)       logs `[NET] owner_only <remote> from <name>` (at most once a second per
--                                             player and remote, so a spamming client can't flood the log).
--   Workspace attribute NetOwnerUserId        number, 0 = nobody. Set at boot and whenever the owner changes.
--
-- Who: in Studio the first player to join (Play Solo = you; several test clients = Player1); when they leave, the next
-- earliest. Live: the place creator; a group game: the player whose rank in the group is 255 (read once per player in a
-- task.spawn at join: GetRankInGroupAsync yields; until it returns the player is not the owner). An unpublished place
-- (CreatorId 0) outside Studio has no owner.
--
-- Every server handler of an owner remote (PracticeCommand, PracticeDummies, TuneRequest, HeatMap, ReplayList,
-- ReplayFetch, OwnerCommand) starts with `if not OwnerService:IsOwner(player) then OwnerService:Reject(…) return end`;
-- tests/OwnerLint.spec fails a handler that skips it.
--
-- Debug bridge (DebugGate: Studio, engine-test tasks): ServerStorage.NetDebug.SetOwner, a BindableFunction
-- (userId: number?) -> number. A userId overrides the owner (even outside Studio under DebugGate); nil / 0 clears the
-- override (back to the first player). Returns the new NetOwnerUserId.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local DebugGate = require(script.Parent.Parent.DebugGate)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local OwnerGate = require(ReplicatedStorage.Shared.OwnerGate)
local Signal = require(ReplicatedStorage.Shared.Signal)

local LOG_INTERVAL = 1 -- s of real time between two owner_only lines for one player and remote

local OwnerService = {}

-- Fires (newOwnerUserId: number) whenever NetOwnerUserId changes.
OwnerService.Changed = Signal.new() :: Signal.Signal<number>

local joinOrder: { number } = {} -- Studio: user ids in join order
local groupRanks: { [Player]: number } = {}
local override: number? = nil
local lastLog: { [Player]: { [string]: number } } = {}
local creatorType: OwnerGate.CreatorType = "User"
local creatorId = 0
local groupOwnerUserId = 0 -- a group game: the rank-255 player seen in this server (0 until one joins)

local function studioLike(): boolean
	return RunService:IsStudio() or override ~= nil
end

local function ownerUserId(): number
	if studioLike() then
		return OwnerGate.studioOwner(joinOrder, override) or 0
	end
	if creatorId == 0 then
		return 0
	end
	return if creatorType == "Group" then groupOwnerUserId else creatorId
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
	return OwnerGate.isOwner(
		player.UserId,
		creatorType,
		creatorId,
		groupRanks[player],
		studioLike(),
		OwnerGate.studioOwner(joinOrder, override)
	)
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
	if not table.find(joinOrder, player.UserId) then
		table.insert(joinOrder, player.UserId)
	end
	if creatorType == "Group" and creatorId ~= 0 and not RunService:IsStudio() then
		task.spawn(function()
			local ok, rank = pcall(player.GetRankInGroupAsync, player, creatorId)
			if ok and type(rank) == "number" and player.Parent == Players then
				groupRanks[player] = rank
				if rank == OwnerGate.GROUP_OWNER_RANK then
					groupOwnerUserId = player.UserId
				end
				publish()
			end
		end)
	end
	publish()
end

local function onRemoving(player: Player)
	local i = table.find(joinOrder, player.UserId)
	if i then
		table.remove(joinOrder, i)
	end
	groupRanks[player] = nil
	lastLog[player] = nil
	publish()
end

function OwnerService:Init()
	creatorType = OwnerGate.creatorTypeOf(game.CreatorType == Enum.CreatorType.Group)
	creatorId = game.CreatorId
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
