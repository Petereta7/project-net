--!strict
-- OwnerWindowLayout (T-122 part 2, GDD 2b): the owner window's rectangles, pure, so the layout rules are table-tested
-- (tests/OwnerWindow.spec): nothing overlaps, everything stays inside the window, every control is >= 32 px tall on
-- screen, the window fits the viewport, and a drag keeps it on screen.
--
-- Units: unscaled pixels relative to the window's top-left. On screen the window is drawn at `scale` (one UIScale on
-- the window), so a rect's screen size is size x scale. Spacing follows an 8 px grid.
--
-- Two forms:
--   wide   (viewport >= NARROW_BELOW px wide): a 128 px sidebar on the left with the 4 tabs, the content on the right
--   narrow (a small window): the 4 tabs as a row under the title bar, the content below

local OwnerWindowLayout = {}

export type Rect = { x: number, y: number, w: number, h: number }

-- kind "control" = something the player clicks or types into (>= MIN_CONTROL px tall on screen); "label" = text only;
-- "area" = a scrolling list (its rows come from personRow).
export type Item = { name: string, kind: "control" | "label" | "area", rect: Rect }

export type Form = "wide" | "narrow"

export type Layout = {
	form: Form,
	scale: number,
	width: number,
	height: number,
	-- the window's rects shared by every tab: title, close, the 4 tab buttons
	frame: { Item },
	-- the content area all tabs draw into
	content: Rect,
	-- each tab's items (rects relative to the window)
	tabs: { [string]: { Item } },
}

OwnerWindowLayout.GRID = 8
OwnerWindowLayout.TITLE_HEIGHT = 40
OwnerWindowLayout.CONTROL_HEIGHT = 40
OwnerWindowLayout.LABEL_HEIGHT = 20
OwnerWindowLayout.MIN_CONTROL = 32 -- px on screen (T-122 rule)
OwnerWindowLayout.MIN_SCALE = 0.8 -- 40 x 0.8 = 32
OwnerWindowLayout.MAX_SCALE = 1.25
OwnerWindowLayout.REFERENCE_HEIGHT = 900 -- scale 1 at a 900 px tall viewport
OwnerWindowLayout.NARROW_BELOW = 720 -- px viewport width
OwnerWindowLayout.MARGIN = 8 -- px kept free around the window on screen
OwnerWindowLayout.SIDEBAR_WIDTH = 128
-- one People row: name + Player / Spectator (48), then T-224's court picker: the "net" strip (16) over two rows of
-- spot buttons (40 + 4 + 40) and 8 px below
OwnerWindowLayout.ROW_HEIGHT = 156
OwnerWindowLayout.SPOT_BUTTONS = 6 -- T-224: 1 2 3 (front row) over 4 5 6 (back row) (OwnerMenuModel.SPOTS)
OwnerWindowLayout.LOCK_LABEL_WIDTH = 72 -- the "Spot lock" label and the None button, left of the court
OwnerWindowLayout.COURT_MAX_WIDTH = 216 -- the court picker's widest (3 buttons of ~69 px); narrower windows shrink it
OwnerWindowLayout.NET_HEIGHT = 16 -- the "net" strip over the court's top row
OwnerWindowLayout.TOOL_TILES = 5 -- the Tools tab's tiles (OwnerMenuModel.TOOLS; T-135 added Ball physics)
OwnerWindowLayout.TOGGLE_WIDTH = 96 -- one half of a People row's Player / Spectator toggle
OwnerWindowLayout.SCROLLBAR = 6

local SIZES: { [Form]: { w: number, h: number } } = {
	wide = { w = 560, h = 432 },
	narrow = { w = 376, h = 480 },
}

local function rect(x: number, y: number, w: number, h: number): Rect
	return { x = x, y = y, w = w, h = h }
end

-- n equal cells across [x, x + w) with `gap` between them (whole pixels; the last cell takes the remainder).
function OwnerWindowLayout.row(x: number, y: number, w: number, h: number, n: number, gap: number): { Rect }
	local cell = math.floor((w - gap * (n - 1)) / n)
	local out: { Rect } = {}
	for i = 1, n do
		local cx = x + (i - 1) * (cell + gap)
		local cw = if i == n then x + w - cx else cell
		table.insert(out, rect(cx, y, cw, h))
	end
	return out
end

function OwnerWindowLayout.form(viewportW: number): Form
	if viewportW < OwnerWindowLayout.NARROW_BELOW then
		return "narrow"
	end
	return "wide"
end

-- The window's scale on this viewport: by height (REFERENCE_HEIGHT = 1), shrunk to fit with MARGIN, never under
-- MIN_SCALE (so a control is never under MIN_CONTROL px) nor over MAX_SCALE.
function OwnerWindowLayout.scale(viewportW: number, viewportH: number, form: Form): number
	local size = SIZES[form]
	local m = OwnerWindowLayout.MARGIN * 2
	local s = viewportH / OwnerWindowLayout.REFERENCE_HEIGHT
	s = math.min(s, (viewportW - m) / size.w, (viewportH - m) / size.h)
	return math.clamp(s, OwnerWindowLayout.MIN_SCALE, OwnerWindowLayout.MAX_SCALE)
end

local function contentItems(tab: string, c: Rect): { Item }
	local G = OwnerWindowLayout.GRID
	local CH = OwnerWindowLayout.CONTROL_HEIGHT
	local LH = OwnerWindowLayout.LABEL_HEIGHT
	local items: { Item } = {}
	local function add(name: string, kind: "control" | "label" | "area", r: Rect)
		table.insert(items, { name = name, kind = kind, rect = r })
	end
	if tab == "People" then
		add("Search", "control", rect(c.x, c.y, c.w, CH))
		add("Count", "label", rect(c.x, c.y + CH + G, c.w, LH))
		local top = c.y + CH + G + LH + G
		add("List", "area", rect(c.x, top, c.w, c.y + c.h - top))
	elseif tab == "Match" then
		local y = c.y
		add("BotsLabel", "label", rect(c.x, y, c.w, LH))
		y += LH + G
		for i, r in OwnerWindowLayout.row(c.x, y, c.w, CH, 5, 4) do
			add(`Bots{i}`, "control", r)
		end
		y += CH + G
		add("DrillsLabel", "label", rect(c.x, y, c.w, LH))
		y += LH + G
		for i, r in OwnerWindowLayout.row(c.x, y, c.w, CH, 6, 4) do
			add(`Drills{i}`, "control", r)
		end
		y += CH + 2 * G
		add("Status", "label", rect(c.x, y, c.w, LH))
	elseif tab == "Tools" then
		local tileH = 96
		local cells = OwnerWindowLayout.row(c.x, c.y, c.w, tileH, 2, G)
		for i = 1, OwnerWindowLayout.TOOL_TILES do
			local col = cells[((i - 1) % 2) + 1]
			local rowIndex = math.floor((i - 1) / 2)
			add(`Tool{i}`, "control", rect(col.x, c.y + rowIndex * (tileH + G), col.w, tileH))
		end
	elseif tab == "Report" then
		local y = c.y
		add("NoteLabel", "label", rect(c.x, y, c.w, LH))
		y += LH + G
		add("Note", "control", rect(c.x, y, c.w, CH))
		y += CH + G
		add("Bug", "control", rect(c.x, y, 120, CH))
		y += CH + G
		add("LastMark", "label", rect(c.x, y, c.w, 2 * LH))
	end
	return items
end

function OwnerWindowLayout.compute(viewportW: number, viewportH: number): Layout
	local G = OwnerWindowLayout.GRID
	local TH = OwnerWindowLayout.TITLE_HEIGHT
	local CH = OwnerWindowLayout.CONTROL_HEIGHT
	local form: Form = OwnerWindowLayout.form(viewportW) :: Form
	local size = SIZES[form]
	local w, h = size.w, size.h
	local frame: { Item } = {
		{ name = "Title", kind = "label", rect = rect(12, 0, w - 12 - TH - G, TH) },
		{ name = "Close", kind = "control", rect = rect(w - TH, 0, TH, TH) },
	}
	local tabNames = { "People", "Match", "Tools", "Report" }
	local content: Rect
	if form == "wide" then
		local sw = OwnerWindowLayout.SIDEBAR_WIDTH
		for i, name in tabNames do
			table.insert(
				frame,
				{ name = `Tab{name}`, kind = "control", rect = rect(G, TH + G + (i - 1) * (CH + G), sw, CH) }
			)
		end
		local cx = G + sw + G
		content = rect(cx, TH + G, w - cx - G, h - TH - 2 * G)
	else
		for i, r in OwnerWindowLayout.row(G, TH + G, w - 2 * G, CH, 4, G) do
			table.insert(frame, { name = `Tab{tabNames[i]}`, kind = "control", rect = r })
		end
		local top = TH + G + CH + G
		content = rect(G, top, w - 2 * G, h - top - G)
	end
	local tabs: { [string]: { Item } } = {}
	for _, name in tabNames do
		tabs[name] = contentItems(name, content)
	end
	return {
		form = form,
		scale = OwnerWindowLayout.scale(viewportW, viewportH, form),
		width = w,
		height = h,
		frame = frame,
		content = content,
		tabs = tabs,
	}
end

-- One People row's items, relative to the row (width = the list's width): name, @username, the two toggle halves, and
-- (T-224) the court picker under them: on the left the "Spot lock" label (SpotLabel), the "6 serves" hint (SpotHint)
-- and the None button (SpotNone); on the right the "net" strip (NetLabel) over Spot1 Spot2 Spot3 (front row) and Spot4
-- Spot5 Spot6 (back row).
function OwnerWindowLayout.personRow(listW: number): { Item }
	local CH = OwnerWindowLayout.CONTROL_HEIGHT
	local tw = OwnerWindowLayout.TOGGLE_WIDTH
	local right = listW - OwnerWindowLayout.SCROLLBAR - 6
	local textW = right - 2 * tw - OwnerWindowLayout.GRID - 8
	local top = (48 - CH) / 2 -- the first line's controls, centred in its 48 px
	local items: { Item } = {
		{ name = "Name", kind = "label", rect = rect(8, 4, textW, 22) },
		{ name = "Username", kind = "label", rect = rect(8, 26, textW, 18) },
		{ name = "Player", kind = "control", rect = rect(right - 2 * tw, top, tw, CH) },
		{ name = "Spectator", kind = "control", rect = rect(right - tw, top, tw, CH) },
	}
	local lw = OwnerWindowLayout.LOCK_LABEL_WIDTH
	local netH = OwnerWindowLayout.NET_HEIGHT
	local frontTop = 48 + netH
	local backTop = frontTop + CH + 4
	local cx = 8 + lw
	local cw = math.min(right - cx, OwnerWindowLayout.COURT_MAX_WIDTH)
	table.insert(items, { name = "SpotHint", kind = "label", rect = rect(8, 48, lw - 8, netH) })
	table.insert(items, { name = "NetLabel", kind = "label", rect = rect(cx, 48, cw, netH) })
	table.insert(items, {
		name = "SpotLabel",
		kind = "label",
		rect = rect(8, frontTop + (CH - 18) / 2, lw - 8, 18),
	})
	table.insert(items, { name = "SpotNone", kind = "control", rect = rect(8, backTop, lw - 8, CH) })
	for row, y in { frontTop, backTop } do
		for i, r in OwnerWindowLayout.row(cx, y, cw, CH, 3, 4) do
			table.insert(items, { name = `Spot{(row - 1) * 3 + i}`, kind = "control", rect = r })
		end
	end
	return items
end

-- The window's on-screen top-left: the dragged position (or centred when nil), kept so the whole window stays on the
-- viewport (a window larger than the viewport sticks to the top-left).
function OwnerWindowLayout.place(
	position: { x: number, y: number }?,
	windowW: number,
	windowH: number,
	viewportW: number,
	viewportH: number
): (number, number)
	local x = if position then position.x else (viewportW - windowW) / 2
	local y = if position then position.y else (viewportH - windowH) / 2
	x = math.max(0, math.min(x, viewportW - windowW))
	y = math.max(0, math.min(y, viewportH - windowH))
	return math.floor(x + 0.5), math.floor(y + 0.5)
end

function OwnerWindowLayout.overlaps(a: Rect, b: Rect): boolean
	return a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h
end

function OwnerWindowLayout.inside(inner: Rect, outer: Rect): boolean
	return inner.x >= outer.x
		and inner.y >= outer.y
		and inner.x + inner.w <= outer.x + outer.w
		and inner.y + inner.h <= outer.y + outer.h
end

table.freeze(OwnerWindowLayout)

return OwnerWindowLayout
