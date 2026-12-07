--!strict
-- T-210 part A item 3 (docs/research/library/technique-audit/set_block.md §2 row 3, §7 "legs before contact"): the set's
-- pre-contact drive. A real set is already rising at first touch (the legs ~80 % extended, the hands at the forehead
-- window); ours started on the touch from the full crouch. While the set hold waits (SetReady / SetReadyAir), ArmReach's
-- predicted contact (the first frame it is <= Lead s away) starts a drive that blends the whole body toward
-- Poses.SetContact so it is there on the touch; the Set / BackSet one-shot then plays from it (SetExtend 0.06 after).
-- The drive's clock is ContactSnap's (T-185 part C): it starts `toContact` s before the predicted touch and plays its
-- Lead-long approach at ContactSnap.rate(Lead, toContact) (clamped to MinRate..MaxRate), so a late first prediction
-- still lands the contact pose on the touch. Linear in time (a constant joint speed, no first-frame pop). A prediction
-- that goes away before the touch (the ball passes, a re-aim) lets the drive go over Release; a new one starts again from
-- the current weight. Pure and client-only: no hitbox, ball, touch time or sim input.
--
--   observe(state, toContact, now, p) -> State?   this frame's prediction (nil = none) folded into the drive's state
--   weight(state, now, p) -> 0..1                 the drawn drive weight at `now`
--   pose(hold, contact, w, airborne) -> Pose      the hold blended toward SetContact by w (in the air: the arms / neck /
--                                                 trunk only; the legs keep SetReadyAir's hang)

local ContactSnap = require("./ContactSnap")
local PoseMath = require("./PoseMath")

type Pose = PoseMath.Pose

local SetDrive = {}

export type Params = {
	Lead: number, -- s: the approach's length (Anim.Reach.Lead: the window ArmReach predicts over)
	Release: number, -- s: a lost prediction lets go from full over this (Anim.Reach.Release)
	MinRate: number, -- ContactSnap's band (Anim.ContactSnap)
	MaxRate: number,
}

-- `start` / `rate` / `w0`: the running approach (w0 = the weight it started from); `lostAt` / `wLost`: releasing since
-- lostAt from wLost. Replaced whole on every change (never mutated), so a replay checkpoint may share it.
export type State = {
	start: number,
	rate: number,
	w0: number,
	lostAt: number?,
	wLost: number?,
}

local function finite(x: number?): boolean
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

function SetDrive.weight(s: State?, now: number, p: Params): number
	if s == nil then
		return 0
	end
	local lostAt, wLost = s.lostAt, s.wLost
	if lostAt and wLost then
		return math.max(wLost - (now - lostAt) / math.max(p.Release, 1e-3), 0)
	end
	local lead = math.max(p.Lead, 1e-3)
	local t = ContactSnap.shotTime(now - s.start, lead, s.rate)
	return s.w0 + (1 - s.w0) * math.clamp(t / lead, 0, 1)
end

function SetDrive.observe(s: State?, toContact: number?, now: number, p: Params): State?
	local seen = finite(toContact) and (toContact :: number) <= p.Lead
	if s == nil then
		if not seen then
			return nil
		end
		return { start = now, rate = ContactSnap.rate(p.Lead, toContact, p.MinRate, p.MaxRate), w0 = 0 }
	end
	if s.lostAt then
		local w = SetDrive.weight(s, now, p)
		if seen then
			return { start = now, rate = ContactSnap.rate(p.Lead, toContact, p.MinRate, p.MaxRate), w0 = w }
		end
		return if w <= 0 then nil else s
	end
	if seen then
		return s
	end
	return { start = s.start, rate = s.rate, w0 = s.w0, lostAt = now, wLost = SetDrive.weight(s, now, p) }
end

-- The joints the drive moves in the air (SetReadyAir keeps its legs and Root: a jump set's legs hang).
local AIR_JOINTS = table.freeze({
	Waist = true,
	Neck = true,
	LeftShoulder = true,
	RightShoulder = true,
	LeftElbow = true,
	RightElbow = true,
	LeftWrist = true,
	RightWrist = true,
})

-- `contact` is Poses.SetContact expanded (PoseMath.expand). Grounded: every joint SetContact names moves toward it (the
-- caller re-pins the feet to the hold's own ankles, PoseMath.pinFeet, so the body rises over still feet); airborne: the
-- upper body only. w <= 0 returns `hold` itself.
function SetDrive.pose(hold: Pose, contact: Pose, w: number, airborne: boolean): Pose
	if not (w > 0) then
		return hold
	end
	local k = math.min(w, 1)
	if not airborne then
		return PoseMath.blend(hold, contact, k)
	end
	local upper: Pose = {}
	for name, jp in contact do
		if AIR_JOINTS[name] then
			upper[name] = jp
		end
	end
	return PoseMath.blend(hold, upper, k)
end

return table.freeze(SetDrive)
