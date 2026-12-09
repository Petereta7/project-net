--!strict
-- R-252 (GDD 3.6: a wipe "deflects off the block and out of bounds -> point to attacker"): TouchMath.wipeOut scales a
-- wipe's horizontal velocity (X / Z only) so it lands at least Block.WipeOutMargin past the end line or sideline it
-- heads for; buildBlock's wipe branch calls it, so the server, ActionController's predicted block, DummyService and
-- FxStageMath all agree. Before: a wipe off a spike under ~110 studs/s landed in the blocker's own court (A 2307913f:
-- x -24.2). Pure rows on the real Config + Block ball feel, and a wiring pin.

local fs = require("@lune/fs")

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local T0 = 1000
local SPEEDS = { 60, 80, 100, 120, 160, 194.13 }
local HEIGHTS = { 10, 14, 17 }
local YAWS = { 0, 20, -20, 40, -40 }
local DOWN = math.rad(23)

local function lines(): (number, number)
	local m = Config.Block.WipeOutMargin
	return Court.halfLength() + m, Court.halfWidth() + m
end

local function landOf(contact: Vector3, v0: Vector3): Vector3
	local g, k = BallSim.feelFor("Block")
	local _, land = Trajectory.landing(Trajectory.new(contact, v0, T0, nil, g, k), BallSim.floorContactY())
	return land
end

-- Incoming spike at `speed`, 23 deg down, heading into side `side`'s court (-1 = side A, X < 0), yawed `yaw` deg.
local function incoming(speed: number, side: number, yaw: number): Vector3
	local y = math.rad(yaw)
	local h = Vector3.new(side * math.cos(y), 0, math.sin(y))
	return (h * math.cos(DOWN) - Vector3.yAxis * math.sin(DOWN)) * speed
end

local function wipeOutOf(contact: Vector3, vIn: Vector3): (Vector3, Vector3)
	local g, k = BallSim.feelFor("Block")
	local w = TouchMath.wipeVelocity(vIn)
	return TouchMath.wipeOut(contact, w, T0, g, k), w
end

return function(test)
	test(
		"R-252 (a)(b): every wipe in the grid lands out; Y and direction kept; a scaled wipe lands on the binding line",
		function()
			local L, W = lines()
			local scaled = 0
			for _, speed in SPEEDS do
				for _, y in HEIGHTS do
					for _, side in { -1, 1 } do
						for _, yaw in YAWS do
							local contact = Vector3.new(0.5 * side, y, 0)
							local vIn = incoming(speed, side, yaw)
							local out, w = wipeOutOf(contact, vIn)
							local tag = `speed {speed} y {y} side {side} yaw {yaw}`
							local land = landOf(contact, out)
							-- 1e-4: Vector3 is float32, so the scaled v0 carries ~1e-7 relative rounding (~1e-5 studs at 65).
							expect.truthy(
								math.abs(land.X) >= L - 1e-4 or math.abs(land.Z) >= W - 1e-4,
								`{tag}: lands out (land {land}, L {L}, W {W})`
							)
							expect.equal(out.Y, w.Y, `{tag}: v0.Y unchanged`)
							local hw, ho = Vector3.new(w.X, 0, w.Z).Unit, Vector3.new(out.X, 0, out.Z).Unit
							expect.truthy(hw:Cross(ho).Magnitude < 1e-6, `{tag}: horizontal direction kept`)
							expect.truthy(ho:Dot(hw) > 0, `{tag}: same way, not reversed`)
							if out ~= w then
								scaled += 1
								expect.truthy(
									Vector3.new(out.X, 0, out.Z).Magnitude
										> Vector3.new(w.X, 0, w.Z).Magnitude,
									`{tag}: only ever faster`
								)
								local over = math.max(math.abs(land.X) - L, math.abs(land.Z) - W)
								expect.truthy(
									math.abs(over) <= 0.01,
									`{tag}: on the binding line + margin (over {over})`
								)
							end
						end
					end
				end
			end
			expect.truthy(scaled >= 60, `most of the grid is scaled ({scaled})`)
		end
	)

	test(
		"R-252 (b): at yaw +-40 the sideline binds first (the min of the two scales, not the max)",
		function()
			local _, W = lines()
			local contact = Vector3.new(-0.5, 14, 0)
			for _, yaw in { 40, -40 } do
				local out = wipeOutOf(contact, incoming(60, -1, yaw))
				local land = landOf(contact, out)
				expect.near(math.abs(land.Z), W, 0.01, `yaw {yaw}: lands on sideline + margin`)
			end
		end
	)

	test("R-252 (c): a wipe that already lands out is bit-identical to wipeVelocity", function()
		local L, W = lines()
		for _, side in { -1, 1 } do
			local contact = Vector3.new(0.5 * side, 14, 0)
			local vIn = Vector3.new(side * 194.13, 0, 0)
			local out, w = wipeOutOf(contact, vIn)
			local land = landOf(contact, w)
			expect.truthy(
				math.abs(land.X) >= L or math.abs(land.Z) >= W,
				`side {side}: the plain wipe is already out`
			)
			expect.equal(out, w, `side {side}: unchanged`)
		end
	end)

	test(
		"R-252 (d): A 2307913f's scene (v_out (-33.5, 12.5, 0) from (-0.06, 14.02, 0)) lands past x -65, was -24.2",
		function()
			local contact = Vector3.new(-0.06, 14.02, 0)
			local wx = -33.5 / Config.Block.WipeCarry
			local speed = 12.5 / Config.Block.WipeLift
			local vIn = Vector3.new(wx, -math.sqrt(speed * speed - wx * wx), 0)
			local w = TouchMath.wipeVelocity(vIn)
			expect.vecNear(w, Vector3.new(-33.5, 12.5, 0), 1e-4, "the scene's plain wipe")
			expect.truthy(landOf(contact, w).X > -30, "before: the plain wipe lands in side A's court")
			-- Through buildBlock: a blocker whose box top band holds the contact (facing +X, side A).
			local b = Config.Block
			local rootY = contact.Y - b.BoxUp - b.Height / 2 + 0.05
			local root = CFrame.lookAt(Vector3.new(-0.06 - b.BoxForward, rootY, 0), Vector3.new(1, rootY, 0))
			local old = Trajectory.new(contact, vIn, T0, nil, 80, 0)
			local built, wipe = TouchMath.buildBlock(old, T0, root, 1, 1, "Spike")
			expect.truthy(wipe, "buildBlock reads it as a wipe")
			local L = lines()
			local land = landOf(contact, built.v0)
			expect.truthy(land.X <= -65, `built wipe lands at x {land.X} (<= -65)`)
			expect.near(land.X, -L, 0.01, "on the end line + margin")
			expect.equal(built.v0.Y, w.Y, "lift unchanged")
		end
	)

	test("R-252 (e): a vertical incoming ball (no horizontal speed) is unchanged, no NaN", function()
		local contact = Vector3.new(-0.5, 14, 0)
		local out, w = wipeOutOf(contact, Vector3.new(0, -100, 0))
		expect.equal(out, w, "unchanged")
		expect.truthy(out.X == out.X and out.Y == out.Y and out.Z == out.Z, "finite")
	end)

	test("R-252 wiring: buildBlock's wipe branch calls TouchMath.wipeOut; Config margin is 4", function()
		expect.equal(Config.Block.WipeOutMargin, 4, "Block.WipeOutMargin")
		local tm = string.gsub(fs.readFile("src/shared/TouchMath.luau"), string.char(13), "")
		local body = string.match(tm, "function TouchMath%.buildBlock%((.-)\nend\n")
		expect.truthy(body ~= nil, "buildBlock found")
		expect.truthy(
			string.find(
				body :: string,
				"then TouchMath.wipeOut(contact, TouchMath.wipeVelocity(vIn), t, g, k)",
				1,
				true
			) ~= nil,
			"wipe branch -> wipeOut"
		)
	end)
end
