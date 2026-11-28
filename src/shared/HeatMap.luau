--!strict
-- T-099: where a team gets scored on. Pure: the conceded-point grid shared by tools/heatmap (part 1, from MatchLogs)
-- and, later, the in-game team-private map (part 2) and the bots' learned prior (part 3).
--
-- Each team's half is drawn in its own frame: `depth` = studs from the net into its court (0 at the net,
-- Court.halfLength() at its baseline), `lateral` = studs right of centre as its defenders see it while facing the
-- net (team A faces +X, so its right is +Z; team B faces -X, so its right is -Z). Rows are depth bands from the
-- net, columns lateral bands from the defenders' left to their right.

local Court = require("./Court")

local HeatMap = {}

HeatMap.DEFAULT_CELL = 10

-- One conceded point. Only depth / lateral are required; the rest feeds the breakdown (nil = unknown).
export type Point = {
	depth: number,
	lateral: number,
	w: number?, -- weight (1 when added; HeatMap.decay scales it)
	how: string?, -- "spike" / "tip" / "block" / "ace" / "free" / "touched" (see tests/HeatMapLog)
	role: string?, -- the hitter's role
	pin: string?, -- "left" / "middle" / "right": the hitter's contact in its own frame
	shot: string?, -- "line" / "cross" / "tip" / a touch kind
	flight: number?, -- s, contact to landing
	speed: number?, -- studs/s at contact
	blockers: number?, -- opponents up with the block at contact
	readDist: number?, -- studs from the defence's read cell to the landing
	readSame: boolean?, -- the landing is in the read cell's grid cell
	reachable: boolean?, -- T-094 audit
	missReason: string?,
	studs: number?, -- T-094: studs short of the ball
	nearest: number?, -- studs from the nearest defender at contact to the landing
}

export type Map = {
	cell: number,
	rows: number,
	cols: number,
	counts: { [number]: number }, -- key (row - 1) * cols + col
	points: { [number]: { Point } },
	total: number,
}

-- (depth, lateral) of a world position in `team`'s frame.
function HeatMap.toFrame(x: number, z: number, team: string): (number, number)
	if team == "A" then
		return -x, z
	end
	return x, -z
end

-- Bands of `cell` studs over `span`; the last band absorbs a remainder under half a cell (61 studs at 10 -> 6 bands,
-- the last 11 wide) instead of leaving a sliver.
local function bands(span: number, cell: number): number
	return math.max(1, math.floor(span / cell + 0.5))
end

function HeatMap.new(cell: number?): Map
	local c = cell or HeatMap.DEFAULT_CELL
	assert(c > 0, "HeatMap.new: cell must be > 0")
	return {
		cell = c,
		rows = bands(Court.halfLength(), c),
		cols = bands(2 * Court.halfWidth(), c),
		counts = {},
		points = {},
		total = 0,
	}
end

-- The (row, col) of a frame position, or nil outside the team's half (lines count as in, so the far edges clamp
-- into the last band).
function HeatMap.cellOf(map: Map, depth: number, lateral: number): (number?, number?)
	local hl, hw = Court.halfLength(), Court.halfWidth()
	if depth < 0 or depth > hl or math.abs(lateral) > hw then
		return nil, nil
	end
	local row = math.min(math.floor(depth / map.cell) + 1, map.rows)
	local col = math.min(math.floor((lateral + hw) / map.cell) + 1, map.cols)
	return row, col
end

function HeatMap.key(map: Map, row: number, col: number): number
	return (row - 1) * map.cols + col
end

-- Adds a point; false (and nothing added) when it is outside the half.
function HeatMap.add(map: Map, p: Point): boolean
	local row, col = HeatMap.cellOf(map, p.depth, p.lateral)
	if not row or not col then
		return false
	end
	local w = p.w or 1
	p.w = w
	local k = HeatMap.key(map, row, col)
	map.counts[k] = (map.counts[k] or 0) + w
	local list = map.points[k]
	if not list then
		list = {}
		map.points[k] = list
	end
	table.insert(list, p)
	map.total += w
	return true
end

-- Every weight times `factor` (0..1): an older point counts less. Points whose weight falls below `drop` go.
function HeatMap.decay(map: Map, factor: number, drop: number?)
	local floor = drop or 0
	local total = 0
	for k, list in map.points do
		local sum = 0
		local keep = {}
		for _, p in list do
			local w = (p.w or 1) * factor
			if w > floor then
				p.w = w
				sum += w
				table.insert(keep, p)
			end
		end
		if #keep > 0 then
			map.points[k] = keep
			map.counts[k] = sum
		else
			map.points[k] = nil
			map.counts[k] = nil
		end
		total += sum
	end
	map.total = total
end

-- rows x cols of weights (0 where empty), row 1 at the net.
function HeatMap.grid(map: Map): { { number } }
	local out = {}
	for r = 1, map.rows do
		local row = {}
		for c = 1, map.cols do
			row[c] = map.counts[HeatMap.key(map, r, c)] or 0
		end
		out[r] = row
	end
	return out
end

export type Cell = { row: number, col: number, count: number }

-- The n heaviest cells (ties: nearer the net, then further left).
function HeatMap.top(map: Map, n: number): { Cell }
	local cells: { Cell } = {}
	for k, count in map.counts do
		local row = (k - 1) // map.cols + 1
		local col = (k - 1) % map.cols + 1
		table.insert(cells, { row = row, col = col, count = count })
	end
	table.sort(cells, function(a: Cell, b: Cell): boolean
		if a.count ~= b.count then
			return a.count > b.count
		end
		if a.row ~= b.row then
			return a.row < b.row
		end
		return a.col < b.col
	end)
	local out = {}
	for i = 1, math.min(n, #cells) do
		out[i] = cells[i]
	end
	return out
end

-- The most common value of field `f` among `list` (by weight): (value, its weight), ties by name.
local function mode(list: { Point }, f: (Point) -> string?): (string?, number)
	local w: { [string]: number } = {}
	for _, p in list do
		local v = f(p)
		if v then
			w[v] = (w[v] or 0) + (p.w or 1)
		end
	end
	local best: string?, bestW = nil, 0
	for v, n in w do
		if n > bestW or (n == bestW and best ~= nil and v < best :: string) then
			best, bestW = v, n
		end
	end
	return best, bestW
end

local function median(list: { Point }, f: (Point) -> number?): number?
	local xs = {}
	for _, p in list do
		local v = f(p)
		if v then
			table.insert(xs, v)
		end
	end
	if #xs == 0 then
		return nil
	end
	table.sort(xs)
	local m = #xs // 2
	if #xs % 2 == 1 then
		return xs[m + 1]
	end
	return (xs[m] + xs[m + 1]) / 2
end

export type Breakdown = {
	count: number,
	hitter: string?, -- "<role> <pin>", the most common
	hitterShare: number, -- its share of the cell (0..1)
	how: string?,
	shot: string?,
	shotShare: number,
	flight: number?, -- medians
	speed: number?,
	blockers: number?,
	readDist: number?,
	readSameShare: number?, -- share of the points with a read whose landing was in the read cell
	reachableShare: number?, -- share of the audited points (reachable known) that were reachable
	nearest: number?,
	missReason: string?,
}

function HeatMap.breakdown(map: Map, row: number, col: number): Breakdown
	local list: { Point } = map.points[HeatMap.key(map, row, col)] or {}
	local count = map.counts[HeatMap.key(map, row, col)] or 0
	local function share(n: number): number
		return if count > 0 then n / count else 0
	end
	local hitter, hw = mode(list, function(p: Point): string?
		if p.role then
			return p.role .. " " .. (p.pin or "?")
		end
		return nil
	end)
	local how = mode(list, function(p: Point): string?
		return p.how
	end)
	local shot, sw = mode(list, function(p: Point): string?
		return p.shot
	end)
	local missReason = mode(list, function(p: Point): string?
		return p.missReason
	end)
	local readN, readSame, auditN, reach = 0, 0, 0, 0
	for _, p in list do
		local w = p.w or 1
		if p.readSame ~= nil then
			readN += w
			if p.readSame then
				readSame += w
			end
		end
		if p.reachable ~= nil then
			auditN += w
			if p.reachable then
				reach += w
			end
		end
	end
	return {
		count = count,
		hitter = hitter,
		hitterShare = share(hw),
		how = how,
		shot = shot,
		shotShare = share(sw),
		flight = median(list, function(p: Point): number?
			return p.flight
		end),
		speed = median(list, function(p: Point): number?
			return p.speed
		end),
		blockers = median(list, function(p: Point): number?
			return p.blockers
		end),
		readDist = median(list, function(p: Point): number?
			return p.readDist
		end),
		readSameShare = if readN > 0 then readSame / readN else nil,
		reachableShare = if auditN > 0 then reach / auditN else nil,
		nearest = median(list, function(p: Point): number?
			return p.nearest
		end),
		missReason = missReason,
	}
end

-- The frame-space bounds of a cell: (depth from, depth to, lateral from, lateral to); the last row / column runs to
-- the baseline / sideline.
function HeatMap.bounds(map: Map, row: number, col: number): (number, number, number, number)
	local hl, hw = Court.halfLength(), Court.halfWidth()
	local d0 = (row - 1) * map.cell
	local l0 = (col - 1) * map.cell - hw
	local d1 = if row == map.rows then hl else math.min(d0 + map.cell, hl)
	local l1 = if col == map.cols then hw else math.min(l0 + map.cell, hw)
	return d0, d1, l0, l1
end

return HeatMap
