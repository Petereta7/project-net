--!strict
-- ReceiveContact (T-202 part 1; the human 10:40 AM PST Dec 5: "when receiving the ball your arms should meet the ball in
-- your hitbox rather than just reflecting off", pick "lean to make up the distance, kind of like a lunge";
-- docs/research/library/RECEIVE_CONTACT.md §4.2). Pure maths for the receive-contact layer; BodyAnimator wires it in
-- part 2 (zone keys, the platform IK on the forearms, the contact key on time, the recoil after the IK). Client
-- presentation only: the hitbox, the touch timing, the server and the sim never read it (the hash doesn't move).
--
--   * sweetSpot(root, p): the platform sweet spot, Forward studs ahead of and Up above the root, turning with it
--     (= BallPhysicsEditor.RootOffset.Receive: Back 1.4, Down 0.2).
--   * predict(traj, now, sweet, p, entryT?): the predicted contact { tc, pc, miss } on the drawn path: the closest
--     approach of the ball's centre to the sweet spot over [now, now + Horizon] (a scan then a golden-section refine),
--     or, when `entryT` is given (a buffered press or a bot: the touch fires the moment the ball meets the box skin) and
--     lies in [now, now + Horizon], that entry, early or late (R-207: the entry *is* the touch, even when the closest
--     approach comes first, outside the box). nil when the closest approach is past PredictRadius (never for a given entry).
--   * entryTime(traj, now, root, mult, window, step) (T-202 part 2c): the first instant in [now, now + window] the drawn
--     ball (radius included, no tolerance: the client's own buffered-press test, ActionController receiveBoxFraction)
--     touches the receive box of a root at `root` (TouchMath.receiveSweepFraction over `step`-s chords, the time
--     interpolated by the chord's fraction as stepBuffers does), or nil. BodyAnimator hands it to `frame` as `entryT` for
--     our own armed receive (window = min(Horizon, the arm's time left)): that press fires at the entry, not the closest
--     approach. `kind` "Dive" tests the dive box (TouchMath.diveSweepFraction) instead; default "Receive".
--   * entryWindow(who, armedLeft, horizon) (T-202 part 2c item 12): how far ahead to look for a character's box entry, or
--     nil for none. "own" = our armed press (min(horizon, the arm's time left); nil while unarmed); "bot" = horizon (T-207:
--     every bot touch lands within one frame of its box entry); "remote" = nil (a live click can't be predicted: the
--     closest approach + the cheat stay).
--   * prestartAt(tc, now, keyT, dt) / keepPrestart(preTc, now, p) (T-202 part 2c item 6, the contact key on time): our
--     armed receive's Receive one-shot starts before the touch, so its contact key (keyT live s into the shot) lands at
--     the predicted contact tc (the box entry), not keyT after the touch. prestartAt gives the shot's start on the first
--     frame it is due (tc - keyT <= now), never more than one frame back (a press armed inside the last keyT s joins the
--     ramp one frame in, its key a little late, still earlier than the touch start); nil before then, once tc has
--     passed, or on bad input. The touch keeps the running shot when it fires within PrestartKeep s of the tc the shot
--     was timed to (keepPrestart); a touch further off restarts it as before.
--   * prestartState(preTc, now, p, armed, sameTraj) (R-212, the pre-start's exit): "drop" a pre-started shot whose touch
--     can no longer come (past preTc + PrestartKeep, the press disarmed, or the live trajectory replaced), else "keep".
--     BodyAnimator ends a dropped shot into the current hold (no swing at air).
--   * spring(state, goal, dt, p): `pc` smoothed by a critically damped spring (half-life HalfLife, speed capped at
--     MaxSpeed); a goal that jumps more than Repick studs from the last goal flags a zone re-pick (`repicked`), which
--     zoneBlend inertializes over Inertia s.
--   * budget(d, p): splits the needed reach `d` (studs, root-local, from the sweet spot to `pc`) per axis (R-205):
--     sideways lunge (LungeReach) -> hips (HipShift) -> spine (SpineHeight x sin MaxLean) -> arms (ArmSide) -> foot slide
--     (SlideMax) -> cheat; fore / aft step-in / sit-back (StepReach) -> ForeHips -> ForeLean -> ArmFore -> cheat; up / down
--     zone (VertReach) -> VertHips -> VertLean -> ArmVert -> cheat; the cheat vector capped at CheatMax (vertical first);
--     what's left is `miss` (the visible miss the research allows).
--   * body(pose, b, zones, w, legs, base, p) (T-202 part 2b): the zone keys' trunk (inside shoulder down, yaw toward the
--     ball, low folds, high sits up) + the hips shifted by LungeHip x the zone share + the hip share (down only, <=
--     DropMax), the near foot stepping out StepOut x the shift, the far foot planted (sliding <= SlideMax only past the
--     LegFlat spread, then the shift gives way), legs re-solved by PoseMath.pinFeet, soles by footPlant.
--   * tilt(n, rootCF, p) / applyTilt(pose, roll, w) (T-208 item 2, Rigid only): the Waist roll that turns the rigid
--     platform's face toward the pass (ball-side shoulder up, far one down, <= TiltMax, chest yaw 0); with Rigid on,
--     zoneDelta leaves the zone keys' Waist roll out (it drops the ball-side shoulder).
--   * tiltSide / tiltLand / tiltOut / tiltShare / tiltRoll (A-214 item 1): the visible tilt: s x (the normal's term +
--     TiltSide x side), s = the smoothstep over TiltIn from the time every foot of the plan is down (level while
--     stepping) x an ease-out phase that falls over TiltIn once the contact is no longer ahead. applyPelvis (item 2
--     lever 2, PelvisRoll): the near hip down, the Waist carrying it back, legs re-pinned.
--   * zoneWeights(side, height): the 3 x 3 zone blend (low / waist / high x left / centre / right) by tent weights; the
--     nine weights sum to 1. `side` in [-1, 1] (= the lunge share's X / LungeReach, right +), `height` = the contact's
--     height above the root (studs) against LowY / WaistY / HighY.
--   * zoneBlend(from, to, since, p): from -> to over Inertia s (smoothstep) after a re-pick.
--   * rateLimit(prev, goal, maxSpeed, dt): a vector moved toward `goal` by at most maxSpeed x dt (the hips' 12 studs/s).
--   * ramp(t, start, full): 0 before `start`, smoothstep to 1 at `full`.
--   * ikWeight(t, tc, frame, p): the platform IK's weight: 0 until tc - IkLead, full by tc - IkFull, held until
--     tc + one frame, then out over IkRelease s.
--   * tcEase(e, raw, now, p, frame?) (T-202 part 2d, A-207): the tc the two envelope weights (ikWeight, bodyWeight) read. When the
--     raw tc moves by more than TcJump between frames (our press arming: closest approach -> the earlier box entry; an
--     entry re-pick; either direction) the read goes from the current read to the new tc over E = min(TcEase, max(to -
--     now, 0)) s (smoothstep, seconds only), so the read reaches the new tc no later than the new tc: the contact frame
--     stays at full weight (E = 0 -> snap). A switch during an ease starts the next one from the current read; drift
--     during an ease moves its end and re-caps E (at + E <= the new tc). R-218: a switch is a jump in the tc's per-frame
--     CHANGE (|step - the drift slope of the two frames before x dt| > TcJump; the plain step while there's no slope;
--     not tested on the frame after a switch), so a smooth drift (our root moving along the ball's line) never re-eases,
--     at any frame rate. A-209: a switch that leaves this frame's ikWeight and bodyWeight unchanged (both 0 before the
--     ramp, both 1 on the plateau) snaps. The target point, the zones and every other tc reader keep the raw
--     tc. Only our armed press switches tc (remote humans have no entry, bots' entry is there from the ball's start), so
--     replay rigs read the raw tc.
--   * leanDeg(t, tc, share, p): the spine lean (deg, <= MaxLean) from tc - LeanLead, by the spine's share of the reach.
--   * stepLimit(dt, t, tc, p): the most a joint may turn this frame (deg): Rate x dt (LastRate in the last LastWindow s
--     before tc), never above frameBar(dt) (A-229: FrameCap read as a rate, 12 deg a 60-fps frame = 720 deg/s, so a
--     30 fps receive turns as fast per second as a 60 fps one; with LastRate <= 720 the min is just the rate).
--   * frameBar(dt, p): FrameCap x 60 x dt (deg this frame; 12 at 60 fps, 24 at 30, 5 at 144).
--   * platform(ball, vIn, vOut, radius, toBall, dig, p): the forearm target on the ball's surface along the platform
--     normal n = normalize(normalize(-vIn) + normalize(vOut)) (tipped up DigBias deg on a dig), and n. The platform stays
--     on the body's side of the ball: a normal pointing back at the body (along -toBall) is flattened.
--   * forearmPoint(lWrist, rWrist, lElbow, rElbow, proximal): the platform point, `proximal` studs up each forearm from
--     the wrist, midway between the arms (the IK aims this, not the hands).
--   * cheat(gap, t, tc, p): the drawn ball's draw-only offset toward the platform at time t (eased in over the CheatLead s
--     before tc, capped at CheatMax with the vertical part first); a gap within the cap is closed fully on the first frame
--     at or after tc. decay(offset, along, since, p): `since` s after the touch the sideways part is gone by SideTime s and
--     the along-path part is x AlongDecay per 60-fps frame (AlongDecay ^ (since x 60)). Seconds, not frames (R-206: the
--     same look at 30 / 60 / 144 fps).
--   * the drawn ball's nudge (T-202 item 7, draw-only; BallRenderer adds it to the ball part and to nothing else):
--     newNudge() / nudgeSource(n, key, gap, tc) (the receiving body's platform gap and contact time for the drawn path
--     `key`; nil clears it) / nudgeStep(n, key, t, frame, localNow, flying, along, untilEvent, limit, p): the offset on
--     this drawn frame. While the source is for the path being drawn and t <= tc + one frame: cheat(gap, t, tc). The
--     frame that stops (the touch swapped the path, the ball passed, the source went away) the last drawn offset is
--     released: settle(offset, along, since, limit) = decay x a fade over the second half of `limit`, `limit` = the
--     smaller of Ball.ReconcileTime and the time to the path's next bounce / net hit / landing, so the ball is back on
--     its real path before then. Never above CheatMax.
--   * diveSide(mirror) / diveFrame(state, key, traj, t, dt, root, mult, radius, p) (T-202 part 2c item 10, dive contacts):
--     the dive's reaching arm (the pancake's right hand, the left when the dive is mirrored) puts its forearm point on
--     the ball at the dive box's entry, the moment the dive's touch fires for everyone (ActionController fireDive / the
--     bots / a remote client: automatic, no click): entryTime(kind "Dive") over the Horizon, the platform on the ball
--     along n = normalize(-vIn + vOut) with vOut = TouchMath.diveVelocity's pop (blockerSide(root): fireDive's) and the
--     dig bias, weighted by ikWeight. Once the drawn time passes that contact it is latched for the dive `key` (the
--     shot): the outgoing path (which starts inside the box) is never re-aimed at, the weight releases over IkRelease and
--     the dive is done (nil) until a new key. nil = no entry ahead (nothing latched).
--   * footwork(d, lead, p) / footworkAt(fw, t, backAt?, backStep?) (T-208 item 4, part C; wired by part A step 2 behind
--     Rigid: frame latches the plan, footLayer draws it, BodyAnimator steps back): the feet by the contact's
--     sideways distance and the time to it: none (|d| <= NoStep), one lateral step (< ShuffleTime s left, or <= OneStep
--     with OneStepClose 0), one step-close pair (<= OneStep, OneStepClose 1: A-216 item 2), else a step-shuffle moving the drawn body min(|d| - NoStep, Travel) out: step-close pairs (A-212: ball-side foot
--     out to `wide`, far foot closes, never narrower than the hips; stanceOf / NominalStance), the feet planted between
--     steps and still from StepStop s before contact, stepping back mirrored (far foot leads home) after the hold.
--     ArmReach.hipsForRigidPlatform (item 3) puts the hips where the rigid platform needs them inside per-axis caps.

local BallSim = require("./BallSim")
local PoseGuard = require("./PoseGuard")
local PoseMath = require("./PoseMath")
local TouchMath = require("./TouchMath")
local Trajectory = require("./Trajectory")

local ReceiveContact = {}

-- Config.Anim.ReceiveContact (live through Tune). Studs, seconds, degrees.
export type Params = {
	Forward: number, -- studs: the sweet spot ahead of the root
	Up: number, -- studs: ... and above it
	Horizon: number, -- s of drawn path the prediction scans
	ScanStep: number, -- s between scan samples (then refined)
	PredictRadius: number, -- studs: a closest approach further than this from the sweet spot is no contact
	HalfLife: number, -- s: the pc spring's half-life
	MaxSpeed: number, -- studs/s: the pc spring's speed cap
	Repick: number, -- studs: a goal jump past this re-picks the zone
	Inertia: number, -- s: the zone re-pick blend
	ZoneLead: number, -- s before tc the zone pose starts blending in
	LungeReach: number, -- studs the lunge (side zone pose) reaches
	HipShift: number, -- studs the root / hips shift toward pc
	HipSpeed: number, -- studs/s cap on the hip shift
	ReplantShare: number?, -- A-255: the fallback re-plant's pull-back <= this x the frame's hip room (nil: no cap)
	SpineHeight: number, -- studs from the hips to the shoulder line (the lean's lever)
	MaxLean: number, -- deg the spine leans toward the ball
	LeanLead: number, -- s before tc the lean starts
	SlideMax: number, -- studs the feet may slide on the widest balls (human pick)
	LowY: number, -- studs above the root: the low zone's centre
	WaistY: number, -- studs: the waist zone's centre
	HighY: number, -- studs: the high zone's centre
	IkLead: number, -- s before tc the platform IK starts
	IkFull: number, -- s before tc it is full
	IkRelease: number, -- s it blends out after tc + one frame
	Rate: number, -- deg/s a joint may turn (6 deg a 60-fps frame)
	LastRate: number, -- deg/s in the last LastWindow s before tc (12 a 60-fps frame)
	LastWindow: number, -- s
	FrameCap: number, -- deg a 60-fps frame (A-229: a rate, FrameCap x 60 deg/s = 720), any fps
	Proximal: number, -- studs up the forearm from the wrist: the platform point
	DigSpeed: number, -- studs/s: an incoming ball at or above this is a dig
	DigBias: number, -- deg the normal tips up on a dig
	CheatMax: number, -- studs the drawn ball may be nudged
	CheatLead: number, -- s before tc the cheat eases in over (R-206)
	NudgeWeight: number, -- T-202 item 7: the reach weight from which a body asks the drawn ball for its gap
	SideTime: number, -- s after the touch the sideways cheat is gone in (R-206)
	AlongDecay: number, -- per 60-fps frame: the along-path cheat's decay after the touch (applied as ^ (s x 60))
	On: number, -- T-202 part 2a: 1 = the platform layer drives the Receive reach (0 = T-161's hands on the ball)
	PassRise: number, -- T-202 part 2a: the nominal pass before the touch rises PassRise : 1 along the facing
	Passes: number, -- T-202 part 2a: forearm-point solve passes (ArmReach.solvePlatform), stops under 0.01 studs
	-- R-205: the per-axis budget (fore / aft and up / down; the sideways caps are the ones above)
	ArmSide: number,
	StepReach: number,
	ForeHips: number,
	ForeLean: number,
	ArmFore: number,
	ForeCheat: number,
	VertReach: number,
	VertHips: number,
	VertLean: number,
	ArmVert: number,
	VertCheat: number,
	-- T-202 part 2b: the body layer
	LungeHip: number,
	DropMax: number,
	StepOut: number,
	StepLift: number,
	LegFlat: number,
	BodyRelease: number,
	LegReach: number,
	StepFlat: number,
	FarAbduct: number,
	ZoneKeys: { [string]: any },
	PrestartKeep: number, -- T-202 part 2c item 6: s around the timed contact within which the touch keeps a pre-started shot
	-- T-208 items 3 + 4: the feet by distance and time (footwork / footworkAt) and the hips' room for the rigid platform
	NoStep: number,
	OneStep: number,
	OneStepClose: number?, -- A-216 item 2 (discrete, Rigid only): 1 = a one-step ball with the lead takes one step-close pair
	ShuffleTime: number,
	Travel: number,
	ShuffleStep: number,
	StepStop: number,
	HipBack: number,
	HipUp: number,
	CatchUp: number, -- T-208 part A step 2: s the step back after the hold may take at most (three steps)
	Rigid: number, -- T-208 part A step 1: 1 = the receive layer's arms as one rigid platform (ArmReach.rigidReceive)
	TiltMax: number, -- T-208 item 2: deg the Waist roll tilts the platform toward the pass at most (Rigid only)
	TiltSide: number, -- A-214 item 1: deg of ball-side-up Waist roll at full side share (|side| 1), on top of the normal's
	TiltIn: number, -- A-214 item 1: s the tilt eases in over once the feet are planted (and out over at the hold's end)
	PelvisRoll: number, -- A-214 item 2 lever 2: deg the pelvis rolls the near hip down at full side share (0 = off)
	ElbowSet: number, -- A-217 item 1: deg both elbows bend at contact under Rigid (the hold's bend eases to it)
	ElbowFrom: number, -- A-217 item 1: s before tc the elbows start toward ElbowSet
	ElbowBy: number, -- A-217 item 1: s before tc the elbows reach ElbowSet
	HipStep: number, -- A-217 item 3: studs/s cap on the rigid hips' final Root offset (shift + the legs' drop)
	LegRate: number?, -- A-219: deg/s a leg joint (hip, knee, ankle: its whole turn) may turn, any fps (720 = 12 a 60-fps frame)
	TcEase: number, -- T-202 part 2d (A-207): s the envelope's tc read eases over after a switch (capped by the new tc)
	TcJump: number, -- T-202 part 2d: s a frame's raw tc must move by to count as a switch (arming, an entry re-pick)
	TcEaseGain: number?, -- A-253 (3): s of ease per s of tc switch (the ease scales with the switch's size) ...
	TcEaseMax: number?, -- A-253 (3): ... at most this long (and never shorter than TcEase)
}

export type Contact = { tc: number, pc: Vector3, miss: number }
-- T-202 item 7: the drawn ball's draw-only nudge (see the header). `key` = the drawn path's identity (its Trajectory).
export type NudgeRelease = { at: number, offset: Vector3, along: Vector3, limit: number }
export type Nudge = {
	key: any?, -- the source: the path the gap was measured on
	gap: Vector3?,
	tc: number?,
	live: boolean, -- the source drove the last drawn frame
	last: Vector3, -- the offset on the last drawn frame
	rel: NudgeRelease?,
}
export type Spring = { pos: Vector3, vel: Vector3, goal: Vector3?, repicked: boolean }
export type Budget = {
	lunge: Vector3,
	hips: Vector3,
	spine: Vector3,
	arms: Vector3,
	slide: Vector3,
	cheat: Vector3,
	miss: number,
}
export type Zones = { [string]: number }

ReceiveContact.HEIGHTS = table.freeze({ "Low", "Waist", "High" })
ReceiveContact.SIDES = table.freeze({ "Left", "Centre", "Right" })

local GOLDEN = (math.sqrt(5) - 1) / 2
local LN2 = math.log(2)

local frameCapPerFrame = false -- A-229 mutant (tests only; _mutateForTests "frameCapPerFrame")
local function finite(x: number): boolean
	return x == x and x ~= math.huge and x ~= -math.huge
end

local function smooth(u: number): number
	u = math.clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- The platform sweet spot for a root at `root` (the rig faces its LookVector).
function ReceiveContact.sweetSpot(root: CFrame, p: Params): Vector3
	local look = flat(root.LookVector)
	local facing = if look.Magnitude > 1e-6 then look.Unit else Vector3.new(0, 0, -1)
	return root.Position + facing * p.Forward + Vector3.yAxis * p.Up
end

export type EntryKind = "Receive" | "Dive"
export type EntryWho = "own" | "bot" | "remote"

-- T-202 part 2c: the drawn ball's first touch of the receive box in [now, now + window] (see the header), or nil.
function ReceiveContact.entryTime(
	traj: Trajectory.Trajectory,
	now: number,
	root: CFrame,
	mult: number,
	window: number,
	step: number,
	kind: EntryKind?
): number?
	if not (finite(now) and finite(window) and window >= 0) then
		return nil
	end
	step = math.max(if finite(step) then step else 0, 1e-3)
	local sweep: (Vector3, Vector3, CFrame, number, number) -> number? = if kind == "Dive"
		then TouchMath.diveSweepFraction
		else TouchMath.receiveSweepFraction
	local prev = Trajectory.positionAt(traj, now)
	if sweep(prev, prev, root, mult, 0) ~= nil then
		return now -- already touching: the armed press fires this frame
	end
	local n = math.max(1, math.ceil(window / step))
	local a = now
	for i = 1, n do
		local b = math.min(now + i * step, now + window)
		local pos = Trajectory.positionAt(traj, b)
		local fr = sweep(prev, pos, root, mult, 0)
		if fr then
			return a + (b - a) * fr
		end
		prev, a = pos, b
	end
	return nil
end

-- T-202 part 2c item 12: the entry window for a character (see the header).
function ReceiveContact.entryWindow(who: EntryWho, armedLeft: number?, horizon: number): number?
	if not (finite(horizon) and horizon >= 0) then
		return nil
	end
	if who == "own" then
		if armedLeft == nil or not finite(armedLeft) or armedLeft < 0 then
			return nil
		end
		return math.min(horizon, armedLeft)
	elseif who == "bot" then
		return horizon
	end
	return nil -- remote humans (and anything else): no entry
end

-- T-268 B1 (PUBLISHED_ONLY_AUDIT): the pose a grounded one-shot starts from ("@from") and pins its feet to. `drawn` is
-- last frame's drawn output; while this layer's footwork / body / rigid hips are live (`layersLive`) it already carries
-- their shift, and stepCharacter draws them again on top of the shot, so the shot starts from `base` (the same frame
-- before armReach, layer-free). Pinning the feet to the shifted ankles put them 1-2 studs off the shot's own hips and
-- PoseMath.pinFeet dropped the Root by the hip height (Root -0.50 -> -1.88 in one frame, the ankles under the floor).
-- No layer live, or no base yet: `drawn` (today's start for every other shot).
function ReceiveContact.shotFrom<T>(drawn: T, base: T?, layersLive: boolean): T
	if layersLive and base ~= nil then
		return base
	end
	return drawn
end

-- T-202 part 2c item 6: the pre-started Receive shot's start (live time), or nil (see the header).
function ReceiveContact.prestartAt(tc: number?, now: number, keyT: number, dt: number): number?
	if
		tc == nil
		or not (finite(tc) and finite(now) and finite(keyT) and finite(dt))
		or keyT < 0
		or dt < 0
	then
		return nil
	end
	if tc < now then
		return nil -- the contact has passed: the touch starts the shot (today's path)
	end
	local start = tc - keyT
	if start > now then
		return nil -- not due yet
	end
	return math.max(start, now - dt)
end

-- T-202 part 2c item 6: the touch at `now` keeps a shot pre-started for the contact at `preTc`.
function ReceiveContact.keepPrestart(preTc: number?, now: number, p: Params): boolean
	return preTc ~= nil and finite(preTc) and finite(now) and math.abs(now - preTc) <= p.PrestartKeep
end

export type PrestartState = "keep" | "drop"

-- R-212: a shot pre-started for the contact at `preTc` while its touch hasn't come. "drop" once the touch can no longer
-- keep it (now > preTc + PrestartKeep, the same bound keepPrestart accepts), when the press is no longer armed (buffer
-- expired, stance left, a reject), when the live trajectory is no longer the one it was timed on (`sameTraj` false: a
-- teammate / the net cord changed the path), or on bad input; else "keep".
function ReceiveContact.prestartState(
	preTc: number?,
	now: number,
	p: Params,
	armed: boolean,
	sameTraj: boolean
): PrestartState
	if not (preTc ~= nil and finite(preTc) and finite(now) and finite(p.PrestartKeep)) then
		return "drop"
	end
	if now > preTc + p.PrestartKeep or not armed or not sameTraj then
		return "drop"
	end
	return "keep"
end

-- The predicted contact (see the header).
function ReceiveContact.predict(
	traj: Trajectory.Trajectory,
	now: number,
	sweet: Vector3,
	p: Params,
	entryT: number?
): Contact?
	local function dist(t: number): number
		return (Trajectory.positionAt(traj, t) - sweet).Magnitude
	end
	local step = math.max(p.ScanStep, 1e-3)
	local n = math.max(1, math.ceil(p.Horizon / step))
	local bestI, best = 0, dist(now)
	for i = 1, n do
		local d = dist(now + i * step)
		if d < best then
			bestI, best = i, d
		end
	end
	-- golden-section refine in the bracket round the best sample
	local a, b = now + math.max(bestI - 1, 0) * step, now + math.min(bestI + 1, n) * step
	local c, d = b - GOLDEN * (b - a), a + GOLDEN * (b - a)
	local fc, fd = dist(c), dist(d)
	for _ = 1, 40 do
		if b - a < 1e-5 then
			break
		end
		if fc < fd then
			b, d, fd = d, c, fc
			c = b - GOLDEN * (b - a)
			fc = dist(c)
		else
			a, c, fc = c, d, fd
			d = a + GOLDEN * (b - a)
			fd = dist(d)
		end
	end
	local tc = (a + b) / 2
	if dist(tc) > best then
		tc = now + bestI * step
	end
	local miss = dist(tc)
	if entryT and finite(entryT) and entryT >= now and entryT <= now + p.Horizon then
		-- R-207: a given box entry is the touch (a buffered press / a bot fires on it), whether it comes before or after
		-- the closest approach; the ball is in the box then, so no PredictRadius test.
		tc = entryT
		miss = dist(tc)
	elseif miss > p.PredictRadius then
		return nil
	end
	return { tc = tc, pc = Trajectory.positionAt(traj, tc), miss = miss }
end

-- One step of the pc spring toward `goal` (see the header). A fresh state (nil) starts at the goal.
function ReceiveContact.spring(state: Spring?, goal: Vector3, dt: number, p: Params): Spring
	if not state then
		return { pos = goal, vel = Vector3.zero, goal = goal, repicked = false }
	end
	local repicked = state.goal ~= nil and (goal - (state.goal :: Vector3)).Magnitude > p.Repick
	if not (dt > 0) then
		return { pos = state.pos, vel = state.vel, goal = goal, repicked = repicked }
	end
	-- critically damped (Holden's halflife form): y = 2 ln2 / halflife
	local y = 2 * LN2 / math.max(p.HalfLife, 1e-4)
	local j0 = state.pos - goal
	local j1 = state.vel + j0 * y
	local e = math.exp(-y * dt)
	local pos = goal + (j0 + j1 * dt) * e
	local vel = (state.vel - j1 * (y * dt)) * e
	-- the speed cap: never further than MaxSpeed x dt from the last position, never faster than MaxSpeed
	local move = pos - state.pos
	local cap = p.MaxSpeed * dt
	if move.Magnitude > cap then
		pos = state.pos + move.Unit * cap
	end
	if vel.Magnitude > p.MaxSpeed then
		vel = vel.Unit * p.MaxSpeed
	end
	return { pos = pos, vel = vel, goal = goal, repicked = repicked }
end

local function share(rest: number, cap: number): number
	return math.clamp(rest, 0, math.max(cap, 0))
end

-- The lean's reach (studs) at MaxLean.
function ReceiveContact.leanReach(p: Params): number
	return p.SpineHeight * math.sin(math.rad(p.MaxLean))
end

-- Caps `v` at `cap` with the vertical part first (the cheat's preference); returns the capped vector.
local function capVertFirst(v: Vector3, cap: number): Vector3
	cap = math.max(cap, 0)
	if v.Magnitude <= cap then
		return v
	end
	local vy = math.clamp(v.Y, -cap, cap)
	local room = math.sqrt(math.max(cap * cap - vy * vy, 0))
	local h = flat(v)
	local hm = h.Magnitude
	local hs = if hm > 1e-9 then h / hm * math.min(hm, room) else Vector3.zero
	return Vector3.new(hs.X, vy, hs.Z)
end

-- R-205: the reach `d` (root-local studs from the sweet spot: X right, Y up, Z back) split per axis, each axis filling
-- its own layers in order: sideways lunge -> hips -> lean -> arms -> slide -> cheat; fore / aft step-in / sit-back ->
-- hips -> lean -> arms -> cheat; up / down zone -> hips -> lean -> arms -> cheat. Each layer's share is a root-local
-- vector (signed per axis); the cheat vector is capped at CheatMax (vertical first) and what no layer takes is `miss`
-- (the length of the rest).
function ReceiveContact.budget(d: Vector3, p: Params): Budget
	local caps: { [string]: { number } } = {
		X = { p.LungeReach, p.HipShift, ReceiveContact.leanReach(p), p.ArmSide, p.SlideMax, p.CheatMax },
		Z = { p.StepReach, p.ForeHips, p.ForeLean, p.ArmFore, 0, p.ForeCheat },
		Y = { p.VertReach, p.VertHips, p.VertLean, p.ArmVert, 0, p.VertCheat },
	}
	local out = { {}, {}, {}, {}, {}, {} } :: { { [string]: number } }
	local rest: { [string]: number } = { X = 0, Y = 0, Z = 0 }
	for axis: string, list: { number } in caps do
		local v = (d :: any)[axis] :: number
		if not finite(v) then
			v = 0
		end
		local sign = if v < 0 then -1 else 1
		local left = math.abs(v)
		for i, cap in list do
			local s = share(left, cap)
			left -= s
			out[i][axis] = sign * s
		end
		rest[axis] = sign * left
	end
	local function vec(i: number): Vector3
		local o = out[i]
		return Vector3.new(o.X or 0, o.Y or 0, o.Z or 0)
	end
	local cheatWant = vec(6)
	local cheat = capVertFirst(cheatWant, p.CheatMax)
	local miss = Vector3.new(rest.X, rest.Y, rest.Z) + (cheatWant - cheat)
	return {
		lunge = vec(1),
		hips = vec(2),
		spine = vec(3),
		arms = vec(4),
		slide = vec(5),
		cheat = cheat,
		miss = miss.Magnitude,
	}
end

local function tent(x: number, centre: number, lo: number, hi: number): number
	-- 1 at `centre`, 0 at the neighbouring centres lo / hi (clamped outside the end ones by the caller)
	if x <= centre then
		return if centre <= lo then 1 else math.clamp((x - lo) / (centre - lo), 0, 1)
	end
	return if hi <= centre then 1 else math.clamp((hi - x) / (hi - centre), 0, 1)
end

-- The 3 x 3 zone weights (keys "<Height><Side>", e.g. "WaistCentre", "LowLeft"); they sum to 1.
function ReceiveContact.zoneWeights(side: number, height: number, p: Params): Zones
	local s = math.clamp(if finite(side) then side else 0, -1, 1)
	local y = math.clamp(if finite(height) then height else p.WaistY, p.LowY, p.HighY)
	local sw = {
		Left = tent(s, -1, -1, 0),
		Centre = tent(s, 0, -1, 1),
		Right = tent(s, 1, 0, 1),
	}
	local hw = {
		Low = tent(y, p.LowY, p.LowY, p.WaistY),
		Waist = tent(y, p.WaistY, p.LowY, p.HighY),
		High = tent(y, p.HighY, p.WaistY, p.HighY),
	}
	local out: Zones = {}
	for _, hn in ReceiveContact.HEIGHTS do
		for _, sn in ReceiveContact.SIDES do
			out[hn .. sn] = hw[hn] * sw[sn]
		end
	end
	return out
end

-- from -> to over Inertia s after a re-pick (`since` = s since the re-pick).
function ReceiveContact.zoneBlend(from: Zones, to: Zones, since: number, p: Params): Zones
	local u = if p.Inertia > 0 then smooth(since / p.Inertia) else 1
	local out: Zones = {}
	for k, v in to do
		out[k] = (from[k] or 0) * (1 - u) + v * u
	end
	for k, v in from do
		if out[k] == nil then
			out[k] = v * (1 - u)
		end
	end
	return out
end

function ReceiveContact.rateLimit(prev: Vector3, goal: Vector3, maxSpeed: number, dt: number): Vector3
	local d = goal - prev
	local cap = math.max(maxSpeed * dt, 0)
	if d.Magnitude <= cap then
		return goal
	end
	return prev + d.Unit * cap
end

function ReceiveContact.ramp(t: number, start: number, full: number): number
	if full <= start then
		return if t >= full then 1 else 0
	end
	return smooth((t - start) / (full - start))
end

function ReceiveContact.ikWeight(t: number, tc: number, frame: number, p: Params): number
	local hold = tc + math.max(frame, 0)
	if t <= hold then
		return ReceiveContact.ramp(t, tc - p.IkLead, tc - p.IkFull)
	end
	if not (p.IkRelease > 0) then
		return 0
	end
	return 1 - smooth((t - hold) / p.IkRelease)
end

-- T-202 part 2d (A-207): the envelope's tc ease (see the header). Flat values so checkpoints copy it by value.
-- R-218: `prev` / `prevNow` (the raw tc two frames back) and `lastNow` give the drift slope; `skip` marks a switch frame
-- (the next frame records without testing).
export type TcEase = {
	last: number?,
	lastNow: number?,
	prev: number?,
	prevNow: number?,
	skip: boolean?,
	from: number?,
	to: number?,
	at: number?,
	dur: number?,
}

local function easeRead(e: TcEase, now: number): number?
	local from, to, at, dur = e.from, e.to, e.at, e.dur
	if from == nil or to == nil or at == nil or dur == nil then
		return nil
	end
	if not (dur > 0) or now - at >= dur then
		return nil -- done: the raw tc
	end
	return from + (to - from) * smooth((now - at) / dur)
end

-- R-218: is this frame's raw tc a switch? A jump in the tc's per-frame change, not a big change: the step from `last`
-- against the drift slope of the two frames before (a linear drift, our root moving along the ball's line, gives 0 at
-- every frame rate). The first-difference test while there's no slope yet; no test on the frame after a switch.
local function isSwitch(e: TcEase, raw: number, now: number, jump: number): boolean
	local last, lastNow = e.last, e.lastNow
	if last == nil or lastNow == nil or e.skip then
		return false
	end
	local prev, prevNow = e.prev, e.prevNow
	if prev == nil or prevNow == nil or not (lastNow - prevNow > 1e-9) then
		return math.abs(raw - last) > jump
	end
	local expected = (last - prev) * (now - lastNow) / (lastNow - prevNow)
	return math.abs((raw - last) - expected) > jump
end

-- The tc the envelope reads this frame for the raw tc `raw` at drawn time `now` (`frame` = this frame's dt, as the
-- weights take it); updates `e` in place.
function ReceiveContact.tcEase(e: TcEase, raw: number, now: number, p: Params, frame: number?): number
	if not (finite(raw) and finite(now)) then
		table.clear(e)
		return raw
	end
	local cur = easeRead(e, now)
	local switched = isSwitch(e, raw, now, math.max(p.TcJump, 0))
	if switched then
		local from = cur or e.last :: number
		local fr = frame or 0
		-- A-209: nothing to hide when the switch leaves this frame's two weights where they were: snap
		local same = math.abs(
			ReceiveContact.ikWeight(now, from, fr, p) - ReceiveContact.ikWeight(now, raw, fr, p)
		) <= 1e-6 and math.abs(
			ReceiveContact.bodyWeight(now, from, fr, p) - ReceiveContact.bodyWeight(now, raw, fr, p)
		) <= 1e-6
		if same then
			e.from, e.to, e.at, e.dur = nil, nil, nil, nil
		else
			-- A-253 (3): a bigger switch eases longer (the T-244 box's entry sits ~4 x further ahead of the closest
			-- approach than the slab's), so the weights' extra step a frame stays the same share of the switch
			local base = math.max(p.TcEase, 0)
			local scaled =
				math.min((p.TcEaseGain or 0) * math.abs(raw - from), math.max(p.TcEaseMax or 0, base))
			local dur = math.min(math.max(base, scaled), math.max(raw - now, 0))
			e.from, e.to, e.at, e.dur = from, raw, now, dur
		end
	elseif cur ~= nil then
		-- drift during an ease moves its end, and the cap keeps it: the read reaches the tc no later than the tc (R-218)
		e.to = raw
		e.dur = math.min(e.dur :: number, math.max(raw - (e.at :: number), 0))
	else
		e.from, e.to, e.at, e.dur = nil, nil, nil, nil
	end
	e.prev, e.prevNow = e.last, e.lastNow
	e.last, e.lastNow, e.skip = raw, now, switched
	return easeRead(e, now) or raw
end

function ReceiveContact.leanDeg(t: number, tc: number, spineShare: number, p: Params): number
	local lr = ReceiveContact.leanReach(p)
	local need = if lr > 0 then math.clamp(spineShare / lr, 0, 1) else 0
	return p.MaxLean * need * ReceiveContact.ramp(t, tc - p.LeanLead, tc - p.IkFull)
end

function ReceiveContact.frameBar(dt: number, p: Params): number
	if frameCapPerFrame then
		return p.FrameCap -- A-229 mutant: the old per-drawn-frame cap (360 deg/s at 30 fps)
	end
	return p.FrameCap * 60 * math.max(dt, 0)
end

function ReceiveContact.stepLimit(dt: number, t: number, tc: number, p: Params): number
	local late = t >= tc - p.LastWindow and t <= tc
	return math.min((if late then p.LastRate else p.Rate) * math.max(dt, 0), ReceiveContact.frameBar(dt, p))
end

-- The platform target and normal (see the header). `toBall` = horizontal direction from the body to the ball.
function ReceiveContact.platform(
	ball: Vector3,
	vIn: Vector3,
	vOut: Vector3,
	radius: number,
	toBall: Vector3,
	dig: boolean,
	p: Params
): (Vector3, Vector3)
	local a = if vIn.Magnitude > 1e-6 then -vIn.Unit else Vector3.yAxis
	local b = if vOut.Magnitude > 1e-6 then vOut.Unit else Vector3.yAxis
	local n = a + b
	n = if n.Magnitude > 1e-6 then n.Unit else Vector3.yAxis
	if dig and p.DigBias ~= 0 then
		local axis = n:Cross(Vector3.yAxis)
		if axis.Magnitude > 1e-6 then
			local up = math.acos(math.clamp(n.Y, -1, 1))
			n = CFrame.fromAxisAngle(axis.Unit, math.min(math.rad(p.DigBias), up)):VectorToWorldSpace(n)
		end
	end
	local tb = flat(toBall)
	if tb.Magnitude > 1e-6 then
		local u = tb.Unit
		local back = n:Dot(u)
		if back < 0 then -- the normal points back at the body: the platform would sit past the ball
			n = n - u * back
			n = if n.Magnitude > 1e-6 then n.Unit else Vector3.yAxis
		end
	end
	return ball - n * radius, n
end

function ReceiveContact.forearmPoint(
	lWrist: Vector3,
	rWrist: Vector3,
	lElbow: Vector3,
	rElbow: Vector3,
	proximal: number
): Vector3
	local function up(w: Vector3, e: Vector3): Vector3
		local d = e - w
		return if d.Magnitude > 1e-9 then w + d.Unit * math.min(proximal, d.Magnitude) else w
	end
	return (up(lWrist, lElbow) + up(rWrist, rElbow)) / 2
end

-- The draw-only nudge at time `t` toward closing `gap`: eased in over [tc - CheatLead, tc], full from tc on (R-206).
function ReceiveContact.cheat(gap: Vector3, t: number, tc: number, p: Params): Vector3
	local ease = if p.CheatLead > 0
		then math.clamp((t - (tc - p.CheatLead)) / p.CheatLead, 0, 1)
		else (if t >= tc then 1 else 0)
	return capVertFirst(gap * ease, p.CheatMax)
end

-- The cheat `since` s after the touch: the part across `along` (the outgoing path) gone by SideTime s (linear), the
-- part along it x AlongDecay per 60-fps frame (R-206: seconds, so 30 / 60 / 144 fps look the same).
function ReceiveContact.decay(offset: Vector3, along: Vector3, since: number, p: Params): Vector3
	local u = if along.Magnitude > 1e-9 then along.Unit else Vector3.zero
	local a = u * offset:Dot(u)
	local s = offset - a
	local sec = math.max(since, 0)
	local sk = if p.SideTime > 0 then math.clamp(1 - sec / p.SideTime, 0, 1) else 0
	return a * (p.AlongDecay ^ (sec * 60)) + s * sk
end

-- T-202 item 7: a released nudge `since` s later: decay, faded to nothing over the second half of `limit` s (exactly
-- zero from `limit` on: the drawn ball is back on its real path).
function ReceiveContact.settle(
	offset: Vector3,
	along: Vector3,
	since: number,
	limit: number,
	p: Params
): Vector3
	if not (limit > 0) or not (since < limit) then
		return Vector3.zero
	end
	local fade = math.clamp((limit - since) / (limit / 2), 0, 1)
	return ReceiveContact.decay(offset, along, since, p) * fade
end

-- T-202 item 7: a body asks the drawn ball for its platform gap only while it is really reaching (reach weight
-- >= NudgeWeight) and the contact is near: from one frame before the cheat's ease-in to one frame after the contact.
function ReceiveContact.asksNudge(w: number, t: number, tc: number, frame: number, p: Params): boolean
	local f = math.max(frame, 0)
	return w >= p.NudgeWeight and t >= tc - p.CheatLead - f and t <= tc + f
end

-- T-202 item 7: of two bodies' asks, the one whose contact comes first (the ball reaches it first); `a` on a tie.
export type Ask = { key: any, gap: Vector3, tc: number }
function ReceiveContact.firstAsk(a: Ask?, b: Ask?): Ask?
	if a == nil or b == nil then
		return a or b
	end
	return if b.tc < a.tc then b else a
end

function ReceiveContact.newNudge(): Nudge
	return { key = nil, gap = nil, tc = nil, live = false, last = Vector3.zero, rel = nil }
end

-- The receiving body's platform gap (platform point -> where the ball must be drawn at the contact, minus where it
-- really is then) and the contact's time on the drawn clock, for the drawn path `key`. nil / a non-finite value clears it.
function ReceiveContact.nudgeSource(n: Nudge, key: any?, gap: Vector3?, tc: number?)
	if key == nil or gap == nil or tc == nil or not finite(tc) or not finite(gap.X + gap.Y + gap.Z) then
		n.key, n.gap, n.tc = nil, nil, nil
		return
	end
	n.key, n.gap, n.tc = key, gap, tc
end

-- The nudge on this drawn frame (see the header). `key` = the path drawn now, `t` its drawn clock, `frame` the drawn
-- frame's length, `localNow` the real local clock (the release runs on it: the drawn clock may jump at our own touch),
-- `flying` = the ball is drawn in flight, `along` = the drawn path's velocity now, `untilEvent` = s until its next
-- bounce / net hit / landing, `limit` = Ball.ReconcileTime. May be called again in the same frame (a redraw).
function ReceiveContact.nudgeStep(
	n: Nudge,
	key: any?,
	t: number,
	frame: number,
	localNow: number,
	flying: boolean,
	along: Vector3,
	untilEvent: number,
	limit: number,
	p: Params
): Vector3
	local gap, tc = n.gap, n.tc
	local live = flying
		and key ~= nil
		and n.key == key
		and gap ~= nil
		and tc ~= nil
		and finite(t)
		and t <= tc + math.max(frame, 0)
	if n.live and not live and n.last.Magnitude > 1e-6 then
		-- the touch swapped the path / the ball passed / the body let go: release what was drawn
		n.rel = {
			at = localNow,
			offset = n.last,
			along = along,
			limit = math.min(limit, math.max(untilEvent, 0)),
		}
	end
	n.live = live
	local out = Vector3.zero
	local rel = n.rel
	if rel then
		local since = localNow - rel.at
		if not flying or not (since < rel.limit) or not (since >= 0) then
			n.rel = nil
		else
			out = ReceiveContact.settle(rel.offset, rel.along, since, rel.limit, p)
		end
	end
	if live and gap and tc then
		out += ReceiveContact.cheat(gap, t, tc, p)
	end
	if out.Magnitude > p.CheatMax then
		out = out.Unit * p.CheatMax
	end
	n.last = out
	return out
end

-- T-202 part 2b: the body layer's weight: 0 until tc - ZoneLead, full by tc - IkFull, held to tc + one frame, then out
-- over BodyRelease s.
function ReceiveContact.bodyWeight(t: number, tc: number, frame: number, p: Params): number
	local hold = tc + math.max(frame, 0)
	if t <= hold then
		return ReceiveContact.ramp(t, tc - p.ZoneLead, tc - p.IkFull)
	end
	if not (p.BodyRelease > 0) then
		return 0
	end
	return 1 - smooth((t - hold) / p.BodyRelease)
end

-- The body weight one frame on once the prediction has ended without a touch (a ball that passed): down linearly over
-- BodyRelease s, so the lunge never snaps back.
function ReceiveContact.releaseStep(bw: number, dt: number, p: Params): number
	if not (p.BodyRelease > 0) then
		return 0
	end
	return math.max(0, bw - math.max(dt, 0) / p.BodyRelease)
end

-- The zones for a budget: side = the lunge's X share / LungeReach, height = the contact's height above the root.
function ReceiveContact.zonesFor(b: Budget, d: Vector3, p: Params): Zones
	local side = if p.LungeReach > 0 then b.lunge.X / p.LungeReach else 0
	return ReceiveContact.zoneWeights(side, d.Y + p.Up, p)
end

type Pose = PoseMath.Pose

-- The zone keys blended by `zones` (a delta pose; Right keys are the mirrored Left ones).
function ReceiveContact.zoneDelta(zones: Zones, p: Params): Pose
	local keys = p.ZoneKeys or {}
	local out: Pose = {}
	for name, wgt in zones do
		if wgt > 1e-6 then
			local key: Pose? = nil
			if string.sub(name, -5) == "Right" then
				local left = keys[string.sub(name, 1, -6) .. "Left"]
				key = if left then PoseMath.mirror(PoseMath.expand(left)) else nil
			else
				local k = keys[name]
				key = if k then PoseMath.expand(k) else nil
			end
			if key then
				out = PoseMath.add(out, key, wgt)
			end
		end
	end
	local waist = out.Waist
	if p.Rigid >= 0.5 and waist and waist.roll then
		-- T-208 item 2: the keys' roll drops the ball-side shoulder; with the rigid platform ReceiveContact.tilt sets it
		local o = table.clone(out)
		o.Waist = { pitch = waist.pitch, yaw = waist.yaw, offset = waist.offset }
		return o
	end
	return out
end

-- T-208 item 2 ("tilt, no twist", SIDE_RECEIVE.md §1 item 4): the Waist roll (PoseMath degrees; + = the left shoulder
-- down, by FK) that turns the rigid platform's face toward the pass: the platform normal `n` leans sideways by phi in
-- the root's frontal plane (phi = atan2(n.X, max(n.Y, 0)) in root axes, + = toward the root's right); a roll of -phi
-- carries the joined arms' face by the same phi, so the shoulder on the side n leans away from goes up. For a ball on
-- the left passed back toward the middle n leans right: the ball-side (left) shoulder up, the far one down. Clamped to
-- +-TiltMax; nil / zero / NaN n -> 0. The chest's yaw stays 0 (no twist).
function ReceiveContact.tilt(n: Vector3?, rootCF: CFrame, p: Params): number
	if n == nil or not (n.Magnitude > 1e-6) then
		return 0
	end
	local l = rootCF:VectorToObjectSpace(n)
	if not (finite(l.X) and finite(l.Y)) then
		return 0
	end
	if math.abs(l.X) < 1e-9 then
		return 0
	end
	local cap = math.max(p.TiltMax, 0)
	return math.clamp(-math.deg(math.atan2(l.X, math.max(l.Y, 0))), -cap, cap)
end

-- A-214 item 1: the side share the visible tilt reads: the lunge share's X / LungeReach (as zonesFor), clamped to
-- [-1, 1], right + (NaN / no LungeReach -> 0).
function ReceiveContact.tiltSide(b: Budget, p: Params): number
	local x = if p.LungeReach > 0 then b.lunge.X / p.LungeReach else 0
	return if finite(x) then math.clamp(x, -1, 1) else 0
end

-- A-214 item 1 (technique.md §2 item 5: "the shoulders are level while moving and tilted at contact"): the time the
-- receive plan's feet are all down, from which the tilt eases in. The later of the plan's commit (its first frame),
-- the step-shuffle's last plant (`plant`, nil = no shuffle) and the body layer's own step landing: its near foot is
-- lifted StepLift x sin(pi x the ungated ramp, A-216 item 3) until the ramp is full at tc - IkFull (bodyWeight; `tc` = the eased tc that weight reads). Exact in
-- time (no frame quantization), so the tilt is the same at every frame rate. NaN parts are skipped.
function ReceiveContact.tiltLand(commit: number, plant: number?, tc: number, p: Params): number
	local land = if finite(commit) then commit else -math.huge
	if plant and finite(plant) then
		land = math.max(land, plant)
	end
	if finite(tc) then
		land = math.max(land, tc - math.max(p.IkFull, 0))
	end
	return land
end

-- A-214 item 1: the ease-out phase one frame on: rises by dt / TiltIn while the contact is still ahead (`held`), falls
-- by dt / TiltIn otherwise (the touch, the contact gone), so the tilt eases out over TiltIn and never snaps. NaN -> 0.
function ReceiveContact.tiltOut(u: number, held: boolean, dt: number, p: Params): number
	local cur = if finite(u) then math.clamp(u, 0, 1) else 0
	local step = if p.TiltIn > 0 then math.max(if finite(dt) then dt else 0, 0) / p.TiltIn else 1
	return math.clamp(cur + (if held then step else -step), 0, 1)
end

-- A-214 item 1: the tilt's share s at time `t`: the smoothstep over TiltIn from `land` (0 before: a foot is in the air,
-- so the shoulders stay level) x the smoothstep of the ease-out phase `out`. If the contact comes first the tilt is
-- partial at contact (honest; not sped up). nil / NaN land -> 0.
function ReceiveContact.tiltShare(t: number, land: number?, out: number, p: Params): number
	if land == nil or not finite(t) or land ~= land then
		return 0
	end
	local inU = if p.TiltIn > 0 then (t - land) / p.TiltIn else (if t >= land then 1 else 0)
	return smooth(if finite(inU) then inU else (if inU > 0 then 1 else 0))
		* smooth(if finite(out) then out else 0)
end

-- A-214 item 1: the Waist roll (PoseMath deg; + = the left shoulder down) the rigid receive draws: s x (the normal's
-- term (tilt, <= TiltMax) + TiltSide x side), clamped to +-TiltMax. A right ball (side > 0) needs the right shoulder up
-- = + roll, so the side term carries + side. Gating the normal's term by s too keeps the shoulders level while a foot
-- is in the air (the answer's "level while moving"; the term is <= 1.6 deg on the Studio balls).
function ReceiveContact.tiltRoll(n: Vector3?, rootCF: CFrame, side: number, tiltS: number, p: Params): number
	local s = if finite(tiltS) then math.clamp(tiltS, 0, 1) else 0
	if not (s > 0) then
		return 0
	end
	local sd = if finite(side) then math.clamp(side, -1, 1) else 0
	local cap = math.max(p.TiltMax, 0)
	return math.clamp(s * (ReceiveContact.tilt(n, rootCF, p) + math.max(p.TiltSide, 0) * sd), -cap, cap)
end

-- A-214 item 2 lever 2 ("the lean from the legs and pelvis, the tilt from the shoulder girdle"): the pelvis rolls the
-- near hip down by `roll` deg (PoseMath Root roll; a right ball's right hip down = - roll: -PelvisRoll x s x side x w),
-- the Waist takes the opposite roll so the shoulder line is where it was (item 1's tilt goes on top), and the legs are
-- re-solved to the ankles they stood on (pinFeet at the legs' reach, soles planted). The trunk's base tips toward the
-- ball. ~0 / NaN roll -> the pose itself.
function ReceiveContact.applyPelvis(pose: Pose, roll: number, legs: Legs, p: Params): Pose
	if not (finite(roll) and math.abs(roll) > 1e-9) then
		return pose
	end
	local pins = PoseMath.anklePoints(pose, legs.hipHalfWidth, legs.thigh, legs.shin)
	local rootJ: PoseMath.JointPose = pose.Root or {}
	local waist: PoseMath.JointPose = pose.Waist or {}
	local o = table.clone(pose)
	o.Root = { pitch = rootJ.pitch, yaw = rootJ.yaw, roll = (rootJ.roll or 0) + roll, offset = rootJ.offset }
	o.Waist = { pitch = waist.pitch, yaw = waist.yaw, roll = (waist.roll or 0) - roll, offset = waist.offset }
	local len = (legs.thigh + legs.shin) * math.clamp(math.min(legs.reach, p.LegReach), 0.5, 1)
	o = PoseMath.pinFeet(o, {
		pin = pins,
		Left = len,
		Right = len,
		hipHalfWidth = legs.hipHalfWidth,
		thigh = legs.thigh,
		shin = legs.shin,
	}, 1)
	return PoseMath.footPlant(o)
end

-- A-217 item 1: the shared elbow bend (deg) at time `t` for a contact at `tc`: the hold's bend `hold` eased (smoothstep)
-- to ElbowSet over tc - ElbowFrom ... tc - ElbowBy, ElbowSet from then on (through the contact and the hold after it).
-- A nil / non-finite tc keeps the hold's bend.
function ReceiveContact.elbowSet(hold: number, t: number, tc: number?, p: Params): number
	if tc == nil or not finite(tc) or not finite(t) then
		return hold
	end
	local u = ReceiveContact.ramp(t, tc - p.ElbowFrom, tc - p.ElbowBy)
	return hold + (p.ElbowSet - hold) * u
end

-- A-217 item 1: the pose's shared elbow bend (the mean of both elbows' pitch: one value, the shape stays joined).
function ReceiveContact.elbowHold(pose: Pose): number
	local l = ((pose.LeftElbow or {}) :: PoseMath.JointPose).pitch or 0
	local r = ((pose.RightElbow or {}) :: PoseMath.JointPose).pitch or 0
	return (l + r) / 2
end

-- A-217 item 1: `pose` with both elbows' pitch moved toward `e` by the weight `w` (one shared value for both arms;
-- pose itself when nothing moves).
function ReceiveContact.setElbows(pose: Pose, e: number, w: number): Pose
	w = math.clamp(if w == w then w else 0, 0, 1)
	if not finite(e) or w <= 0 then
		return pose
	end
	local out: Pose? = nil
	for _, name in { "LeftElbow", "RightElbow" } do
		local j: PoseMath.JointPose = pose[name] or {}
		local p0 = j.pitch or 0
		local p1 = p0 + (e - p0) * w
		if math.abs(p1 - p0) > 1e-9 then
			out = out or table.clone(pose);
			(out :: Pose)[name] = { pitch = p1, roll = j.roll, yaw = j.yaw, offset = j.offset }
		end
	end
	return out or pose
end

-- T-208 item 2: `pose` with the Waist rolled by `roll` x `w` degrees on top of its own roll (pose itself when ~0).
function ReceiveContact.applyTilt(pose: Pose, roll: number, w: number): Pose
	local r = roll * math.clamp(if w == w then w else 0, 0, 1)
	if not (math.abs(r) > 1e-9) then
		return pose
	end
	local waist: PoseMath.JointPose = pose.Waist or {}
	local out = table.clone(pose)
	out.Waist = { pitch = waist.pitch, roll = (waist.roll or 0) + r, yaw = waist.yaw, offset = waist.offset }
	return out
end

export type Legs = { hipHalfWidth: number, thigh: number, shin: number, reach: number }
export type BodyInfo = {
	shift: Vector3,
	-- R-220: the hips' wanted shift after the HipSpeed rate limit and before the far leg's give-way / the high-ball
	-- cap / the drop fit: the next frame rate-limits from this, so the give-way is taken fresh each frame (limiting
	-- from the given-way shift let the per-frame give-way race the per-frame HipSpeed x dt growth: the hips settled
	-- lower at 144 fps than at 60, 0.36 vs 0.81 on a 5.5-stud ball)
	want: Vector3,
	slide: number,
	step: number,
	near: string?,
	feet: PoseMath.FeetPin,
	pose: Pose,
	-- A-219: the weight the layer was drawn at (the caller's w, or less while the legs' rate held it back); the next
	-- frame's bisection starts from it
	w: number,
	-- R-223 item 2: this frame's input pose's Root offset (the next frame measures the layer's own Root move from it)
	input: Vector3?,
	-- A-255: the weight the caller asked for this frame (before the legs' rate held it back): a falling ask is a let-go
	-- even while the drawn weight `w` still lags under it (the HipStep cap)
	ask: number?,
}
-- last frame's BodyInfo (shift, R-220 want, output pose; A-214: the near foot's step, for the hip cap; A-219: the
-- weight drawn, nil = an old caller: the leg-rate bisection is off)
-- R-223 item 2: `input` = the input pose's Root offset that frame (BodyInfo.input; nil = an old caller: the layer's own
-- Root move isn't capped)
export type BodyPrev = {
	shift: Vector3,
	want: Vector3?,
	pose: Pose,
	step: number?,
	w: number?,
	input: Vector3?,
	ask: number?, -- A-255: last frame's asked weight (BodyInfo.ask)
}

local LEG_JOINTS = table.freeze({ "LeftHip", "RightHip", "LeftKnee", "RightKnee", "LeftAnkle", "RightAnkle" })
-- A-219: the worst leg joint's whole turn (PoseGuard.jointStep: pitch, roll and yaw together) between two poses (deg).
function ReceiveContact.legStep(a: Pose, b: Pose): number
	local m = 0
	for _, j in LEG_JOINTS do
		if a[j] ~= nil or b[j] ~= nil then
			m = math.max(m, PoseGuard.jointStep(j, a[j], b[j]))
		end
	end
	return m
end
-- A-219: the most a leg joint may turn this frame (deg): LegRate x dt (720 deg/s: 12 a 60-fps frame, 24 at 30, 5 at
-- 144); no dt (an old caller) or no LegRate: FrameCap a frame, as before.
function ReceiveContact.legBar(dt: number?, p: Params): number
	local rate = p.LegRate
	if dt and finite(dt) and dt > 0 and rate and finite(rate) and rate > 0 then
		return rate * dt
	end
	return math.max(p.FrameCap, 0)
end
local LEG_SEARCH = 8 -- A-219: bisection rounds for the body layer's kept progress (1 / 256)
local function rootOffsetOf(q: Pose): Vector3
	return ((q.Root or {}) :: PoseMath.JointPose).offset or Vector3.zero
end
-- R-223 test readout (_bodyStatsForTests): running counts of the body layer's `layer` solves and of the frames each
-- leg-rate fallback fired (noProgress: no fraction of the progress fit, the whole step with capLegs; letGo: the
-- let-go's capLegs). Monotonic; callers diff them around a call.
local bodyStats = { layers = 0, noProgress = 0, letGo = 0 }
function ReceiveContact._bodyStatsForTests(): { layers: number, noProgress: number, letGo: number }
	return table.clone(bodyStats)
end
-- R-223 item 2 mutants (tests only; both false in play): `depthJump` = the near foot's old target (the far foot's
-- depth at once), `replantFree` = the fallbacks' re-plant without its hip-room clamp. A-255: `replantScalar` = the
-- re-plant's old budget (the cap minus the move so far, not the clamp on the sum); `replantWhole` = no ReplantShare cap
-- on the pull-back (the layer undoes it next frame: the hips pop).
-- A-216 item 3: `liftOnBw` = the body layer's step lift on the gated weight (the hovering near foot).
-- A-229: `frameCapPerFrame` = frameBar back to FrameCap a drawn frame (stepLimit's old cap).
local mutants = {
	depthJump = false,
	replantFree = false,
	replantScalar = false,
	replantWhole = false,
	liftOnBw = false,
	frameCapPerFrame = false,
}
function ReceiveContact._mutateForTests(name: string, on: boolean)
	assert((mutants :: any)[name] ~= nil, `no mutant {name}`)
	local m: any = mutants
	m[name] = on
	frameCapPerFrame = mutants.frameCapPerFrame
end

-- R-223 item 2 (A-224 (1b)): the leg-rate fallbacks' guard. After capLegs lagged the legs under this frame's Root, the
-- planted feet (`targets`' sides, not `skip`: the stepping foot in the air may lag) may have left their points: move
-- the Root flat by minus their mean drift, clamped to `room` (the frame's hip room net of the layer's own Root move
-- this frame; a flat move turns no sole, so no footPlant: it would undo capLegs' ankle lag). The rest is dropped, not carried (a carried correction would move the foot a
-- second time next frame). Leg angles unchanged, so the leg rate holds. Returns the pose and the Root move applied.
-- A-255: `used` = the capped Root move this frame already holds (a vector); then `room` is the frame's whole cap and the
-- re-plant is clamped on the sum (|used + move| <= room, or <= |used| when the frame is already over it), not on what
-- is left of the cap: the re-plant mostly pulls the Root back against the layer's own move (the planted feet were
-- carried off by it), so the old scalar budget starved it exactly when the feet had skated furthest. `replantShare` (with
-- `used`): the pull-back's own size <= replantShare x room (Anim.ReceiveContact.ReplantShare; nil = no such cap).
function ReceiveContact.replant(
	pose: Pose,
	targets: { [string]: Vector3 },
	skip: string?,
	room: number,
	legs: Legs,
	used: Vector3?,
	replantShare: number?
): (Pose, Vector3)
	local got = PoseMath.anklePoints(pose, legs.hipHalfWidth, legs.thigh, legs.shin) :: any
	local sum, n = Vector3.zero, 0
	for _, side in { "Left", "Right" } do
		local t = targets[side]
		if side ~= skip and t then
			sum += flat(got[side] - t)
			n += 1
		end
	end
	if n == 0 then
		return pose, Vector3.zero
	end
	local move = -sum / n
	if used and mutants.replantScalar then
		-- the A-255 mutant: the old budget (what's left of the cap after the move so far, whatever its direction)
		room, used = room - used.Magnitude, nil
	end
	if used and not mutants.replantFree then
		-- the largest s in [0, 1] with |used + s move| <= R (R >= |used|: s = 0 always fits)
		local R = math.max(room, used.Magnitude, 0)
		local mm = move:Dot(move)
		if mm > 1e-18 and (used + move).Magnitude > R then
			local um = used:Dot(move)
			local disc = um * um - mm * (used:Dot(used) - R * R)
			local sFit = if disc > 0 then (-um + math.sqrt(disc)) / mm else 0
			move *= math.clamp(sFit, 0, 1)
		end
		-- the pull-back itself <= share x room: next frame's layer re-solves from last frame's want (the re-plant isn't
		-- carried), so a whole pull-back comes straight back as next frame's own move on top of its step (row 68d's
		-- hips 0.0856 vs HipSpeed / 144 0.0833 at share 1)
		local cap = if replantShare and not mutants.replantWhole
			then math.max(replantShare, 0) * room
			else math.huge
		if move.Magnitude > cap then
			move = if cap > 1e-9 then move.Unit * cap else Vector3.zero
		end
	elseif not mutants.replantFree then
		local left = math.max(room, 0)
		if move.Magnitude > left then
			move = if left > 1e-9 then move.Unit * left else Vector3.zero
		end
	end
	if move.Magnitude <= 1e-9 then
		return pose, Vector3.zero
	end
	local out = table.clone(pose)
	local r: PoseMath.JointPose = pose.Root or {}
	out.Root = { pitch = r.pitch, yaw = r.yaw, roll = r.roll, offset = rootOffsetOf(pose) + move }
	return out, move
end

-- A-219: each leg of `pose` (hip, knee, ankle) moved at most `cap` deg (each joint's whole turn) from `prev`'s: a leg
-- over it is drawn at the largest fraction of the way from `prev`'s angles (one fraction for its three joints, by
-- bisection; pitch / roll / yaw linear). The last guard behind the body layer's progress bisection, for the frames
-- whose input pose already moved the legs (the step-close drawn under it): the leg lags a frame, nothing snaps.
function ReceiveContact.capLegs(pose: Pose, prev: Pose?, cap: number): Pose
	if prev == nil or not (cap >= 0) then
		return pose
	end
	local out = pose
	for _, side in { "Left", "Right" } do
		local names = { side .. "Hip", side .. "Knee", side .. "Ankle" }
		local function worst(q: Pose): number
			local m = 0
			for _, j in names do
				if prev[j] ~= nil or q[j] ~= nil then
					m = math.max(m, PoseGuard.jointStep(j, prev[j], q[j]))
				end
			end
			return m
		end
		if worst(out) > cap + 1e-6 then
			local base = out
			local function at(f: number): Pose
				local o = table.clone(base)
				for _, j in names do
					local a: PoseMath.JointPose = prev[j] or {}
					local b: PoseMath.JointPose = base[j] or {}
					local function mix(x: number?, y: number?): number?
						if x == nil and y == nil then
							return nil
						end
						local x0, y0 = x or 0, y or 0
						return x0 + (y0 - x0) * f
					end
					o[j] = {
						pitch = mix(a.pitch, b.pitch),
						roll = mix(a.roll, b.roll),
						yaw = mix(a.yaw, b.yaw),
						offset = b.offset,
					}
				end
				return o
			end
			local lo, hi = 0, 1
			for _ = 1, LEG_SEARCH + 4 do
				local m = (lo + hi) / 2
				if worst(at(m)) <= cap + 1e-6 then
					lo = m
				else
					hi = m
				end
			end
			out = at(lo)
		end
	end
	return out
end

local SIDE_X = { Left = -1, Right = 1 }
local BODY_FIT = 0.01 -- studs: a leg this close to its planted point has landed

-- The body layer (see the header). `base` = the ankle points to plant from (the hold's, kept from the layer's first
-- frame), nil = this pose's own. `prev` / `dt` (last frame's info) cap the hips at HipSpeed studs/s and the stepping
-- leg at legBar (LegRate x dt) a frame. A-219: and no leg joint turns more than legBar from last frame's drawn legs:
-- when this frame's weight and hip shift would, the layer is drawn at the largest fraction of the way from last
-- frame's (prev.w, prev.want) to them that keeps it (bisection; both feet stay on their planted points at every
-- fraction, so nothing skates); the rest comes on the next frames. w <= 0 returns `pose` itself, or, after a layered
-- frame, the hips eased back at HipStep (A-220) and then `pose` with a leg still catching up step-limited (call it on
-- until it returns nil info).
function ReceiveContact.body(
	pose: Pose,
	b: Budget,
	zones: Zones,
	w: number,
	legs: Legs,
	base: PoseMath.FeetPin?,
	p: Params,
	prev: BodyPrev?,
	dt: number?,
	gate: number? -- A-216 item 3: the reach gate `w` carries (w = the bodyWeight ramp x gate); nil = 1
): (Pose, BodyInfo?)
	local cap = ReceiveContact.legBar(dt, p)
	local function limitLeg(out: Pose, side: string, from: Pose): boolean
		local moved = false
		for _, j in { side .. "Hip", side .. "Knee" } do
			local a: PoseMath.JointPose = from[j] or {}
			local c: PoseMath.JointPose = out[j] or {}
			local function lim(x: number?, y: number?): number?
				if x == nil then
					return y
				end
				local v = math.clamp(y or 0, x - cap, x + cap)
				if math.abs(v - (y or 0)) > 1e-6 then
					moved = true
				end
				return v
			end
			out[j] =
				{ pitch = lim(a.pitch, c.pitch), roll = lim(a.roll, c.roll), yaw = c.yaw, offset = c.offset }
		end
		return moved
	end
	-- A-220: a let-go whose hips are still shifted (or whose layer is still partly drawn) eases them back at HipStep
	-- studs/s (time-based) from last frame's wanted shift and weight through the layer at weight 0 (the feet stay
	-- planted, a stepped foot comes home with the hips), the legs <= legBar and the Root <= HipStep by the bisection
	-- below; the plain let-go (legs only) takes over once the shift is home and the weight 0.
	local held = if prev then prev.want or prev.shift else nil
	local easing = not (w > 1e-4)
		and prev ~= nil
		and held ~= nil
		and (held.Magnitude > 1e-6 or (prev.w ~= nil and finite(prev.w) and prev.w > 1e-4))
		and dt ~= nil
		and finite(dt)
		and dt > 0
		and finite(p.HipStep)
		and p.HipStep > 0
	if easing then
		w = 0
	elseif not (w > 1e-4) then
		-- let go: done once neither leg is still catching up with the plain pose (a stepping leg is step-limited)
		if prev == nil then
			return pose, nil
		end
		-- A-219: done once the plain pose is within legBar of last frame's legs (every leg joint, the ankles too)
		if ReceiveContact.legStep(prev.pose, pose) <= cap + 1e-6 then
			return pose, nil
		end
		local out = table.clone(pose)
		limitLeg(out, "Left", prev.pose)
		limitLeg(out, "Right", prev.pose)
		out = PoseMath.footPlant(out)
		if ReceiveContact.legStep(prev.pose, out) > cap + 1e-6 then
			out = ReceiveContact.capLegs(out, prev.pose, cap)
			bodyStats.letGo += 1
			-- R-223 item 2: the planted feet back on the plain pose's points, within the let-go's HipStep room
			if dt and finite(dt) and dt > 0 and finite(p.HipStep) and p.HipStep > 0 then
				out = ReceiveContact.replant(
					out,
					PoseMath.anklePoints(pose, legs.hipHalfWidth, legs.thigh, legs.shin) :: any,
					nil,
					p.HipStep * dt,
					legs,
					rootOffsetOf(out) - rootOffsetOf(prev.pose)
				)
			end
		end
		return out,
			{
				shift = Vector3.zero,
				want = Vector3.zero,
				slide = 0,
				step = 0,
				near = nil,
				feet = PoseMath.anklePoints(out, legs.hipHalfWidth, legs.thigh, legs.shin),
				pose = out,
				w = 0,
				input = rootOffsetOf(pose),
				ask = 0,
			}
	end
	w = math.min(w, 1)
	local hw, thigh, shin = legs.hipHalfWidth, legs.thigh, legs.shin
	local feet0 = base or PoseMath.anklePoints(pose, hw, thigh, shin)
	local delta = ReceiveContact.zoneDelta(zones, p)
	local want = b.lunge * p.LungeHip + b.hips
	local goal = Vector3.new(want.X, math.clamp(want.Y, -math.max(p.DropMax, 0), 0), want.Z)
	-- the layer at weight `lw` with the hips' rate-limited shift `shift` (before the far leg's give-way)
	local function layer(lw: number, shift: Vector3): (Pose, BodyInfo)
		bodyStats.layers += 1
		local posed = PoseMath.add(pose, delta, lw)
		local rootJ: PoseMath.JointPose = posed.Root or {}
		local offset0 = rootJ.offset or Vector3.zero
		local wanted = shift
		local near: string? = if shift.X > 1e-4 then "Right" elseif shift.X < -1e-4 then "Left" else nil
		local slideV = flat(b.slide) * lw
		local function hipAt(side: string, s: Vector3): Vector3
			local cf = PoseMath.toCFrame(
				"Root",
				{ pitch = rootJ.pitch, yaw = rootJ.yaw, roll = rootJ.roll, offset = offset0 + s }
			)
			return cf * Vector3.new(SIDE_X[side] * hw, 0, 0)
		end
		-- the far foot (both when the shift is straight fore / aft) stays planted unless its leg would spread past LegFlat
		local midZ = (((feet0 :: any).Left :: Vector3).Z + ((feet0 :: any).Right :: Vector3).Z) / 2
		local targets = {} :: { [string]: Vector3 }
		local slid = 0
		for _, side in { "Left", "Right" } do
			if side ~= near then
				local target = (feet0 :: any)[side] + slideV
				-- T-205: the spread is measured from the ankles' mean depth: the Stance's 0.21 fore / aft stagger doesn't
				-- count, so a left ball and its mirror give way alike
				local d = hipAt(side, shift) - target
				local toHip = Vector3.new(d.X, 0, d.Z + target.Z - midZ)
				local excess = toHip.Magnitude - math.max(p.LegFlat, 0)
				if excess > 0 then
					local u = toHip.Unit
					local move = math.min(excess, math.max(p.SlideMax - slideV.Magnitude, 0))
					-- T-205: the slide stays sideways (both feet keep one depth along the look)
					target += Vector3.new(if toHip.X >= 0 then move else -move, 0, 0)
					-- past the slide the hips give way (pulled back toward the far foot)
					shift -= u * (excess - move)
				end
				targets[side] = target
				slid = math.max(slid, flat(target - (feet0 :: any)[side]).Magnitude)
			end
		end
		-- A-197 / T-205: high balls go up, not down. For the High zones' share h the budget's drop fades by h, the legs may
		-- straighten to legs.reach, and the sideways shift gives way to the largest one both legs reach with no drop (closed
		-- form below), blended by h: the arms take the rest of a high side ball.
		local high =
			math.clamp((zones.HighLeft or 0) + (zones.HighCentre or 0) + (zones.HighRight or 0), 0, 1)
		local reachK = math.min(legs.reach, p.LegReach)
		reachK += (math.max(legs.reach, reachK) - reachK) * high
		local len = (thigh + shin) * math.clamp(reachK, 0.5, 1)
		if high > 1e-4 then
			shift = Vector3.new(shift.X, shift.Y * (1 - high), shift.Z)
			-- along the shift (u), with r = the flat-sideways room a leg has at the hip's height and the Stance's depth: the far leg's
			-- hip moves |s| away from its foot (|s| + ax - hx <= r); the near foot steps StepOut x |s| out under a hip that
			-- moved |s| (ax - hx + (StepOut - 1)|s| <= r). Each bound is taken at the worse foot's height and depth (and
			-- both feet's X), so a left ball and its mirror give way alike (the Stance staggers its ankles 0.21)
			local dy, dz, ax, hx = 0, 0, 0, math.huge
			for _, side in { "Left", "Right" } do
				local foot = (feet0 :: any)[side] :: Vector3
				local hip = hipAt(side, Vector3.zero)
				dy = math.max(dy, math.abs(hip.Y - foot.Y))
				dz = math.max(dz, math.abs(hip.Z - foot.Z))
				ax = math.max(ax, math.abs(foot.X))
				hx = math.min(hx, math.abs(hip.X))
			end
			local r2 = len * len - dy * dy - dz * dz
			local capX = 0
			if r2 > 0 then
				local r = math.sqrt(r2)
				capX = r + hx - ax
				local out = math.max(p.StepOut, 0) - 1
				if out > 1e-6 then
					capX = math.min(capX, (r - (ax - hx)) / out)
				end
				capX = math.max(capX, 0)
			end
			local x = math.sign(shift.X) * math.min(math.abs(shift.X), capX)
			shift = Vector3.new(shift.X + (x - shift.X) * high, shift.Y, shift.Z)
		end
		local nearFrom: Vector3? = nil
		local nearFull: Vector3? = nil
		if near then
			local from = (feet0 :: any)[near] :: Vector3
			-- T-205: the near foot steps straight out sideways (root X), never forward or back past the planted foot: it lands
			-- at the far foot's depth along the look (a square, wide stance; the Stance's own stagger closes as it steps)
			local farSide = if near == "Left" then "Right" else "Left"
			local farZ = ((targets :: any)[farSide] :: Vector3).Z
			-- R-223 item 2: the depth closes continuously in the shift: by the larger of the step's own sideways move
			-- (|dz| <= |dx|) and the hips' progress toward the planned sideways shift (|wanted.X| / |goal.X|, the
			-- denominator floored at the stagger so a near-centre plan can't jump it), so at full progress it is the
			-- whole stagger as before and at shift.X 1e-4 the foot is still home. It used to jump the whole stagger at
			-- once, so no fraction of a starting step fit the leg rate (the first layer frame lagged the legs by
			-- capLegs under a moved Root: a planted ankle slid 0.116 at 144 fps) and the foot jumped home when the
			-- let-go's shift reached 0 (the plain let-go dragged it 0.10 a frame on most balls at 144).
			local stepX = shift.X * math.max(p.StepOut, 0)
			local dzFull = farZ - from.Z
			local adz = math.abs(dzFull)
			local close = if adz > 1e-6
				then math.clamp(
					math.max(math.abs(stepX) / adz, math.abs(wanted.X) / math.max(math.abs(goal.X), adz)),
					0,
					1
				)
				else 1
			local z = if mutants.depthJump then farZ else from.Z + dzFull * close
			local target = Vector3.new(from.X + stepX, from.Y, z)
			-- the step never spreads the near leg past StepFlat (it lands inside the hip's abduction range): only the step's
			-- sideways part gives way
			local hip = hipAt(near, shift)
			local dz = target.Z - hip.Z
			local room = math.sqrt(math.max(p.StepFlat * p.StepFlat - dz * dz, 0))
			local dx = target.X - hip.X
			if math.abs(dx) > room then
				local x = hip.X + math.sign(dx) * room
				-- never past the foot's own start inward (the step only ever goes out)
				if (x - from.X) * (target.X - from.X) < 0 then
					x = from.X
				end
				target = Vector3.new(x, target.Y, target.Z)
			end
			nearFrom, nearFull = from, target
		end
		-- A-216 item 3: the step's lift reads the ungated ramp (lw / gate), so the near foot is down once the ramp is
		-- full (tc - IkFull, before the last StepStop) whatever the reach gate: on the gated weight a ball at gate 0.5
		-- held the foot at its full lift through the contact (SIDE_RECEIVE.md §1 item 5: the feet stop before contact)
		local liftU = lw
		if not mutants.liftOnBw and gate and finite(gate) and gate > 1e-4 then
			liftU = math.clamp(lw / gate, 0, 1)
		end
		local lift = Vector3.yAxis * (math.max(p.StepLift, 0) * math.sin(math.pi * liftU))
		local function solve(drop: number, k: number): (Pose, number, number)
			if near then
				targets[near] = (nearFrom :: Vector3):Lerp(nearFull :: Vector3, k) + lift
			end
			local o = table.clone(posed)
			o.Root = {
				pitch = rootJ.pitch,
				yaw = rootJ.yaw,
				roll = rootJ.roll,
				offset = offset0 + Vector3.new(shift.X, drop, shift.Z),
			}
			o = PoseMath.pinFeet(o, {
				pin = targets :: any,
				Left = len,
				Right = len,
				hipHalfWidth = hw,
				thigh = thigh,
				shin = shin,
			}, 1)
			local got = PoseMath.anklePoints(o, hw, thigh, shin)
			local farMiss, nearMiss = 0, 0
			for _, side in { "Left", "Right" } do
				local m = ((got :: any)[side] - (targets :: any)[side]).Magnitude
				if side == near then
					nearMiss = m
				else
					farMiss = math.max(farMiss, m)
				end
			end
			return o, farMiss, nearMiss
		end
		-- a hip drop the legs can't fold under (legIK's limits) would lift a foot: the largest drop (bisection, 6 halvings)
		-- the planted leg(s) land under (when no drop lands them either, the drop stays: raising the hips wouldn't help);
		-- then, if the stepping leg can't land, the longest step it can (the same)
		local drop = shift.Y
		-- a planted leg spread wide needs hip height for its abduction (§8 hip roll <= 50): its hip stays at least
		-- spread x cot(FarAbduct) above its ankle, so the drop eases off continuously as the spread grows
		local cot = 1 / math.tan(math.rad(math.clamp(p.FarAbduct, 5, 85)))
		for _, side in { "Left", "Right" } do
			if side ~= near then
				local hip = hipAt(side, Vector3.new(shift.X, 0, shift.Z))
				local t = (targets :: any)[side] :: Vector3
				local room = (hip.Y - t.Y) - Vector3.new(t.X - hip.X, 0, midZ - hip.Z).Magnitude * cot -- T-205: mean depth
				drop = math.max(drop, -math.max(room, 0))
			end
		end
		local out, farMiss, nearMiss = solve(drop, 1)
		if farMiss > BODY_FIT and drop < -1e-6 and select(2, solve(0, 1)) <= BODY_FIT then
			local lo, hi = 0, 1 -- fractions of the drop: lo lands, hi doesn't
			for _ = 1, 6 do
				local mid = (lo + hi) / 2
				local _, fm = solve(drop * mid, 1)
				if fm <= BODY_FIT then
					lo = mid
				else
					hi = mid
				end
			end
			drop *= lo
			out, farMiss, nearMiss = solve(drop, 1)
		end
		if near and nearMiss > BODY_FIT then
			local lo, hi = 0, 1
			for _ = 1, 6 do
				local mid = (lo + hi) / 2
				local _, _, nm = solve(drop, mid)
				if nm <= BODY_FIT then
					lo = mid
				else
					hi = mid
				end
			end
			out = solve(drop, lo)
		end
		shift = Vector3.new(shift.X, drop, shift.Z)
		local step = if near then flat((targets :: any)[near] - (nearFrom :: Vector3)).Magnitude else 0
		if near and prev then
			-- the stepping leg (in the air mid-step) turns at most legBar a frame: its knee would otherwise race as the step
			-- starts
			limitLeg(out, near, prev.pose)
		end
		out = PoseMath.footPlant(out)
		return out,
			{
				shift = shift,
				want = wanted,
				slide = slid,
				step = step,
				near = near,
				feet = table.clone(targets) :: any,
				pose = out,
				w = lw,
			}
	end
	local shift = goal * w
	if prev and dt then
		-- the hips move <= HipSpeed studs/s (A-220: HipStep while letting go); R-220: from last frame's wanted shift (nil
		-- want: an old caller, its shift)
		shift = ReceiveContact.rateLimit(
			prev.want or prev.shift,
			shift,
			if easing then p.HipStep else p.HipSpeed,
			dt
		)
	end
	local out, info = layer(w, shift)
	-- A-219: the layer's first frame (no prev, a frame time known) starts from the plain pose at weight 0, so entering
	-- the layer (the legs re-pinned at LegReach) is held to legBar too
	local from: BodyPrev? = prev
	if from == nil and dt and p.LegRate then
		from = { shift = Vector3.zero, want = Vector3.zero, pose = pose, w = 0, input = rootOffsetOf(pose) }
	end
	if from and dt and from.w and finite(from.w) then
		local last = from :: BodyPrev
		-- A-219: the legs <= legBar a frame: the largest fraction f of the way from last frame's (w, wanted shift) to
		-- this frame's that keeps every leg joint within legBar of last frame's drawn legs (f = 0: last frame's layer
		-- on this frame's input pose).
		local bar = ReceiveContact.legBar(dt, p) + 1e-6
		local w0 = math.clamp(last.w or 0, 0, 1)
		-- A-220: while the layer lets go (its weight falling, or the eased shift above) the drawn Root offset moves <=
		-- HipStep studs/s too (the shift's give-way / caps can hold it and then release it all at once). A-255: the
		-- asked weight falling counts too: when the legs' rate held the drawn weight under the ask, a release's first
		-- frames still ask for more than was drawn, and the layer took HipSpeed (2 x HipStep) on a let-go frame
		local askFell = last.ask ~= nil and finite(last.ask) and w < (last.ask :: number) - 1e-9
		local rootCap = if (easing or askFell or w < w0 - 1e-9)
				and finite(p.HipStep)
				and p.HipStep >= 0
			then p.HipStep * dt + 1e-6
			else math.huge
		local lastRoot = rootOffsetOf(last.pose)
		-- R-223 item 2 (A-224's HipSpeed row): otherwise the layer's own Root move (the drawn Root minus the input pose's,
		-- against last frame's) <= HipSpeed studs/s: the shift is rate-limited, but the legs' reach drop under a fore /
		-- aft shift came on top (1.04-1.19 x HipSpeed x dt on the flat-centre balls). Needs last frame's input (nil: an
		-- old caller, uncapped as before).
		local inRoot = rootOffsetOf(pose)
		local lastOwn = if last.input then lastRoot - last.input else nil
		local ownCap = if lastOwn
				and rootCap == math.huge
				and finite(p.HipSpeed)
				and p.HipSpeed > 0
			then p.HipSpeed * dt + 1e-6
			else math.huge
		local function ownMove(q: Pose): number
			return if lastOwn then ((rootOffsetOf(q) - inRoot) - lastOwn).Magnitude else 0
		end
		local function rootOk(q: Pose): boolean
			return (rootOffsetOf(q) - lastRoot).Magnitude <= rootCap and ownMove(q) <= ownCap
		end
		local function fits(q: Pose): boolean
			return ReceiveContact.legStep(last.pose, q) <= bar and rootOk(q)
		end
		if not fits(out) then
			local s0 = last.want or last.shift
			local function at(f: number): (Pose, BodyInfo)
				return layer(w0 + (w - w0) * f, s0:Lerp(shift, f))
			end
			-- R-225 item 3: at(0) solved once, shared by both bisections (at is pure: the output is identical)
			local o0, i0 = at(0)
			if fits(o0) then
				local lo, hi = 0, 1
				-- R-223 item 3: the last fitting midpoint's layer is kept (no second solve at lo)
				local keptOut: Pose?, keptInfo: BodyInfo? = nil, nil
				for _ = 1, LEG_SEARCH do
					local m = (lo + hi) / 2
					local mo, mi = at(m)
					if fits(mo) then
						lo, keptOut, keptInfo = m, mo, mi
					else
						hi = m
					end
				end
				if lo > 0 and keptOut and keptInfo then
					out, info = keptOut, keptInfo
				end
			end
			if not rootOk(out) then
				-- A-220: no progress fits the legs (they lag by capLegs below): the Root alone keeps its cap (R-223 item
				-- 2: the own-move cap too)
				local rootFits = rootOk
				if rootFits(o0) then
					local lo, hi = 0, 1
					local keptOut, keptInfo = o0, i0
					for _ = 1, LEG_SEARCH do
						local m = (lo + hi) / 2
						local mo, mi = at(m)
						if rootFits(mo) then
							lo, keptOut, keptInfo = m, mo, mi
						else
							hi = m
						end
					end
					out, info = keptOut, keptInfo
				end
			end
			-- no progress fits (f = 0 already over: the input pose moved the legs; or every f > 0 is: a step in the layer,
			-- e.g. the near foot starting out): holding the progress would stall the layer for good, so it takes this
			-- frame's whole step and the legs lag (capLegs)
			if ReceiveContact.legStep(last.pose, out) > bar then
				out = ReceiveContact.capLegs(out, last.pose, bar - 1e-6)
				-- R-223 item 2: the planted feet back on their points, within the frame's hip room (HipStep while
				-- letting go, else HipSpeed)
				-- A-255: on the capped move's own vector (the absolute Root move while letting go, else the layer's own)
				local speed = if rootCap < math.huge then p.HipStep else p.HipSpeed
				if finite(speed) and speed > 0 then
					local used = if rootCap == math.huge and lastOwn
						then (rootOffsetOf(out) - inRoot) - lastOwn
						else rootOffsetOf(out) - lastRoot
					out = ReceiveContact.replant(
						out,
						info.feet :: any,
						info.near,
						speed * dt,
						legs,
						used,
						p.ReplantShare
					)
				end
				info.pose = out
				bodyStats.noProgress += 1
			end
		end
	end
	if info then
		info.input = rootOffsetOf(pose)
		info.ask = w
	end
	return out, info
end

-- T-208 part A step 1: the rigid platform's hip room (ArmReach.rigidReceive's caps, root axes: X right, Y up, Z back)
-- net of the body layer's own shift this frame (`bodyShift`, its BodyInfo.shift; nil = none), so the two together stay
-- inside HipShift sideways, HipBack behind, ForeHips ahead, DropMax down and HipUp up. Sideways is symmetric (the
-- body's |X| comes off both ways). The step-shuffle's Travel (part A step 2) isn't in these caps: it moves the feet
-- and the hips together before the body layer (footLayer), and the budget is what's left after it (frame).
export type RigidCaps = { side: number, back: number, fore: number, down: number, up: number }
-- A-214 item 2 ("first, hips over the feet"): `step` = the body layer's near-foot step this frame (BodyInfo.step,
-- sideways, studs; nil = none): the feet's mean moved half of it, so the hips may sit HipShift past that mean: the
-- sideways cap grows by step / 2 (one-step and shuffle plans alike: the body layer steps on both).
function ReceiveContact.rigidCaps(bodyShift: Vector3?, p: Params, step: number?): RigidCaps
	local b = bodyShift or Vector3.zero
	local function room(cap: number, used: number): number
		local r = math.max(cap, 0) - math.max(used, 0)
		return if r > 0 then r else 0 -- NaN -> 0
	end
	local half = if step and finite(step) then math.max(step, 0) / 2 else 0
	return {
		side = room(p.HipShift + half, math.abs(b.X)),
		back = room(p.HipBack, b.Z),
		fore = room(p.ForeHips, -b.Z),
		down = room(p.DropMax, -b.Y),
		up = room(p.HipUp, b.Y),
	}
end

-- T-208 item 4 (part C): the feet by distance and time. `d` = the contact's sideways distance from the sweet spot (root
-- X, studs, signed), `lead` = s from now (the plan's time 0) to the contact. "None" (|d| <= NoStep): no step. "Step"
-- (lead < ShuffleTime: no time to move the body; or |d| <= OneStep with OneStepClose 0): the one lateral step
-- ReceiveContact.body already makes; travel 0. A-216 item 2 (OneStepClose 1): a one-step ball (|d| <= OneStep) with
-- the lead is a "Shuffle" of exactly one pair (pairs = 1).
-- "Shuffle" (A-212, a real step-close, SIDE_RECEIVE.md §1 item 5): the ball-side foot steps out to
-- `wide`, the far foot closes to `wide - g` (never narrower than the hips: the feet never cross or touch), the ball-side
-- foot out again ...: `pairs` step-close pairs of g = travel / pairs each, the last ball-side step back to the stance
-- width, so the hips (the feet's mean) end `travel` out and every planted foot stays <= StepFlat flat from its hip.
-- Back to back from time 0, each `stepTime` = min(ShuffleStep, (lead - StepStop) / steps) long, so the feet are still
-- from lead - StepStop; when the time doesn't fit the pairs at HipSpeed, fewer pairs (and less travel: the budget
-- keeps the rest). The step back (`back`) mirrors it: the far foot leads home, the ball-side foot closes.
export type FootStep = { foot: string, t0: number, t1: number, dx: number }
export type Footwork = {
	kind: string, -- "None" | "Step" | "Shuffle"
	side: string?, -- the ball side ("Left" | "Right"), nil for None
	travel: number, -- studs the drawn body ends off the root (signed, root X)
	stride: number, -- studs the longest step moves its foot (unsigned)
	stepTime: number,
	steps: { FootStep },
	back: { FootStep }, -- A-212: the step back (t0 / t1 relative to its start at stepTime each; footworkAt re-times them)
	pairs: number, -- A-212: step-close pairs (0 unless Shuffle)
	wide: number, -- A-212: the feet's sideways gap after a ball-side step out (studs; 0 unless Shuffle)
	close: number, -- A-212: the gap after the far foot closes (>= the hips' width)
}
-- A-212: the stance the step-close is planned from: the ankles' sideways gap (`width`), the hips' (`narrow`, the
-- closest the feet come) and the widest gap that keeps each planted foot <= StepFlat flat from its hip (`wide`).
export type Stance = { width: number, narrow: number, wide: number }

-- A-212: the stance of `pose` (its ankle points on `legs`): the hips move with the feet's mean, so a gap change of
-- `g` moves each foot g / 2 further from its hip; the wide gap is where the first foot reaches StepFlat (flat, with
-- its fore / aft offset from the hip kept: feet level in depth through the shuffle). At the R15 Stance a foot at
-- StepFlat is just past the legs' LegReach at the stance's hip height: footLayer's pinFeet sinks the hips <= 0.055 on
-- the widest frames (row 61b bounds it at 0.06; capping `wide` by the reach instead costs a third pair: STATUS A-212).
function ReceiveContact.stanceOf(pose: Pose, legs: Legs, p: Params): Stance
	local hh = math.max(legs.hipHalfWidth, 0)
	local a = PoseMath.anklePoints(pose, hh, legs.thigh, legs.shin)
	local rootCF = PoseMath.toCFrame("Root", pose.Root or {})
	local width = (a.Right :: Vector3).X - (a.Left :: Vector3).X
	local room = math.huge
	for _, side in { "Left", "Right" } do
		local hip = rootCF * Vector3.new(if side == "Left" then -hh else hh, 0, 0)
		local ankle = (a :: any)[side] :: Vector3
		local out = if side == "Left" then hip.X - ankle.X else ankle.X - hip.X -- outward from the hip
		local dz = ankle.Z - hip.Z
		room = math.min(room, math.sqrt(math.max(p.StepFlat * p.StepFlat - dz * dz, 0)) - out)
	end
	local narrow = 2 * hh
	if not finite(width) then
		width = narrow
	end
	return { width = width, narrow = narrow, wide = math.max(width + 2 * math.max(room, 0), width) }
end

-- A-212: the R15 receive Stance (Config.Anim.Poses.Stance on the T-062 legs: thigh 0.863, shin 0.9725, hips +-0.5),
-- measured by stanceOf; frame plans from it when the caller doesn't hand the pose's own (a row keeps them equal).
ReceiveContact.NominalStance = table.freeze({ width = 2.349, narrow = 1.0, wide = 2.703 }) :: Stance

local function noSteps(kind: string, side: string?): Footwork
	return {
		kind = kind,
		side = side,
		travel = 0,
		stride = 0,
		stepTime = 0,
		steps = {},
		back = {},
		pairs = 0,
		wide = 0,
		close = 0,
	}
end

function ReceiveContact.footwork(d: number, lead: number, p: Params, stance: Stance?): Footwork
	local ad = if finite(d) then math.abs(d) else 0
	if ad <= p.NoStep then
		return noSteps("None", nil)
	end
	local sign = if d < 0 then -1 else 1
	local side = if sign < 0 then "Left" else "Right"
	local far = if sign < 0 then "Right" else "Left"
	local window = (if finite(lead) then lead else 0) - math.max(p.StepStop, 0)
	local travel = math.min(ad - p.NoStep, math.max(p.Travel, 0))
	if not (lead >= p.ShuffleTime) or travel <= 1e-6 or window <= 1e-6 then
		return noSteps("Step", side)
	end
	-- A-216 item 2 (SIDE_RECEIVE.md §1 item 5: "about 1 m: one step with the ball-side foot, the far foot closes"): a
	-- one-step ball (|d| <= OneStep) with the lead for it takes a single step-close pair, travel <= |d| - NoStep (one
	-- pair's room; the budget keeps the rest)
	local one = ad <= p.OneStep
	if one and not ((p.OneStepClose or 0) >= 0.5) then
		return noSteps("Step", side) -- OneStepClose 0: the body layer's one lateral step (before A-216)
	end
	local s = stance or ReceiveContact.NominalStance
	local width = if finite(s.width) then s.width else 0
	local narrow = if finite(s.narrow) then math.min(s.narrow, width) else width
	local wideMax = if finite(s.wide) then math.max(s.wide, width) else width
	local room = wideMax - narrow -- the most one step-close pair moves the hips
	if room <= 1e-6 then
		return noSteps("Step", side)
	end
	-- the pairs the travel needs; fewer when the time doesn't fit them at HipSpeed (the hips move half a step,
	-- smoothstep peak 1.5 x the mean: 0.75 x step / stepTime)
	local function plan(k: number): (number, number, number, number)
		local g = math.min(travel, k * room) / k
		local st = math.min(math.max(p.ShuffleStep, 1e-3), window / (2 * k + 1))
		local wide = math.max(math.min(wideMax, width + g / 2), narrow + g)
		local big = math.max(g, wide - width, width - (wide - g))
		return g, st, wide, big
	end
	local k = if one then 1 else math.max(math.ceil(travel / room - 1e-9), 1)
	local g, st, wide, big = plan(k)
	while k > 1 and p.HipSpeed > 0 and 0.75 * big / st > p.HipSpeed + 1e-9 do
		k -= 1
		g, st, wide, big = plan(k)
	end
	if k == 1 and p.HipSpeed > 0 and 0.75 * big / st > p.HipSpeed + 1e-9 then
		-- even one pair is too fast: a shorter pair (the cheat / budget shows the rest)
		g = math.min(g, p.HipSpeed * st / 0.75)
		wide = math.max(math.min(wideMax, width + g / 2), narrow + g)
		big = math.max(g, wide - width, width - (wide - g))
	end
	local close = wide - g
	-- one direction: `first` foot out to `wide`, `trail` closes, ..., the first foot's last step back to the stance width
	local function sequence(first: string, trail: string, dir: number): { FootStep }
		local out: { FootStep } = {}
		local n = 2 * k + 1
		for i = 1, n do
			local foot = if i % 2 == 1 then first else trail
			local dx = if i == 1 then wide - width elseif i == n then width - close else g
			out[i] = { foot = foot, t0 = (i - 1) * st, t1 = i * st, dx = dir * dx }
		end
		return out
	end
	return {
		kind = "Shuffle",
		side = side,
		travel = sign * k * g,
		stride = big,
		stepTime = st,
		steps = sequence(side, far, sign),
		back = sequence(far, side, -sign),
		pairs = k,
		wide = wide,
		close = close,
	}
end

export type FeetAt = {
	feet: { [string]: number }, -- each foot's sideways move from its stance spot (root X, studs)
	lift: { [string]: number }, -- 0..1 each foot's swing (sin over its step; 0 = planted)
	hips: number, -- the hips' sideways move: the feet's mean
	planted: boolean, -- both feet on the ground
}
-- The footwork at plan time `t`. `backAt` (optional) = the plan time the hold ends: from then the plan's `back` steps
-- run (the far foot leads home, the ball-side foot closes; `backStep` each, default stepTime) and end at the stance.
function ReceiveContact.footworkAt(fw: Footwork, t: number, backAt: number?, backStep: number?): FeetAt
	local feet = { Left = 0, Right = 0 }
	local lift = { Left = 0, Right = 0 }
	local function run(s: FootStep, t0: number, t1: number)
		local u = if t1 > t0 then math.clamp((t - t0) / (t1 - t0), 0, 1) else (if t >= t1 then 1 else 0)
		feet[s.foot] += s.dx * smooth(u)
		if u > 0 and u < 1 then
			lift[s.foot] = math.max(lift[s.foot], math.sin(math.pi * u))
		end
	end
	for _, s in fw.steps do
		run(s, s.t0, s.t1)
	end
	if backAt and finite(backAt) then
		local st = if backStep and finite(backStep) and backStep > 0 then backStep else fw.stepTime
		for i, s in fw.back do
			run(s, backAt + (i - 1) * st, backAt + i * st)
		end
	end
	return {
		feet = feet,
		lift = lift,
		hips = (feet.Left + feet.Right) / 2,
		planted = lift.Left <= 0 and lift.Right <= 0,
	}
end

-- T-208 part A step 2: the step back's step time: the shuffle's own, but the back steps fit in CatchUp s (the drawn
-- body catches up with the root over <= CatchUp once the hold ends or the ball goes away), and never so short that the
-- hips (half the longest step, smoothstep peak 1.5 x the mean) pass HipSpeed: HipSpeed wins over CatchUp (Q-161, A-212).
function ReceiveContact.backStep(fw: Footwork, p: Params): number
	local cap = math.max(p.CatchUp, 1e-3) / math.max(#fw.back, 1)
	if p.HipSpeed > 0 and finite(fw.stride) then
		cap = math.max(cap, 0.75 * fw.stride / p.HipSpeed)
	end
	local st = if finite(fw.stepTime) and fw.stepTime > 0 then fw.stepTime else cap
	return math.min(st, cap)
end

-- T-208 part A step 2: the plan time the step back starts: the hold's end (`holdEnd`, plan time), never before the
-- shuffle's last step lands (the feet run forward then back, one foot in the air at a time).
function ReceiveContact.backFrom(fw: Footwork, holdEnd: number): number
	local last = fw.steps[#fw.steps]
	local done = if last then last.t1 else 0
	return math.max(if finite(holdEnd) then holdEnd else done, done)
end

-- R-220: the stance a step-close plan is latched from (BodyAnimator, on the plan's first frame). While the hold is still
-- blending in (`settled` false: from Idle, or after a landing), the live pose's ankle gap is the blend's, not the hold's:
-- plan from the hold's own target pose (`target`; at R15 the Stance = NominalStance), so a narrow mid-blend gap never
-- plans extra pairs. Settled (or no target): the live pose, as before.
function ReceiveContact.latchStance(
	pose: Pose,
	target: Pose?,
	settled: boolean,
	legs: Legs,
	p: Params
): Stance
	return ReceiveContact.stanceOf(if settled or target == nil then pose else target, legs, p)
end

-- R-220: the ankle points the step-close plants from this frame, and the base to keep. While the hold is still
-- blending in the base follows the live pose's ankles (the blend moves the feet anyway; a base latched mid-blend
-- pinned them at the blend's narrow spots for the whole shuffle and popped them home at the end); the first settled
-- frame latches it (the hold's ankles from then on: no skate while the shuffle's keys move the body).
function ReceiveContact.feetBase(
	base: PoseMath.FeetPin?,
	pose: Pose,
	settled: boolean,
	legs: Legs
): (PoseMath.FeetPin, PoseMath.FeetPin?)
	if base ~= nil then
		return base, base
	end
	local live = PoseMath.anklePoints(pose, legs.hipHalfWidth, legs.thigh, legs.shin)
	return live, if settled then live else nil
end

-- T-208 part A step 2: the footwork drawn on `pose` (before the body layer): the hips move `at.hips` sideways (root X,
-- the feet's mean), each ankle goes to its stance point `base` + its sideways move, a swinging foot lifted StepLift x
-- its swing, the legs re-solved (pinFeet) and the soles planted. Returns the pose and the ankle points it planted (the
-- body layer's base this frame). An empty plan (both feet home) returns `pose` and `base` unchanged.
function ReceiveContact.footLayer(
	pose: Pose,
	at: FeetAt,
	legs: Legs,
	base: PoseMath.FeetPin,
	p: Params
): (Pose, PoseMath.FeetPin)
	local moved = false
	for _, side in { "Left", "Right" } do
		if math.abs(at.feet[side]) > 1e-6 or at.lift[side] > 1e-6 then
			moved = true
		end
	end
	if not moved then
		return pose, base
	end
	local lift = math.max(p.StepLift, 0)
	local targets = {} :: { [string]: Vector3 }
	for _, side in { "Left", "Right" } do
		local x, up = at.feet[side], at.lift[side]
		targets[side] = (base :: any)[side]
			+ Vector3.new(if finite(x) then x else 0, lift * (if finite(up) then up else 0), 0)
	end
	local rootJ: PoseMath.JointPose = pose.Root or {}
	local hips = if finite(at.hips) then at.hips else 0
	local len = (legs.thigh + legs.shin) * math.clamp(math.min(legs.reach, p.LegReach), 0.5, 1)
	local o = table.clone(pose)
	o.Root = {
		pitch = rootJ.pitch,
		yaw = rootJ.yaw,
		roll = rootJ.roll,
		offset = (rootJ.offset or Vector3.zero) + Vector3.new(hips, 0, 0),
	}
	-- pinFeet drops the Root as far as the wider-spread leg needs to reach its foot at `len`
	o = PoseMath.pinFeet(o, {
		pin = targets :: any,
		Left = len,
		Right = len,
		hipHalfWidth = legs.hipHalfWidth,
		thigh = legs.thigh,
		shin = legs.shin,
	}, 1)
	return PoseMath.footPlant(o), targets :: any
end

-- T-202 part 2a: the pre-contact platform layer, one character, one frame (BodyAnimator's Receive reach).
-- Part 2b: + the per-axis budget `b` of the smoothed contact, its zones (a re-pick blends over Inertia s) and the body
-- weight `bw` (bodyWeight x the reach gate).
export type FrameState = {
	spring: Spring?,
	tc: number?,
	pc: Vector3?,
	miss: number?, -- part 2b: the kept contact's miss
	zones: Zones?,
	zFrom: Zones?,
	zSince: number?,
	ease: TcEase?, -- T-202 part 2d: the envelope's tc ease
	fw: Footwork?, -- T-208 part A step 2: the footwork plan, latched on the contact's first frame (Rigid only)
	fwT0: number?, -- its plan time 0 (the path's t on that frame)
}
export type FrameOut = {
	w: number,
	target: Vector3,
	n: Vector3,
	tc: number,
	tcRead: number, -- T-202 part 2d: the tc the two weights read (= tc unless easing after a switch)
	pc: Vector3,
	real: Vector3, -- T-202 item 7: the ball's centre at tc on the path (pc is the smoothed one)
	miss: number,
	bw: number,
	gate: number, -- A-216 item 3: the reach gate in bw (bw = bodyWeight x gate); body's step lift reads bw / gate
	b: Budget,
	zones: Zones,
	fw: Footwork?, -- T-208 part A step 2: the latched footwork plan (nil unless Rigid)
	fwT0: number?,
}

-- The nominal outgoing pass for the platform normal before the touch (the server's real path isn't known yet): up and
-- forward along the root's facing, PassRise : 1.
function ReceiveContact.passDir(root: CFrame, p: Params): Vector3
	local look = flat(root.LookVector)
	local f = if look.Magnitude > 1e-6 then look.Unit else Vector3.new(0, 0, -1)
	return (f + Vector3.yAxis * math.max(p.PassRise, 0)).Unit
end

-- The whole reach budget (studs) on its longest axis, sideways (R-205): lunge + hips + spine + arms + slide + cheat.
function ReceiveContact.reachTotal(p: Params): number
	return p.LungeReach + p.HipShift + ReceiveContact.leanReach(p) + p.ArmSide + p.SlideMax + p.CheatMax
end

-- 1 while the predicted miss is within the reach budget, fading to 0 at PredictRadius (a ball passing a body further
-- than it can reach gets no platform).
function ReceiveContact.gate(miss: number, p: Params): number
	local full = ReceiveContact.reachTotal(p)
	if not finite(miss) then
		return 0
	end
	if miss <= full then
		return 1
	end
	if p.PredictRadius <= full then
		return 0
	end
	return 1 - smooth((miss - full) / (p.PredictRadius - full))
end

-- Each of `next`'s angles moved at most `cap` degrees from `prev`'s (nil prev: `next` as is).
function ReceiveContact.limitAngles(prev: { number }?, next: { number }, cap: number): { number }
	if not prev then
		return table.clone(next)
	end
	local out = table.create(#next)
	for i, v in next do
		local a = prev[i]
		out[i] = if a == nil then v else math.clamp(v, a - cap, a + cap)
	end
	return out
end

-- R-216: the joined platform's step limit. Both arms move ONE fraction k of their step (k = min(1, cap / |delta|) over
-- every angle of both arms), so a joined target stays joined while the cap binds, and a split `prev` (a per-hand frame
-- before the rigid one) closes toward the target steadily. Either arm without a `prev`: `solved` unchanged. A NaN
-- delta: no move (k = 0).
function ReceiveContact.limitPair(
	prev: { [string]: { number } },
	solved: { [string]: { number } },
	cap: number
): { [string]: { number } }
	local l0, r0 = prev.Left, prev.Right
	local l1, r1 = solved.Left, solved.Right
	if l0 == nil or r0 == nil or l1 == nil or r1 == nil then
		return solved
	end
	local k = if cap == cap then 1 else 0 -- a NaN cap: no move
	local function bound(a: { number }, b: { number })
		for i, v in b do
			local d = math.abs(v - (a[i] or v))
			if d ~= d then
				k = 0
			elseif d > 1e-9 then
				k = math.min(k, cap / d)
			end
		end
	end
	bound(l0, l1)
	bound(r0, r1)
	if not (k >= 0) then
		k = 0
	end
	local function step(a: { number }, b: { number }): { number }
		local arm = table.create(#b)
		for i, v in b do
			local p0 = a[i]
			arm[i] = if p0 == nil then v elseif k <= 0 then p0 else p0 + k * (v - p0)
		end
		return arm
	end
	return { Left = step(l0, l1), Right = step(r0, r1) }
end

local ARM_JOINTS = { "LeftShoulder", "RightShoulder", "LeftElbow", "RightElbow" }
-- A-217 item 3 (c): the arms' angles as `pose` applies them ({ pitch, roll, yaw, elbow } per side), for capArms.
function ReceiveContact.armAngles(pose: Pose): { [string]: { number } }
	local out: { [string]: { number } } = {}
	for _, side in { "Left", "Right" } do
		local s: PoseMath.JointPose = pose[side .. "Shoulder"] or {}
		local e: PoseMath.JointPose = pose[side .. "Elbow"] or {}
		out[side] = { s.pitch or 0, s.roll or 0, s.yaw or 0, e.pitch or 0 }
	end
	return out
end

-- A-217 item 3 (c): the arms as applied this frame (the solve at the layer's weight over the layered pose) move at most
-- `cap` degrees per angle from last frame's applied angles `prev` (one fraction for both arms, as limitPair: the joined
-- shape never splits). The weight's own ramp (the arming, the let-go) and the layered pose's move count, not only the
-- solve's step. nil prev: the pose as is.
function ReceiveContact.capArms(pose: Pose, prev: { [string]: { number } }?, cap: number): Pose
	if prev == nil then
		return pose
	end
	local now = ReceiveContact.armAngles(pose)
	local lim = ReceiveContact.limitPair(prev, now, cap)
	local function posed(f: number): Pose
		local out = table.clone(pose)
		for _, side in { "Left", "Right" } do
			local a, a0 = lim[side], prev[side]
			local function at(i: number): number
				return a0[i] + (a[i] - a0[i]) * f
			end
			local s: PoseMath.JointPose = pose[side .. "Shoulder"] or {}
			local e: PoseMath.JointPose = pose[side .. "Elbow"] or {}
			out[side .. "Shoulder"] = { pitch = at(1), roll = at(2), yaw = at(3), offset = s.offset }
			out[side .. "Elbow"] = { pitch = at(4), roll = e.roll, yaw = e.yaw, offset = e.offset }
		end
		return out
	end
	-- the joint's whole turn (pitch, roll and yaw together, as PoseGuard.maxStep reads it) <= cap too: one more shared
	-- fraction, by bisection (each angle <= cap alone can still turn a shoulder ~1.7 x cap)
	local from = posed(0)
	local function worst(q: Pose): number
		local m = 0
		for _, name in ARM_JOINTS do
			m = math.max(m, PoseGuard.jointStep(name, from[name], q[name]))
		end
		return m
	end
	local full = posed(1)
	if not (worst(full) > cap + 1e-6) then
		return full
	end
	local lo, hi = 0, 1
	for _ = 1, 12 do
		local m = (lo + hi) / 2
		if worst(posed(m)) <= cap then
			lo = m
		else
			hi = m
		end
	end
	return posed(lo)
end

-- One frame of the pre-contact layer on the drawn path `traj` at its time `t` (the drawn ball's server time): predict,
-- spring pc, place the platform on the smoothed ball along the platform normal, weight it by the IK envelope x the
-- reach gate. Once the closest approach is behind (the scan's best is its first sample), the last contact time and
-- point are kept, so a ball that passes untouched lets go after tc + one frame like a touched one. nil = no contact
-- ahead (the state is cleared). `entryT` (T-202 part 2c) = our own armed press's box entry (entryTime): the contact is
-- that entry (predict's R-207 rule), so the pose lands on the touch the press will fire.
function ReceiveContact.frame(
	state: FrameState,
	traj: Trajectory.Trajectory,
	t: number,
	dt: number,
	root: CFrame,
	radius: number,
	p: Params,
	entryT: number?,
	stance: Stance? -- A-212: the pose's stance the footwork is planned from (nil: NominalStance)
): FrameOut?
	local sweet = ReceiveContact.sweetSpot(root, p)
	local c = ReceiveContact.predict(traj, t, sweet, p, entryT)
	if c == nil then
		state.spring, state.tc, state.pc, state.miss = nil, nil, nil, nil
		state.zones, state.zFrom, state.zSince = nil, nil, nil
		state.ease = nil
		state.fw, state.fwT0 = nil, nil
		return nil
	end
	local tc, goal, miss = c.tc, c.pc, c.miss
	if tc - t <= 1e-4 then -- the ball is at or past its closest approach
		if state.tc == nil or state.pc == nil then
			return nil -- first seen already leaving: never reached for
		end
		-- the kept contact, and its own miss (part 2b: not the receding ball's, which would gate the release away)
		tc, goal, miss = state.tc :: number, state.pc :: Vector3, state.miss or miss
	else
		state.tc, state.pc, state.miss = tc, goal, miss
	end
	local sp = ReceiveContact.spring(state.spring, goal, dt, p)
	state.spring = sp
	local vIn = Trajectory.velocityAt(traj, tc)
	local target, n = ReceiveContact.platform(
		sp.pos,
		vIn,
		ReceiveContact.passDir(root, p),
		radius,
		sp.pos - root.Position,
		vIn.Magnitude >= p.DigSpeed,
		p
	)
	local gate = ReceiveContact.gate(miss, p)
	-- T-202 part 2d (A-207): the two weights read the eased tc; everything else the raw one
	local ease = state.ease
	if ease == nil then
		ease = {}
		state.ease = ease
	end
	local tcRead = ReceiveContact.tcEase(ease :: TcEase, tc, t, p, dt)
	local w = ReceiveContact.ikWeight(t, tcRead, dt, p) * gate
	local d = root:VectorToObjectSpace(sp.pos - sweet)
	-- T-208 part A step 2: with the rigid platform the feet travel to the ball (footwork, latched on the contact's first
	-- frame: its distance and the time left then); the budget is what is left after the travel, so the lunge / hips /
	-- lean only take the rest (<= NoStep after a shuffle). Not re-planned on a re-pick (the feet would pop).
	if p.Rigid >= 0.5 and state.fw == nil then
		state.fw, state.fwT0 = ReceiveContact.footwork(d.X, tc - t, p, stance), t
	end
	local fw = state.fw
	local travel = if fw and finite(fw.travel) then fw.travel else 0
	local b = ReceiveContact.budget(d - Vector3.new(travel, 0, 0), p)
	local goalZones = ReceiveContact.zonesFor(b, d, p)
	if sp.repicked and state.zones then
		state.zFrom, state.zSince = state.zones, 0
	elseif state.zSince then
		state.zSince = (state.zSince :: number) + math.max(dt, 0)
	end
	local zones = goalZones
	if state.zFrom and state.zSince then
		if (state.zSince :: number) >= p.Inertia then
			state.zFrom, state.zSince = nil, nil
		else
			zones = ReceiveContact.zoneBlend(state.zFrom :: Zones, goalZones, state.zSince :: number, p)
		end
	end
	state.zones = zones
	local bw = ReceiveContact.bodyWeight(t, tcRead, dt, p) * gate
	return {
		w = w,
		target = target,
		n = n,
		tc = tc,
		tcRead = tcRead,
		pc = sp.pos,
		real = goal,
		miss = miss,
		bw = bw,
		gate = gate,
		b = b,
		zones = zones,
		fw = fw,
		fwT0 = state.fwT0,
	}
end

-- T-202 part 2c item 10: the dive's reaching arm and its forearm contact (see the header).
export type DiveState = { key: any?, tc: number?, target: Vector3?, n: Vector3?, done: boolean? }
export type DiveOut = { w: number, target: Vector3, n: Vector3, tc: number, latched: boolean }

function ReceiveContact.diveSide(mirror: boolean): string
	return if mirror then "Left" else "Right"
end

function ReceiveContact.diveFrame(
	state: DiveState,
	key: any,
	traj: Trajectory.Trajectory,
	t: number,
	dt: number,
	root: CFrame,
	mult: number,
	radius: number,
	p: Params
): DiveOut?
	if state.key ~= key then
		table.clear(state)
		state.key = key
	end
	if state.done or not finite(t) then
		return nil
	end
	local tc, target, n = state.tc, state.target, state.n
	if tc and target and n and t > tc + 1e-4 then
		-- the contact is behind: latched (the touch's new path starts inside the box; never re-aim at it)
		local w = ReceiveContact.ikWeight(t, tc, dt, p)
		if not (w > 0) then
			state.done = true
			return nil
		end
		return { w = w, target = target, n = n, tc = tc, latched = true }
	end
	local e = ReceiveContact.entryTime(traj, t, root, mult, p.Horizon, p.ScanStep, "Dive")
	if e == nil then
		state.tc, state.target, state.n = nil, nil, nil
		return nil
	end
	local ball = Trajectory.positionAt(traj, e)
	local vIn = Trajectory.velocityAt(traj, e)
	local g, k = BallSim.feelFor("Dive")
	local vOut = TouchMath.diveVelocity(ball, TouchMath.blockerSide(root), g, k)
	local at, normal = ReceiveContact.platform(ball, vIn, vOut, radius, ball - root.Position, true, p)
	state.tc, state.target, state.n = e, at, normal
	return { w = ReceiveContact.ikWeight(t, e, dt, p), target = at, n = normal, tc = e, latched = false }
end

return ReceiveContact
