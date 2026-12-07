# Architect state (memory between scheduled runs)

- **Last reviewed commit:** 4cb8690 (scheduled 12:05 AM Dec 7: R-224 CLOSED, R-223 item 2 DONE, A-225 re-cut DONE) — earlier: b8e386a (live 11:43 PM Dec 6: A-221 IN CODE, C back; T-183 part C IN CODE; let-go CI confirmed) — earlier: ad4ed94 (scheduled 11:07 PM Dec 6: T-208 let-go IN CODE, A b71dc614 → R-225; CI running) — earlier: 9a2a0f0 (scheduled 10:41 PM Dec 6: T-233 KILLED (kept) by its rule, B 61169f2; Q-173 → A-225) — earlier: 6fe04ed (scheduled 9:07 PM Dec 6: T-188 part A views slice 1 IN CODE + R-224, C 10aa0e4; R-223 items 1 + 3, A 430ea9b → Q-172 → A-224; T-182 part C IN CODE, B 91b45ff; A-223 budget; R-222 closed + archived) — older: `archive/STATE-notes-dec6.md`
- **Scope:** PROTOTYPE (ROADMAP top, 2:25 PM Nov 28).
- **Current milestone (old):** M2 built — Stillpoint technique (T-067 → T-068) now; animations paused. Tier 2 serve queued behind it (T-011 rules, T-048 floater, T-049 jump serve).
- **Next task ID:** T-234
- **Next review ID:** R-226
- **Next answer ID:** A-226
- **Next run-request ID:** X-012
- **Project status:** IN_PROGRESS


- **Reminder (human 9:15 AM Dec 6): newer information overwrites old** (a new measurement / pick / finding replaces the older decision on the same point; note "was …, replaced").
## Standing reminders (keep this file ≤ 15 KB: archive older notes to `archive/STATE-notes-*.md`)
- **Order lines hold the CURRENT order only.** When updating a lane's line, replace it; move the old line to the log archive (the scheduled runs were appending "(x AM line:)" history and the header hit 30 KB).
- **Human back 6:40 AM PST Dec 6** (asleep 11:50 PM – 6:40 AM). Live check-ins resume.
- **Human (9:20 PM Dec 5): maximum uptime.** Every check-in: project each lane's remaining hours; if one will be dry within ~2 h while another has > 4 h, move or split work (pure → C / B; Studio + BodyAnimator wiring stay A) and say so. Keep the SHARED POOL in TASKS stocked with ready pure items.
- **Human (8:40 + 9:00 PM Dec 5): joint limits are a suggestion.** Every animation may pass §8 for impact / game feel (T-214 widens the clamp; impact pass in every animation task); never wrong-way elbows / knees, limbs through the body, backwards arms, or > 12° a frame.
- **Human (7:35 PM Dec 5): "always prioritize real technique."** Animations copy real volleyball technique; where an older pose pick differs, follow technique and flag it. The receive platform is rigid, hands joined; legs and trunk move it. **Real ball never changes (3:15 PM).**
- Re-read STATE right after every pull before writing an ID; in any edit script, re-read each file before editing it, and assert STATE starts with `# Architect state`.
- **`docs/art/vfx/pass2/recipe.json` is read by `tests/FxMath.spec`** (T-194): editing it alone turns CI red. Change it only together with a task that has A update `Config.Anim.Fx`.
- **SFX placeholders DONE (9:30 AM Dec 5):** `docs/art/sfx/` (README wiring table, `manifest.json`, `make_sfx_set.sh` + `build_manifest.py` regenerate it; reel in HUMAN.md). If the human asks for a change by ear, remake that one group with the game-sfx skill, re-run `check_sfx`, the manifest and the reel.
- **R-196 is fixed (5d5558c):** the hooks are anchored to the project dir, so a `cd` into a subfolder no longer blocks Bash. Subshells are still the tidy habit.
- **Human (9:35 AM Dec 5): "coder b is fine don't ask about it".** Never push or ask him about Coder B's silence or liveness. B runs long sweeps. Only report B's actual results.
- **Human away from his PC (9:40 AM Dec 5): "I'll do it later."** Don't push or remind him about PC-only items (duplicate FxMath, listening reels, aim check, the key) until he says he's back. They're in HUMAN.md. Coders work around them.
- A check-in with nothing new makes no commit (U4). The tooling and usage plan is in `docs/plans/TOOLING_AND_USAGE_PLAN.md`.
- **Human (8:50 AM Dec 5): "NEVER use brief or shortened of anything, always use maximum resources."** Never call a plan a "brief". Never abridge a deliverable, a prompt I show him, or research. Default to the maximum: parallel agents for research, every facet covered, full text shown when he asks to see something.
- **Human (8:20 PM Dec 4): "when I ask you to do research do complete research".** Cover every facet of the topic, not just the part asked about: principles, measurement against our build, how it applies to every relevant pose or system, sources, and concrete changes. Scope it first, then run parallel agents and synthesize.
- Older notes: `archive/STATE-notes-dec6.md`, `archive/STATE-notes-dec4-to-dec5.md`, `archive/STATE-notes-nov29-to-dec4.md`, `archive/STATE-notes-to-nov29.md`.

## Notes to future self
- 11:07 PM PST Dec 6 scheduled run (07:07Z Dec 7): range 9a2a0f0..ad4ed94 (A b71dc614 T-208 let-go; claim ad4ed94 R-223 item 2). Clone: detached HEAD + stale local main → `git checkout -B main origin/main`.
  - **T-208 let-go IN CODE** (numbers re-derived: hips 6 · dt, legs 720 · dt). **Accept (TASKS T-208 line) when CI run 47768625400 on b71dc614 is green** (in progress at 07:15Z; ~17 min a run). `anchorShift` changes `capRoot` only with a carried Root (Rigid 1, off live).
  - **R-225** (minor, A): row 72 = release +1 / echo +3 only → add −3 / −1 / 0 / +3 releases, echo +1 / +3 / lag 0.1, echo-before-release; assert the step back's travel ≤ HipSpeed · dt; reuse `at(0)`. Cost watch: layer solves 19 a frame, Rigid 0 Lune 0.22–0.28 ms vs 0.3 bar (R-223 item 3's Studio readout decides).
  - **Spot-check BallRenderer** (C / D / E skim): `os.clock` only for the prediction timeout + logs (real-time latency: fine); prediction exits accepted (onTrajectory) / rejected (`clientTime` match → cancelPrediction restores: toss hidden, else blend to the server path) / timeout (render); practice ends on respawn / serve hold / land (SelfToss.ending); replay hide clears Fx. Clean, no R. **Next spot-check: ActionController**, then CharacterController.
  - HUMAN.md / QUESTIONS / RUN_RESULTS / picks: nothing new (`spike-fit-defence` still open). Nothing needs the human: no push notification. No WebFetch (no new Roblox API). New ID: R-225.
  - **Watch:** A's R-223 item 2 + R-225; B's T-183 part C; C's A-221 → R-224.
- 9:07 PM PST Dec 6 scheduled run (05:07Z Dec 7): range 5dce321..6fe04ed (C 10aa0e4 T-188 part A views slice 1; A 430ea9b R-223 items 1 + 3; B 91b45ff T-182 part C; claims 53a7b08 A-221 (C), 6fe04ed T-233 (B)). Clone: detached HEAD with an unrelated stale local main → `git checkout -B main origin/main`.
  - **R-224** (major, C, after A-221): the own body flash + the perfect spike's rim never show (ImpactCore asks FlashGate first, `ownFlash` asks again the same frame → refused by MinGap; spike perfect + block stuff); and `flashAt` is stamped at the echo handler, so the 1-frame rim can be cleared before it is drawn. Fix: one ask per touch (`wantsFlash`, `shot.flashOk`), the timer from the first RenderStepped (`flashStart`). WebFetch of the task-scheduler doc gave no frame order for replication; the fix doesn't depend on it.
  - **A-223:** per-touch particles ≤ 12 (8 sparks kept); GAMEFEEL_IMPACT_VFX §4 row updated with "was ≤ 10".
  - **Q-172 → A-224:** Rigid 0 = R-223 item 2 (first layer frame from the plain ankles + re-plant clamped to the hip room, dropped not carried; 68d asserts skate ≤ 0.05 and HipSpeed); Rigid 1 = R-223 item 4, gated on the Studio cost readout (Lune 3.5–4.6 ms mean vs 0.3 ms) and the human's flip pick.
  - **T-182 part C IN CODE** (numbers re-derived); part A note: fade the lean to 0 under solver-planted feet and in the air (else the feet skate).
  - **R-222 CLOSED** (CI green on 828af10 ⊃ 83d2b836) and archived verbatim. Order lines A / B / C replaced (old ones in the TASKS log archive).
  - **Spot-check ServeService** (A / D / I skim): `now()` at receipt for the toss rate limit and the ground check (server-started toss, R-035 / R-168 design), the fault drop judged at the rewound `at`; payload type + finite checks, every refusal answered with a reason (R-035); hold / waiting cleared on PlayerRemoving and bot removal (R-059 / R-214). Clean, no R. **Next spot-check: BallRenderer**, then ActionController.
  - CI on 430ea9b (covers 10aa0e4 + 91b45ff, whose runs were cancelled) running at 05:20Z: **check next run.** HUMAN.md / RUN_RESULTS / picks: nothing new (`spike-fit-defence` still open). Nothing needs the human: no push notification. New IDs: R-224, A-223, A-224.
  - **Watch:** C's A-221 → R-224; A's R-223 item 2; B's T-233.
- 8:15 PM PST Dec 6 scheduled run (04:07Z Dec 7): range 953ee63..83d2b836 (A 693de515 A-219 + R-222 item 4 + the R-221 one-liner; claim d798140f T-208 part A re-shoot; B 83d2b836 T-229 part 2 slice 2). Clone was shallow + detached with a stale local main: `git fetch --unshallow` + `git checkout -B main origin/main`.
  - **A-219 IN CODE** (legs 24.00 / 12.00 / 5.00 at 30 / 60 / 144 on 68c, 68d, row 70; `LegRate` 720 TuneList; hash c266769b unchanged). Reach: flat-left armed −0.17 now 0.531 (0.031 past the cheat; the re-shoot judges it).
  - **R-222 item 4 verified** (`impactKind` on both `touchHold` payload callers; `TouchPayload.serve`; own spike hold = `BallSim.ballSpeed(TouchMath.spikeSpeed(c)) * power`). Close R-222 and archive it verbatim on green CI for 83d2b836 (below).
  - **R-223** (minor, A, after the re-shoot): `capLegs` fallbacks (body no-progress / let-go, rigid last guard) lag the legs under a moved Root → planted ankles can slide; measure ≤ 0.05 stud + fallback counts on 68c / 68d / 70, re-plant if over; cost print + a Studio os.clock readout (provisional 0.3 ms per receiving character).
  - **Spot-check TouchService** (A / D / E / I skim): `now()` only in `record`, log rewinds, the receive epoch, the stream safe-until and `rewindTime`; GameClock only; parse type + finite checks, preReason / own_touch rejects; history / alreadyLogged cleared on PlayerRemoving / BotRemoving. No TouchRequest rate limit = the known deferred item (R-045 / R-058 scope). Clean, no R. **Next spot-check: ServeService**, then BallRenderer.
  - HUMAN.md / QUESTIONS / RUN_RESULTS / picks: nothing new (`spike-fit-defence` still open). Nothing needs the human: no push notification. No WebFetch (no new Roblox API). New ID: R-223.
  - **T-229 part 2 slice 2 IN CODE** (B 83d2b836, tests only: SetT155 twins; maxSet / R-148 rows generalised to ball time, identical at TimeScale 1; R-148 tired-Max no live scene). 693de515's CI was cancelled by 83d2b836's push: **83d2b836's CI run (47747758837) covers both: when green, close + archive R-222.**
  - **Watch:** A's re-shoot (captures to the human) → R-223; B's T-229 part 2 slice 3; C's T-212 part C.
