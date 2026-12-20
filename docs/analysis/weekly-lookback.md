# Weekly look-back (Architect; newest block on top; procedure in docs/handbook/09-architect-review.md, "Learning loop")

## Week of Sun Dec 13 – Sat Dec 19, 2026 (written 1:0x AM PST Dec 20, scheduled Architect run)

Nothing new: 0 coder commits (lanes still off since 10:4x PM PST Dec 9), 0 reviews / tasks / answers, 5 Architect doc commits
(look-back, learning log L-27 … L-29, FxKit v2.13.0 docs); main CI not triggered; coord-lint 1/1 green; Live report 17/17 red (same cause,
read key, HUMAN.md F2 / T-177). No new checks queued.

## Week of Sun Dec 6 – Sat Dec 12, 2026 (written 12:1x AM PST Dec 13, scheduled Architect run)

Window: 2026-12-06 00:00 PST → 2026-12-13 00:00 PST. Counts come from a throw-away script again (T-217's `tools/weekly_lookback.py`
is still OPEN): the R headers R-210 … R-260 in `coord/architect/REVIEWS.md` + `archive/*.md`, STATE's ID counters at both ends, `git log`
and the CI workflow's runs on `main`. **The coder lanes were off from 10:4x PM PST Dec 9** (human: "VFX first, coders off"), so this is
a 3.9-day coding week; Dec 10–12 was the human's own VFX skill / bot work.

**Volume:** 867 commits (378 Architect) · 51 reviews (R-210 … R-260) · 60 tasks (T-216 … T-275) · 86 answers (A-202 … A-287) ·
211 CI runs on main (124 success, 2 failure, 85 cancelled by newer pushes).

**1. R-### by bug class and by lane**
- Severity: 2 blockers (R-234, R-236, both red main), 7 major, 41 minor, 1 nit.
- Class (explicit `class <letter>` in the header; 33 of 51 tagged): **F frame rate 11** (4 of them the "≤ 12° a 60 fps frame" joint-rate
  rule), **D exit paths 8**, K replication order 5, C prediction / feedback 4, L re-entrancy 4, A time base 3, I untrusted input 2, G latency 1;
  B, E, H, J 0. **18 untagged (35 %, down from 43 %)**: named classes instead of letters ("sim ≠ game" 2, "limb through the floor" 2,
  "Config tuned against a range the fit moved" 2, documentation / stale comments 4, red main 2, flash safety 1, spec match 2, API fact-check 1,
  geometry 1, throttled-frame solve 1).
- Lane (`Coder X` in the header): C 26, A 14, B 10, any lane 1.
- Reading: D fell from first (25) to second (8) — L6's exit rows are working even before T-216's lint; F rose to first, driven by the joint-rate
  rule and the live-vs-offline animation rows. The second "sim ≠ game" pair (R-247 → R-250, FxStage staging a touch the game never makes)
  repeats last week's "one model" class in VFX tooling.

**2. Red main** (a failure until the next green run of the failing check): **2 stretches, 78 and 106 min, total ≈ 3.1 h** (last week: 10,
median 19.5 min). Fewer but much longer, because neither cause was a check the author ran before pushing.
| failing head | cause | to green |
|---|---|---|
| c567a26 (C, T-240 part 2) | `selftest` (coord-lint.yml): the lane-event hooks used `${CLAUDE_PROJECT_DIR:-.}`, which the anchoring row forbids; `check_all` did not run `test_coord_lint.py` (R-234) | 78 min (90b6428) |
| aafa30f (**Architect**, vfx-flipbook motion preview) | `skill_sync`: `docs/skills/vfx-flipbook` edited without the `.claude/skills` mirror; the Architect's pre-commit hook runs only coord_lint (R-236) | 106 min (A 3e18fff; green on 73463c8) |
- R-234's half is fixed: `check_all` now runs `test_coord_lint.py` when the change touches it. R-236's half is not: the Architect still has no
  local mirror check (no lune in its container). → **T-276**.

**3. Rework:** 7 of the 20 tasks named in an R header got two or more R: T-268 (7, the latency / Studio-rows pass), T-208 (5),
T-271 (3), T-202, T-184, T-211, T-258 (2 each). T-268 is a sweep task whose rows are expected to find things, so it inflates the count.

**4. Task time** (a lane's `… claimed by X` commit → its first commit naming that ID; Coder stamps PST on both, L12): 154 pairs,
**median 0.69 h** (p25 0.36, p75 1.03, max 10.1). By lane: A 0.55 h (66), B 0.74 h (42), C 0.74 h (46). Up from 0.43 h: more Studio /
film work and longer sweeps (T-253 part B).

**5. Tokens per unit:** no table this week. STATUS-C's last edit is Dec 9 5:29 PM PST and the lanes stopped that night, so T-174's weekly
`iter_report` table (due ~Dec 12) was never run. Owed by lane C at the first iteration after the lanes are relaunched (no nag: the human
relaunches them when he is done with VFX).

**Checks queued (L0):**
- **T-276** — the Architect's pre-commit hook byte-compares `docs/skills/**` with its `.claude/skills/**` mirror when either is staged
  (Python, no lune), so an R-236 never reaches `main` again.
- **T-217 moves to the front of the SHARED POOL**: L15 recurred (18 of 51 untagged) because its check is still OPEN. Until it lands, the
  Architect writes `class <A–L>` or a quoted class in every new R header.
- Lessons: **L16** added (a check that only CI runs turned main red twice); L15 updated with this week's count.

## Week of Sun Nov 29 – Sat Dec 5, 2026 (written 12:15 AM PST Dec 6, scheduled Architect run)

Window: 2026-11-29 00:00 PST → 2026-12-06 00:00 PST. Counts come from a throw-away script over the repo (git log, the R headers in
`coord/architect/REVIEWS.md` + `archive/*.md`, STATE's ID counters at both ends) and the GitHub Actions runs on `main`. **T-217** turns
the script into `tools/weekly_lookback.py` so next week's numbers are one command.

**Volume:** 1 817 commits · 120 reviews (R-090 … R-209) · 101 tasks (T-115 … T-215) · 125 answers (A-077 … A-201) · 441 CI runs on main.

**1. R-### by bug class and by lane**
- Severity: 22 major, 77 minor, 1 nit, 7 blockers (R-156 live game; R-158, R-160, R-177, R-178, R-185, R-188 red main), 13 closed headers with no severity left.
- Class (RUN.md A–L, 69 of 120 tagged): **D exit paths 25**, F frame rate 13, C prediction / feedback 12, K replication order 12,
  A time base 7, B mirrored timed state 5, G latency 3, E clock 2, H multiplayer 2, I untrusted input 1, J 0, L 0 (some R carry two).
  **51 untagged**: mostly "sim ≠ game / one model" (bot planner vs body vs game), test-infra and red-main lint items.
- Lane (first lane the section names; approximate): A 37, C 38, B 28, unattributed 17.
- Reading: exit paths are the repeat offender even with lesson L6's rows; the untagged half hides the "one model" class (planner ≠ body ≠ game), which drove most of B's majors.

**2. Red main** (CI workflow on `main`: a failure until the next success): **10 stretches, median 19.5 min, max 45 min, total ≈ 3.3 h.**
| failing head | cause | to green |
|---|---|---|
| 5b78ee4 (C, T-123 slice 0c) | sweep cache keying (R-158) | 20 min |
| 95b5e18 (T-128) | a SetterCall row lost its natural case after another lane's rebase | 4 min |
| 161ffe6 (C, T-130) | STATUS-C heading failed the CoordFiles lint (R-160) | 27 min |
| 5f03d10 (A, T-139) | not bit-identical: PoseBench.spec (R-177) | 23 min |
| 2f6bef7 (A, R-177 addendum) | STATUS heading lint again (R-178) | 20 min |
| 7a6e596 (B, T-139 suspect 5) | a row pinned the old write pattern | 6 min |
| d81efdb (B, A-151) | new rows failed on the one-ball default (R-185) | 13 min |
| a0f7dd6 (A, A-157) | SpikeFit tap touchdown row | 45 min |
| 92cb57d (B, A-164 step 3) | FLAG tag on the value line (R-188 → L3, FlagLedger spec) | 19 min |
| 450d06f (C, T-174 part 1) | iter_report rows | 18 min |
- No red main since Dec 5 10:53 AM. The STATUS-heading lint pair (R-160, R-178) has not recurred since Dec 1.

**3. Rework:** 15 of the 32 tasks named in an R header got two or more R (upper bound: some pairs came from one review run).
Most: T-118 (4), T-120 (4), T-202 (3). The bot / one-model tasks dominate.

**4. Task time** (a lane's claim commit → its first delivery commit for that ID; both stamps from the Coder's own commits, L12):
97 pairs, **median 0.43 h** (p25 0.26, p75 0.82, max 3.7). By lane: A 0.40 h (45), B 1.02 h (19, long sweeps), C 0.34 h (33).

**5. Tokens per unit** (STATUS-C's T-174 part 1 table, 7 days to Dec 5 02:22 PST; the next table is due ~Dec 12):
A 669.6 Mtok over 118 WORKED (5.67 / unit; IDLE 76 Mtok = 11 %), B 364.5 (5.06), C 303.8 (5.06); cache reads ≈ 97 %; ≈ $893 API-equivalent.
The idle gate (T-174 part 2) landed after that window; next week's table shows whether IDLE cost fell.

**Checks queued (L0):**
- **T-216** — class D exit-path lint: per-character state in a client controller is reset on respawn or says `-- persists:` (SHARED POOL 8).
- **T-217** — new R headers must name their class (coord_lint) + `tools/weekly_lookback.py` (SHARED POOL 9).
- Lessons: **L15** added (untagged reviews); L6's check column will name T-216 when it lands.


