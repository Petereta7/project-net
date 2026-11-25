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
end
