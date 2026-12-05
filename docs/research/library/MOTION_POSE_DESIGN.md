# Motion and pose design: why our run reads less exaggerated, and pass 3

> **Part 2: complete character-positioning research (Dec 4 evening, the human asked for complete research).** Three companion notes go with this one:
> - [MOTION_WEIGHT_BALANCE.md](MOTION_WEIGHT_BALANCE.md): weight, balance, centre of mass and momentum.
> - [MOTION_ROOT_FEET_SPACING.md](MOTION_ROOT_FEET_SPACING.md): hip height, foot placement, sliding, stride and spacing.
> - [MOTION_STAGING_CAMERA.md](MOTION_STAGING_CAMERA.md): staging for our camera and for opponents.
>
> All their numbers come from offline models of our rig and camera, and none is verified in Studio yet.
>
> **Combined findings, most important first:**
> 1. **The run's front foot skates.** The lowest sole is pinned to the floor every frame, so through each hold it slides about 6 studs at about 27 studs/s, faster than the body.
> 2. **The run bobs about 12 % of body height.** The hips sink 0.63 stud through each hold; the clip's bob is under 3 %. A swinging straight leg also pops the hips up about 1 stud in the 33 ms snap.
> 3. **From the gameplay camera (behind and above), front-to-back limb swing almost vanishes,** because only 17–29 % of the leg length shows. Sideways splay reads as much or more, so splay matters more than reach for our own view.
> 4. **Landings push the feet 0.22 stud into the floor,** and every landing is the same size. Grounded one-shots (receive, set) slide the feet 0.10–0.15 stud.
> 5. **No lean on starts, stops or turns,** and no drag on the arms.
> 6. **Staging problems:**
>    - the spike wind-up reads as a blob from behind;
>    - the receive platform is hidden behind our own torso;
>    - the block's arm gap is too narrow to read across the court;
>    - other players may never see a quick spike's wind-up.
>
> **Resolved conflict:** pass 3 keeps the stronger start lean (−55) but eases the end of the hold to **−46** (the weight note), as the clip does. That and the new hip curve (Bob) together cut the bob.
>
> **Tasks:** T-180 (run pass 3, merged), T-181 (landings and grounded weight), T-182 (acceleration lean and drag), T-183 (staging fixes). The capture protocol is in handbook 08.


Inputs: `coord/coder/captures/r191-1-clip-vs-ours-pass2.jpg` (read from 2× gridded crops), `docs/research/clips/runcycle-30fps.jpg`,
`Config.Anim.Run` (pass-2 keys), `shared/RunCycle.luau`, STATUS-A R-191, ANIMATION_RESEARCH §8. The rig is **R15** (BodyAnimator
skips non-R15 rigs). The run keys set knees and elbows to 0 to give the R6 look.

## 1. Measured gap (image angles, ±10°; ours cross-checked against A's joint projection in STATUS-A R-191)

| pair | torso lean, clip / ours | head-centre height ÷ hip height (from lowest foot), clip / ours | leg spread, clip / ours | arm spread, clip / ours | limbs clear of torso (gaps), clip / ours | knees |
|---|---|---|---|---|---|---|
| f1 | ~50 / ~52 (ours mostly hidden behind near arm) | ~2.1 / ~1.8 | ~92 / ~109 | ~160 / ~160 | 4 / 2 | 0 / 0 |
| f5 | ~47 / ~53 | ~2.9 / ~1.8 | ~155 / ~128 | ~165 / ~160 | 4 / 2 | 0 / 0 |
| f9 | ~40 / ~52 | ~2.7 / ~2.7 | ~110 / ~110 | ~165 / ~165, back arm ~40 % length | 4 / 1–2 | 0 / 0 |
| f13 | ~36 / ~53 | ~2.7 / ~2.7 | ~145 / ~128 | ~160 / ~160, back arm foreshortened | 4 / 1–2 | 0 / 0 |

What the numbers say, honestly:
- **The torso angle does not support "tilted further down".** Ours leans as much as the clip, or more (f9 and f13). The perceived tilt
  comes from two things. At the hold end (f5), our hips sit high, because our front leg reaches 42° and the clip's ~61°, and a straight
  leg sets hip height. Our torso is also invisible: the near arm (R15 arm, about 2.5 studs vs R6's 2) covers it, so no diagonal
  head-to-hip line of action shows. In the clip a dark torso block runs diagonally between head and hips in every frame.
- **The spread is about 20–27° narrower at each hold end** (f5, f13); the hold-start frames match.
- **"Limbs further out" is real but out of plane.** The clip's arms show their end faces, so they point partly toward or away from the
  camera (roughly 10–25° of splay, low confidence). Each limb has sky or floor between it and the torso. Our limbs move only in the
  sagittal plane (hip roll 0, front arm roll 0), and the back arm is rolled *inward* 30° (`BackArmCross`), so it tucks behind the back.
- **The cameras differ in height, not only in yaw.** In the clip the horizon crosses the character's hips; in ours it crosses the head
  (h 3.6 studs). Where the horizon cuts the subject doesn't change under cropping, so the clip's eye is at about hip height (~1.5–2
  studs), not above the shoulder as STATUS-A R-191 inferred. Our capture looks down ~15°. In-plane, that changes angles by only ≤3–5°.
  It does change what overlaps: from above, the head tops the silhouette and the near arm lies over the torso. If the clip's yaw is
  45–60° off the running line rather than 78°, its true sagittal angles are 3–10° larger than its image angles
  (tan true = tan image ÷ sin yaw).
  A low camera "couldn't show what the clip shows" with our pose. That is evidence the clip's pose has splay ours lacks.

## 2. Why ours is less exaggerated (ranked)

1. **No abduction, plus an inward back-arm cross.** Every limb sits in one plane, so the silhouette has no negative space and the
   limbs stack over the torso. The in-game camera sits behind the player, and from there sagittal spread almost vanishes; only
   lateral splay reads. No joint limit causes this: §8 allows shoulder roll out to +180 and hip roll to +50.
2. **The fit matched angles, not silhouettes, from a mismatched camera, and stopped at pass 2.** R-191's acceptance bar ("can't tell
   apart") wasn't met. The front leg is still 19° short at f5, and the hold drift is linear while the clip reaches early.
3. **R15 parts.** The near arm is larger. The front foot is levelled flat (`FrontAnkle` −25 → −57), so a planted "boot" ends a
   leg that should read as a straight flying stick. Segment seams add visual weight.
4. **Floor constraints.** `RunCycle.drop` puts the lowest sole corner exactly on the floor and FloorGuard only raises the Root. With
   straight legs, the only way to lower the hips is a wider front reach.
5. **Head up.** `Neck` +22/+24 lifts the head off the line of action, so it perches on top of the silhouette.
6. **Joint limits: not binding.** BackHip −31/−35 sits inside the run's −40, the shoulders are well inside §8, and Root is
   unclamped. Knees aren't a cause either: they are keyed 0.

## 3. Principles (sources)

- **Exaggeration and solid drawing.** Push past reality while keeping a believable structure. These are two of Thomas and Johnston's
  12 principles ([Wikipedia summary](https://en.wikipedia.org/wiki/Twelve_basic_principles_of_animation)). Jonathan Cooper, *Game Anim*:
  "real life never looks real enough". Poses must "look great from all angles", and stretch can be faked "by extending limbs in poses"
  where an engine can't scale bones ([Game Developer excerpt](https://www.gamedeveloper.com/production/the-12-principles-of-animation-in-video-games)).
- **Pose-to-pose keys define a run.** Richard Williams' *The Animator's Survival Kit* builds runs from contact and extreme keys plus
  breakdowns. The extreme carries the character ([book](https://en.wikipedia.org/wiki/The_Animator%27s_Survival_Kit); also published as
  the mini-guide *Runs, Jumps and Skips*).
- **Silhouette, line of action, negative space.** These are the visual basics of a pose ([CG Channel, posing
  pt. 2](https://www.cgchannel.com/2010/07/tutorial-posing-and-body-language-part-2/)). Animators push the silhouette and line of action
  "to be better than the reference" and make "limbs and the body more distinguishable"
  ([AnimSchool](https://blog.animschool.edu/tag/line-of-action/)). In Valve's TF2 paper, players must read characters "at a variety of
  distances and viewpoints", and its characters are checked in silhouette alone
  ([Mitchell et al., NPAR 2007](https://www.cs.princeton.edu/courses/archive/fall07/cos597B/papers/mitchell-team-fortress.pdf)).
- **Anime in 3D: cheat per key, for the camera.** In Guilty Gear Xrd's GDC 2015 talk the animators pose every frame as a key and use scale
  animation "to exaggerate perspective". Their rule is "expressiveness over accuracy" ([Motomura slides](https://www.ggxrd.com/Motomura_Junya_GuiltyGearXrd.pdf),
  [GDC Vault](https://gdcvault.com/play/1022031/GuiltyGearXrd-s-Art-Style-The)). Overwatch's animators accepted poses that look broken
  from other angles and stretched limbs for impact ([Inven Global on the GDC 2017 talk](https://www.invenglobal.com/articles/1187/how-overwatchs-first-person-animation-breathed-life-into-heroes)).
- **Holds and smears.** Limited animation holds drawings ([Wikipedia](https://en.wikipedia.org/wiki/Limited_animation)). Smear frames
  carry fast transitions ([Wikipedia](https://en.wikipedia.org/wiki/Smear_frame)). So the exaggeration must live in the *held* extreme,
  and the 1-frame snap does the motion.
- **Blocky Roblox rigs.** Roblox animators advise exaggerating and even "breaking" (detaching) limbs to make blocky R6 bodies feel alive
  ([DevForum](https://devforum.roblox.com/t/advice-for-positoning-r6-limbs-while-animating/1533251)). Rigid parts can't squash, so
  exaggerate through the **Root** (lean and height, unclamped), **abduction** (which clears limbs off the torso and avoids clipping),
  **overshoot on the held key**, and the smear VFX. Motor6D `Transform` offsets can also separate a limb slightly
  ([Motor6D](https://create.roblox.com/docs/reference/engine/classes/Motor6D)).

## 4. Pass 3, exaggeration (Config `Anim.Run`; Start / End)

| key | now | pass 3 | why |
|---|---|---|---|
| Lean | −50 / −48 | **−55 / −53** | more tilt; back leg reaches flat inside −40 |
| Waist | 0 / −3 | **−6 / −8** | chest curls over: head lower, a C-shaped line of action |
| Neck | 24 / 22 | **14 / 12** (TUNE 10–20) | head rides the line of action instead of perching on top |
| FrontHip | 75 / 105 | **92 / 118** | front leg 37° → 65° in the world: wider spread, lower hips (matches f5's ~61°) |
| BackHip | −31 / −35 | **−33 / −37** | back leg ~88–90° (flat), still inside HipExtendMin −40 |
| FrontShoulder | 130 / 125 | **148 / 143** | keeps the front arm ~85° forward after the extra trunk pitch |
| BackShoulder | −45 / −42 | **−45 / −45** | back arm ~105° behind, a little above horizontal like the clip |
| BackArmCross | −30 / −28 | **+20 / +22** | out, not in: the arm clears the back and shows full length |
| FrontAnkle | −25 / −57 | **−20 / −45** | stop levelling exactly; heel-first front foot, less "boot" |
| BackAnkle | −20 / −15 | **−50 / −50** | pointed foot extends the trailing-leg line (§8 floor −60) |

New key fields (small code change in `RunCycle.keyPose` and `KEY_FIELDS`):
- `FrontArmOut` = front shoulder roll **+20 / +25**.
- `HipSplay` = roll on both hips **+12 / +12**.

All stay inside §8 (shoulder roll 0…180, hip roll −30…+50). `RunCycle.drop` ignores roll. At 12° that floats the feet only
1.75 × (1 − cos 12°) ≈ 0.04 stud. Above 15°, add cos(roll) to `drop`.

Structure, optional: ease-out the hold drift so the front leg reaches early, like the clip.

**Joint limits:** none needs to change. Only a trailing leg past ~90° in the world would need HipExtendMin below −40. If wanted, −45 for
the run only is safe, because the Root lean already supplies most of the angle. Keep §8's global −30.

**Fit procedure for pass 3:** capture three views, with knobs read back:
- the clip camera (eye at hip height, horizon through the hips);
- the side view;
- the gameplay camera (behind and above).

Accept on a silhouette overlay (filled black), negative-space count and hip height, not on an angle table.

**Open for the human:** thinner arms via Avatar scales would also unhide the torso. That is an art call, so raise it as a question.

## 5. Rules for every future pose (spike, set, dive, block, run)

1. **Silhouette test.** Fill the character black and check it from the gameplay camera and from the side. The action must read, and in
   every held extreme at least three of the four limbs stand clear of the torso.
2. **Line of action.** One clear line or C-curve from the head through the hips to the driving limb. The head sits *on* that line.
3. **Splay, don't stack.** Give the limbs 10–25° of abduction in held extremes. No limb crosses the torso in the main camera unless the
   cross is the action (a follow-through).
4. **Exaggerate the held key, not the transition.** Push the dominant joints by **+15–25 %** of reference for locomotion, **+25–40 %**
   for contact and apex poses (spike cock, block apex, dive extension), and ~+10 % for ready or idle. Hold the extreme; smear the 1–2
   frame snap.
5. **Exaggeration budget order.** Use Root lean and height first (unclamped), then abduction or roll (wide §8 room), then pitch within
   §8. A limit exception comes last, scoped to one pose in Config (like `HipExtendMin`), never global.
6. **Per pose:**
   - spike: deep back arch, arm fully cocked within the cocking exception, the off arm splayed high;
   - set: elbows abducted wide, so there is negative space under the arms;
   - dive: body flat via Root, reach past the head, back leg kicked;
   - block: arms straight up and rolled out 15–25°, legs ≥1.7 apart (T-056).
7. **Check readability in motion.** Every pose is judged at game speed with stepping on, from the gameplay camera, before its numbers are
   accepted.
