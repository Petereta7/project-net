--!strict
-- A-171 (a) (Q-123 consumer 1, Bot.BlockWipeAware): the block check reads the window's highest crossing too. With
-- DirectionRead the read window spans the open lanes, the plan's box is sized for the middle crossing, and a higher lane
-- goes over the top of (or into the wipe band of) a part-charged box: a block-out. Now:
--   * BotBrain.blockPlanWindow carries `hi` / `hiAt` = the highest crossing inside the box's Z span (never below the
--     middle crossing; a one-spike plan: hi = cross). Lanes outside the span don't count.
--   * blockClean is false for a box that holds the middle crossing clean but leaves the high lane in its band / over
--     it; the box that wipeAwareJump picks tops both, and TouchMath.buildBlock reflects both lanes back.
--   * nothing tops the high lane in the time left: bestBlockOption gives no option (the no-block fall-back) and
--     retimeBlock's third value is true (BotDriver.takeoffBlock drops the block); flag 0 keeps both as before.
--   * mutation: BotBrain._topHiOffForTests (the middle crossing only, A-164 step 3) puts the part-charged box back to
--     clean and the late scene back to a block.

local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local Trajectory = require("../src/shared/Trajectory")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local HITTER_SIDE = 1 -- the hitter on +X, the blocker on -X
local SIDE = -HITTER_SIDE
local T0 = 10
local DT = 1 / 60
local R = Config.Ball.Diameter / 2

local function spikeTo(contact: Vector3, target: Vector3): Trajectory.Trajectory
	local traj = TouchMath.buildSpikeTo(contact, target, 1, HITTER_SIDE, T0)
	assert(traj, "the scene's spike builds")
	return traj
end

-- the open-lane window: from one contact, a deep lane (crosses high) and a short lane (crosses low)
local CONTACT = Vector3.new(3, 15.2, 0)
local function lanes(): (Trajectory.Trajectory, Trajectory.Trajectory)
	return spikeTo(CONTACT, Vector3.new(-25, 0, 0)), spikeTo(CONTACT, Vector3.new(-12, 0, 0))
end

local function crossing(traj: Trajectory.Trajectory): (number, Vector3)
	local t = Trajectory.planeCrossTime(traj, "X", 0)
	assert(t, "crosses the net")
	return t, Trajectory.positionAt(traj, t)
end

local function apex(c: number): number
	return BotBrain.apexTime(BotBrain.launchVy(c, false))
end

local function withTopHiOff<T>(fn: () -> T): T
	local prev = BotBrain._topHiOffForTests
	BotBrain._topHiOffForTests = true
	local ok, got = pcall(fn)
	BotBrain._topHiOffForTests = prev
	assert(ok, got)
	return got
end

-- the lowest charge whose peaking box top clears `y` clean (whole ball under the wipe band)
local function chargeFor(y: number): number
	local lo, hi = 0, 1
	for _ = 1, 40 do
		local m = (lo + hi) / 2
		if BotBrain.blockTop(m) < y + R + Config.Spike.WipeBandHeight then
			lo = m
		else
			hi = m
		end
	end
	return hi
end

-- the block on `traj` by a box from a take-off at `jumpAt` with `charge` at the plan's spot: buildBlock at the ball's
-- entry into the box front. Returns (wipe, outgoing velocity, the ball's height over the box top at the entry).
local function resolve(
	traj: Trajectory.Trajectory,
	bp: BotBrain.BlockPlan,
	jumpAt: number,
	charge: number
): (boolean, Vector3, number)
	local fx = BotBrain.netFacing(SIDE).X
	local front = bp.spot.X + fx * (Tune.get("Block.BoxForward") + Tune.get("Block.Depth") / 2)
	local tIn = Trajectory.planeCrossTime(traj, "X", front + fx * R)
	assert(tIn, "the spike reaches the box")
	local top = BotBrain.blockTopAt(charge, tIn - jumpAt)
	assert(top, "the box is in the air")
	local y = top - Tune.get("Block.BoxUp") - Tune.get("Block.Height") / 2
	local p = Vector3.new(bp.spot.X, y, bp.spot.Z)
	local root = CFrame.lookAt(p, p + BotBrain.netFacing(SIDE))
	local out, wipe = TouchMath.buildBlock(traj, tIn, root, 1, 1, "Spike")
	return wipe, Trajectory.velocityAt(out, tIn), Trajectory.positionAt(traj, tIn).Y - top
end

local function plan(): (BotBrain.BlockPlan, Trajectory.Trajectory, Trajectory.Trajectory)
	local deep, short = lanes()
	local bp = BotBrain.blockPlanWindow({ deep, short }, SIDE)
	assert(bp, "a plan")
	return bp, deep, short
end

-- a box peaking on the middle crossing, charged halfway between "clean on the middle" and "clean on the high lane"
local function partBox(bp: BotBrain.BlockPlan): (number, number)
	local hi = bp.hi :: Vector3
	local c = (chargeFor(bp.cross.Y) + chargeFor(hi.Y)) / 2
	return bp.crossAt - apex(c), c
end

return function(test)
	test("A-171 (a): the window plan carries its highest crossing in the box span", function()
		local bp, deep, short = plan()
		local tD, cD = crossing(deep)
		local _, cS = crossing(short)
		expect.truthy(cD.Y > cS.Y + 1, `the deep lane crosses higher ({cD.Y} vs {cS.Y})`)
		local hi, hiAt = bp.hi, bp.hiAt
		assert(hi and hiAt, "hi set")
		expect.near(hi.Y, cD.Y, 1e-9, "hi = the deep lane's crossing")
		expect.near(hiAt, tD, 1e-9, "at its time")
		expect.near(bp.cross.Y, (cD.Y + cS.Y) / 2, 1e-5, "cross = the middle (unchanged; Vector3 is float32)")
		-- one spike: hi = cross
		local one = BotBrain.blockPlan(deep, SIDE)
		assert(one and one.hi, "one-spike plan")
		expect.near(one.hi.Y, one.cross.Y, 1e-9, "one spike: hi = cross")
		expect.near(one.hiAt :: number, one.crossAt, 1e-9, "one spike: hiAt = crossAt")
		-- a lane outside the box's Z span doesn't count: two lanes 2 x span apart, the high one far off the middle
		local far = spikeTo(Vector3.new(3, 17, 9), Vector3.new(-25, 0, 9))
		local wide = BotBrain.blockPlanWindow({ short, far }, SIDE)
		assert(wide and wide.hi, "wide plan")
		local _, cF = crossing(far)
		expect.truthy(
			math.abs(cF.Z - wide.cross.Z) > BotBrain.blockHalfSpan(),
			"the far lane is outside the span"
		)
		expect.truthy(wide.hi.Y < cF.Y - 1e-6, "the far lane is not the hi")
		expect.truthy(wide.hi.Y >= wide.cross.Y - 1e-9, "never below the middle")
	end)

	test(
		"A-171 (a): a box clean on the middle crossing but under the high lane is not clean; the pick tops both",
		function()
			local bp, deep, short = plan()
			local j, c = partBox(bp)
			local band = Config.Spike.WipeBandHeight
			expect.equal(BotBrain.blockClean(bp, j, c), false, "not clean: the high lane is in its band")
			expect.equal(
				withTopHiOff(function()
					return BotBrain.blockClean(bp, j, c)
				end),
				true,
				"the middle-only check (A-164 step 3) calls it clean"
			)
			-- the deep lane really meets that box in its wipe band or over its top
			local _, _, over = resolve(deep, bp, j, c)
			expect.truthy(over > -R - band + 1e-6, `deep lane: ball top in the band or over ({over})`)
			-- the take-off read re-times it to a box that tops both, and both lanes reflect back
			local now = bp.crossAt - 2
			local task: BotBrain.Task = {
				kind = "block",
				goal = bp.spot,
				goalAt = now,
				facing = BotBrain.netFacing(SIDE),
				jumpAt = j,
				jumpCharge = c,
			} :: any
			local j1, c1, drop
			Tune.withOverrides({ ["Bot.BlockWipeAware"] = 1 }, function()
				j1, c1, drop = BotBrain.retimeBlock(task, bp, now, nil)
			end)
			expect.equal(drop, false, "a box that tops it fits")
			assert(j1 and c1, "re-timed")
			expect.truthy(c1 > c, `more charge ({c1} > {c})`)
			expect.equal(BotBrain.blockClean(bp, j1, c1), true, "clean on both")
			for name, traj in { deep = deep, short = short } do
				local wipe, v = resolve(traj, bp, j1, c1)
				expect.equal(wipe, false, `{name}: no wipe`)
				expect.truthy(v.X * HITTER_SIDE > 0, `{name}: reflected back (vx {v.X})`)
			end
			-- flag 0: the take-off read leaves the part-charged box (its peak is on the crossing)
			local j0, _, drop0
			Tune.withOverrides({ ["Bot.BlockWipeAware"] = 0 }, function()
				j0, _, drop0 = BotBrain.retimeBlock(task, bp, now, nil)
			end)
			expect.equal(j0, nil, "flag 0: kept")
			expect.equal(drop0, false, "flag 0: never dropped")
		end
	)

	test(
		"A-171 (a): nothing tops the high lane in the time left -> no block; flag 0 and the mutation keep one",
		function()
			local bp = plan()
			-- the latest start (scanned back from the crossing) where a box clean on the middle crossing still fits but
			-- none tops the high lane
			local from: number? = nil
			local t = bp.crossAt - DT
			while t > bp.crossAt - 1.5 do
				local mid = withTopHiOff(function()
					return (BotBrain.wipeAwareJump(bp, t, t))
				end)
				if mid and BotBrain.wipeAwareJump(bp, t, t) == nil then
					from = t
					break
				end
				t -= 0.005
			end
			assert(from, "a start where only the middle crossing can be held clean")
			local spot, lanes1 =
				bp.spot, {
					{ z = bp.cross.Z, y = bp.cross.Y, t = bp.crossAt, p = 1 },
				} :: { BotBrain.BlockLane }
			local function opt(flag: number): BotBrain.BlockOption?
				local o: BotBrain.BlockOption? = nil
				Tune.withOverrides({ ["Bot.BlockWipeAware"] = flag }, function()
					o = BotBrain.bestBlockOption(
						lanes1,
						nil,
						spot,
						from :: number,
						bp,
						(from :: number) - DT,
						DT,
						nil,
						false
					)
				end)
				return o
			end
			expect.equal(opt(1), nil, "flag 1: no option (the no-block fall-back)")
			expect.truthy(opt(0) ~= nil, "flag 0: a block as before")
			local mo = withTopHiOff(function()
				return opt(1)
			end)
			expect.truthy(mo ~= nil, "mutation (middle only): a block again")
			-- the take-off read: an uncharged task late on the same plan is dropped at flag 1, kept at flag 0
			local task: BotBrain.Task = {
				kind = "block",
				goal = bp.spot,
				goalAt = from,
				facing = BotBrain.netFacing(SIDE),
				jumpAt = from,
				jumpCharge = 0,
			} :: any
			local drop1, drop0
			Tune.withOverrides({ ["Bot.BlockWipeAware"] = 1 }, function()
				_, _, drop1 = BotBrain.retimeBlock(task, bp, from :: number, nil)
			end)
			Tune.withOverrides({ ["Bot.BlockWipeAware"] = 0 }, function()
				_, _, drop0 = BotBrain.retimeBlock(task, bp, from :: number, nil)
			end)
			expect.equal(drop1, true, "flag 1: dropped")
			expect.equal(drop0, false, "flag 0: kept")
		end
	)
end
