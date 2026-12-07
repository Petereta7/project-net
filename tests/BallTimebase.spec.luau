--!strict
-- R-072 follow-up (A-064): the ball's draw delay after a remote touch (BallTimebase). The drawn clock never runs
-- backwards (>= 1 - SlowDown), is never before the new path's t0, is the real clock wherever the local player can touch
-- the ball (even closing faster than predicted), runs at <= 1 + CatchUp while it catches up, a spectator (or a ball
-- going away from the player) turns exactly at the contact, and the delay grows back out of reach.

local fs = require("@lune/fs")

local BallTimebase = require("../src/shared/BallTimebase")
local Config = require("../src/shared/Config") :: any
local Reconcile = require("../src/shared/Reconcile")
local expect = require("./expect")

local B = Config.Ball
local NEAR, MAX, RATE = B.RemoteDrawNear, B.RemoteDrawDelayMax, B.RemoteDrawCatchUp
local GROW = B.RemoteDrawSlowDown
local CLOSE = Config.Movement.SprintSpeed
local HORIZON = MAX / RATE
local STEP = 1 / 60
type Near = BallTimebase.Near
-- T-203 part 2: the per-speed near BallRenderer uses (MaxReach from Config)
local REACH = BallTimebase.maxReach(BallTimebase.configReader(Config))
local RADIUS = B.Diameter / 2
local G = B.Gravity
local GROWTH = math.max(0, (B.Diameter - B.TouchRefDiameter) / 2)
local NEAR_PARAMS: BallTimebase.NearParams =
	{ reach = REACH, radius = RADIUS, gravity = G, close = CLOSE, frame = 1 / 30, cap = NEAR }
local function nearFor(speed: number): number
	return BallTimebase.near(speed, NEAR_PARAMS)
end

-- What BallRenderer does: a straight-line path from `start` at `velocity` (contact at t = 0), a local root moving at
-- `rootVel` from `rootStart` (nil = no character), adopted `lateness` after the contact, drawn at `fps`. T-203 part 2:
-- `near` defaults to BallRenderer's per-speed near (|velocity|); each row carries it.
local function fly(
	start: Vector3,
	velocity: Vector3,
	rootStart: Vector3?,
	rootVel: Vector3,
	lateness: number,
	fps: number,
	startDelay: number?,
	nearOverride: Near?
)
	local nearV = nearFor(velocity.Magnitude)
	local near: Near = nearOverride or nearV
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
		local ahead = BallTimebase.ahead(posAt, rootAt(t), near, CLOSE, HORIZON, STEP)
		return BallTimebase.limit(ahead, RATE, BallTimebase.behindFree(posAt, rootAt(t), near, maxBack, STEP))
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
			realNext = math.huge,
			drawnNext = math.huge,
			near = nearV,
		},
	}
	local t = lateness
	while t < lateness + 1.5 do
		t += 1 / fps
		delay = BallTimebase.step(delay, limitAt(t, delay + GROW / fps), target, GROW, 1 / fps)
		local root = rootAt(t)
		local rootNext = rootAt(t + 1 / fps)
		local clock = t - delay
		table.insert(rows, {
			t = t,
			clock = clock,
			delay = delay,
			realDist = if root then (path(t) - root).Magnitude else math.huge,
			drawnDist = if root then (path(clock) - root).Magnitude else math.huge,
			realNext = if rootNext then (path(t) - rootNext).Magnitude else math.huge,
			drawnNext = if rootNext then (path(clock) - rootNext).Magnitude else math.huge,
			near = nearV,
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
						if r.realDist <= r.near or r.drawnDist <= r.near then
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
					if r.drawnDist <= r.near or r.realDist <= r.near then
						expect.equal(r.delay, 0, `fps {fps} dir {dir}: delayed in reach`)
					end
				end
			end
		end
	end)

	-- T-203 part 2 (A-195 (a) + addendum): near per speed. MaxReach from Config, checked against the kinds by hand.
	test(
		"near per speed covers every hitbox reach + one frame of the ball and of us at 30 / 60 / 144 fps",
		function()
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
				dive = boxReach(
					D.BoxForward + D.BoxDown,
					D.BoxSize.Width,
					D.BoxSize.Height,
					D.BoxSize.Length
				),
				spike = Sp.HandUp + Sp.HandForward + Sp.HitboxRadius * mult,
			}
			for name, reach in reaches do
				expect.truthy(
					REACH >= reach + GROWTH - 1e-9,
					`{name} reach {reach} + growth > MaxReach {REACH}`
				)
			end
			-- the spike sphere is the largest today: 3 + 1 + 5 x 1.38 + growth
			expect.near(REACH, reaches.spike + GROWTH, 1e-9, "MaxReach = the spike sphere + growth")
			expect.truthy(GROWTH > 0, "growth on")
			for _, v in { 20, 60, 150 } do -- a slow lob, a receive, a spike
				local n = nearFor(v)
				expect.truthy(n <= NEAR, `near({v}) {n} > RemoteDrawNear {NEAR}`)
				for _, fps in { 30, 60, 144 } do
					local need = REACH + RADIUS + v / fps + 0.5 * G / (fps * fps) + CLOSE / fps
					expect.truthy(
						n >= math.min(NEAR, need) - 1e-9,
						`speed {v} fps {fps}: near {n} < reach + one frame {need}`
					)
				end
				print(`[BallTimebase] near({v} studs/s) = {string.format("%.2f", n)} (cap {NEAR})`)
			end
			-- capped at RemoteDrawNear: never larger than before
			expect.equal(nearFor(400), NEAR)
			-- a NaN / inf / negative speed -> the cap (as before)
			expect.equal(nearFor(0 / 0), NEAR)
			expect.equal(nearFor(math.huge), NEAR)
			expect.equal(nearFor(-1), NEAR)
			-- a tuned hitbox widens it (Tune / Config read, not a literal)
			local wide = table.clone(Config.Spike)
			wide.HitboxRadius = Config.Spike.HitboxRadius + 1
			local cfg = table.clone(Config)
			cfg.Spike = wide
			expect.near(
				BallTimebase.maxReach(BallTimebase.configReader(cfg)),
				REACH + mult,
				1e-9,
				"spike radius +1"
			)
			local box = table.clone(Config.Receive)
			box.Shape = 1
			box.Radius = 20
			cfg = table.clone(Config)
			cfg.Receive = box
			expect.near(
				BallTimebase.maxReach(BallTimebase.configReader(cfg)),
				math.abs(R.BoxForward) + math.abs(R.BoxUp) + math.abs(R.BoxSide) + 20 * mult + GROWTH,
				1e-9,
				"a Sphere receive reads its Radius"
			)
			expect.equal(BallTimebase.configReader(Config)("Ball.Nope.Deeper"), 0)
		end
	)

	-- A remote receive `dist` studs from a standing us, the incoming ball at `speed` carried `lateness` behind (the
	-- attacker's touch), adopted `lateness` after the receive contact. Returns how far past the receiver's platform
	-- (along the incoming direction) the drawn ball went before the receive was adopted, and the delay the receive (up
	-- and back, away from us) is adopted with (= lateness: it turns at the drawn contact).
	local function remoteReceive(
		dist: number,
		speed: number,
		lateness: number,
		fps: number,
		near: Near?
	): (number, number)
		local contact = Vector3.new(0, 4, 0)
		local inDir = Vector3.new(-1, 0, 0)
		local function incoming(t: number): Vector3
			return contact + inDir * speed * t
		end
		local root = Vector3.new(0, 4, -dist)
		local nearOf: Near = near or function(_s: number)
			return nearFor(speed)
		end
		local function limitOn(path: (t: number) -> Vector3, t: number, maxBack: number, lo: number): number
			local function posAt(s: number): Vector3
				return path(math.max(t + s, lo))
			end
			local ahead = BallTimebase.ahead(posAt, root, nearOf, CLOSE, HORIZON, STEP)
			return BallTimebase.limit(
				ahead,
				RATE,
				BallTimebase.behindFree(posAt, root, nearOf, maxBack, STEP)
			)
		end
		local target = BallTimebase.cap(lateness, MAX)
		local delay = target -- carried from the attack
		local past = 0
		-- frames up to and including t = lateness (the touch may arrive just after any frame: the worst phase)
		for k = math.ceil(1.1 * fps), 0, -1 do
			local t = lateness - k / fps
			delay =
				BallTimebase.step(delay, limitOn(incoming, t, delay + GROW / fps, -10), target, GROW, 1 / fps)
			past = math.max(past, (incoming(t - delay) - contact):Dot(inDir))
		end
		local function passOut(t: number): Vector3
			return contact + Vector3.new(25, 35, 0) * t
		end
		return past, BallTimebase.adopt(lateness, limitOn(passOut, lateness, target, 0), MAX)
	end

	test(
		"T-203: a remote receive 20 / 25 studs from a standing us at lag 0.1 draws <= 0.5 past the platform",
		function()
			for _, dist in { 20, 25 } do
				for _, fps in { 30, 60, 144 } do
					local past, adopted = remoteReceive(dist, 60, 0.1, fps)
					expect.truthy(past <= 0.5, `dist {dist} fps {fps}: drawn {past} studs past the platform`)
					expect.near(
						adopted,
						0.1,
						1e-12,
						`dist {dist} fps {fps}: the receive turns at the drawn contact`
					)
				end
			end
			-- the 20-stud row's margin: near(60) + CLOSE x lateness / CatchUp vs 20
			print(
				`[BallTimebase] T-203 20-stud margin: {string.format(
					"%.2f",
					20 - (nearFor(60) + CLOSE * 0.1 / RATE)
				)} studs`
			)
			-- 15 studs: inside near(60) + the catch-up distance; the fly-through stays (A-195 (c)), never worse than before
			for _, fps in { 30, 60, 144 } do
				local now, before = remoteReceive(15, 60, 0.1, fps), remoteReceive(15, 60, 0.1, fps, NEAR)
				expect.truthy(now <= before + 1e-9, `15 studs fps {fps}: {now} > fixed-18 {before}`)
				expect.truthy(now > 0.5, `15 studs fps {fps}: {now} (expected the fly-through to stay)`)
				print(
					`[BallTimebase] T-203 15 studs fps {fps}: past {string.format("%.2f", now)} (fixed 18: {string.format(
						"%.2f",
						before
					)})`
				)
			end
		end
	)

	test("mutation: the fixed 18 back fails the 20-stud row", function()
		for _, fps in { 30, 60, 144 } do
			expect.truthy(
				remoteReceive(20, 60, 0.1, fps, NEAR) > 0.5,
				`fps {fps}: fixed 18 passed the 20-stud row`
			)
		end
	end)

	-- Frames drawn off the real path while the swept hit test could take the ball: the segment this frame -> next
	-- ends within MaxReach + radius of next frame's root.
	local function offPathInReach(rows: { any }, fps: number, speed: number): number
		local n = 0
		local hit = REACH + RADIUS + speed / fps
		for _, r in rows do
			if r.delay > 0 and math.min(r.realNext, r.drawnNext) <= hit then
				n += 1
			end
		end
		return n
	end

	test(
		"T-203: in our reach the delay is 0 (sprinting at the ball), and the drawn clock never jumps",
		function()
			for _, speed in { 20, 60, 150 } do
				for _, fps in { 30, 60, 144 } do
					for dist = 30, 80, 3.7 do
						local rows = fly(
							Vector3.new(dist, 4, 0),
							Vector3.new(-speed, 0, 0),
							Vector3.new(0, 4, 0),
							Vector3.new(CLOSE, 0, 0),
							0.1,
							fps
						)
						local label = `speed {speed} fps {fps} dist {dist}`
						expect.equal(
							offPathInReach(rows, fps, speed),
							0,
							`{label}: off the real path in reach`
						)
						for i, r in rows do
							if i > 1 then
								local prev = rows[i - 1]
								local rate = (r.clock - prev.clock) / (r.t - prev.t)
								local bound = 1 + RATE * (1 + STEP * fps) + 1e-6
								expect.truthy(
									rate <= bound,
									`{label}: clock rate {rate} > {bound} at frame {i}`
								)
							end
						end
					end
				end
			end
		end
	)

	test(
		"mutation: dropping our own frame (SprintSpeed / 30) from near puts a frame off the path in reach",
		function()
			local found = 0
			for _, speed in { 20, 60, 150 } do
				local mutant = function(_s: number)
					return nearFor(speed) - CLOSE / 30
				end
				for dist = 30, 80, 0.37 do
					local rows = fly(
						Vector3.new(dist, 4, 0),
						Vector3.new(-speed, 0, 0),
						Vector3.new(0, 4, 0),
						Vector3.new(CLOSE, 0, 0),
						0.1,
						30,
						nil,
						mutant
					)
					found += offPathInReach(rows, 30, speed)
				end
			end
			expect.truthy(found > 0, "no frame off the path without our own frame's margin")
		end
	)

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
			-- T-203 part 2: a near function is asked at the sample's own s (behind now: negative)
			local byS = function(x: number): number
				return if x < 0 then 2 else 100
			end
			expect.equal(BallTimebase.behindFree(line(30, 40), Vector3.zero, byS, 1, 0.25), 0.5)
			expect.equal(BallTimebase.ahead(line(30, 0), Vector3.zero, byS, 0, 1, 0.25), 0)
			local late = function(x: number): number
				return if x >= 0.5 then 100 else 2
			end
			expect.equal(BallTimebase.ahead(line(30, 0), Vector3.zero, late, 0, 1, 0.25), 0.5)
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

	-- R-208 (1): a non-predicted path arriving while the drawn clock is behind (drawDelay > 0). The old ball still drawn
	-- in flight -> the delay stays (the new path waits behind it); a resting ball -> the new path starts on time.
	test(
		"R-208 startDelay table: flying keeps the delay, resting starts on time, bad lateness -> 0",
		function()
			expect.near(BallTimebase.startDelay(0.20, 0.08, false), 0.08, 1e-12)
			expect.near(BallTimebase.startDelay(0.20, 0.08, true), 0.20, 1e-12)
			expect.near(BallTimebase.startDelay(0.05, 0.08, false), 0.05, 1e-12)
			expect.equal(BallTimebase.startDelay(0.20, -0.01, false), 0)
			expect.equal(BallTimebase.startDelay(0.20, 0 / 0, false), 0)
			expect.equal(BallTimebase.startDelay(0.20, math.huge, false), 0)
			expect.near(BallTimebase.startDelay(0, 0.08, true), 0, 1e-12)
		end
	)

	-- BallRenderer's draw of a new launch (no requestTime) over a landed ball, mirrored: `before` is kept only while the
	-- old ball flies; while the drawn clock is before the new t0 a kept, landed `before` reaches the dead-ball branch,
	-- which builds the resting ball from the NEW track's landPos (the R-208 bug). `keepFlying` = the renderer's
	-- `flying` condition (the mutation drops inFlight from it).
	local function launchOverLanded(
		delay0: number,
		arriveLate: number,
		keepFlying: (boolean, boolean) -> boolean,
		fps: number
	)
		local t0 = 50
		local p0, v0 = Vector3.new(0, 8, 0), Vector3.new(20, 25, 0)
		local g = 60
		local landTime = t0 + 2 * v0.Y / g -- lands back at y 8 (flat floor at the launch height)
		local landPos = p0 + Vector3.new(v0.X * (landTime - t0), 0, 0)
		local function pathAt(c: number): Vector3
			local s = c - t0
			return p0 + Vector3.new(v0.X * s, v0.Y * s - g / 2 * s * s, 0)
		end
		local arrive = t0 + arriveLate
		local hasDrawn, inFlight = true, false -- the old ball has landed
		local flying = keepFlying(hasDrawn, inFlight)
		local delay = BallTimebase.startDelay(delay0, arrive - t0, flying)
		local before = flying and arrive - delay < t0
		local worst = math.huge
		for i = 0, math.ceil(0.5 * fps) do
			local now = arrive + i / fps
			local clock = now - delay
			local pos: Vector3
			if before and clock < t0 then
				pos = landPos -- the dead-ball branch on the new track
			else
				before = false
				pos = pathAt(math.max(clock, t0))
			end
			if clock < landTime then
				worst = math.min(worst, (pos - landPos).Magnitude)
			end
		end
		return worst, delay
	end
	local function rendererFlying(hasDrawn: boolean, inFlight: boolean): boolean
		return hasDrawn and inFlight
	end

	test(
		"R-208 render row: a landed ball, drawDelay 0.2, a launch 0.1 s later is never drawn at its landing early",
		function()
			for _, fps in { 30, 60, 144 } do
				local worst, delay = launchOverLanded(0.2, 0.1, rendererFlying, fps)
				expect.near(delay, 0.1, 1e-12, `fps {fps}: the new path starts on time`)
				expect.truthy(
					worst > 1,
					`fps {fps}: closest drawn point to the landing before the flight {worst}`
				)
			end
			local src = fs.readFile("src/client/Controllers/BallRenderer.luau")
			for _, line in
				{
					"local flying = wasDrawn ~= nil and inFlight",
					"drawDelay = BallTimebase.startDelay(drawDelay, now - track.traj.t0, flying)",
					"if flying and drawClock(now) < track.traj.t0 then",
				}
			do
				expect.truthy(string.find(src, line, 1, true) ~= nil, `BallRenderer: {line}`)
			end
		end
	)

	test(
		"mutation (R-208): inFlight dropped from the keep-before condition draws the dead ball at the new landing",
		function()
			local worst = launchOverLanded(0.2, 0.1, function(hasDrawn: boolean, _inFlight: boolean): boolean
				return hasDrawn
			end, 60)
			expect.truthy(worst < 1e-9, `the mutant draws the landing ({worst})`)
		end
	)

	-- T-232 (A-231 (b)): another actor's touch whose echo arrives while the drawn clock is behind the contact. What
	-- BallRenderer does, at `fps`: the ball comes in on `old` (contact p0 at t = 0), leaves on `new`; drawn `delay0` s
	-- behind before the echo, which arrives at real time `lateness`. mode "echo" = BallTimebase.echo (+ settle after the
	-- turn), "adopt" = the old adopt-at-once (the mutant). The drawn curve's nearest approach to p0: between two frames
	-- drawn exactly on the paths (no offset) it is the path over those drawn clocks (BallRenderer draws the path at the
	-- drawn clock), else the straight segment.
	local P0 = Vector3.new(-20, 8, 3)
	local V_IN = Vector3.new(130, -20, 15)
	local V_OUT = Vector3.new(-60, 70, -25)
	local function pathAt(c: number): Vector3
		return if c < 0 then P0 + V_IN * c else P0 + V_OUT * c
	end
	local function segDist(a: Vector3, b: Vector3, p: Vector3): number
		local ab = b - a
		local l2 = ab:Dot(ab)
		local u = if l2 > 0 then math.clamp((p - a):Dot(ab) / l2, 0, 1) else 0
		return (a + ab * u - p).Magnitude
	end
	local function echoFly(
		delay0: number,
		lateness: number,
		fps: number,
		mode: string,
		limitOverride: number?
	)
		local dt = 1 / fps
		local t = -0.3 + 0.37 * dt -- frames not aligned with the contact
		local delay = delay0
		local echoed, kept, to = false, false, 0
		local offset: Vector3? = nil
		local prevPos: Vector3? = nil
		local prevClock: number? = nil
		local prevOnPath = false
		local nearest, worstRate, backwards = math.huge, 0, false
		local finalGap, finalDelay = math.huge, delay
		while t <= 0.6 do
			if not echoed and t >= lateness then
				echoed = true
				-- spectator: no root -> limit = the look-back (BallRenderer's limitFor with maxBack max(cap, delay))
				local limit = limitOverride or math.max(BallTimebase.cap(lateness, MAX), delay)
				if mode == "echo" then
					delay, kept = BallTimebase.echo(delay, lateness, limit, MAX)
					to = BallTimebase.adopt(lateness, limit, MAX)
				else
					delay = BallTimebase.adopt(lateness, limit, MAX)
				end
				if not kept then
					-- the R-072 catch-up offset from where the ball was drawn (pathPos) at the arrival's drawn clock
					offset = Reconcile.offsetFrom(
						prevPos or pathAt(-delay0),
						pathAt(math.max(lateness - delay, 0))
					)
				end
			end
			if kept and t - delay >= 0 then
				delay = BallTimebase.settle(delay, to, RATE, dt)
			end
			local clock = t - delay
			local pos, onPath
			if echoed and not kept then
				local off = Reconcile.offsetAt(offset :: Vector3, t - lateness, B.ReconcileTime)
				pos = pathAt(math.max(clock, 0)) + off
				onPath = off.Magnitude < 1e-9 and clock >= 0
			else
				pos, onPath = pathAt(clock), true
			end
			if prevPos and prevClock then
				local d
				if onPath and prevOnPath then
					d = math.huge
					local n = 40
					for i = 0, n do
						d = math.min(d, (pathAt(prevClock + (clock - prevClock) * i / n) - P0).Magnitude)
					end
				else
					d = segDist(prevPos, pos, P0)
				end
				nearest = math.min(nearest, d)
				if echoed then
					worstRate = math.max(worstRate, (clock - prevClock) / dt)
				end
				backwards = backwards or clock < prevClock - 1e-12
			end
			prevPos, prevClock, prevOnPath = pos, clock, onPath
			finalGap, finalDelay = (pos - pathAt(clock)).Magnitude, delay
			t += dt
		end
		return {
			nearest = nearest,
			kept = kept,
			rate = worstRate,
			backwards = backwards,
			gap = finalGap,
			delay = finalDelay,
		}
	end

	test(
		"T-232 echo: kept when the drawn clock is at / before the contact and out of reach; else adopt",
		function()
			-- behind the contact, spectator: kept
			local d, k = BallTimebase.echo(0.07, 0.02, 1, MAX)
			expect.equal(d, 0.07)
			expect.equal(k, true)
			d, k = BallTimebase.echo(0.04, 0.04, 1, MAX) -- at the contact on arrival
			expect.equal(k, true)
			expect.equal(d, 0.04)
			-- past the contact (delay < lateness): today's adopt
			d, k = BallTimebase.echo(0.02, 0.05, 1, MAX)
			expect.equal(k, false)
			expect.equal(d, BallTimebase.adopt(0.05, 1, MAX))
			-- own reach: the limit is under the delay -> today's adopt (A-195 (b): no faster catch-up near us)
			for _, lim in { 0, 0.01, 0.03, 0.069 } do
				d, k = BallTimebase.echo(0.07, 0.02, lim, MAX)
				expect.equal(k, false, `limit {lim}`)
				expect.equal(d, BallTimebase.adopt(0.02, lim, MAX), `limit {lim}: = adopt`)
			end
			-- junk
			d, k = BallTimebase.echo(0 / 0, 0.02, 1, MAX)
			expect.equal(k, false)
			d, k = BallTimebase.echo(0.07, 0 / 0, 1, MAX)
			expect.equal(k, false)
			expect.equal(d, 0)
			d, k = BallTimebase.echo(MAX + 0.1, 0.02, 10, MAX)
			expect.equal(k, false, "a delay over the max is never kept")
			-- settle: down at rate x dt to `to`, never below, never up
			expect.near(BallTimebase.settle(0.07, 0.02, RATE, 1 / 60), 0.07 - RATE / 60, 1e-12)
			expect.equal(BallTimebase.settle(0.021, 0.02, RATE, 1 / 30), 0.02)
			expect.equal(BallTimebase.settle(0.01, 0.02, RATE, 1 / 30), 0.01)
			expect.equal(BallTimebase.settle(0.05, -1, RATE, 10), 0)
			expect.equal(BallTimebase.settle(0.05, 0.02, RATE, -1), 0.05)
		end
	)

	test(
		"T-232 rows: lateness 0.02 / 0.04 x delay 0.04 / 0.07 at 30 / 60 / 144: the drawn ball passes p0, settles, on the path",
		function()
			for _, fps in { 30, 60, 144 } do
				for _, lateness in { 0.02, 0.04 } do
					for _, delay0 in { 0.04, 0.07 } do
						local r = echoFly(delay0, lateness, fps, "echo")
						local label = `fps {fps} lateness {lateness} delay {delay0}`
						expect.truthy(r.kept, `{label}: kept`)
						expect.truthy(r.nearest <= 0.3, `{label}: nearest approach to p0 {r.nearest}`)
						expect.truthy(not r.backwards, `{label}: the drawn clock never runs backwards`)
						expect.truthy(
							r.rate <= 1 + RATE + 1e-9,
							`{label}: drawn clock rate {r.rate} <= 1 + CatchUp`
						)
						expect.near(r.delay, lateness, 1e-9, `{label}: settled to the lateness`)
						expect.truthy(r.gap <= 1e-9, `{label}: back on the real path ({r.gap})`)
						print(
							string.format(
								"[T-232] %s: nearest %.3f (old adopt %.3f), clock rate <= %.3f",
								label,
								r.nearest,
								echoFly(delay0, lateness, fps, "adopt").nearest,
								r.rate
							)
						)
					end
				end
			end
		end
	)

	test("T-232 own reach: a limit under the delay draws exactly as the old adopt", function()
		for _, fps in { 30, 60, 144 } do
			local a = echoFly(0.07, 0.02, fps, "echo", 0.01)
			local b = echoFly(0.07, 0.02, fps, "adopt", 0.01)
			expect.equal(a.kept, false)
			expect.equal(a.nearest, b.nearest, `fps {fps}: identical drawn curve`)
			expect.equal(a.delay, b.delay)
		end
	end)

	test("mutation (T-232): the old adopt-at-once skips p0 (the p0 row fails)", function()
		local fails = 0
		for _, fps in { 30, 60, 144 } do
			for _, lateness in { 0.02, 0.04 } do
				for _, delay0 in { 0.04, 0.07 } do
					if echoFly(delay0, lateness, fps, "adopt").nearest > 0.3 then
						fails += 1
					end
				end
			end
		end
		expect.truthy(fails >= 10, `the old adopt misses p0 by > 0.3 on {fails} of 12 cases`)
		local src = fs.readFile("src/client/Controllers/BallRenderer.luau")
		for _, line in
			{
				"drawDelay, kept = BallTimebase.echo(drawDelay, lateness, limit, B.RemoteDrawDelayMax)",
				"track.before = wasDrawn",
				"drawDelay = BallTimebase.settle(drawDelay, e.to, Config.Ball.RemoteDrawCatchUp, stepDt)",
			}
		do
			expect.truthy(string.find(src, line, 1, true) ~= nil, `BallRenderer: {line}`)
		end
	end)
end
