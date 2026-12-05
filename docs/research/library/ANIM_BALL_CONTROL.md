# R3: Ball control — ready, split step, shuffle, receive, set, float serve

**Method.** Offline FK of the T062 rig (`tests/RigFK`) on a scratch copy of the repo; the repo is untouched. Outputs: world angles, hands relative to the head, sole height, and limb clearance. Clearance is the share of each forearm-plus-hand or shin-plus-foot outside the projected torso-and-head hull, from our camera (pitch −15 / −30), the side (15 studs) and the opponent (30 studs). Scripts: `scratchpad/r3/tools/r3_*.luau`. Every proposal was applied to that copy and run against HitboxBody, Balance, DiveAnim, ServeAnim, PoseMath, AngleSpikes, ArmReach, Idle, HitStop and the Anim specs; the diff is `scratchpad/r3-config.diff`. **Not checked in Studio.** The captures on file (t144, t156, t161, a139) are too distant or too covered by hitboxes to judge a pose; they only confirm the set reads and the platform doesn't.

## 1. Principles

- **Ready.** Feet slightly wider than the shoulders, knees flexed, trunk "slightly bent forward", arms relaxed in front ([Volleyball Canada, Basic Passing](https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Basic_Passing_for_e_module_skill_description.pdf)); §1: trunk ~20–28°, knee ~135–140°.
- **Split step.** Elite tennis returners take off **+9 ms** after the server's impact and land **+152 ms**, ~142 ms in the air ([Mecheri et al.](https://pure.port.ac.uk/ws/files/13666713/Mecheri_et_al._Accepted.pdf)). The hop is timed to the *opponent's* contact and is tiny (g·t²/8 ≈ 2.4 cm); the loaded, wider landing is what reads. Volleyball receivers time their feet from the serve and their arms from the coming contact ([abstract](https://ism.univ-amu.fr/en/doc/hal-01414084/_1)).
- **Forearm pass.** Thumbs together, arms straight. At contact the player "shrugs the shoulders (does not swing arms)" ([UGA](https://open.online.uga.edu/volleyball/chapter/passing)). "The angle of the platform is the most crucial part"; weight goes to the front foot; the shoulders lift "towards the ears" (Volleyball Canada, above). The legs drive: in §1 the knee opens 135 → 147 → 159.
- **Set.** Hands rise to the head, thumbs back toward the forehead; "extend elbows and knees" together; finish balanced ([Human Kinetics](https://us.humankinetics.com/blogs/excerpt/overhead-passing)). Coaching sheets add the window above the forehead and the elbows out (§2).
- **Float serve.** Step with the foot opposite the hitting hand. Toss "3–4 feet above your head". Draw the arm back like a bow and arrow. Hit with a "hard-open hand that stops (like a high five)" and shift the weight from back to front ([UGA serving](https://open.online.uga.edu/volleyball/chapter/serving/)).
- **Calm actions.**
  - "Even a frame of anticipation" makes a move readable; overshoot a pose by a frame, then settle (Cartwright, Skullgirls GDC, [80.lv](https://80.lv/articles/tips-on-making-fluid-and-powerful-animations)).
  - FIFA warps clips to "hit a specific point at a specific time": our contact-sync problem ([GDC Vault](https://gdcvault.com/play/1012342/Animation-Warping-for-Responsiveness-in)).
  - Zero in-betweens reads as a strong hit; 1–4 read as a reaction or command ([Full Frontal](https://fullfrontal.moe/animation-fundamentals-timing-and-spacing/)). Receives and sets are soft, so give them 1–2 drawn frames into contact.
  - Anime receives and sets **hold the contact drawing** for a few frames (sometimes with a flash), then drift slowly through the follow-through (*tame* / *kime*; from memory, unsourced). Ours: hold the extreme, and make the follow-through a *moving* hold, never a dead one.

## 2. Measured, today

| pose | key numbers (world) | own camera (−15) | side / opponent | problem |
|---|---|---|---|---|
| Ready | trunk 20, knee 140, upper arm 27, abduction 10, soles **+0.07** | 4/4 clear; left arm 50 % | 4/4, 4/4 | Arms sit on the torso edge with no air gap; the feet float (known, T-115). |
| Stance | trunk 28, knees 132/138, elbows 159, soles −0.10 | 4/4 (arms 50–56 %) | 4/4, 4/4 | **Hands 2.53 apart** with a 1.875 ball: two arms hanging, no platform. Shoulder roll −10 / yaw +12 points the elbows *out*. |
| StanceCharge | arms −10° | no visible change | hands move ~0.4 stud | The charge barely shows. |
| ReceiveContact | knees 147/150, Root rise 0.20, forearm 38° below horizontal | arms "behind" | 4/4 | The key lands **0.12 s after the ball has already left** (the one-shot starts on the touch, §4). Hands 2.39 apart. |
| SetReady | upper arm 142, abduction 35, elbow 70 included | **4/4, 100 %** (best read) | side 2/4 | **Hands 0.68 below and 0.52 behind the head centre, 3.80 apart:** on the ears, not a window. Shoulders past 150° fold the forearms back over the 1.2-stud head. |
| SetExtend / SetFollow | hands 4.1–4.3 apart | 4/4 | 3/4 | A "Y" rather than a push up through the ball. |
| BackSetExtend | trunk −15, head +40 | 4/4 | 4/4 | The arch is invisible from behind (staging note); T-183 already covers that. |
| ServePunch | right arm 152, elbow straight, punch key at 0.033 | 4/4 | 3/4 | Good: the snap meets the ball (A-044). |
| ServeFollow | right hand crosses to the chest midline by 0.183 | right arm **19 %, behind** | 3/4 | That is a topspin follow-through, not a float "stop"; the arm vanishes behind the body. |
| ServeToss / BackSet | two identical keys (0.3 / 1.2; 0.12 / 0.3) | — | — | Dead holds: they freeze, they don't drift. |
| Recharge | trunk 50, head −60 | 3/4 (2/4 at −30) | 4/4 | **Not ball control:** the stamina hold (V, §10.8). Back and head read; no change. |

The toss is fine: start at root + 1.5, apex + 4 → about 3.4 studs above the head ≈ 3.8 ft at our scale. That matches the coaching cue, so leave it.

## 3. Changes (Config; all visual; all TUNE)

Every row passes HitboxBody, ServeAnim, AngleSpikes, DiveAnim and PoseMath in the scratch copy except where a check is marked ✗.

| key | now → proposed | why | measured after |
|---|---|---|---|
| `Ready.Shoulders.roll` | 10 → **20** | Splay rule (10–25°): the elbows clear the torso (the ready +10 % lives here). | own camera, left arm 50 → **94 %** |
| `Ready` Root and knees | **unchanged** | Root pitch −9 puts the dive's first frame shin 0.053 into the floor (DiveAnim ✗ at −9). | — |
| `Stance.Root` | pitch −14 (T-181, don't duplicate) | Weight onto the balls of the feet. | trunk 32 |
| `Stance.Shoulders` / `Elbows` | (53, −10, 12) / 21 → **(53, −30, −20) / 12** | A closed platform: hands together, thumbs down. | gap 2.53 → **1.14** (hands touching); arm–torso overlap unchanged (0.27–0.30, rig geometry) |
| `Stance` legs | **unchanged** | Hips 72/60 + knees −62/−55 fail Balance (−0.59); 68/56 + −56/−50 pass but lower the hips only 0.02 stud. On this rig, depth comes from Root pitch, not the knees. | — |
| `StanceCharge.Shoulders` | −10 → **−15** | The charge tell: the platform drops ~0.6 stud at full charge. | — |
| `ReceiveContact` | Root (−8; 0, −0.2, −0.15) → **(−10; 0, −0.13, −0.2)**; Shoulders → **(66, −30, −20)**; Neck 15 → 12; hips 40/30; knees −28/−26 | Contact is +35 %: Root rise 0.20 → **0.27**, knees **152/154**, weight forward. Shoulders 66 (not 71) keep the forearms inside the receive slab once the body rises. | HitboxBody ✓; platform 39° below horizontal (§1: 39) |
| `ReceiveEnd.Shoulders` | (100, −10, 12) → **(100, −20, −10)** | The platform opens a little after contact; −30 clips the head (0.08). Root (0, 0.05, −0.3) is T-183's. | gap 1.81 |
| `SetReady` | Shoulders (170, 35, 20) → **(130, 35, −60)**, Elbows 110 → **80**, hips 38/49, knees −60/−66 | **The window:** hands 0.49 above and 0.45 ahead of the head centre, 2.29 apart (a ball and two half-hands). The elbows keep 35° of abduction (rule 6: space under the arms). Deeper knees as anticipation for the extension. | own camera 4/4 (arms 81 %); soles −0.12 → −0.09 |
| `SetExtend.Shoulders` | (180, 20, 20) → **(165, 0, −30)** | Push up through the ball: hands 0.83 above the head (was 0.48), 2.60 apart (was 4.13). | HitboxBody ✓ |
| `SetFollow.Shoulders` | (170, 25, 20) → **(160, 5, −30)** | Same arm plane, so the extension doesn't twist. | — |
| `BackSetExtend.Shoulders` | (165, 17.5, 20) → **(168, 10, −20)** | Avoids an 80° yaw flip from the new SetReady. Waist 15 / Neck 35 are T-183's. | Balance ✗, see §5 |
| `SplitUp` | Root +0.15 → **+0.12**, Knees 15 → **12** | Real hops are tiny. | — |
| `SplitDown` | Knees −10 → **−17**; add **Hips (12, roll 4)** | The landing reads: loaded and wider. | — |
| `ServePunch` | Root Z −0.12 → **−0.16**; `LeftShoulder.roll` 10 → **25** | Weight transfer +33 %; the off arm splays clear. Pelvis and shoulder yaw stay 10 / 15 (ServeAnim encodes them). | own camera 4/4 |
| **new** `ServeStop` | = ServePunch with `RightShoulder.pitch` **150** | The float's "high five that stops": the arm stays up and toward the target. 130 trips AngleSpikes' out-and-back check; 150 passes. | — |

Dead holds (untested): a new `ServeDraw` (ServeTossUp, `RightShoulder.roll` +10, `Waist.yaw` −5) as ServeToss's second key, so the bow tightens while waiting; a new `BackSetFollow` (BackSetExtend, `Shoulders.pitch` 172, `Elbows` 15).

**Shuffle:** no change. RootBob 0.06 (1.2 % of height) keeps the head level; KneeLift 20 lifts the foot ~0.3 stud (~19 px); the feet never close past 0.8 × width, so the step-close reads sideways, which our camera sees 1:1. Optional code: Root roll ±3° toward travel. The cadence (4.8 steps/s at 9.6 studs/s) is **unverified**.

## 4. Timing (frames at 30 fps)

**The structural finding.** `ActionController` fires the Receive, Set and Serve one-shots at the moment of contact, and the predicted ball leaves on that frame. The §10 sheet's t = 0 is the *start of the leg drive*, though, so our ReceiveContact and SetExtend keys land **0.12 s (3.6 frames) after the ball has gone**, and remote players see it later still. A-044 already fixed this for the serve (key 0.033).

| shot | today | proposed | frames (30 fps) |
|---|---|---|---|
| Receive | 0 / **0.12** contact / 0.30 end / 0.50 | 0 / **0.05** contact / **0.10** contact hold / 0.28 end / 0.50 | 1.5 in, 1.5 held, drift to frame 8, back to the hold by 15 |
| Delays / Ends (arms) | 0.03 / 0.12 | 0.01 / 0.05 | legs still lead by 1/3 frame |
| Set | 0 / **0.12** extend / 0.30 follow / 0.55 | 0 / **0.06** / 0.30 / 0.55 | 2 in-betweens (a "command", not a hit), then a moving hold |
| Delays / Ends | 0.02, 0.02, 0.05 / 0.12 | 0.01, 0.01, 0.025 / 0.06 | knees, then elbows, then wrists |
| Serve | 0.033 punch / 0.183 chest / 0.533 | 0.033 punch / **0.12 stop** / **0.25** chest / 0.533 | 1 / 3.6 / 7.5 / 16 |
| SplitStep | 0.12 (0.04 / 0.08) | **0.20** (0.07 up / 0.13 down) | 2 up, 2 down, 2 settle; ≈ Mecheri's 142 ms in the air |

**Transitions:** Ready → Stance over `BlendIn` 0.12 (3.6 frames) with the split step on top; Stance → Receive from `@from`, back to `@hold` at 0.5; SetReady holds while F/R is held; ServeHold → toss (release 0.1, up by 0.3) → hold → Serve. On twos (T-169), a contact re-phases the stepper, so a 0.05 key shows on the next drawing.

**Follow-ups (code, all visual):**
1. Start the receive or set leg drive **before** contact. Use ArmReach's predicted contact (it already runs on Stance and SetReady holds) to begin a Root-and-knees anticipation 0.10 s early, so the sheet's 0–0.12 drive lands *on* the touch. This is FIFA's warp-to-contact idea.
2. Also fire `SplitStep` when the **opponent's** Spike or Serve broadcast arrives while we hold Ready or Stance. Today it fires only on entering Stance, which is our own RMB press: the wrong cue.
3. Tilt the platform toward the pass target: §10.2's far shoulder +6 roll and Waist roll 4, aimed by the receive's aim.

## 5. Flags

- **Gameplay timing:** none of the above changes contact time, hitboxes, toss or set travel; BodyAnimator is cosmetic. Two items would be gameplay and are the human's call:
  - raising the receive slab so the contact could rise more than 0.27 (HitboxBody limits ReceiveContact's Root Y to ≤ −0.13 at shoulders 66);
  - the toss height (no change advised).
- **T-183's BackSetExtend Waist 15 / Neck 35 on its own fails Balance.spec:** BackSet worst goes −0.591 → −0.644, and the spec forbids a known failure getting worse. With my shoulders it reaches −0.682. Fix it with T-181's foot pin or T-115, or update `KNOWN` deliberately.
- **Sheet and harness targets to update (Architect):**
  - §10.2 and §10.3 contact times (0.12 → 0.05 / 0.06 *after the touch*);
  - §2 and §10.3 SetReady upper arm 145 / elbow 70: impossible on T062 with hands at the forehead, so the new pose measures 118 / 100 included;
  - `tools/pose_harness` targets for SetReady and Stance (elbow 159 → 168).
- **Watch in Studio:**
  - SetReady's right upper arm and hand touch the head box by 0.06–0.09;
  - SetReady wrist pitch −30 under shoulder yaw −60 may no longer read as "cocked back";
  - the closed platform clears 2/4 limbs from our camera and the opponent's: the allowed exception (the platform *is* the action), at the cost of today's 50 % edge read from behind.
- Deeper stance legs also make `PoseMath.spec` A-139's strike-reach mutation stop failing (0.029 < 0.15).

## 6. Capture tests (staging §8 views, hitboxes off)

1. **Stance**, front at 8 studs and side: hands touching (gap ≤ 1.2), platform 35–45° below horizontal at contact.
2. **Receive** at 0.25× (`NetAnimShotSpeed`), our camera, 60 fps: contact pose within 2 frames of the touch log; Root up ≥ 0.25 by 0.05.
3. **SetReady**, opponent at 8 and 30 studs: hands above the forehead and in front of the face, the ball fits between them, sky under the elbows.
4. **Set** strip at 30 fps: SetExtend by frame 2, no yaw flip.
5. **Serve**, side and our camera: hand on the ball at frame 1; arm ≥ 140° at 0.12; at the chest by 0.25.
6. **Split step**, side at 60 fps: soles lift ≤ 0.1; landing 0.1 lower and wider; done in 0.2 s.
7. **Ready**, our camera at −15 / −30: a gap between each elbow and the torso.
