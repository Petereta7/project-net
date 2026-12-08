--!strict
-- CameraMath (T-028): required cases from the task.

local CameraMath = require("../src/shared/CameraMath")
local Config = require("../src/shared/Config")
local expect = require("./expect")

local FOCUS = Vector3.new(0, 5, 0)
local EPS = 1e-4

return function(test)
	test("yaw 0: camera behind (+Z) and right, looking -Z", function()
		expect.vecNear(CameraMath.desiredPosition(FOCUS, 0, 0, 12, 1.5), Vector3.new(1.5, 5, 12), EPS)
		expect.vecNear(CameraMath.lookVector(0, 0), Vector3.new(0, 0, -1), EPS)
	end)

	test("yaw 90: looking -X", function()
		expect.vecNear(CameraMath.desiredPosition(FOCUS, 90, 0, 12, 1.5), Vector3.new(12, 5, -1.5), EPS)
		expect.vecNear(CameraMath.lookVector(90, 0), Vector3.new(-1, 0, 0), EPS)
	end)

	test("looking up puts the camera below the focus", function()
		expect.vecNear(CameraMath.desiredPosition(FOCUS, 0, 30, 12, 0), Vector3.new(0, -1, 10.3923), EPS)
	end)

	test("lookVector(30, -20) matches the formula and rotation().LookVector", function()
		local look = CameraMath.lookVector(30, -20)
		expect.vecNear(look, Vector3.new(-0.4698, -0.3420, -0.8138), EPS)
		expect.vecNear(CameraMath.rotation(30, -20).LookVector, look, 1e-6)
	end)

	test("applyDelta turns and clamps pitch", function()
		local yaw, pitch = CameraMath.applyDelta(0, 0, 100, 50, 0.2, 0.2, 80)
		expect.near(yaw, -20, 1e-9)
		expect.near(pitch, -10, 1e-9)
		yaw, pitch = CameraMath.applyDelta(0, 75, 0, -100, 0.2, 0.2, 80)
		expect.near(yaw, 0, 1e-9)
		expect.near(pitch, 80, 1e-9, "clamped")
	end)

	test("pullIn: no hit, hit 8, hit 0.6 (min distance)", function()
		local desired = Vector3.new(0, 5, 12)
		expect.vecNear(CameraMath.pullIn(FOCUS, desired, nil, 0.5, 1), desired, 1e-9)
		expect.vecNear(CameraMath.pullIn(FOCUS, desired, 8, 0.5, 1), Vector3.new(0, 5, 7.5), 1e-9)
		expect.vecNear(CameraMath.pullIn(FOCUS, desired, 0.6, 0.5, 1), Vector3.new(0, 5, 1), 1e-9)
	end)

	test("yawFromLook and round trip", function()
		expect.near(CameraMath.yawFromLook(Vector3.new(-1, 0, 0)), 90, 1e-9)
		expect.near(CameraMath.yawFromLook(Vector3.new(0, 0, -1)), 0, 1e-9)
		local v = Vector3.new(0.6, 0, 0.8)
		expect.vecNear(CameraMath.lookVector(CameraMath.yawFromLook(v), 0), v, 1e-9)
	end)

	test("T-039 zoom: multiplicative, clamped, at least 1 stud per notch", function()
		expect.near(CameraMath.zoom(12, 1), 13.8, EPS)
		expect.near(CameraMath.zoom(12, -1), 10.4348, EPS)
		expect.near(CameraMath.zoom(390, 1), 400, EPS, "clamped to MaxZoom")
		expect.near(CameraMath.zoom(6.5, -1), 6, EPS, "clamped to MinZoom")
		expect.near(CameraMath.zoom(6, 3), 9.1253, EPS)
		expect.near(CameraMath.zoom(6, 1), 7, EPS, "6.9 is < 1 stud away -> 1 stud")
		expect.near(CameraMath.zoom(7, -1), 6, EPS, "7 / 1.15 = 6.09 is < 1 stud away -> 6")
		expect.near(CameraMath.zoom(12, 0), 12, EPS)
	end)
	test("T-042: sensitivity 2 doubles the yaw delta; invert Y flips the pitch sign", function()
		local y1, p1 = CameraMath.settingsRates(0.36, 0.27, 1, false)
		local y2, p2 = CameraMath.settingsRates(0.36, 0.27, 2, false)
		local yaw1 = CameraMath.applyDelta(0, 0, 10, 0, y1, p1, 80)
		local yaw2 = CameraMath.applyDelta(0, 0, 10, 0, y2, p2, 80)
		expect.near(yaw1, -3.6, EPS)
		expect.near(yaw2, 2 * yaw1, EPS)
		local _, pitchNormal = CameraMath.applyDelta(0, 0, 0, 10, y1, p1, 80)
		local yi, pi = CameraMath.settingsRates(0.36, 0.27, 1, true)
		local _, pitchInverted = CameraMath.applyDelta(0, 0, 0, 10, yi, pi, 80)
		expect.near(pitchNormal, -2.7, EPS, "mouse down looks down")
		expect.near(pitchInverted, 2.7, EPS, "inverted: mouse down looks up")
		expect.near(yi, y1, EPS, "invert leaves yaw alone")
	end)
	-- T-187 item 3. Mutation notes: aimFrame returning `current` -> the kick-on row differs from kick-off; viewportRay
	-- without the aspect factor -> the corner row fails; ignoring `fovDeg` -> the FOV-punch row fails.
	test(
		"T-187: viewportRay = the pinhole ray (centre = look; edges at the vertical FOV, aspect-scaled)",
		function()
			local frame = CFrame.new(1, 2, 3) * CameraMath.rotation(30, -10)
			local vp = Vector2.new(1600, 900)
			expect.vecNear(CameraMath.viewportRay(frame, 70, vp, 800, 450), frame.LookVector, 1e-6, "centre")
			local top = frame:VectorToObjectSpace(CameraMath.viewportRay(frame, 70, vp, 800, 0))
			expect.near(math.deg(math.atan2(top.Y, -top.Z)), 35, 1e-4, "top edge = fov / 2")
			local right = frame:VectorToObjectSpace(CameraMath.viewportRay(frame, 70, vp, 1600, 450))
			expect.near(right.X / -right.Z, math.tan(math.rad(35)) * 1600 / 900, 1e-6, "right edge x aspect")
			expect.vecNear(
				CameraMath.viewportRay(frame, 70, Vector2.zero, 5, 5),
				frame.LookVector,
				1e-9,
				"no viewport"
			)
		end
	)

	test("T-187: the cursor aim is identical with the spike kick on and off", function()
		local unshaken = CFrame.new(0, 10, 20) * CameraMath.rotation(15, -12)
		local vp = Vector2.new(1280, 720)
		local off =
			CameraMath.viewportRay(CameraMath.aimFrame(unshaken, unshaken, unshaken), 70, vp, 900, 200)
		for _, age in { 0, 0.03, 0.08 } do
			local kicked = unshaken * CameraMath.kick(age, 1, true)
			if age == 0 then
				expect.truthy(kicked ~= unshaken, "the kick moves the camera")
			end
			local on = CameraMath.viewportRay(CameraMath.aimFrame(kicked, kicked, unshaken), 70, vp, 900, 200)
			expect.vecNear(on, off, 1e-9, `kick age {age}`)
		end
		-- an FOV punch changes the camera's FieldOfView; GetAim passes the base FOV (the setting), so the aim holds
		expect.truthy(
			(CameraMath.viewportRay(unshaken, 85, vp, 900, 200) - off).Magnitude > 1e-3,
			"a different FOV would bend it (control)"
		)
	end)

	test("T-187: aimFrame uses the camera as is once something else moved it", function()
		local ours = CFrame.new(0, 5, 0)
		local free = CFrame.new(0, 5, 0) * CFrame.Angles(0.1, 0, 0)
		local other = CFrame.new(9, 9, 9)
		expect.equal(CameraMath.aimFrame(other, ours, free), other, "the map / replay / Roblox camera")
		expect.equal(CameraMath.aimFrame(ours, nil, nil), ours, "nothing written yet")
		expect.equal(CameraMath.aimFrame(ours, ours, free), free, "our write: the kick-free frame")
	end)
	-- T-189 part 0: trauma shake, FOV punch, action trauma. Mutation notes: trauma instead of trauma^2 -> the 0.5 row
	-- (0.25 x) fails; a per-frame random draw instead of the noise -> the common-time and 144-vs-30 smoothness rows fail;
	-- dropping the caps' clamp (trauma 2) -> the cap row fails; shaken() returning the shaken frame as the aim -> the
	-- aim-identical row fails; decay without the max(0) -> the zero-by-0.35 s row fails; the FOV cap dropped -> the
	-- MaxDeg row fails.
	local SHAKE = Config.CameraFeel.Shake
	local function run(
		fps: number,
		seconds: number
	): { { t: number, p: number, y: number, r: number, tr: number } }
		local out = {}
		local tr = CameraMath.addTrauma(0, 1)
		local dt = 1 / fps
		for i = 0, math.floor(seconds * fps + 0.5) do
			local t = i * dt
			local p, y, r = CameraMath.shakeAngles(tr, t)
			table.insert(out, { t = t, p = p, y = y, r = r, tr = tr })
			tr = CameraMath.decayTrauma(tr, dt)
		end
		return out
	end

	test(
		"T-189: the shake stays under the comfort caps and is gone by 0.35 s at 30 / 60 / 144 fps",
		function()
			expect.truthy(
				SHAKE.PitchDeg <= 1.5 and SHAKE.YawDeg <= 1.5 and SHAKE.RollDeg <= 0.8,
				"Config caps (§4)"
			)
			expect.truthy(
				SHAKE.Frequency >= 15 and SHAKE.Frequency <= 20 and SHAKE.Decay >= 3,
				"noise 15-20 Hz, decay >= 3/s"
			)
			for _, fps in { 30, 60, 144 } do
				local peakP, peakR = 0, 0
				for _, f in run(fps, 0.5) do
					expect.truthy(math.abs(f.p) <= SHAKE.PitchDeg + 1e-9, `{fps} fps pitch {f.p} at {f.t}`)
					expect.truthy(math.abs(f.y) <= SHAKE.YawDeg + 1e-9, `{fps} fps yaw`)
					expect.truthy(math.abs(f.r) <= SHAKE.RollDeg + 1e-9, `{fps} fps roll`)
					peakP = math.max(peakP, math.abs(f.p))
					peakR = math.max(peakR, math.abs(f.r))
					if f.t >= 0.35 then
						expect.equal(f.tr, 0, `{fps} fps trauma gone at {f.t}`)
						expect.equal(f.p + f.y + f.r, 0, `{fps} fps still at {f.t}`)
					end
				end
				expect.truthy(peakP > 0.1 and peakR > 0.05, `{fps} fps: it does shake ({peakP}, {peakR})`)
			end
			-- trauma 2 is still capped at 1; held trauma 1 never exceeds the caps over 2 s
			for i = 0, 2000 do
				local p, y, r = CameraMath.shakeAngles(2, i / 1000)
				expect.truthy(
					math.abs(p) <= SHAKE.PitchDeg
						and math.abs(y) <= SHAKE.YawDeg
						and math.abs(r) <= SHAKE.RollDeg,
					"cap"
				)
			end
		end
	)

	test(
		"T-189: the shake is a function of time, the same on any frame rate, and smooth (no per-frame jitter)",
		function()
			local a, b, c = run(30, 0.5), run(60, 0.5), run(144, 0.5)
			-- common sample times: every 1/6 s is a frame at 30, 60 and 144 fps
			for k = 0, 2 do
				local fa, fb, fc = a[5 * k + 1], b[10 * k + 1], c[24 * k + 1]
				expect.near(fa.t, fc.t, 1e-9, "same instant")
				expect.near(fa.p, fb.p, 1e-9, `30 vs 60 pitch at {fa.t}`)
				expect.near(fa.p, fc.p, 1e-9, `30 vs 144 pitch at {fa.t}`)
				expect.near(fa.r, fc.r, 1e-9, `30 vs 144 roll at {fa.t}`)
			end
			-- trauma held at 1: the largest frame-to-frame step shrinks with dt (a random draw per frame would not)
			local function maxStep(fps: number): number
				local m, last = 0, nil
				for i = 0, fps do
					local p = CameraMath.shakeAngles(1, i / fps)
					if last then
						m = math.max(m, math.abs(p - last))
					end
					last = p
				end
				return m
			end
			local s30, s144 = maxStep(30), maxStep(144)
			expect.truthy(s144 < 0.4 * s30, `144 fps step {s144} vs 30 fps {s30}`)
			expect.equal(
				(CameraMath.shakeAngles(1, 0.123)),
				(CameraMath.shakeAngles(1, 0.123)),
				"deterministic"
			)
			for i = -50, 50 do
				local n = CameraMath.noise(i * 0.173)
				expect.truthy(n >= -1 and n <= 1, "noise in [-1, 1]")
			end
			expect.equal(CameraMath.noise(3), 0, "0 at integers")
		end
	)

	test("T-189: shake = trauma^2 x the caps x the setting; 0 trauma or 0 % is the identity", function()
		for _, t in { 0.05, 0.11, 0.27 } do
			local p1, y1, r1 = CameraMath.shakeAngles(1, t)
			local p5, y5, r5 = CameraMath.shakeAngles(0.5, t)
			expect.near(p5, 0.25 * p1, 1e-12, "pitch")
			expect.near(y5, 0.25 * y1, 1e-12, "yaw")
			expect.near(r5, 0.25 * r1, 1e-12, "roll")
			local ph = CameraMath.shakeAngles(1, t, 0.5)
			expect.near(ph, 0.5 * p1, 1e-12, "50 % setting")
		end
		expect.equal(CameraMath.shake(0, 0.2), CFrame.identity, "no trauma")
		expect.equal(CameraMath.shake(1, 0.2, 0), CFrame.identity, "setting 0 %")
		expect.equal(CameraMath.shake(0 / 0, 0.2), CFrame.identity, "NaN trauma")
		local cf = CameraMath.shake(1, 0.21)
		expect.vecNear(cf.Position, Vector3.zero, 1e-12, "rotation only, no translation")
		local p, y, r = CameraMath.shakeAngles(1, 0.21)
		local ex, ey, ez = cf:ToOrientation()
		expect.near(math.deg(ex), p, 1e-6, "pitch")
		expect.near(math.deg(ey), y, 1e-6, "yaw")
		expect.near(math.deg(ez), r, 1e-6, "roll")
	end)

	test("T-189: the cursor aim is identical with the shake on and off (shaken + aimFrame)", function()
		local base = CFrame.new(0, 10, 20) * CameraMath.rotation(15, -12)
		local vp = Vector2.new(1280, 720)
		local off = CameraMath.viewportRay(CameraMath.aimFrame(base, base, base), 70, vp, 900, 200)
		local moved = 0
		for i = 0, 30 do
			local t = i / 60
			local rendered, aim = CameraMath.shaken(base, 1, t)
			if rendered ~= base then
				moved += 1
			end
			local on = CameraMath.viewportRay(CameraMath.aimFrame(rendered, rendered, aim), 70, vp, 900, 200)
			expect.vecNear(on, off, 1e-9, `t {t}`)
			-- with a kick on top as well
			local kicked = base * CameraMath.kick(t, 1, true)
			local r2, a2 = CameraMath.shaken(kicked, 1, t)
			local on2 = CameraMath.viewportRay(
				CameraMath.aimFrame(r2, r2, CameraMath.aimFrame(a2, kicked, base)),
				70,
				vp,
				900,
				200
			)
			expect.vecNear(on2, off, 1e-9, `kick + shake t {t}`)
		end
		expect.truthy(moved >= 28, `the shake moves the drawn camera ({moved} of 31 frames)`)
		-- control: aiming from the shaken frame would bend it
		local rendered = CameraMath.shaken(base, 1, 0.21)
		expect.truthy((CameraMath.viewportRay(rendered, 70, vp, 900, 200) - off).Magnitude > 1e-4, "control")
	end)

	test("T-189: trauma adds up to 1 and decays linearly at Decay / s", function()
		expect.near(CameraMath.addTrauma(0.3, 0.35), 0.65, 1e-12)
		expect.equal(CameraMath.addTrauma(0.8, 0.35), 1, "capped")
		expect.equal(CameraMath.addTrauma(-1, 0.1), 0.1, "never below 0")
		expect.equal(CameraMath.addTrauma(0.4, -1), 0.4, "a negative add is ignored")
		expect.near(CameraMath.decayTrauma(1, 0.1), 1 - SHAKE.Decay * 0.1, 1e-12)
		expect.equal(CameraMath.decayTrauma(0.1, 1), 0, "floored at 0")
		expect.equal(CameraMath.decayTrauma(0.5, -1), 0.5, "negative dt")
	end)

	test("T-189: per-action trauma (§3 table)", function()
		local tr = Config.CameraFeel.Trauma
		expect.near(CameraMath.actionTrauma("Receive", nil, 30), tr.Receive, 1e-12, "soft receive")
		expect.near(CameraMath.actionTrauma("Receive", nil, 120), tr.Dig, 1e-12, "hard dig")
		expect.near(CameraMath.actionTrauma("Receive", nil, 70), (tr.Receive + tr.Dig) / 2, 1e-12, "between")
		expect.near(CameraMath.actionTrauma("Block", nil, nil, true), 0.35, 1e-12, "stuff")
		expect.near(CameraMath.actionTrauma("Block"), 0.15, 1e-12, "touch")
		expect.near(CameraMath.actionTrauma("Dive"), 0.15, 1e-12, "dive")
		expect.near(CameraMath.actionTrauma("Spike", 0.5), 0.15, 1e-12, "soft spike")
		expect.near(CameraMath.actionTrauma("Spike", 1), 0.45, 1e-12, "heavy spike 0.2 + 0.25")
		expect.near(CameraMath.actionTrauma("Spike", 1, nil, nil, true), 0.36, 1e-12, "jump serve x 0.8")
		for _, k in { "Set", "Feint", "Serve", "Toss" } do
			expect.equal(CameraMath.actionTrauma(k, 1, 100), 0, k)
		end
		local last = 0
		for i = 0, 10 do
			local v = CameraMath.actionTrauma("Spike", i / 10)
			expect.truthy(v >= last and v <= 1, "spike trauma rises with power")
			last = v
		end
	end)

	test("T-189: FOV punch: + 2 deg x p over 40 ms out / 180 ms back, capped, base FOV outside", function()
		local f = Config.CameraFeel.Fov
		expect.truthy(f.MaxDeg <= 3 and f.Rise + f.Fall <= 0.25, "§4 caps")
		expect.equal(CameraMath.fovPunch(70, 0.02, 0.5), 70, "below MinPower")
		expect.equal(CameraMath.fovPunch(70, -0.01, 1), 70, "before the contact")
		expect.equal(CameraMath.fovPunch(70, f.Rise + f.Fall, 1), 70, "over")
		expect.near(CameraMath.fovPunch(70, f.Rise, 1), 72, 1e-9, "peak at p 1")
		expect.near(CameraMath.fovPunch(70, f.Rise / 2, 1), 71, 1e-9, "half way up")
		expect.near(CameraMath.fovPunch(70, f.Rise, 1, 0.5), 71, 1e-9, "50 % setting")
		expect.truthy(
			CameraMath.fovPunch(70, f.Rise + 0.09, 1) < CameraMath.fovPunch(70, f.Rise + 0.03, 1),
			"eases back"
		)
		local big = table.clone(f)
		big.PerPowerDeg = 9
		expect.near(CameraMath.fovPunch(70, f.Rise, 1, 1, big), 70 + f.MaxDeg, 1e-9, "MaxDeg cap")
	end)

	-- T-189 part C: the controller's composition, the Screen effects scale, push kicks, never zoom in. Mutation notes:
	-- compose returning `rendered` as the aim -> the aim row; pushKick pitching down -> the sign row; pushDegrees giving a
	-- soft receive a kick (u instead of the smoothstep at 50) -> the dig row; fovPunch without the max(0) guard -> the
	-- zoom-in row; screenScale treating nil as 0 -> the scale row; landTrauma ignoring the distance -> the land row.
	test("T-189 C: aim identical with spike kick + push + shake on (compose) at 30 / 60 / 144 fps", function()
		local base = CFrame.new(4, 9, 18) * CameraMath.rotation(-25, -8)
		local vp = Vector2.new(1920, 1080)
		local off = CameraMath.viewportRay(base, 70, vp, 1300, 400)
		for _, fps in { 30, 60, 144 } do
			local moved = 0
			for i = 0, math.ceil(0.3 * fps) do
				local t = i / fps
				local effects = {
					CameraMath.kick(t, 1, true),
					CameraMath.pushKick(t, Config.CameraFeel.Push.StuffDeg, 1),
					CameraMath.shake(1, t, 1),
				}
				local rendered, aim = CameraMath.compose(base, effects)
				if rendered ~= base then
					moved += 1
				end
				-- the controller writes `rendered`, keeps `aim` as the kick-free frame; GetAim = aimFrame + viewportRay
				local on =
					CameraMath.viewportRay(CameraMath.aimFrame(rendered, rendered, aim), 70, vp, 1300, 400)
				expect.vecNear(on, off, 1e-9, `{fps} fps frame {i}`)
				expect.vecNear(rendered.Position, base.Position, 1e-9, "rotation only")
			end
			expect.truthy(moved >= 0.3 * fps * 0.8, `{fps} fps: the drawn camera moves ({moved})`)
		end
		local r0 = CameraMath.compose(base, {
			CameraMath.kick(0, 1 * 0, false),
			CameraMath.pushKick(0, 0.8, 0),
			CameraMath.shake(1, 0.1, 0),
		})
		expect.truthy(r0 == base, "Screen effects 0 %: nothing moves")
	end)

	test("T-189 C: Screen effects % -> scale", function()
		expect.equal(CameraMath.screenScale(100), 1)
		expect.equal(CameraMath.screenScale(0), 0)
		expect.equal(CameraMath.screenScale(35), 0.35)
		expect.equal(CameraMath.screenScale(250), 1, "clamped")
		expect.equal(CameraMath.screenScale(-5), 0, "clamped")
		expect.equal(CameraMath.screenScale(nil), 1, "missing = the default 100 %")
		expect.equal(CameraMath.screenScale(true), 1, "an old boolean = the default")
		expect.equal(CameraMath.screenScale(0 / 0), 0, "NaN = none")
		expect.equal(Config.Settings.Defaults.ScreenEffects, 100, "default ON (human 7:20 AM: subtle and ON)")
	end)

	test("T-189 C: push kick pitches the view up / back, eases out over Push.Decay, x scale", function()
		local push = Config.CameraFeel.Push
		local function pitchOf(cf: CFrame): number
			local rx = cf:ToOrientation()
			return math.deg(rx)
		end
		expect.near(
			pitchOf(CameraMath.pushKick(0, push.StuffDeg, 1)),
			push.StuffDeg,
			1e-6,
			"full at the touch"
		)
		expect.truthy(pitchOf(CameraMath.pushKick(0, push.StuffDeg, 1)) > 0, "up / back, never down")
		expect.near(pitchOf(CameraMath.pushKick(0, push.StuffDeg, 0.5)), push.StuffDeg / 2, 1e-6, "x scale")
		local half = push.Decay / 2
		expect.near(pitchOf(CameraMath.pushKick(half, 1, 1)), 0.25, 1e-6, "(1 - 0.5)^2")
		expect.truthy(CameraMath.pushKick(push.Decay, 1, 1) == CFrame.identity, "over")
		expect.truthy(CameraMath.pushKick(-0.01, 1, 1) == CFrame.identity, "before")
		expect.truthy(CameraMath.pushKick(0, -1, 1) == CFrame.identity, "a negative angle adds nothing")
		expect.truthy(CameraMath.pushKick(0 / 0, 1, 1) == CFrame.identity, "NaN age")
		expect.vecNear(CameraMath.pushKick(0.01, 1, 1).Position, Vector3.zero, 1e-12, "no translation")
		expect.truthy(push.StuffDeg <= 0.8 and push.DigDeg <= 0.5, "the case-study caps")
	end)

	test("T-189 C: push angles: stuff 0.8, hard dig 0.5 x the receive weight, soft balls none", function()
		local push = Config.CameraFeel.Push
		local inc = Config.Feedback.Tiers.Incoming
		expect.equal(CameraMath.pushDegrees("Block", nil, true), push.StuffDeg, "own stuff")
		expect.equal(CameraMath.pushDegrees("Block", 120, false), 0, "block touch")
		expect.equal(CameraMath.pushDegrees("Receive", inc.SoftSpeed, false), 0, "soft receive")
		expect.equal(CameraMath.pushDegrees("Receive", 20, false), 0, "very soft")
		expect.equal(CameraMath.pushDegrees("Receive", inc.HardSpeed, false), push.DigDeg, "hard")
		expect.equal(CameraMath.pushDegrees("Dive", 200, false), push.DigDeg, "hard dive")
		expect.near(
			CameraMath.pushDegrees("Receive", (inc.SoftSpeed + inc.HardSpeed) / 2),
			push.DigDeg / 2,
			1e-9,
			"mid"
		)
		expect.truthy(
			CameraMath.pushDegrees("Receive", inc.SoftSpeed + 4) < push.DigDeg * 0.1,
			"the smoothstep: barely anything just above soft"
		)
		expect.equal(CameraMath.pushDegrees("Receive", nil), 0, "unknown incoming")
		expect.equal(CameraMath.pushDegrees("Spike", 120, true), 0, "a spike pushes nothing")
	end)

	test("T-189 C: the FOV punch never zooms in", function()
		local f = Config.CameraFeel.Fov
		local neg = table.clone(f)
		neg.PerPowerDeg = -4
		for i = 0, 30 do
			local age = (i - 2) / 100
			for _, p in { -1, 0, 0.7, 1, 2 } do
				for _, sc in { -1, 0, 0.5, 1, 3 } do
					expect.truthy(CameraMath.fovPunch(70, age, p, sc) >= 70, `age {age} p {p} scale {sc}`)
				end
				expect.truthy(CameraMath.fovPunch(70, age, p, 1, neg) >= 70, `negative tune age {age} p {p}`)
			end
		end
		expect.equal(CameraMath.fovPunch(70, f.Rise, 1, 0 / 0), 70, "NaN scale")
	end)

	test("T-189 C: a heavy spike landing within KillNearDistance adds KillNear, else nothing", function()
		local tr = Config.CameraFeel.Trauma
		local heavy = Config.Feedback.Tiers.HeavyPower
		expect.equal(CameraMath.landTrauma("Spike", 1, tr.KillNearDistance), tr.KillNear, "at the edge")
		expect.equal(CameraMath.landTrauma("Spike", heavy, 2), tr.KillNear, "heavy")
		expect.equal(CameraMath.landTrauma("Spike", 1, tr.KillNearDistance + 0.01), 0, "too far")
		expect.equal(CameraMath.landTrauma("Spike", heavy - 0.01, 1), 0, "light spike")
		expect.equal(CameraMath.landTrauma("Spike", nil, 1), 0, "no power (replay)")
		expect.equal(CameraMath.landTrauma("Set", 1, 1), 0, "not a spike")
		expect.equal(CameraMath.landTrauma(nil, 1, 1), 0, "no touch")
	end)

	-- T-255 part C: the camera numbers from the SPIKED client data pass.
	test("T-255 C: shoulder 1.75, FOV setting 80 walking, sprint = setting - 10, tween 0.5 s", function()
		expect.equal(Config.Camera.ShoulderRight, 1.75)
		expect.equal(Config.Settings.Defaults.FieldOfView, 80)
		expect.equal(Config.Camera.SprintFovDrop, 10)
		expect.equal(Config.Camera.FovTween, 0.5)
		expect.equal(CameraMath.targetFov(80, false), 80)
		expect.equal(CameraMath.targetFov(80, true), 70)
		expect.equal(CameraMath.targetFov(5, true), 1, "never below 1 degree")
	end)

	test("T-255 C: backOut is 0 at 0, 1 at 1, overshoots past 1 in between (Roblox Back out)", function()
		local s = Config.Camera.BackOvershoot
		expect.near(CameraMath.backOut(0, s), 0, 1e-9)
		expect.near(CameraMath.backOut(1, s), 1, 1e-9)
		expect.near(CameraMath.backOut(-1, s), 0, 1e-9, "clamped below")
		expect.near(CameraMath.backOut(2, s), 1, 1e-9, "clamped above")
		local peak = 0
		for i = 1, 99 do
			peak = math.max(peak, CameraMath.backOut(i / 100, s))
		end
		-- Penner's Back out with s = 1.70158 peaks at ~1.1 (10 % overshoot)
		expect.truthy(peak > 1.09 and peak < 1.11, `peak {peak}`)
		expect.near(CameraMath.backOut(0.5, s), 1 + (s + 1) * -0.125 + s * 0.25, 1e-9)
	end)

	-- steps a track at `fps` from t0 for `secs` s; returns the per-frame values (frame k at t0 + k / fps)
	local function runFov(track, fps, t0, secs, setting, sprintFrom)
		local out = {}
		for k = 0, math.floor(secs * fps + 0.5) do
			local t = t0 + k / fps
			out[k] = CameraMath.fovTrack(track, setting, t >= sprintFrom, t)
		end
		return out
	end

	test(
		"T-255 C: sprint start tweens 80 -> 70 in 0.5 s with Back out, the same at 30 / 60 / 144 fps",
		function()
			local s = Config.Camera.BackOvershoot
			for _, fps in { 30, 60, 144 } do
				local track = CameraMath.newFovTrack(80, 0)
				local v = runFov(track, fps, 0, 1.0, 80, 0.2)
				local press = math.ceil(0.2 * fps - 1e-9) -- the first frame at or after the sprint start
				expect.equal(v[press - 1], 80, `{fps} fps: walking until the press`)
				expect.near(v[press], 80, 1e-9, `{fps} fps: the tween starts at the drawn value (no jump)`)
				local undershoot = 80
				for k = press, #v do
					local t = k / fps
					local tp = press / fps
					local want = if t - tp >= 0.5 then 70 else 80 - 10 * CameraMath.backOut((t - tp) / 0.5, s)
					expect.near(v[k], want, 1e-9, `{fps} fps frame {k}`)
					undershoot = math.min(undershoot, v[k])
				end
				expect.truthy(undershoot < 69.2, `{fps} fps: Back out passes 70 (min {undershoot})`)
				expect.equal(v[#v], 70, `{fps} fps: settled at setting - 10`)
			end
		end
	)

	test(
		"T-255 C: a walk <-> sprint change mid-tween starts from the drawn value (no jump), -3..+3 frames",
		function()
			for _, fps in { 30, 60, 144 } do
				for off = -3, 3 do
					local track = CameraMath.newFovTrack(80, 0)
					local stopAt = 0.25 + off / fps -- sprint 0 .. stopAt, then walk again
					local prev: number? = nil
					local maxStep = 0
					for k = 0, math.floor(1.5 * fps) do
						local t = k / fps
						local v = CameraMath.fovTrack(track, 80, t < stopAt, t)
						if prev then
							maxStep = math.max(maxStep, math.abs(v - prev))
						end
						prev = v
					end
					-- Back out's steepest slope is at its start: (3 (s + 1) - 2 s) = 4.70 x the gap (<= 11 deg with the overshoot)
					-- / 0.5 s ~ 103 deg/s; a restart from the target instead of the drawn value would jump ~10 deg in one frame
					expect.truthy(maxStep <= 110 / fps + 1e-6, `{fps} fps off {off}: max step {maxStep}`)
					expect.equal(prev, 80, `{fps} fps off {off}: back at the walking FOV`)
				end
			end
		end
	)

	test("T-255 C: changing the FOV setting snaps (no tween), walking or sprinting", function()
		local track = CameraMath.newFovTrack(80, 0)
		expect.equal(CameraMath.fovTrack(track, 80, false, 0.1), 80)
		expect.equal(CameraMath.fovTrack(track, 90, false, 0.2), 90, "walking")
		expect.equal(
			CameraMath.fovTrack(track, 90, true, 1.0),
			90,
			"the sprint tween starts at the drawn value"
		)
		expect.equal(CameraMath.fovTrack(track, 90, true, 2.0), 80, "settled")
		expect.equal(CameraMath.fovTrack(track, 60, true, 2.1), 50, "sprinting: snaps to setting - 10")
	end)

	-- steps the bob at `fps` for `secs` s from rest; `moveUntil` = when the character stops
	local function runBob(fps, secs, moveUntil, scale)
		local o = Vector3.zero
		local samples = {}
		for k = 1, math.floor(secs * fps + 0.5) do
			local t = k / fps
			o = CameraMath.bobStep(o, t, 1 / fps, t <= moveUntil, scale)
			samples[k] = { t = t, o = o }
		end
		return samples
	end

	test(
		"T-255 C: walk bob follows (0.25 cos 5t, 0.25 |sin 5t|, 0), frame-rate free at 30 / 60 / 144",
		function()
			local b = Config.Camera.Bob
			expect.equal(b.Amp, 0.25)
			expect.equal(b.Rate, 5)
			expect.equal(b.Ease, 0.25)
			expect.equal(b.StopKeep, 0.75)
			local at2: { [number]: Vector3 } = {}
			for _, fps in { 30, 60, 144 } do
				local samples = runBob(fps, 2, math.huge, 1)
				for _, sm in samples do
					expect.truthy(math.abs(sm.o.X) <= 0.25 + 1e-9, `{fps} fps x {sm.o.X}`)
					expect.truthy(sm.o.Y >= -1e-9 and sm.o.Y <= 0.25 + 1e-9, `{fps} fps y {sm.o.Y}`)
					expect.near(sm.o.Z, 0, 1e-12)
				end
				at2[fps] = samples[#samples].o
			end
			-- the same 2 s of walking lands within 0.03 studs at every frame rate (the eased lag is per second, not per frame)
			expect.truthy((at2[30] - at2[144]).Magnitude < 0.03, `30 vs 144 {(at2[30] - at2[144]).Magnitude}`)
			expect.truthy(
				(at2[60] - at2[144]).Magnitude < 0.015,
				`60 vs 144 {(at2[60] - at2[144]).Magnitude}`
			)
			-- and it follows the target: within 0.1 stud of (0.25 cos 5t, 0.25 |sin 5t|) after settling (lag ~ 3 frames)
			local t = 2
			local target = Vector3.new(0.25 * math.cos(5 * t), 0.25 * math.abs(math.sin(5 * t)), 0)
			expect.truthy((at2[60] - target).Magnitude < 0.1, `lag {(at2[60] - target).Magnitude}`)
		end
	)

	test("T-255 C: stopping shrinks the bob x 0.75 a 60 fps frame at any frame rate", function()
		for _, fps in { 30, 60, 144 } do
			local o = Vector3.new(0.2, 0.1, 0)
			for _ = 1, fps do -- 1 s stopped
				o = CameraMath.bobStep(o, 0, 1 / fps, false, 1)
			end
			expect.vecNear(o, Vector3.new(0.2, 0.1, 0) * 0.75 ^ 60, 1e-9)
			local half = CameraMath.bobStep(Vector3.new(0.2, 0, 0), 0, 0.5, false, 1)
			expect.near(half.X, 0.2 * 0.75 ^ 30, 1e-9, `{fps}: 0.5 s in one step`)
		end
	end)

	test("T-255 C: Screen effects scales the bob; 0 % (or NaN) turns it off at once", function()
		local full = runBob(60, 2, math.huge, 1)
		local halfS = runBob(60, 2, math.huge, 0.5)
		expect.vecNear(halfS[#halfS].o, full[#full].o * 0.5, 1e-9)
		expect.vecNear(CameraMath.bobStep(Vector3.new(0.2, 0.2, 0), 1, 1 / 60, true, 0), Vector3.zero, 0)
		expect.vecNear(CameraMath.bobStep(Vector3.new(0.2, 0.2, 0), 1, 1 / 60, true, 0 / 0), Vector3.zero, 0)
	end)

	test("T-255 C: the bob is a translation: the cursor ray through any pixel keeps its direction", function()
		local frame = CFrame.lookAt(Vector3.new(0, 7, 12), Vector3.new(0, 5, 0))
		local bobbed = frame + CameraMath.rotation(0, 0):VectorToWorldSpace(Vector3.new(0.25, 0.2, 0))
		for _, px in { { 400, 300 }, { 0, 0 }, { 799, 599 } } do
			expect.vecNear(
				CameraMath.viewportRay(bobbed, 70, Vector2.new(800, 600), px[1], px[2]),
				CameraMath.viewportRay(frame, 70, Vector2.new(800, 600), px[1], px[2]),
				1e-9
			)
		end
	end)
end
