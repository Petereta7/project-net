# Coder questions & proposals

> Owner: **Coder**. Format: `### Q-### — short title` + context + your proposed answer. Architect replies in `coord/architect/ANSWERS.md`.
> Answered questions (an A-### cites them) live in `coord/coder/archive/QUESTIONS-answered.md` (T-123; grep by ID).



### Q-071 — T-123 part 3 (0a): CRN is not the ~40 % gain on the 4-phase standard; keep `--crn` default 0?
- **Measured** (T-123 part 3 slice 0a STATUS-C, 60 seeds × 4 phases, board 0 vs board 1): CRN on raises the per-seed r of side-out from
  −0.06 to +0.31, but the SD of the per-seed difference only moves 4.8 → 4.6 pts (CI half-width 1.25 → 1.2). Seeds for the same CI
  ∝ SD²: about 8 % fewer, not ~40 %. Kill / dig: SD 3.0 → 2.9 / 2.9 → 3.1. The audit's 11.0 → 8.3 was 20 seeds of one phase; the
  4-phase mean already averages away much of the shared-rng noise.
- **Proposed:** keep `SimSweep.DEFAULT_CRN = false` (old hashes, every cached baseline stays usable, no flag day for B's open sweeps); the
  switch stays (`--crn 1`, `--against` refuses a CRN mix). Revisit if 0b/0c/the stopping rule want it. If you'd rather have it on for
  the small gain, it is a one-line flip (new default hashes are in the STATUS entry).
- **Also found (not lane C, for A / B):** CRN on, board 0, phase 0, seed 8522 hit a MatchSim invariant at rally 40: `blue (receive) pick
  (16.50, 0.00, 16.00) touched no defender box (nearest box miss <= 0.02 studs)` (`.cache/t123p3/b0-on/p0/w5/match-8522-60.jsonl` on
  C's clone; reproduce with `lune run tools/match_record <dir> 1 8522 set 60 1 6 0 crn=1`). A map-vs-reality tolerance edge from the
  T-092 slice 2 / R-152 map; CRN only changes the draws that reach it. CRN-off sweeps: 0 failures.
