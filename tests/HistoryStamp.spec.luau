--!strict
-- R-064 (A-055): HistoryStamp, a human's history stamped with the client time it describes. Interpolation at 60 / 30
-- Hz, the server fallback, malformed / out-of-order / future / too-old reports, the plausibility bounds, the trust
-- bound (a forged report is held to RootTrustDistance exactly like a touch claim), the fallback after N failures,
-- the rate window, the hitter-commit read (latest) and the Q-020 jump: the server's copy trails by 0.23 s, the
-- stamped history peaks at the client's apex.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local DiveMath = require("../src/shared/DiveMath")
local HistoryStamp = require("../src/shared/HistoryStamp")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local NAN = 0 / 0
local INF = math.huge
local G = 196.2 -- default.project.json Workspace.Gravity
local FRAME = 1 / 60
local STAND = 3

local L = HistoryStamp.limits(G)

local function at(x: number, y: number?, z: number?): CFrame
	return CFrame.new(x, y or STAND, z or 0)
end

-- A state with reports at `times` (root x = 10 * t), all offered at their own time against a server history that
-- matches them.
local function filled(times: { number }): HistoryStamp.State
	local s = HistoryStamp.new()
	for _, t in times do
		local root = at(10 * t)
		local reason = HistoryStamp.offer(s, t, root, t, { root.Position }, L)
		expect.equal(reason, nil, `report at {t}`)
	end
	return s
end

local function steps(from: number, to: number, dt: number): { number }
	local out = {}
	local t = from
	while t <= to + 1e-9 do
		table.insert(out, t)
		t += dt
	end
	return out
end

return function(test)
	test("Config: the R-064 numbers are sane", function()
		local n = Config.Net
		expect.equal(n.RootReportRate, 60, "60 Hz (human 2:40 PM)")
		expect.truthy(n.RootReportRateMargin >= 1, "margin >= 1")
		expect.truthy(L.fresh > 1 / n.RootReportRate, "fresh spans more than one report")
		expect.equal(L.fresh, n.MaxRewind, "R-073 fix 4 (A-064): fresh = MaxRewind, derived (one number)")
		expect.equal((n :: any).RootReportFresh, nil, "no duplicate RootReportFresh in Config")
		expect.truthy(L.fresh > 0.217, "Q-027: a 0.217 s old report (0.2 s one-way lag) is still fresh")
		expect.truthy(n.RootReportMaxFails >= 2, "a single bad report never drops the stream")
		expect.equal(L.ratePerWindow, 75, "60 x 1.25")
		expect.equal(Config.Dive.Distance, 21, "T-129 default")
		expect.near(
			L.maxHorizontalSpeed,
			150,
			1e-9,
			"R-172: the dive lunge's peak 2 x 21 / 0.35 = 120 (x 1.25) is the fastest sideways move"
		)
		expect.near(
			HistoryStamp.horizontalSpeed(),
			DiveMath.lungeSpeed(0),
			1e-9,
			"R-172: = DiveMath.lungeSpeed(0), the lunge's first instant"
		)
		expect.near(
			L.maxVerticalSpeed,
			math.sqrt(2 * G * 14.8) * 1.25,
			1e-9,
			"the running full jump's take-off"
		)
	end)

	test("60 Hz: rootAt interpolates between reports", function()
		local s = filled(steps(1, 1.5, FRAME))
		for _, t in { 1, 1 + FRAME / 2, 1.2, 1.2 + FRAME / 3, 1.5 } do
			local root = HistoryStamp.rootAt(s, t, L)
			expect.truthy(root ~= nil, `root at {t}`)
			expect.near((root :: CFrame).Position.X, 10 * t, 1e-6, `x at {t}`)
		end
	end)

	test("30 Hz (a client that renders 30 fps): still interpolates", function()
		local s = filled(steps(1, 1.5, 1 / 30))
		local root = HistoryStamp.rootAt(s, 1 + 1 / 60, L)
		expect.near((root :: CFrame).Position.X, 10 * (1 + 1 / 60), 1e-6, "mid-gap")
	end)

	test("no report / before the oldest / stale / gap -> nil (the server's sample)", function()
		expect.equal(HistoryStamp.rootAt(HistoryStamp.new(), 1, L), nil, "no report")
		local s = filled(steps(1, 1.2, FRAME))
		expect.equal(HistoryStamp.rootAt(s, 0.99, L), nil, "before the oldest")
		local held = HistoryStamp.rootAt(s, 1.2 + L.fresh - 0.01, L)
		expect.near((held :: CFrame).Position.X, 12, 1e-6, "held up to RootReportFresh past the newest")
		expect.equal(HistoryStamp.rootAt(s, 1.2 + L.fresh + 0.01, L), nil, "older than RootReportFresh")
		-- a 0.3 s hole in the stream (the client stalled): no interpolation across it
		local g = filled({ 1, 1 + FRAME })
		local late = at(10 * 1.35)
		expect.equal(HistoryStamp.offer(g, 1.35, late, 1.35, { late.Position }, L), nil, "after the hole")
		expect.equal(HistoryStamp.rootAt(g, 1.2, L), nil, "inside the hole")
		expect.truthy(HistoryStamp.rootAt(g, 1.35, L) ~= nil, "at the newest")
	end)

	test("Net.RootReport malformed payloads: dropped, never an error", function()
		local rows: { { name: string, value: any } } = {
			{ name = "nil", value = nil },
			{ name = "string", value = "x" },
			{ name = "number", value = 1 },
			{ name = "empty table", value = {} },
			{ name = "no root", value = { clientTime = 1 } },
			{ name = "no clientTime", value = { root = CFrame.new() } },
			{ name = "clientTime string", value = { clientTime = "1", root = CFrame.new() } },
			{ name = "clientTime NaN", value = { clientTime = NAN, root = CFrame.new() } },
			{ name = "clientTime inf", value = { clientTime = INF, root = CFrame.new() } },
			{ name = "clientTime -inf", value = { clientTime = -INF, root = CFrame.new() } },
			{ name = "root Vector3", value = { clientTime = 1, root = Vector3.zero } },
			{ name = "root table", value = { clientTime = 1, root = { 1, 2, 3 } } },
			{ name = "root NaN", value = { clientTime = 1, root = CFrame.new(NAN, 0, 0) } },
			{ name = "root inf", value = { clientTime = 1, root = CFrame.new(0, INF, 0) } },
		}
		for _, row in rows do
			local ok, t, root = pcall(HistoryStamp.parse, row.value)
			expect.truthy(ok, `{row.name}: no error`)
			expect.equal(t, nil, `{row.name}: clientTime nil`)
			expect.equal(root, nil, `{row.name}: root nil`)
		end
		local t, root = HistoryStamp.parse({ clientTime = 2, root = at(1), extra = "ignored" })
		expect.equal(t, 2, "a good payload (extra field ignored)")
		expect.truthy(root ~= nil, "root")
		-- a CFrame is float32: 1e300 becomes inf and is dropped; a far but finite root parses, and trust drops it
		expect.equal(
			(HistoryStamp.parse({ clientTime = 1, root = CFrame.new(1e300, 0, 0) })),
			nil,
			"1e300 root"
		)
		local _, far = HistoryStamp.parse({ clientTime = 1, root = CFrame.new(1e6, 0, 0) })
		local s = HistoryStamp.new()
		expect.equal(HistoryStamp.offer(s, 1, far :: CFrame, 1, { Vector3.zero }, L), "untrusted", "far root")
	end)

	test("out of order / future / too old -> dropped; small clock noise -> clamped to now", function()
		local s = filled({ 1, 1 + FRAME })
		local p = { Vector3.new(10, STAND, 0) }
		expect.equal(HistoryStamp.offer(s, 1, at(10), 1.05, p, L), "out_of_order", "older than the last")
		expect.equal(HistoryStamp.offer(s, 1 + FRAME, at(10), 1.05, p, L), "out_of_order", "same time")
		expect.equal(HistoryStamp.offer(s, 1.2, at(10), 1.1, p, L), "future", "0.1 s ahead")
		expect.equal(
			HistoryStamp.offer(s, 1.05 - 0.26, at(10), 1.05, p, L),
			"too_old",
			"older than MaxRewind"
		)
		expect.equal(HistoryStamp.offer(s, 1.08, at(10.5), 1.05, p, L), nil, "0.03 s ahead: accepted")
		expect.equal(s.reports[#s.reports].time, 1.05, "clamped to now")
		expect.equal(s.fails, 0, "time drops are not trust failures")
	end)

	test("plausibility: a 6-stud jump in 1/60 s is refused; sprint, dive lunge and take-off pass", function()
		local function step(dx: number, dy: number, dz: number): string?
			local s = filled({ 1 })
			local root = at(10 + dx, STAND + dy, dz)
			return (HistoryStamp.offer(s, 1 + FRAME, root, 1 + FRAME, { root.Position }, L))
		end
		expect.equal(step(6, 0, 0), "implausible", "6 studs sideways")
		expect.equal(step(0, 0, 6), "implausible", "6 studs along Z")
		expect.equal(step(0, 6, 0), "implausible", "6 studs up")
		expect.equal(step(0, -6, 0), "implausible", "6 studs down")
		expect.equal(step(Config.Movement.SprintSpeed * FRAME, 0, 0), nil, "a sprint step")
		expect.equal(
			step(0, 0, 2 * Config.Dive.Distance / Config.Dive.Duration * FRAME),
			nil,
			"a dive lunge step at its peak (R-172)"
		)
		expect.equal(step(0, HistoryStamp.verticalSpeed(G) * FRAME, 0), nil, "the full jump's first frame")
		-- the bounds scale with the gap: 6 studs over 0.2 s is a sprint
		local s = filled({ 1 })
		local root = at(16)
		expect.equal(HistoryStamp.offer(s, 1.2, root, 1.2, { root.Position }, L), nil, "6 studs in 0.2 s")
	end)

	test(
		"trust: a forged report is held to RootTrustDistance of the server history, like a touch claim",
		function()
			-- the server's copy is stale but consistent: standing at x = 0 for the last 0.25 s
			local server = { Vector3.new(0, STAND, 0), Vector3.new(0.1, STAND, 0) }
			local d = Config.Net.RootTrustDistance
			local s = HistoryStamp.new()
			expect.equal(
				HistoryStamp.offer(s, 1, at(13), 1, server, L),
				nil,
				"13 studs off: inside 14, as for touches"
			)
			local s2 = HistoryStamp.new()
			expect.equal(
				HistoryStamp.offer(s2, 1, at(d + 0.2), 1, server, L),
				"untrusted",
				"past RootTrustDistance"
			)
			expect.equal(
				HistoryStamp.offer(HistoryStamp.new(), 1, at(0), 1, {}, L),
				"untrusted",
				"no server history"
			)
			-- and walking a forged root away 1 plausible step at a time stops at the bound too
			local walk = HistoryStamp.new()
			local x, t, last = 0, 1, nil
			for _ = 1, 120 do
				x += Config.Movement.SprintSpeed * FRAME
				t += FRAME
				local reason = HistoryStamp.offer(walk, t, at(x), t, server, L)
				if reason then
					last = reason
					break
				end
			end
			expect.equal(last, "untrusted", "the walk is cut at the bound")
			expect.truthy(walk.reports[#walk.reports].cframe.Position.X <= d + 0.1, "never past it")
		end
	)

	test("N failures in a row -> fall back to the server root, then a trusted report re-anchors", function()
		local s = filled(steps(1, 1.1, FRAME))
		local t = 1.1
		local fell = false
		for i = 1, Config.Net.RootReportMaxFails do
			t += FRAME
			local reason, fellBack = HistoryStamp.offer(s, t, at(40), t, { Vector3.new(30, STAND, 0) }, L)
			expect.equal(reason, "implausible", `fail {i}`)
			expect.equal(fellBack, i == Config.Net.RootReportMaxFails, `fellBack on fail {i}`)
			fell = fell or fellBack
		end
		expect.truthy(fell, "fell back")
		expect.equal(#s.reports, 0, "reports cleared")
		expect.equal(HistoryStamp.rootAt(s, t, L), nil, "server root now")
		expect.equal(s.fallbacks, 1, "counted")
		t += FRAME
		expect.equal(
			HistoryStamp.offer(s, t, at(40), t, { Vector3.new(30, STAND, 0) }, L),
			nil,
			"re-anchored"
		)
		-- a single bad report between good ones resets the run
		local r = filled(steps(1, 1.1, FRAME))
		local tt = 1.1
		for _ = 1, 3 do
			for _ = 1, Config.Net.RootReportMaxFails - 1 do
				tt += FRAME
				HistoryStamp.offer(r, tt, at(40), tt, { Vector3.new(30, STAND, 0) }, L)
			end
			tt += FRAME
			expect.equal(
				HistoryStamp.offer(r, tt, at(11), tt, { Vector3.new(11, STAND, 0) }, L),
				nil,
				"good one"
			)
		end
		expect.equal(r.fallbacks, 0, "never N in a row")
	end)

	-- R-172: a real dive replayed through offer. Sprint along +X for 0.2 s, then the ease-out lunge
	-- (DiveMath.lungeOffset) and 0.2 s of rest, drawn at `fps` with reports paced by nextSend at
	-- min(fps, RootReportRate); the dive starts on a frame (phase 0) or half a frame after one (phase 0.5). The
	-- server history = the same samples (a matching copy, so only the plausibility bound can drop a report).
	-- Returns (dropped, fallbacks, reports offered).
	local function replayDive(
		fps: number,
		phase: number,
		limits: HistoryStamp.Limits
	): (number, number, number)
		local s = HistoryStamp.new()
		local sprint = Config.Movement.SprintSpeed
		local diveAt = 1 + 0.2 + phase / fps
		local lungeEnd = diveAt + Config.Dive.Duration
		local function x(t: number): number
			if t <= diveAt then
				return sprint * (t - 1)
			end
			return sprint * (diveAt - 1) + DiveMath.lungeOffset(t - diveAt)
		end
		local rate = math.min(fps, Config.Net.RootReportRate)
		local nextDue: number? = nil
		local server: { { t: number, p: Vector3 } } = {}
		local offered = 0
		local frame = 0
		while true do
			local t = 1 + frame / fps
			frame += 1
			if t > lungeEnd + 0.2 then
				break
			end
			local root = at(x(t))
			table.insert(server, { t = t, p = root.Position })
			local send
			send, nextDue = HistoryStamp.nextSend(nextDue, t, rate)
			if send then
				local positions = {}
				for _, h in server do
					if h.t >= t - limits.maxRewind then
						table.insert(positions, h.p)
					end
				end
				HistoryStamp.offer(s, t, root, t, positions, limits)
				offered += 1
			end
		end
		return s.dropped, s.fallbacks, offered
	end

	test("R-172: a sprint dive's reports all pass at 30 / 60 / 144 fps, both start phases", function()
		for _, fps in { 30, 60, 144 } do
			for _, phase in { 0, 0.5 } do
				local dropped, fallbacks, offered = replayDive(fps, phase, L)
				expect.truthy(offered >= 20, `{fps} fps phase {phase}: {offered} reports offered`)
				expect.equal(dropped, 0, `{fps} fps phase {phase}: no implausible drops`)
				expect.equal(fallbacks, 0, `{fps} fps phase {phase}: no fallback to the server root`)
			end
		end
	end)

	test("R-172 mutation: the old average-speed bound drops the dive and falls back (red)", function()
		local old = table.clone(L)
		old.maxHorizontalSpeed = math.max(
			Config.Movement.SprintSpeed,
			Config.Dive.Distance / Config.Dive.Duration
		) * Config.Net.RootReportSpeedMargin
		expect.near(old.maxHorizontalSpeed, 75, 1e-9, "the old bound (60 x 1.25)")
		local dropped, fallbacks = replayDive(60, 0, old)
		expect.truthy(
			dropped >= Config.Net.RootReportMaxFails,
			`60 Hz: {dropped} drops >= RootReportMaxFails`
		)
		expect.truthy(fallbacks >= 1, `60 Hz: {fallbacks} fallback(s)`)
	end)

	test("R-172: the bound follows a live Dive.Distance (Tune), restored after", function()
		local live = Tune.withOverrides({ ["Dive.Distance"] = 42 }, function()
			return HistoryStamp.limits(G).maxHorizontalSpeed
		end)
		expect.near(live, 300, 1e-9, "2 x 42 / 0.35 x 1.25")
		expect.near(HistoryStamp.limits(G).maxHorizontalSpeed, 150, 1e-9, "back to 150 after")
		-- and the replay at the live 42 still passes under the live bound
		local dropped, fallbacks = Tune.withOverrides({ ["Dive.Distance"] = 42 }, function()
			local d, f = replayDive(60, 0, HistoryStamp.limits(G))
			return d, f
		end)
		expect.equal(dropped, 0, "Distance 42: no drops")
		expect.equal(fallbacks, 0, "Distance 42: no fallback")
	end)

	test("rate: RootReportRate x margin per 1 s window", function()
		local s = HistoryStamp.new()
		local allowed = 0
		for i = 0, 99 do
			if HistoryStamp.allowRate(s, 10 + i * 0.005, L) then
				allowed += 1
			end
		end
		expect.equal(allowed, 75, "a 200 Hz flood: 75 in its first second")
		expect.truthy(HistoryStamp.allowRate(s, 11.01, L), "the next window")
		-- 60 Hz + 4 edges a second always fit
		local ok = HistoryStamp.new()
		local refused = 0
		for i = 0, 599 do
			if not HistoryStamp.allowRate(ok, i / 60, L) then
				refused += 1
			end
			if i % 15 == 0 and not HistoryStamp.allowRate(ok, i / 60, L) then
				refused += 1
			end
		end
		expect.equal(refused, 0, "60 Hz + edges")
	end)

	test("latest (T-090 hitter commit): the newest report carried to t, its velocity", function()
		local s = HistoryStamp.new()
		for _, t in steps(1, 1.2, FRAME) do
			local root = at(5 * t, STAND + 20 * (t - 1), 0)
			HistoryStamp.offer(s, t, root, t, { root.Position }, L)
		end
		local pos, vel = HistoryStamp.latest(s, 1.25, L)
		-- (CFrame positions are float32)
		expect.near((vel :: Vector3).X, 5, 1e-3, "vx")
		expect.near((vel :: Vector3).Y, 20, 1e-3, "vy")
		expect.near((pos :: Vector3).X, 5 * 1.25, 1e-4, "x carried 0.05 s")
		expect.near((pos :: Vector3).Y, STAND + 20 * 0.25, 1e-4, "y carried")
		expect.equal(HistoryStamp.latest(s, 1.2 + L.fresh + 0.01, L), nil, "older than fresh")
		expect.equal(HistoryStamp.latest(HistoryStamp.new(), 1, L), nil, "no report")
		local one = filled({ 1 })
		local p1, v1 = HistoryStamp.latest(one, 1.01, L)
		expect.near((p1 :: Vector3).X, 10, 1e-6, "one report: held")
		expect.equal(v1, Vector3.zero, "one report: no velocity")
	end)

	test(
		"Q-020: the server's copy peaks 0.23 s late; the stamped history peaks at the client's apex",
		function()
			-- a standing full jump: y(t) = STAND + v t - g t^2 / 2 from t = 0 (no float, enough for the timing)
			local v = math.sqrt(2 * G * Config.Jump.MaxHeight)
			local apexT = v / G
			local function y(t: number): number
				local tt = math.clamp(t, 0, 2 * apexT)
				return STAND + v * tt - G * tt * tt / 2
			end
			local LAG = 0.23
			local s = HistoryStamp.new()
			local server: { { t: number, p: Vector3 } } = {}
			local now = -0.3
			while now <= 2 * apexT + 0.3 do
				table.insert(server, { t = now, p = Vector3.new(0, y(now - LAG), 0) }) -- what record() samples
				local positions = {}
				for _, h in server do
					if h.t >= now - Config.Net.MaxRewind then
						table.insert(positions, h.p)
					end
				end
				-- the report sent one frame ago arrives now (lag 0)
				local ct = now - FRAME
				expect.equal(
					HistoryStamp.offer(s, ct, CFrame.new(0, y(ct), 0), now, positions, L),
					nil,
					`report {ct}`
				)
				now += FRAME
			end
			local bestT, bestY = 0, -math.huge
			local t = 0
			while t <= 2 * apexT do
				local root = HistoryStamp.rootAt(s, t, L)
				if root and root.Position.Y > bestY then
					bestT, bestY = t, root.Position.Y
				end
				t += FRAME / 4
			end
			expect.truthy(math.abs(bestT - apexT) <= FRAME, `stamped apex {bestT} vs client {apexT}`)
			expect.near(bestY, STAND + Config.Jump.MaxHeight, 0.05, "apex height")
		end
	)
	test(
		"client pacing (nextSend): 60 fps with jitter sends every frame; 144 fps averages <= 60; stalls don't burst",
		function()
			local function count(frameTimes: { number }): (number, number)
				local due: number? = nil
				local sent, clock = 0, 0
				for _, dt in frameTimes do
					clock += dt
					local send, nd = HistoryStamp.nextSend(due, clock, 60)
					due = nd
					if send then
						sent += 1
					end
				end
				return sent, clock
			end
			local jitter = {}
			for i = 1, 600 do
				table.insert(jitter, FRAME + (if i % 2 == 0 then 0.0012 else -0.0012))
			end
			local sent = count(jitter)
			expect.equal(sent, 600, "60 fps +-1.2 ms: every frame")
			local fast = table.create(1440, 1 / 144)
			local fastSent, fastClock = count(fast)
			expect.truthy(fastSent <= 60 * fastClock + 1, `144 fps: {fastSent} in {fastClock} s`)
			expect.truthy(fastSent >= 60 * fastClock * 0.95, "and close to 60 / s")
			local slow = table.create(300, 1 / 30)
			expect.equal((count(slow)), 300, "30 fps: every frame")
			-- a 0.5 s stall, then 60 fps: one send per frame right away, never two in a frame
			local stall = { FRAME, FRAME, 0.5 }
			for _ = 1, 60 do
				table.insert(stall, FRAME)
			end
			expect.equal((count(stall)), 63, "no burst after a stall")
			-- and at most one report per frame is ever due, so the server's 75 / s window always holds 60 + edges
		end
	)

	test(
		"T-090 part 8 hitter commit: Latest during the Q-020 jump is the client's body, not the 0.23 s-old copy",
		function()
			local v = math.sqrt(2 * G * Config.Jump.MaxHeight)
			local function y(t: number): number
				local tt = math.clamp(t, 0, 2 * v / G)
				return STAND + v * tt - G * tt * tt / 2
			end
			local s = HistoryStamp.new()
			local now = -0.3
			local g = 0.2 -- the commit, mid-rise
			while now <= g + 1e-9 do
				local ct = now - FRAME -- lag 0: one frame in flight
				HistoryStamp.offer(s, ct, CFrame.new(0, y(ct), 0), now, { Vector3.new(0, y(ct), 0) }, L)
				now += FRAME
			end
			local pos, vel = HistoryStamp.latest(s, g, L)
			expect.near((pos :: Vector3).Y, y(g), 0.2, "within 0.2 studs of the client's body at g")
			expect.truthy(math.abs(y(g - 0.23) - y(g)) > 2, "the server copy is > 2 studs off (why R-064)")
			expect.near(
				(vel :: Vector3).Y,
				v - G * (g - FRAME - 1 / 60),
				1.5,
				"rising speed (midpoint difference)"
			)
		end
	)

	-- R-172 step 2 (A-025's dive allowance for root reports): DiveMath.lungeTrustPoint, HistoryStamp.offer's lungePoint,
	-- HistoryStamp.diveStart, replayed on A's Studio scenario (19e79a9): sprint 27 studs/s for 0.7 s, then a 21-stud
	-- lunge with ~2 studs of the run's carry (A measured -33.5 -> -10.6), the root lowered to the dive height, then the
	-- recovery at rest. The server's copy is the same path delayed by `delay` (0.10 / 0.25 / 0.35 s: the trail A saw
	-- at lag 0 / 0.1), recorded at 60 Hz; reports at min(fps, 60) Hz arrive `arrival` s after their clientTime.
	test("R-172 step 2: lungeTrustPoint table (window, nil inputs)", function()
		local start = Vector3.new(-30, STAND, 8)
		local dir = Vector3.xAxis
		local d, T, R = Config.Dive.Distance, Config.Dive.Duration, Config.Net.MaxRewind
		local function x(elapsed: number): number?
			local p = DiveMath.lungeTrustPoint(elapsed, 0, dir, start)
			return if p then p.X else nil
		end
		expect.equal(x(-0.01), nil, "before the dive: none")
		expect.near(x(0) :: number, -30, 1e-9, "at the start: the start")
		expect.near(
			x(0.175) :: number,
			-30 + d * 0.75,
			1e-9,
			"half the lunge: 3/4 of the distance (ease-out)"
		)
		expect.near(x(T) :: number, -30 + d, 1e-9, "the lunge's end")
		expect.near(
			x(T + R) :: number,
			-30 + d,
			1e-9,
			"Duration + MaxRewind: still the end point (last in window)"
		)
		expect.equal(x(T + R + 0.01), nil, "past the window: none")
		local p = DiveMath.lungeTrustPoint(0.1, 0, dir, start) :: Vector3
		expect.near(p.Y, STAND, 1e-9, "the start's height")
		expect.near(p.Z, 8, 1e-9, "along the dive direction only")
		expect.equal(DiveMath.lungeTrustPoint(0.1, nil, dir, start), nil, "no dive")
		expect.equal(DiveMath.lungeTrustPoint(0.1, 0, nil, start), nil, "no direction")
		expect.equal(DiveMath.lungeTrustPoint(0.1, 0, dir, nil), nil, "no start")
		local live = Tune.withOverrides({ ["Dive.Duration"] = 0.5 }, function()
			return DiveMath.lungeTrustPoint(0.5 + R, 0, dir, start)
		end)
		expect.truthy(live ~= nil, "the window follows a live Dive.Duration")
	end)

	local RUN, RUN_FOR, CARRY = 27, 0.7, 2
	local DIVE_Y = DiveMath.diveRootY(STAND, 2)
	-- A's path with the dive pressed at diveAt: rest until 1, sprint +X, then the lunge (+ carry) at the dive height.
	local function diverAt(t: number, diveAt: number): Vector3
		if t <= 1 then
			return Vector3.new(-50, STAND, 8)
		end
		if t <= diveAt then
			return Vector3.new(-50 + RUN * (t - 1), STAND, 8)
		end
		local e = t - diveAt
		local off = DiveMath.lungeOffset(e)
		local y = if e < Config.Dive.Duration + Config.Dive.Recovery then DIVE_Y else STAND
		return Vector3.new(-50 + RUN * (diveAt - 1) + off + CARRY * off / Config.Dive.Distance, y, 8)
	end

	-- Replays A's dive through offer with the service's glue (RootReportService lungePointOf): the dive is known from
	-- its arrival, the start = HistoryStamp.diveStart(accepted report at diveAt, else the server's sample). Returns
	-- (counts by reason, fallbacks, offered).
	local function replayTrailing(
		fps: number,
		phase: number,
		delay: number,
		arrival: number,
		allowance: boolean
	): ({ [string]: number }, number, number)
		local s = HistoryStamp.new()
		local diveAt = 1 + RUN_FOR + phase / fps
		local dir = Vector3.xAxis
		local function serverCopy(tau: number): Vector3
			return diverAt(tau - delay, diveAt)
		end
		local rate = math.min(fps, Config.Net.RootReportRate)
		local nextDue: number? = nil
		local reasons: { [string]: number } = {}
		local offered = 0
		local frame = 0
		while true do
			local t = 1 + frame / fps
			frame += 1
			if t > diveAt + 1.2 then
				break
			end
			local send
			send, nextDue = HistoryStamp.nextSend(nextDue, t, rate)
			if send then
				local now = t + arrival
				local reportT = math.min(t, now)
				local positions = {}
				local k = math.ceil((reportT - L.maxRewind) * 60)
				while k / 60 <= now + 1e-9 do
					table.insert(positions, serverCopy(k / 60))
					k += 1
				end
				local lungePoint: Vector3? = nil
				if allowance and now >= diveAt + arrival then
					local start = HistoryStamp.diveStart(s, diveAt, L, serverCopy(diveAt))
					lungePoint = DiveMath.lungeTrustPoint(reportT, diveAt, dir, start)
				end
				local reason = HistoryStamp.offer(
					s,
					t,
					CFrame.new(diverAt(t, diveAt)),
					now,
					positions,
					L,
					nil,
					lungePoint
				)
				if reason then
					reasons[reason] = (reasons[reason] or 0) + 1
				end
				offered += 1
			end
		end
		return reasons, s.fallbacks, offered
	end

	local TRAILS = { { 0.10, 1 / 60 }, { 0.25, 1 / 60 }, { 0.35, 0.1 } }

	test(
		"R-172 step 2: A's sprint dive with a trailing server copy: 0 untrusted / implausible / fallbacks",
		function()
			for _, fps in { 30, 60, 144 } do
				for _, phase in { 0, 0.5 } do
					for _, trail in TRAILS do
						local delay, arrival = trail[1], trail[2]
						local label =
							`{fps} fps phase {phase} delay {delay} arrival {math.floor(arrival * 1000)} ms`
						local reasons, fallbacks, offered = replayTrailing(fps, phase, delay, arrival, true)
						expect.truthy(offered >= 40, `{label}: {offered} offered`)
						expect.equal(reasons.untrusted, nil, `{label}: untrusted`)
						expect.equal(reasons.implausible, nil, `{label}: implausible`)
						expect.equal(next(reasons), nil, `{label}: no drop of any reason`)
						expect.equal(fallbacks, 0, `{label}: no fallback`)
					end
				end
			end
		end
	)

	test(
		"R-172 step 2 mutation: no lunge point -> the trailing copy drops the dive and falls back (red)",
		function()
			for _, trail in TRAILS do
				if trail[1] >= 0.25 then
					local reasons, fallbacks = replayTrailing(60, 0, trail[1], trail[2], false)
					expect.truthy(
						(reasons.untrusted or 0) >= Config.Net.RootReportMaxFails,
						`delay {trail[1]}: untrusted {reasons.untrusted or 0} >= RootReportMaxFails`
					)
					expect.truthy(fallbacks >= 1, `delay {trail[1]}: {fallbacks} fallback(s)`)
				end
			end
		end
	)

	test("R-172 step 2: forged reports stay untrusted (sideways of the path, after the window)", function()
		local dir = Vector3.xAxis
		local start = Vector3.new(-30, STAND, 8)
		local diveAt = 5
		local function fresh(): HistoryStamp.State
			local s = HistoryStamp.new()
			-- one accepted report at the dive's start (plausibility's anchor)
			expect.equal(
				HistoryStamp.offer(s, diveAt, CFrame.new(start), diveAt, { start }, L),
				nil,
				"anchor"
			)
			return s
		end
		-- the server's copy still at the start (trailing): only the lunge point can trust a report 14+ studs on
		local server = { start }
		local e = 0.2
		local onPath = DiveMath.predictedRoot(start, dir, e)
		expect.truthy(
			(onPath - start).Magnitude > L.trustDistance,
			"the path point is past the trail's reach"
		)
		local lp = DiveMath.lungeTrustPoint(diveAt + e, diveAt, dir, start)
		local s1 = fresh()
		expect.equal(
			HistoryStamp.offer(s1, diveAt + e, CFrame.new(onPath), diveAt + e, server, L, nil, lp),
			nil,
			"on the path: trusted (and plausible: ~17.5 studs in 0.2 s < 150 x 0.2 + slack)"
		)
		local s2 = fresh()
		local sideways = onPath + Vector3.new(0, 0, 15)
		expect.equal(
			HistoryStamp.offer(s2, diveAt + e, CFrame.new(sideways), diveAt + e, server, L, nil, lp),
			"untrusted",
			"15 studs perpendicular to the path at elapsed 0.2"
		)
		-- 0.7 s after diveAt: past Duration + MaxRewind -> no lunge point -> the normal rule (the trailing copy)
		local late = diveAt + 0.7
		expect.equal(DiveMath.lungeTrustPoint(late, diveAt, dir, start), nil, "no allowance at 0.7 s")
		local s3 = fresh()
		local endPoint = DiveMath.predictedRoot(start, dir, 0.7)
		expect.equal(
			HistoryStamp.offer(s3, late, CFrame.new(endPoint), late, server, L, nil, nil),
			"untrusted",
			"on the path at 0.7 s, server copy 21 studs back: judged by the normal rule"
		)
		expect.equal(
			HistoryStamp.offer(s3, late + 0.01, CFrame.new(endPoint), late + 0.01, { endPoint }, L, nil, nil),
			nil,
			"the normal rule passes once the server copy has caught up"
		)
	end)

	test("R-172 step 2: diveStart = the accepted report at diveAt, else the server's sample", function()
		local server = Vector3.new(-40, STAND, 8)
		local empty = HistoryStamp.new()
		expect.equal(HistoryStamp.diveStart(empty, 2, L, server), server, "no report: the server's sample")
		expect.equal(HistoryStamp.diveStart(empty, 2, L, nil), nil, "no report, no history: none")
		local s = filled({ 1.9, 1.95, 2.0 })
		local p = HistoryStamp.diveStart(s, 1.95, L, server) :: Vector3
		expect.near(p.X, 19.5, 1e-9, "the accepted report at diveAt (root x = 10 t)")
		local q = HistoryStamp.diveStart(s, 1.925, L, server) :: Vector3
		expect.near(q.X, 19.25, 1e-9, "interpolated between reports")
		expect.equal(
			HistoryStamp.diveStart(s, 1.5, L, server),
			server,
			"before the oldest report: the server's sample"
		)
		local stale = HistoryStamp.diveStart(s, 2.0 + L.fresh + 0.01, L, server)
		expect.equal(stale, server, "the newest report too old for diveAt: the server's sample")
	end)

	test(
		"R-172 step 2 wiring: RootReportService passes the lunge point; TouchService injects the dive + server root",
		function()
			local function code(path: string): string
				local src = fs.readFile(path)
				src = string.gsub(src, "%-%-%[(=*)%[.-%]%1%]", "")
				return (string.gsub(src, "%-%-[^\n]*", ""))
			end
			local rr = code("src/server/Services/RootReportService.luau")
			expect.truthy(
				string.find(
					rr,
					"HistoryStamp.offer%(%s*state,%s*clientTime,%s*root,%s*now,%s*positions,%s*l,%s*flags,%s*lungePointOf%(player, state, t, l%)"
				) ~= nil,
				"offer gets lungePointOf(player, state, t = min(clientTime, now), l)"
			)
			expect.truthy(
				string.find(rr, "local t = math.min%(clientTime, now%)") ~= nil,
				"t = min(clientTime, now)"
			)
			expect.truthy(string.find(rr, "HistoryStamp.diveStart%(") ~= nil, "start = diveStart")
			expect.truthy(
				string.find(rr, "DiveMath.lungeTrustPoint%(t, diveAt, diveDir, start%)") ~= nil,
				"the point"
			)
			expect.equal(
				string.find(rr, "require%(script.Parent.PlayerStateService%)"),
				nil,
				"no require cycle"
			)
			for _, reason in { '"rate"', '"malformed"' } do
				expect.truthy(
					string.find(rr, "countDrop%(player, " .. reason .. "%)", 1) ~= nil,
					`dropReasons counts {reason}`
				)
			end
			expect.truthy(string.find(rr, "dropReasons = table.clone") ~= nil, "stats carries dropReasons")
			local ts = code("src/server/Services/TouchService.luau")
			expect.truthy(
				string.find(ts, "RootReportService:SetDiveOf%(") ~= nil,
				"TouchService injects GetDive"
			)
			expect.truthy(
				string.find(ts, "RootReportService:SetServerRootAt%(") ~= nil,
				"TouchService injects the sample"
			)
		end
	)

	-- R-175: a server placement. The player stood at OLD; at P the server moves the root to NEW (50 studs away). The
	-- client keeps reporting OLD for `stale` seconds (its move hasn't landed), then reports NEW. The server's history is
	-- OLD before P and NEW after (worst case for the stale reports once t - MaxRewind passes P).
	local OLD, NEW = Vector3.new(-20, STAND, 0), Vector3.new(30, STAND, 0)
	local P = 2
	local function serverSince(from: number): { Vector3 }
		return if from < P then { OLD, NEW } else { NEW }
	end
	-- Offer a stream at `fps` from `t0` to `t1` at `pos` (clientTime t, arriving at t + delay); counts by outcome.
	local function stream(
		s: HistoryStamp.State,
		pos: Vector3,
		t0: number,
		t1: number,
		fps: number,
		delay: number
	): { [string]: number }
		local out: { [string]: number } = {}
		for _, t in steps(t0, t1, 1 / fps) do
			local reason =
				HistoryStamp.offer(s, t, CFrame.new(pos), t + delay, serverSince(t - L.maxRewind), L)
			local key = reason or "accepted"
			out[key] = (out[key] or 0) + 1
		end
		return out
	end
	local function standing(fps: number): HistoryStamp.State
		local s = HistoryStamp.new()
		for _, t in steps(P - 0.5, P - 0.2, 1 / fps) do
			expect.equal(HistoryStamp.offer(s, t, CFrame.new(OLD), t, { OLD }, L), nil, "standing at OLD")
		end
		return s
	end

	test(
		"R-175: Config.Net.PlacementGrace covers A's 0.4 s of stale reports, under HistorySeconds",
		function()
			expect.truthy(Config.Net.PlacementGrace >= 0.4, "covers 24 stale reports at 60 Hz")
			expect.truthy(Config.Net.PlacementGrace <= Config.Net.HistorySeconds, "under the history")
			expect.equal(L.placementGrace, Config.Net.PlacementGrace, "limits carry it")
		end
	)

	test(
		"R-175: after a placement, old-spot reports are pre_placement (uncounted, 0 fallbacks); the new spot is accepted",
		function()
			for _, fps in { 30, 60, 144 } do
				for _, stale in { 0.1, 0.25, 0.4, 0.5 } do -- stale + delay <= PlacementGrace
					for _, delay in { 0, 0.1 } do
						local tag = `{fps} fps, stale {stale}, delay {delay}`
						local s = standing(fps)
						HistoryStamp.place(s, CFrame.new(NEW), P, { OLD })
						expect.equal(#s.reports, 1, `{tag}: one seed report`)
						local seed = HistoryStamp.rootAt(s, P, L)
						expect.vecNear((seed :: CFrame).Position, NEW, 1e-9, `{tag}: rootAt = placed root`)
						-- reports stamped before P still in flight at the placement (arrive after it)
						if delay > 0 then
							local before = stream(s, OLD, P - delay + 1e-3, P - 1e-3, fps, delay)
							expect.equal(before.untrusted, nil, `{tag}: in-flight reports not untrusted`)
							expect.truthy((before.pre_placement or 0) > 0, `{tag}: in-flight = pre_placement`)
						end
						local old = stream(s, OLD, P + 1e-3, P + stale, fps, delay)
						expect.truthy(
							(old.pre_placement or 0) > 0,
							`{tag}: stale reports dropped as pre_placement`
						)
						expect.equal(old.untrusted, nil, `{tag}: none untrusted`)
						expect.equal(old.implausible, nil, `{tag}: none implausible`)
						expect.equal(old.accepted, nil, `{tag}: none accepted`)
						expect.equal(s.fails, 0, `{tag}: no failures`)
						expect.equal(s.fallbacks, 0, `{tag}: 0 fallbacks`)
						local mid = HistoryStamp.rootAt(s, P + math.min(stale, L.fresh), L)
						expect.vecNear(
							(mid :: CFrame).Position,
							NEW,
							1e-9,
							`{tag}: the placed root meanwhile`
						)
						local t0, t1 = P + stale + 1 / fps, P + stale + 0.3
						local new = stream(s, NEW, t0, t1, fps, delay)
						expect.equal(new.accepted, #steps(t0, t1, 1 / fps), `{tag}: NEW accepted`)
						expect.equal(s.placement, nil, `{tag}: grace closed by the first accepted report`)
						expect.equal(s.fallbacks, 0, `{tag}: still 0 fallbacks`)
					end
				end
			end
		end
	)

	test(
		"R-175: forged old-spot reports after the move landed (one RTT) or after the grace stay untrusted",
		function()
			-- the move landed: the client reported NEW at P + 0.2 (= one RTT at lag 0.1); an OLD report after it is forged
			local s = standing(60)
			HistoryStamp.place(s, CFrame.new(NEW), P, { OLD })
			for _, t in steps(P + FRAME, P + 0.2 - FRAME, FRAME) do -- the server copy at NEW at once (A's row)
				expect.equal(
					HistoryStamp.offer(s, t, CFrame.new(OLD), t, { NEW }, L),
					"pre_placement",
					"stale OLD"
				)
			end
			expect.equal(s.fallbacks, 0, "0 fallbacks")
			expect.equal(
				HistoryStamp.offer(s, P + 0.2, CFrame.new(NEW), P + 0.2, { NEW }, L),
				nil,
				"NEW at P + RTT"
			)
			local t = P + 0.2 + FRAME
			expect.equal(
				HistoryStamp.offer(s, t, CFrame.new(OLD), t, { NEW }, L),
				"untrusted",
				"forged OLD after the move"
			)
			expect.equal(s.fails, 1, "counted")
			-- no NEW report ever: OLD is forgiven only until PlacementGrace
			local g = standing(60)
			HistoryStamp.place(g, CFrame.new(NEW), P, { OLD })
			local late = P + L.placementGrace + FRAME
			expect.equal(
				HistoryStamp.offer(g, late, CFrame.new(OLD), late, { NEW }, L),
				"untrusted",
				"OLD after the grace"
			)
			expect.equal(g.fails, 1, "counted")
			expect.equal(g.placement, nil, "grace closed")
			-- within the grace, a spot that is neither OLD nor NEW is untrusted as before
			local f = standing(60)
			HistoryStamp.place(f, CFrame.new(NEW), P, { OLD })
			expect.equal(
				HistoryStamp.offer(f, P + 0.05, at(-20, STAND, 30), P + 0.05, { NEW }, L),
				"untrusted",
				"a third spot"
			)
			expect.equal(f.fails, 1, "counted")
			-- the old spots include the newest accepted report even when the caller passes none
			local n = standing(60)
			HistoryStamp.place(n, CFrame.new(NEW), P, {})
			expect.equal(
				HistoryStamp.offer(n, P + 0.05, CFrame.new(OLD), P + 0.05, { NEW }, L),
				"pre_placement",
				"newest report = an old spot"
			)
			-- a respawn (reset) ends the grace
			HistoryStamp.reset(n)
			expect.equal(n.placement, nil, "reset clears the grace")
		end
	)

	test("R-175 pure table: prePlacement", function()
		local pl: HistoryStamp.Placement = { at = P, root = NEW, oldSpots = { OLD } }
		local d = L.trustDistance
		local grace = L.placementGrace
		local rows: { { any } } = {
			{ "stamped before P, at NEW", P - 0.01, NEW, P, true },
			{ "stamped before P, after the grace", P - 0.01, OLD, P + grace + 1, true },
			{ "OLD at P", P, OLD, P, true },
			{ "OLD at the grace's end", P + 0.1, OLD, P + grace, true },
			{ "OLD past the grace", P + 0.1, OLD, P + grace + 1e-3, false },
			{ "OLD + trust distance", P + 0.1, OLD + Vector3.new(0, 0, d), P + 0.1, true },
			{ "OLD + trust distance + 0.01", P + 0.1, OLD + Vector3.new(0, 0, d + 0.01), P + 0.1, false },
			{ "NEW", P + 0.1, NEW, P + 0.1, false },
		}
		for _, r in rows do
			expect.equal(HistoryStamp.prePlacement(pl, r[2], r[3], r[4], L), r[5], r[1])
		end
		-- R-180: an old spot inside the placed root's trust distance is still an old spot (was: judged as usual -> counted)
		local near: HistoryStamp.Placement =
			{ at = P, root = OLD + Vector3.new(d / 2, 0, 0), oldSpots = { OLD } }
		expect.equal(
			HistoryStamp.prePlacement(near, P + 0.1, OLD, P + 0.1, L),
			true,
			"R-180: OLD near the placed root"
		)
	end)

	-- R-180: a placement shorter than RootTrustDistance (A's R-175 row: the set-end swap by the net, 5.8 studs; a 6.6-stud
	-- auto position). The stale old-spot reports must be pre_placement too, not reach `plausible` from the placed-root seed.
	local function shortMove(dist: number): (Vector3, Vector3)
		return Vector3.new(-dist / 2, STAND, 0), Vector3.new(dist / 2, STAND, 0)
	end
	-- k = 1..24 stale reports at `from` stamped P + k/60 (0.02-0.4 s of lag), arriving `delay` later; the server
	-- history holds both spots (A's row: the server copy still has the old spot). Counts by outcome.
	local function staleRun(
		s: HistoryStamp.State,
		from: Vector3,
		to: Vector3,
		delay: number
	): { [string]: number }
		local out: { [string]: number } = {}
		for k = 1, 24 do
			local t = P + k / 60
			local key = HistoryStamp.offer(s, t, CFrame.new(from), t + delay, { from, to }, L) or "accepted"
			out[key] = (out[key] or 0) + 1
			out.peakFails = math.max(out.peakFails or 0, s.fails)
		end
		return out
	end
	local function placedShort(dist: number): (HistoryStamp.State, Vector3, Vector3)
		local from, to = shortMove(dist)
		local s = HistoryStamp.new()
		for _, t in steps(P - 0.5, P - 0.2, FRAME) do
			expect.equal(
				HistoryStamp.offer(s, t, CFrame.new(from), t, { from }, L),
				nil,
				"standing at the old spot"
			)
		end
		HistoryStamp.place(s, CFrame.new(to), P, { from })
		return s, from, to
	end

	test(
		"R-180: short placements (6 / 3 studs): every stale old-spot report is pre_placement, 0 counted",
		function()
			expect.truthy(6 < L.trustDistance, "6 studs is inside the trust radius (the case R-175 missed)")
			for _, dist in { 6, 3 } do
				for _, delay in { 0, 0.1 } do
					local tag = `{dist} studs, delay {delay}`
					local s, from, to = placedShort(dist)
					local out = staleRun(s, from, to, delay)
					expect.equal(out.pre_placement, 24, `{tag}: 24 of 24 pre_placement`)
					expect.equal(out.peakFails, 0, `{tag}: no counted drop at any point`)
					expect.equal(s.fails, 0, `{tag}: fails stays 0`)
					expect.equal(s.fallbacks, 0, `{tag}: 0 fallbacks`)
					expect.truthy(s.placement ~= nil, `{tag}: the grace is still open`)
					local t = P + 25 / 60
					expect.equal(
						HistoryStamp.offer(s, t, CFrame.new(to), t + delay, { from, to }, L),
						nil,
						`{tag}: the first report at the placed root is accepted`
					)
					expect.equal(s.placement, nil, `{tag}: and it closes the grace`)
					expect.equal(s.fallbacks, 0, `{tag}: still 0 fallbacks`)
				end
			end
		end
	)

	test(
		"R-180 pure table: the nearer spot wins inside the grace; past the grace is judged as usual",
		function()
			for _, dist in { 6, 3 } do
				local from, to = shortMove(dist)
				local pl: HistoryStamp.Placement = { at = P, root = to, oldSpots = { from } }
				local mid = (from + to) / 2
				local toward = (to - from).Unit
				local rows: { { any } } = {
					{ "old spot", P + FRAME, from, P + 0.1, true },
					{ "midpoint - 0.5 (nearer the old spot)", P + FRAME, mid - toward * 0.5, P + 0.1, true },
					{
						"midpoint + 0.5 (nearer the placed root)",
						P + FRAME,
						mid + toward * 0.5,
						P + 0.1,
						false,
					},
					{ "placed root", P + FRAME, to, P + 0.1, false },
					{ "old spot past the grace", P + FRAME, from, P + L.placementGrace + 1e-3, false },
				}
				for _, r in rows do
					expect.equal(
						HistoryStamp.prePlacement(pl, r[2], r[3], r[4], L),
						r[5],
						`{dist} studs: {r[1]}`
					)
				end
			end
		end
	)

	test("R-180: a same-spot placement (0 studs) accepts the first report", function()
		local s = HistoryStamp.new()
		for _, t in steps(P - 0.5, P - 0.2, FRAME) do
			expect.equal(HistoryStamp.offer(s, t, CFrame.new(OLD), t, { OLD }, L), nil, "standing at OLD")
		end
		HistoryStamp.place(s, CFrame.new(OLD), P, { OLD })
		local pl = s.placement :: HistoryStamp.Placement
		expect.equal(
			HistoryStamp.prePlacement(pl, P + FRAME, OLD, P + FRAME, L),
			false,
			"dOld = dRoot: not pre_placement"
		)
		local dropped = s.dropped
		expect.equal(
			HistoryStamp.offer(s, P + FRAME, CFrame.new(OLD), P + FRAME, { OLD }, L),
			nil,
			"accepted"
		)
		expect.equal(s.placement, nil, "the grace closed")
		expect.equal(s.dropped, dropped, "nothing dropped")
	end)

	test("R-180: an old-spot report after the grace is judged as if there were no placement", function()
		for _, dist in { 6, 3 } do
			for _, servers in { "both", "placed" } do
				local s, from, to = placedShort(dist)
				local ref = placedShort(dist)
				ref.placement = nil -- the same history without a grace: the ordinary judgement
				local positions = if servers == "both" then { from, to } else { to }
				local late = P + L.placementGrace + FRAME
				local got = HistoryStamp.offer(s, late, CFrame.new(from), late, positions, L)
				local want = HistoryStamp.offer(ref, late, CFrame.new(from), late, positions, L)
				expect.truthy(got ~= "pre_placement", `{dist} studs, {servers}: not forgiven after the grace`)
				expect.equal(got, want, `{dist} studs, {servers}: same verdict as without a placement`)
				expect.equal(s.fails, ref.fails, `{dist} studs, {servers}: same count`)
				expect.equal(s.placement, nil, `{dist} studs, {servers}: grace closed`)
			end
		end
		-- a forged report away from both spots inside the grace is still untrusted and counted
		local s, from, to = placedShort(6)
		expect.equal(
			HistoryStamp.offer(
				s,
				P + 0.05,
				CFrame.new(from + Vector3.new(0, 0, 30)),
				P + 0.05,
				{ from, to },
				L
			),
			"untrusted",
			"a third spot"
		)
		expect.equal(s.fails, 1, "counted")
	end)

	test(
		"R-180 mutation: the trust-radius early return leaks counted implausible drops on a 6-stud placement (red)",
		function()
			local real = HistoryStamp.prePlacement
			local function beforeR180(
				pl: HistoryStamp.Placement,
				clientTime: number,
				pos: Vector3,
				now: number,
				limits: HistoryStamp.Limits
			): boolean
				if
					clientTime >= pl.at
					and now <= pl.at + limits.placementGrace
					and (pos - pl.root).Magnitude <= limits.trustDistance
				then
					return false
				end
				return real(pl, clientTime, pos, now, limits)
			end
			HistoryStamp.prePlacement = beforeR180
			local ok, err = pcall(function()
				local s, from, to = placedShort(6)
				local out = staleRun(s, from, to, 0.1)
				expect.truthy((out.implausible or 0) > 0, `implausible {out.implausible}`)
				expect.truthy((out.pre_placement or 0) < 24, `pre_placement {out.pre_placement}`)
				expect.truthy((out.peakFails or 0) > 0, `counted: peak fails {out.peakFails}`)
			end)
			HistoryStamp.prePlacement = real
			if not ok then
				error(err, 0)
			end
		end
	)

	test(
		"R-175 mutation: the old reset-only teleport makes the stale reports untrusted and falls back (red)",
		function()
			local s = standing(60)
			HistoryStamp.reset(s) -- before R-175: PracticeService's place called Reset
			-- A's Studio row: the server copy is at NEW at once (14-24 untrusted, 2 fallbacks per placement)
			local old: { [string]: number } = {}
			for _, t in steps(P + 1e-3, P + 0.4, FRAME) do
				local key = HistoryStamp.offer(s, t, CFrame.new(OLD), t + 0.1, { NEW }, L) or "accepted"
				old[key] = (old[key] or 0) + 1
			end
			expect.truthy((old.untrusted or 0) >= 14, `untrusted {old.untrusted}`)
			expect.truthy(s.fallbacks >= 2, `fallbacks {s.fallbacks}`)
			expect.equal(old.pre_placement, nil, "no grace without place")
		end
	)

	test(
		"R-175 wiring: every server placement calls Placed with the root before the move; Reset only on respawn",
		function()
			local function code(path: string): string
				local src = fs.readFile(path)
				src = string.gsub(src, "%-%-%[(=*)%[.-%]%1%]", "")
				return (string.gsub(src, "%-%-[^\n]*", ""))
			end
			for _, path in
				{ "src/server/Services/PracticeService.luau", "src/server/Services/RoleService.luau" }
			do
				local c = code(path)
				expect.truthy(
					string.find(
						c,
						"local from = root.Position%s*character:PivotTo%([^\n]*%)%s*root.AssemblyLinearVelocity = Vector3.zero%s*RootReportService:Placed%(player, root.CFrame, [%w.]*%(%), from%)"
					) ~= nil,
					`{path}: from before PivotTo, Placed after it`
				)
				expect.equal(string.find(c, "RootReportService:Reset", 1, true), nil, `{path}: no Reset`)
			end
			local rr = code("src/server/Services/RootReportService.luau")
			expect.truthy(
				string.find(rr, "HistoryStamp.place%(state, cframe, now, if from then { from } else {}%)")
					~= nil,
				"Placed = HistoryStamp.place"
			)
			local _, resets = string.gsub(rr, "RootReportService:Reset%(player%)", "")
			expect.equal(resets, 1, "Reset only in CharacterAdded")
		end
	)

	-- R-068 #3: the per-player delay estimate. A sprint stream (root x = SPRINT x clientTime) whose reports arrive
	-- `delay` (+ a fixed +-0.02 s jitter pattern) after their clientTime, judged against a server copy that trails the
	-- client by delay + 0.23 s (the Q-020 interpolation buffer). Returns the state and the accepted count.
	-- Mutants (all red): flat MaxRewind; no noteDelay; no lower clamp; no cap; no smoothing; no age >= 0 clamp; reset
	-- clears the delay; no margin (8 of 8).
	local SPRINT = Config.Movement.SprintSpeed
	local JITTER = { 0, 0.02, -0.01, 0.015, -0.02, 0.005 }
	local function lagged(
		delay: number,
		n: number,
		s0: HistoryStamp.State?,
		c0: number?
	): (HistoryStamp.State, number)
		local s = s0 or HistoryStamp.new()
		local ok = 0
		for i = 1, n do
			local c = (c0 or 10) + i * FRAME
			local now = c + delay + JITTER[i % #JITTER + 1]
			local trail = {}
			for k = 0, 30 do -- the server samples since c - MaxRewind, each describing the client delay + 0.23 s ago
				local sAt = c - Config.Net.MaxRewind + k * FRAME
				if sAt <= now then
					table.insert(trail, Vector3.new(SPRINT * (sAt - delay - 0.23), STAND, 0))
				end
			end
			if HistoryStamp.offer(s, c, at(SPRINT * c), now, trail, L) == nil then
				ok += 1
			end
		end
		return s, ok
	end

	test("R-068 #3: Config: the delay-estimate numbers are sane", function()
		local n = Config.Net
		expect.truthy(L.maxReportAge > L.maxRewind, "the cap is above the flat MaxRewind")
		expect.truthy(
			L.maxReportAge <= n.HistorySeconds / 2,
			"the cap leaves the trust window inside the history"
		)
		expect.truthy(L.delayMargin > 0 and L.delayMargin < L.maxRewind, "margin")
		expect.truthy(L.delayGain > 0 and L.delayGain <= 1, "gain")
		expect.equal(HistoryStamp.maxAge(HistoryStamp.new(), L), L.maxRewind, "no report yet: the flat bound")
	end)

	test(
		"R-068 #3: a 0.3 s one-way player's reports are accepted; rootAt(now - MaxRewind) is the client's, not the server's",
		function()
			local s, ok = lagged(0.3, 120, nil, nil)
			expect.truthy(ok >= 114, `{ok} of 120 accepted (was 0: every one too_old)`)
			expect.equal(s.fallbacks, 0, "no fallback")
			expect.near(s.delay :: number, 0.3, 0.02, "the estimate")
			local c = 10 + 120 * FRAME
			local now = c + 0.3
			local tq = now - Config.Net.MaxRewind -- the furthest a touch rewinds (TouchMath.rewindTime)
			local r = HistoryStamp.rootAt(s, tq, L)
			expect.truthy(r ~= nil, "a reported root at now - MaxRewind")
			local err = math.abs((r :: CFrame).Position.X - SPRINT * tq)
			expect.truthy(
				err <= SPRINT * 0.05 + 1e-3,
				`held newest report: {err} studs off (sprint x 0.05 s)`
			)
			local serverErr = SPRINT * (0.3 + 0.23)
			expect.truthy(err < serverErr / 5, `the server copy would be {serverErr} studs off`)
		end
	)

	test(
		"R-068 #3: under ~0.2 s nothing changes: maxAge stays MaxRewind, a 0.26 s old report is too old",
		function()
			for _, delay in { 0, 0.05, 0.1, 0.15 } do
				local s = lagged(delay, 60, nil, nil)
				expect.equal(HistoryStamp.maxAge(s, L), L.maxRewind, `delay {delay}: flat bound`)
				local c = 10 + 61 * FRAME
				local now = c + 0.26
				expect.equal(
					HistoryStamp.offer(s, c, at(SPRINT * c), now, { Vector3.new(SPRINT * c, STAND, 0) }, L),
					"too_old",
					`delay {delay}: one 0.26 s report`
				)
			end
			-- the lower clamp: a fast player's 0.2 s straggler is still inside MaxRewind (mutation: no lower clamp -> too_old)
			local s = lagged(0, 60, nil, nil)
			local c = 10 + 61 * FRAME
			expect.equal(
				HistoryStamp.offer(s, c, at(SPRINT * c), c + 0.2, { Vector3.new(SPRINT * c, STAND, 0) }, L),
				nil,
				"a 0.2 s straggler at delay 0"
			)
		end
	)

	test(
		"R-068 #3: past RootReportMaxAge every report is dropped uncounted (no fallback), the estimate shows it",
		function()
			local s, ok = lagged(0.7, 60, nil, nil)
			expect.equal(ok, 0, "none accepted")
			expect.equal(s.fails, 0, "too_old is not a trust failure")
			expect.equal(s.fallbacks, 0, "no fallback")
			expect.truthy(
				(s.delay :: number) > L.maxReportAge,
				"the estimate is past the cap (RootReportService logs it)"
			)
			expect.equal(HistoryStamp.maxAge(s, L), L.maxReportAge, "clamped to the cap")
		end
	)

	test(
		"R-068 #3: a lag spike 0.05 -> 0.3 s is followed within ~16 reports; reset keeps the estimate",
		function()
			local s = lagged(0.05, 60, nil, nil)
			local _, ok = lagged(0.3, 60, s, 10 + 60 * FRAME)
			expect.truthy(ok >= 60 - 20, `{ok} of 60 accepted after the spike`)
			local d = s.delay
			HistoryStamp.reset(s)
			expect.equal(s.delay, d, "reset (respawn / fallback) keeps the connection's delay")
		end
	)

	test(
		"R-068 #3: one forged 0.45 s old report moves the estimate a step, not to its age (smoothing)",
		function()
			local s = lagged(0.05, 60, nil, nil)
			local before = s.delay :: number
			local c = 10 + 61 * FRAME
			expect.equal(
				HistoryStamp.offer(s, c, at(SPRINT * c), c + 0.45, { Vector3.new(SPRINT * c, STAND, 0) }, L),
				"too_old",
				"dropped: the estimate was ~0.05"
			)
			expect.near(s.delay :: number, before + L.delayGain * (0.45 - before), 1e-9, "one EWMA step")
			local f = HistoryStamp.new()
			HistoryStamp.noteDelay(f, 5.04, 5, L)
			expect.equal(f.delay, 0, "a report from the future counts as age 0")
			HistoryStamp.noteDelay(f, 4.9, 5, L)
			expect.near(f.delay :: number, L.delayGain * 0.1, 1e-9, "then one step toward 0.1")
		end
	)
end
