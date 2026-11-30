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

local OwnerMenuModel = {}

export type Role = "Player" | "Spectator"

export type Choice = { value: string, label: string }

export type PersonIn = { userId: number, name: string, role: unknown }

export type PersonRow = {
	userId: number,
	name: string,
	role: Role,
	isOwner: boolean,
	-- the text on the row's switch: the role it has now
	label: string,
	-- the role a click asks for
	next: Role,
}

export type RoleCommand = { kind: "role", userId: number, role: Role }

export type MarkCommand = { kind: "mark", note: string? }

-- T-120 part A: the longest Bug! note the server takes (RoleRules.MARK_NOTE_MAX), in UTF-8 characters.
OwnerMenuModel.MARK_NOTE_MAX = 80
OwnerMenuModel.MARK_TOAST = "Marked — the next report starts here"
OwnerMenuModel.MARK_NOT_RECORDED = "Not marked — this match isn't being recorded"
-- R-120: a press inside the client cooldown (nothing sent), or the server's `rate_limited` refusal.
OwnerMenuModel.MARK_TOO_SOON = "Not marked — too soon after the last mark"

OwnerMenuModel.OWNER_ATTRIBUTE = "NetOwnerUserId"
OwnerMenuModel.ROLE_ATTRIBUTE = "NetRole"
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

OwnerMenuModel.TOOLS = table.freeze({
	{ value = "Tuning", label = "Tuning" },
	{ value = "HitboxEditor", label = "Hitbox editor" },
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
			role = role,
			isOwner = OwnerMenuModel.isOwner(p.userId, ownerAttribute),
			label = role,
			next = OwnerMenuModel.otherRole(role),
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

table.freeze(OwnerMenuModel)

return OwnerMenuModel
