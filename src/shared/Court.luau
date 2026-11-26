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

-- Height of the top of the net (studs above the floor).
function Court.netTopY(): number
	return Config.Court.NetHeight
end

-- True if `pos` is outside the playable area (court plus Config.Court.OutMargin on every side).
-- BallService uses this to end a rally when the ball flies far out (T-006).
function Court.isOutOfBounds(pos: Vector3): boolean
	local margin = Config.Court.OutMargin
	return math.abs(pos.X) > Court.halfLength() + margin or math.abs(pos.Z) > Court.halfWidth() + margin
end

return Court
