--!strict
-- T-097 part 2, A-124 (b): on board 1 the defence read keeps a cell our block covers at (1 - Bot.BlockStopShare) of its
-- mass (BotTeam.laneOdds' shadowKeep, BotBrain.readShadowKeep); board 0 reads as before.
--   * (1) the option is the read: nil / 0 = the read before (same cells, same p, bit for bit); 1 = the read with no
--     block at all (the block only re-weights); k in (0, 1): every shadowed cell keeps k x its no-block weight against
--     the open cells, the open cells keep their own ratios, the masses sum to 1, the open + shadowed cells together are
--     exactly the no-block cells;
--   * (2) A-102's seal row: the hand scene (a pin contact at Z +16 / +18 / +22, one blocker sealing it, the back four
--     of side B): on board 1 a claimed receive point is within dive reach (BotTeam.diveReach) of the seam (54, +16), on a
--     shadowed cell (the kept mass is what draws it there). The read's mass at the seam cells themselves is small (the
--     softmax favours the deep corner), so the nearest claim is ~12.3 studs off, not A-102's 6 (Q in QUESTIONS).
--     Mutation: keep 0 (the read before A-124 b) -> nearest claim ~34.6 studs, past dive reach;
--   * (3) wiring: readShadowKeep = 1 - BlockStopShare on board 1 with Bot.ReadShadowKeep 1, nil on board 0 or with
--     ReadShadowKeep 0 (the default, Q-086); commitDefence's take-off read keeps shadowed cells on board 1 (IntentKeep 0
--     and 1) and drops them on board 0.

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
local SEAM = Vector3.new(54, STAND, 16) -- A-102

local function bot(id: number, team: string, pos: Vector3, position: number): BotBrain.BotView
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
	}
end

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

-- The back of side B (the hand scene's defence).
local function defenders(): { BotBrain.BotView }
	return {
		bot(14, "B", Vector3.new(24, STAND, 14), 5),
		bot(15, "B", Vector3.new(24, STAND, -14), 1),
		bot(16, "B", Vector3.new(34, STAND, 3), 6),
		bot(13, "B", Vector3.new(12, STAND, -8), 4),
	}
end

local function visibleAt(z: number, blockers: { BotTeam.BlockView }): BotTeam.VisibleAttack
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

local function defs(members: { BotBrain.BotView }): { BotTeam.Defender }
	local out: { BotTeam.Defender } = {}
	for _, b in members do
		table.insert(out, { pos = b.pos, speed = Config.Movement.SprintSpeed, delay = BotBrain.reaction(1) })
	end
	return out
end

local function key(c: Vector3): string
	return `{c.X},{c.Z}`
end

local function byCell(odds: { BotTeam.LaneOdd }): { [string]: BotTeam.LaneOdd }
	local out = {}
	for _, o in odds do
		out[key(o.cell)] = o
	end
	return out
end

local function receivePoint(o: BotTeam.LaneOdd): Vector3
	local tR = Trajectory.timeAtHeight(o.traj, STAND + 0.2) or (o.traj.t0 + o.flight)
	return Trajectory.positionAt(o.traj, tR)
end

local function flat(a: Vector3, b: Vector3): number
	return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

-- The seal scene: contact at Z `z`, `nb` blockers, the back four; the read at `keep` and the board's picks.
local function seal(z: number, nb: number, keep: number?)
	local ms = defenders()
	local blockers = block(z, nb)
	local v = visibleAt(z, blockers)
	local odds = BotTeam.laneOdds(v, v.blockers, defs(ms), nil, nil, keep)
	local picks, board = BotBrain.intentDefence(world(ms), "B", ms, odds, CONTACT_AT, MIN_P)
	-- the nearest claimed receive point to the seam, and the claimed mass that is shadowed
	local best, bestD, shadowMass = nil, math.huge, 0
	for _, c in TeamIntent.claims(board) do
		for _, i in c.area do
			local d = flat(receivePoint(odds[i]), SEAM)
			if d < bestD then
				best, bestD = odds[i], d
			end
			if odds[i].shadowed then
				shadowMass += odds[i].p
			end
		end
	end
	return { odds = odds, picks = picks, board = board, nearest = best, dist = bestD, shadowMass = shadowMass }
end

local KEEP = 1 - Config.Bot.BlockStopShare

return function(test)
	test(
		"A-124 (b) row 1: the option is the read (nil = 0 = before, 1 = no block, k re-weights the shadow)",
		function()
			for _, z in { 18, -18, 0 } do
				for nb = 1, 2 do
					local ms = defenders()
					local blockers = block(z, nb)
					local v = visibleAt(z, blockers)
					local d = defs(ms)
					local before = BotTeam.laneOdds(v, v.blockers, d)
					local zero = BotTeam.laneOdds(v, v.blockers, d, nil, nil, 0)
					local free = BotTeam.laneOdds(v, {}, d)
					local one = BotTeam.laneOdds(v, v.blockers, d, nil, nil, 1)
					local tag = `z {z} x {nb} blockers`
					expect.equal(#zero, #before, `{tag}: keep 0 = the read before (count)`)
					for i, o in before do
						expect.equal(zero[i].cell, o.cell, `{tag}: keep 0 cell {i}`)
						expect.equal(zero[i].p, o.p, `{tag}: keep 0 p {i}`)
						expect.equal(zero[i].shadowed, nil, `{tag}: keep 0 carries no shadow flag`)
					end
					expect.equal(#one, #free, `{tag}: keep 1 = the cells with no block`)
					local freeBy = byCell(free)
					for _, o in one do
						local f = freeBy[key(o.cell)]
						expect.truthy(f ~= nil, `{tag}: keep 1 has a cell the free read hasn't`)
						expect.near(o.p, (f :: BotTeam.LaneOdd).p, 1e-9, `{tag}: keep 1 p = the free read's`)
					end
					local kept = BotTeam.laneOdds(v, v.blockers, d, nil, nil, KEEP)
					expect.equal(#kept, #free, `{tag}: keep k keeps every no-block cell`)
					local sum, nShadow = 0, 0
					local beforeBy = byCell(before)
					local ref: BotTeam.LaneOdd? = nil -- an open cell to take ratios against
					for _, o in kept do
						sum += o.p
						local shadowed = o.shadowed == true
						expect.equal(
							shadowed,
							BotTeam.pathBlocked(o.traj, v.blockers),
							`{tag}: the shadow flag is pathBlocked`
						)
						expect.equal(
							shadowed,
							beforeBy[key(o.cell)] == nil,
							`{tag}: shadowed = dropped by the read before`
						)
						if shadowed then
							nShadow += 1
						elseif ref == nil then
							ref = o
						end
					end
					expect.near(sum, 1, 1e-9, `{tag}: masses sum to 1`)
					expect.truthy(nShadow >= 1, `{tag}: the block shadows a cell`)
					local r = ref :: BotTeam.LaneOdd
					local rf = freeBy[key(r.cell)]
					for _, o in kept do
						local f = freeBy[key(o.cell)]
						local want = (f.p / rf.p) * (if o.shadowed then KEEP else 1)
						expect.near(
							o.p / r.p,
							want,
							1e-6 * math.max(1, want),
							`{tag}: ratio vs the open reference`
						)
					end
				end
			end
		end
	)

	test(
		"A-124 (b) row 2 (A-102 seal): a 1-blocker seal puts a claim within dive reach of (54, +16); keep 0 doesn't",
		function()
			local reach = BotTeam.diveReach()
			for _, z in { 16, 18, 22 } do
				local on = seal(z, 1, KEEP)
				local off = seal(z, 1, nil)
				local tag =
					`contact Z {z}: nearest claim {math.floor(on.dist * 100) / 100}, keep 0 {math.floor(
						off.dist * 100
					) / 100}, dive reach {reach}`
				expect.truthy(
					on.nearest ~= nil and on.dist <= reach,
					`{tag}: a claim within dive reach of the seam`
				)
				expect.truthy(on.shadowMass > 0, `{tag}: the shadow's kept mass is claimed`)
				expect.truthy(
					(on.nearest :: BotTeam.LaneOdd).shadowed == true,
					`{tag}: the claim nearest the seam is a shadowed cell`
				)
				-- the mutation (the read before A-124 b): nobody within dive reach of the seam
				expect.truthy(off.dist > reach, `{tag}: keep 0 leaves the seam to nobody`)
			end
		end
	)

	test("A-124 (b) row 3: readShadowKeep and commitDefence's read follow the board", function()
		Tune.withOverrides({ ["Bot.IntentBoard"] = 0, ["Bot.ReadShadowKeep"] = 1 }, function()
			expect.equal(BotBrain.readShadowKeep(), nil, "board 0: no keep")
		end)
		Tune.withOverrides({ ["Bot.IntentBoard"] = 1, ["Bot.ReadShadowKeep"] = 0 }, function()
			expect.equal(BotBrain.readShadowKeep(), nil, "board 1, ReadShadowKeep 0: no keep")
		end)
		expect.equal(Config.Bot.ReadShadowKeep, 0, "off by default (Q-086)")
		for _, s in { 0.62, 0.3, 1 } do
			Tune.withOverrides(
				{ ["Bot.IntentBoard"] = 1, ["Bot.ReadShadowKeep"] = 1, ["Bot.BlockStopShare"] = s },
				function()
					expect.near(BotBrain.readShadowKeep() :: number, 1 - s, 1e-12, `board 1, share {s}`)
				end
			)
		end
		-- commitDefence at the take-off (IntentDefence.spec's pin set): B's front row at the net blocks the visible spike
		local function pinSet(): Trajectory.Trajectory
			local from = Vector3.new(-10, 9, 0)
			local old = Trajectory.new(from, Vector3.zero, 0)
			local point = BotTeam.attackPoint(-1, "opposite", 0)
			local dir, aim = BotBrain.setAim(from, point, -1)
			return TouchMath.buildSet(old, 0, dir, aim, false, 1)
		end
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
			local pin = Court.halfWidth() - Config.Bot.PinInset
			local x = world({
				bot(1, "A", Vector3.new(-10, STAND, 0), 1),
				bot(2, "A", hand, 2),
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
			})
			x.now = now
			x.traj = traj
			x.plan = BallSim.plan(traj)
			x.kind = "Set"
			x.toucher = 1
			x.bots[2].facing = facing
			x.bots[2].airborne = true
			return x
		end
		local function shadowed(odds: { BotTeam.LaneOdd }?): number
			local n = 0
			for _, o in odds or {} do
				if o.shadowed then
					n += 1
				end
			end
			return n
		end
		local got: { [string]: number } = {}
		for _, arm in { { 0, 0 }, { 1, 0 }, { 1, 1 } } do
			Tune.withOverrides(
				{ ["Bot.IntentBoard"] = arm[1], ["Bot.IntentKeep"] = arm[2], ["Bot.ReadShadowKeep"] = 1 },
				function()
					local x = w()
					local _, odds = BotBrain.commitDefence(x, "B", x.bots[2], nil)
					expect.truthy(
						odds ~= nil and #(odds :: any) > 0,
						`board {arm[1]} keep {arm[2]}: a take-off read`
					)
					got[`{arm[1]}{arm[2]}`] = shadowed(odds)
				end
			)
		end
		expect.equal(got["00"], 0, "board 0 drops the shadow")
		expect.truthy(got["10"] >= 1, `board 1 IntentKeep 0 keeps the shadow ({got["10"]})`)
		expect.truthy(got["11"] >= 1, `board 1 IntentKeep 1 keeps the shadow ({got["11"]})`)
	end)
end
