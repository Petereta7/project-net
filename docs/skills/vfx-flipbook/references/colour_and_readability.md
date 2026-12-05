# Colour, value, blending and flash safety

Tags: [V] verified in the source, [M] measured by us, [U] recommendation.

## 1. Our backgrounds, measured [M]

Sampled from an in-game capture (`coord/coder/captures/t142-spike-100-side.jpg`; Roblox default sky, our court).
L = WCAG relative luminance (0 black … 1 white).

| Background | Colour | L |
|---|---|---|
| Sky, top of screen | `#3292E9` | 0.27 |
| Sky, middle | `#6BBEEA` | 0.46 |
| Sky, horizon | `#C8DEE6` | 0.71 |
| Court wood, near | `#B7966F` | 0.33 |
| Court wood, far | `#D7CAAE` | 0.60 |
| Court line | `#F9FCF8` (src `245,245,245`) | 0.97 |
| Out-of-court floor | `#78787D` (src `120,120,125`) | 0.19 |

Other colours already on screen [code]:
- ball `#FFDC3C` (255, 220, 60);
- net `#1E1E1E`;
- antenna red `#DC2828`;
- team / bot tints: blue (95, 140, 215) and orange (205, 120, 90);
- `Bloom` threshold 0.95, intensity 0.35, so near-white pixels bloom slightly.

The backgrounds range from L 0.19 to 0.97. **No single value contrasts with all of them.** White is invisible on the
horizon, the far court and the lines; a mid blue is invisible on the sky.

## 2. Two-tone rule [U, derived]

Contrast ratio (WCAG) = (L_light + 0.05) / (L_dark + 0.05). WCAG 2.2 SC 1.4.11 asks **≥ 3:1** for graphics that carry
meaning [V]; we use it as the bar.

**The rule:** every effect carries a light body with **L ≥ 0.75** and a dark rim or ink with **L ≤ 0.07**. Then every
background above gets ≥ 3:1 from at least one of the two tones.

| Tone | sky top | sky mid | horizon | wood near | wood far | line | out floor |
|---|---|---|---|---|---|---|---|
| white `#FFFFFF` | 3.3 | 2.1 | 1.4 | 2.8 | 1.6 | 1.0 | 4.4 |
| body `#D9E9FF` (default) | 2.7 | 1.7 | 1.1 | 2.2 | 1.3 | 1.2 | 3.6 |
| repo underlay `#8FA6CC` | 1.3 | 1.2 | 1.8 | 1.1 | 1.5 | 2.4 | 1.8 |
| rim `#1F3A93` (default) | 3.1 | 4.9 | 7.2 | 3.6 | 6.2 | 9.7 | 2.3 |
| best of body + rim | 3.1 | 4.9 | 7.2 | 3.6 | 6.2 | 9.7 | 3.6 |

- The repo's `#8FA6CC` readability underlay is a **mid value**, so it contrasts with nothing (≤ 2.4:1). `run_smear_2x2.png`
  falls below 3:1 on sky-mid, horizon, both woods and the line. Swap it for a dark rim (L ≤ 0.07).
- `check_sheet.py` prints this contrast per background and warns below 3:1.
- Hue: a saturated cobalt rim reads as "energy" ink in anime style. Navy-grey `#2E3F66` (L 0.05) also passes.

**Palettes in `make_sheet.py`:**
- `anime` (default): body `#D9E9FF`, core `#FFFFFF`, rim `#1F3A93`.
- `tintable`: greyscale `#E8E8E8` / `#FFFFFF` / `#2A2A2A`; recolour with the emitter's `Color`, which multiplies.
- `warm`: `#FFE2B8` / `#FFFFFF` / `#7A2E0E`, for the spike-perfect accent.

## 3. Value hierarchy inside an effect [V, League of Legends VFX style guide]

- **Pure white only at the hot core / impact instant**; body mid-to-high value; avoid absolute 0 % / 100 % over large
  areas. In our sheets white sits on the leading edge and the first drawings only.
- **Primary vs secondary:** the element that carries information gets high value, a clear silhouette, high opacity
  and a sharp focal point. Embers and secondary bits get lower value and opacity and simpler shapes.
- **Moving things:** blur the tail, or make the leading tip the brightest and sharpest part.
- **Timing:** short anticipation, the impact "fully activating within the first quarter" of the lifespan, then erosion.
  Lingering effects cause "severe overdraw costs".
- **Size and intensity scale with importance** (basic < ultimate). For us: spike > block > serve > set > receive.
- **Saturation:** environments low, VFX highest. Complementary accents small and desaturated.
- Riot's *Clarity in League*: the attention an effect grabs should match its gameplay importance. Noise piles up in
  crowded fights.

**Project-specific colour rules:**
- **Keep the ball the most saturated warm thing on screen.** No yellow VFX touching the ball. The warm spike tint
  (`#FFB040`) goes on the ball's *trail*, not on bursts over the ball.
- **Not colour alone (R8):** tiers differ in size, shape and spark count. No red/green pair. No saturated-red flash
  (antenna red is already a gameplay signal).
- **Team colours** only as small accents; others' effects are dimmer (R3).

## 4. Additive vs normal blending (`LightEmission`)

Facts [V]:
- `LightEmission` 0 is normal alpha blending and 1 is additive.
- With LightEmission > 0, darker colours look more transparent.
- A greyscale texture without alpha at LightEmission 1 hides its dark regions.
- Bloom (threshold 0.95 here) catches pixels pushed near white.

What follows [derived]:
- Additive adds the effect to the background. On a **bright** background (sky horizon L 0.71, far court 0.60,
  lines 0.97) the result saturates toward white and the effect **vanishes**.
- Additive **can't draw a dark rim**: dark adds nothing. So the two-tone rule needs **LightEmission = 0**.
- Use additive only for glows over dark areas (the net, shadows, night maps), or as a small second emitter of glow
  sparks layered on a normal-blend sheet. Values between 0 and 1 blend between the modes.

## 5. Flash and photosensitivity

**Xbox Accessibility Guideline 118** [V]:
- A **flash** is a 10 % change in luminance (100 % = full-white screen), where the darker state is below 0.8.
- It **fails** if flashes come more than ~3 times per second, **or** cover ~20 % or more of the screen. Long runs of
  lower-intensity flashing can also fail.
- A **red flash** (either state saturated red, R/(R+G+B) ≥ 0.8) counts at a lower threshold: a change in (R − G − B) × 320
  greater than 20.
- **Patterns:** high-contrast alternating bands (> 10 % contrast) over ≈ 20 % of the screen also fail.
- **Mitigation:** cut contrast, cut frequency, cut size; desaturate reds.
- Removing the triggers is preferred over warning screens. Test every game, with the Harding FPA tool for formal
  checks.

**WCAG 2.3.1** [V]: a flash area limit of 0.006 sr, about 25 % of a 10° field. That is a 341 × 256 rectangle at
1024 × 768, about a third of the width by a third of the height (≈ 640 × 360 at 1080p).

**Our rules [U]:**
- An impact burst is one flash. Keep **each white flash under ~1/9 of the screen** (smaller than 640 × 360 at 1080p).
  A 4-stud burst at 12 studs from the camera is about 4 × 771 / 12 ≈ 257 px (FOV 70, 1080p): fine. At 4 studs from the
  camera it is ≈ 770 px: too big. **Shrink or skip your own burst when it is closer than ~8 studs.**
- **Rapid rallies:** several contacts per second each flash white. Cap white-core flashes to **≤ 3 per second globally**
  (skip the core layer, keep the rim and shapes) [U].
- **Full-screen impact frames** (colour-correction punch, white or black field) break the 20 % area rule by design.
  **Off by default**, behind the Flash toggle. One frame, never repeated within 1 s, no red.
- **Highlight body flash:** your own character only, ≤ 2 frames, `FillTransparency` ≥ 0.5.
- Honour `GuiService.ReducedMotionEnabled` and the game's own effects setting: Reduced means no white core, smaller
  bursts, no impact frames.
