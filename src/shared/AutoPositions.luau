--!strict
-- AutoPositions (T-132, GDD 3.13): auto positions 1-6 before every serve and the owner's spot lock (T-224). Pure: no Instance
-- access, so the Lune rows run it; BotService / RoleService apply its answers.
--
-- Spots: court position p (1..6) of a team on side `side` (-1 = A, +1 = B) stands at Config.Match.Spots[p], fractions
-- of the court half in the side-relative frame (BotTeam.spot: x from the net, r to the team's right when it faces the
-- net), so side B is the mirror of side A. The serving team's position 1 is the server: behind its baseline
-- (Serve.BaselineGap) at spot 1's r. A team's position of lineup slot k while slot `serverSlot` is in position 1 is
-- BotTeam.courtPosition (a side-out rotates the team clockwise: the next slot serves). Teams under 6 have no 1-6
-- table: every slot stands on its BotBrain.baseSpot (the spot that size has always used); the server still serves.
--
-- Spot lock (T-224, replaces T-132's role lock): the owner locks a player to a court spot, numbered as the owner's
-- picker draws it (1 2 3 = the front row at the net, left / middle / right as the team faces the net; 4 5 6 = the back
-- row), RoleRules.SPOT_TO_REAL maps it to the real position (1 -> 4, 2 -> 3, 3 -> 2, 4 -> 5, 5 -> 6, 6 -> 1). Server
-- lifetime, by userId (survives rallies, sets, the side swap and a rejoin). Before every serve the locked player takes
-- the lineup slot standing on his spot this rotation, and the player of that slot takes his old slot (a swap: six spots
-- filled, every other slot kept; a bot's slot is refilled by a Mate). So he stands on his spot every rally, serves every
-- time his team serves when locked on 6 (real 1) and never otherwise, and plays the role of the slot he swapped into.
-- Teams under 6 have no 1-6 table: a lock there does nothing. Two present players on one spot are refused by RoleService
-- (RoleRules.spotHolder); here the second in join order plays unlocked.

local BotBrain = require("./BotBrain")
local BotTeam = require("./BotTeam")
local Config = require("./Config")
local Court = require("./Court")
local PracticeMath = require("./PracticeMath")
local RoleRules = require("./RoleRules")

local AutoPositions = {}

export type Spot = RoleRules.SpotLock

AutoPositions.NONE = RoleRules.UNLOCK -- the owner command's "unlock"
AutoPositions.ATTRIBUTE = RoleRules.LOCK_ATTRIBUTE

-- T-224: the real rotation position (1..6) of the picker's spot `spot` (1..6).
function AutoPositions.realOf(spot: Spot): number
	local real = RoleRules.SPOT_TO_REAL[spot]
	assert(real, `AutoPositions.realOf: no spot {spot}`)
	return real
end

-- T-224: the picker's spot (1..6) of real rotation position `real` (the inverse of realOf).
function AutoPositions.spotOf(real: number): Spot
	local spot = table.find(RoleRules.SPOT_TO_REAL, real)
	assert(spot, `AutoPositions.spotOf: no position {real}`)
	return spot
end

-- A-213: the role a player locked on a spot plays (his spot's column, as the team faces the net): left (1 / 4) =
-- "outside", middle (2 / 5) = "middle", right (3 / 6) = "opposite" (BotTeam.LINEUP's role names, so BotTeam.attackOption
-- reads it: a back-row outside is the pipe). Never "setter": the setter role moves to the bot his lock swapped out
-- (BotTeam's hook, T-228). nil for no lock or anything that isn't a spot 1..6.
AutoPositions.SPOT_ROLES = table.freeze({ "outside", "middle", "opposite" })

function AutoPositions.spotRole(spot: unknown): string?
	if not RoleRules.isSpot(spot) then
		return nil
	end
	return AutoPositions.SPOT_ROLES[((spot :: number) - 1) % 3 + 1]
end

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

-- T-224: the lineup slot a player locked on `spot` takes while slot `serverSlot` is in position 1: the slot standing on
-- the spot's real position. nil for teams under 6 (no 1-6 table) or no lock.
function AutoPositions.lockedSlot(spot: Spot?, teamSize: number, serverSlot: number): number?
	if spot == nil or teamSize ~= 6 or not RoleRules.isSpot(spot) then
		return nil
	end
	return AutoPositions.slotAt(AutoPositions.realOf(spot), serverSlot, 6)
end

export type Human = { id: number, slot: number, lock: Spot? }

-- The humans' lineup slots for this rally (ids -> slot), `humans` in join order with their current slot (0 = none
-- yet) and spot lock. Locked players first, in join order: each takes lockedSlot (a second lock on a spot already taken,
-- or a lock in a team under 6, plays unlocked). Then the unlocked: keep the current slot when it is free, else (R-163,
-- the swap) the slot the lock that took it left, when that is free and on the team, else PracticeMath.nextHumanSlot (2,
-- 3, ..., n, 1, then past n). Stable: called every rally start, it moves nobody whose slot is still right.
-- `opts.vacated = false` drops the swap preference, `opts.locks = false` ignores every lock (the mutation rows only).
function AutoPositions.assign(
	humans: { Human },
	teamSize: number,
	serverSlot: number,
	opts: { vacated: boolean?, locks: boolean? }?
): { [number]: number }
	local out: { [number]: number } = {}
	local taken: { [number]: boolean } = {}
	local open: { Human } = {}
	local vacated: { [number]: number } = {} -- a locked human's new slot -> the slot it left
	local useVacated = not (opts and opts.vacated == false)
	local useLocks = not (opts and opts.locks == false)
	for _, h in humans do
		local slot = if useLocks then AutoPositions.lockedSlot(h.lock, teamSize, serverSlot) else nil
		if slot and not taken[slot] then
			out[h.id], taken[slot] = slot, true
			if h.slot > 0 and h.slot ~= slot then
				vacated[slot] = h.slot
			end
		else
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

-- A NetSpotLock attribute value as a lock (anything that isn't an integer 1..6 = none).
function AutoPositions.lockOf(value: unknown): Spot?
	return if RoleRules.isSpot(value) then value :: number else nil
end

return AutoPositions
