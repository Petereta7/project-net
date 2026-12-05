# Architect state (memory between scheduled runs)

- **Last reviewed commit:** 47a239a (live 12:10 PM: T-202 part 1 in code; R-205 reach budget per axis + real-contact coverage; RECEIVE_CONTACT §4.1 corrected) — earlier: 7bc52b8 (live 11:35 AM: T-189 part C in code; A-193; R-204 one incomingSpeed) — earlier: 97f142f (live 10:55 AM: R-198 / R-200 / R-201 CLOSED; T-198 part 2a + T-188 part C in code; A-191 / A-192; **default hash a1ba1027** (DiveSearch FLIPPED); T-204 for B) — earlier: e2c910e (scheduled 10:15 AM: R-201 incoming speed, TouchService spot-check → R-202 / R-203, R-197 archived; live 10:10 AM: T-198 part 1 in code, R-197 CLOSED; 9:50 AM: T-201 in code) — earlier: 194f27b (scheduled 9:35 AM, after live 9:30 (RunCycle FLIPPED, B silence → HUMAN.md): R-196 archived with R-195; R-197 part 2 (duplicate siblings); RunCycle flip accepted; BodyAnimator spot-check → R-198 / R-199 / R-200; **T-189 placeholder SFX set DONE** in docs/art/sfx; live 9:10 AM: T-196 ACCEPTED, R-197 stale sync; 8:50 AM: T-188 part 1 + T-180 part 5 in code, pick run-on-2; earlier: 7:50 AM: **default hash 1b08f2db** (CallPrevOwner FLIPPED); T-196 in code; run-on = lower the front arm → T-180 part 5; 7:35 AM: T-180 part 4 in code, A-190 + pick run-on; 7:20 AM: B alive (R-063 fix 3 + R-069 fix 5 in code), A-187/188/189; 7:05 AM: T-194 Studio checks a–f pass, 2 new picks; 6:45 AM: T-194 textures uploaded, VFX live in Studio; C rows accepted; loops restarted 6:17; 5:55 AM: R-023 fix 1 + BlockReady in code, A-186; C rows accepted; 5:32 AM: T-181 part 3 in code; B silent since 3:44 on R-063 fix 3; 5:05 AM: T-181 part 2 in code, C BlockResolve rows accepted; 4:40 AM: T-181 part 1 in code; 4:30 AM: T-180 part 3 in code, A-185 + pick run-lean; R-068 #3 fixed in code; 3:55 AM: T-189 part 0 accepted, A-184; 3:40 AM: T-195 verdicts in REVIEWS, B → R-063 fix 3; T-180 part 2 run, part 3 key fit next; 3:30 AM: T-180 part 1 in code, A-183, T-174 ACCEPTED; 3:15 AM: R-195 CLOSED; 3:10 AM: T-193 + T-176 ACCEPTED; T-194 uploads blocked on the human's upload folder; default hash a9923504; scheduled 3:15 AM archived them). **U2 trim DONE 3:05 AM** (TASKS header ~17 KB, REVIEWS ~8 KB; logs in archive/TASKS-log-nov30-to-dec5.md, archive/REVIEWS-old-open.md; T-195 audits the old open reviews). **Archived 3:15 AM:** T-175, T-176, T-179, T-187, T-191, T-193 (TASKS-done.md). **This clone uses `core.hooksPath tools/githooks`** (T-176; set it once per fresh clone). **New check-in entries go at the top of the dated list under CURRENT ORDER; keep the header ≤ 20 KB** (move older entries to the log archive).
- **Scope:** PROTOTYPE (ROADMAP top, 2:25 PM Nov 28).
- **Current milestone (old):** M2 built — Stillpoint technique (T-067 → T-068) now; animations paused. Tier 2 serve queued behind it (T-011 rules, T-048 floater, T-049 jump serve).
- **Next task ID:** T-205
- **Next review ID:** R-206
- **Next answer ID:** A-194
- **Next run-request ID:** X-012
- **Project status:** IN_PROGRESS


## Standing reminders (keep this file ≤ 15 KB: archive older notes to `archive/STATE-notes-*.md`)
- Re-read STATE right after every pull before writing an ID; in any edit script, re-read each file before editing it, and assert STATE starts with `# Architect state`.
- **`docs/art/vfx/pass2/recipe.json` is read by `tests/FxMath.spec`** (T-194): editing it alone turns CI red. Change it only together with a task that has A update `Config.Anim.Fx`.
- **SFX placeholders DONE (9:30 AM Dec 5):** `docs/art/sfx/` (README wiring table, `manifest.json`, `make_sfx_set.sh` + `build_manifest.py` regenerate it; reel in HUMAN.md). If the human asks for a change by ear, remake that one group with the game-sfx skill, re-run `check_sfx`, the manifest and the reel.
- **R-196 is fixed (5d5558c):** the hooks are anchored to the project dir, so a `cd` into a subfolder no longer blocks Bash. Subshells are still the tidy habit.
- **Human (9:35 AM Dec 5): "coder b is fine don't ask about it".** Never push or ask him about Coder B's silence or liveness. B runs long sweeps. Only report B's actual results.
- **Human away from his PC (9:40 AM Dec 5): "I'll do it later."** Don't push or remind him about PC-only items (duplicate FxMath, listening reels, aim check, the key) until he says he's back. They're in HUMAN.md. Coders work around them.
- A check-in with nothing new makes no commit (U4). The tooling and usage plan is in `docs/plans/TOOLING_AND_USAGE_PLAN.md`.
- **Human (8:50 AM Dec 5): "NEVER use brief or shortened of anything, always use maximum resources."** Never call a plan a "brief". Never abridge a deliverable, a prompt I show him, or research. Default to the maximum: parallel agents for research, every facet covered, full text shown when he asks to see something.
- **Human (8:20 PM Dec 4): "when I ask you to do research do complete research".** Cover every facet of the topic, not just the part asked about: principles, measurement against our build, how it applies to every relevant pose or system, sources, and concrete changes. Scope it first, then run parallel agents and synthesize.
- Older notes: `archive/STATE-notes-nov29-to-dec4.md`, `archive/STATE-notes-to-nov29.md`.

## Notes to future self
- 10:55 AM PST Dec 5 live check-in: reviewed f77301e..97f142f. **Default hash a1ba1027** (B eac317f, DiveSearch FLIPPED). R-198 / R-200 / R-201 CLOSED (archive at the next scheduled run). A-191 (Q-141 feint colours), A-192 (Q-142 callout + public-bit mash cap → T-203 item 3). T-204 (B: audits ask the dive search). A's next is T-202 (it landed after A's 6d77c35, whose STATUS still says "Studio session next"); the T-198 SlideBack pair is shot after T-202. Watch: A on T-202, C on T-189 part C, B on R-069 fixes 2–4.
- 10:15 AM PST Dec 5 scheduled run (18:15Z): reviewed 08a89d6..e2c910e (the 10:10 live check-in 43a9c00 covered the same range and landed while I worked; pulled it, built on top). Clone detached + shallow main unrelated again → `checkout -B main origin/main` (no add_repo tool); hooksPath set.
  - **T-198 part 1** read: OK. **R-201** (A, with part 2): analytic incoming speed (`velocityAt(lastTraj, payload.t0)`), same number for pose and sound.
  - **R-197** archived to REVIEWS-closed (folder-twin nit noted in the TASKS entry).
  - **Spot-check TouchService** → R-202 (late-grace floor, C), R-203 (Stillpoint Zone at the press, C). Deferred trust notes (aim overflow, root CFrame, future clientTime) are in the 10:15 TASKS entry, no R. **Next spot-check: ServeService**, then ActionController.
  - Watch: A's R-198 step 0 (claimed 7a0b757) then T-198 part 2 with R-201; C's T-188 part C; B on A-187.
- 9:35 AM PST Dec 5 scheduled run (17:35Z): reviewed e107943..194f27b (the 9:30 live check-in 3fb4e8d covered the same range; my first push collided, merged on top of it). The clone was detached and its shallow `main` was unrelated to origin → `checkout -B main origin/main` (no add_repo tool). `core.hooksPath tools/githooks` set.
  - **R-196 CLOSED** (28 of 28 rows re-run here) and archived with R-195. Nit for C: `.gitignore` lacks `__pycache__/` / `*.pyc`.
  - **R-197 part 2 (C, after T-201):** corrects 9:30's "the deep check caught it": the `--deep` snippet passes duplicate siblings (FindFirstChild + `want[path]`), which is exactly A's 9:19 finding (two Shared.FxMath; Play requires the stale one). **The human must delete the stale FxMath in Studio** (HUMAN.md 9:19).
  - **A e0f94d2 RunCycle 1 FLIPPED** accepted (client only).
  - **Spot-check BodyAnimator** (by a subagent, cited lines checked): R-198 (major, plausible: bot take-off one-shot skipped, NetBotAir vs drawn root; A Studio step 0 first), R-199 (minor, C: toss grace 0.3 / OwnBlockDedupe 0.15 vs high ping), R-200 (minor, A: StateChanged hook leak). WebFetch of create.roblox.com was refused this run (permission prompt timed out), so R-199 / R-200 tell the coder to fact-check `GetNetworkPing` and `PlayerCharacterDestroyBehavior`. **Next spot-check: TouchService**, then ServeService.
  - **T-189 SFX placeholder set made** (71 takes, all PASS). Not committed: the 10 MB reel WAV (`rm` was refused in this sandbox; it's untracked, leave it).
  - Watch: A's T-198 part 1 (194f27b), C's R-197 part 2, then T-201; B silent since 7:53 (A-187 one-team arm); CI on e0f94d2 was still running.
- 3:15 AM PST Dec 5 scheduled run (11:15Z): range d2d472e..05039b5, already reviewed by the 3:10 live check-in (df5c38d), whose commit collided with my first push → rebuilt on top of it. Clone detached again → `checkout -B <branch> origin/main`, push HEAD:main (no add_repo tool).
  - Archived T-175, T-176, T-179, T-187, T-191, T-193. T-176 code read + 25 of 25 rows re-run here; two notes in the TASKS entry, no R.
  - **T-194 part 4 BLOCKED on the human** (approve `C:\NET\project-net\docs\art` in Studio's MCP upload folders; HUMAN.md). A on T-180 meanwhile.
  - Queued **T-189 part 0** (pure shake / touch-sound math) for C after T-174 part 2, since B and C were about to run dry.
  - **Spot-check CharacterController** (B / D / E / F / L): no new R. **Next spot-check: BodyAnimator**, then TouchService.
  - Watch: C's R-195 (claimed 05039b5), A's T-180 part 1 (claimed 3954dda), B's T-195 (not picked yet).
  - Owner still owes: the upload-folder approval (new), the launcher restart, the run-bob pick (after T-180's capture), the 30-second aim check (optional), T-162 hit-stop / kick feel, T-154 marker choice, Nov 29 API-key step.
- 12:15 AM PST Dec 5 scheduled run (08:15Z): reviewed 7618d6a..7ff1cd2. Clone was detached again → `checkout main` + pull (no add_repo tool needed).
  - **T-187 part 1 in code** (A cabd139; CI green on 01f28bd). Owed: the focused-window cursor aim row + part 2's 30 fps captures. Two nits in the TASKS log, no R.
  - **T-190 ACCEPTED** and archived. The human still has to restart the launchers once (HUMAN.md line from 11:55 PM).
  - **R-194 (major):** SetterCall flag-1 row red on Windows since T-155, hidden by the PC's result cache (key has no platform). Part 1 B (spec off the boundary, name BotBrain's gate), part 2 C (platform in the TestCache key, VERSION testcache-3, explain the ok/ entry).
  - **Spot-check ActionController** (D / F / L): no new R. **Next spot-check: CharacterController**, then BodyAnimator.
  - Watch: B's T-173 flip (7ff1cd2) must report the AimTurn 1 / MaxDeg 15 hash before / after (5:07 AM Dec 4 condition). C's R-193 part 2 claim is from 07:56Z.
  - Owner still owes: run-bob pick (after T-180's capture), the launcher restart, T-162 hit-stop / kick feel, T-154 marker choice, Nov 29 API-key step.
- 5:07 AM PST Dec 4 scheduled run (13:07Z): reviewed 836e628..2e2fcb7, coord only (the 4:59 live check-in had covered T-173 part 1 and the claims up to 4fe2791). Clone detached + stale shallow main again → `checkout -B main origin/main` (no add_repo tool).
  - **B 203b082 STATUS-B archive accepted** (verbatim check by sort-compare: nothing lost; archived R-IDs all in REVIEWS-closed).
  - **B 2e2fcb7 rest re-face claim:** OK if the AimTurn 1 / MaxDeg 15 hash is unchanged; if it changes, re-run the 15 arm before the flip, and C's readout (112f391) must name its sha. Check this when it lands.
  - **Spot-check BallRenderer** (C / D / K): no new R. **Next spot-check: ActionController**, then CharacterController.
  - Class E: no src change. No new questions, HUMAN.md unchanged. Lane A still silent since 07:39Z (5.5 h); the 3:07 FYI line stands, not repeated.
  - Owner still owes (no reply yet): T-172 rise size, R-191 run look (pass 2), A-172 lean 0 vs 10, T-162 hit-stop / kick feel, T-154 marker choice, Nov 29 API-key step.
