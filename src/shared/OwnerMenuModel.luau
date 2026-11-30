--!strict
-- OwnerMenuModel (T-118 part A, GDD 2b): the pure side of the owner menu and the spectator client. The server decides
-- who the owner is (OwnerService sets Workspace.NetOwnerUserId) and every player's role (Player attribute NetRole); the
-- client only reads those attributes and sends requests, which the server checks again (owner_only / spectator).
--
-- Contract (TASKS T-118, shared with parts B and C):
--   Workspace attribute NetOwnerUserId: number.
--   Player attribute NetRole: "Player" | "Spectator" (missing / anything else = "Player").
--   RemoteEvent OwnerCommand (client -> server): { kind = "role", userId = number, role = "Player" | "Spectator" }.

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

table.freeze(OwnerMenuModel)

return OwnerMenuModel
