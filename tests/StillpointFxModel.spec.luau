--!strict
-- T-194 part 3 (Coder A): the pure rules behind the Stillpoint VFX (shared/StillpointFxModel, used by
-- client/Controllers/FreezeController (the grade) and StillpointFx (the particles)). Client presentation only: the hash
-- doesn't move.
-- Rows:
--   1. the grade tweens in over GrayTween at 30 / 60 / 144 fps (starts in colour, monotone, full grey -1 / -0.08 at
--      GrayTween and after; the effect is needed from the first frame), and back out on the release (monotone, colour
--      at GrayTween, the effect no longer needed after);
--   2. a release mid-tween-in starts from the share shown (no jump), and so does a re-freeze mid-tween-out;
--      GrayTween 0 = the old snap;
--   3. the hitter's target is -MapGray: from the press (grayIn hitter) or when Net.Freeze names us later
--      (grayHitter); a grayHitter after the release changes nothing;
--   4. the activation plays once per freeze: prediction then Net.Freeze, or Net.Freeze before the clock froze -> one
--      play; the next freeze (after a thaw) plays again; a signal whose thaw never came stops blocking after
--      FreezeTime + PredictionTimeout;
--   5. the release ripple: once, after a thaw that ended a freeze with an activation; none without one; none after
--      clearAll (L6: reset / death / rally end / replay);
--   6. layers per viewer: all 4 at full; Flash off -> no SpCore; quality <= LowQuality -> SpCore + SpRipple (+ the pick);
--      ImpactEffects off -> nothing; at most 4 particles alive; the activation ends at 0.27 s (0.02 after the 0.25 s
--      map tween, as the design doc says);
--   7. the pick ripple = SpFloor's look (flat, on the floor), ending at PickSize over PickLife (its knobs; RippleScale
--      doesn't apply); the release ripple = the recipe's SpRipple layer itself (RippleScale applies);
--   8. wiring (source): FreezeController no longer snaps the grade (no Saturation constant, grayValues written every
--      Heartbeat, the prediction plays the activation); StillpointController no longer writes the saturation and plays
--      the pick ripple at the send; every SpikeFx clear site clears StillpointFx too.
--   9. T-196 the release burst: armed by the activation, played once when the ball leaves the hold on the pick's spike
--      (the leave before or after the thaw); a timeout / "left" drop (speed 0), a non-spike path, a cancelled
--      prediction or no activation -> none, and each spends the arm; none after clearAll; an arm older than FreezeTime
--      + 2 x PredictionTimeout is dead; the next freeze arms again;
--  10. T-196 wiring (source): BallRenderer's hold release calls StillpointFx:Leave with the drawn path's kind / v0 and
--      the cancel check; Leave plays SpikeFx:ReleaseBurst (FxMath.releasePlan x releaseScale); SpikeFx:Impact sizes
--      x chargeScale(contactCharge(vOut)).
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m7) T-196: leave() not spending the arm (a second leave plays again): row 9 fails.
--   (m8) T-196: leave() ignoring `cancelled`: row 9 fails.
--   (m9) T-196: leave() playing on any kind / speed (the timeout drop bursts): row 9 fails.
--   (m10) T-196: clearAll() keeping burstAt: row 9 fails.
--   (m1) grayIn starting from 0 instead of the shown share: row 2 fails.
--   (m2) activate() without the once-per-freeze check: row 4 fails.
--   (m3) freeze(false) keeping playedAt: row 5 fails (a second release ripple).
--   (m4) grayValues ignoring the hitter: row 3 fails.
--   (m5) pickLayer not scaled to PickSize: row 7 fails.
--   (m6) grayValues needed = share > 0 only (the effect dropped on the freeze's first frame): row 1 fails.

local fs = require("@lune/fs")

local Config = require("../src/shared/Config")
local FxMath = require("../src/shared/FxMath")
local StillpointFxModel = require("../src/shared/StillpointFxModel")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local SP = (Config.Techniques :: any).Stillpoint
local FULL: FxMath.Viewer = { own = false, impact = true, flash = true, quality = 10 }

local function names(layers: { FxMath.Layer }): string
	local out = {}
	for _, l in layers do
		table.insert(out, l.Name)
	end
	return table.concat(out, ",")
end

local function between(src: string, a: string, b: string): string
	local i = string.find(src, a, 1, true)
	assert(i, `missing {a}`)
	local j = string.find(src, b, i + #a, true)
	assert(j, `missing {b} after {a}`)
	return string.sub(src, i, j)
end

return function(test)
	test("1. the grade tweens in and out over GrayTween at 30 / 60 / 144 fps", function()
		local tween = Tune.get("Anim.Fx.Stillpoint.GrayTween")
		expect.equal(tween, 0.15, "the recipe's 0.15 s")
		for _, fps in { 30, 60, 144 } do
			local g = StillpointFxModel.newGray()
			local _, _, idle = StillpointFxModel.grayValues(g, 0)
			expect.equal(idle, false, "no effect before any freeze")
			local t0 = 1000.25
			StillpointFxModel.grayIn(g, t0, false)
			local prev = 1
			for f = 0, math.ceil(0.3 * fps) do
				local t = t0 + f / fps
				local sat, bri, needed = StillpointFxModel.grayValues(g, t)
				expect.truthy(needed, `{fps} fps frame {f}: the effect is needed while frozen`)
				expect.truthy(sat <= prev + 1e-12, `{fps} fps: monotone in`)
				prev = sat
				if f == 0 then
					expect.equal(sat, 0, "starts in colour")
					expect.equal(bri, 0, "no darken yet")
				end
				if f / fps >= tween - 1e-9 then
					expect.near(sat, -1, 1e-9, "full grey at GrayTween")
					expect.near(bri, -0.08, 1e-9, "full darken")
				end
			end
			local t1 = t0 + 2
			StillpointFxModel.grayOut(g, t1)
			prev = -1
			for f = 0, math.ceil(0.3 * fps) do
				local t = t1 + f / fps
				local sat, _, needed = StillpointFxModel.grayValues(g, t)
				expect.truthy(sat >= prev - 1e-12, `{fps} fps: monotone out`)
				prev = sat
				if f == 0 then
					expect.near(sat, -1, 1e-9, "the release starts grey")
					expect.truthy(needed, "still needed on the release frame")
				end
				if f / fps >= tween - 1e-9 then
					expect.near(sat, 0, 1e-9, "colour at GrayTween")
					expect.equal(needed, false, "the effect goes after the tween-out")
				end
			end
		end
	end)

	test(
		"2. a release mid-tween (and a re-freeze mid-release) starts from the shown share; 0 = snap",
		function()
			local g = StillpointFxModel.newGray()
			StillpointFxModel.grayIn(g, 10, false)
			local mid = StillpointFxModel.grayValues(g, 10.05)
			expect.truthy(mid < -0.3 and mid > -1, `half way in ({mid})`)
			StillpointFxModel.grayOut(g, 10.05)
			expect.near(StillpointFxModel.grayValues(g, 10.05), mid, 1e-12, "no jump at the release")
			expect.truthy(StillpointFxModel.grayValues(g, 10.06) > mid, "then back towards colour")
			local back = StillpointFxModel.grayValues(g, 10.1)
			StillpointFxModel.grayIn(g, 10.1, false)
			expect.near(StillpointFxModel.grayValues(g, 10.1), back, 1e-12, "no jump at a re-freeze")
			expect.near(StillpointFxModel.grayValues(g, 10.25), -1, 1e-9, "grey again GrayTween later")

			Tune.withOverrides({ ["Anim.Fx.Stillpoint.GrayTween"] = 0 }, function()
				local s = StillpointFxModel.newGray()
				StillpointFxModel.grayIn(s, 5, false)
				expect.equal(StillpointFxModel.grayValues(s, 5), -1, "0 = the old snap in")
				StillpointFxModel.grayOut(s, 6)
				local sat, _, needed = StillpointFxModel.grayValues(s, 6)
				expect.equal(sat, 0, "and out")
				expect.equal(needed, false, "removed at once")
			end)
		end
	)

	test("3. the hitter's target is -MapGray (from the press, or when Net.Freeze names us)", function()
		local map = SP.MapGray
		expect.equal(map, 0.7, "the T-068 value")
		local g = StillpointFxModel.newGray()
		StillpointFxModel.grayIn(g, 0, true)
		expect.near(StillpointFxModel.grayValues(g, 1), -map, 1e-9, "the predicted hitter")
		local late = StillpointFxModel.newGray()
		StillpointFxModel.grayIn(late, 0, false)
		expect.near(StillpointFxModel.grayValues(late, 0.5), -1, 1e-9, "not known yet: -1")
		StillpointFxModel.grayHitter(late, true)
		expect.near(StillpointFxModel.grayValues(late, 0.6), -map, 1e-9, "Net.Freeze named us")
		StillpointFxModel.grayOut(late, 2)
		StillpointFxModel.grayIn(late, 3, false)
		expect.near(StillpointFxModel.grayValues(late, 4), -1, 1e-9, "the next freeze is someone else's")
		StillpointFxModel.grayOut(late, 5)
		StillpointFxModel.grayHitter(late, true)
		expect.near(
			StillpointFxModel.grayValues(late, 5),
			-1,
			1e-9,
			"a grayHitter after the release changes nothing"
		)
	end)

	test("4. the activation plays once per freeze", function()
		local m = StillpointFxModel.new()
		-- the hitter: the prediction at the press, then Net.Freeze a round trip later
		StillpointFxModel.freeze(m, true, 10)
		expect.equal(StillpointFxModel.activate(m, 10), true, "the press plays")
		expect.equal(StillpointFxModel.activate(m, 10.12), false, "Net.Freeze: already played")
		expect.equal(StillpointFxModel.activate(m, 11.9), false, "still the same freeze")
		StillpointFxModel.freeze(m, false, 12)
		-- everyone else: Net.Freeze can land before the attribute freezes the clock
		expect.equal(StillpointFxModel.activate(m, 40), true, "the next freeze plays (signal first)")
		StillpointFxModel.freeze(m, true, 40.01)
		expect.equal(StillpointFxModel.activate(m, 40.02), false, "one play")
		StillpointFxModel.freeze(m, false, 42)
		-- a signal whose thaw never came
		expect.equal(StillpointFxModel.activate(m, 100), true, "plays")
		local window = Tune.get("Techniques.Stillpoint.FreezeTime") + Config.Ball.PredictionTimeout
		expect.equal(StillpointFxModel.activate(m, 100 + window - 0.01), false, "inside one freeze: blocked")
		expect.equal(StillpointFxModel.activate(m, 100 + window + 0.01), true, "stale: no longer blocks")
	end)

	test("5. the release ripple plays once after an activated freeze; never after clearAll", function()
		local m = StillpointFxModel.new()
		StillpointFxModel.freeze(m, true, 0)
		StillpointFxModel.activate(m, 0)
		expect.equal(StillpointFxModel.freeze(m, false, 2), true, "the thaw ripples")
		expect.equal(StillpointFxModel.freeze(m, false, 2.01), false, "once")
		StillpointFxModel.freeze(m, true, 5)
		expect.equal(
			StillpointFxModel.freeze(m, false, 7),
			false,
			"no activation (textures / hitter unknown): none"
		)
		StillpointFxModel.freeze(m, true, 9)
		StillpointFxModel.activate(m, 9)
		StillpointFxModel.clearAll(m)
		expect.equal(StillpointFxModel.freeze(m, false, 10), false, "cleared (reset / rally end): none")
		expect.equal(StillpointFxModel.activate(m, 10.5), true, "and the next freeze plays")
	end)

	test("6. layers per viewer, budget and timing", function()
		expect.equal(
			names(StillpointFxModel.layers("Activate", FULL)),
			"SpCore,SpRipple,SpFloor,SpLines",
			"full"
		)
		local noFlash = table.clone(FULL)
		noFlash.flash = false
		expect.equal(
			names(StillpointFxModel.layers("Activate", noFlash)),
			"SpRipple,SpFloor,SpLines",
			"flash off"
		)
		local low = table.clone(FULL)
		low.quality = Config.Anim.Fx.LowQuality
		expect.equal(names(StillpointFxModel.layers("Activate", low)), "SpCore,SpRipple", "low quality")
		expect.equal(names(StillpointFxModel.layers("Pick", low)), "SpPick", "the pick stays at low quality")
		local off = table.clone(FULL)
		off.impact = false
		for _, what in { "Activate", "Pick", "Release" } do
			expect.equal(#StillpointFxModel.layers(what, off), 0, `ImpactEffects off: no {what}`)
		end
		expect.equal(#StillpointFxModel.layers("Nope", FULL), 0, "unknown")
		local all = StillpointFxModel.layers("Activate", FULL)
		local alive = 0
		for _, l in all do
			alive += l.Count
		end
		expect.truthy(alive <= 4, `about 4 alive at peak ({alive})`)
		local ends = StillpointFxModel.endTime(all)
		expect.near(ends, 0.27, 1e-9, "the activation ends at 0.27 s")
		expect.near(
			ends - Tune.get("Techniques.Stillpoint.MapTween"),
			0.02,
			1e-9,
			"0.02 s after the map tween"
		)
		expect.equal(
			FxMath.texturesReady("Stillpoint"),
			true,
			"T-194 part 4: textures uploaded, the view is active"
		)
	end)

	test("7. the pick and release ripples", function()
		local floor = FxMath.layer("Stillpoint", "SpFloor") :: FxMath.Layer
		local pick = StillpointFxModel.pickLayer()
		expect.equal(pick.Name, "SpPick")
		expect.equal(pick.Orientation, "VelocityPerpendicular", "flat")
		expect.equal(pick.Along, "Up", "on the floor")
		expect.equal(pick.Texture, floor.Texture)
		expect.near(pick.Size[#pick.Size][2], Config.Anim.Fx.Stillpoint.PickSize, 1e-9, "ends at PickSize")
		expect.near(
			pick.Size[1][2] / pick.Size[#pick.Size][2],
			floor.Size[1][2] / floor.Size[#floor.Size][2],
			1e-9
		)
		expect.equal(pick.Lifetime, Config.Anim.Fx.Stillpoint.PickLife, "PickLife")
		expect.equal(floor.Name, "SpFloor", "the recipe layer is untouched")
		expect.equal(floor.Size[#floor.Size][2], 14)
		expect.equal(FxMath.sizeScale(pick, { own = true }), 1, "RippleScale doesn't apply to the pick")
		Tune.withOverrides(
			{ ["Anim.Fx.Stillpoint.PickSize"] = 3, ["Anim.Fx.Stillpoint.PickLife"] = 0.4 },
			function()
				local p = StillpointFxModel.pickLayer()
				expect.near(p.Size[#p.Size][2], 3, 1e-9, "PickSize knob")
				expect.equal(p.Lifetime, 0.4, "PickLife knob")
			end
		)
		local rel = StillpointFxModel.releaseLayer()
		local ripple = FxMath.layer("Stillpoint", "SpRipple") :: FxMath.Layer
		expect.equal(rel, ripple, "the recipe's SpRipple itself (its emitter, sizes, lifetime)")
		Tune.withOverrides({ ["Anim.Fx.Stillpoint.RippleScale"] = 1.5 }, function()
			expect.near(FxMath.sizeScale(rel, { own = false }), 1.5, 1e-9, "RippleScale applies")
		end)
	end)

	test("8. wiring: no snap, one owner of the grade, the clears", function()
		local fc = fs.readFile("src/client/Controllers/FreezeController.luau")
		expect.equal(string.find(fc, "e.Saturation = SATURATION", 1, true), nil, "no snap to -1")
		expect.truthy(string.find(fc, "StillpointFxModel.grayValues(gray, now)", 1, true) ~= nil)
		local hb = between(fc, 'PerfProbe.wrap("FreezeController.heartbeat"', "end))")
		expect.truthy(string.find(hb, "writeGray()", 1, true) ~= nil, "the tween is written every frame")
		local predict = between(fc, "function FreezeController:Predict(", "\nend\n")
		expect.truthy(string.find(predict, "StillpointFx:Activate(player.Character, true)", 1, true) ~= nil)
		local sc = fs.readFile("src/client/Controllers/StillpointController.luau")
		expect.equal(
			string.find(sc, ".Saturation", 1, true),
			nil,
			"StillpointController no longer writes the grade"
		)
		local click = between(sc, "local function onClick(", "\nend\n")
		local fire = string.find(click, "FireServer(payload)", 1, true)
		local ripple = string.find(click, "StillpointFx:Pick(cell)", 1, true)
		expect.truthy(fire ~= nil and ripple ~= nil and ripple > fire, "the pick ripple at the send")
		for _, file in { "BallRenderer", "ContactFeedback" } do
			local src = fs.readFile(`src/client/Controllers/{file}.luau`)
			local _, spike = string.gsub(src, "SpikeFx:ClearAll%(", "")
			local _, still = string.gsub(src, "StillpointFx:ClearAll%(", "")
			expect.equal(still, spike, `{file}: every SpikeFx clear clears StillpointFx too`)
		end
	end)
	test("9. T-196 the release burst: once per activation, only on the pick's spike", function()
		local m = StillpointFxModel.new()
		expect.equal(StillpointFxModel.leave(m, "Spike", 140, false, 0), false, "no activation: none")
		-- thaw first, then the hold releases on the pick's path
		StillpointFxModel.freeze(m, true, 10)
		StillpointFxModel.activate(m, 10)
		StillpointFxModel.freeze(m, false, 11.5)
		expect.equal(StillpointFxModel.leave(m, "Spike", 140, false, 11.6), true, "the pick leaves: burst")
		expect.equal(StillpointFxModel.leave(m, "Spike", 140, false, 11.7), false, "once")
		-- the hold releases on the thaw frame, before StillpointFx hears the thaw
		StillpointFxModel.freeze(m, true, 20)
		StillpointFxModel.activate(m, 20)
		expect.equal(StillpointFxModel.leave(m, "Spike", 120, false, 20.8), true, "leave before the thaw")
		expect.equal(StillpointFxModel.freeze(m, false, 20.8), true, "the release ripple still plays")
		-- timeout / "left": the ball just drops (v0 = 0), kind = the live touch's (often "Spike")
		StillpointFxModel.activate(m, 30)
		expect.equal(StillpointFxModel.leave(m, "Spike", 0, false, 33), false, "the drop: none")
		expect.equal(StillpointFxModel.leave(m, "Spike", 140, false, 33.1), false, "spent by the drop")
		StillpointFxModel.freeze(m, false, 33.2)
		-- a non-spike path / NaN speed / a cancelled prediction
		StillpointFxModel.activate(m, 40)
		expect.equal(StillpointFxModel.leave(m, "Set", 40, false, 40.5), false, "not a spike")
		StillpointFxModel.freeze(m, false, 40.6)
		StillpointFxModel.activate(m, 50)
		expect.equal(StillpointFxModel.leave(m, "Spike", 0 / 0, false, 50.5), false, "NaN speed")
		StillpointFxModel.freeze(m, false, 50.6)
		StillpointFxModel.activate(m, 60)
		expect.equal(StillpointFxModel.leave(m, "Spike", 100, true, 60.2), false, "cancelled prediction")
		expect.equal(StillpointFxModel.leave(m, "Spike", 100, false, 60.3), false, "spent by the cancel")
		StillpointFxModel.freeze(m, false, 60.4)
		-- clearAll (reset / rally end / replay)
		StillpointFxModel.activate(m, 70)
		StillpointFxModel.clearAll(m)
		expect.equal(StillpointFxModel.leave(m, "Spike", 140, false, 70.5), false, "cleared: none")
		-- a stale arm (the hold never released)
		local life = Tune.get("Techniques.Stillpoint.FreezeTime") + 2 * Config.Ball.PredictionTimeout
		StillpointFxModel.activate(m, 100)
		expect.equal(StillpointFxModel.leave(m, "Spike", 140, false, 100 + life + 0.01), false, "stale arm")
		StillpointFxModel.activate(m, 200)
		expect.equal(
			StillpointFxModel.leave(m, "Spike", 140, false, 200 + life - 0.01),
			true,
			"inside: plays"
		)
		-- the next freeze arms again
		StillpointFxModel.freeze(m, false, 210)
		StillpointFxModel.activate(m, 300)
		expect.equal(StillpointFxModel.leave(m, "Spike", 140, false, 301), true, "next freeze plays")
	end)

	test("10. T-196 wiring: hold release -> Leave -> ReleaseBurst; Impact x chargeScale", function()
		local br = fs.readFile("src/client/Controllers/BallRenderer.luau")
		local release = between(br, "local function releaseHold(", "\nend\n")
		local leave = string.find(release, "StillpointFx:Leave(", 1, true)
		expect.truthy(leave ~= nil, "releaseHold calls StillpointFx:Leave")
		for _, arg in { "track.kind", "track.traj.v0", "FreezePredict.cancelledSince(holdCancels" } do
			expect.truthy(string.find(release, arg, 1, true) ~= nil, `with {arg}`)
		end
		local sf = fs.readFile("src/client/Controllers/StillpointFx.luau")
		local leaveFn = between(sf, "function StillpointFx:Leave(", "\nend\n")
		expect.truthy(string.find(leaveFn, "StillpointFxModel.leave(", 1, true) ~= nil, "the model decides")
		expect.truthy(string.find(leaveFn, "SpikeFx:ReleaseBurst(", 1, true) ~= nil, "on the spike rigs")
		local spike = fs.readFile("src/client/Controllers/SpikeFx.luau")
		local burst = between(spike, "function SpikeFx:ReleaseBurst(", "\nend\n")
		expect.truthy(string.find(burst, "FxMath.releasePlan(", 1, true) ~= nil, "burst + ring")
		expect.truthy(string.find(burst, "FxMath.releaseScale()", 1, true) ~= nil, "x ReleaseBurstScale")
		local impact = between(spike, "function SpikeFx:Impact(", "\nend\n")
		expect.truthy(
			string.find(impact, "FxMath.chargeScale(FxMath.contactCharge(vOut))", 1, true) ~= nil,
			"the impact x chargeScale for every viewer"
		)
		-- T-188 part A: the shot's mul (x the marker's sparkMul on Sparks; slice 2: a shape's own mul first) goes to props as `mul = mul`
		expect.truthy(
			string.find(spike, '"Sparks" then shot.mul * shot.sparkMul', 1, true) ~= nil
				and string.find(spike, "else shot.mul", 1, true) ~= nil
				and string.find(spike, "aligned = shot.aligned, mul = mul }", 1, true) ~= nil,
			"the multiplier reaches props"
		)
	end)
end
