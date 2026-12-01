--!strict
-- Court geometry and in/out rules (T-005, GDD 3.13). Pure: no Instance / `game` access.
--
-- The court is centred at the origin with its floor surface at Y = 0. The net runs along the Z axis at X = 0.
-- Team A plays on the -X half, team B on the +X half. Dimensions come from Config.Court.
--
-- In/out ignores Y: it classifies where the ball touches the floor. Lines are painted inside the court edge,
-- so a point exactly on the outer edge of a line (|x| == Length/2 or |z| == Width/2) is IN.

local Config = require("./Config")

export type Side = "A" | "B"

local Court = {}

-- Height of the court floor surface. CourtService builds the floor with its top here.
Court.FLOOR_Y = 0

function Court.halfLength(): number
	return Config.Court.Length / 2
end

function Court.halfWidth(): number
	return Config.Court.Width / 2
end

-- True if the floor point under `pos` is inside the court (lines count as in).
function Court.isIn(pos: Vector3): boolean
	return math.abs(pos.X) <= Court.halfLength() and math.abs(pos.Z) <= Court.halfWidth()
end

-- Which half `pos` is over. A = -X. The net plane itself (X == 0) counts as side B.
function Court.sideOf(pos: Vector3): Side
	return if pos.X < 0 then "A" else "B"
end

-- T-048: is a root at `x` behind its own baseline (the serve foot-fault rule)? On `side`'s half and |x| >= halfLength.
function Court.behindBaseline(x: number, side: Side): boolean
	local own = if side == "A" then x < 0 else x > 0
	return own and math.abs(x) >= Court.halfLength()
end

-- R-082: the off-court spawn spot beside the -Z antenna, at floor height: (x, FLOOR_Y, -(halfWidth + sideGap)).
-- Callers pass Tune.get("Court.SpawnOffCourt.X") / ("Court.SpawnOffCourt.SideGap") and add the root height.
function Court.offCourtSpawn(x: number, sideGap: number): Vector3
	return Vector3.new(x, Court.FLOOR_Y, -(Court.halfWidth() + sideGap))
end

-- R-082: the level look direction from `pos` toward the court centre (unit, Y = 0). +Z when pos is on the centre line.
function Court.lookToCentre(pos: Vector3): Vector3
	local flat = Vector3.new(-pos.X, 0, -pos.Z)
	if flat.Magnitude < 1e-6 then
		return Vector3.zAxis
	end
	return flat.Unit
end

-- R-082 / R-056: is a root at `pos` standing in the play area a Bots match pulls players from? Inside the sidelines
-- (|z| <= halfWidth) and no further back than the serve spot (|x| <= halfLength + Serve.BaselineGap). Y is ignored.
function Court.inPlayArea(pos: Vector3): boolean
	return math.abs(pos.Z) <= Court.halfWidth()
		and math.abs(pos.X) <= Court.halfLength() + Config.Serve.BaselineGap
end

-- R-056 + R-082: does a player standing at `pos` join team A when a Bots mode starts? On side A (x < 0) and in the play
-- area, so a player parked by the antenna or off court is not pulled into a match.
function Court.joinsSideA(pos: Vector3): boolean
	return pos.X < 0 and Court.inPlayArea(pos)
end

-- Height of the top of the net (studs above the floor).
function Court.netTopY(): number
	return Config.Court.NetHeight
end

-- T-128: the character-only net wall's box: centre and size (X = thickness, Y = floor to top, Z = width + overhang).
function Court.netWall(): (Vector3, Vector3)
	local c = Config.Court
	local w = c.NetWall
	local top = Court.netWallTopY()
	local size = Vector3.new(w.Thickness, top - Court.FLOOR_Y, c.Width + 2 * c.NetOverhang)
	return Vector3.new(0, Court.FLOOR_Y + size.Y / 2, 0), size
end

-- T-128: the wall's top: net top + the running jump's full apex rise + TopMargin.
function Court.netWallTopY(): number
	return Court.netTopY() + Config.Jump.RunMaxHeight + Config.Court.NetWall.TopMargin
end

-- T-128: the closest a body's root comes to the net plane (|X|); bots are clamped to it.
function Court.netClear(): number
	return Config.Court.NetWall.BodyClear
end

-- T-128: `x` kept on side `side` (+1 / -1) at least Court.netClear() from the net plane.
function Court.clampOwnSide(x: number, side: number): number
	local clear = Court.netClear()
	if x * side < clear then
		return side * clear
	end
	return x
end

-- T-128 (found in Studio): a player's dive lunge is a LinearVelocity with no force limit; driven into the thin wall it
-- punched through (or out through the floor). So the lunge itself stops at the wall: `gap` = how far the body's
-- nearest collidable point is from the wall face on side `side` (+1 / -1; 0 = no side, unchanged), `dt` = the frame.
-- The toward-the-net part of the plane velocity (vx, vz) is cut so the body covers at most `gap` this frame (0 once
-- touching); along the net and away from it are unchanged.
function Court.lungeTowardWall(
	vx: number,
	vz: number,
	side: number,
	gap: number,
	dt: number
): (number, number)
	if side == 0 or dt <= 0 then
		return vx, vz
	end
	local toward = -vx * side -- > 0 = toward the net plane
	local allowed = math.max(0, gap) / dt
	if toward > allowed then
		return -side * allowed, vz
	end
	return vx, vz
end

-- T-128: the gap between a body's nearest point `nearestX` (world X of the collidable point closest to the net on side
-- `side`) and the wall's face, less a small skin so the lunge stops just short of contact.
Court.WALL_SKIN = 0.05
function Court.wallGap(nearestX: number, side: number): number
	return nearestX * side - Config.Court.NetWall.Thickness / 2 - Court.WALL_SKIN
end

-- T-128: the world X of a box's (the root's) corner nearest the net plane on side `side` (+1 / -1).
function Court.nearestRootX(cf: CFrame, size: Vector3, side: number): number
	local half = size / 2
	local best = math.huge
	local bestX = cf.Position.X
	for _, a in { -1, 1 } do
		for _, b in { -1, 1 } do
			for _, c in { -1, 1 } do
				local x = cf:PointToWorldSpace(Vector3.new(a * half.X, b * half.Y, c * half.Z)).X
				if x * side < best then
					best = x * side
					bestX = x
				end
			end
		end
	end
	return bestX
end

-- True if `pos` is outside the playable area (court plus Config.Court.OutMargin on every side).
-- BallService uses this to end a rally when the ball flies far out (T-006).
function Court.isOutOfBounds(pos: Vector3): boolean
	local margin = Config.Court.OutMargin
	return math.abs(pos.X) > Court.halfLength() + margin or math.abs(pos.Z) > Court.halfWidth() + margin
end

return Court
