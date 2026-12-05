# R2: weight, balance, centre of mass and momentum

**Method.** Measured with a 3D forward-kinematics model of the T062 rig (Winter masses; `com*.py` here). It reproduces T-110's floor offsets (Landing −0.22, Ready +0.07). The idle and ready captures are too distant to judge weight. **Everything is offline. None of it is verified in Studio.**

## 1. Principles

- **Balance means the centre of mass (COM) sits over the support.** A pose stays balanced while its centre of gravity is over the feet, however extreme. Moving it off the support reads as falling, and a walk is a controlled fall forward ([AWN](https://www.awn.com/blog/animation-lesson-center-gravity)).
  - Sprint and dive: the COM goes *ahead* of the support.
  - Ready, platform, set and landing: the COM goes over the balls of the feet.
- **The COM path is the motion, and the COM is not the root.** Rotating a body about the root wobbles. A fall that doesn't accelerate looks floaty ([Oba](https://gamedeveloper.com/design/center-of-mass-tools-and-techniques-for-animating-natural-human-movement)).
- **Weight is effort against gravity.** Compression at impact shows the effort of stopping the fall, and the rise shows the effort of lifting. Weight goes over one foot before the other lifts ([Animation Mentor](https://www.animationmentor.com/?p=39151); Williams, *[Survival Kit](https://en.wikipedia.org/wiki/The_Animator%27s_Survival_Kit)*, "Weight").
- **Drag.** Heavier things lag and stop later; a fast move with no anticipation needs a heavier follow-through ([Jungbluth](https://gamedeveloper.com/design/adding-weight-to-your-game-design-part-5-follow-through-overlap)). Springs give rigid parts overlap ([Willett et al.](https://pixl.cs.princeton.edu/pubs/Willett_2017_SMF/paper.pdf); second-order filters, [t3ssel8r](https://hackaday.com/2022/06/30/a-math-based-personality-for-games)). Rosen builds characters from a few keys plus code ([GDC 2014](https://gdcvault.com/play/1020049/Animation-Bootcamp-An-Indie-Approach)); that it shows acceleration lean is my memory, unchecked.
- **Volleyball.**
  - **Approach.** Slow–quick–quick. The long penultimate step lowers the COM while the arms swing back. The heel-first plant puts the feet *ahead* of the COM, which turns forward speed into lift ([Honish](https://mspace.lib.umanitoba.ca/server/api/core/bitstreams/c622d656-5a11-4e2c-b57e-5e90327df7bb/content); [Wikipedia](https://en.wikipedia.org/wiki/Volleyball_spiking)). Lowering the COM faster, then reversing it faster, gives a higher jump ([ISBS](https://ojs.ub.uni-konstanz.de/cpa/article/view/4783)).
  - **Block.** A swing block jumps higher and gets the hands over the net faster ([Neves 2011](https://jssm.org/jssm-10-452.xml-Fulltext)).
  - **Landing.** A spike landing loads 3.7 × body weight, a block landing 2.8 × ([PMC9188216](https://pmc.ncbi.nlm.nih.gov/articles/PMC9188216/)). Elites touch down with the knees nearly straight (160–167°) while still moving forward at 1.0–1.8 m/s, and peak force comes about 40 ms later ([ISBS](https://ojs.ub.uni-konstanz.de/cpa/article/view/1971/1839)).
- **Anime cheats.**
  - Hold the extreme and snap the transition ([Xrd](https://www.ggxrd.com/Motomura_Junya_GuiltyGearXrd.pdf)).
  - Very wide spacing on the hit frame reads as force ([Full Frontal](https://fullfrontal.moe/animation-fundamentals-timing-and-spacing/)).
  - Hit-stop: we have it (T-162).
- **Root and pelvis.** Height sells load (drop on impact, rise on the push). Tilt sells intent (forward = committed, back = braking). The head stays steadier than the hips.

| floaty tell | fix | ours |
|---|---|---|
| linear or eased-out vertical motion | ease-in falls, compress on contact | run hold sinks linearly; QuadOut everywhere |
| one landing for every fall | scale the absorb by impact speed | fixed; Landing = BlockLanding |
| feet slide when weight shifts | pin the feet, move the pelvis | Root Z offsets slide the feet |
| no lean on start, stop or turn | lean from acceleration, bank into turns | none |
| head bobs with the hips | trunk absorbs, head steadier | run head drops ~0.6 stud a step |
| limbs swing about the root in the air | keep the drawn COM on its ballistic path | spike COM lurches 0.8 stud |
| symmetric idle | contrapposto | symmetric (human spec) |

## 2. Our build, measured

COM % = where the COM falls between the heel edge (0) and the toe edge (100) of the planted feet. T-110's four known failures (Receive float, Set and BackSet toe-up, dive stand-up) are already parked as **T-115**, so they're not repeated here.

| pose | COM % | reads right | reads wrong |
|---|---|---|---|
| Idle | 50 | legs apart | dead centre; no weight on either leg |
| Ready | 77 | on the balls of the feet, head forward | soles float +0.07 |
| BlockReady | 50 | upright | mid-foot; the cue is the balls of the feet |
| Stance (bump) | 54 | low, trunk forward | mid-foot |
| ReceiveContact | 65 | legs drive | Root Z −0.15 slides **both feet** forward; one-shots have no foot pin |
| SetReady | 54 | under the ball | SetFollow / BackSet Z offsets also slide the feet |
| Dip (standing) | **21** | deep, arms back | heel-heavy: reads as sitting back |
| Dip (approach) | 55 | heel plant, pelvis turned | a braking plant wants the feet further ahead (COM 25–35 %) |
| Run (pass 2 or 3) | ahead of the toe | falls forward | hips and head sink **0.63 stud (12 % of height)**, linearly through each hold, then pop up on the snap. The clip says ≲3 % |
| Spike (air) | — | arch, whip | relative to the root, the drawn COM jumps +0.45 forward (cocked → action), then +0.36 more into the tuck, within ~0.17 s |
| Block | — | straight | static arm lift; no swing |
| Dive lunge | 0.57 stud past the toe | committed fall | — (t106 matches) |
| Landing (and BlockLanding) | 47 | knees absorb | feet sink **0.22** below the floor (Root −0.5 drops more than the legs fold); same for a hop and a 28-stud spike; no forward carry |

**What the rig and system can and can't do.**
- **Can:** unclamped Root; per-joint delays (chains); dive lags; `PoseMath.legIK` (shuffle and idle only); FloorGuard (run only); flight blend by vertical speed; hit-stop; stepping.
- **Can't:** no spine past the Waist, no clavicle, no toes, no squash. The feet are FK children of the Root, so a Root offset carries them along. The Humanoid changes velocity almost instantly, so any acceleration response has to be faked. Overlap can only come from lagging real joints.

## 3. Changes (all **unverified**; each needs the capture shown)

1. **Landing depth that keeps the feet on the floor.**
   - Change: `Landing` and `BlockLanding` Hips 55 → **70**, Knees −55 → **−75**, Root Y stays −0.5. In my model the soles land at −0.04 instead of −0.22.
   - Test: side capture at the 0.08 key. Soles within 0.05 of the floor; Balance margin ≥ +0.2.
2. **Landing scaled by impact.**
   - Change: new `Anim.LandScale = { RefVy = 73, Min = 0.4, Max = 1.3 }`, scaling the Landing offset by clamp(|vy| / RefVy). Spike landings get a further ×1.25. The recovery eases QuadInOut, so the body rises out of the crouch with effort.
   - Test: a strip of hop / block / spike landings. Root dip ≈ 0.2 / 0.5 / 0.65 stud.
3. **Pin the feet in grounded one-shots** (Receive, Set, BackSet, Serve).
   - Change: `legIK` locks each sole at the shot's start, so a Root Z offset becomes a real weight shift.
   - Test: a foot trace during a receive. Drift ≤ 0.03 stud while the trunk moves 0.15.
4. **Acceleration lean.**
   - Change: new `Anim.AccelLean = { PerAccel = 0.12 (deg per stud/s²), Max = 12, Bank = 0.08, Freq = 3, Damp = 0.5 }`. A second-order filter on the root's ground acceleration adds Root pitch (forward on a start, back on a stop) and roll into turns. On a stop the knees add −10.
   - Test: side 60 fps strip of a sprint start and a hard stop. ≥ 8° extra lean for about 0.15 s, one overshoot, settled within 0.4 s.
5. **Drag from the same filter.**
   - Change: shoulders pitch −k·a, wrists twice that lag, Neck +k·a so the head stays steady.
   - Test: in the same strip, the hands trail or lead the torso by ≥ 10°.
6. **Run bob, with pass 3.**
   - Change: `Run.End.Lean` −53 → **−46**, so the trunk rises as the hips sink. Head drop goes from ~0.63 to ~0.39 stud; the clip's lean also eases (50 → 47, 40 → 36).
   - Caution: pass 3's ease-out reach makes the hips drop fastest just after the snap, which reads as yanked down. Keep the vertical sink ease-in, or put Root Y on a gravity arc.
   - Test: head-Y trace over 2 cycles. Peak-to-peak ≤ 6 % of height.
7. **Weight onto the balls of the feet.**
   - Change:
     - `Stance` Root pitch −10 → **−14** (COM 66 %, trunk 32°, within §1's ±8);
     - `BlockReady` Root pitch −5 → −8;
     - standing `Dip` Root −10 → **−18**, Waist −15 → −20 (COM ~45 %);
     - `Approach` hips +10, so the plant lands ahead (COM ≤ 35 %).
   - Test: Balance.spec margins plus side captures.
8. **Ballistic COM in the air** (dial, w = 0.5).
   - Change: Root offset −w·(drawn COM − reference COM), so the hips kick back as the arm whips: a real jack-knife.
   - Test: the COM trace through contact is smooth; the hips move back ≥ 0.2 stud.
9. **Swing block.**
   - Change: in `BlockTakeoff`, the arms start back (shoulders −30) during the dip, then swing up to 150.
   - Test: side strip of a block jump; the arms pass behind the trunk before they rise.
10. **Idle contrapposto: ask the human first,** because the T-059 spec is symmetric.
    - Change: Root roll 3°, the free knee −8.

**Order:**
- 1, 3 and 7 are pose fits; fold them into T-115.
- 2, 4 and 5 are one new layer.
- 6 goes with T-180.
- 8, 9 and 10 are optional.
