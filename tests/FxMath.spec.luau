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

local fs = require("@lune/fs")
local serde = require("@lune/serde")

local Config = require("../src/shared/Config")
local FxMath = require("../src/shared/FxMath")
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
		local recipe = serde.decode("json", fs.readFile("docs/art/vfx/pass2/recipe.json"))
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
				expect.near(l.LightEmission, r.light_emission, 1e-9, `{n} light_emission`)
				expect.near(l.ZOffset, r.zoffset, 1e-9, `{n} zoffset`)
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
		expect.near(FxMath.distanceComp(18), 1.5, 1e-12, "linear")
		expect.near(FxMath.distanceComp(24), 2, 1e-12, "at Max")
		expect.equal(FxMath.distanceComp(40), 2, "capped")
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
		expect.equal(FxMath.zOffset(floor, true), -1, "the floor ring has no aligned variant")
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
		expect.near(FxMath.sizeScale(burst, { own = false, dist = 30 }), 2, 1e-12, "far burst x Max")
		expect.equal(
			FxMath.sizeScale(floor, { own = false, dist = 30 }),
			1,
			"the floor ring isn't compensated"
		)
		Tune.withOverrides(
			{ ["Anim.Fx.Spike.BurstScale"] = 1.2, ["Anim.Fx.Stillpoint.RippleScale"] = 0.5 },
			function()
				expect.near(
					FxMath.sizeScale(burst, { own = true, dist = 18 }),
					1.8,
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
			"ImpactCore@0,Sparks@0,ImpactBurst@0.03,ShockRing@0.03,FloorRing@0.03",
			"own spike"
		)
		expect.equal(
			names(FxMath.plan("Spike", REMOTE)),
			"Sparks@0,ImpactBurst@0.03,ShockRing@0.03,FloorRing@0.03",
			"remote: no white core"
		)
		expect.equal(
			names(FxMath.plan("Spike", { own = true, impact = true, flash = false, quality = 10 })),
			"Sparks@0,ImpactBurst@0.03,ShockRing@0.03,FloorRing@0.03",
			"Flash effects off"
		)
		expect.equal(
			names(FxMath.plan("Spike", { own = true, impact = true, flash = true, quality = 3 })),
			"ImpactCore@0,ImpactBurst@0.03",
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
		-- the ball has left before the burst / rings: nothing big starts at the contact
		for _, e in FxMath.plan("Spike", OWN) do
			if e.layer.Name ~= "ImpactCore" and e.layer.Name ~= "Sparks" then
				expect.truthy(e.at >= 0.03 - 1e-9, `{e.layer.Name} starts at 0.03`)
			end
		end
		expect.near(FxMath.endTime(FxMath.plan("Spike", OWN)), 0.33, 1e-9, "spike end")
		-- the 3-frame core: gone after 3 frames at 60 fps
		expect.near((FxMath.layer("Spike", "ImpactCore") :: any).Lifetime, 3 / 60, 0.0005, "core 3 frames")
		-- a frame exactly on an emit time fires it on that frame, not the next one too
		local plan = FxMath.plan("Spike", OWN)
		expect.equal(#FxMath.due(plan, 0.02, 0.03), 3, "boundary frame fires the 0.03 emits")
		expect.equal(#FxMath.due(plan, 0.03, 0.04), 0, "and the next frame doesn't again")
		expect.equal(#FxMath.due(plan, nil, 0), 2, "the contact frame: core + sparks")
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
		expect.equal(FxMath.aliveAt(FxMath.plan("Spike", OWN), 0.035), 9, "own peak 9")
		expect.equal(FxMath.windupPeak(OWN), 4, "wind-up: 3 lines (10/s x 0.27 s) + 1 core")
		local sp = FxMath.plan("Stillpoint", OWN)
		expect.equal(FxMath.aliveAt(sp, 0.01), 4, "Stillpoint 4")
	end)

	test("8. Spike.Life scales the fading layers", function()
		local burst = FxMath.layer("Spike", "ImpactBurst") :: FxMath.Layer
		local ring = FxMath.layer("Spike", "ShockRing") :: FxMath.Layer
		local core = FxMath.layer("Spike", "ImpactCore") :: FxMath.Layer
		local sp = FxMath.layer("Stillpoint", "SpRipple") :: FxMath.Layer
		expect.near(FxMath.lifetime(burst), 0.3, 1e-12, "default")
		Tune.withOverrides({ ["Anim.Fx.Spike.Life"] = 0.2 }, function()
			expect.near(FxMath.lifetime(burst), 0.2, 1e-12, "burst = Life")
			expect.near(FxMath.lifetime(ring), 0.18, 1e-12, "ring keeps its ratio")
			expect.near(FxMath.lifetime(core), 0.05, 1e-12, "the core keeps 3 frames")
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
		expect.near((p - contact).Magnitude, 0.9, 1e-5, "Offset 0.9 (Vector3 is float32)")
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
			expect.truthy(
				type(id) == "string" and string.match(id, "^rbxassetid://%d+$") ~= nil,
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
					1.2 * 1.5 * 1.15,
					1e-12,
					`full charge x BurstScale x comp (own {own})`
				)
				expect.near(
					FxMath.sizeScale(burst, { own = own, dist = 18, mul = FxMath.chargeScale(0.3) }),
					1.2 * 1.5 * (0.8 + 0.35 * 0.3),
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
end
