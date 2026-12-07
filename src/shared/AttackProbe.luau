--!strict
-- R-055: per-attack block diagnostics, shared by MatchSim and BotService (MatchLog `attack` event). Pure.
-- For one accepted (non-serve) spike: every opponent's body is evaluated with the bot body model (BotBrain.rise from
-- the take-off) along the ball's flight, so the sim and the game measure the same thing the same way:
--   seen       what the hitter's own path check says about this path, from the opponents' state at contact
--              (Types.FreezeDefender payload -> StillpointMath.defendersFromPayload -> pathCoveredByPrepared: the
--              rule both attack aims use, incl. the rising blocker's projection)
--   real       the closest the ball centre comes to an *active* block box over the flight (signed, studs, ball radius
--              taken off: <= 0 = the box is touched), with the bodies moving
--   nearest    the opponent whose box (active or not) comes closest: its take-off time relative to the hitter's,
--              airborne / held / active at contact, the box centre at contact, the closest approach and when
--   wall       A-102: the active block boxes near the net at contact (count, Z span, top Y; AttackProbe.wall)
--   netT/netY/netZ  A-102: when and where the ball centre crosses the net plane (X = 0), and `wallNet` = the wall then

local BotBrain = require("./BotBrain")
local Config = require("./Config")
local JumpMath = require("./JumpMath")
local StillpointMath = require("./StillpointMath")
local TouchMath = require("./TouchMath")
local Trajectory = require("./Trajectory")
local Tune = require("./Tune")

local AttackProbe = {}

AttackProbe.STEP = 1 / 2400 -- seconds between flight samples (a full spike, 165 studs/s real since T-226 -> 0.069 stud)
AttackProbe.HORIZON = 0.6 -- seconds after contact at most

export type Air = {
	t0: number,
	start: Vector3,
	hvel: Vector3,
	vy0: number,
	landAt: number,
	run: boolean?, -- T-241: a running jump's own float (nil = standing)
	hold: number?, -- T-104: JumpMath.carry (nil = hvel kept all flight)
	accel: number?,
}

export type Blocker = {
	id: number,
	ground: Vector3, -- root position when not airborne (the body's position now)
	facing: Vector3,
	air: Air?, -- the last take-off (may have landed before / after contact)
	held: boolean, -- block intent of that jump (the sim's blockHeld / BotService air.block)
	mult: number, -- Zone hitbox multiplier
	zoneUntil: number,
}

export type Report = {
	seen: string?, -- "block" / "receive" / nil (StillpointMath.pathCoveredByPrepared)
	real: number?, -- closest approach to an active box (nil: no active box during the flight)
	jumpers: number, -- opponents airborne with the block held at contact
	nearest: number?, -- id
	lead: number?, -- nearest's take-off time minus the hitter's take-off time (s)
	airborne: boolean?,
	held: boolean?,
	active: boolean?, -- TouchMath.blockActive at contact
	box: Vector3?, -- block box centre at contact
	closest: number?, -- nearest's closest approach (box treated as active)
	closestAt: number?, -- seconds after contact
	closestRootY: number?,
	wall: Wall?, -- A-102: the active wall at contact (nil: no active box near the net)
	netT: number?, -- A-102: seconds after contact the ball centre crosses X = 0 (nil: not within HORIZON)
	netY: number?,
	netZ: number?,
	wallNet: Wall?, -- A-102: the active wall when the ball crosses the net plane
}

-- A-102: the union of the active block boxes near the net at one instant: how many, their Z span and the highest top.
export type Wall = { n: number, zmin: number, zmax: number, top: number }

-- The body at game time t: (root position, airborne, vertical speed).
function AttackProbe.bodyAt(b: Blocker, t: number): (Vector3, boolean, number)
	local air = b.air
	if air then
		local tau = t - air.t0
		if tau >= 0 and tau < air.landAt then
			local off = JumpMath.carry(air.hvel, tau, air.hold, air.accel)
			local pos = Vector3.new(
				air.start.X + off.X,
				BotBrain.STANDING_Y + BotBrain.rise(air.vy0, tau, air.run),
				air.start.Z + off.Z
			)
			return pos, true, BotBrain.vyAfter(air.vy0, tau, air.run)
		end
		if tau >= air.landAt then
			local off = JumpMath.carry(air.hvel, air.landAt, air.hold, air.accel)
			return Vector3.new(air.start.X + off.X, BotBrain.STANDING_Y, air.start.Z + off.Z), false, 0
		end
	end
	return b.ground, false, 0
end

-- T-099: every blocker's root at game time t ({id, pos}, by id), for the `attack` event's `defenders` field.
function AttackProbe.defenders(blockers: { Blocker }, t: number): { { id: number, pos: Vector3 } }
	local out = {}
	for _, b in blockers do
		local pos = AttackProbe.bodyAt(b, t)
		table.insert(out, { id = b.id, pos = pos })
	end
	table.sort(out, function(a, b)
		return a.id < b.id
	end)
	return out
end

-- Signed distance from a ball centre p to the block box of a root, in the hit tests' metric (TouchMath.segmentHitsBox
-- grows every half-extent by the ball radius, so the corners stay square): the largest per-axis gap minus the ball
-- radius. <= 0 exactly when the hit test would touch. T-111 part 1b: a Sphere block shape (TouchMath.hitShape) gives the
-- distance to the sphere minus the ball radius.
function AttackProbe.boxDistance(p: Vector3, root: CFrame, mult: number): number
	local shape = TouchMath.hitShape("Block", root, mult)
	if shape.sphere then
		return (p - shape.centre).Magnitude - shape.radius - Config.Ball.Diameter / 2
	end
	local box, size = shape.cframe, shape.size
	local lp = box:PointToObjectSpace(p)
	local qx = math.abs(lp.X) - size.X / 2
	local qy = math.abs(lp.Y) - size.Y / 2
	local qz = math.abs(lp.Z) - size.Z / 2
	return math.max(qx, qy, qz) - Config.Ball.Diameter / 2
end

local function rootOf(pos: Vector3, facing: Vector3): CFrame
	local f = TouchMath.flatUnit(facing) or Vector3.xAxis
	return CFrame.lookAt(pos, pos + f)
end

-- A-102: a shape's Z half-extent around its centre (a Sphere: the radius; a Box: the rotated half-size along Z).
local function shapeHalfZ(shape: any): number
	if shape.sphere then
		return shape.radius
	end
	local cf, size = shape.cframe, shape.size
	return math.abs(cf.RightVector.Z) * size.X / 2
		+ math.abs(cf.UpVector.Z) * size.Y / 2
		+ math.abs(cf.LookVector.Z) * size.Z / 2
end

-- A-102: the wall at game time t: every blocker within the net range whose block is active then (TouchMath.blockActive),
-- its shape (TouchMath.hitShape, the probe's own no-lean box) folded into one Z span and the highest top. nil = none.
function AttackProbe.wall(blockers: { Blocker }, t: number): Wall?
	local w: Wall? = nil
	for _, b in blockers do
		local pos, airborne = AttackProbe.bodyAt(b, t)
		if
			math.abs(pos.X) <= Config.Block.MaxNetDistance + 2
			and TouchMath.blockActive(b.held and airborne, airborne, pos)
		then
			local shape = TouchMath.hitShape("Block", rootOf(pos, b.facing), b.mult)
			local hz = shapeHalfZ(shape)
			local top = TouchMath.shapeTopY(shape)
			local cz = shape.centre.Z
			if w then
				local cur = w :: Wall
				cur.n += 1
				cur.zmin = math.min(cur.zmin, cz - hz)
				cur.zmax = math.max(cur.zmax, cz + hz)
				cur.top = math.max(cur.top, top)
			else
				w = { n = 1, zmin = cz - hz, zmax = cz + hz, top = top }
			end
		end
	end
	return w
end

-- A-102: the first time in (tc, tc + HORIZON] the ball centre is on the other side of X = 0 from the contact, refined
-- by bisection to 1e-5 s: (seconds after contact, the position there), or nil.
function AttackProbe.netCross(traj: Trajectory.Trajectory, tc: number): (number?, Vector3?)
	local x0 = Trajectory.positionAt(traj, tc).X
	if x0 == 0 then
		return 0, Trajectory.positionAt(traj, tc)
	end
	local s = math.sign(x0)
	local step = 1 / 240
	local prev = tc
	local t = tc
	while t < tc + AttackProbe.HORIZON do
		t = math.min(t + step, tc + AttackProbe.HORIZON)
		if math.sign(Trajectory.positionAt(traj, t).X) ~= s then
			local lo, hi = prev, t
			while hi - lo > 1e-5 do
				local mid = (lo + hi) / 2
				if math.sign(Trajectory.positionAt(traj, mid).X) ~= s then
					hi = mid
				else
					lo = mid
				end
			end
			return hi - tc, Trajectory.positionAt(traj, hi)
		end
		prev = t
	end
	return nil, nil
end

function AttackProbe.measure(
	traj: Trajectory.Trajectory,
	tc: number,
	hitterTakeoff: number?,
	hitterSide: number,
	blockers: { Blocker },
	gravityParams: any
): Report
	-- The hitter's view at contact (the attack aims' rule).
	local payload: { [string]: any } = {}
	local jumpers = 0
	for _, b in blockers do
		local pos, airborne, vy = AttackProbe.bodyAt(b, tc)
		local hvel = Vector3.zero
		if airborne and b.air then
			local air = b.air :: Air
			local _, hv = JumpMath.carry(air.hvel, tc - air.t0, air.hold, air.accel)
			hvel = hv
		end
		local active = TouchMath.blockActive(b.held and airborne, airborne, pos)
		if active then
			jumpers += 1
		end
		payload[tostring(b.id)] = {
			pos = pos,
			vel = hvel + Vector3.new(0, vy, 0),
			facing = TouchMath.flatUnit(b.facing) or BotBrain.netFacing(-hitterSide),
			airborne = airborne,
			block = active,
			zoneUntil = b.zoneUntil,
			standY = BotBrain.STANDING_Y,
			run = if airborne and b.air then (b.air :: Air).run else nil, -- T-241
		}
	end
	local defs = StillpointMath.defendersFromPayload(payload, hitterSide, tc, gravityParams)
	local seen = StillpointMath.pathCoveredByPrepared(
		traj,
		StillpointMath.prepare(defs),
		Config.Techniques.Stillpoint.PathSegments
	)
	-- The real flight against the moving bodies.
	local real: number? = nil
	local best: { [number]: { d: number, at: number, y: number } } = {}
	local floorY = Config.Ball.Diameter / 2
	local n = math.floor(AttackProbe.HORIZON / AttackProbe.STEP)
	-- Only opponents near the net can block (TouchMath.blockInNetRange); the box reaches BoxForward + Depth / 2 past
	-- the root, x a Zone, + the ball radius (T-111: read through Tune, + any side offset).
	local reach = Config.Block.MaxNetDistance
		+ 2 * (math.abs(Tune.get("Block.BoxForward")) + Tune.get("Block.Depth") + math.abs(
			Tune.get("Block.BoxSide")
		))
		+ Config.Ball.Diameter
	local near: { Blocker } = {}
	for _, b in blockers do
		local pos = AttackProbe.bodyAt(b, tc)
		if math.abs(pos.X) <= Config.Block.MaxNetDistance + 2 then
			table.insert(near, b)
		end
	end
	for i = 0, n do
		local t = tc + i * AttackProbe.STEP
		local p = Trajectory.positionAt(traj, t)
		-- Past every block box (the ball is deeper in the blockers' court than any box can reach) or on the floor.
		if p.Y < floorY or p.X * -hitterSide > reach then
			break
		end
		for _, b in near do
			local pos, airborne = AttackProbe.bodyAt(b, t)
			local d = AttackProbe.boxDistance(p, rootOf(pos, b.facing), b.mult)
			local cur = best[b.id]
			if not cur or d < cur.d then
				best[b.id] = { d = d, at = t - tc, y = pos.Y }
			end
			if
				TouchMath.blockActive(b.held and airborne, airborne, pos)
				and (real == nil or d < real :: number)
			then
				real = d
			end
		end
	end
	local report: Report = { seen = seen, real = real, jumpers = jumpers }
	report.wall = AttackProbe.wall(blockers, tc)
	local nt, np = AttackProbe.netCross(traj, tc)
	if nt and np then
		report.netT, report.netY, report.netZ = nt, np.Y, np.Z
		report.wallNet = AttackProbe.wall(blockers, tc + nt)
	end
	local nearest: Blocker? = nil
	for _, b in near do
		local cur = best[b.id]
		if cur and (nearest == nil or cur.d < best[(nearest :: Blocker).id].d) then
			nearest = b
		end
	end
	if nearest then
		local nb = nearest :: Blocker
		local pos, airborne = AttackProbe.bodyAt(nb, tc)
		local box = TouchMath.hitShape("Block", rootOf(pos, nb.facing), nb.mult).cframe
		local cur = best[nb.id]
		report.nearest = nb.id
		report.lead = if nb.air and hitterTakeoff then (nb.air :: Air).t0 - hitterTakeoff else nil
		report.airborne = airborne
		report.held = nb.held and airborne
		report.active = TouchMath.blockActive(nb.held and airborne, airborne, pos)
		report.box = box.Position
		report.closest = cur.d
		report.closestAt = cur.at
		report.closestRootY = cur.y
	end
	return report
end

-- T-173 part 2: the signed flat yaw (degrees, -180..180) of `dir` from the hitter's net normal (BotBrain.netFacing(side));
-- the sign is n:Cross(dir).Y's, the same for the body's facing and the spike's direction (tools/aim_cue compares the two).
-- nil when `dir` has no finite flat part.
function AttackProbe.netYaw(dir: Vector3, side: number): number?
	local d = TouchMath.flatUnit(dir)
	if d == nil or d.X ~= d.X or d.Z ~= d.Z then
		return nil
	end
	local n = BotBrain.netFacing(side)
	return math.deg(math.atan2(n:Cross(d).Y, n:Dot(d)))
end

-- T-173 part 2: the `attack` event's `facingYaw` (the hitter's body facing at the contact, netYaw rounded to 0.1 degree).
function AttackProbe.facingYaw(facing: Vector3, side: number): number?
	local y = AttackProbe.netYaw(facing, side)
	return if y then math.floor(y * 10 + 0.5) / 10 else nil
end

return AttackProbe
