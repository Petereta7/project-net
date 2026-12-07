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

	test(
		"T-235 / T-061 Config default FloatTime 1.085, cut 0.487, running full 14.8 / standing full 13.000000000000039: window 54.603, whole jump floated, launch, v0 and air",
		function()
			expect.equal(Config.Jump.FloatTime, 1.085)
			local c = Config.Jump.FloatGravityCut
			expect.equal(c, 0.487)
			local w = JumpMath.windowFromTime(Config.Jump.FloatTime, G, c)
			expect.near(w, 54.6030, 1e-3, "window")
			-- the whole-jump-inside-window threshold hw / (1 - c) = 14.811: every jump, the running full one too, is below
			-- it (T-235: the float lasts the whole jump; launch = apex x (1 - c))
			local edge = w * w / (2 * G) / (1 - c)
			expect.near(edge, 14.8111, 1e-3, "threshold")
			expect.truthy(Config.Jump.RunMaxHeight < edge, "running full inside the window")
			local full = JumpMath.launchHeight(Config.Jump.RunMaxHeight, G, w, c)
			expect.equal(Config.Jump.RunMaxHeight, 14.8)
			expect.near(full, 7.5924, 1e-3, "full launch")
			expect.near(math.sqrt(2 * G * full), 54.5826, 1e-3, "full v0")
			expect.near(JumpMath.airTime(Config.Jump.RunMaxHeight, G, w, c), 1.0846, 1e-3, "full air")
			local tap = JumpMath.launchHeight(Config.Jump.MaxHeight, G, w, c)
			expect.equal(Config.Jump.MaxHeight, 13.000000000000039) -- T-061: the literal, exactly
			expect.near(tap, 6.6690, 1e-3, "standing full launch")
			expect.near(math.sqrt(2 * G * tap), 51.1558, 1e-3, "standing full v0")
			expect.near(JumpMath.airTime(Config.Jump.MaxHeight, G, w, c), 1.0165, 1e-3, "standing full air")
			expect.near(
				JumpMath.launchHeight(edge + 1e-9, G, w, c),
				JumpMath.launchHeight(edge, G, w, c),
				1e-6,
				"continuous"
			)
			-- numerical integration still reaches the apex
			for _, target in { Config.Jump.RunMaxHeight, Config.Jump.MaxHeight } do
				local v = math.sqrt(2 * G * JumpMath.launchHeight(target, G, w, c))
				local y = 0
				local dt = 1e-4
				while v > 0 do
					local g = if math.abs(v) < w then G * (1 - c) else G
					y += v * dt - 0.5 * g * dt * dt
					v -= g * dt
				end
				expect.near(y, target, 0.01, `apex for target {target}`)
			end
		end
	)

	-- T-235 (human 2:10 AM Dec 7, measured): a standing full jump is in the air 1.00 s, a running full one 1.10 s. One float
	-- with the apexes kept fits both within 0.03 (least squares: 1.0165 / 1.0846; the ratio of a whole-jump float is
	-- sqrt(14.8 / 13) = 1.067, so 1.10 / 1.00 can't both be exact). Mutant: FloatTime back to 0.49 -> 0.93 / 0.98, fails.
	local function humanHang(ft: number, cut: number): (number, number)
		local w = JumpMath.windowFromTime(ft, G, cut)
		return JumpMath.airTime(Config.Jump.MaxHeight, G, w, cut),
			JumpMath.airTime(Config.Jump.RunMaxHeight, G, w, cut)
	end
	test(
		"T-235 human hang: standing full 1.00 +-0.03 s, running full 1.10 +-0.03 s (JumpMath.airTime, Config)",
		function()
			local stand, run = humanHang(Config.Jump.FloatTime, Config.Jump.FloatGravityCut)
			expect.near(stand, 1.00, 0.03, "standing full air")
			expect.near(run, 1.10, 0.03, "running full air")
			-- the least-squares optimum: no nearby (FloatTime, cut) on a 0.005 / 0.001 grid does better
			local function err(ft: number, cut: number): number
				local a, b = humanHang(ft, cut)
				return (a - 1.00) ^ 2 + (b - 1.10) ^ 2
			end
			local here = err(Config.Jump.FloatTime, Config.Jump.FloatGravityCut)
			for dft = -2, 2 do
				for dc = -3, 3 do
					local e =
						err(Config.Jump.FloatTime + dft * 0.005, Config.Jump.FloatGravityCut + dc * 0.001)
					expect.truthy(
						e >= here - 1e-12,
						`neighbour ft {dft} cut {dc} beats the fit: {e} < {here}`
					)
				end
			end
			-- taps (printed in STATUS): 0.746 / 0.846 s
			local w = JumpMath.windowFromTime(Config.Jump.FloatTime, G, Config.Jump.FloatGravityCut)
			expect.near(
				JumpMath.airTime(Config.Jump.MinHeight, G, w, Config.Jump.FloatGravityCut),
				0.7459,
				1e-3,
				"standing tap"
			)
			expect.near(
				JumpMath.airTime(Config.Jump.RunMinHeight, G, w, Config.Jump.FloatGravityCut),
				0.8458,
				1e-3,
				"running tap"
			)
		end
	)

	test("T-235 mutant: the old float (FloatTime 0.49, cut 0.5) misses the human's hang", function()
		local stand, run = humanHang(0.49, 0.5)
		expect.near(stand, 0.9306, 1e-3)
		expect.near(run, 0.9822, 1e-3)
		expect.truthy(math.abs(stand - 1.00) > 0.03 or math.abs(run - 1.10) > 0.03, "old float would pass")
		local s2, r2 = humanHang(0.49, Config.Jump.FloatGravityCut)
		expect.truthy(
			math.abs(s2 - 1.00) > 0.03 or math.abs(r2 - 1.10) > 0.03,
			"FloatTime 0.49 alone would pass"
		)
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
	local function simulate(target: number, dt: number, excess: number?, oldGate: boolean?): (number, number)
		local C = Config.Jump.FloatGravityCut -- T-235: the Config cut (was the file's 0.5)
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
		"R-015 / T-235 integrator: apex and air time hold at 30 / 60 / 144 fps (human hang 1.00 / 1.10 +-0.03)",
		function()
			for _, fps in { 30, 60, 144 } do
				local dt = 1 / fps
				local apexFull, airFull = simulate(Config.Jump.RunMaxHeight, dt)
				expect.near(apexFull, 14.8, 0.05, `running full apex @ {fps}`)
				expect.near(airFull, 1.0846, 0.01, `full air @ {fps}`)
				expect.near(airFull, 1.10, 0.03, `T-235 running full hang @ {fps}`)
				local apexTap, airTap = simulate(Config.Jump.MaxHeight, dt)
				-- Worst launch phase (launch at a frame start). T-235: floatedLaunchCorrection restores the gated frame's
				-- height too, so 30 fps holds 0.05 (was 0.1: the R-015 catch-up restored the speed only, STATUS R-015 / Q-007).
				expect.near(apexTap, 13.0, 0.05, `standing full apex @ {fps}`)
				expect.near(airTap, 1.0165, 0.01, `standing full air @ {fps}`)
				expect.near(airTap, 1.00, 0.03, `T-235 standing full hang @ {fps}`)
			end
		end
	)

	-- T-061: standing vs running heights, decided at take-off.
	test("T-061 chargedLaunchHeight: standing / running x full / tap (Config defaults)", function()
		local c = Config.Jump.FloatGravityCut
		local w = JumpMath.windowFromTime(Config.Jump.FloatTime, G, c)
		local h = Config.Jump
		expect.equal(h.MaxHeight, 13.000000000000039)
		expect.equal(h.RunMaxHeight, 14.8)
		expect.near(JumpMath.chargedLaunchHeight(1, false, h, G, w, c), 6.6690, 1e-3, "standing full")
		expect.near(JumpMath.chargedLaunchHeight(1, true, h, G, w, c), 7.5924, 1e-3, "running full")
		-- T-064: SPIKED taps, standing 7 / sprinting 9
		expect.equal(h.MinHeight, 7)
		expect.equal(h.RunMinHeight, 9)
		expect.near(JumpMath.chargedLaunchHeight(0, false, h, G, w, c), 3.5910, 1e-3, "standing tap")
		expect.near(JumpMath.chargedLaunchHeight(0, true, h, G, w, c), 4.6170, 1e-3, "running tap")
		expect.near(JumpMath.targetHeight(0.5, false, h), (7 + 13) / 2, 1e-9, "half charge lerps")
		expect.near(JumpMath.targetHeight(2, true, h), 14.8, 1e-9, "charge clamped")
		local tapS = JumpMath.chargedLaunchHeight(0, false, h, G, w, c)
		local tapR = JumpMath.chargedLaunchHeight(0, true, h, G, w, c)
		expect.near(math.sqrt(2 * G * tapS), 37.538, 1e-2, "standing tap v0")
		expect.near(math.sqrt(2 * G * tapR), 42.564, 1e-2, "running tap v0")
		expect.near(JumpMath.airTime(h.MinHeight, G, w, c), 0.7459, 1e-3, "standing tap air")
		expect.near(JumpMath.airTime(h.RunMinHeight, G, w, c), 0.8458, 1e-3, "running tap air")
	end)

	test("T-064 integrator: taps 7 / 9 at 30 / 60 / 144 fps", function()
		for _, fps in { 30, 60, 144 } do
			local tol = 0.05 -- T-235: was 0.1 at 30 fps (see the R-015 row)
			local apexS = simulate(Config.Jump.MinHeight, 1 / fps)
			local apexR = simulate(Config.Jump.RunMinHeight, 1 / fps)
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
end
