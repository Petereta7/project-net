--!strict
-- CameraMath (T-028): required cases from the task.

local CameraMath = require("../src/shared/CameraMath")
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
end
