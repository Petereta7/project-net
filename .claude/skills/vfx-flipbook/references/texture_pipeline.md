# Texture pipeline: from PNG to a working flipbook

Tags as in `roblox_api.md`: [V] Roblox docs, [F] DevForum, [U] unverified or recommendation.

## 1. Upload rules

| Rule | Detail |
|---|---|
| Formats | `.png`, `.jpg/.jpeg`, `.bmp`, `.tga` (Importer also takes `.gif`) [V]. Use **PNG with an alpha channel**. |
| Upload limit | Open Cloud: one asset per call, ≤ 20 MB, **smaller than 8000×8000 px** [V]. |
| Stored size | Images are stored at **at most 1024×1024**; bigger uploads are downscaled [F, community; consistent with the flipbook rule]. Flipbooks need **exactly 1024×1024** [V], so author at 1024 and never rely on the downscale. |
| Image vs Decal | Upload as **Image**. A Decal upload makes a Decal asset *and* a separate Image asset, and texture properties need the **Image** id. The Properties window converts a Decal id for you; **scripts don't** [V, Open Cloud assets guide]. So `Config` must hold the Image id. |
| Moderation | Every image is moderated (usually within hours). Unapproved images don't show in published games; `ImageLabel.IsLoaded` stays false [V]. |
| Who uploads | The human uploads and pastes the id into Config. Never upload or publish yourself (CLAUDE.md). |

## 2. Memory and mobile

- GPU memory depends on pixel count, not file size: **1024² costs 4× a 512²**. Images are transcoded to a fixed format,
  so stripping alpha or compressing the PNG saves no memory [V]. At an assumed RGBA8 with mips, one 1024² sheet is
  ≈ 5.3 MB of GPU memory [U].
- Every flipbook must be 1024², so a 2×2 sheet costs the same as an 8×8 one. **Pick the smallest grid that holds your
  drawings**: bigger cells mean crisper art for the same memory.
- Low-memory clients switch flipbooks off [V]. Keep **≤ 2 flipbook sheets live, shared by every character**
  (project budget), and keep the non-flipbook fallback (the old puff) working.
- Don't upload the same image twice; duplicates load twice [V].
- Budget per touch (project, GAMEFEEL_IMPACT_VFX §5 [U]): 0 new instances (pool at Init), ≤ 10 particles, ≤ 40 live,
  1 Trail, 1 Highlight, no new post effects, ≤ 0.3 ms VFX CPU at p95 on a low-end phone. Avoid large partly-transparent
  shapes: Roblox advises against partial transparency and layered transparency (overdraw) [V].

## 3. Alpha, hidden RGB and fringes

**The problem.** A GPU builds mip-maps by averaging neighbouring texels. With straight (non-premultiplied) alpha it
averages RGB and alpha separately, so the RGB stored under fully transparent pixels leaks into the visible edge when
the sheet is drawn small: black under alpha 0 gives **dark fringes**. Roblox staff (Dec 2023): developers should
"address this with Color Bleeding tools", and Roblox is "exploring Pre-multiplied Alpha Textures". That implies
textures are straight alpha today [F, staff].

**What Roblox does on upload is disputed:**
- The current `ImageLabel.ScaleType` doc says "transparent pixels are set to black when uploading to Roblox" [V].
- A 2019 bug report says the same, was "fixed" in Nov 2019, then reported again in Dec 2023 and Jul 2024 [F].
- Colour-bleed tools (Alpha Bleeder 2024, an Automated PixelFix in Aug 2026) still say that transparent RGB is sampled,
  which only matters if it survives upload [F].

**Our rule (works in either case):**
1. Fill RGB under alpha 0 with **white** (project rule, `make_sheet --hidden white`). Or **bleed** the nearest art colour
   (`--hidden bleed`). Bleed is the textbook fix and the better choice next to a dark rim.
2. Give the art a **dark rim**. If Roblox does blacken hidden RGB, the fringe lands on a dark edge and doesn't show.
3. `check_sheet.py` simulates straight-alpha mips and fails a sheet whose edges darken on screen (F6). With our default
   palette both fills measure well under the limit.
4. **One-time Studio test (open):** upload a sheet and view it at 30–60 studs. Look for dark halos on the white parts.
   If there are none, the rule holds.

## 4. Padding, safe area, frame order

| Grid | Cell | Minimum padding per side (check) | make_sheet default | Mips the padding survives |
|---|---|---|---|---|
| 2×2 | 512 px | 16 px | 24 px (+ 5 px rim) | levels 0–4 |
| 4×4 | 256 px | 12 px | 16 px (+ 3 px rim) | levels 0–3 |
| 8×8 | 128 px | 8 px | 10 px (+ 2 px rim) | levels 0–3 |

- Padding numbers are practitioner recommendations (repo VFX_ART §1) [U]. Roblox only says "leave spacing; mip filtering
  may need more" [V]. A padding of p px keeps neighbouring cells apart down to about mip level log2(p).
- **Safe area** = the cell minus padding minus rim minus 2 px of anti-aliasing. Keep every drawn shape inside it.
  Art that touches the padding line looks clipped: a straight cut edge (check F4).
- **Frame order is row-major**: 1 2 / 3 4 for 2×2. Roblox's own 8×8 sample sheet plays this way. Verify once per new
  layout with a numbered test sheet (the repo has `docs/art/vfx/test_frame_order_2x2.png`).
- Particles can't be mirrored at runtime: `Rotation` turns, it doesn't flip. For left/right versions bake a second
  sheet (`make_sheet --mirror`) or draw a symmetric effect.

## 5. Timing: drawings, cells, holds

- OneShot gives every cell `Lifetime ÷ cells` seconds. Hold a drawing by **repeating it in consecutive cells**.
- Anime "on 2s" at 24 fps is **83 ms** per drawing; "on 3s" is **125 ms**. Game impacts are faster: we use 30–80 ms per
  drawing [U].
- A drawing shorter than **33 ms** can be skipped completely on a phone running at 30 fps. checker and emitter_spec warn
  about it.
- Examples: 4×4 at 0.3 s = 18.75 ms per cell, so hold drawings 2–4 cells. 2×2 at 0.2 s = 50 ms per drawing.
- Effects **peak in the first 25 % of their life** and stay **≤ 0.3 s** (project R7; ≤ 0.45 s at most).
- Don't spend cells on blank frames: shorten Lifetime instead. Roblox's own sample does start with a blank cell; the
  checker allows that only with `--allow-empty lead`.

## 6. Upload hand-off checklist (for the human)

1. `check_sheet.py` PASS, and the preview looked at.
2. Upload as **Image** (not Decal); note the **Image** id.
3. Paste the id into the Config entry printed by `emitter_spec.py`.
4. In Studio: emitter `FlipbookIncompatible` is empty; frame order right; view at 10, 30 and 60 studs on sky and court;
   no dark halo; graphics quality 1 still shows it (or the fallback).
