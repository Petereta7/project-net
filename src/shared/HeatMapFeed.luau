--!strict
-- T-099 part 2: MatchLog events -> conceded points, one event at a time. Pure; shared by tools/heatmap (part 1, via
-- tests/HeatMapLog.parse over a whole log) and HeatMapService (part 2, live, from RecorderService's tap), so the tool
-- and the in-game map read a point the same way.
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
--   miss  - the conceder's T-094 `miss` in the rally (reachable, reason, studs short; Studio: only while recording).
--   nearest - the nearest conceding defender at contact (`attack.defenders`, T-099) to the landing.
--
-- The book (HeatMapService): per team, the map of this match (since the last `header`, i.e. the last Bots-mode
-- start) and of the session (every match since the server started), plus the off-grid counts. The payload is one
-- team's maps; HeatMapFeed.recipients picks who may get it (the server decides the team, never the client).

local Court = require("./Court")
local HeatMap = require("./HeatMap")

local HeatMapFeed = {}

HeatMapFeed.LINE_DEG = 15
HeatMapFeed.GRID_HOWS = { spike = true, tip = true, block = true, ace = true, free = true, touched = true }

export type Point = HeatMap.Point & {
	team: string,
	seed: number?,
	frame: number?,
	hitterId: number?,
	readCell: any?,
	gridded: boolean?,
}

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

function HeatMapFeed.other(team: string): string
	return if team == "A" then "B" else "A"
end

-- "left" / "middle" / "right" of a contact (x, z) in the hitter team's own frame (thirds of the court width).
function HeatMapFeed.pinOf(x: number, z: number, team: string): string
	local _, lat = HeatMap.toFrame(x, z, team)
	local third = Court.halfWidth() / 3
	if lat < -third then
		return "left"
	elseif lat > third then
		return "right"
	end
	return "middle"
end

function HeatMapFeed.shotOf(kind: string, contact: any, land: any): string
	if kind == "Feint" then
		return "tip"
	end
	if kind ~= "Spike" then
		return string.lower(kind)
	end
	local cx, _, cz = xyz(contact)
	local lx, _, lz = xyz(land)
	local deg = math.deg(math.atan2(math.abs(lz - cz), math.abs(lx - cx)))
	return if deg < HeatMapFeed.LINE_DEG then "line" else "cross"
end

-- One match's running state: the roles from the header, the current rally's events.
export type Rally = {
	roles: { [number]: string },
	seed: number?,
	touches: { any },
	reads: { any },
	attacks: { any },
	misses: { any },
	land: any,
}

function HeatMapFeed.newRally(): Rally
	return { roles = {}, seed = nil, touches = {}, reads = {}, attacks = {}, misses = {}, land = nil }
end

local function pointOf(s: Rally, e: any): Point
	local winner: string = e.team
	local conceder = HeatMapFeed.other(winner)
	local touches, land = s.touches, s.land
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
	local p: any = { team = conceder, how = how, seed = s.seed, frame = e.frame, depth = 0, lateral = 0 }
	if hit then
		p.hitterId = hit.who
		p.role = s.roles[hit.who]
		if hit.contact then
			local cx, _, cz = xyz(hit.contact)
			p.pin = HeatMapFeed.pinOf(cx, cz, winner)
		end
		p.speed = hit.power
		if land then
			p.shot = if hit.serve
				then "serve"
				elseif hit.contact then HeatMapFeed.shotOf(hit.kind, hit.contact, land.pos)
				else nil
			if land.t and hit.t then
				p.flight = land.t - hit.t
			end
		end
		local attack: any = nil
		for i = #s.attacks, 1, -1 do
			local a = s.attacks[i]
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
		for i = #s.reads, 1, -1 do
			local r = s.reads[i]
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
	for i = #s.misses, 1, -1 do
		local m = s.misses[i]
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
	p.gridded = inHalf and HeatMapFeed.GRID_HOWS[how] == true
	return p
end

-- One decoded event. Returns the conceded point at a `point` event (gridded or not), else nil. A `header` adds its
-- roles (a later header overwrites an id's role; nothing else is cleared, as part 1's parse did).
function HeatMapFeed.event(s: Rally, e: any): Point?
	local ev = e.ev
	if ev == "header" then
		s.seed = e.seed
		for _, list in (e.teams or {}) :: { [string]: { any } } do
			for _, b in list do
				if b.id ~= nil then
					s.roles[b.id] = b.role
				end
			end
		end
	elseif ev == "rally" then
		table.clear(s.touches)
		table.clear(s.reads)
		table.clear(s.attacks)
		table.clear(s.misses)
		s.land = nil
	elseif ev == "touch" then
		if e.accepted ~= false then
			table.insert(s.touches, e)
		end
	elseif ev == "read" then
		table.insert(s.reads, e)
	elseif ev == "attack" then
		table.insert(s.attacks, e)
	elseif ev == "miss" then
		table.insert(s.misses, e)
	elseif ev == "land" then
		s.land = e
	elseif ev == "point" and (e.team == "A" or e.team == "B") then
		return pointOf(s, e)
	end
	return nil
end

-- Adds a gridded point to `map` (its own team's), setting `readSame` (it needs the cell size). False when off-grid.
function HeatMapFeed.addTo(map: HeatMap.Map, p: Point): boolean
	if not p.gridded then
		return false
	end
	local q: any = p
	if q.readCell then
		local rx, _, rz = xyz(q.readCell)
		local rr, rc = HeatMap.cellOf(map, HeatMap.toFrame(rx, rz, p.team))
		local lr, lc = HeatMap.cellOf(map, p.depth, p.lateral)
		q.readSame = rr ~= nil and rr == lr and rc == lc
	end
	return HeatMap.add(map, p)
end

-- The book -----------------------------------------------------------------------------------------------------------

export type Scope = { maps: { [string]: HeatMap.Map }, offGrid: { [string]: { [string]: number } } }

export type Book = {
	cell: number,
	rally: Rally,
	match: Scope,
	session: Scope,
}

local function newScope(cell: number): Scope
	return { maps = { A = HeatMap.new(cell), B = HeatMap.new(cell) }, offGrid = { A = {}, B = {} } }
end

function HeatMapFeed.newBook(cell: number?): Book
	local c = cell or HeatMap.DEFAULT_CELL
	return { cell = c, rally = HeatMapFeed.newRally(), match = newScope(c), session = newScope(c) }
end

local function record(scope: Scope, p: Point)
	-- each scope keeps its own copy: addTo / decay write the weight and readSame per map
	local q = table.clone(p :: any) :: Point
	if not HeatMapFeed.addTo(scope.maps[p.team], q) then
		local t = scope.offGrid[p.team]
		t[p.how or "?"] = (t[p.how or "?"] or 0) + 1
	end
end

-- R-162: the side swap (BotService's `swap` event, between rallies): the two sides' maps and off-grid counts change
-- labels in both scopes, as SideSwap.exchange does for the per-side tables.
function HeatMapFeed.exchange(book: Book)
	for _, scope in { book.match, book.session } do
		scope.maps = { A = scope.maps.B, B = scope.maps.A }
		scope.offGrid = { A = scope.offGrid.B, B = scope.offGrid.A }
	end
end

-- One event into the book. Returns the teams whose maps changed: both at a `header` (a new match: the match maps
-- start empty) or a `swap` (R-162: the maps change side labels), the conceder at a `point`, else none.
function HeatMapFeed.feed(book: Book, e: any): { string }
	if e.ev == "swap" then
		-- R-162: the teams changed court sides (T-131 2b; the book is keyed by side label): each team's maps move
		-- with it, so a team's map stays "where the other team scores on us" for the whole match / session
		HeatMapFeed.exchange(book)
		return { "A", "B" }
	end
	if e.ev == "header" then
		book.match = newScope(book.cell)
		book.rally = HeatMapFeed.newRally()
		HeatMapFeed.event(book.rally, e)
		return { "A", "B" }
	end
	local p = HeatMapFeed.event(book.rally, e)
	if not p then
		return {}
	end
	record(book.match, p)
	record(book.session, p)
	return { p.team }
end

-- The payload --------------------------------------------------------------------------------------------------------

export type CellPayload = {
	row: number,
	col: number,
	count: number,
	breakdown: HeatMap.Breakdown,
}

export type MapPayload = {
	total: number,
	cells: { CellPayload }, -- every non-empty cell, heaviest first (HeatMap.top order)
	offGrid: { [string]: number }, -- how -> count (errors, block-outs, faults: points not on the floor of the half)
}

-- S -> C (HeatMap remote): one team's maps. Row 1 at the net, columns from the defenders' left (HeatMap's frame).
export type Payload = {
	team: string,
	cell: number,
	rows: number,
	cols: number,
	match: MapPayload,
	session: MapPayload,
}

local function mapPayload(scope: Scope, team: string): MapPayload
	local map = scope.maps[team]
	local cells: { CellPayload } = {}
	for _, c in HeatMap.top(map, map.rows * map.cols) do
		table.insert(
			cells,
			{ row = c.row, col = c.col, count = c.count, breakdown = HeatMap.breakdown(map, c.row, c.col) }
		)
	end
	return { total = map.total, cells = cells, offGrid = table.clone(scope.offGrid[team]) }
end

function HeatMapFeed.payload(book: Book, team: string): Payload
	assert(team == "A" or team == "B", "HeatMapFeed.payload: team must be A or B")
	local map = book.match.maps[team]
	return {
		team = team,
		cell = book.cell,
		rows = map.rows,
		cols = map.cols,
		match = mapPayload(book.match, team),
		session = mapPayload(book.session, team),
	}
end

-- Who gets `team`'s map: only the players `teamOf` (the server's own team table) puts on that team. A player with no
-- team (a spectator, Bots off) gets nothing; nothing a client sends changes this.
function HeatMapFeed.recipients<P>(players: { P }, teamOf: (P) -> string?, team: string): { P }
	local out: { P } = {}
	for _, p in players do
		if teamOf(p) == team then
			table.insert(out, p)
		end
	end
	return out
end

-- R-112: the explicit "you have no team" answer (S -> C). A request from a player with no team gets this, and so does
-- a player whose team goes away (leaves the match, turns spectator, Bots off), so the client drops the old map.
-- `{ team = nil }` would arrive as `{}` (indistinguishable from a malformed table), so the marker is a field of its own.
export type NoTeamPayload = { noTeam: true }

function HeatMapFeed.noTeamPayload(): NoTeamPayload
	return { noTeam = true }
end

export type TeamChange<P> = { player: P, team: string? }

-- R-112: who changed team since the last look. `last` (player -> team) is updated in place; a player not in `players`
-- any more is forgotten (no change reported: it left). A player seen for the first time with no team is not a change
-- (it never had a map); first time with a team is one (the attribute goes up).
function HeatMapFeed.teamChanges<P>(
	players: { P },
	teamOf: (P) -> string?,
	last: { [P]: string }
): { TeamChange<P> }
	local out: { TeamChange<P> } = {}
	local seen: { [P]: boolean } = {}
	for _, p in players do
		seen[p] = true
		local team = teamOf(p)
		if team ~= last[p] then
			table.insert(out, { player = p, team = team })
			last[p] = team :: any
		end
	end
	for p in last do
		if not seen[p] then
			last[p] = nil
		end
	end
	return out
end

return HeatMapFeed
