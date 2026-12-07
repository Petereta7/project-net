# G — Impact visuals: the punchline of each touch

Research for Project NET, Dec 5 2026, against `b11817d`. No repo files were changed.

**Tags:**
- **[V]** checked against the linked source.
- **[C]** read in our code, not seen in Studio.
- **[U]** unverified, or our own recommendation.

**All numbers in §3–§5 are [U]: starting points for the human to tune.**

## 1. Principles

1. **One instant, several channels**, all on the contact frame. Hit-stop, synced sound and camera control separated the best of 16
   action games ([Lin et al.](https://arxiv.org/pdf/2208.06155)) [V]. Swink's *polish* enhances without changing the simulation
   ([Game Developer](https://www.gamedeveloper.com/design/game-feel-the-secret-ingredient)) [U wording].
2. **Hit-stop scales with strength, has a cap, and is shorter when crowded** ([Sakurai, Famitsu](https://sourcegaming.info/2015/11/11/thoughts-on-hitstop-sakurais-famitsu-column-vol-490-1/)) [V].
   - More damage means a longer stop, and a sweet spot gets extra (Marth's tip).
   - There is a hard maximum.
   - It is not lengthened in free-for-alls, because a third player gets a free hit.

   For us: **perfect holds longest, and 12 players means a short cap.**
3. **Sakurai's 8 techniques** ([Nintendo Wire](https://nintendowire.com/news/2022/12/12/this-week-in-sakurai-12-5-12-11-fine-tuning-hit-stop-and-cheating-the-system/)) [V]:
   the struck body shakes more, with a still hitbox, vertically in the air, decaying; the attacker drifts; scale by camera distance.
   Smash's hit marks exist because the camera is far ([GoNintendo](https://www.gonintendo.com/contents/23556-masahiro-sakurai-discusses-hit-marks-in-his-latest-dev-video)) [V].
4. **Fighting games freeze about 9 / 11 / 13 frames** for light / medium / heavy ([Sonic Hurricane](https://sonichurricane.com/?p=1043))
   [V, secondary]. That is gameplay; ours stays cosmetic, at about a third.
5. **"Stick" in the target.** God of War's axe pauses "wedged" in the enemy ([GamesRadar](https://gamesradar.com/how-god-of-wars-combat-team-made-kratos-new-axe-feel-so-good)) [V].
   Hit reactions: zero cross-fade, additive shake, heavier hits shake more ([Game Developer](https://gamedeveloper.com/programming/the-role-of-animations-in-hit-effects)) [V].
6. **Juice carries information, in a medium dose.**
   - Vlambeer: muzzle flash, impact effect, hit reaction, permanence, shake, hit pause ([breakdown](https://dkliao.itch.io/the-art-of-screenshake-recreation/devlog/451576/quick-breakdown-of-all-the-effects), [Game Developer](https://gamedeveloper.com/design/vlambeer-co-founder-shares-advice-on-building-better-action-games)) [V].
   - *Juice It or Lose It*: squash and stretch, particles, shake ([GDC Vault](https://gdcvault.com/play/1016487/Juice-It-or-Lose)) [V]. Kao: medium beats none and extreme (`ANIMATION_AND_FEEL` §4).
7. **The impact frame** is one high-contrast frame at contact. In anime it is usually monochrome: silhouettes on a flat white or red
   field ([TV Tropes](https://tvtropes.org/pmwiki/pmwiki.php/Main/DeliberatelyMonochrome), [80.lv](https://80.lv/articles/learn-how-to-add-accents-to-your-animations-with-impact-frames)) [V].
   - The Demon Slayer game adds contrast through silhouettes and colour-codes who did what ([analysis](https://jbsiraudin.github.io/blog/demon-slayer-visual-grammar)) [V].
   - Guilty Gear Xrd holds key drawings with stepped animation ([GDC Vault](https://gdcvault.com/play/1022031/GuiltyGearXrd-s-Art-Style-The)) [U on the details].
   - Roblox recipe: speed lines, then a dark ColorCorrection, then a white Highlight on the player, then particles ([DevForum](https://devforum.roblox.com/t/advanced-impact-frames/2468478)) [V].
8. **Sports games put the feedback on the ball.**
   - Mario Tennis Aces gives each Chance Shot ball its own look: a flaming topspin, a sparkling blue trail ([Super Mario Wiki](https://mariowiki.com/Chance_Shot)) [V].
   - Rocket League's HDR audio makes key sounds stand out by *quieting the others* ([rocketleague.com](https://www.rocketleague.com/news/under-the-hood--an-inside-look-at-hdr-audio-coming-to-rocket-league)) [V]. For visuals: dim other players' effects.
   - Lethal League's hit pause grows with ball speed (`ANIMATION_AND_FEEL` §9) [V there].
   - **Not found:** sources for Haikyu!! game VFX or Spider-Man hit feel ([talk](https://gdcvault.com/play/1034543/Animation-Summit-Thwips-and-Hugs), unread).
9. **Effect shape** (`VFX_ART` §2): peak in the first 25 %, erode rather than fade, white only for the flash, under 0.45 s.
10. **Photosensitivity** ([XAG 118](https://learn.microsoft.com/en-us/gaming/accessibility/xbox-accessibility-guidelines/118)) [V]: a ≥ 10 %
    luminance change is a flash; > 3 per second or ≥ 20 % of the screen fails; red is stricter. Full-screen flashes are a risk.

## 2. Our build, measured [C]

**Every accepted touch** (`ContactFeedback`, `Config.Feedback`):
- **Puff:** a white sphere Part, 0.8 → 3.0 studs, transparency 0.7 → 1, 0.18 s, **centred on the contact point**.
- **Smoke:** 5 particles, 0.25 s.
- **Thump:** one shared sound, volume and pitch per kind.
- **Scaling:** only the spike's ×1.3 puff.

**Hit-stop:** 3 frames at 60 fps (50 ms). Body-only, on the Spike and BlockPress one-shots, seen by every viewer. The ball never
pauses.

**Camera kick:** on our own spike only, pitch 1.2° and roll 0.5° × charge, over 0.12 s.

**Not in use:** Highlight, Trail, flipbooks, ball squash, and the run smear Beams (`Anim.RunSmear` = 0). Post effects are static; the
ball is a yellow `Shape = Ball` Part.

| Touch | Hit-stop | Camera | Puff | Thump | Missing |
|---|---|---|---|---|---|
| Spike / jump serve (kind `Spike`) | 3 f | own kick | ×1.3 | 0.9 vol / 0.85 pitch | power and grade scaling, trail, squash, burst, flash |
| Block | 3 f | none | ×1 | 0.8 / 0.9 | stuff / soft tiers, burst, kick |
| Float serve (`Serve`) | none | none | ×1 | **silent** (no `Kinds.Serve`) | everything |
| Set | none | none | ×1 | 0.5 / 1.15 | grade, contact hold |
| Receive | none | none | ×1 | 0.6 / 1.0 | grade, incoming-speed scaling |
| Dive | none (T-186 adds it) | none | ×1 | 0.6 / 1.0 | dust, scaling |

**Findings:**
- **The T-165 grade is sent but never shown.** No client code reads `payload.grade`. Part 2 is open.
- **The puff hides the ball at contact.** The 1.875-stud ball sits inside a translucent white sphere of up to 3.9 studs for 0.18 s.
- **No hierarchy.** Every touch looks alike.

## 3. Impact recipes

**Reading the table:**
- **HS** = body hit-stop frames at 60 fps; the ball keeps running.
- **Flash** = your own touch only.
- **Burst** = the shared `VFX_ART` §4 flipbook (white core, `#F2F6FF` body, `#8FA6CC` underlay), placed **behind the ball** (offset
  along −v_out, `ZOffset` < 0).
- **Tiers:** perfect / good / late, with early counted as late. Block, float serve and dive have no grade, so they tier on public
  speed.

| Touch / tier | HS | Flash (own) | Burst: size, shape, life | Ball (drawn) | Body |
|---|---|---|---|---|---|
| **Spike perfect** | 4 | Highlight white 0.5 for 2 f, plus a 1-frame lift (≤ 8 % brightness) | 4 studs, 8-point star + ring + 8 streak sparks along v_out, 0.25 s | stretch 1.3 / 0.88 for 2 f; trail; warm tint `#FFB040` 0.3 s | hold; vertical shake 0.08 stud decaying over 4 f; kick ×1 |
| Spike good | 3 | Highlight 0.7, 1 f | 3 studs, star + 5 sparks, 0.22 s | 1.2 / 0.91; trail above the gate | hold; kick × charge |
| Spike late | 2 | none | 2 studs, ring only, alpha 0.5, 0.18 s | 1.1 / 0.95, 1 f | hold; kick × charge × 0.5 |
| **Block stuff** (ball goes down on the hitter's side) | 3, blocker **and** hitter | Highlight 0.6, 2 f | 3.5 studs, flat band + 6 radial streaks, 0.2 s | squash 1.25 against the hands' normal | hold + shake; kick 0.8° |
| Block soft | 2 | none | 2 studs, band, 0.18 s | 1.1, 1 f | hold |
| **Jump serve** perfect / good / late | 3 / 2 / 2 | Highlight 1 f on perfect | 3 / 2.5 / 2 studs, star + ring | stretch 1.2 / 1.15 / 1.1; trail by speed | hold; kick × charge × 0.7 |
| Float serve | 1 | none | 1.5 studs, ring | 1.05; **no** spin cue (that is the floater tell) | hand hold |
| **Set** perfect / good / late | 1 / 1 / 0 | perfect: 4 sparkles, no white | 1.8 / 1.4 / 1.2 studs, soft ring, 0.18 s | none | hands hold at the forehead (T-185) |
| **Receive** perfect / good / late | 1 / 0 / 0 | perfect: ring brightens | 1.6 / 1.3 / 1.1 studs, flat ring on the platform, 0.16 s | squash 1.05–1.15 by \|v_in\|, above half spike speed | recoil ∝ \|v_in\| (T-164) |
| **Dive** (by \|v_in\|) | 2 / 1 | none | 1.6 / 1.2 studs ring + floor dust on landing | squash by \|v_in\| | slide dust; hold (T-186) |

**The hierarchy is testable.**
- Within a kind: perfect > good > late on every column.
- Across kinds, the top tiers run spike > block > serve > set > receive.
- Only spike perfect and block stuff use full white.
- The trail gate is about 0.7 × `Spike.MaxSpeed`, roughly 98 studs/s.

**Anime impact frame** (setting `ImpactFrames`, **off by default**, because it is a full-screen flash). On your own perfect spike or
block stuff, for 1 frame:
- `NetColorCorrection` goes to Saturation −1 and Contrast +0.5;
- opponents get a black Highlight fill and you get a white one;
- the ball stays yellow, the only coloured thing on screen.

Roblox has no true invert effect [U].

## 4. Readability and fairness rules

- **R1. Never hide the ball.** No effect pixel sits between the camera and the ball for more than 1 frame. The squash keeps its volume.
- **R2. Screen-space effects are for your own touch only:** the lift, the impact frame, the Highlight and the kick.
- **R3. Others' effects are smaller.** Remote: ×0.6 size and alpha, no white core, half the sparks. Teammates: ×0.8.
- **R4. Distance.** A remote burst keeps at least about 24 px at 1080p, but is culled beyond 90 studs. Past that, the trail and the
  sound carry it.
- **R5. No hidden information.**
  - The grade stays with the toucher only (T-165).
  - Remote tiers come from public ball speed only.
  - Nothing pre-contact gives away aim or power.
- **R6. Cosmetic only.** The ball, the hitboxes, the sim hash and the drawn timing are untouched, except the flagged G1.
- **R7.** Everything lasts ≤ 0.3 s and peaks early. At most one screen-space effect at a time.
- **R8. Not colour alone.** Tiers differ in size, shape and sparks. No red/green pair, and no saturated-red flash.
- **R9. Settings:**
  - `ContactEffect` becomes `ImpactEffects`: Full / Reduced / Off;
  - plus `ImpactFrames`;
  - plus the existing `CameraKick`.

## 5. Mobile performance budget

**Facts [V]:**
- Particles ([docs](https://create.roblox.com/docs/effects/particle-emitters)):
  - an emitter caps at 100 particles/s on mobile;
  - size costs fill-rate;
  - overlapping transparency costs overdraw;
  - low-memory clients drop flipbooks.
- Highlight ([docs](https://create.roblox.com/docs/effects/highlighting)):
  - the first visible one costs up to about 1 ms of GPU on mobile, growing with screen coverage;
  - a hidden or fully transparent one is free;
  - adding or removing one forces a rebuild, so toggle properties instead.
- Partial transparency: avoid it ([design for performance](https://create.roblox.com/docs/performance-optimization/design)).
- DevForum benchmarks conflict ([thread](https://devforum.roblox.com/t/improve-the-performance-of-particleemitters/3547121)): measure.

**Budget [U]**, checked with PerfProbe on a low-end phone:

| Item | Cap |
|---|---|
| Instances made per touch | **0** (pooled at Init) |
| Particles per touch | ≤ 12 (1 burst quad + 1 white core, ≤ 8 sparks, ≤ 2 rings) *(A-223, 9:07 PM PST Dec 6: was ≤ 10 (1 flipbook quad, ≤ 8 sparks, 1 ring), replaced when the core and the FloorRing became their own layers; the phone PerfProbe decides, sparks 8 → 6 first if over)* |
| Live particles | ≤ 40 |
| Flipbook sheets | ≤ 2 at 1024², shared; the old puff is the fallback |
| Trails | 1, Lifetime 0.12 s, `Clear()` on every teleport |
| Highlights | 1 (ours), `FillTransparency` 1 when idle, visible ≤ 2 frames |
| Post effects | reuse `NetColorCorrection`, nothing new |
| VFX CPU | ≤ 0.3 ms per frame (p95) |
| Large translucent shapes | none |

## 6. Build list

**V** = pure visuals, client only, hash unchanged. **G** = touches gameplay or timing; the Architect or the human decides.

1. **V:** `FeedbackMath.impactTier(kind, speed, grade?, isLocal, dist)`, pure, values in `Config.Feedback.Impact`. Specs: the monotone
   hierarchy, remote ≤ local, mutations.
2. **V:** move the burst behind the ball and keep the puff only as the low-memory fallback. Add `Kinds.Serve`.
3. **V:** T-165 part 2: read `payload.grade` and draw the ring and sparkles.
4. **V:** the burst flipbook (`VFX_ART` §4), plus streak sparks with `Orientation = VelocityParallel`.
5. **V:** ball squash. A `Shape = Ball` Part is forced uniform [U], so draw the ball with a SpecialMesh or a MeshPart sphere.
6. **V:** a speed-gated trail with `Clear()` on hides, new paths, practice resets and replays, plus the spike tint.
7. **V:** hit-stop frames by tier:
   - the frames come from `impactTier`;
   - add Dive (T-186) and the 1-frame Set / Receive holds;
   - on a stuff, the blocker and the hitter both hold;
   - add the vertical micro-shake as an additive layer.
8. **V:** the own-character Highlight flash, plus the ≤ 8 % lift.
9. **V:** remote attenuation (R3, R4) and the `ImpactEffects` setting.
10. **V, human call:** `ImpactFrames`, checked against XAG 118.
11. **V:** a camera kick on our own block stuff and on a hard perfect receive (≤ 0.5°).
12. **G1: drawn-ball hit-stop.** The ball sticks to the hand for 1–2 frames on the local predicted spike, then `ReconcileTime` catches
    it up. **This changes when the ball is drawn.** It would apply on the hitter's own screen only, never a receiver's or a blocker's.
13. **G2: broadcast the grade** so others' effects scale by quality. It changes the payload and leaks a skill signal. Recommendation:
    no.
14. **G3: global slow-motion on contact.** Never, in a multiplayer game.
15. **V, design call:** a cosmetic spin cue, a two-tone ball texture. Floaters show none, which is a fair, public tell.

**Accept:** 30 fps captures of every §3 row (local and remote), a frame check that the ball is never covered, phone PerfProbe numbers.
