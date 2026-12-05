# Impact tiers, readability rules, budget

Source: Project NET `docs/research/library/GAMEFEEL_IMPACT_VFX.md` §3–§5 (Dec 5 2026). Every number is a **starting
value for the human to tune [U]**. In the repo, values live in `src/shared/Config.luau` (`Config.Feedback.Impact`),
never in code.

## Tier table

- **HS** = body hit-stop frames at 60 fps; the ball never pauses.
- **Flash** = your own touch only.
- **Burst** = the shared burst flipbook, placed **behind the ball**: offset along −v_out, `ZOffset` < 0.

| Touch / tier | HS | Flash (own) | Burst: size, shape, life | Ball (drawn) | Body |
|---|---|---|---|---|---|
| **Spike perfect** | 4 | Highlight white 0.5 for 2 f + 1-frame lift ≤ 8 % brightness | 4 studs; 8-point star + ring + 8 streak sparks along v_out; 0.25 s | stretch 1.3 / 0.88 for 2 f; trail; warm tint `#FFB040` 0.3 s | hold; vertical shake 0.08 stud over 4 f; kick ×1 |
| Spike good | 3 | Highlight 0.7, 1 f | 3 studs; star + 5 sparks; 0.22 s | 1.2 / 0.91; trail above the gate | hold; kick × charge |
| Spike late | 2 | none | 2 studs; ring only, alpha 0.5; 0.18 s | 1.1 / 0.95, 1 f | hold; kick × charge × 0.5 |
| **Block stuff** | 3 (blocker and hitter) | Highlight 0.6, 2 f | 3.5 studs; flat band + 6 radial streaks; 0.2 s | squash 1.25 against the hands | hold + shake; kick 0.8° |
| Block soft | 2 | none | 2 studs; band; 0.18 s | 1.1, 1 f | hold |
| **Jump serve** P / G / L | 3 / 2 / 2 | Highlight 1 f on perfect | 3 / 2.5 / 2 studs; star + ring | stretch 1.2 / 1.15 / 1.1; trail by speed | hold; kick × charge × 0.7 |
| Float serve | 1 | none | 1.5 studs; ring | 1.05; **no spin cue** (that is the floater's tell) | hand hold |
| **Set** P / G / L | 1 / 1 / 0 | perfect: 4 sparkles, no white | 1.8 / 1.4 / 1.2 studs; soft ring; 0.18 s | none | hands hold at the forehead |
| **Receive** P / G / L | 1 / 0 / 0 | perfect: ring brightens | 1.6 / 1.3 / 1.1 studs; flat ring on the platform; 0.16 s | squash 1.05–1.15 by \|v_in\| | recoil ∝ \|v_in\| |
| **Dive** (by \|v_in\|) | 2 / 1 | none | 1.6 / 1.2 studs ring + floor dust on landing | squash by \|v_in\| | slide dust; hold |

**The hierarchy, testable:**
- Within a kind, perfect > good > late in every column.
- Across kinds, the top tiers go spike > block > serve > set > receive.
- Only spike perfect and block stuff use full white.
- The trail gate is ≈ 0.7 × `Spike.MaxSpeed` ≈ 98 studs/s.

**Which sheet for which row** (`make_sheet.py` presets):

| Row | Preset and knobs |
|---|---|
| star burst | `burst` (`--param spikes=8` for spike perfect) |
| spike sparks | `sparks --param spread=70 direction=<v_out on screen>`; or single streak particles with `Orientation = VelocityParallel` |
| set / receive / float-serve ring | `ring` |
| floor ring (receive platform, dive) | `ring --param squash=0.35` |
| block band | the custom `--draw` example in `effect_recipes.md` §5 (flat crescent band + 6 radial streaks; tested) |
| arm swing / dive / run smear | `smear` (+ `--mirror` for the other side) |
| motion lines | `speedlines` |

Use **one burst sheet** for every tier and scale it with `Size`, `Color` and the emit count. Per-tier sheets eat the
2-sheet budget.

## Readability and fairness rules

- **R1 Never hide the ball.** No effect pixel between the camera and the ball for more than 1 frame. The burst sits
  behind the ball. The old puff (a white sphere centred on the contact) breaks this.
- **R2 Screen-space effects are for your own touch only:** lift, impact frame, Highlight, camera kick.
- **R3 Others' effects are smaller.** Remote: ×0.6 size and alpha, no white core, half the sparks. Teammates ×0.8.
- **R4 Distance.** A remote burst keeps ≥ 24 px at 1080p and is culled beyond 90 studs (screen px = 771 × studs ÷
  distance at FOV 70, 1080p; ×0.36 on a phone).
- **R5 No hidden information.** The timing grade stays with the toucher. Remote tiers come from public ball speed only.
  Nothing before contact gives away aim or power.
- **R6 Cosmetic only.** Ball, hitboxes, sim hash and drawn timing are untouched.
- **R7** Everything lasts **≤ 0.3 s** and peaks early. At most one screen-space effect at a time.
- **R8 Not colour alone.** Tiers differ in size, shape and sparks. No red/green pair. No saturated-red flash.
- **R9 Settings.** `ImpactEffects` Full / Reduced / Off, `ImpactFrames` (off by default), `CameraKick`.

## Mobile budget (check with PerfProbe on a low-end phone)

| Item | Cap |
|---|---|
| Instances made per touch | **0** (pooled at Init) |
| Particles per touch | ≤ 10 (1 flipbook quad, ≤ 8 sparks, 1 ring) |
| Live particles | ≤ 40 |
| Flipbook sheets | ≤ 2 at 1024², shared; the puff is the low-memory fallback |
| Trails | 1; Lifetime 0.12 s; `Clear()` on every teleport |
| Highlights | 1 (ours); `FillTransparency` 1 when idle; visible ≤ 2 frames |
| Post effects | reuse `NetColorCorrection`; nothing new |
| VFX CPU | ≤ 0.3 ms per frame (p95) |
| Large translucent shapes | none |

Roblox's own figures behind it [V]:
- 100 particles/s per emitter on mobile (400 on desktop).
- The first Highlight costs up to ~1 ms of GPU on mobile.
- Low-memory clients drop flipbooks.
- Avoid partial transparency and overdraw.
- Changing emitter properties at runtime is expensive.
