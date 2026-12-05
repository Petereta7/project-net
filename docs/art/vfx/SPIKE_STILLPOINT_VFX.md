# Spike and Stillpoint VFX, pass 2 (Architect, Dec 5 2026)

The human asked (11:30 PM PST Dec 4) for the ability and the spikes to look "flashier with pizazz but not overdone":
- punchy spikes, with a wind-up, a strong impact and a satisfying fade;
- layered colour depth;
- readable from every angle and distance;
- never in the way of the game.

The ability is **Stillpoint**, the game's only technique (freeze the world, then pick a cell on a top-down map).

This file holds the audit of what exists, the design, and the verification done so far. The art and the full layer-by-layer recipe are in [`pass2/`](pass2/): `recipe.json` is the source of truth for the numbers. The build task is **T-194** (lane A).

## 1. What exists today (audit of the code at 06efab6)

| Piece | Where | What it does |
|---|---|---|
| Touch puff | `src/client/Controllers/ContactFeedback.luau` + `Config.Feedback` | A pooled white **SmoothPlastic sphere** grows from 0.8 to 3.0 studs over 0.18 s, from transparency 0.7 to 1 (Quad Out), at the contact point, **over the ball**. Plus a pooled ParticleEmitter: 5 `smoke_main.dds` puffs, white, LightEmission 0, 0.25 s. The spike puff is ×1.3. The same for every touch type. |
| Thump | same | One built-in sample (`action_jump_land.mp3`); volume and pitch per kind; no Serve entry. |
| Hit-stop | `src/shared/HitStop.luau`, `Config.Anim.HitStop` | The body holds 3 frames on Spike and BlockPress (T-162). |
| Camera kick | `CameraMath.kick`, `Config.Camera.Kick` | 1.2° pitch and 0.5° roll × charge, decaying over 0.12 s, on our own spike only; setting `CameraKick`. |
| Run smear | `RunSmear` / `RunSmearView` | Pooled Beams stand-in (`Anim.RunSmear` 0). |
| Stillpoint | `FreezeController`, `StillpointController` | The freeze is an **instant** grey ColorCorrection (saturation −1 for everyone, −0.7 for the hitter), an anchor, and paused tracks. The hitter gets a top-down camera, flat blue/red floor tiles (transparency 0.4), a white hover tile and a countdown ring (UI). **No effect at all marks the activation, the pick or the release.** |
| Zone | HUD bar only | No world VFX (out of scope here; noted for later). |

**Verdict:**
- **The spikes have not had VFX work.** T-188 (the impact recipe system) and T-189 (shake / audio / haptics) are queued but unbuilt, so the spikes are part of this job.
- **Stillpoint has no VFX** beyond the grey grade.

This pass **builds on what exists**:
- the pooled no-Instance-per-contact pattern of ContactFeedback;
- HitStop and the camera kick (unchanged; the burst is timed to the hit-stop);
- the flipbook rules and textures of `VFX_ART.md`;
- the `FeedbackMath` tiers planned in T-188.

## 2. Design

### Spike (four beats)
1. **Wind-up** (while the spike charges in the air, up to 0.4 s): converging pink-violet lines and a small hot core at the hitting hand.
   - On your own screen they grow with charge (`charge_size` 1.4 → 2.8).
   - **Everyone else sees one fixed size (2.1)**, so the tell says "a spike is coming", not how hard (rule R5: no power leak to opponents).
   - Cleared on contact.
2. **Impact** (t = 0, during the 3-frame hit-stop): a 3-frame hot core flash, on your own screen only. Then, at t = 0.03 (after the ball has left):
   - an anime **burst** (star → shard ring → fragments → specks), about 6.4–7.9 studs;
   - a **shock ring** across the hit direction;
   - **5 spark streaks** fanned 55–85° around the ball's new direction;
   - a **floor-flat ring**.
3. **Fade** (0.12 → 0.35 s): the burst erodes into fragments and the ring breaks into arcs, both fading through violet to nothing. **Total ≤ 0.35 s.** Nothing pops out.
4. **Trail** (new, not in the preview): a short speed-gated ball trail on spiked balls, pink → violet → clear, about 0.15 s long, cleared on a new path. Sized for a 1.875-stud ball, so it marks the line without hiding the ball.

### Colour layers (depth, not one tint)
- **Spike:**
  - hot core #FFFFFF (additive, LightEmission 1);
  - inner #FFE0F4;
  - mid #FF5FC8 hot pink;
  - outer #9B4DFF violet (LightEmission 0.4–0.6);
  - an **opaque thin #1A0B33 indigo rim baked into the burst and ring sheets** (normal blend), so the effect keeps ≥ 3:1 contrast on bright sky and the tan court.
- **Why pink/violet:** the first draft's gold sat too close to the **yellow ball**. Pink/violet reads on sky, court and grey, and never looks like the ball.
- **Over time:** every layer's ColorSequence walks white → pink → violet as it ages, so the colour cools as the energy fades.
- **Stillpoint:** white → #CFF4FF ice → #6FA8FF, with a #18224D rim. It is cool and precise, the opposite of the spike's heat.

### Stillpoint (the ability)
- **Activation** (t = 0 to 0.27 s), played **while the grey grade tweens in over 0.15 s instead of snapping**, so the colour shows first and then reads by brightness:
  - a 3-frame ice core flash;
  - an expanding crystalline **ripple** (billboard, 3 → 9.5 studs);
  - a **floor ripple** (5 → 14 studs);
  - **inward "time stopping" lines** converging on the hitter.
- It **ends 0.27 s after activation, 0.02 s after the map camera's 0.25 s tween** (corrected after Coder A's T-194 part 1 check; the first version of this line said "before"). Over those last 0.02 s the layers are at transparency ~0.8, so they don't hide the blue/red tiles. The recipe stays as it is. If Studio shows any tint over the tiles, shorten the ripple layers to 0.25 s in `recipe.json` and in Config together.
- **Pick and release** (spec only, not previewed):
  - on the pick, a small floor ripple on the chosen cell (0.25 s, ice);
  - on the release, an outward ripple while the saturation tweens back over 0.15 s.

### Readability rules applied
- **The ball is never covered** after t = 0.05. The burst is offset 0.6–0.9 studs back along the incoming arm direction and starts at t = 0.03.
- **Viewer angle:** viewers whose camera looks within 65° of the ball's flight (your own shoulder camera, teammates behind, overhead) get the *aligned* emitter variant (ZOffset −8, faster fade). Everyone else gets ZOffset −1.
- **Sizes per viewer:** each client scales sizes by `clamp(cameraDistance / 12, 1, 2)`, so an opponent at 20–40 studs still sees a burst ≥ 164 px tall at 1080p.
- **Coverage:** your own spike peaks at **2.1 %** of the screen; the white flash area is **0.8 %**. The worst view at any distance is 5.5 %.
- **Lifetime:** nothing lasts longer than 0.35 s.

### Angle-proofing
- The burst, core, sparks and wind-up are camera-facing, so they read from every side.
- The shock ring is world-oriented, which adds depth from the front and the gameplay camera. Edge-on it shrinks to 0.02–0.16× its size, while the billboard burst holds 1.1–1.7×, so the shape never collapses.
- The floor ring lies flat and adds a grounding read from above.

### Budget
- **Particles:** about 13 alive at peak for a spike and 4 for Stillpoint. All emitters are pooled at Init and use `:Emit()`, with **no Instance per contact**.
- **Textures:** 3 flipbooks (`impact_burst_4x4`, `shock_ring_4x4`, `stillpoint_lines_4x4`) + 2 small singles (`core_flash`, `spark_streak`). That is one over the 2-sheet budget. If memory bites, the wind-up and Stillpoint lines can become inward `spark_streak` particles and `stillpoint_lines` can go.
- **Low graphics quality** (`UserGameSettings.SavedQualityLevel` ≤ 3): core + burst only.
- **Settings:**
  - the `ImpactEffects` setting (T-188) turns all of it off;
  - the human's pick "anime impact flashes off by default" applies to **full-screen** impact frames, which are not in this pass. The small local core flash (0.8 % of the screen, pale pink, 3 frames) stays on, behind the `Flash effects` toggle (T-189).

## 3. Verification so far

**Done here (2D compositing preview, not the engine):**
- All flipbooks PASS the skill's `check_sheet.py`. That includes `run_smear_2x2_v3.png`, whose new opaque #1F3A93 rim fixes the old underlay contrast warning.
- **`pass2/src/preview3d.py`** composites the layers as Roblox draws them: billboards, world-oriented and floor quads, additive versus normal blend, a 1.875-stud ball.
  - Views: front, side, top-down, behind and the real gameplay camera (12 back, 1.5 right, FOV 70).
  - Distances: 8, 20 and 40 studs, at 1920×1080.
  - Times: t = −0.25 … 0.35.
  - Outputs: [`pass2/preview/spike_views.jpg`](pass2/preview/spike_views.jpg), [`stillpoint_views.jpg`](pass2/preview/stillpoint_views.jpg), [`spike_hero.jpg`](pass2/preview/spike_hero.jpg), with the numbers in `pass2/metrics.json`.
- **Results:**
  - **the ball is never covered after t = 0.05 in any view;**
  - spike coverage peaks at 2.1 % (gameplay camera), worst 5.5 %;
  - Stillpoint 1.9 %, worst 4.8 %;
  - the flash ≤ 1 %;
  - the edge-on ring collapses but the burst holds.

**Not verifiable here, so it's for A's Studio session (T-194):**
- Whether **ZOffset depth-tests** as hoped against the ball, blockers and the net. The −8 variant may hide behind a blocker.
- Real **HDR / bloom** brightness of LightEmission 1 on the court.
- The **direction** the textures run under VelocityParallel / VelocityPerpendicular.
- **Mobile** cost (PerfProbe).
- The **trail** (not in the preview).
- Clearing the wind-up at contact.
- The hollow spark cone: Roblox's `SpreadAngle` can't do one, so use 5 fanned child attachments.

## 4. Tuning knobs (Config `Anim.Fx`, all TUNE; adjust by eye)

| Knob | Start | What it changes |
|---|---|---|
| `Spike.BurstScale` | 1.0 (= sizes above) | overall punch; 0.8–1.3 |
| `Spike.Life` | 0.30 s | the fade length; ≤ 0.35 |
| `Spike.CoreFlash` | on, 0.05 s | the 3-frame hot flash (own screen) |
| `Spike.Colors` | #FFE0F4 / #FF5FC8 / #9B4DFF | the palette (keep it away from the ball's yellow) |
| `Spike.LightEmission` | 0.4 burst, 0.5 ring, 0.8 sparks | glow; higher reads hotter on dark, washes on sky |
| `Spike.ChargeRemoteSize` | 2.1 | the opponents' wind-up tell |
| `DistanceComp.Max` | 2.0 | how much far effects are enlarged |
| `AlignedZOffset` / `AlignedAngle` | −8 / 65° | the ball-clear trick for camera-aligned viewers |
| `Stillpoint.GrayTween` | 0.15 s | how long the colour shows before the grey |
| `Stillpoint.RippleSize` | 9.5 / floor 14 | the activation size |
| `Trail.Width` / `Trail.Life` | 0.9 / 0.15 s | the spike trail |
