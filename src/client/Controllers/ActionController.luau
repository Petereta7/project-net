--!strict
-- ActionController: charge meters; sends touch requests (ARCHITECTURE 3.3).
--
-- T-015 Receive (GDD 3.4): while bump stance (RMB) is held on the ground, holding PrimaryHit (LMB) charges 0 -> 1 over
-- Config.Receive.ChargeTime. On release, if the drawn ball (BallRenderer) touched the receive box this frame (T-021:
-- TouchMath.receiveSweepHit on the segment previous drawn position -> current, Zone hitbox multiplier from the last
-- PlayerState, no tolerance), it fires Net.TouchRequest { kind = "Receive", aim = CameraController:GetAim(), charge,
-- clientTime = GetServerTimeNow() } and fires PoseEvent "Receive" (T-044: BodyAnimator plays the pass).
-- T-021 input buffer: otherwise the release *arms* the receive for Config.Receive.BufferTime with the charge it had at
-- release; every frame while armed the same swept test runs and the request fires the moment the ball enters the box
-- (log "[NET] Receive buffered ..."). An arm that runs out is a whiff (log "[NET] Receive buffer expired ..."); losing
-- the stance / leaving the ground or starting a new charge drops it. Releasing the stance or leaving the ground
-- cancels a charge.
-- Net.TouchRejected logs "[NET] Touch rejected <kind>: <reason>".
-- T-017: in the same frame as the request, the predicted receive (TouchMath.buildReceive on the drawn trajectory,
-- the sent charge (T-033: scales the distance), error 0, power guessed from the last PlayerState via
-- TouchMath.predictTouchPower) goes to BallRenderer:Predict,
-- which draws it at once and reconciles with the server's answer.
-- T-018 Set (GDD 3.5): pressing SetForward (F) / SetBackward (R), on the ground or in the air, with the drawn ball inside
-- the set box (TouchMath.setSweepHit, swept, no tolerance) fires { kind = "Set", aim, charge = 1, clientTime, setBack },
-- predicts TouchMath.buildSet (no random error) and fires PoseEvent "Set" / "BackSet". T-021: outside the hitbox the press is armed for Config.Set.BufferTime and fires the moment
-- the ball enters it (log "[NET] Set buffered ..."); nothing is sent if it never does.
-- T-019 Spike (GDD 3.6): in the air (not in bump stance), pressing PrimaryHit (LMB) starts a charge 0 -> 1 over
-- Config.Spike.ChargeTime (GetCharge; BodyAnimator shows the cocking). T-052: LMB pressed on the ground (not in bump
-- stance, no receive charge) charges nothing and shows nothing, but if it is still held when our charged jump takes off
-- (CharacterController calls OnTakeoff from releaseJump) the charge starts at that take-off's os.clock; the floor only
-- cancels it once the character has been airborne or after Spike.TakeoffGrace (TouchMath.spikeLandingCancels). A
-- walk-off / fall never starts one. Pressing
-- BumpStance (RMB) during the charge turns it into a Feint. Landing cancels the charge. On release PoseEvent "Spike" / "Feint"
-- fires (the swing); if the drawn ball is in the spike sphere (TouchMath.spikeSweepFraction, swept, no
-- tolerance) it fires { kind = "Spike" | "Feint", aim = CameraController:GetAim(), charge, clientTime = entry time, root =
-- HumanoidRootPart CFrame } and
-- predicts TouchMath.buildSpike / buildFeint. Otherwise the release is armed for Config.Spike.BufferTime (log
-- "[NET] Spike buffered ..."); running out or landing first is a whiff (log "[NET] Spike whiff ..."), nothing is sent.
-- A-020: Receive and Set requests carry `root = HumanoidRootPart CFrame` too (the server's copy of the character lags).
-- T-023 Block (GDD 3.7, §2): an RMB press while no spike charge is running sets the block-held flag (IsBlockHeld, sent to
-- the server in Net.ActionState.blocking by CharacterController) until RMB is released; an RMB press during a charge is
-- a feint and never a block (RMB must be released and pressed again). The block box (TouchMath.blockBox) is active while
-- held, airborne and within Block.MaxNetDistance of the net (TouchMath.blockActive; BodyAnimator shows the block
-- pose while it is). Every frame while active the drawn ball is swept against it; when the ball *enters*
-- it (fires once per entry) moving into our court (TouchMath.blockIncoming) the client sends { kind = "Block", aim =
-- horizontal facing, charge = 1, clientTime = entry time, root } and predicts TouchMath.buildBlock with the drawn
-- path's kind (an incoming Spike caught in the top band is a wipe). Feint predictions clear other players' active
-- block boxes (Player attribute "NetBlocking" + their drawn character), like the server.
-- T-024 Dive (GDD 3.8): CharacterController starts the dive (Q, lunge, recovery) and calls StartDive(diveAt, dir). From
-- then until the recovery ends (DiveMath.busy) every other touch input is ignored and any charge / armed release is
-- dropped (BodyAnimator shows the dive). While the dive's hit window
-- is open (DiveMath.inHitWindow: lunge + Dive.HitWindowAfter) the drawn ball is swept against the dive box
-- (TouchMath.diveBox); the first entry (once per dive) sends { kind = "Dive", aim = dive direction, charge = 1,
-- clientTime = entry time, root } and predicts TouchMath.buildDive (pop to our own mid-court).
-- T-029 touch readout data (no UI here): every request fired emits ActionController.TouchReport { outcome = "request",
-- kind, charge, power (local prediction's power, 1 if none), timing (s the ball entered the hitbox after the release
-- for a buffered fire, nil if it was inside at the release / automatic block & dive), clientTime }. A receive / set /
-- spike buffer that runs out (or a spike that lands first) emits { outcome = "whiff", kind, late }: `late` = s between
-- the last frame the drawn ball's sweep touched that hitbox and the release, if within Debug.ReadoutLateWindow.
-- T-048 Serve (GDD 3.10): while our character holds the serve ball (attribute NetServeHold) and is on the ground, an
-- LMB press fires Net.ServeToss { kind = "Floater" } (the server tosses). While our own Toss is the drawn ball
-- (BallRenderer kind "Toss", toucher = us) an LMB press on the ground is the hit: if the drawn ball is in the serve
-- sphere (TouchMath.serveSweepFraction, swept, no tolerance) it fires { kind = "Serve", aim = CameraController:GetAim(),
-- charge = 1, clientTime = entry time, root } and predicts TouchMath.buildServe (side from where the toss started,
-- power = Zone power; no stamina); otherwise the press is armed for Serve.BufferTime (log "[NET] Serve buffered ...",
-- a press that runs out is a whiff). These presses never start a receive / spike / take-off charge.
-- T-049 jump serve: while holding the serve ball on the ground, an RMB press fires Net.ServeToss { kind = "Jump" }
-- instead of the stance / block (the press sets neither; IsTossRmbHeld is true until RMB is released, so that held
-- RMB is not a bump stance here or in CharacterController either). The server's JumpToss (trajectory kind "JumpToss") is hit
-- with the normal spike: LMB held from the ground charges at our take-off (T-052) or LMB in the air, and the swept
-- spike sphere test; the server judges the foot fault. A JumpToss is not "our toss" for the floater LMB path.
-- T-044: the old placeholder joint rotations are gone; PoseEvent(name) tells BodyAnimator to play a one-shot on the
-- local character at once ("Receive", "Set", "BackSet", "Spike", "Feint"; T-070 "ServeToss" / "JumpServeToss" when a
-- toss is sent, "Serve" when the floater hit is fired); holds are read through GetCharge,
-- IsSetArmed, IsBlockActive and IsDiving (CharacterController:GetNetPose).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local Court = require(ReplicatedStorage.Shared.Court)
local DiveMath = require(ReplicatedStorage.Shared.DiveMath)
local Net = require(ReplicatedStorage.Shared.Net)
local Signal = require(ReplicatedStorage.Shared.Signal)
local TouchReadout = require(ReplicatedStorage.Shared.TouchReadout)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local BallRenderer = require(script.Parent.BallRenderer)
local CameraController = require(script.Parent.CameraController)
local InputController = require(script.Parent.InputController)

local ActionController = {}

-- T-029: one report per fired request or whiff (TouchReadoutController shows them).
export type TouchReport = {
	outcome: "request" | "whiff",
	kind: string,
	charge: number,
	power: number,
	timing: number?,
	clientTime: number?,
	late: number?,
}
ActionController.TouchReport = Signal.new() :: Signal.Signal<TouchReport>
-- T-044: a local one-shot animation to play now (BodyAnimator).
ActionController.PoseEvent = Signal.new() :: Signal.Signal<string>

local function reportRequest(kind: string, charge: number, power: number, timing: number?, clientTime: number)
	ActionController.TouchReport:Fire({
		outcome = "request",
		kind = kind,
		charge = charge,
		power = power,
		timing = timing,
		clientTime = clientTime,
	})
end

-- T-029: os.clock of the last frame the drawn ball's sweep touched each hitbox ("Receive", "Set", "Spike", "Serve").
local lastInside: { [string]: number } = {}

local function reportWhiff(kind: string, box: string, releasedAt: number)
	ActionController.TouchReport:Fire({
		outcome = "whiff",
		kind = kind,
		charge = 0,
		power = 0,
		late = TouchReadout.lateBy(lastInside[box], releasedAt, Config.Debug.ReadoutLateWindow),
	})
end

local player = Players.LocalPlayer
local requestRemote: RemoteEvent

local zoneActive = false
local stamina: number = Config.Stamina.Max
local receiveCharging = false
local receiveChargeStart = 0
-- T-021 input buffer: a release / press waiting for the ball to enter the hitbox (os.clock times).
type ArmedReceive = { expires: number, releasedAt: number, charge: number }
type ArmedSet = { expires: number, pressedAt: number, back: boolean }
type ArmedSpike = { expires: number, releasedAt: number, charge: number, feint: boolean }
type ArmedServe = { expires: number, pressedAt: number }
local armedReceive: ArmedReceive? = nil
local armedSet: ArmedSet? = nil
local armedSpike: ArmedSpike? = nil
local armedServe: ArmedServe? = nil -- T-048
local tossRemote: RemoteEvent
-- T-019 spike charge (os.clock start) and whether RMB turned it into a feint.
local spikeCharging = false
local spikeChargeStart = 0
local spikeFeint = false
-- T-052: LMB went down on the ground and is still held; it was used by a ground action (bump stance / receive charge).
local lmbHeldFromGround = false
local lmbConsumed = false
-- T-052: os.clock of the take-off that started the running charge / armed release (nil = started in the air), and
-- whether the character has been airborne since.
local spikeTakeoffAt: number? = nil
local spikeBeenAirborne = true
-- R-029: os.clock of our last own jump release (OnTakeoff; nil = none / landed since) and whether the character has
-- been airborne since it (airborne then back on the floor = landed -> cleared in stepBuffers).
local jumpReleasedAt: number? = nil
local jumpBeenAirborne = false
-- T-023 block: RMB held with block intent; the ball is inside the box since the last entry (fire once per entry).
local blockHeld = false
local blockLatched = false
-- T-024 dive: server-time start of the local dive (nil = none yet), its direction, and whether it already fired.
local diveAt: number? = nil
local diveDir = Vector3.xAxis
local diveFired = false
local lastStepClock = os.clock()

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

local function airborne(): boolean
	local humanoid = getHumanoid()
	return humanoid ~= nil and humanoid.FloorMaterial == Enum.Material.Air
end

local tossRmbHeld = false -- T-049: RMB pressed for a jump toss, still held (not a stance)

local function inStance(): boolean
	local humanoid = getHumanoid()
	return humanoid ~= nil
		and not tossRmbHeld
		and InputController:IsDown("BumpStance")
		and humanoid.FloorMaterial ~= Enum.Material.Air
end

local function receiveCharge(): number
	return math.clamp((os.clock() - receiveChargeStart) / Tune.get("Receive.ChargeTime"), 0, 1)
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

-- T-019: where along the drawn ball's move from the previous frame to this one it first entered the spike sphere.
local function spikeFraction(root: BasePart): number?
	local ballPos = BallRenderer:GetBallPosition()
	if not ballPos then
		return nil
	end
	local from = BallRenderer:GetPreviousBallPosition() or ballPos
	return TouchMath.spikeSweepFraction(from, ballPos, root.CFrame, hitboxMult(), 0)
end

-- T-048: where along the drawn ball's move from the previous frame to this one it first entered the serve sphere.
local function serveFraction(root: BasePart): number?
	local ballPos = BallRenderer:GetBallPosition()
	if not ballPos then
		return nil
	end
	local from = BallRenderer:GetPreviousBallPosition() or ballPos
	return TouchMath.serveSweepFraction(from, ballPos, root.CFrame, hitboxMult(), 0)
end

-- T-048: does our character hold the serve ball?
local function holdingServe(): boolean
	local character = player.Character
	return character ~= nil and character:GetAttribute("NetServeHold") == true
end

-- T-048: is the drawn ball our own toss, still in the air?
local function ownTossLive(): boolean
	return BallRenderer:GetTrajectoryKind() == "Toss"
		and BallRenderer:GetToucher() == player.UserId
		and BallRenderer:GetBallPosition() ~= nil
end

-- R-006: the server time the drawn ball entered the hitbox (interpolated between the previous and current frame by the
-- swept fraction), clamped to when the drawn path started (R-008). Sent as clientTime so a thin hitbox crossed
-- between two frames is checked where it was crossed.
local function entryServerTime(fraction: number): number
	local fromTime, toTime = BallRenderer:GetBallTimes()
	if not fromTime or not toTime then
		return Workspace:GetServerTimeNow()
	end
	-- R-008: never before the drawn path started (the previous frame may have been on the old path).
	return TouchMath.clampEntryTime(
		TouchMath.entryTime(fromTime, toTime, fraction),
		BallRenderer:GetDrawnStartTime()
	)
end

-- T-027: os.clock of the last touch this client sent while exhausted (HUD flash), nil = none yet.
local lastWeakTouchAt: number? = nil

-- T-027: note a touch costing `baseCost` as weak if the last PlayerState says it can't be paid in full.
local function noteWeakTouch(baseCost: number)
	if TouchMath.touchExhausted(stamina, baseCost, zoneActive) then
		lastWeakTouchAt = os.clock()
	end
end

-- Send the receive request (the ball is known to be in the box), predict it, play the pass.
local function fireReceive(root: BasePart, charge: number, clientTime: number, timing: number?)
	local payload: Types.TouchRequestPayload = {
		kind = "Receive",
		aim = CameraController:GetAim(), -- T-039: cursor ray when shift lock is off
		charge = charge,
		clientTime = clientTime,
		root = root.CFrame,
	}
	requestRemote:FireServer(payload)
	noteWeakTouch(Config.Stamina.ReceiveCost)
	local power = TouchMath.predictTouchPower(stamina, Config.Stamina.ReceiveCost, zoneActive)
	reportRequest(payload.kind, charge, power, timing, clientTime)
	local old = BallRenderer:GetTrajectory()
	if old and payload.clientTime > old.t0 then
		local predicted = TouchMath.buildReceive(
			old,
			payload.clientTime,
			root.CFrame.LookVector,
			payload.aim,
			charge,
			0,
			power
		)
		BallRenderer:Predict(predicted, payload.clientTime, payload.kind)
	end
	ActionController.PoseEvent:Fire("Receive")
end

-- Send the set request (the ball is known to be in the hitbox), predict it, play the set.
local function fireSet(root: BasePart, back: boolean, clientTime: number, timing: number?)
	local payload: Types.TouchRequestPayload = {
		kind = "Set",
		aim = CameraController:GetAim(), -- T-039: cursor ray when shift lock is off
		charge = 1,
		clientTime = clientTime,
		setBack = back,
		root = root.CFrame,
	}
	requestRemote:FireServer(payload)
	noteWeakTouch(Config.Stamina.SetCost)
	local power = TouchMath.predictTouchPower(stamina, Config.Stamina.SetCost, zoneActive)
	reportRequest(payload.kind, 1, power, timing, clientTime)
	local old = BallRenderer:GetTrajectory()
	if old and payload.clientTime > old.t0 then
		local predicted =
			TouchMath.buildSet(old, payload.clientTime, root.CFrame.LookVector, payload.aim, back, power)
		BallRenderer:Predict(predicted, payload.clientTime, payload.kind)
	end
	ActionController.PoseEvent:Fire(if back then "BackSet" else "Set")
end

-- T-048: send the serve hit (the toss is known to be in the sphere) and predict it.
local function fireServe(root: BasePart, clientTime: number, timing: number?)
	local payload: Types.TouchRequestPayload = {
		kind = "Serve",
		aim = CameraController:GetAim(),
		charge = 1,
		clientTime = clientTime,
		root = root.CFrame,
	}
	requestRemote:FireServer(payload)
	ActionController.PoseEvent:Fire("Serve") -- T-070: the floater punch
	local power = if zoneActive then Config.Zone.PowerMultiplier else 1
	reportRequest(payload.kind, 1, power, timing, clientTime)
	local old = BallRenderer:GetTrajectory()
	if old and clientTime > old.t0 then
		local side = if Court.sideOf(old.p0) == "A" then -1 else 1
		local predicted =
			TouchMath.buildServe(old, clientTime, root.CFrame.LookVector, payload.aim, side, power)
		BallRenderer:Predict(predicted, clientTime, payload.kind)
	end
end

-- T-048: LMB on the ground during our own toss: hit now, or arm for Serve.BufferTime.
local function tryServe()
	local _, root = getHumanoid()
	if not root then
		return
	end
	local fraction = serveFraction(root)
	if fraction then
		armedServe = nil
		fireServe(root, entryServerTime(fraction))
		return
	end
	local t = os.clock()
	armedServe = { expires = t + Tune.get("Serve.BufferTime"), pressedAt = t }
end

-- T-048: every frame, fire an armed serve the moment the toss enters the sphere, or let it expire (whiff).
local function stepServe(t: number, frameStart: number)
	local a = armedServe
	if not a then
		return
	end
	local _, root = getHumanoid()
	if not root or not ownTossLive() then
		armedServe = nil
		return
	end
	local fraction = serveFraction(root)
	local from = math.max(frameStart, a.pressedAt)
	local enteredAt = if fraction then from + (t - from) * fraction else nil
	if enteredAt and enteredAt <= a.expires then
		armedServe = nil
		print(
			string.format(
				"[NET] Serve buffered: ball entered %.3f s after the press",
				enteredAt - a.pressedAt
			)
		)
		fireServe(root, entryServerTime(fraction :: number), enteredAt - a.pressedAt)
	elseif t > a.expires then
		armedServe = nil
		print(
			string.format(
				"[NET] Serve whiff: ball not in the hit sphere %.3f s after the press",
				t - a.pressedAt
			)
		)
		reportWhiff("Serve", "Serve", a.pressedAt)
	end
end

-- T-023: block box tops of other players whose block is active as drawn on this client (server flag "NetBlocking",
-- their character airborne and in net range) on the other side of the net from `hitterRoot`. Zone multiplier 1 (theirs
-- is not replicated); the server's answer corrects any difference.
local function predictedBlockerTops(hitterRoot: CFrame): { number }
	local tops = {}
	local hitterSide = TouchMath.blockerSide(hitterRoot)
	for _, other in Players:GetPlayers() do
		local character = other.Character
		if other ~= player and other:GetAttribute("NetBlocking") == true and character then
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			local root = character:FindFirstChild("HumanoidRootPart")
			if
				humanoid
				and root
				and root:IsA("BasePart")
				and TouchMath.blockActive(true, humanoid.FloorMaterial == Enum.Material.Air, root.Position)
				and TouchMath.blockerSide(root.CFrame) ~= hitterSide
			then
				table.insert(tops, TouchMath.blockTopY(root.CFrame, 1))
			end
		end
	end
	return tops
end

-- T-019: send the spike / feint request (the ball is known to be in the sphere) and predict it. The swing already
-- started at release.
local function fireSpike(root: BasePart, charge: number, feint: boolean, clientTime: number, timing: number?)
	local payload: Types.TouchRequestPayload = {
		kind = if feint then "Feint" else "Spike",
		aim = CameraController:GetAim(), -- T-039: cursor ray when shift lock is off
		charge = charge,
		clientTime = clientTime,
		root = root.CFrame,
	}
	requestRemote:FireServer(payload)
	if not feint then
		noteWeakTouch(Config.Stamina.SpikeCost) -- a feint's power is fixed (no exhaustion penalty)
	end
	local spikePower = TouchMath.predictTouchPower(stamina, Config.Stamina.SpikeCost, zoneActive)
	reportRequest(payload.kind, charge, if feint then 1 else spikePower, timing, clientTime)
	local old = BallRenderer:GetTrajectory()
	if old and payload.clientTime > old.t0 then
		local predicted = if feint
			then TouchMath.buildFeint(
				old,
				payload.clientTime,
				root.CFrame.LookVector,
				payload.aim,
				predictedBlockerTops(root.CFrame)
			)
			else TouchMath.buildSpike(old, payload.clientTime, payload.aim, charge, spikePower)
		BallRenderer:Predict(predicted, payload.clientTime, payload.kind)
	end
end

-- T-023: send the block request (the ball just entered the active block box) and predict it.
local function fireBlock(root: BasePart, clientTime: number)
	local payload: Types.TouchRequestPayload = {
		kind = "Block",
		aim = TouchMath.flatUnit(root.CFrame.LookVector) or Vector3.xAxis,
		charge = 1,
		clientTime = clientTime,
		root = root.CFrame,
	}
	requestRemote:FireServer(payload)
	ActionController.PoseEvent:Fire("BlockPress") -- T-045 §10.6 contact press
	noteWeakTouch(Config.Stamina.BlockCost)
	local power = TouchMath.predictTouchPower(stamina, Config.Stamina.BlockCost, zoneActive)
	reportRequest(payload.kind, 1, power, nil, clientTime)
	local old = BallRenderer:GetTrajectory()
	if old and clientTime > old.t0 then
		local predicted = TouchMath.buildBlock(
			old,
			clientTime,
			root.CFrame,
			hitboxMult(),
			power,
			BallRenderer:GetTrajectoryKind()
		)
		BallRenderer:Predict(predicted, clientTime, payload.kind)
	end
end

-- T-023: is the block box active right now (held, airborne, in net range)?
local function blockActiveNow(root: BasePart?): boolean
	return root ~= nil and TouchMath.blockActive(blockHeld, airborne(), root.Position)
end

-- T-023: every frame: fire once when the drawn ball enters the active box moving into our court.
local function stepBlock()
	local _, root = getHumanoid()
	local active = blockActiveNow(root)
	local ballPos = BallRenderer:GetBallPosition()
	if not active or not root or not ballPos then
		blockLatched = false
		return
	end
	local from = BallRenderer:GetPreviousBallPosition() or ballPos
	local fraction = TouchMath.blockSweepFraction(from, ballPos, root.CFrame, hitboxMult(), 0)
	if not fraction then
		blockLatched = false
		return
	end
	if blockLatched then
		return
	end
	blockLatched = true
	local clientTime = entryServerTime(fraction)
	local traj = BallRenderer:GetTrajectory()
	if traj and TouchMath.blockIncoming(Trajectory.velocityAt(traj, clientTime), root.CFrame) then
		fireBlock(root, clientTime)
	end
end

-- T-024: is the local dive still running (lunge or recovery)?
local function diving(): boolean
	return DiveMath.busy(Workspace:GetServerTimeNow(), diveAt)
end

-- T-024: send the dive receive (the ball just entered the active dive box) and predict the pop.
local function fireDive(root: BasePart, clientTime: number)
	local payload: Types.TouchRequestPayload = {
		kind = "Dive",
		aim = diveDir,
		charge = 1,
		clientTime = clientTime,
		root = root.CFrame,
	}
	requestRemote:FireServer(payload)
	reportRequest(payload.kind, 1, 1, nil, clientTime)
	local old = BallRenderer:GetTrajectory()
	if old and clientTime > old.t0 then
		local predicted = TouchMath.buildDive(old, clientTime, TouchMath.blockerSide(root.CFrame))
		BallRenderer:Predict(predicted, clientTime, payload.kind)
	end
end

-- T-024: every frame while the dive's hit window is open, fire once when the drawn ball enters the dive box.
local function stepDive()
	if diveFired or not DiveMath.inHitWindow(Workspace:GetServerTimeNow(), diveAt) then
		return
	end
	local _, root = getHumanoid()
	local ballPos = BallRenderer:GetBallPosition()
	if not root or not ballPos then
		return
	end
	local from = BallRenderer:GetPreviousBallPosition() or ballPos
	local fraction = TouchMath.diveSweepFraction(from, ballPos, root.CFrame, hitboxMult(), 0)
	if not fraction then
		return
	end
	local clientTime = entryServerTime(fraction)
	if not DiveMath.inHitWindow(clientTime, diveAt) then
		return
	end
	diveFired = true
	print(string.format("[NET] Dive touch %.3f s into the dive", clientTime - (diveAt :: number)))
	fireDive(root, clientTime)
end

-- T-019: LMB pressed in the air: start charging (a new charge drops an armed release). T-052: `takeoffAt` = the
-- os.clock of our take-off when LMB was held from the ground (the charge starts exactly then).
local function startSpike(takeoffAt: number?)
	armedSpike = nil
	spikeCharging = true
	spikeChargeStart = takeoffAt or os.clock()
	spikeFeint = false
	spikeTakeoffAt = takeoffAt
	spikeBeenAirborne = takeoffAt == nil
end

-- T-052: does the floor cancel the running charge / armed release this frame (see TouchMath.spikeLandingCancels)?
local function spikeFloorCancels(): boolean
	local air = airborne()
	if air then
		spikeBeenAirborne = true
	end
	return TouchMath.spikeLandingCancels(
		air,
		spikeBeenAirborne,
		if spikeTakeoffAt then os.clock() - spikeTakeoffAt else nil,
		Tune.get("Spike.TakeoffGrace")
	)
end

-- T-019: drop a charge without swinging (landed).
local function cancelSpike()
	spikeCharging = false
end

-- T-019: LMB released while charging: swing, then fire now or arm the buffer.
local function releaseSpike()
	if not spikeCharging then
		return
	end
	spikeCharging = false
	local _, root = getHumanoid()
	if not root then
		return
	end
	local charge = TouchMath.spikeCharge(os.clock() - spikeChargeStart)
	local feint = spikeFeint
	ActionController.PoseEvent:Fire(if feint then "Feint" else "Spike")
	local fraction = spikeFraction(root)
	if fraction then
		fireSpike(root, charge, feint, entryServerTime(fraction))
		return
	end
	local t = os.clock()
	armedSpike =
		{ expires = t + Tune.get("Spike.BufferTime"), releasedAt = t, charge = charge, feint = feint }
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
	armedReceive = { expires = t + Tune.get("Receive.BufferTime"), releasedAt = t, charge = charge }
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
	armedSet = { expires = t + Tune.get("Set.BufferTime"), pressedAt = t, back = back }
end

-- T-019: landing cancels a charge. An armed spike fires when the ball enters the sphere (entry time interpolated
-- inside the frame like the receive); running out of buffer or landing first is a whiff.
local function stepSpike(t: number, frameStart: number)
	if not spikeCharging and not armedSpike then
		return
	end
	local floorCancels = spikeFloorCancels()
	if spikeCharging and floorCancels then
		cancelSpike()
		print("[NET] Spike charge cancelled: landed")
	end
	local a = armedSpike
	if not a then
		return
	end
	local _, root = getHumanoid()
	if not root or floorCancels then
		armedSpike = nil
		print(string.format("[NET] Spike whiff: landed %.3f s after release", t - a.releasedAt))
		reportWhiff(if a.feint then "Feint" else "Spike", "Spike", a.releasedAt)
		return
	end
	local fraction = spikeFraction(root)
	local from = math.max(frameStart, a.releasedAt)
	local enteredAt = if fraction then from + (t - from) * fraction else nil
	if enteredAt and enteredAt <= a.expires then
		armedSpike = nil
		print(
			string.format(
				"[NET] %s buffered: ball entered %.3f s after release",
				if a.feint then "Feint" else "Spike",
				enteredAt - a.releasedAt
			)
		)
		fireSpike(
			root,
			a.charge,
			a.feint,
			entryServerTime(fraction :: number),
			(enteredAt :: number) - a.releasedAt
		)
	elseif t > a.expires then
		armedSpike = nil
		print(
			string.format("[NET] Spike whiff: ball not in the hitbox %.3f s after release", t - a.releasedAt)
		)
		reportWhiff(if a.feint then "Feint" else "Spike", "Spike", a.releasedAt)
	end
end

-- T-029: remember the last frame the drawn ball's sweep touched each hitbox (for "WHIFF late <ms>").
local function trackInside(t: number)
	local _, root = getHumanoid()
	if not root or not BallRenderer:GetBallPosition() then
		return
	end
	if receiveBoxFraction(root) then
		lastInside.Receive = t
	end
	if setBoxFraction(root) then
		lastInside.Set = t
	end
	if spikeFraction(root) then
		lastInside.Spike = t
	end
	if serveFraction(root) then
		lastInside.Serve = t
	end
end

-- T-021: every frame, fire an armed receive / set the moment the ball enters its hitbox, or let it expire.
-- The receive entry time is interpolated inside the frame (previous step -> now, by the swept-hit fraction), so a ball
-- that entered before the arm expired still counts when the frame that shows it comes later (low frame rates).
local function stepBuffers()
	local t = os.clock()
	local frameStart = lastStepClock
	lastStepClock = t
	if jumpReleasedAt then -- R-029: clear our released jump once it has landed
		if airborne() then
			jumpBeenAirborne = true
		elseif jumpBeenAirborne then
			jumpReleasedAt = nil
		end
	end
	trackInside(t)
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
			fireReceive(
				root,
				r.charge,
				entryServerTime(fraction :: number),
				(enteredAt :: number) - r.releasedAt
			)
		elseif t > r.expires then
			armedReceive = nil
			print(string.format("[NET] Receive buffer expired after %.3f s (whiff)", t - r.releasedAt))
			reportWhiff("Receive", "Receive", r.releasedAt)
		end
	end
	stepSpike(t, frameStart)
	stepServe(t, frameStart)
	stepBlock()
	stepDive()
	local s = armedSet
	if s then
		local _, root = getHumanoid()
		if not root then
			armedSet = nil
		elseif t > s.expires then
			armedSet = nil
			reportWhiff("Set", "Set", s.pressedAt)
		else
			local fraction = setBoxFraction(root)
			if fraction then
				armedSet = nil
				local from = math.max(frameStart, s.pressedAt)
				print(string.format("[NET] Set buffered: fired %.3f s after press", t - s.pressedAt))
				fireSet(root, s.back, entryServerTime(fraction), from + (t - from) * fraction - s.pressedAt)
			end
		end
	end
end

-- T-049: is RMB held from a jump-toss press (CharacterController: not a bump stance)?
function ActionController:IsTossRmbHeld(): boolean
	return tossRmbHeld
end

-- T-023: RMB held with block intent (pressed while no spike charge ran). Sent as Net.ActionState.blocking.
function ActionController:IsBlockHeld(): boolean
	return blockHeld
end

-- T-023: is the local block box active (held, airborne, within Block.MaxNetDistance of the net)?
function ActionController:IsBlockActive(): boolean
	local _, root = getHumanoid()
	return blockActiveNow(root)
end

-- T-024: CharacterController started a dive at server time `at` along horizontal `dir`: drop every charge / armed
-- release, and arm the dive box for this dive.
function ActionController:StartDive(at: number, dir: Vector3)
	diveAt = at
	diveDir = dir
	diveFired = false
	receiveCharging = false
	armedReceive = nil
	armedSet = nil
	armedSpike = nil
	armedServe = nil
	spikeCharging = false
	blockHeld = false
	lmbHeldFromGround = false
end

-- T-052: CharacterController released our charged jump at os.clock `at` (the take-off frame). LMB held since the ground
-- and not used by a ground action -> the spike charge starts now.
function ActionController:OnTakeoff(at: number)
	jumpReleasedAt, jumpBeenAirborne = at, false -- R-029
	local held = lmbHeldFromGround and InputController:IsDown("PrimaryHit")
	if diving() or not TouchMath.spikeStartFromGround(held, lmbConsumed, true) then
		return
	end
	lmbHeldFromGround = false
	startSpike(at)
	print(string.format("[NET] Spike charge from take-off at %.3f", at))
end

-- T-024: is the local dive running (lunge or recovery)? Movement, jumps and other touches are locked while it is.
function ActionController:IsDiving(): boolean
	return diving()
end

-- T-024: is the local dive box active (lunge + Dive.HitWindowAfter)?
function ActionController:IsDiveBoxActive(): boolean
	return DiveMath.inHitWindow(Workspace:GetServerTimeNow(), diveAt)
end

-- T-044: is a set press armed right now (BodyAnimator holds the "under the ball" pose while it is)?
function ActionController:IsSetArmed(): boolean
	return armedSet ~= nil
end

-- T-021: is a receive release armed right now (HitboxVisualizer pulses the receive box while it is)?
function ActionController:IsReceiveArmed(): boolean
	return armedReceive ~= nil
end

-- T-025: the running receive / spike charge for the HUD: ("Spike" | "Feint", charge) while a spike charge runs (a
-- feint once RMB converted it), ("Receive", charge) while a receive charge runs, else (nil, 0).
function ActionController:GetCharge(): (string?, number)
	if spikeCharging then
		return if spikeFeint then "Feint" else "Spike", TouchMath.spikeCharge(os.clock() - spikeChargeStart)
	end
	if receiveCharging then
		return "Receive", receiveCharge()
	end
	return nil, 0
end

-- R-019: os.clock the running spike / feint charge started at (the take-off clock for LMB held from the ground), nil
-- when no spike charge runs. BodyAnimator starts the cocking blend from this clock, not from the frame it notices.
function ActionController:GetSpikeChargeStart(): number?
	return if spikeCharging then spikeChargeStart else nil
end

-- T-027: os.clock of the last touch sent while exhausted (power < full), nil = none yet (HUD stamina flash).
function ActionController:GetLastWeakTouch(): number?
	return lastWeakTouchAt
end

local function onRejected(payload: Types.TouchRejectedPayload)
	print(`[NET] Touch rejected {payload.kind}: {payload.reason}`)
end

function ActionController:Init()
	requestRemote = Net.TouchRequest()
	tossRemote = Net.ServeToss()
end

function ActionController:Start()
	Net.TouchRejected().OnClientEvent:Connect(onRejected)
	Net.PlayerState().OnClientEvent:Connect(function(payload: Types.PlayerStatePayload)
		zoneActive = payload.zoneActive
		stamina = payload.stamina
	end)

	InputController.Changed:Connect(function(action, isDown)
		if isDown and diving() then
			return -- T-024: no other touch input during a dive (releases still clear state)
		end
		if action == "BumpStance" and isDown and not airborne() and holdingServe() then
			tossRmbHeld = true
			local payload: Types.ServeTossPayload = { kind = "Jump" }
			tossRemote:FireServer(payload) -- T-049
			print("[NET] Serve toss sent (Jump)")
			ActionController.PoseEvent:Fire("JumpServeToss") -- T-070
			return
		end
		if action == "BumpStance" and isDown and not airborne() then
			lmbConsumed = true -- T-052: a held LMB that entered the bump stance is a receive, not a spike
		end
		if action == "PrimaryHit" then
			if isDown and not airborne() and holdingServe() then
				lmbHeldFromGround = false
				local payload: Types.ServeTossPayload = { kind = "Floater" }
				tossRemote:FireServer(payload) -- T-048
				print("[NET] Serve toss sent (Floater)")
				ActionController.PoseEvent:Fire("ServeToss") -- T-070
				return
			elseif isDown and not airborne() and ownTossLive() then
				lmbHeldFromGround = false
				tryServe() -- T-048
				return
			end
			if isDown then
				lmbHeldFromGround = false
				if inStance() then
					armedReceive = nil -- a new charge replaces an armed release
					receiveCharging = true
					receiveChargeStart = os.clock()
					lmbHeldFromGround, lmbConsumed = true, true
				elseif
					TouchMath.spikePressKind(
						airborne(),
						jumpReleasedAt,
						os.clock(),
						Tune.get("Spike.TakeoffGrace"),
						jumpBeenAirborne and not airborne()
					) == "air"
				then
					if airborne() then
						startSpike()
					else
						-- R-029: pressed after our release, before FloorMaterial = Air: charge now, with the T-052
						-- take-off grace so the last floor frames don't cancel it.
						startSpike(os.clock())
						print("[NET] Spike charge from a press inside our take-off")
					end
				else
					lmbHeldFromGround, lmbConsumed = true, false -- T-052: charges at our take-off, if still held
				end
				return
			end
			lmbHeldFromGround = false
			if spikeCharging then
				releaseSpike()
			elseif inStance() then
				releaseReceive()
			else
				receiveCharging = false
			end
		elseif (action == "SetForward" or action == "SetBackward") and isDown then
			trySet(action == "SetBackward")
		elseif action == "BumpStance" and isDown and spikeCharging then
			if not spikeFeint then
				spikeFeint = true
				print("[NET] Spike charge -> Feint")
			end
		elseif action == "BumpStance" and isDown then
			blockHeld = true -- T-023: no spike charge running -> block intent (a feint press never gets here)
		elseif action == "BumpStance" and not isDown then
			receiveCharging = false -- stance dropped mid-charge
			blockHeld = false
			tossRmbHeld = false
		end
	end)

	-- After BallRenderer has drawn this frame's ball (see BallRenderer.RenderPriority).
	RunService:BindToRenderStep("NetActionBuffers", BallRenderer.RenderPriority + 1, stepBuffers)

	player.CharacterAdded:Connect(function()
		receiveCharging = false
		armedReceive = nil
		armedSet = nil
		armedSpike = nil
		armedServe = nil
		spikeCharging = false
		lmbHeldFromGround = false
		blockLatched = false
		tossRmbHeld = false
		diveAt = nil
		jumpReleasedAt = nil
	end)
end

return ActionController
