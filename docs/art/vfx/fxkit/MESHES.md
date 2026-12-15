# FxKit mesh layers and the step-2 test (reference for T-275)

Copied from the skill v2.7 reference (net-fxkit.md sections 9 and 10). Files: `FxKit.luau` (sha256 `13656a7668b4aefb6f4da2ac0312f5a8df95b2f0fb5bc8a4f603f4d22df0d5b2`, v2.13.0: + kit.crossfade / kit.caps / kit.warp / kit.beamSmear (skill references/net-fxkit.md §9f; Warp / Detail off in a live game unless the game opts in); v2.12.0 `6a22402e…`: + kit.spinGroup / kit.helixArc / kit.beamTrio / kit.feed (skill references/net-fxkit.md §9e), snapshot ctx feet / floorY / charH; v2.11.3 `6b9b286e…`: + `pivotOffset`; v2.11.2: + `kit.anchorFrame`, the upright player frame for non-mesh layers; v2.11.1: LightInfluence 0 unless a Look names it; in the game, pass `tintParent = workspace.CurrentCamera` so a screen tint is local), `looks/MeshTest.luau` (sha256 `8e28d4d9f930868873729a08eebe8622acf9726750f744758dc45b6381402d5c`), `meshes/` (cone, ring, spiral, slash: `.glb` / `.obj` to import or upload, `.mesh` for look-dev, `.png` previews, `meshes.json`; the slash is skinned, Root + Arc1-5). The meshes are our own, generated from code. Verified Roblox capabilities behind these choices: MeshPart (Neon, DoubleSided, SurfaceAppearance emissive mask, script-driven Bone.Transform) over SpecialMesh (no Material, no DoubleSided), with SpecialMesh only as a fallback. v2.7 adds: a take on the SpecialMesh fallback FAILS, the imported MeshSize is recorded and checked, emissive glow fades with Transparency (`surface.glowFade`), and `rbxasset://` look-dev paths are ignored outside Studio. New meshes come from headless Blender (`net_blender.py` in the private skill); importing them into `NetFxMeshes` is a human step. **Step 2 PASSED on the owner's PC, Dec 10 2026** (3 runs, Blender-built templates in vfx-lab): every exit-bar line holds. Verified there: SurfaceAppearance renders nothing from local rbxasset:// maps (uploaded rbxassetid:// maps only; ring maps uploaded as color rbxassetid://114444840722165, mask rbxassetid://137663423106194, on the ring TEMPLATE's own SurfaceAppearance); the engine already fades emissive and Neon with part Transparency, so `surface.glowFade` now defaults to false (v2.7.2). v2.9.1 adds `kit.highlight` (a pooled Highlight on `ctx.character` / `ctx.target`, keyed from e: silhouettes; game wiring for the coders in §9b). v2.11 adds (all opt-in; old Looks snapshot byte-identical): tilted orbits, `anchor = "floor"`, `maxSize`, `look = "light"` (§9c) and the screen tint `kit.tint` (§9d), plus `kit.preload`. Game tasks owed: FxStage's `snapshot` op needs paging like the lab's `Lab.page` (big multi-frame snapshots exceed one MCP reply), and the floor camera must keep its corrected frame through the effect (the lab fixed this in `Lab.sequence`).

## 9. Mesh layers (v2.6: MeshParts)

Code-built Beam and Part stacks read as blocky and flat. A mesh layer draws an AUTHORED 3D mesh (a shockwave cone, a
flared ring, a spiral tube, a skinned slash arc) and the kit animates it. v2.5 drew it as a Part with a SpecialMesh
because we believed a script could not give a part a mesh. That was wrong (`roblox-capabilities.md`, verified
2026-12-10), and it cost us Neon, DoubleSided, emissive masks and bones. **A mesh layer is now a MeshPart.**

### How a Look uses it

```lua
-- N (values only): key times in seconds, sizes in studs, colours 0..255, angles in degrees
Cone = { Mesh = "cone", Start = 0, End = 0.34, Color = { 255, 236, 248 },
    Size  = { { t = 0, v = { 2, 2, 1 }, ease = "outExpo" }, { t = 0.26, v = { 8, 8, 6 }, ease = "linear" } },
    Alpha = { { t = 0, v = 0.1, ease = "inQuad" }, { t = 0.34, v = 1, ease = "linear" } } },

-- build
kit.mesh("Cone", C.Mesh, { Material = Enum.Material.Neon, Color = coneColor, DoubleSided = true }, {
    anchor = "contact",              -- or "ball"
    pivot = "base",                  -- or "centre"
    startE = C.Start, endE = C.End,  -- the visibility window
    texture = kit.tex("streak"),     -- optional: MeshPart.TextureID
    keys = { Size = C.Size, Transparency = C.Alpha, Color = ..., Spin = ..., Offset = ... },
})

-- a wake whose glow is PAINTED (an emissive mask) and flashes, then fades, on each ring's own age
kit.wake("Ring", R.Mesh, { Material = Enum.Material.SmoothPlastic, DoubleSided = true }, {
    count = R.Count, spacing = R.Spacing, first = R.First, life = R.Life, endE = R.End, pivot = "centre",
    surface = {
        ColorMap = kit.tex(R.ColorTex), EmissiveMask = kit.tex(R.MaskTex),   -- fixed when it is made
        AlphaMode = Enum.AlphaMode.Transparency,                             -- optional: the ColorMap's alpha cuts the mesh
        Color = base, EmissiveTint = ringColor, EmissiveStrength = 1,        -- script properties: constants here ...
        fallback = { Material = Enum.Material.Neon, Color = ringColor },     -- shown INSTEAD when no surface can be
    },
    keys = { Size = R.Size, Transparency = R.Alpha, EmissiveStrength = R.Glow },   -- ... or tracks (also SurfaceColor, EmissiveTint)
})

-- a skinned mesh: bones driven from e (a 4-frame smear, then a relax)
kit.mesh("Slash", A.Mesh, { Material = Enum.Material.Neon, Color = slashColor, DoubleSided = true }, {
    pivot = "centre", startE = A.Start, endE = A.End,
    bones = { Arc2 = { Rotate = bend, Offset = stretch }, Arc3 = { Rotate = bend, Offset = stretch } },
    keys = { Offset = A.Offset, Transparency = A.Alpha },
})
return function(e) end               -- nothing to do: the kit drives every mesh layer
```

| `kit.mesh` opts | Meaning | Default |
|---|---|---|
| `anchor` | `"contact"`: the locked hit position `ctx.contact` and the out direction `ctx.d`, fixed for the play. `"ball"`: `ctx.pathAt(e)` and the path's tangent there. No other anchor exists. | `"contact"` |
| `pivot` | `"base"`: the mesh's -Z face sits on the anchor, so it grows forward from the hit. `"centre"`: its middle does. | `"base"` |
| `startE`, `endE` | The visibility window, both ends inside. Outside it the mesh is parked: Transparency 1, back in the state it was acquired in, never destroyed. | 0, the play's end |
| `texture` | A content id from `kit.tex(key)`: `MeshPart.TextureID`. A `surface` overrides it, as in the engine. | untextured |
| `surface` | A SurfaceAppearance under the MeshPart (the table below). | none |
| `bones` | `{ [boneName] = { Rotate = track, Offset = track } }`: Bones of a skinned template, driven every frame. | none |
| `keys.Size` | Vector3 track, studs: the mesh's bounding box (X, Y across the shot axis, Z along it). Not for a skinned mesh. | `props.Size`, else the template's size |
| `keys.Transparency` | Number track, 0 = opaque. | `props.Transparency`, else 0 |
| `keys.Color` | Color3 track: `MeshPart.Color`. Under a SurfaceAppearance the engine ignores it: use `SurfaceColor`. | `props.Color` |
| `keys.Spin` | Number track, degrees around the shot axis (local +Z), applied after the basis; positive = counter-clockwise seen from the front. | 0 |
| `keys.Offset` | Vector3 track, studs in the basis: X right, Y up, Z along the shot axis. | none |
| `keys.SurfaceColor` | Color3 track: `SurfaceAppearance.Color`, the tint of its ColorMap. | `surface.Color`, else white |
| `keys.EmissiveStrength` | Number track: how hard the emissive mask glows (0 = not at all; high values clamp to white). The engine already fades it with the part's Transparency (verified 2026-12-10); `surface.glowFade = true` multiplies it by (1 - Transparency) on top. | `surface.EmissiveStrength`, else 1 |
| `keys.EmissiveTint` | Color3 track: the glow's colour. | `surface.EmissiveTint`, else white |

| `surface` field | Meaning |
|---|---|
| `ColorMap`, `EmissiveMask`, `NormalMap`, `RoughnessMap`, `MetalnessMap` | Content ids (`kit.tex`). The engine fixes a SurfaceAppearance's maps when it is made, so the kit makes ONE per set of maps with `AssetService:CreateSurfaceAppearanceAsync` (in a `pcall`; it yields, so only in `kit.prewarm`) and gives every pooled layer its own clone. **No map named:** the template MeshPart's own SurfaceAppearance child is used (maps set in Studio). |
| `AlphaMode`, `Color`, `EmissiveStrength`, `EmissiveTint`, `ResampleMode` | The five script-writable properties: written on every acquire (not given = the engine default, never the last use's). |
| `glowFade` | v2.7.2, default `false`: the engine fades the emissive (and Neon's glow) with the part's Transparency by itself (verified in Studio 2026-12-10: EmissiveStrength 6 keeps about 0.55 of its glow at T 0.5, 0.08 at T 0.9, about 1 - T). `true` adds a second fade, EmissiveStrength x (1 - Transparency) (about (1 - T)^2 on screen), for a glow that must die before its body; pure in `e` like every channel. |
| `fallback` | Part properties that apply INSTEAD of `props` when no SurfaceAppearance can be shown: creation failed, the Look was not prewarmed, the template has no child, or the layer is on the SpecialMesh route. `{ Material = Enum.Material.Neon, Color = ... }` is the usual one. The surface keys then drive nothing. |

`bones`: each named Bone gets `Transform = translation(Offset) x CFrame.Angles(rad(Rotate.X), rad(Rotate.Y),
rad(Rotate.Z))`, in the bone's own frame, both tracks sampled at the layer's time (a wake mesh: its age), written
only while the layer is shown; parked or re-acquired, every Bone is back at identity. There is no Scale: a Transform
is a CFrame. Stretch a span by moving its bones apart with `Offset` (that is the smear). A name the mesh does not
have is listed in the row (`bonesMissing`) and said once; the layer still plays, rigid.

`kit.wake` opts: `count` (how many meshes are made at build: fixed per Look, from N), `spacing` (studs of path
between two), `first` (studs to the first; default `spacing`), `life` (s each lives after its own spawn), `startE`
(the distance is measured from `ctx.pathAt(startE)`; default 0), `endE` (nothing spawns later), `pivot`, `texture`,
`surface`, `bones`, `keys` (the same tracks; key times are the mesh's AGE, `e - spawnE`).

`props` is the MeshPart's bag (`FxKit.CLASSES.MeshPart`): `Material` (Neon included), `DoubleSided`, `Color`,
`Transparency`, `Reflectance`, `Size`, `TextureID`, `MaterialVariant`, the collision switches. Unless the Look says
otherwise a mesh layer is `Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow =
false`, at its template's Size. A property that is not a MeshPart's (`Shape`, `MeshId`) is the usual error.

`kit.meshSource(key)` answers `"template"`, `"created"`, `"special"` or `"none"`: for the rare Look that must know
(MeshTest gives its slash a Size only when there is no skinned template).

**The working route for a painted mesh (verified in Studio 2026-12-10, step 2):** the TEMPLATE's own
SurfaceAppearance with UPLOADED maps. A SurfaceAppearance draws NOTHING from local `rbxasset://` maps (ColorMap or
EmissiveMask; made in Edit or at runtime; our files or Studio's built-in textures: the property takes the path and
reads it back, no map is rendered); uploaded images (`rbxassetid://`) render and their emissive glows under
ShadowMap. `AssetService:CreateSurfaceAppearanceAsync` refuses local maps ("ColorMap value should be an EditableImage
Content": EditableImage content only, which the skill does not use). So: upload the maps (v2.8, no Studio:
`net_assets.py upload --type image`, an IMAGE id, never a Decal's; by hand in the Asset Manager without a key,
`net-lab.md` §2b), give the template MeshPart a SurfaceAppearance named `Surface` with those ids
(`ColorMapContent` / `EmissiveMaskContent`; v2.8: `net_lab.py meshes add ... --color ID --mask ID` or `meshes surface`
writes it into `NetFxMeshes.rbxm` by Lune; in Studio `scripts/luau/net/ring_surface.luau KEY=... COLOR=... MASK=...`,
Edit mode, then save the folder as `NetFxMeshes.rbxm`), and let the Look's `surface` name NO maps (only `Color`,
`EmissiveTint`, `EmissiveStrength`, `AlphaMode`, `fallback`): the kit clones the template's child and keys its
script properties live (EmissiveStrength written at runtime responds: 1.5 soft, 10 hard). When a maps-in-the-Look
creation fails, the kit shows the template's own SurfaceAppearance, else the `fallback`. Local `netlookdev` textures
still serve particles, beams and decals (`texturePath`).

### Where the mesh comes from: the template chain

A script cannot write `MeshPart.MeshId`, so a layer is a **clone** of its key's template MeshPart, pooled per (mesh
key, layer name). The template of a key is chosen once:

| # | `mesh_source` | Where it comes from | When | Gives |
|---|---|---|---|---|
| 1 | `"template"` | The child of `opts.meshTemplates` named by the key, when it is a MeshPart. The game ships the folder (a Rojo `.rbxm` of the imported `.glb` files); the lab reads `ReplicatedStorage.NetFxMeshes`. | Any time (never yields). | Everything: Neon, DoubleSided, SurfaceAppearance, **bones**. |
| 2 | `"created"` | `AssetService:CreateMeshPartAsync(Content.fromUri(id))` for the key's id (`opts.meshes`, else `opts.meshPath`), in a `pcall`. | **Init only** (it yields): in `FxKit.new` for every id of `opts.meshes`; in `kit.prewarm` for a key the Look's build asks for. | Neon, DoubleSided, SurfaceAppearance. No bones (skinning through this call is reported unsupported). |
| 3 | `"special"` | A Part with a SpecialMesh (FileMesh) wearing the id. | When 1 and 2 are not there or failed. | Placement, Size, tint, Transparency. **Not** Material / Neon, DoubleSided, SurfaceAppearance, bones. |

- Route 3 is never silent: the snapshot row says `"mesh_source": "special"` with a one-line `warning`, and
  `opts.warn` (default `warn`) hears it once per key with the reason `CreateMeshPartAsync` gave.
- **A play never yields.** A key first met by a live play (not in `opts.meshes`, never prewarmed) is not created
  there: it takes route 1 or 3 for that play (said once), and a later `kit.prewarm(Look)` settles it. So: **prewarm
  every Look that has mesh layers at Init.** The lab's cue and snapshot chunks do (`net_lint.look_cue`,
  `snapshot_body`).
- A key with neither a template nor an id (`""` = not uploaded) makes no layer; the snapshot lists it in
  `missingMeshes`.
- The Look says everything: on every acquire the kit writes the whole bag, so nothing of a template's own look
  (its Material, Color, DoubleSided, TextureID) reaches a layer, and the three routes show the same properties
  wherever the engine can.
- Tests replace the two engine calls: `opts.createMeshPart(id) -> MeshPart`, `opts.createSurface(maps) ->
  SurfaceAppearance`.
- **v2.7: outside Studio** (`RunService:IsStudio()` false; `opts.studio` in tests) the look-dev paths are ignored:
  an `rbxasset://` `meshPath` / `texturePath` and any `/netlookdev/` id, each said once. A live game never asks
  `CreateMeshPartAsync` for a local file nor draws a SpecialMesh of one: a key takes its template, else it has no
  layer. `net_lint` flags an `rbxasset://` path in a Look's N (`lookdev-path`; an ERROR in `net_export`).
- **v2.7: judged, not just reported.** A take whose rows say anything but `"template"` FAILS in `net_lint --props`,
  `netfilm.py` (before anything is filmed: the Look is played once in Edit and its snapshot read), `net_export.py`
  (never allowed in a handoff), `net_parity.py --props` and `net_props_diff.py`. `--allow-mesh-fallback` lets
  look-dev film the fallback on purpose, as a WARN.

### Keyframes

`kit.keys(list, as?)` compiles `{ { t = 0, v = ..., ease = "outExpo" }, ... }` (sorted by `t`) into a track;
`kit.sample(track, t)` reads it. A key's `ease` shapes the way FROM that key TO the next one:

| ease | from key a to key b, k = 0..1 |
|---|---|
| `"linear"` (the default) | `a + (b - a) k` |
| `"outExpo"` | `a + (b - a) (1 - 2^(-10 k))`: fast, then settling |
| `"inQuad"` | `a + (b - a) k^2`: slow, then fast (a fade that holds) |
| `"step"` | `a` until b's time, then `b`. A 1-frame pop: `{ t = 0, v = 1, ease = "step" }, { t = 1 / 60, v = 0 }` |
| `"outCubic"` (v2.7) | `a + (b - a) (1 - (1 - k)^3)`: fast, then settling; a softer start than outExpo |
| `"inOutCubic"` (v2.7) | `4k^3` up to k = 0.5, then `1 - 4(1 - k)^3`: at rest at both ends. The relax out of a held pose (MeshTest's slash: outExpo there jumped f4 -> f5) |

Before the first key the value is the first key's, after the last key the last key's. Values are numbers, Vector3
or Color3; with `as` they may be plain N values (`"Vector3"`: `{ x, y, z }` or one number for all three axes;
`"Color3"`: `{ r, g, b }` in 0..255). `keys = { ... }` and `bones = { ... }` take compiled tracks or such lists
(compiled at build: `Size`, `Offset` and a bone's `Rotate` / `Offset` as Vector3, `Color`, `SurfaceColor` and
`EmissiveTint` as Color3, the others as numbers). `kit.sample` builds no table and no closure; a number track
allocates nothing at all, and a clamped / stepped / on-key sample returns the key's own value. To compile nothing
per play, compile once per N and keep the tracks (MeshTest's `tables()`).

### The contract

1. **Pure in `e`.** Size, Transparency, Color, Spin, Offset, the surface's three channels and every bone's Rotate /
   Offset come only from `e` (a wake mesh: its age). So `kit.setClock(e)` reproduces a frame whatever was stepped
   before, also when `e` jumps BACKWARD (scrub filming): 0.3 -> 0.1 -> 0.3 gives one state, and 0.1 is the state a
   fresh play shows at 0.1. No ghost frames, no bone left bent, no glow left on.
2. **Two anchors only** (the table above). The `ball` tangent is a backward difference of `ctx.pathAt` over 1/120 s;
   when the ball all but stops (under 0.25 studs/s) it is the last valid tangent before `e` (looked for up to 0.1 s
   back, by reading the path, not by remembering), then `ctx.d`.
3. **One basis** (`FxKit.basis` / `FxKit.axes`; every mesh uses it): forward = `direction.Unit`; the up hint is
   `Vector3.yAxis`, or `Vector3.xAxis` when `math.abs(forward.Y) > 0.98`; right = hint x forward, up = forward x
   right. Level shots keep world up; straight-down and straight-up shots have a defined roll, and spikes tilted any
   way around straight down share it (no flip). **The limit to know:** at the switch itself (11.5 degrees off
   vertical) the roll takes one step, because no basis can be continuous over every direction. A `contact` mesh
   and a wake mesh take their basis once, so they never cross it during a play; only a `ball` mesh whose path
   tangent passes 11.5 degrees off vertical mid-flight sees it, and only if the mesh is not round about its axis.
   Use round meshes (rings) on `ball`, as MeshTest does, or `contact`.
4. **One authored axis** (the convention below).
5. **Visibility window**: outside it, parked, never destroyed.
6. **Pool reset.** On every acquire the kit writes the MeshPart's whole property list (`FxKit.CLASSES.MeshPart`:
   CFrame, Size, Color, Transparency, Material, DoubleSided, Reflectance, CastShadow, Anchored, the collision
   switches and the rest), `TextureID`, every listed SurfaceAppearance property (`AlphaMode`, `Color`,
   `EmissiveStrength`, `EmissiveTint`, `ResampleMode`), `Transform = identity` on EVERY Bone of the clone, and drops
   the layer's tracks, window, wake state and driven-bone list. A SurfaceAppearance the Look does not ask for is
   unparented. On the fallback route: every Part and SpecialMesh property. A mesh layer has its own pools: a plain
   `kit.part` never gets a part that wears a mesh.
7. **Wakes.** All `count` meshes are acquired in `build`; nothing is acquired in `update`. The kit walks
   `ctx.pathAt` on a fixed 1/240 s grid, never ahead of `e`, and records a mesh's `spawnE`, place and tangent when
   the path's length passes its distance (linear inside the grid step). The mesh stays where the ball was and lives
   `life` s, so the meshes die in spawn order, contact outward. The grid, not the frames, sets the spawn times:
   they are the same at 60 fps, at 30 fps and after one jump, and a recorded spawn is never recomputed, so a
   backward jump shows the same rings. A slow ball uses fewer of the `count` meshes; the rest stay parked.
8. **Nothing is created in a frame or in a live play.** MeshParts and SurfaceAppearances are created in `FxKit.new`
   and `kit.prewarm` only; a play clones (when its pool is empty) and never yields.

**Allocation.** Per frame the mesh path builds no table, no closure and no string. It makes one CFrame per shown
mesh and one per driven bone, plus the interpolated Vector3 / Color3 of a track between two keys. Measured under
Lune: the heap's floor stays flat over 20,000 frames of MeshTest (11 MeshPart layers, 8 emissive surfaces, 4 driven
bones), and parked layers allocate nothing at all. **What Lune cannot prove:** Lune's Vector3 / CFrame / Color3 are
collected userdata, so it cannot show what Roblox itself allocates for those values, nor anything inside a property
write (`Bone.Transform`, `SurfaceAppearance.EmissiveStrength`); that is a Studio measurement (MicroProfiler, Luau
heap).

### The snapshot row

A mesh layer's row has class `MeshPart` (the fallback: `Part`), its `props` (the whole bag; the texture is reported
as its key in `texture`), and `mesh`:

| `mesh` field | |
|---|---|
| `key`, `anchor`, `pivot`, `wake`, `active`, `spawnE` | as before |
| `mesh_source` | `"template"`, `"created"` or `"special"`. v2.7: anything but `"template"` FAILS the take wherever it is judged (§5 `mesh-source`) |
| `meshSize` | v2.7: the template's `MeshPart.MeshSize` (the imported file's own box, studs), on the template and created routes; compared with the manifest (§5 `mesh-size`) |
| `material`, `doubleSided` | the part's Material; `MeshPart.DoubleSided` (the fallback: always false) |
| `surface` | `{ source, color, emissiveStrength, emissiveTint, alphaMode, glowFade }`; `source` is `"created"`, `"template"` or `"none"` (then alone); `emissiveStrength` is what the kit wrote (after the optional `glowFade`; the engine fades it further with Transparency) |
| `bones` | `{ boneName = Transform (12 numbers) }` for each driven bone; `bonesMissing` = the names asked for that the mesh does not have |
| `props`, `warning` | the fallback only: the SpecialMesh's Scale / Offset / VertexColor / MeshType, and the one-line warning |

`net_props_diff.py` compares the row field by field, so a lab on MeshParts against a game on the fallback is a FAIL
that names it.

### The authoring convention (every mesh a layer wears)

- **Local +Z is the shot axis.** X and Y are across it.
- **Pivot: the bounding-box centre.** An imported mesh is drawn around its bounding-box centre, so a "base" origin
  would not survive the import; `pivot = "base"` is done by the kit (the centre goes half a length ahead of the
  anchor).
- **Unskinned meshes fill a 1 x 1 x 1 stud box,** so a layer's Size IS its bounding box in studs (`MeshPart.Size`).
  The DESIGN SIZE is the Size the shape was drawn at.
- **A skinned mesh is authored at its design size and keeps it.** Its bones do not follow `MeshPart.Size`, so a
  skinned layer has no Size track; it moves through its bones, `Offset` and `Spin`. Rig rules (Roblox's): at most
  4 influences a vertex, no weights on the root bone, every bone at rotation 0 and scale 1; export `.glb` / `.gltf`
  (or `.fbx`): the Importer does not read a rig from `.obj`.
- **The bounding box is symmetric around the shot axis** (true by construction for the placeholders; `net_meshes.py`
  refuses a mesh that is not): otherwise the centre is off the axis and a Spin wobbles.
- **UV:** U runs around the shot axis, V along it from 0 at the base (-Z) to 1 at the front (+Z). A tube (the
  spiral) or a blade (the slash): U around its section, V along its length.
- **Real wall thickness, no flipped duplicate shell.** An open shape is a thin SOLID wall (about 0.08 to 0.15 studs
  at the design size): it reads from inside and outside on every route, lights correctly and can take an ink
  outline. A single-shell mesh needs `DoubleSided = true` and has no thickness at a grazing angle.
- **Budget:** 20,000 triangles a mesh is Roblox's limit; an effect mesh stays in the low thousands. Textures on a
  mesh may be up to 4096 x 4096.

The four placeholders (`python scripts/tools/net_meshes.py --out DIR`):

| Key | Shape | Design size (studs, X x Y x Z) | Triangles | Vertices | Bones |
|---|---|---|---|---|---|
| `cone` | shockwave cone, open at both ends: 1.2 across at the base, belled out to 8 at the front; a 0.1 stud solid wall | 8 x 8 x 6 | 2496 | 1470 | none |
| `ring` | flared ring, a short skirt: 6 across at the back, curving in to 4.2 at the front; a 0.1 stud solid wall | 6 x 6 x 1.2 | 1344 | 882 | none |
| `spiral` | helical tube, 3 turns of radius 2 around +Z, 0.9 thick, tapered to a point at both ends; closed | 4.9 x 4.9 x 7 | 2860 | 1575 | none |
| `slash` | crescent blade in the XZ plane bulging along +Z: 7.25 tip to tip, 1.4 wide at the middle, 0.12 thick; closed | 7.25 x 0.12 x 2.31 | 624 | 353 | `Root` (no weights) + the chain `Arc1` .. `Arc5` along the blade; at most 2 influences a vertex |

Per mesh the tool writes `<key>.glb` (the template: import this), `<key>.obj` and `<key>.mesh` (the same shape in
the 1-stud box, for the SpecialMesh fallback), `<key>.png` (a wireframe, two views); for `slash` also `slash.gltf` +
`slash.bin`; the ring's two maps `meshring_color.png` and `meshring_mask.png` (256 x 256); and `meshes.json` (the
manifest). It validates every glTF it writes (`net_meshes.validate_gltf`: accessors, the skin's joints, the inverse
bind matrices, weights summing to 1, at most 4 influences, none on Root).

### How look-dev and the game get the meshes

| Where | How the key resolves | What has to exist |
|---|---|---|
| **Look-dev, MeshParts** (vfx-lab) | `meshTemplates = ReplicatedStorage.NetFxMeshes` (`net_lint.kit_block` / `snapshot_body` pass it) | **v2.8, the automatic route first** (`net-lab.md` §2b): `net_assets.py upload --type model` each `.glb`, `net_lab.py meshes add --key KEY --asset ID --report R --out LABDIR [--color ID --mask ID]` writes the MeshPart (its Bones, its SurfaceAppearance) into `<lab dir>\NetFxMeshes.rbxm`, `net_lab.py build` merges it. Unverified until the first run: bones kept through Open Cloud (#12), delivery as `.rbxm` (#13), Studio loading the Lune-written part (#14), `roblox-capabilities.md` §5. **The fallback (bones lost, no key):** import the four `.glb` with Studio's 3D Importer (File > Import 3D; `slash`: Rig Type Custom), put the four MeshParts, named `cone`, `ring`, `spiral`, `slash`, in a Folder `NetFxMeshes` under ReplicatedStorage. `vfx-lab` is a local build: keep the folder as `<lab dir>\NetFxMeshes.rbxm` (right-click > Save to File) and every `net_lab.py build` merges it back in (v2.7; `net-lab.md` §2b). `net_lab.py meshes` lists the keys. |
| **Look-dev, fallback** | `meshPath = "rbxasset://meshes/netlookdev/%s.mesh"`; or `meshes = { key = "rbxassetid://..." }` (`NET_MESH_IDS` = a JSON file) | Copy `<key>.mesh` into Studio's `content/meshes/netlookdev/`. With no `NetFxMeshes` folder the kit tries `CreateMeshPartAsync` on that path in the prewarm, then draws SpecialMeshes (and says so). |
| **Look-dev textures** | `texturePath` (`rbxasset://textures/netlookdev/%s.png`) | Copy `meshring_color.png` and `meshring_mask.png` into Studio's `content\textures\netlookdev\`. Step 2 showed that `CreateSurfaceAppearanceAsync` refuses local maps, so the `ring` template carries its own SurfaceAppearance (`ring_surface.luau`, Edit mode) and MeshTest names no maps. |
| **The game** | `opts.meshTemplates = <the shipped folder>` (first choice), `opts.meshes = { cone = Config...MeshIds.cone, ... }` (second) | The templates as an `.rbxm` Rojo syncs (the Coder's task), or the uploaded mesh ids in Config. `kit.prewarm` each Look with meshes at Init. |

**What lane A must upload** (when a Look with meshes is handed over; step 2 passed Dec 10 2026): each `<key>.glb`
through the 3D Importer (it uploads the mesh assets and makes the MeshParts), or (v2.8) the lab's own
`NetFxMeshes.rbxm` from the automatic route, whose MeshParts already point at uploaded ids; save the MeshParts as the
templates `.rbxm` for the Coder, and write the mesh ids into Config's mesh table under the same keys for route 2.
Check once per mesh: the MeshPart's Size (1 x 1 x 1 for the three, 7.25 x 0.12 x 2.31 for the slash), +Z as the shot
axis, and for the slash six Bones named `Root`, `Arc1` .. `Arc5`.

## 9b. Highlight layers: the player's silhouette (v2.9.1)

The owner's clip (the first capability test) turns the receiving player into a BLACK silhouette at f0-1, then dark
red by f6, gone by f15. FxKit had no character and no Highlight, so this was impossible. Now:

```lua
kit.highlight("Silhouette", {
	FillColor = Color3.new(0, 0, 0), FillTransparency = 0,
	OutlineColor = n.Sil.Edge, OutlineTransparency = n.Sil.EdgeAlpha,
	DepthMode = Enum.HighlightDepthMode.Occluded,
}, {
	endE = n.Sil.End, -- 0.25 s
	keys = {
		FillColor = { { t = 0.02, v = Color3.new(0, 0, 0) }, { t = 0.1, v = n.Sil.Red } },
		FillTransparency = { { t = 0.1, v = 0 }, { t = n.Sil.End, v = 0.6 } },
	},
})
```

- **The target.** It is `opts.target`, else `ctx.target`, else `ctx.character`. `kit.play` takes `character` (the
  touching player's Model) and `target` (anything else to adorn). With no target the layer is not drawn, and the
  kit says so once.
- **Pure in `e`.** The four tracks are sampled at `e`. Outside its window the layer is disabled, its constants come
  back, and it leaves the DataModel. On release its `Adornee` is cleared, so the pool never keeps a character alive.
  A parked layer allocates nothing per frame.
- **The snapshot row** has kind `highlight`, the Highlight's six properties, and
  `highlight: { target (its Name), active, startE, endE }`. `net_check` measures it (what `highlight`, colour with
  `at`, timing: `net-effect-plan.md` §4).
- **Who passes the character:**
  - in the lab and on the stage, `netfilm.py`'s cue passes `Players.LocalPlayer.Character` (the player FxStage
    serves to);
  - `net_lint.snapshot_body` passes a stand-in Model, so Edit-mode snapshots record the layer.

**Game-side wiring, for the Coders (a T-275-style note; the Architect files the task):** wherever the game calls
`kit.play(Look, { contact, velocity, pathAt, own, kind, grade })` on a touch (`Fx` / `TouchEffects`, the
client-side view of a touch event), add `character = <the touching player's Character>`. That is the receiver for a
receive / dig, the hitter for a spike / set / serve, and the blocker for a block, taken from the touch event's player
(`Players:GetPlayerByUserId(event.userId).Character`; nil when gone). FxKit.luau is byte-copied as always. A Look that
uses `kit.highlight` needs nothing else; one that does not is unchanged (Spike's snapshot is byte-identical). Keep
the client's Highlight budget in mind: at most a few live at once, all pooled and parked off the DataModel.

## 10. Step 2: film MeshTest

`looks/MeshTest.luau` is the test effect: the Neon cone on `contact` growing along the out direction, eight flared
rings on `ball` spawned by distance whose emissive flashes and fades, the Neon spiral on `contact` turning 15
degrees a frame, and the skinned slash arc sweeping forward with a 4-frame smear. Nothing else is drawn. The Blender
automation (`net_blender.py`) and the mesh lint rules (`mesh-source`, `mesh-surface`, `mesh-size`) are built (v2.7).
**Step 2 PASSED on Dec 10 2026** (the run summary below): every line of the exit bar.

1. `python scripts/tools/net_meshes.py --out work\meshtest\meshes`. Import the four `.glb` into the lab and put the
   MeshParts in `ReplicatedStorage.NetFxMeshes` (§9, "How look-dev and the game get the meshes"); copy the two
   `meshring_*.png` to `content\textures\netlookdev\` and, for the fallback route, the four `.mesh` files to
   `content\meshes\netlookdev\`; restart Studio.
   Then give the `ring` template its own SurfaceAppearance with the UPLOADED maps (local files draw nothing; upload
   `meshring_color.png` / `meshring_mask.png` first, `net-lab.md` §2b): `node scripts/studio.mjs luau
   scripts/luau/net/ring_surface.luau Edit COLOR=rbxassetid://<id> MASK=rbxassetid://<id>`, save the place, and save
   `ReplicatedStorage.NetFxMeshes` to `<lab dir>\NetFxMeshes.rbxm`.
2. Lint: `python scripts/tools/net_lint.py scripts\luau\net\looks\MeshTest.luau --textures work\meshtest\meshes`.
   With nothing filmed, the Edit-mode chunk `net_lint.snapshot_body(look_src)` returns MeshTest's `props.json` (11
   mesh rows a frame, §4). **Judge it:** `python scripts/tools/net_lint.py scripts\luau\net\looks\MeshTest.luau
   --props props.json --meshes work\meshtest\meshes`: every row must say `"template"` (else a FAIL naming the
   layer: the folder was not found, and the film would test the fallback, not the MeshParts), and each template's
   imported `meshSize` must keep the manifest's proportions (A2). `netfilm.py` runs the same check before it films.
3. Film in the lab, deterministic, on the three cameras, a hard spike and a soft tip:
   `python scripts/tools/netfilm.py --lab --deterministic --preset own,side30,floor --touches spike,feint --takes M1 --cue scripts\luau\net\looks\MeshTest.luau --out work\meshtest\film`
   (use FxStage's softest touch for the tip; its name and grade are FxStage's).
4. The steep spike and the scrub are frozen-clock checks on the lab's kit (`_G.NETFxKit.kit`, a playtest running,
   one chunk through `netfilm.py --lab --luau`): play MeshTest with `velocity = Vector3.new(2, -50, -10)` (78
   degrees down) and with `Vector3.new(0, -60, 0)`; `kit.setClock(0.3)`, `kit.step()`, capture; `kit.setClock(0.1)`,
   `kit.step()`, capture; `kit.setClock(0.3)`, `kit.step()`, capture; `kit.setClock(nil)` at the end. `stepcap.py`
   captures a frozen frame per camera. For the bones, capture `e` = 0, 1/60, 2/60 ... 12/60 the same way.
5. Properties, lab against game once the game runs the kit: `net_props_diff.py lab_props.json game_props.json`
   (the mesh rows, with their surface and bones, and the `meshes` counts are compared like every other row).

**The exit bar** (each line is seen on film or on frozen frames, on all three cameras unless it names one):

| # | What must be true | Where it shows |
|---|---|---|
| 1 | The cone sits base-on-contact and opens along the ball's out direction; on the steep and the straight-down spike it holds one orientation from f0 to its end (no roll, no flip between frames). | step 3, step 4 |
| 2 | No ghost frame when `e` jumps backward: the 0.1 capture after 0.3 shows no ring, cone, spiral or slash state from 0.3 (no bone left bent, no glow left on), and the second 0.3 capture equals the first. | step 4 |
| 3 | The rings sit evenly along the path (4 studs apart, the first 3 studs out) on the hard spike AND on the soft tip (fewer rings, the same spacing), each square to the path where it was left. | step 3, `side30` and `floor` |
| 4 | The rings die in the order they appeared, contact outward. | step 3 |
| 5 | The spiral turns evenly around the shot axis: no roll pop, no wobble of its axis. | step 3, all three cameras |
| 6 | Nothing but the four meshes is drawn, and nothing is left after `Done` (1 s). | step 3 |
| 7 | **Neon glows on the MeshPart:** the cone, the spiral and the slash bloom like a Neon part beside them would (put one in the frame once). A flat, unlit-looking colour means the layer is a SpecialMesh: check `mesh_source`. | step 3, `own` |
| 8 | **The emissive flashes and fades:** each ring is at its brightest on the frame it appears (its front lip, where the mask is white), fades over its 0.3 s, and the dark part of the mask does not glow. Rings that are evenly bright all over are on the Neon fallback: read `surface.source` in the snapshot. | step 3, frame by frame on `side30` |
| 9 | **DoubleSided shows the inside:** looking into the cone's mouth and through a ring, the inner face is drawn, lit and coloured like the outer one, with no hole and no flicker between the two faces. | step 3, `own` and `floor` |
| 10 | **The bones bend smoothly:** the slash holds its bent, stretched pose for 4 frames, then relaxes into the clean crescent; no frame pops, no vertex is left behind, no seam opens between two bones. | step 4 (the 13 frozen frames), all three cameras |

A FAIL names its line. What passes here is the mechanism; the placeholder shapes are not the art.

**Step 2 PASSED, Dec 10 2026** (vfx-lab on the owner's PC, Blender-built meshes as templates, ShadowMap lighting,
quality Level10 and Level21; three runs and a diagnostic):
- all 11 mesh rows `mesh_source "template"`; lines 1-7 and 9 PASS on run 1;
- line 8 PASS on run 3, with the ring maps UPLOADED (colour rbxassetid://114444840722165, mask
  rbxassetid://137663423106194: the owner's private images) on the ring template's own SurfaceAppearance (set by
  `ring_surface.luau`; AlphaMode Overlay, Color white, EmissiveStrength 1, tint white). Runs 1-2 failed it: local maps
  draw nothing, and `CreateSurfaceAppearanceAsync` refuses them;
- line 10 accepted by the Architect on run 1's close-ups (other layers hidden), run 2's own camera and the
  `inOutCubic` relax (MeshTest's cone now plays after the slash, from 0.42 s, so nothing hides it);
- the facts it settled are in `roblox-capabilities.md` (§1 and §5, dated 2026-12-10).

### Studio tests owed

Nothing in §9 has rendered in Studio yet, and Lune stands in for the engine with fakes. These are the unverified
points this design leans on (`roblox-capabilities.md` §5 has the full list and the sources). Run them with step 2;
each has a fallback already in the kit.

| # | Test | If it fails |
|---|---|---|
| 1 | `AssetService:CreateMeshPartAsync` from a LocalScript in a published private place: does it return a MeshPart, with and without "Allow Mesh / Image APIs"? How long does the first call stall? | Ship template MeshParts (route 1), which is the game's first choice anyway. |
| 2 | The glTF skin import of our generated file: does the Importer keep `slash.glb`'s six bones by name, its weights, its size in studs (7.25 x 0.12 x 2.31) and +Z as the shot axis? Same for the three unskinned `.glb` (1 x 1 x 1). | Open the `.glb` in Blender and export FBX (Apply Scalings = FBX Unit Scale, Add Leaf Bones off); fix `net_meshes.py` to what the Importer wants. |
| 3 | Bone count ceiling: no number is documented. The slash has 6. | Keep rigs under what Studio accepts; note the number here. |
| 4 | **Partly PASSED (2026-12-10):** `AlphaMode = Transparency` rings at part Transparency 0 and 0.02 sort correctly against a Beam and a Transparency 0.5 Neon cone on the three cameras. Owed: a cutout (a map with real alpha; that map had none) and particles (inconclusive). | Fade with part `Transparency` only (what MeshTest does); keep alpha maps for cutouts. |
| 5 | **Answered NO (2026-12-10):** `CreateSurfaceAppearanceAsync` refuses local `rbxasset://` maps ("ColorMap value should be an EditableImage Content"), and a SurfaceAppearance draws nothing from local maps however it is made; uploaded images render. | Done: uploaded maps on the template's own SurfaceAppearance (`ring_surface.luau`); the kit shows it when the creation fails. |
| 6 | Decal UV (`UVOffset` / `UVScale`): does it follow a MeshPart's UV map, stable at distance? (Wanted for scrolling glow; not used yet.) | EditableMesh UVs on the client, or no scroll. |
| 7 | A skinned MeshPart and `Size`: do the bones follow a runtime Size write? (The kit never does it.) | Stays a rule: skinned layers keep their template's size. |
| 8 | CPU and memory at quality 10 and 1 with MeshTest's 11 MeshParts, 8 SurfaceAppearances and 4 driven bones; the Luau heap over 60 s (the per-frame allocation Lune cannot measure). | Fewer driven bones; a named fallback Look. |
| 9 | **Answered (2026-12-10):** the engine ALREADY fades the emissive with part Transparency (raw EmissiveStrength 6 keeps about 0.55 of its glow at T 0.5 and 0.08 at T 0.9, about 1 - T; the old default x (1 - T) gave about (1 - T)^2, a double fade). Neon fades by itself too (bloom weaker at 0.5, none at 0.9). | Done in v2.7.2: `surface.glowFade` defaults to false (true = the extra fade). |
| 10 | v2.7: the importer and `MeshPart.MeshSize`: read in the snapshot (`meshSize`) for the four `.glb` and for a `net_blender.py` mesh; `net_lint --props ... --meshes DIR` must report no `mesh-size` finding. | Re-import with the file's axes (glTF +Y up, +Z the shot axis), or fix the export in `net_blender.py` / `net_meshes.py`. |
| 11 | v2.7: outside Studio (a published private place, a LocalScript): a Look whose N still names an `rbxasset://` path draws no layer from it and the kit says so once (`FxKit.new` with `IsStudio()` false). | `net_lint --for-game` / `net_export` already refuse such a Look. |

## 9c. v2.11: tilted orbits, the floor, the size guard, light not plastic

The second capability test copied the owner's clip (a red / pink burst, crescent arcs orbiting the player, lightning,
embers, shards, a pink screen tint) and the builder logged what the kit could not do. Each is an opt-in option of
`kit.mesh` (and, for `maxSize` and `look`, `kit.wake`); a Look that uses none of them is unchanged, byte for byte.

```lua
-- N: three crescent planes round the player, like a gyroscope (axes are plain vectors: no angle maths in the Look)
Gyro = { Mesh = "crescent", Axes = { { 0, 1, 0 }, { 0.87, 0.5, 0 }, { -0.87, 0.5, 0 } }, Radius = 3, MaxSize = 1.6,
    Orbit = { { t = 0, v = 0, ease = "outCubic" }, { t = 0.6, v = 300 } } },

for i, a in n.Gyro.Axes do
    kit.mesh("Arc" .. i, n.Gyro.Mesh, { Color = arcColor, DoubleSided = true }, {
        anchor = "character", axis = a, pivot = "centre", look = "light", maxSize = n.Gyro.MaxSize,
        orbit = { radius = n.Gyro.Radius, phase = (i - 1) * 120 }, keys = { Orbit = n.Gyro.Orbit, Transparency = ... },
    })
end
kit.mesh("FootGlow", "ring", { Color = glow }, { anchor = "floor", pivot = "centre", look = "light", keys = { Size = ... } })
kit.mesh("Streak", "streak", {}, { anchor = "floor", axis = { 0, 0, 1 }, ... })   -- lies along the ground, down the shot
```

- **`anchor = "character"`**: the touching player's root (`HumanoidRootPart`, else the Model's PrimaryPart, else any
  part; no character: the contact), read ONCE at the play's first layer that needs it, so the layer stays pure in `e`:
  the player's later motion is not followed. Its frame is level: Z = the shot's flat direction (straight up or down:
  -Z), Y = world up, X = right.
- **`anchor = "floor"`**: `(root.X, opts.floorY, root.Z)` (0: NET's court floor), the same level frame, and the
  layer's +Z is world UP unless `axis` says otherwise, so a ring, a disc or a glow lies flat whatever the shot's
  direction, its +Y down the shot. `axis = { 0, 0, 1 }` lays a streak or a flat crescent along the ground.
- **`axis`**: the layer's own +Z (its spin axis). The rest of the basis follows the frame's up, or the frame's forward
  when the axis is within 11.5 degrees of that up (the kit's usual switch); `{ 0, 0, 1 }` is exactly the old basis. A
  `"ball"` layer re-reads it in the ball's frame every frame. **A tilt is allowed only when the owner asked for one**
  (SKILL.md 2.10): his clip's crescents are on tilted planes, so they may be.
- **`orbit`** (with `keys.Orbit` in degrees and `keys.Radius` in studs, both tracks of the layer's time): the centre
  goes round the axis on the plane square to it; angle 0 is the axis basis's +X. `face`: `"out"` (default: +Z points
  out from the axis, +Y along it, +X the way it travels: a crescent drawn in its XZ plane lies in the orbit plane,
  bulging outward), `"axis"` (+Z along the axis: a ring parallel to the plane), `"along"` (+Z the way it travels: a
  comet head). `pivot`, `Offset` then work in that orbiting frame, `Spin` last. Pure in `e` like every track.
- **`maxSize`**: the layer's largest side is at most `maxSize` x the character's height (`GetExtentsSize().Y` of the
  character; else `opts.characterHeight`; else 5 studs); the Size is scaled down on the frames that would pass it,
  proportions kept. The reference kept its arcs within about two player widths, about 1.5 character heights.
- **`look = "light"`**: see below.

### Light, not plastic (`look = "light"`)

In the test the arcs (Blender ribbons with a SurfaceAppearance: ColorMap + EmissiveMask / EmissiveTint) read as glossy
plastic tubes with hard white specular bands in daylight. What the sources say, and what the option does:

| Fact | Source | Confidence |
|---|---|---|
| A SurfaceAppearance with no RoughnessMap is shaded with a fallback roughness map that is all 0.5 (a staff reply: 0 "would be a better default", not changed) | DevForum t/2805864, Roblox staff, 2025-09-25 | stated by staff; observed in the test |
| "SurfaceAppearances are intended to completely overwrite the visual properties of the base material" (so the part's Neon Material does not make a surfaced mesh glow) | the same thread, staff | stated by staff |
| Roughness 100 % = "light and reflections evenly scatter ... a matte-like surface"; metalness 0 % = non-metal | create.roblox.com, art/modeling/surface-appearance | documented; that a white map pixel is 100 % is the standard PBR convention, not quoted |
| Emissive: "Final Color = (EmissiveMask x EmissiveStrength x EmissiveTint + Combined light) x Color Map" | DevForum t/4034414 (emissive masks beta announcement) | documented; whether the specular term sits outside that sum is NOT stated: a high EmissiveStrength makes the light term small next to the glow, it does not remove a highlight |
| The emissive (and Neon's glow) fades with the part's Transparency by itself | `roblox-capabilities.md` §5 #10, Studio 2026-12-10 | verified |
| A script cannot set a SurfaceAppearance's maps in a live game (the template's own, or `CreateSurfaceAppearanceAsync` with EditableImage content only) | `roblox-capabilities.md` §1 | verified |

What `look = "light"` sets (defaults only: a value the Look gives wins): `CastShadow = false`, `Reflectance = 0`,
`Transparency` at least 0.02 on every frame (a smooth blend, never an opaque solid: `net-recipes.md`'s soft edges),
and then one of two routes:
- **with a `surface`**: `EmissiveStrength` 2 when the Look gives none, `surface.fallback = { Material = Neon }` when
  it gives none, and the row records whether the shown SurfaceAppearance has a RoughnessMap / MetalnessMap. **The kit
  cannot remove the specular band by itself**: give the TEMPLATE flat maps, once per mesh key. A Blender `light`
  bake writes them (`<name>_roughness.png` / `<name>_metalness.png`) and `net_lab.py meshes add --report` uploads and
  sets them by itself (v2.11 integration; ASSETS.json `surface.roughness` / `surface.metalness` too). For any other
  mesh: `python scripts/tools/net_lab.py flatmaps --out work\maps` (writes `light_rough.png`, white, and
  `light_metal.png`, black), upload both with `net_assets.py upload --file <png> --type image`, then
  `python scripts/tools/net_lab.py meshes surface --key KEY --roughness ID --metalness ID`. Without them the kit says
  once which key needs them and the row says `roughnessMap: "missing"`.
- **without a surface**: `Material = Neon` when the Look gives no Material: Neon draws the part's Color flat and
  glowing (MeshTest's Neon cone in step 2 bloomed and showed no shading; that Neon has no specular term is observed,
  not documented).

**When to use which:** Neon (no surface) for a small, solid, evenly hot shape: a core line, a 1-2 frame pop, a thin
bolt; it is all-or-nothing on the whole mesh and takes no painted detail. An emissive SurfaceAppearance (with the flat
roughness / metalness maps) for a shape whose glow is PAINTED: a crescent whose mask fades to its edges, a ring with
a hot lip, anything the theme card names maps for. Either way the colour is carried by the emission (EmissiveTint /
Color), the shape fades by Transparency, and `CastShadow` stays off. What still needs Studio: whether a flat white
RoughnessMap removes every visible highlight under the game's Lighting (Studio test owed, §10 #12).

## 9d. v2.11: the screen tint (`kit.tint`)

The owner's clip turns the screen pink for a few frames. Before v2.11 that was "game-side" (`net-recipes.md` §2.4);
now it is a layer like any other, so it is filmed, snapshotted and measured:

```lua
kit.tint("Pink", { TintColor = Color3.fromRGB(255, 205, 225) }, {
    endE = n.Tint.End,                                     -- 0.3 s
    keys = { Saturation = n.Tint.Sat, Brightness = n.Tint.Bright, Contrast = n.Tint.Con, TintColor = n.Tint.Color },
}, { flash = true })                                       -- a strong pulse: Reduce flashing keeps it off
```

- A pooled `ColorCorrectionEffect`, created and pooled like every layer (the bag on every acquire, so nothing of the
  last use stays). Shown only inside its window, under `opts.tintParent` (default `Lighting`).
- Outside its window, at the play's end, on `kit.stop` (a cancel) and on release: disabled, its constants back, and
  off the DataModel, so the picture is exactly what it was. The game's own grade (`NetColorCorrection`) is never
  touched: ColorCorrectionEffects add up (`roblox-kit.md`: a total Saturation below -1 inverts colour; keep the sum
  above -1).
- Pure in `e`; nothing allocated per frame (number tracks), a parked tint costs nothing.
- The snapshot row: kind `tint`, class `ColorCorrectionEffect`, its five properties, `tint: { active, startE, endE,
  parent }`, so `net_check` can measure its colour and timing.
- It is the viewer's whole screen: the Look decides with `ctx.viewer.own` whether a remote viewer gets it.

