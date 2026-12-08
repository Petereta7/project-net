# Snapshot: before the SPIKED client-dump data pass (12:1x AM PST Dec 8, 2026)

The human asked (12:1x AM): "create a snapshot of what we had before our changes so we can go back".

- **Branch `snapshot/pre-spiked-dump`** on GitHub = commit **72ab4c2** (main at the time; a git tag was refused by the proxy, so it is a branch: never push to it).
- Game code at that point = **4293f31** (T-212 part A) + **1a29887** (R-231 tests); the urgent hitbox / timing batch (T-244 / T-246 / T-247 B / T-249) had **not** landed yet.
- Default sim hash **1cb2ec23**. `src/shared/Config.luau` at 72ab4c2 is the full "before" set of numbers.
- What the pass changes: `coord/architect/TASKS.md` T-253 (its 12:2x AM amendment), T-255 and T-252's 12:2x AM amendment; the evidence is `docs/research/SPIKED_CLIENT_DUMP.md` §7.

## How to go back
- **One value:** every changed Config line carries a comment `T-253 / T-255 … was <old>`; restore the old number (or read it at 72ab4c2: `git show 72ab4c2:src/shared/Config.luau`).
- **Everything:** ask the Architect for a revert task (the coders revert the T-253 / T-255 commits with `git revert`, never a force-push or history rewrite), or compare any file: `git diff 72ab4c2 main -- src/shared/Config.luau`.
- The human's later decisions (the T-244 box, 0.33 s jump charge, 0.85 s hitboxes, T-252 world scale) are separate tasks and are not part of this pass; keep them when going back unless he says otherwise.
