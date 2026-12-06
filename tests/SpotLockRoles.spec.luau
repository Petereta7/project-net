--!strict
-- T-228 (A-213 / Q-162; human: "i locked myself as outside hitter but still became back row"): a spot-locked human plays
-- his spot's role (AutoPositions.spotRole: left = outside, middle = middle, right = opposite), and when the lock's swap
-- puts him in the setter's slot the setter role goes to the bot that took his old slot (BotTeam.teamRoles; BotService's
-- applyLockRoles wires it after the roster step).
--   * six rotations x his six spots, through the real swap (AutoPositions.assign, side-outs in order): his role = his
--     spot's role every rotation; exactly one setter per team, a bot, the one in his old slot when he took the setter's;
--   * a second human (unlocked) in that old slot: the setter goes to the next bot back, still one setter (an unlocked
--     human in the setter's own slot keeps setting, as before);
--   * the setter's choice on worlds captured from a 6v6 match: a human with his lock's role is offered as that attack
--     option (an outside lock gets outside / pipe sets), never as his lineup role's;
--   * no lock (and teams under 6) -> the lineup roles exactly (default_hash unchanged: the sim locks nobody);
--   * mutant: the setter not moved -> the one-setter row fails.

local AutoPositions = require("../src/shared/AutoPositions")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")

local N = 6
local HUMAN = 1001
local OTHER = 1002

-- The roster of the humans' team after the lock's swap: humans in `slots` (id -> slot), bots in every other slot.
local function holders(
	slots: { [number]: number },
	locks: { [number]: number? },
	server: number
): { BotTeam.SlotHolder }
	local out: { BotTeam.SlotHolder } = {}
	local human: { [number]: boolean } = {}
	for id, slot in slots do
		human[slot] = true
		local lock = locks[id]
		-- as BotService: the lock's role only when he stands in the slot his lock gives him this rotation
		local held = lock ~= nil and AutoPositions.lockedSlot(lock, N, server) == slot
		table.insert(
			out,
			{ slot = slot, human = true, lockRole = if held then AutoPositions.spotRole(lock) else nil }
		)
	end
	for slot = 1, N do
		if not human[slot] then
			table.insert(out, { slot = slot, human = false })
		end
	end
	return out
end

-- The one-setter check: (ok, the setter's slot, message). HUMAN is the locked one.
local function oneBotSetter(
	roles: { [number]: string },
	slots: { [number]: number }
): (boolean, number?, string)
	local human: { [number]: boolean } = {}
	for _, slot in slots do
		human[slot] = true
	end
	local setters: { number } = {}
	for slot = 1, N do
		if roles[slot] == "setter" then
			table.insert(setters, slot)
		end
	end
	if #setters ~= 1 then
		return false, nil, `{#setters} setters`
	end
	-- a human sets only as before: unlocked, in the setter's own lineup slot (A-213: "a bot unless the human is unlocked
	-- and was the setter"); never the locked human
	if human[setters[1]] and (setters[1] == slots[HUMAN] or BotTeam.roleFor(setters[1], N) ~= "setter") then
		return false, setters[1], `the setter is the human in slot {setters[1]}`
	end
	return true, setters[1], ""
end

type Rotation = { spot: number, server: number, slot: number, old: number, role: string, setter: number? }

-- Twelve side-outs (server 1..6 twice; the first six settle a fresh joiner) with the human locked on `spot` and, if
-- `other`, an unlocked second human; the last six rotations' rows. Returns the rows and the failures.
local function rotations(
	spot: number,
	other: boolean,
	opts: { moveSetter: boolean? }?
): ({ Rotation }, { string })
	local rows: { Rotation } = {}
	local fails: { string } = {}
	local slots: { [number]: number } = { [HUMAN] = 0 }
	if other then
		slots[OTHER] = 0
	end
	local locks: { [number]: number? } = { [HUMAN] = spot }
	for k = 0, 11 do
		local server = k % N + 1
		local list: { AutoPositions.Human } = { { id = HUMAN, slot = slots[HUMAN], lock = spot } }
		if other then
			table.insert(list, { id = OTHER, slot = slots[OTHER], lock = nil })
		end
		local old = slots[HUMAN]
		local now = AutoPositions.assign(list, N, server)
		slots = now
		local roles = BotTeam.teamRoles(N, holders(slots, locks, server), opts)
		if k < N then
			continue
		end
		local slot = slots[HUMAN]
		local ok, setter, why = oneBotSetter(roles, slots)
		table.insert(
			rows,
			{ spot = spot, server = server, slot = slot, old = old, role = roles[slot], setter = setter }
		)
		if not ok then
			table.insert(fails, `spot {spot} server {server}: {why}`)
		end
		if roles[slot] ~= AutoPositions.spotRole(spot) then
			table.insert(
				fails,
				`spot {spot} server {server}: he plays {roles[slot]}, his spot is {AutoPositions.spotRole(
					spot
				)}`
			)
		end
		if AutoPositions.positionOf(slot, server, N) ~= AutoPositions.realOf(spot) then
			table.insert(
				fails,
				`spot {spot} server {server}: he stands on position {AutoPositions.positionOf(slot, server, N)}`
			)
		end
		-- every bot keeps its lineup role, except the one that takes the setter's
		for s = 1, N do
			if
				s ~= slot
				and roles[s] ~= BotTeam.roleFor(s, N)
				and not (roles[s] == "setter" and BotTeam.roleFor(slot, N) == "setter")
			then
				table.insert(
					fails,
					`spot {spot} server {server}: slot {s} plays {roles[s]} (lineup {BotTeam.roleFor(s, N)})`
				)
			end
		end
		if BotTeam.roleFor(slot, N) == "setter" and not other and setter ~= old then
			table.insert(
				fails,
				`spot {spot} server {server}: the setter is slot {setter}, his old slot is {old}`
			)
		end
	end
	return rows, fails
end

local function deepCopy(v: any): any
	if type(v) ~= "table" then
		return v
	end
	local out = {}
	for k, x in v do
		out[deepCopy(k)] = deepCopy(x)
	end
	return setmetatable(out, getmetatable(v))
end

local function never(_: number): boolean
	return false
end

type Captured = { team: string, w: BotBrain.World, setter: number }

-- Touch-2 worlds where a 6v6 setter presses a Set (one short recorded match, as tests/HumanSet's capture).
local function capture(): { Captured }
	local out: { Captured } = {}
	local assign = BotBrain.assign
	BotBrain.assign = function(w: any, team: any, ready: any): any
		local copy = deepCopy(w)
		local tasks = assign(w, team, ready)
		for id, t in tasks do
			if t.kind == "set" and t.pressKind == "Set" then
				table.insert(out, { team = team, w = copy, setter = id })
			end
		end
		return tasks
	end :: any
	local ok, err = pcall(function()
		MatchRecord.record({ fps = 60, teamSize = 6, seed = 8402, difficulty = 1 }, 4, "t")
	end)
	BotBrain.assign = assign
	if not ok then
		error(err, 0)
	end
	return out
end

return function(test)
	test(
		"T-228: six rotations x six spots: he plays his spot's role; one setter, a bot, his old slot's",
		function()
			local tookSetter = 0
			local lines: { string } = {}
			for spot = 1, 6 do
				local rows, fails = rotations(spot, false)
				expect.equal(#fails, 0, table.concat(fails, "; "))
				expect.equal(#rows, 6)
				local cells: { string } = {}
				for _, r in rows do
					if BotTeam.roleFor(r.slot, N) == "setter" then
						tookSetter += 1
					end
					table.insert(cells, `s{r.server}:slot {r.slot} {r.role} / setter {r.setter}`)
				end
				table.insert(lines, `spot {spot}: {table.concat(cells, ", ")}`)
			end
			print("[SpotLockRoles] " .. table.concat(lines, "\n[SpotLockRoles] "))
			-- he lands in the setter's slot once in six rotations on each spot
			expect.equal(tookSetter, 6)
		end
	)

	test(
		"T-228: a second (unlocked) human in his old slot: the setter goes to the next bot back; one setter",
		function()
			local passed = 0
			for spot = 1, 6 do
				local rows, fails = rotations(spot, true)
				expect.equal(#fails, 0, table.concat(fails, "; "))
				for _, r in rows do
					if BotTeam.roleFor(r.slot, N) == "setter" then
						passed += 1
					end
				end
			end
			expect.equal(passed, 6)
			-- direct: he in slot 1 (locked on its spot), the other human in slot 6 -> slot 5 sets
			local spot = AutoPositions.spotOf(AutoPositions.positionOf(1, 1, N))
			local roles = BotTeam.teamRoles(N, holders({ [HUMAN] = 1, [OTHER] = 6 }, { [HUMAN] = spot }, 1))
			expect.equal(roles[5], "setter")
			expect.equal(roles[1], AutoPositions.spotRole(spot))
			expect.equal(roles[6], "middle")
			-- all humans: no bot to set, no setter
			local all: { BotTeam.SlotHolder } = {}
			for slot = 1, N do
				table.insert(
					all,
					{ slot = slot, human = true, lockRole = if slot == 1 then "outside" else nil }
				)
			end
			local none = BotTeam.teamRoles(N, all)
			for slot = 1, N do
				expect.truthy(none[slot] ~= "setter", `slot {slot} sets with no bot on the team`)
			end
		end
	)

	test(
		"T-228: no lock -> the lineup roles exactly; a lock that didn't take and teams under 6 change nothing",
		function()
			for n = 1, 6 do
				local hs: { BotTeam.SlotHolder } = {}
				for slot = 1, n do
					table.insert(hs, { slot = slot, human = slot == 2 })
				end
				local roles = BotTeam.teamRoles(n, hs)
				for slot = 1, n do
					expect.equal(roles[slot], BotTeam.roleFor(slot, n))
				end
				-- a team under 6 ignores a lock role (AutoPositions.lockedSlot gives none there anyway)
				if n < 6 then
					hs[1] = { slot = 1, human = true, lockRole = "outside" }
					local r2 = BotTeam.teamRoles(n, hs)
					expect.equal(r2[1], BotTeam.roleFor(1, n))
				end
			end
			-- locked on spot 1, but another player holds it (he plays unlocked in another slot): lineup roles
			local roles = BotTeam.teamRoles(N, holders({ [HUMAN] = 3 }, { [HUMAN] = 1 }, 1))
			expect.equal(AutoPositions.lockedSlot(1, N, 1) ~= 3, true)
			for slot = 1, N do
				expect.equal(roles[slot], BotTeam.roleFor(slot, N))
			end
		end
	)

	test("T-228: the bots' setter offers him as his lock's attack option (captured 6v6 worlds)", function()
		local worlds, offered, changed, wrong = 0, 0, 0, 0
		for _, c in capture() do
			for _, b in c.w.bots do
				if b.team ~= c.team or b.id == c.setter or b.busy or b.airborne or b.position == nil then
					continue
				end
				local position = b.position :: number
				local spot = AutoPositions.spotOf(position)
				local w = deepCopy(c.w) :: BotBrain.World
				local hs: { BotTeam.SlotHolder } = {}
				local me: BotBrain.BotView? = nil
				for _, x in w.bots do
					if x.team == c.team then
						local mine = x.id == b.id
						table.insert(hs, {
							slot = x.slot,
							human = mine,
							lockRole = if mine then AutoPositions.spotRole(spot) else nil,
						})
						if mine then
							me = x
						end
					end
				end
				local roles = BotTeam.teamRoles(N, hs)
				for _, x in w.bots do
					if x.team == c.team then
						x.role = roles[x.slot]
					end
				end
				local h = me :: BotBrain.BotView
				h.human = true
				w.call = nil
				local audit: any = {}
				w.setAudit = audit
				BotBrain.assign(w, c.team, never)
				worlds += 1
				local want = BotTeam.attackOption(AutoPositions.spotRole(spot) :: string, position)
				local lineup = BotTeam.attackOption(BotTeam.roleFor(b.slot, N), position)
				for _, o in audit.options or {} do
					if o.hitter == h.id then
						offered += 1
						if o.option ~= want then
							wrong += 1
						elseif o.option ~= lineup then
							changed += 1
						end
					end
				end
			end
		end
		print(
			`[SpotLockRoles] captured: {worlds} worlds, offered {offered}, as his lock's option not his lineup's {changed}, wrong {wrong}`
		)
		expect.truthy(worlds > 0, "no captured worlds")
		expect.truthy(offered > 0, "never offered")
		expect.truthy(changed > 0, "the lock never changed his option")
		expect.equal(wrong, 0)
	end)

	test("T-228 mutant: the setter not moved -> the one-setter row fails", function()
		local caught = 0
		for spot = 1, 6 do
			local _, fails = rotations(spot, false, { moveSetter = false })
			if #fails > 0 then
				caught += 1
			end
		end
		expect.equal(caught, 6)
	end)
end
