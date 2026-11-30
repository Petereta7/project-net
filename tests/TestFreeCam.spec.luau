--!strict
-- T-117 part 1: the test input lock's free camera. While locked the human's WASD / Q / E + mouse fly only the viewport
-- (ReplayCam); every look the game reads for the character (facing, set / spike / serve / receive aim) is the harness
-- look (the aim camera's yaw / pitch, which only the harness sets while locked), never the viewport. Unlock gives the
-- camera, the cursor rule and the aim source back. CameraController runs exactly these helpers
-- (CameraMath.cameraMode / gameplayLook / gameplayAim, ReplayCam.fromCFrame / keyMove / step).
local CameraMath = require("../src/shared/CameraMath")
local InputGate = require("../src/shared/InputGate")
local ReplayCam = require("../src/shared/ReplayCam")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Sim = require("./InputSim")
local expect = require("./expect")

type AimFn = (
	locked: boolean,
	lockMouse: boolean,
	shiftLock: boolean,
	aimLook: Vector3,
	viewportLook: Vector3?,
	cursorRay: Vector3?
) -> Vector3

-- The harness look: the character facing +X (the A side's attack direction), slightly up.
local HARNESS_YAW, HARNESS_PITCH = -90, 10
local HARNESS = CameraMath.lookVector(HARNESS_YAW, HARNESS_PITCH)
local ROOT = CFrame.lookAt(Vector3.new(-6, 3, 0), Vector3.new(0, 3, 0))
-- A ball above the root, falling (set / spike contacts read only its position at t).
local BALL = Trajectory.new(Vector3.new(-6, 9, 0), Vector3.new(0, -2, 0), 0)
local T = 0.2

local function key(v: Vector3): string
	return string.format("%.6f %.6f %.6f", v.X, v.Y, v.Z)
end

-- Everything the character's touches / facing produce from the aim and look this frame.
local function outputs(aim: Vector3, look: Vector3): string
	local set = TouchMath.buildSet(BALL, T, ROOT.LookVector, aim, false, 1, 0.5)
	local back = TouchMath.buildSet(BALL, T, ROOT.LookVector, aim, true, 1, 0.5)
	local spike = TouchMath.buildSpike(BALL, T, aim, 1, 1)
	local flat = Vector3.new(look.X, 0, look.Z).Unit
	return table.concat({ key(set.v0), key(back.v0), key(spike.v0), key(aim), key(flat) }, " | ")
end

-- ±180° yaw × ±80° pitch of the free camera (the viewport), every shift-lock / LockMouse setting, a cursor ray that
-- follows the viewport: the number of distinct gameplay outputs (1 = the viewport never fed gameplay).
local function sweep(aimFn: AimFn, lookFn: typeof(CameraMath.gameplayLook)): number
	local seen: { [string]: true } = {}
	local n = 0
	for yaw = -180, 180, 15 do
		for pitch = -80, 80, 10 do
			local viewport = CameraMath.lookVector(yaw, pitch)
			local cursor = CameraMath.lookVector(yaw + 7, pitch - 5)
			for _, shiftLock in { true, false } do
				for _, lockMouse in { true, false } do
					local aim = aimFn(true, lockMouse, shiftLock, HARNESS, viewport, cursor)
					local look = lookFn(true, lockMouse, HARNESS, viewport)
					local k = outputs(aim, look)
					if not seen[k] then
						seen[k] = true
						n += 1
					end
				end
			end
		end
	end
	return n
end

-- Mutation: the aim reads the viewport camera while locked (what a free camera would do if it fed the aim camera).
local function viewportAim(
	_locked: boolean,
	lockMouse: boolean,
	shiftLock: boolean,
	aimLook: Vector3,
	viewportLook: Vector3?,
	cursorRay: Vector3?
): Vector3
	return CameraMath.gameplayAim(false, lockMouse, shiftLock, viewportLook or aimLook, nil, cursorRay)
end

local function viewportLookFn(
	_locked: boolean,
	_lockMouse: boolean,
	aimLook: Vector3,
	viewportLook: Vector3?
): Vector3
	return viewportLook or aimLook
end

return function(test)
	test(
		"T-117 cameraMode: replay / editor camera > test free camera > Stillpoint map > aim camera",
		function()
			for _, ext in { false, true } do
				for _, locked in { false, true } do
					for _, map in { false, true } do
						local want = if ext
							then "external"
							elseif locked then "testFree"
							elseif map then "map"
							else "aim"
						expect.equal(
							CameraMath.cameraMode(ext, locked, map),
							want,
							string.format(
								"external %s locked %s map %s",
								tostring(ext),
								tostring(locked),
								tostring(map)
							)
						)
					end
				end
			end
		end
	)

	test(
		"T-117 lock on: the fly keys (WASD / Q / E / Shift) + mouse move only the camera; 0 gameplay requests",
		function()
			-- The viewport takes over where it was, looking the same way.
			local start = CFrame.lookAt(Vector3.new(-20, 12, 8), Vector3.new(0, 4, 0))
			local cam = ReplayCam.fromCFrame(start)
			expect.vecNear(cam.pos, start.Position, 1e-4, "free camera starts at the view")
			expect.vecNear(ReplayCam.cframe(cam).LookVector, start.LookVector, 1e-4, "same look")
			-- 2 s of W + D + E with Shift, then a mouse turn: the camera flies and turns.
			for _ = 1, 120 do
				ReplayCam.step(
					cam,
					ReplayCam.keyMove(true, false, false, true, true, false),
					1 / 60,
					ReplayCam.multiplier(true, false)
				)
			end
			ReplayCam.look(cam, 240, -60)
			local moved = (cam.pos - start.Position).Magnitude
			expect.truthy(moved > 5, `the camera flew ({moved} studs)`)
			expect.equal(
				ReplayCam.keyMove(false, true, false, false, false, true),
				Vector3.new(-1, 1, 0),
				"A + E"
			)
			expect.equal(ReplayCam.keyMove(true, true, true, true, true, true), Vector3.zero, "all cancel")
			-- The character's look / aim did not move with it.
			local viewport = ReplayCam.cframe(cam).LookVector
			expect.vecNear(
				CameraMath.gameplayLook(true, true, HARNESS, viewport),
				HARNESS,
				1e-9,
				"look = harness"
			)
			expect.vecNear(
				CameraMath.gameplayAim(true, true, false, HARNESS, viewport, viewport),
				HARNESS,
				1e-9,
				"aim = harness (shift lock off, cursor ray ignored)"
			)
			-- The same keys as real input reach no action (Q = Dive, Shift = Sprint, A / D = the lean sides; W / S move
			-- through PlayerModule, which the lock disables): every real event dropped through the controllers' pipeline.
			local inputs: { Sim.Input } = {}
			for i, action in { "Dive", "Sprint", "Jump", "PrimaryHit", "BumpStance" } do
				table.insert(inputs, { frame = 10 + 40 * i, action = action, down = true })
				table.insert(inputs, { frame = 30 + 40 * i, action = action, down = false })
			end
			local r = Sim.run({ frames = 320, inputLock = { from = 0, to = 320 }, inputs = inputs })
			local acted = 0
			for _, entry in r.log do
				if entry.src ~= "IC" then
					acted += 1
				end
			end
			expect.equal(acted, 0, "locked fly keys -> 0 actions / sends")
			expect.equal(#r.dives, 0, "Q flies down, never dives")
			expect.equal(InputGate.passes(true, "real", true, false, false), false, "real key dropped")
			expect.equal(
				InputGate.passes(true, "inject", true, false, false),
				true,
				"the harness still drives"
			)
		end
	)

	test(
		"T-117 free-camera sweep ±180° yaw × ±80° pitch: set / back set / spike / aim / facing unchanged",
		function()
			expect.equal(
				sweep(CameraMath.gameplayAim, CameraMath.gameplayLook),
				1,
				"one output over the whole sweep"
			)
			local expected = outputs(HARNESS, HARNESS)
			expect.equal(
				outputs(
					CameraMath.gameplayAim(true, true, true, HARNESS, CameraMath.lookVector(123, -45), nil),
					CameraMath.gameplayLook(true, true, HARNESS, CameraMath.lookVector(123, -45))
				),
				expected,
				"= the harness look's outputs"
			)
			-- Mutations: an aim (or a facing) that reads the viewport camera while locked changes with the sweep.
			expect.truthy(
				sweep(viewportAim, CameraMath.gameplayLook) > 100,
				"mutation: aim from the viewport is caught"
			)
			expect.truthy(
				sweep(CameraMath.gameplayAim, viewportLookFn) > 10, -- facing is flat: one per yaw step
				"mutation: facing from the viewport is caught"
			)
		end
	)

	test("T-117 unlock: the camera, the cursor rule and the aim source come back (every exit)", function()
		local viewport = CameraMath.lookVector(40, -20)
		local cursor = CameraMath.lookVector(47, -25)
		-- Unlock with no replay / map: the normal aim camera.
		expect.equal(CameraMath.cameraMode(false, false, false), "aim", "aim camera back")
		-- A replay / the hitbox editor opened under the lock and closed again: back to the free camera while still locked,
		-- to the aim camera once unlocked.
		expect.equal(CameraMath.cameraMode(false, true, false), "testFree", "replay closed, still locked")
		expect.equal(
			CameraMath.cameraMode(false, false, true),
			"map",
			"the Stillpoint map shows again after unlock"
		)
		-- The aim source goes back to the camera (shift lock on) / the cursor (shift lock off) / Roblox's camera.
		expect.vecNear(
			CameraMath.gameplayAim(false, true, true, HARNESS, viewport, nil),
			HARNESS,
			1e-9,
			"shift lock: camera look"
		)
		expect.vecNear(
			CameraMath.gameplayAim(false, true, false, HARNESS, viewport, cursor),
			cursor,
			1e-9,
			"cursor ray"
		)
		expect.vecNear(
			CameraMath.gameplayLook(false, false, HARNESS, viewport),
			viewport,
			1e-9,
			"LockMouse off: Roblox's camera"
		)
		expect.vecNear(
			CameraMath.gameplayAim(false, true, false, HARNESS, viewport, nil),
			HARNESS,
			1e-9,
			"no camera yet"
		)
		-- Respawn under the lock: still the free camera, the look still the harness's (the lock is module state).
		expect.equal(CameraMath.cameraMode(false, true, false), "testFree", "respawn keeps the free camera")
		expect.equal(InputGate.cameraFollowsRealInput(false), true, "the mouse turns the aim camera again")
		-- A NaN view can't break the take-over.
		local nanCam = ReplayCam.fromCFrame(CFrame.new(0 / 0, 5, 0))
		expect.truthy(
			nanCam.pos.X == nanCam.pos.X and nanCam.yaw == nanCam.yaw,
			"NaN view -> a finite camera"
		)
	end)
end
