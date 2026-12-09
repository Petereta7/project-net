--!strict
-- ContactFeedback (T-043): a thump + a small white air puff where the ball is touched; a thump on floor bounces and
-- net / tape hits. Client-only and cosmetic: no remotes (everything rides on BallTrajectory and the client's own
-- dead-ball / net prediction), no per-contact Instance creation (pools made in Init, puffs animated by hand).
--
--   * Touches by anyone: BallTrajectory payloads that are player touches (FeedbackMath.shouldPlayTouch) play at the
--     contact point p0. The hitter plays its own touch at once from BallRenderer:Predict (ContactFeedback:Predicted)
--     and the server's echo of that request is skipped.
--   * Floor bounces (BallRenderer's dead ball): thump only, volume from the impact speed (FeedbackMath.bounceVolume).
--   * Net / tape hits (BallRenderer's local net prediction of the drawn path): thump only.
-- Settings: ContactEffect (puff on/off), SoundVolume (multiplies every thump; 0 = silent). Values in Config.Feedback.
--
-- T-189 part C: every touch plays its layered contact audio (SfxMath.contactLayers through SfxPlayer, all in the
-- Effects SoundGroup) with the tiered thump (FeedbackMath.touchSound: power / incoming / grade / a random +-0.5 st);
-- the main layer falls back to the built-in thump until its takes are uploaded. A heavy spike or a stuff ducks the
-- crowd. Our own touch drives the camera (CameraController:Impact: shake, FOV punch, push kick), and a heavy spike
-- landing near us adds a light shake (CameraMath.landTrauma). Incoming = the drawn ball's speed at the contact on the
-- path it was on (ReceiveRecoil.incomingSpeed, R-204: the one function the pose and the hold use too; our own touch's
-- comes from BallRenderer:Predict at the prediction's contact).
--
-- T-199: the rally builds (RallyAudio): every live touch after the serve raises the rally intensity (0 at the toss),
-- which scales the touch's volume and puff (and Impact.scale for the views) by up to +15 %, raises the crowd bed
-- (SfxPlayer:SetBed) and starts the crowd swell once per long rally. Near misses: the tape and an antenna hit ping
-- with a pitch that follows the ball's speed, a serve on the tape adds the let cord, and a ball landing just out
-- (RallyAudio.landing) gets the crowd's "ohh". Crowd sounds take the master volume on their group, not per sound.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Config = require(ReplicatedStorage.Shared.Config)
local CameraMath = require(ReplicatedStorage.Shared.CameraMath)
local Court = require(ReplicatedStorage.Shared.Court)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Signal = require(ReplicatedStorage.Shared.Signal)
local ReceiveRecoil = require(ReplicatedStorage.Shared.ReceiveRecoil)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local RallyAudio = require(ReplicatedStorage.Shared.RallyAudio)
local FeedbackMath = require(ReplicatedStorage.Shared.FeedbackMath)
local FxStageMath = require(ReplicatedStorage.Shared.FxStageMath)
local Net = require(ReplicatedStorage.Shared.Net)
local TouchCallout = require(ReplicatedStorage.Shared.TouchCallout)
local SfxMath = require(ReplicatedStorage.Shared.SfxMath)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local Types = require(ReplicatedStorage.Shared.Types)
local ClientSettings = require(script.Parent.Parent.ClientSettings)
local CameraController = require(script.Parent.CameraController)
local SfxPlayer = require(script.Parent.SfxPlayer)
local SpikeFx = require(script.Parent.SpikeFx)
local StillpointFx = require(script.Parent.StillpointFx)

-- Built-in client assets (ship with every Roblox install, no upload needed). action_jump_land is the most thump-like
-- of content/sounds (action_falling, action_footsteps_plastic, action_get_up, action_jump, action_jump_land,
-- action_swim, impact_explosion_03, impact_water, oof, ouch, volume_slider).
local THUMP_SOUND = "rbxasset://sounds/action_jump_land.mp3"
local PUFF_TEXTURE = "rbxasset://textures/particles/smoke_main.dds"

local FB = Config.Feedback

type Puff = { part: Part, start: number, from: number, to: number }

local ContactFeedback = {}

-- T-188 part C: one resolved touch impact for the views (part A: the per-touch colours, shapes, perfect layer, public
-- sparkle). `stage` "predict" = our own input frame (neutral: FeedbackMath.confirmLayers), "echo" = the server's echo
-- of our touch (the graded layers; `layers.sparkle` false when it came later than Impact.EchoLate), "remote" = anyone
-- else's touch (speed tier only, R5). `marker` = the public perfect sparkle's scale for this viewer
-- (FeedbackMath.publicMarker), nil = none. Not fired while muted (the replay). ContactFeedback itself draws nothing new.
-- T-199: `scale` = the rally's feedback size (RallyAudio.sizeScale, 1 .. 1.15) for the views to size by.
-- T-271 item 2: `path` = the trajectory the touch launched (the one the ball is drawn from; nil = unknown): the spike's
-- FxKit Look flies its ribbon / rings on it (FxKitOpts.pathAt).
export type Impact = {
	stage: "predict" | "echo" | "remote",
	kind: string,
	pos: Vector3,
	vOut: Vector3?,
	tier: FeedbackMath.ImpactTier,
	layers: FeedbackMath.Layers,
	marker: number?,
	scale: number,
	path: Trajectory.Trajectory?,
}
ContactFeedback.Impact = Signal.new() :: Signal.Signal<Impact>

local rally = RallyAudio.new() -- T-199: this rally's touches (the crowd that builds)
local rallyScale = 1 -- T-199: RallyAudio.sizeScale of the rally's intensity

-- The local viewer for a touch by `toucher` at `pos` (FeedbackMath.viewerOf by court side; no character = spectator).
local function viewerAt(toucher: number?, pos: Vector3): FeedbackMath.Viewer
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local mySide = if root and root:IsA("BasePart") then Court.sideOf(root.Position) else nil
	return FeedbackMath.viewerOf(toucher, Players.LocalPlayer.UserId, Court.sideOf(pos), mySide)
end

local function cameraDistance(pos: Vector3): number
	local camera = Workspace.CurrentCamera
	return if camera then (camera.CFrame.Position - pos).Magnitude else 0
end

-- T-188 part C: resolve and publish one impact (`grade` = our own graded press / echo; nil for anyone else's).
local function publish(
	stage: "predict" | "echo" | "remote",
	kind: string,
	pos: Vector3,
	vOut: Vector3?,
	grade: string?,
	viewer: FeedbackMath.Viewer,
	layers: FeedbackMath.Layers,
	perfect: boolean?,
	path: Trajectory.Trajectory?
)
	local speed = if vOut then vOut.Magnitude else 0
	local tier = FeedbackMath.impactTier(
		kind,
		speed,
		grade,
		viewer == "own",
		cameraDistance(pos),
		viewer == "teammate"
	)
	if tier == nil then
		return
	end
	ContactFeedback.Impact:Fire({
		stage = stage,
		kind = kind,
		pos = pos,
		vOut = vOut,
		tier = tier,
		layers = layers,
		marker = FeedbackMath.publicMarker(kind, if perfect == true then "perfect" else nil, viewer),
		scale = rallyScale,
		path = path,
	})
end

local folder: Folder
local sounds: { Sound } = {}
local soundAttachments: { Attachment } = {}
local nextSound = 1
local breathSounds: { Sound } = {} -- T-055, only created when Config.Feedback.RechargeBreathSoundId is set
local breathAttachments: { Attachment } = {}
local nextBreath = 1
local puffs: { Puff } = {}
local nextPuff = 1
local emitterAttachment: Attachment
local emitter: ParticleEmitter
local calloutSounds: { [string]: Sound } = {} -- T-187 item 7: one 2D Sound per callout SoundId (made in Init)
local played = FeedbackMath.newPlayed()
local rng = Random.new() -- T-189 part C: the thump's +-0.5 st jitter and the layers' take picks
local ballPath: Types.BallTrajectoryPayload? = nil -- T-189 part C: the last broadcast path (the incoming speed)
local lastTouchKind: string? = nil -- T-189 part C: the last touch, for the kill-near shake on its first bounce
local lastTouchPower: number? = nil
local bouncedSince = true
local active = 0 -- puffs currently animating (render skips work when 0)

local function playSound(pos: Vector3, volume: number, pitch: number)
	if volume <= 0 then
		return
	end
	local i = nextSound
	nextSound = nextSound % #sounds + 1
	local sound = sounds[i]
	soundAttachments[i].WorldPosition = pos
	sound.Volume = volume
	sound.PlaybackSpeed = pitch
	sound.TimePosition = 0
	sound:Play()
end

-- T-187 item 2: the puff (and its particles) sit behind the ball, along -vOut (FeedbackMath.puffCentre), never on it.
-- No vOut (the replay's recorded touches): away from the camera.
-- T-199: `scale` = the rally's feedback size (1 for the replay).
local function playPuff(pos: Vector3, kind: string, vOut: Vector3?, scale: number)
	if not ClientSettings.get("ContactEffect") then
		return
	end
	local camera = Workspace.CurrentCamera
	local centre = FeedbackMath.puffCentre(pos, vOut, kind, if camera then camera.CFrame.LookVector else nil)
	local from, to = FeedbackMath.puffSizes(kind)
	from, to = from * scale, to * scale
	local puff = puffs[nextPuff]
	nextPuff = nextPuff % #puffs + 1
	if puff.start < 0 then
		active += 1
	end
	puff.start, puff.from, puff.to = os.clock(), from, to
	puff.part.Size = Vector3.one * from
	puff.part.CFrame = CFrame.new(centre)
	puff.part.Transparency = FB.PuffStartTransparency
	if FB.ParticlesOn then
		emitterAttachment.WorldPosition = centre
		emitter:Emit(FB.ParticleCount)
	end
end

local function master(): number
	local v = ClientSettings.get("SoundVolume")
	return if type(v) == "number" then v else 0
end

local function render()
	if active == 0 then
		return
	end
	local now = os.clock()
	for _, puff in puffs do
		if puff.start >= 0 then
			local t = (now - puff.start) / FB.PuffTime
			if t >= 1 then
				puff.start = -1
				puff.part.Transparency = 1
				active -= 1
			else
				local e = 1 - (1 - t) * (1 - t) -- Quad Out
				puff.part.Size = Vector3.one * (puff.from + (puff.to - puff.from) * e)
				puff.part.Transparency = FB.PuffStartTransparency + (1 - FB.PuffStartTransparency) * e
			end
		end
	end
end

-- T-087: muted while the replay is open (the live game is hidden); ReplayTouch plays the replay's own touches.
local muted = false

function ContactFeedback:SetMuted(on: boolean)
	muted = on
	if on then
		SpikeFx:ClearAll("replay") -- T-194 part 2: the live spike effects go with the live game
		StillpointFx:ClearAll("replay") -- T-194 part 3
	end
end

-- T-189 part C: a sound with the main layer's fallback: the bank's take, or the built-in thump until it is uploaded.
local function playBank(bank: string, pos: Vector3, volume: number, pitch: number)
	if not SfxPlayer:Play(bank, pos, volume, pitch) then
		playSound(pos, volume, pitch)
	end
end

-- T-189 part C: the touch's outgoing power 0..1 (the spike's: FeedbackMath.spikePower of |vOut|; every other kind 0);
-- nil without a vOut (the replay's recorded touches keep the flat thump).
local function powerOf(kind: string, vOut: Vector3?): number?
	if vOut == nil then
		return nil
	end
	return if kind == "Spike" then FeedbackMath.spikePower(vOut.Magnitude) else 0
end

-- T-189 part C: is this block a stuff? (FeedbackMath.blockOutcome with the blocker's facing: its root when we can see
-- it, else toward the net from the touch's side.)
local function stuffed(kind: string, toucher: number?, pos: Vector3, vOut: Vector3?): boolean
	if kind ~= "Block" or vOut == nil then
		return false
	end
	local player = if toucher then Players:GetPlayerByUserId(toucher) else nil
	local root = player and player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	local look = if root and root:IsA("BasePart")
		then root.CFrame.LookVector
		else Vector3.new(if Court.sideOf(pos) == "A" then 1 else -1, 0, 0)
	return FeedbackMath.blockOutcome(vOut, look, nil) == "stuff"
end

-- The kind's layered contact sound at `pos` (T-189 part C; `incoming` studs/s, `grade` only on an own touch that plays
-- whole on its echo, `stuff` a stuff block).
local function touchSoundNow(
	kind: string,
	pos: Vector3,
	power: number?,
	incoming: number?,
	grade: string?,
	stuff: boolean,
	own: boolean,
	scale: number
)
	local jitter = rng:NextNumber(-1, 1)
	local volume, pitch = FeedbackMath.touchSound(kind, master(), power, incoming, grade, jitter)
	volume = math.min(volume * scale, math.max(volume, 1)) -- T-199: bigger with the rally, never past full
	local layers = SfxMath.contactLayers(kind, power, incoming, stuff, own)
	if #layers == 0 then
		playSound(pos, volume, pitch) -- a kind without a bank keeps the plain thump
	end
	local spread = Config.Feedback.Tiers.SpreadSemitones
	for _, layer in layers do
		if layer.main then
			playBank(layer.bank, pos, volume, pitch)
		else
			local st = rng:NextNumber(-1, 1) * spread
			-- T-199: a Crowd layer (the stuff's roar) takes the master on its group (SfxMath.groupVolume), not twice
			local bankSpec = (Config.Audio.Banks :: any)[layer.bank]
			local m = if bankSpec and bankSpec.Group == "Crowd" then 1 else math.clamp(master(), 0, 1)
			SfxPlayer:Play(layer.bank, pos, (layer.volume or 0) * m, 2 ^ (st / 12))
		end
	end
	if SfxMath.ducks(kind, power, stuff) then
		SfxPlayer:Duck()
	end
end

-- T-194 part 2: a spike plays SpikeFx's layered impact instead of the puff once its textures are uploaded (own = the
-- local player's spike: the hitter's screen); before that, and for every other kind, the puff as before.
-- T-189 part C: `incoming` / `grade` / `stuff` tier the sound (nil for the replay).
-- T-188 part A: `viewed` = a live touch the caller publishes on ContactFeedback.Impact right after: once SpikeFx draws
-- its kind (SpikeFx:Draws), the Impact view is its only effect (no puff, no second spike impact).
local function touchNow(
	kind: Types.TouchKind,
	pos: Vector3,
	vOut: Vector3?,
	own: boolean?,
	incoming: number?,
	grade: string?,
	stuff: boolean?,
	scale: number?,
	viewed: boolean?
)
	touchSoundNow(kind, pos, powerOf(kind, vOut), incoming, grade, stuff == true, own == true, scale or 1)
	if viewed == true and not muted and SpikeFx:Draws(kind) then
		return
	end
	if kind == "Spike" and SpikeFx:Impact(pos, vOut, own == true) then
		return
	end
	playPuff(pos, kind, vOut, scale or 1)
end

-- T-087: a recorded touch played back by the replay (plays while muted).
function ContactFeedback:ReplayTouch(kind: Types.TouchKind, pos: Vector3)
	touchNow(kind, pos)
end

-- T-199: a crowd sound (Crowd group: the master is on the group) at its bank's own volume.
local function playCrowd(bank: string)
	local spec = (Config.Audio.Banks :: any)[bank]
	if spec then
		SfxPlayer:Play(bank, nil, spec.Volume, 1)
	end
end

-- T-199: a new rally (the serve toss): intensity 0, the bed eases back down.
local function resetRally()
	RallyAudio.reset(rally)
	rallyScale = 1
	SfxPlayer:SetBed(RallyAudio.bedGain(0))
end

-- T-199: one live touch: the rally's intensity, the bed, and the swell when it first gets loud.
local function rallyTouch(vOut: Vector3?, serve: boolean)
	local i, swell = RallyAudio.touch(rally, if vOut then vOut.Magnitude else nil, serve)
	rallyScale = RallyAudio.sizeScale(i)
	SfxPlayer:SetBed(RallyAudio.bedGain(i))
	if swell then
		playCrowd("CrowdSwell")
	end
end

-- A touch at `pos` sending the ball off at `vOut` (the new path's v0): the kind's thump at `pos`, the puff behind the ball.
-- `own` = the local player's touch (T-194: the spike's own-screen layers).
-- T-189 part C: `incoming` (studs/s), `grade` and `stuff` tier the sound when the caller knows them.
-- T-199: `serve` = the serve's own contact (RallyAudio.isServeTouch): the rally starts at 0 instead of counting it.
-- T-188 part A: `viewed` (internal) = the caller publishes the touch on Impact next (touchNow).
local function touchLive(
	kind: Types.TouchKind,
	pos: Vector3,
	vOut: Vector3?,
	own: boolean?,
	incoming: number?,
	grade: string?,
	stuff: boolean?,
	serve: boolean?,
	viewed: boolean
)
	if muted then
		return
	end
	rallyTouch(vOut, serve == true)
	touchNow(kind, pos, vOut, own, incoming, grade, stuff, rallyScale, viewed)
	lastTouchKind, lastTouchPower, bouncedSince = kind, powerOf(kind, vOut), false
end

-- (Not published: a caller with no Impact view. The practice ball uses ContactFeedback:PracticeTouch, T-262.)
function ContactFeedback:Touch(
	kind: Types.TouchKind,
	pos: Vector3,
	vOut: Vector3?,
	own: boolean?,
	incoming: number?,
	grade: string?,
	stuff: boolean?,
	serve: boolean?
)
	touchLive(kind, pos, vOut, own, incoming, grade, stuff, serve, false)
end

-- T-189 part C: our own touch moves our camera (shake, FOV punch, push kick; CameraController:Impact). Not in replay.
local function ownCamera(kind: string, vOut: Vector3?, incoming: number?, stuff: boolean, jumpServe: boolean?)
	if muted then
		return
	end
	CameraController:Impact(kind, powerOf(kind, vOut), incoming, stuff, jumpServe)
end

-- The local player's predicted touch (BallRenderer:Predict): play now, skip the server's echo of `clientTime`.
-- T-188 part C: our presses that anti-mash capped (ActionController), by request time: their echo is capped too.
local mashed: { [number]: boolean } = {}

function ContactFeedback:MarkMashed(clientTime: number)
	for t in mashed do
		if clientTime - t > Config.Ball.PredictionTimeout then
			mashed[t] = nil
		end
	end
	mashed[clientTime] = true
end

-- T-188 part C: the input frame's layer is neutral (no grade yet: FeedbackMath.confirmLayers "predict").
-- R-204: `incoming` = the ball's speed at the prediction's contact (BallRenderer:Predict: ReceiveRecoil.incomingSpeed of
-- the path drawn before the swap at startAt, the same number ActionController gives the recoil pose and the hold).
function ContactFeedback:Predicted(
	kind: Types.TouchKind,
	pos: Vector3,
	clientTime: number,
	vOut: Vector3?,
	incoming: number?,
	path: Trajectory.Trajectory? -- T-271 item 2: the predicted path (BallRenderer:Predict's traj)
)
	FeedbackMath.remember(played, clientTime)
	local stuff = stuffed(kind, Players.LocalPlayer.UserId, pos, vOut)
	-- T-199: our own jump serve has no serve flag yet: the ball on a toss path makes it the serve
	local serve = RallyAudio.isServeTouch(kind, nil, if ballPath then ballPath.kind else nil)
	touchLive(kind, pos, vOut, true, incoming, nil, stuff, serve, true)
	ownCamera(kind, vOut, incoming, stuff, nil)
	if not muted then
		-- R-222: a jump serve shows the jump-serve rows (FeedbackMath.impactKind), not the spike's
		local impact = FeedbackMath.impactKind(kind, serve)
		-- A-268: a block publishes its own predicted outcome (stuff / soft); the echo's graded stage decides it
		local layers = FeedbackMath.confirmLayers("predict")
		publish(
			"predict",
			impact,
			pos,
			vOut,
			FeedbackMath.blockGrade(kind, nil, stuff),
			"own",
			layers,
			nil,
			path
		)
	end
end

-- T-262: our touch on the practice ball (BallRenderer:PracticeTouch; local, never sent, no echo). Plays like a predicted
-- match touch (touchLive with `viewed`: no puff / no SpikeFx:Impact once SpikeFx draws the kind) and publishes both of
-- its Impact stages now (FeedbackMath.practiceStages): the predict layers, then the graded echo layers with `grade` (the
-- grade the same press earns in a match, ActionController's predictGrade). `prevKind` = the drawn path's kind before
-- this touch (a spike off the practice toss is the jump serve); `incoming` = the ball's speed at the contact.
function ContactFeedback:PracticeTouch(
	kind: Types.TouchKind,
	pos: Vector3,
	vOut: Vector3?,
	grade: string?,
	prevKind: string?,
	incoming: number?,
	impact: string?, -- T-269: FxStage's Impact kind when it isn't the touch's own (a Dig); nil = impactKind's
	path: Trajectory.Trajectory? -- T-271 item 2: the practice path launched (BallRenderer:PracticeTouch's traj)
)
	local stuff = stuffed(kind, Players.LocalPlayer.UserId, pos, vOut)
	local serve = RallyAudio.isServeTouch(kind, nil, prevKind)
	touchLive(kind, pos, vOut, true, incoming, nil, stuff, serve, true)
	if muted then
		return
	end
	for _, s in FeedbackMath.practiceStages(kind, grade, serve) do
		publish(
			s.stage,
			impact or s.kind,
			pos,
			vOut,
			FeedbackMath.blockGrade(kind, s.grade, stuff),
			"own",
			s.layers,
			nil,
			path
		)
	end
end

-- T-269 (FxStage, Studio only): ANOTHER player's touch at `pos` (BallRenderer:StageRemoteTouch): plays like the
-- onTrajectory branch for a touch that isn't ours (touchLive not own, no camera) and publishes the remote stage
-- `s` = FxStageMath.remoteStage (no grade, the predict layers, the public marker from its perfect flag) for `viewer`.
function ContactFeedback:StageRemote(
	kind: Types.TouchKind,
	pos: Vector3,
	vOut: Vector3?,
	s: FxStageMath.RemoteStage,
	viewer: FeedbackMath.Viewer,
	incoming: number?,
	path: Trajectory.Trajectory? -- T-271 item 2: the stand-in's launched path (BallRenderer:StageRemoteTouch's traj)
)
	local stuff = stuffed(kind, nil, pos, vOut)
	touchLive(kind, pos, vOut, false, incoming, nil, stuff, s.kind == "JumpServe" or kind == "Serve", true)
	if muted then
		return
	end
	publish(
		s.stage,
		s.kind,
		pos,
		vOut,
		FeedbackMath.blockGrade(kind, s.grade, stuff),
		viewer,
		s.layers,
		s.perfect,
		path
	)
end

-- T-187 item 4: the soft press tick (PressAck: an armed touch press, acknowledged on its own frame) at `pos` (our
-- root): the kind's thump sound, quieter and higher (FeedbackMath.pressTick). No puff: nothing was touched yet.
function ContactFeedback:PressTick(kind: string, pos: Vector3)
	if muted then
		return
	end
	local volume, pitch = FeedbackMath.pressTick(kind, master())
	playSound(pos, volume, pitch)
end

-- T-187 item 7: a whiff swish, a reject fizzle or a timing-grade blip (TouchCallout.sound). Not positional: it is
-- about our own press, so it plays the same wherever the camera is. Muted with the replay like every thump.
function ContactFeedback:CalloutSound(kind: TouchCallout.Sound, grade: string?)
	if muted then
		return
	end
	local volume, pitch, id = TouchCallout.sound(kind, grade :: any, master())
	local sound: Sound? = calloutSounds[id]
	if volume <= 0 or not sound then
		return
	end
	sound.Volume = volume
	sound.PlaybackSpeed = pitch
	sound.TimePosition = 0
	sound:Play()
end

-- A floor bounce of the dead ball with vertical impact speed `speed` (studs/s). Sound only.
function ContactFeedback:Bounce(pos: Vector3, speed: number)
	if muted then
		return
	end
	playBank("Bounce", pos, FeedbackMath.bounceVolume(speed, master()), FB.Bounce.Pitch)
	-- T-189 part C: the first floor bounce after a heavy spike within KillNearDistance of us: a light shake
	if not bouncedSince then
		bouncedSince = true
		if RallyAudio.landing(pos) == "justOut" then
			playCrowd("CrowdOhh") -- T-199: the crowd's "ohh" for a ball just out
		end
		local character = Players.LocalPlayer.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local amount =
				CameraMath.landTrauma(lastTouchKind, lastTouchPower, (root.Position - pos).Magnitude)
			if amount > 0 then
				CameraController:AddTrauma(amount)
			end
		end
	end
end

-- T-055: one Recharge breath at `pos` (a character's head; local and remote players). Only when
-- Config.Feedback.RechargeBreathSoundId is set (no built-in sound fits); quiet, pooled like the thumps.
function ContactFeedback:Breath(pos: Vector3)
	local id = FB.RechargeBreathSoundId
	if muted or id == "" or #breathSounds == 0 then
		return
	end
	local i = nextBreath
	nextBreath = nextBreath % #breathSounds + 1
	breathAttachments[i].WorldPosition = pos
	local sound = breathSounds[i]
	sound.Volume = FB.RechargeBreathVolume * math.clamp(master(), 0, 1)
	sound.TimePosition = 0
	sound:Play()
end

-- The drawn ball hit the net or the tape. Sound only.
-- T-199: `what` "tape" / "antenna" (the drawn ball crossed the net plane outside the crossing space; only a real hit
-- on the pole, RallyAudio.antennaHit) ping at RallyAudio.pingPitch(`speed`, the ball's speed there); a serve on the
-- tape also plays the let cord. "net" (or nil) = the net rattle as before.
function ContactFeedback:NetHit(pos: Vector3, what: ("net" | "tape" | "antenna")?, speed: number?)
	if muted then
		return
	end
	if what == "antenna" and not RallyAudio.antennaHit(pos) then
		return
	end
	local volume = FB.NetVolume * math.clamp(master(), 0, 1)
	if what == "tape" or what == "antenna" then
		local ping = Config.Audio.Banks.TapePing
		-- the ping's take, or (until it is uploaded) the built-in thump at the ping's pitch
		playBank("TapePing", pos, ping.Volume * math.clamp(master(), 0, 1), RallyAudio.pingPitch(speed))
		if what == "tape" and ballPath and ballPath.serve == true then
			SfxPlayer:Play("LetCord", pos, Config.Audio.Banks.LetCord.Volume * math.clamp(master(), 0, 1), 1)
		end
		return
	end
	playBank("NetRattle", pos, volume, FB.NetPitch)
end

local function onTrajectory(payload: Types.BallTrajectoryPayload?)
	local before = ballPath
	if payload then
		ballPath = payload
		if payload.kind == "Toss" or payload.kind == "JumpToss" then
			resetRally() -- T-199: a serve toss starts a new rally
		end
	end
	if payload and FeedbackMath.shouldPlayTouch(payload, Players.LocalPlayer.UserId, played) then
		local mine = payload.toucher == Players.LocalPlayer.UserId
		local incoming = ReceiveRecoil.incomingSpeed(before, payload.t0)
		local stuff = stuffed(payload.kind, payload.toucher, payload.p0, payload.v0)
		local serve =
			RallyAudio.isServeTouch(payload.kind, payload.serve, if before then before.kind else nil)
		touchLive(
			payload.kind,
			payload.p0,
			payload.v0,
			mine,
			incoming,
			if mine then payload.grade else nil,
			stuff,
			serve,
			true
		)
		if mine then
			-- an own touch with no prediction (a server-resolved block, a practice launch) moves our camera on its echo
			ownCamera(
				payload.kind,
				payload.v0,
				incoming,
				stuff,
				payload.serve == true and payload.kind == "Spike"
			)
		end
		if not muted then
			local viewer = viewerAt(payload.toucher, payload.p0)
			local own = viewer == "own"
			-- an own touch with no prediction (a practice launch, a server-resolved block) plays whole on its echo
			publish(
				if own then "echo" else "remote",
				FeedbackMath.impactKind(payload.kind, serve), -- R-222
				payload.p0,
				payload.v0,
				FeedbackMath.blockGrade(payload.kind, if own then payload.grade else nil, stuff), -- A-268
				viewer,
				if own then FeedbackMath.wholeLayers() else FeedbackMath.confirmLayers("predict"), -- T-188 part A
				payload.perfect,
				payload -- T-271 item 2: the broadcast path is the one drawn
			)
		end
	elseif
		payload
		and not muted
		and payload.toucher == Players.LocalPlayer.UserId
		and payload.requestTime ~= nil
	then
		-- T-188 part C: the echo of our predicted touch: the graded layers, the sparkle only if it came back in time
		local requestTime = payload.requestTime :: number
		local grade = FeedbackMath.mashEcho(payload.grade, mashed[requestTime] == true)
		mashed[requestTime] = nil
		-- A-268 (class K): the echo judges the stuff on the payload and wins on the graded stage
		local stuff = stuffed(payload.kind, payload.toucher, payload.p0, payload.v0)
		publish(
			"echo",
			FeedbackMath.impactKind(
				payload.kind,
				RallyAudio.isServeTouch(payload.kind, payload.serve, if before then before.kind else nil)
			), -- R-222
			payload.p0,
			payload.v0,
			FeedbackMath.blockGrade(payload.kind, grade, stuff),
			"own",
			FeedbackMath.confirmLayers("echo", GameClock.now() - requestTime), -- the clock touch requests are stamped on
			nil,
			payload -- T-271 item 2
		)
	end
end

local function makeAttachment(name: string): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	a.Parent = Workspace.Terrain
	return a
end

function ContactFeedback:Init()
	folder = Instance.new("Folder")
	folder.Name = "NetContactFeedback"
	folder.Parent = Workspace

	for i = 1, FB.SoundPool do
		local a = makeAttachment(`NetThump{i}`)
		local s = Instance.new("Sound")
		s.Name = "Thump"
		s.SoundId = THUMP_SOUND
		s.SoundGroup = SfxPlayer.group("Effects") -- T-189 part C
		s.RollOffMode = Enum.RollOffMode.InverseTapered
		s.RollOffMinDistance = FB.RollOffMinDistance
		s.RollOffMaxDistance = FB.RollOffMaxDistance
		s.Parent = a
		soundAttachments[i] = a
		sounds[i] = s
	end

	if FB.RechargeBreathSoundId ~= "" then
		for i = 1, FB.SoundPool do
			local a = makeAttachment(`NetBreath{i}`)
			local s = Instance.new("Sound")
			s.Name = "Breath"
			s.SoundGroup = SfxPlayer.group("Effects") -- T-189 part C
			s.SoundId = FB.RechargeBreathSoundId
			s.RollOffMode = Enum.RollOffMode.InverseTapered
			s.RollOffMinDistance = FB.RollOffMinDistance
			s.RollOffMaxDistance = FB.RollOffMaxDistance
			s.Parent = a
			breathAttachments[i] = a
			breathSounds[i] = s
		end
	end

	for _, id in { FB.Callout.SwishSoundId, FB.Callout.FizzleSoundId, FB.Callout.GradeSoundId } do
		if not calloutSounds[id] then
			local s = Instance.new("Sound")
			s.Name = "Callout"
			s.SoundGroup = SfxPlayer.group("Effects") -- T-189 part C
			s.SoundId = id
			s.Parent = folder -- a Folder, not a part: plays everywhere (2D)
			calloutSounds[id] = s
		end
	end

	for i = 1, FB.PuffPool do
		local p = Instance.new("Part")
		p.Name = `Puff{i}`
		p.Shape = Enum.PartType.Ball
		p.Anchored = true
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
		p.Material = Enum.Material.SmoothPlastic
		p.Color = Color3.new(1, 1, 1)
		p.Size = Vector3.one * FB.PuffStartSize
		p.Transparency = 1
		p.Parent = folder
		puffs[i] = { part = p, start = -1, from = FB.PuffStartSize, to = FB.PuffEndSize }
	end

	emitterAttachment = makeAttachment("NetPuffParticles")
	emitter = Instance.new("ParticleEmitter")
	emitter.Name = "Puff"
	emitter.Texture = PUFF_TEXTURE
	emitter.Color = ColorSequence.new(Color3.new(1, 1, 1))
	emitter.Transparency = NumberSequence.new(FB.ParticleStartTransparency, 1)
	emitter.Size = NumberSequence.new(FB.ParticleStartSize, FB.ParticleEndSize)
	emitter.Lifetime = NumberRange.new(FB.ParticleLifeTime)
	emitter.Speed = NumberRange.new(FB.ParticleSpeedMin, FB.ParticleSpeedMax)
	emitter.SpreadAngle = Vector2.new(FB.ParticleSpread, FB.ParticleSpread)
	emitter.Rate = 0
	emitter.LightEmission = 0
	emitter.Parent = emitterAttachment
end

function ContactFeedback:Start()
	Net.BallTrajectory().OnClientEvent:Connect(onTrajectory)
	-- T-188 part A: the views draw every published touch (SpikeFx: palette rows, graded layer, marker, own flash)
	ContactFeedback.Impact:Connect(function(imp: Impact)
		SpikeFx:Touch(imp)
	end)
	RunService.RenderStepped:Connect(PerfProbe.wrap("ContactFeedback.render", render))
end

return ContactFeedback
