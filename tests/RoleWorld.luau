--!strict
-- T-118 part B: a Roblox-free model of the role hand-off for the exit-table rows. It calls the same pure rules the
-- services call, in the same order:
--   * setRole  = RoleService:SetRole  -> RoleRules.settle(role, holdsSlot, parked) for that player
--   * botsOn   = BotService setMode N -> humans = RoleRules.startRoster(people), reconcileRoster (slots by
--                PracticeMath.nextHumanSlot, a mate in every free slot), then RoleService:SettleAll
--   * botsOff  = BotService setMode Off -> humans / mates cleared, SettleAll
--   * rallyStart = BotService startRally -> handoffRoles (RoleRules.handoff), reconcileRoster, SettleAll
--   * leave    = BotService onLeave + RoleService PlayerRemoving (Bots ends when nobody is left)
--   * respawn  = RoleService CharacterAdded: a parked player's new character is parked again (same spot)
-- holdsSlot = Bots on and the player is in the roster (BotService's SetSlotHolder hook). Spectating = parked.

local PracticeMath = require("../src/shared/PracticeMath")
local RoleRules = require("../src/shared/RoleRules")

local RoleWorld = {}

export type Entry = { id: number, slot: number }

export type World = {
	people: { RoleRules.Person },
	roster: { Entry },
	mates: { [number]: boolean },
	parked: { [number]: number },
	placed: { [number]: number }, -- how many times each player's character was stood at its parking spot
	teamSize: number,
	log: { string },
}

function RoleWorld.new(ids: { number }): World
	local w: World =
		{ people = {}, roster = {}, mates = {}, parked = {}, placed = {}, teamSize = 0, log = {} }
	for _, id in ids do
		table.insert(w.people, { id = id, role = "Player" })
	end
	return w
end

local function person(w: World, id: number): RoleRules.Person?
	for _, p in w.people do
		if p.id == id then
			return p
		end
	end
	return nil
end

function RoleWorld.inRoster(w: World, id: number): Entry?
	for _, e in w.roster do
		if e.id == id then
			return e
		end
	end
	return nil
end

function RoleWorld.holdsSlot(w: World, id: number): boolean
	return w.teamSize > 0 and RoleWorld.inRoster(w, id) ~= nil
end

function RoleWorld.spectating(w: World, id: number): boolean
	return w.parked[id] ~= nil
end

local function place(w: World, id: number)
	w.placed[id] = (w.placed[id] or 0) + 1
end

function RoleWorld.settle(w: World, id: number)
	local p = person(w, id)
	if not p then
		return
	end
	local action = RoleRules.settle(p.role, RoleWorld.holdsSlot(w, id), w.parked[id] ~= nil)
	if action == "park" then
		local used: { [number]: boolean } = {}
		for _, k in w.parked do
			used[k] = true
		end
		w.parked[id] = RoleRules.freeParkIndex(used)
		place(w, id)
		table.insert(w.log, `park {id}`)
	elseif action == "unpark" then
		w.parked[id] = nil
		table.insert(w.log, `unpark {id}`)
	end
end

function RoleWorld.settleAll(w: World)
	for _, p in w.people do
		RoleWorld.settle(w, p.id)
	end
end

function RoleWorld.setRole(w: World, id: number, role: RoleRules.Role)
	local p = person(w, id)
	assert(p, `no player {id}`)
	p.role = role
	RoleWorld.settle(w, id)
end

local function reconcile(w: World)
	if w.teamSize == 0 then
		return
	end
	local taken: { [number]: boolean } = {}
	for _, e in w.roster do
		if e.slot > 0 then
			taken[e.slot] = true
		end
	end
	for _, e in w.roster do
		if e.slot == 0 then
			e.slot = PracticeMath.nextHumanSlot(w.teamSize, taken)
			taken[e.slot] = true
		end
	end
	for slot in w.mates do
		if taken[slot] then
			w.mates[slot] = nil
		end
	end
	for slot = 1, w.teamSize do
		if not taken[slot] then
			w.mates[slot] = true
		end
	end
end

function RoleWorld.botsOn(w: World, n: number)
	w.teamSize = n
	w.roster = {}
	w.mates = {}
	for _, id in RoleRules.startRoster(w.people) do
		table.insert(w.roster, { id = id, slot = 0 })
	end
	reconcile(w)
	RoleWorld.settleAll(w)
end

function RoleWorld.botsOff(w: World)
	w.teamSize = 0
	w.roster = {}
	w.mates = {}
	RoleWorld.settleAll(w)
end

function RoleWorld.rallyStart(w: World)
	if w.teamSize > 0 then
		local ids: { number } = {}
		for _, e in w.roster do
			table.insert(ids, e.id)
		end
		local leave, join = RoleRules.handoff(ids, w.people)
		for _, id in leave do
			for i, e in w.roster do
				if e.id == id then
					table.remove(w.roster, i)
					break
				end
			end
		end
		for _, id in join do
			table.insert(w.roster, { id = id, slot = 0 })
		end
		reconcile(w)
	end
	RoleWorld.settleAll(w)
end

function RoleWorld.leave(w: World, id: number)
	for i, p in w.people do
		if p.id == id then
			table.remove(w.people, i)
			break
		end
	end
	for i, e in w.roster do
		if e.id == id then
			table.remove(w.roster, i)
			break
		end
	end
	w.parked[id] = nil
	if #w.people == 0 and w.teamSize > 0 then
		RoleWorld.botsOff(w)
	end
end

function RoleWorld.respawn(w: World, id: number)
	if w.parked[id] then
		place(w, id)
	end
end

-- Team A's lineup: slot -> "mate" | the human's id (as a string), for comparing worlds.
function RoleWorld.lineup(w: World): string
	local parts: { string } = {}
	for slot = 1, w.teamSize do
		local who = if w.mates[slot] then "mate" else "?"
		for _, e in w.roster do
			if e.slot == slot then
				who = tostring(e.id)
			end
		end
		table.insert(parts, `{slot}:{who}`)
	end
	return table.concat(parts, " ")
end

-- The invariants every row checks after every step. Returns nil or what broke. (A slot freed by a leaver stays empty
-- until the next rally start, as in BotService; the rows check the lineup there.)
function RoleWorld.check(w: World): string?
	local slots: { [number]: number } = {}
	for _, e in w.roster do
		local p = person(w, e.id)
		if not p then
			return `roster holds {e.id}, who left`
		end
		if w.parked[e.id] then
			return `{e.id} is parked while holding slot {e.slot}`
		end
		if e.slot > 0 then
			if slots[e.slot] then
				return `slot {e.slot} held twice`
			end
			slots[e.slot] = e.id
			if w.mates[e.slot] then
				return `slot {e.slot} has a human and a mate`
			end
		end
	end
	for _, p in w.people do
		local parked = w.parked[p.id] ~= nil
		local want = RoleRules.spectating(p.role, RoleWorld.holdsSlot(w, p.id))
		if parked ~= want then
			return `{p.id} parked {parked} but spectating {want}`
		end
	end
	for id in w.parked do
		if not person(w, id) then
			return `{id} parked after leaving`
		end
	end
	local used: { [number]: boolean } = {}
	for _, k in w.parked do
		if used[k] then
			return `parking spot {k} used twice`
		end
		used[k] = true
	end
	return nil
end

return RoleWorld
