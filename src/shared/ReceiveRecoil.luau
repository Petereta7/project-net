--!strict
-- ReceiveRecoil (T-198 part 1, the human 8:35 AM PST Dec 5: "if it's a hard spike your arms recoil back with ur body"):
-- the Receive one-shot shows how hard the ball came in. A hard ball drives the platform back and up, rocks the trunk
-- back, pushes the Root back and down and bends the knees, peaking just after the contact key and easing back into
-- ReceiveEnd; a soft ball adds nothing. Pure maths; BodyAnimator (and tests/RigBalance) add the layer to the sampled
-- Receive pose around the T-181 foot pin, so planted feet stay planted (the legs re-solve under the moved Root).
-- Client presentation only: no sim input, the hash doesn't move. Every viewer sees it (the ball's speed is public).
--
--   * weight(incoming): 0 at or below SoftSpeed, 1 at or above HardSpeed (the touch-sound Incoming tiers,
--     Config.Feedback.Tiers.Incoming: 50 / 90 studs/s), smoothstep between; nil / NaN / inf -> 0.
--   * envelope(t, contactT, peak, recover): the recoil's shape on the shot clock: 0 until the contact key, smoothstep up
--     to 1 at contact + peak, smoothstep down to 0 at contact + recover (zero slope at all three, so no pop).
--   * delta(p, k, dip): the recoil pose at amount k (= weight x envelope), expanded joints; k <= 0 -> nil. `dip` false
--     leaves the Root's dip out (it goes in after the pin, below).
--   * apply(pose, p, w, t, contactT, add, pin?): the shot's pose with the recoil. Without a pin: pose + delta. With one
--     (`pin` = the shot's PoseMath.pinFeet at this frame's weight): the turns and the Root's push back go in before the
--     pin; the pin caps the rise by dropping the Root to the legs' reach, which would swallow a dip added before it, so
--     the dip goes in after it and the pin re-solves the legs to the same ankles: the knees bend by the dip. Weight 0
--     returns exactly pin(pose) (or `pose`): today's pose.
--   * T-202 part 2c item 8 (recoil after the IK): `delta` / `apply` take a part ("body" | "arms"). The body part goes in
--     with the shot as above; BodyAnimator adds the arms (`arms`) on top of the platform IK's solved pose, so the IK
--     never masks them. `onset(contactT, touchT)` starts the envelope at the first frame drawn after the touch when that
--     is past the contact key (a pre-started shot): the arms leave the ball from the touch + one frame, never before.
--   * incomingSpeed(traj, t, fallback?) (R-201): the incoming speed is the server's own number, |velocityAt(old path,
--     contact)| on the path the client draws, not a frame difference of the drawn ball (half a frame stale, inflated by any
--     reconcile snap, nil across a freeze). One source for the pose and the touch sound (T-198 part 2 / T-189 part C).
--   * slide(p, w, t, contactT, hold) / slidFeet(feet, s) (T-198 part 2, the human's "build both and show me"): SlideBack
--     > 0 slides the whole body (the Root and the pinned feet together) back by up to SlideBack studs on a full spike
--     (weight 1) only, easing back over the recoil (contact .. contact + Recover) and handed back with the foot pin over "@hold" (`hold` = the
--     pin weight), so the shot still ends on the hold's own feet. SlideBack 0 (the default until he picks) = planted.

local Trajectory = require("./Trajectory")

local ReceiveRecoil = {}

-- R-201: a contact time more than this past the incoming path's t0 is clamped (a stale path never extrapolates far).
ReceiveRecoil.MAX_PATH_AGE = 10

-- Config.Anim.ReceiveRecoil (live through Tune) plus the Incoming tier speeds. Angles in degrees, offsets in studs, times
-- in seconds on the shot clock (relative to the contact key).
export type Params = {
	SoftSpeed: number, -- studs/s: weight 0 at or below
	HardSpeed: number, -- studs/s: weight 1 at or above
	Peak: number, -- s after the contact key: the recoil is full
	Recover: number, -- s after the contact key: the recoil is gone
	Shoulders: number, -- deg: the platform swings back toward the body (Shoulders pitch -)
	Elbows: number, -- deg: the forearms fold up (Elbows pitch +), with the shoulders "back and up"
	Trunk: number, -- deg: the trunk rocks back (Waist pitch +; the Stance / contact Waist leans forward at -12 .. -18)
	RootBack: number, -- studs: the Root pushed back (+Z: the rig faces -Z)
	RootDown: number, -- studs: the Root dips
	Knees: number, -- deg: extra knee bend (Knees pitch -); under the foot pin the legs re-solve to the moved Root instead
	SlideBack: number, -- studs: the cosmetic slide back on a full spike (0 = planted)
}

local function finite(x: number?): boolean
	return x ~= nil and x == x and x ~= math.huge and x ~= -math.huge
end

local function smooth(u: number): number
	u = math.clamp(u, 0, 1)
	return u * u * (3 - 2 * u)
end

-- The recoil weight for a ball that came in at `incoming` studs/s.
function ReceiveRecoil.weight(incoming: number?, soft: number, hard: number): number
	if not finite(incoming) then
		return 0
	end
	local v = incoming :: number
	if hard <= soft then
		return if v >= hard then 1 else 0
	end
	return smooth((v - soft) / (hard - soft))
end

-- The recoil envelope at shot time `t` for a contact key at `contactT`.
function ReceiveRecoil.envelope(t: number, contactT: number, peak: number, recover: number): number
	local s = t - contactT
	if s <= 0 or recover <= 0 then
		return 0
	end
	local pk = math.clamp(peak, 0, recover)
	if s < pk then
		return smooth(s / pk)
	elseif s >= recover then
		return 0
	elseif recover <= pk then
		return 0
	end
	return 1 - smooth((s - pk) / (recover - pk))
end

-- T-202 part 2c item 8: which joints a delta carries. "body" = the Root, the trunk and the knees (they go in with the shot,
-- around the foot pin, before the platform IK); "arms" = the shoulders and the elbows (added on top of the solved pose,
-- after the IK, so the IK can't mask them); nil = all of it (no IK: the two parts add up to exactly this).
export type Part = "body" | "arms"

-- The recoil pose (expanded joint names) at amount `k` (0 .. 1); nil when k <= 0. `dip` false: no Root dip. `part`
-- picks the body or the arms (above); nil = both.
function ReceiveRecoil.delta(p: Params, k: number, dip: boolean?, part: Part?): { [string]: any }?
	if not (k > 0) then
		return nil
	end
	local out: { [string]: any } = {}
	if part ~= "arms" then
		local knee = { pitch = -p.Knees * k }
		out.Root = { offset = Vector3.new(0, if dip == false then 0 else -p.RootDown * k, p.RootBack * k) }
		out.Waist = { pitch = p.Trunk * k }
		out.LeftKnee = knee
		out.RightKnee = knee
	end
	if part ~= "body" then
		local shoulder = { pitch = -p.Shoulders * k }
		local elbow = { pitch = p.Elbows * k }
		out.LeftShoulder = shoulder
		out.RightShoulder = shoulder
		out.LeftElbow = elbow
		out.RightElbow = elbow
	end
	return out
end

-- T-202 part 2c item 8: the recoil's onset on the shot clock: the contact key, or the first frame drawn after the touch
-- (`touchT` = the shot time of the frame that draws the touch) when that is later. The envelope is 0 at the onset, so
-- the recoil first shows on the frame after the touch (tc + 1 frame), and a pre-started shot whose clock passed its
-- contact key before the touch came starts from 0 instead of popping in mid-rise. nil / NaN touchT = the contact key.
function ReceiveRecoil.onset(contactT: number, touchT: number?): number
	return if touchT ~= nil and touchT == touchT and touchT > contactT then touchT else contactT
end

-- T-202 part 2c item 8: the arms' share of the recoil at weight `w`, shot time `t`, onset `onsetT` (ReceiveRecoil.onset):
-- the delta BodyAnimator adds on top of the platform IK's solved pose; nil when there is none this frame.
function ReceiveRecoil.arms(p: Params, w: number, t: number, onsetT: number): { [string]: any }?
	return ReceiveRecoil.delta(p, ReceiveRecoil.amount(p, w, t, onsetT), true, "arms")
end

-- The contact key's time: the first key after the shot's start (Receive: ReceiveContact). 0 for a one-key shot.
function ReceiveRecoil.contactT(
	keys: { any }
): number -- any: Config keys and PoseMath.NamedKey (with Easing) both
	return if #keys >= 2 then keys[2].t :: number else 0
end

-- The recoil amount (weight x envelope, 0 .. 1) at shot time `t`; a NaN weight counts as 0.
function ReceiveRecoil.amount(p: Params, w: number, t: number, contactT: number): number
	return (if w == w then math.clamp(w, 0, 1) else 0)
		* ReceiveRecoil.envelope(t, contactT, p.Peak, p.Recover)
end

-- `pose` with the recoil at weight `w`, shot time `t` (see the header). `add` is PoseMath.addRaw (passed in: PoseMath
-- requires Config, and this module stays dependency-free for its rows); `pin` (optional) is the shot's foot pin.
-- `part` "body" leaves the arms out (BodyAnimator adds them after the IK, ReceiveRecoil.arms); nil = all of it.
function ReceiveRecoil.apply<P>(
	pose: P,
	p: Params,
	w: number,
	t: number,
	contactT: number,
	add: (P, any) -> P,
	pin: ((P) -> P)?,
	part: Part?
): P
	local k = ReceiveRecoil.amount(p, w, t, contactT)
	local d = ReceiveRecoil.delta(p, k, pin == nil, part)
	if not d then
		return if pin then pin(pose) else pose
	end
	local out = add(pose, d)
	if not pin then
		return out
	end
	out = pin(out)
	local dip = p.RootDown * k
	if dip > 0 then
		out = pin(add(out, { Root = { offset = Vector3.new(0, -dip, 0) } }))
	end
	return out
end

-- R-201: the speed (studs/s) of the ball arriving on `traj` (the incoming path) at contact time `t` (game time), with
-- `t` clamped into [traj.t0, traj.t0 + MAX_PATH_AGE]; `fallback` (finite) when there is no path or no time; else nil.
function ReceiveRecoil.incomingSpeed(traj: Trajectory.Trajectory?, t: number?, fallback: number?): number?
	if traj and finite(t) and finite(traj.t0) then
		local at = math.clamp(t :: number, traj.t0, traj.t0 + ReceiveRecoil.MAX_PATH_AGE)
		local v = Trajectory.velocityAt(traj, at).Magnitude
		if finite(v) then
			return v
		end
	end
	return if finite(fallback) then fallback else nil
end

-- T-198 part 2: the slide back (studs, >= 0) at shot time `t`: SlideBack on a full spike (w >= 1) only, smoothstep up
-- from the contact key to contact + Recover (a slide decelerates over the whole recoil; over Peak it was a 0.2-stud
-- shove a frame at 30 fps), times `hold` (the shot's foot-pin weight, so it hands back with the pin over "@hold").
function ReceiveRecoil.slide(p: Params, w: number, t: number, contactT: number, hold: number): number
	if not (p.SlideBack > 0) or not (w >= 1) or not (hold > 0) then
		return 0
	end
	local s = t - contactT
	if s <= 0 then
		return 0
	end
	return p.SlideBack * smooth(s / math.max(p.Recover, 1e-6)) * math.min(hold, 1)
end

-- T-198 part 2: a foot pin (PoseMath.FeetReach) with both pinned ankles moved back (+Z) by `s`: the Root moves by the
-- same (slideRoot), so the legs keep their shape and the whole body slides. s <= 0 returns `feet` itself.
function ReceiveRecoil.slidFeet<F>(feet: F, s: number): F
	if not (s > 0) then
		return feet
	end
	local f: any = table.clone(feet :: any)
	local d = Vector3.new(0, 0, s)
	local left: Vector3, right: Vector3 = f.pin.Left, f.pin.Right
	f.pin = { Left = left + d, Right = right + d }
	return f :: F
end

-- T-198 part 2: the Root's share of a slide `s` (add it to the pose before the recoil and the pin).
function ReceiveRecoil.slideRoot(s: number): { [string]: any }
	return { Root = { offset = Vector3.new(0, 0, s) } }
end

return ReceiveRecoil
