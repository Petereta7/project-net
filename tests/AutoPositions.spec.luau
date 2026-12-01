--!strict
-- AutoPositions (T-132 slice 1, server part): auto positions 1-6 and the owner's role lock.
--   * the spot table for both sides (side B = side A turned about the centre; back row 1 / 6 / 5 right to left, front
--     row 2 / 3 / 4), the serving team's spot 1 behind its baseline, teams under 6 on their base spots;
--   * rotation: position <-> slot are inverses; a side-out moves every player one place clockwise (2 -> 1, 1 -> 6);
--   * the position families (S 1, OH 2 / 5, MB 3 / 6, OPP 4, L = the back-row middle of this rotation; small teams);
--   * assign: with no lock = R-056's lineup (PracticeMath.lineup); a lock survives 12 rotations and the set swap
--     (SideSwap.exchange) in its family; the libero always in the back row; stable (a second call moves nobody);
--     two setters locked -> the second plays unlocked; more humans than slots; mutation (lock ignored -> caught);
--   * the owner's rolelock command: good / malformed payloads (RoleRules.parseCommand); source wiring (RoleService
--     owner-only path, lock kept by UserId across a leave, BotService's roster through AutoPositions.assign).

local fs = require("@lune/fs")

local AutoPositions = require("../src/shared/AutoPositions")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local PracticeMath = require("../src/shared/PracticeMath")
local RoleRules = require("../src/shared/RoleRules")
local SideSwap = require("../src/shared/SideSwap")
local expect = require("./expect")

local HL, HW = Court.halfLength(), Court.halfWidth()
local EPS = 1e-4 -- Vector3 is float32

local function near3(a: Vector3, b: Vector3, message: string)
	expect.truthy((a - b).Magnitude < EPS, `{message}: {a} vs {b}`)
end

local function stripComments(src: string): string
	src = src:gsub("%-%-%[(=*)%[.-%]%1%]", "")
	return (src:gsub("%-%-[^\n]*", ""))
end

-- assign with the lock dropped (the mutation: a lock that does nothing)
local function assignNoLock(humans: { AutoPositions.Human }, n: number, s: number): { [number]: number }
	local copy = {}
	for _, h in humans do
		table.insert(copy, { id = h.id, slot = h.slot, lock = nil })
	end
	return AutoPositions.assign(copy, n, s)
end

return function(test)
	test("T-132: the spot table on both sides (image AUTOS) + the server behind its baseline", function()
		local S = Config.Match.Spots
		for p = 1, 6 do
			local a = AutoPositions.spot(-1, p, false)
			local b = AutoPositions.spot(1, p, false)
			-- side A faces +X, its right is +Z: x = -frac * HL, z = +r * HW
			near3(a, Vector3.new(-S[p].x * HL, BotTeam.STANDING_Y, S[p].r * HW), `A {p}`)
			near3(b, Vector3.new(-a.X, a.Y, -a.Z), `B {p} = A {p} turned about the centre`)
			expect.truthy(Court.isIn(a) and Court.isIn(b), `spot {p} on the court`)
			expect.truthy(a.X < 0 and b.X > 0, `spot {p} on its own half`)
		end
		-- back row 1 / 6 / 5 right to left, front row 2 / 3 / 4 right to left (r: + = the team's right)
		for _, row in { { 1, 6, 5 }, { 2, 3, 4 } } do
			expect.truthy(S[row[1]].r > S[row[2]].r and S[row[2]].r > S[row[3]].r, "right to left")
			expect.equal(S[row[1]].x, S[row[3]].x, "one row depth")
		end
		expect.truthy(S[1].x > S[2].x, "back row behind the front row")
		expect.equal(S[1].r, S[2].r, "1 behind 2")
		expect.equal(S[5].r, S[4].r, "5 behind 4")
		for _, side in { -1, 1 } do
			local srv = AutoPositions.spot(side, 1, true)
			expect.near(math.abs(srv.X), HL + Config.Serve.BaselineGap, EPS, "server behind the baseline")
			expect.truthy(
				Court.behindBaseline(srv.X, if side < 0 then "A" else "B"),
				"behind its own baseline"
			)
			expect.near(srv.Z, AutoPositions.spot(side, 1, false).Z, EPS, "at spot 1's lateral")
			for p = 2, 6 do
				near3(
					AutoPositions.spot(side, p, true),
					AutoPositions.spot(side, p, false),
					"only 1 moves when serving"
				)
			end
		end
		-- teams under 6: base spots, the server still at the serve spot
		for _, n in { 1, 2, 3, 4, 5 } do
			for slot = 1, n do
				for s = 1, n do
					local p = AutoPositions.slotSpot(-1, slot, s, n, false)
					local base = BotBrain.baseSpot(-1, slot, n)
					near3(p, Vector3.new(base.X, BotTeam.STANDING_Y, base.Z), `{n}v{n} slot {slot}`)
					local serving = AutoPositions.slotSpot(-1, slot, s, n, true)
					if slot == s then
						expect.near(serving.X, -(HL + Config.Serve.BaselineGap), EPS, `{n}v{n} server`)
					else
						near3(serving, p, `{n}v{n} non-server`)
					end
				end
			end
		end
	end)

	test(
		"T-132: rotation — position / slotAt inverses; a side-out moves everyone one place clockwise",
		function()
			for s = 1, 6 do
				local seen: { [number]: boolean } = {}
				for slot = 1, 6 do
					local p = AutoPositions.position(slot, s, 6)
					expect.equal(AutoPositions.slotAt(p, s, 6), slot, `s {s} slot {slot}`)
					seen[p] = true
					local nextS = s % 6 + 1 -- the side-out: the next slot serves (BotService serverIdx)
					local q = AutoPositions.position(slot, nextS, 6)
					expect.equal(q, if p == 1 then 6 else p - 1, `clockwise: {p} -> {q}`)
				end
				for p = 1, 6 do
					expect.truthy(seen[p], `s {s}: position {p} filled once`)
				end
				expect.equal(AutoPositions.slotAt(1, s, 6), s, "the server slot is in position 1")
			end
			-- 6v6 slotSpot = the table spot of the slot's position (rotation-aware), server at the serve spot
			for s = 1, 6 do
				for slot = 1, 6 do
					local p = AutoPositions.position(slot, s, 6)
					near3(
						AutoPositions.slotSpot(1, slot, s, 6, false),
						AutoPositions.spot(1, p, false),
						"slotSpot"
					)
					near3(
						AutoPositions.slotSpot(1, slot, s, 6, true),
						AutoPositions.spot(1, p, true),
						"slotSpot serving"
					)
				end
			end
			-- a slot past the team (R-056: more humans than slots) stands where its role slot does
			near3(
				AutoPositions.slotSpot(-1, 8, 1, 6, false),
				AutoPositions.slotSpot(-1, 2, 1, 6, false),
				"slot 8 = slot 2"
			)
		end
	)

	test("T-132: position families (S / OH / MB / OPP / L) for 6v6 and smaller teams", function()
		for s = 1, 6 do
			expect.equal(table.concat(AutoPositions.familySlots("S", 6, s), ","), "1", "S")
			expect.equal(table.concat(AutoPositions.familySlots("OH", 6, s), ","), "2,5", "OH")
			expect.equal(table.concat(AutoPositions.familySlots("MB", 6, s), ","), "3,6", "MB")
			expect.equal(table.concat(AutoPositions.familySlots("OPP", 6, s), ","), "4", "OPP")
			local l = AutoPositions.familySlots("L", 6, s)
			expect.equal(#l, 1, `s {s}: exactly one back-row middle`)
			expect.truthy(l[1] == 3 or l[1] == 6, "a middle slot")
			expect.equal(
				BotTeam.isFront(AutoPositions.position(l[1], s, 6)),
				false,
				`s {s}: the libero is back row`
			)
		end
		expect.equal(table.concat(AutoPositions.familySlots("S", 3, 1), ","), "1", "3v3 S")
		expect.equal(
			table.concat(AutoPositions.familySlots("OH", 3, 1), ","),
			"2",
			"3v3 OH = the hitter slot"
		)
		expect.equal(
			table.concat(AutoPositions.familySlots("OPP", 5, 1), ","),
			"2,5",
			"5v5 OPP = the hitter slots"
		)
		expect.equal(table.concat(AutoPositions.familySlots("MB", 5, 1), ","), "3,4", "5v5 MB = def")
		expect.equal(table.concat(AutoPositions.familySlots("L", 4, 2), ","), "3,4", "4v4 L = def")
		expect.equal(#AutoPositions.familySlots("MB", 1, 1), 0, "1v1 has no MB slot")
	end)

	test(
		"T-132: assign — no lock = R-056's lineup; locks hold through 12 rotations and the set swap + mutation",
		function()
			-- no lock: the same slots PracticeMath.lineup gives, for every team size and 0..n+1 humans
			for n = 1, 6 do
				for k = 0, n + 1 do
					local list: { AutoPositions.Human } = {}
					for i = 1, k do
						table.insert(list, { id = i, slot = 0, lock = nil })
					end
					local got = AutoPositions.assign(list, n, 1)
					local want = PracticeMath.lineup(k, n).humans
					for i = 1, k do
						expect.equal(got[i], want[i], `{n}v{n} human {i} of {k}`)
					end
				end
			end
			-- 3 humans in 6v6: A locked OH (first join, unlocked default would be slot 2 -> keeps it), B locked S, C
			-- locked L; plus D unlocked. Play 12 side-outs; between sets 1 and 2 the swap exchanges serverIdx.
			local humans: { AutoPositions.Human } = {
				{ id = 10, slot = 0, lock = "MB" },
				{ id = 11, slot = 0, lock = "S" },
				{ id = 12, slot = 0, lock = "L" },
				{ id = 13, slot = 0, lock = nil },
			}
			local serverIdx = { A = 1, B = 4 }
			local team = "A"
			local mutantCaught = false
			local mutant: { AutoPositions.Human } = {}
			for _, h in humans do
				table.insert(mutant, table.clone(h))
			end
			for step = 0, 12 do
				if step == 6 then
					serverIdx = SideSwap.exchange(serverIdx) -- the set swap: the humans' rotation moves to side B
					team = "B"
				end
				local s = serverIdx[team]
				local got = AutoPositions.assign(humans, 6, s)
				local used: { [number]: boolean } = {}
				for _, h in humans do
					local slot = got[h.id]
					expect.truthy(slot ~= nil and not used[slot], `step {step}: {h.id} has its own slot`)
					used[slot] = true
					if h.lock then
						expect.truthy(
							table.find(AutoPositions.familySlots(h.lock, 6, s), slot) ~= nil,
							`step {step}: {h.id} locked {h.lock} in slot {slot}`
						)
					end
					h.slot = slot
				end
				expect.equal(BotTeam.roleFor(got[11], 6), "setter", "the locked setter sets")
				expect.equal(
					BotTeam.isFront(AutoPositions.position(got[12], s, 6)),
					false,
					`step {step}: libero back row`
				)
				expect.truthy(
					got[10] ~= got[12] and BotTeam.roleFor(got[10], 6) == "middle",
					"MB and L share the middles"
				)
				-- stable: the same call again moves nobody
				local again = AutoPositions.assign(humans, 6, s)
				for _, h in humans do
					expect.equal(again[h.id], h.slot, `step {step}: stable {h.id}`)
				end
				-- mutation: the lock ignored (the mutant keeps its own slots from rally to rally) -> the libero ends in
				-- the front row or the setter off slot 1 somewhere
				local m = assignNoLock(mutant, 6, s)
				for _, h in mutant do
					h.slot = m[h.id]
				end
				if
					BotTeam.isFront(AutoPositions.position(m[12], s, 6))
					or BotTeam.roleFor(m[11], 6) ~= "setter"
				then
					mutantCaught = true
				end
				serverIdx[team] = s % 6 + 1 -- a side-out for the humans' team
			end
			expect.truthy(mutantCaught, "mutation (lock ignored) caught")
			-- the fresh mutant start: S and L locks ignored -> human 11 takes slot 3, not the setter's
			local fresh = assignNoLock({
				{ id = 1, slot = 0, lock = "OH" },
				{ id = 2, slot = 0, lock = "S" },
			}, 6, 1)
			expect.truthy(BotTeam.roleFor(fresh[2], 6) ~= "setter", "mutant: the S lock does nothing")
		end
	)

	test(
		"T-132: assign — conflicts, a locked joiner bumps nobody it needn't, more humans than slots",
		function()
			-- two setters locked: the first (join order) sets, the second plays unlocked (R-056 order: slot 2)
			local got = AutoPositions.assign({
				{ id = 1, slot = 0, lock = "S" },
				{ id = 2, slot = 0, lock = "S" },
			}, 6, 1)
			expect.equal(got[1], 1, "first S")
			expect.equal(got[2], 2, "second S unlocked")
			-- an unlocked player already in slot 2; a joiner locked OH takes the other OH slot (5), nobody moves
			got = AutoPositions.assign({
				{ id = 1, slot = 2, lock = nil },
				{ id = 2, slot = 0, lock = "OH" },
			}, 6, 1)
			expect.equal(got[1], 2, "unlocked keeps 2")
			expect.equal(got[2], 5, "locked OH takes 5")
			-- both OH slots held by unlocked players; a new OH lock wins its family (locks go first), the bumped one moves
			got = AutoPositions.assign({
				{ id = 1, slot = 2, lock = nil },
				{ id = 2, slot = 5, lock = nil },
				{ id = 3, slot = 0, lock = "OH" },
			}, 6, 1)
			expect.equal(got[3], 2, "the lock takes the first free OH slot")
			expect.equal(got[2], 5, "the other unlocked keeps 5")
			expect.equal(got[1], 3, "the bumped one takes R-056's next (3)")
			-- a lock set on someone already in its family keeps the slot
			got = AutoPositions.assign({ { id = 1, slot = 5, lock = "OH" } }, 6, 3)
			expect.equal(got[1], 5, "already in the family")
			-- 8 humans in 6v6 (2 past the team, R-056): slots 1..8 each once, the locks in family
			local list: { AutoPositions.Human } = {}
			for i = 1, 8 do
				table.insert(list, { id = i, slot = 0, lock = if i == 8 then "OPP" else nil })
			end
			got = AutoPositions.assign(list, 6, 1)
			local used: { [number]: boolean } = {}
			for i = 1, 8 do
				expect.truthy(not used[got[i]], "own slot")
				used[got[i]] = true
			end
			expect.equal(got[8], 4, "the locked OPP took 4 first")
			for slot = 1, 8 do
				expect.truthy(used[slot], `slot {slot} used`)
			end
		end
	)

	test("T-132: the owner's rolelock command — exactly { kind = 'rolelock', userId, role }", function()
		for _, role in { "S", "OH", "MB", "OPP", "L" } do
			local c: any, why = RoleRules.parseCommand({ kind = "rolelock", userId = 42, role = role })
			expect.equal(why, nil, role)
			expect.equal(c.kind, "rolelock")
			expect.equal(c.userId, 42)
			expect.equal(c.role, role)
			expect.truthy(AutoPositions.isRole(role), "the same role list")
		end
		local c: any = RoleRules.parseCommand({ kind = "rolelock", userId = 42, role = "none" })
		expect.equal(c.kind, "rolelock", "unlock")
		expect.equal(c.role, nil, "none -> nil")
		expect.equal(#AutoPositions.ROLES, #RoleRules.LOCK_ROLES, "one role list")
		local bad: { { any } } = {
			{ { kind = "rolelock", userId = 1, role = "oh" }, "role" },
			{ { kind = "rolelock", userId = 1, role = "Libero" }, "role" },
			{ { kind = "rolelock", userId = 1, role = "Player" }, "role" },
			{ { kind = "rolelock", userId = 1, role = 3 }, "role" },
			{ { kind = "rolelock", userId = 1 }, "role" },
			{ { kind = "rolelock", userId = 1.5, role = "S" }, "user_id" },
			{ { kind = "rolelock", userId = 0 / 0, role = "S" }, "user_id" },
			{ { kind = "rolelock", userId = "1", role = "S" }, "user_id" },
			{ { kind = "rolelock", role = "S" }, "user_id" },
			{ { kind = "rolelock", userId = 1, role = "S", note = "x" }, "extra_key" },
			{ { kind = "rolelock", userId = 1, role = "S", lock = true }, "extra_key" },
			{ setmetatable({ kind = "rolelock", userId = 1, role = "S" }, {}), "metatable" },
			{ { kind = "RoleLock", userId = 1, role = "S" }, "kind" },
		}
		for i, case in bad do
			local cmd, reason = RoleRules.parseCommand(case[1])
			expect.equal(cmd, nil, `bad {i}`)
			expect.equal(reason, case[2], `bad {i}`)
		end
		expect.equal(AutoPositions.lockOf("MB"), "MB", "attribute")
		expect.equal(AutoPositions.lockOf(nil), nil, "attribute nil")
		expect.equal(AutoPositions.lockOf("none"), nil, "attribute junk")
	end)

	test(
		"T-132: source wiring — owner-only path, lock kept across a leave, roster through assign",
		function()
			local role = stripComments(fs.readFile("src/server/Services/RoleService.luau"))
			local cmd = role:match("local function onCommand%(.-\nend\n") or ""
			local ownerAt = cmd:find("OwnerService:IsOwner", 1, true)
			local lockAt = cmd:find("SetLock", 1, true)
			expect.truthy(
				ownerAt ~= nil and lockAt ~= nil and ownerAt < lockAt,
				"the owner check comes before SetLock"
			)
			local leave = role:match("PlayerRemoving:Connect%(function.-\n\tend%)") or ""
			expect.truthy(#leave > 0, "found the leave handler")
			expect.equal(leave:find("locks", 1, true), nil, "a leave keeps the lock (server lifetime)")
			local join = role:match("local function onJoin%(.-\nend\n") or ""
			expect.truthy(
				join:find("locks[player.UserId]", 1, true) ~= nil,
				"a rejoin gets its lock attribute back"
			)
			local bots = stripComments(fs.readFile("src/server/Services/BotService.luau"))
			local roster = bots:match("local function reconcileRoster%(.-\nend\n") or ""
			expect.truthy(roster:find("AutoPositions.assign", 1, true) ~= nil, "the roster honours the locks")
			expect.truthy(roster:find("RoleService:LockOf", 1, true) ~= nil, "it reads the server's locks")
			expect.equal(roster:find("nextHumanSlot", 1, true), nil, "no second slot rule beside assign")
		end
	)

	test(
		"R-163: a human bumped by a lock takes the slot the lock left (libero swapping middles) + mutation",
		function()
			-- P unlocked slot 2, Q unlocked slot 3, R locked L (joins with slot 0); 6 side-outs from serverSlot 1
			local function run(opts: { vacated: boolean? }?): (boolean, boolean, { number })
				local hs: { AutoPositions.Human } = {
					{ id = 1, slot = 2, lock = nil }, -- P
					{ id = 2, slot = 3, lock = nil }, -- Q
					{ id = 3, slot = 0, lock = "L" }, -- R
				}
				local ok, pStill = true, true
				local qSlots: { number } = {}
				local s = 1
				for step = 0, 6 do
					local got = AutoPositions.assign(hs, 6, s, opts)
					for _, h in hs do
						h.slot = got[h.id]
					end
					table.insert(qSlots, got[2])
					local qMiddle = BotTeam.roleFor(got[2], 6) == "middle"
					local qFront = BotTeam.isFront(AutoPositions.position(got[2], s, 6))
					local rBack = not BotTeam.isFront(AutoPositions.position(got[3], s, 6))
					if not (qMiddle and qFront and rBack) then
						ok = false
					end
					if got[1] ~= 2 then
						pStill = false
					end
					-- stable: a second call at the same rotation moves nobody
					local again = AutoPositions.assign(hs, 6, s, opts)
					for _, h in hs do
						expect.equal(again[h.id], h.slot, `step {step}: stable {h.id}`)
					end
					s = s % 6 + 1
				end
				return ok, pStill, qSlots
			end
			local ok, pStill, qSlots = run(nil)
			expect.truthy(
				ok,
				`Q always a front-row middle while R is the back-row one (Q slots {table.concat(qSlots, ",")})`
			)
			expect.truthy(pStill, "P never moves")
			-- the hand trace's step: serverSlot 3 -> R takes 3, Q gets 6 (the slot R left), not 4
			expect.equal(qSlots[3], 6, "serverSlot 3: Q takes the front-row middle R left")
			-- mutation: no vacated preference -> Q drifts to R-056's next slot (4, the opposite) and stays out of family
			local mOk, _, mSlots = run({ vacated = false })
			expect.truthy(not mOk, "mutation (no vacated preference) caught")
			expect.truthy(
				table.find(mSlots, 4) ~= nil,
				`mutant Q ends in slot 4 ({table.concat(mSlots, ",")})`
			)
			-- a joiner (slot 0) is never handed the slot a lock left for the bumped one
			local got = AutoPositions.assign({
				{ id = 1, slot = 2, lock = nil },
				{ id = 2, slot = 4, lock = nil },
				{ id = 3, slot = 5, lock = nil },
				{ id = 4, slot = 0, lock = nil }, -- joiner: nextHumanSlot would give 3
				{ id = 5, slot = 3, lock = "S" }, -- the S lock in slot 3 moves to 1, leaving 3
				{ id = 6, slot = 1, lock = nil }, -- bumped from 1 -> takes 3
			}, 6, 1)
			expect.equal(got[5], 1, "the S lock takes slot 1")
			expect.equal(got[6], 3, "the bumped holder takes the slot the lock left")
			expect.equal(got[4], 6, "the joiner takes the next free one")
		end
	)

	test(
		"T-132 slice 2: rally-start spots — the server left to the serve code, everyone else on its spot",
		function()
			for n = 1, 6 do
				for s = 1, n do
					for _, side in { -1, 1 } do
						for _, serving in { true, false } do
							local servers = 0
							for slot = 1, n + 2 do
								local spot = AutoPositions.rallySpot(side, slot, s, n, serving)
								local isServer = AutoPositions.isServer(slot, s, n, serving)
								expect.equal(spot == nil, isServer, `{n}v{n} s{s} side {side} slot {slot}`)
								if isServer then
									servers += 1
									expect.equal(slot, s, "the server is the slot in position 1")
								elseif spot then
									expect.truthy(spot.X * side > 0, `slot {slot} on its own half`)
									expect.truthy(Court.isIn(spot), `slot {slot} on the court`)
									local base =
										AutoPositions.slotSpot(side, slot, s, n, serving and slot <= n)
									if slot <= n then
										near3(spot, base, `slot {slot} = slotSpot`)
									else
										-- R-056 extra human: its role slot's spot line, further back, never on top of it
										expect.truthy(
											(
												math.abs(spot.X) >= math.abs(base.X)
												or math.abs(spot.X) >= HL - 1 - EPS
											) and spot.Z == base.Z,
											"extra: same line, deeper"
										)
										local other =
											AutoPositions.rallySpot(side, (slot - 1) % n + 1, s, n, serving)
										if other then
											expect.truthy(
												AutoPositions.moves(other, spot),
												"extra: not on its role slot"
											)
										end
									end
								end
							end
							expect.equal(
								servers,
								if serving then 1 else 0,
								"one server for the serving team only"
							)
						end
					end
				end
			end
			-- positionOf follows the rotation; extra slots play their role slot's position
			expect.equal(AutoPositions.positionOf(1, 1, 6), 1, "slot 1 serves at s1")
			expect.equal(AutoPositions.positionOf(7, 1, 6), 1, "slot 7 = slot 1's position")
			expect.equal(AutoPositions.positionOf(2, 2, 6), 1, "after a side-out slot 2 is in position 1")
			expect.truthy(not AutoPositions.isServer(7, 1, 6, true), "slot 7 never serves")
			-- moves: horizontal distance over MOVE_EPS only
			local a = Vector3.new(1, 3, 1)
			expect.truthy(
				not AutoPositions.moves(a, a + Vector3.new(0.3, 5, 0.3)),
				"0.42 studs + height: no move"
			)
			expect.truthy(AutoPositions.moves(a, a + Vector3.new(0.4, 0, 0.4)), "0.57 studs: move")
		end
	)

	test("T-132 slice 2: the fade payload, its malformed refusals and the fade curve", function()
		for p = 1, 6 do
			expect.equal(AutoPositions.readFade(AutoPositions.fadePayload(p)), p, `round trip {p}`)
		end
		local bad: { any } = {
			false,
			true,
			3,
			"3",
			{},
			{ position = 0 },
			{ position = 7 },
			{ position = 2.5 },
			{ position = 0 / 0 },
			{ position = math.huge },
			{ position = -math.huge },
			{ position = "2" },
			{ position = { 2 } },
		}
		expect.equal(AutoPositions.readFade(nil), nil, "malformed nil")
		for i, v in bad do
			expect.equal(AutoPositions.readFade(v), nil, `malformed {i}`)
		end
		local F = Config.Match.FadeTime
		expect.equal(F, 0.25, "Match.FadeTime 0.25 (A-121)")
		expect.equal(AutoPositions.fadeTransparency(0, F), 0, "black at the move")
		expect.truthy(math.abs(AutoPositions.fadeTransparency(F / 2, F) - 0.5) < 1e-9, "half way")
		expect.equal(AutoPositions.fadeTransparency(F, F), 1, "clear at FadeTime")
		expect.equal(AutoPositions.fadeTransparency(F * 4, F), 1, "stays clear")
		expect.equal(AutoPositions.fadeTransparency(-1, F), 0, "clamped below")
		expect.equal(AutoPositions.fadeTransparency(0, 0), 1, "FadeTime 0 = no fade")
		expect.equal(AutoPositions.fadeTransparency(0 / 0, F), 1, "NaN = clear")
		-- monotone and ends clear at 30 / 60 / 144 fps frames
		for _, fps in { 30, 60, 144 } do
			local prev = -1
			for k = 0, math.ceil(F * fps) + 1 do
				local v = AutoPositions.fadeTransparency(k / fps, F)
				expect.truthy(v >= prev, `{fps} fps monotone`)
				prev = v
			end
			expect.equal(prev, 1, `{fps} fps ends clear`)
		end
		-- TuneList: the owner can change the fade live; NetNames has the (reliable) remote
		local TuneList = require("../src/shared/TuneList")
		local found = false
		for _, e in TuneList.Entries do
			if e.path == "Match.FadeTime" then
				found = true
				expect.truthy(e.min == 0 and e.max >= F, "range covers 0 .. default")
			end
		end
		expect.truthy(found, "Match.FadeTime in TuneList")
		local NetNames = require("../src/shared/NetNames")
		expect.truthy(table.find(NetNames.Names, "AutoPosition") ~= nil, "AutoPosition remote")
		expect.truthy(not NetNames.isUnreliable("AutoPosition"), "reliable")
	end)

	test(
		"T-132 slice 2: source wiring — the rally start places everyone, the client fades, no sim change",
		function()
			local bots = stripComments(fs.readFile("src/server/Services/BotService.luau"))
			local rally = bots:match("local function startRally%(.-\nend\n") or ""
			expect.truthy(#rally > 0, "found startRally")
			local roster = rally:find("reconcileRoster()", 1, true)
			local place = rally:find("autoPlace(serving)", 1, true)
			local g = rally:find("local g = now()", 1, true)
			expect.truthy(
				roster ~= nil and place ~= nil and g ~= nil and roster < place and place < g,
				"autoPlace after the roster, before the serve"
			)
			expect.truthy(rally:find("fadeFor(h, slot)", 1, true) ~= nil, "the human server's move fades too")
			local auto = bots:match("local function autoPlace%(.-\nend\n") or ""
			expect.truthy(
				auto:find("Config.Match.AutoPositions", 1, true) ~= nil,
				"gated on Match.AutoPositions"
			)
			expect.truthy(auto:find("AutoPositions.rallySpot", 1, true) ~= nil, "spots from the pure table")
			expect.truthy(auto:find("PracticeService:Place", 1, true) ~= nil, "humans placed by the server")
			expect.truthy(auto:find("IsSpectating", 1, true) ~= nil, "spectators stay parked")
			expect.truthy(auto:find("landBot(b, g)", 1, true) ~= nil, "an airborne bot lands first")
			local fade = bots:match("local function fadeFor%(.-\nend\n") or ""
			expect.truthy(
				fade:find("Net.AutoPosition():FireClient(player", 1, true) ~= nil,
				"to the moved player only"
			)
			expect.equal(bots:find("AutoPosition():FireAllClients", 1, true), nil, "never to everyone")
			-- A-121 fold-in: the roster prints name the team, not the court side label
			expect.equal(bots:find("team A slot", 1, true), nil, "no 'team A slot' log text")
			expect.equal(bots:find("joins team A", 1, true), nil, "no 'joins team A' log text")
			local client = stripComments(fs.readFile("src/client/Controllers/AutoPositionController.luau"))
			expect.truthy(
				client:find("AutoPositions.readFade", 1, true) ~= nil,
				"the client checks the payload"
			)
			expect.truthy(
				client:find('Tune.get("Match.FadeTime")', 1, true) ~= nil,
				"fade time live from Tune"
			)
			expect.equal(client:find("InputController", 1, true), nil, "no input hold (A-121)")
			-- slice 2 changes no planner / sim code
			for _, path in { "tests/MatchSim.luau", "src/shared/BotBrain.luau", "src/shared/BotDriver.luau" } do
				expect.equal(fs.readFile(path):find("rallySpot", 1, true), nil, `{path} untouched`)
			end
		end
	)
end
