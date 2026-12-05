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
--   Equivalent: dropping envelope's `s <= 0` guard (smoothstep's clamp already gives 0 before contact).

local fs = require("@lune/fs")

local Config = require("../src/shared/Config") :: any
local PoseMath = require("../src/shared/PoseMath")
local ReceiveRecoil = require("../src/shared/ReceiveRecoil")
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
			find("return PoseMath.pinFeet(p, pinned, PoseMath.pinWeight(keys, t, def.Easing))")
			-- whitespace-free compare (stylua wraps the call)
			local flat = string.gsub(src, "%s", "")
			expect.truthy(
				string.find(
					flat,
					"ReceiveRecoil.apply(pose,recoilParams(),recoilW,t,ReceiveRecoil.contactT(keys),PoseMath.addRaw,pin)",
					1,
					true
				) ~= nil,
				"BodyAnimator passes the pin to ReceiveRecoil.apply"
			)
			find("	elseif pin then\n		pose = pin(pose)\n	end")
			find("		startOneShot(st, kind, nil, nil, frames)\n		setRecoil(st, incoming)")
			find("setRecoil(st, lastBallSpeed) -- T-198: our predicted receive")
			find("character and getState(character), lastBallSpeed)")
			find("playTouch(p, replayState, nil, nil, incoming)")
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
end
