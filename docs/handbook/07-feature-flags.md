# 07 · Feature flags lifecycle

Our `Config` 0 / 1 switches (e.g. `Bot.Ape`, `Bot.QuickCommit`, `Bot.ChargedPeak`, `Bot.TakeoffJumpRead`, `Bot.IntentBoard`) are
**experiment toggles**. Each one is inventory with a carrying cost.

| State | Meaning | Exit |
|---|---|---|
| BUILT | code in, flag 0, hash IDENTICAL at 0 | its measurement task runs |
| MEASURED | declared comparison done vs the **current** default | the Architect decides within one review |
| FLIPPED / KILLED | default changed (new hash stated), or decided "stays 0" | a **delete task is queued the same day** |
| KILLED (kept) | decided "stays 0", code kept on purpose; the answer names the revisit condition (A-159, A-166) | the revisit; delete only if it says no |
| RELEASE | a 0 / 1 switch that is a shipped option (e.g. `Anim.Run.Stepped`), not an experiment | none (not counted as undecided) |
| DELETED | the losing branch, its pins and its Config / TuneList entries removed; hash IDENTICAL | none |

## Rules (A2, adopted)

- Convention: **legacy = 0, new = 1.** Building the flag at 0 must keep the hash IDENTICAL.
- Every switch has a tag on the Config line above it (A-166, T-160 item 2):
  `-- FLAG <lane> made:<id> decide:<id> rule:<id|none> state:<BUILT|MEASURED|FLIPPED|KILLED|RELEASE>`.
  A new switch gets its tag in the same commit. `lune run tools/flags` lists the ledger and any untagged switch; `check_all` prints one
  `flags:` line and WARNs on an untagged / malformed tag or a state that contradicts the default (BUILT / MEASURED at 1, FLIPPED at 0).
- **Write the decision rule before measuring:** metrics, margins and confirmation range ([05](05-validation-ladder.md)).
- **At most 4 undecided experiment flags at once.** Building a fifth means deciding one first.
- **Budget the flip as a task.** A flip moves the default hash and re-pins every spec that asserts exact sim values (A-146: 7 specs).
  Prefer specs that assert **properties** (legal, in band, cause recorded) over exact hash-tied numbers.
- **Expiry is a warning, not a failing test.** `check_all` lists stale flags. A date-based failing test would turn main red when the
  calendar changes.
- **KILLED isn't done:** delete the branch (standby work, [04](04-coder-checklists.md)). Exception: **KILLED (kept)** waits for its revisit.

## Current ledger (Dec 4 2026, from C's tags at 72ab1fc + A-166)

`lune run tools/flags` is the source of truth; this table is a summary. 32 tagged switches: BUILT 2, MEASURED 2, FLIPPED 15, KILLED 11,
RELEASE 2 (after the A-166 retag). Undecided = BUILT + MEASURED = **4 = the cap**.

| Flag | State |
|---|---|
| `Anim.ArmReach` | BUILT, waits for A's Studio captures (T-161.D) |
| `Bot.TakeoffJumpRead` | BUILT, 0, waits for A-151b / `DirectionRead` and the A-164 step 4 phase standard (A-161, A-165) |
| `Bot.QuickCommit` | MEASURED → stays 0 until a visible quick cue exists (A-156 / A-160) |
| `Bot.Ape` | MEASURED → stays 0 (attack-value calibration is T-158) |
| `Bot.SetByTempo` | **KILLED (kept)** (A-166): failed A-130's rule twice; revisit after the A-164 step 4 phase standard. Player calls work at 0 |
| `Bot.IntentBoard` (+ `BoardCover`, `BoardPreDiveOwner`, `IntentKeep`) | KILLED (kept) (A-159) |
| `QuickCharging`, `ReadMatch`, `SealLine` | KILLED (A-160, Q-031, Q-035) |
| `ServeIntent`, `ReadShadowKeep`, `RunFullSpike` | KILLED, deciding unit not on file → T-160 item 5 audit |
| `Bot.ThreatRead`, `Bot.ChargedPeak` (gate kept per A-160), `JumpSet`, `RunAttack`, … (15) | FLIPPED → delete the 0 branch as standby work |
| `Bot.HumanLimits`, `Anim.Run.Stepped` | RELEASE |

## Ledger before (Dec 3 2026)

| Flag | State |
|---|---|
| `Bot.ThreatRead` | FLIPPED (A-146) |
| `Bot.ChargedPeak` | FLIPPED (A-155); gate kept per A-160 |
| `Bot.QuickCommit` | MEASURED → stays 0 until a visible quick cue exists (A-156 / A-160) |
| `Bot.QuickCharging` | stays 0 (A-160) |
| `Bot.Ape` / `Bot.ApeMaxBlockers` | MEASURED → stays 0 (attack-value calibration is T-158) |
| `Bot.TakeoffJumpRead` | BUILT, 0, waits for A-151b (A-161) |
| `Bot.IntentBoard` (+ `BoardCover`, `BoardPreDiveOwner`) | KILLED, code kept (A-159 gate not met, e0d550e) |
| `Bot.SetByTempo` | flip condition set by A-126; undecided since Dec 1 → **decide** |
| `ServeIntent`, `IntentKeep`, `ReadShadowKeep`, `ReadMatch`, `SealLine`, `RunFullSpike` | KILLED-not-deleted candidates → audit task (T-160 item 5) |
