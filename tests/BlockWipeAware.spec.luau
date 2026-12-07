--!strict
-- A-164 step 3 (Q-119, Bot.BlockWipeAware): a block timing whose box leaves the read crossing in its top
-- Spike.WipeBandHeight band (a wipe: off the hands, out 97 % at Bot.TakeoffJumpRead 1) takes the clean take-off instead.
--   * the apex-wipe scene: a real spike (TouchMath.buildSpikeTo) and its block plan (BotBrain.blockPlan); a blocker that
--     reaches its spot after the plan's charge start but with time to charge: flag 0 = the uncharged box peaking on the
--     crossing, and TouchMath.buildBlock on that box at the ball's box entry is a wipe; flag 1 = the same option kind
--     charged (from its arrival, after now), the crossing clean (BotBrain.blockClean), and the same buildBlock reflects
--     back to the hitter's court. Its lane value is not lower (a better block, not a handicap: PERFECT BOTS).
--   * the take-off read (BotBrain.retimeBlock) on the same plan: a task already peaking on the crossing uncharged sits
--     inside Bot.ThreatRetimeMin, so flag 0 keeps it (nil); flag 1 re-times it clean, charged from now / the held charge.
--   * BotBrain.wipeAwareJump: clean, ball centre above the box bottom, charge start >= from, take-off >= jMin, box centre
--     nearest the crossing over the 21 charges; with too little time to peak it rises through the crossing; nil when
--     the crossing is above any clean box (the pin crossing at 18.2: A-171 (a) drops the block at flag 1).
--   * flag 0 (the default) changes nothing: bestBlockOption / retimeBlock give the pre-A-164 numbers (the sim's
--     `--same` check is the match-level proof).
--   * mutation: BotBrain._wipeAwareOffForTests (wipeAwareJump finds nothing): no clean timing, so (A-171 (a)) no option.

local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local Trajectory = require("../src/shared/Trajectory")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local HITTER_SIDE = 1 -- the hitter on +X, the blocker on -X
local SIDE = -HITTER_SIDE
local T0 = 10 -- the spike's contact time

-- the scene's spike: contact `y` high, 3 studs off the net, to a deep target, full power
local function spike(y: number): Trajectory.Trajectory
	local traj = TouchMath.buildSpikeTo(Vector3.new(3, y, 0), Vector3.new(-25, 0, 0), 1, HITTER_SIDE, T0)
	assert(traj, "the scene's spike builds")
	return traj
end

local function apex(c: number): number
	return BotBrain.apexTime(BotBrain.launchVy(c, false))
end

-- the blocker's root part CFrame `tau` s into a standing block jump at `charge` from the plan's spot, facing the net
local function rootAt(bp: BotBrain.BlockPlan, charge: number, tau: number): CFrame
	local top = BotBrain.blockTopAt(charge, tau)
	assert(top, "the box is in the air")
	local y = top - Tune.get("Block.BoxUp") - Tune.get("Block.Height") / 2
	local p = Vector3.new(bp.spot.X, y, bp.spot.Z)
	return CFrame.lookAt(p, p + BotBrain.netFacing(SIDE))
end

-- the block on `traj` by a box from a take-off at `jumpAt` with `charge`: buildBlock at the ball's entry into the box's
-- front face (the box's net-side X). Returns (wipe, outgoing velocity).
local function resolve(
	traj: Trajectory.Trajectory,
	bp: BotBrain.BlockPlan,
	jumpAt: number,
	charge: number
): (boolean, Vector3)
	-- the box front (the net side): centre = spot + facing x BoxForward, + facing x Depth / 2; the ball touches it a
	-- radius before its centre gets there
	local fx = BotBrain.netFacing(SIDE).X
	local front = bp.spot.X + fx * (Tune.get("Block.BoxForward") + Tune.get("Block.Depth") / 2)
	local tIn = Trajectory.planeCrossTime(traj, "X", front + fx * Config.Ball.Diameter / 2)
	assert(tIn, "the spike reaches the box")
	local root = rootAt(bp, charge, tIn - jumpAt)
	local out, wipe = TouchMath.buildBlock(traj, tIn, root, 1, 1, "Spike")
	return wipe, Trajectory.velocityAt(out, tIn)
end

-- the scene: the spike, its plan, and an arrival after the plan's charge start with time to charge before the
-- uncharged peak's take-off
local function scene(): (Trajectory.Trajectory, BotBrain.BlockPlan, number, number)
	local traj = spike(15.2)
	local bp = BotBrain.blockPlan(traj, SIDE)
	assert(bp, "a plan")
	local peakAt = bp.crossAt - apex(0)
	local now = peakAt - 0.35
	local arrive = peakAt - 0.25
	assert(
		arrive > bp.jumpAt - bp.charge * Tune.get("Jump.ChargeTime"),
		"too late for the plan's charge start"
	)
	return traj, bp, now, arrive
end

local DT = 1 / 60

local function optionOrNil(flag: number): BotBrain.BlockOption?
	local _, bp, now, arrive = scene()
	local lanes: { BotBrain.BlockLane } = { { z = bp.cross.Z, y = bp.cross.Y, t = bp.crossAt, p = 1 } }
	local o: BotBrain.BlockOption? = nil
	Tune.withOverrides({ ["Bot.BlockWipeAware"] = flag }, function()
		o = BotBrain.bestBlockOption(lanes, nil, bp.spot, arrive, bp, now, DT, nil, false)
	end)
	return o
end

local function option(flag: number): BotBrain.BlockOption
	local o = optionOrNil(flag)
	assert(o, "an option")
	return o
end

return function(test)
	test("A-164 step 3: the scene is an apex wipe at flag 0", function()
		local traj, bp = scene()
		local band = Config.Spike.WipeBandHeight
		local r = Config.Ball.Diameter / 2
		-- the crossing sits in the uncharged box's band at its peak, and a charged box can hold it clean
		local top0 = BotBrain.blockTop(0)
		expect.truthy(
			bp.cross.Y + r > top0 - band and bp.cross.Y <= top0 + r,
			`crossing {bp.cross.Y} in the band of {top0}`
		)
		expect.truthy(bp.cross.Y + r + band <= BotBrain.blockTop(1), "a full box clears it")
		local o = option(0)
		expect.equal(o.kind, "peak", "flag 0: the uncharged peak")
		expect.equal(o.charge, 0, "uncharged")
		expect.near(o.jumpAt + apex(0), bp.crossAt, 1e-9, "peaks on the crossing")
		expect.equal(BotBrain.blockClean(bp, o.jumpAt, o.charge), false, "not clean")
		local wipe = resolve(traj, bp, o.jumpAt, o.charge)
		expect.equal(wipe, true, "the box wipes the spike")
	end)

	test("A-164 step 3: flag 1 charges the same option clean and the block reflects", function()
		local traj, bp, now, arrive = scene()
		local ct = Tune.get("Jump.ChargeTime")
		local o0 = option(0)
		local o = option(1)
		expect.equal(o.kind, "peak", "the same option kind")
		expect.truthy(o.charge > 0, `charged ({o.charge})`)
		expect.truthy(
			o.jumpAt - o.charge * ct >= math.max(arrive, now + DT) - 1e-9,
			"charged from its arrival"
		)
		expect.truthy(o.jumpAt < bp.crossAt, "in the air before the crossing")
		expect.equal(BotBrain.blockClean(bp, o.jumpAt, o.charge), true, "clean")
		expect.truthy(o.value >= o0.value - 1e-9, `lane value not lower ({o.value} vs {o0.value})`)
		local wipe, v = resolve(traj, bp, o.jumpAt, o.charge)
		expect.equal(wipe, false, "no wipe")
		expect.truthy(v.X * HITTER_SIDE > 0, `reflected back to the hitter's court (vx {v.X})`)
	end)

	test(
		"A-164 step 3 mutation: _wipeAwareOffForTests finds no clean box (A-171 (a): the option is dropped)",
		function()
			local prev = BotBrain._wipeAwareOffForTests
			BotBrain._wipeAwareOffForTests = true
			local ok, got = pcall(optionOrNil, 1)
			BotBrain._wipeAwareOffForTests = prev
			assert(ok, got)
			-- before A-171 (a) the wiping uncharged peak stood; now a box with no clean timing is no block
			expect.equal(got, nil, "no clean timing: no option")
		end
	)

	test("A-164 step 3: retimeBlock on the take-off read lifts an apex wipe only at flag 1", function()
		local _, bp, now = scene()
		local ct = Tune.get("Jump.ChargeTime")
		local task: BotBrain.Task = {
			kind = "block",
			goal = bp.spot,
			goalAt = now,
			facing = BotBrain.netFacing(SIDE),
			jumpAt = bp.crossAt - apex(0),
			jumpCharge = 0,
		} :: any
		local j0, c0
		Tune.withOverrides({ ["Bot.BlockWipeAware"] = 0 }, function()
			j0, c0 = BotBrain.retimeBlock(task, bp, now, nil)
		end)
		expect.equal(j0, nil, "flag 0: inside ThreatRetimeMin, kept")
		expect.equal(c0, nil, "flag 0: kept")
		local j1, c1
		Tune.withOverrides({ ["Bot.BlockWipeAware"] = 1 }, function()
			j1, c1 = BotBrain.retimeBlock(task, bp, now, nil)
		end)
		assert(j1 and c1, "flag 1: re-timed")
		expect.truthy(c1 > 0 and j1 - c1 * ct >= now - 1e-9, "charged from now")
		expect.equal(BotBrain.blockClean(bp, j1, c1), true, "clean")
		-- already charging: the held charge counts (charge start = chargeFrom, take-off >= now)
		local held = now - 0.2
		local j2, c2
		Tune.withOverrides({ ["Bot.BlockWipeAware"] = 1 }, function()
			j2, c2 = BotBrain.retimeBlock(task, bp, now, held)
		end)
		assert(j2 and c2, "re-timed while charging")
		expect.truthy(j2 >= now and j2 - held >= c2 * ct - 1e-9, "charged by the take-off")
		expect.equal(BotBrain.blockClean(bp, j2, c2), true, "clean")
		-- a clean task is left alone at flag 1 too
		local cleanTask = table.clone(task :: any) :: BotBrain.Task
		cleanTask.jumpAt, cleanTask.jumpCharge = j1, c1
		local j3
		Tune.withOverrides({ ["Bot.BlockWipeAware"] = 1 }, function()
			j3 = BotBrain.retimeBlock(cleanTask, bp, now, nil)
		end)
		if math.abs(j1 + apex(c1) - bp.crossAt) <= Tune.get("Bot.ThreatRetimeMin") then
			expect.equal(j3, nil, "a clean peak inside the margin is kept")
		end
	end)

	test(
		"A-164 step 3: wipeAwareJump picks the centred clean box, rises when short of time, nil when out of reach",
		function()
			local _, bp = scene()
			local ct = Tune.get("Jump.ChargeTime")
			local half = Tune.get("Block.Height") / 2
			-- plenty of time: the box peaking with its centre nearest the crossing, of the 21 charges
			local j, c = BotBrain.wipeAwareJump(bp, bp.crossAt - 5, bp.crossAt - 5)
			assert(j, "found")
			expect.near(j + apex(c), bp.crossAt, 1e-9, "peaks on the crossing")
			local d = math.abs(BotBrain.blockTop(c) - half - bp.cross.Y)
			for i = 0, 20 do
				local top = BotBrain.blockTop(i / 20)
				if bp.cross.Y + Config.Ball.Diameter / 2 + Config.Spike.WipeBandHeight <= top then
					expect.truthy(
						d <= math.abs(top - half - bp.cross.Y) + 1e-9,
						`charge {i / 20} is no nearer`
					)
				end
			end
			-- short of time: the earliest take-off for its charge, still in the air and clean (the box rises through it)
			-- T-235: 0.65 (was 0.55): the whole-jump float rises slower, the first clean box is found at a 0.6 s lead
			local from = bp.crossAt - 0.65
			local j2, c2 = BotBrain.wipeAwareJump(bp, from, from)
			assert(j2, "found while short of time")
			expect.truthy(j2 - c2 * ct >= from - 1e-9, "charge starts at or after from")
			expect.equal(BotBrain.blockClean(bp, j2, c2), true, "clean")
			-- jMin bounds the take-off
			local j3 = BotBrain.wipeAwareJump(bp, bp.crossAt - 5, bp.crossAt - 0.3)
			if j3 then
				expect.truthy(j3 >= bp.crossAt - 0.3 - 1e-9, "take-off after jMin")
			end
			-- the pin's crossing (18.2) is above any clean box: nil, and flag 1 drops the block (A-171 (a): retimeBlock's
			-- third value; before A-171 the old timing stood)
			local high = table.clone(bp)
			high.cross = Vector3.new(0, 18.22, bp.cross.Z)
			local jh = BotBrain.wipeAwareJump(high, high.crossAt - 5, high.crossAt - 5)
			expect.equal(jh, nil, "out of reach")
			local task: BotBrain.Task = {
				kind = "block",
				goal = high.spot,
				goalAt = high.crossAt - 2,
				facing = BotBrain.netFacing(SIDE),
				jumpAt = high.crossAt - apex(1),
				jumpCharge = 1,
			} :: any
			local jk, ck, dropk
			Tune.withOverrides({ ["Bot.BlockWipeAware"] = 1 }, function()
				jk, ck, dropk = BotBrain.retimeBlock(task, high, high.crossAt - 2, nil)
			end)
			expect.equal(jk, nil, "no re-time")
			expect.equal(ck, nil, "no charge")
			expect.equal(dropk, true, "A-171 (a): nothing tops it: the block is dropped")
		end
	)
end
