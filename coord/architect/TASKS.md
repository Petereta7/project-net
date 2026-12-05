# Task queue

> Owner: **Architect**. Coder: read-only. Report completion in `coord/coder/STATUS.md`.
> Work top to bottom; respect `Depends on`.
> **Standing rules (every task):** (1) every new gameplay timing goes into TuneList in the same task; (2) **animation regression check
> (human, 2026-11-25):** if a task changes input, timing, jump, charge or any state an animation reacts to, re-run the pose / one-shot harnesses
> for every affected move **and the transition at the changed moment** (the pose must start within one frame of its gameplay event; no one-shot may
> delay a pose the player asked for) and put the before/after timeline in STATUS. See ANIMATION_RESEARCH §7.
> (4) **no frozen body (human, 2026-11-25 ~9:10 PM):** no phase of any move may hold a static pose — airborne, grounded holds, after a one-shot ends;
> every joint keeps moving (> 5°/s, no joint still 2+ frames) and blends continuously into the next phase (T-066 / T-076 metric).
> (5) **network / edge Pass (human, 2026-11-25 ~10:40 PM: "add to your mandatory checks"):** every task that adds or changes something networked
> must, in its Pass: run once at `IncomingReplicationLag 0.1` (restore 0) and report the correction / snap; run 2 players (Clients and Servers)
> if another player sees or is affected by it; list every state it enters and show the exit on reject / timeout / respawn / leave / practice
> change; type-check + clamp + rate-limit every new remote with a malformed-payload test row. Gameplay time only via `GameClock`. The
> classes and their reasons are in RUN.md step 4 ("Mandatory bug-class sweep") — read them once.
> (3) **input-timing edge cases (human, 2026-11-25, after R-029):** every task that touches input or state transitions must put the
> press / release / event decision in a pure helper and table-test it at −3 … +3 frames around each transition it depends on (no input
> silently dropped or double-counted; the pose starts within one frame). T-072 adds a harness for the existing inputs.
> (6) **SPEED WITHOUT LOSING DEPTH (human 12:47 PM: "speed this up"; then 12:55 PM: "we should not be sacrificing quality or depth of work
>     for speed"). Quality wins every conflict.** Cut only waste. Never cut verification.
> (a) While editing, run the specs you touched (`lune run tests/run <name>`). Before **every** commit and push, run the full checks as
>     CLAUDE.md says. After every rebase, run them again: a clean rebase can still break behaviour.
> (b) Never run a long background sim (20-match record, 1500-rally report) at the same time as the test suite. They slow each other down
>     and make timing rows fail, which is waste, not depth.
> (c) Studio: collect the owed Studio rows and run them in **one** Play session per iteration, instead of starting and stopping Play for
>     each row (about a minute each). Every row keeps the rally count and depth its task asks for.
> (d) Metrics: keep the before / after tables the tasks ask for. Don't run the same 20-match table twice when the code under it didn't
>     change.
> (e) T-093 (Coder B) makes the same full suite faster: a fast tier for the edit loop, and CI running all tests in parallel jobs. No test
>     is dropped or weakened.
> (7) **TESTING BEFORE COSMETICS (human 1:03 PM PST: "always prioritize testing tasks in front of cosmetic or animation ones").** In every
>     lane, owed Passes / Studio rows / sim-vs-game checks / test infrastructure come before visual, animation or cosmetic work (bot
>     smoothing, one-shots, HUD polish, T-078), unless the human asks for a specific cosmetic item first.
> (8) **THE HUMAN'S INPUT NEVER REACHES A TEST (human 7:12 PM PST Nov 28: "if my player is being used for tests make sure none of my inputs can
>     interfere"; T-107):** whenever a Studio session drives or uses the human's character, Coder A first turns on the client **input lock**
>     (T-107). With it on, real keyboard / mouse / gamepad / touch input changes nothing: no actions, no movement, no camera turn. The harness
>     drives the character only through InputInject / server debug bridges, which bypass the lock. A banner shows "TEST RUNNING — your input is
>     paused". Turn the lock off at the end of the session, even when the session stops on an error. Until T-107 lands, A must not use the human's
>     character in a session; use spectate or bots-only rows. A row that truly needs real key events (user_keyboard_input) is the one exception:
>     say so in STATUS, keep it to that row, and lock again right after.
> (9) **ONE PRE-COMMIT COMMAND (T-113, accepted 1:20 AM PST Nov 29):** `lune run tools/check_all` *is* the CLAUDE.md check list (stylua, selene,
>     analyze, test_all, rojo build). Run it before every code commit and after every rebase that brings in code; STATUS quotes its result lines.
>     A refused commit means "run check_all again", never "work around the hook". (CLAUDE.md's block still lists the separate commands; same thing.)
> **⚠⚠ SCOPE (human 2:25 PM PST Nov 28, docs/ROADMAP.md "PROTOTYPE SCOPE"):** bot intelligence first; lane C in parallel; then **animation only** for presentation. **Out of scope:** techniques (M5, Stillpoint frozen as built), M7, anti-exploit / trust items (R-045, R-058, R-068 deferred), VFX / SFX / UI polish. Hardening = mechanics work in real play (no errors, fps, 2 clients, lag). Coders: skip any queued item in those categories, and say so in STATUS.
> **ARCHIVE (2:45 PM PST Nov 30, human-approved speed-up, T-123):** finished tasks (ACCEPTED / CANCELLED, nothing owed) and the old dated
> order lines moved **verbatim** to `coord/architect/archive/TASKS-done.md`. Don't read the archive whole: `grep -n "### T-0xx"` it when a task
> or review cites one that isn't here.
> **7:10 AM PST Dec 1 (scheduled review) — CURRENT ORDER:** reviewed 5439a24..d83ed87 (CI green on 3e22fac, which contains every code commit; 48789e4 / 3b28de7 / a15a5a7 / c63684f green on their own). **Closed:** **R-171** (C 3b28de7 + A's Studio rows: one thump, reject within RTT), **R-173** (A d01ae54). **Fixed in code:** **R-172 step 1** (B 48789e4: bound 150, 0 implausible in Studio), **R-168** (B 3e22fac; A's Studio row owed). **Accepted:** **T-122** (A's owner rows pass + 3 fixes; archived), **T-138 in code** (B 6d6047b: BotService headroom 31, compile gate in check_all + CI; A-129's interim no-new-local rule is lifted — the gate enforces it; Bots6 load row owed). **T-129** Studio rows passed (A 3f4cef4) — accepted once R-172 step 2 is in. **New:** **R-172 step 2** (major: every sprint dive still falls back on *untrusted* reports — the server copy trails the lunge 14–22 studs; fix = trust reports on the accepted dive's lunge path, A-025-style), **R-174** minor (scoreboard over the practice line), **A-130** (Q-085: re-run the dig split on seeds 8600–8659 with a speed band and unblocked attacks; flag stays 0 until it passes). **A:** R-038 dig row (claimed) → R-168 Studio row + T-138 Bots6 row (batch) → R-174 → R-172 step 2 stats row once B lands it. **B:** **R-172 step 2** → A-130 re-run + flip. **C:** A-124 (b) (claimed) → the T-097 gate. **HUMAN:** T-129 republish still waits for R-172 step 2.
> **6:10 AM PST Dec 1 (scheduled review) — CURRENT ORDER:** reviewed 4de2567..5439a24 (CI green on 367b2dc, d3aa917, 7dfcb93). **In code:** B 367b2dc (**T-129** Dive 21 + A-127; **new default hash bf8c1c09** — every board-0 / flag-0 comparison uses it now), A d3aa917 (**R-038 Pass, Play Solo half passed** + the refused-press hold fix), C 7dfcb93 (**T-097 part 2 A-124 seam (a)** cause table: 91 % of board-1 seam landings are shadow cells). **New:** **R-172 major** (the root-report plausibility bound uses the dive's average speed; at 21 every human dive drops 6 reports and falls back to the server root; one line + rows), **R-173 minor** (a dive on the first frame after recovery shows no dive pose). **A:** T-129 Studio rows (claimed; add R-172's stats row) → R-038 dig row + map-slice timing (10 freezes) → R-171 rows once C lands → T-122 owner rows → R-173. **B:** T-138 (claimed) → A-126 split + `SetByTempo` flip on bf8c1c09; take R-172 if C hasn't claimed it when T-138 is done. **C:** R-171 (claimed) → **R-172** → A-124 (b) → R-168 → the gate. **HUMAN:** hold the T-129 republish until R-172 lands (HUMAN.md).
> **4:10 AM PST Dec 1 (scheduled review) — CURRENT ORDER:** reviewed 5fb93a2..5c564ce (CI green on the one code commit, c74496b). **Accepted in code:** C c74496b (**T-097 part 2 A-114 stacked-block slice**; Q-083 → **A-128**: s1 0.62, s2 = s1). **Studio passed (A):** 6129e55 **R-165 step 4** (live jump sets 4.2 % ≥ 2 %) → **T-137 ACCEPTED** + archived, R-165 downgraded to minor (step 3 tally only); a61fb37 **R-154 freeze row** (struck from the owed list). **Q-082 → A-127:** T-129 lands with `Dive.Distance` 14 pinned in MatchLog's R-070 row + a contrast check (test-only `BotBrain._noStickyForTests`); MAX_RALLY 180 and the JumpSet tight-pass row accepted. No new R. **A:** R-170 (claimed) → T-129's Studio rows once it lands (A-127: 21-stud dive + the net row at 120 studs/s) → T-096 part 3 step 3 look → R-146. **B:** R-165 step 3 (claimed, small) → **T-129** (apply the WIP + A-127, commit) → A-126 split + flip (on the post-T-129 default). **C:** R-166 (claimed) → R-169 → the A-124 seam slice → R-168 → the gate. **Hash order:** T-129 and R-166 both move every hash; whoever commits second re-runs its phase standard against the then-current default and states both hashes.
> **3:10 AM PST Dec 1 (scheduled review) — CURRENT ORDER:** reviewed 4010228..5fb93a2 (CI green on every code commit: 85c5a26, 3f25b35, 0a1f5de, 2b8c850). **Accepted in code:** B 85c5a26 (**T-096 part 3 step 3**: pin slide ≤ PinSlideMax 8 + capped "Max" fall-back; flag 0 IDENTICAL), B 0a1f5de (**R-165 steps 1–2**: JumpSetTally + one BotViewOf builder; 113b5f36 unchanged), A 2b8c850 (autopilot spike charge from the take-off, harness only). **Studio batch part 4 passed** (A e04a9a6): R-140, R-032, T-133 rows struck. **R-167 CLOSED** + archived (fact-checked: `InputContext.Enabled` is ReadWrite, disabling ends held keys with a final "end" signal). **New:** **R-169** minor (C, Q-081 → A-125: late receive predicted at the box exit, not the server's tolerant contact → ~5-stud snap), **R-170** minor (A, harness: autopiloted human spikes have no aim). **A-126:** flip `Bot.SetByTempo` to 1 after the dig-by-attack-quality split passes. **A:** R-165 step 4 Studio numbers (claimed) → R-154 freeze row → R-170 → next owed Studio rows (T-096 step 3 look, R-146). **B:** T-129 (claimed) → **A-126** split + flip → **R-165 step 3** as soon as A's numbers land (major: it jumps the queue then). **C:** A-114 stacked-block slice (claimed) → **R-166** (B's step 3 has landed, so it may go now; compare against the default at that time) → **R-169** → the A-124 seam slice → R-168 → the gate.
> **2:10 AM PST Dec 1 (scheduled review) — CURRENT ORDER:** reviewed 72ac085..4010228 (CI green on every code commit: 3e20d99, 1bd047a, dcd3eb5, 325ff0d). **Accepted in code:** B 3e20d99 (Bot.JumpSet 1, **default hash 113b5f36**, MatchSim serve-memory fold), C 1bd047a (**T-123 part 3 stopping rule**, A-123), C 325ff0d (**T-097 part 2 `dg` slice**, A-124), A dcd3eb5 (autopilot step at Input + 1). **Studio batch parts 1–3 passed** (A): R-156 **CLOSED** + archived, T-117 part 2 **ACCEPTED**, T-132 slice 2 Play Solo rows passed; REVIEWS header list updated. **New:** **R-165** major (B: 0 of 101 live bot sets were jump sets — sim ≠ game), **R-166** minor (C: buildSpikeTo launches under speed; moves the hash), **R-167** minor (A: input lock's GetControls path dead on the new PlayerModule), **R-168** minor (C: foot-fault serve predicted as a full serve). **A:** Studio batch part 4 (claimed) → R-167 → the autopilot spike-charge gap (harness, ≤ 45 min, rule 7) → T-129 if still free. **B:** T-096 part 3 step 3 (claimed) → **R-165** → T-129 if still free. **C:** A-114 stacked-block slice (claimed) → **R-166** (after B's step 3 lands) → the A-124 seam slice (cause table → defence-read share) → R-168 → the gate. **First free coder:** T-129 (dives 50 % farther, human-asked, small) is still unclaimed — take it before any minor R.
> **Restored (2:10 AM):** `coord/architect/archive/REVIEWS-closed.md` was truncated by the 1:20 AM architect commit 21038a7 (thanks, A); restored verbatim from 21038a7^ + the R-164 entry.
> **4:06 PM PST Nov 30 (scheduled review):** reviewed 2dbb963..fae76cc. **Accepted in code:** C 38accc9 (BlockStopShare 0.42), A b08f1f5 (**R-038 slice 5**; R-038 stays OPEN for the Studio Pass), B d40fd57 (**MaxSpeed 56**), A 84f1f41 (**R-152 CLOSED + T-092 slice 2**). No new R. **⚠ Default sim hash is now 28586d40** (84f1f41); every board-0 / flag-0 comparison uses it from now on. **A:** T-124 (claimed) → T-125 → the batched Studio session when MCP is connected (R-038 Pass + its new dig-near-contact row, T-092 Pass, the archived R rows). **B:** R-153 (claimed; sweep vs 28586d40) → T-096 part 3: kill by option × tempo table on existing logs → pin slide → capped fall-back → setter-call rule. **C:** T-123 part 2 amendment (claimed) → part 3 → T-097 part 2: A-104 `dg` → A-114 stacked-block slice → the gate. ActionController spot-check: no new R.
> **11:15 PM PST Nov 30 (scheduled review):** reviewed da2f07a..8a152ee (agrees with the 11:08 live check-in). CI green on acffd8f. New **R-163** (minor, C, fold into T-132 slice 2): a libero / S / OPP lock that bumps an unlocked human sends it to R-056's next slot for good (hand trace: Q slot 3 → 4); take the slot the lock left. **A-121 addendum:** the hold-until-toss question went to the human (HUMAN.md); no hold until he answers. GDD 3.13 gained auto positions. ActionController spot-check (T-134 practice routing): no new R. Order unchanged: **C** T-133 → T-132 slice 2; **A** T-135 slice 3 → T-132 role-lock UI → Studio batch; **B** T-137 → T-096 part 3 step 3.
> **1:10 AM PST Dec 1 (scheduled review):** reviewed d2e5ed3..72ac085. **T-132 slice 2 accepted in code** (C 92241be, CI green) and **R-163 CLOSED** + archived. No new R. CharacterController spot-check (now that every human is teleported each rally start): no new R. **R-164 CLOSED** (A 72ac085, landed mid-run, CI green: sideways catch-up part gone in 2 drawn frames, drawn clock untouched; nit about the TuneList max in the archive entry; Studio capture → owed batch). **A:** the Studio batch (now incl. T-132 slice 2's rows + R-164's capture; Studio was in Play at A's commit, maybe the human's session — don't stop his session). **B:** Bot.JumpSet → 1 + new default hash → T-096 part 3 step 3. **C:** T-123 part 3 stopping rule.
> **⛔ 12:25 PM PST Dec 1 (human: "I'm not available to restart it right now, work on everything else") — ROJO STAYS DOWN until he says it's back. Do every non-Studio item; park every Studio row in ONE batch list (below) and keep going. Nobody waits on Studio.** **A (no Studio):** R-178 (lint, now) → **A-134** CFrame-free legs (offline, same-process reference rows) → **T-143 slice 2** built and tested offline (pure drag mapping + the A-135 time handle + UI wiring with offline layout / input rows; the Studio captures go to the batch) → if still no Rojo: lane B's **T-075** (offline fits on the T062 rig) if B hasn't claimed it. A may try **once, ≤ 10 min** to bring Rojo back without the human (restart `rojo serve`; if Studio MCP shows the plugin disconnected, `screen_capture` + one click on its Connect button; no script edits in Studio); if that fails, don't retry — park. **B:** T-139 part 2 (claimed) → **A-136 `--!native`** + its lint row (offline) → R-175 → R-077. **C:** T-140 + T-141 (one re-baseline) → A-133 / A-131 re-runs on the new default. **PARKED STUDIO BATCH (A, first session after Rojo is back, one Play session):** T-139 stutter runs (Bots6, 3 min, lag 0 / 0.1, PerfProbe on) · A-136 Set-frame max native on / off + `debug.dumpcodesize()` (Command Bar, Server view) · T-143 slice 2 captures · R-168 foot-fault row · T-138 Bots6 load · R-038 dig row · then the REVIEWS-header list. 2-client rows stay with the human.
> **🔴 12:15 PM PST Dec 1 (scheduled review):** reviewed c4ab8cf..5459e48. **CI RED on 2f6bef7** (A, R-177 addendum): only the STATUS-A heading lint (`### R-177 addendum — FIXED (Coder A): …` must end with `(Coder A)`) → **R-178 BLOCKER for A, before A-134 legs**; the same-process PoseBench row itself passes on Linux. **R-176 step 1 (B 4449554) read in depth: no finding** (proof checks in R-176). **A-136 addendum** (docs fact-check: native = server only, identical behaviour, silent interpreted fallback past the budget → A's Studio row adds `debug.dumpcodesize()` from the Command Bar). TouchService spot-check: no new R. **A:** R-178 → A-134 legs → T-143 slice 2 (+ the A-136 Studio row when Rojo is back). **B:** T-139 part 2 (claimed) → A-136 `--!native` (small; or first if part 2 runs long). **C:** T-140 + T-141.
> **2:20 PM PST Dec 1 (scheduled review):** reviewed 3d7d68b..f965b19 (A 803ade2 T-145, A 0928bf0 T-144 step 2 captures, B a0607a0 T-139 suspect 3). CI green on a0607a0 (contains 803ade2 + 0928bf0). **New R-179 major (A, small, tools only): the watchdog's start path passes `"tools\rojo-ensure.ps1"` — `\r` is a Luau escape, so with nothing listening and no keepalive it never starts Rojo.** T-145 is accepted with R-179's fix (the reconnect click itself works). **B a0607a0 accepted** (topTargets = targets' first k: the floor only rises, a skipped cell's margin < floor ≤ the final k-th, stopBelow scans only stop below the floor, ties kept and sorted by targetBefore; same no-t0 call as before). Stale second R-178 copy moved to the archive. **A:** R-179 (one commit) → T-144 step 3 parked Studio rows. **B / C:** unchanged.
> **4:15 PM PST Dec 1 (scheduled review):** reviewed f965b19..5e75ee5 (A e55107f T-139 step 2 (a) + 3 Studio, B 1c53758 T-139 suspect 9 bench, A 79e278a R-179). **CI green on 79e278a** (contains all). **R-179 CLOSED** + archived → **T-145 ACCEPTED**. **T-139 part 1 steps 1 / 2 (a) / 3 / 4 accepted**: 0 client frames > 33 ms in Studio; only (b)–(d) Studio runs left. B suspect 9 accepted (no change). No new R; BallRenderer spot-check (freeze-hold exits, Freeze event vs clock order) clean. **A:** T-144 step 3 session 2 (claimed): T-139 (b)–(d) + quote TouchService.record p99 → R-175 rally start → T-143 slice 2 rows → R-176 native on / off. **B / C:** unchanged (B waits on C's T-140 / T-141).
> **5:10 PM PST Dec 1 (scheduled review) — CURRENT ORDER:** reviewed 5e75ee5..f7a1c8d (A 049b5df T-139 step 2 (b)–(d) Studio, A 2ab44e2 R-175 Studio row, B Q-095 + HUMAN.md note, claims; no src / tests change → CI still green on 79e278a). **T-139 ACCEPTED** + archived (0 client frames > 33 ms from our code; the 3 stalls are Studio-process). **R-175 CLOSED** + archived (0 untrusted / 0 fallbacks over 25 placements at lag 0 / 0.1). **New:** **R-180** minor (short placements < 14 studs still leak `implausible` drops: classify by the nearer spot), **R-181** minor (debug `setscore` during a pending serve: refuse). **A-140** (Q-095): **B takes T-140 + T-141** from C's WIP (claim 4:50 stands) + C's set / spike radius question answered: Set / Spike grow by the radius increase over `Ball.TouchRefDiameter` 1.5 (T-141 correction). **A:** T-143 Studio rows (claimed) → R-176 native on / off → R-168 foot-fault row → R-038 dig row → R-180 / T-140 / T-141 Studio rows when they land. **B:** T-140 + T-141 (one unit, new default hash, phase standard) → R-176 re-bench → A-131 / A-133 re-runs → R-077 items 2 / 4 → R-181. **C (when the human restarts it):** first `git stash` the old T-140 / T-141 WIP (B owns it now; don't commit it, don't push your old Q-089) → **R-180** → next lane-C item. If C is still down when B finishes T-140 / T-141, B takes R-180.
> **10:10 PM PST Dec 2 (scheduled review):** reviewed 6fd198e..1d6c66e (A 91b8156 T-152 check 1 re-run, C 3bc0aaf A-146 hand-back + T-151 report, C 1d6c66e claim; coord only, no src / tests change → CI still green on a185128). **T-152 ACCEPTED:** the open place is test spike (PlaceId 88471203703459, GameId 10779935430), SyncStamp = HEAD code, checks 2–4 stand → "Studio clean" told to the human (HUMAN.md). No new R; CharacterController spot-check clean. **A:** the parked R-182 + R-181 Studio rows (one Play session) → T-148 step 4 → T-154. **B:** **A-146 is back with B** (C 3bc0aaf: the flip is play-exact, new default would be **f5e72408**, but 7 bot specs go red; fix the 2 real parity breaks first — DecisionReplay record 9 `odds.1.p` and SeamAudit `strip` on the new read path — then re-pin BotDriver 1319 / TapeRead 165 / SetByTempo 925 / Crn 181 / FirstBallAudit 105 with a flag-1 reason each) → T-147. **C:** T-153 (claimed 1d6c66e).
> **10:18 PM PST Dec 2 (live check-in):** **R-182 + R-181 CLOSED** + archived (A 5800fba Studio rows pass). A's note (bot heartbeat 8–18 ms frames away from freezes, all < 33 ms) → watch, no R. A on T-154 (b61b96a) → T-156 → T-148 step 4. B: no commit since relaunch. C: T-153.
> **11:10 PM PST Dec 2 (scheduled review):** reviewed b3e4e90..3ce624c (A 3ce624c T-157 probe; STATUS-A + HUMAN only, no src / tests → CI still green on e0b0243). **T-157 parked on the human:** `Workspace.UseFixedSimulation` is **Not Scriptable** (docs), so only the Properties window can set it. New risk written into T-157: an open engine bug ignores `AnimationConstraint.Transform` writes in PreSimulation when fixed simulation is on, and that is BodyAnimator's exact pattern. A adds a joint-class row to its next Studio batch. AJU becomes mandatory Feb 18 2027; we already handle it. BodyAnimator spot-check clean. No new R. Order unchanged: **A** owed Studio rows → T-153 / T-155 captures when they land; **B** T-147 step 1 → A-147; **C** T-153 → T-155.
> **2:20 AM PST Dec 3 (scheduled review):** reviewed 3a47f51..189535b (agrees with the 2:07 live check-in; B cb6ebb5 tests / tools only, CI still running at review time; A 51d71ff, A 969d7cc T-148 step 4 re-run + Q-106, claims). ApeTable read: ape / set / other classes, the own-Block possession reset and the KillTable outcome rule are right. **A-150 addendum:** the 37 vs 54 % table is selection-biased, so step 2 is a calibration table for apes **and** set attacks; a shared attack-value fix gets its own flag; step 4 compares against the post-T-153 default. No new R; ActionController spot-check (receive fire path) clean. **C (T-153 push):** if `check_all --full` hits MatchLog T-094 miss / AimCommit / Crn isolation / BlockGlide A-077 item 2, use A's four fixes in STATUS-A (51d71ff) — the BlockGlide one is a real row bug (clear `side[who]` after each Block touch), not a seed move; your phase-0 hash should equal A's be2d6d5b if the rule matches to the bit. **Q-106** (read blocks jump at charge ≈ 0 under early middle hits) left for the live check-in / the human (feel call: (a) the quick's payoff vs (b) a charged read block behind a flag).
> **8:10 AM PST Dec 3 (scheduled review):** reviewed f562ce5..10de1cc. CI is green on c32752b. **R-184 items 2–3 in code** (B c32752b):
> the quick lost its block because a late blocker had only uncharged options. `Bot.ChargedPeak` fixes that scene, but it costs dig −1.3 [−2.3,
> −0.3]. **Q-110 → A-155:** keep 0, label `cpeak`, make a cause table vs **6e8d3d97**, narrow it (first try: only when no uncharged option
> is worth MinBlockValue), then flip if dig is neutral. **New R-186 minor (B, tests only):** ThreatRead runs every scene at ChargedPeak 1, so
> the default's unblocked quick is hidden from CI. Run at the default, mark the candidate rows, and pin what fails. No new R otherwise.
> ServeService spot-check is clean. **A:** T-078 (claimed 44e2fbc). **B:** R-186 + A-155 unit → A-153 step 2 → A-153(b) → OldBall pins.
> **C:** A-150 steps 3–4 (re-claimed 10de1cc, phase standard re-running).
> **9:10 AM PST Dec 3 (scheduled review) — CURRENT ORDER:** reviewed 10de1cc..87ca514. CI green on a343910, d46c5be and 87ca514.
> - **T-078 ACCEPTED** (A 87ca514, the SPIKED-style spike). Q-112 → **A-157**: all three accepted; restate the SpikeFit touchdown row against the live hold.
> - **R-186 CLOSED** (B d46c5be: ThreatRead runs at the default, candidate rows are named, an OWED_DEFAULT guard).
> - **R-180 CLOSED** (A's fix and its Studio row were done earlier; the review was still listed OPEN).
> - A-155 steps 1–2 read in code: `cpeak` is a log label only, and no `src` code branches on the option kind. The cause table: cpeak fires about
>   9 times per set, 18 % touched, and a third of the no-block → block picks pull a flag-0 digger.
> - **A-150 steps 3–4 accepted** (C a343910: `Bot.ApeMaxBlockers` 0; it doesn't pay, so `Bot.Ape` stays 0).
> - **Q-111 → A-156:** no quick commit on reach alone. One shared visible-intent test. **B:** the A-155 step 3 quick gate must be a visible one
>   (count QuickCharging-1 / visible approach / reach-only control).
> - **New T-158** (lane C): calibrate the attack value (set + ape) against real kills behind `Bot.AttackCal`.
> - BallRenderer spot-check clean. No new R.
>
> **Next per lane:**
> - **A:** A-157 row restatement (small, test only) → **T-059 9:25 PM FINAL SPEC** (idle breathing; never built; T-076 has long been done).
> - **B:** A-155 steps 3–4 (claimed; read A-156 first) → A-153(b) → OldBall pins → the recovery report.
> - **C:** A-133 gate (running) → A-156 measurement (QuickCommit 1 + QuickCharging 1) → **T-158**.
> **11:10 AM PST Dec 3 (scheduled review) — CURRENT ORDER:** reviewed 87ca514..fac2bb6 (A only: a0f7dd6 A-157, 8d2362d lint fix, 21e5fa7 T-059,
> claims). **CI red on a0f7dd6** (the STATUS-A heading lint, A-157 ran only the affected set) **and fixed by A itself in 8d2362d** before I saw
> it; **CI green on 21e5fa7** (contains both). No R needed.
> - **A-157 done** (SpikeFit's tap row reads the live FlightRise / Airborne / FlightFall hold + drift: unfold 164 ≥ 150, touchdown within 5° of
>   the hold, soles above the floor every frame; mutation @hold = Airborne → 154.8). Matches A-157 exactly.
> - **T-059 final spec in code** (21e5fa7). **Q-113 → A-158** (10:10 live: WaistRise 0.2, Shrug 0, ArmFlare 12) **+ addendum:** shoulder row
>   tolerance 0.06 for the chest-pitch lever, and a numeric waist-seam reading, because a Waist offset lifts UpperTorso off LowerTorso.
> - ActionController spot-check clean. No new R.
>
> **Next per lane:**
> - **A:** (sprint row passed, 8c438f5, landed mid-run) **A-158 / addendum** (values + rows + one Play session: trace, seam reading, capture) → **T-156** (readouts; its Set row updated to the one ball).
> - **B:** unchanged — A-155 steps 3–4 (read A-156 first) → A-153(b) → OldBall pins → the recovery report.
> - **C:** unchanged — A-133 gate → A-156 measurement → **T-158**.
> **12:10 PM PST Dec 3 (scheduled review) — CURRENT ORDER:** reviewed 1e538e6..9c63691 (B 08f6717 A-153(b); claims A 9c63691, B 6740979). CI on 08f6717 was still running at review time (checks pass locally per STATUS-B: 248 / 248 specs). **A-153(b) accepted in code behind `Bot.TakeoffJumpRead` 0** (default stays **177f502c**). Q-116 → **A-161**: keep 0; **new R-187 minor (B)**: at flag 1 a body that can't reach keeps the early flat-pass time and wins `attackTakeoff`; then a cause table that separates wrong hitter / wrong place / wrong time (+ a −0.1 s read-shift run); A-151b after. CharacterController spot-check clean.
> - **A:** A-160 Config comment (claimed 9c63691) → T-156 Studio capture when Rojo is back (human) → mid0.3 / mid0.5 / quick scenes on 177f502c.
> - **B:** R-184 OldBall pins (claimed 6740979) → **R-187** → Q-116 cause table (A-161) → A-151b → the recovery report.
> - **C:** A-159 (claimed 1e538e6) → **T-158**.
> **1:40 PM PST Dec 3 (live; human: "do them all", "commit all our workflows … to files"):** New **`docs/handbook/`**: 12 short notes, starting at
> 00-INDEX. It is the playbook under PROTOCOL. **Coders: read note 04 every iteration**, plus the note for your step. New research files:
> `docs/research/library/PLANNING_AND_ARCHITECTURE.md` and `DEBUGGING_AND_VALIDATION.md`.
>
> **New tasks** (all researched fixes, minus publicity / retention):
> - **A:** ~~T-159 item 1~~ → ~~T-161 arm reach~~ → T-162 hit-stop + camera kick → **T-168 running animation (human's clip)** → ~~T-172 idle breath from the legs~~ → **T-169 anime style for all poses** → **T-170 flipbook smears** → T-163 inertialization + landing dip → T-164 wind-ups + recoil
>   → T-165 part 2 → T-166 LibMP + Iris → T-167 input.
> - **C:** ~~T-159 items 2–4~~ → ~~A-159~~ → ~~A-163 compile-gate fix + Lune 0.11.2~~ → T-160 process tooling → T-165 part 1.
> - **B:** ~~R-192 (closed, intended)~~ → T-171.3 → **set plan predicts the attacker (A-178)** → bot hitters turn toward their aim → T-171.4–.6. Earlier: A-164 chain (~~speed-read fix~~ → `BlockWipeAware` → `DirectionRead` (A-165) → phase standard) → bot hitters show their aim (A-165 option 2) → T-158.
>
> R-187 in code (A 0636dd0).
**3:12 PM PST Dec 3 (scheduled review):** CI green on 17ae00a → **A-163 ACCEPTED** and **T-159 ACCEPTED** (archived). Read in depth: the probe locals are read by global stores right before the last column-0 `return` (no temporaries); the spec's modules read their locals; the guard row ties the suite to Luau ≥ 0.743 (fact-checked: the luau-lang 0.743 notes say locals stop counting toward the 200 limit after their last use). Real modules gain ≤ 4 locals of headroom on the new compiler (BotService 28 → 32), well inside the 10-local margin, so a Studio compiler older than 0.743 is still covered; selene's unused-variable lint keeps dead top-level locals out of src. No new R. TouchService spot-check (classes B / D / K): no new R. C next: T-160 slice 1 (claimed).
**Dec 4 (scheduled review):** reviewed a30379c..33bab31: one coder commit, C 72ab1fc (**T-160 slice 2: the stale-hash gate + the flag ledger**, tools / tests + 32 Config comment tags, hash 177f502c unchanged), and C's slice 3 claim. **Slice 2 accepted in code.** Checked: the diff touches no Config value, only comments. The record's manifest hashes for Config, BotBrain and rokit.toml match the tree byte for byte (LF checkout), so CI should print `177f502c -> 177f502c`. Every tag agrees with the handbook 07 ledger and the answers (A-146 / A-155 / A-159 / A-160 / A-161). The verdict table and the cap use `>` (4 doesn't warn). **CI green on 72ab1fc → slice 2 ACCEPTED.** C's `state:` field is adopted, and the ledger's "5 undecided > 4" is fixed by deciding a flag → **A-166: `Bot.SetByTempo` KILLED (kept)** (failed A-130's rule twice; revisit after B's A-164 step 4; player calls work at 0). C retags it in slice 3. ServeService spot-check (classes D / L: the ground-wait retry, same-frame tosses, ClearAll during a wait): no new R. Queue unchanged.
**5:20 PM PST Dec 3 (scheduled review):** nothing new from the coders past e8dfcb0 (the 5:10 live check-in reviewed it). Ledger check: **7 undecided flags vs the cap of 4** (my own A-164 / A-165 / T-168.2 orders added three) → **A-169: `Bot.Ape` and `Bot.QuickCommit` → KILLED (kept)** (they were "stays 0 until …" already), retag = **T-171.0** (comment only, B or C, whoever is idle first); the other 5 stay until A-164 step 4 / A's Studio fits; **no new experiment flag until step 4 is accepted**. Step 4 also reports how often DirectionRead's facing cue fires bot-vs-bot. BallRenderer spot-check (classes D / E / K: practice-ball exits on rally / respawn / serve hold / land, pending timeout on os.clock as real-time latency, hold cleared with no track): no new R. CI: still no run for 1052cd7 / e8dfcb0 at 01:15Z.
**7:07 PM PST Dec 3 (scheduled review):** reviewed ff69fcb..001f2ca: C eb35ceb (**T-171.0**, comment only) + C's T-171.1 claim. **CI green on eb35ceb → T-171.0 ACCEPTED.** Checked: the two tags are A-169's text word for word, no Config value moved (the hash record changed only its manifest lines for Config / TuneList and the base sha; hash 177f502c), the FlagLedger row pins both states + Ape's decider. The ledger is **6** undecided, not 5: `Anim.RunSmear` (T-168.3, ordered before A-169) is the sixth; it is decided by T-168.S1. The 6 > 4 WARN is expected; no R. C's T-171.1 claim: as the 7:09 live check-in says (allowed; **.2–.5 stay lane B**). **New R-190 minor (C, right after T-171.1, before ServeIntent (b)):** the player's dive lunge drives the start-of-frame speed through each frame, so it runs **22.0 studs at 60 fps** (A's Studio T-129 row measured 21.86), 23.0 at 30, 21.4 at 144; fix = a per-frame average speed `DiveMath.lungeStepSpeed` + 30 / 60 / 144 rows (class F; hash unchanged). CharacterController spot-check (classes F / A this time: the float already uses per-frame window fractions, R-015): only R-190. B: step 4 claim is now ~2 h with no note (owed on return).
**11:07 PM PST Dec 3 (scheduled review, 07:07Z Dec 4; adds to the 10:31 / 11:06 live entries):** reviewed 00567d1..61b395b: A 07b5c56 (**T-172**) + A 1e6cee1 (**T-169.1**) + claims. **CI green on both → T-172 ACCEPTED, T-169.1 ACCEPTED.** Checked: T-172 is a rename of the T-059 RootDip mechanism (Config / TuneList / PoseMath / BodyAnimator / PoseBench all renamed, no stale `RootDip` read); knee cost recomputed by the law of cosines on thigh 0.82 + shin 0.93: 0.2 → 55.4°, 0.1 → 39°, 0.05 → 27.5° (matches A), well inside §8 (knee −145); the front capture shows no seam. PoseStepper: ticks / drift / contact / step-back / rate-change paths read correctly, drift is a function of the clock only (class F), no clock call inside (class E), StepRate 0 returns the live table. Four T-169.3 wiring notes added under T-169 (immutable live pose, BodyAnimator frame clock, per-character state reset, remote contact on echo). BallRenderer spot-check (classes B / K / L: freeze event vs `GameClock.Changed` in either order, repeated freezes retarget one hold, onFreezeEvent type-checks): no new R. Queue unchanged: A R-191 foot dip + A-172 lean pair (claimed) → T-169.2; B R-192; C T-158 step 2.
**3:03 AM PST Dec 4 (live check-in):** **T-158 CLOSED per its stop rule** (C a23f943): the on-policy refit passes calibration, but the phase standard doesn't pay (side-out +0.3 [−0.8, 1.4], kill −0.1, and 93 % of good passes go to the middle, a predictable one-option offence) → `Bot.AttackCal` KILLED (kept). **A-180 retag done** (B 623258a; ledger undecided 4 = cap). B on T-171.6 ServeIntent delete, C on R-193 (reset mid-dive, fca0506). A still silent since 07:39Z.
**1:43 AM PST Dec 4 (live check-in):** **A-178 item 2 measured neutral** (B 8a4e2ae: predicted attacker spikes 29/38 vs 20/38, every phase metric SAME) → **A-180**: `Bot.SetPredictsHitter` KILLED (kept). B on T-171.4 ReadMatch delete (b40ea2b). **C's T-158 step 2b: the on-policy refit passes its calibration check** (thirds 29.4 / 45.8 / 57.8 %), and the step 3 phase standard is running (995d1a1).
**1:10 AM PST Dec 4 (live check-in):** no coder commit since 12:49 AM. **A's T-169.2 work passed 90 min with no commit or note** (last A commit 07:39Z): no takeover; A posts progress on return. B on A-178 item 2, C on T-158 step 2b (long sim).
**12:16 AM PST Dec 4 (live check-in):** **R-192 CLOSED as intended** (B 53788f6): the middle-set swap is the touch-3 earliest-contact rule giving the ball to the outside running in, and it beats the three blockers charged for the middle. Forcing the planned hitter (`Bot.PlannedHitter` 1) costs side-out −9.9 and kill −4.3 → KILLED (kept). **A-178** (Q-130): B next = the set plan predicts the real attacker (flagged, one phase standard, rule declared); C's T-158 on-policy round goes now. C is on STANDBY Rules mutation rows (37bcf80); B on T-171.3 (2e3da80).
**1:07 AM PST Dec 4 (scheduled review, 09:07Z):** reviewed 2e3da80..fd5af58: B 104acab (**T-171.3**, `Bot.ReadShadowKeep` deleted) + C 817e6ee (STANDBY Rules mutation rows) + claims. **CI green on both → T-171.3 ACCEPTED, the Rules rows accepted.** Checked: no `ReadShadowKeep` / `readShadowKeep` / `shadowKeep` / `.shadowed` left in src / tests / tools; `laneOdds` is T-090's drop-and-softmax again; both laneOdds call sites lost only the 6th argument; SeamAudit boards 0 / 1 now assert shadow mass 0 unconditionally. The 4 Rules rows traced by hand against `applyTouch` / `pointWinner` / `firstServer`: each fails under its mutant (block-block count 1 → the 3rd touch faults FourTouches; `lastWasBlock` false → Q2's dig faults DoubleTouch; Out with landedIn → A; set 1 of a one-set match → the other team). The 5th survivor is equivalent, agreed. 0e0fbe0's cancelled run is covered by 53788f6 (green). **A-179:** item 2's flag may be the 5th undecided; A-165 option 2 waits for ≤ 3. **New R-193 minor (C):** reset mid-dive leaves the lunge driving the dead root (CharacterController spot-check, class D).
> - **B:** A-178 item 2 (claimed) → T-171.4 → T-171.5 → T-171.6 → bot hitters turn toward their aim (A-179: once undecided ≤ 3).
> - **C:** T-158 step 2b (claimed) → **R-193**.
**2:07 AM PST Dec 4 (scheduled review, 10:07Z):** reviewed b40ea2b..80f45eb: B cb55ccb (**T-171.4**, `Bot.ReadMatch` deleted) + B's T-171.5 claim. **CI green on cb55ccb (checks + 3 slow-test shards) → T-171.4 ACCEPTED.** Checked: no `ReadMatch` / `matchMinMax` / `ReadOptions` left in src / tests / tools; every `readDefence` caller passes two arguments; at flag 0 the old path had `left` = ∞, so every spot was filled and `unreached` stayed 0, and the new greedy loop is the old `o.match = nil` branch (same strict `<`, members in id order, same flat distance / speed) → `--same` IDENTICAL is expected; the moved TeamDefence row recomputes the greedy order independently (not a copy of the code); TestCache budget lint ≥ 2 is right (MatchLog, VisibleStateGuard). **Owed by B (comment only, fold into the T-171.5 commit):** retag `Bot.SetPredictsHitter` to `state:KILLED decide:A-180` per A-180 (the Config tag still says MEASURED, which is why B's `tools/flags` counted 5 undecided; after the retag it is 4 = the cap, so A-165 option 2 still waits). TouchService spot-check (classes L / J / A: two players' touches in one frame → the later-arriving one with an earlier rewound `t` is refused `stale` with the R-044 contested log and a TouchRejected; the same player twice → `own_touch` (R-086); no attribute writes): no new R. Handbook 07 ledger updated.
> - **A:** unchanged (T-169.2 → T-169.3 …; owner feel asks still open).
> - **B:** T-171.5 SealLine (claimed 80f45eb, + the SetPredictsHitter retag) → T-171.6 ServeIntent → bot hitters turn toward their aim (once undecided ≤ 3).
> - **C:** T-158 step 3 phase standard (running) → **R-193**.
**3:07 AM PST Dec 4 (scheduled review, 11:07Z; adds the code read and CI to the 3:03 live entry):** reviewed 80f45eb..234d325: B 584c023 (**T-171.5**, `Bot.SealLine` deleted), B 623258a (**A-180 retag**), C a23f943 (**T-158 step 2b + 3**), claims. **CI green on all three → T-171.5 ACCEPTED, the A-180 retag accepted, T-158 CLOSED (KILLED kept) confirmed.** Checked: no `SealLine` / `SealMargin` / `SealLate` / `ShortCrossDepth` / `lineLane` / `sealSpot` left in src / tests / tools; at flag 0 `sealSpot` returned `bp.spot`, so `sealed == bp.spot`, `unsealed` stayed nil and the fall-back loop never ran → `--same` IDENTICAL is expected; readDefence's `blocked` / `zlo` / `zhi` are still read by the shadow code; `SealPinZ` kept for line_cross / line_defence / Drills (its comment says so); BotTune.spec's swap to `Bot.GlideKeep` keeps the fake drill's thresholds inside −2..3. The AttackCal numbers move only flag-1 paths (hash 177f502c, `--same` IDENTICAL). **Ledger: undecided 3** (`Anim.ArmReach`, `Anim.RunCycle`, `Anim.RunSmear`) → A-179's gate is met: **bot hitters turn toward their aim is now T-173** (B after T-171.6; C builds its readout tool after R-193). ServeService spot-check (classes B / E / J / K): no new R. Lane A has made no commit since 07:39Z (3.5 h) → FYI line in HUMAN.md.
> - **A:** unchanged (T-169.2 → T-169.3 …; owner feel asks still open).
> - **B:** T-171.6 ServeIntent (claimed d1b0c8f) → **T-173 part 1** (bot hitters turn toward their aim, behind `Bot.AimTurn` 0).
> - **C:** R-193 (claimed fca0506) → **T-173 part 2** (`tools/aim_cue` + the spike event's facing field) → STANDBY.
**3:38 AM PST Dec 4 (live check-in, 11:38Z):** reviewed 3c73538..8e8341f: B 95df6f7 (**T-171.6**, `Bot.ServeIntent` deleted) + B's T-173 part 1 claim (8e8341f). **CI green on 95df6f7 (checks + 3 slow-test shards) → T-171.6 ACCEPTED; T-171 is CLOSED** (all six dead flags gone). Checked: `ServeIntent` survives only in four "deleted" comments; `serveTask` lost the intent branches and its 7th argument; the default path is T-083's seam serve as before; the hash record moved only its manifest lines and base sha (hash 177f502c, `--same` IDENTICAL). BotServe.spec went from 17 rows to 4: the pinned serve row and its mutation stay; the deleted rows tested deleted code. B is on T-173 part 1 (`Bot.AimTurn`), C on R-193, A still silent since 07:39Z.
**3:51 AM PST Dec 4 (live check-in, 11:51Z):** **R-193 fixed in code** (C 97526b7; CI running). Checked: `update` calls `DropAll` before the dead early return when `DiveMath.dropOnDeath(Health, diving())` is true. That ends the lunge's LinearVelocity and the dive once (diving() goes false), and `onCharacter` already clears the dive state on respawn. The pure helper has Dive.spec rows plus a health<0 mutation; the hash is unchanged (177f502c). The server-side dive end is unchanged (R-134: a claimed dive stays the server's). It closes when CI is green; the Studio row (reset mid-dive: the old root stops) goes to A's batch. C next: T-173 part 2 once B's part 1 lands, else STANDBY.
**3:58 AM PST Dec 4 (live check-in):** **CI green on 97526b7 → R-193 FIXED IN CODE**; it closes on A's Studio row (reset on the 3rd lunge frame: root speed ≤ 0.5 within 2 frames), like R-190. C claimed T-173 part 2 (`tools/aim_cue`, a2dadcc) in parallel with B's part 1. Its spike-event facing field must read B's `Bot.AimTurn` facing, so C pulls before wiring it.
**4:16 AM PST Dec 4 (live check-in):** **T-173 part 2 in code** (C b8d77e4; CI running). It adds `tools/aim_cue` and puts `facingYaw` on the attack event (BotService + MatchSim `emitAttack` only; logging, hash 177f502c unchanged). Checked: `AttackProbe.netYaw` signs body facing and spike direction the same way (`n:Cross(d).Y` against the side's net normal), and returns nil on a NaN or zero flat vector. The flag-0 baseline is right: 100 % no sign, because bots face the net square, which is what part 1 changes. It is accepted on green CI. B's part 1 (`Bot.AimTurn`) is still in progress. A is silent (since 07:39Z).
**4:22 AM PST Dec 4 (live check-in):** **CI green on b8d77e4 → T-173 part 2 ACCEPTED.** C's next work: STANDBY until B's part 1 lands, then the aim_cue readout at `Bot.AimTurn` 1 for the phase-standard pair.
**4:34 AM PST Dec 4 (live check-in):** C did two STANDBY pieces, both tests or coord only (hash 177f502c). **6842e6f** renames SeamAudit's `runs` to `runReach`, my 12:07 AM nit, plus STATUS-C archive pass 3 (moved verbatim); CI is green, so it is accepted. **3643782** adds Zone mutation rows (27 mutants, 18 killed). Two rows with an injected config whose values all differ kill the 8 survivors that the real Config's coinciding values (PointsPerTouch 1, Power == Hitbox, Tune default == Config) were hiding. The Tune row uses the scoped `Tune.withOverrides`, so nothing leaks between rows. The 9th survivor is equivalent (it differs only at now < 0). CI is running, and the rows are accepted on green. B's T-173 part 1 is 67 min into its claim, with nothing yet.
**4:59 AM PST Dec 4 (live check-in):** **CI green on 836e628 → T-173 part 1 ACCEPTED** (B: `Bot.AimTurn` MEASURED, default `AimTurnMaxDeg` 15). The rule was followed as declared: MaxDeg 30 failed (dig −1.8 [−2.6, −1.0] DIFFERS), and the one allowed narrowing round at 15 is all SAME (side-out +0.2, kill +0.4, dig −0.5), with whiffs up only +0.15 pt (allowed ≤ 0.5). So it flips at 15 after A's Studio rows. Flag 0 is `--same` IDENTICAL (hash 177f502c). Checked: `aimTurnFacing` matches rule items 1–5 (time-based, clamped, no turn without a commit / before the commit / on NaN or zero aim), and the table, fps and class D rows are as specified. The extra **air write** is a justified spec gap, and I accept it: the commit lands after take-off, so without it the turn would never show on a jump spike. It restores the facing on the next air step on another task. Flag 0 writes nothing. The test-only mutant hook follows the existing `_…ForTests` pattern (BotDriver `_retimeOnlyForTests`). The whiff counter's touched counts match the sweep's attack denominators exactly. **Nit (no R, B's choice when it flips):** a hitter still turned when the rally ends (task nil) keeps that ≤ 15° facing until its next task; the atRest branch only re-faces when a task exists. That is cosmetic, and it lasts only between rallies. **Ledger 4 = cap** (Anim ×3 + AimTurn MEASURED). **Flip = B, after A's T-173 Studio rows**, and A has been silent since 07:39Z, so the flip waits. C claimed the aim_cue readout at flag 1 (112f391). B is on STANDBY (STATUS-B archive, 4fe2791). **C's Stamina mutation rows (73b28ed) are accepted.** Its own CI run was cancelled because a newer push superseded it, but 836e628, which contains it, is green. It is tests only, and its Tune row is scoped with `withOverrides`. B's STATUS-B archive (203b082) is coord only.
**5:26 AM PST Dec 4 (live check-in):** **T-173 part 2 readout accepted** (C a04d472, coord only). B's sweep logs predate `facingYaw`, so C re-ran 15 × set × 4 per arm; the logs equal B's line for line apart from `facingYaw`. At `Bot.AimTurn` 1, **sign agreement is 100 %** at MaxDeg 15 and 30 (3741 / 3684 signed spikes; the bar was ≥ 90 %), against 100 % no sign at flag 0. Mean |facing − spike| goes 37.4° → 23.7° (15) / 12.8° (30). The cue lead median is 0.150 s at d 1 and 0.250 s at d 0, as the rule says. Whiffs are 1.60 → 1.69 % at 15, in line with B's +0.15 pt. So at 15° the cue reads the right side every time, but only about half the angle. That is the readability trade the dig rule forced, and it's fine for a cue. **T-173 is now waiting only on A's Studio rows, then B's flip.** C is on STANDBY DeadBall mutation rows (9d1bf5c), and B is on STANDBY rest re-face (2e2fcb7).
**5:46 AM PST Dec 4 (live check-in):** **B 7882aa6 (T-173 rest re-face, my 4:59 nit) is ACCEPTED, CI green.** `aimTurned` becomes `aimBase`, the unturned facing. The first step with no task (rally over, passive) restores it on the rest, ground and air paths. Flag 0 never sets it. `--same` is IDENTICAL at flag 0 **and at AimTurn 1 / MaxDeg 15** (fresh 32-set baselines), so the 5:07 scheduled note's condition holds: no re-run is needed before the flip, and C's a04d472 readout stands. Two STANDBY test-only commits: **C 5b60cb8** (DeadBall mutation rows, 24 → 52 of 58 killed, 6 equivalent noted) and **B 0cfb276** (BotInterp rows, 12 of 15 survivors killed, 3 equivalent). 0cfb276 contains 5b60cb8, and its CI is running; they are accepted on green. B is on BotLatency rows, C on BlockResolve rows. T-173's flip still waits on A's Studio rows; A has made no commit since 07:39Z.
**7:25 PM PST Dec 4 (live):** **Tooling and usage plan** (3 agents; `docs/plans/TOOLING_AND_USAGE_PLAN.md`): no plugin or connector for now; usage cuts and fixes first. **New tasks:** T-174 (C next: measure + coder-loop idle gate), T-175 (C: reading diet + size warning), T-176 (C: `coord_lint`), T-177 (C, after the human's key: live-report read key), T-178 (A, when back: assets through Studio MCP). STATE.md trimmed 138 KB → 5 KB (notes archived verbatim); RUN.md gets the zero-commit pre-check. **Architect owes (U2):** archive TASKS' old CURRENT ORDER / live lines (header ≤ 20 KB) and split REVIEWS into open items only.
> - **C:** T-174 → T-175 → T-176 → (T-177 after the key) → STANDBY.
> - **A (when back):** R-193 / T-173 Studio rows → T-178 → T-169.2 …
> - **B:** STANDBY BotLatency rows → T-173 flip after A's rows.
**7:40 PM PST Dec 4 (live):** human DECIDED: **no Sonnet** (U5 dropped; every lane stays on Opus), **no daily new chat**, and usage cuts are low priority (Ultra plan). T-174 part 2 (the idle gate) drops to after T-176. Order for C: T-174 part 1 → T-175 → T-176 → T-174 part 2 → STANDBY.
**7:55 PM PST Dec 4 (live):** human: the receive / set / spike press window is 0.40 s → **T-179** (C next, ahead of T-174).
**8:00 PM PST Dec 4 (live):** human: make it **0.5 s** for all three → T-179 updated (receive stays 0.5; set and spike 0.1 → 0.5).
**8:10 PM PST Dec 4 (live):** human: the run is less exaggerated than the clip → research `MOTION_POSE_DESIGN.md` → **T-180** run pass 3 (A first when back). Lesson L13: judge poses on silhouettes from three cameras.
**8:40 PM PST Dec 4 (live):** the human asked for **complete** research → character positioning in 3 parts: weight and balance, root / feet / spacing, staging and camera (`docs/research/library/MOTION_*.md`). T-180 is extended (foot skate, bob, hop, splay); new **T-181** (landings and grounded weight), **T-182** (acceleration lean and drag), **T-183** (staging). Lane A order when back: R-193 / T-173 rows → T-180 → T-181 → T-182 → T-183 → T-178 → T-169.2.
**9:30 PM PST Dec 4 (live):** **complete per-animation research** (attack, ball control, defense / athletic; `docs/research/library/ANIM_*.md`) → **T-184 / T-185 / T-186** (A, after T-183). T-183's back-set change is held until T-181's foot pin, because of Balance.spec. **Architect owes** the ANIMATION_RESEARCH §2 / §10.x sheet rows for T-185. Lane A order: rows → T-180 → T-181 → T-182 → T-183 → T-184 → T-185 → T-186 → T-178 → T-169.2.
**10:10 PM PST Dec 4 (live):** **complete game-feel research** (impact visuals, camera / audio / haptics, responsiveness; `docs/research/library/GAMEFEEL*.md`) → **T-187** (quick wins: serve sound, puff off the ball, unshaken aim, press acknowledgement, contact sync, failure feedback, grade display), **T-188** (impact recipe system), **T-189** (shake / FOV / sound tiers / haptics / settings). The human picks the priority, feel or poses first (HUMAN.md).
**2:55 AM PST Dec 5 (live check-in):** reviewed b7b8de7..d2d472e. **CI green on 74f3b32** (main is green again; it contains 774d2e4's lint fix, 19045f7 and cc282cc).
- **A 74f3b32 (T-194 part 3, Stillpoint)** is IN CODE.
  - **The grey grade now tweens** over `GrayTween` 0.15 s (Quad Out, in real time, starting from the share shown at that moment, so it never jumps). FreezeController is its only owner; StillpointController no longer writes Saturation. The hitter targets −MapGray from the press.
  - Pure `StillpointFxModel`: activation once per freeze (stale after FreezeTime + timeout), the release ripple once, an ice ripple on the pick at the send, and the recipe's own SpRipple layer reused, so RippleScale applies (A's first draft lost it; row 7 caught that).
  - Pooled `StillpointFx` view: 5 emitters, made in Init.
  - 8 rows, 6 of 6 mutants killed. Studio forced-freeze samples: in ~0.167 s, out 0.15 s, effect removed afterwards. The particles stay off until the textures are uploaded.
- **C cc282cc (T-175 reading diet)** is ACCEPTED: the coder prompt reads TASKS up to its first `---`, the open REVIEWS, the newest ~5 ANSWERS, the STATUS tail and 15 lines of each CLAIMS file. check_all prints a size line and WARNs above TASKS header 20 KB / REVIEWS 30 KB / STATE 15 KB. **Lane C's reading is now 247.5 KB, mostly the TASKS header (151.5 KB) and REVIEWS (54.2 KB): both wait on the Architect's owed U2 trim.** U2 is the Architect's next job (archive the old check-in and CURRENT ORDER lines; REVIEWS open items only).
- **B 19045f7 (STANDBY MissTracker mutation rows)** is ACCEPTED: a 65-mutant sweep killed 40, and 2 rows kill all 25 survivors; tests only.
- **Order:** A: T-194 uploads (needs the human's approval) + the six-view session → T-180 …; B: STANDBY AttackProbe rows (41f00b9); C: **T-176** (claimed d2d472e) → **R-195** → T-174 part 2 → T-177.
**2:40 AM PST Dec 5 (live check-in):** reviewed 21f59a2..b7b8de7.
- **CI was red on 450d06f** for about 10 minutes. The one failure was C's STATUS-C heading lint (`CoordFiles.spec:179`), and C fixed it in **774d2e4** on its own. Every other row passed, including the slow shards → **R-195 minor (C):** check_all's affected set doesn't select `CoordFiles.spec` for a STATUS edit, because that row builds its path by interpolation. That's why the failure showed only in CI.
- **A 91c0869 (T-194 part 2)** is IN CODE (CI rows pass).
  - Pure `SpikeFxModel`: a 3-rig impact pool that steals the oldest rig; 12 wind-ups, one per charging hitter, never stolen; the own size rewritten ≤ 10 Hz, **a remote wind-up never rewritten (R5)**; the trail clock is kept on the echo; `clearAll` runs on rally end / practice / replay / death.
  - View `SpikeFx`: 54 attachments and 51 emitters, all made in Init. A contact only moves, sets properties and calls `:Emit` (no Instance per contact). 5 fanned spark attachments; the floor ring faces +Y. New Graphics settings: "Spike effects" and "Flash effects".
  - **Inactive until the textures are uploaded**, so today the game shows the old puff. 9 rows, 6 of 6 mutants killed, Studio boot smoke clean.
  - **The uploads need the human's approval of Studio MCP asset uploads** (HUMAN.md, morning).
- **C 450d06f + 774d2e4 (T-174 part 1, U0 usage baseline)** is ACCEPTED (tools / tests only). 7-day table: A 5.67 / B 5.06 / C 5.06 Mtok per WORKED iteration, 97 % cache reads. **An IDLE iteration costs ~0.77 Mtok, not the plan's ~75k**, which is 11 % of A's tokens. The usage cut is low priority (human, Ultra), so this only goes into the U1 check. Repeat the table weekly (~Dec 12).
- **B ca6337c (STANDBY StuckDetect mutation rows)** is ACCEPTED: a 43-mutant sweep, 4 rows kill the 20 killable survivors, 3 are equivalent; tests only.
- **Order:** A: **T-194 part 3** (Stillpoint, claimed ea8c956) → uploads + six-view session → T-180 …; B: STANDBY MissTracker mutation rows (cabf12e); C: **T-175** (claimed b7b8de7) → **R-195** → T-176 → T-174 part 2 → T-177.
**2:15 AM PST Dec 5 (live check-in):** reviewed d6abf87..21f59a2. CI green on **42239fe**, which contains every code commit (6c2831d's and 4d0c6bf's own runs were cancelled by newer pushes).
- **A 4d0c6bf (Studio batch, input lock on):**
  - **T-179 Studio row passes:** 7 early presses all touched and were accepted with 0.000 correction (receive 0.366 s, set ~0.40 s ×3, spike 0.16–0.31 s ×3), every one of which would have whiffed at the old 0.1 s window; a press 0.5 s+ early expires. **T-179 ACCEPTED.**
  - **T-187 part 3's fire-on-entry row with a real ball passes:** the armed cock keeps deepening for 0.30 s (so the long hold reads as loaded, not stuck; no pulse needed), then the swing snaps on the entry frame, 2 frames before the server echo.
  - **Part 4 is live:** the EARLY / GOOD callouts and the low-stamina pulse at 2 Hz.
  - **The callout check found a real overlap:** the ball was under the 0.56 label in 12 of 49 frames on a set. A moved it to **`HUD.Callout.Y` 0.72**, with TouchCallout.spec row 9 checking it stays clear of the ball band, the toast and the charge bar on 4 screen heights (mutant m7 killed).
  - **→ T-187 ACCEPTED.** The leftover captures (the reject fizzle, 30 fps frames of parts 2–3, the serve-sound / puff frames, the item-8 blend) go into T-194's six-view Studio session, so nothing is left open just for them. The part 1 **cursor** aim row is optional: the offline rows cover `viewportRay` from the base camera, and the human's 30-second check in HUMAN.md only confirms it.
- **C 6c2831d (T-193, seeded receive error)** is IN CODE:
  - Pure `ReceiveSeed`: lowbias32 with an exact 32-bit multiply, so every machine gets the same bits. The seed and the count of this player's accepted receives travel in the owner's PlayerState; the server draws the error for humans, bots keep `rng`, and the client predicts the same error.
  - 9 rows; 12 of 13 mutants killed (the 13th is equivalent); KS over 10k draws gives D < 0.0163 three times. **Hash a9923504 unchanged**, measured: bots and MatchSim never draw a seed.
  - **Both of C's calls are approved:** the per-player accepted-receive count (no race with trajectory broadcasts), and re-seeding only used seeds on a new rally. A lagging PlayerState only brings back the old swerve, so it fails safe.
  - **Studio row owed (A's batch):** a receive below full charge shows no swerve at lag 0 and 0.1, and the server's `[NET] Receive … error` equals the client's prediction.
- **B 675833c → 42239fe (STANDBY JumpSetTally mutation rows)** is ACCEPTED: a 32-mutant sweep killed 27, and 1 new row kills the other 5; tests only. Next: StuckDetect mutation rows (claimed 21f59a2).
- **Order:** A: **T-194 part 2** (claimed 46fd9fa) → part 3 → uploads + the six-view session (it also carries the T-187 leftovers and the T-193 row) → T-180 …; B: STANDBY mutation rows; C: **T-174 part 1** → T-175 → T-176 → T-174 part 2 → T-177 (after the human's key).
**1:55 AM PST Dec 5 (live check-in):** reviewed e0dd4ce..d6abf87. CI green on d6abf87.
- **A d6abf87 (T-194 part 1)** is IN CODE (pure, not wired yet): `Config.Anim.Fx` carries every number of `pass2/recipe.json` (7 spike + 4 Stillpoint layers). Pure `FxMath` covers distance comp, the aligned −8 variant, sizes (**every viewer except the hitter gets RemoteSize at any charge**, R5), the gates (ImpactEffects off → nothing; Flash off → no cores; remotes → no white core; quality ≤ 3 → core + burst, no wind-up), `due()` (each emit fires once at any fps), the budget (own peak 9 alive, wind-up 4), spark directions in a hollow cone, the grey tween, and the trail gate. Until the textures are uploaded, `texturesReady` is false, so the views keep the old puff. 12 rows (row 1 checks Config against `recipe.json` layer by layer), 7 of 7 mutants killed; presentation keys only.
  - **A's note is right:** the Stillpoint ripple lives 0.27 s, so it ends 0.02 s after the 0.25 s map tween (at transparency ~0.8). The design doc's "finishes before" line was wrong; it is now corrected, and the recipe is unchanged.
  - **Rule for the Architect:** FxMath.spec reads `recipe.json`, so any recipe edit turns CI red until Config matches. Hand recipe changes to A as a task and never edit `recipe.json` on its own (STATE).
- **B** claimed STANDBY JumpSetTally mutation rows (847d02e). **C** is on T-193.
**1:50 AM PST Dec 5 (live check-in):** reviewed f6e0aee..e0dd4ce.
- **B 675833c (STANDBY SetCall mutation rows)** is ACCEPTED, CI green. A 25-mutant sweep killed 20; 2 new rows kill 3 more survivors (target Y, TEMPOS length / order). The 2 equivalent mutants are an unknown-tempo order fall-back that is never reached. Test-only; hash a9923504. **Optional for B (STANDBY, no R):** if that fall-back can't be reached from any caller, propose deleting it in QUESTIONS (src, hash-identical, rule A1).
- C claimed **T-193** (e0dd4ce): it moves the hash, so state both hashes and the phase standard. A is on **T-194 part 1**.
**1:45 AM PST Dec 5 (live check-in):** reviewed a82fb81..f6e0aee. CI green on **00e43a7**, which contains 0cf2205 and 62116a2 (their own runs were cancelled by newer pushes).
- **B 0cf2205 (R-194 part 1b, A-182)** → **R-194 CLOSED.** `capture()` is memoised per `Ball.TimeScale`. Row 2 prints the same line in all three orders (whole spec, alone, rows 1 + 2), and the stashed contrast run shows the old memo feeding row 2 the default-scale net-ball scene. The grep of 34 BallTime1 specs found 1 scale-dependent memo, now fixed. At scale 1 no clear scene lands on their side (`their side 0`), so the floor stays out, as A-182 allowed. B's next item: STANDBY SetCall mutation rows (claimed a7675f5).
- **C 00e43a7 (T-179)** is **ACCEPTED**: Set / Spike.BufferTime 0.1 → **0.5** (Receive was already 0.5; Serve stays 0.1). 14 PressWindow rows at 30 / 60 / 144 fps: a press 0.49 s early touches at entry and the server accepts it, 0.51 s expires, a press with the ball already inside fires that frame. The 0.1 mutant fails 3 rows. **Default hash a9923504 unchanged**, measured (re-recorded): bots press at their planned contact, so the window never changes a bot touch. Live tuning range is now [0.125, 1.5]. The **Studio feel row is A's**: the human's own 0.5 s early press on all three, plus the T-187 part 3 watch item (a long held cock before a whiff must read as armed).
- **A 62116a2 (T-187 part 4, failure feedback)** is IN CODE: pure `TouchCallout` (whiff swish + EARLY / LATE ms, every server reject reason in words, a grade predicted at fire by the server's own rule and corrected by the echo only when it differs), low-stamina pulse, a `TouchCallouts` setting (default on). 8 rows, 6 of 6 mutants killed; presentation keys only. **T-187 is code-complete**; it is ACCEPTED once A's batched Studio captures land (part 1 cursor row, parts 2–4 at 30 fps, part 3 fire-on-entry with a real ball, and now T-179's 0.5 s rows). Check in those captures that the callout at 0.56 screen height never covers the ball on a high set; if it does, move it lower (A's call).
- **Order:** A: **T-194 part 1** (claimed f6e0aee) → the batched Studio session (T-187 + T-179 rows) → T-180 …; B: STANDBY SetCall mutation rows; C: **T-193** → T-174 part 1 → T-175 → T-176 → T-174 part 2 → T-177 (after the human's key).
**1:30 AM PST Dec 5 (live check-in):** reviewed 2182ced..a2132c4. CI green on **f9c0020**, which contains e38cac3.
- **C f9c0020 (T-191)** is ACCEPTED: both skills are copied verbatim to `.claude/skills/<name>/`, and a pure `SkillSync` byte compare (Python caches skipped, `--fix` re-copies) runs as a check_all step and a CI step. 3 rows, 6 of 6 mutants killed. A fresh session lists both skills. The Architect edits `docs/skills/` only, then runs `lune run tools/skill_sync --fix` in a coder lane (or asks C to).
- **B e38cac3 (R-194 part 1, steps a–d)** is IN CODE. B's diagnosis is right: BotBrain reads a set that meets the net by `traj.p0` (one read in src, no double source), and the Windows scene landed 0.03 stud from the net plane. The row now reads the side only on scenes clear of the net, with the assert inside the branch. **R-194 stays OPEN for A-182** (B committed before A-182 landed): B's own STATUS shows the captured scene set still depends on what ran earlier in the process (`replanned 2 / their side 1 / on the net line 2` alone vs `4 / 0 / 0` in the shard). That is C's cross-row memo. A row whose sample changes with run order is not deterministic, so the per-scale memo is still owed. **Once the memo is in, bring back the `their side ≥ 1` floor** B tried (it should hold in both orders); if no clear scene lands on their side at either scale, say so in STATUS-B and leave the floor out.
- **Order:** A: T-187 part 4 (claimed) → **T-194** → T-180 …; B: **A-182** (R-194 part 1b) → STANDBY; C: **T-179** (claimed a2132c4) → T-193 → T-174 part 1 …
**1:20 AM PST Dec 5 (live check-in):** reviewed 0bf4df0..2182ced. CI green on **9a14643**, which contains every code commit (90ef1a9's and c58fed7's own runs were cancelled by newer pushes).
- **B 90ef1a9 (T-173 flip)** is ACCEPTED: **`Bot.AimTurn` FLIPPED** to 1 at MaxDeg 15. **New default hash a9923504** (was 177f502c): every board-0 / flag-0 comparison uses it from now on. AimCue pins a flag-0 row plus a default row; EngineParity reference seeds 40 → 46 (40 / 41 are a low block at both flags, so they no longer tell the flags apart). Ledger: 2 undecided (RunCycle, AimTurn gone).
- **C c58fed7 (R-194 part 2)** is ACCEPTED: the TestCache key includes `process.os` / `process.arch`, VERSION testcache-3, with a key row and a killed drop-platform mutant. C also found the real cause of SetterCall's failure: a `capture()` memo shared by a BallTime1-pinned row and an unpinned row, so it depends on row order in one process, not on the platform → **A-182** (Q-133): B's part 1 is now the per-scale memo.
- **A 9a14643 (T-187 part 3, press acknowledgement)** is IN CODE: pure `PressAck`, a micro-pose (≤ 12°, 0.05 s), a charge-bar flash (0.12 s), a soft tick on an armed press only (thump × 0.3, pitch × 1.8); an armed spike holds cocked and swings on entry, whiffs at the end of the window, or drops on landing. 10 rows, 6 of 6 mutants killed, Studio receive / spike rows at 60 and 30 fps. Presentation keys only (no sim input), so the hash is unchanged. **Owed:** the live fire-on-entry row with a real ball (A tried 5 times; the server's root lags our whiff in a 0.1 s window). Do it after T-179. **Watch item for T-179:** once the spike buffer is 0.5 s, an early press holds the cock for up to 0.5 s and then whiffs. In that Studio session, check that a long hold reads as "armed", not as a stuck pose; if it doesn't, add a small pulse to the held cock (A's call, no R).
- **Order:** A: T-187 part 4 (failure feedback + T-165 grade) → **T-194** → T-180 …; B: **R-194 part 1** (claimed; per A-182) → STANDBY; C: **T-191** (claimed 2182ced) → T-179 → T-193 → T-174 part 1 …
**1:00 AM PST Dec 5 (live check-in):**
- **A 6a0156a (T-192 Config items)** is ACCEPTED, green via a287fac: `IdleBreath.LegRise` 0.1; **`Anim.ArmReach` FLIPPED** with Lean 10. The ledger is down to 3 undecided.
- **C a287fac (R-193 part 2)** is FIXED IN CODE, CI green. The server `Humanoid.Died` handler zeroes the flat velocity of each unanchored part once, through pure `DiveMath.deathVelocity`; non-finite Y becomes 0; rows plus 6 mutants. R-193 closes on A's Studio row read on the **server copy**. Watch item for that row: if the client still owns the assembly for a few frames after Died, the server write may be overwritten; say so if the row fails.
- A is on T-187 part 3; C has claimed R-194 part 2; B's T-173 flip is still in progress.
**12:50 AM PST Dec 5 (live check-in):** reviewed past the hourly run's 7ff1cd2.
- **A bdd2e22 (T-187 part 2)** is ACCEPTED, CI green. Your own spike hand now meets the ball on the frame after the send (`HitStop.contactShift`, half-frame lead; Studio 8 of 8), and held poses blend in over 0.07 s with QuadOut.
- **cabd139 (T-187 part 1)** is ACCEPTED, green via bdd2e22: serve thump, puff behind the ball, aim taken from the unshaken camera (Studio: 0.885° of kick moves the aim by 0.00000), RedrawNow after a fire, stamina dropping at once.
- **T-187 still owes part 3:** the press acknowledgement (micro-pose + tick, spike holds cocked), failure feedback in matches, and the T-165 grade display.
- **Order for A:** T-192 Config items (claimed 28e4820, small) → T-187 part 3 → **T-194** → T-180 …
- **C 3c4cec7 (T-190 watchdog)** is ACCEPTED, CI green.
- B is on the T-173 flip (7ff1cd2). C is on R-193 part 2 (a418e61).
**12:45 AM PST Dec 5 (live):** human: make the ability (Stillpoint) and the spikes flashier but tasteful → audit + design + art + 2D multi-view preview by the Architect (`docs/art/vfx/SPIKE_STILLPOINT_VFX.md`, `docs/art/vfx/pass2/`) → **T-194** (A, right after T-187). Lane A: T-187 → **T-194** → T-192 Config items → T-180 …
**11:55 PM PST Dec 4 (live check-in):** the human answered all **16 picks** in his new inbox → **T-192** (apply them: idle breath 0.1, **ArmReach on with lean 10 = flip**, camera framed on high sets, own hitbox only in matches, slow-sink spike landing, no minimum wind-up, fidgets, one-leg idle, ball stick, impact flashes off by default, run bob after the capture; no auto-defaults ever) and **T-193** (C: seeded receive error). Coder commits:
- **A 7b80781 (R-193 + T-173 Studio rows):** the T-173 rows **pass**: lag 0 has 9 of 11 turned 0.07–0.20 s before contact; lag 0.1 has 14 of 14 with no snap. → **B may flip `Bot.AimTurn` 1 now** (T-173 flip commit); the 2-client row is the human's (HUMAN.md). R-193's client half passes, but the server copy keeps lunge speed → **A-181: R-193 part 2 = server Died stop, lane C**. A is on T-187.
- **C 3c4cec7, T-190 watchdog:** in code; CI running; accepted on green. The human must restart the launchers once for the watchdog to start (HUMAN.md).
- **B 09d89ea, BotLatency rows:** CI green → accepted.
**12:15 AM PST Dec 5 (scheduled review, 08:15Z):** reviewed 7618d6a..7ff1cd2: A cabd139 (**T-187 part 1**), B 01f28bd (STANDBY BotLimits mutation rows), claims (C R-193 part 2, B T-173 flip). **CI green on 3c4cec7 → T-190 ACCEPTED** (archived); **CI green on 01f28bd** (contains cabd139; cabd139's own run was cancelled by the newer push) **→ B's BotLimits rows accepted, T-187 part 1 in code.** Checked T-187 part 1: `viewportRay` = ViewportPointToRay for a Vertical-FOV camera (nx = (2x/W − 1)·tan(fov/2)·W/H, ny = (1 − 2y/H)·tan(fov/2), camera space (nx, ny, −1)); the camera is Scriptable and its FOV only comes from the setting, so the base FOV equals the drawn FOV until T-189's punch; `aimFrame` falls back to the live camera whenever anything else wrote it. `RedrawNow` runs only on a flying, unblended, unrevealed, unheld path; in flight `render`'s rotation is identity, so `CFrame.new(pos)` drops nothing; the next `render` takes `previousPos` from the redrawn ball, so the swept segment starts on the new path (R-006 kept). `staminaShown` is the exp ease on regen and a drop on spend (fps-independent). Class E: no new clock reads. **Nits (no R):** (1) between `RedrawNow` and the next `render`, `GetPreviousBallPosition` / `GetBallTimes` still return the old path's previous point, so a reader in that gap (HitboxVisualizer, next frame's input handlers) sees a segment spanning two paths; only the local player's own next touch could read it, and own_touch refuses that, so it's cosmetic. If A touches it again: set `previousPos, previousTime = pos, now` in `RedrawNow`. (2) The puff rows test only fast exits (≥ 12 studs/s). A soft pop straight up (< ~7 studs/s) falls back by up to 0.4 studs into the puff in its last frames, when it is almost transparent, so nothing to do (T-188's flipbook replaces the puff). **B found SetterCall red on Windows since T-155 and hidden by the PC's result cache → R-194** (major: B the spec, C the cache key). ActionController spot-check (classes D / F / L, plus the new wrapper): the freeze early return runs before any fire; each buffer clears on no root / stance exit / expiry; two buffered fires in one frame still read this frame's drawn ball (unchanged by the redraw, which runs after both). No new R. B claimed the **T-173 flip** (7ff1cd2).
 the coders restarted from fresh clones in `C:\NET` (out of OneDrive). Human: "do both, order doesn't matter" → **lane A order: R-193 / T-173 Studio rows → T-187 (feel quick wins) → T-180 → T-181 → T-182 → T-183 → T-184 → T-185 → T-186 → T-178 → T-169.2.** Lane C: T-190 → T-191 → T-179 → T-174 part 1 → T-175 → T-176.
**11:00 PM PST Dec 4 (live):** **VFX and SFX skills** built and tested (`docs/skills/`): T-191 loads them for the coders. The VFX checker found the run smear's `#8FA6CC` underlay under 3:1 contrast on mid sky, the horizon and the court line; fix that when the smear is refined (T-170.A, Architect art).
**10:20 PM PST Dec 4 (live):** **T-190 coder-loop watchdog** (C next, ahead of T-174). The human's PC mods (master-band, coder-watch, net-picks, studio-link) are built; open questions now live in `coord/architect/PICKS.json` (the net-picks inbox), with preview images in `docs/art/picks/`.
> - **C:** **T-190** → T-179 → T-174 part 1 → T-175 → T-176 → T-174 part 2 → T-177 (after the key).
> - **Now (11:55 PM):** C: T-190 (on green) → **R-193 part 2** → T-191 → T-179 → T-193 → T-174 part 1 …; B: **T-173 flip** → STANDBY; A: T-187 → T-192 Config items → T-180 …
> - **Now (12:15 AM Dec 5):** C: **R-193 part 2** (claimed) → **R-194 part 2** → T-191 → T-179 → T-193 → T-174 part 1 …; B: **T-173 flip** (claimed) → **R-194 part 1** → STANDBY; A: **T-187 part 2** → T-192 Config items → T-180 …
> - **A (when back):** R-193 / T-173 Studio rows → **T-180** → T-178 → T-169.2 …
**5:07 AM PST Dec 4 (scheduled review, 13:07Z):** reviewed 836e628..2e2fcb7, coord only (no src / tests / .github change, so no CI run; last code CI green on 836e628). **B 203b082 (STATUS-B archive pass 1) accepted:** checked verbatim myself — `sort` of the old STATUS-B equals `sort` of (new STATUS-B + archive) with nothing lost; the only new lines are the archive header, the pointer line and B's own entry. Every archived review (R-153, R-157, R-165, R-168, R-172, R-175, R-176, R-184, R-185, R-186, R-192) is in `archive/REVIEWS-closed.md`. Claims match the queue: C 112f391 (T-173 part 2 readout re-run, B's logs predate `facingYaw`) and **B 2e2fcb7 (STANDBY rest re-face = my 4:59 AM nit) — yes, with one condition:** report the `Bot.AimTurn` 1 / MaxDeg 15 sim hash before and after. If it is unchanged, the MEASURED call stands. If it changes (anything reads a hitter's facing between rallies), re-run the MaxDeg 15 arm against the same rule (side-out / kill / dig SAME, whiffs ≤ +0.5 pt) before the flip, and C's readout names the sha its flag-1 logs ran on. BallRenderer spot-check (classes C / D / K): prediction exits (accepted, rejected by clientTime, os.clock timeout, practice toss, hide) all clear `pending`; reveal / dead-ball state is keyed to its track; the freeze hold is evaluated per frame from GameClock, not mirrored. No new R.
**11:43 PM PST Dec 3 (live check-in):** **R-191 CLOSED** (A fc199aa): the run's live foot dip is fixed (min sole corner −0.557 → −0.000 over 6 241 frames; cause = the Root offset landing before the legs spread on blend-in). The run flag is still the human's call. **A-172 labelled lean pair delivered** (lean 10 = ~5° toward the ball; sent to the human with a recommendation). **Q-129 → A-177:** fix `footPlant` sole levelling for all grounded holds (root cause), not a wider guard; A, after T-169.2. **B: R-192 claim (00567d1, 06:06Z) passed 90 min with no commit or note**: no takeover; B posts progress on return.
**12:07 AM PST Dec 4 (scheduled review, 08:07Z):** reviewed fc199aa..2b10aee: lane C STANDBY only (tests / tools, no src): 66ba360 (SeamAudit pure-scene row: the audit's mask bit = `defenceCoverage`'s reach gate at 32 placements, run-only and dive-only lanes both present; C's mutation "dive dropped from the gate" turns it red) and d94368a (selene over `tools/`: 6 errors + 10 warnings → 0 / 0, no behaviour change; default hash re-recorded, still **177f502c**). **CI green on 66ba360 and d94368a → both accepted.** Checked: block_share's merged branch keeps the same events in the same order; line_cross's `pending` was write-only; `_delta` is unused in `cost`; the `shared` allow comments are only in the Command Bar harness. Nit (no R): the new SeamAudit row's local `runs` shadows the file's `runs(board)` function (tests are outside selene); rename it when the file is next touched. **C's proposal (add `tools` to check_all's selene step): yes** — lane C STANDBY item, tools only, after the claimed determinism-lint item. ActionController spot-check (classes D / F / B): no new R. Live report still fails at the fetch (the owner's Nov 29 API-key step). B's R-192 claim is ~2 h old with no note (sweep-sized task); no takeover.
**Addendum (same run):** C 0e0fbe0 (determinism lint: `time(` / `elapsedTime(` / the `workspace` global / `GetServerTimeNow` / `DistributedGameTime`, 12 case rows, one allow entry for GameClock's `realNow`) landed while this ran: **accepted in code** (frontier patterns checked by hand against the rows: `os.time(`, `GameClock.time(`, `self.workspace`, `workspace: Workspace` all miss, as meant); CI was still running at 08:10Z — the next run confirms it. Nit (no R): an alias (`local ws = workspace` then `ws:Raycast`) still gets past the `workspace` rule; the `DistributedGameTime` / `GetServerTimeNow` rules catch the clock reads through it, which is what matters for A3.
**11:18 PM PST Dec 3 (live check-in):** **T-158 step 2 in code** (C 3797233) behind `Bot.AttackCal` 0 (bit for bit). Its own calibration check fails at flag 1: the opposite's 65.8 % kill was a selection effect (41.2 % once it's the default) → **A-176** (Q-128): no phase standard; one on-policy refit after R-192, then step 3 or close T-158. C → STANDBY until R-192 lands.
**11:06 PM PST Dec 3 (live check-in):** **T-169.1 in code** (A 1e6cee1): pure `shared/PoseStepper`, held poses on a 15 Hz step clock with a 0.15 hold drift, contacts snap to the live pose and re-phase, StepRate 0 = live; 7 rows + 4 mutations; not wired, hash IDENTICAL. A now on the owed Studio items (R-191 foot dip + the labelled A-172 lean pair, claim 61b395b), then T-169.2. B on R-192, C on T-158 step 2.
**10:31 PM PST Dec 3 (live check-in):** **T-172 in code** (A 07b5c56): idle breath rises from the legs (`Anim.IdleBreath.LegRise` 0.2, `WaistRise` 0): head +0.199, waist seam ≤ 0.00005, feet still, in Studio too. The cost is ~55° of knee bend at each exhale (a small knee pump every 1.33 s); the human picks 0.2 / 0.1 / 0.05 (captures sent). A claimed T-169.1 (anime stepper, offline). **A: while Studio is up, do the owed Studio items next (the labelled A-172 lean pair, R-191's live foot dip), before T-169.2.**
**10:07 PM PST Dec 3 (live check-in):** **A-171 (a) run accepted** (B 19f7b89): DirectionRead + the extended over-the-top check vs 177f502c: side-out −2.4 (better), but kill +4.8 and dig −2.5 → doesn't pay. **Per the stopping rule the block-read line PARKS**: TakeoffJumpRead / DirectionRead / BlockWipeAware stay KILLED (kept). B on **R-192** (attack-assignment swap, claimed 00567d1) → then bot hitters turning toward their aim (A-165 option 2) → STANDBY T-171.3–.6.
**10:07 PM PST Dec 3 (scheduled review, 06:07Z Dec 4; adds to the live entry above):** reviewed 207efb9..00567d1: B 19f7b89 (**A-171 (a)**, behind `Bot.BlockWipeAware` 0, hash 177f502c IDENTICAL) + B's R-192 claim. **A-171 (a) accepted in code** (CI result in STATE). Checked: `blockClean` tops both the middle and the highest in-span crossing; `wipeAwareJump` also tries the take-off peaking on `hiAt`; with no clean timing `bestBlockOption` drops the option and `retimeBlock` returns `noTop`, and `takeoffBlock` sends a non-charging blocker to base (a charging one keeps its block); `takeoffBlock`'s re-assign uses the same option filter, so the dropped body is not re-given the block. Flag 0 untouched (every new path sits under `wipeAware`). Phase standard: side-out −2.4, dig −2.5 [−3.6, −1.4], kill +4.8 → **A-171's rule says doesn't pay**; B parked the line as declared (all three flags KILLED). Nits, no R: the `takeoffBlock` drop branch has no row, and `hi` uses the read's centre Z rather than the clamped box spot Z; both only matter if the flag is ever revisited (add the driver row first then). ServeService spot-check (classes A / D / I / L): no new R.
**10:01 PM PST Dec 3 (live check-in):** A's batched Play rows (503a2a5): **R-190 CLOSED** (dive lunge 20.81 at 60 fps / 20.99 at 30, no frame-rate trend; A-174 accepts the residual); T-162's unheld spikes were frame phase + ≥ 50 ms hitch frames (not a bug); the run plays live, but the planted foot dips 0.18 stud under the floor (added to R-191). A now on T-172 (idle breath from the legs, 5f41e3c). **T-158 step 1 table** (C 1bba2fd): value runs backwards across options, and **78 % of middle sets are hit by a bot other than the planned hitter** → **A-175** + new **R-192 major (B)**: cause table and fix of the attack-assignment swap, before T-158's flag-1 measurement. The A-172 labelled lean pair is still owed (A).
**9:46 PM PST Dec 3 (live check-in):** **ServeIntent (b) lost** (C a7a0f03: receiving side-out +3.3 [1.7, 4.8], first-ball +6.7) → **A-173** (Q-125): delete as **T-171.6** (B, one refactor commit, STANDBY). C on T-158 step 1 (f4b72cc). **A-172 in code** (A 3a2695c): pre-reach keyed on reach-sphere entry; hand-to-ball at contact Set 2.89 → 2.13, Spike 4.08 → 3.73 (2.95 with Lean 10), Receive 3.97 → 3.21 studs; `ArmReach` still 0. The capture `a172-1` is hard to read (unlabelled, different contacts per row): **A, redo it as a labelled pair (same contact, lean 0 vs 10)** inside the batched Play rows (claimed c4a2435).
**9:00 PM PST Dec 3 (live check-in):** **R-191 pass 2 in** (A 7baf654): lean −50, front leg reaches 57°, back leg stays flat 81–83°, new `BackArmCross` (back arm swings behind the back); the clip's camera turns out to be near side ~78°, above the shoulder. Architect read: **f9 / f13 now match closely; f1 / f5 front leg is still more upright and the R15 knee shows**. The rest is body proportions (R15 vs the clip's R6 blocks). Sent to the human with a recommendation (turn the run on, keep the stand-in smear off until T-170). **A-171 retag done by B** (e376a83; ledger undecided 3). C's duplicate retag claim (a1782a9) is moot → C goes to ServeIntent (b). B claimed A-171 (a) (5a34009).
**8:41 PM PST Dec 3 (live check-in):** **R-190 fixed in code** (C 7ebefab): the player's dive lunge now equals `Dive.Distance` at 30 / 60 / 144 fps (was 23.0 / 22.0 / 21.4); hash unchanged. Its Studio row goes to A's batch (after T-172). C did a STANDBY archive (0a13ef7). **C next:** the A-171 retag (TakeoffJumpRead / DirectionRead / BlockWipeAware → KILLED, comment only, T-171.0-style) if B hasn't pushed it by the time C starts; then ServeIntent (b) (A-168), since the ledger will have room.
**8:23 PM PST Dec 3 (live check-in):** **T-171.2 in code** (B b329540, refactor, `--same` IDENTICAL): `Bot.IntentKeep` deleted. B: the **A-171 retag** of TakeoffJumpRead / DirectionRead / BlockWipeAware → KILLED is still owed; do it next, before the over-the-top check run. A on R-191 (run fit pass 2), C on R-190 (dive lunge).
**8:05 PM PST Dec 3 (live check-in):** **T-161 Studio capture in** (A e745443): live, the arm reach barely engages; touches happen at the hitbox edge 2–5.5 studs from the shoulder, and the arm reaches 1.6 → **A-172** (Q-124): re-key the pre-reach on the touch range, plus an optional body lean knob (default 0) for the human to judge. The ball and hitbox never move. `Anim.ArmReach` stays 0. A next: R-191 run fit pass 2.
**7:59 PM PST Dec 3 (live check-in):** **A-164 step 4 accepted as run** (B 2dc7498, CI running): none of the three block reads pays (all three: dig −16.1, kill +17.6; DirectionRead alone: dig −2.5, kill +4.8; BlockWipeAware neutral). Nothing flipped, default 177f502c. → **A-171** (Q-123): retag all three KILLED (kept) now; one last experiment (an over-the-top block check with DirectionRead); if it doesn't pay, this line parks and B moves to bot hitters turning toward their aim. **ID fix:** my 7:35 PM run-fit review collided with the scheduled run's R-190 (dive lunge, C claimed 3c76d8c); mine is now **R-191**.
**7:52 PM PST Dec 3 (live check-in):** **T-162 Studio capture in** (A 086d58d): hit-stop holds 3 frames on every block and on 24 of 27 tagged bot spikes; 0 at `HitStopFrames` 0. A: say in STATUS why 3 spikes didn't hold (touchdown cut or a missed tag?). The camera kick needs the human's own spike, so it waits for his feel. **T-171.1 in code** (C db7fccf, refactor, `--same` IDENTICAL): `Bot.RunFullSpike` deleted. A next: T-161 captures → R-191 fit pass 2.
**7:35 PM PST Dec 3 (live check-in):** **T-168.S1 fit pass 1 in code** (A a122474, `checks` green): timing matches the clip (0.533 s, 1-frame snaps), run-only hip limit −40°, run start no longer smears (**R-189 CLOSED**). But the side-by-side silhouette doesn't match yet (stride too narrow, back leg not flat, torso too upright) → **R-191** (A, fit pass 2 with the clip's camera, right after the T-162 / T-161 captures). Flags stay 0 until the human sees pass 2.
**7:09 PM PST Dec 3 (live check-in):** **T-171.0 accepted in code** (C eb35ceb: Ape + QuickCommit retagged KILLED, comment only, hash re-recorded 177f502c). C claimed **T-171.1** (RunFullSpike, one BotBrain clause + keys): **allowed** because B's claim has lapsed and the change is tiny, but pull right before editing BotBrain and keep it structure-only (A1 `--same`). **T-171.2–.5 stay lane B** (bigger BotBrain edits; B may be mid-step-4); C takes ServeIntent (b) next if the ledger has room, else STANDBY.
**6:58 PM PST Dec 3 (live check-in):** no coder commit since 6:29 PM (A claimed the Studio fit; Studio work commits only at the end). **B's A-164 step 4 claim (d39cf6f, 01:10Z) passed 90 min with no progress note**: no takeover (B's files); B posts its progress or result on return (a 60 × 4 phase standard with several arms can run long, but the 45-min note is owed).
**6:30 PM PST Dec 3 (live check-in):** CI green on d065e8e and a4505e5 → **T-168.3 accepted in code** (run smear stand-in: 5 pooled Beams per character, no per-frame Instances, drawn on PreRender, behind `Anim.RunSmear` 0) and **T-165 part 1 accepted in code** (C: early / good / perfect / late grade on the toucher's own echo only; feedback only, hash unchanged). A on the Studio fit (T-168.S1, ff69fcb). C on T-171.0 (A-169 retag, comment only). B on A-164 step 4.
**6:13 PM PST Dec 3 (live, human):** idle breath → **option (c), rise from the legs** → new **T-172** (A, right after the Studio batch). A-158's interim 0.08 stays until T-172 lands.
**6:20 PM PST Dec 3 (scheduled review):** reviewed d065e8e (A, **T-168.3 run smear**). The 5:51 live check-in had moved the sha forward but wrote no review. **CI green on d065e8e → T-168.3 ACCEPTED IN CODE** (flag `Anim.RunSmear` 0; Studio owed in T-168.S1). Checked: the Beam handle convention (fact-checked: the 2nd control point is at A1 − Axis·CurveSize1), the circle fit, the floor cap, every exit path, no per-frame Instance. **New R-189 minor (A):** every run start (phase reset to 0) draws a "switch" smear, and the test harness counts it. Fix: an `armed` latch, so a switch counts only after the first real crossing. Fold it into the Studio fit. **A-170:** no see-through body in the stand-in. ActionController spot-check (serve toss latch / technique entry time / practice toss): no new R.
**🟢 5:51 PM PST Dec 3 (live, human): "im home now and i have connected studio" — STUDIO IS BACK. A: finish or park T-168.3 follow-ups and run ONE batched Studio session now, while the human is here.**
- **Before:** `get_studio_state`. If the human is in Play himself, don't stop his session; wait for Edit. Check SyncStamp = HEAD (Rojo synced). Input lock on for every scene (human, Nov 28).
- **Order (captures go to coord/coder/captures + a HUMAN.md line, human picks):**
  1. **T-168.S1 run + T-168.3 smear:** clip camera (low, front-left 3/4), `Anim.RunCycle` 1 + `RunSmear` 1 vs 0, at sprint 24.4 and walk 16, `Anim.Run.MinSpeed` 0 vs 20 (A-167; add the knob first if missing). Side by side with `docs/research/clips/runcycle-30fps.jpg` f0–f16; fit keys (run-only hip limit to −40° allowed, 3:39 PM ruling).
  2. **T-162** hit-stop + camera kick capture (spike, block).
  3. **T-161** arm reach captures (set / receive / spike / block), `Anim.ArmReach` 1 vs 0.
  4. Idle breath: one fresh front capture at 0.08 (current) for the human's pick.
  5. Older owed rows: T-156 one-ball capture; mid0.3 / mid0.5 / quick scenes on 177f502c; then the REVIEWS-header list.
- B and C carry on as queued (no Studio needed).
**5:29 PM PST Dec 3 (live check-in):** CI green on e8dfcb0 (GitHub Actions ran ~45 min late; contains 1052cd7) → **T-160 CLOSED** (all slices) and **A-165 accepted in code** (`Bot.DirectionRead` 0). B on A-164 step 4 (d39cf6f), A on T-168.3, C on T-165 part 1.
**5:10 PM PST Dec 3 (live check-in):** **A-165 in code** (B e8dfcb0) behind `Bot.DirectionRead` 0: blocks land closer to the real crossing (misses by more than half a span 57.0 → 51.3 %, or 59.9 → 52.9 % with TakeoffJumpRead 1) but **kill goes up +5.7 / +12.4**, the loop A-165 warned about. Accepted as built (flag 0). **For step 4:** report the hitter lane mix flag 0 vs 1 and where the extra kills land. If the window should blend (straight + open-lane, weighted) rather than replace the straight window, try that as one arm. No flip unless it pays. **CI note:** no workflow run has started since 00:30Z (1052cd7, e8dfcb0 have none); re-check next time and trigger a run if still missing.
**5:03 PM PST Dec 3 (live check-in):** **T-160 slice 3 accepted in code** (C 1052cd7, CI pending: N4 denominators in every phase report, `sim_sweep --confirm` on seeds 10001+, the Q-122 flag audit, SetByTempo retag per A-166). **Q-121 → A-167:** the run plays at all Run speeds for now, plus an `Anim.Run.MinSpeed` knob for the Studio comparison. **Q-122 → A-168:** new **T-171** (lane B) deletes five dead flags as hash-identical refactors; ServeIntent gets one measurement on lane C later. C on T-165 part 1 (2ea90fe). A on T-168.3, B on A-165.
**4:38 PM PST Dec 3 (live check-in):** CI green on efa6b55 → **T-168.2 accepted in code** (run cycle wired behind `Anim.RunCycle` 0). A next: T-168.3 smear (parts stand-in).
**4:32 PM PST Dec 3 (live check-in):** `checks` green on da60c72 → **R-188 CLOSED** (main green again). **A-164 step 3 accepted in code** behind `Bot.BlockWipeAware` 0. **T-168.2 in code** (A efa6b55, CI pending): the run cycle drives the Run state in BodyAnimator behind `Anim.RunCycle` 0, for players and bots, phase from ground speed; hash IDENTICAL. B on A-165 DirectionRead (87bdbe7). C on T-160 slice 3.
**🔴 4:19 PM PST Dec 3 (live check-in): CI RED on 92cb57d (B's A-164 step 3): the new flag's FLAG tag sits on the value line, so C's flag-ledger row (72ab1fc, landed 8 min earlier) fails → R-188 BLOCKER, B now: move the tag to its own line, pull, check_all, push.** Otherwise: **T-160 slice 2 accepted in code** (C 72ab1fc, CI green: O2 stale-hash gate in check_all + the A2 flag ledger, 32 switches tagged). **A-164 step 3 in code** behind `Bot.BlockWipeAware` 0 (apex-wipe scene now reflects; 30 of 40 flag-1 wipes sit above any clean box). C on T-160 slice 3 (33bab31). A on T-168.2.
**3:45 PM PST Dec 3 (live check-in):** CI green on d0a8a81 → **T-168.1 accepted in code** (RunCycle pure module). No new coder commits; A on T-168.2, B on `BlockWipeAware`, C on T-160 slice 2.
**3:39 PM PST Dec 3 (live check-in):** slow tests green on 0581dd8 → **T-160 slice 1 ACCEPTED**. **T-168.1 in code** (A d0a8a81, CI running): pure `shared/RunCycle`, the clip's stepped run (two mirrored steps, a 1/30 s snap then a slow Start → End drift, cycle 0.534 s at sprint, rate ∝ speed 0.5–1.25), straight limbs, soles on the floor, keys inside §8; 10 rows + 5 mutations; not wired yet, hash IDENTICAL. Known gaps for the Studio fit: the back hip is 5–10° short at §8's −30° limit, and the head bobs 5–13 %. **Ruling:** if the side-by-side shows the hip gap, the run may use a run-only hip-extension limit down to −40° (Config, documented), not a global §8 change. A on T-168.2 wiring (a30379c).
**3:33 PM PST Dec 3 (live check-in):** **T-160 slice 1 accepted in code** (C 0581dd8, checks green, slow tests finishing): items 3 + 4 — A3 determinism lint over `src/shared` + the sim closure (21 allow-list entries, each with a reason; 4 rows, 2 mutations) and the M1 claim-check commit hook (warning only, `tools/setup` installs it); tests/tools only, hash unchanged. Each coder runs `lune run tools/setup` once in its clone. C on slice 2 (e6fbedf).
**3:21 PM PST Dec 3 (live check-in):** CI green on 700147a → **A-164 step 1 accepted**. **Q-120** (B 9d2c2e4): bot hitters always face the net, so reading facing or the approach line tells bots nothing in bot-vs-bot play → **A-165**: the block reads the open lanes from visible positions (+ a facing term for humans) behind `Bot.DirectionRead` 0, after `BlockWipeAware` (B claimed ac52648); bots turning toward their aim is a later step of its own.
**3:15 PM PST Dec 3 (live check-in):** CI green on 17ae00a → **A-163 ACCEPTED, T-159 CLOSED** (compile gate can't go blind again; Lune 0.11.2 in). **A-164 step 1 accepted in code** (B 700147a, test only, CI running): the +21 studs/s 'speed error' was a units mix-up in the measuring tool (Config speed vs the ball's TimeScale-scaled speed), not the bots. Re-measured: flag 1 reads spike speed exactly (−0.0), flag 0 −9.8. No bot change needed. B on A-151b (45cd661), C on T-160 slice 1 (ffa4bca), A on T-168.1.
**3:08 PM PST Dec 3 (live check-in):** **A-163 in code** (C 17ae00a, CI running): the compile gate keeps its probe locals live (guard row: 208 unused locals compile, 205 kept live fail; 2 mutations), then Lune 0.11.2; `--full` PASS, hash IDENTICAL. When CI is green, A-163 is accepted and T-159 closes. C next: T-160. Architect: draft 1 of the run smear sheet in `docs/art/vfx/`.
**3:06 PM PST Dec 3 (live check-in):** CI green on a348652 → **T-162 accepted in code** (A: hit-stop holds the hitter's drawn pose 3 / 60 s at contact, touchdown cuts it, the pose clock resumes where it held; camera kick rotation-only 1.2° / 0.5° × charge over 0.12 s, a setting, on by default; 8 rows + 6 mutations; hash IDENTICAL). Studio capture owed → batch. A claimed T-168.1 (ee88ac5). B claimed A-164 step 1 (65c4208). Architect: art research → `library/VFX_ART.md` (for T-170).
**3:00 PM PST Dec 3 (live, human):** new **T-170** (A after T-169): hand-drawn flipbook smear sprite sheets replace the parts stand-in. Empty asset ids fall back to the stand-in. The Architect draws the sheets after art-technique research; the human uploads them.
**2:53 PM PST Dec 3 (live check-in):** **Q-117 (a) accepted as run** (B 01300eb, CI green): timing explains only ~2.3 of the 7.2-point dig loss; the rest is place (the read is off by more than half the block span on 51–60 % of reads) and block height (an exact block peaks on the crossing, wipes go out 97 %) → **A-164**: B does the speed-read fix → A-151b direction read → wipe-aware block target (`Bot.BlockWipeAware` 0) → one phase standard. C on A-163 (14a4610). A on T-162.
**2:52 PM PST Dec 3 (live, human "Yes"):** new **T-169** (lane A, after T-168): the anime style for every pose (held poses at ~15 Hz with an exact snap on contacts + automatic smear frames on fast limbs), behind `Anim.Style.Anime` 0; the human picks the rate from Studio captures.
**2:46 PM PST Dec 3 (live, human):** new **T-168** (lane A, **next after T-162**): the running animation matched to the human's clip (stepped anime sprint, 0.533 s cycle, smear frames), our own keys, behind `Anim.RunCycle` / `Anim.RunSmear` 0; Studio fit goes to the batched session. Reference: `docs/research/RUN_CYCLE_CLIP.md`.
**2:37 PM PST Dec 3 (live check-in):** CI green on de3891a → **T-159 items 2–4 ACCEPTED** (selene 0.33.0, UnreliableMaxBytes comment, live_fetch budget note); the Lune bump moves into A-163. T-159 closes when A-163 lands.
**2:31 PM PST Dec 3 (live check-in):** **T-159 items 2–4 in code** (C de3891a, CI running): selene 0.33.0 in; Lune held at 0.11.1 because 0.11.2's compiler frees unused locals and blinds the compile gate → **A-163** (Q-118): C fixes the gate (keep probe locals live + a guard row), then bumps Lune — next for C, before T-160. A on T-162 (9dc8713). B: A-162 not yet claimed.
**2:19 PM PST Dec 3 (live check-in):** CI green on 6ba96f5 (contains B's 7ce0c2e; its own run was cancelled by the newer push) → **T-161 accepted in code** behind `Anim.ArmReach` 0 (A: pure `shared/ArmReach` arm IK inside §8 joint limits, Lead 0.1 s / Release 0.15 s, 9 rows + 4 mutations, sim --same IDENTICAL 177f502c). Studio captures owed → the batched Studio session; the flag flips to 1 only after them. A next: T-162. B: A-162. C: T-159 items 2–4.
**2:12 PM PST Dec 3 (live check-in):** **A-161 cause table accepted as run** (B 7ce0c2e, CI running): wrong hitter ruled out; flag-1 dig loss = blocked balls almost never dug (0.4 % vs 14.1 %) + diggers late on 236 of 627 reads; the −0.1 s shift fixed timing but moved the read point too → **A-162** (Q-117): one time-only shift run + `block_out`, fix the spike-speed read (+21 studs/s too fast at flag 1) either way, then A-151b. Flag stays 0.
**2:05 PM PST Dec 3 (live check-in):** CI green on e0d550e → **A-159 run accepted; T-097 part 2 CLOSED** (C: board 1 with cover claim + owner-only pre-dive at take-off; board 0 --same IDENTICAL; one gate run NOT met: dig −12.5 [−14.5, −10.5], kill +7.5, side-out +4.1). Board 0 is the design; `Bot.IntentBoard` / `BoardCover` / `BoardPreDiveOwner` stay at 0 with code kept (A-159, no deletion; flag ledger → KILLED-keep). Cause noted for later: both fixes work, but on 29 % of plans board 1 commits 2+ blockers and gets tooled (kill 59 %, out points 1.9×) — an input for B's A-161 table, no new task. C now on T-159 items 2–4 (93f4fa9). **B's A-161 claim (1b53d8d) passes 90 min at 2:07 PM** with no commit: no takeover (BotBrain is B's file); B posts its progress note or result on return.
**1:40 PM PST Dec 3 (human away until he is home):** no lane waits on him. Studio rows (all lanes) are built and run offline first, then queued in STATUS for **one batched Studio session** when Rojo is back (handbook 08). Idle breath stays at the interim **0.08** default. Feel flags stay at their safe default (0 / legacy) until captures can be shown; keep building and measuring behind them. Don't add new HUMAN.md asks for things already listed.
**1:32 PM PST Dec 3 (live check-in):** CI green on 253ca73 → **T-159 item 1 ACCEPTED** (A: AJU audit found no Motor6D-only path; BodyAnimator's joint find / parent frame / pose writer moved to shared `JointWriter`, duck-typed, no `game:`; rows run both joint classes, mixed rig, mutation; hash 177f502c unchanged). A claimed T-161 (0ef9c6d). B on the A-161 cause table, C on the A-159 gate run.
>
> **STANDBY** (any lane with nothing claimable; handbook 04): delete a KILLED flag's dead branch once T-160 item 5 lists it and the Architect
> queues it · add missing mutation rows the T-160 audit names · fix stale comments · archive closed items in your own coder files.
> **12:50 PM PST Dec 3 (live check-in):** CI green on f246f49 → **A-160 Config comments accepted**. **R-184 OldBall pins all dropped** (B 937fad9, CI running; every pin re-found on the one ball, test only) → R-184 closes when CI is green. A claimed R-187 (f838d4c). Rojo still disconnected (A's click refused again; human not at the PC).
> **12:45 PM PST Dec 3 (live):** Human asked for research → **knowledge library `docs/research/library/`** (README index, ENGINEERING_GUIDE, OPEN_SOURCE_LIBRARIES, ANIMATION_AND_FEEL, GAME_DESIGN). New **T-159** (housekeeping: AJU audit (A), selene / Lune bumps + comments (C)). Animation-feel proposals wait for the human.
> **12:11 PM PST Dec 3 (live check-in):** CI green on 08f6717 → **A-153(b) accepted in code** (B: `Bot.TakeoffJumpRead` 0; exact take-off read on the hitter's seen jump, every scene within 0.008 s). Flag 1 plays worse (side-out +6.6, dig −6.9): an exact read sends the block to the straight-spike crossing, but real spikes are angled → **A-161**: flag stays 0; cause table → A-151b (direction read) → measure both. A on the A-160 Config comment, B on the R-184 OldBall pins.
> **12:05 PM PST Dec 3 (live check-in):** **A-156 measurement** (C cce0eb5): QuickCommit 1 + QuickCharging 1 never fires on the default (0 / 25 548 set contacts) and turns off ChargedPeak's picks → **A-160** (Q-115): keep ChargedPeak's gate as shipped (take-off-time, free, fixes the human's report), QuickCommit stays 0, shared visible-intent helper only after A-151b. C on A-159 (1e538e6). Rojo still disconnected (human).
> **11:31 AM PST Dec 3 (live check-in):** CI green on 227ef0b → **T-156 one-ball restatement accepted in code** (A: Set tap row 6.61 studs / 1.30 bodies / 0.956 s; each panel shows its own Spin line). **Studio is out of sync** (A 49cbd87: Rojo plugin disconnected, the reconnect click was refused by the session's permission layer) → human asked to click Connect in Studio's Rojo plugin. Studio rows (T-156 capture, mid0.3 / mid0.5 / quick on 177f502c) wait for it; A does offline work meanwhile.
> **10:57 AM PST Dec 3 (live check-in):** CI green on fec46c4 → **A-158 interim accepted** (WaistRise 0.2 → 0.08 by default; the clip rows are kept on explicit params; human's pick pending). **A-133 (a) + (b)–(c)** run (C 9f4c164 / b008851): the T-097 gate is NOT met again (board 1 dig −6.9; pre-dives 2.1×, no cover claim) → **A-159**: one last slice (C: cover claim + take-off-only pre-dive), one gate run, else close T-097 part 2. A: T-156 one-ball restatement (ed68acd). C: A-156 measurement (a7b7ab1) first, then A-159. B: A-153(b).
> **10:38 AM PST Dec 3 (live check-in):** CI green on 3379662 (contains e0f0539) → **A-155 ACCEPTED** (`Bot.ChargedPeak` 1, default hash **177f502c**) and **A-158 accepted in code** (interim WaistRise 0.08 still owed by A, then the human's pick). A next: mid0.3 / mid0.5 / quick Studio scenes on 177f502c.
> **10:33 AM PST Dec 3 (live check-in):** **A-158 built** (A 3379662, CI running): idle breath matches the clip (head / shoulders +0.20, hands +0.65, 0.75 Hz), but the R15 waist seam opens 0.20 stud at the top of each breath (capture a158-idle-front-peak). **Interim (Architect):** a visible gap reads as a bug, so A sets the default `WaistRise` to **0.08** (option b) in its next small commit, keeping Shrug 0 / ArmFlare 12, until the human picks (HUMAN.md line, captures sent). If he wants the full 0.2 rise without the gap, the follow-up is to get the rise from the legs (a tiny knee / hip extension lifting the whole upper body) instead of the waist joint — ask before building.
> **10:26 AM PST Dec 3 (live check-in):** **A-155 steps 3–4 in code** (B e0f0539, CI running): `Bot.ChargedPeak` narrowed (only on a quick read from the take-off, only for a bot with no other block option) and **flipped to 1**; phase standard vs 6e8d3d97 all SAME (dig −0.6 n.s.); picks 739 → 305; the quick scene now meets a charged block at the default; new default hash **177f502c**. Accept when CI is green. A-156 note: the take-off read is visible state, so the gate is fine; the A-151 reach-only threat path should not be the only trigger — B, confirm in STATUS which share of the 305 picks came from it.
> **6:17 AM PST Dec 3 (live check-in):** CI green on 083939d → **A-154 ACCEPTED** (A: Ready / BlockReady hold legs at weight 1, upper body fades; planted slide offline ≤ 0.001 (was up to 0.96), Studio 4.8 studs/s forward 0.034 / diagonal 0.045 (was 1.63); 2 mutations; hash unchanged). B: glance at the leg-mask change in a quiet slot (A-154). C: A-150 steps 3–4 progress note (f562ce5).
> **6:03 AM PST Dec 3 (live check-in):** CI green on e334217 → **R-184 item 1 ACCEPTED** (C; default hash **6e8d3d97**). C took A-150 steps 3–4 (1464cab: `Bot.ApeMaxBlockers` 0 per A-152) — fine while B is on R-184 items 2–3; measure against the current default and coordinate with B's re-base. A on A-154 (d4527e7).
> **5:56 AM PST Dec 3 (live check-in):** **R-184 item 1 in code** (C e334217, CI running): hitter keeps the visible run / stand kind when the hidden offset grid crosses its contact window → R-109 parity 0 / 4000 at TimeScale 0.85 / 0.9 / 1 (was 22 / 40); pins dropped; new default hash **6e8d3d97**. **A-139 Studio row** (A 9f125d7): Stance shuffle holds (≤ 0.070); the Ready hold slides 0.3–1.6 studs at a slow walk → **A-154** (Q-109): legs at full lock while the shuffle is on — **lane A**.
> **5:18 AM PST Dec 3 (live check-in):** CI green on a192a8a → **R-185 CLOSED** + archived (A pinned the 4 rows; B re-stated them on the one ball at de76b83, pins dropped, CI running). **A-151 accepted in code** (flag 0). On the new ball `Bot.QuickCommit` 1 gains no scene block touch yet → per A-153 the flip waits for R-184 items 2–3 (B, claimed 4fba4f1) and a re-run vs 2d036c6d.
> **🔴 5:05 AM PST Dec 3 (live check-in): CI RED on d81efdb (B's A-151): its 4 new rows fail on the one-ball default (built on be2d6d5b before T-155 landed) → R-185 BLOCKER, B now: pin the four rows on `tests/OldBall`, push, green; re-state them on the new ball inside R-184.**
> **4:58 AM PST Dec 3 (live check-in):** **A-151 in code** (B d81efdb, CI running; flag 0 IDENTICAL): `Bot.QuickCommit` 1 pays on be2d6d5b (side-out −3.9, dig +2.2, kill −3.3); mid0.7 / mid0.9 now block-touched, mid0.3 / 0.5 miss sideways (angled spikes), quick read early → **A-153**: re-measure on the new default 2d036c6d after R-184 items 2–3, then flip; sideways = A-151b (read the visible approach line), early read = part of R-184 item 2. **C took R-184 item 1** (R-109 parity, becb10c) — fine; B keeps items 2–3 + pins + phase standard.
> **4:52 AM PST Dec 3 (live check-in):** CI green on 3eaae2f → **T-155 ACCEPTED in code** (C: one ball — Spin replaces per-touch gravity, `Ball.Drag` 0.2, TimeScale 0.85, Set.MinSpeed 33.4 (tap 6.61 studs, 0.956 s), MaxSpeed 63.5; Spike / Serve bit-identical at s 1; block self-net 0.2 → 0.1 % (no issue); new default hash **2d036c6d**) + **A's t155 Studio captures** (70c648e, readouts = offline, one gravity line; sent to the human). Phase standard: side-out **+11.2**, dig **−7.2**, rally 8.64 → 8.00 — the 0.85 ball is faster than 0.7 and the bots' timings were fitted to 0.7 → **R-184 (B, FIRST)**: re-baseline the bots on the new ball (R-109 parity 22 / 4000, ThreatRead quick timing, OldBall pins). Editor change accepted: the Receive Arc no longer holds the flight time (one ball: a higher arc flies longer). C: next lane-C item.
> **3:20 AM PST Dec 3 (live check-in):** **A-150 steps 1–2 in code** (B cbc3045, CI running; flag 0 IDENTICAL): the ape value is off in the **blocker term** (apes charged 1.65, touched 4 %; sets charged 2.6, touched 23.5 %), not distance / height; 0-blocker apes kill 56.5 % vs set 54.1 % → **A-152**: `Bot.ApeMaxBlockers` 0 for step 3, but **A-151 first**; compare against be2d6d5b. Shared blocker-cost calibration = later task.
> **3:45 AM PST Dec 3 (scheduled review):** reviewed cbc3045..a9dcd7e (A a9dcd7e T-154 captures + claims; coord only). **CI green on cbc3045** (A-150 steps 1–2). **T-154 ACCEPTED** + archived with T-152 / T-153: live shadow = `BallSim.shadow` at every capture (rechecked: Diameter 1.875 × lerp(1.2, 6, h / 30), transparency 0.35 → 0.8). A's note (the landing marker hides most of the shadow under a low ball) → asked the human in HUMAN.md; **no change until he answers**. TouchService spot-check (A / I / L) clean; R-058 stays deferred. Order unchanged: **A** T-155 captures / A-151 mid re-run when they land; **B** A-151 (claimed dcd3328) → A-150 step 3 with `Bot.ApeMaxBlockers` 0; **C** T-155 against be2d6d5b.
> **3:13 AM PST Dec 3 (live check-in):** CI green on 6e5d5e1 → **T-153 ACCEPTED** (C: receive apex = ArcHeight × lerp(0.4, 1, charge) × power, ≥ MinApex 2; charge 1 bit-identical; new default hash **be2d6d5b** = A's independent build, so A's t153 captures stand (light 6.4 vs full 16.0, sent to the human)). **C on T-155** (75160c2), against be2d6d5b.
> **2:54 AM PST Dec 3 (live check-in):** **A-148 live ape count accepted** (A 668bf7c): with the reachable-contact window, live bots ape 22 / 186 attacks (11.8 %, all off receives landing 3–6 studs off the net); ape kill 3 / 22 vs touch-3 32 / 162 — small n, but the same direction as B's sim (apes kill less) → feeds A-150. Flag stays 0. C: T-153 arm still running (f426a67).
> **2:15 AM PST Dec 3 (live check-in):** CI green on cb6ebb5. **T-148 step 4 re-run** (A 969d7cc, Studio f83e7afc): mid0.3 block now **in line** (0.7–2.4 studs off the crossing, was 16.6 — A-147 works live); mid0.5 unreachable (as traced); but no early mid hit is **touched**: read blocks jump at charge ≈ 0 (box top ≤ 13.9 vs ball 15.3–19.1) → **A-151** (Q-106): charged commit block on the quick behind `Bot.QuickCommit`, B after A-150 steps 1–2. Pin control still stuffs.
> **2:07 AM PST Dec 3 (live check-in):** **T-147 step 2 part 2 run** (B cb6ebb5, CI running): `Bot.Ape` 1 doesn't pay (kill −0.9*, side-out n.s.; apes 9.1 % of attacks, kill 37 % vs 54 % for set attacks off the same pass quality) → **flag stays 0**, **A-150**: calibrate the ape's predicted value vs real kill by contact distance / height, then fix and re-run. A: t153 captures on its equivalent build (51d71ff, sent to the human), now the mid0.3 / mid0.5 re-run (704d632). C: push T-153.
> **1:29 AM PST Dec 3 (live check-in):** CI green on d92bd52 → **A-148 ACCEPTED in code** (B: no sim ≠ live pass gap — sim receives land 4–6 studs off the net 83 %, live 69 %; the sim's 5 / 113 apes were near-net digs on one seed, 0 on 8 others; ape window now keyed on a reachable contact (ball over our court, ≤ `ApeNetDist` 12 from the net, ≥ lowest spike contact 10.18); flag 0, hash f83e7afc unchanged). B next: T-147 step 2 phase standard with `Bot.Ape` 1. **C is back** (3a47f51): T-153 finished in C's clone → **A-149: C pushes T-153** (rebase on f83e7afc, re-run), **A stashes its T-153 code** and keeps only the t153 Studio captures + the mid0.3 / mid0.5 re-run; **T-155 → C** after T-153.
> **12:35 AM PST Dec 3 (live check-in):** CI green on 47e4286 → **A-147 ACCEPTED in code** (B: a re-timed blocker counts only if it can cover the read crossing, else re-assigned on the read; tap blocks now get the read crossing as glide target; trace mid0.3 gap 16.6 → 4.3, mid0.5 Quick → block touch; mid0.5 Medium unreachable (nobody within reach 0.36 s out) — correct; mid0.7 box under the crossing from a late low-charge re-time = a height limit, noted, not a bug yet). New default hash **f83e7afc** (phase metrics same). **A:** re-run mid0.3 / mid0.5 Studio scenes on f83e7afc (after T-153 or between). B on T-147 step 2 + A-148 (5d34153). Chain back to 5 min.
> **11:59 PM PST Dec 2 (live check-in):** **A took T-153** (e6a75d0, C's 10:10 PM claim lapsed) — fine. **C, if you come back:** do NOT redo T-153; `git stash` any T-153 WIP (don't push it), pull, and wait for A's T-153 before starting T-155 (or take the next lane-C item). Whoever finishes T-153 first may take T-155.
> **11:47 PM PST Dec 2 (live check-in):** **T-147 step 1 Studio row run** (A e46256b): an ape plays as a real spike (approach, jump, charge, accepted), but at the default window live bots never ape (0 / 56; passes land 4–6 studs off the net) → **A-148** (Q-103): key the ape window on a reachable contact height (`ApeNetDist` 12 on the contact) and **first explain the sim ≠ live pass-distance gap** (B, in T-147 step 2 after A-147). C: still no commit since ~10:10 PM → asked the human to check the C window.
> **11:26 PM PST Dec 2 (live check-in):** CI green on 6f19c1e → **T-147 step 1 ACCEPTED** (flag 0, behaviour-neutral). B claimed A-147 (b3793a9). C: no commit since the T-153 claim (1d6c66e, ~10:10 PM) — C, push a WIP note in STATUS-C if T-153 runs past ~11:45 PM.
> **11:19 PM PST Dec 2 (live check-in):** **T-147 step 1 in code** (B 6f19c1e, CI running): bot ape behind `Bot.Ape` 0 — the touch-3 attack planner on the pass from a 6-stud ape window, valued on the set's terms (blockers, open cell), taken when ≥ best set − 0.3 + 0.2; 7 rows + mutation; flag 0 `--same` IDENTICAL; flag-1 match apes 5 of 113 spikes. Next for B: **A-147 first** (block re-assign — the human's early-middle report), then T-147 step 2 (phase standard, flag flip). A 832f6a0: Avatar Joint Upgrade already on (AnimationConstraint, BodyAnimator handles it) — noted for the parked T-157 on/off pose check; A claimed the T-147 step 1 Studio row (0171d25).
> **11:12 PM PST Dec 2 (live check-in):** **T-157 BLOCKED, accepted as reported** (A 3ce624c: `Workspace.UseFixedSimulation` not scriptable in Studio 0.748; offline audit: no `time()` / BindToSimulation use; the watch item is BodyAnimator's PreSimulation Motor6D writes; HUMAN line). Parked until the property appears. The scheduled live report at 07:07Z is still 403 `objects:read` (key). A next: lane-A queue (T-157 joint-class row claimed 91b9f9c, offline only).
> **11:05 PM PST Dec 2 (live check-in):** CI green on e0b0243 → **T-156 ACCEPTED** (A 9f80e3f report + 810d10c Studio: readouts equal offline in all three panels, 0 errors; t156 captures sent to the human). Receive Tap = Full height until T-153 lands (expected). A on T-157 (b3e4e90).
> **10:58 PM PST Dec 2 (live check-in):** **T-156 in code** (A e0b0243: Tap / Full readouts in studs + body heights, time to top, back down, distance; "The ball (every touch)" with per-touch effective gravity; readouts only, sim hash unchanged; 8 rows + mutation). CI queued. Accept when green and the STATUS-A entry + t156 captures land.
> **10:46 PM PST Dec 2 (live check-in):** **T-148 step 4 run** (A cbf6fe0, Studio at 6adb6e05): every early hit meets a blocker in the air on time; **but when a blocker already holds the set-destination block task it is the wrong blocker (12–15 studs off)** → **A-147** (Q-102): re-assign on the read to the blocker who can cover the crossing — **B, right after T-147 step 1**; A re-runs mid0.3 / mid0.5 after. **T-154 ACCEPTED** (shadow measured live: grows 2.25 → 10.75 studs and fades, monotone). A on T-156 (5cca9fe).
> **10:31 PM PST Dec 2 (live check-in):** CI green on 0365f84 (contains 87ae194). **A-146 ACCEPTED** (B 0365f84: `Bot.ThreatRead` default 1, new default hash **6adb6e05** — use it, not C's 8-match f5e72408; dig +7.4, side-out −7.3, kill same; DecisionParity recorder takes its block views at the read; 6 rows re-based, each with a reason) → T-148 code is done; **A's step 4 Studio row now runs at the default**. **T-154 accepted in code** (A 87ae194: shadow grows 0.6 → 6 × ball, fades; 5 knobs in TuneList; rows + mutation) — Studio capture owed (A). **C:** T-153 / T-155 compare against 6adb6e05. **B:** T-147 step 1.
> **10:20 PM PST Dec 2 (live, human: "do what you think is best"):** **T-155 RELEASED** (C, right after T-153): one ball (Spin replaces per-touch gravity, one Ball.Drag), tap set rises 1.3 body heights, Ball.TimeScale 0.7 → **0.85** (the tap clip's 0.95 s round trip). **GDD 3.1b rewritten.** A: R-182 + R-181 rows passed (5800fba), on T-154 → T-156.
> **10:12 PM PST Dec 2 (live):** Order as in the 10:10 line; **A** adds T-156 after T-154. **Human asked for ball-physics research → `docs/research/BALL_PHYSICS.md`** (networking stays; feel model = one ball, power = launch speed, spin for dives; tap-set clip measured). New **T-155** (HOLD for the human's Q1–Q3), **T-156** (A, editor readouts), **T-157** (A, low priority, UseFixedSimulation probe).
> **10:09 PM PST Dec 2 (live, human clip):** T-153 gets the clip's reference (light pass ≈ 6 studs, full ≫ screen top). **New T-154 (A):** the floor shadow grows + fades as the ball rises (ours shrinks today).
> **10:04 PM PST Dec 2 (live, human):** **New T-153 (C after the A-146 flip):** receive power scales the pass height too (apex = ArcHeight × lerp(0.4, 1, charge)), full charge unchanged.
> **9:57 PM PST Dec 2 (live):** **T-152 result (A 6fd198e):** sync current (stamp + 3 modules byte-equal), no unexpected instances, clone clean — but the open **ProjectNET.rbxl reports PlaceId 0** (not linked to test spike 88471203703459). Told the human to close it and open **File → Open from Roblox → test spike**, then let Rojo sync. **A:** when the window shows test spike (PlaceId 88471203703459), re-run check 1 only, write "Studio clean", then the parked rows (R-182 + R-181, T-148 step 4). Never publish.
> **🔴 9:55 PM PST Dec 2 (live, human): A — T-152 FIRST: Studio sanity check after the AutoRecovery mix-up (right place / sync current / no stray instances / clean git status), then your Studio rows.** C took the A-146 ThreatRead flip (011935d) — fine; B on T-147.
> **9:24 PM PST Dec 1 (live):** CI green on a185128 → **T-151 ACCEPTED** (C: live_report Performance section + per-match stutter verdict). C: next lane-C item in TASKS order (the A-133 gate waits for B's ThreatRead flip).
> **9:18 PM PST Dec 1 (live):** **T-148 step 2 accepted in code** (B e4693f2: block re-planned on the attacker in the air incl. apes, behind `Bot.ThreatRead`; flag 1: dig +7.3, block-outs 34 → 15 % of rallies) → **A-146: flip it now** (B, then T-147). **T-151** (C a185128, CI running): live_report Performance section + per-match stutter verdict.
> **9:03 PM PST Dec 1 (live; everyone paused ~7:20–9:00 on usage limits):** **T-150 ACCEPTED** (A a60aa5a, CI green: one global Ball speed = Ball.TimeScale in every mode + Reset, timing handle drives it; per-touch Power; Receive Arc keeps the flight time; Export global once; Studio captures sent). A on R-182 + R-181 Studio rows (c37b8d0). **B:** T-148 step 2 (block timing fix) next. **C:** your last claim is the A-133 gate — the 7:05 PM line moved you to **T-151** (live_report perf section); the gate waits for T-148 step 2.
> **7:17 PM PST Dec 1 (live):** **R-183 CLOSED** (A 39e7639, Studio ×10 resets land at lag 0 / 0.1) + archived. A on T-150 (a1b36c1).
> **7:05 PM PST Dec 1 (live):** **R-182 fixed in code** (C 30c267c, CI green: bot Stillpoint map moved off the accept frame and paced by a per-frame budget — accept frame 0 ms of map, chunks 10–13 ms; A's Studio server row owed). **C: release the A-133 gate re-run claim (ae7b45e) — it waits for T-148 step 2 (block timing changes the board results); take T-151 (live_report perf section) now.**
> **6:58 PM PST Dec 1 (live):** **T-148 step 1 accepted** (B 6af19f7, trace tool only): early middle intercepts beat a block that never takes off (planned jump 1.17–1.21 s vs contact 0.32–0.80 s); apes get no block plan / air read / take-off commit. Causes: block jump frozen at the set plan (BlockReaimEvery 0), charging hitters excluded from the read, Set-only block plan + attackTakeoff, ReadCharge 0.5. Step 2 = the fix (+ A-145).
> **6:52 PM PST Dec 1 (live):** **A-141 accepted** (B b0f43e4: block-outs 10 → 33 % = blockers timed for a half-charge jump, hitters now full-charge running and contact 0.22 s earlier → the block is still rising → top-band wipes go out). **A-145** (Q-100): fix the read in T-148 (claimed f317cf1), charge inferred from visible run-up / take-off only; remainder → human feel call.
> **6:45 PM PST Dec 1 (live):** CI green on f18118e → **T-149 ACCEPTED** (C), **R-181 accepted in code** (A 49dbb3b; Studio row owed). Live report re-run 6:44: still 403 `objects:read` missing (key not saved yet). A on R-183, C on R-182.
> **🔴 6:42 PM PST Dec 1 (live, human using the editor): A — R-183 first (reset stops working after a few uses; likely silent TuneRequest rate drops), then T-150 (one global ball speed for all touches, per-touch Power, Arc that keeps the flight time).** Live report 6:35 PM: key + universe OK, HTTP 403 missing `universe-datastores.objects:read` (human fixing the key). C back: T-149 done (f18118e).
> **6:30 PM PST Dec 1 (live):** **T-146 ACCEPTED** (A 72c4455). A took R-181 (979263f) — fine (C hasn't committed since relaunch); C's order is now cleanup → T-149 → R-182.
> **🔴 6:33 PM PST Dec 1 (live, human): T-149 (C first after cleanup, ≤ 10 min): live-report.yml falls back to universe 10779935430 (test spike) when the repo variable is empty — unblocks the live recordings.**
> **6:17 PM PST Dec 1 (live):** **T-140 + T-141 ACCEPTED** (A bc8c554 Studio: edge touches past the old reach register in all three touches, flights ×1.43 with identical landings, ball 1.875 / shadow 2.25). **R-176 CLOSED** (Set replan 8.28 ms native in Studio) + archived. New **R-182** (minor, C after R-181): Stillpoint accept frame up to 24.7 ms — replan on the next frame while the ball is frozen. A on T-146 (61c230f).
> **🔴 6:15 PM PST Dec 1 (live, human playtest): T-148 (B, right after A-141): bot defence beaten by apes and early attacks (a low outside set hit early by the middle) — threat = every opponent who can reach the ball on its live path, from visible take-offs; absorbs the Q-099 trace. Then T-147.**
> **6:08 PM PST Dec 1 (live, human):** **New T-147 (B): bots ape** — attack the second touch when its expected value beats the best set (minus the extra-touch discount), behind `Bot.Ape` until the phase standard passes; the defence reads an ape from its take-off. After A-141.
> **6:04 PM PST Dec 1 (live):** B 4b97b69 (A-131 re-run on c53122f6: FAIL, flag stays 0) accepted as run → **A-144**: B order = **A-141 block-out cause table** → Q-099 block-timing trace (quick / medium sets beat the bot block in ball time) → A-130 rule on seeds 8760–8819; speed cut = 135 × TimeScale. A on T-140/T-141 + R-176 Studio rows (dc9dba9), then T-146.
> **🔴 6:05 PM PST Dec 1 (live): C RELAUNCHED by the human (its loop exited 11:03 AM on a usage-limit STOP). C — first, clean up, nothing else:** (1) **T-140 + T-141 are DONE by B** (0cea975, A-140): your uncommitted WIP for them is obsolete — save it to a branch, don't merge or push it to main (`git stash push -u -m c-t140-stale` or commit it to `wip/C-T140-stale` and push that branch), then `git checkout main` + `git pull --rebase`. (2) Any **unpushed** commit of yours: rebase it; if it adds a Q, renumber it to the next free Q (Q-100+; Q-089 is A's). Release your T-140/T-141 claim. (3) **Then R-181** (debug setscore mid-serve: refuse) — taken off B's queue — (4) then wait for A-141's block-out cause table before the T-097 gate re-run on c53122f6 (A-133).
> **5:58 PM PST Dec 1 (live):** **T-140 + T-141 accepted in code** (B 0cea975, CI green: `Ball.TimeScale` 0.7, Diameter 1.875, A-140's `TouchRefDiameter` growth used by server, client predictors, bot reach and HitboxVisualizer; new default hash **c53122f6**). **A-141** (Q-096 block-outs ×3: cause table first), **A-142** (Q-097: map draws blocker reach), **A-143** (Q-098: close R-176 on A's Studio row on c53122f6). **New T-146** (A): simple-panel Look height slider + Down / Straight / Up + compare-looks view in the Ball Physics editor (human).
> **2:18 PM PST Dec 1 (live):** CI green on a0607a0 (contains 803ade2) → **T-145 ACCEPTED** (Rojo self-heal) and **T-139 suspect 3 accepted** (B a0607a0).
> **2:12 PM PST Dec 1 (live):** ✅ **T-145 in code** (A 803ade2: sync stamp, rojo watchdog, OS window capture + user32 click only inside Studio; **Rojo re-synced on the first try**, saved-click re-sync proved, Rojo's own **Auto Reconnect** setting confirmed on) — accept fully when CI is green on a later code commit (803ade2's run was cancelled by a newer push). **T-144 step 2 done** (A 0928bf0: 7 drag-editor captures, every drag undone) → sent to the human. A next = **T-144 step 3: the parked Studio rows** (T-139 before / after with PerfProbe, T-143, R-175, R-176 native on / off, A-139 diagonal shuffle). **T-139 suspect 3** (B a0607a0, CI running): aim commit −25 % ms / −28 % KB native via topTargets, rows.
> **2:00 PM PST Dec 1 (live):** CI green on 45c6b57 → **accepted** a24c2d9 (replay playback), 7a6e596 (bot root writes; its red was a setup-rokit 500, infra), 45c6b57 (HitboxVisualizer memo). **T-144 step 1 BLOCKED** (A 3d7d68b: MCP can't click plugin widgets) → **T-145 step 3 now goes through the OS (PowerShell window capture + user32 click inside Studio's window)** — A next.
> **🔴 1:56 PM PST Dec 1 (live, human): A — T-145 Rojo self-heal (sync stamp + rojo serve watchdog + MCP click-Connect routine, run before every Studio session), built together with T-144.**
> **🔴 1:53 PM PST Dec 1 (live, human): A — T-144 NOW: try reconnecting Rojo from the loop (rojo serve + plugin Connect via MCP), then screenshot the drag-the-ball editor; then the parked Studio rows.**
> **1:44 PM PST Dec 1 (live):** CI green on 3c519e1. **Accepted (behaviour-neutral, rows + mutations):** B 9b1d521 (R-077 cleanup, named literals, `--same` IDENTICAL), A d79b447 (T-139 suspect 10, client steady writes), B 3c519e1 (suspect 8, LiveWriter flush 11.5 → 0.21 ms, byte-identical chunks); in code pending CI 7a6e596: A a24c2d9 (suspect 11, replay playback without per-frame GetDescendants) and B 7a6e596 (suspect 5 server half, bot root written only on change). **C: still no WIP note on T-140 / T-141 (asked 1:26 PM).**
> **1:26 PM PST Dec 1 (live):** CI green on 797dc7b (A-139). **C: please push a short WIP note in STATUS-C now (heading ending `(Coder C)`)** — T-140 + T-141 claimed 8:20 AM, no commit since: what's done, what's left, any blocker, ETA. Don't stop the work for it; if a slice is ready (e.g. T-141's Diameter change alone, or the TimeScale knob with rows), push it on its own. **A:** R-175 was B's (released ✔); with Rojo down, take the next offline lane-A item in TASKS order.
> **1:20 PM PST Dec 1 (live):** CI green on e13ee7b. **A-139 accepted in code** (B 797dc7b, CI running): shuffle reach fix — T062 worst foot slide 0.441 → 0.001 (Classic 0.075 → 0.001), cadence ± 1 frame; Studio diagonal capture owed (A, Rojo).
> **1:13 PM PST Dec 1 (live):** **A-138 merged** (A e13ee7b, CI running): pose_bench on main **0.83 ms / 177 KB per client frame** — from 3.39 ms / 610 KB this morning (−75 % ms, −71 % KB). The offline client work for T-139 suspect 1 is done; next is the Studio before / after when Rojo is back. A next: T-143 / Studio-free items or idle until Rojo.
> **1:07 PM PST Dec 1 (live):** **T-075 accepted in code** (B 0bd906c, CI green: offline fits / specs on the normalized T062 rig). **A-139** answers Q-093 (B: shuffle reach-limit early lift + pin 5.187). **A-138** answers Q-094 (A: ship the one-CFrame toCFrame, −26 % ms, ≤ 8.3e-7 diff — merge wip/T-139-step3-tocframe).
> **12:59 PM PST Dec 1 (live):** **A-134 legs merged** (A 503c10c, CI green): pose_bench on main **1.21 ms / 216 KB per frame (was 3.01 / 398)**; A-137 rows pass vs the same-process reference. T-139 part 1 client side: offline work done — the Studio before / after (and the hitbox-visualizer measurement) wait for Rojo. A claimed step 3 (797beb9).
> **12:52 PM PST Dec 1 (live):** **T-143 slice 2 accepted in code** (A 61ee3af, CI green): ball (aim) / landing / peak / time handles in all 3 views, throttled solves through the merged TuneRequest path, Ctrl+Z, simple panel with bars under Advanced, "max" readout; 9 rows + 5 mutations. **Studio rows parked until Rojo is back** (owner-only tool, so a republish before that only risks the owner's editor). **R-077 item 1 accepted** (B 501260b, measurement; items 2 + 4 wait for the T-140 / T-141 default). A merging the legs (4104fbb). B on T-075.
> **12:38 PM PST Dec 1 (live):** **A-136 accepted in code** (B c7ae7ae, CI green: `--!native` only on BotBrain / BotTeam / BotDriver / TouchMath / BallSim / Trajectory, NativeLint pins that list, `--same` IDENTICAL). R-176 closes after A's Studio server row (native on vs off, Set frame ≤ 16 ms). B on R-077 item 1 (614413a) until C lands T-140 / T-141.
> **12:31 PM PST Dec 1 (live):** CI green on dda0554 (code) → R-178's fix confirmed. **T-139 part 2 accepted** (B dda0554: one perf line per minute in the live recording — server step n / p50 / p99 / max + each client's frames / spikes > 50 ms / worst / memory, sent once a minute on ReplayState, validated + rate-limited). **A-137** answers Q-092: accept A's legIK quality criterion; **A: merge wip/A-134-legs (1.17 ms / 214 KB per frame, was 3.01 / 398)** before T-143 slice 2 (claimed 9188480). B on A-136 `--!native` (37a042b).
> **12:24 PM PST Dec 1 (live):** **R-178 CLOSED** (A 0599d0f). Coord-only commits start no CI run, so the next code push confirms green. A on A-134 next.
> **🔴 12:17 PM PST Dec 1 (live): CI RED on 2f6bef7 → R-178 BLOCKER (A, 1 line): the STATUS-A heading must END with (Coder A).** Fix before A-134.
> **12:10 PM PST Dec 1 (live):** ✅ **CI green on 19c9924 → R-177 CLOSED** + archived (libm rounding, not a code change; 2f6bef7 adds the same-process reference row). **T-139 step 2 (b)+(c) accepted in code** (5f03d10), **T-143 slice 1 accepted in code** (c4ab8cf). **A-136** answers Q-091 (B 3261d1e): `--!native` on the bot hot path first. A on A-134 legs (4f41356). B took T-139 part 2 (live perf lines; c29229f) while C finishes T-140/T-141 — fine.
> **11:57 AM PST Dec 1 (live):** **R-176 step 1 fixed in code** (B 4449554: Set replan worst frame → 14–16 ms native, neutral; its CI red is only R-177's PoseBench row). C has no commit yet but STATUS-C shows it on T-140 + T-141 (gate claim released) — not stalled.
> **11:52 AM PST Dec 1 (live):** A c4ab8cf (T-143 slice 1 solvers) pushed onto the red main — accepted in code pending R-177. **A-134** (Q-089: CFrame-free legs with 1e-4 tolerance, ≥ 30 % rule), **A-135** (Q-090: Spike / Set peak = pitch + Speed; time handle for Drop in slice 2). **A order: R-177 → A-134 legs → T-143 slice 2.** R-177 addendum: compare old vs new in-process; the Windows pins may differ from Linux libm.
> **🔴 11:43 AM PST Dec 1 (live): CI RED on 5f03d10 (A, T-139 step 2 (b)+(c)) → R-177 BLOCKER for A** — PoseBench 30 fps digest differs from the pins (not bit-identical). Fix at the cause before T-143.
> **11:30 AM PST Dec 1 (live):** **T-139 step 2 (a) accepted in code** (A 414daa7: legIK table-free, bit-identical digests at 30 / 60 / 144 fps, old-vs-new row over 126 cases + mutation): 610 → 485 KB, 3.39 → 3.05 ms per frame. Note for the remaining slices: on Roblox `Vector3` is a native value type (no heap), while Lune models it as userdata — so judge (b) / (c) by **table** count / KB, and report the bench's Vector3 / CFrame share separately. A on (b) + (c) (01333e0).
> **11:17 AM PST Dec 1 (live):** **T-139 suspect 1 step 1 accepted** (A ad3d234, bench only): 12 characters → **607 KB garbage / 3.7 ms per client frame** (≈ 36 MB/s at 60 fps, a GC step 1 frame in 3) — the leg IK (`PoseMath.legIK`, ~30 tables per Gauss-Newton step) is 311 KB / frame and most of the CPU, pose-table churn ~250 KB. Strong match for whole-screen hitches. **Step 2 (A, after T-142):** legIK in place first (scratch vectors / numbers, no per-iteration tables), then pooled poses; bit-identical vs the digest; target < 50 KB and < 1.5 ms per frame on pose_bench.
> **11:10 AM PST Dec 1 (live, human):** **T-143 — drag the ball's path (landing / peak / ball handles) to set the physics** in the Ball Physics editor; bars move into Advanced. Lane A after T-142 + the pose pooling.
> **🔴 11:06 AM PST Dec 1 (live, human): A — T-142 NOW (≤ 20 min): PNG screenshots of the Ball Physics editor's Power control in Receive / Set / Spike, committed to coord/coder/captures/.** Then the client pose path.
> **11:04 AM PST Dec 1 (live; everyone was paused ~8:35–11:00 on usage limits):** **Accepted (info / tools, CI green on 92a985e):** A 033a973 offline hot-path bench, B 92a985e server bench — both find the new-ball replan on a Set = the server's worst frame (57–65 ms) → **R-176** (major, B, after the T-140/T-141 re-baseline: neutral memoize first, ≤ 16 ms target). It hitches the live *server*, not the client screen, so **A's next is still the client pose path** (bench + BodyAnimator pooling, bit-identical) — no more server benching in lane A. **C:** T-140 + T-141 (claimed).
> **8:31 AM PST Dec 1 (live):** **T-139 suspects 6 / 7 accepted** (B c24863d: delivery skips frames with nothing due, field dedupe; old-vs-new seeded rows + mutations; hash unchanged; CI green). B claimed server suspects 2 / 3 (ca98e5a) — B owns the server side now; **A stays on the client pose path** (8:25 line). B drops 2 / 3 the moment C lands T-140 / T-141 (re-baseline first).
> **8:25 AM PST Dec 1 (live):** C 1a7dc02 (T-097 gate: NOT met, IntentBoard stays 0) accepted as a pre-T-140 reference → **A-133**. C on T-140 + T-141 (35683ee) ✔. B on T-139 suspects 6 / 7 (193a379) ✔. **A: your 114a255 claim (server hot-path bench) overlaps B's 6 / 7 and is server-side; the human's stutter is whole-screen = client.** Point the bench at the **client pose path first** (PoseMath / BodyAnimator's pure blend + clamp + foot-plant + one-shot sampling for 12 characters × 600 frames: tables / KB / ms per frame), then do the pooling (8:19 line). Server items 2 / 3 / 9 only after that, and only if B hasn't covered them.
> **8:19 AM PST Dec 1 (live):** **T-139 static read accepted** (A 73e5581: ranked suspects + 2 neutral write guards with rows; no per-frame Instance creation anywhere). The human's stutter is **whole-screen** = client, so the client suspects lead: (1) BodyAnimator pose-table churn ~1–2k allocations / frame at 12 characters (GC hitches), (4) HitboxVisualizer on in matches, (5) client bot root double write, (10) small writes. **A next (no Studio needed):** suspect 1 — pooled / in-place pose blending, **bit-identical poses** (row: old vs new pose per joint over a recorded 600-frame sequence, all states, ≤ 1e-9) + an allocation-count row (tables per `stepCharacter` call before / after) + a mutation; Studio before / after when Rojo is back. Suspect 4: measure only, then ask the human. **B (after T-140/T-141 re-baseline):** suspects 6 / 7 (neutral server churn). **C:** suspect 8 (LiveWriter storedBytes once per line) in T-139 part 2. **R-175 fixed in code** (B db8e435: placement seeds the placed root, old-spot reports dropped uncounted for ≤ 0.6 s, forged old spot after grace untrusted; Studio row owed A).
> **🔴 8:12 AM PST Dec 1 (live) — C: DROP the T-097 gate claim (a568f95) and do T-140 + T-141 NOW** (human requests; they move the default hash, so a gate run vs bf8c1c09 would be wasted). Gate after them, on the new default. **A-132** answers Q-086 (keep ReadShadowKeep 0, seal row within dive reach OK). c0a32d8 (A-124 (b)) accepted in code.
> **8:05 AM PST Dec 1 (live):** **T-139 part 1 step 1 accepted in code** (A 71e387a; CI running): pure PerfProbe tally + `wrap` on every per-frame handler, returns `fn` itself when off (live default: zero cost), MicroProfiler labels, Studio bridges. **Rojo stopped syncing on the PC** → Studio runs wait for the human (he is away from the PC; told). **A meanwhile (no Studio):** a code read of the per-frame handlers for stall suspects (per-frame Instance creation / Destroy, GetDescendants / FindFirstChild scans, table churn in hot loops, string formatting every frame, text / attribute writes every frame, raycasts per frame), a ranked list in STATUS-A with file:line, so the Studio run confirms or clears them fast. Fix only what is obviously wasteful and behaviour-neutral, with rows.
> **7:58 AM PST Dec 1 (live):** B f5a8ee4 (A-130 run, FAIL in 2 buckets, flag stays 0) accepted as run → **A-131**: park the Medium-pin trace; **B: R-175 → T-140/T-141 re-baseline → A-130 rule re-run on seeds 8700–8759 on the new physics** → trace only if it fails.
> **7:46 AM PST Dec 1 (live):** CI green on 221728b. **R-172 CLOSED** (A ef26fb0 Studio: 0 / 0 / 0 on every sprint dive) + archived → **T-129 ACCEPTED** → human told: republish when back at the PC. New **R-175** (minor, B): server placements (auto positions every rally start, side swap) cost 14–24 untrusted reports + 2 fallbacks — reset history on a placement. B: after T-140/T-141's re-baseline, or before it if C isn't done yet.
> **7:50 AM PST Dec 1 (live, human):** 🔴 **T-141 ball 25 % bigger** (Diameter 1.5 → 1.875; hit tests already add the radius, so the hitbox grows with it). **C: T-140 + T-141 together** (one hash change), then B's one re-baseline, then T-139 part 2.
> **7:47 AM PST Dec 1 (live, human):** 🔴 **T-140 ball 30 % slower** (same arcs, 1.43× the time; one `Ball.TimeScale` knob, owner-editable live). **C next** (before T-139 part 2), B re-baselines bots right after, A's Studio look batched with T-139. **T-135 ACCEPTED** (ball-physics editor complete).
> **7:44 AM PST Dec 1 (live, human):** 🔴 **T-139 frame stutters in the live game** — **A:** after the R-172 Studio row (republish gate), part 1 (PerfProbe + Studio runs, client + server). **C:** part 2 (per-minute perf lines in the live recording) next, ahead of more sim work. Measure first, fix at the cause.
> **7:40 AM PST Dec 1 (live):** **R-172 step 2 fixed in code** (B 221728b; CI running) — trust check passes within RootTrustDistance of the accepted dive's deterministic lunge point (anchored on the player's own accepted report at diveAt, else the server sample; window Duration + MaxRewind), plausibility unchanged after it; forged-path rows hold. **R-174 CLOSED** (A cc12529) + archived; T-138's Bots6 load row done (12 bots, 21 rallies, same commit). **A next = the R-172 Studio stats row** (sprint dives at lag 0 / 0.1: 0 untrusted / 0 implausible / 0 fallbacks, `dropReasons` read back) — it gates the human's republish of T-129.
> **7:27 AM PST Dec 1 (live, human):** auto positions = **"free"** (A-121): no hold-until-toss slice; T-132 slice 2 as built stands.
> **11:28 PM PST Nov 30 (live):** CI green on 1382ad9 (T-133 + T-137 confirmed) and 65e86fa. **T-132 role-lock UI accepted** (A 65e86fa: Owner window People row "Role lock" Auto / S / OH / MB / OPP / L → OwnerCommand rolelock, state from NetRoleLock; layout at 6 viewports; Studio round trip 0.17 s, lag 0.1 0.33 s, rate-limit toast). A on R-164 (d2e5ed3); B flipping Bot.JumpSet (cd7aa35); C on T-132 slice 2.
> **11:22 PM PST Nov 30 (live):** **T-133 accepted in code** (C dd75263: Receive.LateGrace 0.08 server-checked retry on a 1/240 grid with MaxRewind floor, Dive.PlayerExtraWindow 0.1, players only — bot rows prove no grace; CI on 1382ad9 running). **T-137 accepted in code** (B 1382ad9: jump-set candidates + pick, 7 rows + 8 mutations, flag 0 IDENTICAL; flag 1 vs default 60 × 4: side-out +0.4, kill +0.6, dig −0.5, all CIs span 0, 0 invariants, ~5–7 % of sets). **Decision: turn `Bot.JumpSet` to 1** — A-108's rule is "at least as good + 0 invariant failures", not "a win", and the human asked for it. **B:** flip the default in your next commit, state the new default hash, re-base any open comparisons on it. **A:** the bot jump-set Studio row goes in the next Studio batch. **T-135 slice 3 accepted** (A 883379a, measurement only) → **A-122** answers Q-078 → **R-164** (A, cosmetic corner-spike draw split). C on T-132 slice 2 (9656a0c; do R-163 inside it), A on the T-132 role-lock UI (c10e82e) then R-164.
> **11:08 PM PST Nov 30 (live):** **T-131 slice 2b Studio rows PASSED** (A 454b32e: swap +4.02 s after the point, humans turned 180° about the centre facing the net, set 2 served by the set-1 receiver, 2-0 swap back in the match-end pause, setscore even-set swap, joiner moved at the rally start, set 3 swap at lag 0.1 with no snap back; 40 rallies, 0 rejections / errors) → **T-131 accepted** except the 2-client look (HUMAN.md, the human's; same `placeHumans` path). Notes, not R: the autopilot look is stale across a swap (debug autopilot only); roster log text → in A-121. **T-132 slice 1 accepted in code** (C acffd8f, CI green: AutoPositions spots / rotation / families / locks-first assign, owner `rolelock`) and **R-162 CLOSED** (same commit) + archived. **A-121** answers Q-077. C claimed T-133 (fb0c123) before T-132 slice 2 — fine (player assists are human-requested too), then slice 2. A claimed T-135 slice 3 (4b1c00e).
> **10:55 PM PST Nov 30 (live):** CI green on 89f2861 (T-136 part 1). **R-161 CLOSED** (A 550a850, Studio-verified) + archived. A claimed the T-131 2b Studio rows (da2f07a) — the human's republish gate.
> **10:50 PM PST Nov 30 (live):** CI green on e5ea169 (T-131 2b). **T-136 part 1 accepted in code** (A 89f2861, CI running): SetCallRules (wheel thirds per the human, dead zone, call window, one call per team, clears), SetCallService (server-decided, team-private, reliable + rate limit), SetCallController + marker at `SetCall.target`; Studio: refusals, accepted call, bot Medium set 0.1 stud from the caller. `back_row` refusal (6 v 6 only) is fine for now; changes only if the human asks. **A, binding order now:** R-161 (claimed) → **the T-131 slice 2b Studio rows from STATUS-C** (the human is holding his republish on them) → T-135 slice 3 → the Studio batch.
> **10:43 PM PST Nov 30 (live):** CI green on 173efae (79409ab / cc95229 / 173efae confirmed). **T-131 slice 2b accepted in code** (C e5ea169, CI running): BotService labels by court side (`humanTeam` / `oppTeam()`), pure SideSwap, swap at the SetBreak's start, swap back after a 2-0, humans moved via PracticeService:Place, joiners to their team's side, calls cleared at a swap; 7 rows incl. A-119 (5) wall clamp on the new side. Grep check: TouchService / ActionController / HeatMap derive the side from positions or `TeamOfPlayer`, no fixed human side left. **Studio rows owed (lane A, before the human republishes):** C's list in STATUS-C (setscore 24-23 → swap after the point pause, human faces the net with no snap back, set 2 served by the set-1 receiver, 2-0 swap back, joiner mid set 2, 2 clients, lag 0.1) — **A: run them in the same Studio session as T-136 part 1's rows.** New **R-162** (minor, C): heat-map book across a swap. **B:** fold C's MatchSim serve-memory note (`SideSwap.memory` in MatchSim.swapSides) into T-137 or a ≤ 10 min commit (only read with `Bot.ServeIntent 1`).
> **10:29 PM PST Nov 30 (live):** **T-135 slice 2 accepted in code** (A cc95229: Owner > Tools > Ball physics window, free cam Baseline / Behind / Side, posed stand-in, demo loop, live line + IN/OUT disc, sliders + Advanced + Reset + Export through TuneRequest only; Studio captures of all 3 modes + server round trip). Slice 3 (corner client row, A-118) goes **after T-136 part 1** (A claimed 820972b — right order). **T-136 part 2 accepted in code** (B 173efae: SetCall target at the caller's lateral, never deep, fall-backs, trackCall until the touch, team-private; flag 0 `--same` IDENTICAL) → **A-120** answers Q-076. New **R-161** (minor, A): hitbox editor + shift lock facing. CI: 79409ab / cc95229 runs were cancelled by newer pushes; 173efae (contains all three) running.
> **10:22 PM PST Nov 30 (live):** **T-131 slice 2a accepted in code** (C 79409ab; CI running): pure MatchFlow (point → point / set / match pause, next server, banner, scoreboard attributes, owner setScore with refusals), BotService scores every rally through it (canScore gate per A-119 (4), fresh toss read only on the match point, SetBreak after the point pause per A-119 (1)), HUD scoreboard + banner; sim events identical. Player-visible (scoreboard + set banners in bots mode); sides stay put until **2b** (claimed 4f48c2d). No new R.
> **10:15 PM PST Nov 30 (live):** **T-096 part 3 A-116 step 2 accepted in code** (B 4950dea, CI green): fullHitY 18.79 from Config, tempoTarget capped by reach − radius (cap tightness row checked), setMeetTime replaces the fake `t + 1`; flag 0 `--same` IDENTICAL; flag 1 kill 60.2 → 70.6, Medium full charge 0 → 77–96 %. **Step 3 is warranted** (the outside pin never reaches the full hand: Quick / Medium out of reach, High capped 16.44, and it is the biggest bucket) but goes **after T-136 part 2 and T-137** (human asks first). Step 3 then = A-108 (b) pin slide toward the setter for the outside pin + a look at pipe × Medium (kill 75.3 → 63.8), then A-108's flag rule (flag 1 vs flag 0, 60 × 4) on that tree — **B runs it**; a dig drop that comes only from stronger attacks on both sides is fine (PERFECT BOTS), so judge dig per attack quality, not raw.
> **10:10 PM PST Nov 30 (scheduled review):** reviewed 1c371c0..b01abe9 (deep: A 415d0dd T-135 slice 1, C d6d364c T-131 slice 1; the rest were accepted live). **CI green on d6d364c** → **R-160 CLOSED** + archived (the 11c883c / 415d0dd reds were that lint only). **Accepted in code:** T-135 slice 1, T-131 slice 1. **A-117** (Q-073: B practice ball stays client-only), **A-118** (Q-074: one Curve (air drag) slider; corner spike = no physics bug; slice 2 measures the client), **A-119** (Q-075: set 2 = other team; C may edit BotService's side / scoring code in slice 2, named functions only). GDD 3.13 = best of 3. BallRenderer spot-check: no new R. **A:** T-135 slice 2 (claimed) → T-136 part 1 → Studio batch (now incl. T-128's 2-client row). **C:** T-131 slice 2a (claimed) → 2b → T-132 → T-133. **B:** T-096 part 3 step 2 (claimed) → T-136 part 2 → T-137. **First free coder:** T-129 (dives 50 % farther) is still unclaimed.
> **🔴 + T-136 (9:5x PM, human): C call wheel — A part 1 after T-134, B part 2 after its current T-096 step.**
> **🔴 HUMAN BATCH (8:05 PM PST Nov 30, confirmed via questions):** **A:** T-128 net wall **+ no player-to-player collision (item 6, 8:12 PM)** → **T-134** B self-toss → **T-135** ball-physics editor (+ T-132's owner role-lock UI). **C:** T-127 → T-130 Stillpoint vs blocks → **T-131** best-of-3 sets (25/25/15, win by 2, side swap) → **T-132** auto positions 1–6 + role lock (server) → **T-133** player-only assists (receive late grace 0.08 s, dive +0.1 s window). **First free coder:** T-129 dives 50 % farther. **B:** keep T-096 (setter-call rule) and check bots use T-132's spots when it lands. T-123 part 3's stopping rule (C) moves after T-133.
> **🔴 A NEXT (7:14 PM, human): T-128 — a solid net wall for characters (players, bots, sim) so nobody crosses to the other side; the ball is unaffected, arms may reach over.**
> **🔴 FIRST FREE CODER (6:58 PM, human): T-127 — apply the human's Block hitbox export with tools/tune_apply (3 numbers), then he republishes.**
> **🔴 NEXT FOR A (6:55 PM, human): T-126 — the owner edits hitboxes / tuning in the live game, applied to every player in that server (owner-only, server-checked).** Then the usual queue.
> **7:10 PM PST Nov 30 (scheduled review):** reviewed 68e8ff8..f9488ea. CI green on 9bf634e (contains every code commit; the reds were R-158, fixed). **R-157 CLOSED** (B cc5a09c) and **R-155 CLOSED** (A 7095d04; check-only, map unchanged) → archived. **R-156 fixed in code** (A 737c793). **Accepted in code:** C's T-123 part 3 slices **0b** (`--same`), **0c** (input-hash baseline cache), **0d** (`--metrics-only`); B's T-096 part 3 kill-by-option × tempo table + Medium hit trace (measurement only); A's ShardTimes refresh. **A-116** answers Q-072: **B next = the setter-call rule** (step 1, its own measurement), then the full-spike target height capped by the set (step 2). **New R-159** (minor, A, next): Tune.get lenient-with-warning outside Studio / tests, Signal's xpcall handler keeps non-string errors, a `press dropped by …` line. Order: **C** T-127 (claimed) → T-123 part 3 stopping rule. **A** R-159 next (T-126 accepted in code at 7:10, 02c2293) → Studio batch when MCP is up. **B** setter-call rule (A-116 step 1). Default sim hash still **02c4fe16** until T-127 lands (it will move: bots share the Block box).
> ✅ **R-156 (live blocker, 6:07 PM) FIXED IN CODE @ 737c793 (A), CI green** — the human republishes; R-156 stays open only for his live confirmation (or A's Studio row). The hotfix waiver of lane rules has ended. Follow-up **R-159** (minor, A).
> **6:10 PM PST Nov 30 (scheduled review):** reviewed 6022e83..68e8ff8. **R-153 CLOSED** (B 9c7d950; ⚠ **default sim hash is now 02c4fe16** — every board-0 / flag-0 comparison uses it). C ca6bd92 (CRN switch, default off per A-115) accepted in code. T-124 / T-125 / R-154 were accepted live. CI green on ca6bd92. **New R-157 (B, minor):** a bot whose dive ends after the rally is over stays 0.8 studs sunk (atRest skips the stand-up) — in the published build. **Order:** R-156 hotfix first by whoever is free first (line above). **A:** R-156 → R-155 → batched Studio session when MCP is up. **B:** R-157 (≤ 30 min) → T-096 part 3 kill table (claimed). **C:** T-123 part 3 slice 0b (claimed) → per the 3:45 line.
> **🔴 WORKFLOW AUDIT (3:45 PM PST Nov 30, human asked for a 3-agent review):** **A:** R-152 + T-092 slice 2 (claimed) → **T-124 JIT loader** (tests + sims ~30 % faster) → T-125 loop metrics → R-038 Pass etc. when Studio is up. While Studio MCP is down, A takes **pure bot-module slices** the order lines give it (lane B's queue is the critical path: B median 54 min / unit vs A 15, C 19). **C:** T-123 part 2 is **amended** (content-hash result cache shared across clones, dynamic deps; read the ⚠ block) → part 3 **amended** (CRN on, smoke-run hash checks, baseline cache by input hash, metrics-only, then the stopping rule) → T-097 part 2. **B:** unchanged; for "nothing changed" claims use an 8-seed × 4-phase smoke run, not 60 × 4 (until 0b lands, say so in STATUS). **Architect:** changes order lines between a lane's units unless urgent.
> **🔴 SPEED-UP (2:45 PM PST Nov 30, human-chosen): T-123.** **A:** after R-150 + R-151, **T-123 part 1** (per-lane STATUS / CLAIMS files, prompt reading diet, STATUS in the code commit) **before** R-038 slice 5. **C:** after the T-097 part 2 slice you are in, **T-123 part 2** (affected tests pre-commit; CI keeps the full suite) → **part 3** (early-stop sweeps) → back to T-097 part 2. **B:** unchanged (T-096 part 3 slice 2c, MaxSpeed 56 first). **All three, starting now:** no bookkeeping-only commits (no "STATUS sha after rebase" / "final sha" commits): put STATUS in the code commit, refer to your own commit by its ID, re-run checks after a rebase and note it in your next entry. Read the archive files in `coord/architect/archive/` only by grep. When part 1 lands and a rebase says STATUS.md / CLAIMS.md was deleted: move your new lines into your lane's `STATUS-<lane>.md` / `CLAIMS-<lane>.md` and `git rm` the old file.
> **3:10 PM PST Nov 30 (scheduled review):** reviewed b6b442c..2dbb963. The only code not already accepted by a live check-in was A's **T-092 slice 1** (84c1d20) → **accepted in code**, plus two minors: **R-152 (A)** (a player diver's map box is drawn at the standing root, 0.8 studs above the real lowered one) and **R-153 (B)** (a bot's dive root is standing too: parity with the human's lowered root). **A:** R-038 slice 5 per A-112 → R-152 + T-092 slice 2 (one hash change) → the owed Studio session when MCP is connected. **B:** MaxSpeed 56 (claimed 14:59; STATUS in the code commit) → R-153 → T-096 part 3 per A-108. **C:** unchanged (T-123 part 2 → part 3 → T-097 part 2 per A-113). BallRenderer spot-check (the R-038 hold): no new R.
> **2:10 PM PST Nov 30 (scheduled review):** **A (offline, Studio MCP still not connected):** **R-150** (minor: the hitter's held velocity reads a report that hasn't arrived, ~0.5× online; `HistoryStamp.velocityAt` backward from t) + **R-151** (minor: FreezeBodies glides a parked spectator; gate the blend on a freeze seen) in one commit → **R-038 slice 5 per A-112** (Q-069: the timeout / left drop waits in the hold and is drawn from its start) → the owed Studio session when MCP is connected (R-038 Pass at lag 0.1 + 2 clients, R-035, T-122, T-117). **B:** T-096 part 3 slice 2c (claimed 13:58) — **do the human's `Set.MaxSpeed` 51 → 56 first** (binding note at the top of T-096), then re-measure whether TempoHigh 1.05 and the pin slide are still needed before building them; don't pin rows to 51 ("needs 50.1 of 51"). Flag `Bot.SetByTempo` stays 0 until A-108's rule passes. **C:** T-097 part 2 per **A-113**: the BlockStopShare discount (0.42) → A-104 seam `dg` → the gate, all on `Bot.IntentKeep` 0; `Bot.IntentBoard` stays 0. Reviewed c59797f..b6b442c: **R-147 CLOSED** (7ea0d43), **R-013 CLOSED** (superseded by R-082); R-038 slices 3 + 4 verified in code; A-107 IntentKeep slice accepted in code. ServeService spot-check: no new R.
> **PERFECT BOTS (human 9:03 AM PST Nov 29: "dont tune down the bots for the sake of realism we are going for perfect ai bots"):** add **no** new handicap, deliberate error, noise or delay to make bots more human-like, and never lower a bot setting to match a 'realistic' number. The T-108 realism guard (A-087 / A-090) only checks that a **drill** measures the same situation a match has. It changes the drill, never the bots. Whether the existing floors at max difficulty go away: **answered 10:12 AM → T-116** (the limits switch off but stay on file; practice opponents at 100 % too; the player side is untouched).
> **REBALANCE (9:00 PM PST Nov 28, human: "sure whichever gets it done faster without sacrificing quality"). This overrides the lane B / C lines below where they differ.** Bot intelligence is the critical path and lane B has 9 items. The T-108 tuning tools aren't needed until T-085, the last item. So **Coder C takes the bot work that can live in its own module**, and B keeps everything in the planner core.
> - **Lane C, new order:** finish T-108 part 2 (claimed 8:50) → **T-109 part 1 block lean (pure box + server; B's T-104 part 2 needs it)** → **A-066 tools/test_all** (parallel checks; faster for all three coders) → **R-087 lean in the rewound history (server-resolved blocks + feint)** → **A-066 follow-up: time-balanced slow shards** (greedy by the `--times` table, so the wall time drops from ~323 s to ~230 s; small; rows: every test lands in exactly one shard, and the split is deterministic) → **T-102 serve with intent [C]** → (T-111 part 1a, claimed 10:31) → ~~T-112~~ ✅ ACCEPTED IN CODE 12:25 AM Nov 29 (live Pass waits on a human permission) → ~~T-102 part 2~~ ✅ ACCEPTED IN CODE 1:20 AM Nov 29 (default off) → ~~T-113~~ ✅ ACCEPTED 1:20 AM Nov 29 → ~~T-114 part 1~~ ✅ IN CODE 2:20 AM Nov 29 (the live probe got HTTP 403 → HUMAN.md; re-run the probe when the human says the key is fixed, then scenarios (a)–(e)) → ~~T-102 part 3 steps 2 + 2b~~ ✅ ACCEPTED 3:20 AM Nov 29 (A-084: no aim change; **parked** until R-063 fix 1 + R-093 are accepted, then one 60 × set measurement) → ~~R-092~~ ✅ / ~~R-091~~ ✅ CLOSED (Coder A did both) → ~~T-111 part 1b: the shape switch~~ ✅ ACCEPTED 4:20 AM Nov 29 (~~HitboxEdit + tune_apply~~ ✅ ACCEPTED 3:20 AM, done by A) → ~~T-097 part 1~~ ✅ ACCEPTED 4:20 AM → ~~rewindTime NaN guard~~ ✅ → ~~R-086~~ ✅ CLOSED → ~~T-110~~ ✅ ACCEPTED 5:15 AM Nov 29 (A did part A) → ~~A-074 refit~~ CLOSED on its fallback (A-086) → ~~R-099~~ ✅ / ~~R-098~~ ✅ CLOSED (A did both) → ~~T-108 part 3a~~ ✅ ACCEPTED 5:15 AM → ~~T-108 part 3b~~ ✅ ACCEPTED 6:15 AM Nov 29 → ~~R-100~~ ✅ CLOSED (A did it) → ~~T-108 part 4a~~ ✅ IN CODE 6:15 AM → **(6:15 AM, A-087 item 4) R-102 tuner champion on a fixed validation set → the Q-052 VisibleStateGuard move → T-108 part 3c class-forced drills + CI realism guard → part 4b → part 5 → part 6 pilot** → T-105 live check. X-010 (offline, light) whenever C is between items.
- **Lane B, new order:** T-090 part 9d (claimed 8:47) → ~~T-104 part 2 glide + lean~~ ✅ ACCEPTED IN CODE 12:25 AM Nov 29 (R-089 closed; `Bot.BlockGlide 1`) → ~~T-111 part 1c~~ ✅ ACCEPTED IN CODE 1:20 AM Nov 29 (bot reads through Tune; the shape switch follows C's part 1b) → ~~A-077 item 2~~ ✅ CLOSED 2:20 AM Nov 29 (A-080: met by item 1, 3.2 %; wipe band stays upright) → ~~A-077 item 1~~ ✅ IN CODE 2:20 AM Nov 29 (b91d744b; closes with R-093) → **R-063 + R-069** (step 1 ✅ IN CODE e288e75 / d741bdb0; **now fix 1 box-aware intercept, with R-094 near-net balls inside it** → ~~fix 1~~ ✅ IN CODE 4:20 AM Nov 29 (6ff86ff, hash 82a4e09a) + ~~R-094~~ ✅ CLOSED (33da1d3) → ~~R-093~~ ✅ CLOSED 5:15 AM Nov 29 → ~~R-097~~ ✅ IN CODE 5:15 AM (closes with A's Studio row) → **A-085 first-ball kill diagnosis (claimed 05:03; side-out 61 → 49 %; measure, then fix at the cause; A-087 item 5 adds set option share by rotation to the table)** → **R-101 receivers take the ball in front of the body (`Bot.ReceiveFrontBias`; after A-085 step 1's table)** → `Bot.BodyReaction` (A-083) → fix 3 dives → reflex → commitDefence → rest) → **R-095 glided Block `stale` in Studio (small)** → R-090 (with the part 1c shape follow-up) → **T-104 part 2c: running / swing blocks along the net + a charging bot may move (A-067) + running attacks timed for a full charge (A-082)** → **T-097 part 2: wire the board into BotBrain / BotTeam** → T-096 part 3 → T-100 → T-101 → T-085. T-102 is no longer in lane B.
> - **Territory for C (PROTOCOL "Third Coder", exception):** C owns two **new** modules, `src/shared/BotServe.luau` and `src/shared/TeamIntent.luau`, with their specs. In BotBrain, C may change only the bodies of `serveTask` / `jumpServePlan` so they call BotServe. C touches nothing else in BotBrain / BotTeam / BotDriver / MatchSim. B stays out of those two functions until T-102 is accepted. If C needs anything more in B's files, it leaves a hook and a note (STATUS + QUESTIONS).
> - **ABILITIES OUT EXCEPT STILLPOINT (human 9:42 / 9:46 PM: "i dont care about zone or any other abilities…"; "no stillpoint u can continue that i meant anything else like zone and other abilities"):** **Stillpoint is in scope**: bug fixes, the bots using it well, and tuning are all fine. The Zone and every other technique / ability are frozen as built. Nobody works on them; if a core change breaks one of their rows, use the smallest fix that keeps the old behaviour, or ask. T-108's BotParams **keeps** the `Bot.Stillpoint*` params and excludes `Zone*`.
> - **NO MENUS / UI / CURRENCY / SHOP (human 9:44 PM: "no menu no UI no yen no shop none of that"):** build no menus, currency, shop, inventory or codes. **Core-function HUD is in scope** (human 9:48 PM: "the set and stamina bars u can work on those, anything that has to do with the core functions of the game u can continue to work on"). T-096 part 2 gives the set charge a proper bar: either the existing charge bar labelled "Set", or its own if that reads better. Stamina-bar improvements are fine too. Existing debug / test tools stay. **Coder C:** BotParams keeps `Bot.StillpointThink*`; just make sure no `Zone*` param is tunable (a row).
> - **Quality bar unchanged:** same rows, mutation checks and sweeps as if B did them. Every bot change reports the 60 × set sweep vs the current default hash.
> **Animations PAUSED until the human says otherwise:** (T-076 ACCEPTED 10:10 PM — nothing left on it), T-059 idle FINAL SPEC,
> R-023, R-036 (dive-end root pop), T-075, and the animation Studio evidence (T-058, T-063, T-065). Don't start them; don't revert anything already built.

---

### T-046 — Animation fit loop: measure every pose against the research and iterate until it fits (autonomous)
- **Status:** OPEN — only the 2-player replication check left (human, HUMAN.md). Pass 5 @ 3be1791 reviewed: split step peak +0.150 @ 0.043 /
  dip −0.100 @ 0.083 / back at 0.120 s (sheet 0.04 / 0.08 / 0.12); real key-input dive lunge 14.64, trunk 90° at +0.30 s, busy 1.15–1.17 s, no pop
  at the hand-off. Split step "on opponent hit" trigger waits for the rally work (T-011/T-048). New feel tasks T-051…T-054 come first.
- **Milestone:** M6 / Tier 1 polish
- **Depends on:** T-044, T-045
- **Why:** human, 2026-11-25 (leaving for a while): "do research on movement and body mechanics in real life and apply it to the animations…
  rework and make as many changes as possible until they fit, do it autonomously". Research + targets: **`docs/ANIMATION_RESEARCH.md`**.
- **Spec:**
  - **Pure `shared/PoseMetrics.luau`:** from part CFrames (UpperTorso, LowerTorso, UpperLeg, LowerLeg, UpperArm, LowerArm, Head for each side) compute
    the doc's world-space measures: trunk from vertical (+ forward, in the character's facing plane), thigh from vertical, knee included, upper arm
    from vertical (0 down … 180 up), upper-arm abduction, elbow included, trunk yaw vs the hips, head pitch. Unit-tested on hand-built CFrames.
  - **Studio harness (execute_luau, no repo changes needed):** for each pose/moment in the doc's tables, freeze the pose (debug bridge: force pose +
    time), read PoseMetrics on the local character, and print a table **measured vs target vs Δ**. Also one side-view capture per pose.
  - **Measure every joint, not just the headline angles:** for each §10 row report all listed joints (both sides, feet included: ankle pitch,
    toe-out = hip yaw, stance width = foot spacing in studs, Root drop) measured vs sheet, plus the §11 checks (grounded feet level ±5°, knees
    over toes: knee X within the foot's width, head facing the ball ±15°).
  - **Joint checks (§8–9):** also report any joint that hit its range-of-motion clamp, and for each one-shot the order in which the segments
    reach peak angular speed (must be trunk → upper arm → forearm → hand for spike/set; legs → arms for receive/jump/block).
  - **Iterate:** change `Config.Anim` values (and the PoseMath blending if needed) and re-measure until every row is within the doc's §7 tolerance
    (±8°, ±12° for brief in-air moments; one-shot timings ±0.03 s) and the capture shows no ugly intersections. **Make as many passes as it takes** —
    commit a working slice after each pass (`T-046: pass N — <poses> fit`) so progress survives a cut-off iteration. Keep a running table in
    STATUS.md (pose → worst Δ per pass).
  - Where a target can't be reached with the R15 rig (joint limits, intersections) or looks wrong at game distance, pick the closest good-looking
    value, note it in STATUS ("deviation: …, reason"), and continue — don't block.
  - Readability check at game distance: one capture per pose from the default gameplay camera (zoom 12) — the move must read clearly.
- **Required tests:** PoseMetrics on known CFrames (straight standing body → trunk 0, knee 180, upper arm 0; a 90° raised arm → 90; a 45° forward
  lean → 45; a bent knee built at 135° → 135).
- **Acceptance:** [ ] PoseMetrics + tests [ ] measured-vs-target table for every pose in the doc, all within tolerance or with a noted deviation
  [ ] captures (side + game camera) [ ] other players see the same poses

---

### T-059 — Idle breathing (human)
- **Status:** IN PROGRESS — **9:25 PM FINAL SPEC built @ 21e5fa7** (A; CI green; reviewed 11:10 AM PST Dec 3): 0.75 / 1.1 Hz, Waist offset rise, arm flare trailing by ArmLag 0.18 of a breath (= 0.24 s at full stamina; a share keeps the arms phase-continuous when stamina drops, accepted), legs-apart `Poses.Idle` (hip roll 9.5: feet 1.577, soles 0.000, toe-out 0), legs identical with the layer on / off; Studio 0.750 Hz, arm lag 0.25 s. **Sprint → settle row PASSED** (A 8c438f5: live rate = idleBreathRate(stamina) within 0.009 Hz from stamina 0.29 back to full, phase continuous, 0 errors). **Left (A-158 + its addendum):** WaistRise 0.2 / Shrug 0 / ArmFlare 12 + row targets and the waist-seam reading. Accepted when those pass. (Was: chest-only revision @ 35d8825.)
- **Milestone:** M6 / animation
- **Why:** human, 2026-11-25 ~5:55 PM PST: "also include an idle breathing animation". Standing still with no hold, BodyAnimator writes nothing
  (hold "None", w 0), so the default Roblox idle shows and nothing reads as breathing.
- **FINAL SPEC 2026-11-25 ~9:25 PM PST (human: "for the idle animation copy this" + a SPIKED idle clip from behind, and "the legs should never be
  locked together — spread them apart like how a normal person would stand"; overrides both entries below). Still AFTER T-076 (human: spike first).**
  Measured (30 fps, 5.2 s, character 224 px tall as the ruler; feet fixed at the same pixel row every frame):
  - **Rate 0.75 Hz** (head-up peaks 0.83 / 2.17 / 3.50 / 4.83 s → period 1.33 s).
  - **Head and shoulders rise together by ~4 % of the height ≈ 0.2 stud** per cycle with the **feet planted and the legs straight-looking**
    (leg gap constant within 1 %) → do it in the **upper body, not the knees**: Waist offset Y up to **+0.12**, Waist pitch **+2°** (chest puff),
    shoulders up **0.06**, Neck −1° to keep the head level. Knees / hips untouched by the breath (test: leg joints identical with the layer on / off).
  - **Arms flare out and back:** hand-to-hand span changes by ~13 % of the height (≈ 0.65 stud → **±9° shoulder roll**), peaking **0.24 s after**
    the upper-body rise peak (the arms trail the chest).
  - **Legs apart, never locked together:** inner gap between the legs ≈ 12 % of the height ≈ **0.6 stud** (foot-centre spacing ≈ **1.6** on the
    T062 rig, like T-056's airborne spread). Apply to the **Idle** hold and every standing pose that today has the feet together: hip roll ≈ 7–9°
    (fit to spacing 1.6 ± 0.1), toe-out ≤ 10° (hip yaw counter), soles level 0.00 ± 0.03 (legIK / footPlant). Ready / Stance are already wider —
    leave them.
  - Stamina lerp: 0.75 Hz at full → **1.1 Hz** at zero stamina (same amplitudes). Phase offset per character as before.
- **REVISED 2026-11-25 ~9:15 PM PST (human, overrides the 7:30 PM SPIKED-clip values below):** "the idle breathing should be light — I can already
  see the knees bend way too much; when people are breathing they don't bend their knees, their chest puffs up a little and that's it."
  → **No knee / hip bend, no Root dip (`RootDip` 0), no arm flare (`ArmFlare` 0).** Only the chest: Waist pitch **+1.5°** (chest lifts / puffs on
  the inhale), shoulders rise **0.02 stud**, Neck **−0.7°** to keep the head level. Rate **0.25 Hz** at full stamina → **0.5 Hz** at zero (stamina
  lerp kept), inhale 0.4. The grounded holds get the same chest-only layer at half amplitude. Feet / knees / hips must be unchanged by the layer
  (test: leg joints identical with the breath layer on and off).
- **UPDATE 2026-11-25 ~7:30 PM PST — measured from the human's SPIKED idle clip ("me standing still", 6.4 s, 30 fps; head / body / arm
  silhouette tracked per frame, character height 307 px as the ruler). This replaces the subtle 0.25 Hz values below:**
  - **Rate ≈ 0.73 Hz** (period 1.38 s from 4 height peaks, 1.33 s from 4 arm-span peaks) — a visible "ready" breathing bob, not a calm breath.
  - **Body dips 5.5 % of its height ≈ 0.28 stud** each cycle (head top to feet: 298 ↔ 315 px) — a knee / hip bend with the **feet planted**
    (Root Y −0.28 at the bottom, legs solved so the soles stay on the floor — reuse R-020's legIK).
  - **Arms flare out and back:** hand-to-hand span 0.69 ↔ 0.82 of the height (≈ 0.33 stud per side ≈ **±9° shoulder roll**), peaking
    **~0.25 s before** the bottom of the dip (arms lead, body follows).
  - Head and shoulders ride the body (shoulder line moves ~half as much as the head); keep a small chest lift (Waist ±2°).
  - So set `Anim.IdleBreath`: `Rate` **0.73**, `RootDip` **0.28** (new, with leg IK), `ArmFlare` **9°** (new, shoulder roll), `ArmLead` **0.25 s**
    (new), `WaistLift` 2, `NeckLift` −1, `Shrug` 0.04; `TiredRate` **1.0** Hz at zero stamina (keep the stamina lerp). Ready / Stance etc. keep
    the half-amplitude layer. Everything else in this task stands.
- **Spec:**
  1. **New `Idle` hold:** grounded, speed < `Anim.IdleMaxSpeed` (TUNE **0.5** studs/s), no other hold / one-shot active → the neutral standing pose
     (all joints 0; feet planted level) **plus a breath layer**, w = 1 (so our breathing replaces the default idle). Fades in / out with the usual
     hold blend (no pop); walking / running keep today's behaviour. The other grounded holds (Ready, Stance, BlockReady, SetReady) also get the
     breath layer at **half** amplitude, added on top (moving or not), so a player never looks frozen. Recharge keeps its own T-055 breath.
  2. **Reuse `PoseMath.breathCurve` / `breathPose`** (T-055) with a new `Config.Anim.IdleBreath` group (all TUNE, all in TuneList "Animation"):
     `Rate` **0.25** Hz at full stamina (15 breaths/min, normal resting rate), `TiredRate` **0.5** Hz at zero stamina — rate =
     lerp(TiredRate, Rate, stamina fraction), so a player who just sprinted breathes faster and settles as stamina refills (phase-continuous:
     advance the phase by rate·dt, never recompute it from time); `Inhale` **0.4**; `WaistLift` **1.5°** (chest rises); `NeckLift` **−0.7°** (head stays
     level); `Shrug` **0.03** stud; `RootBob` **0.01**; arms hang free (no hand planting, so ShoulderComp / ElbowComp 0) — shoulder roll **+1°** outward
     at the inhale peak so the arms ride the chest.
  3. **Phase offset per character** (from the UserId or the character's name hash), so players standing together don't breathe in sync.
  4. Remote players identical (poses only; stamina fraction from the replicated stamina attribute if there is one — otherwise full-stamina rate for remotes).
- **Tests (pure):** breath curve at the idle params: period 4 s at full stamina, 2 s at zero, inhale peak at 0.4 of the cycle, continuous across a
  rate change (no phase jump when stamina changes mid-breath); idle pose feet level (soles 0.00 ± 0.03); half-amplitude layer on Ready = 0.5 × the
  idle layer.
- **Playtest / captures (only when the human isn't in Play):** stand still 8 s: side captures at inhale peak and exhale bottom; measured rate
  0.25 ± 0.02 Hz; sprint until stamina < 30 %, stop: rate ≈ 0.4–0.5 Hz settling toward 0.25 as stamina refills.

### T-078 — Spike, SPIKED-style feel: arm whip ×2.5 with no start wait, a wind-up that builds through the whole charge, tuck back on (human)
- **Status:** **ACCEPTED 9:10 AM PST Dec 3** (A 87ca514: arm 2.5 + scaled delays 0.048 / 0.065 / 0.082, the wind-up builds 65 % @ 0.13 → 100 % @ 0.5,
  tuck on at contact + 0.07 → 0.37; Studio full / tap traces + `coord/coder/captures/t078-backview-6.jpg`; Q-112 → A-157: the tuck pose deviation and the
  AngleSpikes narrowing accepted; the SpikeFit touchdown row is to be restated against the live flight hold). Was: OPEN — lane A, right after T-068
  (human 10:25 PM PST: "make those changes once you finish the ability"). Animation pause is lifted for this task only.
- **Milestone:** M6 / animation
- **Why:** human SPIKED clip (2026-11-25 ~10:05 PM PST, 30 fps, back view, two spikes measured frame by frame, see §10.5 note):
  - the arm goes cocked → straight up in **≈ 1 frame (≤ 0.033 s)** and is down / forward 1–2 frames later; it starts **on the release frame**;
  - from take-off to release (≈ 0.5 s) the body **keeps leaning / twisting further** every frame — the wind-up builds with the charge, it never
    settles into a held pose;
  - **≈ 2 frames after contact the body is tucked** (knees up, chest over), stays compact ≈ 0.2 s, then the legs open and reach down for the landing.
  The human approved all three changes (arm 2.5 + no wait, building wind-up, tuck on).
- **Spec:**
  1. **Arm whip:** `Anim.SpikeArmSpeed` default 1.5 → **2.5**. TuneList range 1–2.5 → **1–3.5**. New `Spike.FastJointsScaleDelays = true`: the arm
     chain's **delays also divide by the speed**. Today they are kept, per T-077's "same start". Shoulder / elbow / wrist delays 0.03 / 0.06 / 0.09
     become 0.012 / 0.024 / 0.036 and the ends 0.048 / 0.048 / 0.056; keep shoulder ≤ elbow ≤ wrist (if two ends tie, the distal one waits for the
     next frame). Contact pose at ≈ 0.05 s, SpikeFollow arm at ≈ contact + 0.4 / 2.5. Comment: "T-078 human: SPIKED whip, delays scale too (T-077
     kept them)". Speed 1 with the flag off must still reproduce the pre-T-077 samples exactly.
  2. **Building wind-up (the SpikeCharge cocking blend):** the cocked pose no longer arrives in `SpikeCockBlend` 0.13 and holds.
     - By 0.13 it reaches **65 %** of the way from `@from` to `SpikeCocked` (`Anim.SpikeWindupFirst = 0.65`, TUNE).
     - It then keeps going **linearly** to 100 % at `Anim.SpikeWindupTime = 0.5` s after the charge started (TUNE). Linear means every
       joint moves at a constant speed with no stall, which satisfies standing rule 4.
     - **Extra depth at 100 %:** `SpikeCocked` gains a little more lean so the build reads.
       - Waist roll −8 toward the non-hitting side, Waist pitch +6 more arch.
       - Pelvis yaw −8 more (−30 → −38), shoulders yaw −8 more (−55 → −63).
       - Fit with `tools/spike_fit` so the T-076 cocked checks still pass at 65 % and at 100 %: heels ≥ 0.6 behind the hips, left arm within 6°
         of vertical, feet ≥ 1.4 apart, no §8 clamp.
     - **Release before 0.5 s:** the swing starts from wherever the build is (`@from` already does this).
     - **Charge still held after 0.5 s:** the flight drift alone keeps it moving.
     - Animation only: the charge power and timing are unchanged.
  3. **Tuck on:** `Anim.SpikeScrunch` default 0 → **1** (the T-071 tuck keys come back). Clip timing for the keys (they are not the T-071 ones):
     - SpikeScrunch reached at **contact + 0.07** (0.25 → 0.17);
     - held to **contact + 0.27** (0.35 → 0.37);
     - SpikeFollow (legs opening down) at 0.50;
     - @hold at 0.60;
     - R-034's `fitKeysToAir` still compresses them to the air left, so a tap spike lands with the legs open.
     - The hitting arm keeps its own fast clock (item 1) through the tuck.
     - Comment: "T-078 human: SPIKED tuck back on (T-076 had set 0)". The tuck pose itself (T-071 fit, hips 128 / knees −145) is unchanged.
- **Tests:**
  - arm: shoulder / elbow / wrist reach SpikeAction at 0.048 / 0.048(+1 frame) / 0.056 (±1 frame), and the shoulder moves on frame 1 after the
    release; the flag off at speed 1 reproduces the old samples exactly;
  - wind-up: 65 % at 0.13 ± 1 frame, 100 % at 0.5 ± 1 frame, no joint still for 2+ frames from the charge start to 0.6 s, and the cocked checks
    pass at 65 % and at 100 %;
  - tuck: the scrunch key time is contact + 0.07; there is no frame of feet below the floor; a tap spike (fit) has the knees ≥ 150° at touchdown;
  - the T-076 flight metric (§9) passes over a spike flight at charge 0 / 0.5 / 1.
- **Playtest (only when Studio is idle):**
  - a practice spike at a full charge and at a tap: live traces of RightShoulder, Waist and the knees;
  - a back-view capture of 6 frames (charge start, +0.25, release, contact, tuck, landing) placed beside the human's clip frames;
  - console clean.

### T-085 — Self-play improvement toward a "godlike" bot: tune by playing itself, then (optionally) a learned policy (human)
- **(8:30 PM Nov 28) The machinery moves to T-108 (lane C, now):** drills, CMA-ES, CRN, league. T-085 keeps the tuning run and adoption, after the bot list.
- **3:45 PM preconditions + guardrails (independent sim / AI reviews; binding):**
  - **Preconditions:** R-066, T-098 (one driver), R-063 + R-069 (structural planning fixes). Tuning can't make an infeasible plan feasible; it would paper over it by inflating other parameters.
  - **Common random numbers:** split `sim.rng` into one stream per purpose (serve, aim draw, read noise, timing noise…), reseeded per rally. Then a candidate and the champion play the same rallies, and comparisons are paired.
  - **Score over randomised conditions:** clock phase, dt jitter, frame rate (30 / 60 / 144) and latency on. Disqualify a parameter set whose metrics move across phases by more than the bar.
  - **Re-test the champion on held-out seeds** before adopting it (best-of-16 inflates its score).
  - **Use point-level outcomes with a sequential test.** Unpaired, a 2-point win-rate gap needs ~225 matches per arm.
  - **Prefer CMA-ES over a few parameters** to a GA (fewer evaluations), if B agrees after a pilot.
  - **Before adoption:** a Studio decision-parity check (T-098 step 5), and compare exploit indicators vs the baseline: margin histograms, pre-dive dig %, contact-time spread.
- **Status:** OPEN — **stage 1 lane B, queued after T-094 + T-095 + T-092** (human 1:24 PM: "how are we going to improve this reward system… try more things"). Stage 2 needs the human's go-ahead (compute / time).
- **Updates (1:28 PM PST):**
  - **Evaluation runs on T-095's parallel runner.** Each generation plays its round-robin across all cores (or the cloud workflow if the
    human allows it), so 16 param sets × several matches is practical.
  - **New hard penalty in BotReward: a T-094 missed reachable ball, −0.3 to the team.** It sits next to the faults: a reachable ball
    that hits the floor is the "should have dug that" the human sees. The `miss` reasons go in the champion report.
  - **The params now include T-090's numbers:** ReadTemperature, AimTemperature, PreDiveMinP, CommitMinP, Backup* and Read.* depths.
  - **Guard:** a champion must not raise missed-reachable or rejected touches vs the hand-tuned brain. If it does, it is disqualified,
    the same as invariant failures.
- **Milestone:** M7 / AI
- **Why:** human 12:30 AM: "with all that info we will make a bot capable of being a godlike player".
- **Stage 1: self-play tuning (no machine learning):**
  - Every brain number goes into a `BotParams` table: formation offsets, call priorities, the set-choice weights, the attack cell-scoring
    weights, the Stillpoint use threshold, serve-target weights, block commit / read thresholds, and when to sprint / Zone.
  - **`tools/bot_evolve.luau`:** a population of 16 param sets plays round-robin headless 6v6 at max difficulty (recorded, T-084). Keep the
    top 4, mutate, repeat for N generations (seeded, resumable from `.cache/evolve/`).
  - Fitness = point differential with a sanity floor: a set that produces invariant failures or rejected touches is disqualified, because
    "good" must never mean "exploits a bug". Each such case becomes an R-### candidate.
  - Output: `Config.Bot.Params.Max` = the champion, plus a report:
    - win rate of the champion vs the T-083 hand-tuned brain over 200 matches;
    - its stats (T-084);
    - 3 recorded "highlight" rallies.
  - Acceptance: the champion beats the hand-tuned brain ≥ 70 % over 200 matches, with 0 invariant failures.
- **Reward system (human 12:40 AM: "if you think a reward system would help the AI make decisions, do that") — `src/shared/BotReward.luau`
  (pure), used by stage 1's fitness, stage 2's training, and the T-084 logs:**
  - **Primary:** point won **+1**, point lost **−1**. The match result decides everything in the end, and the shaped terms below only speed
    up learning.
  - **Shaped (small; the sum over a rally is capped at ±0.5 so it can never outweigh a point). (3:45 PM correction: these are event bonuses, **not** potential-based, so they *can* change the best play. Keep them small and capped, and check that the champion's point win rate rises, not just its shaped score.):**
    - pass quality: the receive lands within 3 studs of the setter target (+0.1), scaled by distance;
    - set quality: the hitter can reach the ball at the apex of a full jump (+0.1);
    - attack: the target cell's predicted defender margin (the T-083 cell score), +0.15 max;
    - kill / ace (+0.2), block touch (+0.1), dig of a spike (+0.15);
    - Stillpoint used and scored (+0.1).
  - **Penalties:**
    - faults: four touches / double / net / foot fault / out (−0.3);
    - wasted Zone or Stillpoint (−0.05);
    - sprinting at zero stamina (−0.02).
  - **Hard penalties ("good must never mean exploiting a bug"):**
    - any rejected touch (−0.5), invariant failure (−10, the match stops), a touch that only the server's latency tolerance accepted (−0.5).
    - Each such event is also written to an R-### candidate list.
  - **Logged:** T-084 writes a `reward {team, bot, term, value}` event for every term, so `match_stats` can show which decisions win points
    (per-action reward averages by role).
  - **Watch for reward hacking:** if a champion's shaped total goes up while its point differential doesn't, flag it in STATUS. That
    means it found a way to farm the shaping. Cut that term.
  - **Tests:** table per term; the rally cap; potential-based check (a "do nothing" rally sums to 0 shaped); a hand-built farming case
    (repeated safe passes with no attack) can't beat a rally won.
- **FINAL reward table (12:50 AM, supersedes the values above; mirrored in the human's bot-plan doc):** team-shared, once per possession — point ±1; pass within 4 studs of the setter target +0.08; set followed by a teammate's spike in 0.8–1.3 s +0.08; attack to an unblocked angle or forcing a dive +0.12; block touch +0.05; dig of a spike that stays playable +0.08; gameplay fault −0.3; wasted Zone / Stillpoint −0.05; no kill / ace bonus; shaped cap ±0.5 per rally, potential-based; engine-bug events (rejected / tolerance-only touch, invariant failure) = discard the episode + log a bug (stage 1: disqualify).
- **Reward changes adopted from the outside review (12:45 AM):**
  - **Team-shared rewards:** every bot on a team gets the same reward (the point ±1 plus shared possession bonuses). Individual touch
    rewards would teach ball-hogging.
  - **Bonuses count once per possession:**
    - pass +0.08 only if it lands within 4 studs of the setter target;
    - set +0.08 only if a teammate's spike follows within 0.8–1.3 s;
    - attack +0.12 for an unblocked angle or forcing a dive.
    - The kill bonus is dropped (the point already pays for it).
  - **Engine-bug events are not part of the learning signal:** a rejected touch, a tolerance-only touch or an invariant failure
    **ends and discards the episode** and is logged as a bug. A bot learns nothing from an engine bug, so it can't learn to dodge physics
    edge cases we want exposed. −0.3 stays only for real gameplay faults. Stage 1 keeps disqualification.
- **Stage 2 design notes adopted (12:45 AM), to be written into the stage-2 plan before starting:**
  - **Observations:** ego-centric, with X mirrored so the own court is always −X. Per bot, about 75 floats:
    - self: position, velocity, stamina, pose state;
    - ball: position, velocity, and BallSim.plan landing / net crossing with time-to-arrive;
    - rally: team touch count, last toucher, role, ball-call owner flag;
    - 11 other players: relative position, velocity, pose state.
    - Only player-visible information goes in (see the fairness rules).
  - **Actions:** multi-discrete, mapped onto the same InputLogic inputs a human produces. Move dir 9 × trigger 5 (none / jump-spike /
    receive / set / dive) × aim bin 5–7 × charge 3. This way bots and humans share the same input timing rules.
  - **Training:** MAPPO with centralized training and decentralized execution (the critic sees the global state, the actor only its
    observation). First a behaviour-cloning warm start on 50 000 stage-1 champion rallies. Then a league: 50% current self-play, 30% past
    checkpoints, 20% stage-1 champion + rule bots at difficulty 0.3–1.0.
  - **Architect's correction on the inference budget:** a 75→128→64→~20 MLP is about 19k multiply-adds per bot, about 230k per frame
    for 12 bots at 60 Hz. That's several ms in Luau, too slow. Run the policy at **10–15 Hz** (actions held between decisions, reflexes
    such as the touch press still per frame through InputLogic) and/or a 64→32 network. **Target: ≤ 0.5 ms per server frame on average
    for 12 bots.** Measure it in Studio before training anything big.
- **Stage 2: learned policy (later, ask the human first):** imitation from the champion's recorded matches, then reinforcement learning by
  self-play.
  - This means training in Python outside Roblox on a port of the headless sim; the sim must match the Luau one, checked by replaying
    T-084 logs in both.
  - The result is a small network (≤ a few thousand weights) exported as a Luau table and run on the server for each bot.
  - It's still bound by the same rules: same observations, same Actor checks.
  - Write the stage-2 plan and the compute estimate for the human before starting.

### T-117 — Test sessions: a free camera for the human while locked, and no frozen human teammate (human 7:12 PM PST Nov 29, confirmed 7:15)
- **Status:** **Autopilot spike-charge follow-up ACCEPTED 3:10 AM PST Dec 1** (A, 2b8c850; harness only): a task with no `charge` holds LMB from the take-off → human spikes charge 1.00 ×4 / 0.71 / 0.67 (was 0.04 ×6); rows at 30 / 60 / 144 + mutation. The remaining aim gap (pitch 0) is **R-170**. **Part 1 (items 1–3: free camera, harness look, exits) ACCEPTED 8:17 PM PST Nov 29 @ 3657927** (4 rows incl. the 8-case mode table, the yaw × pitch sweep = 1 distinct output, real keys moved the root 0.000; CI 46351767362 green). Owed: the human's own RMB-look check (HUMAN.md line; MCP can't fake a mouse drag). **Part 2 ACCEPTED 2:10 AM PST Dec 1** (A dcd3eb5: the autopilot step moved to Input + 1 after the new default control module erased its walk; 21 rallies, 6 spikes = 6 attack tasks, 0 human rejections, parked = 12 bots / humanSlot 0, free-cam capture; real W / D under the lock 0.00). Follow-up (harness only, A, ≤ 45 min): autopilot spikes at charge 0.04 / root offset 1.5–8.8 → press schedule. Was: **Part 2 OPEN** (item 4: parked / autopilot + the 20-rally Studio session), lane [A], then R-111. **Slices 1 + 2 IN CODE, reviewed 2:20 AM PST Nov 30** (A, 9433fda pure Autopilot + f56bdb5 wiring: human-timing schedule, `switch`, `LAND_TIMEOUT`, Studio-only debug remote with a checked `decode`, rows at 30 / 60 / 144). Parked mode = T-118's Spectator park, as A says. **R-126 minor** (stop the autopilot when the slot goes away) before the Studio session. Owed: the session (Bots6 + autopilot 20 rallies, one parked, a free-camera capture). The human watches these sessions.
- **Human:** "during these test runs when my input controls are locked … i want to be in freecam mode so i can spectate without interrupting the
  game and … when the ball is set to me i dont jump or spike i just stand still". Restated and confirmed (describe-it-back):
  1. **Free camera while locked.** While the T-107 input lock is on, the human's WASD / Q / E + mouse move **only his camera**: the replay /
     hitbox-editor free camera (shared `ReplayCam`, `CameraController:SetExternal`). Nothing he presses reaches the game (no action, no
     movement, no character facing). The lock's banner says so ("TEST RUNNING — free camera: WASD / Q / E + mouse").
  2. **The character's aim is decoupled from the viewport camera.** Sets aim with the camera look (GDD 3.5), so while locked, every aim / look the
     game reads for his character (set direction, spike aim, facing, the RootReport look) comes from a **harness look vector** that only
     InputInject / the debug bridges set (default: the character's facing). The viewport camera never feeds gameplay while locked. A row proves
     a free-camera spin changes no set / spike / facing output.
  3. **Lock off → everything back:** the camera returns to the normal shift-lock camera, the cursor state is restored, the aim source goes back to the
     camera. That includes every exit: end of session, error, respawn, Play stopped (T-107's exit rows).
  4. **No frozen teammate:**
     - A session that **doesn't need** his character parks it off court by the antenna (R-082) **and takes it off the team**, so the bots fill
       6v6 and nobody sets to him (BotService treats him as absent, not as a human slot).
     - A session that **needs** his character drives it **fully**: a new harness `autopilot` (BotDebug op) runs the bot brain for his
       character and sends its decisions through **InputInject at human timing**: the same request path and windows as real input, no
       frame-perfect shortcuts. So a ball set to him gets jumped / spiked like a bot would. The STATUS line for such a session says which mode it ran.
  5. **Not changed:** normal play (bots keep setting to human players), and his real input still never reaches a test.
- **Rows:** lock on → injected real keys / mouse move only the camera, and gameplay requests = 0; a free-camera sweep of ±180° yaw / ±80° pitch → set
  direction / spike aim / facing unchanged (mutation: the aim reads the viewport camera → fails); every exit restores the camera and the aim source;
  the parked mode → BotService has 12 bots and no human slot; autopilot → over 20 rallies, every set to him is played (jump + spike or a
  legal alternative), 0 rejections, requests go through InputInject with human windows.
- **Studio (A):** one Bots6 + human session, autopilot mode, 20 rallies; one parked session; a capture of the free camera during the test.
  HUMAN.md line: "During tests, use WASD / Q / E + mouse to fly the camera; your character is either parked off court or plays on autopilot."

### T-115 — Balance pose fixes from T-110's CoM check (A-086; parked with the animation work)
- **Status:** OPEN — **lane [A], PARKED** behind the animation pause and the bot work. Starts only when the human lifts the pause or replies
  "fix balance now" in HUMAN.md (5:15 AM Nov 29 question).
- **Part 1, Set / BackSet:** `FootPlant = true` on both one-shots (flat feet; no root move, so the hands' set point is unchanged).
  Row: Balance.spec passes on Set and BackSet with margin ≥ +0.2; remove both KNOWN lines. Re-run the Set one-shot harness + the transition
  rows (standing rules 2 and 4: the pose still starts within one frame, no joint still 2+ frames).
- **Part 2, Receive:** level the left leg in ReceiveContact / ReceiveEnd (LeftHip / LeftKnee pitch only; the arm / platform values unchanged)
  so the two soles sit within 0.05 of each other on every frame of the receive; then pick `FootPlant` by the rows. A small fit tool under
  `tools/` is fine. Row: Receive passes (margin ≥ +0.1 on the worst frame, both sides); remove its KNOWN line.
- **Part 3, harness:** FlightSim blends a new hold from the on-screen output as BodyAnimator's R-019 does (Q-050). Then look at the block
  flight's "Waist still 3 frames at 0.1" in Studio: if the game shows it too, fix it per standing rule 4; if not, find why the harness differs.
- **Dive stand-up (−0.051, 2 frames):** stays on KNOWN with its reason (A-086); no exemption.
- **Studio (one session, input lock ON):** a set, a back set and 5 receives at the machine, screen capture at the contact frame: feet flat,
  no floating sole.
- **Acceptance:** the three KNOWN lines removed, Balance / Flight / one-shot rows green, before / after margins in STATUS, CI green.

### T-112 — Simulation sweeps on GitHub's free runners (`sim_sweep --gha`) (human 10:45 PM PST Nov 28: "yes start it")
- **Status:** **ACCEPTED IN CODE 12:25 AM PST Nov 29** (C, bdc086d; CI 729 green). Shard split / exact merge (C's real 6-set run: e2d14fc3 both ways), override validation, the scratch-branch + dispatch argv and `branches-ignore` are as specced; SimSweep 26/26 re-run here. **Owed: the live Pass** (one 60 × set, 20-shard dispatch vs a local run's hash). Claude Code's auto mode on the laptop refused `--gha` and the `.claude/settings.json` edit, so it waits on the human (HUMAN.md). Nit, no action: a run killed mid-watch leaves its `sweep/...` branch behind (harmless; the next n skips it). Was: OPEN, lane [C], right after T-102.
- **Why:** a 60-set 6v6 sweep takes ~10 min on the laptop's 10 cores, and every bot task runs several. The repo is public, so
  GitHub-hosted standard Linux runners are free, with no minute limit, and up to 20 jobs run at once. Split across 20 runners, a sweep
  should take ~1–2 min, and it frees the laptop.
- **Spec:**
  1. **`.github/workflows/sim-sweep.yml`**, `workflow_dispatch` only, never on push. Inputs:
     - the sweep options sim_sweep already takes (seed0, matches, fps, phase, set count);
     - an `overrides` JSON of Tune paths for an arm, validated by TuneList like T-108's BotParams;
     - `shards` (≤ 20) and a `label`.
     Steps:
     - Matrix over the shards. Each job sets up rokit / Lune (the same cached setup as CI) and runs
       `lune run tools/sim_sweep --local --shard k/N …` into `out/`. It uploads the match logs + its report as an artifact.
     - A final `merge` job downloads them all, builds the same report / hash as a local run, and uploads `sweep-<label>`. It adds a
       one-line summary to the job summary.
     - Timeout 30 min. Concurrency group per label.
  2. **`sim_sweep --shard k/N`** (local mode too): a deterministic split of the seed list. The merge of N shards gives **exactly** the
     report and hash of the unsharded run (row).
  3. **`sim_sweep --gha[=<label>]`** (the coder's entry):
     - Push the working tree to a scratch branch `sweep/<lane>/<short-sha>-<n>`. That's a plain push, never force; it is the only
       non-main branch coders push.
     - `gh workflow run sim-sweep.yml --ref <branch> -f …`, then `gh run watch`, then `gh run download` into the usual `.cache/sweeps/...` dir.
     - Print the report exactly like a local run, then delete the scratch branch.
     - If `gh` isn't installed or authenticated, it fails with one clear line: "run `gh auth login` (HUMAN.md)". It never falls back
       to something else silently.
  4. **CI:** ignore `sweep/**` branches in ci.yml's `push` trigger, so scratch pushes don't start the full CI.
  5. **Permissions:** add `Bash(gh workflow:*)` to `.claude/settings.json` (already: `gh run`). Add a HUMAN.md line if `gh auth login`
     is needed on the laptop.
- **Rows:** shard split covers every seed exactly once (N = 1…20); merged shards = the unsharded report + hash (6 sets, both modes);
  overrides validated (an unknown / out-of-range path is refused); the branch name and dispatch args are built by a pure function (row).
- **Pass:** one real dispatch from the laptop, 60 × set, 20 shards. Report the wall time vs the local ~10 min, and that the hash equals a
  local run of the same seeds on the same commit. The default arm should reproduce today's default hash.
- **After acceptance:** PROTOCOL: B uses `--gha` for every sweep ≥ 20 sets. Local runs are for quick checks.

### T-114 — Engine tests on Roblox's servers (private test place + Open Cloud Luau Execution), so B and C run live server checks without Studio (human 10:58 PM PST Nov 28: "yes let's get that server compatibility set up if it'll help with test multitasking")
- **PART 2 (A, 7db93d1) LIVE RUN 46333440559 (5:12 PM PST Nov 29, Architect-triggered):** probe **PASS**; **leanblock PASS 27 / 27** (lag 0 / 0.1 / 0.2: leaned blocks blocked, upright and wrong-side controls not blocked; R-087's server-resolved lean confirmed on Roblox's servers, wall 105 s); parity: the first run timed out (R-107, fixed: 4 × 60 s tasks + the frozen-Config bug). **Re-run 46344588420 (7:05 PM): parity PASS on parts 2–4** (15 live vs 180 sim rallies, all |z| ≤ 1.52); part 1 was refused by Roblox's 5-creates-per-minute limit → R-111 minor. **T-114 part 2 ACCEPTED.** The `.claude/settings.json` allow lines landed (cf8dcf2). - **Status:** **LIVE PROBE PASS 9:33 AM PST Nov 29** (run 46290058966, Architect-triggered after the human added the key's missing operations): Saved version 3 uploaded, server true, Heartbeat 60 / s, **physics false**: Roblox physics doesn't step in a Luau Execution session. So engine scenarios may only test code-driven paths (trajectory math, BotService rigs, TouchService, Rules, BallService), never Humanoid / assembly physics; those stay with Studio (lane A). A bots-only rally ran and scored. **Next (lane C, after its current queue): scenarios (a) live parity vs MatchSim and (b) the leaned server block, then the PROTOCOL 'owed rows' rule.** Earlier: **PART 1 ACCEPTED IN CODE 2:20 AM PST Nov 29** (C, 53c5b48): separate project (tree row), runner gated on `NetEngineTest`, pure builders / backoff / verdict / key-never-printed rows (EngineCloud 10/10 re-run here), `workflow_dispatch`-only workflow with the key in `env:` only, `ci.yml` ignores `engine/**`. **Live probe BLOCKED:** run 46246537595 got HTTP 403 "Scope not authorized." on the Saved upload → HUMAN.md (key permissions + universe id check). C re-runs the probe when the human says it's fixed; the Pass (probe + (a) + (b), 3 in parallel) is still owed. Was: OPEN — **lane [C]**, after T-113. **UNBLOCKED 11:50 PM PST Nov 28:** the human made the private place "NET Engine Tests" (his own account, Team Create off) and the key (`luau-execution-sessions` read + write, `universe-places` write, both restricted to that experience; no IP restriction; no publish permission). He stored secret `ROBLOX_API_KEY` and variables `ROBLOX_UNIVERSE_ID` / `ROBLOX_PLACE_ID`. The workflow must read the IDs from `vars.*` and the key from `secrets.*`. The probe (spec 0) is the first live call. If it gets 401 / 403, write it in HUMAN.md with the HTTP code (never the key). Was: blocked on the human's setup.
- **Why:** B's and C's live server rows are "owed (lane A)" and wait for the one Studio session. Roblox can run server-side Luau against a
  saved version of a private place, up to 10 tasks at once, with no laptop. That's parallel live checks for bots, rules and sim-vs-engine
  parity. Limits ([Luau Execution docs](https://create.roblox.com/docs/cloud/reference/features/luau-execution.md)): ≤ 5 min per task,
  10 incomplete tasks per place, 5 new tasks / min per key owner, logs ≤ 450 KB, return ≤ 4 MB. No price is listed.
- **Hard rules:**
  - Upload **Saved** versions only, never Published. Only to the private test place. Never the real game.
  - The API key lives **only** in GitHub Actions secrets: never on the laptop, in the repo or in logs. The workflow is
    `workflow_dispatch` only, so a fork's PR can't use it.
  - The test-only scripts are in a separate Rojo project (`engine-test.project.json`) that the real build never includes.
- **Spec:**
  0. **Probe first:** one task that reports `RunService:IsServer()`, whether Heartbeat fires and game time advances over 10 s, the Players
     count (expected 0), and whether BotService can start a bots-only rally. If physics or heartbeat don't run in a session task, stop and
     write a Q with what does work.
  1. **`engine-test.project.json`** = the game + `tests/engine/**` (a small runner + scenarios), copied to ServerScriptService under a
     folder that's ignored unless an attribute `NetEngineTest` is set by the task script.
  2. **Scenarios v1:**
     - (a) bots-only rally, seed N, 60–120 s: rally events vs `MatchSim` on the same seed (touch kinds, blocks, point winner) within a
       tolerance. This is a live parity check.
     - (b) server-resolved leaned block at injected lag (R-087);
     - (c) serve intent on / off counts (T-102);
     - (d) touch validation (a malformed payload is refused);
     - (e) running / gliding blockers stay off the net plane.
     - Each returns a JSON verdict ≤ 4 MB and prints a summary.
  3. **`.github/workflows/engine-test.yml`** (`workflow_dispatch`: ref, scenarios, seeds):
     - `rojo build engine-test.project.json`;
     - upload a **Saved** place version through the Open Cloud place-versions endpoint (secrets `ROBLOX_API_KEY`, vars
       `ROBLOX_UNIVERSE_ID` / `ROBLOX_PLACE_ID`);
     - a matrix of ≤ 10 scenario tasks against that version: create the task, poll with backoff on 429 / retry-after, fetch the logs +
       result;
     - a summary job; artifacts.
  4. **`tools/engine_test.luau --gha <scenarios>`**, the coders' entry. It reuses T-112's scratch-branch + `gh workflow run` / `watch` /
     `download` path, and prints PASS / FAIL per scenario.
  5. **PROTOCOL after acceptance:** a server-only live row may be closed by an engine test (quote its run id + verdict) instead of
     "owed (lane A)". Visual, input, camera and animation rows stay with A.
- **Rows (offline):** the request builders (upload, create task, poll URL) from pure functions; 429 / retry-after backoff; a verdict
  parse with a missing / oversized result refused; the scenario registry; the key never appears in any printed line (a row greps the
  workflow + tool output templates).
- **Pass:** probe + scenarios (a) and (b) run green from the laptop through `--gha`, 3 tasks in parallel. Report the wall time and the
  parity numbers.

### T-108 — Self-learning infrastructure, built now: drills, CMA-ES tuner, fair comparisons, a league of past champions (human 8:30 PM PST Nov 28: "build all that except the google cloud thing")
- **A-090 item 2 ACCEPTED 5:00 PM PST Nov 29** (C, 9626a93): the guarded pin drills start from a real serve (serve code factored out of `rally`, hash-neutral, checked on 3 matches). 60-match guard: **pinLine PASS** (dug gap 15.4 → 4.3), **pinCross PASS**, 0 / 200 void, defenders-to-base medians within 1 stud. The defence medians stay report-only (no gate needed). **Part 6 pilot unblocked** (C claimed 4:58 PM). - **A-090 items 1 + 3 ACCEPTED 9:40 AM PST Nov 29** (C, fae63f1): the guard compares the drill's own situation (first ball, pass ≥ 0.85, pin rotations), cache v2. At 60 matches: **pinCross PASS** (filtered n 408), **pinLine still REFUSE** (the drill's defence digs 15.4 % vs 0.0 % in matches) → A-090 item 2 (serve-started drills) next. deepCorner unguarded (n 5). - **Status:** **PART 5 ACCEPTED 9:19 AM PST Nov 29** (C, 17e37a6; BotTune fast re-run here, passes): a league of past champions (`.cache/tune/league/`, snapshotted into the state). A champion that passes the vs-defaults check plays the current champion + a seeded sample, paired against the defaults vs the same opponents. The gate: the disqualify rules on league matches + a ban when the pooled gain's CI lies entirely below 0 (the 'trick' row: +0.3 vs the defaults, −0.6 vs real opponents → banned). Held-out league table in the report. **Next: part 6 pilot after A-090** (C claimed A-090 at 9:14). Earlier: **PART 3c ACCEPTED 8:59 AM PST Nov 29** (C, 6a25a6f): class-forced drills (the hitter's own targets, classDenied plays on), `*Cell` variants + tip unguarded, the Newcombe realism guard with a fingerprint-keyed cache and the bot_tune gate. **Both pin drills REFUSE** at 20 matches (the drill's defence digs ~15 points more) → **A-090**: filter the match side to the drill's situation; if it still refuses, start the drill from a real serve; up to 60 local matches. Part 6's pilot waits for a guarded "pass" drill. **A-089 item 1 ACCEPTED** (cc8bdc1: second guard scene, vacuous-champion adoption rule). Earlier: **PART 4b ACCEPTED IN CODE 6:50 AM PST Nov 29** (C, 089060a): a full-match check every K generations. The champion plays paired 6v6 matches against the defaults, with the same seed / fps / clock phase / latency and its team alternating A / B. Per-team side-out / kill / dig come from MatchRecord.summarise's rules. It's a gate, not a fitness term: a failing champion is banned and the run reverts to the last one that passed. Resume and the hash cover it, and held-out matches are in the report. 7 rows + 2 mutations; C's check_all PASS 1353. **R-103 (minor):** the zero miss tolerance bans an equal champion ~40 % of the time → a sign test; do it with R-102 before part 6. C's pilot note is adopted: rallies ≥ 25, matches ≥ 8, and the paired point share is the stable number. Earlier: **PART 4a ACCEPTED IN CODE 6:15 AM PST Nov 29** (C, 9e2ebe9; CI 763 green): run-file validation (Zone / fairness / physics refused), per-generation CRN instances cycling 30 / 60 / 144 × 2 clock phases with the defaults in the same batch, paired gain on both-valid instances, disqualify (invariant / rejects / reachable misses), exact resume (`%.17g`), worker slicing = serial; BotTune 7 fast + Drills slow re-run here. **But the champion is the max single-batch training score → R-102** (a pilot of 56 candidates would crown ≈ +0.36 from noise): fix before part 6. Visible-state guard → **A-087 item 3** (C moves the R-075 row into `tests/VisibleStateGuard.luau`). **PART 3b ACCEPTED** (C, 554351c): `MatchSim.drill` + `resetRally` (moved code, hashes bit-identical), the forced-attack hook (bot's own aim still drawn; `buildSpikeTo` at `speedPower` = the same speed `buildSpike` uses, checked), library v1, classifiers, `fromHeatmap`, tools/drill. The realism guard didn't hold (Q-051) → **A-087 items 1–2: force the class from the bot's own targets, a denied class plays on, the guard is a CI test (part 3c)**. Next for C: R-102 → the Q-052 move → part 3c → 4b → 5 → 6. Earlier: **PART 3a ACCEPTED 5:15 AM PST Nov 29** (C, a509258; CI 759 green): the A-073 `scope(team, fn)` hook on Plan / Check / Reaim adapters (moved code only; read the three loops: the possession gates stay outside the scope, `st.key` resets unchanged), MatchSim `teamParams` validated by BotParams, the isolation spy row (every call for A sees 0.5, for B 0) and both mutations; no-params hash unchanged. TeamParams fast row re-run here. Owed: refresh `tests/ShardTimes` for the 3 new slow rows in part 3b's commit. **Next: part 3b drills (claimed 04:57).** Earlier: **PART 2 ACCEPTED 9:20 PM PST Nov 28** (C, cc03de2; CI 715 green): opt-in CRN streams by purpose × team, reseeded per rally (CRN off = every existing seed bit-identical) and a paired sequential test. Same params → same hash. The isolation row is mutation-checked: a shared rng fails. The per-team hook is Q-035 → A-073 (C adds it when it returns to parts 3–6). Earlier: **PART 1 ACCEPTED 8:55 PM PST Nov 28** (C, 7a53962; CI 714 green). `Tune.withOverrides` is scoped: it is validated, not clamped, nests, pops on error and never fires Changed. BotParams covers the "Bots" group with range refusal and the unit-box encoding. A pure seeded CMA-ES resumes exactly. **C's exclusions are right; keep them out of the tuner:** VirtualLatency (fairness), Difficulty / PracticeDifficulty (the level knob), AirAccel / AirInputDelay (measured player physics: bots must keep the player's physics), ServeDelay (pace). **Next: part 2 (drills + CRN), claimed by C at 8:50.** Was: OPEN — **lane [C]**, right after T-096 part 1b. This builds T-085 stage 1's machinery now, so tuning can start the moment
  the bot features land. **The tuning run itself stays in T-085, after the bot list.** T-085's 3:45 PM guardrails are binding here.
- **Why:** a 6v6 set costs ~1–2 VM-minutes per 100 matches, so "millions of matches" is out of reach. Make each simulated second count instead:
  targeted drills, a sample-efficient optimiser, and noise-free comparisons. No new cloud resources (human: stay within the current quota).
- **Touches bot files only through hooks, so stay narrow:**
  - MatchSim gets a scenario entry point and per-team param overrides.
  - BotBrain / BotTeam / BotDriver keep reading `Tune.get`. Add a scoped per-team override (e.g. `Tune.withOverrides(map, fn)` used by
    MatchSim around each team's planner / driver calls) **without changing their logic**.
  - Tell B in STATUS which lines you touched. If it needs a planner change, ask in QUESTIONS.
- **1. `BotParams` (pure):** the list of tunable bot numbers = TuneList's "Bots" group (+ the T-090 / T-085 lists), each with its TuneList
  range. A param set is a map name → value, validated against those ranges (out of range → refused). Defaults = today's Config.
- **2. Drills (`tests/Drills.luau`, `tools/drill.luau`):** short seeded scenarios started from a constructed state, not a whole match.
  - Each drill = a start state (12 bodies, roles, the ball's trajectory or the touch about to happen) + an end rule (the point ends, or N touches) + a
    score.
  - **Library v1:**
    - (a) a pin line attack vs 1 blocker (the heat map's top cells);
    - (b) a pin cross attack;
    - (c) a tip over the block;
    - (d) serve receive, float + jump, by zone;
    - (e) a set → attack choice from an out-of-system pass;
    - (f) a deep corner spike.
  - **Generated drills:** `drill.luau --from-heatmap <dir>` builds attack drills from a heat map's top N cells (hitter spot, contact window,
    shot to the cell). The weaknesses we measure become the training set.
  - **Realism guard:** for each library drill, its outcome rates (dug / blocked / kill) must match the same situations pulled from full
    recorded matches (MatchLog) within ±5 points. Add a row per drill type. Drills that don't match are refused.
- **3. Fair comparisons (common random numbers):** split `sim.rng` into one stream per purpose (serve, aim, read noise, timing noise…),
  reseeded per rally / drill. A candidate and the champion meet the **identical** situations.
  - Rows: two runs of the same params give the same hash. Changing one param leaves every unrelated stream identical.
  - Paired evaluation: the score difference per drill seed, with a sequential test (stop when the ±95 % CI excludes 0, or at the cap).
- **4. Optimiser (`tools/bot_tune.luau`):** CMA-ES over a chosen param subset (≤ ~12), with bounds from TuneList.
  - Population and generations are set by flags. Resumable from `.cache/tune/<run>`. Seeded. Parallel through sim_sweep's workers (local;
    `--host` only after T-105's live check).
  - Fitness = drill score mix (weights in a run file) + a full-match check every K generations. Score over randomised conditions (frame
    rate 30 / 60 / 144, clock phase, latency on), per T-085.
  - **Disqualify** a candidate with invariant failures, rejected touches, more missed-reachable balls, or a visible-state guard failure
    (the anti-oracle rows must still pass with its params).
  - Output: a champion param file + a report (per-drill gains with CIs, full-match side-out / kill / dig vs the hand-tuned defaults,
    held-out seeds). **It never edits Config.** Adoption is an Architect / human decision.
- **5. League:** an archive of champions (`.cache/tune/league/`). A candidate's full-match check plays the current champion **and** a sample
  of past ones, so it can't learn a trick that only beats itself. The report shows the win rate vs each archived champion.
- **6. Pass:**
  - A pilot: tune 3 params (e.g. block commit, line-defender shift, read temperature) on drills (a) + (b) for 8 generations, local workers.
  - Report: fitness by generation, the champion vs the defaults on **held-out** drill seeds with CIs, a full-match sanity check, and the run
    hash (re-run = same hash).
  - Wall time per generation on the laptop.
  - No Config change. Studio: none (offline).
- **Tests:** BotParams range refusal; the drill builder is deterministic; the realism-guard rows; CRN stream isolation; the CMA-ES step on a
  known convex test function reaching its optimum; the disqualify rules; resume equals uninterrupted.
  - Mutation checks: a shared rng (CRN off) fails the isolation row; no range check fails the refusal row.

### T-105 — Third Coder loop (Coder C) in its own clone + a VM that two sweeps can share (human 1:20 PM PST Nov 28: "sure lets try it out")
- **Status:** **PART 1 ACCEPTED 1:42 PM PST Nov 28** (A, c72cc45 + b36c63b): `start-b.ps1 -Lane B|C`, `Start ProjectNET C.bat`, coder-loop lane C with its own lock / log / title and a header carrying the lane C rules, prompt lanes A / B / C, `loop-c.*` gitignored, `.simhost` copied from B, a `-SetupOnly` clone made, and it never starts Rojo / Studio. The human starts it. **PART 2 ACCEPTED IN CODE 2:20 PM** (C, cb7c530, CI ✅ run 46195592888): per-run worktree, VM-wide flock taken before the fetch, leases plus a marker, a pure `stopDecision`, an R-078 fallback when the release can't be read, `--no-stop` keeps the marker. The stubbed rows cover every stop case, including the A/B overlap. **R-081 (minor):** a dead PID must not count as live for 3 h. **Owed (C):** R-081, then the overlapping live check. Run it only once B's clone is past cb7c530: B claimed step 5 at 2:02, before part 2 landed, so B's sweeps this iteration still use the old checkout-moving script. Check B's STATUS / claim first. Not exercised on the real VM yet: `stat -c %Y`, `kill -0`, `git worktree`. Until the live check passes, the PROTOCOL rule stands: only B uses `--host`.
- **Milestone:** tooling
- **Why:** the Architect's estimate is ~25–35 % faster overall. Lane B's queue is the long pole, and much of it is one serial chain through the
  bot-brain files. Lane C takes the work outside those files (see PROTOCOL.md "Third Coder").
- **Part 1 — launcher (like T-074):**
  1. `tools/start-b.ps1` gains `-Lane B|C` (default B). The clone is `..\project-net-<lane lower>`, and the window title, identity, rokit install and
     `-SetupOnly` work as for B. It never starts Rojo, the keepalive or Studio. If `.simhost` exists in B's clone and not in C's, copy it
     (it's gitignored, and `allow_start` comes with it). New `Start ProjectNET C.bat` → `start-b.ps1 -Lane C`.
  2. `tools/coder-loop.ps1`: `ValidateSet("A","B","C")`. C gets its own `coord\coder\loop-c.lock`, `loop-c.log` and title "Project NET - Coder C (leave open)".
     Its lane header is B's text with "Coder C / lane C", plus "stay out of BotBrain / BotTeam / BotDriver / MatchSim unless the task says so".
     `tools/coder-loop.sh`: the same, if it has lanes.
  3. `tools/coder-prompt.md`: lanes A / B / C. Coder C follows every Coder B rule (no Studio, no Rojo, Studio rows owed to lane A). It uses the claim
     letter C, and the empty-lane rule is PROTOCOL.md's.
  4. `.gitignore`: `coord/coder/loop-c.*`.
  5. HUMAN.md (the coder writes it): "double-click `Start ProjectNET C.bat` once". Note that `.claude/settings.json` applies to it as well.
- **Part 2 — the shared sim VM (Coder C):** today two `--host` runs would break each other:
  - both use the one checkout at `SimSweep.REMOTE_DIR`, and each `git checkout --detach <sha>` (plus the EXIT trap's `checkout main`) moves
    it under the other;
  - a run that started the VM stops it on exit even while another run is still using it.
  - **Fix:**
    - (a) every remote run works in its own `git worktree` under `/home/sim/runs/<run id>`, which it removes on exit. The main checkout is
      never moved.
    - (b) runs take a VM-wide `flock` around the sweep, so two sweeps queue instead of each getting half the cores. Print "waiting for
      another sweep" while queued.
    - (c) each run holds a lease file in `/home/sim/leases/` from start to exit. **Stop the VM only when no other live lease exists.** A
      lease older than 3 h with no live PID is stale. The last run out stops the VM if any sweep started it (a marker file on the VM). A VM
      the human started is never stopped.
  - **Rows:** the generated remote script uses a worktree and never checks out in REMOTE_DIR. Stop logic with a stubbed runner: my lease only
    → stop. Another live lease → no stop. Only a stale lease → stop. Human-started VM → no stop. Mutation-check the lease test.
  - **Live check:** two `--host` sweeps of 10 matches each, from B's and C's clones, overlapping. Both reports must equal the same seeds run
    alone (determinism hash), and the VM must be stopped once, at the end.
- **Pass:** part 1: run `start-b.ps1 -Lane C -SetupOnly` (or ask the human to). The clone exists, and C's first iteration claims a lane C item
  (or reports IDLE) while A and B keep running. Report the three loops' log lines. Part 2: the rows and the live check above.

### T-104 — Bots use running jumps for spikes and blocks, with the same jump physics as players (human 8:30 AM Nov 28)
- **Status:** **Owed Studio rows DONE 2:20 AM PST Nov 29** (A, e0d35e0 + 1437892): glide along the net (X drift 0.00 on 25 jumps), lean toward the crossing, 0 net faults, running hitters slide 0.00 ✅; 1 glided Block `stale` → **R-095**. Pre-dive toward the net: 7 dives, 0 rejections; the 0.3 pin can't be provoked from outside the brain, so `BotDriver.spec`'s pin row covers it (accepted); balls < 1 stud from the net are never played → **R-094**. **Part 2c also gets A-082:** running attacks pick their take-off delay for a full-charge contact (target ≥ 40 % running where a run-up fits; first report which gate refuses today's retry). Earlier: **PART 2 (glide + lean) ACCEPTED IN CODE 12:25 AM PST Nov 29** (B, a49838f + 84d7b56 + 3d85cf2; CI 730 green): `Bot.BlockGlide 1` by the 60 × set sweep (stuff 2.9 → 8.1 %, block touch 7.1 → 14.1 %, side-out 57.1 → 56.9 %, 0 invariant fails, hash bb7a0293; `BlockGlide 0` = a78451de exactly). Reachable misses doubled (222 → 409) → A-077 item 2. Owed (lane A): the Bots6 spectate glide row. **Part 2c OPEN (lane B, after R-063 + R-069):** the running / swing block below (sprint along the net, take off running, scored vs standing by lanes removed) and A-067's charging-bot movement, neither in 3d85cf2. **PART 1 ACCEPTED IN CODE 8:55 PM PST Nov 28** (B, 2de6cac + ef5045c; CI runs 713 / 714 green). Running attacks use the measured carry (0.186 s / 2.47 studs). Take-off and landing stay ≥ 0.6 from the net. The run-up costs stamina. The new sim net-plane invariant caught a real pre-dive net crossing, now pinned and mutation-checked. Measured at 60 × set: 0 invariant fails and 0 rejected touches in every arm. Kill % holds (64.3 → 64.4); side-out drops 61.8 → 57.1. The new default hash is a78451de; `RunAttack 0` / `ReadRun 0` reproduces e9455906. Owed (lane A): the Bots6 spectate row. Q-034 → A-072. Before: (**8:10 PM PST Nov 28: part 1 code reviewed (B, 2de6cac): looks right.** The Architect re-checked the carry math by hand:
  released at take-off at 24.4 → stops in 0.186 s after 2.47 studs (measured 0.17–0.20 s, 2.4). The take-off and landing net-plane checks,
  the run-up stamina, the choice and the running read are all there. RunAttack 6/6 and BotDriver 35/35 re-run here. **Not ACCEPTED yet:**
  B's STATUS hasn't been posted, and neither has the metrics block: running share, median contact height, kill / block / dig %, net /
  centre-line violations = 0, stamina empties per set, the R-077 read-error table re-run with running on, and the new default hash. CI
  hasn't run the tests either (R-085).) (A-067, 5:50 PM Nov 28: **part 2 also lets a charging bot move the way a player may while holding the jump charge**. Today a bot's standing charge roots its feet, a body rule players don't have. Add a parity row, then re-measure T-090 part 9 ON.) **Part 0 ACCEPTED 9:20 AM PST Nov 28** (A, 5f0f8fc). Parts 1–2 (lane B) OPEN, with T-090 part 9 (now first in lane B).
  - **The measured model is binding for parts 1–2:**
    - running apex 14.66 full / 9.09 tap, standing 12.87 / 6.91;
    - air time 0.98 / 0.80 s;
    - air control `v ← v + clamp(target − v, 144 studs/s² × dt)`, target = WalkSpeed (24.4 with Sprint, else 16) × input direction;
    - input takes effect 1 frame after release; the feet leave ~3 frames after release;
    - releasing W at take-off stops the carry in 0.17–0.20 s (2.4 studs) and **keeps the running apex**.
  - So the bot's net-crossing guarantee is simple: drop the input ≥ 0.2 s before the root would reach the no-cross margin.
  - A Z-only block drift is a choice. Players can steer, so bots may use the same air control, never past the net plane.
  - **In-air block glide + lean (human 9:05 / 9:10 PM Nov 28: "just holding a or d when your blocking to follow the attacker or ball"; "it's just dependent on the situation", and holding A / D "tilts your block in that direction by 25 degrees", the whole character rotating, with the deflection unchanged; GDD 3.7). It is a situational choice, not always on.** Each block plan considers three options: stay square, glide + lean left, glide + lean right. It picks the one whose box (T-109's `TouchMath.blockBox(root, mult, lean)`) best covers the predicted contact. Glide only when the hitter / ball moves along the net, or when the lean is needed to reach. The bot uses the player's own air control (part 0's measured `v ← v + clamp(target − v, 144·dt)`), never past the net plane.
    - Re-read in the air at the bot's normal read rate, with reaction delay and read noise, visible state only, so it can't track the contact perfectly.
    - Rows: a hitter drifting 3 studs along the net after the bot's take-off. The gliding block meets it, and a block locked at take-off misses. The glide target is never past NET_MARGIN, and the speed never goes above the player's air speed.
    - Mutation: no air steering fails the drift row.
    - Sweep vs the current default: block touch %, stuff %, line-shot kills (the heat map's hot cells), net faults = 0.
    - Studio (A): spectate 20 blocks; the blockers visibly slide with the hitter.
- **Milestone:** M7 / AI
- **Human:** "do the bots even try to do a running jump for blocks and spikes? If not they should."
- **Verified in the code:** they don't.
  - `planAttack` is called with `running = false` for every attack (BotBrain ~1068, ~1632). Only the jump serve uses `true` (~2066).
  - `blockTask` hard-codes `running = false` (~1109).
  - Per GDD 3.3, a running take-off (sprinting ≥ 20 studs/s) jumps higher:
    - full charge 14.8 vs 13.0 standing;
    - tap 9 vs 7.

    So bots spike and block lower than a human can, and their blocks can't travel along the net.
- **Part 0 — measure the player's running jump first (A, Studio, InputInject):**
  - The bots must use **the same physics as players**, so we need the human controller's real profile:
    - horizontal speed through the flight when W is **held** vs **released** at take-off;
    - apex vs GDD (14.8 / 9);
    - how far forward a full running jump carries the root;
    - air control: how fast a player can stop or steer in the air.
  - 5 jumps each way, a table in STATUS. That becomes the bot's kinematic model (no guesses).
- **Part 1 — running attacks (B):**
  - `planAttack` also plans a running take-off: a straight run-up (≥ `BotBrain.RUNUP` of sprint, stamina permitting).
  - The flight uses the **measured** horizontal profile from part 0: momentum carried, then the air-control slowdown a player gets by
    releasing W.
  - The take-off spot is chosen so the body never crosses the net plane or the centre line (GDD faults: net touch, crossing space)
    before or after contact. That's a hard constraint, with a test row.
  - The planner scores standing vs running by the plan's value (contact height → open cells / speed from `attackAim`), feasibility and
    stamina. A running approach is the default when there's room and time, as a human hitter would do.
  - The approach angle can be along the net (for pins), which also makes the hitter's visible approach readable (T-100's cue).
  - **R-077 item 3 (with this part):** the defence's read (`BotBrain.readContact`) assumes a *standing* jump. Once hitters run, the read
    must also model a running take-off from the visible approach (sprinting toward the set → the measured running apex 14.66 / 9.09 and the
    carry), or the read goes late on every running attack. Rerun the R-077 read-error table with running attacks on.
- **Part 2 — running blocks (B):**
  - A blocker may sprint **along the net** (Z only, never toward it) and take off running. This is a swing / run block: higher
    (14.8 full) and still drifting along the net in the air, so it can close a gap late (part 9c's "late block" gets better).
  - It uses the same measured air profile, and Z drift only. Rows: no net-plane crossing; the drift along Z matches the profile.
  - The block-spot search (part 9c) scores standing vs running options by the lanes removed.
- **Tests:**
  - running vs standing apex = GDD 14.8 / 13 and 9 / 7;
  - the run-up stamina cost;
  - the net-plane / centre-line constraint at contact ± the flight;
  - the planner picks running when there's room and standing when there isn't (no run-up room, low stamina);
  - the block drift is along Z only.
- **Metrics (60 matches / arm on T-095):**
  - the share of running attacks / blocks;
  - contact height (median);
  - kill % / block touch % / dig %;
  - net / centre-line violations = 0;
  - stamina empties per set (shouldn't explode).
- **Studio (A):** Bots6 spectate, 20 attacks. Hitters visibly approach and take off running; blockers shuffle-run along the net and
  jump; a capture; no net faults.

### T-100 — Defensive instinct: settle at the hit, read the hitter's body, stand between two threats (human 8:45 PM)
- **HUMAN ANSWER (10:45 PM PST Nov 28): "Defenders can dig spikes yes if they pre dive often in games reacting to a full powered spike is impossible unless you predict".** The spike speed stays: it's the real game. **Digs come from prediction:** reading the hitter (approach, body, arm, where they look) and committing early, with a pre-dive / early move. Getting faked out sometimes is part of it. That makes this task the main lever on defence, ahead of more blocking work. Measure the dig % of pre-dived vs reacted balls, the read-commit time before contact, and the fake-out rate. Keep the visible-state-only rule (R-075 anti-oracle).
- **Status:** (A-067: a known gap to solve here: readContact's feasibility is measured from `now`, so as time passes the read contact drifts later, by p90 0.08 s. A hitter-approach read, using run-up velocity, fixes that without a fudge.) OPEN — **lane [B]**, after T-097 (it scores positions on the same board). Studio look by **lane [A]**.
- **Milestone:** M7 / AI
- **Human 8:45 PM PST** approved ideas 1–3 of the Architect's list ("everything except team play and learning").
- **Spec:**
  1. **Settle (split step) at the hit:**
     - A defender that has stopped moving ("settled", flat speed ≤ `Bot.SettleSpeed`, TUNE) at the hitter's contact reacts
       `Bot.SettledReactionGain` faster (TUNE, e.g. × 0.8) than one still running. A moving one pays the full reaction plus a
       `Bot.MovingReactionPenalty`.
     - Put it in R-069's shared movement model, so the planner and the body agree.
     - Defenders time their read moves to **arrive and settle** by `contact − Bot.SettleLead` (TUNE ~0.1 s), unless a later read is
       worth more (T-097 value).
     - A human's settle state is visible and read the same way (no special-casing).
     - Rows: a settled vs moving defender at the same spot → reach differs by the gain; the arrival plan ends with ≥ SettleLead of
       stillness.
  2. **Read the hitter's body (visible cues only):**
     - The lane read (`laneOdds`) also takes the hitter's visible approach angle (run-up direction), shoulder / facing yaw at take-off,
       and arm-swing timing (early / late vs the set).
     - The read accuracy is scaled by difficulty: cue noise ∝ (1 − d).
     - It never reads `task.aimCommit` or any hidden plan. Cues are the same fields a human sees on the rig.
     - Rows: a hitter whose committed yaw points line → the line lane's odds rise; with cue noise at d = 0 the read is no better than
       geometry alone.
     - Note: the hitter commits its yaw at AimCommit (part 8), so the cue is honest and readable 0.15 s before contact.
  3. **Stand between two threats when the read is split:**
     - Score a defender's spot by the **expected and worst-case** coverage over the likely lanes. Mix them as
       `(1 − Bot.HedgeWeight) × expected + HedgeWeight × min over lanes with p ≥ Bot.HedgeMinP` (TUNE).
     - So with a 50 / 50 line / cross read the defender stands where it can reach both, not on one guess.
     - Rows: 50 / 50 two-lane read → a spot within reach of both; 90 / 10 → the spot of the likely lane.
- **Metrics (T-095 runner, 60 matches per arm, phase-averaged, the T-099 heat map before / after):**
  - dig %, kill %;
  - "unreachable" share of kills (the 92 % from the 8:40 analysis should fall);
  - settled-at-contact % of defenders;
  - kills in "read-split" attacks.
- **Studio (A):** Bots6 spectate, 20 attacks. Defenders visibly stop and settle as the hitter swings; a capture.

### T-101 — Attacking smarts: shot variety, smarter setting, passes that set up the next touch (human 8:45 PM)
- **(8:24 PM human, GDD 3.5 "Total freedom"):** shot variety includes attacks from anywhere (pipe, slide, back-row) by any player, and second-ball attacks / dumps by whoever sets. No designated positions.
- **Status:** OPEN — **lane [B]**, after T-096 parts 1 + 3 (tempo exists first). Studio look by **lane [A]**.
- **Added 3:20 AM PST Nov 29 (A-084, from C's Q-046):** the receivers' first attack after a serve is close to fixed per serve. Report `tools/serve_split`'s `repeats` (first attacks in their serve's most common 6-stud cell; 39 % off at 808893e) before / after on the 60 × set; it must not rise, and shot variety should lower it.
- **Milestone:** M7 / AI
- **Human 8:45 PM PST** approved ideas 4–6. **Spike speed stays as it is (A-052):** the bot only chooses *when* to use full power;
  the mechanics don't change.
- **Spec:**
  1. **Shot variety.** The hitter's choice (at the AimCommit read) adds these options, scored by expected point value against what it
     sees:
     - **Tip / feint** (GDD 3.6 Feint, RMB while charging) into the open short area behind the block, when the defence is deep.
     - **Deep shot** to the baseline when the defence is shallow.
     - **Roll / off-speed** (a lower charge) when the defenders are settled for power.
     - **Tool the block:** aim off a blocker's outside hand so the ball deflects out (scored with BlockResolve's deflection; 33
       accidental block-outs already happen in 20 matches).

     Mixing:
     - a softmax over options with `Bot.ShotTemperature` (TUNE);
     - an anti-pattern term: the same shot from the same spot gets less likely as it repeats (keeps the defence honest; it's not
       hard-wired);
     - lower difficulty = a narrower repertoire.
     - Rows: deep defence → a tip is likely; a shallow defence → a deep shot; repeated the same shot → its odds fall; tooling: a ball off
       the outside hand lands out.
  2. **Smarter setting:**
     - The setter scores each available hitter / tempo by the block it will face: the number of blockers who can close in time (from
       their visible positions and speeds), a late middle, a one-on-one. Fold it into the existing `SetValue − BlockerCost × blockers`.
     - **Setter dump:** on the second touch, if the blockers are off the net or the near zone is open, the setter tips it over (a
       second-touch Feint by the setter, legal under GDD rules: it's an attack on touch 2).
     - Rows: a hitter facing 0 blockers vs 2 → chosen; blockers back off the net → the dump is likely.
  3. **The pass sets up the next touch:**
     - The receiver aims the pass at a spot and height that lets the setter run the planned tempo (T-096), not just "near the setter".
     - Value = the set options it enables.
     - Rows: a perfect-pass spot enables a quick set; an off-target pass removes it.
- **Metrics (60 matches / arm):**
  - shot mix (power / tip / deep / roll / tool) and kill % per type;
  - block-out kills;
  - one-on-one / zero-blocker attack %;
  - setter dump %;
  - pass → quick-set %.
  - The heat map should spread out (no single cell > 10 % of kills).
  - **Rally variety (A's 8:55 PM note: the same rally repeated almost exactly 3 times in Studio; difficulty-1 bots are near-deterministic
    given the same server and rotation):** the share of rallies whose touch sequence (kinds + toucher roles + landing cell) repeats an earlier one
    in the match should fall well below today's. T-101's and T-102's anti-pattern terms are the fix; measure it.
- **Studio (A):** 30 rallies spectate; at least one of each shot type seen; a capture of a tip and a block-tool.

### T-102 — Serve with intent: target seams, weak passers and the hitter; choose float vs jump (human 8:45 PM)
- **Status:** **PART 3 STEPS 2 + 2b ACCEPTED 3:20 AM PST Nov 29** (C, 36e339e `tools/serve_split` diagnosis; 808893e bit 8 control arm, off hash 7683bcbc unchanged). On today's tree the floater-aim gap is gone (off 60.8 / intent floater 59.8 / control 62.4 %); step 1's +17 came from a few repeated first-ball exchanges. **A-084:** no BotServe aim change; Q-043 item 3 and A-078 step 2 dropped. **PARKED** until R-063 fix 1 + R-093 are accepted, then one 60 × set measurement (off / 7 / 1 / 4 / 8, bootstrap CIs by match, `--gha` if permitted). `Bot.ServeIntent` stays 0. Earlier: **PART 3 STEP 1 ACCEPTED 2:20 AM PST Nov 29** (C, c20de2f): `Bot.ServeIntentParts` bit mask (1 style, 2 floater aim, 4 jump aim; default 7 = part 2), off hash unchanged. 20 × set: off 52.0 · all 61.6 · style 56.9 · **floater aim 69.3** · jump aim 51.2 % side-out → the floater aim is the culprit. **Next (A-081):** floater-aim diagnosis, then the path-margin / flight-time fix; jump aim kept. `Bot.ServeIntent` stays 0. Earlier: **PART 2 ACCEPTED IN CODE 1:20 AM PST Nov 29** (C, 172771e; CI 733 green): receiver ids / hitter flags (order matches `BotBrain.defenders`, checked), the serve → pass tracker, the jump-serve aim in MatchSim and BotService behind `Bot.ServeIntent`; off-hash unchanged (dd954561 both ways). The 60 × set (local) says **keep it off**: side-out 54.9 → 62.6 %. **Part 3 OPEN (C, A-078):** split the arms (floater aim / jump aim / style mix), fix the culprit, real serve errors ≤ 10 %, flip only if side-out drops below the off arm. Studio look (A) only once it's on. Earlier: **PART 1 ACCEPTED IN CODE 10:50 PM PST Nov 28** (C, 90ded2b). Pure `BotServe`: slack = reach − flight, seams, the weakest passer from a caller memory, the hitter, deep corners, honest line risk from the aim error, style by back-line depth, softmax mix with an anti-repeat. `serveTask` calls it only when `Bot.ServeIntent` ≠ 0; the default 0 is the old code. 20-set local: within noise, 0 aces (receivers reach every floater). **Part 2 (C, A-076):** wire the jump-serve aim + pass memory, then a 60 × set sweep on `--gha`. Earlier: OPEN — **lane [C]** (REBALANCE 9:00 PM; was lane B). It comes after A-066 in C's order. **Build it as a new pure module `BotServe.luau`**: target scoring, style choice, risk and mixing. `BotBrain.serveTask` / `jumpServePlan` only call it. The receivers' visible positions and the per-team pass-quality memory come in through a small view argument, not by reading BotTeam internals. Rows as in the spec, plus: with `Bot.ServeIntent 0` (new switch), the sim hash equals the current default. Sweep: 60 × set, ace % / serve error % / pass quality / side-out vs the default hash. Studio look by **lane [A]**.
- **Milestone:** M7 / AI
- **Why:** 0 aces in 802 simulated points (8:40 analysis). The serve never matters, so receiving is never tested.
- **Spec:**
  - The server scores serve targets on the receiving team's visible positions:
    - **seams** between two receivers (where both need > `Bot.SeamTime` to reach);
    - the **weakest passer** (the lowest pass quality so far this match: what the serving team has seen, kept per team);
    - the **hitter about to attack** (serving at them disrupts the approach);
    - **deep corners** vs short.
  - The style (float / jump serve, GDD 3.4) is chosen by the receivers' depth: a jump serve at a shallow line, a float to the seams.
  - The serve risk is honest: aim margin vs the lines scaled by difficulty, so a few serve errors exist (today there are 0).
  - Mixing: softmax over targets with an anti-pattern term, like T-101.
  - Rows: a seam target between two receivers; the weakest passer target; the error rate rises as the margin shrinks.
- **Metrics:** ace %, serve error %, pass quality (distance from the setter target), side-out %, receiving team's quick-set % (it
  should fall on good serves).
- **Studio (A):** 20 serves spectate; serves land in seams; at least one ace and one serve error in a long run.

### T-099 — Per-team "where we get scored on" heat map: tool, in-game team-private view, and bots that learn from it (human)
- **Status:** **PART 2 CLIENT ACCEPTED 7:26 PM PST Nov 28** (A, 90543f0). Panel on G: off → this match → session. It requests on open, sanitises the payload field by field (13 malformed payloads refused), shows a one-hue grid with counts, a hover breakdown and the top 5. The 'between rallies' auto-open is off by default. Studio: team A only, the map matched the server's point lines one to one, the spoofed `team = B` request got A's map, the rate limit held, and malformed requests answered safely. **The stray human input was reported correctly:** the human's keys and one serve were logged, and those rallies were dropped from the bot reading. The map rows are unaffected. **Owed (A, after T-107's lock):** the spectate-owner row and lag 0.1. Part 3 (bots learn from it) goes with T-097. (**7:08 PM human note for A's T-099 part 2 Studio session:** the human's character ended up serving, and the human then tabbed into Studio and may have pressed keys by accident. Serving is expected for a Bots6 + 1 human row, since the human is on team A and gets their rotation's serve. In STATUS, say whether the human's real input reached the session (any touch / serve request not from your MCP inputs around 7:05–7:08 PM PST), and drop those rallies from the counts. For rows that need a human on team A, prefer `ServeService`'s auto-serve, or serve for the human through MCP input, so a missed serve can't stall the row.) **PART 2 SERVER ACCEPTED 6:36 PM PST Nov 28** (C, 9164a41). A pure HeatMapFeed is shared with tools/heatmap (parity row). It keeps a match book and a session book per team, and sends FireClient to the conceding team only, with only its own map. Requests are rate-limited and answered with the requester's team. RecorderService taps are pcall'd, and the only BotService change is `Wants()`. 7 rows, mutation-checked. Miss fields are left out of the live map for now: fine for part 2, and part 3 decides. **Part 2 client (A) is unblocked:** request the map when the view opens, and run the Bots6 + 1 human Studio row that STATUS lists. Was: **Part 1 ACCEPTED 9:43 AM PST Nov 28** (B, c4fa9ab): `tools/heatmap` (JSON / SVG / ASCII, top-5 breakdown, read-but-uncovered), the pure `HeatMap` module for parts 2–3, `attack.defenders`, pre-dive fates in both drivers; 11 rows, mutation-checked. Its baseline matches the Architect's 9:15 re-run (short pin corners A 135 / B 108). Part 2 (B server + A client) and part 3 (with T-097) are OPEN.
- **Milestone:** M7 / AI + feature
- **Human 8:35 PM PST:** "add a heat map that each team can see individually, separate from each other, so they can analyze where they
  are most being scored on and learn from it. I also want you to analyze the heat map so we can find out why they are being scored on
  in these places."
- **The first analysis is done:** `docs/analysis/heatmap-2026-11-27.md` + `.png` (20 matches). Read it first.
  - 93 % of points are spike kills, 92 % of them unreachable.
  - Short line kills at the pins happen past an inside block.
  - B's middle scored on A's deep back-left corner 97 times; A's defence *read* it and still left it empty.
- **8:55 AM Nov 28 (A's note):** also emit a `decision` for commit-time pre-dives in `commitCheck` (both drivers), plus kept / retimed / replaced at the spike replan, so the log shows the pre-dive share. Do it in part 1.
- **Part 1 — the tool (sim, pure):**
  - `tools/heatmap.luau <log dir> [cell=10]` reads MatchLogs. For each point it records: the team that conceded, the landing (in
    that team's own frame: depth from the net, lateral from its defenders' view), how it was scored (spike / tip / block / ace / error /
    block-out), the hitter (role, pin, contact), the shot (line / cross / tip, flight time, speed), blockers up, the defence's read cell
    and its distance to the landing, the T-094 miss reason / studs short, and the nearest defender at contact (`snap` interpolation is
    too coarse: add a `defenders` field to the `attack` event with the 6 roots at contact).
  - **Output:**
    - a per-team grid JSON;
    - an **SVG** heat map per team (plain text, so Lune can write it): a single-hue light→dark blue ramp, counts in cells, net marked;
    - an ASCII grid;
    - the top 5 cells, each with its breakdown (top hitter role / pin, shot type, read distance, reachable %).
  - **Rows:** a synthetic log → the exact grid; mirroring (team B's frame); the breakdown fields.
  - **Acceptance check added (from the analysis):** "read-but-uncovered": the share of kills whose landing cell was the defence's
    read cell. That is the coverage-chain bug metric (expect it to fall after R-069 / part 9b).
- **Part 2 — in game, team-private:**
  - **Server (B):** keep each team's conceded points (this match + the session) and send each team's map **only to that team's
    players** (`FireClient` per player on the team; never `FireAllClients`; a spectator with no team gets nothing).
    - A pure `HeatMap` module (add a point, grid, decay, breakdown) shared with the tool.
    - A malformed / spoofed request can't read the other team's map: the server decides the team, not the client.
  - **Client (A):** a team heat-map view (a key A picks from the free ones + a Settings entry) that colours the team's own court half on
    the floor, or as a 2D panel:
    - cells and counts, with hover for the breakdown;
    - a "this match / session" toggle;
    - shown between rallies and on demand, never forced on screen.
    - Pass: two players on opposite teams each see only their own map (two-client Studio test).
- **Part 3 — bots learn from their own map (in-match adaptation):**
  - Each bot team's read (`laneOdds`, and later T-097's coverage value) gets a prior from **its own** conceded map, keyed by the hitter's
    role / pin:
    - `p(cell) ∝ base(cell) × (1 + Bot.LearnGain × recent conceded share)`;
    - with decay (half-life `Bot.LearnHalfLife` attacks);
    - capped at `Bot.LearnMax`;
    - scaled by difficulty (all TUNE).
  - It uses only what the team saw (where it was scored on, by whom). It never reads the opponent's plans.
  - **Metrics:**
    - the repeat-pattern rate (the same hitter → the same cell kills): first vs second half of each set, learn off vs on, on the T-095
      runner with 60 matches per arm;
    - kill %;
    - no new rejects or invariant failures.
  - The human's own team can see the same map (part 2) and learn from it the human way.

### T-097 — Bots talk to their teammates: a shared intent board, coverage decided together, no fixed defence slots (human)
- **Part 2 CLOSED 2:05 PM PST Dec 3 (A-159 gate not met, C e0d550e): board 0 is the design; board 1 code stays behind `Bot.IntentBoard` 0.**
- **A-069 (6:50 PM Nov 28):** the block-cover / tip spot is a marginal-coverage **claim, not a seat**. Acceptance metric: the tip-at-contact counter (baseline 1.4 %) must go up without dig % going down.
- **3:45 PM design addendum (independent game-AI review; binding):**
  - **Negotiation = one ordered auction per team tick (10–15 Hz):**
    - bots bid in arrival order;
    - each bot reads the claims already posted ahead of it in the same pass, then posts its own.
  - That is still bots talking: each claim is a message the next ones fill around. It also avoids the simultaneous-best-response failures: two bots both claiming the cut or both dropping it, yield deadlocks, oscillation. Coverage is submodular, so greedy in this order is near-optimal.
  - **CallDelay** applies to how fast a bot reacts to a teammate's *change* of plan, not to every round of negotiation. A conflict must never cost 2 × CallDelay.
  - **Freeze the lane-odds snapshot once per attack.** `laneOdds` scores cells against our own defenders' positions (BotBrain ~1755, BotTeam ~583), so moving defenders would otherwise change the odds they are chasing.
  - **Claims lock at the hitter's visible commit moment.** Re-auction only on a new trajectory (a touch or a block).
  - **One board for everything:** ball calling, block slots (T-096 part 3: 1–3 blockers), cut / tip cover, defence cells, the backup helper. Today four separate greedy allocators (call, readDefence, commitDefence, assignBlock) fight each other.
  - **Reachability is a hard gate** (see the reachability test row).
- **Status:** OPEN — **PART 2 A-124 seam slice (a) cause table ACCEPTED IN CODE 6:10 AM PST Dec 1** (C 7dfcb93, CI green; recording only: `BotBrain.auditReadCells` behind `intentAudit.wantCells`, seamAudit off = byte-identical, board 0 phase-0 32ea16e8 unchanged; 6 SeamAudit rows — the cells re-derive `defenceCoverage` to 1e-3 — + 3 mutations; no new top-level local). Board 1: **196 of 216 seam landings (91 %) are shadow cells** (mass 0, kill+tool 42.9 %, 0 dug, 2 members pass the gate), 0 reach gate, 0 lower rank, read spot moved 0.5 % → A-124 (b) is the right next slice. **Next (C): R-171 (claimed) → R-172 (major) → A-124 (b) (keep a shadowed cell at (1 − BlockStopShare), seal row, board 1 vs 0 on bf8c1c09) → R-168 → the gate.** Earlier: **PART 2 A-114 stacked-block slice ACCEPTED IN CODE 4:10 AM PST Dec 1** (C c74496b, CI green: k-th block takes p × (s_k − s_(k−1)), dig under k blocks p × (1 − s_k); board 0 113b5f36 IDENTICAL, s1 = s2 = 0.42 reproduces 38accc9; `Bot.BlockStopShare` 0.62 (re-measured 61.6 %), `Bot.BlockStopShare2` = 0.62 = s1 per **A-128**; board 1 dig still −1.9 vs board 0 → gate not met). Earlier: **PART 2 A-104 `dg` slice ACCEPTED IN CODE 2:10 AM PST Dec 1** (C 325ff0d: pure `BotTeam.gravityDepth`, closed form 37.606 re-checked, equivalence with `pathBlocked` lane by lane, board 0 / 1 hashes unchanged, BlockStopShare stays 0.42). **A-124 order:** A-114 stacked-block slice (claimed) → R-166 → seam cause table + defence read keeps (1 − BlockStopShare) under a block (seal row) → the gate. **PART 2 BlockStopShare slice ACCEPTED IN CODE 4:06 PM PST Nov 30** (C, 38accc9: remaining mass per cell, `blockBoard` join on the discounted gain, `coverage` counts a lone block at share × p; board 0 unchanged; board 1 keep 0 dig 39.3 (−0.2 [−0.9, 0.5]), short cross 7.0 %, but 2+ blocker plans 10 of ~5000). **A-114:** order stays T-123 part 3 → A-104 `dg` → **stacked-block slice (measure `s2`, `Bot.BlockStopShare2`)** → gate; gate report explains the side-out +7.1. Default hash is now 28586d40. **PART 2 A-107 `Bot.IntentKeep` slice ACCEPTED IN CODE 2:10 PM PST Nov 30** (C, 34c8585: keep 0 = a fresh read on a fresh board per plan / commit call, no ticks, R-144 for both values; board 0 hashes unchanged; keep 0 dig 29.2 vs keep 1 30.0 vs board 0 39.5; retasks ≤ 2 without a freeze). **BlockStopShare measured** (9371b9e tools/block_share: board 1 41.7 %, board 0 22.7 %) → `Bot.BlockStopShare` 0.42 (A-113). **A-113:** the real-spike re-auction is met by the spike replan (no third read point); remaining slices on keep 0: the discount → A-104 seam `dg` → the gate. **PART 2 slice 2c (A-106) + R-144 ACCEPTED IN CODE 12:15 PM PST Nov 30** (C, 956536e): the take-off commit reads the defenders where they stand under a new read id and locks; an unpicked member goes back to its planner task. Board 0 hashes unchanged; board 1 dig 30.0 % (best arm so far; board 0 39.5), first-ball cross [12, 18) still 58.8 % vs 2.7 → A-104's gate fails, `Bot.IntentBoard` stays 0. C's `IntentKeep` proposal withdrawn (A-106 answers Q-065). **Next for C:** the real-spike re-auction (A-103 a) → BlockStopShare (A-103 b) → A-104 seam `dg` → the gate, with the cross [12, 18) cause report first. **PART 2 slice 2a IN CODE 4:20 AM PST Nov 30** (C, 05a1525: `BotBrain.defenceCoverage` + the commit audit + tools/intent_table; recording only, the default hash unchanged; 8 / 8 IntentDefence re-run here. Board 1 vs 0, pre-R-110: dig +4.7 pts [3.8, 5.5], reachable misses 15–16 % → 6–7 %, coverage 0.101 → 0.129. **A-101: flip the default in slice 2b's commit if the post-R-110 table passes.**) **PART 2 slice 1 IN CODE 2:13 AM PST Nov 30** (C, 93b2afc: defence from the TeamIntent board behind `Bot.IntentBoard`, default 0 = hash unchanged; next slices switch it on with the phase standard). **Reviewed 2:20 AM (scheduled, A–L):** the options, area, reach gate (run by `tR − 0.1` or the rng-free `diveStart`), humans first, and the wiring into `readSpots` / `commitDefence` match the spec; IntentDefence 6 / 6 re-run here. **A-100:** C makes the BotDriver tick, and the lane-odds snapshot freezes once per attack in slice 2. PART 2 MOVED TO LANE C (12:00 AM PST Nov 30, human OK'd). **PART 1 ACCEPTED 4:20 AM PST Nov 29** (C, 5bff8e7; CI 749 green; TeamIntent 12/12 re-run here incl. the 1000-board row; 8 mutations): pure board, ordered auction by marginal reachable mass, injected `canCover`, CallDelay on plan changes only (A-085 item 3 confirms the reading), hysteresis `Bot.IntentSwitchGain` 0.05, lock at `lockAt`, re-auction per trajectory, humans first as facts, cross-team guard. Nit **R-099** (tie hash overflow) before part 2 is measured. **Part 2 (lane B, wiring) unchanged in the order.** **split (REBALANCE 9:00 PM):** **part 1 lane [C]** = spec step 1 + the 3:45 PM addendum's auction as a **pure `TeamIntent.luau`** module: the board, ordered-auction bidding, CallDelay on plan changes, claims locked at the hitter's commit, re-auction only on a new trajectory, and one board for all kinds. Reach comes in as an injected function `canCover(bot, cell, t) -> bool`, so it doesn't wait for R-063. Rows: the reachability gate, no double claim of the cut, no deadlock / oscillation over 1000 random boards, CallDelay never costs 2×, and visible state only. **Part 2 lane [B]**: wire it into BotBrain / BotTeam with R-063's real reach and replace the four greedy allocators. Was: lane [B], after R-063 (it needs R-063's true reach to know what each bot can cover). Studio look and counts by
  **lane [A]**.
- **Milestone:** M7 / AI
- **Human 1:58 PM PST:**
  - "If two blockers cover the straight and the cross, the other bots can go to the cut to cover."
  - "But I don't want you to hard-wire this behaviour. I want the bots on either team to communicate with each other about their actions
    and not act independently."
- **Today (T-090 @ 5661904):**
  - Defence is a **fixed recipe**: `readDefence` hands out line / cross / deep / tip / mid in that order.
  - Each bot's commit / pre-dive picks "the most likely cell **of its own area**", without knowing what its teammates have taken.
  - The block is planned separately from the defence. Only ball calling (one owner + a backup) is a real negotiation.
- **Spec — coordination by communication, not by script:**
  1. **`TeamIntent` (pure, shared module): a board per team.**
     - Each member posts what it is about to do:
       `{ id, kind = block | cover | receive | dive | backup | set | attack | base, area, from, untilT, confidence }`.
     - `area` is what it will cover, as the set of attack cells (the T-090 lane grid) whose path its plan stops: a block's shadow, or the
       cells a defender can reach in time using R-063's receive / dive reach.
     - A posted intent reaches teammates after `Bot.CallDelay` (new TUNE, 0.1 s: a voice call is not instant). It never reaches the other
       team.
     - Intents update when a plan changes; stale ones expire at `untilT`.
  2. **Decide together:**
     - Each bot, on its own think tick, reads its teammates' posted intents. It picks the action with the largest **marginal** gain in
       covered probability: the T-090 `laneOdds` mass of cells it would cover that **no teammate already covers**, minus its cost (time,
       stamina, out of position for the next touch).
     - The block counts the same way: whether to join the block, and which hand / lane to take, is the coverage gain of its shadow versus
       staying back. That's how "two blockers take line + cross, the rest go to the cut" can happen **without** being written anywhere.
     - **Conflicts:** two bots claiming the same area → the one with the earlier arrival keeps it, and the other gets a `yield` and
       re-picks. This generalises today's ball calling (owner + backup).
     - Hysteresis (`Bot.IntentSwitchGain`, TUNE): don't swap plans for a tiny gain, so bots don't dither.
  3. **Remove the fixed slots:** `readDefence`'s line / cross / deep / tip / mid order goes. Keep formations only where the rules need
     them (rotation / serve order / serve-receive legality) and the setter's job. Keep the existing pure helpers if the coverage code uses
     them.
  4. **Humans on the team:**
     - A human teammate's position, stance, airborne block and dive are read as **their** intent: their coverage, computed the same way
       from visible state. Bots fill around a human instead of stacking on them.
     - Optional and cosmetic, later per rule 7: show bot calls to the human as short call-outs ("Mine", "Line", "Cross", "Cut").
  5. **No cheating across the net:** intents and their cells come only from the `VisibleAttack` cues (T-090 guard). Extend the guard
     test: no field of the other team's board is reachable from a bot's decision.
- **Tests (pure):**
  - Two blockers posted on line + cross → the remaining defenders' best picks are the uncovered cells (cut / tip / deep), with no defender
    on cells the block already covers. Then the same scene with the blockers swapped → the defenders swap too. That shows nothing is
    hard-wired.
  - A human standing on the cross lane → no bot takes the cross; the next uncovered mass goes to a bot.
  - The conflict / yield row: two equal claims → one keeps, one re-picks; the result is deterministic per seed.
  - The CallDelay row: an intent posted at t is not seen before t + CallDelay.
  - The hysteresis row: a gain below IntentSwitchGain → no switch.
  - The cross-team guard row.
  - **Reachability row (A-057 / Q-022):** a covered cell counts only if that bot's arrival (`BotBrain.arrival`, with R-063's stance model) is
    ≤ the hitter's contact. For the standard left-pin and right-pin sets, the block-cover (cut / tip) player reaches its spot before
    contact. No bot is given a spot it can't reach, if a reachable one is open.
- **Metrics (20 matches, before / after):**
  - **coverage**: the mean share of laneOdds mass covered at the hitter's contact;
  - **overlap**: the share of covered mass covered by two or more bots;
  - dig %, kill %, block %;
  - blockers per attack (0 / 1 / 2 / 3);
  - T-094 missed-reachable by reason, with a new reason `stacked` (a teammate covered the same area and the ball went to an empty one).
  - Expected: coverage up, overlap down, digs up.
- **Studio (Coder A):**
  - Bots6 spectate, 30 rallies, with the recorder `intent` events on.
  - Report coverage / overlap and blockers per attack.
  - A short capture where the two blockers take line + cross and a defender moves to the cut.
  - With a human on the team: bots don't stack on the human.

### T-096 — Set charge + camera-pitch tempo (quick / medium / high), and bots that use it: tempo per play, jump sets, double blocks (human)
- **HUMAN 2:05 PM PST Nov 30 (decision, Q-066 (c)): raise `Set.MaxSpeed` 51 → 56** so a player's full-charge set (and the bots' tempo sets)
  reaches the far (outside) pin at hitting height. Lane B, next slice of part 3: change Config, re-fit / re-pin every row that pins the old set
  feel (part 1b's "45° full charge lands at LongDistance 36.6" becomes ~44; say the new number), keep A-108 (a)/(b) only where still needed
  (re-measure: the outside pin should now be reachable at a tempo, so the pin slide should rarely fire), then the phase standard vs 325026de
  (flag 0 and flag 1). Report the new default hash. HUMAN.md line: "full sets now travel ~44 studs".
- **HUMAN 1:25 PM PST Nov 30 (binding for part 3):** "the setter communicates with their team what sets they're going to do and the team adjusts."
  So the set call (option + tempo) is made **before the setter's touch** and shared with the setter's own team (BotTeam plan / intent board):
  the called hitter starts its approach timed to the called tempo and the rest of the team covers for that play (cover / base shifts) **before
  the ball is set**. The other team learns nothing early: it reads the set only from the ball after the touch (VisibleStateGuard). If the call
  changes (bad pass), it changes for the whole team at once and the hitter re-times. Rows: the hitter's run starts before the set contact at
  every tempo; a re-call after a bad pass re-times the hitter within one plan step; the other team's read doesn't change before the touch
  (source + sim rows). R-148 (the setter's own touch power) stays as is: it makes the set the setter can actually produce match the call.
- **⚠ HUMAN CORRECTION 8:12 PM PST Nov 28 (supersedes part 1's apex / pitch-breakpoint design, GDD 3.5 rewritten).** "the camera level doesnt
  affect what kind of set it is it only affects direction; power combined with camera angle will create a set, there is no hard coded angles."
  **→ Part 1b (lane C, next, before part 2):**
  - `buildSet`: launch velocity = **unit camera look (pitch included; R mirrors the horizontal part, keeps the elevation) × lerp(`Set.MinSpeed`,
    `Set.MaxSpeed`, charge) × power**. The Set ball physics does the rest.
  - **Remove** `setApex`, `Set.ApexQuick/Medium/High`, `Set.PitchQuick/Medium/High` and their TuneList entries, rows and pairs. No angle
    breakpoints or tempo categories anywhere.
  - Keep `setCharge` (A-071) and the legacy nil-charge path for bots until part 3.
  - Row: **the "1"**: look (0, 1, 0) + charge 0 → apex 2–4 studs above the contact, landing within 1.5 studs of the setter
    horizontally. Look straight up + full charge → a very high ball over the setter.
  - **Tempo = timing (human 8:20 PM):** "sets are based on tempo not distance or speed; if the ball is farther from a player and the call
    is medium you dont set the ball short you set it at the same tempo and adjust speed and angle of the set to reach the position."
    Add a pure solver for part 3 and the tests: `TouchMath.setLaunchFor(contact, target, flightTime) -> (look, charge)?`. It solves the
    direction and speed so that the Set ball (gravity + drag) passes `target` at `flightTime`, then expresses it as the same look × charge a
    player would input, or returns nil if the speed it needs is above `Set.MaxSpeed` (that tempo can't reach that spot).
    - Rows:
      - round trip: `buildSet` with the solved look / charge passes the target at the flight time within 0.05 studs, over a grid of
        distances × tempos;
      - the same tempo to a far spot gives a flatter / faster launch, not a shorter set;
      - out of range → nil.
    - TUNEs `Set.TempoQuick` / `TempoMedium` / `TempoHigh` (0.45 / 0.8 / 1.3 s, set release → contact). Only the bots and the tests use
      them; a player's set is never snapped to a tempo.
  - **Sets in every state (human 8:24 PM, GDD 3.5 "Total freedom"):** check, and make sure, that a Set request is accepted standing,
    running, airborne and **diving**. A diving set = a Set press whose contact falls in the dive's hit window; it replaces the dive's automatic
    pop with the player's own look × charge set. If TouchService / the client rejects or routes any of these today, fix it here (server +
    pure) with a row per state. Leave the client input wiring for a diving set to part 2 (A) if it's client-only. No setter-only rule
    anywhere: any player's Set is the same function.
  - **No target snapping** (human 8:14 PM: "you can aim anywhere on the court with your set its all judged by camera angle and set power").
    A charged set must never be redirected toward a set target, a hitter or `Set.TargetAboveNet`. Add a row: two looks 10° apart give two
    different landing points, with no snapping.
  - Defaults (TUNE, picked by these two worked examples, never by angle bins in code):
    - **The human's "1" (8:16 PM):** "if i want to hit a v1 (the ball is tapped right above the setter) i look up and tap F for a low
      powered set that goes up slightly". So a **tap** (charge ≈ 0) looking **straight up** must rise only ~2–4 studs above the setter's
      hands and come down at the setter. That makes `Set.MinSpeed` small, about √(2·g·3) with the Set ball's g; fit it with drag.
    - **A long set:** full charge at a typical up-and-forward look reaches the far pin (`Set.LongDistance`), which sets `Set.MaxSpeed`.
    - Log both fits. A tap must map to charge 0, not to a minimum charge.
  - Rows:
    - velocity = look × speed exactly (any look, incl. straight up / down / below horizontal);
    - R mirrors the horizontal part only;
    - speed monotone in charge;
    - client = server to 1e-6;
    - jump set = same velocity from the higher contact;
    - malformed setCharge;
    - mutation: a clamped / binned pitch fails.
  - **Part 2 / part 3 follow the same rule.** Bots solve direction + charge to put the ball where they want; no tempo tables. Part 2's feel
    pass still checks a standing quick is hittable (A-071), now as: which look + charge give a hittable quick.
- **Status:** **PART 3 STEP 3 ACCEPTED IN CODE 3:10 AM PST Dec 1** (B, 85c5a26; CI green; flag 0 `--same` IDENTICAL, default 113b5f36): outside / opposite pins slide toward the setter (≤ `Bot.PinSlideMax` 8, 0.5 steps, first point at the full hand), A-109 capped "Max" fall-back (legacy sets with the flag on: 143 → 0 per 60 matches). Flag 1 vs flag 0 (60 × 4): side-out +19.6, first-ball +25.8, kill +23.4, dig −12.2. **A-126:** flip `Bot.SetByTempo` → 1 once the dig-by-attack-quality split passes (B, after T-129). Studio look owed (lane A, REVIEWS header). Earlier: **PART 3 KILL TABLE + MEDIUM HIT TRACE ACCEPTED IN CODE 7:10 PM PST Nov 30** (B, a65c453 + 9bf634e; measurement only, no bot change, 02c4fe16 unchanged; CI green on 9bf634e): the flag-1 kill gap is the Medium tempo (hitter plans 0.017–0.03 s after the set touch → half-charge jump, contact y 14.6, power ~122). **Next (B): A-116 step 1 = the setter-call rule, then step 2 = full-spike target height capped by the set's reach**; the pin slide / capped fall-back only if step 2's reach table still needs them. **PART 3 MaxSpeed 56 ACCEPTED IN CODE 4:06 PM PST Nov 30** (B, d40fd57; the human's Q-066 (c)): a 45° full set returns to hand height at 43.55 studs in 1.179 s (Architect re-solved: linear drag k 0.12, g 65.6 → 43.549 / 1.1794; 51 → 36.412). TempoHigh 1.05 kept (at 1.3 the outside's window 0.82–1.21 s is missed). Flag 0 bit-identical (325026de on its tree); flag 1 side-out +11.9, first-ball +7.3, kill −4.8 [−5.7, −3.8] → A-108's rule still fails, `Bot.SetByTempo` stays 0. Middle share 46.8 → 7.9 %: B's next T-096 unit starts with the kill-by-option × tempo table (existing logs, no new sweep) before the pin slide. HUMAN.md feel-test line added by B. **PART 3 SLICE 2c (TempoHigh 1.05) ACCEPTED IN CODE 2:58 PM PST Nov 30** (B, 6dc3c8f; CI green cc3e685; flag 0 untouched, flag-1 side-out +10.5 / kill −5.1 vs flag 0, High 8 %, fall-back 5.6 %). Pinned at MaxSpeed 51: **B's next unit is MaxSpeed 56** (re-pin SetByTempo, re-measure 1.3 vs 1.05 at 56, flag-0 + flag-1 phase standard vs 325026de), then the pin slide → capped fall-back → the setter-call rule. **PART 3 SLICE 2a ACCEPTED IN CODE 12:15 PM PST Nov 30** (B, 6baf6b5: `BotDriver.chargeStale`; the 8538 flag-1 invariant gone, flag-0 hashes unchanged). It fixes R-147 items 1 + 3; **R-147 item 2 stays open** (a charging bot must not drop its charge for a non-jump task or a later retime: keep the jump task / carry the charge — see R-147's status). Slice 2b next: R-148 (claimed 11:55) + R-147 item 2 → TempoHigh 1.05 → pin slide ≤ 8 → capped fall-back → re-measure. **PART 3 SLICE 1 ACCEPTED IN CODE 11:20 AM PST Nov 30** (B, 5e12058; CI green on 65eb585): bots set by tempo behind `Bot.SetByTempo` (default 0; flag-0 phase hashes bit-identical to R-137's). `BotTeam.tempoOrder`, `BotBrain.tempoLaunch` (setLaunchFor), `setContact` (plan from the set-box entry: the 1.37-stud miss is gone), (hitter, tempo) options scored on each tempo's flight, the player's charged set through the same TouchService path. Q-066 → **A-108 + A-109**. **Slice 2 (B, claimed 11:00):** R-147 → R-148 → TempoHigh 1.05 → pin slide ≤ 8 → capped fall-back → re-measure; then multi-blockers (through C's board), jump sets, no-locked-roles, misreads. Earlier: **PART 2 ACCEPTED 10:05 PM PST Nov 28** (A, b7f3a9f; CI 720 green): hold F / R to charge, release to set, buffered release (`Set.BufferTime` 0.1; the human's feel check decides whether it should be 0.5 like the receive), the HUD charge bar ("Set" between Receive and Jump), and diving sets (a press in the open dive window charges; the auto pop is held back; the recovery cancels). 13 SetInput rows at 30 / 60 / 144 plus mutations; Studio feel Pass; HUMAN.md feel line. **Next: part 3 (B: bots set by tempo with setLaunchFor).** Earlier: **PART 1b ACCEPTED 8:40 PM PST Nov 28** (C, 52bdb6d; CI run 712 green): set = camera look (pitch included) × lerp(`Set.MinSpeed` 20, `Set.MaxSpeed` 51, charge) × power, with no clamping, binning or snapping. The apex / pitch TUNEs are gone. `setLaunchFor` returns nil outside MinSpeed..MaxSpeed × power. A diving set is accepted on the lunge path, and that dive's pop is marked used. The "1" tap rises 2.98 studs and lands back on the hands. The pitch-binning mutation fails 6 rows. The legacy nil-charge path stays only until the bots move over in part 3. **Next: A's part 2 (client) after T-106 part 2; B's part 3 (bots solve the tempo with setLaunchFor).** Earlier: **PART 1 ACCEPTED 8:10 PM PST Nov 28** (C, 3783a8b): `buildSet` with charge → distance and pitch → apex, travel solved with drag; the legacy set is kept for nil charge; an optional `setCharge` field is parsed and clamped. Rows: an 11 × 5 table, client = server to 1e-6, jump set = shifted path, mutation. Q-033 → A-071 (keep the contact-height end; part 2 must check a standing quick is **hittable**). **Part 2 (A client + feel) is unblocked; part 3 (B) waits for T-104 / 9d.** OPEN.
  - **Part 1 (pure + server): lane [B]**, after R-063.
  - **Part 2 (client input + feel Pass): lane [A]**, after its owed test rows.
  - **Part 3 (bots use it): lane [B]**, after part 1.
- **Milestone:** M3 gameplay + M7 AI
- **Why (human 1:30–1:36 PM PST):**
  - "I never see double blocking or jump sets or medium sets, super quicks, a high ball."
  - "The set button can be charged; the direction of the ball is indicated by your camera position — look up the ball goes up, look down
    the ball goes down."
  - Today every set travels a fixed 1.1 s (`Set.TravelTime`) for everyone.
  - Bots never jump-set, though GDD 3.5 allows it.
  - `Bot.MaxBlockers = 2` exists, but nobody has counted double blocks in game.
  - GDD 3.5 is updated with the design.
- **Part 1 — mechanics (shared TouchMath, server-validated):**
  - Rewrite `TouchMath.buildSet(old, t, look, aim, back, power, charge)`:
    - distance = lerp(`Set.ShortDistance`, `Set.LongDistance`, charge) × power;
    - apex above the contact = `Set.ApexByPitch` curve over the camera pitch (−90…+90): quick ~3, medium ~8, high ~16 studs, all TUNE;
    - solve the launch from apex + distance (BallSim has `apexLaunchSpeed`; drag included);
    - `Set.TravelTime` stays only as the fallback for an old payload, or is removed, with every caller updated.
  - `Types.TouchRequestPayload` for a Set carries `charge` (number, clamped 0–1, NaN → reject). TouchService validates it like the spike's
    charge. The client predicts with the same function.
  - New TUNEs in Config + TuneList: `Set.ChargeTime`, `Set.ApexQuick` / `ApexMedium` / `ApexHigh`, and the pitch breakpoints.
  - **Lightning Tempo is not built.** Just keep the GDD note.
  - **Tests:**
    - The apex / travel-time table over pitch × charge: monotone in both; the extremes give the stated apex ±0.1.
    - A malformed-charge table.
    - Client prediction = server, to 1e-6.
    - A jump set: an airborne set with the same inputs gives the same trajectory from the higher contact.
- **Part 2 — client + feel (lane A):**
  - ActionController: hold F / R to charge, release to set. A release outside the box arms the set for `Receive.BufferTime`, the same buffer
    rule as the receive.
  - A charge bar like the spike's. BodyAnimator's set holds are unchanged (cosmetic polish later, rule 7).
  - InputWindows rows: press / release × ball entry −3…+3 frames at 30 / 60 / 144.
  - Studio feel Pass: three sets each at pitch down / level / up × charge 0 / 0.5 / 1 → apex and travel time logged; a jump set at the net.
    Lag 0.1: prediction = server.
- **Part 3 — bots use it (lane B):**
  - **(8:24 PM human) No locked roles:** any bot may set (the second-touch setter is whoever is best placed by synergy, not slot 1), and any bot
    may attack from anywhere on the court (pipes, slides, back-row swings), at any tempo, from a ground, jump or diving set. Today's slot-1 setter
    and pin / middle hitting spots become **preferences with a cost**, not rules. BotTeam's set choice scores (setter, hitter, contact
    point, tempo) together. Metric: the share of sets **not** made by slot 1, and of attacks from non-designated spots (both > 0 in 20 matches).
  - **(8:20 PM human) A bot sets by tempo:** pick the tempo (`Set.Tempo*`) and the hitter's contact point, then `setLaunchFor` →
    look + charge through the same `buildSet` as players. A tempo that can't reach → the next slower tempo or another hitter. Never "set it short".
  - **Tempo per play:** BotTeam's set choice picks option **and** tempo:
    - middle → quick (the middle attacker starts its approach before the set, from the visible pass);
    - outside / opposite → high or medium by pass quality and the blockers;
    - pipe → medium.
    - Value = the existing SetValue minus a blocker cost by how much time the tempo gives the block.
    - The difficulty knob adds tempo misreads at < 1.
  - **Jump sets:** when the pass peaks above the setter's standing set box but within its jump reach, the setter jumps and sets in the air.
    This uses the existing jump model.
  - **Multi-player blocks (human 1:55 PM PST: "by double blocking I mean more than one player blocking"):** two **and three** blockers.
    - Raise `Bot.MaxBlockers` to 3 (TUNE).
    - The front row reads the set from the visible pass and the setter:
      - the blocker in front of the hitter sets the block;
      - the middle **closes** to it (moves along the net and jumps beside it, the boxes side by side with no gap wider than the ball);
      - on a high ball to a pin the third (off-side) blocker joins too, if it can get there in time.
      - Each one only commits if it can arrive and take off on the shared timing (the A-050 window). Late = stays down and digs.
    - A human front-row player counts in the team's block plan: bots close next to the human's block instead of on top of it.
    - Report blockers-per-attack (0 / 1 / 2 / 3), and block % by the number of blockers, in `match_stats` for the sim **and** the Studio
      recorder. If Studio shows only singles while the sim shows doubles / triples, that's a BotService wiring bug → fix it here.
    - **Rules check:** two or three blockers touching the same ball in one block is **one** block for the team, as in volleyball. The touch
      count doesn't increase. A table row in the Rules tests.
  - **Metrics (20 matches, rule 6d):** tempo mix, jump sets, blockers per attack, kills / blocks / digs by tempo.
- **Pass (Studio, Coder A, after part 3):**
  - Bots6 spectate, 30 rallies: quicks, mediums and highs all appear; at least one jump set; double **and** triple blocks appear.
  - Report the counts.

### T-094 — Missed-ball detector: every ball a bot could have dug or received but didn't, with the reason (human)
- **Status:** OPEN — **lane [B] right after T-090 part 7** (rule 7: testing first). Studio part by **lane [A]** in its next batched session
  after B lands it.
- **Milestone:** M7 / AI testing
- **Human 1:24 PM PST:** "on my visual I see a lot of instances where after a spike the bot could dive or receive the ball but doesn't…
  we should run more tests and try more things."
  - Today nothing measures that, neither in the sim nor in the game.
  - T-090's BotService wiring (commitCheck / keepTask / backup / stance) has never been watched in Studio. So the game may have misses
    the sim doesn't.
- **Spec:**
  1. **Pure `BotTeam.missAudit(traj, landing, defenders, tasks, events) → { reachable: boolean, bot?, reason }`**, for every attack that
     lands (or dies) on a team's side with **no touch by that team**:
     - `reachable` = some defender could have played it. Test from where it stood **at the hitter's contact**, with the normal reaction
       time: a run to the receive box, or a dive (DiveMath timing + box), using the same reach model as `digReach`.
     - If reachable, `reason` = the first that applies:
       - `not_assigned` (no bot owned it, no commit / backup task);
       - `committed_elsewhere` (its commit / pre-dive went to another lane);
       - `late_start` (assigned, but started moving after the reaction time);
       - `wrong_press` (Receive / Dive pressed outside the box window: too early, too late, or the wrong kind);
       - `rejected` (the touch was sent and refused, with the server reason);
       - `blocked_path` (a teammate or the net was in the way);
       - `other`.
     - Also flag `unreachable`, with how many studs or seconds it missed by, so the human's "could have" and the model can be compared.
  2. **Events:** a `miss` event in **both** MatchSim and the Studio RecorderService: frame, game time, the bot, reason, landing point,
     and the slack (how late, in seconds). In Studio, also print one line, `[NET] Missed reachable ball: <bot> <reason> slack <s>`.
  3. **`match_stats`:**
     - a "missed reachable" table, by reason and by role;
     - missed-reachable as a % of attacks;
     - the 10 worst cases with seed / frame, so each one replays exactly (T-084 replay, `tools/match_replay … --stop <frame>`).
- **Tests (pure):** table rows for each reason, plus an unreachable ball → never counted as missed. The same 20-match set (seeds 8500–8519)
  gives the first numbers. **Expected: missed-reachable should be near 0 at difficulty 1.** Every non-zero reason is a bot bug to fix next
  (you may fix the obvious ones in the same task; list them).
- **Studio (Coder A):** Bots6 spectate, 30 rallies, difficulty 1, with the missed-ball lines on. Report the same table for the game.
  Compare it with the sim: a reason that shows in Studio but not in the sim is a BotService wiring bug → R-###.

### T-092 — Stillpoint map models a defender who is mid-dive (A-051 / Q-018)
- **Status:** OPEN — **slice 2 + R-152 ACCEPTED IN CODE 4:06 PM PST Nov 30** (A, 84f1f41: MatchSim `mapDefenders` fills `dive`, the passive-diver stop-gap is gone, `pickContacts` checks the dive box; 20 pre-dive matches 0 invariant failures, 110 live divers on the map at a pick, 1 blue `"dive"` pick played; **default hash 325026de → 28586d40**). Left: **R-153** (B, claimed) and the Studio Pass (A, incl. R-152's server-payload row). **Slice 1 ACCEPTED IN CODE 3:10 PM PST Nov 30** (A, 84c1d20: payload `dive`, `parseDive`, the window-clipped dive box on the lunge, no receive / block box for a diver; CI green on da156a0; brute-force table 0 mismatches). **R-152** (minor, A: a player diver's `start.Y` must be the lowered dive root, `DiveMath.diveRootY`) goes in before or with **slice 2** (A: MatchSim `mapDefenders` fills `dive`, the stop-gap special cases go, 20 pre-dive matches with 0 map-vs-reality failures, hash reported). **R-153** (minor, B) puts the bots' dive root at the same lowered height. Studio Pass owed (lane A). Was: lane [B] (pure StillpointMath + payload fill), after T-090 part 7. Map check in Studio by **lane [A]**.
- **Milestone:** M6 / Stillpoint accuracy
- **Why:**
  - T-090 pre-dives mean a defender can be mid-lunge when a freeze starts. Humans diving at a freeze were already a case.
  - `StillpointMath.defendersFromPayload` knows only receive and block boxes.
  - T-090's stop-gap drops a diver's receive box. So in the game a diver can still dig a pick the map drew red.
- **Spec:**
  1. **Payload:** `Types.FreezeDefender` gets an optional `dive = { at: number, dir: Vector3, start: Vector3 }`. `at` = the dive's
     game-time start, `dir` = the flat dive direction, `start` = the root at the dive start.
     - Fill it in `TechniqueService.freezeDefenders` for players (from `NetDiveAt` and the server's dive state).
     - Fill it in `BotService:GetFreezeDefenders` for bots (the body's dive).
     - Fill it in MatchSim `mapDefenders`.
     - Clients validate it like the other fields: finite numbers, unit dir; drop it otherwise.
  2. **Pure model:** in `StillpointMath`, a third box kind. While `DiveMath.inHitWindow(t, at)` holds at the ball's time, the box is
     `TouchMath.diveBox(DiveMath.predictedRoot(start, dir, t − at), 1)`; it is blue-reason `"dive"`, covered like a receive.
     - Outside the hit window: no box.
     - A diver has no receive box and no block box.
     - Game time stands still in the freeze; the map's `t` is the pick flight's own game time from the unfreeze, as for everything
       else.
  3. **Remove the stop-gap's special cases:** the sim's "passive diver's dive box left out of the pick flight" and the plain "no receive
     box". The real dive box now decides both the map and the touch.
- **Tests:**
  - A coverage table with a diver mid-lunge at the freeze: cells inside the predicted dive box during its hit window are blue `"dive"`;
    cells reached after the window closes are red; a diver whose window already passed covers nothing.
  - A payload validation table.
  - MatchSim pre-dive rows: 20 matches, the map-vs-reality invariant has 0 failures **without** the stop-gap special cases.
- **Pass (Studio, Coder A):**
  - Freeze while a bot is mid-pre-dive. Pick a blue `"dive"` cell → the diver plays it. Pick a red cell next to it → no touch.
  - The same with the local player diving at a freeze (InputInject dive, then key 1 on a spike).
  - 0 console errors.

### T-090 — Team defence that helps: read the attack, shift across zones, pre-dive, cover the cut and the block (human)
- **Status:** **Part 9c ACCEPTED 7:40 PM** (B, c3d6e23): the fallback mode is the default (attacks with nobody up 84 → 5; hash bdb71fe9, Architect re-run matches). A-070. **NEW part 9d — seal the line (after T-104 part 1):**
  - The pin blocker places its box so the hitter's line lane (contact window ± spread → the sideline lanes) is inside the box's Z span.
    That's the outside-hand rule.
  - The defence plan treats the line as blocked and shifts the line-side back defender toward the cross / short cross.
  - Same 4-phase sweep, plus the tip-at-contact counter and the kills in the depth 10–20 pin cells (heat-map rows).
  - Target: pin-line kills −50 % (today A 107 + 62, B 87 + 75 of ~810 kills) without deep kills rising more than 25 %. If it loses, ship
    it off with numbers.
  - Evidence: docs/analysis/heatmap-2026-11-28-evening.md.
**Part 9 + 9b MEASURED, ship OFF (6:50 PM PST Nov 28)** (B, 2172e49 / cc760c6). The re-aim and the min-max match each lost 8–12 side-out points across 4 phases. The real limit is the distance to the tip spot (1.4 % of tip bots reach it by contact). A-067 / A-069. New default hash aaec02b1 (counter line only). 9c (late / partial blocks still go up) is next, same claim. **Part 8 ACCEPTED 2:45 PM @ e4ccc42 (AimCommit 0.15; A-056). Part 9 (block re-reads until take-off) + 9b (spots by min-max arrival, A-057) OPEN, lane B after T-094 (A-056). Studio look ACCEPTED 2:52 PM (A, fce6651 / dbc599c): shift ✅ pre-dive ✅ own cover ✅ no new rejects ✅, block cover ❌ → 9b. Part 7 ACCEPTED 1:53 PM.** **PARTS 1–6 ACCEPTED 12:22 PM PST @ 5342888 (Coder B)** — read spots, lane odds + commit / pre-dive at take-off, backup helper, block cover (merged with tip; deviation accepted), aim draw (softmax over AimTop 8), difficulty noise; VisibleAttack guard test. 20 max matches: **final @ 167e8e4 (perf pass: AimTop 12 draw by rejection, 8-stud read grid; reviewed 12:53): digs 1.4 % → 19.6 %**, kills 60 → 55 %, block touch 41 → 28 %, side-out 60 → 48 %, 834 pre-dives (24 % dug); MatchLog CI guard 8 → 12 s accepted (moves to the slow tier with T-093), 0 invariant failures / rejections, replays clean. Deviations accepted: no in-air hand-off re-bid; cover = nearest non-blocker. **Owed: part 7 (A-050, next for B), the Studio look (lane A), the Stillpoint diver model → T-092.** Was: OPEN — **lane [B]** (pure BotTeam / BotBrain + MatchSim metrics), **right after T-089**. Studio look by Coder A after T-088.
- **Part 9c (human 8:05 PM PST, lane B, with part 9 / 9b): a block that can't be perfect still goes up.**
  - **Human:** "sometimes a blocker doesn't even try to block, but if they did it could cut off options… or if a hitter hits into them it
    could be a touch, which would benefit the team."
  - **Verified in `BotBrain.assignBlock`:** blocking is all-or-nothing.
    - A front-row bot is assigned only if it can reach the **one** planned spot by the planned take-off (`reachW`).
    - If no window plan exists (`blockPlanWindow` nil), or it is too late to charge, it falls back to a tap block under the set's top, or
      nothing at all.
    - The second blocker is a hard-coded spot. Nothing values a block that covers only part of the lanes.
  - **Fix:**
    - Score candidate block spots along the net (the ideal spot, plus spots the bot **can** reach by take-off, every 0.5 studs, uncharged
      or charged) by the **lane-odds mass their box takes away** from the hitter's window.
    - The front-row bot goes up at the best reachable one if it removes ≥ `Bot.MinBlockValue` (TUNE, start 0.1 of the mass) and the bot
      has no better job. Same for a late blocker: an uncharged jump that is still rising at contact (the hitter projects it at a full
      jump, so it still takes lanes).
    - A block touch is a free touch (GDD: it doesn't count toward the 3). Its value comes through R-070: the deflection must get a
      caller.
    - This becomes a "block" task with that value on T-097's board, competing with dig cover by marginal coverage, not hard-wired.
  - **Metrics (same seeds, before / after):**
    - attacks with 0 / 1 / 2+ blockers;
    - block touch %, and soft-block (touch, not stuff) → dig / transition %;
    - kill % on attacks with no blocker vs with one;
    - the hitter's open-cell count at commit, with / without the partial block;
    - "no-try" rate: attacks where a front-row bot could have taken lanes but stayed down (target < 5 %).

  This **replaces R-054 steps 2–3** (same goal, wider).
- **Milestone:** M7 / AI
- **Human 11:12 AM PST, watching the bots:** "a lot of the bots kind of stay in their zone, but in a practical game of Roblox volleyball the
  other bots assist even on the side they're not on, by pre-diving to where they think the ball is going to go, or covering a cut slam on a
  blocker among other things… it must be something with the decision making."
- **Why it happens (from the code @ 0b6abe2):**
  - Defence is **static**: each non-owner goes to `BotTeam.defenceSpot(position)`, a fixed perimeter spot for its court position. That
    spot never moves for where the attack is coming from, or for where the team's own block stands.
  - **Ball calling starts only after contact.** One owner per ball (BotTeam bids); everyone else holds its spot. There is no backup
    helper and no commitment before the spike.
  - R-054 step 1 showed why that loses: a spike flies 0.25 s. Only a defender already on the right line, or one that **commits before
    contact**, can get there.
  - There is no cover of the cut shot past the block's inside edge, and no one under our own block for the wipe / tool (25 of 371
    blocks landed in the blocker's own court).
  - Cover of our own hitter exists (`BotTeam.coverSpots`) and stays.
- **Rule that doesn't change:** defenders use **only what a player could see**:
  - the set's trajectory once it is in the air;
  - the hitter's position, approach direction, take-off time and facing;
  - the blockers' positions;
  - the score.
  - Never the hitter's chosen aim or target. Put the inputs in one `VisibleAttack` struct and test that the defence function gets nothing
    else (a table test that feeds a struct with no aim field).
- **Spec:**
  1. **Read-based base (perimeter → read defence), pure `BotTeam.readDefence(visible, team) → { [id]: spot }`:** once the set is in the air,
     the hitter is the opponent closest to the set's predicted contact point, approaching. Place the non-blockers:
     - **line** defender on the hitter's line, in the block's shadow edge;
     - **cross** defender on the sharp diagonal past the block's inside hand. This is the "cut" lane.
     - **tip / short** coverage 6–10 studs behind the block;
     - **deep** defender on the most open deep lane.
     Bots on the far side of the court shift over: every non-blocker gets a spot from this scheme, whatever its zone. Assignment is by
     nearest arrival time, the same way as `receiveSpots`.
  2. **Open-lane read and commit, pure `BotTeam.laneOdds(visible, blockers) → { {cell, p} }`:**
     - From the hitter's predicted contact point and the block as it will be at contact (the same projection the hitter uses), score
       every spike cell by how open it is past the block. Turn the scores into probabilities with a softmax (temperature = new TUNE
       `Bot.ReadTemperature`).
     - **At the hitter's take-off** (visible), each assigned defender commits toward the most likely cell in its own area. It starts
       moving then, not at contact.
     - If the best cell is out of running reach but inside dive reach at the predicted arrival, it **pre-dives**: dive pressed so that
       the dive's contact window opens when the ball would arrive (reuse DiveMath; stamina cost as today).
     - A wrong guess is allowed and expected. That's the risk a real pre-dive takes.
  3. **Backup helper:** for every ball, the second-fastest teammate (not the owner) moves toward the owner's contact point. It takes the
     ball if the owner's touch is refused, or if its cost drops below the owner's by `Bot.HandOff` (existing). This is "assisting on the
     side they're not on".
  4. **Block cover:** when our block is up, one back-row player stands 4–6 studs behind the blockers. It plays the tool / wipe that lands
     in our court.
  5. **The attacker stops being predictable, or reads solve it:** today `BotBrain.attackAim` at difficulty 1 always takes the single most
     open cell. A defender running the same lane analysis would read it perfectly. At difficulty 1 the attacker instead picks among the top
     open cells with probability ∝ `exp(margin / Bot.AimTemperature)` (new TUNE, seeded rng, as now). Set the two temperatures so that
     neither side can fully read the other. Report both values with the stats.
  7. **(A-050) The block covers the hitter's reachable contact window, not one predicted spike:**
     - The blocker's take-off and position are chosen to maximise the share of the hitter's reachable contacts that its box seals.
       "Reachable contacts" = the planAttack window of contact times × the open-cell aims.
     - It must hold up against a contact one 1/30 s grid step earlier or later.
     - **Test:** a MatchSim run with the `planAttack` tc grid phase shifted by 1/60 s → block touch % within ±5 points of the unshifted run
       (20 matches).
     - Report the real-margin histogram of blocked spikes: most should be < −0.3 studs, not knife-edge.
  6. **Difficulty knob:** read noise and commit delay scale with `(1 − difficulty)`. At 1 there is no added error, but the lane read is
     still only a probability.
- **Metrics (MatchSim, 20 max-difficulty 6v6 set matches, seeds 8500–8519, with T-089 in):** before / after for:
  - dig %, kill %, block touch %, side-out %, touches per rally;
  - pre-dives (count, and how many guessed right);
  - backup saves;
  - cover saves off our own block;
  - the R-054 `digreach` histogram at contact.
  - Expected: digs from ~1 % up to a real share. Report it, don't tune to a target.
  - 0 invariant failures, replays 0 mismatches.
- **Tests (pure):**
  - `readDefence` places line / cross / tip / deep correctly for hitters at the left pin, middle and right pin, with 1–3 blockers.
  - `laneOdds` sums to 1, the most open cell has the highest p, and it is temperature-monotone.
  - A pre-dive is pressed only when the dive window covers the predicted arrival.
  - The `VisibleAttack` struct test (no aim field reaches the defence).
  - Aim sampling at temperature → 0 equals today's argmax.
- **Studio (Coder A, after T-088):** Bots6 spectate, 10 rallies:
  - defenders visibly shift toward the attack side;
  - at least one pre-dive;
  - a cover player is behind the block;
  - no new rejected touches.
  - Short screen capture.

### T-075 — Move every offline fit / spec to the normalized T062 rig and re-check (T-066 finding)
- **Status:** OPEN (lane B)
- **Milestone:** M6 / animation tooling
- **Why:** T-066 pass 2 found `tests/RigFK` modelled the human's pre-T-062 avatar (HeightScale 1.05); every player now spawns on the normalized
  rig (heights ×0.952, HipHeight 2.0). `serve_fit`, `spike_fit`, `recharge_fit`, `spacing_fit`, `ServeAnim` / `SpikeTwist` / `LegSpread` specs
  and `pose_harness` still use the classic rig, so their floor / contact numbers are ~0.1 off.
- **Spec:** switch them to `RigFK.fk(..., "T062")` (make T062 the default and keep `"Classic"` only if something still needs it), re-run every
  fit and spec, and list each metric that moved (before → after). Anything now out of its gate (soles off the floor > 0.03, palm-on-thigh,
  ball-on-palm, feet spacing, toe-out) → fix the pose value in Config in this task if it's a small refit (≤ ~5° / 0.05 stud), else a Q-###.
- **Tests:** all existing specs green on T062; a RigFK test that the T062 standing height is 5.089 ± 0.01 and HipHeight 2.0.

### T-118 — Owner menu, players / spectators, and keys that never fire while typing (human 8:30 PM PST Nov 29, confirmed 8:35)
- **Status:** **Part A ACCEPTED IN CODE 9:03 PM PST Nov 29 @ 2b1ad42** (menu + key removal + ChatFocus chat-safe input incl. M + spectator camera; 9 rows incl. a chat-safe source lint with 3 caught mutations; check_all 474 s; CI 46356332157 green). A's Studio 2-client session is owed after B + C land; when C's ChatGate lands, `ChatFocus.combine` becomes `ChatGate.typing` (one line, either coder). **Part B ACCEPTED IN CODE 9:30 PM @ 6ee2e7e** (RoleService + RoleRules, OwnerCommand owner-first then strict parse, rally-start hand-off, all-spectating bots-vs-bots, parking, `spectator` refusals in Touch / ActionState / Serve / Technique / Pick, machine never aims at a spectator; Roles.spec 22 rows + 200×40 random sequences + 30/60/144 fps + 6 mutations; sim hash unchanged on the same tree, 32f2b2e4 = HEAD baseline; CI 46359327291 green; Q-060 → A-097 all three readings accepted). **Part C ACCEPTED IN CODE 9:36 PM @ b126ec4** (OwnerGate pure + OwnerService sets NetOwnerUserId; owner_only first in PracticeCommand / PracticeDummies / TuneRequest / HeatMap / ReplayList / ReplayFetch / OwnerCommand; ChatGate + ChatFocus swap; OwnerLint server + client rules with 8 mutations; check_all PASS on the merged A+B+C tree, 1521 tests). **T-118 DONE IN CODE; the human publishes now. The Studio session is deferred (item 5).** A-098: StillpointController's MB1 pick is exempt from the chat lint (a mouse click, it unfocuses chat) — C moves it to the exemption table with that reason. Spec: **GDD §2b**.
- **Human:** "i want it so that i can choose when i want to be a player or not in a menu and with all these keybinds … only me the owner should do
  it, making it a key bind normally makes it pop up while im typing, there should be a little menu that can let me choose between people who are
  players and not cuz i want to spectate while my friend plays". Restated and confirmed (describe-it-back). Friends keep only the Settings menu (M),
  and "when they are typing it doesnt affect the setting menu". Replay (H) is owner-only. Friends can't switch themselves; only the owner can.
- **Contract (fixed now so A, B and C work in parallel; change it only through QUESTIONS.md):**
  - Workspace attribute **`NetOwnerUserId`** (number), set by the server at boot and whenever the Studio owner changes.
  - Player attribute **`NetRole`** = `"Player"` | `"Spectator"`, server-set only, default `"Player"`, kept across respawns.
  - New RemoteEvent **`OwnerCommand`** (client → server), payload `{ kind = "role", userId = number, role = "Player" | "Spectator" }`. Anything
    else is rejected and logged. Bots and drills keep their remotes (`PracticeDummies`, `PracticeCommand`), but the menu sends an **explicit**
    mode (no "next in the cycle").
  - Reject reasons: **`owner_only`** (any owner remote from a non-owner), **`spectator`** (any touch / action / serve from a spectator). Log
    `[NET] <reason> <remote> from <name>`.
- **Part C [lane C] — FIRST (small; A and B call it):**
  1. `src/shared/OwnerGate.luau` (pure): `isOwner(userId, creatorType, creatorId, groupRank, isStudio, studioOwnerUserId)`, as GDD §2b.
     Rows: user game, group game (rank 255 yes, 254 no), Studio first-player, Studio override, unpublished (CreatorId 0) outside Studio = nobody.
  2. Server `OwnerService`: `IsOwner(player)`, sets `NetOwnerUserId`. In Studio the owner is the first player to join; when they leave, the next
     earliest. Add the NetDebug bridge `SetOwner(userId)` (DebugGate only).
  3. **Gate every owner remote on the server** with it: `PracticeCommand`, `PracticeDummies`, `TuneRequest` (fold into `Tune.canEdit`), the heat
     map request, `ReplayList` / `ReplayFetch`, and B's `OwnerCommand`. A non-owner gets nothing and the `owner_only` log.
  4. `src/shared/ChatGate.luau` (pure): `typing(focusedTextBox: boolean, chatBarFocused: boolean): boolean`. `chatBarFocused` =
     `TextChatService.ChatInputBarConfiguration.IsFocused` (the chat bar is a CoreGui box that `GetFocusedTextBox` can't see, which is why keys fire
     while typing in the live game today). `InputGate.passes` takes `typing` in place of `textBoxFocused`.
  5. **Lint row (like ClockLint):** every `InputBegan` / `ContextActionService` bind under `src/client` goes through InputGate / ChatGate, and every
     server handler of an owner remote calls `OwnerService:IsOwner`. A new handler that skips either fails the row. Mutations: drop the gate in one
     handler of each kind.
- **Part B [lane B] — the Spectator role (server):**
  1. Add the `OwnerCommand` remote (NetNames) and its handler: owner-gated (C's `IsOwner`; until C lands, call a local `isOwner` that C swaps),
     validates the payload, sets `NetRole`.
  2. BotService / PracticeService: a Player-role human on side A joins team A at the next rally start (R-056 rules). A Spectator leaves at the next
     rally start, and a bot (Mate) fills the slot. Every human spectating keeps the bots playing (6v6 bots-vs-bots, Bots never turns itself off
     for that). The R-056 "press 4 to join" path goes away; joining is the role.
  3. Park the spectator's character beside the court (outside the free zone, by the antenna, facing the court), with the actions off. TouchService
     / PlayerStateService / ServeService / TechniqueService reject a spectator (`spectator`). The ball machine never targets a spectator.
  4. **Exit table (rows):** role set mid-rally / between rallies / during a freeze / during a replay; spectator respawns; spectator leaves the game;
     owner leaves; Bots turned off and on; all humans spectating; switch back to Player. Plus 30 / 60 / 144 fps rows for the rally-start hand-off.
     **Speed (8:58 PM): no phase-standard sweep for T-118.** One `MatchSim` default-hash run is enough: **ed3b5f37 must not change** (no bot logic change).
- **Part A [lane A] — the menu and the client:**
  1. **Owner button + menu** (one ScreenGui, small, top-left, under the Roblox buttons). It shows only while `LocalPlayer.UserId ==
     NetOwnerUserId`. Three sections: **People** (every player, a Player / Spectator switch → `OwnerCommand`; refreshes on `NetRole` / join /
     leave), **Bots and drills** (the 5 opponent choices + 6 drills, highlighting the server's current values from the Workspace attributes),
     **Tools** (open Tuning, Hitbox editor, Heat map, Replay: their existing panels).
  2. **Remove the keys** P, J, G, H, 4, 5–9, 0 from `Actions` (and from the Settings rebind list). The menu is the only way in.
  3. **Chat-safe input:** every controller with its own key listener (Settings M, Replay, Hitbox, Camera, Stillpoint, TuneMenu, HeatMap,
     Practice, Input) asks ChatGate. Typing in chat moves nothing and opens nothing, **M included**.
  4. **Spectator camera:** while `NetRole == "Spectator"`, the T-117 free camera (add a `spectate` input to `CameraMath.cameraMode`) and a small
     banner "SPECTATING — WASD / Q / E, hold right mouse to look". Switching back eases to the aim camera (the T-117 unlock path).
  5. **(DEFERRED 9:31 PM, human: "no need to test it i can just run it for now im on a time crunch we can test later") — NOT blocking T-118; the human publishes as soon as part C lands and plays it himself. Run this session later, after R-114, and fix what it finds.** **Studio session (2 clients, Rojo synced):** Player1 (owner) sees the button; Player2 doesn't, and Player2 firing `OwnerCommand` /
     `PracticeDummies` / `TuneRequest` by script logs `owner_only` and changes nothing. Owner sets Bots6, then sets himself Spectator: a bot takes
     his slot at the next rally, he flies the camera, Player2 plays 10 rallies with 0 `spectator` rejects for Player2. Typing
     `jghp4567890m wasd` in chat on both clients opens nothing and moves nothing. Owner switches back: joins at the next rally. Captures of the menu
     and of spectating.
- **SPEED (8:58 PM, the human is waiting): commit in slices, each with its checks, as soon as it passes.** C: slice 1 = `ChatGate` + `InputGate`
  change + `OwnerGate` pure + rows (A needs these first), slice 2 = `OwnerService` + server gating, slice 3 = the lint row. B: slice 1 = the
  `OwnerCommand` remote + `NetRole`, slice 2 = lineup / parking / rejects, slice 3 = the exit table. A: slice 1 = key removal + chat-safe input
  (that alone fixes the typing bug), slice 2 = the menu, slice 3 = the spectator camera, then the Studio session. Rows and mutation checks stay
  (quality bar unchanged); only the sweeps are skipped. If two of you need the same file, the later one rebases; don't wait for each other.
- **Order inside T-118:** C's part goes first (rows in ~1 iteration). B and A build against the contract at once; A's Studio session runs after B
  and C land. The Architect re-runs the rows and the lint at review.

### T-119 — Run the slow pre-commit check on the cloud VM (`check_all --host`) (Architect 9:02 PM PST Nov 29, after the human asked about his cloud server)
- **Status:** **ACCEPTED IN CODE 12:46 PM PST Nov 30 @ f1f5b21** (A: exact guarded tree tar over a merge-base worktree, fingerprint before/after on the VM, shared VM lock, local fallback). Live run owed (needs gcloud + `.simhost` on the PC — HUMAN.md). A-111: `--host` goes into CLAUDE.md after the live run.
- **Why:** check_all took 4.5–12 min per commit tonight (743 s for A), with three coders, Studio and a live Roblox session on one laptop. Step 4
  (`tools/test_all`, the whole Lune suite) is most of it, and the VM has many more cores. The VM sits idle unless a sweep runs.
- **What:** `lune run tools/check_all --host` runs steps 1–3 and 5 locally, as now, and step 4 on the VM in .simhost: push the exact tree
  (a temp ref or `git bundle` of HEAD + the uncommitted guarded files as a patch), run `tools/test_all` in its own worktree under the T-105
  VM-wide lock (sweeps and checks queue fairly; a check jumps ahead of a queued sweep), and bring back the result lines. The pass file is written
  only if the remote run tested **the same fingerprint** the local steps saw (compute it on both sides; mismatch = fail, nothing written).
  The last user out stops a VM it started (T-105 rule). If the VM is unreachable or busy for > 60 s, fall back to the local step 4 and say so.
- **Rows:** fingerprint mismatch writes no pass; a remote failure fails check_all with the failing test names; the fallback path; two coders'
  checks at once give both correct results (worktrees); the guard still refuses a commit after an edit made during the remote run. Mutation:
  skip the fingerprint compare → the mismatch row fails.
- **Live check:** one `--host` run on the current tree; report local vs remote wall time and the plain count. Then add `--host` to the
  CLAUDE.md check line via a QUESTIONS.md proposal (CLAUDE.md is the Coders' file; the Architect approves).

### T-120 — Record every live match and analyze it frame by frame (human 11:30 PM PST Nov 29, confirmed 11:35)
- **Status:** OPEN — **Part C ACCEPTED IN CODE 1:55 AM (slices 1–3 + R-123 / R-124 byte cap)** — live use waits on the human's HUMAN.md API-key steps + a re-publish; owed: the first real live report (Architect dispatches live-report.yml once the variable exists). Was: **Part C slices 1–3 IN CODE 1:22 AM** (slice 3 edf45b1: LiveCloud + tools/live_fetch over Open Cloud data stores v2, LiveReport + tools/live_report — Bug! marks first, twitch, rejects, misses, match_stats — and live-report.yml every 6 h); **R-123 major (byte cap / shared storage) + R-124 open before it counts as done**; A-099: goals in the track after R-117. (C: d558018 LiveRecording core; 6a8c7b2 LiveWriter + RecorderService DataStore glue, budget-gated, BindToClose ≤ 25 s, retention sweep; 10 rows); **Reviewed 1:10 AM (scheduled, A–L):** codec / chunk keys (≤ 50 chars, hyphen-less JobId) / JSON-size guard / queue / sweep / BindToClose are right; Roblox API names type-check against luau-lsp's Roblox definitions (CI `checks` green @ 5e90285). **R-123 major** (no byte cap: ~5.9 MB per played hour, and the experience's DataStore storage is shared with settings saves) + **R-124 minor** (index counts dropped chunks) come **before slice 3**. Slice 3's live_fetch lists keys and reports missing chunks as gaps. Slices 3+ (live_fetch / live_report / workflow) follow. **PART A ACCEPTED IN CODE 12:10 AM PST Nov 30** (A, b89c90b: Bug! button + note ≤ 80 chars, `{ kind = "mark", note? }` in RoleRules.parseCommand with exact keys per kind, owner gate before parse, 1 / 2 s, RecorderService:Mark + `Marked` signal for part C, honest "Not marked" toast while nothing records; 5 rows, 9 mutations, check_all PASS 1526). Owed: the light Studio row (HUMAN.md; A's Claude Code on the PC has no Studio MCP yet). Minor **R-120** (silent drop at the cooldown edge) after R-114. **Part C** claimed by C 00:05 (slice 1 = pure codec). B's R-117 adds the twitch detector.
- **Human:** "make sure u record all games that are played outside the studio test aswell and analyze them frame by frame". Restated + confirmed:
  every match on the published game is saved (events + everyone's position several times a second) to the game's DataStore, last 7 days,
  nothing else in the game changes; a tool pulls them and checks them frame by frame (stuck / twitching bots, reachable misses, rejected
  touches) and problems become tasks; an owner-only **Bug!** button in the Owner menu marks the moment.
- **Part C [lane C] — server + tools:**
  1. **Live recording:** RecorderService records in live servers too (today Studio / engine only): the MatchLog v1 events **plus a position
     track** (every player + bot root position, facing, state, at `Config.Recording.TrackHz` 10 Hz, quantised: cm ints, delta-coded) and the
     ball. Write in **chunks** (≤ 1 MB after JSON + compression `HttpService:JSONEncode` + a simple RLE/delta; check the 4 MB DataStore value
     limit with a 2× margin) to DataStore `NetMatchRecordings` v1: key `<yyyymmdd>/<jobId>/<matchN>/<chunk>`; an index key per day
     `<yyyymmdd>/index` (UpdateAsync append: jobId, match, chunks, start / end time, players count, bug marks). Flush every 60 s and on
     match end + `game:BindToClose` (≤ 25 s budget). **Retention 7 days:** set the DataStore entry `expiration`/TTL if available, else a
     server-start sweep that removes day keys older than 7 days (one per server start, budget-safe).
  2. **Budgets / safety:** never exceed the DataStore request budget (`DataStoreService:GetRequestBudgetForRequestType` before each write; queue
     and retry with backoff; drop the oldest chunk with a `[NET] recording dropped` log rather than block gameplay). Recording never yields the
     game loop (task.spawn / a writer coroutine). Studio keeps today's NetDebug dump unchanged. `Config.Recording.Live` true.
  3. **`tools/live_fetch.luau`** (Open Cloud DataStore API: list keys by day prefix, get entries; key from env `ROBLOX_API_KEY`, universe from env
     **`ROBLOX_LIVE_UNIVERSE_ID`**) → `.cache/live/<day>/<jobId>-<match>.jsonl` (MatchLog v1 + `track` lines). **`tools/live_report.luau`**: runs
     `tools/match_stats` + the T-094 missed-reachable detector + R-117's stuck / twitch detector + every rejected touch, per match, with the
     **Bug! marks listed first** (±10 s around each mark, frame by frame: every actor's position / state / task). Output markdown +
     JSON.
  4. **Workflow `live-report.yml`** (workflow_dispatch + a schedule every 6 h): fetch the last 24 h, run the report, upload it as an artifact
     and write the summary. The Architect reads it and turns findings into R-### items.
  5. **Rows:** chunking round-trip (track encode/decode exact to the cm), the 1 MB / 4 MB guards, budget queue (writes wait, never block,
     oldest dropped with the log), BindToClose flush, retention sweep picks only > 7-day keys, the Open Cloud request builders (no network in
     rows), the report on a recorded Studio match + a synthetic twitch. Mutations as usual.
- **Part A [lane A] — the Bug! button:** in the Owner menu (owner only), one press → `OwnerCommand { kind = "mark", note = <optional ≤ 80
  chars> }` (extend `RoleRules.parseCommand` / OwnerService gate: owner only, rate limit 1 / 2 s) → RecorderService writes a `mark` event
  {by, t, frame, note} and flags the index. A toast "Marked — the next report starts here". Rows + the payload table.
- **Human action (HUMAN.md):** add DataStore read permission for the **test spike** universe to the existing API key, and add the repo
  variable `ROBLOX_LIVE_UNIVERSE_ID`.

### T-121 — Switch a coder between the PC and the laptop remotely (human 11:38 PM PST Nov 29)
- **Status:** OPEN — **DONE IN CODE @ 435782e (C); the 12:12 AM live check-in's "ACCEPTED IN CODE" is withdrawn by the scheduled review: R-118 major** (a failed hand-over push leaves the clone on the wip branch; the next launcher then pushes the WIP commit to main or skips the host write, and a conflicted pull reports "pushed") + R-119 minor (secret files in `git add -A`). Rules / rows / sandbox run reviewed: the normal path is sound (watcher every 60 s, kill via the job's PID tree, reset only after the WIP push, never-twice apply). Live PC ↔ laptop check owed (human's machines). Was: lane [C], FIRST for C.
- **Human:** "when im only on my computer i want to run all three but when i leave and take my laptop ill only run b and c then use my laptop
  for A when im at my location we need to find a way to remote cancel the A bot so i can run it on my laptop too". The PC stays on 24/7.
- **Rule (PROTOCOL, file `coord/hosts/<lane>`):** one line, the `COMPUTERNAME` that runs that lane (+ a time). Missing file = any computer.
- **What:**
  1. **Launchers** (`tools/start.ps1` for A, `tools/start-b.ps1` / C): on start, write `coord/hosts/<lane>` = this `$env:COMPUTERNAME`, commit
     `human: Coder <lane> now runs on <name>` and push (pull --rebase + retry; commit-guard exempt: coord only). Then, if
     `origin/wip/<lane>-*` from another computer exists and the clone is clean, apply it (`git diff main...origin/wip/<lane>-<other> | git
     apply --3way`), print what it applied, and leave the branch for the human to delete. Then start the loop as today.
  2. **Loop** (`tools/coder-loop.ps1`): a watcher every 60 s (also at each iteration start) runs `git fetch` and reads
     `origin/main:coord/hosts/<lane>`. If it names **another** computer: stop the running claude process, commit everything uncommitted
     (code + coord) to branch `wip/<lane>-<this computer>` (force-free: a new branch each time, `-<yyyymmdd-hhmm>` suffix if one exists),
     push it, switch back to a clean main, release the lane's claim in CLAIMS.md with a line "(moved to <other>; WIP on wip/…)", push, print
     "Coder <lane> moved to <other>. This window can be closed." and exit. Rojo / Studio are left alone.
  3. **Remote switch without a launcher:** the human can tell the Architect in chat ("move A to the laptop") and the Architect writes the host
     file; or from a phone, edit `coord/hosts/A` on github.com. Both work because the loop reads origin, not the local file.
  4. **Rows (Lune, pure parts):** host parse (missing / same / other / garbage → treated as "any"), the wip branch name picker, the claim-release
     line, the apply-only-when-clean rule. **Live check (on the human's machines, owed):** start A on the PC, then on the laptop: the PC's A
     exits within 2 min with its WIP on a branch, the laptop's A applies it. Report in STATUS + HUMAN.md how to use it.

---

### T-123 — Faster loops without losing checks: smaller reads, no bookkeeping commits, affected-tests pre-commit, early-stop sweeps (human 2:40 PM PST Nov 30)
- **Status:** **PART 3 STOPPING RULE ACCEPTED IN CODE 2:10 AM PST Dec 1** (C 1bd047a, CI green; A-123: keep the α / m last look, quote both lines). Every phase-standard comparison now uses `--early-stop default` (or the task's margins). **Remaining:** only the Architect's 24 h commit count vs 305 (~3 PM PST Dec 1). **PART 3 SLICES 0b / 0c / 0d ACCEPTED IN CODE 7:10 PM PST Nov 30** (C, 1121116 / 5b78ee4 (+ A's e2dc63c spec fix, R-158) / f400dcd; CI green on 9bf634e): `--same` smoke checks (header minus sha / configHash, every event line, stops at the first differing phase); input-hash baseline cache (match_record's static closure + rokit.toml + per-phase argv with params by content; a hit re-runs one seed × phase bit-identical or drops the entry); `--metrics-only` digests give the log run's hashes / tables (8 × 4: 113 → 93 s, 55 → 3.7 MB). Slice 0a: CRN switch default off (A-115). **Remaining: the stopping rule (C, claimed) + its replay check.** **PART 2 AMENDMENT (content-hash result cache) ACCEPTED IN CODE 4:16 PM PST Nov 30** (C, f77daa4; **CI green** checks + slow 1–3, re-checked by the 5:10 PM hourly; residual not raised: a non-spec module that memoizes a computed-path read in a module-level table would hide that read from later tests' dep lists — none exists today; keep `fs` reads in specs / at call time): TestCache (static closure + recorded fs reads; process / outside-repo / budget rows never cached; failures never cached), shared dir outside the clones, check_all uses it by default, `--full` / CI / `--host` don't; 15 rows incl. end-to-end + mutations. check_all 266 s → **16 s** on a cached tree. C is on part 3 (slice 0a = CRN). **PART 2 (require-graph selection) ACCEPTED IN CODE 3:50 PM PST Nov 30** (C, c07277b; CI green): TestImpact graph (424 modules, path-literal reads, DYNAMIC_OK list), smoke set, full fallbacks, `--select`, check_all affected / `--full`, CI full suite + failing-test summary, CLAUDE.md block; mutation row. Measured step 4: tools change 350 → 4.5 s, BotBrain 350 → 216 s, Config = full. **The 3:45 PM amendment (content-hash result cache, shared across clones) is claimed by C (30705fa)** — it is what cuts the BotBrain / Config / post-rebase cases. **PART 1 ACCEPTED IN CODE 3:06 PM PST Nov 30** (A, da156a0; CI was queued at review — re-check): per-lane STATUS-A/B/C (seeded with each lane's open-item entries) + CLAIMS-A/B/C, STATUS / CLAIMS / RUN_RESULTS / answered Qs archived verbatim in `coord/coder/archive/`, coder-prompt reading diet + "STATUS in the code commit, no sha follow-ups", coder-loop.ps1 headers and lane_host / lane-host.ps1 moved to CLAIMS-<lane>, CoordFiles lint + CommitGuard rows. Coder-side coordination went 16,334 → 1,827 lines. Owed: the 24 h commit count vs 305 (Architect measures ~3 PM Dec 1). Was: OPEN — **part 1 lane [A]** (offline; A's Studio work waits on MCP anyway), right after R-150 + R-151. **Parts 2 + 3 lane [C]**, right
  after the T-097 part 2 slice C is in. The human chose all four speed-ups (AskUserQuestion, 2:40 PM: "Shrink reading, No bookkeeping commits,
  Affected tests only, Early-stop simulations"). The Architect side of part 1 is done (2:45 PM): TASKS / REVIEWS / ANSWERS / STATE history moved
  verbatim to `coord/architect/archive/` (TASKS 4434 → ~1300 lines, REVIEWS 3292 → ~380, ANSWERS 1403 → ~790).
- **Why (measured 2:35 PM on main):** 305 coder commits in 24 h, 59 of them bookkeeping only ("STATUS sha after rebase", "final sha", "check_all
  after the rebase"). `check_all` averaged **319.7 s** over the last 38 runs. Each coder job reads ~25,000 coordination lines (STATUS.md alone
  14,398) before it starts. **None of these changes removes a check:** the full suite still runs on every push (CI), and a borderline sweep
  still runs to 60 × set.
- **Part 1 — reading diet + no bookkeeping commits (lane A; tools/ + coord/coder/ only):**
  1. `git mv coord/coder/STATUS.md coord/coder/archive/STATUS-to-2026-11-30.md`; same for CLAIMS.md and RUN_RESULTS.md (results of X-001..X-011).
     New **`coord/coder/STATUS-A.md`, `STATUS-B.md`, `STATUS-C.md`** and **`CLAIMS-A.md`, `CLAIMS-B.md`, `CLAIMS-C.md`**: each coder writes only its own
     lane's files (no more STATUS.md rebase conflicts between lanes). Seed each STATUS-<lane> with that lane's newest entry for every item still
     open in TASKS / REVIEWS (copied verbatim), and each CLAIMS-<lane> with its unreleased claims. QUESTIONS.md: move every Q that has an A-### to
     `coord/coder/archive/QUESTIONS-answered.md`; keep the open ones. `RUN_RESULTS.md` restarts empty with a pointer.
  2. **`tools/coder-prompt.md` step 3** reads only: TASKS.md down to the first `---` (rules + order lines) **plus** the `### T-###` section of the
     item it picks (grep, don't read the file whole); REVIEWS.md (open items only now, short); ANSWERS.md entries the item cites (grep by ID,
     plus the newest ~5); its own `STATUS-<lane>.md` last ~150 lines; all three `CLAIMS-*.md`. **Never read `coord/**/archive/**` whole: grep it
     for an ID.** Same text in the coder-loop.ps1 / .sh header if it names STATUS.md / CLAIMS.md, and in PROTOCOL's wording (the Architect has
     updated PROTOCOL.md already).
  3. **The STATUS entry goes in the same commit as the code.** Heading `### T-### — DONE (Coder X)` with no sha (the commit's own subject starts
     with the ID; the Architect reads the sha from `git log`). That commit also releases the claim. **No follow-up commits** for "STATUS sha",
     "final sha" or "checks after the rebase": when a rebase before the push brings in code, re-run the checks, push if green, and put one line
     ("post-rebase check_all green, <n> tests") at the top of your **next** STATUS entry. Claims stay a one-line commit (they prevent double
     work), but into `CLAIMS-<lane>.md`. The commit guard already lets a coord-only change through and doesn't fingerprint coord/** (T-113),
     so adding STATUS to a checked commit needs no second check — confirm it with one CommitGuard row.
  4. **Rebase note for B and C when part 1 lands:** a rebase that hits "STATUS.md deleted in HEAD, modified by you" → put your new entry into
     your own `STATUS-<lane>.md`, `git rm coord/coder/STATUS.md`, continue. Same for CLAIMS.md. Say it in your STATUS.
  - **Rows:** CommitGuard row "code + coord/coder/STATUS-A.md in one commit after check_all → allowed; then a STATUS-only edit → allowed";
    a lint row in the existing coord-format spec (if any; else a tiny `tests/CoordFiles.spec`) that STATUS-<lane> headings end with their own lane.
  - **Measure and report:** lines read by step 3 for a typical item (before / after), and the commit count of the next 24 h vs 305.
- **Part 2 — affected tests before a commit, the full suite on every push (lane C):**
  **⚠ AMENDED 3:45 PM (C claimed part 2 at ~3:1x; read this before building): content-hash result cache instead of diff-only selection.**
  An audit found (a) `Config.luau` is in 157 of 179 spec closures, so a diff-based selection runs nearly everything for any Config edit;
  (b) some specs read files with `fs.readFile` / `process.exec` (EngineCloud, OwnerMenu, the lint specs) that a require graph can't see.
  Build it this way instead:
  - **Dynamic dependencies (Ekstazi-style):** tests/run wraps `require`, `fs.readFile` / `fs.readDir` and `process.exec` while a spec runs and
    records the exact files it touched (plus the runner / Lune version). Key = hash of (spec file + every touched file's bytes + the runner).
  - **Result cache** `.cache/testcache/<key>` = pass + duration. Before running a spec, recompute its key from the recorded dependency list:
    unchanged and passed → skip ("cached"). Changed, new, or never recorded → run (and re-record). A spec that fails is never cached.
  - **Shared between the three clones** on the PC: a cache dir outside the clones (`%LOCALAPPDATA%\ProjectNET\testcache`, override with an env
    var), written atomically (temp + rename, never under src/). Keys are content hashes, so sharing is safe.
  - **After a rebase** only specs whose inputs the rebase changed re-run — this is where most of today's 34 re-runs/day go.
  - The require-graph selector from items 1–2 is then only the fallback for specs with no recorded list yet; the full-run fallbacks in item 2
    still apply. `--full` ignores the cache. CI ignores the cache (full suite, always).
  - **Extra rows:** a spec that reads a fixture file re-runs when only that fixture changes; a flaky / wall-clock-budget row is marked
    `nocache` and always runs; a mutated module two requires down → the dependent spec re-runs and fails.
  1. Pure `tests/TestImpact.luau` (+ spec): the require graph of `src/**`, `tests/**` and `tools/**` (parse every `require(...)` the way the test
     runner resolves it, Rojo paths included). Input: changed files (`git diff --name-only $(git merge-base HEAD origin/main)` + staged + untracked
     under the guarded roots). Output: every spec that reaches a changed file through any number of requires, every changed spec, and a fixed
     **smoke set** (CommitGuard, the default-hash MatchSim row, the fast tier's Config sanity rows; coder picks ≤ 30 s, listed in the module).
  2. **Full run instead** (no selection) when: the graph can't resolve a require in a changed file; a changed file is outside src / tests /
     tools (rokit.toml, selene.toml, stylua.toml, `*.project.json`, `.github/**`); the test runner / test_all / CommitGuard itself changed; or
     the selection is > 60 % of the specs anyway. Print why.
  3. `lune run tools/check_all` = stylua + selene + analyze (all files, as now) + **affected test_all** + rojo build; `--full` = today's run.
     The pass file records the mode and the selected spec list; the commit guard accepts either pass for the same fingerprint. check_all
     prints `[check_all] affected: <k> of <n> specs (<reason>)` so STATUS can quote it.
  4. **Safety net:** `ci.yml` keeps running the **full** suite on every push to main (it does today; don't change that). Add a ci.yml step
     summary line with the failing spec names. **Rule (into PROTOCOL by the Architect when this lands):** a red CI on main is a blocker for the
     coder whose commit turned it red; it fixes it before anything else. The Architect checks CI on every check-in.
  5. **CLAUDE.md:** replace the four-line check block with `lune run tools/check_all` (affected by default, `--full` before a release / when
     asked) + "CI runs the full suite on every push; a red main is your blocker". The human approved the change at 2:40 PM.
  - **Rows:** graph over fixture files (A requires B requires C: change C → specs of A, B, C selected; change an unrelated D → only D's spec +
    smoke); Rojo-path and `script.Parent` requires; a changed `tests/helpers` module selects its dependents; each full-run fallback; **mutation
    check:** flip one sign in a module two requires below a spec → the affected run fails that spec.
  - **Measure and report:** check_all wall time on the PC for (a) a one-file tools change, (b) a BotBrain change, (c) a Config change, before /
    after, and the specs selected. (b) still pulls in MatchSim's slow specs; that's expected; say the number.
- **Part 3 — early-stop phase-standard comparisons (lane C, tools/sim_sweep + a pure tests/SeqTest module):**
  **⚠ AMENDED 3:45 PM (sim audit, 20-seed test + simulation of the stopping rules):** do these first, they are cheaper than the stopping rule:
  - **(0a) Turn CRN on in sweeps.** match_record / sim_sweep never set `crn` (T-108's streams exist). With CRN off the two arms' side-out was
    uncorrelated (r −0.15, SD of the difference 11.0 over 20 seeds); with CRN on r +0.38, SD 8.3 → ~40 % fewer seeds for the same CI.
    Confirm on 60 seeds × 4 phases (report r and the paired SD both ways); if confirmed, CRN on is the default for every comparison. It
    changes hashes: new default hashes reported once, old hashes kept as `--crn 0`.
  - **(0b) Hash checks with a smoke run:** a "flag 0 / refactor, nothing changed" claim = 8 seeds × 4 phases bit-identical to the cached
    baseline, plus CI's own default-hash rows. 11 of B's 22 sweeps in 48 h only proved "unchanged".
  - **(0c) Baseline cache by input hash, not sha:** key = hash of the sim's inputs (src/shared bot / sim modules, Config, params file, seeds,
    phases, length, fps). An unrelated commit on main no longer forces a baseline re-run (6 re-runs in 48 h). Verify a cache hit by re-running
    one seed.
  - **(0d) `--metrics-only`:** compute the metrics while the match runs and skip writing the full log (−18 % per set); re-record only the
    seeds a report needs (deterministic).
  - Then the stopping rule below, **with** an equivalence / futility stop (with no real effect, efficacy-only stopping saves nothing) and a
    correction for the number of metrics declared. Looks every 5 seeds are fine (simulated mean seeds at a 5-point effect: 23 vs 29 with 4 looks).
  1. `--phases 4 --against <dir> --early-stop <metric>:<margin>[,...]` (declared up front on the command line, never chosen after a look). The
     sweep runs seeds in **looks of 10 sets** (all 4 phases each), in the same seed order as a full run, so a stopped run is exactly the prefix
     of the full one (row). Max 6 looks = the current 60 × set.
  2. After each look, per declared metric: the paired difference (this − baseline) clustered by seed, as `PhaseSweep` does now. Stop with
     **"differs"** when |z| crosses an **O'Brien-Fleming** boundary for 6 looks at two-sided α 0.05 (pre-computed constants in Config-free
     `SeqTest`, documented); stop with **"same within margin"** when the repeated-confidence interval at that look lies inside ±margin
     (two one-sided tests). Otherwise go on; at look 6 the verdict is the plain 95 % CI, as today. Report the look, n sets, the estimate and the
     adjusted CI.
  3. **Hash checks fail fast:** a run that is supposed to be bit-identical (flag 0, refactor) stops at the first set whose hash differs from the
     baseline's and says which set. An identical claim still needs all 60.
  4. **Rows:** 10,000 synthetic null runs (difference 0, the real per-set SD) → "differs" ≤ 5.5 %; a true 3-point side-out difference stops
     before look 6 in most runs (report the share); the prefix row; the boundary constants against a published table to 3 decimals.
     **Replay check:** the last 5 real 60 × set comparisons in STATUS (A-101's gate, A-108's tempo rule, R-110, …) run through the rule from their
     per-seed files: report the look each would have stopped at and whether the verdict matches the full run's. A mismatch → keep the full
     60 for that decision type and say so.
  - Coders B and C use `--early-stop` for every phase-standard comparison once accepted, quoting the declared margins (default side-out
    ±1.5 points, kill / dig ±2 points unless a task says otherwise).
- **Acceptance:** [ ] part 1: per-lane files, prompt diet, STATUS in the code commit, rows; measured lines read and commit count [ ] part 2:
  TestImpact + rows + mutation; check_all affected / --full; CI full suite intact; CLAUDE.md block; measured times [ ] part 3: SeqTest + rows;
  replay check on 5 real comparisons; sim_sweep `--early-stop` documented in its header.


### T-125 — Per-iteration metrics for the coder loops (workflow audit 3:45 PM PST Nov 30)
- **Status:** **ACCEPTED IN CODE 5:49 PM PST Nov 30** (A, 5020a5f; CI green): json output + same LOOP_RESULT rule, IterLog rows + mutation, iter_report; also fixed a T-124 Loader.override bug. **Owed:** the loops only use it after their next restart (the human's); then the iter_report table in STATUS-A. Was: OPEN — lane [A], after T-124.
- **Why:** nobody can see where an iteration's time goes, so every speed-up is a guess. Claude Code's headless mode reports it.
- **Spec:** run each iteration with `--output-format json`; parse `LOOP_RESULT` from `.result` (same behaviour as now); append one line per
  iteration to `logs/iterations-<lane>.jsonl` (gitignored): start, end, `duration_ms`, `num_turns`, token / cache-read counts and cost if
  present, LOOP_RESULT, HEAD before / after. A tiny `tools/iter_report.luau` prints per lane per day: iterations, median duration, turns,
  WORKED / IDLE counts. The loop must keep working if a field is missing.
- **Acceptance:** [ ] json mode with the same LOOP_RESULT handling [ ] jsonl log [ ] iter_report output pasted in STATUS after a few hours.

### T-126 — The owner edits hitboxes (and tuning) in the live game; it applies to every player in that server (human 6:55 PM PST Nov 30)
- **Status:** **ACCEPTED IN CODE 7:10 PM PST Nov 30** (A, 02c2293; CI was running): Tune.canEdit(isStudio, allowLive, isOwner), AllowLiveTuning true, TuneService gate = OwnerService:IsOwner (creator path + PlaceOwner removed), client tools follow, OwnerLint rows. Owed: the 2-client replication row in Studio + the human's live check after republish. Was: OPEN — lane [A] NEXT. Small. Human: "make it so i the owner can
  change hitboxes in live games and it apply to all players".
- **Today:** the Hitbox Editor and Tuning are Studio-only: `Tune.canEdit(isStudio, Config.Debug.AllowLiveTuning = false, isCreator)` in
  TuneService:47, TuneMenuController:355, HitboxEditorController:937. Live, the owner menu says "not available to you here".
- **Spec:**
  1. **Live access = the owner only** (`OwnerGate.isOwner` by `Config.Owner.UserId` = Peter3ta, T-122), not "place creator" and never a
     friend. New `Tune.canEdit(isStudio, allowLive, isOwner)` = `isStudio or (allowLive and isOwner)`; set `Config.Debug.AllowLiveTuning = true`.
     The server (TuneService) decides on every request with the same rule (the authority); the client only hides / shows the tools.
     Remove the creator path (`PlaceOwner.isCreator`) from this gate (T-122 said revisit when live tuning is turned on: this is it).
  2. **Applies to everyone in the server:** the server already owns Tune values and replicates them (Tune.Changed on every client, bots read
     through Tune): confirm with a 2-client row that a hitbox change by the owner reaches the other client's hit checks and visuals at once,
     and that bots use it on their next plan.
  3. **Per-server, not saved:** a new server starts from the published Config. The editor shows a short note "Live change — this server
     only; Export to keep it" and keeps its Export button (the text for tools/tune_apply). On the owner leaving, values stay as they are for
     the rest of that server (say so in the note).
  4. **Safety:** TuneList ranges and the existing type / rate checks stay; a friend firing the remote gets `owner_only` (malformed-payload
     + non-owner rows); the hitbox debug visuals stay owner-only.
- **Rows:** canEdit table (studio / live owner / live friend / live owner with the flag off); TuneService refuses a non-owner live; the
  owner's change replicates (2 clients in Studio, Clients and Servers); a OwnerLint-style row that no client path grants access without the server.
- **Then tell the human** (HUMAN.md) to republish, and how to use it: Owner menu → Tools → Hitbox Editor in the live game.
- **Later (not this task, asked the human 6:55):** keep the owner's live changes across servers (a DataStore) with a "Reset to published" button.

### T-128 — A solid net for players: nobody walks, dives or jumps through to the other side (human 7:14 PM PST Nov 30)
- **Status:** **ACCEPTED IN CODE 9:15 PM PST Nov 30** (A, 95b5e18; CI running at review; Studio rows run by A): CollisionService + CollisionGroups (root-only wall, characters never collide with each other, NetWall ↔ Default off), wall from Config, dive lunge cut at the wall, bots clamped to |X| 0.6 (Court.netClear). Was: OPEN — lane [A], small. Human: "add a hitbox for the net so players cant go
  through it". Today the net is a mesh with CanCollide false (CourtService:15) and nothing stops a character crossing X = 0.
- **Rules (Architect's reading; told the human, he can correct):**
  1. An invisible solid wall in the net plane (X = 0), covering the court width + `Court.NetOverhang` on both sides, from the floor to
     **well above the highest jump apex** (net top + RunMaxHeight + margin; a Config number, e.g. `Net.WallTop`), thin (`Net.WallThickness`,
     ~0.4 studs). So players can't walk under, dive through or jump over to the other side.
  2. It stops **characters only** (players, bots, practice dummies): a `CollisionGroup` "NetWall" that collides with "Characters" and
     nothing else. **The ball never touches it** (BallService's own net / tape rules stay the only ball physics), nor do replay rigs,
     spectators parked off court or hitbox visuals.
  3. **Arms may reach over** (a block or a hit over the net is legal): only the character's body collides; set the wall to collide with the
     root / torso parts only, or keep R15 limbs in a non-colliding group (they are CanCollide false today; keep it so).
  4. **Bots and the sim obey it too:** BotDriver / MatchSim clamp every bot root to its own side (`|X| ≥ wall half-thickness + root
     half-width`) on run, glide, lean and dive; a planned target across the line is clamped on its own side. Report the default hash change
     (expected only if a bot ever crossed; if it never did, the hash stays — say which).
  5. **Not a fault by itself:** pressing against the wall is not a net touch; the existing `NetTouchFault` rule (GDD 3.13) stays as it is
     (check it doesn't start firing on wall contact; a row).
  6. **Added 8:12 PM (human): no player-to-player collision.** "turn collision off for players, whenever u dive u crash into another
     player and it messes stuff up." Characters (players, bots, dummies) never collide with **each other** (the "Characters" group doesn't
     collide with itself), but still stand on the floor and still hit the net wall. Set on every character part at spawn / respawn /
     avatar load (and parts added later, e.g. accessories), on the server. Touches, blocks and hitboxes are unaffected (they're our own math,
     not physics). Row: the collision-group table includes Characters ↔ Characters = false; Studio: two players / a bot dive through each
     other with no bump.
- **Rows:** wall geometry from Config (top above the run max apex, full width + overhang); collision-group table (character ↔ wall yes, ball
  / replay rig / visual ↔ wall no); BotDriver clamp at 30/60/144 fps for run, glide, lean, dive toward the net; MatchSim 0 roots across.
  **Studio:** a player walks, sprints, dives and full-charge running-jumps into the net from both sides — never ends on the other side; a
  block reaching over still touches the ball; the ball still crosses / hits the tape as before.
- **Then** HUMAN.md "republish" line.

### T-129 — Dives go 50 % farther (human + his tester, 7:5x PM PST Nov 30)
- **Status:** **ACCEPTED 7:46 AM PST Dec 1** (R-172 closed: dive stats 0 / 0 / 0 in Studio, CI green on 221728b) — **Studio rows PASSED 7:10 AM PST Dec 1 (A 3f4cef4: lunge 21.82–21.89 studs, peak 118–120 studs/s, standing at +1.20 s; net row never crossed at 60 / 30 fps, worst bounce 0.137; pose timeline identical to 14 — "lean-and-skate" for the first ~14 studs, reported not changed, fine). R-172 step 1 in (B 48789e4); ACCEPTED when R-172 step 2 + its Studio stats row pass.** Earlier: **IN CODE 6:10 AM PST Dec 1 (B 367b2dc, CI green), not accepted yet: R-172 (major) + the Studio rows (A claimed 949aad6).** Checked: `Dive.Distance` 21, Duration 0.35 (peak 120 studs/s), TouchService comment + Dive / HistoryStamp rows re-pinned; A-127 all items — the R-070 row pins Dive 14, the contrast row's `BotBrain._noStickyForTests` is read only at the auction's `stickyIntercept` call site (default false, restored on error), MAX_RALLY 180 + long-rally counts in every summary (> 60 s: 1 of 240 sets, max 60.1 s), JumpSet floor + mutation; HUMAN.md line. **New default hash bf8c1c09** (vs 32ea16e8: kill −13.7, dig +12.4, side-out −1.5 no verdict). R-172: the root-report bound still assumes the lunge's average speed (every human dive now falls back to the server root). Was: **B, done in WIP (`coord/coder/wip/T-129-B.patch`), blocked only on Q-082 → answered by A-127 (4:10 AM PST Dec 1): pin Dive 14 in the R-070 row + a contrast check; MAX_RALLY 180 and the JumpSet tight-pass row accepted.** Numbers in the WIP: default hash 6b632273, kill −13.5, dig +12.5, side-out −0.6 (ns). Studio rows (A, after it lands) in A-127. Was: **first free coder** (any lane), small. Human: "make dives go a longer distance id say 50 percent farther".
- **Do:** `Config.Dive.Distance` 14 → **21** (TuneList range: widen the max if 21 is outside it). Keep `Dive.Duration` 0.35 (the dive gets
  faster, as a longer lunge in the same time); if the dive pose / pancake fit (T-106) or the dive box (`BoxForward`, `HitWindowAfter`) look
  wrong at 21, say so in STATUS with numbers, don't silently change them. Bots use the same Config: their dive reach grows too (no
  handicap; PERFECT BOTS) — re-pin rows that pin 14, report the new default hash and the 60 × set dig / side-out change vs the current
  default (`--early-stop` if landed). HUMAN.md "republish" line. Studio row when MCP is up: a dive covers ~21 studs, lands, recovers.

### T-130 — The Stillpoint ability must not bypass blocks (human 7:5x PM PST Nov 30)
- **Status:** **ACCEPTED IN CODE 9:42 PM PST Nov 30** (C, 161ffe6): rows (a)–(d) + map = block + mutations; **0 bypasses**, no fix needed; new tools/pick_block_share for the 60 × set share; a sim-vs-live note for B (defenders go passive after a pick in MatchSim). CI red only from the STATUS heading lint → R-160. Was: OPEN — lane [C], after T-127. Human: "check to make sure that using the ability
  doesnt bypass blocks". (His tester also said the bots "cut through blocks" — include bots' spikes in the check.)
- **Check, with rows:** a Stillpoint spike (freeze → pick → hit, `CheckSpikeContact` + the post-freeze spike) whose path crosses a raised
  blocker's box at the net is **blocked exactly like a normal spike** at the same contact point and power (BlockResolve on the rewound
  path, T-089; the freeze window, A-049): table rows for (a) a blocker in the air before the freeze, (b) a blocker rising during the
  freeze, (c) a blocker landing during it, (d) a pick whose straight path misses the box but whose real (curved / dropping) path crosses
  it. Same for a bot's spike (MatchSim) and a normal player spike (control). Also check the coverage map: a **blue** (open) cell must not
  sit behind a blocker's box on the real path (if it does, that's the map lying, fix the map).
- **Result:** if any row shows a bypass → fix it in the same unit (server is the authority) + mutation; else report "no bypass" with the
  table. Either way, report the share of Stillpoint spikes blocked vs normal spikes over 60 × set (bots).

### T-131 — Matches: best of 3 sets (25 / 25 / 15, win by 2), teams swap sides after every set (human 8:05 PM PST Nov 30, confirmed)
- **Status:** ✅ **ACCEPTED 11:08 PM PST Nov 30 (live; recorded 11:15 scheduled)** — slices 1 / 2a / 2b in code (C d6d364c, 79409ab, e5ea169; CI green) + the 2b Studio rows (A 454b32e, Play Solo, 40 rallies, 0 errors, lag 0.1 row clean). **Owed: the human's 2-client look** (HUMAN.md, MCP runs Play Solo only). History: OPEN — **slice 1 ACCEPTED IN CODE 10:10 PM PST Nov 30** (C, d6d364c, CI green: pure `Rules.newMatch / setTarget / setWon / matchPoint / firstServer / sideOf / teamOn`, 11 Rules rows incl. 24-24 → 26-24, 14-14 → 16-14, 2-0, 2-1; MatchSim `matchFormat` + `length match` with the side swap, replay-identical + mutation; `length set` hash **04d098c6 unchanged**). GDD 3.13 updated. **Slice 2a claimed by C** (live flow) per **A-119**; slice 2b = the physical side swap of humans; owner set-score Studio row owed (lane A). Was: OPEN — **lane [C]** (server MatchService / Rules + a scoreboard line; A does the HUD bits if C can't test them), after T-130.
- **Rules (human-chosen):** sets 1–2 to **25**, set 3 (deciding) to **15**, every set **win by 2**, match = first to **2 sets**. After each
  set: both teams **swap court sides** (every player, bot and the serve order), a short pause (`Rules.SetBreak`, ~5 s, a "Set 1 — Team 1"
  banner), the scoreboard shows sets won + points. Set 3: first serve by the team that didn't serve first in set 1. Match end → existing
  `MatchEndDuration`, then a new match.
- **Config:** `Rules.SetsToWin = 2`, `Rules.PointsToWinSet = 25`, `Rules.DecidingSetPoints = 15`, `Rules.WinBy = 2`, `Rules.SetBreak`; the
  pure Rules module decides set / match end (table rows incl. 24-24 → 26-24, 14-14 → 16-14 in set 3, 2-0 and 2-1 matches).
- **MatchSim** plays the same format when asked (`length match`), so bot sweeps can run full matches; side swap must not change bot hashes
  for `length set` runs (rows).
- **Studio (A):** a quick owner-command "set score 24-23" debug (owner only) to see a set end, the swap, the banner, set 3 to 15.

### T-132 — Auto positions 1–6 before every serve + the owner locks a player's role (human 8:05 PM PST Nov 30, confirmed; image "AUTOS")
- **Status:** OPEN — **slice 2 Play Solo rows PASSED 2:10 AM PST Dec 1** (A e03a7f3: spot + 0.25 s fade, side-out rotation to the serve spot, rolelock L → slot 6, FadeTime 0 = no fade, set swap mirror, lag 0.1 one jump at +0.148 s with no snap back). Still owed: the 2-client fade look + R-163 bumped-human row (second human needed), the hold question (HUMAN.md). Was: **slice 2 ACCEPTED IN CODE 1:10 AM PST Dec 1** (C 92241be, CI green: `rallySpot` (server left to the serve code, R-056 extras 3 studs deeper on the role line), `BotService.autoPlace` after the roster / placeHumans / SettleAll / ClearAll and before the start formation, bots at rest then their base task, humans via `PracticeService:Place` only when `moves` (> 0.5 stud) + `Net.AutoPosition` to that player only, client fade on RenderStepped dt (`Match.FadeTime` 0.25, TuneList); R-163 fixed + CLOSED; roster logs say Team 1 / 2; no sim event change). **Owed:** A's Studio rows from STATUS-C (incl. lag 0.1 and FadeTime 0 / AutoPositions off; the 2-client fade look goes to the human with the T-131 one). **Decision on C's note:** the human server keeps GiveServe's z = 0 serve spot (practice shares it; the server may walk the baseline before the toss anyway) — no change unless the human asks. Still open: the hold question (HUMAN.md), B's start-formation call. Was: **slice 1 ACCEPTED IN CODE 11:08 PM PST Nov 30** (C acffd8f, CI green; re-checked 11:15: `Match.Spots` vs the image —
  1 / 6 / 5 back at x 0.7, 2 / 3 / 4 front at x 0.25, r +0.6 = the team's right; `slotAt` = clockwise side-out; 5-1 families; libero =
  back-row middle; `rolelock` owner check + rate limit + exact-key parse). **R-163** (minor): a bumped human takes the slot the lock left.
  **Next:** C slice 2 teleport + fade per **A-121** (+ R-163, "Team 1" log text); hold until the toss only if the human says so (A-121
  addendum, HUMAN.md). **A**: owner menu People-tab role lock (send `{ kind = "rolelock", userId, role }`, show `NetRoleLock`) + the owed
  Studio rows in STATUS-C. **B** (later): bots start on the auto spots (phase standard vs the default hash). Was: OPEN — **lane [C]** server part (positions + teleport), **lane [A]** owner-menu part (role lock UI); B checks bots use the same
  spots. After T-131.
- **Rules:** before every serve (and at set start) every player and bot on court is **teleported to their rotation spot** 1–6 for their
  team (the human's image: back row 1 / 6 / 5 right-to-left, front row 2 / 3 / 4, mirrored on the other side; the serving team's spot 1
  is the server behind the baseline). Players rotate clockwise when their team wins the serve back (real volleyball). **Roles:** outside
  (OH), middle (MB), opposite (OPP), setter (S), libero (L); the default is the standard 5-1 order around the rotation. **Owner role lock:**
  in the owner menu (People tab) the owner can set a player's role **permanently** for that server (stays across rallies / sets / rejoin in
  the same server); a locked role keeps its position family (e.g. a locked OH always lines up at an OH spot of the current rotation, a
  libero replaces the back-row middle). Unlocked players and bots fill the rest. Teleport is a short fade (no physics fling); a player can
  move freely once the serve is tossed.
- **Config:** spot coordinates per position as fractions of the court (from the image), `Match.AutoPositions = true`.
- **Rows:** spot table for both sides, rotation after a side-out, role lock survives rotation and set swap (T-131), libero swap, owner-only
  remote (`owner_only` for friends), bots read the same spot table (B, sim hash may change — report it).

### T-133 — Player assists ("coyote time"), players only; bots stay godly (human 8:05 PM PST Nov 30, confirmed)
- **Status:** OPEN — **lane [C]** (server touch rules + InputLogic), after T-132 (or earlier if C is idle). The human's tester: receives had to
  be "pitch perfect" while the bots never miss.
- **Rules (human-chosen: wider receive timing + longer dive window; NOT a taller box):**
  1. **Receive late grace:** a player's receive release that comes up to `Receive.LateGrace` (start 0.08 s) after the ball left the
     receive box still receives (server: the rewound ball path in [t − LateGrace, t] intersects the box at the player's rewound root);
     the existing 0.5 s early buffer stays.
  2. **Dive window:** for players, the dive box stays live `Dive.PlayerExtraWindow` (start 0.1 s) longer at the end of the dive (on top of
     `HitWindowAfter`).
  3. **Players only:** bots never get these (PERFECT BOTS: no change to bots either way); the server applies them by the toucher being a
     real player. Both numbers in TuneList so the owner can adjust them live (T-126).
- **Rows:** −3…+3 frames around the box exit with and without grace (30 / 60 / 144 fps), a bot gets no grace, dive extra window, malformed
  / spoofed timing still refused (clamps stay). Report how many of the last live recording's misses (if T-120 data exists) would have been
  saved.

### T-134 — B self-toss: a practice ball in your hand, hold left click to charge, release to toss it straight up (human 8:05 PM PST Nov 30, confirmed; video)
- **Status:** **ACCEPTED IN CODE 9:48 PM PST Nov 30** (A, 11c883c; Studio rows run; CI running at review): client-only practice ball (never reaches the server, so it can't score / be touched by others; trade-off: others don't see it — Q-073 proposes a replicated version), gate table + mutation. Was: OPEN — lane [A], after T-128.
- **Rules (human-chosen: anytime no rally is live):** pressing **B** (bindable in Settings, chat-safe) puts a ball in your hand (the serve
  hold pose) when no rally is live (practice, between rallies, off court). **Hold LMB** to charge, **release** to toss it straight up;
  higher charge = higher toss (toss height range in Config, e.g. 8–22 studs above the hand, like the video). Then you play it like any ball
  (receive, set, spike, dive). Each player's practice ball is **their own**: it never counts as the match ball, never scores, can't be
  touched by others or bots, disappears after it lands (or on a second B press), and is removed the moment a rally starts.
- **Rows:** the B gate (rally live → refused with a reason), charge → height table, release timing (−3…+3 frames), only the owner of the
  practice ball can touch it, cleanup on rally start / leave / respawn, rate limit + malformed payload. Studio: toss, then set / spike it.

### T-135 — Ball-physics editor: free camera at the baseline, watch a spike / set / receive, adjust how the ball flies (human 8:05 PM PST Nov 30)
- **Status:** **ACCEPTED 7:46 AM PST Dec 1** — slice 2 (A cc95229, window + free cam Baseline / Behind / Side, Spike / Set / Receive, sliders / Advanced / Reset / Export, Studio captures), slice 3 (A 883379a, corner client row → Q-078 / A-122) and R-164 (corner draw split, closed) all in. Not built (fine unless the human asks): a running approach in the spike demo, drag-the-aim-point on the court. Earlier: **slice 1 ACCEPTED IN CODE 10:10 PM PST Nov 30** (A, 415d0dd: pure `BallPhysicsEdit` + Config.BallPhysicsEditor + 8 rows incl. the line vs RK4 ≤ 0.05 and two mutations; `tools/corner_spike`: no corner physics bug, numbers re-checked by the Architect). **Slice 2 claimed by A** (window, free cam, demo rig, owner-only Export / Reset via TuneRequest, Studio captures + the corner-spike client row per **A-118**). Was: OPEN — **lane [A]** (client tool + Tune), big, after T-134; works in Studio and live for the owner (same gate as T-126).
- **The human's words:** "a kind of free cam mode like with hitbox editor where im looking at the player spike from the baseline and spiking
  in the air straight right, and ill be able to adjust the curvature and drop and distance the ball goes the same way i adjust hitboxes and
  i can also change where the character is looking to adjust the physics for how the ball acts when im spiking up or down … do the same with
  setting and receiving; simplify the menu so its easy for people to understand but make sure its customizeable to same degree".
- **Spec:**
  1. Owner menu → Tools → **Ball Physics**. Opens a **free camera** (hitbox-editor style) placed at the baseline looking down the court,
     and a **demo player** (stand-in rig) at a chosen spot. A **mode** switch: **Spike / Set / Receive**.
  2. The demo repeats the move on a loop (Spike: running jump + spike at the apex, straight ahead; Set: forward set; Receive: a served
     ball received), and draws the ball's **predicted path** (a line + landing marker) that updates live as values change.
  3. **Aim controls:** the demo character's **look direction** (yaw left/right, pitch up/down sliders, or drag the aim point on the court),
     so the owner sees how the ball flies when spiking up, down, cross-court or line.
  4. **Simple panel first:** a few plain-language sliders per mode mapped onto the existing BallFeel / TouchMath numbers:
     **Speed** (power), **Drop** (gravity scale), **Float / Drag** (air drag), **Curve** (how much the path bends down late = drag vs gravity
     balance), **Arc** (launch angle bias), **Distance** (target distance where the model has one, e.g. set / receive). Each simple slider
     changes its underlying Tune paths; an **Advanced** toggle shows every underlying Tune path (the full TuneList group: BallFeel.Spike.*,
     Spike.*, Set.*, Receive.*, …) with their real names and ranges, so it's exactly as customisable as the tuning menu.
  5. Changes are live Tune values (TuneService, owner-only, apply to the server like T-126) with **Export** (tools/tune_apply text) and
     **Reset mode** buttons.
  6. **Also investigate the tester's note** "it's weird when u hit it far corners, it moves unnaturally": compare a straight spike with a
     max-cross-court spike at the same power: is the horizontal drag / speed cap / AimError making corner shots slow down or bend oddly?
     Report the two trajectories (numbers) in STATUS and propose a fix as a Q if it's a physics bug.
- **Rows:** slider → Tune path mapping table (round-trip, ranges), the predicted path equals the real flight (BallSim) within 0.05 studs at
  10 sample times for each mode, look pitch / yaw → spike direction, owner-only, Export text parses in tune_apply. Studio captures of each
  mode.

### T-136 — C call wheel: the player calls his set (Quick / Medium / High), set to his spot along the net (human 9:5x PM PST Nov 30, confirmed)
- **Status:** OPEN — **part 1 lane [A]** (client wheel + remote + server call state + teammate display), **part 2 lane [B]** (the bot setter
  honours the call), after A's T-134 and B's current T-096 step. Human: "hold c which pops up a wheel in thirds, i drag and let go at top left
  for quick, drag and let go at top right for medium, drag and let go at bottom middle for high"; the set "should always go to the direction
  the player is in on net … dont set really far back if the player is there … and the x axis should trace as well".
- **Rules (restated to the human 9:4x PM; tempo method confirmed):**
  1. **Hold C** (bindable, chat-safe, owner-free: every player) while your team has the ball (our side, before the setter's touch) → a
     **wheel in thirds** appears at the mouse: **top-left = Quick, top-right = Medium, bottom-middle = High**. Drag toward a third and
     **release C** to call it; release in the centre dead zone = no call. While the wheel is open the camera doesn't turn (mouse drives the
     wheel). Calls outside that window are refused with a reason.
  2. **Where:** the set target is **at the net in front of the caller's position along the net** (his lateral coordinate, clamped to the
     court), at the normal attack depth for that tempo (the existing tempo targets' distance off the net), **never deep** even if the caller
     stands far back. The target **tracks the caller sideways** until the setter's touch (re-planned each frame), then locks. (Default reading
     of "x axis should trace": sideways tracking; if the human meant depth too, he'll say.)
  3. **Who sets it:** a bot setter on the caller's team uses the call (tempo + target) for its next set — **part 2 (B)**: through the
     T-096 tempo machinery, active for player calls even while `Bot.SetByTempo` is 0 for bot-to-bot play; the bot still makes a perfect set
     (PERFECT BOTS) to the called spot / tempo; if the pass makes the called set impossible, it sets the nearest feasible tempo to the same
     spot and the caller sees "Called Quick → Medium". A **human setter** sees the call as a small marker + label ("Peter3ta: Quick") at the
     target on the net (part 1).
  4. Only the caller's team sees the call. One active call per team; the latest call from a front-row hitter wins; the call clears at the
     set touch, a dead ball or a side-out.
- **Rows:** wheel sector math (angles → tempo, dead zone, release outside); the call window (states → allowed / refused reason); server
  validation (type / rate limit / team / malformed); target = net-line point at the caller's lateral, clamped; tracking until the touch then
  lock; part 2: bot setter sets the called tempo to the called spot within 0.5 studs, fallback rule, team-private. Studio (A): hold C, the
  wheel, each third, a bot setter delivers Quick / Medium / High to you while you move along the net.

### T-158 — Attack value: calibrate the set / ape value against real outcomes, behind `Bot.AttackCal` (Architect 9:10 AM PST Dec 3; A-150 addendum's "own flag")
- **Status:** **CLOSED 3:03 AM PST Dec 4 by its stop rule (A-176): `Bot.AttackCal` KILLED (kept)** (C a23f943, CI green; confirmed by the 3:07 AM
  scheduled review). The on-policy refit passes calibration (thirds 29.4 / 45.8 / 57.8 %) but the phase standard doesn't pay (side-out +0.3
  [−0.8, 1.4], kill −0.1, dig +2.2 [1.2, 3.2]; 93 % of good passes to the middle). C's bot-file permission below has lapsed. Was: OPEN — **lane C**, after the A-133 run in flight and A-156's QuickCharging measurement. This task names its bot-file edits:
  C may change **only** `BotTeam.setValue`'s value line, `BotBrain.apeValue`, and the setplan audit write in BotBrain's set branch
  (`w.setAudit` fields). The new logic goes in the new module below. B stays out of those three call sites until this is accepted.
- **Why:** B's ApeCalib table (cbc3045, pre-T-155) shows the value is not tied to outcomes:
  - Set attacks are charged **2.6 blockers on average, but only 23.5 % are block-touched**.
  - The value runs backwards: sets valued < 0.2 (n 21511) kill **43.2 %**, sets valued 0.2–0.5 (n 841) kill **27.2 %**.
  - The value is `SetValue[option] − BlockerCost (0.6) × blockers who could close in time` (BotTeam.setValue). The blocker term outweighs the
    option bases (0.8–1.2), so the set choice is mostly "fewest blockers who could close", at a size that has nothing to do with what a
    blocker does to the kill.
  - Apes inherit the same term. A-152 capped apes at 0 blockers to get around it (A-150 steps 3–4, C a343910), but clean apes still kill
    48.5 % vs the set's 51.2 % off a ≥ 0.90 pass, so the ape still can't be judged fairly.
- **Step 1 — the table on the current default (logging only, flag-0 IDENTICAL):**
  - setplan logs the chosen option, its `blockers` and its tempo (nil when the field doesn't apply). Skip any field that's already logged.
  - New `tools/attack_calib <logdir>` + `tests/AttackCalib.spec`. Match each set attack to its setplan with ApeCalib's rule (reuse that
    module; don't copy it). Bins: option (outside / opposite / middle / pipe) × blockers charged (0 / 1 / 2 / 3) × pass (good ≤
    `Bot.PassQualityRadius` / bad) → n, kill %, block-touch %, dug %, error %, mean value. Apes come from one `Bot.Ape` 1 +
    `Bot.ApeMaxBlockers` 3 arm (seeds 8500–8519 × 4 phases), binned by blockers × quality (< 0.5 / 0.5–0.8 / ≥ 0.8). Cells with n ≥ 50 count.
  - Logs: `a150base` (flag 0, 60 × 4 on 6e8d3d97) if it has the fields, else a 20-seed flag-0 re-run (8500–8519 × 4).
  - Rows: the bin edges, one set attack matched to its own plan, flag-0 sweep IDENTICAL (`--same`).
- **Step 2 — the calibrated value (`Bot.AttackCal`, default 0, TuneList 0 / 1):**
  - New pure `src/shared/AttackValue.luau`: `AttackValue.set(option, blockers, bad): number?` and `AttackValue.ape(quality, blockers): number`.
    **Flag 0 returns the old formulas exactly:** `SetValue[o] − BlockerCost·n`, `+ OutOfSystemBonus` on a bad-pass outside, the middle on a bad
    pass = nil, and `ApeValue·q − BlockerCost·n`. BotTeam.setValue and BotBrain.apeValue just call it.
  - **Flag 1 (value = predicted kill share):** set = `Bot.KillBase[option] × Bot.BlockKeep[n + 1]`, ape = `Bot.ApeKill × quality ×
    Bot.BlockKeep[n + 1]`, with `BlockKeep[1] = 1` and the table non-increasing. Fit by least squares weighted by n on step 1's good-pass cells
    with n ≥ 50. Put the fitted numbers in Config.Bot, with the fit's hash and seeds in the comment, plus TuneList entries. In STATUS, report each
    cell's residual (real − fitted kill). Flag any residual > 5 pt on n ≥ 200: that is a missing term (tempo, dig), so report it but don't add it here.
  - **Bad pass:** the middle stays forbidden. If outside / opposite / pipe each have n ≥ 50 on bad passes, fit their own `KillBaseBad`. Otherwise
    keep `OutOfSystemBonus × (mean KillBase / mean old SetValue)`. Say which.
  - `Bot.ApeTouchDiscount` / `Bot.ApeMargin` keep their numbers; at flag 1 they mean kill-share points. Say what that is in STATUS; no retune here.
- **Rows:**
  - AttackValue spec: flag 0 equals the old formula bit for bit on the grid option × n 0–3 × good / bad; flag 1 = KillBase × BlockKeep; BlockKeep
    non-increasing; a bad-pass middle is nil at both flags; quality 0 → ape value 0 at flag 1.
  - **Calibration row (the point of the task):** take a built flag-1 log (seed 8500 CRN, 40 rallies, or the smallest log that gives 3 bins with
    n ≥ 30). Bin set attacks by their value into tertiles. Real kill % must not fall from bin to bin (tolerance 3 pt). **Mutation:** the values
    negated → the row fails.
  - Flag-0 sweep IDENTICAL (`--same` vs the default at that time).
- **Step 3 — phase standard:** flag 1 vs the default at that time (6e8d3d97 unless A-155 has flipped), 60 × set × 4, `--early-stop default`.
  **Flip** only if it pays under A-150's rule (kill or side-out CI above 0, no metric CI below 0 past its margin). Report the set mix before / after
  (% outside / opposite / middle / pipe) as well, because the human will see it. After a flip, one new-hash commit, then `Bot.Ape` 1 at cap 0 and
  at cap 3, one arm each against the new default. Flip the ape only if it pays.
- **Playtest:** none while the flag is 0. After a flip, A runs a 3-minute Bots6 look: sets don't all go to one hitter, and 0 errors.

### T-167 — Input: device detection by `PreferredInput` + a plan for the new Input Action System (research, human 1:00 PM PST Dec 3: "do them all")
- **Status:** OPEN — **lane A**, after T-166. Small.
- **Why:** `docs/research/library/ENGINEERING_GUIDE.md` §5. The Input Action System is fully released (Jun 2026). Default player scripts
  switch in early 2027 and the old ones are removed around mid-2027. `UserInputService.PreferredInput` is the right way to detect devices.
- **Do:**
  1. Replace `TouchEnabled` / `KeyboardEnabled` device guesses with `PreferredInput` (plus its changed signal). Rows on a stub.
  2. Write a migration plan in STATUS-A for `InputController` → InputContext / InputAction: what maps 1:1, what needs work (charge holds,
     buffers), and the risks. The Architect turns it into tasks; **no migration in this task.**
- Hash unchanged. Studio: one check that keyboard and gamepad still work (owed if Studio is down).

### T-166 — Profiling and debug UI: adopt LibMP for live MicroProfiler labels; prototype one Iris debug panel (research, human 1:00 PM PST Dec 3)
- **Status:** OPEN — **lane A**, after T-165 part 2.
- **Why:** `OPEN_SOURCE_LIBRARIES.md` (top recommendations 2 and 3).
  - LibMP is Roblox's official MIT MicroProfiler API and works in live games (Oct 2026).
  - Iris is an MIT immediate-mode debug UI with no dependencies.
- **Do:**
  1. **LibMP:**
     - vendor it (pinned version, license header kept);
     - make the existing `PerfProbe` labels also show in the MicroProfiler (BallService.step, BodyAnimator, BotService heartbeat,
       Stillpoint map);
     - zero cost when off (row).
  2. **Iris:**
     - vendor it (pinned, license kept);
     - build **one** owner-only, read-only panel listing every `Bot.*` / `Anim.*` flag and its value, behind the existing owner gate.
     - Report whether porting the bigger owner menus would be simpler. **No port in this task.**
- Hash unchanged. Studio: one capture of the panel, and a MicroProfiler capture showing our labels.

### T-165 — Ball readability and touch timing grades: spike trail + squash, early / good / perfect / late feedback (research, human 1:00 PM PST Dec 3)
- **Status:** OPEN — **C** part 1, then **A** part 2. Values in TuneList; the human tunes the feel.
- **Why:** `ANIMATION_AND_FEEL.md` ideas 8 and 9. The ball's speed should read at a glance, and players learn timing from feedback.
- **Part 1 (C):**
  - `TouchMath.timingGrade`: early / good / perfect / late, from the hitbox-sweep fraction at contact and the distance to the hitbox centre.
    Thresholds in Config.
  - Sent to the toucher only, in the existing touch echo.
  - Rows plus a mutation. Hash unchanged: feedback only, never changes the ball.
- **Part 2 (A):**
  - **Trail:** only above a speed threshold (Config, ≈ spike speeds); width and length ∝ speed.
  - **Squash:** 2–3 frames on a spike contact, along the velocity, volume kept.
  - **Grade feedback:** a short sound pitch and a small ring per grade, owner toggle.
  - Plain shapes, nothing copied. Landing marker unchanged (human later).
  - Studio captures (t165-*).

### T-164 — Charge wind-ups for receive / set and a receive recoil (research, human 1:00 PM PST Dec 3)
- **Status:** OPEN — **lane A**, after T-163.
- **Why:** `ANIMATION_AND_FEEL.md` ideas 5 and 6. The spike already winds up during its charge (T-078). Receive and set should too, so the
  first frame after release is already the action. A catch with push-back reads as weight.
- **Do:**
  - **Wind-up:** the receive / set pose builds with the charge 0 → 1 (like `PoseMath.spikeWindupWeight`); release starts from it.
  - **Recoil:** platform and torso pushed back ∝ incoming ball speed (cap in Config), spring decay.
  - Client pose only, hash unchanged. Rows: monotone in charge and speed, plus mutations.
  - Studio captures (light vs hard ball).

### T-163 — Smoother poses: inertialization instead of cross-fades; a landing dip scaled by fall speed (research, human 1:00 PM PST Dec 3)
- **Status:** OPEN — **lane A**, after T-162.
- **Why:** `ANIMATION_AND_FEEL.md` ideas 3 and 4 (Bollo's Gears of War inertialization). Snap to the new pose and decay the *offset* with a
  spring, instead of blending two poses.
- **Do:**
  - Replace the 0.12 s hold-pose cross-fades with a per-joint offset spring, half-life `Anim.InertialHalfLife` ≈ **0.05 s** (TuneList),
    behind `Anim.Inertialize` (0 = old cross-fade).
  - **Landing dip** ∝ vertical speed at touchdown (capped), with springs on pelvis height and torso pitch. Half-life form, so it's
    framerate-independent.
  - Rows:
    - same pose at 30 / 60 / 144 fps within a tolerance;
    - a bounded joint jump on a pose switch;
    - mutations.
  - Studio before / after captures (dive → recover, hard landing). Flip to 1 if the pose_bench cost is in budget.

### T-192 — Apply the human's picks of 11:50 PM PST Dec 4 (`coord/architect/PICKS.json`, answered)   [lane A unless marked]
- **Status:** OPEN. Each item is small. Fold it into the named task when that task runs, or do it alone in a STANDBY slot.
- **Now (A, one Config commit plus rows; flags handbook 07):**
  - `Anim.IdleBreath.LegRise` **0.1**.
  - `Anim.ArmReach` **1** with `Anim.Reach.Lean` **10**: this **flips the flag** (FLIPPED, `decide:` the human, pick `arm-reach`), which frees a ledger slot.
- **Camera (A, its own small task, after T-187):**
  - keep `ShoulderRight` 1.5 (no change);
  - **keep the camera framed on high sets:** decouple the orbit from the aim above +20° of pitch, so the aim keeps pitching while the camera stays ≥ 2 studs high and ≥ 9 back (MOTION_STAGING_CAMERA §9). Rows: identical aim; framing at +30° and +45°.
- **Hitbox visuals (A, small):** only your own in matches, everyone's in practice.
- **Into T-184:** spike landing = **slow sink, SPIKED-like** (about 0.4 s to the low point, ANIM_ATTACK §3's option). **No minimum wind-up**: spikes stay instant, and the remote-spike "start from the cocked key" visual stays.
- **Into T-186:** **idle fidgets yes** (`Anim.IdleFidget`, only while no ball is live) and **idle with weight on one leg, yes**.
- **Into T-188:** the **ball sticks 1–2 frames to the hitter's own hand** on their spike (G1, hitter's screen only, then `ReconcileTime` catches it up), and **anime impact flashes off by default**, as a Flash-effects option.
- **Into T-180:** capture the run at Bob **0.2 and 0.35**; the human picks after seeing both (pick `run-bob` stays pending for the capture). The run cycle switches on after T-180 (pick `run-cycle-on`).
- **T-193, lane C:** the seeded receive error.
- **Process:** the human answered "No" to auto-defaults, so a pick never takes its default on its own; it waits for him.

### T-194 — Spike and Stillpoint VFX pass 2: wind-up, layered impact, fade, trail; the Stillpoint activation (human 11:30 PM PST Dec 4)   [lane A]
- **Status:** OPEN, lane A. **Part 1 (pure FxMath + Config.Anim.Fx) in code** (A d6abf87, CI green, 1:55 AM PST Dec 5). Next: part 2 (pooled spike views + trail + settings), part 3 (Stillpoint), then the texture uploads and the six-view Studio captures. It takes over T-188's spike and block impact rows; T-188 keeps the other touches and reuses this pooled-emitter code.
- **Read first:** `docs/art/vfx/SPIKE_STILLPOINT_VFX.md` (audit, design, rules, knobs) and `docs/art/vfx/pass2/recipe.json` (**every layer's numbers**: texture, size / colour / transparency curves, LightEmission, lifetime, count, orientation, ZOffset, offset, emit time). Also the `vfx-flipbook` skill (`docs/skills/`).
- **Assets:** upload, as **Image** (T-178 route: Studio MCP `open_cloud_invoke`, `docs\art` folder):
  - `pass2/impact_burst_4x4.png`, `shock_ring_4x4.png`, `stillpoint_lines_4x4.png`, `core_flash.png`, `spark_streak.png`;
  - `docs/art/vfx/run_smear_2x2_v3.png` (it replaces the old sheet for T-170).

  Put the ids in `Config.Anim.Fx.Textures`. Until they are uploaded, the code falls back to today's puff (same behaviour).
- **Build** (client only, cosmetic, hash unchanged):
  1. **Pooled emitters made in Init** (no Instance per contact), in `ContactFeedback` or a new `SpikeFx` / `StillpointFx` view, with pure maths in `shared/FxMath.luau`: the layer timings, the per-viewer distance compensation `clamp(dist / 12, 1, Max)`, the aligned-viewer test (camera forward within `AlignedAngle` of the ball's direction → the ZOffset −8 variant) and the remote fixed charge size.
  2. **Spike:**
     - the wind-up (`charge_lines` + `charge_core` at the hitting hand while SpikeCharge holds, own size from the charge, remote fixed 2.1, `Clear()` at contact);
     - the impact at contact: core (own screen only, 3 frames), then at t = 0.03 the burst + shock ring (VelocityPerpendicular) + 5 sparks on fanned child attachments + the floor ring;
     - all timed under the existing 3-frame HitStop;
     - **the trail:** a speed-gated Trail on the drawn ball for 0.6 s after a spike (`Trail.Width` 0.9 → 0, `Life` 0.15, the pink → violet → clear sequence, LightEmission 0.5), cleared on a new path, practice reset or replay (BallRenderer).
  3. **Stillpoint:**
     - on activation (FreezeController's freeze, including the hitter's predicted one), **tween the grey grade over `Stillpoint.GrayTween` 0.15 s** instead of snapping, and play `sp_core`, `sp_ripple`, `sp_floor` and `sp_lines`. Everything ends before the map tween does;
     - on the pick, a small floor ripple on the chosen cell;
     - on the release, an outward ripple while the saturation tweens back.
  4. **Settings:** behind `ImpactEffects` (on); the core flashes behind `Flash effects` (on; full-screen impact frames stay out). At `SavedQualityLevel` ≤ 3: core + burst only.
- **Rows:**
  - FxMath timing, distance compensation, the aligned test, remote charge size (no power leak), budget counts (≤ 15 particles alive per spike);
  - mutations;
  - reset, death and rally end clear every emitter and the trail (L6);
  - 30 / 60 / 144 fps give the same timings (L5).
- **Studio verification (handbook 08 pose / VFX captures, six views), at 1080p:**
  - front (opponent), side, top-down, behind, the gameplay camera, and 2 clients;
  - distances 8 / 20 / 40;
  - frames at t = −0.2, 0, 0.05, 0.12, 0.22, 0.35;
  - for a full-power spike, a 0.3-charge spike, and a Stillpoint activation + pick + release.
- **Checks to make in Studio, and report:**
  - (a) the ball is never covered after t = 0.05;
  - (b) the ZOffset −8 variant isn't hidden by a blocker or the net (if it is, try −3 and say so);
  - (c) HDR / bloom doesn't wash out the sky (lower the LightEmission if it does);
  - (d) the texture direction under VelocityParallel / VelocityPerpendicular is right;
  - (e) PerfProbe on the low-end preset: under 0.5 ms a frame for the effects;
  - (f) labelled before/after pairs against today's puff (L7).

  Send the pairs to the human, and list in STATUS every tuning value that needs his eye.

### T-193 — Predict the receive error: shared seed so receives stop swerving (human pick `receive-seed`, GAMEFEEL_RESPONSIVENESS §3.4)   [lane C, netcode]
- **Status:** **IN CODE** (C 6c2831d, CI green via 42239fe, hash a9923504 unchanged, 2:15 AM PST Dec 5). Accepted once A's Studio row (no swerve at lag 0 / 0.1, server error = predicted) passes.
- **Do:** the server's receive direction error for a player's touch is drawn from a seed both sides know: a per-rally seed sent in PlayerState, plus the touch count of the rally. The client's prediction draws the same error, so the predicted path matches the server's and there is no 0.1 s swerve.
  - Bots and the sim keep their own RNG path, so `--same` stays IDENTICAL and the hash is unchanged.
  - The seed changes every rally and is only sent to the receiving player's team.
- **Rows:**
  - client and server error agree for the same seed and count;
  - different rallies give different errors;
  - the error's distribution is unchanged (KS check over 10k draws against the old RNG);
  - mutation: an unsynced seed fails the agreement row.
- **Studio (A batch):** a receive below full charge shows no visible swerve after contact, at lag 0 and 0.1.
- **Risk noted (the human accepted it):** a modified client could read its error ahead of time. It is small, because the error is bounded and the player can't change it.

### T-191 — Load the VFX and SFX skills in the coders' sessions (`docs/skills/`)   [lane C, small]
- **Status:** **ACCEPTED** (C f9c0020, CI green, 1:30 AM PST Dec 5). Archive at the next scheduled run.
- **Do:** copy `docs/skills/vfx-flipbook/` and `docs/skills/game-sfx/` to `.claude/skills/<name>/`, so every Claude Code session in the repo loads them. Add a `check_all` row checking that the copies match `docs/skills/` byte for byte; the Architect owns the source, and the copies are kept in sync. Lane A uses `vfx-flipbook` for T-170, T-188 and T-169.2, and `game-sfx` for T-189.
- **Accept:** a session in the repo lists both skills, and the sync row fails when a copy drifts.

### T-189 — Camera, audio and haptics feel (`GAMEFEEL_CAMERA_AUDIO_HAPTICS.md` §3, §6)   [lane A; C may take the pure math]
- **Status:** OPEN, after T-188. Needs T-187's unshaken-aim fix first.
- **Camera:**
  - `CameraMath.shake(trauma, t)`: a 3-axis Perlin rotation with trauma²; rows at 30 / 60 / 144 fps.
  - A `CameraFeel` Config table holding the per-action trauma (receive, block, dive, serve, a kill nearby).
  - An FOV punch added on top of the player's FOV setting, capped.
- **Audio:**
  - `FeedbackMath.touchSound(kind, power, incoming, grade)`: volume and pitch tiers plus a random ±0.5 semitone; rows that it rises with power and the spread is bounded.
  - Layered sounds per kind, wind-up and pass-by whooshes, the whistle, ambience, a crowd that grows with rally length.
  - SoundGroups (Effects / Crowd / UI), with the crowd ducked under impacts.
  - The **assets** need the human (his ear, uploads; the Splice connector if he connects it). Until then, use tiers of the existing sound.
- **Haptics:** a `HapticController` with Custom `HapticEffect` waveforms per action, a support gate, and off when the setting is off.
- **Settings tab:** a screen-shake slider (migrating `CameraKick`), a Flash effects toggle, a Haptics toggle, an Audio section and ReducedMotion defaults. Comfort caps as in §4.
- **Accept:**
  - the aim is identical with shake on and off;
  - a capture strip per action;
  - each value the human has to tune is listed in STATUS (by ear / eye / hand).

### T-188 — Impact recipe system (`GAMEFEEL_IMPACT_VFX.md` §3, §6)   [lane A]
- **Status:** OPEN, after T-187. All visual, client only, hash unchanged.
- **The tier function:** `FeedbackMath.impactTier(kind, speed, grade?, isLocal, dist)`, pure, with its values in `Config.Feedback.Impact`. Specs: the hierarchy (spike > block > serve > set > receive; perfect > good > late), remote ≤ local, and mutations.
- **Effects:**
  - the burst flipbook (`VFX_ART` §4) plus streak sparks (`VelocityParallel`), drawn **behind the ball**; the old puff stays only as the low-memory fallback;
  - **ball squash**, which needs a mesh ball because a `Shape = Ball` Part stays uniform;
  - a speed-gated trail, cleared on hide, new path, practice reset and replay, with the spike tint;
  - **hit-stop by tier:** dive added, a 1-frame hold on set and receive, both players hold on a stuff block, plus a vertical micro-shake;
  - a flash on our own character (a Highlight, ≤ 8 % lift);
  - a small camera kick on our own stuff block and on a hard perfect receive (≤ 0.5°);
  - remote effects scaled down;
  - an `ImpactEffects` setting.
- **Accept:**
  - 30 fps captures of every recipe row, local and remote;
  - a frame check that the ball is never covered;
  - phone PerfProbe numbers within §5's budget.

### T-187 — Game-feel quick wins (`GAMEFEEL.md`; `GAMEFEEL_RESPONSIVENESS.md` §3)   [lane A; while A is down, C may take the items that need no Studio]
- **Status:** **ACCEPTED** (2:15 AM PST Dec 5; Studio batch A 4d0c6bf; leftover captures carried in T-194's Studio session; the cursor row is the human's optional 30-second check). Archive at the next scheduled run. Earlier status: OPEN. **Part 1 (items 1 / 2 / 3 / 6 / 9) reviewed and in code** (A cabd139, CI green on 01f28bd, 12:15 AM PST Dec 5). **Part 2 (items 5 + held-pose blend) ACCEPTED** (bdd2e22). **Part 3 (item 4, press acknowledgement) in code** (A 9a14643, CI green, 1:20 AM PST Dec 5); owed: the live fire-on-entry row with a real ball, after T-179. **Part 4 (item 7 failure feedback + the predicted / corrected grade) in code** (A 62116a2, CI green via 00e43a7). **Code-complete; ACCEPTED when the batched Studio captures land.** Owed for part 1: the focused-window **cursor** aim row (shift lock off, cursor off centre, `KickProbe:Fire(1)`: `GetAim` unchanged within 0.05°; A's row only exercised the look path), and the item 6 / serve sound / puff frames in part 2's 30 fps capture batch. **Part 2 next:** items 4, 5, 7, 8 + the Accept captures. **First game-feel task.**
- **Do:**
  1. Add `Serve` to `Feedback.Kinds`: the serve is silent today.
  2. Move the puff so it sits behind the ball, never on it.
  3. **`GetAim` casts from the unshaken camera and the base FOV.** A row checks that the aim is identical with the kick on and off. The Architect approves this as a fix, not a gameplay change.
  4. **Press acknowledgement**, needed because of T-179's 0.5 s window:
     - a `PressAck(kind)` on the press frame plays a 2–3 frame "commit" micro-pose plus a soft tick, and flashes the charge bar;
     - the armed hold stays visible until the touch fires or whiffs;
     - a spike released before the ball arrives holds cocked, then swings when the ball enters (or whiffs when the window expires).
  5. Spike one-shot `offset = contactAt − 1/60`, so the hand, the thump, the kick and the hit-stop line up. Receive and set contact keys are already in T-185.
  6. `BallRenderer:RedrawNow()` after a buffered or automatic fire, so it doesn't wait a frame (Architect-approved; R-006 order kept).
  7. **Failure feedback in matches:**
     - a whiff plays a swish and shows "EARLY" or "LATE 40 ms";
     - a rejected touch shows a fizzle and the reason;
     - low stamina pulses the stamina bar red;
     - **T-165 part 2:** show the timing grade, predicted at fire time and corrected by the server.
  8. Shorter blend-ins (0.06–0.08 s, ease-out) for holds the player starts (stance, SetReady, block, dip). Keep the blend-outs.
  9. The stamina bar drops instantly on a predicted spend.
- **Accept:**
  - 30 fps captures: press → feedback on the same frame;
  - a measured spike sound-to-contact offset ≤ 1 frame;
  - a test that no feedback waits on the server.

### T-186 — Defense and athletic animation pass (`docs/research/library/ANIM_DEFENSE_ATHLETIC.md`)   [lane A]
- **Status:** OPEN, lane A, after T-185. Visual only; items tagged GAMEPLAY there are not part of this task.
- **Block:**
  - apex lean toward the net with a slight pike (Root −9, Hips +12, Knees −12, Wrists 20);
  - the press 40 % harder with a recoil (Duration 0.22);
  - a new `BlockFall` layer, so the ~20 frames in the air aren't frozen;
  - `BlockReadyArmFloor` 0.6 with the hands at 85, so the "will block" tell survives moving along the net;
  - the lean-reach additive (§2).
- **Dive:** a `ContactHold` key; `RecoverTime` 0.4 (the get-up is a rushed 9 frames today); the dive goes into `HitStop.Shots`; the reach to 175 with a straighter kick; and `DiveLags` that are actually visible at 30 fps (§3).
- **Sprint:** the lean starts at the Root (−4), and the sprint weight is filtered so it doesn't pop in 1–2 frames on Shift or landing (§5).
- **Recharge:** the breath slows as stamina fills (§6).
- **Not without the human's OK:** idle fidgets (HUMAN.md).
- **Accept:** handbook 08 pose captures (six views) plus each test in the note.

### T-185 — Ball-control animation pass (`docs/research/library/ANIM_BALL_CONTROL.md`)   [lane A]
- **Status:** OPEN, lane A, after T-184. Visual only; there's no contact-time, hitbox or travel change.
- **Contact keys land late:** the receive contact key moves to **0.05**, held to 0.10, and the set extension to **0.06**. Today they arrive 0.12 s after the ball has left (the serve already does this, A-044).
- **The set window:** SetReady shoulders (130, 35, −60), elbows 80. The hands go above and in front of the forehead, 2.29 apart; today they're on the ears.
- **The bump platform:** stance shoulders (53, −30, −20), so the hands are 1.14 apart, not 2.53.
- **Float serve:** a new `ServeStop` key holds the "high five" before the arm drops.
- **Split step:** 0.2 s, deeper and wider. Its cue is visual only; moving it to the opponent's contact is in §3.
- **Not possible:** ready and stance depth are at their limit (the dive spec and Balance.spec); leave them.
- **Architect owes:** the ANIMATION_RESEARCH §2 / §10.2 / §10.3 sheet rows (contact times, SetReady targets) and the `tools/pose_harness` targets (the C rows), before A starts.
- **Accept:** the §6 capture tests (six views, hitboxes off) and every spec green.

### T-184 — Attack animation pass (`docs/research/library/ANIM_ATTACK.md`)   [lane A]
- **Status:** OPEN, lane A, after T-183. Visual only unless marked.
- **Spike wind-up:**
  - new `SpikeWindupFirstArm` **0.9** (small code), so the bow-and-arrow cock shows by about 0.13 s. Today it only completes at about 0.41 s, so a quick spike never shows it.
  - `RightShoulder.roll` 125 (elbow up);
  - `Waist.roll` −12.
- **Contact pose:** `Waist.roll` +15 and `Root.pitch` −12, so the shoulder line tilts about 1.1 studs (it reads as a straight "I" today); the off arm gets roll 25.
- **Feint, bugs from the code reading:** the contact key moves 0.20 → **0.10** (the hand trails the ball by 2–4 studs today); add the missing `Cocking` and `Slerp` (a 15° pop today).
- **Takeoff:** hold the stretch to 0.18 s with the arms open in a V. `FlightFall` gets straighter legs.
- **Jump serve:** use `ServePunch` / `ServeFollow` instead of the Spike / Feint keys; the toss gets a crouch then a rise. **Keep the 0.08 release key** (remote sync).
- **Not in this task, the human's calls:** the spike landing timing, and a minimum cock time (gameplay).
- **Accept:** handbook 08 pose captures, the §2 sequence strip at 30 fps, and FK rows for the feint contact.

### T-183 — Staging: poses read from our camera and for opponents (MOTION_STAGING_CAMERA §6–§8)   [lane A]
- **Status:** OPEN, lane A, after T-182.
- **Do (§7, all TUNE):**
  - **SpikeCocked:** `LeftShoulder.roll` 35 (the off arm clears the head from behind), `LeftKnee` −55.
  - **Block:** `Shoulders.roll` 18. The arm gap becomes 1.24 studs, readable at 30 studs.
  - **BackSetExtend:** `Neck` 35, `Waist` 15. **Caution (ANIM_BALL_CONTROL §5):** on its own this makes BackSet's worst Balance.spec margin worse (−0.591 → −0.644). Land it only after T-181's foot pin (or T-115), or with a deliberate `KNOWN` update explained in STATUS.
  - **ReceiveEnd:** Root offset (0, 0.05, −0.3), a visible up-and-forward push.
  - **DiveContact:** `RightHip` −25. Check A-068's exception.
  - **Remote spike:** when a remote swing arrives without its cock having been seen, start it from the `SpikeCocked` key, so opponents always see a wind-up (small code).
- **Accept:** handbook 08 "Pose captures" (six views); a blind reader names all six actions from our camera and from the far opponent view.
- **Not in this task:** the camera changes and the hitbox visuals belong to the human (HUMAN.md).

### T-182 — Acceleration lean and drag (MOTION_WEIGHT_BALANCE §3.4–3.5)   [lane A]
- **Status:** OPEN, lane A, after T-181.
- **Do:**
  - New `Anim.AccelLean = { PerAccel = 0.12, Max = 12, Bank = 0.08, Freq = 3, Damp = 0.5 }`. A second-order filter on the root's ground acceleration adds Root pitch (forward on a start, back on a stop) and roll into turns; on a stop the knees add −10.
  - Drag from the same filter: shoulders pitch −k·a, wrists lag twice as much, and the neck compensates so the head stays steady.
  - Visual only, with no gameplay or hash effect. **No new flag** (the ledger is at the cap): `Max = 0` turns it off.
- **Rows:**
  - filter step responses at 30 / 60 / 144 fps agree (L5);
  - reset, death or teleport clears the filter state (L6);
  - bots get the same layer.
- **Studio:** a side 60 fps strip of a sprint start and a hard stop: ≥ 8° extra lean for about 0.15 s, one overshoot, settled within 0.4 s; the hands trail ≥ 10°.

### T-181 — Landings and grounded weight (MOTION_WEIGHT_BALANCE §3.1–3.3, §3.7)   [lane A]
- **Status:** OPEN, lane A, after T-180.
- **Do:**
  1. **Landing / BlockLanding:** Hips 55 → **70**, Knees −55 → **−75**, Root Y stays −0.5. The soles stop sinking (−0.22 → about −0.04).
  2. **`Anim.LandScale = { RefVy = 73, Min = 0.4, Max = 1.3 }`:** scales the landing offset by impact speed, with spike landings ×1.25 and a QuadInOut recovery.
  3. **Pin the feet in grounded one-shots** (Receive, Set, BackSet, Serve): `legIK` locks each sole at the shot's start.
  4. **Weight onto the balls of the feet:**
     - `Stance` Root pitch −14;
     - `BlockReady` −8;
     - the standing `Dip` Root −18 and Waist −20;
     - `Approach` hips +10.
- **Rows:**
  - Balance.spec margins;
  - landing sole height ≥ −0.05;
  - a foot-drift row ≤ 0.03 stud during a receive;
  - the scale clamps at Min / Max.
- **Studio:**
  - a strip of hop / block / spike landings, with root dips of about 0.2 / 0.5 / 0.65 stud;
  - a side capture at the 0.08 key;
  - a receive foot trace.

### T-180 — Run pass 3: exaggerate the sprint like the clip (human 8:10 PM PST Dec 4)   [lane A]
- **Status:** OPEN, **lane A, first after it's back** (ahead of T-178). Research: `docs/research/library/MOTION_POSE_DESIGN.md` §1–§5.
- **Why:** the human says ours is "a lot less exaggerated: the limbs are further out and he's tilted further down". The measured causes, most important first:
  1. Every limb moves in one plane: no hip or arm splay, and the back arm is crossed in behind the body.
  2. The fit matched angles from the wrong camera (head height, not the clip's hip height) and stopped at pass 2.
  3. The R15 arm hides the torso.
  4. The neck holds the head up on top of the shape.

  Joint limits are not the cause.
- **Do (§4 values, all TUNE):**
  - Lean −55 / −53; Waist −6 / −8; Neck 14 / 12.
  - FrontHip 92 / 118; BackHip −33 / −37.
  - FrontShoulder 148 / 143; BackShoulder −45 / −45; **BackArmCross +20 / +22**.
  - FrontAnkle −20 / −45; BackAnkle −50 / −50.
  - New key fields **`FrontArmOut` +20 / +25** and **`HipSplay` +12 / +12** (shoulder / hip roll) in `RunCycle.keyPose` and `KEY_FIELDS`, with rows. Add cos(roll) to `RunCycle.drop` if a roll goes over 15°.
  - Every value stays inside §8. Keep `HipExtendMin` at −40 unless the back leg can't reach flat; then −45 is allowed for the run only.
- **Added by the complete research (8:40 PM; MOTION_ROOT_FEET_SPACING §4, MOTION_WEIGHT_BALANCE §3.6, MOTION_STAGING_CAMERA §7):**
  - `End.Lean` **−46** instead of −53: the trunk rises as the hips sink, as in the clip.
  - **`Bob` 0.2 / `BobEase` 2.** The hip curve is decoupled from the floor pin (`drop` stays only as a floor), so the front foot lifts after the snap instead of skating about 6 studs per hold. A floating front foot seen from the high camera is the human's call (try Bob 0.35).
  - **Snap root:** lerp the two keys' heights, plus `SwingTuck` 90°, so the swinging foot clears the floor. This kills the +1 stud hop.
  - **`RateExp` 0.5**, so the stride shortens below sprint speed.
  - Splay, because sideways motion is what reads from behind: `HipSplay` **15** (add cos(roll) to `drop`), `FrontArmOut` **30**, and a Root roll of ±4° toward the stance leg.
  - Tests:
    - a head-Y trace peak-to-peak ≤ 6 % of height;
    - a world-space foot trace: no planted foot moves more than 0.1 stud;
    - no hop at the snap.
- **Studio (8 · Studio sessions, pose captures; six views), plus three cameras:**
  - the clip's camera, eye at **hip height**, horizon through the hips;
  - the side view;
  - the gameplay camera.

  Make labelled pairs (clip | ours) at f1 / f5 / f9 / f13, plus a **filled-silhouette** overlay row.
- **Accept on silhouettes:** at least 3 of 4 limbs clear of the torso in each hold, hip height within 10 % of the clip's, and the head on the line of action. No foot below the floor (FloorGuard rows still pass). Report the knob values read back.
- **Then:** send the human the pair image. Switching `Anim.RunCycle` on remains his call.

### T-179 — Receive / set / spike press window = 0.50 s (human 7:55 PM, changed from 0.40 to 0.50 at 8:00 PM PST Dec 4)   [lane C; Studio row lane A]
- **Status:** **ACCEPTED** (C 00e43a7; A's Studio row passed in 4d0c6bf, 2:15 AM PST Dec 5). Archive at the next scheduled run. This is a human feel decision, so it ships as the default with no experiment flag.
- **The human's words:** 0.40 s first, then "make everything 0.5 seconds"; and "if u receive early the hitbox exists for 0.4 seconds … if I receive and the balls already in my hitbox then it still works same with spike and set".
- **Do:**
  - Config `Receive.BufferTime` stays **0.5**; `Set.BufferTime` 0.1 → **0.5**; `Spike.BufferTime` 0.1 → **0.5**. Each comment cites T-179 (human). Serve's buffer is unchanged.
  - Bots read the same keys (BotDriver, BotBrain:4671, Autopilot), so this is a game rule for everyone.
- **Rows:**
  - For each of receive, set and spike: a press 0.49 s before the ball enters the box touches.
  - A press 0.51 s before doesn't touch.
  - **A press while the ball is already inside the box touches on that frame.** If that fails today, fix it in this task.
  - Server-side checks agree with the client prediction.
  - Mutation: 0.5 → 0.1 fails the set and spike rows.
- **Hash:** it moves, so re-record the default hash. Report the phase standard vs 177f502c for information only (whiffs, side-out, kill, dig). There is no rule to pass, because the human decided.
- **Studio row (lane A batch, when A is back):** set, receive and spike each pressed early, about 0.3 s before the ball arrives: each touches.
- The human can also try it live from the Owner menu → Tools → Tuning (`Receive/Set/Spike.BufferTime`).

### T-178 — Assets through Studio MCP `open_cloud_invoke` (plan A1; docs/plans/TOOLING_AND_USAGE_PLAN.md)   [lane A]
- **Status:** OPEN, **lane A, first thing after it is back** (after the R-193 / T-173 Studio rows). The human approves the upload folder once in Studio's MCP permissions.
- **Do:**
  - Upload `docs/art/vfx/test_frame_order_2x2.png`, then `run_smear_2x2.png`, as **Image**, not Decal (a Decal id doesn't load in texture properties).
  - Put the ids in `Config.Anim.Smear.Sheets`, plus a STATUS line with each asset id and the file's sha256.
  - Studio row: a ParticleEmitter with Grid2x2 / OneShot plays the frames in the order 1 2 / 3 4.
- **Never:** publish the place, or upload anything outside `docs/art/**`.

### T-177 — Live report reads with its own read-only key (plan F2)   [lane C, after the human makes the key]
- **Status:** BLOCKED on the human's key (HUMAN.md).
- **Do:** repoint `live-report.yml` to the new secret `ROBLOX_LIVE_READ_KEY` (`universe-datastores` objects read + list, live universe only). The existing `ROBLOX_API_KEY` stays as it is for engine tests.
- **Acceptance:** the next scheduled run reads at least 1 match, or reports "0 matches" for a real reason, not a 403. The key appears in no log.

### T-176 — `tools/coord_lint.py`: ID and STATE guard where the Architect commits (plan G1)   [lane C]
- **Status:** OPEN, lane C, after T-174. Spec: plan item G1 plus the Reviewer's fixes (Appendix B point 4).
- **Ownership:** `tools/**` and `.github/**` are C's.
- **Rules:**
  - STATE has the header keys `Last reviewed commit` / `Next task ID` / `Next review ID` / `Next answer ID` / `Next run-request ID`, and the counters never go down against `HEAD`.
  - Each new `### [TRAQX]-###` heading is unused anywhere in `coord/**`, archives included, and below its counter.
  - No size rule at commit time.
- **Hooks:**
  - Python3 stdlib only.
  - A git `pre-commit` hook in `tools/githooks/`, which the Architect enables with `core.hooksPath` (RUN.md step 1).
  - The existing `.claude/settings.json` PreToolUse hook, on commit and push only.
  - `.github/workflows/coord-lint.yml` on `coord/**`. A red result there is the Architect's to fix, not a red main for the coders.
- **Exit codes:** exit 1 = block. A crash or timeout warns and passes. An Architect-owned `coord/architect/LINT_BYPASS` file (one line, with a reason) skips the check and logs the skip.
- **Rows, run in a Linux env without lune:**
  - (a) a sequential reuse of R-190 is blocked;
  - (b) `sh -c 'git commit …'` inside a script is blocked by the pre-commit hook;
  - (c) a `c173138`-style archive shrink passes;
  - (d) `cp TASKS.md STATE.md` is blocked;
  - (e) a missing python, or a crash, gives a warning and lets the commit through;
  - mutation rows for each rule.

### T-175 — Coder reading diet + hot-file size warning (plan U2 / U3)   [lane C, prompt + check_all; the Architect trims the files]
- **Status:** OPEN, lane C, after T-174.
- **`tools/coder-prompt.md` step 3:**
  - read TASKS only down to its first `---`, which the Architect is trimming to ≤ 20 KB;
  - read REVIEWS (open items only after the Architect's split);
  - read only the last 15 lines of each `CLAIMS-*.md`;
  - read the STATUS tail as now.
- **`check_all`:** add a WARN line (never a failure) when the TASKS header is over 20 KB, REVIEWS over 30 KB, or STATE over 15 KB.
- **Acceptance:** `wc -c` of what step 3 reads is ≤ 100 KB; U0's next weekly table shows fewer tokens per unit, with R per unit no worse.

### T-174 — Measure usage, then an idle gate in the coder loops (plan U0 + U1)   [lane C; the human restarts the loops]
- **Status:** OPEN, **lane C next** (ahead of STANDBY).
- **Part 1, measure (U0):**
  - `lune run tools/iter_report` per lane over the last 7 days: iterations, IDLE count, input / output / cache-read / cache-write tokens, and tokens per accepted unit.
  - Put the table in STATUS-C and repeat it weekly. This is the baseline for every later saving claim.
- **Part 2, idle gate (U1, with the Reviewer's wider wake list):**
  - In `tools/coder-loop.ps1` (and `.sh` if it exists), IDLE backs off 2 → 4 → 8 → 15 min.
  - Between sleeps it costs 0 tokens: a `git fetch` plus `git diff --quiet <lastSeen> origin/main -- coord/architect/TASKS.md coord/architect/REVIEWS.md coord/architect/ANSWERS.md coord/architect/RUN_REQUESTS.md coord/PROTOCOL.md tools/coder-prompt.md coord/coder/CLAIMS-*.md coord/HUMAN.md`, plus a failed head check-run on main through `gh api`.
  - Any hit wakes the lane at once. A STATE-only commit never wakes it. Keep the last-seen sha per lane in `.cache/`. Run at least once every 15 min regardless.
- **Acceptance (dry-run log):**
  - a STATE-only Architect commit causes no iteration;
  - a new TASKS line wakes the lane within 60 s;
  - a CLAIMS release wakes it;
  - a red main wakes it;
  - after 3 IDLE results the wait is 8 min.
- **Restart:** the human restarts the loops once (HUMAN.md).

### T-173 — Bot hitters turn toward their aim: the body shows the committed spike direction, behind `Bot.AimTurn` 0 (A-165 option 2, A-179; Architect 3:07 AM PST Dec 4)   [part 1 lane B, part 2 lane C, Studio lane A]
- **Status:** OPEN — **part 1 lane B** after T-171.6; **part 2 lane C** after R-193 (tools + the one logging line named below; C stays out of
  BotBrain / BotDriver). Studio rows → lane A's next batch. Ledger: `Bot.AimTurn` is the **4th undecided flag (= the cap of 4)**; allowed.
- **Why (A-165):** bot hitters always face the net, so a human blocking against bots has no body to read. A human with shift lock faces his
  aim; bots should give the same cue. This is a readability feature for humans, not a bot-strength one, so the bar is **no harm**, not "pays".
- **Rule of the turn (declared now; nothing else changes):**
  1. Only a **bot's attack task with an aim commit** (`task.aimCommit`, A-054; the commit is at `contactAt − (Bot.AimCommit + Bot.AimCommitPerLevel
     × (1 − d))` = 0.15 s at d 1, 0.25 s at d 0). No commit (Stillpoint attack, jump serve, sets, receives, blocks) → no turn. The autopiloted
     human slot (R-170, `Autopilot.commitAim`) never turns: its facing is the client's.
  2. Target yaw = the signed yaw from the task's facing (`netFacing(side)` for every attack today) to `flat(commit.aim)`, clamped to
     **±`Bot.AimTurnMaxDeg` (30)**.
  3. The turn is a **function of time since the commit**, not of frames (class F): `yaw(g) = sign × min(|target|, Bot.AimTurnRate × max(0, g −
     commit.at))`, `Bot.AimTurnRate` **300 °/s** (30° in 0.1 s, so at d 1 the full turn shows 0.05 s before contact).
  4. The body's facing = `rotateYaw(task facing, yaw(g))`. The root is drawn from `facing` (BotRootWrite), so the hand column (`root + facing ×
     Spike.HandForward`) turns with it: at 30° and HandForward 1 it moves **0.50 stud sideways and 0.134 back** (15°: 0.259 / 0.034), well inside
     HitboxRadius 5. The ball, the aim and the hitbox radius never change; the planner is not told about the turn (the commit is 0.15 s out).
  5. Flag 0 → the facing is the task's, bit for bit (`--same` IDENTICAL vs 177f502c).
- **Part 1 (B, one commit):**
  - Pure helper `BotBrain.aimTurnFacing(base: Vector3, commit: AimCommit?, g: number): Vector3` (flag read inside); BotDriver's two task-facing
    writes (`b.facing = flatUnit(plan.facing)` in the move step and the `atRest` branch) go through it for `kind == "attack"`. MatchSim gets it
    for free through BotDriver (sim = game).
  - Config `Bot.AimTurn = 0` (+ `FLAG B made:T-173 decide:T-173 rule:T-173 state:BUILT`), `AimTurnMaxDeg = 30`, `AimTurnRate = 300`; all three
    in TuneList (rule 1).
  - **Table rows** (MaxDeg 30, Rate 300): commit nil → base exactly; aim along base → base; aim 20° off at Δt 0 / 1/30 / 1/15 / 0.2 s → 0 / 10 /
    20 / 20°; aim 50° off → 30° (reached at 0.1 s); aim −50° → −30° (mirror); g < commit.at → base; zero / NaN flat aim → base; flag 0 → base
    for every row above. Check the yaw by the angle between the result and base and the sign of `base:Cross(result).Y` (don't hard-code
    rotateYaw's sign).
  - **Driver rows:** one hitter body stepped through commit → contact at **30 / 60 / 144 fps**: facing at the same g agrees within 1e-9
    (class F); after the task changes (rally end / new base task / dive) the first step gives the new task's facing (class D); the autopilot
    slot's facing is untouched at flag 1. **Mutations:** rate × frames instead of × seconds → the fps row fails; drop the clamp → the 50° row fails.
  - **Report (STATUS):** one phase standard, flag 1 vs **177f502c**, `sim_sweep --matches 60 --seed0 8500 --length set --phases 4 --early-stop
    default`: side-out / kill / dig, **whiff rate** (bot spike presses with no touch) both arms, and part 2's readout if it has landed.
  - **Decision rule (declared now):** **flip** (`Bot.AimTurn` 1, new default hash, FLIPPED) if side-out, kill and dig are each SAME (CI inside
    ±2) **and** the whiff rate rises ≤ 0.5 pt; if one DIFFERS, **one** narrowing round at `AimTurnMaxDeg` 15, same rule; still DIFFERS →
    KILLED (kept) with the table. Don't flip before lane A's Studio rows pass (below): the flip commit can wait for them.
- **Part 2 (C, after R-193):** `tools/aim_cue` over MatchLogs: for every bot non-serve spike, the hitter's facing yaw at the contact vs the
  spike's flat yaw (both relative to the net normal), by difficulty: **sign agreement** for spikes with |spike yaw| > 5° (expect ≥ 90 % at flag 1,
  ~chance at 0), mean |facing − spike| yaw, and the cue lead (contact − commit.at) median. If the spike event has no facing, C adds one
  `facingYaw` number (degrees, rounded to 0.1) to MatchLog's spike event and its MatchSim / BotService write sites (**only those lines**;
  named here, so allowed in B's files). Rows: a fixture log with known yaws → the table; flag 0 fixture → agreement ≈ the 0° case (no sign).
  Logging a number doesn't move the play hash; re-record if the log hash input changes.
- **Studio (lane A, owed, one batch session, before the flip):** Bots6 at flag 1 (Tune live), spectate from the blocking side: capture 5 bot
  spikes (the turn starts before contact, the pose has no snap); **2 players** (Clients and Servers): the second client sees the same turn
  (class H); **lag 0.1** (`IncomingReplicationLag`, restore 0): the turn arrives ≤ 0.1 s late and the hitter doesn't snap at the contact
  (class G). Input lock on (rule 8). Flag restored to 0 after.
- **Acceptance:** part 1 rows + mutations, phase standard + decision per the rule, part 2 readout on the same sweep, A's Studio rows, CI green.

### T-172 — Idle breath rises from the legs: the clip's full 0.2 rise with no waist gap (human pick (c), 6:13 PM PST Dec 3)   [lane A]
- **Status:** **ACCEPTED** (A 07b5c56, CI green; 11:07 PM PST Dec 3 scheduled review). Ships at `Anim.IdleBreath.LegRise` 0.2 (the knob
  went under `Anim.IdleBreath`, not `Anim.Idle`: fine). The rise size (0.2 / 0.1 / 0.05) is the owner's tuning pick, open in HUMAN.md.
- **Why:** human picked option (c) of A-158: "Rise from the legs". At WaistRise 0.2 the R15 waist seam opens; 0.08 is only the interim.
- **Do:**
  - The inhale lifts the whole upper body by a tiny knee / hip extension (feet planted by the existing leg IK) so head and shoulders rise
    +0.20 ± 0.02 like the clip.
  - `WaistRise` goes to 0, so the seam never opens. Shrug 0, ArmFlare 12, Rate 0.75 Hz stay.
  - One knob, `Anim.Idle.LegRise` (TuneList).
- **Rows:**
  - head top +0.20 ± 0.02 at the inhale peak;
  - waist seam gap ≤ 0.005 every frame;
  - feet never move (≤ 0.01);
  - knees within §8;
  - mutation: the rise from the waist again → the seam row fails.
- **Studio:** one front capture at the peak for the human. It ships as the default when the rows pass and the capture shows no gap.

### T-171 — Delete five KILLED flags' dead branches: RunFullSpike, IntentKeep, ReadShadowKeep, ReadMatch, SealLine (A-168, C's Q-122 audit)   [lane B]
- **Status:** **CLOSED 3:38 AM PST Dec 4** (T-171.6 95df6f7 accepted, CI green; all six dead flags deleted). Was: OPEN — **lane B**, STANDBY work between A-165 steps or after A-164 step 4. RunFullSpike first (smallest). **T-171.0 ACCEPTED**
  (C eb35ceb, CI green, 7:07 PM PST Dec 3). **T-171.3 ACCEPTED** (B 104acab, CI green, 1:07 AM PST Dec 4). **T-171.4 ACCEPTED** (B cb55ccb, CI green, 2:07 AM PST Dec 4). **T-171.5 ACCEPTED** (B 584c023, CI green, 3:07 AM PST Dec 4). Left: .6 ServeIntent (claimed d1b0c8f). C may do .1 (7:09 PM live check-in); **.2–.5 stay lane B**.
- **Goal / non-goals:** remove the flag-1-only code paths and their Config / TuneList keys, rows and ledger tags / no behaviour change; the
  default hash stays 177f502c (A1 refactor).
- **Parts:** **T-171.0 first (A-169, comment only, either B or C, whoever is idle first):** retag `Bot.Ape` and `Bot.QuickCommit` → `state:KILLED` (kept), re-pin `FlagLedger.spec` if it counts; expect `BUILT 5, MEASURED 0, FLIPPED 15, KILLED 13, RELEASE 2`. · T-171.1 RunFullSpike · T-171.2 IntentKeep (+ `IntentTickHz`, `intentTick`) · T-171.3 ReadShadowKeep · T-171.4 ReadMatch (+ its
  spec's perf row) · T-171.5 SealLine (keep the `blockplan` read fields if anything logs them). One `refactor:` commit each.
- **Acceptance:** `sim_sweep --same` exit 0 vs the 177f502c 8 × 4 smoke run per commit; `tools/flags` shows the switch gone; check_all PASS.

### T-170 — Hand-drawn smear sprite sheets: flipbook smears replace the parts / Beams stand-in (human 3:00 PM PST Dec 3)   [lane A + Architect art]
- **Status:** OPEN — **lane A, after T-169**. The art comes from the Architect after its art-technique research (the human: "I will have you
  hand draw them after u learn some art techniques").
- **Why:** the clip's smears are hand-drawn 2D frames. Parts / Beams (T-168.3, T-169.2) prove the timing but can't match that look.
- **Goal / non-goals:**
  - **Goal:** smears drawn from sprite-sheet images (ParticleEmitter flipbook: Grid 2×2 / 4×4 / 8×8 on one image of up to 1024 px, OneShot
    mode).
  - **Non-goals:** timing and triggers don't change; T-168 / T-169 decide *when*, this only changes *what is drawn*. No art from the clip's creator.
- **Parts:**
  - **T-170.1 (A):** smear renderer that reads asset ids from `Config.Anim.Smear.Sheets` (per kind: run-leg, arm-swing, dive, spike-arm). An
    empty id falls back to the parts / Beams smear, so nothing breaks before the upload. Pooled emitters, oriented along the limb's motion,
    scaled to limb length. Rows: fallback when the id is empty, one emit per smear trigger, pool size bounded.
  - **T-170.A (Architect):** read `docs/research/library/VFX_ART.md` (done Dec 3). Draw the sheets as PNG with transparency, white streaks with soft alpha edges, 4×4 or 8×8. Source files go in
    `docs/art/vfx/` with a README (frame order, pivot, intended kind).
  - **T-170.H (human):** upload the PNGs to Roblox (Studio Asset Manager or the Creator Hub) and paste the ids into a HUMAN.md line, or
    later via an Open Cloud key with asset-upload scope.
  - **T-170.S1 Studio (batched session):** side-by-side captures, sheet vs the parts stand-in.

### T-169 — Anime style for every pose: held poses ("on twos") + automatic smear frames (human 2:52 PM PST Dec 3)   [lane A]
- **Status:** OPEN — **lane A, after T-168** (the run is the reference look; reuse its smear code). **T-169.1 ACCEPTED** (A 1e6cee1,
  CI green, 11:07 PM PST Dec 3 scheduled review). A's reading of HoldDrift (linear in u to HoldDrift by the end of the step, then the
  tick snaps the rest) is the intended one; no exponential ease.
  - **T-169.3 wiring notes (from the .1 review):** (1) `held` keeps a reference to the live pose table, so the pose passed to `step` must
    never be mutated afterwards (PoseMath's "poses are never mutated once built" rule; no in-place post-pass like `reachSolve` on the drawn
    pose) — add a row that mutates nothing and checks `held` is unchanged after the next frame's layers. (2) `now` = BodyAnimator's own
    frame clock (the one its other layers use), not `os.clock` / `GetServerTimeNow` (class E). (3) One State per character model; drop it on
    character removal / respawn (class D row: the first frame of a new character snaps). (4) A remote character's contact snaps on the frame
    its echo arrives (cosmetic; no prediction needed).
- **Why:** the human asked whether the run clip's style (held poses + smear frames, like Guilty Gear and Spider-Verse) could apply to every
  animation, and said **"Yes"** to queuing it.
- **Goal / non-goals:**
  - **Goal:** one layer in BodyAnimator that gives every drawn pose this style.
  - **Non-goals:** the ball, the camera, the root / character movement and hitboxes stay smooth and unchanged (cosmetic only, hash
    177f502c). No per-move hand-made art.
- **Parts:**
  - **T-169.1 pure `shared/PoseStepper` (+ rows):** sample the final pose on a fixed step clock, `Anim.Style.StepRate` ≈ 15 Hz
    (12–20 tunable; 0 = off). Rules:
    - The hold drifts: the pose eases `Anim.Style.HoldDrift` (~0.15) of the way to the live pose between steps, so a held pose never freezes.
    - Contact frames snap: on any touch (set / receive / spike / block / serve) the pose snaps to the live pose that frame, and the step clock
      re-phases there, so contact timing reads exactly.
    - Rows:
      - frame-rate independence at 30 / 60 / 144;
      - a contact always draws the exact live pose;
      - StepRate 0 = live pose `--same`;
      - mutations.
  - **T-169.2 automatic smears:** on each step, any limb whose end moves faster than `Anim.Style.SmearSpeed` (studs/s, tune in Studio) gets a
    one-frame smear along its path (T-168.3's pooled parts / Beams). Our own art, no asset upload. Perf row (pool, no per-frame Instances).
  - **T-169.3 wiring:** behind `Anim.Style.Anime` 0. Flag 0 `--same` IDENTICAL. Applies to every character (players and bots) and stacks with
    T-162 hit-stop, T-161 reach and T-168 run. The run's own stepped keys skip the stepper, so it isn't stepped twice.
  - **T-169.S1 Studio (batched session):**
    - Captures of set / receive / spike / block / dive / run at StepRate 12 / 15 / 20, side by side with the flag at 0.
    - The human picks the rate and decides whether it goes on; a readability check on sets and receives is part of it.
- **Park if:** stepping makes a contact read late in captures even with the contact snap → Q with the measured lag.

### T-168 — Running animation matched to the human's clip: stepped anime sprint + smear frames (human 2:45 PM PST Dec 3)   [lane A]
- **Status:** OPEN — **lane A, next after T-162** (the human's direct ask; ahead of T-163..T-167). T-168.1 / .2 in code; **T-168.3 ACCEPTED
  IN CODE d065e8e** (R-189 minor open, A-170: no see-through); T-168.S1 Studio fit now (5:51 PM batch).
- **Why:** human: "Use this as the running animation … to achieve a 1 to 1 copy of this". Reference: `docs/research/RUN_CYCLE_CLIP.md` and
  `docs/research/clips/runcycle-30fps.jpg` (timing, approximate poses, smear description).
- **Goal / non-goals:**
  - **Goal:** our own pose-to-pose run in BodyAnimator replaces Roblox's default Animate run in the `Run` state (LocomotionMath), for players
    and bots (BotLocomotion).
  - **Non-goals:** walk, idle and jump stay the same. No gameplay, hitbox or sim change (hash 177f502c unchanged). No animation asset or texture
    from the clip's creator, and no plugin-made Animation asset; poses go through PoseMath / JointWriter like every other pose.
- **Parts:**
  - **T-168.1 pure `shared/RunCycle` (+ rows):**
    - Two mirrored steps. Each step has a start key and an end key (the hold drifts between them), then a 1-frame snap into the next step.
      `Anim.Run.Stepped` 1 = hold + snap like the clip; 0 = smooth blend, for comparison.
    - Step time `Anim.Run.StepTime` 0.267 s at `SprintSpeed` (24.4). Rate ∝ ground speed, clamped.
    - Limbs straight (elbows and knees 0) for the R6 look. Start keys from the doc's table; live-tunable via TuneList.
    - Rows:
      - cycle 0.533 s ± 1 frame at 24.4;
      - mirror symmetry;
      - frame-rate independence at 30 / 60 / 144;
      - no foot below the floor;
      - keys inside §8 joint limits;
      - mutations.
  - **T-168.2 wiring:** behind `Anim.RunCycle` 0 (0 = Roblox Animate run). Flag 0 `--same` IDENTICAL.
  - **T-168.3 smear:** behind `Anim.RunSmear` 0. Our own art from parts / Beams, pooled with no per-frame Instance creation and no asset
    upload: 1 frame at each step switch plus the trailing-limb streak 1 frame before. Shown on every character. Perf row.
  - **T-168.S1 Studio (batched session):**
    - Match the clip's camera (low, front-left 3/4).
    - Capture f0–f16 side by side with the sheet and fit the keys until the silhouettes match.
    - Flags go to 1 after the human sees the captures.
- **Fitting help (only if A asks in a Q):** C builds `tools/clip_fit`, a silhouette fit of the box rig to the clip frames. The background is
  saturated blue and the rig is low-saturation, so the mask is easy.
- **Park if:** §8 limits can't reach the near-horizontal back leg or arms → write a Q with the closest reachable pose and the gap in degrees.

### T-162 — Impact: hit-stop on the hitter's body and a small camera kick (research, human 1:00 PM PST Dec 3)
- **Status:** ACCEPTED IN CODE a348652 (Studio capture owed) — **lane A**.
- **Why:** `ANIMATION_AND_FEEL.md` ideas 2 and 7 (Smash, Guilty Gear, Lethal League freeze the hitter on a heavy hit).
- **Do:**
  - **Hit-stop:** on a spike or block contact, freeze **only the hitter's drawn body pose** for `Anim.HitStopFrames` (default 3 at 60 fps;
    0 = off). The ball, the sim, the server and other players keep running; cosmetic only.
  - **Camera kick:** local player only, rotation-only, ~0.12 s decay, ∝ spike charge. A **player setting** toggle, default on.
  - Rows: frame-rate independent hold; ball path unaffected (server row); mutations. Studio capture.

### T-161 — Hands meet the ball: arm reach toward the drawn ball for the last ~100 ms before a set / receive / spike / block (research, human 1:00 PM PST Dec 3)
- **Status:** ACCEPTED IN CODE 6ba96f5 (flag `Anim.ArmReach` 0; Studio captures owed) — **lane A**.
- **Why:** `ANIMATION_AND_FEEL.md` idea 1, ranked first. The poses play near the ball; the hands should visibly meet it.
- **Do:**
  - **Our own two-bone arm IK** in Luau, not IKControl. Research says IKControl likely won't apply to joints we write at full weight.
  - For `Anim.ReachLead` ≈ **0.1 s** before the predicted contact, blend the arm(s) toward the drawn ball. Eased weight, clamped reach,
    released after contact.
  - Cosmetic only: hitboxes and the hash are unchanged.
  - Rows: hand-to-ball distance at contact shrinks (T062 rig fit); no elbow over-extension; mutations.
  - Studio captures per touch. `Anim.ArmReach` defaults to 1 once the captures pass.

### T-160 — Process tooling from the handbook: stale-hash gate, flag ledger, determinism lint, claim hook, sim report extras (research, human 1:00 PM PST Dec 3)
- **Status:** **CLOSED 5:29 PM PST Dec 3** — slices 1 (0581dd8), 2 (72ab1fc), 3 (1052cd7, CI green via e8dfcb0) all accepted. Follow-ups: T-171 deletes, ServeIntent (b) (A-168).
- **Read:** `docs/handbook/` notes 02, 04, 05, 07 and 11.
- **Do:**
  1. **O2 stale-hash gate:** `check_all` prints `[check_all] default hash: <recorded> → <now>` (a cached `sim_sweep` keyed by the src tree
     hash) and warns loudly when they differ.
  2. **A2 flag ledger:**
     - a `-- FLAG <lane> made:T-### decide:T-###.D rule:<id>` tag on each 0 / 1 switch;
     - a `tools/flags` report of BUILT / MEASURED / KILLED-not-deleted;
     - a `check_all` **warning** (not a failure) above 4 undecided experiment flags.
  3. **M1 claim check:**
     - an optional `commit-msg` hook installed by `tools/setup`;
     - it warns when a `T-###:` / `R-###:` commit touching `src/` or `tests/` has no matching claim in the committer's CLAIMS file.
     - **Warning only, no hard block**, to start with.
  4. **A3 determinism lint:**
     - a spec that scans `src/shared` and the sim modules for `os.clock`, `tick`, `math.random`, `DateTime` and `game:` outside an
       allow-list, and dictionary `pairs` in the sim path;
     - existing hits go in an allow-file with reasons.
  5. **Flag audit:** last decision and current state for `ServeIntent`, `IntentKeep`, `ReadShadowKeep`, `ReadMatch`, `SealLine`, `RunFullSpike`
     and `SetByTempo`. Proposed delete tasks go in a Q.
  6. **N3 / N4:**
     - the phase-standard output prints ratio denominators and warns on a shift above 5 %;
     - a `--confirm` preset runs the disjoint seed range (`--seed0 10001`).
- Tools and tests only; hash unchanged; `check_all --full` green.

### T-157 — UseFixedSimulation probe before Roblox makes it the default (Architect research, 10:12 PM PST Dec 2)
- **Status:** OPEN — **lane A, parked on the human** (11:10 PM PST Dec 2 review of A 3ce624c: the probe and the offline audit are accepted;
  the on / off runs wait for the setting). **Fact-check (create.roblox.com Workspace page):** `UseFixedSimulation` is tagged **Not Scriptable**
  (type `Enum.RolloutState`). So no script, plugin or `execute_luau` can ever read or set it, whatever the rollout. It is not "still hidden in
  0.748"; STATUS-A's "ReadWrite, security None" was wrong. It can only be set in the **Properties window** (Workspace), by a person. A's HUMAN
  line stands (clarified there by the Architect).
- **New risk found this run (raises the value of this test, not its urgency):** an open DevForum Engine Bug (Oct 9 2026, no staff reply):
  with the Avatar Joint Upgrade (AJU) on, **`AnimationConstraint.Transform` written in `RunService.PreSimulation` is ignored when
  UseFixedSimulation is on** (the arm doesn't move). That is exactly what BodyAnimator does (`findJoints` takes Motor6D *or*
  AnimationConstraint; `step` runs on PreSimulation, BodyAnimator.luau:1777). If Roblox flips the default before that bug is fixed,
  **every procedural pose would stop** and Roblox's default animations would show. Roblox's own AJU migration note says to write
  `AnimationConstraint.Transform` for procedural offsets inside `RunService:BindToSimulation`. AJU becomes **mandatory on Feb 18 2027**
  (DevForum "[Action Required] Avatar Joint Upgrade on February 18", Dec 1 2026; `StarterPlayer.AvatarJointUpgrade` is removed then).
  Our rigs are all engine-made (players, `CreateHumanoidModelFromDescription` for bots / dummies / replays), and BodyAnimator already handles
  both joint classes, so AJU alone needs nothing from us.
- **Add to the Studio rows (A):**
  - **(now, in the next Studio batch, no setting needed):** in Play, print the joint class counts (AnimationConstraint vs Motor6D) for the
    local character, one bot and one dummy. Tells us whether AJU is already on in test spike.
  - **(when the setting is on, in the Save-As copy):** the pose check must say for each of idle / run / jump float / set / spike / dive
    whether **our** pose shows or Roblox's default does. If our poses don't show: no code yet; write a Q with the proposed fix (BodyAnimator
    writes in a `BindToSimulation(…, Hz60)` callback when fixed simulation is on and in PreSimulation when it is off; how the code tells
    which, since the property can't be read: e.g. a write-then-read-back check of one joint's world CFrame on the next frame).
- **Why:** Roblox is rolling out `Workspace.UseFixedSimulation`. It moves Humanoid, animation and ControllerManager updates to a
  fixed 60 Hz. It is opt-in now, becomes opt-out later (no date) and then always on. Forum reports: an FPS drop, Motor6D writes in
  `BindToSimulation` erroring, choppy animation on high-refresh screens. Our ball is analytic and doesn't care. Our pose /
  Motor6D code (BodyAnimator, the CharacterController jump float) might.
- **Do:**
  - In a **scratch copy** of the test place (File → Save As a local `.rbxl`; never publish), set `UseFixedSimulation = Enabled`.
  - Run the PerfProbe scene (Bots6, 1 min) and a pose check: idle, run, jump float, set, spike, dive.
  - Report in STATUS-A: anything broken or visibly different, and client ms vs the off run.
- **No code change** unless something breaks. If something does, write it up as a Q with a proposed fix.

### T-156 — Ball Physics editor: show what each touch does in heights and seconds (Architect research, 10:12 PM PST Dec 2)
- **Status:** OPEN — **lane A, next after T-059 / A-158** (offline model + rows first; Studio captures after; T-154 is accepted)
- **Why:** research brief §4: designers think in **apex height and hang time**, not speeds and gravity. The human said the ball
  physics "needs to be more clear".
- **Do (readouts only, no behaviour change; sim hash unchanged):**
  - Every touch panel (Receive, Set, Spike, Serve) shows two lines: **Tap** (charge 0) and **Full** (charge 1), at the panel's
    current look. Each line gives:
    - apex above contact, in studs **and** body heights (`Config.CharacterHeight`);
    - time to apex;
    - hang time back to contact height;
    - horizontal distance at contact height.
  - Compute these from the same `TouchMath` / `Trajectory` builders the game uses (pure function in `BallPhysicsEditorModel`).
  - The Ball section is headed "The ball (every touch)". It shows the effective gravity (`Ball.Gravity × TimeScale²` × the
    touch's GravityScale while T-155 is on hold, so the per-touch difference is **visible**) and the global speed.
- **Rows:**
  - the Set tap line reads **6.61 studs ≈ 1.30 bodies, back at the hands in 0.956 s** (T-155's accepted tap at the one-ball default,
    TimeScale 0.85; **11:10 AM Dec 3:** T-155 has landed, so there is no per-touch GravityScale any more — the Ball section shows
    `Ball.Gravity × TimeScale²` once, and each touch line shows its Spin instead);
  - full > tap on every touch;
  - changing global speed changes the times, not the heights;
  - one mutation (readout from the wrong charge).
- **Studio (A):** one capture per touch panel (t156-*), sent to the human.

### T-155 — One ball: one gravity and drag for every touch; power = launch speed; spin for dives (Architect research, 10:12 PM PST Dec 2)
- **Status:** **ACCEPTED 4:52 AM Dec 3** (C 3eaae2f, CI green, hash 2d036c6d; A 70c648e captures; bots → R-184). Was: OPEN — lane C, right after T-153 (released 10:20 PM Dec 2: the human said "do what you think is best"; the Architect
  decided Q1–Q3 below). One unit of work, one new default hash. GDD 3.1b is rewritten to match (read it first).
- **Read first:** GDD 3.1b, `docs/research/BALL_PHYSICS.md` (sections 1, 2, 5 and 7) and the frames in `docs/research/clips/`.
- **Decisions:**
  - Q1, one ball: **yes**.
  - Q3, tap height: **yes**, the lightest set rises ≈ 1.3 body heights.
  - Q2, global speed: **calibrate to the clip**. The tap's round trip from contact back to contact height is 0.95 s ± 0.1. With
    Ball.Gravity 80 that is `Ball.TimeScale` ≈ **0.85**. The owner can still move the slider live.
- **Do:**
  1. **Spin instead of per-touch gravity.**
     - Rename `BallFeel.*.GravityScale` to `BallFeel.*.Spin` (extra downward acceleration as a fraction of Ball.Gravity; 0 = none).
     - Spike 0.45, Serve 0.05, Block 0.35, Feint 0.15 (= the old GravityScale − 1, so those paths are unchanged at TimeScale 1).
     - Set, Receive, Dive, Default and Toss get **0** (so their old 0.82 / 0.95 / 0.90 become 1.0).
     - `BallSim.feelFor` returns gravity = Ball.Gravity × (1 + Spin) × TimeScale².
     - TuneList and editor labels say "Spin (dive)".
  2. **One drag.**
     - New `Ball.Drag` (TuneList), default **0.2**.
     - Per-touch `Drag` becomes an optional override, kept only on Spike (0.65) and Serve (0.20).
     - Set, Receive, Dive, Block and Feint use Ball.Drag. Write the measured landing-distance change per touch kind in STATUS.
  3. **Power = launch speed, for every touch.**
     - Set and Spike already work this way (T-096 / T-019).
     - **Receive:** T-153's height-scales-with-charge result stays. If T-153 is already merged, re-express it as one launch
       elevation (from the pitch table) with speed × √lerp(DistanceAtZeroCharge, 1, charge) only if that is bit-identical within
       0.05 studs on the rows; otherwise keep T-153's form and say so.
  4. **Calibrate.**
     - `Ball.TimeScale` = **0.85**.
     - `Set.MinSpeed` so that a tap straight up (look +90°, full stamina) rises **6.6 studs** (1.3 × CharacterHeight 5.089) above
       contact. Analytic first guess at Set gravity 80 with drag 0.2: ≈ 33 studs/s before TimeScale.
     - Re-check `Set.MaxSpeed` 56: a 45° look should still reach the outside pin at the tempos (A-108). If it doesn't, adjust it
       and say by how much.
  5. Everything stays closed-form (linear drag + constant acceleration in `Trajectory`): landing prediction, lag comp and the bot
     planners are unchanged in kind.
- **Rows:**
  - tap rise 6.6 ± 0.1 studs, round trip 0.95 ± 0.1 s (+ mutation: Spin applied to Set);
  - Spike path at TimeScale 1 bit-identical to before (+ mutation);
  - Set and Receive gravity equal;
  - client predictor = server path for every touch kind;
  - the editor's Ball section shows one gravity.
- **Sim / bots:**
  - Write the new default hash.
  - B re-runs the phase standard and re-baselines the tempo tables (bots plan sets with the new set gravity).
  - Report side-out / dig / kill against f5e72408 or c53122f6, whichever is the default when you start.
  - Also report, before and after: % of blocks whose path hits the blocker's **own** side of the net (a second-opinion review
    worried that the fixed 30° block exit self-nets from 3–4 studs off the net). Just the number; the Architect decides if it
    needs a change.
  - Also report the rally length and dig rate change. The characters are not scaled by TimeScale, so a slower ball gives
    defenders more time.
- **Studio (A, after):** t155 captures (tap vs full for Set and Receive; spike) for the human.

### T-151 — Live report: show the per-minute perf lines and a stutter verdict (Architect, 7:05 PM PST Dec 1)
- **Status:** OPEN — **lane C, now** (instead of the gate re-run, which waits for T-148 step 2: it changes block timing, so a gate now would be thrown away).
- **Why:** T-139 part 2 (B dda0554) records one perf line per minute in live recordings (server Heartbeat n / p50 / p99 / max; per player: frames,
  spikes > 50 ms, worst frame, memory). `tools/live_report` doesn't print them yet (no "perf" in it). The human's stutter report needs this view the
  moment recordings flow (the key fix is in progress).
- **Do:** live_report gets a **Performance** section: per match — server step p50 / p99 / max over the match and the worst minute; per player —
  spikes > 50 ms per minute, worst frame, memory trend; a one-line verdict per match: "server hitch" (server max > 33 ms in a minute with client
  spikes at the same minute), "client stutter <player>" (spikes on one client, server clean), "network" (no spikes but rejected / late touches),
  or "clean". Bug! marks keep first place in the report. Rows on a synthetic recording (each verdict + a mutation); the job summary shows it.

### T-150 — Ball Physics editor: one global ball speed for all touches; per-touch Power; Arc that never changes the speed (human 6:40 PM PST Dec 1)
- **Status:** **ACCEPTED 9:03 PM PST Dec 1** (A a60aa5a). Was: OPEN — **lane A, right after R-183** (same files). Design below is the Architect's reading; the human can correct it.
- **Human:** "when I adjust the arc for the ball the ball itself slows down — those two should be different settings, and the speed of the ball
  should be the same across receive, spike and set; it's just that they manipulate the ball with different levels of power, so I shouldn't be
  able to adjust a spike speed without adjusting receive and set speeds as well."
- **Model (binding unless he says otherwise):**
  1. **Ball speed = one global setting** for every touch: `Ball.TimeScale` (T-140; how fast the ball moves through the air, same arcs). Shown at
     the top of the panel in **every** mode with "affects Spike, Set and Receive". The orange **timing handle** drives this global value (not a
     per-mode Speed + Drop pair any more), and its readout says so.
  2. **Per touch: Power** — the old per-mode "Speed" (Spike / Set) and "Distance" (Receive) sliders are renamed **Power** ("how hard this touch
     hits the ball"): it changes how far / how fast *that* touch launches, never the others. The landing handle drives Power.
  3. **Arc keeps the timing:** Receive's Arc (and the blue peak handle in Receive) changes the pass height **with the flight time held** — solve
     Arc + that touch's Drop together so the time from touch to landing stays as it was (a higher arc falls faster to arrive on time); the readout
     shows the time unchanged. For Spike / Set the peak handle stays the look pitch (A-135); their Drop stays an Advanced value.
  4. Export lists the global speed once, then each touch's Power / Arc / Drop.
- **Rows:** global speed change moves all three modes' flight times by the same factor, landings unchanged (+ mutation: per-mode only → caught);
  a Power change in one mode leaves the other two modes' flights bit-identical; an Arc drag holds the flight time within 1 frame and the landing
  within 0.1 stud, apex moves as dragged (+ mutation: Arc alone → slower ball caught). Studio captures (t150-*) of the new panel in each mode.
- **Bots:** nothing to change (they read the same Tune paths); a TimeScale change by the owner moves the live bots' timing exactly as T-140 did.

### T-149 — Live report: use the live universe 10779935430 without the repo variable (human 6:33 PM PST Dec 1)
- **Status:** OPEN — **lane C, first after your cleanup** (≤ 10 min; ahead of R-181). Lane A / B may take it if C hasn't within 30 min.
- **Why:** the human gave the live game's universe id (**test spike = 10779935430**; not secret) and is adding the API key's datastore read
  permission. The Architect can't set Actions variables through its proxy (403), so `live-report.yml` keeps skipping.
- **Do:** in `.github/workflows/live-report.yml` use `${{ vars.ROBLOX_LIVE_UNIVERSE_ID || '10779935430' }}` in both places (the variable still
  wins if the human sets it later), and add an optional `universe` workflow_dispatch input that overrides both. Update the header comment and the
  HUMAN.md line (variable now optional). CI's workflow lint (if any) green. Then tell the Architect in STATUS-C: the Architect dispatches the run.

### T-148 — Bot defence gets beaten by apes and early attacks (e.g. a low set to the outside hit early by the middle) — read the real threat, not the set's destination (human playtest 6:14 PM PST Dec 1)
- **Status:** OPEN — **lane B, right after A-141** (ahead of T-147 and the Q-099 trace, which it absorbs: same root cause). PERFECT BOTS: a perfect
  defence is not fooled by an early hitter it can see.
- **Human:** "when playtesting the bots get scored on apes a lot as well as spikes that are early — for example ground sets that are going to outside
  but hit from middle by another attacker make it through almost all the time".
- **Likely cause (B's Q-099 numbers point the same way):** the block and the dig read key on the **set's destination** (the intended hitter / attack
  point) and the set's timing. A player who hits the ball **earlier on its path** (a middle intercepting a low outside set, or an ape on touch 2)
  attacks from a place and time the defence never planned for: no block up (1831 / 2850 flag-1 attacks had 0 blockers), diggers placed for the wrong
  angle.
- **Do:**
  1. **Trace first** (offline, MatchSim + a scripted human attacker, since bots don't do this yet): scenes — low outside set hit by a middle at
     0.3 / 0.5 / 0.7 of its flight; an ape off a tight pass; a quick set. Per scene: when the blockers commit / jump vs the hitter's contact, which
     defender owns the landing, the read's start time. Table in STATUS-B.
  2. **Fix:** the defence's threat model = **every opponent who can reach the ball at a hitting height along its live path** (not only the set's
     target), re-evaluated each plan step from **visible** state (an attacker's run-up / take-off toward the ball is visible; their intent is
     not). Blockers shift / jump on the nearest credible hitter's take-off (in ball time, T-140); diggers re-read when the threat changes. Second-touch
     threats count (apes). No peeking at player inputs or plans (VisibleStateGuard rows).
  3. **Rows:** each trace scene → a block up (or a credible digger in place) for the early hitter at 30 / 60 / 144 fps; the normal set-to-outside
     scene unchanged; a fake (a player running but not jumping) doesn't pull the block more than a real hitter would (no free exploit the other way);
     mutation (threat = set destination only → the middle-intercept scene fails). Phase standard 60 × 4 vs the c53122f6 default.
  4. **Studio (A):** a 2-client or autopilot row where a player hits a low outside set early from the middle and apes off a tight pass: the bot block
     forms in time; captures.

### T-147 — Bots "ape": attack the second touch when it scores better than setting (human 6:07 PM PST Dec 1)
- **Status:** OPEN — **lane B**. Step 1 ACCEPTED (6f19c1e); A-148 window in code (d92bd52); **step 2 run, no flip** (B cb6ebb5: flag 1 kill
  −0.9 [−1.7, −0.2], side-out +0.2 n.s.; apes contact 7.8 off the net at Y 18.7, dug 60 %). **Step 3 = A-150 + addendum** (calibrate predicted vs
  real kill for apes and set attacks, fix the term that is off, re-run vs the default at that time; B claimed steps 1–2 at 189535b).
  Was: after A-141's block-out cause table (before the Q-099 trace if B prefers: it's a separate planner branch). Behind
  `Bot.Ape` (default 0) until it passes the phase standard; then on (PERFECT BOTS: a perfect team uses it when it pays).
- **Human:** "include the process of aping when the bots think it can score a point — aping is spiking on second touch rather than waiting for a set".
- **Rule (Architect):** on touch 2 the planner already chooses the setter's set (chooseSet). Add a candidate: **an attack on this ball now** by any
  bot that can legally reach it at a hitting height (front row in 6 v 6 if the game enforces back-row attacks — check `Rules`; any player in smaller
  modes), using the same attack planner as a normal spike (`planAttack` / `attackAim` on the second-touch path, real jump charge, real approach).
  Score it with the same expected-value terms as a set's attack (kill odds vs the visible block and defenders, error / block-out risk incl. A-141's
  findings), and compare with the best set option's EV **discounted for the extra touch** (the defence gets one more read). Ape when the ape EV
  wins by `Bot.ApeMargin` (Config, TuneList). Typical winners: a tight pass near the net at height, an overpass-ish dig, a set-able ball where the
  block is late / absent (Q-099's finding). Visible state only (VisibleStateGuard row), no peeking at the other team's plans.
- **Defence side:** the other team must read an ape like any attack: blockers and diggers react to the visible take-off on touch 2 (no free kill
  from a read that only starts at touch 3). Row: a scene where an ape is forced, the defence's read starts at the ape take-off.
- **Rows:** ape chosen in the tight-pass-at-net scene, set chosen on a deep / low pass, the margin respected, back-row legality, the stamina /
  charge rules unchanged, flag 0 `--same` IDENTICAL + mutation (EV without the extra-touch discount → apes everywhere, caught). Measure flag 1 vs 0
  (60 × 4, phase standard, ape share by pass quality, kill / dig / block / error on apes). **Studio (A):** a bot ape looks like a real spike on touch 2.

### T-146 — Ball Physics editor: a simple "Look height" control so the owner can see a shot at different look angles after changing the physics (human 5:55 PM PST Dec 1)
- **Status:** **ACCEPTED 6:30 PM PST Dec 1** (A 72c4455, CI green: slider + Down / Straight / Up + Reset, synced with the ball handle, no TuneRequest; compare lines with IN / OUT discs; Studio rows + captures sent to the human). Was: OPEN — **lane A, next** (after the current Studio batch item)
- **Human:** "for the ball physics thing obviously it changes depending on where you are looking — are those screenshots assuming looking perfectly
  straight? Also add a setting where I can change the height my character is looking during the physics adjustment so we can visualize after we
  have changed it." (The demo look is yaw 0 and pitch `DefaultPitch` = Spike −12°, Set 55°, Receive 45°; since T-143 the pitch lives only in the
  white-ball handle and the Advanced bars, which he didn't find.)
- **Do:**
  1. **Simple panel, always visible:** a "Look height" slider (the demo look's pitch, `PitchDown`..`PitchUp`) with the current degrees, plus three
     quick buttons **Down / Straight / Up** (−30° / 0° / +30°, Config) and a "Reset to default" for the mode. Moving it only changes the demo look
     (never a Tune path), same as the white-ball handle; the two stay in sync.
  2. **Compare-looks view (toggle "Show other looks"):** draw faint extra lines for the same shot at look −30 / 0 / +30 (Config list) beside the main
     one, each with its own small landing disc + IN / OUT tint, so after a physics drag he sees how the change plays across look heights at once.
  3. Readout shows the look ("Look: −12° down, straight ahead").
- **Rows:** slider ↔ handle sync, presets set the pitch exactly, no Tune request from look changes (mutation: a look change sending a TuneRequest is
  caught), the extra lines equal `BallPhysicsEdit.flight(demoShot(mode, yaw, pitch_i))` for each listed pitch. **Studio:** captures of Spike at
  Down / Straight / Up and the compare view on, PNGs to coord/coder/captures/t146-* (the Architect sends them to the human).

### T-145 — Rojo self-heal: the coders detect a stale Studio and reconnect Rojo themselves, every time (human 1:56 PM PST Dec 1)
- **Status:** **ACCEPTED 4:15 PM PST Dec 1** (A 803ade2 + R-179 fix 79e278a, CI green on 79e278a). Was: lane A, NOW (T-144 step 1 made permanent).
- **2:20 PM:** in code (A 803ade2, CI green via a0607a0; reconnect click proved in Studio). **Accept when R-179 lands** (watchdog start path broken by a `\r` escape).
- **Human:** "let's build something that allows you to physically click the reconnect button on my pc because this seems to be a recurring issue".
  Rojo dropping (PC sleep, a `rojo serve` restart, the WebSocket 400 seen last night) has blocked every Studio row twice in two days.
- **Build (tools/** + coord, no gameplay code):**
  1. **Sync stamp:** a generated, git-ignored `src/shared/SyncStamp.luau` (`return "<HEAD sha>-<UTC time>"`), rewritten by `tools/sync_stamp` whenever the
     loop starts Studio work (and by check_all's Studio step). Studio is in sync when `require(ReplicatedStorage.Shared.SyncStamp)` equals the file.
  2. **`rojo serve` watchdog (PowerShell, `tools/rojo_watchdog.ps1`):** if nothing listens on 34872, start `rojo serve default.project.json` from the clone,
     hidden, logging to `.cache/rojo-serve.log`; one instance only (lock file); safe to run every iteration. A how-to line for an optional Windows
     Task Scheduler entry at logon (the human's choice; don't install it without him).
  3. **Reconnect routine (`tools/rojo_reconnect.md`, run by A through Studio MCP):** check the stamp with `execute_luau` (Edit); if stale →
     `screen_capture` → find the Rojo widget (open it from Plugins → Rojo if hidden) → `user_mouse_input` click **Connect** (or Disconnect then
     Connect) → wait ≤ 10 s → re-check the stamp; up to 3 tries; then a clear STATUS-A line + HUMAN.md "needs a click" only if all fail. Record the
     button's screen position in `.cache/rojo-button.json` to try first next time (re-find it by capture if the click doesn't sync).
  4. **Every lane-A iteration that touches Studio runs 2 → 3 first** (add it to A's loop notes in STATUS-A / the coder prompt file A owns).
  5. **Look first** for a built-in option in the Rojo plugin's settings (auto-connect / reconnect on start) for this Rojo version; if one exists, turn it
     on via the same MCP clicks and say so — it complements, doesn't replace, the stamp check.
- **Never:** publish, edit scripts inside Studio, change Studio settings beyond the Rojo widget, or click outside Studio's window.
- **2:00 PM update (A 3d7d68b proved the MCP route can't do it: capture is viewport-only, mouse input is Client-only, plugin toggles are built-in only).
  Step 3 goes through the OS instead, from the PC shell (PowerShell, `tools/rojo_click.ps1`):** bring Studio's window to the front
  (`AppActivate` / `SetForegroundWindow` by process `RobloxStudioBeta`), capture **that window's rect** to a PNG (`Graphics.CopyFromScreen`, T-142's method),
  look at the PNG yourself to find the Rojo widget / Connect button (open it via the Plugins tab if hidden), then click it with user32 `SetCursorPos` +
  `mouse_event` **only if the point is inside Studio's window rect** (refuse otherwise), restore the cursor, and re-check the stamp. Save the button's
  position relative to the window in `.cache/rojo-button.json`; next time try it first, re-capture if the stamp doesn't sync. The human asked for this
  ("physically click the reconnect button on my pc"), so clicking inside Studio's window is authorised; nothing outside it.
- **Rows:** pure parts only (stamp parse / compare, watchdog's port + lock decisions as functions with a fake `netstat` table) + mutation; the click path is
  Studio-only — prove it once: disconnect Rojo yourself via the widget, run the routine, show the stamp re-synced (captures in coord/coder/captures/t145-*).

### T-144 — Try to reconnect Rojo yourself, then screenshot the drag-the-ball editor for the human (human 1:53 PM PST Dec 1)
- **Status:** OPEN — **lane A, NOW** (before more T-139 items)
- **Human:** "Show screenshots" (of what landed since 11 AM — the T-143 drag editor is the visible part). Studio has old files because Rojo stopped syncing.
- **Step 1 — reconnect (try, ≤ 10 min):** from the PC shell check whether `rojo serve` is running for your clone (port 34872); if not, start it in the
  background from your clone (`rojo serve default.project.json`). Then in Studio via MCP: `screen_capture` to find the Rojo plugin widget (Plugins tab →
  Rojo), click **Connect** with `user_mouse_input`, and confirm the sync by reading a new file back (e.g. `Shared.PerfProbe` size = the repo's, or
  `BallPhysicsEdit.solveTime` exists). Don't change Studio settings beyond that; never publish. If it can't be done from the loop, say exactly what
  blocks it in STATUS-A (the human will do it at home).
- **Step 2 — if synced:** Play Solo as Peter3ta → Owner → Tools → Ball physics. PNG/JPG captures (T-142's method, `coord/coder/captures/t144-*`):
  Spike and Receive, each with the four handles visible (ball / landing / peak / time), one mid-drag of the landing handle (line moved, readout changed),
  one of the peak handle, and the simple panel + Advanced open once. ~6–8 files. Commit them + a 5-line STATUS-A note.
- **Step 3 — if synced:** go straight on to the parked Studio rows (T-139 before / after with PerfProbe, T-143, R-175, R-176 native on / off, T-141 when C lands).

### T-143 — Ball Physics editor: drag the ball's path to set the physics, instead of judging it with bars (human 11:10 AM PST Dec 1)
- **Status:** OPEN — **lane A**, after T-142 and the BodyAnimator pooling (T-139 suspect 1) unless the human reorders.
- **Human:** "Rather than all these bars judging the travel path I want to drag the ball as well and adjust the physics that way."
- **Design (Architect; the human can correct it):** in the editor's 3D view, the drawn path gets **draggable handles**; dragging one back-solves the
  mode's physics values so the demo shot (same contact, same Power) goes through the handle. Live line while dragging; the values go to the server
  through the existing merged / throttled `Net.TuneRequest` path on release (and at most every 0.2 s while dragging), owner-only as today.
  1. **Landing handle** (the IN / OUT disc, dragged on the floor): **sideways** = aim yaw (demo aim only, no physics change); **farther / shorter
     along the aim** = the mode's Speed multiplier (Receive: Distance) solved so the shot lands at the dropped spot.
  2. **Peak handle** (the highest point of the path, dragged up / down): the mode's Drop multiplier (Receive: Arc) solved for that apex height while
     the landing stays where it is (solve Speed + Drop together, 2 unknowns, 2 targets: Newton / bisection on `BallPhysicsEdit.flight`).
  3. **The ball itself at the contact** (dragged around the hitter): launch direction (yaw / pitch) for the demo — this replaces the aim bars.
  - Curve (air drag) has no handle: it stays a slider under **Advanced**. The simple panel shows only the readout + mode / view buttons + Export /
    Reset; the bars move into Advanced (kept for exact values), not deleted.
  - Values clamp to their TuneList ranges; a drop the physics can't reach (e.g. past max speed) snaps the handle to the nearest reachable point and
    shows "max" in the readout. Undo = Ctrl+Z for the last drag (client-side stack of the values sent).
- **Pure core first (BallPhysicsEdit / BallPhysicsEditorModel):** `solveLanding(mode, aim, power, target)` → Speed mult; `solvePeakAndLanding(...)` →
  Speed + Drop mults; `aimFromDrag(...)`. Rows: round trip (solve → flight lands within 0.1 stud of the target, apex within 0.1) for all 3 modes ×
  5 targets; out-of-range snap; sideways drag changes no Tune path; mutation (solver ignores drag or gravity scale → caught).
- **Client:** handles = small spheres with hover highlight, mouse ray onto the floor plane (landing) / a vertical plane through the path (peak) /
  a sphere around the contact (ball); works in all 3 views; no real mouse under the input lock (debug bridge drives it in Studio).
- **Studio (A):** each mode: drag landing farther → readout distance and Export show the new Speed; drag peak up → Drop changes, landing stays;
  drag the ball → aim changes, no Tune change; Ctrl+Z; Reset. Captures as PNGs in coord/coder/captures/ (T-142's method).

### T-142 — Screenshots of the Ball Physics editor's power control in Receive / Set / Spike, for the human (human 11:06 AM PST Dec 1)
- **Status:** **ACCEPTED 11:24 AM PST Dec 1** (A bc8504f: 11 JPGs in coord/coder/captures/t142-*, sent to the human). Was: OPEN — **lane A, NOW** (≤ 20 min, before the pose-path work; Studio MCP is connected and the editor (cc95229) synced before Rojo stopped)
- **Human:** "Screenshot to me what it looks like when customizing the power for receive set and spike". He is away from the PC; the Architect sends him the files.
- **Do:** Play Solo as Peter3ta → Owner menu → Tools → Ball physics. For **each mode (Receive, Set, Spike)**, two shots: Power bar at a low value and at a high
  value (e.g. 30 % and 100 %), Baseline view, panel visible, so the line / landing disc / readout visibly change. Plus one shot of each mode's BALL sliders
  (Speed / Drop / Curve, Receive's Distance / Arc) with Advanced open once.
- **Save as real PNG files**, not only the MCP image: capture the Studio window from the PC shell (PowerShell `System.Drawing` `CopyFromScreen` of the Studio window
  rect, or `Add-Type` + `Graphics.CopyFromScreen`), ≤ 1600 px wide, into `coord/coder/captures/t142-<mode>-<power>.png` (~7–9 files, keep each < 600 KB).
  If Studio is minimised / off-screen, restore it first; if the PC can't capture, say so in STATUS-A and attach what MCP's `screen_capture` gives.
- Commit the PNGs + a 5-line STATUS-A note (what each shows). No code change.

### T-141 — The ball is 25 % bigger, and so is its hitbox (human 7:50 AM PST Dec 1)
- **Status:** OPEN — **lane B from 4:50 PM Dec 1** (C's claim lapsed; Q-095 → **A-140**: B finishes it from C's WIP, credited), in the same unit as T-140 — **one** default-hash change and one bot re-baseline for both.
- **Correction (5:10 PM PST Dec 1, A-140 (2)):** the "every touch test already adds the ball radius" line below was wrong for **Set and Spike**: `setSweepFraction` / `spikeSweepFraction` test the ball **centre** (tolerance only). Binding: Set and Spike get the **radius growth** only — inflate = `(Ball.Diameter − Ball.TouchRefDiameter) / 2 + tolerance` with a new `Config.Ball.TouchRefDiameter = 1.5` (the size their boxes were tuned at), so today (1.5) is bit-identical and at 1.875 every touch kind reaches 0.1875 farther, which is what the reach row below asks.
- **Human:** "make the ball 25 percent bigger which also means a bigger ball hitbox".
- **Do:** `Config.Ball.Diameter` 1.5 → **1.875**. Every touch test already adds the ball radius (`TouchMath.segmentHitsShape(…, Diameter / 2 +
  tolerance)` for receive / set / spike / block / dive, BlockResolve, AttackProbe), so the hitbox grows with it: no per-hitbox change. Check every
  other `Ball.Diameter` reader (28 files: floor contact, net / antenna / tape clearance, in / out line call, BotBrain / BotTeam caps, the drawn
  ball / shadow / marker / replay / ball-physics demo sizes) and any literal 0.75 / 1.5 standing in for it (grep). Make it a TuneList entry if it
  can be read live everywhere; if not, Config only and say which readers block it.
- **Rows:** a touch at the old reach + 0.18 studs misses at 1.5 and hits at 1.875 for each touch kind (+ mutation: radius not added); floor contact /
  landing height = new radius; a ball touching the line by its edge is IN; net clearance uses the new radius; drawn ball size = Diameter.
- **Bots (B):** same re-baseline as T-140 (one run for both).
- **Studio (A):** batch with T-140 / T-139: the ball looks 25 % bigger, its shadow / marker match, a touch at the edge registers.

### T-140 — The ball travels 30 % slower: same paths, more time (human 7:47 AM PST Dec 1)
- **Status:** OPEN — **lane B from 4:50 PM Dec 1** (Q-095 → A-140: B finishes T-140 + T-141 from C's uncommitted WIP as one unit, credits C, then re-baselines the bots); was lane C.
- **Human:** "make the ball travel 30 percent slower". **Architect's reading (told to the human, he can correct it):** every ball flight takes
  1 / 0.7 ≈ 1.43× as long, but lands in the **same place on the same arc** — a slower game, not shorter shots. (Only lowering speeds would make
  every spike / set / pass fall short.)
- **How (one knob, physics layer):** `Config.Ball.TimeScale = 0.7` (TuneList, owner-editable live; 1 = today). With linear drag, scaling time by
  s keeps the path exactly when launch velocity × s, gravity × s², drag × s. Apply it **once**, where a ball's flight is built / stepped
  (Trajectory / BallSim / TouchMath builders, the serve toss, net bounces, float window), not per caller. Every **time** in Config that is "how long
  the ball takes" (Set tempo times Quick / Medium / High, float window, serve toss timings, anything solved against flight time) scales by 1 / s
  through one helper, so set shapes and tempo heights stay the same; speed caps (Spike / Set / Serve Max / Min speed) scale by s. **Not scaled:**
  characters (jump, run, dive, charge times, reaction) — that is the point: players and bots get more time.
- **Rows:** for every touch kind and the toss: path at s 0.7 = path at s 1 point-for-point at t / s (≤ 0.01 studs), landing identical, flight
  time ×1/0.7 (+ mutation: speed-only scaling caught as a short landing); tempo heights unchanged; TuneList / owner live edit of TimeScale
  round-trips; BallPhysicsEdit readout shows the new times. MatchSim: new default hash stated; flag-0 `--same` is expected to differ (say so).
- **Bots (B, right after):** they plan through the same physics, so they adapt; re-run the phase standard on the new default (side-out / kill /
  dig vs the old) and report — no handicap, PERFECT BOTS. Fix any planner time literal the rows expose.
- **Studio (A, batch with T-139):** a rally at s 0.7: serve, pass, set, spike look 30 % slower, same landings; the ball-physics editor readout.

### T-138 — BotService local headroom + a compile gate that catches the 200-local limit offline (Q-084 / A-129, Architect 5:10 AM PST Dec 1)
- **Status:** OPEN — **ACCEPTED IN CODE 7:10 AM PST Dec 1** (B 6d6047b; CI green on c63684f / 3e22fac, which contain it): BotService max headroom **31** (≥ 20), Lune failed on it before the refactor (calibration row), every other module passes; `tools/compile_gate` in check_all (step 2b) and CI; `--same` IDENTICAL 32 sets on bf8c1c09. **A-129's interim "no new top-level local" rule is lifted** (the gate enforces the limit now). Owed: A's Bots6 rally row (BotService loads, 0 errors); A's later Play Solo sessions on d0c062c+ already showed 0 errors, so this is a formality. Was: lane **B** (owns most of BotService). **When:** right after T-129's commit, before the A-126 split. ≤ 60 min.
- **Why:** A's first R-170 build passed every offline check and CI, then BotService **failed to load in Studio** ("Out of local registers …
  exceeded limit 200": no bots, no debug bridges — a dead live server). Headroom at HEAD is ≤ 3 locals; B and C add BotService locals often.
- **Do:**
  1. **Refactor (behaviour-neutral):** group BotService's top-level state and helpers so Lune's `luau.compile` passes on it with ≥ 20 dummy
     top-level locals appended (A-129). Ways, in order of preference: move cohesive helper groups into `do` blocks that assign forward-declared
     locals; gather related scalars / tables into one state table (`local S = { … }`); move a self-contained group (e.g. the autopilot slot,
     debug bridges, rally logging) into a sibling module under `src/server/Services/BotService/` or `src/server/`. No logic change, no Config
     change. `--same` on the default (**32ea16e8**, or the then-current one after T-129) must be IDENTICAL.
  2. **Gate:** `tools/` check (wired into `check_all` and CI): every `src/**/*.luau` compiles with Lune, and again with 10 non-foldable dummy
     top-level locals appended; message as A-129 says. Calibration rows: HEAD-before-refactor BotService fails, every other module passes;
     after the refactor all pass. Report the max N for BotService.
  3. Remove the interim rule from your notes once green (A-129's "binding now" line ends when T-138 is ACCEPTED).
- **Acceptance:** gate in check_all + CI and green; BotService max N ≥ 20; `--same` IDENTICAL; Studio (lane A, next batch): BotService loads
  (one Bots6 rally, 0 errors) — a 2-minute row, batch it.
