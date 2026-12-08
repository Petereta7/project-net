--!strict
-- T-096 part 2: the set input (hold F / R to charge, release to set, a release outside the box armed for
-- Set.BufferTime) driven frame by frame through InputLogic the way ActionController calls it, with the drawn ball
-- entering the set box at a known instant. Press / release x ball entry −3 … +3 frames at 30 / 60 / 144 fps.
local Config = require("../src/shared/Config")
local InputLogic = require("../src/shared/InputLogic")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local RATES = { 30, 60, 144 }
local OFFSETS = { -3, -2, -1, 0, 1, 2, 3 }
local INSIDE = 0.15 -- s the ball stays in the set box (a set ball crossing the 3.2-stud box)
local BUFFER = Config.Set.BufferTime
local CHARGE_TIME = Config.Set.ChargeTime

type Fire = { frame: number, at: number, charge: number, back: boolean, buffered: boolean }
type Run = { fires: { Fire }, expires: { number }, log: { [number]: { string } }, st: InputLogic.State }
type Input = { frame: number, action: string, down: boolean }

local function env(now: number, diving: boolean?, open: boolean?): InputLogic.Env
	return {
		now = now,
		airborne = false,
		holdingServe = false,
		ownTossLive = false,
		diving = diving == true,
		primaryDown = false,
		bumpDown = false,
		grace = 0.15,
		tossLandBuffer = 0.12,
		diveSetOpen = open,
	}
end

-- The ball enters the box at `enterAt` (s) and leaves INSIDE later. The fraction of frame f's sweep
-- [(f − 1) dt, f dt] where it is first inside, or nil (ActionController.setBoxFraction).
local function fractionFor(f: number, dt: number, enterAt: number): number?
	local a, b = (f - 1) * dt, f * dt
	if b < enterAt or a > enterAt + INSIDE then
		return nil
	end
	return math.clamp((enterAt - a) / dt, 0, 1)
end

-- ActionController mirror: input events -> onInput (SetRelease: fire if in the box this frame, else arm), then the
-- render step: InputLogic.step, then the armed set's bufferStep.
local function run(fps: number, frames: number, enterAt: number, inputs: { Input }): Run
	local dt = 1 / fps
	local st = InputLogic.new()
	local out: Run = { fires = {}, expires = {}, log = {}, st = st }
	for f = 0, frames do
		local t = f * dt
		local fx: { string } = {}
		for _, inp in inputs do
			if inp.frame == f then
				for _, e in InputLogic.onInput(st, inp.action, inp.down, env(t)) do
					table.insert(fx, e)
					if e == "SetRelease" then
						local charge = TouchMath.setCharge(t - st.setChargeStart)
						local fr = fractionFor(f, dt, enterAt)
						if fr then
							table.insert(out.fires, {
								frame = f,
								at = (f - 1) * dt + fr * dt,
								charge = charge,
								back = st.setBack,
								buffered = false,
							})
						else
							InputLogic.armSet(st, t, charge, st.setBack, BUFFER)
						end
					end
				end
			end
		end
		for _, e in InputLogic.step(st, env(t)) do
			table.insert(fx, e)
		end
		local a = st.armedSet
		if a then
			local verdict, enteredAt =
				InputLogic.bufferStep(a.releasedAt, a.expires, t, (f - 1) * dt, fractionFor(f, dt, enterAt))
			if verdict == "fire" then
				st.armedSet = nil
				table.insert(out.fires, {
					frame = f,
					at = enteredAt :: number,
					charge = a.charge,
					back = a.back,
					buffered = true,
				})
			elseif verdict == "expire" then
				st.armedSet = nil
				table.insert(out.expires, f)
			end
		end
		out.log[f] = fx
	end
	return out
end

local function frameOf(time: number, dt: number): number
	return math.ceil(time / dt - 1e-9)
end

return function(test)
	for _, fps in RATES do
		local dt = 1 / fps
		-- T-179: the entry frame sits past one Set.BufferTime (0.85 s since T-249), so the too-early release is on the timeline
		local T = math.round((0.5 + BUFFER) * fps)
		local enterAt = (T - 0.5) * dt -- mid-frame: the ball is first inside on frame T
		test(
			string.format("T-096 part 2 @%d fps: tap (1-frame press) x ball entry -3..+3 sets once", fps),
			function()
				for _, o in OFFSETS do
					local r = T + o + 1 -- release frame
					local res = run(fps, T + 30, enterAt, {
						{ frame = T + o, action = "SetForward", down = true },
						{ frame = r, action = "SetForward", down = false },
					})
					local label = string.format("%d fps %+d", fps, o)
					expect.equal(#res.fires, 1, label .. ": one set")
					expect.equal(#res.expires, 0, label .. ": no whiff")
					local fire = res.fires[1]
					local want = math.max(r, T)
					expect.truthy(
						fire.frame >= want and fire.frame - want <= 1,
						label .. ": set within a frame"
					)
					expect.equal(
						fire.buffered,
						r < T,
						label .. ": buffered only when released before the entry"
					)
					if fire.buffered then
						expect.near(
							fire.at,
							enterAt,
							1e-9,
							label .. ": buffered entry time = the ball's entry"
						)
					end
					expect.near(
						fire.charge,
						math.min(1, dt / CHARGE_TIME),
						1e-9,
						label .. ": a tap = one frame of charge"
					)
					expect.equal(fire.back, false, label)
					expect.equal(res.st.setCharging, false, label)
					expect.equal(res.st.armedSet, nil, label .. ": nothing left armed")
				end
			end
		)

		test(string.format("T-096 part 2 @%d fps: held charge released x ball entry -3..+3", fps), function()
			local pressAt = T - math.round(24 * fps / 60) -- 0.4 s before the entry: a full charge
			for _, o in OFFSETS do
				local r = T + o
				local res = run(fps, T + 30, enterAt, {
					{ frame = pressAt, action = "SetBackward", down = true },
					{ frame = r, action = "SetBackward", down = false },
				})
				local label = string.format("%d fps %+d", fps, o)
				expect.equal(#res.fires, 1, label .. ": one set")
				local fire = res.fires[1]
				local want = math.max(r, T)
				expect.truthy(fire.frame >= want and fire.frame - want <= 1, label .. ": set within a frame")
				expect.near(
					fire.charge,
					math.min(1, (r - pressAt) * dt / CHARGE_TIME),
					1e-9,
					label .. ": charge = held time / Set.ChargeTime"
				)
				expect.equal(fire.back, true, label .. ": R = back set")
			end
		end)

		test(
			string.format("T-096 part 2 @%d fps: no set while held; release too early / too late whiffs", fps),
			function()
				-- held through the whole pass: nothing is sent while the key is down
				local held =
					run(fps, T + 60, enterAt, { { frame = T - 5, action = "SetForward", down = true } })
				expect.equal(#held.fires, 0, "no set while F is held")
				expect.equal(held.st.setCharging, true, "still charging")
				-- T-234: Set.ChargeTime 0.57 s is longer than the 65-frame hold at 144 fps, so read the charge past a full hold
				expect.near(
					InputLogic.setChargeAt(held.st, (T - 5) * dt + CHARGE_TIME + 0.1),
					1,
					1e-9,
					"charge caps at 1"
				)
				-- released more than Set.BufferTime before the entry
				-- T-249: 0.03 s + one frame past the buffer (at 0.85 s the 30 fps frame rounding put enter - 0.88 inside it)
				local early = frameOf(enterAt - BUFFER - 0.03 - dt, dt)
				local e = run(fps, T + 30, enterAt, {
					{ frame = early - 1, action = "SetForward", down = true },
					{ frame = early, action = "SetForward", down = false },
				})
				expect.equal(#e.fires, 0, "early release: no set")
				expect.equal(#e.expires, 1, "early release: one whiff")
				-- released after the ball has left the box
				local late = frameOf(enterAt + INSIDE + 0.02, dt) + 1
				local l =
					run(fps, late + math.ceil(BUFFER * fps) + 2, enterAt, { -- T-179: past the 0.5 s buffer
						{ frame = T - 2, action = "SetForward", down = true },
						{ frame = late, action = "SetForward", down = false },
					})
				expect.equal(#l.fires, 0, "late release: no set")
				expect.equal(#l.expires, 1, "late release: one whiff")
			end
		)
	end

	-- T-255 part C (1a, SPIKED: every charge press restarts its meter at 0): F <-> R mid-charge restarts the set charge in
	-- the new direction; only the running charge's key sets on its release (was T-096 part 2: the first key decides).
	test("T-255 C1a: the other set key mid-charge restarts the charge at 0 in its direction", function()
		local s = InputLogic.new()
		expect.equal(InputLogic.onInput(s, "SetForward", true, env(0))[1], "SetStart", "F starts")
		expect.equal(InputLogic.onInput(s, "SetBackward", true, env(0.05))[1], "SetStart", "R restarts")
		expect.equal(s.setChargeStart, 0.05, "the charge restarts at the R press")
		expect.equal(s.setBack, true, "now a back set")
		expect.equal(InputLogic.setChargeAt(s, 0.05), 0, "meter back at 0")
		expect.equal(
			#InputLogic.onInput(s, "SetForward", false, env(0.1)),
			0,
			"F release: not the running key"
		)
		expect.equal(s.setCharging, true, "still charging")
		expect.equal(InputLogic.onInput(s, "SetBackward", false, env(0.2))[1], "SetRelease", "R release sets")
		expect.equal(s.setBack, true, "back set")
		expect.equal(
			#InputLogic.onInput(s, "SetBackward", false, env(0.3)),
			0,
			"a stray release does nothing"
		)
		-- and back again: R -> F
		local s2 = InputLogic.new()
		InputLogic.onInput(s2, "SetBackward", true, env(0))
		expect.equal(InputLogic.onInput(s2, "SetForward", true, env(0.2))[1], "SetStart", "F restarts")
		expect.equal(s2.setBack, false)
		expect.equal(s2.setChargeStart, 0.2)
	end)

	test("T-096 part 2: a new set press replaces an armed release", function()
		local s = InputLogic.new()
		InputLogic.armSet(s, 0, 0.5, false, BUFFER)
		expect.truthy(s.armedSet ~= nil, "armed")
		InputLogic.onInput(s, "SetBackward", true, env(0.05))
		expect.equal(s.armedSet, nil, "the new charge dropped the armed release")
		expect.equal(s.setBack, true)
	end)

	test(
		"T-096 part 2: diving sets: press in the hit window, carried charge, cancel in the recovery, dive pop held",
		function()
			local s = InputLogic.new()
			-- a press inside the open hit window charges; inside the recovery it is locked
			expect.equal(
				InputLogic.onInput(s, "SetForward", true, env(0, true, true))[1],
				"SetStart",
				"window open"
			)
			expect.equal(InputLogic.setHoldsDive(s), true, "a running set charge holds the dive pop")
			InputLogic.reset(s)
			expect.equal(
				#InputLogic.onInput(s, "SetForward", true, env(0, true, false)),
				0,
				"recovery: locked"
			)
			expect.equal(
				#InputLogic.onInput(s, "PrimaryHit", true, env(0, true, true)),
				0,
				"other presses still locked"
			)
			-- a charge started before the dive carries into it
			InputLogic.reset(s)
			InputLogic.onInput(s, "SetForward", true, env(0))
			InputLogic.onDiveStart(s)
			expect.equal(s.setCharging, true, "the dive start keeps the set charge")
			expect.equal(#InputLogic.step(s, env(0.1, true, true)), 0, "window open: still charging")
			local fx = InputLogic.step(s, env(0.6, true, false))
			expect.equal(fx[1], "SetCancel", "window closed: cancelled")
			expect.equal(s.setCharging, false)
			expect.equal(InputLogic.setHoldsDive(s), false)
			-- an armed release in the window holds the pop, then the window closing drops it
			InputLogic.armSet(s, 0.3, 0.2, false, BUFFER)
			expect.equal(InputLogic.setHoldsDive(s), true, "armed set holds the dive pop")
			expect.equal(InputLogic.step(s, env(0.56, true, false))[1], "SetCancel", "armed set dropped")
			expect.equal(s.armedSet, nil)
			-- not diving: step never cancels
			InputLogic.onInput(s, "SetForward", true, env(1))
			expect.equal(table.find(InputLogic.step(s, env(1.1)), "SetCancel"), nil, "not diving: no cancel")
			expect.equal(s.setCharging, true, "not diving: still charging")
		end
	)

	test("T-096 part 2: bufferStep fires at the interpolated entry, expires after the buffer", function()
		local v, at = InputLogic.bufferStep(1.0, 1.1, 1.05, 1.03, 0.5)
		expect.equal(v, "fire")
		expect.near(at :: number, 1.04, 1e-12, "entry = from + (t - from) x fraction")
		v, at = InputLogic.bufferStep(1.0, 1.1, 1.02, 0.99, 0)
		expect.equal(v, "fire")
		expect.near(at :: number, 1.0, 1e-12, "the sweep starts at the release, not the frame start")
		v = InputLogic.bufferStep(1.0, 1.1, 1.12, 1.09, 0.9)
		expect.equal(v, "expire", "entered after expires (1.117)")
		v = InputLogic.bufferStep(1.0, 1.1, 1.08, 1.06, nil)
		expect.equal(v, nil, "keep waiting")
		v = InputLogic.bufferStep(1.0, 1.1, 1.11, 1.08, nil)
		expect.equal(v, "expire", "past the buffer")
	end)
end
