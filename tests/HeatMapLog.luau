--!strict
-- T-099 part 1: MatchLog events -> conceded points (HeatMap.Point per team), plus the tool's outputs (JSON table,
-- SVG, ASCII). Used by tools/heatmap and tests/HeatMap.spec.
--
-- A point is read at its `point` event, from the rally's events before it:
--   how   - "spike" / "tip" / "block" (a block kill) / "ace" / "free" (a set / receive / dive over that dropped in) when
--           the winner touched last and the ball landed in the conceder's half; "touched" when the conceder touched
--           last and it dropped in its own half; off the grid: "error" (the conceder's ball out / net / antenna or a
--           rules fault), "blockout" (the conceder's block sent it out), "fault" (the conceder lost it without the
--           last touch, e.g. a serve-clock or foot fault).
--   the hitter - the winner's last accepted touch (role from the header, pin = its contact in its own frame).
--   shot  - Feint -> "tip"; Spike -> "line" when the flight is within LINE_DEG of straight, else "cross"; other
--           kinds lower-case.
--   read  - the conceder's last `read` before that touch (the cell its defence read as most likely).
--   miss  - the conceder's T-094 `miss` in the rally (reachable, reason, studs short).
--   nearest - the nearest conceding defender at contact (`attack.defenders`, T-099) to the landing.

local Court = require("../src/shared/Court")
local HeatMap = require("../src/shared/HeatMap")

local HeatMapLog = {}

HeatMapLog.LINE_DEG = 15
HeatMapLog.GRID_HOWS = { spike = true, tip = true, block = true, ace = true, free = true, touched = true }

export type Point = HeatMap.Point & { team: string, seed: number?, frame: number?, hitterId: number? }

local function xyz(v: any): (number, number, number)
	if typeof(v) == "Vector3" then
		return v.X, v.Y, v.Z
	end
	return v[1], v[2], v[3]
end

local function flatDist(a: any, b: any): number
	local ax, _, az = xyz(a)
	local bx, _, bz = xyz(b)
	return math.sqrt((ax - bx) ^ 2 + (az - bz) ^ 2)
end

local function other(team: string): string
	return if team == "A" then "B" else "A"
end

-- "left" / "middle" / "right" of a contact (x, z) in the hitter team's own frame (thirds of the court width).
function HeatMapLog.pinOf(x: number, z: number, team: string): string
	local _, lat = HeatMap.toFrame(x, z, team)
	local third = Court.halfWidth() / 3
	if lat < -third then
		return "left"
	elseif lat > third then
		return "right"
	end
	return "middle"
end

function HeatMapLog.shotOf(kind: string, contact: any, land: any): string
	if kind == "Feint" then
		return "tip"
	end
	if kind ~= "Spike" then
		return string.lower(kind)
	end
	local cx, _, cz = xyz(contact)
	local lx, _, lz = xyz(land)
	local deg = math.deg(math.atan2(math.abs(lz - cz), math.abs(lx - cx)))
	return if deg < HeatMapLog.LINE_DEG then "line" else "cross"
end

export type Parsed = {
	points: { Point }, -- every conceded point, gridded or not
	offGrid: { [string]: { [string]: number } }, -- team -> how -> count
}

-- One match's events (decoded, header first) -> its conceded points.
function HeatMapLog.parse(events: { any }, into: Parsed?): Parsed
	local out: Parsed = into or { points = {}, offGrid = { A = {}, B = {} } }
	local roles: { [number]: string } = {}
	local seed: number? = nil
	local touches: { any } = {}
	local reads: { any } = {}
	local attacks: { any } = {}
	local misses: { any } = {}
	local land: any = nil
	for _, e in events do
		local ev = e.ev
		if ev == "header" then
			seed = e.seed
			for _, list in (e.teams or {}) :: { [string]: { any } } do
				for _, b in list do
					roles[b.id] = b.role
				end
			end
		elseif ev == "rally" then
			table.clear(touches)
			table.clear(reads)
			table.clear(attacks)
			table.clear(misses)
			land = nil
		elseif ev == "touch" then
			if e.accepted ~= false then
				table.insert(touches, e)
			end
		elseif ev == "read" then
			table.insert(reads, e)
		elseif ev == "attack" then
			table.insert(attacks, e)
		elseif ev == "miss" then
			table.insert(misses, e)
		elseif ev == "land" then
			land = e
		elseif ev == "point" then
			local winner: string = e.team
			local conceder = other(winner)
			local last = touches[#touches]
			local hit: any = nil
			for i = #touches, 1, -1 do
				if touches[i].team == winner then
					hit = touches[i]
					break
				end
			end
			local how: string
			local inHalf = land ~= nil and e.reason == "In" and land.side == conceder
			if inHalf and last and last.team == winner then
				how = if last.serve
					then "ace"
					elseif last.kind == "Spike" then "spike"
					elseif last.kind == "Feint" then "tip"
					elseif last.kind == "Block" then "block"
					else "free"
			elseif inHalf and last then
				how = "touched"
			elseif inHalf then
				how = "free"
			elseif last and last.team == conceder then
				how = if last.kind == "Block" then "blockout" else "error"
			else
				how = "fault"
			end
			local p: any =
				{ team = conceder, how = how, seed = seed, frame = e.frame, depth = 0, lateral = 0 }
			if hit then
				p.hitterId = hit.who
				p.role = roles[hit.who]
				local cx, _, cz = xyz(hit.contact)
				p.pin = HeatMapLog.pinOf(cx, cz, winner)
				p.speed = hit.power
				if land then
					p.shot = if hit.serve then "serve" else HeatMapLog.shotOf(hit.kind, hit.contact, land.pos)
					p.flight = land.t - hit.t
				end
				local attack: any = nil
				for i = #attacks, 1, -1 do
					local a = attacks[i]
					if a.hitter == hit.who and a.t <= hit.t + 1e-6 then
						attack = a
						break
					end
				end
				if attack and attack.t >= hit.t - 1e-6 then
					p.blockers = attack.jumpers
					if land and attack.defenders then
						local best = math.huge
						for _, d in attack.defenders :: { any } do
							best = math.min(best, flatDist(d.pos, land.pos))
						end
						if best < math.huge then
							p.nearest = best
						end
					end
				end
				local read: any = nil
				for i = #reads, 1, -1 do
					local r = reads[i]
					if r.team == conceder and r.t <= hit.t + 1e-6 then
						read = r
						break
					end
				end
				if read and read.cell and land then
					p.readCell = read.cell
					p.readDist = flatDist(read.cell, land.pos)
				end
			end
			for i = #misses, 1, -1 do
				local m = misses[i]
				if m.team == conceder then
					p.reachable = m.reachable
					p.missReason = m.reason
					p.studs = m.studs
					break
				end
			end
			if land then
				local lx, _, lz = xyz(land.pos)
				p.depth, p.lateral = HeatMap.toFrame(lx, lz, conceder)
			end
			p.gridded = inHalf and HeatMapLog.GRID_HOWS[how] == true
			if not p.gridded then
				local t = out.offGrid[conceder]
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
		local q: any = p
		if q.gridded then
			local map = maps[p.team]
			if q.readCell then
				local rx, _, rz = xyz(q.readCell)
				local rr, rc = HeatMap.cellOf(map, HeatMap.toFrame(rx, rz, p.team))
				local lr, lc = HeatMap.cellOf(map, p.depth, p.lateral)
				q.readSame = rr ~= nil and rr == lr and rc == lc
			end
			HeatMap.add(map, p)
		end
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
