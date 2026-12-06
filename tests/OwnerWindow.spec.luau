--!strict
-- T-122 part 2 (GDD 2b): the tabbed owner window. The model (tabs, session memory, search, count / status lines, the
-- segmented highlight, Esc, the click toasts), the layout rules (no overlap at 3 viewports + the narrow form, every
-- control >= 32 px on screen, the window fits and a drag keeps it on screen) and the controller's wiring.
local fs = require("@lune/fs")
local Config = require("../src/shared/Config")
local OwnerMenuModel = require("../src/shared/OwnerMenuModel")
local OwnerWindowLayout = require("../src/shared/OwnerWindowLayout")
local expect = require("./expect")

type Item = OwnerWindowLayout.Item
type Rect = OwnerWindowLayout.Rect

local VIEWPORTS = {
	{ w = 1920, h = 1080, form = "wide" },
	{ w = 1366, h = 768, form = "wide" },
	{ w = 1280, h = 720, form = "wide" },
	{ w = 800, h = 600, form = "wide" },
	{ w = 640, h = 480, form = "narrow" },
	{ w = 480, h = 420, form = "narrow" },
}

local function rows(): { OwnerMenuModel.PersonRow }
	return OwnerMenuModel.people({
		{ userId = 1, name = "Peter", username = "Peter3ta", role = "Player" },
		{ userId = 2, name = "Ana", username = "ana_v", role = "Spectator" },
		{ userId = 3, name = "Bo.b", username = "bobby", role = nil },
		{ userId = 4, name = "zed", username = nil, role = "Player" },
	}, 1)
end

local function ids(list: { OwnerMenuModel.PersonRow }): string
	local out = {}
	for _, r in list do
		table.insert(out, tostring(r.userId))
	end
	return table.concat(out, ",")
end

-- The layout rules over one set of sibling items inside `bounds`: returns the violations.
local function layoutViolations(items: { Item }, bounds: Rect, scale: number): { string }
	local bad: { string } = {}
	for i, a in items do
		if not OwnerWindowLayout.inside(a.rect, bounds) then
			table.insert(bad, `{a.name} outside`)
		end
		if a.kind == "control" and a.rect.h * scale < OwnerWindowLayout.MIN_CONTROL - 1e-9 then
			table.insert(bad, `{a.name} {a.rect.h * scale} px tall`)
		end
		if a.rect.w <= 0 or a.rect.h <= 0 then
			table.insert(bad, `{a.name} empty`)
		end
		for j = i + 1, #items do
			local b = items[j]
			if OwnerWindowLayout.overlaps(a.rect, b.rect) then
				table.insert(bad, `{a.name} overlaps {b.name}`)
			end
		end
	end
	return bad
end

local function concat(a: { Item }, b: { Item }): { Item }
	local out = table.clone(a)
	for _, x in b do
		table.insert(out, x)
	end
	return out
end

return function(test)
	test("T-122 tabs: People / Match / Tools / Report, the session remembers the last one", function()
		local names = {}
		for _, t in OwnerMenuModel.TABS do
			table.insert(names, t.value)
			expect.truthy(#t.glyph >= 1, `{t.value} glyph`)
		end
		expect.equal(table.concat(names, ","), "People,Match,Tools,Report")
		local s = OwnerMenuModel.session()
		expect.equal(s.tab, "People", "first open: People")
		expect.equal(s.search, "")
		expect.equal(s.position, nil, "centred until dragged")
		expect.truthy(OwnerMenuModel.selectTab(s, "Tools"))
		expect.equal(s.tab, "Tools")
		for _, bad in { "tools", "", nil :: any, 3, "Owner" } do
			expect.equal(OwnerMenuModel.selectTab(s, bad), false, `bad tab {tostring(bad)}`)
			expect.equal(s.tab, "Tools", "a bad name changes nothing")
		end
		-- two sessions don't share state
		expect.equal(OwnerMenuModel.session().tab, "People")
	end)

	test("T-122 Esc: closes only an open window, not while typing, not under the input lock", function()
		for _, open in { false, true } do
			for _, locked in { false, true } do
				for _, typing in { false, true } do
					expect.equal(
						OwnerMenuModel.escCloses(open, locked, typing),
						open and not locked and not typing,
						`open {open} locked {locked} typing {typing}`
					)
				end
			end
		end
	end)

	test("T-122 People search: name or @username, case-insensitive, plain text, order kept", function()
		local all = rows()
		expect.equal(ids(all), "1,2,3,4", "owner first, then by name")
		local cases: { { any } } = {
			{ "", "1,2,3,4" },
			{ "   ", "1,2,3,4" },
			{ nil, "1,2,3,4" },
			{ "ana", "2" },
			{ "ANA", "2" },
			{ "  ana ", "2" },
			{ "@peter3", "1" },
			{ "peter3ta", "1" },
			{ "bobby", "3" },
			{ "b", "3" }, -- "Bo.b" and "bobby"; "ana_v" has no b
			{ ".", "3" }, -- plain text: "." is not "any character"
			{ "%", "" },
			{ "[", "" },
			{ "zed", "4" },
			{ "@", "1,2,3,4" }, -- a lone "@" is an empty query
			{ "e", "1,4" },
			{ "nobody", "" },
		}
		for _, case in cases do
			expect.equal(ids(OwnerMenuModel.filterPeople(all, case[1])), case[2], `query {tostring(case[1])}`)
		end
		-- mutation: a pattern search would let "." match every row
		local mutated = 0
		for _, r in all do
			if string.find(string.lower(r.name), ".") then
				mutated += 1
			end
		end
		expect.equal(mutated, 4, "the mutation (pattern find) would be caught by the '.' row")
	end)

	test(
		"T-122 People count line: players / spectating, '· n shown' only while the search hides rows",
		function()
			local all = rows()
			expect.equal(OwnerMenuModel.countLine(all, #all), "3 players · 1 spectating")
			expect.equal(OwnerMenuModel.countLine(all, nil), "3 players · 1 spectating")
			expect.equal(OwnerMenuModel.countLine(all, 1), "3 players · 1 spectating · 1 shown")
			expect.equal(OwnerMenuModel.countLine({ all[1] }, 1), "1 player · 0 spectating")
			expect.equal(OwnerMenuModel.countLine({}, 0), "0 players · 0 spectating")
			expect.equal(OwnerMenuModel.countLine({ all[2] }, 1), "0 players · 1 spectating")
		end
	)

	test("T-122 people rows carry the @username", function()
		local all = rows()
		expect.equal(all[1].username, "Peter3ta")
		expect.truthy(all[1].isOwner, "the owner is marked")
		expect.equal(all[4].username, nil)
	end)

	test("T-122 Match: segmented rows highlight the server's value; the status line", function()
		for _, case in
			{
				{ OwnerMenuModel.OPPONENTS, "Bots6", 5 },
				{ OwnerMenuModel.OPPONENTS, "Off", 1 },
				{ OwnerMenuModel.DRILLS, "Serve", 1 },
				{ OwnerMenuModel.DRILLS, "Off", 6 },
			}
		do
			local segs = OwnerMenuModel.segments(case[1] :: any, case[2])
			expect.equal(#segs, #(case[1] :: any))
			local active = {}
			for i, seg in segs do
				if seg.active then
					table.insert(active, i)
				end
			end
			expect.equal(table.concat(active, ","), tostring(case[3]), `{case[2]} highlighted alone`)
		end
		for _, bad in { nil :: any, "bots6", 6 } do
			for _, seg in OwnerMenuModel.segments(OwnerMenuModel.OPPONENTS, bad) do
				expect.equal(seg.active, false, `nothing highlighted for {tostring(bad)}`)
			end
		end
		local status = {
			{ "Bots6", "Off", "6 bots · no drill" },
			{ "Bots1", "Off", "1 bot · no drill" },
			{ "Bots3", "Spike", "3 bots · spike drill" },
			{ "Dummies", "Serve", "dummies · serve drill" },
			{ "Off", "Receive", "no bots · receive drill" },
			{ nil, nil, "no bots · no drill" },
			{ "junk", "junk", "no bots · no drill" },
		}
		for _, case in status do
			expect.equal(OwnerMenuModel.matchStatus(case[1], case[2]), case[3])
		end
	end)

	test(
		"T-122 toasts: sent, then done when the server's value holds, refused at the answer timeout",
		function()
			local T = Config.Roles.MenuAnswerTimeout
			expect.truthy(type(T) == "number" and T > 0, "Config.Roles.MenuAnswerTimeout")
			local frame = 1 / 60
			local p = OwnerMenuModel.pending("role", "Spectator", 10, "Ana")
			expect.equal(OwnerMenuModel.sentText("role", "Spectator", "Ana"), "Sent — Ana: Spectator")
			-- still waiting: the old value, before the timeout (-3 .. -1 frames)
			for k = 3, 1, -1 do
				local verdict = OwnerMenuModel.settle(p, "Player", 10 + T - k * frame, T)
				expect.equal(verdict, nil, `waiting at timeout - {k} frames`)
			end
			local v, text = OwnerMenuModel.settle(p, "Player", 10 + T, T)
			expect.equal(v, "refused", "at the timeout")
			expect.equal(text, "Refused — the server kept Ana: Player")
			v, text = OwnerMenuModel.settle(p, nil, 10 + T + frame, T)
			expect.equal(v, "refused")
			expect.equal(text, "Refused — the server kept Ana: Player", "a missing role reads Player")
			-- the answer arrives: done at any time, even after the timeout would have passed
			for _, at in { 10, 10 + frame, 10 + T - frame, 10 + T + 3 * frame } do
				v, text = OwnerMenuModel.settle(p, "Spectator", at, T)
				expect.equal(v, "done", `done at {at}`)
				expect.equal(text, "Done — Ana: Spectator")
			end
			-- asking for Player while the attribute is missing: done at once
			v = OwnerMenuModel.settle(OwnerMenuModel.pending("role", "Player", 0, "Bo"), nil, 0, T)
			expect.equal(v, "done", "missing = Player")
			local q = OwnerMenuModel.pending("opponents", "Bots6", 0)
			expect.equal(OwnerMenuModel.sentText("opponents", "Bots6"), "Sent — 6 bots")
			expect.equal(select(2, OwnerMenuModel.settle(q, "Bots6", 0.5, T)), "Done — 6 bots")
			expect.equal(
				select(2, OwnerMenuModel.settle(q, "Bots3", T, T)),
				"Refused — the server kept 3 bots"
			)
			local d = OwnerMenuModel.pending("drill", "Serve", 0)
			expect.equal(select(2, OwnerMenuModel.settle(d, "Serve", 0, T)), "Done — serve drill")
			expect.equal(
				select(2, OwnerMenuModel.settle(d, "Off", T, T)),
				"Refused — the server kept no drill"
			)
			for reason, words in OwnerMenuModel.REFUSE_TEXT do
				expect.equal(OwnerMenuModel.refusedText(reason), `Refused — {words}`)
			end
			-- mutation: a settle that ignores the timeout would never refuse
			expect.truthy(OwnerMenuModel.settle(p, "Player", 10 + 100 * T, T) == "refused", "late refusal")
		end
	)

	test("T-122 Tools toasts: opened / closed, the heat-map mode, refused when unavailable", function()
		expect.equal(OwnerMenuModel.toolText("Tuning", true, true), "Tuning opened")
		expect.equal(OwnerMenuModel.toolText("Tuning", true, false), "Tuning closed")
		expect.equal(OwnerMenuModel.toolText("HitboxEditor", true, true), "Hitbox editor opened")
		expect.equal(OwnerMenuModel.toolText("Replay", true, false), "Replay closed")
		expect.equal(OwnerMenuModel.toolText("HeatMap", true, "match"), "Heat map: this match")
		expect.equal(OwnerMenuModel.toolText("HeatMap", true, "session"), "Heat map: this session")
		expect.equal(OwnerMenuModel.toolText("HeatMap", true, "off"), "Heat map off")
		expect.equal(
			OwnerMenuModel.toolText("Tuning", false, nil),
			"Refused — Tuning is not available to you here"
		)
		expect.equal(OwnerMenuModel.toolText("Nope", true, true), "Refused — not a valid choice")
		for _, c in OwnerMenuModel.TOOLS do
			expect.truthy(OwnerMenuModel.TOOL_INFO[c.value], `{c.value} has a one-line description`)
		end
		expect.truthy(
			OwnerMenuModel.CAMERA_TOOLS.HitboxEditor and OwnerMenuModel.CAMERA_TOOLS.Replay,
			"camera tools"
		)
		expect.equal(OwnerMenuModel.CAMERA_TOOLS.Tuning, nil)
		expect.equal(OwnerMenuModel.CAMERA_TOOLS.HeatMap, nil)
	end)

	test(
		"T-122 layout: no overlap, inside the window, controls >= 32 px, the window fits (6 viewports)",
		function()
			for _, vp in VIEWPORTS do
				local l = OwnerWindowLayout.compute(vp.w, vp.h)
				local tag = `{vp.w}x{vp.h}`
				expect.equal(l.form, vp.form, `{tag} form`)
				expect.truthy(
					l.scale >= OwnerWindowLayout.MIN_SCALE and l.scale <= OwnerWindowLayout.MAX_SCALE,
					tag
				)
				expect.truthy(
					l.width * l.scale <= vp.w - 2 * OwnerWindowLayout.MARGIN,
					`{tag} window width {l.width * l.scale}`
				)
				expect.truthy(
					l.height * l.scale <= vp.h - 2 * OwnerWindowLayout.MARGIN,
					`{tag} window height {l.height * l.scale}`
				)
				local win = { x = 0, y = 0, w = l.width, h = l.height }
				local frameBad = layoutViolations(l.frame, win, l.scale)
				expect.equal(#frameBad, 0, `{tag} frame: {table.concat(frameBad, "; ")}`)
				for _, item in l.frame do
					expect.equal(
						OwnerWindowLayout.overlaps(item.rect, l.content),
						false,
						`{tag} {item.name} vs content`
					)
				end
				for name, items in l.tabs do
					expect.truthy(#items >= 1, `{tag} {name} has items`)
					for _, item in items do
						expect.truthy(
							OwnerWindowLayout.inside(item.rect, l.content),
							`{tag} {name}.{item.name} in content`
						)
					end
					local bad = layoutViolations(concat(l.frame, items), win, l.scale)
					expect.equal(#bad, 0, `{tag} {name}: {table.concat(bad, "; ")}`)
				end
				local row = OwnerWindowLayout.personRow(l.content.w)
				local rowBad = layoutViolations(row, {
					x = 0,
					y = 0,
					w = l.content.w - OwnerWindowLayout.SCROLLBAR,
					h = OwnerWindowLayout.ROW_HEIGHT,
				}, l.scale)
				expect.equal(#rowBad, 0, `{tag} People row: {table.concat(rowBad, "; ")}`)
				-- T-224: the court picker: 6 spot buttons + None, each wide enough for "None"; 1 2 3 on one line under the
				-- net strip, 4 5 6 on the line below, left to right
				local spots: { [number]: any } = {}
				local none, net = nil, nil
				for _, item in row do
					local k = tonumber(string.match(item.name, "^Spot(%d)$"))
					if k then
						spots[k] = item.rect
					elseif item.name == "SpotNone" then
						none = item.rect
					elseif item.name == "NetLabel" then
						net = item.rect
					end
					if k or item.name == "SpotNone" then
						expect.truthy(item.rect.w >= 48, `{tag} {item.name} {item.rect.w} px wide`)
					end
				end
				expect.truthy(none ~= nil and net ~= nil, `{tag} None + net`)
				for k = 1, OwnerWindowLayout.SPOT_BUTTONS do
					local r = spots[k]
					expect.truthy(r ~= nil, `{tag} Spot{k}`)
					local back = k > 3
					expect.equal(r.y > net.y + net.h - 1, true, `{tag} Spot{k} under the net`)
					if back then
						expect.truthy(
							r.y > spots[k - 3].y and r.x == spots[k - 3].x,
							`{tag} Spot{k} under Spot{k - 3}`
						)
					end
					if k % 3 ~= 1 then
						expect.truthy(
							r.x > spots[k - 1].x and r.y == spots[k - 1].y,
							`{tag} Spot{k} right of Spot{k - 1}`
						)
					end
				end
				-- the segmented rows: 5 bots and 6 drills in one line each, every segment >= 48 px wide
				local segs = 0
				for _, item in l.tabs.Match do
					if string.match(item.name, "^Bots%d$") or string.match(item.name, "^Drills%d$") then
						segs += 1
						expect.truthy(item.rect.w >= 48, `{tag} {item.name} {item.rect.w} px wide`)
					end
				end
				expect.equal(segs, 11, `{tag} 5 + 6 segments`)
			end
		end
	)

	test("T-122 layout mutations: the rules catch an overlap, a short control, an item outside", function()
		local l = OwnerWindowLayout.compute(1280, 720)
		local win = { x = 0, y = 0, w = l.width, h = l.height }
		local items = concat(l.frame, l.tabs.People)
		expect.equal(#layoutViolations(items, win, l.scale), 0, "clean before the mutation")
		local overlap = table.clone(items)
		local search = l.tabs.People[1]
		table.insert(overlap, { name = "Copy", kind = "label", rect = table.clone(search.rect) })
		expect.truthy(#layoutViolations(overlap, win, l.scale) > 0, "overlap caught")
		local short = table.clone(items)
		short[#short] = { name = "Short", kind = "control", rect = { x = 300, y = 400, w = 50, h = 39 } }
		expect.truthy(#layoutViolations(short, win, 0.8) > 0, "39 px at 0.8 = 31.2 px caught")
		local outside = { { name = "Out", kind = "label", rect = { x = l.width - 4, y = 0, w = 8, h = 8 } } }
		expect.truthy(#layoutViolations(outside :: any, win, 1) > 0, "outside caught")
	end)

	test("T-122 scale: by viewport height, 0.8 .. 1.25, shrunk to fit", function()
		expect.near(OwnerWindowLayout.scale(1920, 1080, "wide"), 1.2, 1e-9, "1080p")
		expect.near(OwnerWindowLayout.scale(1280, 720, "wide"), 0.8, 1e-9, "720p")
		expect.near(OwnerWindowLayout.scale(3840, 2160, "wide"), 1.25, 1e-9, "4K capped")
		expect.near(OwnerWindowLayout.scale(640, 480, "narrow"), 0.8, 1e-9, "small floors at 0.8")
		expect.equal(OwnerWindowLayout.form(719), "narrow")
		expect.equal(OwnerWindowLayout.form(720), "wide")
		-- 1.0 at 900 tall, unless the width can't take it
		expect.near(OwnerWindowLayout.scale(1600, 900, "wide"), 1, 1e-9)
		expect.near(OwnerWindowLayout.scale(500, 900, "wide"), (500 - 16) / 560, 1e-9, "width-limited")
		expect.near(OwnerWindowLayout.scale(400, 900, "wide"), 0.8, 1e-9, "width-limited, floored")
	end)

	test("T-122 drag: the window stays on screen; centred until dragged", function()
		local x, y = OwnerWindowLayout.place(nil, 400, 300, 1280, 720)
		expect.equal(x, 440)
		expect.equal(y, 210)
		local cases = {
			{ { x = 100, y = 50 }, 100, 50, "inside: kept" },
			{ { x = -40, y = -10 }, 0, 0, "past the top-left" },
			{ { x = 2000, y = 900 }, 880, 420, "past the bottom-right" },
			{ { x = 879.6, y = 419.6 }, 880, 420, "rounds to whole pixels" },
			{ { x = 881, y = 10 }, 880, 10, "one pixel past the right edge" },
		}
		for _, case in cases do
			local cx, cy = OwnerWindowLayout.place(case[1] :: any, 400, 300, 1280, 720)
			expect.equal(cx, case[2], `{case[4]} x`)
			expect.equal(cy, case[3], `{case[4]} y`)
		end
		-- a window larger than the viewport sticks to the top-left
		local bx, by = OwnerWindowLayout.place({ x = 50, y = 50 }, 700, 500, 640, 480)
		expect.equal(bx, 0)
		expect.equal(by, 0)
		-- a remembered position after the viewport shrinks is pulled back on screen
		local sx, sy = OwnerWindowLayout.place({ x = 1500, y = 700 }, 448, 346, 1280, 720)
		expect.equal(sx, 1280 - 448)
		expect.equal(sy, 720 - 346)
	end)

	test("T-122 wiring: the controller draws from the layout and the model, every click toasts", function()
		local src = fs.readFile("src/client/Controllers/OwnerMenuController.luau")
		local function has(text: string, what: string)
			expect.truthy(string.find(src, text, 1, true), what)
		end
		has("OwnerWindowLayout.compute(vp.X, vp.Y)", "rects come from the layout")
		has('make("UIScale", { Scale = l.scale }, w)', "one UIScale by viewport")
		has("OwnerMenuModel.escCloses(open, InputController:IsInputLocked(), ChatFocus.typing())", "Esc rule")
		has("OwnerMenuModel.filterPeople(all, session.search)", "the search filters the rows")
		has("OwnerMenuModel.countLine(all, #shown)", "the count line")
		has("OwnerMenuModel.matchStatus(opponents, mode)", "the status line")
		has("OwnerMenuModel.segments(OwnerMenuModel.OPPONENTS, opponents)", "bots highlight")
		has("OwnerMenuModel.segments(OwnerMenuModel.DRILLS, mode)", "drills highlight")
		has("OwnerWindowLayout.place(", "the drag clamps")
		has("session.position = { x = x, y = y }", "the position is remembered")
		has("showToast(OwnerMenuModel.toolText(name, ok, after))", "tools toast")
		has("task.delay(Config.Roles.MenuAnswerTimeout, check, key, entry)", "refused at the timeout")
		has("check(`role:{p.UserId}`, nil)", "a NetRole change settles the role click")
		-- the session's tab survives close / open: nothing but selectTab writes it
		local writes = 0
		for _ in string.gmatch(src, "session%.tab%s*=[^=]") do
			writes += 1
		end
		expect.equal(writes, 0, "only OwnerMenuModel.selectTab changes the tab")
		-- no key opens the window: the only KeyCode the controller reads is Escape
		for key in string.gmatch(src, "Enum%.KeyCode%.(%w+)") do
			expect.equal(key, "Escape", "no key opens the window")
		end
		-- every click handler answers with a toast
		for _, fnName in { "sendRole", "sendLock", "sendPractice", "sendMark", "useTool" } do
			local from = string.find(src, `local function {fnName}(`, 1, true)
			expect.truthy(from, `{fnName} exists`)
			local body = string.sub(src, from :: number)
			body = string.sub(body, 1, string.find(body, "\nend\n", 1, true) :: number)
			local returnsFalse = select(2, string.gsub(body, "return false", ""))
			local toasts = select(2, string.gsub(body, "showToast%(", ""))
			expect.truthy(
				toasts >= returnsFalse,
				`{fnName}: every refusal toasts ({toasts} / {returnsFalse})`
			)
			expect.truthy(
				string.find(body, "showToast(", 1, true) or string.find(body, "track(", 1, true),
				`{fnName} answers`
			)
		end
	end)
end
