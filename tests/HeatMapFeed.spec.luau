--!strict
-- T-099 part 2 (server): HeatMapFeed — the live book reads points exactly as tools/heatmap does (parse parity, with
-- Vector3 positions as the game emits them), match vs session scopes, off-grid counts, the team payload (only that
-- team's points, heaviest first, breakdowns), who receives it (only that team's players; a spectator gets nothing),
-- the payload size, and HeatMapService's source never broadcasts and never reads the request payload.

local fs = require("@lune/fs")
local HeatMap = require("../src/shared/HeatMap")
local HeatMapFeed = require("../src/shared/HeatMapFeed")
local HeatMapLog = require("./HeatMapLog")
local NetNames = require("../src/shared/NetNames")
local expect = require("./expect")

local function header(): any
	local function team(base: number): { any }
		local roles = { "setter", "outside", "middle", "opposite", "outside", "middle" }
		local out = {}
		for i, r in roles do
			out[i] = { id = base + i, role = r, slot = i }
		end
		return out
	end
	return { ev = "header", seed = 7, teams = { A = team(0), B = team(100) } }
end

local function v(t: { number }, asVector: boolean?): any
	return if asVector then Vector3.new(t[1], t[2], t[3]) else t
end

-- One rally: `hitter` of `hitterTeam` spikes from `contact`, it lands at `land` (In) on the other side. `reason` /
-- `side` override the landing (an out ball).
local function rally(
	n: number,
	hitter: number,
	hitterTeam: string,
	contact: { number },
	land: { number },
	opts: { vec: boolean?, read: { number }?, reason: string?, side: string? }?
): { any }
	local o = opts or {}
	local conceder = if hitterTeam == "A" then "B" else "A"
	local t = n * 10
	local ev: { any } = {
		{ ev = "rally", n = n, t = t },
		{
			ev = "touch",
			who = 1,
			team = "A",
			kind = "Serve",
			serve = true,
			accepted = true,
			contact = v({ -63, 5, 0 }, o.vec),
			power = 130,
			t = t + 0.1,
		},
	}
	if o.read then
		table.insert(
			ev,
			{ ev = "read", team = conceder, hitter = hitter, cell = v(o.read, o.vec), t = t + 1.0 }
		)
	end
	table.insert(ev, {
		ev = "touch",
		who = hitter,
		team = hitterTeam,
		kind = "Spike",
		accepted = true,
		contact = v(contact, o.vec),
		power = 140,
		t = t + 1.5,
	})
	table.insert(ev, {
		ev = "attack",
		hitter = hitter,
		team = hitterTeam,
		jumpers = 1,
		defenders = { { id = 9, pos = v({ land[1] + 3, 0, land[3] + 4 }, o.vec) } },
		t = t + 1.5,
	})
	local reason = o.reason or "In"
	table.insert(
		ev,
		{ ev = "land", pos = v(land, o.vec), result = reason, side = o.side or conceder, t = t + 1.75 }
	)
	table.insert(ev, {
		ev = "point",
		team = if reason == "In" then hitterTeam else conceder,
		reason = reason,
		t = t + 1.75,
		frame = 100 * n,
	})
	return ev
end

-- A's hitters score on B three times (two in one cell), B's once on A, plus one A spike out (B wins, off the grid).
local function match(vec: boolean?): { any }
	local out: { any } = { header() }
	local rallies = {
		rally(1, 2, "A", { -3, 10, -15 }, { 25, 0, 14 }, { vec = vec, read = { 24, 0, 13 } }),
		rally(2, 2, "A", { -3, 10, -15 }, { 26, 0, 15 }, { vec = vec }),
		rally(3, 4, "A", { -3, 10, 15 }, { 50, 0, -10 }, { vec = vec }),
		rally(4, 103, "B", { 3, 10, 0 }, { -20, 0, 5 }, { vec = vec }),
		rally(5, 2, "A", { -3, 10, -15 }, { 80, 0, 0 }, { vec = vec, reason = "Out", side = "B" }),
	}
	for _, r in rallies do
		for _, e in r do
			table.insert(out, e)
		end
	end
	return out
end

local function feedAll(book: HeatMapFeed.Book, events: { any }): { string }
	local changed = {}
	for _, e in events do
		for _, team in HeatMapFeed.feed(book, e) do
			table.insert(changed, team)
		end
	end
	return changed
end

local function gridText(map: HeatMap.Map): string
	local rows = {}
	for _, row in HeatMap.grid(map) do
		table.insert(rows, table.concat(row, ","))
	end
	return table.concat(rows, "|")
end

return function(test)
	test(
		"feed = tools/heatmap's parse: the same grids, totals and breakdowns (array and Vector3 positions)",
		function()
			local parsed = HeatMapLog.parse(match())
			local maps = HeatMapLog.maps(parsed)
			for _, vec in { false, true } do
				local book = HeatMapFeed.newBook()
				feedAll(book, match(vec))
				for _, team in { "A", "B" } do
					local live = book.match.maps[team]
					expect.equal(gridText(live), gridText(maps[team]), `grid {team} vec={vec}`)
					expect.equal(live.total, maps[team].total, `total {team}`)
					for _, c in HeatMap.top(maps[team], 5) do
						local a = HeatMap.breakdown(live, c.row, c.col)
						local b = HeatMap.breakdown(maps[team], c.row, c.col)
						expect.equal(a.hitter, b.hitter)
						expect.equal(a.shot, b.shot)
						expect.equal(a.readSameShare, b.readSameShare)
						expect.near(a.nearest :: number, b.nearest :: number, 1e-9)
						expect.near(a.flight :: number, b.flight :: number, 1e-9)
					end
				end
			end
			expect.equal(HeatMapFeed.newBook().match.maps.B.total, 0)
		end
	)

	test(
		"book: B conceded 3 on the grid + A's out ball off it; A conceded 1; feed names the conceder per point",
		function()
			local book = HeatMapFeed.newBook()
			local changed = feedAll(book, match())
			expect.equal(table.concat(changed, ""), "AB" .. "BBBA" .. "A") -- header both; then each point's conceder
			expect.equal(book.match.maps.B.total, 3)
			expect.equal(book.match.maps.A.total, 1)
			expect.equal(book.match.offGrid.A.error, 1) -- A's own spike out: A conceded, not on A's floor
			expect.equal(book.match.offGrid.B.error, nil)
			local b = HeatMap.breakdown(book.match.maps.B, HeatMap.cellOf(book.match.maps.B, 25, -14))
			expect.equal(b.count, 2)
			expect.equal(b.hitter, "outside left")
			expect.equal(b.readSameShare, 1) -- the read cell (24, 13) shares the landing's cell, counted once
		end
	)

	test(
		"R-162: a side swap moves each team's maps with it (match + session) + mutation (no exchange)",
		function()
			-- set 1: Team 1 on side A (3 in-grid points on side B, 1 on side A, A's spike out off the grid under A); the swap;
			-- set 2: Team 2 now on side A scores once on side B (Team 1)
			local set2 = rally(6, 2, "A", { -3, 10, -15 }, { 25, 0, 14 })
			local function play(withSwap: boolean): (HeatMapFeed.Book, { string })
				local book = HeatMapFeed.newBook()
				feedAll(book, match())
				local changed = if withSwap
					then HeatMapFeed.feed(book, { ev = "swap", set = 1, humans = "B" })
					else {}
				feedAll(book, set2)
				return book, changed
			end
			local book, changed = play(true)
			expect.equal(table.concat(changed, ","), "A,B", "both teams' maps are pushed again at the swap")
			-- Team 1 (side B now): its 1 conceded point of set 1 + the new one; Team 2 (side A now): its 3 of set 1
			expect.equal(book.match.maps.B.total, 2, "Team 1's match map follows it to side B")
			expect.equal(book.match.maps.A.total, 3, "Team 2's match map follows it to side A")
			expect.equal(book.session.maps.B.total, 2, "session too")
			expect.equal(book.session.maps.A.total, 3, "session too")
			expect.equal(book.match.offGrid.B.error, 1, "the off-grid count moves with its team")
			expect.equal(book.match.offGrid.A.error, nil, "nothing of Team 1's left under A")
			-- a second swap (the swap back after the match) restores the labels
			HeatMapFeed.feed(book, { ev = "swap", set = 2, humans = "A" })
			expect.equal(book.match.maps.A.total, 2, "swap back")
			expect.equal(book.match.maps.B.total, 3, "swap back")
			-- mutation: no exchange -> Team 1's map (B) mixes Team 2's 3 set-1 points with its own new one (caught)
			local mutant = play(false)
			expect.equal(
				mutant.match.maps.B.total,
				4,
				"mutant: the opponents' set-1 history under the humans' label"
			)
			expect.truthy(mutant.match.maps.B.total ~= 2, "mutation caught")
		end
	)

	test("match vs session: a new header empties the match maps, the session keeps every match", function()
		local book = HeatMapFeed.newBook()
		feedAll(book, match())
		feedAll(book, match())
		expect.equal(book.match.maps.B.total, 3)
		expect.equal(book.session.maps.B.total, 6)
		expect.equal(book.match.offGrid.A.error, 1)
		expect.equal(book.session.offGrid.A.error, 2)
		-- each scope has its own copy of a point (the weights are per map)
		HeatMap.decay(book.session.maps.B, 0.5)
		expect.equal(book.match.maps.B.total, 3)
		expect.near(book.session.maps.B.total, 3, 1e-9)
		HeatMap.decay(book.match.maps.B, 1) -- re-sums from its own points' weights: untouched by the session's decay
		expect.near(book.match.maps.B.total, 3, 1e-9)
	end)

	test(
		"payload: only that team's points, cells heaviest first with breakdowns, both scopes, frame size",
		function()
			local book = HeatMapFeed.newBook()
			feedAll(book, match())
			local p = HeatMapFeed.payload(book, "B")
			expect.equal(p.team, "B")
			expect.equal(p.cell, HeatMap.DEFAULT_CELL)
			expect.equal(p.rows, book.match.maps.B.rows)
			expect.equal(p.cols, book.match.maps.B.cols)
			expect.equal(p.match.total, 3)
			expect.equal(#p.match.cells, 2)
			expect.equal(p.match.cells[1].count, 2)
			expect.equal(p.match.cells[1].breakdown.count, 2)
			expect.equal(p.match.cells[2].count, 1)
			expect.equal(p.session.total, 3)
			local a = HeatMapFeed.payload(book, "A")
			expect.equal(a.match.total, 1) -- none of B's three points
			expect.equal(#a.match.cells, 1)
			expect.equal(a.match.offGrid.error, 1)
			expect.equal(p.match.offGrid.error, nil)
			expect.equal(a.match.cells[1].breakdown.hitter, "middle middle") -- id 103 = B slot 3
			expect.equal((pcall(HeatMapFeed.payload, book, "C")), false)
		end
	)

	test(
		"recipients: only the team's players; a spectator / Bots-off player (no team) and the other team get nothing",
		function()
			local teams: { [string]: string? } = { ann = "A", bea = "A", cal = "B", spec = nil }
			local players = { "ann", "spec", "bea", "cal" }
			local function teamOf(p: string): string?
				return teams[p]
			end
			expect.equal(table.concat(HeatMapFeed.recipients(players, teamOf, "A"), ","), "ann,bea")
			expect.equal(table.concat(HeatMapFeed.recipients(players, teamOf, "B"), ","), "cal")
			local none = function(_p: string): string?
				return nil
			end
			expect.equal(#HeatMapFeed.recipients(players, none, "A"), 0)
			expect.equal(#HeatMapFeed.recipients({}, teamOf, "A"), 0)
		end
	)

	test("payload size: every cell of both scopes filled stays a modest reliable message", function()
		local book = HeatMapFeed.newBook()
		local events: { any } = { header() }
		local n = 0
		for depth = 1, 60, 3 do
			for lat = -29, 29, 3 do
				n += 1
				for _, e in
					rally(n, 2, "A", { -3, 10, -15 }, { depth, 0, -lat }, { read = { depth, 0, -lat } })
				do
					table.insert(events, e)
				end
			end
		end
		feedAll(book, events)
		local p = HeatMapFeed.payload(book, "B")
		expect.equal(#p.match.cells, p.rows * p.cols)
		local bytes = NetNames.payloadBytes(p)
		print(`  full map payload: {p.rows} x {p.cols} cells x 2 scopes, ~{bytes} bytes`)
		expect.truthy(bytes < 32 * 1024, `payload {bytes} bytes`)
	end)

	test(
		"HeatMapService: FireClient per recipient only, team from BotService:TeamOfPlayer, request content unread",
		function()
			local src = fs.readFile("src/server/Services/HeatMapService.luau")
			local code = string.gsub(src, "%-%-[^\n]*", "") -- comments may name FireAllClients
			expect.equal(string.find(code, "FireAllClients", 1, true), nil)
			expect.truthy(string.find(code, "HeatMapFeed.recipients(", 1, true) ~= nil)
			expect.truthy(string.find(code, "BotService:TeamOfPlayer(player)", 1, true) ~= nil)
			-- the request handler takes the payload as `_payload` and never reads it
			expect.truthy(
				string.find(code, "function onRequest(player: Player, _payload: unknown)", 1, true) ~= nil
			)
			expect.equal(select(2, string.gsub(code, "_payload", "")), 1)
			expect.truthy(NetNames.className("HeatMap") == "RemoteEvent")
			expect.truthy(table.find(NetNames.Names, "HeatMap") ~= nil)
		end
	)
	test(
		"R-112 teamChanges: A -> spectate -> B is reported once each; a first look with no team and a left player are not",
		function()
			local teams: { [string]: string? } = { ann = "A", spec = nil }
			local function teamOf(p: string): string?
				return teams[p]
			end
			local last: { [string]: string } = {}
			local function look(players: { string }): string
				local out = {}
				for _, c in HeatMapFeed.teamChanges(players, teamOf, last) do
					table.insert(out, `{c.player}={c.team or "nil"}`)
				end
				return table.concat(out, ",")
			end
			expect.equal(look({ "ann", "spec" }), "ann=A", "first look: only a real team is a change")
			expect.equal(look({ "ann", "spec" }), "", "nothing changed")
			teams.ann = nil -- ann turns spectator
			expect.equal(look({ "ann", "spec" }), "ann=nil", "team gone")
			expect.equal(last.ann, nil)
			expect.equal(look({ "ann", "spec" }), "", "reported once")
			teams.ann = "B"
			expect.equal(look({ "ann", "spec" }), "ann=B", "joins B")
			teams.ann = "A"
			expect.equal(look({ "ann", "spec" }), "ann=A", "switches A")
			expect.equal(look({ "spec" }), "", "a player who left is not a change")
			expect.equal(last.ann, nil, "and is forgotten")
			expect.equal(look({ "ann" }), "ann=A", "rejoining with a team is seen again")
		end
	)

	test(
		"R-112 no-team answer: a marker of its own (not {}), and the service sends it on a no-team request and on a team loss",
		function()
			local p = HeatMapFeed.noTeamPayload() :: any
			expect.equal(p.noTeam, true)
			expect.equal(p.team, nil)
			local src = fs.readFile("src/server/Services/HeatMapService.luau")
			local code = string.gsub(src, "%-%-[^\n]*", "")
			local onRequest = string.match(code, "local function onRequest%(.-\nend") :: string
			expect.truthy(onRequest, "onRequest found")
			expect.truthy(
				string.find(
					onRequest,
					"else%s+Net%.HeatMap%(%):FireClient%(player, HeatMapFeed%.noTeamPayload%(%)%)"
				),
				"a request with no team is answered with the no-team marker"
			)
			local poll = string.match(code, "local function pollTeams%(.-\nend") :: string
			expect.truthy(poll, "pollTeams found")
			expect.truthy(
				string.find(poll, "HeatMapFeed.teamChanges(Players:GetPlayers(), teamOf, lastTeam)", 1, true)
			)
			expect.truthy(
				string.find(poll, 'SetAttribute("NetHeatMapTeam", change.team)', 1, true),
				"attribute published"
			)
			expect.truthy(
				string.find(
					poll,
					"if change.team == nil then%s+Net%.HeatMap%(%):FireClient%(change%.player, HeatMapFeed%.noTeamPayload%(%)%)"
				),
				"team loss is told"
			)
			expect.truthy(
				string.find(
					code,
					'RunService.Heartbeat:Connect(PerfProbe.wrap("HeatMapService.pollTeams", pollTeams))',
					1,
					true
				),
				"polled"
			)
			expect.truthy(string.find(code, "lastTeam[player] = nil", 1, true), "forgotten on leave")
			expect.equal(string.find(code, "FireAllClients", 1, true), nil)
		end
	)
end
