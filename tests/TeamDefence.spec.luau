--!strict
-- T-090: team defence — read-based spots, the open-lane read, pre-dive, the backup helper, the attacker's aim draw, and
-- the VisibleAttack rule (no aim / target reaches the defence).

local AttackProbe = require("../src/shared/AttackProbe")
local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotLimits = require("../src/shared/BotLimits")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local DiveMath = require("../src/shared/DiveMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

-- T-116: rows whose scenarios were built for the old human-like limits run with them on file (Bot.HumanLimits 1;
-- perfect bots have more time, so these hand-made situations no longer arise at the defaults).
-- T-229: the R-074 off-target pass on today's set box (the pinned row keeps (-30, -8) in 0.9 s under SetT155). Scan:
-- landing x -44..-16 x z -24..8 (step 2) x flight 0.6..1.6 s (step 0.1), 2805 passes, kept where the row passes and the
-- backupMeets-always-met mutant fails it: 523, every one at flight 1.4-1.6 s (a 0.6-1.3 s pass now reaches the taller
-- box before the visible-touch time, so the backup presses into a live ball and the "landed" property can't show). The
-- old landing at 1.5 s is interior (all 8 landing neighbours and 1.4 / 1.6 s kept).
local R074_LIVE = { x = -30, z = -8, flight = 1.5 }

local function humanLimits(fn: () -> ()): () -> ()
	return function()
		Tune.withOverrides({ ["Bot.HumanLimits"] = 1 }, fn)
	end
end

local STAND = BotBrain.STANDING_Y
local R = Config.Bot.Read
local SPEED = Config.Movement.SprintSpeed

-- Hitter on side A (X < 0) at the net, contact `z`; the defence is side B (+X).
local function visibleAt(z: number, blockers: { BotTeam.BlockView }): BotTeam.VisibleAttack
	return BotTeam.visible({
		side = -1,
		hitter = Vector3.new(-3, STAND, z),
		facing = Vector3.xAxis,
		contact = Vector3.new(-7, 16, z), -- a pin contact: Formations.PinNetDistance off the net
		contactAt = 10,
		speedPower = 1,
		blockers = blockers,
	})
end

-- 1..3 blockers in front of a contact at `z` (the next ones toward the court's middle).
local function block(z: number, n: number): { BotTeam.BlockView }
	local hw = Court.halfWidth() - 1
	local toward = if z > 0 then -1 else 1
	local out = {}
	for i = 1, n do
		local bz = math.clamp(z + toward * (i - 1) * Config.Block.Width, -hw, hw)
		table.insert(out, { pos = Vector3.new(1.5, STAND, bz), top = BotBrain.blockTop(0) })
	end
	return out
end

local function members(n: number): { BotTeam.ReadMember }
	local out = {}
	for i = 1, n do
		table.insert(out, { id = i, pos = Vector3.new(30, STAND, -24 + 12 * (i - 1)), speed = SPEED })
	end
	return out
end

local function shadowOf(v: BotTeam.VisibleAttack, x: number): (number, number)
	local lo, hi = BotTeam.blockSpan(v.blockers)
	local a, b = BotTeam.rayZ(v.contact, lo :: number, x), BotTeam.rayZ(v.contact, hi :: number, x)
	return math.min(a, b), math.max(a, b)
end

return function(test)
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"R-074: behind a human owner the backup is no setter / attacker; a steep serve is past its box by the visible-touch time: cover",
	})
	-- T-226: rows replaying scenes / log cases / MatchSim counts found on the spike before T-226 (tests/SpikePre226)
	test = require("./SpikePre226")(test, {
		"block window: one spike = blockPlan; a window centres the box on its crossing band",
		"T-229 mutation: a block window planned on its last spike fails the block-window row",
	})
	-- T-225: the R-074 backup scene was built on the set box before T-225 (a taller box presses earlier, before the pass lands)
	test = require("./SetT155")(test, {
		"R-074: an off-target pass gets a backup with no attack option (no press: the ball has landed by the visible-touch time); on target none",
		"T-229 mutation: backupMeets always met fails the R-074 off-target row (pinned)",
	})
	test = require("./BallTime1")(test, {
		"pre-dive: only when the run is too late and the dive's hit window covers the predicted arrival",
		"R-074: behind a human owner the backup is no setter / attacker; a steep serve is past its box by the visible-touch time: cover",
		"R-074: an off-target pass gets a backup with no attack option (no press: the ball has landed by the visible-touch time); on target none",
		"T-229 mutation: backupMeets always met fails the R-074 off-target row (pinned)",
		"block window: one spike = blockPlan; a window centres the box on its crossing band",
		"T-229 mutation: a block window planned on its last spike fails the block-window row",
		"block window: hitter contacts half a step off the read stay well inside the box (< -0.3 studs)",
	})
	test(
		"readDefence: line / cross / deep / tip / mid for left pin, middle and right pin with 1..3 blockers",
		function()
			local hw = Court.halfWidth() - 1.5
			for _, z in { -26, 0, 26 } do
				for nb = 1, 3 do
					local v = visibleAt(z, block(z, nb))
					local spots, roles = BotTeam.readDefence(v, members(6 - nb))
					local byRole: { [string]: Vector3 } = {}
					local n = 0
					for id, p in spots do
						n += 1
						byRole[roles[id]] = p
						expect.truthy(
							p.X > 0 and p.X <= Court.halfLength(),
							`z {z} nb {nb}: {roles[id]} in B's court {p}`
						)
						expect.truthy(
							math.abs(p.Z) <= hw + 1e-9,
							`z {z} nb {nb}: {roles[id]} inside the lines`
						)
						expect.near(p.Y, STAND, 1e-9)
					end
					expect.equal(n, 6 - nb, "every non-blocker gets a spot")
					local lo, hi = BotTeam.blockSpan(v.blockers)
					local centre = ((lo :: number) + (hi :: number)) / 2
					-- The line side is the hitter's side of the block (a hitter square on it: its own Z sign, + for 0).
					local lineSign = if z > centre + 0.5
						then 1
						elseif z < centre - 0.5 then -1
						elseif z ~= 0 then math.sign(z)
						else 1
					local line, cross = byRole.line, byRole.cross
					expect.near(line.X, R.LineDepth, 1e-4)
					expect.near(cross.X, R.CrossDepth, 1e-4)
					local llo, lhi = shadowOf(v, R.LineDepth)
					local clo, chi = shadowOf(v, R.CrossDepth)
					local lineEdge = if lineSign > 0 then lhi else llo
					local crossEdge = if lineSign > 0 then clo else chi
					-- Line: just outside the shadow's sideline edge (or held at the sideline); cross: past the inside edge.
					local lineWant = math.clamp(lineEdge + lineSign * R.ShadowGap, -hw, hw)
					local crossWant = math.clamp(crossEdge - lineSign * R.ShadowGap, -hw, hw)
					expect.near(line.Z, lineWant, 1e-4, `z {z} nb {nb} line`)
					expect.near(cross.Z, crossWant, 1e-4, `z {z} nb {nb} cross`)
					expect.truthy(
						(cross.Z - line.Z) * lineSign < 0,
						`z {z} nb {nb}: cross on the other side of the block`
					)
					if nb <= 2 then
						local tip, deep = byRole.tip, byRole.deep
						expect.near(tip.X, R.TipDepth, 1e-4)
						expect.near(tip.Z, math.clamp(centre, -hw, hw), 1e-4, "tip / cover behind the block")
						expect.near(deep.X, R.DeepDepth, 1e-4)
						local dlo, dhi = shadowOf(v, R.DeepDepth)
						local room = dlo > -hw or dhi < hw -- some in-court Z is outside the shadow at that depth
						expect.truthy(
							not room or deep.Z < dlo or deep.Z > dhi,
							`z {z} nb {nb}: deep {deep.Z} outside the shadow`
						)
					else
						expect.equal(byRole.tip, nil, "3 non-blockers: line, cross, deep")
						expect.truthy(byRole.deep ~= nil)
					end
				end
			end
		end
	)

	test(
		"readDefence: no block -> the shadow is the hitter's own line; each spot takes the earliest arrival",
		function()
			local v = visibleAt(20, {})
			local spots, roles = BotTeam.readDefence(v, members(5))
			local byRole: { [string]: Vector3 } = {}
			for id, p in spots do
				byRole[roles[id]] = p
			end
			expect.near(byRole.line.Z, BotTeam.rayZ(v.contact, 20, R.LineDepth) + R.ShadowGap, 1e-9)
			expect.near(byRole.cross.Z, BotTeam.rayZ(v.contact, 20, R.CrossDepth) - R.ShadowGap, 1e-9)
			expect.near(byRole.tip.Z, 20, 1e-9)
			-- Put five members exactly on the five spots, shuffled: each keeps its own spot.
			local order = { "mid", "tip", "line", "deep", "cross" }
			local placed: { BotTeam.ReadMember } = {}
			for i, role in order do
				table.insert(placed, { id = 10 + i, pos = byRole[role], speed = SPEED })
			end
			local again, roles2 = BotTeam.readDefence(v, placed)
			for i, role in order do
				expect.equal(roles2[10 + i], role)
				expect.near((again[10 + i] - byRole[role]).Magnitude, 0, 1e-9)
			end
		end
	)

	-- T-171.4 (moved from the deleted ReadMatch.spec; Bot.ReadMatch's min-max match is gone): on the standard pin set
	-- (2 blockers, the other 4 at their defence spots) the spots go in order line, cross, deep, tip, each to the free
	-- member with the earliest distance / speed. Mutation (seen, restored): drop `not used[col]` (a member takes two spots) fails it.
	test("readDefence: greedy spot order on the pin set, arrival = flat distance / speed", function()
		for _, z in { -26, 26 } do
			local v = visibleAt(z, block(z, 2))
			local front = { 2, 3, 4 }
			table.sort(front, function(a, b)
				return math.abs(BotTeam.defenceSpot(1, a).Z - z) > math.abs(BotTeam.defenceSpot(1, b).Z - z)
			end)
			local ms: { BotTeam.ReadMember } = {}
			for i, p in { 1, 5, 6, front[1] } do
				table.insert(ms, { id = i, pos = BotTeam.defenceSpot(1, p), speed = SPEED })
			end
			local spots, roles = BotTeam.readDefence(v, ms)
			local byRole: { [string]: number } = {}
			local n = 0
			for id, _ in spots do
				byRole[roles[id]] = id
				n += 1
			end
			expect.equal(n, 4, `z {z}: every member placed`)
			local free: { [number]: boolean } = {}
			for _, m in ms do
				free[m.id] = true
			end
			for _, role in { "line", "cross", "deep", "tip" } do
				local p = spots[byRole[role]]
				local best, bestT = 0, math.huge
				for _, m in ms do
					local t = (Vector3.new(m.pos.X, 0, m.pos.Z) - Vector3.new(p.X, 0, p.Z)).Magnitude
						/ m.speed
					if free[m.id] and t < bestT then
						best, bestT = m.id, t
					end
				end
				expect.equal(byRole[role], best, `z {z}: {role} greedy`)
				free[best] = false
			end
		end
	end)

	test(
		"VisibleAttack: no aim / target field reaches the defence; readDefence and laneOdds read only visible fields",
		function()
			local raw = {
				side = -1,
				hitter = Vector3.new(-3, STAND, 5),
				facing = Vector3.xAxis,
				contact = Vector3.new(-2, 12, 5),
				contactAt = 10,
				speedPower = 1,
				blockers = block(5, 2),
				aim = Vector3.new(1, -0.3, 0.2), -- hidden intent: must never get through
				target = Vector3.new(40, 0, -20),
				cell = Vector3.new(40, 0, -20),
			}
			local v = BotTeam.visible(raw)
			for k in v :: any do
				expect.truthy(BotTeam.VISIBLE_FIELDS[k] == true, `field {k} is not a visible field`)
			end
			expect.equal((v :: any).aim, nil)
			expect.equal((v :: any).target, nil)
			-- A guard that fails on any read of a field outside VISIBLE_FIELDS.
			local guarded = setmetatable({}, {
				__index = function(_, k)
					expect.truthy(BotTeam.VISIBLE_FIELDS[k] == true, `the defence read hidden field {k}`)
					return (v :: any)[k]
				end,
			}) :: any
			local a = BotTeam.readDefence(guarded, members(4))
			local b = BotTeam.readDefence(v, members(4))
			for id, p in b do
				expect.near((a[id] - p).Magnitude, 0, 1e-12)
			end
			local oa = BotTeam.laneOdds(guarded, v.blockers, nil, 0.08)
			local ob = BotTeam.laneOdds(v, v.blockers, nil, 0.08)
			expect.equal(#oa, #ob)
		end
	)

	test(
		"laneOdds: sums to 1, the most open cell has the highest p, sharper as the temperature falls, block dropped",
		function()
			local v = BotTeam.visible({
				side = -1,
				contact = Vector3.new(-7, 17, -20),
				contactAt = 10,
				speedPower = 1,
				blockers = block(-20, 2),
			})
			local defs: { BotTeam.Defender } = {
				{ pos = Vector3.new(20, STAND, -20), speed = SPEED, delay = BotLimits.reaction() },
				{ pos = Vector3.new(40, STAND, 15), speed = SPEED, delay = BotLimits.reaction() },
				{ pos = Vector3.new(10, STAND, 10), speed = SPEED, delay = BotLimits.reaction() },
				{ pos = Vector3.new(50, STAND, -10), speed = SPEED, delay = BotLimits.reaction() },
			}
			local lastTop = 0
			for _, temp in { 0.3, 0.1, 0.03, 0.01 } do
				local odds = BotTeam.laneOdds(v, v.blockers, defs, temp)
				expect.truthy(#odds > 5, "open lanes exist")
				local sum, bestScore = 0, -math.huge
				for _, o in odds do
					sum += o.p
					bestScore = math.max(bestScore, math.clamp(o.score, -2, 2))
					expect.equal(
						BotTeam.pathBlocked(o.traj, v.blockers),
						false,
						"a blocked path is never a lane"
					)
				end
				expect.near(sum, 1, 1e-9)
				expect.near(math.clamp(odds[1].score, -2, 2), bestScore, 1e-12, "top p = the most open cell")
				expect.truthy(odds[1].p >= lastTop - 1e-12, `T {temp}: top p {odds[1].p} >= {lastTop}`)
				lastTop = odds[1].p
			end
			-- Some cells really are behind the block (dropped).
			local all, open = 0, 0
			for _, cell in BotTeam.targetCells(-1, Config.Bot.ReadCell) do
				local traj = TouchMath.buildSpikeTo(v.contact, cell, 1, -1, 10)
				if traj then
					all += 1
					if not BotTeam.pathBlocked(traj, v.blockers) then
						open += 1
					end
				end
			end
			expect.truthy(open < all, "the block covers some cells")
			expect.equal(#BotTeam.laneOdds(v, v.blockers, defs, 0.1), open)
			-- Temperature 0: all mass on the argmax.
			local z = BotTeam.softmax({ 0.1, 0.3, 0.2 }, 0)
			expect.equal(z[2], 1)
			expect.equal(z[1] + z[3], 0)
		end
	)

	test(
		"pre-dive: only when the run is too late and the dive's hit window covers the predicted arrival",
		-- A-187: diveTask's pre-dive (70 % of the lunge at the low point) is the Bot.DiveSearch 0 path; the searched
		-- pre-dive (the default) has its own rows in tests/DiveSearch.spec
		function()
			Tune.withOverrides({ ["Bot.DiveSearch"] = 0 }, function()
				local contact = Vector3.new(-2, 12, 0)
				local traj =
					TouchMath.buildSpikeTo(contact, Vector3.new(30, 0, 10), 1, -1, 10) :: Trajectory.Trajectory
				local flight = BallSim.plan(traj).landTime - traj.t0
				local odd: BotTeam.LaneOdd =
					{ cell = Vector3.new(30, 0, 10), p = 0.3, score = 0, traj = traj, flight = flight }
				local low = Trajectory.timeAtHeight(traj, 1.6) :: number
				local lowP = Trajectory.positionAt(traj, low)
				local function w(now: number): BotBrain.World
					return {
						now = now,
						dt = 1 / 60,
						traj = traj,
						plan = BallSim.plan(traj),
						kind = "Set",
						toucher = nil,
						rally = {
							possession = "A",
							touches = 2,
							lastToucher = nil,
							lastWasBlock = false,
							servingTeam = "A",
							serveLive = false,
						},
						bots = {},
						oneVsOne = false,
						rng = BotBrain.rng(90),
						difficulty = 1,
					}
				end
				local function bot(d: number): BotBrain.BotView
					-- d studs from the ball's low point, back along the ball's travel.
					local back =
						TouchMath.flatUnit(Vector3.new(contact.X - lowP.X, 0, contact.Z - lowP.Z)) :: Vector3
					local p = Vector3.new(lowP.X, STAND, lowP.Z) + back * d
					return {
						id = 1,
						team = "B",
						side = 1,
						pos = p,
						facing = -Vector3.xAxis,
						airborne = false,
						busy = false,
						stamina = 100,
						role = "outside",
						slot = 2,
						position = 5,
					}
				end
				local now = 9.7 -- the hitter's take-off, 0.3 s before the contact
				local seen = { run = 0, dive = 0, none = 0 }
				for d = 0, 30, 0.5 do
					local task = BotBrain.preDive(w(now), bot(d), odd)
					if task then
						seen.dive += 1
						expect.equal(task.kind, "predive")
						local diveAt = task.diveAt :: number
						expect.truthy(
							DiveMath.inHitWindow(low, diveAt),
							`d {d}: the window covers the arrival`
						)
						expect.near(
							diveAt + Tune.get("Dive.Duration") * 0.7,
							low,
							1e-9,
							"box meets the ball at 70 %"
						)
					else
						local tR = Trajectory.timeAtHeight(traj, STAND + 0.2) :: number
						local pR = Trajectory.positionAt(traj, tR)
						local b = bot(d)
						local dist = Vector3.new(pR.X - b.pos.X, 0, pR.Z - b.pos.Z).Magnitude
						if BotLimits.reaction() + dist / SPEED <= tR - 0.1 - now then
							seen.run += 1
						else
							seen.none += 1
						end
					end
				end
				expect.truthy(
					seen.run > 0 and seen.dive > 0 and seen.none > 0,
					`run {seen.run} dive {seen.dive} none {seen.none}`
				)
				-- A read below Bot.PreDiveMinP never pre-dives.
				local unlikely = table.clone(odd)
				unlikely.p = Tune.get("Bot.PreDiveMinP") / 2
				for d = 0, 30, 0.5 do
					expect.equal(BotBrain.preDive(w(now), bot(d), unlikely), nil)
				end
			end)
		end
	)

	test(
		"keepTask / inStance: a pre-dive due inside the reaction stays; the backup's receive holds the stance",
		function()
			local base: BotBrain.Task =
				{ kind = "predive", goal = Vector3.zero, goalAt = 0, facing = Vector3.xAxis }
			local function at(diveAt: number?, kind: string?): BotBrain.Task
				local t = table.clone(base)
				t.diveAt = diveAt
				t.kind = kind or "predive"
				return t
			end
			local r = BotBrain.reaction(1)
			for f = -3, 3 do
				local diveAt = 5 + r + f / 60
				expect.equal(BotBrain.keepTask(at(diveAt), 5, 1), f <= 0, `frame {f}`)
			end
			expect.equal(BotBrain.keepTask(at(5, "dive"), 5, 1), false, "a normal dive can be re-planned")
			expect.equal(
				BotBrain.keepTask(at(nil), 5, 1),
				false,
				"already pressed: the body is busy, not the task"
			)
			expect.equal(BotBrain.keepTask(nil, 5, 1), false)
			expect.truthy(BotBrain.reaction(0.5) > r, "lower difficulty reacts later -> keeps longer")
			local stance: BotBrain.Task = {
				kind = "backup",
				goal = Vector3.zero,
				goalAt = 0,
				facing = Vector3.xAxis,
				pressKind = "Receive",
				stanceFrom = 2,
			}
			for f = -3, 3 do
				expect.equal(BotBrain.inStance(stance, 2 + f / 60), f >= 0, `stance frame {f}`)
			end
			local set = table.clone(stance)
			set.pressKind = "Set"
			set.stanceFrom = nil
			expect.equal(BotBrain.inStance(set, 3), false)
		end
	)

	-- R-074: side A's six (side -1) and a ball from `p0` to `land`; `humanId` marks one view as a human's.
	local function backupWorld(
		p0: Vector3,
		land: Vector3,
		flight: number,
		rally: any,
		humanId: number?
	): BotBrain.World
		local g, k = BallSim.feelFor("Receive")
		local traj = Trajectory.new(p0, BallSim.solveLaunch(p0, land, flight, g, k), 0, nil, g, k)
		local bots: { BotBrain.BotView } = {}
		local spots = { { 40, 20 }, { 3, 20 }, { 3, 0 }, { 3, -20 }, { 26, 0 }, { 40, -16 } }
		for i, sp in spots do
			table.insert(bots, {
				id = i,
				team = "A",
				side = -1,
				pos = Vector3.new(-sp[1], STAND, sp[2]),
				facing = Vector3.xAxis,
				airborne = false,
				busy = false,
				stamina = 100,
				role = BotTeam.roleFor(i, 6),
				slot = i,
				position = i,
				human = if i == humanId then true else nil,
			})
		end
		return {
			now = 0,
			dt = 1 / 60,
			traj = traj,
			plan = BallSim.plan(traj),
			kind = "Receive",
			toucher = nil,
			rally = rally,
			bots = bots,
			oneVsOne = false,
			rng = BotBrain.rng(7),
			difficulty = 1,
		}
	end
	local serveRally = {
		possession = "B",
		touches = 1,
		lastToucher = 99,
		lastWasBlock = false,
		servingTeam = "B",
		serveLive = false,
	}
	local function byKind(tasks: { [number]: BotBrain.Task }, kind: string): (number?, BotBrain.Task?)
		for id, t in tasks do
			if t.kind == kind then
				return id, t
			end
		end
		return nil, nil
	end
	local function none(): boolean
		return false
	end
	local SERVE_FROM = Vector3.new(20, 8, 0)
	local SERVE_TO = Vector3.new(-30, STAND + 0.2, 4)

	test("R-074 backupWorth: slack under Bot.BackupSlack, a set off target, or a human owner", function()
		local slack = Tune.get("Bot.BackupSlack")
		local off = Tune.get("Bot.BackupOffTarget")
		expect.equal(BotBrain.backupWorth(slack + 0.01, nil, false), false, "safe owner")
		expect.equal(BotBrain.backupWorth(slack - 0.01, nil, false), true, "tight owner")
		expect.equal(BotBrain.backupWorth(1, off - 0.1, false), false, "set on target")
		expect.equal(BotBrain.backupWorth(1, off + 0.1, false), true, "set off target")
		expect.equal(BotBrain.backupWorth(1, math.huge, false), true, "out of system")
		expect.equal(BotBrain.backupWorth(1, nil, true), true, "human owner")
		expect.near(
			BotBrain.backupDecideAt(2),
			2 + 2 * BotLimits.get("VirtualLatency") + 1 / 60,
			1e-9,
			"R-065: the owner's press + 2 x latency + one frame"
		)
	end)

	test("R-074: a safe bot owner on a receive gets no backup (was: always the second-fastest)", function()
		local w = backupWorld(SERVE_FROM, SERVE_TO, 1.6, serveRally)
		local tasks = BotBrain.assign(w, "A", none)
		expect.truthy(byKind(tasks, "receive") ~= nil, "an owner")
		expect.equal(byKind(tasks, "backup"), nil)
	end)

	-- `serveTo`: where the steep serve comes down (the pinned row: SERVE_TO, 0.2 above the thin slab's centre = the root).
	-- `pressed`: the backup still meets the ball at the visible-touch time and presses (the live twin), else cover only.
	local function humanOwnerRow(serveTo: Vector3, flight: number?, pressed: boolean?): () -> ()
		return humanLimits(function()
			local ownerId = byKind(
				BotBrain.assign(backupWorld(SERVE_FROM, serveTo, flight or 1.6, serveRally), "A", none),
				"receive"
			)
			expect.truthy(ownerId ~= nil, "an owner")
			local w = backupWorld(SERVE_FROM, serveTo, flight or 1.6, serveRally, ownerId)
			local tasks = BotBrain.assign(w, "A", none)
			local _, own = byKind(tasks, "receive")
			local hid, helper = byKind(tasks, "backup")
			expect.truthy(
				own ~= nil and helper ~= nil and hid ~= nil,
				"the human's (unapplied) task and a backup"
			)
			local o, h = own :: BotBrain.Task, helper :: BotBrain.Task
			local hv = w.bots[hid :: number]
			expect.truthy(hv.role ~= "setter", `not the setter ({hv.role})`)
			expect.equal(
				BotTeam.attackOption(hv.role, hv.position :: number),
				nil,
				`no attack option ({hv.role})`
			)
			local decideAt = BotBrain.backupDecideAt(o.pressAt :: number)
			local ball = Trajectory.positionAt(w.traj, decideAt)
			local f = TouchMath.flatUnit(o.facing) :: Vector3
			local d = Vector3.new(h.goal.X - ball.X, 0, h.goal.Z - ball.Z)
			expect.near(
				math.abs(d:Dot(Vector3.new(-f.Z, 0, f.X))),
				Config.Bot.BackupSide,
				1e-6,
				"beside the ball"
			)
			if pressed then
				expect.equal(h.pressKind, "Receive", "the backup's box still holds the serve: it presses")
				expect.truthy(
					h.pressAt ~= nil and (h.pressAt :: number) >= decideAt - 1e-9,
					"pressed from decideAt"
				)
				return
			end
			expect.equal(h.pressKind, nil, "no press")
			expect.equal(h.pressAt, nil)
			expect.equal(BotBrain.inStance(h, decideAt), false)
		end)
	end
	test(
		"R-074: behind a human owner the backup is no setter / attacker; a steep serve is past its box by the visible-touch time: cover",
		humanOwnerRow(SERVE_TO)
	)
	-- T-244 batch report, the live twin. "A steep serve is past its box by the visible-touch time" has no live scene:
	-- today's box (3.9 thick, centre 0.95 up, tilted 30) reaches below the ball's floor contact (a standing root's
	-- lowest corner 0.76 vs BallSim.floorContactY 0.94), so a ball is never below a backup's box before it lands. A
	-- scan of the serve (flight 0.9-1.8 s x landing 0.8 below to 1.5 above the box centre, 72 scenes, Dec 8) finds
	-- none: flight <= 1.0 gives no backup, every other scene presses. The "landed by decideAt" path is the off-target
	-- row's (its live twin above). The twin keeps the human-owner half (a backup beside the ball, no setter / attacker)
	-- on the serve 0.2 above today's box centre, checks the geometry, and that the backup presses (backupMeets).
	-- Mutant (by hand, Dec 8): the pinned path (no press) on this scene fails ("no press": got Receive).
	test(
		"R-074: behind a human owner the backup is no setter / attacker; a steep serve is past its box by the visible-touch time: cover (live ball)",
		function()
			local root = CFrame.lookAt(Vector3.new(0, STAND, 0), Vector3.new(1, STAND, 0))
			local box, size = TouchMath.receiveBox(root, 1)
			local h = size / 2
			local low = math.huge
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local c = box.Position
							+ box.RightVector * (sx * h.X)
							+ box.UpVector * (sy * h.Y)
							+ box.LookVector * (sz * h.Z)
						low = math.min(low, c.Y)
					end
				end
			end
			expect.truthy(low < BallSim.floorContactY(), `the box reaches below the floor contact ({low})`)
			humanOwnerRow(SERVE_TO + Vector3.new(0, Config.Receive.BoxUp, 0), nil, true)()
		end
	)

	-- T-229: the row is a function of its pass (landing x / z, flight); the pinned row keeps the pre-T-225 scene under
	-- SetT155, the twin runs the same assertions on a pass found on today's set box (scan below).
	local function r074Row(landX: number, landZ: number, flight: number)
		do
			-- touch 2: our pass from (-30, 6, 4) comes down at (landX, 4.6, landZ), out of system: the outside (5) sets.
			local rally = {
				possession = "A",
				touches = 1,
				lastToucher = 2,
				lastWasBlock = false,
				servingTeam = "B",
				serveLive = false,
			}
			local w = backupWorld(
				Vector3.new(-30, 6, 4),
				Vector3.new(landX, STAND + Config.Set.BoxUp, landZ),
				flight,
				rally
			)
			local tasks = BotBrain.assign(w, "A", none)
			local sid, own = byKind(tasks, "set")
			expect.truthy(sid ~= nil and own ~= nil, "someone sets")
			local hid, helper = byKind(tasks, "backup")
			expect.truthy(hid ~= nil and helper ~= nil, "an off-target set gets a backup")
			local hv = w.bots[hid :: number]
			expect.equal(
				BotTeam.attackOption(hv.role, hv.position :: number),
				nil,
				`no attack option ({hv.role})`
			)
			local o, h = own :: BotBrain.Task, helper :: BotBrain.Task
			local decideAt = BotBrain.backupDecideAt(o.pressAt :: number)
			-- R-063 fix 1: this pass comes down at ~34 studs/s, so by decideAt (the owner's press + 2 x latency + a
			-- frame) it has landed (below BallSim.floorContactY). The backup stays as cover and doesn't press (Q-025).
			-- Before, backupMeets took the floor at the ball radius and an unclipped chord past the landing, and called
			-- this "met": a no_ball press on the landing frame in real play (ownersMiss, seed 8502).
			expect.truthy(
				Trajectory.positionAt(w.traj, decideAt).Y < BallSim.floorContactY(),
				"landed by decideAt"
			)
			expect.equal(h.pressKind, nil, "no press into a ball that has landed")
			expect.equal(h.pressAt, nil)
			-- On the setter target, set by the setter with time to spare: no backup.
			local target = BotTeam.setterTarget(-1)
			local onT = Vector3.new(target.X, STAND + Config.Set.BoxUp, target.Z)
			local tasks2 = BotBrain.assign(backupWorld(Vector3.new(-30, 6, 4), onT, 1.8, rally), "A", none)
			expect.equal(byKind(tasks2, "set"), 1, "the setter sets")
			expect.equal(byKind(tasks2, "backup"), nil, "an on-target set by a safe setter")
		end
	end
	local R074_ROW =
		"R-074: an off-target pass gets a backup with no attack option (no press: the ball has landed by the visible-touch time); on target none"
	test(
		R074_ROW,
		humanLimits(function()
			r074Row(-30, -8, 0.9)
		end)
	)
	test(
		`{R074_ROW} (live ball)`,
		humanLimits(function()
			r074Row(R074_LIVE.x, R074_LIVE.z, R074_LIVE.flight)
		end)
	)
	-- T-229 mutant: backupMeets always "met" (the R-063 fix 1 bug: a press into a ball that has landed)
	for _, which in { "pinned", "live ball" } do
		test(
			`T-229 mutation: backupMeets always met fails the R-074 off-target row ({which})`,
			humanLimits(function()
				local was = BotBrain.backupMeets
				BotBrain.backupMeets = function(...: any): boolean
					return true
				end
				local ok = if which == "pinned"
					then pcall(r074Row, -30, -8, 0.9)
					else pcall(r074Row, R074_LIVE.x, R074_LIVE.z, R074_LIVE.flight)
				BotBrain.backupMeets = was
				expect.truthy(not ok, "the always-met mutant is caught")
			end)
		)
	end

	test(
		"R-074 backupMeets: a box beside the path meets it; one far off, or after the ball lands, doesn't",
		function()
			local g, k = BallSim.feelFor("Receive")
			local p0 = Vector3.new(0, 10, 0)
			local traj =
				Trajectory.new(p0, BallSim.solveLaunch(p0, Vector3.new(-12, STAND, 0), 1, g, k), 0, nil, g, k)
			local at = 0.8
			local ball = Trajectory.positionAt(traj, at + 0.1)
			local spot = Vector3.new(ball.X, STAND, ball.Z + 1)
			expect.truthy(BotBrain.backupMeets(traj, "Receive", spot, Vector3.xAxis, at), "beside the path")
			expect.equal(
				BotBrain.backupMeets(traj, "Receive", spot + Vector3.new(0, 0, 20), Vector3.xAxis, at),
				false,
				"20 studs off"
			)
			expect.equal(
				BotBrain.backupMeets(traj, "Receive", spot, Vector3.xAxis, 2),
				false,
				"after the landing"
			)
		end
	)

	test(
		"attack aim: temperature 0 = the old argmax (same cell, same rng stream); > 0 draws among the top cells",
		function()
			local contact = Vector3.new(-2, 12, 6)
			local defs: { BotTeam.Defender } = {
				{ pos = Vector3.new(20, STAND, -20), speed = SPEED, delay = BotLimits.reaction() },
				{ pos = Vector3.new(40, STAND, 15), speed = SPEED, delay = BotLimits.reaction() },
				{ pos = Vector3.new(50, STAND, -10), speed = SPEED, delay = BotLimits.reaction() },
			}
			local prev = Tune.get("Bot.AimTemperature")
			Tune.set("Bot.AimTemperature", 0)
			local list = BotBrain.targets(contact, 1, -1, defs)
			for d = 0, 1, 0.5 do
				local r1, r2 = BotBrain.rng(31), BotBrain.rng(31)
				local aim, cell = BotBrain.attackAim(r1, d, contact, 1, -1, Vector3.xAxis, defs, nil)
				local yaw = BotBrain.range(r2, -1.5, 1.5) * (1 - d)
				local want = TouchMath.rotateYaw(list[1].traj.v0.Unit, yaw)
				expect.near(((cell :: Vector3) - list[1].cell).Magnitude, 0, 1e-12, "the most open cell")
				expect.near((aim - want).Magnitude, 0, 1e-12, "and the same aim")
				expect.equal(r1.state, r2.state, "no extra random number drawn")
			end
			Tune.set("Bot.AimTemperature", 0.08)
			local r = BotBrain.rng(32)
			local picked: { [string]: boolean } = {}
			local n = 0
			for _ = 1, 200 do
				local _, cell = BotBrain.attackAim(r, 1, contact, 1, -1, Vector3.xAxis, defs, nil)
				local key = tostring(cell)
				if not picked[key] then
					picked[key] = true
					n += 1
				end
				local rank = 0
				for i, t in list do
					if (t.cell - (cell :: Vector3)).Magnitude < 1e-9 then
						rank = i
					end
				end
				expect.truthy(
					rank >= 1 and rank <= Config.Bot.AimTop,
					`a top-{Config.Bot.AimTop} cell (rank {rank})`
				)
			end
			expect.truthy(n > 1, "more than one cell drawn")
			Tune.set("Bot.AimTemperature", prev)
		end,
		{ slow = true }
	)
	-- T-090 part 7 (A-050): the block covers the hitter's reachable contact window ------------------------------------

	-- A set from side A (X < 0) coming down near the net; the read contact at height `y` on the way down.
	local function windowSet(from: Vector3, to: Vector3, y: number): (Trajectory.Trajectory, number)
		local g, k = BallSim.feelFor("Set")
		local set = Trajectory.new(from, BallSim.solveLaunch(from, to, 1.4, g, k), 0, nil, g, k)
		return set, Trajectory.timeAtHeight(set, y) :: number
	end

	-- The closest a spike comes to a planned block's box (AttackProbe.boxDistance, <= 0 = touched), the blocker on its
	-- standing jump from the plan's spot.
	local function planMargin(bp: BotBrain.BlockPlan, spike: Trajectory.Trajectory): number
		local vy0 = BotBrain.launchVy(bp.charge, false)
		local best = math.huge
		for t = spike.t0, spike.t0 + 0.3, 1 / 2400 do
			local tau = t - bp.jumpAt
			if tau > 0 then
				local y = STAND + BotBrain.rise(vy0, tau)
				local root = CFrame.lookAt(
					Vector3.new(bp.spot.X, y, bp.spot.Z),
					Vector3.new(bp.spot.X - 1, y, bp.spot.Z)
				)
				best = math.min(best, AttackProbe.boxDistance(Trajectory.positionAt(spike, t), root, 1))
			end
		end
		return best
	end

	-- The block-window row as a function of its set scene: the set from `from` coming down at `to`, read at height `y`
	-- (T-229: the pinned row keeps the T-127 scene on the pre-T-226 spike).
	local function blockWindowRow(from: Vector3, to: Vector3, y: number)
		local single =
			TouchMath.buildSpikeTo(Vector3.new(-3, 17.5, 0), Vector3.new(30, 0, 5), 1, -1, 10) :: any
		local a = BotBrain.blockPlan(single, 1) :: BotBrain.BlockPlan
		local b = BotBrain.blockPlanWindow({ single }, 1) :: BotBrain.BlockPlan
		expect.equal(a.jumpAt, b.jumpAt)
		expect.equal(a.charge, b.charge)
		expect.equal(a.spot, b.spot)
		expect.equal(BotBrain.blockPlanWindow({}, 1), nil)

		-- T-127: the set comes down at X -4 and is read at 17.5 high (was X -2, 16.5): under the 6.8-tall block box
		-- (was 3) the old contact (5.3 studs off the net) gave read crossings spanning only 5.96 studs; from 7.1 off the
		-- net at 17.5 they span 7.15, so the band is still taller than the box and centring on it is the point.
		local set, tc = windowSet(from, to, y)
		local window = BotBrain.blockWindow(set, tc, 0.9, -1, 0, 10)
		local depths = #Config.Bot.BlockReadDepths
		local contacts = 2 * math.floor(Config.Bot.BlockWindow / Config.Bot.BlockWindowStep + 1e-6) + 1
		expect.truthy(#window > depths and #window <= contacts * depths, `{#window} window spikes`)
		local tLo, tHi, yLo, yHi, zLo, zHi =
			math.huge, -math.huge, math.huge, -math.huge, math.huge, -math.huge
		for _, sp in window do
			local tX = Trajectory.planeCrossTime(sp, "X", 0) :: number
			local c = Trajectory.positionAt(sp, tX)
			tLo, tHi = math.min(tLo, tX), math.max(tHi, tX)
			yLo, yHi = math.min(yLo, c.Y), math.max(yHi, c.Y)
			zLo, zHi = math.min(zLo, c.Z), math.max(zHi, c.Z)
		end
		expect.truthy(yHi - yLo > Config.Block.Height, `the read depths span {yHi - yLo} studs of height`)
		local bp = BotBrain.blockPlanWindow(window, 1) :: BotBrain.BlockPlan
		expect.near(bp.crossAt, (tLo + tHi) / 2, 1e-9)
		expect.near(bp.cross.Y, (yLo + yHi) / 2, 1e-6)
		expect.near(bp.spot.Z, (zLo + zHi) / 2, 1e-6)
		expect.near(bp.jumpAt + BotBrain.apexTime(BotBrain.launchVy(bp.charge, false)), bp.crossAt, 1e-9)
		-- Contacts outside (now, untilT) are left out.
		local late = BotBrain.blockWindow(set, tc, 0.9, -1, tc - 0.01, 10)
		expect.truthy(#late < #window and #late > 0, `{#late} of {#window} after now`)
	end
	test("block window: one spike = blockPlan; a window centres the box on its crossing band", function()
		blockWindowRow(Vector3.new(-16, 10, 10), Vector3.new(-4, STAND, -2), 17.5)
	end)
	-- T-229 live twin. Scan (set from (-16, 10, 10) down at (x, STAND, z), x -2 .. -10, z -6 .. 2, read y 15 .. 21, then
	-- 0.25-stud steps around the hits; 4:4x PM Dec 6): the T-226 spike crosses the net lower and flatter, so from the
	-- T-127 scene (x -4, y 17.5) the four read depths span only 5.24 studs, under the 6.8 box; at every read y <= 19.5 the
	-- band is shorter than the box (2.5 .. 6.8). It is taller only for reads near the set's apex: y 20 .. 20.5 at x -5.75
	-- .. -6.5 (6.80 .. 6.9 studs; the twin 6.89), every z (the band's height doesn't depend on z); above 20.6 the set never gets that
	-- high. That read is inside the spike sphere (BotBrain.humanHitY 22.55). The twin takes x -6, z -2, y 20.25, interior.
	local LIVE_WINDOW = { from = Vector3.new(-16, 10, 10), to = Vector3.new(-6, STAND, -2), y = 20.25 }
	test(
		"block window: one spike = blockPlan; a window centres the box on its crossing band (live ball)",
		function()
			blockWindowRow(LIVE_WINDOW.from, LIVE_WINDOW.to, LIVE_WINDOW.y)
		end
	)
	-- T-229 mutant: blockPlanWindow plans on the window's last spike only (no centring) -> the crossing time / height /
	-- spot are one end of the band, not its middle; fails the pinned row and the twin.
	local function lastSpikeMutant(from: Vector3, to: Vector3, y: number)
		local real = BotBrain.blockPlanWindow
		BotBrain.blockPlanWindow = function(
			window: { Trajectory.Trajectory },
			side: number
		): BotBrain.BlockPlan?
			if #window == 0 then
				return nil
			end
			return real({ window[#window] }, side)
		end :: any
		local ok = pcall(blockWindowRow, from, to, y)
		BotBrain.blockPlanWindow = real
		expect.equal(ok, false, "the block-window row fails without the centring")
	end
	test("T-229 mutation: a block window planned on its last spike fails the block-window row", function()
		lastSpikeMutant(Vector3.new(-16, 10, 10), Vector3.new(-4, STAND, -2), 17.5)
	end)
	test(
		"T-229 mutation: a block window planned on its last spike fails the block-window row (live ball)",
		function()
			lastSpikeMutant(LIVE_WINDOW.from, LIVE_WINDOW.to, LIVE_WINDOW.y)
		end
	)

	test(
		"block window: hitter contacts half a step off the read stay well inside the box (< -0.3 studs)",
		function()
			local rows = {
				{ Vector3.new(-16, 10, 10), Vector3.new(-2, STAND, -2), 16.5 },
				{ Vector3.new(-12, 10, -12), Vector3.new(-5, STAND, 8), 17.5 },
				{ Vector3.new(-6, 10, 20), Vector3.new(-4, STAND, 24), 15 },
			}
			for i, r in rows do
				local set, tc = windowSet(r[1], r[2], r[3])
				local bp = BotBrain.blockPlanWindow(BotBrain.blockWindow(set, tc, 0.9, -1, 0, 10), 1) :: any
				for _, dt in { -1 / 60, 0, 1 / 60 } do
					local c = Trajectory.positionAt(set, tc + dt)
					local spike = TouchMath.buildSpikeTo(c, Vector3.new(30, 0, c.Z), 0.9, -1, tc + dt) :: any
					local m = planMargin(bp, spike)
					expect.truthy(m < -0.3, `row {i} contact {dt * 60} / 60 s: margin {m}`)
				end
			end
		end
	)

	test("planAttack phase: the tc grid moves by the phase (mod one step)", function()
		local side = -1
		local facing = BotBrain.netFacing(side)
		local traj = Trajectory.new(Vector3.new(-6, 14, 0), Vector3.new(0, 15, 0), 0, nil, 80, 0)
		local me: BotBrain.BotView = {
			id = 1,
			team = "A",
			side = side,
			pos = Vector3.new(-8, STAND, 0),
			facing = facing,
			airborne = false,
			busy = false,
			stamina = 100,
			role = "hitter",
			slot = 2,
		}
		local a0 = BotBrain.planAttack(me, traj, 0, 2, facing, false, false) :: BotBrain.AttackPlan
		local a1 =
			BotBrain.planAttack(me, traj, 0, 2, facing, false, false, nil, 1 / 60) :: BotBrain.AttackPlan
		expect.truthy(a0 and a1, "both plan")
		local steps = (a1.tc - a0.tc - 1 / 60) / BotBrain.ATTACK_STEP
		expect.near(steps, math.round(steps), 1e-6)
		expect.truthy(math.abs(a1.tc - a0.tc) <= BotBrain.ATTACK_STEP, `tc {a0.tc} -> {a1.tc}`)
	end)
end
