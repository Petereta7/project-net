# 03 · Order of operations

## Within one feature

1. **Pure logic first.**
   - Shared helpers plus Lune rows, and at least one mutation row.
   - Push decisions into pure, testable functions.
2. **Wire it at flag 0.** The sim hash must stay **IDENTICAL** (proves nothing else moved).
3. **Measure.** Run the phase standard against the **current** default, with metrics and margins declared *before* running ([05](05-validation-ladder.md)).
4. **Studio rows** (lane A), batched into one Play session ([08](08-studio-sessions.md)). Nothing offline waits on Studio.
5. **The human's feel call** when the change is about feel. Send captures or numbers.
6. **Decide.** Flip, or KILL the flag, then **delete** the loser branch ([07](07-feature-flags.md)).

## Principles

- **Baseline first (Rule O1).** Record `Baseline: base <sha>, default <hash>, predicted <metric ↑/↓>` before the first edit.
- **One variable at a time.** Never flip two flags in one commit. Never mix a refactor with a behaviour change.
- **Make it run → make it right → make it fast.** Perf work comes with a before/after number (PerfProbe, pose_bench, LibMP).
- **Integrate often.** Pull and rebase right before every push.
  - **Rule O2, stale-hash gate:** if the rebase moved the default hash, re-run the hash and any declared comparison on the new
    default before pushing, and state both hashes.
  - Lesson from R-185: A-151's rows were built on be2d6d5b, T-155 landed first, and main went red.
- **Dependencies before dependents.** Don't build on a flag that is still undecided unless the task says so.
- **When blocked, park and switch. Never wait.**
  - Studio down → do offline work.
  - Question pending → do other work.
  - Usage limits → small units that end green, so a cut-off loses little.

## Red main (Rule O3, adopted)

- A red CI on main is the **pusher's blocker**: fix it before anything else.
- If the author hasn't pushed a fix within **one iteration**, the Architect may order a `git revert` of the offending commit in a
  blocker R. That's a new commit, never a history rewrite. Coders don't revert another lane's commit on their own.
- Quickest fix when a rebase broke your rows: pin them on the old baseline (the `tests/OldBall` pattern) with a reason per row,
  go green, then re-state them properly (R-185 precedent).
