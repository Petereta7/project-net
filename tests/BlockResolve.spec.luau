--!strict
-- T-089 / A-049: BlockResolve.resolve, the server-resolved block on the hitter's rewound spike path.
-- Geometry (real Config): a blocker on side B mid-jump at root (1, ROOT_Y, z) facing -X (toward the net). ROOT_Y is
-- derived so the box top sits at 12.7 (above the 10.4 net) whatever Block.BoxUp / Height are (T-127: BoxUp 0.2, Height
-- 6.8 -> ROOT_Y 9.1, box centre (0.4, 9.3, z), size 5.8 x 6.8 x 1.2). Box centre = root + up BoxUp + facing 0.6, so its
-- net-side face is at X = -0.2; with the ball radius 0.75 the ball centre enters at X = -0.95. The spike flies straight
-- at +60 studs/s in X at y 11.5 (gravity ~0, above the net, 1.2 under the top: below the 1-stud wipe band), from
-- X = -3.35, so it enters the box exactly 0.04 s after contact.
local BlockResolve = require("../src/shared/BlockResolve")
local BallSim = require("../src/shared/BallSim")
local Config = require("../src/shared/Config")
local Rules = require("../src/shared/Rules")
local Stamina = require("../src/shared/Stamina")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local T0 = 500
local STEP = Config.Net.HitSweepTime
local SPEED = 60
local ENTRY_X = -0.2 - Config.Ball.Diameter / 2
local LEAD = 0.04 -- s from contact to the box entry
local START_X = ENTRY_X - SPEED * LEAD
local T1 = T0 + 0.066 -- the server's now on acceptance (bot rewind)
local BOX_TOP_Y = 12.7
local ROOT_Y = BOX_TOP_Y - Config.Block.BoxUp - Config.Block.Height / 2
local MAX_REWIND = Config.Net.MaxRewind

local function spike(z: number?): Trajectory.Trajectory
	return Trajectory.new(Vector3.new(START_X, 11.5, z or 0), Vector3.new(SPEED, 0, 0), T0, nil, 1e-3, 0)
end

local function rootB(z: number?): CFrame
	local p = Vector3.new(1, ROOT_Y, z or 0)
	return CFrame.lookAt(p, p - Vector3.xAxis)
end

type Opts = {
	id: number?,
	z: number?,
	held: boolean?,
	landAt: number?, -- airborne until this game time (nil = the whole window)
	mult: number?,
	rootAt: ((t: number) -> CFrame?)?,
	leanAt: ((t: number) -> number)?,
}

local function blocker(o: Opts): BlockResolve.Blocker
	local root = rootB(o.z)
	return {
		id = o.id or 7,
		rootAt = o.rootAt or function(_t: number): CFrame?
			return root
		end,
		heldAt = function(_t: number): boolean
			return o.held ~= false
		end,
		airborneAt = function(t: number): boolean
			return o.landAt == nil or t < (o.landAt :: number)
		end,
		hitboxMult = function(_t: number): number
			return o.mult or 1
		end,
		leanAt = o.leanAt,
	}
end

return function(test)
	test("held, airborne box crossed at +0.04 s with t1 = +0.066 -> block at the entry", function()
		local hit = BlockResolve.resolve(spike(), T0, T1, { blocker({ id = 7 }) }, STEP)
		expect.truthy(hit, "blocked")
		local h = hit :: BlockResolve.Hit
		expect.equal(h.id, 7, "blocker id")
		expect.near(h.t, T0 + LEAD, 1e-4, "entry time = contact + 0.04")
		expect.truthy(h.fraction >= 0 and h.fraction <= 1, "fraction in [0, 1]")
	end)

	test("not held -> nil", function()
		expect.equal(
			BlockResolve.resolve(spike(), T0, T1, { blocker({ held = false }) }, STEP),
			nil,
			"no block"
		)
	end)

	test("landed before the entry -> nil", function()
		local b = blocker({ landAt = T0 + 0.03 })
		expect.equal(BlockResolve.resolve(spike(), T0, T1, { b }, STEP), nil, "not airborne at the entry")
		-- still airborne at the entry -> blocked
		local b2 = blocker({ landAt = T0 + 0.05 })
		expect.truthy(BlockResolve.resolve(spike(), T0, T1, { b2 }, STEP), "airborne at the entry")
	end)

	test("window ends before the entry -> nil (the future part stays client-requested)", function()
		expect.equal(BlockResolve.resolve(spike(), T0, T0 + 0.03, { blocker({}) }, STEP), nil, "too early")
	end)

	test("ball moving away (outgoing) -> nil", function()
		-- From the blocker's own court through the box toward the net (-X): not incoming for side B.
		local away = Trajectory.new(Vector3.new(3, 11.5, 0), Vector3.new(-SPEED, 0, 0), T0, nil, 1e-3, 0)
		expect.equal(BlockResolve.resolve(away, T0, T1, { blocker({}) }, STEP), nil, "outgoing")
	end)

	test("two blockers -> the earlier one", function()
		-- Blocker 2 stands 1.5 studs deeper (box face at X = 1.3): the ball reaches it later.
		local deep = CFrame.lookAt(Vector3.new(2.5, ROOT_Y, 0), Vector3.new(1.5, ROOT_Y, 0))
		local b2 = blocker({
			id = 2,
			rootAt = function(_t: number): CFrame?
				return deep
			end,
		})
		local b9 = blocker({ id = 9 })
		local hit = BlockResolve.resolve(spike(), T0, T0 + 0.2, { b2, b9 }, STEP) :: BlockResolve.Hit
		expect.equal(hit.id, 9, "the nearer box wins")
		expect.near(hit.t, T0 + LEAD, 1e-4, "its entry")
	end)

	test("equal times -> the lower |id|", function()
		local hit = BlockResolve.resolve(
			spike(),
			T0,
			T1,
			{ blocker({ id = -5, z = 1 }), blocker({ id = 3, z = -1 }) },
			STEP
		) :: BlockResolve.Hit
		expect.equal(hit.id, 3, "|3| < |-5|")
		local hit2 = BlockResolve.resolve(
			spike(),
			T0,
			T1,
			{ blocker({ id = 3, z = -1 }), blocker({ id = -2, z = 1 }) },
			STEP
		) :: BlockResolve.Hit
		expect.equal(hit2.id, -2, "|-2| < |3|, order of the list does not matter")
	end)

	test("Zone x 1.15 widens the hit", function()
		-- The ball passes 0.2 stud beside the box's side face (half width Block.Width / 2 + radius 0.75); x1.15 widens
		-- the half width by 0.15 x Width / 2 (T-127: 0.435) > 0.2.
		local z = Config.Block.Width / 2 + Config.Ball.Diameter / 2 + 0.2
		local path = spike(z)
		expect.equal(BlockResolve.resolve(path, T0, T1, { blocker({ mult = 1 }) }, STEP), nil, "x1 misses")
		expect.truthy(BlockResolve.resolve(path, T0, T1, { blocker({ mult = 1.15 }) }, STEP), "x1.15 hits")
	end)

	test("a teleport frame in the history -> world segment (R-051), no false hit", function()
		-- The ball passes 6 studs to the side (a world miss). The root sits 30 studs away until +0.02 s, then at
		-- z = 0: taken as body motion, that jump would drag the relative segment across the box.
		local far, near = rootB(-30), rootB(0)
		local b = blocker({
			rootAt = function(t: number): CFrame?
				return if t < T0 + 0.02 then far else near
			end,
		})
		expect.equal(BlockResolve.resolve(spike(6), T0, T1, { b }, STEP), nil, "no fake hit")
	end)

	test("no root in the history at a step -> that step is skipped", function()
		local b = blocker({
			rootAt = function(_t: number): CFrame?
				return nil
			end,
		})
		expect.equal(BlockResolve.resolve(spike(), T0, T1, { b }, STEP), nil, "no history")
	end)

	test("t1 <= t0 -> nil; no blockers -> nil", function()
		expect.equal(BlockResolve.resolve(spike(), T0, T0, { blocker({}) }, STEP), nil, "empty window")
		expect.equal(
			BlockResolve.resolve(spike(), T0, T0 - 0.1, { blocker({}) }, STEP),
			nil,
			"reversed window"
		)
		expect.equal(BlockResolve.resolve(spike(), T0, T1, {}, STEP), nil, "nobody")
	end)

	test("the step size does not move the entry (1/240 vs 1/60 vs one step)", function()
		for _, step in { 1 / 240, 1 / 60, 1 } do
			local hit = BlockResolve.resolve(spike(), T0, T1, { blocker({}) }, step) :: BlockResolve.Hit
			expect.near(hit.t, T0 + LEAD, 1e-4, `step {step}`)
		end
	end)

	-- TouchService level: TouchService itself can't load under Lune (instance-path requires), so these rows drive the
	-- code it calls (BlockResolve.apply / windowEnd / lateRequestBlocked) with the same hooks it passes
	-- (PlayerStateService SpendForTouch / AddTouch / GetZoneMultipliers) and the Rules BallService.Changed feeds.
	test(
		"accepted spike + rewound held blocker -> one Block, stamina spent, Rules count one block touch",
		function()
			local blockerId, hitterId = -12, -3
			local stamina = Stamina.new(T0 - 10)
			local spends, touches = {}, 0
			local applied = BlockResolve.apply(
				spike(),
				"Spike",
				T0,
				T1,
				{ blocker({ id = blockerId }) },
				STEP,
				{
					zone = function(_id: number, _t: number)
						return nil
					end,
					spend = function(id: number, cost: number, t: number): number
						table.insert(spends, { id = id, cost = cost, t = t })
						return Stamina.spendForTouch(stamina, cost, t)
					end,
					addTouch = function(_id: number)
						touches += 1
					end,
				}
			)
			expect.truthy(applied, "blocked")
			local a = applied :: BlockResolve.Applied
			expect.equal(a.hit.id, blockerId, "the blocker")
			expect.equal(#spends, 1, "one stamina spend")
			expect.equal(spends[1].id, blockerId, "the blocker pays")
			expect.equal(spends[1].cost, Config.Stamina.BlockCost, "BlockCost")
			expect.near(spends[1].t, T0 + LEAD, 1e-4, "spent at the entry time")
			expect.near(
				stamina.value,
				Config.Stamina.Max - Config.Stamina.BlockCost,
				1e-9,
				"stamina down by BlockCost"
			)
			expect.equal(touches, 1, "one AddTouch")
			-- The Block leaves from the entry, built like block(): the root at entry, power 1, the spike's kind.
			local expected = TouchMath.buildBlock(spike(), a.hit.t, rootB(), 1, 1, "Spike")
			expect.vecNear(a.traj.p0, expected.p0, 1e-6, "contact on the spike path at the entry")
			expect.vecNear(a.traj.v0, expected.v0, 1e-6, "block velocity")
			expect.equal(a.traj.t0, a.hit.t, "t0 = entry time")
			expect.equal(a.wipe, false, "below the wipe band: a normal block")
			expect.truthy(a.traj.v0.X < 0, "sent back into the hitter's court")
			-- Rules (BallService.Changed fires the spike, then the Block): the block is a touch that doesn't count.
			local rally = Rules.newRally("A")
			rally.possession, rally.touches, rally.lastToucher = "A", 2, -1
			expect.truthy((Rules.applyTouch(rally, hitterId, "A", "Spike", false)), "spike = A's 3rd touch")
			expect.equal(rally.touches, 3, "3 touches")
			expect.truthy((Rules.applyTouch(rally, blockerId, "B", "Block", false)), "block accepted")
			expect.equal(rally.possession, "B", "possession B")
			expect.equal(rally.touches, 0, "a block is not a team touch")
			expect.equal(rally.lastWasBlock, true, "lastWasBlock")
		end
	)

	test("Zone at the entry: hitbox x and power x apply to the resolved block", function()
		local applied = BlockResolve.apply(spike(), "Spike", T0, T1, { blocker({ mult = 1.15 }) }, STEP, {
			zone = function(_id: number, _t: number)
				return { power = 1.2, hitbox = 1.15 }
			end,
			spend = function(_id: number, _cost: number, _t: number): number
				return 1
			end,
			addTouch = function(_id: number) end,
		}) :: BlockResolve.Applied
		expect.near(applied.power, 1.2, 1e-9, "power x Zone")
		local expected = TouchMath.buildBlock(spike(), applied.hit.t, rootB(), 1.15, 1.2, "Spike")
		expect.vecNear(applied.traj.v0, expected.v0, 1e-6, "block built with the Zone mult and power")
	end)

	test("no hit -> nothing spent, no touch", function()
		local spent = false
		local applied = BlockResolve.apply(spike(), "Spike", T0, T1, { blocker({ held = false }) }, STEP, {
			zone = function(_id: number, _t: number)
				return nil
			end,
			spend = function(_id: number, _cost: number, _t: number): number
				spent = true
				return 1
			end,
			addTouch = function(_id: number)
				spent = true
			end,
		})
		expect.equal(applied, nil, "not blocked")
		expect.equal(spent, false, "no side effects")
	end)

	test(
		"a later client Block request on the server-resolved ball -> already_blocked (blocker's side only)",
		function()
			-- The resolving blocker itself.
			expect.truthy(BlockResolve.lateRequestBlocked("Block", true, -12, -12, 1, 1), "same blocker")
			-- A teammate at the net on the same side.
			expect.truthy(BlockResolve.lateRequestBlocked("Block", true, -12, -14, 1, 1), "teammate")
			-- The hitter's side may still block the blocked ball coming back (today's rule: incoming into their court).
			expect.equal(BlockResolve.lateRequestBlocked("Block", true, -12, -3, 1, -1), false, "other side")
			-- A client-requested Block (not server-resolved): the old own-block rule only, handled by the caller.
			expect.equal(
				BlockResolve.lateRequestBlocked("Block", false, -12, -14, 1, 1),
				false,
				"client block"
			)
			expect.equal(BlockResolve.lateRequestBlocked("Spike", true, -12, -14, 1, 1), false, "not a block")
			expect.equal(
				BlockResolve.lateRequestBlocked("Block", true, nil, -14, nil, 1),
				false,
				"no toucher"
			)
		end
	)

	test(
		"window end = now, clamped to the path's first net / tape / antenna event and its landing",
		function()
			local s = spike()
			expect.near(BlockResolve.windowEnd(s, T1), T1, 1e-12, "now")
			-- A real downward spike into the net (net plane X = 0, low): the window stops at the net time.
			local low = Trajectory.new(Vector3.new(-3, 4, 0), Vector3.new(60, -5, 0), T0, nil, 80, 0)
			local plan = BallSim.plan(low)
			local netT = plan.netTime or plan.tapeTime
			expect.truthy(netT ~= nil, "this path hits the net")
			expect.near(BlockResolve.windowEnd(low, T0 + 1), netT :: number, 1e-9, "clamped to the net event")
		end
	)
	-- R-080: TouchService's flow for a late Block request after the server-resolved block is gone. The credit table is
	-- driven as TouchService drives it: credit the applied blocker, clear on BallService.Changed when
	-- BlockResolve.creditsReset says a new rally started; the window reason comes from TouchMath.touchWindowReason.
	local function noHooks(): BlockResolve.Hooks
		return {
			zone = function(_id: number, _t: number)
				return nil
			end,
			spend = function(_id: number, _cost: number, _t: number): number
				return 1
			end,
			addTouch = function(_id: number) end,
		}
	end

	test(
		"R-080: late Block from the credited blocker after the landing / next touch -> already_blocked",
		function()
			local blockerId, otherId = -12, -14
			local credits: BlockResolve.Credits = {}
			local applied =
				BlockResolve.apply(spike(), "Spike", T0, T1, { blocker({ id = blockerId }) }, STEP, noHooks())
			expect.truthy(applied, "blocked")
			local a = applied :: BlockResolve.Applied
			credits[a.hit.id] = true
			-- Changed fires the spike (hitter -3) then the Block (the blocker): neither starts a rally.
			expect.equal(BlockResolve.creditsReset(-3, false), false, "spike Changed keeps the credits")
			expect.equal(
				BlockResolve.creditsReset(blockerId, false),
				false,
				"block Changed keeps the credits"
			)

			-- The block path lands; the request (lag 0.2) is rewound to just after its landing -> no_ball.
			local landTime = BallSim.plan(a.traj).landTime
			local tLate = landTime + 0.01
			local window = TouchMath.touchWindowReason(tLate, a.traj.t0, landTime, a.traj.t0) :: string
			expect.equal(window, "no_ball", "after the landing")
			expect.equal(
				BlockResolve.lateBlockReason("Block", window, credits, blockerId),
				"already_blocked",
				"credited blocker"
			)
			expect.equal(
				BlockResolve.lateBlockReason("Block", window, credits, otherId),
				"no_ball",
				"another player"
			)
			expect.equal(
				BlockResolve.lateBlockReason("Spike", window, credits, blockerId),
				"no_ball",
				"a late Spike"
			)
			expect.equal(
				BlockResolve.lateBlockReason("Dive", window, credits, blockerId),
				"no_ball",
				"a late Dive"
			)

			-- Lag 0.1 addendum: a teammate dug the block path; the blocker's request at the entry is before it -> stale.
			local dig = Trajectory.new(a.traj.p0, Vector3.new(0, 30, 0), a.traj.t0 + 0.4, nil, 80, 0)
			local stale = TouchMath.touchWindowReason(a.hit.t, dig.t0, dig.t0 + 2, dig.t0) :: string
			expect.equal(stale, "stale", "before the next touch")
			expect.equal(
				BlockResolve.lateBlockReason("Block", stale, credits, blockerId),
				"already_blocked",
				"credited blocker, stale"
			)
			expect.equal(
				BlockResolve.lateBlockReason("Block", stale, credits, otherId),
				"stale",
				"another player, stale"
			)
			-- Only no_ball / stale are rewritten.
			expect.equal(
				BlockResolve.lateBlockReason("Block", "no_character", credits, blockerId),
				"no_character",
				"other reasons kept"
			)

			-- The next serve (and the serve toss / a practice launch: no toucher) starts a new rally: credits clear.
			expect.equal(BlockResolve.creditsReset(-3, true), true, "serve")
			expect.equal(BlockResolve.creditsReset(nil, false), true, "toss / launch")
			table.clear(credits)
			expect.equal(
				BlockResolve.lateBlockReason("Block", "no_ball", credits, blockerId),
				"no_ball",
				"after the next serve"
			)
		end
	)

	-- Mutation rows (STANDBY, handbook 04): a sweep of hand-written mutants of src/shared/BlockResolve.luau against every
	-- spec that requires it (this file, ContinuousResolve, FeintBlockerTime, Hitboxes, LeanHistory, StillpointBlock,
	-- BlockReveal, Stamina): 126 mutants, 68 killed by the older rows, 47 more by the rows below, 11 equivalent (no
	-- reachable state tells them apart):
	--   * firstEntry's last sample `t1` vs `t0 + dt * n` (equal to the ulp; no case found in 2000 random windows);
	--   * blockIncoming on velocityAt(tb) vs velocityAt(entry) (a ballistic path's X velocity never changes sign);
	--   * reach()'s min(90, |LeanAngle|) (TuneList keeps LeanAngle in [0, 45]);
	--   * netExit `t < tEnd` vs `<=` (both return tEnd) and `> reach` vs `>= reach` (a float tie);
	--   * coverage's min(stream, final) vs stream (final >= stream always);
	--   * advance: re-walking a blocker that already has an entry (it starts on its own entry: fraction 0, the same t),
	--     `to > from` vs `>=` (to == from walks nothing), the `progress = from` else-branch and the walkedTo
	--     `or p.from` vs `or math.huge` (every reader, TouchService included, falls back to p.from), and counting blockers
	--     that have an entry in walkedTo (their progress is their entry time >= the best one's, so the decision is the same).

	-- A blocker that runs at the net: root X 3.2 - 20 (t - T0) (at X = 1 at T0 + 0.11, off the 1/60 grid), the ball at
	-- +5 studs/s, so the gap closes at 25 studs/s and the body-relative entry is exactly T0 + 0.11.
	local RUN_ENTRY = T0 + 0.11
	local function runner(id: number?): BlockResolve.Blocker
		return blocker({
			id = id,
			rootAt = function(t: number): CFrame?
				local p = Vector3.new(3.2 - 20 * (t - T0), ROOT_Y, 0)
				return CFrame.lookAt(p, p - Vector3.xAxis)
			end,
		})
	end
	local function slowBall(): Trajectory.Trajectory
		return Trajectory.new(Vector3.new(ENTRY_X - 0.55, 11.5, 0), Vector3.new(5, 0, 0), T0, nil, 1e-3, 0)
	end
	local function hooksAt(zone: { power: number, hitbox: number }?, seen: { number }?): BlockResolve.Hooks
		return {
			zone = function(_id: number, t: number)
				if seen then
					table.insert(seen, t)
				end
				return zone
			end,
			spend = function(_id: number, _cost: number, _t: number): number
				return 1
			end,
			addTouch = function(_id: number) end,
		}
	end

	test(
		"mutation: a moving blocker is swept body-relative step by step (entry exactly when the gap closes)",
		function()
			local hit = BlockResolve.resolve(slowBall(), T0, T0 + 0.2, { runner() }, STEP) :: BlockResolve.Hit
			expect.truthy(hit, "blocked")
			-- the world segment against the step's end box (no body motion) enters a step early; a body motion applied to
			-- both ends, or measured from the first root, moves it too
			expect.near(hit.t, RUN_ENTRY, 1e-4, "body-relative entry")
			-- and the Block is built on the root at the entry, not near it
			local a =
				BlockResolve.applyHit(slowBall(), "Spike", hit, { runner() }, hooksAt(nil)) :: BlockResolve.Applied
			expect.near(a.root.Position.X, 3.2 - 20 * (hit.t - T0), 1e-5, "root at the entry time (float32)")
		end
	)

	test("mutation: the root at the entry decides net range, not the step's end roots", function()
		-- one step [T0, T1]: in net range at both ends, 6 studs out (past MaxNetDistance 4) in between
		local near, far = rootB(), CFrame.lookAt(Vector3.new(6, ROOT_Y, 0), Vector3.new(5, ROOT_Y, 0))
		local b = blocker({
			rootAt = function(t: number): CFrame?
				return if t > T0 and t < T1 then far else near
			end,
		})
		expect.equal(BlockResolve.resolve(spike(), T0, T1, { b }, 1), nil, "out of net range at the entry")
	end)

	test("mutation: the sample grid is n = ceil(window / step) equal steps (resolve and advance)", function()
		local W = 2.5 * STEP -- n = 3
		local function recorder(): (BlockResolve.Blocker, { number })
			local times: { number } = {}
			local b = blocker({
				held = false,
				rootAt = function(t: number): CFrame?
					table.insert(times, t)
					return rootB()
				end,
			})
			return b, times
		end
		local b, times = recorder()
		-- the ball passes 20 studs to the side: no entry, so only the grid is sampled
		expect.equal(BlockResolve.resolve(spike(20), T0, T0 + W, { b }, STEP), nil, "no block")
		expect.equal(#times, 4, "4 samples (3 steps)")
		for i, t in times do
			expect.near(t, T0 + W * (i - 1) / 3, 1e-12, `resolve sample {i}`)
		end
		local b2, times2 = recorder()
		local p = BlockResolve.newPending(spike(20), "Spike", T0, T0, 1, MAX_REWIND, STEP)
		BlockResolve.advance(p, { b2 }, function(_id: number): (number, number?)
			return T0 + W, nil
		end, STEP)
		expect.equal(#times2, 4, "advance: 4 samples")
		for i, t in times2 do
			expect.near(t, T0 + W * (i - 1) / 3, 1e-12, `advance sample {i}`)
		end
	end)

	test("mutation: the hit's fraction is the entry's place along its step", function()
		local hit = BlockResolve.resolve(spike(), T0, T1, { blocker({}) }, 1) :: BlockResolve.Hit
		expect.near(hit.fraction, LEAD / (T1 - T0), 1e-4, "one step [T0, T1]: fraction = 0.04 / 0.066")
	end)

	test(
		"mutation: an empty window or a non-positive step resolves nothing, even with the ball in the box",
		function()
			-- the ball sits in the box at T0 (centre X 0.4, inside the -0.95 entry plane)
			local inBox =
				Trajectory.new(Vector3.new(0.4, 11.5, 0), Vector3.new(SPEED, 0, 0), T0, nil, 1e-3, 0)
			expect.equal(BlockResolve.resolve(inBox, T0, T0, { blocker({}) }, STEP), nil, "t1 == t0")
			expect.equal(BlockResolve.resolve(spike(), T0, T1, { blocker({}) }, -1), nil, "step -1")
			-- advance: coverage final past `from` but tested == from (fix 4) tests nothing, so no entry at `from`
			local p = BlockResolve.newPending(inBox, "Spike", T0, T0, 1, MAX_REWIND, STEP)
			local hit = BlockResolve.advance(p, { blocker({}) }, function(_id: number): (number, number?)
				return T0 + 0.05, T0
			end, STEP)
			expect.equal(hit, nil, "nothing tested")
			expect.equal(p.entries[7], nil, "no entry")
			expect.near(p.progress[7], T0 + 0.05, 1e-12, "walked (untested) to final")
		end
	)

	test(
		"mutation: an equal-time tie goes to the lower |id| in either list order (resolve and advance)",
		function()
			for _, ids in { { 3, -5 }, { -5, 3 } } do
				local list = { blocker({ id = ids[1], z = 1 }), blocker({ id = ids[2], z = -1 }) }
				local hit = BlockResolve.resolve(spike(), T0, T1, list, STEP) :: BlockResolve.Hit
				expect.equal(hit.id, 3, `resolve {ids[1]}, {ids[2]}`)
				local p = BlockResolve.newPending(spike(), "Spike", T0, T0, 1, MAX_REWIND, STEP)
				local h2 = BlockResolve.advance(p, list, function(_id: number): (number, number?)
					return T0 + 0.1, nil
				end, STEP) :: BlockResolve.Hit
				expect.equal(h2.id, 3, `advance {ids[1]}, {ids[2]}`)
				expect.near(p.progress[3], h2.t, 1e-12, "progress stops at the entry")
			end
		end
	)

	test("mutation: an entry is definitive when the others are walked exactly up to it", function()
		local tA = (
			BlockResolve.resolve(spike(), T0, T0 + 0.1, { blocker({ id = 7 }) }, STEP) :: BlockResolve.Hit
		).t
		local p = BlockResolve.newPending(spike(), "Spike", T0, T0, 1, MAX_REWIND, STEP)
		local idle = blocker({ id = 8, held = false, z = 1 })
		local hit = BlockResolve.advance(
			p,
			{ blocker({ id = 7 }), idle },
			function(id: number): (number, number?)
				return if id == 7 then T0 + 0.1 else tA, nil
			end,
			STEP
		)
		expect.equal(hit and hit.id, 7, "decided on the frame the other blocker reaches the entry")
		expect.equal(hit and hit.t, tA, "at the entry")
	end)

	test("mutation: advance never tests past the cap, whatever the coverage says", function()
		-- 4 studs/s from 1.2 studs before the entry plane: the entry is at T0 + 0.3, past the cap T0 + MaxRewind
		local slow =
			Trajectory.new(Vector3.new(ENTRY_X - 1.2, 11.5, 0), Vector3.new(4, 0, 0), T0, nil, 1e-3, 0)
		local p = BlockResolve.newPending(slow, "Spike", T0, T0, 1, MAX_REWIND, STEP)
		expect.near(p.cap, T0 + MAX_REWIND, 1e-9, "cap")
		local hit = BlockResolve.advance(p, { blocker({}) }, function(_id: number): (number, number?)
			return T0 + 1, T0 + 1
		end, STEP)
		expect.equal(hit, nil, "the entry after the cap is not resolved")
		expect.truthy(p.done, "done")
		expect.near(p.progress[7], p.cap, 1e-12, "walked to the cap")
	end)

	test(
		"mutation: newPending keeps `from` (a Stillpoint freeze after contact) apart from the contact",
		function()
			local slow =
				Trajectory.new(Vector3.new(ENTRY_X - 1.2, 11.5, 0), Vector3.new(4, 0, 0), T0, nil, 1e-3, 0)
			local from = T0 + 0.05
			local p = BlockResolve.newPending(slow, "Spike", T0, from, 1, MAX_REWIND, STEP)
			expect.equal(p.from, from, "from")
			expect.near(p.cap, T0 + MAX_REWIND, 1e-9, "cap = contact + MaxRewind, not from + MaxRewind")
			expect.equal(p.done, false, "open")
			-- from == cap: nothing left to watch
			local q = BlockResolve.newPending(slow, "Spike", T0, T0 + MAX_REWIND, 1, MAX_REWIND, STEP)
			expect.near(q.cap, q.from, 1e-12, "cap == from")
			expect.equal(q.done, true, "done at once")
			-- the net-range exit is sampled from `from` on the step grid
			local fast = Trajectory.new(Vector3.new(-3, 11.5, 0), Vector3.new(140, 0, 0), T0, nil, 1e-3, 0)
			local f2 = T0 + STEP / 2
			local r = BlockResolve.newPending(fast, "Spike", T0, f2, 1, MAX_REWIND, STEP)
			expect.truthy(r.cap < T0 + MAX_REWIND, "the exit caps it")
			local k = (r.cap - f2) / STEP
			expect.near(k, math.round(k), 1e-6, "cap on from's grid")
		end
	)

	test("mutation: windowEnd stops at the landing, the tape and the antenna", function()
		local drop = Trajectory.new(Vector3.new(-5, 3, 0), Vector3.zero, T0, nil, 80, 0)
		local dp = BallSim.plan(drop)
		expect.truthy(dp.netTime == nil and dp.tapeTime == nil and dp.faultTime == nil, "no net event")
		expect.near(BlockResolve.windowEnd(drop, T0 + 10), dp.landTime, 1e-12, "landing")
		-- crossing the net plane 0.4 above the net top (inside the ball radius): the tape
		local tape = Trajectory.new(Vector3.new(-3, 10.8, 0), Vector3.new(SPEED, 0, 0), T0, nil, 1e-3, 0)
		local tp = BallSim.plan(tape)
		expect.truthy(tp.tapeTime ~= nil and tp.netTime == nil and tp.faultTime == nil, "a tape path")
		expect.near(BlockResolve.windowEnd(tape, T0 + 1), tp.tapeTime :: number, 1e-12, "tape")
		-- crossing outside the antenna
		local wide = Trajectory.new(Vector3.new(-3, 11.5, 30), Vector3.new(SPEED, 0, 0), T0, nil, 1e-3, 0)
		local wp = BallSim.plan(wide)
		expect.truthy(wp.faultTime ~= nil and wp.netTime == nil and wp.tapeTime == nil, "an antenna path")
		expect.near(BlockResolve.windowEnd(wide, T0 + 1), wp.faultTime :: number, 1e-12, "antenna")
	end)

	test("mutation: a lean change inside the step uses the box held at the entry", function()
		-- z -4.5 at y 11.5: only the box leaned +1 (its top rolled toward the blocker's right, -Z here) reaches the ball
		local function leanFrom(tPress: number): BlockResolve.Blocker
			return blocker({
				leanAt = function(t: number): number
					return if t >= tPress then 1 else 0
				end,
			})
		end
		-- pressed at +0.03, before the +0.04 entry: one step [T0, T1] still blocks (the lean at the step's end)
		local hit = BlockResolve.resolve(spike(-4.5), T0, T1, { leanFrom(T0 + 0.03) }, 1)
		expect.truthy(hit, "leaned at the entry")
		expect.near((hit :: BlockResolve.Hit).t, T0 + LEAD, 1e-4, "at the entry")
		-- a diagonal path at y 13.2 enters the upright box at fraction 0.466 of the step and the box leaned -1 at 0.507
		local DT = 0.1
		local diag =
			Trajectory.new(Vector3.new(-3, 13.2, 6), Vector3.new(4 / DT, 0, -8 / DT), T0, nil, 1e-3, 0)
		local function leaning(f: (x: number) -> number): BlockResolve.Blocker
			return blocker({
				leanAt = function(t: number): number
					return f((t - T0) / DT)
				end,
			})
		end
		-- -1 only from 0.6 on: the end-of-step box (-1) is entered at 0.507, upright there -> re-swept upright -> 0.466,
		-- upright there too -> blocked at 0.466
		local late = leaning(function(x: number): number
			return if x >= 0.6 then -1 else 0
		end)
		local h1 = BlockResolve.resolve(diag, T0, T0 + DT, { late }, 1)
		expect.truthy(h1, "re-swept with the entry's side")
		expect.near((h1 :: BlockResolve.Hit).t, T0 + DT * 0.4656, 1e-3, "at the upright entry")
		-- also -1 on [0.44, 0.49): the re-swept entry (0.466) is leaned again -> no entry in this step
		local flicker = leaning(function(x: number): number
			return if x >= 0.6 or (x >= 0.44 and x < 0.49) then -1 else 0
		end)
		expect.equal(
			BlockResolve.resolve(diag, T0, T0 + DT, { flicker }, 1),
			nil,
			"side changed again at the new entry"
		)
	end)

	test(
		"mutation: applyHit reads the Zone at the entry, builds with its hitbox, keeps the kind and the wipe",
		function()
			-- 0.2 inside the 1-stud wipe band of the x1 box, 0.31 under the band of the x1.15 box
			local y = BOX_TOP_Y - Config.Spike.WipeBandHeight + 0.2
			local high =
				Trajectory.new(Vector3.new(START_X, y, 0), Vector3.new(SPEED, 0, 0), T0, nil, 1e-3, 0)
			local a =
				BlockResolve.apply(high, "Spike", T0, T1, { blocker({}) }, STEP, hooksAt(nil)) :: BlockResolve.Applied
			expect.equal(a.wipe, true, "a Spike in the band is wiped")
			local f =
				BlockResolve.apply(high, "Feint", T0, T1, { blocker({}) }, STEP, hooksAt(nil)) :: BlockResolve.Applied
			expect.equal(f.wipe, false, "a Feint is never wiped")
			local seen: { number } = {}
			local z = BlockResolve.apply(
				high,
				"Spike",
				T0,
				T1,
				{ blocker({ mult = 1.15 }) },
				STEP,
				hooksAt({ power = 1, hitbox = 1.15 }, seen)
			) :: BlockResolve.Applied
			expect.equal(z.wipe, false, "the Zone box is taller: below its band")
			expect.equal(#seen, 1, "one Zone read")
			expect.equal(seen[1], z.hit.t, "at the entry time")
		end
	)

	test("mutation: reach() pinned for an upright and two leaned boxes", function()
		local m = Config.Zone.HitboxMultiplier * Config.Techniques.WideGuardHitboxMultiplier
		local base = Config.Block.MaxNetDistance + Config.Ball.Diameter / 2
		local s45 = math.sqrt(0.5)
		local rows: { { any } } = {
			-- upright 6 x 8 (half 3 x 4 -> half-diagonal 5 m), pushed 1 forward
			{
				{
					["Block.LeanAngle"] = 0,
					["Block.BoxUp"] = 0,
					["Block.BoxSide"] = 0,
					["Block.BoxForward"] = 1,
					["Block.Width"] = 6,
					["Block.Depth"] = 8,
				},
				base + 1 + 5 * m,
				"upright",
			},
			-- leaned 45, a flat box (height 0.5): the upright half-width 3 m is wider than the leaned 1.625 sqrt(2) m
			{
				{
					["Block.LeanAngle"] = 45,
					["Block.BoxUp"] = 0,
					["Block.BoxSide"] = 0,
					["Block.BoxForward"] = 0,
					["Block.Width"] = 6,
					["Block.Height"] = 0.5,
					["Block.Depth"] = 8,
				},
				base + math.sqrt((3 * m) ^ 2 + (4 * m) ^ 2),
				"flat box: the upright width",
			},
			-- leaned 45, BoxUp 2, 6 x 6: across = 2 sin45 + (3 cos45 + 3 sin45) m
			{
				{
					["Block.LeanAngle"] = 45,
					["Block.BoxUp"] = 2,
					["Block.BoxSide"] = 0,
					["Block.BoxForward"] = 0,
					["Block.Width"] = 6,
					["Block.Height"] = 6,
					["Block.Depth"] = 8,
				},
				base + math.sqrt((2 * s45 + 6 * s45 * m) ^ 2 + (4 * m) ^ 2),
				"leaned box raised by BoxUp",
			},
		}
		for _, r in rows do
			expect.near(Tune.withOverrides(r[1], BlockResolve.reach), r[2], 1e-9, r[3])
		end
	end)

	test("mutation: lateRequestBlocked needs a toucher and accepts the toucher itself on any side", function()
		expect.equal(
			BlockResolve.lateRequestBlocked("Block", true, nil, -14, 1, 1),
			false,
			"no toucher, same side"
		)
		expect.truthy(
			BlockResolve.lateRequestBlocked("Block", true, -12, -12, nil, 1),
			"the toucher, side unknown"
		)
	end)
end
