--!strict
-- T-255 part C item 3 (SPIKED client dump): the air lean for every airborne player (was T-109's instant lean, blockers
-- only, 25 deg). Holding A / D in the air rolls the body toward that side at Block.LeanRate 600 deg/s up to
-- Block.AirLeanAngle 30; a key release keeps the roll; while falling the cap shrinks to 30 x 0.95^(60 t); landing -> 0.
-- The block box rolls with the body (TouchMath.blockBox reads the same fraction); no other hitbox follows it. The lean
-- crosses the network in lean units of Block.LeanAngle 25 (a full air lean = 1.2; the bots' instant side stays +-1 = 25)
-- (the Block request, RootReport, NetBlockLean). Pure rows on
-- TouchMath.airLeanTrack at 30 / 60 / 144 fps, -3 .. +3 frames around the press, the release and the landing (rule 3),
-- plus the network rows and source rows on the edge report.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local HistoryStamp = require("../src/shared/HistoryStamp")
local Tune = require("../src/shared/Tune")
local TouchMath = require("../src/shared/TouchMath")
local expect = require("./expect")

local FPS = { 30, 60, 144 }
local FULL = 30 / 25 -- the full air lean in lean units

type Frame = { a: boolean?, d: boolean?, air: boolean?, fall: boolean? }

-- Run `n` frames from `s` at `fps`; `at(k)` gives frame k's inputs (k = 1 .. n). Returns every frame's state.
local function run(
	s: TouchMath.LeanState,
	fps: number,
	n: number,
	at: (number) -> Frame
): { TouchMath.LeanState }
	local out = {}
	local dt = 1 / fps
	for k = 1, n do
		local f = at(k)
		s = TouchMath.airLeanTrack(
			s,
			f.a == true,
			f.d == true,
			f.air ~= false,
			f.fall == true,
			dt,
			100 + (k - 1) * dt
		)
		out[k] = s
	end
	return out
end

local function deg(s: TouchMath.LeanState): number
	return s.side * Config.Block.LeanAngle
end

return function(test)
	test("Config: 30 deg, 600 deg/s, x 0.95 a 60 fps frame while falling (was 25, instant)", function()
		expect.equal(Config.Block.LeanAngle, 25, "the unit and the bots' side, unchanged")
		expect.equal(Config.Block.AirLeanAngle, 30)
		expect.near(TouchMath.airLeanMax(), FULL, 1e-12)
		expect.near(TouchMath.leanBound(), FULL, 1e-12)
		expect.equal(Config.Block.LeanRate, 600)
		expect.equal(Config.Block.LeanFallDecay, 0.95)
		expect.equal(TouchMath.airLeanCap(0), 1)
		expect.near(TouchMath.airLeanCap(1), 0.95 ^ 60, 1e-12)
		expect.near(TouchMath.airLeanCap(0.5) * 30, 30 * 0.95 ^ 30, 1e-9)
	end)

	test(
		"rising, D held: 600 deg/s from the press frame, full 30 by 0.05 s, -3 .. +3 frames, 30 / 60 / 144",
		function()
			for _, fps in FPS do
				local dt = 1 / fps
				local press = 10
				local frames = run({ side = 0 }, fps, press + 20, function(k)
					return { d = k >= press }
				end)
				for j = -3, 3 do
					local k = press + j
					local want = if j < 0 then 0 else math.min(30, 600 * (j + 1) * dt)
					expect.near(deg(frames[k]), want, 1e-9, `{fps} fps press {j}`)
				end
				-- reaches the full 30 on the first frame at or past 0.05 s of hold and stays there
				local full = math.ceil(0.05 * fps - 1e-9)
				expect.near(deg(frames[press + full - 1]), 30, 1e-9, `{fps}: full at 0.05 s`)
				if full >= 2 then
					expect.truthy(deg(frames[press + full - 2]) < 30, `{fps}: not before`)
				end
				expect.near(frames[press + 19].side, FULL, 1e-12, `{fps}: capped at the full air lean`)
				-- the direction began at the press frame's start (the sweep start; blockLeanAtContact)
				expect.near(frames[press].at :: number, 100 + (press - 1) * dt, 1e-9)
				expect.equal(frames[press + 5].at, frames[press].at, "kept while the direction holds")
			end
		end
	)

	test("release keeps the roll (no undo), -3 .. +3 frames around it; A rolls the other way", function()
		for _, fps in FPS do
			local dt = 1 / fps
			local holdFrames = math.max(1, math.floor(0.025 * fps))
			local release = 5 + holdFrames
			local frames = run({ side = 0 }, fps, release + 6, function(k)
				return { a = k >= 5 and k < release }
			end)
			local held = -math.min(30, 600 * holdFrames * dt)
			for j = -3, 3 do
				local k = release + j
				local want = if k < 5 then 0 elseif j < 0 then -math.min(30, 600 * (k - 4) * dt) else held
				expect.near(deg(frames[k]), want, 1e-9, `{fps} fps release {j}`)
			end
			expect.truthy(frames[release + 2] == frames[release + 3], `{fps}: unchanged -> the same table`)
		end
	end)

	test("both keys / neither: the roll stays; D after A passes through upright, `at` restarts", function()
		local s = run({ side = 0 }, 60, 2, function()
			return { a = true }
		end)[2]
		expect.near(deg(s), -20, 1e-9)
		local both = TouchMath.airLeanTrack(s, true, true, true, false, 1 / 60, 200)
		expect.truthy(both == s, "both held: kept")
		local frames = run(s, 60, 6, function()
			return { d = true }
		end)
		expect.near(deg(frames[1]), -10, 1e-9)
		expect.equal(frames[1].at, s.at, "still left: the left lean's start")
		expect.equal(frames[2].side, 0)
		expect.equal(frames[2].at, nil, "upright: no start")
		expect.near(deg(frames[3]), 10, 1e-9)
		expect.near(frames[3].at :: number, 100 + 2 / 60, 1e-9, "right from the frame it crossed")
		-- a ball the leaned box meets anywhere in that frame is judged leaned by the server
		for _, u in { 0, 0.5, 1 } do
			local ct = 100 + (2 + u) / 60
			expect.near(
				TouchMath.blockLeanAtContact(frames[3].side, math.min(frames[3].at :: number, ct), ct),
				frames[3].side,
				1e-12
			)
		end
	end)

	test(
		"falling: the cap shrinks as 30 x 0.95^(60 t) whatever the frame rate; the roll follows it down",
		function()
			for _, fps in FPS do
				local dt = 1 / fps
				local s: TouchMath.LeanState = { side = FULL, at = 99 }
				local frames = run(s, fps, fps, function()
					return { fall = true }
				end)
				for _, t in { 0.1, 0.25, 0.5, 1 } do
					local k = math.floor(t * fps + 0.5)
					expect.near(deg(frames[k]), 30 * 0.95 ^ (60 * k * dt), 1e-9, `{fps} fps fall {t} s`)
				end
				-- D still held while falling: pinned to the cap, never above it
				local held = run(s, fps, fps, function()
					return { d = true, fall = true }
				end)
				for k = 1, fps do
					expect.truthy(
						held[k].side <= TouchMath.airLeanCap(k * dt) * FULL + 1e-12,
						`{fps}: frame {k} <= cap`
					)
				end
				-- rising: no shrink
				local up = run(s, fps, fps, function()
					return {}
				end)
				expect.equal(up[fps].side, FULL, `{fps}: rising keeps the full lean`)
			end
			-- 1 s of fall at 30 and 144 fps end at the same roll (frame-rate free)
			local a = run({ side = FULL }, 30, 30, function()
				return { fall = true }
			end)[30]
			local b = run({ side = FULL }, 144, 144, function()
				return { fall = true }
			end)[144]
			expect.near(a.side, b.side, 1e-9)
		end
	)

	test("landing: upright on the landing frame, -3 .. +3 frames, 30 / 60 / 144", function()
		for _, fps in FPS do
			local land = 12
			local frames = run({ side = 0 }, fps, land + 6, function(k)
				return { d = true, air = k < land, fall = k > 4 }
			end)
			for j = -3, 3 do
				local f = frames[land + j]
				if j < 0 then
					expect.truthy(f.side > 0, `{fps} fps landing {j}: still leaned`)
				else
					expect.equal(f.side, 0, `{fps} fps landing {j}: upright`)
					expect.equal(f.at, nil)
					expect.equal(f.fallFor, nil, "the fall clock resets")
				end
			end
			-- the next jump starts with the full cap again
			local again = run(frames[land + 3], fps, 2, function()
				return { d = true }
			end)
			expect.near(deg(again[2]), math.min(30, 600 * 2 / fps), 1e-9)
		end
	end)

	test(
		"LeanAngle 0 (tuned off) -> always upright; the block box at a part lean is the part angle",
		function()
			local old = Config.Block.LeanAngle
			Tune.set("Block.LeanAngle", 0)
			local s = TouchMath.airLeanTrack({ side = 0 }, false, true, true, false, 1 / 60, 1)
			Tune.reset("Block.LeanAngle")
			expect.equal(Config.Block.LeanAngle, old)
			expect.equal(s.side, 0)
			local root = CFrame.lookAt(Vector3.new(-1, 5, 0), Vector3.new(0, 5, 0))
			local box = TouchMath.blockBox(root, 1, FULL / 2)
			local up = math.deg(math.acos(math.clamp(box.UpVector.Y, -1, 1)))
			expect.near(up, 15, 1e-4, "half the lean = 15 deg (float32 CFrame)")
			local full = TouchMath.blockBox(root, 1, FULL)
			expect.near(
				math.deg(math.acos(math.clamp(full.UpVector.Y, -1, 1))),
				30,
				1e-4,
				"the full air lean = 30 deg"
			)
		end
	)

	test("network: a lean within +-1.2 parses everywhere; junk is refused", function()
		for _, good in { -FULL, -1, -0.5, 0, 0.123, 1, FULL } do
			expect.truthy(TouchMath.validLean(good), `valid {good}`)
			local ok, lean = TouchMath.parseBlockLean(good, if good ~= 0 then 3 else nil)
			expect.truthy(ok)
			expect.equal(lean, good)
			local t, _, flags = HistoryStamp.parse({ clientTime = 1, root = CFrame.identity, lean = good })
			expect.equal(t, 1)
			expect.equal((flags :: HistoryStamp.Flags).lean, good)
			expect.equal(TouchMath.remoteLean(TouchMath.netBlockLean(good, false, true), true), good)
		end
		for _, bad in { 1.21, -1.21, 0 / 0, math.huge, "0.5", true } do
			expect.equal(TouchMath.validLean(bad), false, `invalid {tostring(bad)}`)
			expect.equal((TouchMath.parseBlockLean(bad, 3)), false)
			expect.equal(HistoryStamp.parse({ clientTime = 1, root = CFrame.identity, lean = bad }), nil)
		end
		-- grounded: never shown
		expect.equal(TouchMath.netBlockLean(0.5, true, false), nil)
	end)

	test("source: the edge report fires on a change of direction, not on every roll step", function()
		local src = fs.readFile("src/client/Controllers/RootReportController.luau")
		expect.truthy(string.find(src, "math.sign(source()) ~= math.sign(lastLean)", 1, true) ~= nil)
		expect.truthy(string.find(src, "source() ~= lastLean", 1, true) == nil)
	end)
end
