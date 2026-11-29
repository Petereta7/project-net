--!strict
-- R-063 fix 1: receive by the box, not the root (BotBrain.receiveRoot / BotBrain.receiveIntercept).
--   * receiveRoot: the root it returns holds the ball in the receive box (TouchMath's own box test, tolerance 0) with
--     the margin to spare; a ball already in the box needs no move; a ball outside the height band has no root;
--   * a ball passing 4 studs to the side of a standing bot is planned with (almost) no move; the old exact point needs
--     the full 4 studs;
--   * a ball reachable only by the box's front edge is planned; one beyond the box's reach is not;
--   * the intercept is the earliest makeable sample (the one before it is not makeable);
--   * end to end: the BotDriver body stepped onto the planned task (goal = the root, facing as receiveTask, the late
--     stance) has the ball in its receive box inside the press window, in the stance, for every planned intercept of a
--     table of ball paths x bot starts at 30 / 60 / 144 fps ("never plans a receive it can't make");
--   * backupMeets stops at the landing (BallSim.floorContactY, not the ball radius): a box met only after the landing
--     doesn't count (it gave a no_ball press on the landing frame in the ownersMiss run, seed 8502);
--   * Bot.ReceiveIntercept 0 ships the old exact point (a TuneList row; the sim hash is checked by the sweep).
--   * R-094 near-net balls: a feint landing 0.8 stud off the net with 0.9 s of hang is planned for a defender 2-3
--     studs away, its root >= NET_CLEAR, and the stepped body touches it at 30 / 60 / 144 fps; one landing at 0.3
--     is now playable (R-097); the miss audit calls the dropped 0.8 ball reachable (BotTeam.netPlayable, the
--     planner's rule); netClampRoot refuses a clamp that loses the box.
--   * R-097 the near-net gate is the ball centre on our side (BotTeam.NET_PLAY_EPS 0.05, BallSim.plan's centre-based
--     net): a centre within 0.05 of the net is refused (both sides); A's Studio batch offline (x 0.3 / 0.5 / 0.8 / 1.0
--     x 9 z x 2 defender starts, side B's setter target) is all planned with the root >= NET_CLEAR and touched by the
--     stepped body at 30 / 60 / 144 fps (no facing-along-net fallback needed); the miss audit counts a dropped 0.5 ball.
-- Mutation check (run once, reverted): receiveRoot returning the ball's flat point makes the side-ball row fail.
-- R-094 mutations (run once, reverted): the old ball gate `p.X * side >= 1` in receiveIntercept fails the 0.8 row;
-- dropping netClampRoot there fails it too (the start at x 0.3); no netPlayable in missAudit fails the audit row.
-- R-097 mutation (run once, reverted): netPlayable back to R-094's `> Ball.Diameter / 2` fails A's batch row (x 0.5 /
-- 0.8 refused) and the audit row (0.5 not reachable).

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Trajectory = require("../src/shared/Trajectory")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Body = BotDriver.Body
type Task = BotBrain.Task

local STAND = BotBrain.STANDING_Y
local SIDE = 1
local R = Config.Ball.Diameter / 2
local SETTER = Vector3.new(8, 0, 0)

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function flatDist(a: Vector3, b: Vector3): number
	return (flat(a) - flat(b)).Magnitude
end

local function facingFor(p: Vector3, target: Vector3): Vector3
	return TouchMath.flatUnit(flat(target) - flat(p)) or BotBrain.netFacing(SIDE)
end

-- How far inside the receive box (root `root` facing `facing`) the ball centre `p` is: min over the axes of
-- half-extent + radius - |local| (negative = outside).
local function inside(p: Vector3, root: Vector3, facing: Vector3): number
	local box, size = TouchMath.receiveBox(CFrame.new(root, root + facing), 1)
	local l = box:PointToObjectSpace(p)
	local h = size / 2 + Vector3.one * R
	return math.min(h.X - math.abs(l.X), h.Y - math.abs(l.Y), h.Z - math.abs(l.Z))
end

-- The planner's cost model for a test bot: start delay + travel at the cruise speed (BotBrain.motion).
local function costFrom(from: Vector3, stamina: number, delay: number): (Vector3) -> number
	return function(root: Vector3): number
		return delay + BotBrain.motion.travel(flatDist(from, root), stamina)
	end
end

-- A ball dropping onto (x, z) at `tLand`, launched from (x + dx, 0.5 + ..., z + dz) style: a lob from `from` that
-- reaches `to` (height STAND) after `flight` s (gravity only, no drag).
local function lob(from: Vector3, to: Vector3, flight: number): Trajectory.Trajectory
	local g = Config.Ball.Gravity
	local v = (to - from) / flight + Vector3.new(0, 0.5 * g * flight, 0)
	return Trajectory.new(from, v, 0, nil, g, 0)
end

local function newBody(pos: Vector3): Body
	return {
		pos = pos,
		prevPos = pos,
		vel = Vector3.zero,
		facing = BotBrain.netFacing(SIDE),
		side = SIDE,
		air = nil,
		lastAir = nil,
		chargeFrom = nil,
		spikeFrom = nil,
		blockHeld = false,
		stance = false,
		dive = nil,
		press = nil,
		task = nil,
		passive = false,
	}
end

local function adapter(stamina: number): BotDriver.Adapter
	return {
		staminaValue = function(): number
			return stamina
		end,
		stamina = function(_dt: number, _g: number, _sprinting: boolean) end,
		jumpCharge = function(charge: number, _g: number): number
			return charge
		end,
		diveAllowed = function(_g: number): boolean
			return true
		end,
		takeoff = function(_g: number, _info: BotDriver.Takeoff) end,
		landed = function(_air: BotDriver.Air, _held: boolean, _g: number) end,
		grounded = function(_g: number) end,
		dove = function(_g: number, _predive: boolean) end,
		toss = function(task: Task, _g: number)
			task.tossAt = nil
		end,
		pressAllowed = function(_task: Task, _kind: string, _g: number): boolean
			return true
		end,
		pressed = function(_kind: string, _g: number) end,
		pressExpired = function(_kind: string) end,
		finish = function(_g: number) end,
	}
end

-- The task BotBrain.receiveTask builds from an intercept (no aim noise: difficulty 1).
local function taskOf(ic: BotBrain.Intercept, target: Vector3): Task
	local dir = facingFor(ic.ball, target)
	return {
		kind = "receive",
		goal = ic.root,
		goalAt = ic.t - 0.1,
		facing = dir,
		pressKind = "Receive",
		pressAt = ic.t - 0.05,
		aim = dir,
		charge = 0,
		stanceFrom = ic.t - BotBrain.STANCE_LEAD,
	}
end

-- Steps the body from 0 with the ball on `traj`; true when, on some frame inside the press window, the body is
-- grounded, in the stance, and the frame's ball move (seen from the body, as MatchSim / BotService sweep it) touches
-- its receive box (tolerance 0).
local function touches(
	b: Body,
	a: BotDriver.Adapter,
	traj: Trajectory.Trajectory,
	dt: number,
	untilT: number
): boolean
	local g = 0
	while g < untilT - 1e-9 do
		local g1 = g + dt
		local before = b.pos
		BotDriver.stepBody(b, a, g, g1)
		local press = b.press
		if press and b.stance and g1 >= press.from then
			local from, to = TouchMath.bodySegment(
				Trajectory.positionAt(traj, math.max(g, press.from)),
				Trajectory.positionAt(traj, g1),
				before,
				b.pos,
				b.pos
			)
			if TouchMath.receiveSweepHit(from, to, CFrame.new(b.pos, b.pos + b.facing), 1, 0) then
				return true
			end
		end
		g = g1
	end
	return false
end

return function(test)
	test(
		"R-063 fix 1 receiveRoot: the root holds the ball in the box with the margin; no move when already in",
		function()
			local margin = Tune.get("Bot.ReceiveBoxMargin")
			local from = Vector3.new(20, STAND, 0)
			local n, held = 0, 0
			for _, dy in { -2.5, -1.5, -0.5, 0, 0.8, 1.6, 2.4 } do
				for _, dz in { -9, -6, -4, -1, 0, 3, 7 } do
					for _, dx in { -6, -3, -1, 0, 2, 5 } do
						for _, target in { SETTER, Vector3.new(8, 0, 20), Vector3.new(30, 0, -25) } do
							local p = from + Vector3.new(dx, dy, dz)
							local f = facingFor(p, target)
							local root = BotBrain.receiveRoot(p, from, f, margin)
							n += 1
							if root then
								held += 1
								expect.near(root.Y, STAND, 1e-6, "root at standing height")
								local d = inside(p, root, f)
								expect.truthy(
									d >= margin - 1e-3,
									`ball {p} only {d} inside the box of {root}`
								)
								if inside(p, from, f) >= margin then
									expect.truthy(
										flatDist(root, from) < 1e-3,
										`ball {p} already in the box, moved to {root}`
									)
								end
							else
								-- no root: the ball is outside the box's height band (no horizontal move can hold it)
								expect.truthy(
									math.abs(dy) > 1.2,
									`ball {p} (dy {dy}) in the band but no root`
								)
							end
						end
					end
				end
			end
			expect.truthy(held > n / 2, `most samples held ({held} / {n})`)
		end
	)

	test(
		"R-063 fix 1 a ball 4 studs to the side of a standing bot: planned with almost no move (old point: 4 studs)",
		function()
			local from = Vector3.new(20, STAND, 0)
			local landing = Vector3.new(20, STAND, 4)
			local traj = lob(Vector3.new(-10, 8, 4), landing, 1.4)
			local ic = BotBrain.receiveIntercept(traj, from, 0, 3, SIDE, SETTER, costFrom(from, 100, 0.12))
			expect.truthy(ic ~= nil, "planned")
			local i = ic :: BotBrain.Intercept
			expect.truthy(flatDist(i.root, from) <= 0.5, `moved {flatDist(i.root, from)} studs`)
			-- the old exact point: the ball's descent through STAND + 0.2
			local tOld = Trajectory.timeAtHeight(traj, STAND + 0.2) :: number
			local pOld = Trajectory.positionAt(traj, tOld)
			expect.truthy(flatDist(pOld, from) >= 3.9, `old point {flatDist(pOld, from)} studs away`)
			expect.truthy(i.t <= tOld + 1e-9, "no later than the old contact")
		end
	)

	test(
		"R-063 fix 1 front-edge reach: planned when only the box's edge makes it; beyond the box: not",
		function()
			-- the bot faces -X (toward the setter at x 8); the ball drops almost straight down 14 studs in front: the old
			-- exact point needs 0.12 + 14 / 24.4 = 0.69 s, too late; the box's low front edge (~2.5 studs) makes it. A steep
			-- ball, so the point under it doesn't drift toward the bot.
			local from = Vector3.new(30, STAND, 0)
			local land = Vector3.new(16, STAND, 0)
			local flight = 0.12 + 0.1 + 11 / 24.4 + 0.02
			local traj = lob(Vector3.new(15.6, 14, 0), land, flight)
			local cost = costFrom(from, 100, 0.12)
			local ic = BotBrain.receiveIntercept(traj, from, 0, flight + 1, SIDE, SETTER, cost)
			expect.truthy(ic ~= nil, "front edge planned")
			local tOld = Trajectory.timeAtHeight(traj, STAND + 0.2) :: number
			local pOld = Trajectory.positionAt(traj, tOld)
			expect.truthy(
				cost(Vector3.new(pOld.X, STAND, pOld.Z)) > tOld - 0.1,
				"the old exact point is infeasible"
			)
			-- 6 studs farther: no box reaches it in time
			local far = lob(Vector3.new(9.6, 14, 0), Vector3.new(10, STAND, 0), flight)
			expect.truthy(
				BotBrain.receiveIntercept(far, from, 0, flight + 1, SIDE, SETTER, cost) == nil,
				"beyond the box: none"
			)
		end
	)

	test("R-063 fix 1 the intercept is the earliest makeable sample", function()
		local margin = Tune.get("Bot.ReceiveBoxMargin")
		local step = BotBrain.INTERCEPT_STEP
		local checked = 0
		for _, startZ in { -12, -4, 0, 6, 14 } do
			for _, landZ in { -10, 0, 9 } do
				local from = Vector3.new(26, STAND, startZ)
				local traj = lob(Vector3.new(-15, 9, 0), Vector3.new(22, STAND, landZ), 1.2)
				local cost = costFrom(from, 100, 0.12)
				local ic = BotBrain.receiveIntercept(traj, from, 0, 3, SIDE, SETTER, cost)
				if ic then
					checked += 1
					local tp = ic.t - step
					if tp > BotBrain.REACTION + 1e-9 then
						local p = Trajectory.positionAt(traj, tp)
						local root = BotBrain.receiveRoot(p, from, facingFor(p, SETTER), margin)
						expect.truthy(
							root == nil or cost(root) > tp - 0.1,
							`start z {startZ} land z {landZ}: the sample before {ic.t} is makeable`
						)
					end
				end
			end
		end
		expect.truthy(checked >= 8, `enough planned cases ({checked})`)
	end)

	test(
		"R-063 fix 1 end to end: every planned intercept is touched by the stepped body, in the stance",
		function()
			local planned, touched = 0, 0
			for _, fps in { 30, 60, 144 } do
				for _, stamina in { 100, 0.5 } do
					for _, start in
						{ Vector3.new(36, STAND, -10), Vector3.new(24, STAND, 0), Vector3.new(14, STAND, 12) }
					do
						for _, land in
							{
								Vector3.new(20, STAND, 0),
								Vector3.new(30, STAND, 8),
								Vector3.new(12, STAND, -6),
							}
						do
							for _, flight in { 0.6, 0.9, 1.3 } do
								local traj = lob(Vector3.new(-18, 9, land.Z * 0.5), land, flight)
								local ic = BotBrain.receiveIntercept(
									traj,
									start,
									0,
									flight + 1,
									SIDE,
									SETTER,
									costFrom(start, stamina, 0)
								)
								if ic then
									planned += 1
									local b = newBody(start)
									b.task = taskOf(ic, SETTER)
									local ok = touches(b, adapter(stamina), traj, 1 / fps, ic.t + 0.3)
									expect.truthy(
										ok,
										`fps {fps} stamina {stamina} start {start} land {land} flight {flight}: no touch (t {ic.t})`
									)
									touched += 1
								end
							end
						end
					end
				end
			end
			expect.truthy(planned >= 40, `enough planned intercepts ({planned})`)
			expect.equal(touched, planned)
		end
	)

	test(
		"R-063 fix 1 backupMeets: a box met only after the landing (by the last frame's chord) doesn't count",
		function()
			-- low, fast (and steep: the seed 8502 case was a spike) balls toward the box: find ones whose 60 Hz chord into the landing frame reaches the box past the
			-- landing point (BallSim.floorContactY) while the piece up to the landing doesn't. The old loop (floor at the
			-- ball radius, unclipped chord) called them met: a no_ball press on the landing frame (seed 8502).
			local spot = Vector3.new(20, STAND, 0)
			local f = BotBrain.netFacing(SIDE)
			local box, size = TouchMath.receiveBox(CFrame.new(spot, spot + f), 1)
			local floorY = BallSim.floorContactY()
			local g = Config.Ball.Gravity
			local step = 1 / 60
			local found = 0
			local function check(traj: Trajectory.Trajectory, label: string)
				local a = Trajectory.positionAt(traj, 0)
				for n = 1, 60 do
					local b = Trajectory.positionAt(traj, n * step)
					if b.Y < floorY then
						local land = a:Lerp(b, (a.Y - floorY) / (a.Y - b.Y))
						local chord = TouchMath.segmentHitsBox(a, b, box, size, R) ~= nil
						local clipped = TouchMath.segmentHitsBox(a, land, box, size, R) ~= nil
						if chord and not clipped then
							found += 1
							expect.equal(
								BotBrain.backupMeets(traj, "Receive", spot, f, (n - 1) * step),
								false,
								`{label}: met only past the landing`
							)
						end
						return
					end
					if TouchMath.segmentHitsBox(a, b, box, size, R) then
						return -- met before the landing frame: not this case
					end
					a = b
				end
			end
			for _, sign in { 1, -1 } do
				for k = 0, 80 do
					for hk = 0, 30 do
						for _, speed in { 20, 60, 120 } do
							for _, down in { 0, 30, 90 } do
								local start = spot
									+ f * (sign * (2 + k * 0.05))
									+ Vector3.new(0, floorY + 0.02 + hk * 0.1, 0)
								local v = -f * sign * speed - Vector3.yAxis * down
								check(
									Trajectory.new(start, v, 0, nil, g, 0),
									`{sign} {k} {hk} {speed} {down}`
								)
							end
						end
					end
				end
			end
			expect.truthy(found > 0, "a ball whose landing-frame chord reaches the box past the landing")
			local hi = Trajectory.new(spot + Vector3.new(0, 6, 0), Vector3.zero, 0, nil, g, 0)
			expect.equal(
				BotBrain.backupMeets(hi, "Receive", spot, f, 0),
				true,
				"a drop through the box is met"
			)
		end
	)

	test(
		"R-063 fix 1 Bot.ReceiveIntercept ships on, 0 = the old exact point; the margin is a tunable",
		function()
			expect.equal(Config.Bot.ReceiveIntercept, 1)
			expect.equal(Tune.get("Bot.ReceiveIntercept"), 1)
			expect.near(Tune.get("Bot.ReceiveBoxMargin"), Config.Bot.ReceiveBoxMargin, 1e-9)
		end
	)
	-- R-094: a feint from the far side (-2, 13, z) whose centre comes down through standing height at x = `landX`.
	local function feint(landX: number, z: number, flight: number): Trajectory.Trajectory
		return lob(Vector3.new(-2, 13, z), Vector3.new(landX, STAND, z), flight)
	end

	test(
		"R-094 a feint 0.8 stud off the net: planned, root >= NET_CLEAR, touched at 30 / 60 / 144 fps",
		function()
			local planned = 0
			for _, fps in { 30, 60, 144 } do
				for _, start in
					{
						Vector3.new(3, STAND, 1.5),
						Vector3.new(2.5, STAND, -2),
						Vector3.new(3.5, STAND, 0),
						-- at the driver's NET_MARGIN beside the ball: the nearest box root is 0.3, clamped back to NET_CLEAR
						Vector3.new(0.3, STAND, 1),
					}
				do
					for _, z in { 0, 6 } do
						local traj = feint(0.8, z, 0.9)
						local from = start + Vector3.new(0, 0, z)
						local ic = BotBrain.receiveIntercept(
							traj,
							from,
							0,
							2,
							SIDE,
							SETTER,
							costFrom(from, 100, 0.12)
						)
						expect.truthy(ic ~= nil, `fps {fps} start {from}: planned`)
						local i = ic :: BotBrain.Intercept
						planned += 1
						expect.truthy(
							i.root.X * SIDE >= BotBrain.NET_CLEAR - 1e-6,
							`root {i.root} closer than NET_CLEAR`
						)
						expect.truthy(BotTeam.netPlayable(i.ball, SIDE), `ball {i.ball} touching the net`)
						local b = newBody(from)
						b.task = taskOf(i, SETTER)
						expect.truthy(
							touches(b, adapter(100), traj, 1 / fps, i.t + 0.3),
							`fps {fps} start {from}: no touch (t {i.t}, root {i.root})`
						)
					end
				end
			end
			expect.equal(planned, 24)
		end
	)

	test(
		"R-097 a ball whose centre stays within NET_PLAY_EPS of the net is refused; the gate is 0 +- 0.05",
		function()
			for _, start in
				{ Vector3.new(3, STAND, 1.5), Vector3.new(2.5, STAND, -2), Vector3.new(2, STAND, 0) }
			do
				-- a straight drop 0.03 off the net (the feint helper keeps drifting toward our side below standing height)
				local drop = lob(Vector3.new(0.03, 13, 0), Vector3.new(0.03, STAND, 0), 0.9)
				local ic =
					BotBrain.receiveIntercept(drop, start, 0, 2, SIDE, SETTER, costFrom(start, 100, 0.12))
				expect.truthy(ic == nil, `start {start}: planned a ball on the net plane`)
			end
			local eps = BotTeam.NET_PLAY_EPS
			expect.near(eps, 0.05, 1e-9)
			for _, side in { 1, -1 } do
				expect.equal(BotTeam.netPlayable(Vector3.new(side * (eps + 0.01), STAND, 0), side), true)
				expect.equal(BotTeam.netPlayable(Vector3.new(side * (eps - 0.01), STAND, 0), side), false)
				expect.equal(BotTeam.netPlayable(Vector3.new(-side * 2, STAND, 0), side), false)
				-- R-094's old gate (the ball radius) refused these; the net is centre-based, so they are legal
				expect.equal(BotTeam.netPlayable(Vector3.new(side * 0.5, STAND, 0), side), true)
				expect.equal(BotTeam.netPlayable(Vector3.new(side * R, STAND, 0), side), true)
			end
			expect.equal(
				BotBrain.netPlayable(Vector3.new(0.3, STAND, 0), SIDE),
				BotTeam.netPlayable(Vector3.new(0.3, STAND, 0), SIDE)
			)
		end
	)

	-- R-097: A's Studio batch (R-094 row @ 40062a9) offline: a feint from (-2, 13, z) landing at (x, floor, z) in 1.0 s,
	-- a defender at (2.0, z +- 1.5), passing to side B's real setter target.
	test(
		"R-097 A's near-net batch: x 0.3 / 0.5 / 0.8 / 1.0 x 9 z x 2 starts all planned, root >= NET_CLEAR, touched at 30 / 60 / 144 fps",
		function()
			local g = Config.Ball.Gravity
			local floorY = BallSim.floorContactY()
			local target = BotTeam.setterTarget(SIDE)
			local planned, cases = 0, 0
			for _, x in { 0.3, 0.5, 0.8, 1.0 } do
				for _, z in { -12, -9, -6, -3, 0, 3, 6, 9, 12 } do
					for _, dz in { 1.5, -1.5 } do
						local from = Vector3.new(-2, 13, z)
						local to = Vector3.new(x, floorY, z)
						local traj =
							Trajectory.new(from, (to - from) / 1.0 + Vector3.new(0, 0.5 * g, 0), 0, nil, g, 0)
						local start = Vector3.new(2.0, STAND, z + dz)
						cases += 1
						local ic = BotBrain.receiveIntercept(
							traj,
							start,
							0,
							3,
							SIDE,
							target,
							costFrom(start, 100, 0.12)
						)
						expect.truthy(ic ~= nil, `x {x} z {z} start {start}: refused`)
						local i = ic :: BotBrain.Intercept
						planned += 1
						expect.truthy(
							i.root.X * SIDE >= BotBrain.NET_CLEAR - 1e-6,
							`x {x} z {z}: root {i.root} closer than NET_CLEAR`
						)
						expect.truthy(
							BotTeam.netPlayable(i.ball, SIDE),
							`x {x} z {z}: ball {i.ball} not on our side`
						)
						for _, fps in { 30, 60, 144 } do
							local b = newBody(start)
							b.task = taskOf(i, target)
							expect.truthy(
								touches(b, adapter(100), traj, 1 / fps, i.t + 0.3),
								`fps {fps} x {x} z {z} start {start}: no touch (t {i.t}, root {i.root})`
							)
						end
					end
				end
			end
			expect.equal(cases, 72)
			expect.equal(planned, 72)
		end
	)

	test(
		"R-094 netClampRoot: moves the root back to NET_CLEAR when the box still holds the ball, else refuses",
		function()
			local margin = Tune.get("Bot.ReceiveBoxMargin")
			local f = BotBrain.netFacing(SIDE)
			local away = -f -- facing away from the net (toward a setter behind)
			-- already clear: unchanged
			local r = Vector3.new(2, STAND, 0)
			expect.equal(BotBrain.netClampRoot(r, Vector3.new(1, STAND, 0), away, margin, SIDE), r)
			-- a root at 0.2 under a ball at 0.9: moving back to 0.6 keeps it in the box
			local p = Vector3.new(0.9, STAND + 0.5, 0)
			local c = BotBrain.netClampRoot(Vector3.new(0.2, STAND, 0), p, Vector3.zAxis, margin, SIDE)
			expect.truthy(c ~= nil, "clamped")
			expect.near((c :: Vector3).X, BotBrain.NET_CLEAR, 1e-6, "at NET_CLEAR (float32)")
			expect.truthy(BotBrain.receiveHolds(p, c :: Vector3, Vector3.zAxis, margin), "box holds the ball")
			-- a ball far off the box once the root moves back: refused
			local q = Vector3.new(0.8, STAND + 0.5, 30)
			expect.truthy(
				BotBrain.netClampRoot(Vector3.new(0.2, STAND, 0), q, away, margin, SIDE) == nil,
				"refused"
			)
		end
	)

	test(
		"R-094 / R-097 the miss audit: dropped feints 0.8 / 0.5 off the net are reachable, one 0.03 off is not",
		function()
			local function audit(landX: number, straight: boolean?): BotTeam.Miss
				local traj = if straight
					then lob(Vector3.new(landX, 13, 0), Vector3.new(landX, STAND, 0), 0.9)
					else feint(landX, 0, 0.9)
				local plan = BallSim.plan(traj)
				local d: BotTeam.AuditDefender = {
					id = 3,
					pos = Vector3.new(3, STAND, 1.5),
					speed = Config.Movement.SprintSpeed,
					delay = BotBrain.REACTION,
				}
				return BotTeam.missAudit(
					traj,
					{ t = plan.landTime, pos = plan.landPos },
					{ d },
					{},
					{},
					1 / 60
				)
			end
			local near = audit(0.8)
			expect.equal(near.reachable, true)
			expect.equal(near.reason, "not_assigned")
			expect.equal(audit(0.5).reachable, true)
			expect.equal(audit(0.03, true).reachable, false) -- a straight drop 0.03 off the net
		end
	)
end
