--!strict
-- T-111 part 1b (human 10:14 PM Nov 28: "also add whether to choose sphere or square (i can reshape into rectangle)"):
-- every hitbox is a Box or a Sphere by its discrete `<kind>.Shape` TUNE, through one shape-aware hit test
-- (TouchMath.hitShape + segmentHitsShape). Rows: the TUNE listing and defaults; the default shapes are the old boxes /
-- spike sphere bit for bit and every sweep gives the old fraction; the box <-> sphere switch per kind (a point inside
-- the sphere but outside the box hits only as a Sphere, and the reverse); the sphere's tangent edge +- tol; a sweep
-- that crosses a sphere between frames (both ends outside); the block's lean / top / wipe band with a Sphere; the
-- editor drags follow the live shape.

local Config = require("../src/shared/Config")
local HitboxEdit = require("../src/shared/HitboxEdit")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local TuneList = require("../src/shared/TuneList")
local expect = require("./expect")

type Kind = TouchMath.HitKind

local ROOTS = {
	CFrame.lookAt(Vector3.new(-1, 5, 0), Vector3.new(0, 5, 0)),
	CFrame.new(Vector3.new(-7.3, 4.25, 3.1)) * CFrame.Angles(0, math.rad(37), 0),
	CFrame.lookAt(Vector3.new(2, 3, 4), Vector3.new(2, 3, -4)),
}
local KINDS: { Kind } = { "Receive", "Set", "Block", "Dive", "Spike" }
local BALL_R = Config.Ball.Diameter / 2

-- The inflate each kind's sweep adds (Set / Spike test the ball centre; the rest add the ball radius) at tolerance 0.
-- Set / Spike test the ball centre, grown by TouchMath.touchGrowth (T-141 / A-140: (Diameter - TouchRefDiameter) / 2);
-- the rest add the ball radius.
local function inflateOf(kind: Kind, tol: number): number
	return if kind == "Set" or kind == "Spike" then TouchMath.touchGrowth() + tol else BALL_R + tol
end

local function sweep(
	kind: Kind,
	a: Vector3,
	b: Vector3,
	root: CFrame,
	mult: number,
	tol: number,
	lean: number?
): number?
	if kind == "Receive" then
		return TouchMath.receiveSweepFraction(a, b, root, mult, tol)
	elseif kind == "Set" then
		return TouchMath.setSweepFraction(a, b, root, mult, tol)
	elseif kind == "Block" then
		return TouchMath.blockSweepFraction(a, b, root, mult, tol, lean)
	elseif kind == "Dive" then
		return TouchMath.diveSweepFraction(a, b, root, mult, tol)
	end
	return TouchMath.spikeSweepFraction(a, b, root, mult, tol)
end

local function hit(kind: Kind, p: Vector3, root: CFrame): boolean
	return sweep(kind, p, p, root, 1, 0) ~= nil
end

-- The pre-T-111-part-1b sweep: the box functions + segmentHitsBox, the spike's spikeHand + segmentHitsSphere.
local function oldSweep(
	kind: Kind,
	a: Vector3,
	b: Vector3,
	root: CFrame,
	mult: number,
	tol: number,
	lean: number?
): number?
	if kind == "Spike" then
		local c, r = TouchMath.spikeHand(root, mult)
		return TouchMath.segmentHitsSphere(a, b, c, r + inflateOf(kind, tol))
	end
	local cf, size
	if kind == "Receive" then
		cf, size = TouchMath.receiveBox(root, mult)
	elseif kind == "Set" then
		cf, size = TouchMath.setBox(root, mult)
	elseif kind == "Block" then
		cf, size = TouchMath.blockBox(root, mult, lean)
	else
		cf, size = TouchMath.diveBox(root, mult)
	end
	return TouchMath.segmentHitsBox(a, b, cf, size, inflateOf(kind, tol))
end

local function sameCFrame(got: CFrame, want: CFrame, label: string)
	local g, w = { got:GetComponents() }, { want:GetComponents() }
	for i = 1, 12 do
		expect.equal(g[i], w[i], `{label}: component {i}`)
	end
end

local function entryOf(path: string): TuneList.Entry?
	for _, e in TuneList.Entries do
		if e.path == path then
			return e
		end
	end
	return nil
end

-- Deterministic LCG in [0, 1).
local function rng(seed: number): () -> number
	local s = seed
	return function()
		s = (s * 1103515245 + 12345) % 2147483648
		return s / 2147483648
	end
end

return function(test)
	test(
		"Shape / Radius / spike BoxSize TUNEs: listed in Hitboxes, discrete shape, defaults = today's shapes",
		function()
			for _, kind in KINDS do
				local e = entryOf(`{kind}.Shape`) :: TuneList.Entry
				expect.truthy(e ~= nil, `{kind}.Shape listed`)
				expect.equal(e.group, "Hitboxes", `{kind}.Shape group`)
				expect.equal(e.step, 1, `{kind}.Shape step (discrete)`)
				expect.equal(e.min, 0, `{kind}.Shape min`)
				expect.equal(e.max, 1, `{kind}.Shape max`)
				expect.equal(
					TuneList.defaultOf(`{kind}.Shape`),
					if kind == "Spike" then 1 else 0,
					`{kind} default`
				)
				expect.equal(TouchMath.shapeIsSphere(kind), kind == "Spike", `{kind} default shape`)
			end
			-- Sphere radius default = half the box's largest side (T-111 2b's carry-over rule).
			local largest: { [string]: number } = {
				Receive = math.max(
					Config.Receive.BoxSize.Width,
					Config.Receive.BoxSize.Thickness,
					Config.Receive.BoxSize.Length
				),
				Set = math.max(Config.Set.BoxSize.Width, Config.Set.BoxSize.Height, Config.Set.BoxSize.Depth),
				-- T-127: the human's export changed only the Block box (Width 5.8, Height 6.8, BoxUp 0.2), not
				-- Block.Radius, so the Sphere keeps the carry-over of the pre-T-127 box (4.6 x 3 x 1.2: largest 4.6 -> 2.3).
				-- Re-pin here if the human (or the Architect) moves Block.Radius onto the new box.
				Block = math.max(4.6, 3, 1.2),
				Dive = math.max(
					Config.Dive.BoxSize.Width,
					Config.Dive.BoxSize.Height,
					Config.Dive.BoxSize.Length
				),
			}
			for kind, side in largest do
				local e = entryOf(`{kind}.Radius`) :: TuneList.Entry
				expect.truthy(
					e ~= nil and e.group == "Hitboxes" and e.step == 0.05 and e.min > 0,
					`{kind}.Radius listed`
				)
				expect.equal(TuneList.defaultOf(`{kind}.Radius`), side / 2, `{kind}.Radius default`)
			end
			expect.equal(entryOf("Spike.Radius"), nil, "the spike keeps HitboxRadius")
			-- The spike's Box default = a cube of the sphere's diameter.
			for _, axis in { "Width", "Height", "Depth" } do
				local path = `Spike.BoxSize.{axis}`
				local e = entryOf(path) :: TuneList.Entry
				expect.truthy(
					e ~= nil and e.group == "Hitboxes" and e.step == 0.05 and e.min > 0,
					`{path} listed`
				)
				expect.equal(TuneList.defaultOf(path), 2 * Config.Spike.HitboxRadius, `{path} default`)
			end
		end
	)

	test(
		"defaults are bit-identical: hitShape = the box functions / spikeHand, every sweep = the old fraction",
		function()
			Tune.resetAll()
			for ri, root in ROOTS do
				for _, mult in { 1, 1.15 } do
					local label = `root {ri} x{mult}`
					for _, kind in { "Receive", "Set", "Dive" } :: { Kind } do
						local shape = TouchMath.hitShape(kind, root, mult)
						local cf, size
						if kind == "Receive" then
							cf, size = TouchMath.receiveBox(root, mult)
						elseif kind == "Set" then
							cf, size = TouchMath.setBox(root, mult)
						else
							cf, size = TouchMath.diveBox(root, mult)
						end
						expect.equal(shape.sphere, false, `{kind} {label} is a Box`)
						sameCFrame(shape.cframe, cf, `{kind} {label}`)
						expect.equal(shape.size, size, `{kind} size {label}`)
					end
					for _, lean in { nil :: number?, 0, -1, 1 } do
						local shape = TouchMath.hitShape("Block", root, mult, lean)
						local cf, size = TouchMath.blockBox(root, mult, lean)
						sameCFrame(shape.cframe, cf, `block lean {lean} {label}`)
						expect.equal(shape.size, size, `block size {label}`)
					end
					local spike = TouchMath.hitShape("Spike", root, mult)
					local c, r = TouchMath.spikeHand(root, mult)
					expect.equal(spike.sphere, true, `spike {label} is a Sphere`)
					expect.equal(spike.centre, c, `spike centre {label}`)
					expect.equal(spike.radius, r, `spike radius {label}`)
				end
			end
			-- 400 random segments around each root, every kind, two tolerances: the same fraction (== or both nil).
			local rand = rng(1111)
			local n, hits = 0, 0
			for _, root in ROOTS do
				for _ = 1, 400 do
					local a = root.Position + Vector3.new(rand() * 16 - 8, rand() * 12 - 5, rand() * 16 - 8)
					local b = a + Vector3.new(rand() * 6 - 3, rand() * 6 - 3, rand() * 6 - 3)
					for _, kind in KINDS do
						for _, tol in { 0, Config.Net.HitTolerance } do
							local lean = if kind == "Block" then math.floor(rand() * 3) - 1 else nil
							local got = sweep(kind, a, b, root, 1.15, tol, lean)
							local want = oldSweep(kind, a, b, root, 1.15, tol, lean)
							expect.equal(got, want, `{kind} tol {tol} segment {a} -> {b}`)
							n += 1
							if got then
								hits += 1
							end
						end
					end
				end
			end
			expect.truthy(hits > n / 10 and hits < n * 9 / 10, `a mix of hits and misses ({hits} / {n})`)
			-- blockTopY and the wipe band are unchanged at the default Box (the T-109 formula).
			for _, lean in { 0, -1, 1 } do
				local cf, size = TouchMath.blockBox(ROOTS[2], 1, lean)
				expect.equal(
					TouchMath.blockTopY(ROOTS[2], 1, lean),
					if lean == 0
						then cf.Position.Y + size.Y / 2
						else cf.Position.Y + math.abs(cf.UpVector.Y) * size.Y / 2 + math.abs(
							cf.RightVector.Y
						) * size.X / 2,
					`blockTopY lean {lean}`
				)
			end
		end
	)

	test(
		"box <-> sphere switch, every kind: inside the sphere but outside the box hits only as a Sphere, and the reverse",
		function()
			Tune.resetAll()
			local root = ROOTS[2]
			for _, kind in KINDS do
				local radiusKey = if kind == "Spike" then "Spike.HitboxRadius" else `{kind}.Radius`
				local inflate = inflateOf(kind, 0)
				-- A: a big sphere (6) around a box whose up extent is small; the point sits just above the box's top face.
				local overrides: { [string]: number } = { [radiusKey] = 6 }
				if kind == "Spike" then
					overrides["Spike.BoxSize.Height"] = 1
				end
				Tune.withOverrides(overrides, function()
					local boxShape =
						Tune.withOverrides({ [`{kind}.Shape`] = 0 }, TouchMath.hitShape, kind, root, 1)
					local up = boxShape.cframe.UpVector
					local p = boxShape.centre + up * (boxShape.size.Y / 2 + inflate + 0.3)
					expect.truthy(
						(p - boxShape.centre).Magnitude < 6,
						`{kind}: the point is inside the sphere`
					)
					expect.equal(
						Tune.withOverrides({ [`{kind}.Shape`] = 0 }, hit, kind, p, root),
						false,
						`{kind} Box misses A`
					)
					expect.equal(
						Tune.withOverrides({ [`{kind}.Shape`] = 1 }, hit, kind, p, root),
						true,
						`{kind} Sphere hits A`
					)
				end)
				-- B: a small sphere (0.3) inside the box; the point is near a box corner, far from the centre.
				Tune.withOverrides({ [radiusKey] = 0.3 }, function()
					local boxShape =
						Tune.withOverrides({ [`{kind}.Shape`] = 0 }, TouchMath.hitShape, kind, root, 1)
					local p = boxShape.cframe:PointToWorldSpace(boxShape.size / 2 * 0.9)
					expect.truthy(
						(p - boxShape.centre).Magnitude > 0.3 + inflate,
						`{kind}: the corner is outside the sphere`
					)
					expect.equal(
						Tune.withOverrides({ [`{kind}.Shape`] = 0 }, hit, kind, p, root),
						true,
						`{kind} Box hits B`
					)
					expect.equal(
						Tune.withOverrides({ [`{kind}.Shape`] = 1 }, hit, kind, p, root),
						false,
						`{kind} Sphere misses B`
					)
				end)
				-- The sphere keeps the box's centre (the offsets apply to both shapes) and scales with the Zone multiplier.
				Tune.withOverrides({ [`{kind}.Shape`] = 1, [radiusKey] = 2 }, function()
					local s = TouchMath.hitShape(kind, root, 1.5)
					local b =
						Tune.withOverrides({ [`{kind}.Shape`] = 0 }, TouchMath.hitShape, kind, root, 1.5)
					expect.equal(s.sphere, true, `{kind} sphere`)
					expect.vecNear(s.centre, b.centre, 1e-9, `{kind} sphere centre = box centre`)
					expect.near(s.radius, 3, 1e-9, `{kind} radius x Zone`)
					expect.equal(s.size, Vector3.one * 6, `{kind} drawn cube = the diameter`)
				end)
			end
			Tune.resetAll()
		end
	)

	test("sphere tangent edge +- tol, and a sweep that crosses a sphere between frames", function()
		Tune.resetAll()
		local root = ROOTS[1]
		for _, kind in { "Set", "Block", "Receive" } :: { Kind } do
			Tune.withOverrides({ [`{kind}.Shape`] = 1, [`{kind}.Radius`] = 2 }, function()
				local s = TouchMath.hitShape(kind, root, 1)
				for _, tol in { 0, 0.3 } do
					local reach = 2 + inflateOf(kind, tol)
					for _, dir in { Vector3.xAxis, -Vector3.yAxis, Vector3.new(1, 1, -1).Unit } do
						local inside = s.centre + dir * (reach - 1e-4)
						local outside = s.centre + dir * (reach + 1e-4)
						expect.truthy(
							sweep(kind, inside, inside, root, 1, tol) ~= nil,
							`{kind} tol {tol}: just inside`
						)
						expect.equal(
							sweep(kind, outside, outside, root, 1, tol),
							nil,
							`{kind} tol {tol}: just outside`
						)
					end
					-- Crossing: both ends outside, the segment goes through the middle. Enters at (L - reach) / 2L.
					local a, b =
						s.centre - Vector3.zAxis * (reach + 2), s.centre + Vector3.zAxis * (reach + 2)
					expect.equal(sweep(kind, a, a, root, 1, tol), nil, `{kind} start outside`)
					expect.equal(sweep(kind, b, b, root, 1, tol), nil, `{kind} end outside`)
					local f = sweep(kind, a, b, root, 1, tol)
					expect.truthy(f ~= nil, `{kind} tol {tol}: the crossing hits`)
					expect.near(f :: number, 2 / (2 * reach + 4), 1e-6, `{kind} tol {tol}: entry fraction`)
					-- A pass beside the sphere (closest approach just past the reach) misses.
					local side = Vector3.xAxis * (reach + 1e-3)
					expect.equal(
						sweep(kind, a + side, b + side, root, 1, tol),
						nil,
						`{kind} tol {tol}: graze misses`
					)
				end
			end)
		end
		Tune.resetAll()
	end)

	test(
		"Block as a Sphere: the lean moves only its centre, top = centre + radius, wipe band = the top band",
		function()
			Tune.resetAll()
			local root = ROOTS[2]
			Tune.withOverrides({ ["Block.Shape"] = 1, ["Block.Radius"] = 2.5 }, function()
				for _, lean in { 0, -1, 1 } do
					local s = TouchMath.hitShape("Block", root, 1, lean)
					local boxCf = TouchMath.blockBox(root, 1, lean)
					expect.vecNear(
						s.centre,
						boxCf.Position,
						1e-9,
						`lean {lean}: centre = the rolled box centre`
					)
					expect.equal(s.radius, 2.5, `lean {lean}: radius`)
					expect.near(
						TouchMath.blockTopY(root, 1, lean),
						s.centre.Y + 2.5,
						1e-9,
						`lean {lean}: top`
					)
				end
				local s = TouchMath.hitShape("Block", root, 1)
				local band = Config.Spike.WipeBandHeight
				expect.truthy(
					TouchMath.blockInWipeBand(s.centre + Vector3.yAxis * (2.5 - band + 0.05), root, 1),
					"in the top band"
				)
				expect.equal(
					TouchMath.blockInWipeBand(s.centre + Vector3.yAxis * (2.5 - band - 0.05), root, 1),
					false,
					"below the top band"
				)
			end)
			Tune.resetAll()
		end
	)

	test("HitboxEdit follows the live shape: a Sphere drags the radius, a Box drags its own size", function()
		Tune.resetAll()
		-- Set as a Sphere: any face drags Set.Radius.
		local set = HitboxEdit.read("Set")
		set.values["Set.Shape"] = 1
		local r = HitboxEdit.faceDrag(set, "Z", -1, 0.5)
		expect.equal(#r.changes, 1, "one change")
		expect.equal(r.changes[1].path, "Set.Radius", "the radius")
		expect.equal(r.changes[1].value, Config.Set.Radius + 0.5, "grown by the drag")
		expect.equal(HitboxEdit.sizeKey("Set", "X", set.values), "Set.Radius", "sizeKey with values")
		expect.equal(HitboxEdit.sizeKey("Set", "X"), "Set.BoxSize.Width", "sizeKey live (Box)")
		-- Spike as a Box: the top face drags Spike.BoxSize.Height and moves the centre up half of it.
		local spike = HitboxEdit.read("Spike")
		expect.equal(HitboxEdit.sizeKey("Spike", "Y"), "Spike.HitboxRadius", "spike default = sphere")
		spike.values["Spike.Shape"] = 0
		local b = HitboxEdit.faceDrag(spike, "Y", 1, 1)
		local byPath: { [string]: number } = {}
		for _, ch in b.changes do
			byPath[ch.path] = ch.value
		end
		expect.equal(byPath["Spike.BoxSize.Height"], 2 * Config.Spike.HitboxRadius + 1, "box height")
		expect.equal(byPath["Spike.HandUp"], Config.Spike.HandUp + 0.5, "centre up by half")
		expect.equal(byPath["Spike.HitboxRadius"], nil, "radius untouched")
		Tune.resetAll()
	end)
end
