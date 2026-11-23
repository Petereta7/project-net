--!strict
-- CharacterController (T-009): walk / sprint / bump-stance speed, charged jump, recharge (GDD 3.2 / 3.3).
--
-- Reads actions only through InputController. Stamina is server-authoritative (PlayerStateService); this
-- controller uses the last Net.PlayerState payload to decide whether sprinting / jump-charging is allowed and tells
-- the server what it is doing via Net.ActionState { sprinting, recharging, bumpStance, blocking, jumpCharge? }, sent
-- only on change (bumpStance = bump stance held on the ground, T-015; TouchService needs it for a Receive. blocking =
-- ActionController:IsBlockHeld(), T-023; TouchService needs it for a Block).
--
--   * Speed: Walk, Sprint (Sprint held + moving + stamina > 0), Walk x BumpStanceSpeedMultiplier (bump stance held
--     on the ground; overrides sprint), 0 while recharging.
--   * Sprint lock: when the server reports stamina 0 and sprinting false, sprint stays off until Sprint is re-pressed.
--   * Charged jump: the Humanoid's Jumping state is disabled, so pressing Jump never jumps instantly. Holding Jump on
--     the ground charges 0 -> 1 over Config.Jump.ChargeTime; on release JumpHeight = lerp(Min, Max, charge), the
--     state is enabled for this one jump, and the Humanoid is put into Jumping. The charge is capped at what the
--     reported stamina affords (T-012; 0 at 0 stamina).
--   * Recharge (held, on the ground): WalkSpeed 0, no jump, any jump charge is cancelled.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local Stamina = require(ReplicatedStorage.Shared.Stamina)
local Types = require(ReplicatedStorage.Shared.Types)
local ActionController = require(script.Parent.ActionController)
local InputController = require(script.Parent.InputController)

local CharacterController = {}

local player = Players.LocalPlayer
local actionRemote: RemoteEvent
local humanoid: Humanoid? = nil

local serverStamina = Config.Stamina.Max
local serverZoneActive = false
local sprintLocked = false
local sentSprinting = false
local sentRecharging = false
local sentStance = false
local sentBlocking = false

local charging = false
local chargeStart = 0

local function isGrounded(h: Humanoid): boolean
	return h.FloorMaterial ~= Enum.Material.Air
end

local function send(sprinting: boolean, recharging: boolean, stance: boolean, jumpCharge: number?)
	sentSprinting = sprinting
	sentRecharging = recharging
	sentStance = stance
	sentBlocking = ActionController:IsBlockHeld()
	local payload: Types.ActionStatePayload = {
		sprinting = sprinting,
		recharging = recharging,
		bumpStance = stance,
		blocking = sentBlocking,
		jumpCharge = jumpCharge,
	}
	actionRemote:FireServer(payload)
end

local function currentCharge(): number
	-- T-012: the charge is capped at what the last reported stamina affords (0 at 0 stamina, GDD 3.2); the server
	-- applies the same cap when it charges the jump.
	local mult = if serverZoneActive then Config.Zone.StaminaCostMultiplier else 1
	local affordable = Stamina.affordableJumpCharge(serverStamina / mult)
	return math.min(math.clamp((os.clock() - chargeStart) / Config.Jump.ChargeTime, 0, 1), affordable)
end

local function releaseJump()
	local h = humanoid
	if not charging or not h then
		charging = false
		return
	end
	charging = false
	if not isGrounded(h) or InputController:IsDown("Recharge") then
		return
	end
	local charge = currentCharge()
	send(sentSprinting, sentRecharging, sentStance, charge)
	h.UseJumpPower = false
	h.JumpHeight = Config.Jump.MinHeight + (Config.Jump.MaxHeight - Config.Jump.MinHeight) * charge
	h:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
	h:ChangeState(Enum.HumanoidStateType.Jumping)
end

local function update()
	local h = humanoid
	if not h or h.Health <= 0 then
		return
	end
	local grounded = isGrounded(h)
	local recharging = InputController:IsDown("Recharge") and grounded
	local stance = InputController:IsDown("BumpStance") and grounded
	local moving = h.MoveDirection.Magnitude > 0
	local sprinting = InputController:IsDown("Sprint")
		and moving
		and not sprintLocked
		and serverStamina > 0
		and not recharging
		and not stance

	if recharging then
		h.WalkSpeed = 0
		charging = false
	elseif stance then
		h.WalkSpeed = Config.Movement.WalkSpeed * Config.Movement.BumpStanceSpeedMultiplier
	elseif sprinting then
		h.WalkSpeed = Config.Movement.SprintSpeed
	else
		h.WalkSpeed = Config.Movement.WalkSpeed
	end
	if charging and not grounded then
		charging = false -- walked off a ledge mid-charge
	end

	if
		sprinting ~= sentSprinting
		or recharging ~= sentRecharging
		or stance ~= sentStance
		or ActionController:IsBlockHeld() ~= sentBlocking
	then
		send(sprinting, recharging, stance, nil)
	end
end

local function onCharacter(character: Model)
	humanoid = nil
	charging = false
	local h = character:WaitForChild("Humanoid", 10)
	if not h or not h:IsA("Humanoid") then
		return
	end
	h.UseJumpPower = false
	h.JumpHeight = Config.Jump.MinHeight
	h:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	h.StateChanged:Connect(function(_old: Enum.HumanoidStateType, new: Enum.HumanoidStateType)
		if new ~= Enum.HumanoidStateType.Jumping then
			h:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
		end
	end)
	humanoid = h
end

local function onPlayerState(payload: Types.PlayerStatePayload)
	serverStamina = payload.stamina
	serverZoneActive = payload.zoneActive
	if serverStamina <= 0 and not payload.sprinting then
		sprintLocked = true
	end
end

function CharacterController:Init()
	actionRemote = Net.ActionState()
end

function CharacterController:Start()
	Net.PlayerState().OnClientEvent:Connect(onPlayerState)

	InputController.Changed:Connect(function(action, isDown)
		if action == "Jump" then
			local h = humanoid
			if isDown then
				if h and isGrounded(h) and not InputController:IsDown("Recharge") then
					charging = true
					chargeStart = os.clock()
				end
			else
				releaseJump()
			end
		elseif action == "Sprint" and not isDown then
			sprintLocked = false
		end
	end)

	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
	RunService.Heartbeat:Connect(update)
end

return CharacterController
