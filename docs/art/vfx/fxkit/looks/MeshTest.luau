--!strict
-- Looks/MeshTest: the step-2 test effect of FxKit's mesh layers (references/net-fxkit.md 9 and 10). Three placeholder
-- meshes (scripts/tools/net_meshes.py), nothing else: no particles, no beams, no textures.
--
--   Cone    the shockwave cone on the CONTACT, its base on the hit, growing along the ball's out direction
--   Ring    a wake of flared rings on the BALL's path: one every Spacing studs of path, each living Life s, so they
--           die in the order they were made, contact outward
--   Spiral  the spiral tube on the CONTACT, turning around the shot axis
--
-- What step 2 films with it (the exit bar): the cone keeps its orientation on a steep downward spike and leaves no
-- ghost frame when e jumps backward; the rings space evenly on a hard spike AND on a soft tip, and die contact
-- outward; the spiral turns without a roll pop on the three cameras (own, side30, floor).
--
-- Every mesh is the kit's: build declares the layers and their keyframe tracks, the kit places and animates them
-- from e alone, and update has nothing to do. Key times are seconds since the contact (the rings: since their own
-- spawn); `ease` shapes the way from a key to the next one (linear, outExpo, inQuad, step; a track's last key has
-- no next one, its ease is not used). Sizes are studs: the mesh's bounding box, X and Y across the shot axis, Z along
-- it.

-- N:BEGIN
local N = {
	Seed = 7,
	Done = 1, -- s: after the last ring's death (Rings.End + Rings.Life)
	Cone = {
		Mesh = "cone", -- design size 8 x 8 x 6 studs
		Start = 0,
		End = 0.34,
		Color = { 255, 236, 248 },
		Size = {
			{ t = 0, v = { 2, 2, 1 }, ease = "outExpo" },
			{ t = 0.26, v = { 8, 8, 6 }, ease = "linear" },
			{ t = 0.34, v = { 9, 9, 6.5 }, ease = "linear" },
		},
		Alpha = {
			{ t = 0, v = 0.1, ease = "linear" },
			{ t = 0.1, v = 0.25, ease = "inQuad" },
			{ t = 0.34, v = 1, ease = "linear" },
		},
	},
	Rings = {
		Mesh = "ring", -- design size 6 x 6 x 1.2 studs
		Count = 8, -- made at build; a slow ball uses fewer
		First = 3, -- studs of path to the first ring
		Spacing = 4, -- studs of path between rings
		Life = 0.3, -- s each ring lives after its own spawn
		End = 0.7, -- s: no ring spawns after this
		Color = { 255, 120, 210 },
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
	ringSize: Track,
	ringAlpha: Track,
	spiralColor: Color3,
	spiralSize: Track,
	spiralAlpha: Track,
	spiralSpin: Track,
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
	local made: Tables = {
		n = n,
		coneColor = rgb(n.Cone.Color),
		coneSize = kit.keys(n.Cone.Size, "Vector3"),
		coneAlpha = kit.keys(n.Cone.Alpha, "number"),
		ringColor = rgb(n.Rings.Color),
		ringSize = kit.keys(n.Rings.Size, "Vector3"),
		ringAlpha = kit.keys(n.Rings.Alpha, "number"),
		spiralColor = rgb(n.Spiral.Color),
		spiralSize = kit.keys(n.Spiral.Size, "Vector3"),
		spiralAlpha = kit.keys(n.Spiral.Alpha, "number"),
		spiralSpin = kit.keys(n.Spiral.SpinDeg, "number"),
	}
	cached = made
	return made
end

function Look.build(_ctx: Ctx, kit: Kit): (e: number) -> ()
	local n = Look.N
	local T = tables(n, kit)

	-- 1. the cone: on the contact, its base on the hit, opening along d
	local C = n.Cone
	kit.mesh("Cone", C.Mesh, { Material = Enum.Material.Neon, Color = T.coneColor }, {
		anchor = "contact",
		pivot = "base",
		startE = C.Start,
		endE = C.End,
		keys = { Size = T.coneSize, Transparency = T.coneAlpha },
	})

	-- 2. the wake: rings left on the ball's path, by distance
	local R = n.Rings
	kit.wake("Ring", R.Mesh, { Material = Enum.Material.Neon, Color = T.ringColor }, {
		count = R.Count,
		first = R.First,
		spacing = R.Spacing,
		life = R.Life,
		endE = R.End,
		pivot = "centre",
		keys = { Size = T.ringSize, Transparency = T.ringAlpha },
	})

	-- 3. the spiral: on the contact, turning around d
	local S = n.Spiral
	kit.mesh("Spiral", S.Mesh, { Material = Enum.Material.Neon, Color = T.spiralColor }, {
		anchor = "contact",
		pivot = "base",
		startE = S.Start,
		endE = S.End,
		keys = { Size = T.spiralSize, Transparency = T.spiralAlpha, Spin = T.spiralSpin },
	})

	return function(_e: number) end -- the kit drives every mesh layer from e
end

return Look
