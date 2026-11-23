--!strict
-- PlayerStateService: authoritative per-player Stamina + Zone (T-008, GDD 3.2 / 3.11).
--
-- One Stamina and one Zone state per player, ticked on Heartbeat with the server clock. The owning client gets a
-- Net.PlayerState payload (Types.PlayerStatePayload) at most SEND_HZ times per second, and only when it differs
-- from the last one sent (stamina rounded to 0.1). Joining sends the first payload on the next send tick.
--
-- Other services (touches, movement) call the API below. `Spend` applies the Zone stamina-cost reduction.
-- Recharge/sprint inputs arrive in T-009 (ActionState); until then `SetRecharging`/`SetDraining` are the hooks.
--
-- Debug bridge (Studio only, see BallService for why): ServerStorage.NetDebug.PlayerStateDebug is a BindableFunction
-- (op: string, userId: number, arg: number?) -> any, ops: "spend", "touch", "activateZone", "get".

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Net = require(ReplicatedStorage.Shared.Net)
local Stamina = require(ReplicatedStorage.Shared.Stamina)
local Types = require(ReplicatedStorage.Shared.Types)
local Zone = require(ReplicatedStorage.Shared.Zone)

local SEND_HZ = 10 -- T-008
local STAMINA_ROUND = 0.1 -- T-008, payload resolution

type PlayerState = {
	stamina: Stamina.State,
	zone: Zone.State,
	recharging: boolean,
	drainPerSecond: number, -- continuous cost (sprint), 0 when not draining
	lastSent: Types.PlayerStatePayload?,
}

local PlayerStateService = {}

local states: { [Player]: PlayerState } = {}
local remote: RemoteEvent
local sendAccumulator = 0

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function add(player: Player)
	if states[player] then
		return
	end
	states[player] = {
		stamina = Stamina.new(now()),
		zone = Zone.new(),
		recharging = false,
		drainPerSecond = 0,
		lastSent = nil,
	}
end

local function toPayload(state: PlayerState, t: number): Types.PlayerStatePayload
	return {
		stamina = math.round(state.stamina.value / STAMINA_ROUND) * STAMINA_ROUND,
		zonePoints = state.zone.points,
		zoneActive = Zone.isActive(state.zone, t),
	}
end

local function samePayload(a: Types.PlayerStatePayload, b: Types.PlayerStatePayload): boolean
	return a.stamina == b.stamina and a.zonePoints == b.zonePoints and a.zoneActive == b.zoneActive
end

local function sendChanged(t: number)
	for player, state in states do
		local payload = toPayload(state, t)
		local last = state.lastSent
		if not last or not samePayload(last, payload) then
			state.lastSent = payload
			remote:FireClient(player, payload)
		end
	end
end

local function step(dt: number)
	local t = now()
	for _, state in states do
		if state.drainPerSecond > 0 and not state.recharging then
			Stamina.drain(state.stamina, state.drainPerSecond, dt, t)
		else
			Stamina.tick(state.stamina, dt, t, state.recharging)
		end
	end
	sendAccumulator += dt
	if sendAccumulator >= 1 / SEND_HZ then
		sendAccumulator %= 1 / SEND_HZ
		sendChanged(t)
	end
end

-- API ----------------------------------------------------------------------------------------------

function PlayerStateService:GetStamina(player: Player): number?
	local state = states[player]
	return if state then state.stamina.value else nil
end

-- Instant action cost (base amount from Config.Stamina), reduced while the Zone is active. False if not enough.
function PlayerStateService:Spend(player: Player, baseAmount: number): boolean
	local state = states[player]
	if not state then
		return false
	end
	local t = now()
	local amount = baseAmount * Zone.multipliers(state.zone, t).staminaCost
	return Stamina.spend(state.stamina, amount, t)
end

-- Continuous cost per second (e.g. Config.Stamina.SprintCostPerSecond), 0 to stop. Zone reduction applied.
function PlayerStateService:SetDraining(player: Player, basePerSecond: number)
	local state = states[player]
	if state then
		state.drainPerSecond = basePerSecond * Zone.multipliers(state.zone, now()).staminaCost
	end
end

function PlayerStateService:SetRecharging(player: Player, recharging: boolean)
	local state = states[player]
	if state then
		state.recharging = recharging
	end
end

-- Action power multiplier: exhausted stamina x Zone power.
function PlayerStateService:GetPowerMultiplier(player: Player): number
	local state = states[player]
	if not state then
		return 1
	end
	return Stamina.powerMultiplier(state.stamina) * Zone.multipliers(state.zone, now()).power
end

function PlayerStateService:GetZoneMultipliers(player: Player): Zone.Multipliers?
	local state = states[player]
	return if state then Zone.multipliers(state.zone, now()) else nil
end

-- Call on every ball touch by this player (any kind).
function PlayerStateService:AddTouch(player: Player)
	local state = states[player]
	if state then
		Zone.addTouch(state.zone)
	end
end

function PlayerStateService:ActivateZone(player: Player): boolean
	local state = states[player]
	return state ~= nil and Zone.activate(state.zone, now())
end

-- Lifecycle ----------------------------------------------------------------------------------------

local function createDebugBridge()
	local folder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
	folder.Name = "NetDebug"
	folder.Parent = ServerStorage
	local fn = Instance.new("BindableFunction")
	fn.Name = "PlayerStateDebug"
	fn.OnInvoke = function(op: string, userId: number, arg: number?): any
		local player = Players:GetPlayerByUserId(userId)
		assert(player, `PlayerStateDebug: no player with UserId {userId}`)
		if op == "spend" then
			return PlayerStateService:Spend(player, arg or 0)
		elseif op == "touch" then
			for _ = 1, arg or 1 do
				PlayerStateService:AddTouch(player)
			end
			return true
		elseif op == "activateZone" then
			return PlayerStateService:ActivateZone(player)
		elseif op == "get" then
			local state = states[player]
			return if state then toPayload(state, now()) else nil
		end
		error(`PlayerStateDebug: unknown op {op}`)
	end
	fn.Parent = folder
end

function PlayerStateService:Init()
	remote = Net.PlayerState()
end

function PlayerStateService:Start()
	Players.PlayerAdded:Connect(add)
	Players.PlayerRemoving:Connect(function(player: Player)
		states[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		add(player)
	end
	RunService.Heartbeat:Connect(step)

	if RunService:IsStudio() then
		createDebugBridge()
	end
end

return PlayerStateService
