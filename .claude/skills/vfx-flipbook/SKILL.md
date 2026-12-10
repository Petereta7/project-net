---
name: vfx-flipbook
description: Make or review game VFX for Roblox, especially Project NET (anime-style volleyball). Use it whenever someone asks to make, draw, generate, fix or review a Roblox VFX sprite sheet, flipbook, smear, slash, impact burst, shockwave ring, sparks, speed lines, trail or beam spec, or ParticleEmitter settings, and whenever an effect's colours, readability, timing, flash safety or mobile cost is in question. Includes scripts that generate 1024x1024 flipbook sheets from presets, validate a sheet (PASS/FAIL with reasons) and print the matching Luau emitter config.
---

# Roblox VFX flipbooks (Project NET)

Effects art and effect specs that work first time in Roblox: the right texture, readable on our sky and court, cheap on
a phone, safe for photosensitive players. This file covers the procedure and the numbers. The detail and every source
are in `references/`.

## When the request arrives

- **Make a sheet**: follow the procedure below.
- **Review a sheet or spec**: run `scripts/check_sheet.py` and `scripts/check_motion.py`, watch the motion GIFs (never
  only the still preview), then go through the rules section. Report FAILs first, then WARNs, then taste.
- **Spec only** (emitter, trail, beam, Highlight): `references/roblox_api.md` §7, `references/impact_tiers.md`, and
  `scripts/emitter_spec.py`.

In the Project NET repo, the Architect owns `docs/**` (art lives in `docs/art/vfx/`, generators in
`docs/art/vfx/src/`) and the Coder owns `src/**`. Gameplay and VFX numbers go in `src/shared/Config.luau` only. Only
the human uploads images and publishes.

## Procedure

1. **Pin the effect down** before drawing:
   - which touch and tier (`references/impact_tiers.md`);
   - size in studs, Lifetime (≤ 0.3 s; peak in the first 25 %);
   - who sees it (own / teammate / remote);
   - what it must never cover (the ball, the net).
   Check `references/effect_recipes.md` §3 for an existing recipe.
2. **Choose the grid**, the smallest that holds your drawings. Every flipbook is 1024² and costs the same memory:
   - **2×2** (512 px cells): ≤ 4 drawings, the crispest; run smear, block, small bursts.
   - **4×4** (256 px): uneven holds or 5–8 drawings; arm swing, burst, ring, sparks.
   - **8×8** (128 px): only for 16+ distinct drawings, and small or far effects.
3. **Plan the timing as drawings × holds.** OneShot gives each cell Lifetime ÷ cells. Hold a drawing by repeating it
   across cells. Keep every distinct drawing ≥ 33 ms on screen by default, or a 30 fps phone may skip it (in-betweens of one motion may run faster; the human, Dec 9: the creator can remove this limit in the look-dev interview, D9). Anime "on 2s" is 83 ms per
   drawing; impacts run faster (30–80 ms).
4. **Generate:**
   ```
   python3 scripts/make_sheet.py --preset burst --layout 4x4 --lifetime 0.3 --out out/burst_4x4.png
   ```
   - Presets: `smear`, `burst`, `ring`, `sparks`, `speedlines`. Tune with `--param` (e.g. `spread=70 direction=20`,
     `squash=0.35`, `sweep=190`).
   - Set holds with `--holds 2,4,3,3,2,2`, mirror the art with `--mirror`, choose a palette with `--palette`.
   - For a new shape, write a `draw(ctx)` function and pass `--draw file.py:draw` (API and a tested example in
     `references/effect_recipes.md` §5).
   - Output is deterministic (`--seed`). It writes the sheet plus `<out>_preview.png`: each cell enlarged over our sky
     and court, numbered, with its drawing and hold, and the padding line dashed.
5. **Validate:**
   ```
   python3 scripts/check_sheet.py out/burst_4x4.png --layout 4x4 --lifetime 0.3
   ```
   Exit 0 = PASS. Fix every FAIL. Read every WARN and fix it or say why it stays.
6. **Look at the preview yourself** (open the PNG). Judge it like an effects animator:
   - Does the silhouette read in frame 1?
   - Is the head or leading edge the brightest and widest part?
   - Uneven spacing, no tangents, no symmetry?
   - Does it erode into fragments rather than fade?
   - Does it read on both the sky half and the court half?
   Iterate until it does.
7. **See it move. Never judge an effect from the contact sheet.** A still sheet can't show whether a single drawing
   reads as a sticker, whether the ball covers it, or which cells a 30 fps phone drops.
   - Write the motion spec: `<sheet>.motion.json` next to the sheet, or a touch in the pass's `motion.json` (all the
     touch's layers together: burst + ring + sparks + flecks + trail). Start from
     `python3 scripts/motion_preview.py --template out/burst_4x4.png --layout 4x4 --lifetime 0.22 --size 5`.
     The schema is in the script's header.
   - Render it:
     ```
     python3 scripts/motion_preview.py out/motion.json        # -> out/motion/<touch>.gif, _slow4x.gif, .mp4, _strip.jpg
     ```
     You get true 1080p size at the given camera distance, our yellow 1.875-stud ball flying along v_out, sky and floor
     plates, and 60 fps beside a 30 fps client.
   - Check it:
     ```
     python3 scripts/check_motion.py out/                     # FAIL: a sheet with no motion spec
     ```
     The WARNs:
     - W1 reads as a sticker;
     - W2 cells a 30 fps client skips;
     - W3 anchor drift;
     - W4 not possible in Roblox.
   - **Watch the slow GIF and the strip yourself** before you hand off. Check:
     - Does it read in the first 2 frames?
     - Is it hidden behind the ball?
     - Does it move, or only scale and fade?
     - What does the 30 fps column lose?
8. **Spec the emitter:**
   ```
   python3 scripts/emitter_spec.py --name Burst --layout 4x4 --lifetime 0.3 --size 3 --sheet out/burst_4x4.png --remote
   ```
   It prints a Config entry and a pooled `buildEmitter` in Luau. Paste the Config part into `Config.luau`.
9. **Hand off** with: the sheet, the preview, the motion GIFs + `check_motion` output, the checker output, the Config entry, and the upload checklist
   (`references/texture_pipeline.md` §6), which says to upload as an **Image**, not a Decal. List what still needs
   Studio: frame order, halo at distance, graphics quality 1, size at 10 / 30 / 60 studs.

## Rules and numbers

**Texture** (details and sources: `references/texture_pipeline.md`):
- PNG RGBA, **exactly 1024×1024**, an exact multiple of the grid; otherwise the emitter reports `FlipbookIncompatible`.
- Frames are row-major: 1 2 / 3 4.
- **Padding per cell side:** ≥ 16 px for 2×2, ≥ 12 for 4×4, ≥ 8 for 8×8 (generator defaults 24 / 16 / 10). No art
  touches the padding line.
- **RGB under alpha 0 is white** (or bled from the nearest art colour, `--hidden bleed`). Never black or junk: it
  makes dark fringes in the mips.
- Upload as **Image** and store the Image id. A Decal id converts only in the Properties window, never from scripts.
- No blank cells: shorten Lifetime instead. Particles can't be mirrored at runtime, so bake a mirrored sheet.

**Look** (`references/effect_recipes.md`, `references/colour_and_readability.md`):
- Hard edges: 4× supersample, then LANCZOS, feather ≤ 1 px. Tapered strokes with the widest point at the head.
- Big + medium + small shapes, uneven, no parallel repeats. Erode into teardrop fragments; never just fade.
- **Two-tone value:** body L ≥ 0.75 plus a **dark rim L ≤ 0.07** (default body `#D9E9FF`, core `#FFFFFF`, rim `#1F3A93`).
  Our backgrounds run from L 0.19 to 0.97, so this is the only way to get ≥ 3:1 on all of them.
- White only on the core and leading edge, and only early. Full white bursts are for spike perfect and block stuff only.
- Keep the ball (`#FFDC3C`) the most saturated warm thing on screen. No red flashes. Tiers differ in size and shape,
  not colour alone.

**Emitter** (`references/roblox_api.md`):
- `FlipbookMode OneShot`; Lifetime min = max; `Rate 0` and `:Emit(1)` on the contact frame.
- **`LightEmission 0`**: additive white vanishes on our bright sky and lines, and additive can't draw a dark rim.
- `LightInfluence 0`, `Brightness 1`, `Transparency 0` (the art erodes itself), `FlipbookBlendFrames` off.
- `ZOffset < 0` and an offset along −v_out, so the burst sits **behind the ball**.
- `LockedToPart` for body smears; `Rotation` set before `:Emit` for the swing direction.
- **Build and pool at Init.** Never create instances per touch; changing emitter properties at runtime is expensive.

**Mobile budget** (`references/impact_tiers.md`):
- ≤ 10 particles per touch and ≤ 40 live (Roblox caps an emitter at 100/s on mobile).
- ≤ 2 live flipbook sheets, shared by every character. Low-memory phones disable flipbooks, so keep a fallback.
- 1 Trail (0.12 s, `Clear()` on every teleport or reset).
- 1 Highlight: the first costs up to ~1 ms GPU on mobile; toggle its properties, never add or remove it.
- No big translucent quads (fill-rate and overdraw).
- ≤ 0.3 ms VFX CPU at p95.

**Readability and fairness** (R1–R9 in `references/impact_tiers.md`):
- Never cover the ball. Screen-space effects (flash, Highlight, kick, impact frame) only on your own touch.
- Remote effects ×0.6 size and alpha, no white core.
- Nothing before contact that leaks aim or power. Everything ≤ 0.3 s.

**Flash safety** (XAG 118 / WCAG 2.3.1; `references/colour_and_readability.md` §5):
- A flash is a ≥ 10 % luminance swing. It fails at **> 3 per second** or over **~20 % of the screen** (WCAG:
  341×256 at 1024×768, about 640×360 at 1080p). Red counts at a lower threshold.
- Shrink or skip your own burst when it is closer than ~8 studs to the camera.
- No more than 3 white cores per second across rallies.
- Full-screen impact frames are off by default, behind the Flash toggle. Honour `ReducedMotionEnabled` and the
  `ImpactEffects` setting.

## Scripts

| Script | Does | Exit |
|---|---|---|
| `scripts/make_sheet.py` | Sheet + numbered preview from a preset or `--draw` function. Options: layout, holds, palette / colours, rim, padding, hidden fill, mirror, seed. | 0 |
| `scripts/check_sheet.py` | F1 size, alpha and grid · F2 hidden RGB · F3 padding · F4 art pressed on the padding line · F5 empty frames · F6 simulated mip fringe. WARNs: late peak, no erosion, soft edges, faint frames, coverage (fill-rate), contrast on our 7 backgrounds, drawings < 33 ms, Lifetime > 0.45 s. Per-frame table. | 0 PASS, 1 FAIL, 2 bad input |
| `scripts/emitter_spec.py` | Luau Config entry + pooled `buildEmitter` for a sheet, with drawing timing and warnings. | 0 |
| `scripts/sheetlib.py` | Shared code: compositing, colour bleed, contrast, preview, drawing helpers. | n/a |
| `scripts/motion_preview.py` | Simulates the touch's ParticleEmitters / Trail / Beam from a JSON motion spec (schema `net-motion/1` in its header) and renders 3D-lite at true 1080p size, with the ball. Covers: flipbook modes, Lifetime range, Size / Transparency / Squash / Color sequences, LightEmission blend, Rotation / RotSpeed, Speed / Spread / Drag / Acceleration, the 4 Orientations, ZOffset depth vs ball and floor, Emit / Rate. Writes a real-time GIF + MP4, a 4× slow GIF + MP4 (60 fps \| 30 fps client × sky \| floor) and a labelled strip of every 1/60 s frame. `--template SHEET` starts a spec. | 0, 2 bad spec |
| `scripts/check_motion.py` | For a sheet or a pass folder: M1 FAIL a sheet with no motion spec, M2 missing texture / incompatible layout, M3 bad spec. WARN W1 reads as a sticker, W2 OneShot cells skipped at 30 fps (and 60), W3 anchor drift > 8 % of the cell, W4 not a Roblox feature, W5 framerate > 30. INFO: the angle the art is aimed at, and which touches use each sheet. | 0 PASS, 1 FAIL, 2 bad input |
| `scripts/selftest_motion.py` | Self-test of both (synthetic sheets: sticker WARN, missing spec FAIL, drift WARN, 30 fps skips, simulator maths, render). | 0 pass |

Needs Python 3 with Pillow and numpy only (`motion_preview.py` also uses ffmpeg for the MP4s, if installed).

## References

- `references/roblox_api.md`: ParticleEmitter, flipbook enums, Beam, Trail, Highlight, ImageLabel sheets; what to set.
- `references/texture_pipeline.md`: upload rules, memory, the hidden-RGB / fringe question, padding, frame order,
  timing, hand-off checklist.
- `references/colour_and_readability.md`: measured sky and court colours, contrast table, palettes, additive vs normal,
  flash safety.
- `references/impact_tiers.md`: tier table per touch, R1–R9, mobile budget, which preset for which row.
- `references/effect_recipes.md`: principles, drawing recipes, per-effect specs, preset knobs, custom draw API, trails
  and beams.
- `references/sources.md`: every source, with what it supports.

## Motion preview: what it does NOT model (say so when you show a GIF)

The GIFs are good enough to judge timing, size, orientation, cover and stickers. They are not Studio. The preview
does not model:
- **Lighting and post:** LightInfluence, Brightness, world light, Bloom, tonemapping, sRGB-linear blending. It blends
  in sRGB with `dst = src·a + dst·(1 − a·(1 − LightEmission))`.
- **Guesses [U]:**
  - the Squash curve (area-kept: Squash 1 = ½ wide × 2 tall);
  - Drag as a rate (speed halves every 1/Drag s; Drag 0 = none). `roblox_api.md` calls Drag a half-life. Under
    that reading, recipe Drag 0.07 would barely slow a spark.
  - the SpreadAngle distribution;
  - a NumberSequence envelope drawn once per particle;
  - Rotation 0 = cell +x to the screen right, clockwise +;
  - the VelocityPerpendicular in-plane zero;
  - the Trail texture direction.
- **Rendering:**
  - back-to-front sort of everything by centre depth − ZOffset; Roblox sorts and batches per emitter;
  - straight-alpha mips, nearest level (no trilinear, anisotropic or compression);
  - no FlipbookBlendFrames or Random cross-fades;
  - no low-memory flipbook disable, graphics-quality Rate / Emit cuts, or the 100/s mobile cap.
- **Emitters:**
  - static: no LockedToPart motion, VelocityInheritance, wind, TimeScale or hit-stop;
  - Shape only as SpawnRadius / SpawnBox.
- **The scene:**
  - no characters, hands or net;
  - the floor is the plane y = 0, used only for occlusion; the plates are flat backdrops;
  - the ball is a shaded sphere with constant gravity (57.8 studs/s²), no spin or drag.
- **Strips:** Trails are sampled at 60 Hz for both clients. MinLength / MaxLength are ignored. Beams are straight (no
  CurveSize).
- **Camera:** fixed: no shake, FOV kick or follow. Frame times are perfect. The 30 fps client is the same simulation
  shown on even frames (its emit times are not re-quantised).
- **Views:** remote ×0.6, distance compensation and the aligned-view variants aren't applied for you. Write them as
  their own touches.
- **GIF speed:** GIF can't play 60 fps. The real-time GIF plays at 50 fps (0.83×). The MP4 and the slow GIF (exact 4×)
  are true.

## Still unverified (say so in hand-offs)

Each of these needs a Studio check:
- whether Roblox blackens RGB under alpha 0 on upload (the docs say yes; tools and staff imply bleeding still helps);
- whether `:Emit()` is cut at low graphics quality;
- which way a Trail texture runs along the trail;
- the padding minimums, which are practitioner numbers;
- the tier numbers, which are starting values for the human to tune;
- whether the Luau snippet passes `luau-lsp` strict (not type-checked yet).
