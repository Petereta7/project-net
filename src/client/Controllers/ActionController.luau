--!strict
-- ActionController: charge meters; sends touch requests (ARCHITECTURE 3.3).
--
-- T-015 Receive (GDD 3.4): while bump stance (RMB) is held on the ground, holding PrimaryHit (LMB) charges 0 -> 1 over
-- Config.Receive.ChargeTime. On release, if the drawn ball (BallRenderer) touched the receive box this frame (T-021:
-- TouchMath.receiveSweepHit on the segment previous drawn position -> current, Zone hitbox multiplier from the last
-- PlayerState, no tolerance), it fires Net.TouchRequest { kind = "Receive", aim = camera LookVector, charge,
-- clientTime = GetServerTimeNow() } and shows a placeholder bump pose (both arms forward) for Config.Receive.PoseDuration.
-- T-021 input buffer: otherwise the release *arms* the receive for Config.Receive.BufferTime with the charge it had at
-- release; every frame while armed the same swept test runs and the request fires the moment the ball enters the box
-- (log "[NET] Receive buffered ..."). An arm that runs out is a whiff (log "[NET] Receive buffer expired ..."); losing
-- the stance / leaving the ground or starting a new charge drops it. Releasing the stance or leaving the ground
-- cancels a charge.
-- Net.TouchRejected ends the pose early and logs "[NET] Touch rejected <kind>: <reason>".
-- T-017: in the same frame as the request, the predicted receive (TouchMath.buildReceive on the drawn trajectory,
-- error 0, power guessed from the last PlayerState via TouchMath.predictTouchPower) goes to BallRenderer:Predict,
-- which draws it at once and reconciles with the server's answer.
-- T-018 Set (GDD 3.5): pressing SetForward (F) / SetBackward (R), on the ground or in the air, with the drawn ball inside
-- the set box (TouchMath.setSweepHit, swept, no tolerance) fires { kind = "Set", aim, charge = 1, clientTime, setBack },
-- predicts TouchMath.buildSet (no random error) and shows a placeholder pose (both hands above the head) for
-- Config.Set.PoseDuration. T-021: outside the hitbox the press is armed for Config.Set.BufferTime and fires the moment
-- the ball enters it (log "[NET] Set buffered ..."); nothing is sent if it never does.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Net = require(ReplicatedStorage.Shared.Net)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Types = require(ReplicatedStorage.Shared.Types)
local BallRenderer = require(script.Parent.BallRenderer)
local InputController = require(script.Parent.InputController)

-- Placeholder pose (visual only): shoulder joints rotated this far about their X axis -> arms point forward.
local POSE_SHOULDER_ANGLE = math.rad(90)
-- T-018 set pose: arms raised above the head.
local SET_POSE_SHOULDER_ANGLE = math.rad(170)
local SHOULDER_JOINTS = { "RightShoulder", "LeftShoulder" }

local ActionController = {}

local player = Players.LocalPlayer
local requestRemote: RemoteEvent

local zoneActive = false
local stamina: number = Config.Stamina.Max
local receiveCharging = false
local receiveChargeStart = 0
-- T-021 input buffer: a release / press waiting for the ball to enter the hitbox (os.clock times).
type ArmedReceive = { expires: number, releasedAt: number, charge: number }
type ArmedSet = { expires: number, pressedAt: number, back: boolean }
local armedReceive: ArmedReceive? = nil
local armedSet: ArmedSet? = nil
local lastStepClock = os.clock()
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

local function showPose(angle: number, duration: number)
	endPose()
	local character = player.Character
	if not character then
		return
	end
	for _, name in SHOULDER_JOINTS do
		local joint = character:FindFirstChild(name, true)
		local rotation = CFrame.Angles(angle, 0, 0)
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
	task.delay(duration, function()
		if poseToken == token then
			endPose()
		end
	end)
end

local function receiveCharge(): number
	return math.clamp((os.clock() - receiveChargeStart) / Config.Receive.ChargeTime, 0, 1)
end

local function hitboxMult(): number
	return if zoneActive then Config.Zone.HitboxMultiplier else 1
end

-- T-021: where along the drawn ball's move from the previous frame to this one (fraction 0..1) it first touched the
-- receive box, or nil if it didn't.
local function receiveBoxFraction(root: BasePart): number?
	local ballPos = BallRenderer:GetBallPosition()
	if not ballPos then
		return nil
	end
	local from = BallRenderer:GetPreviousBallPosition() or ballPos
	return TouchMath.receiveSweepFraction(from, ballPos, root.CFrame, hitboxMult(), 0)
end

-- R-007: where along the drawn ball's move from the previous frame to this one it first touched the waist-up set box.
local function setBoxFraction(root: BasePart): number?
	local ballPos = BallRenderer:GetBallPosition()
	if not ballPos then
		return nil
	end
	local from = BallRenderer:GetPreviousBallPosition() or ballPos
	return TouchMath.setSweepFraction(from, ballPos, root.CFrame, hitboxMult(), 0)
end

-- R-006: the server time the drawn ball entered the hitbox (interpolated between the previous and current frame by the
-- swept fraction). Sent as clientTime so a thin hitbox crossed between two frames is checked where it was crossed.
local function entryServerTime(fraction: number): number
	local fromTime, toTime = BallRenderer:GetBallTimes()
	if not fromTime or not toTime then
		return Workspace:GetServerTimeNow()
	end
	return TouchMath.entryTime(fromTime, toTime, fraction)
end

-- Send the receive request (the ball is known to be in the box), predict it, show the pose.
local function fireReceive(root: BasePart, charge: number, clientTime: number)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local payload: Types.TouchRequestPayload = {
		kind = "Receive",
		aim = camera.CFrame.LookVector,
		charge = charge,
		clientTime = clientTime,
	}
	requestRemote:FireServer(payload)
	local old = BallRenderer:GetTrajectory()
	if old and payload.clientTime > old.t0 then
		local power = TouchMath.predictTouchPower(stamina, Config.Stamina.ReceiveCost, zoneActive)
		local predicted =
			TouchMath.buildReceive(old, payload.clientTime, root.CFrame.LookVector, payload.aim, 0, power)
		BallRenderer:Predict(predicted, payload.clientTime, payload.kind)
	end
	showPose(POSE_SHOULDER_ANGLE, Config.Receive.PoseDuration)
end

-- Send the set request (the ball is known to be in the hitbox), predict it, show the pose.
local function fireSet(root: BasePart, back: boolean, clientTime: number)
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local payload: Types.TouchRequestPayload = {
		kind = "Set",
		aim = camera.CFrame.LookVector,
		charge = 1,
		clientTime = clientTime,
		setBack = back,
	}
	requestRemote:FireServer(payload)
	local old = BallRenderer:GetTrajectory()
	if old and payload.clientTime > old.t0 then
		local power = TouchMath.predictTouchPower(stamina, Config.Stamina.SetCost, zoneActive)
		local predicted =
			TouchMath.buildSet(old, payload.clientTime, root.CFrame.LookVector, payload.aim, back, power)
		BallRenderer:Predict(predicted, payload.clientTime, payload.kind)
	end
	showPose(SET_POSE_SHOULDER_ANGLE, Config.Set.PoseDuration)
end

local function releaseReceive()
	if not receiveCharging then
		return
	end
	receiveCharging = false
	local _, root = getHumanoid()
	if not root then
		return
	end
	local charge = receiveCharge()
	local fraction = receiveBoxFraction(root)
	if fraction then
		fireReceive(root, charge, entryServerTime(fraction))
		return
	end
	-- T-021: not in the box yet -> arm. A ball that has already passed never enters again, so that is still a whiff.
	local t = os.clock()
	armedReceive = { expires = t + Config.Receive.BufferTime, releasedAt = t, charge = charge }
end

-- T-018: F / R pressed. No charge. T-021: outside the hitbox the press is armed for Set.BufferTime.
local function trySet(back: boolean)
	local _, root = getHumanoid()
	if not root then
		return
	end
	local fraction = setBoxFraction(root)
	if fraction then
		armedSet = nil
		fireSet(root, back, entryServerTime(fraction))
		return
	end
	local t = os.clock()
	armedSet = { expires = t + Config.Set.BufferTime, pressedAt = t, back = back }
end

-- T-021: every frame, fire an armed receive / set the moment the ball enters its hitbox, or let it expire.
-- The receive entry time is interpolated inside the frame (previous step -> now, by the swept-hit fraction), so a ball
-- that entered before the arm expired still counts when the frame that shows it comes later (low frame rates).
local function stepBuffers()
	local t = os.clock()
	local frameStart = lastStepClock
	lastStepClock = t
	local r = armedReceive
	if r then
		local _, root = getHumanoid()
		local fraction = if root then receiveBoxFraction(root) else nil
		local from = math.max(frameStart, r.releasedAt)
		local enteredAt = if fraction then from + (t - from) * fraction else nil
		if not root or not inStance() then
			armedReceive = nil
		elseif enteredAt and enteredAt <= r.expires then
			armedReceive = nil
			print(
				string.format(
					"[NET] Receive buffered: ball entered %.3f s after release (fired at %.3f s)",
					enteredAt - r.releasedAt,
					t - r.releasedAt
				)
			)
			fireReceive(root, r.charge, entryServerTime(fraction :: number))
		elseif t > r.expires then
			armedReceive = nil
			print(string.format("[NET] Receive buffer expired after %.3f s (whiff)", t - r.releasedAt))
		end
	end
	local s = armedSet
	if s then
		local _, root = getHumanoid()
		if not root or t > s.expires then
			armedSet = nil
		else
			local fraction = setBoxFraction(root)
			if fraction then
				armedSet = nil
				print(string.format("[NET] Set buffered: fired %.3f s after press", t - s.pressedAt))
				fireSet(root, s.back, entryServerTime(fraction))
			end
		end
	end
end

-- T-021: is a receive release armed right now (HitboxVisualizer pulses the receive box while it is)?
function ActionController:IsReceiveArmed(): boolean
	return armedReceive ~= nil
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
					armedReceive = nil -- a new charge replaces an armed release
					receiveCharging = true
					receiveChargeStart = os.clock()
				end
			elseif inStance() then
				releaseReceive()
			else
				receiveCharging = false
			end
		elseif (action == "SetForward" or action == "SetBackward") and isDown then
			trySet(action == "SetBackward")
		elseif action == "BumpStance" and not isDown then
			receiveCharging = false -- stance dropped mid-charge
		end
	end)

	RunService.RenderStepped:Connect(stepBuffers)

	player.CharacterAdded:Connect(function()
		receiveCharging = false
		armedReceive = nil
		armedSet = nil
		table.clear(posedJoints)
	end)
end

return ActionController
