--!strict
-- R-073 (A-058, Q-023): the continuous server block resolve (BlockResolve.newPending / advance / applyHit / netExit)
-- and the block flags stamped on the root's clock (HistoryStamp flags / stampFlag / safeUntil).
--
-- Geometry (real Config, as in BlockResolve.spec): a side-B blocker mid-jump at root (x, 8, z) facing -X. Its block
-- box's net-side face is at X = x - 1.2 (centre x - 0.6, depth 1.2), so the ball centre (radius 0.75) enters it at
-- X = x - 1.95. The spike flies straight along +X at y 11.5 (no gravity), above the net and below the wipe band.
-- With the blocker at x = 1 and the ball at 60 studs/s from X = -6.95 the entry is exactly 0.10 s after contact: the
-- Q-023 case (a deep bot spike reaching a human's box at contact + 0.09-0.10 s).

local BlockResolve = require("../src/shared/BlockResolve")
local Config = require("../src/shared/Config")
local HistoryStamp = require("../src/shared/HistoryStamp")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local expect = require("./expect")

local T0 = 800
local STEP = Config.Net.HitSweepTime
local FRAME = 1 / 60
local MAX_REWIND = Config.Net.MaxRewind
local RADIUS = Config.Ball.Diameter / 2

local function entryX(rootX: number): number
	return rootX - 0.6 - Config.Block.Depth / 2 - RADIUS
end

-- A spike from the hitter's side `side` (-1 = A) toward the other court at `speed`, entering a blocker at `rootX`
-- (mirrored for side B) `lead` s after contact.
local function spike(speed: number, lead: number, side: number?, rootX: number?): Trajectory.Trajectory
	local s = side or -1
	local x0 = -s * (entryX(rootX or 1) - speed * lead)
	return Trajectory.new(Vector3.new(x0, 11.5, 0), Vector3.new(-s * speed, 0, 0), T0, nil, 1e-3, 0)
end

local function rootAtX(x: number, side: number?): CFrame
	local s = side or 1 -- the blocker's court
	local p = Vector3.new(s * x, 8, 0)
	return CFrame.lookAt(p, p - Vector3.new(s, 0, 0))
end

type Opts = {
	id: number,
	x: number?,
	side: number?,
	heldFrom: number?, -- held from this game time (nil = always)
	heldAt: ((t: number) -> boolean)?,
}

local function blocker(o: Opts): BlockResolve.Blocker
	local root = rootAtX(o.x or 1, o.side)
	return {
		id = o.id,
		rootAt = function(_t: number): CFrame?
			return root
		end,
		heldAt = o.heldAt or function(t: number): boolean
			return o.heldFrom == nil or t >= (o.heldFrom :: number)
		end,
		airborneAt = function(_t: number): boolean
			return true
		end,
		hitboxMult = function(_t: number): number
			return 1
		end,
	}
end

local function pending(traj: Trajectory.Trajectory, defendSide: number?): BlockResolve.Pending
	return BlockResolve.newPending(traj, "Spike", T0, T0, defendSide or 1, MAX_REWIND, STEP)
end

-- Advance `p` on Heartbeats from `start` (the acceptance) every frame until a hit or done; `coverage(id, now)`.
-- Returns (hit, the frame's now, frames after the acceptance).
local function run(
	p: BlockResolve.Pending,
	blockers: { BlockResolve.Blocker },
	start: number,
	coverage: (id: number, now: number) -> (number, number?)
): (BlockResolve.Hit?, number, number)
	local k = 0
	while k < 120 do
		local tNow = start + k * FRAME
		local hit = BlockResolve.advance(p, blockers, function(id: number): (number, number?)
			return coverage(id, tNow)
		end, STEP)
		if hit or p.done then
			return hit, tNow, k
		end
		k += 1
	end
	return nil, math.huge, k
end

return function(test)
	test(
		"Q-023: 0.10 s entry, 0.065 s receipt, reports 0.02 s behind -> blocked by the server on the right frame",
		function()
			local traj = spike(60, 0.10)
			local b = blocker({ id = 7 })
			-- before R-073: the acceptance-time window [contact, receipt] misses it (and nobody else checks)
			expect.equal(
				BlockResolve.resolve(traj, T0, T0 + 0.065, { b }, STEP),
				nil,
				"T-089 window misses it"
			)
			local p = pending(traj)
			local hit, at, k = run(p, { b }, T0 + 0.065, function(_id, tNow)
				return tNow - 0.02
			end)
			expect.truthy(hit, "blocked")
			local h = hit :: BlockResolve.Hit
			expect.equal(h.id, 7, "the human blocker")
			expect.near(h.t, T0 + 0.10, 1e-4, "applied at its entry time")
			-- the first Heartbeat whose coverage (now - 0.02) reaches the entry: now >= T0 + 0.12 -> frame 4 (T0 + 0.1317)
			expect.equal(k, 4, "found on the first frame the reports cover the entry")
			expect.truthy(at - 0.02 >= T0 + 0.10 and at - FRAME - 0.02 < T0 + 0.10, "and not a frame later")
			expect.truthy(p.done, "done after the hit")
		end
	)

	test(
		"lag 0.1: reports 0.12 s behind still block (inside MaxRewind), one stuck report waits only to now - MaxRewind",
		function()
			local traj = spike(60, 0.10)
			local hit, at = run(pending(traj), { blocker({ id = 7 }) }, T0 + 0.065, function(_id, tNow)
				return tNow - 0.12
			end)
			expect.truthy(hit, "blocked at lag 0.1")
			expect.near((hit :: BlockResolve.Hit).t, T0 + 0.10, 1e-4, "entry time")
			expect.truthy(at >= T0 + 0.22 - 1e-9, "decided once the reports reach it")
			-- coverage that stopped moving: the caller floors it at now - MaxRewind, so it still ends. (A single number =
			-- everything final is tested: a blocker with no report stream. With a stuck stream, fix 4 tests only up to
			-- the report: see the fix 4 rows.)
			local p2 = pending(traj)
			local hit2, at2 = run(p2, { blocker({ id = 7 }) }, T0 + 0.065, function(_id, tNow)
				return math.max(T0 + 0.01, tNow - MAX_REWIND)
			end)
			expect.truthy(hit2, "blocked on the held data")
			expect.truthy(at2 <= T0 + 0.10 + MAX_REWIND + FRAME, "bounded by MaxRewind")
		end
	)

	test("fix 4 (A-064): BlockResolve.coverage = (final, tested)", function()
		-- { server newest, stream (nil = no report stream), now } -> { final, tested }
		local rows: { { any } } = {
			{ 1.0, 0.98, 1.0, 0.98, 0.98, "fresh stream: reports decide both" },
			{ 1.0, 0.783, 1.0, 0.783, 0.783, "0.217 s old (lag 0.2): still the stream, inside MaxRewind" },
			{
				1.0,
				0.70,
				1.0,
				1.0 - MAX_REWIND,
				0.70,
				"stuck stream: final at the floor, tested only to the report",
			},
			{ 1.0, nil, 1.0, 1.0, 1.0, "no stream (bot / R-064 fallback): the server sample, as before" },
			{
				0.6,
				nil,
				1.0,
				1.0 - MAX_REWIND,
				1.0 - MAX_REWIND,
				"no stream, no fresh sample: the floor, tested",
			},
		}
		for _, r in rows do
			local final, tested = BlockResolve.coverage(r[1], r[2], r[3], MAX_REWIND)
			expect.near(final, r[4], 1e-9, `final: {r[6]}`)
			expect.near(tested, r[5], 1e-9, `tested: {r[6]}`)
			expect.truthy(tested <= final, `tested <= final: {r[6]}`)
		end
	end)

	test(
		"fix 4 (A-064, Q-027): lag 0.2 rows - reports 0.217 s old block on the report root, never the stale one",
		function()
			local traj = spike(60, 0.106)
			-- (a) reports 0.217 s behind (one-way lag 0.2): fresh = MaxRewind, so the stream covers the entry and decides it
			local hit, at = run(pending(traj), { blocker({ id = 7 }) }, T0 + 0.065, function(_id, tNow)
				return BlockResolve.coverage(tNow, tNow - 0.217, tNow, MAX_REWIND)
			end)
			expect.truthy(hit, "blocked from the reports at lag 0.2")
			expect.near((hit :: BlockResolve.Hit).t, T0 + 0.106, 1e-4, "at the entry")
			expect.truthy(at >= T0 + 0.106 + 0.217 - 1e-9, "once the reports reach it")
			-- (b) the stream stopped before the entry (report at T0 + 0.05). The report body is far from the path; the
			-- server's stale root (every t past the report) sits in it, so testing it would make a false block / wipe.
			local REPORT = T0 + 0.05
			local reportRoot, staleRoot = rootAtX(10), rootAtX(1)
			local split: BlockResolve.Blocker = blocker({ id = 7 })
			split.rootAt = function(t: number): CFrame?
				return if t <= REPORT then reportRoot else staleRoot
			end
			local function stuck(_id: number, tNow: number): (number, number?)
				return BlockResolve.coverage(tNow, REPORT, tNow, MAX_REWIND)
			end
			local p = pending(traj)
			local none = run(p, { split }, T0 + 0.065, stuck)
			expect.equal(none, nil, "not resolved on the stale root (left to a client request)")
			expect.truthy(p.done, "and the window still ends (floored at now - MaxRewind)")
			-- the same data with the pre-fix single number (floor tested on the server sample) found the false block
			local before = run(
				pending(traj),
				{ split },
				T0 + 0.065,
				function(id: number, tNow: number): (number, number?)
					return (stuck(id, tNow))
				end
			)
			expect.truthy(before, "mutation: testing the floored part blocks on the stale root")
			-- (c) lag 0.1 (reports 0.12 s old): resolved exactly as before
			local hit1 = run(pending(traj), { blocker({ id = 7 }) }, T0 + 0.065, function(_id, tNow)
				return BlockResolve.coverage(tNow, tNow - 0.12, tNow, MAX_REWIND)
			end)
			expect.near((hit1 :: BlockResolve.Hit).t, T0 + 0.106, 1e-4, "lag 0.1: blocked at the entry")
			-- (d) a human with no report stream (R-064 fallback): the server sample, as before R-064
			local hitF, atF = run(pending(traj), { split }, T0 + 0.065, function(_id, tNow)
				return BlockResolve.coverage(tNow, nil, tNow, MAX_REWIND)
			end)
			expect.near((hitF :: BlockResolve.Hit).t, T0 + 0.106, 1e-4, "fallback: the server sample's entry")
			expect.truthy(atF < T0 + 0.106 + 2 * FRAME, "decided as soon as the server sample covers it")
		end
	)

	test(
		"the earliest entry waits for a lagging blocker's coverage; the lagging one wins if it was first",
		function()
			-- a slow ball (30 studs/s) so the two boxes are 0.06 s apart: human at x = 0.2 enters first, bot at x = 2.0
			local traj = spike(30, 0.10, -1, 0.2)
			local human = blocker({ id = 5, x = 0.2 })
			local bot = blocker({ id = -101, x = 2.0 })
			local tHuman = T0 + 0.10
			local tBot = tHuman + 1.8 / 30
			local p = pending(traj)
			-- at now = tBot + 0.01: the bot is covered (now), the human only to now - 0.1 (before its own entry)
			local first = BlockResolve.advance(p, { human, bot }, function(id: number): number
				return if id == 5 then tBot + 0.01 - 0.1 else tBot + 0.01
			end, STEP)
			expect.equal(first, nil, "the bot's entry is not definitive yet")
			expect.truthy(p.entries[-101] ~= nil, "the bot's entry is found")
			expect.near(p.entries[-101].t, tBot, 1e-4, "at its time")
			local second = BlockResolve.advance(p, { human, bot }, function(_id: number): number
				return tBot + 0.01
			end, STEP)
			expect.truthy(second, "decided once the human is covered")
			expect.equal((second :: BlockResolve.Hit).id, 5, "the human was first")
			expect.near((second :: BlockResolve.Hit).t, tHuman, 1e-4, "at the human's entry")
			-- not holding block: the bot wins as soon as the human is walked past the bot's entry
			local p2 = pending(traj)
			local idle = blocker({ id = 5, x = 0.2, heldFrom = math.huge })
			expect.equal(
				BlockResolve.advance(p2, { idle, bot }, function(id: number): number
					return if id == 5 then tBot - 0.01 else tBot + 0.01
				end, STEP),
				nil,
				"human walked to just before the bot's entry: wait"
			)
			local won = BlockResolve.advance(p2, { idle, bot }, function(_id: number): number
				return tBot + 0.01
			end, STEP)
			expect.equal(won and won.id, -101, "the bot")
		end
	)

	test("the step boundary does not move the entry (incremental windows = one window)", function()
		local traj = spike(60, 0.10)
		local whole = BlockResolve.resolve(traj, T0, T0 + 0.2, { blocker({ id = 7 }) }, STEP)
		for _, lagFrames in { 0, 1, 3, 7 } do
			local hit = run(pending(traj), { blocker({ id = 7 }) }, T0 + 0.065, function(_id, tNow)
				return tNow - lagFrames * FRAME
			end)
			expect.near(
				(hit :: BlockResolve.Hit).t,
				(whole :: BlockResolve.Hit).t,
				1e-6,
				`lag {lagFrames} frames`
			)
		end
	end)

	test("the window caps: contact + MaxRewind, net-range exit, net events; no walk past the cap", function()
		-- held only after contact + MaxRewind: never blocked, done at the cap
		local slow =
			Trajectory.new(Vector3.new(entryX(1) - 1, 11.5, 0), Vector3.new(4, 0, 0), T0, nil, 1e-3, 0)
		local p = pending(slow)
		expect.near(p.cap, T0 + MAX_REWIND, 1e-9, "cap = contact + MaxRewind for a slow ball")
		local hit = run(
			p,
			{ blocker({ id = 7, heldFrom = T0 + MAX_REWIND + 0.01 }) },
			T0 + 0.05,
			function(_id, tNow)
				return tNow
			end
		)
		expect.equal(hit, nil, "an entry after the cap is not blocked")
		expect.truthy(p.done, "done")
		expect.truthy(p.progress[7] <= p.cap + 1e-12, "never walked past the cap")
		-- a 140 studs/s spike leaves every box's reach on the defending side well inside MaxRewind
		local fast = spike(140, 0.02)
		local q = pending(fast)
		local exitAt = BlockResolve.netExit(fast, T0, 1, T0 + MAX_REWIND, STEP)
		expect.truthy(exitAt < T0 + MAX_REWIND, "exits before MaxRewind")
		expect.near(q.cap, exitAt, 1e-9, "cap = the net-range exit")
		expect.truthy(Trajectory.positionAt(fast, exitAt).X > BlockResolve.reach(), "past reach at the exit")
		expect.truthy(
			Trajectory.positionAt(fast, exitAt - STEP).X <= BlockResolve.reach(),
			"first sample past it"
		)
		-- the hitter's own side never counts as an exit (the ball starts there)
		expect.equal(BlockResolve.netExit(fast, T0, -1, T0 + MAX_REWIND, STEP), T0 + MAX_REWIND, "wrong side")
		-- a spike into the net: the cap is the net event (BlockResolve.windowEnd)
		local intoNet = Trajectory.new(Vector3.new(-6, 5, 0), Vector3.new(60, 0, 0), T0, nil, 1e-3, 0)
		local n = pending(intoNet)
		expect.truthy(n.cap <= BlockResolve.windowEnd(intoNet, math.huge) + 1e-9, "not past the net event")
	end)

	test(
		"reach() covers every legal block box (root |X| <= MaxNetDistance, any facing, the largest hitbox)",
		function()
			local reach = BlockResolve.reach()
			local mult = Config.Zone.HitboxMultiplier * Config.Techniques.WideGuardHitboxMultiplier
			for _, x in { -Config.Block.MaxNetDistance, 0, Config.Block.MaxNetDistance } do
				for deg = 0, 345, 15 do
					local a = math.rad(deg)
					local p = Vector3.new(x, 8, 0)
					local box, size = TouchMath.blockBox(
						CFrame.lookAt(p, p + Vector3.new(math.cos(a), 0, math.sin(a))),
						mult
					)
					for _, sx in { -1, 1 } do
						for _, sz in { -1, 1 } do
							local corner =
								box:PointToWorldSpace(Vector3.new(sx * size.X / 2, 0, sz * size.Z / 2))
							expect.truthy(math.abs(corner.X) + RADIUS <= reach + 1e-6, `x {x} facing {deg}`)
						end
					end
				end
			end
		end
	)

	test(
		"no double block: done after the hit, and a late client request from the blocker's side is already_blocked",
		function()
			local traj = spike(60, 0.10)
			local p = pending(traj)
			local hit = run(p, { blocker({ id = 7 }) }, T0 + 0.065, function(_id, tNow)
				return tNow
			end)
			expect.truthy(hit, "blocked")
			expect.equal(
				BlockResolve.advance(p, { blocker({ id = 7 }) }, function()
					return T0 + 1
				end, STEP),
				nil,
				"a done pending never returns a second hit"
			)
			-- the live ball is now that Block, serverResolved (BallService:SetLateResolvedBlock)
			expect.truthy(
				BlockResolve.lateRequestBlocked("Block", true, 7, 7, 1, 1),
				"the blocker's own request"
			)
			expect.truthy(BlockResolve.lateRequestBlocked("Block", true, 7, 8, 1, 1), "a teammate at the net")
			expect.equal(
				BlockResolve.lateRequestBlocked("Block", true, 7, 3, 1, -1),
				false,
				"the other side may still play it"
			)
		end
	)

	test("applyHit = apply's Block at the entry (stamina at the entry, touch, wipe band)", function()
		local traj = spike(60, 0.10)
		local b = blocker({ id = 7 })
		local spent: { number } = {}
		local touched = 0
		local hooks: BlockResolve.Hooks = {
			zone = function()
				return nil
			end,
			spend = function(_id: number, _cost: number, t: number): number
				table.insert(spent, t)
				return 1
			end,
			addTouch = function()
				touched += 1
			end,
		}
		local whole = BlockResolve.apply(traj, "Spike", T0, T0 + 0.2, { b }, STEP, hooks)
		local p = pending(traj)
		local hit = run(p, { b }, T0 + 0.065, function(_id, tNow)
			return tNow - 0.02
		end)
		local late = BlockResolve.applyHit(traj, "Spike", hit :: BlockResolve.Hit, { b }, hooks)
		expect.truthy(whole and late, "both applied")
		local w, l = whole :: BlockResolve.Applied, late :: BlockResolve.Applied
		expect.near((l.traj.p0 - w.traj.p0).Magnitude, 0, 1e-6, "same contact")
		expect.near((l.traj.v0 - w.traj.v0).Magnitude, 0, 1e-6, "same block velocity")
		expect.near(spent[2], T0 + 0.10, 1e-4, "stamina spent at the entry, not at the late frame")
		expect.equal(touched, 2, "one touch each")
	end)

	test("a human hitter's path (side B) into a bot block (side A), resolved the same way", function()
		local traj = spike(60, 0.10, 1)
		local bot = blocker({ id = -102, side = -1 })
		local p = pending(traj, -1)
		-- a human's spike is accepted ~one latency after contact: the past part first (entry after the receipt)
		local first = BlockResolve.advance(p, { bot }, function()
			return T0 + 0.07
		end, STEP)
		expect.equal(first, nil, "not yet at the acceptance")
		local hit = run(p, { bot }, T0 + 0.07 + FRAME, function(_id, tNow)
			return tNow
		end)
		expect.equal(hit and hit.id, -102, "the bot blocks the human's spike")
		expect.near((hit :: BlockResolve.Hit).t, T0 + 0.10, 1e-4, "at its entry")
		-- and a human blocker against a human hitter (reports 0.03 s behind)
		local p2 = pending(traj, -1)
		local hit2 = run(p2, { blocker({ id = 9, side = -1 }) }, T0 + 0.07, function(_id, tNow)
			return tNow - 0.03
		end)
		expect.equal(hit2 and hit2.id, 9, "human vs human")
	end)

	-- HistoryStamp: the flags on the root's clock ------------------------------------------------------------------

	local G = 196.2
	local L = HistoryStamp.limits(G)

	local function offerFlags(s: HistoryStamp.State, t: number, airborne: boolean?, blockHeld: boolean?)
		local root = CFrame.new(10 * t, 3, 0)
		local reason = HistoryStamp.offer(
			s,
			t,
			root,
			t,
			{ root.Position },
			L,
			{ airborne = airborne, blockHeld = blockHeld }
		)
		expect.equal(reason, nil, `report at {t}`)
	end

	test(
		"stampFlag: absent = the server's, false = false, true only if the server agrees within the tolerance",
		function()
			local asked = 0
			local function yes(): boolean
				asked += 1
				return true
			end
			local function no(): boolean
				asked += 1
				return false
			end
			expect.equal(HistoryStamp.stampFlag(nil, true, no), true, "no report flag -> server true")
			expect.equal(HistoryStamp.stampFlag(nil, false, yes), false, "no report flag -> server false")
			expect.equal(asked, 0, "the window is not searched without a reported true")
			expect.equal(
				HistoryStamp.stampFlag(false, true, yes),
				false,
				"reported false (costs only the reporter)"
			)
			-- the A-058 case: the stamped root is in the path, the server's flag at t still false (it arrives ~L late)
			expect.equal(
				HistoryStamp.stampFlag(true, false, yes),
				true,
				"server true within +-tolerance -> counts"
			)
			expect.equal(
				HistoryStamp.stampFlag(true, false, no),
				false,
				"forged: the server never saw it -> refused"
			)
		end
	)

	test("a stamped block (server flag false at t, true 0.1 s later) blocks; a forged one doesn't", function()
		local traj = spike(60, 0.10)
		local tol = MAX_REWIND
		local function stamped(serverFrom: number): BlockResolve.Blocker
			return blocker({
				id = 7,
				heldAt = function(t: number): boolean
					-- the server's own flag turns true at serverFrom (an ActionState that arrived late)
					return HistoryStamp.stampFlag(true, t >= serverFrom, function()
						return serverFrom <= t + tol
					end)
				end,
			})
		end
		local hit = run(pending(traj), { stamped(T0 + 0.20) }, T0 + 0.065, function(_id, tNow)
			return tNow - 0.1
		end)
		expect.truthy(hit, "lag 0.1: the stamped flag counts")
		expect.near((hit :: BlockResolve.Hit).t, T0 + 0.10, 1e-4, "at the entry")
		local forged = run(pending(traj), { stamped(math.huge) }, T0 + 0.065, function(_id, tNow)
			return tNow - 0.1
		end)
		expect.equal(forged, nil, "never confirmed -> refused")
		local tooLate = run(
			pending(traj),
			{ stamped(T0 + 0.10 + tol + 0.05) },
			T0 + 0.065,
			function(_id, tNow)
				return tNow - 0.1
			end
		)
		expect.equal(tooLate, nil, "server flag beyond the tolerance -> refused")
	end)

	test("flagsAt: permissive between reports, nil without flags, the newest while fresh", function()
		local s = HistoryStamp.new()
		offerFlags(s, 1.0, false, false)
		offerFlags(s, 1.0 + FRAME, true, false)
		offerFlags(s, 1.0 + 2 * FRAME, true, true)
		local a, h = HistoryStamp.flagsAt(s, 1.0 + FRAME / 2, L)
		expect.equal(a, true, "airborne between a false and a true report")
		expect.equal(h, false, "held false on both")
		a, h = HistoryStamp.flagsAt(s, 1.0 + 2 * FRAME + 0.1, L)
		expect.equal(a, true, "newest while fresh")
		expect.equal(h, true, "newest held")
		a, h = HistoryStamp.flagsAt(s, 1.0 + 2 * FRAME + L.fresh + 0.01, L)
		expect.equal(a, nil, "stale -> nil")
		expect.equal(h, nil, "stale -> nil")
		local old = HistoryStamp.new()
		local root = CFrame.new(10, 3, 0)
		HistoryStamp.offer(old, 1, root, 1, { root.Position }, L) -- a pre-R-073 client: no flags
		a, h = HistoryStamp.flagsAt(old, 1, L)
		expect.equal(a, nil, "no flags -> nil (the server's are used)")
		expect.equal(h, nil, "no flags -> nil")
	end)

	test(
		"safeUntil: an unconfirmed active block holds the history back to the report before it, until the tolerance",
		function()
			local s = HistoryStamp.new()
			local r1, r2, r3 = 2.0, 2.0 + FRAME, 2.0 + 2 * FRAME
			offerFlags(s, r1, true, false)
			offerFlags(s, r2, true, true)
			offerFlags(s, r3, true, true)
			local tol = MAX_REWIND
			local function never(_t: number): boolean
				return false
			end
			local function always(_t: number): boolean
				return true
			end
			expect.equal(
				HistoryStamp.safeUntil(s, 1.9, r3, never, tol, r3 + 0.05),
				r1,
				"held at the report before r2"
			)
			expect.equal(
				HistoryStamp.safeUntil(s, 1.9, r3, always, tol, r3 + 0.05),
				r3,
				"confirmed -> all of it"
			)
			expect.equal(
				HistoryStamp.safeUntil(s, 1.9, r3, never, tol, r3 + tol),
				r3,
				"past the tolerance -> final (refused)"
			)
			expect.equal(
				HistoryStamp.safeUntil(s, 1.9, r3, never, tol, r2 + tol),
				r2,
				"r2 expired, r3 still pending"
			)
			expect.equal(
				HistoryStamp.safeUntil(s, r1, r3, never, tol, r3),
				r1,
				"from = the report before -> from"
			)
			local onlyR3 = function(t: number): boolean
				return t < r3
			end
			expect.equal(HistoryStamp.safeUntil(s, 1.9, r3, onlyR3, tol, r3), r2, "r2 confirmed, r3 not")
			expect.equal(HistoryStamp.newestTime(s), r3, "newestTime")
			expect.equal(HistoryStamp.newestTime(HistoryStamp.new()), nil, "no reports")
		end
	)

	test("Net.RootReport flags: optional booleans; anything else drops the report", function()
		local root = CFrame.new(1, 3, 0)
		local t, r, flags =
			HistoryStamp.parse({ clientTime = 1, root = root, airborne = true, blockHeld = false })
		expect.equal(t, 1, "parses")
		expect.truthy(r ~= nil, "root")
		expect.equal(flags and flags.airborne, true, "airborne")
		expect.equal(flags and flags.blockHeld, false, "blockHeld")
		local _, _, none = HistoryStamp.parse({ clientTime = 1, root = root })
		expect.truthy(none ~= nil and none.airborne == nil and none.blockHeld == nil, "absent flags -> nil")
		for _, bad in { 1, "true", {}, 0 / 0, root } do
			for _, field in { "airborne", "blockHeld" } do
				local payload: { [string]: any } = { clientTime = 1, root = root }
				payload[field] = bad
				local ok, bt, br, bf = pcall(HistoryStamp.parse, payload)
				expect.truthy(ok, `{field} = {typeof(bad)}: no error`)
				expect.equal(bt, nil, `{field} = {typeof(bad)}: dropped`)
				expect.equal(br, nil, "root nil")
				expect.equal(bf, nil, "flags nil")
			end
		end
	end)
end
