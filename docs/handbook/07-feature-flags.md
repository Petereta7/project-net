# 07 · Feature flags lifecycle

Our `Config` 0 / 1 switches (e.g. `Bot.Ape`, `Bot.QuickCommit`, `Bot.ChargedPeak`, `Bot.TakeoffJumpRead`, `Bot.IntentBoard`) are
**experiment toggles**. Each one is inventory with a carrying cost.

| State | Meaning | Exit |
|---|---|---|
| BUILT | code in, flag 0, hash IDENTICAL at 0 | its measurement task runs |
| MEASURED | declared comparison done vs the **current** default | the Architect decides within one review |
| FLIPPED / KILLED | default changed (new hash stated), or decided "stays 0" | a **delete task is queued the same day** |
| DELETED | the losing branch, its pins and its Config / TuneList entries removed; hash IDENTICAL | none |

## Rules (A2, adopted)

- Convention: **legacy = 0, new = 1.** Building the flag at 0 must keep the hash IDENTICAL.
- Every switch's Config comment has a tag: `-- FLAG <lane> made:T-### decide:T-###.D rule:<A-### or task line>`.
- **Write the decision rule before measuring:** metrics, margins and confirmation range ([05](05-validation-ladder.md)).
- **At most 4 undecided experiment flags at once.** Building a fifth means deciding one first.
- **Budget the flip as a task.** A flip moves the default hash and re-pins every spec that asserts exact sim values (A-146: 7 specs).
  Prefer specs that assert **properties** (legal, in band, cause recorded) over exact hash-tied numbers.
- **Expiry is a warning, not a failing test.** `check_all` lists stale flags. A date-based failing test would turn main red when the
  calendar changes.
- **KILLED isn't done:** delete the branch (standby work, [04](04-coder-checklists.md)).

## Current ledger (Dec 3 2026)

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
