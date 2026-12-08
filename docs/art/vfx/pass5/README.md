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
