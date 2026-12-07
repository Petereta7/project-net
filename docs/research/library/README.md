# Project NET knowledge library

Research gathered so the team doesn't have to re-learn it. The procedures distilled from it are in `docs/handbook/` (start at 00-INDEX).
Owner: **Architect** (docs/**). Coders read it; they don't edit it.
When a fact here changes (Roblox ships something, a limit moves), the Architect updates the file and the date.

| File | What's in it | Researched |
|---|---|---|
| [`../BALL_PHYSICS.md`](../BALL_PHYSICS.md) | Ball physics brief: Roblox ball netcode patterns, real volleyball aerodynamics, the SPIKED clip measurements, and the one-ball model we adopted (T-155) | Dec 2–3 2026 |
| [`../PHYSICS_SYSTEM_BREAKDOWN.md`](../PHYSICS_SYSTEM_BREAKDOWN.md) | Standalone description of our ball system (for second opinions) | Dec 3 2026 |
| [`ENGINEERING_GUIDE.md`](ENGINEERING_GUIDE.md) | Roblox engineering: remotes and limits, Server Authority, DataStores / MemoryStore / Open Cloud, performance, animation APIs, input, UI, publishing and age gating, analytics, tooling | Dec 3 2026 |
| [`OPEN_SOURCE_LIBRARIES.md`](OPEN_SOURCE_LIBRARIES.md) | About 60 open-source Roblox / Luau libraries and plugins, rated adopt / study / skip | Dec 3 2026 |
| [`ANIMATION_AND_FEEL.md`](ANIMATION_AND_FEEL.md) | Game animation and game feel: procedural animation, hit-stop, inertialization, input buffers, ball readability, sports-game feel | Dec 3 2026 |
| [`GAME_DESIGN.md`](GAME_DESIGN.md) | Roblox game design: discovery algorithm, onboarding, progression, ranked and matchmaking, monetization and policy, live ops, and a pre-launch checklist | Dec 3 2026 |
| [`PLANNING_AND_ARCHITECTURE.md`](PLANNING_AND_ARCHITECTURE.md) | Feature planning, codebase architecture, order of operations, multi-agent coordination; task template and coder checklists | Dec 3 2026 |
| [`DEBUGGING_AND_VALIDATION.md`](DEBUGGING_AND_VALIDATION.md) | Debugging procedure, bisecting with the sim hash, validation layers, test quality, statistics, determinism, netcode debugging, reviewing agent work | Dec 3 2026 |
| [`VFX_ART.md`](VFX_ART.md) | 2D / anime effects art: smear types, slash shapes, three-phase timing, erosion, procedural drawing recipes, per-effect sheets, and verified Roblox flipbook specs (for T-170) | Dec 3 2026 |
| [`MOTION_POSE_DESIGN.md`](MOTION_POSE_DESIGN.md) | Motion and pose design: why our run reads less exaggerated than the clip (measured), the principles (silhouette, line of action, splay, exaggeration budgets), run pass 3 values, and rules for every future pose (for T-180) | Dec 4 2026 |
| [`MOTION_WEIGHT_BALANCE.md`](MOTION_WEIGHT_BALANCE.md) | Weight, balance, centre of mass and momentum in poses and motion; our build measured; landing, weight-shift and acceleration-lean changes (T-181, T-182) | Dec 4 2026 |
| [`MOTION_ROOT_FEET_SPACING.md`](MOTION_ROOT_FEET_SPACING.md) | Hip height over time, foot contacts, sliding, stride versus speed, arcs and held-pose spacing; the run's foot skate and bob measured (T-180) | Dec 4 2026 |
| [`MOTION_STAGING_CAMERA.md`](MOTION_STAGING_CAMERA.md) | Staging for our shift-lock camera and for opponents: silhouette size by distance, tells, per-pose fixes, the six-view capture protocol, camera options for the human (T-183) | Dec 4 2026 |
| [`ANIM_ATTACK.md`](ANIM_ATTACK.md) | Per-animation research: approach, takeoff, flight, spike (cock / contact / follow), feint, attack landing, jump serve; references, 30 fps sequence, per-pose changes (T-184) | Dec 4 2026 |
| [`ANIM_BALL_CONTROL.md`](ANIM_BALL_CONTROL.md) | Per-animation research: ready, stance, split step, shuffle, receive / dig platform, front, back and jump set, float serve; contact-key timing and the set window (T-185) | Dec 4 2026 |
| [`ANIM_DEFENSE_ATHLETIC.md`](ANIM_DEFENSE_ATHLETIC.md) | Per-animation research: block (ready / takeoff / press / landing / lateral), dive and pancake phases and get-up, idle and fidgets, sprint blending, recharge (T-186) | Dec 4 2026 |
| [`GAMEFEEL.md`](GAMEFEEL.md) | **Start here for game feel:** synthesis of the three notes below, what's wrong today, task order T-187 / T-188 / T-189 | Dec 4 2026 |
| [`GAMEFEEL_IMPACT_VFX.md`](GAMEFEEL_IMPACT_VFX.md) | Impact visuals: hit-stop, impact frames, bursts, ball squash and trail, flash, tier recipes per touch, readability rules, mobile budget | Dec 4 2026 |
| [`GAMEFEEL_CAMERA_AUDIO_HAPTICS.md`](GAMEFEEL_CAMERA_AUDIO_HAPTICS.md) | Screen shake (trauma), FOV punch, impact sound layering, haptics (HapticEffect), comfort and accessibility settings, per-viewer recipes | Dec 4 2026 |
| [`GAMEFEEL_RESPONSIVENESS.md`](GAMEFEEL_RESPONSIVENESS.md) | Input-to-feedback trace per action, press acknowledgement, prediction gaps, buffering feel, failure feedback, measurement plan | Dec 4 2026 |
| [`CODER_OBSERVABILITY.md`](CODER_OBSERVABILITY.md) | Knowing what each coder lane is doing and why it stopped: liveness vs progress, Claude Code's stream-json / hooks / timeouts, monitoring and alerting practice, agent-system practice, our audit and past episodes, the Lane Status v1 design (T-240) | Dec 7 2026 |
| [`../RUN_CYCLE_CLIP.md`](../RUN_CYCLE_CLIP.md) | The human's running-animation clip: timing, poses, smear (T-168) | Dec 3 2026 |
| [`../clips/`](../clips/) | Reference frames from the human's SPIKED clips (tap set, self-pass) | Dec 2–3 2026 |
| [`PROMPTING.md`](PROMPTING.md) | Prompting Claude for excellent output from a short request: Anthropic's current guidance, agent and delegation prompts, the research literature (what helps on modern models, what's a myth), expansion templates; four full reports in `prompting/`; basis of the `master-prompt` skill | Dec 5 2026 |
| [`GAMEFEEL_CASE_STUDIES.md`](GAMEFEEL_CASE_STUDIES.md) | How ~50 games make a contact feel (net sports, fighting / action, ball sports), cross-checked against our build, with per-contact recipes for spike / receive / block / set and 13 ranked, task-mapped recommendations; four full reports in `gamefeel-cases/` | Dec 5 2026 |
| [`RECEIVE_CONTACT.md`](RECEIVE_CONTACT.md) | Why the receive looks like it bounces off air (measured: the touch fires on a hip-centred box up to 5.5 studs out, the contact pose lands 4 frames late, the IK targets the hands); real forearm-pass mechanics; game techniques (zone poses, platform IK, ball cheat limits); a layer-by-layer design; three reports + measurement scripts in `receive-contact/` | Dec 5 2026 |
| [`SIDE_RECEIVE.md`](SIDE_RECEIVE.md) | Receiving a ball to the side by real technique (legs move, arms don't reach; rigid platform with hands joined; bend the near leg, extend the far; tilt, no twist, ball-side shoulder up; footwork by distance; drop step on high balls), measured numbers (lunge kinematics, hip abduction), why ours looks like grabbing, conflicts with earlier picks, the T-208 design; three reports in `side-receive/` | Dec 5 2026 |
| [`TECHNIQUE_AUDIT.md`](TECHNIQUE_AUDIT.md) | Every built animation except the receive checked against real technique (offline FK): 12 ranked faults (sprint while backing up, the set never makes a window, a ball fits between the blocker's hands, no approach steps, …), conflicts with picks, corrections to T-183–T-186; three reports in `technique-audit/` | Dec 5 2026 |
| [`OUT_OF_REACH.md`](OUT_OF_REACH.md) | Balls beyond the lunge: the reach ladder of real techniques, why our out-of-reach balls are high serve receives made by the bot planner's 5.14-stud edge, the rigid platform's true reach (hips + 0.5), picks A / B / C; report in `out-of-reach/` | Dec 5 2026 |
| [`RIG_SHOULDERS.md`](RIG_SHOULDERS.md) | Arms-together poses on our wide rig: narrower shoulders buy no reach; options N1–N7 / R1–R4 computed on our numbers; Block and SetReady hands are wider than a ball; report in `rig-shoulders/` | Dec 5 2026 |
| [`OVERHEAD_HIGH.md`](OVERHEAD_HIGH.md) | High first balls: when real players use hands instead of forearms (rules, thresholds), why our high zone can't hold a platform, picks P1–P3, the high-zone design; report in `overhead-high/` | Dec 5 2026 |

## How claims are marked

- Each file tags its claims as verified from the source, from memory, or unverified.
- Numbers that change (limits, policies, rollout dates) carry the date they were checked.
- Re-check those numbers before relying on them for a launch decision.

## Things from this library that are already actions

All Dec 3 2026.

- **Avatar Joint Upgrade becomes mandatory on 18 Feb 2027** (ENGINEERING_GUIDE §4). BodyAnimator already handles AnimationConstraint joints.
  An audit of any `IsA("Motor6D")`, `C0` / `C1` writes, bot rigs and `ReplayController` is queued (T-159).
- **UseFixedSimulation:** opt-in now, default-on later, then forced. T-157 is parked until the property is visible in Studio.
- **Unreliable remote limit:** it is 1,000 bytes, not 900. Our 900 is a safe margin; only the comment needs fixing (T-159).
- **Toolchain bumps:** selene 0.33.0 and Lune 0.11.2 (T-159).
- **Open Cloud shares the game's DataStore budget** (since Jul 2026). `tools/live_fetch` should stay light on `list` calls.
- **Launch gating:** the content questionnaire and age rules are the human's decisions before any public test (GAME_DESIGN §4,
  ENGINEERING_GUIDE §7).
- **Animation and feel proposals** (ANIMATION_AND_FEEL top 10) wait for the human's feel calls: hit-stop, camera kick, ball trail,
  arm-to-ball reach, inertialization blends and timing grades.
