--!strict
-- BallRenderer: draws the ball from the server's Trajectory every frame (T-006, ARCHITECTURE 3.2).
--
-- One local, anchored, non-colliding part. Each RenderStepped it is placed at
-- Trajectory.positionAt(traj, workspace:GetServerTimeNow()), clamped to the predicted landing point so a
-- landed ball rests on the floor (the plan's landing point is the ball centre, one radius up). Net bounces, tape
-- deflections and antenna-fault drops are predicted locally (see advance).
-- Hidden (parented to nil) while there is no trajectory.
-- With the LandingMarker setting (T-042 ClientSettings; default Config.Ball.ShowLandingMarker), a flat disc marks the predicted landing point while the ball is in flight.
--
-- T-017 client prediction: ActionController calls BallRenderer:Predict(traj, clientTime, kind) when the local player
-- sends a TouchRequest; the predicted path (same shared builder as the server, error 0) is drawn at once. Then:
--   * the server's answer (payload.requestTime == our clientTime, R-005) or the next BallTrajectory with
--     t0 >= the touch time (another touch that won) -> the
--     drawn ball blends from the prediction to it over Config.Ball.ReconcileTime (Reconcile.blend, smoothstep) and
--     logs "[NET] Reconcile <kind>: correction X studs";
--   * an older BallTrajectory (e.g. the server's net-bounce broadcast while the request is in flight) only
--     replaces the fallback path; the prediction stays drawn;
--   * TouchRejected for that clientTime, or no answer within Config.Ball.PredictionTimeout -> blend back to the
--     server's path the same way.
-- R-072 other actors' touches (bots, other players; payload.requestTime set) adopted while the ball is drawn in flight:
-- the drawn ball keeps where it was and moves with the new path from there, the offset decaying over
-- Config.Ball.ReconcileTime (Reconcile.offsetAt), on the drawn clock (see the R-072 follow-up below). It used to
-- switch at once: the path arrives ~VirtualLatency + replication after the contact, a 7-28 stud jump in Studio.
-- Bounces / tape / drops / launches / tosses (no requestTime) still switch at once; except a Stillpoint freeze's own
-- timeout / "left" drop (payload.freezeDrop, R-038 slice 5): it gets the same catch-up, so it starts at contactPos.
-- nil payload -> hide immediately.
--
-- T-020 dead ball: once the drawn track has landed (and no blend is running), the ball bounces and rolls locally
-- (DeadBall, cosmetic, no network traffic) starting from the trajectory's velocity at landTime. Any change of the
-- drawn track (next touch, practice launch, prediction) cancels it at once. The dead ball is never "in flight", so
-- it is not touchable and the landing marker stays hidden.

-- R-035 the local serve toss is predicted too: ActionController builds it with TouchMath.buildToss (the server's builder,
-- started at the press) and calls PredictToss, which draws it at once with no server path under it and hides our own
-- held ball (HeldBalls.ownTossOverride, until NetServeHold goes false). The server's toss echoes requestTime = our
-- clientTime -> "[NET] Reconcile Toss: correction X studs". A refusal (TouchRejected kind Toss / JumpToss, reason
-- toss_*) or the timeout cancels it: with no server path the prediction is hidden (Reconcile.tossCancelTarget) and the
-- held ball comes back, log "[NET] Prediction cancelled (rejected toss_not_grounded): hiding the predicted toss".

-- T-048 held serve ball (R-143: Players' characters and the bots' rigs in Workspace.NetBots): every character with the attribute NetServeHold = true gets a cosmetic ball drawn at its
-- TouchMath.serveCarryPoint (T-070: on the ServeHold pose's left palm), one pooled part per holder, removed when the
-- attribute goes false. The real ball is cleared by the server while someone holds. GetToucher tells ActionController
-- whose toss is in the air.

-- R-062 server-resolved block: the Block payload carries the spike it stopped (never broadcast on its own). The drawn
-- ball doesn't snap: from where it was drawn it follows BlockReveal's catch-up (contact -> entry on the spike if the
-- drawn ball hadn't crossed the net yet, then the block path; else straight onto the block path) over
-- Config.Ball.ResolvedBlockBlend, on a rendered clock that starts behind and ends at real time. The hitter's own
-- prediction is replaced the same way (the spike's requestTime is its answer). Hit tests keep drawTime (the drawn clock).

-- T-134 B practice ball (SelfToss): it exists only on this client. GivePracticeBall puts it in our hand (drawn as a held
-- ball like the serve's, BodyAnimator shows the ServeHold pose); TossPractice draws the toss as `drawn` with no server
-- path under it (practice = true, never pending, drawn on the real clock); PracticeTouch replaces it with our own touch
-- (ActionController's builders, error 0; nothing is sent). A new match ball path (onTrajectory, non-nil) ends it at once
-- ("rally") and is drawn as usual; a nil payload only clears the match path under it. Each frame SelfToss.ending ends it on
-- our serve hold, a respawn, or SelfToss.LandLinger after it landed; then the match path (if any) is drawn again.
-- Log: "[NET] Practice ball given" / "tossed (charge c, apex h)" / "<kind> (practice)" / "removed (<reason>)".

-- R-072 follow-up (A-064): the drawn ball runs on clock = now - drawDelay (BallTimebase). Another actor's touch sets
-- drawDelay to its lateness (arrival - contact, capped at Ball.RemoteDrawDelayMax), so the ball turns at the drawn
-- contact; it is at most Ball.RemoteDrawCatchUp x the time before the path could be within `near` of the local root
-- (every touchable ball is on the real clock; T-203 part 2: near = BallTimebase.near at the ball's speed there, the
-- own reach + one 30 fps frame, capped at Ball.RemoteDrawNear); out of reach it grows back toward the last lateness by at
-- most Ball.RemoteDrawSlowDown s/s (the next remote toucher sees the turn at its hands). The local player's prediction
-- and hide() reset it to 0. Hit tests report the drawn clock (GetBallTimes), which is `now` wherever they can hit. A
-- path that starts after the drawn clock (a server net bounce / tape / drop broadcast arriving sooner than the delay)
-- keeps drawing the path before it (`before`) until the drawn clock reaches its t0.

-- T-202 item 7 (the 3:15 PM Dec 5 rule: only where the ball is drawn): near a receive the ball PART is drawn up to
-- Anim.ReceiveContact.CheatMax (0.5 stud) off its path, onto the receiving body's forearms (BodyAnimator asks through
-- SetContactNudge: the platform's gap and the contact time for the drawn path), eased in over CheatLead before the
-- contact and released after the touch (ReceiveContact.nudgeStep: sideways gone in SideTime, exactly zero by
-- Ball.ReconcileTime or the path's next bounce / net hit / landing, whichever is sooner). `pathPos` is where the path
-- draws the ball, without the nudge: every hit test, catch-up offset, freeze hold and getter reads pathPos, never the
-- part, so the touch, its timing and what is sent are the same with the nudge on or off.

-- T-043: the drawn path's local net / tape hits and the dead ball's floor bounces play ContactFeedback thumps; Predict
-- plays the hitter's own touch at once. R-146: a net / tape hit or a dead ball's landing that repeats the last one
-- played (FeedbackMath.playOnce: within Feedback.SameEventTime s and SameEventDistance studs) stays silent, so the
-- server's answer drawn after the prediction already hit the net / landed doesn't thump again.

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local BallSim = require(ReplicatedStorage.Shared.BallSim)
local PerfProbe = require(ReplicatedStorage.Shared.PerfProbe)
local BallTimebase = require(ReplicatedStorage.Shared.BallTimebase)
local BlockReveal = require(ReplicatedStorage.Shared.BlockReveal)
local Config = require(ReplicatedStorage.Shared.Config)
local GameClock = require(ReplicatedStorage.Shared.GameClock)
local Court = require(ReplicatedStorage.Shared.Court)
local DeadBall = require(ReplicatedStorage.Shared.DeadBall)
local FeedbackMath = require(ReplicatedStorage.Shared.FeedbackMath)
local FreezePredict = require(ReplicatedStorage.Shared.FreezePredict)
local FxStageMath = require(ReplicatedStorage.Shared.FxStageMath)
local HeldBalls = require(ReplicatedStorage.Shared.HeldBalls)
local Net = require(ReplicatedStorage.Shared.Net)
local ReceiveContact = require(ReplicatedStorage.Shared.ReceiveContact)
local ReceiveRecoil = require(ReplicatedStorage.Shared.ReceiveRecoil)
local Reconcile = require(ReplicatedStorage.Shared.Reconcile)
local SelfToss = require(ReplicatedStorage.Shared.SelfToss)
local TouchMath = require(ReplicatedStorage.Shared.TouchMath)
local Trajectory = require(ReplicatedStorage.Shared.Trajectory)
local Tune = require(ReplicatedStorage.Shared.Tune)
local Types = require(ReplicatedStorage.Shared.Types)
local ClientSettings = require(script.Parent.Parent.ClientSettings)
local ContactFeedback = require(script.Parent.ContactFeedback)
local SpikeFx = require(script.Parent.SpikeFx)
local StillpointFx = require(script.Parent.StillpointFx)

-- Placeholder look (not gameplay values).
local BALL_COLOR = Color3.fromRGB(255, 220, 60)
local MARKER_COLOR = Color3.fromRGB(255, 80, 80)
local MARKER_TRANSPARENCY = 0.4
local MARKER_DIAMETER_SCALE = 1.5 -- marker disc diameter relative to the ball
local MARKER_THICKNESS = 0.05
local MARKER_LIFT = 0.03 -- above the floor/lines so it doesn't z-fight
-- T-030: the ground shadow sits at the marker's lift but is thinner, so its top face is just under the marker's
-- (no z-fighting) and still above the painted lines (top at LineWidth / 10 = 0.03).
local SHADOW_COLOR = Color3.fromRGB(0, 0, 0)
local SHADOW_THICKNESS = 0.03
local SHADOW_LIFT = 0.03
-- R-008: the earliest entry time sent for a path is this far after its t0 (the server calls t <= t0 stale).
local AFTER_START_EPSILON = 1e-3 -- s
local NET_X = 0 -- the net plane (Court.sideOf)

type Trajectory = Trajectory.Trajectory

-- A trajectory plus its landing / net plan; advance() replaces both in place as local net bounces etc. happen.
type Track = {
	traj: Trajectory,
	plan: BallSim.Plan,
	kind: Types.TouchKind, -- T-023: touch kind of the path (the server's payload.kind, or the predicted kind)
	toucher: number?, -- T-048: UserId of the toucher (payload.toucher; the local player for a prediction)
	shownAt: number, -- R-008: server time the client got this path (broadcast receipt / prediction)
	before: Track?, -- R-072 follow-up: drawn instead while the drawn clock is before traj.t0 (cleared once past it)
}

type Pending = {
	clientTime: number, -- the request time the server echoes (requestTime / TouchRejected.clientTime)
	startAt: number, -- R-171: where the drawn prediction starts (a late receive: the contact tau, before the request)
	kind: Types.TouchKind,
	sentAt: number, -- os.clock() when predicted
}

type Blend = {
	from: Track?, -- blend from this track's position (own prediction <-> server path)
	offset: Vector3?, -- R-072: or carry this offset (drawn - new path at the start), decaying to zero
	-- R-164: a remote touch's offset is split: `offset` = the part in the new path's vertical plane (ReconcileTime), `side` =
	-- the sideways rest off that plane, gone after Ball.SideCatchupFrames drawn frames (`frame` counts them). Position only.
	side: Vector3?,
	frame: number?,
	start: number, -- GameClock.localNow()
}

local BallRenderer = {}

-- R-006 playtest fix: explicit per-frame order. Plain RenderStepped connections run in an unspecified order, so the
-- action buffers could test last frame's ball segment (0.067 s stale at 15 fps) and expire a ball that had entered.
-- The ball is drawn first; ActionController (hit tests, buffers) binds at +1, HitboxVisualizer at +2.
BallRenderer.RenderPriority = Enum.RenderPriority.Camera.Value + 1

local ball: Part
local marker: Part
local shadow: Part -- T-030: parented once; hidden with Transparency 1
local authoritative: Track? = nil -- the server's latest path (locally advanced through net bounces etc.)
local drawn: Track? = nil -- what is drawn: `authoritative`, or a local prediction while `pending`
local pending: Pending? = nil
local predictSerial = 0 -- T-187 item 6: +1 each time a local prediction replaces the drawn path (BallRenderer:PredictSerial)
local blend: Blend? = nil
local inFlight = false
-- T-202 item 7: where the path draws the ball this frame (no contact nudge); the part = pathPos + the nudge.
local pathPos = Vector3.zero
local nudge = ReceiveContact.newNudge()
-- T-021: where the ball was drawn on the previous frame while in flight (nil if it wasn't), for swept hit tests.
local previousPos: Vector3? = nil
-- R-006: server times the current and previous drawn positions were computed for (the drawn clock: now - drawDelay).
local drawTime: number? = nil
local previousTime: number? = nil
-- R-046: the local character's root position on the current and previous drawn frames (same frames as `previousPos`
-- and the ball's current position), so hit tests can sweep the ball's move relative to a moving body
-- (TouchMath.relativeSegment). nil across a respawn (another root part).
local drawRoot: BasePart? = nil
local drawRootPos: Vector3? = nil
local previousRootPos: Vector3? = nil
-- T-020: the cosmetic dead-ball animation and the track it belongs to (cancelled when `drawn` changes).
local dead: DeadBall.State? = nil
local deadFor: Track? = nil
-- R-062: the catch-up of a server-resolved block and the track it belongs to (ignored once `drawn` changes).
local reveal: BlockReveal.Reveal? = nil
local revealFor: Track? = nil
-- R-072 follow-up: how far behind real time the ball is drawn (s); the last remote touch's capped lateness (what the
-- delay grows back toward, kept across rallies: it is a property of the connection); localNow of the last step.
local drawDelay = 0
local delayTarget = 0
local delayStepAt: number? = nil
-- T-232 (A-231 (b)): a remote touch whose echo kept the delay (BallTimebase.echo): the drawn ball turns at the drawn
-- contact `t0` (the old path is the track's `before`); from then the delay settles to `to` at RemoteDrawCatchUp s/s.
-- `turned` once the drawn clock passed t0 (any gap between the old path there and the new p0 blends like a catch-up).
type EchoTurn = { track: Track, t0: number, to: number, turned: boolean }
local echoTurn: EchoTurn? = nil

local function makePart(name: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Material = Enum.Material.SmoothPlastic
	return part
end

local function newTrack(traj: Trajectory, kind: Types.TouchKind, toucher: number?): Track
	return {
		traj = traj,
		plan = BallSim.plan(traj),
		kind = kind,
		toucher = toucher,
		shownAt = GameClock.now(),
	}
end

-- T-048: cosmetic held serve balls, one per holding character.
local HOLD_ATTRIBUTE = "NetServeHold"
local heldBalls: { [Model]: Part } = {}

-- R-143: every character that can hold the serve: the Players' characters and the bots' rigs (Workspace.NetBots;
-- ServeService:GiveBall sets NetServeHold on a bot's rig for its Bot.ServeDelay before the toss).
local function holdCandidates(): { Model }
	local list: { Model } = {}
	for _, p in Players:GetPlayers() do
		local character = p.Character
		if character then
			table.insert(list, character)
		end
	end
	local bots = Workspace:FindFirstChild("NetBots")
	if bots then
		for _, rig in bots:GetChildren() do
			if rig:IsA("Model") then
				table.insert(list, rig)
			end
		end
	end
	return list
end

local function holdRoot(character: Model): BasePart?
	local root = character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function isHolding(character: Model): boolean
	return character:GetAttribute(HOLD_ATTRIBUTE) == true
end

-- R-035: our toss is predicted, so our held ball is not drawn (HeldBalls.ownTossOverride) until the hold clears.
local ownTossOverride = false

-- T-134: the practice ball is in our hand / `drawn` is our practice ball (tossed or touched) / the character it was
-- given to (another character = a respawn).
local practiceHold = false
local practice = false
local practiceCharacter: Model? = nil

local function renderHeldBalls()
	local seen: { [Model]: boolean } = {}
	local own = Players.LocalPlayer.Character
	ownTossOverride = HeldBalls.ownTossOverride(ownTossOverride, own ~= nil and isHolding(own))
	local function drawsHeld(character: Model): boolean
		if practiceHold and character == own then
			return true -- T-134: our practice ball in the hand
		end
		return isHolding(character) and not (ownTossOverride and character == own)
	end
	for _, h in HeldBalls.holders(holdCandidates(), holdRoot, drawsHeld) do
		local character = h.character
		seen[character] = true
		local part = heldBalls[character]
		if not part then
			local newPart = ball:Clone()
			newPart.Name = "HeldBall"
			heldBalls[character] = newPart
			part = newPart
		end
		local held = part :: Part
		held.CFrame = CFrame.new(TouchMath.serveCarryPoint(h.root.CFrame)) -- T-070: on the left palm
		held.Parent = Workspace
	end
	for character, part in heldBalls do
		if not seen[character] then
			part:Destroy()
			heldBalls[character] = nil
		end
	end
end

-- R-146: the last net / tape thump and the last dead-ball landing that played. The hitter's prediction and the
-- server's answer are one path (a few ms apart), so the answer drawn after the prediction's net hit (or landing) would
-- play the same hit again one round trip later.
local netThump: FeedbackMath.EventMemo = { last = nil }
local landingThump: FeedbackMath.EventMemo = { last = nil }
-- R-146: the current dead ball's first floor contact repeats a landing that already played (stay silent on it).
local deadLandingRepeat = false

-- R-038 (A-110 §2): while a Stillpoint freeze is shown, the ball is drawn held at the freeze's contact point instead of
-- positionAt(path, GameClock.now()). The hold starts where the ball is drawn when the freeze shows (the hitter's own
-- prediction: at the press; others: at the attribute or Net.Freeze, whichever arrives first) and blends to the
-- server's contactPos over Ball.ReconcileTime (FreezePredict.retarget) when Net.Freeze brings it. So the hand-off (the
-- clock moving from the press to the server's instant) and the shifted path arriving in any order draw nothing new.
-- Drawn while GameClock.isFrozen(), or before the clock shows the freeze when Net.Freeze came first (until Net.Freeze
-- inactive). After the unfreeze it stays until the drawn clock (now - drawDelay) reaches `holdAt`, the frozen game
-- instant: a client drawing the ball behind real time (a remote touch's drawDelay) would otherwise draw the shifted
-- path drawDelay before the contact and fly the ball through it twice (FreezePredict.holdShown). Then the shifted path
-- is at contactPos at the drawn clock: nothing to blend.
local freezeHold: FreezePredict.Hold? = nil
local holdSawFrozen = false
local holdEnded = false -- Net.Freeze inactive arrived for this hold
local holdAt: number? = nil -- the frozen game instant (GameClock.now() on the last frozen frame)
local holdShown = false -- the hold draws the ball this frame (updateHold)
local heldLastFrame: Vector3? = nil -- where the hold drew the ball on the last frame (nil = it didn't)
-- R-038 slice 5 (A-112 §1): after the unfreeze the hold also waits for the freeze's end path (a pick, or the timeout /
-- "left" drop: the first authoritative path starting at holdAt or later), at most Ball.PredictionTimeout real seconds.
local holdEndSeen = false
local holdUnfrozeAt: number? = nil -- GameClock.realNow() on the first unfrozen frame after the hold saw the freeze
local holdCancels = 0 -- R-038 Pass: GameClock.cancelCount() when the hold started (a cancel since = no end path coming)

-- Predict net bounces / tape deflections / antenna drops locally (same deterministic BallSim as the server) so the
-- ball never visibly passes through the net while the server's broadcast is in transit; the broadcast replaces it
-- with an identical trajectory. Returns where the track's ball is at `now` and whether it is still in flight.
-- T-043: `audible` (only for the drawn track) plays the net / tape thump at the hit point.
local function advance(track: Track, now: number, audible: boolean?): (Vector3, boolean)
	local t, p = track.traj, track.plan
	local netTime = p.netTime
	if netTime and now >= netTime then
		t = BallSim.netBounce(t, netTime)
		p = BallSim.plan(t)
		if audible and FeedbackMath.playOnce(netThump, netTime, t.p0) then -- R-146: once per hit
			ContactFeedback:NetHit(t.p0, "net")
		end
	end
	local tapeTime = p.tapeTime
	if tapeTime and now >= tapeTime then
		local speed = Trajectory.velocityAt(t, tapeTime).Magnitude -- T-199: the ping's pitch
		t = BallSim.tapeDeflect(t, tapeTime)
		p = BallSim.plan(t)
		if audible and FeedbackMath.playOnce(netThump, tapeTime, t.p0) then -- R-146
			ContactFeedback:NetHit(t.p0, "tape", speed)
		end
	end
	local faultTime = p.faultTime
	if faultTime and now >= faultTime then
		local speed = Trajectory.velocityAt(t, faultTime).Magnitude -- T-199
		t = BallSim.dropAt(t, faultTime)
		p = BallSim.plan(t)
		-- T-199: the antenna ping (ContactFeedback keeps it to a real hit on the pole)
		if audible and FeedbackMath.playOnce(netThump, faultTime, t.p0) then
			ContactFeedback:NetHit(t.p0, "antenna", speed)
		end
	end
	track.traj, track.plan = t, p
	local flying = now < p.landTime
	return if flying then Trajectory.positionAt(t, now) else p.landPos, flying
end

-- R-072 follow-up: `advance` on the drawn clock, drawing the path before `track` while the clock is before its t0 (a
-- broadcast that starts later than the delayed clock). A path with nothing before it waits at its start point.
local function drawAt(track: Track, clock: number, audible: boolean?): (Vector3, boolean)
	local before = track.before
	if before then
		if clock < track.traj.t0 then
			return drawAt(before, clock, audible)
		end
		track.before = nil
	end
	return advance(track, math.max(clock, track.traj.t0), audible)
end

-- R-072 follow-up: the most the draw delay may be now (BallTimebase.limit): `traj` on the real clock from server time
-- `now` (clamped to t0 .. landTime) must not come into the local player's reach sooner than the delay can be removed,
-- and no drawn position up to `maxBack` s behind now may be in reach. math.huge-free: no character -> maxBack.
local AVAILABLE_STEP = 1 / 60 -- s between path samples (a 150 studs/s ball moves 2.5: inside near's one-30-fps-frame margin)
-- T-203 part 2 (A-195 addendum 2): MaxReach is read through Tune (a tuned hitbox widens it at once); paths not in
-- TuneList (Zone / WideGuard multipliers, Ball.Diameter) read Config.
local readConfig = BallTimebase.configReader(Config)
local function readTuned(path: string): number
	return if Tune.isListed(path) then Tune.get(path) else readConfig(path)
end
local function nearParams(gravity: number): BallTimebase.NearParams
	local B = Config.Ball
	return {
		reach = BallTimebase.maxReach(readTuned),
		radius = B.Diameter / 2,
		gravity = gravity, -- the path's own g
		close = Config.Movement.SprintSpeed,
		frame = 1 / 30,
		cap = B.RemoteDrawNear,
	}
end
local function limitFor(traj: Trajectory, landTime: number, now: number, maxBack: number): number
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local rootPos = if root and root:IsA("BasePart") then root.Position else nil
	local B = Config.Ball
	local function timeAt(s: number): number
		return math.clamp(now + s, traj.t0, math.max(landTime, traj.t0))
	end
	local function posAt(s: number): Vector3
		return Trajectory.positionAt(traj, timeAt(s))
	end
	-- T-203 part 2 (A-195 (a)): our own reach at the ball's speed there (one 30 fps frame of margin), <= RemoteDrawNear
	local params = nearParams(traj.gravity)
	local function nearAt(s: number): number
		return BallTimebase.near(Trajectory.velocityAt(traj, timeAt(s)).Magnitude, params)
	end
	local ahead = BallTimebase.ahead(
		posAt,
		rootPos,
		nearAt,
		Config.Movement.SprintSpeed,
		B.RemoteDrawDelayMax / B.RemoteDrawCatchUp,
		AVAILABLE_STEP
	)
	local behind = BallTimebase.behindFree(posAt, rootPos, nearAt, maxBack, AVAILABLE_STEP)
	return BallTimebase.limit(ahead, B.RemoteDrawCatchUp, behind)
end

-- The drawn clock at server time `now`.
local function drawClock(now: number): number
	return now - drawDelay
end

-- Draw `target` from now on, blending from whatever was drawn until now.
local function blendTo(target: Track)
	local from = drawn
	if from and from ~= target then
		blend = { from = from, start = GameClock.localNow() }
	end
	drawn = target
end

local function hide()
	authoritative, drawn, pending, blend = nil, nil, nil, nil
	ownTossOverride = false -- R-035: a cleared ball ends our toss prediction's override too
	dead, deadFor = nil, nil
	reveal, revealFor = nil, nil
	drawDelay = 0
	echoTurn = nil
	inFlight = false
	previousPos = nil
	nudge = ReceiveContact.newNudge() -- T-202 item 7: no ball, no nudge
	ball.Parent = nil
	marker.Parent = nil
	shadow.Transparency = 1
	SpikeFx:ClearAll("hidden") -- T-194 part 2: rally end / ball gone: impacts, wind-ups and the trail
	StillpointFx:ClearAll("hidden") -- T-194 part 3
end

-- R-062: draw `track` (a server-resolved block) from `drawnPos` via BlockReveal instead of snapping.
local function startReveal(track: Track, spike: BlockReveal.Spike, drawnPos: Vector3)
	blend = nil
	drawn = track
	local now = drawClock(GameClock.now()) -- R-072 follow-up: the reveal runs on the drawn clock
	local r = BlockReveal.plan(drawnPos, spike.traj, track.traj, now, NET_X, Config.Ball.ResolvedBlockBlend)
	reveal, revealFor = r, track
	print(
		string.format(
			"[NET] Resolved block reveal (%s): drawn ball %.2f studs from the net plane, lag %.3f s, offset %.2f studs, blend %.2f s",
			if r.viaSpike then "via the spike" else "from past the net",
			drawnPos.X - NET_X,
			r.lag,
			r.offset.Magnitude,
			r.duration
		)
	)
end

-- T-134: the practice ball goes; the match path (if any) is drawn again from its current point (no blend).
local function endPractice(reason: string) -- SelfToss.EndReason or "removed"
	if not (practice or practiceHold) then
		return
	end
	local wasDrawn = practice
	practice, practiceHold, practiceCharacter = false, false, nil
	print(`[NET] Practice ball removed ({reason})`)
	SpikeFx:ClearAll("practice") -- T-194 part 2 (L6)
	StillpointFx:ClearAll("practice") -- T-194 part 3
	if not wasDrawn then
		return
	end
	blend, reveal, revealFor, dead, deadFor = nil, nil, nil, nil, nil
	local auth = authoritative
	if auth then
		drawn = auth
	else
		hide()
	end
end

local function onTrajectory(payload: Types.BallTrajectoryPayload?)
	if payload == nil then
		if practice then
			authoritative = nil -- T-134: the match ball went away under our practice ball; ours stays
			return
		end
		hide()
		return
	end
	if practice or practiceHold then
		-- T-134: a rally starts (a new match ball path): the practice ball goes the moment it arrives
		endPractice(SelfToss.ending({
			serverPath = true,
			holdingServe = false,
			respawned = false,
			landTime = nil,
			now = GameClock.now(),
		}) or "rally")
	end
	local track = newTrack(
		Trajectory.new(payload.p0, payload.v0, payload.t0, payload.curves, payload.gravity, payload.drag),
		payload.kind,
		payload.toucher
	)
	-- R-062: a server-resolved block with a well-formed spike, while a ball is drawn in flight -> reveal from it.
	local spike = if payload.kind == "Block" and payload.serverResolved == true
		then BlockReveal.spikeFromPayload(payload.spike)
		else nil
	local drawnPos = if spike and inFlight and drawn and ball.Parent ~= nil then pathPos else nil
	authoritative = track
	if freezeHold and FreezePredict.isEndPath(payload.t0, holdAt) then
		holdEndSeen = true -- R-038 slice 5: the freeze's end path arrived; the hold may release
	end
	ball.Parent = Workspace
	local p = pending
	if not p then
		if spike and drawnPos then
			startReveal(track, spike, drawnPos)
			return
		end
		local wasDrawn = drawn
		-- R-038 slice 5 (A-112 §2): the freeze's own timeout / "left" drop is drawn from its start like a remote touch
		-- (its t0 is the frozen instant, so its first drawn point is contactPos, where the hold is).
		local freezeDrop = FreezePredict.catchesUp(payload.freezeDrop, drawClock(GameClock.now()), payload.t0)
		-- R-072: another actor's touch: no snap, catch up from where the ball is drawn. Also when the drawn path has
		-- landed since the contact (a low dig arrives after the old path reached the floor: Studio, every snap left).
		if
			(payload.requestTime ~= nil or freezeDrop)
			and wasDrawn
			and ball.Parent ~= nil
			and (inFlight or wasDrawn.plan.landTime > payload.t0)
		then
			-- R-072 follow-up: draw it `lateness` behind (less if the ball comes to the local player soon), so the drawn
			-- clock is at the contact and the ball turns there; the offset is what is left (delay changes, jitter).
			local now = GameClock.now()
			local lateness = now - payload.t0
			local B = Config.Ball
			delayTarget = BallTimebase.cap(lateness, B.RemoteDrawDelayMax)
			-- T-232 (A-231 (b)): the limit looks back over the delay the ball is drawn with now too (a kept delay
			-- must be out of our reach over its whole stretch; `adopt`'s value is the same as with delayTarget alone)
			local limit = limitFor(track.traj, track.plan.landTime, now, math.max(delayTarget, drawDelay))
			local prevDelay = drawDelay
			local kept
			drawDelay, kept = BallTimebase.echo(drawDelay, lateness, limit, B.RemoteDrawDelayMax)
			if kept and (freezeDrop or not inFlight) then
				-- a freeze's own drop keeps today's catch-up (its t0 is the frozen instant, R-038 slice 5)
				drawDelay, kept = BallTimebase.adopt(lateness, limit, B.RemoteDrawDelayMax), false
			end
			if kept then
				-- T-232: the drawn clock is before the contact and the ball is out of our reach: keep the delay, draw
				-- the old path until the drawn clock reaches t0 (the drawn contact), turn there, then settle.
				track.before = wasDrawn
				local settleTo = BallTimebase.adopt(lateness, limit, B.RemoteDrawDelayMax)
				echoTurn = { track = track, t0 = track.traj.t0, to = settleTo, turned = false }
				print(
					string.format(
						"[NET] Remote %s: turns at the drawn contact in %.3f s (%.3f s after the contact, drawn %.3f s behind; settles to %.3f)",
						payload.kind,
						track.traj.t0 - drawClock(now),
						lateness,
						prevDelay,
						settleTo
					)
				)
				drawn = track
				return
			end
			echoTurn = nil
			local offset = Reconcile.offsetFrom(pathPos, (drawAt(track, drawClock(now))))
			print(
				string.format(
					"[NET] Remote %s%s: catch-up %.2f studs, %.3f s after the contact, drawn %.3f s behind",
					payload.kind,
					if freezeDrop then " (freeze drop)" else "",
					offset.Magnitude,
					lateness,
					drawDelay
				)
			)
			-- R-164 (A-122): split in-plane / sideways of the new path where the drawn ball joins it (drawn clock unchanged)
			local along, side =
				Reconcile.splitOffset(offset, Trajectory.velocityAt(track.traj, drawClock(now)))
			blend = { offset = along, side = side, frame = 0, start = GameClock.localNow() }
			drawn = track
			return
		end
		blend = nil
		-- Nothing predicted (bounces, tape, drops, launches, tosses): switch at once. R-072 follow-up: a path that starts
		-- after the drawn clock (a net bounce broadcast arriving sooner than drawDelay) waits behind the drawn one.
		-- R-208 (1): only while the old ball is drawn in flight; after it landed the new path starts on time (a resting
		-- `before` would draw the dead ball at the new path's landing point).
		local flying = wasDrawn ~= nil and inFlight
		local now = GameClock.now()
		drawDelay = BallTimebase.startDelay(drawDelay, now - track.traj.t0, flying)
		if flying and drawClock(now) < track.traj.t0 then
			track.before = wasDrawn
		end
		drawn = track
		return
	end
	-- R-005: our answer is recognised by the echoed request time, not by t0 (the server clamps t0 to its clock, so
	-- with clock skew it can be slightly before our clientTime). R-062: or our spike that the server blocked.
	local isOurAnswer = payload.requestTime == p.clientTime
		or (spike ~= nil and spike.requestTime == p.clientTime)
	if Reconcile.keepPrediction(isOurAnswer, payload.t0, p.startAt, payload.undoable) then
		-- older than our touch (e.g. a net bounce broadcast in transit), or (R-243) a net / tape / antenna event our
		-- touch may still undo on the server (T-268 T2): keep drawing the prediction. `authoritative` is already this
		-- payload, so a reject / timeout (cancelPrediction) blends to it.
		if payload.undoable == true and payload.t0 >= p.startAt - Reconcile.SAME_TIME_EPSILON then
			print(
				string.format(
					"[NET] Holding prediction over an undoable %s event at t0 %.3f (T-268 T2)",
					payload.kind,
					payload.t0
				)
			)
		end
		return
	end
	-- The server's answer (or another touch that won): blend from the prediction to it.
	pending = nil
	local now = drawClock(GameClock.now()) -- = now: Predict reset the delay
	local serverPos = drawAt(track, now)
	local predicted = drawn
	if predicted then
		local predictedPos = drawAt(predicted, now)
		print(
			string.format(
				"[NET] Reconcile %s%s: correction %.3f studs, reply after %.3f s",
				payload.kind,
				if isOurAnswer then "" else " (another touch won)",
				(serverPos - predictedPos).Magnitude,
				os.clock() - p.sentAt
			)
		)
	end
	if spike and drawnPos then
		startReveal(track, spike, drawnPos)
		return
	end
	blendTo(track)
end

local function cancelPrediction(reason: string)
	if not pending then
		return
	end
	pending = nil
	ownTossOverride = false -- R-035: a cancelled toss gives the held ball back
	local auth = authoritative
	if Reconcile.tossCancelTarget(auth ~= nil) == "hide" then
		-- R-035: no server path under the prediction (a predicted toss): no ghost ball stays drawn
		print(`[NET] Prediction cancelled ({reason}): hiding the predicted toss`)
		hide()
		return
	end
	print(`[NET] Prediction cancelled ({reason}): blending back to the server path`)
	if auth then
		blendTo(auth)
	end
end

local function onRejected(payload: Types.TouchRejectedPayload)
	local p = pending
	if p and p.clientTime == payload.clientTime then
		cancelPrediction(`rejected {payload.reason}`)
	end
end

-- T-087: while the replay is open the live ball, marker, shadow and held balls are hidden locally
-- (LocalTransparencyModifier; the live state keeps running underneath, so closing shows it at once).
local hidden = false
-- T-270: FxStage's floor_noball camera hides the ball the same way (the effect alone), without the replay's ClearAll.
local stageHidden = false

local function applyHidden()
	local m = if hidden or stageHidden then 1 else 0
	ball.LocalTransparencyModifier = m
	marker.LocalTransparencyModifier = m
	shadow.LocalTransparencyModifier = m
	for _, part in heldBalls do
		part.LocalTransparencyModifier = m
	end
end

local function startHold(): FreezePredict.Hold?
	if not freezeHold and drawn and ball.Parent ~= nil then
		freezeHold = FreezePredict.hold(pathPos)
		holdSawFrozen, holdEnded, holdAt = false, false, nil
		holdEndSeen, holdUnfrozeAt = false, nil
		holdCancels = GameClock.cancelCount()
	end
	return freezeHold
end

-- Ends the hold at drawn clock `clock`; `natural` = how far the drawn clock may move in one frame. If the hold drew the
-- ball last frame and the clock jumped past the held instant (a cancelled prediction: from the press to now; a pick
-- whose end lands one way late), the drawn ball carries the offset to its path and lets it decay over
-- Ball.ReconcileTime (R-072 blend) instead of snapping. The path's own motion since the instant (at most one frame) is
-- not blended: an accepted freeze's shifted path is at the held point there, offset ~0, nothing to blend (and a blend a
-- remote touch set while the hold drew the ball is dropped: the hold owned the drawn position).
local function releaseHold(clock: number, natural: number)
	local at = holdAt
	freezeHold, holdAt, holdShown = nil, nil, false
	local from, track = heldLastFrame, drawn
	heldLastFrame = nil
	if from and track and ball.Parent ~= nil then
		-- T-196: the ball leaves the hold: the Stillpoint release burst when it is the pick's spike (once per freeze)
		StillpointFx:Leave(
			from,
			track.kind,
			track.traj.v0,
			track.toucher == Players.LocalPlayer.UserId,
			FreezePredict.cancelledSince(holdCancels, GameClock.cancelCount())
		)
		local ref = FreezePredict.releaseRef(clock, at, natural)
		local offset = Reconcile.offsetFrom(from, (drawAt(track, ref)))
		if offset.Magnitude > FreezePredict.HoldEpsilon then
			blend = { offset = offset, start = GameClock.localNow() }
			print(
				string.format(
					"[NET] Freeze released: ball blends %.2f studs back to its path",
					offset.Magnitude
				)
			)
		else
			blend = nil
		end
	end
end

-- This frame's hold decision at drawn clock `clock`; releases the hold once it stops drawing the ball after the freeze.
-- `natural`: the drawn clock's largest step since the last render (the drawn clock runs at <= 1 + RemoteDrawCatchUp,
-- BallTimebase).
local function updateHold(clock: number, natural: number)
	if not freezeHold then
		holdShown = false
		return
	end
	local frozen = GameClock.isFrozen()
	holdSawFrozen = holdSawFrozen or frozen
	if frozen then
		holdAt = GameClock.now()
	end
	holdEndSeen = holdEndSeen or FreezePredict.cancelledSince(holdCancels, GameClock.cancelCount())
	local since = 0
	if holdSawFrozen and not frozen then
		local real = GameClock.realNow()
		local at = holdUnfrozeAt or real
		holdUnfrozeAt = at
		since = real - at
	end
	holdShown = FreezePredict.holdShown(frozen, holdSawFrozen, holdEnded, clock, holdAt)
		or FreezePredict.awaitsEnd(frozen, holdSawFrozen, holdEndSeen, since, Config.Ball.PredictionTimeout)
	if not holdShown and (holdSawFrozen or holdEnded) then
		releaseHold(clock, natural)
	end
end

-- The drawn clock's largest step since the last render, for the event handlers (they run between frames).
local function sinceRender(): number
	local at = delayStepAt
	return if at then math.max(0, GameClock.localNow() - at) * (1 + Config.Ball.RemoteDrawCatchUp) else 0
end

local function onFreezeChanged(frozen: boolean)
	if frozen then
		holdEnded = false
		if FreezePredict.isNewFreeze(freezeHold ~= nil, holdUnfrozeAt) then
			-- R-208 (2): a new freeze in the last hold's tail: restart its freeze fields, keep the held point (no jump)
			holdSawFrozen, holdAt = false, nil
			holdEndSeen, holdUnfrozeAt = false, nil
			holdCancels = GameClock.cancelCount()
		end
		startHold()
		return
	end
	updateHold(drawClock(GameClock.now()), sinceRender())
end

local function onFreezeEvent(payload: Types.FreezePayload)
	if type(payload) ~= "table" then
		return
	end
	if payload.active ~= true then
		holdEnded = true
		updateHold(drawClock(GameClock.now()), sinceRender())
		return
	end
	local target = payload.contactPos
	local h = startHold()
	if h and typeof(target) == "Vector3" then
		freezeHold = FreezePredict.retarget(h, target, GameClock.realNow(), Config.Ball.ReconcileTime)
	end
end

-- The held ball's position this frame (after updateHold), or nil when not holding.
local function heldPos(): Vector3?
	local h = freezeHold
	if not h or not holdShown then
		return nil
	end
	return FreezePredict.holdSample(h, GameClock.realNow(), Config.Ball.ReconcileTime)
end

-- T-134: the per-frame end rules (SelfToss.ending) while a practice ball exists.
local function checkPractice()
	if not (practice or practiceHold) then
		return
	end
	local own = Players.LocalPlayer.Character
	local track = drawn
	local reason = SelfToss.ending({
		serverPath = false, -- onTrajectory ends it the moment a match path arrives
		holdingServe = own ~= nil and isHolding(own),
		respawned = own ~= practiceCharacter,
		landTime = if practice and track then track.plan.landTime else nil,
		now = GameClock.now(),
	})
	if reason then
		endPractice(reason)
	end
end

-- The landing marker (in flight) and the ball's shadow for the ball drawn at `pos` on `track`.
local function placeMarks(track: Track, pos: Vector3)
	if inFlight and ClientSettings.get("LandingMarker") then
		local landPos = track.plan.landPos
		local floorPoint = Vector3.new(landPos.X, Court.FLOOR_Y + MARKER_LIFT, landPos.Z)
		marker.CFrame = CFrame.new(floorPoint) * CFrame.Angles(0, 0, math.pi / 2)
		marker.Parent = Workspace
	else
		marker.Parent = nil
	end

	if ball.Parent ~= nil and ClientSettings.get("BallShadow") then
		local diameter, transparency = BallSim.shadow(pos.Y - BallSim.floorContactY())
		shadow.Size = Vector3.new(SHADOW_THICKNESS, diameter, diameter)
		shadow.CFrame = CFrame.new(pos.X, Court.FLOOR_Y + SHADOW_LIFT, pos.Z)
			* CFrame.Angles(0, 0, math.pi / 2)
		shadow.Transparency = transparency
	else
		shadow.Transparency = 1
	end
end

-- T-202 item 7: the contact nudge for the ball drawn on `track` at drawn clock `clock` (ReceiveContact.nudgeStep). The
-- release must be over before the path's next bounce / net hit / landing: the time to it, in real seconds at the drawn
-- clock's fastest rate. Zero (and no work) while no body asks and nothing is being released.
local function contactNudge(track: Track, clock: number, frame: number, flying: boolean): Vector3
	if nudge.key == nil and not nudge.live and nudge.rel == nil then
		return Vector3.zero
	end
	local plan = track.plan
	local t = math.max(clock, track.traj.t0)
	local nextEvent = plan.landTime
	local netTime, tapeTime, faultTime = plan.netTime, plan.tapeTime, plan.faultTime
	if netTime and netTime > t then
		nextEvent = math.min(nextEvent, netTime)
	end
	if tapeTime and tapeTime > t then
		nextEvent = math.min(nextEvent, tapeTime)
	end
	if faultTime and faultTime > t then
		nextEvent = math.min(nextEvent, faultTime)
	end
	local R = Config.Anim.ReceiveContact
	local p: any = {
		CheatMax = readTuned("Anim.ReceiveContact.CheatMax"),
		CheatLead = R.CheatLead,
		SideTime = R.SideTime,
		AlongDecay = R.AlongDecay,
	}
	return ReceiveContact.nudgeStep(
		nudge,
		track.traj,
		clock,
		frame,
		GameClock.localNow(),
		flying,
		Trajectory.velocityAt(track.traj, t),
		(nextEvent - t) / (1 + Config.Ball.RemoteDrawCatchUp),
		Config.Ball.ReconcileTime,
		p
	)
end

local function render()
	checkPractice()
	renderHeldBalls()
	applyHidden()
	local p = pending
	if p and os.clock() - p.sentAt > Config.Ball.PredictionTimeout then
		cancelPrediction("timeout")
	end
	local track = drawn
	if not track then
		inFlight = false
		previousPos = nil
		delayStepAt = nil -- R-072 follow-up: no regrowth across a hidden stretch
		freezeHold, holdShown, heldLastFrame = nil, false, nil -- R-038: no ball, nothing to hold
		shadow.Transparency = 1
		return
	end
	if deadFor ~= track then
		dead, deadFor = nil, nil
	end
	-- R-072 follow-up: the delay drops to 0 before the ball can be in reach and grows back slowly toward delayTarget
	-- while it can't (not while our own prediction is drawn). Read on the real-clock path (ahead of the drawn ball on
	-- approach; no feedback from the drawn clock's own speed).
	local realNow = GameClock.now()
	local localNow = GameClock.localNow()
	local stepDt = if delayStepAt then math.max(0, localNow - delayStepAt) else 0
	delayStepAt = localNow
	if practice then
		drawDelay = 0 -- T-134: our practice ball is always drawn on the real clock
	elseif drawDelay > 0 or (delayTarget > 0 and not pending) then
		drawDelay = BallTimebase.step(
			drawDelay,
			-- back over the largest delay this step can give (a regrowth can't pull the drawn ball into reach)
			limitFor(
				track.traj,
				track.plan.landTime,
				realNow,
				drawDelay + Config.Ball.RemoteDrawSlowDown * stepDt
			),
			if pending then 0 else delayTarget,
			Config.Ball.RemoteDrawSlowDown,
			stepDt
		)
	end
	-- T-232: a kept echo: the delay holds until the drawn clock reaches the contact, then settles at RemoteDrawCatchUp
	local e = echoTurn
	if e and (e.track ~= track or practice or pending) then
		echoTurn, e = nil, nil
	end
	if e and drawClock(realNow) >= e.t0 then
		-- only down (the drawn clock moves forward, never back before the contact)
		drawDelay = BallTimebase.settle(drawDelay, e.to, Config.Ball.RemoteDrawCatchUp, stepDt)
		if not e.turned then
			e.turned = true
			-- the old path at the contact vs the new path's start: carried as a catch-up offset (~0: the server's
			-- contact is on the path the server flew)
			local old = track.before
			if old then
				local oldPos = drawAt(old, e.t0)
				local gap = Reconcile.offsetFrom(oldPos, track.traj.p0)
				if gap.Magnitude > 1e-3 then
					local along, side = Reconcile.splitOffset(gap, Trajectory.velocityAt(track.traj, e.t0))
					blend = { offset = along, side = side, frame = 0, start = GameClock.localNow() }
				end
				print(
					string.format(
						"[NET] Remote %s: turned at the drawn contact (gap %.2f studs)",
						track.kind,
						gap.Magnitude
					)
				)
			end
		end
		if drawDelay <= e.to then
			echoTurn = nil
		end
	end
	local now = drawClock(realNow)
	updateHold(now, stepDt * (1 + Config.Ball.RemoteDrawCatchUp)) -- R-038: before the blend, so a release's offset shows now
	local auth = authoritative
	if auth and auth ~= track then
		drawAt(auth, now) -- keep the fallback path current while a prediction is drawn
	end
	-- R-062: during a resolved-block reveal the track runs on the reveal's clock (behind real time, catching up) and
	-- the drawn ball carries the decaying offset from where it was drawn.
	local clock, extra = now, Vector3.zero
	local r = reveal
	if r and (revealFor ~= track or BlockReveal.done(r, now)) then
		reveal, revealFor, r = nil, nil, nil
	end
	local pos: Vector3, flying: boolean
	if r then
		clock, extra = BlockReveal.sample(r, now)
	end
	if r and clock < r.entry then
		pos, flying = Trajectory.positionAt(r.spike, clock), true
	else
		pos, flying = drawAt(track, clock, true)
	end
	local b = blend
	if b then
		local elapsed = GameClock.localNow() - b.start
		if elapsed >= Config.Ball.ReconcileTime then
			blend = nil
		else
			local from, offset, side = b.from, b.offset, b.side
			if from then
				pos = Reconcile.blend(drawAt(from, now), pos, elapsed, Config.Ball.ReconcileTime)
			elseif offset and side then
				local frame = (b.frame or 0) + 1
				b.frame = frame
				pos += Reconcile.splitOffsetAt(
					offset,
					side,
					elapsed,
					Config.Ball.ReconcileTime,
					frame,
					Tune.get("Ball.SideCatchupFrames")
				)
			elseif offset then
				pos += Reconcile.offsetAt(offset, elapsed, Config.Ball.ReconcileTime)
			end
		end
	end
	local rotation = CFrame.identity
	if not flying and not blend then
		local d: DeadBall.State
		if dead then
			d = dead
		else
			local landTime = track.plan.landTime
			d = DeadBall.new(track.plan.landPos, Trajectory.velocityAt(track.traj, landTime), landTime)
			dead, deadFor = d, track
			-- R-146: a new dead ball for the answer to a path whose landing already played
			deadLandingRepeat = not FeedbackMath.playOnce(landingThump, landTime, track.plan.landPos)
		end
		local impacts = d.impacts
		DeadBall.advanceTo(d, clock)
		pos, rotation = d.pos, d.rotation
		local repeatOnly = deadLandingRepeat and impacts == 0 and d.impacts == 1 -- R-146: only that first contact
		if d.impacts > impacts and not repeatOnly then
			ContactFeedback:Bounce(d.pos, d.lastImpactSpeed) -- T-043 (several in one frame -> the latest)
		end
	end
	previousPos = if inFlight and ball.Parent ~= nil then pathPos else nil
	previousTime = if previousPos then drawTime else nil
	local character = Players.LocalPlayer.Character
	local rootPart = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	previousRootPos = if previousPos and rootPart and rootPart == drawRoot then drawRootPos else nil
	drawRoot = rootPart
	drawRootPos = if rootPart then rootPart.Position else nil
	drawTime = now
	inFlight = flying
	pos += extra
	local held = heldPos()
	heldLastFrame = held
	if held then
		pos = held
	end
	-- T-202 item 7: the part alone carries the contact nudge; pathPos (hit tests, offsets, getters) stays on the path
	pathPos = pos
	local shown = pos + contactNudge(track, clock, stepDt, flying)
	ball.CFrame = CFrame.new(shown) * rotation

	placeMarks(track, shown)
	SpikeFx:BallFrame(ball, track, track.kind, pos) -- T-194 part 2: the speed-gated spike trail
end

-- T-187 item 6: how many local predictions have replaced the drawn path so far. ActionController compares it around
-- its RenderStep buffers and calls RedrawNow when a buffered / automatic fire changed the path after this frame's draw.
function BallRenderer:PredictSerial(): number
	return predictSerial
end

-- T-187 item 6: re-place the ball (and its marker / shadow) on the drawn path at this frame's draw clock, so a fire
-- from ActionController's RenderStep buffers (bound after this renderer, R-006) shows on its own frame, not the next.
-- Only the drawn part moves; the frame's hit-test bookkeeping keeps the R-006 order (drawTime follows the drawn ball,
-- so the next frame's swept segment starts on the new path). Skipped during a reveal, a blend, a freeze hold or once
-- the path has landed (render's dead ball handles that).
function BallRenderer:RedrawNow()
	local track = drawn
	if not track or ball.Parent == nil or blend or reveal or holdShown or GameClock.isFrozen() then
		return
	end
	local now = drawClock(GameClock.now())
	local pos, flying = drawAt(track, now)
	if not flying then
		return
	end
	pathPos = pos
	local shown = pos + contactNudge(track, now, 0, true) -- T-202 item 7: our touch releases the nudge from this frame
	ball.CFrame = CFrame.new(shown)
	drawTime = now
	inFlight = true
	placeMarks(track, shown)
end

-- T-015: where the ball is drawn this frame while it is in flight (nil when hidden or landed). Used by
-- ActionController for the client-side hitbox check before sending a TouchRequest.
function BallRenderer:GetBallPosition(): Vector3?
	if not inFlight or ball.Parent == nil then
		return nil
	end
	return pathPos -- T-202 item 7: the path's position, never the nudged part
end

-- T-202 item 7: the receiving body's ask (BodyAnimator, once a frame): the gap between its forearm platform and the
-- ball at the contact on path `key`, contact at `tc` on the drawn clock. nil = nobody asks. Draw-only (see the header).
function BallRenderer:SetContactNudge(ask: ReceiveContact.Ask?)
	if ask then
		ReceiveContact.nudgeSource(nudge, ask.key, ask.gap, ask.tc)
	else
		ReceiveContact.nudgeSource(nudge, nil, nil, nil)
	end
end

-- T-202 item 7 (Studio rows): how far the ball part is drawn off its path this frame.
function BallRenderer:GetContactNudge(): Vector3
	return nudge.last
end

-- T-021: where the ball was drawn on the frame before GetBallPosition's (nil if it was not in flight then). The
-- segment previous -> current is what the client's swept receive test checks.
function BallRenderer:GetPreviousBallPosition(): Vector3?
	if not inFlight or ball.Parent == nil then
		return nil
	end
	return previousPos
end

-- R-046: the local character's root position on the frame of GetPreviousBallPosition (nil when there was none, or
-- the character changed). ActionController / HitboxVisualizer pass it to TouchMath.relativeSegment with the current root.
function BallRenderer:GetPreviousRootPosition(): Vector3?
	if not inFlight or ball.Parent == nil or previousPos == nil then
		return nil
	end
	return previousRootPos
end

-- R-046: the start of the drawn ball's move this frame for a hit test on the local character's current root position
-- `rootNow`: the previous drawn position shifted by the root's move since then (TouchMath.relativeSegment), so the swept
-- test runs on the ball's motion relative to the body. Falls back to the current position (no move) like
-- GetPreviousBallPosition. nil when the ball is not drawn in flight.
function BallRenderer:GetRelativeMoveStart(rootNow: Vector3): Vector3?
	local pos = BallRenderer:GetBallPosition()
	if not pos then
		return nil
	end
	local from = previousPos or pos
	return (TouchMath.relativeSegment(from, pos, BallRenderer:GetPreviousRootPosition(), rootNow))
end

-- R-006: the server times of the previous and current drawn positions (previous falls back to current when there was
-- no previous frame in flight). ActionController turns a swept-hit fraction into the entry time it sends.
function BallRenderer:GetBallTimes(): (number?, number?)
	if not inFlight or ball.Parent == nil or not drawTime then
		return nil, nil
	end
	return previousTime or drawTime, drawTime
end

-- R-008: the server time the client started drawing the current path: the later of when it got the path and the
-- path's own t0 (which moves forward on a locally predicted net bounce / tape / antenna drop). nil when hidden.
-- ActionController clamps entry times to it so a touch never claims a time before the path it aimed at existed.
function BallRenderer:GetDrawnStartTime(): number?
	local track = drawn
	if not track then
		return nil
	end
	return math.max(track.shownAt, track.traj.t0 + AFTER_START_EPSILON)
end

-- T-017: the trajectory the drawn ball follows now (nil when hidden). ActionController builds its prediction from
-- it; the server rewinds its own copy of the same path.
function BallRenderer:GetTrajectory(): Trajectory?
	local track = drawn
	return if track then track.traj else nil
end

-- T-023: the touch kind of the drawn path (nil when hidden). A predicted block uses it to tell a wipe (incoming Spike).
function BallRenderer:GetTrajectoryKind(): Types.TouchKind?
	local track = drawn
	return if track then track.kind else nil
end

-- T-048: the UserId of whoever touched the drawn path (the tosser of a Toss), nil when hidden / for launches.
function BallRenderer:GetToucher(): number?
	local track = drawn
	return if track then track.toucher else nil
end

-- T-134: the B practice ball (SelfToss). Put it in our hand.
function BallRenderer:GivePracticeBall()
	practiceHold = true
	practiceCharacter = Players.LocalPlayer.Character
	print("[NET] Practice ball given")
end

-- T-134: remove it (a second B press; ActionController.DropAll).
function BallRenderer:RemovePracticeBall()
	endPractice("removed")
end

-- T-134: a practice ball exists (in the hand, in the air or on the floor).
function BallRenderer:IsPracticeActive(): boolean
	return practice or practiceHold
end

-- T-134: the practice ball is in our hand (BodyAnimator's ServeHold pose, InputLogic env.practiceHold).
function BallRenderer:IsPracticeHold(): boolean
	return practiceHold
end

-- T-134: the drawn ball is our practice ball: touches on it are drawn here (PracticeTouch), never sent.
function BallRenderer:IsPractice(): boolean
	return practice
end

-- T-134: the match ball's server path is in flight (SelfToss.ballLive; a drawn practice ball doesn't count).
function BallRenderer:IsMatchBallLive(): boolean
	local auth = authoritative
	return SelfToss.ballLive(if auth then auth.plan.landTime else nil, GameClock.now())
end

-- T-134: toss the held practice ball along `traj` (SelfToss.build), drawn at once on the real clock.
-- T-269: `kind` = the drawn path's kind (FxStage's incoming ball: a Set before a spike, a Spike before a dig); nil = Toss.
function BallRenderer:TossPractice(traj: Trajectory, kind: Types.TouchKind?)
	if not practiceHold then
		return
	end
	practiceHold, practice = false, true
	blend, pending, reveal, revealFor, dead, deadFor = nil, nil, nil, nil, nil, nil
	drawDelay = 0
	drawn = newTrack(traj, kind or "Toss", nil)
	ball.Parent = Workspace
end

-- T-134: our touch on the practice ball (the local builder's path, error 0): drawn at once, nothing sent, no answer.
-- T-262: `grade` = the grade the same press earns in a match (ActionController's predictGrade, anti-mash capped): the
-- touch is published on ContactFeedback.Impact like our match touch (ContactFeedback:PracticeTouch).
-- T-269: `impact` = the Impact kind to draw when it isn't the touch's own (FxStage's Dig: a Receive on the Dig rows).
function BallRenderer:PracticeTouch(traj: Trajectory, kind: Types.TouchKind, grade: string?, impact: string?)
	if not practice then
		return
	end
	blend, reveal, revealFor, dead, deadFor = nil, nil, nil, nil, nil
	predictSerial += 1
	local before = drawn
	-- the same incoming speed BallRenderer:Predict reads (R-204), on the practice path drawn until now
	local incoming = ReceiveRecoil.incomingSpeed(if before then before.traj else nil, traj.t0)
	drawn = newTrack(traj, kind, Players.LocalPlayer.UserId)
	ContactFeedback:PracticeTouch(
		kind,
		traj.p0,
		traj.v0,
		grade,
		if before then before.kind else nil,
		incoming,
		impact,
		traj -- T-271 item 2: the spike Look flies on the drawn path
	)
	print(string.format("[NET] %s (practice) at (%.2f, %.2f, %.2f)", kind, traj.p0.X, traj.p0.Y, traj.p0.Z))
end

-- T-269 (FxStage, Studio only): ANOTHER player's touch on the practice ball, drawn at once like PracticeTouch but
-- published as a remote touch (ContactFeedback:StageRemote: the remote stage, `viewer` "remote" / "teammate" /
-- "spectator"), so the remote-viewer look is filmable from one client. `toucher` = the stand-in's id (never ours).
function BallRenderer:StageRemoteTouch(
	traj: Trajectory,
	kind: Types.TouchKind,
	s: FxStageMath.RemoteStage,
	viewer: FeedbackMath.Viewer,
	toucher: number?
)
	if not practice then
		return
	end
	blend, reveal, revealFor, dead, deadFor = nil, nil, nil, nil, nil
	local before = drawn
	local incoming = ReceiveRecoil.incomingSpeed(if before then before.traj else nil, traj.t0)
	drawn = newTrack(traj, kind, toucher)
	ContactFeedback:StageRemote(kind, traj.p0, traj.v0, s, viewer, incoming, traj) -- T-271 item 2: + the drawn path
	print(
		string.format("[NET] %s (stage remote) at (%.2f, %.2f, %.2f)", kind, traj.p0.X, traj.p0.Y, traj.p0.Z)
	)
end

-- T-017: draw `traj` (the local player's predicted touch, sent with `clientTime`) at once, until the server answers.
-- R-171: `clientTime` is always the REQUEST time (what the server echoes as requestTime / in TouchRejected); `startAt`
-- = where the drawn path starts when that differs (a late receive's contact tau, before the release); nil = clientTime.
function BallRenderer:Predict(traj: Trajectory, clientTime: number, kind: Types.TouchKind, startAt: number?)
	if not authoritative or practice then
		return
	end
	blend = nil
	drawDelay = 0 -- R-072 follow-up: our own touch is drawn on the real clock, from where we hit it
	if freezeHold and FreezePredict.isEndPath(traj.t0, holdAt) then
		holdEndSeen = true -- R-038 slice 5: our own touch after the freeze is drawn at once, not held
	end
	predictSerial += 1
	-- R-204: the incoming speed at the prediction's contact on the path drawn until now (the same path and time as
	-- ActionController's recoil `incoming`: one number for the pose, the hold, the sound and the camera push)
	local before = drawn
	local incoming = ReceiveRecoil.incomingSpeed(if before then before.traj else nil, startAt or clientTime)
	drawn = newTrack(traj, kind, Players.LocalPlayer.UserId)
	pending = { clientTime = clientTime, startAt = startAt or clientTime, kind = kind, sentAt = os.clock() }
	ContactFeedback:Predicted(kind, traj.p0, clientTime, traj.v0, incoming, traj) -- T-043: thump + puff at the contact, now
	print(
		string.format(
			"[NET] Predicted %s at clientTime %.3f (frame clock %.4f)",
			kind,
			clientTime,
			os.clock()
		)
	)
end

-- R-246: the Stillpoint hitter's pick, predicted at the click: `traj` is the coverage map's path for the cell (the
-- server's StillpointSpike builder, from the held contact at the freeze instant `gameT`), `clickReal` the pick's
-- clientTime (the spike broadcast echoes it as requestTime). Drawn like a touch prediction: the freeze hold sees its end
-- path (t0 = the held instant) and lets go at the predicted unfreeze. Call before GameClock.predictUnfreeze.
function BallRenderer:PredictPick(traj: Trajectory, clickReal: number, gameT: number)
	BallRenderer:Predict(traj, clickReal, "Spike", gameT)
end

-- R-246: the predicted pick was rejected / not answered (after GameClock.cancelUnfreezePrediction showed the freeze
-- again): drop the prediction and hold the ball at the frozen contact `contact` from this frame on.
function BallRenderer:CancelPickPrediction(contact: Vector3, reason: string)
	cancelPrediction(reason)
	if GameClock.isFrozen() and startHold() then
		freezeHold = FreezePredict.hold(contact)
		heldLastFrame = nil
	end
end

-- R-168: our serve hit (`clientTime`, the request time) is a foot fault: draw the server's fault drop `traj` (the toss
-- dropping from rest where it is, TouchMath.servePrediction) at once, kind "Toss" with no toucher like the server's
-- broadcast (so it is not "our toss" for another floater press), and no contact feedback (the server touches nothing).
-- The server's drop echoes requestTime = clientTime ("[NET] Reconcile Toss: correction ..."); an accepted serve (the
-- client was wrong) is our answer too and blends to the served path; a refusal blends back to the toss.
function BallRenderer:PredictFaultDrop(traj: Trajectory, clientTime: number)
	if not authoritative or practice then
		return
	end
	blend = nil
	drawDelay = 0
	predictSerial += 1
	drawn = newTrack(traj, "Toss", nil)
	local sentAt = os.clock()
	pending = { clientTime = clientTime, startAt = clientTime, kind = "Toss", sentAt = sentAt }
	print(
		string.format(
			"[NET] Predicted foot fault drop at clientTime %.3f (frame clock %.4f)",
			clientTime,
			sentAt
		)
	)
end

-- R-168: the landing time of the drawn path (nil when hidden): the fault drop is skipped at / past it.
function BallRenderer:GetLandTime(): number?
	local track = drawn
	return if track then track.plan.landTime else nil
end

-- R-035: draw our predicted serve toss `traj` (TouchMath.buildToss from our root at the press `clientTime`; kind "Toss"
-- or "JumpToss") at once. Unlike Predict there is no server path under it (the server cleared the ball while we held
-- it); our held ball is hidden until NetServeHold goes false or the prediction is cancelled. No contact feedback: a
-- toss is not a touch.
function BallRenderer:PredictToss(traj: Trajectory, clientTime: number, kind: Types.TouchKind)
	blend = nil
	reveal, revealFor = nil, nil
	dead, deadFor = nil, nil
	drawDelay = 0
	predictSerial += 1
	drawn = newTrack(traj, kind, Players.LocalPlayer.UserId)
	local sentAt = os.clock()
	pending = { clientTime = clientTime, startAt = clientTime, kind = kind, sentAt = sentAt }
	ownTossOverride = true
	ball.Parent = Workspace
	print(string.format("[NET] Predicted %s at clientTime %.3f (frame clock %.4f)", kind, clientTime, sentAt))
end

-- R-072 follow-up: how far behind real time the ball is drawn this frame (s; 0 near the local player).
function BallRenderer:GetDrawDelay(): number
	return drawDelay
end

-- T-087: hide (true) / show (false) the live ball for the replay.
function BallRenderer:SetHidden(on: boolean)
	hidden = on
	if on then
		SpikeFx:ClearAll("replay") -- T-194 part 2
		StillpointFx:ClearAll("replay") -- T-194 part 3
	end
	applyHidden()
end

-- T-270: FxStage (Studio-only) hides / shows the drawn ball for the floor_noball camera; the effects keep playing.
function BallRenderer:SetStageHidden(on: boolean)
	stageHidden = on
	applyHidden()
end

function BallRenderer:Init()
	ball = makePart("Ball")
	ball.Shape = Enum.PartType.Ball
	ball.Size = Vector3.one * Config.Ball.Diameter
	ball.Color = BALL_COLOR

	marker = makePart("BallLandingMarker")
	marker.Shape = Enum.PartType.Cylinder
	local d = Config.Ball.Diameter * MARKER_DIAMETER_SCALE
	marker.Size = Vector3.new(MARKER_THICKNESS, d, d) -- cylinder axis is X; rotated upright in render()
	marker.Color = MARKER_COLOR
	marker.Transparency = MARKER_TRANSPARENCY

	shadow = makePart("BallShadow")
	shadow.Shape = Enum.PartType.Cylinder
	shadow.Size = Vector3.new(SHADOW_THICKNESS, Config.Ball.Diameter, Config.Ball.Diameter)
	shadow.Color = SHADOW_COLOR
	shadow.Transparency = 1
	shadow.Parent = Workspace
end

function BallRenderer:Start()
	Net.BallTrajectory().OnClientEvent:Connect(onTrajectory)
	Net.TouchRejected().OnClientEvent:Connect(onRejected)
	GameClock.Changed:Connect(onFreezeChanged) -- R-038
	Net.Freeze().OnClientEvent:Connect(onFreezeEvent)
	RunService:BindToRenderStep(
		"NetBallRender",
		BallRenderer.RenderPriority,
		PerfProbe.wrap("BallRenderer.render", render)
	)
end

return BallRenderer
