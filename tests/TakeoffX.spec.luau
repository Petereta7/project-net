--!strict
-- R-245: the jump-serve take-off X judged on a root and an airborne flag from ONE instant, on both sides.
--   * TouchMath.airborneState: R-073's rule (Jumping / Freefall or FloorMaterial Air), shared by the client's carry and
--     its RootReports.
--   * TouchMath.carryTakeoffX: the server history's take-off by root HEIGHT (the interpolated root crossing the
--     standing root + Serve.TakeoffSlack), never the Humanoid state.
--   * HistoryStamp.groundedXAt: the last grounded report's X from the player's own stream.
--   * TouchMath.takeoffX: the report X only within Serve.TakeoffTrust of the history X.
--   * TouchMath.predictJumpServeFault: the client predicts a fault only past Serve.FootFaultPredictMargin.
-- Synthetic run-ups toward the net on side A (baseline x = -61): constant run speed, the root rising as the lowest
-- game jump (Jump.MinHeight 7 under g 196.2, no float near the ground), sampled at 30 / 60 / 144 fps at 3 frame phases.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local HistoryStamp = require("../src/shared/HistoryStamp")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local G = 196.2
local VY = math.sqrt(2 * G * Config.Jump.MinHeight)
local STAND_Y = TouchMath.standingRootY(2, 1) -- HipHeight 2, root 2 tall
local FPS = { 30, 60, 144 }
local PHASES = { 0, 1 / 3, 2 / 3 }
local INTERP_DELAY = 0.15 -- the server copy's interpolation lag
local EARLY_STATE = 0.2 -- the server Humanoid state flips this long before its interpolated root rises (A bf45ce0)

-- The real root at game time t of a run at `speed` launching at x = `launchX` at time 0.
local function rootAt(t: number, speed: number, launchX: number): Vector3
	local x = launchX + speed * t
	local y = if t <= 0 then STAND_Y else math.max(STAND_Y, STAND_Y + VY * t - 0.5 * G * t * t)
	return Vector3.new(x, y, 0)
end

-- The server history's carry over samples of the interpolated root (the real root `delay` late), sampled at `fps` with
-- the first sample at `phase` of a frame, from 0.5 s before the launch to 0.3 s after it (+ delay).
local function historyX(speed: number, launchX: number, fps: number, phase: number, delay: number): number?
	local dt = 1 / fps
	local carried: number? = nil
	local prev: Vector3? = nil
	local t = -0.5 + phase * dt
	while t <= 0.3 + delay do
		local pos = rootAt(t - delay, speed, launchX)
		carried = TouchMath.carryTakeoffX(carried, prev, pos, STAND_Y)
		prev = pos
		t += dt
	end
	return carried
end

-- A 60 Hz report stream (the client's own root + airborne flag at one instant) of the same run; the launch report (at
-- time 0, still on the ground) is the edge. `dropEdge` drops the first airborne report.
local function reportStream(speed: number, launchX: number, dropEdge: boolean?): HistoryStamp.State
	local s = HistoryStamp.new()
	local dt = 1 / 60
	local edgeDropped = false
	for k = -30, 18 do
		local t = k * dt
		local pos = rootAt(t, speed, launchX)
		local air = t > 0
		if air and dropEdge and not edgeDropped then
			edgeDropped = true
		else
			table.insert(s.reports, { time = t, cframe = CFrame.new(pos), airborne = air })
		end
	end
	return s
end

local L = HistoryStamp.limits(G)

-- The client's carry: per frame (fps, launch frame at 0) the state flips on the frame after the launch.
local function clientX(speed: number, launchX: number, fps: number, stateName: (number) -> string): number?
	local x: number? = nil
	local dt = 1 / fps
	for k = -30, 10 do
		local t = k * dt
		local pos = rootAt(t, speed, launchX)
		x = TouchMath.carryGroundedX(x, pos.X, TouchMath.airborneState(stateName(t), false))
	end
	return x
end

local function realState(t: number): string
	return if t > 0 then "Jumping" else "Running"
end

local function functionBody(path: string, header: string): string
	local src = fs.readFile(path)
	local a = assert(string.find(src, header, 1, true), header .. " not found")
	local b = assert(string.find(src, "\nend\n", a, true), header .. " end not found")
	return string.sub(src, a, b)
end

local function has(s: string, needle: string): boolean
	return string.find(s, needle, 1, true) ~= nil
end

return function(test: (string, () -> ()) -> ())
	test("airborneState: Jumping / Freefall or FloorMaterial Air (R-073's rule, one copy)", function()
		local rows: { { any } } = {
			{ "Jumping", false, true },
			{ "Freefall", false, true },
			{ "Running", true, true }, -- FloorMaterial Air alone
			{ "Running", false, false },
			{ "Landed", false, false },
			{ "Physics", false, false },
			{ "Seated", true, true },
		}
		for _, r in rows do
			expect.equal(TouchMath.airborneState(r[1], r[2]), r[3], `{r[1]} floorAir {r[2]}`)
		end
		expect.near(STAND_Y, Court.FLOOR_Y + 3, 1e-12, "standingRootY = floor + hip + half")
	end)

	test(
		"carryTakeoffX: the crossing X within 0.03 / 0.06 (60, 144) and 0.10 / 0.25 (30) at 6 / 16 studs/s",
		function()
			local bars = { [30] = { 0.10, 0.25 }, [60] = { 0.03, 0.06 }, [144] = { 0.03, 0.06 } }
			local launchX = -61.2
			local worst = {}
			for _, fps in FPS do
				for si, speed in { 6, 16 } do
					local w = 0
					for _, phase in PHASES do
						local x = historyX(speed, launchX, fps, phase, 0) :: number
						expect.truthy(x ~= nil, "carried")
						local err = math.abs(x - launchX)
						w = math.max(w, err)
						expect.truthy(
							err <= bars[fps][si],
							`{fps} fps {speed} studs/s phase {phase}: |X - launch| {err} <= {bars[fps][si]}`
						)
						-- the same samples 0.15 s late (interpolation): the same crossing X
						local late = historyX(speed, launchX, fps, phase, INTERP_DELAY) :: number
						expect.truthy(
							math.abs(late - launchX) <= bars[fps][si],
							`{fps} fps {speed} delayed: {late}`
						)
						if fps == 60 then -- 0.15 s is 9 whole frames at 60: exactly the same samples
							expect.near(late, x, 1e-9, `60 fps {speed} phase {phase}: delay changes nothing`)
						end
					end
					table.insert(worst, string.format("%d fps %d st/s %.3f", fps, speed, w))
				end
			end
			print("[R-245] carryTakeoffX worst |X - launch|: " .. table.concat(worst, ", "))
		end
	)

	test("carryTakeoffX: grounded / crossing / carried / non-finite", function()
		local slack = Config.Serve.TakeoffSlack
		local line = STAND_Y + slack
		expect.equal(
			TouchMath.carryTakeoffX(nil, nil, Vector3.new(-62, STAND_Y, 0), STAND_Y),
			-62,
			"grounded"
		)
		expect.equal(
			TouchMath.carryTakeoffX(nil, nil, Vector3.new(-62, line - 1e-4, 0), STAND_Y),
			-62,
			"just on the line"
		)
		expect.near(
			TouchMath.carryTakeoffX(
				-63,
				Vector3.new(-62, line - 0.1, 0),
				Vector3.new(-61, line + 0.3, 0),
				STAND_Y
			) :: number,
			-61.75,
			1e-4,
			"crossing a quarter of the way"
		)
		expect.equal(
			TouchMath.carryTakeoffX(
				-62,
				Vector3.new(-61, line + 1, 0),
				Vector3.new(-60, line + 2, 0),
				STAND_Y
			),
			-62,
			"in the air: carried"
		)
		expect.equal(
			TouchMath.carryTakeoffX(nil, nil, Vector3.new(-60, line + 1, 0), STAND_Y),
			nil,
			"never grounded"
		)
		local NAN = 0 / 0
		expect.equal(TouchMath.carryTakeoffX(-62, nil, Vector3.new(NAN, STAND_Y, 0), STAND_Y), -62, "NaN X")
		expect.equal(TouchMath.carryTakeoffX(-62, nil, Vector3.new(-60, math.huge, 0), STAND_Y), -62, "inf Y")
		expect.equal(TouchMath.carryTakeoffX(-62, nil, Vector3.new(-60, STAND_Y, 0), NAN), -62, "NaN standY")
		expect.equal(
			TouchMath.carryTakeoffX(-62, Vector3.new(NAN, STAND_Y, 0), Vector3.new(-60, line + 1, 0), STAND_Y),
			-62,
			"NaN previous: carried"
		)
	end)

	test("mutant: no crossing interpolation misses the 0.06 bar at 16 studs/s, 60 fps", function()
		local launchX = -61.2
		local missed = false
		for _, phase in PHASES do
			local dt = 1 / 60
			local carried: number? = nil
			local t = -0.5 + phase * dt
			while t <= 0.3 do
				local pos = rootAt(t, 16, launchX)
				-- mutant: grounded samples only (no crossing)
				carried = if pos.Y <= STAND_Y + Config.Serve.TakeoffSlack then pos.X else carried
				t += dt
			end
			if math.abs((carried :: number) - launchX) > 0.06 then
				missed = true
			end
		end
		expect.truthy(missed, "the no-crossing mutant misses the bar on some phase")
	end)

	test("groundedXAt: the last grounded report; dropped edge; stale / gap / no flag -> nil", function()
		local s = reportStream(16, -61.2)
		expect.near(HistoryStamp.groundedXAt(s, 0.2, L) :: number, -61.2, 1e-4, "the launch report's X")
		expect.near(HistoryStamp.groundedXAt(s, 0, L) :: number, -61.2, 1e-4, "at the launch")
		expect.near(
			HistoryStamp.groundedXAt(s, -0.045, L) :: number,
			-61.2 - 16 * 3 / 60,
			1e-4,
			"before the launch: the newest report at or before t"
		)
		local d = reportStream(16, -61.2, true)
		expect.near(
			HistoryStamp.groundedXAt(d, 0.2, L) :: number,
			-61.2,
			1e-4,
			"dropped edge: still the last grounded"
		)
		local newest = s.reports[#s.reports].time
		expect.equal(HistoryStamp.groundedXAt(s, newest + L.fresh + 0.01, L), nil, "stale stream")
		expect.near(
			HistoryStamp.groundedXAt(s, newest + L.fresh - 0.01, L) :: number,
			-61.2,
			1e-4,
			"fresh past the newest"
		)
		expect.equal(HistoryStamp.groundedXAt(s, -10, L), nil, "before the oldest")
		expect.equal(HistoryStamp.groundedXAt(HistoryStamp.new(), 0, L), nil, "no reports")
		expect.equal(HistoryStamp.groundedXAt(s, 0 / 0, L), nil, "NaN t")
		-- a gap wider than fresh between the launch and the newest airborne report: nil
		local g = HistoryStamp.new()
		table.insert(g.reports, { time = 0, cframe = CFrame.new(-61.2, STAND_Y, 0), airborne = false })
		table.insert(g.reports, { time = L.fresh + 0.1, cframe = CFrame.new(-56, 10, 0), airborne = true })
		expect.equal(HistoryStamp.groundedXAt(g, L.fresh + 0.15, L), nil, "a gap in the walk back")
		local n = HistoryStamp.new()
		table.insert(n.reports, { time = 0, cframe = CFrame.new(-61.2, STAND_Y, 0) })
		expect.equal(HistoryStamp.groundedXAt(n, 0.01, L), nil, "no flag")
		-- all airborne
		local a = HistoryStamp.new()
		table.insert(a.reports, { time = 0, cframe = CFrame.new(-60, 9, 0), airborne = true })
		expect.equal(HistoryStamp.groundedXAt(a, 0.01, L), nil, "never grounded in the stream")
	end)

	test("takeoffX: the report only within Serve.TakeoffTrust of the history X", function()
		local trust = Config.Serve.TakeoffTrust
		expect.equal(trust, 1.0, "Config")
		expect.equal(TouchMath.takeoffX(-61.03, -60.98, trust), -61.03, "close: the report")
		expect.equal(TouchMath.takeoffX(-61.0, -60.0, trust), -61.0, "exactly trust: the report")
		expect.equal(TouchMath.takeoffX(-62.2, -61.0, trust), -61.0, "forged 1.2 back: the history")
		expect.equal(TouchMath.takeoffX(nil, -60.9, trust), -60.9, "no report: the history")
		expect.equal(TouchMath.takeoffX(-61.5, nil, trust), nil, "no history: nil (a fault)")
		expect.equal(TouchMath.takeoffX(0 / 0, -60.9, trust), -60.9, "NaN report: the history")
		-- mutant: no trust guard -> the forged row is accepted behind the line
		local function noGuard(r: number?, h: number?): number?
			return r or h
		end
		expect.truthy(
			TouchMath.jumpServeFootFault(noGuard(-62.2, -60.7), "A") == nil
				and TouchMath.jumpServeFootFault(TouchMath.takeoffX(-62.2, -60.7, trust), "A")
					== "foot_fault",
			"the forged-report row: guarded faults, unguarded accepts"
		)
	end)

	test("A's fixtures (bf45ce0) through jumpServeFootFault on the server and client paths", function()
		local fixtures: { { any } } = {
			{ -60.76, "foot_fault" }, -- run 1
			{ -61.03, nil }, -- run 2
			{ -59.51, "foot_fault" }, -- run 3
			{ -61.00, nil }, -- behindBaseline: |x| >= 61
		}
		for _, f in fixtures do
			local launchX, want = f[1], f[2]
			for _, fps in FPS do
				local history = historyX(16, launchX, fps, 0, INTERP_DELAY)
				local report = HistoryStamp.groundedXAt(reportStream(16, launchX), 0.3, L)
				local server = TouchMath.takeoffX(report, history, Config.Serve.TakeoffTrust)
				expect.equal(
					TouchMath.jumpServeFootFault(server, "A"),
					want,
					`server launch {launchX} @ {fps}`
				)
				local client = clientX(16, launchX, fps, realState)
				expect.equal(
					TouchMath.jumpServeFootFault(client, "A"),
					want,
					`client launch {launchX} @ {fps}`
				)
			end
		end
		-- mutant (server): the history carried on a state flag that flips 0.2 s before the interpolated rise
		do
			local launchX = -60.76 -- run 1: a fault
			local carried: number? = nil
			local dt = 1 / 60
			local t = -0.5
			while t <= 0.5 do
				local pos = rootAt(t - INTERP_DELAY, 16, launchX)
				local air = t >= INTERP_DELAY - EARLY_STATE
				carried = TouchMath.carryGroundedX(carried, pos.X, air)
				t += dt
			end
			expect.equal(
				TouchMath.jumpServeFootFault(carried, "A"),
				nil,
				"the early-state mutant accepts run 1 (so the row above kills it)"
			)
		end
		-- mutant (client): the carry on FloorMaterial only (the floor kept 2-3 frames into the flight)
		do
			local launchX = -61.03 -- run 2: legal
			local x: number? = nil
			local dt = 1 / 60
			for k = -30, 10 do
				local t = k * dt
				local floorAir = t > 2.5 * dt
				x = TouchMath.carryGroundedX(x, rootAt(t, 16, launchX).X, floorAir)
			end
			expect.equal(
				TouchMath.jumpServeFootFault(x, "A"),
				"foot_fault",
				"the FloorMaterial-only mutant faults run 2"
			)
		end
	end)

	test(
		"A-280 client prediction margin 0.05: 0.04 inside -> serve; 0.06 / 0.2 inside -> fault; mutant 0.3",
		function()
			local margin = Config.Serve.FootFaultPredictMargin
			expect.equal(margin, 0.05, "Config (A-280, was 0.3)")
			local half = Court.halfLength()
			local function rows(m: number): { [string]: string? }
				return {
					A04 = TouchMath.predictJumpServeFault(-(half - 0.04), "A", m),
					A06 = TouchMath.predictJumpServeFault(-(half - 0.06), "A", m),
					A20 = TouchMath.predictJumpServeFault(-(half - 0.2), "A", m),
					B04 = TouchMath.predictJumpServeFault(half - 0.04, "B", m),
					B06 = TouchMath.predictJumpServeFault(half - 0.06, "B", m),
					B20 = TouchMath.predictJumpServeFault(half - 0.2, "B", m),
				}
			end
			local r = rows(margin)
			expect.equal(r.A04, nil, "A 0.04 inside: serve predicted")
			expect.equal(r.A06, "foot_fault", "A 0.06 inside: fault predicted")
			expect.equal(r.A20, "foot_fault", "A 0.2 inside: fault predicted (A's N9 row)")
			expect.equal(r.B04, nil, "B 0.04 inside: serve predicted")
			expect.equal(r.B06, "foot_fault", "B 0.06 inside: fault predicted")
			expect.equal(r.B20, "foot_fault", "B 0.2 inside: fault predicted")
			-- mutant: the old 0.3 margin predicts the serve 0.2 inside (the 42.6-stud snap A measured)
			local m = rows(0.3)
			expect.equal(m.A20, nil, "mutant 0.3: A 0.2 inside predicted as a serve (fails the row above)")
			expect.equal(m.B20, nil, "mutant 0.3: B 0.2 inside predicted as a serve")
			expect.equal(TouchMath.predictJumpServeFault(-(half + 1), "A", margin), nil, "behind")
			expect.equal(TouchMath.predictJumpServeFault(nil, "A", margin), "foot_fault", "never grounded")
			expect.equal(
				TouchMath.predictJumpServeFault(-(half - 0.2), "A", 0),
				"foot_fault",
				"margin 0 = the server rule"
			)
			expect.equal(
				TouchMath.predictJumpServeFault(-(half - 0.2), "A", -1),
				"foot_fault",
				"negative margin clamps to 0"
			)
		end
	)

	test(
		"wiring: record() by height for humans, the jump serve reads GroundedXAt, the client on airborneState",
		function()
			local rec = functionBody("src/server/Services/TouchService.luau", "local function record()")
			local g = assert(string.find(rec, "groundedX = if bot", 1, true), "record: groundedX")
			local gEnd = assert(string.find(rec, "blockHeld =", g, true), "record: after groundedX")
			local groundedExpr = string.sub(rec, g, gEnd)
			expect.truthy(has(groundedExpr, "TouchMath.carryTakeoffX("), "humans by height")
			expect.truthy(
				has(groundedExpr, "TouchMath.standingRootY(humanoid.HipHeight"),
				"the standing root"
			)
			expect.truthy(has(groundedExpr, "TouchMath.carryGroundedX("), "bots keep their flag")
			expect.truthy(not has(groundedExpr, "GetState"), "no Humanoid state in the X")
			local spike = functionBody("src/server/Services/TouchService.luau", "local function spike(")
			expect.truthy(has(spike, "RootReportService:GroundedXAt(player, t)"), "the report stream at t")
			expect.truthy(
				has(spike, 'TouchMath.takeoffX(reportX, sample.groundedX, Tune.get("Serve.TakeoffTrust"))'),
				"trust"
			)
			expect.truthy(has(spike, "TouchMath.jumpServeFootFault(takeoff, side)"), "judged on the chosen X")
			expect.truthy(has(spike, "[NET] Jump serve take-off X"), "the log line")
			local rrs = functionBody(
				"src/server/Services/RootReportService.luau",
				"function RootReportService:GroundedXAt("
			)
			expect.truthy(has(rrs, "HistoryStamp.groundedXAt(state, t, limits())"), "GroundedXAt")
			local ac = fs.readFile("src/client/Controllers/ActionController.luau")
			local a =
				assert(string.find(ac, "lastGroundedX = TouchMath.carryGroundedX(", 1, true), "client carry")
			local carry = string.sub(ac, a, a + 300)
			expect.truthy(has(carry, "TouchMath.airborneState("), "client: airborneState")
			expect.truthy(has(carry, "stepHumanoid:GetState().Name"), "client: the same frame's state")
			expect.truthy(not has(carry, "airborne()"), "client: not the FloorMaterial-only probe")
			local rc = fs.readFile("src/client/Controllers/RootReportController.luau")
			expect.truthy(has(rc, "airborne = TouchMath.airborneState("), "reports: the shared rule")
			local tm = functionBody("src/shared/TouchMath.luau", "function TouchMath.servePrediction(")
			expect.truthy(
				has(
					tm,
					'TouchMath.predictJumpServeFault(lastGroundedX, side, Tune.get("Serve.FootFaultPredictMargin"))'
				),
				"margin"
			)
		end
	)
end
