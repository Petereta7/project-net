--!strict
-- T-194 part 2 (Coder A): the pure bookkeeping behind the pooled spike VFX view (shared/SpikeFxModel, used by
-- client/Controllers/SpikeFx). Client presentation only: the hash doesn't move.
-- Rows:
--   1. one spike on a rig: stepping from the contact at 30 / 60 / 144 fps fires every emit of the plan exactly once
--      (the same set at every rate, never early, < 1 frame late), the t = 0 emits on the contact frame, and the rig
--      is free once the last particle is dead (<= 0.35 s);
--   2. the pool: overlapping spikes take free rigs first; a spike with every rig busy takes the OLDEST rig (and says
--      so, so the view clears it); a freed rig is reused;
--   3. wind-ups: start on the first charging frame (rig + core), the own size rewritten at <= ChargeWriteRate, a
--      remote one never rewritten (R5: no power leak), the core re-emitted once its Lifetime is over, clear when the hold
--      ends; a full pool gives "none" (never steals a live wind-up); sweep() clears the characters that left / died;
--   4. the budget with the view's real rules: an own full-power spike + its wind-up never has more than
--      Spike.MaxAlive particles alive at once at 30 / 60 / 144 fps (the wind-up cleared at the contact);
--   5. the trail: a spike path starts its clock; the server's echo of the same spike (a new Spike path inside the
--      window) keeps it; a non-spike path clears it; a spike after the window restarts it and clears the old one;
--      on only inside Trail.Window and at >= Trail.MinSpeed;
--   6. clearAll (practice reset, death, rally end, replay; L6): returns every live rig, wind-up and the trail, leaves
--      nothing live, the whole wind-up pool free again and the next spike on rig 1;
--   7. quality: SavedQualityLevel 0 (Automatic) / nil / NaN -> AutoQuality; 1..10 kept; out of range clamped;
--   8. props: the own wind-up's size follows the charge (x1.4 .. x2.8), a remote one is x2.1 at any charge; the
--      aligned variant swaps the burst's transparency + ZOffset -8 (a layer without it keeps its own); the burst's
--      lifetime = Spike.Life;
--   9. settings: ImpactEffects / FlashEffects default on and are graphics settings; ImpactEffects off = an empty plan
--      and no wind-up layers; until the textures are uploaded the view is inactive (the puff stays).
--  10. T-196: the Stillpoint release burst on a pooled impact rig: burst + ring on the leave frame, each once at 30 / 60
--      / 144 fps, <= MaxAlive alive, the rig freed when they die, gone with clearAll; props x mul: the impact's
--      charge scale / the release's 0.6 multiply the sizes for every viewer, the wind-up's own / remote sizes unchanged.
--  11. T-188 part A: touchView (one ContactFeedback.Impact on the pooled rigs): own predict = the burst only (burst +
--      ring + the spike's floor ring; no sparks, no core); own echo in time = the graded layer only (spike perfect: core +
--      8 sparks; set perfect: 4 sparks, no core), late echo = nothing; whole (no prediction) block stuff = burst + core +
--      6 sparks, no ring (Band row); remote spike = burst / ring / floor ring + RemoteSparks, never the core; remote set
--      with the public marker = one spark at x MarkerScale; a dive = the floor ring (Dust), a receive none; culled /
--      ImpactEffects off -> nil; Flash off -> no core; low quality -> LowQuality layers only; sizes = tier size / 4 x the
--      rally scale (x chargeScale on spike rows only), life / alpha / palette from the tier (a jump serve = "Serve");
--      spread (8 over 5 = 2 2 2 1 1, sum kept); fade (alpha x opacity); ownFlash: spike perfect echo in time = fill 0.5
--      + the 1-frame rim, 2 frames; Reduce flashing = fill x ReducedIntensity, no rim; spike good = fill 0.7, 1 frame,
--      no rim; predict / remote / late echo / set perfect -> nil; flashShown: 1 frame at 60 fps = 1 drawn (2 = 2; 30 fps
--      >= 1; 144 fps the same time), 0 frames / NaN off.
--  12. R-224: one flash ask per touch + the timer from the first drawn frame. wantsFlash true for spike perfect / block
--      stuff echo in time (core + body flash), true for spike good (body flash, no core), false for the predict stage, a
--      remote spike and a late echo; flashStart: the echo's handler 1 frame before / at / just after a RenderStepped (and
--      a fraction past it), simulated frame by frame at 30 / 60 / 144 fps: the rim drawn on exactly 1 frame at 60 (>= 1 at
--      30 / 144), the perfect flash its 2 / 60 s, never 0 frames; a source pin: SpikeFx:Touch asks FlashGate.tryStart
--      once, ownFlash never asks and never stamps the clock, the core uses the touch's answer.
--  13. T-188 part A slice 2: the per-touch shapes + the heavy trail. shapes: Star rows (spike / serve perfect + good) fan
--      the sparks as an even star at StarDeg (every ray exactly StarDeg off v_out, even azimuths), other rows keep the
--      cone; receive rows squash the burst sideways (Flat); block rows squash it into a band and spread the sparks in
--      the net plane (every ray's X = 0); a stuff (and only a stuff) adds the net-plane shock ring, BandScale x the
--      spike ring locally (x Remote for others), BandLife s; fan: the recipe's 5 sparks keep 5 directions on the
--      8-emitter rig (spread 1 1 1 1 1, the same dirs as before), the perfect spike 8, clamped 1..rig, NaN -> 1;
--      sparkFan = the largest row's Sparks; the budget over every kind x grade x speed x stage x viewer: <= 12
--      particles, <= 8 sparks, <= 2 rings a touch; trailLook: charge < Power / nil / NaN = the plain trail, no
--      crackle; >= Power (exactly 0.85 included) = width x 1.5, life x 1.33 (<= 0.3 s, R7), crackle; a full spike's
--      launch speed is heavy, a charge-0.5 one is not; source pins (the rig fans sparkFan, fire resets the squash /
--      orientation / rotation on every emit, BallFrame reads trailLook from the path's v0, clearTrail clears the crackle).
-- T-250 (Coder C, 2026-12-08): row 1's contact frame is core + burst + sparks (pass 3: the burst on the contact frame);
--   row 8 the sparks' lifetime range through props; row 13 the star rows keep the Sparks layer's forward cone (StarDeg
--   removed); row 14 emitLook (the aimed burst, the needle sparks' Squash, the upright flat / band shapes at Rotation 0)
--   + view pins (play aims per viewer, Rotation before :Emit, textureKey, the lifetime range). Mutants (seen failing,
--   reverted): the star shape restored (row 13); emitLook dropping the layer's Squash (row 14).
-- T-251 + T-256 part C item 1 (Coder C, 2026-12-08): row 11 re-pinned (a set perfect draws nothing; the remote spike is
--   the needles + Remote.Sparks, no rings; the marker no longer sparks; a dive / receive = the ring only; mul = the row's
--   studs / the main layer's peak, the spike's charge scale at 1 = x1); row 13 (no receive burst shape, FlatSquash /
--   BandScale gone, the soft block's net-plane ring is its only layer); row 15 = PER_ACTION.md's table through the real
--   touchView (own whole + remote; a set never draws, a receive never bursts / sparks, only Spike / JumpServe / stuff /
--   the floater's pop burst) + the main layer's peak studs at charge 1 / 0 and distance 0 / far. Mutants (killed,
--   .cache/t251-mut.py, restored): the burst for every kind; a set ring; `/ 4` restored; the charge scale not
--   normalised at 1; the marker spark restored; the Remote sub-row ignored (FeedbackMath); the net ring only with a band.
-- T-251 slice 2 + T-256 part C item 2 (Coder C, 2026-12-08): rows 11 / 13 / 15 re-pinned (spike perfect 5 sparks + 3
--   lingering, stuff 4 + 3, jump serve 4 + 3; a set perfect = 2 glints, a feint nothing; receive perfect / good + 2 puffs;
--   a dive + 4 dust (remote 3)); row 16 = the touch-only layers (Config.Anim.Fx.Layers.Touch): well-formed, each at its
--   own absolute studs / lifetime (x the Remote Scale, never the burst's mul / life), Linger's 0.2-0.4 s spread and drag,
--   LightEmission 0 on the bodies, the fan per row field, the gates (Puff / Dust on the input frame, Glint / Linger on
--   the graded echo), the rig budget, and the view pins (Init builds them, Grid2x2, shape.mul / ownLife in fire).
-- T-251 slice 3 + T-256 part C item 3 (Coder C, 2026-12-08): row 17 = the pass-5 sheets (Config.Anim.Fx.Sheets):
--   well-formed (laid out, uploaded, rows / layers exist); pass5/README.md's table through the real touchView own +
--   remote (spike star 13, jump serve / stuff star 12, the block band on the stuff / soft net ring, the serve pop, the
--   set glints, the thump ring on receive / dig / dive, the dive dust; no other layer gets a sheet); the fallback ("" or
--   no layout = the layer's own); sheetDraw; emitLook (a sheet drops the band squash, the band at Rotation 0); view pins.
--   Mutants (9 / 9 killed, .cache/t251s3-mut.py, restored): no sheet on the shape; touchSheet without the uploaded /
--   layout checks; the squash kept with a sheet; mode always OneShot; the band Rotation ignored; fire not writing the
--   Texture per emit; the Dive dust / stuff band mappings removed.
-- T-258 part C slice 1 (Coder C, 2026-12-08): rows 11 / 12 / 15 / 16 / 17 re-pinned (the v2 spike: star 13 + 4 fanned
--   sparks, no rings / lingering / core quad; the stars carry their own core; the float pop own only); row 18 = the v2
--   looks (FxMath.touchLook own / remote, through touchView; the geometry of the own-view star behind the ball; Random
--   cells; the band OneShot; dive dust; trail; the v2 ids; view pins). Mutants 9 / 9 killed (.cache/t258s1-mut.py).
-- T-258 part C slice 2 (Coder C, 2026-12-08): rows 11 / 15 / 16 / 17 / 18 re-pinned (the receive's ring through its look;
--   the own spike perfect + 3 ink, the stuff + 2 public ink; the Ink touch layer; the receive / dig on ReceiveSwirl; the
--   re-paint ids moved to row 19); row 19 = the 5 re-paint ids, the receive swirl (Grid4x4 OneShot, one fixed Rotation at
--   every angle, 2.4 / 2.1 / 1.8 studs, 0.24 s, others 1.44 / 0.22 s, orange never white; the dive keeps the thump ring),
--   the ink (own spike perfect only, never remote / predict; public stuff x the Remote Scale; Random splats, VOut +- 20),
--   the sheet budget (quality <= SheetBudget.Quality: the stuff drops its ink, 3 -> 2 sheets), the soft block remote = own.
--   Mutants 8 / 8 killed (.cache/t258s2-mut.py, restored): the receive Rotation removed; the remote spike's Ink 0 removed;
--   the budget gate off; soft block remote 0.7; the receive back on ThumpRing; the ink on the input frame; sheetCount
--   counting "None" layers; the palette cache keyed by name.
-- T-258 part C slice 3 (Coder C, 2026-12-08): row 20 = the jump take-off swirl (item 5): takeoffView own / remote
--   (one FloorRing emit at the take-off, the v2 ring sheet Grid2x2 OneShot, flat on the floor under the root, 1.0 -> 1.6
--   studs own / 0.6 -> 0.96 others at any distance, RotSpeed 90-150, 0.25 s at any Spike.Life, the dust tint kept by
--   impactColors, nil with ImpactEffects off / at LowQuality); no touch layer spins (the receive keeps one Rotation);
--   once per take-off: two jumps through PoseMath's real edge rules (the remote PreSimulation edge, and the local
--   Jumping event before / after it) at 30 / 60 / 144 fps = 2 take-offs, each swirl fired once on its own pool; pins
--   (BodyAnimator calls SpikeFx:Takeoff once, inside startTakeoff; SpikeFx plays it on the take-off bank; fire writes
--   RotSpeed on every emit; Init builds the take-off rigs; ClearAll clears them). Mutants: .cache/t258s3-mut.py.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   T-188 part A (hand-run 2026-12-06): (a1) touchView sparks on `layers.burst` instead of the graded stage; (a2) the core
--   without the sparkle check; (a3) FloorRing on every burst; (a4) the marker spark ignored; (a5) spread putting the
--   remainder last; (a6) ownFlash's rim on any spike tier; (a7) ownFlash ignoring the intensity; (a8) flashShown without the half-frame slack: row 11 fails each.
--   R-224 (hand-run 2026-12-06): (b1) the old second ask (FlashGate.tryStart in ownFlash) -> the source pin fails; (b2) the
--   timer stamped at the handler (the sim's handler sets at = h; and the view's ownFlash with GameClock.localNow) -> the
--   +1 rows lose the rim / the pin fails; (b3) flashStart ignoring `pending` -> nothing drawn, row 12 fails; (b4)
--   wantsFlash without the f check -> spike good false, row 12 fails.
--   T-188 part A slice 2 (hand-run 2026-12-07): (c1) shapes ignoring Star; (c2) the ring kept on every Band row (soft
--   too); (c3) trailLook `>` Power; (c4) fan = the rig's emitters (not the count); (c5) the stuff ring without BandLife;
--   (c6) fire setting the squash only when a shape has one (a pooled rig keeps the last touch's): row 13 fails each.
--   (m7) T-196: props() not passing `mul` to sizeScale: row 10 fails.
--   (m1) step() without remembering `last` (every emit fires again each frame): row 1 fails.
--   (m2) contact() taking the NEWEST busy rig: row 2 fails.
--   (m3) windup() stealing a live rig when the pool is empty: row 3 fails.
--   (m4) windup() rewriting the remote size: row 3 fails.
--   (m5) path() restarting the trail clock on the echo: row 5 fails.
--   (m6) clearAll() not giving the wind-up rigs back to the pool: row 6 fails.
--   A-281 (hand-run 2026-12-09): (k1) Look.Spike.InkFleck's size back to the tongues' third; (k2) SpikeFx.apply
--   writing Acceleration only when non-zero (a pooled Ink keeps the fleck's fall); (k3) SpikeFxModel.acceleration
--   not zero for a layer without one: row 19 fails each.

local Config = require("../src/shared/Config")
local FeedbackMath = require("../src/shared/FeedbackMath")
local FxMath = require("../src/shared/FxMath")
local PoseMath = require("../src/shared/PoseMath")
local SettingsSchema = require("../src/shared/SettingsSchema")
local SpikeFxModel = require("../src/shared/SpikeFxModel")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")
local fs = require("@lune/fs")

local FX = (Config.Anim :: any).Fx

local OWN: FxMath.Viewer = { own = true, impact = true, flash = true, quality = 10 }
local REMOTE: FxMath.Viewer = { own = false, impact = true, flash = true, quality = 10 }

local function key(slot: number, e: FxMath.Emit): string
	return `{slot}:{e.layer.Name}@{e.at}`
end

return function(test)
	test("1. one spike on a rig: every emit once at 30 / 60 / 144 fps, rig freed at the end", function()
		local plan = FxMath.plan("Spike", OWN)
		local ends = FxMath.endTime(plan)
		expect.truthy(ends <= 0.35 + 1e-9, `over by 0.35 s ({ends})`)
		local sets: { string } = {}
		for _, fps in { 30, 60, 144 } do
			local m = SpikeFxModel.new(3, 12)
			local t0 = 100.123
			local slot = SpikeFxModel.contact(m, t0, plan)
			expect.equal(slot, 1, "first rig")
			local seen: { [string]: number } = {}
			local first = SpikeFxModel.step(m, t0)
			for _, f in first do
				expect.equal(f.emit.at, 0, "only the t = 0 emits on the contact frame")
			end
			expect.equal(#first, 3, "core + burst + sparks on the contact frame (own; T-250 pass 3)")
			for _, f in first do
				seen[key(f.slot, f.emit)] = 0
			end
			local frame = 0
			while SpikeFxModel.active(m) > 0 do
				frame += 1
				expect.truthy(frame < fps, "the rig is freed within a second")
				local t = frame / fps
				for _, f in SpikeFxModel.step(m, t0 + t) do
					local k = key(f.slot, f.emit)
					expect.equal(seen[k], nil, `{k} fired twice at {fps} fps`)
					expect.truthy(t >= f.emit.at - 1e-9, `{k} early`)
					expect.truthy(t - f.emit.at < 1 / fps + 1e-9, `{k} late by >= a frame`)
					seen[k] = t
				end
			end
			expect.truthy(frame / fps >= ends - 1e-9, "not freed before the last particle dies")
			expect.truthy(frame / fps < ends + 1 / fps + 1e-9, "freed on the frame it ends")
			local names = {}
			for k in seen do
				table.insert(names, k)
			end
			table.sort(names)
			expect.equal(#names, #plan, `every emit of the plan at {fps} fps`)
			table.insert(sets, table.concat(names, ","))
		end
		expect.equal(sets[1], sets[2], "30 = 60 fps")
		expect.equal(sets[2], sets[3], "60 = 144 fps")
	end)

	test("2. the pool: free rigs first, then the oldest; freed rigs reused", function()
		local plan = FxMath.plan("Spike", REMOTE)
		local m = SpikeFxModel.new(3, 12)
		local a, sa = SpikeFxModel.contact(m, 1.0, plan)
		local b, sb = SpikeFxModel.contact(m, 1.1, plan)
		local c, sc = SpikeFxModel.contact(m, 1.2, plan)
		expect.equal(a, 1)
		expect.equal(b, 2)
		expect.equal(c, 3)
		expect.truthy(not sa and not sb and not sc, "nothing stolen while rigs are free")
		local d, sd = SpikeFxModel.contact(m, 1.25, plan)
		expect.equal(d, 1, "the oldest rig (started 1.0)")
		expect.equal(sd, true, "the view must clear it first")
		local e, se = SpikeFxModel.contact(m, 1.3, plan)
		expect.equal(e, 2, "then the next oldest (1.1), not the newest")
		expect.equal(se, true)
		SpikeFxModel.step(m, 1.3 + FxMath.endTime(plan) + 0.01) -- every rig's last particle is dead
		expect.equal(SpikeFxModel.active(m), 0, "every rig done")
		local f, sf = SpikeFxModel.contact(m, 3, plan)
		expect.equal(f, 1, "a freed rig, lowest first")
		expect.equal(sf, false, "a freed rig is not stolen")
	end)

	test(
		"3. wind-ups: start, own writes <= ChargeWriteRate, no remote writes, core re-emit, clear, full pool, sweep",
		function()
			local m = SpikeFxModel.new(3, 2)
			local core = FxMath.layer("Spike", "ChargeCore") :: FxMath.Layer
			local a, slot = SpikeFxModel.windup(m, "own", true, true, 10)
			expect.equal(a, "start")
			expect.equal(slot, 1)
			local writes, cores = 0, 0
			for f = 1, 144 do -- one second at 144 fps
				local act = SpikeFxModel.windup(m, "own", true, true, 10 + f / 144)
				if act == "write" then
					writes += 1
				elseif act == "core" then
					cores += 1
				else
					expect.equal(act, "none", "only write / core / none while held")
				end
			end
			expect.truthy(
				writes + cores <= FX.Spike.ChargeWriteRate + 1,
				`<= ChargeWriteRate rewrites a second ({writes + cores})`
			)
			expect.truthy(
				writes >= FX.Spike.ChargeWriteRate - 3,
				`the size follows the charge ({writes} writes)`
			)
			expect.equal(
				cores,
				math.floor(1 / core.Lifetime + 1e-9),
				"the core re-emitted every Lifetime while held"
			)
			local r, rslot = SpikeFxModel.windup(m, "remote", true, false, 10)
			expect.equal(r, "start")
			expect.equal(rslot, 2)
			local remoteWrites = 0
			for f = 1, 144 do
				if SpikeFxModel.windup(m, "remote", true, false, 10 + f / 144) == "write" then
					remoteWrites += 1
				end
			end
			expect.equal(remoteWrites, 0, "a remote wind-up keeps RemoteSize (R5)")
			local full, fslot = SpikeFxModel.windup(m, "third", true, false, 11)
			expect.equal(full, "none", "pool full: no wind-up for the third hitter")
			expect.equal(fslot, nil, "and no live rig taken")
			expect.equal(m.windups.own.slot, 1, "the live ones keep their rigs")
			local c, cslot = SpikeFxModel.windup(m, "own", false, true, 11.1)
			expect.equal(c, "clear", "the hold ended")
			expect.equal(cslot, 1)
			expect.equal(SpikeFxModel.windup(m, "own", false, true, 11.2), "none", "cleared once")
			local again, aslot = SpikeFxModel.windup(m, "third", true, false, 11.3)
			expect.equal(again, "start", "the freed rig goes to the next hitter")
			expect.equal(aslot, 1)
			local swept = SpikeFxModel.sweep(m, { third = true })
			expect.equal(#swept, 1, "the remote hitter left / died")
			expect.equal(swept[1], 2)
			expect.equal(m.windups.remote, nil)
			expect.equal(m.windups.third.slot, 1, "the present one stays")
		end
	)

	test("4. budget: own full-power spike + wind-up <= MaxAlive at 30 / 60 / 144 fps", function()
		local windup = FxMath.windupPeak(OWN)
		local plan = FxMath.plan("Spike", OWN)
		for _, fps in { 30, 60, 144 } do
			local m = SpikeFxModel.new(3, 12)
			-- a 0.6 s charge: the lines' particles from the last Lifetime before the contact are still alive after it
			-- only if not cleared; the view clears the wind-up at the contact (EndWindup), so it never overlaps.
			local t0 = 0.6
			local peak = 0
			for f = 0, math.ceil(t0 * fps) - 1 do
				local t = f / fps
				SpikeFxModel.windup(m, "own", true, true, t)
			end
			SpikeFxModel.windup(m, "own", false, true, t0) -- the contact frame: the view's EndWindup
			expect.equal(SpikeFxModel.active(m), 0, "the wind-up is cleared at the contact")
			SpikeFxModel.contact(m, t0, plan)
			local frame = 0
			while frame <= fps do
				local t = frame / fps
				SpikeFxModel.step(m, t0 + t)
				peak = math.max(peak, FxMath.aliveAt(plan, t))
				frame += 1
			end
			expect.truthy(windup <= FX.Spike.MaxAlive, `wind-up {windup}`)
			expect.truthy(peak <= FX.Spike.MaxAlive, `impact peak {peak} at {fps} fps`)
		end
	end)

	test(
		"5. trail: spike starts it, the echo keeps it, a non-spike path clears it, window + speed gate",
		function()
			local window = Tune.get("Anim.Fx.Trail.Window")
			local minSpeed = Tune.get("Anim.Fx.Trail.MinSpeed")
			local m = SpikeFxModel.new(3, 12)
			expect.equal(SpikeFxModel.path(m, false, 0), false, "a serve: nothing to clear")
			expect.truthy(not SpikeFxModel.trailOn(m, 0.1, 80), "no spike, no trail")
			expect.equal(SpikeFxModel.path(m, true, 1), false, "our predicted spike: starts the clock")
			expect.truthy(SpikeFxModel.trailOn(m, 1.05, 80), "on at speed")
			expect.truthy(not SpikeFxModel.trailOn(m, 1.05, minSpeed - 1), "off below MinSpeed")
			expect.equal(
				SpikeFxModel.path(m, true, 1.12),
				false,
				"the server's echo 0.12 s later: same trail"
			)
			expect.equal(m.trailAt, 1, "the clock is the spike's")
			expect.truthy(not SpikeFxModel.trailOn(m, 1 + window, 80), "off at the window's end")
			expect.equal(SpikeFxModel.path(m, false, 1.3), true, "a dig: clear the trail now")
			expect.truthy(not SpikeFxModel.trailOn(m, 1.31, 80), "and it stays off")
			SpikeFxModel.path(m, true, 5)
			expect.equal(
				SpikeFxModel.path(m, true, 5 + window + 0.01),
				true,
				"a new spike after the window clears the old"
			)
			expect.equal(m.trailAt, 5 + window + 0.01, "and restarts the clock")
		end
	)

	test("6. clearAll (reset / death / rally end / replay) leaves nothing live", function()
		local m = SpikeFxModel.new(3, 3)
		local plan = FxMath.plan("Spike", OWN)
		SpikeFxModel.contact(m, 1, plan)
		SpikeFxModel.contact(m, 1.1, plan)
		SpikeFxModel.windup(m, "a", true, false, 1)
		SpikeFxModel.windup(m, "b", true, true, 1)
		SpikeFxModel.path(m, true, 1)
		local cleared = SpikeFxModel.clearAll(m)
		expect.equal(#cleared.impacts, 2, "both rigs")
		expect.equal(#cleared.windups, 2, "both wind-ups")
		expect.equal(cleared.trail, true, "the trail")
		expect.equal(SpikeFxModel.active(m), 0, "nothing live")
		expect.equal(m.trailAt, nil)
		expect.equal(#m.freeWindups, 3, "the whole wind-up pool is free again")
		expect.equal(#SpikeFxModel.step(m, 1.2), 0, "no emit after the clear")
		expect.truthy(not SpikeFxModel.trailOn(m, 1.2, 80), "no trail after the clear")
		local slot, stolen = SpikeFxModel.contact(m, 2, plan)
		expect.equal(slot, 1, "the next spike on rig 1")
		expect.equal(stolen, false)
		local empty = SpikeFxModel.clearAll(SpikeFxModel.new(3, 3))
		expect.equal(#empty.impacts + #empty.windups, 0, "a clear with nothing live")
		expect.equal(empty.trail, false)
	end)

	test("7. quality: Automatic -> AutoQuality, 1..10 kept, out of range clamped", function()
		expect.equal(SpikeFxModel.quality(0), FX.AutoQuality, "Automatic")
		expect.equal(SpikeFxModel.quality(nil), FX.AutoQuality, "unreadable")
		expect.equal(SpikeFxModel.quality(0 / 0), FX.AutoQuality, "NaN")
		for q = 1, 10 do
			expect.equal(SpikeFxModel.quality(q), q)
		end
		expect.equal(SpikeFxModel.quality(14), 10)
		expect.truthy(FX.AutoQuality > FX.LowQuality, "Automatic plays the full recipe")
	end)

	test("8. props: own size follows the charge, remote fixed, aligned variant, lifetime", function()
		local lines = FxMath.layer("Spike", "ChargeLines") :: FxMath.Layer
		local p0 = SpikeFxModel.props(lines, { own = true, charge = 0, aligned = false })
		local p1 = SpikeFxModel.props(lines, { own = true, charge = 1, aligned = false })
		expect.near(p0.size[1][2], lines.Size[1][2] * 1.4, 1e-9, "own, charge 0")
		expect.near(p1.size[1][2], lines.Size[1][2] * 2.8, 1e-9, "own, charge 1")
		expect.near(p1.size[2][2], lines.Size[2][2] * 2.8, 1e-9, "every key scaled")
		for _, c in { 0, 0.3, 1 } do
			local r = SpikeFxModel.props(lines, { own = false, charge = c, aligned = false })
			expect.near(r.size[1][2], lines.Size[1][2] * 2.1, 1e-9, `remote at charge {c}`)
		end
		local burst = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
		local front = SpikeFxModel.props(burst, { own = false, dist = 12, aligned = false })
		local behind = SpikeFxModel.props(burst, { own = true, dist = 12, aligned = true })
		expect.equal(front.zOffset, burst.ZOffset, "front viewer: the layer's ZOffset")
		expect.equal(behind.zOffset, FX.AlignedZOffset, "aligned viewer: -8")
		expect.equal(behind.transparency, burst.TransparencyAligned, "aligned viewer: the faster fade")
		expect.equal(front.transparency, burst.Transparency)
		expect.near(front.lifetime, Tune.get("Anim.Fx.Spike.Life"), 1e-9, "burst lifetime = Spike.Life")
		local floor = FxMath.layer("Spike", "FloorRing") :: FxMath.Layer
		local fa = SpikeFxModel.props(floor, { own = true, dist = 30, aligned = true })
		expect.equal(fa.zOffset, floor.ZOffset, "no aligned variant: keeps its ZOffset")
		expect.equal(fa.transparency, floor.Transparency)
		local far = SpikeFxModel.props(burst, { own = false, dist = 36, aligned = false })
		expect.near(
			far.size[1][2],
			burst.Size[1][2] * FxMath.distanceComp(36),
			1e-9,
			"far viewer: distance comp"
		)
		expect.equal(#burst.Size, 3, "the recipe's keys untouched")
		expect.equal(burst.Size[1][2], 5.2, "the recipe's keys untouched (pass 3)")
		-- T-250: the sparks' mixed lifetimes ride through props (min .. max)
		local sparks = FxMath.layer("Spike", "Sparks") :: FxMath.Layer
		local sp = SpikeFxModel.props(sparks, { own = true, dist = 12, aligned = false })
		local lo, hi = FxMath.lifetimeRange(sparks)
		expect.equal(sp.lifetimeMin, lo, "spark lifetime min")
		expect.equal(sp.lifetime, hi, "spark lifetime max")
		expect.equal(front.lifetimeMin, front.lifetime, "no range: min = max")
	end)

	test(
		"9. settings: ImpactEffects / FlashEffects default on; off = nothing; active once uploaded",
		function()
			local d = Config.Settings.Defaults :: any
			expect.equal(d.ImpactEffects, true)
			expect.equal(d.FlashEffects, true)
			local defaults = SettingsSchema.defaults() :: any
			expect.equal(defaults.ImpactEffects, true, "in the schema (saved)")
			expect.equal(defaults.FlashEffects, true)
			local off = { own = true, impact = false, flash = true, quality = 10 }
			expect.equal(#FxMath.plan("Spike", off), 0, "ImpactEffects off: no impact")
			expect.equal(#FxMath.windupLayers(off), 0, "ImpactEffects off: no wind-up")
			local noFlash = { own = true, impact = true, flash = false, quality = 10 }
			for _, e in FxMath.plan("Spike", noFlash) do
				expect.truthy(e.layer.Name ~= "ImpactCore", "Flash off: no white core")
			end
			expect.truthy(
				FxMath.texturesReady("Spike"),
				"T-194 part 4: textures uploaded, the view is active"
			)
		end
	)
	test("10. T-196 the release burst on a pooled rig; props x mul", function()
		local plan = FxMath.releasePlan(REMOTE)
		for _, fps in { 30, 60, 144 } do
			local m = SpikeFxModel.new(3, 12)
			local slot = SpikeFxModel.contact(m, 5, plan)
			local fired: { [string]: number } = {}
			local peak = 0
			local frame = 0
			local freedAt: number? = nil
			while frame <= fps do
				local t = frame / fps
				for _, f in SpikeFxModel.step(m, 5 + t) do
					expect.equal(f.slot, slot, "on its rig")
					expect.truthy(t <= f.emit.at + 1e-9, `{f.emit.layer.Name} on the leave frame`)
					fired[f.emit.layer.Name] = (fired[f.emit.layer.Name] or 0) + 1
				end
				peak = math.max(peak, FxMath.aliveAt(plan, t))
				if not freedAt and SpikeFxModel.active(m) == 0 then
					freedAt = t
				end
				frame += 1
			end
			expect.equal(fired.ImpactBurst, 1, `burst once at {fps} fps`)
			expect.equal(fired.ShockRing, 1, `ring once at {fps} fps`)
			expect.truthy(peak <= FX.Spike.MaxAlive, `<= MaxAlive ({peak})`)
			expect.truthy(freedAt ~= nil and freedAt <= 0.35 + 1 / fps, "rig freed once they die")
			SpikeFxModel.contact(m, 10, plan)
			local cleared = SpikeFxModel.clearAll(m)
			expect.equal(#cleared.impacts, 1, "clearAll takes it")
			expect.equal(SpikeFxModel.active(m), 0, "nothing live")
		end
		local burst = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
		local base = SpikeFxModel.props(burst, { own = false, dist = 8, aligned = false })
		local rel =
			SpikeFxModel.props(burst, { own = false, dist = 8, aligned = false, mul = FxMath.releaseScale() })
		local full =
			SpikeFxModel.props(burst, { own = true, dist = 8, aligned = false, mul = FxMath.chargeScale(1) })
		for i, k in base.size do
			expect.near(rel.size[i][2], k[2] * 0.6, 1e-9, `release key {i} x 0.6`)
			expect.near(full.size[i][2], k[2] * 1.15, 1e-9, `full charge key {i} x 1.15`)
		end
		local lines = FxMath.layer("Spike", "ChargeLines") :: FxMath.Layer
		local remote = SpikeFxModel.props(lines, { own = false, charge = 1, aligned = false })
		expect.near(remote.size[1][2], lines.Size[1][2] * 2.1, 1e-9, "the remote wind-up stays x2.1")
	end)

	test("11. T-188 part A: touchView / spread / fade / ownFlash", function()
		local function tier(
			kind: string,
			speed: number,
			grade: string?,
			isLocal: boolean,
			teammate: boolean?,
			dist: number?
		)
			return FeedbackMath.impactTier(
					kind,
					speed,
					grade,
					isLocal,
					dist or 10,
					teammate
				) :: FeedbackMath.ImpactTier
		end
		local function names(view: SpikeFxModel.TouchView?): { [string]: number }
			local out: { [string]: number } = {}
			if view then
				for _, e in view.plan do
					out[e.layer.Name] = e.count
				end
			end
			return out
		end
		local predict = FeedbackMath.confirmLayers("predict")
		local echo = FeedbackMath.confirmLayers("echo", 0.05)
		local late = FeedbackMath.confirmLayers("echo", 0.3)
		local whole = FeedbackMath.wholeLayers()
		local fast = 200

		-- own predict: the burst only
		local p = SpikeFxModel.touchView("predict", tier("Spike", fast, nil, true), predict, nil, 1, 1, OWN)
		local n = names(p)
		expect.truthy(n.ImpactBurst ~= nil, "predict: the burst")
		expect.truthy(n.ShockRing == nil and n.FloorRing == nil, "T-258 v2: the spike perfect draws no rings")
		expect.equal(n.Sparks, nil, "predict: no sparks (the graded layer is the echo's)")
		expect.equal(n.ImpactCore, nil, "predict: no white core")

		-- own echo in time: the graded layer only
		local e = SpikeFxModel.touchView("echo", tier("Spike", fast, "perfect", true), echo, nil, 1, 1, OWN)
		n = names(e)
		expect.equal(n.Sparks, 4, "spike perfect: 4 fanned sparks (T-258 v2)")
		expect.equal(n.Linger, nil, "T-258 v2: no lingering sparks on the spike perfect")
		expect.equal(
			n.ImpactCore,
			1,
			"T-270 N13: the white-hot core over star 13 (was none, T-258 v2 OwnCore)"
		)
		expect.equal(n.ImpactBurst, nil, "echo: no second burst")
		expect.equal(
			names(SpikeFxModel.touchView("echo", tier("Set", 50, "perfect", true), echo, nil, 1, nil, OWN)).Glint,
			2,
			"T-251 slice 2 set perfect: the 2 glints only (was 4 sparkles)"
		)
		expect.equal(
			SpikeFxModel.touchView("echo", tier("Set", 50, "good", true), echo, nil, 1, nil, OWN),
			nil,
			"T-251 set good: nothing on the rigs (the ribbon: slice 3)"
		)
		expect.equal(
			SpikeFxModel.touchView("echo", tier("Spike", fast, "perfect", true), late, nil, 1, 1, OWN),
			nil,
			"a late echo draws nothing (no late sparkle)"
		)
		expect.equal(
			SpikeFxModel.touchView("echo", tier("Receive", 50, "perfect", true), echo, nil, 1, nil, OWN),
			nil,
			"receive perfect: no graded layer to draw"
		)

		-- whole: block stuff
		n = names(SpikeFxModel.touchView("echo", tier("Block", fast, "stuff", true), whole, nil, 1, nil, OWN))
		expect.truthy(
			n.ImpactBurst == 1 and n.ImpactCore == nil and n.Sparks == 4 and n.Linger == 3,
			"stuff: burst + 4 sparks + 3 lingering (T-256 item 2; was 6 sparks); T-258: star 12's own core, no quad"
		)
		expect.equal(n.ShockRing, 1, "stuff: the net-plane shock ring (slice 2)")
		expect.equal(n.FloorRing, nil, "stuff: no floor ring")

		-- remote spike perfect (T-270: a Same row, N13 "others = same": the hitter's own layers and counts, the core
		-- too; was T-251's Remote sub-row: the needles + Remote.Sparks, no core)
		local r =
			SpikeFxModel.touchView("remote", tier("Spike", fast, nil, false), predict, nil, 1, 1, REMOTE)
		n = names(r)
		local o =
			names(SpikeFxModel.touchView("echo", tier("Spike", fast, "perfect", true), whole, nil, 1, 1, OWN))
		for _, name in
			{ "ImpactBurst", "ImpactCore", "Sparks", "Ink", "InkFleck", "ShockRing", "FloorRing", "Linger" }
		do
			expect.equal(n[name], o[name], `T-270 remote spike perfect {name} = own whole`)
		end
		expect.truthy(
			n.ImpactBurst == 2 and n.ImpactCore == 1 and n.Ink == 7 and n.InkFleck == 9,
			"remote: star x2, core, 7 ink tongues + 9 flecks (A-279)"
		)
		-- a non-Same remote row keeps its Remote sub-row and never the core (spike good)
		local rg = names(
			SpikeFxModel.touchView("remote", tier("Spike", 100, nil, false), predict, nil, 1, 1, REMOTE)
		)
		expect.equal(rg.ImpactCore, nil, "remote spike good: never the core")

		-- the public marker on a remote receive: T-251, no spark any more (a receive never sparks); the ring only
		local m = SpikeFxModel.touchView(
			"remote",
			tier("Receive", 50, nil, false, true),
			predict,
			Config.Feedback.Impact.MarkerScale,
			1,
			nil,
			REMOTE
		)
		local mn = names(m)
		expect.truthy(mn.Sparks == nil and mn.ImpactBurst == nil, "marker: no spark, no burst")
		expect.equal(mn.ShockRing, 1, "remote receive: the ring")

		-- dive / receive: the ring, no floor ring (T-251: the dive's dust is slice 2)
		local dv =
			names(SpikeFxModel.touchView("predict", tier("Dive", fast, nil, true), predict, nil, 1, nil, OWN))
		expect.truthy(
			dv.ShockRing == 1 and dv.FloorRing == nil and dv.ImpactBurst == nil,
			"dive: the ring only"
		)
		local rv = names(
			SpikeFxModel.touchView("predict", tier("Receive", fast, nil, true), predict, nil, 1, nil, OWN)
		)
		expect.truthy(
			rv.ShockRing == 1 and rv.FloorRing == nil and rv.ImpactBurst == nil,
			"receive: the ring only"
		)

		-- gates
		expect.equal(
			SpikeFxModel.touchView(
				"remote",
				tier("Spike", fast, nil, false, false, 1e6),
				predict,
				nil,
				1,
				1,
				REMOTE
			),
			nil,
			"culled -> nil"
		)
		local off: FxMath.Viewer = { own = true, impact = false, flash = true, quality = 10 }
		expect.equal(
			SpikeFxModel.touchView("predict", tier("Spike", fast, nil, true), predict, nil, 1, 1, off),
			nil,
			"ImpactEffects off -> nil"
		)
		local noFlash: FxMath.Viewer = { own = true, impact = true, flash = false, quality = 10 }
		n = names(
			SpikeFxModel.touchView("echo", tier("Spike", fast, "perfect", true), echo, nil, 1, 1, noFlash)
		)
		expect.equal(n.ImpactCore, nil, "Flash off: no core")
		expect.equal(n.Sparks, 4, "Flash off: the sparks stay")
		local low: FxMath.Viewer = { own = true, impact = true, flash = true, quality = 1 }
		for _, em in
			(
				SpikeFxModel.touchView(
					"predict",
					tier("Spike", fast, nil, true),
					predict,
					nil,
					1,
					1,
					low
				) :: SpikeFxModel.TouchView
			).plan
		do
			expect.truthy(em.layer.LowQuality == true, `low quality: {em.layer.Name} is a LowQuality layer`)
		end

		-- sizes / life / alpha / palette
		local rows = Config.Feedback.Impact.Rows :: any
		local rl = SpikeFxModel.touchView(
			"predict",
			tier("Receive", 0, "late", true),
			predict,
			nil,
			1.15,
			1,
			OWN
		) :: SpikeFxModel.TouchView
		-- T-258 part C slice 2: the receive's ring as the receive draws it (its look: the painted swirl's 2.4-stud peak)
		local ringL = FxMath.touchLook("Receive", FxMath.layer("Spike", "ShockRing") :: FxMath.Layer, true)
		local burstL = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
		expect.near(
			rl.mul,
			rows.Receive.late.Size / SpikeFxModel.peak(ringL) * 1.15,
			1e-9,
			"receive: its ring's studs x scale, no charge (T-256)"
		)
		expect.near(
			rl.life,
			rows.Receive.late.Life / FxMath.lifetime(ringL),
			1e-9,
			"receive life (its ring's)"
		)
		expect.equal(rl.palette, "Receive", "receive palette")
		local sl_tier = tier("Spike", 0, "late", true)
		local sl =
			SpikeFxModel.touchView("predict", sl_tier, predict, nil, 1, 0, OWN) :: SpikeFxModel.TouchView
		expect.near(
			sl.mul,
			rows.Spike.late.Size
				/ SpikeFxModel.peak(SpikeFxModel.mainLayer(sl_tier, true)) -- T-258: the drawn star's peak (6.0)
				* FxMath.chargeScale(0)
				/ FxMath.chargeScale(1),
			1e-9,
			"spike x chargeScale, Size at charge 1"
		)
		expect.near(sl.alpha, rows.Spike.late.Alpha, 1e-9, "spike late alpha 0.5")
		local js = SpikeFxModel.touchView(
			"predict",
			tier(FeedbackMath.impactKind("Spike", true), fast, nil, true),
			predict,
			nil,
			1,
			1,
			OWN
		) :: SpikeFxModel.TouchView
		expect.equal(js.palette, "Serve", "a jump serve reads the serve palette")
		expect.near(
			js.mul,
			rows.Serve.perfect.Size / SpikeFxModel.peak(burstL),
			1e-9,
			"jump serve: no spike charge scale"
		)

		-- spread / fade
		local s8 = SpikeFxModel.spread(8, 5)
		expect.equal(table.concat(s8 :: any, " "), "2 2 2 1 1", "8 over 5")
		expect.equal(table.concat(SpikeFxModel.spread(1, 5) :: any, " "), "1 0 0 0 0", "1 over 5")
		expect.equal(
			table.concat(SpikeFxModel.spread(5, 5) :: any, " "),
			"1 1 1 1 1",
			"5 over 5 (the old spike)"
		)
		expect.equal(table.concat(SpikeFxModel.spread(0 / 0, 2) :: any, " "), "0 0", "NaN -> none")
		local f = SpikeFxModel.fade({ { 0, 0 }, { 0.5, 0.4, 9 }, { 1, 1 } }, 0.5)
		expect.near(f[1][2], 0.5, 1e-9, "opaque -> half")
		expect.near(f[2][2], 0.7, 1e-9, "0.4 -> 0.7")
		expect.equal(f[2][3], 9, "extra fields kept")
		expect.near(f[3][2], 1, 1e-9, "clear stays clear")

		-- ownFlash
		local of =
			SpikeFxModel.ownFlash("echo", tier("Spike", fast, "perfect", true), echo, false) :: SpikeFxModel.OwnFlash
		expect.near(of.fill, rows.Spike.perfect.FlashFill, 1e-9, "perfect fill")
		expect.equal(of.outline, 0, "perfect: the rim")
		expect.equal(of.frames, 2, "2 frames")
		expect.equal(of.rimFrames, 1, "the rim 1 frame")
		local red =
			SpikeFxModel.ownFlash("echo", tier("Spike", fast, "perfect", true), echo, true) :: SpikeFxModel.OwnFlash
		expect.near(
			red.fill,
			1 - (1 - rows.Spike.perfect.FlashFill) * Config.FlashLimit.ReducedIntensity,
			1e-9,
			"reduced fill"
		)
		expect.equal(red.rimFrames, 0, "Reduce flashing: no rim")
		expect.equal(red.outline, 1, "Reduce flashing: no outline")
		local good =
			SpikeFxModel.ownFlash("echo", tier("Spike", fast, "good", true), echo, false) :: SpikeFxModel.OwnFlash
		expect.near(good.fill, rows.Spike.good.FlashFill, 1e-9, "good fill")
		expect.equal(good.frames, 1, "good 1 frame")
		expect.equal(good.rimFrames, 0, "never the rim on a normal hit")
		local stuff =
			SpikeFxModel.ownFlash("echo", tier("Block", fast, "stuff", true), whole, false) :: SpikeFxModel.OwnFlash
		expect.equal(stuff.rimFrames, 0, "stuff: flash, no rim")
		expect.equal(
			SpikeFxModel.ownFlash("predict", tier("Spike", fast, "perfect", true), predict, false),
			nil,
			"predict: none"
		)
		expect.equal(
			SpikeFxModel.ownFlash("echo", tier("Spike", fast, "perfect", true), late, false),
			nil,
			"late echo: none"
		)
		expect.equal(
			SpikeFxModel.ownFlash("remote", tier("Spike", fast, nil, false), predict, false),
			nil,
			"remote: none"
		)
		expect.equal(
			SpikeFxModel.ownFlash("echo", tier("Set", 50, "perfect", true), echo, false),
			nil,
			"set: no flash row"
		)

		-- flashShown: frames at 60 fps, by time; frames drawn at 30 / 60 / 144 fps (the start frame at elapsed 0)
		local function drawn(frames: number, fps: number): number
			local k = 0
			while SpikeFxModel.flashShown(k / fps, frames) do
				k += 1
			end
			return k
		end
		expect.equal(drawn(1, 60), 1, "the rim: 1 frame at 60 fps")
		expect.equal(drawn(2, 60), 2, "2 frames at 60 fps")
		expect.equal(drawn(1, 30), 1, "1 frame at 30 fps (never 0)")
		expect.equal(drawn(2, 30), 1, "2 / 60 s at 30 fps")
		expect.equal(drawn(1, 144), 2, "1 / 60 s at 144 fps")
		expect.truthy(not SpikeFxModel.flashShown(0, 0), "0 frames: none")
		expect.truthy(not SpikeFxModel.flashShown(0 / 0, 2), "NaN: off")
	end)

	test("12. R-224: one flash ask per touch, the timer from the first drawn frame", function()
		local function tier(kind: string, speed: number, grade: string?, isLocal: boolean)
			return FeedbackMath.impactTier(kind, speed, grade, isLocal, 10, nil) :: FeedbackMath.ImpactTier
		end
		local predict = FeedbackMath.confirmLayers("predict")
		local echo = FeedbackMath.confirmLayers("echo", 0.05)
		local late = FeedbackMath.confirmLayers("echo", 0.3)
		local whole = FeedbackMath.wholeLayers()
		local fast = 200
		local function case(
			stage: string,
			t: FeedbackMath.ImpactTier,
			layers: FeedbackMath.Layers,
			v: FxMath.Viewer
		)
			local view = SpikeFxModel.touchView(stage, t, layers, nil, 1, 1, v)
			local f = if v.own then SpikeFxModel.ownFlash(stage, t, layers, false) else nil
			local core = false
			if view then
				for _, e in view.plan do
					core = core or e.layer.Name == "ImpactCore"
				end
			end
			return SpikeFxModel.wantsFlash(view, f), core, f ~= nil
		end
		local w, core, body = case("echo", tier("Spike", fast, "perfect", true), echo, OWN)
		-- T-258: the painted stars carry their own white core: the stuff keeps only the body flash. T-270: N13 draws
		-- the white-hot core over star 13: the spike perfect's core and body flash share the one ask
		expect.truthy(w and core and body, "spike perfect echo in time: core + body flash, one ask (T-270)")
		w, core, body = case("echo", tier("Block", fast, "stuff", true), whole, OWN)
		expect.truthy(w and not core and body, "block stuff: body flash, one ask (no core quad)")
		w, core, body = case("echo", tier("Spike", fast, "good", true), echo, OWN)
		expect.truthy(w and not core and body, "spike good: body flash only, still one ask")
		w = case("predict", tier("Spike", fast, nil, true), predict, OWN)
		expect.equal(w, false, "predict: no ask")
		w, core, body = case("remote", tier("Spike", fast, nil, false), predict, REMOTE)
		-- T-270: the spike perfect is a Same row: another viewer's screen draws the white core too (its own one ask,
		-- FlashGate on that screen), never the hitter's body flash
		expect.truthy(
			w and core and not body,
			"remote spike perfect: the core, one ask, no body flash (T-270)"
		)
		w = case("remote", tier("Spike", 100, nil, false), predict, REMOTE)
		expect.equal(w, false, "remote spike good: no ask")
		w = case("echo", tier("Spike", fast, "perfect", true), late, OWN)
		expect.equal(w, false, "late echo: no ask")
		expect.equal(SpikeFxModel.wantsFlash(nil, nil), false, "nothing: no ask")

		-- flashStart, frame by frame: RenderStepped of frame k at k / fps, then the frame draws. The handler at `h`
		-- enables the flash (pending); a frame draws it when the handler ran before that frame's RenderStepped.
		local function frames(fps: number, h: number, flashFrames: number, rim: number): (number, number)
			local at: number? = nil
			local pending = false
			local handled = false
			local lit, rimLit = 0, 0
			local rimOn, on = false, false
			for k = 0, 60 do
				local now = k / fps
				if not handled and h <= now then
					handled, pending, on, rimOn = true, true, true, rim > 0 -- the handler ran before this RenderStepped
				end
				-- stepFlash
				local a = SpikeFxModel.flashStart(pending, at, now)
				at, pending = a, false
				if a ~= nil then
					if not SpikeFxModel.flashShown(now - a, flashFrames) then
						on, rimOn, at = false, false, nil
					elseif not SpikeFxModel.flashShown(now - a, rim) then
						rimOn = false
					end
				end
				-- the frame draws
				if on then
					lit += 1
				end
				if on and rimOn then
					rimLit += 1
				end
			end
			return lit, rimLit
		end
		for _, fps in { 30, 60, 144 } do
			local dt = 1 / fps
			local rs = 10 * dt
			for _, off in
				{ { "-1 frame", -dt + 1e-4 }, { "at", 0 }, { "+1 frame", 1e-4 }, { "+0.6 frame", 0.6 * dt } }
			do
				local h = rs + off[2]
				local lit, rimLit = frames(fps, h, 2, 1)
				local tag = `{fps} fps, handler {off[1]}`
				if fps == 60 then
					expect.equal(rimLit, 1, `{tag}: the rim on exactly 1 drawn frame`)
					expect.equal(lit, 2, `{tag}: the perfect flash 2 frames`)
				else
					expect.truthy(rimLit >= 1, `{tag}: the rim drawn (>= 1 frame), got {rimLit}`)
					expect.truthy(lit >= rimLit and lit >= 1, `{tag}: the flash drawn, got {lit}`)
				end
				local lit1 = frames(fps, h, 1, 0)
				expect.truthy(lit1 >= 1, `{tag}: a 1-frame flash never 0 frames`)
			end
		end
		expect.equal(SpikeFxModel.flashStart(true, nil, 5), 5, "pending: stamped now")
		expect.equal(SpikeFxModel.flashStart(false, 3, 5), 3, "stamped: kept")
		expect.equal(SpikeFxModel.flashStart(false, nil, 5), nil, "idle: nil")

		-- source pin: one ask in Touch, none in ownFlash, the core uses the touch's answer
		local src = fs.readFile("src/client/Controllers/SpikeFx.luau"):gsub("\r", "")
		local touch = src:match("\nfunction SpikeFx:Touch%(.-\nend\n") or ""
		local own = src:match("\nlocal function ownFlash%(.-\nend\n") or ""
		local fireFn = src:match("\nlocal function fire%(.-\nend\n") or ""
		expect.truthy(#touch > 0 and #own > 0 and #fireFn > 0, "pin: Touch / ownFlash / fire found")
		local _, asks = touch:gsub("FlashGate%.tryStart%(", "")
		expect.equal(asks, 1, "pin: SpikeFx:Touch asks FlashGate once")
		expect.truthy(
			touch:find("SpikeFxModel.wantsFlash(", 1, true) ~= nil,
			"pin: Touch asks only when wantsFlash"
		)
		expect.truthy(own:find("tryStart", 1, true) == nil, "pin: ownFlash never asks")
		expect.truthy(
			own:find("localNow", 1, true) == nil,
			"pin: ownFlash never stamps the clock (stepFlash does)"
		)
		expect.truthy(fireFn:find("shot.flashOk", 1, true) ~= nil, "pin: the core uses the touch's answer")
	end)
	test("13. T-188 part A slice 2: per-touch shapes, the spark fan, the budget, the heavy trail", function()
		local SH = (Config.Feedback.Impact :: any).Shapes
		local rows = Config.Feedback.Impact.Rows :: any
		local function tier(kind: string, speed: number, grade: string?, isLocal: boolean)
			return FeedbackMath.impactTier(kind, speed, grade, isLocal, 10, nil) :: FeedbackMath.ImpactTier
		end
		local echo = FeedbackMath.confirmLayers("echo", 0.05)
		local predict = FeedbackMath.confirmLayers("predict")
		local whole = FeedbackMath.wholeLayers()
		local fast = 200

		-- star rows: T-250 pass 3, the Sparks layer's forward cone around v_out (no star shape any more)
		local sparksL = FxMath.layer("Spike", "Sparks") :: FxMath.Layer
		local cone = sparksL.SpreadDeg :: { number }
		expect.equal(SH.StarDeg, nil, "StarDeg removed")
		for _, c in
			{
				{ "Spike", "perfect" },
				{ "Spike", "good" },
				{ "JumpServe", "perfect" },
				{ "JumpServe", "good" },
				{ "Spike", "late" },
				{ "Set", "perfect" },
				{ "Receive", "perfect" },
				{ "Dive", nil },
			}
		do
			local t = tier(c[1], fast, c[2], true)
			expect.equal(SpikeFxModel.shapes(t).Sparks, nil, `{c[1]} {c[2]}: the layer's forward cone`)
		end
		local v = Vector3.new(0.3, 0.8, -0.5).Unit
		local dirs = FxMath.sparkDirs(v, 8, cone[1], cone[2])
		for i, d in dirs do
			local ang = math.deg(math.acos(math.clamp(d:Dot(v), -1, 1)))
			expect.truthy(
				ang >= cone[1] - 1e-3 and ang <= cone[2] + 1e-3,
				`perfect ray {i}: {ang} deg, forward`
			)
			expect.truthy(ang <= 35 + 1e-3, `perfect ray {i}: never sideways`)
		end

		-- receive (T-251: no burst; the recipe's ring across v_out) and band (block)
		expect.equal(SH.FlatSquash, nil, "T-251: the receive's flat burst is gone")
		expect.equal(SH.BandScale, nil, "T-251: the stuff ring is sized by the row's studs")
		for _, g in { "perfect", "good", "late" } do
			local sh = SpikeFxModel.shapes(tier("Receive", 50, g, true))
			expect.equal(sh.ImpactBurst, nil, `receive {g}: no burst shape`)
			expect.equal(sh.ShockRing, nil, `receive {g}: the recipe's ring`)
		end
		local stuff = tier("Block", fast, "stuff", true)
		local sh = SpikeFxModel.shapes(stuff)
		expect.equal((sh.ImpactBurst :: any).squash, SH.BandSquash, "stuff: band burst")
		expect.truthy(SH.BandSquash < 0, "band: wider than tall")
		expect.truthy(
			(sh.Sparks :: any).net
				and (sh.Sparks :: any).spread[1] == 90
				and (sh.Sparks :: any).spread[2] == 90,
			"stuff: radial sparks in the net plane"
		)
		local ring = sh.ShockRing :: SpikeFxModel.Shape
		expect.truthy(ring ~= nil and ring.net == true, "stuff: the ring in the net plane")
		expect.near(ring.life :: number, SH.BandLife, 1e-9, "stuff ring: BandLife")
		local rstuff = tier("Block", fast, "stuff", false)
		local rring = SpikeFxModel.shapes(rstuff).ShockRing :: SpikeFxModel.Shape
		expect.truthy(rring.net == true and rring.life == SH.BandLife, "remote stuff: the same ring")
		local soft = tier("Block", fast, "soft", true)
		local ssh = SpikeFxModel.shapes(soft)
		expect.equal(ssh.ImpactBurst, nil, "soft: no burst (T-251)")
		expect.truthy(
			ssh.ShockRing ~= nil and (ssh.ShockRing :: any).net and (ssh.ShockRing :: any).life == nil,
			"soft: the net-plane ring is its main layer (the row's own life)"
		)
		local sv =
			SpikeFxModel.touchView("remote", soft, predict, nil, 1, nil, REMOTE) :: SpikeFxModel.TouchView
		expect.equal(#sv.plan, 1, "soft: one layer")
		expect.equal(sv.plan[1].layer.Name, "ShockRing", "soft: the small ring")
		local stv = SpikeFxModel.touchView("echo", stuff, whole, nil, 1, nil, OWN) :: SpikeFxModel.TouchView
		expect.truthy(stv.shapes.ShockRing ~= nil, "stuff view carries the ring shape")
		for i, d in FxMath.sparkDirs(Vector3.xAxis, 6, 90, 90) do
			expect.near(d.X, 0, 1e-9, `band ray {i}: in the net plane`)
		end
		local plain = SpikeFxModel.touchView(
			"predict",
			tier("Spike", fast, nil, true),
			predict,
			nil,
			1,
			1,
			OWN
		) :: SpikeFxModel.TouchView
		expect.equal(plain.shapes.ShockRing, nil, "spike: the recipe's ring")

		-- the fan
		local sparksLayer = FxMath.layer("Spike", "Sparks") :: FxMath.Layer
		local maxRow = 0
		for _, rs in rows do
			for _, row in rs do
				maxRow = math.max(maxRow, row.Sparks or 0)
			end
		end
		local rig = SpikeFxModel.sparkFan(sparksLayer)
		expect.equal(rig, math.max(sparksLayer.Count, maxRow), "sparkFan = the largest row's sparks")
		expect.equal(rig, 5, "sparkFan 5 today (T-256 item 2: spike perfect 8 -> 5 + 3 lingering)")
		expect.equal(
			SpikeFxModel.fan(sparksLayer.Count, rig),
			sparksLayer.Count,
			"the recipe's sparks keep their count of directions"
		)
		for i, c in SpikeFxModel.spread(sparksLayer.Count, SpikeFxModel.fan(sparksLayer.Count, rig)) do
			expect.equal(c, 1, `recipe spark dir {i}: 1 each, as before`)
		end
		local d1 = FxMath.sparkDirs(
			v,
			SpikeFxModel.fan(sparksLayer.Count, rig),
			sparksLayer.SpreadDeg[1],
			sparksLayer.SpreadDeg[2]
		)
		local d0 = FxMath.sparkDirs(v, sparksLayer.Count, sparksLayer.SpreadDeg[1], sparksLayer.SpreadDeg[2])
		for i = 1, #d0 do
			expect.near((d1[i] - d0[i]).Magnitude, 0, 1e-12, `recipe spark dir {i} unchanged`)
		end
		expect.equal(SpikeFxModel.fan(5, rig), 5, "perfect: 5 rays")
		expect.equal(SpikeFxModel.fan(1, rig), 1, "marker: 1")
		expect.equal(SpikeFxModel.fan(0, rig), 1, "0 -> 1")
		expect.equal(SpikeFxModel.fan(12, rig), rig, "clamped to the rig")
		expect.equal(SpikeFxModel.fan(0 / 0, rig), 1, "NaN -> 1")

		-- the budget: every kind x grade x speed x stage x viewer
		local stages = {
			{ "predict", predict, OWN, true },
			{ "echo", echo, OWN, true },
			{ "echo", whole, OWN, true },
			{ "remote", predict, REMOTE, false },
		}
		local checked = 0
		for _, kind in { "Spike", "JumpServe", "Serve", "Block", "Set", "Feint", "Receive", "Dig", "Dive" } do
			for _, g in { "perfect", "good", "late", "stuff", "soft", "float", "hard" } do
				for _, speed in { 0, 60, 100, 200 } do
					for _, st in stages do
						local t =
							FeedbackMath.impactTier(kind, speed, if st[4] then g else nil, st[4], 10, nil)
						local view = t
							and SpikeFxModel.touchView(
								st[1],
								t,
								st[2],
								Config.Feedback.Impact.MarkerScale,
								1,
								1,
								st[3]
							)
						if view then
							local total, spk, rings = 0, 0, 0
							for _, e in view.plan do
								total += e.count
								if e.layer.Name == "Sparks" then
									spk += e.count
								elseif e.layer.Name == "ShockRing" or e.layer.Name == "FloorRing" then
									rings += e.count
								end
							end
							local tag = `{kind} {g} {speed} {st[1]}`
							-- T-270: the N13 spike perfect (a Same row) is over the 12-particle phone target by the
							-- human's choice ("max effort"; spec.md cost 94 a touch, advisory): its cap is the spec's
							-- own count; the phone fallback lands in T-270 slice 6
							local cap = if t and t.same then 94 else 12
							expect.truthy(total <= cap, `{tag}: {total} <= {cap} particles`)
							expect.truthy(spk <= 8, `{tag}: {spk} <= 8 sparks`)
							expect.truthy(rings <= 2, `{tag}: {rings} <= 2 rings`)
							checked += 1
						end
					end
				end
			end
		end
		expect.truthy(checked > 50, `budget cases {checked}`)

		-- the heavy trail
		local plainLook = SpikeFxModel.trailLook(nil)
		expect.truthy(not plainLook.heavy and plainLook.crackle == 0, "nil: plain, no crackle")
		expect.near(plainLook.width, FX.Trail.Width, 1e-9, "plain width")
		expect.near(plainLook.life, FX.Trail.Life, 1e-9, "plain life")
		local power = FX.Trail.Heavy.Power
		expect.truthy(not SpikeFxModel.trailLook(power - 1e-3).heavy, "just under Power: plain")
		expect.truthy(not SpikeFxModel.trailLook(0 / 0).heavy, "NaN: plain")
		for _, c in { power, 1 } do
			local h = SpikeFxModel.trailLook(c)
			expect.truthy(h.heavy, `charge {c}: heavy`)
			expect.near(h.width, FX.Trail.Width * FX.Trail.Heavy.Width, 1e-9, `charge {c}: width`)
			expect.near(h.life, FX.Trail.Life * FX.Trail.Heavy.Life, 1e-9, `charge {c}: life`)
			expect.truthy(h.life <= 0.3, `charge {c}: life <= 0.3 s (R7)`)
			expect.truthy(h.width > plainLook.width, `charge {c}: heavier`)
			expect.equal(h.crackle, FX.Trail.Heavy.CrackleRate, `charge {c}: crackle`)
		end
		expect.equal(power, 0.85, "p >= 0.85 (case study)")
		local BallSim = require("../src/shared/BallSim")
		local full = Vector3.new(0, -0.3, 1).Unit * Tune.get("Spike.MaxSpeed") * BallSim.timeScale()
		expect.truthy(
			SpikeFxModel.trailLook(FxMath.contactCharge(full)).heavy,
			"a full spike's launch: heavy"
		)
		local mid = Tune.get("Spike.MinSpeed")
			+ 0.5 * (Tune.get("Spike.MaxSpeed") - Tune.get("Spike.MinSpeed"))
		local half = Vector3.new(0, -0.3, 1).Unit * mid * BallSim.timeScale()
		expect.truthy(
			not SpikeFxModel.trailLook(FxMath.contactCharge(half)).heavy,
			"a charge-0.5 spike: plain"
		)

		-- source pins (the view)
		local src = fs.readFile("src/client/Controllers/SpikeFx.luau"):gsub("\r", "")
		local makeRig = src:match("\nlocal function makeRig%(.-\nend\n") or ""
		local fireFn = src:match("\nlocal function fire%(.-\nend\n") or ""
		local ballFrame = src:match("\nfunction SpikeFx:BallFrame%(.-\nend\n") or ""
		local clear = src:match("\nlocal function clearTrail%(.-\nend\n") or ""
		expect.truthy(#makeRig > 0 and #fireFn > 0 and #ballFrame > 0 and #clear > 0, "pin: functions found")
		expect.truthy(
			makeRig:find("SpikeFxModel.sparkFan(layer)", 1, true) ~= nil,
			"pin: the rig fans sparkFan"
		)
		expect.truthy(fireFn:find("SpikeFxModel.fan(", 1, true) ~= nil, "pin: fire uses fan")
		for _, prop in { "e.Squash = ", "e.Orientation = ", "e.Rotation = " } do
			local at = fireFn:find(prop, 1, true)
			expect.truthy(at ~= nil, `pin: fire sets {prop}every emit`)
			local before = fireFn:sub(1, at or 1)
			local _, ifs = before:gsub("\n%s*if ", "")
			local _, ends = before:gsub("\n%s*end\n", "")
			expect.equal(ifs - ends, 0, `pin: {prop}is not inside an if (pooled rigs)`)
		end
		expect.truthy(
			ballFrame:find("SpikeFxModel.trailLook(", 1, true) ~= nil and ballFrame:find("v0", 1, true) ~= nil,
			"pin: BallFrame reads trailLook from the path's v0"
		)
		expect.truthy(clear:find("crackle:Clear()", 1, true) ~= nil, "pin: clearTrail clears the crackle")
	end)
	test("14. T-250: emitLook (aimed burst, needle sparks, upright shapes) + the view pins", function()
		local burst = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
		local sparks = FxMath.layer("Spike", "Sparks") :: FxMath.Layer
		local ring = FxMath.layer("Spike", "ShockRing") :: FxMath.Layer
		local SH = (Config.Feedback.Impact :: any).Shapes
		-- the spike burst: aimed (FxMath.burstRotation), unsquashed, its own orientation
		local b = SpikeFxModel.emitLook(burst, nil, 30)
		expect.equal(b.upright, false, "burst: FacingCamera")
		local want = FxMath.burstRotation(burst, 30)
		expect.equal(b.rotation[1], want[1], "burst aimed lo")
		expect.equal(b.rotation[2], want[2], "burst aimed hi")
		expect.truthy(b.rotation[2] - b.rotation[1] <= 24 + 1e-9, "not a random 0..360")
		expect.equal(b.squash[1][2], 0, "burst unsquashed")
		-- a band block burst: upright, its squash, Rotation 0 (not aimed)
		local f = SpikeFxModel.emitLook(burst, { squash = SH.BandSquash }, 30)
		expect.equal(f.upright, true, "band: upright")
		expect.equal(f.squash[1][2], SH.BandSquash, "band squash")
		expect.equal(f.rotation[1], 0, "band: Rotation 0")
		expect.equal(f.rotation[2], 0, "band: Rotation 0 (hi)")
		-- the needle sparks: the layer's Squash keys, their own orientation (VelocityParallel)
		local s = SpikeFxModel.emitLook(sparks, nil, 30)
		expect.equal(s.upright, false, "sparks: VelocityParallel")
		expect.equal(s.squash, sparks.Squash, "sparks: the layer's squash")
		expect.truthy(s.squash[1][2] >= 3, "needles (squash >= 3), not squares")
		expect.equal(s.rotation[1], 0, "sparks not aimed (VelocityParallel aims them)")
		local sn = SpikeFxModel.emitLook(sparks, { net = true, spread = { 90, 90 } }, nil)
		expect.equal(sn.squash, sparks.Squash, "a net-plane spark shape keeps the needles")
		local r = SpikeFxModel.emitLook(ring, nil, 30)
		expect.equal(r.rotation[1], 0, "ring 0..360")
		expect.equal(r.rotation[2], 360, "ring 0..360 (hi)")
		-- the view: the angle per viewer at the contact, fed to emitLook before :Emit; textures via textureKey; the
		-- emitter lifetime is a range
		local src = fs.readFile("src/client/Controllers/SpikeFx.luau"):gsub("\r", "")
		local fireFn = src:match("\nlocal function fire%(.-\nend\n") or ""
		local playFn = src:match("\nlocal function play%(.-\nend\n") or ""
		local texFn = src:match("\nlocal function texture%(.-\nend\n") or ""
		local applyFn = src:match("\nlocal function apply%(.-\nend\n") or ""
		expect.truthy(
			playFn:find("FxMath.screenAngle(camera.CFrame, pos, vOut)", 1, true) ~= nil,
			"pin: play aims per viewer"
		)
		local look = fireFn:find("SpikeFxModel.emitLook(layer, shape, shot.angle, shot.across)", 1, true)
		local emit = fireFn:find(":Emit(", 1, true)
		expect.truthy(
			look ~= nil and emit ~= nil and (look :: number) < (emit :: number),
			"pin: Rotation set before :Emit"
		)
		expect.truthy(texFn:find("FxMath.textureKey(layer)", 1, true) ~= nil, "pin: the texture fallback")
		expect.truthy(
			applyFn:find("NumberRange.new(p.lifetimeMin, p.lifetime)", 1, true) ~= nil,
			"pin: lifetime range"
		)
	end)
	test("15. T-251 / T-256: each action's own layers (own + remote) and absolute peak studs", function()
		local rows = Config.Feedback.Impact.Rows :: any
		local predict = FeedbackMath.confirmLayers("predict")
		local whole = FeedbackMath.wholeLayers()
		local ST = Config.Feedback.Impact.Speed :: any
		-- the layers a touch plays, "Name xcount" sorted ("" = nil view)
		local function sig(view: SpikeFxModel.TouchView?): string
			if not view then
				return ""
			end
			local out = {}
			for _, e in view.plan do
				table.insert(out, `{e.layer.Name}x{e.count}`)
			end
			table.sort(out)
			return table.concat(out, " ")
		end
		-- the own screen (whole: the input frame + the graded echo), PER_ACTION.md's "Own view"
		local OWN_TABLE = {
			{ "Spike", "perfect", "ImpactBurstx2 ImpactCorex1 InkFleckx9 Inkx7 Sparksx4" }, -- T-270 N13; A-279: 7 + 9 ink
			{ "Spike", "good", "ImpactBurstx2 Sparksx4" }, -- T-258 v2; T-270: the N13 look's star x2
			{ "Spike", "late", "ImpactBurstx2" },
			{ "JumpServe", "perfect", "ImpactBurstx1 Lingerx3 ShockRingx1 Sparksx4" }, -- T-258: star 12's own core
			{ "JumpServe", "good", "ImpactBurstx1 Lingerx3 Sparksx3" },
			{ "JumpServe", "late", "ImpactBurstx1" },
			{ "Serve", "perfect", "ImpactBurstx1" }, -- the floater's pop
			{ "Block", "stuff", "ImpactBurstx1 Inkx2 Lingerx3 ShockRingx1 Sparksx4" }, -- T-258: star 12's core + ink
			{ "Block", "soft", "ShockRingx1" },
			{ "Set", "perfect", "Glintx2" }, -- T-251 slice 2 (the ribbon: slice 3)
			{ "Set", "good", "" },
			{ "Set", "late", "" },
			{ "Feint", "perfect", "" },
			{ "Receive", "perfect", "Puffx2 ShockRingx1" },
			{ "Receive", "good", "Puffx2 ShockRingx1" },
			{ "Receive", "late", "ShockRingx1" },
			{ "Dig", "perfect", "Puffx2 ShockRingx1" },
			{ "Dive", "hard", "Dustx4 ShockRingx1" },
			{ "Dive", "soft", "Dustx4 ShockRingx1" },
		}
		for _, c in OWN_TABLE do
			local speed = if c[2] == "hard" then 95 elseif c[2] == "soft" then 30 else 60
			local t = FeedbackMath.impactTier(c[1], speed, c[2], true, 10) :: FeedbackMath.ImpactTier
			local got = sig(SpikeFxModel.touchView("echo", t, whole, nil, 1, 1, OWN))
			expect.equal(got, c[3], `own {c[1]} {c[2]}`)
		end
		-- every other player (the remote stage, the speed tier), PER_ACTION.md's "Others"; never a core except on a Same
		-- row (T-270: the N13 spike perfect, the hitter's own table row)
		local REMOTE_TABLE = {
			{ "Spike", ST.Spike.Top, "ImpactBurstx2 ImpactCorex1 InkFleckx9 Inkx7 Sparksx4" }, -- T-270 Same; A-279 7 + 9
			{ "Spike", (ST.Spike.Top + ST.Spike.Mid) / 2, "ImpactBurstx2 Sparksx2" },
			{ "Spike", 0, "ImpactBurstx2" },
			{ "JumpServe", ST.Serve.Top, "ImpactBurstx1 Sparksx2" },
			{ "Serve", 100, "" }, -- T-258 item 6: the float pop is own view only
			{ "Block", 0, "ShockRingx1", "soft" },
			{ "Block", 0, "ImpactBurstx1 Inkx2 ShockRingx1 Sparksx3", "stuff" }, -- T-258 item 3: the ink is public
			{ "Set", ST.Set.Top, "" },
			{ "Set", 0, "" },
			{ "Feint", 200, "" },
			{ "Receive", 95, "ShockRingx1" },
			{ "Dig", 30, "ShockRingx1" },
			{ "Dive", 95, "Dustx3 ShockRingx1" }, -- "the ring + 3 dust puffs"
			{ "Dive", 30, "Dustx3 ShockRingx1" },
		}
		for _, c in REMOTE_TABLE do
			local t = FeedbackMath.impactTier(c[1], c[2], c[4], false, 10) :: FeedbackMath.ImpactTier
			local view =
				SpikeFxModel.touchView("remote", t, predict, Config.Feedback.Impact.MarkerScale, 1, 1, REMOTE)
			expect.equal(sig(view), c[3], `remote {c[1]} at {c[2]} {c[4] or ""}`)
			if view then
				local total = 0
				for _, e in view.plan do
					total += e.count
				end
				expect.truthy(
					total <= 5 or c[1] == "Block" or t.same,
					`remote {c[1]}: {total} <= 5 particles`
				)
			end
		end
		-- a set never emits a burst or a ring at any tier, stage or viewer; only Spike / JumpServe / stuff (and the
		-- floater's 0.9-stud pop) ever emit ImpactBurst
		local stages = {
			{ "predict", predict, OWN, true },
			{ "echo", whole, OWN, true },
			{ "remote", predict, REMOTE, false },
		}
		for _, kind in { "Spike", "JumpServe", "Serve", "Block", "Set", "Feint", "Receive", "Dig", "Dive" } do
			for _, g in { "perfect", "good", "late", "stuff", "soft" } do
				for _, speed in { 0, 50, 95, 130, 200 } do
					for _, st in stages do
						local t =
							FeedbackMath.impactTier(kind, speed, g, st[4], 10) :: FeedbackMath.ImpactTier
						local view = SpikeFxModel.touchView(st[1], t, st[2], 0.6, 1, 1, st[3])
						local n = {}
						for _, e in (if view then view.plan else {}) :: { FxMath.Emit } do
							n[e.layer.Name] = true
						end
						local at = `{kind} {g} {speed} {st[1]}`
						if kind == "Set" or kind == "Feint" then
							-- T-251 slice 2: a set draws only its glints (own perfect); a feint nothing
							for name in n do
								expect.equal(name, "Glint", `{at}: a set draws no burst, ring or spark`)
							end
							if kind == "Feint" or st[1] == "remote" or t.tier ~= "perfect" then
								expect.equal(view, nil, `{at}: nothing (only an own perfect set glints)`)
							end
						end
						if kind == "Receive" or kind == "Dig" or kind == "Dive" then
							expect.truthy(
								not n.Linger and not n.Glint,
								`{at}: no lingering sparks, no glints`
							)
						end
						if n.Linger then
							local ok = st[1] ~= "remote"
								and (
									kind == "Spike"
									or kind == "JumpServe"
									or (kind == "Block" and t.tier == "stuff")
								)
							expect.truthy(ok, `{at}: lingers only on an own spike / jump serve / stuff`)
						end
						if kind == "Receive" or kind == "Dig" or kind == "Dive" then
							expect.truthy(not n.ImpactBurst and not n.Sparks, `{at}: no star, no sparks`)
						end
						if n.ImpactBurst then
							local ok = kind == "Spike"
								or kind == "JumpServe"
								or (kind == "Block" and t.tier == "stuff")
								or (kind == "Serve" and t.size <= 0.9)
							expect.truthy(ok, `{at}: may burst`)
						end
					end
				end
			end
		end
		-- T-256 part C item 1: the main layer's peak in absolute studs (charge 1 / 0, distance 0 / past the comp's max)
		local function peakStuds(kind: string, g: string, charge: number, dist: number): number
			local t = FeedbackMath.impactTier(kind, 60, g, true, 10) :: FeedbackMath.ImpactTier
			local view =
				SpikeFxModel.touchView("echo", t, whole, nil, 1, charge, OWN) :: SpikeFxModel.TouchView
			local main = SpikeFxModel.mainLayer(t, true) -- T-258: as the own view draws it (Sheets.Look)
			local p = SpikeFxModel.props(main, { own = true, dist = dist, aligned = false, mul = view.mul })
			local m = 0
			for _, k in p.size do
				m = math.max(m, k[2])
			end
			return m
		end
		local far = 1000
		local compMax = FX.DistanceComp.Max
		local lo = FxMath.chargeScale(0) / FxMath.chargeScale(1)
		local PEAKS = {
			{ "Spike", "perfect", rows.Spike.perfect.Size, true },
			{ "Spike", "late", rows.Spike.late.Size, true },
			{ "JumpServe", "perfect", rows.Serve.perfect.Size, false },
			{ "Serve", "perfect", rows.Serve.float.Size, false },
			{ "Block", "stuff", rows.Block.stuff.Size, false },
			{ "Block", "soft", rows.Block.soft.Size, false },
			{ "Receive", "perfect", rows.Receive.perfect.Size, false },
			{ "Receive", "late", rows.Receive.late.Size, false },
		}
		expect.near(
			rows.Spike.perfect.Size,
			12.65,
			1e-9,
			"spike perfect 12.65 studs (T-270 N13; was 6.0 T-258 motion_v2)"
		)
		expect.near(rows.Serve.perfect.Size, 4.4, 1e-9, "jump serve perfect 4.4 studs")
		expect.near(rows.Serve.float.Size, 0.9, 1e-9, "float pop 0.9 studs")
		for _, c in PEAKS do
			local at = `{c[1]} {c[2]}`
			expect.near(peakStuds(c[1], c[2], 1, 0), c[3], 1e-9, `{at}: Size studs at charge 1, distance 0`)
			expect.near(
				peakStuds(c[1], c[2], 0, 0),
				c[3] * (if c[4] then lo else 1),
				1e-9,
				`{at}: charge 0 (x chargeScale on the spike only)`
			)
			expect.near(
				peakStuds(c[1], c[2], 1, far),
				c[3] * compMax,
				1e-9,
				`{at}: x DistanceComp.Max far away`
			)
		end
		expect.truthy(compMax <= 1.4 and FxMath.chargeScale(1) <= 1.15, "the pass-3 caps stay")
	end)

	test("16. T-251 slice 2 / T-256 item 2: the touch-only layers (glints, puffs, dust, linger)", function()
		local touch = FxMath.layers("Touch")
		local names = {}
		for _, l in touch do
			table.insert(names, l.Name)
			-- well-formed: what the view's makeEmitter / place read
			expect.truthy(FX.Textures[l.Texture] ~= nil, `{l.Name}: a Textures key`)
			expect.truthy(FxMath.textureKey(l) ~= nil, `{l.Name}: a sheet to draw`)
			expect.truthy(l.Flipbook == "None" or l.Flipbook == "Grid2x2", `{l.Name} flipbook`)
			expect.truthy(l.EmitAt >= 0 and l.Rate == nil, `{l.Name}: a one-shot emit`)
			expect.truthy(l.SpreadDeg ~= nil and l.SpreadDeg[1] <= l.SpreadDeg[2], `{l.Name}: a fanned cone`)
			expect.truthy(
				not l.Fades and not l.Scaled,
				`{l.Name}: own lifetime / size (no Spike.Life, no BurstScale)`
			)
			local _, hi = FxMath.lifetimeRange(l)
			expect.truthy(hi <= 0.4 + 1e-9, `{l.Name}: <= 0.4 s`)
			-- T-256 item 3: LightEmission > 0 only on the glints / sparks; the bodies alpha-blended
			if l.Name == "Puff" or l.Name == "Dust" or l.Name == "Ink" or l.Name == "InkFleck" then
				expect.equal(l.LightEmission, 0, `{l.Name}: a body, LightEmission 0`)
			end
		end
		expect.equal(
			table.concat(names, " "),
			"Glint Puff Dust Linger Ink InkFleck",
			"the four layers + T-258's ink + A-279's flecks"
		)
		local glint = FxMath.layer("Touch", "Glint") :: FxMath.Layer
		local puff = FxMath.layer("Touch", "Puff") :: FxMath.Layer
		local dust = FxMath.layer("Touch", "Dust") :: FxMath.Layer
		local linger = FxMath.layer("Touch", "Linger") :: FxMath.Layer
		-- PER_ACTION's numbers
		expect.near(SpikeFxModel.peak(glint), 0.3, 1e-9, "glints 0.3 studs")
		expect.near(FxMath.lifetime(glint), 0.12, 1e-9, "glints 0.12 s")
		expect.near(SpikeFxModel.peak(puff), 0.8, 1e-9, "puffs 0.8 studs")
		expect.near(1 - puff.Transparency[1][2], 0.6, 1e-9, "puffs alpha 0.6")
		expect.truthy(SpikeFxModel.peak(dust) >= 1 and SpikeFxModel.peak(dust) <= 1.5, "dust 1-1.5 studs")
		expect.near(FxMath.lifetime(dust), 0.35, 1e-9, "dust 0.35 s (Architect ruling 2)")
		expect.equal(dust.Along, "Up", "dust on the floor, out along it")
		local lo, hi = FxMath.lifetimeRange(linger)
		expect.truthy(lo >= 0.2 - 1e-9 and hi <= 0.4 + 1e-9 and hi - lo >= 0.15, "linger 0.2-0.4 s, mixed")
		expect.truthy(
			hi > FxMath.lifetime(FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer),
			"outlives the burst"
		)
		expect.truthy((linger.Drag or 0) > 0, "linger: drag so they slow")
		expect.truthy(linger.EmitAt > 0, "linger: after the burst")

		-- through the real touchView: absolute studs / lifetimes, x the Remote Scale only
		local whole = FeedbackMath.wholeLayers()
		local predict = FeedbackMath.confirmLayers("predict")
		local echo = FeedbackMath.confirmLayers("echo", 0.05)
		local function view(
			kind: string,
			g: string?,
			own: boolean,
			layers: any,
			speed: number?,
			scale: number?
		)
			local t = FeedbackMath.impactTier(kind, speed or 60, g, own, 10) :: FeedbackMath.ImpactTier
			return SpikeFxModel.touchView(
				if own then "echo" else "remote",
				t,
				layers,
				nil,
				scale or 1,
				1,
				if own then OWN else REMOTE
			),
				t
		end
		local function count(v: SpikeFxModel.TouchView?, name: string): number
			for _, e in (if v then v.plan else {}) :: { FxMath.Emit } do
				if e.layer.Name == name then
					return e.count
				end
			end
			return 0
		end
		local function studs(v: SpikeFxModel.TouchView, layer: FxMath.Layer, dist: number?): number
			local sh = v.shapes[layer.Name]
			local p =
				SpikeFxModel.props(layer, { own = true, dist = dist or 0, aligned = false, mul = sh.mul })
			local m = 0
			for _, k in p.size do
				m = math.max(m, k[2])
			end
			return m
		end
		-- T-258 v2: the spike perfect has no lingering sparks; the jump serve / stuff keep them
		local sp = view("Spike", "perfect", true, whole) :: SpikeFxModel.TouchView
		expect.equal(count(sp, "Linger"), 0, "spike perfect: no lingering (T-258 v2)")
		local js = view("JumpServe", "perfect", true, whole) :: SpikeFxModel.TouchView
		expect.equal(count(js, "Linger"), 3, "jump serve perfect: 3 lingering")
		expect.near(studs(js, linger), SpikeFxModel.peak(linger), 1e-9, "linger at its own studs")
		expect.near(js.mul, 0.8, 1e-9, "the jump serve's burst mul 4.4 / 5.5")
		expect.near(studs(js, linger), SpikeFxModel.peak(linger), 1e-9, "linger not x the burst's mul")
		expect.truthy(js.shapes.Linger.ownLife == true, "linger keeps its own lifetime")
		expect.near(
			studs(js, linger, 1000),
			SpikeFxModel.peak(linger) * FX.DistanceComp.Max,
			1e-9,
			"x DistanceComp far"
		)
		local set = view("Set", "perfect", true, whole) :: SpikeFxModel.TouchView
		expect.equal(count(set, "Glint"), 2, "set perfect: 2 glints")
		expect.near(
			studs(set, glint),
			0.3,
			1e-9,
			"glints 0.3 studs (not the ribbon width / the burst's peak)"
		)
		expect.equal(set.palette, "Set", "glints in the set palette")
		expect.equal(
			view("Set", "perfect", true, predict),
			nil,
			"glints on the graded echo, not the input frame"
		)
		expect.equal(count(view("Set", "perfect", true, echo), "Glint"), 2, "the echo in time: glints")
		local rc = view("Receive", "perfect", true, predict) :: SpikeFxModel.TouchView
		expect.equal(count(rc, "Puff"), 2, "receive: the puffs on the input frame")
		expect.near(studs(rc, puff), 0.8, 1e-9, "puffs 0.8 studs")
		expect.equal(count(view("Receive", "late", true, whole), "Puff"), 0, "receive late: the ring only")
		local dv = view("Dive", nil, true, predict, 95) :: SpikeFxModel.TouchView
		expect.equal(count(dv, "Dust"), 4, "dive: 4 dust puffs (3-5)")
		expect.near(studs(dv, dust), SpikeFxModel.peak(dust), 1e-9, "dust at its own studs")
		local rally = view("Dive", nil, true, predict, 95, 1.2) :: SpikeFxModel.TouchView
		expect.near(studs(rally, dust), SpikeFxModel.peak(dust) * 1.2, 1e-9, "x the rally scale")
		local rdv, rt = view("Dive", nil, false, predict, 95)
		expect.equal(count(rdv, "Dust"), 3, "others: 3 dust puffs")
		expect.near(
			studs(rdv :: SpikeFxModel.TouchView, dust),
			SpikeFxModel.peak(dust) * rt.scale,
			1e-9,
			"remote dust x the tier's scale"
		)
		expect.near(
			rt.scale,
			rt.size / Config.Feedback.Impact.Rows.Dive.hard.Size,
			1e-9,
			"scale = size / row size"
		)
		-- far away the MinPixels floor lifts the remote size: the dust follows it
		local far = FeedbackMath.impactTier("Dive", 95, nil, false, 80) :: FeedbackMath.ImpactTier
		expect.truthy(
			far.scale > 0.6 + 1e-3,
			`far remote dive scale {far.scale} > the Remote Scale (MinPixels)`
		)
		expect.near(
			far.scale,
			far.size / Config.Feedback.Impact.Rows.Dive.hard.Size,
			1e-9,
			"far: size / row size"
		)
		local _, ot = view("Dive", nil, true, predict, 95)
		expect.near(ot.scale, 1, 1e-9, "own scale 1")
		-- others: never lingering, never glints, never puffs
		for _, kind in { "Spike", "JumpServe", "Block", "Set", "Receive" } do
			for _, speed in { 0, 60, 130, 200 } do
				local v = view(kind, if kind == "Block" then "stuff" else nil, false, predict, speed)
				expect.equal(
					count(v, "Linger") + count(v, "Glint") + count(v, "Puff"),
					0,
					`remote {kind} {speed}`
				)
			end
		end
		-- the fan: one emitter per particle of the largest row count; a Remote sub-row never counts more (R3)
		for kindName, rs in Config.Feedback.Impact.Rows :: any do
			for tierName, row in rs do
				for _, f in { "Sparks", "Glints", "Puffs", "Dust", "Linger" } do
					local r = row.Remote and row.Remote[f]
					if r ~= nil then
						expect.truthy(r <= (row[f] or 0), `{kindName}.{tierName}.Remote.{f} <= the row's`)
					end
				end
			end
		end
		expect.equal(SpikeFxModel.sparkFan(glint), 2, "glint fan 2")
		expect.equal(SpikeFxModel.sparkFan(puff), 2, "puff fan 2")
		expect.equal(SpikeFxModel.sparkFan(dust), 4, "dust fan 4")
		expect.equal(SpikeFxModel.sparkFan(linger), 3, "linger fan 3")
		-- the rigs: <= Spike.MaxAlive alive at once on the worst own touches (spike perfect, jump serve perfect, whole)
		for _, v in { sp, js } do
			local peak = 0
			for i = 0, 240 do
				peak = math.max(peak, FxMath.aliveAt(v.plan, i / 240))
			end
			-- T-270: the N13 spike perfect is over the phone budget by the human's choice (spec.md cost 94, advisory;
			-- its phone fallback: slice 6)
			local cap = if v == sp then 94 else math.min(FX.Spike.MaxAlive, 12)
			expect.truthy(peak <= cap, `alive peak {peak} <= {cap}`)
		end
		expect.truthy(FxMath.endTime(js.plan) >= hi, "the rig is held until the lingering sparks die")

		-- the view pins
		local src = fs.readFile("src/client/Controllers/SpikeFx.luau")
		expect.truthy(
			string.find(src, 'for _, layer in FxMath.layers("Touch") do', 1, true) ~= nil,
			"Init builds them"
		)
		expect.truthy(string.find(src, "ParticleFlipbookLayout.Grid2x2", 1, true) ~= nil, "Grid2x2 puffs")
		expect.truthy(
			string.find(src, "elseif shot.life ~= 1 and not (shape and shape.ownLife) then", 1, true) ~= nil,
			"ownLife skips the touch's life"
		)
	end)

	test(
		"17. T-256 part C item 3: each touch draws its own pass-5 sheet (own + remote), the fallback, the look",
		function()
			local sheets = FX.Sheets
			local rows = (Config.Feedback.Impact :: any).Rows
			local layerNames: { [string]: FxMath.Layer } = {}
			for _, kind in { "Spike", "Touch" } do
				for _, l in FxMath.layers(kind) do
					layerNames[l.Name] = l
				end
			end
			-- well-formed: every named sheet is laid out and uploaded, every row / layer exists
			for key, lay in sheets.Layout do
				expect.truthy(
					type(FX.Textures[key]) == "string"
						and string.sub(FX.Textures[key], 1, 13) == "rbxassetid://",
					`{key}: an uploaded Textures id`
				)
				expect.truthy(
					lay.Flipbook == "Grid4x4" or lay.Flipbook == "Grid2x2" or lay.Flipbook == "None",
					`{key} flipbook`
				)
				expect.truthy(lay.Mode == "OneShot" or lay.Mode == "Random", `{key} mode`)
			end
			for rowName, byTier in sheets.Touch do
				for tierName, byLayer in byTier do
					expect.truthy(
						rows[rowName] ~= nil and rows[rowName][tierName] ~= nil,
						`{rowName}.{tierName}: a row`
					)
					for layerName, key in byLayer do
						expect.truthy(
							layerNames[layerName] ~= nil,
							`{rowName}.{tierName}.{layerName}: a layer`
						)
						expect.truthy(
							sheets.Layout[key] ~= nil,
							`{rowName}.{tierName}.{layerName}: {key} laid out`
						)
					end
				end
			end
			expect.truthy(FX.Textures[sheets.Trail] ~= nil, "the trail strip is a Textures key")
			expect.equal(sheets.TrailMode, "Stretch", "trail mode (TUNE in Studio)")

			-- pass5/README.md's table through the real touchView, own and remote: the sheet per drawn layer, nothing else
			local function tier(kind: string, speed: number, grade: string?, isLocal: boolean)
				return FeedbackMath.impactTier(
						kind,
						speed,
						grade,
						isLocal,
						10,
						nil
					) :: FeedbackMath.ImpactTier
			end
			local whole = FeedbackMath.wholeLayers()
			local cases = {
				-- T-258 slice 2: own ink; A-279: the flecks on the same sheet
				{
					"Spike",
					200,
					"perfect",
					{ ImpactBurst = "SpikeStar13", Ink = "InkFlecks", InkFleck = "InkFlecks" },
				},
				{ "Spike", 200, "good", { ImpactBurst = "SpikeStar13" } },
				{ "Spike", 200, "late", { ImpactBurst = "SpikeStar13" } },
				{ "JumpServe", 200, "perfect", { ImpactBurst = "SpikeStar12" } },
				{ "JumpServe", 200, "good", { ImpactBurst = "SpikeStar12" } },
				{ "Serve", 50, nil, { ImpactBurst = "ServePop" } },
				{
					"Block",
					200,
					"stuff",
					{ ImpactBurst = "SpikeStar12", ShockRing = "BlockBand", Ink = "InkFlecks" },
				},
				{ "Block", 200, "soft", { ShockRing = "BlockBand" } },
				{ "Set", 50, "perfect", { Glint = "SetGlints" } },
				-- T-258 item 4: the receive / dig draw the painted swirl; the dive keeps the thump ring
				{ "Receive", 50, "perfect", { ShockRing = "ReceiveSwirl" } },
				{ "Receive", 50, "late", { ShockRing = "ReceiveSwirl" } },
				{ "Dig", 120, "good", { ShockRing = "ReceiveSwirl" } },
				{ "Dive", 120, nil, { ShockRing = "ThumpRing", Dust = "DiveDust" } },
				{ "Dive", 40, nil, { ShockRing = "ThumpRing", Dust = "DiveDust" } },
			}
			for _, c in cases do
				for _, isLocal in { true, false } do
					local t = tier(c[1], c[2], c[3], isLocal)
					local v = SpikeFxModel.touchView(
						"echo",
						t,
						whole,
						nil,
						1,
						if t.kind == "Spike" then 1 else nil,
						if isLocal then OWN else REMOTE
					)
					local label = `{c[1]}.{c[3] or t.tier} {if isLocal then "own" else "remote"}`
					expect.truthy(
						v ~= nil or ((c[1] == "Set" or c[1] == "Serve") and not isLocal),
						`{label}: draws (a set / the float pop: own only)`
					)
					if v then
						for _, e in v.plan do
							local name = e.layer.Name
							-- T-270: a remote viewer reads the speed tier: at 200 that is the spike perfect (Same) row
							local map = if t.same then cases[1][4] else c[4]
							local want = (map :: any)[name]
							local sh = v.shapes[name]
							expect.equal(if sh then sh.sheet else nil, want, `{label}: {name}'s sheet`)
						end
					end
				end
			end
			-- the set / receive never get a star (row 15) and the sheet never adds a layer: the spike perfect's plan is
			-- the same layers with and without the pass-5 sheets
			local sp = tier("Spike", 200, "perfect", true)
			local v1 = SpikeFxModel.touchView("echo", sp, whole, nil, 1, 1, OWN) :: SpikeFxModel.TouchView
			expect.equal(v1.shapes.Sparks, nil, "the sparks keep the recipe's shape")
			local j1 = SpikeFxModel.touchView(
				"echo",
				tier("JumpServe", 200, "perfect", true),
				whole,
				nil,
				1,
				nil,
				OWN
			)
			expect.equal(
				(j1 :: SpikeFxModel.TouchView).shapes.Linger.sheet,
				nil,
				"the lingering sparks keep their sheet"
			)

			-- the fallback: a pass-5 sheet not uploaded ("") or not laid out = the layer's own sheet
			local tex = table.clone(FX.Textures)
			expect.equal(
				FxMath.touchSheet("Spike", "perfect", "ImpactBurst", nil, tex),
				"SpikeStar13",
				"uploaded"
			)
			tex.SpikeStar13 = ""
			expect.equal(
				FxMath.touchSheet("Spike", "perfect", "ImpactBurst", nil, tex),
				nil,
				"not uploaded -> nil"
			)
			local noLayout = { Touch = sheets.Touch, Layout = {} }
			expect.equal(
				FxMath.touchSheet("Spike", "perfect", "ImpactBurst", noLayout),
				nil,
				"no layout -> nil"
			)
			expect.equal(FxMath.touchSheet("Spike", "perfect", "Sparks"), nil, "a layer not named -> nil")
			expect.equal(FxMath.touchSheet("Nope", "perfect", "ImpactBurst"), nil, "an unknown row -> nil")

			-- sheetDraw: the sheet's layout, else the layer's own key + flipbook (pooled: every emit writes all three)
			local burst = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
			local glint = layerNames.Glint
			local d = SpikeFxModel.sheetDraw(glint, { sheet = "SetGlints" })
			expect.equal(d.key, "SetGlints", "glint key")
			expect.equal(d.flipbook, "Grid2x2", "glint flipbook")
			expect.equal(d.mode, "Random", "glint mode")
			d = SpikeFxModel.sheetDraw(glint, nil)
			expect.equal(d.key, "CoreFlash", "own glint key")
			expect.equal(d.flipbook, "None", "own glint flipbook")
			expect.equal(d.mode, "OneShot", "own mode")
			d = SpikeFxModel.sheetDraw(burst, { squash = -1.5 })
			expect.equal(d.key, "ImpactNeedle", "own burst key")
			expect.equal(d.flipbook, "Grid4x4", "own burst flipbook")
			d = SpikeFxModel.sheetDraw(layerNames.Dust, { sheet = "DiveDust" })
			expect.equal(d.flipbook, "Grid4x4", "dive dust 4x4")

			-- emitLook: the painted sheet drops the band squash; the band lies along the net (Rotation 0); no sheet = as before
			local stuff =
				SpikeFxModel.touchView("echo", tier("Block", 200, "stuff", true), whole, nil, 1, nil, OWN)
			local stuffShapes = (stuff :: SpikeFxModel.TouchView).shapes
			local look = SpikeFxModel.emitLook(burst, stuffShapes.ImpactBurst, 30)
			expect.equal(look.upright, false, "the star 12 is aimed, not upright")
			expect.equal(look.squash[1][2], 0, "no squash on the painted star")
			expect.equal(look.rotation[1], FxMath.burstRotation(burst, 30)[1], "aimed rotation")
			local ring = FxMath.layer("Spike", "ShockRing") :: FxMath.Layer
			look = SpikeFxModel.emitLook(ring, stuffShapes.ShockRing, 30)
			expect.equal(look.rotation[1], 0, "band rotation min 0")
			expect.equal(look.rotation[2], 0, "band rotation max 0")
			expect.equal(stuffShapes.ShockRing.net, true, "the band stays in the net plane")
			look = SpikeFxModel.emitLook(burst, { squash = -1.5 }, 30)
			expect.equal(look.upright, true, "no sheet: the band squash, upright")
			expect.equal(look.squash[1][2], -1.5, "no sheet: squash kept")

			-- the view pins
			local src = fs.readFile("src/client/Controllers/SpikeFx.luau")
			for _, pin in
				{
					"local draw = SpikeFxModel.sheetDraw(layer, shape)",
					"e.FlipbookLayout = flipbook",
					"e.FlipbookMode = mode",
					"local trailId = FX.Textures[FX.Sheets.Trail]",
				}
			do
				expect.truthy(string.find(src, pin, 1, true) ~= nil, `SpikeFx: {pin}`)
			end
			-- every emit writes the sheet (not only makeEmitter's `e.Texture = texture(layer)`)
			expect.truthy(string.find(src, "e%.Texture = tex%s") ~= nil, "SpikeFx: e.Texture = tex per emit")
		end
	)

	test(
		"18. T-258 part C slice 1: the v2 looks (own-view star behind the ball, fanned sparks), Random cells, own-only pop",
		function()
			local rows = (Config.Feedback.Impact :: any).Rows
			local burst = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
			local sparks = FxMath.layer("Spike", "Sparks") :: FxMath.Layer
			-- touchLook: the own view's star / sparks per motion_v2 spike_perfect, others per spike_remote; the recipe untouched
			local own = FxMath.touchLook("Spike", burst, true)
			expect.equal(own.Name, "ImpactBurst", "the merged layer keeps its name (the rig finds it)")
			-- T-270 (N13, spec.md layer 3; replaces T-258's v2 star 1.9 back / ZOffset -2.5 / 2..14, others 1.0 back)
			expect.near(own.Offset, -2.7, 1e-9, "own: N13 star 2.7 AHEAD along v_out (BackOut, negative)")
			expect.near(own.ZOffset, 0.2, 1e-9, "own: ZOffset 0.2")
			expect.equal(own.Aligned, false, "own: no aligned -8 variant")
			expect.equal(own.Rotation[1], -14, "N13: v_out's screen angle -14")
			expect.equal(own.Rotation[2], 14, "... +14")
			expect.equal(own.Count, 2, "N13: two drawings")
			expect.equal(own.Radial, true, "N13: radial head-on")
			expect.near(SpikeFxModel.peak(own), 12.65, 1e-9, "grows to 12.65")
			expect.near(own.Size[1][2], 8.62, 1e-9, "from 8.62")
			local rem = FxMath.touchLook("Spike", burst, false)
			for _, f in { "Offset", "ZOffset", "Count", "LightEmission", "Lifetime" } do
				expect.equal((rem :: any)[f], (own :: any)[f], `T-270: others = own ({f})`)
			end
			expect.equal(rem.Rotation[1], own.Rotation[1], "others keep the aim")
			expect.near(burst.Offset, 0.3, 1e-9, "the recipe layer untouched (FxMath.spec row 1)")
			expect.equal(
				FxMath.touchLook("Serve", burst, true),
				burst,
				"no look for the row table = the layer itself"
			)
			expect.equal(FxMath.touchLook("Spike", burst, true), own, "cached per (rows, name, own)")
			local custom = { Look = { Spike = { ImpactBurst = { Offset = 7 } } } }
			expect.near(
				FxMath.touchLook("Spike", burst, true, custom).Offset,
				7,
				1e-9,
				"a passed table is read, not the cache"
			)
			local sp = FxMath.touchLook("Spike", sparks, true)
			expect.truthy(
				sp.SpreadDeg ~= nil and sp.SpreadDeg[1] == 18 and sp.SpreadDeg[2] == 40,
				"sparks fan 18-40 off the line"
			)
			expect.equal(sp.LightEmission, 0, "sparks LightEmission 0")
			expect.near(sp.Offset, 1.9, 1e-9, "the sparks start 1.9 back (N13's sparks: slice 3)")
			expect.equal(
				FxMath.touchLook("Spike", sparks, false).Offset,
				sp.Offset,
				"T-270: others = own (sparks)"
			)
			local lo, hi = FxMath.lifetimeRange(sp)
			expect.truthy(lo < hi and hi <= 0.22 + 1e-9, "sparks 0.12-0.22 s")

			-- through the real touchView: the plan carries the looks per viewer; the aligned own view keeps ZOffset -2.5
			local function tierOf(kind: string, speed: number, grade: string?, isLocal: boolean)
				return FeedbackMath.impactTier(
						kind,
						speed,
						grade,
						isLocal,
						10,
						nil
					) :: FeedbackMath.ImpactTier
			end
			local whole = FeedbackMath.wholeLayers()
			local function layerIn(v: SpikeFxModel.TouchView?, name: string): FxMath.Layer?
				for _, e in (if v then v.plan else {}) :: { FxMath.Emit } do
					if e.layer.Name == name then
						return e.layer
					end
				end
				return nil
			end
			for _, g in { "perfect", "good", "late" } do
				local v = SpikeFxModel.touchView("echo", tierOf("Spike", 200, g, true), whole, nil, 1, 1, OWN)
				local b = layerIn(v, "ImpactBurst") :: FxMath.Layer
				expect.near(b.Offset, -2.7, 1e-9, `own spike {g}: the star 2.7 ahead (T-270)`)
				local p = SpikeFxModel.props(b, { own = true, dist = 10, aligned = true, mul = 1 })
				expect.near(p.zOffset, 0.2, 1e-9, `own spike {g}: aligned camera -> ZOffset 0.2 (T-270)`)
				-- T-270: N13 draws the white-hot core over star 13 on the perfect (the White row) only
				expect.equal(
					layerIn(v, "ImpactCore") ~= nil,
					g == "perfect",
					`own spike {g}: core on perfect only`
				)
			end
			local core = layerIn(
				SpikeFxModel.touchView("echo", tierOf("Spike", 200, "perfect", true), whole, nil, 1, 1, OWN),
				"ImpactCore"
			) :: FxMath.Layer
			expect.near(SpikeFxModel.peak(core), 2.76, 1e-9, "N13 core 2.76 studs")
			expect.near(FxMath.lifetime(core), 0.05, 1e-9, "N13 core 0.05 s (f0-f3)")
			local cp = SpikeFxModel.props(core, { own = true, dist = 10, aligned = true, mul = 1 })
			expect.near(cp.zOffset, 0.3, 1e-9, "N13 core ZOffset 0.3 for the aligned own camera too")
			expect.equal(core.LightEmission, 1, "N13 core additive")
			local rv =
				SpikeFxModel.touchView("remote", tierOf("Spike", 200, nil, false), whole, nil, 1, 1, REMOTE)
			expect.near(
				(layerIn(rv, "ImpactBurst") :: FxMath.Layer).Offset,
				-2.7,
				1e-9,
				"remote: the star 2.7 ahead too (T-270 Same)"
			)
			expect.truthy(layerIn(rv, "ImpactCore") ~= nil, "remote: the N13 core (T-270 Same)")
			local fv = SpikeFxModel.touchView("echo", tierOf("Serve", 50, nil, true), whole, nil, 1, nil, OWN)
			expect.near(
				(layerIn(fv, "ImpactBurst") :: FxMath.Layer).Offset,
				burst.Offset,
				1e-9,
				"the float pop keeps the recipe placement"
			)
			expect.equal(
				SpikeFxModel.touchView("remote", tierOf("Serve", 50, nil, false), whole, nil, 1, nil, REMOTE),
				nil,
				"item 6: the float pop is own view only"
			)

			-- geometry (T-270 N13, replaces T-258's "the ball in front of the star"; the interview: ball "dont_care"):
			-- the star sits 2.7 studs ahead of the contact ON the ball's out line, so it blooms along the hit
			local contact = Vector3.new(0, 9.5, 0)
			local vOut = Vector3.new(0.866, -0.5, 0).Unit
			local star = FxMath.anchorPos(own, contact, vOut, 0)
			expect.near(
				(star - (contact + vOut * 2.7)).Magnitude,
				0,
				1e-6,
				"anchorPos: 2.7 ahead along v_out"
			)
			local rot = FxMath.burstRotation(own, 30, 1)
			expect.near(rot[1], FX.RotationSense * 30 - 14, 1e-9, "aimed: v_out's screen angle - 14")
			expect.near(rot[2], FX.RotationSense * 30 + 14, 1e-9, "... + 14")
			local radial = FxMath.burstRotation(own, 30, 0.2)
			expect.truthy(radial[1] == 0 and radial[2] == 360, "head-on (across 0.2 < 0.35): radial 0..360")

			-- item 1: a Random sheet = one static random cell; OneShot sheets / own sheets play through
			local glint = FxMath.layer("Touch", "Glint") :: FxMath.Layer
			expect.equal(
				SpikeFxModel.sheetDraw(glint, { sheet = "SetGlints" }).random,
				true,
				"glints: Random cells"
			)
			expect.equal(
				SpikeFxModel.sheetDraw(burst, { sheet = "SpikeStar13" }).random,
				false,
				"the star plays OneShot"
			)
			expect.equal(SpikeFxModel.sheetDraw(burst, nil).random, false, "own sheet: OneShot")
			local ring = FxMath.layer("Spike", "ShockRing") :: FxMath.Layer
			local band = SpikeFxModel.sheetDraw(ring, { sheet = "BlockBand" })
			expect.equal(band.mode, "OneShot", "item 6: the v2 band plays OneShot (laid out in play order)")
			expect.equal(band.random, false, "the band is not Random")
			expect.equal(FX.Sheets.Layout.SpikeStar13.OwnCore, false, "T-270 N13: the core quad over star 13")
			expect.equal(FX.Sheets.Layout.SpikeStar12.OwnCore, true, "star 12 carries its core")

			-- item 6: the dive dust 0.3 s, upright; the trail alpha-blended
			local dv = SpikeFxModel.touchView("echo", tierOf("Dive", 120, nil, true), whole, nil, 1, nil, OWN)
			local dust = layerIn(dv, "Dust") :: FxMath.Layer
			expect.near(FxMath.lifetime(dust), 0.3, 1e-9, "dive dust 0.3 s")
			expect.equal(dust.Orientation, "FacingCameraWorldUp", "dive dust FacingCameraWorldUp")
			expect.equal(FX.Trail.LightEmission, 0, "trail LightEmission 0")
			expect.equal(rows.Spike.perfect.Ring, nil, "spike perfect: no ring (v2)")
			expect.equal(rows.Spike.perfect.Floor, nil, "spike perfect: no floor ring (v2)")

			-- the v2 ids: every pass-5 key is an uploaded id (A d0424d2); T-258 slice 2: the band / glints / ink / trail
			-- re-paints (A 9dc8ed7) replace their v2 ids (row 19 pins those)
			local V2 = {
				SpikeStar13 = "117998474222616",
				SpikeStar12 = "94185412313594",
				ThumpRing = "121410017822738",
				DiveDust = "137247563748247",
				ServePop = "98194073424408",
			}
			for key, id in V2 do
				expect.equal(FX.Textures[key], `rbxassetid://{id}`, `{key}: the v2 id`)
			end

			-- the view pins: the touch's look reaches place / every emit (pooled rigs)
			local src = fs.readFile("src/client/Controllers/SpikeFx.luau")
			for _, pin in
				{
					"place(em, shot, fan, shape, layer)",
					"local pos = FxMath.anchorPos(layer, shot.pos, shot.vOut, floorY)",
					"e.FlipbookStartRandom = draw.random",
					"e.FlipbookFramerate = if draw.random then STATIC_CELL else ONE_FPS",
					"e.Speed = NumberRange.new(speed[1], speed[2])",
					"e.Drag = layer.Drag or 0",
					"e.LightEmission = layer.LightEmission",
				}
			do
				expect.truthy(string.find(src, pin, 1, true) ~= nil, `SpikeFx: {pin}`)
			end
		end
	)
	test(
		"19. T-258 part C slice 2: the re-paint ids, the receive swirl (no spin), the ink (own perfect / public stuff), the sheet budget, the soft block x1.0",
		function()
			local rows = (Config.Feedback.Impact :: any).Rows
			local function tierOf(
				kind: string,
				speed: number,
				grade: string?,
				isLocal: boolean,
				dist: number?
			)
				return FeedbackMath.impactTier(
						kind,
						speed,
						grade,
						isLocal,
						dist or 10,
						nil
					) :: FeedbackMath.ImpactTier
			end
			local whole = FeedbackMath.wholeLayers()
			local function layerIn(v: SpikeFxModel.TouchView?, name: string): FxMath.Emit?
				for _, e in (if v then v.plan else {}) :: { FxMath.Emit } do
					if e.layer.Name == name then
						return e
					end
				end
				return nil
			end

			-- the 5 re-paints (A 9dc8ed7) in place of the same-stem v2 ids; ReceiveSwirl new
			local IDS = {
				ReceiveSwirl = "111344159668345",
				InkFlecks = "115084560047562",
				BallTrail = "133813451287636",
				BlockBand = "91268942405481",
				SetGlints = "96612830487160",
			}
			for key, id in IDS do
				expect.equal(FX.Textures[key], `rbxassetid://{id}`, `{key}: the re-paint id`)
			end
			expect.equal(FX.Sheets.Trail, "BallTrail", "the trail draws the v3 strip")

			-- item 4: the receive (and the dig) draw the painted 16-frame swirl, OneShot, flat across v_out
			local ring = FxMath.layer("Spike", "ShockRing") :: FxMath.Layer
			for _, c in { { "perfect", 2.4 }, { "good", 2.1 }, { "late", 1.8 } } do
				local t = tierOf("Receive", 60, c[1], true)
				local v = SpikeFxModel.touchView("echo", t, whole, nil, 1, nil, OWN) :: SpikeFxModel.TouchView
				local e = layerIn(v, "ShockRing") :: FxMath.Emit
				local l = e.layer
				local label = `own receive {c[1]}`
				expect.equal(v.shapes.ShockRing.sheet, "ReceiveSwirl", `{label}: the swirl sheet`)
				local draw = SpikeFxModel.sheetDraw(l, v.shapes.ShockRing)
				expect.equal(draw.flipbook, "Grid4x4", `{label}: Grid4x4`)
				expect.equal(draw.mode, "OneShot", `{label}: OneShot (the arcs spiral inside the flipbook)`)
				expect.equal(draw.random, false, `{label}: plays through`)
				expect.equal(
					l.Orientation,
					"VelocityPerpendicular",
					`{label}: flat across v_out (the platform plane)`
				)
				-- no spin: one fixed Rotation for every viewing angle (the recipe ring's random 0..360 replaced)
				for _, angle in { -170, -30, 0, 45, 120 } do
					local look = SpikeFxModel.emitLook(l, v.shapes.ShockRing, angle)
					expect.equal(
						look.rotation[1],
						look.rotation[2],
						`{label} @ {angle}: one Rotation, no range`
					)
					expect.equal(look.rotation[1], 90, `{label} @ {angle}: the heavy side's 90`)
				end
				expect.near(SpikeFxModel.peak(l) * v.mul, c[2], 1e-9, `{label}: peak {c[2]} studs`)
				expect.near(l.Size[1][2] * v.mul, 1.6 * c[2] / 2.4, 1e-9, `{label}: from 1.6 x the grade`)
				expect.near(FxMath.lifetime(l) * v.life, 0.24, 1e-9, `{label}: 0.24 s`)
				expect.near(l.Offset, 0.2, 1e-9, `{label}: 0.2 back`)
				expect.near(l.ZOffset, -0.5, 1e-9, `{label}: ZOffset -0.5`)
				expect.equal(l.Aligned, false, `{label}: no aligned -8`)
				expect.truthy((l.Speed :: any)[1] == 5 and (l.Speed :: any)[2] == 5, `{label}: drifts at 5`)
				expect.equal(l.Drag, 8, `{label}: Drag 8`)
				expect.equal(l.LightEmission, 0, `{label}: alpha-blended`)
				-- receive orange, never white: the look's colours survive the palette swap unchanged
				local cols = FeedbackMath.impactColors(l.Color :: any, "Receive", false)
				for i, k in cols do
					expect.truthy(
						not (k[2] == 255 and k[3] == 255 and k[4] == 255),
						`{label} key {i}: not white`
					)
					expect.truthy(k[2] > k[4] + 60, `{label} key {i}: orange (r >> b)`)
				end
			end
			-- others: x0.6, 0.22 s, the same swirl, no spin
			local rv = SpikeFxModel.touchView(
				"remote",
				tierOf("Receive", 95, nil, false),
				whole,
				nil,
				1,
				nil,
				REMOTE
			)
			local re = (layerIn(rv, "ShockRing") :: FxMath.Emit).layer
			local rview = rv :: SpikeFxModel.TouchView
			expect.near(SpikeFxModel.peak(re) * rview.mul, 2.4 * 0.6, 1e-9, "remote receive: 1.44 studs")
			expect.near(FxMath.lifetime(re) * rview.life, 0.22, 1e-9, "remote receive: 0.22 s")
			expect.equal(rview.shapes.ShockRing.sheet, "ReceiveSwirl", "remote receive: the swirl")
			expect.equal(
				SpikeFxModel.emitLook(re, rview.shapes.ShockRing, 30).rotation[1],
				90,
				"remote: no spin"
			)
			-- the dive keeps the thump ring and the recipe's ring (no receive look leaks onto it)
			local dv = SpikeFxModel.touchView("echo", tierOf("Dive", 120, nil, true), whole, nil, 1, nil, OWN)
			local dring = (layerIn(dv, "ShockRing") :: FxMath.Emit).layer
			expect.equal(dring, ring, "dive: the recipe's ring")
			expect.equal(
				(dv :: SpikeFxModel.TouchView).shapes.ShockRing.sheet,
				"ThumpRing",
				"dive: the thump ring"
			)
			-- the palette cache is per layer table, so the dive's ring and the receive's look never share a ColorSequence
			local src = fs.readFile("src/client/Controllers/SpikeFx.luau")
			expect.truthy(
				string.find(src, "local byLayer = paletteCache[layer]", 1, true) ~= nil,
				"SpikeFx: paletteSeq cached per layer table"
			)

			-- item 3: the ink on the spike perfect only, never on good / late. T-270 N13: 16 tongues (was 3) and every
			-- viewer the same (was own only, R5: the human's "others = same" replaces it)
			local ink = FxMath.layer("Touch", "Ink") :: FxMath.Layer
			expect.equal(
				SpikeFxModel.sparkFan(ink),
				7,
				"the rig fans 7 ink emitters (the largest Ink row: A-279's 7 tongues)"
			)
			local fleck = FxMath.layer("Touch", "InkFleck") :: FxMath.Layer
			expect.equal(SpikeFxModel.sparkFan(fleck), 9, "the rig fans 9 fleck emitters (A-279)")
			for _, g in { "perfect", "good", "late" } do
				local v = SpikeFxModel.touchView("echo", tierOf("Spike", 200, g, true), whole, nil, 1, 1, OWN)
				local e = layerIn(v, "Ink")
				expect.equal(if e then e.count else 0, if g == "perfect" then 7 else 0, `own spike {g}: ink`)
				local f = layerIn(v, "InkFleck")
				expect.equal(
					if f then f.count else 0,
					if g == "perfect" then 9 else 0,
					`own spike {g}: flecks`
				)
			end
			for _, speed in { 0, 120, 160, 200 } do
				local v = SpikeFxModel.touchView(
					"remote",
					tierOf("Spike", speed, nil, false),
					whole,
					nil,
					1,
					1,
					REMOTE
				)
				local e = layerIn(v, "Ink")
				local top = speed >= (Config.Feedback.Impact.Speed :: any).Spike.Top
				expect.equal(
					if e then e.count else 0,
					if top then 7 else 0,
					`remote spike @ {speed}: ink on perfect`
				)
				local f = layerIn(v, "InkFleck")
				expect.equal(
					if f then f.count else 0,
					if top then 9 else 0,
					`remote spike @ {speed}: flecks on perfect (A-279: remote = own)`
				)
			end
			local predict = FeedbackMath.confirmLayers("predict")
			expect.equal(
				layerIn(
					SpikeFxModel.touchView(
						"predict",
						tierOf("Spike", 200, "perfect", true),
						predict,
						nil,
						1,
						1,
						OWN
					),
					"Ink"
				),
				nil,
				"the ink waits for the graded echo (it tells the grade)"
			)
			expect.equal(
				layerIn(
					SpikeFxModel.touchView(
						"predict",
						tierOf("Spike", 200, "perfect", true),
						predict,
						nil,
						1,
						1,
						OWN
					),
					"InkFleck"
				),
				nil,
				"the flecks wait for the graded echo too"
			)
			local sv =
				SpikeFxModel.touchView("echo", tierOf("Spike", 200, "perfect", true), whole, nil, 1, 1, OWN)
			local si = layerIn(sv, "Ink") :: FxMath.Emit
			local sview = sv :: SpikeFxModel.TouchView
			expect.equal(sview.shapes.Ink.sheet, "InkFlecks", "spike ink: the ink v3")
			expect.equal(
				SpikeFxModel.sheetDraw(si.layer, sview.shapes.Ink).random,
				true,
				"one static splat each"
			)
			-- T-270 N13 (spec.md layer 13): on the contact, thrown BACK against the ball in a 0..60 deg cone at 9-16
			-- studs/s, 4.02 -> 6.9 -> 2.88 studs, 0.26-0.36 s (A-281: N13.luau's tongues), dark #1F0B18 (no palette role: kept), ZOffset -0.8,
			-- turned to -v_out's screen angle +-60, spinning +-90 deg/s, radial head-on
			local il = si.layer
			expect.near(il.Offset, 0, 1e-9, "spike ink: on the contact")
			expect.equal(il.Back, true, "spike ink: thrown back")
			local vo = Vector3.new(0.866, -0.5, 0).Unit
			expect.near((FxMath.emitDir(il, vo, false) + vo).Magnitude, 0, 1e-9, "emitDir = -v_out")
			expect.truthy(
				il.SpreadDeg ~= nil and il.SpreadDeg[1] == 0 and il.SpreadDeg[2] == 60,
				"0..60 deg cone"
			)
			expect.truthy(il.Speed ~= nil and il.Speed[1] == 9 and il.Speed[2] == 16, "9-16 studs/s")
			expect.near(il.ZOffset, -0.8, 1e-9, "spike ink: ZOffset -0.8")
			expect.near(SpikeFxModel.peak(il) * sview.shapes.Ink.mul, 6.9, 1e-9, "spike ink: 6.9 studs peak")
			local ilo, ihi = FxMath.lifetimeRange(il)
			expect.truthy(
				math.abs(ilo - 0.26) < 1e-9 and math.abs(ihi - 0.36) < 1e-9,
				"ink 0.26-0.36 s (A-281)"
			)
			local iacc = SpikeFxModel.props(il, { own = true, aligned = false }).acceleration
			expect.truthy(iacc[1] == 0 and iacc[2] == 0 and iacc[3] == 0, "the tongues: no acceleration")
			local irot = FxMath.burstRotation(il, 30, 1)
			expect.near(irot[1], FX.RotationSense * (30 + 180) - 60, 1e-9, "ink turned to -v_out - 60")
			expect.near(irot[2], FX.RotationSense * (30 + 180) + 60, 1e-9, "... + 60")
			local ir0 = FxMath.burstRotation(il, 30, 0.1)
			expect.truthy(ir0[1] == 0 and ir0[2] == 360, "ink radial head-on")
			expect.truthy(
				il.RotSpeed ~= nil and il.RotSpeed[1] == -90 and il.RotSpeed[2] == 90,
				"ink spins +-90"
			)
			local spikeInk = FeedbackMath.impactColors(il.Color :: any, "Spike", true)
			expect.truthy(
				spikeInk[1][2] == 31 and spikeInk[1][3] == 11 and spikeInk[1][4] == 24,
				"spike ink #1F0B18 (kept by the palette)"
			)
			-- A-281 (N13.luau section 7's `flecks`, exactly; A-279's third-size guess replaced): 9 on the same InkFlecks
			-- sheet, thrown back along -v_out in a 0..100 cone at 16.1-29.9 studs/s, Drag 4, falling (0, -16, 0),
			-- 2.07 -> 0.69 studs, transparency 0.05 / 0.2 @0.7 / 1, a random world spin 0..360 (no RotSpeed, no v_out
			-- frame, no head-on radial), ZOffset -0.4, 0.24-0.4 s
			local sf = layerIn(sv, "InkFleck") :: FxMath.Emit
			expect.equal(sf.count, 9, "spike perfect: 9 flecks")
			expect.equal(sview.shapes.InkFleck.sheet, "InkFlecks", "the flecks: the same ink sheet")
			local fl = sf.layer
			expect.near(
				SpikeFxModel.peak(fl) * sview.shapes.InkFleck.mul,
				2.07,
				1e-9,
				"spike flecks: 2.07 studs peak"
			)
			local fp = SpikeFxModel.props(fl, { own = true, aligned = false })
			expect.equal(#fp.size, 2, "flecks: two size keys (no bloom key)")
			expect.truthy(
				fp.size[1][1] == 0
					and math.abs(fp.size[1][2] - 2.07) < 1e-9
					and fp.size[2][1] == 1
					and math.abs(fp.size[2][2] - 0.69) < 1e-9,
				"flecks: 2.07 -> 0.69 studs (1.8 / 0.6 x 1.15)"
			)
			local ft = fp.transparency
			expect.truthy(
				#ft == 3
					and ft[1][1] == 0
					and math.abs(ft[1][2] - 0.05) < 1e-9
					and math.abs(ft[2][1] - 0.7) < 1e-9
					and math.abs(ft[2][2] - 0.2) < 1e-9
					and ft[3][1] == 1
					and ft[3][2] == 1,
				"flecks: transparency 0.05 / 0.2 @ 0.7 / 1"
			)
			expect.near(fp.zOffset, -0.4, 1e-9, "flecks: ZOffset -0.4")
			expect.truthy(
				fl.Speed ~= nil
					and math.abs(fl.Speed[1] - 16.1) < 1e-9
					and math.abs(fl.Speed[2] - 29.9) < 1e-9,
				"flecks: 16.1-29.9 studs/s (14-26 x 1.15)"
			)
			expect.truthy(
				fl.SpreadDeg ~= nil and fl.SpreadDeg[1] == 0 and fl.SpreadDeg[2] == 100,
				"flecks: 0..100 deg cone"
			)
			expect.equal(fl.Drag, 4, "flecks: Drag 4")
			local fa = fp.acceleration
			expect.truthy(fa[1] == 0 and fa[2] == -16 and fa[3] == 0, "flecks: Acceleration (0, -16, 0)")
			expect.equal(fl.Back, true, "spike flecks: thrown back")
			expect.near((FxMath.emitDir(fl, vo, false) + vo).Magnitude, 0, 1e-9, "flecks: emitDir = -v_out")
			expect.truthy(
				fl.RotSpeed == nil or (fl.RotSpeed[1] == 0 and fl.RotSpeed[2] == 0),
				"flecks: no spin (RotSpeed 0)"
			)
			for _, across in { 1, 0.1 } do
				local fr = FxMath.burstRotation(fl, 30, across)
				expect.truthy(
					fr[1] == 0 and fr[2] == 360,
					`flecks: a world 0..360 at across {across}, never aimed`
				)
			end
			local flo, fhi = FxMath.lifetimeRange(fl)
			expect.truthy(math.abs(flo - 0.24) < 1e-9 and math.abs(fhi - 0.4) < 1e-9, "flecks 0.24-0.4 s")
			-- pool reuse (A-281): the same pooled emitter draws an InkFleck, then an Ink: the Ink's props reset the fall
			local reuse = {}
			for _, l in { fl, il, fl } do
				local a = SpikeFxModel.props(l, { own = true, aligned = false }).acceleration
				table.insert(reuse, `{a[1]},{a[2]},{a[3]}`)
			end
			expect.equal(
				table.concat(reuse, " "),
				"0,-16,0 0,0,0 0,-16,0",
				"pool: fleck, ink, fleck accelerations"
			)
			expect.truthy(
				string.find(
					fs.readFile("src/client/Controllers/SpikeFx.luau"),
					"e.Acceleration = Vector3.new(p.acceleration[1], p.acceleration[2], p.acceleration[3])",
					1,
					true
				) ~= nil,
				"SpikeFx.apply writes the acceleration on every emit"
			)
			local spikeFleck = FeedbackMath.impactColors(fl.Color :: any, "Spike", true)
			expect.truthy(
				spikeFleck[1][2] == 31 and spikeFleck[1][3] == 11 and spikeFleck[1][4] == 24,
				"spike flecks #1F0B18"
			)
			-- every other row: no flecks (the field lives on the spike perfect only; the stuff keeps its 2 ink)
			for rowsName, byTier in rows do
				for tierName, row in byTier do
					local want = if rowsName == "Spike" and tierName == "perfect" then 9 else nil
					expect.equal(row.InkFleck, want, `Rows.{rowsName}.{tierName}.InkFleck`)
					expect.equal(
						row.Remote and row.Remote.InkFleck,
						nil,
						`Rows.{rowsName}.{tierName}: no Remote InkFleck`
					)
				end
			end
			-- particles per spike perfect: 2 stars + 1 core + 7 tongues + 9 flecks + 4 sparks = 23 (A-279)
			local sn = 0
			for _, e in sview.plan do
				sn += e.count
			end
			expect.equal(sn, 23, "spike perfect: 23 particles")
			-- the stuff's ink is public: own 2, others 2 at the Remote Scale, block blue
			for _, isLocal in { true, false } do
				local v = SpikeFxModel.touchView(
					if isLocal then "echo" else "remote",
					tierOf("Block", 150, "stuff", isLocal),
					whole,
					nil,
					1,
					nil,
					if isLocal then OWN else REMOTE
				) :: SpikeFxModel.TouchView
				local e = layerIn(v, "Ink") :: FxMath.Emit
				local label = `stuff {if isLocal then "own" else "remote"}`
				expect.equal(e.count, 2, `{label}: 2 flecks`)
				expect.near(e.layer.Offset, 0.6, 1e-9, `{label}: 0.6 back`)
				expect.near(
					SpikeFxModel.peak(e.layer) * v.shapes.Ink.mul,
					1.3 * (if isLocal then 1 else rows.Block.stuff.Remote.Scale),
					1e-9,
					`{label}: 1.3 studs x the Remote Scale`
				)
				local c = FeedbackMath.impactColors(e.layer.Color :: any, "Block", false)
				expect.truthy(c[1][2] == 30 and c[1][3] == 107 and c[1][4] == 255, `{label}: #1E6BFF`)
			end

			-- item 7: the sheet budget (pass5/README "Budget"): at a low quality the stuff drops its ink (3 sheets -> 2)
			expect.equal(
				SpikeFxModel.sheetBudget(FX.SheetBudget.Quality),
				FX.SheetBudget.Max,
				"at Quality: capped"
			)
			expect.equal(SpikeFxModel.sheetBudget(1), FX.SheetBudget.Max, "quality 1: capped")
			expect.equal(SpikeFxModel.sheetBudget(FX.SheetBudget.Quality + 1), nil, "above Quality: no cap")
			expect.equal(SpikeFxModel.sheetBudget(0 / 0), nil, "NaN: no cap")
			local function at(q: number, kind: string, grade: string): SpikeFxModel.TouchView
				local viewer: FxMath.Viewer = { own = true, impact = true, flash = true, quality = q }
				return SpikeFxModel.touchView(
					"echo",
					tierOf(kind, 150, grade, true),
					whole,
					nil,
					1,
					1,
					viewer
				) :: SpikeFxModel.TouchView
			end
			local full = at(10, "Block", "stuff")
			expect.equal(
				SpikeFxModel.sheetCount(full.plan, full.shapes),
				3,
				"stuff: star 12 + band + ink = 3 sheets"
			)
			local q = FX.SheetBudget.Quality
			local capped = at(q, "Block", "stuff")
			expect.equal(layerIn(capped, "Ink"), nil, `quality {q}: the stuff drops its ink`)
			expect.equal(SpikeFxModel.sheetCount(capped.plan, capped.shapes), 2, `quality {q}: 2 sheets`)
			for _, name in { "ImpactBurst", "ShockRing", "Sparks", "Linger" } do
				expect.truthy(layerIn(capped, name) ~= nil, `quality {q}: the stuff keeps {name}`)
			end
			local sp = at(q, "Spike", "perfect")
			expect.equal(SpikeFxModel.sheetCount(sp.plan, sp.shapes), 2, "spike perfect: star + ink = 2")
			expect.truthy(
				layerIn(sp, "Ink") ~= nil and layerIn(sp, "InkFleck") ~= nil,
				`quality {q}: the spike perfect keeps its ink + flecks (2 sheets: they share InkFlecks)`
			)
			-- A-279: "drop the ink first" drops both ink layers (the stuff never draws flecks; pinned on the source)
			local model = fs.readFile("src/shared/SpikeFxModel.luau"):gsub("\r", "")
			expect.truthy(
				string.find(model, "local INK = { Ink = true, InkFleck = true }", 1, true) ~= nil
					and string.find(model, "if not INK[e.layer.Name] then", 1, true) ~= nil,
				"the sheet budget drops the tongues and the flecks"
			)
			expect.truthy(
				layerIn(at(q + 1, "Block", "stuff"), "Ink") ~= nil,
				`quality {q + 1}: the stuff keeps its ink`
			)
			local low = at(FX.LowQuality, "Spike", "perfect")
			expect.equal(layerIn(low, "Ink"), nil, "LowQuality: the ink is not a LowQuality layer")
			-- the particle budget: the stuff's own touch (star 1 + band 1 + 4 sparks + 3 lingering + 2 ink) <= 12
			local n = 0
			for _, e in full.plan do
				n += e.count
			end
			expect.truthy(n <= 12, `stuff own: {n} particles <= 12`)

			-- item 6 / A-261: the soft block's others see it at the toucher's size (R3: equal is <=)
			expect.equal(rows.Block.soft.Remote.Scale, 1.0, "soft block Remote.Scale 1.0")
			local softOwn = tierOf("Block", 0, "soft", true)
			for _, d in { 5, 30, 80 } do
				local softRem = tierOf("Block", 0, "soft", false, d)
				expect.near(softRem.size, softOwn.size, 1e-9, `soft block @ {d} studs: remote size = own`)
			end
		end
	)
	test("20. T-258 part C slice 3 (item 5): the jump take-off swirl, once per take-off", function()
		local TK = FX.Takeoff
		local ring = FxMath.layer("Spike", TK.Layer) :: FxMath.Layer
		expect.truthy(ring ~= nil, "Takeoff.Layer is a recipe layer")
		expect.equal(ring.Along, "Up", "the take-off ring lies flat on the floor (Along Up)")
		expect.equal(ring.Orientation, "VelocityPerpendicular", "flat: VelocityPerpendicular")
		expect.truthy(TK.Pool >= 1, "its own pool")
		expect.equal(type(TK.Sheet), "string", "Takeoff.Sheet a string")
		expect.truthy(FxMath.sheetLayout(TK.Sheet) ~= nil, "Takeoff.Sheet is laid out")
		expect.truthy(
			type(FX.Textures[TK.Sheet]) == "string" and FX.Textures[TK.Sheet] ~= "",
			"Takeoff.Sheet uploaded"
		)
		local own = SpikeFxModel.takeoffView(OWN) :: SpikeFxModel.TouchView
		local rem = SpikeFxModel.takeoffView(REMOTE) :: SpikeFxModel.TouchView
		expect.truthy(own ~= nil and rem ~= nil, "own and remote both draw it")
		for _, pair in { { "own", own, 1.0, 1.6 }, { "remote", rem, 0.6, 0.96 } } do
			local who, v, s0, s1 =
				pair[1] :: string, pair[2] :: SpikeFxModel.TouchView, pair[3] :: number, pair[4] :: number
			expect.equal(#v.plan, 1, `{who}: one emit`)
			local e = v.plan[1]
			expect.equal(e.layer.Name, TK.Layer, `{who}: the floor ring`)
			expect.equal(e.at, 0, `{who}: on the take-off frame`)
			expect.equal(e.count, 1, `{who}: one ring`)
			local shape = v.shapes[e.layer.Name]
			expect.equal(shape.sheet, "ThumpRing", `{who}: the v2 ring sheet`)
			local draw = SpikeFxModel.sheetDraw(e.layer, shape)
			expect.equal(draw.flipbook, "Grid2x2", `{who}: Grid2x2`)
			expect.equal(draw.mode, "OneShot", `{who}: OneShot`)
			expect.equal(draw.random, false, `{who}: not a static cell`)
			expect.equal(shape.ownLife, true, `{who}: its own lifetime`)
			local spin = e.layer.RotSpeed :: { number }
			expect.truthy(spin ~= nil and spin[1] == 90 and spin[2] == 150, `{who}: RotSpeed 90-150`)
			expect.equal(
				FxMath.burstRotation(e.layer, 37)[2] - FxMath.burstRotation(e.layer, 37)[1],
				360,
				`{who}: any start angle`
			)
			-- absolute studs at every distance (no Comp / Scaled), whatever BurstScale says
			for _, dist in { 0, 12, 60 } do
				local p = SpikeFxModel.props(
					e.layer,
					{ own = v.plan == own.plan, dist = dist, aligned = false, mul = shape.mul }
				)
				expect.near(p.size[1][2], s0, 1e-9, `{who} @ {dist}: start {s0} studs`)
				expect.near(p.size[#p.size][2], s1, 1e-9, `{who} @ {dist}: peak {s1} studs`)
				expect.near(p.lifetime, 0.25, 1e-9, `{who}: 0.25 s`)
			end
			-- the neutral dust tint survives the palette pass (never a spike colour, never white)
			local c = FeedbackMath.impactColors(e.layer.Color, v.palette, v.white)
			expect.equal(c[1][2], 214, `{who}: dust tint kept (r)`)
			expect.equal(c[#c][4], 132, `{who}: dust tint kept (b)`)
			for _, k in c do
				expect.truthy(not (k[2] == 255 and k[3] == 255 and k[4] == 255), `{who}: never white`)
			end
			expect.equal(v.mul, 1, `{who}: mul 1`)
		end
		-- the lifetime ignores Spike.Life (not a Fades layer here)
		local saved = Tune.get("Anim.Fx.Spike.Life")
		Tune.set("Anim.Fx.Spike.Life", saved * 2)
		expect.near(FxMath.lifetime(own.plan[1].layer), 0.25, 1e-9, "0.25 s at any Spike.Life")
		Tune.reset("Anim.Fx.Spike.Life")
		-- gates
		expect.equal(
			SpikeFxModel.takeoffView({ own = true, impact = false, flash = true, quality = 10 }),
			nil,
			"ImpactEffects off: nothing"
		)
		expect.equal(
			SpikeFxModel.takeoffView({ own = true, impact = true, flash = true, quality = FX.LowQuality }),
			nil,
			"LowQuality: not a LowQuality layer"
		)
		-- R-238 item 2: only the ink and the take-off swirl spin: the recipe's other layers and every other touch look
		-- have no RotSpeed (the receive keeps one Rotation); the ink spins -90..90 (motion_v2 "ink", N13 too)
		for _, kind in { "Spike", "Touch" } do
			for _, l in FxMath.layers(kind) do
				if l.Name == "Ink" or l.Name == "InkFleck" then -- A-279: the flecks spin like the tongues
					local r = l.RotSpeed :: { number }
					expect.truthy(
						r ~= nil and r[1] == -90 and r[2] == 90,
						`Touch.{l.Name}: RotSpeed -90..90 (R-238)`
					)
				else
					expect.equal(l.RotSpeed, nil, `{kind}.{l.Name}: no RotSpeed`)
				end
			end
		end
		for rows, byLayer in FX.Sheets.Look do
			for name, look in byLayer do
				if rows ~= "Takeoff" and name ~= "Ink" and name ~= "InkFleck" then
					expect.equal(look.RotSpeed, nil, `Look.{rows}.{name}: no RotSpeed`)
				end
			end
		end
		-- the stuff's ink inherits the recipe's spin (its look sets none)
		local stuffInk = FxMath.touchLook("Block", FxMath.layer("Touch", "Ink") :: FxMath.Layer, true)
		expect.truthy(stuffInk.RotSpeed ~= nil and stuffInk.RotSpeed[2] == 90, "stuff ink spins too (R-238)")

		-- once per take-off: two jumps through the animator's real edge rules at 30 / 60 / 144 fps. Remote: the
		-- PreSimulation edge only; local: the Jumping event on the release frame, before or after PreSimulation.
		local landMin = Config.Anim.LandMinAir
		local launchVy = 20
		for _, fps in { 30, 60, 144 } do
			for _, mode in { "remote", "localFirst", "localAfter" } do
				local e = PoseMath.newJumpEdge()
				local m = SpikeFxModel.new(TK.Pool, 0)
				local takeoffs, fired = 0, 0
				local dt = 1 / fps
				local function takeoff(now: number)
					takeoffs += 1
					local v = SpikeFxModel.takeoffView(OWN) :: SpikeFxModel.TouchView
					SpikeFxModel.contact(m, now, v.plan)
				end
				local t = 0
				-- grounded 0.3 s, jump 0.7 s in the air, land, grounded 0.4 s, jump again, land, settle
				local plan = { { false, 0.3 }, { true, 0.7 }, { false, 0.4 }, { true, 0.7 }, { false, 0.5 } }
				for _, seg in plan do
					local air, len = seg[1] :: boolean, seg[2] :: number
					local first = true
					local n = math.max(1, math.floor(len * fps + 0.5))
					for _ = 1, n do
						t += dt
						local vy = if air and first then 30 else (if air then 5 else 0)
						if air and first and mode == "localFirst" then
							local go = PoseMath.jumpEdgeEvent(e, false, t)
							if go then
								takeoff(t)
							end
						end
						local shot = PoseMath.jumpEdgeStep(e, air, t, vy, launchVy, landMin)
						if shot == "Takeoff" then
							takeoff(t)
						end
						if air and first and mode == "localAfter" then
							local go = PoseMath.jumpEdgeEvent(e, true, t)
							if go then
								takeoff(t)
							end
						end
						for _, f in SpikeFxModel.step(m, t) do
							expect.equal(f.emit.layer.Name, TK.Layer, `{fps} {mode}: the ring`)
							fired += 1
						end
						first = false
					end
				end
				expect.equal(takeoffs, 2, `{fps} fps {mode}: 2 jumps = 2 take-offs`)
				expect.equal(fired, 2, `{fps} fps {mode}: each swirl fired once`)
				expect.equal(SpikeFxModel.active(m), 0, `{fps} fps {mode}: the rigs freed`)
			end
		end

		-- view pins
		local anim = fs.readFile("src/client/Controllers/BodyAnimator.luau"):gsub("\r", "")
		local _, calls = anim:gsub("SpikeFx:Takeoff%(", "")
		expect.equal(calls, 1, "BodyAnimator calls SpikeFx:Takeoff once")
		local body = anim:match("local function startTakeoff%(.-\nend\n") or ""
		expect.truthy(
			body:find("SpikeFx:Takeoff%(st%.source:rootCFrame%(%)%.Position, isLocal%)") ~= nil,
			"inside startTakeoff, own + others"
		)
		local fx = fs.readFile("src/client/Controllers/SpikeFx.luau"):gsub("\r", "")
		local tk = fx:match("function SpikeFx:Takeoff%(.-\nend\n") or ""
		expect.truthy(tk:find("SpikeFxModel.takeoffView", 1, true) ~= nil, "Takeoff reads takeoffView")
		expect.truthy(tk:find("play(takeoffs,", 1, true) ~= nil, "Takeoff plays on the take-off bank")
		local fire = fx:match("local function fire%(.-\nend\n") or ""
		expect.truthy(
			fire:find("e.RotSpeed = NumberRange.new(spin[1], spin[2])", 1, true) ~= nil,
			"fire writes RotSpeed every emit"
		)
		expect.truthy(fx:find("takeoffs.rigs[i] = makeRig(", 1, true) ~= nil, "Init builds the take-off rigs")
		local clear = fx:match("function SpikeFx:ClearAll%(.-\nend\n") or ""
		expect.truthy(
			clear:find("SpikeFxModel.clearAll(takeoffs.model)", 1, true) ~= nil,
			"ClearAll clears the take-off rigs"
		)
		local render = fx:match("local function render%(.-\nend\n") or ""
		expect.truthy(render:find("{ impacts, takeoffs }", 1, true) ~= nil, "render steps both banks")
	end)
end
