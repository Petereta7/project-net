--!strict
-- T-169.1: shared/PoseStepper, the anime style's held poses. Rows: defaults; StepRate 0 hands back the live pose itself
-- (--same); ticks fall on origin + k / rate and draw the live pose; the hold drifts HoldDrift x u toward the live pose
-- and never freezes; 30 / 60 / 144 fps draw the same pose at the same time (exact where frames land on ticks, within one
-- frame of tick lateness at 144); a contact draws the exact live pose and re-phases the clock; a clock step back or a
-- rate change snaps; every joint (Root offset included) is stepped.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-03):
--   (m1) step ignores `contact` (drop `or contact`): row 5 fails (the contact frame draws the held pose).
--   (m2) the drift as a per-frame fraction (w = drift, not drift x u): row 4 (fps) and row 3 (drift share) fail.
--   (m3) no tick between contacts (`k > state.index + 1`): rows 2-5 fail (every other tick missed).
--   (m4) StepRate 0 returns a copy (`table.clone(live)`): row 1 fails (not the live table).

local Config = require("../src/shared/Config")
local PoseMath = require("../src/shared/PoseMath")
local PoseStepper = require("../src/shared/PoseStepper")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

type Pose = PoseMath.Pose

-- A live pose moving at a steady speed: Shoulder pitch 100 deg/s, Hip yaw -40 deg/s, Root offset Y 0.5 stud/s.
local function liveAt(t: number): Pose
	return {
		RightShoulder = { pitch = 100 * t },
		LeftHip = { yaw = -40 * t },
		Root = { offset = Vector3.new(0, 0.5 * t, 0) },
	}
end

local P = { rate = 15, drift = 0.15 }

-- The ideal drawn shoulder pitch at t (ticks exactly on k / rate from origin 0): held = live at the tick, eased
-- drift x u toward the live pose.
local function ideal(t: number, p: PoseStepper.Params): number
	local c = t * p.rate
	local k = math.floor(c + 1e-9)
	local u = c - k
	local held = 100 * k / p.rate
	return held + p.drift * u * (100 * t - held)
end

type Frame = { t: number, pitch: number, ticked: boolean, pose: Pose, live: Pose }

-- Runs the stepper at `fps` for `dur` s from t = 0 (times as i / fps, the way a clock reads them).
local function run(fps: number, dur: number, p: PoseStepper.Params, contactAt: number?): { Frame }
	local st = PoseStepper.new()
	local out: { Frame } = {}
	local contactDone = false
	for i = 0, math.floor(dur * fps) do
		local t = i / fps
		local contact = false
		if contactAt ~= nil and not contactDone and t >= contactAt then
			contact, contactDone = true, true
		end
		local live = liveAt(t)
		local drawn, ticked = PoseStepper.step(st, live, t, contact, p)
		table.insert(
			out,
			{ t = t, pitch = drawn.RightShoulder.pitch :: number, ticked = ticked, pose = drawn, live = live }
		)
	end
	return out
end

local function tickTimes(frames: { Frame }): { number }
	local out = {}
	for _, f in frames do
		if f.ticked then
			table.insert(out, f.t)
		end
	end
	return out
end

return function(test)
	test("T-169.1 row 0: defaults StepRate 15, HoldDrift 0.15, both live-tunable (TuneList)", function()
		local style = Config.Anim.Style :: any
		expect.equal(style.StepRate, 15)
		expect.near(style.HoldDrift, 0.15, 1e-12)
		local d = PoseStepper.defaults()
		expect.equal(d.rate, 15)
		expect.near(d.drift, 0.15, 1e-12)
		expect.truthy(TuneList.defaultOf("Anim.Style.StepRate") == 15, "StepRate in TuneList")
		expect.truthy(TuneList.defaultOf("Anim.Style.HoldDrift") ~= nil, "HoldDrift in TuneList")
	end)

	test(
		"T-169.1 row 1: StepRate 0 = off, the live pose table itself every frame (--same), nothing ticks",
		function()
			local st = PoseStepper.new()
			for i = 0, 60 do
				local live = liveAt(i / 60)
				local drawn, ticked = PoseStepper.step(st, live, i / 60, i == 30, { rate = 0, drift = 0.15 })
				expect.truthy(drawn == live, `frame {i}: the live table`)
				expect.truthy(not ticked, `frame {i}: no tick`)
			end
			expect.equal(st.held, nil, "off keeps no held pose")
		end
	)

	test(
		"T-169.1 row 2: ticks fall on k / 15 s (15 per s at 30 / 60 / 144 fps) and a tick draws the live pose",
		function()
			for _, fps in { 30, 60, 144 } do
				local frames = run(fps, 2, P)
				local ticks = tickTimes(frames)
				expect.equal(#ticks, 31, `{fps} fps: ticks over 2 s (t = 0 .. 2 inclusive)`)
				for k, t in ticks do
					local due = (k - 1) / 15
					expect.truthy(
						t >= due - 1e-9 and t < due + 1 / fps,
						`{fps} fps tick {k} at {t}, due {due}`
					)
				end
				for _, f in frames do
					if f.ticked then
						expect.truthy(f.pose == f.live, `{fps} fps: the tick at {f.t} draws the live table`)
					end
				end
			end
		end
	)

	test("T-169.1 row 3: the hold drifts HoldDrift x u toward the live pose and never freezes", function()
		local frames = run(60, 1, P)
		for i = 2, #frames do
			local a, b = frames[i - 1], frames[i]
			if not b.ticked then
				expect.truthy(b.pitch > a.pitch, `t {b.t}: the held pose still moves`)
				expect.near(b.pitch, ideal(b.t, P), 1e-9, `t {b.t}: drift x u`)
			end
		end
		-- The last frame before tick 4 (t 0.25, u 0.75): 0.15 x 0.75 of the way from the held pose to the live one.
		local f = frames[15] -- t = 14 / 60
		local held = 100 * 3 / 15
		expect.near(f.pitch, held + 0.15 * 0.5 * (100 * f.t - held), 1e-9, "u 0.5 at 14 / 60")
		-- The drawn pose lags the live one between ticks (held), and catches it on the tick.
		expect.truthy(frames[15].pitch < 100 * frames[15].t - 1, "held behind live mid-step")
		-- Drift 0 = a frozen hold between ticks.
		local still = run(60, 0.2, { rate = 15, drift = 0 })
		expect.near(still[3].pitch, 0, 1e-12, "drift 0 holds the tick's pose")
	end)

	test("T-169.1 row 4: 30 / 60 / 144 fps draw the same pose at the same time", function()
		-- 30 and 60 fps land frames on every tick: exact against the ideal (and so against each other).
		for _, fps in { 30, 60 } do
			for _, f in run(fps, 2, P) do
				expect.near(f.pitch, ideal(f.t, P), 1e-9, `{fps} fps t {f.t}`)
			end
		end
		-- 144 fps takes each tick's pose up to one frame late: within the live motion of one frame (100 / 144 deg).
		local worst = 0
		for _, f in run(144, 2, P) do
			worst = math.max(worst, math.abs(f.pitch - ideal(f.t, P)))
		end
		expect.truthy(worst <= 100 / 144 + 1e-9, `144 fps worst {worst} <= one frame of motion`)
		-- Every joint steps, not only the shoulder: the Root offset and the hip are held with it.
		local f = run(60, 0.5, P)[10] -- t 9 / 60, after tick 2 (8 / 60)
		local u = 9 / 60 * 15 - 2
		local heldY = 0.5 * 2 / 15
		expect.near(
			(f.pose.Root.offset :: Vector3).Y,
			heldY + 0.15 * u * (0.5 * 9 / 60 - heldY),
			1e-6,
			"Root offset held (Vector3 float32)"
		)
		expect.near(
			f.pose.LeftHip.yaw :: number,
			-40 * 2 / 15 + 0.15 * u * (-40 * 9 / 60 + 40 * 2 / 15),
			1e-9,
			"hip held"
		)
	end)

	test("T-169.1 row 5: a contact draws the exact live pose and re-phases the clock there", function()
		for _, fps in { 30, 60, 144 } do
			local contactAt = 0.31 -- mid-step (tick 4 at 0.2667, tick 5 at 0.3333)
			local frames = run(fps, 1, P, contactAt)
			local cIndex
			for i, f in frames do
				if f.t >= contactAt then
					cIndex = i
					break
				end
			end
			local c = frames[cIndex]
			expect.truthy(c.ticked and c.pose == c.live, `{fps} fps: the contact frame draws the live table`)
			-- The next ticks fall on contact + k / 15, not on the old k / 15 grid.
			local after = {}
			for i = cIndex + 1, #frames do
				if frames[i].ticked then
					table.insert(after, frames[i].t)
				end
			end
			for k = 1, 3 do
				local due = c.t + k / 15
				expect.truthy(
					after[k] >= due - 1e-9 and after[k] < due + 1 / fps,
					`{fps} fps tick {k} after the contact`
				)
			end
		end
	end)

	test("T-169.1 row 6: a clock step back or a rate change snaps; reset forgets the held pose", function()
		local st = PoseStepper.new()
		PoseStepper.step(st, liveAt(0), 0, false, P)
		local mid = PoseStepper.step(st, liveAt(0.03), 0.03, false, P)
		expect.truthy(mid ~= nil and math.abs((mid.RightShoulder.pitch :: number) - 3) > 1, "mid-step held")
		local back, ticked = PoseStepper.step(st, liveAt(0.01), 0.01, false, P)
		expect.truthy(ticked and back.RightShoulder.pitch == 1, "a step back snaps to live")
		expect.near(PoseStepper.nextTick(st), 0.01 + 1 / 15, 1e-12, "and re-phases")
		local live = liveAt(0.02)
		local r, rt = PoseStepper.step(st, live, 0.02, false, { rate = 12, drift = 0.15 })
		expect.truthy(rt and r == live, "a rate change snaps")
		PoseStepper.reset(st)
		local live2 = liveAt(0.03)
		local s, st2 = PoseStepper.step(st, live2, 0.03, false, { rate = 12, drift = 0.15 })
		expect.truthy(st2 and s == live2, "reset: the next frame snaps")
	end)
end
