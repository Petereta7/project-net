--!strict
-- ActionController: charge meters; sends touch requests (ARCHITECTURE 3.3).
--
-- T-015 Receive (GDD 3.4): while bump stance (RMB) is held on the ground, holding PrimaryHit (LMB) charges 0 -> 1 over
-- Config.Receive.ChargeTime. On release, if the ball this client draws (BallRenderer) is inside the receive hitbox
-- (TouchMath.inReceiveHitbox, Zone hitbox multiplier from the last PlayerState, no tolerance), it fires
-- Net.TouchRequest { kind = "Receive", aim = camera LookVector, charge, clientTime = GetServerTimeNow() } and shows a
-- placeholder bump pose (both arms forward) for Config.Receive.PoseDuration. Otherwise the charge is simply lost
-- (no request). Releasing the stance or leaving the ground cancels a charge.
-- Net.TouchRejected ends the pose early and logs "[NET] Touch rejected <kind>: <reason>".
-- T-017: in the same frame as the request, the predicted receive (TouchMath.buildReceive on the drawn trajectory,
-- error 0, power guessed from the last PlayerState via TouchMath.predictTouchPower) goes to BallRenderer:Predict,
-- which draws it at once and reconciles with the server's answer.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Types = require(ReplicatedStorage.Shared.Types)
local BallRenderer = require(script.Parent.BallRenderer)
local InputController = require(script.Parent.InputController)

-- Placeholder pose (visual only): shoulder joints rotated this far about their X axis -> arms point forward.
local POSE_SHOULDER_ANGLE = math.rad(90)
local SHOULDER_JOINTS = { "RightShoulder", "LeftShoulder" }

local ActionController = {}

local player = Players.LocalPlayer
local requestRemote: RemoteEvent

local zoneActive = false
local stamina: number = Config.Stamina.Max
local receiveCharging = false
local receiveChargeStart = 0
local poseToken = 0
-- Posed frames -> original CFrame while the pose is shown: a Motor6D's C0, or for avatars whose joints are
-- AnimationConstraints (physics-based rigs) the joint's Attachment0 (its CFrame plays the role of C0).
local posedJoints: { [Instance]: CFrame } = {}

local function getHumanoid(): (Humanoid?, BasePart?)
	local character = player.Character
	if not character then
		return nil, nil
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or not root or not root:IsA("BasePart") or humanoid.Health <= 0 then
		return nil, nil
	end
	return humanoid, root
end

local function inStance(): boolean
	local humanoid = getHumanoid()
	return humanoid ~= nil
		and InputController:IsDown("BumpStance")
		and humanoid.FloorMaterial ~= Enum.Material.Air
end

local function endPose()
	for frame, original in posedJoints do
		if frame.Parent then
			if frame:IsA("Motor6D") then
				frame.C0 = original
			elseif frame:IsA("Attachment") then
				frame.CFrame = original
			end
		end
	end
	table.clear(posedJoints)
end

local function showPose()
	endPose()
	local character = player.Character
	if not character then
		return
	end
	for _, name in SHOULDER_JOINTS do
		local joint = character:FindFirstChild(name, true)
		local rotation = CFrame.Angles(POSE_SHOULDER_ANGLE, 0, 0)
		if joint and joint:IsA("Motor6D") then
			posedJoints[joint] = joint.C0
			joint.C0 = joint.C0 * rotation
		elseif joint and joint:IsA("AnimationConstraint") and joint.Attachment0 then
			local attachment = joint.Attachment0 :: Attachment
			posedJoints[attachment] = attachment.CFrame
			attachment.CFrame = attachment.CFrame * rotation
		end
	end
	poseToken += 1
	local token = poseToken
	task.delay(Config.Receive.PoseDuration, function()
		if poseToken == token then
			endPose()
		end
	end)
end

local function receiveCharge(): number
	return math.clamp((os.clock() - receiveChargeStart) / Config.Receive.ChargeTime, 0, 1)
end

local function releaseReceive()
	if not receiveCharging then
		return
	end
	receiveCharging = false
	local _, root = getHumanoid()
	local ballPos = BallRenderer:GetBallPosition()
	local camera = Workspace.CurrentCamera
	if not root or not ballPos or not camera then
		return
	end
	local hitboxMult = if zoneActive then Config.Zone.HitboxMultiplier else 1
	if not TouchMath.inReceiveHitbox(ballPos, root.Position, root.CFrame.LookVector, hitboxMult, 0) then
		return -- whiff: charge lost, nothing sent
	end
	local payload: Types.TouchRequestPayload = {
		kind = "Receive",
		aim = camera.CFrame.LookVector,
		charge = receiveCharge(),
		clientTime = Workspace:GetServerTimeNow(),
	}
	requestRemote:FireServer(payload)
	local old = BallRenderer:GetTrajectory()
	if old and payload.clientTime > old.t0 then
		local power = TouchMath.predictTouchPower(stamina, Config.Stamina.ReceiveCost, zoneActive)
		local predicted =
			TouchMath.buildReceive(old, payload.clientTime, root.CFrame.LookVector, payload.aim, 0, power)
		BallRenderer:Predict(predicted, payload.clientTime, payload.kind)
	end
	showPose()
end

local function onRejected(payload: Types.TouchRejectedPayload)
	poseToken += 1
	endPose()
	print(`[NET] Touch rejected {payload.kind}: {payload.reason}`)
end

function ActionController:Init()
	requestRemote = Net.TouchRequest()
end

function ActionController:Start()
	Net.TouchRejected().OnClientEvent:Connect(onRejected)
	Net.PlayerState().OnClientEvent:Connect(function(payload: Types.PlayerStatePayload)
		zoneActive = payload.zoneActive
		stamina = payload.stamina
	end)

	InputController.Changed:Connect(function(action, isDown)
		if action == "PrimaryHit" then
			if isDown then
				if inStance() then
					receiveCharging = true
					receiveChargeStart = os.clock()
				end
			elseif inStance() then
				releaseReceive()
			else
				receiveCharging = false
			end
		elseif action == "BumpStance" and not isDown then
			receiveCharging = false -- stance dropped mid-charge
		end
	end)

	player.CharacterAdded:Connect(function()
		receiveCharging = false
		table.clear(posedJoints)
	end)
end

return ActionController
