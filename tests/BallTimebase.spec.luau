--!strict
-- R-072 follow-up (A-064): the ball's draw delay after a remote touch (BallTimebase). The drawn clock never runs
-- backwards (>= 1 - SlowDown), is never before the new path's t0, is the real clock wherever the local player can touch
-- the ball (even closing faster than predicted), runs at <= 1 + CatchUp while it catches up, a spectator (or a ball
-- going away from the player) turns exactly at the contact, and the delay grows back out of reach.

local BallTimebase = require("../src/shared/BallTimebase")
local Config = require("../src/shared/Config") :: any
local expect = require("./expect")

local B = Config.Ball
local NEAR, MAX, RATE = B.RemoteDrawNear, B.RemoteDrawDelayMax, B.RemoteDrawCatchUp
local GROW = B.RemoteDrawSlowDown
local CLOSE = Config.Movement.SprintSpeed
local HORIZON = MAX / RATE
local STEP = 1 / 60

-- What BallRenderer does: a straight-line path from `start` at `velocity` (contact at t = 0), a local root moving at
-- `rootVel` from `rootStart` (nil = no character), adopted `lateness` after the contact, drawn at `fps`.
local function fly(
	start: Vector3,
	velocity: Vector3,
	rootStart: Vector3?,
	rootVel: Vector3,
	lateness: number,
	fps: number,
	startDelay: number?
)
	local function path(t: number): Vector3
		return start + velocity * t
	end
	local function rootAt(t: number): Vector3?
		return if rootStart then rootStart + rootVel * t else nil
	end
	-- what BallRenderer's limitFor does (the path is clamped at its contact, t = 0)
	local function limitAt(t: number, maxBack: number): number
		local function posAt(s: number): Vector3
			return path(math.max(t + s, 0))
		end
		local ahead = BallTimebase.ahead(posAt, rootAt(t), NEAR, CLOSE, HORIZON, STEP)
		return BallTimebase.limit(ahead, RATE, BallTimebase.behindFree(posAt, rootAt(t), NEAR, maxBack, STEP))
	end
	-- startDelay: no adoption, the ball was already drawn that far behind (regrowth rows)
	local target = BallTimebase.cap(lateness, MAX)
	local delay = startDelay or BallTimebase.adopt(lateness, limitAt(lateness, target), MAX)

	local rows = {
		{
			t = lateness,
			clock = lateness - delay,
			delay = delay,
			realDist = math.huge,
			drawnDist = math.huge,
		},
	}
	local t = lateness
	while t < lateness + 1.5 do
		t += 1 / fps
		delay = BallTimebase.step(delay, limitAt(t, delay + GROW / fps), target, GROW, 1 / fps)
		local root = rootAt(t)
		local clock = t - delay
		table.insert(rows, {
			t = t,
			clock = clock,
			delay = delay,
			realDist = if root then (path(t) - root).Magnitude else math.huge,
			drawnDist = if root then (path(clock) - root).Magnitude else math.huge,
		})
	end
	return rows
end

return function(test)
	test("cap: clamped to 0..max; negative / NaN / inf lateness -> 0; max = Net.MaxRewind", function()
		expect.equal(BallTimebase.cap(0.1, MAX), 0.1)
		expect.equal(BallTimebase.cap(0.9, MAX), MAX)
		expect.equal(BallTimebase.cap(-0.05, MAX), 0) -- clock skew: the touch looks like it came from the future
		expect.equal(BallTimebase.cap(0 / 0, MAX), 0)
		expect.equal(BallTimebase.cap(math.huge, MAX), 0)
		expect.equal(BallTimebase.cap(0.1, -1), 0)
		expect.near(MAX, Config.Net.MaxRewind, 1e-9, "RemoteDrawDelayMax = Net.MaxRewind (the lag budget)")
		expect.truthy(RATE > 0 and RATE <= 1, "RemoteDrawCatchUp in (0, 1]")
		expect.truthy(GROW >= 0 and GROW < 1, "RemoteDrawSlowDown in [0, 1): the drawn clock never stops")
	end)

	test("ahead: none / in reach / approach / going away / NaN", function()
		local still = function(_s: number)
			return Vector3.new(40, 5, 0)
		end
		expect.equal(BallTimebase.ahead(still, nil, NEAR, CLOSE, HORIZON, STEP), math.huge)
		expect.equal(
			BallTimebase.ahead(still, Vector3.new(40 - NEAR + 1, 5, 0), NEAR, CLOSE, HORIZON, STEP),
			0
		)
		-- 50 studs out, ball closing at 100: gap 32 closes at 100 + CLOSE
		local approach = function(s: number)
			return Vector3.new(50 - 100 * s, 0, 0)
		end
		local a = BallTimebase.ahead(approach, Vector3.zero, NEAR, CLOSE, HORIZON, STEP)
		local want = (50 - NEAR) / (100 + CLOSE)
		expect.truthy(a >= want - 1e-9 and a < want + STEP, `approach: {a} vs {want}`)
		-- a ball going away at 40 from 30 studs never comes back within the horizon
		local away = function(s: number)
			return Vector3.new(30 + 40 * s, 0, 0)
		end
		expect.equal(BallTimebase.ahead(away, Vector3.zero, NEAR, CLOSE, HORIZON, STEP), math.huge)
		local nan = function(_s: number)
			return Vector3.new(0 / 0, 0, 0)
		end
		expect.equal(BallTimebase.ahead(nan, Vector3.zero, NEAR, CLOSE, HORIZON, STEP), 0)
	end)

	test("behindFree: how far back the drawn stretch stays out of reach", function()
		-- a ball that flew past a root at 0 at 100 studs/s along +X: now at 30, so 12 studs (0.12 s) back is the edge
		local past = function(s: number)
			return Vector3.new(30 + 100 * s, 0, 0)
		end
		local b = BallTimebase.behindFree(past, Vector3.zero, NEAR, 0.25, STEP)
		expect.truthy(b <= (30 - NEAR) / 100 + 1e-9 and b > (30 - NEAR) / 100 - STEP, `past: {b}`)
		expect.equal(BallTimebase.behindFree(past, nil, NEAR, 0.25, STEP), 0.25)
		expect.equal(BallTimebase.behindFree(past, Vector3.zero, NEAR, 0, STEP), 0)
		-- the whole stretch out of reach: the full maxBack (not a step multiple)
		expect.equal(BallTimebase.behindFree(past, Vector3.new(-200, 0, 0), NEAR, 0.1234, STEP), 0.1234)
		local nan = function(_s: number)
			return Vector3.new(0 / 0, 0, 0)
		end
		expect.equal(BallTimebase.behindFree(nan, Vector3.zero, NEAR, 0.25, STEP), 0)
		expect.equal(BallTimebase.limit(math.huge, RATE, 0.07), 0.07)
		expect.equal(BallTimebase.limit(0.1, RATE, 1), RATE * 0.1)
		expect.equal(BallTimebase.limit(0, RATE, 1), 0)
	end)

	test(
		"adopt: <= lateness (drawn clock never before t0), <= max, <= limit; step: <= limit, regrows <= SlowDown x dt",
		function()
			for lateness = -0.1, 0.5, 0.01 do
				for _, av in { 0, 0.01, 0.1, 0.3, 1, math.huge } do
					local d = BallTimebase.adopt(lateness, RATE * av, MAX)
					expect.truthy(d >= 0, `adopt({lateness}, {av}) = {d} < 0`)
					expect.truthy(
						d <= math.max(lateness, 0) + 1e-12,
						`adopt({lateness}, {av}) = {d} > lateness`
					)
					expect.truthy(
						d <= MAX + 1e-12 and d <= RATE * av + 1e-12,
						`adopt({lateness}, {av}) = {d}`
					)
					for _, av2 in { 0, 0.05, 1, math.huge } do
						for _, target in { 0, 0.05, 0.25 } do
							local n = BallTimebase.step(d, RATE * av2, target, GROW, 1 / 60)
							local label = `step({d}, {av2}, target {target}) = {n}`
							expect.truthy(n >= 0 and n <= RATE * av2 + 1e-12, label)
							expect.truthy(n <= math.max(d, math.min(target, RATE * av2)) + 1e-12, label)
							expect.truthy(n <= d + GROW / 60 + 1e-12, `{label}: grew more than SlowDown x dt`)
							expect.truthy(
								n >= math.min(d, RATE * av2) - 1e-12,
								`{label}: shrank below the limit`
							)
						end
					end
				end
			end
		end
	)

	test(
		"spectator, or a ball going away from the player: drawn at the contact on adoption, delay kept",
		function()
			for _, lateness in { 0.06, 0.099, 0.18, 0.25 } do
				for _, rootStart in { false, Vector3.new(-20, 3, 0) } do
					-- a set going up and away from a player 20 studs behind the contact
					local rows = fly(
						Vector3.new(0, 8, 0),
						Vector3.new(30, 20, 0),
						if rootStart then rootStart else nil,
						Vector3.zero,
						lateness,
						60
					)
					expect.near(rows[1].clock, 0, 1e-12, `lateness {lateness}: drawn clock = the contact`)
					expect.near(rows[#rows].delay, lateness, 1e-12, `lateness {lateness}: delay kept`)
				end
			end
		end
	)

	test(
		"a remote attack at the local player: >= 1x, <= 1 + CatchUp, real clock in reach (also a fast dive)",
		function()
			local cases = {
				{ dist = 70, speed = 150, lateness = 0.1, rootSpeed = 0 }, -- a spike at a still defender
				{ dist = 45, speed = 150, lateness = 0.1, rootSpeed = 0 },
				{ dist = 25, speed = 150, lateness = 0.1, rootSpeed = 0 }, -- spiked from close: little or no delay
				{ dist = 60, speed = 40, lateness = 0.1, rootSpeed = CLOSE }, -- a pass, player running in
				{ dist = 70, speed = 150, lateness = 0.25, rootSpeed = 0 }, -- lag 0.1+: capped at MaxRewind
				{ dist = 50, speed = 60, lateness = 0.2, rootSpeed = 60 }, -- diving in faster than predicted
			}
			for _, c in cases do
				for _, fps in { 30, 60, 144 } do
					local rows = fly(
						Vector3.new(c.dist, 4, 0),
						Vector3.new(-c.speed, 0, 0),
						Vector3.new(0, 4, 0),
						Vector3.new(c.rootSpeed, 0, 0),
						c.lateness,
						fps
					)
					local label =
						`dist {c.dist} speed {c.speed} lateness {c.lateness} root {c.rootSpeed} fps {fps}`
					local maxRate = 0
					for i, r in rows do
						if r.realDist <= NEAR or r.drawnDist <= NEAR then
							expect.equal(r.delay, 0, `{label}: delayed {r.delay} at {r.drawnDist} studs`)
						end
						if i > 1 then
							local prev = rows[i - 1]
							local rate = (r.clock - prev.clock) / (r.t - prev.t)
							expect.truthy(
								rate >= 1 - GROW - 1e-9,
								`{label}: clock rate {rate} < 1 - SlowDown at frame {i}`
							)
							maxRate = math.max(maxRate, rate)
						end
					end
					-- the prediction holds when the root closes at <= CLOSE: one sample step of slack per frame
					if c.rootSpeed <= CLOSE then
						local bound = 1 + RATE * (1 + STEP * fps) + 1e-6
						expect.truthy(maxRate <= bound, `{label}: max clock rate {maxRate} > {bound}`)
					end
				end
			end
		end
	)

	test(
		"regrowth: after the ball was near the player, the delay comes back at <= SlowDown while out of reach",
		function()
			for _, fps in { 30, 60, 144 } do
				-- the local player just passed it (delay 0); it flies away at 40 studs/s; the last remote lateness was 0.1
				local rows = fly(
					Vector3.new(19, 6, 0),
					Vector3.new(40, 10, 0),
					Vector3.zero,
					Vector3.zero,
					0.1,
					fps,
					0
				)
				local reached = nil
				for i, r in rows do
					if i > 1 then
						local prev = rows[i - 1]
						local rate = (r.clock - prev.clock) / (r.t - prev.t)
						expect.truthy(
							rate >= 1 - GROW - 1e-9 and rate <= 1 + 1e-9,
							`fps {fps}: rate {rate} at frame {i}`
						)
					end
					expect.truthy(r.delay <= 0.1 + 1e-12, `fps {fps}: over the target`)
					if reached == nil and r.delay >= 0.1 - 1e-12 then
						reached = r.t - rows[1].t
					end
				end
				expect.truthy(reached ~= nil, `fps {fps}: never regrew`)
				-- it can't start before the ball is out of the reach horizon, then 0.1 / SlowDown
				expect.truthy((reached :: number) <= 0.1 / GROW + 0.3, `fps {fps}: regrew in {reached} s`)
			end
		end
	)

	test("adopted just out of reach (Studio lag 0.1 snap): no frame jumps the drawn clock forward", function()
		-- contact 20 studs from a still root, the ball leaving at 60 studs/s along the side of it, adopted 0.18 s late:
		-- the stretch contact -> now is partly in reach, so the delay starts at what keeps it out, never above it
		for _, fps in { 30, 60, 144 } do
			for _, dir in { Vector3.new(1, 0, 0), Vector3.new(0, 0, 1), Vector3.new(-1, 0, 0.3).Unit } do
				local rows = fly(Vector3.new(20, 4, 0), dir * 60, Vector3.zero, Vector3.zero, 0.18, fps)
				for i, r in rows do
					if i > 1 then
						local prev = rows[i - 1]
						local rate = (r.clock - prev.clock) / (r.t - prev.t)
						expect.truthy(
							rate <= 1 + RATE * (1 + STEP * fps) + 1e-6,
							`fps {fps} dir {dir}: clock rate {rate} at frame {i} (a snap)`
						)
					end
					if r.drawnDist <= NEAR or r.realDist <= NEAR then
						expect.equal(r.delay, 0, `fps {fps} dir {dir}: delayed in reach`)
					end
				end
			end
		end
	end)

	test("near covers every hitbox reach (+ one 30 fps frame of a 150 studs/s ball)", function()
		local mult = Config.Zone.HitboxMultiplier * Config.Techniques.WideGuardHitboxMultiplier
		local function boxReach(offset: number, a: number, b: number, c: number): number
			return offset + 0.5 * math.sqrt(a * a + b * b + c * c) * mult
		end
		local R, S, Bl, D, Sp = Config.Receive, Config.Set, Config.Block, Config.Dive, Config.Spike
		local reaches = {
			receive = boxReach(
				R.BoxForward + R.BoxUp,
				R.BoxSize.Width,
				R.BoxSize.Thickness,
				R.BoxSize.Length
			),
			set = boxReach(S.BoxForward + S.BoxUp, S.BoxSize.Width, S.BoxSize.Height, S.BoxSize.Depth),
			block = boxReach(Bl.BoxForward + Bl.BoxUp, Bl.Width, Bl.Height, Bl.Depth),
			dive = boxReach(D.BoxForward + D.BoxDown, D.BoxSize.Width, D.BoxSize.Height, D.BoxSize.Length),
			spike = Sp.HandUp + Sp.HandForward + Sp.HitboxRadius * mult,
		}
		for name, reach in reaches do
			expect.truthy(reach + 150 / 30 <= NEAR, `{name} reach {reach} + 5 > RemoteDrawNear {NEAR}`)
		end
	end)

	-- Mutation sweep (STANDBY, Coder C, Dec 5): 49 hand-written mutants of src/shared/BallTimebase.luau run against
	-- BallTimebase / FreezeRemoteBall / ServeTossPredict (every spec that reaches it); 31 killed before, 45 with the
	-- rows below. Equivalent (4): behindFree's `maxBack <= 0` guard as `< 0` (at maxBack 0 the loop samples at = 0
	-- once and returns 0 either way); behindFree returning maxBack instead of ok at the end (ok = at = maxBack there);
	-- step's `delay >= limit` as `>` (at delay == limit both return delay); step's `delay < want` as `<=` (at
	-- delay == want both return want).
	local function line(x0: number, v: number): (s: number) -> Vector3
		return function(s: number): Vector3
			return Vector3.new(x0 + v * s, 0, 0)
		end
	end

	test(
		"mutation: ahead samples the horizon itself and nothing past it; the close margin is closeSpeed x s",
		function()
			-- near 2, step 0.25, horizon 1: in reach first at s = 1 exactly (gap 10 x (1 - s))
			expect.equal(BallTimebase.ahead(line(12, -10), Vector3.zero, 2, 0, 1, 0.25), 1)
			-- in reach first at s = 1.25: past the horizon -> math.huge
			expect.equal(BallTimebase.ahead(line(14.5, -10), Vector3.zero, 2, 0, 1, 0.25), math.huge)
			-- a still ball 10 studs out of reach, the root closing at 10: s = 1 exactly, not one step early
			expect.equal(BallTimebase.ahead(line(12, 0), Vector3.zero, 2, 10, 2, 0.25), 1)
		end
	)

	test(
		"mutation: behindFree starts one step back, stops at a gap of exactly 0, samples every step",
		function()
			-- 12 studs out flying +X at 40: 0.25 s back it is exactly at near (gap 0) -> that sample is in reach
			expect.equal(BallTimebase.behindFree(line(12, 40), Vector3.zero, 2, 0.5, 0.25), 0)
			-- in reach now but not behind: now is ahead's job, the stretch behind is free
			expect.equal(BallTimebase.behindFree(line(0, 40), Vector3.zero, 2, 0.5, 0.25), 0.5)
			-- 30 studs out at 40: back 0.25 / 0.5 free (20 / 10 studs), 0.75 in reach -> 0.5
			expect.equal(BallTimebase.behindFree(line(30, 40), Vector3.zero, 2, 1, 0.25), 0.5)
			-- negative maxBack -> 0, with or without a root
			expect.equal(BallTimebase.behindFree(line(100, 0), Vector3.zero, 2, -0.1, 0.25), 0)
			expect.equal(BallTimebase.behindFree(line(100, 0), nil, 2, -0.1, 0.25), 0)
		end
	)

	test(
		"mutation: limit / adopt / step never go negative and step grows only toward min(target, limit)",
		function()
			expect.equal(BallTimebase.limit(0.1, RATE, -0.05), 0)
			expect.equal(BallTimebase.limit(-1, RATE, 1), 0)
			expect.equal(BallTimebase.adopt(0.1, -0.2, MAX), 0)
			expect.equal(BallTimebase.step(0.1, -0.2, 0.1, GROW, 1 / 60), 0)
			-- the regrowth stops at the limit even when the target is above it
			expect.equal(BallTimebase.step(0.095, 0.1, 0.25, 0.5, 1 / 60), 0.1)
			-- a negative dt (or grow) never shrinks the delay
			expect.equal(BallTimebase.step(0.05, 0.2, 0.1, 0.5, -1 / 60), 0.05)
			-- a negative delay at or above min(target, limit) comes back as 0
			expect.equal(BallTimebase.step(-0.1, 0.2, -0.2, GROW, 1 / 60), 0)
		end
	)
end
