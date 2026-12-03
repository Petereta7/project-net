# 05 · Validation ladder and the sim

| # | Layer | Tool | Catches | Misses |
|---|---|---|---|---|
| 1 | Static | stylua, selene, `luau-lsp analyze` (`--!strict`), `rojo build` | types, nil paths, bad requires | logic, numbers |
| 2 | Unit | Lune specs on pure modules | maths, edge cases, gates, regressions | integration, engine |
| 3 | Integration | specs over MatchSim / services with fakes | wiring, ordering, payload shapes | engine physics, replication |
| 4 | Full suite | CI on push (`check_all --full`) | what the affected-set heuristic missed; OS differences | same as 2–3 |
| 5 | Sim identity | default hash, `sim_sweep --same` | **any** unintended behaviour change | whether a change is good |
| 6 | Sim statistics | phase standard (60 seeds × set × 4 phases, `--against`, `--early-stop`) | balance shifts, invariant failures | sim ≠ game gaps, feel |
| 7 | Studio | MCP: `execute_luau`, capture, PerfProbe, Network Simulator | engine, replication, animation pops, frame-rate dependence | rare events |
| 8 | Live telemetry | DataStore recordings → `live_fetch` / `live_report` | real players, devices, latency | root cause |

## Phase-standard procedure (gameplay-number changes)

1. **Declare first:** hypothesis, decision metrics with margins, expected direction, decision rule.
2. Baseline at the **current** default (cached). Run the arm: `--phases 4 --against <base> --early-stop <declared>`.
3. **Read:**
   - the verdict per declared metric;
   - the effect **with its CI**, never the point estimate alone;
   - the numerator and denominator counts;
   - invariant failures (any > 0 fails).
4. **Surprise check:** an effect bigger than the change plausibly explains is a possible bug until a mechanism is shown.
   T-155's side-out +11 had one: the bots were fitted to the old ball.
5. **Confirm:** before a default flip, or when the effect's *size* will be reused, run to 60 or on a fresh seed range.

## Rules adopted (N1–N4)

- **N1. Early-stopped effects are "at least", not "about".** A number reused for tuning comes from a full run.
- **N2. Every margin has a one-line reason.** Margins change only through an ANSWERS entry, never after a look.
- **N3. Confirmation seed range.** Tune on seeds 8500–8559. Confirm a flip on a disjoint range (e.g. `--seed0 10001`) nobody tunes on.
- **N4. Denominators every time.** If attacks, rallies or sets shift by more than ~5 %, the ratio moved for another reason: investigate.

## Determinism

- **Name the OS with every hash.** libm differs between Windows and Linux (R-177): use per-OS pins or a same-process reference.
- Never compare client and server floats with `==`. Use stated tolerances.
- No `os.clock`, `tick`, `math.random`, `DateTime` or unsorted `pairs` in shared or sim code ([11](11-architecture-rules.md) A3).
