--!strict
-- RoleRules (T-118 part B, GDD 2b): the pure half of the Player / Spectator role. No Roblox services, so the Lune rows
-- run it; RoleService, BotService and PracticeService apply its answers.
--
-- Contract (T-118): Player attribute NetRole = "Player" | "Spectator", server-set only, default "Player", kept across
-- respawns. Net.OwnerCommand { kind = "role", userId, role } from the owner sets it.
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

export type Command = { kind: "role", userId: number, role: Role }

function RoleRules.isRole(value: unknown): boolean
	return value == RoleRules.PLAYER or value == RoleRules.SPECTATOR
end

-- A NetRole attribute value as a role: anything that isn't "Spectator" (nil before PlayerAdded ran) is a Player.
function RoleRules.roleOf(value: unknown): Role
	return if value == RoleRules.SPECTATOR then "Spectator" else "Player"
end

local ALLOWED_KEYS = { kind = true, userId = true, role = true }

-- An OwnerCommand payload: the command, or nil and why it was dropped. Exactly kind / userId / role; userId a finite
-- integer; role "Player" | "Spectator". Anything else (extra keys, other kinds, a metatable) is refused.
function RoleRules.parseCommand(payload: unknown): (Command?, string?)
	if type(payload) ~= "table" then
		return nil, "not_table"
	end
	if getmetatable(payload :: any) ~= nil then
		return nil, "metatable"
	end
	local p = payload :: { [any]: unknown }
	for k in p do
		if type(k) ~= "string" or not ALLOWED_KEYS[k] then
			return nil, "extra_key"
		end
	end
	if p.kind ~= "role" then
		return nil, "kind"
	end
	local id = p.userId
	if type(id) ~= "number" or id ~= id or math.abs(id) == math.huge or id ~= math.floor(id) then
		return nil, "user_id"
	end
	if not RoleRules.isRole(p.role) then
		return nil, "role"
	end
	return { kind = "role", userId = id, role = p.role :: Role }, nil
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
