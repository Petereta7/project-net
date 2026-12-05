# The prompt master-prompt produced for this research (human, 8:40 AM PST Dec 5 2026)

The human's words, verbatim: "do research on how other games give impact to contact like how we are doing and find out if
it can apply to our animations and effects like spikes receives blocks and sets"

---

do research on how other games give impact to contact like how we are doing and find out if it can apply to our animations
and effects like spikes receives blocks and sets

**Goal.** Learn exactly how other games make a ball or body contact *feel* impactful, frame by frame and layer by layer,
and turn that into concrete, evidence-backed changes for our four contacts: **spike** (with feint and the jump serve),
**receive** (with dig and dive), **block** and **set** (with back set). Why: the next feel work (T-185, T-188, T-189,
T-198, T-186) should be chosen and tuned on evidence of what works in shipped games, not on taste alone. Today only the
spike has full feedback. Every other touch has a generic puff and one shared thump.

**Context, observed in the repo:**
- Research that already exists:
  - `docs/research/library/GAMEFEEL.md`, `GAMEFEEL_IMPACT_VFX.md`, `GAMEFEEL_CAMERA_AUDIO_HAPTICS.md`,
    `GAMEFEEL_RESPONSIVENESS.md` and `ANIMATION_AND_FEEL.md` cover the *principles* (hit-stop, shake, layering,
    readability).
  - They name games such as Lethal League, Smash and Haikyu only in passing. **This round is per-game case studies**, so
    don't repeat the principles; cite them where they apply.
- What we have today:
  - spike hit-stop of 3 frames (T-162);
  - the T-194 pass-2 spike VFX scaled by charge (T-196);
  - a camera kick on your own spike;
  - press acknowledgement (T-187);
  - grade callouts (PERFECT / GOOD / EARLY / LATE);
  - landings scaled by impact (T-181);
  - pure tier math for sound, shake and per-touch colours that isn't wired yet (T-188 / T-189 part 0).
- The human's standing picks (coord/HUMAN.md):
  - every touch gets its own colour;
  - camera shake subtle and on by default;
  - full-screen impact flashes off by default (as an option);
  - no haptics;
  - synth placeholder sounds for now;
  - the ball sticks to your own hand for 1–2 frames;
  - no minimum spike wind-up;
  - the receive kick with recoil scaled by incoming speed (T-198).
- Rules that limit options:
  - **R5:** nothing reveals spike power or aim to opponents before contact;
  - the ball is never covered after +0.05 s;
  - the aim never moves with kick, shake or FOV;
  - effects end by 0.35 s;
  - no yellow or gold effects (the ball is yellow);
  - no slow motion on the live, networked ball;
  - the mobile particle and texture budget;
  - the photosensitivity limit (≤ 3 flashes per second).
- We study games for **mechanics and techniques only**; we never copy assets, names or UI art (SPIKED included).

**Scope.**
- In:
  1. **Volleyball and net-sport games:** Haikyu!! FLY HIGH and other Haikyu games, Spike Volleyball, Roblox volleyball
     games (Volleyball Legends, Volleyball 4.2, Haikyuu Legends, SPIKED for feel only), Super Volley Blast / Beach
     Spikers, Mario Tennis Aces / Fever, Top Spin 2K25, Windjammers 2, Lethal League Blaze, roundnet games, indie
     volleyball, juicy Pong-likes.
  2. **Fighting and action games**, mapped to our contacts (receive = parry / guard, block = clash, set = just-frame):
     Street Fighter 6, Guilty Gear Strive, Smash Ultimate, Tekken 8, Hi-Fi Rush, Sekiro, God of War 2018, Monster
     Hunter, DOOM, DMC5, Overwatch / Valorant, Vlambeer's "Art of Screenshake", Sakurai's "Creating Games", anime
     fighters, and photosensitivity guidance.
  3. **Ball-sport games:** Rocket League, EA FC / FIFA (saves, power shots, timed finishing), NBA 2K (blocks, green
     release), MLB The Show (contact, mitt pop), Super Mega Baseball, PGA 2K, Top Spin, NHL, Captain Tsubasa, Inazuma
     Eleven, Knockout City (catch feedback), dodgeball games, Mutant Football League.
  4. **An audit of our own build:** for each contact type × layer (animation, hit-stop, VFX, camera, sound, UI), mark it
     BUILT (file:line, values), PLANNED (task) or NONE, with the constraints and the already-researched items not yet
     built.
- For every game and contact, cover:
  - animation (anticipation, contact hold, recoil, the receiver's reaction);
  - hit-stop (frames, who freezes, scaling with power and quality);
  - VFX (shape, colour, size, duration, how power shows);
  - camera (shake, zoom, FOV, slow motion, cut-ins);
  - sound (layers, pitch / volume vs power, crowd);
  - UI (timing grades);
  - readability;
  - anything that reveals power before contact;
  - accessibility options;
  - what players or critics called overdone.
- Out: building anything. This is research plus recommendations. The build tasks get queued after the human has seen
  the ranked list.

**Done when:**
- every claim cites a URL;
- developer or official sources are preferred and the evidence quality is marked: own inferences tagged, gaps named
  rather than filled;
- exact numbers are given wherever a source has them (hit-stop frames at 60 fps, shake amplitude and duration);
- there is a cross-game table for each contact type;
- there is a gap matrix of our build vs what other games do;
- there is a ranked recommendation list where each item says which contact, which layer, which task it goes in (T-185 /
  T-186 / T-188 / T-189 / T-198 or a new one), starting numbers, cost, risk, and any conflict with the human's picks or
  our rules;
- "perfect timing" feedback (parry / just-frame success) gets its own section, because our touches are graded.

**Format.**
- Synthesis in `docs/research/library/GAMEFEEL_CASE_STUDIES.md`, with the four full reports kept in
  `docs/research/library/gamefeel-cases/`, plus an index line in the library README.
- In chat: a full summary of the findings and the ranked recommendations.

**Method.** Four parallel research agents (net sports, fighting and action, ball sports, our build), each writing a full
sourced report. Then a synthesis that cross-checks them.

Assumptions (delete any that are wrong):
- research and recommendations only, with tasks queued after the human sees the list;
- SPIKED is studied for mechanics only.

Questions: none blocking.
