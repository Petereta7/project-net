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
-- the sent charge (T-033: scales the distance), the error drawn from the rally seed in PlayerState (T-193,
-- ReceiveSeed.errorDeg: the same draw the server makes; 0 until a seed arrives), power guessed from the last PlayerState via
-- TouchMath.predictTouchPower) goes to BallRenderer:Predict,
-- which draws it at once and reconciles with the server's answer.
-- T-018 Set (GDD 3.5): pressing SetForward (F) / SetBackward (R), on the ground or in the air, with the drawn ball inside
-- the set box (TouchMath.setSweepHit, swept, no tolerance) fires { kind = "Set", aim, charge = 1, clientTime, setBack },
-- predicts TouchMath.buildSet (no random error) and fires PoseEvent "Set" / "BackSet". T-021: outside the hitbox the press is armed for Config.Set.BufferTime and fires the moment
-- the ball enters it (log "[NET] Set buffered ..."); nothing is sent if it never does.
-- T-096 part 2 (GDD 3.5): F / R are held to charge (TouchMath.setCharge over Set.ChargeTime; GetCharge -> "Set" for the
-- HUD bar) and the set happens on the release of the key that started it: in the box -> fire { kind = "Set", charge,
-- setCharge = charge, ... } and predict buildSet with that charge (camera look x charge speed); outside -> armed for
-- Set.BufferTime (InputLogic.bufferStep, the receive rule). Diving sets: a set press is accepted while our dive's hit
-- window is open and unused, a charge from before the dive carries into it, a running / armed set holds the automatic
-- dive pop back (InputLogic.setHoldsDive), and a fired diving set uses the dive up (the server's MarkDiveTouched).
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
-- LMB press fires Net.ServeToss { kind = "Floater", clientTime, root } (the server tosses; R-043: from our root). While our own Toss is the drawn ball
-- (BallRenderer kind "Toss", toucher = us) an LMB press on the ground is the hit: if the drawn ball is in the serve
-- sphere (TouchMath.serveDrawnFraction: swept, no tolerance, falling ball only, A-044) and down at the hand's height
-- (A-045.1 TouchMath.serveFireFraction; a press while it is in the sphere above the hand waits for that) it fires { kind = "Serve", aim = CameraController:GetAim(),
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
-- R-130: "in the box" on a press / release means inside at the last drawn point (a zero-length sweep at R(N)); the
-- immediate fire sends max(entry, R(N) time) (TouchMath.immediateFire), never a time before the button changed.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local BlockReveal = require(ReplicatedStorage.Shared.BlockReveal)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local Config = require(ReplicatedStorage.Shared.Config)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Court = require(ReplicatedStorage.Shared.Court)
local DiveMath = require(ReplicatedStorage.Shared.DiveMath)
local InputLogic = require(ReplicatedStorage.Shared.InputLogic)
local Net = require(ReplicatedStorage.Shared.Net)
local SelfToss = require(ReplicatedStorage.Shared.SelfToss)
local Signal = require(ReplicatedStorage.Shared.Signal)
local TouchReadout = require(ReplicatedStorage.Shared.TouchReadout)
local TechniqueMath = require(ReplicatedStorage.Shared.TechniqueMath)
local FeedbackMath = require(ReplicatedStorage.Shared.FeedbackMath)
local PressAck = require(ReplicatedStorage.Shared.PressAck)
local TouchCallout = require(ReplicatedStorage.Shared.TouchCallout)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local ReceiveSeed = require(ReplicatedStorage.Shared.ReceiveSeed)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local ReceiveRecoil = require(ReplicatedStorage.Shared.ReceiveRecoil)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local Zone = require(ReplicatedStorage.Shared.Zone)
local BallRenderer = require(script.Parent.BallRenderer)
local CameraController = require(script.Parent.CameraController)
local FreezeController = require(script.Parent.FreezeController)
local InputController = require(script.Parent.InputController)
local Toast = require(script.Parent.Parent.Toast)
local ContactFeedback = require(script.Parent.ContactFeedback)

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
	-- T-187 item 7: a whiff's side from the drawn ball (TouchCallout.whiffSide; nil = no ball in play), and a fired
	-- touch's timing grade predicted on the fire frame (TouchCallout.predictGrade; nil = a kind with no grade).
	side: ("early" | "late")?,
	grade: TouchMath.TimingGrade?,
	-- T-188 part C: the grade was capped by anti-mash (FeedbackMath.mashGrade: a perfect less than Impact.MashWindow s
	-- after the previous graded press shows as good); the callout caps the server's echo of this press the same way.
	mashed: boolean?,
}
ActionController.TouchReport = Signal.new() :: Signal.Signal<TouchReport>
-- T-044: a local one-shot animation to play now (BodyAnimator).
-- (name, incoming?): R-201: a Receive carries the ball's incoming speed at the prediction's contact (ReceiveRecoil)
ActionController.PoseEvent = Signal.new() :: Signal.Signal<string, number?>
-- T-162: our spike's touch request was just sent (the charge): BodyAnimator arms the swing's hit-stop.
ActionController.SpikeContact = Signal.new() :: Signal.Signal<number>
-- R-035: the server refused our serve toss (TouchRejected kind Toss / JumpToss); BodyAnimator ends the toss pose.
ActionController.TossRefused = Signal.new() :: Signal.Signal<()>
-- T-187 item 4: a touch press was committed on this frame (PressAck kind, its touch fired on this frame, the released
-- charge; nil for the serve): BodyAnimator adds the micro-pose, HUDController flashes the charge bar.
ActionController.PressAck = Signal.new() :: Signal.Signal<string, boolean, number?>

local lastGradedAt: number? = nil -- T-188 part C: the clientTime of our last graded press (anti-mash)
-- T-262: the last reported press (its clientTime and anti-mash capped grade): a practice touch publishes that grade
local lastReport: { clientTime: number, grade: string? }? = nil

local function reportRequest(
	kind: string,
	charge: number,
	power: number,
	timing: number?,
	clientTime: number,
	grade: TouchMath.TimingGrade?
)
	-- T-188 part C: anti-mash on the graded presses (feedback only; the server's ball never reads a grade)
	local capped: any = FeedbackMath.mashGrade(grade, clientTime, lastGradedAt)
	if grade ~= nil then
		lastGradedAt = clientTime
	end
	if capped ~= grade then
		ContactFeedback:MarkMashed(clientTime) -- its echo's graded layers stay capped too
	end
	lastReport = { clientTime = clientTime, grade = capped }
	ActionController.TouchReport:Fire({
		outcome = "request",
		kind = kind,
		charge = charge,
		power = power,
		timing = timing,
		clientTime = clientTime,
		grade = capped,
		mashed = if capped ~= grade then true else nil,
	})
end

-- T-029: os.clock of the last frame the drawn ball's sweep touched each hitbox ("Receive", "Set", "Spike", "Serve").
local lastInside: { [string]: number } = {}

-- T-133: the server time the drawn ball was last known inside the receive box (the entry time on a move that left it,
-- so it never runs later than the real exit) and the drawn path it was on. A release within Receive.LateGrace of it
-- sends a late receive (TouchMath.lateReceiveFire).
local lastReceiveInside: { t: number, traj: Trajectory.Trajectory? }? = nil

local player = Players.LocalPlayer
local requestRemote: RemoteEvent
-- R-140: CharacterController (which requires us) registers its ActionState flush here; called before every TouchRequest
local flagFlush: () -> () = function() end

-- R-037: the server's Zone end (game time, nil = inactive) from PlayerState; judged per use against GameClock.now() so
-- the expiry edge matches the server's check at the judged time instead of lagging a one-way trip.
local zoneUntil: number? = nil
-- T-193: the rally's receive-error seed and this player's accepted receives so far (last PlayerState, untrusted shape)
local receiveSeed: unknown = nil
local receiveCount: unknown = nil
local function zoneActive(): boolean
	return Zone.activeAt(zoneUntil, GameClock.now())
end
local stamina: number = Config.Stamina.Max
-- T-072: the press / release / transition state (charges, held-from-ground, our jump release, block / toss RMB) lives
-- in InputLogic so the window harness drives the same decisions.
local st = InputLogic.new()
-- T-021 input buffer: a release / press waiting for the ball to enter the hitbox (os.clock times).
type ArmedReceive = { expires: number, releasedAt: number, charge: number }
type ArmedSpike = { expires: number, releasedAt: number, charge: number, feint: boolean }
-- A-045.1: enteredAt = sphere entry. R-127: awaitingToss = pressed inside the toss echo latch, before our toss was drawn
type ArmedServe = { expires: number, pressedAt: number, enteredAt: number?, awaitingToss: boolean? }
local armedReceive: ArmedReceive? = nil
local armedSpike: ArmedSpike? = nil
local armedServe: ArmedServe? = nil -- T-048
local tossRemote: RemoteEvent
local techniqueRemote: RemoteEvent -- T-067
-- T-067: we started the running Stillpoint freeze; R-129: its untilT + whether it was seen running (TechniqueMath)
local hitter: TechniqueMath.HitterReset = TechniqueMath.hitterIdle()
-- T-023 block: the ball is inside the box since the last entry (fire once per entry).
local blockLatched = false
-- T-109 part 2 / T-255 part C item 3: the air lean (TouchMath.airLeanTrack, every frame) and the previous frame's game time.
local blockLean: TouchMath.LeanState = { side = 0 }
local lastGameNow: number? = nil
-- T-024 dive: server-time start of the local dive (nil = none yet), its direction, and whether it already fired.
local diveAt: number? = nil
local diveDir = Vector3.xAxis
local diveFired = false
-- R-128: clientTime of the diving set that set diveFired, until the server answers it (nil = none pending).
local diveSetClientTime: number? = nil
-- R-168: our root X on the last grounded frame (TouchMath.carryGroundedX every frame on TouchMath.airborneState, R-245);
-- the jump serve's foot fault is predicted on it (TouchMath.predictJumpServeFault, with Serve.FootFaultPredictMargin). nil = not seen grounded since this character spawned.
local lastGroundedX: number? = nil
local lastStepClock = GameClock.localNow()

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

-- T-187 item 7: `side` = which side of the drawn ball the whiff missed on (TouchCallout.whiffSide).
local function reportWhiff(kind: string, box: string, releasedAt: number)
	local late = TouchReadout.lateBy(lastInside[box], releasedAt, Config.Debug.ReadoutLateWindow)
	local _, root = getHumanoid()
	local ball = BallRenderer:GetBallPosition()
	local traj = BallRenderer:GetTrajectory()
	local _, drawnAt = BallRenderer:GetBallTimes()
	local vel = if traj and drawnAt then Trajectory.velocityAt(traj, drawnAt) else nil
	ActionController.TouchReport:Fire({
		outcome = "whiff",
		kind = kind,
		charge = 0,
		power = 0,
		late = late,
		side = TouchCallout.whiffSide(late, ball, vel, if root then root.Position else nil),
	})
end

local function airborne(): boolean
	local humanoid = getHumanoid()
	return humanoid ~= nil and humanoid.FloorMaterial == Enum.Material.Air
end

-- T-255 part C (1c): CharacterController's jump charge (it requires us, so it hands us a probe; see SetJumpChargeProbe).
local jumpChargeProbe: () -> boolean = function()
	return false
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

-- T-024: is the local dive still running (lunge or recovery)?
local function diving(): boolean
	return DiveMath.busy(GameClock.now(), diveAt)
end

-- T-072: what InputLogic reads from the world this frame.
local function env(): InputLogic.Env
	return {
		now = GameClock.localNow(),
		airborne = airborne(),
		holdingServe = holdingServe(),
		ownTossLive = ownTossLive(),
		practiceHold = BallRenderer:IsPracticeHold(), -- T-134
		diving = diving(),
		primaryDown = InputController:IsDown("PrimaryHit"),
		bumpDown = InputController:IsDown("BumpStance"),
		grace = Tune.get("Spike.TakeoffGrace"),
		tossLandBuffer = Tune.get("Serve.TossLandBuffer"),
		tossEchoTimeout = Tune.get("Serve.TossEchoTimeout"), -- R-127
		diveSetOpen = DiveMath.divingSet(GameClock.now(), diveAt, diveFired), -- T-096 part 2
		diveRemaining = DiveMath.remaining(GameClock.now(), diveAt), -- R-032
		pressCarry = Tune.get("Dive.PressCarry"), -- R-032
		jumpCharging = jumpChargeProbe(), -- T-255 part C (1c)
	}
end

-- T-015 bump stance (T-072: not inside our own take-off frames; see InputLogic.inStance).
local function inStance(): boolean
	return getHumanoid() ~= nil and InputLogic.inStance(st, env())
end

local function receiveCharge(): number
	return TouchMath.receiveCharge(GameClock.localNow() - st.receiveChargeStart)
end

local function hitboxMult(): number
	return if zoneActive() then Config.Zone.HitboxMultiplier else 1
end

-- T-021: where along the drawn ball's move from the previous frame to this one (fraction 0..1) it first touched the
-- receive box, or nil if it didn't. R-130: `atNow` = a point test at the last drawn position (is it inside now?); the
-- same flag on setBoxFraction / spikeFraction / serveFireFraction.
local function receiveBoxFraction(root: BasePart, atNow: boolean?): number?
	local ballPos = BallRenderer:GetBallPosition()
	if not ballPos then
		return nil
	end
	local from = if atNow then ballPos else BallRenderer:GetRelativeMoveStart(root.Position) or ballPos -- R-046: body-relative
	return TouchMath.receiveSweepFraction(from, ballPos, root.CFrame, hitboxMult(), 0)
end

-- R-007: where along the drawn ball's move from the previous frame to this one it first touched the waist-up set box.
local function setBoxFraction(root: BasePart, atNow: boolean?): number?
	local ballPos = BallRenderer:GetBallPosition()
	if not ballPos then
		return nil
	end
	local from = if atNow then ballPos else BallRenderer:GetRelativeMoveStart(root.Position) or ballPos -- R-046: body-relative
	return TouchMath.setSweepFraction(from, ballPos, root.CFrame, hitboxMult(), 0)
end

-- T-019: where along the drawn ball's move from the previous frame to this one it first entered the spike sphere.
local function spikeFraction(root: BasePart, atNow: boolean?): number?
	local ballPos = BallRenderer:GetBallPosition()
	if not ballPos then
		return nil
	end
	local from = if atNow then ballPos else BallRenderer:GetRelativeMoveStart(root.Position) or ballPos -- R-046: body-relative
	return TouchMath.spikeSweepFraction(from, ballPos, root.CFrame, hitboxMult(), 0)
end

-- T-048: where along the drawn ball's move from the previous frame to this one it first entered the serve sphere.
local function serveFraction(root: BasePart, atNow: boolean?): number?
	local ballPos = BallRenderer:GetBallPosition()
	if not ballPos then
		return nil
	end
	local from = if atNow then ballPos else BallRenderer:GetRelativeMoveStart(root.Position) or ballPos -- R-046: body-relative
	local fromTime, toTime = BallRenderer:GetBallTimes()
	if atNow then
		fromTime = toTime
	end
	-- A-044: falling ball only (TouchMath.serveDrawnFraction), the same test the server runs.
	return TouchMath.serveDrawnFraction(
		from,
		ballPos,
		fromTime,
		toTime,
		BallRenderer:GetTrajectory(),
		root.CFrame,
		hitboxMult()
	)
end

-- R-006: the server time the drawn ball entered the hitbox (interpolated between the previous and current frame by the
-- swept fraction), clamped to when the drawn path started (R-008). Sent as clientTime so a thin hitbox crossed
-- between two frames is checked where it was crossed.
local function entryServerTime(fraction: number): number
	local fromTime, toTime = BallRenderer:GetBallTimes()
	if not fromTime or not toTime then
		return GameClock.now()
	end
	-- R-008: never before the drawn path started (the previous frame may have been on the old path).
	return TouchMath.clampEntryTime(
		TouchMath.entryTime(fromTime, toTime, fraction),
		BallRenderer:GetDrawnStartTime()
	)
end

-- R-130: the clientTime of an immediate fire (on the press / release itself), or nil to arm. `fraction` = the last drawn
-- move's sweep, `insideNow` = the point test at its end (TouchMath.immediateFire): a ball that left the box on the move
-- before the release is not fired at a time before the release; one inside now fires at the last drawn point.
local function immediateServerTime(insideNow: boolean, fraction: number?): number?
	local fromTime, toTime = BallRenderer:GetBallTimes()
	if not fromTime or not toTime then
		return if insideNow then GameClock.now() else nil
	end
	local t = TouchMath.immediateFire(insideNow, fraction, fromTime, toTime)
	return if t then TouchMath.clampEntryTime(t, BallRenderer:GetDrawnStartTime()) else nil
end

-- T-027: os.clock of the last touch this client sent while exhausted (HUD flash), nil = none yet.
local lastWeakTouchAt: number? = nil

-- T-027: note a touch costing `baseCost` as weak if the last PlayerState says it can't be paid in full.
local function noteWeakTouch(baseCost: number)
	if TouchMath.touchExhausted(stamina, baseCost, zoneActive()) then
		lastWeakTouchAt = GameClock.localNow()
	end
end

-- R-086: is the drawn ball our own touch younger than Net.OwnRetouchGuard at `clientTime`? Then a `kind` press is a
-- double press (a double tap, F then R): drop it, logged, so nothing is sent, predicted or armed. Same rule as the
-- server's own_touch (TouchMath.ownRetouch), which would refuse it anyway; a press after the guard is a real re-touch.
local function ownTouchDrop(kind: string, clientTime: number): boolean
	local traj = BallRenderer:GetTrajectory()
	if
		not traj
		or not TouchMath.ownRetouch(
			BallRenderer:GetTrajectoryKind(),
			BallRenderer:GetToucher(),
			player.UserId,
			kind,
			clientTime,
			traj.t0
		)
	then
		return false
	end
	print(string.format("[NET] %s dropped: own touch %.3f s ago", kind, clientTime - traj.t0))
	return true
end

-- R-100: the buffers the last disarming own touch cleared, kept until that touch's verdict: a TouchRejected for its
-- clientTime puts the live ones back (InputLogic.restoreOnReject); its answer (BallTrajectory requestTime) drops them.
type Disarmed = { clientTime: number, receive: ArmedReceive?, set: InputLogic.ArmedSet?, spike: ArmedSpike? }
local disarmed: Disarmed? = nil

-- R-098: our own `kind` touch was just sent (ownTouchDrop passed): clear the armed buffers InputLogic.disarmOnOwnTouch
-- lists, so none fires into our own touch's ball after the R-086 guard (a DoubleTouch fault). Logged per cleared one.
-- R-100: what it cleared is kept in `disarmed` under the sent touch's clientTime (a later disarming touch replaces it).
local function disarmOnOwnTouch(kind: string, clientTime: number)
	local d = InputLogic.disarmOnOwnTouch(kind)
	if not (d.Receive or d.Set or d.Spike) then
		return -- Block / Serve: clears nothing, and the saved buffers stay with the touch that cleared them
	end
	local saved: Disarmed = { clientTime = clientTime }
	if d.Receive and armedReceive then
		saved.receive = armedReceive
		armedReceive = nil
		print(string.format("[NET] Receive buffer cleared: own %s sent", kind))
	end
	if d.Set and st.armedSet then
		saved.set = st.armedSet
		st.armedSet = nil
		print(string.format("[NET] Set buffer cleared: own %s sent", kind))
	end
	if d.Spike and armedSpike then
		local feint = (armedSpike :: ArmedSpike).feint
		saved.spike = armedSpike
		armedSpike = nil
		print(string.format("[NET] %s buffer cleared: own %s sent", if feint then "Feint" else "Spike", kind))
	end
	disarmed = saved
end

-- R-100: our own touch sent at `clientTime` was rejected: the ball was never touched, so put back the buffers its
-- disarm cleared that are still live and whose slot is still empty. Logged per restored one.
local function restoreDisarmed(clientTime: number, rejectedKind: string)
	local d = disarmed
	if not d or d.clientTime ~= clientTime then
		return
	end
	disarmed = nil
	local back = InputLogic.restoreOnReject(
		{ Receive = d.receive, Set = d.set, Spike = d.spike },
		{ Receive = armedReceive, Set = st.armedSet, Spike = armedSpike },
		GameClock.localNow()
	)
	if back.Receive then
		armedReceive = d.receive
		print(string.format("[NET] Receive buffer restored: own %s rejected", rejectedKind))
	end
	if back.Set then
		st.armedSet = d.set
		print(string.format("[NET] Set buffer restored: own %s rejected", rejectedKind))
	end
	if back.Spike then
		armedSpike = d.spike
		local feint = (d.spike :: ArmedSpike).feint
		print(
			string.format(
				"[NET] %s buffer restored: own %s rejected",
				if feint then "Feint" else "Spike",
				rejectedKind
			)
		)
	end
end

-- T-187 item 7: the fired touch's timing grade predicted from the drawn path `traj` it was fired on (the server's
-- rule, TouchCallout.predictGrade); shown at once, corrected by the server's echo. `lateReceive` = a late-grace receive.
local function predictGrade(
	kind: string,
	traj: Trajectory.Trajectory?,
	root: BasePart,
	clientTime: number,
	lateReceive: boolean
): TouchMath.TimingGrade?
	return TouchCallout.predictGrade(kind, traj, clientTime, root.CFrame, hitboxMult(), lateReceive)
end

-- T-134: our B practice ball exists only on this client: a touch on it is never sent and is drawn at once as final
-- (BallRenderer:PracticeTouch); every other touch is sent and predicted as before.
local function sendTouch(payload: Types.TouchRequestPayload)
	if BallRenderer:IsPractice() then
		return
	end
	local root = payload.root
	if root then
		-- T-268 T6: the root at the request's clientTime (an entry time inside the last drawn frame), not frame end
		local fromTime, toTime = BallRenderer:GetBallTimes()
		payload.root = TouchMath.rootAtTime(
			root,
			BallRenderer:GetPreviousRootPosition(),
			fromTime,
			toTime,
			payload.clientTime
		)
	end
	flagFlush() -- R-140: a changed blocking / stance flag reaches the server first
	requestRemote:FireServer(payload)
end

-- R-171: `clientTime` = the request time the server echoes; `startAt` = where the predicted path starts if not there
-- (a late receive's contact tau).
local function predictTouch(
	traj: Trajectory.Trajectory,
	clientTime: number,
	kind: Types.TouchKind,
	startAt: number?
)
	if BallRenderer:IsPractice() then
		-- T-262: the grade this press earns in a match (reportRequest's, same clientTime; nil = an ungraded kind)
		local report = lastReport
		BallRenderer:PracticeTouch(
			traj,
			kind,
			if report and report.clientTime == clientTime then report.grade else nil
		)
		return
	end
	BallRenderer:Predict(traj, clientTime, kind, startAt)
end

-- Send the receive request (the ball is known to be in the box), predict it, play the pass.
-- T-133: `predictAt` (a late receive) = the drawn time the ball was last in the box, where the prediction starts (the
-- server finds its own contact in [clientTime - LateGrace, clientTime)); nil = clientTime.
local function fireReceive(
	root: BasePart,
	charge: number,
	clientTime: number,
	timing: number?,
	predictAt: number?
)
	if ownTouchDrop("Receive", clientTime) then
		return
	end
	local payload: Types.TouchRequestPayload = {
		kind = "Receive",
		aim = CameraController:GetAim(), -- T-039: cursor ray when shift lock is off
		charge = charge,
		clientTime = clientTime,
		root = root.CFrame,
	}
	sendTouch(payload)
	disarmOnOwnTouch(payload.kind, payload.clientTime) -- R-098 / R-100
	noteWeakTouch(Config.Stamina.ReceiveCost)
	local power = TouchMath.predictTouchPower(stamina, Config.Stamina.ReceiveCost, zoneActive())
	local old = BallRenderer:GetTrajectory()
	reportRequest(
		payload.kind,
		charge,
		power,
		timing,
		clientTime,
		predictGrade("Receive", old, root, clientTime, predictAt ~= nil)
	)
	local at = predictAt or payload.clientTime
	-- R-201: the incoming speed at the exact contact of the prediction (the server's |velocityAt(old, contact)|), read
	-- before predictTouch swaps the drawn path; the recoil pose (and T-189's sound) use this one number
	local incoming = ReceiveRecoil.incomingSpeed(old, at)
	if old and at > old.t0 then
		local errorDeg =
			ReceiveSeed.predict(receiveSeed, receiveCount, TouchMath.receiveMaxErrorDegrees(charge))
		local predicted =
			TouchMath.buildReceive(old, at, root.CFrame.LookVector, payload.aim, charge, errorDeg, power)
		predictTouch(predicted, payload.clientTime, payload.kind, at) -- R-171: keyed on the request time
	end
	ActionController.PoseEvent:Fire("Receive", incoming)
end

-- Send the set request (the ball is known to be in the hitbox), predict it, play the set.
local function fireSet(root: BasePart, back: boolean, charge: number, clientTime: number, timing: number?)
	if ownTouchDrop("Set", clientTime) then
		return
	end
	local payload: Types.TouchRequestPayload = {
		kind = "Set",
		aim = CameraController:GetAim(), -- T-039: cursor ray when shift lock is off
		charge = charge,
		clientTime = clientTime,
		setBack = back,
		root = root.CFrame,
		setCharge = charge, -- T-096 part 2: camera look x lerp(Set.MinSpeed, full speed, charge) (T-225: lifted, TouchMath.setLaunchDirection)
	}
	sendTouch(payload)
	disarmOnOwnTouch(payload.kind, payload.clientTime) -- R-098 / R-100
	if not diveFired and DiveMath.divingSet(clientTime, diveAt, false) then
		diveFired = true -- T-096 part 2: a diving set replaces this dive's automatic pop (server MarkDiveTouched)
		diveSetClientTime = clientTime -- R-128: a rejection of this set gives the pop back
		print(string.format("[NET] Diving set %.3f s into the dive", clientTime - (diveAt :: number)))
	end
	noteWeakTouch(Config.Stamina.SetCost)
	local power = TouchMath.predictTouchPower(stamina, Config.Stamina.SetCost, zoneActive())
	local old = BallRenderer:GetTrajectory()
	reportRequest(
		payload.kind,
		charge,
		power,
		timing,
		clientTime,
		predictGrade("Set", old, root, clientTime, false)
	)
	if old and payload.clientTime > old.t0 then
		local predicted = TouchMath.buildSet(
			old,
			payload.clientTime,
			root.CFrame.LookVector,
			payload.aim,
			back,
			power,
			payload.setCharge
		)
		predictTouch(predicted, payload.clientTime, payload.kind)
	end
	ActionController.PoseEvent:Fire(if back then "BackSet" else "Set")
end

-- R-168 (class C): a serve hit the server will foot-fault (TouchMath.servePrediction on the drawn toss: the floater's
-- root X now, the jump serve's last grounded X) is predicted as the server's fault: the toss drops where it is
-- (BallRenderer:PredictFaultDrop, nothing at / past its landing), a local "Foot fault" toast, no serve / spike path.
-- Returns true when it handled the prediction. Only on our own toss (the server refuses anyone else's), never on the
-- practice ball (local, never judged).
local function predictServeFault(root: BasePart, old: Trajectory.Trajectory, clientTime: number): boolean
	if BallRenderer:IsPractice() or BallRenderer:GetToucher() ~= player.UserId then
		return false
	end
	local plan = TouchMath.servePrediction(
		old,
		BallRenderer:GetLandTime(),
		clientTime,
		BallRenderer:GetTrajectoryKind(),
		root.Position.X,
		lastGroundedX
	)
	if plan.kind == "hit" then
		return false
	end
	print(
		string.format(
			"[NET] Foot fault predicted (root x %.2f, last grounded x %s)",
			root.Position.X,
			if lastGroundedX then string.format("%.2f", lastGroundedX) else "none"
		)
	)
	Toast.show("Foot fault")
	if plan.drop then
		BallRenderer:PredictFaultDrop(plan.drop, clientTime)
	end
	return true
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
	sendTouch(payload)
	ActionController.PoseEvent:Fire("Serve") -- T-070: the floater punch
	local power = if zoneActive() then Config.Zone.PowerMultiplier else 1
	reportRequest(payload.kind, 1, power, timing, clientTime)
	local old = BallRenderer:GetTrajectory()
	if old and clientTime > old.t0 and not predictServeFault(root, old, clientTime) then
		local side = if Court.sideOf(old.p0) == "A" then -1 else 1
		local predicted =
			TouchMath.buildServe(old, clientTime, root.CFrame.LookVector, payload.aim, side, power)
		predictTouch(predicted, clientTime, payload.kind)
	end
end

-- A-045.1: where on the drawn ball's move this frame an armed floater hit fires (TouchMath.serveFireFraction: in the
-- sphere, falling, at most Serve.FireAboveCentre above its centre, i.e. at the punching hand's height).
local function serveFireFraction(root: BasePart, atNow: boolean?): number?
	local ballPos = BallRenderer:GetBallPosition()
	if not ballPos then
		return nil
	end
	local from = if atNow then ballPos else BallRenderer:GetRelativeMoveStart(root.Position) or ballPos -- R-046: body-relative
	local fromTime, toTime = BallRenderer:GetBallTimes()
	if atNow then
		fromTime = toTime
	end
	return TouchMath.serveFireFraction(
		from,
		ballPos,
		fromTime,
		toTime,
		BallRenderer:GetTrajectory(),
		root.CFrame,
		hitboxMult()
	)
end

local function serveWhiff(a: ArmedServe, t: number)
	armedServe = nil
	print(
		string.format("[NET] Serve whiff: ball not in the hit sphere %.3f s after the press", t - a.pressedAt)
	)
	reportWhiff("Serve", "Serve", a.pressedAt)
end

-- T-048: LMB on the ground during our own toss: hit now, or arm for Serve.BufferTime. A-045.1: "now" means the ball
-- is already down at the hand's height (serveFireFraction); a press while it is in the sphere but still above the hand
-- is armed as already entered and fires when it gets there.
local function tryServe(): ReleaseOutcome
	local _, root = getHumanoid()
	if not root then
		return nil
	end
	if not ownTossLive() then
		-- R-127 (A-042.2): pressed inside our floater toss's echo latch: the toss isn't drawn yet, so arm and wait for it
		-- (stepServe; Serve.BufferTime starts when it is drawn). The drawn ball now is the held one: never fire on it.
		local now = GameClock.localNow()
		armedServe = { expires = now + Tune.get("Serve.BufferTime"), pressedAt = now, awaitingToss = true }
		return "armed"
	end
	local fireAt = immediateServerTime(serveFireFraction(root, true) ~= nil, serveFireFraction(root)) -- R-130
	if fireAt then
		armedServe = nil
		fireServe(root, fireAt)
		return "fired"
	end
	local t = GameClock.localNow()
	armedServe = {
		expires = t + Tune.get("Serve.BufferTime"),
		pressedAt = t,
		-- R-130: "in the sphere at the press" = a point test at the last drawn position, not the move before it.
		enteredAt = if serveFraction(root, true) then t else nil,
	}
	return "armed"
end

-- T-048: every frame, an armed serve waits for the toss to enter the sphere (by Serve.BufferTime after the press, else
-- a whiff); A-045.1: once in, it fires the moment the ball reaches the hand's height (serveFireFraction), or whiffs
-- if the ball leaves the sphere first.
local function stepServe(t: number, frameStart: number)
	local a = armedServe
	if not a then
		return
	end
	local _, root = getHumanoid()
	if not root then
		armedServe = nil
		return
	end
	local await = InputLogic.serveAwait(
		a.awaitingToss == true,
		ownTossLive(),
		t,
		a.pressedAt,
		Tune.get("Serve.TossEchoTimeout")
	)
	if await == "wait" then
		return
	elseif await == "whiff" then
		serveWhiff(a, t)
		return
	elseif await == "drop" then
		armedServe = nil
		return
	elseif await == "drawn" then -- R-127: the buffer runs from the frame our toss is drawn
		a.awaitingToss = nil
		a.expires = math.max(a.pressedAt, frameStart) + Tune.get("Serve.BufferTime")
	end
	if not a.enteredAt then
		local entry = serveFraction(root)
		local from = math.max(frameStart, a.pressedAt)
		local enteredAt = if entry then from + (t - from) * entry else nil
		if enteredAt and enteredAt <= a.expires then
			a.enteredAt = enteredAt
		elseif t > a.expires then
			serveWhiff(a, t)
			return
		else
			return
		end
	end
	local enteredAt = a.enteredAt :: number
	local fire = serveFireFraction(root)
	if fire then
		armedServe = nil
		print(
			string.format(
				"[NET] Serve buffered: ball entered %.3f s after the press",
				math.max(enteredAt - a.pressedAt, 0)
			)
		)
		fireServe(root, entryServerTime(fire), math.max(enteredAt - a.pressedAt, 0))
	elseif not serveFraction(root) then
		serveWhiff(a, t)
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

-- T-187 item 4: what a release did: "fired" (its touch was sent on this frame), "armed" (it waits for the ball), or
-- nil (nothing: no character, a dropped double press).
type ReleaseOutcome = "fired" | "armed" | nil

-- T-187 item 4 (PressAck): acknowledge the committed press on its own frame: the soft tick for an armed press (a fired
-- touch's thump plays on this frame already), the micro-pose and the charge-bar flash for both.
local function ackPress(effect: string, outcome: ReleaseOutcome, charge: number?)
	local kind = PressAck.kindOf(effect, st.spikeFeint)
	if not kind or not outcome then
		return
	end
	local fired = outcome == "fired"
	if PressAck.cues(fired).tick then
		local _, root = getHumanoid()
		if root then
			ContactFeedback:PressTick(kind, root.Position)
		end
	end
	ActionController.PressAck:Fire(kind, fired, charge)
end

-- T-187 item 4: an armed spike's frame outcome swings the arm ("fire": the ball entered; "expired": a whiff swing) or
-- drops the cocked hold ("landed"); PressAck.armedSpikePose.
local function armedSpikeSwing(a: ArmedSpike, outcome: "fire" | "expired" | "landed")
	if PressAck.armedSpikePose(outcome) == "swing" then
		ActionController.PoseEvent:Fire(if a.feint then "Feint" else "Spike")
	end
end

-- T-019: send the spike / feint request (the ball is known to be in the sphere) and predict it. T-187 item 4: the
-- swing started at the release (fired at once) or on the buffer's fire (stepSpike), just before this.
local function fireSpike(root: BasePart, charge: number, feint: boolean, clientTime: number, timing: number?)
	if ownTouchDrop(if feint then "Feint" else "Spike", clientTime) then
		return
	end
	local payload: Types.TouchRequestPayload = {
		kind = if feint then "Feint" else "Spike",
		aim = CameraController:GetAim(), -- T-039: cursor ray when shift lock is off
		charge = charge,
		clientTime = clientTime,
		root = root.CFrame,
	}
	sendTouch(payload)
	disarmOnOwnTouch(payload.kind, payload.clientTime) -- R-098 / R-100
	if not feint then
		-- T-162: the body's hit-stop and the camera kick (cosmetic, local; the kick scales with the charge)
		ActionController.SpikeContact:Fire(charge)
		CameraController:Kick(charge)
	end
	local old = BallRenderer:GetTrajectory()
	-- R-168: a jump serve from inside the court: the server faults it before spending stamina.
	local fault = old ~= nil
		and payload.clientTime > old.t0
		and predictServeFault(root, old, payload.clientTime)
	if not feint and not fault then
		noteWeakTouch(Config.Stamina.SpikeCost) -- a feint's power is fixed (no exhaustion penalty)
	end
	local spikePower = TouchMath.predictTouchPower(stamina, Config.Stamina.SpikeCost, zoneActive())
	reportRequest(
		payload.kind,
		charge,
		if feint then 1 else spikePower,
		timing,
		clientTime,
		if fault then nil else predictGrade(payload.kind, old, root, clientTime, false)
	)
	if old and payload.clientTime > old.t0 and not fault then
		local predicted = if feint
			then TouchMath.buildFeint(
				old,
				payload.clientTime,
				root.CFrame.LookVector,
				payload.aim,
				predictedBlockerTops(root.CFrame)
			)
			else TouchMath.buildSpike(old, payload.clientTime, payload.aim, charge, spikePower)
		predictTouch(predicted, payload.clientTime, payload.kind)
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
		-- T-109 part 2: the lean and when its direction began (never after the contact: a lean started on this frame
		-- covers this frame's whole sweep, see airLeanTrack). Upright = lean 0, no leanAt. T-255 C 3: a fraction.
		lean = blockLean.side,
		leanAt = if blockLean.at then math.min(blockLean.at, clientTime) else nil,
	}
	sendTouch(payload)
	ActionController.PoseEvent:Fire("BlockPress") -- T-045 §10.6 contact press
	noteWeakTouch(Config.Stamina.BlockCost)
	local power = TouchMath.predictTouchPower(stamina, Config.Stamina.BlockCost, zoneActive())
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
		predictTouch(predicted, clientTime, payload.kind)
	end
end

-- T-023: is the block box active right now (held, airborne, in net range)?
local function blockActiveNow(root: BasePart?): boolean
	return root ~= nil and TouchMath.blockActive(st.blockHeld, airborne(), root.Position)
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
	local from = BallRenderer:GetRelativeMoveStart(root.Position) or ballPos -- R-046: body-relative
	local fraction = TouchMath.blockSweepFraction(from, ballPos, root.CFrame, hitboxMult(), 0, blockLean.side)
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
	if BlockReveal.isOwnBlock(BallRenderer:GetTrajectoryKind(), BallRenderer:GetToucher(), player.UserId) then
		return -- our own block (a server-resolved reveal or our prediction): never block it again
	end
	if traj and TouchMath.blockIncoming(Trajectory.velocityAt(traj, clientTime), root.CFrame) then
		fireBlock(root, clientTime)
	end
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
	sendTouch(payload)
	disarmOnOwnTouch(payload.kind, payload.clientTime) -- R-098 / R-100
	reportRequest(payload.kind, 1, 1, nil, clientTime)
	local old = BallRenderer:GetTrajectory()
	if old and clientTime > old.t0 then
		local predicted = TouchMath.buildDive(old, clientTime, TouchMath.blockerSide(root.CFrame))
		predictTouch(predicted, clientTime, payload.kind)
	end
end

-- T-024: every frame while the dive's hit window is open, fire once when the drawn ball enters the dive box.
local function stepDive()
	if diveFired or not DiveMath.inHitWindow(GameClock.now(), diveAt, DiveMath.playerExtraWindow(false)) then
		return
	end
	if InputLogic.setHoldsDive(st) then
		return -- T-096 part 2: a set is charging / armed; the diving set replaces the automatic pop
	end
	local _, root = getHumanoid()
	local ballPos = BallRenderer:GetBallPosition()
	if not root or not ballPos then
		return
	end
	local from = BallRenderer:GetRelativeMoveStart(root.Position) or ballPos -- R-046: body-relative
	local fraction = TouchMath.diveSweepFraction(from, ballPos, root.CFrame, hitboxMult(), 0)
	if not fraction then
		return
	end
	local clientTime = entryServerTime(fraction)
	if not DiveMath.inHitWindow(clientTime, diveAt, DiveMath.playerExtraWindow(false)) then
		return
	end
	diveFired = true
	print(string.format("[NET] Dive touch %.3f s into the dive", clientTime - (diveAt :: number)))
	fireDive(root, clientTime)
end

-- T-019: LMB released while charging (InputLogic already ended the charge): fire now (and swing) or arm the buffer.
-- T-187 item 4: an armed release holds the cocked pose (CharacterController reads GetArmedSpike) and swings when the
-- buffer fires or expires (stepSpike), so a 0.5 s early release no longer finishes the swing before the ball arrives.
local function releaseSpike(): (ReleaseOutcome, number?)
	local _, root = getHumanoid()
	if not root then
		return nil
	end
	local charge = TouchMath.spikeCharge(GameClock.localNow() - st.spikeChargeStart)
	local feint = st.spikeFeint
	if ownTouchDrop(if feint then "Feint" else "Spike", GameClock.now()) then
		return nil -- R-086: not armed either
	end
	local fireAt = immediateServerTime(spikeFraction(root, true) ~= nil, spikeFraction(root)) -- R-130
	if PressAck.spikeOnRelease(fireAt ~= nil) == "swing" then
		ActionController.PoseEvent:Fire(if feint then "Feint" else "Spike")
	end
	if fireAt then
		fireSpike(root, charge, feint, fireAt)
		return "fired", charge
	end
	local t = GameClock.localNow()
	armedSpike =
		{ expires = t + Tune.get("Spike.BufferTime"), releasedAt = t, charge = charge, feint = feint }
	return "armed", charge
end

-- InputLogic already ended the receive charge. T-187 item 4: returns what the release did (ackPress).
local function releaseReceive(): (ReleaseOutcome, number?)
	local _, root = getHumanoid()
	if not root then
		return nil
	end
	local charge = receiveCharge()
	if ownTouchDrop("Receive", GameClock.now()) then
		return nil -- R-086: not armed either
	end
	local fireAt = immediateServerTime(receiveBoxFraction(root, true) ~= nil, receiveBoxFraction(root)) -- R-130
	if fireAt then
		fireReceive(root, charge, fireAt)
		return "fired", charge
	end
	-- T-133: the ball already left the box; a release within Receive.LateGrace of its last drawn time in the box still
	-- receives (players only: the client is always a player).
	local last = lastReceiveInside
	local releaseT = GameClock.now()
	local lateAt = if last and last.traj == BallRenderer:GetTrajectory()
		then TouchMath.lateReceiveFire(last.t, releaseT, TouchMath.receiveLateGrace(false))
		else nil
	if last and lateAt then
		print(string.format("[NET] Receive late grace: release %.3f s after the box", releaseT - last.t))
		-- R-169 (A-125): the send decision above is unchanged; the prediction starts at the contact the server finds
		-- (same scan, box, Net.HitTolerance), not at the frame-dependent box exit.
		local drawnPath = last.traj
		local predictAt, found = last.t, false
		if drawnPath then
			predictAt, found =
				TouchMath.lateReceivePredictAt(drawnPath, last.t, releaseT, root.CFrame, hitboxMult())
		end
		if not found then
			print("[NET] Receive late grace: no tolerant contact, predicting at the box exit")
		end
		fireReceive(root, charge, lateAt, nil, predictAt)
		return "fired", charge
	end
	-- T-021: not in the box yet -> arm. A ball that has already passed never enters again, so that is still a whiff
	-- (R-130: also one that left the box on the last drawn move, before the release).
	local t = GameClock.localNow()
	armedReceive = { expires = t + Tune.get("Receive.BufferTime"), releasedAt = t, charge = charge }
	return "armed", charge
end

-- T-096 part 2: the set key was released (InputLogic already ended the charge; setChargeStart / setBack still hold
-- it). In the box -> fire now; otherwise arm for Set.BufferTime (T-021). T-187 item 4: returns what it did (ackPress).
local function releaseSet(): (ReleaseOutcome, number?)
	local _, root = getHumanoid()
	if not root then
		return nil
	end
	local t = GameClock.localNow()
	local charge = TouchMath.setCharge(t - st.setChargeStart)
	local back = st.setBack
	if ownTouchDrop("Set", GameClock.now()) then
		return nil -- R-086: not armed either
	end
	local fireAt = immediateServerTime(setBoxFraction(root, true) ~= nil, setBoxFraction(root)) -- R-130
	if fireAt then
		fireSet(root, back, charge, fireAt)
		return "fired", charge
	end
	InputLogic.armSet(st, t, charge, back, Tune.get("Set.BufferTime"))
	return "armed", charge
end

-- R-035: the standing root Y our toss is built at, the server's way (ServeService groundedRoot): a ray down hip + half +
-- Serve.TossGroundSlack from our root, characters and bot rigs excluded, collidable parts only.
local function tossStandY(humanoid: Humanoid, root: BasePart): number
	local hip, half = humanoid.HipHeight, root.Size.Y / 2
	local exclude: { Instance } = {}
	for _, p in Players:GetPlayers() do
		if p.Character then
			table.insert(exclude, p.Character)
		end
	end
	local bots = Workspace:FindFirstChild("NetBots")
	if bots then
		table.insert(exclude, bots)
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = exclude
	params.RespectCanCollide = true
	local origin = root.Position
	local hit = Workspace:Raycast(
		origin,
		Vector3.new(0, -(hip + half + Tune.get("Serve.TossGroundSlack")), 0),
		params
	)
	return TouchMath.tossStandY(origin.Y, if hit then hit.Position.Y else nil, hip, half)
end

-- T-072: carry out what InputLogic decided (sends, fires / arms, poses, logs).
local function applyEffects(fx: { string })
	for _, e in fx do
		if e == "TossJump" or e == "TossFloater" then
			-- R-043: our root + press time, so the server builds the toss where we stand and face.
			local tossHumanoid, tossRootPart = getHumanoid()
			if tossHumanoid and tossRootPart then
				local jump = e == "TossJump"
				local payload: Types.ServeTossPayload = {
					kind = if jump then "Jump" else "Floater",
					clientTime = GameClock.now(),
					root = tossRootPart.CFrame,
				}
				tossRemote:FireServer(payload) -- T-048 / T-049
				print(`[NET] Serve toss sent ({payload.kind})`)
				-- R-035: draw the toss now, the server's builder from our root at the press (it starts there too).
				BallRenderer:PredictToss(
					TouchMath.buildToss(
						payload.root,
						tossStandY(tossHumanoid, tossRootPart),
						payload.kind,
						payload.clientTime
					),
					payload.clientTime,
					if jump then "JumpToss" else "Toss"
				)
				ActionController.PoseEvent:Fire(if jump then "JumpServeToss" else "ServeToss") -- T-070
			end
		elseif e == "PracticeToss" then
			-- T-134: straight up from the held ball's spot on the palm, apex by the charge; drawn here, nothing sent
			local _, practiceRoot = getHumanoid()
			if practiceRoot then
				local charge = st.practiceTossCharge
				local hand = TouchMath.serveCarryPoint(practiceRoot.CFrame)
				BallRenderer:TossPractice(SelfToss.build(hand, charge, GameClock.now()))
				ActionController.PoseEvent:Fire("ServeToss") -- the floater toss motion (T-070)
				print(
					string.format(
						"[NET] Practice ball tossed (charge %.2f, apex %.1f studs above the hand)",
						charge,
						SelfToss.height(charge)
					)
				)
			end
		elseif e == "TryServe" then
			ackPress(e, tryServe()) -- T-048; T-187 item 4
		elseif e == "ReceiveStart" then
			armedReceive = nil -- a new charge replaces an armed release
		elseif e == "ReceiveRelease" then
			ackPress(e, releaseReceive()) -- T-187 item 4
		elseif e == "SpikeStart" then
			armedSpike = nil
		elseif e == "SpikeStartTakeoffPress" then
			armedSpike = nil
			print("[NET] Spike charge from a press inside our take-off") -- R-029
		elseif e == "SpikeFromTakeoff" then
			armedSpike = nil
			print(string.format("[NET] Spike charge from take-off at %.3f", st.spikeChargeStart)) -- T-052
		elseif e == "SpikeRelease" then
			ackPress(e, releaseSpike()) -- T-187 item 4
		elseif e == "SpikeCancel" then
			print("[NET] Spike charge cancelled: landed")
		elseif e == "Feint" then
			print("[NET] Spike charge -> Feint")
		elseif e == "SetRelease" then
			ackPress(e, releaseSet()) -- T-096 part 2; T-187 item 4
		elseif e == "SetCancel" then
			print("[NET] Set cancelled: the dive's hit window closed")
		elseif e == "ReceiveCancel" then
			print("[NET] Receive charge dropped: the jump press ended the stance") -- T-255 part C (1c)
		elseif e == "ReceiveZero" or e == "SetZero" then
			print(`[NET] {e}: released at 0 charge, nothing sent`) -- T-255 part C (1d)
		elseif e == "DropArmed" then
			-- R-115: a forced release (menu / Spectator / focus loss / lock / rebind): no armed touch survives it
			armedReceive = nil
			armedSpike = nil
			armedServe = nil
			disarmed = nil
		elseif e == "DiveResume" then
			print(
				string.format(
					"[NET] Dive over: held block %s, held LMB %s",
					tostring(st.blockHeld),
					tostring(st.lmbHeldFromGround)
				)
			)
		end
	end
end

-- T-019: an armed spike fires when the ball enters the sphere (entry time interpolated inside the frame like the
-- receive); running out of buffer or landing first is a whiff. (The landing cancel of a running charge is in
-- InputLogic.step.)
local function stepSpike(t: number, frameStart: number)
	local a = armedSpike
	if not a then
		return
	end
	local floorCancels = InputLogic.spikeFloorCancels(st, env())
	local _, root = getHumanoid()
	if not root or floorCancels then
		armedSpike = nil
		armedSpikeSwing(a, "landed") -- T-187 item 4: the cocked hold drops with the landing, no swing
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
		armedSpikeSwing(a, "fire") -- T-187 item 4: the held cock swings now; the send's contact jump times the hand
		fireSpike(
			root,
			a.charge,
			a.feint,
			entryServerTime(fraction :: number),
			(enteredAt :: number) - a.releasedAt
		)
	elseif t > a.expires then
		armedSpike = nil
		armedSpikeSwing(a, "expired") -- T-187 item 4: the window ran out: swing into the whiff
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
	local receiveFraction = receiveBoxFraction(root)
	if receiveFraction then
		lastInside.Receive = t
		local _, toTime = BallRenderer:GetBallTimes()
		lastReceiveInside = {
			t = if receiveBoxFraction(root, true) and toTime
				then toTime
				else entryServerTime(receiveFraction),
			traj = BallRenderer:GetTrajectory(),
		}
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

-- T-067: the hitter's spike is used up by their Stillpoint (picked, or lost at the timeout): forget the running
-- charge / buffers. R-129: due at untilT (when InputController stops deferring), not when the attribute arrives.
local function resetHitter()
	hitter = TechniqueMath.hitterIdle()
	InputLogic.reset(st)
	armedReceive = nil
	armedSpike = nil
	armedServe = nil
	disarmed = nil
end

local function resetHitterIfDue()
	local frozen = GameClock.isFrozen()
	if frozen and hitter.wasHitter then
		hitter.sawFrozen = true
	end
	if TechniqueMath.hitterResetDue(hitter, frozen, GameClock.realNow()) then
		resetHitter()
	end
end

-- T-021: every frame, fire an armed receive / set the moment the ball enters its hitbox, or let it expire.
-- The receive entry time is interpolated inside the frame (previous step -> now, by the swept-hit fraction), so a ball
-- that entered before the arm expired still counts when the frame that shows it comes later (low frame rates).
local function stepBuffers()
	resetHitterIfDue() -- R-129
	local t = GameClock.localNow()
	local frameStart = lastStepClock
	lastStepClock = t
	local gameNow = GameClock.now()
	local gameFrameStart = lastGameNow or gameNow
	lastGameNow = gameNow
	if GameClock.isFrozen() then
		return -- T-067: nothing is armed / fired / auto-sent during a Stillpoint freeze (the clock stands still too)
	end
	-- T-072: landing bookkeeping (R-029), landing cancel, dive-end resume, held-LMB receive charge.
	applyEffects(InputLogic.step(st, env()))
	local stepHumanoid, stepRoot = getHumanoid()
	if stepRoot and stepHumanoid then
		-- R-168 / R-245: the carry's airborne flag is R-073's rule (Humanoid Jumping / Freefall or FloorMaterial Air,
		-- TouchMath.airborneState) read with this frame's root, so the take-off flips on the launch frame.
		lastGroundedX = TouchMath.carryGroundedX(
			lastGroundedX,
			stepRoot.Position.X,
			TouchMath.airborneState(
				stepHumanoid:GetState().Name,
				stepHumanoid.FloorMaterial == Enum.Material.Air
			)
		)
	end
	-- T-255 part C item 3 / T-259 part C: the air lean this frame (A / D roll the body only while block is held in the
	-- air; a block release keeps the roll and the fall cap squares it; upright on the ground), before the block sweep.
	local leanA, leanD =
		TouchMath.airLeanKeys(InputController:IsSideHeld("A"), InputController:IsSideHeld("D"), st.blockHeld)
	blockLean = TouchMath.airLeanTrack(
		blockLean,
		leanA,
		leanD,
		airborne(),
		stepRoot ~= nil and stepRoot.AssemblyLinearVelocity.Y < 0,
		gameNow - gameFrameStart,
		gameFrameStart
	)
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
	local s = st.armedSet
	if s then
		local _, root = getHumanoid()
		if not root then
			st.armedSet = nil
		else
			local fraction = setBoxFraction(root)
			local verdict, enteredAt = InputLogic.bufferStep(s.releasedAt, s.expires, t, frameStart, fraction)
			if verdict == "fire" then
				st.armedSet = nil
				print(
					string.format(
						"[NET] Set buffered: ball entered %.3f s after release (charge %.2f)",
						(enteredAt :: number) - s.releasedAt,
						s.charge
					)
				)
				fireSet(
					root,
					s.back,
					s.charge,
					entryServerTime(fraction :: number),
					(enteredAt :: number) - s.releasedAt
				)
			elseif verdict == "expire" then
				st.armedSet = nil
				print(string.format("[NET] Set buffer expired after %.3f s (whiff)", t - s.releasedAt))
				reportWhiff("Set", "Set", s.releasedAt)
			end
		end
	end
end

-- T-187 item 6: a buffered or automatic fire above replaced the drawn path after BallRenderer drew this frame: redraw
-- the ball now, so the touch shows on its own frame (16.7 ms sooner at 60 fps). The R-006 order is kept.
local function stepBuffersAndRedraw()
	local serial = BallRenderer:PredictSerial()
	stepBuffers()
	if BallRenderer:PredictSerial() ~= serial then
		BallRenderer:RedrawNow()
	end
end

-- T-049: is RMB held from a jump-toss press (CharacterController: not a bump stance)?
function ActionController:IsTossRmbHeld(): boolean
	return st.tossRmbHeld
end

-- T-023: RMB held with block intent (pressed while no spike charge ran). Sent as Net.ActionState.blocking.
-- R-140: CharacterController:Start hands its flushFlags here (it requires us, so we can't require it back).
function ActionController:SetFlagFlush(fn: () -> ())
	flagFlush = fn
end

-- T-255 part C (1c): CharacterController:Start hands its "jump charge running" read here (no stance from the Space
-- press on).
function ActionController:SetJumpChargeProbe(fn: () -> boolean)
	jumpChargeProbe = fn
end

-- T-255 part C (1e): do we hold the serve ball (the R-127 toss latch counted: a toss we sent isn't held)? No jump then.
function ActionController:HoldsServe(): boolean
	return InputLogic.holdsServe(st, env())
end

function ActionController:IsBlockHeld(): boolean
	return st.blockHeld
end

-- T-023: is the local block box active (held, airborne, within Block.MaxNetDistance of the net)?
function ActionController:IsBlockActive(): boolean
	local _, root = getHumanoid()
	return blockActiveNow(root)
end

-- T-109 part 2: the air lean (a fraction of Block.LeanAngle: -1 = full A, 0 = upright, +1 = full D; T-255 part C item 3 /
-- T-259: rolled only while block is held, kept after a release), as the Block request and RootReport send it, and the game time its direction began (nil while
-- upright). BodyAnimator rolls the body by it; the visualizer rolls the block box.
function ActionController:GetBlockLean(): (number, number?)
	return blockLean.side, blockLean.at
end

-- T-024: CharacterController started a dive at server time `at` along horizontal `dir`: drop every charge / armed
-- release, and arm the dive box for this dive.
function ActionController:StartDive(at: number, dir: Vector3)
	diveAt = at
	diveDir = dir
	diveFired = false
	diveSetClientTime = nil
	armedReceive = nil
	armedSpike = nil
	armedServe = nil
	disarmed = nil -- R-100: a reject after the dive start restores nothing
	InputLogic.onDiveStart(st) -- T-096 part 2: keeps a set charge / armed set (diving set)
end

-- R-040: the server refused our dive (CharacterController already ended the lunge): no dive box, no dive touch; the
-- dive is over now, so InputLogic's dive-end resume runs next frame (the same exit as a normal dive end).
function ActionController:CancelDive()
	diveAt = nil
	diveFired = true
	diveSetClientTime = nil
end

-- T-052: CharacterController released our charged jump at os.clock `at` (the take-off frame). LMB held since the ground
-- and not used by a ground action -> the spike charge starts now.
function ActionController:OnTakeoff(at: number)
	resetHitterIfDue() -- R-129
	applyEffects(InputLogic.onTakeoff(st, at, env()))
end

-- T-024: is the local dive running (lunge or recovery)? Movement, jumps and other touches are locked while it is.
function ActionController:IsDiving(): boolean
	return diving()
end

-- T-024: is the local dive box active (lunge + Dive.HitWindowAfter + T-133's Dive.PlayerExtraWindow)?
function ActionController:IsDiveBoxActive(): boolean
	return DiveMath.inHitWindow(GameClock.now(), diveAt, DiveMath.playerExtraWindow(false))
end

-- T-044: is a set press armed right now (BodyAnimator holds the "under the ball" pose while it is)?
-- T-096 part 2: also while the set charge runs (F / R held).
function ActionController:IsSetArmed(): boolean
	return st.armedSet ~= nil or st.setCharging
end

-- T-201: the Zone hitbox multiplier our hit tests use right now (1, or Zone.HitboxMultiplier while Zone is active);
-- ReceiveRingController grades the perfect zone with it.
function ActionController:GetHitboxMult(): number
	return hitboxMult()
end

-- T-021: is a receive release armed right now (HitboxVisualizer pulses the receive box while it is)?
function ActionController:IsReceiveArmed(): boolean
	return armedReceive ~= nil
end

-- T-202 part 2c: the seconds our armed receive release still waits for the ball (Receive.BufferTime from the release),
-- nil when none is armed. BodyAnimator aims the receive pose at the box entry inside that window: the press fires there.
function ActionController:GetArmedReceiveLeft(): number?
	local r = armedReceive
	if not r then
		return nil
	end
	return math.max(r.expires - GameClock.localNow(), 0)
end

-- T-025: the running receive / spike charge for the HUD: ("Spike" | "Feint", charge) while a spike charge runs (a
-- feint once RMB converted it), ("Receive", charge) while a receive charge runs, else (nil, 0).
function ActionController:GetCharge(): (string?, number)
	if st.spikeCharging then
		return if st.spikeFeint then "Feint" else "Spike",
			TouchMath.spikeCharge(GameClock.localNow() - st.spikeChargeStart)
	end
	if st.receiveCharging then
		return "Receive", receiveCharge()
	end
	if st.setCharging then
		return "Set", InputLogic.setChargeAt(st, GameClock.localNow()) -- T-096 part 2
	end
	if st.practiceCharging and BallRenderer:IsPracticeHold() then -- R-240 item 3: only while the ball is in the hand
		return "Toss", InputLogic.practiceChargeAt(st, GameClock.localNow()) -- T-134: the practice ball toss
	end
	return nil, 0
end

-- T-187 item 4: the armed spike / feint release waiting for the ball, ("Spike" | "Feint", its charge), else (nil, 0).
-- CharacterController keeps the cocked SpikeCharge hold up while it is armed; the HUD keeps the charge bar up.
function ActionController:GetArmedSpike(): (string?, number)
	local a = armedSpike
	if not a then
		return nil, 0
	end
	return if a.feint then "Feint" else "Spike", a.charge
end

-- T-187 item 4: any armed touch release waiting for the ball (spike / feint > receive > set) and its released charge,
-- else (nil, 0): the HUD keeps the charge bar up at that charge until the touch fires or whiffs.
function ActionController:GetArmed(): (string?, number)
	local kind, charge = ActionController:GetArmedSpike()
	if kind then
		return kind, charge
	end
	local r = armedReceive
	if r then
		return "Receive", r.charge
	end
	local set = st.armedSet
	if set then
		return "Set", set.charge
	end
	return nil, 0
end

-- R-019: os.clock the running spike / feint charge started at (the take-off clock for LMB held from the ground), nil
-- when no spike charge runs. BodyAnimator starts the cocking blend from this clock, not from the frame it notices.
function ActionController:GetSpikeChargeStart(): number?
	return if st.spikeCharging then st.spikeChargeStart else nil
end

-- T-027: os.clock of the last touch sent while exhausted (power < full), nil = none yet (HUD stamina flash).
function ActionController:GetLastWeakTouch(): number?
	return lastWeakTouchAt
end

-- R-128: apply the server's answer to a pending diving set (DiveMath.afterSetAnswer).
local function answerDiveSet(answer: DiveMath.SetAnswer)
	local after = DiveMath.afterSetAnswer({ fired = diveFired, setClientTime = diveSetClientTime }, answer)
	if after.fired ~= diveFired then
		print("[NET] Diving set rejected: the dive's pop is back")
	end
	diveFired = after.fired
	diveSetClientTime = after.setClientTime
end

local function onRejected(payload: Types.TouchRejectedPayload)
	print(`[NET] Touch rejected {payload.kind}: {payload.reason}`)
	if type(payload) == "table" and (payload.kind == "Toss" or payload.kind == "JumpToss") then
		ActionController.TossRefused:Fire() -- R-035 / R-139: the toss pose ends at once (BodyAnimator)
	end
	if type(payload) == "table" and type(payload.clientTime) == "number" then
		restoreDisarmed(payload.clientTime, tostring(payload.kind)) -- R-100
		answerDiveSet({ accepted = false, kind = tostring(payload.kind), clientTime = payload.clientTime })
	end
end

-- R-100: the server's answer to the disarming touch (our UserId, requestTime = its clientTime) means it was accepted:
-- the cleared buffers stay cleared.
local function onTrajectory(payload: Types.BallTrajectoryPayload)
	if
		type(payload) == "table"
		and payload.toucher == player.UserId
		and type(payload.requestTime) == "number"
	then
		answerDiveSet({ accepted = true, kind = tostring(payload.kind), clientTime = payload.requestTime })
	end
	local d = disarmed
	if
		d
		and type(payload) == "table"
		and payload.requestTime == d.clientTime
		and payload.toucher == player.UserId
	then
		disarmed = nil
	end
end

function ActionController:Init()
	requestRemote = Net.TouchRequest()
	tossRemote = Net.ServeToss()
	techniqueRemote = Net.TechniqueRequest()
end

-- T-067: Technique slot 1 (Stillpoint) pressed. The server judges it like a spike contact at the drawn ball's time
-- (TechniqueService). Presses during a freeze never get here (InputController drops them). R-038 (A-110 §3): when the
-- local checks pass (airborne, the drawn ball inside the spike sphere x Zone now, cooldown mirror, not frozen) the
-- freeze is predicted at once (FreezeController:Predict); the request is sent either way.
local function requestTechnique(slot: number)
	local _, root = getHumanoid()
	if not root then
		return
	end
	local clientTime = entryServerTime(1)
	local payload: Types.TechniqueRequestPayload = {
		slot = slot,
		clientTime = clientTime,
		root = root.CFrame,
	}
	if slot == 1 and Config.Techniques.StillpointEnabled then
		FreezeController:Predict(clientTime, {
			alive = true,
			airborne = airborne(),
			frozen = GameClock.isFrozen(),
			ballInside = spikeFraction(root, true) ~= nil,
			cooldownReady = true, -- FreezeController's mirror decides
		})
	end
	techniqueRemote:FireServer(payload)
end

-- T-134: one PracticeBall (B) press -> SelfToss.press: give / remove the practice ball, or refuse with a reason.
local lastPracticePress: number? = nil
local function pressPracticeBall()
	local _, root = getHumanoid()
	local now = GameClock.localNow()
	local result = SelfToss.press({
		now = now,
		lastPressAt = lastPracticePress,
		active = BallRenderer:IsPracticeActive(),
		hasRoot = root ~= nil,
		holdingServe = holdingServe(),
		ballLive = BallRenderer:IsMatchBallLive(),
		diving = diving(),
	})
	if result == "ignored" then
		return
	end
	lastPracticePress = now
	if result == "give" then
		BallRenderer:GivePracticeBall()
	elseif result == "remove" then
		st.practiceCharging = false
		BallRenderer:RemovePracticeBall()
	else
		print(`[NET] Practice ball refused: {result}`)
	end
end

function ActionController:Start()
	Net.TouchRejected().OnClientEvent:Connect(onRejected)
	Net.BallTrajectory().OnClientEvent:Connect(onTrajectory) -- R-100
	Net.PlayerState().OnClientEvent:Connect(function(payload: Types.PlayerStatePayload)
		zoneUntil = if type(payload.zoneUntil) == "number" then payload.zoneUntil else nil
		stamina = payload.stamina
		receiveSeed = payload.receiveSeed -- T-193 (validated per use by ReceiveSeed.predict)
		receiveCount = payload.receiveCount
	end)

	InputController.Changed:Connect(function(action, isDown, tag)
		resetHitterIfDue() -- R-129: before a release that InputController no longer defers (past untilT)
		if action == "PracticeBall" then
			if isDown and tag ~= "forced" then
				pressPracticeBall() -- T-134
			end
			return
		end
		if action == "Technique1" then
			if isDown then
				requestTechnique(1)
			end
			return
		end
		-- T-072: decisions in InputLogic; R-115: a "forced" release cancels the charges instead of touching
		applyEffects(InputLogic.onEvent(st, action, isDown, tag, env()))
	end)
	-- T-067 / R-129: remember our freeze (resetHitterIfDue runs the reset at untilT); the Changed(false) reset covers
	-- the pick (an early unfreeze), before InputController delivers the LMB release held back during the freeze.
	Net.Freeze().OnClientEvent:Connect(function(payload: Types.FreezePayload)
		if type(payload) == "table" and payload.active == true then
			hitter = {
				wasHitter = payload.hitterId == player.UserId,
				untilT = if type(payload.untilT) == "number" then payload.untilT else nil,
				sawFrozen = GameClock.isFrozen(),
			}
		end
	end)
	GameClock.Changed:Connect(function(frozen: boolean)
		if frozen then
			hitter.sawFrozen = true
		elseif hitter.wasHitter then
			resetHitter() -- the pick case (an early unfreeze before untilT)
		end
	end)
	-- T-067: the server's verdict on every technique press (readout line in the client console too).
	Net.TechniqueResult().OnClientEvent:Connect(function(payload: Types.TechniqueResultPayload)
		if
			type(payload) == "table"
			and payload.kind == nil -- R-041: pick answers are StillpointController's
			and type(payload.result) == "string"
			and type(payload.cooldownLeft) == "number"
		then
			print(TechniqueMath.readout(payload.result, payload.cooldownLeft))
		end
	end)

	-- After BallRenderer has drawn this frame's ball (see BallRenderer.RenderPriority).
	RunService:BindToRenderStep(
		"NetActionBuffers",
		BallRenderer.RenderPriority + 1,
		PerfProbe.wrap("ActionController.stepBuffers", stepBuffersAndRedraw)
	)

	player.CharacterAdded:Connect(function()
		ActionController:DropAll()
	end)
end

-- R-115: everything back to idle with no touch sent (every charge, every armed buffer, the block latch): a new
-- character, and SpectatorController on entering the Spectator role.
function ActionController:DropAll()
	InputLogic.reset(st)
	armedReceive = nil
	armedSpike = nil
	armedServe = nil
	disarmed = nil
	blockLatched = false
	blockLean = { side = 0 }
	diveAt = nil
	diveSetClientTime = nil
	lastGroundedX = nil -- R-168: a new character has not been seen grounded yet
	BallRenderer:RemovePracticeBall() -- T-134: a new character / the Spectator role ends the practice ball
end

return ActionController
