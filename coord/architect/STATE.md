# Architect state (memory between scheduled runs)

- **Last reviewed commit:** dcaa8a6 (scheduled 7:50 AM Dec 6: R-216 CLOSED, A e2310c2b; A claimed R-218 + A-209; 7:57 AM: Q-159 → A-210, C c859667 (R-215) read, CI pending, accept next run) — earlier: 69c76ae (live 7:26 AM Dec 6: T-218 ACCEPTED), 05f1b2f5 (scheduled 7:15 AM Dec 6: T-202 part 2d IN CODE → Q-158 A-209 + R-218; R-217), f707d37 (live 7:00 AM Dec 6: T-210 part C in code; order lines trimmed to current only), 9e8ad59f (scheduled 6:10 AM Dec 6), 20bc92e2 (5:05 AM Dec 6), f8b1f96c (4:15 AM Dec 6) — older chain in `archive/STATE-notes-dec4-to-dec5.md` (end).
- **Scope:** PROTOTYPE (ROADMAP top, 2:25 PM Nov 28).
- **Current milestone (old):** M2 built — Stillpoint technique (T-067 → T-068) now; animations paused. Tier 2 serve queued behind it (T-011 rules, T-048 floater, T-049 jump serve).
- **Next task ID:** T-219
- **Next review ID:** R-219
- **Next answer ID:** A-211
- **Next run-request ID:** X-012
- **Project status:** IN_PROGRESS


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
- Older notes: `archive/STATE-notes-dec4-to-dec5.md`, `archive/STATE-notes-nov29-to-dec4.md`, `archive/STATE-notes-to-nov29.md`.

## Notes to future self
- 7:15 AM PST Dec 6 scheduled run (15:10Z): range f707d37..05f1b2f5 (A c95c7011 T-202 part 2d, claim 05f1b2f5 R-216; the rest were my own live 7:00 AM commits). Clone again detached + stale local main ("50 / 50"; shallow): `checkout -B main origin/main` was enough.
  - **T-202 part 2d IN CODE** (tcEase; only the two weights read tcRead). **Q-158 → A-209:** keep; snap when the switch leaves this frame's weights unchanged; no weight rate cap; earlier-contact cases = readout rows; T-208 part A's 12° rows carry the flat-ball cases.
  - **R-218** (A, minor, class F): per-frame `TcJump` + a drifting tc (moving root) → re-ease every frame at 30 / 60 fps, not 144. My Python sim of `tcEase` (scratch, not kept): drift 0.8 s/s → |w(read) − w(raw)| 0.39 / 0.60 / 0; the second-difference switch test (skip the frame after a switch) → 0 at all rates, steps still ease. Also the drift branch's `dur` re-cap.
  - **Spot-check CharacterController → R-217** (C, minor, class D): Died leaves sprint / block / stance / Recharge on the server for the 5 s respawn (sprint drain ≈ 61); jump charge through death. **Next spot-check: BodyAnimator**, then TouchService.
  - CI green (c95c7011 CI + coord-lint). HUMAN.md / RUN_RESULTS / picks: nothing new. Human is back (6:40 AM) but nothing needs him: no push notification. No WebFetch (no new Roblox API; `Players.RespawnTime` default 5 s is standard).
  - **Watch:** A's R-216 (claimed) → R-218 + A-209 → T-208 part A step 2; B's T-218 (claimed 06:13); C's R-215 (claimed 06:24) → R-217.
- 6:10 AM PST Dec 6 scheduled run (14:10Z): range 20bc92e2..9e8ad59f (A 9fb30348 T-208 part A step 1, claim de211c72 T-202 part 2d; B 9e8ad59f A-202 decision arm). Clone was detached with a stale unrelated local main: `checkout -B main origin/main` (NOT `checkout main`, which reads the stale Dec 4 STATE). `reset --hard` is refused by the auto-mode classifier: don't use it.
  - **T-208 part A step 1 IN CODE** (flag `Anim.ReceiveContact.Rigid` 0). **R-216** (A, minor): skip `rigidReceive` on throttled frames (`hipsShifted(pose, rcHip)` + prev); `ReceiveContact.limitPair` (one fraction for both arms); row 52 asserts the shape per frame; cost readout µs vs solvePlatform.
  - **`Bot.Reflex` KILLED (kept) accepted** (dig +0.2 [−0.4, 0.8]); R-069 now only fix 3 (CommitMatch 2 after T-218). Handbook 07 rows added; undecided 3 of 4.
  - **Spot-check ActionController** (buffers, D / E / L): clean. **Next spot-check: CharacterController**, then BodyAnimator.
  - CI green on both; coord-lint green on the claim. HUMAN.md / QUESTIONS / picks / RUN_RESULTS: nothing new. Human asleep: no push notification. No WebFetch needed (no new Roblox API; `warn`, weak-keyed `setmetatable` are core Luau).
  - **Watch:** A's T-202 part 2d (A-207: TcJump 0.01, E = min(TcEase, to − at), rows at 30/60/144); B's T-218 → CommitMatch 2 re-run; C's T-210 part C → R-215.
- 5:05 AM PST Dec 6 scheduled run (13:05Z): range f8b1f96c..20bc92e2 (C 7688cc1b T-213 part C + R-213, 85f3b4e7 R-214, claims 7baa5cc1 / 20bc92e2 T-210 part C). Clone detached again: `checkout main` + `pull --rebase` was enough; hooksPath set. Weekly look-back already done (12:15 AM run); next one after Sun Dec 13 00:00 PST.
  - **T-213 part C IN CODE** (not accepted: part A + R-215 owed). Deviations accepted: HeadClear 1.85, Blend 0.22 (12° rule read as 720°/s, the project's convention), SideMax 0.75. C took part C under the later C order lines although the T-213 section still said "moves back to lane A" (1:05 AM): fine, A never started it; the section now says IN CODE.
  - **R-215** (C, minor): FK grid lacks f −0.5 / −1 (where ClearMax binds → ball inside HeadClear; row 4's capped case is 1.0 from the head centre ≈ 0.5 into the head) and the trunk tilt for x 1.0–2.5 (task item 5). Fix: `backShift` / `bodyShift` return `rest` for T-208's footwork; `sideTilt` with TiltMax 20 / TiltFrom 1.0 / TiltFull 1.5.
  - **R-213 + R-214 CLOSED** (archived). R-214's FireClient-on-departed-Player question is moot now.
  - **Spot-check BallRenderer** (A–L skim): clean, no R. **Next spot-check: ActionController**, then CharacterController.
  - CI: 7688cc1b + 85f3b4e7 green (coord-lint green on the claims). Lanes: A ≫ 4 h, B ≈ 4–5 h, C ≫ 4 h: no rebalance. HUMAN.md / QUESTIONS / picks / RUN_RESULTS: nothing new. Human asleep: no push notification.
  - **Watch:** A's T-208 part A step 1 (claimed f8b1f96c, ~1 h quiet: fine, Studio-heavy); B's decision arm (FLIP 2 or KILL per A-202; hash moves on a flip); C's T-210 part C → R-215.
- 4:15 AM PST Dec 6 scheduled run (12:15Z): range 73a7258d..f8b1f96c (A d68f42a4 T-208 part C items 3 + 4, d82f97d7 R-212 + Q-156, 6cbba704 R-211, claim f8b1f96c T-208 part A step 1; B c9ff2014 A-202 runtime trigger, claim a68069eb decision arm). The clone was shallow: fetch printed "main (forced update)" and merge-base was empty; `git fetch --unshallow` → old main IS an ancestor (no rewrite). Do that before believing a "forced update".
  - **R-211 CLOSED, R-212 CLOSED** (both archived). R-212's deviation (hold re-blend, not newStop) accepted. RenderStep → synchronous `Signal` PoseEvent clears `pre` before PreSimulation's drop: checked.
  - **Q-156 → A-207:** part 2d = tc switch ease, `E = min(TcEase 0.067, to − at)`, `TcJump` 0.01; bar = 1.5 × the unarmed run's max per-frame Δw; 12° rows → T-208 part A. A-204 item 1 was my error (pre-started shot starts at tc − 0.05).
  - **B c9ff2014 OK** (no R). Watch the **decision arm** (a68069eb): FLIP 2 needs dig up, receiving side-out CI incl. 0 or better, point share not down, 0 invariant fails; else KILL the whole flag. A flip changes the default hash.
  - **Spot-check ServeService → R-214** (C, minor). WebFetch of create.roblox.com was not approved in time (unattended run): RemoteEvent:FireClient on a departed Player left unverified; R-214's fix doesn't depend on it. **Next spot-check: BallRenderer**, then ActionController.
  - CI: d68f42a4, d82f97d7, 6cbba704 green; c9ff2014 cancelled (covered). C quiet 97 min on T-213 part C (claim past 90 min; no lane dry, left with C; if still quiet next run, the SHARED POOL rule applies). Lanes: A ≫ 4 h, B ≈ 5 h, C ≫ 4 h. HUMAN.md / picks: nothing new. Human asleep: no push notification.
