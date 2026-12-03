--!strict
-- T-090 part 9 (A-056): the block keeps reading until its charge.
--   * BotBrain.blockReread reads only visible state: the same answer whatever the opponents' tasks / aim commits;
--     an airborne hitter is read from its arc (predictContact + blockWindow +- Bot.ReadSpreadFloor, the speed from
--     when it was first seen in the air);
--   * BotDriver.blockReaim: a re-read reaches the blocker's goal BotBrain.reaimDelay later, never earlier; the goal
--     moves only along the net, at most Movement.SprintSpeed x the time left to the charge start; the take-off and
--     charge stay; moves under Bot.BlockReaimMin are dropped;
--   * no re-aim when off (Bot.BlockReaimEvery 0), without a live Set / possession, or for a blocker in the air,
--     charging, diving or passive; reads come every BotBrain.reaimEvery(level) (4x less often at difficulty 0);
--   * two blockers take the pairing with the smaller largest move;
--   * BotDriver.frameDt (the aim commit's window in game): the real step clamped to [1/240, 1/30];
--   * default off (Bot.BlockReaimEvery 0, Q-029): no world read, no move;
--   * MatchSim's ReaimAdapter: no ball / a pick -> nothing.

local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local Config = require("../src/shared/Config")
local MatchSim = require("./MatchSim")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Body = BotDriver.Body
type Task = BotBrain.Task

local STAND = BotBrain.STANDING_Y

type Snap = { w: BotBrain.World, team: string, side: number, hitter: BotBrain.BotView }
local snapCache: Snap? = nil

-- A real 6v6 moment from MatchSim: an attacker in the air under a live set, read by the defending team.
local function takeoffSnap(): Snap
	if snapCache then
		return snapCache
	end
	local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = 8500, difficulty = 1 })
	local got: Snap? = nil
	sim.onFrame = function(s: any)
		local ball = s.ball
		local attacking = (s.rally :: any).possession
		if got or not ball or ball.kind ~= "Set" or attacking == nil then
			return
		end
		local a = MatchSim.checkAdapter(s)
		if a.attackerAirborne(attacking, ball.toucher) then
			local team = if attacking == "A" then "B" else "A"
			local w = a.world(team)
			local h = BotBrain.attackTakeoff(w, team)
			if h and BotBrain.predictContact(w.traj, h, w.now, BotBrain.planEnd(w.plan)) then
				-- T-140: the sim keeps mutating its own rally (possession turns over at the rally end): copy it, as planSnap does
				w.rally = table.clone(w.rally)
				got = { w = w, team = team, side = BotBrain.sideSign(team), hitter = h }
			end
		end
	end
	-- R-063 fix 1: the snapshot is seed 8500's first take-off under the receive planner these rows were written on
	-- (Bot.ReceiveIntercept 0, the old exact point); the box-aware receive moves the rally to another moment
	local was = Tune.get("Bot.ReceiveIntercept")
	Tune.set("Bot.ReceiveIntercept", 0)
	local ok, err = pcall(function()
		for _ = 1, 8 do
			MatchSim.rally(sim)
			if got then
				break
			end
		end
	end)
	Tune.set("Bot.ReceiveIntercept", was)
	if not ok then
		error(err, 0)
	end
	assert(got, "no take-off under a set in 8 rallies")
	snapCache = got
	return got
end

local function newBody(side: number, z: number): Body
	local pos = Vector3.new(side * 1.5, STAND, z)
	return {
		pos = pos,
		prevPos = pos,
		vel = Vector3.zero,
		facing = BotBrain.netFacing(side),
		side = side,
		air = nil,
		lastAir = nil,
		chargeFrom = nil,
		spikeFrom = nil,
		blockHeld = false,
		stance = false,
		dive = nil,
		press = nil,
		task = nil,
		passive = false,
	}
end

local function blockTask(side: number, z: number, jumpAt: number, charge: number): Task
	return {
		kind = "block",
		goal = Vector3.new(side * 1.5, STAND, z),
		goalAt = jumpAt - charge * Tune.get("Jump.ChargeTime"),
		facing = BotBrain.netFacing(side),
		jumpAt = jumpAt,
		jumpCharge = charge,
		running = false,
	}
end

type Rig = {
	a: BotDriver.ReaimAdapter,
	st: BotDriver.ReaimState,
	bodies: { [number]: Body },
	worlds: { number },
	moves: { string },
}

type RigOpts = { kind: string?, possession: string?, noBall: boolean?, level: number? }

-- A stub ReaimAdapter over the snapshot's world (its clock moved to the asked game time), with our own bodies.
local function rig(snap: Snap, bodies: { [number]: Body }, opts: RigOpts?): Rig
	local o: RigOpts = opts or {}
	local attacking = if snap.team == "A" then "B" else "A"
	local r: Rig = {
		st = BotDriver.newReaimState(),
		bodies = bodies,
		worlds = {},
		moves = {},
		a = nil :: any,
	}
	local clock = { g = snap.w.now }
	r.a = {
		ball = function(): (any?, string?)
			if o.noBall then
				return nil, nil
			end
			return snap.w.traj, o.kind or "Set"
		end,
		possession = function(): string?
			if o.possession == "none" then
				return nil
			end
			return o.possession or attacking
		end,
		team = function(team: string): { [number]: Body }
			return if team == snap.team then bodies else {}
		end,
		world = function(_team: string): BotBrain.World
			table.insert(r.worlds, clock.g)
			return snap.w -- the snapshot's view (the hitter seen at its take-off)
		end,
		level = function(_team: string): number
			return o.level or 1
		end,
		reaimed = function(id: number, fromZ: number, toZ: number)
			table.insert(r.moves, string.format("%d %.3f -> %.3f @ %.4f", id, fromZ, toZ, clock.g))
		end,
	}
	(r :: any).clock = clock
	return r
end

local function step(r: Rig, g: number): number
	(r :: any).clock.g = g
	return BotDriver.blockReaim(r.a, r.st, g)
end

-- The spot a lone blocker at goal z takes from the snapshot's read: the nearer of blockSpots.
local function expectedZ(snap: Snap, z: number): number
	local bp = BotBrain.blockReread(snap.w, snap.team, function(_id: number): number
		return snap.w.now
	end)
	assert(bp, "the snapshot's take-off has a read")
	local best = math.huge
	local out = z
	for _, s in BotBrain.blockSpots(bp.spot, true) do
		if math.abs(s.Z - z) < best then
			best, out = math.abs(s.Z - z), s.Z
		end
	end
	return out
end

-- The driver rows run with the measured "on" arm (Bot.BlockReaimEvery 0.05; the default is 0 = off, Q-029).
local function on(fn: () -> ()): () -> ()
	return function()
		local saved = Tune.get("Bot.BlockReaimEvery")
		Tune.set("Bot.BlockReaimEvery", 0.05)
		local ok, err = pcall(fn)
		Tune.set("Bot.BlockReaimEvery", saved)
		if not ok then
			error(err, 0)
		end
	end
end

return function(test)
	local function testOn(name: string, fn: () -> ())
		test(name, on(fn))
	end
	-- T-116: the delay rows run at the old reaction + latency (live TUNEs; the default is 0 + 0, perfect bots)
	local function testDelayed(name: string, fn: () -> ())
		testOn(name, function()
			Tune.withOverrides({ ["Bot.Reaction"] = 0.12, ["Bot.VirtualLatency"] = 0.06 }, fn)
		end)
	end

	test("blockReread: visible state only (the opponents' tasks / aim commits don't change it)", function()
		local snap = takeoffSnap()
		local at = function(_id: number): number
			return snap.w.now
		end
		local a = BotBrain.blockReread(snap.w, snap.team, at)
		assert(a, "a read")
		local w2 = table.clone(snap.w)
		local prev: { [number]: Task } = {}
		for _, o in snap.w.bots do
			prev[o.id] = {
				kind = "attack",
				goal = Vector3.new(-snap.side * 9, STAND, 20),
				goalAt = 0,
				facing = Vector3.new(0, 0, 1),
				contactAt = snap.w.now + 0.01,
				aimCommit = {
					at = snap.w.now,
					version = 0,
					traj = snap.w.traj,
					cell = Vector3.new(snap.side * 20, 0, -20),
					aim = Vector3.new(1, 0, 0),
					yaw = 30,
					margin = 1,
				},
			} :: any
		end
		w2.prev = prev
		local b = BotBrain.blockReread(w2, snap.team, at)
		assert(b, "a read")
		expect.near(b.spot.Z, a.spot.Z, 1e-12, "same spot")
		expect.near(b.jumpAt, a.jumpAt, 1e-12, "same take-off")
	end)

	test(
		"blockReread: an airborne hitter is read from its arc (+- ReadSpreadFloor, speed from the take-off seen)",
		function()
			local snap = takeoffSnap()
			local w = snap.w
			-- seen in the air only 0.05 s before the read contact: a short air time, so its speed differs from w.now's
			local seenAt = (
				BotBrain.predictContact(w.traj, snap.hitter, w.now, BotBrain.planEnd(w.plan)) :: number
			) - 0.05
			local got = BotBrain.blockReread(w, snap.team, function(id: number): number
				expect.equal(id, snap.hitter.id, "asks for the hitter's take-off")
				return seenAt
			end)
			assert(got, "a read")
			local untilT = BotBrain.planEnd(w.plan)
			local tc = BotBrain.predictContact(w.traj, snap.hitter, w.now, untilT) :: number
			local sp = TouchMath.spikeSpeed(TouchMath.spikeCharge(tc - seenAt)) / Tune.get("Spike.MaxSpeed")
			local window =
				BotBrain.blockWindow(w.traj, tc, sp, -snap.side, w.now, untilT, Config.Bot.ReadSpreadFloor)
			local want = BotBrain.blockPlanWindow(window, snap.side)
			assert(want, "the window crosses the net")
			expect.near(got.spot.Z, want.spot.Z, 1e-12, "spot Z")
			expect.near(got.crossAt, want.crossAt, 1e-12, "crossing time")
			-- nobody in the air: the plan's own read (predictedAttack), never the arc
			local grounded = table.clone(w)
			local bots = {}
			for _, v in w.bots do
				local c = table.clone(v)
				c.airborne = false
				table.insert(bots, c)
			end
			grounded.bots = bots
			BotBrain.blockReread(grounded, snap.team, function(_id: number): number
				error("no take-off asked when nobody is in the air")
			end)
		end
	)

	testOn(
		"T-116: limits off, the re-read reaches the goal on the read's own frame (reaimDelay 0)",
		function()
			local snap = takeoffSnap()
			local g0 = snap.w.now
			local want = expectedZ(snap, 0)
			local b = newBody(snap.side, want - 3)
			b.task = blockTask(snap.side, want - 3, g0 + 2, 0.5)
			local r = rig(snap, { [7] = b })
			expect.equal(BotBrain.reaimDelay(1), 0)
			expect.equal(step(r, g0), 1, "read and applied on the same frame")
			expect.near((b.task :: Task).goal.Z, want, 1e-9, "goal Z = the re-read")
		end
	)

	testDelayed(
		"blockReaim: the re-read reaches the goal reaimDelay later; only Z moves; take-off / charge stay",
		function()
			local snap = takeoffSnap()
			local g0 = snap.w.now
			local want = expectedZ(snap, 0)
			local b = newBody(snap.side, want - 3) -- 3 studs off the read, plenty of time to the charge
			b.task = blockTask(snap.side, want - 3, g0 + 2, 0.5)
			local r = rig(snap, { [7] = b })
			local delay = BotBrain.reaimDelay(1)
			expect.equal(step(r, g0), 0, "read now, not yet at the feet")
			expect.equal(step(r, g0 + delay - 1e-6), 0, "still on its way")
			expect.near((b.task :: Task).goal.Z, want - 3, 1e-5, "goal unchanged before the delay") -- float32 Vector3 (T-140 spot)
			expect.equal(step(r, g0 + delay), 1, "arrives at the delay")
			local t = b.task :: Task
			expect.near(t.goal.Z, want, 1e-9, "goal Z = the re-read")
			expect.equal(t.goal.X, snap.side * 1.5, "X stays")
			expect.equal(t.jumpAt, g0 + 2, "take-off stays")
			expect.equal(t.jumpCharge, 0.5, "charge stays")
			expect.equal(#r.moves, 1, "one hook")
		end
	)

	-- T-111 part 1c: the re-read's spots are box centres; the goal (a root) is blockRoot of the spot.
	testDelayed("blockReaim: with Block.BoxSide the goal Z is the spot minus right x BoxSide", function()
		local snap = takeoffSnap()
		local g0 = snap.w.now
		local want = expectedZ(snap, 0)
		local rightZ = BotBrain.netFacing(snap.side):Cross(Vector3.yAxis).Z
		Tune.withOverrides({ ["Block.BoxSide"] = 0.5 }, function()
			local b = newBody(snap.side, want - 3)
			b.task = blockTask(snap.side, want - 3, g0 + 2, 0.5)
			local r = rig(snap, { [7] = b })
			step(r, g0)
			expect.equal(step(r, g0 + BotBrain.reaimDelay(1)), 1, "moved")
			-- 1e-6: the goal is a float32 Vector3 component (6e-8 off at TimeScale 0.85, T-155)
			expect.near((b.task :: Task).goal.Z, want - rightZ * 0.5, 1e-6, "goal = blockRoot(spot)")
		end)
	end)

	testOn(
		"blockReaim: at most SprintSpeed x the time left to the charge start; nothing once that has passed",
		function()
			local snap = takeoffSnap()
			local g0 = snap.w.now
			local want = expectedZ(snap, 0)
			local delay = BotBrain.reaimDelay(1)
			local left = 0.1 -- s from the arrival to the charge start
			local charge = 0.5
			local jumpAt = g0 + delay + left + charge * Tune.get("Jump.ChargeTime")
			local b = newBody(snap.side, want - 20)
			b.task = blockTask(snap.side, want - 20, jumpAt, charge)
			local r = rig(snap, { [7] = b })
			step(r, g0)
			step(r, g0 + delay)
			local reach = Tune.get("Movement.SprintSpeed") * left
			expect.near((b.task :: Task).goal.Z, want - 20 + reach, 1e-5, "clamped to the shuffle reach") -- float32 at |z| 20
			-- a re-read that arrives after the charge start does nothing
			local b2 = newBody(snap.side, want - 5)
			b2.task = blockTask(
				snap.side,
				want - 5,
				g0 + delay * 0.5 + charge * Tune.get("Jump.ChargeTime"),
				charge
			)
			local r2 = rig(snap, { [8] = b2 })
			step(r2, g0)
			expect.equal(step(r2, g0 + delay), 0, "too late")
			expect.near((b2.task :: Task).goal.Z, want - 5, 1e-5, "goal unchanged") -- float32 Vector3
		end
	)

	testOn(
		"blockReaim: off / no Set / no possession / no ball, and busy or passive blockers never move",
		function()
			local snap = takeoffSnap()
			local g0 = snap.w.now
			local want = expectedZ(snap, 0)
			local delay = BotBrain.reaimDelay(1)
			local function fresh(): Body
				local b = newBody(snap.side, want - 3)
				b.task = blockTask(snap.side, want - 3, g0 + 2, 0.5)
				return b
			end
			type Case = { name: string, opts: RigOpts?, setup: (Body) -> () }
			local cases: { Case } = {
				{ name = "Spike ball", opts = { kind = "Spike" }, setup = function(_b: Body) end },
				{ name = "no possession", opts = { possession = "none" }, setup = function(_b: Body) end },
				{ name = "no ball", opts = { noBall = true }, setup = function(_b: Body) end },
				{
					name = "charging",
					opts = nil,
					setup = function(b: Body)
						b.chargeFrom = g0
					end,
				},
				{
					name = "passive",
					opts = nil,
					setup = function(b: Body)
						b.passive = true
					end,
				},
				{
					name = "diving",
					opts = nil,
					setup = function(b: Body)
						b.dive = { at = g0, dir = Vector3.xAxis, start = b.pos, used = false }
					end,
				},
				{
					name = "in the air",
					opts = nil,
					setup = function(b: Body)
						b.air = { t0 = g0, start = b.pos, hvel = Vector3.zero, vy0 = 20, landAt = 1 }
					end,
				},
				{
					name = "not a block",
					opts = nil,
					setup = function(b: Body)
						(b.task :: Task).kind = "base"
					end,
				},
			}
			for _, c in cases do
				local b = fresh()
				c.setup(b)
				local r = rig(snap, { [7] = b }, c.opts)
				step(r, g0)
				step(r, g0 + delay)
				expect.near((b.task :: Task).goal.Z, want - 3, 1e-5, c.name .. ": goal unchanged") -- float32 Vector3
				expect.equal(#r.moves, 0, c.name .. ": no hook")
			end
			local saved = Tune.get("Bot.BlockReaimEvery")
			Tune.set("Bot.BlockReaimEvery", 0)
			local b = fresh()
			local r = rig(snap, { [7] = b })
			step(r, g0)
			step(r, g0 + delay)
			Tune.set("Bot.BlockReaimEvery", saved)
			expect.near((b.task :: Task).goal.Z, want - 3, 1e-5, "off: goal unchanged") -- float32 Vector3
			expect.equal(#r.worlds, 0, "off: no world read")
		end
	)

	testOn(
		"blockReaim: reads every reaimEvery(level), 4x less often at difficulty 0; small moves dropped",
		function()
			local snap = takeoffSnap()
			local g0 = snap.w.now
			local function reads(level: number): number
				local want = expectedZ(snap, 0)
				local b = newBody(snap.side, want)
				b.task = blockTask(snap.side, want + 0.1, g0 + 5, 0) -- 0.1 off the read: under BlockReaimMin
				local r = rig(snap, { [7] = b }, { level = level })
				for i = 0, 59 do
					step(r, g0 + i / 60)
				end
				expect.equal(#r.moves, 0, "a move under BlockReaimMin is dropped")
				expect.near((b.task :: Task).goal.Z, want + 0.1, 1e-5, "goal kept")
				return #r.worlds
			end
			expect.near(BotBrain.reaimEvery(1), Tune.get("Bot.BlockReaimEvery"), 1e-12, "level 1 interval")
			expect.near(
				BotBrain.reaimEvery(0),
				Tune.get("Bot.BlockReaimEvery") * 4,
				1e-12,
				"level 0 interval"
			)
			local n1, n0 = reads(1), reads(0)
			expect.equal(n1, 20, "1 s at level 1: every 0.05 s")
			expect.equal(n0, 5, "1 s at level 0: every 0.2 s")
		end
	)

	testOn("blockReaim: two blockers take the pairing with the smaller largest move", function()
		local snap = takeoffSnap()
		local g0 = snap.w.now
		local bp = BotBrain.blockReread(snap.w, snap.team, function(_id: number): number
			return g0
		end)
		assert(bp, "a read")
		local spots = BotBrain.blockSpots(bp.spot, true)
		expect.equal(#spots, 2, "6v6: two spots")
		-- body 3 starts just past spot 2, body 9 just past spot 1: the swapped pairing is the short one
		local s1, s2 = spots[1].Z, spots[2].Z
		local away = if s2 > s1 then 1 else -1
		local b3 = newBody(snap.side, s2 + away)
		b3.task = blockTask(snap.side, s2 + away, g0 + 3, 0)
		local b9 = newBody(snap.side, s1 - away)
		b9.task = blockTask(snap.side, s1 - away, g0 + 3, 0)
		local r = rig(snap, { [3] = b3, [9] = b9 })
		step(r, g0)
		step(r, g0 + BotBrain.reaimDelay(1))
		expect.near((b3.task :: Task).goal.Z, s2, 1e-9, "body 3 -> spot 2")
		expect.near((b9.task :: Task).goal.Z, s1, 1e-9, "body 9 -> spot 1")
	end)

	test("frameDt: the real step clamped to [1/240, 1/30]; an empty step keeps the last", function()
		expect.near(BotDriver.frameDt(0, 1 / 60, 0.5), 1 / 60, 1e-12, "60 Hz")
		expect.near(BotDriver.frameDt(0, 1 / 30, 0.5), 1 / 30, 1e-12, "30 Hz")
		expect.near(BotDriver.frameDt(0, 0.1, 0.5), 1 / 30, 1e-12, "a hitch: two 60 Hz frames at most")
		expect.near(BotDriver.frameDt(0, 1e-4, 0.5), 1 / 240, 1e-12, "a tiny step")
		expect.equal(BotDriver.frameDt(1, 1, 0.02), 0.02, "empty step")
		expect.equal(BotDriver.frameDt(1, 0.5, 0.02), 0.02, "backwards")
	end)

	test("default: off (Bot.BlockReaimEvery 0, Q-029) -> no world read, no move", function()
		expect.equal(Tune.get("Bot.BlockReaimEvery"), 0, "default off")
		local snap = takeoffSnap()
		local b = newBody(snap.side, 0)
		b.task = blockTask(snap.side, 0, snap.w.now + 2, 0)
		local r = rig(snap, { [7] = b })
		for i = 0, 30 do
			step(r, snap.w.now + i / 60)
		end
		expect.equal(#r.worlds, 0, "no world read")
		expect.equal(#r.moves, 0, "no move")
	end)

	test("MatchSim's ReaimAdapter: no ball or a Stillpoint pick -> no ball", function()
		local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = 8500, difficulty = 1 })
		local a = MatchSim.reaimAdapter(sim)
		expect.equal(a.ball(), nil, "no ball at the start")
		local checked = false
		sim.onFrame = function(sm: any)
			local ball = sm.ball
			if checked or not ball then
				return
			end
			checked = true
			local key, kind = a.ball()
			expect.equal(key, ball.version, "key = the ball version")
			expect.equal(kind, ball.kind, "its kind")
			sm.pick = {}
			expect.equal(a.ball(), nil, "a pick")
			sm.pick = nil
		end
		MatchSim.rally(sim)
		expect.equal(checked, true, "saw a ball")
		expect.equal(a.level("A"), 1, "the sim's level")
	end)
end
