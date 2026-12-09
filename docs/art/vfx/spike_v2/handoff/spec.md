# VFX handoff: spike (perfect), 2026-12-09

- **Status:** new (a look the game does not have yet)
- **One idea:** a white-hot crack that blooms forward along the ball: an aimed pink star, thorny rings, a shock cone and a forward swirl all square to the hit, a painted beam ribbon with a glowing head that leads the ball, ink thrown back behind it; every part reads from every angle
- **The human's words:** 2026-12-09 01:41: 'This one (N13) is the keeper.' Rules the same night: 01:22 'make it a rule that the effects are always squared with the direction the ball is hit in and the angles are perfect i shouldnt have had to tell you it was off'; 01:30 'make it anothe rule all parts of the vfx should be visible from all angles'. Brief 2026-12-08: maximum effort, beam ribbon, thorny rings, ink, a white-hot first frame.
- **Taste interview:** size = max, ball = dont_care, energy = aggressive, reference = clip, others = same
- **Limits:** no intensity limits set (size, ball cover and duration are reported, not failed). Flash safety (3 a second, under 20 % of the screen) and the player opt-outs always hold.
- **Cost (advisory, not a cap):** 94 particles a touch (phone target 12), 8 grid sheet(s) (target 2), 54 beam layer(s); CPU target 0.3 ms p95: measure in Studio.
- **Ball:** 1.875 studs (x ball = studs / 1.875; after T-252 multiply studs by 1.2267). **Clock:** 60 fps frames from the contact f0.
- **Config read from:** not read (key names from the 2026-12-09 snapshot: pass --config .../src/shared/Config.luau)

## Files

| File | What | sha256 (first 12) |
|---|---|---|
| `clips/spike_N13_own.mp4` | final clip, view own: NET stage (vfx-compare), own preset, quality 10, sync flash cut off | `078ac5d0dc2e` |
| `clips/spike_N13_side30.mp4` | final clip, view others: NET stage, side30 preset (what other players see) | `d3a5b1e4aa7b` |
| `clips/spike_N13_floor.mp4` | final clip, view others: look-dev only: floor camera ON the ball's path at eye height, ball head-on (squareness + visibility check) | `a03fd83046e5` |
| `clips/spike_N13_floor_noball.mp4` | final clip, view others: look-dev only: the floor camera with the ball hidden (the effect alone, head-on) | `dd966f831601` |
| `textures/impact_stars_net_2x2.png` | NEW texture for BackStar (library), upload owed | `e1d6c1f9405a` |
| `textures/spike_beam_strip_net_strip.png` | NEW texture for Ribbon (image-ai), upload owed | `be613d9a117f` |
| `textures/wind_streaks_up_net_2x2.png` | NEW texture for CoolStreaks (library), upload owed | `de7ae42bfed8` |
| `textures/shock_rings_net_2x2.png` | NEW texture for ThornRing (library), upload owed | `cc8079704235` |
| `textures/shockwave_net_4x4.png` | NEW texture for FloorRing (library), upload owed | `6e584dcc051f` |
| `textures/receive_stroke_net_strip.png` | NEW texture for Sweep (image-ai), upload owed | `e568ea368f82` |
| `textures/dots_net_2x2.png` | NEW texture for Droplets (library), upload owed | `925469704b35` |
| `textures/spark_streaks_net_4x4.png` | NEW texture for Sparks (library), upload owed | `2a3e068ec0cd` |
| `textures/dots_net_2x2.png` | NEW texture for GlowPuffs (library), upload owed | `925469704b35` |
| `textures/dots_net_2x2.png` | NEW texture for Glints (library), upload owed | `925469704b35` |
| `gates/spike_N13_own_net.json` | qa.py net result | `1406060e6e2b` |
| `gates/spike_N13_side30_net.json` | qa.py net result | `aa53384e6189` |
| `gates/spike_N13_floor_net.json` | qa.py net result | `a831c223f9b8` |
| `gates/spike_N13_floor_noball_net.json` | qa.py net result | `cc42700ea730` |
| `compare/contact_sheet.jpg` | net_compare.py output | `456af0923b9b` |
| `compare/qa_compare.jpg` | net_compare.py output | `3192c206b245` |
| `compare/side_by_side.mp4` | net_compare.py output | `b0e038f22705` |
| `compare/side_by_side_slow.mp4` | net_compare.py output | `1c61c6ea2031` |
| `compare/verdict.json` | net_compare.py output | `bb8726dc6ccd` |
| `compare/verdict.txt` | net_compare.py output | `32db24045eae` |

## Layers

| # | Layer | Type | Texture | Peak size | Frames (60 fps) | Count own / others | Others | ZOffset | LightEmission | Nearest game layer |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | ImpactCore | core | `CoreFlash` | 2.76 studs = 1.472 x ball | f0-f3 (0.05 s) | 1 / 1 | x1 = 2.76 studs, 0.05 s | 0.3 | 1 | ImpactCore |
| 2 | LensCross | beam | none | 18 studs = 9.6 x ball | f0-f12 (0.2 s) | 4 / 4 | x1 = 18 studs, 0.2 s | 0.4 | 1 | new |
| 3 | ImpactBurst | flipbook | `SpikeStar13` | 12.65 studs = 6.747 x ball | f0-f13.2 (0.22 s) | 2 / 2 | x1 = 12.65 studs, 0.22 s | 0.2 | 0.15 | ImpactBurst |
| 4 | BackStar | flipbook | NEW `textures/impact_stars_net_2x2.png` -> `SpikeBackStar` | 14.95 studs = 7.973 x ball | f1.02-f13.02 (0.2 s) | 1 / 1 | x1 = 14.95 studs, 0.2 s | -0.5 | 0.1 | ImpactBurst (guessed: confirm) |
| 5 | Spears | beam | none | 20.7 studs = 11.04 x ball | f0-f18 (0.3 s) | 6 / 6 | x1 = 20.7 studs, 0.3 s | 0.1 | 0.3 | new |
| 6 | Ribbon | beam | NEW `textures/spike_beam_strip_net_strip.png` -> `SpikeBeamStrip` | 3.56 studs = 1.899 x ball | f0-f27 (0.45 s) | 1 / 1 | x1 = 3.56 studs, 0.45 s | 0 | 0.55 | new |
| 7 | CoolStreaks | sparks | NEW `textures/wind_streaks_up_net_2x2.png` -> `SpikeCoolStreak` | 1.49 studs = 0.795 x ball | f1.02-f16.62 (0.26 s) | 3 / 3 | x1 = 1.49 studs, 0.26 s | 0.05 | 0.4 | Sparks (guessed: confirm) |
| 8 | ThornRing | ring | NEW `textures/shock_rings_net_2x2.png` -> `SpikeThornRing` | 17.25 studs = 9.2 x ball | f1.02-f19.02 (0.3 s) | 2 / 2 | x1 = 17.25 studs, 0.3 s | 0.05 | 0.2 | ShockRing (guessed: confirm) |
| 9 | SonicRings | beam | none | 6 studs = 3.2 x ball | f1.98-f16.98 (0.25 s) | 3 / 3 | x1 = 6 studs, 0.25 s | 0 | 0.3 | new |
| 10 | FloorRing | ring | NEW `textures/shockwave_net_4x4.png` -> `SpikeFloorShock` | 14.95 studs = 7.973 x ball | f1.02-f19.02 (0.3 s) | 1 / 1 | x1 = 14.95 studs, 0.3 s | 0 | 0.1 | FloorRing |
| 11 | Sweep | stroke | NEW `textures/receive_stroke_net_strip.png` -> `SpikeSweepStroke` | 3.4 studs = 1.813 x ball | f1.02-f19.02 (0.3 s) | 2 / 2 | x1 = 3.4 studs, 0.3 s | 0 | 0.3 | Glint (guessed: confirm) |
| 12 | Droplets | sparks | NEW `textures/dots_net_2x2.png` -> `SpikeDroplet` | 1.03 studs = 0.549 x ball | f3-f25.8 (0.38 s) | 9 / 9 | x1 = 1.03 studs, 0.38 s | 0 | 0.3 | Sparks (guessed: confirm) |
| 13 | Ink | ink | `InkFlecks` | 6.9 studs = 3.68 x ball | f0-f24 (0.4 s) | 16 / 16 | x1 = 6.9 studs, 0.4 s | -0.8 | 0 | Ink |
| 14 | Sparks | sparks | NEW `textures/spark_streaks_net_4x4.png` -> `SpikeSparkStreak` | 2.53 studs = 1.349 x ball | f0-f30 (0.5 s) | 10 / 10 | x1 = 2.53 studs, 0.5 s | 0.3 | 0.5 | Sparks |
| 15 | HeadGlow | core | `CoreFlash` | 3.33 studs = 1.776 x ball | f0-f18 (0.3 s) | 1 / 1 | x1 = 3.33 studs, 0.3 s | 0.1 | 1 | new |
| 16 | GlowPuffs | sparks | NEW `textures/dots_net_2x2.png` -> `SpikeDroplet` | 1.95 studs = 1.04 x ball | f1.02-f14.22 (0.22 s) | 34 / 34 | x1 = 1.95 studs, 0.22 s | 0.1 | 0.5 | new |
| 17 | ShockCone | beam | none | 15.52 studs = 8.277 x ball | f1.02-f19.02 (0.3 s) | 24 / 24 | x1 = 15.52 studs, 0.3 s | 0 | 0.3 | new |
| 18 | FloorCrown | beam | none | 3.59 studs = 1.915 x ball | f1.02-f19.02 (0.3 s) | 16 / 16 | x1 = 3.59 studs, 0.3 s | 0 | 0.3 | new |
| 19 | Glints | sparks | NEW `textures/dots_net_2x2.png` -> `SpikeDroplet` | 1.03 studs = 0.549 x ball | f0-f27 (0.45 s) | 12 / 12 | x1 = 1.03 studs, 0.45 s | 0.3 | 0.6 | new |

### ImpactCore (core)

white-hot core on f0: a Neon sphere on the stage, white f0-f1, gone by f3 (flash-gated)

- Size keys (t, studs): `{ { 0, 2.76 }, { 1, 2.76 } }`; x ball: `{ { 0, 1.472 }, { 1, 1.472 } }`
- Colours over life: `#FFFFFF` at 0 -> `#FFE0F4` at 1 (the kind's palette)
- Own: every tier listed, full size. Others (default: the same): x1, 1 particle(s), 0.05 s

```lua
Config.Anim.Fx.Sheets.Look.Spike.ImpactCore.Size = { { 0, 2.76 }, { 1, 2.76 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactCore.Size on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactCore.Color = { { 0, 255, 255, 255 }, { 1, 255, 224, 244 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactCore.Color on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactCore.ZOffset = 0.3 -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactCore.ZOffset on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactCore.LightEmission = 1 -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactCore.LightEmission on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactCore.Lifetime = 0.05 -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactCore.Lifetime on this touch (FxMath.touchLook)
Config.Feedback.Impact.Rows.Spike.perfect.White = true -- check the key
```

### LensCross (beam)

4 camera-facing hairline arms with ink twins; long arm along the ball's screen direction 5->18 studs, pulse x1.6 at 0.03-0.07 s, dies 0.1-0.2 s; head-on the 4 arms go equal (a radial cross, 0.75 x the long arm)

- Size keys (t, studs): `{ { 0, 5 }, { 0.3, 18 }, { 1, 18 } }`; x ball: `{ { 0, 2.667 }, { 0.3, 9.6 }, { 1, 9.6 } }`
- Colours over life: `#FFFFFF` at 0 -> `#FF5FC8` at 0.3 -> `#9B4DFF` at 1 (the kind's palette)
- Own: every tier listed, full size. Others (default: the same): x1, 4 particle(s), 0.2 s

```lua
Config.Anim.Fx.Ribbon.Spike = { Name = "LensCross", Texture = "", Flipbook = "None", Orientation = "FacingCamera", Anchor = "Contact", Along = "None", Offset = 0, EmitAt = 0, Lifetime = 0.2, Count = 4, Size = { { 0, 5 }, { 0.3, 18 }, { 1, 18 } }, Color = { { 0, 255, 255, 255 }, { 0.3, 255, 95, 200 }, { 1, 155, 77, 255 } }, ZOffset = 0.4, LightEmission = 1, LifetimeRange = { 0.1, 0.2 }, Rotation = { 0, 0 }, Comp = true } -- check the key; NEW table: no ribbon key exists in Config yet; shape it as scripts/luau/net/Ribbon.luau's spec and add the type
```

### ImpactBurst (flipbook)

the aimed needle star (your spike_star_aimed_13 v2), two drawings rotated +-14 deg apart, 2.7 studs ahead of the contact along the ball's path; RADIAL (random 0-360 rotation) when the hit comes at the camera (screen-direction length < 0.35)

- Size keys (t, studs): `{ { 0, 8.62 }, { 0.15, 10.35 }, { 1, 12.65 } }`; x ball: `{ { 0, 4.597 }, { 0.15, 5.52 }, { 1, 6.747 } }`
- Colours over life: `#FFFFFF` at 0 -> `#FF3CAF` at 0.11 -> `#9B4DFF` at 0.6 -> `#502496` at 1 (NOT the kind's palette: a Look.Color override)
- Transparency keys: `{ { 0, 0 }, { 0.55, 0 }, { 0.82, 0.45 }, { 1, 1 } }`
- Placement: offset_studs = `2.7`, orientation = `"FacingCamera"`, rotation_deg = `{ -14, 14 }`
- Own: every tier listed, full size. Others (default: the same): x1, 2 particle(s), 0.22 s

```lua
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.Size = { { 0, 8.62 }, { 0.15, 10.35 }, { 1, 12.65 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.Size on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.Color = { { 0, 255, 255, 255 }, { 0.11, 255, 60, 175 }, { 0.6, 155, 77, 255 }, { 1, 80, 36, 150 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.Color on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.ZOffset = 0.2 -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.ZOffset on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.LightEmission = 0.15 -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.LightEmission on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.Transparency = { { 0, 0 }, { 0.55, 0 }, { 0.82, 0.45 }, { 1, 1 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.Transparency on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.Lifetime = 0.22 -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.Lifetime on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.Offset = 2.7 -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.Offset on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.Rotation = { -14, 14 } -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.Rotation on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.Orientation = "FacingCamera" -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.Orientation on this touch (FxMath.touchLook)
Config.Feedback.Impact.Rows.Spike.perfect.Burst = true -- check the key
Config.Feedback.Impact.Rows.Spike.perfect.Size = 12.65 -- check the key; absolute peak studs of the row's main layer
Config.Feedback.Impact.Rows.Spike.perfect.Life = 0.22 -- check the key
Config.Feedback.Impact.Rows.Spike.perfect.Remote.Scale = 1 -- check the key
Config.Anim.Fx.Sheets.Touch.Spike.perfect.ImpactBurst = "SpikeStar13" -- check the key; which sheet this layer draws on this touch
```

### BackStar (flipbook)

a wider faint star behind the main one, rotated +25 deg, 0.017 s late, 6.3 studs ahead; radial head-on like the main star

- Size keys (t, studs): `{ { 0, 6.9 }, { 0.25, 13.8 }, { 1, 14.95 } }`; x ball: `{ { 0, 3.68 }, { 0.25, 7.36 }, { 1, 7.973 } }`
- Colours over life: `#FF5FC8` at 0 -> `#502496` at 1 (NOT the kind's palette: a Look.Color override)
- Transparency keys: `{ { 0, 0.62 }, { 0.35, 0.66 }, { 0.75, 0.92 }, { 1, 1 } }`
- Placement: offset_studs = `6.3`
- Own: every tier listed, full size. Others (default: the same): x1, 1 particle(s), 0.2 s
- **New texture** `textures/impact_stars_net_2x2.png`: origin **library** (library-derived: the PNG never enters the public repo; upload it, commit only the id), layout Grid2x2, mode Random. Upload owed (the human / lane A).

```lua
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.Size = { { 0, 6.9 }, { 0.25, 13.8 }, { 1, 14.95 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.Size on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.Color = { { 0, 255, 95, 200 }, { 1, 80, 36, 150 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.Color on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.ZOffset = -0.5 -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.ZOffset on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.LightEmission = 0.1 -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.LightEmission on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.Transparency = { { 0, 0.62 }, { 0.35, 0.66 }, { 0.75, 0.92 }, { 1, 1 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.Transparency on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.Lifetime = 0.2 -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.Lifetime on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.Offset = 6.3 -- check the key; replaces Config.Anim.Fx.Layers.Spike.ImpactBurst.Offset on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ImpactBurst.EmitAt = 0.017 -- check the key
Config.Feedback.Impact.Rows.Spike.perfect.Burst = true -- check the key
Config.Anim.Fx.Textures.SpikeBackStar = "" -- check the key; upload impact_stars_net_2x2.png as an Image (the human / lane A), then the rbxassetid here
Config.Anim.Fx.Sheets.Layout.SpikeBackStar = { Flipbook = "Grid2x2", Mode = "Random" } -- check the key
Config.Anim.Fx.Sheets.Touch.Spike.perfect.ImpactBurst = "SpikeBackStar" -- check the key; which sheet this layer draws on this touch
```

### Spears (beam)

6 code spears in a 7-22 deg cone centred on the ball's out direction d (N13: was 2-18 deg, which shrank to dots end-on), 10-18 studs, with ink twins; snap on f0, detach after f3, travel out thinning

- Size keys (t, studs): `{ { 0, 20.7 }, { 1, 20.7 } }`; x ball: `{ { 0, 11.04 }, { 1, 11.04 } }`
- Colours over life: `#FFFFFF` at 0 -> `#FF5FC8` at 0.2 -> `#9B4DFF` at 1 (the kind's palette)
- Own: every tier listed, full size. Others (default: the same): x1, 6 particle(s), 0.3 s

```lua
Config.Anim.Fx.Ribbon.Spike = { Name = "Spears", Texture = "", Flipbook = "None", Orientation = "FacingCamera", Anchor = "Contact", Along = "None", Offset = 0, EmitAt = 0, Lifetime = 0.3, Count = 6, Size = { { 0, 20.7 }, { 1, 20.7 } }, Color = { { 0, 255, 255, 255 }, { 0.2, 255, 95, 200 }, { 1, 155, 77, 255 } }, ZOffset = 0.1, LightEmission = 0.3, LifetimeRange = { 0.18, 0.3 }, Rotation = { 0, 0 }, Comp = true } -- check the key; NEW table: no ribbon key exists in Config yet; shape it as scripts/luau/net/Ribbon.luau's spec and add the type
```

### Ribbon (beam)

the beam ribbon (Ribbon v2): Backing ink x1.35, textured Body (your painting P2 spike_beam_strip, second conversion: holes kept, white spine only; one tile per segment, even tiling), untextured Solid spine 0.26, Core 0.07; leads the ball, erodes and cools. Segments 6, Length 0.3, HeadGap 1.9, MaxLag 0.03, LeadTime 0.045, LeadOver 0.10, ErodeTime 0.12, CoolTime 0.12, CoolFloor 0.35; textureSpeed 0.6; release 0.45 s

- Size keys (t, studs): `{ { 0, 3.56 }, { 1, 3.56 } }`; x ball: `{ { 0, 1.899 }, { 1, 1.899 } }`
- Colours over life: `#FFFFFF` at 0 -> `#FFE0F4` at 0.1 -> `#FF5FC8` at 0.35 -> `#9B4DFF` at 1 (the kind's palette)
- Own: every tier listed, full size. Others (default: the same): x1, 1 particle(s), 0.45 s
- **New texture** `textures/spike_beam_strip_net_strip.png`: origin **image-ai**, layout None, mode -. Upload owed (the human / lane A).
- Notes: N10-N13 wear the P2 painting (spike_beam_strip.png, converted to spike_beam_strip_net_strip.png). N9 tried a different tile length per segment and got hard square joins: keep one tile per segment.

```lua
Config.Anim.Fx.Ribbon.Spike = { Name = "Ribbon", Texture = "SpikeBeamStrip", Flipbook = "None", Orientation = "FacingCamera", Anchor = "Contact", Along = "None", Offset = 0, EmitAt = 0, Lifetime = 0.45, Count = 1, Size = { { 0, 3.56 }, { 1, 3.56 } }, Color = { { 0, 255, 255, 255 }, { 0.1, 255, 224, 244 }, { 0.35, 255, 95, 200 }, { 1, 155, 77, 255 } }, ZOffset = 0, LightEmission = 0.55, Rotation = { 0, 0 }, Comp = true } -- check the key; NEW table: no ribbon key exists in Config yet; shape it as scripts/luau/net/Ribbon.luau's spec and add the type
Config.Anim.Fx.Textures.SpikeBeamStrip = "" -- check the key; upload spike_beam_strip_net_strip.png as an Image (the human / lane A), then the rbxassetid here
```

### CoolStreaks (sparks)

3 short cool-blue streaks along the path at 0.03 s, VelocityParallel

- Size keys (t, studs): `{ { 0, 1.49 }, { 1, 0.69 } }`; x ball: `{ { 0, 0.795 }, { 1, 0.368 } }`
- Colours over life: `#FFFFFF` at 0 -> `#96CDFF` at 1 (NOT the kind's palette: a Look.Color override)
- Placement: orientation = `"VelocityParallel"`
- Own: every tier listed, full size. Others (default: the same): x1, 3 particle(s), 0.26 s
- **New texture** `textures/wind_streaks_up_net_2x2.png`: origin **library** (library-derived: the PNG never enters the public repo; upload it, commit only the id), layout Grid2x2, mode Random. Upload owed (the human / lane A).

```lua
Config.Anim.Fx.Sheets.Look.Spike.Sparks.Size = { { 0, 1.49 }, { 1, 0.69 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.Size on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.Color = { { 0, 255, 255, 255 }, { 1, 150, 205, 255 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.Color on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.ZOffset = 0.05 -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.ZOffset on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.LightEmission = 0.4 -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.LightEmission on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.LifetimeRange = { 0.16, 0.26 } -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.LifetimeRange on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.Orientation = "VelocityParallel" -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.Orientation on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.EmitAt = 0.017 -- check the key
Config.Feedback.Impact.Rows.Spike.perfect.Sparks = 3 -- check the key
Config.Feedback.Impact.Rows.Spike.perfect.Remote.Sparks = 3 -- check the key
Config.Anim.Fx.Textures.SpikeCoolStreak = "" -- check the key; upload wind_streaks_up_net_2x2.png as an Image (the human / lane A), then the rbxassetid here
Config.Anim.Fx.Sheets.Layout.SpikeCoolStreak = { Flipbook = "Grid2x2", Mode = "Random" } -- check the key
Config.Anim.Fx.Sheets.Touch.Spike.perfect.Sparks = "SpikeCoolStreak" -- check the key; which sheet this layer draws on this touch
```

### ThornRing (ring)

two thorny shock rings SQUARE to the ball's path (axis = d exactly; N2-N10 had them yawed 35 deg), 3*FWD and 5*FWD studs ahead (FWD 1.8), RotSpeed +-60

- Size keys (t, studs): `{ { 0, 6.44 }, { 0.35, 15.52 }, { 1, 17.25 } }`; x ball: `{ { 0, 3.435 }, { 0.35, 8.277 }, { 1, 9.2 } }`
- Colours over life: `#FFFFFF` at 0 -> `#FF3CAF` at 0.11 -> `#9B4DFF` at 0.6 -> `#502496` at 1 (NOT the kind's palette: a Look.Color override)
- Placement: offset_studs = `{ 3.5, 5.8 }`, orientation = `"VelocityPerpendicular"`
- Own: every tier listed, full size. Others (default: the same): x1, 2 particle(s), 0.3 s
- **New texture** `textures/shock_rings_net_2x2.png`: origin **library** (library-derived: the PNG never enters the public repo; upload it, commit only the id), layout Grid2x2, mode Random. Upload owed (the human / lane A).

```lua
Config.Anim.Fx.Sheets.Look.Spike.ShockRing.Size = { { 0, 6.44 }, { 0.35, 15.52 }, { 1, 17.25 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.ShockRing.Size on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ShockRing.Color = { { 0, 255, 255, 255 }, { 0.11, 255, 60, 175 }, { 0.6, 155, 77, 255 }, { 1, 80, 36, 150 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.ShockRing.Color on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ShockRing.ZOffset = 0.05 -- check the key; replaces Config.Anim.Fx.Layers.Spike.ShockRing.ZOffset on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ShockRing.LightEmission = 0.2 -- check the key; replaces Config.Anim.Fx.Layers.Spike.ShockRing.LightEmission on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ShockRing.LifetimeRange = { 0.26, 0.3 } -- check the key; replaces Config.Anim.Fx.Layers.Spike.ShockRing.LifetimeRange on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ShockRing.Offset = { 3.5, 5.8 } -- check the key; replaces Config.Anim.Fx.Layers.Spike.ShockRing.Offset on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ShockRing.Orientation = "VelocityPerpendicular" -- check the key; replaces Config.Anim.Fx.Layers.Spike.ShockRing.Orientation on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.ShockRing.EmitAt = 0.017 -- check the key
Config.Feedback.Impact.Rows.Spike.perfect.Ring = true -- check the key
Config.Anim.Fx.Textures.SpikeThornRing = "" -- check the key; upload shock_rings_net_2x2.png as an Image (the human / lane A), then the rbxassetid here
Config.Anim.Fx.Sheets.Layout.SpikeThornRing = { Flipbook = "Grid2x2", Mode = "Random" } -- check the key
Config.Anim.Fx.Sheets.Touch.Spike.perfect.ShockRing = "SpikeThornRing" -- check the key; which sheet this layer draws on this touch
```

### SonicRings (beam)

3 thin code rings strung along the path at 0.033 / 0.067 / 0.1 s, each square to the path's tangent there (no yaw); 9 thorns each, raked back along the flight (N13), grow, tear, erode

- Size keys (t, studs): `{ { 0, 6 }, { 1, 6 } }`; x ball: `{ { 0, 3.2 }, { 1, 3.2 } }`
- Colours over life: `#FF5FC8` at 0 -> `#9B4DFF` at 1 (the kind's palette)
- Own: every tier listed, full size. Others (default: the same): x1, 3 particle(s), 0.25 s

```lua
Config.Anim.Fx.Ribbon.Spike = { Name = "SonicRings", Texture = "", Flipbook = "None", Orientation = "FacingCamera", Anchor = "Contact", Along = "None", Offset = 0, EmitAt = 0.033, Lifetime = 0.25, Count = 3, Size = { { 0, 6 }, { 1, 6 } }, Color = { { 0, 255, 95, 200 }, { 1, 155, 77, 255 } }, ZOffset = 0, LightEmission = 0.3, Rotation = { 0, 0 }, Comp = true } -- check the key; NEW table: no ribbon key exists in Config yet; shape it as scripts/luau/net/Ribbon.luau's spec and add the type
```

### FloorRing (ring)

a shockwave on the floor under the contact (2 studs back), aimed straight up; carries a crown of standing strokes (FloorCrown) so it reads from a low camera

- Size keys (t, studs): `{ { 0, 5.75 }, { 1, 14.95 } }`; x ball: `{ { 0, 3.067 }, { 1, 7.973 } }`
- Colours over life: `#FF5FC8` at 0 -> `#9B4DFF` at 1 (the kind's palette)
- Placement: orientation = `"VelocityPerpendicular"`
- Own: every tier listed, full size. Others (default: the same): x1, 1 particle(s), 0.3 s
- **New texture** `textures/shockwave_net_4x4.png`: origin **library** (library-derived: the PNG never enters the public repo; upload it, commit only the id), layout Grid4x4, mode OneShot. Upload owed (the human / lane A).

```lua
Config.Anim.Fx.Sheets.Look.Spike.FloorRing.Size = { { 0, 5.75 }, { 1, 14.95 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.FloorRing.Size on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.FloorRing.Color = { { 0, 255, 95, 200 }, { 1, 155, 77, 255 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.FloorRing.Color on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.FloorRing.ZOffset = 0 -- check the key; replaces Config.Anim.Fx.Layers.Spike.FloorRing.ZOffset on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.FloorRing.LightEmission = 0.1 -- check the key; replaces Config.Anim.Fx.Layers.Spike.FloorRing.LightEmission on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.FloorRing.Lifetime = 0.3 -- check the key; replaces Config.Anim.Fx.Layers.Spike.FloorRing.Lifetime on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.FloorRing.Orientation = "VelocityPerpendicular" -- check the key; replaces Config.Anim.Fx.Layers.Spike.FloorRing.Orientation on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.FloorRing.EmitAt = 0.017 -- check the key
Config.Feedback.Impact.Rows.Spike.perfect.Floor = true -- check the key
Config.Anim.Fx.Textures.SpikeFloorShock = "" -- check the key; upload shockwave_net_4x4.png as an Image (the human / lane A), then the rbxassetid here
Config.Anim.Fx.Sheets.Layout.SpikeFloorShock = { Flipbook = "Grid4x4", Mode = "OneShot" } -- check the key
Config.Anim.Fx.Sheets.Touch.Spike.perfect.FloorRing = "SpikeFloorShock" -- check the key; which sheet this layer draws on this touch
```

### Sweep (stroke)

two swirl strokes around d (one Beam per stroke, <=165 deg each), 300 and -260 deg turns, widths 3.4 / 2.4, radius 4.6 / 3.6 (x1.15); N12: square to the hit (was tilted 25 deg up / 20 deg sideways); N13: each spirals FORWARD along d, 4.83 studs a turn, so it has depth from the side

- Size keys (t, studs): `{ { 0, 3.4 }, { 1, 3.4 } }`; x ball: `{ { 0, 1.813 }, { 1, 1.813 } }`
- Colours over life: `#FF3CAF` at 0 -> `#9B4DFF` at 0.65 -> `#502496` at 1 (NOT the kind's palette: a Look.Color override)
- Own: every tier listed, full size. Others (default: the same): x1, 2 particle(s), 0.3 s
- **New texture** `textures/receive_stroke_net_strip.png`: origin **image-ai**, layout None, mode -. Upload owed (the human / lane A).

```lua
Config.Anim.Fx.Sheets.Look.Spike.Glint.Size = { { 0, 3.4 }, { 1, 3.4 } } -- check the key; replaces Config.Anim.Fx.Layers.Touch.Glint.Size on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Glint.Color = { { 0, 255, 60, 175 }, { 0.65, 155, 77, 255 }, { 1, 80, 36, 150 } } -- check the key; replaces Config.Anim.Fx.Layers.Touch.Glint.Color on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Glint.ZOffset = 0 -- check the key; replaces Config.Anim.Fx.Layers.Touch.Glint.ZOffset on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Glint.LightEmission = 0.3 -- check the key; replaces Config.Anim.Fx.Layers.Touch.Glint.LightEmission on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Glint.LifetimeRange = { 0.26, 0.3 } -- check the key; replaces Config.Anim.Fx.Layers.Touch.Glint.LifetimeRange on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Glint.EmitAt = 0.017 -- check the key
Config.Feedback.Impact.Rows.Spike.perfect.Glints = 2 -- check the key
Config.Feedback.Impact.Rows.Spike.perfect.Remote.Glints = 2 -- check the key
Config.Anim.Fx.Textures.SpikeSweepStroke = "" -- check the key; upload receive_stroke_net_strip.png as an Image (the human / lane A), then the rbxassetid here
Config.Anim.Fx.Sheets.Touch.Spike.perfect.Glint = "SpikeSweepStroke" -- check the key; which sheet this layer draws on this touch
```

### Droplets (sparks)

pink droplets thrown along the ball, 5 at 0.05 s and 4 at 0.1 s

- Size keys (t, studs): `{ { 0, 1.03 }, { 1, 0.1 } }`; x ball: `{ { 0, 0.549 }, { 1, 0.053 } }`
- Colours over life: `#FF5FC8` at 0 -> `#9B4DFF` at 1 (the kind's palette)
- Placement: speed = `{ 11.5, 23 }`
- Own: every tier listed, full size. Others (default: the same): x1, 9 particle(s), 0.38 s
- **New texture** `textures/dots_net_2x2.png`: origin **library** (library-derived: the PNG never enters the public repo; upload it, commit only the id), layout Grid2x2, mode Random. Upload owed (the human / lane A).

```lua
Config.Anim.Fx.Sheets.Look.Spike.Sparks.Size = { { 0, 1.03 }, { 1, 0.1 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.Size on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.Color = { { 0, 255, 95, 200 }, { 1, 155, 77, 255 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.Color on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.ZOffset = 0 -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.ZOffset on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.LightEmission = 0.3 -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.LightEmission on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.LifetimeRange = { 0.22, 0.38 } -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.LifetimeRange on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.Speed = { 11.5, 23 } -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.Speed on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.EmitAt = 0.05 -- check the key
Config.Feedback.Impact.Rows.Spike.perfect.Sparks = 9 -- check the key
Config.Feedback.Impact.Rows.Spike.perfect.Remote.Sparks = 9 -- check the key
Config.Anim.Fx.Textures.SpikeDroplet = "" -- check the key; upload dots_net_2x2.png as an Image (the human / lane A), then the rbxassetid here
Config.Anim.Fx.Sheets.Layout.SpikeDroplet = { Flipbook = "Grid2x2", Mode = "Random" } -- check the key
Config.Anim.Fx.Sheets.Touch.Spike.perfect.Sparks = "SpikeDroplet" -- check the key; which sheet this layer draws on this touch
```

### Ink (ink)

dark ink: 7 big tongues (drift 9-16 studs/s, RotSpeed +-90) + 9 flecks thrown back against the ball

- Size keys (t, studs): `{ { 0, 4.02 }, { 0.15, 6.9 }, { 1, 2.88 } }`; x ball: `{ { 0, 2.144 }, { 0.15, 3.68 }, { 1, 1.536 } }`
- Colours over life: `#1F0B18` at 0 -> `#1F0B18` at 1 (NOT the kind's palette: a Look.Color override)
- Transparency keys: `{ { 0, 0 }, { 0.45, 0.1 }, { 1, 1 } }`
- Placement: speed = `{ 9, 16 }`
- Own: every tier listed, full size. Others (default: the same): x1, 16 particle(s), 0.4 s

```lua
Config.Anim.Fx.Sheets.Look.Spike.Ink.Size = { { 0, 4.02 }, { 0.15, 6.9 }, { 1, 2.88 } } -- check the key; replaces Config.Anim.Fx.Layers.Touch.Ink.Size on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Ink.Color = { { 0, 31, 11, 24 }, { 1, 31, 11, 24 } } -- check the key; replaces Config.Anim.Fx.Layers.Touch.Ink.Color on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Ink.ZOffset = -0.8 -- check the key; replaces Config.Anim.Fx.Layers.Touch.Ink.ZOffset on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Ink.LightEmission = 0 -- check the key; replaces Config.Anim.Fx.Layers.Touch.Ink.LightEmission on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Ink.Transparency = { { 0, 0 }, { 0.45, 0.1 }, { 1, 1 } } -- check the key; replaces Config.Anim.Fx.Layers.Touch.Ink.Transparency on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Ink.LifetimeRange = { 0.24, 0.4 } -- check the key; replaces Config.Anim.Fx.Layers.Touch.Ink.LifetimeRange on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Ink.Speed = { 9, 16 } -- check the key; replaces Config.Anim.Fx.Layers.Touch.Ink.Speed on this touch (FxMath.touchLook)
Config.Feedback.Impact.Rows.Spike.perfect.Ink = 16 -- check the key
Config.Feedback.Impact.Rows.Spike.perfect.Remote.Ink = 16 -- check the key
Config.Anim.Fx.Sheets.Touch.Spike.perfect.Ink = "InkFlecks" -- check the key; which sheet this layer draws on this touch
```

### Sparks (sparks)

10 hot sparks along the ball, VelocityParallel; end-on they shrink, so Glints fly the same cone

- Size keys (t, studs): `{ { 0, 2.53 }, { 1, 0.4 } }`; x ball: `{ { 0, 1.349 }, { 1, 0.213 } }`
- Colours over life: `#FFFFFF` at 0 -> `#FF5FC8` at 0.3 -> `#9B4DFF` at 1 (the kind's palette)
- Placement: orientation = `"VelocityParallel"`, speed = `{ 36.8, 82.8 }`
- Own: every tier listed, full size. Others (default: the same): x1, 10 particle(s), 0.5 s
- **New texture** `textures/spark_streaks_net_4x4.png`: origin **library** (library-derived: the PNG never enters the public repo; upload it, commit only the id), layout Grid4x4, mode Random. Upload owed (the human / lane A).

```lua
Config.Anim.Fx.Sheets.Look.Spike.Sparks.Size = { { 0, 2.53 }, { 1, 0.4 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.Size on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.Color = { { 0, 255, 255, 255 }, { 0.3, 255, 95, 200 }, { 1, 155, 77, 255 } } -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.Color on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.ZOffset = 0.3 -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.ZOffset on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.LightEmission = 0.5 -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.LightEmission on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.LifetimeRange = { 0.2, 0.5 } -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.LifetimeRange on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.Speed = { 36.8, 82.8 } -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.Speed on this touch (FxMath.touchLook)
Config.Anim.Fx.Sheets.Look.Spike.Sparks.Orientation = "VelocityParallel" -- check the key; replaces Config.Anim.Fx.Layers.Spike.Sparks.Orientation on this touch (FxMath.touchLook)
Config.Feedback.Impact.Rows.Spike.perfect.Sparks = 10 -- check the key
Config.Feedback.Impact.Rows.Spike.perfect.Remote.Sparks = 10 -- check the key
Config.Anim.Fx.Textures.SpikeSparkStreak = "" -- check the key; upload spark_streaks_net_4x4.png as an Image (the human / lane A), then the rbxassetid here
Config.Anim.Fx.Sheets.Layout.SpikeSparkStreak = { Flipbook = "Grid4x4", Mode = "Random" } -- check the key
Config.Anim.Fx.Sheets.Touch.Spike.perfect.Sparks = "SpikeSparkStreak" -- check the key; which sheet this layer draws on this touch
```

### HeadGlow (core)

(N13) a camera-facing pink glow riding the ball for 0.3 s (a Neon sphere on the stage): the ribbon's head, so the trail reads end-on from own and head-on from the floor. Fades over its last 9 studs to any camera (flash safety: unfaded it washed 38.8 % of the floor view). On the stage it was an untextured Neon sphere; CoreFlash (the existing core key) is the proposed sprite in game

- Size keys (t, studs): `{ { 0, 3.33 }, { 1, 3.33 } }`; x ball: `{ { 0, 1.776 }, { 1, 1.776 } }`
- Colours over life: `#FF3CAF` at 0 -> `#9B4DFF` at 1 (NOT the kind's palette: a Look.Color override)
- Transparency keys: `{ { 0, 0.4 }, { 0.4, 0.4 }, { 1, 1 } }`
- Own: every tier listed, full size. Others (default: the same): x1, 1 particle(s), 0.3 s

```lua
Config.Anim.Fx.Layers.Touch.HeadGlow = { Name = "HeadGlow", Texture = "CoreFlash", Flipbook = "None", Orientation = "FacingCamera", Anchor = "Contact", Along = "None", Offset = 0, EmitAt = 0, Lifetime = 0.3, Count = 1, Size = { { 0, 3.33 }, { 1, 3.33 } }, Color = { { 0, 255, 60, 175 }, { 1, 155, 77, 255 } }, ZOffset = 0.1, LightEmission = 1, Transparency = { { 0, 0.4 }, { 0.4, 0.4 }, { 1, 1 } }, Rotation = { 0, 0 }, Comp = true } -- check the key; NEW layer row (FxMath.Layer) appended to Layers.Touch; it also needs a count key in the row (Config.Feedback.Impact.Rows.Spike.<row>.HeadGlows) and SpikeFxModel.touchView reading it
Config.Feedback.Impact.Rows.Spike.perfect.HeadGlows = 1 -- check the key; NEW count key
Config.Feedback.Impact.Rows.Spike.perfect.Remote.HeadGlows = 1 -- check the key
```

### GlowPuffs (sparks)

(N13) 2 glow puffs a frame left on the path from 0.015 s to 0.3 s (none within 10 studs of a camera): the trail's dotted body, camera-facing

- Size keys (t, studs): `{ { 0, 1.95 }, { 1, 0.34 } }`; x ball: `{ { 0, 1.04 }, { 1, 0.181 } }`
- Colours over life: `#FF3CAF` at 0 -> `#9B4DFF` at 1 (NOT the kind's palette: a Look.Color override)
- Transparency keys: `{ { 0, 0.1 }, { 0.6, 0.35 }, { 1, 1 } }`
- Placement: orientation = `"FacingCamera"`, speed = `{ 0, 0 }`
- Own: every tier listed, full size. Others (default: the same): x1, 34 particle(s), 0.22 s
- **New texture** `textures/dots_net_2x2.png`: origin **library** (library-derived: the PNG never enters the public repo; upload it, commit only the id), layout Grid2x2, mode Random. Upload owed (the human / lane A).

```lua
Config.Anim.Fx.Layers.Touch.GlowPuffs = { Name = "GlowPuffs", Texture = "SpikeDroplet", Flipbook = "Grid2x2", Orientation = "FacingCamera", Anchor = "Contact", Along = "None", Offset = 0, EmitAt = 0.017, Lifetime = 0.22, Count = 34, Size = { { 0, 1.95 }, { 1, 0.34 } }, Color = { { 0, 255, 60, 175 }, { 1, 155, 77, 255 } }, ZOffset = 0.1, LightEmission = 0.5, Transparency = { { 0, 0.1 }, { 0.6, 0.35 }, { 1, 1 } }, LifetimeRange = { 0.12, 0.22 }, Speed = { 0, 0 }, Rotation = { 0, 0 }, Comp = true } -- check the key; NEW layer row (FxMath.Layer) appended to Layers.Touch; it also needs a count key in the row (Config.Feedback.Impact.Rows.Spike.<row>.GlowPuffss) and SpikeFxModel.touchView reading it
Config.Feedback.Impact.Rows.Spike.perfect.GlowPuffss = 34 -- check the key; NEW count key
Config.Feedback.Impact.Rows.Spike.perfect.Remote.GlowPuffss = 34 -- check the key
Config.Anim.Fx.Textures.SpikeDroplet = "" -- check the key; upload dots_net_2x2.png as an Image (the human / lane A), then the rbxassetid here
Config.Anim.Fx.Sheets.Layout.SpikeDroplet = { Flipbook = "Grid2x2", Mode = "Random" } -- check the key
```

### ShockCone (beam)

(N13) per thorny ring, 12 shock lines evenly around d, from 1.2 studs behind the ring to 2.2 ahead (x1.15), flaring from 0.4 R to R: spokes from the front, a cone with depth from the side, where the flat ring is a line

- Size keys (t, studs): `{ { 0, 15.52 }, { 1, 15.52 } }`; x ball: `{ { 0, 8.277 }, { 1, 8.277 } }`
- Colours over life: `#FF3CAF` at 0 -> `#9B4DFF` at 0.6 -> `#502496` at 1 (NOT the kind's palette: a Look.Color override)
- Own: every tier listed, full size. Others (default: the same): x1, 24 particle(s), 0.3 s

```lua
Config.Anim.Fx.Ribbon.Spike = { Name = "ShockCone", Texture = "", Flipbook = "None", Orientation = "FacingCamera", Anchor = "Contact", Along = "None", Offset = 0, EmitAt = 0.017, Lifetime = 0.3, Count = 24, Size = { { 0, 15.52 }, { 1, 15.52 } }, Color = { { 0, 255, 60, 175 }, { 0.6, 155, 77, 255 }, { 1, 80, 36, 150 } }, ZOffset = 0, LightEmission = 0.3, LifetimeRange = { 0.26, 0.3 }, Rotation = { 0, 0 }, Comp = true } -- check the key; NEW table: no ribbon key exists in Config yet; shape it as scripts/luau/net/Ribbon.luau's spec and add the type
```

### FloorCrown (beam)

(N13) 16 strokes standing on the floor ring's radius (2.4 -> 6.1 studs), up to ~3.6 studs tall leaning out, shrinking with the ring: the floor ring has height from a low camera

- Size keys (t, studs): `{ { 0, 3.59 }, { 1, 3.59 } }`; x ball: `{ { 0, 1.915 }, { 1, 1.915 } }`
- Colours over life: `#FF3CAF` at 0 -> `#9B4DFF` at 0.6 -> `#502496` at 1 (NOT the kind's palette: a Look.Color override)
- Own: every tier listed, full size. Others (default: the same): x1, 16 particle(s), 0.3 s

```lua
Config.Anim.Fx.Ribbon.Spike = { Name = "FloorCrown", Texture = "", Flipbook = "None", Orientation = "FacingCamera", Anchor = "Contact", Along = "None", Offset = 0, EmitAt = 0.017, Lifetime = 0.3, Count = 16, Size = { { 0, 3.59 }, { 1, 3.59 } }, Color = { { 0, 255, 60, 175 }, { 0.6, 155, 77, 255 }, { 1, 80, 36, 150 } }, ZOffset = 0, LightEmission = 0.3, Rotation = { 0, 0 }, Comp = true } -- check the key; NEW table: no ribbon key exists in Config yet; shape it as scripts/luau/net/Ribbon.luau's spec and add the type
```

### Glints (sparks)

(N13) 12 round camera-facing glints flying the sparks' cone (35 deg spread, 8 on f0 + 4 on f1), falling: the sparks/streaks read end-on

- Size keys (t, studs): `{ { 0, 1.03 }, { 1, 0.15 } }`; x ball: `{ { 0, 0.549 }, { 1, 0.08 } }`
- Colours over life: `#FFFFFF` at 0 -> `#FF5FC8` at 0.1 -> `#9B4DFF` at 1 (the kind's palette)
- Transparency keys: `{ { 0, 0 }, { 0.7, 0.15 }, { 1, 1 } }`
- Placement: orientation = `"FacingCamera"`, speed = `{ 34.5, 80.5 }`, spread_deg = `35`, drag = `6`
- Own: every tier listed, full size. Others (default: the same): x1, 12 particle(s), 0.45 s
- **New texture** `textures/dots_net_2x2.png`: origin **library** (library-derived: the PNG never enters the public repo; upload it, commit only the id), layout Grid2x2, mode Random. Upload owed (the human / lane A).

```lua
Config.Anim.Fx.Layers.Touch.Glints = { Name = "Glints", Texture = "SpikeDroplet", Flipbook = "Grid2x2", Orientation = "FacingCamera", Anchor = "Contact", Along = "None", Offset = 0, EmitAt = 0, Lifetime = 0.45, Count = 12, Size = { { 0, 1.03 }, { 1, 0.15 } }, Color = { { 0, 255, 255, 255 }, { 0.1, 255, 95, 200 }, { 1, 155, 77, 255 } }, ZOffset = 0.3, LightEmission = 0.6, Transparency = { { 0, 0 }, { 0.7, 0.15 }, { 1, 1 } }, LifetimeRange = { 0.2, 0.45 }, Speed = { 34.5, 80.5 }, SpreadDeg = 35, Drag = 6, Rotation = { 0, 0 }, Comp = true } -- check the key; NEW layer row (FxMath.Layer) appended to Layers.Touch; it also needs a count key in the row (Config.Feedback.Impact.Rows.Spike.<row>.Glintss) and SpikeFxModel.touchView reading it
Config.Feedback.Impact.Rows.Spike.perfect.Glintss = 12 -- check the key; NEW count key
Config.Feedback.Impact.Rows.Spike.perfect.Remote.Glintss = 12 -- check the key
Config.Anim.Fx.Textures.SpikeDroplet = "" -- check the key; upload dots_net_2x2.png as an Image (the human / lane A), then the rbxassetid here
Config.Anim.Fx.Sheets.Layout.SpikeDroplet = { Flipbook = "Grid2x2", Mode = "Random" } -- check the key
```

## Gates (qa.py net)

**`clips/spike_N13_own.mp4`** (view own): **PASS**

| Gate | Verdict (INFO = reported, no limit set) | Measured | Limit / source |
|---|---|---|---|
| ball | INFO | the effect covers the ball's core 100% for 7 frames from 0.450 s (reported; a limit only with --limits ball) | advisory: no ball limit set |
| flash_area | PASS | largest flash 8.37% of the screen | XAG 118 / WCAG 2.3.1 |
| flash_rate | PASS | 1 flash starts, at most 1 in any 1 s (limit 3): 0.40 | WCAG 2.3.1, Config.FlashLimit.MaxPerSecond |
| red | PASS | no saturated-red effect | R8, XAG 118 red flash |
| duration | INFO | 0.40s spike: visible 0.400 s round the contact (whole frame 0.400 s, incl. any trail); the sheet starts from 0.30 s (reported, not a limit) | advisory: no duration limit set (the sheets start from 0.30 s) |
| size | INFO | 0.40s spike (own): bbox long side 11.14 x the ball = 20.89 studs or more (it reaches the measuring zone's edge); the sheet starts from 3.3-5.5 studs (a starting point, not a cap; reported, not a limit) | advisory: no size limit set (sheet sizes are starting points) |
| freeze | PASS | the effect moves every frame it shows | HS 4 frames [tune] |
| stats | PASS | peaks in its first quarter | R7 |

**`clips/spike_N13_side30.mp4`** (view others): **PASS**

| Gate | Verdict (INFO = reported, no limit set) | Measured | Limit / source |
|---|---|---|---|
| ball | INFO | the effect covers the ball's core 15% for 2 frames from 0.733 s (reported; a limit only with --limits ball) | advisory: no ball limit set |
| flash_area | PASS | largest flash 2.79% of the screen | XAG 118 / WCAG 2.3.1 |
| flash_rate | PASS | 2 flash starts, at most 2 in any 1 s (limit 3): 0.38, 0.52 | WCAG 2.3.1, Config.FlashLimit.MaxPerSecond |
| red | PASS | no saturated-red effect | R8, XAG 118 red flash |
| duration | INFO | 0.40s spike: visible 0.283 s round the contact (whole frame 0.550 s, incl. any trail); the sheet starts from 0.30 s (reported, not a limit) | advisory: no duration limit set (the sheets start from 0.30 s) |
| size | INFO | 0.40s spike: not gated, the ball is 5 px (under 8) | advisory: no size limit set (sheet sizes are starting points) |
| freeze | PASS | the effect moves every frame it shows | HS 4 frames [tune] |
| stats | PASS | peaks in its first quarter | R7 |

**`clips/spike_N13_floor.mp4`** (view others): **PASS**

| Gate | Verdict (INFO = reported, no limit set) | Measured | Limit / source |
|---|---|---|---|
| ball | INFO | max cover 8% over 5 frames with the ball found | advisory: no ball limit set |
| flash_area | PASS | largest flash 6.89% of the screen | XAG 118 / WCAG 2.3.1 |
| flash_rate | PASS | 1 flash starts, at most 1 in any 1 s (limit 3): 0.38 | WCAG 2.3.1, Config.FlashLimit.MaxPerSecond |
| red | PASS | no saturated-red effect | R8, XAG 118 red flash |
| duration | INFO | 0.40s spike: visible 0.567 s round the contact (whole frame 0.567 s, incl. any trail); the sheet starts from 0.30 s (reported, not a limit) | advisory: no duration limit set (the sheets start from 0.30 s) |
| size | INFO | 0.40s spike: not gated, the ball is 4 px (under 8) | advisory: no size limit set (sheet sizes are starting points) |
| freeze | PASS | the effect moves every frame it shows | HS 4 frames [tune] |
| stats | WARN | 0.40s: peaks at 41% of its life (peak early: the first quarter) | craft: peak early; R4 others readable (advisory) |

**`clips/spike_N13_floor_noball.mp4`** (view others): **PASS**

| Gate | Verdict (INFO = reported, no limit set) | Measured | Limit / source |
|---|---|---|---|
| ball | SKIP | the ball was not found (hue 40-60, sat >= 0.5): out of shot or under 3 px | advisory: no ball limit set |
| flash_area | PASS | largest flash 2.02% of the screen | XAG 118 / WCAG 2.3.1 |
| flash_rate | PASS | 1 flash starts, at most 1 in any 1 s (limit 3): 0.40 | WCAG 2.3.1, Config.FlashLimit.MaxPerSecond |
| red | PASS | no saturated-red effect | R8, XAG 118 red flash |
| duration | INFO | 0.40s spike: visible 0.567 s round the contact; the sheet starts from 0.30 s (reported, not a limit) | advisory: no duration limit set (the sheets start from 0.30 s) |
| size | INFO | 0.40s spike: not gated, the ball is 0 px (under 8) | advisory: no size limit set (sheet sizes are starting points) |
| freeze | PASS | the effect moves every frame it shows | HS 4 frames [tune] |
| stats | WARN | 0.40s: peaks at 41% of its life (peak early: the first quarter) | craft: peak early; R4 others readable (advisory) |

## A/B (net_compare.py)

Winner: **N13**. N13 is more layered (4 of 4 tonal layers vs 2: dark ink / rim, colour body, light body, white-hot core) / N13 has more impact (its peak takes 10.1% of the frame vs 9.5%)

Files in `compare/`: `contact_sheet.jpg`, `qa_compare.jpg`, `side_by_side.mp4`, `side_by_side_slow.mp4`, `verdict.json`, `verdict.txt`

## Checks

- WARN layers[1] LensCross: light_emission 1 on a beam of 18 studs: additive bodies sum toward white where they overlap; fine as a choice, the flash gate on the clip decides
- WARN layers[2] ImpactBurst: only 82% of its peak size in the first quarter of its life: snap to ~95 % on f0, peak early (craft)
- WARN layers[2] ImpactBurst: light_emission 0.15 on a flipbook of 12.65 studs: additive bodies sum toward white where they overlap; fine as a choice, the flash gate on the clip decides
- WARN layers[3] BackStar: light_emission 0.1 on a flipbook of 14.95 studs: additive bodies sum toward white where they overlap; fine as a choice, the flash gate on the clip decides
- WARN layers[4] Spears: light_emission 0.3 on a beam of 20.7 studs: additive bodies sum toward white where they overlap; fine as a choice, the flash gate on the clip decides
- WARN layers[5] Ribbon: ends at 0.450 s = f27 (the sheets start from 0.30 s; reported, no duration limit set)
- WARN layers[5] Ribbon: light_emission 0.55 on a beam of 3.56 studs: additive bodies sum toward white where they overlap; fine as a choice, the flash gate on the clip decides
- WARN layers[7] ThornRing: ends at 0.317 s = f19 (the sheets start from 0.30 s; reported, no duration limit set)
- WARN layers[7] ThornRing: light_emission 0.2 on a ring of 17.25 studs: additive bodies sum toward white where they overlap; fine as a choice, the flash gate on the clip decides
- WARN layers[8] SonicRings: light_emission 0.3 on a beam of 6 studs: additive bodies sum toward white where they overlap; fine as a choice, the flash gate on the clip decides
- WARN layers[9] FloorRing: ends at 0.317 s = f19 (the sheets start from 0.30 s; reported, no duration limit set)
- WARN layers[9] FloorRing: light_emission 0.1 on a ring of 14.95 studs: additive bodies sum toward white where they overlap; fine as a choice, the flash gate on the clip decides
- WARN layers[10] Sweep: ends at 0.317 s = f19 (the sheets start from 0.30 s; reported, no duration limit set)
- WARN layers[10] Sweep: light_emission 0.3 on a stroke of 3.4 studs: additive bodies sum toward white where they overlap; fine as a choice, the flash gate on the clip decides
- WARN layers[11] Droplets: ends at 0.430 s = f26 (the sheets start from 0.30 s; reported, no duration limit set)
- WARN layers[12] Ink: ends at 0.400 s = f24 (the sheets start from 0.30 s; reported, no duration limit set)
- WARN layers[13] Sparks: ends at 0.500 s = f30 (the sheets start from 0.30 s; reported, no duration limit set)
- WARN layers[16] ShockCone: ends at 0.317 s = f19 (the sheets start from 0.30 s; reported, no duration limit set)
- WARN layers[16] ShockCone: light_emission 0.3 on a beam of 15.52 studs: additive bodies sum toward white where they overlap; fine as a choice, the flash gate on the clip decides
- WARN layers[17] FloorCrown: ends at 0.317 s = f19 (the sheets start from 0.30 s; reported, no duration limit set)
- WARN layers[17] FloorCrown: light_emission 0.3 on a beam of 3.59 studs: additive bodies sum toward white where they overlap; fine as a choice, the flash gate on the clip decides
- WARN layers[18] Glints: ends at 0.450 s = f27 (the sheets start from 0.30 s; reported, no duration limit set)
- WARN layers: cost: 94 particles a touch on the own view (phone target 12; advisory: measure it on a phone)
- WARN layers: cost: 8 live flipbook grid sheets (SpikeStar13, SpikeBackStar, SpikeCoolStreak, SpikeThornRing, SpikeFloorShock, SpikeDroplet, InkFlecks, SpikeSparkStreak) (phone target 2; advisory: a low-memory phone may drop flipbooks, the first frame must read)
- WARN gates spike_N13_floor_noball.mp4: not measured: ball

## Still owed to Studio (lane A)

- upload the new texture(s) as Image assets; ids into Config.Anim.Fx.Textures
- the Rotation zero and sign (+x along v_out; ParticleEmitter.Rotation positive turns COUNTER-clockwise on screen: a clockwise assumption mirrors the burst)
- the Squash sign with VelocityParallel
- a ring / shockwave emitter aimed exactly straight up drew nothing in one Studio test (2 deg of tilt fixed it): check every flat ring
- sizes at 10 / 30 / 60 studs
- graphics quality 1
- a 30 fps phone strip (cell skipping)
- the hitter's own camera (it looks along v_out)
- the flash gate on a rally (3 spikes in a second)
- the player opt-outs: Reduce Motion, FlashEffects, ImpactEffects, ScreenEffects
- two clients: every viewer sees the same effect (unless the interview said others smaller)
- cost on a phone (PerfProbe: particles, beams, CPU p95), reported, not capped

## Open points for the Architect

- A STAGE take (vfx-compare look-dev court, its own sky and light), not a game film: the game film and its gates are still owed to lane A.
- Two rules from the human (2026-12-09), now in the vfx-designer skill (SKILL.md 2.10, 2.11), apply to the game build: (1) every ring, swirl, cone and spiral is built around d = the ball's out direction (the path tangent at later beats) with NO tilt; (2) every part must read from every camera (own, side, floor head-on): flat parts get depth or a camera-facing twin, long parts a camera-facing head, aimed sprites go radial head-on.
- Flash: the burst sits forward along the ball (1.7-6 studs ahead of the contact) because centred on the contact it covered 35-42 % of the own screen. Keep that offset. N13 worst flash 8.4 % (own); HeadGlow must keep its near-camera fade (a receiver the ball flies at).
- New layers (HeadGlow, GlowPuffs, ShockCone, FloorCrown, Glints, plus LensCross, Spears, SonicRings, Ribbon from N7) are code work: SpikeFxModel needs a view for each (net-runtime.md).
- Textures on the stage: SpikeStar13 = ours spike_star_aimed_13_net_4x4_v2, InkFlecks = ours ink_flecks_net_2x2_v3, Ribbon body = the P2 painting (SpikeBeamStrip, new). If the repo's keys still hold older art, they need a re-upload.
- The flat ThornRing seen exactly side-on is still a line (a ring square to the hit must be); from the side the ShockCone carries it. If the human wants the ring itself to show side-on, swap it for a ring with depth (a short tube).
- Rotation sign unverified (ROT_SIGN=+1 assumed counter-clockwise).
- Config keys come from the exporter's snapshot (2026-12-09), not the live Config.luau: the human said never to touch the game repo, so --config was not passed. Check each key.
- Cost is far over the phone target (about 120 beams incl. ribbon / lens / spears / sonic rings / shock cones / crown / sweeps, ~16 emitters, 94 particles a touch on the own view (the exporter's count), 8 grid sheets). Fallback for phones / quality <= 4: drop BackStar, SonicRings, Sweep 2, CoolStreaks, the lens-cross ink twins and GlowPuffs; ShockCone 6 lines, FloorCrown 8; halve Spears and Droplets. Keep HeadGlow (it is what makes the trail read from the hitter's view).

---
Made by net_export.py (vfx-designer, NET edition). Numbers are proposals: they go into `src/shared/Config.luau` through a task, with `-- T-### TUNE` comments. Textures are uploaded by the human or lane A; only asset ids enter the repo.
