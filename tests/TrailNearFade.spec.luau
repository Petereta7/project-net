--!strict
-- R-253 (flash safety, PROCESS.md §5 rule 14; A's N14): the spike / jump-serve trail fades near a camera the ball flies
-- at, by the camera's distance to the trail's nearest LIVE segment (the segments by the lens outlive the ball's pass by
-- the trail's Lifetime), not by the ball's own distance.
--
--  1. trailNearFade = clamp((dMin - Near) / Span, 0, 1): 0 at dMin <= 3, 1 at >= 9, linear between; empty list -> 1;
--     one point = its distance; Config.Anim.Fx.NearFade = { Near 3, Span 6 } (N13.luau) and both are TuneList knobs
--  2. point-to-segment: a segment passing 1 stud from the camera between two points 20 studs apart -> 0 (the points
--     alone read 1); a degenerate segment (two equal points) = that point
--  3. trailKeep: appends, drops every point older than `life` (strictly older), keeps order, the two lists in step
--  4. nearFadeDue / nearFadeKeys: rebuild only past Step (0.02) or at an end (0 / 1); nothing built = 1; the keys are
--     1 - (1 - a) * f (f 1 = the authored alpha, f 0 = all clear)
--  5. frame loop at 30 / 60 / 144 fps, the FxStage `floor` geometry (the lens on the spike's path at FLOOR_EYE, and 1
--     stud off it) at 165 studs/s, Lifetime 0.15 and the heavy 0.2: the shown fade (after the Step gate) is <= 0.05 on
--     every frame where a live point is within 3 studs; it is 1 again once every live segment is past Near + Span, by
--     the last near point's stamp + Lifetime + (Near + Span) / speed + one frame; and frames exist at every rate where
--     the ball itself is past Near + Span while the fade is still <= 0.05 (the mutant's frames)
--  6. wiring pins: SpikeFx keeps the buffer with trail.Lifetime, fades by the buffer (never the ball alone), gates by
--     nearFadeDue, clears the buffer with the trail, and builds from the base keys
--
-- Mutants (run by hand, R-253 STATUS-C): (n1) trailNearFade reading only the newest point (the ball's own distance) ->
-- rows 2 / 5 fail; (n2) trailNearFade reading the points only (no segments) -> row 2 fails; (n3) trailKeep never
-- dropping -> rows 3 / 5 fail; (n4) SpikeFx passing { pos } instead of the buffer -> row 6 fails.

local fs = require("@lune/fs")
local Config = require("../src/shared/Config")
local FxMath = require("../src/shared/FxMath")
local FxStageMath = require("../src/shared/FxStageMath")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local FX = (Config.Anim :: any).Fx
local NEAR, SPAN = 3, 6

local function polyMin(points: { Vector3 }, cam: Vector3): number
	-- reference: dense sampling of every segment
	local best = math.huge
	for i = 1, #points do
		best = math.min(best, (points[i] - cam).Magnitude)
		if i > 1 then
			for k = 0, 200 do
				local p = points[i - 1]:Lerp(points[i], k / 200)
				best = math.min(best, (p - cam).Magnitude)
			end
		end
	end
	return best
end

return function(test)
	test("1. trailNearFade: clamp((dMin - 3) / 6, 0, 1); empty -> 1; the Config + TuneList knobs", function()
		expect.equal(FX.NearFade.Near, 3, "Near (N13.luau)")
		expect.equal(FX.NearFade.Span, 6, "Span (N13.luau)")
		expect.equal(FX.NearFade.Step, 0.02, "Step")
		expect.equal(Tune.get("Anim.Fx.NearFade.Near"), 3, "Tune Near")
		expect.equal(Tune.get("Anim.Fx.NearFade.Span"), 6, "Tune Span")
		local listed = {}
		for _, e in TuneList.Entries do
			listed[e.path] = true
		end
		expect.truthy(listed["Anim.Fx.NearFade.Near"] and listed["Anim.Fx.NearFade.Span"], "both in TuneList")
		local cam = Vector3.new(4, 1.5, -2)
		expect.equal(FxMath.trailNearFade({}, cam, NEAR, SPAN), 1, "empty -> 1")
		for _, c in
			{ { 0, 0 }, { 2, 0 }, { 3, 0 }, { 4.5, 0.25 }, { 6, 0.5 }, { 7.5, 0.75 }, { 9, 1 }, { 30, 1 } }
		do
			local p = cam + Vector3.new(0.6, -0.8, 0) * c[1]
			expect.near(FxMath.trailNearFade({ p }, cam, NEAR, SPAN), c[2], 1e-6, `one point at {c[1]}`)
			expect.near(
				FxMath.trailNearFade({ p, p }, cam, NEAR, SPAN),
				c[2],
				1e-6,
				`degenerate segment at {c[1]}`
			)
		end
		expect.equal(
			FxMath.trailNearFade({ cam + Vector3.xAxis * 2 }, cam, 3, 0),
			0,
			"span 0: a step, hidden"
		)
		expect.equal(FxMath.trailNearFade({ cam + Vector3.xAxis * 4 }, cam, 3, 0), 1, "span 0: a step, shown")
	end)

	test("2. point-to-segment: a segment 1 stud from the lens between points 20 apart -> 0", function()
		local cam = Vector3.new(0, 1.5, 0)
		local a = cam + Vector3.new(-10, 1, 0)
		local b = cam + Vector3.new(10, 1, 0)
		expect.equal(FxMath.trailNearFade({ a, b }, cam, NEAR, SPAN), 0, "the segment passes 1 stud away")
		expect.equal(FxMath.trailNearFade({ a }, cam, NEAR, SPAN), 1, "a point alone: 10 studs")
		expect.equal(FxMath.trailNearFade({ b }, cam, NEAR, SPAN), 1, "b point alone: 10 studs")
		-- a polyline whose middle segment passes 6 studs away (f 0.5), the ends far
		local pts = {
			cam + Vector3.new(-30, 6, 0),
			cam + Vector3.new(-8, 6, 0),
			cam + Vector3.new(8, 6, 0),
			cam + Vector3.new(30, 20, 0),
		}
		expect.near(FxMath.trailNearFade(pts, cam, NEAR, SPAN), 0.5, 1e-6, "middle segment at 6 -> 0.5")
		-- against the dense reference on random polylines
		local seed = 253
		local function rnd(a: number, b: number): number
			seed = (seed * 1103515245 + 12345) % 2147483648
			return a + (b - a) * seed / 2147483648
		end
		for _ = 1, 200 do
			local list = {}
			for _ = 1, math.floor(rnd(1, 7)) do
				table.insert(list, Vector3.new(rnd(-12, 12), rnd(-12, 12), rnd(-12, 12)))
			end
			local want = math.clamp((polyMin(list, Vector3.zero) - NEAR) / SPAN, 0, 1)
			expect.near(FxMath.trailNearFade(list, Vector3.zero, NEAR, SPAN), want, 2e-3, "dense reference")
		end
	end)

	test("3. trailKeep: append, drop strictly older than life, lists in step", function()
		local pts, st = {}, {}
		for i = 0, 10 do
			FxMath.trailKeep(pts, st, Vector3.new(i, 0, 0), i * 0.05, 0.15)
		end
		-- now 0.5: keeps stamps 0.35 .. 0.5 (0.35 is exactly life old: kept)
		expect.equal(#pts, #st, "in step")
		expect.equal(#pts, 4, "four live points")
		expect.near(st[1], 0.35, 1e-9, "oldest kept")
		expect.equal(pts[1], Vector3.new(7, 0, 0), "oldest point")
		expect.equal(pts[4], Vector3.new(10, 0, 0), "newest point last")
		expect.equal(pts[5], nil, "no stale tail")
		-- a long gap drops everything but the new point
		FxMath.trailKeep(pts, st, Vector3.new(99, 0, 0), 2, 0.15)
		expect.equal(#pts, 1, "gap: one point")
		expect.equal(#st, 1, "gap: one stamp")
		expect.equal(pts[1], Vector3.new(99, 0, 0), "gap: the new point")
	end)

	test("4. nearFadeDue / nearFadeKeys", function()
		local step = FX.NearFade.Step
		expect.equal(FxMath.nearFadeDue(nil, 1, step), false, "nothing built, f 1: the base already shows")
		expect.equal(FxMath.nearFadeDue(nil, 0.99, step), false, "nothing built, f 0.99: within Step")
		expect.equal(FxMath.nearFadeDue(nil, 0.97, step), true, "nothing built, f 0.97: past Step")
		expect.equal(FxMath.nearFadeDue(0.5, 0.515, step), false, "0.015: no rebuild")
		expect.equal(FxMath.nearFadeDue(0.5, 0.525, step), true, "0.025: rebuild")
		expect.equal(FxMath.nearFadeDue(0.99, 1, step), true, "an end: back to the base")
		expect.equal(FxMath.nearFadeDue(0.01, 0, step), true, "an end: hidden")
		expect.equal(FxMath.nearFadeDue(0, 0, step), false, "unchanged")
		local base = {}
		for _, k in FX.Trail.Color do
			table.insert(base, { k[1], k[5] })
		end
		local full = FxMath.nearFadeKeys(base, 1)
		local none = FxMath.nearFadeKeys(base, 0)
		local half = FxMath.nearFadeKeys(base, 0.5)
		for i, k in base do
			expect.near(full[i][2], k[2], 1e-12, "f 1 = authored")
			expect.near(none[i][2], 1, 1e-12, "f 0 = clear")
			expect.near(half[i][2], 1 - (1 - k[2]) * 0.5, 1e-12, "f 0.5")
			expect.equal(half[i][1], k[1], "times kept")
		end
	end)

	test("5. frame loop 30 / 60 / 144 fps, floor lens on the spike path at 165 studs/s", function()
		local contact = Vector3.new(-2.2, 13.0, 0) -- FxStage's Spike contact
		local dir = Vector3.new(1, -0.45, 0.15).Unit -- its aim
		local eye = FxStageMath.FLOOR_EYE
		local lensOnPath = contact + dir * ((contact.Y - eye) / -dir.Y)
		local side = dir:Cross(Vector3.yAxis).Unit
		local speed = 165
		local step = FX.NearFade.Step
		for _, off in { 0, 1 } do
			local cam = lensOnPath + side * off
			for _, life in { FX.Trail.Life, FX.Trail.Life * FX.Trail.Heavy.Life } do
				for _, fps in { 30, 60, 144 } do
					local dt = 1 / fps
					local pts, st = {}, {}
					local shown: number = 1
					local lastNear: number? = nil
					local mutantFrames = 0
					local restored: number? = nil
					local frames = math.floor(0.6 * fps)
					for i = 0, frames do
						local t = i * dt
						local ball = contact + dir * (speed * t)
						FxMath.trailKeep(pts, st, ball, t, life)
						local f = FxMath.trailNearFade(pts, cam, NEAR, SPAN)
						if FxMath.nearFadeDue(shown, f, step) then
							shown = f
						end
						local liveNear = false
						for _, p in pts do
							if (p - cam).Magnitude <= NEAR then
								liveNear = true
							end
						end
						if (ball - cam).Magnitude <= NEAR then
							lastNear = t
						end
						local tag = `off {off} life {life} {fps} fps t {string.format("%.4f", t)}`
						if liveNear then
							expect.truthy(shown <= 0.05, `{tag}: a live point within 3, shown {shown}`)
						end
						if polyMin(pts, cam) >= NEAR + SPAN + 1e-3 then
							expect.near(shown, 1, 1e-9, `{tag}: every live segment past 9`)
							if restored == nil and lastNear then
								restored = t
							end
						end
						local ballD = (ball - cam).Magnitude
						local passed = (ball - cam):Dot(dir) > 0
						if passed and ballD >= NEAR + SPAN and shown <= 0.05 then
							mutantFrames += 1
						end
					end
					local tag = `off {off} life {life} {fps} fps`
					expect.truthy(lastNear ~= nil, `{tag}: the ball passes within 3 of the lens`)
					expect.truthy(restored ~= nil, `{tag}: the fade comes back`)
					local bound = (lastNear :: number) + life + (NEAR + SPAN) / speed + dt + 1e-9
					expect.truthy(
						(restored :: number) <= bound,
						`{tag}: back to 1 by {bound}, got {restored}`
					)
					expect.truthy(mutantFrames >= 1, `{tag}: frames where the ball alone would read 1`)
				end
			end
		end
	end)

	test("6. wiring pins (SpikeFx)", function()
		local src = string.gsub(fs.readFile("src/client/Controllers/SpikeFx.luau"), "\r", "")
		local function has(s: string, why: string)
			expect.truthy(string.find(src, s, 1, true) ~= nil, why)
		end
		has(
			"FxMath.trailKeep(trailPoints, trailStamps, pos, now, trail.Lifetime)",
			"keeps the buffer over Lifetime"
		)
		has("FxMath.trailNearFade(\n\t\t\ttrailPoints,\n\t\t\tcamera.CFrame.Position,", "fades by the buffer")
		has('Tune.get("Anim.Fx.NearFade.Near")', "Near through Tune")
		has('Tune.get("Anim.Fx.NearFade.Span")', "Span through Tune")
		has("FxMath.nearFadeDue(trailFade, f, FX.NearFade.Step)", "gated by Step")
		has(
			"trail.Transparency = if f >= 1 then trailBaseSeq else numberSeq(FxMath.nearFadeKeys(trailAlpha, f))",
			"f 1 = the base sequence object; else rebuilt from the base keys"
		)
		has("table.insert(trailAlpha, { k[1], k[5] })", "the base keys = Trail.Color's alpha column")
		local clear = string.match(src, "local function clearTrail%(%)(.-)\nend") or ""
		expect.truthy(
			string.find(clear, "table.clear(trailPoints)", 1, true) ~= nil,
			"clearTrail drops the buffer"
		)
		expect.truthy(string.find(clear, "setTrailFade(1)", 1, true) ~= nil, "clearTrail restores the base")
	end)
end
