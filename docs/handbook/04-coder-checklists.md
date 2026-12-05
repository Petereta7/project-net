# 04 · Coder checklists (every iteration)

## Before you start

- [ ] `coord/STOP` absent. `git pull --rebase` done. RUN_REQUESTS handled.
- [ ] Skimmed [12 · Lessons](12-lessons.md) (short): don't repeat a listed mistake.
- [ ] Leftover uncommitted work? Finish that first.
- [ ] Main is green on CI. If your commit made it red, fixing it **is** this iteration ([03](03-order-of-operations.md) O3).
- [ ] The item is in your lane, its dependencies are done in code, and no live claim on that exact ID exists in any CLAIMS file.
- [ ] It can end green in this iteration. If not, write a split proposal as a Q and pick again.
- [ ] Claim pushed **successfully** before any `src/` edit.
- [ ] Baseline line written: base sha, default hash, predicted direction.
- [ ] You know the files you may touch and the ones that belong to another lane.
- [ ] Studio needed?
  - Lane B / C: mark it `owed (lane A)` with an offline proxy.
  - Lane A: verify the Rojo sync first ([08](08-studio-sessions.md)).

## Before you push

- [ ] Re-read the task's acceptance criteria. The diff covers exactly them: no scope creep, numbers only in Config.
- [ ] Changed behaviour has rows that were written first and seen failing (or the bug's repro was seen failing).
- [ ] Each new behaviour row has a **mutation row**: break the code, see the row fail, revert, leave a comment.
- [ ] No test weakened. Any re-pinned value is listed with its cause. Tolerances are derived and stated.
- [ ] No wall clock, sleeps, unseeded RNG or unsorted `pairs` in new specs, shared code or sim code.
- [ ] Refactor or flag-0 slice: `sim_sweep --same <default run>` exits 0. Say "hash IDENTICAL" in STATUS.
- [ ] Behaviour change:
  - new default hash stated, with the OS;
  - phase standard vs the old default, with margins declared before running;
  - effects reported with CIs;
  - denominators checked;
  - 0 invariant failures.
- [ ] Before flipping a default: a **confirmation run on a disjoint seed range** (e.g. `--seed0 10001`).
- [ ] Touched the engine, replication, animation or input: Studio rows run (lane A) or listed as owed.
- [ ] `lune run tools/check_all` is green. Quote its summary line in STATUS.
- [ ] STATUS entry **in the same commit**: Baseline · Changed · Hash · Checks · Measured · Owed · Next. The heading ends with `(Coder X)`.
- [ ] `git pull --rebase`.
  - If code came in, re-run `check_all`.
  - If the default hash moved, re-measure (O2).
  - Then push. Never force-push.
- [ ] Watch CI for your sha. If it goes red, that's your next iteration.

## Standby list (Rule M4: never return IDLE while these exist)

When your lane has nothing claimable, take one of these. Each must be small, offline and conflict-free:

- delete a decided flag's dead branch ([07](07-feature-flags.md));
- add a missing mutation row;
- fix a stale comment;
- move closed items to the archive (Architect files excepted);
- fix a lint warning;
- add a determinism-lint hit ([11](11-architecture-rules.md)).

The Architect keeps the list in TASKS.md under "STANDBY".
