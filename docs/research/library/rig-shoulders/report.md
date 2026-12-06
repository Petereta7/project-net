# Rig shoulders: arms-together poses on a wide Roblox rig

Research 3 of 4 (`PROMPT.md` in this folder). Written 6 Dec 2026 against `d4cfc4c`.

**Method.**
- Read the repo files the prompt lists (`side-receive/our_build.md` §1 / §2.4, `ANIMATION_RESEARCH.md` §8, `ArmReach`, `PoseMath`,
  `BodyAnimator`, `JointWriter`, `AvatarService`, `Avatar`, `Config`).
- Web: Roblox Creator Docs first, then the DevForum, then general animation sources. Failures are listed in §9.
- Geometry: the offline Python port of the rig (`rig.py`, session scratchpad). I re-ran `validate.py` first: it reproduces
  `ReceiveContact.spec` row 24 (arms only 2, body 20, + cheat 50 of 243, mean gap 3.26 → 2.05) and the Stance ankles, and my baseline
  run reproduces `our_build.md` §2.2 exactly (max platform X 3.14 / 3.21 / 2.13). New scripts: `shoulders/ws.py`, `ws2.py`, `pipe.py`,
  `extra.py` in the scratchpad. Nothing was run in lune or Studio.

**Tags.** `[A]` Roblox docs or another primary source; `[B]` Roblox staff post or an established practitioner; `[C]` general.
`[I]` = my inference. Every number from the port is offline `[I]` until a lune row or a Studio look confirms it.

---

## 0. The short answer

1. **Narrower shoulders do not buy sideways reach.** In the live pipeline every shoulder option leaves the platform's maximum
   sideways reach where it is (3.21 at waist height; the options give 3.18–3.25, the best combination 3.33), and the far arm still
   ends on its limits (§4.3).
2. **The reason is geometry, not width `[I]`.** Two straight arms of equal length with the hands joined can only meet on the plane
   halfway between the two shoulders. That is true for any shoulder width, a human's included (§2.1, §4.2). A platform moves sideways
   because the **shoulder line tilts or turns**, or the body moves, or it stops being a straight-arm platform. Real passers do the
   first two ("the shoulder on the ball's side rises and the far shoulder drops", `side-receive/technique.md` §2.4).
3. **What the wide shoulders do cost** is the look of the closed platform and the hold poses:
   - the Stance platform already spends 30° of the 40° adduction limit to bring the hands to 1.14 apart; a true clasp (0.6 apart)
     sits on the limit with 0.1° to spare, so there is no room left to move;
   - a human-proportioned rig closes its hands at about 17° `[I]`;
   - the **Block hold's hands are 3.38 apart**: the gap between the hands (2.38) is wider than the ball (1.875);
   - the **SetReady hold's hands are 3.80 apart**, twice the ball.
4. **The fix that needs no avatar change:** a small shoulder-girdle layer written as `Transform` position offsets (the pose format
   already carries them), a platform solve that keeps the hands together first, and a re-fit of the Block and SetReady holds.
5. **Reshaping avatars is one Config value** (`Avatar.Scales.WidthScale`, T-062 already applies it), but it gains no reach and
   forces a re-fit of every pose. I do not recommend it now.

---

## 1. What Roblox allows

### 1.1 What the game does today

- Every player's character is **R15, with the player's own body parts, clothing and accessories, and six scales forced to the
  defaults**: HeightScale 1, WidthScale 1, DepthScale 1, HeadScale 1, ProportionScale 0, BodyTypeScale 0
  (`Config.luau:3382–3391`; `AvatarService.luau:45–112` copies them onto `Humanoid:GetAppliedDescription()` and calls
  `ApplyDescriptionAsync`). Bots and dummies are built with `Players:CreateHumanoidModelFromDescription(desc, R15)`
  (`BotService.luau:404–409`).
- So "players keep their own avatars" is already only partly true: **the shape is ours, the look is theirs.**
- `ArmReach.T062` (the shoulder, elbow and wrist attachments, `ArmReach.luau:46–61`) is one dump from one Play session, with blocky
  part sizes (`tests/RigFK.luau:70–87`: UpperTorso 2 × 1.6 × 1, arms 1 wide, hands 1 × 0.3 × 1). `BodyAnimator.luau:1339` uses it for
  every character. The legs are read per character (`BodyAnimator.luau:472–473`); the arms are not.
- Joints are written through `JointWriter` to `Transform` on a `Motor6D` or an `AnimationConstraint`
  (`JointWriter.luau:1–16`). A `JointPose` may carry an `offset` in studs, and `PoseMath.toCFrame` puts it in the `Transform`
  (`PoseMath.luau:911–918`). The breath layer already shrugs both shoulders this way (`PoseMath.breathPose`, `Config.luau:1870`,
  0.08 stud). **Moving a shoulder joint by a `Transform` offset is an existing, shipped mechanism.**

### 1.2 The levers

| lever | what it is | shoulder joints | arm length | hitboxes | player's avatar and accessories | per experience, avatar kept? | source |
|---|---|---|---|---|---|---|---|
| `HumanoidDescription.WidthScale` (Humanoid `BodyWidthScale`) | multiplies every body part's X size; attachments move with the part | × the value (0.7 → 1.4 apart) | almost unchanged (1.682 → 1.644 at 0.7: the arm hangs 0.35 outboard instead of 0.5) | ours are root boxes: unchanged. Roblox's own part collision narrows | body parts thinner; rigid accessories on the torso and arms scale with their part; layered clothing re-fits; the head is on HeadScale and stays | **yes** (T-062 does it now) | `[B]` R15 Character Scaling: "multiplying the original size by the current value for that dimension"; `[B]` Rthro spec formula `final = scaleBodyType × (BodyWidthScale, BodyHeightScale, BodyDepthScale)` |
| `DepthScale` | same on Z | none | none | as above | thinner front to back | yes | as above |
| `HeightScale` | same on Y | none | × the value | **changes hip height and root height** | taller or shorter | yes, but it is a gameplay change for us | as above |
| `HeadScale` | head only, uniform | none | none | none | head size | yes | `[B]` R15 Character Scaling |
| `BodyTypeScale` 0 → 1 | blends each part from classic proportions to Rthro proportions | Rthro Normal: torso X × 1.033 (2.07 apart); Slender: × 0.905 (1.81) | × 1.34 (Normal) or × 1.21 (Slender) | **legs × 1.3–1.5, so hip height rises 0.6–0.95 stud** `[I]` | whole silhouette changes | yes, but not cosmetic | `[B]` Rthro Scaling Specification tables (2018; a staff reply in the thread says production values differ slightly); `[A]` body scale page: Normal "Roughly 5.75-6.5 studs tall, with wider shoulders and narrower hips", Slender "narrower shoulders and wider hips" |
| `ProportionScale` 0 → 1 | Normal → Slender, **only when BodyTypeScale > 0** | see above | see above | see above | see above | yes | `[B]` Sliders announcement: at 1 "the body proportion is 'narrow,' shorter with narrower shoulders"; `[B]` Rthro spec: at BodyTypeScale 0 it "has no visible effect" |
| Studio **Avatar Settings** (File menu) | per-experience rules applied to every joining avatar: avatar type (R6 / R15), Custom Scale (absolute height), **Custom Build** ("Limits body type, height, width, head size, and proportions"), Custom Parts (override a body part by asset ID), clothing and accessory limits, collision (default OuterBox, **Single Collider**, legacy InnerBox), animation packs | same as the scales it limits | same | Single Collider gives one fixed box and, optionally, hit and touch on it | Player Choice leaves avatars alone; Custom Parts replaces body parts | **yes**, no code | `[A]` Avatar Settings page; `[B]` announcement (BloxSoMeta, 21 Jul 2025): "by default Avatar Settings will be backwards compatible"; a custom `StarterCharacter` is not affected |
| Custom parts for everyone (`HumanoidDescription.Torso / LeftArm / RightArm`, or Avatar Settings → Custom Parts) | everybody gets the same torso and arm meshes | whatever that body's attachments give | whatever it gives | none on ours | **replaces the body shape**; clothing and accessories stay | yes, but it replaces part of the avatar | `[A]` Character appearance (`descriptionClone.Torso = …; ApplyDescription`); `[A]` Avatar Settings |
| `StarterCharacter` (a model in StarterPlayer) | every player spawns as our model | anything we build, including real clavicle bones in a skinned mesh | anything | none on ours | **replaces the avatar completely**; Avatar Settings no longer apply | no | `[B]` Avatar Settings announcement; `[A]` body specifications (custom characters, skinning rules) |
| Blocky R15 vs Rthro packages vs UGC bodies | the player's own choice of parts | at our forced scales every package is squeezed toward classic sizes (an Rthro Normal torso is scaled X × 1.014, Y × 0.814; arms X × 1.121, Y × 0.681) | about classic | none | none | n/a | `[B]` Rthro spec "Rthro Normal → R15" table. **Not measured on our rig: see gap G1** |
| **Advanced R15** (2026) | optional extra bones on platform avatars: "clavicle, spine, neck, wrists, fingers, and toes"; such avatars carry a `HumanoidRigDescription` with `LeftClavicle` / `RightClavicle` | on those avatars "Neck and Shoulder RigAttachments move to spine Bones instead of the UpperTorso" | unchanged | none | only avatars that have the bones | not ours to choose | `[B]` "[Action Required] Advancing Avatars" (yungzrk, 27 Mar 2026); `[A]` HumanoidRigDescription ("joint mapping, T-pose, and per-joint properties for a 22-joint bipedal character rig") |
| `Motor6D.C0` / `C1` | the joint's rest frames | editing C0 moves the joint for good | editing elbow / wrist C0 changes length | none | none | yes, but fragile | `[A]` Motor6D: "It is recommended to use this property [Transform] for custom animations rather than JointInstance.C0 and JointInstance.C1"; `[A]` AnimationConstraint: with the Avatar Joint Upgrade the joints are AnimationConstraints and C0 / C1 are read-only aliases of the attachments |
| `Motor6D.Transform` / `AnimationConstraint.Transform` | "The internal CFrame that is manipulated when a Motor6D is being animated"; a CFrame, so it holds a position too | **a position offset slides the joint, per frame, per pose** | an elbow or wrist offset stretches the arm | none | none; the limb mesh slides against the torso mesh | **yes; what we already write** | `[A]` Motor6D and AnimationConstraint pages; repo `PoseMath.luau:911–918` |
| `IKControl` | Roblox's own IK (ChainRoot, EndEffector, Target) | none | none | none | none | yes | `[A]` Inverse Kinematics page. Not usable here: see §2.5 |

**Which can be applied per experience without replacing the player's avatar?** The six scales (we do it), Avatar Settings'
Custom Scale / Custom Build / collision / animation rules, and anything written to `Transform`. Custom Parts and
`StarterCharacter` replace part or all of the avatar.

### 1.3 Facts that bound the options

- **Scales can only be applied by the server to a player's character.** `ApplyDescriptionAsync` is server-only and yields
  (`AvatarService.luau:7`); a DevForum answer says the client can only rescale "a humanoid model *created by the client*" `[C]`.
  So a scale cannot change per pose, and a re-apply may replace the joint objects (`BodyAnimator.luau:539–557` re-reads them).
- **The docs give no ranges for the scale properties.** The HumanoidDescription reference lists them as bare numbers `[A]`. The
  staff example sets values up to 6× `[B]`. Whether a script-set WidthScale below 0.7 is clamped is **not documented** (gap G2).
- **`ApplyDescription` and Avatar Settings interact.** A 2026 thread reports script-applied descriptions ignoring the Settings'
  height limit until `HumanoidDescription.UseAvatarSettings` was set `[C]`. If the human turns on Avatar Settings rules, T-062's
  own normalising must be checked against them.
- **Avatar Joint Upgrade.** Motor6Ds become AnimationConstraints (`[B]`; the repo notes it becomes mandatory on 18 Feb 2027,
  `JointWriter.luau:3`). `Transform` keeps working on both; `C0` / `C1` writes do not `[A]`.
- **IK across avatar types is not uniform.** A 2025 thread: two IKControls on the hands behave "very different depending on the
  type of character"; the answer blames attachment placement on the second rig `[C]`. That is the same risk as our fixed
  `ArmReach.T062` (gap G1).

---

## 2. Faking narrower shoulders without changing the rig

### 2.1 The rule that decides everything `[I]`

Take two straight arms of the same length L, shoulders W apart, hands S apart on a line parallel to the shoulders. Both hands are L
from their own shoulder, so the platform's centre must sit on the plane halfway between the shoulders (unless S = W, when the arms
are parallel and can sweep freely, as in a block). Changing W does not change that plane. So:

- a hands-together, straight-arm platform **cannot slide sideways across the chest**, on any rig;
- it moves sideways when (a) the body moves, (b) the shoulder line **tilts** (a platform hanging 1.3 below the shoulders swings
  out by 1.3 × sin of the tilt), (c) the shoulder line **turns**, or (d) the near elbow bends, which is the platform breaking.

The port confirms it (§4.2): the intact platform's sideways travel in the chest frame is +0.06 stud on our rig, +0.08 at
WidthScale 0.7 and +0.11 on a human-proportioned rig, against +0.65–0.69 when the shoulder line is turned 10–20°.

Real technique says the same thing in coaching words: "Tilt – from hips/shoulders, not arms/wrists" (Mattox), "Drop inside
shoulder when passing sidelines" (Brown), "If the ball comes to your left side, your left shoulder should be higher"
(`side-receive/technique.md` §2.4), and for a ball the feet can't reach, "pivot your body and create a platform to the side"
(Wallin, Art of Coaching Volleyball `[B]`).

### 2.2 Shoulder-girdle motion by `Transform` offsets (R15 has no clavicle)

`ANIMATION_RESEARCH.md:221` notes "no clavicle/scapula (can't shrug)". With joint offsets we can. Treat each shoulder joint as the
end of a virtual clavicle 1.0 stud long, hinged at the sternum (the joints are ±1.0 from the midline).

| real motion | clinical range `[C]` (Physiopedia, sternoclavicular joint) | offset on our rig at that angle | at human scale (clavicle ≈ 0.55 stud `[I]`) |
|---|---|---|---|
| protraction (shoulder forward and in) | 15–30° | forward 0.26–0.50, inward 0.03–0.13 | forward 0.14–0.28 |
| retraction | 15–30° | back 0.26–0.50 | back 0.14–0.28 |
| elevation (shrug) | 0–45° | up to 0.71 | up to 0.39 |
| depression | 0–10° | down 0.17 | down 0.10 |

Two uses:

- **Symmetric: protract and shrug for every arms-together pose.** This is the real "shoulders shrugged forward" of the platform
  (`RECEIVE_CONTACT.md:54`; UGA: the player "shrugs the shoulders (does not swing arms)", `ANIM_BALL_CONTROL.md:9`; Wallin: "Hunch
  the shoulders" for a deep serve). At forward 0.35, inward 0.13, up 0.08 the closed platform needs 25° of adduction instead of 30°,
  the arms' V narrows from 15° to 10° each side, and the upper arm overlaps the chest block less (0.34 → 0.26 in my box proxy).
  It does **not** let a clasp (hands 0.6 apart) off the limit: 35° of 40°.
- **Asymmetric: the far shoulder forward, the ball-side shoulder back (a turn), and the ball-side shoulder up, the far one down
  (a tilt).** This turns or tilts the shoulder line while the chest block stays square. It is what a reaching arm's shoulder blade
  really does `[I]`, and it is the only no-avatar-change lever that moves an intact platform across the chest: +0.65 at a 10° turn
  (±0.17 fore and aft), +0.69 at 20° (±0.34), +0.54 for a 10° tilt (±0.17 up and down). Past about 10–20° the far arm's
  adduction limit caps it.

A **stylised inward slide** beyond anatomy (0.30 each side, joints 1.4 apart) is the direct "fake narrower shoulders". It lets the
hands clasp at 0.6 apart with Stance-like angles (29° of 40°). It buries 0.3 of each upper arm in the torso, which on a blocky
avatar shows as the arm block sunk into the chest block, and on a mesh avatar as a pinched shoulder `[I]`.

What it costs in code (found while reading):
- `PoseMath.clampJoint` passes `offset` through unclamped (`PoseMath.luau:215`): a §8 row for shoulder offsets is needed.
- `PoseMath.mirror` swaps Left and Right joints without flipping a limb offset's X (`PoseMath.luau:1005–1023`): "inward" must be
  written per side, or `toCFrame` must sign it.
- `ArmReach.shoulderPos` ignores the pose's shoulder offset (`ArmReach.luau:109–111`) while the hand solve includes it
  (`ArmReach.luau:250`). The reach clamp, the reach spheres and the lean would be centred off by the offset.

### 2.3 Hands-together first: what game animators do

- **Two-hand contact is normally a constraint, not two independent reaches.** Unreal's Hand IK Retargeting node exists "to correct
  fk hand locations when using animations with characters of different proportions", with one weight for which hand wins `[B]`.
  Its retargeter can "lock a specific bone … to another bone" (Pin Bones), move IK goals (Offset Goals) and stretch chains to
  match the source `[B]`. Ubisoft's IK Rig stores "target position/rotation for hands instead of full hierarchy" and feeds
  them to IK so one animation fits characters of other proportions `[B]`.
- **The shoulders are the hard part of an arm solve.** Pärtel Lang (Final IK): "The biggest challenge here isn't actually solving
  the upper arm, forearm, and hand, but the shoulders"; his solver uses "a set of specific rules and angle offsets to deal with
  the shoulders" `[B]`. That is §2.2 in another engine.
- **For us:** `ArmReach.solvePlatform` aims each hand at its own point and lets each arm fail on its own
  (`ArmReach.luau:607–643`). Past the limits the hands end 1.9–2.4 apart with the far arm on its stops (§4.3). A
  platform-first rule would solve the pair as one rigid shape (arm pitch, plus the §2.2 turn and tilt), stop it at the frontier
  with the hands still joined, and hand the rest to the body, the draw-only cheat, or a deliberate one-arm reach
  (`our_build.md` §4e). It adds no reach; it changes what the miss looks like.

### 2.4 Other tricks

- **A platform-only adduction exception** (−40 → −50, like the cocking exception, `PoseMath.luau:112`). It gives a clasp 10° of
  margin. In the live solver it moves nothing useful (max X +0.03). §8 calls any pose past the clamp a bug, so this needs an
  Architect ruling.
- **Arm stretch** (an elbow offset of +0.15 along the arm). It eases the closing angle by 2.5° and adds reach, but on a blocky
  arm it opens a visible seam at the elbow `[I]`. Animators use stretch on skinned cartoon rigs; ours are rigid blocks. Not
  recommended.
- **Upper-torso squash.** A `Transform` is rigid, Roblox bones do not scale, and a part resize is a server scale change (§1.3).
  Not available.
- **Per-pose scaling of the arms or the width.** Not available for the same reason.
- **Trunk yaw.** Already measured: +0.01–0.03 reach (`our_build.md` §2.4), and T-205 bounds it at 10°.

### 2.5 Roblox IKControl

Not for this. `BodyAnimator` writes every joint at full weight (`ArmReach.luau:4–5`), IKControl results differ by avatar type
`[C]`, and with the Avatar Joint Upgrade a 2026 report has IKControl arms "more restricted" by generated ball-socket limits, with
no staff reply yet `[C]`. The docs show one hand reaching one target, not a two-hand hold `[A]`.

---

## 3. How other Roblox games handle two-hand poses

Public evidence is thin. I found no DevForum post or doc that describes how any Roblox volleyball game builds its platform, block
or set pose (gap G3). What is public:

- **Two-handed tools:** the standard advice is an authored animation that puts both arms on the tool, with the tool gripped or
  welded to one hand `[C]` (2022 thread). The second hand is art-directed per rig, not solved.
- **Translating limbs in animations:** the Animation Editor's move tool keys joint positions ("keyframes that adjust position
  should detach"), but one 2025 thread reports those keys not playing back on a standard R15 rig after conversion `[C]`. Our
  script-written `Transform` does not go through that path.
- **Rig choice:** Roblox's own guidance pushes R15 ("new games default to only allowing players with R15 rigs"; R15 Only is a
  qualifier for a higher DevEx rate; R6 animation packs on an R15 rig do not qualify) `[A]`. Staying on R15 is right.
- **Fixed build for fairness:** Avatar Settings ships a "Consistent Gameplay" preset ("Sets all avatars to the same height with
  the same box collider") `[A]`. Normalising the build, as T-062 does, is the platform's own recommended pattern for competitive
  games, so a narrower normalised build would not be unusual.

---

## 4. The options on our rig numbers

### 4.1 The rig, restated for the arms

| quantity | studs | % of height | note |
|---|---|---|---|
| shoulder joints apart | 2.00 | 39.3 | human joint centres ≈ 19–21 %, biacromial ≈ 23 % `[I]` (`biomechanics.md:300`) |
| **arm centre lines apart, arms hanging or straight up** | **3.00** | **59** | the upper arm hangs 0.5 outboard of its joint (`ArmReach.luau:50`). For parallel-arm poses this is the width that shows |
| straight arm, joint → hand centre (wrist −20) | 1.682 | 33.1 | arm ÷ half shoulder width = 1.68; human ≈ 3.5–3.8 `[I]` |
| ball diameter | 1.875 | 36.8 | a real ball is ≈ 11 % of height: ours is ≈ 3.2× oversized |
| blocky hand and forearm width | 1.0 | | hands 1.14 apart = blocks 0.14 from touching |

Because the ball is as wide as the shoulders, **parallel-arm poses (block, set) suit this rig if the hands come in to the joints'
width**. The trouble is only the closed, hands-joined platform.

### 4.2 The closed platform and its sideways travel (chest frame, no ball)

"Roll" is the shoulder adduction the Stance needs (pitch 53, yaw −20, elbow 12) to put the hand centres that far apart; the limit
is −40. "V" is each arm's angle off the body's centre plane. "Travel" is how far the platform's centre can move sideways across
the chest with the far arm straight, the hands kept that far apart, and the near elbow bent at most 30° (or freely).

| option | joints apart | hands | roll needed (margin) | V each side | platform out from shoulder line | travel, near elbow ≤ 30° | travel, elbow free |
|---|---|---|---|---|---|---|---|
| **baseline** | 2.00 | 1.14 (Stance today) | −29.9 (10.1°) | 14.9° | 1.31 | **+0.06** | +0.63 (elbow 85°) |
| baseline | 2.00 | 1.00 (blocks touching) | −32.5 (7.5°) | 17.3° | 1.30 | +0.06 | +0.56 |
| baseline | 2.00 | 0.60 (clasp, blocks overlap) | −39.9 (**0.1°**) | 24.7° | 1.25 | +0.02 | +0.36 |
| baseline | 2.00 | 0.30 (one hand in the other) | −45.8 (**past the limit**) | 30.4° | 1.20 | none | +0.21 |
| human-proportioned reference `[I]` | 1.02 | 0.30 | −16.6 (23.4°) | 10.8° | 1.54 | +0.11 | +0.94 |
| girdle, anatomical: in 0.13, forward 0.35, up 0.08 | 1.74 | 1.14 | −25.3 (14.7°) | 10.3° | 1.32 | +0.09 | +0.76 |
| same | 1.74 | 0.60 | −35.0 (5.0°) | 19.9° | 1.28 | +0.02 | +0.49 |
| girdle, stylised: in 0.30, forward 0.30 | 1.40 | 1.14 | −19.3 (20.7°) | 4.4° | 1.33 | +0.23 | +0.93 |
| same | 1.40 | 0.60 | −28.8 (11.2°) | 13.8° | 1.31 | +0.06 | +0.66 |
| adduction limit −60 | 2.00 | 1.14 | −29.9 (30.1°) | 14.9° | 1.31 | +0.06 | +0.91 |
| arm stretch +0.15 | 2.00 | 1.14 | −27.4 (12.6°) | 13.7° | 1.45 | +0.08 | +0.73 |
| **girdle turn 10°** (far forward 0.17, near back 0.17) | 1.97 | 1.14 | −29.4 | 14.3° | 1.31 | **+0.65** | +0.65 |
| **girdle turn 20°** (±0.34) | 1.88 | 1.14 | −27.8 | 12.7° | 1.32 | **+0.69** | +0.69 |
| girdle turn 20° + adduction −50 | 1.88 | 1.14 | | | | +0.88 | +0.88 |
| **girdle tilt 10°** (near up 0.17, far down 0.17) | 1.97 | 1.14 | | | | **+0.54** | |
| WidthScale 0.85 | 1.70 | 0.97 (blocks touching) | −25.3 (14.7°) | 12.7° | 1.29 | +0.07 | +0.71 |
| WidthScale 0.70 | 1.40 | 0.80 (blocks touching) | −20.7 (19.3°) | 10.5° | 1.27 | +0.08 | +0.78 |
| WidthScale 0.70 | 1.40 | 0.42 (clasp) | −27.6 (12.4°) | 17.4° | 1.24 | +0.02 | +0.59 |
| WidthScale 0.60 | 1.20 | 0.68 (blocks touching) | −17.6 (22.4°) | 9.2° | 1.26 | +0.12 | +0.83 |

Reading it:
- **Can the hands join at the midline with straight elbows today?** Side by side (1.0–1.14 apart), yes, with 7–10° to spare.
  Overlapped at 0.6, only on the adduction limit. One hand in the other (0.3), no, not at the Stance's arm twist. With the arms
  twisted fully inward (yaw −80) the centres can reach 0.01 apart, but that is two limits at once and nothing can move from there.
- **Every symmetric option leaves the sideways travel near zero.** That is §2.1.
- **Only the turn or tilt of the shoulder line moves an intact platform**, by about two thirds of a stud.

### 4.3 The live pipeline (same port and method as `our_build.md` §2.2 / §2.4)

Ball to the right; the far arm is the left one. The solve is the live one, cold-started, as in `our_build.md`.

| option | max platform X, low / waist / high | gap ≤ 0.15 out to (L / W / H) | far shoulder at waist x 3.0 | hands apart at waist x 3.0 |
|---|---|---|---|---|
| baseline | 3.14 / 3.21 / 2.13 | 2.0 / 3.0 / 1.5 | roll −40, yaw −80 (both limits) | 2.42 |
| both shoulders protracted 25° (in 0.09, fwd 0.42) | 3.15 / 3.20 / 2.00 | 2.25 / 1.75 / 1.25 | roll −40, yaw −80 | 2.19 |
| both in 0.30, fwd 0.30, hands 1.14 | 3.15 / 3.21 / 2.12 | 2.25 / 3.0 / 0.75 | roll −40, yaw −80 | 1.80 |
| both in 0.30, fwd 0.30, hands 0.60 | 3.15 / 3.21 / 2.12 | 2.25 / 3.0 / 1.0 | roll −40, yaw −80 | 1.81 |
| adduction limit −50 | 3.17 / 3.24 / 2.15 | 2.0 / 2.5 / 1.5 | roll −50, yaw −80 | 2.73 |
| adduction limit −60 | 3.20 / 3.25 / 2.15 | 2.25 / 3.0 / 1.5 | roll −60, yaw −80 | 2.01 |
| girdle turn 20° | 3.14 / 3.21 / 2.13 | 2.0 / 3.0 / 1.5 | roll −40, yaw −80 | 2.39 |
| girdle turn 20° + far shoulder in 0.30 | 3.27 / 3.33 / 2.26 | 2.25 / 3.0 / 1.5 | roll −40, yaw −80 | 1.83 |
| WidthScale 0.70 (hips 0.7 apart too) | 3.11 / 3.18 / 2.10 | 2.0 / 3.0 / 1.25 | roll −40, yaw −80 | 1.71 |

- **Reach: unchanged** (−0.03 to +0.12). The far-arm jam past ~3 studs: **unchanged** in every row.
- **Why the girdle turn shows nothing here:** today's solver aims each hand separately and does not prefer straight elbows or
  joined hands, so it never uses the turn. The turn only pays with a platform-first solve (§2.3).
- **How far an intact platform gets today `[I]`:** the body layer alone carries the untouched Stance platform 1.57 studs sideways
  at low and waist height and 0.56 at high (hips 1.05 plus the trunk roll). Add the chest-frame travel: about **1.6** today,
  about **2.1–2.2** with a 10–20° turn or tilt of the shoulder line. The box skin is 5.54 away (`our_build.md` §2.2). Beyond the
  frontier the choice is a broken platform, a visible miss covered by the cheat, one arm, or the shuffle of the side-receive
  research.
- The low and high "gap ≤ 0.15" columns jump around because the cold-started solve falls into folded-arm minima
  (`our_build.md` §6); treat differences of 0.5 there as noise.

### 4.4 Block and set

Hand centres apart in the hold poses as written in `Config.luau` (no ball in reach):

| pose | baseline | both shoulders in 0.30 | WidthScale 0.70 |
|---|---|---|---|
| Block hold (pitch 163, **roll +8**, yaw −10; `Config.luau:2429`) | **3.38** (gap between 1-wide hands 2.38 > ball 1.875) | 2.78 | 2.49 |
| Block, roll 0 | 2.95 | 2.35 | 2.05 |
| Block, roll −10 | 2.38 | 1.78 | 1.49 |
| Block, roll −15 | 2.09 | 1.49 | 1.20 |
| Block, roll −20 | 1.79 | 1.19 | 0.92 |
| SetReady (pitch 170, **roll 35, yaw 20**, elbows 110; `Config.luau:2180`) | **3.80** | 3.20 | 2.97 |
| SetReady, roll 20, yaw −20 | 2.68 | 2.08 | 1.82 |
| SetReady, roll 20, yaw −40 | 2.04 | 1.44 | 1.23 |
| SetReady, roll 35, yaw −60 | 1.78 | 1.18 | 1.06 |

- When a ball is in reach, `ArmReach` pulls the hands to ±1.0 of the ball (`Config.luau:1938–1941`), which is right for a 1.875
  ball. The wide spacing is what shows **before** that, and whenever no ball comes.
- **The pose values fix this without touching the rig.** A Block hold with roll about −10 to −15 puts the hands 2.1–2.4 apart
  (gap between the hands 1.1–1.4, less than the ball). At roll −15 the forearm's inner face passes about 0.6 from the midline at
  the top of the head, so it just touches a 1.2-wide head `[I]`: −10 to −12 is the safer end. A SetReady with yaw about −20 to
  −40 puts the hands 2.0–2.7 apart.
- The current values came from fitting real joint angles on this rig (T-046). Real angles on shoulders this wide give hands this
  wide. For these two holds I would fit the **hand spacing**, which is what real technique prescribes, and let the angles follow.

---

## 5. Options table

Effects on "reach" are the max platform X at waist height (baseline 3.21) and the far-arm state past ~3 studs, from §4.3.

### No avatar change

| # | option | what changes visually | platform reach and far-arm jam | avatars and hitboxes | cost | risk |
|---|---|---|---|---|---|---|
| N1 | **Platform-first solve**: solve the two arms as one rigid, hands-joined shape; stop at the frontier; beyond it use the body, the cheat, or a declared one-arm reach | the arms stay a platform on every ball they can reach; no more split arms with one jammed on the chest | reach 0; **removes the jam by rule**. Intact frontier ≈ 1.6 sideways today `[I]` | none | medium: a new solve path in `ArmReach.solvePlatform`, rows for hand spacing and elbow straightness | more visible misses on wide balls unless the body or cheat covers them; ties into the side-receive picks |
| N2 | **Shoulder girdle, symmetric**: protract and shrug by `Transform` offsets (about forward 0.35, in 0.13, up 0.08) on arms-together poses | the shoulders roll forward as in a real platform; the arms' V narrows 15° → 10°; less upper arm in the chest | reach 0; adduction margin 10° → 15° | none; the arm mesh slides ≤ 0.35 on the torso | small: pose data, a §8 offset clamp, the three code fixes in §2.2 | a sliding shoulder may look dislocated on some mesh avatars and under layered clothing: Studio look needed |
| N3 | **Shoulder girdle, asymmetric**: turn (far forward, near back ≤ 0.34) and tilt (ball side up, far side down ≤ 0.17) on side balls | the shoulder line follows the ball while the chest block stays square: the real "ball-side shoulder up, far shoulder down" | **with N1: intact frontier ≈ 1.6 → 2.1–2.2** `[I]`. Alone, in today's solver: 0 | none | small on top of N1 + N2 | is a turned shoulder line inside the human's "chest square" pick (T-205)? His call |
| N4 | **Stylised inward slide** 0.30 each side (beyond anatomy) | hands can overlap in a clasp (0.6 apart) with Stance-like angles; 0.3 of each upper arm sinks into the torso | reach 0 (3.21); jam unchanged | none | small (data, with N2's plumbing) | arm blocks visibly buried in the chest; not real technique |
| N5 | **Adduction exception** for the platform, −40 → −50 | a clasp gets 10° of margin | reach +0.03; jam unchanged (the far arm sits on the new limit) | none | small, plus an Architect ruling on §8 | past the anatomical clamp; more arm through the chest |
| N6 | Arm stretch +0.15 at the elbow | arms 9 % longer in arms-together poses | closing angle −2.5°; reach not measured in the pipeline | none | small | visible seam in a blocky elbow |
| N7 | **Re-fit the Block and SetReady holds to hand spacing** (Block roll ≈ −10…−15, SetReady yaw ≈ −20…−40) | block hands 3.38 → ≈ 2.1–2.4 apart; set hands 3.80 → ≈ 2.0–2.7 | none (other poses) | none | small: two pose rows and their fit rows | undoes part of T-046's angle fit; forearms pass close to the head at roll −15 |
| N8 | Roblox IKControl | n/a | n/a | n/a | n/a | rejected (§2.5) |
| N9 | Edit C0 / C1 or the rig attachments | a permanent narrower joint | as R1 for the arms only | arm meshes permanently sunk into the torso | medium | read-only under the Avatar Joint Upgrade; reset by every re-scale; rejected |

### Reshape avatars (the human's decision)

| # | option | what changes visually | platform reach and far-arm jam | avatars and hitboxes | cost | risk |
|---|---|---|---|---|---|---|
| R1 | **WidthScale 0.70–0.85 for everyone** (`Config.Avatar.Scales.WidthScale`; T-062 applies it) | every character 15–30 % narrower: joints 1.7–1.4 apart, arms hanging 2.55–2.1 apart, hips 0.85–0.7 apart; head unchanged, so it looks bigger | reach −0.03; jam unchanged. Closed platform needs 21° instead of 30°; block hold 2.49 apart at 0.70 | clothing and accessories kept and re-fitted; torso accessories narrower. Our hitboxes, height, hip height and root: unchanged | one number, then a re-fit of every pose and spec that depends on hip spacing 1.0 or the arm's 0.5 outboard offset (`ArmReach.T062`, `RunCycle.T062`, `HIP_HALF_WIDTH`, `RigFK`, foot-spacing fits) | a slimmer look for every player; the size of the re-fit; whether a value under 0.7 is honoured is undocumented (G2) |
| R2 | Rthro proportions (BodyTypeScale 1, ProportionScale 0 or 1) | taller, longer-limbed bodies: shoulders ≈ 30–31 % of height `[I]` | not run: the whole game would need re-fitting | **hip height +0.6–0.95, height 6.0–6.6**: root height, reach heights and every hitbox relation change | everything | not cosmetic; rejected for this purpose |
| R3 | Studio Avatar Settings (Custom Build, Custom Parts, Single Collider) | the same levers as R1 or forced body parts, set in Studio | as R1 | Custom Parts replaces body shapes | none in code | scripts cannot read these rules; may fight T-062's own apply (§1.3) |
| R4 | Our own `StarterCharacter` with real clavicle bones | full control of proportions and a true shoulder girdle | not computed | **players lose their avatars** unless we rebuild clothing on it | very large | rejected unless the human wants a house character |
| R5 | Wait for Advanced R15 clavicles | avatars that carry the optional bones could be animated at the clavicle | n/a | only some avatars will have them | n/a | cannot be relied on; our shoulder attachment may move under a bone on those avatars (G4) |

---

## 6. Recommendation

**Do N2 + N7 now, design N1 + N3 together with the side-receive work, hold N4 / N5 in reserve, and leave avatars alone.**

1. **N7 first** (small, certain): fit the Block and SetReady holds to hand spacing. This is where the wide shoulders show most:
   a gap between the blocker's hands wider than the ball.
2. **N2** (small): the symmetric protraction and shrug on Stance, the Receive shot and the block press. It is real technique
   ("shoulders shrugged forward"), it uses a mechanism already in the code, and it eases the closed platform by 5°.
3. **N1 + N3** (medium, with the side-receive tasks): a platform-first solve that keeps the hands together and the elbows
   straight, uses the shoulder-line tilt and turn first, and ends at an honest frontier. This is what "arms like a platform"
   means on a side ball. It does not replace the side-receive levers (shuffle, pelvis roll, one arm); it decides what the arms do
   between them.
4. **Not R1 now.** It is cheap to switch on and expensive to live with, and the numbers say it buys the look of the closed
   platform only. If, after N2 and N7, the human still finds the build too wide, R1 at 0.85 is the mild version to try in Studio
   before any re-fit.
5. **Never R2 or R4 for this.**

Why this order follows the human's rule "always prioritize real technique": the real platform is formed by the shoulder girdle
(shrug forward) and aimed by the shoulder line (tilt), not by narrow shoulders. N2 and N3 animate exactly those two things.

---

## 7. What the human must pick

1. **May the avatars be reshaped?** Narrower for everyone (WidthScale 0.70–0.85) or left as they are. *Recommended: leave them.*
2. **How "together" must the hands be?** Side by side and touching (centres 1.0–1.14 apart, what a blocky avatar can do without
   the hand blocks passing through each other) or overlapped in a clasp (0.6, blocks intersect; needs N4 or N5).
   *Recommended: touching; look at it on his own avatar first.*
3. **May the shoulder joints slide beyond anatomy?** Anatomical only (in ≤ 0.13, forward or back ≤ 0.35, up ≤ 0.1) or stylised
   (in up to 0.30). *Recommended: anatomical.*
4. **Does a turned or tilted shoulder line respect "chest square" (T-205)?** The chest block stays within 10°; only the two
   shoulder joints move. *Recommended: yes, after he sees it.*
5. **On a side ball past the intact frontier (≈ 1.6–2.2 studs), what should the arms do?** (a) stay a platform and let the
   draw-only cheat or a visible miss cover the rest, (b) split as today, (c) switch to one arm. *Recommended: (a), with (c) as
   the side-receive research's emergency option.*
6. **Block and set holds:** hands a ball's width apart or less while waiting, even though the shoulder angles then differ from
   the real-angle sheet. *Recommended: yes.*

---

## 8. Proposed tasks, rows and Studio checks

| task | rows (lune) | Studio check |
|---|---|---|
| **A. Block / SetReady re-fit (N7)** | Block hold: hand centres ≤ 2.4 apart and ≥ 1.9; forearm inner face ≥ 0.6 from the head's centre line. SetReady: hand centres 2.0–2.7 apart. Existing T-046 fit rows re-based | front view of both holds on a blocky avatar and one Rthro package; ball beside the hands for scale |
| **B. Shoulder-girdle offsets (N2)** | §8 gets a shoulder-offset clamp and `clampPose` enforces it; `mirror` flips a limb offset's X; `ArmReach.shoulderPos`, `reachSpheres` and `lean` include the pose's shoulder offset; Stance hands stay 1.0–1.14 apart with roll ≥ −27; default sim hash unchanged | Stance and Receive from the front, side and top on blocky, Rthro Normal, Rthro Slender and one layered-clothing jacket: no gap or tear at the shoulder at forward 0.35 |
| **C. Platform-first solve + asymmetric girdle (N1 + N3)** | on every in-budget ball: hand spacing within 0.15 of the Stance's, elbows ≤ 20°, forearms within 15° of parallel; platform point never past the intact frontier; girdle offsets ≤ the clamp and ≤ 12 % of it per frame at 30 / 60 / 144; row 24's count re-stated under the new rule | side balls at 1, 2 and 3 studs, waist and low: is it still a platform, and does the turned shoulder line read as "square chest"? |
| **D. Arm rig per avatar (gap G1)** | `ArmReach` takes the arm attachments read from the character, as the legs already are; the T062 table stays as the fallback | print the six arm attachments at our forced scales for blocky, Rthro Normal, Rthro Slender and a UGC body, with the Avatar Joint Upgrade on |

Out of scope here but seen in the port: at the sweet spot itself (waist height, dead centre, row 24's incoming velocity) the
platform target is 0.62 under the shoulder line at the shoulders' own depth, and the solve folds both elbows to about 134°
`[I]`. Real contacts are usually farther out (the box skin), so this may never show; worth one Studio look when task C is built.

---

## 9. Gaps and failures

- **G1. Other avatars' arm attachments are not measured.** `ArmReach.T062` is a blocky dump. Rthro and UGC bodies at our forced
  scales may put the shoulder attachment elsewhere (the 2018 tables squeeze an Rthro Normal torso X × 1.014 and arms X × 1.121,
  which is not identical to blocky). Every number here is for the blocky dump.
- **G2. Scale ranges are undocumented.** The docs give no minimum for WidthScale; I did not find a statement on clamping of
  script-set values. The avatar editor's own width range (70–100 %, from memory) is `[I]`.
- **G3. No public source on how any Roblox volleyball game poses a platform.** §3 rests on general threads.
- **G4. Advanced R15 avatars.** If a joining avatar has clavicle bones, its shoulder attachment may sit under a bone, not the
  UpperTorso `[B]`. Whether `JointWriter.parentFrame` and our offsets behave there is untested.
- **G5. Nothing here was seen in Studio.** Mesh overlap, layered clothing at a sliding shoulder and the look of a clasp on a
  blocky avatar are all guesses until looked at.
- **G6. The live solver is cold-started in the port** and falls into folded-arm minima (`our_build.md` §6). The max-X column is
  solid; the "gap ≤ 0.15" and "hands apart" columns are noisy.
- **G7. Human reference proportions** (joint spacing 19–21 % of height, arm to hand centre ≈ 38 %) are from memory of the
  Drillis and Contini ratios `[I]`; only the 0.23 biacromial figure is in the repo's biomechanics file.
- **Fetch failures.** The DevForum thread "Avatar Joint Upgrade … is now live" redirected to a maintenance page and was not read.
  The Dick's Sporting Goods platform article needs JavaScript and returned nothing. The HumanoidDescription property pages and
  the StarterPlayer page carry no descriptions. One fetch of a URL I mistyped returned nothing. Several Roblox pages were served
  as stored copies dated Sep–Dec 2026. No GDC talk was read directly (the IK Rig material is via an 80.lv interview).

---

## 10. Sources

**A: Roblox Creator Docs and other primary documentation**
- Avatar Settings: https://create.roblox.com/docs/studio/avatar-settings
- Character appearance (HumanoidDescription, applying to one or all characters): https://create.roblox.com/docs/characters/appearance
- HumanoidDescription reference: https://create.roblox.com/docs/reference/engine/classes/HumanoidDescription
- Body scale and proportions (Classic, Normal, Slender): https://create.roblox.com/docs/en-us/art/accessories/body-scale.md
- Character body specifications (15 parts, optional joints, size limits): https://create.roblox.com/docs/art/characters/specifications
- Motor6D: https://create.roblox.com/docs/reference/engine/classes/Motor6D.md
- AnimationConstraint: https://create.roblox.com/docs/reference/engine/classes/AnimationConstraint.md
- HumanoidRigDescription: https://create.roblox.com/docs/reference/engine/classes/HumanoidRigDescription
- Adaptive Animation: https://create.roblox.com/docs/en-us/characters/adaptive-animation
- Inverse Kinematics (IKControl): https://create.roblox.com/docs/animation/inverse-kinematics
- Convert games from R6 Only to R15 Only: https://create.roblox.com/docs/characters/r6-only-to-r15-only
- StarterPlayer reference: https://create.roblox.com/docs/reference/engine/classes/StarterPlayer

**B: Roblox staff posts and established practitioners**
- Introducing Avatar Settings (BloxSoMeta, 21 Jul 2025): https://devforum.roblox.com/t/introducing-avatar-settings-more-control-for-developers-better-expression-for-players/3828640
- [Action Required] Advancing Avatars on Roblox (yungzrk, 27 Mar 2026): https://devforum.roblox.com/t/action-required-advancing-avatars-on-roblox/4541689
- R15 Character Scaling (TheGamer101, 15 Nov 2016): https://devforum.roblox.com/t/r15-character-scaling/30642
- New Body Type & Proportion Sliders for Humanoid (Joshua_Falken, 29 Jan 2018): https://devforum.roblox.com/t/new-body-type-proportion-sliders-for-humanoid/85863
- Rthro Scaling Specification (MaximumADHD, 2018, updated 2019): https://devforum.roblox.com/t/rthro-scaling-specification/199611
- Unreal Engine, Hand IK Retargeting: https://dev.epicgames.com/documentation/en-us/unreal-engine/animation-blueprint-hand-ik-retargeting-in-unreal-engine
- Unreal Engine, Retargeting Operation Stack: https://dev.epicgames.com/documentation/en-us/unreal-engine/retargeting-operation-stack-in-unreal-engine-5-8
- A. Bereznyak on IK Rig (80.lv, 21 Apr 2016): https://80.lv/articles/how-ubisoft-revolutionises-animation-in-games
- P. Lang, Character Animation in "Dead and Buried" (2 May 2017): https://developers.meta.com/horizon/blog/developer-perspectives-character-animation-in-dead-and-buried/
- C. W. Wallin, partner passing fundamentals (Art of Coaching Volleyball): https://www.theartofcoachingvolleyball.com/partner-passing-fundamentals-for-beginning-players/

**C: general**
- Physiopedia, Sternoclavicular Joint (ranges of motion): https://physio-pedia.com/Sternoclavicular_Joint
- ApplyDescription x Avatar Scale Settings (R_obotz, Aug 2026): https://devforum.roblox.com/t/applydescription-x-avatar-scale-settings/4809711
- Default Humanoid Scaling Code (Feb 2026): https://devforum.roblox.com/t/default-humanoid-scaling-code/4326725
- Help with IKControl for hands (Dec 2025): https://devforum.roblox.com/t/help-with-ikcontrol-for-hands/4200324
- Avatar Joint Upgrade and IKControl limits (Aug 2026): https://devforum.roblox.com/t/avatar-joint-upgrade-causes-ikcontrol-limbs-to-become-incorrectly-restricted-by-generated-ballsocketconstraint-limits/4817993
- "Disconnecting" joints in R15 rigs for animations (Aug 2025): https://devforum.roblox.com/t/disconnecting-joints-in-r15-rigs-for-animations/3891289
- How to make player hold tool with both hands (Jan 2022): https://devforum.roblox.com/t/how-to-make-player-hold-tool-with-both-hands/1632084

**Repo**
- `docs/research/library/side-receive/our_build.md` §1, §2.2, §2.4, §4, §6; `side-receive/technique.md` §2.4;
  `side-receive/biomechanics.md:300`; `docs/research/library/RECEIVE_CONTACT.md:54`; `ANIM_BALL_CONTROL.md:9`;
  `docs/ANIMATION_RESEARCH.md` §8 and line 221.
- `src/shared/ArmReach.luau:46–61, 109–111, 208–332, 607–643`; `src/shared/PoseMath.luau:86, 190–216, 911–918, 1005–1023`;
  `src/shared/JointWriter.luau:1–16`; `src/client/Controllers/BodyAnimator.luau:472–473, 539–557, 1339`;
  `src/server/Services/AvatarService.luau:45–112`; `src/shared/Config.luau:1870, 1938–1941, 2129–2141, 2176–2187, 2425–2435, 3382–3391`.
