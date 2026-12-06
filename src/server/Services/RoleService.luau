--!strict
-- RoleService (T-118 part B, GDD 2b): Player / Spectator. The rules are pure in shared/RoleRules; this applies them.
--
--   Player attribute NetRole ("Player" | "Spectator"): server-set only, "Player" on join, kept across respawns.
--   Net.OwnerCommand { kind = "role", userId, role } (client -> server): owner only. A non-owner gets nothing and the
--     log `[NET] owner_only OwnerCommand from <name>`; a malformed payload `[NET] bad_payload OwnerCommand from <name>
--     (<why>)`. One message per Roles.CommandInterval per sender.
--   Spectating now = parked (RoleRules.settle): a Spectator who holds no team A slot. Parked = the character stands
--     anchored beside the court at the R-082 off-court spot (the k-th spectator Roles.ParkSpacing along X), facing the
--     court; TouchService / PlayerStateService / ServeService / TechniqueService refuse it (`spectator`) through
--     IsSpectating, and the ball machine never aims at it (RoleRules.machineTarget).
--   A Spectator who still holds a slot plays it until BotService's next rally start (the hand-off): BotService drops
--     it from team A there and calls SettleAll, which parks it. Setting a Player unparks at once; BotService gives it
--     a slot at the next rally start.
--   Net.OwnerCommand { kind = "mark", note? } (T-120 part A, the Bug! button): owner only, one per Roles.MarkInterval
--     per sender (a closer one: `[NET] rate_limited OwnerCommand mark from <name>`, no reply). RecorderService:Mark
--     writes the `mark` event; the owner gets OwnerCommand:FireClient { kind = "marked", recorded } for the toast.
--     R-120: the server's spacing is MarkInterval - Net.MaxRewind (jitter between the two real clocks), and a refused
--     mark (that spacing, or the CommandInterval drop) is answered { kind = "marked", recorded = false, reason = "rate_limited" }.
--   Net.OwnerCommand { kind = "spotlock", userId, spot } (T-224, was T-132's role lock): owner only; spot 1..6 (the
--     owner's court picker, RoleRules.SPOT_TO_REAL) or "none". The lock is kept by UserId for the server's lifetime (a
--     rejoin has it again; NetSpotLock attribute); BotService puts the player on that spot at every rally start
--     (AutoPositions.assign). A spot another present player holds is refused (`[NET] spot_taken`, the attribute keeps
--     its value, so the owner's toast says what the server kept).
--   Exits: respawn (CharacterAdded) re-parks a parked player's new character; leaving forgets it.
--
-- Owner: OwnerService:IsOwner (T-118 part C, T-122 part 1: Config.Owner.UserId (Peter3ta), or the DebugGate-only SetOwner stand-in).
-- A refusal logs through OwnerService:Reject (`[NET] owner_only OwnerCommand from <name>`, at most 1 / s per sender).
--
-- Debug bridge (DebugGate): ServerStorage.NetDebug.RoleDebug (BindableFunction (op, a?, b?) -> any):
--   "set", userId, role     set the role as the owner's menu would (no owner check)
--   "list"                  { { userId, name, role, parked, holdsSlot, lock } } in join order
--   "lock", userId, spot    T-224: lock a spot (1..6, "none" = unlock) as the owner would; returns the lock now

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local Court = require(ReplicatedStorage.Shared.Court)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Net = require(ReplicatedStorage.Shared.Net)
local RoleRules = require(ReplicatedStorage.Shared.RoleRules)
local Signal = require(ReplicatedStorage.Shared.Signal)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local DebugGate = require(script.Parent.Parent.DebugGate)
local OwnerService = require(script.Parent.OwnerService)
local RecorderService = require(script.Parent.RecorderService)
local RootReportService = require(script.Parent.RootReportService)

local RoleService = {}

-- Fired after a role is set and settled (parked / unparked): (player, role).
RoleService.RoleChanged = Signal.new() :: Signal.Signal<Player, RoleRules.Role>

local parked: { [Player]: number } = {} -- parked player -> its parking index k
local joinOrder: { Player } = {}
local lastCommand: { [Player]: number } = {}
local lastMark: { [Player]: number } = {} -- T-120 part A: the sender's last accepted Bug! mark (real time)
local slotHolder: (Player) -> boolean = function(_player: Player): boolean
	return false
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function roleOf(player: Player): RoleRules.Role
	return RoleRules.roleOf(player:GetAttribute(RoleRules.ATTRIBUTE))
end

-- Stand `player`'s character at its parking spot, anchored, facing the court.
local function place(player: Player)
	local k = parked[player]
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = rootOf(player)
	if not k or not character or not humanoid or not root then
		return -- no character yet: CharacterAdded places it
	end
	local x = Tune.get("Court.SpawnOffCourt.X") + RoleRules.parkOffset(k, Config.Roles.ParkSpacing)
	local floor = Court.offCourtSpawn(x, Tune.get("Court.SpawnOffCourt.SideGap"))
	local pos = floor + Vector3.new(0, humanoid.HipHeight + root.Size.Y / 2, 0)
	local look = Court.lookToCentre(floor)
	root.Anchored = true
	local from = root.Position
	character:PivotTo(CFrame.lookAt(pos, pos + look))
	root.AssemblyLinearVelocity = Vector3.zero
	RootReportService:Placed(player, root.CFrame, GameClock.now(), from) -- R-064 / R-175: old-spot reports until the move lands are not failures
	local face: Types.FaceRequestPayload = { look = look } -- R-043: the client owns its root's facing
	Net.FaceRequest():FireClient(player, face)
end

local function park(player: Player)
	local used: { [number]: boolean } = {}
	for _, k in parked do
		used[k] = true
	end
	parked[player] = RoleRules.freeParkIndex(used)
	place(player)
	print(`[NET] Role: {player.Name} spectating (parked by the antenna, spot {parked[player]})`)
end

local function unpark(player: Player)
	parked[player] = nil
	local root = rootOf(player)
	if root then
		root.Anchored = false
		pcall(root.SetNetworkOwner, root, player) -- the client drives its own character again
	end
	print(`[NET] Role: {player.Name} back as a Player`)
end

-- Apply RoleRules.settle to one player.
function RoleService:Settle(player: Player)
	local action = RoleRules.settle(roleOf(player), slotHolder(player), parked[player] ~= nil)
	if action == "park" then
		park(player)
	elseif action == "unpark" then
		unpark(player)
	end
end

function RoleService:SettleAll()
	for _, player in Players:GetPlayers() do
		RoleService:Settle(player)
	end
end

-- Is `player` spectating now (parked)? Bots and nil are never spectators.
function RoleService:IsSpectating(player: Player?): boolean
	return player ~= nil and parked[player] ~= nil
end

local REFUSE_LOG_INTERVAL = 1 -- real seconds between two `spectator` lines for one player + remote (log spam only)
local refuseLogged: { [Player]: { [string]: number } } = {}

-- The gate TouchService / PlayerStateService / ServeService / TechniqueService call on every message: true = the
-- player is spectating, drop it. Logs `[NET] spectator <remote> from <name>` (at most once a second per remote).
function RoleService:Refuse(player: Player?, remote: string): boolean
	if not player or parked[player] == nil then
		return false
	end
	local real = GameClock.realNow()
	local logged = refuseLogged[player]
	if not logged then
		logged = {}
		refuseLogged[player] = logged
	end
	local last = logged[remote]
	if not last or real - last >= REFUSE_LOG_INTERVAL then
		logged[remote] = real
		print(`[NET] spectator {remote} from {player.Name}`)
	end
	return true
end

function RoleService:GetRole(player: Player): RoleRules.Role
	return roleOf(player)
end

-- Everyone in the server in join order, with their roles (RoleRules.Person, id = UserId).
function RoleService:People(): { RoleRules.Person }
	local out: { RoleRules.Person } = {}
	for _, player in joinOrder do
		if player.Parent == Players then
			table.insert(out, { id = player.UserId, role = roleOf(player) })
		end
	end
	return out
end

-- BotService: does `player` hold a team A slot in the Bots match right now (it plays until the hand-off)?
function RoleService:SetSlotHolder(fn: (Player) -> boolean)
	slotHolder = fn
end

function RoleService:SetRole(player: Player, role: RoleRules.Role, by: string)
	local changed = roleOf(player) ~= role or player:GetAttribute(RoleRules.ATTRIBUTE) == nil
	if changed then
		player:SetAttribute(RoleRules.ATTRIBUTE, role)
		print(`[NET] Role: {player.Name} -> {role} ({by})`)
	end
	RoleService:Settle(player)
	if changed then
		RoleService.RoleChanged:Fire(player, role) -- after Settle: IsSpectating already answers for the new role
	end
end

-- T-224: the owner's spot locks, by UserId, for the server's lifetime (kept when the player leaves, so a rejoin in
-- the same server has it again). Mirrored on the player as the NetSpotLock attribute (nil = none) for the owner
-- window; BotService reads LockOf at every rally start (AutoPositions.assign).
local locks: { [number]: RoleRules.SpotLock } = {}

function RoleService:LockOf(userId: number): RoleRules.SpotLock?
	return locks[userId]
end

-- Set (spot) or clear (nil) a player's spot lock. Refused (false, nothing changes) when another player in the server
-- holds that spot: one player per spot (RoleRules.spotHolder).
function RoleService:SetLock(userId: number, spot: RoleRules.SpotLock?, by: string): boolean
	local player = Players:GetPlayerByUserId(userId)
	local name = if player then player.Name else tostring(userId)
	if spot then
		local present: { number } = {}
		for _, p in Players:GetPlayers() do
			table.insert(present, p.UserId)
		end
		local holder = RoleRules.spotHolder(locks, present, userId, spot)
		if holder then
			print(`[NET] spot_taken Spot lock: {name} -> {spot} refused, user {holder} holds it ({by})`)
			return false
		end
	end
	local changed = locks[userId] ~= spot
	locks[userId] = spot :: any -- nil clears it
	if player then
		player:SetAttribute(RoleRules.LOCK_ATTRIBUTE, spot)
	end
	if changed then
		print(`[NET] Spot lock: {name} -> {spot or "none"} ({by})`)
	end
	return true
end

-- R-120: a refused mark is answered, so the owner's toast says it wasn't saved.
local function refuseMark(player: Player)
	local reply: Types.OwnerMarkReply = { kind = "marked", recorded = false, reason = "rate_limited" }
	Net.OwnerCommand():FireClient(player, reply)
end

local function onCommand(player: Player, payload: unknown)
	local real = GameClock.realNow()
	local last = lastCommand[player]
	if last and real - last < Config.Roles.CommandInterval then
		if type(payload) == "table" and (payload :: any).kind == "mark" and OwnerService:IsOwner(player) then
			print(`[NET] rate_limited OwnerCommand mark from {player.Name} (CommandInterval)`)
			refuseMark(player)
		end
		return
	end
	lastCommand[player] = real
	if not OwnerService:IsOwner(player) then
		OwnerService:Reject(player, "OwnerCommand") -- [NET] owner_only OwnerCommand from <name>
		return
	end
	local command, why = RoleRules.parseCommand(payload)
	if not command then
		print(`[NET] bad_payload OwnerCommand from {player.Name} ({why})`)
		return
	end
	if command.kind == "mark" then
		local spacing = Config.Roles.MarkInterval - Config.Net.MaxRewind -- R-120: jitter between the two real clocks
		if not RoleRules.markAllowed(lastMark[player], real, spacing) then
			print(`[NET] rate_limited OwnerCommand mark from {player.Name}`)
			refuseMark(player)
			return
		end
		lastMark[player] = real
		local recorded = RecorderService:Mark(player.UserId, command.note)
		print(
			`[NET] Mark by {player.Name} (recorded {recorded}){if command.note then `: {command.note}` else ""}`
		)
		local reply: Types.OwnerMarkReply = { kind = "marked", recorded = recorded }
		Net.OwnerCommand():FireClient(player, reply)
		return
	end
	local target = Players:GetPlayerByUserId(command.userId)
	if not target then
		print(`[NET] bad_payload OwnerCommand from {player.Name} (no_player {command.userId})`)
		return
	end
	if command.kind == "spotlock" then
		RoleService:SetLock(target.UserId, command.spot, `owner {player.Name}`)
		return
	end
	RoleService:SetRole(target, command.role, `owner {player.Name}`)
end

local function onJoin(player: Player)
	if not table.find(joinOrder, player) then
		table.insert(joinOrder, player)
	end
	if player:GetAttribute(RoleRules.ATTRIBUTE) == nil then
		player:SetAttribute(RoleRules.ATTRIBUTE, RoleRules.PLAYER) -- new arrivals start as Player
	end
	player:SetAttribute(RoleRules.LOCK_ATTRIBUTE, locks[player.UserId]) -- T-224: a rejoin keeps its lock
	player.CharacterAdded:Connect(function(character: Model)
		if parked[player] then
			-- a parked spectator respawns parked: wait for the new root, then stand it at its spot again
			task.spawn(function()
				character:WaitForChild("HumanoidRootPart", 10)
				if parked[player] and player.Character == character then
					place(player)
				end
			end)
		end
	end)
end

local function debugBridge()
	local folder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
	folder.Name = "NetDebug"
	folder.Parent = ServerStorage
	local fn = Instance.new("BindableFunction")
	fn.Name = "RoleDebug"
	fn.OnInvoke = function(op: string, a: any, b: any): any
		if op == "set" then
			local player = Players:GetPlayerByUserId(a)
			assert(player, `RoleDebug set: no player {a}`)
			assert(RoleRules.isRole(b), `RoleDebug set: role {b}`)
			RoleService:SetRole(player, b, "RoleDebug")
			return RoleService:IsSpectating(player)
		elseif op == "lock" then
			-- T-224: "lock", userId, spot | "none" (as the owner's command; the player may be offline: a rejoin keeps it)
			assert(type(a) == "number", `RoleDebug lock: userId {a}`)
			assert(b == RoleRules.UNLOCK or RoleRules.isSpot(b), `RoleDebug lock: spot {b}`)
			RoleService:SetLock(a, if b == RoleRules.UNLOCK then nil else b, "RoleDebug")
			return RoleService:LockOf(a)
		elseif op == "list" then
			local out = {}
			for _, player in joinOrder do
				table.insert(out, {
					userId = player.UserId,
					name = player.Name,
					role = roleOf(player),
					parked = parked[player] ~= nil,
					holdsSlot = slotHolder(player),
					lock = locks[player.UserId],
				})
			end
			return out
		end
		error(`RoleDebug: unknown op {op}`)
	end
	fn.Parent = folder
end

function RoleService:Init() end

function RoleService:Start()
	Net.OwnerCommand().OnServerEvent:Connect(function(player: Player, payload: unknown)
		onCommand(player, payload)
	end)
	Players.PlayerAdded:Connect(onJoin)
	for _, player in Players:GetPlayers() do
		onJoin(player)
	end
	Players.PlayerRemoving:Connect(function(player: Player)
		parked[player] = nil
		lastCommand[player] = nil
		lastMark[player] = nil
		refuseLogged[player] = nil
		local i = table.find(joinOrder, player)
		if i then
			table.remove(joinOrder, i)
		end
	end)
	if DebugGate.on() then
		debugBridge()
	end
end

return RoleService
