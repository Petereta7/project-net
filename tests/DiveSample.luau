--!strict
-- Test / tool helper (not a spec), T-066 / T-106: the dive one-shot exactly as BodyAnimator.newDiveShot /
-- sampleOneShot build it (PoseMath.diveKeys -> pose per key, last key = the planted Ready, PoseMath.sampleSpline with
-- Anim.DiveLags), plus the world metrics the T-066 / R-021 / R-024 / T-106 checks read from tests/RigFK.
-- Floor = world Y 0 (RigFK stands the rig on it; the dive's HipHeight drop is cancelled by BodyAnimator's dive lift).
-- Needs the Roblox datatypes as globals.

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local PoseMetrics = require("../src/shared/PoseMetrics")
local RigFK = require("./RigFK")

local DiveSample = {}

DiveSample.TOTAL = 0.35 + 0.8 -- Dive.Duration + Dive.Recovery (Config defaults)

-- The upper-body joints T-066's "no stagnant joint" rule covers.
DiveSample.UPPER = {
	"Root",
	"Waist",
	"Neck",
	"LeftShoulder",
	"RightShoulder",
	"LeftElbow",
	"RightElbow",
	"LeftWrist",
	"RightWrist",
}

export type Timeline = {
	keys: { PoseMath.Key },
	lags: { [string]: number },
	finish: number,
	mirror: boolean, -- left reach (the mirrored sheet)
}

-- Tools may swap key poses (expanded, unmirrored) to try values without editing Config.
DiveSample.overrides = {} :: { [string]: PoseMath.Pose }
-- ... and the timeline numbers (Config is frozen).
DiveSample.phases = nil :: PoseMath.DivePhases?

local function phases(): PoseMath.DivePhases
	return DiveSample.phases or Config.Anim.DivePhases
end

local function pose(name: string, mirror: boolean): PoseMath.Pose
	local p = DiveSample.overrides[name] or PoseMath.expand(Config.Anim.Poses[name])
	return if mirror then PoseMath.mirror(p) else p
end

-- `from` = the output the dive starts from (default the planted Ready).
function DiveSample.timeline(mirror: boolean, from: PoseMath.Pose?, total: number?): Timeline
	local anim = Config.Anim
	local t = total or DiveSample.TOTAL
	local ready = PoseMath.footPlant(pose("Ready", mirror))
	local keys: { PoseMath.Key } = {}
	for i, k in PoseMath.diveKeys(t, phases()) do
		local p = if k.pose == "@from"
			then from or ready
			elseif k.pose == "Ready" then ready
			else pose(k.pose, mirror)
		keys[i] = { t = k.t, pose = p }
	end
	return { keys = keys, lags = anim.DiveLags, finish = keys[#keys].t, mirror = mirror }
end

-- A-068: BodyAnimator clamps the dive to §8 with the kick-hip exception (PoseMath.diveKickHip). Tools / mutation rows
-- may turn the exception off to see the plain clamp.
DiveSample.kickException = true

-- The pose on screen `t` into the dive: the spline, then BodyAnimator's §8 clamp (no cocking; the kick hip from KickRise
-- to the recovery start). Also returns the hip with the exception at `t` (nil = none), for RigFK.fk / DiveSample.fk.
function DiveSample.pose(tl: Timeline, t: number): (PoseMath.Pose, string?)
	local raw = PoseMath.sampleSpline(tl.keys, t, tl.lags)
	local kickHip = if DiveSample.kickException
		then PoseMath.diveKickHip(t, tl.finish, phases(), tl.mirror)
		else nil
	return (PoseMath.clampPose(raw, false, kickHip)), kickHip
end

-- T-066 pass 2: the dive is measured on the rig players spawn with (RigFK T062), not the classic one.
DiveSample.RIG = "T062" :: RigFK.RigName

function DiveSample.fk(p: PoseMath.Pose, kickHip: string?): PoseMetrics.Rig
	return (RigFK.fk(p, nil, DiveSample.RIG, kickHip))
end

-- Lowest world Y of a part's box.
function DiveSample.lowest(part: PoseMetrics.Part): number
	local cf, s = part.cf, part.size / 2
	local m = math.huge
	for _, x in { -1, 1 } do
		for _, y in { -1, 1 } do
			for _, z in { -1, 1 } do
				m = math.min(m, (cf * Vector3.new(x * s.X, y * s.Y, z * s.Z)).Y)
			end
		end
	end
	return m
end

-- Lowest world Y of the part's half toward its local +Y end (`top`) or -Y end.
function DiveSample.lowestEnd(part: PoseMetrics.Part, top: boolean): number
	local cf, s = part.cf, part.size / 2
	local m = math.huge
	for _, x in { -1, 1 } do
		for _, y in (if top then { 0, 1 } else { -1, 0 }) :: { number } do
			for _, z in { -1, 1 } do
				m = math.min(m, (cf * Vector3.new(x * s.X, y * s.Y, z * s.Z)).Y)
			end
		end
	end
	return m
end

-- Closest point of a part's box to a world point.
local function closestOnBox(part: PoseMetrics.Part, q: Vector3): Vector3
	local cf: CFrame = part.cf
	local h = part.size / 2
	local l = cf:PointToObjectSpace(q)
	return cf:PointToWorldSpace(
		Vector3.new(math.clamp(l.X, -h.X, h.X), math.clamp(l.Y, -h.Y, h.Y), math.clamp(l.Z, -h.Z, h.Z))
	)
end

-- Surface gap between the two hand parts (0 when they touch), by alternating projection between the two boxes
-- (converges for convex shapes). Hands side by side in a platform measure ~0.
function DiveSample.handGap(rig: PoseMetrics.Rig): number
	local a, b = rig.RightHand, rig.LeftHand
	local q = (b.cf :: CFrame).Position
	local p = closestOnBox(a, q)
	for _ = 1, 24 do
		q = closestOnBox(b, p)
		p = closestOnBox(a, q)
	end
	return (p - q).Magnitude
end

-- The face's pitch above the horizontal (degrees, + = up), from the head's look vector.
function DiveSample.facePitch(rig: PoseMetrics.Rig): number
	local look = (rig.Head.cf :: CFrame).LookVector
	return math.deg(math.asin(math.clamp(look.Y, -1, 1)))
end

-- Angle (degrees) of the rotation between two joint values, as BodyAnimator writes them (clamped to §8).
function DiveSample.angleBetween(name: string, a: PoseMath.JointPose, b: PoseMath.JointPose): number
	local ca = PoseMath.toCFrame(name, (PoseMath.clampJoint(name, a)))
	local cb = PoseMath.toCFrame(name, (PoseMath.clampJoint(name, b)))
	local rel = ca.Rotation:Inverse() * cb.Rotation
	local _, angle = rel:ToAxisAngle()
	return math.deg(math.abs(angle))
end

export type Report = {
	minSpeed: { [string]: number },
	minSpeedAt: { [string]: number },
	stillRun: { [string]: number }, -- longest run of consecutive frames below STILL_SPEED
	stillRunAt: { [string]: number },
	maxJump: { [string]: number },
	maxJumpAt: { [string]: number },
	minFace: number,
	minFaceAt: number,
	maxWaist: number, -- in the slide window (Land .. recovery start)
	minHand: number,
	minHandAt: number,
	minForearm: number, -- lowest forearm point, whole dive (live forearms went 0.2 into the floor in pass 1's rig)
	minForearmAt: number,
	maxReachHand: number, -- T-106: highest the reach hand's lowest point sits from Contact to the recovery start
	maxReachHandAt: number,
	minAll: number, -- T-106: lowest point of any part, whole dive (nothing through the floor)
	minAllAt: number,
	minAllPart: string,
	-- T-212 part C: the same split in three. `fromLow` / `toLow` = the start / end hold's own lowest point (first / last
	-- frame); `minLift` = the lowest before the Lunge key (the lift out of the start hold); `minSettle` = the lowest in
	-- the last segment (from the DivePush key into the planted Ready); `minAfter` = the lowest between the two.
	fromLow: number,
	toLow: number,
	minLift: number,
	minLiftAt: number,
	minLiftPart: string,
	minSettle: number,
	minSettleAt: number,
	minSettlePart: string,
	minAfter: number,
	minAfterAt: number,
	minAfterPart: string,
	minLegAll: number,
	firstTouch: { [string]: number }, -- part group -> first time within FLOOR_TOUCH of the floor
}

DiveSample.FPS = 60
DiveSample.STILL_SPEED = 5 -- deg/s: a joint slower than this stands still (T-066 allows one such frame at a turnaround)
DiveSample.FLOOR_TOUCH = 0.05

local LEGS = { "LeftUpperLeg", "LeftLowerLeg", "LeftFoot", "RightUpperLeg", "RightLowerLeg", "RightFoot" }
local PARTS = {
	"Head",
	"UpperTorso",
	"LowerTorso",
	"LeftUpperArm",
	"LeftLowerArm",
	"LeftHand",
	"RightUpperArm",
	"RightLowerArm",
	"RightHand",
	"LeftUpperLeg",
	"LeftLowerLeg",
	"LeftFoot",
	"RightUpperLeg",
	"RightLowerLeg",
	"RightFoot",
}

-- Sample the whole dive at FPS and measure everything T-066 / T-106 ask for.
function DiveSample.report(tl: Timeline): Report
	local dt = 1 / DiveSample.FPS
	local ph = phases()
	local slideTo = PoseMath.diveRecoverAt(DiveSample.TOTAL, ph)
	local reachHand = if tl.mirror then "LeftHand" else "RightHand"
	local rep: Report = {
		minSpeed = {},
		minSpeedAt = {},
		stillRun = {},
		stillRunAt = {},
		maxJump = {},
		maxJumpAt = {},
		minFace = math.huge,
		minFaceAt = 0,
		maxWaist = -math.huge,
		minHand = math.huge,
		minHandAt = 0,
		minForearm = math.huge,
		minForearmAt = 0,
		maxReachHand = -math.huge,
		maxReachHandAt = 0,
		minAll = math.huge,
		minAllAt = 0,
		minAllPart = "",
		fromLow = math.huge,
		toLow = math.huge,
		minLift = math.huge,
		minLiftAt = 0,
		minLiftPart = "",
		minSettle = math.huge,
		minSettleAt = 0,
		minSettlePart = "",
		minAfter = math.huge,
		minAfterAt = 0,
		minAfterPart = "",
		minLegAll = math.huge,
		firstTouch = {},
	}
	local prev: PoseMath.Pose? = nil
	local prevSpeed: { [string]: number } = {}
	local run: { [string]: number } = {}
	local n = math.floor(tl.finish / dt + 1e-9)
	local stagnantTo = DiveSample.TOTAL - 0.05
	for i = 0, n do
		local t = i * dt
		local p, kickHip = DiveSample.pose(tl, t)
		local rig = DiveSample.fk(p, kickHip)
		if prev then
			for _, name in DiveSample.UPPER do
				local speed = DiveSample.angleBetween(name, prev[name] or {}, p[name] or {}) / dt
				if t <= stagnantTo + 1e-9 then
					if speed < (rep.minSpeed[name] or math.huge) then
						rep.minSpeed[name], rep.minSpeedAt[name] = speed, t
					end
					run[name] = if speed < DiveSample.STILL_SPEED then (run[name] or 0) + 1 else 0
					if run[name] > (rep.stillRun[name] or 0) then
						rep.stillRun[name], rep.stillRunAt[name] = run[name], t
					end
				end
				local before = prevSpeed[name]
				if before then
					local jump = math.abs(speed - before)
					if jump > (rep.maxJump[name] or -1) then
						rep.maxJump[name], rep.maxJumpAt[name] = jump, t
					end
				end
				prevSpeed[name] = speed
			end
		end
		prev = p
		local face = DiveSample.facePitch(rig)
		if face < rep.minFace then
			rep.minFace, rep.minFaceAt = face, t
		end
		local handLow = math.min(DiveSample.lowest(rig.RightHand), DiveSample.lowest(rig.LeftHand))
		if handLow < rep.minHand then
			rep.minHand, rep.minHandAt = handLow, t
		end
		local armLow = math.min(DiveSample.lowest(rig.RightLowerArm), DiveSample.lowest(rig.LeftLowerArm))
		if armLow < rep.minForearm then
			rep.minForearm, rep.minForearmAt = armLow, t
		end
		for _, name in PARTS do
			local y = DiveSample.lowest(rig[name])
			if y < rep.minAll then
				rep.minAll, rep.minAllAt, rep.minAllPart = y, t, name
			end
			if i == 0 then
				rep.fromLow = math.min(rep.fromLow, y)
			end
			if i == n then
				rep.toLow = math.min(rep.toLow, y)
			end
			if t < ph.Lunge - 1e-9 then
				if y < rep.minLift then
					rep.minLift, rep.minLiftAt, rep.minLiftPart = y, t, name
				end
			elseif t > slideTo + ph.Push + 1e-9 then
				if y < rep.minSettle then
					rep.minSettle, rep.minSettleAt, rep.minSettlePart = y, t, name
				end
			elseif y < rep.minAfter then
				rep.minAfter, rep.minAfterAt, rep.minAfterPart = y, t, name
			end
		end
		local legLow = math.huge
		for _, name in LEGS do
			legLow = math.min(legLow, DiveSample.lowest(rig[name]))
		end
		rep.minLegAll = math.min(rep.minLegAll, legLow)
		if t >= ph.Contact - 1e-9 and t <= slideTo + 1e-9 then
			local y = DiveSample.lowest(rig[reachHand])
			if y > rep.maxReachHand then
				rep.maxReachHand, rep.maxReachHandAt = y, t
			end
		end
		if t >= ph.Land - 1e-9 and t <= slideTo + 1e-9 then
			rep.maxWaist = math.max(rep.maxWaist, ((p.Waist or {}).pitch or 0) :: number)
		end
		local touch = {
			hands = math.min(
				handLow,
				DiveSample.lowest(rig.RightLowerArm),
				DiveSample.lowest(rig.LeftLowerArm)
			),
			chest = DiveSample.lowest(rig.UpperTorso),
			stomach = DiveSample.lowest(rig.LowerTorso),
			hips = math.min(
				DiveSample.lowestEnd(rig.RightUpperLeg, true),
				DiveSample.lowestEnd(rig.LeftUpperLeg, true)
			),
		}
		for part, y in touch do
			if rep.firstTouch[part] == nil and y <= DiveSample.FLOOR_TOUCH then
				rep.firstTouch[part] = t
			end
		end
	end
	return rep
end

return DiveSample
