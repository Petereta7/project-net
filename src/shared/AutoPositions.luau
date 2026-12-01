--!strict
-- AutoPositions (T-132, GDD 3.13): auto positions 1-6 before every serve and the owner's role lock. Pure: no Instance
-- access, so the Lune rows run it; BotService / RoleService apply its answers.
--
-- Spots: court position p (1..6) of a team on side `side` (-1 = A, +1 = B) stands at Config.Match.Spots[p], fractions
-- of the court half in the side-relative frame (BotTeam.spot: x from the net, r to the team's right when it faces the
-- net), so side B is the mirror of side A. The serving team's position 1 is the server: behind its baseline
-- (Serve.BaselineGap) at spot 1's r. A team's position of lineup slot k while slot `serverSlot` is in position 1 is
-- BotTeam.courtPosition (a side-out rotates the team clockwise: the next slot serves). Teams under 6 have no 1-6
-- table: every slot stands on its BotBrain.baseSpot (the spot that size has always used); the server still serves.
--
-- Roles (lineup 5-1, BotTeam.LINEUP): slot 1 setter, 2 / 5 outside, 3 / 6 middle, 4 opposite. A role lock (owner,
-- People tab; server-lifetime, by userId, so it survives rallies, sets, the side swap and a rejoin) keeps a player in its
-- position family: S -> slot 1, OH -> 2 / 5, MB -> 3 / 6, OPP -> 4, L (libero) -> the middle slot that is in the back
-- row at the current rotation (it replaces the back-row middle; a bot middle plays the front-row one). Teams under 6:
-- S -> the setter slot, OH / OPP -> a "hitter" slot, MB / L -> a "def" slot (BotTeam.roleFor). Unlocked players and the
-- bots fill the rest (assign).

local BotBrain = require("./BotBrain")
local BotTeam = require("./BotTeam")
local Config = require("./Config")
local Court = require("./Court")
local PracticeMath = require("./PracticeMath")
local RoleRules = require("./RoleRules")

local AutoPositions = {}

export type Role = RoleRules.LockRole

AutoPositions.ROLES = (RoleRules.LOCK_ROLES :: any) :: { Role }
AutoPositions.NONE = RoleRules.UNLOCK -- the owner command's "unlock"
AutoPositions.ATTRIBUTE = RoleRules.LOCK_ATTRIBUTE

function AutoPositions.isRole(value: unknown): boolean
	return type(value) == "string" and table.find(AutoPositions.ROLES, value :: any) ~= nil
end

-- The lineup role name (BotTeam.roleFor) a locked role lines up as, for a team of `teamSize`.
local FAMILY6: { [Role]: string } =
	{ S = "setter", OH = "outside", MB = "middle", OPP = "opposite", L = "middle" }
local FAMILY_SMALL: { [Role]: string } =
	{ S = "setter", OH = "hitter", OPP = "hitter", MB = "def", L = "def" }

-- Court position of lineup slot `slot` (1..n) while slot `serverSlot` is in position 1 (BotTeam.courtPosition).
function AutoPositions.position(slot: number, serverSlot: number, teamSize: number): number
	return BotTeam.courtPosition(slot, serverSlot, teamSize)
end

-- The lineup slot in court position `position` (the inverse of position()).
function AutoPositions.slotAt(position: number, serverSlot: number, teamSize: number): number
	return (serverSlot + position - 2) % teamSize + 1
end

-- The serve spot of side `side`: behind the baseline at spot 1's r (6v6) or the middle (smaller teams).
function AutoPositions.serveSpot(side: number, teamSize: number): Vector3
	local r = if teamSize == 6 then Config.Match.Spots[1].r * Court.halfWidth() else 0
	return BotTeam.spot(side, Court.halfLength() + Config.Serve.BaselineGap, r)
end

-- Court position `position`'s spot on side `side` (6v6 table; root at the standing height). `serving` = this team serves
-- (its position 1 is the serve spot).
function AutoPositions.spot(side: number, position: number, serving: boolean): Vector3
	if serving and position == 1 then
		return AutoPositions.serveSpot(side, 6)
	end
	local s = Config.Match.Spots[position]
	assert(s, `AutoPositions.spot: no position {position}`)
	return BotTeam.spot(side, s.x * Court.halfLength(), s.r * Court.halfWidth())
end

-- Where lineup slot `slot` stands before the serve: its rotation spot (6v6) or its base spot (smaller teams); the
-- server (position 1 of the serving team) at the serve spot. A slot past the team size (more humans than slots,
-- R-056) stands where its role slot does.
function AutoPositions.slotSpot(
	side: number,
	slot: number,
	serverSlot: number,
	teamSize: number,
	serving: boolean
): Vector3
	local n = math.max(teamSize, 1)
	local roleSlot = (slot - 1) % n + 1
	local position = AutoPositions.position(roleSlot, serverSlot, n)
	if n == 6 then
		return AutoPositions.spot(side, position, serving)
	end
	if serving and position == 1 then
		return AutoPositions.serveSpot(side, n)
	end
	local b = BotBrain.baseSpot(side, roleSlot, n)
	return Vector3.new(b.X, BotTeam.STANDING_Y, b.Z)
end

-- The lineup slots a locked role may take, in preference order. The libero's is the middle in the back row now.
function AutoPositions.familySlots(role: Role, teamSize: number, serverSlot: number): { number }
	local out: { number } = {}
	if teamSize == 6 then
		local want = FAMILY6[role]
		for slot = 1, 6 do
			if BotTeam.roleFor(slot, 6) == want then
				local back = not BotTeam.isFront(AutoPositions.position(slot, serverSlot, 6))
				if role ~= "L" or back then
					table.insert(out, slot)
				end
			end
		end
		return out
	end
	local want = FAMILY_SMALL[role]
	for slot = 1, teamSize do
		if BotTeam.roleFor(slot, teamSize) == want then
			table.insert(out, slot)
		end
	end
	return out
end

export type Human = { id: number, slot: number, lock: Role? }

-- The locks whose 6v6 family is one slot: placed first.
local SINGLE: { [Role]: boolean } = { L = true, S = true, OPP = true }

-- The humans' lineup slots for this rally (ids -> slot), `humans` in join order with their current slot (0 = none
-- yet) and lock. Locked players first: the one-slot families (L, S, OPP) before OH / MB, so the libero always gets the
-- back-row middle (the locked MB moves to the other middle), each pass in join order. A locked player keeps its slot
-- when it is in its family and free, else the first free family slot no other human holds now (else any free one: its
-- holder is bumped); a lock with no free family slot (two setters locked) is treated as unlocked. Then the unlocked: keep the current slot when it is free, else (R-163) the slot the lock that took it
-- left, when that is free and on the team (a libero swapping middles hands the bumped middle the other middle: it stays
-- in its family and in the front row), else PracticeMath.nextHumanSlot (2, 3, ..., n, 1, then past n). Stable: called
-- every rally start, it moves nobody whose slot is still right. `opts.vacated = false` drops the R-163 preference (the
-- mutation row only).
function AutoPositions.assign(
	humans: { Human },
	teamSize: number,
	serverSlot: number,
	opts: { vacated: boolean? }?
): { [number]: number }
	local out: { [number]: number } = {}
	local taken: { [number]: boolean } = {}
	local open: { Human } = {}
	local held: { [number]: boolean } = {}
	local vacated: { [number]: number } = {} -- R-163: a locked human's new slot -> the slot it left
	local useVacated = not (opts and opts.vacated == false)
	for _, h in humans do
		if h.slot > 0 then
			held[h.slot] = true
		end
	end
	local ordered: { Human } = {}
	for pass = 1, 2 do
		for _, h in humans do
			local single = h.lock ~= nil and SINGLE[h.lock :: Role]
			if (pass == 1) == (single == true) then
				table.insert(ordered, h)
			end
		end
	end
	for _, h in ordered do
		local placed = false
		if h.lock then
			local family = AutoPositions.familySlots(h.lock, teamSize, serverSlot)
			if table.find(family, h.slot) and not taken[h.slot] then
				out[h.id], taken[h.slot], placed = h.slot, true, true
			else
				-- a free family slot nobody holds now first (bump nobody it needn't), else any free one
				for pass = 1, 2 do
					for _, slot in family do
						if not placed and not taken[slot] and (pass == 2 or not held[slot]) then
							out[h.id], taken[slot], placed = slot, true, true
							if h.slot > 0 then
								vacated[slot] = h.slot
							end
						end
					end
				end
			end
		end
		if not placed then
			table.insert(open, h)
		end
	end
	local rest: { Human } = {}
	for _, h in open do
		if h.slot > 0 and not taken[h.slot] then
			out[h.id], taken[h.slot] = h.slot, true
		else
			table.insert(rest, h)
		end
	end
	-- the bumped first (a joiner's nextHumanSlot must not take the slot a lock left for them), then the rest
	local later: { Human } = {}
	for _, h in rest do
		local left = if useVacated and h.slot > 0 then vacated[h.slot] else nil
		if left and left <= teamSize and not taken[left] then
			out[h.id], taken[left] = left, true
		else
			table.insert(later, h)
		end
	end
	for _, h in later do
		local slot = PracticeMath.nextHumanSlot(teamSize, taken)
		out[h.id], taken[slot] = slot, true
	end
	return out
end

-- T-132 slice 2 (A-121): the rally-start placement ----------------------------------------------------------------
-- At every rally start (Bots mode, Config.Match.AutoPositions) BotService puts every body in a slot on its spot at once
-- (humans via PracticeService:Place + a client fade, bots at rest; the bots' base task then walks them to their start
-- formation as before). No hold: everyone may move at once (A-121, until the human asks for one).

-- Studs: a body closer than this to its spot (horizontally) is left where it is (no fade for a non-move).
AutoPositions.MOVE_EPS = 0.5
-- Studs: a human past the team size (R-056: more humans than slots) shares its role slot's spot, this much further
-- back per extra round, so two never stand inside each other.
AutoPositions.EXTRA_GAP = 3

-- The court position (1..teamSize) lineup slot `slot` plays now (a slot past the team size plays its role slot's).
function AutoPositions.positionOf(slot: number, serverSlot: number, teamSize: number): number
	local n = math.max(teamSize, 1)
	return AutoPositions.position((slot - 1) % n + 1, serverSlot, n)
end

-- Whether lineup slot `slot` is the server this rally (its team serves and it is in position 1). Only the slot itself
-- serves, never a human past the team size that shares its spot.
function AutoPositions.isServer(slot: number, serverSlot: number, teamSize: number, serving: boolean): boolean
	return serving
		and slot <= math.max(teamSize, 1)
		and AutoPositions.positionOf(slot, serverSlot, teamSize) == 1
end

-- Where lineup slot `slot` of the team on side `side` is put at the rally start, or nil for the server (the serve code
-- places it: GiveServe for a human, the bot's baseline spot for a bot).
function AutoPositions.rallySpot(
	side: number,
	slot: number,
	serverSlot: number,
	teamSize: number,
	serving: boolean
): Vector3?
	if AutoPositions.isServer(slot, serverSlot, teamSize, serving) then
		return nil
	end
	local n = math.max(teamSize, 1)
	local extra = (slot - 1) // n
	-- (an extra human whose role slot serves stands on position 1's court spot, not behind the baseline)
	local p = AutoPositions.slotSpot(side, slot, serverSlot, n, serving and extra == 0)
	if extra > 0 then
		-- toward the own baseline (side -1 = A at -X), kept on the court half
		local x = p.X + side * extra * AutoPositions.EXTRA_GAP
		local limit = Court.halfLength() - 1
		p = Vector3.new(math.clamp(x, -limit, limit), p.Y, p.Z)
	end
	return p
end

-- Whether a body at `from` must be moved to `to` (horizontal distance over MOVE_EPS).
function AutoPositions.moves(from: Vector3, to: Vector3): boolean
	local d = Vector3.new(to.X - from.X, 0, to.Z - from.Z)
	return d.Magnitude > AutoPositions.MOVE_EPS
end

-- The NetAutoPosition remote's payload (server -> the moved player): the court position it was put at.
export type FadePayload = { position: number }

function AutoPositions.fadePayload(position: number): FadePayload
	return { position = position }
end

-- The client's check of a NetAutoPosition payload: the position (1..6), or nil for anything malformed.
function AutoPositions.readFade(payload: unknown): number?
	if type(payload) ~= "table" then
		return nil
	end
	local p = (payload :: any).position
	if type(p) ~= "number" or p ~= p or p % 1 ~= 0 or p < 1 or p > 6 then
		return nil
	end
	return p
end

-- The fade screen's transparency `elapsed` seconds after the move: black (0) at the move, clear (1) at `fadeTime`
-- (Match.FadeTime). A fade time of 0 (or less) = no fade.
function AutoPositions.fadeTransparency(elapsed: number, fadeTime: number): number
	if fadeTime <= 0 or elapsed ~= elapsed then
		return 1
	end
	return math.clamp(elapsed / fadeTime, 0, 1)
end

-- A NetRoleLock attribute value as a lock (anything that isn't a role = none).
function AutoPositions.lockOf(value: unknown): Role?
	return if AutoPositions.isRole(value) then value :: Role else nil
end

return AutoPositions
