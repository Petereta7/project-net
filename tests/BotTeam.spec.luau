--!strict
-- T-083: 6v6 team AI — formations per rotation, ball calling, set choice, block timing, attack target, difficulty.

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotLimits = require("../src/shared/BotLimits")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y

local function view(
	id: number,
	team: string,
	role: string,
	slot: number,
	pos: Vector3,
	position: number?
): BotBrain.BotView
	local side = BotBrain.sideSign(team)
	return {
		id = id,
		team = team,
		side = side,
		pos = pos,
		facing = BotBrain.netFacing(side),
		airborne = false,
		busy = false,
		stamina = 100,
		role = role,
		slot = slot,
		position = position,
	}
end

local function rally(servingTeam: string): BotBrain.Rally
	return {
		possession = nil,
		touches = 0,
		lastToucher = nil,
		lastWasBlock = false,
		servingTeam = servingTeam,
		serveLive = false,
	}
end

local function world(
	traj: Trajectory.Trajectory,
	kind: string,
	bots: { BotBrain.BotView },
	d: number?
): BotBrain.World
	return {
		now = traj.t0,
		dt = 1 / 60,
		traj = traj,
		plan = BallSim.plan(traj),
		kind = kind,
		toucher = nil,
		rally = rally("B"),
		bots = bots,
		oneVsOne = false,
		rng = BotBrain.rng(83),
		difficulty = d,
	}
end

local function never(_: number): boolean
	return false
end

local function inOwnCourt(p: Vector3, side: number): boolean
	return p.X * side > 0 and math.abs(p.X) <= Court.halfLength() and math.abs(p.Z) <= Court.halfWidth()
end

-- A soft free ball from side B landing deep in side A (well past the front row).
local function freeBall(): Trajectory.Trajectory
	local g, k = BallSim.feelFor("Receive")
	local p0 = Vector3.new(20, 8, 0)
	local target = Vector3.new(-30, STAND + 0.2, 0)
	return Trajectory.new(p0, BallSim.solveLaunch(p0, target, 1.6, g, k), 0, nil, g, k)
end

return function(test)
	test(
		"rotation: positions are a permutation, the server is in 1, a side-out rotates everyone one place",
		function()
			for serverSlot = 1, 6 do
				local seen = {}
				local front = 0
				for slot = 1, 6 do
					local p = BotTeam.courtPosition(slot, serverSlot, 6)
					expect.truthy(p >= 1 and p <= 6 and not seen[p], `server {serverSlot} slot {slot} -> {p}`)
					seen[p] = true
					if BotTeam.isFront(p) then
						front += 1
					end
					local nextP = BotTeam.courtPosition(slot, serverSlot % 6 + 1, 6)
					expect.equal(nextP, (p - 2) % 6 + 1, "clockwise: position 2 -> 1, 1 -> 6")
				end
				expect.equal(BotTeam.courtPosition(serverSlot, serverSlot, 6), 1, "server in position 1")
				expect.equal(front, 3, "three front-row players")
			end
			expect.equal(BotTeam.LINEUP[1], "setter")
			expect.equal(BotTeam.LINEUP[4], "opposite", "opposite across from the setter")
			expect.equal(BotTeam.roleFor(2, 6), "outside")
			expect.equal(BotTeam.roleFor(2, 3), "hitter", "smaller teams keep T-081's roles")
		end
	)

	test(
		"formations: every rotation's receive / defence / transition spot is in its own court, none shared",
		function()
			for _, team in { "A", "B" } do
				local side = BotBrain.sideSign(team)
				for serverSlot = 1, 6 do
					local mine: { BotBrain.BotView } = {}
					for slot = 1, 6 do
						local b = view(slot, team, BotTeam.roleFor(slot, 6), slot, Vector3.zero, nil)
						b.position = BotTeam.courtPosition(slot, serverSlot, 6)
						table.insert(mine, b)
					end
					for _, phase in { "receive", "defence", "transition" } do
						local spots = BotBrain.phaseSpots(mine, phase)
						local used: { Vector3 } = {}
						for _, b in mine do
							local p = spots[b.id]
							expect.truthy(
								inOwnCourt(p, side),
								`{team} r{serverSlot} {phase} slot {b.slot} at {p}`
							)
							expect.near(p.Y, STAND, 1e-9)
							for _, q in used do
								expect.truthy(
									(q - p).Magnitude > 2,
									`{team} r{serverSlot} {phase}: two bots on {p}`
								)
							end
							table.insert(used, p)
							if phase ~= "defence" and b.role == "setter" then
								expect.truthy(
									(p - BotTeam.setterTarget(side)).Magnitude < 1e-9,
									"setter at its target"
								)
							end
							if phase == "defence" and BotTeam.isFront(b.position :: number) then
								expect.truthy(
									math.abs(p.X) <= Config.Block.MaxNetDistance,
									"front row can block"
								)
							end
						end
						if phase == "receive" then
							-- Five passers on the W's five spots, whichever position the setter left.
							for _, f in Config.Bot.Formations.Receive do
								local wSpot = BotTeam.spot(side, f.x, f.r)
								local taken = false
								for _, q in used do
									taken = taken or (q - wSpot).Magnitude < 1e-9
								end
								expect.truthy(taken, `{team} r{serverSlot}: W spot {wSpot} empty`)
							end
						end
					end
				end
			end
		end
	)

	test("formations: mirrored between the teams (A's right is +Z, B's right is -Z)", function()
		local a = BotTeam.defenceSpot(-1, 2)
		local b = BotTeam.defenceSpot(1, 2)
		expect.near(a.X, -b.X, 1e-9)
		expect.near(a.Z, -b.Z, 1e-9)
		expect.truthy(a.Z > 0, "position 2 is right-front: +Z for side A")
	end)

	test("ball calling: equal costs go to role priority; touch 2 to the setter", function()
		local bids: { BotTeam.Bid } = {
			{ id = 1, role = "setter", cost = 0.5, deadline = 1 },
			{ id = 2, role = "middle", cost = 0.52, deadline = 1 },
			{ id = 3, role = "outside", cost = 0.53, deadline = 1 },
		}
		expect.equal((BotTeam.call(bids, 1) :: BotTeam.Bid).id, 3, "outside before middle before setter")
		expect.equal((BotTeam.call(bids, 2) :: BotTeam.Bid).id, 1, "setter on touch 2")
		bids[3].cost = 0.6
		expect.equal((BotTeam.call(bids, 1) :: BotTeam.Bid).id, 2, "outside no longer tied: the middle")
		bids[2].cost, bids[3].cost = 0.8, 0.9
		expect.equal((BotTeam.call(bids, 1) :: BotTeam.Bid).id, 1, "the setter if it's clearly fastest")
		expect.equal(
			BotTeam.call({ { id = 9, role = "outside", cost = 2, deadline = 1 } }, 1),
			nil,
			"too late"
		)
	end)

	test(
		"ball calling: the owner keeps the ball while it can still make it, hands off once it can't",
		function()
			local bids: { BotTeam.Bid } = {
				{ id = 1, role = "middle", cost = 0.95, deadline = 1 },
				{ id = 2, role = "outside", cost = 0.3, deadline = 1 },
			}
			expect.equal((BotTeam.call(bids, 1, 1) :: BotTeam.Bid).id, 1, "slower but in time: stays")
			bids[1].cost = 1 + Config.Bot.HandOff - 1e-6
			expect.equal((BotTeam.call(bids, 1, 1) :: BotTeam.Bid).id, 1, "within the hand-off grace")
			bids[1].cost = 1 + Config.Bot.HandOff + 0.01
			expect.equal((BotTeam.call(bids, 1, 1) :: BotTeam.Bid).id, 2, "late: hands off")
		end
	)

	test(
		"ball calling in assign: two bots equidistant from the ball -> the hitter takes it, not the setter",
		function()
			local traj = freeBall()
			local tR = Trajectory.timeAtHeight(traj, STAND + 0.2) :: number
			local pR = Trajectory.positionAt(traj, tR)
			local bots = {
				view(1, "A", "setter", 1, Vector3.new(pR.X, STAND, pR.Z + 6)),
				view(2, "A", "hitter", 2, Vector3.new(pR.X, STAND, pR.Z - 6)),
				view(101, "B", "setter", 1, Vector3.new(20, STAND, 0)),
				view(102, "B", "hitter", 2, Vector3.new(30, STAND, 0)),
			}
			local tasks = BotBrain.assign(world(traj, "Receive", bots), "A", never)
			expect.equal(tasks[2].kind, "receive", "hitter receives")
			expect.equal(tasks[1].kind, "base", "setter goes to its spot")
		end
	)

	test(
		"set choice: the hitter with the weakest block; a bad pass forbids the quick and favours the outside",
		function()
			local opts: { BotTeam.SetOption } = {
				{ option = "outside", hitter = 2, ready = true, blockers = 2 },
				{ option = "middle", hitter = 3, ready = true, blockers = 0 },
				{ option = "opposite", hitter = 4, ready = true, blockers = 1 },
			}
			expect.equal((BotTeam.chooseSet(opts, 0) :: BotTeam.SetOption).hitter, 3, "unblocked middle")
			opts[2].blockers = 2
			expect.equal((BotTeam.chooseSet(opts, 0) :: BotTeam.SetOption).hitter, 4, "one blocker beats two")
			opts[1].blockers = 1
			local bad = Config.Bot.PassQualityRadius + 1
			expect.equal(
				(BotTeam.chooseSet(opts, bad) :: BotTeam.SetOption).hitter,
				2,
				"bad pass: high outside"
			)
			opts[1].ready = false
			expect.equal((BotTeam.chooseSet(opts, bad) :: BotTeam.SetOption).hitter, 4, "not ready: skipped")
			expect.equal(BotTeam.setValue(opts[2], bad), nil, "no quick off a bad pass")
			expect.equal(BotTeam.chooseSet({ opts[1] }, 0), nil, "nobody ready")
		end
	)

	test(
		"block timing: the box peaks when the spike crosses the net (+-1 frame), centred on the ball",
		function()
			local frame = 1 / 60
			local rows = {
				{ Vector3.new(-3, 17.5, 0), Vector3.new(30, 0, 5) },
				{ Vector3.new(-2, 19, -10), Vector3.new(45, 0, -20) },
				{ Vector3.new(-4, 15.5, 12), Vector3.new(20, 0, 20) },
			}
			for i, r in rows do
				local spike = TouchMath.buildSpikeTo(r[1], r[2], 1, -1, 10) :: Trajectory.Trajectory
				expect.truthy(spike, `row {i} spike path`)
				local bp = BotBrain.blockPlan(spike, 1) :: BotBrain.BlockPlan
				expect.truthy(bp, `row {i} block plan`)
				local vy0 = BotBrain.launchVy(bp.charge, false)
				local peakAt = bp.jumpAt + BotBrain.apexTime(vy0)
				local tX = Trajectory.planeCrossTime(spike, "X", 0) :: number
				expect.truthy(math.abs(peakAt - tX) <= frame, `row {i} peak {peakAt} vs crossing {tX}`)
				local rootY = STAND + BotBrain.rise(vy0, peakAt - bp.jumpAt)
				local root = CFrame.lookAt(
					Vector3.new(bp.spot.X, rootY, bp.spot.Z),
					Vector3.new(bp.spot.X - 1, rootY, bp.spot.Z)
				)
				local box, size = TouchMath.blockBox(root, 1)
				local local_ = box:PointToObjectSpace(Trajectory.positionAt(spike, tX + 0.01))
				expect.truthy(
					math.abs(local_.X) <= size.X / 2 and math.abs(local_.Y) <= size.Y / 2,
					`row {i} ball inside the box at the crossing: {local_}`
				)
				if bp.charge > 0 and bp.charge < 1 then
					expect.truthy(
						not TouchMath.blockInWipeBand(Trajectory.positionAt(spike, tX + 0.01), root, 1),
						`row {i} not a wipe`
					)
				end
			end
		end
	)

	test(
		"attack target: the max-margin cell against a hand-built defence (all defenders on the left)",
		function()
			local contact = Vector3.new(-3, 17, 0)
			local defs: { BotTeam.Defender } = {}
			for _, p in
				{ Vector3.new(10, STAND, -20), Vector3.new(30, STAND, -18), Vector3.new(50, STAND, -10) }
			do
				table.insert(
					defs,
					{ pos = p, speed = Config.Movement.SprintSpeed, delay = BotLimits.reaction() }
				)
			end
			local list = BotBrain.targets(contact, 1, -1, defs)
			expect.truthy(#list > 20, "many reachable cells")
			local best = -math.huge
			for _, t in list do
				best = math.max(best, t.margin)
				expect.truthy(t.cell.X > 0 and Court.isIn(t.cell), "target in the opponent's court")
			end
			local aim, cell, margin =
				BotBrain.attackAim(BotBrain.rng(1), 1, contact, 1, -1, Vector3.xAxis, defs)
			expect.near(margin :: number, best, 1e-9, "the best margin")
			expect.truthy((cell :: Vector3).Z > 10, `open right side, got {cell}`)
			local path =
				TouchMath.buildSpike(Trajectory.new(contact, Vector3.zero, 0, nil, 1, 0), 0, aim, 1, 1)
			local _, land = Trajectory.landing(path, BallSim.floorContactY())
			expect.truthy(
				(Vector3.new(land.X, 0, land.Z) - (cell :: Vector3)).Magnitude < 1,
				`difficulty 1: lands on the cell ({land} vs {cell})`
			)
		end
	)

	test("difficulty: 1 = no timing / aim noise, 0 = T-081's noise", function()
		local traj = freeBall()
		local bots = {
			view(1, "A", "setter", 1, Vector3.new(-6, STAND, 20)),
			view(2, "A", "hitter", 2, Vector3.new(-30, STAND, 2)),
			view(101, "B", "setter", 1, Vector3.new(20, STAND, 0)),
			view(102, "B", "hitter", 2, Vector3.new(30, STAND, 0)),
		}
		local w1 = world(traj, "Receive", bots, 1)
		local t1 = BotBrain.assign(w1, "A", never)[2]
		expect.equal(t1.kind, "receive")
		-- R-063 fix 1: the contact is the box-aware intercept's sample (goalAt = contact - 0.1, press = contact - 0.05)
		expect.near(t1.pressAt :: number, t1.goalAt + 0.05, 1e-9, "no timing noise")
		local spread = 0
		for seed = 1, 20 do
			local w0 = world(traj, "Receive", bots, 0)
			w0.rng = BotBrain.rng(seed)
			local t0 = BotBrain.assign(w0, "A", never)[2]
			spread = math.max(spread, math.abs((t0.pressAt :: number) - (t0.goalAt + 0.05)))
		end
		expect.truthy(spread > 0.5 / 60, "difficulty 0 adds frame noise")
		expect.near(BotBrain.reaction(1), BotLimits.reaction(), 1e-12, "no added reaction at max")
		expect.near(BotBrain.reaction(0), BotLimits.reaction() + Config.Bot.ExtraReaction, 1e-12)
	end)

	test("serve: with receivers the floater aims at the seam (farthest from every receiver)", function()
		local side = -1
		local spot = Vector3.new(-(Court.halfLength() + Config.Serve.BaselineGap), STAND, 0)
		local recv: { BotTeam.Defender } = {}
		for _, p in { Vector3.new(30, STAND, 15), Vector3.new(30, STAND, -15), Vector3.new(50, STAND, 0) } do
			table.insert(recv, { pos = p, speed = Config.Movement.SprintSpeed, delay = BotLimits.reaction() })
		end
		local task = BotBrain.serveTask(BotBrain.rng(4), side, 0, spot, recv, 1)
		local facing = BotBrain.netFacing(side)
		local root = CFrame.lookAt(spot, spot + facing)
		local target =
			TouchMath.serveTarget(TouchMath.serveHand(root, 1), task.aim :: Vector3, facing, side, 1)
		expect.truthy(Court.isIn(target), `in: {target}`)
		local chosen = BotTeam.reachTime(recv, target)
		local random = BotBrain.serveTask(BotBrain.rng(4), side, 0, spot)
		local rt = TouchMath.serveTarget(TouchMath.serveHand(root, 1), random.aim :: Vector3, facing, side, 1)
		expect.truthy(chosen >= BotTeam.reachTime(recv, rt) - 1e-9, "at least as open as the random aim")
		expect.truthy(chosen > 0.6, `the seam is far from everyone ({chosen} s)`)
	end)

	test(
		"R-054 digReach: slack = -pathMargin without head starts; a head start covers the gap; best = that defender",
		function()
			local spike =
				TouchMath.buildSpikeTo(Vector3.new(-2, 12, 0), Vector3.new(40, 0, 10), 1, -1, 10) :: Trajectory.Trajectory
			local flight = BallSim.plan(spike).landTime - spike.t0
			local speed = Config.Movement.SprintSpeed
			local defs: { BotTeam.Defender } = {
				{ pos = Vector3.new(50, STAND, -25), speed = speed, delay = BotLimits.reaction() },
				-- T-129: (20, 25) -> (14, 30): the 21-stud dive reaches the landing from (20, 25)
				{ pos = Vector3.new(14, STAND, 30), speed = speed, delay = BotLimits.reaction() },
			}
			local r = BotTeam.digReach(spike, flight, defs)
			expect.near(r.slack, -BotTeam.pathMargin(spike, flight, defs), 1e-12)
			expect.near(r.tti, flight - r.slack, 1e-12)
			expect.truthy(r.slack < 0, `nobody gets there from these spots ({r.slack})`)
			-- Defender 1 already ran 40 studs toward the ball (ideal base spot): reachable, and it is the best.
			local ideal = {
				{ pos = defs[1].pos, speed = speed, delay = BotLimits.reaction(), pre = 40 },
				{ pos = defs[2].pos, speed = speed, delay = BotLimits.reaction() },
			}
			local r2 = BotTeam.digReach(spike, flight, ideal)
			expect.equal(r2.best, 1)
			expect.truthy(r2.slack >= 0 and r2.tti <= flight, `reachable with the head start ({r2.slack})`)
			expect.truthy(r2.slack <= flight - BotLimits.reaction() + 1e-9, "the reaction still applies")
			expect.equal(BotTeam.digReach(spike, flight, {}).best, nil)
		end
	)
end
