--!strict
-- T-259 part C (human 5:4x-6:0x PM PST Dec 8): "holding a and d in the air is always walking speed", "tilting only
-- happens when u are holding block". (1) In the air the Humanoid's air control steers A / D toward Movement.WalkSpeed,
-- never the sprint speed the jump started with (InputLogic.airSteerSpeed: the sideways part of the target is capped at
-- walk speed; W / S keep theirs, Q-209). (2) The air lean reads A / D only while block is held (TouchMath.airLeanKeys);
-- a block release keeps the roll and the fall cap squares it. Pure rows at 30 / 60 / 144 fps with the measured air
-- control (Bot.AirAccel 144 studs/s^2 toward MoveDirection x WalkSpeed), plus source rows on the two call sites.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local InputLogic = require("../src/shared/InputLogic")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local FPS = { 30, 60, 144 }
local WALK = Config.Movement.WalkSpeed
local SPRINT = Config.Movement.SprintSpeed
local ACCEL = Config.Bot.AirAccel
local RIGHT = Vector3.new(1, 0, 0) -- the camera's right (A / D axis)
local FWD = Vector3.new(0, 0, -1) -- the camera's forward (W / S axis)

-- One frame of the Humanoid's air control: the horizontal velocity moves toward target at ACCEL x dt.
local function airStep(v: Vector3, target: Vector3, dt: number): Vector3
	local d = target - v
	local step = ACCEL * dt
	if d.Magnitude <= step then
		return target
	end
	return v + d.Unit * step
end

-- Fly `seconds` in the air at `fps` from horizontal velocity v0 with the move input `move` (unit, camera frame) and a
-- ground speed `ground` (sprint / walk, what the floor branch sets); every frame WalkSpeed = airSteerSpeed(...).
-- `steer` = the rule under test (InputLogic.airSteerSpeed or a mutant). Returns the velocity after each frame.
local function fly(
	steer: (number, number, number, boolean) -> number,
	v0: Vector3,
	move: Vector3,
	ground: number,
	fps: number,
	seconds: number
): { Vector3 }
	local dt = 1 / fps
	local v = v0
	local out = {}
	for k = 1, math.ceil(seconds * fps) do
		local speed = steer(ground, WALK, InputLogic.sideShare(move, RIGHT), true)
		v = airStep(v, move * speed, dt)
		out[k] = v
	end
	return out
end

local function leanRun(
	fps: number,
	n: number,
	at: (number) -> (boolean, boolean, boolean, boolean, boolean)
): { number }
	local s: TouchMath.LeanState = { side = 0 }
	local dt = 1 / fps
	local out = {}
	for k = 1, n do
		local a, d, block, air, fall = at(k)
		local la, ld = TouchMath.airLeanKeys(a, d, block)
		s = TouchMath.airLeanTrack(s, la, ld, air, fall, dt, 100 + (k - 1) * dt)
		out[k] = s.side * Config.Block.LeanAngle
	end
	return out
end

-- The body of the top-level function starting at `header`.
local function body(src: string, header: string): string
	local start = string.find(src, header, 1, true)
	assert(start, "missing " .. header)
	local stop = string.find(src, "\nend\n", start, true)
	return string.sub(src, start, stop or #src)
end

return function(test)
	test(
		"sideShare: A / D = 1, W / S = 0, diagonal = 0.707; zero / NaN move = 0; vertical parts ignored",
		function()
			expect.near(InputLogic.sideShare(RIGHT, RIGHT), 1, 1e-12)
			expect.near(InputLogic.sideShare(-RIGHT, RIGHT), 1, 1e-12)
			expect.near(InputLogic.sideShare(FWD, RIGHT), 0, 1e-12)
			expect.near(InputLogic.sideShare((FWD + RIGHT).Unit, RIGHT), math.sqrt(0.5), 1e-6) -- Vector3 is float32
			expect.near(InputLogic.sideShare(Vector3.zero, RIGHT), 0, 1e-12)
			expect.near(InputLogic.sideShare(Vector3.new(0 / 0, 0, 0), RIGHT), 0, 1e-12)
			expect.near(
				InputLogic.sideShare(RIGHT, Vector3.new(1, 5, 0)),
				1,
				1e-6,
				"a pitched camera's right still lies flat"
			)
			expect.near(InputLogic.sideShare(Vector3.new(0.6, 0.3, 0.8), RIGHT), 0.6, 1e-6)
		end
	)

	test(
		"airSteerSpeed: the floor keeps the ground speed; the air caps only the sideways part at walk speed",
		function()
			-- on the floor: unchanged whatever the input (sprint, walk, stance, charge slowdown)
			for _, g in { SPRINT, WALK, 0, 9.3 } do
				for _, share in { 0, 0.5, 1 } do
					expect.equal(InputLogic.airSteerSpeed(g, WALK, share, false), g)
				end
			end
			-- in the air
			expect.equal(
				InputLogic.airSteerSpeed(SPRINT, WALK, 1, true),
				WALK,
				"D alone after a sprint = walk speed"
			)
			expect.equal(
				InputLogic.airSteerSpeed(WALK, WALK, 1, true),
				WALK,
				"D alone after a walk = walk speed"
			)
			expect.equal(
				InputLogic.airSteerSpeed(SPRINT, WALK, 0, true),
				SPRINT,
				"W alone keeps the sprint (Q-209)"
			)
			local diag = InputLogic.airSteerSpeed(SPRINT, WALK, math.sqrt(0.5), true)
			expect.near(diag * math.sqrt(0.5), WALK, 1e-9, "W + D: the sideways part at walk speed")
			expect.truthy(diag <= SPRINT)
			expect.equal(
				InputLogic.airSteerSpeed(0, WALK, 1, true),
				0,
				"never above the ground speed (rooted stays 0)"
			)
			for _, share in { 0.1, 0.3, 0.6, 0.9, 1 } do
				local s = InputLogic.airSteerSpeed(SPRINT, WALK, share, true)
				expect.truthy(s * share <= WALK + 1e-9, "sideways part <= walk at share " .. share)
			end
		end
	)

	test(
		"a sprint jump with D held: the sideways speed settles at 16 (+-0.1), never 24.4; 30 / 60 / 144",
		function()
			for _, fps in FPS do
				local vs = fly(InputLogic.airSteerSpeed, RIGHT * SPRINT, RIGHT, SPRINT, fps, 0.5)
				local last = vs[#vs]
				expect.near(last.X, WALK, 0.1, fps .. " fps settles at walk speed")
				-- settled within (24.4 - 16) / 144 = 0.058 s (+ one frame)
				local k = math.ceil((SPRINT - WALK) / ACCEL * fps) + 1
				expect.near(vs[k].X, WALK, 0.1, fps .. " fps settled by frame " .. k)
				for i = k, #vs do
					expect.truthy(vs[i].X <= WALK + 0.1, "never back above walk speed")
				end
				-- from a standing jump it rises to 16 and stops there
				local still = fly(InputLogic.airSteerSpeed, Vector3.zero, RIGHT, SPRINT, fps, 0.5)
				expect.near(still[#still].X, WALK, 0.1)
			end
		end
	)

	test(
		"W alone keeps a sprint jump's speed; W + D keeps its direction with the sideways part at 16",
		function()
			for _, fps in FPS do
				local fwd = fly(InputLogic.airSteerSpeed, FWD * SPRINT, FWD, SPRINT, fps, 0.5)
				expect.near(fwd[#fwd].Z, -SPRINT, 1e-6, "the forward sprint jump is not capped (Q-209)")
				local dir = (FWD + RIGHT).Unit
				local diag = fly(InputLogic.airSteerSpeed, dir * SPRINT, dir, SPRINT, fps, 0.5)
				expect.near(diag[#diag].X, WALK, 0.1, "sideways at walk speed")
				expect.near(diag[#diag].X, -diag[#diag].Z, 1e-6, "the direction kept")
			end
		end
	)

	test("mutant: the air target left at sprint speed glides at 24.4 (fails the D row)", function()
		local mutant = function(g: number, _w: number, _s: number, _air: boolean): number
			return g
		end
		local vs = fly(mutant, RIGHT * SPRINT, RIGHT, SPRINT, 60, 0.5)
		expect.truthy(math.abs(vs[#vs].X - WALK) > 0.1, "the mutant is caught")
		-- a flat WalkSpeed in the air (the other reading) would cap W too: caught by the W row
		local flat = function(g: number, w: number, _s: number, air: boolean): number
			return if air then w else g
		end
		local fwd = fly(flat, FWD * SPRINT, FWD, SPRINT, 60, 0.5)
		expect.truthy(math.abs(fwd[#fwd].Z + SPRINT) > 1e-3, "a flat cap is a different rule (Q-209)")
	end)

	test("airLeanKeys: the keys pass only while block is held", function()
		for _, a in { false, true } do
			for _, d in { false, true } do
				local la, ld = TouchMath.airLeanKeys(a, d, true)
				expect.equal(la, a)
				expect.equal(ld, d)
				local na, nd = TouchMath.airLeanKeys(a, d, false)
				expect.equal(na, false)
				expect.equal(nd, false)
			end
		end
	end)

	test(
		"a block jump with D held: tilt to 30 deg in 0.05 s (+ one frame), sideways 16; 30 / 60 / 144",
		function()
			for _, fps in FPS do
				local lean = leanRun(fps, math.ceil(0.3 * fps), function()
					return false, true, true, true, false
				end)
				local k = math.ceil(0.05 * fps - 1e-9)
				expect.near(lean[k], 30, 1e-9, fps .. " fps full at 0.05 s")
				if k > 1 then
					expect.truthy(lean[k - 1] < 30, "not before")
				end
				expect.near(lean[#lean], 30, 1e-9, "held at 30 while rising")
				local vs = fly(InputLogic.airSteerSpeed, RIGHT * SPRINT, RIGHT, SPRINT, fps, 0.3)
				expect.near(vs[#vs].X, WALK, 0.1, "and the sideways speed is walk speed")
			end
		end
	)

	test("a spike / set / plain jump with D held: no roll; -3 .. +3 frames around the block press", function()
		for _, fps in FPS do
			local none = leanRun(fps, fps, function(k)
				return k % 2 == 0, true, false, true, k > fps / 2
			end)
			for _, l in none do
				expect.equal(l, 0, fps .. " fps no roll without block")
			end
			-- block pressed at frame 10: the roll starts on that frame, never before
			for off = -3, 3 do
				local press = 10 + off
				local lean = leanRun(fps, 20, function(k)
					return false, true, k >= press, true, false
				end)
				for k = 1, 20 do
					if k < press then
						expect.equal(lean[k], 0, "no roll before the press")
					else
						expect.truthy(lean[k] > 0, "the roll starts on the press frame")
					end
				end
			end
		end
	end)

	test("mutant: the lean on non-block jumps (keys not gated) rolls a plain jump", function()
		local s: TouchMath.LeanState = { side = 0 }
		s = TouchMath.airLeanTrack(s, false, true, true, false, 1 / 60, 100) -- the old every-airborne-player wiring
		expect.truthy(s.side ~= 0, "the ungated keys roll: the no-roll row catches this wiring")
	end)

	test(
		"releasing block mid-air keeps the roll; the fall cap finishes it; landing upright; 30 / 60 / 144",
		function()
			for _, fps in FPS do
				local n = math.ceil(0.9 * fps)
				local release = math.ceil(0.2 * fps)
				local fallFrom = math.ceil(0.4 * fps)
				local lean = leanRun(fps, n + 1, function(k)
					return false, true, k < release, k <= n, k >= fallFrom and k <= n
				end)
				for k = release, fallFrom - 1 do
					expect.near(lean[k], 30, 1e-9, "kept after the block release (D still held)")
				end
				local cap = 30
				for k = fallFrom, n do
					local fallFor = (k - fallFrom + 1) / fps
					cap = 30 * Config.Block.LeanFallDecay ^ (60 * fallFor)
					expect.near(lean[k], cap, 1e-9, "the fall cap squares it")
				end
				expect.truthy(lean[n] < 7, "down to ~6.4 deg after 0.5 s of falling (30 x 0.95^30)")
				expect.equal(lean[n + 1], 0, "upright on landing")
			end
		end
	)

	test("source: CharacterController sets the air target every frame after the floor branch", function()
		local cc = fs.readFile("src/client/Controllers/CharacterController.luau")
		local upd = body(cc, "local function update(")
		local at = string.find(upd, "InputLogic.airSteerSpeed(", 1, true)
		expect.truthy(at ~= nil, "airSteerSpeed is called")
		expect.truthy(
			string.find(upd, "h.WalkSpeed = InputLogic.airSteerSpeed(\n\t\th.WalkSpeed,", 1, true) ~= nil
		)
		expect.truthy(
			string.find(upd, "not onFloor\n\t)", 1, true) ~= nil,
			"airborne = not onFloor (take-off counts)"
		)
		expect.truthy(
			(string.find(upd, "JumpMath.chargeSlow(", 1, true) :: number) < (at :: number),
			"after the ground speed and the charge slowdown"
		)
		expect.truthy(
			(string.find(upd, 'h.WalkSpeed = Tune.get("Movement.SprintSpeed")', 1, true) :: number)
				< at :: number
		)
		local ac = fs.readFile("src/client/Controllers/ActionController.luau")
		local step = body(ac, "local function stepBuffers")
		expect.truthy(string.find(step, "TouchMath.airLeanKeys(", 1, true) ~= nil)
	end)
end
