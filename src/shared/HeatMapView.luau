--!strict
-- HeatMapView (T-099 part 2, client side, pure): what the team heat-map panel shows, so HeatMapController only builds
-- instances. Everything here is table-tested (tests/HeatMapView.spec).
--
-- * sanitize: the Net.HeatMap payload is checked field by field before the panel reads it (a malformed payload, a
--   wrong-typed field or an out-of-range cell is dropped, never indexed). Breakdown fields keep only the known keys
--   with the right types.
-- * Modes: the action HeatMap cycles "off" -> "match" -> "session" -> "off" (the "this match / session" toggle is the
--   same key, so the panel never needs a click: LMB is the hit button).
-- * Between rallies (setting HeatMapBetweenRallies, default off): a payload whose match total went up while the panel
--   is off opens it in "match" mode as an auto panel; the next serve closes an auto panel. A panel the player opened
--   stays until the player closes it. Nothing opens it otherwise ("never forced on screen").
-- * Layout: row 1 (at the net) on top, columns from the defenders' left to their right (HeatMap's frame), i.e. the
--   court as the player sees it facing the net.
-- * Colour: one hue, light -> dark blue by count / the heaviest cell's count (empty cells grey).

local HeatMapView = {}

export type Mode = "off" | "match" | "session"

export type Breakdown = {
	count: number,
	hitter: string?,
	hitterShare: number?,
	how: string?,
	shot: string?,
	shotShare: number?,
	flight: number?,
	speed: number?,
	blockers: number?,
	readDist: number?,
	readSameShare: number?,
	reachableShare: number?,
	nearest: number?,
	missReason: string?,
}

export type Cell = { row: number, col: number, count: number, breakdown: Breakdown }

export type Scope = { total: number, cells: { Cell }, offGrid: { [string]: number } }

export type Payload = {
	team: string,
	cell: number,
	rows: number,
	cols: number,
	match: Scope,
	session: Scope,
}

HeatMapView.MAX_BANDS = 20 -- rows / cols above this are refused (the court is 6 x 6 at the default 10-stud cell)
HeatMapView.MAX_STRING = 40 -- breakdown strings longer than this are cut

local function finite(x: unknown): boolean
	return type(x) == "number" and x == x and x ~= math.huge and x ~= -math.huge
end

local function count(x: unknown): number?
	if finite(x) and (x :: number) >= 0 then
		return x :: number
	end
	return nil
end

local function int(x: unknown, lo: number, hi: number): number?
	if finite(x) and (x :: number) % 1 == 0 and (x :: number) >= lo and (x :: number) <= hi then
		return x :: number
	end
	return nil
end

local function str(x: unknown): string?
	if type(x) == "string" then
		return string.sub(x, 1, HeatMapView.MAX_STRING)
	end
	return nil
end

local NUMBER_KEYS = {
	"hitterShare",
	"shotShare",
	"flight",
	"speed",
	"blockers",
	"readDist",
	"readSameShare",
	"reachableShare",
	"nearest",
}
local STRING_KEYS = { "hitter", "how", "shot", "missReason" }

local function breakdownOf(raw: unknown, n: number): Breakdown
	local out: Breakdown = { count = n }
	if type(raw) ~= "table" then
		return out
	end
	local t = raw :: { [any]: any }
	local o = out :: any
	for _, k in NUMBER_KEYS do
		if finite(t[k]) then
			o[k] = t[k]
		end
	end
	for _, k in STRING_KEYS do
		o[k] = str(t[k])
	end
	return out
end

local function scopeOf(raw: unknown, rows: number, cols: number): Scope?
	if type(raw) ~= "table" then
		return nil
	end
	local t = raw :: { [any]: any }
	local total = count(t.total)
	if total == nil or type(t.cells) ~= "table" then
		return nil
	end
	local cells: { Cell } = {}
	local seen: { [number]: boolean } = {}
	for _, c in t.cells :: { [any]: any } do
		if #cells >= rows * cols then
			break
		end
		if type(c) ~= "table" then
			continue
		end
		local row, col, n = int(c.row, 1, rows), int(c.col, 1, cols), count(c.count)
		if row == nil or col == nil or n == nil then
			continue
		end
		local key = (row - 1) * cols + col
		if seen[key] then
			continue -- a cell twice: the first one counts
		end
		seen[key] = true
		table.insert(cells, { row = row, col = col, count = n, breakdown = breakdownOf(c.breakdown, n) })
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
	local offGrid: { [string]: number } = {}
	if type(t.offGrid) == "table" then
		local k = 0
		for how, n in t.offGrid :: { [any]: any } do
			local name, c = str(how), count(n)
			if name and c then
				offGrid[name] = c
				k += 1
				if k >= 16 then
					break
				end
			end
		end
	end
	return { total = total, cells = cells, offGrid = offGrid }
end

-- The Net.HeatMap payload, checked; nil when it isn't one.
function HeatMapView.sanitize(raw: unknown): Payload?
	if type(raw) ~= "table" then
		return nil
	end
	local t = raw :: { [any]: any }
	if t.team ~= "A" and t.team ~= "B" then
		return nil
	end
	local rows, cols = int(t.rows, 1, HeatMapView.MAX_BANDS), int(t.cols, 1, HeatMapView.MAX_BANDS)
	local cell = count(t.cell)
	if rows == nil or cols == nil or cell == nil or cell <= 0 then
		return nil
	end
	local match, session = scopeOf(t.match, rows, cols), scopeOf(t.session, rows, cols)
	if match == nil or session == nil then
		return nil
	end
	return { team = t.team :: string, cell = cell, rows = rows, cols = cols, match = match, session = session }
end

-- R-112: the server's explicit "you have no team" answer (HeatMapFeed.noTeamPayload: { noTeam = true }, no team field).
-- The panel drops its map on it. Anything else that isn't a map is still a malformed payload.
function HeatMapView.isNoTeam(raw: unknown): boolean
	if type(raw) ~= "table" then
		return false
	end
	local t = raw :: { [any]: any }
	return t.noTeam == true and t.team == nil
end

-- R-112: the map to keep when the player's team (the NetHeatMapTeam attribute) changes: only a map of that same team.
-- Leaving the team (nil) or switching to the other one drops it; the new team's map comes with its next push.
function HeatMapView.forTeam(payload: Payload?, team: unknown): Payload?
	if payload and payload.team == team then
		return payload
	end
	return nil
end

function HeatMapView.nextMode(mode: Mode): Mode
	if mode == "off" then
		return "match"
	elseif mode == "match" then
		return "session"
	end
	return "off"
end

-- The scope a mode shows (nil when off).
function HeatMapView.scopeOf(payload: Payload, mode: Mode): Scope?
	if mode == "match" then
		return payload.match
	elseif mode == "session" then
		return payload.session
	end
	return nil
end

-- Between rallies: should this payload open an auto panel? Only with the setting on, the panel off, and a match total
-- that went up (a point we conceded; a match start resets the total to 0 and opens nothing).
function HeatMapView.autoOpens(
	setting: boolean,
	mode: Mode,
	previousTotal: number?,
	payload: Payload
): boolean
	return setting and mode == "off" and payload.match.total > (previousTotal or 0)
end

-- rows x cols of counts (0 = empty) and the heaviest count.
function HeatMapView.grid(scope: Scope, rows: number, cols: number): ({ { number } }, number)
	local g: { { number } } = {}
	for r = 1, rows do
		g[r] = table.create(cols, 0)
	end
	local max = 0
	for _, c in scope.cells do
		g[c.row][c.col] = c.count
		max = math.max(max, c.count)
	end
	return g, max
end

-- The ramp share (0..1) of a count: 0 for an empty cell, then count / max (a single point already reads as light
-- blue, not as empty).
function HeatMapView.share(n: number, max: number): number
	if n <= 0 or max <= 0 then
		return 0
	end
	return math.clamp(n / max, 0, 1)
end

export type RGB = { R: number, G: number, B: number }

-- The cell's colour: `empty` for no points, else light -> dark by share.
function HeatMapView.colour(n: number, max: number, light: RGB, dark: RGB, empty: RGB): RGB
	if n <= 0 or max <= 0 then
		return { R = empty.R, G = empty.G, B = empty.B }
	end
	local s = HeatMapView.share(n, max)
	local function lerp(a: number, b: number): number
		return math.floor(a + (b - a) * s + 0.5)
	end
	return { R = lerp(light.R, dark.R), G = lerp(light.G, dark.G), B = lerp(light.B, dark.B) }
end

local function pct(x: number?): string
	return if x then string.format("%d%%", math.floor(x * 100 + 0.5)) else "?"
end

local function num(x: number?, fmt: string): string
	return if x then string.format(fmt, x) else "?"
end

local function depthName(row: number, rows: number): string
	if row == 1 then
		return "at the net"
	elseif row == rows then
		return "deep"
	end
	return "mid"
end

local function sideName(col: number, cols: number): string
	if cols >= 3 and col <= cols / 3 then
		return "left"
	elseif cols >= 3 and col > cols * 2 / 3 then
		return "right"
	end
	return "middle"
end

-- "row 1 col 3 (at the net, middle)": where a cell is, in the defenders' words.
function HeatMapView.where(row: number, col: number, rows: number, cols: number): string
	return `row {row} col {col} ({depthName(row, rows)}, {sideName(col, cols)})`
end

-- The hover / top-cell breakdown text, one line each (tools/heatmap's top-5 fields).
function HeatMapView.lines(c: Cell, total: number, rows: number, cols: number): { string }
	local b = c.breakdown
	local out = {
		`{HeatMapView.where(c.row, c.col, rows, cols)}: {c.count} of {total} points ({pct(
			if total > 0 then c.count / total else nil
		)})`,
		`hitter {b.hitter or "?"} ({pct(b.hitterShare)}), shot {b.shot or "?"} ({pct(b.shotShare)}), how {b.how or "?"}`,
		`flight {num(b.flight, "%.2f")} s, speed {num(b.speed, "%.0f")}, blockers up {num(b.blockers, "%.0f")}`,
		`read {num(b.readDist, "%.1f")} studs off (read cell hit {pct(b.readSameShare)}), nearest defender {num(
			b.nearest,
			"%.1f"
		)} studs`,
	}
	if b.reachableShare ~= nil or b.missReason ~= nil then
		table.insert(out, `reachable {pct(b.reachableShare)}, miss {b.missReason or "?"}`)
	end
	return out
end

-- The panel title and the scope line (`key` = the HeatMap action's key name, for the "next view" hint).
function HeatMapView.title(payload: Payload?, mode: Mode, key: string): (string, string)
	if mode == "off" then
		return "", ""
	end
	local which = if mode == "match" then "this match" else "this session"
	if payload == nil then
		return "Where we get scored on", "no map: you are not on a team in a Bots match"
	end
	local scope = HeatMapView.scopeOf(payload, mode) :: Scope
	local off = 0
	for _, n in scope.offGrid do
		off += n
	end
	local extra = if off > 0 then ` (+{off} not on the floor)` else ""
	return `Where team {payload.team} gets scored on`,
		`{which}: {scope.total} points{extra} · {key}: next view`
end

-- The default text under the grid before any hover: the heaviest cells.
function HeatMapView.topLines(scope: Scope, rows: number, cols: number, n: number): { string }
	local out: { string } = {}
	for i = 1, math.min(n, #scope.cells) do
		local c = scope.cells[i]
		local b = c.breakdown
		table.insert(
			out,
			`{i}. {HeatMapView.where(c.row, c.col, rows, cols)}: {c.count} ({b.hitter or "?"}, {b.shot or "?"})`
		)
	end
	if #out == 0 then
		table.insert(out, "no points yet")
	end
	return out
end

return HeatMapView
