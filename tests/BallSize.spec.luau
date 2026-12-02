--!strict
-- T-141 (human 7:50 AM Dec 1: "make the ball 25 percent bigger which also means a bigger ball hitbox"): Ball.Diameter
-- 1.5 -> 1.875. The receive / block / dive hit tests add the ball radius, so they reach 0.1875 studs further; set and
-- spike test the ball centre and grow by (Diameter - Ball.TouchRefDiameter 1.5) / 2 (A-140), the same 0.1875. Floor contact, the net tape band and the antenna
-- clearance use the new radius; the line call is the floor contact point (centre), so size-independent; every drawn
-- ball / shadow / marker / hitbox sphere reads Ball.Diameter. Config is deep-frozen, so "the 1.5 ball" below is the
-- same shape test with the old radius 0.75 passed in.

local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config") :: any
local Court = require("../src/shared/Court")
local DeadBall = require("../src/shared/DeadBall")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")
local fs = require("@lune/fs")

local OLD_R = 0.75
local R = Config.Ball.Diameter / 2

-- A straight ball (no gravity, no drag) through `p` going +X at 40 studs/s, crossing X = 0 at `p.Y`, `p.Z`.
local function straightAt(y: number, z: number): Trajectory.Trajectory
	return Trajectory.new(Vector3.new(-4, y, z), Vector3.new(40, 0, 0), 0, nil, 1e-6, 0)
end

return function(test)
	test(
		"T-141: Ball.Diameter 1.875 (25 % bigger), radius 0.9375; floor contact / landing height = the new radius",
		function()
			expect.near(Config.Ball.Diameter, 1.5 * 1.25, 1e-12, "diameter")
			expect.near(BallSim.radius(), 0.9375, 1e-12, "radius")
			expect.near(BallSim.floorContactY(), Court.FLOOR_Y + 0.9375, 1e-12, "floor contact")
			local traj = Trajectory.new(Vector3.new(-10, 8, 0), Vector3.new(4, 5, 1), 0, nil, 40, 0)
			local _, land = Trajectory.landing(traj, BallSim.floorContactY())
			expect.near(land.Y, 0.9375, 1e-4, "landing centre height")
			local st = DeadBall.new(Vector3.new(-10, 3, 0), Vector3.new(6, -8, 0), 0)
			local n = 0
			while not st.stopped and n < 20000 do
				DeadBall.step(st, DeadBall.STEP)
				n += 1
			end
			expect.near(st.pos.Y, 0.9375, 1e-4, "dead ball rests on its new radius")
		end
	)

	test(
		"T-141: receive / block / dive: old reach + 0.18 misses at 1.5, hits at 1.875; new reach + 0.01 misses",
		function()
			local root = CFrame.lookAt(Vector3.new(-10, 3, 0), Vector3.new(0, 3, 0))
			local kinds: { { name: string, sweep: (Vector3, Vector3, CFrame, number, number) -> number? } } =
				{
					{ name = "Receive", sweep = TouchMath.receiveSweepFraction },
					{ name = "Block", sweep = TouchMath.blockSweepFraction },
					{ name = "Dive", sweep = TouchMath.diveSweepFraction },
				}
			for _, kind in kinds do
				local shape = TouchMath.hitShape(kind.name :: any, root, 1)
				expect.truthy(not shape.sphere, `{kind.name}: a box by default`)
				-- straight out of the box's right face (its local X), at the face's middle
				local cf, size = shape.cframe, shape.size
				local function out(by: number): Vector3
					return cf.Position + cf.RightVector * (size.X / 2 + by)
				end
				local p = out(OLD_R + 0.18)
				expect.truthy(
					TouchMath.segmentHitsShape(p, p, shape, OLD_R) == nil,
					`{kind.name}: misses at 1.5`
				)
				expect.truthy(kind.sweep(p, p, root, 1, 0) ~= nil, `{kind.name}: hits at 1.875`)
				local q = out(R + 0.01)
				expect.truthy(kind.sweep(q, q, root, 1, 0) == nil, `{kind.name}: new reach + 0.01 misses`)
				local e = out(R - 0.01)
				expect.truthy(kind.sweep(e, e, root, 1, 0) ~= nil, `{kind.name}: new reach - 0.01 hits`)
			end
		end
	)

	test(
		"T-141 / A-140: set / spike (centre-tested) grow by (Diameter - TouchRefDiameter) / 2: old reach + 0.18 misses at 1.5, hits at 1.875",
		function()
			expect.near(Config.Ball.TouchRefDiameter, 1.5, 1e-12, "the size Set / Spike were tuned at")
			local growth = TouchMath.touchGrowth()
			expect.near(growth, R - OLD_R, 1e-12, "growth 0.1875 = the radius increase")
			local root = CFrame.lookAt(Vector3.new(-10, 3, 0), Vector3.new(0, 3, 0))
			local kinds: {
				{
					name: string,
					sweep: (Vector3, Vector3, CFrame, number, number) -> number?,
					out: (number) -> Vector3,
				}
			} =
				{}
			local set = TouchMath.hitShape("Set", root, 1)
			table.insert(
				kinds,
				{
					name = "Set",
					sweep = TouchMath.setSweepFraction,
					out = function(by: number): Vector3
						return set.cframe.Position + set.cframe.RightVector * (set.size.X / 2 + by)
					end,
					shape = set,
				} :: any
			)
			local spike = TouchMath.hitShape("Spike", root, 1)
			table.insert(
				kinds,
				{
					name = "Spike",
					sweep = TouchMath.spikeSweepFraction,
					out = function(by: number): Vector3
						return spike.centre + Vector3.xAxis * (spike.radius + by)
					end,
					shape = spike,
				} :: any
			)
			for _, kind in kinds do
				local shape = (kind :: any).shape
				local p = kind.out(0.18)
				-- the 1.5 ball (growth 0): the old reach + 0.18 is outside
				expect.truthy(TouchMath.segmentHitsShape(p, p, shape, 0) == nil, `{kind.name}: misses at 1.5`)
				expect.truthy(kind.sweep(p, p, root, 1, 0) ~= nil, `{kind.name}: hits at 1.875`)
				local q = kind.out(growth + 0.01)
				expect.truthy(kind.sweep(q, q, root, 1, 0) == nil, `{kind.name}: new reach + 0.01 misses`)
				local e = kind.out(growth - 0.01)
				expect.truthy(kind.sweep(e, e, root, 1, 0) ~= nil, `{kind.name}: new reach - 0.01 hits`)
				-- tolerance still adds on top (the server's Net.HitTolerance)
				local t = kind.out(growth + 0.5)
				expect.truthy(kind.sweep(t, t, root, 1, 0.6) ~= nil, `{kind.name}: + tolerance`)
			end
			-- the HitboxVisualizer draws the grown Set / Spike shape (source row)
			local vis = require("@lune/fs").readFile("src/client/Controllers/HitboxVisualizer.luau")
			expect.truthy(
				string.find(vis, "shape.size + Vector3.one * (2 * TouchMath.touchGrowth())", 1, true) ~= nil,
				"visualizer draws the grown Set / Spike"
			)
		end
	)

	test("T-141: net tape band and antenna clearance use the new radius", function()
		local top = Court.netTopY()
		local between = top + (OLD_R + R) / 2 -- above the 1.5 ball's band, inside the 1.875 ball's
		expect.truthy(BallSim.plan(straightAt(between, 0)).tapeTime ~= nil, "net top + 0.84: the tape now")
		expect.truthy(
			BallSim.plan(straightAt(top + R + 0.01, 0)).tapeTime == nil,
			"net top + r + 0.01: clean"
		)
		expect.truthy(BallSim.plan(straightAt(top - 0.01, 0)).netTime ~= nil, "below the top: the net")
		local half = Court.halfWidth()
		expect.near(BallSim.crossingHalfWidth(), half - 0.9375, 1e-12, "crossing space")
		local zBetween = half - (OLD_R + R) / 2
		expect.equal(
			BallSim.plan(straightAt(top + 3, zBetween)).faultReason,
			"Antenna",
			"0.84 inside: touches the antenna"
		)
		expect.truthy(
			BallSim.plan(straightAt(top + 3, half - R - 0.01)).faultTime == nil,
			"r + 0.01 inside: clean"
		)
	end)

	test(
		"T-141: a ball on the line by its floor contact point is IN (lines count as in), 0.01 beyond is OUT",
		function()
			local hl, hw = Court.halfLength(), Court.halfWidth()
			local y = BallSim.floorContactY()
			expect.truthy(Court.isIn(Vector3.new(hl, y, 0)), "end line outer edge: in")
			expect.truthy(Court.isIn(Vector3.new(-3, y, hw)), "side line outer edge: in")
			expect.truthy(not Court.isIn(Vector3.new(hl + 0.01, y, 0)), "0.01 beyond the end line: out")
			expect.truthy(not Court.isIn(Vector3.new(-3, y, -hw - 0.01)), "0.01 beyond the side line: out")
		end
	)

	test(
		"T-141 mutation: a hit test that doesn't add the radius misses the old reach + 0.18 the real sweeps hit",
		function()
			local root = CFrame.lookAt(Vector3.new(-10, 3, 0), Vector3.new(0, 3, 0))
			for _, kind in { "Receive", "Block", "Dive" } do
				local shape = TouchMath.hitShape(kind :: any, root, 1)
				local p = shape.cframe.Position + shape.cframe.RightVector * (shape.size.X / 2 + OLD_R + 0.18)
				expect.truthy(TouchMath.segmentHitsShape(p, p, shape, R) ~= nil, `{kind}: + radius hits`)
				expect.truthy(
					TouchMath.segmentHitsShape(p, p, shape, 0) == nil,
					`{kind}: radius not added: misses`
				)
				expect.truthy(
					TouchMath.segmentHitsShape(p, p, shape, OLD_R) == nil,
					`{kind}: the old radius: misses (the size reaches the test)`
				)
			end
		end
	)

	test("T-141: every drawn ball, shadow, marker and hitbox sphere is sized from Ball.Diameter", function()
		local function src(path: string): string
			return fs.readFile(path)
		end
		for _, path in
			{
				"src/client/Controllers/BallRenderer.luau",
				"src/client/Controllers/ReplayController.luau",
				"src/client/Controllers/BallPhysicsController.luau",
			}
		do
			expect.truthy(
				string.find(src(path), "Size = Vector3.one * Config.Ball.Diameter", 1, true) ~= nil,
				`{path}: ball part = Diameter`
			)
		end
		local renderer = src("src/client/Controllers/BallRenderer.luau")
		expect.truthy(
			string.find(renderer, "Config.Ball.Diameter * MARKER_DIAMETER_SCALE", 1, true) ~= nil,
			"marker"
		)
		expect.truthy(
			string.find(
				src("src/client/Controllers/HitboxVisualizer.luau"),
				"Radius = Config.Ball.Diameter / 2",
				1,
				true
			) ~= nil,
			"hitbox sphere"
		)
		local d = BallSim.shadow(0)
		expect.near(d, Config.Ball.Diameter * Config.Ball.ShadowScaleLow, 1e-9, "shadow on the floor")
	end)
end
