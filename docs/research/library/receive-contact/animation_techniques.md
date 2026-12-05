# Making the forearm platform meet the ball: animation techniques

**Purpose.** In Project NET, a receive (forearm pass or dig) must look as if the ball meets the forearm platform anywhere
inside a gameplay hitbox that is larger than arm reach. Gameplay must not change. This note collects the techniques
games use so that a limb meets an object at its real position, and how each one combines with authored animation,
recoil layers and networking.

**Conventions.**
- Every claim cites a URL.
- `[I]` marks my own inference or engineering judgement. It is not a sourced fact.
- One frame is 16.7 ms at 60 Hz. 1 stud = 28 cm ([Roblox units](https://create.roblox.com/docs/physics/units)).

**What I checked in the repo.** I compared the findings with the repo as it stands:
- `src/shared/ArmReach.luau`: Luau Levenberg-Marquardt arm IK in PreSimulation, with `Anim.Reach.Lead = 0.1`,
  `Release = 0.15`, `Soft = 0.995` and `Lean = 10`.
- Receive hitbox in `Config.Receive.BoxSize`: 9.2 × 1.6 × 6 studs, tilted 30°. The Zone multiplier (×1.15) widens it
  further, so the platform must cover roughly ±5.3 studs to the side.
- On the T062 rig, a straight arm is about 1.6 studs (`Config.Anim.Reach` comment).

The conclusion in §4 and §10 follows from these numbers: arm IK alone cannot cover this hitbox.

---

## 1. IK approaches

### 1.1 Two-bone analytic IK (law of cosines)

**How it works.** The solver first extends or contracts the chain so the root-to-tip distance equals the root-to-target
distance, using the law of cosines. It then swings the root joint onto the target. Holden clamps the target distance to
`[eps, lab + lcb - eps]` so the limb never reaches full extension
([Holden, Simple Two Joint IK](https://theorangeduck.com/page/simple-two-joint)).

**Failure mode.** The basic method "can occasionally produce small popping artifacts when the leg is already almost fully
extended" because the bend axis (a cross product) becomes unstable when the two vectors are nearly parallel. Holden's
fix is a stable hint vector `d`, which plays the role of a pole
([same](https://theorangeduck.com/page/simple-two-joint)).

**Engine equivalents.**
- Unity Two Bone IK exposes Target Position, Target Rotation and Hint weights
  ([Unity Two Bone IK](https://docs.unity3d.com/Packages/com.unity.animation.rigging@1.1/manual/constraints/TwoBoneIKConstraint.html)).
- Unreal Two Bone IK has a Joint Target (pole) and optional stretch. Stretching starts at a Start Stretch Ratio (e.g.
  0.9 of limb length) and is capped by Max Stretch Scale (e.g. 1.5)
  ([UE Two Bone IK](https://dev.epicgames.com/documentation/en-us/unreal-engine/animation-blueprint-two-bone-ik-in-unreal-engine)).

**Cost.** Constant time, no iteration. This is the standard choice for arms and legs. `[I]`

### 1.2 FABRIK

FABRIK finds each joint by "locating a point on a line" in forward and backward passes. It claims fewer iterations, low
cost and "visually realistic poses … without oscillations or discontinuities". It also supports constraints and
multiple end effectors ([Aristidou, FABRIK](https://www.andreasaristidou.com/FABRIK)).

Unity's ChainIK constraint "implements the FABRIK solver". It has Max Iterations, a Tolerance and Chain and Tip
rotation weights
([Unity ChainIK](https://docs.unity3d.com/Packages/com.unity.animation.rigging@1.1/manual/constraints/ChainIKConstraint.html)).

**When to use it.** Long chains such as spine, tails or tentacles. For a 2-bone arm it gives no advantage over the
analytic solver. `[I]`

### 1.3 CCD (cyclic coordinate descent)

**How it works.** CCD rotates one joint at a time, from the tip back to the root, toward the target. It is "both easy to
implement and efficient to process", and iterations can be spread across frames
([Juckett, CCD in 2D](https://ryanjuckett.com/cyclic-coordinate-descent-in-2d)).

**Drawbacks.**
- Local minima.
- It is "myopic": each step considers one joint and ignores the rest of the chain.
- Adding joint limits "can lead to a whole new set of local minima"
  ([same](https://ryanjuckett.com/cyclic-coordinate-descent-in-2d)).

**Verdict.** Poor fit for a human arm that must look natural.
- CCD tends to over-bend the distal joints. `[I]`
- A Roblox community CCD module exists
  ([devforum CCDIKController](https://devforum.roblox.com/t/ccdikcontroller-alternate-inverse-kinematics-method-for-motor6d-rigs/968275/82)).

### 1.4 Jacobian methods (transpose, pseudoinverse, damped least squares, Levenberg-Marquardt)

Buss's survey is the reference
([Buss, iksurvey.pdf](https://mathweb.ucsd.edu/%7esbuss/ResearchWeb/ikmethods/iksurvey.pdf)):
- **Jacobian transpose** is "fast, but of poor quality".
- **Pseudoinverse** "will lead to very large changes in joint angles" near singularities.
- **Damped least squares** (Levenberg-Marquardt is the same idea) bounds the step with σ/(σ²+λ²).
  - If λ "is chosen too large, then the convergence rate is too slow".
  - Clamping the error vector, and the per-step joint change, "can reduce oscillation when target positions are out of
    reach".

**What this means for us.** This is the family `ArmReach.luau` already uses (LM over shoulder pitch/roll/yaw and elbow,
inside joint limits). It is the most general option: limits, several goals and a soft priority on the authored pose. It
is also the most expensive per frame. `[I]`

**Per-step cap in practice.** Feng, Xu and Shapiro blend example reaches and then refine with pseudoinverse IK. They
"limit the magnitude of ∆Θ̃ to be less than 5° during each update step" and move the IK target gradually so the hand
arrives exactly at contact time
([Feng/Xu/Shapiro, ICT](https://ict.usc.edu/pubs/An%20Example-Based%20Motion%20Synthesis%20Technique%20for%20Locomotion%20and%20Object%20Manipulation.pdf)).

### 1.5 Full-body IK (FBIK)

**Unreal Control Rig FBIK** ([UE FBIK](https://dev.epicgames.com/documentation/en-us/unreal-engine/control-rig-full-body-ik-in-unreal-engine)):
- Built on a "Position Based IK" framework.
- Per-effector Position, Rotation, Strength and Pull Chain alphas.
- Per-bone stiffness and rotation limits.
- Root behaviour: Pre Pull, Pin to Input or Free.
- An iteration count, and "Start Solve from Input Pose".

**Unreal IK Rig solvers** ([UE IK Rig solvers](https://dev.epicgames.com/documentation/unreal-engine/ik-rig-solvers-in-unreal-engine)):
- **Body Mover** translates and rotates the root toward the goals and runs first.
- **Limb IK** is a "cheaper-performance single-chain" solver with a Reach Step Alpha that "limits displacement".
- **Pole Solver** runs last.
- **FBIK** supports limits, stiffness and preferred angles.

**Autodesk HumanIK.** Used for climbing in Assassin's Creed II
([Digital Production](https://digitalproduction.com/2009/12/21/autodesk-humanik-middleware-laesst-figuren-in-assassins-creed-ii-neue-hoehen-erklimmen.md)).
It has per-effector Reach T/R and Pull: "how much pull each effector has on other parts of the body", with "the hips
hav[ing] priority"
([MotionBuilder Reach/Pull](https://download.autodesk.com/global/docs/motionbuilder2012/en_us/files/Character_Controls_Reach_and_Pull_area.htm)).
The SDK solves in a fixed order: floor contact approximation, then body pull, arms/legs, fingers, head, floor contact
and hips translation
([HumanIK SDK](https://help.autodesk.com/cloudhelp/2016/ENU/HumanIK-SDK-Help/api/group___i_k.html)).

**Final IK (Unity) and Havok.**
- Final IK's FullBodyBipedIK uses the same reach/pull/body-effector model. I could not reach its documentation; only the
  vendor forum thread was available
  ([Unity forum](https://discussions.unity.com/t/final-ik-full-body-ik-aim-look-at-fabrik-ccd-ik-1-0-released/525769?page=171)).
- I found no public first-party documentation of Havok Behavior hand IK. `[I: treat as unverified]`

### 1.6 Pole vectors and joint limits

**Pole vectors.** All engines expose one:
- Roblox `IKControl.Pole`: "When it is nil, the solver will try to make elbows and knees bend appropriately … if you
  don't specify a pole, the chain might not bend as you expect"
  ([IKControl](https://create.roblox.com/docs/reference/engine/classes/IKControl.md)).
- Unity Hint ([Two Bone IK](https://docs.unity3d.com/Packages/com.unity.animation.rigging@1.1/manual/constraints/TwoBoneIKConstraint.html)).
- Unreal Joint Target ([UE Two Bone IK](https://dev.epicgames.com/documentation/en-us/unreal-engine/animation-blueprint-two-bone-ik-in-unreal-engine)).

**Joint limits.**
- Roblox lets IKControl respect BallSocket, Hinge and (later) Universal constraints placed on the joint. "Improved
  performance" was listed when the feature left beta
  ([IKControl Joint Constraint](https://devforum.roblox.com/t/ikcontrol-joint-constraint-beta/2227050)).
- The guide example limits the wrist BallSocket to UpperAngle 80°
  ([Roblox IK guide](https://create.roblox.com/docs/animation/inverse-kinematics.md)).
- Under the Avatar Joint Upgrade, R15 avatars get BallSocketConstraints that IKControl honours "by design". To restore
  the old behaviour, a script must disable them
  ([devforum AJU+IK](https://devforum.roblox.com/t/aju-creates-constraints-and-jointrotation-attachments-that-dont-pair-with-ikconstraint-like-they-do-in-motor6d-even-with-iskinematic/4509699)).

### 1.7 Weight blending in and out, and avoiding pops

**Weight semantics.**
- **Roblox.** `Weight` is a 0..1 blend between the animation and the IK result. "Setting the weight to 0 doesn't disable
  the IK Control"; use `Enabled`. `SmoothTime` (default **0.05 s**) is a critically damped spring on the target
  ([IKControl](https://create.roblox.com/docs/reference/engine/classes/IKControl.md)).
  - A developer traced visible arm lag to this non-zero default and fixed it with SmoothTime 0
    ([devforum](https://devforum.roblox.com/t/faster-ik-response-time/3057009)).
- **Unity.** Rig and constraint weights blend linearly
  ([Unity Rigging workflow](https://docs.unity3d.com/Packages/com.unity.animation.rigging@1.1/manual/RiggingWorkflow.html)).
- **Unreal.** Skeletal controls take a 0..1 alpha in component space
  ([UE skeletal controls](https://dev.epicgames.com/documentation/unreal-engine/animation-blueprint-skeletal-controls-in-unreal-engine?lang=en-US)).

**Springs instead of lerps.** Holden's half-life critically damped spring is exact and frame-rate independent. It keeps
velocity continuity, which plain dampers lack. Two variants handle moving goals:
- A **timed spring** reaches a goal "at approximately the correct time".
- A **velocity spring** chases at a capped speed.

([Holden, Spring-It-On](https://theorangeduck.com/page/spring-roll-call))

**Blend lengths.**
- Holden treats about 0.2 s as a "normal blend time"
  ([Dead Blending](https://theorangeduck.com/page/dead-blending)).
- God of War's reactive transition into the defence stance is "a three- to five-frame full-body blend"
  ([Game Developer](https://gamedeveloper.com/production/creating-fluid-combat-animations-for-the-new-i-god-of-war-i-)).
- Roblox's `AnimationTrack:Play`/`AdjustWeight` default fade is about 0.1 s
  ([AnimationTrack](https://create.roblox.com/docs/reference/engine/classes/AnimationTrack.md)).

**Inertialization.** Gears of War 4 replaced cross-fades with an offset that decays on a quintic curve. This avoids
evaluating the source pose (about 60% cheaper: 12 µs vs 30 µs), and controlling the initial acceleration makes the
transition "overshoot-free"
([Bollo, SIGGRAPH 2017 talk](https://history.siggraph.org/wp-content/uploads/2022/09/2017-Talks-Bollo_High-Performance-Animation-in-Gears-of-War-4.pdf);
[GDC 2018](https://gdcvault.com/play/1025165/Inertialization-High-Performance-Animation-Transitions)).
Use it whenever the predicted contact jumps and the pose must switch.

**Velocity limits.**
- Buss recommends clamping the joint change per step
  ([Buss](https://mathweb.ucsd.edu/%7esbuss/ResearchWeb/ikmethods/iksurvey.pdf)).
- Feng et al. cap it at 5° per step
  ([ICT](https://ict.usc.edu/pubs/An%20Example-Based%20Motion%20Synthesis%20Technique%20for%20Locomotion%20and%20Object%20Manipulation.pdf)).
- Unreal Limb IK has Reach Step Alpha
  ([UE IK Rig solvers](https://dev.epicgames.com/documentation/unreal-engine/ik-rig-solvers-in-unreal-engine)).

**Pops near full extension ("soft IK").**
- Unreal Control Rig has a soft-IK tutorial, adapted from Andy Nicholas, that "reduce[s] the snap or pop"
  ([UE forum](https://forums.unrealengine.com/t/tutorial-control-rig-5-3-soft-ik/1738801)).
- A Maya tool adapted from the same idea "helps eliminate 'snapping' IK joint chains"
  ([Lester Banks](https://lesterbanks.com/2013/12/maya-soft-ik-tool-helps-stop-snapping-ik-joint-chains-when-animating/)).
- Houdini users recommend applying the dampening only as the goal nears full extension
  ([SideFX forum](https://www.sidefx.com/forum/topic/42151/)).
- The usual form is `[I]`: with `L` = chain length, `s` = soft distance and `da = L − s`, any target distance `d > da` is
  remapped to `da + s·(1 − exp(−(d − da)/s))`.

---

## 2. Contact prediction and look-ahead

### 2.1 Predicting the contact point and time

The ball is ballistic between touches, so its future path can be integrated cheaply.
- Hodgman: "The ball follows a predictable path, so you can estimate where it will be as it passes next to the
  character". He predicts at swing start and matches the racket arc to that place and time
  ([gamedev.net](https://gamedev.net/forums/topic/701222-tech-challenge-how-to-avoid-ball-mishits-unity/5401265/)).
- RLBot-style Rocket League predictors integrate the ball about 600 steps (about 10 s) ahead and land within about 10 uu
  of the recorded x
  ([smish.dev](https://www.smish.dev/rocket_league/ball_simulation_1/)).

**What to predict.** Predict the **time of closest approach** of the ball to the *platform sweet spot* (not the hitbox
edge), using the same BallSim the drawn ball uses. Re-solve every frame. `[I]`

### 2.2 When to start the reach

**Human data.**
- In elite serve reception (347 events), **foot** movement onset tracked *time since the serve*, while **arm** movement
  onset tracked *time remaining to contact*. The authors conclude that body and arms are run by different control
  processes ([ISM / HAL abstract](https://ism.univ-amu.fr/en/doc/hal-01414084/_1)).
- In virtual catching, the sensorimotor delay before hand-closure onset was **193–217 ms**
  ([López-Moliner & Keil 2012](https://pmc.ncbi.nlm.nih.gov/articles/PMC3338450)).

**Games.**
- Assassin's Creed replaced reactive foot IK with a **predictive** biomechanical system, because reactive IK "can
  respond sluggishly"
  ([GDC 2016](https://gdcvault.com/play/1023009/Fitting-the-World-A-Biomechanical)).
- FIFA's warping extends to "any animation that must reach a specific point at a specific time"
  ([GDC 2010](https://gdcvault.com/play/1012342/contactUs)).

**What this means for us** `[I]`:
- Drive the **body and zone pose** from the moment the receive is committed, or when the ball is about 0.6 s out.
- Drive the **arm/platform IK** on a fixed lead before contact. About 0.25–0.35 s is enough for a visible, unhurried arm
  set-up that lands with weight 1 before contact.
- The repo's 0.1 s lead is right for a *residual* IK nudge, but too short if the arms must carry the whole reach.

### 2.3 Handling a prediction that changes

- **Small drift** (a few tenths of a stud): absorb it in the IK target spring. Holden's timed spring is designed for "a
  goal at approximately the correct time" ([Spring-It-On](https://theorangeduck.com/page/spring-roll-call)).
- **Large jumps** (a deflection, a net touch, or a server correction of the drawn ball): re-select the zone pose and
  hide the switch with inertialization
  ([Bollo](https://history.siggraph.org/wp-content/uploads/2022/09/2017-Talks-Bollo_High-Performance-Animation-in-Gears-of-War-4.pdf)).
  Dragging the IK through a large distance looks wrong. `[I]`
- **Prediction no longer valid** (ball leaves the reachable set): fade the weight out. Do not freeze it.
  - IKControl's own guidance: use `Weight` to blend and `Enabled` to switch off
    ([IKControl](https://create.roblox.com/docs/reference/engine/classes/IKControl.md)).
  - Hodgman's fallback: if the visual swing misses, skip the fake response
    ([gamedev.net](https://gamedev.net/forums/topic/701222-tech-challenge-how-to-avoid-ball-mishits-unity/5401265/)).
  - In our game gameplay decides, so the visual must fake contact instead (§5). `[I]`

---

## 3. Motion warping and contact warping (adjusting authored motion to hit a target)

### 3.1 Motion warping (root)

**Unreal.** Motion Warping "dynamically adjust[s] a character's root motion to align to targets". It works through warp
windows (Anim Notify States) named after warp targets that gameplay sets with Add/Update Warp Target.
- **Skew Warp** reaches the target location and rotation at the end of the window.
- The warp point can be Static or a Bone.
- It requires root motion.
- The mantle example advises covering "the area when the character places their hand on the obstacle".

([UE Motion Warping](https://dev.epicgames.com/documentation/en-us/unreal-engine/motion-warping-in-unreal-engine))

**Other games.**
- Gears of War 4 warped trajectories to authored warp points
  ([Bollo](https://history.siggraph.org/wp-content/uploads/2022/09/2017-Talks-Bollo_High-Performance-Animation-in-Gears-of-War-4.pdf)).
- FIFA (GDC 2010) warped turn animations in real time for responsiveness
  ([GDC Vault](https://gdcvault.com/play/1012342/contactUs)).
- For Honor's motion matching warps trajectories gently instead of time-scaling ("rarely looks good"). It slides the
  character to close small errors and avoids locking feet that are far from their animated position
  ([Game Developer, nucl.ai recap](https://gamedeveloper.com/programming/most-inspiring-game-animation-tech-talks-of-2016)).

**Roblox fit.** There is no root motion. The equivalent is a **visual offset of the drawn body**: the Root joint's
Transform, or LowerTorso relative to HumanoidRootPart. The physics root stays where gameplay put it. `[I]`

### 3.2 Pose warping (stride, orientation, slope)

These Unreal nodes procedurally bend authored locomotion
([UE Pose Warping](https://dev.epicgames.com/documentation/en-us/unreal-engine/pose-warping-in-unreal-engine)):
- **Orientation Warping** turns the legs and counter-twists the spine. One forward jog covers 180°.
- **Stride Warping** scales foot spacing. Its pelvis adjustment has a Max Distance cap.
- **Slope Warping** places the feet on the floor normal.

Paragon used stride warping up to 60% (plus 15% from playback rate), dropped the hips when the feet could not reach,
and smoothed with springs
([Game Developer](https://gamedeveloper.com/programming/most-inspiring-game-animation-tech-talks-of-2016)).

### 3.3 Blend spaces by target zone, and pose libraries

**Hodgman's recipe for tennis.**
1. Four swing animations, one per corner of a target square, plus a centre swing, blended by weight.
2. Optional single-frame pose animations for racket angle.
3. Blending restricted to arm, spine or legs.
4. IK "just to do any final tweaking … NOT as the main technique".

The asker built five diamond-shaped swings, handled footwork separately, and offset the player's X to line up the sweet
spot ([gamedev.net](https://gamedev.net/forums/topic/701222-tech-challenge-how-to-avoid-ball-mishits-unity/5401265/)).

**Aim offsets.** An Aim Offset is "a type of Blend Space in which the animation samples are additive", driven by yaw ×
pitch with Mesh Space additive. The docs example uses 15 samples
([UE Aim Offset](https://dev.epicgames.com/documentation/unreal-engine/aim-offset-in-unreal-engine)).
This is the same idea as a height × side receive grid. `[I]`

**Example-based reaching.** 32 reaches (16 per arm, 4 elevations), with inverse-distance weights over a k-D tree.
Jacobian IK then fixes the residual
([ICT](https://ict.usc.edu/pubs/An%20Example-Based%20Motion%20Synthesis%20Technique%20for%20Locomotion%20and%20Object%20Manipulation.pdf)).

**TopSpin 2K25.** Nine animations per forehand/backhand style, chosen by ball height and the player's direction and
speed. Animators make sure "the racket hits the ball at the expected height"
([Xbox Wire](https://news.xbox.com/en-us/2024/04/03/signature-gameplay-animations-for-topspin-2k25/)).

**Nintendo Switch Sports.** "a separate motion is needed for each angle that characters hit back", with walk and run
variants. Over 650 motions, against about 30 in Wii Sports, whose armless Miis' "hand would fly out and hit back" when
the ball was far
([Nintendo Ask the Developer](https://www.nintendo.com/sg/interview/as8s/03.html)).

**Assassin's Creed III.** Parametric blends across samples, for example jumps by height and distance (330 jump
animations). IK "still handled detailed hand and foot placement for climbing", and a procedural layer added whole-body
reactions ([Wolfire GDC13 recap](https://wolfire-blog.appspot.com/2013/04/GDC13-Summary-Animation-Bootcamp-Part-4-6)).

**Ubisoft IK Rig** (GDC 2016). Runtime modification of base animations to react "to obstacles, props, and character
states" ([GDC Vault](https://gdcvault.com/play/1022984/IK-Rig-Procedural-Pose)).

### 3.4 Motion matching and contact alignment

**Motion matching.** It searches every frame with a cost over pose, velocity and future trajectory. Matching "only a few
bones, mainly the feet and weapon" is a key trick
([Clavet via Game Developer](https://gamedeveloper.com/programming/most-inspiring-game-animation-tech-talks-of-2016);
[GDC 2016](https://www.gdcvault.com/play/1022985/Motion-Matching-and-The-Road)).

**The Last of Us Part II.** It shipped motion matching, and Naughty Dog's talk covers the difficulties
([GDC 2021](https://gdcvault.com/play/1027118/Motion-Matching-in-The-Last)). I found no public detail on how it aligns
hand contacts.

**Unreal motion matching.** Uses trajectory and pose-history channels
([UE Motion Matching](https://dev.epicgames.com/documentation/en-us/unreal-engine/motion-matching-in-unreal-engine)).

**Fit for us.** Motion matching needs a large mocap database. For a handful of receive clips, a zone blend plus IK
residual is the realistic option. `[I]`

### 3.5 Sports games: what is publicly documented

**EA FC / FIFA goalkeepers.**
- FIFA 15: "over 50 new save animations" and new "deflections and tip animations"
  ([EA](https://www.ea.com/news/fifa-15-next-gen-goalkeeper)).
- FIFA 23: new reflex and knee saves from match capture. **Advanced Impact Physics** pushes keepers' "arms, hands, and
  fingers after deflections and saves". It is **visual only** and "will not affect the outcome of the save". Block
  ranges are about 1.8 m (manual), 1.4 m (auto) and 1 m (AI)
  ([EA FIFA 23 Pitch Notes](https://www.ea.com/news/pitch-notes-fifa-23-gameplay-deep-dive)).
- FC 24: HyperMotionV has 11,000+ animations, and an ML model generates motion "in real time"
  ([EA FC 24 deep dive](https://ea.com/games/ea-sports-fc/news/fc-24-gameplay-deepdive)).
- FC 26 keepers use reinforcement learning for positioning (+10% saves)
  ([EA](https://www.ea.com/ar/news/fc-26-goalkeepers)).

**NBA 2K21.** "we're using IK more heavily now to get the hand to track the ball (as well as to minimize clipping)" on
blocks. Procedural foot steps replaced sliding
([PlayStation Blog](https://blog.playstation.com/?p=342188)).

**NBA Live 14 (BounceTek).** The ball is fully physics-driven and separate from animation. "Contact cages" around the
ball path decide when a hand may touch it, and a separate "player warp track" steers the body
([EA](https://www.ea.com/news/nba-live-14-bouncetek-technology)).

**MLB The Show.**
- Thousands of fielding animations, selected among hundreds in milliseconds, plus a foot-planting engine for seamless
  branching ([DreamCode blog, secondary](https://medium.com/dreamsportsjournal/mlb-the-show-animation-tech-2d049968f3bd);
  [Push Square](https://pushsquare.com/news/2021/03/mlb_the_show_21_debuts_ps5_gameplay_in_fielding_spotlight)).
- No public statement on glove IK.

**Madden.** Public notes cover catch *types* and mid-air collisions only, not hand IK
([EA](https://www.ea.com/news/gameplay-deep-dive)).

**Mario Tennis / Top Spin.** Only TopSpin's zone selection (above) is public. I found nothing on Mario Tennis contact
tech.

**Rocket League.** No limb animation, only rigid-body car-ball contact. It is relevant for prediction and netcode (§8)
([GDC 2018](https://www.gdcvault.com/play/1024972/)).

**Knockout City.** Netcode for catches (§8)
([Velan](https://medium.com/velan-studios/catch-this-the-magic-behind-knockout-citys-satisfying-gameplay-9b3965717f7d)).

**Spider-Man.** The public GDC session descriptions do not cover contact IK
([GDC 2024](https://gdcvault.com/play/1034543/Animation-Summit-Thwips-and-Hugs)).

---

## 4. Moving the body, not just the arms

### 4.1 Root and hip offset with pinned feet

- **Unreal Body Mover** "will translate and rotate the root Bone based on the location of other connected IK Goals". It
  should run before Limb IK or FBIK. Rotation Alpha 0 stops the lean
  ([UE IK Rig solvers](https://dev.epicgames.com/documentation/unreal-engine/ik-rig-solvers-in-unreal-engine)).
- **FBIK Root Behavior Pre Pull** moves the root by the average stretch of the effectors
  ([UE FBIK](https://dev.epicgames.com/documentation/en-us/unreal-engine/control-rig-full-body-ik-in-unreal-engine)).
- **Paragon** drops the hips when the feet cannot reach, smoothed by springs
  ([Game Developer](https://gamedeveloper.com/programming/most-inspiring-game-animation-tech-talks-of-2016)).
- **Stride Warping pelvis adjustment** has a Max Distance
  ([UE Pose Warping](https://dev.epicgames.com/documentation/en-us/unreal-engine/pose-warping-in-unreal-engine)).
- **HumanIK pull.** Hips have priority over chest, and pull propagates down the chain
  ([MotionBuilder](https://download.autodesk.com/global/docs/motionbuilder2012/en_us/files/Character_Controls_Reach_and_Pull_area.htm)).
- **Foot pinning.** Le Callennec & Boulic hold the footplants as high-priority constraints while the wrist reaches at
  middle priority ([EPFL, SCA 2004](https://infoscience.epfl.ch/record/100050/files/LeCallennec_Boulic_EG_04.pdf)).

### 4.2 Centre of mass and balance

Le Callennec & Boulic control the CoM by inverse kinetics. They found that "simply constraining the CoM position to its
original trajectory often provides good results". This does not guarantee dynamic balance
([EPFL](https://infoscience.epfl.ch/record/100050/files/LeCallennec_Boulic_EG_04.pdf)).

**Cheap game version** `[I]`: keep the pelvis offset inside the support polygon of the pinned feet, plus a margin. When
the required offset exceeds that, the right fix is a **lunge or step pose** (a zone pose), not a bigger hip shift.

### 4.3 Reach budget (allocating the error across the chain)

There is no single published formula. The pattern in the sources is consistent:
1. Authored pose or zone selection does the gross work (Hodgman; TopSpin; Switch Sports; AC III).
2. Then the body (Body Mover / hips; Paragon).
3. Then IK for the residual: Hodgman's "final tweaking"
   ([gamedev.net](https://gamedev.net/forums/topic/701222-tech-challenge-how-to-avoid-ball-mishits-unity/5401265/)).

**Forearm pass specifics** `[I]`:
- The platform is two **straight** arms. The elbow cannot extend further, so distance error cannot go into the arms. It
  must go to the body: root slide, knees and hips, spine lean.
- The shoulders mainly **aim** the platform (they rotate a rigid rod).
- In practice, treat the arms as a LookAt/rotation constraint plus a small elbow tolerance, not as a two-bone reach.
  This is exactly why `ArmReach`'s 0.995 straight-arm cap leaves the elbow near lock.

**Numbers for our hitbox** `[I]`, using Config: a box 9.2 wide × 6 long tilted 30°, ×1.15 zone.

| Axis | Hitbox half-extent | Zone pose | Root / hips (feet pinned) | Spine / waist lean | Shoulders / arms | Ball cheat (§5) | Total |
|---|---|---|---|---|---|---|---|
| Sideways | ≈ 5.3 | 2.5 (lunge L/R) | 1.0 | 0.6 (≈15°) | 0.3 | 0.5 | ≈ 4.9 → the last ≈ 0.4 needs a foot slide or more cheat |
| Up / down | ≈ 1.7 (tilt) + 0.9 (thickness) | 1.0 (low / high variants) | 0.8 (knee and hip drop) | 0.3 | 0.5 (platform pitch) | 0.3 | ≈ 2.9 |
| Fore / aft | ≈ 3.0 | 1.0 (step-in / sit-back) | 0.8 | 0.4 | 0.5 | 0.3 | ≈ 3.0 |

---

## 5. Cheating the ball

### 5.1 What games do

**Separate the visual from gameplay.**
- Smash keeps hurtboxes static while the character visibly vibrates during hit-stop
  ([Sakurai via Source Gaming](https://sourcegaming.info/2015/11/11/thoughts-on-hitstop-sakurais-famitsu-column-vol-490-1/)).
- FIFA 23 drives keepers' hands with visual-only impact physics
  ([EA](https://www.ea.com/news/pitch-notes-fifa-23-gameplay-deep-dive)).
- NBA Live decides contact by cages around the ball path, not by the hand mesh
  ([EA](https://www.ea.com/news/nba-live-14-bouncetek-technology)).
- Hodgman's "fake hits": gameplay decides, then a temporary plane or a velocity override sends the ball back
  ([gamedev.net](https://gamedev.net/forums/topic/701222-tech-challenge-how-to-avoid-ball-mishits-unity/5401265/)).

**Visual error offsets that decay.**
- Glenn Fiedler renders "simulation position + error offset" and shrinks it every frame: a factor of 0.95 for errors of
  about 25 cm or less, 0.85 for about 1 m or more, blended in between. On arrival of an update the object "appears to
  have not moved at all"
  ([Gaffer on Games, State Synchronization](https://gafferongames.com/post/state_synchronization/)).
- At 60 Hz, 0.85 per frame is a half-life of about 4.3 frames (72 ms) and 0.95 is about 13.5 frames (225 ms). `[I]`

**Limb flies to the ball.** Wii Sports' armless Miis showed a hand flying out to the ball
([Nintendo](https://www.nintendo.com/sg/interview/as8s/03.html)). This is the extreme version of "cheat the limb".

**Roblox volleyball practice.**
- Reacting immediately on the actor's screen ("on his screen a ball he sees, he alters the ball immediately") and
  bigger hitboxes "mostly fixed" a visible block delay
  ([devforum](https://devforum.roblox.com/t/visible-delay-in-volleyball-system/3273644)).
- The repo already blends the drawn ball onto the server path over `ReconcileTime = 0.1` s and removes sideways error
  over `SideCatchupFrames = 2` (`Config.Ball`).

### 5.2 How much is tolerable (perception data)

**Delay at contact (launching effect).**
- Registered replication of Michotte, mean launching ratings at 60 Hz steps: 0 ms 8.54, 16.7 ms 8.90, 33 ms 7.86,
  50 ms 7.52, **67 ms 6.22**, 100 ms 5.16.
  - "Steepest drop … between 33.3 and 66.7 ms".
  - Ratings for "sticking" (the ball appears to stick, then leave) rose to 6.12 at 67 ms.
  - Michotte had launching reduced at 70 ms and gone at 154 ms.
  ([White 2025, Cardiff ORCA](https://orca.cardiff.ac.uk/id/eprint/178603/1/white-2025-michotte-s-research-on-perceptual-impressions-of-causality-a-registered-replication-study.pdf))
- O'Sullivan & Dingliana: delays of 100 and 300 ms significantly hurt collision ratings. Viewers said the objects "stick
  together" ([TCD PDF](https://gv2.scss.tcd.ie/cosulliv/Pubs/acmcollisions.pdf)).
- **Rule:** the frame the ball changes direction must be the frame the platform is at the ball, within at most 1–2
  frames. `[I from the above]`

**Spatial gap at contact.**
- Same replication: launching rating 6.32 at a 3.1 mm on-screen gap, 5.29 at 6.2 mm and 4.03 at 12.4 mm. "Most of the
  decline occurred at the smallest gaps", yet ratings "do not fall to zero even with very large gaps"
  ([White 2025](https://orca.cardiff.ac.uk/id/eprint/178603/1/white-2025-michotte-s-research-on-perceptual-impressions-of-causality-a-registered-replication-study.pdf)).
- O'Sullivan & Dingliana: gaps of 4–8 mm were detected much less often in peripheral vision (eccentricity), and
  detection dropped with visually similar distractors
  ([TCD PDF](https://gv2.scss.tcd.ie/cosulliv/Pubs/acmcollisions.pdf)).
- **Rule:** a gap you can see at the contact point costs believability quickly. Close it to roughly zero on the contact
  frame, then spend the error before and after contact, not on it. `[I]`

**Timing of the reaction (body recoil).** In two-character pushes, reactions more than 150 ms off were accepted "less
than 50% of the time". Over-reactions were more acceptable than under-reactions
([Hoyet et al., SIGGRAPH 2012](https://history.siggraph.org/?p=110569)).

**Direction of path correction.** Viewers detect horizontal velocity errors in ballistic motion more easily than
vertical ones, and added accelerations more easily than decelerations
([Reitsma & Pollard 2003](https://ri.cmu.edu/?p=8709)).
- Prefer to hide the ball's correction **vertically** and as a **slowdown**. `[I]`

### 5.3 How to apply it

`[I]`, built on Fiedler's offset model and the perception data above:

1. **Before contact.** Over the last 2–3 frames, ease a render offset onto the drawn ball so that its surface touches
   the platform on the contact frame. Cap the offset at 0.5 stud, which is 14 cm or about 0.27 ball diameters at
   Ball.Diameter 1.875.
2. **On contact.** Zero gap. The new direction starts on the same frame.
3. **After contact.** Start the outgoing drawn path at the drawn contact point and decay the offset into the true path:
   - sideways part within 2–3 frames (as `SideCatchupFrames`);
   - along-path part with a half-life of about 60–80 ms.
4. **Never on the server.** Gameplay keeps the authoritative ball. The cheat is draw-only, on each client.

---

## 6. Layer ordering

### 6.1 Recommended order

1. Authored or base pose (Animator, or `BodyAnimator` sheets).
2. Zone pose blend (height × side).
3. Body warp: root and hip offset, then leg IK to re-pin the feet.
4. Spine/waist lean.
5. Arm/platform IK.
6. Recoil (additive).
7. Hit-stop (time scale on layers 1–6, visual only).
8. Ball render offset.

### 6.2 Why that order

**Post-pose IK.**
- Unity rigs "applied to the Animator's pose after its normal evaluation", in hierarchy order
  ([Unity](https://docs.unity3d.com/Packages/com.unity.animation.rigging@1.1/manual/RiggingWorkflow.html)).
- Unreal skeletal controls run in component space after the pose
  ([UE](https://dev.epicgames.com/documentation/unreal-engine/animation-blueprint-skeletal-controls-in-unreal-engine?lang=en-US)).
- HumanIK: body pull first, then limbs, then hips
  ([HumanIK](https://help.autodesk.com/cloudhelp/2016/ENU/HumanIK-SDK-Help/api/group___i_k.html)).
- Unreal Body Mover runs first and the Pole solver last
  ([UE IK Rig](https://dev.epicgames.com/documentation/unreal-engine/ik-rig-solvers-in-unreal-engine)).

**Additive vs override.**
- An additive is "Source − Base Pose" layered on top. It works well only near its base pose, can misplace feet, and the
  docs suggest IK to fix the limbs afterwards
  ([UDK Additive Animations](https://docs.unrealengine.com/udk/Three/AdditiveAnimations.html)).
- An override (an upper-body filter) "completely overrides the upper body"
  ([same](https://docs.unrealengine.com/udk/Three/AdditiveAnimations.html)).

**Recoil without breaking contact.**
- Unreal's Virtual Bones let a hand IK target ride the animation so that additive layers do not cause "swimming". They
  also avoid having to "pin the hands in place at all times"
  ([UE Virtual Bones](https://dev.epicgames.com/documentation/en-us/unreal-engine/virtual-bones-in-unreal-engine)).
- In our case `[I]`: keep IK weight 1 through the contact frame plus 1 frame. Apply recoil as an additive to
  shoulders, spine and root **after** IK only from contact + 1 frame onward. Release IK over about 0.2 s so the recoil
  carries the arms away.
- Recoil that is **upstream** of the IK chain (waist, root) moves the hands. If it is active on the contact frame,
  either solve IK after it, or delay it. `[I]`

**Hit-stop.**
- Smash: both parties freeze for "the exact same amount of time". The attacker creeps slightly, the victim shakes, and
  the shake amplitude decays over the freeze. Hurtboxes stay put. The flinch-to-hurt transition takes 4 frames during
  hit-stop
  ([Sakurai via Source Gaming](https://sourcegaming.info/2015/11/11/thoughts-on-hitstop-sakurais-famitsu-column-vol-490-1/)).
- Ultimate hitlag ≈ ⌊(dmg·0.65+6)·…⌋. A 15% hit gives 15 frames, capped at 30 frames
  ([SmashWiki Hitlag](https://www.ssbwiki.com/Hitlag)).
- Fighting-game values are long. A volleyball receive should use far less (§10). `[I]`

---

## 7. Roblox specifics

### 7.1 IKControl

**Types** ([IKControl](https://create.roblox.com/docs/reference/engine/classes/IKControl.md)):
- Transform (6-DoF), Position, Rotation, LookAt.

**Properties:**
- ChainRoot and EndEffector. EndEffector can be a part, Motor6D, Bone or Attachment. Don't use the character root as
  ChainRoot.
- `Target`, `Pole`, `Offset`, `EndEffectorOffset`.
- `Priority`: higher values are solved later.
- `Weight`: 0..1. Weight 0 is not the same as disabled.
- `SmoothTime`: default 0.05 s, a critically damped spring. 0 turns smoothing off.
- `Enabled`.

**Methods:** `GetChainLength()` (maximum reach in studs), `GetNodeWorldCFrame`, `GetRawFinalTarget` and
`GetSmoothedFinalTarget`.

**Parenting.** It must sit under a Humanoid or AnimationController that has an Animator.

**Constraint limits.** Via BallSocket, Hinge and Universal constraints
([devforum](https://devforum.roblox.com/t/ikcontrol-joint-constraint-beta/2227050)).

**Known limitation: lag behind targets that move with physics.**
- Staff: animation, including IK, updates **before physics**, so the IK reads a position that is stale by render time.
  The workaround is to set the target's CFrame yourself before physics (for example in Stepped)
  ([devforum jitter](https://devforum.roblox.com/t/ikcontrols-jittering-at-varying-fps/3441283);
  [devforum stutter](https://devforum.roblox.com/t/ikcontrol-smoothtime-0-causing-significant-stutter-lacks-behind-camera-frame-updates/3456242)).
- For a ball target `[I]`: point the IK at a scripted Attachment at the *predicted contact*, not at the moving ball part.

**Replication.**
- Bone and IK-driven movement does not replicate by itself ("You'll have to use a remote event")
  ([devforum](https://devforum.roblox.com/t/efficiently-replicating-movement-to-ikcontrol-set-its-target-to-where-the-camera-is-looking-on-the-server/2191617)).
- Server-run IK looked different on the client
  ([devforum](https://devforum.roblox.com/t/ik-control-functions-differently-on-client-vs-server/2837849)).

**Performance.**
- The docs give no numbers. Staff said the constraint support should scale to "a large number of characters or limbs"
  ([devforum](https://devforum.roblox.com/t/ikcontrol-joint-constraint-beta/2227050)).
- Release notes: "improves performance"
  ([devforum](https://devforum.roblox.com/t/ik-controls-are-now-out-of-beta/2156480)).

### 7.2 Writing Motor6D.Transform: PreSimulation vs RenderStepped

- **Who writes Transform.** The Animator overwrites it "after RunService.PreAnimation" and "before
  RunService.PreSimulation". Transforms are applied "as a batch … after RunService.PreSimulation"
  ([Motor6D](https://create.roblox.com/docs/reference/engine/classes/Motor6D.md)).
- **Where to write.** "Motor6D transform changes should be done on the PreSimulation event". It is "the last Luau event
  fired before Motor6D.Transform is applied"
  ([Task scheduler](https://create.roblox.com/docs/performance-optimization/microprofiler/task-scheduler.md)).
- **Frame order.** Render → PreAnimation → animations stepped → PreSimulation → physics → PostSimulation → Heartbeat.
  RenderStepped is deprecated in favour of PreRender
  ([RunService](https://create.roblox.com/docs/reference/engine/classes/RunService.md)).
- **Community confirmation.** A Stepped/PreSimulation write survives the Animator, while PreRender writes do not
  ([devforum](https://devforum.roblox.com/t/how-to-use-motor6dtransform-while-also-having-an-animator/2699297)).
- **Throttling.**
  - `Animator.EvaluationThrottled`: if true, "applying procedural offsets would fight the stale pose and should be
    skipped".
  - `PreferLodEnabled` (default true) may throttle remote characters by distance or screen size. Setting it to false
    "can impact performance" if done for many characters.
  ([Animator](https://create.roblox.com/docs/reference/engine/classes/Animator.md))
- **Avatar Joint Upgrade.** R15 joints become AnimationConstraints, which still have `Transform` (repo
  `src/shared/JointWriter.luau` header). They also come with BallSocket limits that IKControl obeys
  ([devforum](https://devforum.roblox.com/t/aju-creates-constraints-and-jointrotation-attachments-that-dont-pair-with-ikconstraint-like-they-do-in-motor6d-even-with-iskinematic/4509699)).

### 7.3 Layering custom IK with the Animator

IKControl solves inside the animation step, so a full-weight Transform write in PreSimulation (which `BodyAnimator`
does) replaces it. You cannot order IKControl **after** your own PreSimulation root or spine offsets. `[I]`, consistent
with the docs above and the existing `ArmReach.luau` header.

**Pick one owner per joint** `[I]`:
- **(a) Everything in Luau in PreSimulation** (the current approach). Full control of ordering: root → legs → spine →
  arms → recoil. Deterministic and testable in Lune.
- **(b) IKControl only on joints Luau never writes.** Feed its Target from PreAnimation, or before physics.

### 7.4 Roblox community write-ups

**R6/R15 analytic two-joint IK tutorials.**
- [2-joint 2-limb IK](https://devforum.roblox.com/t/2-joint-2-limb-inverse-kinematics/252399)
- [Dynamic Animations: IK](https://devforum.roblox.com/t/dynamic-animations-inverse-kinematics/195925)

**Sports.**
- Arms-follow-ball via IKControl
  ([devforum](https://devforum.roblox.com/t/both-arms-following-ball/2311000)).
- A football catch: server validates, arms point at the ball, the catch is decided on hitbox touch
  ([devforum](https://devforum.roblox.com/t/how-to-make-a-football-catching-mechanic-similar-to-football-fusion-2/3186197)).
- The volleyball block-delay thread (§5.1).

I found no published write-up of a volleyball platform IK.

### 7.5 Mobile cost

- The official guidance is to run animation client-side, avoid unnecessary per-frame RunService work, and note that
  `stepAnimation` covers "Humanoid and animator animation"
  ([Improve performance](https://create.roblox.com/docs/performance-optimization/improve.md)).
- There are no published per-solve costs for IKControl or Luau IK. `[I]` Measure with the repo's `PerfProbe`. A two-bone
  analytic solve is a few dozen CFrame operations, and an LM solve costs several times that.
- Gate the solve to characters that are near the ball and have reach weight above 0.

---

## 8. Remote players

**Interpolation.** Others are drawn in the past (about 100 ms), so "every player sees a slightly different rendering"
([Gambetta, entity interpolation](https://gabrielgambetta.com/entity-interpolation.html)).

**Lag compensation.** The server rewinds to what the shooter saw, which is "somewhat unfair" to the target
([Gambetta](https://gabrielgambetta.com/lag-compensation.html)). The repo's receive `LateGrace` rewind is this idea.

**Knockout City.** "we will always disagree". The catcher predicts the catch locally. Remote clients first see a hit,
then roll back when the server's verdict arrives, and the authors admit "The drastic change … is not pleasant to see".
This needs a deterministic, rewindable simulation
([Velan Medium](https://medium.com/velan-studios/catch-this-the-magic-behind-knockout-citys-satisfying-gameplay-9b3965717f7d);
[GDC 2022](https://gdcvault.com/play/1028073/-Knockout-City-s-Parallel)).

**Rocket League.** The local client extrapolates the ball and other cars ("Yep that's exactly right!"). The server
"never re-simulates"
([devtrackers](https://devtrackers.gg/rocket-league/p/bb42f194-rocket-league-netcode-question-is-your-local-client-constantly-extrapolating-the-ball-other-players)).

**Roblox server-authority mode.**
- Gameplay animations go in `BindToSimulation()` (predicted, rolled back).
- Visuals go in a render step that can "undo or hide mispredicted effects".
([Server authority](https://create.roblox.com/docs/projects/server-authority.md))

**UnreliableRemoteEvent.** Drops payloads over 1000 bytes, unordered, and suits continuously changing data
([UnreliableRemoteEvent](https://create.roblox.com/docs/reference/engine/classes/UnreliableRemoteEvent.md)).

**Interpolation delay.** It is not officially published. The community reports it fluctuating with distance and ping
([devforum](https://devforum.roblox.com/t/character-interpolation-period/1523855)), and one user claims about 20 Hz with
a buffer ([devforum](https://devforum.roblox.com/t/visible-delay-in-volleyball-system/3273644)).

**Recommendation for visual consistency** `[I]`:
- Every client runs the same procedural receive layer for every character, from replicated *events*: receive armed,
  touch with server time, contact point. Do not stream joint data.
- Each client aims the remote character's platform at **that client's drawn ball** at the drawn contact time. The repo
  already draws remote touches behind real time (`RemoteDrawDelayMax`, BallTimebase).
- So each observer sees its own consistent contact, even though observers disagree by tens of ms about when it happened.
- Never roll back a remote's visible contact. If the server rejects it, blend to the result with the §5 offset decay.

---

## 9. Technique comparison table

| Technique | Solves | Cost | Risk | Used by |
|---|---|---|---|---|
| Two-bone analytic IK | Places hand/foot exactly on a target within reach | Very low (closed form) | Pop near full extension; needs pole | Unity TwoBoneIK, UE Two Bone IK, Holden ([1](https://theorangeduck.com/page/simple-two-joint)) |
| FABRIK | Long chains, multiple effectors | Low, iterative | Needs extra constraint handling for natural poses | Unity ChainIK ([2](https://docs.unity3d.com/Packages/com.unity.animation.rigging@1.1/manual/constraints/ChainIKConstraint.html)) |
| CCD | Any chain, simple to code | Low, iterative | Local minima, curled distal joints, limits add minima | Roblox community module ([3](https://ryanjuckett.com/cyclic-coordinate-descent-in-2d)) |
| Jacobian DLS / LM | Limits, priorities, several goals | Medium–high | Tuning λ; oscillation without step clamps | Feng et al. reach refine; repo ArmReach ([4](https://mathweb.ucsd.edu/%7esbuss/ResearchWeb/ikmethods/iksurvey.pdf)) |
| Full-body IK (FBIK / HumanIK / Final IK) | Body follows hands; pull, priority, stiffness | High | Hard to author; drift from the authored pose | UE Control Rig, AC II HumanIK ([5](https://dev.epicgames.com/documentation/en-us/unreal-engine/control-rig-full-body-ik-in-unreal-engine)) |
| Pole vector / joint limits | Elbow direction, impossible angles | Negligible | Wrong pole flips the elbow | Roblox Pole + constraints ([6](https://devforum.roblox.com/t/ikcontrol-joint-constraint-beta/2227050)) |
| Soft IK | Removes the snap at full extension | Negligible | Hand falls slightly short (needs §5 cheat) | UE tutorial, Maya tool ([7](https://forums.unrealengine.com/t/tutorial-control-rig-5-3-soft-ik/1738801)) |
| Weight blend + spring target | Smooth in/out, moving targets | Negligible | Lag behind target (SmoothTime) | Roblox SmoothTime, Holden springs ([8](https://theorangeduck.com/page/spring-roll-call)) |
| Contact look-ahead | Reach starts early enough | Low (ballistic integrate) | Prediction changes → re-target | Hodgman, AC foot IK, RL bots ([9](https://gamedev.net/forums/topic/701222-tech-challenge-how-to-avoid-ball-mishits-unity/5401265/)) |
| Motion / root warping | Body arrives at the place and time | Low | Sliding if overdone | UE Motion Warping, Gears 4, FIFA 2010 ([10](https://dev.epicgames.com/documentation/en-us/unreal-engine/motion-warping-in-unreal-engine)) |
| Zone blend space / pose library | Gross reach in the right style | Content cost | Blends of dissimilar poses look mushy | TopSpin 2K25, Switch Sports, UE Aim Offset ([11](https://news.xbox.com/en-us/2024/04/03/signature-gameplay-animations-for-topspin-2k25/)) |
| Motion matching | Natural selection from mocap | High (data plus search) | Needs a big dataset | For Honor, TLOU2 ([12](https://gdcvault.com/play/1027118/Motion-Matching-in-The-Last)) |
| Root / hip offset + foot pin | Moves the body toward the target | Low–medium | Foot skate; balance | UE Body Mover, Paragon ([13](https://dev.epicgames.com/documentation/unreal-engine/ik-rig-solvers-in-unreal-engine)) |
| CoM constraint | Balance plausibility | Medium | Not dynamic balance | Le Callennec & Boulic ([14](https://infoscience.epfl.ch/record/100050/files/LeCallennec_Boulic_EG_04.pdf)) |
| Ball render offset (magnetism) | Closes the last gap | Negligible | Visible if it exceeds about 2 frames of delay or a visible gap | Fiedler smoothing, Hodgman fake hits ([15](https://gafferongames.com/post/state_synchronization/)) |
| Visual-only impact physics / additive recoil | Sells force after contact | Low | Breaks contact if applied on the contact frame | FIFA 23 Advanced Impact Physics ([16](https://www.ea.com/news/pitch-notes-fifa-23-gameplay-deep-dive)) |
| Hit-stop | Sells the impact | Negligible | Feels sluggish; desync if applied to gameplay | Smash ([17](https://sourcegaming.info/2015/11/11/thoughts-on-hitstop-sakurais-famitsu-column-vol-490-1/)) |
| Inertialization | Pop-free re-targeting | Lower than a cross-fade | Overshoot without care | Gears 4, UE ([18](https://gdcvault.com/play/1025165/Inertialization-High-Performance-Animation-Transitions)) |
| Client prediction + reconcile | Instant local feel | Medium | Mispredict corrections | Roblox server authority, Knockout City ([19](https://create.roblox.com/docs/projects/server-authority.md)) |
| Remote interpolation / per-client contact | Consistent remote visuals | Low | Observers disagree by tens of ms | Gambetta, Rocket League ([20](https://gabrielgambetta.com/entity-interpolation.html)) |
| Roblox IKControl | Built-in IK with limits | Engine side (unpublished) | Overwritten by PreSimulation writes; lags physics targets | Roblox ([21](https://create.roblox.com/docs/reference/engine/classes/IKControl.md)) |

---

## 10. Recommended stack for a Roblox volleyball receive

All values are `[I]` starting points, derived from the sources above. They are cosmetic only: no hitbox, touch or
simulation value reads them.

**0. Ownership.** Gameplay (box, timing, `LateGrace`) is unchanged. Everything below runs on every client, for every
character, inside `BodyAnimator`'s PreSimulation write (§7.3). If `EvaluationThrottled` is true, skip the procedural
layers that frame.

**1. Prediction.**
- Every frame, from the drawn ball's path, compute the contact time `tc` and point `pc` at closest approach to the
  platform sweet spot. The sweet spot is the forearm midpoint, about 1.4 studs ahead and 0.2 studs above root (matching
  `BallPhysicsEditor.RootOffset.Receive`).
- Smooth `pc` with a critically damped spring, half-life **40 ms**, and cap its speed at **40 studs/s**.
- If `pc` jumps more than **1.5 studs**, re-select the zone and inertialize over **0.15 s** instead of dragging.

**2. Timeline**, in seconds relative to `tc`:

| Layer | Starts | Blend in | Full | Holds until | Blend out |
|---|---|---|---|---|---|
| Body: zone pose + root/hip shift + leg re-pin | at commit, or `tc − 0.60` | 0.25 s (smoothstep) | — | `tc + 0.10` | 0.30 s |
| Spine lean (allow 15°, not 10°) | `tc − 0.40` | 0.20 s | — | `tc + 0.10` | 0.25 s |
| Platform IK (shoulder aim, small elbow tolerance) | `tc − 0.30` | 0.20 s | by `tc − 0.10`, at least 50 ms before contact | `tc + 1` frame | 0.20 s |

- The repo's `Reach.Lead = 0.1` becomes the *last-residual* window inside this timeline.
- Platform soft-IK: begin softening at **0.95** of the straight length (soft distance about 0.08 stud). Arms stay
  visually straight because the zone poses are authored straight.

**3. Velocity caps.**
- IK joint change at most **6° per frame** (360°/s) until `tc − 0.1`, then at most **12° per frame**.
- Root visual slide at most **12 studs/s**.
- Any larger correction is the ball cheat's job.

**4. Reach budget.** Use the §4.3 table. Sideways: zone 2.5, root 1.0, spine 0.6, arms 0.3, cheat 0.5. If the residual
is still larger than the cheat cap, allow up to **0.4 stud** of extra foot slide. Never leave a visible gap on the
contact frame.

**5. Ball cheat**, draw-only:
- Ease in over the last **3 frames**.
- Gap on the contact frame: **0** (at most 0.1 stud).
- Offset cap: **0.5 stud**, with the vertical part preferred.
- Direction change on the contact frame. Delay at most **1 frame** (17 ms), never 2 or more (33 ms or more).
- Outgoing path:
  - sideways error gone in **2–3 frames**;
  - along-path error decays with a half-life of **60–80 ms** (about 0.85 per frame);
  - fall back to `ReconcileTime 0.1` if the server disagrees.

**6. Hit-stop.**
- Pose layers of the receiver only, visual only.
- **2 frames** (33 ms) for a normal receive, **3–4 frames** for a hard dig, scaled by incoming speed.
- The drawn ball holds at the contact point for the same frames only when the drawn clock can catch up afterwards (the
  BallTimebase catch-up). Otherwise skip the ball hold.
- Keep the total delay between contact pose and ball motion within the §5.2 limit (at most about 2 frames).

**7. Recoil**, an additive after IK on shoulders, elbows, waist and root:
- Onset at `tc + 1` frame, peak at **+50 ms**, decay over **150–200 ms**, timed within about 150 ms of contact (Hoyet).
- Magnitude scales with incoming speed:
  - shoulder pitch kick **8–20°** (platform pushed down and back);
  - elbow flex **5–10°**;
  - waist **3–6°**;
  - root **0.1–0.3 stud** back.
- Over-react rather than under-react.

**8. Remote characters.**
- Same pipeline, driven by each client's drawn ball and the replicated touch event. No joint streaming, no rollback of
  visible contact.
- Gate the solve to characters within about 60 studs of the camera, or the ball's receiver. Measure the cost with
  `PerfProbe`, targeting **≤ 0.05 ms per active character** on mobile.

**9. Optional IKControl use.**
- Only on joints Luau does not write (for example fingers or hands on a custom rig).
- Target is a scripted Attachment at `pc`, set in PreAnimation.
- `SmoothTime = 0` (our own spring does the smoothing).
- Weight is ramped by the same timeline.
- Disable or adjust the AJU BallSocket limits if they block the platform pose.

---

## Sources

Every URL above is a source. The main ones by section:
- **IK.** Holden; Aristidou; Juckett; Buss; Unity; UE; HumanIK; Roblox IKControl.
- **Prediction.** gamedev.net (Hodgman); ISM/HAL; López-Moliner; smish.dev; GDC 2016 Fitting the World.
- **Warping.** UE Motion Warping; Bollo; GDC 2010 FIFA warping; UE Pose Warping; Game Developer nucl.ai recap.
- **Zone poses.** Xbox Wire TopSpin; Nintendo; ICT Feng et al.; UE Aim Offset; Wolfire AC III.
- **Sports games.** EA FIFA 15 / 23 / FC 24 / FC 26; PlayStation Blog NBA 2K21; EA NBA Live 14; EA Madden.
- **Perception.** White 2025; O'Sullivan & Dingliana; Hoyet 2012; Reitsma & Pollard.
- **Netcode.** Gaffer on Games; Gambetta; Velan; Rocket League devtracker; Roblox server authority.
- **Hit-stop.** Sakurai/Source Gaming; SmashWiki.
- **Roblox.** Motor6D; RunService; Task scheduler; Animator; AnimationTrack; UnreliableRemoteEvent; Improve performance;
  devforum threads cited inline.
