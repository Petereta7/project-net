# Receiving a ball to the side: real technique, our build, and the design

Researched for the human, Dec 5 2026, 7:05–7:35 PM PST, through master-prompt. The prompt is in
`side-receive/PROMPT.md`. The human added this while the research ran (verbatim): "always prioritize real technique
the reason these receives look off is because the arms look like its grabbing the ball, the hands and are supposed ot
be together and you are meant to do a deep lean to get under the ball while keeping ur arms like a platform".

## Reports

| Report | Covers |
|---|---|
| [`side-receive/technique.md`](side-receive/technique.md) | Coaching technique for side balls, every claim sourced and graded. The key new source is *The Volleyball Coaches Handbook Vol. 2* (NCAA Division I head coaches in their own words), plus the FIVB manual, Volleyball Canada / Ireland, WEVZA, LA84 and the AVCA 2019 study. |
| [`side-receive/biomechanics.md`](side-receive/biomechanics.md) | Measured numbers, 41 rows: serve-receive movement, lateral-lunge kinematics (badminton / squash proxies), hip abduction, reach. |
| [`side-receive/our_build.md`](side-receive/our_build.md) | Our rig in studs, what the side lunge does today with file:line, the platform's real reach, and every option with its extra reach, cost and risk. Python port in the session scratchpad. |

Grades: **A** federation, peer-reviewed or an elite coach in their own words; **B** established coaching site;
**C** general. `[I]` marks an inference, not a sourced claim. Each report lists its own sources and grades.

## 1. What real players do (sourced)

1. **Legs move, arms don't reach. This is unanimous** (technique.md §0, §6).
   - Errors coaches correct: "swinging the arms or hands chasing the ball" (RYVL skills handbook, C).
   - Dunning: "a slight action with your legs instead of swinging your platform forward" (Handbook Vol. 2, A).
   - LA84: "use the angle of the arms, not arm swing" (p. 133, A).
   - URLs: https://cdn2.sportngin.com/attachments/document/908b-3400192/RYVL_Skills_Handbook__1_.pdf,
     https://www.mdthinducollege.org/ebooks/Athletics_training/Volleyball_Coaching_Manual_(2008)_214p_R20090426.pdf
2. **The platform is one rigid unit.**
   - The hands join, the arms are extended "away from body", and the angle is set before contact.
   - It holds still: "Freeze arms on contact" (Johnson-Lynch), "Hold (2-count)" (Bechard) (Handbook Vol. 2, A).
   - On a dig the hands may be apart during the read, but "the hands come together at point of contact" (Volleyball
     Canada defence card, A; technique.md §4).
   - **This is the human's diagnosis, confirmed.**
3. **Get under it with the legs: bend one leg, extend the other.**
   - On a dig "the body and arms go toward the ball by bending the near leg and extending the far leg", with the feet
     level and not moving (Volleyball Canada / Ireland, A).
   - Dunning: "get a knee outside of the ball before contact" (A).
   - A forced lateral lunge: "one big step with the ball-side foot, knee collapses outward; the far leg stays and
     extends" (technique.md §1).
4. **Tilt, no twist.**
   - The hips face the server (Debbie Brown: "Hips face server (NOT TARGET)"; "Slicing (turning hips to target on
     contact)" is listed as an error).
   - Kordes: "TILT, NO TWIST!"; Johnson-Lynch: "Face ball and angle arms"; "Avoid trying to turn hips or body while
     passing" (Handbook Vol. 2, A).
   - **The shoulder line tilts: the ball-side shoulder goes up and the far shoulder goes down**, so the platform's face
     turns to the target. "Drop the inside shoulder" (Brown) on a sideline ball means the same thing, because the
     inside shoulder is the far one there (technique.md §2, §8.3).
5. **Footwork by distance** (technique.md §1; the WEVZA / Swiss beach manual, FIVB p. 73, Dunning, LA84):

   | Distance | Footwork |
   |---|---|
   | Within the platform's reach | No step; track with the platform and tilt the shoulders |
   | About 1 m | One step with the ball-side foot, the far foot closes, get behind it |
   | 1–2 m | Step-shuffle, feet never crossing, pass outside the body |
   | Beyond about 3 steps | Crossover, then "square off" before contact |
   | No time to move | Lateral lunge |
   | Beyond the lunge | Double push, sprawl, shin dig, side slide, dive, one-arm |

   At contact the feet are never crossed and are stopped (on defence, at the hitter's contact).
6. **Feet at contact** are just wider than the shoulders and roughly level. Serve receive allows only a slight
   stagger, and coaches disagree on which foot leads (technique.md §2.1). High side balls use a **drop step**: the
   ball-side foot goes back, "arms and feet together, avoid swiveling back" (Mattox, A).
7. **Timing.**
   - The platform is out as the ball crosses the net (≈ 0.5 s before contact on a serve).
   - The angle is set on the last step, then held. The feet stop before contact.
   - On hard balls the arms stay together and give a little: "Stopping the motion at the point of contact may result
     in low dig" (Volleyball Canada).
8. **Numbers** (biomechanics.md).
   - **No study measures a volleyball side pass in the frontal plane.** Body-shape numbers are proxies:
     - comfortable lateral lunge width 0.56–0.60 of height (A);
     - lunging knee 60–90° within 0.18–0.22 s (A, badminton);
     - hip abduction 31–33° at foot contact, 44–50° at the deepest badminton lunges (A), against a normal range of
       40–42°.
   - Volleyball itself: receivers move 0.57 ± 0.43 m sideways (≈ 0.31 of height), and 31 % of 3,255 elite receptions
     were outside the body line (B).

## 2. Why ours looks like grabbing (our_build.md §2.4, measured on a port of our code)

- `ArmReach.solvePlatform` aims each hand separately at the target plus its own offset.
- Past about **3 studs** to the side:
  - the far arm jams on three shoulder limits at once (pitch ≈ 150, roll −40, yaw −80);
  - the near arm over-abducts 86–136° to drag the forearm midpoint outward.
- **The arms stop being a platform: one reaches up and out, the other is pinned across the chest.**
- The near arm's solution also flips between two branches (≈ 140° of swing over 12–24 frames).
- Our shoulders are 1.7–1.9× wider than a human's (2.0 studs apart), so the far arm has to cross more chest.
- The platform's real sideways reach from the sweet spot: about 3.0–3.2 studs at waist and low height, about 2.1 at
  high balls. The box's side skin is 5.54 studs out.
- **To check in code:** the zone keys' Waist roll 30 is commented "inside shoulder down", meaning the shoulder on the
  lunge's inside, toward the ball. Real technique puts the **ball-side shoulder up**. If our roll drops the ball-side
  shoulder, it tilts the platform the wrong way and makes the arms reach.

## 3. Conflicts with the human's picks

The human ruled at 7:35 PM: **"always prioritize real technique."** So where real technique differs from an earlier
pick, the build follows technique. Each conflict is listed here so he sees it.

| Earlier pick | Real technique | Design now |
|---|---|---|
| 4:15 PM: chest square to the camera | Hips and chest face the server or ball, never the target. No twist; the shoulders tilt. | Chest square to the root (the root faces the camera with ShiftLock on, which roughly faces the play). **Add the shoulder tilt, ball-side up.** No yaw. (The agents' optional 15–20° bias toward the ball is not taken: "no twist" is the stronger cue.) |
| 4:15 PM: both feet on the same x axis | Level feet for side digs and lateral lunges. Serve receive allows a slight stagger. **High side balls use a drop step (ball-side foot back).** | Level, stagger ≤ 0.15 stud as now, **except a drop step on high side balls.** Flag to the human. |
| 10:40 AM: lean like a lunge; feet may slide | A lunge for "no time to move", a **step-shuffle** for balls 1–2 m out. | A cosmetic step-shuffle for wide balls, the feet stepping (not skating), the root unmoved. |
| 3:15 PM: the real ball never changes | Unaffected | Everything stays on the drawn body. |
| "Hands together" (7:35 PM) vs the one-arm dig | Real players go one-arm only out of range. | Hands always together. Out-of-range balls keep a visible gap plus the ≤ 0.5 cheat. One-arm stays a later option for the human. |

## 4. The design (T-208, lane A)

Rule zero: **the arms are one rigid platform at every frame.** The legs and trunk put the platform under the ball.
If they can't, the platform stops short with its shape intact; it never reaches.

1. **Rigid platform solve.** Replace the per-hand aims with a platform-frame solve.
   - Choose the platform's centre (the forearm point) and its normal (the bisector, as now).
   - Hold the joined-arm shape: wrists together (gap ≤ 0.15 stud `[I]`), elbows ≥ 170°, forearms parallel within 10°.
   - The shoulders aim it, together with the trunk tilt.
   - When the target is out of reach, slide the whole shape along the reachable set, never one arm.
   - Keep one arm branch: no flips.
2. **Shoulder tilt.** Ball-side shoulder up, far shoulder down. The roll angle is set by the platform normal toward the
   target. Verify the sign of today's Waist roll 30 and flip it if it drops the ball-side shoulder. Chest yaw stays 0.
3. **Get under the ball** (side zones).
   - The ball-side knee bends deep and points outside the ball's line; the far leg extends; the hips go low and toward
     the ball.
   - Hip abduction about 30–40°, ≤ 45° on the widest balls (the human range tops out near 40–42; badminton peaks at
     44–50).
   - The trunk stays in front of the hips, weight forward.
4. **Footwork by distance.** `d` is the ball's sideways distance from the sweet spot, in studs `[I]`. The cut-offs
   come from the platform's measured reach (≈ 1.0 with no step) and the lunge's (≈ 3.0).

   | d (studs) | Feet |
   |---|---|
   | ≤ 1.0 | No step: platform tilt and a small hip shift |
   | 1.0–3.0 | One lateral step with the ball-side foot (today's step, square) |
   | > 3.0 | **Step-shuffle**: ball-side foot, far foot closes, ball-side foot again |

   - In the step-shuffle the whole drawn body moves up to **S = 1.5 studs** off the root `[assumption: human can
     raise]`, with the feet planted between steps (no skating) and stopped ≥ 0.1 s before contact.
   - It steps back after the hold, not a slide back.
   - our_build.md §5: shuffle 1.5 lifts T-206's real-contact coverage from 45 % to ≈ 58 % `[I]`.
   - No crossover at contact (infeasible on our rig without breaking "no twist" anyway).
5. **High side balls.** A drop step of the ball-side foot back. Pass beside the body with the ball-side shoulder up;
   arms and feet move together; no swivel.
6. **Timing.**
   - The platform forms from the commit, or tc − 0.6 at the latest; the angle is set by tc − 0.15.
   - It holds through contact: hold ≥ 0.15 s on soft balls, then a short follow-through toward the target.
   - Hard balls keep T-198's recoil, the "give", as an additive on the held shape.
7. **Out of reach.** The platform's shape is kept and the gap shows, with the ≤ 0.5 draw-only cheat. No one-arm
   (the human's "hands together").

**Order.** A is on T-202 part 2c's box-entry contact, which fixes the timing half of the misses (T-206: 45 % → 59 %
within 0.5 at the layer's own contact). T-208 follows it; the rest of part 2c (cheat wiring, recoil re-time, replay)
comes after T-208.

## 5. Gaps

- No measured volleyball frontal-plane data: trunk lateral flexion, shoulder-roll angle, foot stagger.
- Elite slow-motion videos couldn't be read (YouTube unreachable); listed in technique.md §11.
- The Yoshida & Nishi elite-libero dig paper's full text wasn't fetchable (biomechanics.md §9).
- Coaches split on which foot leads in serve receive, and on opening the shoulders on deep balls.
