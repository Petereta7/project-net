--!strict
-- T-208 part A acceptance rows (Coder A, 2026-12-06): the receive layer with the rigid platform (Anim.ReceiveContact.Rigid
-- 1), driven frame by frame offline in BodyAnimator's order (armReach's Receive branch, live path, no throttle):
--   the hit (the touch: hold the weight to the touch + one frame, let go over IkRelease / BodyRelease) or
--   ReceiveContact.frame (an armed press's box entry = the contact) -> the step-shuffle plan's first frame, the commit and
--   the tilt's land -> the reach weight (stepWeight, Reach.Release) -> the body layer's release -> footLayer (the step-close,
--   the step back after the hold) -> ReceiveContact.body (the lunge / hips / zone trunk) -> tiltOut -> applyTilt
--   (tiltRoll x tiltShare; PelvisRoll 0) -> ArmReach.rigidReceive (the final Root offset <= HipStep inside rigidCaps + step / 2) ->
--   limitPair (stepLimit) -> apply at w -> A-217: capArms (the applied arms <= min(stepLimit, 12) a frame); a frame with
--   no weight lets the rigid hips go at HipStep. A-217: the elbows ease to ElbowSet before the solve (setElbows), the
--   rigid hips carry k and their final Root offset (<= HipStep a second) frame to frame.
-- No one-shot is sampled (the Receive shot is a separate layer): this is the procedural layer's own motion, what the
-- 12° / shape / PoseGuard rows hold to (A-205: every procedural layer is held to 12° on every frame).
-- `touch` fires the touch on the first frame whose drawn move crosses the receive box (TouchMath, the client's own test,
-- as row 31); without it the ball passes and the layer lets go when no contact is ahead.

local ArmReach = require("../src/shared/ArmReach")
local Config = require("../src/shared/Config") :: any
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local ReceiveContact = require("../src/shared/ReceiveContact")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")

type Pose = PoseMath.Pose

local RigidDrive = {}

RigidDrive.STANCE = PoseMath.expand(Config.Anim.Poses.Stance)
-- the grounded hold as armReach gets it: stepCharacter plants the soles first (PoseMath.footPlant)
RigidDrive.HOLD = PoseMath.footPlant(RigidDrive.STANCE)
RigidDrive.RIG = ArmReach.T062
RigidDrive.LEGS = { hipHalfWidth = 0.5, thigh = 0.863, shin = 0.9725, reach = Config.Anim.FootPin.Reach }
RigidDrive.ROOT = CFrame.lookAt(Vector3.new(-20, 3, 0), Vector3.new(-10, 3, 0)) -- side A, facing the net (+X)
RigidDrive.T0 = 1000
local R = Config.Ball.Diameter / 2
local G = Config.Ball.Gravity

-- The rigid params as BodyAnimator reads them with the flag on.
function RigidDrive.params(over: { [string]: number }?): ReceiveContact.Params
	local p = table.clone(Config.Anim.ReceiveContact) :: any
	p.Rigid = 1
	for k, v in over or {} do
		p[k] = v
	end
	return p
end

-- The Studio balls' path (row 27): launched 18 ahead, through root + (side, y, 1.4 ahead) 1 s later.
function RigidDrive.studioPath(side: number, y: number, root: CFrame?): Trajectory.Trajectory
	local r = root or RigidDrive.ROOT
	local p0 = r * Vector3.new(side / 2, 5, -18)
	local aim = r * Vector3.new(side, y, -1.4)
	return Trajectory.new(p0, (aim - p0) + Vector3.new(0, G / 2, 0), RigidDrive.T0, nil, G, 0)
end

-- A path through `at` at T0 + 0.6 with velocity `v` there (row 56's flat balls).
function RigidDrive.pathThrough(at: Vector3, v: Vector3): Trajectory.Trajectory
	local dt = 0.6
	local v0 = v + Vector3.new(0, G * dt, 0)
	local p0 = at - v0 * dt + Vector3.new(0, 0.5 * G * dt * dt, 0)
	return Trajectory.new(p0, v0, RigidDrive.T0, nil, G, 0)
end

export type Contact = {
	label: string,
	kind: string, -- "Receive" | "Dive"
	traj: Trajectory.Trajectory, -- in RigidDrive's frame (ROOT), times from T0
	touch: number, -- the logged touch's time (absolute, T0-based)
	span: number, -- seconds from T0 the run lasts (to the touch + the fixture's tail)
	contactT: number, -- when the path passes the logged contact (absolute, T0-based)
	worldRoot: CFrame, -- the toucher's root in the match (position + flat facing)
	worldContact: Vector3, -- the logged contact in the match
}

-- A-217: T-206's real receive / dive contacts (tools/receive_contacts: 6v6 seeds 1-5 x 20 rallies, every accepted
-- Receive / Dive touch), each the incoming path in ROOT's frame, as RigidDrive.run takes it.
RigidDrive.CONTACTS = "tests/data/ReceiveContacts.json"
function RigidDrive.contacts(readFile: (string) -> string, decode: (string) -> any): { Contact }
	local doc = decode(readFile(RigidDrive.CONTACTS))
	local function v(a: { number }): Vector3
		return Vector3.new(a[1], a[2], a[3])
	end
	local out: { Contact } = {}
	for _, c in doc.contacts do
		local curves = {}
		for _, k in c.curves do
			table.insert(curves, { amplitude = v(k.a), frequency = k.f, phase = k.ph })
		end
		table.insert(out, {
			label = c.label,
			kind = c.kind,
			traj = Trajectory.new(
				v(c.p0),
				v(c.v0),
				RigidDrive.T0 + c.t0,
				if #curves > 0 then curves else nil,
				c.gravity,
				c.drag
			),
			touch = RigidDrive.T0 + c.touch,
			span = c.span,
			contactT = RigidDrive.T0 + c.contactT,
			worldRoot = CFrame.lookAt(v(c.world.root), v(c.world.root) + v(c.world.look)),
			worldContact = v(c.world.contact),
		})
	end
	return out
end

export type Frame = {
	i: number, -- frame index from T0
	t: number,
	w: number, -- the reach weight the arms apply at
	bw: number, -- the body layer's weight
	tc: number?, -- the contact the layer aims at (raw)
	pc: Vector3?, -- T-213 part A: the contact's ball centre (ReceiveContact.frame's pc; kept through the hold, nil with no platform)
	touch: number?, -- the touch time, once it fired
	pose: Pose, -- the layer's output (what BodyAnimator writes, before the §8 clamp)
	hip: Vector3, -- the rigid hips' shift (root frame)
	miss: number?, -- the rigid platform point's miss at full weight (studs, by FK; nil: no rigid solve)
	solved: { [string]: { number } }?, -- the arms' angles this frame (nil: no platform)
	layered: Pose, -- feet + body layer + tilt (before the rigid solve)
	afterFeet: Pose, -- A-219: the hold with the step-close drawn (footLayer), before the body layer
	afterBody: Pose, -- R-223 item 2: the pose out of the body layer (afterFeet when it didn't run), before the arms / hips
	planned: boolean, -- a contact was ahead this frame (frame returned one)
	held: boolean, -- R-225: a touch with a platform holds the body layer this frame (driven by the hit, not letting go)
	-- R-223: the root this frame (the re-pick moves it), the feet the plan holds planted this frame (not lifted by the
	-- step-close, not the body layer's stepping near foot), this frame's leg-rate fallbacks / `layer` solves (the
	-- counters' deltas) and the body layer + rigidReceive's Lune time (ms)
	root: CFrame,
	planted: { [string]: boolean },
	-- R-223: where the plan puts each ankle this frame (root frame): the body layer's targets (BodyInfo.feet) on a
	-- layered frame, else the step-close's / the hold's own ankles (the let-go's plain pose); a planted foot's drawn
	-- move minus its plan's move is its skate (the designed far-foot slide and give-way move the plan, not the skate)
	plan: { [string]: Vector3 },
	stats: {
		layers: number,
		noProgress: number,
		letGo: number,
		anchor: number,
		guard: number,
		rigidLetGo: number,
	},
	ms: number,
}

export type Opts = {
	p: ReceiveContact.Params?,
	armAt: number?, -- our press armed from this time (its box entry is the contact)
	root2: CFrame?, -- the root after a step at `stepAt` (an entry re-pick)
	stepAt: number?,
	touch: boolean?, -- fire the touch at the box entry (default true)
	tail: number?, -- seconds to keep running after the touch / the ball passing (default 0.5)
	span: number?, -- seconds from T0 the run may last (default 1.6)
	pose: Pose?, -- the hold pose (default the Stance with its soles planted, as stepCharacter hands it to armReach)
	perHand: boolean?, -- Rigid 0 (today's live path): no footwork, the spine lean, per-hand solvePlatform + limitAngles
	-- A-217 mutants / before readouts (each turns one fix off): the hold's elbows kept; k not carried; the old HipSpeed
	-- cap on the shift instead of HipStep on the final Root offset
	holdElbows: boolean?,
	noCarry: boolean?,
	hipSpeedCap: boolean?,
	noAppliedCap: boolean?,
	noLegCap: boolean?, -- A-219 mutant: the rigid hips don't hold the legs (only the Root cap)
	noBodyRate: boolean?, -- A-219 mutant: the body layer gets no last weight (its leg-rate bisection off, an old caller)
	noAsk: boolean?, -- A-255 mutant: the body layer gets no last asked weight (a released ask over a lagging drawn weight keeps HipSpeed)
	-- A-220 (the live hand-off, Q-169): the press is let go `release` frames after the touch frame (no plan from then:
	-- BodyAnimator's hold change, clearRc keeping the body) and the touch arrives `echo` frames after it (one RTT; with
	-- the press gone it holds no platform). nil: both at the touch frame (the offline rows' touch). R-225: `release` may
	-- be negative (the press let go before the touch frame: the touch frame is found first by the same sweep).
	release: number?,
	echo: number?,
	snapLetGo: boolean?, -- A-220 mutant: the old let-go (the body's shift and the rigid Root drop back in one frame)
	snapStepBack: boolean?, -- R-225 item 2 mutant: the step-close's step back lands in one frame (Rigid 1's footLayer)
	-- T-268 B1: the Receive one-shot started on the touch (BodyAnimator's keepReceive -> startOneShot), sampled under the
	-- layers as stepCharacter does (the shot, its foot pin, then armReach's footwork / body / rigid layers on top).
	-- "base": its @from and pin taken from the layer-free pose (ReceiveContact.shotFrom with the layers live, the fix);
	-- "drawn": from last frame's drawn output, the layers already in it (the bug, the mutant). nil: no shot (the hold).
	shot: ("base" | "drawn")?,
	noDropCap: boolean?, -- T-268 B1 mutant: the shot's pin without Anim.FootPin.MaxDrop
}

-- T-268 B1: one Receive shot as sampleOneShot draws it with no hit-stop or recoil (keys, Delays / Ends, the foot pin
-- with its ease to the "@hold" key's ankles). nil once it is over.
local SHOT = Config.Anim.OneShots.Receive
local SHOT_POSES: { [string]: Pose } = {}
for name, def in Config.Anim.Poses :: any do
	SHOT_POSES[name] = PoseMath.expand(def)
end
export type Shot = { start: number, from: Pose, pin: PoseMath.FeetReach }
function RigidDrive.startShot(from: Pose, t: number, noDropCap: boolean?): Shot
	local legs = RigidDrive.LEGS
	local cap = if noDropCap then nil else Config.Anim.FootPin.MaxDrop
	return {
		start = t,
		from = from,
		pin = PoseMath.feetPin(
			from,
			Config.Anim.FootPin.Reach,
			legs.hipHalfWidth,
			legs.thigh,
			legs.shin,
			cap
		),
	}
end
function RigidDrive.sampleShot(shot: Shot, hold: Pose, t: number): Pose?
	local keys = SHOT.Keys
	local u = t - shot.start
	if u >= keys[#keys].t then
		return nil
	end
	local poseKeys = {}
	for i, k in keys do
		local pose = if k.pose == "@from"
			then shot.from
			elseif k.pose == "@hold" then hold
			else SHOT_POSES[k.pose]
		poseKeys[i] = { t = k.t, pose = pose, easing = k.Easing }
	end
	local pose = PoseMath.sampleKeys(poseKeys, u, SHOT.Delays, SHOT.Easing, SHOT.Ends)
	return PoseMath.pinFeet(pose, shot.pin, PoseMath.pinWeight(keys, u, SHOT.Easing), hold)
end

-- One run of the layer on `traj` at `fps`. Returns every frame from T0 (frames with no layer at all still listed, w 0).
function RigidDrive.run(traj: Trajectory.Trajectory, fps: number, opts: Opts?): { Frame }
	local o: Opts = opts or {}
	local p = o.p or RigidDrive.params(if o.perHand then { Rigid = 0 } else nil)
	local dt = 1 / fps
	local legs = RigidDrive.LEGS
	local rig = RigidDrive.RIG
	local hold = o.pose or RigidDrive.HOLD
	local release = Config.Anim.Reach.Release
	local fireTouch = o.touch ~= false
	local frames: { Frame } = {}
	-- BodyAnimator's per-character receive state (the names it uses)
	local st: ReceiveContact.FrameState = {}
	local rcBody: any = nil
	local rcFeet: any = nil
	local rcCommit: number?, rcLand: number? = nil, nil
	local rcTiltOut = 1
	local rcHip: Vector3? = nil
	local rcApplied: { [string]: { number } }? = nil -- A-217: last frame's applied arm angles (capArms)
	local rcK: number?, rcRoot: Vector3? = nil, nil -- A-217 item 3: the rigid hips' carried k and final Root offset
	local rcLegs: Pose?, rcLayered: Pose? = nil, nil -- A-219 (2): last frame's drawn pose and layered pose
	local rcTarget: Vector3?, rcTc: number?, rcN: Vector3? = nil, nil, nil
	local rcPc: Vector3? = nil -- T-213 part A
	local reachW = 0
	local reachSolve: { [string]: { number } } = {}
	local hit: { at: number, w0: number }? = nil
	local touchT: number? = nil
	local touchI: number? = nil -- A-220: the touch frame (the echo / release count from it)
	local endAt: number? = nil
	local shot: Shot? = nil -- T-268 B1
	local function clearRc(keepBody: boolean?)
		table.clear(st :: any)
		rcTarget, rcTc, rcN, rcPc = nil, nil, nil, nil
		rcCommit, rcLand, rcTiltOut = nil, nil, 1
		if not keepBody then
			rcBody, rcHip, rcK, rcRoot = nil, nil, nil, nil
		end
	end
	local span = o.span or 1.6
	-- R-225: a press let go before the touch needs the touch frame up front (the same sweep the loop runs; it depends on
	-- the ball and the root only, not on the press)
	local releaseI: number? = nil
	if fireTouch and o.release and o.release < 0 then
		for i = 1, math.floor(span * fps) do
			local t = RigidDrive.T0 + i * dt
			local root = if o.root2 and o.stepAt and t >= o.stepAt then o.root2 else RigidDrive.ROOT
			local a = Trajectory.positionAt(traj, t - dt)
			local b = Trajectory.positionAt(traj, t)
			if TouchMath.receiveSweepFraction(a, b, root, 1, 0) then
				releaseI = i + o.release
				break
			end
		end
	end
	for i = 0, math.floor(span * fps) do
		local t = RigidDrive.T0 + i * dt
		local root = if o.root2 and o.stepAt and t >= o.stepAt then o.root2 else RigidDrive.ROOT
		local pose = hold
		-- the touch: the first frame whose drawn move crosses the receive box (it arrives before this frame's layer)
		if fireTouch and touchT == nil and i > 0 then
			local a = Trajectory.positionAt(traj, t - dt)
			local b = Trajectory.positionAt(traj, t)
			if TouchMath.receiveSweepFraction(a, b, root, 1, 0) then
				touchT, touchI = t, i
				endAt = t + (o.tail or 0.5)
			end
		end
		if touchI and i == touchI + (o.echo or 0) then
			hit = { at = t, w0 = reachW } -- the touch (BodyAnimator: keepReceive / startOneShot's reachHit)
			if o.shot and shot == nil then
				-- T-268 B1: BodyAnimator's st.output is last frame's drawn pose; its layer-free twin is the hold here
				local drawn = if #frames > 0 then frames[#frames].pose else hold
				local live = o.shot == "base" and (rcFeet ~= nil or rcBody ~= nil or rcHip ~= nil)
				shot = RigidDrive.startShot(ReceiveContact.shotFrom(drawn, hold, live), t, o.noDropCap)
			end
		end
		if shot then
			local sampled = RigidDrive.sampleShot(shot :: Shot, hold, t)
			if sampled then
				pose = sampled
			else
				shot = nil
			end
		end
		local released = if releaseI
			then i >= releaseI
			else touchI ~= nil and i >= (touchI :: number) + (o.release or 0)
		local want, bodyW, planLive, planned = 0, 0, false, false
		local bodyHeld = false -- A-220: a receive touch with a platform holds the body layer; else it releases
		local tcRaw: number? = nil
		if hit then
			local h = hit :: { at: number, w0: number }
			local since = t - h.at
			local rcHit = rcTarget ~= nil
			bodyHeld = rcHit
			local life = if rcHit then dt + math.max(p.IkRelease, p.BodyRelease) else release
			if since >= life then
				hit = nil
				bodyHeld = false
				if rcHit then
					if o.snapLetGo then
						clearRc()
					else
						clearRc(true)
						if rcBody then
							rcBody.bw = 0
						end
					end
				end
			elseif rcHit then
				want = h.w0 * ReceiveContact.ikWeight(t, h.at, dt, p)
				if rcBody then
					bodyW = rcBody.bw * ReceiveContact.bodyWeight(t, h.at, dt, p)
				end
			else
				want = ArmReach.postWeight(h.w0, since, release) -- the echo after the press is gone: T-161's hold
			end
		end
		if not hit and not released then
			local entryT = if o.armAt and t >= o.armAt
				then ReceiveContact.entryTime(traj, t, root, 1, p.Horizon, p.ScanStep)
				else nil
			local f = ReceiveContact.frame(st, traj, t, dt, root, R, p, entryT, nil)
			if f then
				planned = true
				tcRaw = f.tc
				want = f.w
				planLive = true
				local fw = f.fw
				if fw and fw.kind == "Shuffle" and f.fwT0 == t and rcFeet == nil then
					rcFeet = { fw = fw, t0 = t, backAt = nil, base = nil }
				end
				rcTarget, rcTc, rcN, rcPc = f.target, f.tc, f.n, f.pc
				if rcCommit == nil or f.fwT0 == t then
					rcCommit = t
				end
				local last = if rcFeet then rcFeet.fw.steps[#rcFeet.fw.steps] else nil
				rcLand = ReceiveContact.tiltLand(
					rcCommit :: number,
					if rcFeet and last then rcFeet.t0 + last.t1 else nil,
					f.tcRead,
					p
				)
				rcBody = {
					b = f.b,
					zones = f.zones,
					bw = f.bw,
					gate = f.gate,
					base = if rcBody then rcBody.base else nil,
					prev = if rcBody then rcBody.prev else nil,
				}
				bodyW = f.bw
			elseif endAt == nil and rcTc and t > (rcTc :: number) then
				endAt = t + (o.tail or 0.5) -- passed untouched
			end
		elseif not hit then
			-- after the touch's hold or the press let go: no contact ahead: the layer lets go
			clearRc(true)
		end
		reachW = if hit then want else ArmReach.stepWeight(reachW, want, dt, release)
		if rcBody and bodyW <= 1e-4 and not (if o.snapLetGo then hit ~= nil else bodyHeld) then
			rcBody.bw = ReceiveContact.releaseStep(rcBody.bw, dt, p)
			bodyW = rcBody.bw
		end
		-- the step-shuffle's feet, then the body layer from the moved ankles
		local feetBase: any = nil
		local planted = { Left = true, Right = true }
		local b0, r0 = ReceiveContact._bodyStatsForTests(), ArmReach._rigidStatsForTests()
		local ms = 0
		local plan: { [string]: Vector3 }? = nil
		if rcFeet then
			local feet = rcFeet
			if feet.backAt == nil and not planLive then
				local holdEnd = math.max(
					if hit then (hit :: any).at + p.IkRelease else t,
					t + math.max(p.TiltIn, 0) * rcTiltOut
				)
				feet.backAt = feet.t0 + ReceiveContact.backFrom(feet.fw, holdEnd - feet.t0)
			end
			local back = if o.snapStepBack then 1e-4 else ReceiveContact.backStep(feet.fw, p)
			local tp = t - feet.t0
			local backAt = if feet.backAt then feet.backAt - feet.t0 else nil
			if backAt and tp >= backAt + #feet.fw.back * back then
				rcFeet = nil
			else
				local base, keep = ReceiveContact.feetBase(feet.base, pose, true, legs)
				feet.base = keep
				local at = ReceiveContact.footworkAt(feet.fw, tp, backAt, back)
				pose, feetBase = ReceiveContact.footLayer(pose, at, legs, base, p)
				for side, l in at.lift do
					if l > 0 then
						planted[side] = false
					end
				end
			end
		end
		local afterFeet = pose
		local plain = PoseMath.anklePoints(pose, legs.hipHalfWidth, legs.thigh, legs.shin) :: any
		if rcBody and (bodyW > 1e-4 or rcBody.prev ~= nil) then
			if rcBody.base == nil and feetBase == nil then
				rcBody.base = PoseMath.anklePoints(pose, legs.hipHalfWidth, legs.thigh, legs.shin)
			end
			local c0 = os.clock()
			local bprev = rcBody.prev
			if o.snapLetGo and bprev and not (bodyW > 1e-4) then
				-- the mutant: the let-go forgets the shift (the old legs-only let-go: the Root drops back at once)
				bprev = {
					shift = Vector3.zero,
					want = Vector3.zero,
					pose = bprev.pose,
					step = bprev.step,
					w = bprev.w,
					input = bprev.input,
				}
			end
			local out, info = ReceiveContact.body(
				pose,
				rcBody.b,
				rcBody.zones,
				bodyW,
				legs,
				feetBase or rcBody.base,
				p,
				bprev,
				dt,
				rcBody.gate
			)
			ms += (os.clock() - c0) * 1000
			if info and info.near then
				planted[info.near] = false
			end
			if info and info.w > 0 then
				plan = { Left = (info.feet :: any).Left, Right = (info.feet :: any).Right }
			end
			rcBody.prev = if info
				then {
					shift = info.shift,
					want = info.want,
					pose = info.pose,
					step = info.step,
					w = if o.noBodyRate then nil else info.w,
					input = info.input,
					ask = if o.noAsk then nil else info.ask,
				}
				else nil
			pose = out
			if info == nil and not (bodyW > 1e-4) then
				rcBody = nil
			end
		end
		local afterBody = pose
		rcTiltOut = ReceiveContact.tiltOut(rcTiltOut, planLive, dt, p)
		local w = reachW
		local layered = pose
		local solvedOut: { [string]: { number } }? = nil
		local missOut: number? = nil
		if w <= 1e-3 or rcTarget == nil then
			table.clear(reachSolve)
			rcK, rcApplied = nil, nil
			if rcHip and o.snapLetGo then
				rcRoot = nil
				local s = ReceiveContact.rateLimit(rcHip :: Vector3, Vector3.zero, p.HipStep, dt)
				rcHip = if s.Magnitude > 1e-6 then s else nil
				pose = ArmReach.hipsShifted(pose, s, legs)
			elseif rcHip then
				-- A-220: BodyAnimator's letGoHips (ArmReach.rigidLetGo, carried)
				local c1 = os.clock()
				local out, s, r = ArmReach.rigidLetGo(pose, rcHip :: Vector3, legs, p.HipStep * dt, {
					root = rcRoot,
					legs = rcLegs,
					layered = rcLayered,
					legBar = ReceiveContact.legBar(dt, p),
				})
				ms += (os.clock() - c1) * 1000
				local home = not (s.Magnitude > 1e-6)
				rcHip = if home then nil else s
				rcRoot = if home then nil else r
				pose = out
			else
				rcRoot = nil
			end
		elseif o.perHand then
			-- Rigid 0: the spine leans by its budget share, both hands aim (solvePlatform), each angle stepLimit-ed
			local need = 0
			if rcBody then
				local lr = ReceiveContact.leanReach(p)
				local spine = rcBody.b.spine
				need = if lr > 0 then math.clamp(Vector3.new(spine.X, 0, spine.Z).Magnitude / lr, 0, 1) else 0
			end
			pose = ArmReach.lean("Receive", root, pose, rcTarget :: Vector3, rig, p.MaxLean * need, w)
			layered = pose
			local torso = ArmReach.torsoFrame(root, pose, rig)
			local solved = ArmReach.solvePlatform(
				torso,
				pose,
				rcTarget :: Vector3,
				rig,
				Config.Anim.Reach.Soft,
				p.Proximal,
				p.Passes,
				reachSolve
			)
			local cap = ReceiveContact.stepLimit(dt, t, rcTc or math.huge, p)
			for _, side in ArmReach.Arms.Receive do
				local a = ReceiveContact.limitAngles(reachSolve[side], solved[side], cap)
				reachSolve[side] = a
				pose = ArmReach.apply(pose, side, a[1], a[2], a[3], a[4], w)
			end
			solvedOut = table.clone(reachSolve)
		else
			local tiltS = ReceiveContact.tiltShare(t, rcLand, rcTiltOut, p)
			local tiltSd = if rcBody then ReceiveContact.tiltSide(rcBody.b, p) else 0
			pose = ReceiveContact.applyTilt(pose, ReceiveContact.tiltRoll(rcN, root, tiltSd, tiltS, p), w)
			-- A-217 item 1: both elbows toward ElbowSet by tc - ElbowBy (one shared value), at the layer's weight
			if not o.holdElbows then
				pose = ReceiveContact.setElbows(
					pose,
					ReceiveContact.elbowSet(ReceiveContact.elbowHold(pose), t, rcTc, p),
					w
				)
			end
			layered = pose
			local bodyShift = if rcBody and rcBody.prev then rcBody.prev.shift else nil
			local bodyStep = if rcBody and rcBody.prev then rcBody.prev.step else nil
			local c1 = os.clock()
			local moved, s, info = ArmReach.rigidReceive(
				root,
				pose,
				rcTarget :: Vector3,
				rig,
				p.Proximal,
				ReceiveContact.rigidCaps(bodyShift, p, bodyStep),
				legs,
				w,
				rcHip or Vector3.zero,
				(if o.hipSpeedCap then p.HipSpeed else p.HipStep) * dt,
				if o.noCarry
					then nil
					else {
						k = rcK,
						kMove = p.HipSpeed * dt,
						root = rcRoot,
						legs = if o.noLegCap then nil else rcLegs,
						layered = rcLayered,
						legBar = ReceiveContact.legBar(dt, p),
					}
			)
			ms += (os.clock() - c1) * 1000
			rcHip = if info.shift.Magnitude > 1e-6 then info.shift else nil
			rcK, rcRoot = info.k, info.root
			missOut = info.miss
			pose = moved
			local cap = ReceiveContact.stepLimit(dt, t, rcTc or math.huge, p)
			local solved = ReceiveContact.limitPair(reachSolve, s, cap)
			local preArms = ReceiveContact.armAngles(pose) -- the first weighted frame starts from the arms under it
			for _, side in ArmReach.Arms.Receive do
				local a = solved[side]
				reachSolve[side] = a
				pose = ArmReach.apply(pose, side, a[1], a[2], a[3], a[4], w)
			end
			if not o.noAppliedCap then
				pose = ReceiveContact.capArms(
					pose,
					rcApplied or preArms,
					math.min(cap, PoseGuard.STEP_MAX * 60 * dt)
				)
			end
			rcApplied = ReceiveContact.armAngles(pose)
			solvedOut = solved
		end
		rcLegs, rcLayered = pose, layered
		local b1, r1 = ReceiveContact._bodyStatsForTests(), ArmReach._rigidStatsForTests()
		table.insert(frames, {
			i = i,
			t = t,
			w = if rcTarget then w else 0,
			bw = bodyW,
			tc = tcRaw or rcTc,
			pc = if rcTarget then rcPc else nil,
			touch = touchT,
			pose = pose,
			hip = rcHip or Vector3.zero,
			miss = missOut,
			solved = solvedOut,
			layered = layered,
			afterFeet = afterFeet,
			held = bodyHeld,
			afterBody = afterBody,
			planned = planned,
			root = root,
			planted = planted,
			plan = plan or { Left = plain.Left, Right = plain.Right },
			stats = {
				layers = b1.layers - b0.layers,
				noProgress = b1.noProgress - b0.noProgress,
				letGo = b1.letGo - b0.letGo,
				anchor = r1.anchor - r0.anchor,
				guard = r1.guard - r0.guard,
				rigidLetGo = r1.letGo - r0.letGo,
			},
			ms = ms,
		})
		if
			endAt
			and t >= (endAt :: number)
			and rcHip == nil
			and rcBody == nil
			and rcFeet == nil
			and shot == nil
		then
			break
		end
	end
	return frames
end

return RigidDrive
