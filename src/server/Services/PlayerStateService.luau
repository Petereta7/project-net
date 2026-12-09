--!strict
-- PlayerStateService: authoritative per-player Stamina + Zone (T-008, GDD 3.2 / 3.11) and movement costs (T-009).
--
-- One Stamina and one Zone state per player, ticked on Heartbeat with the server clock. The owning client gets a
-- Net.PlayerState payload (Types.PlayerStatePayload) at most SEND_HZ times per second, and only when it differs
-- from the last one sent (stamina rounded to 0.1). Joining sends the first payload on the next send tick.
--
-- Other services (touches, movement) call the API below. `Spend` / `SpendForTouch` apply the Zone stamina-cost
-- reduction. `Spend` refuses when short (dive); `SpendForTouch` never refuses (ball touches, GDD 3.2).
--
-- Movement (T-009): the owning client sends Net.ActionState { sprinting, recharging, jumpCharge? } on change.
--   * sprinting  -> drain Stamina.SprintCostPerSecond (Tune.get, T-038; x Zone cost) every tick. When stamina hits 0 the
--                   server forces sprinting off; the client sees `sprinting = false` with stamina 0 in PlayerState
--                   and must send `sprinting = true` again (re-press Sprint) to resume.
--   * recharging -> Stamina.tick at RechargePerSecond (overrides any drain).
--   * bumpStance -> (T-015) remembered for TouchService (IsInBumpStance); a Receive needs it.
--   * pose, poseCharge -> (T-044) validated (PoseMath.validNetPose) and set as character attributes NetPose /
--                   NetPoseCharge (only on change) so every client can draw that player's body pose.
--   * blocking   -> (T-023) remembered for TouchService (IsBlocking); a Block needs it. Mirrored to the Player attribute
--                   "NetBlocking" (on change) so other clients can light that player's block box and predict feints
--                   over it.
--   * diveAt     -> (T-024) set once when a dive starts (client's estimate of the server time). Clamped to
--                   [now - Net.MaxRewind, now]; refused inside Dive.Lockout of the last accepted dive's start
--                   (T-253 part C, DiveMath.lockedOut, which covers a dive still running: Net.ActionRejected reason
--                   "lockout", nothing spent; was ignored only while the previous dive ran, DiveMath.busy); else
--                   Stamina.DiveCost (x Zone cost) is Spent, judged at the press (R-040: + the sprint drained during
--                   the trip, Stamina.tripAllowance): if short the dive is refused (log "[NET] Dive refused ...",
--                   Net.ActionRejected { kind = "Dive", reason = "stamina", at = claimed diveAt } to the client, which
--                   cancels its lunge; the PlayerState payload is re-sent so the client sees the real stamina), else the dive window opens
--                   for TouchService (GetDive / MarkDiveTouched) and the Player attribute "NetDiveAt" is set (other
--                   clients light that player's dive box).
--   * diveDir    -> (A-025) required with diveAt: the dive direction, validated by DiveMath.validDirection (invalid or
--                   missing -> the whole message is dropped). Stored with the accepted dive for TouchService
--                   (GetDive), which accepts dive touches whose root is near the predicted lunge path.
--   * jumpCharge -> remembered for JUMP_CHARGE_TTL s. When the character's Humanoid enters Jumping (or Freefall
--                   straight from a grounded state while a charge is pending), the server charges
--                   Stamina.spendForJumpBonus(chargeBonus(charge), Zone cost) once per airtime (T-253 part B: 9 + the
--                   charge bonus; the jump itself happens client-side, so a jump at low stamina is never refused: short
--                   of the cost, stamina goes to 0 and the bonus is capped). A take-off inside Jump.Lockout (less
--                   Net.MaxRewind) of the last accepted one is refused with Net.ActionRejected { kind = "Jump",
--                   reason = "lockout" } (still paid; the lockout keeps the old clock). No pending charge -> charge 0; if the
--                   jumpCharge message then arrives within JUMP_CHARGE_TTL of that jump (the remote and the
--                   Humanoid state replicate on different channels), the surcharge is added then.
--
-- Debug bridge (Studio only, see BallService for why): ServerStorage.NetDebug.PlayerStateDebug is a BindableFunction
-- (op: string, userId: number, arg: number?) -> any, ops: "spend", "set", "touch", "activateZone", "get".

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Config = require(ReplicatedStorage.Shared.Config)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local DiveMath = require(ReplicatedStorage.Shared.DiveMath)
local InputLogic = require(ReplicatedStorage.Shared.InputLogic)
local Net = require(ReplicatedStorage.Shared.Net)
local ReceiveSeed = require(ReplicatedStorage.Shared.ReceiveSeed)
local PoseMath = require(ReplicatedStorage.Shared.PoseMath)
local Stamina = require(ReplicatedStorage.Shared.Stamina)
local JumpMath = require(ReplicatedStorage.Shared.JumpMath)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local Zone = require(ReplicatedStorage.Shared.Zone)
local RoleService = require(script.Parent.RoleService)
local Actors = require(script.Parent.Parent.Actor)

type Actor = Actors.Actor

local SEND_HZ = 10 -- T-008
local STAMINA_ROUND = 0.01 -- T-008, payload resolution (R-040: was 0.1; 0.01 keeps the client's dive check within a frame at 144 fps)
local JUMP_CHARGE_TTL = 1 -- T-009, seconds a reported jumpCharge waits for the jump to be seen

-- Humanoid states that count as "on the ground" (also used by TouchService).
local GROUNDED_STATES: { [Enum.HumanoidStateType]: boolean } = {
	[Enum.HumanoidStateType.Running] = true,
	[Enum.HumanoidStateType.RunningNoPhysics] = true,
	[Enum.HumanoidStateType.Landed] = true,
	[Enum.HumanoidStateType.Climbing] = true,
	[Enum.HumanoidStateType.Swimming] = true,
}

type PlayerState = {
	stamina: Stamina.State,
	zone: Zone.State,
	recharging: boolean,
	bumpStance: boolean, -- T-015, reported by the client
	blocking: boolean, -- T-023, reported by the client
	diveAt: number?, -- T-024, server time the last accepted dive started
	diveDir: Vector3?, -- A-025, horizontal unit direction of that dive
	diveTouched: boolean, -- T-024, that dive already received the ball
	sprinting: boolean, -- requested by the client and allowed (forced false at 0 stamina)
	drainPerSecond: number, -- extra base continuous cost via SetDraining (Zone applied per tick), 0 when none
	pendingJumpCharge: number?, -- last jumpCharge reported by the client...
	pendingJumpTime: number, -- ...and when it arrived (server time)
	jumpPaid: boolean, -- stamina already charged for the current airtime
	jumpPaidTime: number, -- when it was charged
	paidWithoutCharge: boolean, -- charged at charge 0 because no jumpCharge had arrived yet (late message pays extra)
	paidSpent: number, -- T-253 part B: stamina spent on the current airtime's jump (the late jumpCharge pays the rest)
	lastJumpSeen: number?, -- T-253 part B: server time of the last take-off accepted (the Jump.Lockout clock); nil = none
	characterConn: RBXScriptConnection?,
	stateConn: RBXScriptConnection?,
	diedConn: RBXScriptConnection?, -- R-193 part 2: the current character's Humanoid.Died
	lastSent: Types.PlayerStatePayload?,
	receive: ReceiveSeed.State, -- T-193: this rally's receive-error seed + accepted receives (sent to the owner only)
}

local PlayerStateService = {}

local states: { [Actor]: PlayerState } = {}
local remote: RemoteEvent
local rejectedRemote: RemoteEvent -- R-040: Net.ActionRejected (a refused dive)
local sendAccumulator = 0
-- R-251: TechniqueService's late-dive hook (set at its Init; a setter, so no require cycle): called with (player, at)
-- when a dive is accepted while GameClock is frozen.
local lateDiveHook: ((Actor, number) -> ())? = nil
local seedRng = Random.new() -- T-193: live-game receive seeds (the offline sim never reads them)

local function nextInteger(lo: number, hi: number): number
	return seedRng:NextInteger(lo, hi)
end

local function now(): number
	return GameClock.now()
end

local function costMultiplier(state: PlayerState, t: number): number
	return Zone.multipliers(state.zone, t).staminaCost
end

-- T-253 part B: the stamina a jump with charge `charge` (0..1) costs: Stamina.spendForJumpBonus with the charge's
-- bonus (JumpMath.chargeBonus: 9 + bonus, short -> all of it and the bonus capped). Returns the stamina spent.
local function chargeBonus(charge: number): number
	return JumpMath.chargeBonus(
		charge,
		Config.Jump.MeterBonus,
		Config.Jump.FullZone,
		Tune.get("Jump.MaxHeight") - Tune.get("Jump.MinHeight")
	)
end

local function payJump(state: PlayerState, charge: number, t: number): number
	local spent = Stamina.spendForJumpBonus(state.stamina, chargeBonus(charge), t, costMultiplier(state, t))
	return spent
end

local function onHumanoidState(
	player: Actor,
	state: PlayerState,
	old: Enum.HumanoidStateType,
	new: Enum.HumanoidStateType
)
	if GROUNDED_STATES[new] then
		state.jumpPaid = false
		-- T-253 part B: the jump's press speed is shown only for its own airtime (a remote's next take-off before the
		-- next message falls back to its estimate, never the old jump's speed)
		local character = Actors.character(player)
		if character and character:GetAttribute("NetJumpPress") ~= nil then
			character:SetAttribute("NetJumpPress", nil)
		end
		return
	end
	local t = now()
	local pending = state.pendingJumpCharge
	if pending and t - state.pendingJumpTime > JUMP_CHARGE_TTL then
		pending = nil
		state.pendingJumpCharge = nil
	end
	local isJump = new == Enum.HumanoidStateType.Jumping
		or (new == Enum.HumanoidStateType.Freefall and GROUNDED_STATES[old] == true and pending ~= nil)
	if not isJump or state.jumpPaid then
		return
	end
	state.jumpPaid = true
	state.jumpPaidTime = t
	state.paidWithoutCharge = pending == nil
	state.pendingJumpCharge = nil
	-- T-253 part B: a take-off inside Jump.Lockout of the last accepted one (less Net.MaxRewind for the two take-offs'
	-- different replication delays) is refused with a reason. The jump itself already happened client-side, so it is
	-- still paid (no free jump) and the lockout keeps the old take-off's clock.
	if JumpMath.takeoffRefused(t, state.lastJumpSeen, Tune.get("Jump.Lockout"), Config.Net.MaxRewind) then
		print(
			string.format(
				"[NET] Jump refused (lockout, %.2f s after the last take-off) %s",
				t - (state.lastJumpSeen :: number),
				Actors.name(player)
			)
		)
		local refusal: Types.ActionRejectedPayload = { kind = "Jump", reason = "lockout", at = t }
		Actors.fireClient(player, rejectedRemote, refusal)
	else
		state.lastJumpSeen = t
	end
	state.paidSpent = payJump(state, pending or 0, t)
end

-- R-193 part 2 (A-181): when a player's character dies the server takes ownership of the dead assembly, which still
-- carries the lunge's flat speed (measured 117 -> 82.9 studs/s, the body flew 170 studs during the respawn). Zero the
-- flat velocity of every part once; vertical is kept so it still falls. Runs on every death (harmless on a still body).
local function stopDeadBody(character: Model)
	for _, part in character:GetDescendants() do
		if part:IsA("BasePart") and not part.Anchored then
			part.AssemblyLinearVelocity = DiveMath.deathVelocity(part.AssemblyLinearVelocity)
		end
	end
end

-- R-217: a dead body keeps no ActionState flag for the respawn (sprint drain, Recharge, stance, block, a pending jump
-- charge). The next PlayerState send carries sprinting = false; NetBlocking follows `blocking`.
local function dropOnDeath(player: Actor, state: PlayerState)
	if InputLogic.dropOnDeath(state) then
		Actors.setAttribute(player, "NetBlocking", false)
	end
end

-- R-217: the character this Actor runs is dead (Health <= 0) until it respawns. A message from it acts on nothing.
local function isDead(player: Actor): boolean
	local character = Actors.character(player)
	local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
	return humanoid ~= nil and humanoid.Health <= 0
end

local function watchCharacter(player: Actor, state: PlayerState, character: Model)
	if state.stateConn then
		state.stateConn:Disconnect()
		state.stateConn = nil
	end
	if state.diedConn then
		state.diedConn:Disconnect()
		state.diedConn = nil
	end
	state.jumpPaid = false
	local humanoid = character:WaitForChild("Humanoid", 10)
	if humanoid and humanoid:IsA("Humanoid") and character.Parent then
		state.stateConn = humanoid.StateChanged:Connect(function(old, new)
			onHumanoidState(player, state, old, new)
		end)
		state.diedConn = humanoid.Died:Once(function()
			stopDeadBody(character)
			dropOnDeath(player, state)
		end)
	end
end

local function add(player: Actor)
	if states[player] then
		return
	end
	local state: PlayerState = {
		stamina = Stamina.new(now(), Stamina.tunedConfig()),
		zone = Zone.new(),
		recharging = false,
		bumpStance = false,
		blocking = false,
		diveAt = nil,
		diveDir = nil,
		diveTouched = false,
		sprinting = false,
		drainPerSecond = 0,
		pendingJumpCharge = nil,
		pendingJumpTime = 0,
		jumpPaid = false,
		jumpPaidTime = 0,
		paidWithoutCharge = false,
		paidSpent = 0,
		lastJumpSeen = nil,
		characterConn = nil,
		stateConn = nil,
		diedConn = nil,
		lastSent = nil,
		receive = ReceiveSeed.new(nextInteger),
	}
	states[player] = state
	local real = Actors.asPlayer(player)
	if real then
		state.characterConn = real.CharacterAdded:Connect(function(character)
			watchCharacter(player, state, character)
		end)
		if real.Character then
			task.spawn(watchCharacter, player, state, real.Character)
		end
	end -- T-082: a bot has no Humanoid state to watch; BotService reports its take-off / landing (OnBotAirborne)
end

local function remove(player: Actor)
	local state = states[player]
	if not state then
		return
	end
	states[player] = nil
	if state.characterConn then
		state.characterConn:Disconnect()
	end
	if state.stateConn then
		state.stateConn:Disconnect()
	end
	if state.diedConn then
		state.diedConn:Disconnect()
	end
end

-- T-024: a dive started at (client-claimed) server time `claimed`. R-040: the cost is judged at the press - sprint
-- drained during the message's trip (`wasSprinting` = the state before this message) is allowed back
-- (Stamina.tripAllowance, capped at Net.MaxRewind); a refusal tells the client (Net.ActionRejected) so it cancels.
local function startDive(
	player: Actor,
	state: PlayerState,
	claimed: number,
	dir: Vector3,
	wasSprinting: boolean
)
	local t = now()
	local at = math.clamp(claimed, t - Config.Net.MaxRewind, t)
	if DiveMath.lockedOut(at, state.diveAt) then
		-- T-253 part C: inside Dive.Lockout of the last accepted dive's start (covers a dive still running): refused
		-- with a reason so the client cancels its lunge; nothing is spent, the lockout keeps the old start.
		print(
			string.format(
				"[NET] Dive refused (lockout, %.2f s after the last dive) %s",
				at - (state.diveAt :: number),
				Actors.name(player)
			)
		)
		local refusal: Types.ActionRejectedPayload = { kind = "Dive", reason = "lockout", at = claimed }
		Actors.fireClient(player, rejectedRemote, refusal)
		return
	end
	local mult = costMultiplier(state, t)
	local allowance = Stamina.tripAllowance(
		wasSprinting,
		at,
		t,
		Tune.get("Stamina.SprintCostPerSecond") * mult,
		Config.Net.MaxRewind
	)
	if not Stamina.spendWithAllowance(state.stamina, Config.Stamina.DiveCost * mult, allowance, t) then
		print(
			string.format(
				"[NET] Dive refused (stamina %.1f + trip %.2f) %s",
				state.stamina.value,
				allowance,
				Actors.name(player)
			)
		)
		state.lastSent = nil -- re-send PlayerState so the client sees the real stamina
		local refusal: Types.ActionRejectedPayload = { kind = "Dive", reason = "stamina", at = claimed }
		Actors.fireClient(player, rejectedRemote, refusal)
		return
	end
	state.diveAt = at
	state.diveDir = dir
	state.diveTouched = false
	Actors.setAttribute(player, "NetDiveAt", at)
	print(string.format("[NET] Dive start by %s stamina %.1f", Actors.name(player), state.stamina.value))
	-- R-251 N10: the client can't press Dive while frozen (InputController FREEZE_ALLOWED), so a dive accepted during a
	-- freeze was pressed before it and arrived after the freeze held this root: re-hold him (TechniqueService).
	if lateDiveHook and GameClock.isFrozen() then
		lateDiveHook(player, at)
	end
end

-- Net.ActionState handler. Every field is untrusted (ARCHITECTURE 5): wrong types drop the whole message.
local function onActionState(player: Actor, payload: unknown)
	local state = states[player]
	if not state or type(payload) ~= "table" then
		return
	end
	local p = payload :: { [any]: unknown }
	local sprinting, recharging, bumpStance, blocking, jumpCharge, diveAt =
		p.sprinting, p.recharging, p.bumpStance, p.blocking, p.jumpCharge, p.diveAt
	if
		type(sprinting) ~= "boolean"
		or type(recharging) ~= "boolean"
		or type(bumpStance) ~= "boolean"
		or type(blocking) ~= "boolean"
	then
		return
	end
	if jumpCharge ~= nil and (type(jumpCharge) ~= "number" or jumpCharge ~= jumpCharge) then
		return -- not a number, or NaN
	end
	if diveAt ~= nil and (type(diveAt) ~= "number" or diveAt ~= diveAt or math.abs(diveAt) == math.huge) then
		return -- T-024: not a finite number
	end
	-- T-253 part B: the press speed (only read with a jumpCharge), clamped to the sprint
	local pressOk, pressSpeed = JumpMath.validPressSpeed(p.jumpPressSpeed, Tune.get("Movement.SprintSpeed"))
	if not pressOk then
		return -- not a finite number
	end
	local diveDir = if diveAt ~= nil then DiveMath.validDirection(p.diveDir) else nil
	if diveAt ~= nil and not diveDir then
		return -- A-025: a dive start needs a valid direction
	end
	-- T-118: a spectator acts on nothing. Any action it asks for is refused (`spectator`) and the state goes idle.
	local acting = sprinting or recharging or bumpStance or blocking or jumpCharge ~= nil or diveAt ~= nil
	-- R-217: a message sent by (or arriving after the death of) a dead character acts on nothing either
	if acting and (isDead(player) or RoleService:Refuse(Actors.asPlayer(player), "ActionState")) then
		sprinting, recharging, bumpStance, blocking, jumpCharge, diveAt, diveDir =
			false, false, false, false, nil, nil, nil
	end
	state.recharging = recharging
	state.bumpStance = bumpStance
	if state.blocking ~= blocking then
		state.blocking = blocking
		Actors.setAttribute(player, "NetBlocking", blocking)
	end
	local wasSprinting = state.sprinting -- R-040: what the server drained during this message's trip
	state.sprinting = sprinting and state.stamina.value > 0
	if type(jumpCharge) == "number" then
		local t = now()
		local charge = math.clamp(jumpCharge, 0, 1)
		-- T-253 part B: others draw this jump's float from its press speed (BodyAnimator, JumpMath.remoteTakeoff), not
		-- from the take-off edge's speed, which the charge slowdown has cut. Cleared on landing (onHumanoidState).
		local character = Actors.character(player)
		if character then
			character:SetAttribute("NetJumpPress", pressSpeed)
		end
		if state.paidWithoutCharge and t - state.jumpPaidTime <= JUMP_CHARGE_TTL then
			-- The jump replicated before this message: it was charged at charge 0 (state.paidSpent: the base cost, or
			-- all of it when short), so pay the rest now: the jump re-priced on the stamina it had (T-253 part B,
			-- Stamina.jumpTopUp: short of it, all that is left and the bonus capped).
			state.paidWithoutCharge = false
			local extra = Stamina.jumpTopUp(
				state.stamina,
				state.paidSpent,
				chargeBonus(charge),
				costMultiplier(state, t)
			)
			Stamina.spendForTouch(state.stamina, extra, t)
			state.paidSpent += extra
		else
			state.pendingJumpCharge = charge
			state.pendingJumpTime = t
		end
	end
	if type(diveAt) == "number" then
		startDive(player, state, diveAt, diveDir :: Vector3, wasSprinting)
	end
	-- T-044: the body pose others see. Unknown pose -> ignored (attributes keep their last value).
	local pose, poseCharge = PoseMath.validNetPose(p.pose, p.poseCharge)
	local character = Actors.character(player)
	if pose and character then
		if character:GetAttribute("NetPose") ~= pose then
			character:SetAttribute("NetPose", pose)
		end
		if character:GetAttribute("NetPoseCharge") ~= poseCharge then
			character:SetAttribute("NetPoseCharge", poseCharge)
		end
	end
end

local function toPayload(state: PlayerState, t: number): Types.PlayerStatePayload
	return {
		stamina = math.round(state.stamina.value / STAMINA_ROUND) * STAMINA_ROUND,
		zonePoints = state.zone.points,
		zoneActive = Zone.isActive(state.zone, t),
		zoneUntil = Zone.activeUntilAt(state.zone, t), -- R-037: the client judges the expiry edge per use
		sprinting = state.sprinting,
		at = t, -- R-040: not compared by samePayload (a payload is still only sent when a value changed)
		lastSpendAt = state.stamina.lastSpendTime, -- R-060: the client's regen waits RegenDelay after server-only spends
		receiveSeed = state.receive.seed, -- T-193
		receiveCount = state.receive.count, -- T-193
	}
end

-- R-060: `continuous` = stamina is draining every tick (lastSpendAt moves every tick; see Stamina.lastSpendSends).
local function samePayload(
	a: Types.PlayerStatePayload,
	b: Types.PlayerStatePayload,
	continuous: boolean
): boolean
	return a.stamina == b.stamina
		and a.zonePoints == b.zonePoints
		and a.zoneActive == b.zoneActive
		and a.zoneUntil == b.zoneUntil
		and a.sprinting == b.sprinting
		and a.receiveSeed == b.receiveSeed
		and a.receiveCount == b.receiveCount
		and not Stamina.lastSpendSends(a.lastSpendAt, b.lastSpendAt, continuous)
end

local function sendChanged(t: number)
	for player, state in states do
		local payload = toPayload(state, t)
		local last = state.lastSent
		local continuous = state.sprinting or state.drainPerSecond > 0
		if not last or not samePayload(last, payload, continuous) then
			state.lastSent = payload
			Actors.fireClient(player, remote, payload)
		end
	end
end

local function step(dt: number)
	if GameClock.isFrozen() then
		return -- T-067: stamina / Zone / sends pause for a Stillpoint freeze (game time stands still)
	end
	local t = now()
	local cfg = Stamina.tunedConfig() -- T-038: live-tuned regen timings, read every tick
	local sprintCost = Tune.get("Stamina.SprintCostPerSecond")
	for player, state in states do
		state.stamina.config = cfg
		-- R-041: the Zone end (game time, 0 = inactive) on the character, so the Stillpoint map uses the same x1.15 boxes.
		local character = Actors.character(player)
		if character then
			local zoneUntil = if Zone.isActive(state.zone, t) then state.zone.activeUntil or 0 else 0
			if character:GetAttribute("NetZoneUntil") ~= zoneUntil then
				character:SetAttribute("NetZoneUntil", zoneUntil)
			end
		end
		-- R-217: pure Stamina.stepServer; a sprint is forced off at 0 (the client re-presses Sprint to resume)
		state.sprinting = Stamina.stepServer(
			state.stamina,
			state.sprinting,
			state.recharging,
			state.drainPerSecond,
			sprintCost,
			costMultiplier(state, t),
			dt,
			t
		)
	end
	sendAccumulator += dt
	if sendAccumulator >= 1 / SEND_HZ then
		sendAccumulator %= 1 / SEND_HZ
		sendChanged(t)
	end
end

-- API ----------------------------------------------------------------------------------------------

function PlayerStateService:GetStamina(player: Actor): number?
	local state = states[player]
	return if state then state.stamina.value else nil
end

-- Instant action cost (base amount from Config.Stamina), reduced while the Zone is active. False if not enough.
function PlayerStateService:Spend(player: Actor, baseAmount: number): boolean
	local state = states[player]
	if not state then
		return false
	end
	local t = now()
	return Stamina.spend(state.stamina, baseAmount * costMultiplier(state, t), t)
end

-- Ball-touch cost (T-012, GDD 3.2): never refused. Spends the base amount (Zone reduction applied first), or what
-- is left if that's less, and returns the touch power multiplier from stamina: 1 if paid in full, else
-- Config.Stamina.ExhaustedPowerMultiplier. Use for receive / set / spike / block / serve; dives use Spend.
-- R-037: `zoneT` (the judged / rewound touch time, default now) picks the Zone cost multiplier, like GetZoneMultipliers;
-- the spend itself (regen delay) is stamped now.
function PlayerStateService:SpendForTouch(player: Actor, baseAmount: number, zoneT: number?): number
	local state = states[player]
	if not state then
		return 1
	end
	local t = now()
	return Stamina.spendForTouch(state.stamina, baseAmount * costMultiplier(state, zoneT or t), t)
end

-- Extra continuous base cost per second, 0 to stop (sprint itself comes from ActionState). The Zone reduction is
-- applied every tick, so a Zone that starts or ends mid-drain takes effect immediately.
function PlayerStateService:SetDraining(player: Actor, basePerSecond: number)
	local state = states[player]
	if state then
		state.drainPerSecond = basePerSecond
	end
end

function PlayerStateService:SetRecharging(player: Actor, recharging: boolean)
	local state = states[player]
	if state then
		state.recharging = recharging
	end
end

-- T-015: last bump-stance flag the client reported (TouchService also checks the character is grounded).
function PlayerStateService:IsInBumpStance(player: Actor): boolean
	local state = states[player]
	return state ~= nil and state.bumpStance
end

-- T-023: last block-held flag the client reported (TouchService also checks airborne + net distance).
function PlayerStateService:IsBlocking(player: Actor): boolean
	local state = states[player]
	return state ~= nil and state.blocking
end

-- T-024: server time of the last accepted dive start (nil if none), whether that dive already received the ball and
-- (A-025) its horizontal unit direction.
-- R-251: TechniqueService registers its late-dive re-hold here (startDive calls it during a freeze).
function PlayerStateService:SetLateDiveHook(fn: (Actor, number) -> ())
	lateDiveHook = fn
end

function PlayerStateService:GetDive(player: Actor): (number?, boolean, Vector3?)
	local state = states[player]
	if not state then
		return nil, false, nil
	end
	return state.diveAt, state.diveTouched, state.diveDir
end

-- T-024: the current dive received the ball (one dive receive per dive).
function PlayerStateService:MarkDiveTouched(player: Actor)
	local state = states[player]
	if state then
		state.diveTouched = true
	end
end

-- True if this Humanoid state counts as standing on the ground.
function PlayerStateService:IsGroundedState(humanoidState: Enum.HumanoidStateType): boolean
	return GROUNDED_STATES[humanoidState] == true
end

function PlayerStateService:IsSprinting(player: Actor): boolean
	local state = states[player]
	return state ~= nil and state.sprinting
end

-- Action power multiplier: exhausted stamina x Zone power.
function PlayerStateService:GetPowerMultiplier(player: Actor): number
	local state = states[player]
	if not state then
		return 1
	end
	return Stamina.powerMultiplier(state.stamina) * Zone.multipliers(state.zone, now()).power
end

-- R-037: `t` = the judged (rewound) time of the touch, so the Zone edge matches the rest of the touch check; default now.
function PlayerStateService:GetZoneMultipliers(player: Actor, t: number?): Zone.Multipliers?
	local state = states[player]
	return if state then Zone.multipliers(state.zone, t or now()) else nil
end

-- T-098: whether this player's Zone is active at `t` (default now): the dive cost rule (DiveMath.canAfford) both bot
-- drivers share.
function PlayerStateService:IsZoneActive(player: Actor, t: number?): boolean
	local state = states[player]
	return state ~= nil and Zone.isActive(state.zone, t or now())
end

-- Call on every ball touch by this player (any kind).
function PlayerStateService:AddTouch(player: Actor)
	local state = states[player]
	if state then
		Zone.addTouch(state.zone, now())
	end
end

-- T-193: a human's receive error for the receive being accepted now: drawn from (seed, count) exactly as the client
-- predicted it (ReceiveSeed.errorDeg), then the count moves on (re-sent on the next send tick). Bots never call this.
function PlayerStateService:DrawReceiveError(player: Actor, maxError: number): number
	local state = states[player]
	if not state then
		return 0
	end
	return ReceiveSeed.draw(state.receive, maxError)
end

-- T-193: a new rally (BlockResolve.creditsReset): every player whose seed drew a receive gets a fresh one
-- (ReceiveSeed.newRally keeps an unused seed, so a re-seed can't race a receive). Sent on the next send tick.
function PlayerStateService:NewRallySeeds()
	for _, state in states do
		ReceiveSeed.newRally(state.receive, nextInteger)
	end
end

function PlayerStateService:ActivateZone(player: Actor): boolean
	local state = states[player]
	return state ~= nil and Zone.activate(state.zone, now())
end

-- T-082: a bot's ActionState message, delivered by BotService after its virtual latency (R-044). The same handler and
-- the same validation as a client's Net.ActionState.
function PlayerStateService:HandleActionState(player: Actor, payload: unknown)
	onActionState(player, payload)
end

-- T-082: a bot's take-off (airborne = true) or landing, standing in for the Humanoid StateChanged a player's
-- character gives (the jump's stamina is paid here with the pending jumpCharge, exactly as for a player).
function PlayerStateService:OnBotAirborne(player: Actor, airborne: boolean)
	local state = states[player]
	if state then
		if airborne then
			onHumanoidState(player, state, Enum.HumanoidStateType.Running, Enum.HumanoidStateType.Jumping)
		else
			onHumanoidState(player, state, Enum.HumanoidStateType.Freefall, Enum.HumanoidStateType.Landed)
		end
	end
end

-- Lifecycle ----------------------------------------------------------------------------------------

local function createDebugBridge()
	local folder = ServerStorage:FindFirstChild("NetDebug") or Instance.new("Folder")
	folder.Name = "NetDebug"
	folder.Parent = ServerStorage
	local fn = Instance.new("BindableFunction")
	fn.Name = "PlayerStateDebug"
	fn.OnInvoke = function(op: string, userId: number, arg: number?): any
		local player = Actors.byUserId(userId)
		assert(player, `PlayerStateDebug: no player / bot with UserId {userId}`)
		local state = states[player]
		if op == "spend" then
			return PlayerStateService:Spend(player, arg or 0)
		elseif op == "set" then
			assert(state, "PlayerStateDebug: no state")
			state.stamina.value = math.clamp(arg or 0, 0, state.stamina.config.Max)
			return true
		elseif op == "touch" then
			for _ = 1, arg or 1 do
				PlayerStateService:AddTouch(player)
			end
			return true
		elseif op == "activateZone" then
			return PlayerStateService:ActivateZone(player)
		elseif op == "get" then
			return if state then toPayload(state, now()) else nil
		end
		error(`PlayerStateDebug: unknown op {op}`)
	end
	fn.Parent = folder
end

function PlayerStateService:Init()
	remote = Net.PlayerState()
	rejectedRemote = Net.ActionRejected()
	Net.ActionState().OnServerEvent:Connect(onActionState)
end

function PlayerStateService:Start()
	Players.PlayerAdded:Connect(add)
	Players.PlayerRemoving:Connect(remove)
	Actors.BotAdded:Connect(add) -- T-082
	Actors.BotRemoving:Connect(remove)
	for _, player in Players:GetPlayers() do
		add(player)
	end
	RunService.Heartbeat:Connect(PerfProbe.wrap("PlayerStateService.step", step))

	if RunService:IsStudio() then
		createDebugBridge()
	end
end

return PlayerStateService
