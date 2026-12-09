--!strict
-- T-194 part 1 (Coder A): the pure rules of the spike + Stillpoint VFX pass 2 (docs/art/vfx/SPIKE_STILLPOINT_VFX.md).
-- Client presentation only: no sim input reads Config.Anim.Fx, so the hash doesn't move.
-- Rows:
--   1. the recipe in Config.Anim.Fx.Layers is docs/art/vfx/pass2/recipe.json, layer by layer (timings, counts, every
--      Size / Color / Transparency key, LightEmission, ZOffset, offsets, speeds, the charge / remote sizes, the aligned
--      variants), and every field is well-formed (enums, keys 0 -> 1 in order, transparency 0..1, colours 0..255,
--      textures named in Textures);
--   2. distanceComp = clamp(dist / 12, 1, Max): 1 up close, linear, capped at Max (and at a Tune override);
--   3. isAligned: within AlignedAngle of the ball's direction -> aligned, past it / opposite / no direction -> not;
--      the aligned ZOffset (-8) and faster fade only on the layers that have the variant;
--   4. sizeScale: the own wind-up grows with the charge (1.4 -> 2.8, clamped); every other viewer gets RemoteSize at
--      any charge (R5: no power leak); impact layers x BurstScale x distanceComp; Stillpoint ripples x RippleScale;
--   5. plan / shows: own spike = core + sparks at 0, burst + ring + floor at 0.03; remote = no core; Flash off = no
--      core; quality <= 3 = core + burst only; ImpactEffects off = nothing; Stillpoint the same gates;
--   6. timing: stepping due() from the contact at 30 / 60 / 144 fps fires every emit exactly once, never early and
--      less than one frame late, the same set at every rate; the spike is over by 0.35 s, the burst starts at 0.03
--      (the ball has left), the Stillpoint activation is over by 0.35 s;
--   7. budget: <= Spike.MaxAlive particles alive at any moment of the spike (impact, and the wind-up before its Clear);
--   8. Spike.Life: the burst lives Life, the other fading layers keep their ratio, the core keeps 3 frames; at the
--      TuneList max the spike still ends by 0.35 s;
--   9. anchorPos: contact layers sit behind the ball (-v_out by Offset) and the ball only moves away from them; floor
--      layers on the floor; no direction -> the anchor;
--  10. sparkDirs: a hollow cone: every spark 55..85 deg off v_out, azimuths evenly spaced, any direction (straight up);
--  11. sample / grayShare: key lists interpolate; the grey tweens in over GrayTween (Quad Out, monotone, 0 = snap),
--      out mirrors in; frame-rate independent;
--  12. trailOn: only after a spike, inside the window, at speed; chargeWriteDue <= ChargeWriteRate writes a second at
--      144 fps; texturesReady false until every texture of a kind is uploaded (the views keep today's puff); all uploaded in part 4.
--  13. T-196 chargeScale: lerp(0.8, 1.15, charge), monotone, clamped, nil / NaN -> Min, its Tune knobs; contactCharge
--      reads the charge back from TouchMath.spikeVelocity at any TimeScale (a tired hitter reads lower, Zone power is
--      clamped at 1); sizeScale's `mul` multiplies BurstScale x distanceComp for every viewer; the wind-up rule is
--      unchanged; releasePlan = burst + ring at 0 (burst only at low quality, nothing with ImpactEffects off).
--  14. T-250 pass 3 (Coder C): row 1 now reads docs/art/vfx/pass3/recipe.json (+ rotation_frame / axis_sign / squash /
--      lifetime_range; T-256's LightEmission 0 on the burst / ring / floor ring over the recipe's 0.4 / 0.5 / 0.3);
--      textureKey: a pass-3 sheet not uploaded plays its uploaded pass-2 fallback (never blank), neither -> nil + the
--      puff; screenAngle (CCW degrees on this viewer's screen, perspective, per viewer; nil with no on-screen
--      direction); burstRotation (the angle in RotationSense +- 12, AxisSign -1 = +180, other layers their range); the
--      burst starts >= 90 % of its peak, peaks by 12 %, shrinks, <= 5.5 studs; needle sparks (<= 0.35, Squash >= 3,
--      mixed lifetimes, 8..35 deg forward cone); LightEmission > 0 only on cores / sparks / the wind-up.
-- T-250 mutations (Coder C, 2026-12-08, each seen failing then reverted; with SpikeFxModel.spec): (t1) burstRotation
--   ignoring the angle (random 0..360 / unaimed): row 14; (t2) pass 2's growing burst Size: rows 1, 14; (t3) square
--   1.6-stud sparks: rows 1, 14; (t4) no texture fallback: rows 12, 14; (t5) screenAngle without the perspective
--   divide: row 14; (t6) AxisSign ignored: row 14; (t7) LightEmission 0.4 on the burst: rows 1, 14; (t8) the spark
--   LifetimeRange ignored: rows 8, 14.
-- Mutations (each seen failing, then reverted; hand-run 2026-12-05):
--   (m8) T-196: chargeScale without the clamp (a charge 1.5 grows past Max): row 13 fails.
--   (m9) T-196: chargeScale with NaN not mapped to Min: row 13 fails.
--   (m10) T-196: contactCharge not dividing out Ball.TimeScale: row 13 fails.
--   (m11) T-196: sizeScale ignoring `mul`: row 13 fails.
--   (m1) sizeScale using the charge for remote viewers (power leak): row 4 fails.
--   (m2) due() with `e.at >= prev` (an emit on a frame boundary fires twice): row 6 fails.
--   (m3) isAligned comparing the angle with `>=` (front / side viewers get -8): row 3 fails.
--   (m4) shows() without the OwnOnly gate (remotes get the white core): row 5 fails.
--   (m5) lifetime() not scaling the Fades layers with Spike.Life: row 8 fails.
--   (m6) sparkDirs polar range from 0 (a filled cone, a spark on the ball's line): row 10 fails.
--   (m7) distanceComp without the lower clamp (close effects shrink): row 2 fails.
-- T-270 part C slice 2 / A-270 (row 17): the measured sense +1 (A's 12 ball screen directions: the drawn axis = the
--   mid rotation, counter-clockwise, within 15 deg, needle + stars 12 / 13); the screen angle only on FacingCamera quads;
--   screenAcross (the prototype's dScr) and the radial head-on rule (< Fx.HeadOnAcross 0.35); a negative BackOut Offset
--   = ahead along v_out; Back = emitted along -v_out. Mutants (.cache/t270s2-mut.py, each seen failing then reverted):
--   (r1) RotationSense -1; (r2) the FacingCamera gate removed; (r3) Radial ignored; (r4) Back ignored in emitDir.
-- A-275 mutations (Coder C, 2026-12-09, each seen failing then reverted): (f1) emitFace Front everywhere: row 16 fails;
--   (f2) applyFace writing only a Back face (no write for Front, the pooled emitter keeps Back): row 16b fails; (f3)
--   SpikeFx.place without its FxMath.applyFace call: row 16b's wiring pin fails.

local fs = require("@lune/fs")
local serde = require("@lune/serde")

local Config = require("../src/shared/Config")
local FxMath = require("../src/shared/FxMath")
local StillpointFxModel = require("../src/shared/StillpointFxModel")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

local FX = (Config.Anim :: any).Fx

local OWN: FxMath.Viewer = { own = true, impact = true, flash = true, quality = 10 }
local REMOTE: FxMath.Viewer = { own = false, impact = true, flash = true, quality = 10 }

local RECIPE_NAMES = {
	charge_lines = "ChargeLines",
	charge_core = "ChargeCore",
	impact_core = "ImpactCore",
	impact_burst = "ImpactBurst",
	shock_ring = "ShockRing",
	sparks = "Sparks",
	floor_ring = "FloorRing",
	sp_core = "SpCore",
	sp_ripple = "SpRipple",
	sp_floor = "SpFloor",
	sp_lines = "SpLines",
}
local TEXTURE_FILES = {
	["impact_needle_4x4.png"] = "ImpactNeedle", -- T-250 pass 3
	["shock_thin_4x4.png"] = "ShockThin", -- T-250 pass 3
	["impact_burst_4x4.png"] = "ImpactBurst",
	["shock_ring_4x4.png"] = "ShockRing",
	["stillpoint_lines_4x4.png"] = "StillpointLines",
	["core_flash.png"] = "CoreFlash",
	["spark_streak.png"] = "SparkStreak",
}
local ANCHORS = {
	hand = "Hand",
	contact = "Contact",
	floor_below_contact = "Floor",
	torso = "Torso",
	floor_below_torso = "TorsoFloor",
}
local ALONG = { none = "None", ["-v_out"] = "BackOut", ["+Y"] = "Up" }
local ROTATION_FRAMES = { v_out = "VOut" } -- T-250
-- T-256 part C item 3 (our rule, VFX_DESIGNER_ANALYSIS.md §3): the bodies (burst, ring, floor ring) are alpha-blended,
-- LightEmission 0, where pass 3's recipe still has 0.4 / 0.5 / 0.3. Every other layer keeps the recipe's value.
local LIGHT_OVERRIDES = { ["Spike.ImpactBurst"] = 0, ["Spike.ShockRing"] = 0, ["Spike.FloorRing"] = 0 }
-- A-269, Studio A/B Q-212: the floor-flat rings draw at ZOffset 0 (a negative ZOffset 0.05 above the floor puts them
-- under it), where pass 2's recipe still has -1.
local ZOFFSET_OVERRIDES = { ["Spike.FloorRing"] = 0, ["Stillpoint.SpFloor"] = 0 }

local function names(list: { FxMath.Emit }): string
	local out = {}
	for _, e in list do
		table.insert(out, `{e.layer.Name}@{e.at}`)
	end
	return table.concat(out, ",")
end

local function hex(h: string): (number, number, number)
	return tonumber(string.sub(h, 2, 3), 16) :: number,
		tonumber(string.sub(h, 4, 5), 16) :: number,
		tonumber(string.sub(h, 6, 7), 16) :: number
end

local function keysMatch(ours: { { number } }, theirs: { any }, what: string)
	expect.equal(#ours, #theirs, `{what} key count`)
	for i, k in theirs do
		expect.near(ours[i][1], k[1], 1e-9, `{what} key {i} t`)
		if type(k[2]) == "string" then
			local r, g, b = hex(k[2])
			expect.equal(ours[i][2], r, `{what} key {i} r`)
			expect.equal(ours[i][3], g, `{what} key {i} g`)
			expect.equal(ours[i][4], b, `{what} key {i} b`)
		else
			expect.near(ours[i][2], k[2], 1e-9, `{what} key {i} value`)
		end
	end
end

local function wellFormedKeys(keys: { { number } }, lo: number, hi: number, width: number, what: string)
	expect.truthy(#keys >= 2, `{what}: >= 2 keys`)
	expect.equal(keys[1][1], 0, `{what} starts at 0`)
	expect.equal(keys[#keys][1], 1, `{what} ends at 1`)
	for i, k in keys do
		expect.equal(#k, width, `{what} key {i} width`)
		if i > 1 then
			expect.truthy(k[1] > keys[i - 1][1], `{what} key {i} in order`)
		end
		for j = 2, width do
			expect.truthy(k[j] >= lo and k[j] <= hi, `{what} key {i} value {k[j]} in {lo}..{hi}`)
		end
	end
end

-- Step a plan from the contact at `fps`: { name -> { count fired, first fire time } }.
local function stepFrames(
	plan: { FxMath.Emit },
	fps: number,
	untilT: number
): { [string]: { n: number, t: number } }
	local fired: { [string]: { n: number, t: number } } = {}
	local prev: number? = nil
	local f = 0
	while f / fps <= untilT do
		local now = f / fps
		for _, e in FxMath.due(plan, prev, now) do
			local rec = fired[e.layer.Name]
			if rec then
				rec.n += 1
			else
				fired[e.layer.Name] = { n = 1, t = now }
			end
		end
		prev = now
		f += 1
	end
	return fired
end

return function(test)
	test("1. Config.Anim.Fx.Layers is recipe.json, and every field is well-formed", function()
		local recipe = serde.decode("json", fs.readFile("docs/art/vfx/pass3/recipe.json")) -- T-250 (pass 2 = history)
		for _, kind in { "Spike", "Stillpoint" } do
			local theirs = recipe[string.lower(kind)].layers
			local ours = FxMath.layers(kind)
			expect.equal(#ours, #theirs, `{kind} layer count`)
			for i, r in theirs do
				local l = ours[i]
				local n = `{kind}.{l.Name}`
				expect.equal(l.Name, RECIPE_NAMES[r.name], `{kind} layer {i} name`)
				expect.equal(l.Texture, TEXTURE_FILES[r.texture], `{n} texture`)
				expect.equal(l.Flipbook, r.flipbook, `{n} flipbook`)
				expect.equal(l.Orientation, r.orientation, `{n} orientation`)
				expect.equal(l.Anchor, ANCHORS[r.anchor], `{n} anchor`)
				expect.equal(l.Along, ALONG[r.offset.along], `{n} along`)
				expect.near(l.Offset, r.offset.studs, 1e-9, `{n} offset`)
				expect.near(l.EmitAt, r.emit_at, 1e-9, `{n} emit_at`)
				expect.equal(l.Rate, r.rate, `{n} rate`)
				expect.near(l.Lifetime, r.lifetime, 1e-9, `{n} lifetime`)
				expect.equal(l.Count, r.count, `{n} count`)
				expect.near(
					l.LightEmission,
					if LIGHT_OVERRIDES[n] ~= nil then LIGHT_OVERRIDES[n] else r.light_emission,
					1e-9,
					`{n} light_emission`
				)
				-- T-250 pass 3's new optional fields
				expect.equal(
					l.RotationFrame,
					if r.rotation_frame then ROTATION_FRAMES[r.rotation_frame] else nil,
					`{n} rotation_frame`
				)
				expect.equal(l.AxisSign, r.axis_sign, `{n} axis_sign`)
				if r.squash then
					keysMatch(l.Squash :: any, r.squash, `{n} squash`)
				else
					expect.equal(l.Squash, nil, `{n} no squash`)
				end
				if r.lifetime_range then
					local lr = l.LifetimeRange :: { number }
					expect.near(lr[1], r.lifetime_range[1], 1e-9, `{n} lifetime_range lo`)
					expect.near(lr[2], r.lifetime_range[2], 1e-9, `{n} lifetime_range hi`)
				else
					expect.equal(l.LifetimeRange, nil, `{n} no lifetime_range`)
				end
				expect.near(
					l.ZOffset,
					if ZOFFSET_OVERRIDES[n] ~= nil then ZOFFSET_OVERRIDES[n] else r.zoffset,
					1e-9,
					`{n} zoffset`
				)
				expect.equal(l.Rotation[1], r.rotation[1], `{n} rotation min`)
				expect.equal(l.Rotation[2], r.rotation[2], `{n} rotation max`)
				expect.equal(l.Locked == true, r.locked_to_part == true, `{n} locked`)
				keysMatch(l.Size, r.size, `{n} size`)
				keysMatch(l.Color, r.color, `{n} color`)
				keysMatch(l.Transparency, r.transparency, `{n} transparency`)
				if r.transparency_aligned then
					keysMatch(
						l.TransparencyAligned :: any,
						r.transparency_aligned,
						`{n} transparency_aligned`
					)
				else
					expect.equal(l.TransparencyAligned, nil, `{n} has no aligned fade`)
				end
				expect.equal(l.Aligned == true, r.zoffset_aligned ~= nil, `{n} aligned variant`)
				if r.zoffset_aligned then
					expect.equal(FX.AlignedZOffset, r.zoffset_aligned, `{n} aligned zoffset`)
					expect.equal(FX.AlignedAngle, r.aligned_deg, `{n} aligned angle`)
				end
				expect.equal(l.Comp == true, r.distance_comp ~= nil, `{n} distance comp`)
				if r.distance_comp then
					expect.equal(FX.DistanceComp.Max, r.distance_comp, `{n} comp max`)
				end
				if r.charge_size then
					local cs = l.ChargeSize :: { number }
					expect.equal(cs[1], r.charge_size[1], `{n} charge lo`)
					expect.equal(cs[2], r.charge_size[2], `{n} charge hi`)
					expect.equal(l.RemoteSize, r.remote_size, `{n} remote size`)
				else
					expect.equal(l.ChargeSize, nil, `{n} no charge size`)
				end
				if type(r.speed) == "table" then
					expect.equal((l.Speed :: any)[1], r.speed[1], `{n} speed lo`)
					expect.equal((l.Speed :: any)[2], r.speed[2], `{n} speed hi`)
				elseif r.speed then
					expect.equal((l.Speed :: any)[1], r.speed, `{n} speed`)
					expect.equal((l.Speed :: any)[2], r.speed, `{n} speed`)
				else
					expect.equal(l.Speed, nil, `{n} no speed`)
				end
				if r.spread_deg then
					expect.equal((l.SpreadDeg :: any)[1], r.spread_deg[1], `{n} spread lo`)
					expect.equal((l.SpreadDeg :: any)[2], r.spread_deg[2], `{n} spread hi`)
				end
				expect.equal(l.Drag, r.drag, `{n} drag`)
				-- well-formed
				expect.truthy(FX.Textures[l.Texture] ~= nil, `{n} texture is a Textures key`)
				wellFormedKeys(l.Size, 0, 20, 2, `{n} size`)
				wellFormedKeys(l.Color, 0, 255, 4, `{n} color`)
				wellFormedKeys(l.Transparency, 0, 1, 2, `{n} transparency`)
				expect.truthy(l.LightEmission >= 0 and l.LightEmission <= 1, `{n} light emission 0..1`)
				expect.truthy(l.Lifetime > 0 and l.Count >= 1 and l.Count % 1 == 0, `{n} lifetime / count`)
			end
		end
		-- the recipe's "impact_core: own client only" note and "core + burst" at low quality
		expect.truthy((FxMath.layer("Spike", "ImpactCore") :: any).OwnOnly, "impact core own only")
		wellFormedKeys(FX.Trail.Color, 0, 255, 5, "trail colour")
		for _, k in FX.Trail.Color do
			expect.truthy(k[5] >= 0 and k[5] <= 1, "trail transparency 0..1")
		end
		expect.equal(FX.Trail.Color[#FX.Trail.Color][5], 1, "the trail ends clear")
	end)

	test("2. distanceComp = clamp(dist / Ref, 1, Max)", function()
		expect.equal(FxMath.distanceComp(0), 1, "on top of it")
		expect.equal(FxMath.distanceComp(6), 1, "close: never shrinks")
		expect.equal(FxMath.distanceComp(12), 1, "at Ref")
		expect.equal(FX.DistanceComp.Max, 1.4, "T-250 pass 3: Max 1.4 (was 2)")
		expect.near(FxMath.distanceComp(15), 1.25, 1e-12, "linear")
		expect.near(FxMath.distanceComp(16.8), 1.4, 1e-12, "at Max")
		expect.equal(FxMath.distanceComp(40), 1.4, "capped")
		expect.equal(FxMath.distanceComp(nil), 1, "no camera")
		expect.equal(FxMath.distanceComp(0 / 0), 1, "NaN")
		Tune.withOverrides({ ["Anim.Fx.DistanceComp.Max"] = 3 }, function()
			expect.equal(FxMath.distanceComp(40), 3, "Max override caps")
			expect.near(FxMath.distanceComp(30), 2.5, 1e-12, "Max override linear")
		end)
	end)

	test("3. isAligned + the aligned ZOffset / fade", function()
		local v = Vector3.new(0, -0.5, 1).Unit
		local function rotated(deg: number): Vector3
			local axis = v:Cross(Vector3.new(1, 0, 0)).Unit
			return (CFrame.fromAxisAngle(axis, math.rad(deg)) :: any):VectorToWorldSpace(v)
		end
		expect.truthy(FxMath.isAligned(v, v * 60), "looking along the ball")
		expect.truthy(FxMath.isAligned(rotated(64), v), "64 deg")
		expect.truthy(not FxMath.isAligned(rotated(66), v), "66 deg")
		expect.truthy(not FxMath.isAligned(rotated(90), v), "side")
		expect.truthy(not FxMath.isAligned(-v, v), "front (opponent)")
		expect.truthy(not FxMath.isAligned(v, Vector3.zero), "no ball direction")
		expect.truthy(not FxMath.isAligned(v, nil), "nil direction")
		Tune.withOverrides({ ["Anim.Fx.AlignedAngle"] = 70 }, function()
			expect.truthy(FxMath.isAligned(rotated(66), v), "AlignedAngle is read live")
		end)
		local burst = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
		local floor = FxMath.layer("Spike", "FloorRing") :: FxMath.Layer
		local sparks = FxMath.layer("Spike", "Sparks") :: FxMath.Layer
		expect.equal(FxMath.zOffset(burst, true), -8, "aligned burst")
		expect.equal(FxMath.zOffset(burst, false), -1, "front burst")
		expect.equal(
			FxMath.zOffset(floor, true),
			0,
			"the floor ring has no aligned variant (its own 0, A-269)"
		)
		expect.equal(FxMath.transparency(burst, true), burst.TransparencyAligned, "aligned fade")
		expect.equal(FxMath.transparency(burst, false), burst.Transparency, "front fade")
		expect.equal(
			FxMath.transparency(sparks, true),
			sparks.Transparency,
			"sparks: aligned ZOffset, same fade"
		)
		expect.equal(FxMath.zOffset(sparks, true), -8, "sparks aligned ZOffset")
	end)

	test("4. sizeScale: own charge, remote fixed (no power leak), BurstScale, distance", function()
		local lines = FxMath.layer("Spike", "ChargeLines") :: FxMath.Layer
		local core = FxMath.layer("Spike", "ChargeCore") :: FxMath.Layer
		expect.near(FxMath.sizeScale(lines, { own = true, charge = 0 }), 1.4, 1e-12, "own at 0")
		expect.near(FxMath.sizeScale(lines, { own = true, charge = 0.5 }), 2.1, 1e-12, "own at 0.5")
		expect.near(FxMath.sizeScale(lines, { own = true, charge = 1 }), 2.8, 1e-12, "own at 1")
		expect.near(FxMath.sizeScale(lines, { own = true, charge = 3 }), 2.8, 1e-12, "own clamped")
		expect.near(FxMath.sizeScale(lines, { own = true, charge = 0 / 0 }), 1.4, 1e-12, "own NaN")
		for _, c in { 0, 0.3, 0.7, 1, 0 / 0 } do
			for _, d in { 5, 30 } do
				expect.equal(
					FxMath.sizeScale(lines, { own = false, charge = c, dist = d }),
					2.1,
					`remote lines c={c}`
				)
				expect.equal(
					FxMath.sizeScale(core, { own = false, charge = c, dist = d }),
					0.65,
					`remote core c={c}`
				)
			end
		end
		local burst = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
		local floor = FxMath.layer("Spike", "FloorRing") :: FxMath.Layer
		expect.equal(FxMath.sizeScale(burst, { own = true, dist = 8 }), 1, "close burst")
		expect.near(FxMath.sizeScale(burst, { own = false, dist = 30 }), 1.4, 1e-12, "far burst x Max")
		expect.equal(
			FxMath.sizeScale(floor, { own = false, dist = 30 }),
			1,
			"the floor ring isn't compensated"
		)
		Tune.withOverrides(
			{ ["Anim.Fx.Spike.BurstScale"] = 1.2, ["Anim.Fx.Stillpoint.RippleScale"] = 0.5 },
			function()
				expect.near(
					FxMath.sizeScale(burst, { own = true, dist = 15 }),
					1.5,
					1e-12,
					"BurstScale x comp"
				)
				expect.near(FxMath.sizeScale(floor, { own = true }), 1.2, 1e-12, "floor x BurstScale")
				expect.equal(FxMath.sizeScale(lines, { own = false }), 2.1, "the wind-up ignores BurstScale")
				local ripple = FxMath.layer("Stillpoint", "SpRipple") :: FxMath.Layer
				local spFloor = FxMath.layer("Stillpoint", "SpFloor") :: FxMath.Layer
				local spLines = FxMath.layer("Stillpoint", "SpLines") :: FxMath.Layer
				expect.equal(
					FxMath.sizeScale(ripple, { own = true }),
					0.5,
					"ripple x RippleScale (not BurstScale)"
				)
				expect.equal(FxMath.sizeScale(spFloor, { own = false }), 0.5, "floor ripple x RippleScale")
				expect.equal(FxMath.sizeScale(spLines, { own = true }), 1, "the lines keep 9.5")
			end
		)
	end)

	test("5. plan / shows: own, remote, flash, quality, ImpactEffects", function()
		expect.equal(
			names(FxMath.plan("Spike", OWN)),
			"ImpactCore@0,ImpactBurst@0,Sparks@0,ShockRing@0.016,FloorRing@0.016",
			"own spike"
		)
		expect.equal(
			names(FxMath.plan("Spike", REMOTE)),
			"ImpactBurst@0,Sparks@0,ShockRing@0.016,FloorRing@0.016",
			"remote: no white core"
		)
		expect.equal(
			names(FxMath.plan("Spike", { own = true, impact = true, flash = false, quality = 10 })),
			"ImpactBurst@0,Sparks@0,ShockRing@0.016,FloorRing@0.016",
			"Flash effects off"
		)
		expect.equal(
			names(FxMath.plan("Spike", { own = true, impact = true, flash = true, quality = 3 })),
			"ImpactCore@0,ImpactBurst@0",
			"low quality: core + burst"
		)
		expect.equal(
			names(FxMath.plan("Spike", { own = true, impact = true, flash = true, quality = 4 })),
			names(FxMath.plan("Spike", OWN)),
			"quality 4 = full"
		)
		expect.equal(
			#FxMath.plan("Spike", { own = true, impact = false, flash = true, quality = 10 }),
			0,
			"off"
		)
		expect.equal(
			#FxMath.windupLayers({ own = true, impact = false, flash = true, quality = 10 }),
			0,
			"off: no wind-up"
		)
		expect.equal(#FxMath.windupLayers(OWN), 2, "wind-up lines + core")
		expect.equal(#FxMath.windupLayers(REMOTE), 2, "remotes see the (fixed-size) wind-up tell")
		expect.equal(
			#FxMath.windupLayers({ own = true, impact = true, flash = true, quality = 2 }),
			0,
			"low: no wind-up"
		)
		expect.equal(
			names(FxMath.plan("Stillpoint", OWN)),
			"SpCore@0,SpRipple@0,SpFloor@0,SpLines@0",
			"Stillpoint"
		)
		expect.equal(
			names(FxMath.plan("Stillpoint", REMOTE)),
			names(FxMath.plan("Stillpoint", OWN)),
			"everyone"
		)
		expect.equal(
			names(FxMath.plan("Stillpoint", { own = true, impact = true, flash = false, quality = 10 })),
			"SpRipple@0,SpFloor@0,SpLines@0",
			"Stillpoint without flashes"
		)
		expect.equal(
			names(FxMath.plan("Stillpoint", { own = false, impact = true, flash = true, quality = 1 })),
			"SpCore@0,SpRipple@0",
			"Stillpoint low quality"
		)
		expect.equal(#FxMath.plan("Dive", OWN), 0, "unknown kind")
	end)

	test("6. timing: every emit once at 30 / 60 / 144 fps; the spike is over by 0.35 s", function()
		for _, kind in { "Spike", "Stillpoint" } do
			local plan = FxMath.plan(kind, OWN)
			local ref: string? = nil
			for _, fps in { 30, 60, 144 } do
				local fired = stepFrames(plan, fps, 0.5)
				local seen = {}
				for _, e in plan do
					local rec = fired[e.layer.Name]
					expect.truthy(rec ~= nil, `{kind} {e.layer.Name} fired at {fps} fps`)
					local r = rec :: { n: number, t: number }
					expect.equal(r.n, 1, `{kind} {e.layer.Name} fired once at {fps} fps`)
					expect.truthy(r.t >= e.at - 1e-9, `{kind} {e.layer.Name} not early at {fps} fps`)
					expect.truthy(
						r.t < e.at + 1 / fps - 1e-9,
						`{kind} {e.layer.Name} < 1 frame late at {fps} fps`
					)
					table.insert(seen, e.layer.Name)
				end
				table.sort(seen)
				local s = table.concat(seen, ",")
				expect.equal(s, ref or s, `{kind} same set at {fps} fps`)
				ref = s
			end
			expect.truthy(
				FxMath.endTime(plan) <= 0.35 + 1e-9,
				`{kind} ends by 0.35 s ({FxMath.endTime(plan)})`
			)
		end
		-- T-250 pass 3: the burst on the contact frame (the ball draws over it: ZOffset < 0), the rings one 60 fps frame later
		for _, e in FxMath.plan("Spike", OWN) do
			local want = if e.layer.Name == "ShockRing" or e.layer.Name == "FloorRing" then 0.016 else 0
			expect.near(e.at, want, 1e-9, `{e.layer.Name} at {want}`)
			-- A-269: the floor ring lies under the hitter (never between the camera and the ball): ZOffset 0
			if e.layer.Anchor ~= "Floor" and e.layer.Anchor ~= "TorsoFloor" then
				expect.truthy(e.layer.ZOffset < 0, `{e.layer.Name} never covers the ball`)
			end
		end
		expect.near(FxMath.endTime(FxMath.plan("Spike", OWN)), 0.236, 1e-9, "spike end (the floor ring)")
		-- the 2-3 frame core
		expect.near((FxMath.layer("Spike", "ImpactCore") :: any).Lifetime, 0.04, 1e-9, "core 0.04 s")
		-- a frame exactly on an emit time fires it on that frame, not the next one too
		local plan = FxMath.plan("Spike", OWN)
		expect.equal(#FxMath.due(plan, 0.01, 0.016), 2, "boundary frame fires the 0.016 rings")
		expect.equal(#FxMath.due(plan, 0.016, 0.02), 0, "and the next frame doesn't again")
		expect.equal(#FxMath.due(plan, nil, 0), 3, "the contact frame: core + burst + sparks")
	end)

	test("7. budget: <= Spike.MaxAlive particles per spike", function()
		for _, v in { OWN, REMOTE } do
			local plan = FxMath.plan("Spike", v)
			local peak = 0
			for i = 0, 240 do
				peak = math.max(peak, FxMath.aliveAt(plan, i / 240))
			end
			expect.truthy(peak <= FX.Spike.MaxAlive, `impact peak {peak}`)
			expect.truthy(FxMath.windupPeak(v) <= FX.Spike.MaxAlive, `wind-up peak {FxMath.windupPeak(v)}`)
			expect.equal(FxMath.aliveAt(plan, 0.5), 0, "all gone")
		end
		expect.equal(FxMath.aliveAt(FxMath.plan("Spike", OWN), 0.02), 9, "own peak 9")
		expect.equal(FxMath.windupPeak(OWN), 4, "wind-up: 3 lines (10/s x 0.27 s) + 1 core")
		local sp = FxMath.plan("Stillpoint", OWN)
		expect.equal(FxMath.aliveAt(sp, 0.01), 4, "Stillpoint 4")
	end)

	test("8. Spike.Life scales the fading layers", function()
		local burst = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
		local ring = FxMath.layer("Spike", "ShockRing") :: FxMath.Layer
		local core = FxMath.layer("Spike", "ImpactCore") :: FxMath.Layer
		local sp = FxMath.layer("Stillpoint", "SpRipple") :: FxMath.Layer
		local sparks = FxMath.layer("Spike", "Sparks") :: FxMath.Layer
		expect.near(FxMath.lifetime(burst), 0.22, 1e-12, "default (T-250 pass 3: 0.22)")
		Tune.withOverrides({ ["Anim.Fx.Spike.Life"] = 0.11 }, function()
			expect.near(FxMath.lifetime(burst), 0.11, 1e-12, "burst = Life")
			expect.near(FxMath.lifetime(ring), 0.1, 1e-12, "ring keeps its ratio")
			local lo, hi = FxMath.lifetimeRange(sparks)
			expect.near(lo, 0.05, 1e-12, "the spark range keeps its ratio (lo)")
			expect.near(hi, 0.11, 1e-12, "the spark range keeps its ratio (hi)")
			expect.near(FxMath.lifetime(core), 0.04, 1e-12, "the core keeps 0.04")
			expect.near(FxMath.lifetime(sp), 0.27, 1e-12, "Stillpoint untouched")
		end)
		local maxLife = 0
		for _, e in TuneList.Entries do
			if e.path == "Anim.Fx.Spike.Life" then
				maxLife = e.max
			end
		end
		expect.truthy(maxLife > 0, "Life is tunable")
		Tune.withOverrides({ ["Anim.Fx.Spike.Life"] = maxLife }, function()
			local e = FxMath.endTime(FxMath.plan("Spike", OWN))
			expect.truthy(e <= 0.35 + 1e-9, `at the TuneList max the spike ends by 0.35 ({e})`)
		end)
	end)

	test("9. anchorPos: behind the ball, on the floor", function()
		local contact = Vector3.new(3, 11, -4)
		local vOut = Vector3.new(0, -30, 52)
		local burst = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
		local floor = FxMath.layer("Spike", "FloorRing") :: FxMath.Layer
		local lines = FxMath.layer("Spike", "ChargeLines") :: FxMath.Layer
		local p = FxMath.anchorPos(burst, contact, vOut, 0)
		expect.near((p - contact).Magnitude, 0.3, 1e-5, "Offset 0.3 (pass 3; Vector3 is float32)")
		expect.truthy((p - contact):Dot(vOut) < 0, "behind the ball")
		local last = 0
		for i = 0, 20 do
			local ball = contact + vOut * (i / 120)
			local d = (ball - p).Magnitude
			expect.truthy(d >= last - 1e-5, "the ball only moves away")
			last = d
		end
		local f = FxMath.anchorPos(floor, contact, vOut, 0.5)
		expect.vecNear(f, Vector3.new(3, 0.55, -4), 1e-5, "on the floor below")
		expect.vecNear(FxMath.anchorPos(burst, contact, Vector3.zero, 0), contact, 1e-9, "no direction")
		expect.vecNear(FxMath.anchorPos(lines, contact, vOut, 0), contact, 1e-9, "on the hand")
	end)

	test("10. sparkDirs: a hollow cone around v_out", function()
		for _, dir in { Vector3.new(0, -0.5, 1), Vector3.new(0, 1, 0), Vector3.new(-3, 0, 0.2) } do
			local dirs = FxMath.sparkDirs(dir, 5, 55, 85)
			expect.equal(#dirs, 5, "5 sparks")
			local polars = {}
			for i, d in dirs do
				expect.near(d.Magnitude, 1, 1e-5, "unit")
				local a = math.deg(math.acos(math.clamp(d:Dot(dir.Unit), -1, 1)))
				expect.truthy(a >= 55 - 1e-3 and a <= 85 + 1e-3, `spark {i} at {a} deg`)
				polars[i] = math.floor(a + 0.5)
			end
			table.sort(polars)
			for i = 2, 5 do
				expect.truthy(polars[i] > polars[i - 1], "polar angles spread over the range")
			end
			-- azimuths 72 deg apart: neighbours' perpendicular parts
			for i = 1, 5 do
				local a = dirs[i] - dir.Unit * dirs[i]:Dot(dir.Unit)
				local b = dirs[i % 5 + 1] - dir.Unit * dirs[i % 5 + 1]:Dot(dir.Unit)
				local az = math.deg(math.acos(math.clamp(a.Unit:Dot(b.Unit), -1, 1)))
				expect.near(az, 72, 1e-4, "azimuth step")
			end
		end
	end)

	test("11. sample + grayShare (Quad Out over GrayTween, out mirrors in)", function()
		local keys = { { 0, 1 }, { 0.25, 5 }, { 1, 7 } }
		expect.equal(FxMath.sample(keys, -1), 1, "before")
		expect.near(FxMath.sample(keys, 0.125), 3, 1e-12, "mid first span")
		expect.near(FxMath.sample(keys, 0.625), 6, 1e-12, "mid second span")
		expect.equal(FxMath.sample(keys, 2), 7, "after")
		expect.equal(FxMath.grayShare(0), 0, "starts in colour")
		expect.near(FxMath.grayShare(0.075), 0.75, 1e-12, "Quad Out half way")
		expect.equal(FxMath.grayShare(0.15), 1, "grey at GrayTween")
		expect.equal(FxMath.grayShare(1), 1, "stays grey")
		expect.equal(FxMath.grayShare(0, true), 1, "release starts grey")
		expect.equal(FxMath.grayShare(0.15, true), 0, "back in colour")
		for _, fps in { 30, 60, 144 } do
			local last = -1
			for f = 0, math.ceil(0.2 * fps) do
				local g = FxMath.grayShare(f / fps)
				expect.truthy(g >= last, `monotone at {fps} fps`)
				expect.near(g + FxMath.grayShare(f / fps, true), 1, 1e-12, "out mirrors in")
				last = g
			end
		end
		Tune.withOverrides({ ["Anim.Fx.Stillpoint.GrayTween"] = 0 }, function()
			expect.equal(FxMath.grayShare(0), 1, "0 = the old snap")
		end)
	end)

	test("12. trailOn, chargeWriteDue, texturesReady", function()
		expect.truthy(not FxMath.trailOn(nil, 60), "no spike")
		expect.truthy(FxMath.trailOn(0, 60), "spike frame")
		expect.truthy(FxMath.trailOn(0.59, 30), "late in the window")
		expect.truthy(not FxMath.trailOn(0.6, 60), "window over")
		expect.truthy(not FxMath.trailOn(0.1, 20), "too slow (a tip / a stuffed ball)")
		expect.truthy(not FxMath.trailOn(-0.01, 60), "before the spike")
		expect.equal(FxMath.chargeWriteDue(nil, 3), true, "first write")
		expect.equal(FxMath.chargeWriteDue(3, 3.05), false, "too soon")
		expect.equal(FxMath.chargeWriteDue(3, 3.1), true, "1 / 10 s later")
		local writes, last = 0, nil :: number?
		for f = 0, math.floor(0.4 * 144) do
			local now = f / 144
			if FxMath.chargeWriteDue(last, now) then
				writes += 1
				last = now
			end
		end
		expect.truthy(writes <= 5, `<= 5 writes over the 0.4 s wind-up at 144 fps ({writes})`)
		-- T-194 part 4: all six textures are uploaded (Config.Anim.Fx.Textures), so both kinds play the pass-2 layers
		expect.truthy(FxMath.texturesReady("Spike"), "uploaded: the spike views play the textures")
		expect.truthy(FxMath.texturesReady("Stillpoint"), "uploaded: the Stillpoint views play the textures")
		expect.truthy(not FxMath.texturesReady("Dive"), "unknown kind")
		for key, id in FX.Textures do
			-- T-250: a pass-3 sheet may be "" until lane A uploads it, while its fallback is uploaded (row 14)
			local pending = id == "" and FX.TextureFallback[key] ~= nil
			expect.truthy(
				pending or (type(id) == "string" and string.match(id, "^rbxassetid://%d+$") ~= nil),
				`Textures.{key} is an rbxassetid ({tostring(id)})`
			)
		end
	end)
	test("13. T-196 chargeScale / contactCharge / mul / releasePlan", function()
		local CS = FX.Spike.ChargeScale
		expect.equal(CS.Min, 0.8, "Min 0.8 (the human's pick)")
		expect.equal(CS.Max, 1.15, "Max 1.15")
		expect.near(FxMath.chargeScale(0), 0.8, 1e-12, "charge 0")
		expect.near(FxMath.chargeScale(1), 1.15, 1e-12, "charge 1")
		expect.near(FxMath.chargeScale(0.5), 0.975, 1e-12, "charge 0.5")
		expect.near(FxMath.chargeScale(1.5), 1.15, 1e-12, "clamped high")
		expect.near(FxMath.chargeScale(-1), 0.8, 1e-12, "clamped low")
		expect.equal(FxMath.chargeScale(0 / 0), 0.8, "NaN -> Min (equal: expect.near passes NaN)")
		expect.equal(FxMath.chargeScale(nil), 0.8, "nil -> Min")
		local prev = -math.huge
		for i = 0, 20 do
			local s = FxMath.chargeScale(i / 20)
			expect.truthy(s >= prev - 1e-12, `monotone at {i / 20}`)
			prev = s
		end
		Tune.withOverrides(
			{ ["Anim.Fx.Spike.ChargeScale.Min"] = 0.5, ["Anim.Fx.Spike.ChargeScale.Max"] = 2 },
			function()
				expect.near(FxMath.chargeScale(0.5), 1.25, 1e-12, "the Tune knobs")
			end
		)
		local listed = {}
		for _, e in TuneList.Entries do
			listed[e.path] = true
		end
		for _, path in
			{
				"Anim.Fx.Spike.ChargeScale.Min",
				"Anim.Fx.Spike.ChargeScale.Max",
				"Anim.Fx.Stillpoint.ReleaseBurstScale",
			}
		do
			expect.truthy(listed[path], `{path} in TuneList`)
		end

		-- the charge the launch speed shows
		local aim = Vector3.new(1, -0.4, 0.2)
		for _, scale in { 1, 0.8 } do
			Tune.withOverrides({ ["Ball.TimeScale"] = scale }, function()
				for _, c in { 0, 0.3, 0.75, 1 } do
					local v = TouchMath.spikeVelocity(aim, c, 1)
					expect.near(FxMath.contactCharge(v), c, 1e-6, `charge {c} at TimeScale {scale}`)
				end
			end)
		end
		expect.truthy(
			FxMath.contactCharge(TouchMath.spikeVelocity(aim, 1, 0.8)) < 1,
			"a tired hitter's full charge reads lower"
		)
		expect.equal(FxMath.contactCharge(TouchMath.spikeVelocity(aim, 1, 1.3)), 1, "Zone power clamped at 1")
		expect.equal(FxMath.contactCharge(nil), 0, "no velocity")
		expect.equal(FxMath.contactCharge(Vector3.zero), 0, "no speed")

		-- mul: x BurstScale x distanceComp, every viewer
		local burst = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
		local lines = FxMath.layer("Spike", "ChargeLines") :: FxMath.Layer
		Tune.withOverrides({ ["Anim.Fx.Spike.BurstScale"] = 1.2 }, function()
			for _, own in { true, false } do
				expect.near(
					FxMath.sizeScale(burst, { own = own, dist = 18, mul = FxMath.chargeScale(1) }),
					1.2 * 1.4 * 1.15,
					1e-12,
					`full charge x BurstScale x comp (own {own})`
				)
				expect.near(
					FxMath.sizeScale(burst, { own = own, dist = 18, mul = FxMath.chargeScale(0.3) }),
					1.2 * 1.4 * (0.8 + 0.35 * 0.3),
					1e-12,
					`0.3 charge (own {own})`
				)
			end
		end)
		expect.equal(FxMath.sizeScale(burst, { own = true, dist = 8 }), 1, "no mul = 1")
		expect.equal(FxMath.sizeScale(burst, { own = true, dist = 8, mul = 0 / 0 }), 1, "NaN mul ignored")
		expect.equal(
			FxMath.sizeScale(lines, { own = false, charge = 1 }),
			2.1,
			"the wind-up rule is unchanged"
		)

		-- the release burst: burst + ring at 0, spike layers (spike colours)
		expect.equal(names(FxMath.releasePlan(OWN)), "ImpactBurst@0,ShockRing@0", "own")
		expect.equal(names(FxMath.releasePlan(REMOTE)), "ImpactBurst@0,ShockRing@0", "remote")
		expect.equal(
			names(FxMath.releasePlan({ own = true, impact = true, flash = true, quality = 2 })),
			"ImpactBurst@0",
			"low quality: burst only"
		)
		expect.equal(
			#FxMath.releasePlan({ own = true, impact = false, flash = true, quality = 10 }),
			0,
			"ImpactEffects off"
		)
		for _, e in FxMath.releasePlan(OWN) do
			expect.equal(e.layer, FxMath.layer("Spike", e.layer.Name), "the spike's own layer")
		end
		expect.equal(FX.Stillpoint.ReleaseBurstScale, 0.6, "ReleaseBurstScale 0.6")
		expect.equal(FxMath.releaseScale(), 0.6, "releaseScale")
	end)
	test("14. T-250 pass 3: texture fallback, screenAngle, burstRotation, the sharper shapes", function()
		-- the texture fallback: the pass-3 sheets play on the uploaded pass-2 sheets until A uploads them
		local burst = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
		local ring = FxMath.layer("Spike", "ShockRing") :: FxMath.Layer
		local floor = FxMath.layer("Spike", "FloorRing") :: FxMath.Layer
		local sparks = FxMath.layer("Spike", "Sparks") :: FxMath.Layer
		local ripple = FxMath.layer("Stillpoint", "SpRipple") :: FxMath.Layer
		expect.equal(burst.Texture, "ImpactNeedle", "the burst draws the needle sheet")
		expect.equal(ring.Texture, "ShockThin", "the ring draws the thin ring")
		expect.equal(floor.Texture, "ShockThin", "the floor ring draws the thin ring")
		expect.equal(ripple.Texture, "ShockRing", "Stillpoint keeps pass 2")
		expect.equal(FX.TextureFallback.ImpactNeedle, "ImpactBurst", "needles -> the pass-2 burst")
		expect.equal(FX.TextureFallback.ShockThin, "ShockRing", "thin ring -> the pass-2 ring")
		local tex = table.clone(FX.Textures)
		tex.ImpactNeedle, tex.ShockThin = "", ""
		expect.equal(FxMath.textureKey(burst, tex), "ImpactBurst", "not uploaded: the fallback")
		expect.equal(FxMath.textureKey(ring, tex), "ShockRing", "not uploaded: the fallback (ring)")
		expect.equal(FxMath.textureKey(ripple, tex), "ShockRing", "a pass-2 layer draws its own")
		expect.truthy(FxMath.texturesReady("Spike", tex), "never blank: the spike plays on the fallback")
		expect.equal(
			FxMath.textureKey(burst),
			FxMath.textureKey(burst, FX.Textures),
			"default = Config's Textures"
		)
		tex.ImpactNeedle = "rbxassetid://1"
		expect.equal(FxMath.textureKey(burst, tex), "ImpactNeedle", "uploaded: its own sheet")
		tex.ImpactNeedle, tex.ImpactBurst = "", ""
		expect.equal(FxMath.textureKey(burst, tex), nil, "neither uploaded: nothing")
		expect.truthy(not FxMath.texturesReady("Spike", tex), "then the views keep the puff")

		-- screenAngle: counter-clockwise degrees on this viewer's screen, screen-right 0
		local cam = CFrame.lookAt(Vector3.new(0, 0, -20), Vector3.zero) -- looking +Z: screen-right is world -X
		local o = Vector3.zero
		expect.near(
			FxMath.screenAngle(cam, o, Vector3.new(-60, 0, 0)) :: number,
			0,
			1e-4,
			"screen-right -> 0"
		)
		expect.near(FxMath.screenAngle(cam, o, Vector3.new(0, 60, 0)) :: number, 90, 1e-4, "screen-up -> 90")
		expect.near(
			math.abs(FxMath.screenAngle(cam, o, Vector3.new(60, 0, 0)) :: number),
			180,
			1e-4,
			"left -> 180"
		)
		expect.near(FxMath.screenAngle(cam, o, Vector3.new(0, -60, 0)) :: number, -90, 1e-4, "down -> -90")
		expect.near(FxMath.screenAngle(cam, o, Vector3.new(-30, -30, 0)) :: number, -45, 1e-4, "down-right")
		expect.equal(FxMath.screenAngle(cam, o, Vector3.new(0, 0, 60)), nil, "straight away from the viewer")
		expect.equal(FxMath.screenAngle(cam, o, nil), nil, "no v_out")
		expect.equal(FxMath.screenAngle(cam, o, Vector3.zero), nil, "no speed")
		expect.equal(
			FxMath.screenAngle(cam, Vector3.new(0, 0, -30), Vector3.new(0, 60, 0)),
			nil,
			"behind the camera"
		)
		-- perspective: a ball right of centre flying away from the viewer runs toward the centre (screen-left)
		local a = FxMath.screenAngle(cam, Vector3.new(-5, 0, 0), Vector3.new(0, 0, 60)) :: number
		expect.near(math.abs(a), 180, 1e-3, "away, right of centre -> toward the centre")
		-- an opponent sees the same ball the mirror way
		local opp = CFrame.lookAt(Vector3.new(0, 0, 20), Vector3.zero)
		expect.near(FxMath.screenAngle(opp, o, Vector3.new(-60, 0, 0)) :: number, 180, 1e-4, "per viewer")

		-- burstRotation: the angle in Rotation's sense +- the jitter; AxisSign -1 trails behind; others keep their range
		local sense = FX.RotationSense
		expect.equal(math.abs(sense), 1, "RotationSense is a sign")
		local r = FxMath.burstRotation(burst, 90)
		expect.near(r[1], sense * 90 - 12, 1e-9, "aimed lo")
		expect.near(r[2], sense * 90 + 12, 1e-9, "aimed hi")
		expect.equal(r[2] - r[1], 24, "+-12 deg of jitter")
		local behind = table.clone(burst)
		behind.AxisSign = -1
		local rb = FxMath.burstRotation(behind, 90)
		expect.near(rb[1], sense * 270 - 12, 1e-9, "AxisSign -1: the needles point back along the ball")
		local r0 = FxMath.burstRotation(burst, nil)
		expect.equal(r0[1], -12, "no direction on screen: the jitter around 0")
		expect.equal(r0[2], 12, "no direction on screen: the jitter around 0 (hi)")
		local rr = FxMath.burstRotation(ring, 37)
		expect.equal(rr[1], 0, "the ring is not aimed")
		expect.equal(rr[2], 360, "the ring keeps 0..360")
		local rn = FxMath.burstRotation(burst, 0 / 0)
		expect.equal(rn[1], -12, "NaN angle -> unaimed")

		-- sharper: the burst starts near its peak, peaks by 12 % of its life, then shrinks (pass 2 grew all its life)
		local peak, peakAt = 0, 0
		for _, k in burst.Size do
			if k[2] > peak then
				peak, peakAt = k[2], k[1]
			end
		end
		expect.truthy(peakAt <= 0.12 + 1e-9, `peaks by 12 % ({peakAt})`)
		expect.truthy(burst.Size[1][2] >= 0.9 * peak, "starts at >= 90 % of the peak")
		expect.truthy(burst.Size[#burst.Size][2] < peak, "shrinks after the peak")
		expect.truthy(peak <= 5.5 + 1e-9, `the peak is 5.5 studs at most ({peak})`)
		-- needles, not squares: thin, squashed, mixed lifetimes, a forward cone around v_out
		expect.equal(sparks.Orientation, "VelocityParallel", "sparks stretch along their flight")
		for _, k in sparks.Size do
			expect.truthy(k[2] <= 0.35 + 1e-9, `spark size {k[2]} <= 0.35`)
		end
		for _, k in sparks.Squash :: { FxMath.Key } do
			expect.truthy(k[2] >= 3 - 1e-9, `spark squash {k[2]} >= 3`)
		end
		local lo, hi = FxMath.lifetimeRange(sparks)
		expect.truthy(lo < hi, "mixed spark lifetimes")
		expect.near(FxMath.lifetimeRange(burst), 0.22, 1e-12, "a layer without a range: lifetime both ends")
		local spread = sparks.SpreadDeg :: { number }
		expect.truthy(
			spread[1] > 0 and spread[2] <= 35,
			"a forward cone (8..35 deg), off the ball's own line"
		)
		local v = Vector3.new(0.2, -0.5, 1)
		for i, d in FxMath.sparkDirs(v, 5, spread[1], spread[2]) do
			local ang = math.deg(math.acos(math.clamp(d:Dot(v.Unit), -1, 1)))
			expect.truthy(ang >= 8 - 1e-3 and ang <= 35 + 1e-3, `spark {i} {ang} deg off v_out`)
		end
		-- T-256 part C item 3: LightEmission > 0 only on the small hot pieces (cores, sparks, the wind-up); bodies 0
		local hot = { ImpactCore = true, Sparks = true, ChargeLines = true, ChargeCore = true }
		for _, l in FxMath.layers("Spike") do
			if not hot[l.Name] then
				expect.equal(l.LightEmission, 0, `{l.Name}: a body, alpha-blended`)
			end
		end
	end)

	test("15. A-269: every floor-flat layer draws above the floor (ZOffset >= 0)", function()
		-- Q-212's Studio A/B: a quad lying flat 0.05 studs above the floor with a negative ZOffset is pushed under the
		-- floor and vanishes (0 draws, -0.5 / -1 don't). Rule: Anchor Floor / TorsoFloor + VelocityPerpendicular (flat on
		-- the floor) => ZOffset >= 0, on every recipe layer, every Sheets.Look merge (own + remote) and the take-off view.
		local function floorFlat(l: FxMath.Layer): boolean
			return (l.Anchor == "Floor" or l.Anchor == "TorsoFloor")
				and l.Orientation == "VelocityPerpendicular"
		end
		local checked: { [string]: boolean } = {}
		local function check(l: FxMath.Layer, label: string)
			if floorFlat(l) then
				checked[l.Name] = true
				expect.truthy(l.ZOffset >= 0, `{label}: floor-flat, ZOffset {l.ZOffset} >= 0`)
			end
		end
		for kind in FX.Layers do
			for _, l in FxMath.layers(kind) do
				check(l, `{kind}.{l.Name}`)
				for rows in FX.Sheets.Look do
					for _, own in { true, false } do
						check(FxMath.touchLook(rows, l, own), `Look.{rows}.{l.Name} ({kind}, own {own})`)
					end
				end
			end
		end
		-- the take-off view's layer (SpikeFxModel.takeoffView: the base layer through Look.Takeoff)
		local base = FxMath.layer("Spike", FX.Takeoff.Layer) :: FxMath.Layer
		for _, own in { true, false } do
			local l = FxMath.touchLook("Takeoff", base, own)
			expect.truthy(floorFlat(l), `take-off look (own {own}) is floor-flat`)
			check(l, `take-off (own {own})`)
		end
		-- the rule reached the three A-269 names: the spike floor ring (and the take-off), the Stillpoint floor ring
		expect.truthy(checked.FloorRing == true, "the spike floor ring is checked")
		expect.truthy(checked.SpFloor == true, "the Stillpoint floor ring is checked")
		expect.equal((FxMath.layer("Spike", "FloorRing") :: any).ZOffset, 0, "Spike.FloorRing ZOffset 0")
		expect.equal(
			(FxMath.layer("Stillpoint", "SpFloor") :: any).ZOffset,
			0,
			"Stillpoint.SpFloor ZOffset 0"
		)
	end)
	test(
		"16. A-273 / A-275: floor-flat rings look DOWN with EmissionDirection Back (FxMath.emitFace), the floor dust UP"
			.. " Front, every other layer Front, and no ring visibly sinks",
		function()
			-- Q-213's probe: a VelocityPerpendicular particle shows only the face against its velocity, so a ring lying on the
			-- floor must move down (-Y) to face the camera above. Rule on every recipe layer, every Sheets.Look merge (own +
			-- remote) and the take-off view: Along "Up" + VelocityPerpendicular => emitDir.Y < 0 and Speed max <= 0.05; any
			-- other Along "Up" layer (the dive's FacingCamera dust) => emitDir.Y > 0 (it flies up and out, never into the floor).
			local rings: { [string]: boolean } = {}
			local others: { [string]: boolean } = {}
			local backs: { [string]: boolean } = {}
			local function check(l: FxMath.Layer, label: string)
				-- A-275 (Q-216's probe): Back exactly for Along "Up" + VelocityPerpendicular, Front for every other layer
				local flat = l.Along == "Up" and l.Orientation == "VelocityPerpendicular"
				expect.equal(FxMath.emitFace(l), if flat then "Back" else "Front", `{label}: emitFace`)
				if flat then
					backs[l.Name] = true
				end
				if l.Along ~= "Up" then
					return
				end
				local d = FxMath.emitDir(l, Vector3.new(0.3, -0.4, 1), false)
				expect.near(d.Magnitude, 1, 1e-9, `{label}: emitDir is a unit vector`)
				if l.Orientation == "VelocityPerpendicular" then
					rings[l.Name] = true
					expect.truthy(d.Y < 0, `{label}: floor-flat ring emits down (Y {d.Y})`)
					local speed = l.Speed or { 0, 0 }
					expect.truthy(
						speed[2] <= 0.05,
						`{label}: ring Speed max {speed[2]} <= 0.05 (must not visibly sink)`
					)
				else
					others[l.Name] = true
					expect.truthy(d.Y > 0, `{label}: {l.Orientation} floor layer flies up (Y {d.Y})`)
				end
			end
			for kind in FX.Layers do
				for _, l in FxMath.layers(kind) do
					check(l, `{kind}.{l.Name}`)
					for rows in FX.Sheets.Look do
						for _, own in { true, false } do
							check(FxMath.touchLook(rows, l, own), `Look.{rows}.{l.Name} ({kind}, own {own})`)
						end
					end
				end
			end
			local base = FxMath.layer("Spike", FX.Takeoff.Layer) :: FxMath.Layer
			for _, own in { true, false } do
				local l = FxMath.touchLook("Takeoff", base, own)
				expect.equal(l.Along, "Up", `take-off look (own {own}) lies on the floor`)
				check(l, `take-off (own {own})`)
			end
			expect.truthy(rings.FloorRing == true, "the spike floor ring (and the take-off) is checked")
			expect.truthy(rings.SpFloor == true, "the Stillpoint floor ring is checked")
			expect.truthy(others.Dust == true, "the dive's floor dust is checked")
			-- A-275: the pick ripple (SpFloor's copy) is the fourth floor-flat layer
			local pick = StillpointFxModel.pickLayer()
			check(pick, "Stillpoint pick ripple")
			expect.equal(FxMath.emitFace(pick), "Back", "the pick ripple emits Back")
			local backList: { string } = {}
			for name in backs do
				table.insert(backList, name)
			end
			table.sort(backList)
			expect.equal(
				table.concat(backList, ","),
				"FloorRing,SpFloor,SpPick",
				"Back on exactly the floor-flat layers (spike floor ring = the take-off swirl's base, SpFloor, the pick)"
			)
			expect.equal(
				FxMath.emitFace(FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer),
				"Front",
				"burst Front"
			)
			-- the other branches: a net shape along the net's normal (even for a floor layer), v_out, +Y without one
			local ring = FxMath.layer("Spike", "FloorRing") :: FxMath.Layer
			expect.equal(FxMath.emitDir(ring, nil, true), Vector3.xAxis, "a net shape emits along +X")
			local burst = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
			expect.truthy(burst.Along ~= "Up", "ImpactBurst is not a floor layer")
			local v = Vector3.new(3, -4, 0)
			expect.truthy(
				(FxMath.emitDir(burst, v, false) - v.Unit).Magnitude < 1e-9,
				"a contact layer emits along v_out"
			)
			expect.equal(FxMath.emitDir(burst, nil, false), Vector3.yAxis, "no v_out: +Y")
			expect.equal(FxMath.emitDir(burst, Vector3.zero, false), Vector3.yAxis, "zero v_out: +Y")
			-- wiring: both controllers aim their emitters through FxMath.emitDir (no inline +Y for floor layers left)
			for _, path in
				{ "src/client/Controllers/SpikeFx.luau", "src/client/Controllers/StillpointFx.luau" }
			do
				local src = fs.readFile(path):gsub("\r", "")
				expect.truthy(src:find("FxMath.emitDir(", 1, true) ~= nil, `{path} calls FxMath.emitDir`)
				expect.truthy(
					src:find("at + Vector3.yAxis", 1, true) == nil
						and src:find('"Up" then Vector3.yAxis', 1, true) == nil,
					`{path}: no inline +Y for a floor layer`
				)
			end
		end
	)
	test(
		"16b. A-275: the face is written on every emit, so a pooled emitter never keeps a floor ring's Back",
		function()
			local NORMAL = { Front = "Front", Back = "Back" } -- stands in for Enum.NormalId
			local ring = FxMath.layer("Spike", "FloorRing") :: FxMath.Layer
			local burst = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
			-- one pooled rig: the attachment's emitter + two spark children, all built Front
			local pool = {
				{ EmissionDirection = "Front" },
				{ EmissionDirection = "Front" },
				{ EmissionDirection = "Front" },
			}
			FxMath.applyFace(pool, ring, NORMAL)
			for i, e in pool do
				expect.equal(e.EmissionDirection, "Back", `floor-ring emit: emitter {i} Back`)
			end
			FxMath.applyFace(pool, burst, NORMAL)
			for i, e in pool do
				expect.equal(
					e.EmissionDirection,
					"Front",
					`burst emit on the same pool: emitter {i} back to Front`
				)
			end
			FxMath.applyFace(pool, StillpointFxModel.pickLayer(), NORMAL)
			expect.equal(pool[1].EmissionDirection, "Back", "the pick ripple then Back again")
			-- wiring: both controllers write the face per emit, inside the emit path (SpikeFx.place, StillpointFx.play)
			for path, fn in
				{
					["src/client/Controllers/SpikeFx.luau"] = "local function place(",
					["src/client/Controllers/StillpointFx.luau"] = "local function play(",
				}
			do
				local src = fs.readFile(path):gsub("\r", "")
				local at = src:find(fn, 1, true)
				expect.truthy(at ~= nil, `{path} has {fn}`)
				local body = src:sub(at :: number, (src:find("\nend\n", at :: number, true) or #src))
				expect.truthy(
					body:find("FxMath.applyFace(", 1, true) ~= nil,
					`{path}: {fn}...) writes the face on every emit (FxMath.applyFace)`
				)
			end
		end
	)

	test(
		"17. A-270 / T-270: sense +1 on A's 12 directions, the camera-facing gate, radial head-on, ahead / back",
		function()
			-- A-270 (1): Rotation is counter-clockwise on screen (T-265 A 6d71294e); the drawn long axis of a sheet whose
			-- cell +x is the ball out (needle, stars 12 / 13: their Rotation ranges are symmetric) is the range's middle
			expect.equal(FX.RotationSense, 1, "A-270: sense +1")
			local function wrap(a: number): number
				return (a + 180) % 360 - 180
			end
			local burst = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
			local star13 = FxMath.touchLook("Spike", burst, true)
			local MEASURED =
				{ -79.3, 178.1, 1.9, 43.0, 90.0, -15.1, 174.1, 10.5, -28.3, -161.3, -18.7, -69.1 }
			for _, l in { burst, star13 } do
				expect.near(
					l.Rotation[1] + l.Rotation[2],
					0,
					1e-9,
					`{l.Name}: symmetric jitter (cell +x = ball out)`
				)
				for _, ang in MEASURED do
					local r = FxMath.burstRotation(l, ang, 1)
					local drawn = (r[1] + r[2]) / 2 -- counter-clockwise (sense +1 measured)
					expect.truthy(
						math.abs(wrap(drawn - ang)) <= 15,
						`{l.Name} @ {ang}: drawn {drawn} within 15 deg`
					)
				end
			end
			-- A-270 (3): a VOut quad that is not camera-facing keeps its own range (a ring turns around v_out in its plane)
			local ring = table.clone(FxMath.layer("Spike", "ShockRing") :: FxMath.Layer) :: any
			ring.RotationFrame = "VOut"
			ring.Rotation = { 0, 360 }
			for _, ang in MEASURED do
				local r = FxMath.burstRotation(ring, ang, 1)
				expect.truthy(r[1] == 0 and r[2] == 360, `VelocityPerpendicular ring @ {ang}: its own range`)
			end
			-- T-270: screenAcross = |(d . right, d . up)| (1 side-on, 0 at / away from the camera)
			local cam = CFrame.lookAt(Vector3.new(0, 5, 0), Vector3.new(0, 5, -10))
			expect.near(FxMath.screenAcross(cam, Vector3.new(1, 0, 0)) :: number, 1, 1e-6, "side-on 1")
			expect.near(FxMath.screenAcross(cam, Vector3.new(0, 0, 3)) :: number, 0, 1e-9, "at the camera 0")
			expect.near(FxMath.screenAcross(cam, Vector3.new(0, 0, -3)) :: number, 0, 1e-9, "away 0")
			expect.near(
				FxMath.screenAcross(cam, Vector3.new(0, 1, -1)) :: number,
				math.sqrt(0.5),
				1e-6,
				"45 deg"
			)
			expect.equal(FxMath.screenAcross(cam, nil), nil, "no v_out: nil")
			expect.equal(FxMath.screenAcross(cam, Vector3.zero), nil, "zero v_out: nil")
			-- radial head-on on Radial layers only, at < HeadOnAcross (0.35); nil / NaN across = aimed as before
			expect.equal(FX.HeadOnAcross, 0.35, "N13 HEADON 0.35")
			for _, c in { { 0, true }, { 0.34, true }, { 0.35, false }, { 0.9, false } } do
				local r = FxMath.burstRotation(star13, 40, c[1])
				local radial = r[1] == 0 and r[2] == 360
				expect.equal(radial, c[2], `star 13 across {c[1]}: radial {c[2]}`)
			end
			local nr = FxMath.burstRotation(star13, 40, nil)
			expect.near(nr[1], 26, 1e-9, "across nil: aimed")
			local nn = FxMath.burstRotation(star13, 40, 0 / 0)
			expect.near(nn[1], 26, 1e-9, "across NaN: aimed")
			local plain = FxMath.burstRotation(burst, 40, 0)
			expect.near(plain[1], 40 + burst.Rotation[1], 1e-9, "a non-Radial layer stays aimed head-on")
			-- a negative BackOut Offset sits ahead along v_out (N13's star 2.7 in front of the contact)
			local c0, vo = Vector3.new(2, 9, -3), Vector3.new(0.6, -0.8, 0)
			expect.near(
				(FxMath.anchorPos(star13, c0, vo, 0) - (c0 + vo.Unit * 2.7)).Magnitude,
				0,
				1e-6,
				"2.7 ahead"
			)
			-- Back: emitted along -v_out (the N13 ink); a layer without it along v_out
			local back = table.clone(burst) :: any
			back.Back = true
			expect.near((FxMath.emitDir(back, vo, false) + vo.Unit).Magnitude, 0, 1e-9, "Back: -v_out")
			expect.near((FxMath.emitDir(burst, vo, false) - vo.Unit).Magnitude, 0, 1e-9, "default: v_out")
			expect.near(
				(FxMath.emitDir(back, vo, true) - Vector3.xAxis).Magnitude,
				0,
				1e-9,
				"a net shape wins"
			)
		end
	)
end
