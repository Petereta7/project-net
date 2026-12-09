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
--     the ground charges 0 -> 1 over Config.Jump.ChargeTime, then (T-253 part B) drains over Jump.DrainTime
--     (JumpMath.chargeAt); reaching empty while held cancels the hold (no jump, no stamina, a fresh press needed). On
--     release the apex target is JumpMath.heightFor(charge, press speed): MinHeight + the charge bonus (13 flat from
--     Jump.FullZone up) + the root's flat speed at the press / Jump.RunBonusDivisor; short of stamina the bonus is
--     capped (Stamina.jumpSpend). The state is enabled for this one jump, and the Humanoid is put into Jumping. While
--     charging the move speed cap is x JumpMath.chargeSlow. A press inside Jump.Lockout of the last real jump's release
--     does nothing (InputLogic.jumpPress; a cancelled hold doesn't lock).
--   * Jump float (T-036): JumpHeight is JumpMath.launchHeight of that target, so the apex stays at the target while a
--     VectorForce on the root cancels Jump.FloatGravityCut (T-241: Jump.RunFloatGravityCut on a running jump) of gravity whenever |vy| < floatWindow() (T-038: from Jump.FloatTime). Only for our
--     own charged jump: armed on release, disarmed when the Humanoid leaves Jumping / Freefall (landed, died, ...) or a
--     dive starts. Falls you did not jump into never float.
--   * Recharge (held, on the ground): WalkSpeed 0, no jump, any jump charge is cancelled.
--   * Dive (T-024, GDD 3.8): Q on the ground (or up to Dive.LandBuffer before landing: it dives on touchdown), not
--     recharging, not already diving, and the predicted stamina (R-040: the last payload stepped from its game time by
--     Stamina.predict) covers DiveMath.cost (else nothing happens, log
--     "[NET] Dive blocked ..."). Direction (T-220) = the held move keys (DiveMath.keyDirection on the camera's flat look:
--     W + A dives exactly diagonal, A + D the newer press; ignored under the test input lock), else MoveDirection, else
--     facing (DiveMath.direction). Only the dive: walking with A + D held still stands still (Roblox's control module
--     sums the keys). A dive queued in the air reads the keys at its real start. The character turns to it
--     (AutoRotate off). A LinearVelocity (plane X/Z, world, no force limit) on the root drives the lunge at
--     DiveMath.lungeStepSpeed for Dive.Duration (R-190: each frame's average speed, so Dive.Distance in total at any frame
--     rate, ease-out), then the horizontal velocity is zeroed
--     and Dive.Recovery follows: WalkSpeed 0, no jump, no sprint. HipHeight x Anim.DiveHipHeightScale for the whole dive
--     (placeholder "low to the floor"; the pose itself is ActionController's). Net.ActionState carries `diveAt` (server
--     time of the start) once; ActionController:StartDive arms the dive box. R-040: if the server refuses it
--     (Net.ActionRejected for that diveAt) the lunge stops and the dive ends at once (same exit as a normal end) and
--     ActionController:CancelDive drops the dive box.
--   * Facing (T-028): with Config.Camera.FaceCamera, AutoRotate is off and every frame (RenderStep "NetFaceCamera",
--     right after the camera) the root turns to the camera's flat look (CameraController:GetLook), like shift lock.
--     The dive owns the facing while it runs and hands it back at the end (AutoRotate = not FaceCamera).
--     T-039: only while ClientSettings "ShiftLock" is on; with it off AutoRotate is on (the character faces its move
--     direction, like Roblox's default). Toggling re-applies AutoRotate at once (not during a dive).
--     R-043: Net.FaceRequest { look } (server, practice serve spot) turns the root and the camera yaw to `look`.
--   * Body pose (T-044): GetNetPose() names the hold pose the local character is in (PoseMath.NetPoses) and its
--     charge; BodyAnimator draws it at once and every ActionState carries { pose, poseCharge } so the server can set the
--     character attributes NetPose / NetPoseCharge for everyone else. A change alone (new pose, or the charge moved by
--     Anim.NetChargeStep) is sent at most every Anim.NetSendInterval.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local Court = require(ReplicatedStorage.Shared.Court)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local DiveMath = require(ReplicatedStorage.Shared.DiveMath)
local InputLogic = require(ReplicatedStorage.Shared.InputLogic)
local JumpMath = require(ReplicatedStorage.Shared.JumpMath)
local Net = require(ReplicatedStorage.Shared.Net)
local PracticeMath = require(ReplicatedStorage.Shared.PracticeMath)
local Stamina = require(ReplicatedStorage.Shared.Stamina)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local Zone = require(ReplicatedStorage.Shared.Zone)
local ActionController = require(script.Parent.ActionController)
local CameraController = require(script.Parent.CameraController)
local InputController = require(script.Parent.InputController)
local ClientSettings = require(script.Parent.Parent.ClientSettings)

local CharacterController = {}

local player = Players.LocalPlayer
local actionRemote: RemoteEvent
local humanoid: Humanoid? = nil

local serverStamina = Config.Stamina.Max
-- R-040: stamina predicted between PlayerState payloads (Stamina.predict, stepped every Heartbeat from the state last
-- sent to the server): the dive's canAfford and the HUD bar use it, so a sprint's drain during the trip is counted.
local predictedStamina = Config.Stamina.Max
local predictedAt = 0 -- game time (GameClock.now) of predictedStamina; a payload re-bases it to the payload's `at`
local lastSpendAt = -math.huge -- game time of our last known spend (sprint frame, dive, jump release)
-- R-149: the last finite lastSpendAt a PlayerState payload reported (a refused dive never drops below it)
local serverLastSpendAt = -math.huge
-- R-037: the server's Zone end (game time, nil = inactive), judged per use (Zone.activeAt at GameClock.now()).
local serverZoneUntil: number? = nil
local function serverZoneActive(): boolean
	return Zone.activeAt(serverZoneUntil, GameClock.now())
end
local sprintLocked = false
local sentSprinting = false
local sentRecharging = false
local sentStance = false
local deathHandled = false -- R-217: this character's death was handled (InputLogic.deathDrop); reset in onCharacter
local sentBlocking = false
local sentPose = "None"
local sentPoseCharge = 0
local lastPoseSend = 0

local charging = false
local chargeStart = 0
-- T-072 (e): Jump went down when no charge could start (air, dive, Recharge, our take-off frames) and is still held:
-- the charge starts the first frame one may (InputLogic.jumpResumes).
local jumpPending = false
-- T-072 (f): GameClock.localNow of our last jump release and whether the character has been airborne since (the take-off frames
-- are InputLogic.insideOwnTakeoff: no second ground charge, a Dive press there is an air press).
local jumpReleasedAt: number? = nil
local jumpBeenAirborne = false
-- T-253 part B: the root's flat speed when the charge started (the press; read before the first slowed frame), the last
-- real jump's release (GameClock.localNow, the Jump.Lockout clock; a cancelled hold never sets it) and its speed bonus
-- (studs: the float's cut, JumpMath.floatForBonus).
local pressSpeed = 0
local lastJumpAt: number? = nil
local lastJumpSpeedBonus = 0

local diveQueuedUntil = 0 -- GameClock.localNow: Q pressed in the air dives on touchdown until then
local diveStartClock: number? = nil -- GameClock.localNow of the running dive's start
local diveDir = Vector3.xAxis
local diveSide = 0 -- T-128: the court side (+1 / -1) the dive started on; its lunge stops at the net wall
local lastFrameDt = 1 / 60 -- R-190: the last Heartbeat's length (clamped), the estimate of the next frame's; set in update
local diveSavedHipHeight = 0
local diveLungeEnded = false
local diveVelocity: LinearVelocity? = nil
local diveClaimedAt: number? = nil -- R-040: the diveAt we sent for the running dive (matched by Net.ActionRejected)
-- T-253 part C: the start (GameClock.now) of our last dive the server hasn't refused: DiveMath.lockedOut gates a new
-- press. Kept across respawn / DropAll like the server's diveAt; a refusal of that dive gives it back (prevDiveAt).
local lastDiveAt: number? = nil
local prevDiveAt: number? = nil
local diveSpendBefore = -math.huge -- R-134: lastSpendAt before the running dive (a refusal gives it back)

-- T-036 jump float
local floatArmed = false -- airborne from our own charged jump
local lastJumpRunning = false -- T-061: was the last take-off a running jump (playtest readout)
local floatLaunched = false -- R-012: a step after release saw vy > JumpMath.LAUNCH_VY (the jump really left the ground)
local floatForce: VectorForce? = nil
local launchHeight = 0 -- R-025: the JumpHeight handed to the Humanoid at release
local launchY0 = 0 -- R-025: root Y at release (standing on the floor)

-- T-039: the character faces the camera only with FaceCamera and shift lock on.
local function facesCamera(): boolean
	return Config.Camera.FaceCamera and ClientSettings.get("ShiftLock") == true
end

local function isGrounded(h: Humanoid): boolean
	return h.FloorMaterial ~= Enum.Material.Air
end

-- T-072: on the floor but inside our own released jump (before FloorMaterial = Air)?
local function insideTakeoff(h: Humanoid): boolean
	return InputLogic.insideOwnTakeoff(
		jumpReleasedAt,
		jumpBeenAirborne,
		not isGrounded(h),
		GameClock.localNow(),
		Tune.get("Spike.TakeoffGrace")
	)
end

local getNetPose: () -> (string, number) -- defined below (needs the dive / charge state)
local predictStamina: () -> number -- R-040, defined below

local function send(
	sprinting: boolean,
	recharging: boolean,
	stance: boolean,
	jumpCharge: number?,
	diveAt: number?,
	dir: Vector3?,
	jumpPressSpeed: number? -- T-253 part B: with jumpCharge, the press speed (others' drawn float)
)
	predictStamina() -- R-040: step the prediction with the state sent until now, before it changes
	sentSprinting = sprinting
	CameraController:SetSprinting(sprinting) -- T-255 part C: the sprint FOV follows what we tell the server
	sentRecharging = recharging
	sentStance = stance
	sentBlocking = ActionController:IsBlockHeld()
	local pose, poseCharge = getNetPose()
	local step = Config.Anim.NetChargeStep
	sentPose = pose
	sentPoseCharge = math.round(poseCharge / step) * step
	lastPoseSend = GameClock.localNow()
	local payload: Types.ActionStatePayload = {
		sprinting = sprinting,
		recharging = recharging,
		bumpStance = stance,
		blocking = sentBlocking,
		jumpCharge = jumpCharge,
		jumpPressSpeed = jumpPressSpeed,
		diveAt = diveAt,
		diveDir = dir,
		pose = sentPose,
		poseCharge = sentPoseCharge,
	}
	actionRemote:FireServer(payload)
end

-- T-253 part B: the held charge now (fill, then the drain; JumpMath.chargeAt) and whether the hold is cancelled (drained
-- to empty). No stamina cap on the charge any more (was T-012's affordable charge): short of stamina the jump still
-- happens with its bonus capped (releaseJump, Stamina.jumpSpend).
local function chargeNow(): (number, boolean)
	return JumpMath.chargeAt(
		GameClock.localNow() - chargeStart,
		Tune.get("Jump.ChargeTime"),
		Config.Jump.FullHold,
		Tune.get("Jump.DrainTime")
	)
end

local function currentCharge(): number
	local charge = chargeNow()
	return charge
end

-- T-253 part B: start a charge at this press (or a held Space's resume): the press speed is read now, before the
-- slowdown's first frame.
local function startCharge(h: Humanoid?)
	charging = true
	chargeStart = GameClock.localNow()
	local root = h and h.RootPart
	local v = if root then root.AssemblyLinearVelocity else Vector3.zero
	pressSpeed = Vector3.new(v.X, 0, v.Z).Magnitude
end

-- T-253 part B: the Jump keys JumpMath.heightFor reads (the heights live-tuned).
local function jumpKeys(): JumpMath.Jump253
	return {
		MinHeight = Tune.get("Jump.MinHeight"),
		MaxHeight = Tune.get("Jump.MaxHeight"),
		RunMaxHeight = Tune.get("Jump.RunMaxHeight"),
		MeterBonus = Config.Jump.MeterBonus,
		FullZone = Config.Jump.FullZone,
		RunBonusDivisor = Tune.get("Jump.RunBonusDivisor"),
	}
end

-- T-241 / T-253 part B: the float cut of our last jump, interpolated by its speed bonus (JumpMath.floatForBonus through
-- T-241's knots: Jump.FloatGravityCut at bonus 0, Jump.RunFloatGravityCut at RunMaxHeight - MaxHeight). Read at use time.
local function floatCut(): number
	local _, c = JumpMath.floatForBonus(
		lastJumpSpeedBonus,
		Tune.get("Jump.FloatTime"),
		Workspace.Gravity,
		Tune.get("Jump.FloatGravityCut"),
		Tune.get("Jump.RunFloatGravityCut"),
		Tune.get("Jump.RunMaxHeight") - Tune.get("Jump.MaxHeight")
	)
	return c
end

-- T-038: the float speed window (studs/s) from the tuned float time and strength, read at use time.
local function floatWindow(): number
	return JumpMath.windowFromTime(Tune.get("Jump.FloatTime"), Workspace.Gravity, floatCut())
end

local function releaseJump()
	local h = humanoid
	if not charging or not h or h.Health <= 0 then -- R-217: no jump from a dead humanoid
		charging = false
		return
	end
	charging = false
	-- T-255 part C (1e): V pressed during the charge no longer starts Recharge (the charge carries on), so only a
	-- Recharge already in effect (sent) blocks the take-off; was: V held at the release.
	if not isGrounded(h) or sentRecharging then
		return
	end
	local charge, cancelled = chargeNow()
	if cancelled then
		return -- T-253 part B: drained to empty between frames: no jump (update's cancel would have ended the hold)
	end
	send(sentSprinting, sentRecharging, sentStance, charge, nil, nil, pressSpeed) -- T-253 part B: + the press speed
	-- R-040: the jump's cost (the server pays it at take-off, x Zone) and no regen until after it. T-253 part B: 9 + the
	-- charge bonus; short of it, all of it and the bonus capped (the server's Stamina.spendForJumpBonus, same rule).
	local jumpMult = if serverZoneActive() then Config.Zone.StaminaCostMultiplier else 1
	local keys = jumpKeys()
	local bonus =
		JumpMath.chargeBonus(charge, keys.MeterBonus, keys.FullZone, keys.MaxHeight - keys.MinHeight)
	local spent, bonusUsed = Stamina.jumpSpend(
		predictStamina(), -- R-134: the predicted stamina, not the stale payload
		bonus,
		Config.Stamina.JumpBaseCost,
		Config.Stamina.JumpShortBonusCap,
		jumpMult
	)
	predictedStamina = math.max(0, predictStamina() - spent)
	lastSpendAt = GameClock.now()
	h.UseJumpPower = false
	-- T-061: running vs standing now only picks the take-off pose (BodyAnimator); T-253 part B decides it from the
	-- press speed (the slowdown has cut the speed by the release).
	lastJumpRunning = JumpMath.isRunning(pressSpeed, Tune.get("Jump.RunSpeedThreshold"))
	lastJumpSpeedBonus = JumpMath.speedBonus(pressSpeed, keys.RunBonusDivisor) -- the float's cut (floatCut)
	launchHeight = JumpMath.launchHeight(
		JumpMath.heightFor(charge, pressSpeed, keys, bonusUsed),
		Workspace.Gravity,
		floatWindow(),
		floatCut()
	)
	lastJumpAt = GameClock.localNow() -- T-253 part B: the Jump.Lockout clock (a real jump only)
	local root = h.RootPart
	launchY0 = if root then root.Position.Y else 0
	h.JumpHeight = launchHeight
	h:SetStateEnabled(Enum.HumanoidStateType.Jumping, true)
	h:ChangeState(Enum.HumanoidStateType.Jumping)
	floatArmed = true
	floatLaunched = false
	jumpReleasedAt, jumpBeenAirborne = GameClock.localNow(), false -- T-072
	ActionController:OnTakeoff(GameClock.localNow()) -- T-052: LMB held from the ground starts the spike charge at this take-off
end

-- T-036: the VectorForce that cancels part of gravity near the apex (created once per character, off when idle).
local function floatConstraint(root: BasePart): VectorForce
	local existing = floatForce
	if existing and existing.Parent then
		return existing
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = "NetFloatAttachment"
	attachment.Parent = root
	local vf = Instance.new("VectorForce")
	vf.Name = "NetJumpFloat"
	vf.Attachment0 = attachment
	vf.RelativeTo = Enum.ActuatorRelativeTo.World
	vf.ApplyAtCenterOfMass = true
	vf.Force = Vector3.zero
	vf.Enabled = false
	vf.Parent = root
	floatForce = vf
	return vf
end

-- T-036: every PreSimulation step. Float on while our jump is airborne and |vy| is inside the window
-- (R-012: only after the jump has launched). R-015: the force is scaled by the part of this frame vy spends inside
-- the window (JumpMath.floatFraction), so the apex doesn't depend on the frame rate; the step that first sees the
-- launch puts vy on the floated path at its height (T-235 JumpMath.floatedLaunchCorrection: was R-025's
-- launchCorrection cap + R-015's launchFloatFraction catch-up, which left g·c·dt² of apex behind once every jump floats
-- from take-off), so neither the Humanoid's launch-step excess nor the gated launch frame moves the apex.
local function stepFloat(dt: number)
	local h = humanoid
	local root = h and h.RootPart
	if not h or not root then
		return
	end
	local cancel = 0
	local cut = floatCut() -- T-241: the jump's own kind
	if floatArmed and h.Health > 0 and cut > 0 then
		local vy = root.AssemblyLinearVelocity.Y
		local g = Workspace.Gravity
		local w = floatWindow()
		local fraction = 0
		if not floatLaunched then
			-- R-012: no force in the launch frame (still grounded at vy ~ 0); wait for the first rising step.
			if vy > JumpMath.LAUNCH_VY then
				floatLaunched = true
				-- R-025 (A-038) + T-235: own the launch — vy onto the floated path at this height once (trims the
				-- Humanoid's launch-step excess; restores at most the gated launch frame's float, never more).
				local corrected = JumpMath.floatedLaunchCorrection(
					root.Position.Y,
					launchY0,
					vy,
					launchHeight,
					g,
					w,
					cut,
					dt,
					Tune.get("Jump.PhysicsStep") -- A-264: the stepped apex lands on the continuous one
				)
				if corrected ~= vy then
					local v = root.AssemblyLinearVelocity
					root.AssemblyLinearVelocity = Vector3.new(v.X, corrected, v.Z)
					vy = corrected
				end
				fraction = JumpMath.floatFraction(vy, w, g, cut, dt)
			end
		else
			fraction = JumpMath.floatFraction(vy, w, g, cut, dt)
		end
		cancel = JumpMath.floatCancel(cut, fraction)
	end
	local existing = floatForce
	if cancel <= 0 then
		if existing and existing.Enabled then
			existing.Enabled = false
		end
		return
	end
	local vf = floatConstraint(root)
	vf.Force = Vector3.new(0, root.AssemblyMass * Workspace.Gravity * cancel, 0)
	vf.Enabled = true
end

-- T-128: the dive lunge's plane velocity, cut at the net wall (Court.lungeTowardWall): the root (the one part the wall
-- stops, CollisionGroups) covers at most its gap to the wall this frame, so the unlimited-force lunge never drives it
-- into the wall.
local function lungeVelocity(root: BasePart, speed: number, dt: number): Vector2
	local vx, vz = diveDir.X * speed, diveDir.Z * speed
	if diveSide ~= 0 and vx * diveSide < 0 then
		local nearest = Court.nearestRootX(root.CFrame, root.Size, diveSide)
		vx, vz = Court.lungeTowardWall(vx, vz, diveSide, Court.wallGap(nearest, diveSide), dt)
	end
	return Vector2.new(vx, vz)
end

-- T-024: the LinearVelocity that drives the lunge (created once per character, disabled when not lunging).
local function lungeConstraint(root: BasePart): LinearVelocity
	local existing = diveVelocity
	if existing and existing.Parent then
		return existing
	end
	local attachment = Instance.new("Attachment")
	attachment.Name = "NetDiveAttachment"
	attachment.Parent = root
	local lv = Instance.new("LinearVelocity")
	lv.Name = "NetDiveVelocity"
	lv.Attachment0 = attachment
	lv.RelativeTo = Enum.ActuatorRelativeTo.World
	lv.VelocityConstraintMode = Enum.VelocityConstraintMode.Plane
	lv.PrimaryTangentAxis = Vector3.xAxis
	lv.SecondaryTangentAxis = Vector3.zAxis
	lv.ForceLimitsEnabled = false
	lv.Enabled = false
	lv.Parent = root
	diveVelocity = lv
	return lv
end

local function diving(): boolean
	return diveStartClock ~= nil
end

-- R-040: step the predicted stamina to now from the state we last sent (sprint drain x Zone cost, Recharge, or regen
-- after our last spend + RegenDelay). Returns it.
predictStamina = function(): number
	local t = GameClock.now()
	local mode: Stamina.PredictMode = if sentSprinting
		then "sprint"
		elseif sentRecharging then "recharge"
		else "idle"
	local mult = if serverZoneActive() then Config.Zone.StaminaCostMultiplier else 1
	local cfg = Stamina.tunedConfig() -- R-060: the server's live-tuned regen / recharge rates and RegenDelay (one source)
	predictedStamina = Stamina.predict(
		predictedStamina,
		mode,
		predictedAt,
		t,
		lastSpendAt + cfg.RegenDelay,
		Tune.get("Stamina.SprintCostPerSecond") * mult,
		cfg
	)
	predictedAt = t
	if sentSprinting then
		lastSpendAt = t
	end
	return predictedStamina
end

-- T-024: Q pressed (or the queued press landed). Starts the dive if it is allowed.
local function tryDive(h: Humanoid)
	local root = h.RootPart
	if not root or diving() or InputController:IsDown("Recharge") then
		return
	end
	if DiveMath.lockedOut(GameClock.now(), lastDiveAt) then
		return -- T-253 part C: a (queued) press inside the dive lockout does nothing
	end
	local stamina = predictStamina()
	if not DiveMath.canAfford(stamina, serverZoneActive()) then
		print(
			string.format(
				"[NET] Dive blocked: stamina %.1f (last payload %.1f) < %.1f",
				stamina,
				serverStamina,
				DiveMath.cost(serverZoneActive())
			)
		)
		return
	end
	diveQueuedUntil = 0
	charging = false
	jumpPending = InputController:IsDown("Jump") -- T-072 (e): a held Space charges when the dive ends
	floatArmed = false -- T-036: no float during a dive
	-- T-220: the held move keys first (two axes -> the diagonal, two opposite keys -> the newer press), relative to the
	-- camera's flat look; then MoveDirection (gamepad, the autopilot, the harness's Humanoid:Move); then the facing. The
	-- test input lock (T-107) ignores the keys so the harness's Move direction decides.
	local keyDir = if InputController:IsInputLocked()
		then nil
		else DiveMath.keyDirection(InputController:MoveKeysHeld(), CameraController:GetLook())
	diveDir = DiveMath.direction(keyDir or h.MoveDirection, root.CFrame.LookVector)
	diveStartClock = GameClock.localNow()
	diveLungeEnded = false
	diveSavedHipHeight = h.HipHeight
	h.AutoRotate = false
	h.WalkSpeed = 0
	h.HipHeight = diveSavedHipHeight * Config.Anim.DiveHipHeightScale
	local pos = root.Position
	root.CFrame = CFrame.lookAt(pos, pos + diveDir)
	local lv = lungeConstraint(root)
	diveSide = if pos.X > 0 then 1 elseif pos.X < 0 then -1 else 0
	lv.PlaneVelocity = lungeVelocity(root, DiveMath.lungeStepSpeed(0, lastFrameDt), lastFrameDt)
	lv.Enabled = true
	local diveAt = GameClock.now()
	diveClaimedAt = diveAt
	prevDiveAt = lastDiveAt
	lastDiveAt = diveAt
	send(false, false, false, nil, diveAt, diveDir)
	ActionController:StartDive(diveAt, diveDir)
	predictedStamina = math.max(0, stamina - DiveMath.cost(serverZoneActive()))
	diveSpendBefore = lastSpendAt
	lastSpendAt = diveAt
	print(string.format("[NET] Dive start dir (%.2f, %.2f) stamina %.1f", diveDir.X, diveDir.Z, stamina))
end

-- T-024: lunge end -> stop the drive and the horizontal slide.
local function endLunge(h: Humanoid)
	diveLungeEnded = true
	local lv = diveVelocity
	if lv then
		lv.Enabled = false
	end
	local root = h.RootPart
	if root then
		local v = root.AssemblyLinearVelocity
		root.AssemblyLinearVelocity = Vector3.new(0, v.Y, 0)
	end
end

-- T-024: recovery over -> back on the feet. R-040: a refused dive's cancel ends here too (DiveMath.endState).
local function endDive(h: Humanoid)
	local e = DiveMath.endState(diveSavedHipHeight, facesCamera())
	diveStartClock = nil
	diveClaimedAt = nil
	h.HipHeight = e.HipHeight
	h.AutoRotate = e.AutoRotate
	local lv = diveVelocity
	if lv then
		lv.Enabled = e.lungeEnabled
	end
end

-- R-040: the server refused our running dive (Net.ActionRejected): stop the lunge and end the dive now - the same
-- exit as a normal dive end, plus ActionController drops the dive box. Stale / malformed refusals are ignored.
local function onActionRejected(payload: unknown)
	if type(payload) == "table" and (payload :: { [any]: unknown }).kind == "Jump" then
		-- T-253 part B: the server refused a take-off inside Jump.Lockout; the jump already happened here, so only log it
		print(
			string.format(
				"[NET] Jump refused by the server (%s)",
				tostring((payload :: { [any]: unknown }).reason)
			)
		)
		return
	end
	local h = humanoid
	if not h or not diving() or not DiveMath.isRefusalOf(payload, diveClaimedAt) then
		return
	end
	local reason = (payload :: { [any]: unknown }).reason
	-- R-134 / R-149: give the dive's spend back, but keep any server spend a payload already reported
	local diveAt = diveClaimedAt :: number
	lastSpendAt = DiveMath.spendAfterRefusal(lastSpendAt, diveAt, diveSpendBefore, serverLastSpendAt)
	if lastDiveAt == diveAt then
		lastDiveAt = prevDiveAt -- T-253 part C: a refused dive doesn't start the lockout (the server kept the old start)
	end
	if not diveLungeEnded then
		endLunge(h)
	end
	endDive(h)
	ActionController:CancelDive()
	print(string.format("[NET] Dive refused by the server (%s): cancelled", tostring(reason)))
end

-- T-024: every Heartbeat while diving. Returns true while the dive (lunge or recovery) runs.
local function stepDive(h: Humanoid, dt: number): boolean
	local start = diveStartClock
	if not start then
		return false
	end
	local elapsed = GameClock.localNow() - start
	local duration = Tune.get("Dive.Duration")
	if elapsed >= duration + Tune.get("Dive.Recovery") then
		endDive(h)
		return false
	end
	if elapsed < duration then
		local lv = diveVelocity
		local root = h.RootPart
		if lv and root then
			lv.PlaneVelocity = lungeVelocity(root, DiveMath.lungeStepSpeed(elapsed, dt), dt)
		end
	elseif not diveLungeEnded then
		endLunge(h)
	end
	h.WalkSpeed = 0
	return true
end

-- T-044: the hold pose of the local character (PoseMath.NetPoses) and its charge 0..1.
getNetPose = function(): (string, number)
	local h = humanoid
	if not h or h.Health <= 0 then
		return "None", 0
	end
	if diving() then
		return "Dive", 0
	end
	local grounded = isGrounded(h)
	if sentRecharging then
		return "Recharge", 0
	end
	if ActionController:IsBlockActive() then
		return "Block", 0
	end
	local kind, charge = ActionController:GetCharge()
	if kind == "Spike" or kind == "Feint" then
		return "SpikeCharge", charge
	end
	-- T-187 item 4: an armed spike release keeps the cocked hold (at its released charge) until it swings or whiffs
	local armedKind, armedCharge = ActionController:GetArmedSpike()
	if armedKind and not grounded then
		return "SpikeCharge", armedCharge
	end
	if ActionController:IsSetArmed() then
		return "SetReady", 0
	end
	if grounded and InputController:IsDown("BumpStance") and not ActionController:IsTossRmbHeld() then
		return "Stance", if kind == "Receive" then charge else 0
	end
	if charging and grounded then
		return "JumpCharge", currentCharge()
	end
	return "None", 0
end

-- T-044: send the pose alone when it changed (throttled to Anim.NetSendInterval).
local function sendPoseIfChanged()
	if GameClock.localNow() - lastPoseSend < Config.Anim.NetSendInterval then
		return
	end
	local pose, charge = getNetPose()
	local step = Config.Anim.NetChargeStep
	if pose ~= sentPose or math.abs(math.round(charge / step) * step - sentPoseCharge) >= step * 0.5 then
		send(sentSprinting, sentRecharging, sentStance, nil)
	end
end

-- R-140: the stance update() would send this frame (InputLogic.stanceNow; no humanoid / dead -> false).
local function stanceNow(h: Humanoid?): boolean
	if not h or h.Health <= 0 then
		return false
	end
	return InputLogic.stanceNow(
		InputController:IsDown("BumpStance"),
		isGrounded(h),
		ActionController:IsTossRmbHeld(),
		diving(),
		charging or insideTakeoff(h) -- T-255 part C (1c): no stance from the Space press until the landing
	)
end

-- T-255 part C (1e): the root's height above the floor top (Court: the floor's top surface is Y 0); nil without a root.
local function rootHeight(h: Humanoid): number?
	local root = h.RootPart
	return if root then root.Position.Y else nil
end

-- T-255 part C (1e): no jump while we hold the serve ball or stand with the root Jump.MaxRootHeight or more up.
local function jumpBlocked(h: Humanoid): boolean
	return InputLogic.jumpBlocked(ActionController:HoldsServe(), rootHeight(h), Config.Jump.MaxRootHeight)
end

-- R-140: called by ActionController right before every TouchRequest. A Block / stance press on the frame its box
-- fires sends the request from RenderStep, before this Heartbeat's ActionState; without the flush the server read the
-- old flag (not_blocking / not_in_stance). Sends only when a flag differs, so no extra traffic otherwise.
local function flushFlags()
	local stance = stanceNow(humanoid)
	if InputLogic.flagsStale(ActionController:IsBlockHeld(), sentBlocking, stance, sentStance) then
		send(sentSprinting and not stance, sentRecharging, stance, nil)
	end
end

local function update(frameDt: number?)
	local h = humanoid
	-- R-193 / R-217: a death (reset, fall) drops everything the character runs (the lunge + dive, a jump charge, a queued
	-- air dive, the float) once, and sends the all-false ActionState once, so the server's flags and our sent* match
	-- (no sprint drain, Recharge, stance or block for the dead body). After respawn the first update sends the held
	-- flags again (they differ from the all-false sent*).
	if h and InputLogic.deathDrop(h.Health, deathHandled) then
		deathHandled = true
		CharacterController:DropAll()
		send(false, false, false, nil)
	end
	if not h or h.Health <= 0 or GameClock.isFrozen() then
		return -- T-067: nothing moves during a Stillpoint freeze (FreezeController anchors the root)
	end
	local stamina = predictStamina() -- R-040: every frame, so a sprint's drain is counted per frame
	-- R-134: our own prediction reaching 0 with Shift held locks the sprint like a payload does
	sprintLocked = Stamina.sprintLocks(sprintLocked, stamina, false, InputController:IsDown("Sprint"))
	-- T-128: the last frame's length stands in for the next one's (the lunge's wall cut), kept in [1/240, 1/20]
	-- R-190: tryDive drives the lunge's first frame with it too
	lastFrameDt = math.clamp(frameDt or 1 / 60, 1 / 240, 1 / 20)
	if stepDive(h, lastFrameDt) then
		charging = false
		if
			sentSprinting
			or sentRecharging
			or sentStance
			or ActionController:IsBlockHeld() ~= sentBlocking
		then
			send(false, false, false, nil)
		end
		sendPoseIfChanged()
		return
	end
	local grounded = isGrounded(h)
	if jumpReleasedAt then -- T-072: our take-off frames end once airborne; landed clears the release
		if not grounded then
			jumpBeenAirborne = true
		elseif jumpBeenAirborne then
			jumpReleasedAt = nil
		end
	end
	-- R-084: the queued air press is one attempt on the touchdown frame. A refusal (stamina / Recharge) clears the
	-- queue and falls through, so this frame still does Recharge / stance / jumpResumes / the ActionState send.
	local queued, queuedUntil =
		InputLogic.queuedDiveStep(diveQueuedUntil, GameClock.localNow(), grounded, insideTakeoff(h))
	diveQueuedUntil = queuedUntil
	if queued == "fire" then
		tryDive(h)
		if diving() then
			return
		end
	end
	-- T-255 part C (1e): Recharge / a sprint can't start while our jump charge runs or in the air; our own take-off
	-- frames (released, the floor still read under the feet) count as the air (InputLogic.rechargeNow / sprintNow)
	local onFloor = grounded and not insideTakeoff(h)
	local recharging =
		InputLogic.rechargeNow(InputController:IsDown("Recharge"), sentRecharging, onFloor, charging)
	local stance = stanceNow(h) -- T-049 (R-140: shared with flushFlags; not diving here)
	local moving = h.MoveDirection.Magnitude > 0
	-- T-255 part C (1e): a sprint starts only on the floor with no jump charge running; a running one carries on
	local sprinting = InputLogic.sprintNow(
		InputController:IsDown("Sprint")
			and moving
			and not sprintLocked
			and stamina > 0 -- R-134: predicted, not the last payload
			and not recharging
			and not stance,
		sentSprinting,
		onFloor,
		charging
	)

	if charging then
		local _, cancelled = chargeNow()
		if cancelled then
			-- T-253 part B: the hold drained to empty: the jump is cancelled (no take-off, no stamina, no lockout); the
			-- charge pose / bar / slowdown end this frame like a release, and a new jump needs a fresh press.
			charging = false
			jumpPending = false
			print("[NET] Jump cancelled: the charge drained to empty")
		end
	end
	if recharging then
		h.WalkSpeed = 0
		if charging then
			jumpPending = InputController:IsDown("Jump") -- T-072 (e): resumes when Recharge goes up
		end
		charging = false
	elseif stance then
		h.WalkSpeed = Tune.get("Movement.WalkSpeed") * Config.Movement.BumpStanceSpeedMultiplier
	elseif sprinting then
		h.WalkSpeed = Tune.get("Movement.SprintSpeed")
	else
		h.WalkSpeed = Tune.get("Movement.WalkSpeed")
	end
	if charging then
		-- T-253 part B: the cap slows from the press while the charge is held (every exit clears `charging`, so the next
		-- frame's cap is the plain one again)
		h.WalkSpeed *= JumpMath.chargeSlow(
			GameClock.localNow() - chargeStart,
			Tune.get("Jump.ChargeSlowPerFrame")
		)
	end
	-- T-259 part C: in the air (our take-off frames count) A / D steer at walking speed, never the sprint speed the jump
	-- started with; W / S keep theirs. On landing the floor branch above sets the ground speed again.
	local cam = workspace.CurrentCamera
	h.WalkSpeed = InputLogic.airSteerSpeed(
		h.WalkSpeed,
		Tune.get("Movement.WalkSpeed"),
		if cam then InputLogic.sideShare(h.MoveDirection, cam.CFrame.RightVector) else 1, -- no camera: walk speed
		not onFloor
	)
	if charging and not grounded then
		charging = false -- walked off a ledge mid-charge
		jumpPending = true -- T-072 (e): still held -> charges on landing
	end
	if
		InputLogic.jumpResumes(
			jumpPending,
			InputController:IsDown("Jump"),
			charging,
			grounded,
			insideTakeoff(h),
			recharging,
			diving()
		)
	then
		jumpPending = false
		-- T-253 part B: a held Space resumes only outside the lockout (a dive after a jump can end inside it); inside it
		-- the hold is dropped like a press there (no buffer: a fresh press after the lockout)
		if
			InputLogic.jumpPress(
				true,
				JumpMath.lockedOut(GameClock.localNow(), lastJumpAt, Tune.get("Jump.Lockout")),
				jumpBlocked(h) -- T-255 part C (1e): a held Space doesn't resume holding the ball / standing high
			) == "charge"
		then
			startCharge(h) -- T-072 (e): Space held from the air / dive / Recharge / take-off frames
			print("[NET] Jump charge from a held Space")
		end
	end

	if
		sprinting ~= sentSprinting
		or recharging ~= sentRecharging
		or stance ~= sentStance
		or ActionController:IsBlockHeld() ~= sentBlocking
	then
		send(sprinting, recharging, stance, nil)
	else
		sendPoseIfChanged()
	end
end

-- T-028: turn the character to the camera's flat look (skipped while diving, dead, or looking straight up / down).
local function faceCamera()
	local h = humanoid
	if not h or h.Health <= 0 or diving() or not facesCamera() or GameClock.isFrozen() then
		return
	end
	local root = h.RootPart
	if not root then
		return
	end
	local look = CameraController:GetLook()
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-3 then
		return
	end
	local pos = root.Position
	root.CFrame = CFrame.lookAt(pos, pos + flat)
end

local function onCharacter(character: Model)
	humanoid = nil
	deathHandled = false -- R-217
	charging = false
	jumpPending = false
	jumpReleasedAt = nil
	diveStartClock = nil
	diveClaimedAt = nil
	diveQueuedUntil = 0
	diveVelocity = nil
	floatArmed = false
	floatLaunched = false
	floatForce = nil
	local h = character:WaitForChild("Humanoid", 10)
	if not h or not h:IsA("Humanoid") then
		return
	end
	h.UseJumpPower = false
	h.JumpHeight = Tune.get("Jump.MinHeight")
	h.AutoRotate = not facesCamera()
	h:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
	h.StateChanged:Connect(function(_old: Enum.HumanoidStateType, new: Enum.HumanoidStateType)
		if new ~= Enum.HumanoidStateType.Jumping then
			h:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
		end
		-- T-036: the float ends when our jump does (landed, running, died, ...).
		if new ~= Enum.HumanoidStateType.Jumping and new ~= Enum.HumanoidStateType.Freefall then
			floatArmed = false
		end
	end)
	humanoid = h
end

local function onPlayerState(payload: Types.PlayerStatePayload)
	serverStamina = payload.stamina
	-- R-040: re-based on every payload at the payload's own game time, so the trip's drain is predicted too
	predictedStamina = payload.stamina
	predictedAt = if type(payload.at) == "number" and payload.at == payload.at
		then payload.at
		else GameClock.now()
	-- R-060: server-only spends (touches, the jump's take-off) delay regen too; max keeps a local spend it hasn't seen
	lastSpendAt = Stamina.rebaseLastSpend(lastSpendAt, payload.lastSpendAt)
	serverLastSpendAt = Stamina.rebaseLastSpend(serverLastSpendAt, payload.lastSpendAt) -- R-149
	serverZoneUntil = if type(payload.zoneUntil) == "number" then payload.zoneUntil else nil
	-- R-134: locks only with Shift held at this payload (a 0 from a dive / jump with Shift up doesn't)
	sprintLocked = Stamina.sprintLocks(
		sprintLocked,
		serverStamina,
		payload.sprinting == true,
		InputController:IsDown("Sprint")
	)
end

-- T-025: the (stamina-capped) jump charge while the jump key is held, else nil (HUD charge bar).
function CharacterController:GetJumpCharge(): number?
	if charging then
		return currentCharge()
	end
	return nil
end

-- T-044: the local hold pose (PoseMath.NetPoses) and its charge 0..1 (BodyAnimator; also replicated).
-- T-045: the Humanoid's standing HipHeight (the saved one while a dive lowers it); BodyAnimator lifts the dive pose
-- by the difference so the recovery ends standing on the floor.
function CharacterController:GetStandingHipHeight(): number?
	local h = humanoid
	if not h then
		return nil
	end
	return if diving() then diveSavedHipHeight else h.HipHeight
end

-- R-173: the running dive's start (GameClock.localNow), nil when not diving; BodyAnimator keys the dive shot on it.
function CharacterController:GetDiveStart(): number?
	return diveStartClock
end

function CharacterController:GetNetPose(): (string, number)
	return getNetPose()
end

-- T-061: was the last take-off a running jump (horizontal speed >= Jump.RunSpeedThreshold at release)?
function CharacterController:WasLastJumpRunning(): boolean
	return lastJumpRunning
end

-- T-253 part B: the last jump's speed bonus (studs, the press speed / Jump.RunBonusDivisor): its float's cut
-- (JumpMath.floatForBonus); BodyAnimator's touchdown prediction reads it for the local character.
function CharacterController:GetLastJumpSpeedBonus(): number
	return lastJumpSpeedBonus
end

-- T-027: is Recharge (V) held and in effect (on the ground) — the state last sent to the server (HUD label).
function CharacterController:IsRecharging(): boolean
	return sentRecharging
end

-- T-059: the last server stamina as a 0..1 fraction of Stamina.Max (idle breathing rate).
function CharacterController:GetStaminaFraction(): number
	return math.clamp(serverStamina / Config.Stamina.Max, 0, 1)
end

-- R-040: the stamina predicted for now (last payload stepped by Stamina.predict); HUD bar and the dive's canAfford.
function CharacterController:GetPredictedStamina(): number
	return predictStamina()
end

-- R-134: everything the character runs back to idle (the lunge, the dive, a jump charge or a held Space, a queued
-- air dive, the float): SpectatorController on entering the Spectator role, and a practice-mode change. No jump is
-- sent; a dive already claimed stays the server's (its refusal / end is judged there).
function CharacterController:DropAll()
	charging = false
	jumpPending = false
	diveQueuedUntil = 0
	floatArmed = false
	local h = humanoid
	if h and diving() then
		if not diveLungeEnded then
			endLunge(h)
		end
		endDive(h)
	end
	diveStartClock = nil
	diveClaimedAt = nil
end

function CharacterController:Init()
	actionRemote = Net.ActionState()
end

function CharacterController:Start()
	Net.PlayerState().OnClientEvent:Connect(onPlayerState)
	Net.ActionRejected().OnClientEvent:Connect(onActionRejected)
	ActionController:SetFlagFlush(flushFlags) -- R-140
	ActionController:SetJumpChargeProbe(
		function(): boolean -- T-255 part C (1c): no stance while the jump charges
			return charging
		end
	)
	-- T-031: re-apply tuned values held on the Humanoid (WalkSpeed is re-applied every frame anyway).
	Tune.Changed:Connect(function()
		if humanoid and not charging and not floatArmed then
			humanoid.JumpHeight = Tune.get("Jump.MinHeight")
		end
	end)

	-- R-134: a practice-mode change starts a new drill: no lunge, dive or charge of the old one survives it
	Workspace:GetAttributeChangedSignal(PracticeMath.MODE_ATTRIBUTE):Connect(function()
		CharacterController:DropAll()
	end)

	InputController.Changed:Connect(function(action, isDown, tag)
		if action == "Jump" then
			local h = humanoid
			if isDown then
				local locked = JumpMath.lockedOut(GameClock.localNow(), lastJumpAt, Tune.get("Jump.Lockout")) -- T-253 part B
				local press = InputLogic.jumpPress(
					h ~= nil
						and InputLogic.jumpMayCharge(
							isGrounded(h),
							insideTakeoff(h),
							InputController:IsDown("Recharge"),
							diving()
						),
					locked,
					h ~= nil and jumpBlocked(h) -- T-255 part C (1e): holding the ball / standing high: nothing
				)
				if press == "charge" then
					startCharge(h)
				elseif press == "pending" then
					jumpPending = true -- T-072 (e): charges the first frame it may, while still held
				else
					jumpPending = false -- T-253 part B: inside the lockout a press does nothing (no buffer)
				end
			else
				-- R-133: a forced release (R-115 tag) drops the charge: no take-off, no jumpCharge, no stamina
				jumpPending = false
				if InputLogic.jumpRelease(tag == "forced", charging) == "jump" then
					releaseJump()
				else
					charging = false
				end
			end
		elseif action == "Sprint" and not isDown then
			sprintLocked = false
		elseif action == "Dive" and isDown then
			local h = humanoid
			if h and h.Health > 0 then
				local decision = InputLogic.diveDecision(
					isGrounded(h),
					insideTakeoff(h),
					diving(),
					DiveMath.lockedOut(GameClock.now(), lastDiveAt) -- T-253 part C
				)
				if decision == "now" then
					tryDive(h)
				elseif decision == "queue" then
					diveQueuedUntil = GameClock.localNow() + Tune.get("Dive.LandBuffer") -- T-024: dive on touchdown
				end
			end
		end
	end)

	-- T-039: shift lock toggled -> hand the facing to / take it from AutoRotate (the dive keeps it until it ends).
	ClientSettings.Changed:Connect(function(key)
		local h = humanoid
		if key == "ShiftLock" and h and not diving() then
			h.AutoRotate = not facesCamera()
		end
	end)

	player.CharacterAdded:Connect(onCharacter)
	if player.Character then
		task.spawn(onCharacter, player.Character)
	end
	RunService.Heartbeat:Connect(PerfProbe.wrap("CharacterController.update", update))
	RunService.PreSimulation:Connect(PerfProbe.wrap("CharacterController.stepFloat", stepFloat))
	-- R-043: the server asks us to face a direction (practice serve spot); we own the root, so we turn it.
	Net.FaceRequest().OnClientEvent:Connect(function(payload: unknown)
		if type(payload) ~= "table" then
			return
		end
		local look = (payload :: { [any]: unknown }).look
		if typeof(look) ~= "Vector3" then
			return
		end
		local flat = Vector3.new((look :: Vector3).X, 0, (look :: Vector3).Z)
		if flat.Magnitude < 1e-6 then
			return
		end
		CameraController:SetFlatLook(flat)
		local h = humanoid
		local root = h and h.RootPart
		if root then
			local pos = root.Position
			root.CFrame = CFrame.lookAt(pos, pos + flat)
		end
		print(string.format("[NET] Face request: (%.2f, %.2f)", flat.Unit.X, flat.Unit.Z))
	end)
	if Config.Camera.FaceCamera then
		RunService:BindToRenderStep(
			"NetFaceCamera",
			Enum.RenderPriority.Camera.Value + 1,
			PerfProbe.wrap("CharacterController.faceCamera", faceCamera)
		)
	end
end

return CharacterController
