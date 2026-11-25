--!strict
-- PoseMetrics (T-046): world-space body measures from R15 part CFrames, the way docs/ANIMATION_RESEARCH.md §0 / §1–6 /
-- §10–11 state its targets. Pure (CFrame / Vector3 maths only), so it loads in Lune; the Studio harness feeds it the
-- live parts of a character and prints measured vs target.
--
-- Input: a Rig = part name -> { cf, size } (HumanoidRootPart, UpperTorso, LowerTorso, Head, Left/Right UpperArm,
-- LowerArm, UpperLeg, LowerLeg, Foot). Missing parts give nil measures. Limb parts point along their own +Y from the
-- distal end to the proximal joint (R15 rest pose: arms and legs hang down), so a segment's proximal -> distal
-- direction is -UpVector. The facing plane is the HumanoidRootPart's (it stays upright: the Root joint tilts the
-- body below it, e.g. in the dive), falling back to LowerTorso.
--
-- Measures (degrees, studs):
--   trunk       UpperTorso up vs vertical in the facing (sagittal) plane, + = leaning forward
--   trunkYaw    UpperTorso facing vs LowerTorso around the hips' up axis, + = turned to the character's left
--               (same sign as Waist yaw; the doc's spike "trunk yaw, away = +" is -trunkYaw for a right-hander)
--   headPitch   Head facing elevation in the world, + = up; neckPitch = Head facing vs UpperTorso, + = up
--   per side (Left / Right):
--     upperArm  angle from hanging straight down (0) to straight up (180); negative when the arm is behind the body
--               and below horizontal (jump dip "-50 behind")
--     upperArmSagittal  the arm projected on the facing plane, + = forward (0 down, 90 forward, 180 up, -90 back;
--               range -135 .. 225, so an arm over and behind the head reads > 180)
--     abduction angle of the upper arm out of the sagittal plane, + = outward ("elbows out")
--     elbow     elbow included angle (180 = straight)
--     thigh     thigh vs vertical in the facing plane, + = knee ahead of the hip
--     knee      knee included angle (180 = straight)
--     footPitch foot facing elevation in the world, + = toes up (grounded feet level = 0)
--     toeOut    foot facing vs body facing around world up, + = toes outward
--     kneeOverToe  sideways offset of the knee from the foot centre (studs, + = outward); the knee tracks over the
--               foot when |kneeOverToe| <= footHalfWidth
--   stanceWidth  sideways distance between the foot centres (studs)

local PoseMetrics = {}

export type Part = { cf: CFrame, size: Vector3 }
export type Rig = { [string]: Part }

export type SideMetrics = {
	upperArm: number?,
	upperArmSagittal: number?,
	abduction: number?,
	elbow: number?,
	thigh: number?,
	knee: number?,
	footPitch: number?,
	toeOut: number?,
	kneeOverToe: number?,
	footHalfWidth: number?,
}

export type Metrics = {
	trunk: number?,
	trunkYaw: number?,
	headPitch: number?,
	neckPitch: number?,
	stanceWidth: number?,
	Left: SideMetrics,
	Right: SideMetrics,
}

local UP = Vector3.new(0, 1, 0)
-- An arm swung back to horizontal (jump dip) reads -90, not +90, despite float32 noise around 90.
local HORIZONTAL_SLACK = 0.5

local function deg(rad: number): number
	return math.deg(rad)
end

-- Unsigned angle between two vectors (degrees).
function PoseMetrics.angleBetween(a: Vector3, b: Vector3): number
	local m = a.Magnitude * b.Magnitude
	if m < 1e-9 then
		return 0
	end
	return deg(math.acos(math.clamp(a:Dot(b) / m, -1, 1)))
end

-- Facing frame of the body: horizontal forward and right unit vectors.
function PoseMetrics.facing(rig: Rig): (Vector3?, Vector3?)
	local base = rig.HumanoidRootPart or rig.LowerTorso
	if not base then
		return nil
	end
	local look = base.cf.LookVector
	local flat = Vector3.new(look.X, 0, look.Z)
	if flat.Magnitude < 1e-6 then
		-- Facing straight up/down: use the right vector instead.
		local right = base.cf.RightVector
		local r = Vector3.new(right.X, 0, right.Z).Unit
		return UP:Cross(r), r
	end
	local fwd = flat.Unit
	return fwd, fwd:Cross(UP)
end

-- Segment direction proximal -> distal (limb parts point along +Y towards the proximal joint).
local function segment(part: Part?): Vector3?
	return if part then -part.cf.UpVector else nil
end

-- Angle of a downward-hanging segment from vertical in the sagittal plane, + = forward.
local function sagittalFromDown(d: Vector3, fwd: Vector3): number
	return deg(math.atan2(d:Dot(fwd), -d:Dot(UP)))
end

local function side(rig: Rig, name: string, fwd: Vector3, right: Vector3): SideMetrics
	local out = if name == "Left" then -right else right
	local m: SideMetrics = {}

	local upperArm = segment(rig[name .. "UpperArm"])
	local lowerArm = segment(rig[name .. "LowerArm"])
	if upperArm then
		local elevation = PoseMetrics.angleBetween(upperArm, -UP)
		m.upperArm = if upperArm:Dot(fwd) < 0 and elevation <= 90 + HORIZONTAL_SLACK
			then -elevation
			else elevation
		local s = sagittalFromDown(upperArm, fwd)
		m.upperArmSagittal = if s < -135 then s + 360 else s
		m.abduction = deg(math.asin(math.clamp(upperArm:Dot(out), -1, 1)))
		if lowerArm then
			m.elbow = 180 - PoseMetrics.angleBetween(upperArm, lowerArm)
		end
	end

	local upperLegPart = rig[name .. "UpperLeg"]
	local thigh = segment(upperLegPart)
	local shin = segment(rig[name .. "LowerLeg"])
	if thigh then
		m.thigh = sagittalFromDown(thigh, fwd)
		if shin then
			m.knee = 180 - PoseMetrics.angleBetween(thigh, shin)
		end
	end

	local foot = rig[name .. "Foot"]
	if foot then
		local look = foot.cf.LookVector
		m.footPitch = deg(math.asin(math.clamp(look.Y, -1, 1)))
		local flat = Vector3.new(look.X, 0, look.Z)
		if flat.Magnitude > 1e-6 then
			local f = flat.Unit
			-- Signed angle from body facing to foot facing, + = towards `out`.
			m.toeOut = deg(math.atan2(f:Dot(out), f:Dot(fwd)))
		end
		m.footHalfWidth = foot.size.X / 2
		if upperLegPart then
			local knee = upperLegPart.cf * Vector3.new(0, -upperLegPart.size.Y / 2, 0)
			m.kneeOverToe = (knee - foot.cf.Position):Dot(out)
		end
	end
	return m
end

function PoseMetrics.measure(rig: Rig): Metrics
	local metrics: Metrics = { Left = {}, Right = {} }
	local fwd, right = PoseMetrics.facing(rig)
	if not fwd or not right then
		return metrics
	end

	local upper = rig.UpperTorso
	local lower = rig.LowerTorso
	if upper then
		local u = upper.cf.UpVector
		metrics.trunk = deg(math.atan2(u:Dot(fwd), u:Dot(UP)))
		if lower then
			local v = lower.cf:VectorToObjectSpace(upper.cf.LookVector)
			metrics.trunkYaw = deg(math.atan2(-v.X, -v.Z))
		end
	end

	local head = rig.Head
	if head then
		local look = head.cf.LookVector
		metrics.headPitch = deg(math.asin(math.clamp(look.Y, -1, 1)))
		if upper then
			local v = upper.cf:VectorToObjectSpace(look)
			metrics.neckPitch = deg(math.atan2(v.Y, -v.Z))
		end
	end

	metrics.Left = side(rig, "Left", fwd, right)
	metrics.Right = side(rig, "Right", fwd, right)

	local lf, rf = rig.LeftFoot, rig.RightFoot
	if lf and rf then
		metrics.stanceWidth = math.abs((rf.cf.Position - lf.cf.Position):Dot(right))
	end
	return metrics
end

-- R-018 §3 "bow" checks for one arm, in the UpperTorso frame (studs; up = torso up, out = towards that arm's side,
-- back = opposite the chest's facing):
--   elbowUp / elbowOut / elbowBack   elbow joint - shoulder joint
--   handOut / handUp / handBack      hand - head centre (handOut < 0 = the hand crossed the head's centre line)
--   forearm      forearm (elbow -> hand) from torso-vertical, degrees (0 = pointing straight up)
--   forearmBack / forearmOut         the forearm's back / outward components (studs; + = its top end tilts back / out)
-- `joints` (optional) gives exact world positions "<Side>Shoulder" / "<Side>Elbow" (the rig attachments). Without it the
-- standard R15 rig proportions are used: shoulder at the torso's top corner (x = +-half width, y = 0.352 x height),
-- elbow 0.286 x the upper arm's length below its centre; the hand is the Hand part (else 0.476 x the forearm's length
-- below its centre).
export type Bow = {
	elbowUp: number,
	elbowOut: number,
	elbowBack: number,
	handOut: number,
	handUp: number,
	handBack: number,
	forearm: number,
	forearmBack: number,
	forearmOut: number,
}

function PoseMetrics.bow(rig: Rig, sideName: string, joints: { [string]: Vector3 }?): Bow?
	local torso, head = rig.UpperTorso, rig.Head
	local upperArm, lowerArm = rig[sideName .. "UpperArm"], rig[sideName .. "LowerArm"]
	if not torso or not head or not upperArm or not lowerArm then
		return nil
	end
	local sign = if sideName == "Left" then -1 else 1
	local shoulder = (joints and joints[sideName .. "Shoulder"])
		or torso.cf * Vector3.new(sign * torso.size.X / 2, 0.352 * torso.size.Y, 0)
	local elbow = (joints and joints[sideName .. "Elbow"])
		or upperArm.cf * Vector3.new(0, -0.286 * upperArm.size.Y, 0)
	local handPart = rig[sideName .. "Hand"]
	local hand = if handPart
		then handPart.cf.Position
		else lowerArm.cf * Vector3.new(0, -0.476 * lowerArm.size.Y, 0)
	local up, out, back = torso.cf.UpVector, torso.cf.RightVector * sign, -torso.cf.LookVector
	local e = elbow - shoulder
	local h = hand - head.cf.Position
	local f = hand - elbow
	return {
		elbowUp = e:Dot(up),
		elbowOut = e:Dot(out),
		elbowBack = e:Dot(back),
		handOut = h:Dot(out),
		handUp = h:Dot(up),
		handBack = h:Dot(back),
		forearm = PoseMetrics.angleBetween(f, up),
		forearmBack = f:Dot(back),
		forearmOut = f:Dot(out),
	}
end

-- §3 bow limits for the cocked hitting arm (ANIMATION_RESEARCH §3). Returns the names of the failed checks (empty = fits).
function PoseMetrics.bowFails(b: Bow): { string }
	local fails = {}
	local function check(ok: boolean, label: string)
		if not ok then
			table.insert(fails, label)
		end
	end
	check(b.elbowUp >= 0.2 and b.elbowUp <= 0.6, "elbowUp")
	check(b.elbowOut >= 0.6, "elbowOut")
	check(b.elbowBack >= 0.3 and b.elbowBack <= 0.7, "elbowBack")
	check(b.forearm <= 30, "forearm")
	check(b.forearmBack >= 0, "forearmBack")
	check(b.handOut >= 0.6, "handOut")
	check(math.abs(b.handUp) <= 0.5, "handUp")
	check(b.handBack > 0, "handBack")
	return fails
end

-- T-055 §6 Recharge "hands on the knees", one side, from the hand and thigh parts (studs):
--   above   hand centre - knee joint along the thigh's axis (towards the hip; + = above the knee)
--   gap     distance from the hand centre to the thigh part's box, minus the hand's half thickness (its smallest size / 2):
--           the palm-to-thigh-surface gap (0 = touching, < 0 = the hand sinks into the thigh by that much)
--   front   the hand centre is over the thigh's front (anterior, -Z / LookVector) face: in front of it and within the
--           face's width and length (a hand beside the thigh, touching its side, is not "on the front")
-- `joints` (optional) gives the exact "<Side>Knee" world position (the rig attachment); without it the knee is the bottom
-- centre of the UpperLeg part.
export type HandOnThigh = { above: number, gap: number, front: boolean }

function PoseMetrics.handOnThigh(rig: Rig, sideName: string, joints: { [string]: Vector3 }?): HandOnThigh?
	local thigh, hand = rig[sideName .. "UpperLeg"], rig[sideName .. "Hand"]
	if not thigh or not hand then
		return nil
	end
	local knee = (joints and joints[sideName .. "Knee"]) or thigh.cf * Vector3.new(0, -thigh.size.Y / 2, 0)
	local centre = hand.cf.Position
	local l = thigh.cf:PointToObjectSpace(centre)
	local h = thigh.size / 2
	local q = Vector3.new(math.abs(l.X) - h.X, math.abs(l.Y) - h.Y, math.abs(l.Z) - h.Z)
	local outside = Vector3.new(math.max(q.X, 0), math.max(q.Y, 0), math.max(q.Z, 0)).Magnitude
	local inside = math.min(math.max(q.X, q.Y, q.Z), 0)
	local half = math.min(hand.size.X, hand.size.Y, hand.size.Z) / 2
	return {
		above = (centre - knee):Dot(thigh.cf.UpVector),
		gap = outside + inside - half,
		front = l.Z < -h.Z and math.abs(l.X) <= h.X and math.abs(l.Y) <= h.Y,
	}
end

-- T-055 §6 Recharge limits (ANIMATION_RESEARCH §6 / TASKS T-055): per hand 0.1-0.5 above the knee, on the front of the
-- thigh, gap <= 0.1 and no sinking deeper than 0.05; face 50-70 below horizontal; trunk 45-55; elbows 155-175 and knees
-- 145-160 included. Returns the failed check names ("R.gap", "faceDown", ...; empty = fits). Missing measures fail.
function PoseMetrics.rechargeFails(m: Metrics, hands: { [string]: HandOnThigh? }): { string }
	local fails = {}
	local function within(v: number?, lo: number, hi: number, label: string)
		if v == nil or v < lo or v > hi then
			table.insert(fails, label)
		end
	end
	within(m.trunk, 45, 55, "trunk")
	within(if m.headPitch then -m.headPitch else nil, 50, 70, "faceDown")
	for _, sideName in { "Left", "Right" } do
		local tag = string.sub(sideName, 1, 1) .. "."
		local sm = m[sideName] :: SideMetrics
		within(sm.elbow, 155, 175, tag .. "elbow")
		within(sm.knee, 145, 160, tag .. "knee")
		local hand = hands[sideName]
		within(hand and hand.above, 0.1, 0.5, tag .. "above")
		within(hand and hand.gap, -0.05, 0.1, tag .. "gap")
		if not (hand and hand.front) then
			table.insert(fails, tag .. "front")
		end
	end
	return fails
end

-- Measured vs target: returns the signed difference (measured - target), or nil if either is missing.
function PoseMetrics.delta(measured: number?, target: number?): number?
	if measured == nil or target == nil then
		return nil
	end
	return measured - target
end

-- §7: a row fits when |delta| <= tolerance (missing measures don't fit).
function PoseMetrics.fits(measured: number?, target: number, tolerance: number): boolean
	local d = PoseMetrics.delta(measured, target)
	return d ~= nil and math.abs(d) <= tolerance
end

-- §9 kinetic-chain check. `series` maps a segment name to its angle (degrees) sampled every `dt` seconds;
-- returns the segment names ordered by the time of their peak angular speed (ties keep `names` order) and the
-- peak times. Segments with fewer than 2 samples are skipped.
function PoseMetrics.peakOrder(
	names: { string },
	series: { [string]: { number } },
	dt: number
): ({ string }, { [string]: number })
	local peakAt: { [string]: number } = {}
	local order: { string } = {}
	for _, name in names do
		local s = series[name]
		if s and #s >= 2 then
			local best, bestI = -1, 1
			for i = 2, #s do
				local speed = math.abs(s[i] - s[i - 1]) / dt
				if speed > best then
					best, bestI = speed, i
				end
			end
			-- The speed between samples i-1 and i belongs to the midpoint of that step.
			peakAt[name] = (bestI - 1.5) * dt
			table.insert(order, name)
		end
	end
	local rank: { [string]: number } = {}
	for i, name in names do
		rank[name] = i
	end
	table.sort(order, function(a, b)
		if peakAt[a] ~= peakAt[b] then
			return peakAt[a] < peakAt[b]
		end
		return rank[a] < rank[b]
	end)
	return order, peakAt
end

-- True when `order` lists `expected` in that relative order (other names may be interleaved).
function PoseMetrics.inOrder(order: { string }, expected: { string }): boolean
	local pos: { [string]: number } = {}
	for i, name in order do
		pos[name] = i
	end
	local last = 0
	for _, name in expected do
		local p = pos[name]
		if p == nil or p < last then
			return false
		end
		last = p
	end
	return true
end

return PoseMetrics
