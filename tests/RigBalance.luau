--!strict
-- Test helper (not a spec), T-110 part A: centre-of-mass balance on grounded poses.
--   * Segment masses: de Leva 1996 (J Biomech 29:1223), the adjusted Zatsiorsky values (male), as fractions of body
--     mass. UpperTorso = de Leva's upper + middle trunk. Segment CoM = the part's geometric centre (RigFK); R15 parts are
--     close to segment-length boxes, a stated simplification.
--   * Support polygon: the convex hull, in the floor plane (X, Z), of the bottom-face corners of every Foot part that are
--     within CONTACT_EPS of the floor.
--   * Floor: FK Y 0 (the rig hangs from the HumanoidRootPart at HipHeight, as the Humanoid holds it), and a corner
--     below it is sunk, which still carries weight. T-110's planted soles sat -0.22 .. +0.13 off Y 0 (Landing sank until T-181,
--     ReceiveEnd floats); a rig that floats above Y 0 rests on its lowest sole instead. The offset is reported per row
--     (`soleY`), never silently absorbed: a frame whose lowest sole is more than FLOOR_TOL above Y 0 is airborne and
--     skipped with that reason (the dive's prone frames, the take-off's last ones).
--   * Check: the weighted CoM, projected straight down, must be inside the polygon. Signed margin = distance to the
--     nearest edge (+ inside, - outside); a frame fails when margin < -TOLERANCE.
-- Needs the Roblox datatypes as globals (tests/run injects them).

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local ReceiveRecoil = require("../src/shared/ReceiveRecoil")
local RigFK = require("./RigFK")

local RigBalance = {}

RigBalance.CONTACT_EPS = 0.05 -- studs: a sole corner this close to the floor carries weight
RigBalance.FLOOR_TOL = 0.25 -- studs: a grounded pose's lowest sole may sit this far off FK Y 0 (T-110: -0.22 .. +0.13; T-181 lifted Landing to -0.03)
RigBalance.TOLERANCE = 0.02 -- studs: numeric tolerance of the margin
RigBalance.FPS = 60
RigBalance.RIG = "T062" :: RigFK.RigName -- the rig players spawn with

-- de Leva 1996, adjusted Zatsiorsky, male; per side for the limbs.
RigBalance.MASSES = table.freeze({
	Head = 0.0694,
	UpperTorso = 0.3229,
	LowerTorso = 0.1117,
	UpperArm = 0.0271,
	LowerArm = 0.0162,
	Hand = 0.0061,
	UpperLeg = 0.1416,
	LowerLeg = 0.0433,
	Foot = 0.0137,
})

export type Masses = { [string]: number }

local PAIRED =
	{ UpperArm = true, LowerArm = true, Hand = true, UpperLeg = true, LowerLeg = true, Foot = true }

-- Sum over the whole body (paired segments count twice).
function RigBalance.totalMass(masses: Masses): number
	local total = 0
	for name, m in masses do
		total += if PAIRED[name] then 2 * m else m
	end
	return total
end

local function segmentOf(partName: string): string
	return (string.gsub(string.gsub(partName, "^Left", ""), "^Right", ""))
end

-- Weighted CoM of the rig (the HumanoidRootPart carries no mass). Divides by the summed weight, so a table that
-- doesn't sum to 1 still gives a mean (the total row catches the table itself).
function RigBalance.com(rig: PoseMetrics.Rig, masses: Masses?): Vector3
	local table_ = masses or RigBalance.MASSES
	local sum, total = Vector3.zero, 0
	for name, part in rig do
		local m = table_[segmentOf(name)]
		if m and name ~= "HumanoidRootPart" then
			sum += part.cf.Position * m
			total += m
		end
	end
	return sum / total
end

-- The four bottom-face corners of a part (its local -Y face).
function RigBalance.soleCorners(part: PoseMetrics.Part): { Vector3 }
	local h = part.size / 2
	local out = {}
	for _, x in { -1, 1 } do
		for _, z in { -1, 1 } do
			table.insert(out, part.cf * Vector3.new(x * h.X, -h.Y, z * h.Z))
		end
	end
	return out
end

-- Lowest sole corner Y over both feet.
function RigBalance.soleY(rig: PoseMetrics.Rig): number
	local y = math.huge
	for _, foot in { "LeftFoot", "RightFoot" } do
		for _, c in RigBalance.soleCorners(rig[foot]) do
			y = math.min(y, c.Y)
		end
	end
	return y
end

-- T-181 (MOTION_WEIGHT_BALANCE §2's "COM %"): where the CoM falls between the heel edge (0) and the toe edge (100) of
-- both feet's sole corners, along the rig's forward (-Z). Above 50 = weight toward the balls of the feet.
function RigBalance.comPercent(rig: PoseMetrics.Rig): number
	local c = RigBalance.com(rig)
	local front, back = math.huge, -math.huge
	for _, foot in { "LeftFoot", "RightFoot" } do
		for _, p in RigBalance.soleCorners(rig[foot]) do
			front = math.min(front, p.Z)
			back = math.max(back, p.Z)
		end
	end
	return (back - c.Z) / (back - front) * 100
end
-- Andrew's monotone chain on (X, Z); returns the hull counter-clockwise, collinear points dropped.
function RigBalance.hull(points: { Vector2 }): { Vector2 }
	local pts = table.clone(points)
	table.sort(pts, function(a, b)
		return a.X < b.X or (a.X == b.X and a.Y < b.Y)
	end)
	if #pts < 3 then
		return pts
	end
	local function cross(o: Vector2, a: Vector2, b: Vector2): number
		return (a.X - o.X) * (b.Y - o.Y) - (a.Y - o.Y) * (b.X - o.X)
	end
	local lower: { Vector2 } = {}
	for _, p in pts do
		while #lower >= 2 and cross(lower[#lower - 1], lower[#lower], p) <= 1e-9 do
			table.remove(lower)
		end
		table.insert(lower, p)
	end
	local upper: { Vector2 } = {}
	for i = #pts, 1, -1 do
		local p = pts[i]
		while #upper >= 2 and cross(upper[#upper - 1], upper[#upper], p) <= 1e-9 do
			table.remove(upper)
		end
		table.insert(upper, p)
	end
	table.remove(lower)
	table.remove(upper)
	for _, p in upper do
		table.insert(lower, p)
	end
	return lower
end

local function segDist(p: Vector2, a: Vector2, b: Vector2): number
	local ab = b - a
	local len2 = ab:Dot(ab)
	local u = if len2 > 0 then math.clamp((p - a):Dot(ab) / len2, 0, 1) else 0
	return (p - (a + ab * u)).Magnitude
end

-- Signed distance of `p` to the polygon's boundary: + inside, - outside. A degenerate hull (a point or a segment: one
-- edge of one foot down) has no inside, so any point is outside by its distance to it.
function RigBalance.margin(poly: { Vector2 }, p: Vector2): number
	local n = #poly
	if n == 0 then
		return -math.huge
	end
	if n == 1 then
		return -(p - poly[1]).Magnitude
	end
	local d = math.huge
	local inside = n >= 3
	for i = 1, n do
		local a, b = poly[i], poly[i % n + 1]
		d = math.min(d, segDist(p, a, b))
		local e = b - a
		local w = p - a
		if e.X * w.Y - e.Y * w.X < 0 then
			inside = false -- right of a counter-clockwise edge
		end
	end
	return if inside then d else -d
end

export type Frame = {
	margin: number?, -- nil = skipped
	skip: string?, -- why it was skipped
	com: Vector3,
	soleY: number, -- the lowest sole corner, FK Y
	corners: number, -- support corners down
}

-- The floor under a rig: FK Y 0, or its lowest sole when the whole rig floats above Y 0 (it rests on that foot). A
-- corner below Y 0 is sunk into the floor, which still carries weight.
function RigBalance.floorY(soleY: number): number
	return math.max(soleY, 0)
end

-- The support points (X, Z) of a rig: the sole corners within CONTACT_EPS of the floor, and which feet are down.
local function support(rig: PoseMetrics.Rig, soleY: number): ({ Vector2 }, { [string]: boolean })
	local pts: { Vector2 } = {}
	local down: { [string]: boolean } = {}
	local floor = RigBalance.floorY(soleY)
	for _, foot in { "LeftFoot", "RightFoot" } do
		for _, c in RigBalance.soleCorners(rig[foot]) do
			if c.Y - floor <= RigBalance.CONTACT_EPS then
				table.insert(pts, Vector2.new(c.X, c.Z))
				down[foot] = true
			end
		end
	end
	return pts, down
end

-- Balance of one rig (`masses` default MASSES).
function RigBalance.check(rig: PoseMetrics.Rig, masses: Masses?): Frame
	local soleY = RigBalance.soleY(rig)
	local com = RigBalance.com(rig, masses)
	if soleY > RigBalance.FLOOR_TOL then
		return {
			com = com,
			soleY = soleY,
			corners = 0,
			skip = string.format("airborne (lowest sole %.3f)", soleY),
		}
	end
	local pts = support(rig, soleY)
	local m = RigBalance.margin(RigBalance.hull(pts), Vector2.new(com.X, com.Z))
	return { margin = m, com = com, soleY = soleY, corners = #pts }
end

-- Both feet down (a corner of each within CONTACT_EPS of the floor, the rig not airborne).
function RigBalance.bothDown(rig: PoseMetrics.Rig): boolean
	local soleY = RigBalance.soleY(rig)
	if soleY > RigBalance.FLOOR_TOL then
		return false
	end
	local _, down = support(rig, soleY)
	return down.LeftFoot == true and down.RightFoot == true
end

-- Mutation helper: every part except the legs / feet moved by `shift` (the body pushed over the toes, feet planted).
function RigBalance.shiftUpper(rig: PoseMetrics.Rig, shift: Vector3): PoseMetrics.Rig
	local out: PoseMetrics.Rig = {}
	for name, part in rig do
		local seg = segmentOf(name)
		local leg = seg == "UpperLeg" or seg == "LowerLeg" or seg == "Foot"
		out[name] = if leg then part else { cf = part.cf + shift, size = part.size }
	end
	return out
end

---------------------------------------------------------------------------------------------------------------------
-- Timelines: pose(t) for every pose / phase the check covers, sampled like BodyAnimator writes them.

local POSES: { [string]: PoseMath.Pose } = {}
for name, def in Config.Anim.Poses do
	POSES[name] = PoseMath.expand(def)
end
RigBalance.POSES = POSES
local SHOTS = Config.Anim.OneShots

-- A one-shot from Config at full weight, like BodyAnimator.sampleOneShot: "@from" / "@hold" = the given poses, then
-- the feet as BodyAnimator writes a grounded shot (FootPlant true = planted, false = the sheet's ankle pitch kept and
-- the roll levelled; PinFeet = the ankles held where `from` has them, T-181 part 3). T-198 `recoilW` (optional): the
-- ReceiveRecoil layer at that weight, added before the pin as BodyAnimator does (Config's values, Incoming tier speeds).
function RigBalance.recoilParams(): ReceiveRecoil.Params
	local r, inc = Config.Anim.ReceiveRecoil, Config.Feedback.Tiers.Incoming
	return {
		SoftSpeed = inc.SoftSpeed,
		HardSpeed = inc.HardSpeed,
		Peak = r.Peak,
		Recover = r.Recover,
		Shoulders = r.Shoulders,
		Elbows = r.Elbows,
		Trunk = r.Trunk,
		RootBack = r.RootBack,
		RootDown = r.RootDown,
		Knees = r.Knees,
		SlideBack = r.SlideBack,
	}
end

function RigBalance.shotPose(
	name: string,
	from: PoseMath.Pose,
	hold: PoseMath.Pose,
	t: number,
	recoilW: number?,
	slideParams: ReceiveRecoil.Params? -- T-198 part 2: params with a SlideBack (default: Config's)
): PoseMath.Pose
	local def = SHOTS[name]
	local keys: { PoseMath.Key } = {}
	for i, k in def.Keys do
		local pose = if k.pose == "@from" then from elseif k.pose == "@hold" then hold else POSES[k.pose]
		keys[i] = { t = k.t, pose = pose, easing = k.Easing }
	end
	local p = PoseMath.sampleKeys(keys, t, def.Delays, def.Easing, def.Ends, def.Slerp)
	local pin: ((PoseMath.Pose) -> PoseMath.Pose)? = nil
	local params = slideParams or RigBalance.recoilParams()
	if def.PinFeet then
		-- T-181 part 3: as BodyAnimator, a PinFeet shot from a planted `from` keeps its ankles (eased out over "@hold")
		local leg = RigFK.leg()
		local feet = PoseMath.feetPin(from, Config.Anim.FootPin.Reach, leg.hipHalf, leg.thigh, leg.shin)
		local pw = PoseMath.pinWeight(def.Keys, t, def.Easing)
		-- T-198 part 2: as BodyAnimator, the slide moves the Root and the pinned feet back together
		local slide = if recoilW
			then ReceiveRecoil.slide(params, recoilW, t, ReceiveRecoil.contactT(def.Keys), pw)
			else 0
		if slide > 0 then
			feet = ReceiveRecoil.slidFeet(feet, slide)
			p = PoseMath.addRaw(p, ReceiveRecoil.slideRoot(slide))
		end
		-- T-181 part 4 (A-189 item 2): as BodyAnimator, the ease-out releases toward the "@hold" key's ankles
		local release = if def.Keys[#def.Keys].pose == "@hold" then hold else nil
		pin = function(q: PoseMath.Pose): PoseMath.Pose
			return PoseMath.pinFeet(q, feet, pw, release)
		end
	end
	if recoilW and recoilW > 0 then
		-- T-198: as BodyAnimator, the recoil around the pin
		p = ReceiveRecoil.apply(p, params, recoilW, t, ReceiveRecoil.contactT(def.Keys), PoseMath.addRaw, pin)
	elseif pin then
		p = pin(p)
	end
	return PoseMath.footPlant(p, def.FootPlant ~= true)
end

function RigBalance.shotDuration(name: string): number
	local keys = SHOTS[name].Keys
	return keys[#keys].t
end

-- The latest Ends entry of a shot: the end of its reverse chain (Landing: Root / Hips / Waist at 0.13).
function RigBalance.chainEnd(name: string): number
	local e = 0
	for _, v in SHOTS[name].Ends or {} do
		e = math.max(e, v)
	end
	return e
end

local function mirrored(p: PoseMath.Pose, mirror: boolean): PoseMath.Pose
	return if mirror then PoseMath.mirror(p) else p
end

local function planted(name: string, mirror: boolean): PoseMath.Pose
	return PoseMath.footPlant(mirrored(POSES[name], mirror))
end

export type Timeline = {
	name: string,
	duration: number, -- 0 = one static frame
	pose: (t: number, mirror: boolean) -> (PoseMath.Pose, string?), -- pose, kick hip (dive)
}

-- The recharge breath at time t (BodyAnimator.rechargePose with Config's Breath values).
local function rechargeAt(t: number, mirror: boolean): PoseMath.Pose
	local b = Config.Anim.Breath
	local k = PoseMath.breathCurve(t, b.Rate, b.Inhale)
	return PoseMath.footPlant(mirrored(PoseMath.breathPose(POSES.Recharge, k, b), mirror))
end

local function stanceAt(charge: number, mirror: boolean): PoseMath.Pose
	return PoseMath.footPlant(mirrored(PoseMath.add(POSES.Stance, POSES.StanceCharge, charge), mirror))
end

-- Section 4's grounded poses (checked) and the momentum timelines (sampled; frames in the exemption list skip).
function RigBalance.timelines(): { [string]: Timeline }
	local DiveSample = require("./DiveSample") :: any
	local diveTl = { [false] = DiveSample.timeline(false), [true] = DiveSample.timeline(true) }
	local function static(name: string): Timeline
		return {
			name = name,
			duration = 0,
			pose = function(_t: number, mirror: boolean)
				return planted(name, mirror)
			end,
		}
	end
	local function shot(
		label: string,
		name: string,
		from: (boolean) -> PoseMath.Pose,
		hold: (boolean) -> PoseMath.Pose
	)
		return {
			name = label,
			duration = RigBalance.shotDuration(name),
			pose = function(t: number, mirror: boolean)
				return RigBalance.shotPose(name, from(mirror), hold(mirror), t)
			end,
		}
	end
	local function p(name: string): (boolean) -> PoseMath.Pose
		return function(mirror: boolean)
			return planted(name, mirror)
		end
	end
	local function raw(name: string): (boolean) -> PoseMath.Pose
		return function(mirror: boolean)
			return mirrored(POSES[name], mirror)
		end
	end
	local tls: { [string]: Timeline } = {
		Ready = static("Ready"),
		BlockReady = static("BlockReady"),
		SetReady = static("SetReady"),
		ServeHold = static("ServeHold"),
		-- bump stance hold at charge 0 .. 1 (t = the charge)
		Stance = {
			name = "Stance",
			duration = 1,
			pose = function(t: number, mirror: boolean)
				return stanceAt(math.clamp(t, 0, 1), mirror)
			end,
		},
		-- receive from the fully charged stance back into the stance
		Receive = shot("Receive", "Receive", function(m: boolean)
			return stanceAt(1, m)
		end, function(m: boolean)
			return stanceAt(0, m)
		end),
		-- T-198: the same receive of a full spike (ReceiveRecoil weight 1)
		ReceiveHard = {
			name = "ReceiveHard",
			duration = RigBalance.shotDuration("Receive"),
			pose = function(t: number, mirror: boolean)
				return RigBalance.shotPose("Receive", stanceAt(1, mirror), stanceAt(0, mirror), t, 1)
			end,
		},
		Set = shot("Set", "Set", p("SetReady"), p("Ready")),
		BackSet = shot("BackSet", "BackSet", p("SetReady"), p("Ready")),
		-- one full breath
		Recharge = {
			name = "Recharge",
			duration = 1 / Config.Anim.Breath.Rate,
			pose = rechargeAt,
		},
		-- the touchdowns: from the falling hold into Ready (BlockLanding: into BlockReady)
		Landing = shot("Landing", "Landing", raw("FlightFall"), p("Ready")),
		BlockLanding = shot("BlockLanding", "BlockLanding", raw("Block"), p("BlockReady")),
		-- the dive on its own timeline (DiveSample: BodyAnimator's dive lift cancels the HipHeight drop)
		Dive = {
			name = "Dive",
			duration = diveTl[false].finish,
			pose = function(t: number, mirror: boolean)
				return DiveSample.pose(diveTl[mirror], t)
			end,
		},
		-- momentum-only timelines (every frame exempt)
		Takeoff = shot("Takeoff", "Takeoff", p("Dip"), raw("FlightRise")),
		Sprint = {
			name = "Sprint",
			duration = 0,
			pose = function(_t: number, mirror: boolean)
				return PoseMath.footPlant(mirrored(PoseMath.addRaw(POSES.Ready, POSES.Sprint), mirror))
			end,
		},
		RunningTakeoff = {
			name = "RunningTakeoff",
			duration = 0,
			pose = function(_t: number, mirror: boolean)
				return PoseMath.footPlant(mirrored(PoseMath.addRaw(POSES.Dip, POSES.Approach), mirror))
			end,
		},
	}
	return tls
end

-- Section 4: what must balance, as [from, to] windows of each timeline (s; "planted" = from the first frame of the
-- trailing run with both feet down to the end).
export type Window = { timeline: string, from: number | "planted", to: number }
function RigBalance.checked(): { Window }
	local land = RigBalance.chainEnd("Landing")
	local blockLand = RigBalance.chainEnd("BlockLanding")
	return {
		{ timeline = "Ready", from = 0, to = 0 },
		{ timeline = "BlockReady", from = 0, to = 0 },
		{ timeline = "SetReady", from = 0, to = 0 },
		{ timeline = "ServeHold", from = 0, to = 0 },
		{ timeline = "Stance", from = 0, to = 1 },
		{ timeline = "Receive", from = 0, to = RigBalance.shotDuration("Receive") },
		{ timeline = "ReceiveHard", from = 0, to = RigBalance.shotDuration("Receive") }, -- T-198
		{ timeline = "Set", from = 0, to = RigBalance.shotDuration("Set") },
		{ timeline = "BackSet", from = 0, to = RigBalance.shotDuration("BackSet") },
		{ timeline = "Recharge", from = 0, to = 1 / Config.Anim.Breath.Rate },
		{ timeline = "Landing", from = land, to = RigBalance.shotDuration("Landing") },
		{ timeline = "BlockLanding", from = blockLand, to = RigBalance.shotDuration("BlockLanding") },
		{ timeline = "Dive", from = "planted", to = Config.Dive.Duration + Config.Dive.Recovery },
	}
end

-- Section 5: intentional momentum frames. Explicit windows, each with its reason; never a blanket skip.
export type Exemption = { timeline: string, from: number, to: number | "planted", reason: string }
function RigBalance.exemptions(): { Exemption }
	return {
		{
			timeline = "Dive",
			from = 0,
			to = "planted",
			reason = "launch, slide and push-up: the CoM is meant to be ahead of the base, then the hands and knees carry it",
		},
		{
			timeline = "Takeoff",
			from = 0,
			to = RigBalance.shotDuration("Takeoff"),
			reason = "jump take-off push: the legs drive the CoM up and forward off the toes",
		},
		{
			timeline = "Landing",
			from = 0,
			to = RigBalance.chainEnd("Landing"),
			reason = "landing impact before the settle: the knees absorb a falling CoM",
		},
		{
			timeline = "BlockLanding",
			from = 0,
			to = RigBalance.chainEnd("BlockLanding"),
			reason = "block landing impact before the settle",
		},
		{
			timeline = "Sprint",
			from = 0,
			to = 0,
			reason = "the sprint cycle: the body falls forward into each step",
		},
		{
			timeline = "RunningTakeoff",
			from = 0,
			to = 0,
			reason = "running take-off: the approach's horizontal momentum carries the CoM past the plant",
		},
	}
end

-- The dive's trailing both-feet-planted run: the first frame from which every later frame has both feet down, or
-- nil if the last frame isn't planted.
function RigBalance.plantedFrom(tl: Timeline, mirror: boolean): number?
	local n = math.floor(tl.duration * RigBalance.FPS + 1e-9)
	local start: number? = nil
	for f = n, 0, -1 do
		local t = f / RigBalance.FPS
		local pose, kick = tl.pose(t, mirror)
		if not RigBalance.bothDown(RigFK.fk(pose, nil, RigBalance.RIG, kick)) then
			break
		end
		start = t
	end
	return start
end

local function resolve(v: number | "planted", tl: Timeline, mirror: boolean): number
	if v == "planted" then
		return RigBalance.plantedFrom(tl, mirror) or math.huge
	end
	return v :: number
end
RigBalance.resolve = resolve

-- Does exemption `e` cover any frame of checked window `w`? An exemption is [from, to), or the single frame `from`
-- when from == to (a static pose); a checked window is [from, to] closed.
function RigBalance.covers(e: Exemption, w: Window, tl: Timeline, mirror: boolean): boolean
	if e.timeline ~= w.timeline then
		return false
	end
	local eps = 1e-9
	local wFrom, wTo = resolve(w.from, tl, mirror), w.to
	local eFrom, eTo = e.from, resolve(e.to, tl, mirror)
	if math.abs(eTo - eFrom) <= eps then
		return eFrom >= wFrom - eps and eFrom <= wTo + eps
	end
	return eFrom < wTo + eps and eTo > wFrom + eps
end

export type Row = {
	timeline: string,
	mirror: boolean,
	t: number,
	margin: number?,
	skip: string?,
	exempt: string?,
	soleY: number,
}

-- Every 60 fps frame of `window`, both mirror sides. `exemptions` = nil means none (the mutation row).
function RigBalance.run(
	window: Window,
	exemptions: { Exemption }?,
	masses: Masses?,
	shift: Vector3?,
	tls: { [string]: Timeline }?
): { Row }
	local all = tls or RigBalance.timelines()
	local tl = all[window.timeline]
	local rows: { Row } = {}
	for _, mirror in { false, true } do
		local from = resolve(window.from, tl, mirror)
		local to = window.to
		local f0 = math.ceil(from * RigBalance.FPS - 1e-9)
		local f1 = math.floor(to * RigBalance.FPS + 1e-9)
		for f = f0, f1 do
			local t = f / RigBalance.FPS
			local exempt: string? = nil
			for _, e in exemptions or {} do
				if e.timeline == window.timeline then
					local eTo = resolve(e.to, tl, mirror)
					if t >= e.from - 1e-9 and (t < eTo - 1e-9 or (e.from == eTo and t <= eTo + 1e-9)) then
						exempt = e.reason
					end
				end
			end
			local pose, kick = tl.pose(t, mirror)
			local rig = RigFK.fk(pose, nil, RigBalance.RIG, kick)
			if shift then
				rig = RigBalance.shiftUpper(rig, shift)
			end
			local fr = RigBalance.check(rig, masses)
			table.insert(rows, {
				timeline = window.timeline,
				mirror = mirror,
				t = t,
				margin = fr.margin,
				skip = fr.skip,
				exempt = exempt,
				soleY = fr.soleY,
			})
		end
	end
	return rows
end

-- Rows that fail: checked (not exempt, not skipped) with margin < -TOLERANCE.
function RigBalance.failures(rows: { Row }): { Row }
	local out = {}
	for _, r in rows do
		if not r.exempt and r.margin and r.margin < -RigBalance.TOLERANCE then
			table.insert(out, r)
		end
	end
	return out
end

-- Smallest margin over the checked (non-exempt, non-skipped) rows, and its row.
function RigBalance.worst(rows: { Row }): (number, Row?)
	local m, at = math.huge, nil
	for _, r in rows do
		if not r.exempt and r.margin and r.margin < m then
			m, at = r.margin, r
		end
	end
	return m, at
end

return RigBalance
