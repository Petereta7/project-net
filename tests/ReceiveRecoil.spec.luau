--!strict
-- T-198 part 1 (Coder A): receives with a kick. The Receive one-shot recoils by the incoming ball's speed
-- (shared/ReceiveRecoil): a soft ball adds nothing, a spike drives the platform back and up, rocks the trunk back and
-- pushes the Root back and down, peaking just after the contact key and gone by ReceiveEnd; the layer goes in before
-- the T-181 foot pin, so planted feet stay. Also T-185's receive keys (contact 0.05 held to 0.10, the closed platform).
-- Client presentation only: the hash doesn't move.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05; 9 of 9 killed, 1 equivalent noted):
--   (m1) weight as a plain linear ramp (`(v - soft) / (hard - soft)`, no smoothstep clamp): rows 1 and 4 fail.
--   (m2) envelope at 1 from the contact key (no rise, `return 1`): rows 2 and 6 fail.
--   (m3) the whole recoil after the pin (the feet ride the Root back): rows 4 and 5 fail.
--   (m3b) the dip before the pin only (one pin call): row 4 fails (the reach cap swallows it: dip ~0.02, knees +0).
--   (m4) ReceiveRecoil.delta with RootBack on -Z (forward): rows 4 and 5 fail.
--   (m5) BodyAnimator.playTouch without setRecoil (remote receives never recoil): row 8 fails.
--   (m6) Anim.ReceiveRecoil.Peak 0.03: rows 2 and 6 fail (the recoil's own step over 12 deg a frame at 60 fps).
--   (m7) no recovery (`return 1` after the peak): rows 2 and 6 fail.
--   T-202 part 2c item 8 (hand-run 2026-12-05, each seen failing, then reverted; 3 of 3 killed):
--   (m8) the recoil before the IK (BodyAnimator: apply without "body", no arms after armReach): rows 8 and 18 fail.
--   (m9) onset = the contact key always (`ReceiveRecoil.onset` returns contactT): row 17 fails (a late touch pops).
--   (m10) the arms' delta carries the trunk too ("arms" keeps Waist): row 16 fails.
--   Equivalent: dropping envelope's `s <= 0` guard (smoothstep's clamp already gives 0 before contact).

local fs = require("@lune/fs")

local Config = require("../src/shared/Config") :: any
local CameraMath = require("../src/shared/CameraMath")
local FeedbackMath = require("../src/shared/FeedbackMath")
local PoseMath = require("../src/shared/PoseMath")
local ReceiveRecoil = require("../src/shared/ReceiveRecoil")
local Trajectory = require("../src/shared/Trajectory")
local RigBalance = require("./RigBalance")
local RigFK = require("./RigFK")
local expect = require("./expect")

local INC = Config.Feedback.Tiers.Incoming
local RR = Config.Anim.ReceiveRecoil
local SHOT = Config.Anim.OneShots.Receive
local DUR = SHOT.Keys[#SHOT.Keys].t
local CONTACT = ReceiveRecoil.contactT(SHOT.Keys)

local function stance(c: number): PoseMath.Pose
	return PoseMath.footPlant(PoseMath.add(RigBalance.POSES.Stance, RigBalance.POSES.StanceCharge, c))
end
local FROM, HOLD = stance(1), stance(0)
local function at(t: number, w: number?): PoseMath.Pose
	return RigBalance.shotPose("Receive", FROM, HOLD, t, w)
end
local LEG = RigFK.leg()
local function ankles(pose: PoseMath.Pose): PoseMath.FeetPin
	return PoseMath.anklePoints(pose, LEG.hipHalf, LEG.thigh, LEG.shin)
end
local function axisStep(a: PoseMath.JointPose?, b: PoseMath.JointPose?): number
	local x: any, y: any = a or {}, b or {}
	return math.max(
		math.abs((x.pitch or 0) - (y.pitch or 0)),
		math.abs((x.roll or 0) - (y.roll or 0)),
		math.abs((x.yaw or 0) - (y.yaw or 0))
	)
end
local function rootOffset(p: PoseMath.Pose): Vector3
	return (p.Root and p.Root.offset) or Vector3.zero
end

return function(test)
	test(
		"row 1: weight is 0 for a soft ball, 1 for a spike, smooth and monotone between; junk in -> 0",
		function()
			local soft, hard = INC.SoftSpeed, INC.HardSpeed
			expect.equal(soft, 50, "the Incoming tier's soft speed")
			expect.equal(hard, 90, "the Incoming tier's hard speed")
			for _, v in { -10, 0, 30, 50 } do
				expect.equal(ReceiveRecoil.weight(v, soft, hard), 0, `{v} studs/s`)
			end
			for _, v in { 90, 120, 400 } do
				expect.equal(ReceiveRecoil.weight(v, soft, hard), 1, `{v} studs/s`)
			end
			expect.near(ReceiveRecoil.weight(70, soft, hard), 0.5, 1e-9, "the middle")
			local prev = 0
			for v = 50, 90, 0.5 do
				local w = ReceiveRecoil.weight(v, soft, hard)
				expect.truthy(w >= prev - 1e-12 and w >= 0 and w <= 1, `monotone in [0, 1] at {v}: {w}`)
				prev = w
			end
			for _, junk in { nil :: number?, 0 / 0, math.huge, -math.huge } do
				expect.equal(ReceiveRecoil.weight(junk, soft, hard), 0, `junk {junk}`)
			end
			-- a degenerate band is a step at `hard`
			expect.equal(ReceiveRecoil.weight(59, 60, 60), 0)
			expect.equal(ReceiveRecoil.weight(60, 60, 60), 1)
		end
	)

	test(
		"row 2: the envelope is 0 to contact, 1 at contact + Peak, 0 from contact + Recover; continuous",
		function()
			local pk, rc = RR.Peak, RR.Recover
			expect.equal(ReceiveRecoil.envelope(0, CONTACT, pk, rc), 0, "shot start")
			expect.equal(ReceiveRecoil.envelope(CONTACT, CONTACT, pk, rc), 0, "the contact key")
			expect.near(ReceiveRecoil.envelope(CONTACT + pk, CONTACT, pk, rc), 1, 1e-9, "the peak")
			expect.equal(ReceiveRecoil.envelope(CONTACT + rc, CONTACT, pk, rc), 0, "recovered")
			expect.equal(ReceiveRecoil.envelope(DUR, CONTACT, pk, rc), 0, "shot end")
			-- rises to the peak, falls after it, no jumps (1 ms steps change it by < 2.5 %: smoothstep's top slope is 1.5 / Peak)
			local prev = 0
			for i = 1, math.floor(DUR * 1000) do
				local t = i / 1000
				local e = ReceiveRecoil.envelope(t, CONTACT, pk, rc)
				expect.truthy(math.abs(e - prev) < 0.025, `jump at {t}: {prev} -> {e}`)
				if t <= CONTACT + pk then
					expect.truthy(e >= prev - 1e-12, `rising at {t}`)
				else
					expect.truthy(e <= prev + 1e-12, `falling at {t}`)
				end
				prev = e
			end
			-- the recoil is gone by ReceiveEnd (the 0.28 key), so the follow-through is today's
			expect.truthy(CONTACT + rc <= SHOT.Keys[4].t + 1e-9, "recovered by the ReceiveEnd key")
			expect.equal(ReceiveRecoil.envelope(0.2, 0.05, 0.07, 0), 0, "Recover 0 = off")
		end
	)

	test(
		"row 3: at weight 0 (a soft ball) every frame is exactly today's pose; the layer is the pose itself",
		function()
			for f = 0, math.floor(DUR * 60) do
				local t = f / 60
				local plain, soft = at(t, nil), at(t, 0)
				for j, jp in plain do
					local s = soft[j]
					expect.truthy(s ~= nil, `{j} at {t}`)
					expect.equal(s.pitch, jp.pitch, `{j} pitch at {t}`)
					expect.equal(s.roll, jp.roll, `{j} roll at {t}`)
					expect.equal(s.yaw, jp.yaw, `{j} yaw at {t}`)
					expect.equal(s.offset, jp.offset, `{j} offset at {t}`)
				end
			end
			local pose = { Root = { pitch = 1 } } :: any
			local p = RigBalance.recoilParams()
			expect.equal(
				ReceiveRecoil.apply(pose, p, 0, CONTACT + RR.Peak, CONTACT, PoseMath.addRaw),
				pose,
				"w 0"
			)
			expect.equal(
				ReceiveRecoil.apply(pose, p, 0 / 0, CONTACT + RR.Peak, CONTACT, PoseMath.addRaw),
				pose,
				"w NaN"
			)
			expect.equal(
				ReceiveRecoil.apply(pose, p, 1, CONTACT, CONTACT, PoseMath.addRaw),
				pose,
				"at the contact key"
			)
			expect.equal(ReceiveRecoil.delta(p, 0), nil)
		end
	)

	test(
		"row 4: a spike at the peak: platform back + folded, trunk back, Root back and down; it grows with weight",
		function()
			local tp = CONTACT + RR.Peak
			local raw = RigBalance.recoilParams()
			local d = ReceiveRecoil.delta(raw, 1) :: any
			expect.near(d.RightShoulder.pitch, -RR.Shoulders, 1e-9, "shoulders back")
			expect.near(d.LeftElbow.pitch, RR.Elbows, 1e-9, "elbows fold up")
			expect.near(d.Waist.pitch, RR.Trunk, 1e-9, "trunk back (Waist +; the stance leans forward at -)")
			expect.vecNear(
				d.Root.offset,
				Vector3.new(0, -RR.RootDown, RR.RootBack),
				1e-9,
				"Root back (+Z) and down"
			)
			expect.truthy(
				RR.Shoulders > 0 and RR.Trunk > 0 and RR.RootBack > 0 and RR.RootDown > 0,
				"defaults on"
			)
			-- on the played (pinned) shot: the Root's Z goes back by RootBack (the pin keeps Z), and more with more weight
			local plain = at(tp, 0)
			local back = {}
			for i, w in { 0.25, 0.5, 1 } do
				local hard = at(tp, w)
				back[i] = rootOffset(hard).Z - rootOffset(plain).Z
				expect.near(
					(hard.RightShoulder.pitch or 0) - (plain.RightShoulder.pitch or 0),
					-RR.Shoulders * w,
					1e-6,
					`shoulders at w {w}`
				)
			end
			expect.near(back[3], RR.RootBack, 1e-6, "full Root back")
			expect.truthy(back[1] < back[2] and back[2] < back[3], "grows with the weight")
			-- the Root dips on the pinned legs by at least RootDown (the dip goes in after the pin's reach cap) and the knees
			-- take it: at least 10 deg more bend (11.6 / 24 at the default knobs)
			local dip = rootOffset(plain).Y - rootOffset(at(tp, 1)).Y
			expect.truthy(dip >= RR.RootDown - 1e-6 and dip <= 2 * RR.RootDown, `the Root dips {dip}`)
			for _, k in { "LeftKnee", "RightKnee" } do
				local bend = (plain[k].pitch or 0) - (at(tp, 1)[k].pitch or 0)
				expect.truthy(bend >= 10, `{k} absorbs {bend} deg`)
			end
			-- the incoming speeds the human sees: 40 none, 70 half-ish, a spike full
			local function w(v: number): number
				return ReceiveRecoil.weight(v, INC.SoftSpeed, INC.HardSpeed)
			end
			expect.truthy(w(40) == 0 and w(70) > 0.3 and w(70) < 0.7 and w(119) == 1, "40 / 70 / spike")
		end
	)

	-- Soles: today's receive already tips a sole corner 0.12 below its start (FootPlant false keeps the sheet's ankle
	-- pitch), so the row is "no lower than today's pose" (within 0.03), not an absolute floor.
	test(
		"row 5: a full spike keeps the feet planted (drift <= 0.03 while pinned), soles no lower than today's",
		function()
			local from = ankles(FROM)
			for _, fps in { 30, 60, 144 } do
				for f = 0, math.floor(DUR * fps) do
					local t = f / fps
					local p = at(t, 1)
					if PoseMath.pinWeight(SHOT.Keys, t, SHOT.Easing) >= 1 then
						local a = ankles(p)
						local drift =
							math.max((a.Left - from.Left).Magnitude, (a.Right - from.Right).Magnitude)
						expect.truthy(drift <= 0.03, `{fps} fps t {t}: ankle drift {drift}`)
					end
					local sole = RigBalance.soleY(RigFK.fk(p) :: any)
					local today = RigBalance.soleY(RigFK.fk(at(t, 0)) :: any)
					expect.truthy(sole - today >= -0.03, `{fps} fps t {t}: sole {sole - today} below today's`)
				end
			end
		end
	)

	test(
		"row 6: the recoil's own motion stays under 12 deg a frame at 60 fps; 30 / 60 / 144 fps see one curve",
		function()
			local worst = 0
			local prevD: { [string]: any }? = nil
			for f = 0, math.floor(DUR * 60) do
				local t = f / 60
				local hard, plain = at(t, 1), at(t, 0)
				local d: { [string]: any } = {}
				for j, jp in hard do
					local q: any = plain[j] or {}
					d[j] = {
						pitch = (jp.pitch or 0) - (q.pitch or 0),
						roll = (jp.roll or 0) - (q.roll or 0),
						yaw = (jp.yaw or 0) - (q.yaw or 0),
					}
				end
				if prevD then
					for j, x in d do
						worst = math.max(worst, axisStep(x, (prevD :: any)[j]))
					end
				end
				prevD = d
			end
			expect.truthy(worst > 1 and worst <= 12, `recoil step {worst} deg a frame at 60 fps`)
			-- the same t gives the same amount at every frame rate (a pure function of the shot clock), and each rate's
			-- frames reach at least 90 % of the peak
			for _, fps in { 30, 60, 144 } do
				local best = 0
				for f = 0, math.floor(DUR * fps) do
					best = math.max(best, ReceiveRecoil.envelope(f / fps, CONTACT, RR.Peak, RR.Recover))
				end
				expect.truthy(best >= 0.9, `{fps} fps peak {best}`)
			end
			-- the whole shot (the T-185 contact snap included): legs and arms <= 20 deg a frame at 60 fps
			local prev: PoseMath.Pose? = nil
			local all = 0
			for f = 0, math.floor(DUR * 60) do
				local p = at(f / 60, 1)
				if prev then
					for j, jp in p do
						all = math.max(all, axisStep(jp, (prev :: any)[j]))
					end
				end
				prev = p
			end
			expect.truthy(all <= 20, `whole shot step {all} deg a frame at 60 fps`)
		end
	)

	test("row 7: T-185's receive timing and closed platform (ANIM_BALL_CONTROL §3 / §4)", function()
		local ts, names = {}, {}
		for i, k in SHOT.Keys do
			ts[i], names[i] = k.t, k.pose
		end
		expect.equal(table.concat(names, ","), "@from,ReceiveContact,ReceiveContact,ReceiveEnd,@hold")
		expect.equal(ts[2], 0.05, "contact key")
		expect.equal(ts[3], 0.1, "contact held to")
		expect.equal(ts[4], 0.28, "end key")
		expect.equal(ts[5], 0.5, "back to the hold")
		expect.equal(SHOT.Ends.Shoulders, 0.05, "the platform is at contact at 0.05")
		expect.equal(SHOT.Delays.Shoulders, 0.01, "the legs lead by a third of a frame")
		local s = Config.Anim.Poses.Stance.Shoulders
		expect.truthy(s.pitch == 53 and s.roll == -30 and s.yaw == -20, "closed platform")
		local c = Config.Anim.Poses.ReceiveContact.Shoulders
		expect.truthy(c.pitch == 66 and c.roll == -30 and c.yaw == -20, "contact platform")
	end)

	test(
		"row 8: BodyAnimator wiring: around the pin, own / remote / replay receives, every knob through Tune",
		function()
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			local function find(needle: string): number
				local i = string.find(src, needle, 1, true)
				expect.truthy(i ~= nil, `BodyAnimator has {needle}`)
				return i :: number
			end
			-- the recoil gets the shot's pin (it plays around it); without a recoil the pin runs alone, as before
			find("return PoseMath.pinFeet(p, pinned, PoseMath.pinWeight(keys, t, def.Easing), release)") -- T-181 part 4
			-- whitespace-free compare (stylua wraps the call)
			local flat = string.gsub(src, "%s", "")
			expect.truthy(
				string.find(
					flat,
					'ReceiveRecoil.apply(pose,rp,recoilW,t,onsetT,PoseMath.addRaw,pin,"body")',
					1,
					true
				) ~= nil,
				"BodyAnimator passes the pin to ReceiveRecoil.apply"
			)
			find("	elseif pin then\n		pose = pin(pose)\n	end")
			find("		startOneShot(st, kind, nil, nil, frames)\n		setRecoil(st, incoming)")
			-- R-201: one analytic incoming speed: remote / bot at the server's contact on the last frame's path, own from
			-- ActionController (the prediction's contact), replay from the index; no frame-difference speed is left
			find("local incoming = ReceiveRecoil.incomingSpeed(lastTraj, payload.t0)")
			find("character and getState(character), incoming)")
			find('local ownIncoming = if name == "Receive"')
			find('if press.kind == "Receive" then ownIncoming or 0 else press.speed')
			find("setRecoil(st, ownIncoming)")
			find("ActionController.PoseEvent:Connect(function(name: string, incoming: number?)")
			find("playTouch(p, replayState, nil, nil, p.incoming or incoming)")
			expect.truthy(
				string.find(src, "lastBallSpeed", 1, true) == nil,
				"no frame-difference incoming speed"
			)
			-- lastTraj is read every frame before the freeze hold returns (the first receive after a freeze has a path)
			expect.truthy(
				find("lastTraj = BallRenderer:GetTrajectory()")
					< find("local dt = PoseMath.animTick(GameClock.isFrozen(), now, lastAnimNow, frameDt)"),
				"lastTraj before the freeze return"
			)
			local action = fs.readFile("src/client/Controllers/ActionController.luau")
			local inc = string.find(action, "local incoming = ReceiveRecoil.incomingSpeed(old, at)", 1, true)
			local pred =
				string.find(action, "predictTouch(predicted, payload.clientTime, payload.kind, at)", 1, true)
			local fire = string.find(action, 'ActionController.PoseEvent:Fire("Receive", incoming)', 1, true)
			expect.truthy(
				inc and pred and fire and inc < pred and pred < fire,
				"own: read before the drawn path swaps"
			)
			-- T-198 part 2: the slide goes in with the pin, before the recoil
			find("pinned = ReceiveRecoil.slidFeet(pinned, slide)")
			find("pose = PoseMath.addRaw(pose, ReceiveRecoil.slideRoot(slide))")
			local list = fs.readFile("src/shared/TuneList.luau")
			for key in RR do
				find(`Tune.get("Anim.ReceiveRecoil.{key}")`)
				expect.truthy(
					string.find(list, `"Anim.ReceiveRecoil.{key}"`, 1, true) ~= nil,
					`TuneList has Anim.ReceiveRecoil.{key}`
				)
			end
		end
	)
	-- R-201 rows: a ball falling at `vy0` with horizontal speed `vx` from t0 = 100 (game time).
	local G = Config.Ball.Gravity
	local function path(vx: number, vy0: number): Trajectory.Trajectory
		return Trajectory.new(Vector3.new(0, 20, 0), Vector3.new(vx, vy0, 0), 100, nil, G, 0)
	end
	local function weightOf(v: number?): number
		return ReceiveRecoil.weight(v, INC.SoftSpeed, INC.HardSpeed)
	end
	-- the old frame-difference speed: the drawn ball over the two frames before the contact frame (+ a snap on the last)
	local function frameDiff(
		traj: Trajectory.Trajectory,
		contact: number,
		fps: number,
		snap: Vector3?
	): number
		local dt = 1 / fps
		local a = Trajectory.positionAt(traj, contact - 2 * dt)
		local b = Trajectory.positionAt(traj, contact - dt) + (snap or Vector3.zero)
		return (b - a).Magnitude / dt
	end

	test(
		"row 9 (R-201): a falling ball gives the same weight at 30 / 60 / 144 fps (the path's own speed)",
		function()
			local traj = path(50, -25) -- ~70 studs/s at contact: mid-band, where a stale speed moves the weight most
			local contact = 100.3
			local exact = Trajectory.velocityAt(traj, contact).Magnitude
			expect.truthy(exact > 60 and exact < 80, `mid-band speed {exact}`)
			local ws, old = {}, {}
			for i, fps in { 30, 60, 144 } do
				-- whatever frame the broadcast lands on, the drawn path is the same, so is its speed at the contact
				ws[i] = weightOf(ReceiveRecoil.incomingSpeed(traj, contact))
				old[i] = weightOf(frameDiff(traj, contact, fps))
			end
			expect.truthy(
				math.abs(ws[1] - ws[3]) <= 0.01 and math.abs(ws[2] - ws[3]) <= 0.01,
				"same weight at every rate"
			)
			expect.near(ws[1], weightOf(exact), 1e-12, "the server's number")
			-- (the frame difference this replaces spread by more than the bar across rates)
			expect.truthy(math.abs(old[1] - old[3]) > 0.01, `frame-difference spread {old[1]} vs {old[3]}`)
		end
	)

	test(
		"row 10 (R-201): a 1-stud drawn-ball snap on the frame before a 40-stud/s receive gives weight 0",
		function()
			local traj = path(40, 0)
			local contact = 100.01
			expect.equal(
				weightOf(ReceiveRecoil.incomingSpeed(traj, contact)),
				0,
				"the path's speed: a soft ball"
			)
			-- the reconcile snap the frame difference saw as speed (> 0: the bug the row pins)
			local snapped = frameDiff(traj, contact, 60, Vector3.new(1, 0, 0))
			expect.truthy(weightOf(snapped) > 0, `frame difference with the snap: {snapped} studs/s`)
		end
	)

	test(
		"row 11 (R-201): the first receive after a freeze recoils; t clamped into the path; junk -> fallback / nil",
		function()
			local spike = path(100, -30)
			-- a Stillpoint freeze: no animated frame (dt 0) for a while, the path stays drawn; lastTraj is read every frame, so
			-- the receive on the first frame after it still has the path (the frame difference had nil: no recoil)
			local frozenFrames = 40
			local lastTraj: Trajectory.Trajectory? = nil
			for _ = 1, frozenFrames do
				lastTraj = spike -- step's read, before the freeze hold returns
			end
			local w = weightOf(ReceiveRecoil.incomingSpeed(lastTraj, 100.05))
			expect.truthy(w > 0, `spike after a freeze: weight {w}`)
			expect.equal(w, 1, "a spike is full")
			-- clamps: before t0 -> t0's speed; far past -> t0 + MAX_PATH_AGE
			expect.near(
				ReceiveRecoil.incomingSpeed(spike, 90) :: number,
				spike.v0.Magnitude,
				1e-9,
				"before t0"
			)
			local far = Trajectory.velocityAt(spike, 100 + ReceiveRecoil.MAX_PATH_AGE).Magnitude
			expect.near(ReceiveRecoil.incomingSpeed(spike, 1e6) :: number, far, 1e-9, "far past t0")
			-- no path / no time: the fallback when finite, else nil
			expect.equal(ReceiveRecoil.incomingSpeed(nil, 100.05), nil)
			expect.equal(ReceiveRecoil.incomingSpeed(nil, 100.05, 70), 70)
			expect.equal(ReceiveRecoil.incomingSpeed(spike, nil, 70), 70)
			expect.equal(ReceiveRecoil.incomingSpeed(spike, 0 / 0, 70), 70)
			expect.equal(ReceiveRecoil.incomingSpeed(spike, 0 / 0, 0 / 0), nil)
			expect.equal(ReceiveRecoil.incomingSpeed(nil, 1, math.huge), nil)
		end
	)

	-- T-198 part 2: the SlideBack pair ("build both and show me")
	local function slideParams(back: number): ReceiveRecoil.Params
		local q = RigBalance.recoilParams()
		q.SlideBack = back
		return q
	end
	local function atSlide(t: number, w: number, back: number): PoseMath.Pose
		return RigBalance.shotPose("Receive", FROM, HOLD, t, w, slideParams(back))
	end
	local function same(a: PoseMath.Pose, b: PoseMath.Pose): boolean
		for j, jp in a do
			local q = b[j]
			if
				not q
				or q.pitch ~= jp.pitch
				or q.roll ~= jp.roll
				or q.yaw ~= jp.yaw
				or q.offset ~= jp.offset
			then
				return false
			end
		end
		return true
	end

	test(
		"row 12 (T-198 part 2): SlideBack 0 is the default and exactly today's pose; under a full spike no slide",
		function()
			expect.equal(RR.SlideBack, 0, "planted until the human picks")
			for f = 0, math.floor(DUR * 60) do
				local t = f / 60
				expect.truthy(same(atSlide(t, 1, 0), at(t, 1)), `SlideBack 0 at {t}`)
				-- 0.99: not a full spike
				expect.truthy(same(atSlide(t, 0.99, 0.3), at(t, 0.99)), `weight 0.99 at {t}`)
			end
			expect.equal(
				ReceiveRecoil.slide(slideParams(0.3), 1, CONTACT, CONTACT, 1),
				0,
				"nothing at the contact key"
			)
			expect.equal(
				ReceiveRecoil.slide(slideParams(0.3), 1, CONTACT + 1, CONTACT, 0),
				0,
				"handed back with the pin"
			)
			expect.equal(
				ReceiveRecoil.slide(slideParams(0.3), 0 / 0, CONTACT + 1, CONTACT, 1),
				0,
				"NaN weight"
			)
			local feet = { pin = { Left = Vector3.one, Right = Vector3.zero }, Left = 1 }
			expect.equal(ReceiveRecoil.slidFeet(feet, 0), feet, "no slide: the same pin")
		end
	)

	test(
		"row 13 (T-198 part 2): SlideBack 0.3 on a full spike: Root and feet slide back together, then hand back",
		function()
			local from = ankles(FROM)
			expect.near(
				ReceiveRecoil.slide(slideParams(0.3), 1, CONTACT + RR.Recover, CONTACT, 1),
				0.3,
				1e-9,
				"full"
			)
			for _, fps in { 30, 60, 144 } do
				local best, prevZ = 0, nil :: number?
				for f = 0, math.floor(DUR * fps) do
					local t = f / fps
					local pw = PoseMath.pinWeight(SHOT.Keys, t, SHOT.Easing)
					local s = ReceiveRecoil.slide(slideParams(0.3), 1, t, CONTACT, pw)
					best = math.max(best, s)
					local slid, planted = atSlide(t, 1, 0.3), at(t, 1)
					-- the whole body moves: the Root's Z by the slide, the pinned ankles by the same
					local dz = rootOffset(slid).Z - rootOffset(planted).Z
					expect.near(dz, s, 1e-6, `{fps} fps t {t}: Root slide`)
					if pw >= 1 then
						local a = ankles(slid)
						local d = math.max(
							(a.Left - (from.Left + Vector3.new(0, 0, s))).Magnitude,
							(a.Right - (from.Right + Vector3.new(0, 0, s))).Magnitude
						)
						expect.truthy(d <= 0.03, `{fps} fps t {t}: feet re-pinned {d} off the slid point`)
					end
					local sole = RigBalance.soleY(RigFK.fk(slid) :: any)
					local today = RigBalance.soleY(RigFK.fk(planted) :: any)
					expect.truthy(sole - today >= -0.03, `{fps} fps t {t}: sole {sole - today}`)
					-- the slide's own motion is smooth: <= 0.12 studs a frame at 30 fps and up
					if prevZ then
						expect.truthy(
							math.abs(dz - prevZ) <= 0.12,
							`{fps} fps t {t}: slide step {dz - prevZ}`
						)
					end
					prevZ = dz
				end
				-- the full slide is at contact + Recover, where the pin starts handing back: the frames get within 1.5 %
				expect.truthy(best >= 0.3 * 0.985 and best <= 0.3, `{fps} fps: the slide peaks at {best}`)
				expect.truthy(
					same(atSlide(DUR, 1, 0.3), at(DUR, 1)),
					`{fps} fps: the shot ends on the hold's feet`
				)
			end
		end
	)
	-- R-204 rows. Mutation notes: GameClock.now() back in ContactFeedback:Predicted -> row 15 (source); the Predict read
	-- after `drawn = newTrack` (the new path) -> row 15; FeedbackMath.incomingSpeed restored -> row 15; no clamp to t0 ->
	-- row 14 'before t0'; v0 instead of the velocity at t -> row 15 'crosses 90'; Predicted passing nil to Touch -> row 15.
	test(
		"row 14 (R-204): ex-FeedbackMath cases on ReceiveRecoil.incomingSpeed (gravity, drag, clamps, malformed)",
		function()
			local path = Trajectory.new(Vector3.new(0, 10, 0), Vector3.new(30, 0, 40), 100, nil, G, 0)
			expect.near(ReceiveRecoil.incomingSpeed(path, 100) :: number, 50, 1e-9, "at t0")
			expect.near(
				ReceiveRecoil.incomingSpeed(path, 100.5) :: number,
				math.sqrt(50 * 50 + (G * 0.5) ^ 2),
				1e-4,
				"gravity adds to it"
			)
			expect.near(ReceiveRecoil.incomingSpeed(path, 90) :: number, 50, 1e-9, "before t0 -> t0")
			expect.near(
				ReceiveRecoil.incomingSpeed(path, 1e6) :: number,
				math.sqrt(50 * 50 + (G * ReceiveRecoil.MAX_PATH_AGE) ^ 2),
				1e-3, -- Vector3 is float32
				"a stale path reads MAX_PATH_AGE s at most"
			)
			local dragged = Trajectory.new(Vector3.new(0, 10, 0), Vector3.new(30, 0, 40), 100, nil, G, 0.5)
			expect.truthy(
				(ReceiveRecoil.incomingSpeed(dragged, 100.5) :: number)
					< ReceiveRecoil.incomingSpeed(path, 100.5) :: number,
				"drag slows it"
			)
			expect.equal(
				ReceiveRecoil.incomingSpeed({ v0 = Vector3.one } :: any, 100),
				nil,
				"no t0: malformed"
			)
			expect.equal(ReceiveRecoil.incomingSpeed(path, 0 / 0), nil, "NaN time")
		end
	)

	test(
		"row 15 (R-204): a late receive 0.05 s before now across 90 studs/s: sound, camera push and recoil read one number",
		function()
			-- a ball whose speed crosses HardSpeed (90) between the contact tau and now = tau + 0.05
			local traj = Trajectory.new(Vector3.new(0, 20, 0), Vector3.new(80, 0, 0), 100, nil, G, 0)
			local tau = 100 + math.sqrt(INC.HardSpeed ^ 2 - 80 ^ 2) / G - 0.025
			local now = tau + 0.05
			local atContact = ReceiveRecoil.incomingSpeed(traj, tau) :: number
			local atNow = ReceiveRecoil.incomingSpeed(traj, now) :: number
			expect.truthy(
				atContact < INC.HardSpeed and atNow >= INC.HardSpeed,
				`crosses 90: {atContact} -> {atNow}`
			)
			-- the one number: BallRenderer:Predict reads it at startAt (= tau) on the pre-swap path, ActionController at
			-- `at` (= predictAt = tau) on the same path
			local incoming = ReceiveRecoil.incomingSpeed(traj, tau) :: number
			local weight = ReceiveRecoil.weight(incoming, INC.SoftSpeed, INC.HardSpeed)
			local push = CameraMath.pushDegrees("Receive", incoming, false)
			local _, pitch = FeedbackMath.touchSound("Receive", 1, 0.5, incoming, nil, 0)
			local _, pitchHard = FeedbackMath.touchSound("Receive", 1, 0.5, INC.HardSpeed, nil, 0)
			local u = (incoming - INC.SoftSpeed) / (INC.HardSpeed - INC.SoftSpeed)
			expect.truthy(weight < 1, `recoil below full: {weight}`)
			expect.near(
				push,
				Config.CameraFeel.Push.DigDeg * weight,
				1e-12,
				"camera push = DigDeg x the recoil weight"
			)
			expect.near(
				pitch,
				Config.Feedback.Kinds.Receive.Pitch * 2 ^ (INC.HardSemitones * u / 12),
				1e-9,
				"sound tier from the same incoming"
			)
			expect.truthy(pitch > pitchHard, "sound below the hard thud (now's number would give it)")
			-- now's number (the old Predicted read) says hard everywhere: the split the row pins
			expect.equal(ReceiveRecoil.weight(atNow, INC.SoftSpeed, INC.HardSpeed), 1, "now: full recoil")
			expect.equal(
				CameraMath.pushDegrees("Receive", atNow, false),
				Config.CameraFeel.Push.DigDeg,
				"now: full push"
			)

			-- source: the own touch's sound / camera take Predict's number; no second incomingSpeed anywhere
			local br = fs.readFile("src/client/Controllers/BallRenderer.luau")
			local cf = fs.readFile("src/client/Controllers/ContactFeedback.luau")
			local fm = fs.readFile("src/shared/FeedbackMath.luau")
			local read = string.find(
				br,
				"ReceiveRecoil.incomingSpeed(if before then before.traj else nil, startAt or clientTime)",
				1,
				true
			)
			local swap =
				string.find(br, "drawn = newTrack(traj, kind, Players.LocalPlayer.UserId)", read or 1, true)
			local pass = string.find(
				br,
				"ContactFeedback:Predicted(kind, traj.p0, clientTime, traj.v0, incoming, traj)", -- T-271 item 2: + path
				1,
				true
			)
			expect.truthy(
				read and swap and pass and read < swap and swap < pass,
				"Predict: read before the swap, passed on"
			)
			local a = string.find(cf, "function ContactFeedback:Predicted(", 1, true) :: number
			local b = string.find(cf, "function ContactFeedback:PressTick(", 1, true) :: number
			local body = string.sub(cf, a, b)
			expect.truthy(string.find(body, "GameClock.now()", 1, true) == nil, "Predicted reads no clock")
			expect.truthy(string.find(body, "incoming: number?", 1, true) ~= nil, "Predicted takes incoming")
			local flat = string.gsub(body, "%s", "")
			expect.truthy(
				string.find(
					flat,
					"touchLive(kind,pos,vOut,true,incoming,nil,stuff,serve,true)", -- T-188 part A: the published live path
					1,
					true
				)
						~= nil
					and string.find(flat, "ownCamera(kind,vOut,incoming,stuff,nil)", 1, true) ~= nil,
				"Predicted hands that number to the sound and the camera"
			)
			expect.truthy(
				string.find(cf, "ReceiveRecoil.incomingSpeed(before, payload.t0)", 1, true) ~= nil,
				"remote: the same function at the server's contact"
			)
			expect.truthy(string.find(fm, "incomingSpeed", 1, true) == nil, "no FeedbackMath.incomingSpeed")
			expect.truthy(string.find(cf, "FeedbackMath.incomingSpeed", 1, true) == nil, "no caller of it")
		end
	)

	-- T-202 part 2c item 8 rows
	local function poseGap(a: PoseMath.Pose, b: PoseMath.Pose): number
		local worst = 0
		local seen: { [string]: boolean } = {}
		for _, pair in { { a, b }, { b, a } } do
			for j, x in pair[1] do
				if not seen[j] then
					seen[j] = true
					local y: any = (pair[2] :: any)[j] or {}
					local xa: any = x
					worst = math.max(worst, axisStep(xa, y))
					local ox: Vector3 = xa.offset or Vector3.zero
					local oy: Vector3 = y.offset or Vector3.zero
					worst = math.max(worst, (ox - oy).Magnitude)
				end
			end
		end
		return worst
	end
	local ARMS = { LeftShoulder = true, RightShoulder = true, LeftElbow = true, RightElbow = true }

	test(
		"row 16 (T-202 item 8): the body + the arms parts add up to today's recoil (pin included); arms = shoulders / elbows only",
		function()
			local p = RigBalance.recoilParams()
			for _, k in { 0.3, 1 } do
				local all = ReceiveRecoil.delta(p, k) :: any
				local body = ReceiveRecoil.delta(p, k, nil, "body") :: any
				local arms = ReceiveRecoil.delta(p, k, nil, "arms") :: any
				for j in all do
					expect.truthy((body[j] ~= nil) ~= (arms[j] ~= nil), `{j} in exactly one part`)
					expect.equal(arms[j] ~= nil, ARMS[j] == true, `{j} is an arm joint iff in the arms part`)
				end
				for j in body do
					expect.truthy(all[j] ~= nil, `body {j} in the whole`)
				end
				for j in arms do
					expect.truthy(all[j] ~= nil, `arms {j} in the whole`)
				end
			end
			expect.equal(ReceiveRecoil.delta(p, 0, nil, "arms"), nil, "k 0: no arms")
			-- with the shot's pin, apply(body) + arms == apply(all) on every frame of a full spike at 30 / 60 / 144
			local leg = RigFK.leg()
			local feet = PoseMath.feetPin(FROM, Config.Anim.FootPin.Reach, leg.hipHalf, leg.thigh, leg.shin)
			for _, fps in { 30, 60, 144 } do
				for f = 0, math.floor(DUR * fps) do
					local t = f / fps
					local base = at(t, 0)
					local pw = PoseMath.pinWeight(SHOT.Keys, t, SHOT.Easing)
					local function pin(q: PoseMath.Pose): PoseMath.Pose
						return PoseMath.pinFeet(q, feet, pw)
					end
					local whole = ReceiveRecoil.apply(base, p, 1, t, CONTACT, PoseMath.addRaw, pin)
					local split = ReceiveRecoil.apply(base, p, 1, t, CONTACT, PoseMath.addRaw, pin, "body")
					local arms = ReceiveRecoil.arms(p, 1, t, CONTACT)
					if arms then
						split = PoseMath.addRaw(split, arms)
					end
					local gap = poseGap(whole, split)
					expect.truthy(gap <= 1e-6, `{fps} fps t {t}: body + arms vs whole {gap}`)
				end
			end
		end
	)

	test(
		"row 17 (T-202 item 8): onset at the touch + one frame; a late touch on a pre-started shot starts from 0 (no pop)",
		function()
			expect.equal(ReceiveRecoil.onset(0.05, nil), 0.05, "no touch time: the contact key")
			expect.equal(ReceiveRecoil.onset(0.05, 0.02), 0.05, "touch before the key: the key")
			expect.equal(ReceiveRecoil.onset(0.05, 0.12), 0.12, "touch after the key: the touch's frame")
			expect.equal(ReceiveRecoil.onset(0.05, 0 / 0), 0.05, "NaN: the key")
			local p = RigBalance.recoilParams()
			for _, fps in { 30, 60, 144 } do
				local dt = 1 / fps
				-- the touch's drawn frame from one frame before the key to three after (a pre-started shot whose
				-- predicted contact was early), and a touch-started shot (frame 0, the key at 0.05)
				for _, touchT in { CONTACT - dt, CONTACT, CONTACT + dt, CONTACT + 3 * dt, 0 } do
					local on = ReceiveRecoil.onset(CONTACT, touchT)
					expect.equal(
						ReceiveRecoil.arms(p, 1, touchT, on),
						nil,
						`{fps} fps touch {touchT}: nothing on the touch's frame`
					)
					local first: number? = nil
					local prev = 0
					local worst = 0
					for f = 1, math.floor(RR.Recover * fps) + 2 do
						local d = ReceiveRecoil.arms(p, 1, touchT + f * dt, on)
						local sh = if d then -(d :: any).LeftShoulder.pitch :: number else 0
						if first == nil and sh > 0 then
							first = touchT + f * dt
						end
						worst = math.max(worst, math.abs(sh - prev))
						prev = sh
					end
					expect.truthy(first ~= nil, `{fps} fps touch {touchT}: it recoils`)
					expect.truthy(
						(first :: number) >= touchT + dt - 1e-9,
						`{fps} fps touch {touchT}: first arm move {first} not before the touch + one frame`
					)
					if touchT >= CONTACT - 1e-9 then
						expect.near(
							first :: number,
							math.max(touchT, CONTACT) + dt,
							1e-9,
							`{fps} fps touch {touchT}: on the next frame`
						)
					end
					-- the rate-scaled 12-deg-a-frame-at-60 guard (no pop from a late touch)
					local bar = 12 * 60 / fps
					expect.truthy(worst <= bar, `{fps} fps touch {touchT}: shoulder step {worst} > {bar}`)
				end
			end
		end
	)

	test(
		"row 18 (T-202 item 8): BodyAnimator samples the body part in the shot and adds the arms after armReach",
		function()
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			local flat = string.gsub(src, "%s", "")
			local function at_(needle: string): number
				local i = string.find(flat, needle, 1, true)
				expect.truthy(i ~= nil, `BodyAnimator has {needle}`)
				return i :: number
			end
			at_("onsetT=shot.recoilOnorReceiveRecoil.onset(onsetT,t)")
			at_("shot.recoilOn=onsetT")
			at_("recoilArms=ReceiveRecoil.arms(rp,recoilW,t,onsetT)")
			at_("ReceiveRecoil.slide(rp,recoilW,t,onsetT,")
			expect.truthy(
				string.find(flat, "ReceiveRecoil.contactT(keys),PoseMath.addRaw", 1, true) == nil,
				"no whole recoil in the shot sample"
			)
			local ik = at_("pose=armReach(st,pose,holdBase,now,dt,ballPos,ballVel,path,armed)")
			-- T-213 part A: the hands' share (highReach) takes the recoil's arms out by (1 - k)
			local add = at_(
				"pose=PoseMath.addRaw(pose,ifhighK>0thenPoseMath.scale(recoilArms,1-highK)elserecoilArms)"
			)
			local high = at_("pose,highK=highReach(st,pose,now,dt,path)")
			expect.truthy(ik < high and high < add, "the hands layer after the IK, the recoil after both")
			expect.truthy(ik < add, "the arms go on after the IK")
			at_("recoilArms=sampled.recoilArms")
			-- setRecoil never runs before the touch (own: the PoseEvent; remote / bot: the touch broadcast), so the onset
			-- is the touch's frame
			local _, sets = string.gsub(src, "recoilOn = ", "")
			expect.equal(sets, 1, "recoilOn is only set in the sample")
		end
	)
end
