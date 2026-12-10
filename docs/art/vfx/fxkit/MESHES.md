# FxKit mesh layers and the step-2 test (reference for T-275)

Copied from the skill v2.5 reference (net-fxkit.md sections 9 and 10). Files: `FxKit.luau` (sha256 `3fcc631d9ae57681a94dd1d458cc9c419823649846d53950e8f79fb7fa1987d0`), `looks/MeshTest.luau` (sha256 `912b17d586158856f320b2fb9ec5407e9673743431c0c118707910a0d93900ef`), `meshes/` (cone, ring, spiral: `.obj` to upload, `.mesh` for look-dev, `.png` previews, `meshes.json`). The meshes are our own, generated from code.

## 9. Mesh layers (v2.5)

Code-built Beam and Part stacks read as blocky and flat. A mesh layer draws an AUTHORED 3D mesh (a shockwave cone, a
flared ring, a spiral tube) and the kit animates it. The contract was agreed with the owner's reviewer; the kit
implements it and `selftest_kit.py` holds it.

### How a Look uses it

```lua
-- N (values only): key times in seconds, sizes in studs, colours 0..255, spin in degrees
Cone = { Mesh = "cone", Start = 0, End = 0.34, Color = { 255, 236, 248 },
    Size  = { { t = 0, v = { 2, 2, 1 }, ease = "outExpo" }, { t = 0.26, v = { 8, 8, 6 }, ease = "linear" } },
    Alpha = { { t = 0, v = 0.1, ease = "inQuad" }, { t = 0.34, v = 1, ease = "linear" } } },

-- build
kit.mesh("Cone", C.Mesh, { Material = Enum.Material.Neon, Color = coneColor }, {
    anchor = "contact",              -- or "ball"
    pivot = "base",                  -- or "centre"
    startE = C.Start, endE = C.End,  -- the visibility window
    texture = kit.tex("streak"),     -- optional
    keys = { Size = C.Size, Transparency = C.Alpha, Color = ..., Spin = ..., Offset = ... },
})
kit.wake("Ring", R.Mesh, { Material = Enum.Material.Neon, Color = ringColor }, {
    count = R.Count, spacing = R.Spacing, first = R.First, life = R.Life, endE = R.End, pivot = "centre",
    keys = { Size = R.Size, Transparency = R.Alpha },      -- key times = the ring's age
})
return function(e) end               -- nothing to do: the kit drives every mesh layer
```

| `kit.mesh` opts | Meaning | Default |
|---|---|---|
| `anchor` | `"contact"`: the locked hit position `ctx.contact` and the out direction `ctx.d`, fixed for the play. `"ball"`: `ctx.pathAt(e)` and the path's tangent there. No other anchor exists. | `"contact"` |
| `pivot` | `"base"`: the mesh's -Z face sits on the anchor, so it grows forward from the hit. `"centre"`: its middle does. | `"base"` |
| `startE`, `endE` | The visibility window, both ends inside. Outside it the mesh is parked: Transparency 1, back in the state it was acquired in, never destroyed. | 0, the play's end |
| `texture` | A content id from `kit.tex(key)`. | untextured |
| `keys.Size` | Vector3 track, studs: the mesh's bounding box (X, Y across the shot axis, Z along it). | `props.Size`, else 1 x 1 x 1 |
| `keys.Transparency` | Number track, 0 = opaque. | `props.Transparency`, else 0 |
| `keys.Color` | Color3 track: the tint. Written to `Part.Color` (what an untextured mesh shows) and to the SpecialMesh's `VertexColor` (what multiplies a texture). | `props.Color` |
| `keys.Spin` | Number track, degrees around the shot axis (local +Z), applied after the basis; positive = counter-clockwise seen from the front. | 0 |
| `keys.Offset` | Vector3 track, studs in the basis: X right, Y up, Z along the shot axis. | none |

`kit.wake` opts: `count` (how many meshes are made at build: fixed per Look, from N), `spacing` (studs of path
between two), `first` (studs to the first; default `spacing`), `life` (s each lives after its own spawn), `startE`
(the distance is measured from `ctx.pathAt(startE)`; default 0), `endE` (nothing spawns later), `pivot`, `texture`,
`keys` (the same five tracks; key times are the mesh's AGE, `e - spawnE`).

`props` is the Part's bag as for `kit.part` (Material, Color, Reflectance, ...), except that a mesh layer's Part is
`Anchored = true, CanCollide = false, CanQuery = false, CanTouch = false, CastShadow = false, Size = 1, 1, 1` unless
the Look says otherwise. A property that is not a Part's is the usual error.

### Keyframes

`kit.keys(list, as?)` compiles `{ { t = 0, v = ..., ease = "outExpo" }, ... }` (sorted by `t`) into a track;
`kit.sample(track, t)` reads it. A key's `ease` shapes the way FROM that key TO the next one:

| ease | from key a to key b, k = 0..1 |
|---|---|
| `"linear"` (the default) | `a + (b - a) k` |
| `"outExpo"` | `a + (b - a) (1 - 2^(-10 k))`: fast, then settling |
| `"inQuad"` | `a + (b - a) k^2`: slow, then fast (a fade that holds) |
| `"step"` | `a` until b's time, then `b`. A 1-frame pop: `{ t = 0, v = 1, ease = "step" }, { t = 1 / 60, v = 0 }` |

Before the first key the value is the first key's, after the last key the last key's. Values are numbers, Vector3
or Color3; with `as` they may be plain N values (`"Vector3"`: `{ x, y, z }` or one number for all three axes;
`"Color3"`: `{ r, g, b }` in 0..255). `keys = { ... }` of `kit.mesh` takes compiled tracks or such lists (compiled
at build: `Size` and `Offset` as Vector3, `Color` as Color3, the others as numbers). `kit.sample` builds no table
and no closure; a number track allocates nothing at all, and a clamped / stepped / on-key sample returns the key's
own value. To compile nothing per play, compile once per N and keep the tracks (MeshTest's `tables()`).

### The contract

1. **Pure in `e`.** Size, Transparency, Color, Spin and Offset come only from `e` (a wake mesh: its age). So
   `kit.setClock(e)` reproduces a frame whatever was stepped before, also when `e` jumps BACKWARD (scrub filming):
   0.3 -> 0.1 -> 0.3 gives one state, and 0.1 is the state a fresh play shows at 0.1. No ghost frames.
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
4. **One authored axis** (the next section).
5. **Visibility window**: outside it, parked, never destroyed.
6. **Pool reset.** On every acquire the kit writes the Part's whole property list (CFrame, Size, Color,
   Transparency, Material, CastShadow, Anchored, CanCollide, CanQuery, CanTouch and the rest of `FxKit.CLASSES.Part`)
   and every SpecialMesh property (`MeshId`, `MeshType`, `Offset`, `Scale`, `TextureId`, `VertexColor`), and drops
   the layer's tracks, window and wake state. A mesh layer has its own pool: a plain `kit.part` never gets a Part
   that wears a mesh.
7. **Wakes.** All `count` meshes are acquired in `build`; nothing is acquired in `update`. The kit walks
   `ctx.pathAt` on a fixed 1/240 s grid, never ahead of `e`, and records a mesh's `spawnE`, place and tangent when
   the path's length passes its distance (linear inside the grid step). The mesh stays where the ball was and lives
   `life` s, so the meshes die in spawn order, contact outward. The grid, not the frames, sets the spawn times:
   they are the same at 60 fps, at 30 fps and after one jump, and a recorded spawn is never recomputed, so a
   backward jump shows the same rings. A slow ball uses fewer of the `count` meshes; the rest stay parked.

### The runtime mechanism, and why

A mesh layer is **a pooled Part with a SpecialMesh** (`MeshType = FileMesh`).

- A running game script cannot set `MeshPart.MeshId`. `SpecialMesh.MeshId`, `TextureId`, `Scale`, `Offset` and
  `VertexColor` are ordinary script properties.
- So one pooled instance can wear ANY mesh by key, exactly as an emitter wears a texture by key: the pool stays
  keyed by layer name, the bag resets everything, and the Look sets texture + tint + transparency.
- The alternative, cloning template MeshParts from a folder the game ships, makes the kit depend on that folder
  being present and identical in the lab and in the game, pools per mesh instead of per layer, and adds a second
  way to make an instance. `AssetService:CreateMeshPartAsync` yields, so it cannot run inside a contact.
- The cost of the choice: a SpecialMesh draws at `Scale`, not at `Part.Size` (the kit writes both: Scale from the
  Size track, Size so the engine culls by the right box); it has no `DoubleSided` switch (open shells carry both
  faces in the file); it has no level-of-detail (keep meshes a few thousand triangles).

If Studio shows a SpecialMesh cannot give the look (see "What only Studio can show": Neon, texture alpha), the
fallback is MeshPart templates behind the same `kit.mesh` call; Looks and their N would not change, because Size
means "the bounding box in studs" either way.

### The authoring convention (every mesh a layer wears)

- **Local +Z is the shot axis.** X and Y are across it.
- **Centred on its bounding box, filling a 1 x 1 x 1 stud box.** The kit draws it at `Scale = Size`, so a layer's
  Size IS its bounding box in studs, and `pivot = "base"` is done by the kit (the centre goes half a length ahead of
  the anchor). The file's origin is NOT at the base on purpose: an uploaded mesh is drawn around its bounding-box
  centre, so a base origin would not survive the upload, and look-dev and the game would differ. A mesh with
  another box: `opts.meshSizes[key] = Vector3.new(x, y, z)` (its real box in studs).
- **The bounding box is symmetric around the shot axis** (true by construction for the placeholders; `net_meshes.py`
  refuses a mesh that is not): otherwise the centre is off the axis and a Spin wobbles.
- **UV:** U runs around the shot axis, V along it from 0 at the base (-Z) to 1 at the front (+Z). A tube (the
  spiral): U around the tube, V along it.
- **Open shells carry both faces** (the back faces as their own triangles). Closed shapes: one face.
- A few thousand triangles at most; triangles only.

The three placeholders (`python scripts/tools/net_meshes.py --out DIR`):

| Key | Shape | Design size (studs, X x Y x Z) | Triangles | Vertices |
|---|---|---|---|---|
| `cone` | shockwave cone, open at both ends: 1.2 across at the base, belled out to 8 at the front; both faces | 8 x 8 x 6 | 2304 | 1274 |
| `ring` | flared ring, a short skirt: 6 across at the back, curving in to 4.2 at the front; both faces | 6 x 6 x 1.2 | 1152 | 686 |
| `spiral` | helical tube, 3 turns of radius 2 around +Z, 0.9 thick, tapered to a point at both ends; closed | 4.9 x 4.9 x 7 | 2860 | 1575 |

The design size is the Size the shape was drawn at: give it (or a multiple of it) as the layer's Size to see the
shape undistorted. Per mesh the tool writes `<key>.obj` (the upload), `<key>.mesh` (look-dev), `<key>.png` (a
wireframe from the side and down the axis), and `meshes.json` (the manifest).

### How look-dev and the game get the meshes

| Where | How the key resolves | What has to exist |
|---|---|---|
| **Look-dev** (vfx-lab, the stage) | `meshPath = "rbxasset://meshes/netlookdev/%s.mesh"` (`net_lint.kit_block` / `snapshot_body` pass it) | Copy `<key>.mesh` into Studio's `content/meshes/netlookdev/` (the folder beside `content/textures/netlookdev/`; create it; redo it after a Studio update, as for textures). `.mesh` is Roblox's own mesh format, version 2.00, written by `net_meshes.py`. |
| **Look-dev, fallback** | `meshes = { key = "rbxassetid://..." }`: set `NET_MESH_IDS` to a JSON file `{ "cone": "rbxassetid://...", ... }` before `netfilm.py` | Used if Studio does not load a local `.mesh` (not verified yet, see below): upload the three `.obj` once. |
| **The game** | `opts.meshes = { cone = Config...MeshIds.cone, ... }` in `FxKit.new` | The uploaded ids in Config, as for textures. `""` = not uploaded: the layer is skipped, the snapshot lists the key in `missingMeshes`. |

**What lane A must upload** (when a Look with meshes is handed over; nothing before step 2 passes): each `<key>.obj`
as a Mesh asset owned by the game's creator (Studio's 3D importer or Asset Manager bulk import: one mesh per file,
no rescale, no "import as model" grouping), then the three ids into Config's mesh table under the same keys. After
the upload check on one instance that a SpecialMesh with `Scale = 1, 1, 1` measures 1 x 1 x 1 stud and that its +Z
is the shot axis; if the importer rescaled or re-oriented it, re-import (or, for a mesh that will stay another
size, pass `meshSizes`).

### What only Studio can show (nothing of §9 has rendered yet)

1. That a local `rbxasset://meshes/netlookdev/<key>.mesh` (version 2.00, written from code) loads in a SpecialMesh.
   If not: the `NET_MESH_IDS` fallback.
2. That an uploaded `.obj` keeps its size (1 stud), its +Z axis and its handedness (the spiral's turn direction),
   and that Roblox draws it around its bounding-box centre (the reason the files are centred).
3. `Material = Neon` on a Part with a FileMesh SpecialMesh: that it glows as a MeshPart would; and that a texture's
   alpha shows through as wanted (a SpecialMesh's material support is narrower than a MeshPart's).
4. `VertexColor` tinting a textured mesh, and that `Part.Color` tints the untextured one (MeshTest is untextured).
5. That writing `Part.Size` every frame beside `Scale` costs nothing visible and culls correctly at the screen edge.
6. V's direction on the mesh (0 at the base) in both the `.mesh` and the uploaded `.obj`, once a textured mesh is
   tried.
7. Transparency sorting of the two faces of the open shells against each other and against particles.
8. Engine defaults of `SpecialMesh` and CPU at quality 10 and 1 with 10 mesh layers.

## 10. Step 2: film MeshTest

`looks/MeshTest.luau` is the test effect: the cone on `contact` growing along the out direction, eight flared rings
on `ball` spawned by distance, the spiral on `contact` turning 15 degrees a frame. Nothing else is drawn. Nothing
further is built (no Blender automation, no lint rules for meshes) until this passes.

1. `python scripts/tools/net_meshes.py --out work\meshtest\meshes`; copy the three `.mesh` files to Studio's
   `content\meshes\netlookdev\`; restart Studio. (Fallback: upload the `.obj` files, write their ids to a JSON
   file, set `NET_MESH_IDS` to it.)
2. Lint: `python scripts/tools/net_lint.py scripts\luau\net\looks\MeshTest.luau`. With nothing filmed, the Edit-mode
   chunk `net_lint.snapshot_body(look_src)` returns MeshTest's `props.json` (10 mesh rows a frame, §4).
3. Film in the lab, deterministic, on the three cameras, a hard spike and a soft tip:
   `python scripts/tools/netfilm.py --lab --deterministic --preset own,side30,floor --touches spike,feint --takes M1 --cue scripts\luau\net\looks\MeshTest.luau --out work\meshtest\film`
   (use FxStage's softest touch for the tip; its name and grade are FxStage's).
4. The steep spike and the scrub are frozen-clock checks on the lab's kit (`_G.NETFxKit.kit`, a playtest running,
   one chunk through `netfilm.py --lab --luau`): play MeshTest with `velocity = Vector3.new(2, -50, -10)` (78
   degrees down) and with `Vector3.new(0, -60, 0)`; `kit.setClock(0.3)`, `kit.step()`, capture; `kit.setClock(0.1)`,
   `kit.step()`, capture; `kit.setClock(0.3)`, `kit.step()`, capture; `kit.setClock(nil)` at the end. `stepcap.py`
   captures a frozen frame per camera.
5. Properties, lab against game once the game runs the kit: `net_props_diff.py lab_props.json game_props.json`
   (the mesh rows and the `meshes` counts are compared like every other row).

**The exit bar** (each line is seen on film or on frozen frames, on all three cameras unless it names one):

| # | What must be true | Where it shows |
|---|---|---|
| 1 | The cone sits base-on-contact and opens along the ball's out direction; on the steep and the straight-down spike it holds one orientation from f0 to its end (no roll, no flip between frames). | step 3, step 4 |
| 2 | No ghost frame when `e` jumps backward: the 0.1 capture after 0.3 shows no ring, cone or spiral state from 0.3, and the second 0.3 capture equals the first. | step 4 |
| 3 | The rings sit evenly along the path (4 studs apart, the first 3 studs out) on the hard spike AND on the soft tip (fewer rings, the same spacing), each square to the path where it was left. | step 3, `side30` and `floor` |
| 4 | The rings die in the order they appeared, contact outward. | step 3 |
| 5 | The spiral turns evenly around the shot axis: no roll pop, no wobble of its axis. | step 3, all three cameras |
| 6 | Nothing but the three meshes is drawn, and nothing is left after `Done` (1 s). | step 3 |

A FAIL names its line. What passes here is the mechanism; the placeholder shapes are not the art.
