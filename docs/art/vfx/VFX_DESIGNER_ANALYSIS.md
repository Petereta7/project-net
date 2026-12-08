# What a bought VFX skill does that we don't (T-256)

**Human, 9:5x AM–11:0x AM PST Dec 8:**
- "I want to rival this guys vfx designer skill";
- "we Will analyze it and find out why we haven't applied it to our vfx";
- "master prompt: run multiple agents to analyze how this skill works and how to improve it do reserach if needed";
- VFX priority: "asap".

**The package:** quanthebear's VFX Designer v2.2 (Gumroad), bought by the human.
- 329 files, mirrored privately for the analysis. The package itself is **not** in this repo.
- Five agents analysed it: method, code, visuals, our side, and platform research. This page is the synthesis.
- References like `scripts/luau/Screen.luau:42` are paths inside his package.

## 1. How his skill works

1. **Interview** (≤ 2 question rounds). The "vibe" decides the timing, the shapes and the palette. It posts a move plan, then builds without asking again.
2. **Reference study.**
   - Steps through the clip: a 1 s sweep, then 0.1–0.25 s steps, then 1-frame crops at native resolution around every beat.
   - Measures the peak frames: share of near-black, share of white, saturation, coverage.
3. **Detail inventory.** Every element becomes a row: first and last frame, where, size relative to the caster, path, how it grows and fades, colour, and the beat it serves. "A move is done when every row is there, not when it looks close."
4. **Move sheet.** Three ideas that differ in kind, beats on a timeline, and big / medium / small layers. Each colour has one meaning.
5. **Art.**
   - The library holds 113 textures (97 painted, 16 drawn in code).
   - Every texture is **greyscale heat + alpha, recoloured at runtime through a colour ramp**.
   - Missing pieces are drawn in code or prompted from an image AI. Solid things are Blender meshes.
6. **Build.**
   - One kit module per kit, with **beats on a move clock**.
   - **Hit-stop** slows that clock to 1 %; the struck side stops one frame shorter.
7. **Film.** A Studio camera, Windows capture forced to 60 fps, the take trimmed on the hit.
8. **Gates** (`tools/qa.py`):
   - nothing frozen for 0.25 s;
   - no white-out over 3 frames;
   - near-black / white / saturation / coverage within each reference's limits;
   - an A / reference / B sheet that picks "A or B and the two differences that decide it";
   - loop until every move passes and wins.

## 2. Why ours lags (each with repo evidence)

1. **The game still shows pass 2.** Pass 3 (T-250) and per-action (T-251) were never built; nothing in `src/` mentions pass 3. Every kind keeps the spike's star (`SpikeFxModel.luau:347`, the `burst` flag always true at `FeedbackMath.luau:537`). That is "a receive and a set and a spike all have the same effect".
2. **The sizes were read as fractions.**
   - The research's absolute sizes (spike 4, set 1.8, receive 1.6 studs; `GAMEFEEL_IMPACT_VFX.md:89-97`) became `tier.Size / 4` of a 7.9-stud burst (`SpikeFxModel.luau:358`), about 2× too big.
   - Then × charge 1.15 and × distance up to 2.0: about 18 studs for a far viewer, against a 1.875-stud ball.
3. **"No new textures" (T-188).** So the set and receive rings became a squashed star.
4. **No Studio look before shipping.** The per-touch views went live with "Studio: none run" (`STATUS-C.md:2116,2177,2223`). Lane A holds every Studio, upload and filming job.
5. **The queue put VFX last.** The scope line (TASKS:44) and rule 7 (TASKS:31) push cosmetics back. T-253 / T-254 / T-255 went ahead of T-250, and lane C was down when T-250 / T-251 arrived.
6. **Flat art by construction.**
   - Ours: 8 grey levels (a white fill plus a 3 px outline) against his 35+; clean polygon edges.
   - All our layers end together by 0.3 s, pink and concentric.
   - No reference clip and no filmed gate.

## 3. His techniques: adopt / adapt / skip

| Technique | Where | Verdict |
|---|---|---|
| Detail inventory from reference frames | `references/reference-to-moveset.md:25-36` | **Adopt.** Every hit kind gets an inventory before art. |
| Value-ramp textures (heat + alpha, recoloured) | `scripts/sprites.py:533-598`, `luau/Elements.luau:15-18` | **Adapt.** Bake value ramps (core, 2–3 bands, falloff) into our uploaded sheets; colour from the emitter's sequence. |
| Colour over life: born white → hot → dark | `luau/Eclipse.luau:3-39` | **Adopt.** |
| Burst grows from 0 in 2–3 frames, peaks in the first quarter of its life | `references/modern-look.md:56,134` | **Adopt** (pass 3 starts at 95 %: revisit). |
| Staggered layers, lifetimes ± 30–50 %, one layer that outlives the burst | `references/research/smoothness.md:349-350` | **Adopt.** Spike sparks fly 0.2–0.4 s and slow; dive dust drifts. |
| Torn edges, a bright leading edge, tapered broken rings | library `hits/*`, `scripts/paint_lines.py:194-227` | **Adopt** in pass 4 art. |
| Black "ink" twin / dark flecks behind bright bursts | `references/modern-look.md:132-133` | **Adapt.** Spike perfect and stuff block only; alpha-blended, for contrast on our bright court. |
| Additive only on small hot pieces; bodies alpha | `luau/Fire.luau:84-88` | **Adopt.** It matches our LightEmission 0 rule. Live uses 0.4–1: fix. |
| Hit-stop (1 % clock, the struck side 1 frame shorter) | `luau/Body.luau:220,320-332` | **Adapt.** Spike / stuff on your own screen only, 2–4 frames, never desyncing the ball. |
| Trauma² Perlin shake (≤ 3.6°, fall 1.25/s) | `luau/Screen.luau:42-66` | **Adapt.** Own screen; honour Reduce Motion and the Screen effects setting. |
| Catmull-Rom Bezier beam ribbons instead of `Trail` | `luau/Fire.luau:1205-1284` | **Adapt** for the ball's spike trail. Pool the beams; no per-frame allocation. |
| Film + gates + A/B pick | `tools/qa.py`, `tools/shoot.py`, `tools/rec.py` | **Adapt** for lane A: a freeze gate and a white-out gate as-is; tone limits **re-measured on our court** (mean brightness 0.65, not his dark stage). |
| Shipping textures as Luau data via EditableImage | `luau/Sprites.luau:39-113` | **Skip.** Opt-in security setting; per-device memory budget, unpublished; not documented on particles / beams; no streaming. Uploaded Images are the better path. |
| Screen dims, full-screen tints, world darkening | `luau/Domain.luau`, `KitBlaze.luau:166-194` | **Skip** for hits (flash safety, 12 players). |
| His runtime habits | `Fx.luau:216-224`, `Trail.luau:155` | **Skip.** NumberSequences every frame, little pooling, `--!nocheck`, no phone or 2-player testing. |

**Where we are already ahead:**
- flash safety;
- the mobile budget;
- R1–R9 readability;
- per-viewer scaling;
- pooling;
- rows and mutants.

## 4. Platform facts (research, Dec 8 2026)

- **EditableImage / EditableMesh:**
  - published games need "Allow Mesh / Image APIs";
  - the client memory budget is per device and unpublished (`nil` when exhausted);
  - they are client-local;
  - on particles, beams and trails only "asset URIs" are documented.
- **Flipbooks:** `FlipbookFramerate` caps at 30; clients disable flipbooks when low on memory.
- **Particle rate:** 100 particles/s per emitter on mobile.
- **New, Studio beta (Dec 4 2026), not publishable yet:** ParticleEmitter Detail texture, Warp and **AlphaErosion** (dissolve over life). Watch it: erosion is what our sheets fake.

## 5. What changes (T-256)

See TASKS T-256:
- C builds T-250 + T-251 now, with sizes in absolute studs;
- the art becomes pass 4 in this style for our court;
- A runs the bought skill on the human's PC and adds a film-and-compare loop;
- the Architect folds these methods into the vfx-flipbook skill.
