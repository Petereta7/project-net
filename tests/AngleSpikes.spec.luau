--!strict
-- T-110 part B: the angular-velocity spike detector (tests/AngleSpikes, tools/angle_spikes). Rows:
--   * synthetic series at 30 / 60 / 144 fps: a clean sine passes; a one-frame +40° spike is flagged; an out-and-back is
--     flagged; a fast but smooth swing (a 2 Hz ±90° arm swing, and the real Spike one-shot's hitting shoulder)
--     is not; a ±180° wrap is not; an L / R swap is flagged; a low-visibility frame is flagged;
--   * the reference clip (docs/analysis/dive-pancake-angles-2026-11-28.json): the leg / arm swaps the Architect's
--     prototype found are flagged at those frames, and the swap correction restores the published contact step hip;
--   * the game timelines (tests/AngleTimelines): no L / R swap at any fps and no out-and-back at 60 fps, the game's rate;
--   * mutations: no unwrapping fails the wrap row; K = 1000 fails the spike row.

local fs = require("@lune/fs")
local serde = require("@lune/serde")
local AngleSpikes = require("./AngleSpikes")
local AngleTimelines = require("./AngleTimelines")
local expect = require("./expect")

local FPS = { 30, 60, 144 }

-- θ(t) sampled at fps over `dur` s, as { t, a } rows (+ extra fields per frame via `extra`).
local function series(fps: number, dur: number, f: (number) -> number): { AngleSpikes.Row }
	local rows = {}
	for k = 0, math.floor(dur * fps + 1e-9) do
		local t = k / fps
		table.insert(rows, { t = t, a = f(t) })
	end
	return rows
end

local function sine(t: number): number
	return 60 * math.sin(2 * math.pi * 1.0 * t)
end

local function count(flags: { AngleSpikes.Flag }, reason: string, joint: string?, t: number?): number
	local n = 0
	for _, f in flags do
		if
			f.reason == reason
			and (joint == nil or f.joint == joint)
			and (t == nil or math.abs(f.t - t) < 1e-6)
		then
			n += 1
		end
	end
	return n
end

return function(test)
	test("T-110 B: a clean sine passes at 30 / 60 / 144 fps", function()
		for _, fps in FPS do
			local flags = AngleSpikes.scanSegment("sine", series(fps, 2, sine))
			expect.equal(#flags, 0, `{fps} fps: {#flags} flags on a clean sine`)
		end
	end)

	test("T-110 B: a one-frame +40° spike is flagged (and not with K = 1000, the mutation)", function()
		for _, fps in FPS do
			local rows = series(fps, 2, function(t)
				return 20 * math.sin(2 * math.pi * t)
			end)
			local i = math.floor(fps * 0.9)
			rows[i].a += 40
			local flags = AngleSpikes.scanSegment("s", rows)
			expect.truthy(count(flags, "spike", "a", rows[i].t) == 1, `{fps} fps: spike into the frame`)
			expect.truthy(
				count(flags, "out_and_back", "a", rows[i].t) == 1,
				`{fps} fps: and its out-and-back`
			)
			local mutated = AngleSpikes.scanSegment("s", rows, { K = 1000 })
			expect.equal(count(mutated, "spike"), 0, `{fps} fps: K = 1000 must miss the spike`)
		end
	end)

	test("T-110 B: an out-and-back on a slow ramp is flagged", function()
		for _, fps in FPS do
			local rows = series(fps, 1, function(t)
				return 20 * t
			end)
			local i = math.floor(fps * 0.5)
			rows[i].a += 25
			local flags = AngleSpikes.scanSegment("r", rows)
			expect.equal(count(flags, "out_and_back", "a", rows[i].t), 1, `{fps} fps: out-and-back`)
		end
	end)

	test(
		"T-110 B: a fast but smooth swing is not flagged (a 2 Hz ±90° arm swing; the Spike shot's shoulder)",
		function()
			for _, fps in FPS do
				local rows = series(fps, 1, function(t)
					return 90 + 90 * math.sin(2 * math.pi * 2 * t) -- peak 1131 °/s
				end)
				local flags = AngleSpikes.scanSegment("swing", rows)
				expect.equal(#flags, 0, `{fps} fps: smoothstep swing flagged {#flags} x`)
				-- the real hitting shoulder: its whip (after the first moving frame, to the contact window's end 0.15) is
				-- fast and unflagged. Its first frame off the hold (0.03 delay, QuadOut = full speed from rest) is a real
				-- velocity step; at 144 fps the relative rule sees it, and that is reported, not tested away.
				local rows = AngleTimelines.oneShot("Spike", fps)
				local shot = AngleSpikes.scanSegment(`Spike@{fps}`, rows)
				local w = AngleSpikes.omegas(rows, "RightShoulder.pitch")
				local peak = 0
				for k, r in rows do
					if r.t > 0.04 and r.t <= 0.15 then
						peak = math.max(peak, math.abs(w[k] or 0))
					end
				end
				expect.truthy(peak > 600, `{fps} fps: the whip is fast ({math.floor(peak)} °/s)`)
				for _, f in shot do
					if f.joint == "RightShoulder.pitch" and f.t > 0.04 and f.t <= 0.15 then
						error(`{fps} fps: Spike whip flagged {f.reason} at {f.t}`)
					end
				end
			end
		end
	)

	test("T-110 B: a ±180° wrap is not flagged (and is without unwrapping, the mutation)", function()
		for _, fps in FPS do
			local rows = series(fps, 2, function(t)
				local a = 150 + 40 * t -- 150 -> 230, stored wrapped: 179 -> -179 at t = 0.75
				return (a + 180) % 360 - 180
			end)
			local flags = AngleSpikes.scanSegment("wrap", rows)
			expect.equal(#flags, 0, `{fps} fps: wrap flagged {#flags} x`)
			local mutated = AngleSpikes.scanSegment("wrap", rows, { unwrap = false })
			expect.truthy(count(mutated, "spike") >= 1, `{fps} fps: no unwrapping must flag the wrap`)
		end
	end)

	test("T-110 B: an injected L / R swap is flagged, and correctSwaps undoes it", function()
		for _, fps in FPS do
			local rows = {}
			for k = 0, fps do
				local t = k / fps
				table.insert(rows, {
					t = t,
					hipL = 80 + 5 * math.sin(t),
					kneeL = 45,
					hipR = 10 + 5 * math.sin(t),
					kneeR = 20,
				})
			end
			local i = math.floor(fps / 2)
			local r = rows[i]
			r.hipL, r.hipR, r.kneeL, r.kneeR = r.hipR, r.hipL, r.kneeR, r.kneeL
			local pairs = { AngleSpikes.MEASURED_PAIRS[1] }
			local flags = AngleSpikes.scanSegment("legs", rows, { pairs = pairs })
			expect.equal(count(flags, "lr_swap", "legs", rows[i].t), 1, `{fps} fps: swap into the frame`)
			expect.equal(count(flags, "lr_swap", "legs", rows[i + 1].t), 1, `{fps} fps: and back out`)
			expect.equal(count(flags, "lr_swap"), 2, `{fps} fps: nowhere else`)
			local fixed, at = AngleSpikes.correctSwaps(rows, pairs)
			expect.equal(#at.legs, 1, `{fps} fps: one frame relabelled`)
			expect.near(fixed[i].hipL, 80 + 5 * math.sin(rows[i].t), 1e-9)
			expect.equal(count(AngleSpikes.scanSegment("legs", fixed, { pairs = pairs }), "lr_swap"), 0)
		end
	end)

	test("T-110 B: a low-visibility frame is flagged on its side only", function()
		local rows = series(30, 1, sine)
		for _, r in rows do
			r.kneeL, r.kneeR, r.a = 30, 30, nil
			r.visKnee = { 0.98, 0.9 }
		end
		rows[10].visKnee = { 0.98, 0.3 }
		local flags = AngleSpikes.scanSegment("vis", rows)
		expect.equal(count(flags, "low_visibility"), 1)
		expect.equal(count(flags, "low_visibility", "kneeR", rows[10].t), 1)
		expect.equal(AngleSpikes.visFor({ visKnee = { 0.2, 0.9 } }, "LeftKnee.pitch"), 0.2)
		expect.equal(AngleSpikes.visFor({ visKnee = 0.4 }, "kneeR"), 0.4)
		expect.equal(AngleSpikes.visFor({ visKnee = 0.4 }, "hipR"), nil)
	end)

	test(
		"T-110 B: the reference clip's leg / arm swaps are flagged where the prototype found them",
		function()
			local d =
				serde.decode("json", fs.readFile("docs/analysis/dive-pancake-angles-2026-11-28.json")) :: any
			local flags = AngleSpikes.scan(d, { measured = true, pairs = AngleSpikes.MEASURED_PAIRS })
			local swaps: { [string]: boolean } = {}
			for _, f in flags do
				if f.reason == "lr_swap" then
					swaps[string.format("%s %s %.2f", f.segment, f.joint, f.t)] = true
				end
			end
			for _, key in
				{
					"step5 legs 10.37",
					"step5 legs 10.70",
					"step5 legs 11.73",
					"step4 legs 4.83",
					"step4 legs 4.87",
					"step4 legs 5.77",
					"step4 arms 6.03",
				}
			do
				expect.truthy(swaps[key], `{key} flagged`)
			end
			-- the published contact key (§10.7c row 4: step hip 44) is the swap-corrected one
			local rows = d.segments.step5
			local at = rows[1].t + 1.2
			local raw = AngleSpikes.keyPose(rows, at, 2, 18.5)
			local fixed =
				AngleSpikes.keyPose((AngleSpikes.correctSwaps(rows, AngleSpikes.MEASURED_PAIRS)), at, 2, 18.5)
			expect.truthy(math.abs(fixed.stepHip - 44) <= 2, `corrected step hip {fixed.stepHip}`)
			expect.truthy(math.abs(raw.stepHip - 44) > 4, `raw step hip {raw.stepHip} (the swap pulls it)`)
			-- the slide's reach shoulder passes overhead (> 180, stored wrapped): unwrapped it reads the published 186
			local slide = AngleSpikes.keyPose(rows, rows[1].t + 1.87, 2, 18.5)
			expect.truthy(math.abs(slide.reachShoulder - 186) <= 2, `reach shoulder {slide.reachShoulder}`)
		end
	)

	test("T-110 B: game timelines: no L / R swap at 30 / 60 / 144 fps, no out-and-back at 60 fps", function()
		for _, fps in FPS do
			local flags = AngleSpikes.scan(AngleTimelines.all(fps) :: any, { pairs = AngleSpikes.GAME_PAIRS })
			expect.equal(count(flags, "lr_swap"), 0, `{fps} fps swaps`)
			expect.equal(count(flags, "physiological_cap"), 0, `{fps} fps: caps are for measured input only`)
			if fps == 60 then
				local pops = {}
				for _, f in flags do
					if f.reason == "out_and_back" then
						table.insert(pops, `{f.segment} {f.joint} {f.t}`)
					end
				end
				expect.equal(#pops, 0, `60 fps pops: {table.concat(pops, "; ")}`)
			end
		end
	end, { slow = true })
end
