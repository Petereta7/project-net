--!strict
-- T-097 part 2 slice 1: the defence from the team's intent board (BotBrain.intentDefence, behind Bot.IntentBoard).
--   * two blockers on a pin's line + cross: no claim holds a cell the block covers, no two bots claim the same cell,
--     and the same block moved to the other pin moves the defenders' claims with it (same coverage, mirrored side):
--     nothing is hard-wired to a role;
--   * a human standing on the most likely lane: no bot claims a cell the human covers, and a bot takes the next mass;
--   * overlap 0 on every scene (pins / middle x 0..2 blockers);
--   * reachability: every cell a bot claims passes the reach gate (a run by the ball's time, or a dive), a bot that can't
--     reach anything stays on base, and a bot left on base has no reachable uncovered cell it could have taken;
--   * deterministic: the same scene twice = the same picks;
--   * wiring: assign (6v6, the opponents' set) with Bot.IntentBoard 1 sends the non-blockers to their claimed cells'
--     receive points (defence "intent", no line / cross / deep / tip / mid role); commitDefence at the take-off commits
--     exactly the board's picks; Bot.IntentBoard 0 keeps T-090's roles.
--   * A-159: with our block up one bot takes the block-cover claim (Read.TipDepth behind the block's centre, its value
--     Bot.CoverClaimMass + the cells near it), only a bot that runs there by the contact; no cover without a block /
--     with Bot.BoardCover 0 (then the picks are the pre-A-159 ones); at the take-off commit only a cell's earliest
--     arriving member pre-dives (Bot.BoardPreDiveOwner); board 0 ignores all three knobs.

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
local MIN_P = Config.Bot.CommitMinP
local CONTACT_AT = 10
local NOW = CONTACT_AT - 0.55 -- the hitter's visible take-off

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

-- A world for the reach gate (now, the difficulty's reaction); the defence is side B (+X).
local function world(bots: { BotBrain.BotView }): BotBrain.World
	local traj = Trajectory.new(Vector3.new(-7, 16, 0), Vector3.zero, NOW)
	return {
		now = NOW,
		dt = 1 / 60,
		traj = traj,
		plan = BallSim.plan(traj),
		kind = "Spike",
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
		rng = BotBrain.rng(5),
		difficulty = 1,
	} :: any
end

-- 1..n blockers in front of a contact at `z` (the next ones toward the court's middle), side B.
local function block(z: number, n: number): { BotTeam.BlockView }
	local hw = Court.halfWidth() - 1
	local toward = if z > 0 then -1 else 1
	local out = {}
	for i = 1, n do
		local bz = math.clamp(z + toward * (i - 1) * Config.Block.Width, -hw, hw)
		table.insert(
			out,
			BotBrain.blockView(BotBrain.blockRoot(Vector3.new(2, STAND, bz), 1), 1, BotBrain.blockTop(1))
		)
	end
	return out
end

-- The back of side B: four defenders, the Z of each mirrored by `flip`.
local function defenders(flip: number): { BotBrain.BotView }
	return {
		bot(14, "B", Vector3.new(24, STAND, 14 * flip), 5),
		bot(15, "B", Vector3.new(24, STAND, -14 * flip), 1),
		bot(16, "B", Vector3.new(34, STAND, 3 * flip), 6),
		bot(13, "B", Vector3.new(12, STAND, -8 * flip), 4),
	}
end

local function read(
	z: number,
	blockers: { BotTeam.BlockView },
	members: { BotBrain.BotView }
): { BotTeam.LaneOdd }
	local visible = BotTeam.visible({
		side = -1,
		hitter = Vector3.new(-3, STAND, z),
		facing = Vector3.xAxis,
		contact = Vector3.new(-7, 16, z),
		contactAt = CONTACT_AT,
		speedPower = 1,
		blockers = blockers,
	})
	local defs: { BotTeam.Defender } = {}
	for _, b in members do
		table.insert(defs, { pos = b.pos, speed = Config.Movement.SprintSpeed, delay = BotBrain.reaction(1) })
	end
	return BotTeam.laneOdds(visible, visible.blockers, defs)
end

type Scene = {
	odds: { BotTeam.LaneOdd },
	members: { BotBrain.BotView },
	w: BotBrain.World,
	picks: { [number]: number },
	board: TeamIntent.Board,
}

local function scene(z: number, nb: number, members: { BotBrain.BotView }?): Scene
	local ms = members or defenders(1)
	local blockers = if nb > 0 then block(z, nb) else {}
	local odds = read(z, blockers, ms)
	local w = world(ms)
	local picks, board = BotBrain.intentDefence(w, "B", ms, odds, CONTACT_AT, MIN_P)
	return { odds = odds, members = ms, w = w, picks = picks, board = board, blockers = blockers } :: any
end

local function receivePoint(o: BotTeam.LaneOdd): (number, Vector3)
	local tR = Trajectory.timeAtHeight(o.traj, STAND + 0.2) or (o.traj.t0 + o.flight)
	return tR, Trajectory.positionAt(o.traj, tR)
end

local function runs(w: BotBrain.World, b: BotBrain.BotView, o: BotTeam.LaneOdd): boolean
	local tR, p = receivePoint(o)
	return BotBrain.motion.reaches(
		b.pos,
		Vector3.new(p.X, STAND, p.Z),
		b.stamina,
		BotBrain.reaction(1),
		w.now,
		tR - 0.1
	)
end

local function count(t: { [any]: any }): number
	local n = 0
	for _ in t do
		n += 1
	end
	return n
end

return function(test)
	-- T-253 B slice 4 (A-254): scenes found on the threat read before A-254 (tests/ReadPre254: Bot.ReadTiming 0, every
	-- read at Bot.ReadCharge); live twin: the row's "(today's read)" (T-253 B report slice 5, below)
	test = require("./ReadPre254")(test, {
		"assign on the opponents' set: Bot.IntentBoard 1 sends non-blockers to claimed cells, 0 keeps T-090 roles",
	})
	test(
		"two blockers on line + cross: claims avoid the block, no double claim, the other pin mirrors them",
		function()
			local right = scene(26, 2)
			local left = scene(-26, 2, defenders(-1))
			for _, s in { right, left } do
				expect.truthy(count(s.picks) >= 2, "at least two defenders claim a cell")
				local claims = TeamIntent.claims(s.board)
				local seen: { [number]: number } = {}
				for id, c in claims do
					for _, i in c.area do
						expect.truthy(seen[i] == nil, `cell {i} claimed by {seen[i]} and {id}`)
						seen[i] = id
						expect.equal(
							BotTeam.pathBlocked(s.odds[i].traj, (s :: any).blockers),
							false,
							`cell {i}: the block covers its path`
						)
					end
				end
			end
			local covR, overR = TeamIntent.coverage(right.board, NOW)
			local covL, overL = TeamIntent.coverage(left.board, NOW)
			expect.equal(overR, 0, "right: overlap 0")
			expect.equal(overL, 0, "left: overlap 0")
			expect.near(covR, covL, 0.02, "the mirrored scene covers the same share")
			local function meanZ(s: Scene): number
				local sum, n = 0, 0
				for _, i in s.picks do
					local _, p = receivePoint(s.odds[i])
					sum += p.Z
					n += 1
				end
				return sum / n
			end
			local zr, zl = meanZ(right), meanZ(left)
			expect.truthy(math.abs(zr + zl) <= 2, `claims mirror with the block: mean Z {zr} vs {zl}`)
			expect.truthy(math.abs(zr - zl) >= 2, `the claims moved with the block: mean Z {zr} vs {zl}`)
		end
	)

	test(
		"a human on the most likely lane: no bot claims a cell the human covers, a bot takes the next mass",
		function()
			local base = scene(26, 2)
			local _, top = receivePoint(base.odds[1])
			local ms = defenders(1)
			local human = bot(99, "B", Vector3.new(top.X, STAND, top.Z), 2, true)
			table.insert(ms, 1, human)
			local s = scene(26, 2, ms)
			local claims = TeamIntent.claims(s.board)
			local hc = claims[99]
			expect.truthy(hc ~= nil and hc.human and #hc.area >= 1, "the human's claim is posted")
			local mine: { [number]: boolean } = {}
			for _, i in (hc :: TeamIntent.Claim).area do
				mine[i] = true
			end
			-- (the read now scores the lanes against the human too, so the cell indices move: find the same lane's cell)
			local nearest, nd = 0, math.huge
			for i, o in s.odds do
				local _, p = receivePoint(o)
				local d = Vector3.new(p.X - top.X, 0, p.Z - top.Z).Magnitude
				if d < nd then
					nearest, nd = i, d
				end
			end
			expect.truthy(
				mine[nearest] == true,
				`the human covers the lane it stands on (cell {nearest}, {nd} studs)`
			)
			expect.equal(s.picks[99], nil, "the human gets no task")
			local others = 0
			for id, c in claims do
				if id ~= 99 then
					for _, i in c.area do
						expect.truthy(not mine[i], `bot {id} stacks on the human at cell {i}`)
					end
					if #c.area > 0 then
						others += 1
					end
				end
			end
			expect.truthy(others >= 1, "a bot takes the next uncovered mass")
			local _, over = TeamIntent.coverage(s.board, NOW)
			expect.equal(over, 0, "no overlap with the human")
		end
	)

	test("overlap 0 and the reach gate holds on pins / middle x 0..2 blockers; deterministic", function()
		local scenes = 0
		for _, z in { -26, -12, 0, 12, 26 } do
			for nb = 0, 2 do
				local s = scene(z, nb)
				local again = scene(z, nb)
				scenes += 1
				expect.equal(count(s.picks), count(again.picks), `z {z} nb {nb}: same pick count`)
				for id, i in s.picks do
					expect.equal(again.picks[id], i, `z {z} nb {nb}: bot {id} same pick`)
				end
				local _, over = TeamIntent.coverage(s.board, NOW)
				expect.equal(over, 0, `z {z} nb {nb}: overlap`)
				local claims = TeamIntent.claims(s.board)
				local covered: { [number]: boolean } = {}
				for _, c in claims do
					for _, i in c.area do
						covered[i] = true
					end
				end
				for _, b in s.members do
					local c = claims[b.id]
					if c and #c.area > 0 then
						-- every claimed cell: a run makes it, or a dive does (diveStart; checked through the gate's
						-- other half: a cell no run makes must be one a dive task reaches)
						for _, i in c.area do
							local o = s.odds[i]
							if not runs(s.w, b, o) then
								local tEnd = o.traj.t0 + o.flight
								local w2 = world(s.members)
								-- A-187: the gate asks diveStart (the old dive path), so the probe reads that path too
								-- (Bot.DiveSearch 0); at the default, preDive runs the search
								local probe = Tune.withOverrides(
									{ ["Bot.DiveSearch"] = 0 },
									BotBrain.preDive,
									w2,
									b,
									{
										cell = o.cell,
										p = 1,
										score = 0,
										traj = o.traj,
										flight = o.flight,
									}
								)
								expect.truthy(
									probe ~= nil and (probe.diveAt :: number) <= tEnd,
									`z {z} nb {nb}: bot {b.id} claims cell {i} it can't reach`
								)
							end
						end
					else
						-- left on base: every likely cell is covered by a claim or out of its run reach
						for i, o in s.odds do
							if o.p >= MIN_P and not covered[i] then
								expect.equal(
									runs(s.w, b, o),
									false,
									`z {z} nb {nb}: bot {b.id} idle, cell {i} open`
								)
							end
						end
					end
				end
			end
		end
		expect.equal(scenes, 15)
	end)

	test("a bot that can reach nothing stays on base", function()
		local ms = defenders(1)
		table.insert(ms, bot(17, "B", Vector3.new(Court.halfLength() + 40, STAND, 60), 3))
		local s = scene(26, 1, ms)
		expect.equal(s.picks[17], nil, "the far bot claims nothing")
		local c = TeamIntent.claims(s.board)[17]
		expect.truthy(c == nil or #c.area == 0, "its claim is base")
	end)

	-- The pin world of PartialBlock: A sets its opposite pin, B defends with its front row at the net.
	local function pinSet(): Trajectory.Trajectory
		local from = Vector3.new(-10, 9, 0)
		local old = Trajectory.new(from, Vector3.zero, 0)
		local point = BotTeam.attackPoint(-1, "opposite", 0)
		local dir, aim = BotBrain.setAim(from, point, -1)
		return TouchMath.buildSet(old, 0, dir, aim, false, 1)
	end

	local function pinWorld(traj: Trajectory.Trajectory, now: number): BotBrain.World
		local pin = Court.halfWidth() - Config.Bot.PinInset
		local bots: { BotBrain.BotView } = {
			bot(1, "A", Vector3.new(-10, STAND, 0), 1),
			bot(2, "A", Vector3.new(-6, STAND, pin), 2),
			bot(3, "A", Vector3.new(-30, STAND, -10), 3),
			bot(4, "A", Vector3.new(-40, STAND, 10), 4),
			bot(5, "A", Vector3.new(-40, STAND, -10), 5),
			bot(6, "A", Vector3.new(-25, STAND, 0), 6),
			bot(11, "B", Vector3.new(2, STAND, -pin), 2),
			bot(12, "B", Vector3.new(2, STAND, 0), 3),
			bot(13, "B", Vector3.new(2, STAND, pin), 4),
			bot(14, "B", Vector3.new(40, STAND, 14), 5),
			bot(15, "B", Vector3.new(40, STAND, -14), 1),
			bot(16, "B", Vector3.new(26, STAND, 0), 6),
		}
		return {
			now = now,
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
		}
	end

	local LIVE_COVER_NOW = 0.2 -- T-253 B report slice 5: the twin's read time (the scan by the twin)

	local function never(): boolean
		return false
	end

	-- The row's body with the read at `now` (T-253 B report slice 5: registered pinned and as its live twin).
	local function boardRow(now: number)
		local traj = pinSet()
		local roles0: { [string]: boolean } = {}
		local tasks0 = BotBrain.assign(pinWorld(traj, now), "B", never)
		for _, t in tasks0 do
			if t.defence then
				roles0[t.defence] = true
			end
		end
		expect.truthy(roles0.line or roles0.cross, "IntentBoard 0: T-090's read roles")
		-- A-159: the one role left on the board is its block-cover claim ("tip", at Read.TipDepth behind our block);
		-- with Bot.BoardCover 0 there is none.
		for _, cover in { 1, 0 } do
			Tune.withOverrides({ ["Bot.IntentBoard"] = 1, ["Bot.BoardCover"] = cover }, function()
				local tasks = BotBrain.assign(pinWorld(traj, now), "B", never)
				local intent, blocks, tips = 0, 0, 0
				local goals: { Vector3 } = {}
				for id, t in tasks do
					if id >= 11 then
						expect.truthy(
							t.defence == nil or t.defence == "intent" or (cover == 1 and t.defence == "tip"),
							`bot {id}: no fixed role, got {t.defence}`
						)
						if t.defence == "tip" then
							tips += 1
							expect.near(
								t.goal.X,
								Config.Bot.Read.TipDepth,
								1e-9,
								"the cover spot is TipDepth off the net"
							)
							table.insert(goals, t.goal)
						end
						if t.kind == "block" then
							blocks += 1
						elseif t.defence == "intent" then
							intent += 1
							expect.truthy(t.goal.X > 0, `bot {id}: its cell is on B's court`)
							table.insert(goals, t.goal)
						end
					end
				end
				expect.truthy(blocks >= 1, "the block still goes up")
				expect.truthy(intent >= 1, "defenders go to claimed cells")
				expect.truthy(tips <= 1, "at most one block cover")
				if cover == 1 then
					expect.equal(tips, 1, "with our block up one bot takes the block cover")
				end
				for a = 1, #goals do
					for b = a + 1, #goals do
						expect.truthy(
							(goals[a] - goals[b]).Magnitude > 1e-6,
							"two defenders on one receive point"
						)
					end
				end
			end)
		end
	end
	test(
		"assign on the opponents' set: Bot.IntentBoard 1 sends non-blockers to claimed cells, 0 keeps T-090 roles",
		function()
			boardRow(0.05)
		end
	)
	-- T-253 B report slice 5: the row above keeps its ReadPre254 pin. Its live twin reads the same set later. Scan
	-- (825e222e, today's read, no pin): boardRow(now) for now 0.05-1.60 step 0.05: blocks go up and defenders claim cells
	-- up to 0.90, but the block-cover claim is taken only at 0.20 (the cover spot is posted, 6 / 3 / 21.5-24.5, at every
	-- now up to 0.90; the auction gives it to nobody); from 0.95 the block is gone (blockers 0) and from 1.00 board 0 has
	-- no read roles. The twin runs 0.20. Mutant (by hand): BotBrain.boardCoverSpot returning nil fails it ("with our
	-- block up one bot takes the block cover").
	test(
		"assign on the opponents' set: Bot.IntentBoard 1 sends non-blockers to claimed cells, 0 keeps T-090 roles (today's read)",
		function()
			boardRow(LIVE_COVER_NOW)
		end
	)

	test("commitDefence at the take-off with Bot.IntentBoard 1 commits exactly the board's picks", function()
		local traj = pinSet()
		local tc = Trajectory.timeAtHeight(traj, 14) :: number
		local contact = Trajectory.positionAt(traj, tc)
		local facing = Vector3.xAxis
		local right = facing:Cross(Vector3.yAxis)
		local hand = Vector3.new(contact.X, STAND, contact.Z)
			- facing * Tune.get("Spike.HandForward")
			- right * Tune.get("Spike.HandSide")
		local now = tc - 0.5
		local function w(): BotBrain.World
			local x = pinWorld(traj, now)
			x.bots[2].pos = hand
			x.bots[2].facing = facing
			x.bots[2].airborne = true
			return x
		end
		Tune.withOverrides({ ["Bot.IntentBoard"] = 1 }, function()
			local w1 = w()
			local tasks, odds = BotBrain.commitDefence(w1, "B", w1.bots[2], nil)
			expect.truthy(odds ~= nil and #(odds :: any) > 0, "a read at the take-off")
			-- the same read and members commitDefence builds: B's non-blockers (the front row at the net blocks)
			local members: { BotBrain.BotView } = {}
			for _, b in w1.bots do
				if
					b.team == "B"
					and not (
						math.abs(b.pos.X) <= Config.Block.MaxNetDistance
						and BotTeam.isFront(b.position :: number)
					)
				then
					table.insert(members, b)
				end
			end
			local tc2 = BotBrain.predictContact(w1.traj, w1.bots[2], now, BotBrain.planEnd(w1.plan)) :: number
			local picks = BotBrain.intentDefence(w(), "B", members, odds :: any, tc2, Config.Bot.CommitMinP)
			expect.equal(count(tasks), count(picks), "one commit per pick")
			expect.truthy(count(picks) >= 1, "at least one commit")
			for id, i in picks do
				local t = tasks[id]
				expect.truthy(t ~= nil, `bot {id} picked a cell but got no task`)
				local tR, p = receivePoint((odds :: any)[i])
				if t.kind == "predive" then
					expect.truthy(t.diveAt ~= nil, "a pre-dive has its press")
				else
					expect.equal(t.defence, "commit")
					expect.near(t.goal.X, p.X, 1e-9)
					expect.near(t.goal.Z, p.Z, 1e-9)
					expect.near(t.goalAt, tR - 0.1, 1e-9)
				end
			end
			-- A human teammate on the top lane's receive point: the board gives it no task and no bot stacks on it
			-- (T-090's nearest-owner loop would hand the human that cell).
			local _, top = receivePoint((odds :: any)[1])
			local wh = w() -- bots[12] = id 16, a back-row defender
			wh.bots[12].pos = Vector3.new(top.X, STAND, top.Z)
			wh.bots[12].human = true
			local th = BotBrain.commitDefence(wh, "B", wh.bots[2], nil)
			expect.equal(th[16], nil, "the human gets no commit")
			for id, t in th do
				expect.truthy(
					Vector3.new(t.goal.X - top.X, 0, t.goal.Z - top.Z).Magnitude > 1e-6,
					`bot {id} commits onto the human's spot`
				)
			end
		end)
	end)

	-- A-159: the visible attack of `read` (for the cover spot)
	local function visibleOf(z: number, blockers: { BotTeam.BlockView }): BotTeam.VisibleAttack
		return BotTeam.visible({
			side = -1,
			hitter = Vector3.new(-3, STAND, z),
			facing = Vector3.xAxis,
			contact = Vector3.new(-7, 16, z),
			contactAt = CONTACT_AT,
			speedPower = 1,
			blockers = blockers,
		})
	end

	test(
		"A-159 block cover: one claim behind our block, by reach; none without a block or with BoardCover 0",
		function()
			local nScenes = 0
			for _, z in { 26, -26, 8 } do
				for _, nb in { 1, 2 } do
					local blockers = block(z, nb)
					local visible = visibleOf(z, blockers)
					local cover = BotBrain.boardCoverSpot(visible) :: Vector3
					expect.truthy(cover ~= nil, `z {z} nb {nb}: a block -> a cover spot`)
					local lo, hi = BotTeam.blockSpan(blockers)
					local hw = Court.halfWidth() - 1.5
					expect.near(cover.X, Config.Bot.Read.TipDepth, 1e-9, "TipDepth off the net on B's court")
					expect.near(
						cover.Z,
						math.clamp(((lo :: number) + (hi :: number)) / 2, -hw, hw),
						1e-4, -- Vector3 is float32
						"behind the block's centre"
					)
					-- the back row + one bot 4 studs behind the spot (it runs there by the contact)
					local ms = defenders(if z < 0 then -1 else 1)
					table.insert(ms, bot(17, "B", Vector3.new(cover.X + 4, STAND, cover.Z), 3))
					local odds = read(z, blockers, ms)
					for _, mass in { Config.Bot.CoverClaimMass, 1 } do
						Tune.withOverrides({ ["Bot.CoverClaimMass"] = mass }, function()
							local w = world(ms)
							local picks, board, covers =
								BotBrain.intentDefence(w, "B", ms, odds, CONTACT_AT, MIN_P, cover)
							local n = count(covers)
							expect.truthy(n <= 1, `z {z} nb {nb}: at most one block cover`)
							if mass >= 1 then
								expect.equal(
									n,
									1,
									`z {z} nb {nb}: worth more than any cell -> one bot covers the block`
								)
							end
							for id, spot in covers do
								expect.truthy(spot == cover, "the cover task's spot")
								expect.equal(picks[id], nil, "the cover bot claims no cell besides")
								local c = TeamIntent.claims(board)[id]
								expect.equal(c.key, "cover")
								expect.truthy(
									table.find(c.area, #odds + 1) ~= nil,
									"its claim holds the block's deflection cell"
								)
								local b = (nil :: any) :: BotBrain.BotView
								for _, m in ms do
									if m.id == id then
										b = m
									end
								end
								expect.truthy(
									BotBrain.motion.reaches(
										b.pos,
										cover,
										b.stamina,
										BotBrain.reaction(1),
										w.now,
										CONTACT_AT
									),
									"the cover bot runs there by the contact"
								)
							end
							local _, over = TeamIntent.coverage(board, NOW)
							expect.equal(over, 0, `z {z} nb {nb}: overlap 0 with the cover claim`)
						end)
					end
					-- no cover given = the pre-A-159 board, pick for pick
					local p0, _, c0 = BotBrain.intentDefence(world(ms), "B", ms, odds, CONTACT_AT, MIN_P)
					local p1 = BotBrain.intentDefence(world(ms), "B", ms, odds, CONTACT_AT, MIN_P, nil)
					expect.equal(count(c0), 0, "no cover spot -> no cover claim")
					expect.equal(count(p0), count(p1))
					for id, i in p0 do
						expect.equal(p1[id], i)
					end
					nScenes += 1
				end
			end
			expect.equal(nScenes, 6)
			-- no block, or the knob off: no spot
			expect.equal(BotBrain.boardCoverSpot(visibleOf(26, {})), nil, "no block -> no cover")
			Tune.withOverrides({ ["Bot.BoardCover"] = 0 }, function()
				expect.equal(
					BotBrain.boardCoverSpot(visibleOf(26, block(26, 1))),
					nil,
					"BoardCover 0 -> no cover"
				)
			end)
			-- the reach gate: a bot that can't run to the spot by the contact never takes it, even when it is worth more
			-- than every cell (mutation: a gate that lets the cover through gives this bot the cover)
			local blockers = block(26, 1)
			local cover = BotBrain.boardCoverSpot(visibleOf(26, blockers)) :: Vector3
			Tune.withOverrides({ ["Bot.CoverClaimMass"] = 1 }, function()
				local far = { bot(17, "B", Vector3.new(Court.halfLength() + 40, STAND, 60), 3) }
				local odds = read(26, blockers, far)
				local _, _, covers =
					BotBrain.intentDefence(world(far), "B", far, odds, CONTACT_AT, MIN_P, cover)
				expect.equal(count(covers), 0, "the far bot can't cover the block")
				local near = { bot(17, "B", Vector3.new(cover.X + 4, STAND, cover.Z), 3) }
				local odds2 = read(26, blockers, near)
				local _, b2, c2 =
					BotBrain.intentDefence(world(near), "B", near, odds2, CONTACT_AT, MIN_P, cover)
				expect.equal(count(c2), 1, "a bot in reach takes the cover worth 1")
				expect.truthy(TeamIntent.claims(b2)[17].gain >= 1 - 1e-9, "its gain counts the cover mass")
			end)
		end
	)

	test(
		"A-159 pre-dive at the take-off commit only by the cell's earliest-arriving member (Bot.BoardPreDiveOwner)",
		function()
			local traj = pinSet()
			local tc = Trajectory.timeAtHeight(traj, 14) :: number
			local contact = Trajectory.positionAt(traj, tc)
			local facing = Vector3.xAxis
			local right = facing:Cross(Vector3.yAxis)
			local hand = Vector3.new(contact.X, STAND, contact.Z)
				- facing * Tune.get("Spike.HandForward")
				- right * Tune.get("Spike.HandSide")
			-- the back row shifted 5 studs back and 6 toward -Z (a scan of leads 0.25..0.6 x shifts: owner 0 pre-dives 3
			-- bots here, owner 1 keeps one owner's dive and turns two into runs)
			local function w(): BotBrain.World
				local x = pinWorld(traj, tc - 0.5)
				x.bots[2].pos = hand
				x.bots[2].facing = facing
				x.bots[2].airborne = true
				for k = 10, 12 do
					local p = x.bots[k].pos
					x.bots[k].pos = Vector3.new(p.X + 5, STAND, p.Z - 6)
				end
				return x
			end
			local function arrival(b: BotBrain.BotView, at: Vector3): number
				local d = Vector3.new(b.pos.X - at.X, 0, b.pos.Z - at.Z).Magnitude
				return BotBrain.reaction(1) + BotBrain.motion.travel(d, b.stamina)
			end
			local out: { [number]: { [number]: BotBrain.Task } } = {}
			for _, own in { 0, 1 } do
				Tune.withOverrides({ ["Bot.IntentBoard"] = 1, ["Bot.BoardPreDiveOwner"] = own }, function()
					local w1 = w()
					out[own] = BotBrain.commitDefence(w1, "B", w1.bots[2], nil)
				end)
			end
			local members: { BotBrain.BotView } = {}
			for _, b in w().bots do
				if b.team == "B" and b.pos.X > Config.Block.MaxNetDistance then
					table.insert(members, b)
				end
			end
			local dives0, moved = 0, 0
			for _, b in members do
				local t0, t1 = out[0][b.id], out[1][b.id]
				if t0 and t0.kind == "predive" then
					dives0 += 1
					expect.truthy(t1 ~= nil, `bot {b.id}: still committed at owner 1`)
					if t1.kind == "predive" then
						-- the cell's owner: the same dive
						expect.equal(t1.diveAt, t0.diveAt, `bot {b.id}: the owner's dive is unchanged`)
						expect.truthy(t1.goal == t0.goal, `bot {b.id}: the owner's dive goal is unchanged`)
					else
						-- not the owner: it runs to the cell's receive point, and a teammate gets there first
						moved += 1
						expect.equal(t1.defence, "commit", `bot {b.id}: a non-owner runs`)
						local first = arrival(b, t1.goal)
						local earlier = false
						for _, o in members do
							if o.id ~= b.id and arrival(o, t1.goal) < first then
								earlier = true
							end
						end
						expect.truthy(earlier, `bot {b.id}: lost its dive but is its cell's earliest member`)
					end
				elseif t0 then
					expect.truthy(t1 ~= nil and t1.kind == t0.kind, `bot {b.id}: a run stays a run`)
				end
			end
			expect.truthy(dives0 >= 2, `owner 0: the scene pre-dives several bots ({dives0})`)
			expect.truthy(moved >= 1, `owner 1: a non-owner's pre-dive becomes a run ({moved})`)
			expect.truthy(dives0 - moved >= 1, `owner 1: an owner still pre-dives ({dives0 - moved})`)
		end
	)

	test(
		"A-159: board 0 ignores BoardCover / CoverClaimMass / BoardPreDiveOwner (assign + commitDefence)",
		function()
			local traj = pinSet()
			local tc = Trajectory.timeAtHeight(traj, 14) :: number
			local function key(tasks: { [number]: BotBrain.Task }): string
				local ids = {}
				for id in tasks do
					table.insert(ids, id)
				end
				table.sort(ids)
				local out = {}
				for _, id in ids do
					local t = tasks[id]
					table.insert(out, `{id}:{t.kind}:{t.defence}:{t.goal}:{t.goalAt}:{t.diveAt}:{t.jumpAt}`)
				end
				return table.concat(out, "|")
			end
			local function both(): string
				local a = key(BotBrain.assign(pinWorld(traj, 0.05), "B", never))
				local wc = pinWorld(traj, tc - 0.5)
				wc.bots[2].airborne = true
				return a .. "#" .. key((BotBrain.commitDefence(wc, "B", wc.bots[2], nil)))
			end
			local ref = both()
			Tune.withOverrides(
				{ ["Bot.BoardCover"] = 0, ["Bot.CoverClaimMass"] = 0.9, ["Bot.BoardPreDiveOwner"] = 0 },
				function()
					expect.equal(both(), ref, "board 0: the A-159 knobs change nothing")
				end
			)
		end
	)

	test(
		"defenceCoverage: one rule for every arm (spot within reach + the reach gate; humans by position)",
		function()
			local sc = scene(8, 0)
			local top = sc.odds[1]
			local _, p = receivePoint(top)
			local at = Vector3.new(p.X, STAND, p.Z)
			local total = 0
			for _, o in sc.odds do
				total += o.p
			end
			local a = bot(21, "B", at, 6)
			local b = bot(22, "B", at, 1)
			local one, over1 = BotBrain.defenceCoverage(sc.w, { a }, sc.odds, {})
			expect.truthy(one >= top.p / total - 1e-9, "a bot on the top cell's receive point covers it")
			expect.equal(over1, 0)
			local two, over2 = BotBrain.defenceCoverage(sc.w, { a, b }, sc.odds, {})
			expect.near(two, one, 1e-9)
			expect.near(over2, 1, 1e-9) -- two bodies on one spot: everything they cover, they cover twice
			-- a spot named in `spots` the bot can't reach in time covers nothing; a human there covers it (visible state)
			-- R-184 (one ball): placed 100 studs from the spot, not at a fixed (80, 60): on the T-155 ball the top lane's
			-- receive point is deep at (55.5, 27.7), 40 studs from (80, 60), and a dive from there reaches it.
			local farPos = at + Vector3.new(60, 0, 80)
			local far = bot(23, "B", farPos, 5)
			local none = BotBrain.defenceCoverage(sc.w, { far }, sc.odds, { [23] = at })
			expect.equal(none, 0)
			local h = bot(24, "B", farPos, 5, true)
			local hc = BotBrain.defenceCoverage(sc.w, { h }, sc.odds, { [24] = at })
			expect.near(hc, one, 1e-9)
			-- the empty read
			local z0, o0 = BotBrain.defenceCoverage(sc.w, { a }, {}, {})
			expect.equal(z0, 0)
			expect.equal(o0, 0)
		end
	)

	test(
		"commitDefence's intentAudit: recording only (same tasks, same rng), both arms, = defenceCoverage",
		function()
			local traj = pinSet()
			local tc = Trajectory.timeAtHeight(traj, 14) :: number
			local contact = Trajectory.positionAt(traj, tc)
			local facing = Vector3.xAxis
			local right = facing:Cross(Vector3.yAxis)
			local hand = Vector3.new(contact.X, STAND, contact.Z)
				- facing * Tune.get("Spike.HandForward")
				- right * Tune.get("Spike.HandSide")
			local now = tc - 0.5
			local function w(audit: { [string]: any }?): BotBrain.World
				local x = pinWorld(traj, now)
				x.bots[2].pos = hand
				x.bots[2].facing = facing
				x.bots[2].airborne = true
				x.intentAudit = audit
				return x
			end
			for _, arm in { 0, 1 } do
				Tune.withOverrides({ ["Bot.IntentBoard"] = arm }, function()
					local plain = w(nil)
					local t0 = BotBrain.commitDefence(plain, "B", plain.bots[2], nil)
					local audit: { [string]: any } = {}
					local wa = w(audit)
					local t1, odds = BotBrain.commitDefence(wa, "B", wa.bots[2], nil)
					expect.equal(count(t1), count(t0), `arm {arm}: the audit changes no task`)
					for id, t in t0 do
						expect.truthy(t1[id] ~= nil, `arm {arm}: bot {id} lost its task`)
						expect.equal(t1[id].kind, t.kind)
						expect.near((t1[id].goal - t.goal).Magnitude, 0, 1e-9)
					end
					expect.equal(
						BotBrain.next(wa.rng),
						BotBrain.next(plain.rng),
						`arm {arm}: the audit draws no rng`
					)
					expect.equal(audit.team, "B")
					expect.equal(audit.hitter, wa.bots[2].id)
					expect.equal(audit.board, arm == 1)
					local members: { BotBrain.BotView } = {}
					local spots: { [number]: Vector3 } = {}
					local nB = 0
					for _, b in wa.bots do
						if b.team == "B" then
							nB += 1
							if
								not (
									math.abs(b.pos.X) <= Config.Block.MaxNetDistance
									and BotTeam.isFront(b.position :: number)
								)
							then
								table.insert(members, b)
								spots[b.id] = if t1[b.id] then t1[b.id].goal else b.pos
							end
						end
					end
					expect.equal(audit.blockers, nB - #members)
					expect.equal(audit.defenders, #members)
					local cov, over = BotBrain.defenceCoverage(w(nil), members, odds :: any, spots)
					expect.near(audit.coverage, cov, 1e-9)
					expect.near(audit.overlap, over, 1e-9)
					expect.truthy(cov > 0 and cov <= 1 + 1e-9, `arm {arm}: coverage in (0, 1], got {cov}`)
				end)
			end
		end
	)
end
