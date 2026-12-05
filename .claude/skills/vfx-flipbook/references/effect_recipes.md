# Effect recipes: how to draw anime VFX that read

Sources: Project NET `docs/research/library/VFX_ART.md` §2–§4 (smear and effects principles, with links), the League of
Legends VFX style guide, SlashFX tutorials and alpha-erosion notes (see `sources.md`). Sizes assume an R6 character
≈ 5 studs tall.

## Contents
1. Principles
2. Procedural drawing recipes (what make_sheet does)
3. Per-effect specs
4. Presets and knobs
5. Custom draw functions
6. Trails and Beams

## 1. Principles

- **Three phases:** short anticipation → **impact at peak value within the first 25 % of the life** → **dissipation by
  erosion**, not a linear fade. Anime holds key drawings (stepped), with no cross-fades.
- **Silhouette first.** Mix big, medium and small shapes with uneven spacing. Avoid symmetry, parallel repeats and
  tangents (shapes just touching). Stray bits break the flow.
- **Crescent / slash:** one smooth crescent like a windsock. **The leading head is widest and brightest, the tail tapers
  to a point**, and the curve follows the limb's path. It is fully formed for 1–2 drawings only. Thick reads near,
  thin reads far.
- **Smear types:** stretched subject (1–2 frames), multiples, fragmented trail, dry-brush streaks (parallel lines
  along the motion, longer at the back), full abstraction. Use them only at top speed. Streaks sit on the *back* of the
  limb, opposite the motion. Track the fastest tip across about 3 frames and run the effect along that curve.
- **Dissipation:** shapes **break into teardrop fragments** that drift along the arc and shrink.
- **Value:** body mid-high, **white only at the impact flash / leading edge**, a dark rim for contrast
  (`colour_and_readability.md`). Hard edges pull the eye; secondary bits stay smaller and fewer.
- **Readability in a fast game:** never cover the ball or the net (use `ZOffset` behind). Size and intensity scale
  with the move (spike > bump > run). Everything under ~0.3 s. Others' effects are smaller. One sheet is shared by
  every character.

## 2. Procedural drawing recipes

All drawing is at **4× supersampling, then LANCZOS down** (≈ 1 px anti-aliasing, crisp anime edges).

1. **Tapered stroke along a curve:** sample the centre P(t) and normal N(t) about 60–140 times. Width
   w(t) = W · smoothstep(0, 0.1, t) · (1 − t)^0.7 (round head, pointed tail). Polygon = P ± N·w/2. Width : length
   1:6 to 1:15. At least 3 px wide at the final size.
2. **Crescent:** the stroke along a circular arc of 100–200°. The head swells fast,
   w = W · smoothstep(0, 0.16, t)^0.55 · (1 − t)^1.05, widest at 15–25 % of the radius. Add a thinner echo crescent
   inside (radius ≈ 0.56 R, width ≈ 0.36 W).
3. **Dry-brush tail:** split the tail across its width into 5–12 bristles. Each ends at t_end = 1 − A · noise(v),
   A ≈ 0.2–0.5, with 10–30 % missing. Past the solid head, draw each bristle as broken dashes.
4. **Erosion across drawings:** cut bristle ends back by τ ≈ 0 → 0.25 → 0.5 → 0.8. Widths × 1 → 0.8 → 0.6 → 0.35.
   Late drawings become 3–6 teardrops pushed 5–10 % further along the arc. Keep hard edges throughout (feather ≤ 1 px).
5. **Speed lines:** 6–10 thin tapered lines with lengths in roughly 1 : 0.6 : 0.3 proportions, uneven (stratified +
   jittered) spacing, a slight curve, ±3° tilt each. Never evenly parallel.
6. **Impact star:** 6–10 spikes, alternating long and short (≈ 1.0 / 0.6), angles jittered ±28 % of the even spacing,
   valleys at radius ≈ 0.25. Inner white star at 0.55× plus a white disc. Then a ring with shards *outside* the ring
   (they must never cross it), then teardrops, then specks.
7. **Shockwave ring:** radius 0.3 → 0.94 with ease-out (1 − (1 − u)^2.2). Thickness 0.24 → 0.014. Smooth one-sided
   thickness variation (low-frequency noise). Opens gaps after 20 % of the life; the arcs taper at their ends. A bright
   outer edge early.
8. **Rim:** dilate the silhouette by the rim width (5 / 3 / 2 px for 2×2 / 4×4 / 8×8 cells), paint it dark, then the
   body, then the core on top.

## 3. Per-effect specs

| Effect | Sheet | Lifetime | Drawings (holds) | Shape and size |
|---|---|---|---|---|
| **Run-leg smear** (each footfall) | 2×2 | 0.18–0.24 s | 1 full wrap; 2 tails eroded 30 %, split; 3 three to six teardrops; 4 specks | Quad 3–4 studs. 2–4 crescents wrap hips and legs, opening backward. Gaps between streaks (or alpha 0.35–0.6 inside) so the body shows through. Plus 3–5 dry-brush lines behind the trailing leg, 1–1.5× leg length. Pivot at the hips. Mirrored sheet for the other facing. |
| **Arm swing (spike)** | 4×4 | 0.28–0.35 s | sliver 1–2 cells; full crescent held 3–4; thinning + dry-brush 3; fragments 3–4; specks 2 | 150–200° arc around the shoulder, radius ≈ arm + 20 % (~2.5 studs), head at the hand at the end of the swing. Mirrored sheet for the other arm. `LockedToPart`, `Rotation` set from the swing direction. |
| **Dive** | 4×4 | 0.35–0.45 s | streaks held ~4 cells → erode from the back → fragments | 6–10 horizontal tapered streaks behind the body, heads at the body, slight downward curve. Plus a small landing puff. |
| **Block** | 2×2 | 0.2 s | flash band → fan → fragments → specks | A flat crescent band above the hands + 5–7 short radial streaks fanning up. 3.5 studs (stuff), 2 (soft). |
| **Impact burst** (ball contact) | 2×2 or 4×4 | 0.2–0.3 s | 1–2 star flash (held); ring + detached shards; shards erode; specks | 2 studs on a bump, 3–5 on a spike. The only effect with a full-white flash. Behind the ball. |
| **Floor ring** (receive, dive landing) | 4×4 | 0.16–0.2 s | 8 × 2 cells | `ring --param squash=0.35`, `Orientation = FacingCameraWorldUp`; or flat with VelocityPerpendicular + Speed ≈ 0.01 upward [U]. |

## 4. Presets and knobs (`make_sheet.py --preset X --param k=v`)

| Preset | Default holds (4×4) | Knobs (default) |
|---|---|---|
| `smear` | 2,4,3,3,2,2: sliver, full (held), thinning ×2, fragments, specks. 2×2: full, eroded, fragments, specks | `sweep` 170°, `radius` 0.74, `head` 70° (where the hand ends; 0 = right, CCW), `width` 0.36, `squash` 1 |
| `burst` | 3,3,3,3,2,2: star (held), ring + shards, ring arcs + shards, teardrops, specks | `spikes` 9 |
| `ring` | 2 × 8 | `squash` 1 (0.35 = floor) |
| `sparks` | 2 × 8 | `count` 9, `spread` 360° (70 = cone), `direction` 0° |
| `speedlines` | 2 × 8 | `count` 8, `angle` 0° (rotates the set), `curve` 0.08 |

Common options:
- `--layout 2x2|4x4|8x8` and `--holds a,b,c` (must sum to the cell count).
- `--palette anime|tintable|warm`, or `--body/--core/--rim #hex`; `--rim-px`, `--body-alpha`.
- `--pad`, `--hidden white|bleed`, `--mirror`, `--seed`, `--lifetime` (preview labels).

8×8 holds default to the 16-cell pattern ×4. Use 8×8 only when you really have 16+ distinct drawings.

## 5. Custom draw functions

```python
# my_band.py: block band, flat crescent + radial streaks
import math
def draw(ctx):
    L, cv, u = ctx.lib, ctx.cv, ctx.u
    rng = ctx.rng()                        # same numbers every drawing: structure
    n = 6
    angs = [math.radians(40 + 100 * (i + 0.5) / n + rng.uniform(-6, 6)) for i in range(n)]
    if u < 0.7:                            # the band: a squashed arc ribbon
        path = L.arc_path(0, -0.35, 0.8, math.radians(160), math.radians(20), n=80, squash=0.35)
        ws = [0.22 * (1 - 0.6 * u) * L.taper(abs(2 * i / 80 - 1), 0, 0.6) for i in range(81)]
        cv.poly("body", L.ribbon(path, ws))
        if u < 0.3:
            cv.poly("core", L.strip(path, ws, 0.0, 0.35))
    for a in angs if u > 0 else []:        # radial streaks fly up after the flash drawing
        h = 0.35 + 0.6 * L.ease_out(u)
        x, y = h * math.cos(a), -0.3 + h * math.sin(a)
        L.teardrop(cv, "body", x, y, a, 0.35 * (1 - u) + 0.05, 0.07 * (1 - 0.5 * u))
```

`python3 make_sheet.py --draw my_band.py:draw --layout 2x2 --out block_band_2x2.png`

The coordinate space is centre (0, 0), +y up, radius 1 = the edge of the safe area. Anything inside |p| ≤ 1 can never
touch the padding.

## 6. Trails and Beams

- **Ball trail** (speed-gated, spike only):
  - Trail between two attachments ≈ ball diameter apart, `FaceCamera`, `Lifetime` 0.12 s, `WidthScale` 1 → 0,
    `Transparency` 0.2 → 1.
  - `LightEmission` 0, `LightInfluence` 0, colour = ball tint (warm `#FFB040` on spike perfect).
  - `MinLength` ≈ 0.1 stud.
  - Enable above the gate (≈ 98 studs/s). **`Clear()` on hide, new path, practice reset and replay.**
  - Texture optional: a 256×32 horizontal strip, solid head, dry-brush tail [U: check the orientation in Studio].
- **Beam smear stand-in:** white Beam between attachments on the limb arc, `FaceCamera`, `Segments` ≥ keypoints − 1,
  `Width0` > `Width1` (head wider), `CurveSize0/1` to bend along the arc. Prefer `LightEmission` 0 plus a dark-rim
  texture over additive white (see `colour_and_readability.md` §4).
