--!strict
-- T-182 part C: the acceleration lean and drag (shared/AccelLean; MOTION_WEIGHT_BALANCE §3 items 4-5). Pure rows; the
-- BodyAnimator wiring (players + bots, the reset hooks) and the Studio strip are part A.
-- Rows: (1) L5: a velocity ramp whose kinks sit on every frame grid gives the same lean at 30 / 60 / 144 fps (to
-- float rounding: the filter is stepped exactly), and a one-frame velocity step agrees within its pulse width; (2) a sprint
-- start / hard stop at 30 / 60 / 144: >= 8 deg extra lean for ~0.15 s, forward on the start and back on the stop, one
-- overshoot, settled (< 1 deg) within 0.4 s, the shoulders trail >= 10 deg, wrists twice the shoulders, the knees bend
-- only on a back lean (StopKnees at a full stop lean; a start's overshoot only in proportion); (3) a turn leans into
-- it (roll from Bank x v^2 / r, right turn = roll -, left = roll +), a straight run at a steady speed and a turn on
-- the spot add nothing; (4) the head stays steady: the Neck takes the Root's pitch / roll back (FK: the head's up within 1 deg of the unleaned one at a combined lean);
-- (5) Max = 0 is off (zero pose at every frame, toPose empty) and turning it on at a steady run doesn't jump; (6) L6
-- exits: new / reset / dt <= 0 / NaN / dt > MaxDt / a teleport-sized velocity jump restart the filter at rest, the next
-- frames add nothing; (7) Config / TuneList (the research numbers, every key tunable, ranges hold the default);
-- (8) toPose: only PoseMath joints, zero joints left out, PoseMath.add applies it; (9) visual only: nothing outside
-- src/client requires AccelLean.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-06):
--   (m1) filterStep as one explicit Euler step (x += dx dt; dx += (w^2 (u - x) - 2 z w dx) dt): rows 1 and 2 fail.
--   (m2) Root pitch = +lean (a start leans back): row 2 fails.
--   (m3) Root roll = +Bank x side (leans out of the turn): row 3 fails.
--   (m4) no SnapSpeed restart (a teleport's jump feeds the filter): row 6 fails.
--   (m5) Neck pitch = +HeadHold x pitch (doubles the head's tilt): row 4 fails.
--   (m6) read without the Max <= 0 early return (Max 0 clamps the lean only): row 5 fails (drag / neck still move).
--   (m7) knees on a start too (stopShare from |lean|): rows 2 and 8 fail.

local fs = require("@lune/fs")
local AccelLean = require("../src/shared/AccelLean")
local Config = require("../src/shared/Config")
local PoseMath = require("../src/shared/PoseMath")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local CFG = Config.Anim.AccelLean
local SPRINT = Config.Movement.SprintSpeed :: number
local LOOK = Vector3.new(0, 0, -1)
local FPS = { 30, 60, 144 }

local function params(over: { [string]: number }?): AccelLean.Params
	local p = AccelLean.params(function(path: string): number
		local key = string.sub(path, #"Anim.AccelLean." + 1)
		return (CFG :: any)[key] :: number
	end)
	for k, v in over or {} do
		(p :: any)[k] = v
	end
	return p
end

type Sample = { t: number, o: AccelLean.Out }

-- Plays `dur` s at `fps` with the root's ground speed `speed(t)` along LOOK (studs/s). Returns every frame's output.
local function play(fps: number, dur: number, speed: (number) -> number, p: AccelLean.Params): { Sample }
	local st = AccelLean.new()
	local dt = 1 / fps
	local out: { Sample } = {}
	local n = math.floor(dur * fps + 0.5)
	for k = 0, n do
		local t = k * dt
		local o = AccelLean.step(st, LOOK * speed(t), LOOK, dt, p)
		table.insert(out, { t = t, o = o })
	end
	return out
end

-- Speed ramp from `a` to `b` over [t0, t1] (linear).
local function ramp(a: number, b: number, t0: number, t1: number): (number) -> number
	return function(t: number): number
		local s = if t1 <= t0 then (if t >= t0 then 1 else 0) else math.clamp((t - t0) / (t1 - t0), 0, 1)
		return a + (b - a) * s
	end
end

local function fmt(x: number): string
	return string.format("%.3f", x)
end

type Shape = {
	peak: number,
	peakT: number,
	above8: number,
	settle: number,
	crossings: number,
	overshoot: number,
}

-- The lean's shape after a velocity change at `t0`: peak (signed), its time, time spent >= 8 deg, the last time
-- |pitch| > 1 (from t0), sign changes past 1 deg (the settle line), and the largest opposite-sign lean.
local function shape(run: { Sample }, t0: number, field: string?): Shape
	local f = field or "pitch"
	local peak, peakT, above8, settle = 0, 0, 0, 0
	local dt = run[2].t - run[1].t
	for _, s in run do
		local v = (s.o :: any)[f] :: number
		if math.abs(v) > math.abs(peak) then
			peak, peakT = v, s.t - t0
		end
		if math.abs(v) >= 8 then
			above8 += dt
		end
		if math.abs(v) > 1 then
			settle = s.t - t0
		end
	end
	local crossings, overshoot, sign = 0, 0, 0
	for _, s in run do
		local v = (s.o :: any)[f] :: number
		if math.abs(v) > 1 then
			local sg = if v > 0 then 1 else -1
			if sign ~= 0 and sg ~= sign then
				crossings += 1
			end
			sign = sg
		end
		if v * peak < 0 then
			overshoot = math.max(overshoot, math.abs(v))
		end
	end
	return {
		peak = peak,
		peakT = peakT,
		above8 = above8,
		settle = settle,
		crossings = crossings,
		overshoot = overshoot,
	}
end

return function(test: any)
	test(
		"1. L5: the lean agrees at 30 / 60 / 144 fps (ramp to rounding, one-frame step within its pulse)",
		function()
			local p = params()
			-- the ramp's kinks (0.5 s, 2/3 s) sit on all three frame grids; compare on the 1/6 s grid every rate shares,
			-- plus the shared 30 fps samples between 30 and 60
			local sp = ramp(0, SPRINT, 0.5, 2 / 3)
			local runs = {}
			for _, fps in FPS do
				runs[fps] = play(fps, 1.5, sp, p)
			end
			for k = 0, 9 do
				local a = runs[30][5 * k + 1].o
				local b = runs[60][10 * k + 1].o
				local c = runs[144][24 * k + 1].o
				for _, f in { "pitch", "shoulders", "wrists", "fwd" } do
					local va, vb, vc = (a :: any)[f], (b :: any)[f], (c :: any)[f]
					expect.near(vb, va, 1e-4, `{f} at t {fmt(k / 6)}: 60 fps {fmt(vb)} vs 30 fps {fmt(va)}`)
					expect.near(vc, va, 1e-4, `{f} at t {fmt(k / 6)}: 144 fps {fmt(vc)} vs 30 fps {fmt(va)}`)
				end
			end
			for k = 0, 45 do
				expect.near(
					runs[60][2 * k + 1].o.pitch,
					runs[30][k + 1].o.pitch,
					1e-4,
					`pitch at frame {k} of 30 fps`
				)
			end
			-- a small (unclamped) one-frame step: the same peak within 12 % and the same timing within the slowest frame
			local small = params()
			local step = ramp(0, 3, 0.5, 0.5)
			local ref = shape(play(144, 1.5, step, small), 0.5, "fwd")
			for _, fps in { 30, 60 } do
				local s = shape(play(fps, 1.5, step, small), 0.5, "fwd")
				expect.truthy(
					math.abs(s.peak - ref.peak) <= 0.12 * math.abs(ref.peak),
					`step peak {fmt(s.peak)} at {fps} vs {fmt(ref.peak)} at 144`
				)
				expect.truthy(
					math.abs(s.peakT - ref.peakT) <= 1 / 30 + 1e-9,
					`step peak time {fmt(s.peakT)} at {fps}`
				)
				expect.truthy(
					math.abs(s.settle - ref.settle) <= 1 / 30 + 1e-9,
					`step settle {fmt(s.settle)} at {fps}`
				)
			end
		end
	)

	test(
		"2. sprint start / hard stop: >= 8 deg for ~0.15 s, one overshoot, settled in 0.4 s, arms trail, stop knees",
		function()
			local p = params()
			for _, fps in FPS do
				for _, case in { { name = "start", a = 0, b = SPRINT }, { name = "stop", a = SPRINT, b = 0 } } do
					-- the Humanoid reaches its speed within a few frames on the floor: a 0.05 s ramp
					local run = play(fps, 1.5, ramp(case.a, case.b, 0.5, 0.55), p)
					local s = shape(run, 0.5)
					local tag = `{case.name} @ {fps}`
					if case.name == "start" then
						expect.truthy(s.peak <= -8, `{tag}: forward lean {fmt(s.peak)} (Root - = forward)`)
					else
						expect.truthy(s.peak >= 8, `{tag}: back lean {fmt(s.peak)}`)
					end
					expect.truthy(
						s.above8 >= 0.1 and s.above8 <= 0.25,
						`{tag}: {fmt(s.above8)} s at >= 8 deg`
					)
					expect.truthy(s.crossings == 1, `{tag}: {s.crossings} sign changes (one overshoot)`)
					expect.truthy(
						s.overshoot >= 1 and s.overshoot <= 0.5 * math.abs(s.peak),
						`{tag}: overshoot {fmt(s.overshoot)}`
					)
					expect.truthy(s.settle <= 0.4, `{tag}: still > 1 deg at {fmt(s.settle)} s`)
					expect.truthy(math.abs(s.peak) <= CFG.Max + 1e-9, `{tag}: past Max`)
					local sh = shape(run, 0.5, "shoulders")
					if case.name == "start" then
						expect.truthy(
							sh.peak <= -10,
							`{tag}: shoulders trail {fmt(sh.peak)} (pitch - = back)`
						)
					else
						expect.truthy(sh.peak >= 10, `{tag}: shoulders thrown forward {fmt(sh.peak)}`)
					end
					local knees = 0
					for _, f in run do
						local o = f.o
						if math.abs(o.shoulders) < CFG.DragMax - 1e-9 then
							expect.near(
								o.wrists,
								2 * o.shoulders,
								1e-9,
								`{tag}: wrists = 2 x shoulders at {fmt(f.t)}`
							)
						end
						knees = math.min(knees, o.knees)
						if o.pitch <= 0 then
							expect.near(o.knees, 0, 1e-9, `{tag}: knees bend on a forward lean at {fmt(f.t)}`)
						end
					end
					if case.name == "stop" then
						expect.near(knees, CFG.StopKnees, 1e-6, `{tag}: knees at the full stop lean`)
					else
						-- a start bends the knees only on its overshoot's back lean, in proportion (catching the weight)
						local most = CFG.StopKnees * s.overshoot / CFG.Max
						expect.truthy(
							knees >= most - 1e-6,
							`{tag}: knees {fmt(knees)} past the overshoot's {fmt(most)}`
						)
					end
				end
			end
		end
	)

	test(
		"3. turns lean in (roll from Bank x v^2 / r), a steady straight run or a turn on the spot adds nothing",
		function()
			local p = params()
			local r, fps = 12, 60
			local w = SPRINT / r
			for _, dir in { 1, -1 } do -- 1 = turning right (clockwise from above), -1 = left
				local st = AccelLean.new()
				local o: AccelLean.Out = AccelLean.ZERO
				for k = 0, 120 do
					local th = dir * w * k / fps
					-- heading starts along -Z; a right turn rotates the look toward +X
					local look = Vector3.new(math.sin(th), 0, -math.cos(th))
					o = AccelLean.step(st, look * SPRINT, look, 1 / fps, p)
				end
				local want = math.clamp(CFG.Bank * SPRINT * SPRINT / r, -CFG.Max, CFG.Max)
				local tag = if dir == 1 then "right turn" else "left turn"
				expect.near(
					o.side,
					dir * SPRINT * SPRINT / r,
					0.03 * SPRINT * SPRINT / r,
					`{tag}: side accel`
				)
				expect.near(o.roll, -dir * want, 0.05 * want, `{tag}: roll {fmt(o.roll)} (roll + = left)`)
				-- the filter lags the turning acceleration by ~2 Damp w_turn / w (0.11 rad here): a small forward share, < 1 deg
				expect.truthy(math.abs(o.pitch) < 1, `{tag}: steady turn pitch {fmt(o.pitch)}`)
			end
			-- straight at a steady speed, then spinning on the spot (look changes, no velocity)
			local st = AccelLean.new()
			for k = 0, 60 do
				local o = AccelLean.step(st, LOOK * SPRINT, LOOK, 1 / 60, p)
				expect.near(o.pitch + o.roll + o.shoulders + o.knees, 0, 1e-9, `steady run frame {k}`)
			end
			local spin = AccelLean.new()
			for k = 0, 60 do
				local th = k * 0.2
				local o =
					AccelLean.step(spin, Vector3.zero, Vector3.new(math.sin(th), 0, -math.cos(th)), 1 / 60, p)
				expect.near(math.abs(o.pitch) + math.abs(o.roll), 0, 1e-9, `turn on the spot frame {k}`)
			end
		end
	)

	test("4. the head stays steady: the Neck takes the Root's lean back (FK within 1 deg)", function()
		local p = params()
		local o = AccelLean.read(Vector3.new(60, 0, -90), LOOK, p) -- forward 90 (clamped 12), side 60 (bank 4.8)
		expect.truthy(
			math.abs(o.pitch) > 10 and math.abs(o.roll) > 4,
			`a combined lean ({fmt(o.pitch)}, {fmt(o.roll)})`
		)
		expect.near(o.neckPitch, -o.pitch, 1e-9, "neck pitch")
		expect.near(o.neckRoll, -o.roll, 1e-9, "neck roll")
		local root = PoseMath.toCFrame("Root", { pitch = o.pitch, roll = o.roll })
		local neck = PoseMath.toCFrame("Neck", { pitch = o.neckPitch, roll = o.neckRoll })
		local up = (root.Rotation * neck.Rotation).UpVector
		local trunkUp = root.Rotation.UpVector
		local err = math.deg(math.acos(math.clamp(up.Y, -1, 1)))
		local lean = math.deg(math.acos(math.clamp(trunkUp.Y, -1, 1)))
		expect.truthy(lean > 10, `the trunk leans {fmt(lean)} deg`)
		expect.truthy(err <= 1, `the head tilts {fmt(err)} deg with the Neck's take-back`)
		local half = AccelLean.read(Vector3.new(60, 0, -90), LOOK, params({ headHold = 0.5 }))
		expect.near(half.neckPitch, -0.5 * half.pitch, 1e-9, "HeadHold 0.5 takes half back")
	end)

	test("5. Max = 0 is off at every frame; turning it on at a steady run doesn't jump", function()
		local off = params({ max = 0 })
		local st = AccelLean.new()
		local sp = ramp(0, SPRINT, 0.2, 0.25)
		for k = 0, 90 do
			local o = AccelLean.step(st, LOOK * sp(k / 60), LOOK, 1 / 60, off)
			for _, f in { "pitch", "roll", "knees", "shoulders", "wrists", "neckPitch", "neckRoll" } do
				expect.equal((o :: any)[f], 0, `Max 0: {f} at frame {k}`)
			end
			expect.truthy(next(AccelLean.toPose(o)) == nil, `Max 0: toPose empty at frame {k}`)
		end
		-- the filter ran: the start settled, so switching on at 1.5 s reads (almost) nothing
		local on = params()
		local o = AccelLean.step(st, LOOK * SPRINT, LOOK, 1 / 60, on)
		expect.truthy(math.abs(o.pitch) < 0.5, `switching on at a steady run: {fmt(o.pitch)}`)
	end)

	test(
		"6. L6 exits: new / reset / bad dt / NaN / a long frame / a teleport restart the filter at rest",
		function()
			local p = params()
			local function warm(): AccelLean.State
				local st = AccelLean.new()
				local sp = ramp(0, SPRINT, 0, 0.05)
				for k = 0, 6 do
					AccelLean.step(st, LOOK * sp(k / 60), LOOK, 1 / 60, p)
				end
				expect.truthy(st.x.Magnitude > 1, "warm: the filter is moving")
				return st
			end
			local first = AccelLean.step(AccelLean.new(), LOOK * SPRINT, LOOK, 1 / 60, p)
			expect.equal(first.pitch, 0, "the first frame after new() adds nothing (no previous velocity)")
			local cases: { [string]: (AccelLean.State) -> AccelLean.Out } = {
				["dt 0"] = function(st)
					return AccelLean.step(st, LOOK * SPRINT, LOOK, 0, p)
				end,
				["dt < 0"] = function(st)
					return AccelLean.step(st, LOOK * SPRINT, LOOK, -1 / 60, p)
				end,
				["dt NaN"] = function(st)
					return AccelLean.step(st, LOOK * SPRINT, LOOK, 0 / 0, p)
				end,
				["dt > MaxDt"] = function(st)
					return AccelLean.step(st, LOOK * SPRINT, LOOK, CFG.MaxDt + 0.01, p)
				end,
				["velocity NaN"] = function(st)
					return AccelLean.step(st, Vector3.new(0 / 0, 0, 0), LOOK, 1 / 60, p)
				end,
				["teleport jump"] = function(st)
					return AccelLean.step(st, LOOK * (SPRINT + CFG.SnapSpeed + 1), LOOK, 1 / 60, p)
				end,
				["reset"] = function(st)
					AccelLean.reset(st)
					return AccelLean.ZERO
				end,
			}
			for name, fn in cases do
				local st = warm()
				local o = fn(st)
				expect.equal(o.pitch, 0, `{name}: this frame adds nothing`)
				expect.equal(st.x, Vector3.zero, `{name}: the filter is at rest`)
				expect.equal(st.dx, Vector3.zero, `{name}: the filter rate is at rest`)
				-- the next frames at the speed it now has add nothing (no spike from the gap)
				local v = if name == "teleport jump"
					then LOOK * (SPRINT + CFG.SnapSpeed + 1)
					else LOOK * SPRINT
				for k = 1, 30 do
					local n = AccelLean.step(st, v, LOOK, 1 / 60, p)
					expect.near(n.pitch, 0, 1e-9, `{name}: frame {k} after`)
				end
			end
			-- a real stop of a sprint is not a teleport
			expect.truthy(SPRINT < CFG.SnapSpeed, "SnapSpeed above a sprint's one-frame stop")
		end
	)

	test(
		"7. Config / TuneList: the research numbers, every key tunable, the defaults inside the ranges",
		function()
			expect.equal(CFG.PerAccel, 0.12, "PerAccel")
			expect.equal(CFG.Max, 12, "Max")
			expect.equal(CFG.Bank, 0.08, "Bank")
			expect.equal(CFG.Freq, 3, "Freq")
			expect.equal(CFG.Damp, 0.5, "Damp")
			expect.equal(CFG.StopKnees, -10, "StopKnees")
			expect.truthy(CFG.Damp > 0 and CFG.Damp < 1, "Damp underdamped")
			local byPath = {}
			for _, e in TuneList.Entries do
				byPath[e.path] = e
			end
			for key, v in CFG do
				local e = byPath["Anim.AccelLean." .. key]
				expect.truthy(e ~= nil, `Anim.AccelLean.{key} in TuneList`)
				expect.truthy(v >= e.min and v <= e.max, `Anim.AccelLean.{key} inside its range`)
			end
			expect.equal(byPath["Anim.AccelLean.Max"].min, 0, "Max can reach 0 (off)")
		end
	)

	test("8. toPose: PoseMath joints only, zero joints left out, PoseMath.add applies it", function()
		local known = {}
		for _, j in PoseMath.Joints do
			known[j] = true
		end
		local o = AccelLean.read(Vector3.new(30, 0, 90), LOOK, params()) -- a stop (back lean) + a right-hand turn
		local pose = AccelLean.toPose(o)
		for name in pose do
			expect.truthy(known[name] == true, `{name} is a PoseMath joint`)
		end
		for _, j in
			{
				"Root",
				"Neck",
				"LeftKnee",
				"RightKnee",
				"LeftShoulder",
				"RightShoulder",
				"LeftWrist",
				"RightWrist",
			}
		do
			expect.truthy(pose[j] ~= nil, `{j} present`)
		end
		local base = { Root = { pitch = -10 }, LeftKnee = { pitch = -40 } }
		local sum = PoseMath.add(base :: any, pose :: any)
		expect.near(sum.Root.pitch :: number, -10 + o.pitch, 1e-9, "Root pitch added")
		expect.near(sum.LeftKnee.pitch :: number, -40 + o.knees, 1e-9, "knees added")
		local start = AccelLean.toPose(AccelLean.read(Vector3.new(0, 0, -50), LOOK, params()))
		expect.truthy(start.LeftKnee == nil, "a start leaves the knees out")
	end)

	test("9. visual only: nothing outside src/client requires AccelLean", function()
		local readers = {}
		local function scan(dir: string)
			for _, name in fs.readDir(dir) do
				local path = `{dir}/{name}`
				if fs.isDir(path) then
					scan(path)
				elseif string.find(fs.readFile(path), 'require%("[%./%w]*AccelLean"%)') then
					table.insert(readers, path)
				end
			end
		end
		scan("src")
		for _, path in readers do
			expect.truthy(string.sub(path, 1, 11) == "src/client/", `{path} requires AccelLean (visual only)`)
		end
	end)
end
