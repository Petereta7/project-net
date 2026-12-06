--!strict
-- AutoPositions (T-132 slice 1, server part): auto positions 1-6 and the owner's spot lock (T-224, replaced the role lock).
--   * the spot table for both sides (side B = side A turned about the centre; back row 1 / 6 / 5 right to left, front
--     row 2 / 3 / 4), the serving team's spot 1 behind its baseline, teams under 6 on their base spots;
--   * rotation: position <-> slot are inverses; a side-out moves every player one place clockwise (2 -> 1, 1 -> 6);
--   * T-224: the picker's spot -> real position map (1 2 3 front row left to right, 4 5 6 back row; 6 = real 1) + the
--     reversed-map mutant; assign: no lock = R-056's lineup; a lock on each of the six spots x 6 rotations stands on its
--     spot, six distinct spots filled, the others' slots kept (the one it bumps takes its old slot); a lock on 6 serves
--     every time, any other never; two locks both hold; the same spot twice -> the second plays unlocked (and
--     RoleRules.spotHolder refuses it); teams under 6 ignore it; stable; mutants (no swap -> two on one spot; lock
--     ignored -> off its spot);
--   * the owner's spotlock command: good / malformed payloads (RoleRules.parseCommand); source wiring (RoleService
--     owner-only path, spot_taken refusal, lock kept by UserId across a leave, BotService's roster through assign);
--   * A-213: spotRole (a locked player's role = his spot's column, never setter; nil for junk) + 3 mutants.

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

-- The real position each lineup slot 1..6 stands on (humans from `slots`, Mates in the rest). `ghost` = the no-swap
-- mutant: that human is moved to `spot`'s real position but keeps its slot, so the slot's other body is not moved.
local function standing(
	slots: { [number]: number },
	s: number,
	ghost: { id: number, spot: number }?
): { number }
	local out: { number } = {}
	for slot = 1, 6 do
		table.insert(out, AutoPositions.position(slot, s, 6))
	end
	if ghost then
		table.insert(out, AutoPositions.realOf(ghost.spot)) -- the human on its spot ...
		out[slots[ghost.id]] = AutoPositions.position(slots[ghost.id], s, 6) -- ... and its slot still filled by a Mate
	end
	return out
end

local function distinct(list: { number }): boolean
	local seen: { [number]: boolean } = {}
	for _, v in list do
		if seen[v] then
			return false
		end
		seen[v] = true
	end
	return true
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

	test(
		"T-224: the picker's spots -> real positions (1 2 3 front row left to right at the net, 4 5 6 back row)",
		function()
			local want = { 4, 3, 2, 5, 6, 1 }
			local S = Config.Match.Spots
			-- the map's meaning, checked against the spot table: rows by depth, left to right by r (+ = the team's right)
			local function means(map: { number }): boolean
				for k = 1, 6 do
					local front = k <= 3
					if BotTeam.isFront(map[k]) ~= front then
						return false
					end
				end
				for _, row in { { 1, 2, 3 }, { 4, 5, 6 } } do
					if not (S[map[row[1]]].r < S[map[row[2]]].r and S[map[row[2]]].r < S[map[row[3]]].r) then
						return false
					end
				end
				return map[6] == 1 -- the server's spot is the picker's 6 (back-right)
			end
			for k = 1, 6 do
				expect.equal(AutoPositions.realOf(k), want[k], `spot {k}`)
				expect.equal(AutoPositions.spotOf(want[k]), k, `inverse {k}`)
				expect.equal(RoleRules.SPOT_TO_REAL[k], want[k], "one map")
			end
			expect.truthy(means(RoleRules.SPOT_TO_REAL :: any), "the map reads as the human's drawing")
			-- mutant: the label map reversed -> the meaning row fails
			local reversed = {}
			for k = 1, 6 do
				reversed[k] = want[7 - k]
			end
			expect.truthy(not means(reversed), "mutation (reversed map) caught")
			-- lockedSlot: the slot on the spot this rotation; nil for no lock, junk, teams under 6
			for s = 1, 6 do
				for k = 1, 6 do
					local slot = AutoPositions.lockedSlot(k, 6, s) :: number
					expect.equal(AutoPositions.position(slot, s, 6), want[k], `s {s} spot {k}`)
				end
			end
			expect.equal(AutoPositions.lockedSlot(nil, 6, 1), nil, "no lock")
			expect.equal(AutoPositions.lockedSlot(7, 6, 1), nil, "spot 7")
			expect.equal(AutoPositions.lockedSlot(2.5, 6, 1), nil, "spot 2.5")
			for n = 1, 5 do
				expect.equal(AutoPositions.lockedSlot(1, n, 1), nil, `{n}v{n}: no 1-6 table`)
			end
		end
	)

	test(
		"T-224: assign — a lock on each spot x 6 rotations holds its spot, six spots filled, the others kept + mutants",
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
			local ghostCaught, ignoreCaught = false, false
			for spot = 1, 6 do
				for _, withMate in { false, true } do
					-- H (id 1) locked on `spot`; U (id 2) an unlocked human who joined first (slot 2) when withMate.
					-- 6 side-outs for the humans' team, then the set swap (SideSwap.exchange) and 6 more.
					local hs: { AutoPositions.Human } = {}
					if withMate then
						table.insert(hs, { id = 2, slot = 2, lock = nil })
					end
					table.insert(hs, { id = 1, slot = 0, lock = spot })
					local serverIdx = { A = 1, B = 4 }
					local team = "A"
					for step = 0, 12 do
						if step == 6 then
							serverIdx = SideSwap.exchange(serverIdx)
							team = "B"
						end
						local s = serverIdx[team]
						local before: { [number]: number } = {}
						for _, h in hs do
							before[h.id] = h.slot
						end
						local got = AutoPositions.assign(hs, 6, s)
						local tag = `spot {spot} mate {withMate} step {step}`
						expect.equal(
							AutoPositions.position(got[1], s, 6),
							AutoPositions.realOf(spot),
							`{tag}: on his spot`
						)
						expect.truthy(distinct(standing(got, s)), `{tag}: six distinct spots`)
						expect.equal(
							AutoPositions.isServer(got[1], s, 6, true),
							spot == 6,
							`{tag}: serves only when locked on 6`
						)
						if withMate then
							expect.truthy(got[2] ~= got[1], `{tag}: own slots`)
							-- the others' order: U keeps its slot unless H took it, then U takes the slot H left
							if before[2] == got[1] and before[1] > 0 then
								expect.equal(
									got[2],
									before[1],
									`{tag}: the bumped one takes H's old slot (the swap)`
								)
							elseif before[2] == got[1] then
								-- H's first rally (no old slot): the bumped one takes R-056's next free slot
								expect.equal(
									got[2],
									PracticeMath.nextHumanSlot(6, { [got[1]] = true }),
									`{tag}: bumped by a joiner`
								)
							else
								expect.equal(got[2], before[2], `{tag}: U kept its slot`)
							end
						end
						-- stable: the same call again moves nobody
						for _, h in hs do
							h.slot = got[h.id]
						end
						local again = AutoPositions.assign(hs, 6, s)
						for _, h in hs do
							expect.equal(again[h.id], h.slot, `{tag}: stable {h.id}`)
						end
						-- mutant 1, no swap: H stands on its spot without taking that slot -> two bodies on one spot
						if
							before[1] > 0
							and AutoPositions.position(before[1], s, 6) ~= AutoPositions.realOf(spot)
							and not distinct(standing(before, s, { id = 1, spot = spot }))
						then
							ghostCaught = true
						end
						-- mutant 2, the lock ignored -> H off its spot somewhere
						local m = AutoPositions.assign(hs, 6, s % 6 + 1, { locks = false })
						if AutoPositions.position(m[1], s % 6 + 1, 6) ~= AutoPositions.realOf(spot) then
							ignoreCaught = true
						end
						serverIdx[team] = s % 6 + 1 -- a side-out for the humans' team
					end
				end
			end
			expect.truthy(ghostCaught, "mutation (no swap: two on one spot) caught")
			expect.truthy(ignoreCaught, "mutation (lock ignored) caught")
		end
	)

	test(
		"T-224: assign — two locks hold, the same spot twice, teams under 6, more humans than slots",
		function()
			-- two locks on different spots (1 front-left, 6 back-right) both hold through 6 rotations
			local hs: { AutoPositions.Human } = {
				{ id = 1, slot = 0, lock = 1 },
				{ id = 2, slot = 0, lock = 6 },
			}
			for s = 1, 6 do
				local got = AutoPositions.assign(hs, 6, s)
				expect.equal(AutoPositions.position(got[1], s, 6), 4, `s {s}: 1 on front-left`)
				expect.equal(AutoPositions.position(got[2], s, 6), 1, `s {s}: 6 on back-right`)
				expect.truthy(AutoPositions.isServer(got[2], s, 6, true), `s {s}: 6 serves`)
				expect.truthy(not AutoPositions.isServer(got[1], s, 6, true), `s {s}: 1 never serves`)
				for _, h in hs do
					h.slot = got[h.id]
				end
			end
			-- the same spot twice (a rejoin past the server's refusal): the first in join order holds it, the second
			-- plays unlocked (R-056's next slot)
			local got = AutoPositions.assign({
				{ id = 1, slot = 0, lock = 3 },
				{ id = 2, slot = 0, lock = 3 },
			}, 6, 1)
			expect.equal(AutoPositions.position(got[1], 1, 6), 2, "first on front-right")
			expect.truthy(got[2] ~= got[1], "the second elsewhere")
			-- the server's refusal: one present player per spot
			local locks = { [1] = 3, [5] = 4 }
			expect.equal(RoleRules.spotHolder(locks, { 1, 2 }, 2, 3), 1, "spot 3 is user 1's")
			expect.equal(RoleRules.spotHolder(locks, { 1, 2 }, 1, 3), nil, "re-locking your own spot")
			expect.equal(
				RoleRules.spotHolder(locks, { 1, 2 }, 2, 4),
				nil,
				"a lock of a player who left blocks nobody"
			)
			expect.equal(RoleRules.spotHolder(locks, { 1, 2 }, 2, 5), nil, "a free spot")
			-- teams under 6: a lock does nothing (R-056's lineup)
			for n = 1, 5 do
				local small = AutoPositions.assign({ { id = 1, slot = 0, lock = 2 } }, n, 1)
				expect.equal(small[1], PracticeMath.lineup(1, n).humans[1], `{n}v{n}: lock ignored`)
			end
			-- 8 humans in 6v6 (2 past the team, R-056): slots 1..8 each once, the lock on its spot
			local list: { AutoPositions.Human } = {}
			for i = 1, 8 do
				table.insert(list, { id = i, slot = 0, lock = if i == 8 then 2 else nil })
			end
			got = AutoPositions.assign(list, 6, 1)
			local used: { [number]: boolean } = {}
			for i = 1, 8 do
				expect.truthy(not used[got[i]], "own slot")
				used[got[i]] = true
			end
			expect.equal(AutoPositions.position(got[8], 1, 6), 3, "the locked one on front-middle")
			for slot = 1, 8 do
				expect.truthy(used[slot], `slot {slot} used`)
			end
		end
	)

	test("T-224: the owner's spotlock command — exactly { kind = 'spotlock', userId, spot }", function()
		for spot = 1, 6 do
			local c: any, why = RoleRules.parseCommand({ kind = "spotlock", userId = 42, spot = spot })
			expect.equal(why, nil, `spot {spot}`)
			expect.equal(c.kind, "spotlock")
			expect.equal(c.userId, 42)
			expect.equal(c.spot, spot)
		end
		local c: any = RoleRules.parseCommand({ kind = "spotlock", userId = 42, spot = "none" })
		expect.equal(c.kind, "spotlock", "unlock")
		expect.equal(c.spot, nil, "none -> nil")
		local bad: { { any } } = {
			{ { kind = "spotlock", userId = 1, spot = 0 }, "spot" },
			{ { kind = "spotlock", userId = 1, spot = 7 }, "spot" },
			{ { kind = "spotlock", userId = 1, spot = 2.5 }, "spot" },
			{ { kind = "spotlock", userId = 1, spot = 0 / 0 }, "spot" },
			{ { kind = "spotlock", userId = 1, spot = math.huge }, "spot" },
			{ { kind = "spotlock", userId = 1, spot = "1" }, "spot" },
			{ { kind = "spotlock", userId = 1, spot = "OH" }, "spot" },
			{ { kind = "spotlock", userId = 1 }, "spot" },
			{ { kind = "spotlock", userId = 1.5, spot = 1 }, "user_id" },
			{ { kind = "spotlock", userId = 0 / 0, spot = 1 }, "user_id" },
			{ { kind = "spotlock", userId = "1", spot = 1 }, "user_id" },
			{ { kind = "spotlock", spot = 1 }, "user_id" },
			{ { kind = "spotlock", userId = 1, spot = 1, note = "x" }, "extra_key" },
			{ { kind = "spotlock", userId = 1, spot = 1, role = "S" }, "extra_key" },
			{ { kind = "spotlock", userId = 1, spot = 1, lock = true }, "extra_key" },
			{ setmetatable({ kind = "spotlock", userId = 1, spot = 1 }, {}), "metatable" },
			{ { kind = "rolelock", userId = 1, role = "S" }, "kind" }, -- T-132's role lock is gone
			{ { kind = "role", userId = 1, role = "Player", spot = 1 }, "extra_key" },
		}
		for i, case in bad do
			local cmd, reason = RoleRules.parseCommand(case[1])
			expect.equal(cmd, nil, `bad {i}`)
			expect.equal(reason, case[2], `bad {i}`)
		end
		expect.equal(AutoPositions.lockOf(4), 4, "attribute")
		expect.equal(AutoPositions.lockOf(nil), nil, "attribute nil")
		expect.equal(AutoPositions.lockOf("MB"), nil, "attribute junk (an old role lock)")
		expect.equal(AutoPositions.lockOf(9), nil, "attribute out of range")
		expect.equal(RoleRules.LOCK_ATTRIBUTE, "NetSpotLock", "the attribute name")
	end)

	test(
		"T-132 / T-224: source wiring — owner-only path, spot_taken, lock kept across a leave, roster through assign",
		function()
			local role = stripComments(fs.readFile("src/server/Services/RoleService.luau"))
			local cmd = role:match("local function onCommand%(.-\nend\n") or ""
			local ownerAt = cmd:find("OwnerService:IsOwner", 1, true)
			local lockAt = cmd:find("SetLock", 1, true)
			expect.truthy(
				ownerAt ~= nil and lockAt ~= nil and ownerAt < lockAt,
				"the owner check comes before SetLock"
			)
			local setLock = role:match("function RoleService:SetLock%(.-\nend\n") or ""
			local holderAt = setLock:find("RoleRules.spotHolder", 1, true)
			local writeAt = setLock:find("locks[userId] = spot", 1, true)
			expect.truthy(
				holderAt ~= nil and writeAt ~= nil and holderAt < writeAt,
				"T-224: one player per spot, checked before the lock is written"
			)
			expect.equal(role:find("rolelock", 1, true), nil, "T-224: no role-lock path left")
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
		"R-163 / T-224: a human bumped by a lock takes the slot the lock left (the swap) + mutation",
		function()
			-- P unlocked slot 2, Q unlocked slot 3, R locked on spot 5 (back-middle, real 6; joins with slot 0); 6 side-outs
			local function run(opts: { vacated: boolean? }?): (boolean, { number })
				local hs: { AutoPositions.Human } = {
					{ id = 1, slot = 2, lock = nil }, -- P
					{ id = 2, slot = 3, lock = nil }, -- Q
					{ id = 3, slot = 0, lock = 5 }, -- R
				}
				local swapped = true
				local qSlots: { number } = {}
				local s = 1
				for step = 0, 6 do
					local before = { hs[1].slot, hs[2].slot, hs[3].slot }
					local got = AutoPositions.assign(hs, 6, s, opts)
					for i, h in hs do
						h.slot = got[h.id]
						-- whoever R bumped takes R's old slot (when R had one), everyone else keeps theirs
						if
							i < 3
							and before[i] ~= got[h.id]
							and not (before[i] == got[3] and got[h.id] == before[3])
						then
							swapped = false
						end
					end
					table.insert(qSlots, got[2])
					expect.equal(AutoPositions.position(got[3], s, 6), 6, `step {step}: R on back-middle`)
					s = s % 6 + 1
				end
				return swapped, qSlots
			end
			local ok, qSlots = run(nil)
			expect.truthy(
				ok,
				`a bumped human takes the lock's old slot (Q slots {table.concat(qSlots, ",")})`
			)
			local mOk = run({ vacated = false })
			expect.truthy(not mOk, "mutation (no vacated preference) caught")
			-- a joiner (slot 0) is never handed the slot a lock left for the bumped one
			local got = AutoPositions.assign({
				{ id = 1, slot = 2, lock = nil },
				{ id = 2, slot = 4, lock = nil },
				{ id = 3, slot = 5, lock = nil },
				{ id = 4, slot = 0, lock = nil }, -- joiner: nextHumanSlot would give 3
				{ id = 5, slot = 3, lock = 6 }, -- locked on 6 (real 1 = slot 1 at serverSlot 1): leaves 3
				{ id = 6, slot = 1, lock = nil }, -- bumped from 1 -> takes 3
			}, 6, 1)
			expect.equal(got[5], 1, "the lock takes slot 1")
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
		"A-213: spotRole — a locked player plays his spot's column (outside / middle / opposite), never setter + mutants",
		function()
			local S = Config.Match.Spots
			-- the meaning, from the spot table: in each row (front 1 2 3, back 4 5 6) the spot with the smallest r (the team's
			-- left as it faces the net) is "outside", the middle r "middle", the largest r "opposite"
			local function means(roleOf: (number) -> string?): (boolean, string)
				for _, row in { { 1, 2, 3 }, { 4, 5, 6 } } do
					local byR = table.clone(row)
					table.sort(byR, function(a, b)
						return S[AutoPositions.realOf(a)].r < S[AutoPositions.realOf(b)].r
					end)
					for i, k in byR do
						local want = ({ "outside", "middle", "opposite" })[i]
						if roleOf(k) ~= want then
							return false, `spot {k}: {roleOf(k)} vs {want}`
						end
					end
				end
				return true, ""
			end
			local ok, why = means(AutoPositions.spotRole)
			expect.truthy(ok, `the roles read as the court: {why}`)
			local want = { "outside", "middle", "opposite", "outside", "middle", "opposite" }
			for k = 1, 6 do
				local role = AutoPositions.spotRole(k) :: string
				expect.equal(role, want[k], `spot {k}`)
				expect.truthy(role ~= "setter", `spot {k}: never the setter`)
				expect.truthy(table.find(BotTeam.LINEUP, role) ~= nil, `spot {k}: a lineup role name`)
				-- the setter's read of it: front row = that attack option; back row = the pipe for an outside, none otherwise
				local real = AutoPositions.realOf(k)
				local option = BotTeam.attackOption(role, real)
				if k <= 3 then
					expect.truthy(BotTeam.isFront(real), `spot {k} is front row`)
					expect.equal(option, role, `spot {k}: set as the {role}`)
				else
					expect.equal(option, if role == "outside" then "pipe" else nil, `spot {k}: back row`)
				end
			end
			-- the role is the spot's in every rotation: the slot it swaps into stands on the same real position each time
			for s = 1, 6 do
				for k = 1, 6 do
					local slot = AutoPositions.lockedSlot(k, 6, s) :: number
					expect.equal(
						AutoPositions.position(slot, s, 6),
						AutoPositions.realOf(k),
						`rotation {s} spot {k}`
					)
				end
			end
			-- no lock / junk -> nil (BotTeam then reads the slot's lineup role)
			for _, junk in { nil, 0, 7, 2.5, 0 / 0, "MB", "1", true, {} } :: { any } do
				expect.equal(AutoPositions.spotRole(junk), nil, `junk {tostring(junk)}`)
			end
			-- mutant 1: columns reversed (the team's right read as its left) -> the meaning row fails
			local m1 = means(function(k)
				return AutoPositions.SPOT_ROLES[3 - (k - 1) % 3]
			end)
			expect.truthy(not m1, "mutation (columns reversed) caught")
			-- mutant 2: the lineup role of the slot he swaps into (T-224's bug: a lock on 1 played whatever that slot was)
			for s = 1, 6 do
				local m2 = means(function(k)
					return BotTeam.LINEUP[AutoPositions.lockedSlot(k, 6, s) :: number]
				end)
				expect.truthy(not m2, `mutation (slot's lineup role, rotation {s}) caught`)
			end
			-- mutant 3: roles by row instead of column (1 2 3 / 4 5 6 read as outside / middle) -> caught
			local m3 = means(function(k)
				return AutoPositions.SPOT_ROLES[(k - 1) // 3 + 1]
			end)
			expect.truthy(not m3, "mutation (by row) caught")
		end
	)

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
