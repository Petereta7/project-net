# Out of reach: what real players do beyond the lunge, and what our body should do

Research 2 of 4 (`PROMPT.md` in this folder), Dec 5–6 2026. One agent: technique (web), our Dive audit (code and
captures), rig feasibility (the Python port of the rig). It builds on `../SIDE_RECEIVE.md`, `../side-receive/*.md`,
`../ANIM_DEFENSE_ATHLETIC.md` and `../receive-contact/volleyball_mechanics.md` §4, and does not repeat them.

**How to read it**
- Source codes such as `[VC-dive]` are reference links; every URL is in the sources table (§7) with a grade.
- **Grades:** **A** federation, peer-reviewed, or an elite coach in their own words. **B** established coaching site, or
  an elite coach paraphrased. **C** general sites.
- **[I]** marks my inference or geometry. **Gap** means not found; nothing is filled in.
- **H** = body height. Our rig is 5.089 studs tall, so 1 H = 5.09 studs for trunk and arm distances
  (`../side-receive/our_build.md` §1). Our legs are short (hip height 0.39 H against a human 0.53 H), so leg-driven
  distances are given from the rig itself, not scaled.
- **x** = the ball's sideways distance from the platform sweet-spot line at the touch, in studs. **Hips X** = how far
  the drawn pelvis sits sideways from the root.
- **Rig numbers** are from the scratchpad port (`rig.py`, validated again today: it reproduces the Stance ankles and
  row 24's 2 / 20 / 50 of 243). New scripts are in the scratchpad folder `oor/` (`rigid.py`, `reach3.py`,
  `onearm.py`, `hips.py`, `gaps.py`). They are offline and `[I]` until a lune row confirms them.
- Quotes are as the fetch tool returned them. Several cards were returned as close paraphrase, not verbatim; those are
  written without quote marks.

---

## 0. Key findings

1. **Real players have three different answers to "beyond the lunge", and which one they use depends on time and
   height, not on distance alone.**
   - **Time, ball above the knees:** move the feet (step-shuffle 1–2 m, crossover and square off, run-through) and pass
     with **two arms** `[WEVZA]` `[HB2]` `[FIVB1]`.
   - **No time, ball above the knees:** lunge or double push with two arms as far as that goes, then **one arm**
     `[VC-pur]` `[VC-roll]` `[TOPV]`.
   - **Low ball:** go to the floor: knee drop, shin dig, sprawl (two arms if possible), dive, and the pancake as the
     last resort (one hand) `[FIVB-post]` `[VC-dive]` `[VC-pan]` `[HB2]`.
2. **Two arms is the stated first choice everywhere; one arm is "a last resort".** "Play the ball only with one hand as
   a last resort" `[FIVB-post]` `[FIVB2]`; the hands come together for a two-hand dig if possible `[VC-dive]`; "always
   try to use two hands and stay on their feet whenever possible" `[ANDERTON]`; "It's also better to be on your feet
   than on the floor" (Russ Rose, `[HB2]`).
3. **Floor techniques are for low balls.** Sprawl, dive and pancake put the contact between the floor and about knee
   height. The out-of-reach contacts T-207 measured are **chest to head high** (ball 0.85–1.76 studs above the root on
   the serve receives, median +1.23 overall; STATUS-C.md:1187–1188), and T-206 found **no Low contacts at all**
   (STATUS-C.md:1059). So a sprawl or dive look would be the wrong technique for the measured band.
4. **The measured "quarter out of reach" is made by our bot planner.** `BotBrain.receiveRoot` moves a bot sideways only
   as far as it takes to put the ball inside the box with `ReceiveBoxMargin` 0.4 to spare (BotBrain.luau:1146–1147,
   1159, 1182: `math.clamp(0, aLo, aHi)`; Config.luau:818). That leaves the ball 4.6 + 0.9375 − 0.4 = **5.14 studs**
   to the bot's side. T-207's Outside group is 33 of 34 at |side| 5.11–5.5, 30 of them serve receives
   (STATUS-C.md:1187). A real passer with a second of flight gets behind the ball; our bots stop at the edge of the
   box by design. No human-player logs exist, so how often people do it is a **gap**.
5. **Real planted two-arm reach is about 0.65–0.75 H `[I]`; our box's side skin is at 1.09 H.** The receive box
   (5.54 studs to the side) lets a standing player take a ball a full body height away. No real two-arm posture
   covers that without the body travelling.
6. **With a rigid, joined platform our two-arm reach is hips X + about 0.5 at waist height, not 3.2 `[I]`.** The 3.0–3.2
   in `our_build.md` is the reach of today's per-hand solve, the "grabbing" look T-208 removes. On our rig a platform
   with the hands joined sits on the chest's midline, so the out-of-reach band starts near x 1.5–1.9, and T-208's
   1.5-stud shuffle then covers to about x 3.6–4.1 with the cheat (§5.1). One arm reaches hips X + 2.2–3.4.
7. **Our Dive is a correct one-hand pancake played 5× faster than its reference and used for every ball height.**
   Real technique uses the pancake only at the floor; above it the contact is two arms, or a one-arm fist or forearm
   in the air (§4).

---

## 1. The emergency techniques

Each entry: when it is used, the sequence, the contact, the reach, the recovery. Reach numbers in H are `[I]` unless a
source is named; **no source measures the reach of any of these techniques** (§8).

### 1.1 Double push (two arms, on the feet)

- **When:** a ball "a couple feet to the side of a player", "nearly shoulder-height", hit hard enough that falling to a
  knee would leave the platform "below the plane of attack" `[TRIN-dp]` (B). A waist-high, softer ball can be dug on
  the way down to a knee instead.
- **Sequence:** lateral lunge; first push off the back (far) foot moves the centre of mass toward the ball; second push
  off the bent front (near) leg "extends her platform under the ball"; the front knee "doesn't fall to the ground"
  `[TRIN-5]` (B). The FIVB poster has the same idea for a forward move: the near leg "becomes the '2nd' to push if
  extra distance is needed" `[FIVB-post]` (A).
- **Contact:** two arms. It is the extension of "2 Arms, 2 Feet", which Trinsey calls "the most common digging move"
  `[TRIN-5]`.
- **Reach:** "a couple feet" at shoulder height is about 0.6 m, about **0.33 H** (`[I]` conversion). At waist height
  `[I]` lunge range plus about 0.1–0.2 H: **0.75–0.9 H**.
- **Recovery:** the player stays up or lands on the stomach after the second push `[TRIN-5]`. The error to avoid is the
  "backfoot swivel": no first push, the back knee drops, the body twists and the arms wave at the ball `[TRIN-dp]`.

### 1.2 Knee drop, collapse dig, shin dig (two arms, low, close)

- **When:** a hard ball lower than the waist that is "not far enough in front for a 'traditional' floor move" (double
  knee down), or to either side but "not far enough" for one (shin dig) (Oldenburg, `[HB2]`, A). "If the ball is coming
  quickly, it's crucial to drop quickly to get your platform under the ball" (Jim Stone, `[STONE-low]`, B).
- **Sequence:** collapse onto the knees, hips drop, torso stays upright ("maintain an upright torso"
  `[STONE-col]`); "Fall to both knees when possible to keep hips squared to target" `[HB2]`. Shin dig: angle to the
  side, facing the attacker, one shin slides on the floor while the other knee touches down, finish in double knee
  down `[HB2]`. Ball in front: "Drop down to one knee and slide the forearms along the floor to scoop the ball up"
  `[HB2]`. Dunning: "Long step forward with lead foot", "Lower the hips and passing platform", "Drag the back foot
  behind in a forward knee drop" `[HB2]`.
- **Contact:** two arms, platform under the ball.
- **Reach:** no more sideways than the lunge; it buys **height (lower)**, not distance `[I]`.
- **Recovery:** fastest of the floor moves; the "half roll" for lateral digs "can help the player get lower and rise
  more quickly" `[HB2]`. Forman is against two-knee slides "in any situation" and prefers one knee, "basically a lunge
  lead step" `[FORMAN-rt]` (B). So coaches disagree on two knees.

### 1.3 Sprawl / extension (two arms if possible, low, ends on the floor)

- **When:** a low ball in front or to the side that a step and lunge will not reach: tips, short attacks,
  deflections `[MIRET-def]` `[VXL1]`. Russ Rose lists "Lateral extension", "Sprawl", "Rolls – shoulder and barrel",
  "Pancakes", "Diving" as the floor skills `[HB2]`.
- **Sequence:** big low step toward the ball, "head in front of your feet", the front leg lands "with knee outside the
  body" (McGuyre, `[MCGUYRE]`, B); drive through the front leg into a low lunge, chest forward, hips low, continue
  down to the floor with the platform kept together `[IMG]` (B, summary only); the arms play the ball, then the body
  lays out and slides on the chest. FIVB two-armed forward version: forward step, "forceful push off", the foot leaves
  the floor and "both arms are moving forward to play the ball"; "Form the platform and contact the ball just above the
  wrists", "using the angle of the arms, not arm swing"; then "Extend your entire body forward and slide on your
  chest" `[FIVB-post]` (A).
- **Contact:** "The ball is contacted with both arms" `[FIVB-post]`; "try to play the ball with a 2 arm dig not an 1 arm
  dig" `[FLO]` (C); one arm at full stretch `[VXL1]` (C).
- **Reach `[I]`:** the push foot stays near its plant and the body lays out from it. Near foot about 0.34–0.57 H from
  the start line after a lunge step (lunge 0.6–0.85 H wide from a 0.52 H stance, `../side-receive/biomechanics.md`
  rows 11, 13, 16); laid-out body from that foot about 0.5 H (leg) + 0.29 H (trunk) + 0.29 H (shoulder to forearm
  contact). Contact about **1.1–1.5 H** from the start line, at floor-to-shin height only. One arm adds about 0.1 H
  more (§1.6).
- **Recovery:** "bring the knees under the body" `[VXL1]`; get up with both hands `[VC-pan]`. No source times it.

### 1.4 Dive (flight; two arms preferred)

- **When:** the defender "cannot get to the ball with a step or two" `[LA84]` (B, p. 138); "dive should be used as a
  last resort to keep the ball alive" `[SETV]` (B). Taught only after the low position is mastered `[FIVB1]` (p. 71).
- **Sequence** (`[VC-dive]` A, `[FIVB2]` A §10.1.4, `[LA84]` pp. 138–139, `[SETV]`):
  1. Step toward the ball by pushing off one foot; no back step first. Lower the centre of gravity: front knee bends,
     chest comes down.
  2. Push forward off the front leg and extend the body; aim to be horizontal. One arm extends toward the ball; both
     hands together if possible.
  3. Contact, eyes on the ball. One-hand version: the hand comes under the ball, open or a fist with the thumb on top;
     curling the wrist lifts the ball.
  4. The feet leave the floor. The hands reach the floor first and absorb. "The first contact point of the torso
     should be on the upper chest, then the rest of the torso touches down"; thighs last. Chest, then belly, then hips
     (do not hit the hips first).
  5. "Keep your chin up throughout the dive to avoid injury." Arch the back slightly.
  6. The hands push back so the body slides and does not stop abruptly. Bend and lift the knees as you slide; "land
     like an airplane".
  - FIVB Level II, men: push off the left leg, the right hand plays the ball, the left hand takes the body weight,
    both legs swing up. Women: the left hand plays, the right leg swings up for balance `[FIVB2]`.
- **Contact:** two hands "if possible" `[VC-dive]` `[LA84]`; "usually try to play the ball with both hands"
  `[FIVB2]`; one hand "as a last resort".
- **Reach:** 3 m forward dive in **1.21 s** against a 3 m dash in 1.33 s; 6 m in 1.87 s against 1.94 s (women;
  `[FIVB1]` p. 71, A). 3 m is about **1.65 H** `[I]`.
- **Recovery:** "watch the arc of the dig you just made and then prepare to get up" `[FIVB-post]`; a push-up back to
  base `[SETV]`. Mark Lebedew: the classic dive plays the ball "above the ground"; "Controlling the ball while 'flying'
  is also difficult" `[LEBEDEW]` (A).

### 1.5 Pancake (one hand flat on the floor)

- **When:** the ball is about to hit the floor and nothing else reaches. Launiere (Utah) calls it "a last resort" that
  gives about six to 12 inches more extension than the roll `[LAUNIERE]` (B). Lebedew argues it became the default
  and that "attempting a pancake ensures the failure to defend the ball" when the ball could be played above the
  floor `[LEBEDEW]`.
- **Sequence** `[VC-pan]` (A): steps 1–2 as the basic dive. From a very low position push forward off the front leg
  (the feet may or may not leave the floor; the leg push is the point). The reach hand slides wide open on the
  floor; the other hand controls the fall and absorbs it by pushing backward. Eyes on the ball until it hits the
  hand. Slide on the chest or stomach with the reach arm extended forward, chin up. Get up using both hands.
- **Contact:** one hand, palm down, the ball bounces off the back of the hand.
- **Reach `[I]`:** shoulder to fingertip 0.44 H against shoulder to fist about 0.38 H: **+0.06 H** on the one-arm
  reach. Launiere's 15–30 cm is 0.08–0.16 H at 1.85 m.
- **Recovery:** both hands under, push up `[VC-pan]`.

### 1.6 One-arm dig, J-stroke, extension roll

- **When:** balls far from the body with no time to get there on two feet; pursuit of a deflection. The Volleyball
  Canada pursuit card names a jump, a dive with one hand or a fall to the floor as the contact options and has no
  two-arm option at all `[VC-pur]` (A). The roll card is a one-arm skill `[VC-roll]` (A). FIVB Top Volley: a dig is
  "well balanced with both hands" or "with only one", ending in "a sideways fall, a forward slide, rolling or
  diving" `[TOPV]` (A, p. 30).
- **Sequence, roll** (`[VC-roll]`, `[VI-def]` A, `[LA84]` pp. 136–138):
  1. Step toward the ball with the foot nearest it, push with the far foot, lower the centre of gravity.
  2. One arm extends toward the ball; contact under the ball on the forearm or the fist, thumb up; wrist flexion helps
     lift it. The other hand may go to the floor.
  3. The contact arm leads the fall. The outside of the knee, then the thigh, then the hip take the weight ("not the
     kneecap"). The side of the body lands (around the lat), the contact arm stays extended, the head is up. The
     error is tucking or bending that elbow.
  4. Roll over the shoulder and back; the knee comes to the chest; a hand slows the rotation.
  5. Both feet and both hands push up; back to ready.
- **Pursuit detail:** the platform faces the middle of the court; the shoulder farther from the court is slightly
  lifted and wraps around the ball; follow through to the middle of the court, then roll or dive `[VC-pur]`.
- **J-stroke:** "Scoop under the ball by bending elbows; wrists and thumbs go to forehead", which Flick-Williams calls
  a "Debatable skill" `[HB2]`.
- **Reach `[I]`:** sideways from the sternum a joined platform sits about 0.13–0.18 H out
  (`../side-receive/biomechanics.md` §5). One straight arm reaches half the shoulder width (0.115 H) plus the arm:
  0.29 H to the forearm contact, 0.38 H to the fist. That is 0.40–0.50 H, so **one arm adds about 0.25–0.35 H**
  (0.45–0.65 m at 1.85 m) at the same body position.
- **Recovery:** the roll exists to get up fast and unhurt: "the roll is a powerful injury prevention tool"
  `[AOC-roll]` (B); 3 m on a 45° diagonal takes 1.30 s rolling against 1.51 s with shuffle steps and 1.42 s with a
  cross step `[FIVB1]` (p. 73). But rolls are rare: §1.9.
- **A dissenting voice:** "Forget everything you learned about 2 hands/arms being better than 1"; train each hand
  alone; stay on your feet as long as you can (Houk clinic notes, `[HOUK]`, C).

### 1.7 Step-shuffle, crossover, run-through (two arms, the body travels)

- Already in `../side-receive/technique.md` §1: one step about 1 m, step-shuffle 1–2 m, crossover and square off
  beyond about three steps.
- **Run-through:** contact on the move, feet not set. It "is for balls you need to chase down, not for balls you can
  relatively easily get under"; "Why add in the extra variable if you don't need to?" `[FORMAN-rt]` (B). Mattox's
  run-through drill: release, run to a tip, stay on the feet, "get the dig up high by swinging the arms"
  `[MATTOX-rt]` (B). Miret: elite defenders' "feet are never really stopped during the play" `[MIRET-def]` (B).
  Against that, for hard-driven balls: "Your feet should be stopped on contact" (Flick-Williams), and Jim Stone: "I
  always thought the worse defenders were the players who were diving, rolling or throwing their bodies all over the
  court"; the best "make one move to the ball" `[USAV-5def]` (A).
- **Reach:** whatever the time allows. A tip is in the air about 1.20 s and a player can move 3.5 m in that time
  `[FIVB1]` (p. 103, A): about 1.9 H. Receivers actually move 0.57 ± 0.43 m sideways on serves `[PAULO]` (A): mean
  0.31 H, mean + 1 SD 0.55 H, mean + 2 SD 0.78 H `[I]`.

### 1.8 Side slide and half roll

- "Side slide" for lateral digs "to cushion the landing and get more length"; "half roll" to "get lower and rise more
  quickly" (Oldenburg, `[HB2]`). Afonso's fall types include a lateral lunge followed by a lateral slide `[AFONSO]`.
- No sequence beyond that was found. **Gap.**

### 1.9 How often each is used (elite data)

| What | Number | Who | Source | Grade |
|---|---|---|---|---|
| Ball actions that include a fall of any kind | **9.1 %** (778 of 8,549) | women, 2012 Olympics, 7 matches | `[AFONSO]` | A |
| Ball actions with a shoulder roll | **0.6 %** (48) | same | `[AFONSO]` | A |
| Plays with at least one roll | about 3.9 % | same | `[AFONSO]` | A |
| Emergency pursuit ("running, sprawling, diving") | "usually about 20 percent of normal defense" | a coach's estimate | Mardini, `[HB2]` | B |
| Most common dig | "2 Arms, 2 Feet" (no number) | elite women | `[TRIN-5]` | B |
| Serve receptions passed behind the ball / outside the body line or opened | 69 % / 31 % | 3,255 receptions, 2019 women's WCh | `[MIRET]` | B |
| Receptions where the passer fell or had one knee down | 5 % (52 % midline, 43 % angled) | elite, unspecified | Majstorovic via `[FORMAN-study]` | C |
| Unblocked spikes touched / dug well enough to counterattack | 42 % / 14 % | 477 spikes, 2011 men's World Cup | `[YOSHIDA]` | B (abstract) |
| Beach digs made in motion / after motion / at ready position | men 43.6 / 13.2 / 20.8 %; women 46.8 / 20.1 / 13.8 % of defended attacks | 655 / 717 actions | `[KOCH]` | A, **beach proxy** |

- **One-arm against two-arm contact counts: not found for indoor or beach.** Scouting systems do code posture: the
  German federation's codebook marks a reception outside the stand base area (L / R), below the knees or falling
  forward (W) and overhead (O) `[DVV]`, but no study reporting those frequencies was reachable. **Gap.**
- Afonso's conclusion on rolls: teach them, but let them emerge in ordinary drills; more than 5 minutes a session is
  unreasonable `[AFONSO]`.

### 1.10 Landing and injury

- **No kinematic or force study of a volleyball dive or sprawl landing was found. Gap.**
- One pilot (n = 1 player, 1.78 m, 8 trials): an "extension roll" to retrieve a ball after a 3 m run took **0.52 s**
  for the execution phase with the centre of gravity moving 1.98 (units garbled in the table, metres by context),
  against 0.32 s and 1.22 for a kick `[SHEK]` (A, pilot).
- Epidemiology: concussions were almost 20 % of time-loss injuries in NCAA volleyball, with "blocking and digging the
  most common mechanism"; finger and thumb injuries are the most common upper-limb injury and the commonest injury in
  liberos `[YOUNG]` (A). FIVB Level II ties low-back injury to the low digging posture `[FIVB2]`.
- Coaching safety cues agree: chin up; hands and forearms absorb first ("Injuries can occur if the hands and forearms
  are not used to absorb the fall" `[FIVB-post]`); never land on knees and elbows `[FLO]`; the outside of the knee,
  not the kneecap `[LA84]`.

---

## 2. Reach ladder

Sideways reach from where the player starts, measured to the contact point. "Real" columns are a human; "×5.09" is
that reach on a player of our character's height.

| # | Technique | Arms | Ball height | Real reach (H) | ×5.09 (studs) | Time needed | Recovery | Basis |
|---|---|---|---|---|---|---|---|---|
| 1 | Platform only, feet and hips still | 2 | knee–shoulder | 0.13–0.18 | 0.7–0.9 | inside reaction time | none | `[I]` biomechanics.md §5 |
| 2 | Hip shift, feet planted | 2 | knee–chest | 0.3–0.5 | 1.5–2.5 | about 0.2–0.3 s `[I]` | none | `[I]` same |
| 3 | One lateral lunge step | 2 | floor–waist | 0.5–0.65 | 2.5–3.3 | about 0.5–0.6 s `[I]` (reaction 0.24–0.25 s + step; lunge braking 0.18–0.22 s) | push back, about 0.3 s `[I]` | `[I]`; badminton proxies A |
| 4 | Sport-depth lunge | 2 | floor–waist | 0.65–0.75 | 3.3–3.8 | as 3 | slower | `[I]` |
| 5 | Double push | 2 | waist–shoulder | 0.75–0.9 at waist `[I]`; about 0.33 at shoulder height ("a couple feet") | 3.8–4.6; 1.7 | about 0.6–0.8 s `[I]` | on the feet or onto the stomach | `[TRIN-dp]` B |
| 6 | Knee drop / shin dig | 2 | floor–knee | as 2–3 (buys depth, not width) | 1.5–3.3 | fastest floor move; a 0.55 m hip drop is 0.33 s of free fall `[I]` | half roll or stand, fast | `[HB2]` A |
| 7 | Step-shuffle, 1–3 steps | 2 | knee–shoulder | 0.55–1.1 (1–2 m) | 2.8–5.6 | about 0.3 s onset + 0.5–1.0 s (3 m shuffle 1.51 s) | already on the feet | `[WEVZA]` `[FIVB1]` A |
| 8 | Crossover, square off | 2 | knee–shoulder | > 1.1 | > 5.6 | 3 m in 1.42 s | on the feet | `[FIVB1]` A |
| 9 | Run-through | 2 (or 1) | knee–shoulder | to about 1.9 (3.5 m in a 1.2 s tip) | to 9.7 | the ball's flight time | 1–3 steps to stop | `[FIVB1]` p. 103 A |
| 10 | One-arm reach or stab, on the feet | 1 | floor–above the head | technique 3–5 **+ 0.25–0.35** | + 1.3–1.8 | as the footwork under it | as the footwork | `[I]`; `[VC-pur]` A |
| 11 | Sprawl / extension | 2 if possible | floor–shin | 1.1–1.5 | 5.6–7.6 | about 0.6–0.9 s `[I]` (lunge stance 0.57–0.78 s; extension roll 0.52 s after a run) | prone; get up with both hands; not timed | `[I]`; `[FIVB-post]` A |
| 12 | Extension roll / side slide | 1 | floor–knee | as 11 + about 0.1 | + 0.5 | as 11 | the roll is the quick get-up | `[VC-roll]` A |
| 13 | Dive (flight) | 2 if possible, else 1 | floor–knee | about 1.65 (3 m) | 8.4 | 1.21 s for 3 m | prone, push up | `[FIVB1]` p. 71 A |
| 14 | Pancake | 1 hand | on the floor | 13 or 11 + 0.06–0.16 | + 0.3–0.8 | as 13 | both hands, push up | `[VC-pan]` A, `[LAUNIERE]` B |

**The same ladder on our rig (studs, `[I]` port).** Reach = hips X + the offset in the table. First number: the ball
is on the forearms (gap ≤ 0.15). Second: with the 0.5 draw-only cheat (gap ≤ 0.65).

| Ball height (centre above the floor) | Low (1.8) | Waist (3.2) | Chest (4.2) | High (4.8) |
|---|---|---|---|---|
| Hips X in today's lunge | 1.05 | 1.05 | 0.41 | 0.12 |
| Today's per-hand arms, max platform X ("grabbing") | 3.10 | 3.21 | 2.53 | 2.13 |
| Offset, rigid two arms, lean toward the ball allowed | 0.64 / 1.35 | 0.48 / 1.08 | 1.41 / 2.21 | 1.43 / 2.18 |
| Offset, rigid two arms, shoulders level or ball-side up | 0.14 / 0.64 | 0.14 / 0.64 | 0.14 / 0.64 | 0.14 / 0.64 |
| Offset, one arm, forearm contact | 2.76 / 3.36 | 3.04 / 3.55 | 2.65 / 3.23 | 2.19 / 2.90 |
| Offset, one arm, fist contact | 3.20 / 3.77 | 3.42 / 3.91 | 3.06 / 3.61 | 2.71 / 3.34 |
| **Rigid two-arm reach, today's lunge** | 1.69 / 2.40 | 1.53 / 2.13 | 1.82 / 2.62 | 1.55 / 2.30 |
| **+ shuffle 1.5** (T-208; high cap re-based) | 3.19 / 3.90 | 3.03 / 3.63 | 3.32 / 4.12 | 3.05 / 3.80 |
| **+ travel 3.0** | 4.69 / 5.40 | 4.53 / 5.13 | 4.82 / 5.62 | 4.55 / 5.30 |
| **One arm (forearm), lunge + shuffle 1.5** | 5.31 / 5.91 | 5.59 / 6.10 | 4.56 / 5.14 | 3.81 / 4.52 |

The box's side skin is at x 5.54 (6.23 with the Zone ×1.15 multiplier).

---

## 3. Plainly: how much of the band can real two-arm technique cover?

The band as asked: side 3.2 → 5.5 studs at waist height, which is **0.63 → 1.08 H**.

1. **Without the body travelling: almost none of it.** A real planted two-arm reach tops out near 0.65–0.75 H `[I]`,
   3.3–3.8 studs: the first 0.1–0.6 of the band's 2.3 studs, and only at waist height or below. At chest and head
   height, where the measured contacts are, a joined platform cannot go up and out; the double push gives about
   0.33 H (1.7 studs) at shoulder height `[TRIN-dp]`. Sprawl, dive and pancake do reach 1.1–1.65 H, but only for
   balls between the floor and the shin, and T-206 saw none.
2. **With the body travelling: all of it, when there is time.** A ball 0.6–1.1 H to the side with about a second of
   flight is the textbook "1–2 m: step-shuffle, lateral reception" case `[WEVZA]`, or a crossover and square-off, or a
   run-through. That is real two-arm technique for **30 of the 34** measured contacts (serve receives; 88 %), but the
   passer's body ends 0.6–0.95 H from where it started. On our rig that is hips X of **3.1–4.5 studs** with the
   cheat, 3.9–5.1 on the forearms (x 5.3–5.54, rigid platform). T-208's shuffle gives hips X 2.55 at waist: it covers
   to about **x 3.6 at waist and 4.1 at chest** with the cheat, and leaves **1.1–1.6 studs showing at x 5.3 after the
   cheat** (waist 1.1, chest 1.3, high 1.6). A travel cap of 3.0 puts the whole Zone-1 band within 0.45 after the
   cheat at every height.
3. **One arm is what real players do in three cases:**
   - **A hard-driven ball beyond lunge range**, when there is no time to move the feet (a spike arrives in about
     0.25–0.35 s). In the measured band that is at most **4 of 34** (2 off blocks, 2 spikes).
   - **Pursuit**: a deflection going away or behind `[VC-pur]`.
   - **At the end of a dive, roll or pancake**, for a low ball at full stretch `[VC-roll]` `[VC-pan]`.

   It is not what a real passer does on a float serve a body height to the side at chest height. There the real
   options are feet first, then a drop-step side pass or an overhead pass with the hands
   (`../side-receive/technique.md` §3.3).
4. **So the honest reading:** real two-arm technique covers the band only by doing something our receive cannot do
   for free, which is move the body 3–4.5 studs. The band exists because the box is wider than a planted human reach
   (1.09 H against 0.65–0.75 H) and because bots stop at its edge (§0 finding 4).
5. **A warning on the band's lower edge `[I]`:** 3.2 is today's per-hand reach. With the rigid joined platform T-208
   specifies, the forearms reach hips X + 0.48 at waist: x 1.5 with today's lunge, 3.0 with the 1.5 shuffle. The
   out-of-reach band under T-208's own rules therefore starts near x 1.5–1.9 unless the hips travel further. Without
   any travel the rigid platform is 2.85 (waist) to 3.58 (high) from the ball at x 5.3, against 2.09 to 3.26 today.

---

## 4. Our Dive against real technique

Sources for "real": `[VC-dive]`, `[VC-pan]`, `[FIVB-post]`, `[FIVB2]`, `[LA84]`, `[SETV]`. "Ours" is read from the
code and from `coord/coder/captures/t106-dive-live-vs-reference.png` and `t106-live-joints.txt` (the only dive
captures in the folder). Note: `Config.Dive.Distance` is **21**, not 14 (Config.luau:302, T-129).

| Phase | Real technique | Ours (file:line) | Verdict | Fix (visual unless marked) |
|---|---|---|---|---|
| When | A last resort for a ball a step or two will not reach; low ball | Its own key (Q), any time on the ground with stamina (CharacterController.luau:375–391) | Fine: the player chooses | none |
| Direction | Step toward the ball, pushing off one foot; no back step | `DiveMath.direction(MoveDirection, look)`; the root turns to it (CharacterController.luau:396, 404) | Matches (a forward dive toward where the player steers) | none |
| Start low | Dive from a very low position; diving from a high position is an error | HipHeight × 0.6 on the first frame (CharacterController.luau:402; Config.luau:2090); `DiveLunge` Root pitch −73 at 0.10 s (Config.luau:2481–2497) | Matches in shape. The drop is instant, with no anticipation frame | covered by ANIM_DEFENSE_ATHLETIC §3 |
| Step and push | Front knee bends, chest down, then a forceful push off that leg; the body aims at horizontal | `DiveLunge` LeftHip 88 / LeftKnee −45 (step leg), `DivePushOff` Root −102.5, arms 122 / 148.5 (Config.luau:2481–2514); keys at 0.10 / 0.17 (Config.luau:2092–2093) | Pose matches (push leg left, reach arm right = FIVB men's sequence). **The root is already moving at its peak**: quad-out lunge, 120 studs/s at t = 0, 10.3 of 21 studs covered by the Lunge key (DiveMath.luau:18–30) | none in the pose; the velocity curve is GAMEPLAY. Read it as an anime dash and smear the step leg |
| Speed and distance | 3 m in 1.21 s (about 1.4 H/s); a standing dive covers about 1.5–1.7 H `[I]` | 21 studs = 4.1 H in 0.35 s = 11.8 H/s (Config.luau:302–303) | About 8× real speed and 2.5× real distance. Stylised by the human's pick (T-129) | GAMEPLAY, not proposed |
| Clock | Read → chest landing took 1.54 s in the human's reference clip | The same keys in 0.32 s (Config.luau:2086–2102) | 4.8× faster than the reference; each pose shows for 1–2 frames at 30 fps | ANIM_DEFENSE_ATHLETIC §3's ContactHold |
| Contact: which technique | **Two arms first** ("The ball is contacted with both arms"; "one hand as a last resort"). One arm: fist or open hand under the ball, in the air, wrist curl. **Pancake only when the ball is at the floor** | Always the one-hand pancake: `DiveContact` reach hand "flat on the floor ahead of the head" (Config.luau:2472–2480, 2532–2548), whatever the ball's height. The dive box takes ball centres from the floor to about 2.6 studs up `[I]` (root part at 2.2 while diving; box centre 1.5 below it, 2 tall, plus the ball radius; Config.luau:309–316, TouchMath.luau:700–712) | **Mismatch.** A ball resting on the hand has its centre about 1.6 up; the box digs balls up to about 1.0 stud higher than that while the hand lies on the floor `[I]`. This is the receive's "pose is not where the ball is" problem again | Three contact variants picked by the ball's height at the touch: **floor** (ball centre ≤ about 1.6): today's pancake. **Low** (1.6–2.6), ball near the dive line: two-arm forward dive, platform ahead of the head, contact above the wrists, then both hands to the floor. **Low and wide of the line**: one arm, fist or forearm under the ball, thumb up. Pose only; the box, timing and pop stay |
| Contact: the hand | Hand wide open, flat on the floor; the ball hits the back of the hand | Reach hand tip 0.50 above the floor at Contact, 0.52 at Land, 0.64 at Slide, 0.47 at KickPeak; wrist 0.66–0.75 (t106-live-joints.txt:9–12) | **Check in Studio**: a flat hand has its tip at about half the hand's thickness. If the hand part is thinner than about 0.9 the hand is floating `[I]` | Refit RightShoulder / RightWrist at `DiveContact`…`DiveKickPeak` with `tools/dive_pancake_fit` on the hand's underside |
| Contact: timing | The hand is under the ball when it arrives | The Contact key is at 0.25 s on the dive's own clock (Config.luau:2095); the box is live from 0 to 0.55–0.65 s (Config.luau:303, 319–320) | The pose is not tied to the ball. T-207: handing the box entry to the layer takes dives from 68 % to 100 % within 0.5 (STATUS-C.md:1163) | T-202 item 10 / part 2c already own this |
| Support arm | The other hand controls the fall and absorbs it by pushing backward | `DiveContact` LeftShoulder 70 / roll 45, LeftElbow 80 → `DiveLand` 12.5 / 78 → `DiveSlide` −8.5 (Config.luau:2536–2538, 2553–2555, 2570–2572) | Matches | none |
| Landing order | Hands, then upper chest, then belly, then thighs; never hips first; chin up; back arched | Chest at Land (0.32 s) with the hips still 1.87 up; hips down to 1.03 at Slide and 0.76 at KickPeak (t106-live-joints.txt:10–12). Neck pitch 45–53 through every key (Config.luau:2484–2586) | Matches: chest, then hips; chin up | none |
| Slide | The hands push back so the body slides and does not stop abruptly; too slow a dive cannot slide | The root has 0.15 stud left to travel when the chest lands (lunge offset 20.85 of 21 at 0.32 s) and stops at 0.35 s (DiveMath.luau:18–21; CharacterController.luau:420–431). `DiveSlide` and `DiveKickPeak` play on a stopped root | **Mismatch**: there is no slide; the body lands and is still | Visual-only option: a cosmetic Root offset of about 0.6–1.0 stud forward, eased out from Land to KickPeak and taken back during the get-up, so the drawn body slides while the root stays. Or accept it |
| Legs in the slide | Bend and lift the knees as you slide; both legs swing up (men), one leg for balance (women). Volleyball Canada notes that boys often kick their legs up, and asks for more leg push instead | One-leg "scorpion": RightHip −36 → −52.5 under the −55 exception, LeftKnee −35 → −65 (Config.luau:2566–2599; PoseMath.luau:115) | Real, at the showy end. Hip extension of 52° is past anatomy (about 20–30°) by the A-068 exception | Keep (the human's reference clip) |
| Recovery | Get up using both hands; watch the dig, then get up | `DiveHandsUnder` (both hands under the shoulders) → `DivePush` (knees under) → Ready over the last 0.3 s; 0.4 s of drift before it (Config.luau:2099–2101, 2617–2641; PoseMath.luau:1060–1076) | Sequence matches. No source times a real get-up; 0.3 s is fast | ANIM_DEFENSE_ATHLETIC §3 already proposes 0.4 |
| Which side | Reach with the arm on the ball's side | Mirrored when the ball is left of the dive line (PoseMath.luau:1081–1083; BodyAnimator.luau:791–792) | Matches | none |
| Lateral balls | Lateral lunge, one arm, side of the body lands, slide or roll | None: every dive is a forward dive along the dive direction | Acceptable: the player aims the dive; a roll is used on 0.6 % of real ball actions | none |

**Summary of the audit:** the body sequence of our pancake is right. Three things are off against real technique: it
is the only contact (two-arm and in-the-air one-arm contacts are missing), the body does not slide, and the hand's
height on the floor needs a Studio check. Speed and distance are stylised gameplay.

---

## 5. Design for the receive's out-of-reach band

Rules that bound it (unchanged): cosmetic only. A receive stays a receive on the server. The root, the receive box,
the touch timing, the pass and the real ball never change. The drawn body may leave the root for a moment, as
T-208's shuffle does.

### 5.1 What the rig can draw (`[I]`, port)

- **A joined platform sits on the chest's midline.** The arms are equal and both nearly straight, so the joined hands
  can only be in the plane halfway between the shoulders. All sideways reach is the chest's position plus what
  tilting the chest swings the platform.
- **Joining the hands is at the rig's limit.** Our shoulder joints are 2.0 apart and the upper-arm parts sit 0.5
  further out, so the hands hang 3.0 apart. Hands 0.12 apart with elbows at 170° needs shoulder roll at its −40
  limit and yaw −64; the forearms then form a **98° V** (elbows 1.40 apart, wrists 0.26 apart, platform point 1.14
  from the shoulder line). T-208's row "forearms parallel within 10°" cannot be met with the hands joined. The Stance
  today holds the hands 1.14 apart. This belongs to the rig-shoulders research; it is noted here because it sets
  every number below.
- **Which tilt reaches.** Leaning the trunk toward the ball (ball-side shoulder **down**, Waist roll at ±40) moves
  the chest 0.88 toward the ball. That is what gives the offsets 0.48–1.43 in §2. The real-technique tilt
  (ball-side shoulder **up**) moves the chest away from the ball on our rig, because the roll pivots at the waist,
  and gives **no** sideways offset (0.14 = the tolerance). By the port's sign convention today's zone key
  (`WaistLeft` roll +30, Config.luau:1839) lowers the ball-side shoulder, which is the lean, not the tilt. This is
  the check `../SIDE_RECEIVE.md` §2 asked for; it needs a lune row because the port's roll sign is validated only
  through row 24.
- **So on our rig the two real cues pull apart:** "ball-side shoulder up" costs 0.3–1.3 studs of reach against
  "lean toward the ball". Real players get both because the lean comes from the legs and pelvis and the tilt from
  the shoulder girdle, which our rig does not have. `[I]` Recommendation: take the lean from the pelvis and hips
  (hips X; a pelvis roll of 12° with the near hip down adds 0.3 at waist and 0.7 at chest in the port, about 0 at
  low and high), keep the Waist roll small, and let the platform's face do the aiming.
- **Reach formula used below:** reach = hips X + offset(height) from the second table in §2.

### 5.2 Hips X needed for the measured band

Ball at x 5.3 (the middle of T-207's 5.11–5.5; add 0.24 for the skin at 5.54):

| To get the ball… | Low | Waist | Chest | High |
|---|---|---|---|---|
| on two rigid arms (≤ 0.15) | 4.66 | 4.82 | 3.89 | 3.87 |
| on two rigid arms with the 0.5 cheat | 3.95 | 4.22 | 3.09 | 3.12 |
| within 0.5 after the cheat (gap ≤ 1.0), two arms | 3.25 | 3.69 | 2.72 | 2.75 |
| on one forearm with the cheat | 1.94 | 1.75 | 2.07 | 2.40 |
| on a fist with the cheat | 1.53 | 1.39 | 1.69 | 1.96 |

Today's lunge gives hips X 1.05 (0.41 at chest height, 0.12 at high: the A-197 cap, which must be re-based for any
of this). T-208's shuffle adds 1.5.

Rigid two-arm gap at x 5.3 before the cheat, by travel: none 2.83 / 2.85 / 3.29 / 3.58 (Low / Waist / Chest / High);
1.5: 1.50 / 1.57 / 1.79 / 2.09; 3.0: 0.59 / 0.77 / 0.36 / 0.65. At the skin (5.54) with 3.0: 0.72 / 0.93 / 0.57 /
0.87.

### 5.3 The design, per distance and height

`T` is the time from the layer's commit to the contact. `D` is the travel of the drawn pelvis beyond the lunge's own
hip shift. Bands are for the rigid two-arm platform with the cheat; x limits are waist / chest.

| Band | x (waist / chest) | Time | Look (real technique) | D | Arms | Gap left after the cheat |
|---|---|---|---|---|---|---|
| 0 | ≤ 2.1 / 2.6 | any | Lunge, platform tilt (T-208 items 1–3) | 0 | 2 | 0 |
| 1 | ≤ 3.6 / 4.1 | T ≥ 0.4 s | **Step-shuffle** (T-208 item 4): ball-side foot, far foot closes, ball-side foot | ≤ 1.5 | 2 | 0 |
| 2a | to the skin, 5.54 | T ≥ 0.6 s | **Run-through**: two travelling steps, then the lunge; the pass is made moving, outside shoulder up, platform facing back to the target `[VC-pur]`; one or two braking steps after | ≤ 3.0 | 2 | ≤ 0.45 at the skin (waist 0.43, chest 0.07) |
| 2b | beyond band 1 | T < 0.6 s (hard-driven, deflection) | **Extension**: lunge, the far foot lets go and trails, near arm alone on the fist or forearm, far arm back for balance; push back off the near leg | ≤ 1.0 | **1** (only if the human picks it) | at the skin: waist 0; chest 0.5 (fist) to 0.9 (forearm); high 1.1 to 1.5 |
| 2c | beyond band 1 | any | **Hands together, gap shows** (T-208 item 7 as written) | 0 beyond band 1 | 2 | 1.1–1.6 at x 5.3 |
| Low, wide | any x past band 0, ball centre ≤ about 2.0 up | any | **Knee-down lunge / shin dig**: the near shin slides, platform scooped low, hips drop to about 0.9; it stands back up inside the release. Not a sprawl | as its band | 2 | as its band |
| High, wide | ball ≥ about 4.8 up | T ≥ 0.4 s | **Drop step** and pass beside the body (T-208 item 5), with the same travel rules | as its band | 2 | reach is hips X + 1.43 |

- **Band 2 is the pick for the human** (§6): 2a, 2b or 2c, or 2a with 2b for the no-time balls.
- **No floor look on a receive.** A sprawl, dive or pancake is the wrong technique for these heights (§0 finding 3),
  and a receive has no busy time: the player can move the instant after the touch. No source times a real get-up
  from prone; our own Dive allows 0.8 s for it (Config.luau:304). A prone body would be dragged across the floor by
  a root moving at 16 studs/s. The floor stays with the Dive action.
- **Travel speed.** A real shuffle is about 2 m/s (3 m in 1.51 s `[FIVB1]`), about 5.5–6 studs/s at our height `[I]`;
  `HipSpeed` allows 12 (Config.luau:1768). D 1.5 takes 0.25 s at 6 studs/s; D 3.0 takes 0.5 s, so with the stop
  0.1 s before contact it must start at `tc − 0.6`, which is exactly `ZoneLead` (Config.luau:1765). Band 2a therefore
  needs the commit no later than ZoneLead and a stable prediction; if the contact re-picks late it must fall back to
  2c, not rush.
- **Steps.** Our legs allow about 1.27 studs of spread per leg at the 50° limit, so one step-close pair moves the
  body about 1.2–1.5. D 3.0 by shuffle would be five foot plants in 0.5 s, which reads as a scramble. That is why
  band 2a is two longer travelling steps and a lunge. A true crossover needs the pelvis turned toward the run
  (`../side-receive/our_build.md` §4b): band 2a needs a pelvis yaw of about 30–45° with the Waist counter-turned so
  the chest stays within 10–20° of the root. This relaxes T-205's "chest square" for this band only, under the
  "real technique first" rule; the human should see it.

### 5.4 What breaks

| What | Band 1 (D ≤ 1.5) | Band 2a (D ≤ 3.0) | Band 2b (one arm) |
|---|---|---|---|
| **Feet** | Step sequence with planted feet (T-208's rows) | Two travelling steps plus braking steps; the base ankles are root-relative, so any root motion during the layer drags "planted" feet, twice as far | The far foot leaves its pin: it must lift or drag visibly, not skate |
| **Return** | 1.5 studs back inside `BodyRelease` 0.35 s is 4.3 studs/s of skate unless stepped (Config.luau:1827) | 3.0 studs is 8.6 studs/s unless stepped; a stepped return at 6 studs/s takes 0.5 s, the length of the whole Receive one-shot (Config.luau:2767–2783) | Push back off the near leg: 0.35 s |
| **Recovery against busy time** | A receive locks nothing. If the player runs at 16 studs/s the instant after the touch, the body is still 1.5 from the root | Same, 3.0 from the root: the body visibly chases or snaps. Needs a hand-off to locomotion (blend the offset out over the first run steps) | Small |
| **Hitbox no longer under the body** | Body 1.5 off the box centre, inside the 9.2-wide box | Body 3.0 off the centre: its far shoulder is at the box's edge. The hitbox visualiser, the PERFECT ring and the camera focus stay on the root | Body stays on the root |
| **Other bodies and the court** | Low risk | A body drawn 3 studs from its root can overlap a teammate, the net or the wall. D must be clamped by the net wall (the dive already does this with `Court.lungeTowardWall`) and by the nearest teammate's root | None |
| **Balance** | A translated stance is balanced by construction; a RigBalance row on the layer is still owed | The moving contact is off-balance by design (a run-through); the Balance row needs a "moving" exemption | One arm out with the far foot off the floor puts the centre of mass over the near foot: check ≤ 0.2 past the near ankle `[I]` |
| **Rules it touches** | none | T-205 chest square (pelvis turn); A-197 high cap (re-base) | "Hands together" |
| **Remote players and replay** | As T-208 | Every client draws the offset from its own prediction; a late re-pick shows as a 3-stud pop on some screens and not others. The replay has no body layer at all | As T-208 |

### 5.5 Rows and Studio checks (for whoever builds it)

- Rigid-platform reach row on the T062 legs: offsets of §2's table within ± 0.1 at Low / Waist / Chest / High, for
  both tilt signs. This also settles the Waist-roll sign question.
- Hand-join row: with the hands ≤ 0.15 apart, report the elbow angle and the forearm V; fail if a spec asks for a V
  under 90°.
- Travel rows at 30 / 60 / 144 fps: the planted foot moves ≤ 0.03 between steps; the body stops ≥ 0.1 s before
  contact; D is 0 when the commit comes later than `tc − (D / 6 + 0.1)`; D is clamped by the net wall and teammates.
- Return row: after the touch with the root (a) still, (b) running away at 16, (c) running toward the ball: no foot
  skates more than 0.1 per frame at 60 fps and the body is back on the root within 0.5 s (a), 0.6 s (b, c).
- High-cap re-base row: with shifted feet the high hip shift equals the unshifted one.
- T-206's tool re-run with the rigid solve, with and without each band, reported by height.
- Studio: the 10 balls plus x 4.5 / 5.0 / 5.5 at waist and at chest (root + 1.2), a serve (T about 1 s) and a
  spike-speed ball (T about 0.3 s); side, game and top views; with / without for 2a, 2b and 2c.
- Dive (separate task): the hand-on-floor check; the three contact variants by ball height; the cosmetic slide.

---

## 6. The trade-off for the human

Where the ball is a body height to the side and chest high, real technique has no "stand there with your hands
together" answer. Each option gives up one thing he has asked for.

| Option | What it looks like | Real technique? | What it costs |
|---|---|---|---|
| **A. Hands together, the body goes to the ball** (bands 1 + 2a, travel up to 3.0) | The passer takes two quick steps and passes on the move with a joined platform, then steps back | **Yes** for serves and free balls: 30 of the 34 measured contacts | The drawn body is up to 3 studs (0.6 of its height) away from the hitbox, ring and camera focus for about a second; the hips turn 30–45° on the widest balls; the return can look like rubber-banding when the player runs off at once |
| **B. Hands together to 1.5, then one arm** (bands 1 + 2b) | A lunge and a one-arm stab with the fist or forearm | **Only** for hard-driven balls, deflections and pursuit: 4 of the 34. On a float serve it is a look a coach would correct | Breaks "hands together" on about a quarter of bot receives today; with time it is 0–0.4 short at chest height and 0.6–1.0 short at head height at the box edge, more without time |
| **C. Hands together always, the gap shows** (band 2c, T-208 as written) | A full two-arm reach that stops short; the ball turns in the air 1.1–1.6 studs from the arms | The **pose** is real; the **contact** is not | The visible miss on about a quarter of receives that started all this |
| **D. Fix the cause** (outside this research's scope; gameplay, his call) | Bots step so the ball is nearer their middle; or the box is narrower than 9.2 | Yes: "feet first, get behind the ball" | Changes play and the default hash. A side bias in `BotBrain.receiveRoot` like the existing `ReceiveFrontBias` (Config.luau:821) would remove most of the measured band at its source; a human player can still stand wide |

**Recommended to put to him:** A for balls with time, B only for balls without time, and D raised as a separate
question, because A and B are both treating a band that our own bot planner creates.

---

## 7. Sources

| Code | Source | Grade | URL |
|---|---|---|---|
| VC-dive | Volleyball Canada, Basic Diving skill card | A | https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Basic_Diving_for_e_module_skill_description_copy.pdf |
| VC-pan | Volleyball Canada, Diving – Pancake skill card | A | https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Diving_-_Pancake_for_e_module_skill_description_copy.pdf |
| VC-roll | Volleyball Canada, Defense Roll skill card (French; no English copy found) | A | https://www.volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/French/Defense_Roll_for_e_module_skill_description_fr_aml_FINAL_v2.pdf |
| VC-pur | Volleyball Canada, Ball Pursuit and Retrieval | A | https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Defense_-_Ball_Pursuit_and_Retrieval_for_e_module_skill_description.pdf |
| VI-def | Volleyball Ireland, LTPD Defence card (dive, roll, one-arm, sliding dig) | A | https://www.volleyballireland.com/wp-content/uploads/2020/12/LTPD-Defence-card.pdf |
| FIVB-post | FIVB poster, series 5 no. 4: digging, diving, block covering, two-armed forward | A | https://cdn1.sportngin.com/attachments/document/6e0b-1918464/poster_-_digging__diving_block_covering_two-armed_forward.pdf |
| FIVB1 | FIVB Coaches Manual Level I, pp. 71, 73, 98–105 (movement times, progression) | A | https://www.fivb.com/wp-content/uploads/2024/03/FIVB_Coach_Manual_EN.pdf |
| FIVB2 | FIVB Coaches Manual Level II, §10.1.4 Digging–Diving, pp. 43–44; injury notes p. 18 | A | https://www.fivb.com/wp-content/uploads/2024/03/Coaches_Manual_Level_II_EN.pdf |
| TOPV | FIVB Top Volley manual, pp. 29–30 | A | https://www.vq.org.au/wp-content/uploads/2018/03/FIVB_DEV_Top_Volley_Manual_eng.pdf |
| HB2 | *The Volleyball Coaches Handbook Vol. 2*: Oldenburg (Emergency Passing, Emergency Moves), Rose, Dunning, Flick-Williams (A); Mardini (club, B) | A / B | https://cdn1.sportngin.com/attachments/document/7aed-3100720/Coaches_Handbook_VOL2_Digital1_Final1.pdf |
| ANDERTON | USA Volleyball, Carla Anderton, "So you want to be a great defender" | A | https://usavolleyball.org/resource/so-you-want-to-be-a-great-defender-learn-to-read-the-hitter/ |
| USAV-5def | USA Volleyball, five tips for better backcourt defense (Stone, Flick-Williams, Courtney, Watten) | A | https://usavolleyball.org/resource/five-tips-for-better-backcourt-defense/ |
| LEBEDEW | Mark Lebedew, "How the pancake destroyed defence" | A | https://worldofvolley.com/blog/bymarklebedew/331119/by-mark-lebedew-how-the-pancake-destroyed-defence.html?amp=1 |
| AFONSO | Afonso, David & Marinho 2013, rolling in women's Olympic volleyball (EFDeportes 184) | A | https://www.efdeportes.com/efd184/rolling-skills-in-volleyballs-defence.htm |
| SHEK | Shek & Hong 1999, kicking against roll in off-court floor defence (ISBS, n = 1) | A (pilot) | https://ojs.ub.uni-konstanz.de/cpa/article/view/4067/3766 |
| KOCH | Koch & Tilp 2009, beach volleyball techniques and tactics (*Kinesiology* 41) | A (beach proxy) | https://hrcak.srce.hr/file/60567 |
| YOUNG | Young, Briner & Dines 2023, epidemiology of volleyball injuries | A | https://pmc.ncbi.nlm.nih.gov/articles/PMC10234904/ |
| PAULO | Paulo et al. 2016, predicting serve reception (via `../side-receive/biomechanics.md`) | A | https://pmc.ncbi.nlm.nih.gov/articles/PMC5089979 |
| WEVZA | WEVZA / Swiss Volley, beach reception 2015 (via `../side-receive/technique.md`) | A | https://wevza.com/wp-content/uploads/2025/12/2015_WEVZA_SUI_Beach-Volleyball_Reception_HighRes.pdf.pdf |
| DVV | German federation scouting codebook (reception posture codes L / R / W / O) | A | https://rtk.volleyball.sport-iat.de/fileadmin/user_upload/DVV-Volleyball/Downloads/Scouting_Codebook_20270718.pdf |
| YOSHIDA | Yoshida & Nishi 2019, digging techniques of elite men (abstract only) | B | https://shitennojiuniversity.repo.nii.ac.jp/records/287 |
| MIRET | Jim Miret, "Paradigm Shift: A Study in Passing" (AVCA) | B | https://coachesinsider.com/volleyball/paradigm-shift-a-study-in-passing |
| MIRET-def | Jim Miret, "Defense: Getting Out of Our Own Way" (AVCA *Coaching Volleyball*) | B | https://coachesinsider.com/volleyball/defense-getting-out-of-our-own-way |
| TRIN-dp | Joe Trinsey, the double push (paywall after the opening) | B | https://smartervolley.substack.com/p/the-double-push |
| TRIN-5 | Joe Trinsey, 5-Sprawl Saturday (paywall after three of the moves) | B | https://smartervolley.substack.com/p/5-sprawl-saturday |
| STONE-low | Jim Stone, keys to digging the low ball (summary text) | B | https://www.theartofcoachingvolleyball.com/keys-to-digging-the-low-ball/ |
| STONE-col | Jim Stone, the collapse dig (summary text) | B | https://www.theartofcoachingvolleyball.com/the-collapse-dig/ |
| MCGUYRE | Ryan McGuyre (Baylor), step to dig drill (summary) | B | https://coachesinsider.com/volleyball/step-to-dig-drill-with-ryan-mcguyre-baylor-univ/ |
| IMG | IMG Academy, sprawl progression (summary; video members-only) | B | https://www.imgacademy.com/resources/videos/volleyball-defense-drill-sprawl-progression |
| MATTOX-rt | Tod Mattox, run-through drill | B | https://www.theartofcoachingvolleyball.com/run-through-drill/ |
| AOC-roll | Art of Coaching, teaching the defensive roll | B | https://www.theartofcoachingvolleyball.com/teaching-the-defensive-roll/ |
| FORMAN-rt | John Forman, reader questions: knee slides and run-throughs | B | https://coachingvb.com/reader-questions-approach-knee-slides-run-throughs |
| FORMAN-study | John Forman, reacting to a study on serve reception | B (C for the Majstorovic figures) | https://coachingvb.com/reacting-to-a-study-on-serve-reception/ |
| LAUNIERE | Beth Launiere (Utah) via STACK, the pancake | B | https://www.stack.com/?p=90177 |
| SETV | Arruda & Da Matta, "Chin up: diving" (SportsEdTV) | B | https://sportsedtv.com/blog/chin-up-diving-in-the-world-of-volleyball-defense |
| LA84 | LA84 Foundation coaching manual 2008, pp. 136–139 (rolling, diving) | B | https://www.mdthinducollege.org/ebooks/Athletics_training/Volleyball_Coaching_Manual_(2008)_214p_R20090426.pdf |
| HOUK | Matt and Jen Houk, "Expand your digging range" (clinic notes) | C | https://montanacoaches.com/wp-content/uploads/2024/07/Matt-Houk-Expand-your-digging-range.pdf |
| VXL1 | VolleyballXL, how to dive | C | https://volleyballxl.com/how-to-dive-in-volleyball/ |
| VXL2 | VolleyballXL, dive and roll | C | https://volleyballxl.com/diving-volleyball/ |
| FLO | Mr. Flo volleyball training, defense | C | https://sites.google.com/a/frco.k12.va.us/fcvball/defense |

Read and not used for a claim (no technique data in the reachable text): García-de-Alcaraz, Ortega & Palao 2016
(https://doaj.org/article/a6b032bde8234c9eb8e127704eb995d7); Echeverría, Ortega & Palao 2019
(https://portalinvestigacion.um.es/documentos/63c0b36a3df4c204fbb03bee?lang=de); Moreno et al. 2018
(https://produccioncientifica.ugr.es/documentos/5da9983d2999527bba180eb4?lang=fr; the frontal forearm dig was the
most frequent technique in every age group, no percentages); VolleyMetrics libero digging
(https://volleymetrics.blogspot.com/2013/11/womens-college-liberos-part-ii-digging.html); Trinsey, digging profiles
(https://smartervolley.substack.com/p/digging-profiles-part-2); López et al. 2020
(https://core.ac.uk/download/340489514.pdf); Skazalski et al., ankle injuries
(https://bjsm.bmj.com/content/bjsports/52/2/74.full.pdf).

---

## 8. Gaps

- **No measured reach for any emergency technique.** Every H figure in §2 past row 2 is geometry. The only timed
  values are the FIVB movement times and one single-subject pilot.
- **No count of one-arm against two-arm digs or receptions** at any level, indoor or beach. Posture codes exist in
  scouting software; no published frequencies were reachable.
- **No biomechanics of dive or sprawl landings** (forces, joint angles, time to stand up).
- **No human-player data for our game.** T-206 and T-207 are bots only, and the bot planner creates the band.
- **Rig numbers are offline.** The rigid-platform model (hands 0.12 apart, elbows 170°, wrists −20, platform point
  1.14 from the shoulder line, no hip drop) and the Waist-roll sign need lune rows.
- **Pages that could not be read in full:** Trinsey's two posts (paywall; the "true collapse sprawl" section is
  missing); Art of Coaching and IMG videos (summary text only); Becky Schmidt, *Steps to Success* (login wall); the
  full texts of Yoshida & Nishi 2019 and Echeverría 2019; CiNii "Dig Performance in University Women's Volleyball"
  (empty page); the SportsEdTV log-roll page (video only); Gold Medal Squared (marketing page only); the coaches
  handbook's last 56,000 characters; the FIVB Level I manual's last 52,000 characters and Level II's last 94,000;
  the LA84 manual's first 100,000 and last 143,000. YouTube was not tried (unreachable in the earlier research).
- **Coaches disagree** on two-knee slides (Oldenburg for, Forman against), on being stopped at contact (Flick-Williams,
  Courtney) against always moving (Miret), and on whether two arms are always better (FIVB, Anderton, Rose against
  Houk).

[VC-dive]: https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Basic_Diving_for_e_module_skill_description_copy.pdf
[VC-pan]: https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Diving_-_Pancake_for_e_module_skill_description_copy.pdf
[VC-roll]: https://www.volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/French/Defense_Roll_for_e_module_skill_description_fr_aml_FINAL_v2.pdf
[VC-pur]: https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Defense_-_Ball_Pursuit_and_Retrieval_for_e_module_skill_description.pdf
[VI-def]: https://www.volleyballireland.com/wp-content/uploads/2020/12/LTPD-Defence-card.pdf
[FIVB-post]: https://cdn1.sportngin.com/attachments/document/6e0b-1918464/poster_-_digging__diving_block_covering_two-armed_forward.pdf
[FIVB1]: https://www.fivb.com/wp-content/uploads/2024/03/FIVB_Coach_Manual_EN.pdf
[FIVB2]: https://www.fivb.com/wp-content/uploads/2024/03/Coaches_Manual_Level_II_EN.pdf
[TOPV]: https://www.vq.org.au/wp-content/uploads/2018/03/FIVB_DEV_Top_Volley_Manual_eng.pdf
[HB2]: https://cdn1.sportngin.com/attachments/document/7aed-3100720/Coaches_Handbook_VOL2_Digital1_Final1.pdf
[ANDERTON]: https://usavolleyball.org/resource/so-you-want-to-be-a-great-defender-learn-to-read-the-hitter/
[USAV-5def]: https://usavolleyball.org/resource/five-tips-for-better-backcourt-defense/
[LEBEDEW]: https://worldofvolley.com/blog/bymarklebedew/331119/by-mark-lebedew-how-the-pancake-destroyed-defence.html?amp=1
[AFONSO]: https://www.efdeportes.com/efd184/rolling-skills-in-volleyballs-defence.htm
[SHEK]: https://ojs.ub.uni-konstanz.de/cpa/article/view/4067/3766
[KOCH]: https://hrcak.srce.hr/file/60567
[YOUNG]: https://pmc.ncbi.nlm.nih.gov/articles/PMC10234904/
[PAULO]: https://pmc.ncbi.nlm.nih.gov/articles/PMC5089979
[WEVZA]: https://wevza.com/wp-content/uploads/2025/12/2015_WEVZA_SUI_Beach-Volleyball_Reception_HighRes.pdf.pdf
[DVV]: https://rtk.volleyball.sport-iat.de/fileadmin/user_upload/DVV-Volleyball/Downloads/Scouting_Codebook_20270718.pdf
[YOSHIDA]: https://shitennojiuniversity.repo.nii.ac.jp/records/287
[MIRET]: https://coachesinsider.com/volleyball/paradigm-shift-a-study-in-passing
[MIRET-def]: https://coachesinsider.com/volleyball/defense-getting-out-of-our-own-way
[TRIN-dp]: https://smartervolley.substack.com/p/the-double-push
[TRIN-5]: https://smartervolley.substack.com/p/5-sprawl-saturday
[STONE-low]: https://www.theartofcoachingvolleyball.com/keys-to-digging-the-low-ball/
[STONE-col]: https://www.theartofcoachingvolleyball.com/the-collapse-dig/
[MCGUYRE]: https://coachesinsider.com/volleyball/step-to-dig-drill-with-ryan-mcguyre-baylor-univ/
[IMG]: https://www.imgacademy.com/resources/videos/volleyball-defense-drill-sprawl-progression
[MATTOX-rt]: https://www.theartofcoachingvolleyball.com/run-through-drill/
[AOC-roll]: https://www.theartofcoachingvolleyball.com/teaching-the-defensive-roll/
[FORMAN-rt]: https://coachingvb.com/reader-questions-approach-knee-slides-run-throughs
[FORMAN-study]: https://coachingvb.com/reacting-to-a-study-on-serve-reception/
[LAUNIERE]: https://www.stack.com/?p=90177
[SETV]: https://sportsedtv.com/blog/chin-up-diving-in-the-world-of-volleyball-defense
[LA84]: https://www.mdthinducollege.org/ebooks/Athletics_training/Volleyball_Coaching_Manual_(2008)_214p_R20090426.pdf
[HOUK]: https://montanacoaches.com/wp-content/uploads/2024/07/Matt-Houk-Expand-your-digging-range.pdf
[VXL1]: https://volleyballxl.com/how-to-dive-in-volleyball/
[VXL2]: https://volleyballxl.com/diving-volleyball/
[FLO]: https://sites.google.com/a/frco.k12.va.us/fcvball/defense
