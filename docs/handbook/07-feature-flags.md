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

## Current ledger (Dec 3 2026 5:20 PM PST, tags at e8dfcb0 + A-169)

`lune run tools/flags` is the source of truth; this table is a summary. 35 tagged switches. After the A-169 retag: BUILT 5, MEASURED 0,
FLIPPED 15, KILLED 13, RELEASE 2. Undecided = **5, one over the cap**, allowed only until A-164 step 4 is accepted (it decides three); no new
experiment flag until then (A-169).

| Flag | State |
|---|---|
| `Anim.ArmReach` | **FLIPPED** (6a0156a, the human's pick `arm-reach`: on, lean 10) |
| `Anim.RunCycle` | **to be KILLED (T-215, human 11:45 PM Dec 5: "turn off our run animation … we will come up with our own later")**: 0 = Roblox's Animate run; our run code is kept for his redesign. Was FLIPPED (A e0f94d2, `run-on-2`). Client pose only, hash unchanged |
| `Bot.TakeoffJumpRead` | BUILT, 0, decided by the A-164 step 4 phase standard (A-161, A-165) |
| `Bot.BlockWipeAware` | BUILT, 0, decided by the A-164 step 4 phase standard |
| `Bot.DirectionRead` | BUILT, 0, decided by the A-164 step 4 phase standard (A-165; kill rose +5.7 / +12.4 in e8dfcb0's read_cause) |
| `Bot.QuickCommit` | **KILLED (kept)** (A-169): stays 0 until a visible quick cue exists (A-156 / A-160) |
| `Bot.Ape` | **KILLED (kept)** (A-169): stays 0 until the attack-value calibration (T-158) |
| `Bot.SetByTempo` | **KILLED (kept)** (A-166): failed A-130's rule twice; revisit after the A-164 step 4 phase standard. Player calls work at 0 |
| `Bot.IntentBoard` (+ `BoardCover`, `BoardPreDiveOwner`, `IntentKeep`) | KILLED (kept) (A-159) |
| `QuickCharging`, `SealLine` | KILLED (A-160, Q-035); `ReadMatch` deleted (T-171.4) |
| `ServeIntent` | KILLED, deciding unit not on file → T-160 item 5 audit (`ReadShadowKeep`, `RunFullSpike` since deleted) |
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
| `Bot.TakeoffJumpRead`, `Bot.DirectionRead`, `Bot.BlockWipeAware` | KILLED (kept), A-171; the over-the-top check didn't pay either (19f7b89), so the block-read line is **parked** |
| `Bot.IntentBoard` (+ `BoardCover`, `BoardPreDiveOwner`) | KILLED, code kept (A-159 gate not met, e0d550e) |
| `Bot.SetByTempo` | KILLED (kept), A-166 |
| `RunFullSpike`, `IntentKeep`, `ReadShadowKeep`, `ReadMatch`, `SealLine`, `ServeIntent` | **deleted** (T-171.1–.6; T-171 closed 95df6f7) |
| `Bot.SetPredictsHitter` (B, A-178 item 2) | **KILLED (kept)** (A-180: neutral; retagged 623258a) |
| `Bot.AttackCal` (C, T-158) | **KILLED (kept)** (T-158 stop rule, a23f943). Undecided now 3 (the Anim three) |
| `Bot.AimTurn` (B, T-173, A-165 option 2) | **FLIPPED** at MaxDeg 15 (B 90ef1a9; MaxDeg 30 dig DIFFERS, 15 all SAME, whiffs +0.15 pt; A's Studio rows 7b80781). **New default hash a9923504.** Undecided now 2 |
| `Bot.CallPrevOwner` (B, R-069 fix 5) | **FLIPPED** (B 64fdd81, A-188: SAME on side-out / kill / dig, kills owner flicker). **New default hash 1b08f2db.** |
| `Bot.DiveSearch` (B, R-063 fix 3) | **FLIPPED** to mode 1 (B eac317f, A-187 one-team arm: the search team digs +4.4, its receiving side-out +7.9, point share 53.0 %, sets won 77.5 %; in-system dig passes −7.5). **New default hash a1ba1027.** No bot flag is undecided now; the only BUILT flag left is `Anim.RunSmear` (T-168.S1). The audits still use `diveStart`: T-204 |
| `Bot.CommitMatch` (B, R-069 fix 3) | **FLIPPED** to mode 2 (B db34ee3, A-194 / A-201: on top of T-209 + T-218, 960-set one-team arm dig +1.3 [0.6, 2.0], receiving side-out +2.9 [1.8, 4.0], point share 51.2 %, pre-dives 4.8 vs 14.1 / set, 0 invariant fails; the mirror phase standard DIFFERS as A-187 expects of a both-teams change). **New default hash 0cb276b9** (was 5afd20dc). Undecided now 2 of 4 (`Anim.RunSmear`, `Anim.ReceiveContact.Rigid`). |
| `Bot.CoverHold` (B, R-069 fix 4) | **FLIPPED** (B 021282d, A-199: one-team arm neutral, a visible behaviour fix; phase standard vs a1ba1027 SAME on side-out / kill / dig). **New default hash 5afd20dc** (was a1ba1027). |
| `Bot.Reflex` (B, R-069 fix 2 + A-062) | **KILLED (kept)** (B 9e8ad59f, A-202's declared rule: mode 2's one-team arm dig +0.2 [−0.4, 0.8] doesn't rise; receiving side-out −0.0 [−1.0, 1.0], point share 50.0 %, 0 invariant fails; mode 1 alone was inert). Hash 5afd20dc unchanged. Dead branches → T-160 item 5 cleanup |
| `Anim.ReceiveContact.Rigid` (A, T-208 part A) | **BUILT**, 0 (A 9fb30348): the rigid receive platform; decided by the human's with / without on T-208's re-shoot. Client pose only. **Undecided now 3 of 4** (`Bot.CommitMatch`, `Anim.RunSmear`, this) |
| `Bot.PreDiveFromContact` (B, T-231 / A-218) | **FLIPPED** (B 414b0e2): the lane pre-dive's search samples from the contact; a correctness fix, bit-identical in today's play (one-team arm every diff 0.0; 0 of 459 real pre-dives changed); hash c266769b unchanged. Delete the 0 branch as standby work. |
| `Bot.BlockersFromSet` (B, T-233 / A-222) | **KILLED (kept)** (B 61169f2, A-225): counting blockers from the set's contact brings the first-ball pins back (118 / 118) but first-ball side-out −24.7, side-out −18.0, kill −20.9 vs c266769b. Revisit when the bots' defence changes. |

## Ideas parked (not code)

Ideas we measured and dropped. They're kept here as one line each so the code can go.

- **Serve style mix by score state** (jump / float choice, `Bot.ServeIntent`): A-078 (Nov 29) and A-168 (b) (Dec 3) both found it makes the
  serve easier to receive (receiving side-out +3.3 [1.7, 4.8], first-ball +6.7). Revisit only with a serve aim that doesn't ease the receive.
- **Shared intent board (board 1)**: A-159 gate not met. Two or more blockers get tooled on 29 % of plans. Board 0 is the design.
- **Fixed per-option attack value (`Bot.AttackCal`, T-158)**: calibrated on-policy but sends 93 % of good passes to the middle and doesn't pay (a23f943). A value that is a fixed number per option can't price set predictability. A set-mix term is a design item.
