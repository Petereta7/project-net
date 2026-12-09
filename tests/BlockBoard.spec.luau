--!strict
-- T-097 part 2 slice 2b: the block is a claim on the team's intent board (BotBrain.blockBoard, behind Bot.IntentBoard).
--   * wiring: assign (6v6, the opponents' pin set) with Bot.IntentBoard 1 puts up exactly the board's block claims
--     (goal, charge), the audit says so (board, went, stayBack); Bot.IntentBoard 0 never calls the board;
--   * one board: no lane is claimed by two blocks or by two digs (A-103 b: one digger may stand behind a block, it takes
--     the lane's rest), every block takes >= Bot.MinBlockValue of the lanes nobody ahead of it took, and a front-row bot
--     left down could add less than that (no noTry);
--   * A-103 (b): with Bot.BlockStopShare < 1 some lane under a block draws a digger; share 1 = slice 2b's claims (none);
--   * join or stay back by marginal coverage, not by role: with MinBlockValue raised so the second shadow isn't worth
--     the jump, that bot stays back and digs; take the first blocker away and another bot goes up;
--   * the rules cap: a cap of 1 -> one block, and the bot past the cap re-bids a dig (not a dead block claim);
--   * reach: a "front-row" bot that can't reach the net in time gets no block option;
--   * mirror: the other pin gives the same blockers, kinds and shares with the spots mirrored (nothing hard-wired);
--   * a human front-row player: never given a block, and no bot claims a lane the human covers;
--   * costs and gates: a block claim's gain = its take of its lanes (A-114: s_k - s_(k-1) for the k-th block on a lane)
--     - Bot.MinBlockValue (the jump's cost), a dig's = its lanes (under k blocks: p x (1 - s_k)); every
--     lane a bot digs passes BotBrain.canDig, and a bot out of reach of every lane claims none;
--   * A-114: the join test runs on the stacked takes (each claim's gain re-derived in the board's order); s2 = s1 stacks
--     no block, s2 = 1 stacks one somewhere; no lane under a third block;
--   * deterministic: the same scene twice = the same claims.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local TeamIntent = require("../src/shared/TeamIntent")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y

-- A full-power set from the setter (A, X < 0) to the opposite pin; `flip` -1 mirrors it to the other pin.
local function pinSet(flip: number): Trajectory.Trajectory
	local from = Vector3.new(-10, 9, 0)
	local old = Trajectory.new(from, Vector3.zero, 0)
	local p = BotTeam.attackPoint(-1, "opposite", 0)
	local point = Vector3.new(p.X, p.Y, p.Z * flip)
	local dir, aim = BotBrain.setAim(from, point, -1)
	return TouchMath.buildSet(old, 0, dir, aim, false, 1)
end

local function bot(
	id: number,
	team: string,
	pos: Vector3,
	position: number,
	human: boolean?
): BotBrain.BotView
	local side = if team == "A" then -1 else 1
	return {
		id = id,
		team = team,
		side = side,
		pos = pos,
		facing = BotBrain.netFacing(side),
		airborne = false,
		busy = false,
		stamina = 100,
		role = BotTeam.roleFor(position, 6),
		slot = position,
		position = position,
		human = human,
	}
end

-- Side A attacks the pin (`flip` +1 / -1); side B: its front row (positions 2, 3, 4) along the net at Z = `fz`
-- (mirrored by `flip`), its back row deep.
local function world(flip: number, fz: { number }?, human: number?): BotBrain.World
	local pin = Court.halfWidth() - Config.Bot.PinInset
	local z = fz or { -pin, 0, pin }
	local bots: { BotBrain.BotView } = {
		bot(1, "A", Vector3.new(-10, STAND, 0), 1),
		bot(2, "A", Vector3.new(-6, STAND, pin * flip), 2),
		bot(3, "A", Vector3.new(-30, STAND, -10 * flip), 3),
		bot(4, "A", Vector3.new(-40, STAND, 10 * flip), 4),
		bot(5, "A", Vector3.new(-40, STAND, -10 * flip), 5),
		bot(6, "A", Vector3.new(-25, STAND, 0), 6),
		bot(11, "B", Vector3.new(2, STAND, z[1] * flip), 2, human == 11),
		bot(12, "B", Vector3.new(2, STAND, z[2] * flip), 3, human == 12),
		bot(13, "B", Vector3.new(2, STAND, z[3] * flip), 4, human == 13),
		bot(14, "B", Vector3.new(40, STAND, 14 * flip), 5, human == 14),
		bot(15, "B", Vector3.new(40, STAND, -14 * flip), 1, human == 15),
		bot(16, "B", Vector3.new(26, STAND, 0), 6, human == 16),
	}
	local traj = pinSet(flip)
	return {
		now = 0.05,
		dt = 1 / 60,
		traj = traj,
		plan = BallSim.plan(traj),
		kind = "Set",
		toucher = 1,
		rally = {
			possession = "A",
			touches = 2,
			lastToucher = 1,
			lastWasBlock = false,
			servingTeam = "A",
			serveLive = false,
		},
		bots = bots,
		oneVsOne = false,
		rng = BotBrain.rng(9),
		difficulty = 1,
		blockAudit = {},
	}
end

local function mineOf(w: BotBrain.World): { BotBrain.BotView }
	local out = {}
	for _, b in w.bots do
		if b.team == "B" then
			table.insert(out, b)
		end
	end
	return out
end

type Scene = {
	w: BotBrain.World,
	bp: any,
	lanes: { BotBrain.BlockLane },
	paths: { BotBrain.LanePath },
	picks: { BotBrain.BlockPick },
	left: { [number]: number },
	board: TeamIntent.Board,
	stayBack: number,
}

-- The board on `w` for side B, from the real read of A's set (the same inputs assign gives it).
local function scene(w: BotBrain.World, maxN: number?): Scene
	local untilT = BotBrain.planEnd(w.plan)
	local pa = BotBrain.predictedAttack(w, "B", untilT) :: BotBrain.PredictedAttack
	assert(pa and #pa.window > 0, "the pin set is read")
	local bp = BotBrain.blockPlanWindow(pa.window, 1) :: any
	local lanes, paths = BotBrain.blockLanes(w.traj, pa, w.now, untilT)
	local picks, left, board, stayBack =
		BotBrain.blockBoard(w, "B", mineOf(w), bp, lanes, paths, 1, maxN or Config.Bot.MaxBlockers)
	return {
		w = w,
		bp = bp,
		lanes = lanes,
		paths = paths,
		picks = picks,
		left = left,
		board = board,
		stayBack = stayBack,
	}
end

local function withBoard<T>(fn: () -> T): T
	Tune.set("Bot.IntentBoard", 1)
	local ok, r = pcall(fn)
	Tune.reset("Bot.IntentBoard")
	if not ok then
		error(r, 0)
	end
	return r
end

local function none(): boolean
	return false
end

local function blocks(tasks: { [number]: BotBrain.Task }): { [number]: BotBrain.Task }
	local out = {}
	for id, t in tasks do
		if t.kind == "block" then
			out[id] = t
		end
	end
	return out
end

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

local function upIds(s: Scene): { [number]: BotBrain.BlockOption }
	local out = {}
	for _, pk in s.picks do
		out[pk.b.id] = pk.o
	end
	return out
end

-- No lane in two block claims or two non-block claims (A-103 b: one digger may stand behind a block); returns each
-- lane's non-block owner, and each lane's block owner.
local function disjoint(s: Scene, what: string): ({ [number]: number }, { [number]: number })
	local owner: { [number]: number } = {}
	local blockOwner: { [number]: number } = {}
	-- A-114: a second block may stack on a lane when it adds (s2 > s1); a third never.
	local shares = TeamIntent.shares()
	local maxBlocks = if TeamIntent.stopShare(shares, 2) > TeamIntent.stopShare(shares, 1) + 1e-9
		then 2
		else 1
	local nBlocks: { [number]: number } = {}
	for id, c in TeamIntent.claims(s.board) do
		for _, i in c.area do
			if c.kind == "block" then
				nBlocks[i] = (nBlocks[i] or 0) + 1
				expect.truthy(
					nBlocks[i] <= maxBlocks,
					`{what}: lane {i} under {nBlocks[i]} blocks (last {id})`
				)
				blockOwner[i] = blockOwner[i] or id
			else
				expect.truthy(owner[i] == nil, `{what}: lane {i} claimed by {owner[i]} and {id} ({c.kind})`)
				owner[i] = id
			end
		end
	end
	local _, overlap = TeamIntent.coverage(s.board, s.w.now)
	expect.equal(overlap, 0, `{what}: overlap`)
	return owner, blockOwner
end

-- A-114: each claim's gain (block: minus Bot.MinBlockValue, the jump's cost), re-derived in the board's order from the claims ahead of it (TeamIntent.takeOf); returns how many lanes a second block stacked on.
local function checkGains(s: Scene, shares: TeamIntent.Shares, what: string): number
	local minV = Tune.get("Bot.MinBlockValue")
	local claims = TeamIntent.claims(s.board)
	local blocksOn: { [number]: number } = {}
	local dug: { [number]: boolean } = {}
	local stacked = 0
	for _, id in s.board.order :: { number } do
		local c = claims[id]
		if c and not c.human and (c.kind == "block" or c.kind == "cover") then
			local mass = 0
			for _, i in c.area do
				mass += TeamIntent.takeOf(blocksOn[i] or 0, dug[i] == true, s.lanes[i].p, c.kind, shares)
			end
			local cost = if c.kind == "block" then minV else 0
			expect.near(c.gain, mass - cost, 1e-9, `{what}: claim {id} ({c.kind}) gain`)
		end
		if c then
			for _, i in c.area do
				if c.kind == "block" then
					blocksOn[i] = (blocksOn[i] or 0) + 1
					if blocksOn[i] == 2 then
						stacked += 1
					end
					expect.truthy(blocksOn[i] <= 2, `{what}: lane {i} under a third block`)
				else
					dug[i] = true
				end
			end
		end
	end
	return stacked
end

return function(test)
	-- T-253 B slice 4 (A-254): scenes found on the threat read before A-254 (tests/ReadPre254: Bot.ReadTiming 0, every
	-- read at Bot.ReadCharge); live twin: the row's "(today's read)" (T-253 B report slice 5, by the row)
	test = require("./ReadPre254")(test, {
		"join or stay back by the shadow's marginal share, not by role",
	})
	test = require("./BallTime1")(test, {
		"join or stay back by the shadow's marginal share, not by role",
	})
	test(
		"assign with Bot.IntentBoard 1 puts up exactly the board's blocks; 0 never asks the board",
		function()
			local w = world(1)
			local s = scene(world(1))
			local tasks = withBoard(function()
				return BotBrain.assign(w, "B", none)
			end)
			local up = blocks(tasks)
			expect.truthy(#s.picks >= 1 and #s.picks <= Config.Bot.MaxBlockers, "1..MaxBlockers go up")
			expect.equal(count(up), #s.picks)
			for _, pk in s.picks do
				local t = up[pk.b.id]
				expect.truthy(t ~= nil, `bot {pk.b.id} is up`)
				expect.vecNear(t.goal, BotBrain.blockRoot(pk.o.spot, 1), 1e-9)
				expect.equal(t.jumpCharge, pk.o.charge)
				expect.truthy(pk.o.jumpAt > w.now, "take-off after now")
			end
			local a = w.blockAudit :: { [string]: any }
			expect.equal(a.board, true)
			expect.equal(a.went, #s.picks)
			expect.equal(a.stayBack, s.stayBack)
			expect.equal(a.noTry, false)
			-- Off: the old allocator (part 7 / the search), no board.
			local w0 = world(1)
			BotBrain.assign(w0, "B", none)
			expect.equal((w0.blockAudit :: any).board, nil)
		end
	)

	test(
		"one board: no lane claimed twice, every block worth >= MinBlockValue at the margin, none left",
		function()
			local minV = Tune.get("Bot.MinBlockValue")
			local scenes = 0
			for _, flip in { 1, -1 } do
				for _, fz in { { -10, 0, 10 }, { 0, 8, 12 }, { -12, 0, 12 } } do
					local s = scene(world(flip, fz))
					scenes += 1
					disjoint(s, `flip {flip}`)
					for _, pk in s.picks do
						expect.truthy(pk.o.value >= minV - 1e-9, `block {pk.b.id} takes {pk.o.value}`)
					end
					for id, v in s.left do
						expect.truthy(
							v < minV + 1e-9 or #s.picks >= Config.Bot.MaxBlockers,
							`bot {id} left down with {v}`
						)
					end
				end
			end
			expect.equal(scenes, 6)
		end
	)

	-- The join row's body on the front row at Z = `fz` (T-253 B report slice 5: registered pinned and as its live twin).
	local LIVE_JOIN_FZ = { 4, 10, 14 }
	local function joinRow(fz: { number })
		-- A-114: no stacked block here (s2 = s1), so "join" means a shadow of its own; the stacked join is its own row.
		Tune.withOverrides({ ["Bot.BlockStopShare2"] = Config.Bot.BlockStopShare }, function()
			local s = scene(world(1, fz))
			local mainId = s.picks[1].b.id
			expect.truthy(s.stayBack >= 1, "a front-row bot with a block option stayed back")
			local claims = TeamIntent.claims(s.board)
			local back: { number } = {}
			for _, id in { 11, 12, 13 } do
				local c = claims[id]
				if id ~= mainId and c and c.kind == "cover" and s.left[id] ~= nil then
					table.insert(back, id)
				end
			end
			expect.truthy(#back >= 1, "the bot that stayed back digs")
			-- The first blocker taken away (busy): its lanes are open again, so a bot that stayed back goes up.
			local w2 = world(1, fz)
			for _, b in w2.bots do
				if b.id == mainId then
					b.busy = true
				end
			end
			local s2 = scene(w2)
			expect.truthy(#s2.picks >= 1, "someone blocks")
			local ids: { [number]: boolean } = {}
			for _, pk in s2.picks do
				ids[pk.b.id] = true
			end
			expect.equal(ids[mainId], nil)
			local any = false
			for _, id in back do
				any = any or ids[id] == true
			end
			expect.truthy(any, "a bot that stayed back now goes up")
		end)
	end
	test("join or stay back by the shadow's marginal share, not by role", function()
		joinRow({ 5, 10, 15 })
	end)
	-- T-253 B report slice 5: the row above keeps its ReadPre254 + BallTime1 pins. Live twin: the same body, no pin, on a
	-- front row found on today's read. Scan (825e222e, no pin, fz = { a, b, c }, a < b < c in -14 .. 14 step 2): 110 of
	-- 455 pass, exactly those with b >= 6 (and so c >= 8); the pinned { 5, 10, 15 } fails with the read pin lifted ("a bot that stayed back now
	-- goes up"). The twin takes { 4, 10, 14 }. Mutant (by hand): blockBoard keeping busy members (its member loop skips
	-- airborne only) puts the busy first blocker back up, "expected nil, got true".
	test("join or stay back by the shadow's marginal share, not by role (today's read)", function()
		joinRow(LIVE_JOIN_FZ)
	end)

	test("the rules cap: a cap of 1 -> one block, the bot past the cap re-bids a dig", function()
		-- T-127: { 0, 10, 14 } (was { 0, 8, 12 }): with the 5.8-wide block box the pin blocker at Z 12 takes so much of
		-- the line that the middle at Z 8 adds ~0.085 < MinBlockValue even at share 1; at Z 10 / 14 it adds ~0.12.
		local fz = { 0, 10, 14 }
		-- At share 1 both shadows here are worth the jump (at 0.42 only one is), so the cap is what decides.
		local two = Tune.withOverrides({ ["Bot.BlockStopShare"] = 1 }, scene, world(1, fz), 2)
		expect.equal(#two.picks, 2, "two go up under the cap of 2")
		local one = Tune.withOverrides({ ["Bot.BlockStopShare"] = 1 }, scene, world(1, fz), 1)
		expect.equal(#one.picks, 1)
		local claims = TeamIntent.claims(one.board)
		local nBlock = 0
		for _, c in claims do
			if c.kind == "block" then
				nBlock += 1
			end
		end
		expect.equal(nBlock, 1, "no dead block claim past the cap")
		local upOne = upIds(one)
		local redid = 0
		for _, pk in two.picks do
			if upOne[pk.b.id] == nil then
				local c = claims[pk.b.id]
				expect.truthy(c ~= nil and c.kind == "cover", `bot {pk.b.id} digs instead`)
				redid += 1
			end
		end
		expect.equal(redid, 1)
		disjoint(one, "cap 1")
	end)

	test("reach: a front-row bot that can't reach the net in time gets no block", function()
		local w = world(1)
		for _, b in w.bots do
			if b.id == 13 then
				b.pos = Vector3.new(44, STAND, 14) -- position 4 by rotation, but at the back line
			end
		end
		local s = scene(w)
		expect.equal(upIds(s)[13], nil)
		local c = TeamIntent.claims(s.board)[13]
		expect.truthy(c == nil or c.kind ~= "block")
		expect.equal(s.left[13], 0, "no block option at all")
	end)

	test("mirror: the other pin gives the same blockers, kinds and shares, spots mirrored", function()
		local a = scene(world(1))
		local b = scene(world(-1))
		expect.equal(#a.picks, #b.picks)
		for k, pk in a.picks do
			local q = b.picks[k]
			expect.equal(q.b.id, pk.b.id)
			expect.equal(q.o.kind, pk.o.kind)
			expect.near(q.o.value, pk.o.value, 1e-9)
			expect.near(q.o.spot.Z, -pk.o.spot.Z, Config.Bot.BlockSpotStep + 1e-9)
		end
		expect.equal(a.stayBack, b.stayBack)
	end)

	test("a human front-row player is never given a block; bots fill around its lanes", function()
		-- T-127: { 0, 10, 14 } (was { 0, 8, 12 }): under the 5.8-wide box the middle at Z 8 beside the human at Z 12
		-- reaches only lanes worth ~0.17 x BlockStopShare < MinBlockValue, so no bot went up; from Z 10 it takes ~0.29.
		local s = scene(world(1, { 0, 10, 14 }, 13))
		expect.equal(upIds(s)[13], nil)
		local claims = TeamIntent.claims(s.board)
		local h = claims[13]
		expect.truthy(h ~= nil and h.human and h.kind == "cover", "the human's claim is a fact")
		local owner = disjoint(s, "human")
		for _, i in (h :: TeamIntent.Claim).area do
			expect.equal(owner[i], 13, `lane {i} stays the human's`)
		end
		expect.truthy(#s.picks >= 1, "a bot still blocks")
	end)

	test(
		"costs and gates: a block claim pays MinBlockValue; every dug lane passes the dig reach gate",
		function()
			local blocksSeen, digsSeen, gated = 0, 0, 0
			for k, fz in { { 5, 10, 15 }, { -10, 0, 10 }, { 0, 8, 12 }, { 5, 10, 15 } } do
				local wk = world(1, fz)
				if k == 4 then
					for _, b in wk.bots do
						if b.id == 16 then
							b.pos = Vector3.new(150, STAND, 0) -- far off court: every lane is out of reach
						end
					end
				end
				local s = scene(wk)
				if k == 4 then
					local c = TeamIntent.claims(s.board)[16]
					expect.truthy(c == nil or #c.area == 0, "a bot out of reach of every lane claims none")
				end
				local byId: { [number]: BotBrain.BotView } = {}
				for _, b in s.w.bots do
					byId[b.id] = b
				end
				disjoint(s, `costs {k}`)
				-- A-114: every claim's gain from the stacked takes in the board's order (a block: minus MinBlockValue).
				checkGains(s, TeamIntent.shares(), `costs {k}`)
				for id, c in TeamIntent.claims(s.board) do
					if c.kind == "block" then
						blocksSeen += 1
					elseif c.kind == "cover" and not c.human then
						digsSeen += 1
						for _, i in c.area do
							expect.truthy(
								BotBrain.canDig(s.w, byId[id], s.paths[i]),
								`bot {id} can dig lane {i}`
							)
						end
					end
				end
				-- The gate does say no: some lane is out of some bot's reach.
				for _, b in s.w.bots do
					if b.team == "B" then
						for i = 1, #s.lanes do
							if not BotBrain.canDig(s.w, b, s.paths[i]) then
								gated += 1
							end
						end
					end
				end
			end
			expect.truthy(
				blocksSeen >= 3 and digsSeen >= 9,
				`{blocksSeen} block / {digsSeen} dig claims checked`
			)
			expect.truthy(gated > 0, "the gate refuses far lanes")
		end
	)

	test(
		"A-103 (b): a lane under a block draws a digger when its rest is the largest open; share 1 = slice 2b's claims",
		function()
			-- The read's lanes are equal shares, so with many open lanes nobody digs under the block (its rest, 0.58 p, is
			-- less than an open lane's p). Weight the main block's lanes x 4 (rest 2.32 p) and re-run, a few rounds (the
			-- spot moves with the weights; lanes a dig ahead of the block took stay out of its area, so this needn't close).
			-- In the 0 / 8 / 12 front row the shadow's lanes then draw diggers; at share 1 no scene has one.
			local function behind(share: number, flip: number, fz: { number }): (number, number)
				return Tune.withOverrides({ ["Bot.BlockStopShare"] = share }, function()
					local s = scene(world(flip, fz))
					assert(#s.picks >= 1, "someone blocks")
					local t = s
					local heavy: { [number]: boolean } = {}
					for _ = 1, 4 do
						local main = TeamIntent.claims(t.board)[t.picks[1].b.id]
						local same = true
						local nextHeavy: { [number]: boolean } = {}
						for _, i in main.area do
							nextHeavy[i] = true
							same = same and heavy[i] == true
						end
						for i in heavy do
							same = same and nextHeavy[i] == true
						end
						if same then
							break
						end
						heavy = nextHeavy
						local lanes = table.clone(s.lanes)
						local total = 0
						for i, l in lanes do
							local q = table.clone(l)
							q.p = if heavy[i] then l.p * 4 else l.p
							total += q.p
							lanes[i] = q
						end
						for _, l in lanes do
							l.p /= total
						end
						local picks, left, board, stayBack = BotBrain.blockBoard(
							s.w,
							"B",
							mineOf(s.w),
							s.bp,
							lanes,
							s.paths,
							1,
							Config.Bot.MaxBlockers
						)
						assert(#picks >= 1, "someone blocks")
						t = {
							w = s.w,
							bp = s.bp,
							lanes = lanes,
							paths = s.paths,
							picks = picks,
							left = left,
							board = board,
							stayBack = stayBack,
						}
					end
					local owner, blockOwner = disjoint(t, `share {share}`)
					local n = 0
					for i in blockOwner do
						if owner[i] then
							n += 1
						end
					end
					return n, #t.picks
				end)
			end
			for _, flip in { 1, -1 } do
				for _, fz in { { -10, 0, 10 }, { 0, 8, 12 } } do
					local n, ups = behind(Config.Bot.BlockStopShare, flip, fz)
					expect.truthy(ups >= 1, "a block goes up")
					if fz[1] == 0 then
						expect.truthy(n >= 3, `flip {flip}: lanes under the block draw diggers ({n})`)
					end
					local n1 = behind(1, flip, fz)
					expect.equal(n1, 0, `flip {flip} fz {fz[1]}: share 1, nobody digs behind a block`)
				end
			end
		end
	)

	test(
		"A-114: the join test runs on the stacked takes: a 2nd block on a shadow pays p x (s2 - s1); s2 = s1 = no stack",
		function()
			local s1 = Config.Bot.BlockStopShare
			local stackedAny, scenes = 0, 0
			for _, flip in { 1, -1 } do
				for _, fz in { { -10, 0, 10 }, { 0, 8, 12 }, { 5, 10, 15 }, { 0, 10, 14 } } do
					-- s2 = s1: 38accc9's board, no lane under two blocks.
					local same = Tune.withOverrides({ ["Bot.BlockStopShare2"] = s1 }, function()
						local s = scene(world(flip, fz))
						return checkGains(s, TeamIntent.shares(), `s2 = s1, flip {flip} fz {fz[1]}`)
					end)
					expect.equal(same, 0, `s2 = s1, flip {flip} fz {fz[1]}: no stacked block`)
					-- s2 = 1 (a second block stops the rest): the same gains rule, and some shadow gets two blocks.
					local n = Tune.withOverrides({ ["Bot.BlockStopShare2"] = 1 }, function()
						local s = scene(world(flip, fz))
						return checkGains(s, TeamIntent.shares(), `s2 = 1, flip {flip} fz {fz[1]}`)
					end)
					stackedAny += n
					scenes += 1
					-- The default s2 too (whatever it is): the gains still follow the takes.
					checkGains(
						scene(world(flip, fz)),
						TeamIntent.shares(),
						`default s2, flip {flip} fz {fz[1]}`
					)
				end
			end
			expect.truthy(stackedAny > 0, `s2 = 1 stacked no block in {scenes} scenes`)
		end
	)

	test("deterministic: the same scene twice = the same claims", function()
		local a = TeamIntent.claims(scene(world(1)).board)
		local b = TeamIntent.claims(scene(world(1)).board)
		expect.equal(count(a), count(b))
		for id, c in a do
			expect.equal(b[id].key, c.key)
			expect.equal(b[id].gain, c.gain)
		end
	end)
end
