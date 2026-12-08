# VFX pass 3: sharper, punchier, smaller hit effects (T-250)

**Human, 10:1x PM PST Dec 7 (master prompt):** "the hit effects seem to static flat and a little too big i need it more of a sharper punchy effect thats not so basic"

## What was wrong (measured against our build)

| Complaint | Cause in pass 2 (`docs/art/vfx/pass2/recipe.json`, `Config.Anim.Fx.Layers.Spike`) |
|---|---|
| **Too big** | The spike-perfect burst draws **6.4 → 7.9 studs** (the research row said 4), × charge up to 1.15, × distance compensation up to **2.0**. The ring and the floor ring both end at 7.8. Every other touch is a fraction of this (tier `Size` / 4), so they're all oversized too. |
| **Static** | The burst *grows the whole time* (6.4 → 7.5 → 7.9) and stays fully opaque until 40 % of a 0.3 s life. It's 6 drawings, each held 2–3 cells, centred and symmetric. It reads as a sticker that slowly inflates. |
| **Flat** | Every layer except the rings is a camera-facing billboard. The burst gets a random 0–360° rotation, so nothing points where the ball went. The sparks are fat squares (1.6 studs) in a sideways hollow cone (55–85° off the ball's direction). |
| **Basic** | It's a generic comic 9-point star with a thick outline that turns into a donut ring of blobs. |

## What changes

- **New sheets** (both PASS `check_sheet.py`, with no WARNs; check output in `*_check.txt`):
  - **`impact_needle_4x4.png`** (`src/fx_draw3.py:needle_burst`, holds 3,3,3,3,4, OneShot 0.22 s):
    - uneven tapered needles; the long ones point along the cell's **+x**, which is the ball's outgoing direction, with a short back-spray;
    - a small sharp 4-point hot core on the snap drawing only (never a ball-like disc);
    - then the needles detach and erode into blades and specks.
  - **`shock_thin_4x4.png`** (`src/fx_draw3.py:thin_ring`, holds 3,3,3,3,4, OneShot 0.20 s): a hairline ring, closed for one drawing only, that opens into three thinning arcs and sheds specks.
  - Both are white-value bodies with the same baked 3 px `#1A0B33` rim as pass 2, so the emitters' colour sequences work unchanged.
  - 1024², padding 16 px, white RGB under alpha 0. Contrast ≥ 4.4:1 on all 7 of our backgrounds.
- **`recipe.json`:** pass 2's recipe with the spike family re-timed. Each changed layer lists its `changed` fields (old → new).
  - **Sizes:**
    - burst 7.9 → peak **5.5**, starting at 95 % of peak, reaching it by 12 % of life, then shrinking to 3.9 while the sheet erodes;
    - ring 7.8 → **5.4** (85 % of its size in the first 30 % of life);
    - floor ring 7.8 → **6.0**;
    - core **2.8 → 2.4**, at peak from frame 0;
    - distance compensation max **2.0 → 1.4**.
  - **Timing:**
    - burst life 0.3 → **0.22 s**;
    - burst emitted **on** the contact frame (was +0.03 s);
    - rings 1 frame later (0.016 s);
    - core 0.04 s (2–3 frames).
  - **Direction:**
    - the burst's rotation is the **screen angle of v_out for this viewer** (± 12° of jitter), and `axis_sign` +1 points the needles where the ball goes;
    - the sparks are a **forward cone 8–35° around v_out**, needles not squares (`VelocityParallel` + `Squash` 3, size 0.35 → 0.08), at mixed speeds 32–72 and lifetimes 0.1–0.22 s, with drag 0.07, so they shoot out and stop.
- **`size_compare.png`:** pass 2 against pass 3 at the same scale (a 5-stud character, the 1.875-stud ball leaving at ~100 studs/s).

## Not adopted (from the research, `T-250` notes)

- **A 3D torus mesh shockwave.** It needs a mesh upload; the ring is already `VelocityPerpendicular`. Revisit if the ring still reads flat.
- **A dark underlay layer.** The baked rim already gives ≥ 4.4:1.
- **A monochrome impact frame.** It's a full-screen flash, already behind the off-by-default ImpactFrames setting.

## Still to verify in Studio (A)

- The Squash sign with `VelocityParallel`.
- The zero direction and sign of a FacingCamera particle's `Rotation`: the long needle must point along the ball's screen direction.
- Whether `TimeScale 0` holds an already-emitted particle (for the optional hit-stop hold).
- Size at 10 / 30 / 60 studs, at graphics quality 1.
