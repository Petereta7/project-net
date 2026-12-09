--!strict
-- T-090 part 8 (A-054): the hitter commits its aim Bot.AimCommit before the planned contact, from what it sees then.
-- The lead, the commit instant (-3 ... +3 frames, rule 3), the projected ground blocker, the committed direction at the
-- real contact, the contact-window check, and a sim row (every attack committed, no knife-edge blocks, replay clean).

local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local JumpMath = require("../src/shared/JumpMath")
local MatchLog = require("../src/shared/MatchLog")
local StillpointMath = require("../src/shared/StillpointMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local MatchRecord = require("./MatchRecord")
local expect = require("./expect")

local STAND = BotBrain.STANDING_Y

local function attack(contactAt: number): BotBrain.Task
	return {
		kind = "attack",
		goal = Vector3.zero,
		goalAt = 0,
		facing = Vector3.xAxis,
		pressKind = "Spike",
		pressAt = contactAt,
		contactAt = contactAt,
	}
end

-- A block defender whose box centre sits on point `p` (TouchMath.blockBox offsets the box from the root).
local function blockOn(p: Vector3): StillpointMath.Defender
	local root = CFrame.lookAt(Vector3.new(1.5, STAND, 0), Vector3.new(0, STAND, 0))
	local box = TouchMath.blockBox(root, 1)
	local shifted = root + (p - box.Position)
	return { root = shifted, block = true, receive = false, hitboxMult = 1 }
end

return function(test)
	-- T-253 B slice 5 (Bot.ChargeSlowRun 1): scenes found on the old run-up (a running bot sprinting through its
	-- charge, RUNUP of run-up; tests/RunPreSlow): the slowed run-up takes off earlier and slower and lands shorter,
	-- so these seeds / scenes play differently. T-253 B report slice 2: the live twin is the "(live box)" row below (seed
	-- 8502), which carries no pin, so it already runs on the slowed run-up.
	test = require("./RunPreSlow")(test, {
		"sim: every attack commits, no knife-edge blocks, aimCommit 0 = no commits, replay matches",
	})
	-- T-244 / T-246 / T-249 / T-247 B (the urgent hitbox + timing batch): rows replaying scenes / boxes found on the
	-- values before it (tests/HitPre244); their live twins come in the batch's deferred commit.
	test = require("./HitPre244")(test, {
		"sim: every attack commits, no knife-edge blocks, aimCommit 0 = no commits, replay matches",
	})
	test(
		"aimCommitLead: Bot.AimCommit at max difficulty, + AimCommitPerLevel x (1 - d) below; override; 0 = off",
		function()
			local base, per = Tune.get("Bot.AimCommit"), Tune.get("Bot.AimCommitPerLevel")
			expect.near(base, Config.Bot.AimCommit, 1e-12)
			expect.near(BotBrain.aimCommitLead(1), base, 1e-12)
			expect.near(BotBrain.aimCommitLead(0), base + per, 1e-12)
			expect.near(BotBrain.aimCommitLead(0.6), base + 0.4 * per, 1e-12)
			expect.near(BotBrain.aimCommitLead(2), base, 1e-12, "difficulty clamped")
			expect.near(BotBrain.aimCommitLead(1, 0.1), 0.1, 1e-12)
			expect.near(BotBrain.aimCommitLead(0, 0.2), 0.2 + per, 1e-12)
			expect.equal(BotBrain.aimCommitLead(1, 0), 0)
			expect.equal(BotBrain.aimCommitLead(0, 0), 0, "off stays off at every difficulty")
		end
	)

	test(
		"aimCommitDue: -3 ... +3 frames around contactAt - lead at 30 / 60 / 144 fps; once; attacks only",
		function()
			local tc, lead = 10, 0.15
			for _, fps in { 30, 60, 144 } do
				local dt = 1 / fps
				for k = -3, 3 do
					local now = tc - lead + k * dt
					expect.equal(BotBrain.aimCommitDue(attack(tc), now, lead), k >= 0, `fps {fps} frame {k}`)
				end
			end
			-- The edge instant itself commits (>=), a hair before it doesn't.
			expect.truthy(BotBrain.aimCommitDue(attack(tc), tc - lead, lead))
			expect.truthy(not BotBrain.aimCommitDue(attack(tc), tc - lead - 1e-9, lead))
			local done = attack(tc)
			done.aimCommit = { at = 9.85, version = 1, aim = Vector3.xAxis, yaw = 0 }
			expect.truthy(not BotBrain.aimCommitDue(done, tc, lead), "already committed")
			local still = attack(tc)
			still.stillpoint = true
			expect.truthy(
				not BotBrain.aimCommitDue(still, tc, lead),
				"Stillpoint attack: the map pick is its aim"
			)
			local serve = attack(tc)
			serve.kind = "jumpserve"
			expect.truthy(not BotBrain.aimCommitDue(serve, tc, lead), "jump serve aims at the contact")
			local noTc = attack(tc)
			noTc.contactAt = nil
			expect.truthy(not BotBrain.aimCommitDue(noTc, tc, lead))
			expect.truthy(not BotBrain.aimCommitDue(attack(tc), tc, 0), "lead 0 = off")
			expect.truthy(not BotBrain.aimCommitDue(nil, tc, lead))
		end
	)

	test(
		"projectedBlockRoot: full standing jump peak at the block spot, own Z (clamped inside the court)",
		function()
			local vy = BotBrain.launchVy(1, false)
			local peakY = STAND + BotBrain.rise(vy, BotBrain.apexTime(vy))
			local hw = Court.halfWidth() - 1
			for _, side in { -1, 1 } do
				local r = BotBrain.projectedBlockRoot(Vector3.new(side * 3.2, STAND, 7), side)
				expect.vecNear(r, Vector3.new(side * 1.5, peakY, 7), 1e-9)
				expect.truthy(TouchMath.blockInNetRange(r))
				expect.near(BotBrain.projectedBlockRoot(Vector3.new(side, STAND, 99), side).Z, hw, 1e-9)
				expect.near(BotBrain.projectedBlockRoot(Vector3.new(side, STAND, -99), side).Z, -hw, 1e-9)
			end
			-- Its box top is the full-jump block top the defence uses.
			local cf, size = TouchMath.blockBox(CFrame.lookAt(Vector3.new(1.5, peakY, 0), Vector3.zero), 1)
			expect.near(cf.Position.Y + size.Y / 2, BotBrain.blockTop(1), 1e-6)
		end
	)

	test(
		"projectGrounded / projectSeen: who the hitter projects as a full block jump, who it carries on its arc",
		function()
			local peak = BotBrain.projectedBlockRoot(Vector3.new(2, STAND, 5), 1)
			local base = {
				pos = Vector3.new(2, STAND, 5),
				vel = Vector3.zero,
				airborne = false,
				block = false,
				standY = STAND,
			}
			local g = BotBrain.projectGrounded(base, 1)
			expect.vecNear(g.pos, peak, 1e-9)
			expect.truthy(g.airborne == true and g.block == true and g.vel == Vector3.zero)
			expect.truthy(base.pos == Vector3.new(2, STAND, 5), "input not changed")
			local far = table.clone(base)
			far.pos = Vector3.new(Config.Block.MaxNetDistance + 0.01, STAND, 5)
			expect.equal(BotBrain.projectGrounded(far, 1), far, "off the net: as is")
			local up = table.clone(base)
			up.airborne = true
			expect.equal(BotBrain.projectGrounded(up, 1), up, "airborne: as is")

			local grav = BotBrain.gravityParams()
			local rising = {
				pos = Vector3.new(2, STAND + 3, 5),
				vel = Vector3.new(0, 20, 1),
				airborne = true,
				block = true,
				standY = STAND,
			}
			local p = BotBrain.projectSeen(rising, 0.1, 1, grav)
			local want = JumpMath.rootAt(rising.pos, rising.vel, 0.1, grav.g, grav.w, grav.c, STAND)
			expect.vecNear(p.pos, want, 1e-9, "on its floated jump")
			expect.truthy(p.airborne == true and p.block == true)
			local vyWant = JumpMath.vyAfter(20, 0.1, grav.g, grav.w, grav.c)
			expect.near(p.vel.Y, vyWant, 0.05, "velocity at the contact")
			local falling = table.clone(rising)
			falling.vel = Vector3.new(0, -30, 0)
			local landed = BotBrain.projectSeen(falling, 0.5, 1, grav)
			expect.truthy(landed.airborne == false and landed.block == false, "landed before the contact")
			expect.near(
				landed.pos.Y,
				STAND,
				1e-9,
				"where it lands, not projected (it can't jump again in time)"
			)
			local ground = BotBrain.projectSeen(base, 0.15, 1, grav)
			expect.vecNear(ground.pos, peak, 1e-9, "grounded at the net: projected")
		end
	)

	test(
		"committedAim: the committed cell from the real contact, the committed yaw; no cell -> committed aim",
		function()
			local side = -1
			local cell = Vector3.new(30, 0, 10)
			local commitContact = Vector3.new(-6, 16, 0)
			local real = commitContact + Vector3.new(0.05, 0.08, -0.09) -- the contact moves inside its frame
			local c: BotBrain.AimCommit = { at = 1, version = 1, cell = cell, aim = Vector3.xAxis, yaw = 0 }
			local aim = BotBrain.committedAim(c, real, 1, side)
			local traj = TouchMath.buildSpikeTo(real, cell, 1, side) :: Trajectory.Trajectory
			expect.vecNear(aim, traj.v0.Unit, 1e-9, "path from the real contact to the cell")
			local spike = TouchMath.buildSpikeTo(commitContact, cell, 1, side) :: Trajectory.Trajectory
			expect.truthy((aim - spike.v0.Unit).Magnitude > 1e-6, "not the commit-time direction")
			local yawed = table.clone(c)
			yawed.yaw = 1.2
			expect.vecNear(
				BotBrain.committedAim(yawed, real, 1, side),
				TouchMath.rotateYaw(traj.v0.Unit, 1.2),
				1e-9
			)
			local none: BotBrain.AimCommit =
				{ at = 1, version = 1, cell = nil, aim = Vector3.new(1, -0.2, 0).Unit, yaw = 0 }
			expect.vecNear(BotBrain.committedAim(none, real, 1, side), none.aim, 1e-12)
			local out = table.clone(c)
			out.cell = Vector3.new(-30, 0, 0) -- own court: no path -> the committed aim
			expect.vecNear(BotBrain.committedAim(out, real, 1, side), c.aim, 1e-12)
		end
	)

	test(
		"contact window: a cell is covered when the path from an earlier contact of the frame touches its box",
		function()
			local side = -1
			local traj = Trajectory.new(Vector3.new(-8, 18, 0), Vector3.new(2, -4, 0), 10, nil, 60) -- a set falling to the hitter
			local tc, dt = 10.2, 1 / 60
			local times = BotBrain.commitContactTimes(traj, tc, dt, 10)
			expect.equal(#times, 2)
			expect.near(times[1], tc - dt, 1e-12)
			expect.near(times[2], tc - dt / 2, 1e-12)
			expect.equal(#BotBrain.commitContactTimes(traj, tc, dt, tc - dt / 4), 0, "none before now")
			expect.equal(#BotBrain.commitContactTimes(traj, tc, dt, tc - 0.75 * dt), 1)

			local cell = Vector3.new(28, 0, 0)
			local pc = Trajectory.positionAt(traj, tc)
			local pe = Trajectory.positionAt(traj, tc - dt)
			local path, _, flight = TouchMath.buildSpikeTo(pc, cell, 1, side, tc)
			local early, _, fEarly = TouchMath.buildSpikeTo(pe, cell, 1, side, tc - dt)
			assert(path and flight and early and fEarly, "paths")
			-- A box over where the early path crosses the net (the earlier contact is higher), raised until only the early path touches it
			-- (the two paths are a few hundredths of a stud apart: the knife-edge the window guards against). The scan
			-- starts half a stud below the box's half height (T-127: from Config, the box is 6.8 tall) and covers 2 studs,
			-- so the box's lower edge (+ the ball's radius) passes between the two paths somewhere in it.
			local function at(p: Trajectory.Trajectory): Vector3
				return Trajectory.positionAt(p, Trajectory.planeCrossTime(p, "X", 0) :: number)
			end
			local segs = Config.Techniques.Stillpoint.PathSegments
			local prepared: { StillpointMath.DefenderBoxes } = {}
			local found = false
			local lift0 = Config.Block.Height / 2 - 0.5
			for i = 0, 2000 do
				prepared =
					StillpointMath.prepare({ blockOn(at(early) + Vector3.new(0, lift0 + i * 0.001, 0)) })
				local onPath = StillpointMath.pathCoveredByPrepared(path, prepared, segs, flight)
				local onEarly = StillpointMath.pathCoveredByPrepared(early, prepared, segs, fEarly)
				if onPath ~= "block" and onEarly == "block" then
					found = true
					break
				end
			end
			expect.truthy(found, "setup: a box only the early path touches")
			local others = { { p = pe, t = tc - dt, prepared = prepared } }
			expect.truthy(
				not BotBrain.pathsCovered(path, flight, cell, {}, 1, side, prepared),
				"tc alone: open"
			)
			expect.truthy(
				BotBrain.pathsCovered(path, flight, cell, others, 1, side, prepared),
				"window: covered"
			)
			-- Each contact is judged against its own view: the early contact with an empty view -> open.
			local emptyView = { { p = pe, t = tc - dt, prepared = {} } }
			expect.truthy(not BotBrain.pathsCovered(path, flight, cell, emptyView, 1, side, prepared))
		end
	)

	local SIM_ROW =
		"sim: every attack commits, no knife-edge blocks, aimCommit 0 = no commits, replay matches"
	local function simRow(seed: number)
		return function()
			local rec = MatchRecord.record({
				fps = 60,
				teamSize = 6,
				seed = seed,
				difficulty = 1,
				aimCommit = 0.15,
				tune = { ["Bot.HumanLimits"] = 1 }, -- T-116: the > 20 commits were counted with the old limits
			}, 28) -- T-153: 28 rallies (was 24: lower light passes left exactly 20 commits in 24 on 1e0ee25f)
			expect.equal(rec.err, nil)
			local st = rec.sim.stats
			expect.truthy((st.aimCommits or 0) > 20, `commits {st.aimCommits}`)
			expect.equal(st.aimUncommitted, nil, "every non-serve spike was committed")
			expect.equal(st.aimCommitted, st.aimCommits)
			-- A-050: committed paths that touch a block go well inside it, not by a graze (the window check; without
			-- it 77 % of touched boxes were within 0.03 studs).
			local touched, graze = 0, 0
			for _, line in rec.lines do
				local e = MatchLog.decode(line)
				if e.ev == "attack" and type(e.real) == "number" and e.real <= 0 then
					touched += 1
					if e.real > -0.03 then
						graze += 1
					end
				end
			end
			expect.truthy(graze <= 1, `{graze} of {touched} touched boxes within 0.03 studs`)
			local r = MatchRecord.replay(rec.lines)
			expect.truthy(r.ok, `replay {r.reason} at {r.line}`)
			local off =
				MatchRecord.record({ fps = 60, teamSize = 6, seed = seed, difficulty = 1, aimCommit = 0 }, 4)
			expect.equal(off.sim.stats.aimCommits, nil)
		end
	end
	test(SIM_ROW, simRow(8500), { slow = true })
	-- T-244 batch report, slice 6: on bfbf7249 (Dec 8) seed 8500 commits 19 in 28 rallies (bar > 20), so the row above keeps
	-- its HitPre244 pin. Scan 8500-8509 x 28 rallies: commits 19 / 27 / 28 / 23 / 20 / 20 / 22 / 23 / 21 / 25, every one
	-- committed, 0 grazes on every seed. The twin plays 8502 (28 commits, 23 touched boxes, 0 within 0.03). Mutant (by
	-- hand): the BotDriver commit skipped (aimCommitDue always false) fails it ("commits nil").
	test(`{SIM_ROW} (live box)`, simRow(8502), { slow = true })
end
