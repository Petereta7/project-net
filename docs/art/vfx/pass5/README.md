# VFX pass 5: painted textures (T-256)

**Human, Dec 8 2026:** painted with ChatGPT image from the laptop, one prompt at a time, from the tuned VFX skill's
`net-volleyball-prompts.md`.

Pass 5 replaces pass 4's code-drawn cut-paper look with painted value ramps.

**How each sheet was made:**
- The human generated the painting from a greyscale prompt, on black.
- The Architect converted it to our format: 1024² RGBA, a white value body with a thin dark rim, white RGB under alpha 0, padding. The block bands were re-centred per cell.
- Every grid sheet PASSes `.claude/skills/vfx-flipbook/scripts/check_sheet.py` (`*_check.txt`).
- The emitter's Color tints it; `LightEmission 0` (ink: alpha-blended dark).

**The paintings themselves are not in the repo.** Only the converted sheets and previews are, plus `overview.jpg` (every sheet on our sky and floor).

## The sheets

| Sheet | Layout | Touch | Size (studs) | Life | Notes |
|---|---|---|---|---|---|
| `spike_star_aimed_13_net_4x4` | 4x4 OneShot, 16 drawings | spike perfect / good | 5.2–5.5 | 0.22 s | Thin needles aimed +x (= ball out), detach into streaks, then specks. |
| `spike_star_aimed_12_net_4x4` | 4x4 OneShot, 16 drawings | stuff block, jump serve | 3.5 (stuff), 4.4 (jump serve) | 0.22 s | Fuller, heavier burst. |
| `block_band_net_2x2` | 2x2 Random | stuff block (cells 1–3), soft block (cell 4) | 3.5 × 1.2 / 1.5 × 0.6 | 0.12–0.2 s | In the net plane. |
| `thump_ring_net_2x2` | 2x2 (one drawing) | receive / dig / dive | 2.4–3.2 visible (T-256 ruling) | 0.16 s | Flat, VelocityPerpendicular, heavier side = the outgoing direction. |
| `dive_dust_net_4x4` | 4x4 OneShot, 16 drawings | dive landing | 1–1.5 | 0.35 s | Cel floor dust, anchored at the bottom. Mirror the sheet for the other side. Peaks mid-life (dust builds). |
| `serve_pop_net_2x2` | 2x2 OneShot | float serve | 0.9 | 0.10 s | No trail. |
| `set_glints_net_2x2` | 2x2 Random | set perfect | 0.3, 2 particles | 0.12 s | Own view only. |
| `ink_flecks_net_2x2` | 2x2 Random | spike perfect, stuff block | 1.2–2 | 0.18–0.25 s | Dark ink, alpha-blended, behind the burst. |
| `ball_trail_net_strip` | strip, 1024 × 256, tiles | spike / jump-serve trail, set ribbon | width 0.35 (set) | 0.12 s | Beam / Trail texture; the checker doesn't cover strips (seam measured < 1 %). |

## Still to do

- **Upload (lane A, T-256 part A item 3):** upload as Images. The ids go into `Config.Anim.Fx.Textures`.
- **Studio look:**
  - size at 10 / 30 / 60 studs;
  - graphics quality 1;
  - Rotation sign (+x = ball out);
  - which way the strip runs;
  - the ink's alpha on the sky.
- **Ruled (T-256, 12:34 PM Dec 8):** the 16-drawing sheets' < 33 ms cells are in-betweens of one motion; a 30 fps phone sees a subset.

## v2 (Dec 8 PM)

**Why:** three reviews of the v1 sheets and their motion previews. v1 is uploaded (lane A, `e37bbd9`) and stays as it
is. v2 uses **new file names** (`*_v2.png`) and will be uploaded separately. Same paintings, same layouts. Only the
conversion and the emitter settings changed. The paintings and the converter stay out of the repo.

### What changed in the sheets, and why

| Review point | v2 change |
|---|---|
| Bodies too grey and flat; the glow cut off hard | **Value floor:** the painting's lit greys now sit at 0.72–1.0 (dust 0.62–1.0, ink unchanged). White is kept for the hot cores. **Alpha carries the falloff:** alpha is a gamma curve on the painting's brightness, not a hard cut, so hairline tips survive. Stars, band, pop and glints get a small soft halo (5–8 px, alpha 0.4–0.45) round the hot cores. The halo is drawn under the rim, so it never washes the rim out. |
| Specks read as bubbles; heavy rims on thin tips | **Rim:** pieces under 8 px get no rim and a solid light fill. The rim fades out where a piece's half-width drops below ~0.7 px (4x4) or ~1 px (2x2). Rim width: 0.75 px on 4x4 (dust 1.0 px for floor contrast), 2 px on 2x2 bodies (glints 2.25), 1.5 px on the strip. |
| Light mip fringe (+0.12 in every v1 check) | **`--hidden bleed`** (the nearest art's colour under alpha 0: the rim's on rimmed art, dark under ink). Every v2 mip fringe is now within ±0.075 (v1: up to +0.129). The dust's large light body still went past −0.08 with a pure rim-colour bleed, so it has a faint 1 px matte line just outside its rim (alpha 0.06, grey 0.6). Its bleed then sits between rim and body (−0.049 / +0.026). |
| star_13: the hot core jumps left / up at cells 5–7; the contact snap is too small | **Re-anchored on the measured core:** cells 5–8 are shifted by their own core offset (13–17 px left, 2–11 px up in the painting). Cells 9–16 (no core left) keep cell 8's offset, so the debris doesn't jump back. In the sheet, the core of cells 1–8 now sits at x 64–66, y 139–141 (v1: x 43–63, y 131–142). Both axes are corrected because the measured y drift was 10 px too. **Cell 1 drawn at 1.6×** about its core: v1 42×52 px, v2 67×81 px. |
| Block band: Random with `Cells` is not a Roblox feature (W4) | The v2 sheet is **laid out 1, 3, 2, 4** of the painting, so a plain **OneShot** plays the band in that order. The stuff block and the soft block both use it, and the W4 is gone. |

Previews: `preview/*_v2_preview.jpg`. Before / after, every sheet on our sky and floor, white and tinted:
`compare_v1_v2.png`.

### The v2 sheets

All 8 grid sheets PASS `docs/skills/vfx-flipbook/scripts/check_sheet.py` (`*_v2_check.txt`). The dive dust was
checked at `--lifetime 0.30` and the band at 0.20.

| Sheet | Layout | Touch | Size (studs) | Life | Check (W = warnings) |
|---|---|---|---|---|---|
| `spike_star_aimed_13_net_4x4_v2` | 4x4 OneShot | spike perfect / good (own), spike (others ×0.55) | 4.8 → 5.5 → 6.0 own | 0.22 s | PASS. W: 30 fps skips (ruled), cell 16 soft. |
| `spike_star_aimed_12_net_4x4_v2` | 4x4 OneShot | stuff block, jump serve | 3.3–3.6 / 4.2–4.6 | 0.22 s | PASS. W: 30 fps skips. |
| `block_band_net_2x2_v2` | 2x2 **OneShot** (painting cells 1, 3, 2, 4) | stuff block 3.4–4.0, soft block 1.5–1.8 | | 0.20 / 0.12 s | PASS, no warnings. |
| `thump_ring_net_2x2_v2` | 2x2 (one drawing) | receive / dive ring (interim), **jump take-off swirl** | 1.2 → 2.0 (receive), 1.0 → 1.6 (take-off) | 0.16 / 0.25 s | PASS. W: one drawing (it moves by emitter). |
| `dive_dust_net_4x4_v2` | 4x4 OneShot | dive landing | 1.2–1.5 | 0.30 s | PASS. W: peaks at frame 9 (dust builds, as v1), 30 fps skips. |
| `serve_pop_net_2x2_v2` | 2x2 OneShot | float serve (own only) | 0.8–1.1 | 0.10 s | PASS, no warnings. |
| `set_glints_net_2x2_v2` | 2x2 Random | set perfect (own only) | 0.35 | 0.12 s | PASS. W: soft edges (the halo), late peak and no erosion (Random members). |
| `ink_flecks_net_2x2_v2` | 2x2 Random | spike perfect (own only), stuff block (public) | 0.8–1.4 | 0.18–0.25 s | PASS. W: no erosion (Random members). |
| `ball_trail_net_strip_v2` | strip 1024 × 256 | spike / jump-serve trail only | width 0.8–0.9 | 0.12 s | Not covered by the checker. Seam alpha step 0.009 (v1 0.008). |

### Emitters: `motion_v2.json`, renders in `motion_v2/`

Each touch has a real-time GIF, real-time and 4× slow MP4s and a contact strip (the 4× slow GIFs are kept out of the repo for size). Every GIF is ≤ 1.1 MB.
`check_motion.py docs/art/vfx/pass5/*_v2.png --spec docs/art/vfx/pass5/motion_v2.json` gives **PASS, 0 FAIL**
(`motion_v2/check_motion.txt`). The only v2 warnings are W2: 30 fps clients skip in-between cells of the 16-drawing
sheets (ruled at T-256), plus the 4-cell pop. No W1 stickers, and no W4 (the band's `Cells` is gone). The W1 / W4
lines in that file are about v1's `motion.json`, which the checker reads from the same folder.

- **Receive** (`receive`, `receive_remote`): the ring no longer spins as one piece (`RotSpeed 0`). `Rotation` only
  turns its heavy side toward the outgoing ball. It grows 1.2 → 2.0 studs. It starts receive orange (`#FFB36B`, never
  white) and erodes to Transparency 1. Others see it ×0.6 in size and alpha, for 0.14 s.
- **Jump take-off** (`jump_takeoff`, NEW): the same ring lies flat at the feet (VelocityPerpendicular, moving up). It
  grows 1.0 → 1.6 studs, swirls slowly as a whole (90–150 °/s, about 30° over its life) in a neutral dust tint, and
  lasts 0.25 s. The human: the rotating ring suits a jump, "kind of like a swirl effect".
- **Spike perfect:**
  - Rendered from the hitter's own camera (`spike_perfect`) and from the side (`spike_perfect_side`).
  - star_13 v2 at Rotation = v_out − 8° ± 6°. The art is aimed +6° ccw, so that is `Rotation` 2..14 clockwise.
  - Size grows 4.8 → 5.5 → 6.0.
  - The quad is shifted back one ball width (1.9 studs) along −v_out, with ZOffset −2.5. In the own view the ball is
    in front of the star at contact; from frame +1 it is behind the quad by depth (it moves 2.4–3.2 studs a frame away
    from this camera), so it shows through the star's transparent centre and leaves the centre on the v_out side
    (Q-205 / A-261; was "drawn in front of it on every frame", withdrawn). A's Studio strip judges it by A-261's rule;
    the fallback is own ZOffset −8.
  - The sparks fan out 18–40° off the ball's line.
  - The ink is own view only.
  - The pass-2 white core quad is dropped: the v2 star carries its own white core and halo.
  - Others (`spike_remote`, R5: nothing depends on the timing grade): the star at ×0.55 plus 4 sparks. No ink, no core.
    Others follow the public speed tier, and R3 (remote ≤ own) holds, so a late-tier spike draws no sparks for anyone (A-261).
- **Stuff block:** star_12 v2, plus the band v2 as OneShot (1→3→2→4), plus ink. All of it is public.
- **Soft block:** the band at 1.5 studs. Others see it at ×1.0 (`Remote.Scale` 1.0, allowed by R3: equal is ≤; A-261).
- **Set perfect:** glints, own view only. No ribbon, for anyone.
- **Ball trail:** spike and jump serve only, `LightEmission 0`.
- **Dive:** the v2 ring (no spin), plus dust v2 for 0.3 s, `FacingCameraWorldUp`. The simulator supports it.
- **Float serve:** serve_pop v2, own view only.

**Budget (particles / flipbook sheets per touch):**

| Touch | Particles | Flipbook sheets |
|---|---|---|
| spike perfect | 8 | 2, + the trail strip |
| jump serve | 5 | 1, + trail |
| **stuff block** | 4 | **3: over the ≤ 2 rule** |
| soft block | 1 | 1 |
| receive | 1 | 1 |
| jump take-off | 1 | 1 |
| dive | 4 | 2 |
| float serve | 1 | 1 |
| set perfect | 2 | 1 |

The stuff block's 3 sheets are star_12, the band and the ink. On a low-memory client, drop the ink (or the star) to
get back to 2.

### Still to do

- **Upload the v2 sheets.** They are separate assets from v1, so v1's ids stay valid until `Config.Anim.Fx.Textures`
  is switched over.
- **The receive will be replaced** by the human's painted 16-frame `receive_swirl` when it arrives. Until then the v2
  thump ring is the interim receive, and it is also the jump take-off swirl.
- **Studio:**
  - the own-view spike with the real camera: the ball stays in front of the burst (ZOffset −2.5 and the 1.9-stud
    offset);
  - the receive ring's in-plane angle (heavy side toward the pass);
  - the jump take-off on the real floor (ZOffset 0: no z-fighting);
  - the halo and the 0.75 px rims at 10 / 30 / 60 studs and at graphics quality 1;
  - the stuff block's 3 sheets on a low-end phone.

### The painted receive swirl (5:1x PM Dec 8)

`receive_swirl_net_4x4_v2.png`: the human's 16-frame painting. A ring snaps, then splits into arcs that spiral outward at different speeds, then thins into curls.

- **Conversion:** v2 flags. The sheet PASSes check_sheet at 0.24 s (`_check.txt`). The only warning is that a 30 fps phone skips in-between cells (allowed under the T-256 ruling).
- **Use:** it replaces the interim thump ring for **receive** (own view, 1.6 → 2.4 studs, 0.24 s) and **receive_remote** (× 0.6, 0.22 s). Both are set in `motion_v2.json` and rendered in `motion_v2/receive*`.
- **No quad spin:** the swirl is painted into the flipbook, so the quad stays still (RotSpeed 0).
- **Thump ring v2:** stays as the jump take-off swirl.

### Re-paint: ink flecks v3 (5:2x PM Dec 8)

`ink_flecks_net_2x2_v3.png` is the human's re-paint, made after the art review found v1/v2 were "the same webbed blob" four times. It has four different splats: a teardrop with droplets, a dry-brush streak, three blots and a torn splat. Same v2 ink conversion; PASS. `motion_v2.json`'s ink layers (spike perfect own view, stuff block) now use v3, re-rendered. **Lane A: upload v3** (one Image). C uses v3 instead of v2.

### Re-paint: ball trail v3 (5:3x PM Dec 8)

`ball_trail_net_strip_v3.png` is the human's re-paint, made after the review called v1/v2 "a splashy mess of dashes that would shimmer". It has two calm braided ribbons with an unbroken bright edge and few flecks. Same v2 strip conversion. The seam's alpha step is 0.015. `motion_v2.json`'s trail layers (spike, jump serve) now use v3. **Lane A: upload v3** (one Image).

### Re-paint: block band v3 (5:4x PM Dec 8)

`block_band_net_2x2_v3.png` is the human's re-paint, made after the review found "a muddy grey mass, a bow-tie hole, no streaks back at the hitter". Each wall now has a hot seam and long streaks shooting back toward the hitter: (a) heavy, (b) thin, (c) cracked, (d) soft. All seams are aligned at 0.81 of the cell width and the sheet is laid out 1,3,2,4 for OneShot. PASS.

**In `motion_v2.json`** (stuff + soft block):
- FacingCamera;
- Rotation from v_out with AxisSign −1, so the streaks run along the rebound toward the hitter;
- the quad is offset 0.31 × Size along v_out, so the seam sits on the contact.

**Lane A:** upload v3.

### Re-paint: set glints v3 (5:5x PM Dec 8)

`set_glints_net_2x2_v3.png` is the human's re-paint, made after the review found "swollen, wobbly starfish arms". It has four razor-thin needle glints with uneven ray lengths and angles. Same v2 conversion; PASS. `motion_v2.json` set perfect now uses v3.

**All 5 review re-paints are done:** receive_swirl, ink v3, trail v3, band v3, glints v3. **Lane A uploads the v3 sheets plus receive_swirl** (5 Images). **C wires them in T-258** in place of the v2 ones with the same name stem.
