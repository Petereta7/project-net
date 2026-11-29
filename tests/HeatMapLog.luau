--!strict
-- T-099 part 1: MatchLog events -> conceded points (HeatMap.Point per team), plus the tool's outputs (JSON table,
-- SVG, ASCII). Used by tools/heatmap and tests/HeatMap.spec. Part 2: how a point is read lives in the shared
-- HeatMapFeed (the in-game map reads it the same way); parse / maps here run a whole log through it.

local Court = require("../src/shared/Court")
local HeatMap = require("../src/shared/HeatMap")
local HeatMapFeed = require("../src/shared/HeatMapFeed")

local HeatMapLog = {}

HeatMapLog.LINE_DEG = HeatMapFeed.LINE_DEG
HeatMapLog.GRID_HOWS = HeatMapFeed.GRID_HOWS

export type Point = HeatMapFeed.Point

HeatMapLog.pinOf = HeatMapFeed.pinOf
HeatMapLog.shotOf = HeatMapFeed.shotOf

export type Parsed = {
	points: { Point }, -- every conceded point, gridded or not
	offGrid: { [string]: { [string]: number } }, -- team -> how -> count
}

-- One match's events (decoded, header first) -> its conceded points.
function HeatMapLog.parse(events: { any }, into: Parsed?): Parsed
	local out: Parsed = into or { points = {}, offGrid = { A = {}, B = {} } }
	local rally = HeatMapFeed.newRally()
	for _, e in events do
		local p = HeatMapFeed.event(rally, e)
		if p then
			if not p.gridded then
				local t = out.offGrid[p.team]
				local how = p.how or "?"
				t[how] = (t[how] or 0) + 1
			end
			table.insert(out.points, p)
		end
	end
	return out
end

-- The per-team maps from parsed points (only the gridded ones). `readSame` is set here: it needs the cell size.
function HeatMapLog.maps(parsed: Parsed, cell: number?): { [string]: HeatMap.Map }
	local maps = { A = HeatMap.new(cell), B = HeatMap.new(cell) }
	for _, p in parsed.points do
		HeatMapFeed.addTo(maps[p.team], p)
	end
	return maps
end

-- The coverage-chain metric (T-099 acceptance): of the spike / tip kills with a read, the share whose landing was
-- in the read cell (the defence read it and still left it).
function HeatMapLog.readButUncovered(map: HeatMap.Map): (number, number, number)
	local kills, same = 0, 0
	for _, list in map.points do
		for _, p in list do
			if (p.how == "spike" or p.how == "tip") and p.readSame ~= nil then
				kills += p.w or 1
				if p.readSame then
					same += p.w or 1
				end
			end
		end
	end
	return kills, same, if kills > 0 then same / kills else 0
end

-- The cell's label in the frame ("depth 0-10, lateral -30.5..-20.5").
function HeatMapLog.cellLabel(map: HeatMap.Map, row: number, col: number): string
	local d0, d1, l0, l1 = HeatMap.bounds(map, row, col)
	return string.format("depth %g-%g, lateral %.1f..%.1f", d0, d1, l0, l1)
end

function HeatMapLog.json(map: HeatMap.Map, team: string, offGrid: { [string]: number }): { [string]: any }
	local top = {}
	for _, c in HeatMap.top(map, 5) do
		local b = HeatMap.breakdown(map, c.row, c.col)
		table.insert(top, {
			row = c.row,
			col = c.col,
			label = HeatMapLog.cellLabel(map, c.row, c.col),
			breakdown = b,
		})
	end
	local kills, same, share = HeatMapLog.readButUncovered(map)
	return {
		team = team,
		frame = "depth from the net (rows, row 1 at the net), lateral right of centre as the defenders face the net (cols, col 1 = their left)",
		cell = map.cell,
		rows = map.rows,
		cols = map.cols,
		grid = HeatMap.grid(map),
		total = map.total,
		offGrid = offGrid,
		top = top,
		readButUncovered = { kills = kills, inReadCell = same, share = share },
	}
end

function HeatMapLog.ascii(map: HeatMap.Map, team: string): { string }
	local lines = {
		string.format(
			"team %s conceded (%g studs cells; net at the top, defenders' left -> right)",
			team,
			map.cell
		),
	}
	local header = "        "
	for c = 1, map.cols do
		local _, _, l0 = HeatMap.bounds(map, 1, c)
		header ..= string.format("%6.1f", l0)
	end
	table.insert(lines, header)
	table.insert(lines, "  NET   " .. string.rep("=", 6 * map.cols))
	local grid = HeatMap.grid(map)
	for r = 1, map.rows do
		local d0 = HeatMap.bounds(map, r, 1)
		local s = string.format("%5.0f | ", d0)
		for c = 1, map.cols do
			local n = grid[r][c]
			s ..= if n > 0 then string.format("%6g", math.floor(n * 10 + 0.5) / 10) else "     ."
		end
		table.insert(lines, s)
	end
	return lines
end

-- A single-hue light -> dark blue ramp (0..1).
function HeatMapLog.ramp(f: number): string
	local a = { 0xEF, 0xF6, 0xFC }
	local b = { 0x08, 0x30, 0x6B }
	local t = math.clamp(f, 0, 1)
	local function ch(i: number): number
		return math.floor(a[i] + (b[i] - a[i]) * t + 0.5)
	end
	return string.format("#%02X%02X%02X", ch(1), ch(2), ch(3))
end

function HeatMapLog.svg(map: HeatMap.Map, team: string): string
	local px = 12 -- pixels per stud
	local hl, hw = Court.halfLength(), Court.halfWidth()
	local margin = 40
	local w = math.ceil(2 * hw * px) + 2 * margin
	local h = math.ceil(hl * px) + 2 * margin + 20
	local grid = HeatMap.grid(map)
	local maxN = 0
	for r = 1, map.rows do
		for c = 1, map.cols do
			maxN = math.max(maxN, grid[r][c])
		end
	end
	local out = {
		string.format(
			'<svg xmlns="http://www.w3.org/2000/svg" width="%d" height="%d" viewBox="0 0 %d %d" font-family="sans-serif">',
			w,
			h,
			w,
			h
		),
		string.format('<rect width="%d" height="%d" fill="#FFFFFF"/>', w, h),
		string.format(
			'<text x="%d" y="22" font-size="16" fill="#1A1A1A">Team %s: where it gets scored on (%g points, %g-stud cells)</text>',
			margin,
			team,
			map.total,
			map.cell
		),
	}
	local top = margin + 20
	for r = 1, map.rows do
		for c = 1, map.cols do
			local d0, d1, l0, l1 = HeatMap.bounds(map, r, c)
			local n = grid[r][c]
			local x = margin + (l0 + hw) * px
			local y = top + d0 * px
			local cw, chh = (l1 - l0) * px, (d1 - d0) * px
			local f = if maxN > 0 then n / maxN else 0
			table.insert(
				out,
				string.format(
					'<rect x="%.1f" y="%.1f" width="%.1f" height="%.1f" fill="%s" stroke="#FFFFFF" stroke-width="1"/>',
					x,
					y,
					cw,
					chh,
					HeatMapLog.ramp(f)
				)
			)
			if n > 0 then
				table.insert(
					out,
					string.format(
						'<text x="%.1f" y="%.1f" font-size="14" text-anchor="middle" dominant-baseline="middle" fill="%s">%g</text>',
						x + cw / 2,
						y + chh / 2,
						if f > 0.5 then "#FFFFFF" else "#1A1A1A",
						math.floor(n * 10 + 0.5) / 10
					)
				)
			end
		end
	end
	table.insert(
		out,
		string.format(
			'<line x1="%d" y1="%d" x2="%d" y2="%d" stroke="#1A1A1A" stroke-width="4"/>',
			margin,
			top,
			w - margin,
			top
		)
	)
	table.insert(
		out,
		string.format('<text x="%d" y="%d" font-size="12" fill="#1A1A1A">NET</text>', w - margin + 4, top + 4)
	)
	table.insert(
		out,
		string.format(
			'<text x="%d" y="%d" font-size="12" fill="#555555">left (as the defenders face the net)</text>',
			margin,
			h - 10
		)
	)
	table.insert(
		out,
		string.format(
			'<text x="%d" y="%d" font-size="12" text-anchor="end" fill="#555555">right</text>',
			w - margin,
			h - 10
		)
	)
	table.insert(out, "</svg>")
	return table.concat(out, "\n")
end

return HeatMapLog
