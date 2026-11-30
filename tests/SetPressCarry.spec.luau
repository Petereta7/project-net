--!strict
-- R-032: a Set / BackSet pressed within Dive.PressCarry of the dive end carries over it: remembered while diving (last
-- press wins), started on the DiveResume frame, released in the same frame if its key already went up. Earlier presses
-- in the recovery stay locked (T-024). The -3 ... +3 frame matrix rows are in tests/InputWindows (set_x_diveend,
-- settap_x_diveend); these are the edges around them.
local Config = require("../src/shared/Config")
local DiveMath = require("../src/shared/DiveMath")
local InputLogic = require("../src/shared/InputLogic")
local expect = require("./expect")

local CARRY = Config.Dive.PressCarry
local DIVE_END = Config.Dive.Duration + Config.Dive.Recovery -- a dive started at 0 ends here

-- `remaining` = seconds until the dive end (0 = the dive is over)
local function env(now: number, remaining: number): InputLogic.Env
	return {
		now = now,
		airborne = false,
		holdingServe = false,
		ownTossLive = false,
		diving = remaining > 0,
		primaryDown = false,
		bumpDown = false,
		grace = 0.15,
		tossLandBuffer = 0.12,
		diveSetOpen = false,
		diveRemaining = remaining,
		pressCarry = CARRY,
	}
end

local function has(fx: { string }, e: string): number
	local n = 0
	for _, x in fx do
		if x == e then
			n += 1
		end
	end
	return n
end

-- a fresh state that is diving (onDiveStart ran)
local function diving(): InputLogic.State
	local st = InputLogic.new()
	InputLogic.onDiveStart(st)
	return st
end

-- the dive-end frame's step at `now`
local function resume(st: InputLogic.State, now: number): { string }
	local fx = InputLogic.step(st, env(now, 0))
	expect.equal(has(fx, "DiveResume"), 1, "the dive-end frame")
	return fx
end

return function(test)
	test("R-032 DiveMath.remaining: 0 outside the dive, the time to the end inside (busy's edges)", function()
		expect.equal(DiveMath.remaining(1, nil), 0)
		expect.equal(DiveMath.remaining(-0.01, 0), 0, "before the start")
		expect.near(DiveMath.remaining(0, 0), DIVE_END, 1e-9)
		expect.near(DiveMath.remaining(DIVE_END - 0.05, 0), 0.05, 1e-9)
		expect.equal(DiveMath.remaining(DIVE_END, 0), 0, "at the end (busy is false)")
		expect.equal(DiveMath.remaining(DIVE_END + 1, 0), 0)
		expect.near(DiveMath.remaining(10.2, 10), DIVE_END - 0.2, 1e-9, "relative to diveAt")
	end)

	test(
		"R-032 setPressCarries: (0, PressCarry] carries; 0 (not diving) and beyond PressCarry don't",
		function()
			local rows: { { number | boolean } } = {
				{ 0, false },
				{ 1e-6, true },
				{ CARRY / 2, true },
				{ CARRY, true },
				{ CARRY + 1e-6, false },
				{ 0.2, false },
			}
			for _, row in rows do
				local remaining, want = row[1] :: number, row[2] :: boolean
				expect.equal(InputLogic.setPressCarries(env(0, remaining)), want, `remaining {remaining}`)
			end
			-- nil fields: not diving / the Config value
			local e = env(0, CARRY)
			e.diveRemaining, e.pressCarry = nil, nil
			expect.equal(InputLogic.setPressCarries(e), false, "nil diveRemaining = 0")
			e.diveRemaining = CARRY
			expect.equal(InputLogic.setPressCarries(e), true, "nil pressCarry = Config.Dive.PressCarry")
		end
	)

	test(
		"R-032 held press in the last PressCarry: SetStart on the resume frame, charge counted from there",
		function()
			local st = diving()
			expect.equal(
				#InputLogic.onInput(st, "SetBackward", true, env(1.1, 0.05)),
				0,
				"nothing while diving"
			)
			expect.equal(st.setCharging, false)
			local fx = resume(st, 1.15)
			expect.equal(has(fx, "SetStart"), 1)
			expect.equal(has(fx, "SetRelease"), 0)
			expect.equal(st.setCharging, true)
			expect.equal(st.setBack, true, "R = a back set")
			expect.equal(st.setChargeStart, 1.15)
			expect.equal(InputLogic.setChargeAt(st, 1.15), 0)
			-- the later real release sets
			expect.equal(has(InputLogic.onInput(st, "SetBackward", false, env(1.4, 0)), "SetRelease"), 1)
			-- the next frame's step doesn't start it again
			expect.equal(has(InputLogic.step(st, env(1.42, 0)), "SetStart"), 0)
		end
	)

	test(
		"R-032 tap released before the end: SetStart + SetRelease on the resume frame (charge ~0)",
		function()
			local st = diving()
			InputLogic.onInput(st, "SetForward", true, env(1.1, 0.05))
			expect.equal(
				#InputLogic.onInput(st, "SetForward", false, env(1.12, 0.03)),
				0,
				"the release waits too"
			)
			local fx = resume(st, 1.15)
			expect.equal(has(fx, "SetStart"), 1)
			expect.equal(has(fx, "SetRelease"), 1)
			local iStart, iRelease =
				table.find(fx, "SetStart") :: number, table.find(fx, "SetRelease") :: number
			expect.equal(iStart < iRelease, true, "start first")
			expect.equal(st.setCharging, false)
			expect.equal(st.setBack, false)
			expect.equal(
				st.setChargeStart,
				1.15,
				"releaseSet reads charge = setCharge(now - setChargeStart) = 0"
			)
		end
	)

	test("R-032 a press earlier in the recovery stays locked (T-024)", function()
		local st = diving()
		InputLogic.onInput(st, "SetForward", true, env(0.95, 0.2))
		local fx = resume(st, 1.15)
		expect.equal(has(fx, "SetStart"), 0)
		expect.equal(st.setCharging, false)
		expect.equal(st.carrySet, nil)
	end)

	test(
		"R-032 last press wins; the other key's release is ignored, the carried key's release counts",
		function()
			local st = diving()
			InputLogic.onInput(st, "SetForward", true, env(1.08, 0.07))
			InputLogic.onInput(st, "SetBackward", true, env(1.1, 0.05))
			InputLogic.onInput(st, "SetForward", false, env(1.11, 0.04)) -- F up: not the carried key
			local fx = resume(st, 1.15)
			expect.equal(has(fx, "SetStart"), 1)
			expect.equal(has(fx, "SetRelease"), 0, "R is still held")
			expect.equal(st.setBack, true)

			local st2 = diving()
			InputLogic.onInput(st2, "SetForward", true, env(1.08, 0.07))
			InputLogic.onInput(st2, "SetBackward", true, env(1.1, 0.05))
			InputLogic.onInput(st2, "SetBackward", false, env(1.11, 0.04))
			local fx2 = resume(st2, 1.15)
			expect.equal(has(fx2, "SetStart"), 1)
			expect.equal(has(fx2, "SetRelease"), 1)
			expect.equal(st2.setBack, true)
		end
	)

	test(
		"R-032 a new press after the dive end, before the resume step, is one normal set (no double)",
		function()
			local st = diving()
			InputLogic.onInput(st, "SetForward", true, env(1.1, 0.05))
			InputLogic.onInput(st, "SetForward", false, env(1.12, 0.03))
			-- the dive-end frame: input events come before the render step
			local fxIn = InputLogic.onInput(st, "SetBackward", true, env(1.15, 0))
			expect.equal(has(fxIn, "SetStart"), 1)
			local fx = resume(st, 1.15)
			expect.equal(has(fx, "SetStart") + has(fx, "SetRelease"), 0, "the carried tap is replaced")
			expect.equal(st.setCharging, true)
			expect.equal(st.setBack, true)
		end
	)

	test(
		"R-032 the carried key released on the dive-end frame, before the resume step: one tap set",
		function()
			local st = diving()
			InputLogic.onInput(st, "SetForward", true, env(1.14, 0.01))
			expect.equal(#InputLogic.onInput(st, "SetForward", false, env(1.15, 0)), 0)
			local fx = resume(st, 1.15)
			expect.equal(has(fx, "SetStart"), 1)
			expect.equal(has(fx, "SetRelease"), 1)
		end
	)

	test("R-032 a forced release, a reset and a new dive drop the carried press", function()
		local st = diving()
		InputLogic.onInput(st, "SetForward", true, env(1.1, 0.05))
		expect.equal(InputLogic.onEvent(st, "SetForward", false, "forced", env(1.12, 0.03))[1], "DropArmed")
		expect.equal(st.carrySet, nil, "forced")
		expect.equal(has(resume(st, 1.15), "SetStart"), 0)

		local st2 = diving()
		InputLogic.onInput(st2, "SetForward", true, env(1.1, 0.05))
		InputLogic.reset(st2)
		expect.equal(st2.carrySet, nil, "reset")

		local st3 = diving()
		InputLogic.onInput(st3, "SetForward", true, env(1.1, 0.05))
		InputLogic.onDiveStart(st3)
		expect.equal(st3.carrySet, nil, "a new dive")
	end)

	test("R-032 other keys in the last PressCarry stay locked (only sets carry)", function()
		for _, action in { "PrimaryHit", "BumpStance", "Dive" } do
			local st = diving()
			expect.equal(#InputLogic.onInput(st, action, true, env(1.1, 0.05)), 0, action)
			expect.equal(st.carrySet, nil, action)
		end
	end)
end
