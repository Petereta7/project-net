--!strict
-- OwnerMenuModel (T-118 part A, GDD 2b): the pure side of the owner menu and the spectator client. The server decides
-- who the owner is (OwnerService sets Workspace.NetOwnerUserId) and every player's role (Player attribute NetRole); the
-- client only reads those attributes and sends requests, which the server checks again (owner_only / spectator).
--
-- Contract (TASKS T-118, shared with parts B and C):
--   Workspace attribute NetOwnerUserId: number.
--   Player attribute NetRole: "Player" | "Spectator" (missing / anything else = "Player").
--   RemoteEvent OwnerCommand (client -> server): { kind = "role", userId = number, role = "Player" | "Spectator" }.
--   T-120 part A, the Bug! button: { kind = "mark", note = string? } (server -> owner: { kind = "marked", recorded }).
--   T-224 spot lock (People row's court picker, replaces T-132's role lock): { kind = "spotlock", userId = number, spot
--     = 1..6 | "none" }; Player attribute NetSpotLock = the locked spot (nil = none), server-set (RoleRules / RoleService).

local RoleRules = require("./RoleRules")

local OwnerMenuModel = {}

export type Role = "Player" | "Spectator"

export type Choice = { value: string, label: string }

-- `username` (T-122): the Roblox account name, shown as "@username" and searched; nil = the display name only.
-- `lock` (T-224): the raw NetSpotLock attribute.
export type PersonIn = { userId: number, name: string, username: string?, role: unknown, lock: unknown? }

-- T-224: a spot lock as the picker's text "1" .. "6", or "none" (no lock: AutoPositions fills the player in like anyone
-- else).
export type Lock = string

export type PersonRow = {
	userId: number,
	name: string,
	username: string?,
	role: Role,
	isOwner: boolean,
	-- the text on the row's switch: the role it has now
	label: string,
	-- the role a click asks for
	next: Role,
	-- T-224: the server's spot lock ("1" .. "6"; "none" when unlocked or an unknown value)
	lock: Lock,
}

export type RoleCommand = { kind: "role", userId: number, role: Role }

export type MarkCommand = { kind: "mark", note: string? }

-- T-224: the wire form RoleRules.parseCommand takes (spot 1..6, "none" = unlock).
export type LockCommand = { kind: "spotlock", userId: number, spot: number | "none" }

-- T-120 part A: the longest Bug! note the server takes (RoleRules.MARK_NOTE_MAX), in UTF-8 characters.
OwnerMenuModel.MARK_NOTE_MAX = 80
OwnerMenuModel.MARK_TOAST = "Marked — the next report starts here"
OwnerMenuModel.MARK_NOT_RECORDED = "Not marked — this match isn't being recorded"
-- R-120: a press inside the client cooldown (nothing sent), or the server's `rate_limited` refusal.
OwnerMenuModel.MARK_TOO_SOON = "Not marked — too soon after the last mark"

OwnerMenuModel.OWNER_ATTRIBUTE = "NetOwnerUserId"
OwnerMenuModel.ROLE_ATTRIBUTE = "NetRole"
OwnerMenuModel.LOCK_ATTRIBUTE = RoleRules.LOCK_ATTRIBUTE -- T-224: "NetSpotLock"
OwnerMenuModel.COMMAND_REMOTE = "OwnerCommand"

OwnerMenuModel.SPECTATOR_BANNER = "SPECTATING — WASD / Q / E, hold right mouse to look"

-- Bots and drills: the server's values (PracticeMath.Opponents / Mode), the menu sends the explicit choice.
OwnerMenuModel.OPPONENTS = table.freeze({
	{ value = "Off", label = "Off" },
	{ value = "Dummies", label = "Dummies" },
	{ value = "Bots1", label = "1 bot" },
	{ value = "Bots3", label = "3 bots" },
	{ value = "Bots6", label = "6 bots" },
} :: { Choice })

OwnerMenuModel.DRILLS = table.freeze({
	{ value = "Serve", label = "Serve" },
	{ value = "Receive", label = "Receive" },
	{ value = "Set", label = "Set" },
	{ value = "Spike", label = "Spike" },
	{ value = "Block", label = "Block" },
	{ value = "Off", label = "Off" },
} :: { Choice })

-- T-224: the People row's court picker, drawn like the human's sketch: 1 2 3 on the top row (the front row, at the net),
-- 4 5 6 on the bottom row (the back row), left to right as the team faces the net; then "None" (the server's "none").
OwnerMenuModel.SPOTS = table.freeze({
	{ value = "1", label = "1" },
	{ value = "2", label = "2" },
	{ value = "3", label = "3" },
	{ value = "4", label = "4" },
	{ value = "5", label = "5" },
	{ value = "6", label = "6" },
	{ value = "none", label = "None" },
} :: { Choice })

-- The words a toast uses for a spot (picker numbering; the real position is RoleRules.SPOT_TO_REAL).
OwnerMenuModel.SPOT_WORDS = table.freeze({
	"front-left",
	"front-middle",
	"front-right",
	"back-left",
	"back-middle",
	"back-right",
} :: { string })

-- Spot 6's tooltip: it is the real position 1, the serving spot.
OwnerMenuModel.SPOT6_TIP =
	"Spot 6 serves every time your team serves; a player locked on any other spot never serves"

-- The picker spot's real rotation position (Config.Match.Spots), from the one map RoleRules keeps.
function OwnerMenuModel.realSpot(lock: Lock): number?
	local k = tonumber(lock)
	return if k then RoleRules.SPOT_TO_REAL[k] else nil
end

OwnerMenuModel.TOOLS = table.freeze({
	{ value = "Tuning", label = "Tuning" },
	{ value = "HitboxEditor", label = "Hitbox editor" },
	{ value = "BallPhysics", label = "Ball physics" }, -- T-135
	{ value = "HeatMap", label = "Heat map" },
	{ value = "Replay", label = "Replay" },
} :: { Choice })

-- The keys T-118 took away from everyone (GDD 2b): no action may be bound to one by default.
OwnerMenuModel.REMOVED_KEYS = table.freeze({
	"P",
	"J",
	"G",
	"H",
	"Four",
	"Five",
	"Six",
	"Seven",
	"Eight",
	"Nine",
	"Zero",
} :: { string })

function OwnerMenuModel.role(raw: unknown): Role
	local role: Role = if raw == "Spectator" then "Spectator" else "Player"
	return role
end

-- T-224: a NetSpotLock attribute value as a Lock; nil or anything that isn't an integer 1..6 reads "none".
function OwnerMenuModel.lockOf(raw: unknown): Lock
	if RoleRules.isSpot(raw) then
		return tostring(raw)
	end
	return "none"
end

function OwnerMenuModel.otherRole(role: Role): Role
	local other: Role = if role == "Spectator" then "Player" else "Spectator"
	return other
end

-- Does this client show the owner button? Only when the server's owner attribute is exactly this user id.
function OwnerMenuModel.isOwner(localUserId: number, ownerAttribute: unknown): boolean
	return type(ownerAttribute) == "number" and ownerAttribute == localUserId
end

function OwnerMenuModel.isChoice(list: { Choice }, value: unknown): boolean
	for _, c in list do
		if c.value == value then
			return true
		end
	end
	return false
end

-- The People section: the owner first, then by name (case-insensitive, then user id so the order is stable).
function OwnerMenuModel.people(list: { PersonIn }, ownerAttribute: unknown): { PersonRow }
	local rows: { PersonRow } = {}
	for _, p in list do
		local role: Role = OwnerMenuModel.role(p.role)
		local row: PersonRow = {
			userId = p.userId,
			name = p.name,
			username = p.username,
			role = role,
			isOwner = OwnerMenuModel.isOwner(p.userId, ownerAttribute),
			label = role,
			next = OwnerMenuModel.otherRole(role),
			lock = OwnerMenuModel.lockOf(p.lock),
		}
		table.insert(rows, row)
	end
	table.sort(rows, function(a: PersonRow, b: PersonRow): boolean
		if a.isOwner ~= b.isOwner then
			return a.isOwner
		end
		local an, bn = string.lower(a.name), string.lower(b.name)
		if an ~= bn then
			return an < bn
		end
		return a.userId < b.userId
	end)
	return rows
end

-- The OwnerCommand payload for one People switch (nil for a bad user id / role: nothing is sent).
function OwnerMenuModel.roleCommand(userId: unknown, role: unknown): RoleCommand?
	if type(userId) ~= "number" or userId ~= userId or userId % 1 ~= 0 then
		return nil
	end
	if role ~= "Player" and role ~= "Spectator" then
		return nil
	end
	return { kind = "role", userId = userId, role = role :: Role }
end

-- T-224: the OwnerCommand payload for one court-picker button (nil for a bad user id / spot: nothing is sent).
function OwnerMenuModel.lockCommand(userId: unknown, lock: unknown): LockCommand?
	if type(userId) ~= "number" or userId ~= userId or userId % 1 ~= 0 then
		return nil
	end
	if not OwnerMenuModel.isChoice(OwnerMenuModel.SPOTS, lock) then
		return nil
	end
	local spot: number | "none" = if lock == "none" then "none" else tonumber(lock) :: number
	return { kind = "spotlock", userId = userId, spot = spot }
end

-- T-224: one player per spot. The row (other than `userId`'s) already locked on `lock`, or nil ("none" is never taken).
-- The client refuses at once with a toast; the server checks again (RoleService, `spot_taken`).
function OwnerMenuModel.spotHolder(rows: { PersonRow }, userId: number, lock: Lock): PersonRow?
	if lock == "none" then
		return nil
	end
	for _, row in rows do
		if row.userId ~= userId and row.lock == lock then
			return row
		end
	end
	return nil
end

-- The toast for a refused spot: "Refused — spot 2 (front-middle) is Bo's".
function OwnerMenuModel.spotTakenText(lock: Lock, holder: string): string
	local k = tonumber(lock)
	local word = if k then OwnerMenuModel.SPOT_WORDS[k] else nil
	return `Refused — spot {lock}{if word then ` ({word})` else ""} is {holder}'s`
end

-- T-120 part A: the Bug! button's payload from the note box's text. Control characters become spaces, the ends are
-- trimmed, and the note is cut to MARK_NOTE_MAX characters (invalid UTF-8 is dropped), so whatever the owner typed the
-- server accepts it. An empty note is sent as no note.
function OwnerMenuModel.markCommand(text: unknown): MarkCommand
	if type(text) ~= "string" or utf8.len(text) == nil then
		return { kind = "mark", note = nil }
	end
	local note = text:gsub("%c", " "):match("^%s*(.-)%s*$") :: string
	if utf8.len(note) :: number > OwnerMenuModel.MARK_NOTE_MAX then
		local cut = utf8.offset(note, OwnerMenuModel.MARK_NOTE_MAX + 1) :: number
		note = note:sub(1, cut - 1):match("^(.-)%s*$") :: string
	end
	return { kind = "mark", note = if note == "" then nil else note }
end

-- T-120 part A: may the button send again (one mark per `interval` s, the server's Roles.MarkInterval)?
function OwnerMenuModel.markReady(last: number?, now: number, interval: number): boolean
	return last == nil or now - last >= interval
end

-- T-120 part A: the toast for the server's reply to a mark, nil for anything that isn't { kind = "marked", recorded,
-- reason? }. R-120: `reason = "rate_limited"` (only with recorded = false) = the server refused it as too close to the
-- last one; any other reason is a bad reply. The second value says whether the note box keeps its text so the owner
-- can press again (true only for a refusal: nothing was marked).
function OwnerMenuModel.markReplyText(reply: unknown): (string?, boolean)
	if type(reply) ~= "table" then
		return nil, false
	end
	local r = reply :: { [any]: unknown }
	if r.kind ~= "marked" or type(r.recorded) ~= "boolean" then
		return nil, false
	end
	if r.reason ~= nil then
		if r.reason ~= "rate_limited" or r.recorded then
			return nil, false
		end
		return OwnerMenuModel.MARK_TOO_SOON, true
	end
	return if r.recorded then OwnerMenuModel.MARK_TOAST else OwnerMenuModel.MARK_NOT_RECORDED, false
end

-- T-122 part 2 (GDD 2b): the tabbed owner window -------------------------------------------------------------------------
-- The window's state for the session (last tab, search text, dragged position), the People search and count line, the
-- Match status line, the segmented rows' highlight, Esc, and the toast every click answers with. The layout rectangles
-- are in shared/OwnerWindowLayout.

export type Tab = "People" | "Match" | "Tools" | "Report"

export type TabInfo = { value: Tab, label: string, glyph: string }

-- The sidebar / tab row, top to bottom. The glyphs are plain text characters (no imported icons).
OwnerMenuModel.TABS = table.freeze({
	{ value = "People", label = "People", glyph = "@" },
	{ value = "Match", label = "Match", glyph = ">" },
	{ value = "Tools", label = "Tools", glyph = "+" },
	{ value = "Report", label = "Report", glyph = "!" },
} :: { TabInfo })

OwnerMenuModel.DEFAULT_TAB = "People" :: Tab
OwnerMenuModel.TITLE = "Owner"

-- One line under each Tools tile.
OwnerMenuModel.TOOL_INFO = table.freeze({
	Tuning = "Live gameplay numbers",
	HitboxEditor = "Edit hitboxes in place (takes the camera)",
	BallPhysics = "Watch a spike / set / receive and shape its flight (takes the camera)",
	HeatMap = "Where balls landed: off / match / session",
	Replay = "Watch a recorded round (takes the camera)",
} :: { [string]: string })

-- The tools that take the camera and the mouse: the window closes when one opens.
OwnerMenuModel.CAMERA_TOOLS =
	table.freeze({ HitboxEditor = true, BallPhysics = true, Replay = true } :: { [string]: boolean })

export type Point = { x: number, y: number }

export type Session = {
	tab: Tab,
	search: string,
	-- the window's top-left in screen pixels after a drag; nil = centred
	position: Point?,
}

function OwnerMenuModel.session(): Session
	local tab: Tab = "People" -- DEFAULT_TAB
	local s: Session = { tab = tab, search = "", position = nil }
	return s
end

function OwnerMenuModel.isTab(value: unknown): boolean
	for _, t in OwnerMenuModel.TABS do
		if t.value == value then
			return true
		end
	end
	return false
end

-- Switch the session's tab. A bad name changes nothing (false).
function OwnerMenuModel.selectTab(session: Session, tab: unknown): boolean
	if not OwnerMenuModel.isTab(tab) then
		return false
	end
	session.tab = tab :: Tab
	return true
end

-- Esc closes the open window, unless the test input lock is on or the player is typing (ChatFocus).
function OwnerMenuModel.escCloses(isOpen: boolean, inputLocked: boolean, typing: boolean): boolean
	return isOpen and not inputLocked and not typing
end

-- The People search: case-insensitive, plain text (no patterns), on the display name or the @username; a leading "@"
-- and the ends' spaces are ignored. An empty query keeps every row. The order is kept.
function OwnerMenuModel.filterPeople(rows: { PersonRow }, query: unknown): { PersonRow }
	local q = if type(query) == "string" then string.lower(query) else ""
	q = (q:match("^%s*@?(.-)%s*$") :: string?) or ""
	local out: { PersonRow } = {}
	for _, row in rows do
		local username = row.username
		if
			q == ""
			or string.find(string.lower(row.name), q, 1, true) ~= nil
			or (username ~= nil and string.find(string.lower(username), q, 1, true) ~= nil)
		then
			table.insert(out, row)
		end
	end
	return out
end

local function plural(n: number, one: string, many: string): string
	return `{n} {if n == 1 then one else many}`
end

-- "3 players · 1 spectating" over everyone in the server; "· 2 shown" while the search hides some rows.
function OwnerMenuModel.countLine(all: { PersonRow }, shown: number?): string
	local players, spectators = 0, 0
	for _, row in all do
		if row.role == "Spectator" then
			spectators += 1
		else
			players += 1
		end
	end
	local line = `{plural(players, "player", "players")} · {spectators} spectating`
	if shown ~= nil and shown ~= #all then
		line ..= ` · {shown} shown`
	end
	return line
end

export type Segment = { value: string, label: string, active: boolean }

-- A segmented row: every choice, the server's current value highlighted (at most one).
function OwnerMenuModel.segments(list: { Choice }, current: unknown): { Segment }
	local out: { Segment } = {}
	for _, c in list do
		table.insert(out, { value = c.value, label = c.label, active = c.value == current })
	end
	return out
end

local OPPONENT_TEXT: { [string]: string } =
	{ Off = "no bots", Dummies = "dummies", Bots1 = "1 bot", Bots3 = "3 bots", Bots6 = "6 bots" }

local function drillText(mode: unknown): string
	if mode == "Off" or not OwnerMenuModel.isChoice(OwnerMenuModel.DRILLS, mode) then
		return "no drill"
	end
	return `{string.lower(mode :: string)} drill`
end

local function opponentText(value: unknown): string
	return OPPONENT_TEXT[if type(value) == "string" then value else "Off"] or OPPONENT_TEXT.Off
end

-- The Match tab's status line from the server's attributes: "6 bots · no drill", "dummies · serve drill".
function OwnerMenuModel.matchStatus(opponents: unknown, drill: unknown): string
	return `{opponentText(opponents)} · {drillText(drill)}`
end

export type ActionKind = "role" | "spotlock" | "opponents" | "drill"

-- What a click sets, in words: "Ana: Spectator", "Ana: spot 1 (front-left)", "Ana: no spot lock", "6 bots", "serve drill".
function OwnerMenuModel.choiceText(kind: ActionKind, value: unknown, name: string?): string
	if kind == "role" then
		return `{name or "?"}: {OwnerMenuModel.role(value)}`
	elseif kind == "spotlock" then
		local lock = OwnerMenuModel.lockOf(tonumber(value) or value)
		return if lock == "none"
			then `{name or "?"}: no spot lock`
			else `{name or "?"}: spot {lock} ({OwnerMenuModel.SPOT_WORDS[tonumber(lock) :: number]})`
	elseif kind == "opponents" then
		return opponentText(value)
	end
	return drillText(value)
end

-- Every click answers with a toast (no silent clicks):
--   sent     the request left; done / refused follow from what the server's attribute does
--   done     the server's attribute now holds the value asked for
--   refused  refused on this client (a reason), or the server kept another value past the answer timeout
-- A click on the value already set is still sent (as before T-122) and settles at once: "done".
export type Pending = { kind: ActionKind, want: string, name: string?, sentAt: number }

OwnerMenuModel.REFUSE_TEXT = table.freeze({
	not_owner = "you're not the owner",
	no_remote = "the server isn't ready",
	bad_choice = "not a valid choice",
	no_player = "that player left",
	unavailable = "not available to you here",
} :: { [string]: string })

function OwnerMenuModel.sentText(kind: ActionKind, value: unknown, name: string?): string
	return `Sent — {OwnerMenuModel.choiceText(kind, value, name)}`
end

function OwnerMenuModel.doneText(kind: ActionKind, value: unknown, name: string?): string
	return `Done — {OwnerMenuModel.choiceText(kind, value, name)}`
end

function OwnerMenuModel.refusedText(reason: string): string
	return `Refused — {OwnerMenuModel.REFUSE_TEXT[reason] or reason}`
end

-- The server kept another value: "Refused — the server kept 3 bots".
function OwnerMenuModel.keptText(kind: ActionKind, observed: unknown, name: string?): string
	return `Refused — the server kept {OwnerMenuModel.choiceText(kind, observed, name)}`
end

function OwnerMenuModel.pending(kind: ActionKind, want: string, now: number, name: string?): Pending
	return { kind = kind, want = want, name = name, sentAt = now }
end

-- Settle a sent click against the server's value now: ("done", text) once it holds the value asked for, ("refused",
-- text) once `timeout` real seconds passed without it, nil while still waiting. A role's missing attribute reads Player;
-- a spot lock's missing attribute reads "none" (T-224; the attribute is a number, the Lock its text).
function OwnerMenuModel.settle(
	p: Pending,
	observed: unknown,
	now: number,
	timeout: number
): (string?, string?)
	local value: unknown = if p.kind == "role"
		then OwnerMenuModel.role(observed)
		elseif p.kind == "spotlock" then OwnerMenuModel.lockOf(observed)
		else observed
	if value == p.want then
		return "done", OwnerMenuModel.doneText(p.kind, p.want, p.name)
	end
	if now - p.sentAt >= timeout then
		return "refused", OwnerMenuModel.keptText(p.kind, value, p.name)
	end
	return nil, nil
end

-- A Tools tile's toast after its handler ran: ok = the tool answered; after = open (boolean) or the heat-map mode.
function OwnerMenuModel.toolText(name: unknown, ok: boolean, after: unknown): string
	local label: string? = nil
	for _, c in OwnerMenuModel.TOOLS do
		if c.value == name then
			label = c.label
		end
	end
	if not label then
		return OwnerMenuModel.refusedText("bad_choice")
	end
	if not ok then
		return `Refused — {label} is {OwnerMenuModel.REFUSE_TEXT.unavailable}`
	end
	if name == "HeatMap" then
		if after == "match" then
			return "Heat map: this match"
		elseif after == "session" then
			return "Heat map: this session"
		end
		return "Heat map off"
	end
	return `{label} {if after then "opened" else "closed"}`
end

table.freeze(OwnerMenuModel)

return OwnerMenuModel
