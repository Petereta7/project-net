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
	-- T-155: bot scenes / seeds found on the pre-T-155 ball, kept on it until B re-finds them (tests/OldBall)
	test = require("./OldBall")(test, {
		"defenceCoverage: one rule for every arm (spot within reach + the reach gate; humans by position)",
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
								local probe = BotBrain.preDive(
									w2,
									b,
									{ cell = o.cell, p = 1, score = 0, traj = o.traj, flight = o.flight }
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

	local function never(): boolean
		return false
	end

	test(
		"assign on the opponents' set: Bot.IntentBoard 1 sends non-blockers to claimed cells, 0 keeps T-090 roles",
		function()
			local traj = pinSet()
			local roles0: { [string]: boolean } = {}
			local tasks0 = BotBrain.assign(pinWorld(traj, 0.05), "B", never)
			for _, t in tasks0 do
				if t.defence then
					roles0[t.defence] = true
				end
			end
			expect.truthy(roles0.line or roles0.cross, "IntentBoard 0: T-090's read roles")
			Tune.withOverrides({ ["Bot.IntentBoard"] = 1 }, function()
				local tasks = BotBrain.assign(pinWorld(traj, 0.05), "B", never)
				local intent, blocks = 0, 0
				local goals: { Vector3 } = {}
				for id, t in tasks do
					if id >= 11 then
						expect.truthy(
							t.defence == nil or t.defence == "intent",
							`bot {id}: no fixed role, got {t.defence}`
						)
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
			local far = bot(23, "B", Vector3.new(80, STAND, 60), 5)
			local none = BotBrain.defenceCoverage(sc.w, { far }, sc.odds, { [23] = at })
			expect.equal(none, 0)
			local h = bot(24, "B", Vector3.new(80, STAND, 60), 5, true)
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
