# VFX pass 4: value-ramp hit sheets (T-256)

**Human, Dec 8:** the hit effects read "static, flat, basic". The audit (`../VFX_DESIGNER_ANALYSIS.md` §2.6) measured
why: pass 3 is a white fill plus a 3 px `#1A0B33` outline (8 grey levels), with clean polygon edges and 5 drawings held 3–4 cells.
Pass 4 redraws the hit art from scratch in the bought skill's *method*. No pixels or code come from it.
These sheets replace pass 3's art once lane C has wired T-250 / T-251.

## What changed and why (rows of the adopt / adapt table)

- **Value ramp** (*Value-ramp textures*, Adapt): every shape is a heat field, a pinpoint white-hot core → 3 value
  bands with a ramp inside each → a darker falloff toward the silhouette. It is greyscale value + alpha, so the
  emitter's ColorSequence tints it. Late drawings keep their value high, so the colour sequence does the darkening
  (*Colour over life*, Adopt).
- **Torn, motion-aligned edges** (*Torn edges, a bright leading edge, tapered broken rings*, Adopt): jagged
  half-widths (crisp at the hot end, torn toward the tail), value streaks along each spike / arc, dry-brush hair
  splits, dashes as a streak breaks up; the ring has a bright hairline leading edge, thorns, long tapered arc ends.
- **Rim**: 1.25 px (4×4) / 2.5–3 px (2×2), on the **outer silhouette only**, grey 0.12. The emitter Color multiplies
  it, so in game it is a dark tone of the hit colour, not flat `#1A0B33`. A ≤ 1 px feather outside the rim keeps the
  mip fringe low (`hidden RGB` stays white).
- **A new drawing every cell** (star, ring) with continuous in-betweens: snap → flare (peak at cell 3, 14 % of life;
  *Burst grows … peaks in the first quarter*) → spikes detach into streaks travelling out → specks.
- **Ink flecks** (*Black "ink" twin*, Adapt) and a **spark layer that outlives the burst** (*Staggered layers*, Adopt).

## Sheets (1024² RGBA, white RGB under alpha 0; `src/fx_draw4.py`, deterministic)

| Sheet | Layout / mode | Lifetime | Drawings / holds | Check |
|---|---|---|---|---|
| `impact_star4_4x4` spike / jump serve / stuff burst, +x = ball out | 4×4 OneShot | 0.22 s | 16 × 1 cell (13.8 ms) | PASS, 1 WARN |
| `ring4_4x4` broken tapered shock ring, grows + thins in-sheet | 4×4 OneShot | 0.20 s | 16 × 1 cell (12.5 ms) | PASS, 1 WARN |
| `spark4_2x2` 4 motion-blurred streaks, head at **top** | 2×2 **Random** | 0.2–0.4 s | 4 variants | PASS, 2 WARN |
| `puff4_2x2` receive / dive cel puff: hooked crescents, 3 flat bands, torn holes; +x = push | 2×2 OneShot | 0.18 s (dive 0.35) | 4 × 1 (45 / 87 ms) | PASS, 0 WARN |
| `ink4_2x2` dark ink flecks, +x = ball out | 2×2 **Random** | 0.18–0.25 s | 4 variants | PASS, 1 WARN |

**WARNs explained.**
- **Star / ring "drawings < 33 ms"** is deliberate (the brief's 16 distinct drawings; 33 ms holds in 0.22 s cap a sheet
  at 6 drawings, pass 3's static look). Every cell is an in-between of one motion and cell 1 always shows (emitted on
  contact). A 30 fps phone sees cells 1,3,5,8,10,13,15 (star) / 1,3,6,9,11,14 (ring): 6–7 distinct steps vs pass 3's 5;
  60 fps sees 14 / 12 of 16. **Architect: this conflicts with the skill's ≥ 33 ms rule; please rule on it.**
- **Spark / ink "peak late", "last frame > 50 %"** don't apply to Random mode (a particle keeps one cell all life).

## Measurements (`src/measure4.py`, the audit's method)

Lit = alpha > 0.03, value = luminance × alpha. Levels = 64-bin value bins holding ≥ 1 % of lit px. "Change" = mean |Δalpha| per cell step.
The rim column is value < 0.15; the audit's 0.03–0.15 bin is in brackets. Pass 3's near-black outline puts another
~23 % of its lit pixels below 0.03.

| Sheet | Grey levels | Rim % (audit bin) | Bands 0.3–0.9 % | White > 0.9 % | Drawings | Change / step |
|---|---|---|---|---|---|---|
| pass 3 impact_needle | 8 | 70 (47) | 9 | 19 | 5 | 0.10 |
| **pass 4 impact_star4** | **32** | **48 (25)** | **42** | **3** | **16** | **0.23** |
| pass 3 shock_thin | 8 | 73 (51) | 8 | 16 | 5 | 0.17 |
| **pass 4 ring4** | **26** | **51 (27)** | **36** | **6** | **16** | **0.51** |
| pass 3 puff / **pass 4 puff4** | 6 / **6** (flat cel, by design) | 11 / 19 | 1 / **46** | 87 / **33** | 4 / 4 | 0.44 / 0.48 |

For comparison, the bought skill's `impact_stars` sheet measures 35 levels. Contrast (check_sheet) is ≥ 3.8:1 on all 7 backgrounds (lowest: out floor).
`compare_pass3_vs_pass4.png` shows each pass-3 sheet above its replacement, tinted per cell by the ColorSequence and
alpha-over, on our sky, our wood floor and a dark plate.

## Recommended emitter settings (LightEmission 0, LightInfluence 0, FlipbookBlendFrames off, Rate 0 + `:Emit`)

- **impact_star4:** Size `[0,5.2] [0.12,5.5] [1,5.2]` studs (spike own view; no shrink to 3.9, the art travels out);
  jump serve × 0.8, others × 0.55. Color pass3 `impact_burst` (`#FFE0F4` → `#FF5FC8`@0.12 → `#9B4DFF`@0.5). Rotation
  = v_out screen angle ± 12°. Transparency `[0,0] [0.7,0] [1,0.3]`. LightEmission 0, not the recipe's 0.4.
- **ring4:** VelocityPerpendicular, **one Size** (5.6 spike ring, 6.2 floor ring; the art grows r 0.38 → 0.95 in-sheet).
  Color pass3 `shock_ring` / `floor_ring`. Transparency `[0,0] [0.6,0] [1,0.4]`. Receive flat ring: 1.2–2.0 studs.
- **spark4:** VelocityParallel, Squash as pass 3, Lifetime NumberRange 0.2–0.4, speed 32–72 in a cone 8–35° round
  v_out, drag so they slow, not stop. Size `[0,0.35] [1,0.08]`. Color pass3 `sparks`. ≤ 5 own, ≤ 3 others.
- **puff4:** receive 0.8 studs, 0.18 s, Transparency 0.4 (PER_ACTION alpha 0.6), Color `Config` T-188 receive
  `#FFE6CC` → `#FF9A3C` → `#D2452A`. Dive dust 1–1.5 studs, 0.35 s, a beige I propose (`#F2E6D0` → `#CDB892`).
  Rotation = the push direction's screen angle.
- **ink4:** spike perfect and stuff only; 2–3 flecks, 1.2–2.0 studs, 0.18–0.25 s, Size `[0,1] [1,0.6]`, Transparency
  `[0,0] [0.6,0] [1,1]`, Color `#FF5FC8` (dark × pink = dark magenta), ZOffset −1.5 (behind the burst), Rotation =
  v_out ± 20°; others × 0.6.

## Still needs Studio (lane A) and open points

- The Rotation zero / sign (+x must point along v_out); the spark's head-up direction under VelocityParallel and the Squash sign.
- The 1.25 px rim at 10 / 30 / 60 studs and graphics quality 1; cell skipping on a 30 fps phone; the look of the tint and the ink-behind-burst order.
- **Budget:** spike perfect would use star + ring + spark + ink = 4 flipbook sheets vs the skill's "≤ 2 live". Options:
  ink only on stuff, or merge spark + ink into one 2×2 (2 cells each). Architect's call. Upload as **Image** (human).
