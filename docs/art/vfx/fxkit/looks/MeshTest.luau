--!strict
-- Looks/MeshTest: the step-2 test effect of FxKit's mesh layers (references/net-fxkit.md 9 and 10). Four placeholder
-- meshes (scripts/tools/net_meshes.py, or net_blender.py's) and the ring's two maps, UPLOADED onto its template, nothing
-- else: no particles, no beams. Step 2 PASSED in vfx-lab on Dec 10 2026 (references/net-fxkit.md 10).
--
--   Cone    the shockwave cone on the CONTACT, its base on the hit, growing along the ball's out direction.
--           Material NEON: it glows, because the layer is a MeshPart. It plays from 0.42 s, after the slash has
--           ended (step 2: from f0 it hid the slash on all three cameras, so the bones could not be judged).
--   Ring    a wake of flared rings on the BALL's path: one every Spacing studs of path, each living Life s, so they
--           die in the order they were made, contact outward. Each wears its TEMPLATE's own SurfaceAppearance, whose
--           colour map and EMISSIVE MASK are UPLOADED image ids (local rbxasset:// maps draw nothing: step 2, Dec 10
--           2026; set by ring_surface.luau): EmissiveStrength flashes on its spawn and fades (a painted glow, not
--           all-or-nothing; the engine also fades it with the ring's Transparency). When no SurfaceAppearance can be
--           shown the ring is plain Neon instead (surface.fallback).
--   Spiral  the spiral tube on the CONTACT, turning around the shot axis. Neon.
--   Slash   the SKINNED slash arc on the contact, sweeping forward: its far end trails for Smear s (4 frames), bent
--           and stretched through its bones, then relaxes into the clean crescent (inOutCubic: from rest, no pop). Without bones (no template) it is
--           the rigid crescent.
--
-- What step 2 films with it (the exit bar): the cone keeps its orientation on a steep downward spike and leaves no
-- ghost frame when e jumps backward; the rings space evenly on a hard spike AND on a soft tip, and die contact
-- outward; the spiral turns without a roll pop on the three cameras (own, side30, floor); Neon glows on the cone; the
-- rings' emissive flashes and fades; the inside of the cone and the rings is drawn; the slash's bones bend smoothly
-- with no pop.
--
-- Every mesh is the kit's: build declares the layers and their keyframe tracks, the kit places and animates them
-- from e alone, and update has nothing to do. Key times are seconds since the contact (the rings: since their own
-- spawn); `ease` shapes the way from a key to the next one (linear, outExpo, inQuad, outCubic, inOutCubic, step; a
-- track's last key has no next one, its ease is not used). Sizes are studs: the mesh's bounding box, X and Y across the shot axis, Z along
-- it. Bone angles are degrees around the bone's own axes (the slash lies in XZ: +Y bends it in its plane, the far
-- end toward -Z); bone offsets are studs.

-- N:BEGIN
local N = {
	Seed = 7,
	Done = 1, -- s: after the last ring's death (Rings.End + Rings.Life)
	Cone = { -- step 2 (Dec 10): it hid the slash on all three cameras, so it plays AFTER the slash (from 0.42 s)
		Mesh = "cone", -- design size 8 x 8 x 6 studs
		Start = 0.42,
		End = 0.76,
		Color = { 255, 236, 248 },
		Size = {
			{ t = 0.42, v = { 2, 2, 1 }, ease = "outExpo" },
			{ t = 0.68, v = { 8, 8, 6 }, ease = "linear" },
			{ t = 0.76, v = { 9, 9, 6.5 }, ease = "linear" },
		},
		Alpha = {
			{ t = 0.42, v = 0.1, ease = "linear" },
			{ t = 0.52, v = 0.25, ease = "inQuad" },
			{ t = 0.76, v = 1, ease = "linear" },
		},
	},
	Rings = {
		Mesh = "ring", -- design size 6 x 6 x 1.2 studs
		Count = 8, -- made at build; a slow ball uses fewer
		First = 3, -- studs of path to the first ring
		Spacing = 4, -- studs of path between rings
		Life = 0.3, -- s each ring lives after its own spawn
		End = 0.7, -- s: no ring spawns after this
		Color = { 255, 120, 210 }, -- the Neon fallback's colour, and the emissive tint
		Base = { 120, 40, 96 }, -- SurfaceAppearance.Color: what the ring is where the mask is dark
		Glow = { -- EmissiveStrength, t = the ring's age: a flash on its spawn, then a fade
			{ t = 0, v = 6, ease = "step" },
			{ t = 0.034, v = 3, ease = "outExpo" },
			{ t = 0.3, v = 0, ease = "linear" },
		},
		Size = { -- t = the ring's age
			{ t = 0, v = { 1.5, 1.5, 0.4 }, ease = "outExpo" },
			{ t = 0.3, v = { 6, 6, 1.2 }, ease = "linear" },
		},
		Alpha = {
			{ t = 0, v = 0.15, ease = "inQuad" },
			{ t = 0.3, v = 1, ease = "linear" },
		},
	},
	Spiral = {
		Mesh = "spiral", -- design size 4.9 x 4.9 x 7 studs
		Start = 0,
		End = 0.6,
		Color = { 170, 110, 255 },
		Size = {
			{ t = 0, v = { 2.4, 2.4, 2 }, ease = "outExpo" },
			{ t = 0.35, v = { 4.9, 4.9, 7 }, ease = "linear" },
			{ t = 0.6, v = { 5.4, 5.4, 8 }, ease = "linear" },
		},
		Alpha = {
			{ t = 0, v = 0.05, ease = "linear" },
			{ t = 0.3, v = 0.2, ease = "inQuad" },
			{ t = 0.6, v = 1, ease = "linear" },
		},
		SpinDeg = { -- degrees around the shot axis: an even 15 degrees a frame (a pop would show)
			{ t = 0, v = 0, ease = "linear" },
			{ t = 0.6, v = 540, ease = "linear" },
		},
	},
	Slash = {
		Mesh = "slash", -- design size 7.25 x 0.12 x 2.31 studs; skinned: Root, Arc1 .. Arc5
		Start = 0,
		End = 0.4,
		Color = { 255, 250, 235 },
		Size = { 7.25, 0.12, 2.31 }, -- only without a template: a skinned MeshPart keeps its template's size
		Offset = { -- studs in the basis: it sweeps forward along the shot axis
			{ t = 0, v = { 0, 0, 0.5 }, ease = "outExpo" },
			{ t = 0.3, v = { 0, 0, 3.5 }, ease = "linear" },
		},
		Alpha = {
			{ t = 0, v = 0, ease = "linear" },
			{ t = 0.2, v = 0.1, ease = "inQuad" },
			{ t = 0.4, v = 1, ease = "linear" },
		},
		Bones = { "Arc2", "Arc3", "Arc4", "Arc5" }, -- Arc1 is the near tip: it leads
		BendArcDeg = { -- each bone's Rotate: held for the smear (4 frames), then relaxed
			{ t = 0, v = { 0, 14, 0 }, ease = "linear" },
			{ t = 0.067, v = { 0, 14, 0 }, ease = "inOutCubic" }, -- step 2: outExpo popped f4 -> f5
			{ t = 0.3, v = { 0, 0, 0 }, ease = "linear" },
		},
		Stretch = { -- each bone's Offset: the spans pulled apart along the blade during the smear
			{ t = 0, v = { 0.3, 0, 0 }, ease = "linear" },
			{ t = 0.067, v = { 0.3, 0, 0 }, ease = "inOutCubic" },
			{ t = 0.3, v = { 0, 0, 0 }, ease = "linear" },
		},
	},
}
-- N:END

type Ctx = {
	contact: Vector3,
	velocity: Vector3,
	d: Vector3,
	speed: number,
	pathAt: (t: number) -> Vector3,
	cam: () -> CFrame,
	clock: () -> number,
	viewer: { flash: boolean, own: boolean },
}
type Kit = any -- FxKit.Kit (the Look does not require the kit: it is handed in)
type Track = any -- FxKit.Track

local Look = {}
Look.name = "MeshTest"
Look.N = N :: any
Look.fallback = { name = "None", when = { "ReduceMotion", "LowQuality" } }

-- The tracks and colours, compiled once per N (the game hands its Config table back as Look.N) and kept: a play
-- compiles nothing.
type Tables = {
	n: any,
	coneColor: Color3,
	coneSize: Track,
	coneAlpha: Track,
	ringColor: Color3,
	ringBase: Color3,
	ringGlow: Track,
	ringSize: Track,
	ringAlpha: Track,
	spiralColor: Color3,
	spiralSize: Track,
	spiralAlpha: Track,
	spiralSpin: Track,
	slashColor: Color3,
	slashSize: Vector3,
	slashOffset: Track,
	slashAlpha: Track,
	slashBones: { [string]: { Rotate: Track, Offset: Track } },
}
local cached: Tables? = nil

local function rgb(c: { number }): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function tables(n: any, kit: Kit): Tables
	local T = cached
	if T and T.n == n then
		return T
	end
	local bend = kit.keys(n.Slash.BendArcDeg, "Vector3")
	local stretch = kit.keys(n.Slash.Stretch, "Vector3")
	local slashBones: { [string]: { Rotate: Track, Offset: Track } } = {}
	for _, bone in n.Slash.Bones do
		slashBones[bone] = { Rotate = bend, Offset = stretch }
	end
	local made: Tables = {
		n = n,
		coneColor = rgb(n.Cone.Color),
		coneSize = kit.keys(n.Cone.Size, "Vector3"),
		coneAlpha = kit.keys(n.Cone.Alpha, "number"),
		ringColor = rgb(n.Rings.Color),
		ringBase = rgb(n.Rings.Base),
		ringGlow = kit.keys(n.Rings.Glow, "number"),
		ringSize = kit.keys(n.Rings.Size, "Vector3"),
		ringAlpha = kit.keys(n.Rings.Alpha, "number"),
		spiralColor = rgb(n.Spiral.Color),
		spiralSize = kit.keys(n.Spiral.Size, "Vector3"),
		spiralAlpha = kit.keys(n.Spiral.Alpha, "number"),
		spiralSpin = kit.keys(n.Spiral.SpinDeg, "number"),
		slashColor = rgb(n.Slash.Color),
		slashSize = Vector3.new(n.Slash.Size[1], n.Slash.Size[2], n.Slash.Size[3]),
		slashOffset = kit.keys(n.Slash.Offset, "Vector3"),
		slashAlpha = kit.keys(n.Slash.Alpha, "number"),
		slashBones = slashBones,
	}
	cached = made
	return made
end

function Look.build(_ctx: Ctx, kit: Kit): (e: number) -> ()
	local n = Look.N
	local T = tables(n, kit)

	-- 1. the cone: on the contact, its base on the hit, opening along d. Neon; DoubleSided because its wall is thin
	-- (the placeholder has a real wall: a single-shell mesh from Blender needs the switch to show its inside)
	local C = n.Cone
	kit.mesh("Cone", C.Mesh, { Material = Enum.Material.Neon, Color = T.coneColor, DoubleSided = true }, {
		anchor = "contact",
		pivot = "base",
		startE = C.Start,
		endE = C.End,
		keys = { Size = T.coneSize, Transparency = T.coneAlpha },
	})

	-- 2. the wake: rings left on the ball's path, by distance. An emissive mask that flashes and fades; plain Neon
	-- when the SurfaceAppearance cannot be shown
	local R = n.Rings
	kit.wake(
		"Ring",
		R.Mesh,
		{ Material = Enum.Material.SmoothPlastic, Color = T.ringBase, DoubleSided = true },
		{
			count = R.Count,
			first = R.First,
			spacing = R.Spacing,
			life = R.Life,
			endE = R.End,
			pivot = "centre",
			surface = {
				-- the maps live on the ring TEMPLATE's own SurfaceAppearance: UPLOADED ids (ColorMapContent /
				-- EmissiveMaskContent, ring_surface.luau, saved in NetFxMeshes.rbxm); local files draw nothing (step 2)
				Color = T.ringBase,
				EmissiveTint = T.ringColor,
				fallback = { Material = Enum.Material.Neon, Color = T.ringColor },
			},
			keys = { Size = T.ringSize, Transparency = T.ringAlpha, EmissiveStrength = T.ringGlow },
		}
	)

	-- 3. the spiral: on the contact, turning around d
	local S = n.Spiral
	kit.mesh("Spiral", S.Mesh, { Material = Enum.Material.Neon, Color = T.spiralColor }, {
		anchor = "contact",
		pivot = "base",
		startE = S.Start,
		endE = S.End,
		keys = { Size = T.spiralSize, Transparency = T.spiralAlpha, Spin = T.spiralSpin },
	})

	-- 4. the slash: the skinned arc, sweeping forward; its bones smear, then relax. A skinned template keeps its own
	-- size (bones do not follow MeshPart.Size); without one the rigid mesh is scaled to the design size
	local A = n.Slash
	local rigid = kit.meshSource(A.Mesh) ~= "template"
	kit.mesh("Slash", A.Mesh, {
		Material = Enum.Material.Neon,
		Color = T.slashColor,
		DoubleSided = true,
		Size = if rigid then T.slashSize else nil,
	}, {
		anchor = "contact",
		pivot = "centre",
		startE = A.Start,
		endE = A.End,
		bones = T.slashBones,
		keys = { Offset = T.slashOffset, Transparency = T.slashAlpha },
	})

	return function(_e: number) end -- the kit drives every mesh layer from e
end

return Look
