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
--      (PlayerStateService). Dive > Recharge > Block > SpikeCharge (Airborne -> SpikeCocked x charge) > SetReady >
--      Stance (+ StanceCharge x charge) > JumpCharge (Dip x DipMinScale..1, + Approach when the charge started at
--      Anim.ApproachSpeed) > Airborne (any airborne) > Ready (ball in play, standing; fades out by Anim.ReadyMaxSpeed)
--      > none (Roblox's own animation). A change cross-fades over Anim.BlendIn (Anim.BlendOut back to none,
--      Anim.SpikeCockBlend into the spike cocking).
--   2. One-shot (Config.Anim.OneShots, keys + §9 per-joint delays): Receive / Set / BackSet / Spike / Feint for the
--      local player from ActionController.PoseEvent at once, for others from their touch broadcast (BallTrajectory with
--      toucher + requestTime; a set going backwards relative to their facing is a BackSet); Takeoff when a character
--      leaves the ground rising (JumpMath.LAUNCH_VY); Landing when it lands after >= Anim.LandMinAir in the air.
--      SplitStep (additive) when the stance starts.
--   3. §11 layers: foot plant (grounded hold poses, unless the one-shot says FootPlant = false; the approach heel plant
--      wins for Anim.HeelPlantTime), §8 clamp (PoseMath.clampPose, the cocking exception for the spike), head look-at
--      toward the drawn ball (Anim.LookWeight, smoothed at Anim.LookRate).
-- Writing: Transform = base:Lerp(pose, weight), base = the Animator's value this frame, or identity if the Animator
-- did not write this joint since our last write (so partial weights never feed back into themselves).
-- Studio only: a character attribute "NetAnimForce" = a Config.Anim.Poses name forces that pose (captures / T-046).

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Config = require(ReplicatedStorage.Shared.Config)
local JumpMath = require(ReplicatedStorage.Shared.JumpMath)
local Net = require(ReplicatedStorage.Shared.Net)
local PoseMath = require(ReplicatedStorage.Shared.PoseMath)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local ActionController = require(script.Parent.ActionController)
local BallRenderer = require(script.Parent.BallRenderer)
local CharacterController = require(script.Parent.CharacterController)

local ANIM = Config.Anim
local HEAD_HEIGHT = 1.5 -- studs above the root part the eyes sit (look-at origin; R15 default scale)
local EMPTY: PoseMath.JointPose = table.freeze({})
local WRITE_EPSILON = 1e-3 -- CFrame.FuzzyEq tolerance: "the joint still holds what we wrote last frame"

type Pose = PoseMath.Pose
type Layer = { pose: Pose, w: number }
type OneShotDef = {
	Duration: number,
	Easing: string?,
	FootPlant: boolean?,
	Additive: boolean?,
	Cocking: boolean?,
	Keys: { { t: number, pose: string } },
	Delays: { [string]: number }?,
}
type OneShot = { name: string, def: OneShotDef, start: number, from: Layer }
type CharState = {
	character: Model,
	humanoid: Humanoid,
	root: BasePart,
	joints: { [string]: any }, -- Motor6D or AnimationConstraint (both have Transform)
	written: { [string]: CFrame },
	holdName: string,
	hold: Layer,
	holdFrom: Layer,
	holdSwitch: number,
	holdBlend: number,
	output: Layer,
	oneShot: OneShot?,
	additive: OneShot?,
	airborne: boolean,
	airSince: number,
	approach: boolean,
	chargeStart: number,
	lookPitch: number,
	lookYaw: number,
}

local NONE: Layer = table.freeze({ pose = table.freeze({}) :: Pose, w = 0 })

-- Config poses expanded to R15 joint names once.
local POSES: { [string]: Pose } = {}
for name, def in ANIM.Poses :: { [string]: Pose } do
	POSES[name] = PoseMath.expand(def)
end

-- Hold poses whose feet are on the floor (§11 rule 1 applies).
local GROUNDED_HOLDS = { Ready = true, Stance = true, SetReady = true, JumpCharge = true, Recharge = true }

local BodyAnimator = {}

local player = Players.LocalPlayer
local states: { [Model]: CharState } = {}
local isStudio = RunService:IsStudio()

local function lerpLayer(a: Layer, b: Layer, k: number): Layer
	local pa = if a.w <= 0 then b.pose else a.pose
	local pb = if b.w <= 0 then a.pose else b.pose
	return { pose = PoseMath.lerpPose(pa, pb, k), w = a.w + (b.w - a.w) * k }
end

local function findJoints(character: Model): { [string]: any }
	local joints = {}
	for _, name in PoseMath.Joints do
		local joint = character:FindFirstChild(name, true)
		if joint and (joint:IsA("Motor6D") or joint:IsA("AnimationConstraint")) then
			joints[name] = joint
		end
	end
	return joints
end

local function getState(character: Model): CharState?
	local existing = states[character]
	if existing then
		return existing
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if
		not humanoid
		or humanoid.RigType ~= Enum.HumanoidRigType.R15
		or not root
		or not root:IsA("BasePart")
	then
		return nil
	end
	local st: CharState = {
		character = character,
		humanoid = humanoid,
		root = root,
		joints = findJoints(character),
		written = {},
		holdName = "None",
		hold = NONE,
		holdFrom = NONE,
		holdSwitch = 0,
		holdBlend = 1,
		output = NONE,
		oneShot = nil,
		additive = nil,
		airborne = false,
		airSince = 0,
		approach = false,
		chargeStart = 0,
		lookPitch = 0,
		lookYaw = 0,
	}
	states[character] = st
	return st
end

local function isAirborne(st: CharState, isLocal: boolean): boolean
	if isLocal then
		return st.humanoid.FloorMaterial == Enum.Material.Air
	end
	-- R-009: other players' FloorMaterial is not simulated here; their Humanoid state replicates.
	local state = st.humanoid:GetState()
	return state == Enum.HumanoidStateType.Jumping or state == Enum.HumanoidStateType.Freefall
end

local function startOneShot(st: CharState, name: string)
	local def = (ANIM.OneShots :: any)[name] :: OneShotDef?
	if not def then
		return
	end
	local shot: OneShot = { name = name, def = def, start = os.clock(), from = st.output }
	if def.Additive then
		st.additive = shot
	else
		st.oneShot = shot
	end
end

-- The hold target for this frame: (name, layer, cocking).
local function holdTarget(
	st: CharState,
	netPose: string,
	charge: number,
	airborne: boolean,
	ballLive: boolean,
	speed: number
): (string, Layer, boolean)
	local forced = if isStudio then st.character:GetAttribute("NetAnimForce") else nil
	if type(forced) == "string" and POSES[forced] then
		return "Force:" .. forced, { pose = POSES[forced], w = 1 }, forced == "SpikeCocked"
	end
	if netPose == "Dive" then
		return "Dive", { pose = POSES.Dive, w = 1 }, false
	elseif netPose == "Recharge" and not airborne then
		return "Recharge", { pose = POSES.Recharge, w = 1 }, false
	elseif netPose == "Block" then
		return "Block", { pose = POSES.Block, w = 1 }, false
	elseif netPose == "SpikeCharge" then
		return "SpikeCharge",
			{ pose = PoseMath.lerpPose(POSES.Airborne, POSES.SpikeCocked, charge), w = 1 },
			true
	elseif netPose == "SetReady" then
		return "SetReady", { pose = POSES.SetReady, w = 1 }, false
	elseif netPose == "Stance" and not airborne then
		return "Stance", { pose = PoseMath.add(POSES.Stance, POSES.StanceCharge, charge), w = 1 }, false
	elseif netPose == "JumpCharge" and not airborne then
		local depth = ANIM.DipMinScale + (1 - ANIM.DipMinScale) * charge
		local pose = PoseMath.scale(POSES.Dip, depth)
		if st.approach then
			pose = PoseMath.addRaw(pose, POSES.Approach)
		end
		return "JumpCharge", { pose = pose, w = 1 }, false
	elseif airborne then
		return "Airborne", { pose = POSES.Airborne, w = 1 }, false
	elseif ballLive and speed < ANIM.ReadyMaxSpeed then
		return "Ready", { pose = POSES.Ready, w = 1 - speed / ANIM.ReadyMaxSpeed }, false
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
	return { pose = POSES[key] or {}, w = 1 }
end

-- Sample a one-shot at its tuned time. Returns nil once it is over.
local function sampleOneShot(shot: OneShot, hold: Layer, now: number): Layer?
	local def = shot.def
	local keys = def.Keys
	local tuned = Tune.get(`Anim.OneShots.{shot.name}.Duration`)
	local t = (now - shot.start) * def.Duration / math.max(tuned, 1e-3)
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
		poseKeys[i] = { t = keys[i].t, pose = pose }
	end
	local w = layers[#layers].w
	for i = 2, #keys do
		if t < keys[i].t then
			local u = PoseMath.ease(def.Easing, (t - keys[i - 1].t) / (keys[i].t - keys[i - 1].t))
			w = layers[i - 1].w + (layers[i].w - layers[i - 1].w) * u
			break
		end
	end
	return { pose = PoseMath.sampleKeys(poseKeys, t, def.Delays, def.Easing), w = w }
end

local function writeJoints(st: CharState, layer: Layer)
	for _, name in PoseMath.Joints do
		local joint = st.joints[name]
		if not joint or not joint.Parent then
			continue
		end
		local written = st.written[name]
		local current: CFrame = joint.Transform
		-- Transform reads back with float noise, so compare fuzzily (an exact ~= kept our own value as the base).
		local animatorWrote = written == nil or not current:FuzzyEq(written, WRITE_EPSILON)
		if layer.w <= 0 then
			if written then
				if not animatorWrote then
					joint.Transform = CFrame.identity
				end
				st.written[name] = nil
			end
			continue
		end
		local base = if animatorWrote then current else CFrame.identity
		local final = base:Lerp(PoseMath.toCFrame(name, layer.pose[name] or EMPTY), math.clamp(layer.w, 0, 1))
		joint.Transform = final
		st.written[name] = final
	end
end

local function stepCharacter(st: CharState, isLocal: boolean, now: number, dt: number, ballPos: Vector3?)
	local airborne = isAirborne(st, isLocal)
	local velocity = st.root.AssemblyLinearVelocity
	local speed = Vector3.new(velocity.X, 0, velocity.Z).Magnitude

	-- Take-off / landing one-shots.
	if airborne and not st.airborne then
		st.airSince = now
		if velocity.Y > JumpMath.LAUNCH_VY then
			startOneShot(st, "Takeoff")
		end
	elseif not airborne and st.airborne and now - st.airSince >= Tune.get("Anim.LandMinAir") then
		startOneShot(st, "Landing")
	end
	st.airborne = airborne

	local netPose, charge = "None", 0
	if isLocal then
		netPose, charge = CharacterController:GetNetPose()
	else
		local p, c = PoseMath.validNetPose(
			st.character:GetAttribute("NetPose"),
			st.character:GetAttribute("NetPoseCharge")
		)
		netPose, charge = p or "None", c
	end

	local name, target, cocking = holdTarget(st, netPose, charge, airborne, ballPos ~= nil, speed)
	if name ~= st.holdName then
		if name == "JumpCharge" then
			st.approach = speed >= ANIM.ApproachSpeed
			st.chargeStart = now
			-- the dip's first frame already uses the approach flag
			name, target, cocking = holdTarget(st, netPose, charge, airborne, ballPos ~= nil, speed)
		elseif name == "Stance" then
			startOneShot(st, "SplitStep")
		end
		if name == "Dive" then
			st.oneShot = nil -- the dive owns the body
		end
		st.holdFrom = st.hold
		st.holdSwitch = now
		st.holdBlend = if name == "None"
			then Tune.get("Anim.BlendOut")
			elseif name == "SpikeCharge" then Tune.get("Anim.SpikeCockBlend")
			else Tune.get("Anim.BlendIn")
		st.holdName = name
	end
	local k = PoseMath.ease("QuadOut", (now - st.holdSwitch) / math.max(st.holdBlend, 1e-3))
	local hold = lerpLayer(st.holdFrom, target, k)
	st.hold = hold

	local out = hold
	local footPlant = not airborne
		and (GROUNDED_HOLDS[name] == true or GROUNDED_HOLDS[string.sub(name, 7)] == true)
	local shot = st.oneShot
	if shot then
		local sampled = sampleOneShot(shot, hold, now)
		if sampled then
			out = sampled
			footPlant = not airborne and shot.def.FootPlant == true
			cocking = cocking or shot.def.Cocking == true
		else
			st.oneShot = nil
		end
	end
	local add = st.additive
	if add then
		local delta = sampleOneShot(add, hold, now)
		if delta then
			out = { pose = PoseMath.addRaw(out.pose, delta.pose), w = out.w }
		else
			st.additive = nil
		end
	end

	local pose = out.pose
	if name == "JumpCharge" and st.approach and now - st.chargeStart < Tune.get("Anim.HeelPlantTime") then
		pose = table.clone(pose) -- §10.4 last-step heel plant
		for _, ankle in { "LeftAnkle", "RightAnkle" } do
			pose[ankle] = { pitch = ANIM.HeelPlantAnkle }
		end
	elseif footPlant then
		pose = PoseMath.footPlant(pose)
	end
	pose = PoseMath.clampPose(pose, cocking)

	-- §11 rule 5: head on the ball.
	local neck: PoseMath.JointPose = pose.Neck or EMPTY
	local basePitch, baseYaw = neck.pitch or 0, neck.yaw or 0
	local wantPitch, wantYaw = basePitch, baseYaw
	if ballPos then
		local rootJ: PoseMath.JointPose = pose.Root or EMPTY
		local waistJ: PoseMath.JointPose = pose.Waist or EMPTY
		local dir =
			st.root.CFrame:VectorToObjectSpace(ballPos - (st.root.Position + Vector3.yAxis * HEAD_HEIGHT))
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
	pose = table.clone(pose)
	pose.Neck = { pitch = st.lookPitch, yaw = st.lookYaw, roll = neck.roll }

	st.output = { pose = pose, w = out.w }
	writeJoints(st, st.output)
end

local function step(dt: number)
	local now = os.clock()
	local ballPos = BallRenderer:GetBallPosition()
	local seen: { [Model]: boolean } = {}
	for _, p in Players:GetPlayers() do
		local character = p.Character
		if not character then
			continue
		end
		local st = getState(character)
		if not st or st.humanoid.Health <= 0 or not st.root.Parent then
			continue
		end
		seen[character] = true
		stepCharacter(st, p == player, now, dt, ballPos)
	end
	for character in states do
		if not seen[character] then
			states[character] = nil
		end
	end
end

-- Another player's touch broadcast: play their contact one-shot (ours already played from PoseEvent).
local function onTrajectory(payload: Types.BallTrajectoryPayload?)
	if
		not payload
		or payload.toucher == nil
		or payload.requestTime == nil
		or payload.toucher == player.UserId
	then
		return
	end
	local toucher = Players:GetPlayerByUserId(payload.toucher)
	local character = toucher and toucher.Character
	local st = character and getState(character)
	if not st then
		return
	end
	local kind = payload.kind
	if kind == "Receive" or kind == "Spike" or kind == "Feint" then
		startOneShot(st, kind)
	elseif kind == "Set" then
		local flat = Vector3.new(payload.v0.X, 0, payload.v0.Z)
		local back = flat:Dot(st.root.CFrame.LookVector) < 0
		startOneShot(st, if back then "BackSet" else "Set")
	end
end

function BodyAnimator:Init() end

function BodyAnimator:Start()
	ActionController.PoseEvent:Connect(function(name: string)
		local character = player.Character
		local st = character and getState(character)
		if st then
			startOneShot(st, name)
		end
	end)
	Net.BallTrajectory().OnClientEvent:Connect(onTrajectory)
	RunService.PreSimulation:Connect(step)
end

return BodyAnimator
