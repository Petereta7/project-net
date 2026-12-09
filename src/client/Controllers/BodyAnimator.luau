--!strict
-- BodyAnimator (T-044): procedural full-body poses for every character (docs/ANIMATION_RESEARCH.md §10 / §11), written
-- into the R15 joints' Transform every RunService.PreSimulation. The Animator writes Transform after PreAnimation and
-- before PreSimulation, and the engine applies Transforms as a batch after PreSimulation (create.roblox.com Motor6D
-- .Transform "Timing"), so PreSimulation is the documented place to override Roblox's walk / idle animation.
-- Cosmetic and client-only: no gameplay reads these poses.
--
-- Layers, per character, every frame:
--   1. Hold pose (continuous), from the character's net pose (PoseMath.NetPoses): the local player's comes from
--      CharacterController:GetNetPose() at once; everyone else's from the character attributes NetPose / NetPoseCharge
--      (PlayerStateService). Dive (T-106: the §10.7c pancake timeline PoseMath.diveKeys over Dive.Duration + Dive.Recovery,
--      lunge -> push-off -> kick rise -> contact -> chest lands -> slide -> kick peak -> push-up -> Ready, T-066: one smooth spline with
--      per-joint lags (Anim.DiveLags), mirrored when the ball is left of the dive line, lifted
--      by the Humanoid's dive HipHeight drop) > Recharge (T-055: + PoseMath.breathPose huffing, head down - no look-at) > Block > SpikeCharge (Airborne -> SpikeCocked x charge, T-058: pelvis + legs at full, PoseMath.spikeChargePose) > SetReady >
--      Stance (+ StanceCharge x charge) > JumpCharge (Dip x DipMinScale..1, + Approach when the charge started at
--      Anim.ApproachSpeed along the facing, T-211: + the step-close's left-leg lift over Anim.ApproachStep.PlantTime) > ServeHold (T-070: grounded with NetServeHold, ball on the left palm) > Airborne (any
--      airborne) > Ready (ball in play, standing; fades out by Anim.ReadyMaxSpeed;
--      BlockReady instead within Block.MaxNetDistance of the net) > Idle (T-059: grounded below Anim.IdleMaxSpeed,
--      the neutral pose, feet planted, so our breathing replaces Roblox's idle) > Run (T-168.2, Anim.RunCycle 1: the
--      shared/RunCycle stepped run at full weight while grounded at an Animate "Run" speed, phase from ground speed)
--      > none (Roblox's own animation). A change cross-fades over Anim.BlendIn (Anim.BlendOut back to none,
--      Anim.SpikeCockBlend into the spike cocking).
--   2. One-shot (Config.Anim.OneShots, keys + §9 per-joint delays): Receive / Set / BackSet / Spike / Feint for the
--      local player from ActionController.PoseEvent at once, for others from their touch broadcast (BallTrajectory with
--      toucher + requestTime; a set going backwards relative to their facing is a BackSet; T-070 serves: ServeToss /
--      JumpServeToss on their toss broadcast (kind Toss / JumpToss with a toucher), started at the release key
--      Anim.ServeTossRelease, and Serve on their floater contact); Takeoff on the local
--      Humanoid's Jumping state (R-027), for others when they leave the ground rising (JumpMath.LAUNCH_VY), once per jump
--      (BlockTakeoff for a standing jump at the net); Landing when it lands after
--      >= Anim.LandMinAir in the air (BlockLanding, arms tucked, if it blocked in that jump). SplitStep (additive) when
--      the stance starts; BlockPress (additive) on a block contact (local fireBlock / others' "Block" broadcast).
--      R-019: Takeoff / BlockTakeoff hand Waist, Neck and the arms to a SpikeCharge / Block hold (UpperBodyYieldsTo), so
--      the cocking starts on the charge-start frame even when LMB was held from the ground; the legs keep the take-off.
--   1b. T-053 shuffle steps (PoseMath.shuffle) on the legs of a moving Stance / Ready / BlockReady / SetReady hold.
--   1c. T-059 idle breathing (PoseMath.idleBreathLayer): full on Idle, half on Ready / Stance / BlockReady / SetReady
--      (amplitude settles over Anim.BlendIn, so a hold change never pops); rate from the stamina fraction (local
--      player; remotes breathe at the full-stamina rate - stamina does not replicate), phase advanced per frame from a
--      per-character offset (PoseMath.breathPhaseOffset of the character's name).
--   3. §11 layers: foot plant (grounded hold poses, unless the one-shot says FootPlant = false, which keeps its sheet
--      ankle pitch and only levels the foot sideways; a one-shot blends back into the planted hold; the approach heel plant
--      wins for Anim.HeelPlantTime), §8 clamp (PoseMath.clampPose, the cocking exception for the spike, A-068 the dive kick hip), head look-at
--      toward the drawn ball (Anim.LookWeight, smoothed at Anim.LookRate).
-- Writing: Transform = base:Lerp(pose, weight), base = the Animator's value this frame, or identity if the Animator
-- did not write this joint since our last write (so partial weights never feed back into themselves), then x the
-- additive layer (T-045 §10.8 sprint lean x PoseMath.sprintWeight, on top of Roblox's run; T-168.2: x (1 - runAmp), so
-- it gives way to the run cycle's own lean).
-- T-111 part 2b: BodyAnimator:SetEditorPose(name) holds the local character in that pose for the hitbox editor (any
-- server where the editor runs; same "Force:<name>" hold as below, DiveContact lifted like a real dive).
-- Studio only: a character attribute "NetAnimForce" = a Config.Anim.Poses name forces that pose (captures / T-046);
-- "NetAnimShot" = a Config.Anim.OneShots name starts that one-shot once (the attribute is cleared when it starts), played at
-- "NetAnimShotSpeed" x (default 1; < 1 = slow motion, so the T-046 harness can sample the §9 chain finely).
-- "NetAnimForce" = "SpikeCharge" forces the cocking blend at "NetAnimForceCharge" (0..1, default 1) - R-018 blend captures.
-- "NetAnimShot" = "Dive" / "DiveLeft" plays the §10.7c dive timeline (right / left reach) as a one-shot, without the lunge.
--
-- T-087 spec 1 (AnimSource): every per-character input (root, velocity, airborne, the Net* pose attributes, the game
-- clock, HipHeight) is read through the character's AnimSource. Live characters get a LiveSource (below: exactly the
-- reads this file made before); replay rigs (ReplayController, Workspace.ReplayStage) get an AnimSource.replay at the
-- shown frame and run the remote-character path (isLocal = false), touches from the recorded trajectory events.
-- Replay rigs are stepped once per recorded frame with the recorded gameT / dt (ReplayShow), not per render frame, so
-- a frame range played twice writes the same Transforms; a seek re-simulates from AnimSource.prerollStart.
-- Live-only reads (the Studio harness attributes, the local player's controllers) stay inside the `live` blocks /
-- `isLocal` branches; tests/AnimSource.spec.luau checks the rest of the file reads only the source.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local AnimCheckpoint = require(ReplicatedStorage.Shared.AnimCheckpoint)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local AnimStateBook = require(ReplicatedStorage.Shared.AnimStateBook)
local AnimSource = require(ReplicatedStorage.Shared.AnimSource)
local ArmReach = require(ReplicatedStorage.Shared.ArmReach)
local Avatar = require(ReplicatedStorage.Shared.Avatar)
local BallSim = require(ReplicatedStorage.Shared.BallSim)
local BlockMotion = require(ReplicatedStorage.Shared.BlockMotion)
local BlockReveal = require(ReplicatedStorage.Shared.BlockReveal)
local Config = require(ReplicatedStorage.Shared.Config)
local Court = require(ReplicatedStorage.Shared.Court)
local FeedbackMath = require(ReplicatedStorage.Shared.FeedbackMath)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local HighReceive = require(ReplicatedStorage.Shared.HighReceive)
local SetDrive = require(ReplicatedStorage.Shared.SetDrive)
local HitStop = require(ReplicatedStorage.Shared.HitStop)
local PressAck = require(ReplicatedStorage.Shared.PressAck)
local ReceiveContact = require(ReplicatedStorage.Shared.ReceiveContact)
local ReceiveRecoil = require(ReplicatedStorage.Shared.ReceiveRecoil)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local FloorGuard = require(ReplicatedStorage.Shared.FloorGuard)
local JointWriter = require(ReplicatedStorage.Shared.JointWriter)
local JumpMath = require(ReplicatedStorage.Shared.JumpMath)
local Net = require(ReplicatedStorage.Shared.Net)
local PoseGuard = require(ReplicatedStorage.Shared.PoseGuard)
local PoseMath = require(ReplicatedStorage.Shared.PoseMath)
local RunCycle = require(ReplicatedStorage.Shared.RunCycle)
local SplitStepCue = require(ReplicatedStorage.Shared.SplitStepCue)
local RunSmear = require(ReplicatedStorage.Shared.RunSmear)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local Zone = require(ReplicatedStorage.Shared.Zone)
local ActionController = require(script.Parent.ActionController)
local BallRenderer = require(script.Parent.BallRenderer)
local BotLocomotion = require(script.Parent.BotLocomotion)
local CharacterController = require(script.Parent.CharacterController)
local ContactFeedback = require(script.Parent.ContactFeedback)
local RunSmearView = require(script.Parent.Parent.RunSmearView)
local SpikeFx = require(script.Parent.SpikeFx)

local ANIM = Config.Anim
local HEAD_HEIGHT = 1.5 -- studs above the root part the eyes sit (look-at origin; R15 default scale)
local EMPTY: PoseMath.JointPose = table.freeze({})
local LEG_JOINTS = { "LeftHip", "LeftKnee", "LeftAnkle", "RightHip", "RightKnee", "RightAnkle" }
local WRITE_EPSILON = 1e-3 -- CFrame.FuzzyEq tolerance: "the joint still holds what we wrote last frame"
local SERVE_HOLD_ATTRIBUTE: AnimSource.AttrName = "NetServeHold" -- T-070: set by ServeService while the character holds the serve ball
-- R-035: the server refused our serve toss (ActionController.TossRefused); the local toss pose ends on the next step.
local ownTossRefused = false
-- R-199: the local player's round trip in s for PoseMath.tossRefuseGrace. Player:GetNetworkPing's doc page gives no
-- description (units / one-way vs round trip not stated); it is read as seconds and taken as ONE-WAY, so the round
-- trip is 2x it: if it is really the round trip, the lost-message fallback only gets longer (safe side). 0 on error.
local function ownRoundTrip(): number
	local ok, ping = pcall(function()
		return Players.LocalPlayer:GetNetworkPing()
	end)
	return if ok and type(ping) == "number" then 2 * ping else 0
end

type Pose = PoseMath.Pose
-- add: applied on top of the result (Transform x add), e.g. sprint lean. rootPre (T-109 part 2): the Root joint's
-- Transform is pre-multiplied by it (the whole-body block lean, leanRootPre), after every other layer.
-- A-154: `legW` (optional) = the weight of Root and the legs when it differs from the upper body's `w`
-- (PoseMath.jointWeight); nil = every joint at `w`.
type Layer = {
	pose: Pose,
	w: number,
	legW: number?,
	add: Pose?,
	rootPre: CFrame?,
	recoilArms: Pose?, -- T-202 part 2c item 8: the Receive recoil's arms, added after the platform IK (stepCharacter)
}
type OneShotDef = {
	Duration: number,
	Easing: string?,
	FootPlant: boolean?,
	LegsToRun: boolean?, -- A-250: a landing shot whose Root + legs hand over to a run start (Anim.LandRun)
	PinFeet: boolean?, -- T-181 part 3: the soles stay where the shot started (from a planted hold)
	Additive: boolean?,
	Cocking: boolean?,
	Keys: { { t: number, pose: string, Easing: string? } }, -- T-181 part 2: Easing = this key's segment
	Delays: { [string]: number }?,
	Ends: { [string]: number }?,
	Slerp: { [string]: boolean }?, -- R-018: joints rotated along the shortest arc
	Spline: { [string]: number }?, -- T-066: sample as a smooth spline (PoseMath.sampleSpline) with these per-joint lags
	UpperBodyYieldsTo: { [string]: boolean }?, -- R-019: holds that own Waist / Neck / arms while this shot runs
	-- T-071: keys whose pose is scaled from another pose by a Tune weight (PoseMath.exaggerate)
	Exaggerate: { [string]: { from: string, tune: string } }?,
	-- R-034: post-contact keys fitted to the air left (PoseMath.fitKeysToAir); R-228 Tuck / Hold: the unfold paced
	-- A-246 After / Settle: the settle into the key after the unfold, against these poses, paced too
	FitToAir: {
		Contact: string,
		Unfold: string,
		Tuck: string?,
		Hold: string?,
		After: string?,
		Settle: { string }?,
	}?,
	FastJoints: { [string]: string }?, -- T-077: joint -> Tune key of its travel speed (PoseMath.jointTimeFast)
	FastJointsScaleDelays: boolean?, -- T-078: the FastJoints' delays divide by the speed too (PoseMath.fastFinishes)
	FastUntil: string?, -- A-246: the key where the FastJoints' speed-up ends (then the shot's own clock)
}
-- mirror: play the poses mirrored (left-reach dive); fixed: keys are in seconds as given (no Tune duration scaling).
-- speed: Studio-only playback rate (NetAnimShotSpeed), 1 when nil.
type OneShot = {
	name: string,
	def: OneShotDef,
	start: number,
	from: Layer,
	mirror: boolean?,
	fixed: boolean?,
	speed: number?,
	keys: { PoseMath.NamedKey }?, -- R-034: this play's keys when fitted to the air left (else def.Keys)
	dialScale: number?, -- R-034: x the Exaggerate dials for this play (1 when nil)
	stop: HitStop.Stop?, -- T-162: this play's hit-stop (the contact pose held a few frames; shared/HitStop)
	scaledKeys: { [string]: Pose }?, -- T-181 part 2: key name -> this play's pose (the landing scaled by its impact)
	landRun: number?, -- A-250: the legs' handover weight to the hold under a run start (LegsToRun shots)
	landLegs: Pose?, -- A-250: the planted legs on the handover's first frame (PoseMath.handLegs `frozen`)
	landW: number?, -- A-250: their leg weight then (`w0`)
	prevLegs: Pose?, -- A-250: last frame's planted shot pose and leg weight (the handover's start)
	prevLegW: number?,
	pin: PoseMath.FeetReach?, -- T-181 part 3: the ankles at the shot's start (PinFeet from a planted hold), nil = no pin
	recoilW: number?, -- T-198: the Receive recoil's weight (ReceiveRecoil.weight of the incoming ball speed), nil = none
	recoilOn: number?, -- T-202 part 2c item 8: the recoil's onset on the shot clock (ReceiveRecoil.onset), set on the touch's frame
	pre: number?, -- T-202 part 2c item 6: pre-started for our armed receive's contact at this live time (nil = started on a touch)
	preTraj: Trajectory.Trajectory?, -- R-212: the drawn trajectory the pre-start was timed on (a new one drops the shot)
	-- T-212 part A (additive shots): the replaced additive's last drawn delta, faded out over `carryFade` s
	-- (SplitStepCue.carryWeight), and this shot's own last drawn delta (with its carry) for the next one to fade
	carry: Pose?,
	carryFade: number?,
	lastDelta: Pose?,
}
-- T-202 part 2b: the receive body layer's inputs, kept between frames (held through the touch while it lets go).
type RcBody = {
	b: ReceiveContact.Budget,
	zones: ReceiveContact.Zones,
	bw: number, -- the body weight on the last predicted frame (the release starts from it)
	gate: number?, -- A-216 item 3: the reach gate in bw (the layer's step lift reads the ungated ramp bw / gate)
	base: PoseMath.FeetPin?, -- the ankles the layer plants from (the first layered frame's)
	prev: ReceiveContact.BodyPrev?, -- last frame's shift and output (the HipSpeed / stepping-leg caps)
}

-- T-208 part A step 2: the step-shuffle being drawn (Rigid): the plan (ReceiveContact.frame's), its time 0 in live time,
-- the live time the step back starts (nil while the contact is still ahead) and the stance ankles it steps from
type RcFeet = {
	fw: ReceiveContact.Footwork,
	t0: number,
	backAt: number?,
	base: PoseMath.FeetPin?,
}

type CharState = {
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	source: AnimSource.AnimSource, -- T-087: every animation input (LiveSource or ReplaySource)
	joints: { [string]: any }, -- Motor6D or AnimationConstraint (both have Transform)
	written: { [string]: CFrame },
	drawn: { [string]: CFrame }, -- T-211 part A (Q-189): each leg joint as drawn last frame (ours or the Animator's)
	animBase: { [string]: CFrame? }, -- R-024: the Animator's value last seen per joint (PoseMath.transformBase)
	holdName: string,
	splitT0: number?, -- T-212 part A: the t0 of the opponent contact that last started a split step (SplitStepCue)
	hold: Layer,
	holdFrom: Layer,
	holdMemo: PoseMath.LerpMemo, -- T-139 step 2 (c): the finished hold blend is reused, not rebuilt each frame
	holdSwitch: number,
	holdBlend: number,
	holdK: number, -- R-220: this frame's hold blend (QuadOut eased, 1 = settled)
	holdTarget: Pose?, -- R-220: the hold's own target pose (the step-close plans from it while the blend runs)
	output: Layer,
	-- T-268 B1: this frame's pose before armReach / highReach (the receive layers not drawn in it; flight drift removed):
	-- a one-shot started while those layers are live starts from it (ReceiveContact.shotFrom), as they are drawn again on top
	baseOutput: Layer?,
	oneShot: OneShot?,
	additive: OneShot?,
	edge: PoseMath.JumpEdge, -- R-027 / R-031: take-off / landing edge state (airborne, jumpShot, blockedInAir, ...)
	approach: boolean,
	chargeStart: number,
	lookPitch: number,
	lookYaw: number,
	holdStart: number,
	breathCycle: number, -- T-055: index of the Recharge breath last started (sound once per breath)
	diveShot: OneShot?,
	diveShotFor: number?, -- R-173: the dive start (stamp) the running dive shot was built for, nil when unknown
	shufflePhase: number, -- T-053
	shuffleW: number,
	shuffleForward: number,
	shuffleRight: number,
	shuffleFeet: PoseMath.ShuffleFeet?, -- R-020: planted / swinging feet (nil while the layer is off)
	shuffleYaw: number, -- R-020: the root's heading last frame (radians, + = left)
	thigh: number, -- R-020: this rig's hip -> knee and knee -> ankle lengths (legIK)
	shin: number,
	breathPhase: number, -- T-059: idle breath phase 0..1 (advanced, never recomputed)
	breathAmp: number, -- T-059: idle breath amplitude, settling toward IDLE_BREATH_AMP[hold]
	flightStart: number, -- T-076: when this character last left the floor (the flight drift's clock)
	flightAmp: number, -- T-076: flight drift weight, settling to 1 in the air and 0 on the floor
	wasAirborne: boolean,
	flightPhase: number, -- T-076: per-character drift phase offset (cycles)
	groundY: number, -- R-034: root Y on the last grounded frame
	takeoffY: number, -- R-034: root Y at the last take-off edge (groundY then)
	takeoffRun: boolean, -- T-241: that take-off was a running jump (JumpMath.isRunning of the flat root speed then)
	takeoffBonus: number, -- T-253 part B: that jump's speed bonus (studs): its float's cut (JumpMath.floatForBonus)
	takeoffFlat: number?, -- T-253 part B: another character's flat speed at its take-off edge (nil = our own jump)
	lastBlockPressAt: number?, -- R-061: source:now() of the last BlockPress started on this character
	lastSpikeAt: number?, -- R-062: source:now() of the last Spike / Feint one-shot started on this character
	-- T-268 B3: a touchdown landing one-shot held until the airborne swing (`swing`) reaches its unfold key
	landWait: { swing: OneShot, edge: string, spiked: boolean, vy: number, untilAt: number }?,
	airVy: number, -- T-181 part 2: the root's vertical speed on the last airborne frame (the landing's impact)
	readyConn: RBXScriptConnection?, -- R-116: the live state's NetAvatarReady hook, disconnected when the state is dropped
	reachW: number, -- T-161: the arm-reach weight last applied (ArmReach.stepWeight)
	reachMode: ArmReach.Mode?, -- T-161: the contact the arms reach for
	reachBall: Vector3?, -- T-161: where the ball meets the hands (predicted, then the touch point)
	reachHit: ReachHit?, -- T-161: the contact one-shot that started (the post-contact release)
	reachSolve: { [string]: { number } }, -- T-161: last frame's solved arm angles per side (the solve's warm start)
	rc: ReceiveContact.FrameState, -- T-202 part 2a: the receive-contact prediction (spring, last tc / pc)
	rcTarget: Vector3?, -- T-202 part 2a: where the forearm platform point goes (nil = T-161's hands-on-the-ball reach)
	rcN: Vector3?, -- T-208 item 2: the platform normal with rcTarget (ReceiveContact.tilt reads it under Rigid)
	rcTc: number?, -- T-202 part 2a: the predicted contact time (drawn-path time) the step limit keys on
	-- T-202 item 7: the platform target for the ball's real centre at the contact (rcTarget follows the smoothed one), and
	-- what this body asks of the drawn ball: the platform's gap to it on path `key`, contact at `tc` (drawn clock)
	rcReal: Vector3?,
	rcNudge: { key: any, gap: Vector3, tc: number }?,
	rcBody: RcBody?, -- T-202 part 2b: the body layer's inputs (budget, zones, weight, the planted ankles it steps from)
	rcHip: Vector3?, -- T-208 part A step 1: the rigid platform's hip shift last frame (root axes; the HipStep cap's start)
	rcK: number?, -- A-217 item 3 (a): the rigid hips' kept fraction last frame (carried, |dk| <= HipSpeed dt / |want|)
	rcRoot: Vector3?, -- A-217 item 3 (b): the rigid layer's final Root offset last frame (moves <= HipStep a second)
	rcApplied: { [string]: { number } }?, -- A-217 item 3 (c): the arms' applied angles last frame (ReceiveContact.capArms)
	rcLegs: Pose?, -- A-219 (2): the rigid receive layer's drawn pose last frame (the legs' step is held from it)
	rcLayered: Pose?, -- A-219 (2): its layered pose (before the rigid hips) last frame: the legs' own step
	rcFeet: RcFeet?, -- T-208 part A step 2: the step-shuffle's feet (outlives the contact while stepping back)
	rcCommit: number?, -- A-214 item 1: live time of the receive plan's first frame
	rcLand: number?, -- A-214 item 1: live time every foot of the plan is down (ReceiveContact.tiltLand)
	rcTiltOut: number, -- A-214 item 1: the tilt's ease-out phase (ReceiveContact.tiltOut; 1 = held)
	rcHigh: HighReceive.Live?, -- T-213 part A: the hands layer over a high receive (HighReceive.frame; replaced whole)
	setDrive: SetDrive.State?, -- T-210 part A: the set's pre-contact drive (SetDrive.observe; replaced whole)
	blockOver: number, -- T-210 part A: the Block hold's drawn "over" weight (BlockMotion.stepOver; 0 off the Block hold)
	blockPress: number, -- T-210 part A: the drawn BlockPress layer weight (BlockMotion.stepPress; x blockOver)
	blockTc: number?, -- T-210 part A: live time of ArmReach's predicted block contact (nil = none)
	blockTouched: boolean, -- T-210 part A: the block touch came in this Block hold (the press stays)
	stopEase: boolean?, -- R-227: an AtTouch hit-stop held; every joint catches up <= Anim.HitStop.ReleaseRate until done
	approachEase: boolean?, -- T-211 part A (Q-189): the run -> approach charge catch-up (Anim.ApproachStep.CatchUpRate)
	diveRc: ReceiveContact.DiveState, -- T-202 part 2c item 10: the dive's forearm contact, latched once per dive shot
	diveSolve: { [string]: { number } }, -- T-202 part 2c item 10: the reaching arm's last solve (warm start, step limit)
	animator: Animator?, -- T-202 part 2a: the rig's Animator (EvaluationThrottled), found lazily
	runPhase: number, -- T-168.2: run cycle phase 0..2 (step A, step B), 0 on entering the Run hold
	runParams: RunCycle.Params?, -- T-168.2: this frame's run cycle parameters while RunCycle.active, else nil
	runAmp: number, -- T-168.2: settles to 1 in the Run hold, 0 elsewhere (the sprint lean gives way by it)
	chargeFade: true?, -- A-247: the hold blend out of JumpCharge is still running (the charge floor guard stays on)
	heldLand: number?, -- A-251: an airborne folded hold's legs' blend weight toward the flight pose (PoseMath.heldLandStep)
	runLeg: RunCycle.Leg, -- T-168.2: this rig's leg for RunCycle.drop
	floorChain: FloorGuard.Chain?, -- R-191: this rig's legs for the run's floor guard (nil if a leg part is missing)
	runScale: number, -- T-168.2: Animate's height scale (LocomotionMath's Walk / Run speeds)
	smearKind: RunSmear.Kind, -- T-168.3: the run smear this frame (RunSmear.frame; "none" unless Anim.RunSmear and the Run hold)
	smearSide: RunSmear.Side?, -- T-168.3: the streak's trailing leg / the switch's new front leg
	smearArmed: boolean, -- R-189: the Run hold has crossed a step since it was entered (a run start is no switch)
	smearView: RunSmearView.View?, -- T-168.3: live characters' pooled Beams, built on the first smear frame
	pressAck: { kind: string, at: number }?, -- T-187 item 4: the local player's last committed press (micro-pose)
	bot: number?, -- T-202 part 2c item 12: a practice bot's receive hitbox multiplier (nil = not a bot), set each frame
}
-- T-161: a contact one-shot started at `at` with the reach weight at `w0`; `pos` = the drawn ball on the first frame after.
type ReachHit = { at: number, mode: ArmReach.Mode, w0: number, pos: Vector3? }
-- T-202 part 2a: the drawn ball's path and the time on it the ball is drawn at this frame (a replay: the recorded path
-- the replay ball is drawn along, at the frame's gameT; part 2c replay path)
type DrawnPath = { traj: Trajectory.Trajectory, t: number }
-- T-202 part 2c: whose box entry the receive layer aims at (ReceiveContact.entryWindow): our armed release (the seconds
-- it still waits) or a bot (item 12: its touch lands at the entry, T-207), with that body's hitbox multiplier
type ArmedEntry = { who: ReceiveContact.EntryWho, left: number?, mult: number }

local NONE: Layer = table.freeze({ pose = table.freeze({}) :: Pose, w = 0 })

-- Config poses expanded to R15 joint names once.
local POSES: { [string]: Pose } = {}
for name, def in (ANIM.Poses :: any) :: { [string]: Pose } do
	POSES[name] = PoseMath.expand(def)
end
-- T-059 final spec: the Idle hold = the legs-apart standing pose (Poses.Idle), full weight; the breath goes on top.
local IDLE: Layer = table.freeze({ pose = POSES.Idle, w = 1 })
-- T-076 §7: the flight blend's three poses (Airborne = the apex hang).
local FLIGHT: PoseMath.FlightPoses =
	{ rise = POSES.FlightRise, hang = POSES.Airborne, fall = POSES.FlightFall }
-- R-018: the spike's slerped joints, shared by the SpikeCharge cocking blend and the Spike one-shot's whip.
local SPIKE_SLERP: { [string]: boolean }? = (ANIM.OneShots :: any).Spike.Slerp

local MIRRORED: { [string]: Pose } = {}
local function mirrored(name: string): Pose?
	local pose = POSES[name]
	if not pose then
		return nil
	end
	local m = MIRRORED[name]
	if not m then
		m = PoseMath.mirror(pose)
		MIRRORED[name] = m
	end
	return m
end

-- Hold poses whose feet are on the floor (§11 rule 1 applies).
local GROUNDED_HOLDS = {
	Ready = true,
	BlockReady = true,
	Stance = true,
	SetReady = true,
	JumpCharge = true,
	Recharge = true,
	ServeHold = true,
	Idle = true, -- T-059
}
-- T-059: the idle breath layer's amplitude per hold (others 0; Recharge keeps its own T-055 breath).
local IDLE_BREATH_AMP: { [string]: number } =
	{ Idle = 1, Ready = 0.5, Stance = 0.5, BlockReady = 0.5, SetReady = 0.5 }
-- T-187 item 4: the press acknowledgement's micro-pose per PressAck kind (Anim.PressAck.Poses), expanded once.
local PRESS_ACK_POSES: { [string]: Pose } = {}
for name, def in (ANIM.PressAck.Poses :: any) :: { [string]: Pose } do
	PRESS_ACK_POSES[name] = PoseMath.expand(def)
end
-- T-053: grounded holds whose legs shuffle-step while the character moves.
-- T-211 part A (attack_serve.md S1 a): JumpCharge too, so a charge that is not an approach (slow, backward, sideways)
-- re-steps its planted feet instead of skating in a frozen dip; an approach charge's legs belong to the step-close
-- (PoseMath.shuffleHoldOn).
local SHUFFLE_HOLDS = {
	Ready = true,
	BlockReady = true,
	Stance = true,
	SetReady = true,
	ServeHold = true,
	JumpCharge = true, -- T-211 part A
}
-- T-211 part A (S1 b): the step-close's left-leg lift (Anim.ApproachStep.Lift), expanded once.
local APPROACH_LIFT: Pose = PoseMath.expand((ANIM.ApproachStep :: any).Lift)

local BodyAnimator = {}

local player = Players.LocalPlayer
local states: { [Model]: CharState } = {}
local isStudio = RunService:IsStudio()
-- T-111 part 2b: the hitbox editor's pose for the local character (BodyAnimator:SetEditorPose), nil = none. Not a
-- Studio-only attribute: the editor also runs for the owner in a live server (Tune.canEdit, T-126).
local editorPose: string? = nil

local function lerpLayer(a: Layer, b: Layer, k: number, memo: PoseMath.LerpMemo): Layer
	local pa = if math.max(a.w, a.legW or 0) <= 0 then b.pose else a.pose
	local pb = if math.max(b.w, b.legW or 0) <= 0 then a.pose else b.pose
	-- A-154: a leg weight blends from / to the other layer's (its plain `w` when it has none), so no leg pops
	local legW = if a.legW or b.legW then (a.legW or a.w) + ((b.legW or b.w) - (a.legW or a.w)) * k else nil
	return { pose = PoseMath.lerpPoseMemo(memo, pa, pb, k), w = a.w + (b.w - a.w) * k, legW = legW }
end

-- T-159 item 1: Motor6D or AnimationConstraint (the Avatar Joint Upgrade rig), JointWriter.findJoints.
local function findJoints(character: Model): { [string]: any }
	return JointWriter.findJoints(character)
end

-- R-020: default R15 leg segment lengths (hip -> knee / knee -> ankle attachments), used when a rig lacks them.
local DEFAULT_THIGH, DEFAULT_SHIN = 0.863, 0.9725
local HIP_HALF_WIDTH = 0.5 -- R15 hip joints sit 0.5 either side of the LowerTorso centre (footSpacing)

-- R-020: the distance between two rig attachments of the left leg part `partSuffix` (both legs are the same length).
local function legLength(character: Model, partSuffix: string, a: string, b: string, default: number): number
	local part = character:FindFirstChild("Left" .. partSuffix)
	local att0 = part and part:FindFirstChild("Left" .. a)
	local att1 = part and part:FindFirstChild("Left" .. b)
	if att0 and att1 and att0:IsA("Attachment") and att1:IsA("Attachment") then
		return (att0.Position - att1.Position).Magnitude
	end
	return default
end

-- R-191: the floor guard's chain for `joints` (their frames + each foot part's half size); nil when a part is missing.
local function floorChainOf(character: Model, joints: { [string]: any }): FloorGuard.Chain?
	local half: { [string]: Vector3 } = {}
	for _, side in FloorGuard.SIDES do
		local foot = character:FindFirstChild(side .. "Foot")
		if not (foot and foot:IsA("BasePart")) then
			return nil
		end
		half[side] = foot.Size / 2
	end
	return FloorGuard.chain(JointWriter.frames(joints), half)
end

-- T-168.2: the rig's leg for RunCycle.drop (thigh / shin measured above; the left foot's ankle height and size),
-- RunCycle.T062's foot when the rig has no foot part / attachment.
local function runLegOf(character: Model, thigh: number, shin: number): RunCycle.Leg
	-- T-180: the hip joint's distance off the midline (LowerTorso's hip attachment) for the rolled trunk
	local lower = character:FindFirstChild("LowerTorso")
	local hipAtt = lower and lower:FindFirstChild("LeftHipRigAttachment")
	local hipHalf = if hipAtt and hipAtt:IsA("Attachment") then math.abs(hipAtt.Position.X) else nil
	local foot = character:FindFirstChild("LeftFoot")
	local ankle = foot and foot:FindFirstChild("LeftAnkleRigAttachment")
	if foot and foot:IsA("BasePart") and ankle and ankle:IsA("Attachment") then
		return RunCycle.legOf(thigh, shin, ankle.Position.Y, foot.Size.Y, foot.Size.Z, foot.Size.X, hipHalf)
	end
	local g = RunCycle.T062
	return RunCycle.legOf(thigh, shin, g.sole - 0.15, 0.3, 2 * g.halfFoot, 2 * g.halfWidth, hipHalf)
end

-- T-168.2: Animate's getHeightScale (BotLocomotion's): HipHeight / 2 when the avatar auto-scales, else 1.
local function runScaleOf(humanoid: Humanoid): number
	return if humanoid.AutomaticScalingEnabled then humanoid.HipHeight / 2 else 1
end

-- AnimSource:live-begin (T-087: the LiveSource — the only place the remote-character path touches the live rig)
-- T-088: a practice bot's root is anchored (its AssemblyLinearVelocity reads 0), so bots use the velocity BotLocomotion
-- observes from the replicated root position. Players keep the real velocity.
local function liveSource(character: Model, humanoid: Humanoid, root: BasePart): AnimSource.AnimSource
	local s = { kind = "live" } :: any
	function s.getAttribute(_self, name: AnimSource.AttrName): any
		if
			name == SERVE_HOLD_ATTRIBUTE
			and character == player.Character
			and BallRenderer:IsPracticeHold()
		then
			return true -- T-134: our B practice ball in the hand (client-only) shows the same ServeHold pose
		end
		if name == "NetDiveAt" then
			-- R-173: a player's dive stamp lives on the Player (Actor.setAttribute), a bot's on its rig
			local owner = Players:GetPlayerFromCharacter(character)
			return (owner or character):GetAttribute(name)
		end
		return character:GetAttribute(name)
	end
	function s.rootCFrame(_self): CFrame
		return root.CFrame
	end
	function s.velocity(_self): Vector3
		return BotLocomotion.velocity(character) or root.AssemblyLinearVelocity
	end
	function s.airborne(_self): boolean
		if character == player.Character then
			return humanoid.FloorMaterial == Enum.Material.Air
		end
		-- R-198: a tracked practice bot's flag on its drawn root's timeline (BotLocomotion), not the raw attribute,
		-- which arrives ~1/30 s ahead of the drawn root (no take-off, an early landing).
		local drawnAir = BotLocomotion.airborne(character)
		if drawnAir ~= nil then
			return drawnAir
		end
		-- T-082: a practice bot's root is anchored (kinematic, BotService): its airborne flag is a rig attribute.
		local botAir = character:GetAttribute("NetBotAir")
		if botAir ~= nil then
			return botAir == true
		end
		-- R-009: other players' FloorMaterial is not simulated here; their Humanoid state replicates.
		local state = humanoid:GetState()
		return state == Enum.HumanoidStateType.Jumping or state == Enum.HumanoidStateType.Freefall
	end
	function s.now(_self): number
		return GameClock.localNow()
	end
	function s.launchVy(_self): number
		-- R-198: a tracked bot's flag only turns true in BotService's take-off hook and is on its drawn root's timeline
		-- (BotLocomotion.airborne), so its airborne edge is always a jump, even while the observed vy is still catching up
		if character ~= player.Character and BotLocomotion.airborne(character) ~= nil then
			return PoseMath.BOT_LAUNCH_VY
		end
		return JumpMath.LAUNCH_VY
	end
	function s.hipHeight(_self): number
		return humanoid.HipHeight
	end
	return s :: AnimSource.AnimSource
end

-- A live character is animated while alive and in the world.
local function liveAlive(st: CharState): boolean
	return st.humanoid.Health > 0 and st.root.Parent ~= nil
end

-- Studio harness attributes (NetAnimForce / NetAnimShot ...): live characters only (a replay rig has none).
local function studioAttr(st: CharState, name: string): any
	if not isStudio or st.source.kind ~= "live" then
		return nil
	end
	return st.character:GetAttribute(name)
end

local function clearStudioAttr(st: CharState, name: string)
	if isStudio and st.source.kind == "live" then
		st.character:SetAttribute(name, nil)
	end
end
-- AnimSource:live-end

local function rigOf(character: Model): (Humanoid?, BasePart?)
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if
		not humanoid
		or humanoid.RigType ~= Enum.HumanoidRigType.R15
		or not root
		or not root:IsA("BasePart")
	then
		return nil, nil
	end
	return humanoid, root
end

local function newState(
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	source: AnimSource.AnimSource
): CharState
	local rootY = source:rootCFrame().Position.Y
	local thigh = legLength(character, "UpperLeg", "HipRigAttachment", "KneeRigAttachment", DEFAULT_THIGH)
	local shin = legLength(character, "LowerLeg", "KneeRigAttachment", "AnkleRigAttachment", DEFAULT_SHIN)
	local joints = findJoints(character)
	return {
		character = character,
		humanoid = humanoid,
		root = root,
		source = source,
		joints = joints,
		written = {},
		drawn = {},
		animBase = {},
		holdName = "None",
		hold = NONE,
		holdFrom = NONE,
		holdMemo = PoseMath.newLerpMemo(),
		holdSwitch = 0,
		holdK = 1,
		holdTarget = nil,
		rcTiltOut = 1,
		holdBlend = 1,
		output = NONE,
		oneShot = nil,
		additive = nil,
		edge = PoseMath.newJumpEdge(),
		approach = false,
		chargeStart = 0,
		lookPitch = 0,
		lookYaw = 0,
		holdStart = 0,
		breathCycle = -1,
		diveShot = nil,
		diveShotFor = nil,
		shufflePhase = 0,
		shuffleW = 0,
		shuffleForward = 1,
		shuffleRight = 0,
		shuffleFeet = nil,
		shuffleYaw = 0,
		thigh = thigh,
		shin = shin,
		breathPhase = PoseMath.breathPhaseOffset(character.Name),
		breathAmp = 0,
		flightStart = 0,
		flightAmp = 0,
		wasAirborne = false,
		flightPhase = PoseMath.breathPhaseOffset(character.Name .. "/flight"),
		groundY = rootY,
		takeoffY = rootY,
		takeoffRun = false,
		takeoffBonus = 0,
		takeoffFlat = nil,
		airVy = 0,
		reachW = 0,
		reachSolve = {},
		rc = {},
		diveRc = {},
		diveSolve = {},
		runPhase = 0,
		runParams = nil,
		runAmp = 0,
		runLeg = runLegOf(character, thigh, shin),
		floorChain = floorChainOf(character, joints),
		runScale = runScaleOf(humanoid),
		smearKind = "none",
		smearArmed = false,
		blockOver = 0,
		blockPress = 0,
		blockTouched = false,
	}
end

-- Builds (does not store) a live character's state; nil while the rig has no Humanoid / root yet.
local function makeState(character: Model): CharState?
	local humanoid, root = rigOf(character)
	if not humanoid or not root then
		return nil
	end
	local st = newState(character, humanoid, root, liveSource(character, humanoid, root))
	-- T-062: the server normalizes the avatar's scales after spawn (AvatarService, ApplyDescriptionAsync) and then sets
	-- NetAvatarReady. Re-read the rig then: legIK needs the normalized leg lengths, and the joints may be new objects.
	st.readyConn = character:GetAttributeChangedSignal(Avatar.ReadyAttribute):Connect(function()
		if states[character] ~= st then
			return
		end
		st.joints = findJoints(character)
		st.written = {}
		st.drawn = {}
		st.animBase = {}
		st.thigh = legLength(character, "UpperLeg", "HipRigAttachment", "KneeRigAttachment", DEFAULT_THIGH)
		st.shin = legLength(character, "LowerLeg", "KneeRigAttachment", "AnkleRigAttachment", DEFAULT_SHIN)
		st.runLeg = runLegOf(character, st.thigh, st.shin) -- T-168.2
		st.floorChain = floorChainOf(character, st.joints) -- R-191
		st.runScale = runScaleOf(humanoid)
		if st.smearView then -- T-168.3: rebuilt on the next smear frame from the new parts
			RunSmearView.destroy(st.smearView)
			st.smearView = nil
		end
	end)
	return st
end

-- R-116: called once on every live state removed (its character left the world / respawned).
local function dropState(st: CharState)
	if st.smearView then -- T-168.3
		RunSmearView.destroy(st.smearView)
		st.smearView = nil
	end
	if st.readyConn then
		st.readyConn:Disconnect()
		st.readyConn = nil
	end
end

local function getState(character: Model): CharState?
	local existing = states[character]
	if existing then
		return existing
	end
	local st = makeState(character)
	if st then
		states[character] = st
	end
	return st
end

-- R-034: seconds of air left to the predicted touchdown (back at the take-off height, the float included; T-241 the
-- jump kind's own cut). A-239's touchdown ankle flatten reads the same prediction.
-- T-253 part B: the float (window, cut) of the character's last jump, by its speed bonus (JumpMath.floatForBonus through
-- T-241's knots; was the running / standing pair).
local function jumpFloat(st: CharState): (number, number)
	-- T-253 part B: another character's press speed may arrive after its take-off edge: once it is here (a number:
	-- the server clears it on landing, so it is this airtime's), it replaces the estimate (startTakeoff)
	if st.takeoffFlat ~= nil then
		local press = st.source:getAttribute("NetJumpPress")
		if type(press) == "number" then
			st.takeoffRun, st.takeoffBonus = JumpMath.remoteTakeoff(
				press,
				st.takeoffFlat :: number,
				Tune.get("Jump.RunSpeedThreshold"),
				Tune.get("Jump.RunBonusDivisor")
			)
		end
	end
	return JumpMath.floatForBonus(
		st.takeoffBonus,
		Tune.get("Jump.FloatTime"),
		Workspace.Gravity,
		Tune.get("Jump.FloatGravityCut"),
		Tune.get("Jump.RunFloatGravityCut"),
		Tune.get("Jump.RunMaxHeight") - Tune.get("Jump.MaxHeight")
	)
end

local function airLeft(st: CharState): number
	local w, cut = jumpFloat(st)
	return JumpMath.timeToLand(
		st.source:rootCFrame().Position.Y - st.takeoffY,
		st.source:velocity().Y,
		Workspace.Gravity,
		w,
		cut
	)
end

-- R-233: the touchdown flatten's clock: s until the grounded flag flips (Anim.ToeClearLift above the take-off height),
-- one frame early (JumpMath.flagLandIn), so the ankles are level on the last airborne frame and the grounded frame's
-- foot plant has nothing left to turn.
local function flagLeft(st: CharState, dt: number): number
	local w, cut = jumpFloat(st)
	return JumpMath.flagLandIn(
		st.source:rootCFrame().Position.Y - st.takeoffY,
		st.source:velocity().Y,
		Workspace.Gravity,
		w,
		cut,
		Tune.get("Anim.ToeClearLift"),
		dt
	)
end

-- R-034: squeeze the shot's post-contact keys so its unfold key lands Anim.SpikeLandMargin before the predicted touchdown
-- (back at the take-off height, the float included). Key times are in the def's seconds, so tLand is converted.
local function fitToAir(
	st: CharState,
	shot: OneShot,
	fit: {
		Contact: string,
		Unfold: string,
		Tuck: string?,
		Hold: string?,
		After: string?,
		Settle: { string }?,
	}
)
	local def = shot.def
	local contactT, unfoldT
	for _, k in def.Keys do
		if k.pose == fit.Contact and not contactT then
			contactT = k.t
		elseif k.pose == fit.Unfold and not unfoldT then
			unfoldT = k.t
		end
	end
	if not contactT or not unfoldT or unfoldT <= contactT then
		return
	end
	-- T-268 B3: a hit-stop already armed (a remote touch's hold, known at the start) is spent standing at the contact
	-- key, so the post-contact keys fit in the air left less the hold
	local tLand = PoseMath.airBudget(airLeft(st), if shot.stop then shot.stop.len else nil)
	local toDef = def.Duration / math.max(Tune.get(`Anim.OneShots.{shot.name}.Duration`), 1e-3)
	local keys, dial = PoseMath.fitKeysToAir(
		def.Keys,
		contactT,
		unfoldT,
		tLand * toDef,
		Tune.get("Anim.SpikeLandMargin") * toDef,
		Tune.get("Anim.SpikeFitMinScale")
	)
	-- R-228: the way out of the tuck at <= Anim.SpikeUnfoldRate (the hold ends early, then the dial comes down)
	local exag = def.Exaggerate
	local tuck = if fit.Tuck and fit.Hold and exag then exag[fit.Tuck] else nil
	if tuck and fit.Tuck and fit.Hold then
		local pace
		local settle: { PoseMath.Pose } = {}
		if fit.Settle then
			for _, name in fit.Settle do
				table.insert(settle, POSES[name])
			end
		end
		keys, pace = PoseMath.paceUnfold(
			keys,
			{ Tuck = fit.Tuck, Hold = fit.Hold, Unfold = fit.Unfold, After = fit.After },
			PoseMath.tuckTurns(POSES[tuck.from], POSES[fit.Tuck], POSES[fit.Hold], POSES[fit.Unfold], settle),
			Tune.get(tuck.tune) * dial,
			Tune.get("Anim.SpikeUnfoldRate"),
			toDef,
			def.Easing
		)
		dial *= pace
	end
	shot.keys = keys
	shot.dialScale = dial
	if isStudio then
		st.character:SetAttribute("NetAnimFitLand", tLand) -- R-034 harness readout only
		st.character:SetAttribute("NetAnimFitDial", dial)
	end
end

-- T-077: the shot's FastJoints as joint -> live Tune speed (nil when the shot has none).
local function fastSpeeds(def: OneShotDef): { [string]: number }?
	local fast = def.FastJoints
	if not fast then
		return nil
	end
	local out: { [string]: number } = {}
	for name, tune in fast do
		out[name] = Tune.get(tune)
	end
	return out
end

-- T-162: the shot's clock rate, def seconds per real second (Studio playback speed x the Tune duration scaling), as
-- sampleOneShot runs it.
local function clockRate(shot: OneShot): number
	local k = shot.speed or 1
	if not shot.fixed then
		k *= shot.def.Duration / math.max(Tune.get(`Anim.OneShots.{shot.name}.Duration`), 1e-3)
	end
	return k
end

-- T-162: a hit-stop for this shot at shot clock `at` (nil when the shot doesn't hold or Anim.HitStopFrames is 0).
-- T-188 part C: `frames` = the touch's own hold (FeedbackMath power x grade, per viewer), any shot; nil = the T-162
-- default (Anim.HitStopFrames on a Spike / BlockPress). `ground` = the shot started on the floor (no touchdown cut).
local function newStop(shot: OneShot, at: number?, frames: number?, ground: boolean?): HitStop.Stop?
	if frames == nil and not HitStop.holdsOn(shot.name) then
		return nil
	end
	return HitStop.new(
		at or HitStop.stopAt(shot.name, shot.def, fastSpeeds(shot.def)), -- T-210 part A: AtTouch shots hold at 0
		frames or Tune.get("Anim.HitStopFrames"),
		ground
	)
end

-- T-268 B1: the receive layers armReach / highReach draw on top of whatever the hold / shot gives them (the step-shuffle
-- feet, the body layer, the rigid hips, the high-receive hands): while any is live, st.output carries their shift.
local function rcLayersLive(st: CharState): boolean
	return st.rcFeet ~= nil or st.rcBody ~= nil or st.rcHip ~= nil or st.rcHigh ~= nil
end

-- `offset` (s, live time) starts the shot that far in (T-070: a remote toss shows its release key at once).
-- T-162 `ownSpike`: the local player's swing, played at the release; its hit-stop is armed only when the touch is really
-- sent (ActionController.SpikeContact), so a buffered swing that whiffs never holds.
-- T-188 part C `frames`: the touch's hold (newStop), nil = the T-162 default.
-- T-202 part 2c item 6 `pre`: our armed receive's shot started before its touch, timed to the contact at this live time;
-- the touch arms its hold and reach (keepReceive), so neither is armed here.
local function startOneShot(
	st: CharState,
	name: string,
	offset: number?,
	ownSpike: boolean?,
	frames: number?,
	pre: number?
)
	local def = (ANIM.OneShots :: any)[name] :: OneShotDef?
	if not def then
		return
	end
	-- T-268 B1: while the receive layers are live, st.output already carries their shift and they are drawn again on top
	-- of the shot, so its @from and foot pin come from the layer-free pose (the pin off the shifted ankles sank the hips)
	local from = ReceiveContact.shotFrom(st.output, st.baseOutput, rcLayersLive(st))
	local shot: OneShot = { name = name, def = def, start = st.source:now() - (offset or 0), from = from }
	shot.pre = pre
	if not ownSpike and not pre then
		-- T-162 / T-188 part C: a receive / set held from the floor isn't cut by "touchdown" (the T-162 shots keep the rule)
		-- T-268 B3: armed before the air fit, which budgets its hold
		local ground = frames ~= nil and not HitStop.holdsOn(name) and not st.source:airborne()
		shot.stop = newStop(shot, nil, frames, ground)
	end
	if def.FitToAir and st.source:airborne() then
		fitToAir(st, shot, def.FitToAir)
	end
	-- T-181 part 3: pin the feet only when the shot starts from a planted stance (a receive out of a run keeps its keys)
	local holdName = st.holdName
	if
		def.PinFeet
		and not st.source:airborne()
		and (GROUNDED_HOLDS[holdName] == true or GROUNDED_HOLDS[string.sub(holdName, 7)] == true)
	then
		shot.pin = PoseMath.feetPin(
			shot.from.pose,
			Tune.get("Anim.FootPin.Reach"),
			HIP_HALF_WIDTH,
			st.thigh,
			st.shin,
			Tune.get("Anim.FootPin.MaxDrop") -- T-268 B1
		)
	end
	if isStudio then
		st.character:SetAttribute("NetAnimLastShot", name) -- R-029 timing readout only
		st.character:SetAttribute("NetAnimLastShotAt", st.source:now())
	end
	if name == "Set" or name == "BackSet" then
		st.setDrive = nil -- T-210 part A: the touch; the shot plays from the driven pose (its "@from")
	end
	if name == "BlockPress" or name == "BlockRecoil" or name == "BlockSoft" then
		st.lastBlockPressAt = shot.start -- R-061 (T-210 part A: the touch's shot over the held press too)
	elseif name == "Spike" or name == "Feint" then
		st.lastSpikeAt = shot.start -- R-062
	end
	local reachMode = if pre then nil else ArmReach.modeForShot(name)
	if reachMode then
		-- T-161: the touch: the arms hold the ball's point, then let go over Anim.Reach.Release (armReach)
		st.reachHit = { at = shot.start, mode = reachMode, w0 = st.reachW, pos = nil }
	end
	if def.Additive then
		-- T-212 part A: a running additive's last drawn delta fades out under this one (starts at @zero): no snap
		local running = st.additive
		if running and running.lastDelta then
			shot.carry = running.lastDelta
			shot.carryFade = if def.Keys[2] then def.Keys[2].t else def.Duration
		end
		st.additive = shot
	else
		st.oneShot = shot
	end
end

-- T-181 part 2: Config.Anim.LandScale through Tune (live-tunable).
-- A-250: Anim.LandRun, read per call (live tuning)
local function landRunParams(): PoseMath.LandRunParams
	return {
		Speed = Tune.get("Anim.LandRun.Speed"),
		Time = Tune.get("Anim.LandRun.Time"),
		Rate = Tune.get("Anim.LandRun.Rate"),
	}
end

local function heldLandParams(): PoseMath.HeldLandParams
	return {
		Knee = Tune.get("Anim.HeldLand.Knee"),
		Rate = Tune.get("Anim.HeldLand.Rate"),
		Lead = Tune.get("Anim.HeldLand.Lead"),
	}
end

local function landScaleParams(): PoseMath.LandScaleParams
	return {
		RefVy = Tune.get("Anim.LandScale.RefVy"),
		Min = Tune.get("Anim.LandScale.Min"),
		Max = Tune.get("Anim.LandScale.Max"),
		SpikeMul = Tune.get("Anim.LandScale.SpikeMul"),
	}
end

-- T-198: Config.Anim.ReceiveRecoil through Tune, with the touch-sound Incoming tier speeds (one source for both).
local INCOMING = (Config :: any).Feedback.Tiers.Incoming
local function recoilParams(): ReceiveRecoil.Params
	return {
		SoftSpeed = INCOMING.SoftSpeed,
		HardSpeed = INCOMING.HardSpeed,
		Peak = Tune.get("Anim.ReceiveRecoil.Peak"),
		Recover = Tune.get("Anim.ReceiveRecoil.Recover"),
		Shoulders = Tune.get("Anim.ReceiveRecoil.Shoulders"),
		Elbows = Tune.get("Anim.ReceiveRecoil.Elbows"),
		Trunk = Tune.get("Anim.ReceiveRecoil.Trunk"),
		RootBack = Tune.get("Anim.ReceiveRecoil.RootBack"),
		RootDown = Tune.get("Anim.ReceiveRecoil.RootDown"),
		Knees = Tune.get("Anim.ReceiveRecoil.Knees"),
		SlideBack = Tune.get("Anim.ReceiveRecoil.SlideBack"),
	}
end

-- T-198: the Receive one-shot just started on `st` recoils by the ball's incoming speed (studs/s; nil = unknown, none).
local function setRecoil(st: CharState, incoming: number?)
	local shot = st.oneShot
	if not shot or shot.name ~= "Receive" then
		return
	end
	shot.recoilW = ReceiveRecoil.weight(incoming, INCOMING.SoftSpeed, INCOMING.HardSpeed)
	if isStudio then
		st.character:SetAttribute("NetAnimRecoilIn", incoming or -1) -- T-198 Studio strip readout only
		st.character:SetAttribute("NetAnimRecoilW", shot.recoilW)
	end
end

-- R-016 / R-027: the take-off one-shot (BlockTakeoff for a standing jump at the net), once per jump.
local function startTakeoff(st: CharState, isLocal: boolean)
	-- R-016: the hold here is JumpCharge (Space is held), so decide from the net range and the approach flag.
	local shot = PoseMath.takeoffShot(TouchMath.blockInNetRange(st.source:rootCFrame().Position), st.approach)
	st.takeoffY = st.groundY -- R-034
	local v = st.source:velocity()
	if isLocal then
		-- T-253 part B: our own jump's kind and speed bonus as CharacterController decided them from the press speed
		st.takeoffRun = CharacterController:WasLastJumpRunning()
		st.takeoffBonus = CharacterController:GetLastJumpSpeedBonus()
		st.takeoffFlat = nil
	else
		-- T-241: the jump's kind picks its float. T-253 part B: kind and bonus from its replicated press speed
		-- (NetJumpPress: the server's clamp of the jump's message); until that arrives (jumpFloat re-reads it) or in an
		-- old replay, the estimate from the flat speed at the take-off edge (low on a charged running jump: the charge
		-- slowdown has cut it; was the only source)
		local flat = Vector3.new(v.X, 0, v.Z).Magnitude
		st.takeoffFlat = flat
		st.takeoffRun, st.takeoffBonus = JumpMath.remoteTakeoff(
			st.source:getAttribute("NetJumpPress"),
			flat,
			Tune.get("Jump.RunSpeedThreshold"),
			Tune.get("Jump.RunBonusDivisor")
		)
	end
	startOneShot(st, shot)
	-- T-258 part C slice 3 (item 5): the take-off swirl at the feet, once per jump (this edge), ours and everyone's
	SpikeFx:Takeoff(st.source:rootCFrame().Position, isLocal)
	if isStudio then
		st.character:SetAttribute("NetAnimLastTakeoff", shot) -- Studio harness readout only
		st.character:SetAttribute("NetAnimTakeoffAt", st.source:now()) -- R-027 timing readout only
	end
end

-- The hold target for this frame: (name, layer, cocking).
local sampleOneShot: (shot: OneShot, hold: Layer, now: number) -> Layer?

-- R-021: Ready with both feet planted level (PoseMath.footPlant), as the grounded Ready hold writes it; the dive's
-- recovery ends on it (mirrored for a left reach). Built once per side.
local DIVE_READY: { [boolean]: Layer } = {}
local function diveReady(mirror: boolean): Layer
	local layer = DIVE_READY[mirror]
	if not layer then
		local ready = (if mirror then mirrored("Ready") else POSES.Ready) :: Pose
		layer = { pose = PoseMath.footPlant(ready), w = 1 }
		DIVE_READY[mirror] = layer
	end
	return layer
end

-- §10.7c: a new pancake-dive timeline from the current output, reaching (and kicking) on the ball's side of the dive line.
local function newDiveShot(st: CharState, now: number, ballPos: Vector3?): OneShot
	local total = Tune.get("Dive.Duration") + Tune.get("Dive.Recovery")
	local keys = PoseMath.diveKeys(total, ANIM.DivePhases)
	local ballLocal = if ballPos then st.source:rootCFrame():PointToObjectSpace(ballPos) else nil
	local mirror = PoseMath.diveReachLeft(ballLocal)
	-- R-021: the recovery ends on the planted Ready (diveReady, passed as the shot's hold), so the soles are level as the
	-- body comes up instead of tipping onto an edge with Ready's hip roll.
	keys[#keys] = { t = keys[#keys].t, pose = "@hold" }
	return {
		name = "Dive",
		def = {
			Duration = keys[#keys].t,
			Easing = "QuadOut",
			Keys = keys,
			Spline = ANIM.DiveLags,
		},
		start = now,
		from = st.output,
		mirror = mirror,
		fixed = true,
	}
end

-- §10.7: the sheet's Root Y offsets are measured from standing; the Humanoid already sits HipHeight x
-- (1 - DiveHipHeightScale) lower while diving, so the dive pose is lifted by that much.
local function diveLift(st: CharState, isLocal: boolean): number
	local standing = if isLocal then CharacterController:GetStandingHipHeight() else st.source:hipHeight()
	return (standing or 0) * (1 - ANIM.DiveHipHeightScale)
end

-- T-055 §6: the Recharge hold at this moment of the breath (PoseMath.breathCurve / breathPose); a new breath plays the
-- optional breath sound at the character's head.
local function rechargePose(st: CharState, now: number): Pose
	-- holdStart / holdName still belong to the previous hold on the first Recharge frame.
	local recharging = st.holdName == "Recharge" or st.holdName == "Force:Recharge"
	local t = if recharging then now - st.holdStart else 0
	if not recharging then
		st.breathCycle = -1
	end
	local rate = Tune.get("Anim.Breath.Rate")
	local cycle = math.floor(t * rate)
	if cycle ~= st.breathCycle then
		st.breathCycle = cycle
		local head = st.character:FindFirstChild("Head")
		if head and head:IsA("BasePart") then
			ContactFeedback:Breath(head.Position)
		end
	end
	local b = PoseMath.breathCurve(t, rate, Tune.get("Anim.Breath.Inhale"))
	return PoseMath.breathPose(POSES.Recharge, b, {
		WaistLift = Tune.get("Anim.Breath.WaistLift"),
		NeckLift = Tune.get("Anim.Breath.NeckLift"),
		Shrug = Tune.get("Anim.Breath.Shrug"),
		RootBob = Tune.get("Anim.Breath.RootBob"),
		ShoulderComp = Tune.get("Anim.Breath.ShoulderComp"),
		ElbowComp = Tune.get("Anim.Breath.ElbowComp"),
	})
end

local function holdTarget(
	st: CharState,
	netPose: string,
	charge: number,
	airborne: boolean,
	ballPos: Vector3?,
	speed: number,
	now: number,
	isLocal: boolean,
	vy: number
): (string, Layer, boolean)
	local ballLive = ballPos ~= nil
	local editor = if isLocal then editorPose else nil
	if editor == "DiveContact" then
		-- the root sits at the dive's lowered height (HitboxEditorController), so lift the sheet pose like a real dive
		local pose = table.clone(POSES.DiveContact)
		local rootJ: PoseMath.JointPose = pose.Root or EMPTY
		pose.Root = {
			pitch = rootJ.pitch,
			yaw = rootJ.yaw,
			roll = rootJ.roll,
			offset = (rootJ.offset or Vector3.zero) + Vector3.yAxis * diveLift(st, isLocal),
		}
		return "Force:DiveContact", { pose = pose, w = 1 }, false
	end
	local forced = editor or studioAttr(st, "NetAnimForce")
	if forced == "SpikeCharge" then
		local c = if editor then nil else studioAttr(st, "NetAnimForceCharge")
		local k = if type(c) == "number" then math.clamp(c, 0, 1) else 1
		return "Force:SpikeCharge",
			{ pose = PoseMath.spikeChargePose(POSES.Airborne, POSES.SpikeCocked, k, SPIKE_SLERP), w = 1 },
			true
	end
	if forced == "Recharge" then
		return "Force:Recharge", { pose = rechargePose(st, now), w = 1 }, false
	end
	if type(forced) == "string" and POSES[forced] then
		return "Force:" .. forced, { pose = POSES[forced], w = 1 }, forced == "SpikeCocked"
	end
	if netPose == "Dive" then
		local shot = st.diveShot
		-- R-173: key the shot on the dive's start, not only on the hold name: a dive pressed on the first frame after the
		-- previous dive's recovery never leaves the "Dive" hold (no None frame locally; a coalesced None remotely).
		local stamp = if isLocal
			then CharacterController:GetDiveStart()
			else st.source:getAttribute("NetDiveAt")
		stamp = if type(stamp) == "number" then stamp else nil
		local age = if shot then now - shot.start else nil
		if PoseMath.diveShotStale(st.holdName, age, st.diveShotFor, stamp, Tune.get("Dive.Duration")) then
			shot = newDiveShot(st, now, ballPos)
			st.diveShot = shot
			st.diveShotFor = nil
		end
		if stamp ~= nil then
			st.diveShotFor = stamp
		end
		local diveShot = shot :: OneShot
		local ready = diveReady(diveShot.mirror == true)
		local layer = sampleOneShot(diveShot, ready, now) or ready
		local pose = table.clone(layer.pose)
		local rootJ: PoseMath.JointPose = pose.Root or EMPTY
		pose.Root = {
			pitch = rootJ.pitch,
			yaw = rootJ.yaw,
			roll = rootJ.roll,
			offset = (rootJ.offset or Vector3.zero) + Vector3.yAxis * diveLift(st, isLocal),
		}
		return "Dive", { pose = pose, w = layer.w, legW = layer.legW }, false
	elseif netPose == "Recharge" and not airborne then
		return "Recharge", { pose = rechargePose(st, now), w = 1 }, false
	elseif netPose == "Block" then
		return "Block", { pose = POSES.Block, w = 1 }, false
	elseif netPose == "SpikeCharge" then
		-- T-078: the target is the whole cocked pose; the hold blend builds the upper body toward it with time
		-- (PoseMath.spikeWindupWeight), not with the charge (the charge's power and timing are unchanged)
		return "SpikeCharge", { pose = POSES.SpikeCocked, w = 1 }, true
	elseif netPose == "SetReady" then
		if airborne then
			-- T-210 part A (set_block.md §4): a jump set's hold, the body straight and the legs hanging (not the seated
			-- SetReady crouch); its own name, so take-off / touchdown blend over the hold switch
			return "SetReadyAir", { pose = POSES.SetReadyAir, w = 1 }, false
		end
		return "SetReady", { pose = POSES.SetReady, w = 1 }, false
	elseif netPose == "Stance" and not airborne then
		return "Stance", { pose = PoseMath.add(POSES.Stance, POSES.StanceCharge, charge), w = 1 }, false
	elseif netPose == "JumpCharge" and not airborne then
		local depth = ANIM.DipMinScale + (1 - ANIM.DipMinScale) * charge
		local pose = PoseMath.dipPose(POSES.Dip, depth) -- T-056: the hip spread stays at every depth
		if st.approach then
			pose = PoseMath.addRaw(pose, POSES.Approach)
			-- T-211 part A (S1 b): the timed step-close: the left foot comes down onto the plant over PlantTime
			local lift = if Tune.get("Anim.ApproachStep.On") >= 0.5
				then PoseMath.approachStepWeight(
					now - st.chargeStart,
					Tune.get("Anim.ApproachStep.PlantTime")
				)
				else 0
			if lift > 0 then
				pose = PoseMath.addRaw(pose, PoseMath.scale(APPROACH_LIFT, lift))
			end
		end
		return "JumpCharge", { pose = pose, w = 1 }, false
	elseif not airborne and st.source:getAttribute(SERVE_HOLD_ATTRIBUTE) == true then
		return "ServeHold", { pose = POSES.ServeHold, w = 1 }, false -- T-070: ball on the left palm (BallRenderer)
	elseif airborne then
		-- T-076 §7: rise -> apex hang -> fall by the vertical speed, never a static pose
		return "Airborne",
			{ pose = PoseMath.flightPose(FLIGHT, vy, Tune.get("Anim.Flight.FullVy")), w = 1 },
			false
	elseif ballLive and speed < ANIM.ReadyMaxSpeed then
		-- A-154 (Q-109): the Ready look fades with speed on the upper body only; Root and the legs stay at 1, so the
		-- shuffle's planted-foot lock (on whenever the hold moves) reaches the legs whole (it slid 0.3-1.6 studs at w).
		local w = 1 - speed / ANIM.ReadyMaxSpeed
		if TouchMath.blockInNetRange(st.source:rootCFrame().Position) then
			return "BlockReady", { pose = POSES.BlockReady, w = w, legW = 1 }, false -- §10.6 ready at the net
		end
		return "Ready", { pose = POSES.Ready, w = w, legW = 1 }, false
	elseif speed < Tune.get("Anim.IdleMaxSpeed") then
		return "Idle", IDLE, false -- T-059: the legs-apart standing pose (Poses.Idle) + the idle breath
	end
	local runP = st.runParams
	if runP then
		-- T-168.2: our stepped run at full weight over Roblox's Animate run (RunCycle.active: flag on, grounded, Run speed)
		return "Run", { pose = RunCycle.pose(st.runPhase, runP, st.runLeg), w = 1 }, false
	end
	return "None", NONE, false
end

-- Resolve a key's pose name to a layer.
local function keyLayer(key: string, shot: OneShot, hold: Layer): Layer
	if key == "@from" then
		return shot.from
	elseif key == "@hold" then
		return hold
	elseif key == "@zero" then
		return { pose = {}, w = 1 }
	end
	local pose = if shot.scaledKeys and shot.scaledKeys[key]
		then shot.scaledKeys[key]
		elseif shot.mirror then mirrored(key)
		else POSES[key]
	local scaled = if shot.def.Exaggerate then shot.def.Exaggerate[key] else nil
	if scaled and pose then
		local from = if shot.mirror then mirrored(scaled.from) else POSES[scaled.from]
		pose = PoseMath.exaggerate(from or {}, pose, Tune.get(scaled.tune) * (shot.dialScale or 1))
	end
	return { pose = pose or {}, w = 1 }
end

-- Sample a one-shot at its tuned time. Returns nil once it is over.
function sampleOneShot(shot: OneShot, hold: Layer, now: number): Layer?
	local def = shot.def
	local dialScale = shot.dialScale or 1
	-- T-076: a dial at 0 drops its keys; R-034: this play's fitted keys and dial scale
	local keys = PoseMath.activeKeys(shot.keys or def.Keys, def.Exaggerate, function(tune: string): number
		return Tune.get(tune) * dialScale
	end)
	-- T-162: the shot's clock stands at its contact key through a hit-stop (HitStop.warp; elapsed as-is without one)
	local t = HitStop.warp(now - shot.start, shot.stop, clockRate(shot)) * (shot.speed or 1)
	if not shot.fixed then
		t *= def.Duration / math.max(Tune.get(`Anim.OneShots.{shot.name}.Duration`), 1e-3)
	end
	if t >= keys[#keys].t then
		return nil
	end
	local layers: { Layer } = {}
	for i, k in keys do
		layers[i] = keyLayer(k.pose, shot, hold)
	end
	-- A weight-0 layer (none) has no pose of its own: borrow the nearest key's so only the weight fades.
	local poseKeys: { PoseMath.Key } = {}
	for i, layer in layers do
		local pose = layer.pose
		if layer.w <= 0 then
			for d = 1, #layers do
				local other = layers[i + d] or layers[i - d]
				if other and other.w > 0 then
					pose = other.pose
					break
				end
			end
		end
		poseKeys[i] = { t = keys[i].t, pose = pose, easing = keys[i].Easing }
	end
	local w = layers[#layers].w
	-- A-154: a key layer with a leg weight (@hold / @from on a Ready hold) blends it like `w`
	local hasLeg = false
	for _, layer in layers do
		hasLeg = hasLeg or layer.legW ~= nil
	end
	local last = layers[#layers]
	local legW = if hasLeg then last.legW or last.w else nil
	for i = 2, #keys do
		if t < keys[i].t then
			local u =
				PoseMath.ease(keys[i].Easing or def.Easing, (t - keys[i - 1].t) / (keys[i].t - keys[i - 1].t))
			local a, b = layers[i - 1], layers[i]
			w = a.w + (b.w - a.w) * u
			if hasLeg then
				legW = (a.legW or a.w) + ((b.legW or b.w) - (a.legW or a.w)) * u
			end
			break
		end
	end
	local pose = if def.Spline
		then PoseMath.sampleSpline(poseKeys, t, def.Spline)
		else PoseMath.sampleKeys(
			poseKeys,
			t,
			def.Delays,
			def.Easing,
			def.Ends,
			def.Slerp,
			fastSpeeds(def),
			def.FastJointsScaleDelays,
			PoseMath.keyTimeOf(keys, def.FastUntil)
		)
	local pinned = shot.pin
	local recoilW = shot.recoilW
	local rp = if recoilW and recoilW > 0 then recoilParams() else nil
	-- T-202 part 2c item 8: the recoil starts at the contact key or on the frame that draws the touch, whichever is later
	-- (the first sample after setRecoil is that frame), so it first shows at the touch + one frame
	local onsetT = ReceiveRecoil.contactT(keys)
	if recoilW then
		onsetT = shot.recoilOn or ReceiveRecoil.onset(onsetT, t)
		shot.recoilOn = onsetT
	end
	if pinned and rp and recoilW then
		-- T-198 part 2: SlideBack > 0 slides the Root and the pinned feet back together on a full spike
		local slide = ReceiveRecoil.slide(rp, recoilW, t, onsetT, PoseMath.pinWeight(keys, t, def.Easing))
		if slide > 0 then
			pinned = ReceiveRecoil.slidFeet(pinned, slide)
			pose = PoseMath.addRaw(pose, ReceiveRecoil.slideRoot(slide))
		end
	end
	-- T-181 part 4 (A-189 item 2): the pin's ease-out goes straight from the pinned ankles to the "@hold" key's own
	-- (PoseMath.pinFeet's release pose), not toward the mid-blend pose's ankles that ride the shot's Root shift
	local release = if keys[#keys].pose == "@hold" then poseKeys[#poseKeys].pose else nil
	local pin = if pinned
		then function(p: Pose): Pose
			return PoseMath.pinFeet(p, pinned, PoseMath.pinWeight(keys, t, def.Easing), release) -- T-181 part 3
		end
		else nil
	local recoilArms: Pose? = nil
	if rp and recoilW then
		-- T-198: the hard-ball recoil around the pin (planted feet stay; the knees take the Root's dip). T-202 part 2c
		-- item 8: only its body here; the arms go on top of the platform IK's solved pose (stepCharacter, after armReach)
		pose = ReceiveRecoil.apply(pose, rp, recoilW, t, onsetT, PoseMath.addRaw, pin, "body")
		recoilArms = ReceiveRecoil.arms(rp, recoilW, t, onsetT)
	elseif pin then
		pose = pin(pose)
	end
	return { pose = pose, w = w, legW = legW, recoilArms = recoilArms }
end

-- T-212 part A: the additive one-shot still plays at `now` (its own keys, or what is left of its carry)
local function additiveLive(st: CharState, now: number): boolean
	local add = st.additive
	if not add then
		return false
	end
	if sampleOneShot(add, st.hold, now) ~= nil then
		return true
	end
	return add.carry ~= nil and SplitStepCue.carryWeight(now - add.start, add.carryFade or 0) > 0
end

-- T-109 part 2: the whole-body block lean on the Root joint (TouchMath.blockLeanRootPre: a roll about the facing axis,
-- pivot = the root position; the arms, legs and spine keep their poses relative to the torso). Nil when upright.
-- The joint's parent-side frame: a Motor6D's C0, or an AnimationConstraint's Attachment0 (the HumanoidRootPart's
-- RootRigAttachment; the normalized avatar's joints are AnimationConstraints: Attachment1 = Attachment0 x Transform).
local function leanRootPre(st: CharState, side: number): CFrame?
	local joint = st.joints.Root
	if side == 0 or typeof(joint) ~= "Instance" then
		return nil
	end
	local c0: CFrame? = JointWriter.parentFrame(joint) -- T-159 item 1: C0 or Attachment0 by joint class
	return if c0 then TouchMath.blockLeanRootPre(c0, side) else nil
end

-- T-159 item 1: the writer itself lives in JointWriter (shared, runs in Lune on both joint classes).
-- R-024 Studio trace: when `trace` is given, each joint's PoseMath.transformBase mode is stored in it.
-- R-227: true when layer.cap held a joint back this frame.
-- T-211 part A: the second value = layer.legCap held back a leg joint (the approach catch-up isn't done).
local function writeJoints(
	st: CharState,
	layer: JointWriter.Layer,
	trace: { [string]: string }?
): (boolean, boolean)
	return JointWriter.writeJoints(st, layer, WRITE_EPSILON, trace)
end

-- T-053 / R-020: the shuffle-step leg layer on a grounded hold (§10.1 / §10.2), phase advanced by the distance moved,
-- direction in the character's frame (kept from the last moving frame, so a stop settles in place). Weight rises / falls
-- by at most dt / Shuffle.SettleTime; it only stays on while the hold is grounded and leaves the upper body alone.
-- R-020: a planted foot is locked to its floor point (PoseMath.shuffleFeetStep with this frame's travel and turn, then
-- legIK per leg); the same code runs for remote players from their replicated root velocity.
local function shuffleLegs(
	st: CharState,
	hold: Layer,
	holdBase: string,
	airborne: boolean,
	velocity: Vector3,
	speed: number,
	dt: number
): Layer
	local params: PoseMath.ShuffleParams = {
		CycleLength = Tune.get("Anim.Shuffle.CycleLength"),
		StanceFraction = Tune.get("Anim.Shuffle.StanceFraction"),
		SideStanceFraction = Tune.get("Anim.Shuffle.SideStanceFraction"),
		KneeLift = Tune.get("Anim.Shuffle.KneeLift"),
		RootBob = Tune.get("Anim.Shuffle.RootBob"),
	}
	local target = if not airborne and PoseMath.shuffleHoldOn(SHUFFLE_HOLDS, holdBase, st.approach)
		then PoseMath.shuffleWeight(speed, Tune.get("Anim.Shuffle.FadeSpeed"))
		else 0
	st.shuffleW = if airborne or not GROUNDED_HOLDS[holdBase]
		then 0
		else PoseMath.settle(st.shuffleW, target, dt, Tune.get("Anim.Shuffle.SettleTime"))
	-- A-154: below FadeSpeed the foot machine runs at speed / weight, so the drawn planted foot keeps its floor point
	local drive = PoseMath.shuffleDrive(speed, st.shuffleW, Tune.get("Anim.Shuffle.FadeSpeed"))
	st.shufflePhase = PoseMath.shufflePhase(st.shufflePhase, speed * drive, dt, params.CycleLength)
	local rootCF = st.source:rootCFrame()
	if speed > 0.1 then
		local v = rootCF:VectorToObjectSpace(velocity)
		st.shuffleForward, st.shuffleRight = -v.Z / speed, v.X / speed
	end
	local look = rootCF.LookVector
	local yaw = math.atan2(-look.X, -look.Z)
	local yawDelta = (yaw - st.shuffleYaw + math.pi) % (2 * math.pi) - math.pi
	st.shuffleYaw = yaw
	if st.shuffleW <= 0 then
		if st.shuffleFeet and isStudio then
			st.character:SetAttribute("NetShufflePlanted", nil)
		end
		st.shuffleFeet = nil
		return hold
	end
	local move = rootCF:VectorToObjectSpace(Vector3.new(velocity.X, 0, velocity.Z) * (dt * drive))
	local width = PoseMath.footSpacing(hold.pose, HIP_HALF_WIDTH, st.thigh, st.shin)
	st.shuffleFeet = PoseMath.shuffleFeetStep(
		st.shuffleFeet,
		st.shufflePhase,
		st.shuffleForward,
		st.shuffleRight,
		-move.Z,
		move.X,
		yawDelta,
		width,
		params,
		-- A-139: a planted foot lifts early / a strike lands inside the leg's reach (no slide on the diagonals)
		{ hold = hold.pose, thigh = st.thigh, shin = st.shin, weight = st.shuffleW },
		-- R-023 fix 1: a planted foot turns about the root (the hold's foot offset turns with the body)
		PoseMath.holdFeet(hold.pose, HIP_HALF_WIDTH, st.thigh, st.shin)
	)
	if isStudio then
		-- R-020 measurement aid (Studio only): which feet are planted this frame (1 = left, 2 = right, 3 = both)
		local feet = st.shuffleFeet :: PoseMath.ShuffleFeet
		st.character:SetAttribute(
			"NetShufflePlanted",
			(if feet.Left.stance then 1 else 0) + (if feet.Right.stance then 2 else 0)
		)
	end
	local delta = PoseMath.shuffle(
		hold.pose,
		st.shuffleFeet :: PoseMath.ShuffleFeet,
		st.shufflePhase,
		st.shuffleRight,
		st.shuffleW,
		st.thigh,
		st.shin,
		params
	)
	return { pose = PoseMath.addRaw(hold.pose, delta), w = hold.w, legW = hold.legW }
end

-- T-059: the idle breath layer on a grounded hold (full on Idle, half on Ready / Stance / BlockReady / SetReady).
local function idleBreath(
	st: CharState,
	hold: Layer,
	holdBase: string,
	airborne: boolean,
	isLocal: boolean,
	dt: number
): Layer
	local stamina = if isLocal then CharacterController:GetStaminaFraction() else 1
	local rate = PoseMath.idleBreathRate(
		stamina,
		Tune.get("Anim.IdleBreath.Rate"),
		Tune.get("Anim.IdleBreath.TiredRate")
	)
	st.breathPhase = PoseMath.advanceBreathPhase(st.breathPhase, rate, dt)
	local target = IDLE_BREATH_AMP[holdBase] or 0
	st.breathAmp = if airborne then 0 else PoseMath.settle(st.breathAmp, target, dt, Tune.get("Anim.BlendIn"))
	if st.breathAmp <= 0 or hold.w <= 0 then
		return hold
	end
	local delta = PoseMath.idleBreathLayer(hold.pose, st.breathPhase, rate, st.breathAmp, st.thigh, st.shin, {
		Inhale = Tune.get("Anim.IdleBreath.Inhale"),
		WaistLift = Tune.get("Anim.IdleBreath.WaistLift"),
		WaistRise = Tune.get("Anim.IdleBreath.WaistRise"),
		NeckLift = Tune.get("Anim.IdleBreath.NeckLift"),
		Shrug = Tune.get("Anim.IdleBreath.Shrug"),
		LegRise = Tune.get("Anim.IdleBreath.LegRise"),
		ArmFlare = Tune.get("Anim.IdleBreath.ArmFlare"),
		ArmLag = Tune.get("Anim.IdleBreath.ArmLag"),
	})
	return { pose = PoseMath.addRaw(hold.pose, delta), w = hold.w, legW = hold.legW }
end

-- T-187 item 4: the press acknowledgement's "commit" micro-pose on the hold: the kind's Anim.PressAck.Poses delta at
-- PressAck.weight (full on the press frame, eased out over Anim.PressAck.Time). Only the local player's presses set
-- st.pressAck; it clears once the envelope is over.
local function pressAckLayer(st: CharState, hold: Layer, now: number): Layer
	local ack = st.pressAck
	if not ack then
		return hold
	end
	local w = PressAck.weight(now - ack.at, Tune.get("Anim.PressAck.Time"))
	local delta = PRESS_ACK_POSES[ack.kind]
	if w <= 0 then
		st.pressAck = nil
		return hold
	end
	if not delta or hold.w <= 0 then
		return hold
	end
	return { pose = PoseMath.addRaw(hold.pose, PoseMath.scale(delta, w)), w = hold.w, legW = hold.legW }
end

-- T-210 part A (shared/SetDrive): the set's pre-contact drive. Anim.Reach.Lead / Release with Anim.ContactSnap's band.
local function setDriveParams(): SetDrive.Params
	return {
		Lead = Tune.get("Anim.Reach.Lead"),
		Release = Tune.get("Anim.Reach.Release"),
		MinRate = Tune.get("Anim.ContactSnap.MinRate"),
		MaxRate = Tune.get("Anim.ContactSnap.MaxRate"),
	}
end

-- T-210 part A: while the set hold waits, the body blends toward Poses.SetContact by the drive's weight (armReach's
-- prediction started it), so the legs are ~80 % extended and the hands at the window on the touch. Grounded, the legs
-- are re-solved onto the hold's own ankles (PoseMath.pinFeet, w 1): the body rises over still feet (the shuffle's
-- included), the Root drops only if a leg can't reach (Anim.FootPin.Reach). In the air the upper body only. Off at
-- Anim.SetDrive 0 or Anim.ArmReach 0 (no prediction); any other hold drops the drive (the Set one-shot plays from it).
local SET_CONTACT = PoseMath.expand(POSES.SetContact)
local function setDriveLayer(st: CharState, hold: Layer, name: string, airborne: boolean, now: number): Layer
	if (name ~= "SetReady" and name ~= "SetReadyAir") or not (Tune.get("Anim.SetDrive") >= 0.5) then
		st.setDrive = nil
		return hold
	end
	local w = SetDrive.weight(st.setDrive, now, setDriveParams())
	if w <= 0 or hold.w <= 0 then
		return hold
	end
	local pose = SetDrive.pose(hold.pose, SET_CONTACT, w, airborne)
	if not airborne then
		pose = PoseMath.pinFeet(
			pose,
			PoseMath.feetPin(hold.pose, Tune.get("Anim.FootPin.Reach"), HIP_HALF_WIDTH, st.thigh, st.shin),
			1
		)
	end
	return { pose = pose, w = hold.w, legW = hold.legW }
end

-- T-210 part A (shared/BlockMotion, T-186 part C): the Block hold's drawn body. The arms go from BlockTakeoff's bent
-- way-point to the hold by the hold's own wrist height above the tape (the root's height + its FK, Anim.BlockOver, the
-- drawn weight rate-limited, from 0 when the hold starts), so they go over only above the tape and come back on the way
-- down; the BlockPress layer comes in over the last Reach.Lead s before armReach's predicted block contact and stays
-- after the touch (x the over weight, so it withdraws with the arms). Applied to the hold's target, so the hold switch
-- blends into it. Anim.BlockDrive 0 (or any other hold): today's Block hold, and the state resets.
local BLOCK_WRIST_UP = BlockMotion.wristAboveRoot(POSES.Block, ArmReach.T062)
local function blockHold(st: CharState, name: string, target: Layer, now: number, dt: number): Layer
	if name ~= "Block" or not (Tune.get("Anim.BlockDrive") >= 0.5) then
		st.blockOver, st.blockPress, st.blockTc, st.blockTouched = 0, 0, nil, false
		return target
	end
	local p: BlockMotion.OverParams = {
		Lo = Tune.get("Anim.BlockOver.Lo"),
		Hi = Tune.get("Anim.BlockOver.Hi"),
		Rate = Tune.get("Anim.BlockOver.Rate"),
	}
	local wristY = st.source:rootCFrame().Position.Y + BLOCK_WRIST_UP
	st.blockOver = BlockMotion.stepOver(
		st.blockOver,
		BlockMotion.overWeight(wristY, Court.netTopY(), p),
		dt,
		p.Rate or 0
	)
	local lead = Tune.get("Anim.Reach.Lead")
	local tc = st.blockTc
	st.blockPress = BlockMotion.stepPress(
		st.blockPress,
		BlockMotion.pressWeight(if tc then tc - now else nil, lead, st.blockTouched),
		dt,
		lead,
		Tune.get("Anim.ContactSnap.MaxRate"),
		Tune.get("Anim.Reach.Release")
	)
	local pose = BlockMotion.holdPose(POSES.BlockTakeoff, target.pose, st.blockOver)
	pose = PoseMath.add(pose, POSES.BlockPress, st.blockPress * st.blockOver)
	return { pose = pose, w = target.w, legW = target.legW }
end

-- T-210 part A: the one-shot a block touch plays on `st`: over the drawn press (BlockDrive, the Block hold) the
-- touch's BlockRecoil / BlockSoft (BlockMotion.contactShot) and the press stays; otherwise today's BlockPress.
local function blockTouchShot(st: CharState, soft: boolean): string
	if st.holdName == "Block" and Tune.get("Anim.BlockDrive") >= 0.5 then
		st.blockTouched = true
		return BlockMotion.contactShot(soft)
	end
	return "BlockPress"
end

-- T-161 (shared/ArmReach): the hands meet the drawn ball. While a hold waits for a contact (SetReady / Stance / Block /
-- SpikeCharge), the drawn ball's first predicted entry into the reaching arms' reach spheres (A-172: the touch fires at the
-- hitbox edge), else its closest pass within Anim.Reach.PredictRadius of the shoulders, over the next Anim.Reach.Lead s
-- is the predicted contact; the reaching arm(s) blend toward it by ArmReach.preWeight. A contact one-shot (startOneShot)
-- freezes the target at the drawn ball's point on the next frame and lets go over Anim.Reach.Release; a ball that passes
-- untouched lets go at the same rate. Runs on the clamped pose; the solve stays inside §8. Off (pose untouched) at
-- Anim.ArmReach 0. The ball's velocity is the drawn ball's frame difference; gravity the one ball's (BallSim.feelFor()).
-- Not modelled (cosmetic, captures judge it): the block lean's rootPre and the sprint lean add.
local REACH = ANIM.Reach
local BALL_RADIUS = Config.Ball.Diameter / 2 -- A-172: the reach sphere's ball term

-- T-202 part 2a: Config.Anim.ReceiveContact through Tune (listed keys live, the rest Config), nil at On 0. Built once per
-- animation time (every character of a frame shares it).
local RC_KEYS: { string } = {}
for k in ANIM.ReceiveContact :: any do
	table.insert(RC_KEYS, k)
end
local rcMemo: ReceiveContact.Params? = nil
local rcMemoAt: number? = nil
local function rcParams(now: number): ReceiveContact.Params?
	if rcMemoAt == now then
		return rcMemo
	end
	rcMemoAt = now
	if not (Tune.get("Anim.ReceiveContact.On") >= 0.5) then
		rcMemo = nil
		return nil
	end
	local p: any = {}
	for _, k in RC_KEYS do
		local path = "Anim.ReceiveContact." .. k
		p[k] = if Tune.isListed(path) then Tune.get(path) else (ANIM.ReceiveContact :: any)[k]
	end
	rcMemo = p
	return p
end

-- T-202 item 12: the Animator skipped evaluating this rig this frame (a far / throttled character): the receive layer
-- keeps last frame's prediction and solve instead of fighting a stale pose.
local function throttled(st: CharState): boolean
	if st.source.kind ~= "live" then
		-- T-202 part 2c (replay path): a replay rig is stepped per recorded frame (warm-up and seeks too), never per
		-- render frame, so a render-time skip would make a restored checkpoint differ from continuous play
		return false
	end
	local a = st.animator
	if a == nil or a.Parent == nil then
		local h = st.character:FindFirstChildOfClass("Humanoid")
		a = if h then h:FindFirstChildOfClass("Animator") else nil
		st.animator = a
	end
	return a ~= nil and a.EvaluationThrottled
end

-- T-202 part 2c item 6: live seconds from the Receive one-shot's start to its contact key (the tuned duration).
local function receiveKeyT(): number
	local def = ANIM.OneShots.Receive
	return PoseMath.shotOffset(
		ReceiveRecoil.contactT(def.Keys),
		def.Duration,
		Tune.get("Anim.OneShots.Receive.Duration")
	)
end

-- R-212: a pre-started Receive whose touch can no longer come (ReceiveContact.prestartState "drop": past the keep, the
-- press disarmed, or the drawn trajectory replaced) ends into the current hold the way R-139's refused toss does: from
-- what is on screen over Anim.BlendIn, so the player never swings at air. A touch after the drop starts a fresh shot.
local function dropPrestart(st: CharState, now: number, armed: boolean, path: DrawnPath?)
	local shot = st.oneShot
	if not (shot and shot.pre) then
		return
	end
	local rcP = rcParams(now)
	local sameTraj = path ~= nil and shot.preTraj ~= nil and path.traj == shot.preTraj
	if rcP and ReceiveContact.prestartState(shot.pre, now, rcP, armed, sameTraj) == "keep" then
		return
	end
	st.oneShot = nil
	st.holdFrom = st.output
	st.holdSwitch = now
	st.holdBlend = Tune.get("Anim.BlendIn")
	if isStudio then
		st.character:SetAttribute("NetAnimPrestartDropAt", now) -- R-212 Studio readout only
	end
end

-- T-202 part 2c item 6: our receive's touch on a shot pre-started for it (ReceiveContact.keepPrestart). The shot keeps
-- its clock (its contact key is already on the contact); the touch arms the hold at the contact key (or at the shot's
-- clock when the touch comes after it: never backwards) and the platform's hold-and-release from now. False = no such
-- shot: the caller starts one as before.
local function keepReceive(st: CharState, frames: number?): boolean
	local shot = st.oneShot
	local now = st.source:now()
	local rcP = rcParams(now)
	if not (shot and shot.name == "Receive" and rcP and ReceiveContact.keepPrestart(shot.pre, now, rcP)) then
		return false
	end
	shot.pre = nil -- the touch came: from here it is an ordinary started shot
	local k = clockRate(shot)
	local key = HitStop.contactAt(shot.def, fastSpeeds(shot.def))
	local ground = frames ~= nil and not HitStop.holdsOn(shot.name) and not st.source:airborne()
	shot.stop = newStop(shot, math.max(key, (now - shot.start) * k), frames, ground)
	st.reachHit = { at = now, mode = "Receive", w0 = st.reachW, pos = nil }
	if isStudio then
		-- T-202 part 2c Studio row: the contact key's live time minus the touch (0 = on time; today's touch start: +0.05)
		st.character:SetAttribute("NetAnimContactKeyErr", shot.start + key / math.max(k, 1e-6) - now)
	end
	return true
end

local function clearRc(st: CharState, keepBody: boolean?)
	table.clear(st.rc)
	st.rcTarget, st.rcTc, st.rcN = nil, nil, nil
	st.rcReal, st.rcNudge = nil, nil
	st.rcCommit, st.rcLand, st.rcTiltOut = nil, nil, 1 -- A-214: no tilt is drawn without rcTarget
	if not keepBody then
		st.rcBody = nil
		st.rcHip = nil
		st.rcK, st.rcRoot, st.rcApplied = nil, nil, nil
		st.rcLegs, st.rcLayered = nil, nil
	end
end

-- T-202 part 2b: the lunge / hips / zone body layer (ReceiveContact.body) on `pose` at weight `w` from the frame's budget;
-- the ankles it plants from are the ones of the first layered frame (a later one-shot's pin keeps them). Before the
-- spine lean and the platform solve, so the arms reach from the moved body.
local function rcBodyLayer(
	st: CharState,
	pose: Pose,
	w: number,
	dt: number,
	rcP: ReceiveContact.Params,
	feetBase: PoseMath.FeetPin?
): Pose
	local body = st.rcBody
	if body == nil then
		return pose
	end
	local legs = {
		hipHalfWidth = HIP_HALF_WIDTH,
		thigh = st.thigh,
		shin = st.shin,
		reach = Tune.get("Anim.FootPin.Reach"),
	}
	if body.base == nil and feetBase == nil then
		body.base = PoseMath.anklePoints(pose, HIP_HALF_WIDTH, st.thigh, st.shin)
	end
	-- T-208 part A step 2: while the step-shuffle is drawn, the layer plants from the feet it moved this frame
	local out, info = ReceiveContact.body(
		pose,
		body.b,
		body.zones,
		w,
		legs,
		feetBase or body.base,
		rcP,
		body.prev,
		dt,
		body.gate
	)
	body.prev = if info
		then {
			shift = info.shift,
			want = info.want,
			pose = info.pose,
			step = info.step,
			w = info.w,
			input = info.input,
			ask = info.ask,
		}
		else nil
	if info == nil and not (w > 1e-4) then
		st.rcBody = nil -- let go fully (the stepping leg has caught up)
	end
	return out
end

-- R-211: the rigid platform's shoulder pivots off one torso-X line (ArmReach.pivotSkew > SkewWarn) bend the joined shape;
-- warned once per character in Studio (a diagnostic, never in a live server's output)
local skewWarned: { [Model]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local function warnSkew(st: CharState, skew: number)
	if isStudio and skew > ArmReach.SkewWarn and not skewWarned[st.character] then
		skewWarned[st.character] = true
		warn(
			string.format(
				"[BodyAnimator] R-211: %s's shoulder pivots sit %.3f studs off one torso-X line: the rigid platform bends",
				st.character.Name,
				skew
			)
		)
	end
end

local function armReach(
	st: CharState,
	pose: Pose,
	holdBase: string,
	now: number,
	dt: number,
	ballPos: Vector3?,
	ballVel: Vector3?,
	path: DrawnPath?,
	armed: ArmedEntry?
): Pose
	if not (Tune.get("Anim.ArmReach") >= 0.5) then
		st.reachW, st.reachHit = 0, nil
		st.setDrive = nil -- T-210 part A: no prediction, no set drive
		st.blockTc = nil -- T-210 part A: no predicted block contact (the press waits for the touch)
		table.clear(st.reachSolve)
		clearRc(st)
		st.rcFeet = nil
		return pose
	end
	local lead, release = Tune.get("Anim.Reach.Lead"), Tune.get("Anim.Reach.Release")
	-- T-202 part 2a: the forearm platform drives the Receive reach on the drawn path (live, and a replay's recorded path:
	-- part 2c; with no path, T-161's reach)
	local rcP = rcParams(now)
	local skip = rcP ~= nil and throttled(st)
	local rig = ArmReach.T062
	-- T-208 part A step 1: the rigid platform (Anim.ReceiveContact.Rigid) moves the hips over planted feet; a frame
	-- without its solve eases the last shift back to zero at HipStep (A-217; a hold change, the contact gone: no hip pop)
	local hipSpeed: number = if rcP then rcP.HipSpeed else ANIM.ReceiveContact.HipSpeed
	local hipStep: number = if rcP then rcP.HipStep else ANIM.ReceiveContact.HipStep
	local function rigidLegs(): ArmReach.RigidLegs
		return {
			hipHalfWidth = HIP_HALF_WIDTH,
			thigh = st.thigh,
			shin = st.shin,
			reach = Tune.get("Anim.FootPin.Reach"),
		}
	end
	local function letGoHips(p: Pose): Pose
		local last = st.rcHip
		if last == nil then
			return p
		end
		st.rcK, st.rcApplied = nil, nil
		if skip then
			return ArmReach.hipsShifted(p, last, rigidLegs()) -- R-216: a throttled frame keeps last frame's hips
		end
		-- A-220: the final Root offset (the shift + the legs' re-pin drop) eases back at HipStep from last frame's, the
		-- legs <= LegRate (ArmReach.rigidLetGo, the rigid hips' own caps), carried frame to frame until the shift is home
		local out, s, root = ArmReach.rigidLetGo(p, last, rigidLegs(), hipStep * dt, {
			root = st.rcRoot,
			legs = st.rcLegs,
			layered = st.rcLayered,
			legBar = ReceiveContact.legBar(dt, rcP or ANIM.ReceiveContact),
		})
		local home = not (s.Magnitude > 1e-6)
		st.rcHip = if home then nil else s
		st.rcRoot = if home then nil else root
		st.rcLegs, st.rcLayered = if home then nil else out, if home then nil else p
		return out
	end
	local torso: CFrame? = nil
	local function torsoCF(): CFrame
		local t = torso or ArmReach.torsoFrame(st.source:rootCFrame(), pose, rig)
		torso = t
		return t
	end
	local want = 0
	local bodyW = 0 -- T-202 part 2b: the body layer's weight this frame
	local planLive = false -- T-208 part A step 2: the receive contact is still ahead this frame (the shuffle holds)
	local bodyHeld = false -- A-220: a receive touch holds the body layer (its weight from the touch); else it releases
	local hit = st.reachHit
	if hit then
		st.rcNudge = nil -- T-202 item 7: the touch came; the renderer releases what it drew
		if hit.pos == nil then
			-- T-210 part A: a block keeps its pressed reach point (ArmReach.hitPoint), else the drawn ball
			hit.pos = ArmReach.hitPoint(hit.mode, st.reachMode, st.reachBall, st.reachW, ballPos)
		end
		local since = now - hit.at
		-- T-202: a receive touch with a platform target holds it at full weight to the touch + one frame, then lets go
		-- over IkRelease (ReceiveContact.ikWeight); the target stays where the ball met the forearms
		local rcHit = rcP ~= nil and hit.mode == "Receive" and st.rcTarget ~= nil
		bodyHeld = rcHit
		local life = if rcHit and rcP then dt + math.max(rcP.IkRelease, rcP.BodyRelease) else release
		if since >= life or hit.pos == nil then
			st.reachHit, hit = nil, nil
			if rcHit then
				-- A-220: the body layer and the rigid hips let go on from where they are (HipStep / LegRate), not at once
				clearRc(st, true)
				local held = st.rcBody
				if held then
					held.bw = 0
				end
				bodyHeld = false
			end
		else
			want = if rcHit and rcP
				then hit.w0 * ReceiveContact.ikWeight(now, hit.at, dt, rcP)
				else ArmReach.postWeight(hit.w0, since, release)
			st.reachMode, st.reachBall = hit.mode, hit.pos
			local body = st.rcBody
			if rcHit and rcP and body then
				-- T-202 part 2b: the lunge lets go over BodyRelease from the touch + one frame
				bodyW = body.bw * ReceiveContact.bodyWeight(now, hit.at, dt, rcP)
			end
		end
	end
	local setTau: number? = nil -- T-210 part A: s to the predicted set contact this frame (nil = none)
	if not hit then
		local mode = ArmReach.modeForHold(holdBase)
		if mode ~= "Receive" or not rcP or not path then
			clearRc(st, true) -- T-202 part 2b: the body layer releases below
		end
		if mode == "Receive" and rcP and path then
			-- T-202 part 2a: predict on the drawn path, spring pc, the platform on the ball's surface; weight = the IK
			-- envelope x the reach gate. A throttled frame keeps last frame's weight and target.
			if skip then
				want = if st.rcTarget then st.reachW else 0
				bodyW = if st.rcBody then (st.rcBody :: RcBody).bw else 0
				planLive = st.rcTarget ~= nil
			else
				-- T-202 part 2c: an armed press's or a bot's box entry is the contact (item 12); remote humans: none
				local window = if armed
					then ReceiveContact.entryWindow(armed.who, armed.left, rcP.Horizon)
					else nil
				local entryT = if armed and window
					then ReceiveContact.entryTime(
						path.traj,
						path.t,
						st.source:rootCFrame(),
						armed.mult,
						window,
						rcP.ScanStep
					)
					else nil
				local f = ReceiveContact.frame(
					st.rc,
					path.traj,
					path.t,
					dt,
					st.source:rootCFrame(),
					BALL_RADIUS,
					rcP,
					entryT,
					-- A-212: the step-close is planned from this pose's stance (only read on the plan's first frame);
					-- R-220: the hold's own while it still blends in
					if rcP.Rigid >= 0.5 and st.rc.fw == nil
						then ReceiveContact.latchStance(
							pose,
							st.holdTarget,
							st.holdK >= 1 - 1e-6,
							rigidLegs() :: any,
							rcP
						)
						else nil
				)
				if f then
					want = f.w
					planLive = true
					-- T-208 part A step 2: a step-shuffle plan starts drawing on its own first frame only (a plan met
					-- later, after a jump or a let-go, would start mid-travel: a pop)
					local fw = f.fw
					if
						fw
						and fw.kind == "Shuffle"
						and f.fwT0 == path.t
						and st.rcFeet == nil
						and not st.source:airborne()
					then
						st.rcFeet = { fw = fw, t0 = now, backAt = nil, base = nil }
					end
					st.reachMode, st.reachBall, st.rcTarget, st.rcTc = mode, f.pc, f.target, f.tc
					st.rcN = f.n
					if rcP.Rigid >= 0.5 then
						-- A-214 item 1: the tilt eases in once every foot is down: the plan's commit, the shuffle's last
						-- plant, the body layer's step (full at tcRead - IkFull); live time (the drawn clock's lead)
						if st.rcCommit == nil or f.fwT0 == path.t then
							st.rcCommit = now
						end
						local rf = st.rcFeet
						local last = if rf then rf.fw.steps[#rf.fw.steps] else nil
						st.rcLand = ReceiveContact.tiltLand(
							st.rcCommit :: number,
							if rf and last then rf.t0 + last.t1 else nil,
							now + (f.tcRead - path.t),
							rcP
						)
					end
					st.rcReal = f.target + (f.real - f.pc)
					local last = st.rcBody
					local keep = last ~= nil
					st.rcBody = {
						b = f.b,
						zones = f.zones,
						bw = f.bw,
						gate = f.gate,
						base = if keep and last then last.base else nil,
						prev = if keep and last then last.prev else nil,
					}
					bodyW = f.bw
					-- T-202 part 2c item 6: our armed receive's shot starts so its contact key lands on the contact (the
					-- touch keeps it: keepReceive); live time = now + the drawn clock's lead
					local shot = st.oneShot
					if entryT and armed and armed.who == "own" and not (shot and shot.name == "Receive") then
						local tcLive = now + (f.tc - path.t)
						local start = ReceiveContact.prestartAt(tcLive, now, receiveKeyT(), dt)
						if start then
							startOneShot(st, "Receive", now - start, nil, nil, tcLive)
							local started = st.oneShot
							if started and started.pre then
								started.preTraj = path.traj -- R-212
							end
						end
					end
				else
					st.rcNudge = nil -- no contact ahead
				end
			end
		elseif mode and ballPos and ballVel then
			local t = torsoCF()
			local center = (
				ArmReach.shoulderPos("Left", t, rig, pose) + ArmReach.shoulderPos("Right", t, rig, pose)
			) / 2
			-- A-172: keyed on the first entry into the arms' reach spheres (the touch fires at the hitbox edge), else
			-- the closest pass
			local spheres = ArmReach.reachSpheres(
				mode,
				t,
				pose,
				rig,
				REACH.Soft,
				BALL_RADIUS,
				Tune.get("Anim.Reach.Slack")
			)
			local tau, at = ArmReach.preContact(
				ballPos,
				ballVel,
				(BallSim.feelFor(nil)),
				spheres,
				center,
				REACH.PredictRadius,
				lead,
				REACH.PredictSteps
			)
			if tau and at then
				want = ArmReach.preWeight(tau, lead)
				st.reachMode, st.reachBall = mode, at
			end
			setTau = tau
		end
		if mode == "Set" then
			-- T-210 part A: the set's pre-contact drive starts on this prediction (setDriveLayer draws it next frame on)
			st.setDrive = SetDrive.observe(st.setDrive, setTau, now, setDriveParams())
		elseif mode == "Block" then
			-- T-210 part A: the block press comes in on this prediction (blockHold reads it next frame on)
			st.blockTc = if setTau then now + setTau else nil
		end
	end
	st.reachW = if hit then want else ArmReach.stepWeight(st.reachW, want, dt, release)
	local lastBody = st.rcBody
	if lastBody and bodyW <= 1e-4 and not bodyHeld then
		-- T-202 part 2b: no contact ahead any more (a ball that passed, a hold change): the lunge lets go over
		-- BodyRelease instead of snapping; never in the air (the layer plants the feet). A-220: also under a touch that
		-- holds no platform (the echo after the press was let go: the weight would drop to 0 in one frame)
		if rcP == nil or st.source:airborne() then
			st.rcBody = nil -- in the air the layer (planted feet) lets go at once
		else
			lastBody.bw = if skip then lastBody.bw else ReceiveContact.releaseStep(lastBody.bw, dt, rcP)
			bodyW = lastBody.bw
		end
	end
	-- T-208 part A step 2: the step-shuffle (Rigid) moves the feet and the hips (their mean) before the body layer, which
	-- plants from the moved ankles; once the hold ends (the touch + IkRelease, or the contact gone) the feet step back,
	-- the back steps inside CatchUp (HipSpeed wins). In the air: dropped at once (as the body layer).
	local feetBase: PoseMath.FeetPin? = nil
	local feet = st.rcFeet
	if feet and (rcP == nil or st.source:airborne()) then
		st.rcFeet, feet = nil, nil
	end
	if feet and rcP then
		if feet.backAt == nil and not planLive then
			-- A-214: never before the tilt has eased out (it falls over TiltIn x its phase from now): shoulders level
			-- while a foot is in the air; the touch's IkRelease (0.2) already covers TiltIn (0.15)
			local holdEnd = math.max(
				if hit then hit.at + rcP.IkRelease else now,
				now + math.max(rcP.TiltIn, 0) * st.rcTiltOut
			)
			feet.backAt = feet.t0 + ReceiveContact.backFrom(feet.fw, holdEnd - feet.t0)
		end
		local back = ReceiveContact.backStep(feet.fw, rcP)
		local tp = now - feet.t0
		local backAt = if feet.backAt then feet.backAt - feet.t0 else nil
		if backAt and tp >= backAt + #feet.fw.back * back then
			st.rcFeet = nil -- home: the stance again
		else
			-- R-220: the base follows the live ankles while the hold still blends in, latched once it has settled
			local base, keep =
				ReceiveContact.feetBase(feet.base, pose, st.holdK >= 1 - 1e-6, rigidLegs() :: any)
			feet.base = keep
			local at = ReceiveContact.footworkAt(feet.fw, tp, backAt, back)
			pose, feetBase = ReceiveContact.footLayer(pose, at, rigidLegs() :: any, base, rcP)
			torso = nil
		end
	end
	local held = st.rcBody
	if rcP and held and (bodyW > 1e-4 or held.prev ~= nil) then
		-- T-202 part 2b: the lunge / hips / zone trunk first
		pose, torso = rcBodyLayer(st, pose, bodyW, dt, rcP, feetBase), nil
	end
	if rcP and rcP.Rigid >= 0.5 and not skip then
		-- A-214 item 1: the tilt eases out over TiltIn once the contact is no longer ahead
		st.rcTiltOut = ReceiveContact.tiltOut(st.rcTiltOut, planLive, dt, rcP)
	end
	local w, mode, ball = st.reachW, st.reachMode, st.reachBall
	if w <= 1e-3 or mode == nil or ball == nil then
		table.clear(st.reachSolve)
		return letGoHips(pose)
	end
	-- A-172 part 2: the body tips toward the ball first (Anim.Reach.Lean degrees x w; 0 = off), then the arms solve on it
	local rcTarget = if rcP and mode == "Receive" then st.rcTarget else nil
	local leanDeg = Tune.get("Anim.Reach.Lean")
	local rcBody = st.rcBody
	if rcTarget and rcP and rcBody then
		-- T-202 part 2b: the spine leans by its budget share (up to MaxLean), not the fixed reach lean
		local lr = ReceiveContact.leanReach(rcP)
		local spine = rcBody.b.spine
		local need = if lr > 0 then math.clamp(Vector3.new(spine.X, 0, spine.Z).Magnitude / lr, 0, 1) else 0
		leanDeg = rcP.MaxLean * need
	end
	-- T-208 item 2: with the rigid platform the trunk doesn't lean toward the ball (on our rig that drops the ball-side
	-- shoulder and buys reach the feet and hips give); it tilts the platform's face toward the pass, ball-side shoulder up.
	-- A-214 item 1: + TiltSide x the side share, the whole roll x s (level while a foot is in the air); item 2 lever 2:
	-- the pelvis drops the near hip first (PelvisRoll; the Waist carries the shoulder line back)
	local tiltS = if rcTarget
			and rcP
			and rcP.Rigid >= 0.5
		then ReceiveContact.tiltShare(now, st.rcLand, st.rcTiltOut, rcP)
		else 0
	local tiltSd = if rcBody and rcP then ReceiveContact.tiltSide(rcBody.b, rcP) else 0
	if rcTarget and rcP and rcP.Rigid >= 0.5 and rcP.PelvisRoll > 0 then
		local pelvis = ReceiveContact.applyPelvis(
			pose,
			-rcP.PelvisRoll * tiltS * tiltSd * math.clamp(w, 0, 1),
			rigidLegs() :: any,
			rcP
		)
		if pelvis ~= pose then
			pose, torso = pelvis, nil
		end
	end
	local leaned = if rcTarget
			and rcP
			and rcP.Rigid >= 0.5
		then ReceiveContact.applyTilt(
			pose,
			ReceiveContact.tiltRoll(st.rcN, st.source:rootCFrame(), tiltSd, tiltS, rcP),
			w
		)
		else ArmReach.lean(mode, st.source:rootCFrame(), pose, rcTarget or ball, rig, leanDeg, w)
	if leaned ~= pose then
		pose, torso = leaned, nil
	end
	local t = torsoCF()
	if rcTarget and rcP then
		-- T-202 part 2a: both forearms onto the platform target (ArmReach.solvePlatform), each angle moved at most
		-- ReceiveContact.stepLimit a frame (6 deg at 60 fps, 12 in the last 0.1 s before tc); a throttled frame reuses
		-- last frame's solve. T-208 part A step 1 (Rigid): the hips take what the joined shape can't reach (inside the
		-- caps net of the body layer's own shift, <= HipSpeed), the ankles stay, one shared shoulder step aims it.
		local prev = st.reachSolve
		local solved: { [string]: { number } }
		local rigidSolved: { [string]: { number } }? = nil
		if rcP.Rigid >= 0.5 and skip and prev.Left and prev.Right then
			-- R-216: a throttled frame keeps last frame's hips and arms; no rigid search to throw away
			pose, torso = ArmReach.hipsShifted(pose, st.rcHip or Vector3.zero, rigidLegs()), nil
			t = torsoCF()
		elseif rcP.Rigid >= 0.5 then
			-- A-217 item 1: both elbows ease from the hold's bend to ElbowSet by tc - ElbowBy (one shared value), at w
			local elbows = ReceiveContact.setElbows(
				pose,
				ReceiveContact.elbowSet(
					ReceiveContact.elbowHold(pose),
					if path then path.t else now,
					st.rcTc,
					rcP
				),
				w
			)
			if elbows ~= pose then
				pose, torso = elbows, nil
				t = torsoCF()
			end
			local bodyNow = st.rcBody
			local bodyShift = if bodyNow and bodyNow.prev then bodyNow.prev.shift else nil
			-- A-214 item 2: the hips may sit over the feet's mean (the body layer's step widens the side cap by half)
			local bodyStep = if bodyNow and bodyNow.prev then bodyNow.prev.step else nil
			local moved, s, info = ArmReach.rigidReceive(
				st.source:rootCFrame(),
				pose,
				rcTarget,
				rig,
				rcP.Proximal,
				ReceiveContact.rigidCaps(bodyShift, rcP, bodyStep),
				rigidLegs(),
				w,
				st.rcHip or Vector3.zero,
				if skip then 0 else hipStep * dt,
				{
					k = st.rcK,
					kMove = hipSpeed * dt,
					root = st.rcRoot,
					-- A-219 (2): the rigid hips own only what they add to the legs' step (<= LegRate a second in total)
					legs = st.rcLegs,
					layered = st.rcLayered,
					legBar = ReceiveContact.legBar(dt, rcP),
				}
			)
			st.rcLayered = pose
			st.rcHip = if info.shift.Magnitude > 1e-6 then info.shift else nil
			st.rcK, st.rcRoot = info.k, info.root
			warnSkew(st, info.skew)
			if moved ~= pose then
				pose, torso = moved, nil
				t = torsoCF()
			end
			rigidSolved = s
		elseif st.rcHip then
			pose, torso = letGoHips(pose), nil -- the flag turned off mid-reach (Tune)
			t = torsoCF()
		end
		if skip and prev.Left and prev.Right then
			solved = prev
		else
			solved = rigidSolved
				or ArmReach.solvePlatform(t, pose, rcTarget, rig, REACH.Soft, rcP.Proximal, rcP.Passes, prev)
			local cap = ReceiveContact.stepLimit(dt, if path then path.t else now, st.rcTc or math.huge, rcP)
			if rigidSolved then
				-- R-216: one step fraction for both arms, so the joined platform never splits under the cap
				solved = ReceiveContact.limitPair(prev, rigidSolved, cap)
			else
				for _, side in ArmReach.Arms.Receive do
					solved[side] = ReceiveContact.limitAngles(prev[side], solved[side], cap)
				end
			end
		end
		local preArms = if rcP.Rigid >= 0.5 then ReceiveContact.armAngles(pose) else nil
		for _, side in ArmReach.Arms.Receive do
			local a = solved[side]
			st.reachSolve[side] = a
			pose = ArmReach.apply(pose, side, a[1], a[2], a[3], a[4], w)
		end
		if rcP.Rigid >= 0.5 then
			-- A-217 item 3 (c): the applied arms (the weight's ramp and the layered pose included) move <= min(stepLimit,
			-- STEP_MAX as a rate) a frame (A-229: 12 deg a 60-fps frame = 720 deg/s at every fps), one fraction for both
			-- arms; a throttled frame repeats last frame's pose
			if not skip then
				local cap =
					ReceiveContact.stepLimit(dt, if path then path.t else now, st.rcTc or math.huge, rcP)
				local armCap = math.min(cap, PoseGuard.STEP_MAX * 60 * dt)
				pose = ReceiveContact.capArms(pose, st.rcApplied or preArms, armCap)
			end
			st.rcApplied = ReceiveContact.armAngles(pose) -- (the arms only: the torso frame t is unchanged)
			st.rcLegs = pose -- A-219 (2): the legs drawn this frame
		end
		-- T-202 item 7: what the lunge + hips + spine + arms leave is asked of the drawn ball (BallRenderer, draw-only,
		-- <= CheatMax): the solved platform point against the platform target of the ball's real contact point. Only
		-- from a body that is really reaching, near the contact (the cheat eases in over CheatLead); a throttled frame
		-- keeps the last ask.
		local real, tc = st.rcReal, st.rcTc
		if not skip then
			st.rcNudge = if not hit
					and path
					and real
					and tc
					and ReceiveContact.asksNudge(w, path.t, tc, dt, rcP)
				then {
					key = path.traj,
					gap = ArmReach.platformPoint(t, pose, rig, rcP.Proximal) - real,
					tc = tc,
				}
				else nil
		end
		return pose
	end
	if st.rcHip then
		pose, torso = letGoHips(pose), nil -- T-208 part A step 1: the rigid hips let go under T-161's reach
		t = torsoCF()
	end
	local targets = ArmReach.targets(mode, ball, t, (REACH.Offsets :: any)[mode])
	for _, side in ArmReach.Arms[mode] do
		local a, b, y, e = ArmReach.solve(side, t, pose, targets[side], rig, REACH.Soft, st.reachSolve[side])
		st.reachSolve[side] = { a, b, y, e }
		pose = ArmReach.apply(pose, side, a, b, y, e, w)
	end
	return pose
end

-- T-213 part A: a high receive's hands (HighReceive.frame) over the receive layer's output: the overhead pass (soft) /
-- the joined-cup overhead dig (hard) for a contact ball HandsY / HardHandsY above the root, weighted by the receive
-- layer's weight x the hands share, the blend <= 720 deg/s and HipStep, the push after our touch, the body's move drawn
-- as a step (HighReceive.stepFeet). Returns the hands' drawn weight (the recoil's arms and the forearm nudge give way to it). Client pose only.
local function highReach(st: CharState, pose: Pose, now: number, dt: number, path: DrawnPath?): (Pose, number)
	if not (Tune.get("Anim.HighReceive.On") >= 0.5 and Tune.get("Anim.ArmReach") >= 0.5) then
		st.rcHigh = nil
		return pose, 0
	end
	local rcP = rcParams(now)
	local live = st.rcHigh
	local ball = st.reachBall
	local active = rcP ~= nil and st.reachMode == "Receive" and st.rcTarget ~= nil and ball ~= nil
	if not active and live == nil then
		return pose, 0
	end
	if live and live.drawn and rcP and throttled(st) then
		return live.drawn :: Pose, live.k -- T-202 item 12: a throttled rig keeps last frame's
	end
	local hit = st.reachHit
	local since = if active and hit and hit.mode == "Receive" then now - hit.at else nil
	local v: number?, tau: number? = nil, nil
	local tc = st.rcTc
	if active and since == nil and path and tc then
		v = Trajectory.velocityAt(path.traj, tc).Magnitude
		tau = tc - path.t -- the drawn clock (A-195)
	end
	local out, nxt, k = HighReceive.frame(live, {
		pose = pose,
		rootCF = st.source:rootCFrame(),
		dt = dt,
		w = st.reachW,
		ball = if active then ball else nil,
		v = v,
		tau = tau,
		since = since,
		legs = {
			hipHalfWidth = HIP_HALF_WIDTH,
			thigh = st.thigh,
			shin = st.shin,
			reach = Tune.get("Anim.FootPin.Reach"),
		},
		grounded = not st.source:airborne(),
		rig = ArmReach.T062,
		soft = REACH.Soft,
	}, HighReceive.params())
	st.rcHigh = nxt
	if k > 1e-3 then
		st.rcNudge = nil -- the drawn ball is not pulled onto forearms the hands replaced
	end
	return out, k
end

-- T-202 part 2c item 10: dive contacts. In the Dive hold the reaching arm (ReceiveContact.diveSide: the pancake's right
-- hand, the left on a mirrored dive) puts its forearm point on the ball at the dive box's entry (ReceiveContact.diveFrame:
-- the dive's touch fires there for own, bots and remote alike), by the receive layer's one-arm platform solve, each angle
-- moved at most stepLimit a frame; latched per dive shot at the touch, released over IkRelease. On the drawn path (live, or
-- a replay's recorded path); a throttled frame reuses the last solve. `mult` = the diver's dive-box hitbox multiplier.
local function diveReach(
	st: CharState,
	pose: Pose,
	now: number,
	dt: number,
	path: DrawnPath?,
	mult: number
): Pose
	local rcP = rcParams(now)
	local shot = st.diveShot
	if not (rcP and path and shot and Tune.get("Anim.ArmReach") >= 0.5) then
		table.clear(st.diveRc)
		table.clear(st.diveSolve)
		return pose
	end
	local skip = throttled(st)
	local side = ReceiveContact.diveSide(shot.mirror == true)
	local prev = st.diveSolve[side]
	local out: ReceiveContact.DiveOut? = nil
	if skip then
		local d = st.diveRc
		out = if prev
				and d.target
				and d.n
				and d.tc
			then {
				w = ReceiveContact.ikWeight(path.t, d.tc, dt, rcP),
				target = d.target,
				n = d.n,
				tc = d.tc,
				latched = true,
			}
			else nil
	else
		out = ReceiveContact.diveFrame(
			st.diveRc,
			shot,
			path.traj,
			path.t,
			dt,
			st.source:rootCFrame(),
			mult,
			BALL_RADIUS,
			rcP
		)
	end
	if out == nil or not (out.w > 1e-3) then
		table.clear(st.diveSolve)
		return pose
	end
	local rig = ArmReach.T062
	local arms = { side }
	local a: { number }
	if skip and prev then
		a = prev
	else
		local t = ArmReach.torsoFrame(st.source:rootCFrame(), pose, rig)
		local solved = ArmReach.solvePlatform(
			t,
			pose,
			out.target,
			rig,
			REACH.Soft,
			rcP.Proximal,
			rcP.Passes,
			if prev then { [side] = prev } else nil,
			arms
		)
		a = ReceiveContact.limitAngles(prev, solved[side], ReceiveContact.stepLimit(dt, path.t, out.tc, rcP))
	end
	st.diveSolve[side] = a
	return ArmReach.apply(pose, side, a[1], a[2], a[3], a[4], out.w)
end

-- T-067: during a Stillpoint freeze every character keeps its last written pose (no pose time advances; FreezeController
-- also pauses the Animator's tracks underneath).
local function holdJoints(st: CharState)
	for name, cf in st.written do
		local joint = st.joints[name]
		if joint and joint.Parent then
			joint.Transform = cf
		end
	end
end

-- T-268 B3: live s until the body's airborne swing (a FitToAir one-shot: the spike) reaches its unfold key; 0 with no such
-- swing or once past it. The clock is sampleOneShot's (HitStop.warp x the clock rate, over the fitted keys).
local function unfoldLeft(st: CharState, now: number): number
	local shot = st.oneShot
	local fit = shot and shot.def.FitToAir
	if not shot or not fit then
		return 0
	end
	local k = clockRate(shot)
	local clock = HitStop.warp(now - shot.start, shot.stop, k) * k
	return PoseMath.keyLeft(shot.keys or shot.def.Keys, fit.Unfold, clock, k)
end

-- The touchdown's landing one-shot (T-184 part A: SpikeLanding after a spike in this jump), sized by the impact (T-181
-- part 2: `vy` = the last airborne vertical speed). T-268 B3: also called when a waiting landing comes due.
local function startLanding(st: CharState, edgeShot: string, spiked: boolean, vy: number)
	local shotName = PoseMath.landingShotFor(edgeShot, spiked) :: string
	startOneShot(st, shotName)
	local shot = st.oneShot
	local pose = POSES[edgeShot]
	if shot and shot.name == shotName and pose then
		-- T-181 part 2: Landing / BlockLanding sized by the impact (a spike in this jump lands deeper)
		local s = PoseMath.landScale(vy, spiked, landScaleParams())
		shot.scaledKeys = { [edgeShot] = PoseMath.landingKey(pose, s, st.thigh, st.shin) }
		if isStudio then
			st.character:SetAttribute("NetAnimLandScale", s) -- T-181 Studio landing strip readout only
		end
	end
end

-- T-162: this frame's hit-stop decision for the shot and the additive shot (both stepped: each records its own write /
-- cut). True = keep last frame's joints; R-227: the second value = an AtTouch shot is the one holding (its release eases).
local function hitStopHolds(st: CharState, now: number, airborne: boolean): (boolean, boolean)
	local held, atTouch = false, false
	local shot, add = st.oneShot, st.additive
	if shot and shot.stop then
		local action = HitStop.frame(shot.stop, now - shot.start, clockRate(shot), airborne)
		held = action == "hold"
		atTouch = held and HitStop.atTouch(shot.name)
		if action == "write" and isStudio and shot.name == "Spike" then
			st.character:SetAttribute("NetAnimSpikeHoldAt", now) -- T-187 Studio row: the hand's contact frame
		end
	end
	if add and add.stop then
		local addHeld = HitStop.frame(add.stop, now - add.start, clockRate(add), airborne) == "hold"
		atTouch = atTouch or (addHeld and HitStop.atTouch(add.name))
		held = addHeld or held
	end
	return held, atTouch
end

local function stepCharacter(
	st: CharState,
	isLocal: boolean,
	now: number,
	dt: number,
	ballPos: Vector3?,
	ballVel: Vector3?,
	path: DrawnPath?
)
	local airborne = st.source:airborne()
	local velocity = st.source:velocity()
	if not airborne then
		st.groundY = st.source:rootCFrame().Position.Y -- R-034: the take-off height for the spike's air fit
	end
	local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude

	-- Take-off / landing one-shots (R-031: PoseMath.jumpEdgeStep; the local take-off normally started on Jumping).
	local edgeShot, clearApproach = PoseMath.jumpEdgeStep(
		st.edge,
		airborne,
		now,
		velocity.Y,
		st.source:launchVy(), -- R-198: no vy gate for a live bot's drawn airborne edge
		Tune.get("Anim.LandMinAir")
	)
	if clearApproach then
		-- R-016: a remote quick tap can miss JumpCharge at 10 Hz, so never reuse the last jump's approach flag.
		st.approach = false
	end
	if edgeShot == "Takeoff" then
		startTakeoff(st, isLocal)
	elseif edgeShot then
		-- T-184 part A: a plain Landing after a jump that spiked plays the slow-sink SpikeLanding (the human's pick
		-- `spike-landing`); its keys name the same "Landing" pose, so the LandScale key below goes in as scaledKeys.Landing.
		local spiked = st.lastSpikeAt ~= nil and st.lastSpikeAt >= st.edge.airSince
		-- T-268 B3: a swing still short of its unfold key (a late remote swing, a touchdown sooner than predicted) plays on
		-- to it first; the landing starts then (<= Anim.SpikeLandWaitMax)
		local wait = PoseMath.landingWait(unfoldLeft(st, now), Tune.get("Anim.SpikeLandWaitMax"))
		if wait > 0 then
			st.landWait = {
				swing = st.oneShot :: OneShot,
				edge = edgeShot,
				spiked = spiked,
				vy = st.airVy,
				untilAt = now + wait,
			}
		else
			st.landWait = nil
			startLanding(st, edgeShot, spiked, st.airVy)
		end
	else
		local lw = st.landWait
		if lw then
			local swing = st.oneShot
			local verdict = PoseMath.landWaitStep(now, lw.untilAt, airborne, swing == lw.swing, swing == nil)
			if verdict ~= "wait" then
				st.landWait = nil
			end
			if verdict == "land" then
				startLanding(st, lw.edge, lw.spiked, lw.vy)
			end
		end
	end
	if airborne then
		st.airVy = velocity.Y
	end

	if isStudio then
		local forcedShot = studioAttr(st, "NetAnimShot")
		if type(forcedShot) == "string" then
			clearStudioAttr(st, "NetAnimShot")
			if forcedShot == "Dive" or forcedShot == "DiveLeft" then
				-- T-046 pass 3: the §10.7 timeline alone (no lunge physics), so the harness can time it.
				local dive = newDiveShot(st, now, nil)
				dive.mirror = forcedShot == "DiveLeft"
				dive.name = forcedShot
				st.oneShot = dive
			else
				startOneShot(st, forcedShot)
			end
			local rate = studioAttr(st, "NetAnimShotSpeed")
			local shot = if (ANIM.OneShots :: any)[forcedShot]
					and (ANIM.OneShots :: any)[forcedShot].Additive
				then st.additive
				else st.oneShot
			if shot and shot.name == forcedShot and type(rate) == "number" and rate > 0 then
				shot.speed = rate
			end
		end
	end

	-- T-162 hit-stop: from the frame after the contact pose was written until the hold ends, the body keeps that pose
	-- (the take-off / landing edges above still run: a touchdown or a new one-shot ends the hold at once).
	local held, heldAtTouch = hitStopHolds(st, now, airborne)
	if held then
		holdJoints(st)
		st.stopEase = heldAtTouch or st.stopEase -- R-227: the release frame eases from this held pose
		return
	end

	local netPose, charge = "None", 0
	if isLocal then
		netPose, charge = CharacterController:GetNetPose()
	else
		local p, c =
			PoseMath.validNetPose(st.source:getAttribute("NetPose"), st.source:getAttribute("NetPoseCharge"))
		netPose, charge = p or "None", c
	end

	-- T-168.2: the run cycle's parameters while it may play this frame (holdTarget's Run hold), and its phase: 0 on the
	-- first Run frame, then advanced by ground speed.
	local runP = if RunCycle.active(Tune.get("Anim.RunCycle") >= 0.5, speed, airborne, st.runScale)
		then RunCycle.params()
		else nil
	st.runParams = runP
	local prevRunPhase, wasRun = st.runPhase, st.holdName == "Run" -- T-168.3: last frame's, for the smear
	st.runPhase = if runP then RunCycle.stepPhase(st.runPhase, wasRun, speed, dt, runP) else 0

	local name, target, cocking =
		holdTarget(st, netPose, charge, airborne, ballPos, speed, now, isLocal, velocity.Y)
	if name ~= st.holdName then
		if name == "JumpCharge" then
			-- T-211 part A (S1 c): forward along the facing, not the speed alone
			st.approach =
				PoseMath.approachFlag(velocity, st.source:rootCFrame().LookVector, ANIM.ApproachSpeed)
			st.chargeStart = now
			-- T-211 part A (Q-189): an approach charge catches the legs up from the drawn run (Anim.ApproachStep)
			st.approachEase = if st.approach and Tune.get("Anim.ApproachStep.On") >= 0.5 then true else nil
			-- the dip's first frame already uses the approach flag
			name, target, cocking =
				holdTarget(st, netPose, charge, airborne, ballPos, speed, now, isLocal, velocity.Y)
		end
		-- T-212 part A (audit §3): our own bump press (entering Stance) drops the weight only (SplitDrop); the hop +
		-- drop plays on the opponent's contact (splitOnContact). Nothing while a split shot still plays.
		-- T-181 part 4 (A-189 item 1): not on a touchdown (this frame's landing edge, or airborne last frame)
		local touchdown = (edgeShot ~= nil and edgeShot ~= "Takeoff") or st.wasAirborne
		local addName = if additiveLive(st, now) then (st.additive :: OneShot).name else nil
		local press = SplitStepCue.pressShot(name, addName, touchdown)
		if press then
			startOneShot(st, press)
		end
		if name == "Dive" then
			st.oneShot = nil -- the dive owns the body
			st.landWait = nil -- T-268 B3: and no waiting landing starts over it
		end
		if name ~= "JumpCharge" then
			st.approachEase = nil -- T-211 part A: the catch-up belongs to the approach charge only
		end
		-- A-247: the charge floor guard stays on while the hold blends out of JumpCharge (a partly blended dip sinks the
		-- soles 0.2 under the floor without it, tests/FloorGuard row 9)
		st.chargeFade = if st.holdName == "JumpCharge" and name ~= "JumpCharge" then true else nil
		-- R-019: a hold that takes the upper body from a running one-shot (a spike charge pressed during the take-off)
		-- blends from what is on screen, not from the previous hold the shot was covering.
		local running = st.oneShot
		st.holdFrom = if running and PoseMath.yieldsUpperBody(running.def.UpperBodyYieldsTo, name)
			then st.output
			else st.hold
		st.holdSwitch = now
		if name == "SpikeCharge" and isLocal then
			-- R-019 (2): the local cocking runs from the charge-start clock itself (at most one frame back), so the
			-- arm already moves on the first frame the charge is seen instead of sitting at blend 0.
			local started = ActionController:GetSpikeChargeStart()
			if started then
				st.holdSwitch = math.clamp(started, now - dt, now)
			end
		end
		st.holdStart = now
		-- the dive timeline starts from the current output itself; T-187 item 8: our own pressed holds blend in faster
		st.holdBlend = PoseMath.holdBlend(name, isLocal, ANIM.PlayerHolds :: any, Tune.get)
		st.holdName = name
		if isStudio then
			st.character:SetAttribute("NetAnimHold", name) -- R-029 timing readout only
			st.character:SetAttribute("NetAnimHoldAt", st.source:now())
		end
	end
	-- T-168.3: the run smear this frame, on the run cycle's clock (RunSmear.frame), while the Run hold plays
	if runP and name == "Run" and Tune.get("Anim.RunSmear") >= 0.5 then
		local armed = wasRun and st.smearArmed -- R-189: false on entry, true from the first crossing on
		st.smearKind, st.smearSide = RunSmear.frame(
			prevRunPhase,
			st.runPhase,
			wasRun,
			true,
			armed,
			RunCycle.cycleTime(speed, runP) / 2,
			RunSmear.params()
		)
		st.smearArmed = armed or RunSmear.crossed(prevRunPhase, st.runPhase, wasRun)
	else
		st.smearKind, st.smearSide, st.smearArmed = "none", nil, false
	end
	-- T-202 part 2c: our own armed receive's time left, read once per frame (R-212's exit here, the box entry below)
	local ownArmedLeft = if isLocal then ActionController:GetArmedReceiveLeft() else nil
	-- R-212: only our own armed press pre-starts (armReach), so only our arm is read
	dropPrestart(st, now, ownArmedLeft ~= nil, path)
	local tossShot = st.oneShot
	if isLocal and tossShot and (tossShot.name == "ServeToss" or tossShot.name == "JumpServeToss") then
		-- R-139: a refused toss (the ball still on the palm one round trip past the release) ends the toss pose and
		-- blends back to ServeHold from what is on screen (no pop).
		local release = (ANIM.ServeTossRelease :: any)[tossShot.name] :: number?
		local releaseAt = PoseMath.shotOffset(
			release,
			tossShot.def.Duration,
			Tune.get(`Anim.OneShots.{tossShot.name}.Duration`)
		)
		if
			PoseMath.tossRefusedExit(
				(now - tossShot.start) * (tossShot.speed or 1),
				releaseAt,
				PoseMath.tossRefuseGrace(
					Tune.get("Anim.ServeTossRefuseGrace"),
					Tune.get("Anim.ServeTossRefuseMargin"),
					ownRoundTrip()
				),
				st.source:getAttribute(SERVE_HOLD_ATTRIBUTE) == true,
				ownTossRefused -- R-035: the server's refusal ends it at once; the grace stays the fallback
			)
		then
			ownTossRefused = false
			st.oneShot = nil
			st.holdFrom = st.output
			st.holdSwitch = now
			st.holdBlend = Tune.get("Anim.BlendIn")
		end
	end
	if name == "Block" then
		st.edge.blockedInAir = true
	end
	target = blockHold(st, name, target, now, dt) -- T-210 part A
	local holdBase = if string.sub(name, 1, 6) == "Force:" then string.sub(name, 7) else name
	local k = PoseMath.ease("QuadOut", (now - st.holdSwitch) / math.max(st.holdBlend, 1e-3))
	local hold = lerpLayer(st.holdFrom, target, k, st.holdMemo)
	st.holdK, st.holdTarget = k, target.pose
	if k >= 1 then
		st.chargeFade = nil -- A-247: the blend out of the charge is done
	end
	if name == "SpikeCharge" then
		-- T-078: pelvis + legs arrive by the switch blend (k) as before; the upper body winds up through the whole charge
		local wind = PoseMath.spikeWindupWeight(
			now - st.holdSwitch,
			st.holdBlend,
			Tune.get("Anim.SpikeWindupFirst"),
			Tune.get("Anim.SpikeWindupTime")
		)
		local arm = PoseMath.spikeWindupWeight( -- T-184: the hitting arm leads (the bow by SpikeCockBlend)
			now - st.holdSwitch,
			st.holdBlend,
			Tune.get("Anim.SpikeWindupFirstArm"),
			Tune.get("Anim.SpikeWindupTime")
		)
		local from = if math.max(st.holdFrom.w, st.holdFrom.legW or 0) <= 0
			then target.pose
			else st.holdFrom.pose
		hold = {
			pose = PoseMath.spikeWindupPose(from, target.pose, k, wind, SPIKE_SLERP, arm),
			w = hold.w,
			legW = hold.legW,
		}
	end
	hold = shuffleLegs(st, hold, holdBase, airborne, velocity, speed, dt)
	hold = idleBreath(st, hold, holdBase, airborne, isLocal, dt)
	hold = pressAckLayer(st, hold, now)
	hold = setDriveLayer(st, hold, name, airborne, now) -- T-210 part A
	st.hold = hold

	local out = hold
	local recoilArms: Pose? = nil
	local footPlant = not airborne
		and (GROUNDED_HOLDS[name] == true or GROUNDED_HOLDS[string.sub(name, 7)] == true)
	local footLevel = false -- T-046 pass 2: a grounded one-shot that keeps its sheet ankle pitch still levels the roll
	local shot = st.oneShot
	if shot and airborne and shot.pin then
		shot.pin = nil -- T-181 part 3: a shot that leaves the floor lets go of the feet
	end
	-- T-046 pass 2: a one-shot blends back into the hold as it will be written (feet planted), so the ankles don't
	-- pop when a non-planting shot (Receive / Set) ends on a grounded hold.
	local holdOut = if footPlant
		then { pose = PoseMath.footPlant(hold.pose), w = hold.w, legW = hold.legW }
		else hold
	local landRun = 0 -- A-250: this frame's legs handover weight (a LegsToRun landing shot under a run start)
	if shot then
		local sampled = sampleOneShot(shot, holdOut, now)
		if not sampled and not airborne and PoseMath.landRunOpen(shot.landRun) then
			sampled = holdOut -- A-250: the shot is over (it ends on the hold); its legs' handover finishes on the hold
		end
		if sampled then
			-- R-019: Takeoff with a spike charge / block running: legs and Root from the shot, upper body from the hold.
			if PoseMath.yieldsUpperBody(shot.def.UpperBodyYieldsTo, holdBase) then
				sampled = {
					pose = PoseMath.maskUpperBody(sampled.pose, holdOut.pose),
					w = sampled.w,
					legW = sampled.legW,
				}
			end
			out = sampled
			recoilArms = sampled.recoilArms -- T-202 part 2c item 8: added after the IK, below
			footPlant = not airborne and shot.def.FootPlant == true
			footLevel = not airborne and shot.def.FootPlant == false
			cocking = cocking or shot.def.Cocking == true
			if shot.def.LegsToRun and not airborne then
				-- A-250 (Q-195): once the root runs off the landing, Root and the legs go to the locomotion, paced
				local planted = if footPlant then PoseMath.footPlant(sampled.pose) else sampled.pose
				shot.landRun = PoseMath.landRunStep(
					shot.landRun or 0,
					speed,
					PoseMath.legGap(shot.landLegs or shot.prevLegs or planted, holdOut),
					dt,
					landRunParams()
				)
				landRun = shot.landRun :: number
				if landRun > 0 and not shot.landLegs then
					-- the legs (and their weight) the handover starts from (PoseMath.handLegs `frozen` / `w0`): last
					-- frame's, so this frame adds no turn of the shot's own on top of the handover's first step
					shot.landLegs = shot.prevLegs or planted
					shot.landW = shot.prevLegW or sampled.legW or sampled.w
				end
				shot.prevLegs, shot.prevLegW = planted, sampled.legW or sampled.w
			end
		else
			st.oneShot = nil
		end
	end
	local add = st.additive
	if add then
		local delta = sampleOneShot(add, hold, now)
		-- T-212 part A: plus what is left of the additive it replaced (SplitStepCue.carryWeight)
		local carry = add.carry
		local carryW = if carry then SplitStepCue.carryWeight(now - add.start, add.carryFade or 0) else 0
		if delta or carryW > 0 then
			local d: Pose = if delta then delta.pose else {}
			if carry and carryW > 0 then
				d = PoseMath.addRaw(d, PoseMath.scale(carry, carryW))
			end
			add.lastDelta = d
			out = { pose = PoseMath.addRaw(out.pose, d), w = out.w, legW = out.legW }
		else
			st.additive = nil
		end
	end

	local pose = out.pose
	if airborne and name ~= "Dive" and st.oneShot == nil then
		-- A-251 (Q-196): a folded hold (a spike charge still held as a tap's air runs out) hands its legs to the plain
		-- flight pose before the touchdown flatten, paced; once started it runs to the end of the flight. A one-shot
		-- (the release's Spike, the Landing) resets it: its "@from" is st.output, which already holds the blend.
		local flight = PoseMath.flightPose(FLIGHT, velocity.Y, Tune.get("Anim.Flight.FullVy"))
		st.heldLand = PoseMath.heldLandStep(
			st.heldLand or 0,
			-- the hold's target too: a charge pressed late starts the hand-over while its knees are still folding
			math.min(PoseMath.kneeMin(pose), PoseMath.kneeMin(target.pose)),
			flagLeft(st, dt),
			Tune.get("Anim.ToeClearTime"),
			PoseMath.heldLandGap(pose, flight),
			dt,
			heldLandParams()
		)
		pose = PoseMath.heldLandLegs(pose, flight, st.heldLand :: number)
	else
		st.heldLand = nil
	end
	-- T-076 §8: secondary motion on top of everything in the air (holds and one-shots), so no joint holds still; the
	-- dive has its own timeline. Settles in from take-off and out after the touchdown (the Landing shot runs under it).
	-- It is taken back out of st.output below, so a one-shot's "@from" / a hold's blend start never carry it twice.
	if airborne and not st.wasAirborne then
		st.flightStart = now
	end
	st.wasAirborne = airborne
	local inFlight = airborne and name ~= "Dive"
	st.flightAmp = PoseMath.settle(st.flightAmp, if inFlight then 1 else 0, dt, Tune.get("Anim.Flight.Blend"))
	local drift: Pose? = nil
	if st.flightAmp > 0 or inFlight then
		drift = PoseMath.flightDrift(
			now - st.flightStart,
			st.flightPhase,
			st.flightAmp,
			if inFlight then 1 else st.flightAmp,
			{
				Amp = Tune.get("Anim.Flight.Amp"),
				Rate = Tune.get("Anim.Flight.Rate"),
				HingeRate = Tune.get("Anim.Flight.HingeRate"),
				HingeMax = Tune.get("Anim.Flight.HingeMax"),
			}
		)
		pose = PoseMath.addRaw(pose, drift :: Pose)
	end
	local stepClose = Tune.get("Anim.ApproachStep.On") >= 0.5
	local heelRelease = if stepClose then Tune.get("Anim.ApproachStep.HeelRelease") else 0
	if
		name == "JumpCharge"
		and st.approach
		and now - st.chargeStart < Tune.get("Anim.HeelPlantTime") + heelRelease
	then
		-- §10.4 last-step heel plant; T-211 part A: the right foot only while the step-close's left foot is in the air,
		-- eased back to the level foot over HeelRelease; R-229: pivoting on the heel (the rig's leg + foot), so the heel
		-- stays on the floor
		pose = PoseMath.approachHeelPlant(
			pose,
			ANIM.HeelPlantAnkle,
			stepClose,
			PoseMath.heelPlantWeight(now - st.chargeStart, Tune.get("Anim.HeelPlantTime"), heelRelease),
			st.runLeg
		)
	elseif footPlant then
		pose = PoseMath.footPlant(pose)
	elseif footLevel then
		pose = PoseMath.footPlant(pose, true)
	end
	if landRun > 0 then
		-- A-250: after the shot's foot plant, so the hold's legs come in as the hold writes them (holdOut)
		local handed = PoseMath.handLegs(
			{ pose = pose, w = out.w, legW = out.legW },
			holdOut,
			landRun,
			(shot :: OneShot).landLegs,
			(shot :: OneShot).landW
		)
		pose = handed.pose
		out = { pose = out.pose, w = out.w, legW = handed.legW, recoilArms = out.recoilArms }
	end
	if inFlight then
		-- A-239 (Q-186): the ankles level out over the last Anim.ToeClearTime before the predicted touchdown, so pointed
		-- toes (FlightFall, a spike's unfold) never reach through the floor; the Landing shot then starts from level feet.
		-- R-233: counted down to the grounded flag's flip (flagLeft), not to the take-off height, so it is whole by then.
		pose =
			PoseMath.toeClear(pose, PoseMath.toeClearWeight(flagLeft(st, dt), Tune.get("Anim.ToeClearTime")))
	end
	-- A-068: the dive's kick leg gets the §8 hip-extension exception from KickRise to the recovery start.
	local kickHip: string? = nil
	local diveShot = st.diveShot
	-- T-106 part 2: the Studio harness dive (NetAnimShot "Dive" / "DiveLeft", maybe slowed) gets the same window on its
	-- own shot clock, so it plays exactly what a real dive plays.
	local harnessDive = st.oneShot
	if name == "Dive" and diveShot then
		kickHip = PoseMath.diveKickHip(
			now - diveShot.start,
			diveShot.def.Duration, -- = the total newDiveShot built the keys from
			ANIM.DivePhases,
			diveShot.mirror == true
		)
	elseif name == "Force:DiveContact" and isLocal and editorPose == "DiveContact" then
		-- T-111 part 2b: the editor's Contact key gets the kick-hip exception the real dive has at that moment
		kickHip = PoseMath.diveKickHip(
			ANIM.DivePhases.Contact,
			Tune.get("Dive.Duration") + Tune.get("Dive.Recovery"),
			ANIM.DivePhases,
			false
		)
	elseif isStudio and harnessDive and (harnessDive.name == "Dive" or harnessDive.name == "DiveLeft") then
		kickHip = PoseMath.diveKickHip(
			(now - harnessDive.start) * (harnessDive.speed or 1),
			harnessDive.def.Duration,
			ANIM.DivePhases,
			harnessDive.mirror == true
		)
	end
	-- T-168.S1: the run's hips may extend past §8 to Anim.Run.HipExtendMin (the Architect's run-only ruling), with full
	-- room in the Run hold and runAmp's share while it blends out (last frame's: settled below), so nothing pops.
	local runHip = if name == "Run" then 1 else st.runAmp
	pose = if runHip > 0
		then RunCycle.clampRun(pose, Tune.get("Anim.Run.HipExtendMin"), runHip, cocking, kickHip)
		else PoseMath.clampPose(pose, cocking, kickHip)
	-- T-202 part 2c: our own armed receive fires at the box entry (ActionController stepBuffers), so the pose aims there
	local armed: ArmedEntry? = nil
	-- our hitbox multiplier (the receive press and, item 10, the dive box), read once
	local ownMult = if isLocal then ActionController:GetHitboxMult() else 1
	if isLocal then
		local left = ownArmedLeft
		armed = if left then { who = "own", left = left, mult = ownMult } else nil
	elseif st.bot then
		-- T-202 part 2c item 12: a bot touches at its box entry (T-207), with its Zone hitbox (the step loop reads it)
		armed = { who = "bot", mult = st.bot }
	end
	-- T-268 B1: the layer-free pose a shot started while the receive layers are live starts from (startOneShot)
	st.baseOutput =
		{ pose = if drift then PoseMath.add(pose, drift, -1) else pose, w = out.w, legW = out.legW }
	pose = armReach(st, pose, holdBase, now, dt, ballPos, ballVel, path, armed) -- T-161 (off at Anim.ArmReach 0); T-202 path
	local highK
	pose, highK = highReach(st, pose, now, dt, path) -- T-213 part A
	if name == "Dive" then
		-- T-202 part 2c item 10: the dive's forearm meets the ball at the dive box's entry (own hitbox / a bot's Zone / 1)
		local diveMult = if isLocal then ownMult else st.bot or 1
		pose = diveReach(st, pose, now, dt, path, diveMult)
	elseif st.diveRc.key ~= nil then
		table.clear(st.diveRc)
		table.clear(st.diveSolve)
	end
	if recoilArms then
		-- T-202 part 2c item 8: the recoil's arms on top of the solved platform (the IK can't mask them); 0 until the touch
		-- + one frame, so the arms never leave the ball before contact
		-- T-213 part A: the hands' share takes the forearm recoil out
		pose = PoseMath.addRaw(pose, if highK > 0 then PoseMath.scale(recoilArms, 1 - highK) else recoilArms)
	end

	-- §11 rule 5: head on the ball.
	local neck: PoseMath.JointPose = pose.Neck or EMPTY
	local basePitch, baseYaw = neck.pitch or 0, neck.yaw or 0
	local wantPitch, wantYaw = basePitch, baseYaw
	-- T-055: a recharging player hangs the head and looks at the floor, not at the ball.
	if ballPos and name ~= "Recharge" and name ~= "Force:Recharge" then
		local rootJ: PoseMath.JointPose = pose.Root or EMPTY
		local waistJ: PoseMath.JointPose = pose.Waist or EMPTY
		local rootCF = st.source:rootCFrame()
		local dir = rootCF:VectorToObjectSpace(ballPos - (rootCF.Position + Vector3.yAxis * HEAD_HEIGHT))
		wantPitch, wantYaw = PoseMath.lookAt(
			dir,
			(rootJ.pitch or 0) + (waistJ.pitch or 0),
			(rootJ.yaw or 0) + (waistJ.yaw or 0),
			basePitch,
			baseYaw,
			ANIM.LookWeight
		)
	end
	local alpha = 1 - math.exp(-Tune.get("Anim.LookRate") * dt)
	st.lookPitch += (wantPitch - st.lookPitch) * alpha
	st.lookYaw += (wantYaw - st.lookYaw) * alpha
	-- clampPose's result is a new table only this frame holds (T-139 step 2 (b)), so the Neck is set on it directly.
	pose.Neck = { pitch = st.lookPitch, yaw = st.lookYaw, roll = neck.roll }

	-- §10.8 sprint lean on top of whatever runs (0 at walk speed and below, so it only shows when sprinting).
	local sprintW = if airborne or name == "Dive"
		then 0
		else PoseMath.sprintWeight(
			speed,
			Tune.get("Movement.WalkSpeed"),
			Tune.get("Movement.SprintSpeed")
		)
	-- T-168.2: the run cycle has its own lean, so the sprint lean gives way as the Run hold blends in (and comes back
	-- as it blends out).
	st.runAmp = PoseMath.settle(
		st.runAmp,
		if name == "Run" then 1 else 0,
		dt,
		Tune.get(if name == "Run" then "Anim.BlendIn" else "Anim.BlendOut")
	)
	sprintW = RunCycle.sprintLeanWeight(sprintW, st.runAmp)
	local lean = if sprintW > 0 then PoseMath.scale(POSES.Sprint, sprintW) else nil

	st.output = { pose = if drift then PoseMath.add(pose, drift, -1) else pose, w = out.w, legW = out.legW }
	-- R-024 (Studio only): character attribute "NetAnimTrace" = true publishes, every frame, "NetAnimTraceLine" =
	-- hold name, hold weight, written weight, one-shot, and the write mode of each leg joint (a = Animator base,
	-- k = kept Animator base, i = identity base) so a harness can log the hand-off after a dive frame by frame.
	local trace: { [string]: string }? = if isStudio and studioAttr(st, "NetAnimTrace") == true
		then {}
		else nil
	-- T-109 part 2: the local player's held block lean rolls the whole body. Part 3: every other rig (humans, bots, and
	-- every rig in a replay) rolls by its replicated NetBlockLean (TouchMath.netBlockLean; untrusted -> upright).
	-- R-088: only while it is airborne (TouchMath.remoteLean), so a lean that outlives the landing never rolls the
	-- landing pose. T-255 part C item 3: the air lean of every airborne player (was: NetPose "Block" only).
	local leanSide = if isLocal
		then (ActionController:GetBlockLean())
		else TouchMath.remoteLean(
			st.source:getAttribute("NetBlockLean"), -- = TouchMath.LEAN_ATTRIBUTE (AttrName literal for the type)
			airborne
		)
	-- T-211 part A (Q-189): the approach catch-up runs on the ground only (a take-off ends it)
	if airborne then
		st.approachEase = nil
	end
	local approachEase = st.approachEase == true
	local easing, legEasing = writeJoints(st, {
		pose = pose,
		w = out.w,
		legW = out.legW,
		add = lean,
		rootPre = leanRootPre(st, leanSide),
		-- R-191: no drawn sole under the floor while the run is on screen (its blend in / out included)
		floor = st.floorChain,
		floorW = FloorGuard.weight(name == "Run", airborne, st.runAmp),
		-- A-247 (Q-192): the grounded charge's soles (and its blend-out's) >= the rest sole - SwingClear (a Root raise
		-- only; the Dip's Root drop sank both 0.09 under the floor top standing)
		chargeW = FloorGuard.weight(name == "JumpCharge" or st.chargeFade == true, airborne, 0),
		-- A-247: while it blends out, down to the next hold's own sole if that is lower (Stance), so no drop at the end
		chargeTo = if name ~= "JumpCharge" then st.holdTarget else nil,
		chargeClear = Tune.get("Anim.ApproachStep.SwingClear"),
		-- R-227: after an AtTouch hit-stop every joint catches up at <= Anim.HitStop.ReleaseRate, until none is held back
		cap = if st.stopEase then HitStop.releaseStep(dt) else nil,
		-- T-211 part A (Q-189): the run -> approach charge: every leg joint <= CatchUpRate from what was drawn, and the
		-- hips only as low as those legs allow (no sole under the floor / the charge pose's own sole)
		legCap = if approachEase
			then math.rad(Tune.get("Anim.ApproachStep.CatchUpRate")) * math.max(dt, 0)
			else nil,
		swing = if approachEase then { tol = Tune.get("Anim.ApproachStep.SwingClear") } else nil,
	}, trace)
	if not easing then
		st.stopEase = nil
	end
	-- T-211 part A: the catch-up ends once no leg joint was held back after the hold blend finished (or in the air)
	if approachEase and not legEasing and st.holdK >= 1 then
		st.approachEase = nil
	end
	if trace then
		local parts = {}
		for _, joint in LEG_JOINTS do
			table.insert(parts, joint .. ":" .. string.sub(trace[joint] or "-", 1, 1))
		end
		st.character:SetAttribute(
			"NetAnimTraceLine",
			string.format(
				"%s hw%.3f w%.3f %s %s",
				name,
				hold.w,
				out.w,
				if st.oneShot then st.oneShot.name else "-",
				table.concat(parts, " ")
			)
		)
		-- T-106 part 2: the real dive's shot clock this frame (-1 = no dive), so a harness can line frames up with
		-- the §10.7c key times.
		st.character:SetAttribute(
			"NetAnimDiveT",
			if st.diveShot and name == "Dive" then now - st.diveShot.start else -1
		)
	end
end

-- Touch broadcasts ----------------------------------------------------------------------------------------------------

local NOBODY = math.huge -- "no local player" for the PoseMath own-touch rules (a replay: every rig is remote)

-- Plays a touch broadcast's one-shots. `resolve` = toucher UserId (negative for a bot) -> its CharState; `own` = the
-- local player's UserId on the live path (our own contacts already played from PoseEvent) with its state, nil in a
-- replay (the viewer's own recorded contacts play from their broadcast like everyone's).
-- T-188 part C: who the local viewer is for `toucher`'s body (FeedbackMath.viewerOf by court side; no own rig = a
-- spectator, as in a replay).
local function viewerFor(
	toucher: number,
	own: number?,
	st: CharState,
	ownState: CharState?
): FeedbackMath.Viewer
	local mySide = if ownState then Court.sideOf(ownState.source:rootCFrame().Position) else nil
	return FeedbackMath.viewerOf(
		toucher,
		own or NOBODY,
		Court.sideOf(st.source:rootCFrame().Position),
		mySide
	)
end

-- T-188 part C: the body hold `viewer` sees for a `kind` touch at public speed `speed` (no grade: R5); 0 for a kind
-- impactTier doesn't know.
local function touchHold(kind: string, speed: number, viewer: FeedbackMath.Viewer): number
	local tier = FeedbackMath.impactTier(kind, speed, nil, viewer == "own", 0, viewer == "teammate")
	return if tier then tier.holdFrames else 0
end

-- T-212 part A (audit §3): an opponent's Spike / Serve contact starts the split step on every drawn character on the
-- other half that stands in Ready / Stance on the floor, once per contact (SplitStepCue.fromPayload). The live
-- broadcast and the replay both call it on the frame the touch arrives, before the rigs step.
local function splitOnContact(payload: { [string]: any }, list: { CharState })
	for _, st in list do
		local root = st.source:rootCFrame().Position
		if SplitStepCue.fromPayload(payload, root, st.holdName, st.source:airborne(), st.splitT0) then
			st.splitT0 = payload.t0
			startOneShot(st, "SplitStep")
		end
	end
end

local function playTouch(
	payload: AnimSource.TouchPayload,
	resolve: (userId: number) -> CharState?,
	own: number?,
	ownState: CharState?,
	incoming: number? -- T-198: the drawn ball's speed just before this touch (studs/s), nil = unknown
)
	local toucher = payload.toucher
	if toucher == nil then
		return
	end
	-- R-062: a server-resolved Block carries the spike it stopped; play the hitter's swing from it (no Spike broadcast
	-- ever played it), first, then the blocker's BlockPress below. Same rule as a Spike broadcast (no offset); our own
	-- swing only if it didn't already play.
	-- T-188 part C: a block's outcome (stuff / soft) from the ball's new path and the blocker's facing (public)
	local blocker = if payload.kind == "Block" then resolve(toucher) else nil
	local outcome = if blocker
		then FeedbackMath.blockOutcome(payload.v0, blocker.source:rootCFrame().LookVector, nil)
		else "soft"
	if payload.kind == "Block" and payload.serverResolved == true then
		local spike = BlockReveal.spikeFromPayload(payload.spike)
		local hitter = spike and resolve(spike.toucher)
		if spike and hitter then
			-- T-188 part C: the spiker's hold is the block's (stuff 5, soft 0, x the viewer), not the spike's own
			local _, spikerFrames =
				FeedbackMath.blockHolds(outcome, "remote", viewerFor(spike.toucher, own, hitter, ownState))
			local shot = PoseMath.resolvedSpikeShot(
				spike.kind,
				spike.toucher,
				own or NOBODY,
				hitter.lastSpikeAt,
				hitter.source:now(),
				Tune.get("Anim.OwnSpikeDedupe")
			)
			if shot then
				startOneShot(hitter, shot, nil, nil, spikerFrames)
			end
		end
	end
	if own and toucher == own then
		-- R-061: our block that the server resolved (T-089) had no request, so no PoseEvent played it.
		if
			ownState
			and PoseMath.ownResolvedBlockPress(
				payload.kind,
				payload.serverResolved,
				toucher,
				own,
				ownState.lastBlockPressAt,
				ownState.source:now(),
				Tune.get("Anim.OwnBlockDedupe")
			)
		then
			startOneShot(
				ownState,
				blockTouchShot(ownState, outcome == "soft"), -- T-210 part A
				nil,
				nil,
				(FeedbackMath.blockHolds(outcome, "own", "remote"))
			)
		end
		return
	end
	local kind = payload.kind
	local serveShot = PoseMath.serveShotFor(kind)
	-- T-070: a toss has no touch request; every other contact needs one (bounces / drops carry no requestTime).
	if payload.requestTime == nil and not (serveShot and kind ~= "Serve") then
		return
	end
	local st = resolve(toucher)
	if not st then
		return
	end
	if serveShot then
		-- T-070: their toss broadcast arrives as the ball leaves the hand, so the toss starts at its release key.
		local release = (ANIM.ServeTossRelease :: any)[serveShot] :: number?
		local def = (ANIM.OneShots :: any)[serveShot]
		local offset =
			PoseMath.shotOffset(release, def.Duration, Tune.get(`Anim.OneShots.{serveShot}.Duration`))
		startOneShot(st, serveShot, offset)
	elseif kind == "Receive" or kind == "Spike" or kind == "Feint" then
		-- T-188 part C: the toucher's hold by power (a spike's outgoing speed) / incoming weight (a receive: the digger
		-- only, the spiker gets nothing from the dig), x the viewer. A feint keeps T-162's no-hold (a soft tip).
		local viewer = viewerFor(toucher, own, st, ownState)
		-- R-222 item 4: a jump serve (a Spike payload with serve) holds the jump-serve rows (3 / 2 / 2), not the spike's
		local frames = if kind == "Spike"
			then touchHold(FeedbackMath.impactKind(kind, payload.serve), payload.v0.Magnitude, viewer)
			elseif kind == "Receive" then touchHold(kind, incoming or 0, viewer)
			else nil
		startOneShot(st, kind, nil, nil, frames)
		setRecoil(st, incoming) -- T-198 (a Receive only)
	elseif kind == "Block" then
		local blockerFrames =
			FeedbackMath.blockHolds(outcome, viewerFor(toucher, own, st, ownState), "remote")
		startOneShot(st, blockTouchShot(st, outcome == "soft"), nil, nil, blockerFrames) -- T-210 part A
	elseif kind == "Set" then
		local flat = Vector3.new(payload.v0.X, 0, payload.v0.Z)
		local back = flat:Dot(st.source:rootCFrame().LookVector) < 0
		local frames = touchHold(
			FeedbackMath.impactKind(kind, payload.serve),
			payload.v0.Magnitude,
			viewerFor(toucher, own, st, ownState)
		)
		startOneShot(st, if back then "BackSet" else "Set", nil, nil, frames)
	end
end

local spikeSendProbe = false -- T-187 Studio row (SpikeSendProbe), Studio only
-- T-188 part C: our last receive / set press (ActionController.TouchReport), taken by the PoseEvent that plays it
local ownPress: { kind: string, grade: string?, speed: number }? = nil

-- AnimSource:live-begin (the live world: which rigs exist, the local player's own hooks)
local lastAnimNow: number? = nil -- R-138: localNow of the last animated frame
local lastBallPos: Vector3? = nil -- T-161: the drawn ball on the last animated frame
-- R-201: the path drawn on the last frame, read in step before this frame's broadcasts swap it (class K: never rely on
-- the order of BallRenderer's and BodyAnimator's OnClientEvent handlers); a receive's incoming speed is velocityAt on it
local lastTraj: Trajectory.Trajectory? = nil

local function step(frameDt: number)
	-- R-138: one time base. After a freeze, isFrozen() is false at the server's untilT while localNow() stays stopped
	-- for one one-way latency; hold every body until the clock moves, and animate on localNow's own dt.
	local now = GameClock.localNow()
	lastTraj = BallRenderer:GetTrajectory() -- R-201: every frame, a freeze included (the receive after it has a path)
	local dt = PoseMath.animTick(GameClock.isFrozen(), now, lastAnimNow, frameDt)
	if dt == nil then
		for _, st in states do
			holdJoints(st)
			st.smearKind = "none" -- T-168.3: a freeze holds the body, not a smear frame
		end
		return
	end
	lastAnimNow = now
	local ballPos = BallRenderer:GetBallPosition()
	-- T-161: the drawn ball's velocity (frame difference on the animation clock) for the arm-reach prediction
	local ballVel: Vector3? = if ballPos and lastBallPos and dt > 0 then (ballPos - lastBallPos) / dt else nil
	lastBallPos = ballPos
	-- T-202 part 2a: the drawn path and the server time the ball is drawn at (the receive-contact prediction's clock)
	local _, drawT = BallRenderer:GetBallTimes()
	local path: DrawnPath? = if lastTraj and drawT then { traj = lastTraj, t = drawT } else nil
	-- R-116: AnimStateBook keeps a character's one state while the character exists, dead or alive (a dead player's
	-- state is kept, not stepped, until Player.Character moves to the respawned model); gone states are dropped once.
	local present: { Model } = {}
	local listed: { [Model]: boolean } = {}
	local localCharacter = player.Character
	for _, p in Players:GetPlayers() do
		local character = p.Character
		if character and not listed[character] then
			listed[character] = true
			table.insert(present, character)
		end
	end
	-- T-082: practice bots (Workspace.NetBots) animate like remote players, from the same attributes.
	local isBot: { [Model]: boolean } = {}
	local bots = Workspace:FindFirstChild("NetBots")
	if bots then
		for _, character in bots:GetChildren() do
			if character:IsA("Model") and not listed[character] then
				listed[character] = true
				isBot[character] = true
				table.insert(present, character)
			end
		end
	end
	-- T-202 part 2c item 12: a bot's receive hitbox multiplier from its replicated NetZoneUntil (game time)
	local function botHitboxMult(character: Model): number
		local z = character:GetAttribute("NetZoneUntil")
		local zoned = type(z) == "number" and Zone.activeAt(z, GameClock.now())
		return if zoned then Config.Zone.HitboxMultiplier else 1
	end
	local function animated(character: Model, st: CharState): boolean
		if isBot[character] then
			return st.root.Parent ~= nil
		end
		return liveAlive(st)
	end
	local live = AnimStateBook.sweep(states, present, makeState, animated, dropState)
	-- T-168.3: a kept state that isn't stepped this frame (a dead player's) draws no smear
	for _, st in states do
		st.smearKind = "none"
	end
	-- T-202 item 7: one body may ask the drawn ball for its platform gap: the earliest contact (ReceiveContact.firstAsk)
	local ask: { key: any, gap: Vector3, tc: number }? = nil
	for _, character in live do
		states[character].bot = if isBot[character] then botHitboxMult(character) else nil -- T-202 part 2c item 12
		stepCharacter(states[character], character == localCharacter, now, dt, ballPos, ballVel, path)
		ask = ReceiveContact.firstAsk(ask, states[character].rcNudge)
	end
	BallRenderer:SetContactNudge(ask)
end

-- T-168.3: draws every live character's run smear after the simulation step (PreRender), so the strokes sit on the
-- rig as this frame shows it. A character's Beams are built on its first smear frame (RunSmearView, pooled); a
-- frame with no smear only disables what was shown.
local function drawSmears()
	local p: RunSmear.Params? = nil
	for _, st in states do
		local view = st.smearView
		if st.smearKind ~= "none" and not view and st.root.Parent then
			view = RunSmearView.new(st.character, st.root)
			st.smearView = view
		end
		if view and (st.smearKind ~= "none" or view.shown > 0) then
			p = p or RunSmear.params()
			RunSmearView.draw(view, st.smearKind, st.smearSide, p :: RunSmear.Params)
		end
	end
end

-- The rig of a toucher (a player's character, or a practice bot's rig: negative UserId, attribute NetBotId).
local function characterFor(userId: number): Model?
	if userId < 0 then
		local bots = Workspace:FindFirstChild("NetBots")
		for _, rig in if bots then bots:GetChildren() else {} do
			if rig:IsA("Model") and rig:GetAttribute("NetBotId") == userId then
				return rig
			end
		end
		return nil
	end
	local toucher = Players:GetPlayerByUserId(userId)
	return toucher and toucher.Character
end

local function liveState(userId: number): CharState?
	local character = characterFor(userId)
	return character and getState(character)
end

-- A live touch broadcast: other players' / bots' contact one-shots (ours already played from PoseEvent).
local function onTrajectory(payload: Types.BallTrajectoryPayload?)
	if not payload then
		return
	end
	-- T-212 part A: the split step on the opponent's contact (every drawn character, ours included)
	local drawnList: { CharState } = {}
	for _, st in states do
		table.insert(drawnList, st)
	end
	splitOnContact({ kind = payload.kind, p0 = payload.p0, v0 = payload.v0, t0 = payload.t0 }, drawnList)
	if payload.toucher == nil then
		return
	end
	local character = player.Character
	local touch: AnimSource.TouchPayload = {
		kind = payload.kind,
		toucher = payload.toucher,
		requestTime = payload.requestTime,
		serverResolved = payload.serverResolved,
		serve = payload.serve,
		v0 = payload.v0,
		spike = payload.spike,
	}
	-- R-201: the server's incoming speed: the last frame's drawn path (the old one) at the server's contact time
	local incoming = ReceiveRecoil.incomingSpeed(lastTraj, payload.t0)
	playTouch(touch, liveState, player.UserId, character and getState(character), incoming)
end
-- AnimSource:live-end

-- Replay rigs (T-087 spec 1) ------------------------------------------------------------------------------------------

type ReplayRig = {
	st: CharState,
	source: AnimSource.ReplaySource,
	model: Model,
	humanoid: Humanoid,
	root: BasePart,
}
-- T-087 step 3 (A-063): the CharState fields a replay checkpoint copies (AnimCheckpoint). Every CharState field is in
-- one of the two lists (tests/AnimCheckpoint.spec.luau lints it against the type). holdMemo (T-139) is a cache keyed by
-- pose identity: a restored state simply misses it once, so it is shared, not copied.
-- AnimCheckpoint:fields-begin
-- R-191: floorChain is built from the joints once per rig and only read, so it is shared like them.
-- shared (instance refs / the source, never copied): character humanoid root source joints readyConn holdMemo smearView floorChain animator
local CHECKPOINT_FIELDS = {
	"written",
	"drawn", -- T-211 part A: CFrames by joint, set in place each frame (copied)
	"animBase",
	"holdName",
	"splitT0", -- T-212 part A: a number
	"hold",
	"holdFrom",
	"holdSwitch",
	"holdK",
	"holdTarget",
	"holdBlend",
	"output",
	"baseOutput", -- T-268 B1: a Layer replaced (never mutated) each frame
	"oneShot",
	"additive",
	"edge",
	"approach",
	"chargeStart",
	"lookPitch",
	"lookYaw",
	"holdStart",
	"breathCycle",
	"diveShot",
	"diveShotFor",
	"shufflePhase",
	"shuffleW",
	"shuffleForward",
	"shuffleRight",
	"shuffleFeet",
	"shuffleYaw",
	"thigh",
	"shin",
	"breathPhase",
	"breathAmp",
	"flightStart",
	"flightAmp",
	"wasAirborne",
	"flightPhase",
	"groundY",
	"takeoffY",
	"takeoffRun", -- T-241
	"takeoffBonus", -- T-253 part B
	"takeoffFlat", -- T-253 part B: a number or nil, copied by value
	"airVy", -- T-181 part 2: a number, copied by value
	"lastBlockPressAt",
	"stopEase", -- R-227: a boolean, copied by value
	"approachEase", -- T-211 part A: a boolean
	"lastSpikeAt",
	"landWait", -- T-268 B3: swing aliases oneShot (one memo per capture keeps it the same table)
	"reachW",
	"reachMode",
	"reachBall",
	"reachHit",
	"reachSolve",
	"rc", -- T-202 part 2a: the receive-contact prediction state (mutated in place by ReceiveContact.frame: copied)
	"rcTarget",
	"rcN", -- T-208 item 2: a Vector3 (immutable)
	"rcTc",
	"rcReal", -- T-202 item 7
	"rcNudge",
	"rcBody", -- T-202 part 2b: the body layer's inputs (base / shift set in place: copied)
	"rcHip", -- T-208 part A step 1: a Vector3 (immutable)
	"rcK", -- A-217 item 3: a number, a Vector3 and a table replaced (never mutated) each frame
	"rcRoot",
	"rcApplied",
	"rcLegs", -- A-219 (2): poses replaced (never mutated) each frame
	"rcLayered",
	"rcFeet", -- T-208 part A step 2: backAt / base set in place (copied); fw is never mutated
	"rcCommit", -- A-214 item 1: numbers
	"rcLand",
	"rcTiltOut",
	"rcHigh", -- T-213 part A: replaced whole each frame (never mutated)
	"setDrive", -- T-210 part A: replaced whole on every change (never mutated)
	"blockOver", -- T-210 part A
	"blockPress",
	"blockTc",
	"blockTouched",
	"diveRc", -- T-202 part 2c item 10: mutated in place by ReceiveContact.diveFrame (copied)
	"diveSolve",
	"runPhase",
	"runParams",
	"runAmp",
	"chargeFade", -- A-247: true / nil
	"heldLand", -- A-251: a number / nil
	"runLeg",
	"runScale",
	"smearKind",
	"smearSide",
	"smearArmed",
	"pressAck", -- T-187 item 4: replaced whole, never mutated (live only; nil in a replay)
	"bot", -- T-202 part 2c item 12: a number, set by the live step loop (nil in a replay)
}
-- AnimCheckpoint:fields-end

type RigSnap = { st: { [string]: any }, joints: { [string]: CFrame }, k: number }
type ReplaySnap = { [number]: RigSnap }
type Replay = {
	index: AnimSource.Index,
	rigs: { [number]: ReplayRig },
	ballAt: (k: number) -> Vector3?,
	pathAt: ((k: number) -> Trajectory.Trajectory?)?, -- T-202 part 2c: the path the replay ball is drawn along on frame k
	driver: AnimCheckpoint.Driver<ReplaySnap>,
}
local replay: Replay? = nil
local REPLAY_FIRST_DT = 1 / 60 -- dt of a track's first frame (no previous frame)

local function replayState(userId: number): CharState?
	local r = replay
	local i = r and r.index.actorOf[userId]
	local rig = r and i and r.rigs[i]
	return rig and rig.st
end

-- Fresh animator state on every rig, joints back to the template pose (the state before frame 1).
local function resetReplayRigs(r: Replay)
	for _, rig in r.rigs do
		for _, joint in rig.st.joints do
			if joint.Parent then
				joint.Transform = CFrame.identity
			end
		end
		rig.source:seek(1)
		rig.st = newState(rig.model, rig.humanoid, rig.root, rig.source)
	end
end

-- Pose caches that are never mutated in place: shared by reference in checkpoints instead of copied.
local function checkpointShared(): { [any]: any }
	local list: { any } = {}
	for _, pose in POSES do
		table.insert(list, pose)
	end
	for _, pose in MIRRORED do
		table.insert(list, pose)
	end
	for _, layer in DIVE_READY do
		table.insert(list, layer)
		table.insert(list, layer.pose)
	end
	return AnimCheckpoint.sharedMemo(list)
end

local function captureReplay(r: Replay): ReplaySnap
	local shared = checkpointShared()
	local snap: ReplaySnap = {}
	for i, rig in r.rigs do
		local joints: { [string]: CFrame } = {}
		for name, joint in rig.st.joints do
			if joint.Parent then
				joints[name] = joint.Transform
			end
		end
		snap[i] = {
			st = AnimCheckpoint.capture(rig.st :: any, CHECKPOINT_FIELDS, shared),
			joints = joints,
			k = rig.source.k,
		}
	end
	return snap
end

local function applyReplay(r: Replay, snap: ReplaySnap)
	local shared = checkpointShared()
	for i, rig in r.rigs do
		local s = snap[i]
		if s then
			AnimCheckpoint.apply(rig.st :: any, s.st, CHECKPOINT_FIELDS, shared)
			for name, joint in rig.st.joints do
				if joint.Parent then
					joint.Transform = s.joints[name] or CFrame.identity
				end
			end
			rig.source:seek(s.k)
		end
	end
end

-- One recorded frame: the touches fired on it (as the live path receives them before PreSimulation), then every rig
-- present on it through the remote-character path at the frame's gameT. A frame where gameT stands still (a
-- Stillpoint freeze) advances nothing: the joints hold, as live.
local function replayFrame(r: Replay, k: number)
	local track = r.index.track
	local f = track.frames[k]
	if not f then
		return
	end
	local prev = track.frames[k - 1]
	local dt = if prev then f.gameT - prev.gameT else REPLAY_FIRST_DT
	for _, rig in r.rigs do
		rig.source:seek(k)
	end
	-- T-198: the replay ball's speed over the frame before this one: the fallback when a touch has no recorded incoming
	-- path (R-201: AnimSource.index sets `incoming` from the previous recorded path at the touch's t0)
	local incoming: number? = nil
	local before2 = track.frames[k - 2]
	if prev and before2 and prev.gameT - before2.gameT > 1e-6 then
		local a, b = r.ballAt(k - 2), r.ballAt(k - 1)
		incoming = if a and b then (b - a).Magnitude / (prev.gameT - before2.gameT) else nil
	end
	local touches = r.index.touchesAt[k] or ({} :: { AnimSource.TouchPayload })
	if #touches > 0 then
		local rigStates: { CharState } = {}
		for _, rig in r.rigs do
			table.insert(rigStates, rig.st)
		end
		for _, p in touches do
			splitOnContact({ kind = p.kind, p0 = p.p0, v0 = p.v0, t0 = p.t0 }, rigStates) -- T-212 part A, as live
			playTouch(p, replayState, nil, nil, p.incoming or incoming)
		end
	end
	if dt <= 1e-6 then
		return
	end
	local ball = r.ballAt(k)
	local before = if prev then r.ballAt(k - 1) else nil
	local ballVel = if ball and before then (ball - before) / dt else nil -- T-161
	-- T-202 part 2c (replay path): the receive-contact layer on the recorded path, every rig as a remote human (no
	-- armed / bot box entry: closest approach; dives at the dive box's entry, mult 1)
	local traj = if r.pathAt then r.pathAt(k) else nil
	local path: DrawnPath? = if traj then { traj = traj, t = f.gameT } else nil
	for i, rig in r.rigs do
		if track:sample(i, k) then
			stepCharacter(rig.st, false, f.gameT, dt, ball, ballVel, path)
		end
	end
end

-- Starts animating replay rigs: `models[i]` = the rig of actor i of the indexed track (R15 rigs only; others keep their
-- template pose), `ballAt(k)` = the replay ball on frame k (head look-at), nil when hidden; `pathAt(k)` (T-202 part 2c)
-- = the recorded path that ball is drawn along on frame k (ReplayView.drawnPath), nil = none (no receive-contact layer).
function BodyAnimator:ReplayBegin(
	index: AnimSource.Index,
	models: { [number]: Model },
	ballAt: (k: number) -> Vector3?,
	pathAt: ((k: number) -> Trajectory.Trajectory?)?
)
	local rigs: { [number]: ReplayRig } = {}
	for i, model in models do
		local humanoid, root = rigOf(model)
		if humanoid and root then
			local source = AnimSource.replay(index, i, humanoid.HipHeight)
			rigs[i] = {
				st = newState(model, humanoid, root, source),
				source = source,
				model = model,
				humanoid = humanoid,
				root = root,
			}
		end
	end
	local r: Replay
	local track = index.track
	local hooks: AnimCheckpoint.Hooks<ReplaySnap> = {
		frames = #track.frames,
		step = function(k: number)
			replayFrame(r, k)
		end,
		reset = function()
			resetReplayRigs(r)
		end,
		capture = function(): ReplaySnap
			return captureReplay(r)
		end,
		apply = function(snap: ReplaySnap)
			applyReplay(r, snap)
		end,
		prerollStart = function(k: number): number
			return AnimSource.prerollStart(track, k, Config.Replay.AnimPreroll)
		end,
	}
	r = {
		index = index,
		rigs = rigs,
		ballAt = ballAt,
		pathAt = pathAt,
		driver = AnimCheckpoint.driver(hooks, Config.Replay.AnimCheckpointEvery),
	}
	replay = r
end

-- Poses the replay rigs for frame k (T-087 step 3, AnimCheckpoint.show): forward play steps on; a seek restores the
-- nearest checkpoint <= k and steps the rest (exact = continuous play); before the warm-up reaches k, the old
-- pre-roll re-simulation (Config.Replay.AnimPreroll), re-shown exactly once the warm-up covers it.
function BodyAnimator:ReplayShow(k: number)
	local r = replay
	if not r or not r.index.track.frames[k] then
		return
	end
	AnimCheckpoint.show(r.driver, k)
end

-- The replay track grew (T-087 buffered start: frames still arriving while it plays): the checkpoints cover the new
-- frames too (AnimCheckpoint.extend; the stored ones stay exact).
function BodyAnimator:ReplayExtend()
	local r = replay
	if r then
		AnimCheckpoint.extend(r.driver, #r.index.track.frames)
	end
end

-- Fills replay checkpoints for up to Config.Replay.AnimWarmBudget s of real time (call once per render frame, after
-- ReplayShow). `full` = until every checkpoint exists (Studio harness). Returns true when the warm-up is done.
function BodyAnimator:ReplayWarm(full: boolean?): boolean
	local r = replay
	if not r then
		return true
	end
	local deadline = os.clock() + Config.Replay.AnimWarmBudget -- CPU budget (real time within this frame)
	return AnimCheckpoint.warm(r.driver, function(): boolean
		return full == true or os.clock() < deadline
	end)
end

-- Studio harness: checkpoint counts (stored, warm done, frames stepped so far, the shown frame is exact).
function BodyAnimator:ReplayAnimStats(): { [string]: any }?
	local r = replay
	if not r then
		return nil
	end
	local d = r.driver
	return {
		points = d.count,
		warmDone = d.warmDone,
		steps = d.steps,
		canonical = d.canonical,
		shown = d.shown,
	}
end

function BodyAnimator:ReplayEnd()
	replay = nil
end

-- Studio harness: the joint Transforms of replay actor i as last written (pose determinism row).
function BodyAnimator:ReplayJoints(i: number): { [string]: CFrame }?
	local r = replay
	local rig = r and r.rigs[i]
	if not rig then
		return nil
	end
	local out: { [string]: CFrame } = {}
	for name, joint in rig.st.joints do
		out[name] = joint.Transform
	end
	return out
end

-- T-111 part 2b: hold the local character in `name` (a Config.Anim.Poses name, or "SpikeCharge" = the full cocking
-- blend) while the hitbox editor shows a box; nil returns to the normal hold. "DiveContact" adds the dive's HipHeight
-- lift (the editor lowers the anchored root by the same amount). Returns the pose now held.
function BodyAnimator:SetEditorPose(name: string?): string?
	editorPose = if name ~= nil and (name == "SpikeCharge" or POSES[name] ~= nil) then name else nil
	return editorPose
end

function BodyAnimator:GetEditorPose(): string?
	return editorPose
end

function BodyAnimator:Init() end

-- AnimSource:live-begin (live hooks: the local player's PoseEvent / Jumping, the live broadcast)
function BodyAnimator:Start()
	-- R-035: the server refused our serve toss: the toss pose ends on the next step (PoseMath.tossRefusedExit).
	ActionController.TossRefused:Connect(function()
		ownTossRefused = true
	end)
	ActionController.PoseEvent:Connect(function(name: string, incoming: number?)
		if name == "ServeToss" or name == "JumpServeToss" then
			ownTossRefused = false -- a new toss: an older refusal is not about it
		end
		local character = player.Character
		local st = character and getState(character)
		-- R-201: our receive's incoming speed: ActionController's at the prediction's contact, else the drawn path now;
		-- one number for the recoil and the hold (T-188 part C)
		local ownIncoming = if name == "Receive"
			then incoming or ReceiveRecoil.incomingSpeed(lastTraj, GameClock.now())
			else nil
		if st then
			-- T-188 part C: our receive / set holds by our own graded press (TouchReport, fired just before this)
			local press = ownPress
			ownPress = nil
			local frames = nil
			if press and press.kind == (if name == "BackSet" then "Set" else name) then
				local tier = FeedbackMath.impactTier(
					press.kind,
					if press.kind == "Receive" then ownIncoming or 0 else press.speed,
					press.grade,
					true,
					0
				)
				frames = if tier then tier.holdFrames else nil
			end
			if name == "BlockPress" then
				-- T-210 part A: our block touch over the held press (the outcome is the server's: a stuff's give here)
				name = blockTouchShot(st, false)
			end
			-- T-202 part 2c item 6: our armed receive's pre-started shot keeps its clock; anything else starts here
			if not (name == "Receive" and keepReceive(st, frames)) then
				startOneShot(st, name, nil, name == "Spike", frames) -- T-162: our swing holds only once its touch is sent
			end
			if name == "Receive" then
				setRecoil(st, ownIncoming) -- R-201
			end
		end
		if name == "Spike" and spikeSendProbe then
			-- T-187 Studio row: the armed probe sends this release's "touch" on the release frame (fireSpike's order)
			spikeSendProbe = false
			ActionController.SpikeContact:Fire(0)
		end
	end)
	if isStudio then
		-- T-187 item 5 Studio row: NetDebugClient.SpikeSendProbe:Fire() makes our next spike release act as a touch sent
		-- on its release frame (no ball needed); the character's NetAnimSpikeSendAt / NetAnimSpikeHoldAt attributes give
		-- the send and the hand's contact frame (the hit-stop write) on the animation clock.
		local folder = ReplicatedStorage:FindFirstChild("NetDebugClient") or Instance.new("Folder")
		folder.Name = "NetDebugClient"
		folder.Parent = ReplicatedStorage
		local probe = Instance.new("BindableEvent")
		probe.Name = "SpikeSendProbe"
		probe.Event:Connect(function()
			spikeSendProbe = true
		end)
		probe.Parent = folder
	end
	-- T-162: our spike's touch was sent (at once, or later from the buffer): arm the swing's hit-stop at the hand's
	-- contact, or now if the swing is already past it. A swing that already ended (or landed) has nothing to hold.
	-- T-187 item 5: and the swing's clock jumps to `contact - Anim.SpikeContactLead`, so the hand is on the ball on the
	-- next frame instead of ~5 frames after the thump and the kick.
	-- T-187 item 4: a committed touch press (fired or armed): the micro-pose starts on this frame's step.
	ActionController.PressAck:Connect(function(kind: string)
		local character = player.Character
		local st = character and getState(character)
		if st then
			st.pressAck = { kind = kind, at = st.source:now() }
		end
	end)
	-- T-188 part C: our graded press. A spike's hold (armed by SpikeContact just before) takes its power x grade; a
	-- receive / set press is kept for the PoseEvent that starts its shot right after.
	ActionController.TouchReport:Connect(function(report: ActionController.TouchReport)
		if report.outcome ~= "request" then
			return
		end
		local character = player.Character
		local st = character and getState(character)
		if not st then
			return
		end
		if report.kind == "Spike" then
			local shot = st.oneShot
			if shot and shot.name == "Spike" and shot.stop then
				-- R-221: the real launch speed (Tune + Ball.TimeScale), as TouchMath.spikeVelocity sends it: the tiers are
				-- real speeds
				local speed = BallSim.ballSpeed(TouchMath.spikeSpeed(report.charge)) * report.power
				local tier = FeedbackMath.impactTier("Spike", speed, report.grade, true, 0)
				if tier then
					shot.stop = HitStop.resize(shot.stop, tier.holdFrames)
				end
			end
		elseif report.kind == "Receive" or report.kind == "Set" then
			local speed = Config.Set.MinSpeed + (Config.Set.MaxSpeed - Config.Set.MinSpeed) * report.charge
			ownPress = {
				kind = report.kind :: string,
				grade = report.grade :: string?,
				speed = speed * report.power,
			}
		end
	end)
	ActionController.SpikeContact:Connect(function()
		local character = player.Character
		local st = character and getState(character)
		local shot = st and st.oneShot
		if st and shot and shot.name == "Spike" and shot.stop == nil then
			-- T-187 item 5: the swing jumps ahead so the hand meets the ball one frame after the send (never backwards).
			local k = clockRate(shot)
			local now = st.source:now()
			local shown, at = HitStop.contactShift(
				(now - shot.start) * k,
				HitStop.contactAt(shot.def, fastSpeeds(shot.def)),
				k,
				Tune.get("Anim.SpikeContactLead")
			)
			shot.start = now - shown / k
			shot.stop = newStop(shot, at)
			if isStudio then
				st.character:SetAttribute("NetAnimSpikeSendAt", now) -- T-187 Studio row
			end
		end
	end)
	Net.BallTrajectory().OnClientEvent:Connect(onTrajectory)
	RunService.PreSimulation:Connect(PerfProbe.wrap("BodyAnimator.step", step))
	RunService.PreRender:Connect(PerfProbe.wrap("BodyAnimator.smear", drawSmears)) -- T-168.3
	-- R-027: the local take-off one-shot starts on the Jumping state (the release frame), not 2-3 frames later when
	-- FloorMaterial reads Air and the root is rising past LAUNCH_VY. Remote players keep the airborne-edge path.
	-- R-200: one Jumping hook at a time; the old character's is dropped on respawn / CharacterRemoving, so a character
	-- that is only parented to nil isn't kept alive by it.
	local hookConn: RBXScriptConnection? = nil
	local function unhook()
		if hookConn then
			hookConn:Disconnect()
			hookConn = nil
		end
	end
	local function hookCharacter(character: Model)
		unhook()
		local humanoid = character:WaitForChild("Humanoid", 10)
		if not humanoid or not humanoid:IsA("Humanoid") or player.Character ~= character then
			return
		end
		unhook()
		hookConn = humanoid.StateChanged:Connect(function(_, new: Enum.HumanoidStateType)
			if new ~= Enum.HumanoidStateType.Jumping or player.Character ~= character then
				return
			end
			local st = getState(character)
			if not st or st.humanoid.Health <= 0 then
				return
			end
			-- R-031: a Jumping on the floor before PreSimulation has processed this touchdown settles the landing here
			-- (no Landing one-shot, no stale jumpShot), so the take-off starts on the release frame.
			local takeoff, landedFirst =
				PoseMath.jumpEdgeEvent(st.edge, st.source:airborne(), st.source:now())
			if landedFirst then
				-- R-016: not the last jump's approach flag; the animator never saw this charge's JumpCharge hold
				st.approach = PoseMath.approachFlag( -- T-211 part A (S1 c)
					st.root.AssemblyLinearVelocity,
					st.root.CFrame.LookVector,
					ANIM.ApproachSpeed
				)
			end
			if takeoff then
				startTakeoff(st, true)
			end
		end)
	end
	player.CharacterAdded:Connect(hookCharacter)
	player.CharacterRemoving:Connect(unhook)
	if player.Character then
		task.spawn(hookCharacter, player.Character)
	end
end
-- AnimSource:live-end

return BodyAnimator
