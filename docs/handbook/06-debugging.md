# 06 · Debugging procedure

Use this when the cause isn't obvious after about **10 minutes** of reading. Full detail: `docs/research/library/DEBUGGING_AND_VALIDATION.md` §1.

## Seven steps

1. **Reproduce.**
   - Make a command that fails every time: a spec row, `tools/match_one <seed> …`, a replayed live recording, or an `execute_luau`
     scene with the input lock on.
   - Intermittent? Vary seed, phase, fps (30 / 60 / 144), lag, TimeScale and team size, and record the rate ("7/20 seeds").
2. **Minimise.**
   - Fewest rallies, smallest team.
   - Unrelated `Bot.*` flags off, one at a time.
   - One fps, one phase. Snapshot the state just before the failure.
3. **Look, then hypothesise.**
   - Instrument first: log lines, a state diff at the **first** divergence, a MicroProfiler label.
   - Write the hypothesis **and its prediction** in a logbook in STATUS.
4. **One change per experiment.** Compare against the known-good run on the same seed. In the sim, `--same <baseline>` finds the
   first differing line.
5. **Fix the root cause.**
   - A clamp over a wrong value is not a fix.
   - **Check the plug first:** Rojo synced? Studio on the commit you think? Config value what you think? Same-OS baseline?
     Spec actually in the run?
   - Prove the fix is causal: revert it and see the failure, re-apply it and see the pass.
6. **Regression row plus mutation row.** The row fails on the parent commit and passes on the fix. Record both runs.
7. **Write-up in STATUS or the R entry:**
   - symptom;
   - repro command;
   - root cause;
   - why no test caught it;
   - the fix;
   - the rows added;
   - hash moved? (old → new).

## Bisect (when there is a known-good commit)

```sh
# Git Bash, on the same OS the baseline was recorded on
git checkout <good> && lune run tools/sim_sweep --phases 4 --matches 8 --seed0 1 --out .cache/bisect/base
git checkout main
git bisect start --term-old same --term-new changed <bad> <good>
git bisect run sh -c '
  rojo build -o .cache/bisect/build.rbxl >/dev/null 2>&1 || exit 125
  lune run tools/sim_sweep --phases 4 --matches 8 --seed0 1 --same .cache/bisect/base
  s=$?; [ "$s" -le 1 ] && exit "$s"; exit 125
'
git bisect log > .cache/bisect/log.txt; git bisect reset
```

- **The hash moves on purpose often.** When you know the bug's signature, bisect on it (an invariant, a row, a threshold), not on
  "any change".
- Skip coord / docs-only commits: `git bisect skip $(git rev-list <good>..<bad> -- coord docs)`.

## Netcode bugs

- Test at lag levels L0 / L2, plus L3 if it's timing-related, in the Studio Network Simulator.
- Log one line per server correction: rewind time, claimed vs server position, reason.
- Check for frame-rate dependence by sweeping 30 / 60 / 144 fps.
