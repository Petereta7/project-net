--!strict
-- R-069 fix 2: no reflex. `detect` fired only a planned press, so when BotTeam.call gave no owner nobody pressed, even
-- for a ball flying through a bot's receive box (the human's "they don't even try"). With Bot.Reflex 1, each frame
-- (BotDriver.reflex) a free bot whose box the live ball enters within Bot.ReflexHorizon stops, takes the stance and
-- presses Receive for it, unless a teammate holds a posted claim (a ball task, a live press, a dive; the game adds a
-- human in the bump stance near it).
--   * reflexTouchNo, pure: the rules (a toss, our own live serve, a double touch, a 4th touch = no; a block or 1v1
--     lets the last toucher play again);
--   * reflexEntry, pure: a ball through the box -> its entry time and point; past the window or wide -> nil;
--   * reflexTask: stand still facing as measured, stance from now, press at the entry - 0.05 (not before now);
--   * the driver: an uncalled ball through a box -> pressed; a teammate's claim (task / press / dive) -> not; flag 0,
--     inside the reaction, a busy body, the game's human claim -> not; two boxes -> the earlier entry (then the lower
--     id); one reflex per team; the body then steps into the stance and presses at its pressAt (BotDriver.stepBody);
--   * the TuneList rows.
-- Mutations (run, reverted; 21 of 21 killed): reflexTouchNo without the own-serve / double-touch block exception /
-- 4th-touch / JumpToss checks; pressAt not clamped to now; stance from the press, not now; "backup" or "attack" not a
-- claim; the entry time = the segment end; touch-2 of a team of one not over the net; the press or the dive claim
-- dropped; the reaction gate at t0; the flag check dropped; charging / a due take-off / the server counted free; ties
-- to the later id; the human claim ignored; no horizon; the touch-rule skip dropped.
-- R-210 (the game's yield vs a reflex on the same frame): the human claim is tested at the entry point (the ball point
-- the bot would play), not b.pos; a body whose yieldedBall is the live trajectory is not free; a new ball clears it.
-- Mutations (run, reverted): claimed(team, b.pos, g); the yieldedBall check dropped.
-- A-202 (Bot.Reflex 2, the runtime trigger): when the team's bot owner of the live ball hasn't touched it (no new
-- ball) by its planned contact + 2 x VirtualLatency + one frame and the ball hasn't landed, the backup, else the free
-- body nearest the ball, takes the dive adapter.rescueDive gives (one per team per ball; a planned backup dive / press
-- is that team's play; a human claim at the dive's ball point, a yielded bot, a human owner -> nothing).

local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local BotLimits = require("../src/shared/BotLimits")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y
local DT = 1 / 60

type Rally = BotDriver.ReflexRally

local function rally(fields: { [string]: any }?): Rally
	local r: any = {
		possession = nil,
		touches = 0,
		lastToucher = nil,
		lastWasBlock = false,
		servingTeam = "A",
		serveLive = false,
	}
	for k, v in fields or {} do
		r[k] = v
	end
	return r
end

-- A ball coming down on B's side (X > 0) from the net, and the root on B's side whose box holds it at `at`.
local FACING = Vector3.new(-1, 0, 0) -- B faces the net (-X)
-- The ball passes the centre of the box of a root standing at (12, STAND, 3) at `at` (the path is shifted so it does:
-- a trajectory's shape doesn't depend on its start point).
local ROOT = Vector3.new(12, STAND, 3)
local V0 = Vector3.new(14, 4, 0)
local function ballAndRoot(at: number): (Trajectory.Trajectory, Vector3, Vector3)
	local box = TouchMath.receiveBox(CFrame.lookAt(ROOT, ROOT + FACING), 1)
	local c = box.Position
	local p0 = Vector3.new(0, 14, 3)
	local shift = c - Trajectory.positionAt(Trajectory.new(p0, V0, 0), at)
	local traj = Trajectory.new(p0 + shift, V0, 0)
	return traj, ROOT, c
end

local function body(pos: Vector3, side: number): BotDriver.Body
	return {
		pos = pos,
		prevPos = pos,
		vel = Vector3.zero,
		facing = FACING,
		side = side,
		air = nil,
		lastAir = nil,
		chargeFrom = nil,
		spikeFrom = nil,
		blockHeld = false,
		stance = false,
		dive = nil,
		press = nil,
		task = { kind = "base", goal = pos, goalAt = 0, facing = FACING },
		passive = false,
	} :: any
end

type Fake = {
	adapter: BotDriver.ReflexAdapter,
	bodies: { [string]: { [number]: BotDriver.Body } },
	taken: { { id: number, entry: number } },
}

local function fake(
	traj: Trajectory.Trajectory,
	r: Rally?,
	claimed: ((string, Vector3, number) -> boolean)?,
	lvl: number?
): Fake
	local f: Fake = { bodies = { A = {}, B = {} }, taken = {} } :: any
	f.adapter = {
		ball = function()
			return traj, "Spike", 10
		end,
		rally = function()
			return r or rally({ possession = "A", touches = 3, lastToucher = 99 })
		end,
		teams = function()
			return { "A", "B" }
		end,
		team = function(team: string)
			return f.bodies[team]
		end,
		teamSize = function()
			return 6
		end,
		oneVsOne = function()
			return false
		end,
		level = function()
			return lvl or 1
		end,
		mult = function()
			return 1
		end,
		step = function()
			return DT
		end,
		claimed = claimed,
		reflexed = function(id: number, _task: BotBrain.Task, entry: number)
			table.insert(f.taken, { id = id, entry = entry })
		end,
		scope = nil,
	}
	return f
end

local function on<R>(flag: number, fn: () -> R): R
	return Tune.withOverrides({ ["Bot.Reflex"] = flag }, fn)
end

local G = BotLimits.reaction() + 0.05 -- past the team's reaction to the ball sent at 0
local AT = G + 0.3 -- the ball reaches the box 0.3 s later (inside Bot.ReflexHorizon 0.6)

return function(test)
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"R-069 fix 2: reflexEntry finds the box entry inside the window, nothing outside it",
		"R-069 fix 2: flag 0, the reaction, a busy body, a human claim, a toss: no reflex",
	})
	test("R-069 fix 2: reflexTouchNo follows the touch rules", function()
		local function no(r: Rally, id: number, kind: string?, one: boolean?): number?
			return BotBrain.reflexTouchNo(r, "B", id, kind, one == true)
		end
		expect.equal(
			no(rally({ possession = "A", touches = 3 }), 1, "Spike"),
			1,
			"a ball from the other team"
		)
		expect.equal(no(rally(), 1, "Serve"), 1, "A's serve, B receives")
		expect.equal(no(rally(), 1, "Toss"), nil, "a toss is nobody's")
		expect.equal(no(rally(), 1, "JumpToss"), nil, "a jump toss is nobody's")
		expect.equal(no(rally(), 1, nil), nil, "no ball")
		expect.equal(
			no(rally({ servingTeam = "B", serveLive = true }), 1, "Serve"),
			nil,
			"our own live serve"
		)
		expect.equal(no(rally({ possession = "B", touches = 1, lastToucher = 2 }), 1, "Receive"), 2)
		expect.equal(no(rally({ possession = "B", touches = 2, lastToucher = 2 }), 1, "Set"), 3)
		expect.equal(
			no(rally({ possession = "B", touches = 3, lastToucher = 2 }), 1, "Receive"),
			nil,
			"a 4th touch"
		)
		expect.equal(
			no(rally({ possession = "B", touches = 1, lastToucher = 1 }), 1, "Receive"),
			nil,
			"a double touch"
		)
		expect.equal(
			no(rally({ possession = "B", touches = 0, lastToucher = 1, lastWasBlock = true }), 1, "Block"),
			1,
			"after our own block the blocker plays again"
		)
		expect.equal(
			no(rally({ possession = "B", touches = 1, lastToucher = 1 }), 1, "Receive", true),
			2,
			"1v1"
		)
	end)

	-- `slack`: how far off the inflated box the entry point may sit (the pinned row: 1e-3 on the thin slab).
	local function entryRow(slack: number)
		local traj, root, p = ballAndRoot(AT)
		local t, q = BotBrain.reflexEntry(traj, root, FACING, G, G + 0.6, DT, 1)
		expect.truthy(t ~= nil and q ~= nil, "the ball enters the box")
		local tt, qq = t :: number, q :: Vector3
		expect.truthy(tt <= AT + 1e-6 and tt >= G, `entry {tt} by the box-centre time {AT}`)
		local box, size = TouchMath.receiveBox(CFrame.lookAt(root, root + FACING), 1)
		local l = box:PointToObjectSpace(qq)
		local r = Config.Ball.Diameter / 2 + slack
		expect.truthy(
			math.abs(l.X) <= size.X / 2 + r
				and math.abs(l.Y) <= size.Y / 2 + r
				and math.abs(l.Z) <= size.Z / 2 + r,
			"the entry point is on the box (+ the ball radius)"
		)
		expect.truthy((qq - p).Magnitude < 8, "the entry is on the way to the centre point")
		-- the window ends before the entry -> nil; an empty window -> nil
		expect.equal(BotBrain.reflexEntry(traj, root, FACING, G, tt - 0.02, DT, 1), nil, "window too short")
		expect.equal(BotBrain.reflexEntry(traj, root, FACING, G, G, DT, 1), nil, "empty window")
		-- a root 6 studs to the side: the ball never enters its box
		expect.equal(
			BotBrain.reflexEntry(traj, root + Vector3.new(0, 0, 6), FACING, G, G + 0.6, DT, 1),
			nil,
			"a box the ball misses"
		)
		-- a larger Zone box finds it no later
		local tz = BotBrain.reflexEntry(traj, root, FACING, G, G + 0.6, DT, 1.3) :: number
		expect.truthy(tz <= tt + 1e-9, "Zone box no later")
	end
	test("R-069 fix 2: reflexEntry finds the box entry inside the window, nothing outside it", function()
		entryRow(1e-3)
	end)
	-- T-244 batch report, the live twin: on today's box (3.9 thick, centre 0.95 up) the ball meets the inflated top face
	-- 0.0012 stud past the 1e-3 slack: the entry time is interpolated along the 1/60 s chord, and the arc sags off the
	-- chord by up to g dt^2 / 8 (0.0028 at g 80). The twin's slack is that sag + 1e-3. Mutant (by hand, Dec 8): the
	-- pinned 1e-3 on the live box fails (l.Y 2.8897 vs 2.8885).
	test(
		"R-069 fix 2: reflexEntry finds the box entry inside the window, nothing outside it (live ball)",
		function()
			entryRow(Config.Ball.Gravity * DT * DT / 8 + 1e-3)
		end
	)

	test(
		"R-069 fix 2: reflexTask stands still, stance now, press at the entry - 0.05 (not before now)",
		function()
			local pos = Vector3.new(12, STAND, 3)
			local target = BotTeam.setterTarget(1)
			local t = BotBrain.reflexTask(pos, FACING, 2, 2.3, Vector3.new(11, 3, 3), target)
			expect.equal(t.kind, "receive")
			expect.equal(t.reflex, true)
			expect.vecNear(t.goal, pos, 1e-6)
			expect.equal(t.goalAt, 2)
			expect.vecNear(t.facing, FACING, 1e-6, "no turn")
			expect.equal(t.pressKind, "Receive")
			expect.near(t.pressAt :: number, 2.25, 1e-9)
			expect.equal(t.stanceFrom, 2)
			local early = BotBrain.reflexTask(pos, FACING, 2, 2.02, Vector3.new(11, 3, 3), target)
			expect.equal(early.pressAt, 2, "an entry inside 0.05 s presses now")
			-- the pass goes toward the target (flat)
			local aim = early.aim :: Vector3
			local want = TouchMath.flatUnit(target - Vector3.new(11, 3, 3)) :: Vector3
			local flatAim = TouchMath.flatUnit(aim)
			expect.truthy(flatAim == nil or flatAim:Dot(want) > 0.99, "aims at the target")
			-- targets: touch 1 the setter, touch 2 in front of our net, touch 3 over it
			expect.vecNear(BotBrain.reflexTarget(1, 1, 6), BotTeam.setterTarget(1), 1e-6)
			expect.vecNear(BotBrain.reflexTarget(1, 1, 3), BotBrain.setterSpot(1), 1e-6)
			expect.truthy(BotBrain.reflexTarget(1, 2, 6).X > 0, "touch 2 stays on our side")
			expect.truthy(BotBrain.reflexTarget(1, 3, 6).X < 0, "touch 3 goes over")
			expect.truthy(BotBrain.reflexTarget(1, 2, 1).X < 0, "touch 2 of a team of one goes over")
		end
	)

	test("R-069 fix 2: an uncalled ball through a box is pressed; a claimed one is not", function()
		local traj, root = ballAndRoot(AT)
		-- the uncalled ball: B's bot 7 is on a base task in the path, bot 8 far away
		local f = fake(traj)
		local b7 = body(root, 1)
		f.bodies.B[7] = b7
		f.bodies.B[8] = body(Vector3.new(40, STAND, -20), 1)
		f.bodies.A[1] = body(Vector3.new(-20, STAND, 0), -1)
		local n = on(1, function()
			return BotDriver.reflex(f.adapter, G)
		end)
		expect.equal(n, 1)
		expect.equal(#f.taken, 1)
		expect.equal(f.taken[1].id, 7)
		local task = b7.task :: BotBrain.Task
		expect.equal(task.reflex, true, "bot 7 took the reflex")
		expect.near(task.pressAt :: number, math.max(G, f.taken[1].entry - 0.05), 1e-9)
		expect.equal((f.bodies.B[8].task :: BotBrain.Task).kind, "base", "bot 8 untouched")
		-- next frame: the team now holds a claim (bot 7's task), nothing more
		local again = on(1, function()
			return BotDriver.reflex(f.adapter, G + DT)
		end)
		expect.equal(again, 0, "one reflex per team per ball")

		-- each kind of posted claim by a teammate stops it
		local claims: { [string]: (BotDriver.Body) -> () } = {
			receive = function(m)
				m.task = { kind = "receive", goal = m.pos, goalAt = 0, facing = FACING } :: any
			end,
			dive = function(m)
				m.task = { kind = "dive", goal = m.pos, goalAt = 0, facing = FACING } :: any
			end,
			backup = function(m)
				m.task = { kind = "backup", goal = m.pos, goalAt = 0, facing = FACING } :: any
			end,
			attack = function(m)
				m.task = { kind = "attack", goal = m.pos, goalAt = 0, facing = FACING } :: any
			end,
			press = function(m)
				m.press = { kind = "Receive", from = 0, untilT = 9 }
			end,
			diving = function(m)
				m.dive = { at = 0, dir = FACING, start = m.pos, used = false }
			end,
		}
		for name, make in claims do
			local c = fake(traj)
			local mine = body(root, 1)
			local mate = body(Vector3.new(30, STAND, 10), 1)
			make(mate)
			c.bodies.B[7] = mine
			c.bodies.B[9] = mate
			local k = on(1, function()
				return BotDriver.reflex(c.adapter, G)
			end)
			expect.equal(k, 0, `a teammate's {name} claim: no reflex`)
			expect.equal((mine.task :: BotBrain.Task).kind, "base", `{name}: untouched`)
		end
	end)

	-- `at`: when the ball reaches the box centre (the pinned row: AT, 0.3 s after G; its box entry is past the 0.2 s
	-- horizon on the thin slab).
	local function noReflexRow(at: number)
		local traj, root = ballAndRoot(at)
		local function try(flag: number, g: number, setup: ((BotDriver.Body) -> ())?, f0: Fake?): number
			local f = f0 or fake(traj)
			local b = body(root, 1)
			if setup then
				setup(b)
			end
			f.bodies.B[7] = b
			return on(flag, function()
				return BotDriver.reflex(f.adapter, g)
			end)
		end
		expect.equal(try(1, G), 1, "the control row")
		expect.equal(try(0, G), 0, "flag 0")
		expect.equal(try(1, BotLimits.reaction() - 0.01), 0, "inside the reaction")
		-- a lower difficulty reacts later (BotBrain.reaction): the same ball, inside / past its reaction
		local slow = BotBrain.reaction(0)
		expect.truthy(slow > BotLimits.reaction() + 0.05, "difficulty 0 adds reaction")
		local tr = ballAndRoot(slow + 0.3)
		local function tryAt(g: number): number
			local f = fake(tr, nil, nil, 0)
			f.bodies.B[7] = body(ROOT, 1)
			return on(1, function()
				return BotDriver.reflex(f.adapter, g)
			end)
		end
		expect.equal(tryAt(slow - 0.02), 0, "inside difficulty 0's reaction")
		expect.equal(tryAt(slow + 0.01), 1, "past it")
		expect.equal(
			try(1, G, function(b)
				b.passive = true
			end),
			0,
			"passive"
		)
		expect.equal(
			try(1, G, function(b)
				b.chargeFrom = 0
			end),
			0,
			"charging"
		)
		expect.equal(
			try(1, G, function(b)
				b.task = { kind = "block", goal = b.pos, goalAt = 0, facing = FACING, jumpAt = 5 } :: any
			end),
			0,
			"a take-off still due"
		)
		expect.equal(
			try(1, G, function(b)
				b.task = { kind = "serve", goal = b.pos, goalAt = 0, facing = FACING } :: any
			end),
			0,
			"the server"
		)
		expect.equal(
			try(1, G, function(b)
				b.task = nil
			end),
			1,
			"no task is free"
		)
		local human = fake(traj, nil, function(team: string)
			return team == "B"
		end)
		expect.equal(try(1, G, nil, human), 0, "a human's claim")
		local ours = fake(traj, rally({ possession = "B", touches = 3, lastToucher = 2 }))
		expect.equal(try(1, G, nil, ours), 0, "a 4th touch")
		-- past the horizon: the ball is 0.3 s away; a 0.2 s horizon doesn't see it
		local short = Tune.withOverrides({ ["Bot.ReflexHorizon"] = 0.2 }, function()
			return try(1, G)
		end)
		expect.equal(short, 0, "past the horizon")
	end
	test("R-069 fix 2: flag 0, the reaction, a busy body, a human claim, a toss: no reflex", function()
		noReflexRow(AT)
	end)
	-- T-244 batch report, the live twin: today's box is 3.9 thick with its centre 0.95 up, so the same ball (0.3 s from
	-- the box centre) enters it 0.177 s after G, inside the 0.2 s horizon (Bot.ReflexHorizon's floor). The twin sends
	-- the ball later, so its box entry is >= 0.25 s after G (the lead read from reflexEntry), and checks that a 0.2 s
	-- horizon sees nothing and the default horizon fires (the control). Mutant (by hand, Dec 8): the pinned scene (AT)
	-- on the live box fails (1 reflex).
	test(
		"R-069 fix 2: flag 0, the reaction, a busy body, a human claim, a toss: no reflex (live ball)",
		function()
			local at = AT + 0.13
			local traj, root = ballAndRoot(at)
			local lead = (BotBrain.reflexEntry(traj, root, FACING, G, G + 0.8, DT, 1) :: number) - G
			expect.truthy(lead >= 0.25 and lead <= 0.35, `the entry lead {lead}`)
			expect.truthy(lead < Tune.get("Bot.ReflexHorizon"), "inside the default horizon")
			noReflexRow(at)
		end
	)

	test("R-069 fix 2: two boxes in the path -> the earlier entry, ties by the lower id", function()
		local traj, early = ballAndRoot(AT)
		local late = early + Vector3.new(2.5, 0, 0) -- further along the ball's +X travel
		local tE = BotBrain.reflexEntry(traj, early, FACING, G, G + 0.6, DT, 1) :: number
		local tL = BotBrain.reflexEntry(traj, late, FACING, G, G + 0.6, DT, 1) :: number
		expect.truthy(tE ~= nil and tL ~= nil and tL > tE + 0.05, "both boxes entered, the later one later")
		local f = fake(traj)
		f.bodies.B[3] = body(late, 1)
		f.bodies.B[5] = body(early, 1)
		on(1, function()
			return BotDriver.reflex(f.adapter, G)
		end)
		expect.equal(#f.taken, 1)
		expect.equal(f.taken[1].id, 5, "the earlier box")
		local t = fake(traj)
		t.bodies.B[6] = body(early, 1)
		t.bodies.B[4] = body(early, 1)
		on(1, function()
			return BotDriver.reflex(t.adapter, G)
		end)
		expect.equal(t.taken[1].id, 4, "a tie: the lower id")
	end)

	test(
		"R-069 fix 2: the reflex body takes the stance and presses at its pressAt (BotDriver.stepBody)",
		function()
			local traj, root = ballAndRoot(AT)
			local f = fake(traj)
			local b = body(root, 1)
			f.bodies.B[7] = b
			on(1, function()
				return BotDriver.reflex(f.adapter, G)
			end)
			local task = b.task :: BotBrain.Task
			local pressAt = task.pressAt :: number
			local pressed: number? = nil
			local a: BotDriver.Adapter = {
				staminaValue = function()
					return 100
				end,
				stamina = function() end,
				jumpCharge = function(c: number)
					return c
				end,
				diveAllowed = function()
					return true
				end,
				takeoff = function() end,
				landed = function() end,
				grounded = function() end,
				dove = function() end,
				toss = function() end,
				pressAllowed = function()
					return true
				end,
				pressed = function(kind: string, g: number)
					expect.equal(kind, "Receive")
					pressed = g
				end,
				pressExpired = function() end,
				finish = function() end,
			}
			local g = G
			local stanceAt: number? = nil
			Tune.withOverrides({ ["Bot.Reflex"] = 1 }, function()
				while g < AT and pressed == nil do
					BotDriver.stepBody(b, a, g, g + DT)
					g += DT
					if b.stance and stanceAt == nil then
						stanceAt = g
					end
				end
			end)
			expect.truthy(
				stanceAt ~= nil and (stanceAt :: number) <= G + DT + 1e-9,
				"the stance on the first frame"
			)
			expect.truthy(pressed ~= nil, "pressed")
			expect.near(pressed :: number, pressAt, 1e-9, "at its planned instant")
			expect.truthy((b.pos - root).Magnitude < 1e-3, "stood still")
			local press = b.press :: BotDriver.Press
			expect.truthy(press.untilT >= AT, "the press is live when the ball reaches the box")
		end
	)

	test("R-210: the human claim is tested at the entry point, not the bot's position", function()
		local traj, root = ballAndRoot(AT)
		local untilT = math.min(G + Tune.get("Bot.ReflexHorizon"), 10)
		local _, p = BotBrain.reflexEntry(traj, root, FACING, G, untilT, DT, 1)
		assert(p, "the control: the ball enters the box")
		expect.truthy((p - root).Magnitude > 1, "the entry point is away from the root")
		-- a recording hook that claims nothing: it sees the entry point
		local seen: { Vector3 } = {}
		local f = fake(traj, nil, function(team: string, at: Vector3, _g: number): boolean
			expect.equal(team, "B")
			table.insert(seen, at)
			return false
		end)
		f.bodies.B[7] = body(root, 1)
		local n = on(1, function()
			return BotDriver.reflex(f.adapter, G)
		end)
		expect.equal(n, 1)
		expect.equal(#seen, 1)
		expect.vecNear(seen[1], p :: Vector3, 1e-9)
		-- a human holding the stance within 0.5 of the entry point claims it; the same
		-- human test at the bot's root would not
		local function near(at: Vector3, q: Vector3): boolean
			return (Vector3.new(at.X - q.X, 0, at.Z - q.Z)).Magnitude <= 0.5
		end
		local c = fake(traj, nil, function(_team: string, at: Vector3, _g: number): boolean
			return near(at, p :: Vector3)
		end)
		local mine = body(root, 1)
		c.bodies.B[7] = mine
		expect.equal(
			on(1, function()
				return BotDriver.reflex(c.adapter, G)
			end),
			0,
			"a claim at the ball point: no reflex"
		)
		expect.equal((mine.task :: BotBrain.Task).kind, "base")
		local d = fake(traj, nil, function(_team: string, at: Vector3, _g: number): boolean
			return near(at, root)
		end)
		d.bodies.B[7] = body(root, 1)
		expect.equal(
			on(1, function()
				return BotDriver.reflex(d.adapter, G)
			end),
			1,
			"a claim only at the bot's root: the ball point is free"
		)
	end)

	test("R-210: a bot that yielded the live ball is no candidate; a new ball clears it", function()
		local traj, root = ballAndRoot(AT)
		local f = fake(traj)
		local b = body(root, 1)
		b.yieldedBall = traj
		f.bodies.B[7] = b
		expect.equal(
			on(1, function()
				return BotDriver.reflex(f.adapter, G)
			end),
			0,
			"yielded on this ball: no reflex"
		)
		expect.equal((b.task :: BotBrain.Task).kind, "base")
		-- a new ball (a new table, the same path): the stamp no longer matches
		local again = Trajectory.new(traj.p0, traj.v0, traj.t0)
		local nf = fake(again)
		nf.bodies.B[7] = b
		expect.equal(
			on(1, function()
				return BotDriver.reflex(nf.adapter, G)
			end),
			1,
			"a new ball: the yielded bot may reflex"
		)
		expect.equal((b.task :: BotBrain.Task).reflex, true)
	end)

	-- A-202: a fake with the runtime hooks: every dive asked for is granted (a "backup" task diving 0.05 s later along
	-- the facing; the ball point = the ball at that time), and each rescue is recorded.
	local function rescueFake(
		traj: Trajectory.Trajectory,
		dt: number,
		claimed: ((string, Vector3, number) -> boolean)?
	)
		local f = fake(traj, nil, claimed)
		local rescues: { { id: number, owner: number, g: number } } = {}
		local asked: { number } = {}
		f.adapter.step = function()
			return dt
		end
		f.adapter.rescueDive = function(_team: string, id: number, g: number): (BotBrain.Task?, Vector3?)
			table.insert(asked, id)
			local b = f.bodies.B[id] or f.bodies.A[id]
			local task: BotBrain.Task = {
				kind = "backup",
				goal = b.pos,
				goalAt = g,
				facing = b.facing,
				diveAt = g + 0.05,
				diveDir = b.facing,
			}
			return task, Trajectory.positionAt(traj, g + 0.05)
		end
		f.adapter.rescued = function(id: number, _task: BotBrain.Task, owner: number)
			table.insert(rescues, { id = id, owner = owner, g = (f :: any).g })
		end
		return f, rescues, asked
	end

	-- step the driver's reflex frames from `from` to `to` at `dt` (the fake records g for the rescue rows)
	local function run(f: any, from: number, to: number, dt: number, mode: number?)
		local n = math.floor((to - from) / dt + 1e-9)
		for i = 0, n do
			local g = from + i * dt
			f.g = g
			on(mode or 2, function()
				return BotDriver.reflex(f.adapter, g)
			end)
		end
	end

	local OWNER_AT = Vector3.new(14, STAND, 0)
	local function owner(contact: number): BotDriver.Body
		local o = body(OWNER_AT, 1)
		o.task = {
			kind = "receive",
			goal = OWNER_AT,
			goalAt = contact,
			facing = FACING,
			pressKind = "Receive",
			pressAt = contact,
		} :: any
		return o
	end

	test(
		"A-202: ownerContact / rescueAt: the owner's planned contact on this ball, + 2 x VirtualLatency + a frame",
		function()
			local b = owner(2)
			expect.equal(BotDriver.ownerContact(b, 0), 2, "a pending receive press")
			expect.equal(BotDriver.ownerContact(b, 2), nil, "a contact not after the ball was sent: stale")
			b.task = { kind = "free", goal = OWNER_AT, goalAt = 0, facing = FACING } :: any
			b.press = { kind = "Receive", from = 1.5, untilT = 1.7 }
			expect.equal(BotDriver.ownerContact(b, 0), 1.5, "a live press: its start")
			b.press = nil
			expect.equal(BotDriver.ownerContact(b, 0), nil, "the press spent and gone: unknown")
			b.task = { kind = "dive", goal = OWNER_AT, goalAt = 0, facing = FACING, diveAt = 1 } :: any
			expect.near(
				BotDriver.ownerContact(b, 0) :: number,
				1 + Tune.get("Dive.Duration"),
				1e-12,
				"a dive: its end"
			)
			b.task = { kind = "dive", goal = OWNER_AT, goalAt = 0, facing = FACING } :: any
			b.dive = { at = 1.2, dir = FACING, start = OWNER_AT, used = false }
			expect.near(
				BotDriver.ownerContact(b, 0) :: number,
				1.2 + Tune.get("Dive.Duration"),
				1e-12,
				"a dive under way"
			)
			b.dive = nil
			b.task = { kind = "backup", goal = OWNER_AT, goalAt = 0, facing = FACING, pressAt = 1 } :: any
			expect.equal(BotDriver.ownerContact(b, 0), nil, "a backup never owns")
			expect.near(
				BotDriver.rescueAt(1, 1 / 60),
				1 + 2 * BotLimits.get("VirtualLatency") + 1 / 60,
				1e-12,
				"A-062's time"
			)
		end
	)

	test(
		"A-202: owner missed -> the backup dives at contact + 2 x VirtualLatency + one frame (30 / 60 / 144)",
		function()
			local traj = ballAndRoot(AT)
			local C = G + 0.2
			local firsts: { [number]: number } = {}
			for _, fps in { 30, 60, 144 } do
				local dt = 1 / fps
				local f, rescues = rescueFake(traj, dt)
				f.bodies.B[3] = owner(C)
				local bk = body(Vector3.new(16, STAND, 4), 1)
				bk.task = { kind = "backup", goal = bk.pos, goalAt = 0, facing = FACING } :: any -- cover only, no press
				f.bodies.B[5] = bk
				f.bodies.B[6] = body(Vector3.new(15, STAND, 1), 1) -- free and nearer the ball: the backup still goes first
				-- the owner's press is spent on the frame it starts (the driver clears pressAt); the watch keeps it
				local spent = false
				local n = math.floor(1.5 / dt)
				for i = 0, n do
					local g = G + i * dt
					if g >= C and not spent then
						spent = true
						(f.bodies.B[3].task :: any).pressAt = nil
					end
					(f :: any).g = g
					on(2, function()
						return BotDriver.reflex(f.adapter, g)
					end)
				end
				expect.equal(#rescues, 1, `{fps} fps: one dive per team per ball`)
				expect.equal(rescues[1].id, 5, `{fps} fps: the backup`)
				expect.equal(rescues[1].owner, 3)
				local due = BotDriver.rescueAt(C, dt)
				expect.truthy(
					rescues[1].g >= due - 1e-9 and rescues[1].g < due + dt - 1e-9,
					`{fps} fps: on the first frame at / after the trigger ({rescues[1].g - due})`
				)
				local task = bk.task :: BotBrain.Task
				expect.equal(task.reflex, true, "marked for the logs")
				expect.truthy(task.diveAt ~= nil, "a dive")
				firsts[fps] = rescues[1].g
			end
			local nominal = BotDriver.rescueAt(C, 0)
			for fps, g in firsts do
				expect.truthy(
					g - nominal <= 2 / fps + 1e-9,
					`{fps}: within one frame of the trigger ({g - nominal})`
				)
			end
			expect.truthy(
				math.abs(firsts[30] - firsts[144]) <= 1 / 30 + 1e-9,
				"30 vs 144: at most one frame apart"
			)
		end
	)

	test("A-202: owner touched in time / landed / mode 0 or 1 -> no dive", function()
		local traj = ballAndRoot(AT)
		local C = G + 0.2
		local due = BotDriver.rescueAt(C, DT)
		-- the owner touches at C: the live ball is a new one from then (a new table starting at C)
		local f, rescues = rescueFake(traj, DT)
		f.bodies.B[3] = owner(C)
		f.bodies.B[6] = body(Vector3.new(15, STAND, 1), 1)
		local live = traj
		f.adapter.ball = function()
			return live, "Spike", 10
		end
		for i = 0, math.floor(1 / DT) do
			local g = G + i * DT
			if g >= C and live == traj then
				live = Trajectory.new(Trajectory.positionAt(traj, C), Vector3.new(-5, 20, 0), C)
			end
			(f :: any).g = g
			on(2, function()
				return BotDriver.reflex(f.adapter, g)
			end)
		end
		expect.equal(#rescues, 0, "the owner's touch made a new ball: nothing to cover")
		-- landed before the trigger
		local l, lr = rescueFake(traj, DT)
		l.bodies.B[3] = owner(C)
		l.bodies.B[6] = body(Vector3.new(15, STAND, 1), 1)
		l.adapter.ball = function()
			return traj, "Spike", due - 0.01
		end
		run(l, G, G + 1, DT)
		expect.equal(#lr, 0, "the ball landed first")
		for _, mode in { 0, 1 } do
			local m, mr = rescueFake(traj, DT)
			m.bodies.B[3] = owner(C)
			m.bodies.B[6] = body(Vector3.new(15, STAND, 1), 1)
			run(m, G, G + 1, DT, mode)
			expect.equal(#mr, 0, `mode {mode}: no runtime dive`)
		end
		-- a 4th touch (B already used three): no legal play, no dive
		local t4, t4r = rescueFake(traj, DT)
		t4.adapter.rally = function()
			return rally({ possession = "B", touches = 3, lastToucher = 2 })
		end
		t4.bodies.B[3] = owner(C)
		t4.bodies.B[6] = body(Vector3.new(15, STAND, 1), 1)
		run(t4, G, G + 1, DT)
		expect.equal(#t4r, 0, "a 4th touch: no runtime dive")
		-- no rescueDive hook: no runtime trigger
		local h, hr = rescueFake(traj, DT)
		h.adapter.rescueDive = nil
		h.bodies.B[3] = owner(C)
		h.bodies.B[6] = body(Vector3.new(15, STAND, 1), 1)
		run(h, G, G + 1, DT)
		expect.equal(#hr, 0)
	end)

	test(
		"A-202: no backup -> the free body nearest the ball; a planned backup dive is the team's diver",
		function()
			local traj = ballAndRoot(AT)
			local C = G + 0.2
			local f, rescues, asked = rescueFake(traj, DT)
			f.bodies.B[3] = owner(C)
			local ball = Trajectory.positionAt(traj, BotDriver.rescueAt(C, DT))
			f.bodies.B[2] = body(Vector3.new(ball.X + 9, STAND, ball.Z), 1)
			f.bodies.B[8] = body(Vector3.new(ball.X + 2, STAND, ball.Z), 1)
			f.bodies.B[9] = body(Vector3.new(ball.X + 4, STAND, ball.Z), 1)
			local busy = body(Vector3.new(ball.X + 1, STAND, ball.Z), 1) -- nearest, but charging
			busy.chargeFrom = 0
			f.bodies.B[4] = busy
			run(f, G, G + 1, DT)
			expect.equal(#rescues, 1)
			expect.equal(rescues[1].id, 8, "the nearest free body")
			expect.equal(asked[1], 8, "asked first")
			-- a dive the hook can't give -> the next one
			local n, nr = rescueFake(traj, DT)
			n.bodies.B[3] = owner(C)
			n.bodies.B[8] = body(Vector3.new(ball.X + 2, STAND, ball.Z), 1)
			n.bodies.B[9] = body(Vector3.new(ball.X + 4, STAND, ball.Z), 1)
			local give = n.adapter.rescueDive :: any
			n.adapter.rescueDive = function(team: string, id: number, g: number)
				if id == 8 then
					return nil, nil
				end
				return give(team, id, g)
			end
			run(n, G, G + 1, DT)
			expect.equal(#nr, 1)
			expect.equal(nr[1].id, 9, "no dive for 8: the next nearest")
			-- the planned backup dive (A-202 addendum): exactly one diver, the planned one
			for _, planned in { "dive", "press", "diving" } do
				local p, pr, pa = rescueFake(traj, DT)
				p.bodies.B[3] = owner(C)
				local bk = body(Vector3.new(ball.X + 3, STAND, ball.Z), 1)
				if planned == "dive" then
					bk.task =
						{ kind = "backup", goal = bk.pos, goalAt = 0, facing = FACING, diveAt = 50 } :: any
				elseif planned == "press" then
					bk.task =
						{ kind = "backup", goal = bk.pos, goalAt = 0, facing = FACING, pressAt = 50 } :: any
				else
					bk.task = { kind = "backup", goal = bk.pos, goalAt = 0, facing = FACING } :: any
					bk.dive = { at = G + 0.1, dir = FACING, start = bk.pos, used = false }
				end
				p.bodies.B[5] = bk
				p.bodies.B[8] = body(Vector3.new(ball.X + 2, STAND, ball.Z), 1)
				run(p, G, G + 1, DT)
				expect.equal(#pr, 0, `a planned backup {planned}: no second diver`)
				expect.equal(#pa, 0, `{planned}: nobody asked`)
			end
		end
	)

	test(
		"A-202: a human owner, a human claim at the dive's ball point, a yielded bot -> not chosen",
		function()
			local traj = ballAndRoot(AT)
			local C = G + 0.2
			-- a human owner: no bot holds an owner task (the human's bots left it: base), so nothing is watched
			local h, hr = rescueFake(traj, DT)
			h.bodies.B[6] = body(Vector3.new(15, STAND, 1), 1)
			local bk = body(Vector3.new(16, STAND, 4), 1)
			bk.task = { kind = "backup", goal = bk.pos, goalAt = 0, facing = FACING } :: any
			h.bodies.B[5] = bk
			run(h, G, G + 1.5, DT)
			expect.equal(#hr, 0, "a human's ball: no runtime dive")
			-- the owner yields to a human mid-ball (yieldToHuman makes it base): the watch drops
			local y, yr = rescueFake(traj, DT)
			y.bodies.B[3] = owner(C)
			-- off the ball's path (no reflex press of its own, which would make it the new owner)
			y.bodies.B[6] = body(Vector3.new(40, STAND, -20), 1)
			run(y, G, C - 0.05, DT)
			y.bodies.B[3].task = { kind = "base", goal = OWNER_AT, goalAt = 0, facing = FACING } :: any
			y.bodies.B[3].yieldedBall = traj -- as yieldToHuman stamps it
			run(y, C - 0.05 + DT, G + 1.5, DT)
			expect.equal(#yr, 0, "the owner left the ball to a human: nothing to cover")
			-- a human claim at the dive's ball point
			local calls: { Vector3 } = {}
			local c, cr = rescueFake(traj, DT, function(_team, at, _g)
				table.insert(calls, at)
				return true
			end)
			c.bodies.B[3] = owner(C)
			c.bodies.B[6] = body(Vector3.new(15, STAND, 1), 1)
			run(c, G, G + 1.5, DT)
			expect.equal(#cr, 0, "a human claims the dive's ball: no dive")
			expect.equal(#calls, 1, "asked once: the trigger runs once per team per ball")
			local due = BotDriver.rescueAt(C, DT)
			local found = false
			for _, at in calls do
				if
					(at - Trajectory.positionAt(traj, math.ceil((due - G) / DT - 1e-9) * DT + G + 0.05)).Magnitude
					< 1e-6
				then
					found = true
				end
			end
			expect.truthy(found, "tested at the dive's ball point (the hook's), not the body")
			-- a yielded bot is out; the other free body goes
			local d, dr = rescueFake(traj, DT)
			d.bodies.B[3] = owner(C)
			local ball = Trajectory.positionAt(traj, due)
			local yb = body(Vector3.new(ball.X + 1, STAND, ball.Z), 1)
			yb.yieldedBall = traj
			yb.task = { kind = "backup", goal = yb.pos, goalAt = 0, facing = FACING } :: any -- the backup, yielded
			d.bodies.B[4] = yb
			d.bodies.B[9] = body(Vector3.new(ball.X + 5, STAND, ball.Z), 1)
			run(d, G, G + 1.5, DT)
			expect.equal(#dr, 1)
			expect.equal(dr[1].id, 9, "the yielded bot is not chosen")
		end
	)

	test("R-069 fix 2: TuneList rows (Bot.Reflex 0 .. 2, default 0; Bot.ReflexHorizon)", function()
		local found: { [string]: any } = {}
		for _, e in TuneList.Entries do
			if e.path == "Bot.Reflex" or e.path == "Bot.ReflexHorizon" then
				found[e.path] = e
			end
		end
		local r = found["Bot.Reflex"]
		expect.truthy(r ~= nil, "TuneList Bot.Reflex")
		expect.equal(r.min, 0)
		expect.equal(r.max, 2)
		expect.equal(r.step, 1)
		expect.equal(Config.Bot.Reflex, 0)
		local h = found["Bot.ReflexHorizon"]
		expect.truthy(h ~= nil, "TuneList Bot.ReflexHorizon")
		expect.truthy(Config.Bot.ReflexHorizon > BotBrain.STANCE_LEAD, "the stance is on before the touch")
	end)
end
