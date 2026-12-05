# R3: the attack family (approach, flight, spike, feint, landing, jump serve)

**Method.** I ran an offline FK model, `tests/RigFK` on the T062 rig, with the live `Anim.Poses`. The scripts are `r3fk/tools/r3_attack.luau` and `r3_var.luau` in the scratchpad, plus `tools/spike_fit`.
- **"clear"** = a forearm or hand, or a shin or foot, lies ≥ 0.3 stud outside the torso's projected box, counted from behind and from the side.
- **W / H** = the silhouette's width and height.

Airtimes are computed from `Jump.*`. **Nothing here is verified in Studio.** Every change is visual unless it is marked **GAMEPLAY**.

## 1. References

- **Approach.**
  - Slow–quick–quick: the long penultimate step lowers the COM, and the arms swing back until they are parallel to the floor.
  - The left foot plants ahead of the right to open the hips. The arms then swing up as the legs push ([Volleyball Canada](https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Attacking_Basics_-_Basic_Mechanics_cross_court_for_e_module_skill_description.pdf); [Honish](https://mspace.lib.umanitoba.ca/server/api/core/bitstreams/c622d656-5a11-4e2c-b57e-5e90327df7bb/content)).
  - Elite plant: set-up 0.09–0.10 s and extension 0.08–0.11 s, with the knee at ~110° (Colvin, in [ISBS 2606](https://ojs.ub.uni-konstanz.de/cpa/article/view/2606/2454)).
- **Arm.**
  - Cocking ends at full horizontal abduction, with more than 90° of abduction and external rotation ([JSSM 21:465](https://www.jssm.org/jssm-21-465.xml-Fulltext)).
  - Maximum external rotation 160–164°. At contact the shoulder is abducted ~130° and the elbow bent 34° ([Reeser 2010](https://pmc.ncbi.nlm.nih.gov/articles/PMC3445065)).
  - The **roll shot** (our feint): external rotation 129°, elbow 43°, internal-rotation speed half the spike's. That is a smaller cock, not "none".
- **Cues.**
  - Cocked: the left arm points at the ball, the left shoulder "slightly above the right".
  - Contact: "the right shoulder rises above the left".
  - The arm finishes across the body, and the landing is two-footed (Volleyball Canada).
- **Timing.**
  - Preparation 0.13–0.14 s, action 0.17–0.19 s ([Wedaman](https://ojs.ub.uni-konstanz.de/cpa/article/view/2144/2003)).
  - Jump serve: maximum external rotation at ~40 % of the air phase. Pelvic forward-tilt speed is the strongest predictor of hand speed ([Liu 2025](https://pmc.ncbi.nlm.nih.gov/articles/PMC12751981/)).
  - Jump-serve toss → contact 1.62–1.66 s ([ISBS 2620](https://ojs.ub.uni-konstanz.de/cpa/article/view/2620/2462)).
- **Landing.** 3.7 × body weight on two feet ([PMC9188216](https://pmc.ncbi.nlm.nih.gov/articles/PMC9188216)). The knees touch down at 160–167° ([ISBS 1971](https://ojs.ub.uni-konstanz.de/cpa/article/view/1971/1839)).
- **Anime.**
  - The Haikyu!! film stretches the timing at each touch so it reads, adds preparation poses, pauses as the ball rises, and exaggerates jump height ([CGWorld](https://cgworld.jp/article/2408-haikyumovie02.html)).
  - Wide spacing reads as force ([Full Frontal](https://fullfrontal.moe/animation-fundamentals-timing-and-spacing/)).
  - "The longer you hold an antic, the faster the action can be." Moving holds keep a pose alive ([anim.works](https://anim.works/?p=25924)).
  - Smears fill large gaps ([Wikipedia](https://en.wikipedia.org/wiki/Smear_frame)).
- **Games.**
  - Skullgirls: one frame of anticipation already helps readability; overshoot by a frame ([80.lv](https://80.lv/articles/tips-on-making-fluid-and-powerful-animations); [GDC 2014](https://gdcvault.com/play/1020575/Animation-Bootcamp-Fluid-and-Powerful)).
  - Dark Souls 3: signal + attack ≥ 340 ms to be readable ([Game Developer](https://www.gamedeveloper.com/game-platforms/anatomy-of-an-enemy-attack-in-dark-souls-3)).
  - Hit-stop: `ANIMATION_AND_FEEL` §4.

## 2. The sequence at 30 fps (f = frames)

| phase | real | SPIKED (T-078) | ours | proposed (on 2s after T-169.3) |
|---|---|---|---|---|
| plant / dip | 5–6 f | — | blend 4 f, then held while Space is down (≤ 15 f, deepening) | keep |
| take-off stretch | 3–4 f | — | key at 3 f, held **1.5 f** | **hold to 0.18 s (2 drawings)** |
| airtime | ~21–26 f | — | 22–29 f (0.72–0.98 s) | — |
| cock | 4 f | builds for 15 f | 65 % at 4 f, 100 % at 15 f | **arm 90 % at 4 f**; trunk keeps building |
| release → hand at contact | ~3 f | ~1 f | 2.4 f | keep: smear + contact frame |
| hit-stop | — | — | 50 ms = **1.5 f** | lerp(2, 4, power) @60 (small code) |
| tuck | — | +2 f, ~6 f compact | +2 f, held 6 f | keep |
| unfold → flight | — | the legs reach down | 4 + 3 f | keep |
| landing | force peak ~1 f | ≈ 12 f sink | low by 3–4 f, recovered by 10 f | see Landing |

**Smears only where the spacing is wide:**
- dip → stretch;
- release → contact: the hand travels **4.2 studs in 2.4 f**, which is `VFX_ART`'s arm-arc sheet;
- contact → tuck: the hip pitch reaches 2,600 °/s in `spike_fit`.

Everything else is a moving hold.

## 3. Per pose

### Approach, Dip, Takeoff

- **Ours.**
  - `Dip`: Root −10 / Y −0.93, Waist −15, Shoulders −65 roll 20, Hips 100, Knees −90.
  - Plus `Approach`: Root yaw −20, LeftHip +15, RightHip −5, Shoulders roll +10.
  - Measured: from behind, 4 limbs clear (W 5.1–5.3). From the side, 2–3 clear.
  - The hands are about horizontal behind, which matches the reference. The line of action leans only **17–18°**, against ~30° real.
  - **T-181 already queues** the dip lean (Root −18 / Waist −20) and the Approach hips +10.
- **`Takeoff`.** Shoulders 148 roll 10, Ankles −35. It is a good stretch (4 clear, H 5.81), but it shows for 1.5 frames, and from behind the arms form an "I".
- **Changes:**
  - `Takeoff.Shoulders` → **160 / roll 20**: a V from behind, hands 1.77 → ~2.2 out.
  - `Ankles` → **−45**: the line extends (§8 −60).
  - `OneShots.Takeoff`: second Takeoff key 0.15 → **0.18**.
  - `ApproachTakeoff` inherits all three.
- **Test:** the stretch is on ≥ 2 frames at 30 fps, and the hands are ≥ 2 studs apart from behind.

### Airborne, FlightRise, FlightFall

- **Ours.** All three have 4 limbs clear. `FlightFall`: Knees −36, Hips 22, Shoulders 60 roll 25. With the drift's flex, the knees touch down at ~134° included. Real knees are 160–167°, and SPIKED's legs "reach down", so ours lose the reach-then-absorb contrast.
- **Change:** `FlightFall` Knees → **−22**, Hips → **15**, Ankles → **−20**, Shoulders roll → **35** (balance splay from behind).
- **Test:** knees ≥ 150° on the frame before touchdown.

### SpikeCocked

- **Ours.**
  - Root yaw −38 / pitch 5; Waist 21 / −25 / roll −8; RightShoulder −20 / 110 / 115; elbow 80; LeftShoulder 161 / 20; Knees −80 / −107.
  - At full weight every bow check passes, but **elbowUp is 0.20, the floor of its range**. The right shoulder is 0.68 below the left, which matches the cue.
  - From behind: **W 3.70, narrower than Airborne's 4.00**, and the hitting hand overlaps the head (t078's blob).
- **Wind-up timing bug.** At the 65 % weight (0.13 s) the bow fails: the hand is 0.64 **in front of** the head and the forearm tilts 39°.
  - The hand gets behind the head only at ~90 % (≈ 0.41 s). Every check passes only near 100 % (0.5 s).
  - So a full-power spike released at `Spike.ChargeTime` 0.4 s never shows the bow, and quick spikes show the arm forward.

| change | measured effect |
|---|---|
| `RightShoulder.roll` 110 → **125** | elbowUp 0.20 → 0.38, handUp 0.29 → 0.44 (+50 %); every bow check passes |
| `Waist.roll` −8 → **−12** | shoulder tilt −0.79; the left hand 1.41 above the head |
| new **`SpikeWindupFirstArm` 0.9** (small code: the hitting arm's own `first`) | the bow at the cock's 0.13 s; trunk and Neck keep 0.65 → 1 over 0.5 s, so the visible build stays (the human's T-078 ask) |
| T-183, queued: LeftShoulder roll 35, LeftKnee −55 | — |

**Test:** `spike_fit` passes every bow check at weight 0.9 and at full weight. A blind reader names the cock from behind (handbook 08, view 1).

### SpikeAction (contact)

- **Ideal.** A long toes-to-hand diagonal. The hitting shoulder rises over the other. The off arm pulls down, and the pelvis tilts forward (Liu).
- **Ours.** Root −5 / yaw 15, Waist −3, RightShoulder 170 / elbow 10, LeftShoulder 15 / elbow 45, legs straight. That makes an **"I"** (t162): the line leans 4°, the hand is 0.55 above the head, the shoulders are level (−0.09), and the off arm is hidden from the side.

| change | measured effect |
|---|---|
| `Waist.roll` 0 → **+15** | dy +0.41: a **1.1-stud shoulder seesaw** from the cock, in the frontal plane, so it reads from behind *and* from the front; the hand rises to 0.88 above the head (H 6.04) |
| `Root.pitch` −5 → **−12** | the line leans 8°; the body goes over the ball |
| `LeftShoulder` roll **25**, `LeftElbow` 45 → **70** | the off arm clears the torso (2.2 out) |

The hitbox is a sphere fixed to the root, so all of this stays visual.

**Test:** the contact frame shows ≥ 3 limbs clear in views 1 and 4, and the shoulder line flips between the cock and contact frames in the far front view.

### SpikeScrunch, SpikeTuckHold, SpikeFollow

- **Measured.** The legs pass straight (knee 168°) at +0.05 and fold to hips 128 by +0.13. H drops **5.87 → 3.91 in 2 frames**. That big → small contrast is the read, so keep the tuck compact.
- **The hitting arm's finish.** It crosses the body, so it is hidden from behind. Every variant I tried (pitch 35–45, roll −30/−35, elbow 15–20) still crosses the midline. That is inherent; the finish reads from the front and the side.
- **The hold.** It drifts only the knees (133 → 120°).
- **Change:** `SpikeTuckHold.RightShoulder.pitch` 20 → **28**, so the arm keeps settling (rule 4).

### Feint

- **Ours.** RightShoulder 178 / roll 5, elbow 5, wrist 30, with **contact at 0.20 s**.
- **Bugs (inferred from the code):**
  1. **The arm arrives late.** The shot starts on release, or on the touch broadcast. The ball leaves within ≤ 0.1 s at 22 studs/s, so at 0.20 the hand is **2–4 studs behind the ball** (3–6 frames late).
  2. **No `Cocking` and no `Slerp`.**
     - `@from` is the cocked pose (yaw 115). The clamp drops it to 100 on the first frame: a 15° pop.
     - The straight Euler path is the one R-018 found drops the elbow below the shoulder.
- **Changes:**
  - Contact key → **0.10**, Duration → **0.35**, `Ends.RightWrist` → **0.10**.
  - Add `Cocking = true` and `Slerp = { RightShoulder = true }`.
  - `RightElbow` 5 → **25**: a softer push, distinct from the spike after release.
- **Test:**
  - The hand is ≤ 1 stud from the ball on the touch frame.
  - The first-frame shoulder-yaw jump is ≤ 2°.
  - The elbow stays above the shoulder through the swing.

### Landing (after an attack)

- **Ours.** Root −0.5 / −10, Hips 55, Knees −55, Shoulders 45, with the hands only 0.5 clear from behind. **T-181 queues** the depth (70 / −75), `LandScale` (spike ×1.25) and the QuadInOut recovery.
- **Change:** `Landing.Shoulders` roll → **20**: the balance arms read from behind.
- **Conflict, the human's call:**
  - Biomechanics puts the low ~0.1 s after touchdown; SPIKED sinks gradually for ~0.4 s.
  - Option: a spike-only `SpikeLanding` with 70 % at 0.06, the low at **0.15**, recovered by 0.50.
  - **Unverified:** whether a longer landing fights an instant run (one-shot priority over Run).

### Jump serve

- **The swing.** `ServePunch` and `ServeFollow` are floater-only. A jump serve plays `Spike` or `Feint` on the `JumpToss`, so the spike changes above apply.
- **`JumpTossRelease`.** Shoulders 35 / −40 / −40, both hands together in front of the chest (2 limbs clear from behind). That is correct for a two-hand toss.
- **`JumpTossUp`.** Shoulders 150 with no lift, so the toss doesn't read as "up".
- **Changes:**
  - `JumpTossRelease.Knees` → **−22**: a small antic.
  - `JumpTossUp`:
    - Root Y → **+0.05**;
    - Ankles **−15** (onto the toes);
    - Shoulders → **165 / roll 15**;
    - Waist → **8**.

    The body follows the ball up: a "jump serve" tell for the receivers.
- **GAMEPLAY/sync:** keep the 0.08 release key. `Anim.ServeTossRelease` offsets remote tosses by it.
- **Toss timing:** our toss rises in 0.68 s (computed, no drag), matching the real 0.56–0.68 s.

## 4. Readability for opponents

- **Measured, front plane:** Airborne → cocked moves the hitting hand **1.70 studs** and the off hand **2.80** (≥ 1 stud passes; 1.21 at 65 %).
- **Spike vs feint:** they are identical until release (0.9 stud apart after it). That is a realistic disguise; keep it.
- **GAMEPLAY (the human's):** a tap spike can release before a remote viewer sees the cock, against Dark Souls' 340 ms floor. A minimum cock would change `Spike` timing, so it is not proposed. T-183's remote-cock start is the cosmetic fix.

## 5. Unverified

- Every number is FK-only. Capture the handbook 08 six views plus a labelled 30 fps release → touchdown strip.
- The airtimes ignore the R-015 float ramp, and the toss time ignores drag.
- Confirm the feint bugs in a slow-motion capture (`NetAnimShotSpeed`).
