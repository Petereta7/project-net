# Overhead and high first balls: rules, real technique, our high zone, and a design

Research 4 of 4 for the human's Dec 5 list (prompt: `PROMPT.md` in this folder). It builds on
`../SIDE_RECEIVE.md`, `../side-receive/technique.md` §3 and `../receive-contact/volleyball_mechanics.md` §4.3–4.5,
and does not repeat them.

**How to read it**
- Each source has a bracketed code such as `[VC-ohp]`. Codes, URLs and grades are in §8.
- **Grades:** **A** federation, rulebook, peer-reviewed, or an elite coach in their own words. **B** established
  coaching site or manual, or an elite coach paraphrased. **C** general site.
- **[I]** marks my inference or geometry, not a sourced claim. Geometry comes from the Python port of our rig
  (`rig.py` in the session scratchpad; validated again for this report, §5.2). **No lune row has confirmed it.**
- **Gaps** are named in §7 and not filled.
- **Terms.** `h` = the ball centre's height above the HumanoidRootPart at the touch, in studs (the root is 3.0 above
  the floor). `f` = how far the ball centre is ahead of the root along its facing. `x` = sideways distance from the
  root's centre line. "Hard-driven" = an attack with no time to move; in our Config an incoming speed ≥ `DigSpeed` 70.
- Quotes are as the fetch tool returned them (short, verbatim).

---

## 0. Key findings

1. **Indoors, hands on the first ball are fully legal, double contact included.** Only a catch or throw is a fault
   `[FIVB-R]` `[FIVB-G]`. On the beach an open-hand first contact must be clean unless the ball is hard-driven, and a
   serve never counts as hard-driven `[FIVB-B]` `[USAV-BC]`.
2. **Coaches switch from forearms to hands by body landmark, not by a number.** Forearms from knee to shoulder
   (`[FIVB-M]`: "should not be received above waist height", "between shoulder and knee"). Hands from the shoulders or
   face up (`[LA84]`: "any hard driven ball shoulder height or higher"; Dunning `[HB2]`: "Balls over your head: Keep
   your feet moving, pass overhand"; `[ANDERTON]`: "hit at the defenders face … use the overhand dig").
3. **Between chest and shoulder the first choice is to make the ball lower, not to lift the arms:** move back, or
   drop-step and pass beside the body (side-receive §3.3). Hands are Dunning's "best option" for a fast, medium-high
   ball when the passer can get behind it `[HB2]`.
4. **Two hand shapes exist, and they split by speed.**
   - **Overhead pass** (served or slow ball): hands open around the ball, "wide open and closer together than when
     setting", wrists stiff `[VC-ohp]`.
   - **Overhead dig** (hard-driven): firm, big hands in front of the face, no wrist motion `[VC-ohd]`; taught either
     open ("Blockers hands, not setters hands" `[AOC-ohd]`) or **joined in a cup** ("Hands together & cup"
     `[AOC-drill]`; beach tomahawk, "palm against palm" `[MOBILE]`).
5. **Elite data.** Men's top level, 2003: 6.3 % of receptions were taken with the fingers, and 82 % of those were
   float serves `[RICYDE09]`. Men's 2011 European Championship: an overhand reception let the team attack 57–60 % of
   the time against 35–41 % for other receptions `[EC2011]`. Expert men against jump floats: 21 % overhand; the choice
   was predicted by where the receiver stood (closer than about 6.5 m) and by not moving backward, **not by ball
   speed** `[PAULO]`. Beach women, Beijing 2008: 10.8 % of digs overhead, with 44 % errors against 10 % for forearm
   digs `[LOPEZ-BEACH]`.
6. **Our high zone is where the ball lands on the player's own head and shoulders.** The receive box's tilted top
   means a ball first touches it at `h ≈ 2.0 − 0.58 f` [I]. Every "High zone" contact (h > 1.0, 48 of T-206's 140)
   therefore sits within 1.74 studs of the root, at or above the Stance's forehead (4.09 above the floor).
7. **A forearm platform cannot be clean there on our rig** [I]. For a High contact (a 30° serve entering at f 1.4)
   the platform target lies 0.06–0.39 stud from the shoulder joint; a straight arm puts the forearm point 1.39 studs
   away. The solver folds the elbows to 126–150° (the limit) or misses. The highest box-entry contact a straight,
   joined, correctly angled platform reaches is **h ≈ +0.85** (flat hard ball), **+1.00** (30° serve) or **+1.20**
   (60° lob), and only standing tall and upright; from a low, forward-leaning posture it is about **+0.6**.
8. **Two hands overhead reach every one of those contacts** [I]: every box-entry point from 1 stud behind the root to
   1.74 ahead (h +1.0 … +2.58), miss 0.00 in the port, elbows bent 17–100°.
9. **Design:** keep the receive action, ball path, hitbox and timing; above a switch height draw hands overhead.
   Switch at **h ≥ 1.0** for soft balls and **h ≥ 0.6** for hard-driven ones [I]. Soft → overhead pass, hands apart.
   Hard → overhead dig.
10. **Conflict for the human:** "hands together … arms like a platform" was said about the forearm platform. The
    overhead pass has the hands apart; the overhead dig can have them joined. The pick is in §6.6.

---

## 1. Rules that decide what is legal on the first contact

### 1.1 Indoor (FIVB 2025–2028; USAV 2025–2027)

| Rule | Text | Source |
|---|---|---|
| 9.2.1 | "The ball may touch any part of the body." | `[FIVB-R]` A |
| 9.2.2 | "The ball must not be caught and/or thrown. It can rebound in any direction." | `[FIVB-R]` A |
| 9.2.3 | "The ball may touch various parts of the body, provided that the contacts take place simultaneously." Exceptions follow. | `[FIVB-R]` A |
| 9.2.3.2 | At the first hit of the team the ball may contact various parts of the body consecutively, provided the contacts occur during one action (USAV wording: "at the first hit of the team, the ball may contact various parts of the body consecutively, provided that the contacts occur during one action."). | `[FIVB-R]` (paraphrased by the fetch tool), `[USAV-R]` A |
| 9.3.3 | Catch: the ball is caught and/or thrown; "it does not rebound from the hit." | `[USAV-R]` A |
| 9.3.4 | "DOUBLE CONTACT: a player hits the ball twice in succession", or the ball contacts various parts of the body in succession. | `[FIVB-R]` A |
| 14.4.1 / 14.4.2 | "A block contact is not counted as a team hit." "The first hit after the block may be executed by any player." | `[FIVB-R]` A |
| Guidelines 9.6 | Four first-hit cases: "The service reception hit"; "The attack reception hit (not only spike, all attacks…)"; "The hit of the ball coming from opponent's block"; "The hit of the ball coming from the team's own block." | `[FIVB-G]` A |
| Guidelines 9.7.3 | "The 1st team contact may be freely made except if the player catches or throws the ball." | `[FIVB-G]` A |
| Guidelines 9.2 | "referees should permit overhand finger contact or any other contact that is legal, according to the rules." | `[FIVB-G]` A |
| Guidelines 9.3 | "A thrown ball involves two playing actions, first catching and then throwing the ball"; "playing the ball means that the ball rebounds from the contact point." | `[FIVB-G]` A |

What this means for the first ball indoors:
- **Hands are legal on serve receive, on a dig, and on a ball off the block.** A double (one hand after the other, or
  fingers then palms) is legal if it is one action. There is no indoor "finger action" exception: the rule text has
  none `[FIVB-R]`.
- **The only fault is a catch or throw.** The ball must rebound. That is why the overhead dig is taught with firm
  hands and no wrist motion (§2.3).
- **Any body part is legal,** so joined hands overhead, fists, or the heels of the hands are all allowed.
- **USAV 2025–2027** also allows a double on the *second* team hit when a teammate plays the ball next: "removes the
  double contact fault on a team's second hit if the ball is next touched by a teammate" `[USAV-R]`. The FIVB text
  fetched has no such clause `[FIVB-R]`.
- **Age rule (Canada):** "players aged 16 and under are not allowed to receive a serve with an overhand motion using
  the fingers" `[VC-ohp]`. This is a development rule, not an FIVB one.
- **History.** Mark Lebedew wrote in December 2012 that "From next year a double contact will no longer be allowed
  when taking the serve on the fingers" `[LEBEDEW]`. The 2025–2028 text has no such restriction `[FIVB-R]`. **Gap:**
  what happened to that proposal was not read (§7).

### 1.2 Beach (FIVB 2021–2024 text; USAV beach casebook 2025–26)

| Rule | Text | Source |
|---|---|---|
| 9.2.2.2 | At the first hit, "provided it is not made overhand with fingers", "consecutive contacts are permitted provided that the contacts occur during one action". If the first hit is played overhand using fingers, "the ball may NOT contact the fingers/ hands consecutively, even if the contacts occur during one action." | `[FIVB-B]` A |
| 9.2.2.4 | "In defensive action of a hard driven ball, the ball contact can be extended momentarily even if an overhand finger action is used." | `[FIVB-B]` A |
| Casebook 9.21 | Serve received with open hands: "As long as the contact was "clean," this play is legal." | `[USAV-BC]` A |
| Casebook 9.18 | "A serve cannot give rise to the defensive and reactive exception." | `[USAV-BC]` A |
| Casebook 9.14 | "The two criteria in determining whether a contact is defensive and reactive in nature are distance and time." | `[USAV-BC]` A |
| Casebook 9.15 / 9.16 | "Off-speed attacks are not reactionary in nature and contacts with open-hand finger action must be "clean.""; "The exception for reactionary defensive moves applies only to open-hand finger action." | `[USAV-BC]` A |
| Guidelines (2023) §10 | "A good indication of a hard driven attack is the time which the defensive player had to react to play the ball." | via `[BAB-rules]` B |

What this means on the beach:
- A serve may be taken with open hands only if perfectly clean, so in practice nobody does: "you can't use your hands
  to pass a ball like you can indoors" `[AVP-pass]`; "You are not allowed to use your fingers to set the first ball
  unless it's flawless" `[BAB-pass]`.
- That is why beach players use **closed** shapes on high balls: the tomahawk (hands joined), the "double axe" (two
  separate fists), knuckles `[BAB-rules]` `[AVP-dig]`. A closed shape cannot be called for finger action.
- A hard-driven attack may be held momentarily overhand; the test is reaction time and distance, not a speed number.
- Only the 2021–2024 beach text was read; the 2025–2028 beach rulebook was not found (§7).

### 1.3 For our game [I]

- Our game is indoor 6v6, so a hands-overhead first contact is legal on every first ball.
- The rules give one useful line for our selector: beach law defines "hard-driven" by **time to react**. Our `DigSpeed`
  70 is a speed; a time test (seconds from the opponent's touch to the contact) would match the rule's idea better.
  Kept as speed in §6 because the layer already has it; noted as a tune.

---

## 2. The techniques

### 2.1 High forearm pass, and the drop step

**When.** A served or free ball that would arrive between chest and shoulder height, with time to move (about 1 s:
51 % of 363 elite women's serves reached the passer in "1 second or less" `[MIRET]`).

**What coaches want first: do not take it high at all.**
- `[FIVB-M]`: "The ball should not be received above waist height" and "he should not receive the ball stretching his
  body upward" (p. 109); "the player's basic posture will place the reception area between shoulder and knee" (p. 99);
  receivers "should not hit the ball above shoulder height as it may be outside the court" (p. 99).
- Jim Stone: "Players should avoid destroying their posture by allowing the ball to hit them high on the chest."
  Instead "maintain the posture and then perform a simple drop step to angle the ball to the setter" `[STONE-high]`.
- Slow, high, deep serve: "try to get our body behind the ball"; "Back pedal quickly and beat the ball to its landing
  position so that you can rock forward" `[BAB-pass]` (C; Debbie Brown says the opposite about the footwork: "Drop
  step and shuffle back to deep balls (no back-pedaling)" `[HB2]`).

**Body sequence** (side-receive §3.3 has the detail):
1. Read early; shuffle or drop-step back so the ball falls to waist height in front, **or**
2. drop one foot back and pass beside the body: "When ball is served high at the passer, drop one foot back and pass
   to the side" (Johnson-Lynch `[HB2]`); "For high, fast serves at your chest or head, use the drop-step … There is no
   time to get behind the ball and rock forward" `[BAB-pass]`.
3. Arms and feet move together: "Drop Step: Arms and feet together. Avoid 'swiveling back.'" (Mattox `[HB2]`).
4. The platform is joined and straight; the angle is made by the shoulders (ball-side shoulder up).

**Hand shape.** The forearm platform: hands joined, arms straight.
**Contact point.** On the forearms, beside the hip or in front below the shoulders.
**How the ball leaves.** Off the platform angle, up and to the target; no swing.
**Errors.** Letting the ball reach the upper chest `[STONE-high]`; back-pedalling into contact `[BAB-pass]`;
swivelling the hips open (Mattox, Rubio `[HB2]`); raising the arms above the shoulders so the ball flies long
`[FIVB-M]` p. 99.

### 2.2 Overhead (overhand) pass on serve receive or a free ball

**When.**
- "Overhand passing is used in serve receive for the first contact to pass the ball to the setter" `[LA84]` p. 124.
- Dunning's passing situations `[HB2]`:
  - "Balls over your head: Keep your feet moving, pass overhand".
  - "Fast, medium high balls to either side": step with the ball-side foot; or crossover and square off; "The best
    option – get behind the ball, pass overhand".
  - Short balls: "If you do not have your feet stopped and hands in position, do not overhand pass the serve."
- Bechard lists "Using hands (overhead passing)" as a passing tempo; Oldenburg: "prepared for an overhead pass"
  `[HB2]`.
- In studies it is the float-serve tool: of 142 finger receptions, 60.6 % were jump floats, 21.8 % standing floats
  and 17.6 % power jump serves `[RICYDE09]`. Lebedew: "For many receivers, the float serve is more difficult to
  receive than the jump serve", and hand reception lets receivers stand close to the net `[LEBEDEW]`.
- The definition used in `[PAULO]`: overhand = "fingertips contact ball above the head"; underhand = "forearm contact
  ball below the head".

**Body sequence** (`[VC-ohp]` A, six steps):
1. Ready, "weight on the toes", "looking at the server to read their shoulders".
2. Move "to the anticipated point of contact".
3. Feet stop; "the hands come together above and in front of the head"; "the knees are bent and the weight of the body
   is forward in a stable position".
4. Contact: "The hands are wide open and closer together than when setting"; "The wrists are stiff to counter the
   velocity of the ball"; "the elbows are bent to allow for good extension".
5. "The shoulders and head pivot slightly in direction of the target"; "The arms extend in direction of the target";
   "the legs push on the ground to stabilize the pass"; "The wrists stay strong not allowing the hands to rotate
   externally."
6. "The hands follow through towards the target."

`[LA84]` p. 124 adds: "Passers should anticipate early with their feet"; "Passer should try to get his/her hips and
shoulders behind the ball"; "Hands should be up and ready as early as possible"; "Follow-through should be towards
the target"; "Passer should take the ball above the forehead and may need to bend the knees to pass the ball."

**Hand shape.** Open, fingers spread, thumbs back toward the eyes ("TRIANGLE – Thumbs & Pointer fingers", "CUP THE
HANDS" `[SASK]`), a little closer together and much stiffer than a set `[VC-ohp]`.

**Contact point.** Above and in front of the forehead (`[VC-ohp]`, `[LA84]`); the fingers and "inner surface of the
fingers" as in the overhand pass `[FIVB-M]` p. 76.

**How the ball leaves.** Pushed up and toward the target by the arms extending with the legs ("Extend your elbows as
you extend your knees" `[HK-ohp]`); "PALMS TO CEILING ON FINISH" `[SASK]`. No long absorb: the wrists stay stiff.

**Timing.** Hands up before the ball arrives; feet stopped; one short extension through contact.

**Errors coaches correct.**
- "Ball goes behind passer: Hands need to be up sooner to pass the ball" `[LA84]`.
- Overhand-passing while still moving, or with the hands not yet up (Dunning `[HB2]`).
- "Finishing position of Hands – 'Swimming' motion / Wrist 'flick'" `[SASK]`.
- Hands rotating outward at contact `[VC-ohp]`.
- Arriving at the ball at the moment of contact instead of early `[HK-ohp]`.

### 2.3 Overhead (overhand) dig

**When.**
- "Overhand digging is used for any hard driven ball shoulder height or higher"; "For the overhand dig, it may be
  chest height or higher" `[LA84]` p. 134.
- "If the ball is hit at the defenders face, he/she should use the overhand dig and push the ball straight up"
  `[ANDERTON]`.
- "when the ball is coming at too fast of a pace to simply set the ball"; "an emergency move for players who do not
  have time to make a defensive move to dig the ball"; the drill has a coach "hitting balls at a medium speed at the
  player's forehead" `[AOC-drill]`.
- Beach study: "Esta técnica se emplea cuando el balón va por encima de los hombros del defensor" (this technique is
  used when the ball goes above the defender's shoulders) `[LOPEZ-BEACH]`.
- It widens a defender's range: "Overhead digging (hands) will increase range (floor coverage)" (Bechard `[HB2]`). A
  defender who plays shallower is "in position to have to dig overhand"; "The deeper you get in the angle, the more
  time you have to see the ball, keep it in front of you, and dig with your arms" `[TRIN-beach]`.

**Body sequence** (`[VC-ohd]` A, repeated word for word by `[VI-def]`):
1. Defensive ready position; "The hands are apart"; reading the attacker.
2. "The defender identifies the trajectory of the ball and reacts by bringing the hands up"; "tries to keep the ball
   in front of the face."
3. "Contact is in front of the face with the inside of the hands as opposed to the fingers during a set"; "The arms
   are straightening through the contact in an attempt to deflect the ball upwards"; "The outside shoulder stays
   strong and comes around the ball to make sure the ball stays inside the court."
4. "The legs push upwards lifting the body off the ground in the immediate follow through motion"; "The arms are now
   completely extended."
5. "The body leans backwards as a result of the quick rising of the hands and body"; "The fingers are pointing back
   as there is no wrist motion in the overhand defense."
6. Land and balance. Also: "the defender may drop to the knees in order to get under the ball"; "The key factor is to
   have a strong contact and to extend the arms firmly upwards".

**Hand shape. Sources give two.**

| Shape | Words | Source |
|---|---|---|
| Open, big, firm | "Big surface area with the hands"; "Hands in front of the forehead"; "Blockers hands, not setters hands. Wrists and hands firm." | Mattox `[AOC-ohd]` B |
| Open, big | "the hands are brought up with the thumbs back and the hands open wide and as big as possible" | `[LA84]` p. 134 B |
| Inside of the hands | "with the inside of the hands as opposed to the fingers" | `[VC-ohd]` A |
| **Joined, cupped** | Drill title "Hands together & cup"; "placing their hands above their head in a "cup" with their thumbs behind" | Busboom Kelly (Nebraska) `[AOC-drill]` A |
| **Connected** | "If two hands are used, they must be connected in some fashion"; the beach dig "requires the hands to be firmer than when setting" | `[LA84]` p. 134 B (a 2008 manual; the "must" reads like an older rule interpretation, [I]) |

**Contact point.** In front of the face or forehead, never behind the head.
**How the ball leaves.** Straight up or up toward mid-court: "pop the ball up with no extra movements so that someone
else can play the ball" `[AOC-drill]`; "push the ball straight up" `[ANDERTON]`.
**Timing.** A reaction: hands start apart and low, come up after the hit, one motion ("you have to make it one
motion" `[AVP-dig]`).
**Errors.** "Any time the ball goes backwards on an overhead dig, the digger has brought his/her hands up late"
`[LA84]`. Soft, setter-like hands (a catch) `[AOC-ohd]`. Hands held low before the hit: in 42,533 NCAA D-I women's
attacks there were 61 hits to the face, and "65.57% of hits to the face were with the athlete in … the low hand
position" `[MAHN]` (C; a student poster).

### 2.4 Tomahawk and the other closed-hand beach shapes

**When.** A ball above the head that cannot be taken on the forearms: a lob over the defender, a high deep shot, or a
serve the passer has misjudged. It is an emergency tool:
- "one of the rarest digs, but they're helpful in a pinch" `[AVP-dig]`.
- "The best serve receivers in the world never use a tomahawk in serve receive unless it is an absolute emergency";
  "tomahawks in serve receive are a big no-no"; a serve that forces one "just took away their best passing tool, their
  platform!" `[BAB-pass]` (C).
- Listed with last-ditch options: "a tomahawk, chester, one-arm stab, or the very rare pokey pass" `[AVP-pass]`.
- Federation manual: "High reception on a fist or forearms, called 'tomahawk'" (FIVB Top Volley manual p. 29, from
  the prior report; not re-fetched).

**Hand shape and contact.**
- "you sandwich your hands together as in prayer"; "contact the ball with the pinky side of your hands above your
  head" `[AVP-dig]`.
- "Le tomahawk est un coup de défense joué paume contre paume avec l'arête inférieure des mains", "au-dessus de la
  tête" (palm against palm, with the lower edge of the hands, above the head) `[MOBILE]`. The same sheet's drill
  allows open, crossed, extended hands as the alternative (the fetch tool's translation).
- "double axe (two separate fists) or a tomahawk, where your hands are together" `[BAB-rules]`.
- Pokey: "two or more knuckles bent to create a solid platform", "effective for high-loopy shots" `[AVP-dig]`.

**Motion.** "You have to swing up, almost like a quick chop motion on the ball" `[AVP-dig]`.
**How the ball leaves.** Up; accuracy is poor, which is why it is a last resort ([I] from the "emergency" wording).
**Indoor use.** No indoor source found teaches the tomahawk for serve receive (side-receive §3.3 found the same).
Indoors the open-hand overhead pass is legal, so the closed shape is not needed.

### 2.5 Hard ball into the body with no time (not a technique of choice)

- "the ball catches her right in on her torso, so she doesn't have room for shoulders to give … So she rolls her body
  back and the elbows break up to keep the ball on her side" `[TRIN-beach]`.
- Chesty dig: "sometimes it's the only flat surface available when a hard-driven hit is coming at you"; "not
  recommended" `[AVP-dig]`.
- "Can work on balls that are at the head level by shooting hands up under the ball" (Beaumont `[MCA]` C).

---

## 3. Thresholds

### 3.1 Height: what coaches say

| Landmark (ball at contact) | Tool | Source |
|---|---|---|
| Knee to waist | Forearms. "The ball should not be received above waist height." | `[FIVB-M]` p. 109 A |
| Up to the shoulder | Still the forearm "reception area between shoulder and knee". | `[FIVB-M]` p. 99 A |
| High on the chest | An error to let it get there; drop step. | `[STONE-high]` B |
| Chest or higher, hard-driven | Overhand dig "may be chest height or higher". | `[LA84]` p. 134 B |
| Shoulder or higher, hard-driven | "Overhand digging is used for any hard driven ball shoulder height or higher." | `[LA84]` p. 134 B |
| Above the shoulders (beach dig) | Overhead technique. | `[LOPEZ-BEACH]` A |
| At the face | Overhand dig. | `[ANDERTON]` A |
| At the forehead | Overhead dig (drill feed). | `[AOC-drill]` A |
| Above the forehead (serve) | Overhand pass: "take the ball above the forehead". | `[LA84]` p. 124 B |
| Above the head | "fingertips contact ball above the head" (the study's definition of an overhand reception); "Balls over your head … pass overhand". | `[PAULO]` A; Dunning `[HB2]` A |

- **No source gives a number** (a percentage of body height, or centimetres above the shoulder). The thresholds are
  landmarks. **Gap.**
- The landmarks sort into three bands: **below the shoulders = forearms**; **shoulder to face = hands if the ball is
  hard-driven, otherwise make it lower (move, drop step) or take it with hands if already behind it**; **above the
  head = hands**.

### 3.2 Speed and time

| Finding | Number | Source |
|---|---|---|
| Hand reception is mostly a float-serve tool | Of 142 finger receptions: 60.6 % jump float, 21.8 % standing float, 17.6 % power jump | `[RICYDE09]` A |
| Share of each serve type taken with the fingers | Power jump 25 of 1,598 (1.6 %); jump float 86 of 532 (16.2 %); standing float 31 of 82 (37.8 %) | computed from `[RICYDE09]` Table 9 [I: my arithmetic on their counts; the forearm power-jump cell taken as 1,411 so that the row totals and the 75.0 % the paper gives agree, where the fetch tool printed 1,441] |
| Overall share with the fingers | 142 of 2,257 receptions (6.3 %); forearm 83.4 %; dive 6.4 % | `[RICYDE09]` A (2003 World League and European Championship, men) |
| Expert men against jump floats in practice | 29 of 136 overhand (21.3 %); serve speed 15.53 ± 1.83 m/s at release | `[PAULO]` A |
| What predicted overhand | Receiver further forward (odds flip at about 6.5 m from the net: "positions more to the back of the court, from 6.5 m, lead to a strong probability that the underhand pass was used"); not moving backward; a higher serve peak; a lower server contact. **Ball velocity dropped out of the model.** | `[PAULO]` A |
| Quality of overhand reception (men, 2011 European Championship, 3,292 serves) | Permits an attack: overhand 56.9 % / 60.2 % against 40.6 % / 35.4 % for "low reception and others". Point or free ball: 2.1–3.3 % against 10.0–15.5 %. | `[EC2011]` A |
| Same study, a caution | The gap is partly selection: "players decide to receive with high reception when the serve path is not descending and the serve is not fast" (the authors' reading, not a measurement). | `[EC2011]` A |
| Pass type and efficacy in the practice study | "The type of pass used was not associated with reception efficacy." | `[PAULO]` A |
| Beach women's digs, Beijing 2008 (1,836 digs) | Forearm 51.0 %, overhead 10.8 %, dive 22.5 %, other 15.7 %. Errors: overhead 44.4 %, forearm 9.7 %. "Su uso implica menor eficacia que la técnica de antebrazos." | `[LOPEZ-BEACH]` A |
| Indoor digs by gender (2005 Mediterranean Games) | "The dig technique most often used was the forearm contact." No overhead share in the abstract. | `[PALAO09]` A (abstract only) |
| Time on a serve | 51 % of 363 elite women's serves arrive in "1 second or less" | `[MIRET]` A |
| Time on a spike | About 0.25–0.35 s (prior report §5.1) | prior report |

Reading it:
- **Served balls: hands are chosen, and the choice depends on position and time, not speed.** A passer who is forward
  and set takes a float with the hands; one who is deep or moving back uses the forearms. Fast spin serves are almost
  never taken with the hands (1.6 %).
- **Attacked balls: hands are forced.** The overhead dig is what happens when a hard ball arrives at the face with no
  time to drop under it. It costs accuracy (beach data: four to five times the error rate).
- So the effect of speed is not a single line: slow and high → hands by choice; fast serve → forearms (the passer
  stands deeper so it arrives lower); hard-driven at the face → hands by necessity.
- **Gap:** no source gives a speed in m/s at which coaches switch. The only "threshold" in the rules is reaction time
  (§1.2).

### 3.3 The same landmarks on our rig [I]

Landmark heights from the port (studs above the floor; the root is at 3.0; "fwd" = ahead of the root):

| Posture | Shoulder joint | Chin | Head centre | Forehead | Head top |
|---|---|---|---|---|---|
| Standing | 3.76 | 3.98 | 4.59 | 4.89 | 5.19 |
| Stance (the receive hold; hips 1.6, trunk 32° forward) | 3.14 (fwd 0.82) | 3.33 | 3.92 (fwd 1.07) | 4.09 (fwd 1.72) | 4.51 |
| Stance + HighCentre key (trunk 18° forward) | 3.29 (fwd 0.46) | 3.50 | 4.11 (fwd 0.52) | 4.43 (fwd 1.10) | 4.71 |
| ReceiveContact key (hips 1.87) | 3.53 (fwd 0.78) | 3.73 | 4.32 (fwd 0.97) | 4.52 | 4.92 |
| SetReady | 3.41 (fwd 0.15) | 3.63 | 4.22 | 4.62 | 4.81 |

- The FK head top is 5.19 standing; `Config.Court.CharacterHeight` is 5.089 (measured in Studio). A 0.10 difference,
  not resolved here; landmark heights may be 0.1 high.
- Our shoulder joint is at 74 % of standing height. **Do not convert a human "% of height" to studs for the upper
  body by multiplying**: use the landmark.

| Coach's landmark | Ball centre, studs above the floor (Stance … contact key) | As `h` (above the root) | Share of the rig's height |
|---|---|---|---|
| Waist of the standing rig (the Waist joint) | 2.4 | −0.6 | 0.47 |
| The sweet spot (our "Waist" zone centre) | 3.2 | +0.2 | 0.63 |
| Shoulder line | 3.14 … 3.53 | +0.14 … +0.53 | 0.62 … 0.69 |
| Chin / face | 3.33 … 3.73 (chin) to 3.92 … 4.32 (head centre) | +0.3 … +1.3 | 0.65 … 0.85 |
| Forehead | 4.09 … 4.52 | +1.1 … +1.5 | 0.80 … 0.89 |
| Over the head | > 4.51 … 4.92 | > +1.5 … +1.9 | > 0.89 |
| Our "High" zone centre (`HighY` 1.8) | 4.8 | +1.8 | 0.94 |

- **Our zone names are one band low.** The "Waist" zone's centre (3.2) is at the Stance's shoulder line (3.14). The
  "High" zone (h > 1.0 by weight) starts at the Stance's forehead. So "High" in our build means **face and above**,
  the band where every source in §3.1 says hands.

---

## 4. Decision table: what real players do

Height is relative to the passer's body in their posture. Side = outside the shoulders. "Time" = can the feet move.

| Ball height | Incoming | Centre (within the shoulders) | To the side |
|---|---|---|---|
| **Below the shoulders** (knee to chest) | Any | Forearm platform (prior reports). | Forearms; footwork by distance (SIDE_RECEIVE §1). |
| **Chest to shoulder** | Slow, lob, free ball; time to move | Move back so it drops to the waist, forearms `[FIVB-M]` `[BAB-pass]`; or step under it and overhead-pass (free ball) `[HK-ohp]` [I]. | Step or shuffle behind it; forearms. |
| | Float or driven serve (about 1 s) | "drop one foot back and pass to the side" (Johnson-Lynch `[HB2]`); keep posture, don't let it hit high on the chest `[STONE-high]`. | Drop step, pass beside the body, ball-side shoulder up. "The best option – get behind the ball, pass overhand" (Dunning `[HB2]`). |
| | Hard-driven attack (0.25–0.35 s) | Overhand dig "may be chest height or higher" `[LA84]`; into the body: roll back, elbows break `[TRIN-beach]`. | Lateral lunge with the platform if it can be kept below the shoulder; else overhead dig reaching, "outside shoulder … comes around the ball" `[VC-ohd]`. |
| **Shoulder to face / forehead** | Slow or float serve, feet stopped | **Overhead pass**: hands above and in front of the forehead `[VC-ohp]` `[LA84]`. | Get behind it with the feet, then overhead pass (Dunning `[HB2]`). |
| | Serve, feet still moving or hands late | Do **not** overhand-pass (Dunning `[HB2]`); drop step and forearms beside the body. | Same. |
| | Hard-driven | **Overhead dig**: "shoulder height or higher" `[LA84]`; "at the defenders face … push the ball straight up" `[ANDERTON]`; firm hands, no wrist `[VC-ohd]`. | Overhead dig, leaning; one hand only as a last resort (prior report §4.4). |
| **Above the head** | Slow, time | "Keep your feet moving, pass overhand" (Dunning `[HB2]`); or let it go out if it is long ([I]; no source fetched). | Feet first, then overhead pass. |
| | No time (indoor) | Overhead dig with a jump or a lean back `[VC-ohd]`. | One-hand overhead, J-stroke (prior report §4.4; emergency). |
| | Beach (open hands not legal on a serve or soft ball) | Back-pedal and platform if there is time `[BAB-pass]`; **tomahawk** or pokey in an emergency `[AVP-dig]` `[MOBILE]`. | Tomahawk reaching; one-arm. |

The same table in studs on our rig [I] (ball centre at the touch; from §3.3 and §5.2):

| Band | `h` (studs above the root) | Above the floor | Real tool |
|---|---|---|---|
| Below the shoulder line | ≤ +0.2 | ≤ 3.2 | Forearms |
| Shoulder line (chest to shoulder) | +0.2 … +0.6 | 3.2 … 3.6 | Forearms, standing taller; drop step to the side |
| Shoulder to face | +0.6 … +1.0 | 3.6 … 4.0 | Hard-driven → overhead dig. Soft → high forearm with a drop step, or hands |
| Face, forehead and above | > +1.0 | > 4.0 | Hands (overhead pass; overhead dig if hard-driven) |
| Over or behind the head | > +1.7 (f < 0.5) | > 4.7 | Hands after a step back |

---

## 5. Our high zone today, against that

### 5.1 What the build does

| Item | Today | Where | Real technique says |
|---|---|---|---|
| One receive action, forearm platform at every height | The Stance hold maps to the "Receive" reach mode; the receive branch always solves the forearm platform; the hands branch runs only for other modes | `src/shared/ArmReach.luau:76-77, 88-90`; `src/client/Controllers/BodyAnimator.luau:1376-1380, 1490-1511` (platform), `1513-1518` (hands) | Forearms only below the shoulders (§3.1) |
| Zone heights | `LowY` −1.2, `WaistY` 0.2, `HighY` 1.8 above the root; tent weights; height = `d.Y + Up` | `src/shared/Config.luau:1773-1775`; `src/shared/ReceiveContact.luau:354-374, 518-521` | "High" starts at the forehead: it is the hands band |
| High keys | `HighLeft = { Waist = { pitch = 6, roll = 18 } }`; `HighCentre = { Root = { pitch = 8 }, Waist = { pitch = 6 } }`: a "sit up" (trunk 32° → 18° forward), arms unchanged | `src/shared/Config.luau:1840, 1843` | Overhead: trunk upright or leaning back, hands above and in front of the forehead `[VC-ohp]` `[VC-ohd]` |
| High body rule (A-197) | No hip drop, legs may straighten to 0.99, sideways hip shift capped | `src/shared/ReceiveContact.luau:663-698` | Overhead dig: "may drop to the knees in order to get under the ball" `[VC-ohd]`; overhead pass: "may need to bend the knees" `[LA84]` |
| Platform target | On the ball's surface along the bisector of −vIn and the nominal pass; `DigSpeed` 70 tips it `DigBias` 7° | `src/shared/ReceiveContact.luau:430-460, 911-920`; `Config.luau:1784-1785, 1795` | Fine below the shoulders |
| Sweet spot | 1.4 ahead, 0.2 above the root | `Config.luau:1756-1757`; `src/shared/TouchMath.luau:1622` | A straight platform's natural contact is further out (§5.2) |
| Receive box | 9.2 × 1.6 × 6, centred on the root, tilted 30° front edge low | `Config.luau:207-216`; `TouchMath.luau:1302-1316` | – (gameplay; not changed) |
| Contact moment | Our own armed press: the box-skin entry. Bots and remote: closest approach (until T-207) | `BodyAnimator.luau:1388-1397`; `ReceiveContact.luau:15-20` | – |
| Receive one-shot | `@from` → `ReceiveContact` at 0.05 → hold to 0.10 → `ReceiveEnd` 0.28 → `@hold` 0.5; shoulders 66, elbows 0 | `Config.luau:2767-2782, 2149-2174` | Above the shoulders the follow-through is an arm extension up toward the target `[VC-ohp]` |
| Recoil | Shoulders swing back 30, elbows fold 15, trunk rocks back 10 | `Config.luau:1734-1747` | Overhead dig: "The body leans backwards"; no wrist motion `[VC-ohd]` |
| The Set's hands | `SetReady` (170, 35, 20) / elbows 110; `SetExtend` (180, 20, 20); Set offsets Side 1.0, Down 0.3, Back 0.5; hands solved per side by `ArmReach.targets` | `Config.luau:2176-2213, 1938`; `ArmReach.luau:335-345` | The overhead pass is the same family, stiffer and "closer together" `[VC-ohp]` |
| Outgoing path | Apex = `ArcHeight` 16 × lerp(0.4, 1, charge) × power above the contact (≥ 2); distance 16.3–52.9 × charge factor; aimed along the facing | `TouchMath.luau:93-97, 107-130, 137-151`; `Config.luau:197-204` | Launch about 50–76° above horizontal [I]: an upward push toward the target, which an overhead pass or dig produces |

Live behaviour (from the status files):
- High balls fire at the box entry, not at the aim: "y 4.33 vs the aim's 4.80" (`coord/coder/STATUS-A.md:7159-7160`).
- Live gaps at the contact frame, layer on / off: left-high 2.13 / 1.79, centre-high 2.68 / 1.03, right-high 2.19 /
  1.79 (0.94 = the ball resting on the forearms) (`STATUS-A.md:7182-7184`). "on high balls, the platform held low
  while the ball is above the head" (`STATUS-A.md:7194-7198`).
- With the box-entry contact, offline at the touch frame: 1.00 / 0.51 / 1.01 (`STATUS-A.md:7232-7234`).
- A "high" ball at its closest approach carries only 0.16 High weight; real High contacts give hips X ±0.13
  (`STATUS-A.md:7119-7124`).
- **48 of 140 real contacts are in the High zone** (HighLeft 4, HighCentre 16, HighRight 28), none in Low
  (`coord/coder/STATUS-C.md:1045-1047, 1059`). Median miss with the layer on: 1.79 / 0.61 / 1.28.

### 5.2 Geometry on our rig [I]

**Validation of the port.** `validate.py` re-run for this report: Stance ankles L (−1.141, −1.775, −0.502), R (1.144,
−1.869, −0.302) on the T062 legs; row 24 reproduced as "arms only 2, body 20, + cheat 50 of 243; mean gap 3.26 →
2.05" (the spec prints 21 / 51 and 2.04). Shoulder joint 3.763 standing and straight arm 1.689 reproduced. The only
code change since the port was made is `ReceiveContact.entryTime` (part 2c), which the geometry does not use. New for
this report: the Neck joint (a0 (0, 0.8, 0), a1 (0, −0.586, 0), head 1.2029 tall, from `tests/RigFK.luau:56, 74`).
Scripts: `overhead/geo1.py` … `geo9.py` in the session scratchpad.

**(a) Where a ball first touches the receive box.** The box's top face rises toward the back. A ball coming down onto
it touches when its centre is at

`h = (0.8 + 0.9375) / cos 30° − f · tan 30° = 2.006 − 0.577 f`

| f (ahead of the root) | 2.6 | 2.2 | 1.74 | 1.4 | 1.0 | 0.5 | 0 | −1.0 |
|---|---|---|---|---|---|---|---|---|
| h at first touch | +0.51 | +0.74 | +1.00 | +1.20 | +1.43 | +1.72 | +2.01 | +2.58 |

- Check against Studio: the high test balls fired at y 4.33 (h 1.33), which the formula puts at f 1.17; the ball
  was aimed at f 1.4 and still falling at about 64°. Consistent.
- So **h > 1.0 means the ball is within 1.74 studs of the root**: over the Stance's head (centre at fwd 1.07,
  top 4.51) and shoulders (fwd 0.82). At the sweet spot's depth the ball centre is 0.84–0.89 from the head centre;
  it takes 1.54 (0.6 head + 0.94 ball) just to not overlap. **Today a High contact is drawn with the ball inside the
  player's head.**

**(b) The highest clean forearm platform.** "Clean" = elbows straight, hands joined (the Stance's closed platform,
hand gap 1.23), the forearm point within 0.15 of the target, and the platform's normal within 15° of the one the
pass needs (the bisector, for the nominal 72° pass).

- A straight arm puts the forearm point **1.39** studs from the shoulder joint. For a 30°-descending ball leaving at
  72°, the arms must point 39° below horizontal (the same 39° ANIM_BALL_CONTROL measured). The ball centre then sits
  about 0.15 below the shoulder joint and 1.7 ahead of it.
- Highest ball centre a straight platform carries with the pass leaving at exactly 72° (a mirror bounce):

  | Trunk | Hard flat ball (10° down) | Serve (30° down) | Lob (60° down) | Ball is this far ahead of the root |
  |---|---|---|---|---|
  | Stance (hips 1.6, 32° forward) | h −0.12 | +0.18 | +0.63 | 2.5 |
  | ReceiveContact key (hips 1.87, 22° forward) | +0.27 | +0.57 | +1.01 | 2.4–2.5 |
  | Tall, legs straight (hips 2.0, 18° forward) | +0.43 | +0.73 | +1.18 | 2.1–2.2 |
  | Bolt upright (hips 2.0) | +0.50 | +0.80 | +1.24 | 1.6–1.7 |

- Raising the arms further does not help: with the arms horizontal the bounce goes back over the player's head
  (pass elevation 150° for a 30° ball). That is `[FIVB-M]`'s "should not hit the ball above shoulder height".
- On the actual box-entry contacts, searching every posture (hips 1.4–2.0, trunk −10° … +36°) and a drawn-body step
  back of 0 / 0.5 / 1.0 / 1.5:

  | Entry at f | h | Hard flat (10°) | Serve (30°) | Lob (60°) |
  |---|---|---|---|---|
  | 2.6 | +0.51 | clean | clean | clean |
  | 2.2 | +0.74 | clean (hips 2.0) | clean | clean |
  | 2.0 | +0.85 | clean (hips 2.0, upright) | clean | clean |
  | 1.74 | +1.00 | **none** | clean only at hips 2.0, trunk upright | clean |
  | 1.4 | +1.20 | **none** | only with a 0.5 step back | clean only upright, leaning back 10° |
  | 1.0 | +1.43 | **none** | **none** | only with a 0.5 step back |
  | 0.5, 0 | +1.72, +2.01 | **none** | **none** | **none** |

- **So the highest clean forearm contact is h ≈ +0.85 (hard flat), +1.00 (serve), +1.20 (lob), and only standing
  fully tall and upright.** In the low, forward-leaning posture a defender is really in, it is about +0.6.
- **What the live solver does instead** (Stance + HighCentre key, platform IK, 30° ball):

  | Entry at f | h | Platform gap | Elbows | Head centre to ball centre |
  |---|---|---|---|---|
  | 1.74 | +1.00 | 0.01 | 126° | 1.23 (overlap) |
  | 1.4 | +1.20 | 0.28 | 150° (limit) | 0.89 |
  | 1.0 | +1.43 | 0.26 | 134° | 0.58 |
  | 0.5 | +1.72 | 1.29 | 150° | 0.61 |
  | 0 | +2.01 | 0.49 | 93° | 1.04 |

  The target the forearms are asked to reach is 0.06–0.39 stud from the shoulder joint (entry at f 1.4, 30° serve).
  The arms fold into a "chicken wing" (prior report §4.5: an emergency move, not a technique). This is the same "arms
  look like grabbing" fault the human named for side balls, at its worst.
- **Side finding (outside this prompt, for the Architect):** even at the sweet spot (f 1.4, h +0.2) the platform
  target is 0.67 (Stance) to 1.05 (contact key) from the shoulder, so the solve bends the elbows 79–129°. A straight
  platform would meet a ball about 1 stud further out (f 2.4). T-208's rigid platform will hit this.

**(c) Two hands overhead.** Body for the test: trunk leaning back 8° (Root +4, Waist +4), hips 1.4, hands solved per
side around the ball (`ArmReach.targets` style).

| Entry at f | h | Drawn-body step back needed for head clearance ≥ 1.55 | Hands apart (0.85 / 0.35 / 0.5): miss, right shoulder (pitch, roll, yaw), elbow | Hands joined (0.57 / 0.75 / 0.55): miss, elbow |
|---|---|---|---|---|
| 1.74 | +1.00 | 0 | 0.00, (71, 4, −55), 51° | 0.00, 64° |
| 1.4 | +1.20 | 0 | 0.00, (70, 14, −52), 84° | 0.00, 100° |
| 1.0 | +1.43 | 0 | 0.00, (81, 16, −50), 100° | 0.00, 124° |
| 0.5 | +1.72 | 0.3 | 0.00, (105, 13, −51), 83° | 0.00, 116° |
| 0 | +2.01 | 0.6 | 0.00, (131, 7, −60), 51° | 0.00, 97° |
| −0.5 | +2.29 | 1.0 (hips 1.6) | 0.00, elbow 36° | – |
| −1.0 | +2.58 | 1.4 (hips 1.8) | 0.00, elbow 17° | – |
| −1.5 and behind | ≥ +2.87 | not reached within 1.5 | – | – |

- Hands apart, started from a key with the elbows out (shoulders (100, 30, −30), elbows 95), the solve keeps the
  elbows out: 2.7–3.0 studs apart, outside the 2.0-wide torso.
- Hands joined: the rig's closest is 1.14 (hand centres; the parts touch).
- An entry at f 2.2 (h +0.74) is reached with the trunk upright (miss 0.00) but not with it leaning back 8° (0.17):
  below h 1.0 the hands variant needs a more upright trunk, and the platform is the better tool.
- Highest reach: a straight-up hand centre is at 4.84 in this posture (h +1.84) and 5.45 standing (h +2.45); the ball
  rides 0.5–0.9 above the hands.
- **Sideways, two hands overhead** (ball at f 1.0, h +1.43): no lean x ≤ 1.0; trunk tilt 20° toward the ball
  x ≤ 1.5; tilt 20° + hips 0.75 x ≤ 2.0–2.5; with T-208's 1.5 shuffle x ≤ 3.5–4.0. The platform's reach at high balls
  today is 2.13 with the arms folded (`side-receive/our_build.md` §2.2). (Hip shift modelled as the whole body moving;
  the real layer pins the feet.)

**(d) Summary.**

| | Highest clean contact | Lowest | Shape at a High contact |
|---|---|---|---|
| Forearm platform | h +0.6 (low posture) … +1.0 (serve, standing tall) … +1.2 (lob, upright) | floor | Elbows 126–150°, ball in the head |
| Hands overhead | h +2.0 with no step; +2.6 with a 1.4 step back | about +1.0 leaning back (+0.74 with the trunk upright) | Elbows 17–100°, ball 1.55–2.3 from the head |

The two overlap between about h +0.74 and +1.0. That is the switch band.

---

## 6. Design for our high zone

Cosmetic only. The receive stays the receive action. The real ball, its path (`TouchMath.buildReceive`), the box, the
touch time and the root never change. Only the drawn pose, the drawn body's offset and the existing draw-only cheat
change. Every number is `[I]` and a TUNE unless a source is named.

### 6.1 Selector

Inputs the layer already has in `ReceiveContact.frame`: `pc` (in the root's frame), `vIn` at `tc`, `tc − now`.

- `h = pc.Y − root.Y`; `v = |vIn|`; `x` = sideways from the root's centre line; `f` = ahead of the root.
- **Hands if `h ≥ HandsY`**, where `HandsY` = **1.0** for soft balls and **0.6** for hard-driven ones
  (`v ≥ DigSpeed` 70).
  - 1.0 = the Stance's forehead, the tall rig's chin, T-206's High-zone boundary, and the highest serve a clean
    platform reaches (§5.2 b). Sources: "above the forehead" `[LA84]`, "above the head" `[PAULO]`.
  - 0.6 = the shoulder line of the low posture and the highest hard ball a clean platform reaches from it. Source:
    "any hard driven ball shoulder height or higher" `[LA84]`.
- Hysteresis ± 0.1. Picked when the prediction forms; re-picked only when `pc` jumps more than `Repick` 1.5, and
  blended over `Inertia` 0.15 s like a zone re-pick. Never a half-way blend held at contact (arms midway between a
  platform and hands is neither).
- Below the switch nothing changes: today's platform, and T-208 when it lands.

### 6.2 The table: height × side × speed → what we draw

| `h` | Speed | Centre (x ≤ 1.0) | Side (1.0 < x ≤ 2.5) | Far side (x > 2.5) |
|---|---|---|---|---|
| ≤ +0.2 | any | Forearm platform (today) | T-208 | T-208 |
| +0.2 … switch | any | **High forearm:** hips rise to 2.0, trunk to ≤ 10° forward, platform formed early; arms never above 20° below horizontal | T-208 item 5: drop step, beside the body, ball-side shoulder up | T-208 shuffle |
| ≥ 1.0 | soft (v < 70) | **Overhead pass:** hands apart, above and in front of the forehead | Hips ≤ 0.75 and trunk tilt ≤ 20° toward the ball ("get behind it"), then overhead pass | T-208's shuffle (S ≤ 1.5) then overhead pass; past x 3.5–4.0 the shape is kept and the gap shows |
| ≥ 0.6 | hard (v ≥ 70) | **Overhead dig:** firm hands in front of the face, trunk leans back, no wrist motion | Overhead dig reaching: trunk tilt, no step (no time), outside shoulder round the ball | Shape kept, gap shows (real players go one-hand; excluded by "hands together") |
| ≥ +1.7 (f < 0.5: over or behind the head) | any | Drop step back first (drawn body back 0.3 at f 0.5, 0.6 at f 0, up to 1.4 at f −1.0), then as above | Same, plus the side rule | – |

### 6.3 Key values

**Body (a zone key added over the Stance, like today's High keys).**

| Joint | Stance | Overhead pass | Overhead dig |
|---|---|---|---|
| Root pitch | −14 | +4 (delta +18) | +4, rocking to +8 by tc + 0.1 |
| Waist pitch | −18 | +4 (delta +22) | +4, rocking to +8 |
| Trunk, total | 32° forward | 8° back | 8° → 16° back ("The body leans backwards" `[VC-ohd]`) |
| Root offset Y (hips) | −0.4 (hips 1.6) | −0.6 at tc − 0.1 (hips 1.4, "knees are bent" `[VC-ohp]`), rising to −0.4 through contact ("the legs push") | −0.6, rising to −0.3 ("The legs push upwards") |
| Root offset Z (drawn body back) | 0 | `clamp(0.6 − 0.6 f, 0, 0.6)`; up to 1.4 for f < 0 | same |
| Neck pitch | 20 | 30 (eyes on the ball) | 30 |
| Feet | Stance | Planted. If the back shift > 0.2: the Stance's rear foot (right) steps back 1.3 × the shift, like `StepOut`; on side balls the ball-side foot (T-208 item 5) | Planted; no step |

- **Head clearance rule:** at `tc` the ball centre is ≥ 1.55 from the head centre. If the pose can't give that, the
  drawn body moves back until it does (cap 1.5).
- A-197's "no drop on high balls" is replaced for the hands variants by the small knee bend above (0.2); the legs
  never straighten past `FootPin.Reach`.

**Arms and hand shapes.**

| | Overhead pass (soft) | Overhead dig, joined | Overhead dig, open (alternative) |
|---|---|---|---|
| Real shape | "wide open and closer together than when setting", wrists stiff `[VC-ohp]` | "Hands together & cup", thumbs behind `[AOC-drill]`; palm against palm `[MOBILE]` | "Blockers hands, not setters hands" `[AOC-ohd]` |
| Start key (before the IK) | Shoulders (100, 30, −30), Elbows 95, Wrists −30 | Shoulders (80, 0, −40), Elbows 110, Wrists −30 (a first guess; not run in the port) | as the pass |
| Hand offsets round the ball (Side / Down / Back) | **0.85 / 0.35 / 0.5** (hand centres 1.7 apart; the Set uses 1.0 / 0.3 / 0.5) | **0.57 / 0.75 / 0.55** (hands touching; the rig's closest is 1.14 between centres) | 0.85 / 0.2 / 0.7 (behind the ball, not under it) |
| Shoulder roll floor in the solve | 15 (elbows stay out: 2.6–3.0 apart) | none | 15 |
| Elbows at tc (port) | 51–100° | 64–124° | – |
| Through contact | Arms extend 0.35 stud along the pass's launch direction in 0.06 s, to elbows ≈ 15°; hands finish "palms to ceiling" | Arms straighten 0.25 stud up; "fingers … pointing back", wrists held at −30 | as joined |
| Contact point | Ball centre 1.55–1.9 from the head centre, 20–45° above the forward horizontal from the head | In front of the face: 1.55–1.7, 0–30° | as joined |
| Recoil (T-198) | none (soft) | Elbows give +15 and the trunk rocks back; **no** shoulder swing-back | as joined |

**Timing** (on the layer's existing clocks).

| Moment | Overhead pass | Overhead dig |
|---|---|---|
| Hands start up | tc − 0.6 (`ZoneLead`): "Hands should be up and ready as early as possible" `[LA84]` | As soon as the prediction forms; a reaction |
| Hands at forehead height, elbows out (the start key) | by tc − 0.3 | by tc − 0.1 |
| Hands onto the ball (IK) | from tc − 0.3 (`IkLead`), full by tc − 0.1 (`IkFull`) | same clocks; the last 0.1 s may turn 12° a frame (`LastRate`) as now |
| Feet | stopped ≥ 0.1 s before tc | never move |
| Contact | tc; hold the shape one frame | tc |
| Extension | tc → tc + 0.06 along the launch direction; hold to tc + 0.16 | tc → tc + 0.06 up; lean back to tc + 0.10 |
| Release | `IkRelease` 0.2, `BodyRelease` 0.35; step back to the Stance | same |

**The pass's real path fits.** The receive launches at about 50° (level camera, long pass) to 76° (camera pitched
fully, short pass) above horizontal along the facing, with the apex 6.4–16 studs above the contact [I from
`TouchMath.receiveVelocity`]. An overhead pass "extend[s] in direction of the target" and an overhead dig "deflect[s]
the ball upwards": both match. The arms' extension direction is the known launch velocity, so the hands point where
the ball goes.

### 6.4 Readability from the gameplay camera (12 back, 1.5 right, 10° down; port ray test [I])

| | Ball | Hands | Elbows |
|---|---|---|---|
| Today, platform at a High contact | Centre hidden by the head at f 1.0–1.74; bottom hidden | One hidden by the head or both by the torso at f 0.5–1.74 | Hidden or folded in front of the chest |
| Today, platform at the sweet spot | All sample points hidden by the head or torso | Both hidden | Both hidden (the known "platform can't be seen from behind") |
| Overhead pass, hands apart | Top, centre, left and right clear at every depth; bottom behind the head | Both clear at f ≤ 1.4; the left one behind the head at f 1.74 | Both clear, 2.7–3.0 apart: a "W" above the shoulders |
| Overhead dig, joined | Top, centre, sides clear; bottom behind the head | Left hand behind the head at f ≥ 0.5; both clear only over the head (f 0) | Inside the torso's width (1.5–2.1 apart): mostly hidden |

- **Hands apart with the elbows out is the most readable shape we have from behind.** ANIM_BALL_CONTROL §2 measured
  the same for `SetReady` (4 of 4 limbs, 100 %).
- The joined dig reads by the body, not the hands: the lean back, the head tipping, the ball popping straight up.
- **Risk: it can read as a Set.** Keep them apart by:
  1. height: the receive's hands meet the ball in front of the face or forehead; the Set extends to hands 5.04 high;
  2. width and stiffness: hands 1.7 apart against the Set's 2.0+, a 0.35-stud push against the Set's long extension
     and `SetFollow`;
  3. body: knees bent and the trunk leaning back against the Set's rise;
  4. the receive's own sound, VFX and (for hard balls) recoil, unchanged.
  This needs the human's eye in Studio: a strip of the high receive beside a real Set.

### 6.5 What stays as a visible gap

- x > 2.5 with no time, and anything past x 3.5–4.0: the hands stop short with their shape intact, plus the ≤ 0.5
  cheat (T-208's rule 7).
- Balls entering the box more than 1 stud behind the root (h > +2.6).
- Hard-driven balls at h 0.2–0.6 (chest, below the switch): the platform, standing no taller than the time allows.
  Real players "roll back" here `[TRIN-beach]`; the T-198 recoil already rocks the trunk back.

### 6.6 The conflict with "hands together", and the pick

The human (7:35 PM Dec 5): "the hands and are supposed ot be together and you are meant to do a deep lean to get under
the ball while keeping ur arms like a platform". He said it about forearm receives to the side.

- An **overhead pass** has the hands **apart**, around the ball `[VC-ohp]`.
- An **overhead dig** can have them **joined** in a cup `[AOC-drill]`; a **tomahawk** always does `[AVP-dig]`.
- A **forearm platform** above the shoulders is what coaches call wrong (§3.1), and on our rig it cannot keep its
  shape: the elbows fold to 126–150° (§5.2 b). So keeping the platform up there breaks "arms like a platform" too.

| Pick | High soft ball | High hard ball | For | Against |
|---|---|---|---|---|
| **P1 (recommended): real technique both ways** | Overhead pass, hands apart | Overhead dig, hands joined in a cup | What players do; best read from behind; hands joined wherever real technique joins them | Hands apart on served balls; can look like a Set |
| **P2: hands always together** | Joined hands overhead (tomahawk / cup) | Same | One rule, no exception to "hands together" | For a serve it is the emergency tool ("a big no-no" on the beach `[BAB-pass]`; no indoor source teaches it); one hand hidden behind the head from our camera at 4 of 5 depths |
| **P3: forearms at every height (today)** | Platform, taller, drop step | Platform | No new look | Wrong tool above the shoulders by every source; the arms fold; the ball is drawn inside the head |

**The pick to put to him:** P1 or P2, from a Studio grid of the same high balls drawn three ways (P1, P2, today).
Recommended **P1**, under his own rule "always prioritize real technique". If he wants no hands-apart receive at all,
P2 is the real-technique fallback, not P3.

A second, smaller question for him: whether a hands-up receive may look this close to a Set to an opponent (§6.4).

### 6.7 Task sketch (for the Architect to cut)

**Do** (lane A, after T-208's rigid platform, which owns the band below the switch):
1. Selector in `ReceiveContact` (pure): `h`, `v` → `platform | pass | dig`, with the hysteresis and re-pick rule.
   `Config.Anim.ReceiveContact.High = { HandsY = 1.0, HardHandsY = 0.6, Hysteresis = 0.1, … }`, behind a flag
   (0 = today).
2. Zone keys for the two variants (§6.3) and the back shift with head clearance.
3. Arms: route a hands variant through the per-side hands solve (`ArmReach.targets` + `ArmReach.solve`, as
   `BodyAnimator.luau:1513-1518` does for the Set) with the new offsets and the roll floor; the platform solve below
   the switch.
4. Extension along the launch direction after the touch; the recoil variant for the dig.
5. The one-shot: a `ReceiveHigh` contact / end key pair so the shot does not snap the arms back down to
   `ReceiveContact` (shoulders 66) at 0.05.
6. Replays, bots and remote players: same selector on the predicted contact (bots keep the closest approach until
   T-207).

**Rows** (30 / 60 / 144 fps):
- Selector table: an (h, v) grid gives the §6.2 variant; no flip inside the hysteresis band; a re-pick only past
  `Repick`.
- On the 10 Studio balls, a High grid (f 0 … 1.74 × x 0 … 2.5 × soft / hard) and T-206's 140 real contacts, at the
  touch frame:
  - each hand within 0.15 of its target on every in-reach hands contact;
  - elbows 15–130° at tc (never at the 150° limit);
  - ball centre ≥ 1.55 from the head centre;
  - hand centres 1.6–1.8 apart (pass) or ≤ 1.25 (joined dig); shoulder roll ≥ 15 (pass);
  - below the switch the output equals today's (and T-208's) exactly.
- No angle moves more than 12° a frame; planted feet move ≤ 0.03; Balance soles ≥ −0.05.
- The ball: default hash a1ba1027 unchanged; a replay with the flag on equals the flag off line for line.
- `tools/receive_coverage`: add a High × speed split (soft / hard) and a hands-miss column. **T-206 does not say how
  many of the 48 High contacts are serves and how many are spikes.**
- Mutants: selector always "platform"; the Set's offsets instead of the receive's; head clearance off; the hard-ball
  switch ignored; the extension along the facing instead of the launch direction.

**Studio** (`sync_stamp --deep`; input lock on then off; ShiftLock off; balls aimed in the live root's frame; an armed
press so the touch fires at the box entry):
- Balls: the three high balls (x −2.5 / 0 / +2.5 at h 1.8), one over the head (f 0.5), one high side at x 3.8, and two
  hard ones (≥ 90 studs/s at h 1.2, centre and x 2).
- Each drawn as P1, P2 and today; side, gameplay and opponent (front) cameras; contact frame and a 5-frame strip.
- Read back: hands on the ball at the touch frame; the ball not inside the head; the ball's top and at least one
  hand visible from the gameplay camera; the strip beside a real Set.
- Grid to the Architect for the human's pick.

---

## 7. Gaps and pages that could not be read

**Not found (named, not filled).**
- A height threshold as a number (percentage of height, or distance above the shoulder). Coaches give landmarks only.
- A ball speed at which coaches switch from forearms to hands. `[PAULO]` found speed did not predict the choice.
- Any indoor source that teaches the tomahawk for serve receive.
- Overhead-dig share and efficacy in the indoor game (the beach figures are `[LOPEZ-BEACH]`; `[PALAO09]` was abstract
  only).
- Overhand reception share in the women's indoor game, and any share after about 2016.
- A kinematic study of the overhead pass on reception or of the overhead dig (joint angles, contact time).
- Which foot steps back for a ball straight over the head.
- The split of T-206's 48 High contacts by speed.

**Could not be read.**
- ResearchGate, "Co-adaptation of ball reception to the serve…" (client error).
- volleytalk thread on FIVB and overhand reception (robots.txt unreachable).
- DOAJ record for `[RICYDE09]` (client error): the authors are not confirmed; the paper is cited by title and URL.
- thesportsdaily on the 2013–2016 rulebook (cross-host redirect, not followed): the fate of the 2012 proposal to
  disallow a finger double on serve reception is unverified.
- The FIVB beach rules 2025–2028: the FIVB page linked no PDF; the 2021–2024 text was read from a hosted copy.
- `[HB2]`: read at offsets 100,000–300,000 of 456,075 characters; the first and last parts were not searched.
- `[FIVB-M]`: the last 52,021 characters not read. "P 43: Overhand Reception" is a figure caption with no text.
- `[FIVB-R]`: the fetch tool paraphrased rule 9.2.3.2 instead of quoting it; the USAV rulebook's identical wording is
  quoted.
- `[RICYDE09]` Table 9: one cell came back from the fetch tool as 1,441 where the row total and the paper's 75.0 %
  need 1,411; the shares in §3.2 use 1,411.
- YouTube tutorials: no transcript available.
- `[AOC-ohd]`: page summary only (three keys); the video was not read.

**Port caveats.**
- All §5.2 numbers are offline `[I]`. The hip shift for side reach is modelled as the whole body moving.
- The camera test uses sample points against a head sphere (0.6) and the UpperTorso box only; arms and the lower body
  are not occluders.
- FK head top 5.19 against the measured 5.089.

---

## 8. Sources

| Code | Source | Grade | URL |
|---|---|---|---|
| FIVB-R | FIVB Official Volleyball Rules 2025–2028 | A | https://www.fivb.com/wp-content/uploads/2025/01/FIVB-Volleyball_Rules2025_2028-EN-v05.pdf |
| FIVB-G | FIVB Refereeing Guidelines and Instructions 2025 (CEV copy) | A | https://inside.cev.eu/media/bm4jik3r/new-guidelines-instructions-2025.pdf |
| USAV-R | USA Volleyball 2025–2027 Indoor Rules (abridged) | A | https://usavolleyball.org/wp-content/uploads/2025/09/2025-2027-USAV-Abridged-Indoor-Rules-Book_Online-FINAL.pdf |
| FIVB-B | FIVB Official Beach Volleyball Rules 2021–2024 (hosted copy) | A | https://fmvoley.com/media/52tce3df/fivb-beach_volleyball_rules_2021_2024-en.pdf |
| USAV-BC | USA Volleyball Beach Casebook 2025–26 | A | https://usavolleyball.org/wp-content/uploads/2026/04/25-26_USAV_BeachCasebook.pdf |
| BAB-rules | Better at Beach, what's legal with hand setting (quotes FIVB beach rules and the 2023 guidelines) | B | https://www.betteratbeach.com/blog/volleyball-rules-whats-legal-what-isnt-with-hand-setting |
| VC-ohp | Volleyball Canada, Overhand Passing skill description | A | https://volleyball.ca/uploads/Development/Coach/Skills/Overhand_Passing_for_e_module_skill_description.pdf |
| VC-ohd | Volleyball Canada, Overhand Defense skill description | A | https://volleyball.ca/uploads/Development/Coach/Skills/One_page_desc./DEV/English/Overhand_Defense_for_e_module_skill_description.pdf |
| VI-def | Volleyball Ireland, LTPD Defence card | A | https://www.volleyballireland.com/wp-content/uploads/2020/12/LTPD-Defence-card.pdf |
| HB2 | *The Volleyball Coaches Handbook Vol. 2* (Dunning, Bechard, Oldenburg, Johnson-Lynch, Brown, Rose, Flick-Williams: A; Mattox: B) | A / B | https://cdn1.sportngin.com/attachments/document/7aed-3100720/Coaches_Handbook_VOL2_Digital1_Final1.pdf |
| FIVB-M | FIVB Coaches Manual (Level 1), pp. 76–77, 98–100, 107–109 | A | https://www.fivb.com/wp-content/uploads/2024/03/FIVB_Coach_Manual_EN.pdf |
| LA84 | LA84 Foundation, *Volleyball Coaching Manual* (2008), pp. 124, 132–136 | B | https://www.mdthinducollege.org/ebooks/Athletics_training/Volleyball_Coaching_Manual_(2008)_214p_R20090426.pdf |
| ANDERTON | USA Volleyball, Carla Anderton, "So you want to be a great defender" | A | https://usavolleyball.org/resource/so-you-want-to-be-a-great-defender-learn-to-read-the-hitter/ |
| AOC-drill | Dani Busboom Kelly (Nebraska), "Overhead digging drill: Hands together & cup" | A | https://www.theartofcoachingvolleyball.com/overhead-digging-drill/ |
| AOC-ohd | Tod Mattox, keys to overhead digging (page summary) | B | https://www.theartofcoachingvolleyball.com/keys-to-overhead-digging/ |
| STONE-high | Jim Stone, how to pass the high ball | B | https://www.theartofcoachingvolleyball.com/how-to-pass-the-high-ball/ |
| HK-ohp | Becky Schmidt, *Volleyball: Steps to Success*, overhead passing excerpt | B | https://us.humankinetics.com/blogs/excerpt/overhead-passing |
| SASK | Sask Volleyball, overhead passing summary sheet | B | https://www.saskvolleyball.ca/wp-content/uploads/2021/06/OVERHEAD-PASSING-Smry-Details-UPDATED-04-04-20-1.pdf |
| LEBEDEW | Mark Lebedew, "New Rules Plus A Rule Proposal" (2012) | A | https://marklebedew.com/2012/12/18/new-rules-plus-a-rule-proposal |
| MIRET | Jim Miret, "Paradigm Shift: A Study in Passing" (AVCA), 2019 Women's World Championships | A | https://coachesinsider.com/volleyball/paradigm-shift-a-study-in-passing |
| PAULO | Paulo, Zaal, Fonseca, Araújo (2016), "Predicting Volleyball Serve-Reception", *Front. Psychol.* 7:1694 | A | https://pmc.ncbi.nlm.nih.gov/articles/PMC5089979 |
| EC2011 | "Variables that Predict Serve Efficacy in Elite Men's Volleyball with Different Quality of Opposition Sets", *J. Hum. Kinet.* (2018); 2011 European Championship, 3,292 serves | A | https://pmc.ncbi.nlm.nih.gov/articles/PMC5873346/ |
| RICYDE09 | "Estudio y análisis de la recepción en el Voleibol Masculino de Alto Rendimiento", *RICYDE* (2009); 2003 World League and European Championship, 2,257 receptions (authors not confirmed) | A | https://dialnet.unirioja.es/descarga/articulo/3019028.pdf |
| LOPEZ-BEACH | López-Martínez, Palao, Ortega, García-de-Alcaraz (2018), "Forma de ejecución y eficacia de la defensa en jugadoras de élite de voley playa femenino"; Beijing 2008, 1,836 digs | A | https://digitum.um.es/digitum/bitstream/10201/145540/1/FORMA%20DE%20EJECUCI%c3%93N%20Y%20EFICACIA%20DE%20LA%20DEFENSA%20EN%20JUGADORAS.pdf |
| PALAO09 | "Techniques used and efficacy of volleyball skills in relation to gender", *Int. J. Perform. Anal. Sport* 9(2), 2009 (abstract) | A | https://lida.sport-iat.de/ta/Record/4019182?lng=en |
| AVP-dig | AVP, Digging in Beach Volleyball 101 | B | https://avp.com/news/digging-in-beach-volleyball-101 |
| AVP-pass | AVP, Passing in Beach Volleyball 101 | B | https://avp.com/news/passing-in-beach-volleyball-101/ |
| MOBILE | mobilesport.ch (Swiss Federal Office of Sport), beach volleyball: tomahawk | B | https://assets01.sdd1.ch/assets/lbwp-cdn/mobilesport/files/1677782443/mobilesport-beach-volley--technique-tomahawk.pdf |
| TRIN-beach | Joe Trinsey, Beach Week: Digging Technique | B | https://smartervolley.substack.com/p/beach-week-digging-technique |
| BAB-pass | Better at Beach, how to bump a volleyball in beach volleyball | C | https://betteratbeach.com/blog/howtopassavolleyball |
| MCA | Montana Coaches Association, defence clinic notes (Aubrey Beaumont) | C | https://montanacoaches.com/wp-content/uploads/2024/07/MCA-Defense.pdf |
| MAHN | Mahn et al. (UNC, 2024), student poster, defensive hand position and hits to the face | C | https://our.unc.edu/wp-content/uploads/sites/1148/gravity_forms/82-7a1e4eb4503c5d81d3ea6318e2d31ced/2024/04/Mahn-Poster-2024.pdf |

Carried from the earlier reports without re-fetching: the FIVB Top Volley manual p. 29 (tomahawk), `[WEVZA]`, and the
spike-speed and reaction-time figures (`../receive-contact/volleyball_mechanics.md` §4.3, §5.1).
