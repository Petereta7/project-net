--!strict
-- T-099 part 2 (client): HeatMapView — the panel's pure half. The server's own payload (HeatMapFeed.payload) passes
-- sanitize unchanged; malformed payloads / fields are dropped; the off -> match -> session -> off cycle; the
-- between-rallies auto-open rule; the grid, the one-hue ramp and the breakdown text; and source rows for
-- HeatMapController (never a menu, the request carries nothing, sanitize before use) and the HeatMap binding.

local fs = require("@lune/fs")
local Actions = require("../src/shared/Actions")
local HeatMap = require("../src/shared/HeatMap")
local HeatMapFeed = require("../src/shared/HeatMapFeed")
local HeatMapView = require("../src/shared/HeatMapView")
local SettingsSchema = require("../src/shared/SettingsSchema")
local expect = require("./expect")

local function point(depth: number, lateral: number, extra: { [string]: any }?): any
	local p: { [string]: any } = { depth = depth, lateral = lateral, team = "A" }
	for k, v in extra or {} do
		p[k] = v
	end
	return p
end

-- A real server payload: team A conceded 3 in one deep-left cell (2 by an outside left, 1 tip), 1 at the net, and
-- one off-grid error; the session also has an older point.
local function serverPayload(): any
	local book = HeatMapFeed.newBook(10)
	local deep = { how = "spike", role = "outside", pin = "left", shot = "cross", flight = 0.3, speed = 90 }
	for _, scope in { book.match, book.session } do
		HeatMap.add(scope.maps.A, point(55, -25, deep))
		HeatMap.add(scope.maps.A, point(56, -24, deep))
		HeatMap.add(
			scope.maps.A,
			point(54, -26, { how = "tip", role = "middle", pin = "middle", shot = "tip", readSame = true })
		)
		HeatMap.add(scope.maps.A, point(3, 1, { how = "block", blockers = 2 }))
		scope.offGrid.A.error = 1
	end
	HeatMap.add(book.session.maps.A, point(30, 10, { how = "ace" }))
	return HeatMapFeed.payload(book, "A")
end

local function clone(t: any): any
	if type(t) ~= "table" then
		return t
	end
	local out = {}
	for k, v in t do
		out[k] = clone(v)
	end
	return out
end

return function(test)
	test(
		"T-099 view: the server's payload passes sanitize unchanged (cells, totals, breakdowns, off-grid)",
		function()
			local raw = serverPayload()
			local p = HeatMapView.sanitize(raw)
			expect.truthy(p, "accepted")
			local v = p :: HeatMapView.Payload
			expect.equal(v.team, "A")
			expect.equal(v.rows, raw.rows)
			expect.equal(v.cols, raw.cols)
			expect.equal(v.match.total, 4)
			expect.equal(v.session.total, 5)
			expect.equal(#v.match.cells, #raw.match.cells)
			expect.equal(#v.session.cells, 3)
			expect.equal(v.match.offGrid.error, 1)
			for i, c in v.match.cells do
				local r = raw.match.cells[i]
				expect.equal(c.row, r.row, `cell {i} row`)
				expect.equal(c.col, r.col, `cell {i} col`)
				expect.equal(c.count, r.count, `cell {i} count`)
				for k, x in r.breakdown do
					expect.equal((c.breakdown :: any)[k], x, `cell {i} breakdown.{k}`)
				end
			end
			local top = v.match.cells[1]
			expect.equal(top.count, 3, "heaviest first")
			expect.equal(top.breakdown.hitter, "outside left")
			expect.near(top.breakdown.hitterShare :: number, 2 / 3, 1e-9)
			expect.equal(top.breakdown.readSameShare, 1)
		end
	)

	test("T-099 view: malformed payloads are refused whole", function()
		local good = serverPayload()
		local cases: { [string]: (any) -> any } = {
			["not a table"] = function(_)
				return "x"
			end,
			["team C"] = function(t)
				t.team = "C"
				return t
			end,
			["no team"] = function(t)
				t.team = nil
				return t
			end,
			["rows 0"] = function(t)
				t.rows = 0
				return t
			end,
			["rows 21"] = function(t)
				t.rows = 21
				return t
			end,
			["cols 1.5"] = function(t)
				t.cols = 1.5
				return t
			end,
			["cell NaN"] = function(t)
				t.cell = 0 / 0
				return t
			end,
			["cell 0"] = function(t)
				t.cell = 0
				return t
			end,
			["match total -1"] = function(t)
				t.match.total = -1
				return t
			end,
			["session total inf"] = function(t)
				t.session.total = math.huge
				return t
			end,
			["match cells a string"] = function(t)
				t.match.cells = "x"
				return t
			end,
			["no session"] = function(t)
				t.session = nil
				return t
			end,
		}
		for name, mutate in cases do
			expect.equal(HeatMapView.sanitize(mutate(clone(good))), nil, name)
		end
		expect.equal(HeatMapView.sanitize(nil), nil, "nil")
	end)

	test("T-099 view: bad cells and fields are dropped one by one, the rest kept", function()
		local raw = clone(serverPayload())
		local rows, cols = raw.rows, raw.cols
		local first = raw.match.cells[1]
		table.insert(raw.match.cells, { row = 0, col = 1, count = 1 }) -- off the grid
		table.insert(raw.match.cells, { row = rows + 1, col = 1, count = 1 })
		table.insert(raw.match.cells, { row = 1, col = cols + 1, count = 1 })
		table.insert(raw.match.cells, { row = 2, col = 2, count = -1 }) -- negative
		table.insert(raw.match.cells, { row = 2, col = 2, count = 0 / 0 }) -- NaN
		table.insert(raw.match.cells, { row = "1", col = 2, count = 1 }) -- wrong type
		table.insert(raw.match.cells, "junk")
		table.insert(raw.match.cells, { row = first.row, col = first.col, count = 99 }) -- a duplicate cell
		first.breakdown.hitter = 5 -- wrong type -> dropped
		first.breakdown.shot = string.rep("x", 100) -- cut
		first.breakdown.speed = "fast" -- dropped
		first.breakdown.evil = function() end -- unknown key: never copied
		raw.match.offGrid = { error = 1, bad = "x", [3] = 2 }
		local v = HeatMapView.sanitize(raw) :: HeatMapView.Payload
		expect.truthy(v, "still accepted")
		expect.equal(#v.match.cells, 2, "only the two real cells")
		local top = v.match.cells[1]
		expect.equal(top.count, 3, "the duplicate's 99 did not replace the first")
		expect.equal(top.breakdown.hitter, nil)
		expect.equal(#(top.breakdown.shot :: string), HeatMapView.MAX_STRING)
		expect.equal(top.breakdown.speed, nil)
		expect.equal((top.breakdown :: any).evil, nil)
		expect.equal(top.breakdown.flight, 0.3, "good fields kept")
		expect.equal(v.match.offGrid.error, 1)
		expect.equal(v.match.offGrid.bad, nil)
		local n = 0
		for _ in v.match.offGrid do
			n += 1
		end
		expect.equal(n, 1, "only the valid off-grid entry")
		-- more cells than the grid holds: capped at rows x cols
		local many = clone(serverPayload())
		many.match.cells = {}
		for r = 1, rows do
			for c = 1, cols do
				table.insert(many.match.cells, { row = r, col = c, count = 1 })
			end
		end
		for _ = 1, 50 do
			table.insert(many.match.cells, { row = 1, col = 1, count = 1 })
		end
		expect.equal(#(HeatMapView.sanitize(many) :: HeatMapView.Payload).match.cells, rows * cols)
	end)

	test("T-099 view: the key cycles off -> this match -> session -> off", function()
		expect.equal(HeatMapView.nextMode("off"), "match")
		expect.equal(HeatMapView.nextMode("match"), "session")
		expect.equal(HeatMapView.nextMode("session"), "off")
		local p = HeatMapView.sanitize(serverPayload()) :: HeatMapView.Payload
		expect.equal(HeatMapView.scopeOf(p, "match"), p.match)
		expect.equal(HeatMapView.scopeOf(p, "session"), p.session)
		expect.equal(HeatMapView.scopeOf(p, "off"), nil)
	end)

	test(
		"T-099 view: between rallies opens only with the setting on, the panel off and a new conceded point",
		function()
			local p = HeatMapView.sanitize(serverPayload()) :: HeatMapView.Payload -- match total 4
			local rows: { { any } } = {
				-- setting, mode, previous total, expected
				{ true, "off", 3, true }, -- a point we conceded
				{ true, "off", nil, true }, -- the first map we hear of, already with points
				{ true, "off", 4, false }, -- same total (a request's answer)
				{ true, "off", 5, false }, -- lower (cannot happen without a reset; no open)
				{ false, "off", 3, false }, -- setting off: never forced
				{ true, "match", 3, false }, -- already open
				{ true, "session", 3, false },
			}
			for i, r in rows do
				expect.equal(HeatMapView.autoOpens(r[1], r[2], r[3], p), r[4], `row {i}`)
			end
			local reset = clone(serverPayload())
			reset.match = { total = 0, cells = {}, offGrid = {} }
			local q = HeatMapView.sanitize(reset) :: HeatMapView.Payload
			expect.equal(
				HeatMapView.autoOpens(true, "off", 4, q),
				false,
				"a match start (total back to 0) opens nothing"
			)
		end
	)

	test("T-099 view: grid counts, ramp share and the one-hue colour", function()
		local p = HeatMapView.sanitize(serverPayload()) :: HeatMapView.Payload
		local g, max = HeatMapView.grid(p.match, p.rows, p.cols)
		expect.equal(#g, p.rows)
		expect.equal(#g[1], p.cols)
		expect.equal(max, 3)
		local sum = 0
		for r = 1, p.rows do
			for c = 1, p.cols do
				sum += g[r][c]
			end
		end
		expect.equal(sum, p.match.total, "grid sums to the on-floor total")
		local deepRow, deepCol = HeatMap.cellOf(HeatMap.new(10), 55, -25)
		expect.equal(g[deepRow :: number][deepCol :: number], 3, "the deep-left cell")
		expect.equal(HeatMapView.share(0, 3), 0)
		expect.equal(HeatMapView.share(3, 3), 1)
		expect.near(HeatMapView.share(1, 3), 1 / 3, 1e-9)
		expect.equal(HeatMapView.share(1, 0), 0)
		local light, dark, empty =
			{ R = 200, G = 220, B = 240 }, { R = 0, G = 40, B = 100 }, { R = 1, G = 2, B = 3 }
		local e = HeatMapView.colour(0, 3, light, dark, empty)
		expect.equal(e.R * 1e6 + e.G * 1e3 + e.B, 1002003, "empty = the empty colour")
		local d = HeatMapView.colour(3, 3, light, dark, empty)
		expect.equal(d.R * 1e6 + d.G * 1e3 + d.B, 40100, "heaviest = dark")
		local m = HeatMapView.colour(1, 2, light, dark, empty)
		expect.equal(m.R, 100)
		expect.equal(m.G, 130)
		expect.equal(m.B, 170)
	end)

	test("T-099 view: breakdown lines, top cells, where and the title", function()
		local p = HeatMapView.sanitize(serverPayload()) :: HeatMapView.Payload
		local top = p.match.cells[1]
		local lines = HeatMapView.lines(top, p.match.total, p.rows, p.cols)
		expect.equal(#lines, 4, "no miss line without audit fields")
		expect.equal(lines[1], `{HeatMapView.where(top.row, top.col, p.rows, p.cols)}: 3 of 4 points (75%)`)
		expect.truthy(string.find(lines[2], "hitter outside left (67%)", 1, true), lines[2])
		expect.truthy(string.find(lines[2], "shot cross (67%)", 1, true), lines[2])
		expect.truthy(string.find(lines[3], "flight 0.30 s, speed 90", 1, true), lines[3])
		expect.truthy(string.find(lines[4], "read cell hit 100%", 1, true), lines[4])
		local audited = table.clone(top)
		audited.breakdown = table.clone(top.breakdown)
		audited.breakdown.reachableShare = 0.25
		audited.breakdown.missReason = "late"
		expect.equal(HeatMapView.lines(audited, 4, p.rows, p.cols)[5], "reachable 25%, miss late")
		expect.equal(HeatMapView.where(1, 1, 6, 6), "row 1 col 1 (at the net, left)")
		expect.equal(HeatMapView.where(6, 6, 6, 6), "row 6 col 6 (deep, right)")
		expect.equal(HeatMapView.where(3, 3, 6, 6), "row 3 col 3 (mid, middle)")
		local tl = HeatMapView.topLines(p.match, p.rows, p.cols, 5)
		expect.equal(#tl, 2)
		expect.truthy(string.find(tl[1], "^1%. "), tl[1])
		expect.equal(
			HeatMapView.topLines({ total = 0, cells = {}, offGrid = {} }, 6, 6, 5)[1],
			"no points yet"
		)
		local title, line = HeatMapView.title(p, "match", "G")
		expect.equal(title, "Where team A gets scored on")
		expect.equal(line, "this match: 4 points (+1 not on the floor) · G: next view")
		local _, sline = HeatMapView.title(p, "session", "J")
		expect.equal(sline, "this session: 5 points (+1 not on the floor) · J: next view")
		local _, none = HeatMapView.title(nil, "match", "G")
		expect.truthy(string.find(none, "not on a team", 1, true), "no-team text")
		expect.equal(select(1, HeatMapView.title(p, "off", "G")), "")
	end)

	test("T-099 view / T-118: the heat map has no key (owner menu only) and no Controls row", function()
		for action, list in Actions.DefaultBindings do
			expect.equal(table.find(list, Enum.KeyCode.G), nil, `G is bound to {action}`)
		end
		expect.equal((Actions.DefaultBindings :: any).HeatMap, nil, "no HeatMap binding")
		expect.equal(table.find(SettingsSchema.ControlsRows, "HeatMap" :: any), nil, "no Controls row")
		expect.equal(table.find(Actions.List, "HeatMap" :: any), nil, "not an action")
		expect.equal((Actions.Labels :: any).HeatMap, nil, "no label")
		expect.equal(
			SettingsSchema.defaults().HeatMapBetweenRallies,
			false,
			"between rallies is off by default"
		)
	end)

	test(
		"T-099 view: the controller never takes the input, sends an empty request, sanitizes before use",
		function()
			local src = fs.readFile("src/client/Controllers/HeatMapController.luau")
			expect.equal(string.find(src, "SetMenuOpen", 1, true), nil, "not a menu: no input taken")
			expect.truthy(
				string.find(src, "Net.HeatMap():FireServer({})", 1, true),
				"the request carries nothing"
			)
			expect.truthy(string.find(src, "local p = HeatMapView.sanitize(raw)", 1, true), "sanitize first")
			local onPayload = string.match(src, "local function onPayload%(raw: unknown%)(.-)\nend") :: string
			expect.truthy(onPayload, "onPayload found")
			local s = string.find(onPayload, "HeatMapView.sanitize", 1, true) :: number
			local use = string.find(onPayload, "payload = p", 1, true) :: number
			expect.truthy(s and use and s < use, "stored only after sanitize")
			expect.equal(string.find(onPayload, "raw%."), nil, "raw is never indexed")
			local settings = fs.readFile("src/client/Controllers/SettingsMenuController.luau")
			expect.truthy(string.find(settings, '"HeatMapBetweenRallies")', 1, true), "Graphics toggle row")
		end
	)
end
