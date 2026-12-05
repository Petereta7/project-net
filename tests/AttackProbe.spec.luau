--!strict
-- R-055: AttackProbe (the per-attack block diagnostics MatchSim and BotService both record).

local AttackProbe = require("../src/shared/AttackProbe")
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local JumpMath = require("../src/shared/JumpMath")
local StillpointMath = require("../src/shared/StillpointMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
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

	-- Mutation rows (STANDBY, Coder B): an 86-mutant sweep over src/shared/AttackProbe.luau against this spec and its
	-- fast requirers (AimCue, HeatMap, TeamDefence; MatchSim / BotService feed it on the slow tier) left 62 survivors:
	-- bodyAt's carry / vertical speed / airborne edges, the sphere and rotated shapes, wall's fold, netCross's edges, the
	-- payload handed to StillpointMath and every field of the real-flight scan. The four rows below kill 57 of them.
	-- Equivalent (5): wall's `|X| <= MaxNetDistance + 2` pre-filter, dropped or tightened to MaxNetDistance (blockActive
	-- already requires blockInNetRange, |X| <= MaxNetDistance); netCross without `prev = t` (Trajectory X is monotone,
	-- so bisecting [tc, t] finds the same single crossing to 1e-5); shapeHalfZ without the UpVector term (the probe never
	-- leans the box, so UpVector is +Y and its Z is 0); the report's box built at x1 (blockBox's centre doesn't scale).

	local function airBlocker(
		id: number,
		start: Vector3,
		t0: number,
		opts: {
			hvel: Vector3?,
			hold: number?,
			accel: number?,
			held: boolean?,
			mult: number?,
			facing: Vector3?,
			zone: number?,
		}?
	): AttackProbe.Blocker
		local o = opts or {}
		local vy0 = BotBrain.launchVy(1, false)
		return {
			id = id,
			ground = start,
			facing = o.facing or FACE,
			air = {
				t0 = t0,
				start = start,
				hvel = o.hvel or Vector3.zero,
				vy0 = vy0,
				landAt = BotBrain.airTime(vy0),
				hold = o.hold,
				accel = o.accel,
			},
			held = if o.held == nil then true else o.held,
			mult = o.mult or 1,
			zoneUntil = o.zone or 0,
		}
	end

	test(
		"mutation: bodyAt carries X and Z with hold / accel, vy from vyAfter, airborne on [t0, t0 + landAt), lands on the carried spot",
		function()
			local start = Vector3.new(1, BotBrain.STANDING_Y, -2)
			local b = airBlocker(
				1,
				start,
				0, -- t0 = 0: tau = t exactly, so the landAt edge is hit bit for bit
				{ hvel = Vector3.new(6, 0, -8), hold = 0.1, accel = 30, facing = FACE }
			)
			b.ground = Vector3.new(9, BotBrain.STANDING_Y, 9) -- the body's spot when no jump applies: not the landing
			local air = b.air :: AttackProbe.Air
			local p0, a0, v0 = AttackProbe.bodyAt(b, 0)
			expect.equal(a0, true, "airborne on the take-off frame (tau = 0)")
			expect.vecNear(p0, start, 1e-4)
			expect.near(v0, air.vy0, 1e-9)
			local tau = 0.3
			local off = JumpMath.carry(air.hvel, tau, air.hold, air.accel)
			expect.truthy((off - air.hvel * tau).Magnitude > 0.5, "the decel after the hold matters at 0.3 s")
			local p1, a1, v1 = AttackProbe.bodyAt(b, tau)
			expect.equal(a1, true)
			expect.vecNear(
				p1,
				Vector3.new(
					start.X + off.X,
					BotBrain.STANDING_Y + BotBrain.rise(air.vy0, tau),
					start.Z + off.Z
				),
				1e-4
			)
			local vy = JumpMath.vyAfter(air.vy0, tau, BotBrain.G, BotBrain.window(), BotBrain.cut())
			expect.truthy(math.abs(vy) > 1 and math.abs(vy - air.vy0) > 1, `vy {vy} is neither 0 nor vy0`)
			expect.near(v1, vy, 1e-9)
			local land = JumpMath.carry(air.hvel, air.landAt, air.hold, air.accel)
			local p2, a2, v2 = AttackProbe.bodyAt(b, air.landAt)
			expect.equal(a2, false, "landed at tau = landAt exactly")
			expect.vecNear(p2, Vector3.new(start.X + land.X, BotBrain.STANDING_Y, start.Z + land.Z), 1e-4)
			expect.equal(v2, 0)
			local p3 = AttackProbe.bodyAt(b, air.landAt + 1)
			expect.vecNear(p3, p2, 1e-6, "stays on the landing spot, not the ground field")
		end
	)

	test(
		"mutation: sphere distance and half-width; wall folds a rotated / scaled box and three bodies",
		function()
			local tc = 10
			-- Sphere block shape (T-111 part 1b): distance to the sphere minus the ball radius; the wall is 2 radii wide.
			Tune.withOverrides({ ["Block.Shape"] = 1 }, function()
				local root = CFrame.lookAt(Vector3.new(1, 11, 0), Vector3.new(0, 11, 0))
				local shape = TouchMath.hitShape("Block", root, 1)
				expect.equal(shape.sphere, true)
				local p = shape.centre + Vector3.new(-1, 2, 3)
				expect.near(
					AttackProbe.boxDistance(p, root, 1),
					(p - shape.centre).Magnitude - shape.radius - Config.Ball.Diameter / 2,
					1e-5
				)
				local w = AttackProbe.wall(
					{ airBlocker(1, Vector3.new(1.5, BotBrain.STANDING_Y, 4), 9.8) },
					tc
				) :: AttackProbe.Wall
				local pos =
					AttackProbe.bodyAt(airBlocker(1, Vector3.new(1.5, BotBrain.STANDING_Y, 4), 9.8), tc)
				local s = TouchMath.hitShape("Block", CFrame.lookAt(pos, pos + FACE), 1)
				expect.near(w.zmax - w.zmin, 2 * s.radius, 1e-4)
			end)
			-- A box on a body facing 30 degrees off the net, hitbox x1.5: the Z span is the box's corners' span, around
			-- the rotated box's own centre, and the top is the scaled box's.
			local facing = Vector3.new(-math.cos(math.rad(30)), 0, math.sin(math.rad(30)))
			local b =
				airBlocker(1, Vector3.new(1.5, BotBrain.STANDING_Y, 4), 9.8, { facing = facing, mult = 1.5 })
			local w = AttackProbe.wall({ b }, tc) :: AttackProbe.Wall
			local pos = AttackProbe.bodyAt(b, tc)
			local shape = TouchMath.hitShape("Block", CFrame.lookAt(pos, pos + facing), 1.5)
			local zmin, zmax = math.huge, -math.huge
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local c = shape.cframe:PointToWorldSpace(
							Vector3.new(sx * shape.size.X / 2, sy * shape.size.Y / 2, sz * shape.size.Z / 2)
						)
						zmin, zmax = math.min(zmin, c.Z), math.max(zmax, c.Z)
					end
				end
			end
			expect.near(w.zmin, zmin, 1e-3)
			expect.near(w.zmax, zmax, 1e-3)
			expect.near(w.top, TouchMath.shapeTopY(shape), 1e-4)
			local unscaled = TouchMath.hitShape("Block", CFrame.lookAt(pos, pos + facing), 1)
			expect.truthy(w.top - TouchMath.shapeTopY(unscaled) > 0.1, "the x1.5 box is taller")
			-- Three bodies: the tallest is in the middle of the list and the lowest Z first, so the fold must keep the
			-- running min / max / count, not the last body's.
			local three = AttackProbe.wall({
				airBlocker(1, Vector3.new(1.5, BotBrain.STANDING_Y, -6), 9.8),
				airBlocker(2, Vector3.new(1.5, BotBrain.STANDING_Y, 0), 9.8, { mult = 1.5 }),
				airBlocker(3, Vector3.new(1.5, BotBrain.STANDING_Y, 6), 9.8),
			}, tc) :: AttackProbe.Wall
			local lo =
				AttackProbe.wall({ airBlocker(1, Vector3.new(1.5, BotBrain.STANDING_Y, -6), 9.8) }, tc) :: AttackProbe.Wall
			local mid = AttackProbe.wall(
				{ airBlocker(2, Vector3.new(1.5, BotBrain.STANDING_Y, 0), 9.8, { mult = 1.5 }) },
				tc
			) :: AttackProbe.Wall
			local hi =
				AttackProbe.wall({ airBlocker(3, Vector3.new(1.5, BotBrain.STANDING_Y, 6), 9.8) }, tc) :: AttackProbe.Wall
			expect.equal(three.n, 3)
			expect.near(three.zmin, lo.zmin, 1e-6)
			expect.near(three.zmax, hi.zmax, 1e-6)
			expect.near(three.top, mid.top, 1e-6)
			expect.truthy(mid.top > hi.top, "the middle body is the tallest")
		end
	)

	test(
		"mutation: netCross on the plane, to 1e-5 on the far side, up to HORIZON exactly; facingYaw rounds half up",
		function()
			local tc = 10
			local function line(vx: number): any
				return {
					t0 = tc,
					p0 = Vector3.new(-7, 12, 2),
					v0 = Vector3.new(vx, -10, 7),
					gravity = 60,
					drag = 0,
				}
			end
			-- Off the 1/240 grid: bisection, and the point returned is past the plane.
			local want = 7 / 70.3
			local dt, p = AttackProbe.netCross(line(70.3), tc)
			expect.near(dt :: number, want, 2e-5)
			expect.truthy((p :: Vector3).X > 0, `the point is on the far side: X {(p :: Vector3).X}`)
			expect.vecNear(p :: Vector3, Trajectory.positionAt(line(70.3), tc + (dt :: number)), 1e-4)
			-- Exactly on the plane at the contact.
			local on: any =
				{ t0 = tc, p0 = Vector3.new(0, 12, 2), v0 = Vector3.new(30, 0, 0), gravity = 60, drag = 0 }
			local dt0, p0 = AttackProbe.netCross(on, tc)
			expect.equal(dt0, 0)
			expect.vecNear(p0 :: Vector3, Vector3.new(0, 12, 2), 1e-6)
			-- Late crossings: 0.45 s is inside HORIZON; 0.602 s is past it (the last sample is tc + HORIZON exactly).
			expect.near(AttackProbe.netCross(line(7 / 0.45), tc) :: number, 0.45, 2e-5)
			expect.equal((AttackProbe.netCross(line(7 / 0.602), tc)), nil)
			-- facingYaw rounds to 0.1 degree half up: 20.07 -> 20.1.
			local n = BotBrain.netFacing(-1)
			local yawDir: Vector3? = nil
			for _, sgn in { 1, -1 } do
				local a = math.rad(20.07) * sgn
				local d = CFrame.Angles(0, a, 0):VectorToWorldSpace(n)
				local y = AttackProbe.netYaw(d, -1)
				if y and y > 0 then
					yawDir = d
				end
			end
			expect.near(AttackProbe.netYaw(yawDir :: Vector3, -1) :: number, 20.07, 1e-3)
			expect.near(AttackProbe.facingYaw(yawDir :: Vector3, -1) :: number, 20.1, 1e-9)
		end
	)

	-- The real-flight scan, written out: every sample STEP apart to HORIZON, stopping on the floor or past the reach line;
	-- every body near the net at contact, at its own position at each sample, with its own hitbox.
	local function scan(traj: any, tc: number, hitterSide: number, blockers: { AttackProbe.Blocker })
		local reach = Config.Block.MaxNetDistance
			+ 2 * (math.abs(Tune.get("Block.BoxForward")) + Tune.get("Block.Depth") + math.abs(
				Tune.get("Block.BoxSide")
			))
			+ Config.Ball.Diameter
		local near = {}
		for _, b in blockers do
			if math.abs(AttackProbe.bodyAt(b, tc).X) <= Config.Block.MaxNetDistance + 2 then
				table.insert(near, b)
			end
		end
		local real: number? = nil
		local best: { [number]: { d: number, at: number, y: number } } = {}
		for i = 0, math.floor(AttackProbe.HORIZON / AttackProbe.STEP) do
			local t = tc + i * AttackProbe.STEP
			local p = Trajectory.positionAt(traj, t)
			if p.Y < Config.Ball.Diameter / 2 or p.X * -hitterSide > reach then
				break
			end
			for _, b in near do
				local pos, airborne = AttackProbe.bodyAt(b, t)
				local f = TouchMath.flatUnit(b.facing) or Vector3.xAxis
				local d = AttackProbe.boxDistance(p, CFrame.lookAt(pos, pos + f), b.mult)
				if best[b.id] == nil or d < best[b.id].d then
					best[b.id] = { d = d, at = t - tc, y = pos.Y }
				end
				if
					b.held
					and airborne
					and TouchMath.blockActive(true, true, pos)
					and (real == nil or d < real :: number)
				then
					real = d
				end
			end
		end
		local nearest: AttackProbe.Blocker? = nil
		for _, b in near do
			if
				best[b.id] and (nearest == nil or best[b.id].d < best[(nearest :: AttackProbe.Blocker).id].d)
			then
				nearest = b
			end
		end
		return real, nearest, if nearest then best[(nearest :: AttackProbe.Blocker).id] else nil
	end

	local function checkScan(
		label: string,
		r: AttackProbe.Report,
		traj: any,
		tc: number,
		side: number,
		blockers: { AttackProbe.Blocker }
	)
		local real, nb, cur = scan(traj, tc, side, blockers)
		expect.equal(r.real, real, `{label}: real`)
		expect.equal(r.nearest, if nb then nb.id else nil, `{label}: nearest`)
		if nb and cur then
			expect.equal(r.closest, cur.d, `{label}: closest`)
			expect.equal(r.closestAt, cur.at, `{label}: closestAt`)
			expect.equal(r.closestRootY, cur.y, `{label}: closestRootY`)
			local pos, airborne = AttackProbe.bodyAt(nb, tc)
			local f = TouchMath.flatUnit(nb.facing) or Vector3.xAxis
			local box = TouchMath.hitShape("Block", CFrame.lookAt(pos, pos + f), nb.mult).cframe.Position
			expect.vecNear(r.box :: Vector3, box, 1e-6, `{label}: box`)
			expect.equal(r.airborne, airborne, `{label}: airborne`)
			expect.equal(r.held, nb.held and airborne, `{label}: held`)
			expect.equal(r.active, nb.held and airborne and TouchMath.blockInNetRange(pos), `{label}: active`)
		end
		return nb, cur
	end

	test(
		"mutation: measure hands StillpointMath the bodies at contact and scans the flight field by field",
		function()
			local tc = 10
			local Y = BotBrain.STANDING_Y
			-- 3: a held jumper off the path, drifting in Z with a hold / decel, facing off the net, in a Zone.
			local a = airBlocker(3, Vector3.new(1.5, Y, -5), tc - 0.2, {
				hvel = Vector3.new(0, 0, 6),
				hold = 0.05,
				accel = 20,
				facing = Vector3.new(-1, 0, 0.5),
				zone = tc + 1,
			})
			-- 5: held, x1.5, takes off after the ball has passed (grounded through the scan): the nearest body.
			local b = airBlocker(
				5,
				Vector3.new(1.2, Y, 1.5),
				tc + 0.5,
				{ mult = 1.5, facing = Vector3.new(-1, 0, -0.2) }
			)
			-- 4: airborne without the block held, moving toward the path.
			local c =
				airBlocker(4, Vector3.new(2, Y, 6), tc - 0.1, { hvel = Vector3.new(0, 0, -10), held = false })
			-- 6: just outside the near-net filter, standing under the path with a x3 box (the ball goes through it); 8: deep, facing straight up (no flat facing).
			local e: AttackProbe.Blocker = {
				id = 6,
				ground = Vector3.new(6.6, Y, 1.5),
				facing = FACE,
				held = false,
				mult = 3,
				zoneUntil = 0,
			}
			local d: AttackProbe.Blocker = {
				id = 8,
				ground = Vector3.new(14, Y, 0),
				facing = Vector3.yAxis,
				held = false,
				mult = 1,
				zoneUntil = 0,
			}
			local blockers = { a, b, c, e, d }
			local contact = Vector3.new(-6, 9, 0)
			local traj: any = {
				t0 = tc,
				p0 = contact,
				v0 = (Vector3.new(3, 6, 1.5) - contact).Unit * 60,
				gravity = 60,
				drag = 0,
			}
			local gravity = BotBrain.gravityParams()
			local spy: any = nil
			local orig = StillpointMath.defendersFromPayload
			local SM = StillpointMath :: any
			SM.defendersFromPayload = function(payload, side, gameT, g)
				spy = { payload = payload, side = side, t = gameT, g = g }
				return orig(payload, side, gameT, g)
			end
			local ok, r = pcall(AttackProbe.measure, traj, tc, nil, -1, blockers, gravity)
			SM.defendersFromPayload = orig
			expect.truthy(ok, tostring(r))
			local report = r :: AttackProbe.Report
			-- The net-plane crossing's Y and Z both carried (the path drifts in Z, so they differ).
			local nt, np = AttackProbe.netCross(traj, tc)
			expect.equal(report.netT, nt)
			expect.equal(report.netY, (np :: Vector3).Y)
			expect.equal(report.netZ, (np :: Vector3).Z)
			expect.truthy(math.abs((np :: Vector3).Z - (np :: Vector3).Y) > 1, "netZ differs from netY")
			-- The payload: one entry per body at the contact.
			expect.equal(spy.side, -1)
			expect.equal(spy.t, tc)
			expect.equal(spy.g, gravity)
			for _, bl in blockers do
				local e0 = spy.payload[tostring(bl.id)]
				local pos, airborne, vy = AttackProbe.bodyAt(bl, tc)
				local hv = Vector3.zero
				if airborne then
					local air = bl.air :: AttackProbe.Air
					local _, h = JumpMath.carry(air.hvel, tc - air.t0, air.hold, air.accel)
					hv = h
				end
				expect.vecNear(e0.pos, pos, 1e-6, `{bl.id} pos`)
				expect.vecNear(e0.vel, hv + Vector3.new(0, vy, 0), 1e-4, `{bl.id} vel`)
				expect.vecNear(
					e0.facing,
					TouchMath.flatUnit(bl.facing) or BotBrain.netFacing(1),
					1e-6,
					`{bl.id} facing`
				)
				expect.equal(e0.airborne, airborne, `{bl.id} airborne`)
				expect.equal(
					e0.block,
					bl.held and airborne and TouchMath.blockInNetRange(pos),
					`{bl.id} block`
				)
				expect.equal(e0.zoneUntil, bl.zoneUntil, `{bl.id} zoneUntil`)
				expect.equal(e0.standY, Y, `{bl.id} standY`)
			end
			expect.vecNear(
				spy.payload["3"].vel,
				Vector3.new(0, spy.payload["3"].vel.Y, 3),
				1e-4,
				"decelerated drift 6 -> 3"
			)
			expect.equal(report.jumpers, 1, "only 3 is active (4 is airborne, unheld)")
			-- The flight: nearest is 5 (the middle of the list), grounded and held at the contact; no hitter take-off -> no lead.
			local nb = checkScan("through", report, traj, tc, -1, blockers)
			expect.equal(nb and nb.id, 5)
			expect.equal(report.lead, nil)
			expect.equal(report.airborne, false)
			expect.equal(report.held, false)
			expect.equal(report.active, false)
			expect.truthy(
				report.real ~= nil and report.real ~= report.closest,
				"real comes from an active box only"
			)
			-- A ball on the floor at the contact measures nothing.
			local floorTraj: any =
				{ t0 = tc, p0 = Vector3.new(-6, 0.5, 0), v0 = Vector3.new(60, 0, 0), gravity = 60, drag = 0 }
			local fr = AttackProbe.measure(floorTraj, tc, nil, -1, blockers, gravity)
			expect.equal(fr.nearest, nil)
			expect.equal(fr.real, nil)
			-- A hitter deeper than the reach line on its own side: the scan runs (the line is on the blockers' side).
			local deep = Vector3.new(-10.5, 10, 0)
			local deepTraj: any = {
				t0 = tc,
				p0 = deep,
				v0 = (Vector3.new(1.5, 7, 1.5) - deep).Unit * 70,
				gravity = 60,
				drag = 0,
			}
			local dn = checkScan(
				"deep hitter",
				AttackProbe.measure(deepTraj, tc, nil, -1, blockers, gravity),
				deepTraj,
				tc,
				-1,
				blockers
			)
			expect.truthy(dn ~= nil, "a nearest body from a deep contact")
			-- A body running alongside the ball, closing in Z: the closest approach is the last sample before the reach
			-- line (X 9.475), so the line's distance decides closestAt.
			local runner = airBlocker(9, Vector3.new(-1, Y, 0), tc - 0.2, { hvel = Vector3.new(20, 0, 15) })
			local rp, _, rvy = AttackProbe.bodyAt(runner, tc)
			local box0 = TouchMath.hitShape("Block", CFrame.lookAt(rp, rp + FACE), 1).centre
			-- The ball keeps the box's X (both 20 studs/s) and meets its height at the reach line (gravity solved for
			-- that), so the Z gap decides the distance: 10 studs at contact, closing at 15 studs/s.
			local lineAt = (9.475 - box0.X) / 20
			local endY = AttackProbe.bodyAt(runner, tc + lineAt).Y + (box0.Y - rp.Y)
			local runTraj: any = {
				t0 = tc,
				p0 = Vector3.new(box0.X, box0.Y, box0.Z + 10),
				v0 = Vector3.new(20, rvy, 0),
				gravity = 2 * (box0.Y + rvy * lineAt - endY) / (lineAt * lineAt),
				drag = 0,
			}
			local rn, rc = checkScan(
				"runner",
				AttackProbe.measure(runTraj, tc, tc - 0.3, -1, { runner }, gravity),
				runTraj,
				tc,
				-1,
				{ runner }
			)
			expect.equal(rn and rn.id, 9)
			expect.truthy(
				rc ~= nil and math.abs(rc.at - lineAt) < 2 * AttackProbe.STEP,
				`closest at the reach line: {rc and rc.at} vs {lineAt}`
			)
			expect.truthy(rc ~= nil and rc.d > 0, "still closing when the scan stops")
		end
	)
end
