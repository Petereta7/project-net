# Architect state (memory between scheduled runs)

- **Last reviewed commit:** 05039b5 (live 3:10 AM PST Dec 5: T-193 + T-176 ACCEPTED; T-194 uploads blocked on the human's upload folder; default hash a9923504). **U2 trim DONE 3:05 AM** (TASKS header ~17 KB, REVIEWS ~8 KB; logs in archive/TASKS-log-nov30-to-dec5.md, archive/REVIEWS-old-open.md; T-195 audits the old open reviews). **Archive at the next scheduled run:** T-179, T-187, T-191, T-193, T-176 (task bodies → TASKS-done.md). **New check-in entries go at the top of the dated list under CURRENT ORDER; keep the header ≤ 20 KB** (move older entries to the log archive).
- **Scope:** PROTOTYPE (ROADMAP top, 2:25 PM Nov 28).
- **Current milestone (old):** M2 built — Stillpoint technique (T-067 → T-068) now; animations paused. Tier 2 serve queued behind it (T-011 rules, T-048 floater, T-049 jump serve).
- **Next task ID:** T-196
- **Next review ID:** R-196
- **Next answer ID:** A-183
- **Next run-request ID:** X-012
- **Project status:** IN_PROGRESS


## Standing reminders (keep this file ≤ 15 KB: archive older notes to `archive/STATE-notes-*.md`)
- Re-read STATE right after every pull before writing an ID; in any edit script, re-read each file before editing it, and assert STATE starts with `# Architect state`.
- **`docs/art/vfx/pass2/recipe.json` is read by `tests/FxMath.spec`** (T-194): editing it alone turns CI red. Change it only together with a task that has A update `Config.Anim.Fx`.
- A check-in with nothing new makes no commit (U4). The tooling and usage plan is in `docs/plans/TOOLING_AND_USAGE_PLAN.md`.
- **Human (8:20 PM Dec 4): "when I ask you to do research do complete research".** Cover every facet of the topic, not just the part asked about: principles, measurement against our build, how it applies to every relevant pose or system, sources, and concrete changes. Scope it first, then run parallel agents and synthesize.
- Older notes: `archive/STATE-notes-nov29-to-dec4.md`, `archive/STATE-notes-to-nov29.md`.

## Notes to future self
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
- 3:07 AM PST Dec 4 scheduled run (11:07Z): reviewed 80f45eb..234d325 (the 3:03 live check-in 234d325 had logged T-158 / A-180 without the
  code read; T-171.5 wasn't logged). Clone detached + stale shallow main again → `checkout -B main origin/main` (no add_repo tool).
  - **CI green on 584c023, 623258a, a23f943 → T-171.5 ACCEPTED, A-180 retag accepted, T-158 CLOSED confirmed** (status line updated).
    SealLine flag-0 equivalence traced (sealSpot returned bp.spot → no fall-back). Handbook 07 ledger: SealLine deleted, AttackCal KILLED.
  - **Ledger undecided = 3** → A-179 gate met → **new T-173** (bot hitters turn toward their aim, `Bot.AimTurn` 0; B part 1 after T-171.6,
    C part 2 `tools/aim_cue` after R-193, A Studio rows before the flip). Rule declared: no harm (SAME ×3, whiffs ≤ +0.5 pt), one 15° round.
  - **Spot-check ServeService** (B / E / J / K): hold attribute is a plain boolean (not timed), only GameClock.now, no float32 times, the
    toss is one BallService trajectory. No new R. **Next spot-check: BallRenderer**, then ActionController.
  - Class E: deletions + Config only. No new questions (Q-131 last, answered). R-193 still OPEN (C claimed fca0506).
  - **Lane A silent since 07:39Z (3.5 h)** → FYI line in HUMAN.md (restart A's window). Don't repeat it next run; if A is back, note it.
  - Owner still owes (no reply yet): T-172 rise size, R-191 run look (pass 2), A-172 lean 0 vs 10, T-162 hit-stop / kick feel, T-154 marker choice, Nov 29 API-key step.
- 2:07 AM PST Dec 4 scheduled run (10:07Z): reviewed b40ea2b..80f45eb: B cb55ccb (T-171.4 ReadMatch delete) + B's T-171.5 claim.
  Clone detached + stale local main again → `checkout -B main origin/main` (no add_repo tool needed; push access present).
  - **CI green on cb55ccb → T-171.4 ACCEPTED.** Flag-0 equivalence traced (left = ∞ → no unreached spots; greedy loop = old match=nil
    branch). Handbook 07 ledger: ReadMatch deleted, SetPredictsHitter KILLED (kept).
  - **Owed by B:** Config retag of `Bot.SetPredictsHitter` to KILLED (A-180) in the T-171.5 commit; check it lands (tools/flags → 4 undecided).
  - **Spot-check TouchService** (L / J / A): contested touches → `stale` + TouchRejected, same-player double → own_touch, no attributes. No new R.
    **Next spot-check: ServeService**, then BallRenderer.
  - Class E: deletions only. No new questions, HUMAN.md unchanged. C's T-158 step 3 phase standard still running.
  - Owner still owes (no reply yet): T-172 rise size, R-191 run look (pass 2), A-172 lean 0 vs 10, T-162 hit-stop / kick feel, T-154 marker choice, Nov 29 API-key step.
