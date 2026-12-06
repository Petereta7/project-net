--!strict
-- RoleRules (T-118 part B, GDD 2b): the pure half of the Player / Spectator role. No Roblox services, so the Lune rows
-- run it; RoleService, BotService and PracticeService apply its answers.
--
-- Contract (T-118): Player attribute NetRole = "Player" | "Spectator", server-set only, default "Player", kept across
-- respawns. Net.OwnerCommand { kind = "role", userId, role } from the owner sets it.
-- T-120 part A: Net.OwnerCommand { kind = "mark", note? } from the owner marks the moment in the match recording
-- (the Bug! button); at most one mark per Config.Roles.MarkInterval per sender (markAllowed).
-- T-224 (was T-132's role lock, replaced): Net.OwnerCommand { kind = "spotlock", userId, spot } from the owner locks a
-- player to a court spot (spot 1..6 in the owner's court-picker numbering, SPOT_TO_REAL, or "none" to unlock);
-- shared/AutoPositions says what a lock does.
--
-- The role is what the owner chose. Whether the player is *spectating now* (parked beside the court, every touch /
-- action / serve / technique refused with `spectator`) also depends on the Bots match:
--   * A Spectator who still holds a team A slot keeps playing it until the next rally start (the hand-off); then it
--     leaves the slot, a Mate fills it, and it is parked.
--   * A Spectator with no slot (Bots off, the ball machine, never joined) is parked at once.
--   * A Player is unparked at once; while Bots is on it takes a slot at the next rally start (R-056 slot rules).
-- settle() is that rule; handoff() is the rally-start roster change. A role set in the same frame as a rally start
-- but before it is in that hand-off; after it waits for the next one (the hand-off reads the roles of its own frame).

local RoleRules = {}

RoleRules.ATTRIBUTE = "NetRole"
RoleRules.PLAYER = "Player"
RoleRules.SPECTATOR = "Spectator"

export type Role = "Player" | "Spectator"

export type RoleCommand = { kind: "role", userId: number, role: Role }
export type MarkCommand = { kind: "mark", note: string? }
-- T-224: a spot lock is the picker's number 1..6 (top row = the front row at the net, left to right as the team faces
-- the net; bottom row = the back row).
export type SpotLock = number
export type LockCommand = { kind: "spotlock", userId: number, spot: SpotLock? } -- spot nil = unlock ("none" on the wire)
export type Command = RoleCommand | MarkCommand | LockCommand

-- T-224: the picker's spot k (1..6) -> the real rotation position (Config.Match.Spots): 1 front-left = 4, 2
-- front-middle = 3, 3 front-right = 2, 4 back-left = 5, 5 back-middle = 6, 6 back-right = 1 (the server's spot).
RoleRules.SPOT_TO_REAL = table.freeze({ 4, 3, 2, 5, 6, 1 })
RoleRules.UNLOCK = "none" -- the wire word for "unlock"
RoleRules.LOCK_ATTRIBUTE = "NetSpotLock" -- Player attribute: the locked spot 1..6, nil = none (server-set only)

-- Is `value` a spot lock (an integer 1..6)?
function RoleRules.isSpot(value: unknown): boolean
	return type(value) == "number" and value == value and value % 1 == 0 and value >= 1 and value <= 6
end

-- T-224: one player per spot. `locks` = userId -> spot (the server's table), `present` = the userIds in the server now.
-- The present player other than `userId` already locked on `spot`, or nil (a lock kept for a player who left blocks
-- nobody; AutoPositions.assign drops a duplicate if he rejoins).
function RoleRules.spotHolder(
	locks: { [number]: SpotLock },
	present: { number },
	userId: number,
	spot: SpotLock
): number?
	for _, id in present do
		if id ~= userId and locks[id] == spot then
			return id
		end
	end
	return nil
end

-- The longest Bug! note, in UTF-8 characters (T-120 part A).
RoleRules.MARK_NOTE_MAX = 80

function RoleRules.isRole(value: unknown): boolean
	return value == RoleRules.PLAYER or value == RoleRules.SPECTATOR
end

-- A NetRole attribute value as a role: anything that isn't "Spectator" (nil before PlayerAdded ran) is a Player.
function RoleRules.roleOf(value: unknown): Role
	return if value == RoleRules.SPECTATOR then "Spectator" else "Player"
end

local KEYS: { [string]: { [string]: boolean } } = {
	role = { kind = true, userId = true, role = true },
	mark = { kind = true, note = true },
	spotlock = { kind = true, userId = true, spot = true },
}
local ANY_KEY = { kind = true, userId = true, role = true, note = true, spot = true }

-- A Bug! note: nil (or "") = no note; else valid UTF-8, 1..MARK_NOTE_MAX characters, no control characters.
function RoleRules.parseNote(note: unknown): (boolean, string?)
	if note == nil or note == "" then
		return true, nil
	end
	if type(note) ~= "string" then
		return false, nil
	end
	local n = utf8.len(note)
	if n == nil or n > RoleRules.MARK_NOTE_MAX or note:find("[%c]") then
		return false, nil
	end
	return true, note
end

-- An OwnerCommand payload: the command, or nil and why it was dropped. Exactly { kind = "role", userId, role } (userId
-- a finite integer, role "Player" | "Spectator"), { kind = "mark", note? } (note: parseNote) or T-132's { kind =
-- "spotlock", userId, spot } (spot an integer 1..6 or "none", T-224). Anything else (extra keys, other kinds, a metatable)
-- is refused.
function RoleRules.parseCommand(payload: unknown): (Command?, string?)
	if type(payload) ~= "table" then
		return nil, "not_table"
	end
	if getmetatable(payload :: any) ~= nil then
		return nil, "metatable"
	end
	local p = payload :: { [any]: unknown }
	for k in p do
		if type(k) ~= "string" or not ANY_KEY[k] then
			return nil, "extra_key"
		end
	end
	local kind = p.kind
	local allowed = if type(kind) == "string" then KEYS[kind] else nil
	if not allowed then
		return nil, "kind"
	end
	for k in p do
		if not allowed[k :: string] then
			return nil, "extra_key"
		end
	end
	if kind == "mark" then
		local good, note = RoleRules.parseNote(p.note)
		if not good then
			return nil, "note"
		end
		return { kind = "mark", note = note } :: MarkCommand, nil
	end
	local id = p.userId
	if type(id) ~= "number" or id ~= id or math.abs(id) == math.huge or id ~= math.floor(id) then
		return nil, "user_id"
	end
	if kind == "spotlock" then
		if p.spot == RoleRules.UNLOCK then
			return { kind = "spotlock", userId = id, spot = nil } :: LockCommand, nil
		end
		if not RoleRules.isSpot(p.spot) then
			return nil, "spot"
		end
		return { kind = "spotlock", userId = id, spot = p.spot :: number } :: LockCommand, nil
	end
	if not RoleRules.isRole(p.role) then
		return nil, "role"
	end
	return { kind = "role", userId = id, role = p.role :: Role } :: RoleCommand, nil
end

-- T-120 part A: may a sender whose last accepted mark was at `last` (nil = never) mark again at `now`? One per
-- `interval` seconds: exactly `interval` later is allowed. R-120: the server passes MarkInterval - Net.MaxRewind, so
-- a client press a full MarkInterval after its last one still lands when the two arrive with different latency.
function RoleRules.markAllowed(last: number?, now: number, interval: number): boolean
	return last == nil or now - last >= interval
end

export type Settle = "park" | "unpark" | "none"

-- What a player's character should do now: role, whether it still holds a team A slot in the Bots match, and whether
-- it is parked already. Parked = spectating now.
function RoleRules.settle(role: Role, holdsSlot: boolean, parked: boolean): Settle
	if role == "Spectator" and not holdsSlot then
		return if parked then "none" else "park"
	end
	if role == "Player" and parked then
		return "unpark"
	end
	return "none"
end

-- Is a player spectating now (its touches / actions / serves / techniques are refused with `spectator`)? The same
-- thing as being parked, written from the role so a caller without the parked flag reads the same answer.
function RoleRules.spectating(role: Role, holdsSlot: boolean): boolean
	return role == "Spectator" and not holdsSlot
end

export type Person = { id: number, role: Role }

-- The rally-start hand-off while Bots is on (T-118 part B item 2). `roster` = the team A humans in join order (their
-- ids); `people` = everyone in the server in join order. Returns the ids that leave (a Spectator, or gone from the
-- server) and the ids that join (a Player not in the roster yet, in join order). R-056's slot rules
-- (PracticeMath.nextHumanSlot) then give the joiners their slots and a Mate fills each freed slot.
function RoleRules.handoff(roster: { number }, people: { Person }): ({ number }, { number })
	local roleOf: { [number]: Role } = {}
	for _, p in people do
		roleOf[p.id] = p.role
	end
	local inRoster: { [number]: boolean } = {}
	local leave: { number } = {}
	for _, id in roster do
		inRoster[id] = true
		if roleOf[id] ~= "Player" then
			table.insert(leave, id)
		end
	end
	local join: { number } = {}
	for _, p in people do
		if p.role == "Player" and not inRoster[p.id] then
			table.insert(join, p.id)
		end
	end
	return leave, join
end

-- A Bots mode starts: who joins team A (every Player, in join order). Spectators stay parked; the bots fill the rest,
-- so with every human spectating it is bots-vs-bots N v N.
function RoleRules.startRoster(people: { Person }): { number }
	local out: { number } = {}
	for _, p in people do
		if p.role == "Player" then
			table.insert(out, p.id)
		end
	end
	return out
end

-- The ball machine's target (T-118 part B item 3: never a spectator): the player who chose the mode while it isn't
-- spectating, else the earliest-joined player who isn't; nil = nobody to aim at (the machine waits).
function RoleRules.machineTarget(chooser: number?, people: { Person }): number?
	for _, p in people do
		if p.id == chooser and p.role == "Player" then
			return p.id
		end
	end
	for _, p in people do
		if p.role == "Player" then
			return p.id
		end
	end
	return nil
end

-- The k-th parked spectator's X offset from the off-court spot (k = 0, 1, 2, ...): 0, +s, -s, +2s, -2s, ...
function RoleRules.parkOffset(k: number, spacing: number): number
	if k <= 0 then
		return 0
	end
	local step = math.ceil(k / 2)
	return if k % 2 == 1 then step * spacing else -step * spacing
end

-- The lowest parking index no other parked spectator uses.
function RoleRules.freeParkIndex(used: { [number]: boolean }): number
	local k = 0
	while used[k] do
		k += 1
	end
	return k
end

return RoleRules
