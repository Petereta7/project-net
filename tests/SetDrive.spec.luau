--!strict
-- T-210 part A item 3 (technique-audit/set_block.md §2 rows 3-5, §7, §8): the set's pre-contact drive (shared/SetDrive,
-- Poses.SetContact, BodyAnimator.setDriveLayer) and the Set / BackSet keys 0 / 0.06 / 0.20. Client pose only: no hitbox,
-- ball, touch time or sim input. FK on the T062 rig (tests/RigFK). Rows:
--   1. SetContact is the set at first touch: the window (hands 2.0-2.6 apart, above and ahead of the head centre),
--      elbows 140, knees 75-90 % of SetReady -> SetExtend's extension (the task's ~80 %), SetReady's soles, PoseGuard clean.
--   2. the drive's clock (ContactSnap): a ball first predicted toContact s out (the frame grid at 30 / 60 / 144, every
--      phase) is at full weight on the touch whenever toContact >= Lead / MaxRate; a later first prediction reaches
--      toContact x MaxRate / Lead; the weight never falls while the prediction holds and rises <= MaxRate x dt / Lead a
--      frame.
--   3. a prediction that goes away lets go linearly over Release (to 0, then no state); a new one starts from the drawn
--      weight (no jump either way); bad input (nil / NaN / inf / past Lead) starts nothing.
--   4. the drawn layer as setDriveLayer builds it (blend + pinFeet onto the hold's own ankles): the ankles stay put (<= 1e-3)
--      at every weight, the knees reach >= 75 % of the extension at full weight, every joint <= 720 deg/s over the drive
--      at 30 / 60 / 144 (A-229's rate guard), PoseGuard clean; in the air only the upper body moves (SetReadyAir's legs).
--   5. the shot after it: Set / BackSet keys 0 / 0.06 / 0.20 / 0.55 (§8), and the Set shot played from SetContact stays
--      <= 720 deg/s per joint at 30 / 60 / 144.
--   6. the wiring (source rows): holdTarget picks SetReadyAir in the air, setDriveLayer runs after pressAckLayer, the
--      prediction feeds SetDrive.observe only in the Set mode, the Set / BackSet touch drops the drive, "setDrive" is in
--      the replay checkpoint list, the Set mode covers SetReadyAir, Anim.SetDrive is a listed 0 / 1 key.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-07):
--   (m1) observe starts at rate 1 (no ContactSnap): row 2 (weight 0.80 on a touch first seen 0.08 out).
--   (m2) the layer without the pinFeet re-pin: row 4 (ankles move 0.034); in BodyAnimator also row 6's needle.
--   (m3) a lost prediction drops the weight at once: row 3.
--   (m4) SetContact knees back to the audit's -20 / -22: row 1 (69 / 70 %).
--   (m5) SetDrive.pose in the air blends the legs too: row 4 (air legs move).

local Config = require("../src/shared/Config") :: any
local ContactSnap = require("../src/shared/ContactSnap")
local PoseGuard = require("../src/shared/PoseGuard")
local PoseMath = require("../src/shared/PoseMath")
local SetDrive = require("../src/shared/SetDrive")
local TuneList = require("../src/shared/TuneList")
local RigFK = require("./RigFK")
local expect = require("./expect")
local fs = require("@lune/fs")

type Pose = PoseMath.Pose

local ANIM = Config.Anim
local POSES = ANIM.Poses
local SHOTS = ANIM.OneShots
local FPS_SET = { 30, 60, 144 }
local RATE_BAR = 720 -- T-214 / A-229: 12 deg a 60 fps frame, as a rate at every fps
local HAND_W = RigFK.size("RightHand").X
local LEG = RigFK.leg()

local function fmt(x: number): string
	return string.format("%.3f", x)
end

local function params(): SetDrive.Params
	return {
		Lead = ANIM.Reach.Lead,
		Release = ANIM.Reach.Release,
		MinRate = ANIM.ContactSnap.MinRate,
		MaxRate = ANIM.ContactSnap.MaxRate,
	}
end

local function expand(name: string): Pose
	return PoseMath.expand(POSES[name])
end

local function sole(rig: any, side: string): Vector3
	local f = rig[side .. "Foot"].cf
	return f.Position - f.UpVector * RigFK.size(side .. "Foot").Y / 2
end

-- the setDriveLayer pose: the hold blended toward SetContact by w, grounded re-pinned onto the hold's own ankles
local function layer(hold: Pose, w: number, airborne: boolean, noPin: boolean?): Pose
	local p = SetDrive.pose(hold, expand("SetContact"), w, airborne)
	if not airborne and not noPin and w > 0 then
		p = PoseMath.pinFeet(
			p,
			PoseMath.feetPin(hold, ANIM.FootPin.Reach, LEG.hipHalf, LEG.thigh, LEG.shin),
			1
		)
	end
	return p
end

local function kneeFrac(p: Pose): (number, number)
	local r, e = expand("SetReady"), expand("SetExtend")
	local out = {}
	for i, knee in { "LeftKnee", "RightKnee" } do
		local a, b, c = r[knee].pitch or 0, e[knee].pitch or 0, p[knee].pitch or 0
		out[i] = (c - a) / (b - a)
	end
	return out[1], out[2]
end

-- the largest per-joint angle change between two poses (degrees)
local function maxStep(a: Pose, b: Pose): (number, string)
	local worst, at = 0, ""
	for _, name in PoseMath.Joints do
		local x: any, y: any = a[name] or {}, b[name] or {}
		for _, axis in { "pitch", "yaw", "roll" } do
			local d = math.abs((y[axis] or 0) - (x[axis] or 0))
			if d > worst then
				worst, at = d, `{name}.{axis}`
			end
		end
	end
	return worst, at
end

-- frames of a drive whose touch is `T` s after t = 0, the first predicted frame at `phase` x dt (the prediction holds
-- from the first frame with T - t <= Lead): the weights drawn at each frame (one frame after observe, as BodyAnimator)
local function run(fps: number, T: number, phase: number, rate1: boolean?): ({ number }, number, number)
	local p = params()
	local dt = 1 / fps
	local s: SetDrive.State? = nil
	local ws = {}
	local firstSeen = nil
	local t = phase * dt
	local wTouch = 0
	while t <= T + 1e-9 do
		table.insert(ws, SetDrive.weight(s, t, p))
		local toContact = T - t
		s = SetDrive.observe(s, if toContact <= p.Lead then toContact else nil, t, p)
		if rate1 and s and s.rate ~= 1 and s.w0 == 0 and s.lostAt == nil then
			s = { start = s.start, rate = 1, w0 = 0 }
		end
		if s and firstSeen == nil then
			firstSeen = toContact
		end
		t += dt
	end
	wTouch = SetDrive.weight(s, T, p)
	return ws, wTouch, firstSeen or -1
end

return function(test)
	test(
		"T-210 part A row 1: SetContact is the set at first touch (window, elbows 140, knees ~80 %, soles kept)",
		function()
			local c = expand("SetContact")
			local rig = RigFK.fk(c)
			local head = rig.Head.cf.Position
			local lh, rh = rig.LeftHand.cf.Position, rig.RightHand.cf.Position
			local mid = (lh + rh) / 2
			local spacing = (lh - rh).Magnitude
			print(
				`    SetContact: hands {fmt(spacing)} apart (clear {fmt(spacing - HAND_W)}), up {fmt(
					mid.Y - head.Y
				)}, ahead {fmt(head.Z - mid.Z)} of the head centre`
			)
			expect.truthy(spacing >= 2.0 and spacing <= 2.6, `hands {fmt(spacing)} apart`)
			expect.truthy(spacing - HAND_W < 1.875, "clear gap under the ball")
			expect.truthy(mid.Y - head.Y >= 0.4 and mid.Y - head.Y <= 1.0, "hands above the head centre")
			expect.truthy(head.Z - mid.Z > 0.3, "hands in front of the head")
			expect.near(180 - (c.LeftElbow.pitch or 0), 140, 1e-9, "elbow 140 at contact [RHG]")
			local fl, fr = kneeFrac(c)
			print(`    knee extension at contact: {fmt(fl)} / {fmt(fr)} of SetReady -> SetExtend`)
			for _, f in { fl, fr } do
				expect.truthy(f >= 0.75 and f <= 0.9, `knees {fmt(f)} of the extension (~80 %)`)
			end
			local r = RigFK.fk(expand("SetReady"))
			for _, side in { "Left", "Right" } do
				local d = sole(rig, side).Y - sole(r, side).Y
				print(`    {side} sole vs SetReady: {fmt(d)}`)
				expect.truthy(math.abs(d) <= 0.02, `{side} sole {fmt(d)} off SetReady's`)
			end
			local guards = PoseGuard.check(rig)
			expect.equal(#guards, 0, `PoseGuard: {table.concat(guards, "; ")}`)
		end
	)

	test(
		"T-210 part A row 2: the drive is at full weight on the touch (ContactSnap clock, 30 / 60 / 144)",
		function()
			local p = params()
			local full = p.Lead / p.MaxRate
			local worstFull, worstLate, n = math.huge, math.huge, 0
			for _, fps in FPS_SET do
				local dt = 1 / fps
				for _, T in { 0.3, 0.5, 0.7 } do
					for _, phase in { 0, 0.25, 0.5, 0.75 } do
						local ws, wTouch, seen = run(fps, T, phase)
						n += 1
						expect.truthy(seen > 0, "the prediction was seen")
						if seen >= full - 1e-9 then
							worstFull = math.min(worstFull, wTouch)
							expect.near(
								wTouch,
								1,
								1e-9,
								`{fps} fps T {T} phase {phase}: first seen {fmt(seen)} out`
							)
						else
							worstLate = math.min(worstLate, wTouch)
							expect.near(wTouch, seen * p.MaxRate / p.Lead, 1e-9, `late start {fmt(seen)}`)
						end
						for i = 2, #ws do
							local d = ws[i] - ws[i - 1]
							expect.truthy(d >= -1e-12, `{fps} fps: the weight fell while predicted`)
							expect.truthy(
								d <= p.MaxRate * dt / p.Lead + 1e-9,
								`{fps} fps: rose {fmt(d)} in a frame`
							)
						end
					end
				end
			end
			-- the first prediction at exactly 0.08 / 0.05 s (a fast ball or a late re-aim)
			for _, first in { 0.1, 0.08, 0.076, 0.05 } do
				local s = SetDrive.observe(nil, first, 0, p) :: SetDrive.State
				local w = SetDrive.weight(s, first, p)
				local want = math.min(first * p.MaxRate / p.Lead, 1)
				print(`    first seen {first} s out: weight {fmt(w)} on the touch`)
				expect.near(w, if first >= full then 1 else want, 1e-9, `first seen {first}`)
				expect.near(
					ContactSnap.miss(p.Lead, first, s.rate),
					if first >= full then 0 else p.Lead / p.MaxRate - first,
					1e-9,
					"ContactSnap.miss"
				)
			end
			print(`    {n} runs; full on the touch: min {fmt(worstFull)}; late starts: min {fmt(worstLate)}`)
		end
	)

	test(
		"T-210 part A row 3: a lost prediction lets go over Release, a new one starts from the drawn weight",
		function()
			local p = params()
			-- drive half-way, then lose it
			local s = SetDrive.observe(nil, 0.1, 0, p) :: SetDrive.State
			local w = SetDrive.weight(s, 0.05, p)
			expect.near(w, 0.5, 1e-9, "half-way at 0.05")
			local lost = SetDrive.observe(s, nil, 0.05, p) :: SetDrive.State
			expect.truthy(lost ~= nil and lost.lostAt == 0.05, "releasing")
			expect.near(SetDrive.weight(lost, 0.05, p), 0.5, 1e-9, "no jump at the loss")
			local t, last = 0.05, 0.5
			local cur: SetDrive.State? = lost
			while cur do
				t += 1 / 60
				local wt = SetDrive.weight(cur, t, p)
				expect.truthy(wt <= last + 1e-12, "falls")
				expect.truthy(last - wt <= (1 / 60) / p.Release + 1e-9, "at most dt / Release a frame")
				last = wt
				cur = SetDrive.observe(cur, nil, t, p)
			end
			expect.near(last, 0, 1e-9, "released to 0")
			expect.truthy(t - 0.05 <= 0.5 * p.Release + 1 / 60 + 1e-9, "within Release x the weight")
			-- re-acquired mid-release: starts from the drawn weight
			local r1 = SetDrive.observe(lost, nil, 0.08, p) :: SetDrive.State
			local wr = SetDrive.weight(r1, 0.08, p)
			local again = SetDrive.observe(r1, 0.1, 0.08, p) :: SetDrive.State
			expect.near(SetDrive.weight(again, 0.08, p), wr, 1e-9, "no jump on the new prediction")
			expect.near(SetDrive.weight(again, 0.18, p), 1, 1e-9, "full on the new touch")
			-- bad input starts nothing
			for _, bad in { 0.2, 0 / 0, math.huge, -math.huge } do
				expect.equal(SetDrive.observe(nil, bad, 0, p), nil, `observe {bad}`)
			end
			expect.equal(SetDrive.observe(nil, nil, 0, p), nil, "observe nil")
			expect.equal(SetDrive.weight(nil, 0, p), 0, "no state")
		end
	)

	test(
		"T-210 part A row 4: the drawn layer keeps the feet, extends the knees, <= 720 deg/s (30 / 60 / 144)",
		function()
			local hold = expand("SetReady")
			local base = PoseMath.anklePoints(hold, LEG.hipHalf, LEG.thigh, LEG.shin)
			local worstFoot = 0
			for _, w in { 0, 0.25, 0.5, 0.75, 1 } do
				local p = layer(hold, w, false)
				local a = PoseMath.anklePoints(p, LEG.hipHalf, LEG.thigh, LEG.shin)
				for _, side in { "Left", "Right" } do
					worstFoot = math.max(worstFoot, ((a :: any)[side] - (base :: any)[side]).Magnitude)
				end
				local guards = PoseGuard.check((RigFK.fk(p)))
				expect.equal(#guards, 0, `PoseGuard at w {w}: {table.concat(guards, "; ")}`)
			end
			print(`    ankles off the hold's: {string.format("%.5f", worstFoot)}`)
			expect.truthy(worstFoot <= 1e-3, `ankles moved {fmt(worstFoot)}`)
			local noPin = layer(hold, 1, false, true)
			local np = PoseMath.anklePoints(noPin, LEG.hipHalf, LEG.thigh, LEG.shin)
			local slide = math.max((np.Left - base.Left).Magnitude, (np.Right - base.Right).Magnitude)
			print(`    without the re-pin the ankles would move {fmt(slide)}`)
			local full = layer(hold, 1, false)
			local fl, fr = kneeFrac(full)
			print(`    knees at full weight (re-pinned): {fmt(fl)} / {fmt(fr)} of the extension`)
			expect.truthy(fl >= 0.75 and fr >= 0.75, "knees >= 75 % extended on the touch")
			-- the drive in time: Lead s at the fastest rate (MaxRate), every fps
			local pr = params()
			for _, fps in FPS_SET do
				local dt = 1 / fps
				local s = SetDrive.observe(nil, pr.Lead / pr.MaxRate, 0, pr)
				local prev = layer(hold, 0, false)
				local worst, at = 0, ""
				local t = 0
				while t < pr.Lead do
					t += dt
					local cur = layer(hold, SetDrive.weight(s, t, pr), false)
					local d, j = maxStep(prev, cur)
					if d > worst then
						worst, at = d, j
					end
					prev = cur
				end
				print(`    {fps} fps: worst {fmt(worst * fps)} deg/s ({at})`)
				expect.truthy(worst * fps <= RATE_BAR, `{fps} fps: {at} {fmt(worst * fps)} deg/s`)
			end
			-- in the air: the legs keep SetReadyAir's hang
			local air = expand("SetReadyAir")
			local a1 = layer(air, 1, true)
			for _, name in PoseMath.Joints do
				if not (PoseMath.UpperBody :: any)[name] or name == "Root" then
					local x: any, y: any = air[name] or {}, a1[name] or {}
					for _, axis in { "pitch", "yaw", "roll" } do
						expect.near(y[axis] or 0, x[axis] or 0, 1e-12, `air {name}.{axis}`)
					end
				end
			end
			expect.truthy(maxStep(air, a1) > 5, "the air arms move to the contact window")
		end
	)

	test(
		"T-210 part A row 5: Set / BackSet keys 0 / 0.06 / 0.20 / 0.55; the shot from SetContact <= 720 deg/s",
		function()
			for _, name in { "Set", "BackSet" } do
				local keys = SHOTS[name].Keys
				local ts = {}
				for i, k in keys do
					ts[i] = k.t
				end
				expect.equal(table.concat(ts, " / "), "0 / 0.06 / 0.2 / 0.55", `{name} keys`)
			end
			-- the extension segment from the driven pose: SetContact -> SetExtend over 0.06 (Linear; Delays / Ends shorten
			-- the arms' window to 0.05 / 0.035 s)
			local c, e = expand("SetContact"), expand("SetExtend")
			local delays = SHOTS.Set.Delays
			local worst, at = 0, ""
			for _, name in PoseMath.Joints do
				local x: any, y: any = c[name] or {}, e[name] or {}
				local group = if string.find(name, "Shoulder")
					then "Shoulders"
					elseif string.find(name, "Elbow") then "Elbows"
					elseif string.find(name, "Wrist") then "Wrists"
					else nil
				local window = 0.06 - (if group then delays[group] or 0 else 0)
				for _, axis in { "pitch", "yaw", "roll" } do
					local rate = math.abs((y[axis] or 0) - (x[axis] or 0)) / window
					if rate > worst then
						worst, at = rate, `{name}.{axis}`
					end
				end
			end
			local r = expand("SetReady")
			local old = 0
			for _, name in { "LeftElbow", "RightElbow" } do
				old = math.max(
					old,
					math.abs((e[name].pitch or 0) - (r[name].pitch or 0)) / (0.06 - delays.Elbows)
				)
			end
			print(
				`    SetContact -> SetExtend: worst {fmt(worst)} deg/s ({at}); from SetReady the elbows were {fmt(
					old
				)}`
			)
			expect.truthy(worst <= RATE_BAR, `{at} {fmt(worst)} deg/s`)
		end
	)

	test(
		"T-210 part A row 6: the wiring (holdTarget, layer order, observe, the touch, checkpoint, Tune)",
		function()
			local src = fs.readFile("src/client/Controllers/BodyAnimator.luau")
			local function has(needle: string, what: string)
				expect.truthy(string.find(src, needle, 1, true) ~= nil, what)
			end
			has(
				'return "SetReadyAir", { pose = POSES.SetReadyAir, w = 1 }, false',
				"holdTarget: SetReadyAir in the air"
			)
			local ack = string.find(src, "hold = pressAckLayer(st, hold, now)", 1, true)
			local drive = string.find(src, "hold = setDriveLayer(st, hold, name, airborne, now)", 1, true)
			local stHold = string.find(src, "\tst.hold = hold\n", 1, true)
			expect.truthy(
				ack and drive and stHold and ack < drive and drive < stHold,
				"setDriveLayer after pressAck, before st.hold"
			)
			has('if mode == "Set" then', "observe in the Set mode only")
			has("st.setDrive = SetDrive.observe(st.setDrive, setTau, now, setDriveParams())", "observe")
			has(
				'if name == "Set" or name == "BackSet" then\n\t\tst.setDrive = nil',
				"the touch drops the drive"
			)
			has('"setDrive", -- T-210 part A', "replay checkpoint list")
			has(
				'PoseMath.feetPin(hold.pose, Tune.get("Anim.FootPin.Reach"), HIP_HALF_WIDTH, st.thigh, st.shin)',
				"re-pin"
			)
			local arm = fs.readFile("src/shared/ArmReach.luau")
			expect.truthy(
				string.find(arm, 'SetReadyAir = "Set"', 1, true) ~= nil,
				"ArmReach: SetReadyAir waits for a set"
			)
			expect.equal(ANIM.SetDrive, 1, "Anim.SetDrive on")
			local found = false
			for _, e in TuneList.Entries do
				if type(e) == "table" and e.path == "Anim.SetDrive" then
					found = true
					expect.equal(e.min, 0, "min")
					expect.equal(e.max, 1, "max")
				end
			end
			expect.truthy(found, "Anim.SetDrive is listed")
		end
	)
end
