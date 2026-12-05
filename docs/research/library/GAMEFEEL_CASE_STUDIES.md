# How other games make a contact feel: case studies, and what applies to our spike, receive, block and set

Requested by the human (8:40 AM PST Dec 5 2026, via `master-prompt`). The full prompt is in
[`gamefeel-cases/PROMPT.md`](gamefeel-cases/PROMPT.md).

The four full reports (every claim has a URL, evidence quality is marked, inferences are tagged) are in
[`gamefeel-cases/`](gamefeel-cases/):

| Report | Covers |
|---|---|
| [`net_sports.md`](gamefeel-cases/net_sports.md) | 19 volleyball / net / ball-volley games, including Haikyu!! FLY HIGH and the Haikyu film notes, Volleyball Legends, Volleyball 4.2, SPIKED (mechanics only), Beach Spikers / Super Volley Blast, Mario Tennis, Top Spin 2K25, Windjammers 2, Lethal League Blaze, Blade Ball, Knockout City and Rocket League |
| [`action_fighting.md`](gamefeel-cases/action_fighting.md) | 16 fighting / action games and talks: SF6, SF3, Guilty Gear Strive, Smash Ultimate, Tekken, Hi-Fi Rush, Sekiro, God of War, Monster Hunter, DOOM, DMC5, Overwatch / Valorant, Nijman's "Art of Screenshake", Sakurai, anime impact frames, photosensitivity guidance. Includes a 22-row mapping table and a perfect-timing section (10 patterns) |
| [`ball_sports.md`](gamefeel-cases/ball_sports.md) | 15 ball-sport games: Rocket League, EA FC / FIFA, NBA 2K, MLB The Show, Super Mega Baseball, PGA 2K, Top Spin, NHL, Captain Tsubasa, Inazuma Eleven, Mario Strikers, Knockout City, dodgeball games, Mutant Football League |
| [`our_build.md`](gamefeel-cases/our_build.md) | An audit of Project NET at a9e43ef: contact × layer matrix (BUILT with file:line and values / PLANNED with task / NONE), constraints, researched-but-unbuilt items |

This document cross-checks the four and turns them into ranked, task-mapped recommendations. It doesn't repeat the
principles already in `GAMEFEEL.md`, `GAMEFEEL_IMPACT_VFX.md`, `GAMEFEEL_CAMERA_AUDIO_HAPTICS.md`,
`GAMEFEEL_RESPONSIVENESS.md` and `ANIMATION_AND_FEEL.md`; it adds the per-game evidence and the numbers.

---

## 1. Where we stand today (from `our_build.md`)

| Contact | Animation | Hit-stop | VFX | Camera | Sound | UI |
|---|---|---|---|---|---|---|
| **Spike** (+ jump serve) | Wind-up grows with charge (own screen; fixed 2.1 for others); hand meets the ball ~0.081 s, lined up to the send; landing 1.25× deeper | 3 frames, body only, every viewer | Pass-2 burst / ring / sparks / floor ring × 0.8–1.15 by charge; speed-gated trail | Own spike: kick 1.2° pitch / 0.5° roll × charge over 0.12 s | One shared thump, vol 0.9 / pitch 0.85 | Grade callout (own) |
| **Receive** (+ dig, dive) | Contact key 0.12 s late (T-185 → 0.05); no recoil (T-198 planned) | None | White puff behind the ball | None | Shared thump 0.6 / 1.0 (incoming tiers exist as math, unwired) | Grade callout |
| **Block** | Press; no recoil (T-186 planned) | 3 frames on the block press | White puff | None | Shared thump 0.8 / 0.9 | None (blocks fire automatically, no grade) |
| **Set** (+ back set) | Contact key 0.12 s late (T-185 → 0.06) | None | White puff | None | Shared thump 0.5 / 1.15 | Grade callout |

Pure math that exists with no callers yet: `FeedbackMath.touchSound` tiers (power, incoming, grade, jitter),
`FeedbackMath.impactTier` / `impactColors` (`Config.Feedback.Impact`), and `CameraMath.shake` / `actionTrauma` /
`fovPunch` (`Config.CameraFeel`). Wiring them is T-188 / T-189.

**The verdict across all three game families:** our spike is already in the range shipped games use. The gap is
everything else. Receives, blocks and sets have no differentiated reaction, sound or hit-stop, and that's exactly
where the case studies have the most to teach.

---

## 2. What every family agrees on (cross-checked)

1. **Freeze bodies, never the ball, and keep it short in multiplayer.**
   - Smash's hitlag grows with damage (`floor(0.65·damage + 6)` frames, cap 30) and shrinks with player count (×0.775 at 6 players).
   - Sakurai keeps it short because a third player can act during a freeze.
   - Smash projectiles keep flying while the attacker freezes, the exact model of our `HitStop.luau`.
   - Fighting games freeze both fighters for 9–15 frames (SF6 9 / 11 / 13 by strength; Strive 11–15). That's impossible
     for a networked 12-player ball.
   - Lethal League freezes the *ball*, and its developer says scaling the pause with speed "upped the hype by a ton".
     That only works in a 1v1 with a local sim.

   → Body-only, power-scaled, capped at ~6 frames. All three reports converged on this independently.
2. **Power shows after contact, on the ball and the sound, never before.**
   - Volleyball 4.2 normalised every ranked spike to one animation for readability.
   - Volleyball Legends had to add a way to hide a visible charge, and shows lightning on the ball at ≥ 85 % power.
   - Mario Tennis gives each shot type its own trail colour.
   - NHL adds a "sweetener" sound layer only to power-tier shots; FIFA zooms and rumbles only on Power Shots.

   This backs our R5 rule and T-196's post-contact burst scale.
3. **The receiver's body reacting to the incoming ball is what sells "hard".**
   - FIFA 23 keepers' arms are pushed by the ball after saves ("visual only").
   - Beach Spikers shows pass quality in the receive animation itself: a clean pass, a full dig, a desperate one-armed reach.
   - The Show's glove "pop" is a meaty, muffled thump that gets louder with speed.
   - Knockout City's catch sound is distinct enough that a reviewer timed catches with his eyes closed.

   This backs T-198.
4. **A defensive success should feel different from a defensive survival.**
   - Sekiro: a deflect is a higher clang with sparks and a shockwave; a block is a dull thud.
   - SF6's perfect parry adds an X-shaped light against the normal hit's O, a bigger silhouette and a slightly later flash.
   - Smash's perfect shield is brighter, louder, with eye glow.
5. **The loser of an exchange freezes longer.**
   - SF3: a parried attacker freezes 2–4 frames longer than the parrier.
   - Smash: a parried attacker +14 frames.
   - Ball-sport sources instead quote Sakurai's "both parties the same amount of time".

   Both are defensible; see question Q4.
6. **Graded timing feedback is right only if it's honest and near-cosmetic.**
   - It should be graded, not binary (DMC5 partial charge; Super Mario RPG ×1.5 close / ×2 perfect; Hi-Fi Rush off-beat
     hits still land).
   - Confirm under latency: Valorant plays an instant client spark but saves the real hit effect for server confirmation.
   - Failure stays quiet: Hi-Fi Rush, "failure produces nothing".
   - **The warning:** EA removed FIFA's Timed Finishing in FC 26 because it was "difficult to balance" and "felt
     inconsistent in high-pressure moments".
7. **Spectacle belongs in dead-ball time.**
   - Haikyu!! FLY HIGH's cut-ins on most spikes drew "wish I could just see the game".
   - Beach Spikers' swerving camera hid the blocker.
   - The Captain Tsubasa producer insisted on "real time, not a still screen".
   - Smash's Finish Zoom fires only on game-winning hits, and is skipped with more than 2 players.
   - Strikers and Inazuma slow time, which is impossible in live 6v6.
8. **Too much and too little both get complaints, so every effect needs a slider.**
   - Too much: Monster Hunter World's hitstop was called "too intense"; Overwatch 2's shake caused motion-sickness reports;
     Valorant reverted a shrill headshot sound; God of War cut shake to keep targets readable.
   - Too little: the Wilds beta had no hitstop and players couldn't tell hits landed; Spike Volleyball players can't tell
     how hard they hit; Beach Spikers' spikes were called "hollow"; Mutant Football League's weak audio made big hits
     "feel like a whimper".
9. **Weight lives in the low end and in the mix, not in volume.**
   - God of War layers slam and slash; Nijman says "more bass".
   - Rocket League makes the ball stand out by **ducking crowd and ambience**, not by making the ball louder.
   - Rocket League's crossbar ping changes pitch with ball speed (Season 18 notes).
10. **Photosensitivity:** WCAG 2.3.1, the WCAG 3 draft, Xbox XAG 118 and Ofcom all cap flashing at about 3 per second
    over ~20–25 % of the screen. Lethal League's full-screen colour inversion is the cautionary example.

---

## 3. Per contact: what to borrow

Numbers marked **[proposal]** come from the reports' anchors (Smash formula, SF tiers, our Config) and are meant to be
tuned by eye. p = power 0..1; g = grade multiplier; v_in = incoming ball speed.

### 3.1 Spike (attack)
- **Hit-stop by power and grade:** `hold = floor((2 + 3·p) × g)`, cap 6 frames (100 ms), body only, with g = perfect 1.5,
  good 1.0, late 0.7 [proposal; net-sport and action reports agree; ball-sport proposed `2 + 4p`]. Today: 3 frames flat
  (the Impact rows have 4 / 3 / 2 by grade, unwired).
- **Sakurai's micro-touches inside the hold:** the hitter drifts very slightly along the hit; the struck object, here the
  ball, shakes on the travel axis. Ours: the ball is never frozen, so apply it to the hand/arm only.
- **Power after contact:** burst / trail tiers by p (T-196 already scales 0.8–1.15).
  - Add a **sweetener sound layer only at p ≥ 0.7** (NHL).
  - Add a heavier trail and crackle at p ≥ 0.85 (Volleyball Legends' lightning tier, done our way with no yellow).
- **Perfect spike exclusive layer:** a 1-frame high-contrast rim / silhouette on the hitter's own body. Not full screen,
  never on a normal hit, off under "Reduce flashing". Plus a "ping" crack layer and trauma × 1.5.
- **Sound layers:** sub thump (60–90 Hz) + palm slap + high crack; volume 0.6 + 0.4p; ±3 % pitch jitter. Duck the crowd
  4–6 dB for 150–250 ms under a heavy spike (Rocket League).
- **Camera (own):** keep the current kick and the FOV *widen* (never zoom in; FIFA's Power Shot zoom cost view and needed
  a toggle). Optional 0.3° nudge along the ball's travel (anime "camera bump").
- **Feint:** same wind-up as the spike (Knockout City's pump fake; R5). Effects at the "soft" tier.

### 3.2 Receive / dig / dive (absorbing the hit)
- **Recoil by incoming speed (T-198 as planned)**, confirmed by FIFA 23, Beach Spikers and Knockout City.
  - One threshold for everything: `Feedback.Tiers.Incoming` soft 50 / hard 90 studs/s drives recoil, sound, trauma and hit-stop.
  - [Ball-sport question, accepted.] The net-sport report suggests the digger *slides back* 0.3–0.6 studs on a heavy spike.
    T-198 assumes planted feet; see question Q5.
- **Hit-stop on the digger only:** 0 on a soft receive, 1–2 frames on a hard dig, × g. Sakurai: "the victim shakes more
  than the attacker". The spiker gets none from the dig.
- **Shake direction:** grounded contacts shake horizontally (Sakurai), visual only, ~0.15 studs × g on frame 1, decaying
  over the hold.
- **Grade as Sekiro's deflect vs block:**
  - **perfect dig:** a bright "ping" layer +4–6 semitones at −6 dB under the thump, 3–4 sparks, a flat shockwave ring;
  - **good:** a warm thud;
  - **late:** the thump low-passed (~2 kHz) and −3 dB, a small ring, and no "bad" sound.
- **VFX shape:** a puff that spreads **sideways off the forearms** rather than a burst out of the ball (ball-sport report),
  in T-188's receive colour (warm orange).
- **Camera (own hard dig):** 0.5° pitch kick *backward*, toward the receiver (the ball pushes you), within T-198's 0.5°
  cap; trauma 0.1 soft → 0.3 hard (already in `CameraFeel`).
- **Crowd:** an "ahh" on a hard dig that keeps the rally alive.

### 3.3 Block (the clash at the net)
- **Stuff block (the ball goes back down):** both bodies freeze. The **blocker 3 frames and the spiker 5 frames**
  ("loser freezes longer"; SF3 and Smash parry data) **or** both 5 frames (Sakurai, ball-sport report). See Q4.
  - Soft block touch (the ball stays live): blocker 1–2 frames, spiker 0.
  - Joust (simultaneous hands): both 4 frames live; the dramatic slow-down only in the replay.
- **VFX:** a flat shockwave in the **net plane** at the hands, stuff only, ~1.5× the spike puff, 0.15 s, T-188's block
  colour (cyan / blue).
- **Sound:** hard slap + short "ring" layer + a crowd roar on a stuff. The net-tape / antenna "ping" pitches with ball
  speed (0.8 → 1.3, Rocket League's crossbar ping).
- **Camera (own stuff):** 0.8° pitch kick pushed back toward your own court; trauma 0.35 (already in `CameraFeel`).
- **Animation:** T-186's harder press + recoil; **the spiker also reacts on a stuff** (cosmetic recoil on landing).
- **UI:** blocks fire automatically, so no grade. Optional: a private ground flash under the blocker's feet on a
  well-timed stuff (NBA 2K26's rebound flash).

### 3.4 Set (the precise touch)
- **No freeze** on good or late (a freeze on a soft touch reads as a stall; DMC5's heavy-only hit pause). Perfect: 1 frame
  at most.
- **Perfect set = an exclusive glint:** a 4-point mint glint on the ball plus a soft high tick (+2 st already in
  `touchSound`), private to the setter. Good = a small ring and a tick of a *different timbre*, not the perfect sound at a
  lower volume. Late = no glint, tick −2 dB.
- **Snap the hands to the contact moment** (Hi-Fi Rush beat interpolation): a slightly off press still *looks* clean, and
  the grade says it was off. Speed limit 0.75×–1.33× on the approach. This pairs with T-185's contact key at 0.06.
- **No crowd for the set itself;** the crowd reacts to the attack it leads to.
- **Quality chain** (Beach Spikers, Switch Sports, just volleyball): the set's visual tier follows the pass grade. This is
  only visual if the GDD already scales set quality by pass quality; see Q2.

### 3.5 Across all touches
- **One grade multiplier** g = 1.5 / 1.0 / 0.7 applied to hold, burst size and trauma. Perfect gets one *exclusive* layer
  that good never has; late removes layers instead of adding a "bad" one; off-timing callouts stay neutral (no red).
- **Two-layer confirmation:**
  - the predicted, neutral thump + burst plays on the input frame;
  - the grade colour, callout and perfect layer play on the server echo (our grade already arrives with the echo);
  - if the echo is later than 150 ms, skip the sparkle and keep the callout.
- **Remote viewers:** body hold × 0.5 (Smash player-count factor), teammates × 0.75. This mirrors our Remote 0.6 /
  Teammate 0.8 size scaling.
- **Anti-mash:** a second graded press within 0.25 s of the previous one caps at "good".
- **Rally escalation (client-only):** crowd intensity and feedback size grow with touch count and ball speed, so the
  8th touch sounds bigger than the 1st (Knockout City's Overcharge; FIFA audio director Jeff Macpherson's troughs and
  peaks). It never feeds gameplay.
- **Near-miss cues:** a net-tape ping; an "ohh" when a ball lands just out; a let-cord sound.
- **Accessibility:**
  - a 0–100 % "Screen effects" slider for shake and FOV (XAG 117; Rocket League and FC toggles), replacing the on/off
    `CameraKick`;
  - a "Reduce flashing" option;
  - a global limiter of ≤ 3 flash starts per second, with impact frames at least 0.34 s apart;
  - separate effects / crowd / UI audio sliders;
  - grades in words as well as colour (already built).

---

## 4. Ranked recommendations (evidence × fit × cost)

| # | What | Contact / layer | Goes in | Start numbers | Cost | Risk / conflict |
|---|---|---|---|---|---|---|
| 1 | Wire layered contact audio with power / incoming / grade tiers, plus crowd ducking | All / sound | **T-189** (math exists; receive placeholders made) | spike vol 0.6 + 0.4p, sweetener p ≥ 0.7; receive vol 0.45 → 0.8, pitch 1.0 → 0.9; duck crowd 4–6 dB for 150–250 ms | Low | Low. Keep kinds distinct by ear |
| 2 | Receive recoil by incoming speed, digger-only hit-stop, horizontal micro-shake, backward kick | Receive / anim + hit-stop + camera | **T-198** (as planned; add the shake and the kick direction) | 0 < 50, 1 ≥ 90 studs/s; hold 1–2 f × g; kick ≤ 0.5° backward | Medium | Low, as long as the hitbox never moves |
| 3 | Hit-stop by power × grade, capped, body only; remote × 0.5 | Spike, block, receive, set / hit-stop | **T-188** (hit-stop by tier) | spike `floor((2+3p)·g)` cap 6; set 0–1; receive 0–2 | Low | Low. Never the ball or sim |
| 4 | Stuff block: both bodies freeze; the spiker reacts | Block / hit-stop + anim | **T-188 + T-186** | blocker 3 f, spiker 5 f (or both 5, Q4) | Low | Q4 needs a decision |
| 5 | Grade layers: perfect-exclusive layer, good different timbre, late removes layers, confirmed on the echo | All / VFX + sound + UI | **T-188 + T-189** | g 1.5 / 1.0 / 0.7; perfect "ping" +4–6 st at −6 dB; perfect dig sparks + flat ring; perfect set mint glint | Low–medium | Low |
| 6 | Per-touch VFX shapes: sideways forearm puff (receive), net-plane shockwave (stuff), glint (perfect set) | Receive, block, set / VFX | **T-188** (colours already decided) | stuff shockwave 1.5× puff, 0.15 s | Medium | Mobile budget: reuse the pass-2 sheets |
| 7 | Power-tier trail and sweetener after contact | Spike, serve / VFX + sound | **T-188 / T-189** | heavier trail + crackle at p ≥ 0.85 | Low | No yellow; nothing before contact (R5) |
| 8 | Accessibility: Screen-effects slider, Reduce flashing, global flash limiter, audio sliders | All / settings | **T-189** | ≤ 3 flash starts / s; impact frames ≥ 0.34 s apart | Low | None. Needed before more flashes |
| 9 | Set: snap the hands to the contact moment (0.75×–1.33×) | Set / anim | **T-185** | contact key 0.06 | Medium | Low |
| 10 | Near-miss cues + rally escalation (crowd builds over a rally) | All / sound | **new T-199** (after T-189) | tape ping 0.8 → 1.3 by speed; crowd intensity by touch count | Medium | Low; client-only |
| 11 | Perfect-spike 1-frame rim impact frame on the hitter's own body | Spike / VFX | **T-188** (behind Flash effects) | 1 frame, own body only | Low | Photosensitivity: limiter + "Reduce flashing" |
| 12 | Anti-mash: a second graded press within 0.25 s caps at "good" | All / grade | **new small item in T-188** | 0.25 s | Low | Check vs `OwnRetouchGuard` 0.15 s |
| 13 | Dead-ball spectacle: match-point finish zoom, joust replay slow-down | Spike, block / camera | **later** (after the rally loop is final) | 0.4 s push on the landing spot after the ball is dead | Medium | Never during live play |

**Not recommended (and why):**
- slow motion or a ball freeze during live play: it changes timing for 12 players and the shared sim (Lethal League and
  Strikers work only because they are local 1v1 / arcade);
- live anime cut-ins (the FLY HIGH complaint; they cover the ball);
- telegraphing power before contact (R5; Volleyball 4.2 and Volleyball Legends both moved away from it);
- full-screen inversion or white flashes (XAG 118);
- zooming *in* on hits (FIFA's lesson);
- big gameplay bonuses tied to timing grades (FIFA's Timed Finishing removal);
- **haptics**: several reports recommend rumble per phase (God of War, Mario Tennis HD rumble), **but the human
  decided "don't build it"**, so it's left out.

---

## 5. Conflicts with earlier picks, and open questions for the human

- **Ball stick:** `GAMEFEEL_CAMERA_AUDIO_HAPTICS` §5 advised against sticking the ball to the hand; the human picked yes
  (1–2 frames on your own spike). The case studies don't change that: it's cosmetic and own-screen only. Keep the pick.
- **Flash setting naming:** `FlashEffects` (default on) gates only the small own-screen white cores; the human's "off by
  default" pick is about **full-screen** impact frames, which aren't built. Recommendation 11's 1-frame rim on your own
  body is not full-screen and goes behind `FlashEffects`. Rename the setting "Hit flashes" so it's clear.
- **Q1: public perfect marker.** Today the grade is private to the toucher (R5 family). Fighting-game spectator design
  (SF6's colour language; the Evo Moment 37 lesson) argues for a minimal *public* perfect marker: one small sparkle, no
  sound, at remote scale, so teammates and spectators see a perfect dig or set. It reveals quality *after* contact, not
  power before it. Recommended: yes, minimal.
- **Q2 — DECIDED by the human (9:05 AM Dec 5): no. Every grade plays the same; PERFECT is looks and sound only.** Original question: **should a perfect touch also give a gameplay edge?** Every successful game pairs the cosmetic perfect with a real
  delta (SF6's free punish, Sekiro's posture, Super Mario RPG's ×2). FIFA's removal shows the danger of a *big* one. This
  is a GDD decision, not a feel one. Recommended: a small edge (a cleaner set, a more on-target dig), tuned by the sim.
- **Q3: optional receive assist ring.** Super Mega Baseball's shrinking focal ring and Super Mario RPG's fading "!"
  teach the timing window, then step back. Recommended: an optional setting, default off, auto-hiding after a streak of
  good touches.
- **Q4: stuff block freeze.** Loser-freezes-longer (blocker 3, spiker 5; SF3 / Smash parry) vs equal (both 5; Sakurai).
  Recommended: loser longer. It reads as "you got stuffed", and the blocker recovers first.
- **Q5: dig slide.** The net-sport report suggests the digger slides back 0.3–0.6 studs on a heavy spike; T-198 assumes
  planted feet (T-181's pin). Recommended: a small slide (0.3) on the hardest spikes only, cosmetic, with the feet
  re-pinned after the slide. This is the open question T-198 already lists.

---

## 6. Gaps (what the research couldn't find)

- Lethal League's exact hit-pause formula (its wiki is behind bot protection).
- Frame counts for SPIKED, Volleyball Legends and Haikyu!! FLY HIGH contacts. Someone has to step through clips; nobody
  publishes them.
- SF6 counter-hit hitstop additions and the perfect-parry freeze length.
- The exact numbers in Sakurai's hit-stop video and Nijman's talk. The `flossbud/sakurai-game-design` transcripts repo
  isn't accessible from this session.
- Any net game tying hit-sound pitch to ball speed (none found); Rocket League's ball-hit scaling has only a fan source.
- NBA 2K's block presentation, Tsubasa cut-in lengths and skip options.

Most numbers here are starting proposals anchored on Smash's published formula, SF / Strive frame data and our own
Config. They're meant to be tuned by eye in Studio, not taken as measured truths.
