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
-- holder is bumped); a lock with no free family slot (two setters locked) is treated as unlocked. Then the unlocked: keep the current slot when it is free, else PracticeMath.nextHumanSlot (2, 3, ..., n,
-- 1, then past n). Stable: called every rally start, it moves nobody whose slot is still right.
function AutoPositions.assign(humans: { Human }, teamSize: number, serverSlot: number): { [number]: number }
	local out: { [number]: number } = {}
	local taken: { [number]: boolean } = {}
	local open: { Human } = {}
	local held: { [number]: boolean } = {}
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
	for _, h in rest do
		local slot = PracticeMath.nextHumanSlot(teamSize, taken)
		out[h.id], taken[slot] = slot, true
	end
	return out
end

-- A NetRoleLock attribute value as a lock (anything that isn't a role = none).
function AutoPositions.lockOf(value: unknown): Role?
	return if AutoPositions.isRole(value) then value :: Role else nil
end

return AutoPositions
