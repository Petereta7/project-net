--!strict
-- T-208 part A acceptance rows (Coder A, 2026-12-06): A-206's shape rows, PoseGuard on every frame, and the 12° / hip rows
-- (A-204 item 2, A-207 item 2, A-209's flat-ball cases), measured on the receive layer with the rigid platform as
-- BodyAnimator runs it (tests/RigidDrive: frame -> footwork -> body -> tilt -> rigidReceive -> limitPair; Rigid 1 behind
-- the flag), next to today's live path (Rigid 0: the lean + per-hand solvePlatform) on the same balls.
--  66. A-206 rows 1, 3, 4 on every frame of the 13 balls (the 10 Studio balls + side 4.5 / -5.0 / 5.5 at the waist) at
--      30 / 60 / 144: the hand spacing within 0.15 of the sheet's (Stance), the forearms' V carried whole (<= 0.5° vs
--      the layered pose's at full weight), the platform flat on every w >= 0.5 frame (the platform plane = the axis from
--      the elbows' midpoint to the wrists' midpoint and the torso's right: the two forearms' in-plane angles to the axis
--      and their signed elevations out of the plane each agree within 3°, each elevation <= 5°). The row sees what it
--      pins: a 5° pitch on one arm fails row 4 (elevations -2.1 / +2.1); the per-hand solve fails rows 1 + 4.
--      A-217 item 1: row 1's reference is the straightened sheet (the Stance with the frame's shared elbow bend).
-- 66b. A-206 row 2: elbows >= 170° (<= 10° bend) from tc - 0.15 through the contact (A-217 item 1: they ease to ElbowSet 0
--      by tc - ElbowBy); the hold's elbows kept (the mutant) fail it.
--  67. PoseGuard.check on every frame: the 13 balls and T-214's 72-ball grid (9 sides x 8 heights) at 30 / 60 / 144,
--      Rigid 1 vs Rigid 0: failing frames and balls printed.
-- 67b. 0 PoseGuard failures on every layer frame of the 13 balls and the grid below y 1.8 (A-217 item 2: the rigid step
--      stops short of the torso; y >= 1.8 grid balls are T-213's overhead pose, printed).
--  68. the joints' step a frame and the hips' move a frame around the touch, Rigid 1 vs Rigid 0: touch -16 ... -4 on an
--      armed (pre-started) run and touch -2 ... +4, the 13 balls unarmed and armed early, A-209's three flat balls armed
--      at -0.17 / -0.28 and the earlier re-pick (a root step forward) on each, 30 / 60 / 144: printed per case, with the
--      legs split into what the layered pose (footwork + body layer) steps on its own and what the rigid hips add.
-- 68b. A-217 item 3: hips <= 0.1 stud a 60 fps frame (HipStep 6 studs/s) over touch -2 ... +4, and every joint but the
--      legs (Root, Waist, Neck, shoulders, elbows, wrists) <= 720°/s (A-229; was 12° a drawn frame) over touch -16 ... +4,
--      at 30 / 60 / 144; the
--      old HipSpeed cap and the applied arms uncapped (the mutants) fail it.
-- 68c. A-219: the legs (hips, knees, ankles; each joint's whole turn) <= 720°/s (12° a 60 fps frame, 24 at 30, 5 at 144)
--      over touch -16 ... +4, all 36 cases at 30 / 60 / 144, on the drawn pose, on the layered pose (the body layer's
--      own step: ReceiveContact.body's progress bisection) and on the step-close alone (footLayer, before the body).
--      Mutants: the body layer with no last weight (its bisection off) and the rigid hips without the legs' hold
--      (ArmReach.rigidReceive's carry.legs) each fail. Each ball's platform miss at the touch printed against both
--      mutants together (what the leg rate costs the reach; the cheat <= 0.5 shows the rest).
-- 68d. A-219 "Rigid 0 included": the same bar on the live path (Rigid 0: the body layer + the lean + per-hand solve).
--  70. A-217 / T-208 part A ("incl. T-206's real contacts"): rows 66b, 67b and 68b's bars on every real receive / dive
--      contact of tests/data/ReceiveContacts.json (tools/receive_contacts from match_record 6v6 seeds 1-5 x 20 rallies;
--      the path in ROOT's frame, the toucher's root fixed at its touch as T-206 measures) at 30 / 60 / 144; each
--      Receive's box touch within a frame of the logged one; A-219: the legs <= 720°/s too.
--  71. A-219 (pure, fast): legBar (720 deg/s by dt; FrameCap without dt), legStep, capLegs (a leg over the cap lags to
--      it, one under it untouched), the body layer's leg rate (a 0.5 -> 1 weight jump turns the legs <= 12 at 60 fps,
--      the far foot planted; no last weight: past 12) and the rigid hips' legs (carried legs: <= legBar; none: past).
-- R-223 (rows 68c / 68d / 70, printed): on every frame, each foot the plan holds planted both frames: its skate (the
--      drawn ankle's move minus its plan target's move; RigidDrive's `planted` / `plan`), the raw move, the frames each
--      leg-rate fallback fired (body no-progress / let-go, rigid anchor-over / last guard), the most `layer` solves in
--      one frame and the Lune ms of the body layer + rigidReceive, and the body layer's own Root move a frame. Row 68d
--      (Rigid 0, live) asserts item 2 (A-224 (1)): skate <= 0.05 and the body layer's own Root move <= HipSpeed x dt
--      at 30 / 60 / 144 (the near foot's old depth jump, the mutant, fails the skate at 144). Rigid 1 (68c / 70)
--      printed only: the rigid hips' re-pin is R-223 item 4 (A-224 (2), gated).
-- 71b. R-223 item 2 (pure): ReceiveContact.replant, the fallbacks' guard: the Root moves flat onto the planted feet
--      within the hip room, the rest dropped; the stepping foot skipped; legs untouched; the unclamped mutant fails.
--  72. A-220 (Q-169's live snap): the live hand-off: the press let go one 60 fps frame after the touch frame (BodyAnimator's
--      hold change: no plan, the body kept) and the touch arriving three frames after it (one RTT; it holds no platform),
--      both in time at 30 / 60 / 144, all 36 cases, Rigid 0 and Rigid 1: the legs from the touch frame and the hips
--      from the release (before it the approach's HipSpeed holds; rows 68b / 68d) to the end of the let-go: the hips
--      (the Root offset, net of the step-close's own step back: footLayer walks the hips home with the feet at
--      HipSpeed by its spec; printed) <= HipStep x dt a frame and the legs <= LegRate x dt, asserted on Rigid 0 (live);
--      Rigid 1 printed, its hips under a third of the old snap's (its residuals: R-223 item 4, A-224 (2), gated). The old let-go (the mutant: the
--      body's shift and the rigid Root drop back in one frame, the weight dropped under the echo) fails it. R-225 item 2:
--      the step back's own travel a frame (subtracted from the hips) <= HipSpeed x dt, asserted on both paths; the mutant
--      (`snapStepBack`: the step back lands in one frame, Rigid 1's step-close) fails it.
-- 72b. R-225 item 1: row 72 at every input timing: release -3 / -1 / 0 / +1 / +3 x echo +1 / +3 / lag 0.1 (60 fps frames
--      counted in seconds), one test per fps x path, the same bars (Rigid 0 asserted, Rigid 1 printed) from the later of
--      the release / the touch; the step back's bar on both.
-- 73. A-229 (Q-177 (2)): FrameCap is a rate (12° a 60 fps frame = 720°/s): the two high Studio balls (the arms swing the
--      platform up over the last ~0.1 s, the cap binds) on the built path (Rigid 1, OneStepClose 1, TiltSide 12) at
--      30 / 60 / 144: every arm angle's mean °/s over the frames inside [tc - LastWindow, tc] within 5 % of 60 fps
--      (floor 5°/s), and every arm angle <= 720°/s a frame over [tc - 0.6, tc]. Rigid 0 (live, per hand: the weight's
--      ramp is applied after limitAngles, no applied cap) printed. Mutant: the per-frame cap (frameBar = FrameCap)
--      halves the 30 fps rate (360°/s) and fails it.
-- 73b. A-229 (Q-177 (3)): the rigid hips' k cap is on the applied shift (|dk| <= kMove / (|want| x max(w, 1e-3))): the
--      scaled left-high case (NoStep 1.169 = A-228's travel x (1 - the High share 0.158), 1.464 -> 1.295, the only
--      thing the scaling changed) at 30 / 60 / 144: the hip shift and the platform miss at the touch each within 0.10 of
--      each other. Mutant: the old cap (kMove / |want|) slides k into the low basin (hips 0.09 vs 0.53) and fails it.
-- 70a. the fixture's move: the logged contact, carried by ROOT * root:Inverse(), sits on the stored path at its time;
--      every Receive enters the box at its logged touch; the facing dropped (translation only) moves contacts off.

local fs = require("@lune/fs")
local serde = require("@lune/serde")
local ArmReach = require("../src/shared/ArmReach")
local Config = require("../src/shared/Config") :: any
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local ReceiveContact = require("../src/shared/ReceiveContact")
local RigFK = require("./RigFK")
local RigidDrive = require("./RigidDrive")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local NL = string.char(10)
local ROOT, RIG, T0 = RigidDrive.ROOT, RigidDrive.RIG, RigidDrive.T0
local FPS = { 30, 60, 144 }
local BALLS = {
	{ "left-low", -2.5, -1.2 },
	{ "centre-low", 0, -1.2 },
	{ "right-low", 2.5, -1.2 },
	{ "left-waist", -2.5, 0.2 },
	{ "centre-waist", 0, 0.2 },
	{ "right-waist", 2.5, 0.2 },
	{ "left-high", -2.5, 1.8 },
	{ "centre-high", 0, 1.8 },
	{ "right-high", 2.5, 1.8 },
	{ "wide-right-waist", 3.8, 0.2 },
	{ "wide-right-4.5", 4.5, 0.2 },
	{ "wide-left-5.0", -5.0, 0.2 },
	{ "wide-right-5.5", 5.5, 0.2 },
}

type Shape = { spacing: number, v: number, sym: number, coplanar: number, elbow: number }

-- A-206's shape readings on one pose (the root's frame is ROOT).
local function shapeOf(pose: PoseMath.Pose): Shape
	local torso = ArmReach.torsoFrame(ROOT, pose, RIG)
	local le, lw = ArmReach.jointPos("Left", torso, pose, RIG)
	local re, rw = ArmReach.jointPos("Right", torso, pose, RIG)
	local spacing = (ArmReach.handPos("Left", torso, pose, RIG) - ArmReach.handPos("Right", torso, pose, RIG)).Magnitude
	local fl, fr = (lw - le).Unit, (rw - re).Unit
	local v = math.deg(math.acos(math.clamp(fl:Dot(fr), -1, 1)))
	-- the platform axis (the elbows' midpoint to the wrists' midpoint) and the platform plane (that axis and the torso's
	-- right). Row 4 "flat": symmetric = the two forearms make the same angle with the axis in the plane and neither is
	-- rolled above the other (their signed elevations out of the plane agree, |eL - eR| <= 3); coplanar = each forearm's
	-- elevation <= 5. A 5° pitch on one arm reads elevations -2.1 / +2.1 (4.2 apart): the symmetric bar is the one it fails.
	local axis = ((lw + rw) / 2 - (le + re) / 2).Unit
	local normal = axis:Cross(torso.RightVector)
	local coplanar, sym = 0, 0
	if normal.Magnitude > 1e-9 then
		local u = normal.Unit
		local eL = math.deg(math.asin(math.clamp(fl:Dot(u), -1, 1)))
		local eR = math.deg(math.asin(math.clamp(fr:Dot(u), -1, 1)))
		local function inPlane(f: Vector3): number
			local q = f - u * f:Dot(u)
			return if q.Magnitude > 1e-9 then math.deg(math.acos(math.clamp(q.Unit:Dot(axis), -1, 1))) else 0
		end
		coplanar = math.max(math.abs(eL), math.abs(eR))
		sym = math.max(math.abs(inPlane(fl) - inPlane(fr)), math.abs(eL - eR))
	end
	local el = math.max(
		math.abs(((pose.LeftElbow or {}) :: any).pitch or 0),
		math.abs(((pose.RightElbow or {}) :: any).pitch or 0)
	)
	return { spacing = spacing, v = v, sym = sym, coplanar = coplanar, elbow = el }
end

local function rootOffset(pose: PoseMath.Pose): Vector3
	return ((pose.Root or {}) :: any).offset or Vector3.zero
end

-- The worst joint step between two frames (degrees, this frame's own step) and its joint.
local function stepOf(a: PoseMath.Pose, b: PoseMath.Pose): (number, string)
	return PoseGuard.maxStep(a, b)
end

local LEGS: { [string]: boolean } = {
	LeftHip = true,
	RightHip = true,
	LeftKnee = true,
	RightKnee = true,
	LeftAnkle = true,
	RightAnkle = true,
}
-- A-217: the worst step of the legs' joints and of every other joint between two frames (degrees, joint names).
local function stepSplit(a: PoseMath.Pose, b: PoseMath.Pose): (number, string, number, string)
	local leg, legName, rest, restName = 0, "-", 0, "-"
	for _, name in PoseMath.Joints do
		if a[name] ~= nil or b[name] ~= nil then
			local st = PoseGuard.jointStep(name, a[name], b[name])
			if LEGS[name] then
				if st > leg then
					leg, legName = st, name
				end
			elseif st > rest then
				rest, restName = st, name
			end
		end
	end
	return leg, legName, rest, restName
end

type Split =
	{ leg: number, legName: string, rest: number, restName: string, added: number, addedName: string }
-- A-217: over the frames k in [k0, k1] from the touch: the worst leg step, the worst other joint's step, and the most a
-- leg's step beats the layered pose's own step of that joint at that frame (what the rigid hips add).
local function split(frames: { RigidDrive.Frame }, fps: number, k0: number, k1: number, label: string): Split
	local out: Split = { leg = 0, legName = "-", rest = 0, restName = "-", added = 0, addedName = "-" }
	local touch: number? = nil
	for _, f in frames do
		touch = touch or f.touch
	end
	for i = 2, #frames do
		local f, last = frames[i], frames[i - 1]
		if touch then
			local k = math.floor((f.t - touch) * fps + 0.5)
			if k >= k0 and k <= k1 then
				local leg, legName, rest, restName = stepSplit(last.pose, f.pose)
				if leg > out.leg then
					out.leg, out.legName = leg, `{label} {legName} k{k}`
				end
				if rest > out.rest then
					out.rest, out.restName = rest, `{label} {restName} k{k}`
				end
				if leg > 1e-9 then
					local own = PoseGuard.jointStep(legName, last.layered[legName], f.layered[legName])
					if leg - own > out.added then
						out.added, out.addedName =
							leg - own,
							string.format("%s %s k%d (%.1f over its own %.1f)", label, legName, k, leg, own)
					end
				end
			end
		end
	end
	return out
end

type Skate = {
	skate: number, -- the worst planted ankle's skate a frame (its drawn move minus its plan's; both frames planted)
	raw: number, -- the worst planted ankle's drawn move a frame (the plan's own slide / give-way included)
	rawName: string,
	skateName: string,
	onFallback: number, -- the same, on frames a leg-rate fallback fired
	frames: number, -- frames with a fallback
	noProgress: number,
	letGo: number,
	anchor: number,
	guard: number,
	layers: number, -- the most `layer` solves in one frame
	ms: number, -- the worst body layer + rigidReceive Lune ms in one frame
	msSum: number,
	msN: number,
	hip: number, -- R-223 item 2: the body layer's own Root move a frame (its output's minus the step-close's)
	hipName: string,
	hipBar: number, -- its bar: the worst frame's hip move over that frame's HipSpeed x dt (1 = at the cap)
}
local function newSkate(): Skate
	return {
		skate = 0,
		skateName = "-",
		raw = 0,
		rawName = "-",
		onFallback = 0,
		frames = 0,
		noProgress = 0,
		letGo = 0,
		anchor = 0,
		guard = 0,
		layers = 0,
		ms = 0,
		msSum = 0,
		msN = 0,
		hip = 0,
		hipName = "-",
		hipBar = 0,
	}
end
-- R-223 item 1: on every frame of a run, each foot the plan holds planted last frame and this frame (RigidDrive's
-- `planted`: not lifted by the step-close, not the body layer's stepping near foot; the root unchanged): its skate =
-- its drawn ankle's move (PoseMath.anklePoints on the drawn pose) minus its plan target's move (RigidDrive's `plan`:
-- the body layer's far-foot slide / give-way is a planned move, printed apart as `raw`); with the leg-rate fallbacks
-- counted per frame (item 3: the `layer` solves and the Lune ms per frame). Adds into `acc`.
local function skateOf(frames: { RigidDrive.Frame }, label: string, acc: Skate): Skate
	local L = RigidDrive.LEGS
	local function ankles(f: RigidDrive.Frame): { [string]: Vector3 }
		local a = PoseMath.anklePoints(f.pose, L.hipHalfWidth, L.thigh, L.shin) :: any
		return { Left = f.root * a.Left, Right = f.root * a.Right }
	end
	local last: { [string]: Vector3 }? = nil
	for i, f in frames do
		local now = ankles(f)
		local st = f.stats
		local fell = st.noProgress + st.letGo + st.anchor + st.guard > 0
		if fell then
			acc.frames += 1
		end
		acc.noProgress += st.noProgress
		acc.letGo += st.letGo
		acc.anchor += st.anchor
		acc.guard += st.guard
		acc.layers = math.max(acc.layers, st.layers)
		if f.ms > 0 then
			acc.ms = math.max(acc.ms, f.ms)
			acc.msSum += f.ms
			acc.msN += 1
		end
		local prev = frames[i - 1]
		if prev and prev.root == f.root then
			local function rootOf(q: PoseMath.Pose): Vector3
				return ((q.Root or {}) :: any).offset or Vector3.zero
			end
			local own = ((rootOf(f.afterBody) - rootOf(prev.afterBody)) - (rootOf(f.afterFeet) - rootOf(
				prev.afterFeet
			))).Magnitude
			if own > acc.hip then
				acc.hip, acc.hipName = own, string.format("%s t %.3f", label, f.t - RigidDrive.T0)
			end
			acc.hipBar = math.max(acc.hipBar, own / (Config.Anim.ReceiveContact.HipSpeed * (f.t - prev.t)))
		end
		if last and prev and prev.root == f.root then
			for _, side in { "Left", "Right" } do
				if prev.planted[side] and f.planted[side] then
					local mv = now[side] - (last :: any)[side]
					local r = mv.Magnitude
					if r > acc.raw then
						acc.raw, acc.rawName =
							r, string.format("%s %s t %.3f", label, side, f.t - RigidDrive.T0)
					end
					local m = (mv - f.root:VectorToWorldSpace(f.plan[side] - prev.plan[side])).Magnitude
					if m > acc.skate then
						acc.skate, acc.skateName =
							m, string.format("%s %s t %.3f", label, side, f.t - RigidDrive.T0)
					end
					if fell then
						acc.onFallback = math.max(acc.onFallback, m)
					end
				end
			end
		end
		last = now
	end
	return acc
end
local SKATE_68C: { [number]: Skate } = {}
local SKATE_BAR = 0.05 -- R-223: row 61b's skate bar (a planted ankle's move a frame net of its plan's)
local P68 = Config.Anim.ReceiveContact
local function skateLine(fps: number, s: Skate): string
	return string.format(
		"%3d fps: planted ankles' skate %.4f a frame (%s), on fallback frames %.4f [raw move %.4f (%s)]; body layer's own hip move %.4f a frame (%s; %.3f x HipSpeed dt); fallback frames %d (body no-progress %d, let-go %d, rigid anchor-over %d, last guard %d); layer solves <= %d a frame; body + rigidReceive %.3f ms worst, %.3f ms mean (Lune)",
		fps,
		s.skate,
		s.skateName,
		s.onFallback,
		s.raw,
		s.rawName,
		s.hip,
		s.hipName,
		s.hipBar,
		s.frames,
		s.noProgress,
		s.letGo,
		s.anchor,
		s.guard,
		s.layers,
		s.ms,
		if s.msN > 0 then s.msSum / s.msN else 0
	)
end

-- A-209's flat balls (row 56 of ReceiveContact.spec): 20 studs/s through the sweet spot and 1.5 to either side.
local function flatBalls(): { { any } }
	local sweet = ReceiveContact.sweetSpot(ROOT, Config.Anim.ReceiveContact)
	return {
		{ "flat-centre", RigidDrive.pathThrough(sweet, Vector3.new(-20, -3, 0)) },
		{ "flat-left", RigidDrive.pathThrough(sweet + Vector3.new(0, -0.6, -1.5), Vector3.new(-20, -3, 2)) },
		{ "flat-right", RigidDrive.pathThrough(sweet + Vector3.new(0, 0.6, 1.5), Vector3.new(-20, -3, -2)) },
	}
end

type Window = { step: number, stepName: string, hip: number, hipName: string, frames: number }

-- The worst joint step and Root move a frame over the frames k in [k0, k1] from the touch (k = 0 is the touch frame).
local function window(
	frames: { RigidDrive.Frame },
	fps: number,
	k0: number,
	k1: number,
	label: string
): Window
	local out: Window = { step = 0, stepName = "-", hip = 0, hipName = "-", frames = 0 }
	local touch: number? = nil -- the touch time (stamped on the frames from the touch on)
	for _, f in frames do
		touch = touch or f.touch
	end
	for i = 2, #frames do
		local f, last = frames[i], frames[i - 1]
		if touch then
			local k = math.floor((f.t - touch) * fps + 0.5)
			if k >= k0 and k <= k1 then
				out.frames += 1
				local s, j = stepOf(last.pose, f.pose)
				if s > out.step then
					out.step, out.stepName = s, `{label} {j} k{k}`
				end
				local h = (rootOffset(f.pose) - rootOffset(last.pose)).Magnitude
				if h > out.hip then
					out.hip, out.hipName = h, `{label} k{k}`
				end
			end
		end
	end
	return out
end

local function merge(a: Window, b: Window): Window
	return {
		step = math.max(a.step, b.step),
		stepName = if b.step > a.step then b.stepName else a.stepName,
		hip = math.max(a.hip, b.hip),
		hipName = if b.hip > a.hip then b.hipName else a.hipName,
		frames = a.frames + b.frames,
	}
end

-- A-220 (row 72): from frame `from` after the touch (the press release: the layer stops being driven) on, the receive
-- layer's Root move a frame net of the step-close's own (footLayer:
-- the step back after the hold walks the hips home with the feet, at HipSpeed by its spec), and that travel itself.
local function letGoHips(
	frames: { RigidDrive.Frame },
	fps: number,
	label: string,
	from: number
): {
	hip: number,
	hipName: string,
	feet: number,
	feetName: string,
	held: number,
	heldName: string,
}
	local out = { hip = 0, hipName = "-", feet = 0, feetName = "-", held = 0, heldName = "-" }
	local touch: number? = nil
	for _, f in frames do
		touch = touch or f.touch
	end
	for i = 2, #frames do
		local f, last = frames[i], frames[i - 1]
		if touch then
			local k = math.floor((f.t - touch) * fps + 0.5)
			if k >= from then
				local feet = rootOffset(f.afterFeet) - rootOffset(last.afterFeet)
				local h = (rootOffset(f.pose) - rootOffset(last.pose) - feet).Magnitude
				if f.held then
					-- R-225: an echo before (or on) the release frame still finds the platform: the hit holds the body
					-- (driven, the approach's HipSpeed) until the hold's end, where the let-go starts
					if h > out.held then
						out.held, out.heldName = h, `{label} k{k}`
					end
				elseif h > out.hip then
					out.hip, out.hipName = h, `{label} k{k}`
				end
				if feet.Magnitude > out.feet then
					out.feet, out.feetName = feet.Magnitude, `{label} k{k}`
				end
			end
		end
	end
	return out
end

-- The 12° / hip cases (row 68): { label, traj, opts } per ball, both paths.
local function cases(): { { any } }
	local out = {}
	local P = Config.Anim.ReceiveContact
	for _, ball in BALLS do
		local traj = RigidDrive.studioPath(ball[2] :: number, ball[3] :: number)
		table.insert(out, { `{ball[1]}`, traj, {} })
		-- armed early (the pre-started run: the press armed 0.4 s before the entry)
		local entry = ReceiveContact.entryTime(traj, T0, ROOT, 1, 2, P.ScanStep)
		if entry then
			table.insert(out, { `{ball[1]} armed`, traj, { armAt = entry - 0.4 } })
		end
	end
	for _, ball in flatBalls() do
		local name, traj = ball[1] :: string, ball[2] :: Trajectory.Trajectory
		local entry = ReceiveContact.entryTime(traj, T0, ROOT, 1, 2, P.ScanStep) :: number
		for _, lead in { 0.17, 0.28 } do
			table.insert(out, { `{name} arm -{lead}`, traj, { armAt = entry - lead } })
		end
		-- the earlier re-pick: the smallest step forward (1.0 / 1.5 / 2.0) that moves the entry >= 0.05 s earlier, at
		-- the earlier entry - 0.15, armed from the start (row 56)
		for _, mag in { 1.0, 1.5, 2.0 } do
			local root2 = ROOT * CFrame.new(0, 0, -mag)
			local e2 = ReceiveContact.entryTime(traj, T0, root2, 1, 2, P.ScanStep)
			if e2 and entry - e2 >= 0.05 then
				table.insert(
					out,
					{ `{name} re-pick -{mag}`, traj, { armAt = T0, root2 = root2, stepAt = e2 - 0.15 } }
				)
				break
			end
		end
	end
	return out
end

return function(test)
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"row 70a (A-217): the real-contact fixture is in RigidDrive's frame (box entry at the logged touch)",
		"row 70 (T-208 part A, A-217): rows 66b / 67b / 68b on T-206's real contacts (tests/data/ReceiveContacts.json)",
		"row 73 (A-229): FrameCap as 720 deg/s: the high balls' arms turn at the same deg/s at 30 / 60 / 144",
	})
	test(
		"row 66 (T-208 part A, A-206): the rigid platform's shape on every frame: spacing, V, flat",
		function()
			local sheet = shapeOf(RigidDrive.STANCE)
			-- A-217 item 1: row 1's reference is the straightened sheet (the Stance with this frame's shared elbow bend)
			local function sheetAt(pose: PoseMath.Pose): Shape
				return shapeOf(ReceiveContact.setElbows(RigidDrive.STANCE, ReceiveContact.elbowHold(pose), 1))
			end
			local lines = {}
			local seenPitch, seenPerHand = false, false
			for _, fps in FPS do
				local wSp, wV, wSym, wCop, wEl, n = 0, 0, 0, 0, 0, 0
				local hSp, hSym, hCop = 0, 0, 0
				for _, ball in BALLS do
					local traj = RigidDrive.studioPath(ball[2] :: number, ball[3] :: number)
					local frames = RigidDrive.run(traj, fps)
					for _, f in frames do
						if f.w >= 0.5 then
							n += 1
							local s = shapeOf(f.pose)
							wSp = math.max(wSp, math.abs(s.spacing - sheetAt(f.pose).spacing))
							wSym = math.max(wSym, s.sym)
							wCop = math.max(wCop, s.coplanar)
							if f.w >= 1 - 1e-6 then
								-- the V against the layered pose with the elbows the frame applied (A-217: they move together)
								local ref =
									ReceiveContact.setElbows(f.layered, ReceiveContact.elbowHold(f.pose), 1)
								wV = math.max(wV, math.abs(s.v - shapeOf(ref).v))
							end
							local tc = f.touch or f.tc
							if tc and f.t >= tc - 0.15 - 1e-9 and f.t <= tc + 1e-9 then
								wEl = math.max(wEl, s.elbow)
							end
							-- the row sees a 5° pitch on one arm (A-206 mutant 2)
							if not seenPitch and f.w >= 1 - 1e-6 then
								local q = table.clone(f.pose)
								local ls = (q.LeftShoulder or {}) :: any
								q.LeftShoulder = {
									pitch = (ls.pitch or 0) + 5,
									roll = ls.roll,
									yaw = ls.yaw,
									offset = ls.offset,
								}
								local m = shapeOf(q)
								seenPitch = m.sym > 3 or m.coplanar > 5
							end
						end
					end
					-- the per-hand solve on the same ball (A-206 mutant 1: rows 1 and 4 fail)
					for _, f in RigidDrive.run(traj, fps, { perHand = true }) do
						if f.w >= 0.5 then
							local s = shapeOf(f.pose)
							hSp = math.max(hSp, math.abs(s.spacing - sheet.spacing))
							hSym = math.max(hSym, s.sym)
							hCop = math.max(hCop, s.coplanar)
						end
					end
				end
				expect.truthy(n > 100, `{fps} fps: platform frames measured ({n})`)
				expect.truthy(wSp <= 0.15, `{fps} fps: hand spacing within 0.15 of the sheet ({wSp})`)
				expect.truthy(wV <= 0.5, `{fps} fps: the V carried whole ({wV})`)
				expect.truthy(wSym <= 3, `{fps} fps: forearms symmetric about the platform axis ({wSym})`)
				expect.truthy(wCop <= 5, `{fps} fps: forearms coplanar ({wCop})`)
				if hSp > 0.15 and (hSym > 3 or hCop > 5) then
					seenPerHand = true
				end
				table.insert(
					lines,
					string.format(
						"%3d fps (%d frames at w >= 0.5): spacing drift %.4f (per-hand %.3f), V carried %.3f deg, symmetric (in-plane, elevation) %.2f (per-hand %.1f), coplanar %.2f (per-hand %.1f); elbow bend tc - 0.15 .. tc %.1f deg (row 2: <= 10, A-217)",
						fps,
						n,
						wSp,
						hSp,
						wV,
						wSym,
						hSym,
						wCop,
						hCop,
						wEl
					)
				)
			end
			expect.truthy(seenPitch, "a 5° pitch on one arm fails row 4")
			expect.truthy(seenPerHand, "the per-hand solve fails rows 1 and 4")
			print(
				string.format("[T-208 A] row 66 (sheet spacing %.3f, V %.1f deg):\n", sheet.spacing, sheet.v)
					.. table.concat(lines, "\n")
			)
		end
	)

	test(
		"row 71b (R-223 item 2): replant moves the Root flat onto the planted feet within its hip room (pure)",
		function()
			local L = RigidDrive.LEGS
			local stance = RigidDrive.STANCE
			local function ankles(q: PoseMath.Pose): any
				return PoseMath.anklePoints(q, L.hipHalfWidth, L.thigh, L.shin)
			end
			local a = ankles(stance)
			-- both feet planted 0.2 to the right and 0.1 back of where the pose draws them
			local d = Vector3.new(0.2, 0, 0.1)
			local targets = { Left = a.Left + d, Right = a.Right + d }
			-- room enough: the Root moves the whole drift, both ankles land on their points (flat: the Y drift isn't
			-- the re-plant's)
			local full, m = ReceiveContact.replant(stance, targets, nil, 1, L)
			expect.near((m - d).Magnitude, 0, 1e-6)
			local got = ankles(full)
			expect.near((got.Left - targets.Left).Magnitude, 0, 1e-6)
			expect.near((got.Right - targets.Right).Magnitude, 0, 1e-6)
			-- the frame's room (HipSpeed x dt at 144 fps, 0.083): moved exactly that far, along the drift, the rest dropped
			local room = RigidDrive.params().HipSpeed / 144
			local part, mp = ReceiveContact.replant(stance, targets, nil, room, L)
			expect.near(mp.Magnitude, room, 1e-6)
			expect.near((mp.Unit - d.Unit).Magnitude, 0, 1e-6)
			expect.near((ankles(part).Left - a.Left - mp).Magnitude, 0, 1e-6)
			-- no room left (the layer's own move spent it): nothing moves
			local _, m0 = ReceiveContact.replant(stance, targets, nil, -0.01, L)
			expect.equal(m0, Vector3.zero)
			-- the stepping foot (skip) doesn't count: only the other foot's drift
			local one = { Left = a.Left + d, Right = a.Right }
			local _, ms = ReceiveContact.replant(stance, one, "Right", 1, L)
			expect.near((ms - d).Magnitude, 0, 1e-6)
			-- the leg angles and the Root's turn are untouched (the leg rate holds)
			expect.near(ReceiveContact.legStep(stance, part), 0, 1e-4)
			-- mutant: the unclamped re-plant moves past the room
			ReceiveContact._mutateForTests("replantFree", true)
			local _, mm = ReceiveContact.replant(stance, targets, nil, room, L)
			ReceiveContact._mutateForTests("replantFree", false)
			expect.truthy(
				mm.Magnitude > room + 1e-3,
				`the unclamped mutant moves past the room ({mm.Magnitude})`
			)
			-- A-255: with the frame's move so far (`used`), the clamp is on the sum. The layer carried the Root (and the
			-- planted feet) 0.07 the other way this frame: pulling back the whole drift (0.224) ends 0.154 from last
			-- frame's Root, inside 0.20, so it all lands; the old budget (0.20 - 0.07 = 0.13 left) dropped 0.094 of it
			local away = -d.Unit * 0.07
			local cap = 0.2
			local back, mb = ReceiveContact.replant(stance, targets, nil, cap, L, away)
			expect.near((mb - d).Magnitude, 0, 1e-6, "pulling back against the move so far: the whole drift")
			expect.near((ankles(back).Left - targets.Left).Magnitude, 0, 1e-6)
			-- along the move so far: the sum ends exactly on the cap, along the drift
			local along = d.Unit * 0.07
			local _, ma = ReceiveContact.replant(stance, targets, nil, cap, L, along)
			expect.near((along + ma).Magnitude, cap, 1e-6, "along it: |used + move| = the cap")
			expect.near((ma.Unit - d.Unit).Magnitude, 0, 1e-6)
			-- already over the cap: it may not grow the move (only pull it back)
			local over = d.Unit * 0.3
			local _, mo = ReceiveContact.replant(stance, targets, nil, cap, L, over)
			expect.near(mo.Magnitude, 0, 1e-6, "over the cap along the drift: no move")
			local _, mo2 = ReceiveContact.replant(stance, targets, nil, cap, L, -over)
			expect.truthy(
				(mo2 - over).Magnitude <= 0.3 + 1e-6,
				"over the cap the other way: never past where it was"
			)
			-- with a share (Config ReplantShare): the pull-back itself <= share x the cap, along the drift (the layer
			-- re-solves without it next frame); the replantWhole mutant drops that cap
			local share = 0.5
			local _, msh = ReceiveContact.replant(stance, targets, nil, cap, L, away, share)
			expect.near(msh.Magnitude, share * cap, 1e-6, "the share caps the pull-back")
			expect.near((msh.Unit - d.Unit).Magnitude, 0, 1e-6)
			ReceiveContact._mutateForTests("replantWhole", true)
			local _, mw = ReceiveContact.replant(stance, targets, nil, cap, L, away, share)
			ReceiveContact._mutateForTests("replantWhole", false)
			expect.near((mw - d).Magnitude, 0, 1e-6, "the replantWhole mutant: the whole drift")
			-- mutant: the old scalar budget starves the pull-back
			ReceiveContact._mutateForTests("replantScalar", true)
			local _, ms2 = ReceiveContact.replant(stance, targets, nil, cap, L, away)
			ReceiveContact._mutateForTests("replantScalar", false)
			expect.truthy(
				ms2.Magnitude < d.Magnitude - 0.05,
				`the scalar-budget mutant drops part of the pull-back ({ms2.Magnitude})`
			)
		end
	)

	-- A-255 (b): the two Rigid 0 let-go leaks the scaled arming ease (TcEaseGain 3.5) exposed, each on its worst case
	-- (rows 72b / 68d run them in full): (1) flat-left armed 0.28 early, the press let go 2 frames before the touch, echo
	-- +1, 30 fps: the legs' rate held the drawn weight under the ask, so the release's first frames asked for more than
	-- was drawn and the layer took HipSpeed on a let-go frame (hips 0.2025 vs HipStep x dt 0.200): a falling ask is a
	-- let-go (BodyInfo.ask). (2) wide-right-waist armed 0.4 early, 144 fps: the no-progress fallback's re-plant had only
	-- what was left of HipSpeed x dt after the layer's own move, though it pulls the Root back against that move, so
	-- the far foot skated 0.0586 (bar 0.05): the clamp is on the sum, and the pull-back itself <= ReplantShare (0.5) x
	-- the room (a whole one came back as next frame's own move: 68d's hips 0.0856 vs 0.0833). Mutants: no ask (1), the
	-- scalar budget (2, skate), no share (2, hips).
	test(
		"row 72c (A-255): the let-go's hips <= HipStep with the ask lagging, and the fallback's re-plant on the sum (Rigid 0)",
		function()
			local P = Config.Anim.ReceiveContact
			expect.equal(P.TcEaseGain, 3.5, "the scaled arming ease is on (the leaks show under it)")
			local sweet = ReceiveContact.sweetSpot(ROOT, P)
			local flatLeft =
				RigidDrive.pathThrough(sweet + Vector3.new(0, -0.6, -1.5), Vector3.new(-20, -3, 2))
			local e1 = ReceiveContact.entryTime(flatLeft, T0, ROOT, 1, 2, P.ScanStep) :: number
			local function hips(noAsk: boolean?): (number, string)
				local o = {
					armAt = e1 - 0.28,
					perHand = true,
					release = -2, -- 72b's release -3 (at 60) at 30 fps
					echo = 1,
					span = 2.2,
					noAsk = noAsk,
				} :: any
				local wd = letGoHips(RigidDrive.run(flatLeft, 30, o), 30, "flat-left arm -0.28", 0)
				return wd.hip, wd.hipName
			end
			local hipBar = P.HipStep / 30 + 1e-4
			local h, hn = hips()
			local hm = hips(true)
			expect.truthy(h <= hipBar, `(1) hips {h} ({hn}) <= {hipBar}`)
			expect.truthy(hm > hipBar, `(1) the no-ask mutant leaks ({hm})`)
			local wide = RigidDrive.studioPath(3.8, 0.2)
			local e2 = ReceiveContact.entryTime(wide, T0, ROOT, 1, 2, P.ScanStep) :: number
			local function skate(): Skate
				local o = { armAt = e2 - 0.4, perHand = true } :: any
				return skateOf(RigidDrive.run(wide, 144, o), "wide-right-waist armed", newSkate())
			end
			local sk = skate()
			ReceiveContact._mutateForTests("replantScalar", true)
			local ok, mk = pcall(skate)
			ReceiveContact._mutateForTests("replantScalar", false)
			assert(ok, mk)
			ReceiveContact._mutateForTests("replantWhole", true)
			local okW, mw = pcall(skate)
			ReceiveContact._mutateForTests("replantWhole", false)
			assert(okW, mw)
			local ownBar = P.HipSpeed / 144 + 1e-6
			expect.truthy(sk.skate <= SKATE_BAR, `(2) skate {sk.skate} ({sk.skateName})`)
			expect.truthy(
				sk.hip <= ownBar,
				`(2) the layer's own hip move {sk.hip} ({sk.hipName}) <= {ownBar}`
			)
			expect.truthy(mk.skate > SKATE_BAR, `(2) the scalar-budget mutant skates ({mk.skate})`)
			expect.truthy(mw.hip > ownBar, `(2) the whole-pull-back mutant's hips pop ({mw.hip})`)
			print(
				string.format(
					"[A-255] row 72c: (1) 30 fps let-go hips %.4f (%s; bar %.4f), no-ask mutant %.4f; (2) 144 fps skate %.4f (%s; bar %.2f), own hips %.4f (bar %.4f), scalar-budget mutant skate %.4f (%s), whole-pull-back mutant hips %.4f (%s)",
					h,
					hn,
					hipBar,
					hm,
					sk.skate,
					sk.skateName,
					SKATE_BAR,
					sk.hip,
					ownBar,
					mk.skate,
					mk.skateName,
					mw.hip,
					mw.hipName
				)
			)
		end
	)

	test(
		"row 71 (A-219): legBar / legStep / capLegs / the body layer's leg rate / the rigid hips' legs (pure)",
		function()
			local P = RigidDrive.params()
			-- legBar: LegRate x dt (720 deg/s); no dt or no LegRate: FrameCap a frame (an old caller)
			expect.near(ReceiveContact.legBar(1 / 60, P), 12, 1e-9)
			expect.near(ReceiveContact.legBar(1 / 30, P), 24, 1e-9)
			expect.near(ReceiveContact.legBar(1 / 144, P), 5, 1e-9)
			expect.equal(ReceiveContact.legBar(nil, P), P.FrameCap)
			local noRate = table.clone(P) :: any
			noRate.LegRate = nil
			expect.equal(ReceiveContact.legBar(1 / 144, noRate), P.FrameCap)
			-- legStep: the worst leg joint's whole turn; the arms don't count
			local stance = RigidDrive.STANCE
			expect.near(ReceiveContact.legStep(stance, stance), 0, 1e-4)
			local knee = table.clone(stance)
			local lk: PoseMath.JointPose = stance.LeftKnee or {}
			knee.LeftKnee = { pitch = (lk.pitch or 0) - 30, roll = lk.roll, yaw = lk.yaw }
			expect.near(ReceiveContact.legStep(stance, knee), 30, 1e-3)
			expect.near(
				ReceiveContact.legStep(stance, ArmReach.apply(stance, "Left", -60, 0, 0, 0, 1)),
				0,
				1e-4
			)
			-- capLegs: the left leg (30 deg) lags to the cap, the right (5 deg) is untouched; nil prev = as is
			local rh: PoseMath.JointPose = stance.RightHip or {}
			knee.RightHip = { pitch = (rh.pitch or 0) + 5, roll = rh.roll, yaw = rh.yaw }
			local capped = ReceiveContact.capLegs(knee, stance, 12)
			local lStep = PoseGuard.jointStep("LeftKnee", stance.LeftKnee, capped.LeftKnee)
			expect.truthy(lStep <= 12 + 1e-6 and lStep >= 11.9, `the left knee to the cap ({lStep})`)
			expect.near(PoseGuard.jointStep("RightHip", stance.RightHip, capped.RightHip), 5, 1e-3)
			expect.equal(ReceiveContact.capLegs(knee, nil, 12), knee)
			-- the body layer: a weight jump 0.5 -> 1 in one 60 fps frame on a left-waist ball. With last frame's weight the
			-- legs turn <= 12 and the weight drawn is part of the way; both ankles stay on their planted points (no skate).
			-- An old caller (no prev.w: the mutant) turns them past it.
			local legs = RigidDrive.LEGS
			local d = Vector3.new(-2.5, 0, 0)
			local b = ReceiveContact.budget(d, P)
			local zones = ReceiveContact.zonesFor(b, d, P)
			local base = PoseMath.anklePoints(RigidDrive.HOLD, legs.hipHalfWidth, legs.thigh, legs.shin)
			local p0, i0 = ReceiveContact.body(RigidDrive.HOLD, b, zones, 0.5, legs, base, P)
			local i0b = i0 :: ReceiveContact.BodyInfo
			expect.near(i0b.w, 0.5, 1e-9)
			local prev = { shift = i0b.shift, want = i0b.want, pose = p0, step = i0b.step, w = i0b.w }
			local p1, i1 = ReceiveContact.body(RigidDrive.HOLD, b, zones, 1, legs, base, P, prev, 1 / 60)
			local i1b = i1 :: ReceiveContact.BodyInfo
			local st = ReceiveContact.legStep(p0, p1)
			expect.truthy(st <= 12 + 1e-6, `the legs' step {st} <= 12`)
			expect.truthy(i1b.w > 0.5 and i1b.w < 1, `the weight drawn part of the way ({i1b.w})`)
			local got = PoseMath.anklePoints(p1, legs.hipHalfWidth, legs.thigh, legs.shin)
			local farSide = if i1b.near == "Left" then "Right" else "Left"
			local far = ((got :: any)[farSide] - (i1b.feet :: any)[farSide]).Magnitude
			expect.truthy(far <= 0.02, `the far foot stays planted ({far})`)
			local old = { shift = i0b.shift, want = i0b.want, pose = p0, step = i0b.step }
			local p2 = ReceiveContact.body(RigidDrive.HOLD, b, zones, 1, legs, base, P, old, 1 / 60)
			expect.truthy(ReceiveContact.legStep(p0, p2) > 12, "mutant: no last weight -> the legs pass 12")
			-- the rigid hips: a far-left low target pulls the hips; with last frame's legs carried (legBar 5) every leg joint
			-- stays within 5 of them; without the carry (the mutant) they move further
			local target = ROOT * Vector3.new(-4.5, -0.8, -2.2)
			local caps = ReceiveContact.rigidCaps(nil, P, nil)
			local function rigid(carry: ArmReach.RigidCarry): PoseMath.Pose
				return (
					ArmReach.rigidReceive(
						ROOT,
						RigidDrive.HOLD,
						target,
						RIG,
						0.25,
						caps,
						legs,
						1,
						Vector3.zero,
						1,
						carry
					)
				)
			end
			local held = rigid({ legs = RigidDrive.HOLD, layered = RigidDrive.HOLD, legBar = 5 })
			expect.truthy(
				ReceiveContact.legStep(RigidDrive.HOLD, held) <= 5 + 1e-3,
				"the rigid hips hold the legs to 5"
			)
			local free = rigid({})
			expect.truthy(
				ReceiveContact.legStep(RigidDrive.HOLD, free) > 5,
				"mutant: no legs carried -> past 5"
			)
		end
	)

	test("row 69 (A-217): elbowSet / setElbows / capArms / the chest guard / the carried k (pure)", function()
		local P = RigidDrive.params()
		-- elbowSet: the hold's bend until tc - ElbowFrom, ElbowSet from tc - ElbowBy on, smooth between; nil tc keeps it
		local tc = 10
		expect.near(ReceiveContact.elbowSet(12, tc - P.ElbowFrom - 0.01, tc, P), 12, 1e-9)
		expect.near(ReceiveContact.elbowSet(12, tc - P.ElbowBy, tc, P), P.ElbowSet, 1e-9)
		expect.near(ReceiveContact.elbowSet(12, tc + 0.3, tc, P), P.ElbowSet, 1e-9)
		local mid = ReceiveContact.elbowSet(12, tc - (P.ElbowFrom + P.ElbowBy) / 2, tc, P)
		expect.near(mid, (12 + P.ElbowSet) / 2, 1e-9)
		expect.equal(ReceiveContact.elbowSet(12, tc, nil, P), 12)
		expect.equal(ReceiveContact.elbowSet(12, tc, 0 / 0, P), 12)
		-- setElbows: both elbows to one value by w; pose itself at w 0 / NaN
		local stance = RigidDrive.STANCE
		local half = ReceiveContact.setElbows(stance, 0, 0.5)
		expect.near((half.LeftElbow :: any).pitch, (half.RightElbow :: any).pitch, 1e-9)
		expect.near((half.LeftElbow :: any).pitch, ReceiveContact.elbowHold(stance) / 2, 1e-9)
		expect.equal(ReceiveContact.setElbows(stance, 0, 0), stance)
		expect.equal(ReceiveContact.setElbows(stance, 0, 0 / 0), stance)
		-- capArms: one fraction for both arms, <= cap per angle; nil prev = as is
		local prev = ReceiveContact.armAngles(stance)
		local moved = ArmReach.apply(stance, "Left", -60, 0, 0, 0, 1)
		moved = ArmReach.apply(moved, "Right", -40, 0, 0, 0, 1)
		local capped = ReceiveContact.armAngles(ReceiveContact.capArms(moved, prev, 6))
		for _, side in { "Left", "Right" } do
			for i = 1, 4 do
				expect.truthy(math.abs(capped[side][i] - prev[side][i]) <= 6 + 1e-9, `{side} {i} capped`)
			end
		end
		local fl = (capped.Left[1] - prev.Left[1]) / (-60 - prev.Left[1])
		local fr = (capped.Right[1] - prev.Right[1]) / (-40 - prev.Right[1])
		expect.near(fl, fr, 1e-9) -- one fraction: the joined shape never splits
		expect.equal(ReceiveContact.capArms(moved, nil, 6), moved)
		-- the chest guard: a target through the chest stops the shared step short (<= ChestTol inside), never past it
		local torso = ArmReach.torsoFrame(ROOT, stance, RIG)
		-- the target on a grid in front of / below the chest whose unguarded step runs deepest into the body
		local through, deepest = torso.Position, -1
		for y = -1.6, 1.2, 0.2 do
			for z = -1.6, 0.4, 0.2 do
				local tgt = torso * Vector3.new(0, y, z)
				local _, _, _, o = ArmReach.solveRigidPlatform(torso, stance, tgt, RIG, 0.25)
				local d = ArmReach.armPenetration(torso, o, RIG)
				if d > deepest then
					through, deepest = tgt, d
				end
			end
		end
		local _, _, stepFree, outFree = ArmReach.solveRigidPlatform(torso, stance, through, RIG, 0.25)
		local _, _, stepG, outG = ArmReach.solveRigidPlatform(torso, stance, through, RIG, 0.25, true)
		local penFree = ArmReach.armPenetration(torso, outFree, RIG)
		local penG = ArmReach.armPenetration(torso, outG, RIG)
		expect.truthy(penFree > ArmReach.ChestTol, `the unguarded step goes through the body ({penFree})`)
		expect.truthy(penG <= ArmReach.ChestTol + 1e-6, `the guarded step stops short ({penG})`)
		expect.truthy(math.abs(stepG) < math.abs(stepFree), `shorter step ({stepG} vs {stepFree})`)
		-- the guard's own test agrees with PoseGuard on the full FK (the rows' check) within 0.02
		local fkPen = PoseGuard.penetration(RigFK.fk(outFree, nil, nil, nil, nil, true) :: any, "arm")
		local rootPen =
			ArmReach.armPenetration(ArmReach.torsoFrame(RigFK.rootCFrame(), outFree, RIG), outFree, RIG)
		expect.near(rootPen, fkPen, 0.02)
		-- the carried k: |dk| <= kMove / (|want| x max(w, 1e-3)) (A-229; w 1 here); the info carries k and the final Root
		local legs = RigidDrive.LEGS
		local caps = ReceiveContact.rigidCaps(nil, P, nil)
		local target = ROOT * Vector3.new(2.5, 0.2, -1.4)
		local _, _, i0 =
			ArmReach.rigidReceive(ROOT, RigidDrive.HOLD, target, RIG, 0.25, caps, legs, 1, nil, nil)
		local _, _, i1 = ArmReach.rigidReceive(
			ROOT,
			RigidDrive.HOLD,
			target,
			RIG,
			0.25,
			caps,
			legs,
			1,
			nil,
			nil,
			{ k = 0, kMove = 0.05 }
		)
		expect.truthy(i0.k > 0.2, `free k ({i0.k})`)
		expect.truthy(
			i1.k >= 0 and i1.k <= 0.05 / math.max(i0.shift.Magnitude / i0.k, 1e-6) + 1e-6,
			`carried k ({i1.k})`
		)
		-- the final Root offset moves <= maxMove from the carried root
		local base = ((RigidDrive.HOLD.Root or {}) :: any).offset or Vector3.zero
		local _, _, i2 = ArmReach.rigidReceive(
			ROOT,
			RigidDrive.HOLD,
			target,
			RIG,
			0.25,
			caps,
			legs,
			1,
			Vector3.zero,
			0.1,
			{ root = base }
		)
		expect.truthy(
			(i2.root - base).Magnitude <= 0.1 + 1e-6,
			`Root move capped ({(i2.root - base).Magnitude})`
		)
	end)

	test(
		"row 66b (T-208 part A, A-206 row 2): elbows >= 170 deg from tc - 0.15 through the contact",
		function()
			local worst, n, mutant = 0, 0, 0
			for _, fps in FPS do
				for _, ball in BALLS do
					local frames =
						RigidDrive.run(RigidDrive.studioPath(ball[2] :: number, ball[3] :: number), fps)
					for _, f in frames do
						local tc = f.touch or f.tc
						if f.w >= 0.5 and tc and f.t >= tc - 0.15 - 1e-9 and f.t <= tc + 1e-9 then
							local e = shapeOf(f.pose).elbow
							worst = math.max(worst, e)
							n += 1
							expect.truthy(e <= 10, `{ball[1]} @ {fps}: elbow bend {e} <= 10`)
						end
					end
					-- the mutant: the hold's elbows kept (no setElbows) fails the bar
					if fps == 60 and ball[1] == "centre-waist" then
						local held = RigidDrive.run(
							RigidDrive.studioPath(ball[2] :: number, ball[3] :: number),
							fps,
							{ holdElbows = true }
						)
						local bend = 0
						for _, f in held do
							local tc = f.touch or f.tc
							if f.w >= 0.5 and tc and f.t >= tc - 0.15 - 1e-9 and f.t <= tc + 1e-9 then
								bend = math.max(bend, shapeOf(f.pose).elbow)
							end
						end
						expect.truthy(bend > 10, `the hold's elbows fail row 2 ({bend})`)
						mutant = bend
					end
				end
			end
			expect.truthy(n > 30, `frames measured ({n})`)
			print(
				string.format(
					"[A-217] row 66b: worst elbow bend tc - 0.15 .. tc %.2f deg over %d frames (bar 10; the hold's elbows %.1f)",
					worst,
					n,
					mutant
				)
			)
		end
	)

	test(
		"row 67 (T-208 part A): PoseGuard on every frame, 13 balls + T-214's grid, Rigid 1 vs Rigid 0 (readout)",
		function()
			local grid = {}
			for _, side in { -3, -2.5, -2, -1, 0, 1, 2, 2.5, 3 } do
				for _, y in { -2, -1, -0.5, 0, 0.5, 1, 2, 3 } do
					table.insert(grid, { `grid {side} {y}`, side, y })
				end
			end
			local lines = {}
			local examples = {}
			for _, fps in FPS do
				local parts = {}
				for _, set in { { "13 balls", BALLS }, { "grid", grid } } do
					for _, perHand in { false, true } do
						local badFrames, badBalls, frames = 0, 0, 0
						for _, ball in set[2] do
							local traj = RigidDrive.studioPath(ball[2] :: number, ball[3] :: number)
							local bad = false
							for _, f in RigidDrive.run(traj, fps, { perHand = perHand }) do
								if f.w > 1e-3 or f.bw > 1e-4 then
									frames += 1
									local g = PoseGuard.check(RigFK.fk(f.pose) :: any)
									if #g > 0 then
										badFrames += 1
										if not bad and fps == 60 and not perHand then
											table.insert(
												examples,
												string.format(
													"%s t %.3f w %.2f: %s",
													ball[1],
													f.t - T0,
													f.w,
													table.concat(g, "; ")
												)
											)
										end
										bad = true
									end
								end
							end
							badBalls += if bad then 1 else 0
						end
						expect.truthy(frames > 0, `{set[1]} @ {fps}: frames measured`)
						table.insert(
							parts,
							string.format(
								"%s %s: %d / %d balls, %d / %d frames",
								set[1],
								if perHand then "Rigid 0" else "Rigid 1",
								badBalls,
								#set[2],
								badFrames,
								frames
							)
						)
					end
				end
				table.insert(lines, `{fps} fps: ` .. table.concat(parts, "; "))
			end
			print(
				"[T-208 A] row 67 (PoseGuard failures on layer frames):\n"
					.. table.concat(lines, "\n")
					.. "\n  Rigid 1 @ 60, first failing frame per ball:\n  "
					.. table.concat(examples, "\n  ")
			)
		end,
		{ slow = true }
	)

	test(
		"row 67b (T-208 part A, A-217 item 2): PoseGuard 0 failures on every layer frame (13 balls + the grid below y 1.8)",
		function()
			local set = table.clone(BALLS)
			local high = {}
			for _, side in { -3, -2.5, -2, -1, 0, 1, 2, 2.5, 3 } do
				for _, y in { -2, -1, -0.5, 0, 0.5, 1, 2, 3 } do
					table.insert(if y < 1.8 then set else high, { `grid {side} {y}`, side, y })
				end
			end
			local lines = {}
			for _, fps in FPS do
				local frames, highBad, highBalls = 0, 0, 0
				for _, ball in set do
					for _, f in
						RigidDrive.run(RigidDrive.studioPath(ball[2] :: number, ball[3] :: number), fps)
					do
						if f.w > 1e-3 or f.bw > 1e-4 then
							frames += 1
							local g = PoseGuard.check(RigFK.fk(f.pose) :: any)
							expect.equal(#g, 0, `{ball[1]} @ {fps} t {f.t - T0}: {table.concat(g, "; ")}`)
						end
					end
				end
				for _, ball in high do
					local bad = false
					for _, f in
						RigidDrive.run(RigidDrive.studioPath(ball[2] :: number, ball[3] :: number), fps)
					do
						if (f.w > 1e-3 or f.bw > 1e-4) and #PoseGuard.check(RigFK.fk(f.pose) :: any) > 0 then
							highBad += 1
							bad = true
						end
					end
					highBalls += if bad then 1 else 0
				end
				table.insert(
					lines,
					string.format(
						"%d fps: %d balls, %d layer frames, 0 failures; grid y >= 1.8 (T-213's): %d / %d balls, %d frames",
						fps,
						#set,
						frames,
						highBalls,
						#high,
						highBad
					)
				)
			end
			print("[A-217] row 67b:\n" .. table.concat(lines, "\n"))
		end,
		{ slow = true }
	)

	test(
		"row 68 (T-208 part A): the joints' step and the hips' move a frame around the touch, Rigid 1 vs Rigid 0 (readout)",
		function()
			local lines = {}
			local detail = {}
			local all = cases()
			expect.truthy(#all >= 13 + 13 + 6 + 3, `cases built ({#all})`)
			for _, fps in FPS do
				local parts = {}
				for _, perHand in { false, true } do
					local pre: Window = { step = 0, stepName = "-", hip = 0, hipName = "-", frames = 0 }
					local touch = table.clone(pre)
					local touched = 0
					for _, c in all do
						local opts = table.clone(c[3]) :: any
						opts.perHand = perHand
						local frames = RigidDrive.run(c[2], fps, opts)
						local any = false
						for _, f in frames do
							any = any or f.touch ~= nil
						end
						touched += if any then 1 else 0
						local armed = opts.armAt ~= nil
						local kPre = math.ceil(16 * fps / 60)
						if armed then
							pre = merge(pre, window(frames, fps, -kPre, -math.ceil(4 * fps / 60), c[1]))
						end
						local w = window(frames, fps, -math.ceil(2 * fps / 60), math.ceil(4 * fps / 60), c[1])
						touch = merge(touch, w)
						if fps == 60 and not perHand and (w.step > 12 or w.hip > 0.1) then
							table.insert(
								detail,
								string.format(
									"%s: step %.1f (%s), hips %.3f (%s)",
									c[1],
									w.step,
									w.stepName,
									w.hip,
									w.hipName
								)
							)
						end
					end
					expect.equal(touched, #all, `{fps} fps: every case touches`)
					table.insert(
						parts,
						string.format(
							"%s: armed touch -16..-4 (as 1/60 s) step %.1f (%s); touch -2..+4 step %.1f (%s), hips %.3f / frame (%s)",
							if perHand then "Rigid 0" else "Rigid 1",
							pre.step,
							pre.stepName,
							touch.step,
							touch.stepName,
							touch.hip,
							touch.hipName
						)
					)
				end
				table.insert(lines, `{fps} fps: ` .. table.concat(parts, " | "))
			end
			print(
				"[T-208 A] row 68 (joint step a frame / Root move a frame; bars 12 deg, 0.1 stud):\n"
					.. table.concat(lines, "\n")
					.. "\n  Rigid 1 @ 60 over the bars, touch -2..+4:\n  "
					.. table.concat(detail, "\n  ")
			)
		end,
		{ slow = true }
	)

	test(
		"row 68b (T-208 part A, A-217 item 3): hips <= 0.1 stud a 60 fps frame, every joint but the legs <= 720 deg/s",
		function()
			local lines = {}
			local all = cases()
			for _, fps in FPS do
				local hipBar = 0.1 * 60 / fps + 1e-6 -- HipStep 6 studs/s: 0.1 a 60 fps frame (class F)
				local k16, k4, k2 = math.ceil(16 * fps / 60), math.ceil(4 * fps / 60), math.ceil(2 * fps / 60)
				local worstHip, hipName, worstRest, restName = 0, "-", 0, "-"
				local worstLeg, legName, worstAdded, addedName = 0, "-", 0, "-"
				for _, c in all do
					local frames = RigidDrive.run(c[2], fps, c[3])
					local h = window(frames, fps, -k2, k4, c[1])
					expect.truthy(h.hip <= hipBar, `{c[1]} @ {fps}: hips {h.hip} ({h.hipName})`)
					local sp = split(frames, fps, -k16, k4, c[1])
					-- A-229: the guard as a rate, 720 deg/s (12 a 60 fps frame, 24 at 30, 5 at 144)
					expect.truthy(sp.rest <= 720 / fps + 1e-3, `{c[1]} @ {fps}: {sp.rest} ({sp.restName})`)
					if h.hip > worstHip then
						worstHip, hipName = h.hip, h.hipName
					end
					if sp.rest > worstRest then
						worstRest, restName = sp.rest, sp.restName
					end
					if sp.leg > worstLeg then
						worstLeg, legName = sp.leg, sp.legName
					end
					if sp.added > worstAdded then
						worstAdded, addedName = sp.added, sp.addedName
					end
				end
				-- the mutants (each one fix off) fail the row: the old HipSpeed 12 cap on the hips, the applied arms uncapped
				local mHip, mArm = 0, 0
				for _, c in all do
					local o = table.clone(c[3]) :: any
					o.hipSpeedCap = true
					mHip = math.max(mHip, window(RigidDrive.run(c[2], fps, o), fps, -k2, k4, c[1]).hip)
					local o2 = table.clone(c[3]) :: any
					o2.noAppliedCap = true
					mArm = math.max(mArm, split(RigidDrive.run(c[2], fps, o2), fps, -k16, k4, c[1]).rest)
				end
				expect.truthy(mHip > hipBar, `{fps} fps: the HipSpeed cap fails the hips ({mHip})`)
				if fps <= 60 then -- at 144 fps printed (A-229: the bar there is 5 a frame)
					expect.truthy(mArm > 720 / fps + 1e-3, `{fps} fps: the uncapped arms fail ({mArm})`)
				end
				table.insert(
					lines,
					string.format(
						"%3d fps: hips %.3f (bar %.3f; %s) [HipSpeed mutant %.3f]; non-leg joints %.2f deg (%s) [uncapped arms %.1f]; legs %.1f (%s), the most the rigid hips add to a leg %.1f (%s)",
						fps,
						worstHip,
						hipBar,
						hipName,
						mHip,
						worstRest,
						restName,
						mArm,
						worstLeg,
						legName,
						worstAdded,
						addedName
					)
				)
			end
			print(
				"[A-217] row 68b (touch -2..+4 hips, -16..+4 joints; 36 cases):"
					.. string.char(10)
					.. table.concat(lines, string.char(10))
			)
		end,
		{ slow = true }
	)

	test(
		"row 68c (T-208 part A, A-219): the legs (hips, knees, ankles) <= 720 deg/s over touch -16 .. +4",
		function()
			local lines = {}
			local reach = {}
			for _, fps in FPS do
				local bar = ReceiveContact.legBar(1 / fps, Config.Anim.ReceiveContact) + 1e-3
				local k16, k4 = math.ceil(16 * fps / 60), math.ceil(4 * fps / 60)
				local worst, worstName, layW, layName, feetW, feetName = 0, "-", 0, "-", 0, "-"
				local mBody, mRigid = 0, 0
				local sk = newSkate()
				for _, c in cases() do
					local frames = RigidDrive.run(c[2], fps, c[3])
					skateOf(frames, c[1], sk)
					local sp = split(frames, fps, -k16, k4, c[1])
					expect.truthy(sp.leg <= bar, `{c[1]} @ {fps}: {sp.leg} ({sp.legName})`)
					if sp.leg > worst then
						worst, worstName = sp.leg, sp.legName
					end
					-- the layered pose (feet + body + tilt) and the step-close alone, frame to frame
					local touch: number? = nil
					for _, f in frames do
						touch = touch or f.touch
					end
					for i = 2, #frames do
						local f, last = frames[i], frames[i - 1]
						local k = if touch then math.floor((f.t - touch) * fps + 0.5) else nil
						if k and k >= -k16 and k <= k4 then
							local l = ReceiveContact.legStep(last.layered, f.layered)
							local ft = ReceiveContact.legStep(last.afterFeet, f.afterFeet)
							expect.truthy(l <= bar, `{c[1]} @ {fps} k{k}: layered legs {l}`)
							expect.truthy(ft <= bar, `{c[1]} @ {fps} k{k}: the step-close's legs {ft}`)
							if l > layW then
								layW, layName = l, `{c[1]} k{k}`
							end
							if ft > feetW then
								feetW, feetName = ft, `{c[1]} k{k}`
							end
						end
					end
					local o1 = table.clone(c[3]) :: any
					o1.noBodyRate = true
					mBody = math.max(mBody, split(RigidDrive.run(c[2], fps, o1), fps, -k16, k4, c[1]).leg)
					local o2 = table.clone(c[3]) :: any
					o2.noLegCap = true
					mRigid = math.max(mRigid, split(RigidDrive.run(c[2], fps, o2), fps, -k16, k4, c[1]).leg)
					if fps == 60 then
						-- the reach at the touch: the rigid platform point's miss (full weight, FK), with / without the leg rate
						local o3 = table.clone(c[3]) :: any
						o3.noBodyRate, o3.noLegCap = true, true
						local function missAt(fr: { RigidDrive.Frame }): number?
							for _, f in fr do
								if f.touch and f.t >= f.touch - 1e-9 then
									return f.miss
								end
							end
							return nil
						end
						local a, b = missAt(frames), missAt(RigidDrive.run(c[2], fps, o3))
						table.insert(
							reach,
							string.format(
								"  %-26s miss %s (without the leg rate %s)",
								c[1],
								if a then string.format("%.3f", a) else "-",
								if b then string.format("%.3f", b) else "-"
							)
						)
					end
				end
				SKATE_68C[fps] = sk
				expect.truthy(mBody > bar, `{fps} fps: the body layer's bisection off fails ({mBody})`)
				expect.truthy(
					mRigid > bar,
					`{fps} fps: the rigid hips without the legs' hold fail ({mRigid})`
				)
				table.insert(
					lines,
					string.format(
						"%3d fps (bar %.1f): legs %.2f (%s); layered %.2f (%s); step-close alone %.2f (%s) [mutants: body bisection off %.1f, rigid legs' hold off %.1f]",
						fps,
						bar,
						worst,
						worstName,
						layW,
						layName,
						feetW,
						feetName,
						mBody,
						mRigid
					)
				)
			end
			print(
				"[A-219] row 68c (touch -16..+4; 36 cases):"
					.. NL
					.. table.concat(lines, NL)
					.. NL
					.. "  R-223 (every frame):"
					.. NL
					.. "  "
					.. skateLine(30, SKATE_68C[30])
					.. NL
					.. "  "
					.. skateLine(60, SKATE_68C[60])
					.. NL
					.. "  "
					.. skateLine(144, SKATE_68C[144])
					.. NL
					.. "  the platform miss at the touch, 60 fps:"
					.. NL
					.. table.concat(reach, NL)
			)
		end,
		{ slow = true }
	)

	test(
		"row 72 (A-220): the live let-go (press released at +1, the touch echo at +3): hips <= HipStep, legs <= 720 deg/s",
		function()
			local P = Config.Anim.ReceiveContact
			local lines, fails = {}, {}
			for _, fps in FPS do
				local dt = 1 / fps
				local hipBar = P.HipStep * dt + 1e-4
				local legBar = ReceiveContact.legBar(dt, P) + 1e-3
				local feetBar = P.HipSpeed * dt + 1e-4
				local release, echo = math.ceil(fps / 60), math.floor(3 * fps / 60 + 0.5)
				for _, rigid in { 0, 1 } do
					local hip, hipName, leg, legName, n, fall = 0, "-", 0, "-", 0, 0
					local feet, feetName = 0, "-"
					local mHip, mLeg = 0, 0
					for _, c in cases() do
						local o = table.clone(c[3]) :: any
						o.perHand = rigid == 0
						o.release, o.echo, o.span = release, echo, 2.2
						local fr = RigidDrive.run(c[2], fps, o)
						local touched = false
						for _, f in fr do
							touched = touched or f.touch ~= nil
							fall += f.stats.rigidLetGo
						end
						expect.truthy(touched, `{c[1]} @ {fps}: no touch`)
						local last = fr[#fr]
						expect.truthy(
							last.t < T0 + 2.2 - 2 * dt,
							`Rigid {rigid} {c[1]} @ {fps}: the let-go never ends`
						)
						local wd = letGoHips(fr, fps, c[1], release)
						local sp = split(fr, fps, 0, math.huge, c[1])
						n += 1
						if wd.hip > hip then
							hip, hipName = wd.hip, wd.hipName
						end
						if wd.feet > feet then
							feet, feetName = wd.feet, wd.feetName
						end
						if sp.leg > leg then
							leg, legName = sp.leg, sp.legName
						end
						-- Rigid 1 (off live): printed; its residuals (the step back's legs, a leg at its reach under the
						-- anchor) are R-223 item 4 (A-224 (2), gated)
						if rigid == 0 and wd.hip > hipBar then
							table.insert(fails, `Rigid {rigid} @ {fps}: hips {wd.hip} ({wd.hipName})`)
						end
						if rigid == 0 and sp.leg > legBar then
							table.insert(fails, `Rigid {rigid} @ {fps}: legs {sp.leg} ({sp.legName})`)
						end
						-- R-225 item 2: the step back's own travel (subtracted from the hips above) has its own bar: footLayer
						-- walks the hips home at HipSpeed by its spec (Rigid 0 has no step-close: 0 there)
						if wd.feet > feetBar then
							table.insert(fails, `Rigid {rigid} @ {fps}: step back {wd.feet} ({wd.feetName})`)
						end
						o.snapLetGo = true
						local mf = RigidDrive.run(c[2], fps, o)
						mHip = math.max(mHip, letGoHips(mf, fps, c[1], release).hip)
						mLeg = math.max(mLeg, split(mf, fps, 0, math.huge, c[1]).leg)
					end
					expect.truthy(
						mHip > hipBar,
						`Rigid {rigid} @ {fps}: the snap let-go fails the hips ({mHip})`
					)
					expect.truthy(
						hip < mHip / 3,
						`Rigid {rigid} @ {fps}: the let-go beats the snap ({hip} vs {mHip})`
					)
					table.insert(
						lines,
						string.format(
							"%3d fps Rigid %d (release +%d, echo +%d; %d cases): hips %.3f (bar %.3f; %s), legs %.2f (bar %.1f; %s), rigidLetGo fallbacks %d; the step back's own travel %.3f a frame (HipSpeed x dt %.3f; %s) [snap let-go: hips %.3f, legs %.1f]",
							fps,
							rigid,
							release,
							echo,
							n,
							hip,
							hipBar,
							hipName,
							leg,
							legBar,
							legName,
							fall,
							feet,
							P.HipSpeed * dt,
							feetName,
							mHip,
							mLeg
						)
					)
				end
			end
			-- R-225 item 2 mutant: a step back that lands in one frame (Rigid 1: the only path with a step-close) fails the
			-- step back's bar
			local mFeet, mName = 0, "-"
			for _, fps in { 60 } do
				for _, c in cases() do
					local o = table.clone(c[3]) :: any
					o.release, o.echo, o.span = math.ceil(fps / 60), math.floor(3 * fps / 60 + 0.5), 2.2
					o.snapStepBack = true
					local wd = letGoHips(RigidDrive.run(c[2], fps, o), fps, c[1], o.release)
					if wd.feet / (P.HipSpeed / fps) > mFeet then
						mFeet, mName = wd.feet / (P.HipSpeed / fps), `{wd.feetName} @ {fps}`
					end
				end
			end
			table.insert(
				lines,
				string.format(
					"[snap step back mutant: the step back's travel %.2f x HipSpeed x dt (%s)]",
					mFeet,
					mName
				)
			)
			print("[A-220] row 72 (the live let-go):" .. NL .. table.concat(lines, NL))
			expect.truthy(mFeet > 1 + 1e-3, `the snap step back passes the step back's bar ({mFeet})`)
			expect.truthy(#fails == 0, table.concat(fails, NL))
		end,
		{ slow = true }
	)

	-- R-225 item 1: the let-go's input timing (TASKS standing rule 3): the press release and the touch echo at every offset
	-- A-220 named, counted in seconds (60 fps frames x 1/60, rounded to the fps's own frames; a non-zero offset never rounds
	-- to 0, so -1 at 30 fps is one 30 fps frame). Release -3 / -1 (let go before the touch: BodyRelease with no hit, then
	-- the echo with no rcTarget, `not bodyHeld`), 0, +1, +3; echo +1, +3 and IncomingReplicationLag 0.1 (0.1 s after the
	-- touch). (release +3, echo +1) is the echo before the release (the rcHit hold, then clearRc(true) + bw 0 at its end).
	-- Hips from the later of the release / the touch, legs from the touch, the step back's travel on every frame. An echo on
	-- or before the release frame still finds the platform: its hold frames (RigidDrive `held`) are driven by the hit, so
	-- they keep the approach's HipSpeed (asserted on Rigid 0) and the HipStep let-go counts from the hold's end. One test
	-- per fps x path (each runs 15 offset pairs x the 36 cases; CI's slow shards balance them).
	local function offsetFrames(r60: number, fps: number): number
		if r60 == 0 then
			return 0
		end
		local n = math.max(1, math.floor(math.abs(r60) * fps / 60 + 0.5))
		return if r60 < 0 then -n else n
	end
	for _, fps in FPS do
		for _, rigid in { 0, 1 } do
			test(
				`row 72b (R-225): the let-go at every release (-3 .. +3) x echo (+1, +3, lag 0.1), {fps} fps Rigid {rigid}: `
					.. (
						if rigid == 0
							then "hips <= HipStep, legs <= 720 deg/s, step back <= HipSpeed"
							else "printed; step back <= HipSpeed"
					),
				function()
					local P = Config.Anim.ReceiveContact
					local dt = 1 / fps
					local hipBar = P.HipStep * dt + 1e-4
					local legBar = ReceiveContact.legBar(dt, P) + 1e-3
					local feetBar = P.HipSpeed * dt + 1e-4
					local heldBar = P.HipSpeed * dt + 1e-4 -- the hit's hold: driven (the approach's cap, rows 68b / 68d)
					local lines, fails = {}, {}
					local echoes = {
						{ "+1", offsetFrames(1, fps) },
						{ "+3", offsetFrames(3, fps) },
						{ "lag 0.1", math.floor(0.1 * fps + 0.5) },
					}
					for _, r60 in { -3, -1, 0, 1, 3 } do
						for _, e in echoes do
							local release, echo = offsetFrames(r60, fps), e[2] :: number
							local from = math.max(release, 0)
							local hip, hipName, leg, legName, feet, feetName, n = 0, "-", 0, "-", 0, "-", 0
							local held, heldName = 0, "-"
							for _, c in cases() do
								local o = table.clone(c[3]) :: any
								o.perHand = rigid == 0
								o.release, o.echo, o.span = release, echo, 2.2
								local fr = RigidDrive.run(c[2], fps, o)
								local touched = false
								for _, f in fr do
									touched = touched or f.touch ~= nil
								end
								local tag = `{c[1]} r{release} e{echo}`
								if not touched then
									table.insert(fails, `{tag}: no touch`)
									continue
								end
								if fr[#fr].t >= T0 + 2.2 - 2 * dt then
									table.insert(fails, `{tag}: the let-go never ends`)
								end
								local wd = letGoHips(fr, fps, c[1], from)
								local sp = split(fr, fps, 0, math.huge, c[1])
								n += 1
								if wd.hip > hip then
									hip, hipName = wd.hip, wd.hipName
								end
								if wd.feet > feet then
									feet, feetName = wd.feet, wd.feetName
								end
								if wd.held > held then
									held, heldName = wd.held, wd.heldName
								end
								if sp.leg > leg then
									leg, legName = sp.leg, sp.legName
								end
								if rigid == 0 and wd.hip > hipBar then
									table.insert(fails, `{tag}: hips {wd.hip} ({wd.hipName})`)
								end
								if rigid == 0 and wd.held > heldBar then
									table.insert(fails, `{tag}: held hips {wd.held} ({wd.heldName})`)
								end
								if rigid == 0 and sp.leg > legBar then
									table.insert(fails, `{tag}: legs {sp.leg} ({sp.legName})`)
								end
								if wd.feet > feetBar then
									table.insert(fails, `{tag}: step back {wd.feet} ({wd.feetName})`)
								end
							end
							table.insert(
								lines,
								string.format(
									"release %+d (%+d at 60) echo %s (%+d), %d cases: hips %.3f (%s), legs %.2f (%s), step back %.3f (%s); held by the hit %.3f (%s)",
									release,
									r60,
									e[1] :: string,
									echo,
									n,
									hip,
									hipName,
									leg,
									legName,
									feet,
									feetName,
									held,
									heldName
								)
							)
						end
					end
					print(
						string.format(
							"[R-225] row 72b, %d fps Rigid %d (bars: hips %.3f, legs %.1f%s; step back %.3f; held %.3f):",
							fps,
							rigid,
							hipBar,
							legBar,
							if rigid == 0 then "" else ", printed",
							feetBar,
							heldBar
						)
							.. NL
							.. table.concat(lines, NL)
					)
					expect.truthy(#fails == 0, table.concat(fails, NL))
				end,
				{ slow = true }
			)
		end
	end

	test(
		"row 68d (A-219, Rigid 0 included): the legs <= 720 deg/s over touch -16 .. +4 on the live path",
		function()
			local lines = {}
			for _, fps in FPS do
				local bar = ReceiveContact.legBar(1 / fps, Config.Anim.ReceiveContact) + 1e-3
				local k16, k4 = math.ceil(16 * fps / 60), math.ceil(4 * fps / 60)
				local worst, worstName, mBody = 0, "-", 0
				local sk = newSkate()
				for _, c in cases() do
					local o = table.clone(c[3]) :: any
					o.perHand = true
					local fr = RigidDrive.run(c[2], fps, o)
					skateOf(fr, c[1], sk)
					local sp = split(fr, fps, -k16, k4, c[1])
					expect.truthy(sp.leg <= bar, `Rigid 0 {c[1]} @ {fps}: {sp.leg} ({sp.legName})`)
					if sp.leg > worst then
						worst, worstName = sp.leg, sp.legName
					end
					o.noBodyRate = true
					mBody = math.max(mBody, split(RigidDrive.run(c[2], fps, o), fps, -k16, k4, c[1]).leg)
				end
				expect.truthy(mBody > bar, `Rigid 0 @ {fps}: the body layer's bisection off fails ({mBody})`)
				-- R-223 item 2 (A-224 (1)): no planted ankle skates over 0.05 a frame and the body layer's own Root move
				-- stays <= HipSpeed x dt on every frame; the near foot's old depth jump (the mutant) fails the skate at 144
				local hipBar = P68.HipSpeed / fps + 1e-6
				expect.truthy(sk.skate <= SKATE_BAR, `Rigid 0 @ {fps}: skate {sk.skate} ({sk.skateName})`)
				expect.truthy(
					sk.hip <= hipBar,
					`Rigid 0 @ {fps}: hip move {sk.hip} > {hipBar} ({sk.hipName})`
				)
				local mutantLine = ""
				if fps == 144 then
					local mk = newSkate()
					ReceiveContact._mutateForTests("depthJump", true)
					local ok, err = pcall(function()
						for _, c in cases() do
							local o = table.clone(c[3]) :: any
							o.perHand = true
							skateOf(RigidDrive.run(c[2], fps, o), c[1], mk)
						end
					end)
					ReceiveContact._mutateForTests("depthJump", false)
					assert(ok, err)
					expect.truthy(mk.skate > SKATE_BAR, `the depth-jump mutant fails the skate ({mk.skate})`)
					mutantLine = string.format(" [depth-jump mutant skate %.4f (%s)]", mk.skate, mk.skateName)
				end
				table.insert(
					lines,
					string.format(
						"%3d fps (bar %.1f): legs %.2f (%s) [body bisection off %.1f]",
						fps,
						bar,
						worst,
						worstName,
						mBody
					)
				)
				table.insert(lines, "  R-223 " .. skateLine(fps, sk) .. mutantLine)
			end
			print("[A-219] row 68d (Rigid 0):" .. NL .. table.concat(lines, NL))
		end,
		{ slow = true }
	)

	test(
		"row 70a (A-217): the real-contact fixture is in RigidDrive's frame (box entry at the logged touch)",
		function()
			local contacts = RigidDrive.contacts(fs.readFile, function(t: string): any
				return serde.decode("json", t)
			end)
			expect.truthy(#contacts >= 140, `contacts ({#contacts})`)
			-- the first 60 fps frame whose move crosses the receive box (RigidDrive's touch test) on `traj` about `root`
			local function entry(traj: Trajectory.Trajectory, span: number, root: CFrame): number?
				for i = 1, math.floor(span * 60) do
					local t = T0 + i / 60
					local a, b = Trajectory.positionAt(traj, t - 1 / 60), Trajectory.positionAt(traj, t)
					if TouchMath.receiveSweepFraction(a, b, root, 1, 0) then
						return t
					end
				end
				return nil
			end
			-- the move: ROOT * root:Inverse() carries the logged contact onto the stored path at contactT; the mutant drops the
			-- root's facing (translation only) and misses
			local receives, hit, worst, mutantOff = 0, 0, 0, 0
			for _, c in contacts do
				local at = Trajectory.positionAt(c.traj, c.contactT)
				local off = (ROOT * c.worldRoot:Inverse() * c.worldContact - at).Magnitude
				expect.truthy(off <= 0.05, `{c.label}: the moved contact is {off} off the path`)
				worst = math.max(worst, off)
				local flat = ROOT * CFrame.new(c.worldRoot.Position):Inverse()
				mutantOff += if (flat * c.worldContact - at).Magnitude > 0.5 then 1 else 0
				if c.kind == "Receive" then
					receives += 1
					local t = entry(c.traj, c.span, ROOT)
					if t and math.abs(t - c.touch) <= 2 / 60 + 1e-6 then
						hit += 1
					end
				end
			end
			expect.equal(
				hit,
				receives,
				`every Receive enters the box at its logged touch ({hit} / {receives})`
			)
			-- a toucher facing +X already (as ROOT) can't tell; the other side's (facing -X) and every turned root can
			expect.truthy(
				mutantOff >= #contacts / 3,
				`the facing dropped moves contacts off their path ({mutantOff})`
			)
			print(
				string.format(
					"[A-217] row 70a: %d / %d receives at the logged touch; moved contacts <= %.4f off; facing dropped: %d / %d contacts > 0.5 off",
					hit,
					receives,
					worst,
					mutantOff,
					#contacts
				)
			)
		end
	)

	test(
		"row 70 (T-208 part A, A-217): rows 66b / 67b / 68b on T-206's real contacts (tests/data/ReceiveContacts.json)",
		function()
			local contacts = RigidDrive.contacts(fs.readFile, function(t: string): any
				return serde.decode("json", t)
			end)
			expect.truthy(#contacts >= 140, `contacts ({#contacts})`)
			local lines = {}
			for _, fps in FPS do
				local hipBar = 0.1 * 60 / fps + 1e-6
				local k16, k4, k2 = math.ceil(16 * fps / 60), math.ceil(4 * fps / 60), math.ceil(2 * fps / 60)
				local elbow, elbowN, guardN, lead, dive = 0, 0, 0, 0, 0
				local hip, hipName, rest, restName, leg, legName = 0, "-", 0, "-", 0, "-"
				local sk = newSkate()
				for _, c in contacts do
					local frames = RigidDrive.run(c.traj, fps, { span = c.span })
					skateOf(frames, c.label, sk)
					local touch: number? = nil
					for _, f in frames do
						touch = touch or f.touch
						local tc = f.touch or f.tc
						if f.w >= 0.5 and tc and f.t >= tc - 0.15 - 1e-9 and f.t <= tc + 1e-9 then
							local e = shapeOf(f.pose).elbow
							expect.truthy(e <= 10, `{c.label} @ {fps}: elbow bend {e} <= 10`)
							elbow = math.max(elbow, e)
							elbowN += 1
						end
						if f.w > 1e-3 or f.bw > 1e-4 then
							guardN += 1
							local g = PoseGuard.check(RigFK.fk(f.pose) :: any)
							expect.equal(#g, 0, `{c.label} @ {fps} t {f.t - T0}: {table.concat(g, "; ")}`)
						end
					end
					-- the fixture's frame: the client's own box test fires within a frame of the logged touch (a path
					-- moved into the wrong frame misses the box or fires elsewhere)
					expect.truthy(touch ~= nil, `{c.label} @ {fps}: touches the box`)
					local d = (touch :: number) - c.touch
					if c.kind == "Receive" then
						expect.truthy(
							math.abs(d) <= 1 / fps + 1 / 60 + 1e-6,
							`{c.label} @ {fps}: touch {touch} vs logged {c.touch}`
						)
						lead = math.max(lead, math.abs(d))
					else -- a dive touches by the dive box, after the receive box (the root is the dive's at the touch)
						dive = math.min(dive, d)
					end
					local h = window(frames, fps, -k2, k4, c.label)
					local sp = split(frames, fps, -k16, k4, c.label)
					expect.truthy(h.hip <= hipBar, `{c.label} @ {fps}: hips {h.hip} ({h.hipName})`)
					expect.truthy(sp.rest <= 720 / fps + 1e-3, `{c.label} @ {fps}: {sp.rest} ({sp.restName})`) -- A-229
					expect.truthy(
						sp.leg <= 720 / fps + 1e-3,
						`{c.label} @ {fps}: legs {sp.leg} ({sp.legName})`
					)
					if h.hip > hip then
						hip, hipName = h.hip, h.hipName
					end
					if sp.rest > rest then
						rest, restName = sp.rest, sp.restName
					end
					if sp.leg > leg then
						leg, legName = sp.leg, sp.legName
					end
				end
				table.insert(
					lines,
					string.format(
						"%3d fps: Receive touch within %.3f s of the log (Dive: the receive box up to %.3f s before); elbows %.2f deg over %d frames; PoseGuard 0 / %d frames; hips %.3f (bar %.3f; %s); non-leg %.2f (%s); legs %.2f (%s; bar 720 deg/s)",
						fps,
						lead,
						-dive,
						elbow,
						elbowN,
						guardN,
						hip,
						hipBar,
						hipName,
						rest,
						restName,
						leg,
						legName
					)
				)
				table.insert(lines, "  R-223 " .. skateLine(fps, sk))
			end
			print(`[A-217] row 70 ({#contacts} real contacts):` .. NL .. table.concat(lines, NL))
		end,
		{ slow = true }
	)
	-- A-229 row 73: the arms' mean deg/s per angle over the frames inside [tc - LastWindow, tc] and the worst per-frame
	-- deg/s over [tc - 0.6, tc]
	local function armRates(frames: { RigidDrive.Frame }, fps: number): ({ number }, number, number)
		local tc: number? = nil
		for _, f in frames do
			if f.touch and f.tc then
				tc = f.tc
				break
			end
		end
		assert(tc, "a touch with a planned contact")
		local sum, n, peak = { 0, 0, 0, 0, 0, 0, 0, 0 }, 0, 0
		for i = 2, #frames do
			local f = frames[i]
			local a, b = ReceiveContact.armAngles(frames[i - 1].pose), ReceiveContact.armAngles(f.pose)
			local inLast = f.t - 1 / fps >= tc - P68.LastWindow - 1e-9 and f.t <= tc + 1e-9
			local q = 0
			for _, side in { "Left", "Right" } do
				for j = 1, 4 do
					q += 1
					local r = math.abs(b[side][j] - a[side][j]) * fps
					if inLast then
						sum[q] += r
					end
					if f.t <= tc + 1e-9 and f.t >= tc - 0.6 then
						peak = math.max(peak, r)
					end
				end
			end
			if inLast then
				n += 1
			end
		end
		for q = 1, 8 do
			sum[q] /= math.max(n, 1)
		end
		return sum, peak, n
	end
	local HIGH = { { "left-high", -2.5, 1.8 }, { "right-high", 2.5, 1.8 } }
	local function row73(mutant: boolean): ({ string }, { string })
		ReceiveContact._mutateForTests("frameCapPerFrame", mutant)
		local fails, lines = {}, {}
		for _, perHand in { false, true } do
			for _, ball in HIGH do
				local by: { [number]: { number } } = {}
				local parts = {}
				for _, fps in FPS do
					local p = RigidDrive.params(
						if perHand then { Rigid = 0 } else { OneStepClose = 1, TiltSide = 12 }
					)
					local frames = RigidDrive.run(
						RigidDrive.studioPath(ball[2] :: number, ball[3] :: number),
						fps,
						{ p = p, perHand = perHand }
					)
					local rates, peak, n = armRates(frames, fps)
					by[fps] = rates
					local shown = {}
					for q = 1, 8 do
						shown[q] = string.format("%.0f", rates[q])
					end
					table.insert(
						parts,
						string.format(
							"%d fps (%d frames) %s peak %.0f",
							fps,
							n,
							table.concat(shown, "/"),
							peak
						)
					)
					if not perHand and peak > 720 + 1e-6 then
						table.insert(fails, `{ball[1]} @ {fps}: an arm angle at {peak} deg/s > 720`)
					end
				end
				for _, fps in { 30, 144 } do
					for q = 1, 8 do
						local d = math.abs(by[fps][q] - by[60][q])
						if not perHand and d > 0.05 * math.max(by[60][q], 5) + 1e-6 then
							table.insert(
								fails,
								`{ball[1]} angle {q}: {by[fps][q]} @ {fps} vs {by[60][q]} @ 60 deg/s`
							)
						end
					end
				end
				table.insert(
					lines,
					`  {if perHand then "Rigid 0 (printed)" else "Rigid 1"} {ball[1]}: `
						.. table.concat(parts, " | ")
				)
			end
		end
		ReceiveContact._mutateForTests("frameCapPerFrame", false)
		return fails, lines
	end

	test(
		"row 73 (A-229): FrameCap as 720 deg/s: the high balls' arms turn at the same deg/s at 30 / 60 / 144",
		function()
			local fails, lines = row73(false)
			print(
				"[A-229] row 73 (arm angles' mean deg/s in the last LastWindow, sh pitch/roll/yaw/elbow L then R):"
					.. NL
					.. table.concat(lines, NL)
			)
			expect.equal(#fails, 0, table.concat(fails, "; "))
			local mFails = row73(true)
			expect.truthy(#mFails > 0, "the per-frame cap (360 deg/s at 30 fps) fails the row")
			print(`[A-229] row 73 mutant (per-frame FrameCap): {#mFails} failures, first: {mFails[1]}`)
		end,
		{ slow = true }
	)
	-- A-255 (c): row 73's live twin on today's box (T-244) with the scaled arming ease on (TcEaseGain 3.5) and the
	-- Rigid 0 let-go fixes (row 72c). Fails as at A-253 (gain 0), unchanged by (a) / (b): Rigid 1 left-high 720 @ 30 vs
	-- 610 @ 60 / 639 @ 144, right-high 720 vs 659 / 635 (peak 720 everywhere). A sampling effect of the mean: on the box
	-- the arm arrives ~0.02-0.03 s before tc at every fps; tc falls 0.030 after the last 30 fps frame, so the 30 fps
	-- window holds 2 frames, both still in the 720 travel, while the 60 fps window also holds the arrival frame (-0.014:
	-- 168 deg/s). Pending on Q-204 (the bar's measure, not the arms).
	test(
		"row 73 (A-229): FrameCap as 720 deg/s: the high balls' arms turn at the same deg/s at 30 / 60 / 144 (live box)",
		function()
			local fails, lines = row73(false)
			print(
				"[A-255] row 73 live (arm angles' mean deg/s in the last LastWindow, sh pitch/roll/yaw/elbow L then R):"
					.. NL
					.. table.concat(lines, NL)
					.. NL
					.. `  fails: {#fails}{if #fails > 0 then " - " .. table.concat(fails, "; ") else ""}`
			)
			expect.equal(#fails, 0, table.concat(fails, "; "))
			local mFails = row73(true)
			expect.truthy(#mFails > 0, "the per-frame cap (360 deg/s at 30 fps) fails the row")
		end,
		{ slow = true, pending = "T-244 live box: Q-204" }
	)

	local function row73b(mutant: boolean): ({ string }, string)
		ArmReach._mutateForTests("kCapOnK", mutant)
		local hips, misses, parts = {}, {}, {}
		for _, fps in FPS do
			local p = RigidDrive.params({ OneStepClose = 1, TiltSide = 12, NoStep = 1.169 })
			local frames = RigidDrive.run(RigidDrive.studioPath(-2.5, 1.8), fps, { p = p })
			local hip, miss: number? = nil, nil
			for _, f in frames do
				if f.touch and f.t >= f.touch then
					hip, miss = f.hip.Magnitude, f.miss
					break
				end
			end
			assert(hip and miss, "the touch frame has a rigid solve")
			hips[fps], misses[fps] = hip, miss
			table.insert(parts, string.format("%d fps hips %.3f miss %.3f", fps, hip, miss))
		end
		ArmReach._mutateForTests("kCapOnK", false)
		local fails = {}
		for _, a in FPS do
			for _, b in FPS do
				if math.abs(hips[a] - hips[b]) > 0.10 then
					table.insert(fails, `hips {a} vs {b} fps: {hips[a]} / {hips[b]}`)
				end
				if math.abs(misses[a] - misses[b]) > 0.10 then
					table.insert(fails, `miss {a} vs {b} fps: {misses[a]} / {misses[b]}`)
				end
			end
		end
		return fails, table.concat(parts, " | ")
	end

	test(
		"row 73b (A-229): the k cap on the applied shift: the scaled left-high ball's hips and miss agree at 30 / 60 / 144",
		function()
			local fails, line = row73b(false)
			print(`[A-229] row 73b (left-high, NoStep 1.169 = the scaled travel): {line}`)
			expect.equal(#fails, 0, table.concat(fails, "; "))
			local mFails, mLine = row73b(true)
			print(`[A-229] row 73b mutant (k cap by |want| only): {mLine}`)
			expect.truthy(#mFails > 0, "the old k cap fails the row")
		end,
		{ slow = true }
	)
end
