--!strict
-- T-199: the crowd that builds over a rally and the near-miss cues (RallyAudio).
-- Mutation notes (each fails a row here): intensity not a running peak (a slow touch lowers it) -> "monotone";
-- the cap dropped -> "capped"; the serve counted as a touch -> "0 at the serve"; reset not clearing touches ->
-- "reset on a new rally"; swell without the once-per-rally latch -> "swell once"; SizeGrowth cap removed -> "size
-- cap"; landing JustOut ignored (every out = "out") -> the classifier's just-out rows; landing on the worse axis
-- replaced by the X axis only -> the sideline just-out / corner rows; pingPitch slope reversed -> "ping pitch";
-- antennaHit ignoring Z -> the wide-ball row; slew jumping to the target -> "bed eases".

local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local RallyAudio = require("../src/shared/RallyAudio")
local expect = require("./expect")

local R = Config.Audio.Rally
local M = Config.Audio.NearMiss

return function(test)
	test(
		"T-199: intensity is 0 at the serve, rises with every touch, never drops in a rally, capped at 1",
		function()
			local s = RallyAudio.new()
			local i0 = RallyAudio.touch(s, 120, true) -- the serve itself
			expect.equal(i0, 0, "0 at the serve")
			expect.equal(s.touches, 0, "the serve is not counted")
			-- fast and slow touches mixed: a slow set after a hard spike must not lower it
			local speeds = { 40, 30, 110, 25, 90, 20, 130, 15, 100, 35, 120, 10, 140, 30 }
			local last = 0
			for n, v in speeds do
				local i = RallyAudio.touch(s, v, false)
				expect.truthy(i >= last, `monotone at touch {n} ({last} -> {i})`)
				expect.truthy(i <= 1, `capped at touch {n} ({i})`)
				if n <= R.FullTouches then
					expect.truthy(i > last, `rises at touch {n} before full ({last} -> {i})`)
				end
				last = i
			end
			-- all at full speed: exactly 1 at FullTouches, still 1 after
			local f = RallyAudio.new()
			local i = 0
			for _ = 1, R.FullTouches + 4 do
				i = RallyAudio.touch(f, R.FullSpeed * 2, false)
			end
			expect.near(i, 1, 1e-9, "capped at 1")
			expect.near(
				RallyAudio.raw(R.FullTouches, R.FullSpeed),
				1,
				1e-9,
				"full at FullTouches x FullSpeed"
			)
			expect.near(
				RallyAudio.raw(1, 0),
				R.SpeedFloor / R.FullTouches,
				1e-9,
				"one slow touch = the floor share"
			)
			expect.equal(RallyAudio.raw(0, 100), 0, "no touch = 0")
			-- unknown speeds count as 0, never NaN
			local nan = RallyAudio.touch(RallyAudio.new(), 0 / 0, false)
			expect.truthy(nan == nan and nan > 0, `NaN speed -> a slow touch ({nan})`)
		end
	)

	test("T-199: reset on a new rally (a serve touch or the toss's reset) starts again from 0", function()
		local s = RallyAudio.new()
		for _ = 1, 10 do
			RallyAudio.touch(s, 100, false)
		end
		expect.truthy(s.intensity > 0.9, "a long rally is loud")
		expect.equal(RallyAudio.touch(s, 100, true), 0, "the next serve -> 0")
		expect.equal(s.touches, 0, "touches cleared")
		expect.equal(s.speedSum, 0, "speeds cleared")
		local first = RallyAudio.touch(s, 100, false)
		expect.near(first, RallyAudio.raw(1, 100), 1e-9, "the first touch of the new rally starts low")
		RallyAudio.reset(s)
		expect.equal(s.intensity, 0, "reset -> 0")
		expect.equal(s.swelled, false, "reset clears the swell")
	end)

	test("T-199: the 8th touch is bigger than the 1st, size growth capped at +15 %", function()
		local s = RallyAudio.new()
		local first = RallyAudio.sizeScale(RallyAudio.touch(s, 60, false))
		local eighth = first
		for _ = 2, 8 do
			eighth = RallyAudio.sizeScale(RallyAudio.touch(s, 60, false))
		end
		expect.truthy(eighth > first, `8th {eighth} > 1st {first}`)
		expect.equal(RallyAudio.sizeScale(0), 1, "no growth at the serve")
		expect.truthy(RallyAudio.sizeScale(1) <= 1.15 + 1e-9, "size cap")
		expect.truthy(RallyAudio.sizeScale(5) <= 1.15 + 1e-9, "size cap past 1")
		expect.truthy(R.SizeGrowth <= 0.15, "Config respects the task's +15 % cap")
		expect.near(RallyAudio.bedGain(0), R.BedLow, 1e-9, "bed low at the serve")
		expect.near(RallyAudio.bedGain(1), 1, 1e-9, "bed full at full intensity")
		expect.truthy(RallyAudio.bedGain(0.5) > RallyAudio.bedGain(0.25), "bed rises with intensity")
	end)

	test("T-199: the crowd swell starts once per rally, when the intensity first reaches SwellAt", function()
		local s = RallyAudio.new()
		local swells = 0
		local at: number? = nil
		for n = 1, 16 do
			local i, swell = RallyAudio.touch(s, R.FullSpeed, false)
			if swell then
				swells += 1
				at = at or n
				expect.truthy(i >= R.SwellAt, "swells at SwellAt")
			end
		end
		expect.equal(swells, 1, "swell once")
		expect.equal(at, math.ceil(R.SwellAt * R.FullTouches - 1e-9), "on the touch that reaches SwellAt")
		RallyAudio.touch(s, 0, true)
		local again = 0
		for _ = 1, 16 do
			local _, swell = RallyAudio.touch(s, R.FullSpeed, false)
			again += if swell then 1 else 0
		end
		expect.equal(again, 1, "once again in the next rally")
		-- a short rally never swells
		local short = RallyAudio.new()
		for _ = 1, 3 do
			local _, swell = RallyAudio.touch(short, R.FullSpeed, false)
			expect.equal(swell, false, "3 touches: no swell")
		end
	end)

	test("T-199: isServeTouch: the flag, a float serve, or the ball on a toss path", function()
		expect.equal(RallyAudio.isServeTouch("Spike", true, nil), true, "flagged jump serve")
		expect.equal(RallyAudio.isServeTouch("Serve", nil, nil), true, "float serve")
		expect.equal(RallyAudio.isServeTouch("Spike", nil, "JumpToss"), true, "own predicted jump serve")
		expect.equal(RallyAudio.isServeTouch("Serve", nil, "Toss"), true, "own predicted float serve")
		expect.equal(RallyAudio.isServeTouch("Receive", nil, "Spike"), false, "a receive")
		expect.equal(RallyAudio.isServeTouch("Spike", nil, "Set"), false, "a rally spike")
		expect.equal(RallyAudio.isServeTouch("Receive", nil, nil), false, "no path")
	end)

	test("T-199: near-miss classifier: in / just out / out by the worse axis", function()
		local hl, hw = Court.halfLength(), Court.halfWidth()
		local J = M.JustOut
		local cases: { { any } } = {
			{ Vector3.new(0, 1, 0), "in", "centre" },
			{ Vector3.new(-hl, 1, hw), "in", "on the corner lines" },
			{ Vector3.new(hl - 0.2, 1, 0), "in", "just in" },
			{ Vector3.new(hl + 0.3, 1, 0), "justOut", "0.3 past the baseline" },
			{ Vector3.new(-hl - J, 1, 0), "justOut", "JustOut past the far baseline" },
			{ Vector3.new(3, 1, hw + 0.8 * J), "justOut", "past a sideline" },
			{ Vector3.new(4, 1, -hw - 0.5 * J), "justOut", "past the other sideline" },
			{ Vector3.new(hl + J + 0.2, 1, 0), "out", "past JustOut (baseline)" },
			{ Vector3.new(0, 1, hw + J + 0.2), "out", "past JustOut (sideline)" },
			{ Vector3.new(hl + 0.3, 1, hw + J + 0.5), "out", "corner: the worse axis decides" },
			{ Vector3.new(hl + 20, 1, 0), "out", "far out" },
		}
		for _, c in cases do
			expect.equal(RallyAudio.landing(c[1]), c[2], c[3])
		end
	end)

	test("T-199: ping pitch follows the ball's speed, 0.8 -> 1.3", function()
		expect.near(RallyAudio.pingPitch(0), M.PingLow, 1e-9, "stopped")
		expect.near(RallyAudio.pingPitch(M.PingSlow), M.PingLow, 1e-9, "slow")
		expect.near(RallyAudio.pingPitch(M.PingFast), M.PingHigh, 1e-9, "fast")
		expect.near(RallyAudio.pingPitch(M.PingFast * 3), M.PingHigh, 1e-9, "faster is capped")
		expect.near(RallyAudio.pingPitch(nil), M.PingLow, 1e-9, "unknown")
		expect.near(RallyAudio.pingPitch(0 / 0), M.PingLow, 1e-9, "NaN")
		expect.equal(M.PingLow, 0.8, "the task's low pitch")
		expect.equal(M.PingHigh, 1.3, "the task's high pitch")
		local last = 0
		for v = 0, 140, 5 do
			local p = RallyAudio.pingPitch(v)
			expect.truthy(p >= last, `monotone at {v}`)
			last = p
		end
		expect.truthy(RallyAudio.pingPitch(80) > RallyAudio.pingPitch(40), "ping pitch: faster is higher")
	end)

	test("T-199: antenna ping only on a real hit on the pole", function()
		local hw = Court.halfWidth()
		local top = Court.netTopY()
		local r = Config.Ball.Diameter / 2
		expect.equal(RallyAudio.antennaHit(Vector3.new(0, top + 1, hw)), true, "on the +Z pole")
		expect.equal(
			RallyAudio.antennaHit(Vector3.new(0, top + 1, -hw - r * 0.9)),
			true,
			"grazing the -Z pole"
		)
		expect.equal(
			RallyAudio.antennaHit(Vector3.new(0, top + 1, hw + 4)),
			false,
			"wide-ball: passes outside it"
		)
		expect.equal(
			RallyAudio.antennaHit(Vector3.new(0, top + Config.Court.AntennaHeight + r + 2, hw)),
			false,
			"over it"
		)
	end)

	test("T-199: the bed eases toward its target (no jump at a new rally)", function()
		local time = Config.Audio.Rally.BedTime
		expect.truthy(time > 0, "BedTime > 0")
		local g = RallyAudio.slew(1, R.BedLow, 1 / 60)
		expect.near(g, 1 - 1 / 60 / time, 1e-9, "one frame down")
		expect.truthy(g > R.BedLow, "bed eases")
		local up = RallyAudio.slew(R.BedLow, 1, 1 / 60)
		expect.truthy(up > R.BedLow and up < 1, "eases up")
		expect.equal(RallyAudio.slew(0.9, 1, 10), 1, "reaches the target, no overshoot")
		expect.equal(RallyAudio.slew(0.7, 0.6, 10), 0.6, "reaches the target going down")
		-- same total change at 30 / 60 / 144 fps over 0.5 s
		for _, fps in { 30, 60, 144 } do
			local v = R.BedLow
			for _ = 1, math.floor(fps * 0.5 + 0.5) do
				v = RallyAudio.slew(v, 1, 1 / fps)
			end
			expect.near(v, math.min(R.BedLow + 0.5 / time, 1), 1e-6, `frame-rate independent at {fps} fps`)
		end
	end)
end
