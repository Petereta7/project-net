# Debugging and Validation Guide: Project NET Knowledge Base

> Compiled 2026-12-03 from books, papers, engineering blogs and Roblox docs (list at the end), applied to our toolchain:
> Lune specs with mutation rows, the seeded match sim and its default hash, the phase standard (`sim_sweep --phases 4
> --against … --early-stop`), Studio MCP playtests, CI, and live recordings.
> Reference only. It does not change PROTOCOL.md or ARCHITECTURE.md; the Architect promotes any rule from here into those files.
>
> **Confidence tags**
> - **[V]**: read at the source this pass (Dec 3 2026).
> - **[V2]**: read through a reliable secondary source (a review, a summary, a letter that quotes the paper). The primary was not fetched.
> - **[U]**: from memory or inference, not re-checked this pass. Treat as possibly wrong.
> - **[NET]**: a fact about our repo, read from the code or coord files on Dec 3 2026.

---

## TL;DR

1. **Reproduce first, as a command.** A bug isn't being worked on until it has a one-line repro: a `match_one` seed, a
   spec row, a `sim_sweep --same` diff, or a Studio script. "Make it fail" (Agans) comes before any theory. [V2]
2. **Write hypotheses down, change one thing per run, and keep a log** (Zeller's logbook, Agans rules 5–6). If ten
   minutes of quick-and-dirty debugging hasn't found it, switch to the written method. [V]
3. **Bisect whenever there is a known-good commit.** Our sim is deterministic per OS, so `git bisect run` with a
   hash or `--same` predicate finds the first commit that changed a seed's behaviour in about log2(N) runs. Bisect on
   the same OS as the baseline, and use exit 125 for commits that can't be tested. [V]
4. **Fix the root cause, then add a regression row that fails on the parent commit and passes on the fix, plus a
   mutation row.** "If you didn't fix it, it ain't fixed" (Agans rule 9). [V2]
5. **Validation goes cheapest first:** static checks, then affected specs, then the full suite on CI, then the sim
   (hash, `--same`, phase standard), then a Studio playtest, then live telemetry. Each layer catches bugs the others
   can't. None replaces another. [NET]
6. **A golden hash is a tripwire, not proof of correctness.** Every default-hash move needs a stated cause and a phase-standard
   result. A golden is never re-pinned just to make red go green. [V]
7. **The phase standard already matches good practice:** paired seeds, a seed-clustered delta-method SE, t on
   seeds − 1 df, O'Brien-Fleming looks, Bonferroni across the declared metrics, equivalence margins declared up
   front, and a coverage simulation. The gaps are seed overfitting (always the same 60 seeds), effect sizes that are
   too big when a run stops early, and checks on the denominators of ratio metrics. §4 has the fixes. [NET + V]
8. **Floats differ across OSes in the last bits** (libm `sin`/`cos`/`atan2`; that was R-177). Use exact equality only
   within one process on one OS. Across OSes, use per-OS pins or a tolerance chosen with Dawson's rules. Keep
   transcendental functions out of anything that must hash identically across OSes. [V + NET]
9. **Netcode bugs show up only under lag.** Every prediction or reconciliation change gets a Studio row at a fixed lag
   matrix (Network Simulator: latency, jitter, loss up to 0.5 %; legacy `IncomingReplicationLag`), and every server
   correction is logged with tick, input sequence, predicted value, authoritative value and reason. [V]
10. **The Architect verifies; it doesn't just read reports.** Check CI for the sha, read the diff, re-run one claimed number,
    ask for failing-before and passing-after evidence, read every change to `tests/` for weakened rows, and apply one
    mutation yourself. "All tests pass" on its own tells you very little (Anthropic). [V]

---

## 1. A debugging procedure

### Principles

- **Agans' nine rules** [V2, via D. A. Wheeler's review]:
  1. Understand the system.
  2. Make it fail.
  3. Quit thinking and look.
  4. Divide and conquer.
  5. Change one thing at a time.
  6. Keep an audit trail.
  7. Check the plug.
  8. Get a fresh view.
  9. If you didn't fix it, it ain't fixed.

  Points to note: "start from a known state", "watch for probes that change behaviour" (instrumentation that hides the bug),
  "fix known bugs and noise first", "compare against a working version / what changed since it last worked", and
  "fix the process that let the bug occur".
- **Zeller's scientific debugging** [V]:
  - The loop is observe → hypothesis → prediction → experiment → conclusion.
  - Each new hypothesis must explain all earlier observations. Keep the hypotheses that passed and drop the ones that failed.
  - Keep a debugging logbook so the work can stop and resume.
  - "Explicit debugging": state the problem out loud or in writing.
  - Quick-and-dirty debugging is fine for about 10 minutes. After that, "go for the scientific method instead".
- **Delta debugging** (Zeller) [V]:
  - Automatically simplifies a failing input to a minimal one that still fails. Mozilla: 896 lines of HTML → 1 line; 95 user actions → 3.
  - Isolates the failure-inducing subset of a change. GDB: 178,000 changed lines → 1 change.
  - Applied to program states, it gives the cause–effect chain.
- **git bisect** [V]:
  - A binary search over history.
  - `git bisect run <cmd>`: exit 0 = good/old; 1–127 except 125 = bad/new; 125 = skip; anything else aborts.
  - Exit codes 126 and 127 (shell "not executable" or "not found") count as **bad**, so a broken script gives misleading results.
  - `--term-old/--term-new` names the states for "find when behaviour changed" (not only "broke").
  - `git bisect log`/`replay` save and repair a session.

### Procedure (seven steps)

**Step 1: Reproduce.** Turn the report into a command that fails every time.
- Sim/logic: `lune run tools/match_one <seed> <team> <rallies>` or a single spec row. For a live match, use the recording
  (`tools/live_fetch` → `tools/match_replay` / `seq_replay`).
- Studio: an `execute_luau` script that sets up the scene through InputInject or the server debug bridges, with InputLock on.
- Intermittent? Find the conditions instead of re-running blindly (Agans). Things to vary:
  - seed and phase (the hitter grid offset);
  - fps (30 / 60 / 144);
  - lag;
  - TimeScale;
  - team size.

  Record the repro rate: "fails 7/20 seeds at phase 2".

**Step 2: Minimise (delta debugging by hand or by script).** Shrink while it still fails:
- fewer rallies (start from the first failing rally, or from a state snapshot just before it);
- smaller teams;
- every unrelated `Bot.*` / feature flag at its off value, removed one by one (ddmin over flags: which subset is needed?);
- one phase and one fps.

A minimal repro usually names the subsystem by itself. If one big commit is the cause, ddmin its hunks: revert half the
diff in a scratch branch, test, then recurse.

**Step 3: Hypothesise and look (Agans 3, Zeller).**
- Instrument before theorising: structured log lines, a state diff at the first divergence, a MicroProfiler label.
- Write the hypothesis and its **prediction** in the log: "If the reconcile uses the pre-rewind root, then at lag 0 the
  mismatch count is 0, and at 0.2 s it grows with RTT."
- Guess only to decide where to look next.

**Step 4: Test one change per experiment (Agans 5).**
- One variable per run, compared against the known-good run with the same seed.
- For the sim: same seeds, same phase, `--crn` as baseline, and `--same <baselineDir>` to find the first differing line.

**Step 5: Fix the root cause.**
- Fix the cause, not the symptom: a clamp that hides a wrong velocity is not a fix.
- Check the plug (Agans 7): is Rojo synced? Is Studio running the commit you think? Is the Config value what you think?
  Is the spec actually in the affected set?
- Confirm the fix is what removed the failure (Agans 9): revert it, watch the failure come back, then re-apply it.

**Step 6: Regression row plus mutation row.**
- The row reproduces the minimal case and asserts the behaviour (not the implementation), with a justified tolerance.
- **Evidence:** the row fails on the parent commit and passes on the fix. Record both runs.
- Add a mutation row: re-introduce the bug, or a close variant of it, and note which rows fail.

**Step 7: Write up.** Put it in STATUS / the R entry:
- symptom;
- repro command;
- root cause;
- why no existing test caught it (the process fix);
- the fix;
- the rows added;
- hash moved? (old → new, with the phase-standard result if behaviour changed).

### When to bisect (and how, with our sim hash)

**Bisect when** all of these hold:
- you have a known-good commit;
- the cause isn't obvious after about 10 minutes of reading the diffs since then (Zeller's time box);
- the predicate can be made **decisive**.

Bisection beats reading when three coders push to `main` many times a day.

**Decisive predicates** (best first):
1. **The `--same` log diff** against a baseline recorded at the good commit: exit 0 identical, 1 differs, 2 baseline
   missing a log [NET]. This finds the first commit that changed what happens in a seed.
2. **The report hash** of a small fixed sweep (e.g. 8 matches × 4 phases) compared with the good commit's hash.
3. **An invariant or spec row** that fails (a crash, a net-plane crossing, NaN).
4. **A statistical predicate:** only when the effect is large compared with the noise at the run size. Map "inconclusive" to 125 (skip).

**The script (Git Bash).** Coders A/B/C are on Windows, so run bisect from Git Bash:

```sh
# Record the baseline once at the good commit (same OS as the bisect!)
git checkout <good> && lune run tools/sim_sweep --phases 4 --matches 8 --seed0 1 --out .cache/bisect/base
git checkout main
git bisect start --term-old same --term-new changed <bad> <good>
git bisect run sh -c '
  rojo build -o .cache/bisect/build.rbxl >/dev/null 2>&1 || exit 125   # untestable commit -> skip
  lune run tools/sim_sweep --phases 4 --matches 8 --seed0 1 --same .cache/bisect/base
  s=$?; [ "$s" -le 1 ] && exit "$s"; exit 125                  # 0 same, 1 changed, else skip
'
git bisect log > .cache/bisect/log.txt; git bisect reset
```

**Bisect cautions:**
- `--same` exists only from T-123 part 3 (about Dec 1) onward [NET]. For older ranges, compare the `report hash` line of a
  plain `sim_sweep --matches 8` run against the good commit's hash.
- The tools change across history too, so keep longer predicate scripts **outside** the repo (e.g. in `.cache/`).
- **Intentional hash moves are common:** the default hash moved about 10 times between Nov 28 and Dec 3 [NET]. A hash or
  `--same` bisect finds the *first behaviour change for those seeds*. That is not always the bug. When you know the
  failure's signature, use a predicate on the bug itself (an invariant, a row, a metric threshold) rather than "any change".
- **Same OS as the baseline.** libm differences make a Windows baseline differ from a Linux run with identical code (R-177) [NET].
- **Don't trust a crash as "bad" by default.** `lune` exits 1 on an uncaught error, which bisect treats as bad. If the
  predicate is "metric X moved", map crashes to 125 or to their own term.
- Docs/coord-only commits can be skipped quickly with `git bisect skip $(git rev-list <good>..<bad> -- coord docs)`.
  Our history is linear, so `--first-parent` doesn't matter.

### Apply to Project NET

- **D1. No fix without a repro command.** Every R or bug entry carries the exact command (seed, phase, fps, flags) or
  the Studio script path. A fix report without "fails before / passes after" for that command is incomplete.
- **D2. Ten-minute rule.** If reading the code hasn't found it in about 10 minutes, start a written log in the STATUS
  entry (hypothesis → prediction → result). If a known-good commit exists, bisect next.
- **D3. Find the first divergence, not the last symptom.** For sim or replay mismatches, use `sim_sweep --same` (it names the
  first differing phase, seed and line) before reading code. Riot only ever looks at the first divergence: "only the
  first divergence really matters" [V].
- **D4. Write-ups name the process fix.** Every R closure answers "which layer should have caught this, and what did
  we add so it does next time?" (Agans 9: fix the process).

---

## 2. Validation layers

### Principles

- **Test size (Google) is about what a test may touch**:
  - small = one process, no sleep, no I/O, no blocking calls;
  - medium = localhost only;
  - large = anything.

  The 2010 limits were 60 / 300 / 900+ s. The suggested mix is about 80 % unit, 15 % integration and 5 % end-to-end. [V]
- **Hermetic tests** carry all their own setup and assume nothing about order or shared state. [V]
- **Bigger tests are flakier:** 0.5 % of small, 1.6 % of medium and 14 % of large tests were flaky at Google. Flakiness
  tracks binary size and RAM (r² 0.82 / 0.76). Large tests need more justification. [V]
- **"Test everything you don't want to break"** (the Beyoncé rule) includes performance and failure handling. [V]
- **Roblox's own debugging tools** [V]:
  - Script Debugger: breakpoints, including conditional ones, logpoints, and per-context "Trigger At" Client / Server / Edit;
    Watch; Call Stack.
  - Developer Console (F9).
  - MicroProfiler: Ctrl+F6; `debug.profilebegin/profileend` labels; server recording up to 60 frames.
  - Luau Heap snapshots by Object Tags / Memory Categories / Graph / Unique References / Unparented Instances, with
    `debug.setmemorycategory`.

### The layers

| # | Layer | Our tool | Catches | Misses | Cost |
|---|---|---|---|---|---|
| 1 | Static | stylua, selene, `luau-lsp analyze` (`--!strict`), `rojo build` | Type errors, nil paths, unused/shadowed vars, bad requires, project-tree errors | Logic, timing, numbers | Seconds |
| 2 | Unit (small) | Lune specs on pure modules | Wrong maths, edge cases, gates, Config reads, regressions with exact repros | Integration, engine behaviour, feel | Seconds (affected set) |
| 3 | Integration (medium) | Lune specs over MatchSim / BotService / server rules with fakes | Wiring, ordering, state machines, remote payload shapes, bot ↔ rules contracts | Real engine physics, replication, rendering | Seconds–minutes |
| 4 | Full suite | CI on push (`check_all --full`) | Anything the affected-set heuristic missed; OS differences (Linux vs Windows) | Same as 2–3 | Minutes, async |
| 5 | Sim: identity | Default hash; `--same` | Any unintended behaviour change ("flag 0 is identical", "refactor changes nothing") | Whether a change is *good* | Minutes |
| 6 | Sim: statistical | Phase standard (60 × 4, `--against`, `--early-stop`) | Balance shifts, regressions in side-out / dig / kill / pass, invariant failures at scale | Sim ≠ game gaps (R-165), feel | Minutes–an hour (local / `--host` / `--gha`) |
| 7 | Studio playtest | MCP: `execute_luau`, screen capture, PerfProbe, Network Simulator | Engine physics, replication, prediction/reconcile under lag, animation pops, foot sliding, frame-rate dependence, UI | Rare events, real players' variety | Tens of minutes, lane A only |
| 8 | Live telemetry | DataStore recordings via Open Cloud (`live_fetch`, `live_report`) | What real players hit: device mix, real latency, exploits, sim-vs-game gaps | Root cause (needs a repro in layers 2–7) | Days; uses the shared DataStore budget |

### Ordering within a commit

1. **Before coding:** write or identify the failing row (TDD-style) or the repro command. For a bug, run it and see it fail.
2. **While coding:** keep the inner loop at layers 1–2: `lune run` on the touched specs.
3. **Before commit:** `lune run tools/check_all` (layers 1–3 on the affected set plus the smoke set). Apply each new
   mutation row by hand, see the rows fail, then revert.
4. **If behaviour should not change:** `sim_sweep --same <default-hash run>` must exit 0.
5. **If behaviour changes:** a new default hash, plus a phase-standard comparison against the old default with the
   metrics and margins declared up front.
6. **Push.** CI runs the full suite. A red main is the pusher's blocker.
7. **Studio rows** (lane A) for anything touching the engine, replication, animation or input, at the lag matrix (§6).
   Rows can be "owed", but they are listed.
8. **After a human publish:** check live telemetry against the sim's predictions (rates, invariants, perf lines).

### Apply to Project NET

- **V1. Push every check down to the cheapest layer that can catch it.** If a Studio row found a bug, ask whether a
  Lune row with a fake could have caught it. If yes, add that row too. Studio stays for engine-only behaviour.
- **V2. Keep specs "small" by Google's rules.** No wall clock, no `task.wait`, no file I/O except declared fixtures,
  seeded RNG only, and an injected clock (`ClockLint.spec` already enforces part of this [NET]). Mark any row that
  needs a wall-clock budget, and keep it out of the affected-set logic gate.
- **V3. Each layer's evidence goes in STATUS:** the `check_all` summary line, the `--same` exit code or the new hash, the phase-standard
  table, and the Studio capture paths. A layer that was skipped is written as `skipped (reason)` or `owed (lane A)`,
  never left out.
- **V4. Telemetry closes the loop.** Every balance flip predicted by the sim names one live metric to check after
  publish (e.g. the jump-set share after R-165), with the expected range.

---

## 3. Test quality

### 3a. Mutation rows

**What mutation testing measures** [V]:
- It measures whether the tests detect deliberately injected faults. It is a test-adequacy measure, not a measure of
  whether the code is correct.
- Just et al. (FSE 2014, 357 real faults): mutant detection correlates with real-fault detection **independently of coverage**,
  and more strongly than statement coverage does.
- 73 % of real faults were coupled to common mutants. The rest were algorithm changes, code deletions, calls to a
  similar but wrong method, context-sensitive bugs, invariant violations and numerical errors.

**Limits** [V]:
- Equivalent mutants (a change that doesn't alter behaviour) "cannot generally be detected automatically".
- Many mutants are unproductive. At Google, 85 % of reported mutants were judged unproductive until "arid node"
  suppression (logging, timeouts, config flags) brought that down to 11 %.
- With one mutant per line and suppression, Google shows about 7 per change, at review time. 82 % of mutants that got feedback were
  judged productive.
- Relational-operator mutants were the most productive (ROR 84 %).

**Procedure for a mutation row (manual, as we do it now [NET]):**
1. Pick the **behaviour** the new rows protect: a gate, a boundary, a sign, a tick offset, a dropped term.
2. Apply one small change that a real bug could plausibly make:
   - `<` ↔ `<=`;
   - `+dt` ↔ `-dt`;
   - an off-by-one frame;
   - a missing `* TimeScale`;
   - reading the hidden field instead of the visible one.
3. Run the specs and record which rows fail. Revert the change.
4. Leave a comment at the row: `-- Mutation (run, reverted): <change> -> <rows failed>`.

### 3b. Not pinning implementation details

**Principles** (SWE at Google, ch. 12) [V]:
- Test through public APIs.
- Test **state, not interactions**: "interaction tests check *how* a system arrived at its result, whereas usually you
  should care only *what* the result is".
- Write one test per behaviour, not one per method.
- DAMP over DRY.
- No logic in tests.
- Failure messages should give the expected value, the actual value and the parameters.
- A brittle test "fails in the face of an unrelated change to production code that does not introduce any real bugs".

**Golden/snapshot tests (Jest's rules generalise)** [V]:
- Commit goldens and review them like code. Keep them small and focused.
- They must be deterministic; no platform-specific data.
- Fix real bugs before regenerating. Never get into "the habit of regenerating snapshots when test suites fail instead of
  examining the root causes".
- CI never writes goldens.

Our default hash and per-OS pins are goldens: deliberate change detectors. They are good at catching unintended change
and say nothing about whether a change is right.

### 3c. Flaky test policy

**Principles** [V]:
- **Flaky** means passing and failing on the same code.
- At Google about 1.5 % of runs were flaky, about 16 % of tests had some flakiness, and 84 % of pass→fail transitions
  involved a flaky test.
- "As you approach 1 % flakiness, the tests begin to lose value."
- Google's mitigations were reruns, a "report only after 3 consecutive failures" mark, and automatic quarantine. They
  warn that these delay real signal and can hide races.
- Fowler: a flaky test is "useless" as a regression test, and the habit of ignoring them spreads.
  - Quarantine it, but "fix quarantined tests quickly", with a count or time limit.
  - "Never use bare sleeps" (poll with a timeout instead).
  - "Always wrap the system clock".
  - Isolate tests; a pool of size 1 that throws when empty finds resource leaks.

### 3d. Float tolerances

**Principles (Dawson)** [V]:
- A fixed epsilon is wrong almost everywhere.
- Near zero, use an **absolute** tolerance scaled to the input magnitudes (`maxInput * eps`).
- Away from zero, use a **relative** tolerance or a ULP comparison.
- Catastrophic cancellation hides in library calls: `sin(float(pi))` ≈ −8.7e-8, "the error in float(pi)".
- "There is no silver bullet."

### Apply to Project NET

- **Q1. Every new behaviour row ships with at least one mutation row targeting that behaviour.**
  - Prefer relational and boundary mutations at gates and timing windows.
  - Never mutate a Config number alone (arid: it tests the number, not the logic). Mutate the code that reads it.
  - If no plausible mutation makes the row fail, the row tests nothing. Delete it or rewrite it.
- **Q2. A re-based pin needs a cause.** When a commit changes pinned values (hash, digest, per-OS pin, golden table),
  STATUS lists each re-based row with *why* it moved (A-146's "6 rows re-based, each with a reason" is the model [NET]).
  Loosening a tolerance or deleting a row is a design change: it needs the Architect's OK in REVIEWS or ANSWERS.
- **Q3. A flaky row on main is a bug with an owner.**
  - It gets an R immediately.
  - Quarantine (skip with a dated `FLAKY(R-###)` marker) lasts at most 48 h.
  - No automatic retries for logic specs in CI.
  - The fix removes the nondeterminism (seeded RNG, injected clock, explicit ordering of table iteration). It does not
    widen the assert.
  - Wall-clock budget rows are the only rows allowed to be timing-sensitive. They are tagged and excluded from gating
    where the protocol says so.
- **Q4. Tolerances are derived, not guessed.**
  - State the tolerance and its reason in the row: measured spread × safety factor, error analysis, or a game-unit
    meaning (e.g. 1e-4 studs, as A-134's legs used [NET]).
  - Use exact `==` only within one process on one OS (determinism rows).
  - Cross-OS comparisons use a tolerance or per-OS pins.
  - Check that the mutation row still fails at that tolerance: a tolerance loose enough to hide the bug is a bug.

---

## 4. Statistical validation of gameplay changes

### Best-practice principles

- **Peeking:**
  - Repeated significance tests on accumulating data inflate false positives. Evan Miller's example went from 5 % to
    26.1 %; Johari et al. report 5–10× in simulation. [V]
  - Fixes: a fixed sample size decided in advance, or a **sequential design** with pre-planned looks, or always-valid
    p-values (mSPRT). [V]
- **Group sequential boundaries:**
  - Pocock uses a constant boundary. It stops early more easily but needs about 23 % more maximum sample.
  - **O'Brien-Fleming** is very strict early and close to 1.96 at the end (about 3 % sample inflation).
  - Lan-DeMets alpha spending allows flexible look timing, provided the timing isn't driven by the results. [V]
- **Stopping early inflates the effect estimate.** Trials stopped early for benefit reported relative risks 0.71 of
  comparable non-stopped trials (Bassler et al., JAMA 2010, as quoted in a JAMA letter) [V2]. The bias is largest when
  few events have accrued [U].
- **Equivalence, not "n.s.":**
  - "Not significant" only means the null can't be rejected; absence of evidence is not evidence of absence.
  - Declare the smallest effect of interest (a margin) **in advance**, in raw units.
  - Claim "same" only if the CI lies inside the margins (TOST: a 90 % CI for α = 5 %).
  - Always report the margin. [V]
- **Multiple metrics:** testing many metrics or segments raises false positives (Microsoft's KDD pitfalls). Holm is
  uniformly at least as powerful as Bonferroni and still controls the family-wise error. [V]
- **Twyman's law:** "any unexpected metric movement, positive or negative, usually means there is an issue." [V]
- **Ratio metrics:**
  - They can mislead when the denominator changes, so report the numerator and denominator counts too. [V]
  - The delta method is the standard SE for ratio metrics [U for the specific paper, Deng et al. 2018].
- **Sample ratio mismatch:** a count that should match between arms but doesn't usually invalidates the metric. [V]

### Our phase standard checked against those principles [NET]

| Practice | Ours | Verdict |
|---|---|---|
| Paired design, common random numbers | Same seeds × same phases in both arms; `--crn` | ✅ Strong variance reduction |
| Correct SE for ratio metrics with clustering | Delta-method ratio SE, clustered by seed (one seed's 4 phases = one cluster) | ✅ Right unit of independence |
| Small-sample correction | Student t on seeds − 1 df | ✅ Conservative |
| SE checked empirically | Coverage simulation, 0.91–0.985 accepted; 10,000-run null-rate rows for 1 and 3 metrics | ✅ Better than most A/B platforms |
| Pre-planned looks, not peeking | Looks of 10 sets (K = 6 for 60), O'Brien-Fleming boundaries computed by recursive integration and checked against Jennison & Turnbull's tables | ✅ |
| Multiple metrics | Bonferroni over the **declared** metrics M | ✅ (Holm would be slightly stronger but is awkward with group-sequential designs; keep Bonferroni) |
| Equivalence margins declared up front | `--early-stop sideOut:1.5,kill:2,dig:2` declared on the command line, RCI inside ±margin = "same" (TOST at α/2 per side) | ✅. Margins need a written justification (see N2) |
| Borderline results | Run to 60 × set; the report prints both the final-look boundary and the plain 95 % CI | ✅ |
| Effect size vs significance | The report gives the difference in points with its CI | ⚠️ Early-stopped estimates are biased away from zero (see N1) |
| Overfitting to the test set | The same seed range (60 seeds) is used for tuning and for confirming | ⚠️ Gap (see N3) |
| Denominator / "SRM" checks | Not systematic | ⚠️ Gap (see N4) |
| External validity | Sim ≠ game was seen (R-165: 0 of 101 live sets were jump sets) | ⚠️ Needs a live check (V4) |
| Undeclared metrics | first-ball side-out and pass quality are printed too | ⚠️ Label them exploratory unless declared |

### Procedure for a gameplay-number change

1. **Declare before running:**
   - the hypothesis ("jump sets raise kill % without lowering side-out by more than 1.5");
   - the decision metrics and their margins;
   - the expected direction;
   - the decision rule (flip if "at least as good and 0 invariant failures", per A-108).
2. Record the baseline at the current default hash (cached), then run the arm with `--phases 4 --against <base>
   --early-stop <declared>`.
3. **Read the result:**
   - the verdict per declared metric (differs / same within margin / no verdict);
   - the effect with its CI, never the point estimate alone;
   - the numerator and denominator counts;
   - invariant failures (any > 0 is a fail, whatever the statistics say).
4. **Surprise check (Twyman):** an effect bigger than the change plausibly explains (e.g. T-155's side-out +11.2 [NET])
   is treated as a possible bug until a mechanism is shown. T-155's was: the bots were fitted to the old ball.
5. **Confirm:** if the run stopped early with "differs" and the *size* will be used (to tune another number, or to
   tell the human "+X"), re-run to 60 or on a fresh seed range.

### Apply to Project NET

- **N1. Report early-stopped effects as "at least", not "about".** For an early "differs" stop, report the RCI and call
  the point estimate an upper-biased estimate. A number used for further tuning comes from a full 60 × set run.
- **N2. Each margin has a one-line reason** (in SeqTest's default or the task text). For example: "±1.5 side-out points ≈
  1 rally in 67, below what a player notices over a set". Margins change only through an ANSWERS entry, never after a
  look.
- **N3. Keep a confirmation seed range.** Tune on seeds 1–60. After about 3 tuning iterations on the same metric, or
  before a flip of a default, run a confirmation on a **disjoint** range (e.g. `--seed0 10001`) that nobody tunes on.
  A result that holds only on the tuning range is overfitting.
- **N4. Check the denominators every time.** For each ratio metric, print the arm's denominators (attacks, rallies, serves,
  sets). A denominator shift above about 5 % means the ratio moved for a different reason; investigate before accepting.
  Invariant failures and rejected touches are guardrail counts: 0 is the bar, not a CI.

---

## 5. Determinism and cross-platform floats

### Principles

- **The same machine can be deterministic; cross-platform needs constraints** (Fiedler):
  - "Experiments are usually reproducible only on the same machine with the same system library".
  - Transcendental functions (`sin`, `cos`) are the main hazard.
  - Pin the FPU mode, avoid value-changing optimisations (including automatic FMA), and make solvers' iteration counts
    independent of CPU speed. [V]
- **Correctly rounded maths libraries are arriving:** LLVM-libc, which MSVC is adopting, makes the output bits unique
  for a given input. Today's libms are not correctly rounded, and "the exact same C++ code running on Intel, AMD, ARM …
  can produce slightly different numbers". [V]
- **Osmos** [V]:
  - 32-bit and 64-bit builds diverged only in optimised builds.
  - `volatile` intermediates fixed most of it. Rounding trig results "failed occasionally, after hours of play".
  - The final fix removed trig from the deterministic path entirely.
- **Frontier (GDC 2024, Realms of Ruin)** [V]:
  - Chose fixed-point for cross-platform lockstep ("Take the performance hit – use fixed-point!").
  - Made nondeterministic types a compile error.
  - Initialised padding bytes ("the most common form of desync").
  - Asserted parallel system ordering at startup.
  - Diffed XML state dumps in a desync detector.
- **Roblox/Luau specifics** [V]:
  - Roblox doesn't use fast-math ("Breaking IEEE math is bad when you're supporting multiple platforms").
  - Since July 2024, flush-to-zero is consistently on for x64 clients and RCC. Denormal behaviour differed before that,
    and staff advise not relying on denormals.
  - `Vector2 / number` is implemented as a multiply by a reciprocal and can be 1 ULP off.
  - [U] Roblox `Vector3` components are float32, so values that go through a Vector3 lose precision compared with Luau
    numbers (double).
  - [U] Lune's `math.sin` etc. call the host C libm, which matches R-177's Windows-vs-Linux PoseBench digests [NET].
- **Testing determinism:**
  - Riot logs game state as hierarchical key-values (written only on change), diffs the logs, and takes the **first**
    divergence. They prefer this to checksums, which say *that* state diverged but not *where*.
  - Riot ran fault injection to make a rare bug happen every time: uninitialised values set to `FLT_MAX` reproduced it 100 % of the time.
  - Riot binary-searched object constructions (580k in about 20 runs).
  - Riot replays 2,000–3,000 real games a day on production-like hardware. [V]
- **Factorio** [V]:
  - Desync reports hold both saves and the log. The diffs aren't proof of the cause, because the reference is taken later.
  - "Heavy mode" saves and reloads every tick to catch state that doesn't survive save/load.
- **GGPO-style sync test (GGRS)** [V]: forces a rollback every frame, re-simulates the last *n* frames, and fails on a checksum mismatch.

### Procedure

1. Classify each output as **must be bit-identical** (sim decision logs, the report hash, the same-process reference)
   or **tolerance-compared** (poses, physics positions, cross-OS anything).
2. For the bit-identical class: one OS per baseline, plus a same-process old-vs-new comparison (R-177's fix [NET]).
   Run it twice in one process, run it with a different worker count, and run it `--same` against the cached baseline.
3. For anything that must match across OSes: avoid `math.sin/cos/atan2/exp/log/pow` in the hashed path. Use
   precomputed tables or polynomial approximations built from `+ - * /` and `math.sqrt`. IEEE basic operations and
   square root are correctly rounded everywhere, provided the VM doesn't contract them into FMA ([U] for Luau's codegen,
   especially `--!native`).
4. Hash quantised values only with care: rounding doesn't fix boundary cases (Osmos).
5. **Re-sim check (GGPO/Factorio style):**
   - Serialise the sim state mid-rally, restore it into a fresh sim, run both forward N ticks, and compare.
   - This catches state that isn't captured: caches, upvalues, iteration-order dependence on `pairs` over tables with
     non-sequential keys.

### Apply to Project NET

- **F1. Cross-OS pins are explicit.** A spec that pins a digest from libm-dependent maths either keeps per-OS pins
  (named by OS in the row) or a same-process reference row. A red CI caused by "Windows pin vs Linux libm" is fixed by
  that pattern, not by loosening the row (R-177 precedent).
- **F2. Baselines carry their OS.** Default-hash statements in STATUS name the OS they were computed on (e.g. `177f502c
  (win)`). CI and the VM/`--gha` runs are Linux, and the coders' local runs are Windows. A hash comparison across OSes is
  not evidence of a behaviour change until it is reproduced on one OS.
- **F3. Never compare a client prediction with the server by `==`.** Client and server run on different CPUs and libms,
  and through float32 Vector3s. Reconciliation uses a threshold in game units (studs, seconds) with a logged delta (§6).
- **F4. Add a re-sim/snapshot row** for MatchSim (heavy-mode analogue): snapshot at rally k, restore, continue, and the logs
  must match. Proposed: it catches hidden state like the Factorio unit-group speed cache.

---

## 6. Netcode debugging

### Principles

- **Client prediction and server reconciliation** (Gambetta) [V]:
  - Inputs carry sequence numbers.
  - The server acknowledges the last input it processed.
  - The client resets to the authoritative state and re-applies its unacknowledged inputs.
  - This works only if the simulation is "deterministic enough", and mismatches still happen with several players.
- **Overwatch** [V2, via Edgegap's write-up of Ford's GDC 2017 talk]:
  - Fixed command frames (16 ms).
  - Misprediction → roll back to the authoritative movement state and replay the buffered inputs.
  - "the fixed simulation rate is non-negotiable for determinism".
  - The netcode is isolated in about 3 of roughly 150 systems.
- **Rocket League** (Cone, GDC 2018) [V2]: 120 Hz fixed physics to reduce discrete-collision inconsistency, and Bullet
  chosen because they could debug and modify it. [U] The client predicts all objects and replays inputs on correction.
- **Studio Network Simulator** (beta) [V]:
  - Per-direction latency 0–1000 ms, jitter 0–1000 ms, and loss 0–0.50 %.
  - Presets: Ideal Fiber (which still adds 8 ms per direction), Wired Broadband, Home Wi-Fi, 4G/LTE, Bad Connection (3G).
  - Studio Settings → Network values override the simulator.
  - Per-client delays in Team Test (Jun 2026: e.g. a 20 ms player vs a 200 ms player).
  - Loss is capped at 0.5 % and doesn't affect voice, HTTP or asset downloads.
  - NetworkSettings properties: `Inbound/OutboundNetworkMinDelayMs`, `…JitterMs`, `…LossPercent`. These are plugin-security;
    [U] whether MCP `execute_luau` can set them.
  - Legacy **`NetworkSettings.IncomingReplicationLag`** (seconds, delays all incoming messages) is still supported.
- **Other Studio diagnostics** [V]:
  - `PrintPhysicsErrors`.
  - `RandomizeJoinInstanceOrder`: recommended on in Studio, to surface order bugs.
  - MicroProfiler server recordings.
  - Script Debugger logpoints (print without pausing).
- **Outside Studio:** Linux `tc netem delay 100ms 20ms distribution normal loss 0.3% 25%` adds correlated jitter,
  loss, reordering and duplication [V]. Useful only if we ever test real sockets.

### Procedure

**1. Lag matrix.** Every prediction/reconcile/remote change runs the same rows at:

| Condition | One-way latency | Jitter | Loss |
|---|---|---|---|
| L0 | 0 (all zero, not Ideal Fiber) | 0 | 0 |
| L1 | 50 ms | 10 ms | 0 |
| L2 | 100 ms | 25 ms | 0.5 % |
| L3 | 200 ms | 50 ms | 0.5 % |

Add **asymmetric** runs (Team Test, 20 vs 200 ms) for anything with two players' views of one ball. The sim's
`--latency` option covers bots' reaction latency offline [NET]. It is not packet-level.

**2. Mismatch log.** Every server correction or rejection of a client-predicted event logs one structured line:

```
{tick, player, inputSeq, kind, predicted, authoritative, delta, rtt, reason}
```

Count them per kind and per lag condition. Studio rows assert on counts: "0 untrusted / 0 fallbacks over 25 placements at
lag 0 / 0.1" (R-175's row is the model [NET]).

**3. Replay.**
- A live recording (inputs + seed + Config hash + commit) is replayed headless (`match_replay` / `seq_replay`).
- If the replay at the recording's commit differs from the recording, that is a determinism bug. Find the first divergence.
- At a later commit, differences are expected. Use the corpus for invariants and crash checks, not for hash equality.

**4. Frame rate.** Run the same input script at 30 / 60 / 144 fps (or with `--fps` in the sim).
- Outcomes that differ by more than the tolerance mean the code depends on frame rate.
- Typical causes: `dt` integrated in render steps, or a timer stepped per frame rather than per tick (Riot found 8 clocks
  with 6 implementations before unifying them).

**5. Perf under lag.** Put MicroProfiler labels (`debug.profilebegin`) on the reconcile path. Use PerfProbe timings at
L0 and L3, because reconcile cost grows with RTT (more inputs to replay).

### Apply to Project NET

- **N-1. The lag matrix is part of the row, not optional.** A Studio row for prediction, reconciliation, block lean,
  dive reports or anything on a remote names its lag conditions. At minimum L0 and L2. "Passed at lag 0" alone doesn't
  close a netcode R.
- **N-2. Log corrections, don't just apply them.** Any reconcile or plausibility-bound code (e.g. R-172's
  root-report bound) emits the mismatch line behind a debug flag. Its spec asserts the count on a scripted laggy scenario.
- **N-3. Checks on bots reading state they shouldn't are information-flow tests.** Bots get a view object. A parity row
  (like R-109 / DecisionParity [NET]) runs the decision once from the full state and once from the visible-only view
  and asserts the decisions are identical. Any hidden field reached by the bot code is a failing row, not a review comment.
- **N-4. Keep a replay corpus.** A small set of live recordings (Open Cloud budget permitting) plus crafted sim
  recordings is replayed on CI for crashes and invariants. Any live-only bug gets its recording added once it's minimised.

---

## 7. Reviewing AI-agent work (Architect ↔ Coder)

### Principles

- **Anthropic's Claude Code guidance** [V]:
  - Claude "stops when the work looks done"; give it "something it can run that comes back pass or fail".
  - "Ask Claude for *evidence*: the command it ran and its output, or the screenshot. 'All tests pass' on its own tells
    you very little."
  - Review in a fresh context ("It isn't swayed by the reasoning that produced the code"). A writer/reviewer split
    across sessions works.
  - Tell the reviewer to report only gaps that affect correctness and to skip style: "A reviewer that's asked to find
    problems will always find *something*."
  - [U] Earlier versions of the guide described TDD with Claude: write tests, confirm they fail, commit them, then
    implement without changing the tests.
- **Google's code-review guidance** [V]:
  - Design, functionality, complexity, tests, naming, comments, style, docs, every line, context.
  - On tests: "Will the tests actually fail when the code is broken?" and "Tests do not test themselves … a human must
    ensure that tests are valid."
- **Typical agent failure modes** [U, from experience with coding agents]:
  - success claimed without running the check;
  - tests changed or loosened to pass;
  - broad re-pins of goldens;
  - numbers copied from an older run;
  - scope creep beyond the task;
  - files edited outside the agent's ownership;
  - accepting a reviewer's wrong suggestion without pushback;
  - "fixed" with no failing-before evidence.

### Procedure (per reviewed commit)

1. **CI first:** `gh api repos/{owner}/{repo}/commits/{sha}/check-runs`. If CI is red, review stops there; write the R
   (protocol rule).
2. **Read the diff, not the summary:** `git show --stat <sha>`, then the full diff.
   - Does the scope match the task?
   - Are gameplay numbers only in `Config.luau`?
   - Were any files outside the coder's ownership touched?
3. **Read the changes to `tests/` first.** Look for:
   - deleted or skipped rows;
   - loosened tolerances;
   - re-based pins without a cause;
   - asserts that now check less;
   - new rows that can't fail (no mutation row, or a mutation that obviously wouldn't fail them).
4. **Failing-before / passing-after:** for a bug fix, the claimed regression row must fail at `<sha>^`. Spot-check it:
   `git stash; git checkout <sha>^ -- src/<file>; lune run tests/<Spec>; git checkout <sha> -- src/<file>`. You can also
   ask for the logged output of both runs.
5. **Apply one mutation yourself:** pick the most important new gate, flip one operator, run the spec, and confirm it fails.
6. **Re-run one number:**
   - For a "bit-identical / flag 0" claim, re-run `sim_sweep --same`.
   - For a new default hash, re-run the default sweep and compare it on the same OS.
   - For a phase-standard table, re-check one row's arithmetic (difference = arm − base; CI half-width ≈ t × SE) and
     check that the margins were declared in the command.
7. **Twyman check:** is any reported effect surprisingly large, or surprisingly zero? Ask for the mechanism.
8. **Studio claims need artefacts:** capture paths, console output and PerfProbe numbers. "Looked fine" is not a row.
9. **Write the review with correctness gaps only;** nits are marked as nits. Accept only when the evidence is present.

### Apply to Project NET

- **A1. No acceptance without evidence lines in STATUS:**
  - the `check_all` summary;
  - the failing-before / passing-after rows (for fixes);
  - the mutation comment(s);
  - the hash or `--same` exit code;
  - the phase-standard command with its declared margins;
  - the Studio artefact paths.
  Missing evidence means "accepted in code" at most.
- **A2. The Architect re-runs at least one claim per check-in.** Rotate between a mutation, a `--same` run, a
  failing-before run, and a re-check of the arithmetic in a sweep table. Log which one was done in the TASKS check-in line.
- **A3. Test diffs get read first and named in the review.** Any loosened tolerance, deleted row or re-based pin without a
  written cause is an R, even when CI is green.
- **A4. A fresh look for big changes.** For changes over about 300 lines, or for netcode/determinism changes, review in a fresh session
  (or a read-only reviewer subagent), working from the task spec and the diff only.

---

## One-page checklists

### Debugging checklist

- [ ] **Check the plug.** Rojo synced? Studio running the commit you think? Config value as you think? Right OS
      baseline? Spec actually in the run?
- [ ] **Repro command written down** (seed / phase / fps / team / flags / lag, or a Studio script path). Repro rate noted.
- [ ] **Minimised:**
  - [ ] fewest rallies;
  - [ ] smallest team;
  - [ ] unrelated flags off;
  - [ ] one fps;
  - [ ] one phase;
  - [ ] the failing state snapshotted if possible.
- [ ] **First divergence found** (`sim_sweep --same`, a state diff, or the first bad tick). Ignore later symptoms.
- [ ] **Logbook started** in STATUS once past 10 minutes: hypothesis → prediction → experiment → result.
- [ ] **One change per experiment**, compared with the known-good run on the same seed.
- [ ] **Bisect** if there is a known-good commit:
  - [ ] a decisive predicate;
  - [ ] the same OS as the baseline;
  - [ ] 125 for untestable commits;
  - [ ] save `git bisect log`.
- [ ] **Look before theorising:** logs, MicroProfiler labels, Luau Heap snapshots, logpoints. Watch for probes that change timing.
- [ ] **Root cause named.** The fix addresses the cause, not the symptom (no clamp over a wrong value).
- [ ] **Fix confirmed causal:** revert → fails, re-apply → passes.
- [ ] **Regression row:**
  - [ ] fails on the parent commit;
  - [ ] passes on the fix;
  - [ ] tests the behaviour;
  - [ ] has a justified tolerance.
- [ ] **Mutation row** run, failing rows recorded, change reverted.
- [ ] **Netcode bug?** Re-tested at L0 and L2 (plus L3 if timing-related), and mismatch counts recorded.
- [ ] **Write-up:** symptom, repro, root cause, fix, rows, hash moved? Which layer should have caught it, and what was added.

### Validation-before-push checklist

- [ ] The task's acceptance criteria are re-read. The diff covers exactly them (no scope creep, numbers only in Config).
- [ ] New or changed behaviour has rows written **first** and seen failing (or the bug's repro seen failing).
- [ ] `lune run tools/check_all` is green: stylua, selene, luau-lsp, rojo build, affected specs, smoke. Copy the summary line.
- [ ] Each new behaviour row has a mutation row: applied, rows failed, reverted, comment left.
- [ ] No test was weakened. Any re-based pin is listed with its cause. Tolerances are derived and stated.
- [ ] No wall clock, sleeps, unseeded RNG or order-dependent `pairs` in new specs.
- [ ] **Behaviour must not change** (refactor, flag 0): `sim_sweep --same <default run>` exits 0.
- [ ] **Behaviour changes:**
  - [ ] new default hash stated, with its OS;
  - [ ] phase standard vs the old default, with metrics and margins declared before running;
  - [ ] effects reported with CIs;
  - [ ] denominators checked;
  - [ ] 0 invariant failures;
  - [ ] surprises explained.
- [ ] Before a default flip: a confirmation run on the disjoint seed range.
- [ ] Engine, replication, animation or input touched: Studio rows run (lane A) at L0 and L2, or listed as `owed (lane A)`.
- [ ] Cross-OS pins: any libm-dependent digest has per-OS pins or a same-process reference.
- [ ] STATUS entry has all the evidence lines (A1). `git pull --rebase`, re-run `check_all` if the rebase touched src or tests, then push.
- [ ] After the push: watch CI for this sha. If red, fixing it comes before anything else.

### Architect review checklist

- [ ] CI check-runs for the sha are green (`gh api …/commits/{sha}/check-runs`). If red: R, stop.
- [ ] The diff was read in full. Scope matches the task. Ownership is respected. Gameplay numbers are only in Config.
- [ ] **Test changes were read first:**
  - [ ] no deleted or skipped rows;
  - [ ] no loosened tolerances;
  - [ ] no unexplained re-pins;
  - [ ] new rows can fail.
- [ ] Bug fix: the failing-before / passing-after evidence is present, and one has been spot-checked at `<sha>^`.
- [ ] One mutation applied personally to the most important new gate, and it failed as claimed.
- [ ] One number re-run or re-derived: `--same`, the default hash (same OS), a sweep row's difference and CI, or a Studio count.
- [ ] Phase-standard claims:
  - [ ] margins declared in the command;
  - [ ] early stops reported as RCIs;
  - [ ] denominators stable;
  - [ ] invariant failures 0;
  - [ ] undeclared metrics treated as exploratory.
- [ ] Twyman check: surprising effects have a mechanism, or an R to find one.
- [ ] Determinism claims ("bit-identical", "hash unchanged") name the OS and the command that proves them.
- [ ] Netcode claims name the lag conditions and the mismatch counts.
- [ ] Studio claims have artefacts (captures, console, PerfProbe), not adjectives.
- [ ] The review lists correctness gaps only; nits are marked as nits. Accept only on evidence. Otherwise "accepted in code"
      with the owed rows named.

---

## Sources

Verification legend as above. "Fetched" = read on Dec 3 2026.

**Debugging method**
- D. J. Agans, *Debugging: The 9 Indispensable Rules* (AMACOM 2002). Rules and sub-points read via David A. Wheeler's
  review: https://dwheeler.com/essays/debugging-agans.html [V2]
- A. Zeller, *Why Programs Fail*, ch. "Scientific Debugging" (course reading PDF):
  https://courses.cs.duke.edu/compsci308/spring26/readings/Zeller_Scientific_Debugging.pdf [V]
- Delta Debugging project page (Saarland): https://www.st.cs.uni-saarland.de/dd/ [V]
- git-bisect manual: https://git-scm.com/docs/git-bisect [V]

**Testing practice**
- *Software Engineering at Google*, ch. 11 "Testing Overview": https://abseil.io/resources/swe-book/html/ch11.html [V]
- *Software Engineering at Google*, ch. 12 "Unit Testing": https://abseil.io/resources/swe-book/html/ch12.html [V]
- Google Testing Blog, "Test Sizes" (2010): https://testing.googleblog.com/2010/12/test-sizes.html [V]
- Google Testing Blog, "Flaky Tests at Google and How We Mitigate Them" (2016):
  https://testing.googleblog.com/2016/05/flaky-tests-at-google-and-how-we.html [V]
- Google Testing Blog, "Where do our flaky tests come from?" (2017):
  https://testing.googleblog.com/2017/04/where-do-our-flaky-tests-come-from.html [V]
- M. Fowler, "Eradicating Non-Determinism in Tests": https://www.martinfowler.com/articles/nonDeterminism.html [V]
- Jest, "Snapshot Testing" (best practices): https://jestjs.io/docs/snapshot-testing [V]
- Google Engineering Practices, "What to look for in a code review":
  https://google.github.io/eng-practices/review/reviewer/looking-for.html [V]

**Property-based and mutation testing**
- D. MacIver, "In praise of property-based testing", *Increment* 10 (2019):
  https://increment.com/testing/in-praise-of-property-based-testing/ [V]
- Hypothesis docs, "Replaying failed tests": https://hypothesis.readthedocs.io/en/latest/tutorial/replaying-failures.html [V]
- K. Claessen & J. Hughes, "QuickCheck: A Lightweight Tool for Random Testing of Haskell Programs" (ICFP 2000):
  https://www.cis.upenn.edu/~bcpierce/courses/552-2008/resources/icfp-quickcheck.pdf [U: only the table of contents was
  readable; cited for the origin of the idea]
- Petrović & Ivanković, "State of Mutation Testing at Google" (ICSE-SEIP 2018), abstract:
  https://research.google/pubs/state-of-mutation-testing-at-google/ [V]
- Petrović, Ivanković, Fraser, Just, "Practical Mutation Testing at Scale" (IEEE TSE 2021):
  https://homes.cs.washington.edu/~rjust/publ/practical_mutation_testing_tse_2021.pdf [V]
- Just et al., "Are Mutants a Valid Substitute for Real Faults in Software Testing?" (FSE 2014):
  https://cs.ubc.ca/~rtholmes/papers/fse_2014_just.pdf and the abstract at
  https://homes.cs.washington.edu/~mernst/pubs/mutation-effectiveness-fse2014-abstract.html [V]

**Statistics**
- E. Miller, "How Not To Run an A/B Test": https://www.evanmiller.org/how-not-to-run-an-ab-test.html [V]
- A. Colyer on Johari et al., "Peeking at A/B Tests" (KDD 2017):
  https://blog.acolyer.org/2017/09/28/peeking-at-ab-tests-continuous-monitoring-without-pain/ [V2]
- Group sequential design and alpha spending (Pocock, O'Brien-Fleming, Lan-DeMets):
  https://www.casrai.org/guides/group-sequential-design-alpha-spending-stopping-boundaries [V]
- C. Jennison & B. Turnbull, *Group Sequential Methods with Applications to Clinical Trials* (2000). Cited in `tests/SeqTest.luau`;
  not fetched [U]
- Bassler et al., "Stopping randomized trials early for benefit and estimation of treatment effects", JAMA 2010
  (ratio 0.71 as quoted in the letter at https://jamanetwork.com/journals/jama/fullarticle/186204) [V2]
- D. Lakens, *Improving Your Statistical Inferences*, ch. 9 "Equivalence Testing and Interval Hypotheses":
  https://lakens.github.io/statistical_inferences/09-equivalencetest.html [V]
- Dmitriev et al., "A Dirty Dozen: Twelve Common Metric Interpretation Pitfalls in Online Controlled Experiments" (KDD 2017):
  https://www.microsoft.com/en-us/research/uploads/prod/2020/08/2017-08-KDDMetricInterpretationPitfalls.pdf [V]
- Holm–Bonferroni method: https://en.wikipedia.org/wiki/Holm%E2%80%93Bonferroni_method [V]
- R. Kohavi, D. Tang, Y. Xu, *Trustworthy Online Controlled Experiments* (2020). Background only, not fetched [U]

**Determinism and floats**
- G. Fiedler, "Floating Point Determinism": https://gafferongames.com/post/floating_point_determinism [V]
- B. Dawson, "Comparing Floating Point Numbers, 2012 Edition":
  https://gamedeveloper.com/programming/in-depth-comparing-floating-point-numbers-2012-edition [V]
- Hemisphere Games, "Osmos, Updates, and Floating-Point Determinism":
  https://www.hemispheregames.com/new_blog/2017/05/08/osmos-updates-and-floating-point-determinism/ [V]
- B. Pollard (Frontier), "Cross-Platform Determinism" slides, GDC 2024:
  https://media.gdcvault.com/gdc2024/Slides/GDC+slide+presentations/Pollard_Bradley_CrossPlatformDeterminism+2024-03-26+09.34.19.pdf [V]
- Microsoft C++ Team Blog, "Bringing correctly rounded math to production with LLVM libc" (Sep 2026):
  https://devblogs.microsoft.com/cppblog/bringing-correctly-rounded-math-to-production-with-llvm-libc/ [V]
- Riot Games, "Determinism in League of Legends: Unified Clock": https://technology.riotgames.com/node/73 [V]
- Riot Games, "Determinism in League of Legends: Fixing Divergences": https://technology.riotgames.com/node/84 [V]
- Factorio Wiki, "Desynchronization" (desync reports, heavy mode): https://wiki.factorio.com/Desynchronization [V]
- Factorio Friday Facts #340 "Deep desyncs": https://factorio.com/blog/post/fff-340 [V]
- Factorio Friday Facts #188: https://factorio.com/blog/post/fff-188 [V]
- GGRS `SyncTestSession` docs: https://docs.rs/ggrs/0.10.1/ggrs/struct.SyncTestSession.html [V]
- DevForum, "Inconsistent math: flush to zero is random throughout execution" (staff: FTZ consistently on x64 since Jul 2024):
  https://devforum.roblox.com/t/inconsistent-math-flush-to-zero-is-random-throughout-execution/2803730 [V]
- DevForum, "Vector2 / number is sometimes off by 1 bit" (staff: no fast-math):
  https://devforum.roblox.com/t/vector2-number-is-sometimes-off-by-1-bit/2869595 [V]

**Netcode and game tools**
- G. Gambetta, "Client-Side Prediction and Server Reconciliation":
  https://gabrielgambetta.com/client-side-prediction-server-reconciliation.html [V]. Live demo:
  https://www.gabrielgambetta.com/client-side-prediction-live-demo.html [V]
- Edgegap, "Game Backend Deep Dive: Overwatch" (secondary summary of T. Ford, GDC 2017):
  https://edgegap.com/blog/game-backend-deep-dive-overwatch-2016-netcode-architecture-rollback [V2]. The talk itself:
  https://gdcvault.com/play/1024001 [U, not watched]
- J. Cone, "It IS Rocket Science! The Physics of Rocket League Detailed", GDC 2018: https://www.gdcvault.com/play/1024972/
  [U, not watched]. Summary: https://glasp.co/youtube/ueEmiDM94IE [V2]
- Linux `tc-netem(8)`: https://man7.org/linux/man-pages/man8/tc-netem.8.html [V]
- Roblox Creator Docs, "Network Simulator": https://create.roblox.com/docs/studio/network-simulator [V]
- DevForum announcement, "Expanding Network Simulation in Studio" (Jun 2 2026):
  https://devforum.roblox.com/t/expanding-network-simulation-in-studio/4665487 [V]
- Roblox API, `NetworkSettings` (IncomingReplicationLag, Inbound/Outbound*, PrintPhysicsErrors, RandomizeJoinInstanceOrder):
  https://create.roblox.com/docs/reference/engine/classes/NetworkSettings.md [V]
- Roblox Creator Docs, "Debugging" (breakpoints, logpoints, Trigger At, Watch, Call Stack):
  https://create.roblox.com/docs/studio/debugging [V]
- Roblox Creator Docs, "MicroProfiler": https://create.roblox.com/docs/studio/microprofiler [V]
- Roblox Creator Docs, "Memory usage" (Luau Heap, memory categories):
  https://create.roblox.com/docs/en-us/studio/optimization/memory-usage [V]

**Coding agents**
- Claude Code docs, "Best practices" (give Claude a check to run; ask for evidence; fresh-context review):
  https://code.claude.com/docs/en/best-practices [V]
- Anthropic Engineering, "Claude Code best practices" (writer/reviewer sessions; tests by one Claude, code by another):
  https://www.anthropic.com/engineering/claude-code-best-practices [V]

**Project NET facts used** [NET]: `coord/PROTOCOL.md` (speed-ups, early-stop rule), `tests/SeqTest.luau`, `tests/PhaseSweep.luau`,
`tools/sim_sweep.luau` (usage header: `--same`, `--crn`, `--early-stop`, cache), `tools/match_one.luau`,
`coord/architect/TASKS.md` check-in lines (default-hash history, T-155, A-146, R-165, R-175), and
`coord/architect/archive/REVIEWS-closed.md` (R-177 libm per-OS pins).
