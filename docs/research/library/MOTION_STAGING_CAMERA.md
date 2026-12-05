# R2: Staging the character for the camera and for other players

Inputs: `Config.Camera`, `CameraMath`, `Anim.Poses`, BodyAnimator / CharacterController, captures t078-backview-6 and a139.
**UNVERIFIED** = computed here, not yet captured.

## 1. Our camera, measured
Camera position = focus (root + 2, ≈ 4.95 studs above the floor if root ≈ 2.95) + rot(yaw, pitch)·(1.5, 0, 12). FOV 70° vertical.
At 1080p: f = 540 / tan 35° = **771 px**. Projections are UNVERIFIED.
- The **head top always sits at screen-centre height**. The body is centred **96 px left of the crosshair**.
- A raised right hand lands at x ≈ 940, and a 1-stud arm is 64 px wide. **Spike-contact, set and block arms cover the crosshair.**
- Body 327 px tall at pitch 0; at −30 the legs foreshorten and the back dominates.
- **Pitch above ~25° (high sets):** the camera ray hits the floor and is pulled in, to 9.4 studs at +30 and 6.5 at +45. The camera
  sits low, and the feet leave the screen.

## 2. Principles
- **Staging:** an idea "completely and unmistakably clear". Game poses must "look great from all angles", "cheating is out of the
  question", and exaggeration matters most "when the camera might be further away"
  ([Cooper, *Game Anim*](https://www.gamedeveloper.com/production/the-12-principles-of-animation-in-video-games)).
  "You lose camera control … make every possible shot work"; "clearly show what will happen next before it happens"
  ([80.lv](https://80.lv/articles/studying-game-animation-principles/)).
- **Silhouette:** TF2 classes are identified "at a variety of distances and viewpoints", "even … only in silhouette"
  ([Mitchell 2007](https://www.cs.princeton.edu/courses/archive/fall07/cos597B/papers/mitchell-team-fortress.pdf)).
- **Cheats need a private view:** Overwatch's separate first-person animations break when seen from third person
  ([Inven](https://www.invenglobal.com/articles/1187/how-overwatchs-first-person-animation-breathed-life-into-heroes),
  [GDC 2017](https://www.gdcvault.com/play/1024319/)); Guilty Gear Xrd cheats every frame to one fixed camera
  ([Motomura](https://www.ggxrd.com/Motomura_Junya_GuiltyGearXrd.pdf)). We have neither.
- **Reaction:** one clear stimulus takes ~265 ms (16 frames at 60 fps) to react to. A 19-frame move is reactable when its tell is
  strong. "If the first 20 frames has very little movement … impossible to react" ([Infil](https://ki.infil.net/reaction.html)).
- **Sports cameras:** soccer and basketball use the broadcast side view; hockey, Madden and batting sit behind the player
  ([Game Developer](https://gamedeveloper.com/design/approaching-camera-angles-in-sports-games)). Spike Volleyball has a side camera
  and a net-facing camera ([Operation Sports](https://www.operationsports.com/spike-volleyball-interview)). In Roblox volleyball a
  spike goes "where your character and your camera are facing" ([Escapist](https://escapistmagazine.com/how-to-spike-haikyuu-legends)),
  so **body facing is the aim tell**. Roblox's shift lock reportedly offsets the camera 1.75 studs
  ([DevForum, unconfirmed](https://devforum.roblox.com/t/how-do-i-change-shiftlocks-camera-offset/1384467)).

## 3. What each viewer needs
**Own character, from behind and above.** Front-to-back motion lies along the view axis and becomes foreshortening; sideways
motion (abduction, roll, weight shift) reads 1:1. At pitch −15 a trunk leaning 50° keeps cos(35°) = 82 % of its length, so the lean
barely reads. Front-to-back motion reads only when its end point leaves the torso outline (a hand above the head, a sole kicked up).

**Opponents, from the front.** Hitters are 20–45 studs from the back row, above the eye line (against the sky). Tells: facing
(aim), cock size (power), block width.
- **Replication:** remotes draw your hold from `NetPose` / `NetPoseCharge` (sent ≤ every 0.1 s, charge rounded to 0.1). The remote
  spike *swing* starts from the touch broadcast, arriving with the ball, **so the cock is the only pre-contact tell**, ≥ 0.1 s plus
  latency late. A tap spike held under 0.1 s may never show its cock remotely (UNVERIFIED).
- T-173's bot facing cue leads contact by 0.15–0.25 s, under the reaction time: a read, not something to react to.

**Teammates, side-on.** The sagittal poses were fitted for this view; it is the friendliest.

## 4. Cheats: fine and broken
Every client animates every character itself (BodyAnimator is cosmetic), so a cheat *can* differ per viewer.
- **Fine for all viewers:** extra Root lean and height, splay, overshoot and longer holds on keys, ≤ 0.15-stud Motor6D separation
  against clipping, the head on the line of action.
- **Fine for the local player only:** camera kick, smears, *magnitude* boosts (never a direction). Needs an Architect decision:
  your view would differ from replays and from other players.
- **Broken:** one-camera deformations, limbs through the body, visible joint gaps. On remotes, any change to facing, hitting-arm
  side, timing, or anything encoding aim or power: turning a remote hitter's chest toward the viewer makes the tell a lie.

## 5. Distance
Size in px = 771 · S / d (1080p, FOV 70). For a phone (~390 pt tall), multiply by 0.36.

| d | body 5.09 | 1-stud limb | 0.3 hand | phone body |
|---|---|---|---|---|
| 12 (own) | 327 | 64 | 19 | 118 |
| 20 | 196 | 39 | 12 | 71 |
| 30 | 131 | 26 | 8 | 47 |
| 40 | 98 | 19 | 6 | 35 |
| 60 | 65 | 13 | 4 | 24 |

Rule (ours): an opponent tell must move the silhouette **≥ 1 stud**. That is 19–26 px at 30–40 studs.
A hand on a 2.5-stud arm moves 2·2.5·sin(θ/2), so θ must be **≥ ~23°**. Wrist flicks and tweaks of ≤ 15° are invisible across
the net.

## 6. Our build (UNVERIFIED until §8)
- **Run** (`RunCycle` 0, so Roblox's run is live; pass-2/3 keys measured): at pitch −15 the front leg (65° forward) projects **17 %**
  of its length and the back leg (88° back) **29 %**, so the 90°+ spread nearly vanishes. `HipSplay` 12° gives **21 %** sideways
  (≈ 27 px per leg): **from the gameplay camera, splay reads as much as the spread or more.** Pass 2's `BackArmCross` −30 lays the
  back arm across the back, the one place the camera sees it. No side-to-side weight shift.
- **Spike cock** (chest turned 63°: Root −38 + Waist −25): from behind, t078's cock is a compact blob. The off arm (pitch 161,
  roll 20) hides behind the head, knees −80 / −107 fold the legs into the trunk, the hitting arm points at the camera. From the
  front it reads; the constant 63° offset is learnable. Bot `AimTurn` (≤ 15°) changes shoulder width ~0.35 stud (≈ 9 px at 30): weak.
- **Spike contact:** the arm covers the crosshair for ~0.1 s. Acceptable.
- **Set:** `SetReady`'s wide elbows (roll 35) are our best-reading pose. The back-set arch is invisible from behind.
- **Receive:** the camera-to-hands sight line crosses the back at ~3.8 studs, inside the torso (2.6–4.6): **the platform is hidden
  from our own camera**; only the dip and leg push read.
- **Block:** `roll` 8 leaves a **0.5-stud** gap between the arms (13 px at 30 studs). Arms and head merge into one pillar, and the
  block's width is unreadable. Your own block arms cover the crosshair, which is where the attacker is.
- **Forward dive:** a flat 5-stud body projects 5·sin 15 ≈ 1.3 studs ("dropped"); the kicked sole is the cue. Side dives read.
- **Hitbox visuals** are on for *every* character (`Debug.ShowHitboxes`) and cover silhouettes (a139, t078).

## 7. Pose changes (Config; verify with §8)
| action | change | why |
|---|---|---|
| Run | pass 3, then `HipSplay` 12 → 15 (add cos(roll) to `drop`), `FrontArmOut` 25 → 30; new key: Root roll ±4° toward the stance leg | sideways is what reads from behind |
| SpikeCocked | `LeftShoulder.roll` 20 → 35; `LeftKnee` −80 → −55 | off arm clears the head; the legs show below the trunk |
| Remote spike | if the swing arrives with no cock seen, start it from the `SpikeCocked` key (small code) | opponents always see a wind-up |
| Block | `Shoulders.roll` 8 → 18 (gap 1.24 studs, 32 px at 30) | width reads; MOTION_POSE rule 6 says 15–25 |
| BackSetExtend | `Neck` 25 → 35, `Waist` 10 → 15 | the head tips behind the shoulder line, front and back |
| ReceiveEnd | Root offset (0, −0.08, −0.15) → (0, 0.05, −0.3) | a visible up-and-forward push |
| DiveContact | `RightHip` −14.5 → −25 (check A-068's exception) | the kick rises above the body line from behind |

## 8. Capture protocol (each held extreme, plus game speed)
Setup: black-fill silhouettes; hitboxes, VFX and smear off; 1920×1080, FOV 70; knobs read back.

Views: (1) **own**, the real `Camera` at pitch −30, 0, +30; (2) **opponent near**, front, 8 studs; (3) **opponent far**, front,
30 and 45 studs, eye 5, subject at jump apex; (4) **teammate**, side ±90°, 15 studs; (5) **diagonals** ±45° front and back, 20 studs;
(6) **remote**, a second client with ~100 ms incoming replication lag (UNVERIFIED Studio setting).

**Pass when:** (a) a blind reader names all six actions from views 1 and 3; (b) ≥ 3 limbs clear of the torso in views 1 and 4;
(c) every opponent tell moves the view-3 silhouette ≥ 1 stud; (d) own limbs cover the crosshair ≤ 0.1 s per action, except at
spike contact; (e) in view 6 the cock shows before the ball leaves; (f) the body stays ≥ 35 pt at 40 studs on a phone.

## 9. Camera tweaks: **the human's call (camera feel)**
- `ShoulderRight` 1.5 → **2.0–2.5**. Each stud moves the body 64 px; at 2.5 the raised right arm clears the crosshair by ~50 px.
- **Decouple the orbit from the aim above +20° of pitch.** The aim keeps pitching while the camera stays ≥ 2 studs high and ≥ 9 back,
  so high sets keep the body framed.
- **Hitbox visuals:** your own only in matches; everyone's in practice.
- Keep FOV and distance: your own body is 327 px; opponent distance is the court's (T-063).
