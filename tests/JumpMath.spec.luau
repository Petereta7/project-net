--!strict
-- JumpMath (T-036): jump float — launch height keeps the apex, air time grows. Numbers from the T-036 table.

local JumpMath = require("../src/shared/JumpMath")
local Config = require("../src/shared/Config")
local expect = require("./expect")

local G = 196.2
local W = 12
local C = 0.5

return function(test)
	test("floatExtraHeight = w²/(2g) · c/(1−c)", function()
		expect.near(JumpMath.floatExtraHeight(G, W, C), 0.36697, 1e-4)
		expect.equal(JumpMath.floatExtraHeight(G, W, 0), 0)
		expect.equal(JumpMath.floatExtraHeight(G, 0, C), 0)
	end)

	test("launchHeight lowers full and tap jumps by the extra rise", function()
		expect.near(JumpMath.launchHeight(7, G, W, C), 6.6330, 1e-4)
		expect.near(JumpMath.launchHeight(3, G, W, C), 2.6330, 1e-4)
	end)

	test("airTime: 0.642 s full, 0.450 s tap", function()
		expect.near(JumpMath.airTime(7, G, W, C), 0.6424, 1e-3)
		expect.near(JumpMath.airTime(3, G, W, C), 0.4500, 1e-3)
	end)

	test("no float (c = 0 or w = 0) leaves the jump unchanged", function()
		expect.equal(JumpMath.launchHeight(7, G, W, 0), 7)
		expect.equal(JumpMath.launchHeight(7, G, 0, C), 7)
		expect.near(JumpMath.airTime(7, G, W, 0), 0.5342, 1e-3)
	end)

	test("whole jump inside the window: launch = target · (1 − c)", function()
		expect.near(JumpMath.launchHeight(0.2, G, W, C), 0.1, 1e-9)
	end)

	test("launchHeight is continuous at the window boundary", function()
		local hw = W * W / (2 * G)
		local edge = hw / (1 - C)
		expect.near(JumpMath.launchHeight(edge + 1e-9, G, W, C), JumpMath.launchHeight(edge, G, W, C), 1e-6)
	end)

	test("numerical: integrating the floated jump from the launch speed reaches the target apex", function()
		for _, target in { 7, 3, 0.2 } do
			local v = math.sqrt(2 * G * JumpMath.launchHeight(target, G, W, C))
			local y = 0
			local dt = 1e-4
			local t = 0
			while v > 0 do
				local g = if math.abs(v) < W then G * (1 - C) else G
				y += v * dt - 0.5 * g * dt * dt
				v -= g * dt
				t += dt
			end
			expect.near(y, target, 0.01, `apex for target {target}`)
			expect.near(2 * t, JumpMath.airTime(target, G, W, C), 0.002, `air time for target {target}`)
		end
	end)

	test("T-038 windowFromTime(0.245, 196.2, 0.5) = 12.01725; time path keeps apex and air times", function()
		local w = JumpMath.windowFromTime(0.245, G, C)
		expect.near(w, 12.01725, 1e-5)
		expect.near(JumpMath.airTime(7, G, w, C), 0.6425, 1e-3, "full")
		expect.near(JumpMath.airTime(3, G, w, C), 0.4501, 1e-3, "tap")
		expect.near(
			JumpMath.launchHeight(7, G, w, C) + JumpMath.floatExtraHeight(G, w, C),
			7,
			1e-9,
			"apex full"
		)
		expect.near(
			JumpMath.launchHeight(3, G, w, C) + JumpMath.floatExtraHeight(G, w, C),
			3,
			1e-9,
			"apex tap"
		)
		expect.equal(JumpMath.windowFromTime(0, G, C), 0)
		expect.equal(JumpMath.windowFromTime(0.245, G, 0), 0.245 * G / 2)
	end)

	test("T-038 the window really floats for FloatTime (up and down through the apex)", function()
		local w = JumpMath.windowFromTime(0.4, G, C)
		expect.near(2 * w / (G * (1 - C)), 0.4, 1e-12)
	end)

	-- T-241 (human 2:10 + 9:48 + 9:56 AM Dec 7, trimmed video, exact): standing full 1.000 s, running full 1.100 s of air.
	-- FloatTime 1.12 keeps every jump inside its window, so each kind's cut is solved in closed form (1 - c = 8 apex /
	-- (g air^2)); the running jump has its own cut (one shared float locks the ratio at sqrt(14.8 / 13) = 1.067).
	local function cutOf(running: boolean): number
		return if running then Config.Jump.RunFloatGravityCut else Config.Jump.FloatGravityCut
	end
	local function hang(apex: number, running: boolean, ft: number?, cut: number?): number
		local c = cut or cutOf(running)
		local w = JumpMath.windowFromTime(ft or Config.Jump.FloatTime, G, c)
		return JumpMath.airTime(apex, G, w, c)
	end
	test(
		"T-241 / T-061 Config default FloatTime 1.12, cuts 0.469929 / 0.501268, standing full 13.000000000000039 / running full 14.8: whole jump floated, launch, v0 and air",
		function()
			expect.equal(Config.Jump.FloatTime, 1.12)
			expect.equal(Config.Jump.FloatGravityCut, 0.469929)
			expect.equal(Config.Jump.RunFloatGravityCut, 0.501268)
			expect.equal(Config.Jump.MaxHeight, 13.000000000000039) -- T-061: the literal, exactly
			expect.equal(Config.Jump.RunMaxHeight, 14.8)
			for _, k in
				{
					{
						run = false,
						apex = Config.Jump.MaxHeight,
						launch = 6.8909,
						v0 = 52.0000,
						air = 1.0000,
					},
					{
						run = true,
						apex = Config.Jump.RunMaxHeight,
						launch = 7.3812,
						v0 = 53.8182,
						air = 1.1000,
					},
				}
			do
				local c = cutOf(k.run)
				local w = JumpMath.windowFromTime(Config.Jump.FloatTime, G, c)
				-- the whole-jump-inside-window threshold hw / (1 - c): the full jump is below it (launch = apex x (1 - c))
				local edge = w * w / (2 * G) / (1 - c)
				expect.truthy(k.apex < edge, `full jump inside the window (run {k.run}: edge {edge})`)
				local L = JumpMath.launchHeight(k.apex, G, w, c)
				expect.near(L, k.launch, 1e-3, `launch (run {k.run})`)
				expect.near(L, k.apex * (1 - c), 1e-9, `whole-jump float (run {k.run})`)
				expect.near(math.sqrt(2 * G * L), k.v0, 1e-3, `v0 (run {k.run})`)
				expect.near(JumpMath.airTime(k.apex, G, w, c), k.air, 1e-4, `air (run {k.run})`)
				expect.near(
					JumpMath.launchHeight(edge + 1e-9, G, w, c),
					JumpMath.launchHeight(edge, G, w, c),
					1e-6,
					"continuous"
				)
				-- numerical integration still reaches the apex
				local v = math.sqrt(2 * G * L)
				local y = 0
				local dt = 1e-4
				while v > 0 do
					local g = if math.abs(v) < w then G * (1 - c) else G
					y += v * dt - 0.5 * g * dt * dt
					v -= g * dt
				end
				expect.near(y, k.apex, 0.01, `apex for target {k.apex}`)
			end
		end
	)

	test(
		"T-241 human hang exact: standing full 1.000 +-0.005 s, running full 1.100 +-0.005 s (JumpMath.airTime)",
		function()
			expect.near(hang(Config.Jump.MaxHeight, false), 1.000, 0.005, "standing full air")
			expect.near(hang(Config.Jump.RunMaxHeight, true), 1.100, 0.005, "running full air")
			-- solved, not fitted: within 1e-5 (the cuts are rounded to 6 decimals)
			expect.near(hang(Config.Jump.MaxHeight, false), 1.000, 1e-5, "standing full air (solve)")
			expect.near(hang(Config.Jump.RunMaxHeight, true), 1.100, 1e-5, "running full air (solve)")
			-- taps (report only, STATUS): standing 0.734 s, running 0.858 s
			expect.near(hang(Config.Jump.MinHeight, false), 0.7338, 1e-3, "standing tap")
			expect.near(hang(Config.Jump.RunMinHeight, true), 0.8578, 1e-3, "running tap")
			-- the jump kind picks the float: JumpMath.floatOf / gravityOf
			local w, c = JumpMath.floatOf(true, 1.12, G, 0.4, 0.6)
			expect.equal(c, 0.6)
			expect.near(w, 1.12 * G * 0.4 / 2, 1e-12)
			local w2, c2 = JumpMath.floatOf(nil, 1.12, G, 0.4, 0.6)
			expect.equal(c2, 0.4)
			expect.near(w2, 1.12 * G * 0.6 / 2, 1e-12)
			local gp = JumpMath.gravityOf(1.12, G, 0.4, 0.6)
			expect.equal(gp.c, 0.4)
			expect.equal(gp.rc, 0.6)
			expect.near(gp.w, w2, 1e-12)
			expect.near(gp.rw, w, 1e-12)
		end
	)

	test("T-241 mutants: T-235's shared float and an ignored running cut miss the human's hang", function()
		-- T-235's least-squares shared float (FloatTime 1.085, cut 0.487 for both): 1.017 / 1.085 s
		local s1 = hang(Config.Jump.MaxHeight, false, 1.085, 0.487)
		local r1 = hang(Config.Jump.RunMaxHeight, true, 1.085, 0.487)
		expect.near(s1, 1.0165, 1e-3)
		expect.near(r1, 1.0846, 1e-3)
		expect.truthy(
			math.abs(s1 - 1.000) > 0.005 and math.abs(r1 - 1.100) > 0.005,
			"the shared fit would pass"
		)
		-- the running jump on the standing cut (RunFloatGravityCut ignored): 1.067 s
		local r2 = hang(Config.Jump.RunMaxHeight, true, nil, Config.Jump.FloatGravityCut)
		expect.near(r2, 1.0670, 1e-3)
		expect.truthy(math.abs(r2 - 1.100) > 0.005, "an ignored running cut would pass")
		-- the old float (FloatTime 0.49, cut 0.5): 0.93 / 0.98 s
		expect.truthy(math.abs(hang(Config.Jump.MaxHeight, false, 0.49, 0.5) - 1.000) > 0.005, "old float")
	end)

	local W47 = 24.0345
	local DT = 1 / 60

	test("R-015 floatFraction: the part of the frame inside the window", function()
		expect.equal(JumpMath.floatFraction(50, W47, G, C, DT), 0)
		expect.near(JumpMath.floatFraction(W47 + G / 120, W47, G, C, DT), 0.5, 1e-9)
		expect.equal(JumpMath.floatFraction(0, W47, G, C, DT), 1)
		expect.near(JumpMath.floatFraction(-W47 + 0.40875, W47, G, C, DT), 0.25, 1e-9)
		expect.equal(JumpMath.floatFraction(-30, W47, G, C, DT), 0)
		expect.equal(JumpMath.floatFraction(-W47, W47, G, C, DT), 0)
		expect.equal(JumpMath.floatFraction(W47, W47, G, C, DT), 1)
		expect.equal(JumpMath.floatFraction(0, 0, G, C, DT), 0)
	end)

	test("R-015 launchFloatFraction catches up the gated launch frame", function()
		expect.near(JumpMath.launchFloatFraction(21.216, W47, G, C, DT), 1.86193, 1e-4)
		expect.equal(JumpMath.launchFloatFraction(43.304, W47, G, C, DT), 0)
		expect.near(JumpMath.floatCancel(C, 1.86193), 0.930965, 1e-6)
		expect.equal(JumpMath.floatCancel(C, 2), 0.99)
		expect.equal(JumpMath.floatCancel(C, 0), 0)
	end)

	-- Launch at the start of a frame; the launch frame is gated (no force); each later frame decides its force once
	-- from the velocity at its start (the first one with the catch-up) and integrates it in substeps.
	-- R-025: `excess` (studs) adds launch energy like the Humanoid's launch step; the first airborne frame then applies
	-- JumpMath.launchCorrection, as CharacterController does.
	-- T-235: the first rising step runs JumpMath.floatedLaunchCorrection (as CharacterController.stepFloat) and then
	-- floats with floatFraction; `oldGate` = the pre-T-235 path (R-025 cap only with excess + the catch-up fraction).
	local function simulate(
		target: number,
		dt: number,
		excess: number?,
		oldGate: boolean?,
		running: boolean?
	): (number, number)
		local C = cutOf(running == true) -- T-235: the Config cut (was the file's 0.5); T-241: the jump kind's
		local w = JumpMath.windowFromTime(Config.Jump.FloatTime, G, C)
		local L = JumpMath.launchHeight(target, G, w, C)
		local v = math.sqrt(2 * G * (L + (excess or 0)))
		local y, t, apex = 0, 0, 0
		local launched = false
		local frame = 0
		local SUB = 16
		while true do
			local cancel = 0
			if frame > 0 then
				if not launched then
					launched = true
					if oldGate then
						if excess then
							v = JumpMath.launchCorrection(y, 0, v, L, G)
						end
						cancel = JumpMath.floatCancel(C, JumpMath.launchFloatFraction(v, w, G, C, dt))
					else
						v = JumpMath.floatedLaunchCorrection(y, 0, v, L, G, w, C, dt)
						cancel = JumpMath.floatCancel(C, JumpMath.floatFraction(v, w, G, C, dt))
					end
				else
					cancel = JumpMath.floatCancel(C, JumpMath.floatFraction(v, w, G, C, dt))
				end
			end
			local a = -G * (1 - cancel)
			local h = dt / SUB
			for _ = 1, SUB do
				local ny = y + v * h + 0.5 * a * h * h
				local nv = v + a * h
				if nv < 0 and v >= 0 then
					apex = y + v * v / (2 * -a)
				end
				if ny <= 0 and t > 0 then
					-- landed inside this substep: y + v·s + a s²/2 = 0
					local s = (-v - math.sqrt(math.max(v * v - 2 * a * y, 0))) / a
					return apex, t + s
				end
				y, v, t = ny, nv, t + h
			end
			frame += 1
		end
	end

	test(
		"R-015 / T-241 integrator: apex and air time hold at 30 / 60 / 144 fps (human hang 1.000 / 1.100 +-0.005)",
		function()
			for _, fps in { 30, 60, 144 } do
				local dt = 1 / fps
				local apexFull, airFull = simulate(Config.Jump.RunMaxHeight, dt, nil, nil, true)
				expect.near(apexFull, 14.8, 0.05, `running full apex @ {fps}`)
				expect.near(airFull, 1.100, 0.005, `T-241 running full hang @ {fps}`)
				local apexTap, airTap = simulate(Config.Jump.MaxHeight, dt)
				-- Worst launch phase (launch at a frame start). T-235: floatedLaunchCorrection restores the gated frame's
				-- height too, so 30 fps holds 0.05 (was 0.1: the R-015 catch-up restored the speed only, STATUS R-015 / Q-007).
				expect.near(apexTap, 13.0, 0.05, `standing full apex @ {fps}`)
				expect.near(airTap, 1.000, 0.005, `T-241 standing full hang @ {fps}`)
				print(
					string.format(
						"[T-241] %d fps: standing full apex %.3f air %.4f, running full apex %.3f air %.4f",
						fps,
						apexTap,
						airTap,
						apexFull,
						airFull
					)
				)
			end
		end
	)

	test("T-241 integrator mutant: the running jump on the standing cut misses 1.100 at every fps", function()
		for _, fps in { 30, 60, 144 } do
			local _, air = simulate(Config.Jump.RunMaxHeight, 1 / fps)
			expect.truthy(math.abs(air - 1.100) > 0.005, `ignored running cut passes @ {fps}: {air}`)
		end
	end)

	-- T-061: standing vs running heights, decided at take-off.
	test(
		"T-061 / T-241 chargedLaunchHeight: standing / running x full / tap (Config defaults, each kind's float)",
		function()
			local cS, cR = cutOf(false), cutOf(true)
			local wS = JumpMath.windowFromTime(Config.Jump.FloatTime, G, cS)
			local wR = JumpMath.windowFromTime(Config.Jump.FloatTime, G, cR)
			local h = Config.Jump
			expect.equal(h.MaxHeight, 13.000000000000039)
			expect.equal(h.RunMaxHeight, 14.8)
			expect.near(JumpMath.chargedLaunchHeight(1, false, h, G, wS, cS), 6.8909, 1e-3, "standing full")
			expect.near(JumpMath.chargedLaunchHeight(1, true, h, G, wR, cR), 7.3812, 1e-3, "running full")
			-- T-064: SPIKED taps, standing 7 / sprinting 9
			expect.equal(h.MinHeight, 7)
			expect.equal(h.RunMinHeight, 9)
			expect.near(JumpMath.chargedLaunchHeight(0, false, h, G, wS, cS), 3.7105, 1e-3, "standing tap")
			expect.near(JumpMath.chargedLaunchHeight(0, true, h, G, wR, cR), 4.4886, 1e-3, "running tap")
			expect.near(JumpMath.targetHeight(0.5, false, h), (7 + 13) / 2, 1e-9, "half charge lerps")
			expect.near(JumpMath.targetHeight(2, true, h), 14.8, 1e-9, "charge clamped")
			local tapS = JumpMath.chargedLaunchHeight(0, false, h, G, wS, cS)
			local tapR = JumpMath.chargedLaunchHeight(0, true, h, G, wR, cR)
			expect.near(math.sqrt(2 * G * tapS), 38.158, 1e-2, "standing tap v0")
			expect.near(math.sqrt(2 * G * tapR), 41.968, 1e-2, "running tap v0")
			expect.near(JumpMath.airTime(h.MinHeight, G, wS, cS), 0.7338, 1e-3, "standing tap air")
			expect.near(JumpMath.airTime(h.RunMinHeight, G, wR, cR), 0.8578, 1e-3, "running tap air")
		end
	)

	test("T-064 integrator: taps 7 / 9 at 30 / 60 / 144 fps", function()
		for _, fps in { 30, 60, 144 } do
			local tol = 0.05 -- T-235: was 0.1 at 30 fps (see the R-015 row)
			local apexS = simulate(Config.Jump.MinHeight, 1 / fps)
			local apexR = simulate(Config.Jump.RunMinHeight, 1 / fps, nil, nil, true)
			expect.near(apexS, 7.0, tol, `standing tap apex @ {fps}`)
			expect.near(apexR, 9.0, tol, `running tap apex @ {fps}`)
		end
	end)

	test("T-235 floatedSpeedAt: full gravity above the window, g(1 - c) inside, 0 past the apex", function()
		local w, c = 24, 0.5
		local L = 13.3279 -- v0 72.318, above w
		local v0 = math.sqrt(2 * G * L)
		expect.near(JumpMath.floatedSpeedAt(L, 0, G, w, c), v0, 1e-9, "at take-off")
		expect.near(
			JumpMath.floatedSpeedAt(L, 2, G, w, c),
			math.sqrt(v0 * v0 - 4 * G),
			1e-9,
			"above the window"
		)
		local edge = (v0 * v0 - w * w) / (2 * G)
		expect.near(JumpMath.floatedSpeedAt(L, edge, G, w, c), w, 1e-9, "the window edge")
		expect.near(
			JumpMath.floatedSpeedAt(L, edge + 1, G, w, c),
			math.sqrt(w * w - 2 * G * (1 - c)),
			1e-9,
			"floated past the edge"
		)
		local apex = edge + w * w / (2 * G * (1 - c))
		expect.near(JumpMath.floatedSpeedAt(L, apex, G, w, c), 0, 1e-6, "the floated apex")
		expect.equal(JumpMath.floatedSpeedAt(L, apex + 1, G, w, c), 0)
		-- whole jump inside: v0^2 - 2g(1 - c) dy
		expect.near(JumpMath.floatedSpeedAt(4, 1, G, 60, c), math.sqrt(8 * G - G), 1e-9, "inside")
		expect.equal(JumpMath.floatedSpeedAt(0, 1, G, w, c), 0)
		expect.equal(JumpMath.floatedSpeedAt(4, 1, 0, w, c), 0)
	end)

	test(
		"T-235 floatedLaunchCorrection: trims excess, restores the gated frame (<= 1.5 g c dt), keeps a blocked jump",
		function()
			local c = Config.Jump.FloatGravityCut
			local w = JumpMath.windowFromTime(Config.Jump.FloatTime, G, c)
			local L = JumpMath.launchHeight(Config.Jump.MaxHeight, G, w, c)
			local v0 = math.sqrt(2 * G * L)
			local dt = 1 / 30
			local dy = v0 * dt - G * dt * dt / 2 -- the gated launch frame at full gravity
			local target = JumpMath.floatedSpeedAt(L, dy, G, w, c)
			local gated = v0 - G * dt
			expect.truthy(target > gated, "the gate took speed")
			expect.near(
				JumpMath.floatedLaunchCorrection(dy, 0, gated, L, G, w, c, dt),
				target,
				1e-12,
				"restored"
			)
			expect.near(
				JumpMath.floatedLaunchCorrection(dy, 0, target + 3, L, G, w, c, dt),
				target,
				1e-12,
				"trimmed"
			)
			expect.equal(JumpMath.floatedLaunchCorrection(dy, 0, 10, L, G, w, c, dt), 10) -- hit something: kept
			expect.equal(JumpMath.floatedLaunchCorrection(dy, 0, gated, 0, G, w, c, dt), gated)
			-- mutant: an unbounded boost would lift the blocked jump
			expect.truthy(target - 10 > 1.5 * G * c * dt, "the blocked case is past the bound")
		end
	)

	test(
		"T-235 mutant: the pre-T-235 launch path (catch-up only) loses g c dt^2 of apex at 30 fps",
		function()
			for _, target in { Config.Jump.MaxHeight, Config.Jump.RunMaxHeight } do
				local apexOld = simulate(target, 1 / 30, nil, true)
				local apexNew = simulate(target, 1 / 30)
				local loss = G * Config.Jump.FloatGravityCut / 900
				expect.near(target - apexOld, loss, 0.01, `old gate loss {target}`)
				expect.truthy(target - apexOld > 0.05, `old path would pass the 0.05 apex bar {target}`)
				expect.near(apexNew, target, 0.05, `new path {target}`)
			end
		end
	)

	test("T-061 isRunning: 19.9 stands, 20.0 runs (Config threshold)", function()
		local t = Config.Jump.RunSpeedThreshold
		expect.equal(t, 20)
		expect.equal(JumpMath.isRunning(19.9, t), false)
		expect.equal(JumpMath.isRunning(20.0, t), true)
		expect.equal(JumpMath.isRunning(Config.Movement.WalkSpeed, t), false)
		expect.equal(JumpMath.isRunning(Config.Movement.SprintSpeed, t), true)
	end)

	test("R-025 launchCorrection: trims excess, never boosts, 0 above the apex", function()
		-- L 13.3279 from y0 3.15, sampled 1.2 studs up with the sprint excess speed
		local L, y0 = 13.3279, 3.15
		local v0 = math.sqrt(2 * G * L)
		local exact = math.sqrt(v0 * v0 - 2 * G * 1.2)
		expect.near(
			JumpMath.launchCorrection(y0 + 1.2, y0, exact + 2.5, L, G),
			exact,
			1e-9,
			"excess corrected"
		)
		expect.equal(JumpMath.launchCorrection(y0 + 1.2, y0, exact - 3, L, G), exact - 3)
		expect.equal(JumpMath.launchCorrection(y0 + L + 1, y0, 20, L, G), 0)
		expect.equal(JumpMath.launchCorrection(y0, y0, 5, 0, G), 5)
	end)

	test(
		"R-025 integrator: launch excess corrected, all four jumps on target at 30 / 60 / 144 fps",
		function()
			local h = Config.Jump
			for _, fps in { 30, 60, 144 } do
				for _, case in
					{
						{ h.MinHeight, 7 },
						{ h.MaxHeight, 13 },
						{ h.RunMinHeight, 9 },
						{ h.RunMaxHeight, 14.8 },
					}
				do
					for _, excess in { 0.27, 0.61 } do
						local apex = simulate(case[1], 1 / fps, excess)
						expect.near(apex, case[2], 0.05, `apex {case[2]} excess {excess} @ {fps}`)
					end
				end
			end
		end
	)

	-- R-042: rootAt / riseAfter against the existing launch numbers (apex 7 / 3, air time 0.642 / 0.450 s).
	test("rootAt: a launch for apex 7 / 3 peaks there at airTime / 2 and is back at airTime", function()
		for _, target in { 7, 3 } do
			local v0 = math.sqrt(2 * G * JumpMath.launchHeight(target, G, W, C))
			local air = JumpMath.airTime(target, G, W, C)
			local pos = Vector3.new(1, 5, -2)
			local vel = Vector3.new(3, v0, -4)
			local top = JumpMath.rootAt(pos, vel, air / 2, G, W, C)
			expect.near(top.Y - pos.Y, target, 1e-4)
			expect.near(top.X, 1 + 3 * air / 2, 1e-5)
			expect.near(top.Z, -2 - 4 * air / 2, 1e-5)
			expect.near(JumpMath.riseAfter(v0, air, G, W, C), 0, 1e-6)
			-- timeToLand agrees: from the apex, back at the take-off height after air / 2.
			expect.near(JumpMath.timeToLand(target, 0, G, W, C), air / 2, 1e-6)
			-- Monotonic up to the apex, then down.
			expect.truthy(JumpMath.riseAfter(v0, air / 4, G, W, C) < target, "below the apex on the way up")
		end
	end)

	test("rootAt: no float = plain parabola; floorY stops the fall; g = 0 straight line", function()
		expect.near(JumpMath.riseAfter(30, 0.2, G, W, 0), 30 * 0.2 - G * 0.04 / 2, 1e-9)
		expect.near(JumpMath.riseAfter(30, 0.2, G, 0, C), 30 * 0.2 - G * 0.04 / 2, 1e-9)
		expect.near(JumpMath.riseAfter(-50, 0.1, G, W, C), -50 * 0.1 - G * 0.01 / 2, 1e-9)
		expect.equal(JumpMath.riseAfter(10, 0, G, W, C), 0)
		local landed = JumpMath.rootAt(Vector3.new(0, 4, 0), Vector3.new(0, -10, 0), 1, G, W, C, 3)
		expect.equal(landed.Y, 3)
		local below = JumpMath.rootAt(Vector3.new(0, 2, 0), Vector3.zero, 1, G, W, C, 3)
		expect.equal(below.Y, 2)
		expect.near(JumpMath.rootAt(Vector3.zero, Vector3.new(0, 5, 0), 2, 0, W, C).Y, 10, 1e-9)
	end)
	-- R-048: vyAfter continues riseAfter exactly (a rising bot's freeze velocity) and matches its derivative.
	test("vyAfter: rise split at any point = the whole rise; speed = d(rise)/dt", function()
		local G, C = 196.2, 0.5
		local W = JumpMath.windowFromTime(0.49, G, C)
		for _, v0 in { 40, 30, W, 10, 0, -10, -W - 1 } do
			for _, a in { 0, 0.01, 0.05, 0.12, 0.3, 0.6 } do
				for _, b in { 0.02, 0.1, 0.4 } do
					local whole = JumpMath.riseAfter(v0, a + b, G, W, C)
					local split = JumpMath.riseAfter(v0, a, G, W, C)
						+ JumpMath.riseAfter(JumpMath.vyAfter(v0, a, G, W, C), b, G, W, C)
					expect.near(split, whole, 1e-9, `v0 {v0} a {a} b {b}`)
				end
				local h = 1e-6
				local d = (JumpMath.riseAfter(v0, a + h, G, W, C) - JumpMath.riseAfter(v0, a, G, W, C)) / h
				expect.near(JumpMath.vyAfter(v0, a, G, W, C), d, 1e-3, `derivative v0 {v0} a {a}`)
			end
		end
		expect.equal(JumpMath.vyAfter(12, 0, G, W, C), 12)
		expect.equal(JumpMath.vyAfter(12, 1, 0, W, C), 12)
	end)

	-- Mutation rows (STANDBY, handbook 04): a sweep of 96 hand-written mutants of src/shared/JumpMath.luau against every
	-- fast spec that requires it (JumpMath, AimCommit, AttackProbe, BlockGlide, BotBrain, BotDriver, BotStillpoint, Flight,
	-- RunAttack, SpikeArm, SpikeFit, StillpointAccuracy, StillpointBlock): 28 killed by the older rows, 42 by the rows
	-- below, 26 equivalent (no input a caller can give tells them apart):
	--   launchHeight: `c <= 0` gate dropped (c 0 gives target - 0 or target · 1 either way); `w <= 0` gate dropped (the
	--   same for every target >= 0; no caller passes a negative apex); `>` -> `>=` at hw / (1 - c) (both branches give hw
	--   there). airTime: `v0 > w` -> `>=` (both give w / (g(1 - c)) at v0 = w); the launch-height floor (negative only for
	--   a negative target). floatFraction: `vy > -w` -> `>=` (inside gives min(1, 0) = 0 at vy = -w).
	--   timeToLand: `vy <= 0` -> `< 0` and `h <= 0` -> `< 0` in the early return (the phase walk returns 0 too: tau 0 at
	--   h 0, never back otherwise); phase 1 `>=` -> `>` and phase 2 `>` -> `>=` (a zero-length phase whose root is past it);
	--   the dur floor (an active phase never has vy below its vEnd); tau `>= 0` -> `> 0`, `<= dur` -> `< dur` and no tau
	--   floor (a crossing at a phase end is found at tau 0 of the next; with c > 0 a root that never climbs back in phase
	--   2 has a negative discriminant in phase 3 too).
	--   riseAfter / vyAfter (x2 each): `step <= 0` -> `< 0` (every phase lasts > 0 s; w 0 with vy 0 takes the full-g
	--   branch since 0 > -0 is false); `dt <= 0` -> `< 0` (dt 0 gives 0 / vy either way); `g <= 0` -> `< 0` (g 0 walks the
	--   phases with a = 0: no change, the same answer); no w floor (w < 0 leaves the inside band (-w, w) empty: full g).
	--   carry: `accel <= 0` -> `< 0` (accel 0 makes stopIn infinite: hvel kept); `tau <= hold` -> `<` (d 0 gives the
	--   same). steer: the tau floor (a negative tau never enters the loop); the exact snap to the target (equal up to
	--   rounding).
	local function vnear(a: Vector3, b: Vector3, tol: number, what: string)
		expect.near(a.X, b.X, tol, what .. " X")
		expect.near(a.Y, b.Y, tol, what .. " Y")
		expect.near(a.Z, b.Z, tol, what .. " Z")
	end

	test("mutation: a cut past MAX_CUT is clamped to 0.99 in every function that takes c", function()
		local w = 10
		expect.near(JumpMath.windowFromTime(1, G, 2), G * 0.01 / 2, 1e-12, "windowFromTime")
		expect.near(JumpMath.floatExtraHeight(G, w, 2), JumpMath.floatExtraHeight(G, w, 0.99), 1e-9, "extra")
		expect.near(JumpMath.floatExtraHeight(G, w, 2), w * w / (2 * G) * 99, 1e-9, "extra value")
		expect.near(JumpMath.launchHeight(70, G, w, 2), JumpMath.launchHeight(70, G, w, 0.99), 1e-9, "launch")
		-- below hw / 0.01 = 25.5 the whole jump floats; an unclamped c 2 would put the edge at -0.25.
		expect.near(JumpMath.launchHeight(10, G, w, 2), 10 * 0.01, 1e-12, "launch inside the window")
		expect.near(JumpMath.airTime(70, G, w, 2), JumpMath.airTime(70, G, w, 0.99), 1e-9, "air")
		expect.near(
			JumpMath.floatFraction(0, W47, G, 2, DT),
			JumpMath.floatFraction(0, W47, G, 0.99, DT),
			1e-12,
			"fraction"
		)
		expect.near(
			JumpMath.floatFraction(-W47 + 0.01, W47, G, 2, DT),
			JumpMath.floatFraction(-W47 + 0.01, W47, G, 0.99, DT),
			1e-12,
			"fraction inside"
		)
		expect.near(JumpMath.floatCancel(2, 0.5), 0.495, 1e-12, "cancel")
		expect.near(
			JumpMath.timeToLand(7, 0, G, W, 2),
			JumpMath.timeToLand(7, 0, G, W, 0.99),
			1e-9,
			"timeToLand"
		)
		expect.near(
			JumpMath.riseAfter(30, 0.4, G, W, 2),
			JumpMath.riseAfter(30, 0.4, G, W, 0.99),
			1e-9,
			"rise"
		)
		expect.near(
			JumpMath.vyAfter(30, 0.4, G, W, 2),
			JumpMath.vyAfter(30, 0.4, G, W, 0.99),
			1e-9,
			"vyAfter"
		)
	end)

	test("mutation: negative T / g / speed / hold / fraction are floored at 0", function()
		expect.equal(JumpMath.windowFromTime(-1, G, C), 0)
		expect.equal(JumpMath.windowFromTime(1, -G, C), 0)
		expect.equal(JumpMath.floatCancel(C, -1), 0)
		expect.equal(JumpMath.targetHeight(-1, false, Config.Jump), Config.Jump.MinHeight)
		expect.equal(JumpMath.targetHeight(-1, true, Config.Jump), Config.Jump.RunMinHeight)
		expect.equal(JumpMath.carryTotal(-10, 0.2, 50), 0)
		expect.near(JumpMath.carryTotal(10, -0.1, 50), 1, 1e-12)
	end)

	test("mutation: no gravity (g <= 0) leaves each function's no-gravity answer, never inf / NaN", function()
		expect.equal(JumpMath.floatExtraHeight(0, W, C), 0)
		expect.equal(JumpMath.floatExtraHeight(-G, W, C), 0)
		expect.equal(JumpMath.launchHeight(7, 0, W, C), 7)
		expect.equal(JumpMath.launchHeight(7, -G, W, C), 7)
		expect.equal(JumpMath.airTime(7, 0, W, C), 0)
		expect.equal(JumpMath.floatFraction(0, W, -G, C, DT), 1)
		expect.equal(JumpMath.floatFraction(W + 1, W, -G, C, DT), 0)
		expect.equal(JumpMath.launchCorrection(1, 0, 5, 7, 0), 5)
		expect.equal(JumpMath.timeToLand(1, 5, 0, W, C), 0)
		expect.equal(JumpMath.riseAfter(5, 1, -G, W, C), 5)
		expect.equal(JumpMath.riseAfter(10, -1, 0, W, C), 0)
		expect.equal(JumpMath.vyAfter(5, 1, -G, W, C), 5)
	end)

	test("mutation: a non-positive dt counts the frame as inside / outside by |vy| < w alone", function()
		expect.equal(JumpMath.floatFraction(0, W, G, C, 0), 1)
		expect.equal(JumpMath.floatFraction(0, W, G, C, -DT), 1)
		expect.equal(JumpMath.floatFraction(W, W, G, C, 0), 0)
		expect.equal(JumpMath.floatFraction(W, W, 0, C, DT), 0)
		expect.equal(JumpMath.floatFraction(-W, W, 0, C, DT), 0)
		-- launchFloatFraction's catch-up step never runs gravity or time backwards.
		expect.equal(JumpMath.launchFloatFraction(W + 0.1, W, -G, C, DT), 0)
		expect.equal(JumpMath.launchFloatFraction(W + 0.1, W, G, C, -DT), 0)
	end)

	test(
		"mutation: a vy exactly at the top of a window narrower than one frame floats the whole frame",
		function()
			-- 2w / (g(1 - c)) = 0.0002 s < dt: the inside branch would give ~0.012, the above branch gives 1.
			expect.equal(JumpMath.floatFraction(0.01, 0.01, G, C, DT), 1)
		end
	)

	test(
		"mutation: a target between hw and hw / (1 - c) floats the whole jump: launch = target · (1 − c)",
		function()
			local hw = W * W / (2 * G)
			local target = (hw + hw / (1 - C)) / 2
			expect.near(JumpMath.launchHeight(target, G, W, C), target * (1 - C), 1e-12)
		end
	)

	test("mutation: LAUNCH_VY is 1 stud/s (the R-012 launch gate)", function()
		expect.equal(JumpMath.LAUNCH_VY, 1)
	end)

	test("mutation: timeToLand graze, never-back and a negative window", function()
		-- g 2, c 0.5 -> a 1 inside a wide window: vy 2 from 2 studs below peaks exactly at the take-off height at t 2.
		expect.equal(JumpMath.timeToLand(-2, 2, 2, 100, 0.5), 2)
		-- 1 stud below, rising at 1 stud/s: never climbs back, so 0 (not the time spent looking).
		expect.equal(JumpMath.timeToLand(-1, 1, G, W, C), 0)
		-- w < 0 is w = 0: a plain parabola.
		expect.near(JumpMath.timeToLand(1, 10, G, -5, C), (10 + math.sqrt(100 + 2 * G)) / G, 1e-12)
		expect.near(JumpMath.riseAfter(30, 0.2, G, -5, C), 30 * 0.2 - G * 0.04 / 2, 1e-9)
		expect.near(JumpMath.vyAfter(30, 0.2, G, -5, C), 30 - G * 0.2, 1e-9)
	end)

	test(
		"mutation: carry is flat, from take-off, with floored hold, a stopped root and a bad accel",
		function()
			local v = Vector3.new(3, 10, 4)
			local off, vel = JumpMath.carry(v, 0.1)
			vnear(off, Vector3.new(0.3, 0, 0.4), 1e-12, "held offset")
			vnear(vel, Vector3.new(3, 0, 4), 1e-12, "held velocity")
			local offN = JumpMath.carry(v, -1)
			vnear(offN, Vector3.zero, 1e-12, "negative tau")
			local offA, velA = JumpMath.carry(v, 0.5, 0.1, -50)
			vnear(offA, Vector3.new(1.5, 0, 2), 1e-12, "negative accel keeps hvel (offset)")
			vnear(velA, Vector3.new(3, 0, 4), 1e-12, "negative accel keeps hvel (velocity)")
			local offH, velH = JumpMath.carry(v, 0.1, -0.05, 20)
			local off0, vel0 = JumpMath.carry(v, 0.1, 0, 20)
			vnear(offH, off0, 1e-12, "negative hold = 0 (offset)")
			vnear(velH, vel0, 1e-12, "negative hold = 0 (velocity)")
			local offZ, velZ = JumpMath.carry(Vector3.new(0, 5, 0), 0.5, 0.1, 50)
			-- expect.near lets NaN through, so compare exactly.
			expect.truthy(offZ == Vector3.zero, "no flat speed: offset 0, not NaN")
			expect.truthy(velZ == Vector3.zero, "no flat speed: velocity 0, not NaN")
			expect.equal(JumpMath.carryTotal(0, 0.1, 0), math.huge)
		end
	)

	test(
		"mutation: steer starts a past segment now, ignores a bad accel and keeps the target flat",
		function()
			local v = Vector3.new(10, 0, 0)
			local target = Vector3.new(0, 5, 10)
			local offP, velP = JumpMath.steer(v, 0.5, { { at = -1, target = target } }, 50)
			local off0, vel0 = JumpMath.steer(v, 0.5, { { at = 0, target = target } }, 50)
			vnear(offP, off0, 1e-9, "past at = now (offset)")
			vnear(velP, vel0, 1e-9, "past at = now (velocity)")
			local offA, velA = JumpMath.steer(v, 0.5, { { at = 0, target = target } }, -50)
			vnear(offA, Vector3.new(5, 0, 0), 1e-12, "negative accel keeps hvel (offset)")
			vnear(velA, v, 1e-12, "negative accel keeps hvel (velocity)")
			local offT, velT = JumpMath.steer(v, 2, { { at = 0, target = target } }, 50)
			expect.equal(velT.Y, 0)
			expect.equal(offT.Y, 0)
			expect.near(velT.Z, 10, 1e-9)
		end
	)

	-- A-264 (Studio readout 7:3x PM PST Dec 8): Roblox steps the root semi-implicitly (v first, then y with the new v) at
	-- a fixed 240 Hz while CharacterController decides the float force once per client frame (PreSimulation). The
	-- Humanoid launches on the first physics step of the frame after the release (+ `excess` studs of launch energy,
	-- R-025), the launch frame is gated, the first frame that sees vy > LAUNCH_VY runs floatedLaunchCorrection with
	-- `step`. Returns the stepped apex (the max y over physics steps) and the air time (launch step -> y back at 0,
	-- interpolated inside the landing step). 144 fps frames carry 1 or 2 physics steps (the accumulator), as live.
	local PH = 1 / 240
	local function simulateStepped(
		vPress: number,
		fps: number,
		excess: number,
		step: number?,
		physicsStep: number?
	): (number, number)
		local PH = physicsStep or PH
		local j = Config.Jump
		local target = JumpMath.heightFor(1, vPress, j :: any)
		local w, c = JumpMath.floatForBonus(
			JumpMath.speedBonus(vPress, j.RunBonusDivisor),
			j.FloatTime,
			G,
			j.FloatGravityCut,
			j.RunFloatGravityCut,
			j.RunMaxHeight - j.MaxHeight
		)
		local L = JumpMath.launchHeight(target, G, w, c)
		local dt = 1 / fps
		local y, v, apex = 0, 0, 0
		local t, acc = 0, 0
		local launchedAt: number? = nil
		local seen = false
		local frame = 0
		while frame < 10 * fps do
			local cancel = 0
			if launchedAt then
				if not seen then
					if v > JumpMath.LAUNCH_VY then
						seen = true
						v = JumpMath.floatedLaunchCorrection(y, 0, v, L, G, w, c, dt, step)
						cancel = JumpMath.floatCancel(c, JumpMath.floatFraction(v, w, G, c, dt))
					end
				else
					cancel = JumpMath.floatCancel(c, JumpMath.floatFraction(v, w, G, c, dt))
				end
			end
			acc += dt
			while acc >= PH - 1e-12 do
				acc -= PH
				if not launchedAt then
					launchedAt = t
					v = math.sqrt(2 * G * (L + excess))
				end
				local nv = v - G * (1 - cancel) * PH
				local ny = y + nv * PH
				if ny <= 0 and nv < 0 then
					return apex, t + PH * y / (y - ny) - (launchedAt :: number)
				end
				y, v, t = ny, nv, t + PH
				apex = math.max(apex, y)
			end
			frame += 1
		end
		return apex, math.huge
	end

	test(
		"A-264 stepApexBoost: a·h/2 with a = g(1 - c) inside the window, g above it, 0 for h <= 0",
		function()
			local c = 0.47
			expect.near(JumpMath.stepApexBoost(50, G, 58, c, 1 / 240), G * (1 - c) / 480, 1e-12, "inside")
			expect.near(JumpMath.stepApexBoost(60, G, 58, c, 1 / 240), G / 480, 1e-12, "above the window")
			expect.equal(JumpMath.stepApexBoost(50, G, 58, c, 0), 0)
			expect.equal(JumpMath.stepApexBoost(50, 0, 58, c, 1 / 240), 0)
			-- the step widens the gate by the boost: a gated launch 2.2 under the path is still restored at 60 fps
			local L, dy, dt = 6.89, 0.85, 1 / 60
			local plain = JumpMath.floatedSpeedAt(L, dy, G, 58, c)
			local boost = JumpMath.stepApexBoost(plain, G, 58, c, 1 / 240)
			local gate = 1.5 * G * c * dt
			expect.near(
				JumpMath.floatedLaunchCorrection(
					dy,
					0,
					plain + boost - gate - boost + 1e-6,
					L,
					G,
					58,
					c,
					dt,
					1 / 240
				),
				plain + boost,
				1e-9,
				"restored inside gate + boost"
			)
			expect.near(
				JumpMath.floatedLaunchCorrection(dy, 0, plain + 3, L, G, 58, c, dt, 1 / 240),
				plain + boost,
				1e-9
			)
			expect.equal(JumpMath.floatedLaunchCorrection(dy, 0, 10, L, G, 58, c, dt, 1 / 240), 10) -- hit something: kept
			expect.near(
				JumpMath.floatedLaunchCorrection(dy, 0, plain + 3, L, G, 58, c, dt),
				plain,
				1e-9,
				"no step = T-235"
			)
		end
	)

	test(
		"A-264 stepped launch: full jumps 13.000 / 14.067 / 14.627 +-0.005 and the T-241 hangs at 30 / 60 / 144 fps",
		function()
			local step = Config.Jump.PhysicsStep
			expect.near(step, 1 / 240, 1e-12, "Config.Jump.PhysicsStep")
			local rows = {
				{ v = 0, apex = 13.000, hang = 1.000 }, -- T-241 standing knot
				{ v = 16, apex = 13 + 16 / 15 },
				{ v = 24.4, apex = 13 + 24.4 / 15 },
				{ v = 27, apex = 14.8, hang = 1.100 }, -- T-241 running knot (bonus 1.8)
			}
			for _, fps in { 30, 60, 144 } do
				for _, r in rows do
					for _, excess in { 0, 0.27, 0.61 } do
						local apex, air = simulateStepped(r.v, fps, excess, step)
						expect.near(apex, r.apex, 0.005, `apex v {r.v} excess {excess} @ {fps}`)
						if r.hang then
							expect.near(air, r.hang, 0.005, `hang v {r.v} excess {excess} @ {fps}`)
						end
						if excess == 0 then
							print(
								string.format(
									"[A-264] %3d fps v %4.1f: apex %.4f (target %.4f) air %.4f",
									fps,
									r.v,
									apex,
									r.apex,
									air
								)
							)
						end
					end
				end
			end
		end
	)

	-- R-239: Config.Jump.PhysicsStep assumes the engine steps the character at 240 Hz. Adaptive timestepping
	-- (create.roblox.com "Adaptive timestepping") may step an assembly at 120 or 60 Hz, so the place pins
	-- Workspace.PhysicsSteppingMethod = Fixed through default.project.json (the rojo-built place carries it).
	test(
		"R-239 default.project.json pins Workspace PhysicsSteppingMethod Fixed (the 240 Hz step PhysicsStep assumes)",
		function()
			local fs = require("@lune/fs")
			local serde = require("@lune/serde")
			local project = serde.decode("json", fs.readFile("default.project.json"))
			local ws = project.tree.Workspace
			expect.truthy(ws and ws["$properties"], "Workspace $properties")
			expect.equal(ws["$properties"].PhysicsSteppingMethod, "Fixed")
			expect.near(Config.Jump.PhysicsStep, 1 / 240, 1e-12, "PhysicsStep = the Fixed step")
		end
	)

	test(
		"R-239 why: an Adaptive 120 / 60 Hz step leaves the 1/240-boosted standing apex short (0.10 / 0.31)",
		function()
			for _, fps in { 30, 60, 144 } do
				local a240 = simulateStepped(0, fps, 0, Config.Jump.PhysicsStep, 1 / 240)
				local a120 = simulateStepped(0, fps, 0, Config.Jump.PhysicsStep, 1 / 120)
				local a60 = simulateStepped(0, fps, 0, Config.Jump.PhysicsStep, 1 / 60)
				print(
					string.format(
						"[R-239] %3d fps standing apex: 240 Hz %.4f  120 Hz %.4f  60 Hz %.4f",
						fps,
						a240,
						a120,
						a60
					)
				)
				expect.near(a240, 13.000, 0.005, `240 Hz @ {fps}`)
				expect.truthy(a120 < 13.0 - 0.05, `120 Hz short @ {fps}: {a120}`)
				expect.truthy(a60 < 13.0 - 0.2, `60 Hz short @ {fps}: {a60}`)
			end
		end
	)

	test("A-264 mutant: without the step term the stepped apex is ~0.1 short at every fps", function()
		for _, fps in { 30, 60, 144 } do
			local apex, air = simulateStepped(0, fps, 0, nil)
			print(string.format("[A-264] mutant no step %3d fps: apex %.4f air %.4f", fps, apex, air))
			expect.truthy(apex < 13.0 - 0.05, `no-step apex passes @ {fps}: {apex}`)
		end
	end)
end
