--!strict
-- T-161 (research ANIMATION_AND_FEEL idea 1, §7): the hands meet the drawn ball. For the last Anim.Reach.Lead s before a
-- predicted contact the arm(s) blend toward the drawn ball (eased weight, reach clamped a little short of a straight arm),
-- then let go over Anim.Reach.Release s after the touch. Our own arm IK in Luau, not IKControl: BodyAnimator writes every
-- joint's Transform at full weight in PreSimulation, which IKControl would not layer over (research §8).
-- Cosmetic, client pose only: no hitbox, touch or sim value reads it (sim hash unchanged). Behind Anim.ArmReach (0 = off).
--
-- Pure: poses in, poses out (PoseMath angles, degrees). The rig is the T-062 normalized R15 (every player and bot spawns
-- on it); tests/ArmReach.spec checks these attachments against tests/RigFK's T062 dump.
--
-- The solve: shoulder pitch / roll / yaw (twist) and elbow pitch (the wrist is kept) that put the hand part's
-- centre on the target, by Levenberg-Marquardt from the pose's own angles, every step inside the clinical §8 ranges
-- (PoseMath.ClinicalLimits, T-214), like PoseMath.legIK. A target past Soft x the straight-arm length (or past the pose's own hand, when
-- the sheet arm is already straighter) is pulled in to it first, so the IK never locks an elbow the sheet didn't, and the
-- elbow never bends backwards (§8 elbow 0..150); a target the arm can't reach ends on the nearest point it can (the
-- research's "clamp the reach and let it visibly miss").

local PoseGuard = require("./PoseGuard")
local PoseMath = require("./PoseMath")
local ReceiveContact = require("./ReceiveContact")

local ArmReach = {}

type Pose = PoseMath.Pose
type JointPose = PoseMath.JointPose
type Range = { min: number, max: number }

export type Side = string -- "Left" | "Right"
export type Mode = string -- "Set" | "Receive" | "Spike" | "Block"
-- Attachments (joint -> parent-side a0, child-side a1) of the chain HumanoidRootPart -> UpperTorso -> arm -> hand.
export type ArmRig = {
	root: { a0: Vector3, a1: Vector3 },
	waist: { a0: Vector3, a1: Vector3 },
	shoulder: { [string]: { a0: Vector3, a1: Vector3 } },
	elbow: { [string]: { a0: Vector3, a1: Vector3 } },
	wrist: { [string]: { a0: Vector3, a1: Vector3 } },
}
-- Per-mode hand placement around the ball (studs; Config.Anim.Reach.Offsets): Side = out along the torso's right,
-- Down = below the ball centre, Back = toward the body (against the torso's facing).
export type Offsets = { Side: number, Down: number, Back: number }

local V = Vector3.new
local function att(a0: Vector3, a1: Vector3)
	return table.freeze({ a0 = a0, a1 = a1 })
end
-- T-062 rig (tests/RigFK T062_JOINTS, dumped from a Play session 2026-11-25).
ArmReach.T062 = table.freeze({
	root = att(V(0, -1, 0), V(0, -0.2, 0)),
	waist = att(V(0, 0.2, 0), V(0, -0.8, 0)),
	shoulder = table.freeze({
		Right = att(V(1, 0.563, 0), V(-0.5, 0.3943, 0)),
		Left = att(V(-1, 0.563, 0), V(0.5, 0.3943, 0)),
	}),
	elbow = table.freeze({
		Right = att(V(0, -0.3342, 0), V(0, 0.2586, 0)),
		Left = att(V(0, -0.3341, 0), V(0, 0.2587, 0)),
	}),
	wrist = table.freeze({
		Right = att(V(0, -0.5009, 0), V(0, 0.125, 0)),
		Left = att(V(0, -0.5009, 0), V(0, 0.125, 0)),
	}),
}) :: ArmRig

local SHOULDER = { Left = "LeftShoulder", Right = "RightShoulder" }
local ELBOW = { Left = "LeftElbow", Right = "RightElbow" }
local WRIST = { Left = "LeftWrist", Right = "RightWrist" }
local EMPTY: JointPose = table.freeze({}) :: any
local BOTH: { Side } = table.freeze({ "Left", "Right" }) :: any
local RIGHT_ONLY: { Side } = table.freeze({ "Right" }) :: any
local lastIterations = 0 -- test readout (_iterationsForTests): the steps the last solve took
-- R-223 test readout (_rigidStatsForTests): running counts of rigidReceive's leg-rate fallbacks (anchor: the anchor
-- itself over the legs' cap, the Root cap alone picks the shift; guard: the last capLegs fired; letGo: A-220's
-- rigidLetGo took the plain eased shift)
local rigidStats = { anchor = 0, guard = 0, letGo = 0 }
local kCapOnK = false -- A-229 mutant (_mutateForTests)

-- Which arms reach in each mode (the spike's hitting hand is the right one: Poses.SpikeCocked).
ArmReach.Arms =
	table.freeze({ Set = BOTH, Receive = BOTH, Block = BOTH, Spike = RIGHT_ONLY }) :: { [Mode]: { Side } }

-- The hold that is waiting for a contact -> the contact it waits for (pre-contact reach only runs on these).
local HOLD_MODE: { [string]: Mode } =
	{ SetReady = "Set", SetReadyAir = "Set", Stance = "Receive", Block = "Block", SpikeCharge = "Spike" }
-- A contact one-shot -> its mode (the post-contact release).
local SHOT_MODE: { [string]: Mode } = {
	Set = "Set",
	BackSet = "Set",
	Receive = "Receive",
	Spike = "Spike",
	Feint = "Spike",
	BlockPress = "Block",
	BlockRecoil = "Block", -- T-210 part A: the touch over the held press
	BlockSoft = "Block",
}

function ArmReach.modeForHold(hold: string): Mode?
	return HOLD_MODE[hold]
end

function ArmReach.modeForShot(shot: string): Mode?
	return SHOT_MODE[shot]
end

-- T-210 part A (Studio, 784bba17): the point a touch's arms hold through the post-touch let-go. A block touch keeps the
-- pre-contact point its hands were already pressing toward (`lastMode` / `lastBall` / `lastW`: last frame's Block reach),
-- so the hold continues the touch frame's pose; the drawn ball's centre a frame later sits ~1.4 studs from the shoulders
-- and folded the elbows 35-60 deg in one or two frames (frozen by the AtTouch hit-stop). Every other touch, or a block with
-- no live Block reach: the drawn ball (T-161), else the last reach point.
function ArmReach.hitPoint(
	mode: Mode,
	lastMode: Mode?,
	lastBall: Vector3?,
	lastW: number,
	ballPos: Vector3?
): Vector3?
	if mode == "Block" and lastMode == "Block" and lastBall ~= nil and lastW > 1e-3 then
		return lastBall
	end
	return ballPos or lastBall
end

-- The UpperTorso's world CFrame for `pose` on a root at `rootCF` (Root, then Waist).
function ArmReach.torsoFrame(rootCF: CFrame, pose: Pose, rig: ArmRig): CFrame
	local lower = rootCF
		* CFrame.new(rig.root.a0)
		* PoseMath.toCFrame("Root", pose.Root or EMPTY)
		* CFrame.new(-rig.root.a1)
	return lower
		* CFrame.new(rig.waist.a0)
		* PoseMath.toCFrame("Waist", pose.Waist or EMPTY)
		* CFrame.new(-rig.waist.a1)
end

-- The shoulder joint's world position. R-209 item 1: with `pose`, the pose's shoulder offset moves the joint, by the
-- same chain handOf / jointPos walk (torso * a0 * the joint's Transform, whose translation is the offset), so the reach
-- origin, the reach spheres and the lean's shoulder midpoint agree with the FK the hand solve uses. Without `pose`, the
-- rest joint (a0) - only for callers with no pose at hand (none in src).
function ArmReach.shoulderPos(side: Side, torsoCF: CFrame, rig: ArmRig, pose: Pose?): Vector3
	local offset = pose and (pose[SHOULDER[side]] or EMPTY).offset
	if offset then
		return (torsoCF * CFrame.new(rig.shoulder[side].a0) * CFrame.new(offset)).Position
	end
	return torsoCF * rig.shoulder[side].a0
end

local function handOf(
	side: Side,
	torsoCF: CFrame,
	shoulder: JointPose,
	elbow: JointPose,
	wrist: JointPose,
	rig: ArmRig
): Vector3
	local s, e, w = rig.shoulder[side], rig.elbow[side], rig.wrist[side]
	local upper = torsoCF * CFrame.new(s.a0) * PoseMath.toCFrame(SHOULDER[side], shoulder) * CFrame.new(-s.a1)
	local lower = upper * CFrame.new(e.a0) * PoseMath.toCFrame(ELBOW[side], elbow) * CFrame.new(-e.a1)
	local hand = lower * CFrame.new(w.a0) * PoseMath.toCFrame(WRIST[side], wrist) * CFrame.new(-w.a1)
	return hand.Position
end

-- The hand part's centre (world) for the pose's arm on `side`.
function ArmReach.handPos(side: Side, torsoCF: CFrame, pose: Pose, rig: ArmRig): Vector3
	return handOf(
		side,
		torsoCF,
		pose[SHOULDER[side]] or EMPTY,
		pose[ELBOW[side]] or EMPTY,
		pose[WRIST[side]] or EMPTY,
		rig
	)
end

-- Shoulder joint -> hand centre with the elbow straight (the arm's full reach), the wrist straight or as `wrist` has it
-- (a bent wrist shortens the reach).
function ArmReach.armLength(side: Side, rig: ArmRig, wrist: JointPose?): number
	local s = rig.shoulder[side]
	return (handOf(side, CFrame.identity, EMPTY, EMPTY, wrist or EMPTY, rig) - s.a0).Magnitude
end

-- T-214: the solver's bounds stay on the clinical §8 table (PoseMath.ClinicalLimits), not the style range the clamp now
-- allows: with the style bounds the platform solve folds the arms through the chest / head and backwards on more balls
-- (tests/PoseGuard.spec receive-layer row: 49 of 72 grid balls fail a guard at 60 fps vs 28 on these bounds). The wider
-- range comes to the solve with T-208 part C (the rigid platform solve), guarded there.
local function range(name: string, axis: string): Range
	return ((PoseMath.ClinicalLimits :: any)[name] :: any)[axis] :: Range
end

-- Solves (A x = b) for the variables marked free (A symmetric n x n, Gaussian elimination with partial pivoting);
-- fixed variables get 0. Returns nil when singular.
local function solveFree(A: { { number } }, b: { number }, free: { boolean }): { number }?
	local idx: { number } = {}
	for i = 1, #b do
		if free[i] then
			table.insert(idx, i)
		end
	end
	local m = #idx
	local M: { { number } } = {}
	for r = 1, m do
		local row = {}
		for c = 1, m do
			row[c] = A[idx[r]][idx[c]]
		end
		row[m + 1] = b[idx[r]]
		M[r] = row
	end
	for c = 1, m do
		local piv = c
		for r = c + 1, m do
			if math.abs(M[r][c]) > math.abs(M[piv][c]) then
				piv = r
			end
		end
		if math.abs(M[piv][c]) < 1e-14 then
			return nil
		end
		M[c], M[piv] = M[piv], M[c]
		for r = c + 1, m do
			local f = M[r][c] / M[c][c]
			for k = c, m + 1 do
				M[r][k] -= f * M[c][k]
			end
		end
	end
	local x: { number } = table.create(#b, 0)
	for r = m, 1, -1 do
		local acc = M[r][m + 1]
		for k = r + 1, m do
			acc -= M[r][k] * x[idx[k]]
		end
		x[idx[r]] = acc / M[r][r]
	end
	return x
end

-- Solves the arm on `side` toward `target` (world). Returns shoulder pitch, roll, yaw and elbow pitch (degrees, inside
-- §8; a pose whose shoulder yaw is already past §8 - the spike's cocking exception - keeps that much room) and the
-- target actually aimed at (after the Soft clamp). `soft` = the share of the straight-elbow reach (with the pose's own
-- wrist) the hand may reach (< 1), or as far as the pose's own hand already is if that is farther.
-- The shoulder yaw is the arm's twist: it swings a bent elbow's forearm (the elbow-swivel of a two-bone solve), which an
-- arm raised to the pitch limit needs to bring the hand in over the head. Levenberg-Marquardt with an active set: a
-- variable on a limit whose step pushes past it is held there and the others are re-solved without it.
-- `start` (optional) = the angles to start from (pitch, roll, yaw, elbow; BodyAnimator passes last frame's solve, so a
-- tracked ball converges in a few steps); default the pose's own.
function ArmReach.solve(
	side: Side,
	torsoCF: CFrame,
	pose: Pose,
	target: Vector3,
	rig: ArmRig,
	soft: number,
	start: { number }?
): (number, number, number, number, Vector3)
	local sName, eName = SHOULDER[side], ELBOW[side]
	local shoulder: JointPose = pose[sName] or EMPTY
	local wrist: JointPose = pose[WRIST[side]] or EMPTY
	local origin = ArmReach.shoulderPos(side, torsoCF, rig, pose)
	-- never closer in than the sheet pose already reaches (the Receive platform's arms are straight by design)
	local sheetReach = (handOf(side, torsoCF, shoulder, pose[eName] or EMPTY, wrist, rig) - origin).Magnitude
	local maxReach = math.max(ArmReach.armLength(side, rig, wrist) * soft, sheetReach)
	local toTarget = target - origin
	if toTarget.Magnitude > maxReach then
		target = origin + toTarget.Unit * maxReach
	end
	local yawNow = shoulder.yaw or 0
	local pR, rR, yR, eR =
		range(sName, "pitch"), range(sName, "roll"), range(sName, "yaw"), range(eName, "pitch")
	local lo = { pR.min, rR.min, math.min(yR.min, yawNow), eR.min }
	local hi = { pR.max, rR.max, math.max(yR.max, yawNow), eR.max }
	local shoulderOffset = shoulder.offset
	-- a straight elbow is a singular start (bending it either way changes the reach the same): start a little bent
	local x = if start
		then { start[1], start[2], start[3], math.max(start[4], 10) }
		else {
			shoulder.pitch or 0,
			shoulder.roll or 0,
			yawNow,
			math.max((pose[eName] or EMPTY).pitch or 0, 10),
		}
	for i = 1, 4 do
		x[i] = math.clamp(x[i], lo[i], hi[i])
	end
	local function hand(v: { number }): Vector3
		return handOf(
			side,
			torsoCF,
			{ pitch = v[1], roll = v[2], yaw = v[3], offset = shoulderOffset },
			{ pitch = v[4] },
			wrist,
			rig
		)
	end
	local h = 0.25 -- degrees, finite-difference step
	-- Levenberg-Marquardt: J is ~0.03 stud per degree (J^T J ~ 1e-3); the damping shrinks after a step that brings the
	-- hand closer and grows (the step retried) after one that doesn't, so the error never rises and the redundant 4th
	-- direction never wanders.
	local lambda = 1e-6
	local p = hand(x)
	local err = (target - p).Magnitude
	lastIterations = 0
	for _ = 1, 40 do
		if err < 1e-3 then -- a thousandth of a stud
			break
		end
		local r = target - p
		local J: { Vector3 } = {}
		for i = 1, 4 do
			local v: { number }, w: { number } = table.clone(x), table.clone(x)
			v[i] += h
			w[i] -= h
			J[i] = (hand(v) - hand(w)) / (2 * h) -- central difference
		end
		local JJ: { { number } } = {}
		local b: { number } = {}
		for i = 1, 4 do
			JJ[i] = {}
			for k = 1, 4 do
				JJ[i][k] = J[i]:Dot(J[k])
			end
			b[i] = J[i]:Dot(r)
		end
		lastIterations += 1
		local improved = false
		for _ = 1, 8 do
			local A: { { number } } = {}
			for i = 1, 4 do
				A[i] = table.clone(JJ[i])
				A[i][i] += lambda
			end
			local free = { true, true, true, true }
			local dx: { number }? = nil
			for _ = 1, 4 do
				dx = solveFree(A, b, free)
				if dx == nil then
					break
				end
				local changed = false
				for i = 1, 4 do
					if free[i] and ((x[i] <= lo[i] and dx[i] < 0) or (x[i] >= hi[i] and dx[i] > 0)) then
						free[i] = false
						changed = true
					end
				end
				if not changed then
					break
				end
			end
			if dx then
				local xn = table.create(4, 0)
				for i = 1, 4 do
					xn[i] = math.clamp(x[i] + math.clamp(dx[i], -30, 30), lo[i], hi[i])
				end
				local pn = hand(xn)
				local en = (target - pn).Magnitude
				if en < err then
					improved = err - en > 1e-5 -- a step that gains less has converged (on a limit or the reach)
					x, p, err = xn, pn, en
					lambda = math.max(lambda / 3, 1e-9)
					break
				end
			end
			lambda *= 4
		end
		if not improved then
			break -- a limit (or the reach) holds the hand where it is
		end
	end
	return x[1], x[2], x[3], x[4], target
end

-- Where each reaching hand goes for `mode` around the ball at `ball` (world), on a torso at `torsoCF`.
function ArmReach.targets(mode: Mode, ball: Vector3, torsoCF: CFrame, offsets: Offsets): { [Side]: Vector3 }
	local right = torsoCF.RightVector
	local back = -torsoCF.LookVector
	local base = ball + back * offsets.Back - Vector3.yAxis * offsets.Down
	local out: { [Side]: Vector3 } = {}
	for _, side in ArmReach.Arms[mode] do
		local sign = if side == "Right" then 1 else -1
		out[side] = base + right * (offsets.Side * sign)
	end
	return out
end

local function smoothstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end
ArmReach.smoothstep = smoothstep

-- The predicted contact: the ball at `ball` moving at `vel` (studs/s) under `gravity` (studs/s^2, down) passes closest to
-- `center` at tau s from now. Sampled at `steps` points over [0, lead]. Returns tau and the ball there, or nil when the
-- ball is moving away (closest now and farther on the next sample) or never comes within `radius`.
function ArmReach.predict(
	ball: Vector3,
	vel: Vector3,
	gravity: number,
	center: Vector3,
	radius: number,
	lead: number,
	steps: number
): (number?, Vector3?)
	local bestT, bestP, bestD = 0, ball, (ball - center).Magnitude
	local n = math.max(1, math.floor(steps))
	local nextD = bestD
	for i = 1, n do
		local t = lead * i / n
		local p = ball + vel * t - Vector3.yAxis * (0.5 * gravity * t * t)
		local d = (p - center).Magnitude
		if i == 1 then
			nextD = d
		end
		if d < bestD then
			bestT, bestP, bestD = t, p, d
		end
	end
	if bestT == 0 and nextD >= bestD then
		return nil, nil -- receding (or still): no contact ahead
	end
	if bestD > radius then
		return nil, nil
	end
	return bestT, bestP
end

-- A-172 (Q-124, T-161 live): the touch fires at the hitbox edge, 2-5.5 studs from the nearer shoulder, on the ball's way in,
-- well before its closest pass. So the pre-reach is keyed on the first predicted entry into a reach sphere around each
-- reaching arm's shoulder: radius Soft x the straight-arm length (with the pose's own wrist) + the ball's radius +
-- Anim.Reach.Slack.
export type Sphere = { center: Vector3, radius: number }

-- One sphere per reaching arm of `mode` (the shoulder joint's world position).
function ArmReach.reachSpheres(
	mode: Mode,
	torsoCF: CFrame,
	pose: Pose,
	rig: ArmRig,
	soft: number,
	ballRadius: number,
	slack: number
): { Sphere }
	local out: { Sphere } = {}
	for _, side in ArmReach.Arms[mode] do
		local r = ArmReach.armLength(side, rig, pose[WRIST[side]]) * soft + ballRadius + slack
		table.insert(out, { center = ArmReach.shoulderPos(side, torsoCF, rig, pose), radius = r })
	end
	return out
end

-- How deep `p` is inside the nearest-surfaced sphere (studs, >= 0 inside, < 0 outside).
local function depth(p: Vector3, spheres: { Sphere }): number
	local best = -math.huge
	for _, s in spheres do
		local d = s.radius - (p - s.center).Magnitude
		if d > best then
			best = d
		end
	end
	return best
end

-- The first predicted entry of the ball (at `ball`, `vel`, falling at `gravity`) into any of `spheres` within `lead` s
-- (sampled at `steps` points, linear between samples). A ball already inside and still coming deeper -> tau 0 at the
-- ball (the hands track it in); already inside and on its way out, or no entry within `lead` -> nil.
function ArmReach.predictEntry(
	ball: Vector3,
	vel: Vector3,
	gravity: number,
	spheres: { Sphere },
	lead: number,
	steps: number
): (number?, Vector3?)
	local function at(t: number): Vector3
		return ball + vel * t - Vector3.yAxis * (0.5 * gravity * t * t)
	end
	local n = math.max(1, math.floor(steps))
	local d0 = depth(ball, spheres)
	if d0 >= 0 then
		if depth(at(lead / n), spheres) > d0 then
			return 0, ball
		end
		return nil, nil
	end
	local prevT, prevD = 0, d0
	for i = 1, n do
		local t = lead * i / n
		local d = depth(at(t), spheres)
		if d >= 0 then
			local te = prevT + (t - prevT) * (prevD / (prevD - d))
			return te, at(te)
		end
		prevT, prevD = t, d
	end
	return nil, nil
end

-- The pre-contact the hold's arms reach for: the first entry into `spheres` (predictEntry), else the closest pass within
-- `radius` of `center` (predict, the T-161 rule: a ball that never enters still gets the arm turned toward it).
function ArmReach.preContact(
	ball: Vector3,
	vel: Vector3,
	gravity: number,
	spheres: { Sphere },
	center: Vector3,
	radius: number,
	lead: number,
	steps: number
): (number?, Vector3?)
	local tau, at = ArmReach.predictEntry(ball, vel, gravity, spheres, lead, steps)
	if tau and at then
		return tau, at
	end
	return ArmReach.predict(ball, vel, gravity, center, radius, lead, steps)
end

-- A-172 part 2 (Anim.Reach.Lean, cosmetic, default 0): the Waist tips up to `degrees` x `w` toward the ball, in the
-- direction that brings the reaching shoulders' midpoint closest to it (a numeric gradient over Waist pitch / roll, so
-- no sign convention is assumed), inside §8; never past the point where the lean stops helping. Returns a new pose
-- (the Waist only) or `pose` itself when there is nothing to do.
function ArmReach.lean(
	mode: Mode,
	rootCF: CFrame,
	pose: Pose,
	ball: Vector3,
	rig: ArmRig,
	degrees: number,
	w: number
): Pose
	local amount = degrees * w
	if amount <= 1e-3 then
		return pose
	end
	local waist: JointPose = pose.Waist or EMPTY
	local p0, r0 = waist.pitch or 0, waist.roll or 0
	local arms = ArmReach.Arms[mode]
	local function dist(pitch: number, roll: number): number
		local test = table.clone(pose)
		test.Waist = { pitch = pitch, roll = roll, yaw = waist.yaw, offset = waist.offset }
		local t = ArmReach.torsoFrame(rootCF, test, rig)
		local c = Vector3.zero
		for _, side in arms do
			c += ArmReach.shoulderPos(side, t, rig, test)
		end
		return (ball - c / #arms).Magnitude
	end
	local h = 0.5
	local gp = (dist(p0 + h, r0) - dist(p0 - h, r0)) / (2 * h)
	local gr = (dist(p0, r0 + h) - dist(p0, r0 - h)) / (2 * h)
	local g = math.sqrt(gp * gp + gr * gr)
	if g < 1e-6 then
		return pose
	end
	local pR, rR = range("Waist", "pitch"), range("Waist", "roll")
	local d0 = dist(p0, r0)
	-- halve the lean while it overshoots (the full tip would carry the shoulders past the ball's nearest point)
	for _ = 1, 6 do
		local pitch = math.clamp(p0 - gp / g * amount, math.min(pR.min, p0), math.max(pR.max, p0))
		local roll = math.clamp(r0 - gr / g * amount, math.min(rR.min, r0), math.max(rR.max, r0))
		if dist(pitch, roll) < d0 then
			local out = table.clone(pose)
			out.Waist = { pitch = pitch, roll = roll, yaw = waist.yaw, offset = waist.offset }
			return out
		end
		amount /= 2
	end
	return pose
end

-- Pre-contact weight: 0 at `lead` s before the predicted contact, 1 at it (smoothstep).
function ArmReach.preWeight(tau: number?, lead: number): number
	if tau == nil or lead <= 0 then
		return 0
	end
	return smoothstep(1 - tau / lead)
end

-- Post-contact weight: from `w0` (the weight at the touch) to 0 over `release` s (smoothstep).
function ArmReach.postWeight(w0: number, since: number, release: number): number
	if release <= 0 then
		return 0
	end
	return w0 * (1 - smoothstep(since / release))
end

-- The applied weight never drops faster than 1 / release per second (a ball that passes without a touch lets go
-- smoothly); it rises as the target asks (the pre-contact schedule is already eased).
function ArmReach.stepWeight(prev: number, target: number, dt: number, release: number): number
	if target >= prev then
		return math.clamp(target, 0, 1)
	end
	local fall = if release > 0 then dt / release else 1
	return math.clamp(math.max(target, prev - fall), 0, 1)
end

-- `pose` with the arm on `side` blended toward the solved angles by `w` (a new table; the other joints are shared).
-- The offsets, the elbow's other axes and the wrist stay as the pose has them.
function ArmReach.apply(
	pose: Pose,
	side: Side,
	pitch: number,
	roll: number,
	yaw: number,
	elbow: number,
	w: number
): Pose
	local out = table.clone(pose)
	local sName, eName = SHOULDER[side], ELBOW[side]
	local s: JointPose = pose[sName] or EMPTY
	local e: JointPose = pose[eName] or EMPTY
	local sp, sr, sy, ep = s.pitch or 0, s.roll or 0, s.yaw or 0, e.pitch or 0
	out[sName] = {
		pitch = sp + (pitch - sp) * w,
		roll = sr + (roll - sr) * w,
		yaw = sy + (yaw - sy) * w,
		offset = s.offset,
	}
	out[eName] = { pitch = ep + (elbow - ep) * w, roll = e.roll, yaw = e.yaw, offset = e.offset }
	return out
end

-- T-202 part 2a: the elbow and wrist joints' world positions for the pose's arm on `side`.
function ArmReach.jointPos(side: Side, torsoCF: CFrame, pose: Pose, rig: ArmRig): (Vector3, Vector3)
	local s, e, w = rig.shoulder[side], rig.elbow[side], rig.wrist[side]
	local upper = torsoCF
		* CFrame.new(s.a0)
		* PoseMath.toCFrame(SHOULDER[side], pose[SHOULDER[side]] or EMPTY)
		* CFrame.new(-s.a1)
	local elbowAt = upper * CFrame.new(e.a0)
	local lower = elbowAt * PoseMath.toCFrame(ELBOW[side], pose[ELBOW[side]] or EMPTY) * CFrame.new(-e.a1)
	return elbowAt.Position, (lower * CFrame.new(w.a0)).Position
end

-- T-202 part 2a: the pose's forearm platform point (ReceiveContact.forearmPoint: `proximal` studs up each forearm from
-- the wrist, midway between the arms). T-202 part 2c item 10: `sides` = one arm ({ "Right" } / { "Left" }, the dive's
-- reaching arm) gives that forearm's own point; default both.
function ArmReach.platformPoint(
	torsoCF: CFrame,
	pose: Pose,
	rig: ArmRig,
	proximal: number,
	sides: { Side }?
): Vector3
	if sides and #sides == 1 then
		local e, w = ArmReach.jointPos(sides[1], torsoCF, pose, rig)
		return ReceiveContact.forearmPoint(w, w, e, e, proximal)
	end
	local le, lw = ArmReach.jointPos("Left", torsoCF, pose, rig)
	local re, rw = ArmReach.jointPos("Right", torsoCF, pose, rig)
	return ReceiveContact.forearmPoint(lw, rw, le, re, proximal)
end

-- T-202 part 2a: both arms solved so the forearm platform point (not the hands) lands on `target`. Each hand aims at
-- the target plus its own offset from the platform point (the arms keep their spacing and their straight elbows);
-- each further pass moves both hand targets by what the platform point still misses. Returns the solved angles per
-- side ({ pitch, roll, yaw, elbow }) and the platform point's miss (studs) after the last pass. T-202 part 2c item 10:
-- `sides` = the arms that solve (default both); one arm ({ "Right" }: the dive's reach) puts its own forearm point on
-- the target and leaves the other arm alone (no entry for it in the result).
function ArmReach.solvePlatform(
	torsoCF: CFrame,
	pose: Pose,
	target: Vector3,
	rig: ArmRig,
	soft: number,
	proximal: number,
	passes: number,
	start: { [Side]: { number } }?,
	sides: { Side }?
): ({ [Side]: { number } }, number)
	local arms = sides or BOTH
	local fp = ArmReach.platformPoint(torsoCF, pose, rig, proximal, arms)
	local aim: { [Side]: Vector3 } = {}
	for _, side in arms do
		aim[side] = ArmReach.handPos(side, torsoCF, pose, rig) + (target - fp)
	end
	local solved: { [Side]: { number } } = {}
	local warm = start
	local miss = (target - fp).Magnitude
	for _ = 1, math.max(1, math.floor(passes)) do
		local out = pose
		for _, side in arms do
			local a, b, y, e = ArmReach.solve(side, torsoCF, pose, aim[side], rig, soft, warm and warm[side])
			solved[side] = { a, b, y, e }
			out = ArmReach.apply(out, side, a, b, y, e, 1)
		end
		local gap = target - ArmReach.platformPoint(torsoCF, out, rig, proximal, arms)
		miss = gap.Magnitude
		if miss < 0.01 then
			break
		end
		for _, side in arms do
			aim[side] += gap
		end
		warm = solved
	end
	return solved, miss
end

-- R-211: how far the two shoulder pivots sit off one torso-X line (studs): |(pL - pR) across torsoCF.RightVector|. The
-- rigid platform's shared pitch step turns each arm about its own pivot, which carries the joined shape whole only
-- while this is ~0 (the rest rig, mirror-symmetric shoulder offsets in Y and Z). The trunk (Waist roll) moves both
-- pivots together and keeps it 0; an asymmetric shoulder offset (one up / forward more than the other) does not.
ArmReach.SkewWarn = 0.01 -- R-211: studs; above it the rigid step visibly bends the joined shape (BodyAnimator warns once)
function ArmReach.pivotSkew(torsoCF: CFrame, pose: Pose, rig: ArmRig): number
	local delta = ArmReach.shoulderPos("Left", torsoCF, rig, pose)
		- ArmReach.shoulderPos("Right", torsoCF, rig, pose)
	local axis = torsoCF.RightVector
	return (delta - axis * delta:Dot(axis)).Magnitude
end

-- T-208 item 1 (part C): the rigid platform. The two arms turn as one joined shape: one shoulder-pitch step `d`, shared
-- by both arms. Pitch is the outermost rotation of PoseMath's joint order (Rx * Rz * Ry), about the torso's X axis, and
-- both shoulder joints lie on one torso-X line (a0 = (+-1, 0.563, 0); symmetric pose offsets keep them there), so the
-- step turns the whole pair about the shoulder line: the hand spacing, the elbows, the forearms' V, the roll / yaw and
-- the wrists are carried whole. The platform point moves on a circle about that line; the solve takes the point of it
-- nearest `target` (closed form: the angle between the two in the plane across the axis), inside both shoulders' §8
-- pitch ranges. A target off the circle (out of reach, or beside the chest) -> the shape stops short, intact: never one
-- arm, never a flip (both arms always move by the same `d`). Sideways reach is the body's job (T-208 item 3: hips,
-- travel, footwork), the shoulder tilt only aims. Returns the solved angles per side ({ pitch, roll, yaw, elbow }, the
-- format of solvePlatform), the platform point's miss (studs, by FK), `d` (degrees), (T-208 item 3) the solved pose and
-- (R-211) the pivots' skew (ArmReach.pivotSkew): the rigid step is exact only while it is ~0; each arm turns about its
-- own pivot, so a skew s bends the hand difference by 2 sin(d / 2) s off the carried shape.
-- A-217 item 2: the body boxes and the arm parts the guard reads (T-062 rig: tests/RigFK T062_SIZES / T062_JOINTS' Neck).
local GUARD_SIZE = table.freeze({
	UpperTorso = V(2, 1.6, 1),
	LowerTorso = V(2, 0.4001, 1),
	Head = V(1.1962, 1.2029, 1.1979),
	UpperArm = V(1, 1.1687, 1),
	LowerArm = V(1, 1.0519, 1),
	Hand = V(1, 0.3001, 1),
})
local GUARD_NECK = att(V(0, 0.8, 0), V(0, -0.586, 0))
ArmReach.ChestTol = 0.1 -- A-217 item 2: studs an arm part's centre line may run inside the torso / head (PoseGuard's 0.15 - a margin)
local CHEST_SCAN = 8 -- A-217 item 2: samples along the shared step (the sweep from the pose's own pitch is clear up to the first bad one)
local CHEST_REFINE = 6 -- bisection rounds inside the first bad sample's interval

-- A-217 item 2: the deepest an arm part (upper arm, forearm, hand) runs inside the UpperTorso, LowerTorso or Head for
-- `pose` on the torso `torsoCF` (studs, 0 = none; PoseGuard.penetration on those parts, the guard's own test).
function ArmReach.armPenetration(torsoCF: CFrame, pose: Pose, rig: ArmRig): (number, string)
	local parts: PoseGuard.Rig = {
		UpperTorso = { cf = torsoCF, size = GUARD_SIZE.UpperTorso },
		LowerTorso = {
			cf = torsoCF * CFrame.new(rig.waist.a1) * PoseMath.toCFrame("Waist", pose.Waist or EMPTY)
				:Inverse() * CFrame.new(-rig.waist.a0),
			size = GUARD_SIZE.LowerTorso,
		},
		Head = {
			cf = torsoCF
				* CFrame.new(GUARD_NECK.a0)
				* PoseMath.toCFrame("Neck", pose.Neck or EMPTY)
				* CFrame.new(-GUARD_NECK.a1),
			size = GUARD_SIZE.Head,
		},
	}
	for _, side in BOTH do
		local s, e, w = rig.shoulder[side], rig.elbow[side], rig.wrist[side]
		local upper = torsoCF
			* CFrame.new(s.a0)
			* PoseMath.toCFrame(SHOULDER[side], pose[SHOULDER[side]] or EMPTY)
			* CFrame.new(-s.a1)
		local lower = upper
			* CFrame.new(e.a0)
			* PoseMath.toCFrame(ELBOW[side], pose[ELBOW[side]] or EMPTY)
			* CFrame.new(-e.a1)
		local hand = lower
			* CFrame.new(w.a0)
			* PoseMath.toCFrame(WRIST[side], pose[WRIST[side]] or EMPTY)
			* CFrame.new(-w.a1)
		parts[side .. "UpperArm"] = { cf = upper, size = GUARD_SIZE.UpperArm }
		parts[side .. "LowerArm"] = { cf = lower, size = GUARD_SIZE.LowerArm }
		parts[side .. "Hand"] = { cf = hand, size = GUARD_SIZE.Hand }
	end
	return PoseGuard.penetration(parts, "arm")
end

function ArmReach.solveRigidPlatform(
	torsoCF: CFrame,
	pose: Pose,
	target: Vector3,
	rig: ArmRig,
	proximal: number,
	guard: boolean?
): ({ [Side]: { number } }, number, number, Pose, number)
	local p0 = ArmReach.platformPoint(torsoCF, pose, rig, proximal)
	local axis = torsoCF.RightVector
	local pivot = ArmReach.shoulderPos("Right", torsoCF, rig, pose)
	local skew = ArmReach.pivotSkew(torsoCF, pose, rig)
	local a, b = p0 - pivot, target - pivot
	local ap, bp = a - axis * a:Dot(axis), b - axis * b:Dot(axis)
	local best = 0
	if ap.Magnitude > 1e-6 and bp.Magnitude > 1e-6 then
		best = math.deg(math.atan2(axis:Dot(ap:Cross(bp)), ap:Dot(bp)))
	end
	-- the shared step's range: both shoulders stay inside §8 pitch (a sheet already past it keeps that much room)
	local pR = range("RightShoulder", "pitch")
	local lo, hi = -math.huge, math.huge
	for _, side in BOTH do
		local p = (pose[SHOULDER[side]] or EMPTY).pitch or 0
		lo = math.max(lo, math.min(pR.min - p, 0))
		hi = math.min(hi, math.max(pR.max - p, 0))
	end
	local function missAt(d: number): number
		return (target - (pivot + CFrame.fromAxisAngle(axis, math.rad(d)) * a)).Magnitude
	end
	-- the distance to the target falls monotonically along the circle toward `best` (either way round), so the nearest
	-- allowed step is `best` itself (or a turn of it) when the range holds it, else the nearer end
	local d: number? = nil
	for _, c in { best, best - 360, best + 360 } do
		if c >= lo and c <= hi then
			d = c
			break
		end
	end
	local step = d or (if missAt(lo) <= missAt(hi) then lo else hi)
	local function posed(st: number): Pose
		local o = pose
		for _, side in BOTH do
			local s: JointPose = pose[SHOULDER[side]] or EMPTY
			local e: JointPose = pose[ELBOW[side]] or EMPTY
			o = ArmReach.apply(o, side, (s.pitch or 0) + st, s.roll or 0, s.yaw or 0, e.pitch or 0, 1)
		end
		return o
	end
	if guard and step ~= 0 then
		-- A-217 item 2 (no limb through the body): the shared step's range ends before the first step on the sweep from
		-- the pose's own pitch that puts an arm part inside the torso / head; the platform stops short over the chest.
		-- A pose already inside at step 0 keeps the step (the sweep can only leave it).
		local function bad(st: number): boolean
			return (ArmReach.armPenetration(torsoCF, posed(st), rig)) > ArmReach.ChestTol
		end
		if not bad(0) then
			local good = 0
			for i = 1, CHEST_SCAN do
				local f = i / CHEST_SCAN
				if bad(step * f) then
					local okF, badF = good, f
					for _ = 1, CHEST_REFINE do
						local m = (okF + badF) / 2
						if bad(step * m) then
							badF = m
						else
							okF = m
						end
					end
					step = step * okF
					break
				end
				good = f
			end
		end
	end
	local solved: { [Side]: { number } } = {}
	for _, side in BOTH do
		local s: JointPose = pose[SHOULDER[side]] or EMPTY
		local e: JointPose = pose[ELBOW[side]] or EMPTY
		solved[side] = { (s.pitch or 0) + step, s.roll or 0, s.yaw or 0, e.pitch or 0 }
	end
	local out = posed(step)
	local miss = (target - ArmReach.platformPoint(torsoCF, out, rig, proximal)).Magnitude
	return solved, miss, step, out, skew
end

-- T-208 item 3 (part C): the hips go where the rigid platform needs them. `caps` bound the hips' shift in `frame`'s axes
-- (the root's: X right, Y up, Z back): |X| <= side, -down <= Y <= up, -fore <= Z <= back. The shoulders aim first (the
-- rigid solve's nearest point on its circle at the current shift), then the hips take what that point still misses,
-- clamped to the caps (the clamp is the nearest allowed shift: the box is axis-aligned in an orthonormal frame); a few
-- rounds of the two (each never raises the miss) settle both. With no cap binding, one round lands the platform exactly
-- (a translation moves the whole circle). Returns the shift (in `frame`'s axes, studs; add it to the Root offset), the
-- solved angles per side, the miss (studs, by FK at the shifted torso), the shared step (deg) and the solved pose.
export type HipCaps = { side: number, back: number, fore: number, down: number, up: number }
local HIP_ROUNDS = 4
function ArmReach.hipsForRigidPlatform(
	torsoCF: CFrame,
	pose: Pose,
	target: Vector3,
	rig: ArmRig,
	proximal: number,
	frame: CFrame,
	caps: HipCaps
): (Vector3, { [Side]: { number } }, number, number, Pose)
	local rot = frame.Rotation
	local function cap(v: number, lo: number, hi: number): number
		return math.clamp(v, -math.max(lo, 0), math.max(hi, 0))
	end
	local shift = Vector3.zero
	local solved, miss, step, out = ArmReach.solveRigidPlatform(torsoCF, pose, target, rig, proximal)
	for _ = 1, HIP_ROUNDS do
		if miss < 1e-4 then
			break
		end
		-- the shape's point at this step, unshifted: the hips want target - that point
		local point = ArmReach.platformPoint(torsoCF, out, rig, proximal)
		local want = rot:PointToObjectSpace(target - point)
		local nextShift = Vector3.new(
			cap(want.X, caps.side, caps.side),
			cap(want.Y, caps.down, caps.up),
			cap(want.Z, caps.fore, caps.back)
		)
		local moved = torsoCF + rot * nextShift
		local s2, m2, d2, o2 = ArmReach.solveRigidPlatform(moved, pose, target, rig, proximal)
		if m2 > miss then
			break -- never worse (alternating nearest points can't raise it; a float tie keeps the last)
		end
		local gain = miss - m2
		shift, solved, miss, step, out = nextShift, s2, m2, d2, o2
		if gain < 1e-6 then
			break
		end
	end
	return shift, solved, miss, step, out
end

-- T-208 part A step 1: the receive layer's rigid platform (BodyAnimator's Receive branch under
-- Anim.ReceiveContact.Rigid; replaces solvePlatform's per-hand aims). From `pose` (the body layer and the lean already
-- on it): the hips take what the joined shape can't reach (hipsForRigidPlatform inside `caps`, scaled by `w`, moved at
-- most `maxMove` studs from `prevShift`); the legs re-solve so both ankles stay where `pose` had them
-- (PoseMath.feetPin / pinFeet: a Root drop the legs need is taken); then the one shared shoulder step aims the shape
-- from the final torso (solveRigidPlatform). The arms are not applied: the caller step-limits `solved` and applies it
-- at `w` (only the shoulder pitch differs from `pose`, by the same step on both arms, so the shape stays whole at every
-- weight). Returns the body pose (hips + legs moved), `solved` ({ pitch, roll, yaw, elbow } per side) and the info:
-- `shift` (root axes, studs, added to the Root offset; the feed-back for `prevShift`), `miss` (the platform point's
-- miss at full weight, by FK), `step` (deg) and `skew` (R-211: the pivots' offset across torso X).
local RIGID_FOOT = 0.03 -- studs: a planted ankle moved further than this by the hip shift = the shift is refused
local RIGID_SEARCH = 8 -- golden-section rounds for the hip shift's kept fraction (0.618^8: k to ~0.02)
export type RigidLegs = { hipHalfWidth: number, thigh: number, shin: number, reach: number }
export type RigidInfo = { shift: Vector3, miss: number, step: number, skew: number, k: number, root: Vector3 }
-- A-217 item 3: last frame's rigid state the next frame carries: `k` (the kept fraction of the wanted shift; it moves at
-- most kMove / (|want| x max(w, 1e-3)) a frame, A-229: the applied shift want x k x w moves <= kMove) and `root` (last frame's final Root offset: the layered pose's + the shift + the legs'
-- re-pin drop; this frame's moves at most maxMove from it). A-219: `legs` (last frame's drawn pose), `layered` (last
-- frame's layered pose, before the rigid hips) and `legBar` (deg this frame, ReceiveContact.legBar): the rigid hips own
-- only what they add to the legs, so the same bisection keeps every leg joint's step from `legs` within
-- max(legBar, the layered pose's own step from `layered`).
export type RigidCarry = {
	k: number?,
	kMove: number?,
	root: Vector3?,
	legs: Pose?,
	layered: Pose?,
	legBar: number?,
}
-- `pose` with the hips moved by `shift` (root axes, studs, added to the Root offset) over planted feet: both ankles stay
-- where `pose` has them (PoseMath.feetPin at legs.reach / pinFeet; a Root drop the legs need is taken), then footPlant.
-- A ~zero shift returns `pose` itself. Also the rigid layer's let-go (BodyAnimator eases the last shift back to zero).
function ArmReach.hipsShifted(pose: Pose, shift: Vector3, legs: RigidLegs): Pose
	if not (shift.Magnitude > 1e-6) then
		return pose
	end
	local feet = PoseMath.feetPin(pose, legs.reach, legs.hipHalfWidth, legs.thigh, legs.shin)
	local rootJ: JointPose = pose.Root or EMPTY
	local moved = table.clone(pose)
	moved.Root = {
		pitch = rootJ.pitch,
		roll = rootJ.roll,
		yaw = rootJ.yaw,
		offset = (rootJ.offset or Vector3.zero) + shift,
	}
	return PoseMath.footPlant(PoseMath.pinFeet(moved, feet, 1))
end
local function rootY(p: Pose): Vector3
	return (p.Root or EMPTY).offset or Vector3.zero
end
local ANCHOR_ROUNDS = 4 -- A-220: fixed-point rounds for the shift that keeps last frame's Root (anchorShift)
-- A-220: the shift whose drawn Root (the shift + the legs' re-pin drop, hipsShifted) is last frame's `prevRoot` as near
-- as a few fixed-point rounds get it (the drop changes slowly with the shift): the shift alone would add this frame's
-- drop on top of the one already in `prevRoot`, and the anchor would sink frame after frame.
local function anchorShift(pose: Pose, prevRoot: Vector3, legs: RigidLegs): (Vector3, Pose)
	local base = rootY(pose)
	local sh = prevRoot - base
	local b = ArmReach.hipsShifted(pose, sh, legs)
	for _ = 1, ANCHOR_ROUNDS do
		local err = prevRoot - rootY(b)
		if err.Magnitude <= 1e-4 then
			break
		end
		local next = sh + err
		local nb = ArmReach.hipsShifted(pose, next, legs)
		if (prevRoot - rootY(nb)).Magnitude >= err.Magnitude then
			break -- no better (a leg at its reach): keep the last
		end
		sh, b = next, nb
	end
	return sh, b
end
-- A-217 item 3 (b) / A-219 (2): `body` (= `pose` with the hips moved by `shift`) with its final Root offset moved <= maxMove
-- from last frame's (c.root, else the layered pose + prevShift) and its legs <= max(legBar, the layered pose's own step)
-- from c.legs; returns the shift kept and its pose. Shared by rigidReceive and its let-go (rigidLetGo).
local function capRoot(
	pose: Pose,
	shift: Vector3,
	body: Pose,
	legs: RigidLegs,
	prevShift: Vector3,
	maxMove: number,
	c: RigidCarry
): (Vector3, Pose)
	-- A-217 item 3 (b): the final Root offset (the layered pose's + the shift + the legs' re-pin drop) moves <= maxMove
	-- from last frame's; the shift is taken back toward the one that cancels the layered pose's own move (bisection on
	-- the fraction kept) until it does. With no carried Root: from the layered pose + prevShift.
	local cap = math.max(maxMove, 0)
	local prevRoot = c.root or (rootY(pose) + prevShift)
	-- A-219 (2): and the legs' step from last frame's drawn legs <= max(legBar, the layered pose's own step)
	local legsPrev, legBar = c.legs, c.legBar
	local legCap = math.huge
	if legsPrev and legBar and legBar == legBar then
		local own = if c.layered then ReceiveContact.legStep(c.layered, pose) else 0
		legCap = math.max(legBar, own) + 1e-6
	end
	local withLegs = legCap < math.huge
	local function over(b: Pose): number
		local o = (rootY(b) - prevRoot).Magnitude - cap
		if withLegs then
			o = math.max(o, ReceiveContact.legStep(legsPrev :: Pose, b) - legCap)
		end
		return o
	end
	if over(body) > 1e-9 then
		-- the anchor: the shift that keeps last frame's Root (A-220: with a carried Root the legs' re-pin drop is
		-- counted, anchorShift; without one, prevShift itself)
		local hold, b0
		if c.root then
			hold, b0 = anchorShift(pose, prevRoot, legs)
		else
			hold = prevRoot - rootY(pose)
			b0 = ArmReach.hipsShifted(pose, hold, legs)
		end
		local function at(f: number): (Vector3, Pose)
			if f <= 0 then
				return hold, b0
			end
			local sh = hold + (shift - hold) * f
			return sh, ArmReach.hipsShifted(pose, sh, legs)
		end
		local s0 = hold
		if withLegs and over(b0) > 1e-9 then
			-- the anchor itself turns a leg past the cap (the layered legs and the kept Root disagree): the Root cap
			-- alone picks the shift, and capLegs below holds the legs
			withLegs = false
			rigidStats.anchor += 1
		end
		if over(b0) <= 1e-9 then
			local lo, hi = 0, 1
			for _ = 1, RIGID_SEARCH + 2 do
				local m = (lo + hi) / 2
				local _, bm = at(m)
				if over(bm) <= 1e-9 then
					lo = m
				else
					hi = m
				end
			end
			shift, body = at(lo)
		else
			shift, body = s0, b0
		end
	end
	if legCap < math.huge and ReceiveContact.legStep(legsPrev :: Pose, body) > legCap then
		-- A-219 (2), the last guard: each leg lags toward its re-pinned angles (one fraction per leg; the Root and the
		-- torso stay, so the platform solve below is unchanged)
		body = ReceiveContact.capLegs(body, legsPrev, legCap - 1e-6)
		rigidStats.guard += 1
	end
	return shift, body
end
function ArmReach.rigidReceive(
	rootCF: CFrame,
	pose: Pose,
	target: Vector3,
	rig: ArmRig,
	proximal: number,
	caps: HipCaps,
	legs: RigidLegs,
	w: number,
	prevShift: Vector3?,
	maxMove: number?,
	carry: RigidCarry?
): (Pose, { [Side]: { number } }, RigidInfo)
	w = math.clamp(if w == w then w else 0, 0, 1)
	local torso0 = ArmReach.torsoFrame(rootCF, pose, rig)
	local want = ArmReach.hipsForRigidPlatform(torso0, pose, target, rig, proximal, rootCF, caps)
	-- planted feet: a hip shift the legs can't stand under drops the Root (pinFeet), which lowers the platform; the
	-- shift kept is the fraction k of `want` with the least miss once that drop is counted, its total drop (the shift's
	-- own + the legs') inside caps.down (golden-section on k; the miss along k is one dip in practice, and k = 1 / 0
	-- are tried first)
	local y0 = ((pose.Root or EMPTY).offset or Vector3.zero).Y
	local feet0 = PoseMath.anklePoints(pose, legs.hipHalfWidth, legs.thigh, legs.shin)
	local function missAt(k: number): number
		local sh = want * k
		local b = ArmReach.hipsShifted(pose, sh, legs)
		local down = y0 - ((b.Root or EMPTY).offset or Vector3.zero).Y
		if down > math.max(caps.down, 0) + 1e-4 and k > 0 then
			return math.huge
		end
		if k > 0 then
			-- a shift the legs can't land both ankles under (legIK's limits) would move a planted foot: not allowed
			local feet = PoseMath.anklePoints(b, legs.hipHalfWidth, legs.thigh, legs.shin)
			for _, side in BOTH do
				if ((feet :: any)[side] - (feet0 :: any)[side]).Magnitude > RIGID_FOOT then
					return math.huge
				end
			end
		end
		local _, m =
			ArmReach.solveRigidPlatform(ArmReach.torsoFrame(rootCF, b, rig), b, target, rig, proximal)
		return m
	end
	-- A-217 item 3 (a): k is carried frame to frame, |dk| <= kMove / (|want| x max(w, 1e-3)) (the search runs inside that
	-- window), so a small input change can't flip the hips between two solutions of the walled miss. A-229 (Q-177 (3)):
	-- the cap is on the applied shift (want x k x w), not on k: by |want| alone, on the first low-w frames k could slide
	-- between basins in a few frames and then climb only kMove / |want| a frame once w reached 1 (144 fps, left-high)
	local kLo, kHi = 0, 1
	local c: RigidCarry = carry or {} :: RigidCarry
	local prevK, kMove = c.k, c.kMove
	if prevK and kMove and prevK == prevK and want.Magnitude > 1e-6 then
		local per = if kCapOnK then want.Magnitude else want.Magnitude * math.max(w, 1e-3)
		local dk = math.max(kMove, 0) / per
		kLo, kHi = math.clamp(prevK - dk, 0, 1), math.clamp(prevK + dk, 0, 1)
	end
	local k = kHi
	if want.Magnitude > 1e-6 then
		local mHi = missAt(kHi)
		if mHi > 1e-3 and kHi - kLo > 1e-9 then
			local mLo = missAt(kLo)
			local lo, hi = kLo, kHi
			local g = (math.sqrt(5) - 1) / 2
			local a, b = hi - g * (hi - lo), lo + g * (hi - lo)
			local ma, mb = missAt(a), missAt(b)
			for _ = 1, RIGID_SEARCH do
				if ma <= mb then
					hi, b, mb = b, a, ma
					a = hi - g * (hi - lo)
					ma = missAt(a)
				else
					lo, a, ma = a, b, mb
					b = lo + g * (hi - lo)
					mb = missAt(b)
				end
			end
			local best, mBest = kHi, mHi
			for _, cand in { { kLo, mLo }, { a, ma }, { b, mb } } do
				if cand[2] < mBest - 1e-6 then
					best, mBest = cand[1], cand[2]
				end
			end
			-- the whole window walled (every k moves a planted foot / drops too far): the low end, toward no shift
			k = if mBest == math.huge then kLo else best
		end
	else
		k = prevK or 1
	end
	local shift = want * (k * w)
	local body = ArmReach.hipsShifted(pose, shift, legs)
	if prevShift and maxMove then
		shift, body = capRoot(pose, shift, body, legs, prevShift, maxMove, c)
	end
	local torso1 = ArmReach.torsoFrame(rootCF, body, rig)
	local solved, miss, step, _, skew = ArmReach.solveRigidPlatform(torso1, body, target, rig, proximal, true)
	return body, solved, { shift = shift, miss = miss, step = step, skew = skew, k = k, root = rootY(body) }
end

-- A-220: the rigid hips' let-go (a frame with no rigid solve: the weight gone, the contact cleared, a hold change): the
-- shift goes from the anchor (anchorShift: the one whose drawn Root is last frame's, carry.root; nil: the pose +
-- prevShift) toward none by the largest fraction this frame (bisection) that keeps the final Root offset (the shift +
-- the legs' re-pin drop) within maxMove of last frame's (never worse than the anchor's own miss) and
-- the legs within max(legBar, the layered pose's own step) of carry.legs, as rigidReceive's caps (when keeping the shift
-- itself already turns a leg past it, the Root alone; capLegs then holds the legs). No fraction fits: the anchor eased
-- by maxMove instead (counted: letGo). Returns the pose, the shift kept and the final Root offset.
function ArmReach.rigidLetGo(
	pose: Pose,
	prevShift: Vector3,
	legs: RigidLegs,
	maxMove: number,
	carry: RigidCarry?
): (Pose, Vector3, Vector3)
	local cap = if maxMove == maxMove then math.max(maxMove, 0) else 0
	local c: RigidCarry = carry or {} :: RigidCarry
	local prevRoot = c.root or (rootY(pose) + prevShift)
	local legsPrev, legBar = c.legs, c.legBar
	local legCap = math.huge
	if legsPrev and legBar and legBar == legBar then
		local own = if c.layered then ReceiveContact.legStep(c.layered, pose) else 0
		legCap = math.max(legBar, own) + 1e-6
	end
	local withLegs = legCap < math.huge
	local function over(b: Pose): number
		local o = (rootY(b) - prevRoot).Magnitude - cap
		if withLegs then
			o = math.max(o, ReceiveContact.legStep(legsPrev :: Pose, b) - legCap)
		end
		return o
	end
	local shift, body = Vector3.zero, pose
	if over(body) > 1e-9 then
		-- from the anchor (the shift that keeps last frame's Root, the drop counted) toward none
		local s0, b0
		if c.root then
			s0, b0 = anchorShift(pose, prevRoot, legs)
		else
			s0 = prevShift
			b0 = ArmReach.hipsShifted(pose, s0, legs)
		end
		local function at(f: number): (Vector3, Pose)
			if f <= 0 then
				return s0, b0
			end
			local sh = s0 * (1 - f)
			return sh, ArmReach.hipsShifted(pose, sh, legs)
		end
		if withLegs and over(b0) > 1e-9 then
			withLegs = false
			rigidStats.anchor += 1
		end
		-- the anchor's own miss (a leg at its reach) is not this frame's move: never worse than it
		local slack = math.max(over(b0), 0)
		local lo, hi = 0, 1
		local keptS, keptB = s0, b0
		for _ = 1, RIGID_SEARCH + 2 do
			local m = (lo + hi) / 2
			local sm, bm = at(m)
			if over(bm) <= slack + 1e-9 then
				lo, keptS, keptB = m, sm, bm
			else
				hi = m
			end
		end
		shift, body = keptS, keptB
		if not (lo > 0) then
			shift = ReceiveContact.rateLimit(s0, Vector3.zero, cap, 1)
			body = ArmReach.hipsShifted(pose, shift, legs)
			rigidStats.letGo += 1
		end
	end
	if legCap < math.huge and ReceiveContact.legStep(legsPrev :: Pose, body) > legCap then
		body = ReceiveContact.capLegs(body, legsPrev, legCap - 1e-6)
		rigidStats.guard += 1
	end
	return body, shift, rootY(body)
end

-- A-229 mutant (tests only; false in play): `kCapOnK` = the old k cap, |dk| <= kMove / |want| (w not in it).
function ArmReach._mutateForTests(name: string, on: boolean)
	assert(name == "kCapOnK", `no mutant {name}`)
	kCapOnK = on
end
-- R-223 test readout: the running counts of rigidReceive's leg-rate fallbacks (monotonic; diff around a call).
function ArmReach._rigidStatsForTests(): { anchor: number, guard: number, letGo: number }
	return table.clone(rigidStats)
end

-- Test readout: the Levenberg-Marquardt steps the last ArmReach.solve took.
function ArmReach._iterationsForTests(): number
	return lastIterations
end

return table.freeze(ArmReach)
