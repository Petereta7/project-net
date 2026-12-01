--!strict
-- TeamIntent (T-097 part 1): the team's intent board. The ordered auction, the reach gate, no double claims, yields,
-- CallDelay on plan changes only (never 2x for a conflict), hysteresis, locking at the hitter's commit, re-auction on a
-- new trajectory, humans as fixed claims, the cross-team guard, and 1000 random boards that settle. A-103 (b): a block
-- claim takes Bot.BlockStopShare of a cell, the rest stays open for one digger behind it (share 1 = slice 2b's claims).
-- A-114: stacked blocks: the k-th block on a cell takes p x (s_k - s_(k-1)) (s_2 = Bot.BlockStopShare2, a third takes
-- nothing), a dig under k blocks p x (1 - s_k); BlockStopShare2 = BlockStopShare = 38accc9's claims exactly.

local Tune = require("../src/shared/Tune")
local TeamIntent = require("../src/shared/TeamIntent")
local expect = require("./expect")

local TICK = 1 / 15

-- The lane cells of one attack (names for the rows; the board itself only knows indices).
local LINE, CROSS, CUT, TIP, DEEP, MID = 1, 2, 3, 4, 5, 6
local NAMES = { "line", "cross", "cut", "tip", "deep", "mid" }
local function scene(): TeamIntent.Snapshot
	local ps = { 0.25, 0.25, 0.2, 0.1, 0.12, 0.08 }
	local cells: { TeamIntent.Cell } = {}
	for i, p in ps do
		cells[i] = { cell = Vector3.new(10 + i, 0, i * 3 - 10), p = p }
	end
	return { cells = cells, contactAt = 1.0 }
end

local function everyCell(n: number, kind: TeamIntent.Kind?): { TeamIntent.Option }
	local out: { TeamIntent.Option } = {}
	for i = 1, n do
		out[i] = { key = `cover:{i}`, kind = kind or "cover", area = { i } }
	end
	return out
end

local function bot(id: number, arrival: number, options: { TeamIntent.Option }): TeamIntent.Member
	return { id = id, team = "A", arrival = arrival, options = options }
end

local function always(): boolean
	return true
end

local function board(snap: TeamIntent.Snapshot, traj: number?): TeamIntent.Board
	local b = TeamIntent.new("A")
	TeamIntent.beginAttack(b, traj or 1, snap)
	return b
end

-- Passes at TICK from t0 to t1 (inclusive); returns the claims after the last one.
local function run(
	b: TeamIntent.Board,
	members: { TeamIntent.Member },
	t0: number,
	t1: number,
	canCover: TeamIntent.CanCover,
	seed: number?
): { [number]: TeamIntent.Claim }
	local claims = {}
	local t = t0
	while t <= t1 + 1e-9 do
		claims = TeamIntent.pass(b, "A", members, t, canCover, seed)
		t += TICK
	end
	return claims
end

local function cellOf(c: TeamIntent.Claim?): string
	if c == nil or #c.area == 0 then
		return "base"
	end
	local names = {}
	for _, i in c.area do
		table.insert(names, NAMES[i] or tostring(i))
	end
	return table.concat(names, "+")
end

-- Minimal seeded RNG for the random boards.
local function lcg(seed: number): () -> number
	local s = seed % 2147483647
	if s <= 0 then
		s += 2147483646
	end
	return function(): number
		s = (s * 48271) % 2147483647
		return s / 2147483647
	end
end

return function(test)
	test(
		"two blockers on line + cross -> the defenders take cut / deep / tip; a block elsewhere moves them",
		function()
			local function defenders(): { TeamIntent.Member }
				return { bot(3, 0.5, everyCell(6)), bot(4, 0.6, everyCell(6)), bot(5, 0.7, everyCell(6)) }
			end
			local function play(shadowA: number, shadowB: number): { [number]: TeamIntent.Claim }
				local b = board(scene())
				local ms = defenders()
				table.insert(ms, bot(1, 0.2, { { key = "block:a", kind = "block", area = { shadowA } } }))
				table.insert(ms, bot(2, 0.25, { { key = "block:b", kind = "block", area = { shadowB } } }))
				return TeamIntent.pass(b, "A", ms, 0, always)
			end
			-- Share 1: a block takes its whole lane (the part 1 / slice 2b claims; A-103 (b)'s rows below).
			local c = Tune.withOverrides({ ["Bot.BlockStopShare"] = 1 }, play, LINE, CROSS)
			expect.equal(cellOf(c[1]), "line")
			expect.equal(cellOf(c[2]), "cross")
			expect.equal(cellOf(c[3]), "cut", "the earliest defender takes the biggest open lane")
			expect.equal(cellOf(c[4]), "deep")
			expect.equal(cellOf(c[5]), "tip")
			-- Same members, the block on cut + tip instead: the defenders move to line / cross / deep. Nothing is wired.
			local d = Tune.withOverrides({ ["Bot.BlockStopShare"] = 1 }, play, CUT, TIP)
			expect.equal(cellOf(d[3]), "line")
			expect.equal(cellOf(d[4]), "cross")
			expect.equal(cellOf(d[5]), "deep")
			for id = 3, 5 do
				for _, i in d[id].area do
					expect.truthy(i ~= CUT and i ~= TIP, `defender {id} sits on a blocked lane`)
				end
			end
		end
	)

	test(
		"A-103 (b): a lane under a block still draws a digger when its rest is the largest open; share 1 = today's claims",
		function()
			local function play(share: number): ({ [number]: TeamIntent.Claim }, TeamIntent.Board)
				return Tune.withOverrides({ ["Bot.BlockStopShare"] = share }, function()
					local b = board(scene())
					local ms =
						{ bot(3, 0.5, everyCell(6)), bot(4, 0.6, everyCell(6)), bot(5, 0.7, everyCell(6)) }
					table.insert(ms, bot(1, 0.2, { { key = "block:a", kind = "block", area = { LINE } } }))
					table.insert(ms, bot(2, 0.25, { { key = "block:b", kind = "block", area = { CROSS } } }))
					return TeamIntent.pass(b, "A", ms, 0, always), b
				end)
			end
			local share = 0.42
			local c, b = play(share)
			-- line / cross keep 0.25 x 0.58 = 0.145 each under the blocks; cut 0.2 is the largest open lane, then the
			-- line's rest beats deep 0.12, then the cross's rest (ties keep the option order).
			expect.equal(cellOf(c[1]), "line")
			expect.equal(cellOf(c[2]), "cross")
			expect.near(c[1].gain, 0.25 * share, 1e-9, "a block takes p x share")
			expect.equal(cellOf(c[3]), "cut")
			expect.equal(cellOf(c[4]), "line", "a digger behind the line block")
			expect.near(c[4].gain, 0.25 * (1 - share), 1e-9, "the digger takes the rest")
			expect.equal(cellOf(c[5]), "cross")
			local cov, over =
				Tune.withOverrides({ ["Bot.BlockStopShare"] = share }, TeamIntent.coverage, b, 0)
			expect.near(cov, 0.25 + 0.25 + 0.2, 1e-9, "block + digger = the whole lane")
			expect.equal(over, 0, "a block and one digger on a lane is no overlap")
			-- The mutation: share 1 gives slice 2b's claims (nobody digs behind a block).
			local d = play(1)
			expect.equal(cellOf(d[3]), "cut")
			expect.equal(cellOf(d[4]), "deep")
			expect.equal(cellOf(d[5]), "tip")
			expect.near(d[1].gain, 0.25, 1e-9)
		end
	)

	test(
		"A-103 (b): no second block on a lane, a dig ahead leaves no block share, a digger behind a block never yields",
		function()
			-- BlockStopShare2 = BlockStopShare: a second block adds nothing (38accc9; A-114's stacked takes are below).
			Tune.withOverrides({ ["Bot.BlockStopShare"] = 0.42, ["Bot.BlockStopShare2"] = 0.42 }, function()
				-- Two blockers on one lane: the second takes nothing there and falls to its other option.
				local b = board(scene())
				local ms = {
					bot(1, 0.2, { { key = "block:a", kind = "block", area = { LINE } } }),
					bot(2, 0.3, {
						{ key = "block:a", kind = "block", area = { LINE } },
						{ key = "block:c", kind = "block", area = { TIP } },
					}),
				}
				local c = TeamIntent.pass(b, "A", ms, 0, always)
				expect.equal(cellOf(c[2]), "tip")
				expect.near(c[2].gain, 0.1 * 0.42, 1e-9)
				-- A dig ahead takes the whole lane: a block behind it gets nothing of it.
				local b2 = board(scene())
				local c2 = TeamIntent.pass(b2, "A", {
					bot(3, 0.1, { { key = "cover:1", kind = "cover", area = { LINE } } }),
					bot(1, 0.2, { { key = "block:a", kind = "block", area = { LINE } } }),
				}, 0, always)
				expect.equal(cellOf(c2[1]), "base")
				-- A digger behind a block across many ticks: no yield, the claims stay.
				local b3 = board(scene())
				local ms3 = {
					bot(1, 0.2, { { key = "block:a", kind = "block", area = { LINE, CROSS } } }),
					bot(3, 0.5, { { key = "cover:1", kind = "cover", area = { LINE } } }),
				}
				local c3 = run(b3, ms3, 0, 1.0, always)
				expect.equal(cellOf(c3[1]), "line+cross")
				expect.equal(cellOf(c3[3]), "line")
				expect.equal(#b3.yields, 0)
			end)
		end
	)

	test(
		"A-114: stacked blocks: the 2nd block takes p x (s2 - s1), a 3rd nothing, a dig under two takes p x (1 - s2)",
		function()
			local s1, s2 = 0.42, 0.664
			Tune.withOverrides({ ["Bot.BlockStopShare"] = s1, ["Bot.BlockStopShare2"] = s2 }, function()
				local function blocker(id: number, arrival: number): TeamIntent.Member
					return bot(id, arrival, {
						{ key = "block:a", kind = "block", area = { LINE } },
						{ key = "block:c", kind = "block", area = { TIP } },
					})
				end
				local b = board(scene())
				local ms = {
					blocker(1, 0.2),
					blocker(2, 0.3),
					blocker(6, 0.35),
					bot(3, 0.5, { { key = "cover:1", kind = "cover", area = { LINE } } }),
				}
				local c = TeamIntent.pass(b, "A", ms, 0, always)
				expect.equal(cellOf(c[1]), "line")
				expect.near(c[1].gain, 0.25 * s1, 1e-9, "the first block takes p x s1")
				-- 0.25 x 0.244 = 0.061 > the tip's 0.1 x 0.42 = 0.042: the second blocker stacks on the line.
				expect.equal(cellOf(c[2]), "line", "a second block on the line")
				expect.near(c[2].gain, 0.25 * (s2 - s1), 1e-9, "the second block takes p x (s2 - s1)")
				expect.equal(cellOf(c[6]), "tip", "a third block on the line takes nothing")
				expect.near(c[6].gain, 0.1 * s1, 1e-9)
				expect.equal(cellOf(c[3]), "line", "a digger behind the double block")
				expect.near(c[3].gain, 0.25 * (1 - s2), 1e-9, "the dig under two blocks takes p x (1 - s2)")
				local cov, over = TeamIntent.coverage(b, 0)
				expect.near(
					cov,
					0.25 + 0.1 * s1,
					1e-9,
					"line: 2 blocks + a dig = the whole lane; tip: one block"
				)
				expect.equal(over, 0, "two blocks that both add are no overlap")
				-- Without the digger: the line counts s2 of its mass.
				local b2 = board(scene())
				TeamIntent.pass(b2, "A", { blocker(1, 0.2), blocker(2, 0.3) }, 0, always)
				local cov2, over2 = TeamIntent.coverage(b2, 0)
				expect.near(cov2, 0.25 * s2, 1e-9)
				expect.equal(over2, 0)
				-- s2 too small for the stack (0.25 x (s2 - s1) < the tip's 0.042): the second goes to the tip instead.
				local c3 = Tune.withOverrides({ ["Bot.BlockStopShare2"] = 0.55 }, function()
					return TeamIntent.pass(
						board(scene()),
						"A",
						{ blocker(1, 0.2), blocker(2, 0.3) },
						0,
						always
					)
				end)
				expect.equal(cellOf(c3[2]), "tip")
				-- A clamped s2 below s1 reads as s1 (a second block never undoes the first).
				local c4 = Tune.withOverrides({ ["Bot.BlockStopShare2"] = 0.1 }, function()
					return TeamIntent.pass(
						board(scene()),
						"A",
						{ blocker(1, 0.2), blocker(2, 0.3) },
						0,
						always
					)
				end)
				expect.equal(cellOf(c4[2]), "tip")
				expect.near(c4[1].gain, 0.25 * s1, 1e-9)
			end)
		end
	)

	test("A-114: the take table by k; three blocks on a lane are overlap", function()
		local s1, s2 = 0.42, 0.664
		local shares = { 0, s1, s2 }
		local p = 0.3
		-- { blocks ahead, dug ahead, kind, take }
		local rows: { { any } } = {
			{ 0, false, "block", p * s1 },
			{ 1, false, "block", p * (s2 - s1) },
			{ 2, false, "block", 0 },
			{ 3, false, "block", 0 },
			{ 0, false, "cover", p },
			{ 1, false, "cover", p * (1 - s1) },
			{ 2, false, "cover", p * (1 - s2) },
			{ 3, false, "cover", p * (1 - s2) },
			{ 0, true, "block", 0 },
			{ 2, true, "cover", 0 },
		}
		for _, r in rows do
			local got = TeamIntent.takeOf(r[1], r[2], p, r[3], shares)
			expect.near(got, r[4], 1e-12, `take: {r[1]} blocks, dug {r[2]}, {r[3]}`)
		end
		Tune.withOverrides({ ["Bot.BlockStopShare"] = s1, ["Bot.BlockStopShare2"] = s2 }, function()
			local b = board(scene())
			local function only(id: number, arrival: number): TeamIntent.Member
				local o: TeamIntent.Option = { key = "block:a", kind = "block", area = { LINE } }
				local m = bot(id, arrival, { o })
				-- A human's claim is posted as is (bots fill around it), so three humans put three blocks on the line.
				m.human = true
				m.claim = o
				return m
			end
			TeamIntent.pass(b, "A", { only(1, 0.1), only(2, 0.2), only(6, 0.3) }, 0, always)
			local cov, over = TeamIntent.coverage(b, 0)
			expect.near(cov, 0.25 * s2, 1e-9, "three blocks stop s2, not more")
			expect.near(over, 1, 1e-9, "the third block adds nothing: overlap")
		end)
	end)

	test(
		"A-114 mutation: BlockStopShare2 = BlockStopShare reproduces 38accc9's takes and claims exactly",
		function()
			-- 38accc9's take: a dig ahead -> 0; a block: p x s1 on a cell no block holds, else 0; a dig: p x (1 - s1) under
			-- any block, else p.
			local function old(blocks: number, dug: boolean, p: number, kind: string, s1: number): number
				if dug then
					return 0
				end
				if kind == "block" then
					return if blocks > 0 then 0 else p * s1
				end
				return if blocks > 0 then p * (1 - s1) else p
			end
			local rnd = lcg(114)
			for _ = 1, 2000 do
				local s1 = rnd()
				local p = rnd()
				local blocks = math.floor(rnd() * 4)
				local dug = rnd() < 0.3
				local kind: TeamIntent.Kind = if rnd() < 0.5 then "block" else "cover"
				local got = TeamIntent.takeOf(blocks, dug, p, kind, { 0, s1, s1 })
				expect.near(got, old(blocks, dug, p, kind, s1), 1e-12)
			end
			-- Whole boards: random members (block + cover options on random lanes); s2 below s1 clamps to s1, so it gives
			-- the same claims as s2 = s1; and with s2 > s1 at least one board differs (the rows see the stack).
			local differs = 0
			for seed = 1, 200 do
				local function members(): { TeamIntent.Member }
					local r2 = lcg(seed * 7 + 1)
					local ms: { TeamIntent.Member } = {}
					for id = 1, 6 do
						local opts: { TeamIntent.Option } = {}
						for k = 1, 3 do
							local kind: TeamIntent.Kind = if r2() < 0.5 then "block" else "cover"
							local area = { 1 + math.floor(r2() * 6), 1 + math.floor(r2() * 6) }
							table.insert(opts, { key = `{kind}:{k}`, kind = kind, area = area })
						end
						table.insert(ms, bot(id, r2(), opts))
					end
					return ms
				end
				local s1 = 0.2 + 0.6 * lcg(seed)()
				local function claimsAt(s2: number): string
					return Tune.withOverrides(
						{ ["Bot.BlockStopShare"] = s1, ["Bot.BlockStopShare2"] = s2 },
						function()
							local c = TeamIntent.pass(board(scene()), "A", members(), 0, always, seed)
							local out = {}
							for id = 1, 6 do
								table.insert(out, `{id}:{if c[id] then c[id].key else "-"}:{cellOf(c[id])}`)
							end
							return table.concat(out, " ")
						end
					)
				end
				local base = claimsAt(s1)
				expect.equal(claimsAt(0), base, `seed {seed}`)
				if claimsAt(1) ~= base then
					differs += 1
				end
			end
			expect.truthy(differs > 0, "s2 = 1 never changed a random board")
		end
	)

	test(
		"the block itself is decided by marginal gain: two blockers take the two biggest lanes, the rest fill",
		function()
			local b = board(scene())
			local blockOpts: { TeamIntent.Option } = {}
			for i = 1, 3 do
				blockOpts[i] = { key = `block:{i}`, kind = "block", area = { i }, cost = 0.01 }
			end
			local ms = { bot(1, 0.2, blockOpts), bot(2, 0.3, blockOpts), bot(3, 0.5, everyCell(6)) }
			local c = TeamIntent.pass(b, "A", ms, 0, always)
			expect.equal(cellOf(c[1]), "line")
			expect.equal(cellOf(c[2]), "cross", "the 2nd blocker fills around the 1st, not on top")
			expect.equal(cellOf(c[3]), "cut")
		end
	)

	test("a human on the cross lane -> no bot takes the cross; the next open mass goes to a bot", function()
		local b = board(scene())
		local human: TeamIntent.Member = {
			id = 9,
			team = "A",
			arrival = 0.9, -- late, yet still first: a human's claim is a fact
			human = true,
			claim = { key = "human:cross", kind = "cover", area = { CROSS } },
		}
		local c = TeamIntent.pass(
			b,
			"A",
			{ bot(1, 0.1, everyCell(6)), bot(2, 0.2, everyCell(6)), human },
			0,
			always
		)
		expect.equal(cellOf(c[9]), "cross")
		expect.equal(cellOf(c[1]), "line")
		expect.equal(cellOf(c[2]), "cut")
		-- The human's claim is seen at once (visible state, not a call).
		expect.equal(cellOf(TeamIntent.seen(b, "A", 9, 0)), "cross")
	end)

	test(
		"reachability gate: a cell counts only if that bot reaches it by contact; nobody gets an unreachable spot",
		function()
			local b = board(scene())
			-- Bot 1 (first) can't reach the line or the cross before contact; bot 2 reaches everything.
			local function canCover(m: TeamIntent.Member, cell: Vector3, t: number): boolean
				expect.near(t, 1.0, 1e-9, "the gate is asked at the hitter's contact")
				if m.id == 1 then
					return cell ~= scene().cells[LINE].cell and cell ~= scene().cells[CROSS].cell
				end
				return true
			end
			local c =
				TeamIntent.pass(b, "A", { bot(1, 0.1, everyCell(6)), bot(2, 0.2, everyCell(6)) }, 0, canCover)
			expect.equal(cellOf(c[1]), "cut", "the best spot bot 1 can reach")
			expect.equal(cellOf(c[2]), "line")
			-- A multi-cell option only claims the cells the bot reaches.
			local b2 = board(scene())
			local wide =
				{ { key = "cover:wide", kind = "cover" :: TeamIntent.Kind, area = { LINE, CUT, DEEP } } }
			local c2 = TeamIntent.pass(b2, "A", { bot(1, 0.1, wide) }, 0, canCover)
			expect.equal(cellOf(c2[1]), "cut+deep")
			-- Nothing reachable -> base, never an unreachable cell.
			local c3 = TeamIntent.pass(board(scene()), "A", { bot(1, 0.1, everyCell(2)) }, 0, canCover)
			expect.equal(cellOf(c3[1]), "base")
		end
	)

	test(
		"conflict: two equal claims on the ball -> one keeps, one re-picks; deterministic per seed",
		function()
			local snap: TeamIntent.Snapshot = { cells = { { cell = Vector3.zero, p = 1 } }, contactAt = 1 }
			local function call(seed: number): number
				local ball = { { key = "receive", kind = "receive" :: TeamIntent.Kind, area = { 1 } } }
				local c = run(board(snap), { bot(1, 0.4, ball), bot(2, 0.4, ball) }, 0, 0.5, always, seed)
				local owners = 0
				local owner = 0
				for id, cl in c do
					if #cl.area > 0 then
						owners += 1
						owner = id
					end
				end
				expect.equal(owners, 1, "exactly one owner of the ball")
				return owner
			end
			local winners: { [number]: boolean } = {}
			for seed = 1, 20 do
				local w = call(seed)
				expect.equal(call(seed), w, "same seed, same owner")
				winners[w] = true
			end
			expect.truthy(winners[1] and winners[2], "the tie goes either way across seeds (no id bias)")
			-- An earlier arrival always keeps it.
			local ball = { { key = "receive", kind = "receive" :: TeamIntent.Kind, area = { 1 } } }
			for seed = 1, 5 do
				local c = TeamIntent.pass(
					board(snap),
					"A",
					{ bot(2, 0.3, ball), bot(1, 0.31, ball) },
					0,
					always,
					seed
				)
				expect.equal(cellOf(c[2]), "line", "the earlier arrival owns the ball") -- cell 1's name is "line"
				expect.equal(cellOf(c[1]), "base")
			end
		end
	)

	test("R-099: tie hash is real murmur3 fmix32 with exact 32-bit multiplies", function()
		-- Reference values from an independent integer implementation (Python, & 0xFFFFFFFF after every multiply).
		expect.equal(TeamIntent.fmix32(0), 0, "fmix32(0)")
		expect.equal(TeamIntent.fmix32(1), 0x514E28B7, "fmix32(1)")
		expect.equal(TeamIntent.fmix32(0xDEADBEEF), 0x0DE5C6A9, "fmix32(0xDEADBEEF)")
		expect.equal(TeamIntent.fmix32(0xFFFFFFFF), 0x81F16F39, "fmix32(0xFFFFFFFF)")
		expect.equal(TeamIntent.fmix32(123456789), 0xBA60D89A, "fmix32(123456789)")
		expect.equal(TeamIntent.mul32(0xFFFFFFFF, 0xFFFFFFFF), 1, "(2^32-1)^2 mod 2^32")
		expect.equal(TeamIntent.mul32(3000000000, 2654435761), 0x507EFE00, "big product exact")
		-- A UserId above 2^32 is reduced to its low 32 bits before the multiply.
		expect.equal(TeamIntent.tieHash(1, 1), 4126077581, "tieHash(1, 1)")
		expect.equal(TeamIntent.tieHash(7, 123456789012), 3090476400, "tieHash with a > 2^32 id")
		-- The old plain multiply rounds away the low bits; the exact one does not.
		expect.truthy(
			(0xFFFFFFFF * 0xFFFFFFFF) % 4294967296 ~= 1,
			"a double multiply loses the low bits (why mul32 exists)"
		)
	end)

	test("R-099: an equal-arrival tie goes either way over 1000 seeds, share 40-60 %", function()
		local snap: TeamIntent.Snapshot = { cells = { { cell = Vector3.zero, p = 1 } }, contactAt = 1 }
		local wins1 = 0
		for seed = 1, 1000 do
			local ball = { { key = "receive", kind = "receive" :: TeamIntent.Kind, area = { 1 } } }
			local c =
				TeamIntent.pass(board(snap), "A", { bot(1, 0.4, ball), bot(2, 0.4, ball) }, 0, always, seed)
			local owner = 0
			for id, cl in c do
				if #cl.area > 0 then
					owner = id
				end
			end
			expect.truthy(owner == 1 or owner == 2, "one of the two owns the ball")
			if owner == 1 then
				wins1 += 1
			end
		end
		expect.truthy(wins1 >= 400 and wins1 <= 600, `id 1 won {wins1} / 1000 ties`)
	end)

	test(
		"CallDelay: a change of plan posted at t is not seen before t + CallDelay; the first call is heard at once",
		function()
			local delay = Tune.get("Bot.CallDelay")
			expect.near(delay, 0.1, 1e-9, "default")
			local snap = scene()
			local b = board(snap)
			local lineOk = true
			local function canCover(_m: TeamIntent.Member, cell: Vector3): boolean
				return lineOk or cell ~= snap.cells[LINE].cell
			end
			TeamIntent.pass(b, "A", { bot(1, 0.1, everyCell(6)) }, 0, canCover)
			expect.equal(cellOf(TeamIntent.seen(b, "A", 1, 0)), "line", "the first call: same pass")
			lineOk = false
			TeamIntent.pass(b, "A", { bot(1, 0.1, everyCell(6)) }, 0.2, canCover)
			expect.equal(cellOf(TeamIntent.claims(b)[1]), "cross", "the bot knows its own new plan")
			expect.equal(cellOf(TeamIntent.seen(b, "A", 1, 0.2)), "line")
			expect.equal(
				cellOf(TeamIntent.seen(b, "A", 1, 0.2 + delay - 1e-3)),
				"line",
				"not before t + CallDelay"
			)
			expect.equal(cellOf(TeamIntent.seen(b, "A", 1, 0.2 + delay)), "cross")
		end
	)

	test(
		"a conflict from a late call costs one CallDelay (+ one tick), never two; only the later bidder yields",
		function()
			local delay = Tune.get("Bot.CallDelay")
			local snap: TeamIntent.Snapshot = {
				cells = {
					{ cell = Vector3.new(1, 0, 0), p = 0.5 },
					{ cell = Vector3.new(2, 0, 0), p = 0.3 },
					{ cell = Vector3.new(3, 0, 0), p = 0.1 },
				},
				contactAt = 2,
			}
			local b = board(snap)
			local t0 = 0.4
			local now = 0
			local function canCover(m: TeamIntent.Member, cell: Vector3): boolean
				-- From t0 bot 1 can't make cell 1 any more (it moves to cell 2, which bot 2 holds).
				return not (m.id == 1 and now >= t0 and cell == snap.cells[1].cell)
			end
			local ms = { bot(1, 0.1, everyCell(3)), bot(2, 0.2, everyCell(3)) }
			local conflictFrom, conflictTo = nil :: number?, nil :: number?
			local t = 0
			while t <= 1.2 do
				now = t
				local c = TeamIntent.pass(b, "A", ms, t, canCover)
				local double = #c[1].area > 0 and #c[2].area > 0 and c[1].area[1] == c[2].area[1]
				if double and conflictFrom == nil then
					conflictFrom = t
				elseif not double and conflictFrom ~= nil and conflictTo == nil then
					conflictTo = t
				end
				t += TICK
			end
			expect.truthy(
				conflictFrom ~= nil and conflictTo ~= nil,
				"the late call made one conflict, then it ended"
			)
			local cost = (conflictTo :: number) - (conflictFrom :: number)
			expect.truthy(cost <= delay + TICK + 1e-9, `conflict lasted {cost} s > CallDelay + tick`)
			expect.truthy(cost < 2 * delay, "never 2 x CallDelay")
			expect.equal(#b.yields, 1, "one yield")
			expect.equal(b.yields[1].id, 2, "the later bidder yields")
			expect.equal(b.yields[1].by, 1)
			local c = TeamIntent.claims(b)
			expect.equal(c[1].area[1], 2)
			expect.equal(c[2].area[1], 1, "bot 2 re-picked the open lane")
		end
	)

	test("hysteresis: a gain below Bot.IntentSwitchGain -> no switch; above it -> switch", function()
		local function trial(pNew: number): number
			local snap: TeamIntent.Snapshot = {
				cells = {
					{ cell = Vector3.new(1, 0, 0), p = 0.30 },
					{ cell = Vector3.new(2, 0, 0), p = pNew },
				},
				contactAt = 2,
			}
			local b = board(snap)
			local open = false
			local function canCover(_m: TeamIntent.Member, cell: Vector3): boolean
				return open or cell == snap.cells[1].cell
			end
			local ms = { bot(1, 0.1, everyCell(2)) }
			TeamIntent.pass(b, "A", ms, 0, canCover)
			open = true
			return TeamIntent.pass(b, "A", ms, TICK, canCover)[1].area[1]
		end
		expect.near(Tune.get("Bot.IntentSwitchGain"), 0.05, 1e-9, "default")
		expect.equal(trial(0.32), 1, "+0.02 is not worth a switch")
		expect.equal(trial(0.40), 2, "+0.10 is")
	end)

	test(
		"claims lock at the hitter's commit; a new trajectory re-runs the auction; the snapshot is frozen per attack",
		function()
			local snap = scene()
			snap.lockAt = 0.5
			local b = board(snap, 7)
			local lineOk = true
			local function canCover(_m: TeamIntent.Member, cell: Vector3): boolean
				return lineOk or cell ~= snap.cells[LINE].cell
			end
			local ms = { bot(1, 0.1, everyCell(6)) }
			TeamIntent.pass(b, "A", ms, 0, canCover)
			lineOk = false
			local c = run(b, ms, 0.5, 0.9, canCover)
			expect.equal(cellOf(c[1]), "line", "locked: no change after lockAt")
			-- The same trajectory again with new odds: nothing moves (the read is frozen).
			local moved = scene()
			moved.cells[CUT].p = 5
			TeamIntent.beginAttack(b, 7, moved)
			expect.near((b.snapshot :: TeamIntent.Snapshot).cells[CUT].p, 0.2, 1e-9, "frozen odds")
			expect.equal(cellOf(TeamIntent.claims(b)[1]), "line")
			-- A touch: a new trajectory, a fresh auction.
			TeamIntent.beginAttack(b, 8, moved)
			expect.equal(next(TeamIntent.claims(b)), nil, "the board is cleared")
			local c2 = TeamIntent.pass(b, "A", ms, 1.0, canCover)
			expect.equal(cellOf(c2[1]), "cut")
		end
	)

	test("a claim expires at its untilT: teammates stop seeing it and the bot re-picks", function()
		local b = board(scene())
		local opts = everyCell(6)
		opts[LINE] = { key = "cover:1", kind = "cover", area = { LINE }, untilT = 0.3 }
		local ms = { bot(1, 0.1, opts) }
		TeamIntent.pass(b, "A", ms, 0, always)
		expect.equal(cellOf(TeamIntent.seen(b, "A", 1, 0.29)), "line")
		expect.equal(TeamIntent.seen(b, "A", 1, 0.31), nil, "expired")
		-- Next pass: the line option (still untilT 0.3) is dead, so the bot calls the next lane.
		local c = TeamIntent.pass(b, "A", ms, 0.31, always)
		expect.equal(cellOf(c[1]), "cross")
	end)

	test("cross-team guard: one board per team; only visible fields get into the snapshot", function()
		local b = board(scene())
		expect.throws(function()
			TeamIntent.pass(b, "B", { bot(1, 0.1, everyCell(6)) }, 0, always)
		end, "team B can't run team A's auction")
		expect.throws(function()
			local spy = bot(1, 0.1, everyCell(6))
			spy.team = "B"
			TeamIntent.pass(b, "A", { spy }, 0, always)
		end, "a member of team B can't bid on A's board")
		TeamIntent.pass(b, "A", { bot(1, 0.1, everyCell(6)) }, 0, always)
		expect.throws(function()
			TeamIntent.seen(b, "B", 1, 1)
		end, "team B can't read A's board")
		-- The snapshot copies cell + p + contactAt + lockAt only: the hitter's aim / target never arrive.
		local s = TeamIntent.snapshot({
			cells = { { cell = Vector3.one, p = 1, aim = Vector3.zero, target = true } },
			contactAt = 1,
			aim = Vector3.zero,
			target = Vector3.one,
			hitterAim = 3,
		})
		for k in s :: any do
			expect.truthy(k == "cells" or k == "contactAt" or k == "lockAt", `snapshot field {k}`)
		end
		for k in s.cells[1] :: any do
			expect.truthy(k == "cell" or k == "p", `cell field {k}`)
		end
		-- beginAttack goes through the same copy.
		local b2 = TeamIntent.new("A")
		TeamIntent.beginAttack(
			b2,
			1,
			{ cells = { { cell = Vector3.one, p = 1, aim = 1 } }, contactAt = 1 } :: any
		)
		expect.equal(((b2.snapshot :: any).cells[1] :: any).aim, nil)
	end)

	test(
		"1000 random boards: settle, no double claims, reach gate holds, conflicts end within CallDelay + tick",
		function()
			local delay = Tune.get("Bot.CallDelay")
			local switchGain = Tune.get("Bot.IntentSwitchGain")
			for trial = 1, 1000 do
				local r = lcg(trial * 7919)
				local nCells = 6 + math.floor(r() * 15)
				local cells: { TeamIntent.Cell } = {}
				local sum = 0
				for i = 1, nCells do
					local p = r() ^ 2
					cells[i] = { cell = Vector3.new(i, 0, 0), p = p }
					sum += p
				end
				for _, c in cells do
					c.p /= sum
				end
				local snap: TeamIntent.Snapshot = { cells = cells, contactAt = 3 }
				local b = board(snap)
				local nBots = 2 + math.floor(r() * 5)
				local ms: { TeamIntent.Member } = {}
				local reach: { [number]: { [number]: boolean } } = {}
				for id = 1, nBots do
					local opts: { TeamIntent.Option } = {}
					for k = 1, 1 + math.floor(r() * 6) do
						local area = {}
						for _ = 1, 1 + math.floor(r() * 3) do
							table.insert(area, 1 + math.floor(r() * nCells))
						end
						opts[k] = { key = `o{k}`, kind = "cover", area = area, cost = r() * 0.05 }
					end
					-- Ties in arrival on purpose (one decimal).
					table.insert(ms, bot(id, math.floor(r() * 10) / 10, opts))
					reach[id] = {}
					for i = 1, nCells do
						reach[id][i] = r() < 0.8
					end
				end
				if r() < 0.3 then
					local hc = 1 + math.floor(r() * nCells)
					table.insert(ms, {
						id = 99,
						team = "A",
						arrival = r(),
						human = true,
						claim = { key = "h", kind = "cover", area = { hc } },
					})
				end
				local index: { [Vector3]: number } = {}
				for i, c in cells do
					index[c.cell] = i
				end
				local function canCover(m: TeamIntent.Member, cell: Vector3): boolean
					return reach[m.id][index[cell]]
				end
				local flipAt = 0.5 + math.floor(r() * 8) * TICK
				local open: { [string]: number } = {} -- "a:b:cell" -> first tick both claimed it
				local lastPost = 0
				local t = 0
				local flipped = false
				while t <= 3 do
					if not flipped and t >= flipAt then
						flipped = true
						for id = 1, nBots do
							for i = 1, nCells do
								if r() < 0.2 then
									reach[id][i] = not reach[id][i]
								end
							end
						end
					end
					local before = 0
					for _, log in (b :: any).log do
						before += #log
					end
					local c = TeamIntent.pass(b, "A", ms, t, canCover, trial)
					local after = 0
					for _, log in (b :: any).log do
						after += #log
					end
					if after ~= before then
						lastPost = t
					end
					-- Double claims, by pair and cell: each must end within CallDelay + one tick.
					local holder: { [number]: number } = {}
					local now: { [string]: boolean } = {}
					for _, m in ms do
						local cl = c[m.id]
						if cl then
							for _, i in cl.area do
								if not m.human then
									expect.truthy(
										reach[m.id][i],
										`trial {trial}: bot {m.id} claims unreachable cell {i}`
									)
								end
								local h = holder[i]
								if h then
									local key = `{math.min(h, m.id)}:{math.max(h, m.id)}:{i}`
									now[key] = true
									open[key] = open[key] or t
								else
									holder[i] = m.id
								end
							end
						end
					end
					for key, since in open do
						if not now[key] then
							expect.truthy(
								t - since <= delay + TICK + 1e-6,
								`trial {trial}: conflict {key} lasted {t - since} s`
							)
							open[key] = nil
						end
					end
					t += TICK
				end
				expect.equal(next(open), nil, `trial {trial}: a conflict never ended`)
				expect.truthy(
					lastPost <= 3 - 10 * TICK,
					`trial {trial}: still changing plans at {lastPost} s (oscillation)`
				)
				local _, overlap = TeamIntent.coverage(b, 3)
				expect.near(overlap, 0, 1e-9, `trial {trial}: overlap after settling`)
				-- Settled = an equilibrium: no bot could gain more than IntentSwitchGain by moving, given the claims
				-- ahead of it (and a bot on base has nothing worth > 0 open: no deadlock).
				local claims = TeamIntent.claims(b)
				local covered: { [number]: boolean } = {}
				local byId: { [number]: TeamIntent.Member } = {}
				for _, m in ms do
					byId[m.id] = m
				end
				for _, id in b.order :: { number } do
					local m = byId[id]
					local cl = claims[id]
					if not m.human then
						local best = 0
						for _, o in m.options :: { TeamIntent.Option } do
							local mass, seenCell = 0, {}
							for _, i in o.area do
								if reach[id][i] and not covered[i] and not seenCell[i] then
									seenCell[i] = true
									mass += cells[i].p
								end
							end
							if mass > 0 then
								best = math.max(best, mass - (o.cost or 0))
							end
						end
						local cur = if #cl.area > 0 then cl.gain else 0
						local slack = if #cl.area > 0 then switchGain else 0
						expect.truthy(
							best <= cur + slack + 1e-9,
							`trial {trial}: bot {id} could gain {best} > {cur} (+{slack}) by moving`
						)
					end
					for _, i in cl.area do
						covered[i] = true
					end
				end
			end
		end
	)
end
