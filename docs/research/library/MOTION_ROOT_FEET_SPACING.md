# R2: Root and foot placement over time, and spacing

Inputs: `RunCycle.luau`, `FloorGuard.luau`, `PoseStepper.luau`, `BodyAnimator` (footPlant / floorW), `Config.Anim.Run` / `Anim.Style`,
the clip sheet, the `r191-1` and `t168s1-1` captures. Pixel measurements come from scripts in this folder (`headtrack*.py`,
`ours2.py`, `t168b.py`, `sim.py`). The T062 leg is 1.748 + sole 0.252, so the standing hip is 2.0 studs up.

## 1. Principles

- **Run keys** (Williams, [*Survival Kit*](https://en.wikipedia.org/wiki/The_Animator%27s_Survival_Kit);
  [Muybridge](https://en.wikipedia.org/wiki/Eadweard_Muybridge)):
  - A run is contact, down, passing, up, then flight.
  - The hips are lowest at down and highest in flight, tracing a smooth wave at twice the cycle rate.
  - Mapped onto the clip, **the hold is flight** (the front leg reaches toward contact) and **the 1-frame snap is stance + passing**,
    hidden by the smear.
- **Amplitude.** The centre of mass moves about 8–9.5 cm (~5 % of height) at 10–15 km/h, with no real speed effect
  ([2022 study](https://pmc.ncbi.nlm.nih.gov/articles/PMC9687194)).
- **Foot locking in games.** A planted foot has zero world velocity. Ways to keep it there:
  - Stride or play-rate warping (Unreal [Stride Warping](https://dev.epicgames.com/documentation/unreal-engine/pose-warping-in-unreal-engine)),
    capped near ±15–20 %. Past that "it's often better to allow foot sliding"
    ([Lyra](https://www.unrealengine.com/tech-blog/adapting-lyra-animation-to-your-ue5-game)).
  - Paragon warped stride, not rate, by up to 60 %
    ([GDC 2016 summary](https://gamedeveloper.com/programming/most-inspiring-game-animation-tech-talks-of-2016)).
  - Motion matching ([Clavet](https://www.gdcvault.com/play/1022985/Motion-Matching-and-The-Road);
    [Naughty Dog](https://gdcvault.com/play/1027118/Motion-Matching-in-The-Last)).
  - Half-Life: Alyx predicts footsteps, pins a "footbase" the foot's lowest point must touch, and switches clips only with a foot down
    ([Valve](https://history.siggraph.org/wp-content/uploads/2022/06/2021-Talks-Heuvel_The-Right-Foot-in-the-Wrong-Place.pdf)).
- **The limited-animation escape.** A foot on the floor in only **one drawn frame** cannot be seen to slide. Anime is mostly on 3s with
  bursts of 2s, and the style lives in spacing ([Full Frontal](https://fullfrontal.moe/animation-fundamentals-timing-and-spacing/)).
- **Holds.** Ease in, or overshoot then settle, and stagger which parts stop. Keep only a small drift, or the hold reads "floaty"
  ([Animation Mentor](https://animationmentor.com/blog/why-all-animators-need-to-master-the-moving-hold)).
- **Stride versus speed:**
  - Runners lengthen their stride up to ~7 m/s, then raise cadence ([Dorn 2012](https://simtk.org/home/runningspeeds)).
  - Swing time is roughly constant ([Weyand 2000](https://pubmed.ncbi.nlm.nih.gov/11053354/)).
  - Bolt: 2.44 m per step at 4.25 Hz; other finalists 2.2 m at 4.4–4.55 Hz
    ([Krzysztof & Mero 2013](https://pmc.ncbi.nlm.nih.gov/articles/PMC3661886)). That is ≈2.3–2.5 leg lengths per step.
- **Roblox:**
  - R15 `HipHeight` is the RootPart height minus half its size; leg length is not used
    ([docs](https://create.roblox.com/docs/reference/engine/classes/Humanoid.md)).
  - Animate's timewarp is linear in speed (`LocomotionMath`): the run plays 1× at 12.8 studs/s and 1.91× at our 24.4. So its stride is
    constant and its cadence ∝ speed. Whether its authored stride really covers 12.8 studs/s is **unverified**.

## 2. Our build, measured

### Hip height

`RunCycle.pose` puts the lowest sole corner **on the floor every frame** (`drop`, Lift 0). With straight legs, the hip height is
therefore the front leg's cosine.

| | hold start | hold end | over the hold | mid-snap |
|---|---|---|---|---|
| pass 2 hip (model) | 1.836 | 1.204 | **−0.63** | **2.26** |
| pass 3 (T-180 keys) | 1.783 | 1.146 | −0.64 | 2.27 |
| clip head (px) | 72–73 | 79–81 | **≈0.17 stud** (head ≈57 px ≈1.2 studs), late (ease-in) | 74–76: **no pop** |

Captures agree with the model:
- In r191 (pass 2) the head drops 20 px by u = 0.63; the model predicts 17.
- In t168s1 (pass 1) the snap frames f8 / f16 sit **~20 px above hold start and ~30 px above hold end**.

So our bob is **~3× the clip's** (≈11 % vs ≈3 % of height). Because `drop` is applied to the lerped pose, the swinging straight leg
passes vertical mid-snap and **the hips hop about +1 stud**. That shows on any frame landing in the 33 ms window: 1–2 frames per step at
60 fps, ~4 at 144 Hz.

### Foot slide

StepTime 0.267 s at SprintSpeed 24.4 gives 6.51 studs per step. The hold (SnapShare 0.125) lasts 0.234 s and covers 5.70 studs.

- **The pinned front foot slides 6.43 studs per hold, at 27.5 studs/s, faster than the body.** Its ankle moves forward relative to
  the hip, from +0.74 to +1.47. Pass 3: 6.23 studs at 26.7 studs/s.
- FrontAnkle = −(FrontHip + Lean) keeps the sole **flush** the whole hold: a flat board skating.
- In the snap the old front foot moves −2.4 studs in 33 ms (backward, a treadmill), hidden by the smear.
- The poses imply a 3.2-stud planted sweep, which needs **131 ms** of stance; we give it 33 ms.

### Stride and rate

- Ours is 3.26 leg lengths per step at 3.75 steps/s, against elite 2.3–2.5 at 4.2–4.6 Hz.
- That is fine stylized, but only if the feet aren't pinned.
- `rate = speed/Sprint`, so the stride stays a fixed 6.51 at every speed: at 16 studs/s that is 0.41 s per step. Real runners
  shorten their stride first.

### FloorGuard and ankle levelling

- FloorGuard (root space, rest sole) only raises. In the steady run it does nothing (≤ 0.001); it fixes blend-in dips (R-191).
- It also **locks in the pinned design**: any lower hip curve gets pushed back up unless the swinging foot clears the floor.
- `footPlant` skips Run (not in `GROUNDED_HOLDS`), so the levelling comes from the keys alone.
- Pass 3's FrontAnkle −20 / −45 makes the heel the contact point.

### PoseStepper (not wired yet)

- Its 15 Hz clock has its own origin. A tick lands inside the 33 ms snap on ~50 % of steps and **holds the hop for 67 ms**; on the
  other steps the snap is skipped.
- HoldDrift 0.15 creeps linearly, then jumps the other 85 %.
- A sprint step is 0.267 s ≈ **exactly 4 ticks**.
- Shuffle feet are IK-locked per frame, so held poses would slide them about 0.64 stud and pop.

## 3. Hip rhythm per action

- **Run:** highest just after the switch, then an ease-in (ballistic) fall through the hold to the contact low at its end. Rise
  through the snap by interpolation, never above the hold-start height. Amplitude **0.15–0.25 stud**.
- **Jump (§10.4):**
  - Slow ease-in crouch to −0.93c.
  - Fast rise (~0.15 s).
  - The apex hang comes free from physics: half the flight is spent in the top quarter of the height, so add no pose rise there.
  - Landing low (−0.5) ~0.1 s after touchdown, overshoot ≤ 0.05, settled by 0.35 s.
  - Feet IK-planted at the touchdown point.
- **Dive:** the hips drop on an arc into the chest-land (HipHeight × 0.6 + sheet Y), then hold low with no bob through the slide.
  The hands and chest keep their floor points.

## 4. Concrete changes (TUNE; the run flag is still 0)

1. **Hip curve off `drop`:** `Anim.Run.Bob` **0.2** (0.15–0.35), `BobEase` **2**.
   - Through the hold, hip = `reach(Start) + Lift − Bob·u^BobEase`, with `drop` kept as a floor.
   - The front foot lifts right after the snap, ~0.43 stud up at the hold end. It reads as a reach and **pinned slide is zero**.
   - Risk: from the high camera the front foot visibly floats. Bob 0.35 halves the gap; the human chooses.
2. **Snap root = lerp of the key heights**, plus `SwingTuck` **90°**: the swing knee bends × sin(πt) during the transition, so the
   swinging foot clears the floor and FloorGuard stays at 0. This kills the +1 stud hop.
3. **`RateExp` 0.5** (0.3–1.0): rate = (speed/Sprint)^RateExp. At 16 studs/s a step takes 0.33 s; at 9.6, 0.43 s. 1 = today.
4. **Stepper × run (T-169.3):**
   - The run switch counts as a `contact` (snap and re-phase), so every sprint step is 4 drawings and no in-between is held.
   - The IK layers (shuffle, footPlant, landing) run after the stepper.
   - HoldDrift **0.10** with an ease-out drift (1 − (1 − u)²).
   - Optional `SnapOvershoot` 0.1, settling in one tick.
5. Keep pass 3's heel-first FrontAnkle.

## 5. Studio tests

**T1 foot trace.** `RunCycle` 1, sprint 24.4, flat floor, 3 s, client PostSimulation. Record each foot's lowest world corner:
- the frames within 0.05 of the floor;
- their horizontal speed.

Predicted today: ~27 studs/s over ~7 frames per step. Pass after the changes: ≤ 1 contact frame per step, or a contact speed
≤ 2 studs/s.

**T2 head/hip Y.** Run at 30 / 60 / 144 fps and overlay the clip's curve.
- Pass: peak-to-peak 0.15–0.25 stud, and no frame more than 0.02 above the hold-start height.
- Take a strip with the camera at the clip's height (horizon through the hips).

**T3 snap frames.** Frame-step the snap at 60 fps:
- the swinging foot stays above the floor;
- FloorGuard raise = 0.

**T4 rate.** Steps per second at 9.6 / 16 / 24.4, for RateExp 1 vs 0.5.

**T5 stepper.** After T-169.3, check that no tick lands inside a snap, then run T1 on the Shuffle.

**Unverified:**
- the live slide (T1);
- whether the clip's foot is on the floor: its feet are cropped, and its root moves about half what its leg sweep needs, so the front
  foot probably floats late in the hold;
- Animate's authored stride;
- the clip head scale (±30 %).
