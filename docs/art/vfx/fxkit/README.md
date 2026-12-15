# FxKit and Looks/Spike: the reference implementation (T-271)

Written by the Architect with the tuned vfx-designer skill v2.3, for Coder C. These are **our own files** (written
fresh for Project NET; nothing from the bought VFX package is in them).

| File | What it is | Goes to |
|---|---|---|
| `FxKit.luau` | The runtime: pool, property bag, effect clock, deterministic switch, opt-outs, recorder. `--!strict`, no `require`. | `src/client/Fx/FxKit.luau` |
| `looks/Spike.luau` | The human's keeper spike (`spike_v2/prototype/N13.luau`) re-expressed 1:1 on FxKit. | `src/client/Fx/Looks/Spike.luau`, **byte for byte** |
| `README.md` | This page: the API, the snapshot format, the deterministic contract, how to register a Look, how N mirrors into Config. | stays here |

The design and the rulings are in `docs/art/vfx/SKILL_V23_PLAN.md`. The short version: a look-dev prototype used to
be free-form code that a coder re-built on the row model, and every re-build drifted. Now the look-dev file **is**
the game file. The lab (`vfx-lab`, a rojo build of the game) and the game run the same `FxKit.luau` and the same
`Looks/<Name>.luau`, so there is nothing to port and nothing to interpret.

**Do not edit `Looks/Spike.luau` in the game.** A change to the look is made in look-dev and arrives as a new handoff
(`look/Spike.luau` + `look/Spike.config.luau` + their sha256). **`FxKit.luau` is copied byte for byte too**
(Architect ruling, 10:5x AM Dec 9): the lab runs this exact file, so the game must run the same bytes or the 1:1
checks compare two different kits. Game-only wiring (settings, FlashGate, the fallback rows, the texture ids, Config)
goes in the `opts` of `FxKit.new` from a controller, never into `FxKit.luau`. If the kit needs a change, say so in
STATUS-C / QUESTIONS: the Architect changes it here and in the skill together, and you copy it again.

## 1. A Look

```lua
-- N:BEGIN
local N = { Seed = 7, Done = 0.95, ... }     -- every number of the look (values only: no calls)
-- N:END
local Look = {}
Look.name = "Spike"
Look.N = N
Look.fallback = { name = "SpikeRows", when = { "ReduceMotion", "LowQuality" } }
function Look.build(ctx, kit)                 -- once per play, on the contact
    local n = Look.N                          -- read N here, never the file-level local
    ...                                       -- kit.emitter / beam / part / light / attachment / onBeat / tex / rand
    return function(e) ... end                -- update: every frame, e = seconds since the contact
end
return Look
```

`ctx` (one table per play):

| Field | What |
|---|---|
| `contact`, `velocity`, `d`, `speed` | Where the ball was hit; its out velocity; `velocity.Unit` (the axis of everything); `velocity.Magnitude`. |
| `pathAt(t)` | The **drawn** ball's position `t` seconds after the contact. Pass the function the ball is drawn from (BallRenderer's track); the ribbon and the head detach from the ball otherwise. |
| `cam()` | The viewer's camera CFrame, now. |
| `clock()` | Seconds since the contact (the value `update(e)` gets). |
| `viewer` | `{ own, impact, flash, reduceFlashing, reduceMotion, lowQuality }` as resolved for this play. |
| `deterministic`, `kind`, `grade` | The switch; what `kit.play` was told. |

A Look never calls `Instance.new`, never reads `os.clock`, never connects to RunService and never draws randomness
outside the kit. The skill's `net_lint.py` refuses a Look that does.

## 2. The kit's API

| Call | Where | What it does |
|---|---|---|
| `FxKit.new(opts)` | Init | Makes a kit: the holder Part, the class defaults (one fresh `Instance.new` per class, read once), the pool. `opts` below. |
| `kit.prewarm(Look, copies)` | Init | Builds `copies` sets of the Look's instances into the pool. Nothing is drawn or emitted. After it, that many simultaneous plays create nothing. |
| `kit.connect()` | Init | `RunService.PreRender:Connect(kit.step)`. Or call `kit.step()` from your own render step. |
| `kit.play(Look, { contact, velocity, pathAt, own, kind?, grade? })` | the contact | Reads the opt-outs, asks the flash gate once, runs `Look.build(ctx, kit)`, then runs the contact frame at exactly `e = 0`. Returns `(id, "played")`, or `(nil, "impact-off")`, or `(nil, "fallback")` after calling `opts.onFallback`. |
| `kit.step()` | every frame | For every live play: due beats (once each, in declared order), then `update(e)`. A play ends when `e > Look.N.Done` and its instances return to the pool. |
| `kit.setClock(e)` / `kit.setClock(nil)` | capture | Freezes the effect clock of every play at `e` seconds since its contact / releases it. A frozen clock never ends a play. |
| `kit.snapshot()` | capture | The recorder: JSON of the latest play (§4). |
| `kit.stop()` | reset | Ends every play now. |
| `kit.deterministic()` | test | Is the switch on (it re-reads the Workspace attribute). |
| `kit.stats()` | test | `{ created, live, pooled }`. |
| `kit.emitter(name, props, cframe?, tags?)` | build | A pooled ParticleEmitter on its own pooled Attachment at world `cframe`. Returns `(emitter, attachment)`. |
| `kit.beam(name, props, a0?, a1?, tags?)` | build | A pooled Beam between its own two pooled Attachments, or between `a0` / `a1` from `kit.attachment` (shared nodes). Returns `(beam, a0, a1)`. |
| `kit.part(name, props, tags?)` | build | A pooled Part. |
| `kit.light(name, props, cframe?, tags?)` | build | A pooled light on its own Attachment; `props.Class` = `"PointLight"` (default), `"SpotLight"`, `"SurfaceLight"`. |
| `kit.attachment(name, cframe?)` | build | A pooled Attachment on the holder (the holder sits at the origin, so its CFrame is the world frame). |
| `kit.onBeat(t, fn)` | build | `fn` runs once on the first frame with `e >= t`. |
| `kit.tex(key)` | build | The content id for a texture key, `""` when there is none (the Look then skips that layer). |
| `kit.rand(lo, hi)`, `kit.randInt(lo, hi)` | build | A script-side draw from the play's seeded stream (`Look.N.Seed`); the midpoint when deterministic. |
| `kit.range(lo, hi?)`, `kit.spread(x, y?)` | build | An emitter's `NumberRange` / `SpreadAngle`; the midpoint / zero when deterministic. |
| `kit.emit(emitter, count)` | build, update | `emitter:Emit(count)`, counted for the recorder. A muted emitter emits nothing. |
| `kit.camDist(pos)`, `kit.nearFade(pos, start, span)` | update | Studs from the viewer's camera; the near-camera fade 0..1 (0 within `start` studs, 1 from `start + span`). |

`opts` for `FxKit.new`:

| Option | The game passes | Default |
|---|---|---|
| `parent` | where the holder Part goes | `Workspace` |
| `textures` | `{ key = "rbxassetid://..." }`: the Look's texture keys mapped to `Config.Anim.Fx.Textures` ids (`""` = not uploaded: that layer is skipped) | `{}` |
| `texturePath` | nothing (look-dev only: `"rbxasset://textures/netlookdev/%s.png"`) | none |
| `viewer` | `function(own) return { impact = ClientSettings.get("ImpactEffects") == true, flash = ClientSettings.get("FlashEffects") == true, reduceFlashing = ClientSettings.get("ReduceFlashing") == true, reduceMotion = <the T-257 setting>, lowQuality = quality() <= LowQuality } end` | everything on |
| `flashGate` | `FlashGate.tryStart` (asked once per play, only when `flash` is on and Reduce flashing is off) | always yes |
| `onFallback` | `function(look, args, reason)`: play `look.fallback.name` (today's spike rows) | none |
| `deterministic` | `Config.Anim.Fx.Deterministic` | false |
| `watchWorkspace` | `RunService:IsStudio()` (honour `Workspace.NetFxDeterministic` only in Studio) | true |
| `record` | `RunService:IsStudio()` (the per-emit log for the snapshot) | true |
| `now`, `camera`, `emit` | nothing (tests inject them) | `os.clock`, `CurrentCamera.CFrame`, `emitter:Emit` |

### What the kit guarantees (each one is a spec row for you)

1. **Pool.** Instances are pooled by (class, layer name). `Instance.new` happens only in the kit (prewarm, or the
   first play that needs one more). Two instances with one name in a Look is an error.
2. **Property bag.** On every acquire the kit writes **every** property in the class's list (`FxKit.CLASSES`): the
   Look's value, else the engine default read once from a fresh instance. So a pooled instance never carries a value
   over, and a property the Look did not set is the engine default, exactly as in look-dev. A property name that is
   not in the list is an error that names it (add it to `CLASSES` to carry it). A listed property this engine build
   cannot read and write back is dropped at Init and reported in the snapshot's `skipped`.
3. **One clock.** `e` is seconds since the contact; the contact frame runs at exactly 0; `kit.setClock` freezes it.
4. **Deterministic switch** (§3).
5. **Opt-outs.** ImpactEffects off: `kit.play` does nothing. FlashEffects off, Reduce flashing on, or a refused
   FlashGate: instances made with the tag `{ flash = true }` (the white core) are acquired but parented outside the
   DataModel, so the Look's code is the same and nothing white is drawn or emitted. Reduce Motion or low quality:
   nothing of the Look runs; `onFallback` gets it.
6. **Recorder** (§4).
7. **Allocation.** `kit.step`, `kit.emit`, `kit.rand`, `kit.camDist` and the clock allocate no table and no closure
   (20000 frames measured flat under Lune). Per play: one `ctx`, three closures, a `Random`, the beat entries.
   Exceptions: the per-emit log (two number arrays that grow, only with `record`), the deterministic collapse of a
   range (test runs), `kit.snapshot` (a string, a capture call). `Looks/Spike.luau`'s `update` makes no table and no
   closure either; it does make CFrame and Color3 values, as N13 did.

## 3. The deterministic contract

On when `opts.deterministic` is true, or (with `watchWorkspace`) when `Workspace:GetAttribute("NetFxDeterministic")`
is true. While on, the kit sets `Workspace.NetFxDeterministicAck = true`; off, it clears it. The lab sets the first
attribute and waits for the second.

| What | Deterministic value |
|---|---|
| Emitter `Lifetime`, `Speed`, `Rotation`, `RotSpeed`, `FlipbookFramerate` | `NumberRange((min + max) / 2)` |
| Emitter `SpreadAngle` | `Vector2.zero` |
| Emitter `FlipbookStartRandom` | `false` |
| Emitter `Size`, `Transparency`, `Squash` envelopes | 0 (each keypoint's value kept) |
| `kit.rand(lo, hi)` | `(lo + hi) / 2` (the stream is not advanced) |
| `kit.randInt(lo, hi)` | `floor((lo + hi) / 2)` |
| `kit.range`, `kit.spread` | the first two rows |

The bag applies the emitter rows to every emitter it writes, so a Look cannot forget. Nothing else changes: counts,
textures, sizes, colours, times and placements stay as written. `FlipbookMode.Random` still picks a random frame (the
engine has no seed).

## 4. The snapshot (`props.json`)

`kit.snapshot()` returns one JSON object for the latest play. Keys are sorted and numbers are rounded to 5 decimals,
so two snapshots of the same state are the same text.

```json
{
 "format": "net-fxkit-props/1", "look": "Spike", "frame": 6, "e": 0.1, "seed": 7,
 "deterministic": true, "frozen": true, "livePlays": 1,
 "ctx": { "contact": [x, y, z], "velocity": [x, y, z], "d": [x, y, z], "speed": 90.8, "cam": [12 numbers], "kind": null, "grade": null },
 "viewer": { "own": true, "flash": true, "reduceFlashing": false },
 "skipped": { "ParticleEmitter": ["FlipbookBlendFrames"] },
 "missingTextures": [],
 "instances": [
  { "index": 1, "kind": "emitter", "class": "ParticleEmitter", "name": "Star", "muted": false,
    "props": { "Lifetime": { "max": 0.22, "min": 0.22 }, "LightInfluence": 0, "Size": [[0, 8.625, 0], [0.15, 10.35, 0], [1, 12.65, 0]], "...": "every property of the class's list" },
    "world": { "at": [12 numbers] },
    "axis": [x, y, z], "axisDotD": 0, "extent": 12.65, "texture": "star", "emitted": 2, "emits": [[0, 2]] }
 ]
}
```

| Field | Meaning |
|---|---|
| `kind` | `emitter`, `beam`, `part`, `light`, `attachment` |
| `props` | Every effective property of `FxKit.CLASSES[class]`, read from the instance at snapshot time. |
| `world` | `at` (emitter / light: its attachment; part; attachment) or `a0` + `a1` (beam): CFrame components, 12 numbers. |
| `axis`, `axisDotD` | Emitter: its emission direction in world space. Beam: the unit chord `a0 -> a1`. Its dot with `d` (1 = along the hit, 0 = across it). `null` for a part or a zero-length beam. |
| `extent` | Emitter: the largest Size keypoint. Beam: the chord's length. Part: its largest side. Studs. |
| `texture` | The texture **key** (`kit.tex`'s), not the id, so the lab's local file and the game's upload compare equal. |
| `emitted`, `emits` | Particles emitted so far; `[seconds since the contact, count]` per `kit.emit`. |
| `muted` | Acquired but not drawn (a flash the viewer or the gate refused). |

Value forms: number; boolean; string; EnumItem as `"Enum.ParticleOrientation.FacingCamera"`; Vector3 `[x, y, z]`;
Vector2 `[x, y]`; Color3 `[r, g, b]` in 0..255; CFrame 12 numbers; NumberRange `{"min", "max"}`; NumberSequence
`[[time, value, envelope], ...]`; ColorSequence `[[time, r, g, b], ...]`.

`props.json` is a list of snapshots: `{ "format": "net-props/1", "source": "kit", "fps": 60, "frames": [<snapshot at
f0>, <f6>, <f12>, <f24>] }`. The FxStage op **`snapshot`** returns exactly that (frames 0, 6, 12, 24 by default):

```lua
-- FxStage "step" { e }:      kit.setClock(args.e); kit.step()
-- FxStage "snapshot" { frames? }:
local out = { format = "net-props/1", source = "kit", fps = 60, frames = {} }
for _, f in args.frames or { 0, 6, 12, 24 } do
    kit.setClock(f / 60)
    kit.step()
    table.insert(out.frames, HttpService:JSONDecode(kit.snapshot()))
end
kit.setClock(nil)
return out
```

## 5. Registering a Look in the game, and N in Config

```lua
-- Init (a client controller)
local FxKit = require(script.Parent.Parent.Fx.FxKit)
local Spike = require(script.Parent.Parent.Fx.Looks.Spike)
Spike.N = Config.Anim.Fx.Looks.Spike           -- the game's numbers live in Config; the Look reads Look.N at build
local kit = FxKit.new({ textures = textures, viewer = viewer, flashGate = FlashGate.tryStart,
    onFallback = playSpikeRows, deterministic = FX.Deterministic == true,
    watchWorkspace = RunService:IsStudio(), record = RunService:IsStudio() })
kit.prewarm(Spike, 2)
kit.connect()
-- the contact (spike, any grade: rows and tiers only choose WHICH Look plays, they never touch a layer's value)
kit.play(Spike, { contact = p0, velocity = vOut, pathAt = drawnPathAt, own = own, kind = "Spike", grade = grade })
```

- **`textures`**: the Look names keys (`star`, `backstar`, `beamstrip2`, `dots`, `streaks`, `rings`, `floor`,
  `stroke`, `ink`, `sparks`: every `Tex = "..."` in N). Map each to its `Config.Anim.Fx.Textures` id; the handoff's
  `textures.manifest.json` has key, file, sha256, layout and mode for the uploads. A key with id `""` skips that
  layer (and the snapshot's `missingTextures` lists it).
- **N in Config**: `Config.Anim.Fx.Looks.Spike` is the Look's N block, verbatim (the handoff's
  `look/Spike.config.luau` is that block as an assignment). The Look keeps its own copy as the default, so the file
  is the same bytes in the lab and in the game; the game assigns `Spike.N = Config...` once at Init.
- **The 1:1 code check** (a row): `sha256(src/client/Fx/Looks/Spike.luau)` equals the handoff's `look.sha256`, and
  the canonical hash of `Config.Anim.Fx.Looks.Spike` equals `look.n_sha256`. The canonical text (the same from Python
  and Luau, tested):

```lua
local function canonical(v: any): string
    local t = type(v)
    if t == "number" then
        return string.format("%.10g", v)
    elseif t == "boolean" then
        return if v then "true" else "false"
    elseif t == "string" then
        return '"' .. v .. '"'
    end
    local parts = {}
    if #v > 0 then
        for i, x in ipairs(v) do parts[i] = canonical(x) end
        return "[" .. table.concat(parts, ",") .. "]"
    end
    local keys = {}
    for k in pairs(v) do table.insert(keys, k) end
    table.sort(keys)
    for i, k in ipairs(keys) do parts[i] = '"' .. k .. '":' .. canonical(v[k]) end
    return "{" .. table.concat(parts, ",") .. "}"
end
-- sha256(canonical(Config.Anim.Fx.Looks.Spike)) == look.n_sha256      (N holds no empty table)
```

  For the files in this folder: `FxKit.luau` sha256 `13656a7668b4aefb6f4da2ac0312f5a8df95b2f0fb5bc8a4f603f4d22df0d5b2` (v2.13.0: + `kit.crossfade` (an alive stack of overlapping, long-lived, cross-fading particle layers with front / glow / back roles), `kit.caps` + `kit.warp` (ParticleEmitter Warp / Detail / AlphaErosion with a capability check and a fallback; OFF in a live game unless the game passes `caps = { warp = true, detail = true }`), `kit.beamSmear` (layered straight Beams scrolling at different speeds); a Look that uses none of them behaves byte for byte as before; v2.12.0 `6a22402e…`: + `kit.spinGroup` (a turning, rising group that emitters ride, LockedToPart), `kit.helixArc` (arcs as curved Beam segments: ink / pale core / soft glow, FaceCamera on), `kit.beamTrio`, `kit.feed` (fed bursts on the effect clock); a Look that uses none of them behaves byte for byte as before; v2.11.3 `6b9b286e…`: + `kit.mesh` opt `pivotOffset` (spin / orbit about an arc's own centre); v2.11.2 `06e827f5…`: + `kit.anchorFrame(anchor)`, the upright player frame (Y world up, Z the flat shot) for emitters / beams / lights, so nothing on a receive leans along the ball's steep flight; v2.11.1 `8b9e7da0…`: LightInfluence defaults to 0 when a Look omits it (Roblox gives 1 for Studio-inserted, 0 for Instance.new; Brightness only acts below 1); v2.11 `c7beab4c…`: + tilted orbits, floor anchor, `maxSize`, `look = "light"`, `kit.tint`, `kit.preload`: `MESHES.md` §9c-9d; v2.9.1 `841b4364…`: + `kit.highlight` / `ctx.character`; v2.7.2 `735300e2…`: glowFade default false after step 2; v2.7.1 `12f4ddf1…`: v2.6's MeshPart mesh layers, the four mesh-trap fixes, the template-SurfaceAppearance fallback and the outCubic / inOutCubic eases: `MESHES.md`; was `ff99b551…` in v2.7, `7015f2b1…` in v2.6, `a86cda58…` before T-275), `looks/Spike.luau` sha256 `b0ced9f2c841e31d4864633eb3871d70cd5c564d53419b28755a0d13f606bc21`, N canonical
  sha256 `b1af0ec533a9b19021f013f9d0fb57fb4e32c720d5aa0b268dd308e612c4dbde` (654 values).
- **The 1:1 property check** (lane A): `net_props_diff.py <the lab's props.json> <the game's FxStage snapshot>` is
  PASS: every layer present on both sides, every property equal.
- **The 1:1 look check**: `net_parity.py`, lab against game, deterministic, f0 to f24; then the film for the human.

## 6. N13.luau section by section

Every section of the prototype and where it is in `looks/Spike.luau` (each section's comment there names its N13
line range). The same layers in the same order, so the script-side random draws come in N13's order from N13's seed.

| N13.luau lines | What it is there | In the Look | N tables |
|---|---|---|---|
| 1-92 | The Ribbon v2 block: its header comment | the header of the ribbon's maths | `N.Ribbon` |
| 93-353 | Ribbon block, pure half: lag, offset, span, heat, nodes, sample, tangents, frame | ribbonNew .. ribbonFrame (the ribbon's maths) | `N.Ribbon` |
| 354-393 | Ribbon.mode / Ribbon.check | not carried (**plumbing**: N13 never calls them (the kit's opt-outs pick the fallback)) | — |
| 394-647 | Ribbon block, view half: build, setClass, write, hide | ribbonLayers + build 4 (kit.attachment / kit.beam) + ribbonWrite / ribbonHide | `N.Ribbon` |
| 648-687 | Take knobs (SCALE, RIBBON_LEN), tex(), the holder Part, c / d / w / u, rng, clamp01, outc | N.Scale, N.Seed; kit.tex; the kit's holder; build's first lines | `N.Curves` |
| 688-698 | The stand-in ball path (G, K, pathAt) | ctx.pathAt (**plumbing**: the stage's stand-in path: the Look flies the path the ball is DRAWN from (ctx.pathAt)) | — |
| 699-764 | Palette, ramp, lifeColors, bodyColors, COLS, TIP / FLAT / MID, nseq | tables(), nseq, lifeColors, bodyColors | `N.Palette`, `N.Ramp`, `N.Curves` |
| 765-820 | Beams: beam, line, arc, helixArc, off | build: beam, line, arc, helixArc | `N.Beam` |
| 821-873 | Particles: screenDeg, ROT_SIGN, emitter, at, onBeat, HEADON, FWD, ringAxis | build: screenDeg, emitter, at; kit.onBeat; N.RotSign / HeadOn / Fwd | — |
| 874-894 | 3a. the painted aimed star | build 3a | `N.Star` |
| 895-911 | 3b. the star behind | build 3b | `N.Back` |
| 912-920 | 3c. spears (made) | build 3c | `N.Spears` |
| 921-973 | 4. the beam ribbon (params, look, texture, tiles) | build 4 | `N.Ribbon` |
| 974-984 | 4c. the glow head | build 4c | `N.Head` |
| 985-1008 | 4c. the glow puffs | build 4c | `N.Puffs` |
| 1009-1030 | 4b. cool speed streaks | build 4b | `N.Streaks` |
| 1031-1068 | 5a. thorny rings + their shock-line cones (made) | build 5a | `N.Thorn` |
| 1069-1085 | 5b. the floor ring | build 5b | `N.Floor` |
| 1086-1091 | 5b'. the floor crown (made) | build 5b' | `N.Crown`, `N.Floor` |
| 1092-1124 | 5c. sonic rings (made), tiltAt | build 5c | `N.Sonic` |
| 1125-1155 | 6. the sweep's two strokes (made) | build 6 | `N.Sweep` |
| 1156-1180 | droplets shed by the sweep | build 6 (droplets) | `N.Drops` |
| 1181-1218 | 7. ink: tongues and flecks | build 7 | `N.Ink` |
| 1219-1241 | 8. sparks | build 8 | `N.Sparks` |
| 1242-1268 | 8b. glints | build 8b | `N.Glints` |
| 1269-1282 | 1. core and 2. lens cross (made) | build 1 / 2 | `N.Core`, `N.Cross` |
| 1283-1296 | The clock: t0, DONE, the beats loop | N.Done; the kit's clock and beats | — |
| 1297-1307 | update 1. core | update 1 | `N.Core` |
| 1308-1334 | update 2. lens cross | update 2 | `N.Cross` |
| 1335-1354 | update 3c. spears | update 3c | `N.Spears` |
| 1355-1373 | update 4. ribbon | update 4 | `N.Ribbon` |
| 1374-1391 | update 4c. the head, the near-camera fade, the puffs | update 4c | `N.Head` |
| 1392-1409 | update 5b'. floor crown | update 5b' | `N.Crown` |
| 1410-1432 | update 5a'. shock cones | update 5a' | `N.Thorn` |
| 1433-1468 | update 5c. sonic rings | update 5c | `N.Sonic` |
| 1469-1497 | update 6. sweeps | update 6 | `N.Sweep` |
| 1498-1509 | update(0), the PreRender loop, Destroy | kit.play / kit.step / the pool | — |

**N coverage** (checked by the skill's `selftest_kit.py`): N13 has 621 numeric literals outside the two ranges that
are not carried (0, 1 and `2 * math.pi` are structure and are not counted). **599 are in N under their section's
table; 22 are plumbing**, listed here with the reason; none is unmapped. N holds 629 numbers and none that N13 does
not write in that section.

| N13 line | Literal(s) | Why it is not in N |
|---|---|---|
| 202 | 3 | a cubic Bezier's handle is a third of the Hermite tangent (maths) |
| 203 | 3 | the same |
| 454 | 3 | the segment state names UNSET / OFF / EDGE / BASE |
| 472 | 3, 4 | the g and b columns of a colour key |
| 712 | 2 | a loop start |
| 715 | 2, 2 | the colour column of a ramp row |
| 740 | 41 | ColSteps + 1 table slots |
| 761 | 2 | the value column of a key |
| 798 | 4, 3, 4 | the cubic Bezier circle-arc handle 4 / 3 tan(angle / 4) (maths) |
| 809 | 4, 3, 4 | the same |
| 810 | 4, 3, 4 | the same |
| 1089 | 15 | Count - 1 (a loop end) |
| 1292 | 1e-06 | the beat's float tolerance: the kit's BEAT_EPS |
| 1325 | 2 | the length column of an arm |

Other plumbing (no number involved): N13's `colorPlain` ribbon colours and its viewer-class table are not carried
(N13 has one class, `all`, white: every viewer sees the same ribbon); the emitter and beam helper defaults are passed
explicitly in each bag; `Position = c` / `WorldPosition = p` writes are kept as they are.

## 7. What is tested, and what only Studio can show

Tested under Lune's roblox library (real Instances and datatypes; 158 cases in `selftest_kit.py`): the bag reset on
re-acquire for every listed property, the deterministic rules, the clock and beats, every opt-out, the pool, the
recorder, the whole Spike Look for 60 frames (emit counts and order, sizes, squareness to `d`, the near-camera fade),
two deterministic runs byte-identical, the canonical hash. `luau-lsp analyze` (strict, Roblox types) and `stylua`
(the repo's settings) are clean on both files.

**Not tested: nothing here has run in Roblox Studio yet.** Check on the first run:

1. `FxKit.new` reports no surprising `skipped` property (Lune's database says every listed one is scriptable).
2. Engine defaults: Lune's default for `LightInfluence` is 0, Roblox's is 1. The Look sets it to 0 in every bag, so
   the result is the same, but the reset-to-default path is only exercised with Roblox's real defaults in Studio.
3. `ParticleEmitter:Emit`, the particles and the Beams themselves (Lune has neither a renderer nor `Emit`).
4. `Attachment.WorldCFrame` / `WorldPosition` writes under the holder (Lune stores them without maths).
5. The attribute changed signal for `NetFxDeterministic` (Lune has none; the kit also re-reads it at every play).
6. The frame-exact capture (`setClock` + stepcap) against a real-time film, and CPU p95 at quality 10 and 1.
7. Roblox's `Random` gives different numbers from the test stand-in, so the random take's exact spear angles are
   only N13's in Studio (same seed, same draw order).
