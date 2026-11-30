--!strict
-- R-055: AttackProbe (the per-attack block diagnostics MatchSim and BotService both record).

local AttackProbe = require("../src/shared/AttackProbe")
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local FACE = Vector3.new(-1, 0, 0) -- a side B blocker facing the net

return function(test)
	test("boxDistance <= 0 exactly where the block hit test touches (square-cornered inflation)", function()
		local root = CFrame.lookAt(Vector3.new(1, 11, 0), Vector3.new(0, 11, 0))
		local box, size = TouchMath.blockBox(root, 1)
		local r = Config.Ball.Diameter / 2
		-- Just inside / outside the grown box over the top edge and the top-front corner (where a Euclidean distance
		-- would be up to (sqrt 2 - 1) x radius too large: R-055's first probe read 0.26 on blocked spikes).
		for _, dir in { Vector3.new(0, 1, 0), Vector3.new(0, 1, 1).Unit, Vector3.new(1, 1, 1).Unit } do
			local half = size / 2 + Vector3.one * r
			local edge = Vector3.new(dir.X * half.X, dir.Y * half.Y, dir.Z * half.Z)
			for _, s in { 0.99, 1.01 } do
				local p = box:PointToWorldSpace(edge * s)
				local d = AttackProbe.boxDistance(p, root, 1)
				local hit = TouchMath.blockSweepHit(p, p, root, 1, 0)
				expect.equal(d <= 0, hit, `dir {dir} scale {s}: d {d}`)
			end
		end
	end)

	test("bodyAt follows the bot body model (BotBrain.rise) and lands", function()
		local vy0 = BotBrain.launchVy(1, false)
		local b: AttackProbe.Blocker = {
			id = 1,
			ground = Vector3.new(2, BotBrain.STANDING_Y, 0),
			facing = FACE,
			air = {
				t0 = 1,
				start = Vector3.new(2, BotBrain.STANDING_Y, 0),
				hvel = Vector3.zero,
				vy0 = vy0,
				landAt = BotBrain.airTime(vy0),
			},
			held = true,
			mult = 1,
			zoneUntil = 0,
		}
		local p0, a0 = AttackProbe.bodyAt(b, 0.5)
		expect.equal(a0, false, "before the take-off")
		expect.near(p0.Y, BotBrain.STANDING_Y, 1e-9)
		local p1, a1 = AttackProbe.bodyAt(b, 1.2)
		expect.equal(a1, true)
		expect.near(p1.Y, BotBrain.STANDING_Y + BotBrain.rise(vy0, 0.2), 1e-4) -- Vector3 is float32
		local _, a2 = AttackProbe.bodyAt(b, 1 + BotBrain.airTime(vy0) + 0.01)
		expect.equal(a2, false, "landed")
	end)

	test(
		"a spike straight through a held block box: seen block, real <= 0; the same path past it: neither",
		function()
			local vy0 = BotBrain.launchVy(1, false)
			local tc = 10
			local start = Vector3.new(1.5, BotBrain.STANDING_Y, 0)
			local apexT = tc - 0.2 -- the blocker is near its apex at the contact
			local blocker: AttackProbe.Blocker = {
				id = 7,
				ground = start,
				facing = FACE,
				air = {
					t0 = apexT,
					start = start,
					hvel = Vector3.zero,
					vy0 = vy0,
					landAt = BotBrain.airTime(vy0),
				},
				held = true,
				mult = 1,
				zoneUntil = 0,
			}
			local pos = AttackProbe.bodyAt(blocker, tc + 0.05)
			local boxC = TouchMath.blockBox(CFrame.lookAt(pos, pos + FACE), 1).Position
			local contact = Vector3.new(-7.5, boxC.Y + 2, 0)
			local function spike(zOff: number)
				local aim = (Vector3.new(boxC.X, boxC.Y, zOff) - contact).Unit
				return {
					t0 = tc,
					p0 = contact,
					v0 = aim * 140,
					gravity = 60, -- a real path must land (gravity 0 never does: no flight span)
					drag = 0,
				} :: any
			end
			local through =
				AttackProbe.measure(spike(0), tc, tc - 0.3, -1, { blocker }, BotBrain.gravityParams())
			expect.equal(through.seen, "block")
			expect.truthy((through.real :: number) <= 0, `real {through.real}`)
			expect.equal(through.nearest, 7)
			expect.equal(through.active, true)
			expect.near(through.lead :: number, 0.1, 1e-9)
			local wide =
				AttackProbe.measure(spike(12), tc, tc - 0.3, -1, { blocker }, BotBrain.gravityParams())
			expect.truthy(wide.seen ~= "block", `seen {wide.seen} real {wide.real} closest {wide.closest}`)
			expect.truthy((wide.real :: number) > 0, `real {wide.real}`)
		end
	)
	-- A-102: the wall (active boxes near the net, one Z span + the top) and the net-plane crossing.
	local function jumper(id: number, z: number, x: number?, held: boolean?): AttackProbe.Blocker
		local vy0 = BotBrain.launchVy(1, false)
		local start = Vector3.new(x or 1.5, BotBrain.STANDING_Y, z)
		return {
			id = id,
			ground = start,
			facing = FACE,
			air = { t0 = 9.8, start = start, hvel = Vector3.zero, vy0 = vy0, landAt = BotBrain.airTime(vy0) },
			held = if held == nil then true else held,
			mult = 1,
			zoneUntil = 0,
		}
	end

	test(
		"wall: one box = its own Z extent and top; two = the union; grounded / unheld / far bodies don't count",
		function()
			local tc = 10
			local one = AttackProbe.wall({ jumper(1, 4) }, tc) :: AttackProbe.Wall
			expect.truthy(one ~= nil, "a held jumper at the net is a wall")
			local pos = AttackProbe.bodyAt(jumper(1, 4), tc)
			local shape = TouchMath.hitShape("Block", CFrame.lookAt(pos, pos + FACE), 1)
			expect.equal(one.n, 1)
			expect.near(one.top, TouchMath.shapeTopY(shape), 1e-4)
			expect.near((one.zmin + one.zmax) / 2, shape.centre.Z, 1e-4)
			expect.truthy(one.zmax - one.zmin > 0, "a width")
			local two = AttackProbe.wall({ jumper(1, 4), jumper(2, -3) }, tc) :: AttackProbe.Wall
			expect.equal(two.n, 2)
			expect.near(two.zmax, one.zmax, 1e-4)
			expect.near(two.zmin, one.zmin - 7, 1e-4)
			expect.equal(
				AttackProbe.wall({ jumper(1, 4, nil, false) }, tc),
				nil,
				"jump without the block held"
			)
			expect.equal(AttackProbe.wall({ jumper(1, 4, 20) }, tc), nil, "deep in the court")
			expect.equal(AttackProbe.wall({ jumper(1, 4) }, 9), nil, "before the take-off")
		end
	)

	test(
		"netCross: the time and point the ball centre crosses X = 0; nil when it never does within HORIZON",
		function()
			local tc = 10
			local traj = {
				t0 = tc,
				p0 = Vector3.new(-7, 12, 2),
				v0 = Vector3.new(70, -10, 7),
				gravity = 60,
				drag = 0,
			} :: any
			local dt, p = AttackProbe.netCross(traj, tc)
			expect.near(dt :: number, 0.1, 1e-4)
			local pv = p :: Vector3
			expect.near(pv.X, 0, 1e-2)
			expect.near(pv.Z, 2.7, 1e-3)
			expect.near(pv.Y, 12 - 1 - 30 * 0.01, 1e-3)
			local back = {
				t0 = tc,
				p0 = Vector3.new(-7, 12, 0),
				v0 = Vector3.new(-30, 0, 0),
				gravity = 60,
				drag = 0,
			} :: any
			expect.equal((AttackProbe.netCross(back, tc)), nil)
			-- measure carries both into the report: the margin reads the wall at the crossing.
			local r = AttackProbe.measure(traj, tc, tc - 0.3, -1, { jumper(1, 4) }, BotBrain.gravityParams())
			expect.near(r.netT :: number, 0.1, 1e-4)
			expect.near(r.netY :: number, pv.Y, 1e-3)
			expect.truthy(r.wall ~= nil and r.wallNet ~= nil, "wall at contact and at the crossing")
			local wn = AttackProbe.wall({ jumper(1, 4) }, tc + (r.netT :: number)) :: AttackProbe.Wall
			expect.near((r.wallNet :: AttackProbe.Wall).top, wn.top, 1e-6)
		end
	)
end
