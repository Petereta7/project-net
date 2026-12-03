# VFX art: anime smears, speed lines and impact effects as Roblox flipbooks

Researched Dec 3 2026 (Architect, for T-170: the human asked the Architect to "learn some art techniques" and then hand-draw the smears).
Roblox specs are **verified** from create.roblox.com on Dec 3 2026. Numbers marked *(rec)* are practitioner recommendations, not facts from
a source.

## 1. Roblox flipbook specs (verified)

| Item | Fact |
|---|---|
| `FlipbookLayout` | `None`, `Grid2x2` (4 frames), `Grid4x4` (16), `Grid8x8` (64), `Custom` (`FlipbookSizeX` / `FlipbookSizeY`) |
| Texture | Flipbooks need a **1024×1024** texture; its size must be an exact multiple of the layout (`FlipbookIncompatible` otherwise). Larger uploads are downscaled. Cells: 2×2 = 512 px, 4×4 = 256 px, 8×8 = 128 px. |
| `FlipbookMode` | `Loop`, `OneShot` (frame time = Lifetime ÷ frame count; `FlipbookFramerate` ignored), `PingPong`, `Random` (cross-fades) |
| `FlipbookFramerate` | NumberRange, max 30 fps; `FlipbookStartRandom` starts on a random frame |
| Frame order | Not stated by Roblox. The convention is row-major (left → right, then top → bottom). **Verify once with a numbered 2×2 test sheet.** |
| Padding | Docs: leave spacing between frames; mip filtering may need more. *(rec)* at least 12–16 px per side in 256 px cells, at least 8 px in 128 px cells. |
| Memory | Low-memory clients turn flipbooks off (older phones). Reuse sheets and keep them few. |
| Lighting | `LightEmission` 0 = normal blend, 1 = additive; `LightInfluence` 0 = world light ignored; `Brightness` applies only when LightInfluence is 0. |

**Our emitter settings** *(rec)*:
- `LightEmission` 0. Additive white vanishes on sky and on the white court.
- `LightInfluence` 0, `Brightness` 1.
- `Lifetime` min = max, so OneShot timing is fixed.
- `Rate` 0, and `:Emit(1)` from script on each trigger.
- `LockedToPart` true for smears attached to the body; `Speed` 0.
- `Rotation` set from the motion direction; `ZOffset` about ±0.5 to put the smear in front of or behind the body.

**Authoring rules:**
- **Timing comes from repeating cells.** OneShot gives every cell equal time, so to hold a drawing, put it in 2–3 consecutive cells.
- Particles can't be mirrored. Bake a mirrored sheet for left and right.
- Fill RGB = white in every pixel, transparent ones too. Straight alpha over black RGB gives grey fringes when mip-mapped.

## 2. Principles of 2D effects art

- **Smear types:**
  - stretched smear: the subject is stretched between two keys, for 1–2 frames;
  - multiples: copies of a limb along its path;
  - fragmented trails: pieces peel off the silhouette;
  - drybrush streaks: parallel lines along the motion, longer at the back;
  - full abstraction: the limb becomes a streak along its arc.

  Use smears only at top speed.
- **Placement:** track the fastest limb's tip across about 3 frames and run the effect along that curve. Streaks sit on the *back* of the
  limb, opposite the motion.
- **Crescent / slash:** one smooth crescent, like a windsock. The **leading head is widest**, the tail tapers to a point, and the curve
  follows the limb's path. It is fully formed for only 1–2 drawings. Stray bits break the flow. Thick lines read as near, thin as far.
- **Three phases:**
  1. Anticipation: short.
  2. Impact: peaks in value within the **first 25 %** of the lifetime.
  3. Dissipation: erosion, not a linear fade.

  Keep the leading edge brightest and sharpest.
- **Design:**
  - settle the main silhouette before details;
  - mix big, medium and small shapes with uneven spacing;
  - avoid symmetry, parallel repeats and tangents (shapes just touching).
- **Dissipation:** shapes **break into fragments** (teardrops that drift along the arc and shrink) rather than just fading.
- **Value:** the body of the effect is mid-to-high value, and pure white is saved for the impact flash. Hard edges pull the eye; secondary
  bits stay soft and low-opacity.
- **Anime timing:** on 2s at 24 fps each drawing holds about 83 ms; on 3s about 125 ms. A 0.25 s OneShot on 4×4 is about 16 ms per cell,
  so repeat each drawing 4–6 times. On 2×2 over 0.25 s, each drawing holds about 62 ms.

## 3. Procedural drawing recipes (Python / PIL)

Draw at **4× size**, then downsample with LANCZOS for anti-aliasing.

1. **Tapered stroke on a Bezier curve:**
   - about 64 samples of the centre P(t) and the unit normal N(t);
   - width w(t) = W · smoothstep(0, 0.1, t) · (1 − t)^0.7 (rounded head, pointed tail);
   - polygon from P ± N·w/2;
   - *(rec)* width : length between 1:6 and 1:15; at least 3 px wide at the final size.
2. **Crescent:**
   - outer circle (R) minus an inner circle (about 0.9 R) offset 0.15–0.25 R away from the head;
   - clipped to a 100–200° arc;
   - thickest (15–25 % of R) at the head;
   - same result: recipe 1 along a circular arc.
3. **Drybrush / ragged tail:**
   - split the stroke across its width into 5–12 bristles v ∈ [0, 1];
   - each bristle ends at t_end(v) = 1 − A · fbm(v · f), with A ≈ 0.3–0.5;
   - leave 10–30 % of the bristles as gaps;
   - clean head, jagged staggered tail.
4. **Erosion across frames:**
   - mask E(x, y) = 0.6 · t + 0.4 · noise (t: head 0 → tail 1);
   - frame k keeps E < 1 − τ_k, with τ = 0, 0.25, 0.5, 0.8, so it erodes from the tail toward the head;
   - width × 1, 0.8, 0.6, 0.35;
   - hard step edges (smoothstep ≤ 2 px) for the anime look;
   - late frames: cut into 3–6 teardrops pushed 5–10 % further along the arc.
5. **Speed lines:** 6–10 thin tapered lines, lengths in about 1 : 0.6 : 0.3 proportions, uneven spacing, a slight curve. Never evenly
   parallel.
6. **Colours** *(rec)*:
   - core `#FFFFFF`, on the leading edge only;
   - body `#F2F6FF` at alpha 0.85–1;
   - readability under-layer `#8FA6CC`, 2–4 px wider, alpha 0.5, so it reads against sky and the white court;
   - no blur beyond a feather of at most 1 px.

## 4. Per-effect recipes (R6 character ≈ 5 studs tall)

| Effect | Sheet | Lifetime | Drawings | Shape and size |
|---|---|---|---|---|
| **Run-leg smear** (each footfall, T-168.3) | 2×2 | 0.18–0.24 s | 1: 2–4 crescents wrapping hips and legs, opening backward; 2: tails eroded 30 %, split; 3: 3–6 teardrops; 4: specks or empty | Quad 3–4 studs. Gaps between streaks or alpha 0.35–0.6 inside, so the body shows through. Plus 3–5 drybrush lines behind the trailing leg, 1–1.5× leg length. |
| **Arm swing (spike)** | 4×4 | 0.28–0.35 s | 1–2 sliver; 3–6 full crescent (held); 7–10 thinning + drybrush tail; 11–14 fragments along the arc; 15–16 empty | 150–200° arc around the shoulder, radius ≈ arm + 20 % (~2.5 studs), head at the hand at the end of the swing. Mirrored sheet for the other arm. |
| **Dive** | 4×4 | 0.35–0.45 s | streaks held ~4 cells → erode from the back → fragments | 6–10 horizontal tapered streaks behind the body, head at the body, slight downward curve. Small landing puff. |
| **Block** | 2×2 | 0.2 s | flash band → fan → fragments → empty | Flat crescent band above the hands + 5–7 short radial streaks fanning up. |
| **Impact burst** (ball contact) | 2×2 or 4×4 | 0.2–0.3 s | 1–2 white disc + 6–10-spike star (uneven, long / short), held; 3 ring expands, spikes detach; 4 shards erode | 2 studs on a bump, 3–5 on a spike. The only effect with a full-white flash. |

**Readability in a fast competitive game:**
- Never cover the ball or the net; use `ZOffset` behind the ball.
- Size and intensity scale with the move: spike > bump > run.
- Everything is under ~0.45 s.
- *(rec)* Other players' effects are smaller or more transparent.
- One sheet is shared by every character, which also helps memory.

## Sources

- create.roblox.com: [particle emitters](https://create.roblox.com/docs/effects/particle-emitters),
  [ParticleFlipbookLayout](https://create.roblox.com/docs/reference/engine/enums/ParticleFlipbookLayout),
  [ParticleFlipbookMode](https://create.roblox.com/docs/reference/engine/enums/ParticleFlipbookMode),
  [ParticleFlipbookTextureCompatible](https://create.roblox.com/docs/reference/engine/enums/ParticleFlipbookTextureCompatible),
  [ParticleEmitter](https://create.roblox.com/docs/reference/engine/classes/ParticleEmitter)
- DevForum: [particle flipbooks beta](https://devforum.roblox.com/t/animated-particles-with-the-particle-flipbooks-beta/1718023),
  [texture resolution request](https://devforum.roblox.com/t/allow-us-to-use-any-resolution-texture-on-particleemitters/4468250);
  [roblox-flipbook-packer](https://github.com/nezuo/roblox-flipbook-packer)
- VFX Apprentice: [flipbooks in games](https://www.vfxapprentice.com/blog/what-are-flipbooks-in-games),
  [10 League of Legends VFX design tips](https://www.vfxapprentice.com/blog/10-league-of-legends-vfx-design-tips)
- Smears: [Wikipedia: Smear frame](https://en.wikipedia.org/wiki/Smear_frame),
  [Bloop Animation: smear frames](https://www.bloopanimation.com/the-art-of-smear-frames/),
  [Clip Studio tips 6170](https://tips.clip-studio.com/en-us/articles/6170), [Clip Studio tips 9237](https://tips.clip-studio.com/en-us/articles/9237)
- Slashes: [SlashFX tutorial 1](https://jasontomlee.itch.io/slashfx/devlog/555428/tutorial-1-how-to-concept-a-slash),
  [SlashFX tutorial 2](https://jasontomlee.itch.io/slashfx/devlog/629732/tutorial-2-slash-shape-fundamentals)
- Effects animation: [AWN: Elemental Magic](https://www.awn.com/animationworld/animated-scene-elemental-magic-classical-art-hand-drawn-effects-animation),
  [VFX Voice: hand-drawn effects](https://www.vfxvoice.com/the-return-of-hand-drawn-and-stylized-effects-animation/),
  [MediBang: wind effects](https://medibangpaint.com/en/use/2020/09/effect-for-expressing-wind),
  [alpha erosion](https://vfxdoc.readthedocs.io/en/latest/shaders/alpha-erosion/),
  [Game Developer: comic-book VFX (Hawked)](https://www.gamedeveloper.com/art/how-to-create-comic-book-style-vfx-for-games-like-in-hawked),
  [Kenney: drawing particle sprites](https://www.kenney.nl/learn/drawing-particle-effect-sprites)
