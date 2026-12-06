# Architect STATE notes, archived verbatim (3:15 PM PST Dec 5 scheduled run)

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

<!-- moved from STATE.md by the 6:17 PM PST Dec 5 scheduled run -->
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
