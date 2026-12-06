# Side receive: measured biomechanics

Purpose: find measured numbers for how a passer's body moves when the ball arrives to the side, so the side-receive
animation has realistic proportions. This file covers biomechanics and quantitative studies only. Coaching cues and
the mapping to our code are covered elsewhere.

It builds on `../receive-contact/volleyball_mechanics.md`, which already has the Ridgway & Hamilton and Kapidžić joint
angles, the Paulo et al. displacement means (0.44 m forward/back, 0.57 m sideways) and the 69%/31% "behind the ball"
split. Those are repeated here only where they are needed for unit conversion or comparison.

Conventions:
- **H** = standing height. **LL** = leg length (ASIS to floor, the definition all the badminton lunge papers use).
  Where a paper gives only metres, I convert with the paper's own mean height. When a paper doesn't report height,
  I assume 1.80–1.90 m for elite volleyball players and mark the conversion **[I]**.
- **Knee flexion** is 0° when straight. The earlier volleyball papers report the *included* angle (180° when
  straight), so included = 180° − flexion. Both are given where it matters.
- **Grades:** **A** = peer-reviewed, measured. **B** = thesis, conference, university bulletin, government report, or
  coaching article with counted data. **C** = general or coaching opinion.
- **PROXY** = the data come from another sport or from an exercise, not from volleyball.
- **[I]** = my inference or arithmetic, not a number from a source.

Bottom line on coverage: **no published 3D study measures a volleyball pass or dig to the side** (trunk lateral
flexion, shoulder-line tilt, trunk yaw, or foot stagger). The volleyball numbers available are notational data (how
often players pass outside the body line, how far they move) and sagittal-plane joint angles for midline passes. All
frontal-plane body numbers below (lunge width, hip abduction, knee flexion of the lunging leg) are **proxies** from
badminton, squash and lateral-lunge exercise studies.

---

## 1. Lateral movement in serve receive and defence

### 1.1 Distance moved (volleyball, measured)
- **Paulo et al. 2016** (Frontiers in Psychology; 136 serve receptions in zones 1 and 5; 3D reconstruction from
  2 × 25 Hz cameras tracking the receiver's head; jump-float serves) [A]:
  - Lateral displacement **0.57 ± 0.43 m** (zone 1: 0.58; zone 5: 0.56). Longitudinal displacement **0.44 ± 0.43 m**.
  - Of the receivers who moved front–back, 61.5% moved forward and 38.5% backward.
  - Start position 6.84 ± 0.34 m from the net. Serve flight 1.05 ± 0.11 s.
  - 80% of receptions were underhand (forearm) and 20% overhand.
  - Subject heights are not reported. **[I]** At H = 1.80–1.90 m, the lateral move is about **0.30–0.32 H** and the
    longitudinal move about **0.23–0.24 H**. The SD is as large as the mean, so about one reception in six needs a
    sideways move of more than 1 m (about 0.55 H) **[I, assuming a roughly normal spread]**.
  - Measurement error: median calibration error 8 cm, with a maximum of 37 cm.
  - Source: https://pmc.ncbi.nlm.nih.gov/articles/PMC5089979
- **No step counts, step lengths or step types** are reported in any volleyball reception study I could reach. The
  head-tracking study above recorded position only.
- Context on total movement, not reception-specific [B]:
  - Polish League men cover 10.9 ± 0.9 m per rally (Mroczek et al. 2014, abstract,
    https://lida.sport-iat.de/dvv/Record/4032773?lng=en).
  - Liberos cover 514 ± 9 m of horizontal movement per scrimmage set (Yamada et al., Journal of Volleyball Sciences,
    abstract, https://www.jstage.jst.go.jp/article/jsvr/18/1/18_32/_article/-char/en).

### 1.2 Timing of the move (volleyball)
- **Benerink, Bootsma & Zaal 2015** (Scand J Med Sci Sports; 347 receptions by the Netherlands men's national team):
  - **Foot movement starts a constant time after the serve.**
  - **Arm movement onset is tied to time-to-contact.** It is "highly correlated to the serves' flight time".
  - The ms values are in the full text, which could not be retrieved (Wiley and ResearchGate both refused).
  - Sources: abstract and coverage at https://noldus.com/blog/movement-analysis-in-volleyball and
    https://umcg.studenttheses.ub.rug.nl/549 [A, abstract only].
- Paulo et al. 2016, citing Benerink: receivers need **about 300 ms** to start moving, against about 1.05 s of serve
  flight [A].
- **[I]** The feet move in roughly the window from 0.3 s after the serve until contact. That is about 0.75 s for a
  jump-float serve, or about 0.2–0.45 s for a power jump serve (0.52–0.82 s flight; see the earlier file). The arm
  move is a separate, late event tied to contact.
- **Badminton split step (PROXY)**, Shishido & Nishijima 2025 (PLOS ONE; 4 world-top men, 148 scenes, 2023 World
  Championships) [A]:
  - First foot leaves the ground **0.24–0.25 ± 0.03–0.06 s** after the opponent's hit.
  - Split-step stance width is **0.51–0.52 H** (about 0.95–1.0 LL **[I]**).
  - Source: https://pmc.ncbi.nlm.nih.gov/articles/PMC11698525/
- **Elite volleyball dig (spike defence)**, Yoshida & Nishi 2019 (Shitennoji University Bulletin; 34 excellent
  forearm digs from 6 matches of the 2011 Men's World Cup; 3D DLT) [B, abstract only]:
  - Liberos did a **pre-jump (split step) before the hit in nearly all trials**.
  - Their hips moved up and down, rising close to the moment of the hit.
  - Receivers touched 42% of the 477 unblocked spikes, and only 14% became counter-attacks.
  - The full PDF holds the joint angles but could not be fetched (signed redirect URL too long for the fetch proxy).
  - Source: https://shitennojiuniversity.repo.nii.ac.jp/records/287

### 1.3 Step patterns: side shuffle, crossover, lunge
- **No volleyball reception study counts step types.** The closest measured data come from the volleyball *block*
  (PROXY within volleyball), via the review at https://www.redalyc.org/pdf/3010/301023507003.pdf [A, review]:
  - Lobietti et al. 2005 (6 men, drill). Total movement-plus-jump time: cross-step **1.52 s**, single slide
    **1.56 s**, slide-cross 1.98 s, double slide 2.08 s.
  - **Frontality** (how far the body is turned from facing the net) at jump-off: **5–7°** for slide steps against
    **18–21°** for cross steps.
  - Lateral drift during flight: about 10 cm for the slide and about 28 cm for cross techniques.
  - Buekers 1991, over 3.0 m: the slide is best over short distances and the cross-over over longer ones.
    Cox 1982 and Kwak 1989, over 2.7 m: the cross-over is faster.
  - **[I]** For animation: a shuffle keeps the pelvis square (within about 5–7° of facing). A crossover turns it about
    20° toward the direction of travel.
- **Tennis (PROXY)** [C], from a coaching article that compiles tracking data
  (https://itpa-tennis.org/uploads/3/4/3/0/34309546/doug_eng_modern_tennis_movement_learning_from_rafael_nadal.pdf):
  - About 70% of movement is lateral, and 80% of movements on clay cover less than 2.5 m.
  - Shuffling is used for moves under about 2 m.
  - Elite players reach either sideline in 2–3 strides, and a shuffle covers about 30% less distance than a reverse
    crossover.
- **Badminton lunge phases (PROXY)**:
  - Kuntze et al. 2010 (J Sports Sci; 9 men, H = 1.79 m; lunge distance fixed at 1.5 LL) [A]
    (https://scispace.com/pdf/a-biomechanical-analysis-of-common-lunge-tasks-in-badminton-23tid3loye.pdf):
    - Stance phase **0.62–0.63 s** for kick and step-in lunges, 0.78 s for the hop lunge.
    - Approach speed 2.65–2.74 m/s.
    - Lunges are about 15% of all movements in competitive singles.
  - 2026 fatigue/direction study (24 men, H = 1.76 m) [A]
    (https://pmc.ncbi.nlm.nih.gov/articles/PMC13747745):
    - **Braking phase** (foot contact to peak knee flexion) **0.20–0.22 s**.
    - Recovery 0.40–0.42 s.
- **Volleyball reception modes** (Paulo, Davids & Araújo 2017/18, Int J Sports Sci Coach; 741 receptions, 2014 World
  League Finals) [A] (https://core.ac.uk/download/84149323.pdf):
  - Receptions were coded as overhand, **underhand-frontal** or **underhand-lateral**. The paper doesn't define
    "lateral" in the retrievable text.
  - Power jump serve received underhand-frontal was the most frequent serve/reception pairing (34%).
  - Receiving a jump-float serve with an overhand or underhand-lateral pass was associated with higher odds of
    winning the final set.
  - The per-mode percentages are in supplementary tables that were not retrievable.

### 1.4 How often receivers pass outside the midline
- **Miret, 2019 Women's World Championships** (AVCA *Coaching Volleyball*; 3,255 receptions from 8 teams; video
  coding) [B]:
  - Passers got **behind the ball 69%** of the time.
  - **31%** of the time the ball was outside the body line or the passer had to open away from the target.
  - Pass ratings were higher when the passer was behind the ball, but no rating values are given.
  - Source: https://coachesinsider.com/volleyball/paradigm-shift-a-study-in-passing
- A forum summary of the same study gives 70% centre-line and 30% angled platform, with ratings of 2.69 vs 2.36 on a
  0–3 scale. John Forman could not verify these numbers. Marko Majstorovic's separate count gives **52% midline, 43%
  angled, 5% other** (falling or one knee down). Both reported at
  https://coachingvb.com/reacting-to-a-study-on-serve-reception/ [C, unverified].
- **[I]** For our design: one-third to nearly half of elite receptions are taken off the midline, so the side receive
  is a primary animation, not an edge case.

---

## 2. Lateral lunge kinematics (PROXY: badminton, squash, exercise lunges)

### 2.1 Lunge width (foot displacement)
| Task | Measured width | In body units | Source |
|---|---|---|---|
| Lateral lunge exercise, self-selected | ≈ standardized 60% H (no significant difference, p = 0.063) | **≈ 0.60 H** | Riemann et al. 2013, J Sports Med Phys Fitness, n = 32 [A, abstract] |
| Side lunge exercise, preferred, "left toe to right heel" | M 99.3 ± 4.9 cm (H 175.9); F 98.4 ± 5.8 cm (H 166.4) | **0.56 H (M), 0.59 H (F)** [I division] | Escamilla et al. 2022, IJSPT, n = 16 [A] |
| Badminton lunge, protocol distance | 1.5 LL | **≈ 0.80–0.83 H** [I, if LL ≈ 0.53–0.55 H] | Kuntze 2010; several later studies [A] |
| Badminton maximum one-step lunge, left-forward | Elite 149.2 ± 9.6 cm; intermediate 144.6 ± 9.0 cm (H 176 cm) | **0.85 H / 0.82 H** [I division] | Lam et al. 2017, J Foot Ankle Res [A]. Landmark not defined |
| Badminton maximum lunge, 3 forward directions | 2.07–2.15 ± 0.25–0.30 m (H 169.3 cm) | 1.22–1.27 H [I division] | Hu et al. 2015, PLOS ONE [A]. Probably measured from a start line with body travel included, so not comparable to the row above |
| Badminton split-step (ready) stance | 0.51–0.52 H | **≈ 0.52 H** | Shishido & Nishijima 2025 [A] |
| Y-balance posterolateral reach of the free foot while balanced on one leg | 102.3–102.4 ± 10.5–11.0 % LL | **≈ 1.0 LL** | Female collegiate volleyball players, n = 134 [A] |

- **[I]** Reading across the table: a comfortable lateral lunge from a narrow start is about **0.55–0.60 H** of foot
  travel. A sport lunge reaches **0.8–0.85 H**. A one-legged free-foot reach is about **1.0 LL (≈0.53 H) measured from
  the stance foot**.

### 2.2 Lunging-leg knee flexion
| Task | Peak knee flexion (0° = straight) | Included angle [I] | Source |
|---|---|---|---|
| Lateral lunge exercise | 65.1° max; range 58.2° | ≈ 115° | Pawar et al. 2026, Rehabilitación, n = 10 [A] |
| Side lunge exercise, protocol | 0 → **100°** (target depth) | 80° | Escamilla 2022 [A] (a task constraint, not a free measurement) |
| Lateral vs forward lunge | Lateral has **12.8% less** knee flexion and **83.5% more ankle dorsiflexion** than forward | — | Riemann 2013 [A, abstract] |
| Badminton forehand/backhand forward lunge, 1.5 LL | **70.0–72.5°** (pre-fatigue); 64.7–67.9° fatigued | 108–115° | 2026 fatigue study, 24 men [A] |
| Badminton forward lunge by sex | Men **86.7–88.6°**; women 71.8–75.4° | 91–108° | Direction/gender study, n = 32 [A] |
| Badminton lunge, in vivo fluoroscopy | 57–62° braking; 64° with toe-out | 116–123° | DFIS study, 10 women, H 164.5 cm [A] |
| Badminton, at foot contact | 28–34° | 146–152° | Split-step lunge study, 18 men [A] |
| Squash forward lunge | **107–112°** | 68–73° | Sinclair et al. 2017, Kinesiology, 12 men [A] |
| (Comparison) volleyball midline forearm pass at contact | ≈ 27–33° | 147–153° | Ridgway & Hamilton; Kapidžić (earlier file) [B/A] |

- **[I]** The lunging knee lands at about 30° flexion and bends to about **60–90° within about 0.2 s** (the braking
  phase). Squash-depth lunges reach about 110°. A passer on a side ball is far less deep than a badminton lunge
  unless the ball is low.

### 2.3 Hip abduction
| Task | Hip abduction | Source |
|---|---|---|
| Badminton lunge, **peak** during stance, 1.5 LL | Forehand **50.0 ± 8.1°**, backhand **44.4 ± 7.3°** (pre-fatigue); 40–44° fatigued | 2026 fatigue study [A] |
| Badminton lunge, **at foot contact** | 31.3–33.4 ± 4.5–7.1° | Split-step lunge study [A] |
| Badminton lateral (backhand-side) jump-smash landing | 32.7–40.2 ± 1.0–1.6° at contact | Hung et al. 2020, JSSM, 16 elite men [A] |
| Squash forward lunge | 11.3–14.7 ± 9° | Sinclair 2017 [A] |
| Normal passive hip abduction ROM, healthy adults | Women 42° (35–50); men 40° (33–47) | Svenningsen et al. 1989, Acta Orthop Scand, n = 206 adults [A] |

- **[I]** Measured dynamic peaks in deep badminton lunges sit at **44–50°**. These are Cardan angles taken with the hip
  flexed about 80°, which is why they can exceed the standing passive range of about 40–42°. Our rig's 50° clamp is
  therefore at the very top of human data. A side-receive lunge should peak around **30–40°** on the lunging hip, and
  touch 45° only on the widest emergency reach.
- Hip flexion at the same time: peak 72–86° in badminton lunges (fatigue study) and 75–80° (direction/gender study).
  At foot contact it is 22–26° (split-step study).
- Hip external rotation at peak: 13–20° (fatigue study). A toe-out of 20° increases knee flexion by about 2–3° (DFIS
  study).

### 2.4 Trailing leg, trunk lean, pelvis drop, centre-of-mass shift
- **Trailing leg angle: no measured value found** in any study reached. The badminton papers instrument only the
  lunging (racket-side) leg. **Gap.**
- **Trunk lateral lean in a lateral lunge: no measured value found.**
  - The Uplift side-lunge metric set lists "trunk lean" as an output but gives no norms
    (https://docs.uplift.ai/biomechanics/activities/lunge/side) [C].
  - Escamilla 2022 constrained forward trunk tilt to **0–20°** at the bottom of the side lunge [A, protocol].
  - Badminton step-forward lunge literature describes the trunk at about **45° forward** with the thigh horizontal
    (Nadzalan et al. 2017, via the scoping review) [A, review].
  - **Gap** for frontal-plane trunk lean.
- **Pelvis drop (obliquity): not quantified.** Pawar 2026 reports that pelvic tilt was "higher" in the lateral lunge
  than in walking, but gives no number [A]. **Gap.**
- **Centre-of-mass lateral shift: not quantified for a lateral lunge.** **Gap.**
  - **[I]** Geometry: if the pelvis ends over the midpoint of a 0.6 H stance, it has moved about 0.3 H. If it ends
    two-thirds of the way toward the lunging foot (what the 60–90° lunging-knee flexion and a straighter trailing leg
    imply), it has moved about 0.4 H.
- **Knee valgus/varus during a lateral lunge** (useful as a visual limit):
  - Pawar 2026 reports knee "abduction" up to 34° (range 38.5°) in the lateral lunge, against 8° in walking. This
    value is large and probably inflated by crosstalk from knee flexion **[I]**.
  - Badminton lunge "knee varus" peaks are 22–32° (fatigue study).
  - Animators should not reproduce these values literally. They come from marker crosstalk, not true knee bending.

---

## 3. Volleyball dig and pass kinematics for balls to the side

What exists (all sagittal-plane, midline passes unless stated):
- Ridgway & Hamilton (ISBS), Kapidžić et al. 2014, Marryatt & Holt, Sellari et al. These are in the earlier file:
  - Elbow 172° at contact.
  - Trunk forward lean about 20°.
  - Upper arm 51–75° to the trunk.
  - Knee included angle 147–153°.
  - Centre of gravity about 95 cm high at contact.
- **Atan, Açıkada & Aşçı 2003** (Hacettepe J Sport Sci; 3D APAS; 6 Super League vs 6 First League men, H ≈ 1.82 vs
  1.76 m) [A, abstract only]:
  - At contact, the knee angles and centre-of-mass height differed between levels (Super League lower).
  - The elbow, shoulder and trunk angles did not differ.
  - The tables were not in the retrievable text.
  - Source: https://dergipark.org.tr/tr/download/article-file/151386
- **PUCP serve-reception protocol** (Proc IMechE Part P, 2025; IMUs, force plates, video) [A, abstract]:
  - Left/right knee and shoulder angles are reliable (ICC > 0.88).
  - **Professionals moved with more left–right limb symmetry and less variance than amateurs.** This is the only
    measured statement on frontal-plane symmetry in reception.
  - No angle values in the abstract.
  - Source: https://lida.sport-iat.de/ta/Record/4093489?lng=en
- **Yoshida & Nishi 2019**: 3D DLT of 34 elite World Cup digs. The joint angles are in the full text, which could not
  be retrieved (see 1.2).
- **Trunk lateral flexion, inside-shoulder drop in degrees, platform roll angle, trunk yaw on side balls: no measured
  values found** in any database, thesis or conference paper I reached. Searches covered ISBS proceedings, PMC, JSSM,
  Frontiers, J-STAGE, DergiPark and Google-indexed theses. **Gap.** Coaching sources describe the motion ("drop the
  inside shoulder", "rotate around the trunk") without numbers; see the earlier file, section 2.3.
- **[I]** Geometry for the inside-shoulder drop. The platform face must roll so its normal points at the target.
  - If the passer's chest faces the ball direction and the target is θ off to the inside, the shoulder line rolls by
    about θ. A biacromial width of about 0.23 H (JANAIR data, section 6) and a roll of θ drop the inside shoulder
    about 0.23 H × sin θ below the outside one.
  - θ = 15–30° gives **0.06–0.11 H**, about 11–21 cm on a 1.85 m player. This is an estimate to check against video,
    not a measured value.

---

## 4. Feet level or staggered? Trunk toward the ball or toward the target?

- **Foot position (parallel vs staggered) on side balls: no measured data found.** **Gap.**
  - The only measured volleyball foot widths found are from the *block*: 32.5 ± 6.8 cm (commit) vs 41.3 ± 5.8 cm
    (read block) at take-off (Lobietti, Fantozzi & Merni 2006, ISBS, 4 U-18 men,
    https://ojs.ub.uni-konstanz.de/cpa/article/view/244/203) [B, PROXY].
  - Coaching sources in the earlier file say to brake with the foot nearer the target slightly forward (Volleyball
    Canada).
  - **[I]** Read together with the 31% "open away from target" figure, the default is level feet with a slight
    target-side lead. A stagger appears when the passer opens or crosses over.
- **Trunk rotation: no degree values measured for volleyball reception.** **Gap.** Indirect measured evidence:
  - Miret 2019: 31% of elite receptions involve the ball outside the body line or the body opened away from the target
    [B].
  - Paulo 2017/18: "underhand-lateral" is a distinct coded reception mode at World League level [A].
  - PROXY: volleyball cross-step footwork leaves the body turned 18–21° from frontal at jump-off, against 5–7° for
    slide steps (Lobietti 2005, via review) [A, review].
  - PROXY (tennis): no significant trunk-kinematic difference between open and square stance forehands at impact (11
    players; https://www.bisp-surf.de/Record/PU199907400497) [A, abstract, no degrees].
  - **[I]** A shuffle approach keeps the hips within about 5–10° of square to the target. The trunk then yaws toward
    the ball by the amount the arms need (see section 5). A crossover approach starts the side receive with the pelvis
    already about 20° open.

---

## 5. Maximum lateral reach for a two-arm pass

- **No study measures this directly** (lateral contact distance from the midline as a fraction of H, with or without
  a step). **Gap.**
- **[I] Geometric estimate.** It uses the measured body proportions (section 6), the measured stance widths
  (section 2.1) and the midline pass angles (earlier file):
  - Shoulder to contact point: humerus 0.19 H + radius 0.14 H − 7 cm contact offset (about 0.04 H) ≈ **0.29 H**.
  - With the arms about 60° from the trunk and the trunk yawed 30–45° toward the ball, the platform centre sits about
    0.29 H × sin 60° × sin(30–45°) ≈ **0.13–0.18 H** lateral to the sternum.
  - Lateral trunk lean of 10–20° (assumed; not measured) moves the shoulders a further 0.25 H × sin(10–20°) ≈
    **0.04–0.09 H**.
  - **Feet planted** (ready stance about 0.30–0.52 H wide; pelvis shifted over the outside foot, which is half the
    stance width, 0.15–0.26 H): contact reaches about **0.3–0.5 H** from the starting midline (about 0.55–0.95 m on a
    1.85 m player).
  - **One lateral lunge step** (foot moves about 0.55–0.6 H; pelvis moves about 0.3–0.4 H): contact reaches about
    **0.5–0.65 H** (about 0.9–1.2 m).
  - **Sport-depth lunge** (0.8–0.85 H wide, badminton-like, hip abduction 40–50°, at our rig limit): about **0.65–0.75 H**.
  - Beyond that: crossover or run, then one-arm play or dive (earlier file, section 4.4).
  - Cross-check: Paulo's mean lateral move of 0.57 m (about 0.3 H) falls in the feet-planted or short-shuffle range.
    His +1 SD case, 1.0 m (about 0.55 H), needs a step.

---

## 6. Body proportions used for conversion

From the JANAIR Cockpit Geometry report, vol. II (1969), which compiles Drillis & Contini, Dempster and Hertzberg
(US aircrew, mean stature 175.6 cm); fractions computed by me
(https://apps.dtic.mil/sti/pdfs/AD0716396.pdf) [B]:

| Dimension | ≈ fraction of H |
|---|---|
| Acromion (shoulder) height | 0.82 |
| Crotch height | 0.48 |
| Knee joint height | 0.26 |
| Biacromial breadth | 0.23 |
| Bideltoid breadth | 0.26 |
| Humerus | 0.19 |
| Radius (forearm) | 0.14 |
| Hand | 0.11 |
| Femur + tibia | ≈ 0.48 |
| Arm reach, fingertip to back, shoulders forward | 0.56 |

- ASIS height (the "LL" in the lunge papers) is not in this table. **[I]** About 0.53–0.55 H is a typical value; it
  is used only to convert "1.5 LL".

---

## 7. Table of all numbers

| # | Quantity | Value | Body-unit form | Subjects | Source | Grade | Proxy? |
|---|---|---|---|---|---|---|---|
| 1 | Receiver lateral displacement, serve receive | 0.57 ± 0.43 m | ≈ 0.30–0.32 H [I] | Elite men, 136 receptions, H not reported | Paulo 2016 | A | no |
| 2 | Receiver longitudinal displacement | 0.44 ± 0.43 m; 61.5% forward | ≈ 0.23–0.24 H [I] | same | Paulo 2016 | A | no |
| 3 | Jump-float flight time | 1.05 ± 0.11 s | — | same | Paulo 2016 | A | no |
| 4 | Movement onset after serve | ≈ 300 ms | — | NED national team | Benerink 2015 via Paulo | A (cited) | no |
| 5 | Foot onset vs arm onset | feet: constant after serve; arms: scaled to time-to-contact | — | 347 receptions | Benerink 2015 | A (abstract) | no |
| 6 | Behind the ball vs outside body line or opened | 69% / 31% | — | 3,255 receptions, 2019 Women's WCh | Miret | B | no |
| 7 | Midline / angled / other | 52% / 43% / 5% | — | elite (unspecified) | Majstorovic via Forman | C | no |
| 8 | Underhand-frontal + power jump serve | 34% of serve/reception pairings | — | 741 receptions, 2014 World League | Paulo 2017/18 | A | no |
| 9 | Dig: pre-jump before hit | "nearly all" trials | — | 34 elite digs, 2011 World Cup | Yoshida & Nishi 2019 | B (abstract) | no |
| 10 | Unblocked spikes touched / converted | 42% / 14% | — | 477 spikes | Yoshida & Nishi 2019 | B | no |
| 11 | Split-step stance width | 0.51–0.52 H | 0.52 H | 4 world-top badminton men | Shishido & Nishijima 2025 | A | PROXY |
| 12 | Split-step reaction (hit → foot off) | 0.24–0.25 s | — | same | same | A | PROXY |
| 13 | Lateral lunge width, self-selected | ≈ 60% H | 0.60 H | 32 adults | Riemann 2013 | A (abstract) | PROXY |
| 14 | Side lunge width (toe to heel) | 99.3 / 98.4 cm | 0.56 / 0.59 H [I] | 16 adults, H 176 / 166 cm | Escamilla 2022 | A | PROXY |
| 15 | Badminton lunge protocol distance | 1.5 LL | ≈ 0.80–0.83 H [I] | many studies | Kuntze 2010 etc. | A | PROXY |
| 16 | Badminton max one-step lunge | 149.2 / 144.6 cm | 0.85 / 0.82 H [I] | 11 elite / 15 intermediate, H 176 | Lam 2017 | A | PROXY |
| 17 | Badminton max lunge (other method) | 2.07–2.15 m | 1.22–1.27 H [I] | 15 men, H 169 | Hu 2015 | A | PROXY |
| 18 | Free-foot posterolateral reach on one leg | 102% LL | ≈ 1.0 LL | 134 female collegiate volleyball | Y-balance study | A | partial (volleyball players, not a game task) |
| 19 | Lateral lunge peak knee flexion | 65.1° | included ≈ 115° | 10 adults | Pawar 2026 | A | PROXY |
| 20 | Side lunge knee range (protocol) | 0–100° | — | 16 adults | Escamilla 2022 | A | PROXY |
| 21 | Lateral vs forward lunge | −12.8% knee flexion; +83.5% ankle dorsiflexion | — | 32 adults | Riemann 2013 | A | PROXY |
| 22 | Badminton lunge peak knee flexion | 70–72.5° (64.7–68° fatigued) | included 108–115° | 24 men, H 1.76 | Fatigue study 2026 | A | PROXY |
| 23 | Badminton lunge peak knee flexion by sex | M 86.7–88.6°; F 71.8–75.4° | — | 16 M (1.78) + 16 F (1.64) | Direction/gender study | A | PROXY |
| 24 | Badminton knee flexion (fluoroscopy) | 57–64° | — | 10 F, H 1.645 | DFIS study | A | PROXY |
| 25 | Badminton knee flexion at foot contact | 28–34° | — | 18 men, H 1.73 | Split-step lunge study | A | PROXY |
| 26 | Squash forward lunge peak knee flexion | 107–112° | included 68–73° | 12 men, H 1.74 | Sinclair 2017 | A | PROXY |
| 27 | Badminton lunge peak hip abduction | 44.4° BH / 50.0° FH | — | 24 men | Fatigue study 2026 | A | PROXY |
| 28 | Badminton hip abduction at foot contact | 31–33° | — | 18 men | Split-step lunge study | A | PROXY |
| 29 | Badminton lateral jump-smash landing hip abduction | 32.7–40.2° | — | 16 elite men, H 1.74 | Hung 2020 | A | PROXY |
| 30 | Squash forward lunge hip abduction | 11–15° | — | 12 men | Sinclair 2017 | A | PROXY |
| 31 | Normal passive hip abduction | 40° M / 42° F | — | 206 adults | Svenningsen 1989 | A | n/a |
| 32 | Badminton lunge peak hip flexion | 72–86° | — | 24 men; 32 M+F | Fatigue; direction/gender | A | PROXY |
| 33 | Badminton lunge braking phase (contact → peak knee flexion) | 0.18–0.22 s | — | 24 men | Fatigue study 2026 | A | PROXY |
| 34 | Badminton lunge stance phase | 0.57–0.78 s | — | 9 + 24 men | Kuntze 2010; Fatigue study | A | PROXY |
| 35 | Side lunge forward trunk tilt (protocol limit) | 0–20° | — | 16 adults | Escamilla 2022 | A | PROXY |
| 36 | Block footwork frontality at jump-off | slide 5–7°, cross 18–21° | — | 6 men | Lobietti 2005 via review | A (review) | PROXY (volleyball block) |
| 37 | Block lateral total time | cross 1.52 s, slide 1.56 s | — | 6 men | Lobietti 2005 via review | A (review) | PROXY |
| 38 | Block take-off foot width | 32.5 ± 6.8 / 41.3 ± 5.8 cm | ≈ 0.17 / 0.22 H [I] | 4 U-18 men | Lobietti 2006 ISBS | B | PROXY |
| 39 | Tennis lateral share; short moves | 70% lateral; 80% < 2.5 m; shuffle < 2 m | — | ATP tracking compilation | Eng (ITPA) | C | PROXY |
| 40 | Badminton lunges as % of movements | ≈ 15% | — | singles | Kuntze 2010 | A | PROXY |
| 41 | Body proportions | see section 6 | — | US aircrew | JANAIR 1969 | B | n/a |
| — | Trunk lateral flexion, shoulder drop, platform roll, trunk yaw (side pass) | **not found** | — | — | — | — | Gap |
| — | Foot stagger on side balls | **not found** | — | — | — | — | Gap |
| — | Trailing-leg angle, pelvis drop, COM shift in lateral lunge | **not found** | — | — | — | — | Gap |
| — | Max lateral passing reach | **not found**; [I] 0.3–0.5 H planted, 0.5–0.65 H one step | — | — | — | — | Gap |

---

## 8. Gaps and what would close them
1. **Frontal-plane volleyball pass data.** No paper gives trunk lateral flexion, shoulder roll, trunk yaw or foot
   stagger for side passes. The best route is **frame-by-frame measurement of broadcast or slow-motion video** of
   elite side passes, done by us. Yoshida & Nishi's full PDF (3D DLT, 34 elite digs) may contain dig joint angles; the
   human could download it from the Shitennoji repository link.
2. **Benerink 2015 ms values** for foot and arm onset (full text paywalled).
3. **Paulo 2017/18 supplementary tables** give the share of "underhand-lateral" receptions (not retrieved).
4. **Lateral-lunge trunk lean and pelvis drop.** No source was retrievable. Badminton papers record lower limbs only.

## 9. Not retrievable (noted, not used for numbers)
- Benerink et al. 2015, full text (Wiley, ResearchGate, Semantic Scholar and Academia all refused).
- Yoshida & Nishi 2019 PDF (redirect URL rejected by the fetch proxy).
- PUCP serve-reception protocol PDF (bot wall); used the abstract only.
- Atan et al. 2003 results tables (only the abstract and introduction were extractable).
- Williams et al. 2010, junior squash lunge (ISBS): knee angles named but not given in the text.
- Hacettepe "cross step vs side step to double block" (Turkish); RG pages for squash lunge, side-lunge PFJ and
  lateral-lunge knee moments.

## 10. Sources
- Paulo, Zaal, Fonseca, Araújo 2016, Predicting Volleyball Serve-Reception, Front Psychol: https://pmc.ncbi.nlm.nih.gov/articles/PMC5089979
- Paulo, Davids, Araújo 2017/18, Co-adaptation of ball reception to the serve, IJSSC: https://core.ac.uk/download/84149323.pdf
- Benerink, Bootsma, Zaal 2015 (abstract and coverage): https://noldus.com/blog/movement-analysis-in-volleyball ; https://umcg.studenttheses.ub.rug.nl/549 ; https://onlinelibrary.wiley.com/doi/10.1111/sms.12384 (not retrievable)
- Miret, Paradigm shift: a study in passing (AVCA): https://coachesinsider.com/volleyball/paradigm-shift-a-study-in-passing
- Forman, Reacting to a study on serve reception: https://coachingvb.com/reacting-to-a-study-on-serve-reception/
- Sanny, A study in passing locations (AVCA; no midline data in text): https://www.avca.org/blog/a-study-in-passing-locations/
- Yoshida & Nishi 2019, Digging techniques of elite men's volleyball players: https://shitennojiuniversity.repo.nii.ac.jp/records/287
- Atan, Açıkada, Aşçı 2003, forearm pass kinematics: https://dergipark.org.tr/tr/download/article-file/151386
- Serve-reception testing protocol (Proc IMechE P, 2025): https://lida.sport-iat.de/ta/Record/4093489?lng=en
- Mroczek et al. 2014 (abstract): https://lida.sport-iat.de/dvv/Record/4032773?lng=en
- Yamada et al., horizontal movement in scrimmage (abstract): https://www.jstage.jst.go.jp/article/jsvr/18/1/18_32/_article/-char/en
- Trinsey, Outside angles / inside angles (no numbers): https://smartervolley.substack.com/p/outside-angles-inside-angles
- Blocking review (Lobietti 2005, Buekers 1991, Cox 1982, Kwak 1989): https://www.redalyc.org/pdf/3010/301023507003.pdf
- Lobietti, Fantozzi, Merni 2006, ISBS block: https://ojs.ub.uni-konstanz.de/cpa/article/view/244/203
- Shishido & Nishijima 2025, badminton split-step: https://pmc.ncbi.nlm.nih.gov/articles/PMC11698525/
- Badminton fatigue × lunge direction 2026: https://pmc.ncbi.nlm.nih.gov/articles/PMC13747745 ; https://www.frontiersin.org/journals/bioengineering-and-biotechnology/articles/10.3389/fbioe.2026.1967879/full
- Badminton split-step on forecourt lunging: https://pmc.ncbi.nlm.nih.gov/articles/PMC11117488
- Badminton direction and gender: https://pmc.ncbi.nlm.nih.gov/articles/PMC12369038/
- In vivo knee (DFIS) badminton lunges: https://pmc.ncbi.nlm.nih.gov/articles/PMC10768190/
- Badminton lunge scoping review: https://pmc.ncbi.nlm.nih.gov/articles/PMC7648456/
- Kuntze, Mansfield, Sellers 2010: https://scispace.com/pdf/a-biomechanical-analysis-of-common-lunge-tasks-in-badminton-23tid3loye.pdf
- Hu et al. 2015, maximum lunge plantar loads: https://journals.plos.org/plosone/article?id=10.1371%2Fjournal.pone.0137558
- Lam et al. 2017, shoe heel and maximum lunge: https://www.ncbi.nlm.nih.gov/pmc/articles/PMC5363935/
- Hung et al. 2020, lateral jump smash (JSSM): https://www.jssm.org/volume19/iss2/cap/jssm-19-264.pdf
- Sinclair et al. 2017, squash forward lunge: https://ojs.srce.hr/kinesiology/article/download/5703/2989
- Williams et al. 2010, junior squash lunge (ISBS): https://ojs.ub.uni-konstanz.de/cpa/article/download/4587/4274
- Riemann et al. 2013, forward vs lateral lunges: https://scholars.georgiasouthern.edu/en/publications/biomechanical-comparison-of-forward-and-lateral-lunges-at-varying/
- Escamilla et al. 2022, forward and side lunge (IJSPT): https://ijspt.scholasticahq.com/article/31876.pdf
- Pawar, Alfawaz, Wang 2026, lateral lunge vs walking: https://discovery.dundee.ac.uk/ws/files/165452470/1-s2.0-S0048712026000149-main.pdf
- Uplift side-lunge metrics (no norms): https://docs.uplift.ai/biomechanics/activities/lunge/side
- Y-balance in female collegiate volleyball: https://pmc.ncbi.nlm.nih.gov/articles/PMC6816298/
- Svenningsen et al. 1989, hip ROM norms: https://actaorthop.org/actao/article/download/22566/26493/71068
- JANAIR Cockpit Geometry vol. II (anthropometry): https://apps.dtic.mil/sti/pdfs/AD0716396.pdf
- Open vs square stance tennis forehand (1999): https://www.bisp-surf.de/Record/PU199907400497
- Eng, Modern tennis movement (ITPA): https://itpa-tennis.org/uploads/3/4/3/0/34309546/doug_eng_modern_tennis_movement_learning_from_rafael_nadal.pdf
- Earlier report (Ridgway & Hamilton, Kapidžić, etc.): ../receive-contact/volleyball_mechanics.md
